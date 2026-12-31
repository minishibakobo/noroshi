// Measures how many bytes a way carries in a second: one page sends numbered messages without a pause, and
// another counts what arrives. Works by the tab that it shows, and in the panel of the extension by the
// microphone and the camera that it adds.
import { Audio } from "./audio.js";
import { Camera } from "./camera.js";
import { $, attempt, commands, say } from "./dom.js";
import { place } from "./place.js";
import { boot, run } from "./ruby.js";

// The tones of 1 and 0 for each speed. They are as low as they can be: what a call does to the sound to save
// room spoils high ones.
const TONES = { 100: [1200, 2200], 300: [1200, 2100], 600: [1200, 2400], 1200: [1200, 2400], 2400: [1200, 3600], 3000: [1500, 4500], 4800: [2400, 7200], 6000: [3000, 9000] };
// How many codes are side by side and one below the other. The finder knows no more than 8 of them.
const ACROSS = { 1: [1, 1], 2: [2, 1], 4: [2, 2], 6: [3, 2], 8: [4, 2] };
// Pictures until the codes come again.
const ROUND = 16;

const audio = new Audio(48000);
const camera = new Camera($("video"));
const clock = () => Math.round(performance.timeOrigin + performance.now()) % 1e9;
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1] ?? null;
let sending = null;
let taking = null;
let made = null;
let count;

// What is counted while a tab is taken.
function forget() {
  count = { from: performance.now(), arrived: [], pictures: 0, seen: new Map(), found: 0, read: 0, spent: 0, heard: 0, dropped: 0 };
}

const settings = () => Object.fromEntries(["kind", "version", "tiles", "rate", "baud", "size"].map((id) => [id, id === "kind" ? $(id).value : Number($(id).value)]));

// What the page has measured: the bytes that arrived in a second, without the heads, and of the messages that
// were sent meanwhile the share that arrived.
function result() {
  const { arrived } = count;
  if (arrived.length < 2) return { bytes: 0, share: 0, messages: arrived.length };
  if (taking === "sound") {
    const [first, last] = [arrived[0], arrived.at(-1)];
    const seconds = (last.sent - first.sent) / 1000;
    const bytes = arrived.slice(1).reduce((sum, one) => sum + one.size, 0);
    return { bytes: bytes / seconds, share: arrived.length / (last.number - first.number + 1), messages: arrived.length, delay: median(arrived.map((one) => one.at - one.sent)),
      wait: median(arrived.map((one) => one.at - one.sent - one.lasts)), load: count.spent / count.heard };
  }
  // the first picture may have been there for a while
  const seconds = (performance.now() - count.first) / 1000 + 0.5 / arrived[0].rate;
  const { tiles, rate } = arrived[0];
  const bytes = arrived.reduce((sum, one) => sum + one.size, 0);
  return { bytes: bytes / seconds, share: arrived.length / (seconds * rate * tiles), messages: arrived.length, pictures: count.pictures / seconds, spent: count.spent / count.pictures };
}

function tell() {
  if (taking) {
    const { bytes, share, messages, pictures, delay } = result();
    $("result").innerHTML = "";
    const big = document.createElement("b");
    big.textContent = `毎秒${bytes.toFixed(bytes < 100 ? 1 : 0)}バイト`;
    $("result").append(big, `　届いた割合 ${(share * 100).toFixed(0)}%、${messages}通${pictures ? `、見た絵 毎秒${pictures.toFixed(1)}枚` : ""}${delay ? `、片道 ${delay}ミリ秒（同じパソコンのときだけ正しい値）` : ""}`);
  }
  setTimeout(tell, 500);
}

const calls = (module) => ({
  now: () => performance.now(),
  command: () => commands.shift() ?? pull(module) ?? "",
  problem: (text) => say("problem", text),
  ready: () => document.body.classList.add("ready"),

  making: (done, all) => say("state", `QRコードを作っています ${done}/${all}`),
  made: (side, spent) => {
    say("state", "");
    made.dots = module.FS.readFile("/codes");
    Object.assign(made, { side, spent });
    made.done();
  },
  code: (number, all, tiles, rate, size) => {
    const now = performance.now();
    const last = count.seen.get(number);
    count.seen.set(number, now);
    // the same code again, until it had time to come around
    if (last !== undefined && now - last < (all / tiles / rate) * 500) return;
    count.first ??= now;
    count.arrived.push({ number, tiles, rate, size, at: clock() });
  },
  looked: (found, read, spent) => {
    count.pictures++;
    count.found += found;
    count.read += read;
    camera.tried(read > 0);
    count.spent += spent;
    busy = false;
  },

  play: (number, seconds) => {
    audio.speak(module.FS.readFile("/spoken"));
    sending.number = number;
    sending.asked = false;
  },
  message: (number, sent, size, at) => {
    const lasts = ((size + 8 + 2) * 8 * 1000) / settings().baud;
    count.arrived.push({ number, sent, size, lasts, at: Math.round(piece.ended - ((piece.samples - Math.min(at, piece.samples)) / 48000) * 1000) });
  },
  listened: (spent, dropped) => {
    count.spent += spent;
    count.heard += (piece.samples / 48000) * 1000;
    count.dropped = dropped;
    busy = false;
  },
});

// What was heard is read a piece at a time, and when each ended is noted.
let busy = false;
let piece;
const ends = [];
const hear = audio.hear.bind(audio);
audio.hear = (samples) => { ends.push(clock()); hear(samples); };

// The next thing for speed.rb to do.
function pull(module) {
  if (sending?.kind === "sound" && !sending.asked && audio.until - audio.context.currentTime < 1.5) {
    sending.asked = true;
    const begins = Math.max(audio.context.currentTime + 0.05, audio.until);
    return `sound ${sending.size} ${clock() + Math.round((begins - audio.context.currentTime) * 1000)}`;
  }
  if (!taking || busy) return null;
  if (taking === "sound") {
    const bytes = audio.take(1);
    if (!bytes) return null;
    piece = { samples: bytes.length / 2, ended: ends.shift() };
    module.FS.writeFile("/heard", bytes);
    busy = true;
    return "hear";
  }
  const picture = camera.take();
  if (!picture) return null;
  module.FS.writeFile("/picture", picture.bytes);
  busy = true;
  return `look ${picture.width} ${picture.height}`;
}

function tune() {
  const { baud } = settings();
  commands.push(`tune 48000 ${baud} ${TONES[baud].join(" ")} 20`);
}

// Shows the picture +sending.at+ and the next one when it is due.
function draw() {
  if (sending?.kind !== "codes") return;
  const { side, dots } = made;
  const [across, down] = ACROSS[sending.tiles];
  const picture = { width: side * across, height: side * down, dots: new Uint8Array(side * across * side * down) };
  for (let i = 0; i < sending.tiles; i++) {
    const code = (sending.at * sending.tiles + i) % made.count;
    const [left, top] = [(i % across) * side, Math.floor(i / across) * side];
    for (let y = 0; y < side; y++) picture.dots.set(dots.subarray((code * side + y) * side, (code * side + y + 1) * side), (top + y) * picture.width + left);
  }
  place.show(picture.dots, picture.width, picture.height);
  const canvas = $("picture");
  [canvas.width, canvas.height] = [picture.width, picture.height];
  // a dot has a whole number of the places of the screen, or it gets uneven
  const large = Math.max(1, Math.floor(Math.min(innerWidth / picture.width, innerHeight / picture.height) * devicePixelRatio)) / devicePixelRatio;
  [canvas.style.width, canvas.style.height] = [picture.width, picture.height].map((dots) => `${dots * large}px`);
  const image = new ImageData(picture.width, picture.height);
  new Uint32Array(image.data.buffer).set(Uint32Array.from(picture.dots, (dot) => (dot ? 0xff000000 : 0xffffffff)));
  canvas.getContext("2d").putImageData(image, 0, 0);
  sending.log.push([sending.at * sending.tiles % made.count, clock()]);
  sending.at++;
  sending.due += 1000 / sending.rate;
  setTimeout(draw, Math.max(0, sending.due - performance.now()));
}

async function send() {
  if (sending) return stop();
  const now = settings();
  say("send", "止める");
  if (now.kind === "sound") {
    await audio.open();
    tune();
    sending = { ...now, number: 0, asked: false };
    return;
  }
  const { version, tiles, rate } = now;
  if (made?.name !== `${version} ${tiles} ${rate}`) {
    const all = ROUND * tiles;
    await new Promise((done) => {
      made = { name: `${version} ${tiles} ${rate}`, count: all, done };
      commands.push(`codes ${version} ${all} ${tiles} ${rate}`);
    });
  }
  sending = { ...now, at: 0, due: performance.now(), log: [] };
  document.body.classList.add("showing");
  draw();
}

function stop() {
  if (sending?.kind === "codes") place.show(null);
  sending = null;
  audio.stop();
  document.body.classList.remove("showing");
  say("send", "送り始める");
}

async function take() {
  if (taking) {
    taking = null;
    audio.silence();
    camera.close();
    return say("take", "タブを取り込む");
  }
  const { kind } = settings();
  forget();
  if (kind === "sound") {
    tune();
    ends.length = 0;
    await audio.tab();
  } else await camera.tab();
  taking = kind;
  say("take", "取り込みをやめる");
}

function choose() {
  for (const one of document.querySelectorAll("[data-for]")) one.hidden = one.dataset.for !== $("kind").value;
}

export async function start({ create, wasm, ruby }) {
  const module = await boot({ create, wasm });
  place.start();
  window.noroshi = calls(module);
  // for a test: what was measured since the last forget
  window.speed = { result, forget, count: () => count, sent: () => sending?.log, making: () => made?.spent };
  forget();
  run(module, ruby);
  tell();
  choose();
  $("kind").addEventListener("change", choose);
  $("send").addEventListener("click", attempt({}, send));
  $("picture").addEventListener("click", stop);
  $("take").addEventListener("click", attempt({ NotAllowedError: "タブを取り込めませんでした。もう一度押して、タブを選んでください。", NoSoundError: "音が入っていません。「タブの音声も共有する」を入れてください。" }, take));
  say("state", "");
}
