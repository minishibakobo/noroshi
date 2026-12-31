// The page of web/ in Chromium with codes and sounds that are not from it or are broken: it passes them over
// and goes on with the next.
//   node test/web_bad.js DIR PICORUBY
// DIR is build/web, and PICORUBY the one of the host build, which makes the codes and the sounds. Needs
// playwright.
const { chromium } = require("playwright");
const { execFileSync, spawn } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const [dir, ruby] = process.argv.slice(2);
const PORT = 8000 + (process.pid % 1000);
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "webbad"));
let wrong = 0;
const check = (name, expected, got) => {
  const fine = JSON.stringify(expected) === JSON.stringify(got);
  console.log(`${fine ? "ok" : "FAILED"}  ${name}${fine ? "" : `\n  expected ${JSON.stringify(expected)}\n  got      ${JSON.stringify(got)}`}`);
  if (!fine) wrong++;
};

// The bytes +text+, a string of JavaScript with a character for each, as Ruby writes them.
const ruby_ = (text) => `"${[...text].map((c) => `\\x${c.charCodeAt(0).toString(16).padStart(2, "0")}`).join("")}"`;
const SIDE = 37;
const RATE = 48000;

// What +program+ writes to the file +out+.
function made(program) {
  const file = path.join(temporary, "a.rb");
  const out = path.join(temporary, "out");
  fs.writeFileSync(file, `File.open(${JSON.stringify(out)}, "wb") { |out| ${program} }`);
  execFileSync(ruby, [file]);
  return fs.readFileSync(out);
}

const HEAD = "\0\x12\x34\0";
const CODES = {
  "a 0 alone": "\0",
  "a number and no more": `${HEAD}\x01\x01`,
  "a piece without bytes": `${HEAD}\x02\x01\0\0\x01`,
  "a piece of one byte": `${HEAD}\x03\x01\0\0\x01X`,
  "a size beyond the end": `${HEAD}\x04\x01\0\0\x01\x01\x00ok`,
  "a piece beyond the last": `${HEAD}\x05\x01\0\x05\x02abcd`,
  "bytes of any kind": "\0\xff\xfe\x80\x81\x82\x83\x84\x85\x86\x87\x88",
};
const SOUNDS = { "one byte": "X", "a 0": "\0", "no UTF-8": "\xff\xfe\x80\xc3", "a series without a number": "\xe8\xa9\xa6\xe3\x81\x97 " };

(async () => {
  const server = spawn("python3", ["-m", "http.server", String(PORT), "--directory", dir], { stdio: "ignore" });
  await new Promise((done) => setTimeout(done, 1000));
  try {
    const browser = await chromium.launch({ args: ["--autoplay-policy=no-user-gesture-required"] });
    const page = await browser.newPage();
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    await page.goto(`http://localhost:${PORT}/`);
    await page.waitForSelector("body.ready", { timeout: 30000 });
    const told = (id) => page.textContent(`#${id}`);
    const rows = (id) => page.$$eval(`#${id} span`, (all) => all.map((one) => one.textContent));

    await page.click("nav [data-mode=codes]");
    await page.click("nav [data-tab=receive]");
    // Shows a photo of the code that holds +bytes+, and whether the page has looked at it.
    const show = async (bytes) => {
      const dots = [...made(`out.write(QR::Encoder.new(version: 3).encode(${ruby_(bytes)}))`)];
      const url = await page.evaluate(([dots, side]) => {
        const canvas = document.createElement("canvas");
        canvas.width = canvas.height = side * 10;
        const context = canvas.getContext("2d");
        dots.forEach((dot, i) => { context.fillStyle = dot ? "#000" : "#fff"; context.fillRect((i % side) * 10, Math.floor(i / side) * 10, 10, 10); });
        return canvas.toDataURL();
      }, [dots, SIDE]);
      const seen = Number(await told("seen"));
      await page.setInputFiles("#code-file", { name: "a.png", mimeType: "image/png", buffer: Buffer.from(url.split(",")[1], "base64") });
      return page.waitForFunction((seen) => Number(document.getElementById("seen").textContent) > seen, seen, { timeout: 5000 }).then(() => true, () => false);
    };
    for (const [name, bytes] of Object.entries(CODES)) {
      await show(bytes);
      check(`after a code with ${name} the page looks at the next one`, true, await show(`${HEAD}\x01\x01\0\0\x01\0`));
      check("and shows nothing of it", [[], ""], [await rows("code-log"), await told("problem")]);
    }
    await show(`${HEAD}\x09\x01\0\0\x01\0\x02ok`);
    await page.waitForTimeout(300);
    check("a good code arrives after all of them", ["ok"], await rows("code-log"));

    await page.click("nav [data-mode=sound]");
    await page.click("nav [data-tab=send]");
    await page.check("#sound-inside");
    // so that the page reads at 48000 Hz
    await page.click("#send");
    await page.waitForFunction(() => document.getElementById("sound-arrived").textContent === "1", null, { timeout: 20000 }).catch(() => {});
    for (const [name, bytes] of [...Object.entries(SOUNDS), ["a good text", "ok"]]) {
      const before = Number(await told("sound-arrived"));
      const pcm = made(`out.write("\\0" * 9600 + FSK::Modulator.new(sample_rate: ${RATE}, baud: 100).modulate(HDLC::Encoder.new.encode(${ruby_(bytes)})) + "\\0" * 19200)`);
      await page.evaluate((all) => {
        const samples = new Int16Array(Uint8Array.from(atob(all), (c) => c.charCodeAt(0)).buffer);
        for (let at = 0; at < samples.length; at += 4096) window.noroshi.audio.hear(samples.slice(at, at + 4096));
      }, pcm.toString("base64"));
      const came = await page.waitForFunction((before) => Number(document.getElementById("sound-arrived").textContent) > before, before, { timeout: 15000 }).then(() => true, () => false);
      check(`a sound with ${name} arrives and the page goes on`, [true, ""], [came, await told("problem")]);
    }
    check("the good one is read as it is", "ok", (await rows("sound-log"))[0]);
    check("no error", [], errors);
    await browser.close();
  } finally {
    server.kill();
    fs.rmSync(temporary, { recursive: true, force: true });
  }
  process.exit(wrong === 0 ? 0 : 1);
})();
