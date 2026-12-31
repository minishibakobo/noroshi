// The camera of a browser, or another tab, as pictures: a byte for each place, for how bright it is. It
// knows nothing of what they show.
import { place } from "./place.js";

// Of a camera a square is enough, as the user points it at the code. In a tab the code can be anywhere, and
// all of it is looked at as it is: codes that a call has made small get worse with each change of size.
const SQUARE = { width: 720, height: 720 };
// The finder can miss a code at one size and see it at another that is hardly different, so when nothing was
// read the next picture is looked at in the next of these.
const SCALES = [1, 0.95, 0.9, 0.7, 0.85, 0.8, 0.75, 0.6];

export class Camera {
  constructor(video) {
    this.video = video;
    this.stream = null;
    this.waiting = null;
    this.fresh = false;
    this.taken = 0;
    this.light = null;
    this.canvas = document.createElement("canvas");
    this.wide = false;
    this.scale = 0;
    this.context = this.canvas.getContext("2d", { willReadFrequently: true });
  }

  // Why there is no camera here, or null.
  missing() {
    if (!window.isSecureContext) return "カメラは、httpsかlocalhostで開いたページでだけ使えます";
    if (!navigator.mediaDevices?.getUserMedia) return "このブラウザーではカメラを使えません";
    return null;
  }

  // Turns the camera on: that at the back, or with +front+ the one beside the screen. Returns what it
  // gives, as the browser tells.
  async open(front) {
    const video = { facingMode: front ? "user" : "environment", width: { ideal: 1280 }, height: { ideal: 720 }, frameRate: { ideal: 30 } };
    return this.follow(await navigator.mediaDevices.getUserMedia({ video }), false);
  }

  // Looks at another tab in place of a camera, and returns the same.
  async tab() {
    return this.follow(await place.tab(), true);
  }

  async follow(stream, wide) {
    this.stream = stream;
    this.wide = wide;
    this.scale = 0;
    this.video.srcObject = this.stream;
    this.light = null;
    this.watch(this.stream);
    await this.video.play();
    const track = this.stream.getVideoTracks()[0];
    return { label: track.label, ...track.getSettings() };
  }

  // Notes each picture that comes. The time of the video does not tell: in Safari it goes on by itself.
  watch(stream) {
    if (!this.video.requestVideoFrameCallback) return;
    this.video.requestVideoFrameCallback(() => {
      this.fresh = true;
      if (this.stream === stream) this.watch(stream);
    });
  }

  // What the page can tell of a camera that shows nothing: null without one.
  state() {
    if (!this.stream) return null;
    const track = this.stream.getVideoTracks()[0];
    return { width: this.video.videoWidth, height: this.video.videoHeight, stopped: this.video.paused, ended: track.readyState === "ended",
      muted: track.muted, light: this.light };
  }

  close() {
    this.stream?.getTracks().forEach((track) => track.stop());
    this.stream = null;
    this.video.srcObject = null;
    this.waiting = null;
  }

  // The next picture of the camera or one that was given to show, as its width, height and bytes, or null
  // if there is none yet.
  take() {
    if (this.waiting) {
      const picture = this.waiting;
      this.waiting = null;
      return picture;
    }
    const { videoWidth: width, videoHeight: height } = this.video;
    if (!this.stream || !width) return null;
    // a browser that does not tell of new pictures is asked ten times a second, and a tab more often, as
    // nothing is told while this page is behind it
    const now = performance.now();
    if (!this.fresh && now - this.taken < (this.wide ? 30 : 100)) return null;
    this.fresh = false;
    this.taken = now;
    const scaled = (size) => ({ width: Math.round(size.width * SCALES[this.scale]), height: Math.round(size.height * SCALES[this.scale]) });
    if (this.wide) {
      this.size(scaled({ width, height }));
      this.context.drawImage(this.video, 0, 0, this.canvas.width, this.canvas.height);
    } else {
      // the square in the middle, as the page shows it
      const side = Math.min(width, height);
      this.size(scaled(SQUARE));
      this.context.drawImage(this.video, (width - side) / 2, (height - side) / 2, side, side, 0, 0, this.canvas.width, this.canvas.height);
    }
    const picture = this.bright();
    const { bytes } = picture;
    let sum = 0;
    for (let i = 0; i < bytes.length; i += 997) sum += bytes[i];
    this.light = sum / Math.ceil(bytes.length / 997);
    return picture;
  }

  // Tells whether something was +read+ in the last picture. The size that did is kept.
  tried(read) {
    if (!read) this.scale = (this.scale + 1) % SCALES.length;
  }

  // Takes +image+ of +width+ by +height+ as if the camera had seen it, all of it.
  show(image, width, height) {
    this.fit(image, width, height, SQUARE);
    this.waiting = this.bright();
  }

  size({ width, height }) {
    if (this.canvas.width !== width) this.canvas.width = width;
    if (this.canvas.height !== height) this.canvas.height = height;
  }

  // Draws all of +image+ in the middle of white of the size +to+.
  fit(image, width, height, to) {
    this.size(to);
    const scale = Math.min(to.width / width, to.height / height);
    this.context.fillStyle = "#fff";
    this.context.fillRect(0, 0, to.width, to.height);
    this.context.drawImage(image, (to.width - width * scale) / 2, (to.height - height * scale) / 2, width * scale, height * scale);
  }

  bright() {
    const { width, height } = this.canvas;
    const { data } = this.context.getImageData(0, 0, width, height);
    const out = new Uint8Array(width * height);
    for (let i = 0, at = 0; i < out.length; i++, at += 4) out[i] = (data[at] * 77 + data[at + 1] * 150 + data[at + 2] * 29) >> 8;
    return { width, height, bytes: out };
  }
}
