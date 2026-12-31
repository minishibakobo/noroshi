// Opens the panel for the tab on which the button of the extension was pressed. The press also lets the
// panel capture that tab. Nothing may be waited for before open, or the press no longer counts.
chrome.sidePanel.setOptions({ enabled: false });
chrome.action.onClicked.addListener((tab) => {
  chrome.sidePanel.setOptions({ tabId: tab.id, path: `index.html?tab=${tab.id}`, enabled: true });
  chrome.sidePanel.open({ tabId: tab.id });
});
