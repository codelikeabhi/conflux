"use strict";
window.connectElgatoStreamDeckSocket = (port, uuid, event, info, actionInfo) => {
  const {platform} = JSON.parse(info).application;
  const settings = JSON.parse(actionInfo).payload.settings;
  const el = id => document.getElementById(id);
  const list = el("destination");
  const feedback = text => { el("feedback").textContent = text; };
  if (!choices[platform] || !/^\d{1,5}$/.test(port)) return;
  for (const [id, label] of choices[platform]) {
    const prefix = id.startsWith("lg-") ? "LG 34U640B · " : "";
    list.add(new Option(prefix + (id === "reverse" ? "Reverse Mixed" : label), id));
  }
  list.value = settings.destination || "";
  const ws = new WebSocket("ws://127.0.0.1:" + port);
  const send = (event, payload) => ws.send(JSON.stringify({event, context:uuid, payload}));
  ws.onopen = () => {
    ws.send(JSON.stringify({event, uuid}));
    list.disabled = false;
    el("instructions").textContent = platform === "mac"
      ? "Requires /opt/homebrew/bin/conflux. Test your inputs in Conflux first."
      : "Save your inputs in Conflux Switch first. Mixed routes require two displays.";
    if (platform === "windows") {
      el("windows").hidden = false;
      send("getGlobalSettings");
    }
  };
  ws.onmessage = ({data}) => {
    const message = JSON.parse(data);
    if (message.event === "didReceiveGlobalSettings") {
      el("path").value = message.payload.settings.windowsPath || "";
    }
  };
  list.onchange = () => send("setSettings", {destination:list.value});
  el("save").onclick = () => {
    const windowsPath = el("path").value.trim().replace(/^"(.+)"$/, "$1");
    if (windowsPath && !windowsCLI(windowsPath)) {
      feedback("Enter the full local path ending in conflux-switch.exe.");
      return;
    }
    send("setGlobalSettings", {windowsPath});
    feedback(windowsPath ? "Path saved for all Conflux keys." : "Path cleared.");
  };
  ws.onclose = () => {
    list.disabled = true;
    el("save").disabled = true;
    feedback("Reconnect Stream Deck and reopen this key.");
  };
};
