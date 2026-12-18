// SPDX-License-Identifier: Apache-2.0
// The browser surface that @plantuml/core uses, for a bare JavaScriptCore context. Loaded after DiagramKitWeb's
// dom.js, which provides the DOM, and before the engine.
// Host functions defined by Swift before this script runs:
//   __measureText(cssFont, text) -> [width, inkAscent, inkDescent, fontAscent, fontDescent] in points
// Nothing here reads files, the network, the clock or the environment. Timers queue their callbacks for the
// host, which runs them one by one with __runTimer() until the render completes.
'use strict';
(function () {
  const g = globalThis;
  g.window = g;
  g.self = g;

  // --- Time and randomness: fixed, so output doesn't depend on when or where it is rendered ------------
  const FIXED = Date.UTC(2000, 0, 1);
  const RealDate = Date;
  class FixedDate extends RealDate {
    constructor(...args) { super(...(args.length ? args : [FIXED])); }
    static now() { return FIXED; }
    getFullYear() { return this.getUTCFullYear(); }
    getMonth() { return this.getUTCMonth(); }
    getDate() { return this.getUTCDate(); }
    getDay() { return this.getUTCDay(); }
    getHours() { return this.getUTCHours(); }
    getMinutes() { return this.getUTCMinutes(); }
    getSeconds() { return this.getUTCSeconds(); }
    getMilliseconds() { return this.getUTCMilliseconds(); }
    getTimezoneOffset() { return 0; }
    toString() { return this.toUTCString(); }
    toDateString() { return this.toUTCString().slice(0, 16); }
    toTimeString() { return this.toUTCString().slice(17); }
    toLocaleString() { return this.toISOString(); }
    toLocaleDateString() { return this.toISOString().slice(0, 10); }
    toLocaleTimeString() { return this.toISOString().slice(11, 19); }
  }
  g.Date = new Proxy(FixedDate, { apply: () => new FixedDate().toString() });

  let seed = 0x5eed;
  Math.random = () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  g.__reseed = () => { seed = 0x5eed; };

  // --- Timers, run by the host --------------------------------------------------------------------------
  const timers = [];
  let timerSequence = 0;
  g.setTimeout = (callback, delay) => {
    const id = ++timerSequence;
    timers.push({ id, callback, at: Number(delay) || 0 });
    return id;
  };
  g.clearTimeout = (id) => {
    const index = timers.findIndex((timer) => timer.id === id);
    if (index >= 0) timers.splice(index, 1);
  };
  g.setInterval = () => { throw new Error('setInterval is not available'); };
  g.clearInterval = () => {};
  g.requestAnimationFrame = () => 0;
  g.cancelAnimationFrame = () => {};
  // Runs the earliest timer; returns whether one ran. Equal delays run in the order they were set.
  g.__runTimer = () => {
    if (!timers.length) return false;
    let next = 0;
    for (let i = 1; i < timers.length; i++) {
      if (timers[i].at < timers[next].at || (timers[i].at === timers[next].at && timers[i].id < timers[next].id)) next = i;
    }
    const [timer] = timers.splice(next, 1);
    if (typeof timer.callback === 'function') timer.callback();
    return true;
  };
  g.__clearTimers = () => { timers.length = 0; };

  const messages = [];
  g.__messages = messages;
  const record = (level) => (...args) => { if (messages.length < 100) messages.push(level + ': ' + args.join(' ')); };
  g.console = { log: record('log'), info: record('info'), warn: record('warn'), error: record('error'), debug() {} };

  // --- The DOM: DiagramKitWeb's dom.js, loaded before this script ------------------------------------------
  // It builds and serializes the SVG, measures text through `__measureText` (canvas `measureText` and the
  // bounding box of SVG text, which the engine uses for text heights), encodes bitmap sprites as
  // deterministic PNGs, and lets no script element load.
  const dom = g.DiagramKitDOM;
  if (!dom || dom.version !== 1) throw new Error("DiagramKitWeb's dom.js (DiagramKitDOM version 1) must load first");
  dom.install();
})();
