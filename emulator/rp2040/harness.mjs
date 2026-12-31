// Runs the firmware on one emulated RP2040, or on two in lockstep.
//   node harness.mjs one  <fw.bin> "<method> [heap-limit]" ...
//   node harness.mjs uart <fw.bin>          (a UART1 TX -> b UART1 RX)
//   node harness.mjs ook|morse <fw.bin>     (a GP15 -> b GP14)
import * as fs from 'node:fs';
import { RP2040, GPIOPinState } from '../../build/rp2040/js/node_modules/rp2040js/dist/esm/index.js';
import { SimulationClock } from '../../build/rp2040/js/node_modules/rp2040js/dist/esm/clock/simulation-clock.js';
import { bootromB1 } from '../../build/rp2040/js/bootrom.mjs';

function chip(name, image) {
  const clock = new SimulationClock();
  const mcu = new RP2040(clock);
  mcu.logger = { debug() {}, info() {}, warn() {}, error: (c, m) => console.error(name, c, m) };
  mcu.loadBootrom(bootromB1);
  mcu.flash.set(fs.readFileSync(image));
  mcu.core.PC = 0x10000000;
  const c = { name, mcu, clock, line: '', lines: [], on: [] };
  mcu.uart[0].onByte = (b) => {
    if (b === 13) return;
    if (b !== 10) { c.line += String.fromCharCode(b); return; }
    const line = c.line;
    c.line = '';
    c.lines.push(line);
    console.log(`[${name} ${(clock.nanos / 1e9).toFixed(4)}s] ${line}`);
    for (const f of c.on) f(line);
  };
  return c;
}

const send = (c, text) => { for (const ch of text + '\n') c.mcu.uart[0].feedByte(ch.charCodeAt(0)); };

// One instruction, or a jump over a sleep, no further than +limit+ ns.
function step(c, limit) {
  const { mcu, clock } = c;
  if (mcu.core.waiting) {
    const next = clock.nextAlarm ? clock.nanosToNextAlarm : Infinity;
    clock.tick(Math.max(8, Math.min(next, limit - clock.nanos)));
  } else {
    clock.tick((mcu.core.executeInstruction() * 1e9) / mcu.clkSys);
  }
}

// Always steps the chip that is behind, so their times differ by one step at most.
function run(chips, until, maxSeconds = 60) {
  const started = Date.now();
  while (!until()) {
    let c = chips[0];
    for (const d of chips) if (d.clock.nanos < c.clock.nanos) c = d;
    if (c.clock.nanos > maxSeconds * 1e9) throw new Error(`no end after ${maxSeconds} s of virtual time`);
    step(c, c.clock.nanos + 1000);
  }
  const virtual = Math.max(...chips.map((c) => c.clock.nanos)) / 1e9;
  console.log(`(virtual ${virtual.toFixed(3)} s, real ${((Date.now() - started) / 1000).toFixed(1)} s)`);
}

const done = (c) => c.lines.includes('DONE');
const [mode, image, ...commands] = process.argv.slice(2);

if (mode === 'one') {
  for (const command of commands) {
    const c = chip('a', image);
    c.on.push((line) => { if (line.startsWith('BOOT')) send(c, command); });
    run([c], () => done(c), 120);
  }
} else {
  const a = chip('a', image); // sends
  const b = chip('b', image); // receives
  let aBooted = false;
  let listening = false;
  let started = false;
  const start = () => {
    if (started || !aBooted || !listening) return;
    started = true;
    // the sender may be behind the receiver in time: it is stepped first then
    send(a, `${mode}_tx`);
  };
  a.on.push((line) => { if (line.startsWith('BOOT')) { aBooted = true; start(); } });
  b.on.push((line) => {
    if (line.startsWith('BOOT')) send(b, `${mode}_rx`);
    if (line === 'LISTENING') { listening = true; start(); }
  });

  if (mode === 'uart') {
    // rp2040js sends a byte the moment it is written; the wire here takes 10 bits at 115200 baud.
    let free = 0;
    let bytes = 0;
    a.mcu.uart[1].onByte = (value) => {
      free = Math.max(free, a.clock.nanos) + (10 / 115200) * 1e9;
      bytes++;
      b.clock.createAlarm(() => b.mcu.uart[1].feedByte(value)).schedule(Math.max(0, free - b.clock.nanos));
    };
    run([a, b], () => done(a) && done(b));
    console.log(`wire: ${bytes} bytes`);
  } else {
    let changes = 0;
    let last = false;
    a.mcu.gpio[15].addListener((state) => {
      const high = state === GPIOPinState.High;
      if (high === last) return;
      last = high;
      changes++;
      b.mcu.gpio[14].setInputValue(high);
    });
    run([a, b], () => done(a) && done(b));
    console.log(`wire: ${changes} level changes`);
  }
}
