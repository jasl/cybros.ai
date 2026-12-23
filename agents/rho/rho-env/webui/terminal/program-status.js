// OSC 7501 records belong to one PTY. xterm handles byte framing, including
// split sequences, BEL/ST terminators, alternate screens and parser ordering.
const PRIORITY = ["idle", "working", "done", "error", "blocked"];
const SEGMENT = /^[A-Za-z0-9_.+-]{1,32}$/;
const REPLY = "\x1b]7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth\x1b\\";
const encoder = new TextEncoder();
const utf8 = new TextDecoder("utf-8", { fatal: true });

function decodeText(value, max) {
  const bytes = atob(value);
  if (bytes.length > max) throw new Error("text too long");
  const text = utf8.decode(Uint8Array.from(bytes, (c) => c.charCodeAt(0)));
  if (/[\u0000-\u001f\u007f-\u009f]/u.test(text)) throw new Error("control character");
  return text.replace(/[\p{Cf}\u2028\u2029]/gu, "");
}

function parse(body) {
  // Reserve the longer two-byte terminator. The parser gives us the body only.
  if (body.length > 4087 || encoder.encode(body).length > 4087) return;
  const record = { id: "" };
  for (const pair of body.split(":")) {
    const i = pair.indexOf("=");
    if (i < 0) continue;
    const key = pair.slice(0, i).trim(), value = pair.slice(i + 1).trim();
    if (key.length > 16) return;
    if (!/^[a-z]+$/.test(key)) continue;
    if (key === "id") {
      const segments = value.split("/");
      if (value.length > 128 || segments.length > 8 || !segments.every(segment => SEGMENT.test(segment))) return;
    }
    if ((key === "app" && value.length > 32) || (key === "msg" && value.length > 2732) ||
        (key === "title" && value.length > 256)) return;
    if (!/^[A-Za-z0-9_.,+/=-]*$/.test(value)) continue;
    if (key === "msg" || key === "title") {
      try { record[key] = decodeText(value, key === "msg" ? 2048 : 192); }
      catch { return; }
      continue;
    }
    switch (key) {
      case "id": case "state": case "kind": case "progress": case "app":
        record[key] = value;
        break;
    }
  }
  if (record.state !== "clear" && !PRIORITY.includes(record.state)) return;
  if (!SEGMENT.test(record.app ?? "")) delete record.app;
  if (record.state !== "blocked" || !["auth", "permission", "question"].includes(record.kind)) delete record.kind;
  if (!["blocked", "working"].includes(record.state) || !/^\d+$/.test(record.progress) || Number(record.progress) > 100) delete record.progress;
  return record;
}

export function terminalProgramStatus(parser, { show, reply }) {
  const records = new Map();
  let exited = false;
  function publish() {
    let selected;
    for (const record of records.values()) {
      if (!selected || PRIORITY.indexOf(record.state) >= PRIORITY.indexOf(selected.state)) selected = record;
    }
    if (!selected) return show(null);
    let id = selected.id, app = selected.app;
    while (id && !app) {
      id = id.split("/").slice(0, -1).join("/");
      app = records.get(id)?.app;
    }
    show({ ...selected, app });
  }
  function remove(matches) {
    let changed = false;
    for (const [id, record] of records) {
      if (matches(record)) { records.delete(id); changed = true; }
    }
    if (changed) publish();
  }
  const reset = () => remove(() => true);
  const transient = r => r.state === "working" || r.state === "blocked";
  parser.registerOscHandler(7501, body => {
    if (body === "?") {
      if (!exited) reply(REPLY);
      return true;
    }
    const record = parse(body);
    if (!record) return true;
    if (record.state === "clear") {
      remove(r => !record.id || r.id === record.id || r.id.startsWith(record.id + "/"));
    } else if (exited && transient(record)) {
      // xterm may finish parsing the final output block after the PTY exits.
      remove(r => r.id === record.id);
    } else {
      records.delete(record.id);
      if (records.size === 256) records.delete(records.keys().next().value);
      records.set(record.id, record);
      publish();
    }
    return true;
  });
  parser.registerOscHandler(133, body => {
    if (body.split(";", 1)[0] === "A") remove(transient);
    return false;
  });
  parser.registerEscHandler({ final: "c" }, () => { reset(); return false; });
  return { reset, finish() { exited = true; remove(transient); } };
}
