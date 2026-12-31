import { start } from "./main.js";
import create from "./picoruby.js";
const read = async (name) => (await fetch(name)).arrayBuffer();
const programs = ["page.rb", "sound.rb", "codes.rb", "main.rb"];
const [wasm, ...ruby] = await Promise.all(["picoruby.wasm", ...programs].map(read));
start({ create, wasm, ruby: ruby.map((part) => new TextDecoder().decode(part)).join("\n") }).catch((error) => { document.getElementById("state").textContent = String(error); });
