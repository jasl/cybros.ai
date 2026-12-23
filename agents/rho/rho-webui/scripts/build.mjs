import { existsSync, mkdirSync, readFileSync, rmSync } from "node:fs";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const root = process.cwd();
const checkOnly = process.argv.includes("--check");
const outDir = checkOnly ? mkdtempSync(join(tmpdir(), "rho-webui-build-")) : join(root, "webui", "bundle");

function runCmd(args, label) {
  const proc = Bun.spawnSync(args, { cwd: root, stdout: "pipe", stderr: "pipe" });
  if (proc.exitCode !== 0) {
    const out = new TextDecoder().decode(proc.stdout);
    const err = new TextDecoder().decode(proc.stderr);
    throw new Error(`${label} failed (exit ${proc.exitCode}):\n${out}\n${err}`.trim());
  }
}

try {
  mkdirSync(outDir, { recursive: true });

  runCmd(["bun", "run", "node_modules/typescript/bin/tsc", "--noEmit"], "TypeScript typecheck");

  const cssOut = join(outDir, "superagent.css");
  runCmd(
    [
      "bun",
      "run",
      "node_modules/@tailwindcss/cli/dist/index.mjs",
      "-i",
      "./src/styles/superagent.css",
      "-o",
      cssOut,
      "--minify",
    ],
    "Tailwind CSS v4 build",
  );

  const bundle = await Bun.build({
    entrypoints: [join(root, "src", "index.tsx")],
    outdir: outDir,
    naming: "superagent.js",
    format: "esm",
    target: "browser",
    minify: true,
    sourcemap: "none",
    define: {
      "process.env.NODE_ENV": JSON.stringify("production"),
    },
  });

  if (!bundle.success) {
    throw new AggregateError(bundle.logs, "Bun.build failed");
  }

  for (const file of ["superagent.js", "superagent.css"]) {
    const outPath = join(outDir, file);
    const bytes = readFileSync(outPath);
    if (bytes.length > 0 && bytes[bytes.length - 1] !== 0x0a) {
      await Bun.write(outPath, Buffer.concat([bytes, Buffer.from("\n")]));
    }
  }

  if (checkOnly) {
    for (const file of ["superagent.js", "superagent.css"]) {
      const committedPath = join(root, "webui", "bundle", file);
      if (!existsSync(committedPath)) {
        throw new Error(`Missing committed build artifact webui/bundle/${file}. Run 'bun run build'.`);
      }
      const fresh = readFileSync(join(outDir, file));
      const committed = readFileSync(committedPath);
      if (!fresh.equals(committed)) {
        throw new Error(`Committed webui/bundle/${file} is out of date with src/. Run 'bun run build'.`);
      }
    }
  }
} finally {
  if (checkOnly && existsSync(outDir)) {
    rmSync(outDir, { recursive: true, force: true });
  }
}
