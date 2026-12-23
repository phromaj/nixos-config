// OpenCode V2 TUI plugin: one status line under the prompt, like the Claude
// Code one (scripts/agents/statusline.sh), without the redundant folder, branch or model:
// context, prompt-cache share and estimated lifetime, then the session provider's
// limits read from opencode-quota's export file.
// Plain JS against the Solid/OpenTUI runtime OpenCode provides: no build step.
// Everything is derived reactively from data the TUI already holds; the only
// I/O is the watched quota export.
import { watch } from "node:fs";
import { readFile } from "node:fs/promises";
import { homedir } from "node:os";
import path from "node:path";
import { createElement, createTextNode, effect, insert, insertNode, setProp, useTerminalDimensions } from "@opentui/solid";
import { createMemo, createSignal, onCleanup } from "solid-js";

const CACHE = process.env.XDG_CACHE_HOME ?? path.join(homedir(), ".cache");
const QUOTA_EXPORT = path.join(CACHE, "opencode/quota-export.json");
// Estimated prompt-cache lifetime after a request; providers do not report it.
const CACHE_MINUTES = { "claude-agent": 60, openai: 30 };
// Session provider -> opencode-quota provider and the rows shown, in order.
const ANTHROPIC_QUOTA = { id: "anthropic", rows: [["anthropic.five_hour", "5h"], ["anthropic.weekly", "week"]] };
const QUOTA = {
  "claude-agent": ANTHROPIC_QUOTA,
  anthropic: ANTHROPIC_QUOTA,
  openai: { id: "openai", rows: [["openai.five_hour", "5h"], ["openai.weekly", "week"]] },
  "github-copilot": { id: "copilot", rows: [["copilot.allowance", "month"]] },
};
const TICK_MS = 15_000;
const SEPARATOR = " │ ";
// Room left for OpenCode's own footer on the same row (path, tokens, shortcuts).
const NATIVE_FOOTER = 48;

// Minimal hyperscript over the Solid universal renderer; function values are reactive.
function h(tag, props = {}, ...children) {
  const el = createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (typeof value === "function") effect((prev) => setProp(el, key, value(), prev));
    else setProp(el, key, value);
  }
  for (const child of children.flat()) {
    if (child == null || child === false) continue;
    if (typeof child === "function") insert(el, child, null);
    else if (typeof child === "string" || typeof child === "number") insertNode(el, createTextNode(String(child)));
    else insertNode(el, child);
  }
  return el;
}

const percent = (value) => `${Math.round(value)}%`;

function duration(ms) {
  const minutes = Math.max(0, Math.round(ms / 60_000));
  if (minutes >= 1440) return `${Math.floor(minutes / 1440)}d${Math.floor((minutes % 1440) / 60)}h`;
  if (minutes >= 60) return `${Math.floor(minutes / 60)}h${String(minutes % 60).padStart(2, "0")}`;
  return `${minutes}m`;
}

function lastContextMessage(messages) {
  let latest;
  for (const message of messages ?? []) {
    const compacted = message?.type === "compaction" && message.status === "completed";
    const measured = message?.type === "assistant" && message.tokens;
    const created = message?.time?.created;
    if ((!compacted && !measured) || created == null) continue;
    if (!latest || created > latest.time.created || (created === latest.time.created && compacted)) {
      latest = message;
    }
  }
  return latest;
}

async function readJson(file) {
  try {
    return JSON.parse(await readFile(file, "utf8"));
  } catch {
    return undefined;
  }
}

// A signal holding a JSON file, refreshed when its directory reports a change.
function watchedJson(file) {
  const [value, setValue] = createSignal();
  const load = () => readJson(file).then((data) => data !== undefined && setValue(data));
  void load();
  let timer;
  let watcher;
  try {
    watcher = watch(path.dirname(file), (_, name) => {
      if (name && name !== path.basename(file)) return;
      clearTimeout(timer);
      timer = setTimeout(load, 100);
    });
  } catch {
    // Directory missing until the quota plugin first writes: poll rarely instead.
    const poll = setInterval(load, 60_000);
    onCleanup(() => clearInterval(poll));
  }
  onCleanup(() => {
    clearTimeout(timer);
    watcher?.close();
  });
  return value;
}

function StatusLine(api, sessionID) {
  const theme = () => api.theme.text;
  const color = {
    muted: () => theme().muted,
    level: (used) =>
      used >= 80 ? theme().feedback.error.base : used >= 50 ? theme().feedback.warning.base : theme().feedback.success.base,
  };
  const dimensions = useTerminalDimensions();
  const [now, setNow] = createSignal(Date.now());
  const tick = setInterval(() => setNow(Date.now()), TICK_MS);
  tick.unref?.();
  onCleanup(() => clearInterval(tick));

  const quota = watchedJson(QUOTA_EXPORT);
  const session = createMemo(() => (sessionID() ? api.data.session.get(sessionID()) : undefined));
  const location = createMemo(() => session()?.location ?? api.location);
  const models = createMemo(() => api.data.location.model.list(location()));
  const selected = createMemo(() => api.ui.model.current());
  const last = createMemo(() => (sessionID() ? lastContextMessage(api.data.session.message.list(sessionID())) : undefined));
  const providerID = createMemo(() => selected()?.providerID ?? last()?.model?.providerID);
  const running = createMemo(() => (sessionID() ? api.data.session.status(sessionID()) === "running" : false));

  // Segments as [text, color]; groups in display order, dropped by priority when narrow.
  const groups = createMemo(() => {
    const result = [];
    const message = last();
    if (message?.type === "compaction") {
      // The summary call measured the old prompt, not the compacted context.
      result.push({ priority: 1, parts: [["ctx — (compacted)", color.muted()]] });
    } else if (message) {
      const tokens = message.tokens;
      const read = tokens.cache?.read ?? 0;
      const write = tokens.cache?.write ?? 0;
      const total = tokens.input + tokens.output + tokens.reasoning + read + write;
      const limit = models()?.find((item) => item.providerID === message.model.providerID && item.id === message.model.id)?.limit
        ?.context;
      const parts = [];
      if (limit) {
        const used = (total / limit) * 100;
        parts.push(["ctx ", color.muted()], [percent(used), color.level(used)]);
      }
      const prompt = tokens.input + read + write;
      if (prompt > 0) parts.push([" cache ", color.muted()], [percent((read / prompt) * 100), theme().base]);
      const minutes = CACHE_MINUTES[message.model.providerID];
      if (minutes && read + write > 0) {
        const left = message.time.created + minutes * 60_000 - now();
        if (running()) parts.push([" ⏳", color.muted()], [`${minutes}m`, theme().base]);
        else if (left > 0) parts.push([" ⏳", color.muted()], [duration(left), left < 120_000 ? color.level(60) : theme().base]);
        else parts.push([" cold", color.level(100)]);
      }
      if (parts.length) result.push({ priority: 1, parts });
    }

    const mapping = QUOTA[providerID()];
    const entries = mapping && quota()?.providers?.[mapping.id]?.entries;
    mapping?.rows.forEach(([id, label], index) => {
      const entry = entries?.find((item) => item.id === id && item.renderType === "percent");
      if (!entry) return;
      const used = 100 - entry.percentRemaining;
      const reset = entry.resetAt ? entry.resetAt * 1000 - now() : 0;
      result.push({
        priority: 3 + index,
        parts: [[`${label} `, color.muted()], [percent(used), color.level(used)], ...(reset > 0 ? [[` (${duration(reset)})`, color.muted()]] : [])],
      });
    });
    return result;
  });

  // Keep the most important groups that fit; the footer has the full width minus its frame.
  const visible = createMemo(() => {
    const width = Math.max(20, dimensions().width - NATIVE_FOOTER);
    const kept = [...groups()];
    const size = (items) =>
      items.reduce((sum, group) => sum + group.parts.reduce((n, [text]) => n + [...text].length, 0), 0) +
      Math.max(0, items.length - 1) * SEPARATOR.length;
    while (kept.length > 1 && size(kept) > width) {
      const drop = kept.reduce((worst, group) => (group.priority > worst.priority ? group : worst));
      kept.splice(kept.indexOf(drop), 1);
    }
    return kept;
  });

  return h("box", { flexDirection: "row", flexShrink: 0 }, () =>
    visible().flatMap((group, index) => [
      ...(index ? [h("text", { fg: color.muted(), wrapMode: "none" }, SEPARATOR)] : []),
      ...group.parts.map(([text, fg]) => h("text", { fg, wrapMode: "none" }, text)),
    ]),
  );
}

export default {
  id: "nix-config.statusline",
  setup(api) {
    const disposers = [
      api.ui.slot({
        append: "prompt.footer.status",
        render: (props) => StatusLine(api, () => props.sessionID),
      }),
    ];
    return () => disposers.forEach((dispose) => dispose());
  },
};
