import { describe, expect, it } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { DEMO_RECENTS, TOOLS } from "@/content";
import { countWord, mostRows, panelHeight, screenHeight, useToolbox } from "@/compose/toolbox";

describe("countWord", () => {
  it("spells small counts and falls back to digits past twenty", () => {
    expect(countWord(0)).toBe("No");
    expect(countWord(1)).toBe("One");
    expect(countWord(17)).toBe("Seventeen");
    expect(countWord(21)).toBe("21");
  });
});

describe("heights", () => {
  it("sizes the screen for the biggest category", () => {
    expect(mostRows()).toBe(3); // Capture has nine tools
    expect(panelHeight(3)).toBe(441);
    expect(screenHeight()).toBe(517);
    expect(screenHeight(0.8)).toBe(429);
  });
});

describe("useToolbox", () => {
  it("starts with every tool shown and the Capture tab open", () => {
    const { result } = renderHook(() => useToolbox());
    expect(result.current.visible.length).toBe(17);
    expect(result.current.tabs).toEqual(["recent", "capture", "pick", "media", "system"]);
    expect(result.current.tab).toBe("capture");
  });

  it("drops a tab whose category empties and falls back on the first category left", () => {
    const { result } = renderHook(() => useToolbox());
    act(() => result.current.setTab("media"));
    for (const id of ["download-video", "convert-video", "convert-image"]) {
      act(() => result.current.setShown(id, false));
    }
    expect(result.current.tabs).not.toContain("media");
    expect(result.current.tab).toBe("capture");
  });

  it("opens the tool's tab unless told not to follow", () => {
    const { result } = renderHook(() => useToolbox());
    act(() => result.current.setShown("color-picker", false));
    expect(result.current.tab).toBe("pick");
    act(() => result.current.setTab("recent"));
    act(() => result.current.setShown("zone", false, false));
    expect(result.current.tab).toBe("recent");
  });

  it("leaves hidden tools out of Recent", () => {
    const { result } = renderHook(() => useToolbox());
    act(() => result.current.setShown("zone", false));
    const recent = result.current.tilesFor("recent").map((t) => t.id);
    expect(recent).toEqual(DEMO_RECENTS.filter((id) => id !== "zone"));
  });

  it("empties the panel when every tool is hidden", () => {
    const { result } = renderHook(() => useToolbox());
    for (const t of TOOLS) act(() => result.current.setShown(t.id, false));
    expect(result.current.tabs.length).toBe(0);
    expect(result.current.tab).toBe("recent");
    expect(result.current.tilesFor("recent").length).toBe(0);
  });
});
