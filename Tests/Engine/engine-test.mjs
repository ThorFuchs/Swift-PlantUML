// SPDX-License-Identifier: Apache-2.0
// Runs the bundled engine the way PlantUMLEngine does, in a Node vm context without code generation from
// strings or WebAssembly. Text widths come from a fixed stand-in for CoreText and graph diagrams fall back to
// PlantUML's Smetana layout, so this checks the scripts and their post-processing, not the final layout.
//   node Tests/Engine/engine-test.mjs [output directory for the SVGs]
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const resources = path.join(root, 'Sources/PlantUML/Resources');
const outputDirectory = process.argv[2];
// DiagramKitWeb's runtime.js, dom.js and canvas.js load before the prelude, as in PlantUMLEngine. DIAGRAMKIT_WEB
// names their folder; otherwise it is the Swift-DiagramKit checkout that `swift package resolve` makes.
const webScripts = process.env.DIAGRAMKIT_WEB
  ?? path.join(root, '.build/checkouts/Swift-DiagramKit/Sources/DiagramKitWeb/Resources');

function measureText(font, text) {
  const size = Number(/(\d+(?:\.\d+)?)px/.exec(font)?.[1] ?? 12);
  let width = 0;
  for (const ch of text) width += /[iljtf.,:;'|!]/.test(ch) ? 0.28 : /[mwMW]/.test(ch) ? 0.83 : /[A-Z]/.test(ch) ? 0.67 : 0.55;
  return [width * size, size * 0.72, size * 0.2, size * 0.905, size * 0.212];
}

function createEngine() {
  const context = vm.createContext({}, { codeGeneration: { strings: false, wasm: false } });
  context.__measureText = measureText;
  context.__loadBundled = (name) => {
    if (!['themes.js', 'openiconic.js', 'emoji.js'].includes(name)) return false;
    vm.runInContext(fs.readFileSync(path.join(resources, 'plantuml', name), 'utf8'), context, { filename: name });
    return true;
  };
  for (const script of ['runtime.js', 'dom.js', 'canvas.js']) {
    vm.runInContext(fs.readFileSync(path.join(webScripts, script), 'utf8'), context, { filename: script });
  }
  for (const script of ['prelude.js', 'plantuml/plantuml.js', 'host.js']) {
    vm.runInContext(fs.readFileSync(path.join(resources, script), 'utf8'), context, { filename: script });
  }
  return context;
}

// Mirrors PlantUMLEngine.run: start the render, then run timers until it is done.
async function render(context, source, options = {}) {
  const state = context.plantumlRender(source, { dark: false, idPrefix: 'p-', maximumDimension: 16384, ...options });
  for (let step = 0, idle = 0; !state.done; step++) {
    assert.ok(step < 1_000_000, 'the render did not complete');
    await Promise.resolve();
    idle = context.__runTimer() ? 0 : idle + 1;
    assert.ok(idle <= 8, 'the render stopped without a result');
  }
  return state.result;
}

const samples = {
  sequence: '@startuml\nactor User\nUser -> App : login\nApp --> User : ok\nnote right : Ünïcødé & <xml>\n@enduml',
  activity: '@startuml\nstart\n:Read;\nif (valid?) then (yes)\n  :Render;\nelse (no)\n  :Fail;\nendif\nstop\n@enduml',
  mindmap: '@startmindmap\n* Diagrams\n** PlantUML\n** Graphviz\n@endmindmap',
  gantt: '@startgantt\nProject starts 2026-12-01\n[Spike] lasts 5 days\n[Build] lasts 10 days\n[Build] starts at [Spike]\'s end\n@endgantt',
  json: '@startjson\n{"a": [1, 2], "b": {"c": true}}\n@endjson',
  class: '@startuml\nclass Renderer\ninterface Store\nRenderer o-- Store\n@enduml',
  link: '@startuml\nclass A [[https://example.com/a]]\nAlice -> Bob : [[https://example.com/b link]]\n@enduml',
  sprite: '@startuml\nsprite $s {\n  FFF\n  F0F\n}\nAlice -> Bob : <$s> <&heart> <:smile:>\n@enduml',
  theme: '@startuml\n!theme cerulean\nAlice -> Bob\n@enduml',
};

const engine = createEngine();
const results = {};
for (const [name, source] of Object.entries(samples)) {
  const result = await render(engine, source);
  assert.equal(typeof result.svg, 'string', `${name}: ${result.failure}`);
  const svg = result.svg;
  assert.ok(svg.startsWith('<svg'), `${name}: no root element`);
  assert.ok(!svg.includes('<a ') && !svg.includes('</a>'), `${name}: a link remains`);
  assert.ok(!svg.includes('plantuml-src'), `${name}: the source is embedded`);
  assert.ok(!/<script|\son[a-z]+=/i.test(svg), `${name}: script content`);
  assert.ok(!svg.includes(' xlink:') || /^<svg[^>]*\sxmlns:xlink=/.test(svg), `${name}: undeclared xlink prefix`);
  for (const match of svg.matchAll(/\sid="([^"]*)"/g)) assert.ok(match[1].startsWith('p-'), `${name}: unprefixed id ${match[1]}`);
  for (const match of svg.matchAll(/href="([^"]*)"/g)) {
    assert.ok(match[1].startsWith('#') || match[1].startsWith('data:image/png;base64,'), `${name}: external href ${match[1]}`);
  }
  results[name] = svg;
  if (outputDirectory) {
    fs.mkdirSync(outputDirectory, { recursive: true });
    fs.writeFileSync(path.join(outputDirectory, `${name}.svg`), svg);
  }
  console.log(`ok ${name} (${svg.length} bytes)`);
}

assert.ok(results.sprite.includes('href="data:image/png;base64,iVBORw0KGgo'), 'the sprite is not an embedded PNG');
assert.ok(results.theme.includes('#2FA4E7') || results.theme.toUpperCase().includes('#2FA4E7'), 'the theme was not applied');

// Determinism: a second engine, renders in reverse order.
const second = createEngine();
for (const name of Object.keys(samples).reverse()) {
  assert.equal((await render(second, samples[name])).svg, results[name], `${name}: output differs between engines`);
}
console.log('ok deterministic across engines and order');

// PlantUML tries the factory that read the previous diagram first for sources of ten lines or more;
// host.js resets that between renders, so an ambiguous sequence stays a sequence after a class diagram.
const messages = (count) => Array.from({ length: count }, (_, i) => `Alice -> Bob : message ${i}`).join('\n');
const reference = (await render(createEngine(), messages(10))).svg;
assert.match(reference, /class="participant-lifeline"/);
for (const before of [samples.class, '@startuml\n<style>\n@media dark {\n  class { BackgroundColor #1E1B4B }\n}\n</style>\nclass Foo\n@enduml']) {
  const reused = createEngine();
  await render(reused, before);
  assert.equal((await render(reused, messages(10))).svg, reference, 'a sequence changed after a class diagram');
  assert.match((await render(reused, messages(1000))).failure, /too large/, 'a tall sequence went to the graph layout');
}
console.log('ok later renders read diagrams like a fresh engine');

// Errors come back as PlantUML's error image, naming the line.
const syntax = await render(engine, '@startuml\nAlice -> Bob\nthis is not ->-> plantuml\n@enduml');
assert.match(syntax.svg, /\[From [^<]*\(line 3\)/);
assert.match(syntax.svg, /fill="#FF0000"/);
const include = await render(engine, '@startuml\n!include local.puml\n@enduml');
assert.match(include.svg, /cannot include local\.puml/);
const loop = await render(engine, '@startuml\n!while 1\n!endwhile\n@enduml');
assert.match(loop.svg, /Infinite loop/);

// What the engine returns for constructs it can't draw. Swift turns these into
// parse errors (PlantUMLSource.unsupportedTypes, ownMarkerTypes and diagnose).
for (const type of ['chronology', 'files', 'board', 'git', 'hcl', 'wire', 'flow', 'bpm', 'def', 'explain']) {
  const result = await render(engine, `@start${type}\nA\n@end${type}`);
  assert.match(result.svg, />Diagram not supported by this release of PlantUML</, `@start${type}`);
  assert.match(result.svg, new RegExp(`>@start${type}<`), `@start${type}: directive named`);
}
for (const source of ['@startditaa\n+--+\n@endditaa', '@startuml\nnwdiag {\n  network lan {\n    a;\n  }\n}\n@enduml']) {
  assert.match((await render(engine, source)).failure, /Unsupported diagram type/);
}
assert.match((await render(engine, '@startuml\npacketdiag {\n  0-15: Port\n}\n@enduml')).svg, /Assumed diagram type: sequence/);
const rule = await render(engine, '@startcreole\nThe plan\n----\nThe result\n@endcreole');
assert.match(rule.failure, /UnsupportedOperationException: .*UHorizontalLine/);
assert.equal(typeof (await render(engine, '@startcreole\ntext\n  ----\ntext\n@endcreole')).svg, 'string');
const media = await render(engine, '@startuml\n<style>\n@media dark {\n  class { BackgroundColor #1E1B4B }\n}\n</style>\nclass Foo\n@enduml');
assert.match(media.failure, /IllegalArgumentException: null\/#1E1B4B/);
console.log('ok unsupported types and crashes are recognizable');
const large = await render(engine, '@startuml\nA -> B\n@enduml', { maximumDimension: 10 });
assert.match(large.failure, /too large/);
console.log('ok errors, includes, loops and limits');

// The clock and the environment are fixed.
const env = await render(engine, '@startuml\nAlice -> Bob : %date("yyyy") %getenv("HOME")\n@enduml');
assert.match(env.svg, />2000\s*</);
console.log('ok fixed date and empty environment');

// Every example in the catalogue renders in light and dark mode without an error image.
const catalogDirectory = path.join(root, 'Examples/Catalog');
const catalog = JSON.parse(fs.readFileSync(path.join(catalogDirectory, 'catalog.json'), 'utf8'));
let catalogRenders = 0;
for (const type of catalog.types) {
  for (const example of type.examples) {
    const source = fs.readFileSync(path.join(catalogDirectory, example.file), 'utf8');
    for (const dark of [false, true]) {
      const result = await render(engine, source, { dark });
      const name = `${example.file}${dark ? ' (dark)' : ''}`;
      assert.equal(typeof result.svg, 'string', `${name}: ${result.failure}`);
      assert.ok(!/\[From [^<]*\(line \d+\)|Syntax Error|not supported|not recognized/.test(result.svg), `${name}: error image`);
      if (outputDirectory && !dark) {
        fs.mkdirSync(path.join(outputDirectory, 'catalog'), { recursive: true });
        fs.writeFileSync(path.join(outputDirectory, 'catalog', example.file.replace('/', '-').replace(/\.puml$/, '.svg')), result.svg);
      }
      catalogRenders++;
    }
  }
}
console.log(`ok ${catalogRenders} catalogue renders`);
