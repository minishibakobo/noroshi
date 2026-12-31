// What depends on the place where the page runs: here in the side panel, beside a page with device.js. It
// sends to the microphone and the camera of that page, and hears and sees the tab.
import { $, say } from "./dom.js";

const tab = Number(new URLSearchParams(location.search).get("tab"));
const send = (message) => chrome.tabs.sendMessage(tab, { to: "device", ...message }).catch(() => {});
let used = { microphone: false, camera: false };

const base64 = (bytes) => {
  let text = "";
  for (let at = 0; at < bytes.length; at += 32768) text += String.fromCharCode(...bytes.subarray(at, at + 32768));
  return btoa(text);
};

export const place = {
  tabs: true,

  // The sound and the picture of the tab, which the press on the button of the extension allows.
  async tab() {
    const mandatory = { chromeMediaSource: "tab", chromeMediaSourceId: await chrome.tabCapture.getMediaStreamId({ targetTabId: tab }) };
    const stream = await navigator.mediaDevices.getUserMedia({ audio: { mandatory }, video: { mandatory: { ...mandatory, maxWidth: 1920, maxHeight: 1080, maxFrameRate: 30 } } });
    // a captured tab falls silent for the user otherwise
    const speaker = new AudioContext();
    speaker.createMediaStreamSource(stream).connect(speaker.destination);
    const [track] = stream.getAudioTracks();
    const { stop } = track;
    track.stop = () => { stop.call(track); if (speaker.state !== "closed") speaker.close(); };
    return stream;
  },

  start() {
    // a panel cannot ask for these
    for (const id of ["listen", "look", "front-label", "processed-label"]) if ($(id)) $(id).hidden = true;
    if ($("app")) {
      const link = document.createElement("a");
      link.href = `speed.html?tab=${tab}`;
      link.textContent = "通り道の速さを測る";
      link.dataset.in = "settings";
      $("app").append(link);
    }
    const told = () => {
      const [microphone, camera] = [used.microphone, used.camera].map((on) => (on ? "使用中" : "未使用"));
      say("device", `通話の画面での使用: noroshiマイク ${microphone}、noroshiカメラ ${camera}`);
    };
    chrome.runtime.onMessage.addListener((message, { tab: from }) => {
      if (message.to !== "panel" || from?.id !== tab) return;
      used = message;
      told();
    });
    told();
    send({ name: "ask" });
  },

  speak(samples, rate) {
    if (!used.microphone) say("problem", "通話の設定で、マイクに「noroshi マイク」を選んでください");
    else send({ name: "speak", rate, pcm: base64(new Uint8Array(samples.buffer)) });
    return true;
  },
  hush: () => send({ name: "hush" }),

  show(dots, width, height) {
    if (dots && !used.camera) say("problem", "通話の設定で、カメラに「noroshi カメラ」を選んでください");
    send(dots ? { name: "show", width, height, dots: Array.from(dots, (dot) => (dot ? "1" : "0")).join("") } : { name: "show" });
  },
};
