/**
 * The few DOM pieces app.mjs touches, so its boot wiring can run under node:test
 * without a dependency. Not a browser: no layout, styles or real event dispatch.
 */
import { readFileSync } from 'node:fs';

class FakeTarget {
  constructor() { this.listeners = new Map(); }
  addEventListener(type, fn) { this.listeners.set(type, [...(this.listeners.get(type) ?? []), fn]); }
  fire(type, event = {}) {
    for (const fn of this.listeners.get(type) ?? []) fn({ type, target: this, preventDefault() {}, ...event });
  }
}

class FakeElement extends FakeTarget {
  constructor(tag) {
    super();
    this.tag = tag;
    this.attributes = {};
    this.children = [];
    this.text = '';
    this.value = '';
    this.checked = false;
    this.hidden = false;
    this.style = { setProperty(key, value) { this[key] = value; } };
  }
  set textContent(value) { this.text = String(value); this.children = []; }
  get textContent() { return this.text + this.children.map((child) => child.textContent).join(' '); }
  setAttribute(key, value) { this.attributes[key] = value; }
  append(...nodes) { this.children.push(...nodes); }
  replaceChildren(...nodes) { this.text = ''; this.children = nodes; }
  focus() { globalThis.document.activeElement = this; }
  /** Every descendant whose class list includes `name`. */
  byClass(name) {
    const own = String(this.className ?? this.attributes.class ?? '').split(' ').includes(name) ? [this] : [];
    return [...own, ...this.children.flatMap((child) => child.byClass(name))];
  }
}
class FakeInput extends FakeElement {}
class FakeButton extends FakeElement {}

/** Installs browser globals for one test; element ids come from the real index.html. */
export function installFakeDom(t, { search = '', fetchImpl }) {
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  const make = (tag) => (tag === 'button' ? new FakeButton(tag) : tag === 'input' ? new FakeInput(tag) : new FakeElement(tag));
  const byId = new Map([...html.matchAll(/<([a-z0-9]+)\b[^>]*?\sid="([^"]+)"([^>]*)/g)].map(([, tag, id, rest]) => {
    const node = make(tag);
    node.hidden = /\shidden\b/.test(rest);
    return [id, node];
  }));

  const document = Object.assign(new FakeTarget(), {
    documentElement: new FakeElement('html'),
    activeElement: null,
    visibilityState: 'visible',
    getElementById: (id) => byId.get(id) ?? null,
    querySelector: () => null,
    createElement: make,
    createElementNS: (_, tag) => make(tag),
    createTextNode: (text) => Object.assign(new FakeElement('#text'), { text }),
  });
  const stored = new Map();
  const localStorage = {
    getItem: (key) => stored.get(key) ?? null,
    setItem: (key, value) => stored.set(key, value),
    removeItem: (key) => stored.delete(key),
  };
  const ticks = [];
  const window = Object.assign(new FakeTarget(), {
    location: { search },
    localStorage,
    setInterval: (fn, ms) => ticks.push({ fn, ms }),
  });

  const globals = {
    document, window, fetch: fetchImpl,
    HTMLElement: FakeElement, HTMLInputElement: FakeInput, HTMLButtonElement: FakeButton,
    HTMLSelectElement: class {}, HTMLTextAreaElement: class {},
  };
  const previous = Object.fromEntries(Object.keys(globals).map((key) => [key, Object.getOwnPropertyDescriptor(globalThis, key)]));
  for (const [key, value] of Object.entries(globals)) {
    Object.defineProperty(globalThis, key, { value, configurable: true, writable: true });
  }
  t.after(() => {
    for (const [key, descriptor] of Object.entries(previous)) {
      if (descriptor) Object.defineProperty(globalThis, key, descriptor);
      else delete globalThis[key];
    }
  });
  return { $: (id) => byId.get(id), document, window, stored, ticks };
}
