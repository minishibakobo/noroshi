// Between the panel and device.js, which has no way to talk to an extension: what the panel says goes on
// to the page, and whether the page uses the devices goes back. The page can read and forge both.
chrome.runtime.onMessage.addListener((message) => {
  if (message.to === "device") window.postMessage({ noroshi: "panel", ...message }, location.origin);
});
window.addEventListener("message", ({ source, data }) => {
  if (source !== window || data?.noroshi !== "device") return;
  chrome.runtime.sendMessage({ to: "panel", microphone: Boolean(data.microphone), camera: Boolean(data.camera) }).catch(() => {});
});
