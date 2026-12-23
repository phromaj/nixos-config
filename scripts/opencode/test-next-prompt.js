// Exercise the patched upstream layer without a terminal, model call, or user state.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(process.argv[2], "utf8");
const expression = source.match(/const acceptLayer = \(\) => \(({[\s\S]*?^        })\);/m);
assert.ok(expression, "upstream acceptLayer must remain recognizable");

let editor;
let state = { kind: "idle" };
let shell = false;
let accepted = 0;
const promptInputIsEmpty = () => !!editor && editor.plainText === "" && !shell;
const layer = vm.runInNewContext(`(${expression[1]})`, {
  store: { read: () => state },
  focusedPrompt: () => editor?.isDestroyed ? null : editor,
  options: { acceptKey: "tab" },
  promptInputIsEmpty,
  accept: () => {
    accepted++;
    editor.plainText = "Suggested message";
  },
  debug() {},
});
const command = layer.commands[0];
const prompt = () => ({ plainText: "", traits: { owner: "opencode", role: "prompt" } });

// Mounting before there is a focused editor must not unregister the layer.
assert.equal(layer.target, undefined);
assert.equal(command.bind, "tab");
assert.equal(command.enabled(), false);
state = { kind: "ready" };
editor = prompt();
assert.equal(command.enabled(), true);
assert.notEqual(command.run(), false, "acceptance must consume Tab");
assert.equal(editor.plainText, "Suggested message");
assert.equal(accepted, 1);

// A new prompt after navigation must work without remounting the plugin.
editor.isDestroyed = true;
assert.equal(command.enabled(), false);
editor = prompt();
assert.equal(command.enabled(), true);
command.run();
assert.equal(accepted, 2);

// Ordinary input editing, dialogs, shell mode and absent suggestions stay untouched.
assert.equal(command.enabled(), false);
assert.equal(command.run(), false);
editor = { plainText: "", traits: { owner: "opencode", role: "dialog" } };
assert.equal(command.enabled(), false);
editor = { plainText: "" };
assert.equal(command.enabled(), false);
editor = prompt();
shell = true;
assert.equal(command.enabled(), false);
shell = false;
state = { kind: "idle" };
assert.equal(command.enabled(), false);
assert.equal(accepted, 2);
console.log("next-prompt: focus changes, Tab acceptance and input guards passed");
