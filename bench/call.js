// Measures how many bytes a second a call carries: speed.html sends through a call between two pages of
// ours, see test/call.js, and takes the tab of the other side. It is not Google Meet.
//   node bench/call.js EXTENSION PAGE PICORUBY OUT [PART]
// OUT gets a line of JSON for each run. Runs that are there already are not made again. PART is the
// beginning of the names of the runs to make. bench/call_table.rb makes tables of OUT.
const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const { ALLOWED, begin, browser, end, errors, join, open, panel, sleep, temporary } = require("../test/call.js");

const [ruby, out, part = ""] = process.argv.slice(4);
const SECONDS = Number(process.env.SECONDS || 10);
const TIMES = Number(process.env.TIMES || 3);

// What the documents of Google tell of Meet: 720p takes up to 1.7 Mbps from a camera and 750 to 1500 kbps
// from a shared screen, and sound 12 kbps on average and up to 100. The codecs are Opus, and AV1, VP9 or VP8.
const USUAL = { audio: 32, video: 1500, scale: 1, codec: "VP9", stereo: false, silent: false };
const runs = [];
const add = (name, way, what, call = {}) => {
  for (let time = 1; time <= TIMES; time++) runs.push({ name, way, time, ...what, call: { ...USUAL, ...call } });
};

const sound = (baud, more = {}) => ({ kind: "sound", baud, size: { 100: 16, 300: 32 }[baud] ?? 64, ...more });
const codes = (version, tiles, rate) => ({ kind: "codes", version, tiles, rate });
// What is of use in a call, not where it breaks: sound that a poor call still carries and that a good one
// does, with and without what makes voices clear, and one or two codes in a picture.
for (const way of ["tab", "device"]) {
  for (const baud of [300, 1200]) add("sound-baud", way, sound(baud));
  add("sound-call", way, sound(300), { audio: 12 });
  for (const baud of [1200, 2400]) add("sound-call", way, sound(baud), { audio: 64 });
  for (const [version, tiles, rate] of [[6, 1, 8], [10, 1, 15], [10, 2, 15]]) add("codes-size", way, codes(version, tiles, rate));
  for (const call of [{ codec: "VP8" }, { codec: "AV1" }, { video: 500, scale: 2 }]) add("codes-call", way, codes(10, 1, 8), call);
  add("codes-call", way, codes(10, 2, 15), { codec: "AV1" });
}
add("sound-voice", "tab", sound(300, { processed: true }));
// all once, then all again, so that what changes with time does not fall on some alone
runs.sort((a, b) => a.time - b.time);

const key = ({ name, way, time, kind, call, version, tiles, rate, baud, size, processed }) =>
  JSON.stringify([name, way, time, kind, kind === "codes" ? { version, tiles, rate } : { baud, size, processed }, call]);

// The sound of a minute as a file, for a microphone that hears it.
function file(baud, size, tones) {
  const wav = path.join(temporary, `${baud}.wav`);
  if (fs.existsSync(wav)) return wav;
  const classes = fs.readFileSync(path.join(__dirname, "../web/speed/speed.rb"), "utf8").split("codes = Codes.new")[0];
  const program = path.join(temporary, "file.rb");
  fs.writeFileSync(program, `class PAGE
  def self.play(_, seconds) = @seconds = seconds
  def self.seconds = @seconds
end
${classes}
sounds = Sounds.new
sounds.tune(48_000, ${baud}, ${tones.join(", ")}, 20)
File.open("${wav}", "wb") do |file|
  wav = WAV::Writer.new(file, sample_rate: 48_000)
  at = 0
  while at < 60_000
    sounds.make(${size}, at)
    at += (PAGE.seconds * 1000).to_i
    wav.write(File.open("/spoken", "rb") { |spoken| spoken.read })
  end
  wav.close
end`.replaceAll('"/spoken"', JSON.stringify(path.join(temporary, "spoken"))));
  execFileSync(ruby, [program]);
  return wav;
}
const TONES = { 100: [1200, 2200], 300: [1200, 2100], 1200: [1200, 2400], 2400: [1200, 3600] };

async function set(page, { kind, version, tiles, rate, baud, size }) {
  await page.selectOption("#kind", kind);
  for (const [id, value] of Object.entries({ version, tiles, rate, baud, size })) {
    if (value === undefined) continue;
    // the page does not offer all that is tried here
    await page.$eval(`#${id}`, (list, value) => { if (![...list.options].some((one) => one.value === value)) list.add(new Option(value)); list.value = value; }, String(value));
  }
}

// Without a call: the receiver takes the tab of the sender, so that neither WebRTC nor a codec is between.
async function direct(here, run) {
  const { kind } = run;
  const near = await browser({ flags: ["--auto-select-tab-capture-source-by-title=SENDER"] });
  try {
    const sender = await open(near, `${here}/speed.html`);
    await sender.evaluate(() => { document.title = "SENDER"; });
    const receiver = await open(near, `${here}/speed.html`);
    for (const page of [sender, receiver]) {
      await page.waitForSelector("body.ready", { timeout: 30000 });
      await set(page, run);
    }
    await sender.click("#send");
    if (kind === "codes") await sender.waitForSelector("body.showing", { timeout: 600000 });
    await receiver.click("#take");
    await receiver.waitForFunction(() => document.getElementById("take").textContent === "取り込みをやめる", null, { timeout: 20000 });
    await sleep(3000);
    await receiver.evaluate(() => speed.forget());
    const seconds = kind === "sound" && run.baud < 600 ? SECONDS * 3 : SECONDS;
    await sleep(seconds * 1000);
    return { ...run, seconds, result: await receiver.evaluate(() => speed.result()), making: await sender.evaluate(() => speed.making()), told: {} };
  } finally {
    await near.close();
  }
}

async function measure(here, run) {
  const { way, kind, call, processed = false } = run;
  if (way === "direct") return direct(here, run);
  const flags = way === "microphone" ? [ALLOWED, `--use-file-for-fake-audio-capture=${file(run.baud, run.size, TONES[run.baud])}`]
    : way === "tab" ? [ALLOWED, "--auto-select-tab-capture-source-by-title=noroshi speed"] : [ALLOWED];
  const [near, far] = [await browser({ flags }), await browser({ flags: ["--auto-select-tab-capture-source-by-title=ROOM"] })];
  try {
    let sender = null;
    if (way === "tab") sender = await open(near, `${here}/speed.html`);
    const from = await open(near, `${here}/room`);
    if (way === "device") sender = await panel(near, from, "speed.html");
    const to = await open(far, `${here}/room`);
    const receiver = await open(far, `${here}/speed.html`);
    for (const page of [sender, receiver]) {
      await page?.waitForSelector("body.ready", { timeout: 30000 });
      if (page) await set(page, run);
    }
    // the codes are made before the call begins
    if (kind === "codes") {
      await sender.click("#send");
      await sender.waitForSelector("body.showing", { timeout: 600000 });
    }
    if (way === "tab") await from.evaluate((processed) => present(processed).then(() => null), processed);
    if (way === "device") await from.evaluate(() => choose("noroshi").then(() => null));
    if (way === "microphone") await from.evaluate((processed) => plain(processed).then(() => null), processed);
    if (way === "device" && kind === "sound") await sender.waitForFunction(() => document.getElementById("device").textContent.includes("マイク 使用中"));
    await join(from, to, call);
    await receiver.click("#take");
    await receiver.waitForFunction(() => document.getElementById("take").textContent === "取り込みをやめる", null, { timeout: 20000 });
    if (kind === "sound") await sender?.click("#send");
    // the browser begins with a small picture and makes it larger as the way allows
    await sleep(kind === "codes" ? 8000 : 3000);
    const all = () => Promise.all([from, to].map((page) => page.evaluate(() => stats())));
    const before = await all();
    await receiver.evaluate(() => speed.forget());
    // a slow speed has few messages
    const seconds = kind === "sound" && run.baud < 600 ? SECONDS * 3 : SECONDS;
    await sleep(seconds * 1000);
    const result = await receiver.evaluate(() => speed.result());
    const after = await all();
    const { arrived, found, read, dropped } = await receiver.evaluate(() => { const { arrived, found, read, dropped } = speed.count(); return { arrived, found, read, dropped }; });
    if (kind === "codes") {
      const sent = await sender.evaluate(() => speed.sent());
      const delays = arrived.map(({ number, at }) => at - (sent.findLast(([first, when]) => first === number - (number % run.tiles) && when <= at)?.[1] ?? NaN)).filter((ms) => ms < 5000);
      result.delay = delays.sort((a, b) => a - b)[delays.length >> 1] ?? null;
      result.making = await sender.evaluate(() => speed.making());
    } else if (way === "microphone") result.delay = result.wait = null;
    const rose = (side, name) => (after[side][kind === "sound" ? "audio" : "video"][name] ?? 0) - (before[side][kind === "sound" ? "audio" : "video"][name] ?? 0);
    const [there, here_] = after.map((one) => one[kind === "sound" ? "audio" : "video"]);
    const told = { codec: there.codec, kbps: (rose(0, "bytesSent") * 8) / 1000 / seconds, lost: rose(1, "packetsLost") };
    if (kind === "sound") Object.assign(told, { stretched: rose(1, "insertedSamplesForDeceleration") + rose(1, "removedSamplesForAcceleration") });
    else Object.assign(told, { width: there.frameWidth, height: there.frameHeight, sent: rose(0, "framesSent") / seconds, shown: rose(1, "framesDecoded") / seconds, held: there.qualityLimitationReason });
    return { ...run, seconds, result, found, read, dropped, told };
  } finally {
    await Promise.all([near.close(), far.close()]);
  }
}

(async () => {
  const here = await begin();
  const lines = fs.existsSync(out) ? fs.readFileSync(out, "utf8").trim().split("\n").filter(Boolean).map((line) => JSON.parse(line)) : [];
  const there = new Set(lines.map((line) => line.key));
  // what did not carry a single message the first time is not tried again
  const lost = new Set(lines.filter((line) => line.result.messages === 0).map((line) => key({ ...line, time: 1 })));
  const open_ = runs.filter((run) => run.name.startsWith(part) && !there.has(key(run)));
  for (const [i, run] of open_.entries()) {
    if (lost.has(key({ ...run, time: 1 }))) continue;
    errors.length = 0;
    let line;
    try {
      line = await measure(here, run);
    } catch (error) {
      console.log(`failed: ${key(run)}\n${error.message.split("\n")[0]}`);
      continue;
    }
    if (line.result.messages === 0) lost.add(key({ ...run, time: 1 }));
    fs.appendFileSync(out, `${JSON.stringify({ key: key(run), ...line, errors })}\n`);
    console.log(`${i + 1}/${open_.length} ${key(run)}: ${line.result.bytes.toFixed(1)} B/s, ${(line.result.share * 100).toFixed(0)}%, ${line.result.delay} ms, ${errors.length} errors`);
  }
  end();
  process.exit(0);
})();
