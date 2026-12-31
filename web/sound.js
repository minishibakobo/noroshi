// Joins sound.rb to the page and to audio.js.
import { Audio } from "./audio.js";
import { $, attempt, commands, log, say } from "./dom.js";
import { place } from "./place.js";

const audio = new Audio();
let sending;
// what is heard: "microphone", "tab" or null
let heardFrom = null;

// What sound.rb calls. Bytes go through files in the memory of +module+, as a string of JavaScript is no
// bytes.
export const soundCalls = (module) => ({
  audio,
  heard: () => {
    const bytes = audio.take();
    if (bytes) module.FS.writeFile("/heard", bytes);
    return bytes !== null;
  },
  speak: (inside) => {
    const bytes = module.FS.readFile("/spoken");
    if (!inside) return audio.speak(bytes);
    // from the speaker to the microphone without air, in pieces as the microphone has them
    const samples = new Int16Array(bytes.slice().buffer);
    for (let at = 0; at < samples.length; at += 4096) audio.hear(samples.slice(at, at + 4096));
    return 0;
  },
  sound_arrived: (text, size) => log("sound-log", text, `${size}バイト`),
  sound_count: (arrived, dropped, series) => {
    say("sound-arrived", arrived);
    say("sound-dropped", dropped);
    say("series-told", series);
    $("sound-badge").textContent = arrived || "";
  },
  carrier: (on) => $("carrier").classList.toggle("on", on),
  busy: (ms, seconds) => say("busy", `音1秒の受信に${(ms / seconds).toFixed(0)}ミリ秒`),
  sending: (seconds) => {
    say("sending", `送っています（${seconds.toFixed(1)}秒）`);
    clearTimeout(sending);
    sending = setTimeout(() => say("sending", ""), seconds * 1000);
  },
  // the tones that are used now, or why they cannot be
  tuned: (mark, space, reason) => {
    if (reason === "") audio.tune(mark, space);
    say("reason", reason);
    say("tuned", `1の音 ${mark} Hz、0の音 ${space} Hz、${$("baud").value} bps`);
    $("high").hidden = Math.min(mark, space) < 10_000;
  },
});

// What to do when the microphone is refused. An app that shows pages may have none for them.
const SOUND_PROBLEMS = {
  NotAllowedError: "マイクを使えませんでした。許可したのにこう出るときは、もう一度「マイクを入れる」を押してください。" +
    "アプリの中の画面では使えないことがあるので、Safariなどのブラウザーで開くか、「録音から」を使ってください。",
  NotFoundError: "マイクが見つかりません",
  EncodingError: "このファイルは音として読めません",
};

const SOUND_TAB_PROBLEMS = {
  NotAllowedError: "タブを取り込めませんでした。もう一度押して、タブを選んでください。",
  NoSoundError: "音が入っていません。もう一度押して、タブを選び、「タブの音声も共有する」を入れてください。",
};

async function listen(from) {
  const settings = await (from === "tab" ? audio.tab() : audio.listen(!$("processed").checked));
  heardFrom = from;
  commands.push(`rate ${audio.context.sampleRate}`);
  const words = { true: "入", false: "切", undefined: "不明" };
  const done = [["エコー除去", "echoCancellation"], ["雑音抑制", "noiseSuppression"], ["自動音量", "autoGainControl"]];
  say("microphone", `${from === "tab" ? "タブの音" : settings.label || "マイク"}、${audio.context.sampleRate}Hz、${done.map(([name, key]) => `${name}${words[settings[key]]}`).join("、")}（ブラウザーの申告）`);
  say(from === "tab" ? "sound-tab" : "listen", from === "tab" ? "取り込みをやめる" : "マイクを切る");
}

// Hears a recording at the speed at which PicoRuby reads it.
async function play(file) {
  if (!file) return;
  if (audio.stream) hush();
  await audio.open();
  commands.push(`rate ${audio.context.sampleRate}`);
  say("microphone", `${file.name}を読んでいます`);
  await audio.recording(await file.arrayBuffer());
  say("microphone", `${file.name}を読み終わりました`);
}

function hush() {
  audio.silence();
  heardFrom = null;
  say("microphone", "マイクは切っています");
  say("listen", "マイクを入れる");
  say("sound-tab", "タブを取り込む");
}

async function hearFrom(from) {
  const now = heardFrom;
  if (now) hush();
  if (now !== from) await listen(from);
}

function meter() {
  const decibels = audio.level > 0 ? 20 * Math.log10(audio.level) : -90;
  $("level").value = Math.max(0, Math.min(1, (decibels + 70) / 70));
  say("decibels", audio.level > 0 ? `${decibels.toFixed(0)} dB${audio.peak > 0.98 ? "、音割れ" : ""}` : "");
  const strengths = audio.strengths();
  ["mark", "space"].forEach((name, i) => {
    const over = strengths ? Math.max(0, strengths.tones[i] - strengths.around) : 0;
    $(`${name}-strength`).value = Math.min(1, over / 60);
    say(`${name}-told`, strengths ? `${audio.tones[i]} Hz +${over.toFixed(0)} dB` : "");
  });
  setTimeout(meter, 100);
}

// The tones of 1 and 0 that the buttons set. Phones get weak above 19 kHz.
const USUAL = [1200, 2200];
const QUIET = [18000, 18500];

// Shows the tones and the speed and uses them.
function useSound({ mark, space, baud }) {
  for (const [name, tone] of [["mark", mark], ["space", space]]) $(name).value = $(`${name}-slider`).value = tone;
  $("baud").value = baud;
  changed();
}

const soundSettings = () => ({ mark: Number($("mark").value), space: Number($("space").value), baud: $("baud").value });

// Uses what the page shows now, and keeps it for the next time.
function changed() {
  const { mark, space, baud } = soundSettings();
  if (!Number.isInteger(mark) || !Number.isInteger(space) || mark < 1 || space < 1) return say("reason", "音の高さは、1からの整数で入れてください");
  commands.push(`baud ${baud}`, `tones ${mark} ${space}`);
  try {
    localStorage.setItem("noroshi-sound", JSON.stringify(soundSettings()));
  } catch { /* a page need not be allowed to keep anything */ }
}

function kept() {
  try {
    const { mark, space, baud } = JSON.parse(localStorage.getItem("noroshi-sound"));
    if (Number.isInteger(mark) && Number.isInteger(space) && ["100", "300"].includes(baud)) return { mark, space, baud };
  } catch { /* nothing was kept */ }
  return { mark: USUAL[0], space: USUAL[1], baud: "100" };
}

// Sends by sound what the command +name+ says. To be called from a click.
export const speak = (name) => attempt(SOUND_PROBLEMS, async () => {
  const inside = $("sound-inside").checked;
  commands.push(`rate ${inside && !audio.stream ? 48000 : await audio.open()}`, `inside ${inside ? 1 : 0}`, name);
})();

// Turns off the microphone and all sound.
export function leaveSound() {
  if (audio.stream) hush();
  audio.stop();
  clearTimeout(sending);
  say("sending", "");
}

export function startSound() {
  meter();
  $("series").addEventListener("click", () => speak("series 10"));
  $("listen").addEventListener("click", attempt(SOUND_PROBLEMS, () => hearFrom("microphone")));
  $("sound-tab").hidden = !place.tabs;
  $("sound-tab").addEventListener("click", attempt(SOUND_TAB_PROBLEMS, () => hearFrom("tab")));
  audio.ended = hush;
  $("sound-file").addEventListener("change", attempt(SOUND_PROBLEMS, async () => {
    const file = $("sound-file").files[0];
    await play(file);
    $("sound-file").value = "";
  }));
  $("processed").addEventListener("change", attempt(SOUND_PROBLEMS, async () => {
    if (heardFrom !== "microphone") return;
    hush();
    await listen("microphone");
  }));
  $("baud").addEventListener("change", changed);
  for (const name of ["mark", "space"]) {
    $(`${name}-slider`).addEventListener("input", () => {
      $(name).value = $(`${name}-slider`).value;
      changed();
    });
    $(name).addEventListener("input", () => {
      $(`${name}-slider`).value = $(name).value;
      changed();
    });
  }
  $("usual").addEventListener("click", () => useSound({ mark: USUAL[0], space: USUAL[1], baud: $("baud").value }));
  $("quiet").addEventListener("click", () => useSound({ mark: QUIET[0], space: QUIET[1], baud: "100" }));
  useSound(kept());
  $("sound-clear").addEventListener("click", () => {
    commands.push("forget_sounds");
    $("sound-log").replaceChildren();
  });
  const missing = audio.missing();
  if (missing) {
    $("listen").disabled = true;
    say("microphone", missing);
  }
}
