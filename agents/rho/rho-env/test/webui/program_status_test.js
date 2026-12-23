import { test, expect } from "bun:test";
import xterm from "../../webui/terminal/vendor/xterm/xterm.js";
import { terminalProgramStatus } from "../../webui/terminal/program-status.js";

function viewer() {
  const terminal = new xterm.Terminal();
  const view = { record: null, replies: [] };
  const status = terminalProgramStatus(terminal.parser, {
    show: record => { view.record = record; }, reply: data => view.replies.push(data),
  });
  const write = bytes => new Promise(resolve => terminal.write(bytes, resolve));
  return Object.assign(view, status, { write, report: body => write(`\x1b]7501;${body}\x07`) });
}

test("split reports, replacement, inheritance, and terminal lifecycle in the shipped xterm parser", async () => {
  const v = viewer();
  await v.write("\x1b]7501;state=idle:app=deploy\x1b\\\x1b]7501;id=job/test:state=blo");
  await v.write("cked:kind=permission:progress=50:msg=8J+YgA\x07");
  expect(v.record).toMatchObject({ id: "job/test", app: "deploy", kind: "permission", progress: "50", msg: "😀" });
  await v.report("id=job/test:state=working:state=done");
  expect(v.record).toEqual({ id: "job/test", app: "deploy", state: "done" });
  await v.report("id=job2:state=error");
  await v.report("id=job:state=clear");
  expect(v.record.id).toBe("job2");
  await v.report("id=busy:state=blocked");
  await v.write("\x1b[?1049h\x1b[!p\x1b[?1049l");
  expect(v.record.id).toBe("busy");
  await v.write("\x1b]133;A\x07");
  expect(v.record.id).toBe("job2");
  await v.report("id=busy:state=blocked");
  v.finish();
  await v.report("id=late:state=blocked");
  expect(v.record.id).toBe("job2");
  await v.write("\x1bc");
  expect(v.record).toBeNull();
});

test("only detection writes back; malformed and oversized records are discarded atomically", async () => {
  const v = viewer();
  await v.report("state=working:title=Q0k=");
  for (const bad of ["id=", "id=a//b", "id=" + "a".repeat(33), "msg=_", "msg=/w==", "title=Cg==",
    "unknownkeytoolongx=y", "msg=" + "A".repeat(2732), "a=" + "x".repeat(4090)]) {
    await v.report("state=clear:" + bad);
    expect(v.record.title).toBe("CI");
  }
  await v.report("state=unknown");
  await v.report("?");
  expect(v.replies).toEqual(["\x1b]7501;?:states=idle,working,done,blocked,error:kinds=permission,question,auth\x1b\\"]);
  await v.report("bad pair:msg=Y Q==:future=yes:state=done:progress=1:kind=auth");
  expect(v.record).toMatchObject({ id: "", state: "done" });
  expect(v.record.kind).toBeUndefined();
  expect(v.record.progress).toBeUndefined();
  await v.report("state=clear");
  expect(v.record).toBeNull();
});

test("records are per PTY and eviction keeps a recently updated child", async () => {
  const a = viewer(), b = viewer();
  await a.report("id=old:state=error");
  await b.report("id=old:state=blocked:kind=auth");
  await a.write(Array.from({ length: 255 }, (_, i) => `\x1b]7501;id=w${i}:state=idle\x07`).join(""));
  await a.report("id=w0:state=done");
  await a.report("id=new:state=working");
  expect(a.record.id).toBe("w0");
  expect(b.record.kind).toBe("auth");
  a.reset();
  expect(a.record).toBeNull();
  expect(b.record.id).toBe("old");
});
