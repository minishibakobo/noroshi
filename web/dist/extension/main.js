// Starts PicoRuby and the page, and turns from one view to another: sound or QR codes, and of each to
// send, to receive or to set.
import { codeCalls, leaveCamera, leaveCodes, showCodes, startCodes } from "./codes.js";
import { $, commands, say } from "./dom.js";
import { place } from "./place.js";
import { boot, run } from "./ruby.js";
import { leaveSound, soundCalls, speak, startSound } from "./sound.js";

const app = $("app");

// Turns to the view +mode+ and +tab+. What goes on out of sight ends: the microphone may stay on while
// the same page sends by sound, to hear itself.
function turnTo(mode, tab) {
  if (mode !== app.dataset.mode) mode === "sound" ? leaveCodes() : leaveSound();
  if (tab !== "receive") leaveCamera();
  app.dataset.mode = mode;
  app.dataset.tab = tab;
  for (const button of document.querySelectorAll("nav button")) {
    button.setAttribute("aria-pressed", button.dataset.mode === mode || button.dataset.tab === tab);
  }
  say("problem", "");
}

// Keeps the page as large as what the keyboard leaves of the screen, and at its place. In a frame of
// another page Safari does not tell of the keyboard; there it helps that the text and its button are at
// the top.
function fit() {
  const { height, offsetTop } = window.visualViewport;
  app.style.height = `${height}px`;
  app.style.transform = `translateY(${offsetTop}px)`;
}

// +parts+ are the script and the bytes of PicoRuby and the source of the programs in Ruby.
export async function start({ create, wasm, ruby }) {
  const module = await boot({ create, wasm });
  place.start();
  startSound();
  startCodes();
  window.noroshi = {
    now: () => performance.now(),
    // the next thing that was asked for on the page, as "name value", or ""
    command: () => commands.shift() ?? "",
    problem: (text) => say("problem", text),
    ready: () => document.body.classList.add("ready"),
    ...soundCalls(module),
    ...codeCalls(module),
  };
  run(module, ruby);

  for (const button of document.querySelectorAll("nav button")) {
    button.addEventListener("click", () => turnTo(button.dataset.mode ?? app.dataset.mode, button.dataset.tab ?? app.dataset.tab));
  }
  // a button and no form: the key that ends a word of Japanese must not send it
  $("send").addEventListener("click", () => {
    $("text").blur();
    app.dataset.mode === "sound" ? speak(`say ${$("text").value}`) : showCodes($("text").value);
  });
  $("text").addEventListener("focus", () => app.classList.add("typing"));
  $("text").addEventListener("blur", () => {
    app.classList.remove("typing");
    window.scrollTo(0, 0);
  });
  // or the text would lose the keyboard before the button is pressed, and the button move away
  for (const id of ["send", "series"]) $(id).addEventListener("pointerdown", (event) => event.preventDefault());
  $("series").addEventListener("click", () => $("text").blur());
  if (window.visualViewport) {
    window.visualViewport.addEventListener("resize", fit);
    window.visualViewport.addEventListener("scroll", fit);
    fit();
  }
}
