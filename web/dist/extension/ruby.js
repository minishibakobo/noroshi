// PicoRuby in a page: boot starts it, and run lets a program of it run beside the page.

// +create+ is the script of PicoRuby and +wasm+ its bytes.
export async function boot({ create, wasm }) {
  // from the bytes that are here already: a page may not be allowed to fetch
  const instantiateWasm = (imports, done) => {
    WebAssembly.instantiate(wasm, imports).then(({ instance, module }) => done(instance, module));
    return {};
  };
  const module = await create({ instantiateWasm, print: (text) => console.log(text), printErr: (text) => console.warn(text) });
  if (module.ccall("picorb_init", "number", [], []) !== 0) throw new Error("PicoRuby does not start");
  return module;
}

// Starts the program +source+ and gives the tasks of PicoRuby a tick each 4 ms and up to 12 ms of
// work at a time.
export function run(module, source) {
  const size = module.lengthBytesUTF8(source) + 1;
  const at = module._malloc(size);
  module.stringToUTF8(source, at, size);
  module.ccall("picorb_create_task", "number", ["number"], [at]);

  const turn = (last) => {
    const now = performance.now();
    // what is missed while the page is hidden is not made up for
    for (let i = 0; now - last >= 4; last += 4) if (i++ < 50) module._mrb_tick_wasm();
    let working = true;
    while (working && performance.now() - now < 12) working = module._mrb_run_step_status() === 1;
    setTimeout(() => turn(last), working ? 0 : 8);
  };
  turn(performance.now());
}
