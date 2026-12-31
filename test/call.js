// A call between two pages of our own in Chromium, for test/meet.js and bench/call.js. They join two sides by
// WebRTC and ask for their microphone and camera as pages of calls do. It is not Google Meet.
//   node FILE EXTENSION PAGE ...
// EXTENSION is web/dist/extension and PAGE build/web.
const { chromium } = require("playwright");
const crypto = require("crypto");
const fs = require("fs");
const http = require("http");
const os = require("os");
const path = require("path");

const [extension, page] = process.argv.slice(2);
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "meet"));
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".wasm": "application/wasm", ".rb": "text/plain" };
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

// One side of a call. Its policy lets no WebAssembly, no worker and no script from elsewhere run.
const ROOM = `<!doctype html><title>ROOM</title><style>body{margin:0;background:#202124}video{width:100vw;height:100vh;object-fit:contain}</style>
<video id="there" autoplay playsinline></video>
<script nonce="room">
const pc = new RTCPeerConnection();
pc.ontrack = ({ streams }) => { there.srcObject = streams[0]; };
async function choose(name) {
  const all = await navigator.mediaDevices.enumerateDevices();
  const id = (kind) => all.find((one) => one.kind === kind && one.label.includes(name))?.deviceId;
  const audio = { deviceId: { exact: id("audioinput") }, echoCancellation: true, noiseSuppression: true, autoGainControl: true };
  const stream = await navigator.mediaDevices.getUserMedia({ audio, video: { deviceId: { exact: id("videoinput") }, width: { ideal: 1280 }, height: { ideal: 720 } } });
  window.mine = stream;
  return stream;
}
const voice = (on) => ({ echoCancellation: on, noiseSuppression: on, autoGainControl: on });
async function present(processed) {
  window.mine = await navigator.mediaDevices.getDisplayMedia({ video: { frameRate: 30 }, audio: voice(processed) });
  return mine;
}
// a microphone and a camera of the browser, as a page of calls that knows nothing of noroshi has them
async function plain(processed) {
  window.mine = await navigator.mediaDevices.getUserMedia({ audio: voice(processed), video: true });
  return mine;
}
const whole = () => new Promise((done) => { if (pc.iceGatheringState === "complete") done(); else pc.onicegatheringstatechange = () => pc.iceGatheringState === "complete" && done(); });
const opus = (sdp, { audio, stereo, silent }) => sdp.replace(/(a=fmtp:111 .*)/, "$1;maxaveragebitrate=" + audio * 1000 + (silent ? ";usedtx=1" : "") + (stereo ? ";stereo=1" : ""));
async function offer(codec) {
  mine.getTracks().forEach((track) => pc.addTrack(track, mine));
  const all = RTCRtpSender.getCapabilities("video").codecs;
  const [first] = all.filter(({ mimeType }) => mimeType === "video/" + codec);
  if (codec) pc.getTransceivers().find(({ sender }) => sender.track.kind === "video").setCodecPreferences([first, ...all.filter((one) => one !== first)]);
  await pc.setLocalDescription(await pc.createOffer());
  await whole();
  return pc.localDescription.sdp;
}
async function answer(sdp, limits) {
  await pc.setRemoteDescription({ type: "offer", sdp });
  await pc.setLocalDescription(await pc.createAnswer());
  await whole();
  return opus(pc.localDescription.sdp, limits);
}
// What the browser tells of the sound and the picture that it sends or receives.
async function stats() {
  const all = [...(await pc.getStats()).values()];
  return Object.fromEntries(all.filter(({ type }) => type.endsWith("bound-rtp") && !type.startsWith("remote")).map((one) => [one.kind, { ...one, codec: all.find(({ id }) => id === one.codecId)?.mimeType }]));
}
async function limit(scale, kbps) {
  const sender = pc.getSenders().find(({ track }) => track.kind === "video");
  const all = sender.getParameters();
  Object.assign(all.encodings[0], { maxBitrate: kbps * 1000, scaleResolutionDownBy: scale });
  await sender.setParameters(all);
}
</script>`;
const POLICY = "default-src 'none'; script-src 'nonce-room'; style-src 'unsafe-inline'; media-src blob: mediastream:; require-trusted-types-for 'script'";

const server = http.createServer((request, response) => {
  const name = new URL(request.url, "http://localhost").pathname;
  if (name === "/favicon.ico") return response.writeHead(204).end();
  if (name === "/room") return response.writeHead(200, { "content-type": "text/html", "content-security-policy": POLICY }).end(ROOM);
  const file = path.join(page, name);
  if (!fs.existsSync(file) || name.endsWith("/")) return response.writeHead(404).end();
  response.writeHead(200, { "content-type": TYPES[path.extname(file)] }).end(fs.readFileSync(file));
});

// The extension for the pages of this test, and the name that Chromium gives it for its directory.
const changed = path.join(temporary, "extension");
fs.cpSync(extension, changed, { recursive: true });
const manifest = path.join(changed, "manifest.json");
fs.writeFileSync(manifest, fs.readFileSync(manifest, "utf8").replaceAll("https://meet.google.com/*", "http://localhost/*"));
const NAME = [...crypto.createHash("sha256").update(changed).digest("hex").slice(0, 32)].map((c) => String.fromCharCode(97 + parseInt(c, 16))).join("");

// lets a test take a tab without a press on the button of the extension
const ALLOWED = `--allowlisted-extension-id=${NAME}`;

let here;
const errors = [];
async function browser({ flags = [ALLOWED], headless = true } = {}) {
  const context = await chromium.launchPersistentContext(fs.mkdtempSync(path.join(temporary, "user")), {
    channel: "chromium", headless, viewport: { width: 1280, height: 720 },
    // or a captured tab is silent
    ignoreDefaultArgs: ["--disable-extensions", "--mute-audio"],
    args: [`--disable-extensions-except=${changed}`, `--load-extension=${changed}`,
      "--use-fake-device-for-media-stream", "--autoplay-policy=no-user-gesture-required",
      "--disable-features=WebRtcHideLocalIpsWithMdns", ...flags],
  });
  // the flag that answers all such questions would take the capture of a tab for one of a camera
  await context.grantPermissions(["microphone", "camera"], { origin: here });
  context.on("page", (one) => watch(one));
  return context;
}
function watch(one) {
  one.on("pageerror", (error) => errors.push(error.message));
  one.on("console", (message) => { if (message.type() === "error") errors.push(message.text()); });
}

async function open(context, url) {
  const one = await context.newPage();
  await one.goto(url);
  return one;
}

// The side panel for the tab of +room+, as a page of its own, which a test can use more easily.
async function panel(context, room, name = "index.html") {
  const worker = context.serviceWorkers()[0] ?? await context.waitForEvent("serviceworker");
  await room.bringToFront();
  const [tab] = await worker.evaluate(() => chrome.tabs.query({ active: true, lastFocusedWindow: true }));
  const one = await open(context, `chrome-extension://${NAME}/${name}?tab=${tab.id}`);
  await one.waitForSelector("body.ready", { timeout: 30000 });
  return one;
}

// Joins two rooms. +audio+ and +video+ are the most kbps, +scale+ makes the picture smaller, +codec+ is that of
// the picture, and the sound may be +stereo+ and leave out what is +silent+.
async function join(from, to, { audio = 64, video = 2500, scale = 1, codec = "", stereo = false, silent = true } = {}) {
  const sdp = await to.evaluate(([sdp, limits]) => answer(sdp, limits), [await from.evaluate((codec) => offer(codec), codec), { audio, stereo, silent }]);
  await from.evaluate((sdp) => pc.setRemoteDescription({ type: "answer", sdp }), sdp);
  await from.evaluate(([scale, kbps]) => limit(scale, kbps), [scale, video]);
  await to.waitForFunction(() => there.videoWidth > 0 && !there.paused, null, { timeout: 20000 });
}

async function begin() {
  await new Promise((done) => server.listen(0, done));
  here = `http://localhost:${server.address().port}`;
  return here;
}

function end() {
  server.close();
  fs.rmSync(temporary, { recursive: true, force: true });
}

module.exports = { ALLOWED, NAME, begin, browser, end, errors, join, open, panel, sleep, temporary };
