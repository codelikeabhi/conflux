"use strict";
const test = require("node:test");
const assert = require("node:assert/strict");
const {readFileSync} = require("node:fs");
const vm = require("node:vm");

const folder = __dirname + "/io.github.codelikeabhi.conflux.sdPlugin";
const {start, register} = require(folder + "/plugin");
const {choices, windowsCLI} = require(folder + "/choices");
const manifest = require(folder + "/manifest.json");
const action = manifest.Actions[0].UUID;
const file = "C:\\Conflux Tools\\conflux-switch.exe";
const key = (destination, event = "keyDown") => ({
  event, context:"key-id", action, device:"device-id",
  payload:{controller:"Keypad", isInMultiAction:false, settings:{destination}}
});

class Host {
  constructor() { this.readyState = 1; this.messages = []; }
  send(data) { this.messages.push(JSON.parse(data)); }
  receive(message) { return this.onmessage({data:JSON.stringify(message)}); }
  globals(windowsPath) {
    return this.receive({event:"didReceiveGlobalSettings", payload:{settings:{windowsPath}}});
  }
  last() { return this.messages.at(-1); }
}

function simulate(os, run) {
  const host = new Host();
  const calls = [];
  register(host, "plugin-id", os, async (...args) => {
    calls.push(args);
    return run?.();
  });
  host.onopen();
  return {host, calls};
}

test("registration uses the local host and the correct plugin UUID", () => {
  const argv = ["-port", "42692", "-pluginUUID", "abc", "-registerEvent", "registerPlugin", "-info", "{}"];
  let socket;
  class MockSocket extends Host {
    constructor(url) { super(); socket = this; assert.equal(url, "ws://127.0.0.1:42692"); }
  }
  assert.equal(start(argv, "darwin", MockSocket), true);
  socket.onopen();
  assert.deepEqual(socket.messages, [{event:"registerPlugin", uuid:"abc"}]);
  assert.equal(start(argv, "win32", MockSocket), true);
  socket.onopen();
  assert.deepEqual(socket.last(), {event:"getGlobalSettings", context:"abc"});
  for (const bad of ["8000/foo", "0", "120000", "user@localhost:1"]) {
    assert.equal(start(["-port", bad, ...argv.slice(2)], "darwin", MockSocket), false);
  }
  assert.equal(start([], "win32", MockSocket), false);
  assert.equal(start(argv, "linux", MockSocket), false);
});

test("every desktop preset maps to a fixed non-interactive CLI command", async () => {
  const expected = {
    mac: ["workspace local", "workspace other", "workspace work", "workspace personal",
          "workspace mixed", "usb-c", "hdmi-1", "single", "pbp", "pip-off"],
    windows: ["home","other","mixed","reverse-mixed"]
  };
  for (const platform of Object.keys(expected)) {
    const {host, calls} = simulate(platform);
    await host.globals(file);
    for (const [id, title] of choices[platform]) {
      await host.receive(key(id, "willAppear"));
      assert.equal(host.last().payload.title, title);
      await host.receive(key(id));
      assert.deepEqual(host.last(), {event:"showOk", context:"key-id"});
    }
    assert.deepEqual(calls.map(([,args]) => args.join(" ")), expected[platform]);
    for (const [path,,options] of calls) {
      assert.equal(path, platform === "mac" ? "/opt/homebrew/bin/conflux" : file);
      assert.equal(options.shell, false);
      assert.equal(options.windowsHide, true);
      assert.equal(options.timeout, 90000);
    }
  }
});

test("no implicit action, global path cannot be supplied by an imported profile", async () => {
  const {host, calls} = simulate("windows");
  const impostor = key("local");
  impostor.payload.settings.windowsPath = file;
  await host.receive(impostor);
  assert.equal(host.last().event, "showAlert");
  await host.globals(file);
  await host.receive(key("", "didReceiveSettings"));
  assert.equal(host.last().payload.title, "Set Up");
  await host.onmessage({data:"broken JSON"});
  for (const destination of [null, "", "other; exit", "lg-hdmi", "__proto__", ["other"]]) {
    await host.receive(key(destination));
  }
  for (const event of ["keyUp","willAppear","didReceiveSettings","sendToPlugin"]) {
    await host.receive(key("local",event));
  }
  await host.receive({...key("other"), action:"unknown"});
  const multi = key("local");
  multi.payload.isInMultiAction = true;
  await host.receive(multi);
  await host.globals("");
  await host.receive(key("other"));
  assert.deepEqual(calls, []);
});

test("Windows path is a drive-absolute Conflux executable without traversal or UNC", () => {
  assert.equal(windowsCLI(file),true);
  for (const path of [null, [], "conflux-switch.exe","C:\\..\\conflux-switch.exe",
                      "C:\\cmd.exe", "C:\\a\\conflux-switch.exe --help",
                      "\\\\server\\tools\\conflux-switch.exe", "C:\\dir:stream\\conflux-switch.exe"]) {
    assert.equal(windowsCLI(path),false);
  }
});

test("overlapping presses are rejected and execution failures release the busy lock", async () => {
  let finish;
  const {host, calls} = simulate("mac", () => new Promise((resolve, reject) => { finish = reject; }));
  const pending = host.receive(key("local"));
  await host.receive(key("mixed"));
  assert.equal(host.last().event,"showAlert");
  assert.equal(calls.length,1);
  finish(Object.assign(new Error("/sensitive/install/path"), {code:"ENOENT"}));
  await pending;
  assert.equal(host.last().event,"showAlert");
  assert.equal(JSON.stringify(host.messages).includes("sensitive"),false);
  const retry = host.receive(key("work"));
  assert.equal(calls.length,2);
  finish(new Error("Timeout"));
  await retry;
  assert.equal(host.messages.some(m => m.event === "showOk"), false);
});

test("inspector registers, edits key settings and stores Windows path globally", () => {
  const elements = {path:{}, destination:{options:[], add(option){this.options.push(option)}},
    instructions:{}, windows:{hidden:true}, save:{}, feedback:{}};
  let socket;
  const context = vm.createContext({
    window:{}, document:{getElementById:id => elements[id]},
    WebSocket:class extends Host {constructor(){super(); socket=this;}},
    Option:class {constructor(text,value){this.text=text; this.value=value;}}
  });
  for (const script of ["choices.js","inspector.js"]) {
    vm.runInContext(readFileSync(folder + "/" + script,"utf8"),context);
  }
  context.window.connectElgatoStreamDeckSocket(1234,"ui-id","registerPropertyInspector",
    '{"application":{"platform":"windows"}}', JSON.stringify(key("mixed")));
  socket.onopen();
  assert.equal(socket.last().event,"getGlobalSettings");
  assert.equal(elements.destination.value,"mixed");
  assert.equal(elements.destination.options.length,4);
  socket.globals(file);
  assert.equal(elements.path.value,file);
  elements.path.value = "C:\\cmd.exe";
  elements.save.onclick();
  assert.equal(socket.last().event,"getGlobalSettings");
  elements.path.value = '"' + file + '"';
  elements.save.onclick();
  assert.deepEqual(socket.last(),{event:"setGlobalSettings",context:"ui-id",payload:{windowsPath:file}});
  elements.destination.value = "reverse";
  elements.destination.onchange();
  assert.deepEqual(socket.last(),{event:"setSettings",context:"ui-id",payload:{destination:"reverse"}});
});
