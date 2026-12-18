// SPDX-License-Identifier: Apache-2.0
// The browser surface that @plantuml/core uses, for a bare JavaScriptCore context. Loaded after DiagramKitWeb's
// runtime.js, dom.js and canvas.js (WebDOM.install) and before the engine.
// Host functions defined by Swift before this script runs:
//   __measureText(cssFont, text) -> [width, inkAscent, inkDescent, fontAscent, fontDescent] in points
// Nothing here reads files, the network, the clock or the environment.
'use strict';
(function () {
  const g = globalThis;
  const runtime = g.DiagramKitRuntime;
  const dom = g.DiagramKitDOM;
  if (!runtime || runtime.version !== 1 || !dom || dom.version !== 1 || typeof dom.Context2D !== 'function') {
    throw new Error("DiagramKitWeb's runtime.js, dom.js and canvas.js (version 1) must load first");
  }

  // Fixed clock, seeded Math.random (`__reseed`), timers the host runs with `__runTimer()` and console
  // messages in `__messages`. The engine settles its own promises, so rejections aren't tracked.
  runtime.install({ promises: false });
  // Clears pending timers and the virtual clock before each render.
  g.__clearTimers = () => runtime.reset();

  // The DOM that builds and serializes the SVG and measures text: canvas `measureText` and the bounding box
  // of SVG text, which the engine uses for text heights. Bitmap sprites become deterministic PNGs, and no
  // script element loads.
  dom.install();
})();
