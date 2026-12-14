// SPDX-License-Identifier: Apache-2.0
// The browser surface that @plantuml/core uses, for a bare JavaScriptCore context. Loaded before the engine.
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

  // --- A minimal DOM: what the engine uses to build and serialize SVG and to measure text ------------------
  class Node {
    constructor(document, type) {
      this.ownerDocument = document;
      this.nodeType = type;
      this.childNodes = [];
      this.parentNode = null;
    }
    get firstChild() { return this.childNodes[0] || null; }
    get lastChild() { return this.childNodes[this.childNodes.length - 1] || null; }
    appendChild(child) {
      if (child.parentNode) child.parentNode.removeChild(child);
      child.parentNode = this;
      this.childNodes.push(child);
      return child;
    }
    insertBefore(child, reference) {
      if (!reference) return this.appendChild(child);
      if (child.parentNode) child.parentNode.removeChild(child);
      const index = this.childNodes.indexOf(reference);
      child.parentNode = this;
      this.childNodes.splice(index < 0 ? this.childNodes.length : index, 0, child);
      return child;
    }
    removeChild(child) {
      const index = this.childNodes.indexOf(child);
      if (index >= 0) this.childNodes.splice(index, 1);
      child.parentNode = null;
      return child;
    }
    get textContent() { return this.childNodes.map((child) => child.textContent).join(''); }
    set textContent(value) {
      this.childNodes = [];
      if (value !== '' && value != null) this.appendChild(new Text(this.ownerDocument, String(value)));
    }
  }

  class Text extends Node {
    constructor(document, data) { super(document, 3); this.data = data; }
    get textContent() { return this.data; }
    set textContent(value) { this.data = String(value); }
  }

  class ProcessingInstruction extends Node {
    constructor(document, target, data) { super(document, 7); this.target = target; this.data = data; }
    get textContent() { return ''; }
  }

  // Ink and font bounds of `text` in a CSS font, from the host.
  function metrics(font, text) {
    const m = g.__measureText(String(font), String(text));
    return { width: m[0], inkAscent: m[1], inkDescent: m[2], fontAscent: m[3], fontDescent: m[4] };
  }

  class Context2D {
    constructor(canvas) { this.canvas = canvas; this.font = '10px sans-serif'; this.textBaseline = 'alphabetic'; }
    measureText(text) {
      const m = metrics(this.font, text);
      return {
        width: m.width,
        actualBoundingBoxAscent: m.inkAscent,
        actualBoundingBoxDescent: m.inkDescent,
        fontBoundingBoxAscent: m.fontAscent,
        fontBoundingBoxDescent: m.fontDescent,
      };
    }
    createImageData(width, height) {
      if (!(width > 0 && height > 0 && width * height <= 4194304)) throw new Error('sprite too large');
      return { width, height, data: new Uint8ClampedArray(width * height * 4) };
    }
    putImageData(image) { this.canvas.image = image; }
  }

  class Element extends Node {
    constructor(document, namespace, name) {
      super(document, 1);
      this.namespaceURI = namespace;
      this.tagName = name;
      this.nodeName = name;
      this.localName = name;
      this.attributes = new Map();
      this.style = {};
    }
    setAttribute(name, value) { this.attributes.set(String(name), String(value)); }
    setAttributeNS(namespace, name, value) { this.attributes.set(String(name), String(value)); }
    getAttribute(name) { return this.attributes.has(name) ? this.attributes.get(name) : null; }
    hasAttribute(name) { return this.attributes.has(name); }
    removeAttribute(name) { this.attributes.delete(name); }
    get id() { return this.getAttribute('id') || ''; }
    get children() { return this.childNodes.filter((child) => child.nodeType === 1); }
    getContext(kind) { return this.tagName === 'canvas' && kind === '2d' ? new Context2D(this) : null; }
    toDataURL(type) {
      if (this.tagName !== 'canvas' || type !== 'image/png' || !this.image) throw new Error('only PNG sprites can be encoded');
      return 'data:image/png;base64,' + base64(encodePNG(this.image));
    }
    // The engine measures text heights with an SVG text element's bounding box.
    getBBox() {
      if (this.tagName !== 'text') throw new Error('getBBox is only available for text');
      const size = parseFloat(this.getAttribute('font-size')) || 12;
      const weight = this.getAttribute('font-weight') || 'normal';
      const style = this.getAttribute('font-style') || 'normal';
      const family = this.getAttribute('font-family') || 'sans-serif';
      const m = metrics(`${style} ${weight} ${size}px ${family}`, this.textContent);
      return { x: 0, y: -m.fontAscent, width: m.width, height: m.fontAscent + m.fontDescent };
    }
  }

  class Document extends Node {
    constructor() {
      super(null, 9);
      this.ownerDocument = this;
      this.documentElement = new Element(this, null, 'html');
      this.head = new Element(this, null, 'head');
      this.body = new Element(this, null, 'body');
      this.documentElement.appendChild(this.head);
      this.documentElement.appendChild(this.body);
      this.appendChild(this.documentElement);
    }
    createElementNS(namespace, name) { return new Element(this, namespace, String(name)); }
    createElement(name) {
      const element = new Element(this, null, String(name).toLowerCase());
      if (element.tagName === 'script') {
        // Script elements never load: report a failure, as a blocked request would.
        Object.defineProperty(element, 'src', {
          get() { return ''; },
          set() { g.setTimeout(() => { if (typeof element.onerror === 'function') element.onerror(new Error('blocked')); }, 0); },
        });
      }
      return element;
    }
    createTextNode(text) { return new Text(this, String(text)); }
    createProcessingInstruction(target, data) { return new ProcessingInstruction(this, target, data); }
    importNode(node, deep) { return clone(this, node, deep); }
    getElementById(id) { return find(this, (node) => node.nodeType === 1 && node.getAttribute('id') === id); }
  }

  function clone(document, node, deep) {
    let copy;
    if (node.nodeType === 3) copy = new Text(document, node.data);
    else if (node.nodeType === 7) copy = new ProcessingInstruction(document, node.target, node.data);
    else {
      copy = new Element(document, node.namespaceURI, node.tagName);
      node.attributes.forEach((value, key) => copy.attributes.set(key, value));
    }
    if (deep) node.childNodes.forEach((child) => copy.appendChild(clone(document, child, true)));
    return copy;
  }

  function find(node, predicate) {
    for (const child of node.childNodes) {
      if (predicate(child)) return child;
      const match = find(child, predicate);
      if (match) return match;
    }
    return null;
  }

  // XML serialization. Text and attribute values escape &, <, > (and " in attributes), so no markup can
  // appear inside a value.
  const escapeText = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const escapeAttribute = (s) => escapeText(s).replace(/"/g, '&quot;');
  function serialize(node, parentNamespace) {
    if (node.nodeType === 3) return escapeText(node.data);
    if (node.nodeType === 7) return `<?${node.target} ${node.data}?>`;
    if (node.nodeType === 9) return node.childNodes.map((child) => serialize(child, null)).join('');
    let out = '<' + node.tagName;
    if (node.namespaceURI && node.namespaceURI !== parentNamespace && !node.attributes.has('xmlns')) {
      out += ` xmlns="${node.namespaceURI}"`;
    }
    node.attributes.forEach((value, key) => { out += ` ${key}="${escapeAttribute(value)}"`; });
    if (!node.childNodes.length) return out + '/>';
    return out + '>' + node.childNodes.map((child) => serialize(child, node.namespaceURI)).join('') + `</${node.tagName}>`;
  }
  g.XMLSerializer = class XMLSerializer { serializeToString(node) { return serialize(node, null); } };
  g.document = new Document();

  // --- PNG for bitmap sprites: uncompressed (stored zlib blocks), so it is deterministic --------------------
  const CRC_TABLE = new Int32Array(256).map((_, n) => {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c;
  });
  function crc32(bytes) {
    let c = -1;
    for (const byte of bytes) c = CRC_TABLE[(c ^ byte) & 255] ^ (c >>> 8);
    return (c ^ -1) >>> 0;
  }
  const u32 = (v) => Uint8Array.of(v >>> 24, (v >>> 16) & 255, (v >>> 8) & 255, v & 255);
  function concat(parts) {
    const out = new Uint8Array(parts.reduce((n, part) => n + part.length, 0));
    let offset = 0;
    for (const part of parts) { out.set(part, offset); offset += part.length; }
    return out;
  }
  function encodePNG(image) {
    const { width, height, data } = image;
    const raw = new Uint8Array((width * 4 + 1) * height);
    for (let y = 0; y < height; y++) raw.set(data.subarray(y * width * 4, (y + 1) * width * 4), y * (width * 4 + 1) + 1);
    const blocks = [];
    for (let offset = 0; ; offset += 65535) {
      const part = raw.subarray(offset, offset + 65535);
      const last = offset + 65535 >= raw.length;
      blocks.push(Uint8Array.of(last ? 1 : 0, part.length & 255, part.length >>> 8, ~part.length & 255, (~part.length >>> 8) & 255), part);
      if (last) break;
    }
    let a = 1, b = 0;
    for (const byte of raw) { a = (a + byte) % 65521; b = (b + a) % 65521; }
    const zlib = concat([Uint8Array.of(0x78, 0x01), ...blocks, u32(((b << 16) | a) >>> 0)]);
    const chunk = (type, body) => {
      const typed = concat([Uint8Array.from(type, (c) => c.charCodeAt(0)), body]);
      return concat([u32(body.length), typed, u32(crc32(typed))]);
    };
    return concat([
      Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10),
      chunk('IHDR', concat([u32(width), u32(height), Uint8Array.of(8, 6, 0, 0, 0)])),
      chunk('IDAT', zlib),
      chunk('IEND', new Uint8Array(0)),
    ]);
  }
  function base64(bytes) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let out = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
      out += alphabet[n >> 18] + alphabet[(n >> 12) & 63];
      out += i + 1 < bytes.length ? alphabet[(n >> 6) & 63] : '=';
      out += i + 2 < bytes.length ? alphabet[n & 63] : '=';
    }
    return out;
  }
})();
