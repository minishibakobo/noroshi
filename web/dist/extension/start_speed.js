import { start } from "./speed.js";
import create from "./picoruby.js";
const read = async (name) => (await fetch(name)).arrayBuffer();
const [wasm, ...ruby] = await Promise.all(["picoruby.wasm", "page.rb", "speed.rb"].map(read));
start({ create, wasm, ruby: ruby.map((part) => new TextDecoder().decode(part)).join("\n") }).catch((error) => { document.getElementById("state").textContent = String(error); });
