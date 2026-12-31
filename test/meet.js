// Texts through a call between two pages, in Chromium: see call.js. It is not Google Meet.
//   node test/meet.js EXTENSION PAGE check|quality|load
// check tries both ways once, quality counts what arrives as the call gets narrower, and load lets
// it run for $MINUTES. check needs a display, such as xvfb-run gives, as Chromium
// has a side panel only with one.
const { NAME, begin, browser, end, errors, join, open, panel, sleep } = require("./call.js");

const mode = process.argv[4];
let here;
let wrong = 0;
const check = (name, expected, got) => {
  const fine = JSON.stringify(expected) === JSON.stringify(got);
  console.log(`${fine ? "ok" : "FAILED"}  ${name}${fine ? "" : `\n  expected ${JSON.stringify(expected).slice(0, 400)}\n  got      ${JSON.stringify(got).slice(0, 400)}`}`);
  if (!fine) wrong++;
};

const turn = async (one, kind, tab) => { await one.click(`nav [data-mode=${kind}]`); await one.click(`nav [data-tab=${tab}]`); };
const texts = (one, id) => one.$$eval(`#${id} span`, (all) => all.map((span) => span.textContent).reverse());
const told = (one, id) => one.textContent(`#${id}`);

// Two sides, of which the first speaks through the devices of the extension.
async function call(limits) {
  const contexts = [await browser(), await browser()];
  const rooms = await Promise.all(contexts.map((context) => open(context, `${here}/room`)));
  const sender = await panel(contexts[0], rooms[0]);
  await rooms[0].evaluate(() => choose("noroshi").then(() => null));
  await join(rooms[0], rooms[1], limits);
  const receiver = await panel(contexts[1], rooms[1]);
  return { contexts, rooms, sender, receiver, end: () => Promise.all(contexts.map((context) => context.close())) };
}

// The numbers of 10 texts that arrive by sound.
async function sound({ sender, receiver }, baud) {
  for (const one of [sender, receiver]) {
    await turn(one, "sound", "settings");
    await one.selectOption("#baud", baud);
    await one.click("#sound-clear");
  }
  await turn(receiver, "sound", "receive");
  await receiver.click("#sound-tab");
  await receiver.waitForFunction(() => document.getElementById("sound-tab").textContent === "取り込みをやめる", null, { timeout: 10000 }).catch(async () => { throw new Error(`the tab is not taken: ${await told(receiver, "problem")}`); });
  await turn(sender, "sound", "send");
  await sleep(1000);
  await sender.click("#series");
  await sender.waitForFunction(() => document.getElementById("sending").textContent !== "");
  await sender.waitForFunction(() => document.getElementById("sending").textContent === "", null, { timeout: 120000 });
  await sleep(1500);
  const arrived = (await texts(receiver, "sound-log")).length;
  await receiver.click("#sound-tab");
  return arrived;
}

// How many of +count+ texts arrive when each code is shown once, +speed+ of them a second.
async function codes({ sender, receiver }, speed, version, count = 20) {
  for (const one of [sender, receiver]) await turn(one, "codes", "settings");
  await receiver.click("#code-clear");
  await sender.selectOption("#version", version);
  await sender.selectOption("#speed", speed);
  await turn(receiver, "codes", "receive");
  if ((await told(receiver, "code-tab")) !== "取り込みをやめる") await receiver.click("#code-tab");
  await receiver.waitForFunction(() => /タブの映像 [1-9]/.test(document.getElementById("camera").textContent));
  await turn(sender, "codes", "send");
  await sender.check("#lines");
  await sender.fill("#text", Array.from({ length: count }, (_, i) => `${i + 1}通目`).join("\n"));
  // what the last ones have left there would end this at once
  await sender.evaluate(() => { document.getElementById("place").textContent = ""; });
  await sender.click("#send");
  await sender.waitForFunction((count) => document.getElementById("place").textContent.includes(`の${count}枚目`), count, { timeout: 60000 });
  await sleep(1000 / Number(speed) - 50);
  await sender.click("#stop");
  await sleep(1500);
  return new Set(await texts(receiver, "code-log")).size;
}

// Presses the button of the extension, without the flag that lets a test do without it.
async function press() {
  const context = await browser({ flags: ["--enable-unsafe-extension-debugging"], headless: false });
  const room = await open(context, `${here}/room`);
  await (context.serviceWorkers()[0] ?? context.waitForEvent("serviceworker"));
  const session = await context.browser().newBrowserCDPSession();
  const targets = async (type) => (await session.send("Target.getTargets", { filter: [{ type }] })).targetInfos;
  const tab = (await targets("tab")).find(({ url }) => url === room.url());
  await session.send("Extensions.triggerAction", { id: NAME, targetId: tab.targetId });
  let side;
  for (let i = 0; i < 50 && !side; i++) {
    await sleep(100);
    side = (await targets("page")).find(({ url }) => url.includes(`${NAME}/index.html?tab=`));
  }
  check("the button opens the panel beside the call", true, Boolean(side));
  if (!side) return context.close();
  const { sessionId } = await session.send("Target.attachToTarget", { targetId: side.targetId, flatten: false });
  let last = 0;
  const waiting = {};
  session.on("Target.receivedMessageFromTarget", ({ message }) => { const { id, result } = JSON.parse(message); waiting[id]?.(result?.result?.value); });
  const evaluate = (expression) => new Promise((done) => {
    waiting[++last] = done;
    const params = { expression, userGesture: true, returnByValue: true };
    session.send("Target.sendMessageToTarget", { sessionId, message: JSON.stringify({ id: last, method: "Runtime.evaluate", params }) });
  });
  for (let i = 0; i < 100 && await evaluate("document.body?.className") !== "ready"; i++) await sleep(100);
  await evaluate("document.getElementById('sound-tab').click()");
  await sleep(2000);
  check("and lets it take the tab", ["取り込みをやめる", ""], [await evaluate("document.getElementById('sound-tab').textContent"), await evaluate("document.getElementById('problem').textContent")]);
  await context.close();
}

// A picture that stands still, in many sizes: at some of them the finder misses a code that it sees at others.
// With +beside+ the page that reads shows a code too, and the call has it beside the other, as Google Meet does
// for who pins what the other side shares.
async function tryStill(beside) {
  const context = await browser({ flags: ["--auto-select-tab-capture-source-by-title=STILL"] });
  const from = await open(context, `${here}/index.html`);
  await from.waitForSelector("body.ready", { timeout: 30000 });
  const all = [];
  for (const version of ["6", "10"]) {
    await turn(from, "codes", "settings");
    await from.selectOption("#version", version);
    await turn(from, "codes", "send");
    for (const width of [260, 295, 330, 365, 400, 435, 470, 505, 540, 575]) {
      const text = `版${version}、幅${width}`;
      await from.fill("#text", text);
      await from.click("#send");
      await from.waitForSelector("#code", { state: "visible" });
      all.push({ text, width, picture: await from.$eval("#code", (code) => code.toDataURL()) });
      await from.click("#stop");
    }
  }
  const to = await open(context, `${here}/index.html`);
  await to.waitForSelector("body.ready", { timeout: 30000 });
  let own = null;
  if (beside) {
    await turn(to, "codes", "settings");
    await to.selectOption("#version", "3");
    await turn(to, "codes", "send");
    await to.fill("#text", "自分");
    await to.click("#send");
    await to.waitForSelector("#code", { state: "visible" });
    own = await to.$eval("#code", (code) => code.toDataURL());
  }
  const still = await open(context, "about:blank");
  await still.evaluate(() => { document.title = "STILL"; document.body.append(new Image());
    // without a change somewhere the browser keeps the last picture back
    const dot = document.body.appendChild(document.createElement("i"));
    dot.style = "position: fixed; right: 0; bottom: 0; width: 4px; height: 4px";
    setInterval(() => { dot.style.background = dot.style.background === "gray" ? "silver" : "gray"; }, 50);
  });
  // a page behind another one looks at a tab too seldom for this
  await to.bringToFront();
  await turn(to, "codes", "receive");
  await to.click("#code-tab");
  if (beside) {
    await to.evaluate(() => {
      window.sizes = new Set();
      const { picture } = window.noroshi;
      window.noroshi.picture = () => { const size = picture(); if (size) window.sizes.add(size); return size; };
    });
    // only now, as the browser may keep the first picture back until much has changed
    await sleep(1000);
    await still.evaluate((own) => { document.body.append(Object.assign(new Image(), { src: own, width: 290 })); }, own);
    await sleep(1000);
    // those of the time without a code do not count
    await to.evaluate(() => window.sizes.clear());
    await sleep(2000);
    check("a page that sees only its own code goes on trying other sizes", 8, await to.evaluate(() => window.sizes.size));
  }
  for (const { picture, width } of all) {
    await still.evaluate(([picture, width]) => { Object.assign(document.images[0], { src: picture, width }); }, [picture, width]);
    await sleep(700);
  }
  const arrived = await texts(to, "code-log");
  const lost = all.filter(({ text }) => !arrived.includes(text)).length;
  // without the other sizes 12 of 20 were lost, and 3 to 6 when an own code beside kept the page at one size
  check(`a code that stands still${beside ? " beside an own one" : ""} arrives in nearly every size, all but ${lost} of ${all.length}`, true, lost <= (beside ? 2 : 5));
  if (beside) check("and the own one does not", false, arrived.includes("自分"));
  await context.close();
}

async function tryBoth() {
  await press();
  await tryStill(false);
  await tryStill(true);
  const both = await call();
  const { contexts, rooms, sender, receiver } = both;
  const devices = await rooms[0].evaluate(async () => (await navigator.mediaDevices.enumerateDevices()).map(({ kind, label }) => `${kind} ${label}`));
  check("the page is told of a microphone and a camera more", ["audioinput noroshi マイク", "videoinput noroshi カメラ"], devices.filter((one) => one.includes("noroshi")));
  check("and still of its own", true, devices.some((one) => one.includes("Fake") || one.includes("fake")));
  check("the panel tells that both are used", "通話の画面での使用: noroshiマイク 使用中、noroshiカメラ 使用中", await told(sender, "device"));
  check("a track tells its device", ["noroshi マイク", "noroshi-microphone", "noroshi カメラ", "noroshi-camera"],
    await rooms[0].evaluate(() => mine.getTracks().flatMap((track) => [track.label, track.getSettings().deviceId])));
  check("other devices are those of the browser", true, await rooms[1].evaluate(async () => {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true, video: true });
    const labels = stream.getTracks().map((track) => track.label);
    stream.getTracks().forEach((track) => track.stop());
    return labels.length === 2 && labels.every((label) => !label.includes("noroshi"));
  }));
  // the browser stretches and shortens the sound of a call by some ms at a time to even out delays, and
  // the text that is just heard is lost: some runs have none of it, and some lose half of the texts
  const heard = await sound(both, "100");
  check(`texts arrive by sound at 100 bps, ${heard} of 10`, true, heard > 0);
  check("20 of 20 texts arrive by codes, 2 a second", 20, await codes(both, "2", "3"));

  const long = "のろしは、離れた相手に煙で知らせる方法です。".repeat(30);
  await turn(receiver, "codes", "settings");
  await receiver.click("#code-clear");
  await turn(receiver, "codes", "receive");
  await turn(sender, "codes", "settings");
  await sender.selectOption("#version", "6");
  await sender.selectOption("#speed", "4");
  await turn(sender, "codes", "send");
  await sender.uncheck("#lines");
  await sender.fill("#text", long);
  await sender.click("#send");
  await receiver.waitForFunction(() => document.getElementById("code-arrived").textContent === "1", null, { timeout: 60000 }).catch(() => {});
  check("a long text arrives once", [long], await texts(receiver, "code-log"));
  await sender.click("#stop");

  await rooms[0].evaluate(() => mine.getTracks().forEach((track) => track.stop()));
  await sender.waitForFunction(() => document.getElementById("device").textContent.includes("カメラ 未使用"));
  await turn(sender, "sound", "send");
  await sender.fill("#text", "のろし");
  await sender.click("#send");
  await sleep(500);
  check("without its microphone in use the panel tells what to do", true, (await told(sender, "problem")).includes("noroshi マイク"));
  await both.end();

  // the page of web/ as a shared tab, and as what takes the tab of the call
  const context = await browser({ flags: ["--auto-select-tab-capture-source-by-title=noroshi"] });
  const from = await open(context, `${here}/index.html`);
  await from.waitForSelector("body.ready", { timeout: 30000 });
  const near = await open(context, `${here}/room`);
  await near.evaluate(() => present(false).then(() => null));
  const other = await browser({ flags: ["--auto-select-tab-capture-source-by-title=ROOM"] });
  const far = await open(other, `${here}/room`);
  await join(near, far);
  const to = await open(other, `${here}/index.html`);
  await to.waitForSelector("body.ready", { timeout: 30000 });
  const shared = { sender: from, receiver: to };
  const again = await sound(shared, "100");
  check(`a shared tab: texts arrive by sound at 100 bps, ${again} of 10`, true, again > 0);
  check("a shared tab: 20 of 20 texts arrive by codes, 2 a second", 20, await codes(shared, "2", "3"));
  await Promise.all([context.close(), other.close()]);
  check("no page has an error", [], errors);
}

const WAYS = [
  { name: "音 64kbps、絵 720p 2500kbps", audio: 64, video: 2500, scale: 1 },
  { name: "音 24kbps、絵 360p 500kbps", audio: 24, video: 500, scale: 2 },
  { name: "音 12kbps、絵 180p 150kbps", audio: 12, video: 150, scale: 4 },
];

async function count() {
  const speeds = ["2", "4", "8"];
  console.log(`| 通話の絞り方 | 音 100bps | 音 300bps | ${["3", "6"].flatMap((version) => speeds.map((speed) => `版${version}、毎秒${speed}枚`)).join(" | ")} |`);
  console.log(`|${" --- |".repeat(3 + 2 * speeds.length)}`);
  for (const way of WAYS) {
    const both = await call(way);
    const row = [way.name];
    for (const baud of ["100", "300"]) {
      let arrived = 0;
      for (let i = 0; i < 3; i++) arrived += await sound(both, baud);
      row.push(`${arrived}/30`);
    }
    for (const version of ["3", "6"]) for (const speed of speeds) row.push(`${await codes(both, speed, version)}/20`);
    console.log(`| ${row.join(" | ")} |`);
    await both.end();
  }
}

async function run() {
  const both = await call();
  const minutes = Number(process.env.MINUTES || 5);
  const heap = async () => {
    const session = await both.contexts[1].newCDPSession(both.receiver);
    await session.send("HeapProfiler.collectGarbage");
    const { result } = await session.send("Runtime.evaluate", { expression: "WebAssembly.Memory.prototype" });
    const { objects } = await session.send("Runtime.queryObjects", { prototypeObjectId: result.objectId });
    const all = "function () { return this.reduce((sum, one) => sum + one.buffer.byteLength, 0); }";
    const ruby = await session.send("Runtime.callFunctionOn", { objectId: objects.objectId, functionDeclaration: all, returnByValue: true });
    const { usedSize } = await session.send("Runtime.getHeapUsage");
    await session.detach();
    return [usedSize, ruby.result.value].map((bytes) => (bytes / 1e6).toFixed(1));
  };
  const end = Date.now() + minutes * 60000;
  let sent = 0;
  let arrived = 0;
  while (Date.now() < end) {
    arrived += await codes(both, "4", "6", 100);
    sent += 100;
    const [script, ruby] = await heap();
    console.log(`${sent}通のうち${arrived}通、メモリ: JavaScript ${script} MB、PicoRuby ${ruby} MB`);
  }
  await both.end();
}

(async () => {
  here = await begin();
  await { check: tryBoth, quality: count, load: run }[mode]();
  end();
  process.exit(wrong === 0 ? 0 : 1);
})();
