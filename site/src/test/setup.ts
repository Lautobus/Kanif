// jsdom lacks a few browser APIs that motion and the page use. Minimal stand-ins, enough to render.
import { afterEach } from "vitest";
import { cleanup } from "@testing-library/react";

class NoopObserver {
  observe() {}
  unobserve() {}
  disconnect() {}
  takeRecords() { return []; }
}

const g = globalThis as Record<string, unknown>;
g.ResizeObserver ??= NoopObserver;
g.IntersectionObserver ??= NoopObserver;

if (!window.matchMedia) {
  window.matchMedia = (query: string) => ({
    matches: false,
    media: query,
    onchange: null,
    addListener() {},
    removeListener() {},
    addEventListener() {},
    removeEventListener() {},
    dispatchEvent: () => false,
  }) as MediaQueryList;
}

window.scrollTo = (() => {}) as typeof window.scrollTo;
Element.prototype.scrollBy = function scrollBy() {} as typeof Element.prototype.scrollBy;

afterEach(() => cleanup());
