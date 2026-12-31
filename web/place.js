// What depends on the place where the page runs. This is for a browser tab; extension/place.js takes its
// place in the side panel of the extension.
export const place = {
  // Whether the sound and the picture of another tab can be had. Phones have no way to ask for them.
  tabs: Boolean(navigator.mediaDevices?.getDisplayMedia),

  // The sound and the picture of a tab, which the browser lets the user choose.
  tab: () => navigator.mediaDevices.getDisplayMedia({
    video: { width: { max: 1920 }, height: { max: 1080 }, frameRate: { max: 30 } },
    audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false, suppressLocalAudioPlayback: false },
    selfBrowserSurface: "exclude",
    surfaceSwitching: "include",
  }),

  start() {},

  // Takes samples in place of the speaker and returns whether it did.
  speak: () => false,
  hush() {},

  // Takes the +width+ by +height+ dots that are shown, or null once there are none.
  show() {},
};
