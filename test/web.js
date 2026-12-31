// The page of web/ in Chromium, by sound: one page speaks, and what it spoke is the microphone of another one.
//   node test/web.js DIR PICORUBY
// DIR is build/web, and PICORUBY the one of the host build, which makes the sound bad on its way.
// Needs playwright. Nothing here is Safari.
const { chromium } = require("playwright");
const { execFileSync, spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const [dir, ruby] = process.argv.slice(2);
const PORT = 8000 + (process.pid % 1000);
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "web"));
let wrong = 0;
const check = (name, expected, got) => {
  const fine = JSON.stringify(expected) === JSON.stringify(got);
  console.log(`${fine ? "ok" : "FAILED"}  ${name}${fine ? "" : `\n  expected ${JSON.stringify(expected)}\n  got      ${JSON.stringify(got)}`}`);
  if (!fine) wrong++;
};

// Writes +samples+ as the WAV file +file+.
function wav(file, samples, rate) {
  const head = Buffer.alloc(44);
  const size = samples.length * 2;
  head.write("RIFF", 0);
  head.writeUInt32LE(36 + size, 4);
  head.write("WAVEfmt ", 8);
  head.writeUInt32LE(16, 16);
  head.writeUInt16LE(1, 20);
  head.writeUInt16LE(1, 22);
  head.writeUInt32LE(rate, 24);
  head.writeUInt32LE(rate * 2, 28);
  head.writeUInt16LE(2, 32);
  head.writeUInt16LE(16, 34);
  head.write("data", 36);
  head.writeUInt32LE(size, 40);
  fs.writeFileSync(file, Buffer.concat([head, Buffer.from(Int16Array.from(samples).buffer)]));
}

async function open(url, sound) {
  const args = ["--autoplay-policy=user-gesture-required"];
  if (sound) args.push("--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream", `--use-file-for-fake-audio-capture=${sound}%noloop`);
  const browser = await chromium.launch({ args });
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } });
  page.errors = [];
  page.on("pageerror", (error) => page.errors.push(error.message));
  page.on("console", (message) => message.type() === "error" && page.errors.push(message.text()));
  await page.goto(url);
  await page.waitForSelector("body.ready", { timeout: 30000 });
  return { browser, page };
}

const counts = (page) => page.evaluate(() => [document.getElementById("sound-arrived").textContent, document.getElementById("sound-dropped").textContent].map(Number));
const texts = (page) => page.$$eval("#sound-log span", (all) => all.map((one) => one.textContent).reverse());
const text = (page, id) => page.textContent(`#${id}`);
const tab = (page, name) => page.click(`nav [data-tab=${name}]`);

// What a page speaks for the +texts+, or for a series if there are none.
async function speak(url, words, { baud, quiet = false } = {}) {
  const { browser, page } = await open(url);
  await tab(page, "settings");
  if (quiet) await page.click("#quiet");
  if (baud) await page.selectOption("#baud", baud);
  await tab(page, "send");
  await page.evaluate(() => {
    window.all = [];
    window.noroshi.audio.spoken = (samples) => { for (const v of samples) window.all.push(v); };
  });
  for (const one of words ?? []) {
    await page.fill("#text", one);
    await page.click("#send");
    await page.waitForTimeout(300);
  }
  if (!words) await page.click("#series");
  await page.waitForTimeout(1500);
  // as they leave the page, after what it does for high tones
  const [samples, rate] = await page.evaluate(async () => {
    const { sampleRate } = window.noroshi.audio.context;
    const context = new OfflineAudioContext(1, window.all.length, sampleRate);
    window.noroshi.audio.play(context, Int16Array.from(window.all), 0);
    const heard = (await context.startRendering()).getChannelData(0);
    return [Array.from(heard, (v) => Math.max(-32768, Math.min(32767, Math.round(v * 32768)))), sampleRate];
  });
  const problem = await text(page, "problem");
  await browser.close();
  return { samples, rate, problem, errors: page.errors };
}

// Lets +samples+ go through SoundSim with the settings +way+.
function through(samples, rate, way) {
  const [from, to, program] = ["from", "to", "a.rb"].map((name) => path.join(temporary, name));
  fs.writeFileSync(from, Buffer.from(Int16Array.from(samples).buffer));
  fs.writeFileSync(program, `pcm = File.open("${from}", "rb") { |f| f.read }
out = SoundSim::Path.new(sample_rate: ${rate}, ${way}).pass(pcm)
File.open("${to}", "wb") { |f| f.write(out) }`);
  execFileSync(ruby, [program]);
  const bytes = fs.readFileSync(to);
  return new Int16Array(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length));
}

// How many silences of 9 to 11 ms +samples+ have between sounds.
function silences(samples, rate) {
  let count = 0;
  let quiet = 0;
  for (const v of samples) {
    if (v === 0) {
      quiet++;
      continue;
    }
    if (quiet > rate * 0.009 && quiet < rate * 0.011) count++;
    quiet = 0;
  }
  return count;
}

// The strength of +samples+ from +from+ to +to+ Hz against all of it, in dB, where they are strongest.
function part(samples, rate, from, to) {
  const size = 4096;
  let most = 0;
  let all = 0;
  for (let at = 0; at + size <= samples.length; at += size / 2) {
    const real = Array.from({ length: size }, (_, i) => samples[at + i] * (0.5 - 0.5 * Math.cos((2 * Math.PI * i) / size)));
    const power = spectrum(real);
    const wide = rate / size;
    const sum = (a, b) => power.slice(Math.round(a / wide), Math.round(b / wide)).reduce((total, v) => total + v, 0);
    most = Math.max(most, sum(from, to));
    all = Math.max(all, sum(0, rate / 2));
  }
  return 10 * Math.log10(most / all);
}

// The power at each step of the frequency, by the transform of Cooley and Tukey.
function spectrum(values) {
  const turn = (re, im) => {
    const n = re.length;
    if (n === 1) return [re, im];
    const half = (list, odd) => list.filter((_, i) => i % 2 === odd);
    const [er, ei] = turn(half(re, 0), half(im, 0));
    const [or, oi] = turn(half(re, 1), half(im, 1));
    const outRe = new Array(n);
    const outIm = new Array(n);
    for (let k = 0; k < n / 2; k++) {
      const c = Math.cos((-2 * Math.PI * k) / n);
      const s = Math.sin((-2 * Math.PI * k) / n);
      const [r, i] = [c * or[k] - s * oi[k], c * oi[k] + s * or[k]];
      [outRe[k], outIm[k], outRe[k + n / 2], outIm[k + n / 2]] = [er[k] + r, ei[k] + i, er[k] - r, ei[k] - i];
    }
    return [outRe, outIm];
  };
  const [re, im] = turn(values, new Array(values.length).fill(0));
  return re.map((v, i) => v * v + im[i] * im[i]);
}

// What a page hears of +samples+.
async function hear(url, samples, rate, { processed = false, baud, quiet = false } = {}) {
  for (let i = 0; i < 4; i++) {
    const result = await hearOnce(url, samples, rate, { processed, baud, quiet });
    // with noise around there is no silence to tell the holes by
    if (processed || (quiet && (result.texts.length > 1 || i === 3)) || result.holes === 0) return result;
    console.log(`    again: the imitated microphone of Chromium left out sound ${result.holes} times, as it does on a busy computer`);
  }
  throw new Error("the imitated microphone never gave the whole sound");
}

async function hearOnce(url, samples, rate, { processed, baud, quiet }) {
  const file = path.join(temporary, "heard.wav");
  // the page needs a moment before the first sound and after the last
  wav(file, [...new Array(rate).fill(0), ...samples, ...new Array(rate).fill(0)], rate);
  const { browser, page } = await open(url, file);
  await tab(page, "settings");
  if (quiet) await page.click("#quiet");
  if (baud) await page.selectOption("#baud", baud);
  if (processed) await page.check("#processed");
  await tab(page, "receive");
  await page.evaluate(() => {
    window.record = [];
    const audio = window.noroshi.audio;
    const hear = audio.hear.bind(audio);
    audio.hear = (samples) => {
      for (const v of samples) window.record.push(v);
      hear(samples);
    };
  });
  await page.click("#listen");
  await page.waitForTimeout(Math.min(3, samples.length / rate / 2 + 1) * 1000);
  const strengths = [await text(page, "mark-told"), await text(page, "space-told")];
  await page.waitForTimeout((samples.length / rate + 1) * 1000);
  const result = { strengths, counts: await counts(page), texts: await texts(page), microphone: await text(page, "microphone"), series: await text(page, "series-told"),
    speed: await text(page, "busy"), problem: await text(page, "problem"), errors: page.errors };
  // silences of 10 ms that were not in the sound
  result.holes = silences(await page.evaluate(() => window.record), rate) - silences(samples, rate);
  await browser.close();
  return result;
}

(async () => {
  const server = spawn("python3", ["-m", "http.server", String(PORT), "--directory", dir, "--bind", "0.0.0.0"], { stdio: "ignore" });
  await new Promise((done) => setTimeout(done, 1000));
  const local = `http://localhost:${PORT}/`;
  // the one file without the others beside it
  const alone = path.join(temporary, "alone");
  fs.mkdirSync(alone);
  fs.copyFileSync(path.join(dir, "noroshi.html"), path.join(alone, "noroshi.html"));
  try {
    // in one page, without a sound
    for (const name of ["index.html", "noroshi.html"]) {
      const { browser, page } = await open(name === "noroshi.html" ? `file://${alone}/${name}` : local + name);
      await page.check("#sound-inside");
      await page.fill("#text", "のろし <b>&");
      await page.click("#send");
      await page.waitForFunction(() => document.getElementById("sound-arrived").textContent === "1", null, { timeout: 20000 });
      check(`${name} receives inside the page what it sends`, [["のろし <b>&"], [1, 0], []], [await texts(page), await counts(page), page.errors]);
      await page.fill("#text", "a".repeat(257));
      await page.click("#send");
      await page.waitForFunction(() => document.getElementById("problem").textContent !== "");
      check("a text that is too long is told", true, (await text(page, "problem")).includes("257"));
      const narrow = await page.evaluate(() => document.documentElement.scrollWidth <= 390);
      check("nothing is wider than a phone", true, narrow);
      if (name === "index.html" && process.env.PICTURE) await page.screenshot({ path: process.env.PICTURE, fullPage: true });
      await browser.close();
    }

    // over the network without https a page may speak, but not hear
    const address = Object.values(os.networkInterfaces()).flat().find((one) => one.family === "IPv4" && !one.internal)?.address;
    const words = ["のろし", "2通目です。0123456789"];
    const far = await speak(address ? `http://${address}:${PORT}/` : local, words);
    check(`a page of ${address ? "http and another host" : "localhost"} speaks`, ["", [], true], [far.problem, far.errors, far.samples.length > far.rate * 4]);
    if (address) {
      const { browser, page } = await open(`http://${address}:${PORT}/`);
      check("and tells that it has no microphone", [true, true], [await page.$eval("#listen", (button) => button.disabled), (await text(page, "microphone")).includes("https")]);
      await browser.close();
    }

    const clean = await hear(local, far.samples, far.rate);
    check("the other page hears it by its microphone", [words, [2, 0], "", []], [clean.texts, clean.counts, clean.problem, clean.errors]);
    console.log(`    ${clean.microphone}\n    ${clean.speed}`);

    const file = `file://${alone}/noroshi.html`;
    check("the one file does so when it is opened from the disk", [words, "", []], await hear(file, far.samples, far.rate).then((it) => [it.texts, it.problem, it.errors]));

    {
      const recording = path.join(temporary, "recording.wav");
      wav(recording, far.samples, far.rate);
      const { browser, page } = await open(`${local}noroshi.html`);
      await tab(page, "receive");
      await page.evaluate(() => { navigator.mediaDevices.getUserMedia = async () => { throw new DOMException("no", "NotAllowedError"); }; });
      await page.click("#listen");
      await page.waitForFunction(() => document.getElementById("problem").textContent !== "");
      check("a microphone that is refused is told", true, (await text(page, "problem")).includes("Safari"));
      await page.setInputFiles("#sound-file", recording);
      await page.waitForFunction(() => document.getElementById("sound-arrived").textContent === "2", null, { timeout: 30000 }).catch(() => {});
      check("a recording is heard instead", words, await texts(page));
      await browser.close();
    }

    // tones that are hard to hear
    {
      const quiet = await speak(local, words, { quiet: true });
      const audible = part(quiet.samples, quiet.rate, 100, 15000);
      check("of tones of 18 kHz nothing that can be heard is left over", ["", true], [quiet.problem, audible < -60]);
      console.log(`    below 15 kHz ${audible.toFixed(0)} dB`);
      // weak, with voices that are louder in the room
      let voice = 0;
      const room = quiet.samples.map((v, i) => {
        voice += (Math.sin((2 * Math.PI * (200 + 150 * Math.sin(i / 9000)) * i) / quiet.rate) * 3000 + ((i * 7919) % 4001) - 2000 - voice) * 0.2;
        return Math.round(v * 0.03 + voice);
      });
      const heard = await hear(local, room, quiet.rate, { quiet: true });
      check("and they arrive below voices", [words, []], [heard.texts, heard.errors]);
      check("and it tells how strong both are", [true, true], heard.strengths.map((told) => Number(/\+(\d+) dB/.exec(told)?.[1]) > 15));
      console.log(`    ${heard.strengths.join("、")}`);

      const { browser, page } = await open(local);
      await tab(page, "settings");
      const values = () => page.evaluate(() => ["mark", "mark-slider", "space", "space-slider"].map((id) => Number(document.getElementById(id).value)));
      check("at first the tones are the usual ones", [1200, 1200, 2200, 2200], await values());
      await page.click("#quiet");
      await page.fill("#mark", "17950");
      await page.$eval("#space-slider", (slider) => { slider.value = 18600; slider.dispatchEvent(new Event("input")); });
      check("a number moves its slider, and a slider its number", [17950, 17950, 18600, 18600], await values());
      await page.reload();
      await page.waitForSelector("body.ready");
      check("they are there again when the page is loaded again", [17950, 17950, 18600, 18600], await values());
      await tab(page, "send");
      await page.check("#sound-inside");
      await page.click("#send");
      await page.waitForFunction(() => document.getElementById("sound-arrived").textContent === "1", null, { timeout: 20000 }).catch(() => {});
      check("and are used", ["のろし"], await texts(page));
      await tab(page, "settings");
      for (const [tone, word] of [["24000", "23999"], ["150", "200"], ["18550", "近すぎます"], ["", "整数"]]) {
        await page.fill("#mark", tone);
        await page.waitForTimeout(300);
        check(`a tone of "${tone}" is refused with the reason`, true, (await text(page, "reason")).includes(word));
      }
      await page.fill("#mark", "24000");
      await tab(page, "send");
      await page.click("#send");
      await page.waitForFunction(() => document.getElementById("problem").textContent !== "");
      check("and nothing is sent with it", ["1", true], [await text(page, "sound-arrived"), (await text(page, "problem")).includes("23999")]);
      await tab(page, "settings");
      await page.click("#usual");
      await page.waitForFunction(() => document.getElementById("reason").textContent === "");
      check("the usual tones are back", [1200, 1200, 2200, 2200], await values());
      await browser.close();
    }

    const fast = await speak(local, words, { baud: "300" });
    check("and at 300 bps", words, (await hear(local, fast.samples, fast.rate, { baud: "300" })).texts);

    const series = await speak(local, null, { baud: "300" });
    const bad = through(series.samples, series.rate, "seed: 3, gain: 40, noise: 1500, echo: 30, echo_us: 5000, gap_ms: 60, gap_every_ms: 2500");
    const rough = await hear(local, bad, series.rate, { baud: "300" });
    check("of ten through a bad room it counts those that are there", [true, true], [rough.counts[0] > 1 && rough.counts[0] < 10, rough.series.includes(`${rough.counts[0]}通`)]);
    console.log(`    ${rough.series} 壊れて捨てた ${rough.counts[1]}`);

    // what the processing for voices makes of it
    const tidy = await hear(local, far.samples, far.rate, { processed: true });
    console.log(`with the processing for voices: ${tidy.counts[0]} of 2 arrive\n    ${tidy.microphone}`);
  } finally {
    server.kill();
    fs.rmSync(temporary, { recursive: true });
  }
  process.exit(wrong ? 1 : 0);
})();
