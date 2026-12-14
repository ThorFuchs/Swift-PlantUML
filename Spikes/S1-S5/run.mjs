// Spike S1 harness. Works in Node (vm, code generation off) and Bun (JavaScriptCore).
// Usage: node run.mjs <diagram files...>   |   bun run.mjs <diagram files...>
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";

const dir = path.dirname(new URL(import.meta.url).pathname);
const isBun = typeof Bun !== "undefined";
const out = (line) => process.stdout.write(line + "\n");

// Crude stand-in for CoreText: Liberation-Sans-like average advance.
function measureText(font, text) {
  const m = /(\d+(?:\.\d+)?)px/.exec(font);
  const size = m ? +m[1] : 12;
  let w = 0;
  for (const ch of text) w += /[iljtf.,:;'|!]/.test(ch) ? 0.28 : /[mwMW]/.test(ch) ? 0.83 : /[A-Z]/.test(ch) ? 0.67 : 0.55;
  return [w * size, size * 0.905, size * 0.212];
}

let ctx;
if (isBun) {
  ctx = globalThis; // Bun runs on JavaScriptCore; no vm sandbox needed for the spike.
  globalThis.__measureText = measureText;
  (0, eval)(fs.readFileSync(path.join(dir, "prelude.js"), "utf8"));
  (0, eval)(fs.readFileSync(path.join(dir, "engine.js"), "utf8"));
} else {
  ctx = vm.createContext({ __measureText: measureText }, { codeGeneration: { strings: false, wasm: false } });
  vm.runInContext(fs.readFileSync(path.join(dir, "prelude.js"), "utf8"), ctx);
  vm.runInContext(fs.readFileSync(path.join(dir, "engine.js"), "utf8"), ctx, { filename: "engine.js" });
}
if (process.env.DOT_CMD) {
  const { execFileSync } = await import("node:child_process");
  const calls = [];
  ctx.PLANTUML_VIZ = {
    instance: () => ({
      renderString(dot, opts) {
        calls.push(dot);
        if (process.env.DOT_DUMP) fs.writeFileSync(`${process.env.DOT_DUMP}-${calls.length}.dot`, dot);
        return execFileSync(process.env.DOT_CMD, [opts.engine || "dot"], { input: dot }).toString();
      },
    }),
  };
}
if (process.env.VIZ_REF) {
  const viz = await (await import(new URL("vizref/node_modules/@viz-js/viz/dist/viz.js", import.meta.url).href)).instance();
  ctx.PLANTUML_VIZ = { instance: () => ({ renderString: (dot, opts) => viz.renderString(dot, opts) }) };
}
ctx.PLANTUML_FILE_LOADER = (name, base, ok, fail) => { ctx.__log.push(["file-loader", name]); fail("files are not available"); return true; };
const BUNDLED = new Set(["openiconic.js", "emoji.js", "themes.js"]);
ctx.PLANTUML_STDLIB_LOADER = (name, ok, fail) => {
  ctx.__log.push(["stdlib-loader", name]);
  if (process.env.SERVE_BUNDLED && BUNDLED.has(name)) {
    const code = fs.readFileSync(path.join(dir, name), "utf8");
    if (isBun) (0, eval)(code); else vm.runInContext(code, ctx);
    ok(); return true;
  }
  fail("the standard library is not available"); return true;
};

async function render(source) {
  let result;
  ctx.__plantuml.renderToString(source.split("\n"), (svg) => { result = { svg }; }, (err) => { result = { error: String(err) }; }, { maxSvgSize: 16384 });
  const t0 = performance.now();
  for (let i = 0; !result && i < 100000; i++) {
    await Promise.resolve(); // microtask checkpoint
    if (!result && !ctx.__drainOne()) await new Promise((r) => setImmediate(r));
  }
  return { ...result, ms: performance.now() - t0 };
}

fs.mkdirSync(path.join(dir, "out"), { recursive: true });
for (const file of process.argv.slice(2)) {
  ctx.__log.length = 0;
  const r = await render(fs.readFileSync(file, "utf8"));
  const name = path.basename(file);
  if (r.svg) {
    fs.writeFileSync(path.join(dir, "out", name + (process.env.TAG || (isBun ? ".bun" : ".node")) + ".svg"), r.svg);
    out(`OK   ${name}  ${r.ms.toFixed(0)} ms  ${r.svg.length} bytes`);
  } else {
    out(`FAIL ${name}  ${r.error ?? "no result"}`);
  }
  for (const [k, v] of ctx.__log) out(`     ${k}: ${String(v).slice(0, 200)}`);
}
