// The page of web/ in Chromium, by QR codes: what one page shows is the camera of another one.
//   node test/web_qr.js DIR PICORUBY
// DIR is build/web, and PICORUBY the one of the host build, which makes the pictures bad on their way.
// Needs playwright, and zbarimg to compare with. Nothing here is Safari.
const { chromium } = require("playwright");
const { execFileSync, spawn, spawnSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const [dir, ruby] = process.argv.slice(2);
const PORT = 8000 + (process.pid % 1000);
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "webqr"));
const [WIDTH, HEIGHT, RATE] = [1280, 720, 30];
let wrong = 0;
const check = (name, expected, got) => {
  const fine = JSON.stringify(expected) === JSON.stringify(got);
  console.log(`${fine ? "ok" : "FAILED"}  ${name}${fine ? "" : `\n  expected ${JSON.stringify(expected).slice(0, 400)}\n  got      ${JSON.stringify(got).slice(0, 400)}`}`);
  if (!fine) wrong++;
};

async function open(url, video) {
  const args = video ? ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream", `--use-file-for-fake-video-capture=${video}`] : [];
  const browser = await chromium.launch({ args });
  const page = await browser.newPage({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  page.errors = [];
  page.on("pageerror", (error) => page.errors.push(error.message));
  page.on("console", (message) => message.type() === "error" && page.errors.push(message.text()));
  await page.goto(url);
  await page.waitForSelector("body.ready", { timeout: 30000 });
  await page.click("nav [data-mode=codes]");
  return { browser, page };
}

const text = (page, id) => page.textContent(`#${id}`);
const tab = (page, name) => page.click(`nav [data-tab=${name}]`);
const texts = (page) => page.$$eval("#code-log span", (all) => all.map((one) => one.textContent).reverse());
const arrive = (page, count, seconds = 20) =>
  page.waitForFunction((count) => Number(document.getElementById("code-arrived").textContent) >= count, count, { timeout: seconds * 1000 }).catch(() => {});

// Leaves the codes that are shown for the text.
async function back(page) {
  if (await page.isVisible("#stop")) await page.click("#stop");
}

// Sets +id+ and comes back.
async function set(page, id, value) {
  await tab(page, "settings");
  await page.selectOption(`#${id}`, value);
  await tab(page, "send");
}

async function clear(page) {
  // what is still shown would be read again at once
  await back(page);
  await page.waitForTimeout(100);
  await tab(page, "settings");
  await page.click("#code-clear");
  await tab(page, "send");
  await page.waitForFunction(() => document.getElementById("code-arrived").textContent === "0");
}

async function send(page, words) {
  await back(page);
  await page.fill("#text", words);
  await page.click("#send");
}

// The codes that a page shows for +words+: their side and the dots of each. +how+ are boxes to check.
async function codes(url, words, version, how = []) {
  const { browser, page } = await open(url);
  await set(page, "version", version);
  await set(page, "speed", "8");
  for (const box of how) await page.check(`#${box}`);
  await send(page, words);
  await page.waitForSelector("#code", { state: "visible" });
  const seen = await page.evaluate(async () => {
    const canvas = document.getElementById("code");
    const place = document.getElementById("place");
    const count = Number(/全部で(\d+)枚/.exec(place.textContent)?.[1] ?? 1);
    const all = new Map();
    while (all.size < count) {
      const at = Number(/の(\d+)枚目）/.exec(place.textContent)?.[1] ?? 1);
      const { data } = canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.width);
      all.set(at, Array.from({ length: canvas.width * canvas.width }, (_, i) => data[i * 4]));
      await new Promise((done) => setTimeout(done, 20));
    }
    return { side: canvas.width, pictures: Array.from({ length: count }, (_, i) => all.get(i + 1)) };
  });
  await browser.close();
  return seen;
}

// What a camera sees of the +pictures+ of +side+ by +side+ dots, one after the other and all again for each
// of the +ways+. The last answer is kept, as it takes a while.
let last = [];
function through(pictures, side, ways) {
  if (last[0] === pictures && last[1] === ways) return last[2];
  const from = path.join(temporary, "from");
  const to = path.join(temporary, "to");
  const program = path.join(temporary, "a.rb");
  fs.writeFileSync(from, Buffer.concat(pictures.map((picture) => Buffer.from(picture))));
  fs.writeFileSync(program, `white = File.open("${from}", "rb") { |f| f.read }
size = ${side * side}
File.open("${to}", "wb") do |f|
${ways.map((way) => `  (white.bytesize / size).times { |i| f.write(PictureSim::Camera.new(width: ${WIDTH}, height: ${HEIGHT}, seed: i + 1, ${way}).take(white.byteslice(i * size, size), width: ${side})) }`).join("\n")}
end`);
  execFileSync(ruby, [program]);
  last = [pictures, ways, fs.readFileSync(to)];
  return last[2];
}

// A video in which a camera with the settings +ways+, one for each round, as a hand never holds it in the
// same way for long, sees +pictures+ for +frames+ frames each. Between
// two there is one that has half of both, as a screen that is just being drawn.
function film(name, { side, pictures }, ways, frames, leave = () => false) {
  const file = path.join(temporary, `${name}.y4m`);
  const all = through(pictures, side, ways);
  const seen = Array.from({ length: pictures.length * ways.length }, (_, i) => all.subarray(i * WIDTH * HEIGHT, (i + 1) * WIDTH * HEIGHT));
  const grey = Buffer.alloc(WIDTH * HEIGHT / 2, 128);
  const out = fs.openSync(file, "w");
  fs.writeSync(out, `YUV4MPEG2 W${WIDTH} H${HEIGHT} F${RATE}:1 Ip A1:1 C420jpeg\n`);
  const write = (picture) => [Buffer.from("FRAME\n"), picture, grey].forEach((part) => fs.writeSync(out, part));
  seen.forEach((picture, i) => {
    if (leave(i % pictures.length)) return;
    for (let n = 1; n < frames; n++) write(picture);
    const half = WIDTH * HEIGHT / 2;
    write(Buffer.concat([seen[(i + 1) % seen.length].subarray(0, half), picture.subarray(half)]));
  });
  fs.closeSync(out);
  return file;
}

async function look(url, video, count, seconds, more = 0) {
  const { browser, page } = await open(url, video);
  const start = Date.now();
  await tab(page, "receive");
  await page.click("#look");
  await arrive(page, count, seconds);
  const took = (Date.now() - start) / 1000;
  // what has come goes on being shown
  await page.waitForTimeout(more * 1000);
  const result = { texts: await texts(page), missing: await text(page, "missing"), problem: await text(page, "problem"), errors: page.errors, took };
  result.told = `${took.toFixed(1)}秒、見た絵 ${await text(page, "seen")}、読めた ${await text(page, "read")}、読み損ね ${await text(page, "failed")}、${await text(page, "spent")}\n    ${await text(page, "camera")}`;
  if (process.env.PICTURE) await page.screenshot({ path: process.env.PICTURE.replace(".png", "-camera.png"), fullPage: true });
  await browser.close();
  return result;
}

(async () => {
  const server = spawn("python3", ["-m", "http.server", String(PORT), "--directory", dir], { stdio: "ignore" });
  await new Promise((done) => setTimeout(done, 1000));
  const local = `http://localhost:${PORT}/`;
  // the one file without the others beside it
  const alone = `file://${temporary}/noroshi.html`;
  fs.copyFileSync(path.join(dir, "noroshi.html"), path.join(temporary, "noroshi.html"));
  const long = Array.from({ length: 60 }, (_, i) => `${i + 1}行目。のろしを上げる。`).join("\n");
  try {
    for (const url of [local, alone]) {
      const { browser, page } = await open(url);
      const name = (url === alone ? "noroshi.html" : "index.html");
      await page.check("#code-inside");
      await page.check("#plain");
      await send(page, "のろし <b>&");
      await arrive(page, 1);
      check(`${name} reads inside the page what it shows`, [["のろし <b>&"], []], [await texts(page), page.errors]);
      const picture = path.join(temporary, "shown.png");
      await page.screenshot({ path: picture });
      if (spawnSync("zbarimg", ["--version"]).status === 0) {
        const got = execFileSync("zbarimg", ["-q", "--raw", "-Sdisable", "-Sqrcode.enable", picture], { stdio: ["ignore", "pipe", "ignore"] });
        // it takes the bytes of these letters for Shift_JIS
        check("zbarimg reads it from the screen", "のろし <b>&", execFileSync("iconv", ["-f", "UTF-8", "-t", "CP932"], { input: got }).toString().trim());
      }
      await send(page, "のろし <b>&");
      await page.waitForTimeout(500);
      check("without a number the same text is not taken for a new one", 1, (await texts(page)).length);
      await back(page);
      await page.uncheck("#plain");
      for (let i = 0; i < 2; i++) {
        await send(page, "のろし <b>&");
        await arrive(page, 2 + i);
      }
      check("with one it is", 3, (await texts(page)).length);

      await clear(page);
      await set(page, "speed", "8");
      await back(page);
      await page.check("#lines");
      await send(page, "甲\n乙\n\n甲");
      await arrive(page, 3);
      await page.waitForTimeout(1500);
      check("each line comes once, though all are shown again and again", ["甲", "乙", "甲"], await texts(page));
      await set(page, "speed", "0");
      const place = async () => /の(\d)枚目/.exec(await text(page, "place"))[1];
      const at = Number(await place());
      await page.waitForTimeout(500);
      check("by hand it stays", String(at), await place());
      await page.click("#next");
      const after = await place();
      await page.click("#back");
      check("and goes on and back", [String((at % 3) + 1), String(at)], [after, await place()]);
      await back(page);
      await page.uncheck("#lines");

      await clear(page);
      await set(page, "speed", "8");
      await send(page, long);
      await arrive(page, 1);
      check(`${name} reads a text of ${Buffer.byteLength(long)} bytes in several codes`, [long], await texts(page));
      await send(page, "a".repeat(30000));
      await page.waitForFunction(() => document.getElementById("problem").textContent !== "");
      check("a text that is too long is told", true, (await text(page, "problem")).includes("30000"));
      check("nothing is wider than a phone", true, await page.evaluate(() => document.documentElement.scrollWidth <= 390));
      if (process.env.PICTURE && url === local) await page.screenshot({ path: process.env.PICTURE, fullPage: true });
      await back(page);
      await page.uncheck("#code-inside");
      await clear(page);
      await tab(page, "receive");
      await page.setInputFiles("#code-file", picture);
      await arrive(page, 1);
      check("a photo of a screen is read", ["のろし <b>&"], await texts(page));
      await page.evaluate(() => { navigator.mediaDevices.getUserMedia = async () => { throw new DOMException("no", "NotAllowedError"); }; });
      await page.click("#look");
      await page.waitForFunction(() => document.getElementById("problem").textContent !== "");
      check("a camera that is refused is told", true, (await text(page, "problem")).includes("Safari"));
      await browser.close();
    }

    const ways = ["size: 65, turn: 6, tilt: 12, shade: 20, blur: 1, noise: 6", "size: 70, turn: -3, tilt: 8, shade: 10, blur: 1, noise: 6"];
    const way = ways.slice(0, 1);
    const short = await codes(local, "カメラで読む", "6");
    for (const url of [local, alone]) {
      const got = await look(url, film("short", short, way, 5), 1);
      check(`${(url === alone ? "noroshi.html" : "index.html")} reads by its camera what another page shows, once`, [["カメラで読む"], "", []], [got.texts, got.problem, got.errors]);
      console.log(`    ${got.told}`);
    }
    const many = await codes(local, long, "6");
    const each = 5;
    // a hand that shakes: the code is out of sight for more than a second, again and again
    const nothing = { side: short.side, pictures: [short.pictures[0], new Array(short.side ** 2).fill(255)] };
    const again = await look(local, film("again", nothing, way, 40), 1, 20, 7);
    check("a code that was out of sight does not come twice", ["カメラで読む"], again.texts);
    const other = await codes(local, "カメラで読む", "6");
    const two = await look(local, film("two", { side: short.side, pictures: [short.pictures[0], other.pictures[0]] }, way, each), 2, 20, 0);
    check("the same text and number of another page is another one", ["カメラで読む", "カメラで読む"], two.texts);
    const lines = await codes(local, "一\n二\n三\n四\n五", "3", ["lines"]);
    const some = await look(local, film("some", lines, way, each, (i) => i === 1 || i === 2), 3, 20, 3);
    check("and which numbers are missing is told", [["一", "五", "四"], true], [some.texts.sort(), some.missing.endsWith(": 2〜3")]);
    const all = await look(local, film("many", many, ways, each), 1, 60);
    check(`and a text in ${many.pictures.length} codes`, [[long], "", []], [all.texts, all.problem, all.errors]);
    console.log(`    ${all.told}`);
    const less = await look(local, film("less", many, ways, each, (i) => i % 6 === 2), 1, 60);
    check("and also if some of them never come", [[long]], [less.texts]);
    console.log(`    ${less.told}`);
  } finally {
    server.kill();
    fs.rmSync(temporary, { recursive: true });
  }
  process.exit(wrong ? 1 : 0);
})();
