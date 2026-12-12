// Spike prelude: the minimal browser surface plantuml.js 1.2026.10 uses.
// Host functions expected on globalThis before this runs:
//   __measureText(fontCSS, text) -> [width, ascent, descent]
"use strict";
(function () {
  const g = globalThis;
  g.window = g;
  g.self = g;

  // --- Deterministic time and randomness ---------------------------------
  const FIXED = Date.UTC(2000, 0, 1);
  const RealDate = Date;
  function FixedDate(...a) {
    if (!new.target) return new RealDate(FIXED).toString();
    return a.length ? new RealDate(...a) : new RealDate(FIXED);
  }
  FixedDate.now = () => FIXED;
  FixedDate.UTC = RealDate.UTC;
  FixedDate.parse = RealDate.parse;
  FixedDate.prototype = RealDate.prototype;
  g.Date = FixedDate;
  let seed = 0x5eed;
  Math.random = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return seed / 4294967296;
  };

  // --- Timers, drained by the host ----------------------------------------
  const timers = [];
  let timerId = 0;
  g.setTimeout = (fn, ms) => { const id = ++timerId; timers.push({ id, fn, at: ms | 0, seq: id }); return id; };
  g.clearTimeout = (id) => { const i = timers.findIndex((t) => t.id === id); if (i >= 0) timers.splice(i, 1); };
  g.setInterval = () => { throw new Error("setInterval is not available"); };
  g.__drainOne = () => {
    if (!timers.length) return false;
    timers.sort((a, b) => a.at - b.at || a.seq - b.seq);
    const t = timers.shift();
    t.fn();
    return true;
  };
  g.__pendingTimers = () => timers.length;

  const log = [];
  g.__log = log;
  g.console = {
    log: (...a) => log.push(["log", a.join(" ")]),
    info: (...a) => log.push(["info", a.join(" ")]),
    warn: (...a) => log.push(["warn", a.join(" ")]),
    error: (...a) => log.push(["error", a.join(" ")]),
    debug: () => {},
  };

  // --- Minimal DOM --------------------------------------------------------
  const SVG_NS = "http://www.w3.org/2000/svg";
  class Node {
    constructor(doc, type) { this.ownerDocument = doc; this.nodeType = type; this.childNodes = []; this.parentNode = null; }
    get firstChild() { return this.childNodes[0] || null; }
    get lastChild() { return this.childNodes[this.childNodes.length - 1] || null; }
    appendChild(c) {
      if (c.parentNode) c.parentNode.removeChild(c);
      c.parentNode = this; this.childNodes.push(c); return c;
    }
    insertBefore(c, ref) {
      if (!ref) return this.appendChild(c);
      if (c.parentNode) c.parentNode.removeChild(c);
      const i = this.childNodes.indexOf(ref); c.parentNode = this; this.childNodes.splice(i, 0, c); return c;
    }
    removeChild(c) { const i = this.childNodes.indexOf(c); if (i >= 0) this.childNodes.splice(i, 1); c.parentNode = null; return c; }
    get textContent() { return this.childNodes.map((c) => c.textContent).join(""); }
    set textContent(v) { this.childNodes = []; if (v !== "" && v != null) this.appendChild(new Text(this.ownerDocument, String(v))); }
  }
  class Text extends Node {
    constructor(doc, data) { super(doc, 3); this.data = data; }
    get textContent() { return this.data; }
    set textContent(v) { this.data = String(v); }
  }
  class PI extends Node { constructor(doc, target, data) { super(doc, 7); this.target = target; this.data = data; } get textContent() { return ""; } }
  class Element extends Node {
    constructor(doc, ns, name) {
      super(doc, 1); this.namespaceURI = ns; this.tagName = name; this.nodeName = name; this.localName = name;
      this.attrs = new Map(); this.style = {};
    }
    setAttribute(n, v) { this.attrs.set(String(n), String(v)); }
    setAttributeNS(ns, n, v) { this.attrs.set(String(n), String(v)); }
    getAttribute(n) { return this.attrs.has(n) ? this.attrs.get(n) : null; }
    hasAttribute(n) { return this.attrs.has(n); }
    removeAttribute(n) { this.attrs.delete(n); }
    get id() { return this.getAttribute("id") || ""; }
    get children() { return this.childNodes.filter((c) => c.nodeType === 1); }
    toDataURL(type) {
      if (this.tagName !== "canvas" || type !== "image/png" || !this.__image) throw new Error("toDataURL is only available for PNG sprites");
      return "data:image/png;base64," + base64(encodePNG(this.__image));
    }
    getBBox() {
      if (this.tagName !== "text") throw new Error("getBBox is only available for text");
      const size = parseFloat(this.getAttribute("font-size")) || 12;
      const font = `${this.getAttribute("font-weight") || "normal"} ${size}px ${this.getAttribute("font-family") || "sans-serif"}`;
      const [width, ascent, descent] = g.__measureText(font, this.textContent);
      return { x: 0, y: -ascent, width, height: ascent + descent };
    }
    getContext(kind) {
      if (this.tagName !== "canvas" || kind !== "2d") return null;
      const c = new Context2D(); c.canvas = this; return c;
    }
  }
  class Context2D {
    constructor() { this.font = "12px sans-serif"; this.textBaseline = "alphabetic"; }
    measureText(text) {
      const [width, ascent, descent] = g.__measureText(this.font, String(text));
      return { width, actualBoundingBoxAscent: ascent, actualBoundingBoxDescent: descent,
               fontBoundingBoxAscent: ascent, fontBoundingBoxDescent: descent };
    }
    createImageData(w, h) { return { width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }; }
    putImageData(img) { this.canvas.__image = img; }
  }
  class Document extends Node {
    constructor() {
      super(null, 9); this.ownerDocument = this;
      this.documentElement = new Element(this, null, "html");
      this.head = new Element(this, null, "head");
      this.body = new Element(this, null, "body");
      this.documentElement.appendChild(this.head); this.documentElement.appendChild(this.body);
      this.appendChild(this.documentElement);
    }
    createElementNS(ns, name) { return new Element(this, ns, name); }
    createElement(name) {
      const e = new Element(this, null, String(name).toLowerCase());
      if (e.tagName === "script") {
        // Never load anything: report failure asynchronously like a blocked request.
        Object.defineProperty(e, "src", { set(v) { g.__log.push(["blocked-script", String(v)]); g.setTimeout(() => e.onerror && e.onerror(new Error("blocked")), 0); }, get() { return ""; } });
      }
      return e;
    }
    createTextNode(t) { return new Text(this, String(t)); }
    createProcessingInstruction(t, d) { return new PI(this, t, d); }
    importNode(n, deep) { return clone(this, n, deep); }
    getElementById(id) { return find(this, (n) => n.nodeType === 1 && n.getAttribute("id") === id); }
  }
  function clone(doc, n, deep) {
    let c;
    if (n.nodeType === 3) c = new Text(doc, n.data);
    else if (n.nodeType === 7) c = new PI(doc, n.target, n.data);
    else { c = new Element(doc, n.namespaceURI, n.tagName); n.attrs.forEach((v, k) => c.attrs.set(k, v)); }
    if (deep) n.childNodes.forEach((ch) => c.appendChild(clone(doc, ch, true)));
    return c;
  }
  function find(n, pred) { for (const c of n.childNodes) { if (pred(c)) return c; const r = find(c, pred); if (r) return r; } return null; }

  const esc = (s, attr) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(attr ? /"/g : /$^/, "&quot;");
  function serialize(n, parentNS) {
    if (n.nodeType === 3) return esc(n.data, false);
    if (n.nodeType === 7) return `<?${n.target} ${n.data}?>`;
    if (n.nodeType === 9) return n.childNodes.map((c) => serialize(c, null)).join("");
    let s = "<" + n.tagName;
    if (n.namespaceURI && n.namespaceURI !== parentNS && !n.attrs.has("xmlns")) s += ` xmlns="${n.namespaceURI}"`;
    n.attrs.forEach((v, k) => { s += ` ${k}="${esc(v, true)}"`; });
    if (!n.childNodes.length) return s + "/>";
    return s + ">" + n.childNodes.map((c) => serialize(c, n.namespaceURI)).join("") + `</${n.tagName}>`;
  }
  // Uncompressed PNG (zlib stored blocks): deterministic and dependency-free.
  const CRC = new Int32Array(256).map((_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c; });
  const crc32 = (b) => { let c = -1; for (const x of b) c = CRC[(c ^ x) & 255] ^ (c >>> 8); return (c ^ -1) >>> 0; };
  function encodePNG(img) {
    const { width: w, height: h, data } = img, raw = new Uint8Array((w * 4 + 1) * h);
    for (let y = 0; y < h; y++) raw.set(data.subarray(y * w * 4, (y + 1) * w * 4), y * (w * 4 + 1) + 1);
    const blocks = []; for (let i = 0; i < raw.length || i === 0; i += 65535) { const part = raw.subarray(i, i + 65535), last = i + 65535 >= raw.length;
      blocks.push(Uint8Array.of(last ? 1 : 0, part.length & 255, part.length >> 8, ~part.length & 255, (~part.length >> 8) & 255), part); if (last) break; }
    let a = 1, b2 = 0; for (const x of raw) { a = (a + x) % 65521; b2 = (b2 + a) % 65521; }
    const z = concat([Uint8Array.of(0x78, 0x01), ...blocks, u32((b2 << 16) | a)]);
    const chunk = (t, d) => { const td = concat([Uint8Array.from(t, (c) => c.charCodeAt(0)), d]); return concat([u32(d.length), td, u32(crc32(td))]); };
    return concat([Uint8Array.of(137, 80, 78, 71, 13, 10, 26, 10), chunk("IHDR", concat([u32(w), u32(h), Uint8Array.of(8, 6, 0, 0, 0)])), chunk("IDAT", z), chunk("IEND", new Uint8Array(0))]);
  }
  function u32(v) { return Uint8Array.of(v >>> 24, (v >>> 16) & 255, (v >>> 8) & 255, v & 255); }
  function concat(list) { const out = new Uint8Array(list.reduce((n, x) => n + x.length, 0)); let o = 0; for (const x of list) { out.set(x, o); o += x.length; } return out; }
  function base64(bytes) { const A = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; let s = "";
    for (let i = 0; i < bytes.length; i += 3) { const n = (bytes[i] << 16) | ((bytes[i + 1] ?? 0) << 8) | (bytes[i + 2] ?? 0);
      s += A[n >> 18] + A[(n >> 12) & 63] + (i + 1 < bytes.length ? A[(n >> 6) & 63] : "=") + (i + 2 < bytes.length ? A[n & 63] : "="); } return s; }

  g.XMLSerializer = class { serializeToString(n) { return serialize(n, null); } };
  g.document = new Document();
  g.DOMParser = undefined;
})();
