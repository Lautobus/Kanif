import { describe, expect, it } from "vitest";
import { render as prerender } from "@/entry-server";

describe("the prerendered page", () => {
  const html = prerender();

  it("goes from the stories to the catalogue, then privacy and install", () => {
    const at = ["copy-area", "color-picker", "download-video", "tools", "privacy", "install"]
      .map((id) => html.indexOf(`id="${id}"`));
    for (const i of at) expect(i).toBeGreaterThan(-1);
    expect([...at].sort((a, b) => a - b)).toEqual(at);
  });

  it("has no more of the old tool sections", () => {
    expect(html).not.toContain("Three switches for the Mac");
  });

  it("keeps the seven privacy facts", () => {
    for (const fact of ["Two permissions", "Your browser, only when asked", "Everything inside the app", "Online only when asked",
      "Location removed", "Notarized", "Open source"]) expect(html).toContain(fact);
  });
});
