// The speaker and the microphone of a browser, as 16-bit samples in one channel. It knows nothing of
// what they carry, as Light::Reader knows nothing of bits.

import { place } from "./place.js";

const WORKLET = `
class Capture extends AudioWorkletProcessor {
  constructor() {
    super();
    this.samples = new Int16Array(4096);
    this.count = 0;
  }
  process(inputs) {
    const input = inputs[0][0];
    if (!input) return true;
    for (const value of input) {
      this.samples[this.count++] = Math.max(-32768, Math.min(32767, Math.round(value * 32767)));
      if (this.count === this.samples.length) {
        this.port.postMessage(this.samples.slice());
        this.count = 0;
      }
    }
    return true;
  }
}
registerProcessor("capture", Capture);
`;

// Samples of -1.0 to 1.0 as 16-bit ones.
const whole = (samples) => Int16Array.from(samples, (v) => Math.max(-32768, Math.min(32767, Math.round(v * 32767))));

export class Audio {
  // +rate+ is the samples in a second, or those of the device without it.
  constructor(rate) {
    this.rate = rate;
    this.context = null;
    this.stream = null;
    this.heard = [];
    this.waiting = 0;
    this.lost = 0;
    this.level = 0;
    this.peak = 0;
    this.until = 0;
    this.playing = new Set();
    this.spoken = null;
    this.tones = [];
    this.cut = 0;
    this.strongest = [];
  }

  // Has to be called from a click, or the browser keeps the sound off.
  async open() {
    this.kind(this.stream ? "play-and-record" : "playback");
    this.context ??= new (window.AudioContext || window.webkitAudioContext)(this.rate ? { sampleRate: this.rate } : {});
    // a permission prompt may have stopped it
    if (this.context.state !== "running") await this.context.resume();
    return this.context.sampleRate;
  }

  // Tells the two tones that are to be sent and heard, in Hz. If both are high, what is below them is
  // cut off on either side: a sender must not be heard, and voices must not cover it.
  tune(...tones) {
    const lowest = Math.min(...tones);
    this.tones = tones;
    this.strongest = [];
    this.cut = lowest >= 10_000 ? lowest * 0.9 : 0;
    if (this.capture && this.analyser) this.join();
  }

  // Leads +from+ through a high pass of 48 dB an octave to +to+, or straight there if nothing is to be
  // cut off.
  lead(context, from, to) {
    let last = from;
    // the four parts of a Butterworth filter of the order 8
    for (const quality of this.cut ? [0.5098, 0.6013, 0.9, 2.5629] : []) {
      const part = context.createBiquadFilter();
      part.type = "highpass";
      part.frequency.value = this.cut;
      part.Q.value = 20 * Math.log10(quality);
      last.connect(part);
      last = part;
    }
    last.connect(to);
  }

  // Leads the microphone to what hears it, by the filter that suits the tones.
  join() {
    this.source.disconnect();
    this.lead(this.context, this.source, this.capture);
    this.source.connect(this.analyser);
  }

  // How strong each tone was at its strongest in the last two seconds, and how strong what is around
  // them is now, in dB. null without a microphone. To be asked ten times a second.
  strengths() {
    // the microphone is there a moment before what measures it
    if (!this.stream || !this.analyser || this.tones.length === 0) return null;
    this.analyser.getFloatFrequencyData(this.spectrum);
    const wide = this.context.sampleRate / this.analyser.fftSize;
    const part = (from, to) => Array.from(this.spectrum.subarray(Math.max(1, Math.round(from / wide)), Math.round(to / wide) + 1));
    // who moves the sender shifts its tones a little
    this.strongest.push(this.tones.map((tone) => Math.max(-140, ...part(tone - 60, tone + 60))));
    if (this.strongest.length > 20) this.strongest.shift();
    const around = part(Math.min(...this.tones) - 1000, Math.max(...this.tones) + 1000).sort((a, b) => a - b);
    return { tones: this.tones.map((_, i) => Math.max(...this.strongest.map((all) => all[i]))), around: Math.max(-140, around[around.length >> 1]) };
  }

  // What iOS makes of the mute switch and of the loudspeaker. Other browsers do not have this.
  kind(type) {
    if ("audioSession" in navigator) navigator.audioSession.type = type;
  }

  // Why there is no microphone here, or null.
  missing() {
    if (!window.isSecureContext) return "マイクは、httpsかlocalhostで開いたページでだけ使えます";
    if (!navigator.mediaDevices?.getUserMedia) return "このブラウザーではマイクを使えません";
    return null;
  }

  // Turns the microphone on and returns what the browser says it does to the sound. +raw+ asks it to
  // do nothing: what clears a voice takes tones for noise.
  async listen(raw = true) {
    this.kind("play-and-record");
    const wish = { echoCancellation: !raw, noiseSuppression: !raw, autoGainControl: !raw };
    return this.follow(await navigator.mediaDevices.getUserMedia({ audio: { ...wish, channelCount: 1 } }));
  }

  // Hears another tab in place of a microphone, and returns the same.
  async tab() {
    const stream = await place.tab();
    if (stream.getAudioTracks().length > 0) return this.follow(stream);
    stream.getTracks().forEach((track) => track.stop());
    throw new DOMException("no sound", "NoSoundError");
  }

  async follow(stream) {
    this.stream = stream;
    stream.getAudioTracks()[0].addEventListener("ended", () => { if (this.stream === stream) this.ended?.(); });
    await this.open();
    this.source = this.context.createMediaStreamSource(this.stream);
    this.capture = await this.recorder();
    this.analyser = this.context.createAnalyser();
    this.analyser.fftSize = 4096;
    this.analyser.smoothingTimeConstant = 0;
    this.spectrum = new Float32Array(this.analyser.frequencyBinCount);
    this.join();
    // some browsers run a node only if it leads to the speaker; it gives silence
    this.capture.connect(this.context.destination);
    const track = this.stream.getAudioTracks()[0];
    return { label: track.label, ...track.getSettings() };
  }

  // The node that gives what it gets to hear.
  async recorder() {
    this.ready ||= await this.load();
    if (!this.ready) {
      // the older way, on the thread of the page, for where no worklet can be loaded
      const node = this.context.createScriptProcessor(4096, 1, 1);
      node.onaudioprocess = ({ inputBuffer }) => this.hear(whole(inputBuffer.getChannelData(0)));
      return node;
    }
    const node = new AudioWorkletNode(this.context, "capture", { numberOfOutputs: 1, channelCount: 1, channelCountMode: "explicit" });
    node.port.onmessage = ({ data }) => this.hear(data);
    return node;
  }

  // A page that was opened from the disk may not load a worklet from a blob, and one with a policy
  // may not from a data address. An extension may from a file only.
  async load() {
    const blob = URL.createObjectURL(new Blob([WORKLET], { type: "text/javascript" }));
    for (const url of [`data:text/javascript,${encodeURIComponent(WORKLET)}`, blob, "capture.js"]) {
      try {
        await this.context.audioWorklet.addModule(url);
        return true;
      } catch { /* the next one */ }
    }
    return false;
  }

  // Hears the sound file +bytes+, of any kind that the browser plays, and ends when all is taken.
  async recording(bytes) {
    const sound = await this.context.decodeAudioData(bytes);
    const filtered = new OfflineAudioContext(1, sound.length, sound.sampleRate);
    const source = filtered.createBufferSource();
    source.buffer = sound;
    this.lead(filtered, source, filtered.destination);
    source.start();
    const samples = whole((await filtered.startRendering()).getChannelData(0));
    for (let at = 0; at < samples.length; at += 4096) {
      while (this.waiting > 200_000) await new Promise((done) => setTimeout(done, 20));
      this.hear(samples.slice(at, at + 4096));
    }
    while (this.waiting > 0) await new Promise((done) => setTimeout(done, 20));
    this.level = this.peak = 0;
  }

  silence() {
    this.source?.disconnect();
    this.capture?.disconnect();
    this.stream?.getTracks().forEach((track) => track.stop());
    this.source = this.capture = this.analyser = this.stream = null;
    this.level = this.peak = 0;
    this.kind("playback");
  }

  // Takes samples as if the microphone had given them.
  hear(samples) {
    let sum = 0;
    let peak = 0;
    for (const v of samples) {
      sum += v * v;
      peak = Math.max(peak, Math.abs(v));
    }
    this.level = Math.sqrt(sum / samples.length) / 32768;
    this.peak = peak / 32768;
    this.heard.push(samples);
    this.waiting += samples.length;
    // half a minute that nobody fetched, such as while the page was hidden
    while (this.waiting > 1_500_000) {
      const old = this.heard.shift();
      this.waiting -= old.length;
      this.lost += old.length;
    }
  }

  // The bytes of up to +count+ pieces that were heard, or null.
  take(count = 4) {
    const pieces = this.heard.splice(0, count);
    if (pieces.length === 0) return null;
    const all = new Int16Array(pieces.reduce((sum, piece) => sum + piece.length, 0));
    let at = 0;
    for (const piece of pieces) {
      all.set(piece, at);
      at += piece.length;
    }
    this.waiting -= all.length;
    return new Uint8Array(all.buffer);
  }

  // Plays +bytes+ of samples after what is playing. Returns the seconds until they end.
  speak(bytes) {
    const samples = new Int16Array(bytes.slice().buffer);
    const taken = place.speak(samples, this.context.sampleRate);
    const start = Math.max(this.context.currentTime + 0.05, this.until);
    this.until = start + (taken ? samples.length / this.context.sampleRate : this.play(this.context, samples, start));
    this.spoken?.(samples);
    return this.until - this.context.currentTime;
  }

  // Ends all that plays and all that is to play.
  stop() {
    if (this.playing.size > 0 || this.until > 0) place.hush();
    for (const source of this.playing) source.stop();
    this.playing.clear();
    this.until = 0;
  }

  // Plays +samples+ in +context+ from the second +start+ on, and returns how many seconds they take.
  play(context, samples, start) {
    const buffer = context.createBuffer(1, samples.length, context.sampleRate);
    const channel = buffer.getChannelData(0);
    for (let i = 0; i < samples.length; i++) channel[i] = samples[i] / 32768;
    const source = context.createBufferSource();
    source.buffer = buffer;
    this.lead(context, source, context.destination);
    source.start(start);
    this.playing.add(source);
    source.onended = () => this.playing.delete(source);
    return buffer.duration;
  }
}
