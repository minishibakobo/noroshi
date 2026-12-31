// Adds a microphone and a camera to the devices that this page is told of. They exist in this page only:
// the system and other pages do not know them. The microphone gives the samples and the camera the QR
// codes that the panel of the extension sends. What the page asks for besides goes to the browser.
(() => {
  const MICROPHONE = "noroshi-microphone";
  const CAMERA = "noroshi-camera";
  const [WIDTH, HEIGHT, RATE] = [1280, 720, 30];
  const devices = MediaDevices.prototype;
  const { enumerateDevices, getUserMedia } = devices;
  const live = { audio: new Set(), video: new Set() };
  let context, speaker, until = 0, playing = new Set();
  let picture, drawn = 0, code = null;

  const device = (kind, deviceId, label) => {
    const fields = { kind, deviceId, label, groupId: "noroshi" };
    const all = Object.fromEntries(Object.entries({ ...fields, toJSON: () => fields }).map(([name, value]) => [name, { value, enumerable: true }]));
    return Object.create(InputDeviceInfo.prototype, all);
  };

  // Whether the constraint of one kind, such as { deviceId: { exact: "..." } }, names the device +id+.
  const names = (wish, id) => {
    const asked = wish?.deviceId?.exact ?? wish?.deviceId?.ideal ?? wish?.deviceId;
    return asked === id || (Array.isArray(asked) && asked.includes(id));
  };

  const tell = () => window.postMessage({ noroshi: "device", microphone: live.audio.size > 0, camera: live.video.size > 0 }, location.origin);

  // Lets +track+ say which device it is from, and notes when it ends.
  function dress(track, deviceId, label, settings) {
    const { clone, stop } = track;
    const all = live[track.kind];
    const own = {
      label: { value: label },
      getSettings: { value: () => ({ ...settings, deviceId, groupId: "noroshi" }) },
      getCapabilities: { value: () => ({ deviceId, groupId: "noroshi" }) },
      // the sound and the picture are as they are
      applyConstraints: { value: async () => {} },
      clone: { value: () => dress(clone.call(track), deviceId, label, settings) },
      stop: { value: () => { stop.call(track); all.delete(track); tell(); } },
    };
    Object.defineProperties(track, own);
    all.add(track);
    tell();
    return track;
  }

  function microphone() {
    context ??= new AudioContext({ sampleRate: 48000 });
    speaker ??= new MediaStreamAudioDestinationNode(context, { channelCount: 1 });
    // before the first click on the page the browser may keep it stopped
    context.resume();
    return dress(speaker.stream.getAudioTracks()[0].clone(), MICROPHONE, "noroshi マイク",
      { sampleRate: 48000, channelCount: 1, echoCancellation: false, noiseSuppression: false, autoGainControl: false });
  }

  function camera() {
    if (!picture) {
      picture = document.createElement("canvas");
      [picture.width, picture.height] = [WIDTH, HEIGHT];
      picture.stream = picture.captureStream(RATE);
      // who joins later needs a picture too, though nothing has changed. More of them take room from new ones
      setInterval(() => { if (performance.now() - drawn > 900) draw(); }, 200);
    }
    draw();
    return dress(picture.stream.getVideoTracks()[0].clone(), CAMERA, "noroshi カメラ", { width: WIDTH, height: HEIGHT, frameRate: RATE, aspectRatio: WIDTH / HEIGHT });
  }

  // The codes in the middle, as large as whole places for a dot allow, on white; or nothing but grey.
  function draw() {
    if (!picture) return;
    drawn = performance.now();
    const to = picture.getContext("2d");
    to.fillStyle = code ? "#fff" : "#888";
    to.fillRect(0, 0, WIDTH, HEIGHT);
    if (!code) return;
    const large = Math.floor(Math.min(WIDTH / code.width, HEIGHT / code.height));
    const [left, top] = [(WIDTH - large * code.width) >> 1, (HEIGHT - large * code.height) >> 1];
    to.fillStyle = "#000";
    for (let i = 0; i < code.dots.length; i++) {
      if (code.dots.charCodeAt(i) === 49) to.fillRect(left + (i % code.width) * large, top + Math.floor(i / code.width) * large, large, large);
    }
  }

  // Plays 16-bit samples after what is playing.
  function speak(text, rate) {
    if (live.audio.size === 0) return;
    const bytes = Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
    const samples = new Int16Array(bytes.buffer);
    const sound = context.createBuffer(1, samples.length, rate);
    sound.copyToChannel(Float32Array.from(samples, (v) => v / 32768), 0);
    const source = new AudioBufferSourceNode(context, { buffer: sound });
    source.connect(speaker);
    until = Math.max(context.currentTime + 0.05, until);
    source.start(until);
    until += sound.duration;
    playing.add(source);
    source.onended = () => playing.delete(source);
  }

  function hush() {
    for (const source of playing) source.stop();
    playing.clear();
    until = 0;
  }

  devices.enumerateDevices = async function () {
    return [...await enumerateDevices.call(this), device("audioinput", MICROPHONE, "noroshi マイク"), device("videoinput", CAMERA, "noroshi カメラ")];
  };

  devices.getUserMedia = async function (wishes) {
    const ours = [names(wishes?.audio, MICROPHONE), names(wishes?.video, CAMERA)];
    if (!ours[0] && !ours[1]) return getUserMedia.call(this, wishes);
    const rest = { audio: !ours[0] && wishes.audio, video: !ours[1] && wishes.video };
    const stream = rest.audio || rest.video ? await getUserMedia.call(this, rest) : new MediaStream();
    if (ours[0]) stream.addTrack(microphone());
    if (ours[1]) stream.addTrack(camera());
    return stream;
  };

  window.addEventListener("message", ({ source, data }) => {
    if (source !== window || data?.noroshi !== "panel") return;
    if (data.name === "speak") speak(data.pcm, data.rate);
    if (data.name === "hush") hush();
    if (data.name === "show") {
      code = data.dots ? { dots: data.dots, width: data.width, height: data.height } : null;
      draw();
    }
    if (data.name === "ask") tell();
  });
})();
