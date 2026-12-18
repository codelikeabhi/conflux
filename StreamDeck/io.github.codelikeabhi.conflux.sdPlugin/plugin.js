"use strict";
const {execFile} = require("node:child_process");
const {promisify} = require("node:util");
const {choices, windowsCLI} = require("./choices");
const action = require("./manifest.json").Actions[0].UUID;

function register(socket, uuid, platform, run = promisify(execFile)) {
  let windowsPath;
  let busy = false;
  function send(event, context, payload) {
    if (socket.readyState === 1) socket.send(JSON.stringify({event, context, payload}));
  }
  socket.onopen = () => {
    socket.send(JSON.stringify({event: "registerPlugin", uuid}));
    if (platform === "windows") send("getGlobalSettings", uuid);
  };
  socket.onmessage = async ({data}) => {
    let message;
    try { message = JSON.parse(data); } catch { return; }
    if (!message) return;
    const {event, context, payload} = message;
    if (event === "didReceiveGlobalSettings") {
      const path = payload?.settings?.windowsPath;
      windowsPath = windowsCLI(path) ? path : undefined;
      return;
    }
    if (message.action !== action || typeof context !== "string" || !context) return;
    const choice = choices[platform]?.find(([key]) => key === payload?.settings?.destination);
    if (event === "willAppear" || event === "didReceiveSettings") {
      send("setTitle", context, {title: choice?.[1] ?? "Set Up", target: 0});
      return;
    }
    if (event !== "keyDown" || payload?.controller !== "Keypad" || payload.isInMultiAction) return;
    const path = platform === "mac" ? "/opt/homebrew/bin/conflux" : windowsPath;
    if (!path || !choice || busy) {
      send("showAlert", context);
      return;
    }
    busy = true;
    try {
      await run(path, choice[2], {shell:false, windowsHide:true, timeout:90000, maxBuffer:65536});
      // The CLI acknowledged the request. LG readback cannot confirm the picture.
      send("showOk", context);
    } catch (error) {
      const reason = ["ENOENT", "EACCES"].includes(error?.code)
        ? "Check the Conflux CLI installation and permissions."
        : "Check your saved monitor setup and DDC connection.";
      send("logMessage", undefined, {message: reason});
      send("showAlert", context);
    } finally {
      busy = false;
    }
  };
}

function start(argv, os, Socket = WebSocket) {
  const value = flag => argv[argv.indexOf(flag) + 1];
  const port = Number(value("-port"));
  const uuid = value("-pluginUUID");
  if (!["win32","darwin"].includes(os) ||
      !["-port","-pluginUUID","-registerEvent"].every(flag => argv.includes(flag)) ||
      !Number.isInteger(port) || port < 1 || port > 65535 || !uuid ||
      value("-registerEvent") !== "registerPlugin") return false;
  const socket = new Socket("ws://127.0.0.1:" + port);
  socket.onerror = () => socket.close();
  register(socket, uuid, os === "darwin" ? "mac" : "windows");
  return true;
}

if (require.main === module && !start(process.argv.slice(2), process.platform)) process.exitCode = 1;
module.exports = {register, start};
