"use strict";
// Shared by the inspector and the plugin. Only explicit commands leave this file.
const choices = {
  mac: [
    ["local", "This Mac", ["workspace", "local"]],
    ["other", "Other", ["workspace", "other"]],
    ["work", "Work", ["workspace", "work"]],
    ["personal", "Personal", ["workspace", "personal"]],
    ["mixed", "Mixed", ["workspace", "mixed"]],
    ["lg-usb", "USB-C", ["usb-c"]],
    ["lg-hdmi", "HDMI 1", ["hdmi-1"]],
    ["lg-single", "Single", ["single"]],
    ["lg-pbp", "PBP", ["pbp"]],
    ["lg-close", "Close PIP", ["pip-off"]],
  ],
  windows: [
    ["local", "This PC", ["home"]],
    ["other", "Other", ["other"]],
    ["mixed", "Mixed", ["mixed"]],
    ["reverse", "Reverse", ["reverse-mixed"]],
  ],
};

function windowsCLI(path) {
  if (typeof path !== "string" || !/^[a-z]:\\/i.test(path)) return false;
  const parts = path.slice(3).split("\\");
  return parts.pop().toLowerCase() === "conflux-switch.exe" &&
    parts.every(part => part && !/[. ]$|[<>:"/|?*\x00-\x1f]/.test(part));
}

if (typeof module !== "undefined") module.exports = {choices, windowsCLI};
