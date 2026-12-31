// Joins codes.rb to the page and to camera.js.
import { Camera } from "./camera.js";
import { $, attempt, commands, log, say } from "./dom.js";
import { place } from "./place.js";

let camera;
let shown = null;
// what is looked at: "camera", "tab" or null
let lookedAt = null;

// Shows the code +shown.at+, and after a time the next one unless that is done by hand.
function draw() {
  clearTimeout(shown.timer);
  const { dots, side, count, places } = shown;
  const canvas = $("code");
  canvas.width = canvas.height = side;
  fill();
  const image = new ImageData(side, side);
  const from = shown.at * side * side;
  for (let i = 0; i < side * side; i++) image.data.set(dots[from + i] ? [0, 0, 0, 255] : [255, 255, 255, 255], i * 4);
  canvas.getContext("2d").putImageData(image, 0, 0);
  say("place", `${places[shown.at]}${count > 1 ? `（全部で${count}枚の${shown.at + 1}枚目）` : ""}`);
  place.show(dots.subarray(from, from + side * side), side, side);
  if ($("code-inside").checked) {
    // large and sharp, with a border that is no part of the code
    const large = document.createElement("canvas");
    large.width = large.height = side * 8;
    const context = large.getContext("2d");
    context.imageSmoothingEnabled = false;
    context.drawImage(canvas, 0, 0, side * 8, side * 8);
    camera.show(large, side * 8, side * 8);
  }
  const speed = Number($("speed").value);
  if (count === 1 || speed === 0) return;
  // from when it was due, not from now, or fast ones would fall behind
  const now = performance.now();
  shown.due = Math.max(now, (shown.due ?? now) + 1000 / speed);
  shown.timer = setTimeout(() => move(1), shown.due - now);
}

// Lets the code fill the page, for who shares it with others, or puts it back. A dot has a whole number of the
// places of the screen, or it gets uneven.
function fill(on = $("app").classList.contains("full")) {
  $("app").classList.toggle("full", on);
  const { side } = shown;
  const dot = Math.max(1, Math.floor((Math.min(innerWidth, innerHeight) / side) * devicePixelRatio)) / devicePixelRatio;
  $("code").style.width = $("code").style.height = on ? `${side * dot}px` : "";
}

// Goes +steps+ codes on, from the first when the last is over.
function move(steps) {
  shown.at = (shown.at + steps + shown.count) % shown.count;
  draw();
}

// Goes on by hand from now on.
function turn(steps) {
  $("speed").value = "0";
  shown.due = null;
  move(steps);
}

// Whether codes are shown, in place of the text.
function showing(on) {
  if (!on) clearTimeout(shown?.timer);
  if (!on && shown) {
    fill(false);
    place.show(null);
  }
  if (!on) shown = null;
  $("app").classList.toggle("showing", on);
}

// What codes.rb calls. Bytes go through files in the memory of +module+, as a string of JavaScript is no
// bytes.
export const codeCalls = (module) => ({
  picture: () => {
    const picture = camera.take();
    if (picture) module.FS.writeFile("/picture", picture.bytes);
    return picture ? `${picture.width} ${picture.height}` : "";
  },
  // whether the page reads its own codes
  inside: () => $("code-inside").checked,
  // a number that hardly any other page has at the same time
  session: crypto.getRandomValues(new Uint16Array(1))[0],
  // the dots of +count+ codes are there, and +places+ tells in lines what each is
  codes: (side, count, places) => {
    clearTimeout(shown?.timer);
    shown = { dots: module.FS.readFile("/codes"), side, count, places: places.split("\n"), at: 0 };
    $("turn").hidden = count === 1;
    showing(true);
    draw();
  },
  tried: (read) => camera.tried(read),
  code_arrived: (number, text, size) => log("code-log", text, `${number > 0 ? `${number}番、` : ""}${size}バイト`),
  code_count: (arrived, seen, read, failed, ms) => {
    say("code-arrived", arrived);
    say("seen", seen);
    say("read", read);
    say("failed", failed);
    say("spent", seen > 0 ? `1枚を読むのに${ms.toFixed(0)}ミリ秒` : "");
    $("code-badge").textContent = arrived || "";
  },
  pieces: (got, enough) => {
    $("pieces").hidden = enough === 0;
    $("bar").max = enough || 1;
    $("bar").value = Math.min(got, enough);
    say("pieces-count", `${got}枚（${enough}枚で読めます）`);
  },
  missing: (numbers) => say("missing", numbers === "" ? "" : `まだ届いていない番号: ${numbers}`),
});

// What to do when the camera is refused. An app that shows pages may have none for them.
const CAMERA_PROBLEMS = {
  NotAllowedError: "カメラを使えませんでした。許可したのにこう出るときは、もう一度「カメラを入れる」を押してください。" +
    "アプリの中の画面では使えないことがあるので、Safariなどのブラウザーで開くか、「写真から」を使ってください。",
  NotFoundError: "カメラが見つかりません",
  NotReadableError: "カメラをほかのアプリが使っています",
  InvalidStateError: "このファイルは絵として読めません",
};

const CODE_TAB_PROBLEMS = { NotAllowedError: "タブを取り込めませんでした。もう一度押して、タブを選んでください。" };

// Tells each second what comes from the camera, and what to do if it is nothing.
function watch() {
  const state = camera.state();
  if (state) {
    const { width, height, stopped, ended, muted, light } = state;
    let hint = "";
    if (ended) hint = "カメラが終わりました。もう一度入れてください。";
    else if (muted) hint = "カメラが、ほかのアプリかタブに止められています。それを閉じてください。";
    else if (stopped) hint = "映像が止まっています。カメラを入れ直してください。";
    else if (width === 0 || light === null) hint = "映像がまだ届いていません。続くときは、カメラを入れ直してください。";
    else if (light < 8 && lookedAt === "camera") hint = "真っ暗な絵が届いています。レンズがふさがれていないか見てください。";
    say("camera", `${hint}${lookedAt === "tab" ? "タブの" : ""}映像 ${width}x${height}、明るさ ${light === null ? "なし" : light.toFixed(0)}/255`);
  }
  setTimeout(watch, 1000);
}

async function open(from) {
  try {
    camera.close();
    // shown before it plays, as a browser may not play what is hidden
    $("view").hidden = false;
    $("video").classList.toggle("front", from === "camera" && $("front").checked);
    $("view").classList.toggle("wide", from === "tab");
    await (from === "tab" ? camera.tab() : camera.open($("front").checked));
    lookedAt = from;
    const { stream } = camera;
    stream.getVideoTracks()[0].addEventListener("ended", () => { if (camera.stream === stream && lookedAt === "tab") close(); });
    say(from === "tab" ? "code-tab" : "look", from === "tab" ? "取り込みをやめる" : "カメラを切る");
  } catch (error) {
    close();
    throw error;
  }
}

function close() {
  camera.close();
  lookedAt = null;
  $("view").hidden = true;
  say("camera", "カメラは切っています");
  say("look", "カメラを入れる");
  say("code-tab", "タブを取り込む");
}

async function lookAt(from) {
  const now = lookedAt;
  if (now) close();
  if (now !== from) await open(from);
}

// Shows +text+ as codes.
export function showCodes(text) {
  say("problem", "");
  const how = `${$("plain").checked ? "p" : "n"}${$("lines").checked ? "l" : "w"}`;
  commands.push(`version ${$("version").value}`, `show ${how} ${text}`);
}

// Turns off the camera, which nobody sees any more. A tab goes on, as the answers to what is sent come
// from there.
export function leaveCamera() {
  if (lookedAt === "camera") close();
}

export function leaveCodes() {
  if (lookedAt) close();
  showing(false);
}

export function startCodes() {
  camera = new Camera($("video"));
  watch();
  $("back").addEventListener("click", () => turn(-1));
  $("next").addEventListener("click", () => turn(1));
  $("full").addEventListener("click", () => fill(true));
  $("show").addEventListener("click", (event) => { if (event.target !== $("full") && $("app").classList.contains("full")) fill(false); });
  window.addEventListener("resize", () => { if (shown) fill(); });
  $("stop").addEventListener("click", () => showing(false));
  $("speed").addEventListener("change", () => { if (shown) draw(); });
  $("look").addEventListener("click", attempt(CAMERA_PROBLEMS, () => lookAt("camera")));
  $("code-tab").hidden = !place.tabs;
  $("code-tab").addEventListener("click", attempt(CODE_TAB_PROBLEMS, () => lookAt("tab")));
  $("front").addEventListener("change", attempt(CAMERA_PROBLEMS, async () => { if (lookedAt === "camera") await open("camera"); }));
  $("code-file").addEventListener("change", attempt(CAMERA_PROBLEMS, async () => {
    const file = $("code-file").files[0];
    $("code-file").value = "";
    if (!file) return;
    const image = await createImageBitmap(file);
    camera.show(image, image.width, image.height);
  }));
  $("code-clear").addEventListener("click", () => {
    commands.push("forget_codes");
    $("code-log").replaceChildren();
  });
  // a phone stops the video while the page is out of sight
  document.addEventListener("visibilitychange", () => { if (!document.hidden && camera.stream) $("video").play().catch(() => {}); });
  const missing = camera.missing();
  if (missing) {
    $("look").disabled = true;
    say("camera", missing);
  }
}
