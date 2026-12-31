// The page of web/ on the screens of phones, in Chromium: all of each view is there without scrolling, the
// text and its button stay above a keyboard, and what is turned away from ends.
//   node test/web_screen.js DIR [PICTURES]
// The keyboard is imitated by what it leaves of the screen. Nothing here is Safari.
const { chromium } = require("playwright");
const path = require("path");

const [dir, pictures] = process.argv.slice(2);
let wrong = 0;
const check = (name, expected, got) => {
  const fine = JSON.stringify(expected) === JSON.stringify(got);
  console.log(`${fine ? "ok" : "FAILED"}  ${name}${fine ? "" : `\n  expected ${JSON.stringify(expected)}\n  got      ${JSON.stringify(got)}`}`);
  if (!fine) wrong++;
};
// what Safari leaves of an iPhone SE and of an iPhone 15, with its bars, and less, as an app that shows the page leaves
const SCREENS = [[375, 500], [375, 553], [320, 500], [393, 659], [430, 740]];

// What of the view is not wholly on the screen or lies on something else. What a list holds may scroll.
const outside = (page) =>
  page.evaluate(() => {
    const seen = [...document.querySelectorAll("#app button, #app textarea, #app select, #app input, #app label, #app p, #app canvas, #app progress, #app #view, #app ol")]
      .filter((one) => one.checkVisibility({ visibilityProperty: true }) && one.getClientRects().length > 0 && one.type !== "file");
    const box = (one) => one.getBoundingClientRect();
    const beyond = seen.filter((one) => { const b = box(one); return b.left < 0 || b.top < 0 || b.right > innerWidth + 0.5 || b.bottom > innerHeight + 0.5; });
    const controls = seen.filter((one) => one.matches("button, textarea, select, input[type=number], canvas, ol"));
    const over = controls.filter((one, i) => controls.slice(i + 1).some((other) => {
      const [a, b] = [box(one), box(other)];
      return a.left < b.right - 1 && b.left < a.right - 1 && a.top < b.bottom - 1 && b.top < a.bottom - 1;
    }));
    const scrolls = document.scrollingElement.scrollHeight > innerHeight || document.documentElement.scrollWidth > innerWidth;
    return [...beyond.map((one) => `beyond: ${one.id || one.textContent.trim().slice(0, 20)}`), ...over.map((one) => `over: ${one.id || one.textContent}`), ...(scrolls ? ["scrolls"] : [])];
  });

(async () => {
  const browser = await chromium.launch({ args: ["--use-fake-ui-for-media-stream", "--use-fake-device-for-media-stream"] });
  const context = await browser.newContext({ hasTouch: true, isMobile: true, deviceScaleFactor: 2 });
  await context.grantPermissions(["microphone", "camera"]);
  for (const [width, height] of SCREENS) {
    const page = await context.newPage();
    const errors = [];
    page.on("pageerror", (error) => errors.push(error.message));
    await page.setViewportSize({ width, height });
    await page.goto(`file://${path.resolve(dir, "noroshi.html")}`);
    await page.waitForSelector("body.ready", { timeout: 30000 });
    const found = [];
    const look = async (name) => {
      await page.waitForTimeout(150);
      found.push(...(await outside(page)).map((one) => `${name} ${one}`));
      if (pictures) await page.screenshot({ path: `${pictures}/${width}x${height}-${name}.png` });
    };
    const to = (mode, tab) => page.evaluate(([mode, tab]) => {
      document.querySelector(`nav [data-mode=${mode}]`).click();
      document.querySelector(`nav [data-tab=${tab}]`).click();
    }, [mode, tab]);
    // the longest that each view may have to say
    await page.fill("#text", "あいうえお ".repeat(60).trim());
    await page.$eval("#text", (text) => text.blur());
    await page.click("nav [data-tab=settings]");
    await page.click("#quiet");
    await look("sound-settings");
    await page.click("nav [data-tab=receive]");
    await page.click("#listen");
    await page.waitForTimeout(1200);
    await page.evaluate(() => { document.getElementById("series-told").textContent = "続けて送った10通のうち10通（1、2、3、4、5、6、7、8、9、10）"; });
    await look("sound-receive");
    await page.click("nav [data-tab=send]");
    await look("sound-send");
    check(`${width}x${height}: the microphone stays on to hear the page itself`, true, await page.evaluate(() => window.noroshi.audio.stream !== null));
    await to("codes", "send");
    check("and is off with QR codes", true, await page.evaluate(() => window.noroshi.audio.stream === null));
    await look("codes-send");
    await page.check("#code-inside");
    await page.click("#send");
    await page.waitForSelector("#code", { state: "visible" });
    await page.waitForTimeout(1500);
    await look("codes-shown");
    const large = await page.$eval("#code", (code) => Math.min(code.getBoundingClientRect().width, code.getBoundingClientRect().height));
    check("a code is as large as three fifths of the width at least", true, large > width * 0.6);
    await page.click("#full");
    const alone = await page.evaluate(() => {
      const { left, top, width, height } = document.getElementById("code").getBoundingClientRect();
      const dot = (width / document.getElementById("code").width) * devicePixelRatio;
      return { fits: left >= 0 && top >= 0 && left + width <= innerWidth && top + height <= innerHeight, large: width > Math.min(innerWidth, innerHeight) * 0.8,
        whole: Math.abs(dot - Math.round(dot)) < 0.01, shown: [...document.querySelectorAll("button")].filter((button) => button.checkVisibility() && document.elementFromPoint(button.getBoundingClientRect().x + 5, button.getBoundingClientRect().y + 5) === button).length };
    });
    check("alone it fills the screen, with even dots and nothing beside it", { fits: true, large: true, whole: true, shown: 0 }, alone);
    await page.click("#code");
    check("and a press puts it back", true, await page.isVisible("#stop"));
    await page.click("nav [data-tab=receive]");
    await page.click("#look");
    await page.waitForTimeout(1500);
    await page.evaluate(() => { document.getElementById("missing").textContent = "まだ届いていない番号: 1、3〜5、7、9、11、13、15、17、19、21、23、25、27、29"; });
    await look("codes-receive");
    const live = () => page.evaluate(() => document.getElementById("video").srcObject !== null);
    check("the camera is on", true, await live());
    await page.click("nav [data-tab=settings]");
    check("and off when it is out of sight", false, await live());
    await look("codes-settings");
    check("every view is there without scrolling", [[], []], [found, errors]);

    // a keyboard with the row of words to choose from leaves about 45% of the screen
    for (const mode of ["sound", "codes"]) {
      await to(mode, "send");
      if (await page.isVisible("#stop")) await page.click("#stop");
      await page.click("#text");
      const left = Math.min(230, Math.round(height * 0.45));
      const under = await page.evaluate(() => ["text", "send"].map((id) => Math.round(document.getElementById(id).getBoundingClientRect().bottom)));
      if (pictures) await page.screenshot({ path: `${pictures}/${width}x${height}-${mode}-typing.png` });
      check(`${mode}: the text and its button are in the upper ${left} of ${height}`, true, Math.max(...under) <= left);
      await page.setViewportSize({ width, height: left });
      await page.waitForTimeout(100);
      check("and nothing is hidden if the page is made smaller for the keyboard", [], await outside(page));
      await page.setViewportSize({ width, height });
      const before = await page.inputValue("#text");
      const sent = () => page.evaluate(() => [document.getElementById("sending").textContent, document.getElementById("app").classList.contains("showing")]);
      const quiet = await sent();
      await page.keyboard.press("End");
      await page.keyboard.press("Enter");
      await page.waitForTimeout(200);
      check("the key for a new line makes one and sends nothing", [`${before}\n`.length, quiet], [(await page.inputValue("#text")).length, await sent()]);
      await page.fill("#text", "短い文");
      await page.tap("#send");
      await page.waitForTimeout(500);
      check("one touch of the button sends, and the keyboard goes", [true, false], [JSON.stringify(await sent()) !== JSON.stringify(quiet), await page.evaluate(() => document.activeElement === document.getElementById("text"))]);
      if (mode === "sound") {
        await to("codes", "send");
        check("the sound ends with QR codes", [0, ""], [await page.evaluate(() => window.noroshi.audio.playing.size), await page.textContent("#sending")]);
      }
    }
    await page.close();
  }
  await browser.close();
  process.exit(wrong ? 1 : 0);
})();
