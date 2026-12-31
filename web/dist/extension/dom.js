// What sound.js, codes.js and main.js share: the elements of the page, and the commands for the programs
// in Ruby.

export const $ = (id) => document.getElementById(id);
export const say = (id, text) => { $(id).textContent = text; };

// What is asked for on the page, each as "name value", for main.rb to take.
export const commands = [];

// Does +work+ and tells what went wrong, in the words of +known+ for the names of errors.
export const attempt = (known, work) => async () => {
  say("problem", "");
  try {
    await work();
  } catch (error) {
    say("problem", known[error.name] ?? `${error.name}: ${error.message}`);
  }
};

// Puts a text that arrived on top of the list +id+, with +about+ beside the time.
export function log(id, text, about) {
  const row = document.createElement("li");
  const time = document.createElement("time");
  time.textContent = `${new Date().toLocaleTimeString()}、${about}`;
  const words = document.createElement("span");
  words.textContent = text;
  row.append(time, words);
  $(id).prepend(row);
  while ($(id).children.length > 100) $(id).lastChild.remove();
}
