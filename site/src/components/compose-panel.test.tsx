import { afterEach, describe, expect, it, vi } from "vitest";
import { act, cleanup, fireEvent, render, renderHook, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MotionConfig } from "motion/react";
import { ComposePanel, usePageSwap } from "@/components/compose-panel";
import { useToolbox } from "@/compose/toolbox";

function Harness({ removable = true, hideAll = false }: { removable?: boolean; hideAll?: boolean }) {
  const box = useToolbox();
  return (
    <>
      <ComposePanel box={box} onRemove={removable ? (id) => box.setShown(id, false, false) : undefined} />
      {hideAll && (
        <button type="button" onClick={() => box.visible.forEach((t) => box.setShown(t.id, false, false))}>
          hide all
        </button>
      )}
    </>
  );
}

describe("ComposePanel", () => {
  it("shows five tabs, Capture open, nine removable tiles", () => {
    render(<Harness />);
    expect(screen.getAllByRole("tab")).toHaveLength(5);
    expect(screen.getByRole("tab", { name: "Capture" }).getAttribute("aria-selected")).toBe("true");
    expect(screen.getAllByRole("button", { name: /^Remove/ })).toHaveLength(9);
  });

  it("takes a tool out when its tile is clicked, and stays on the tab", async () => {
    const user = userEvent.setup();
    const { container } = render(<Harness />);
    await user.click(screen.getByRole("button", { name: "Remove Copy Area from the panel" }));
    await vi.waitFor(() => expect(container.querySelector('[data-tile="clip"]')).toBeNull());
    expect(screen.getByRole("tab", { name: "Capture" }).getAttribute("aria-selected")).toBe("true");
  });

  it("drops the Media tab once its three tools are out", async () => {
    const user = userEvent.setup();
    render(<Harness />);
    await user.click(screen.getByRole("tab", { name: "Media" }));
    for (const name of ["Download Video", "Convert Video", "Convert Image"]) {
      await user.click(await screen.findByRole("button", { name: `Remove ${name} from the panel` }));
    }
    await vi.waitFor(() => expect(screen.queryByRole("tab", { name: "Media" })).toBeNull());
  });

  it("moves between tabs with the arrow keys, wrapping around", async () => {
    const user = userEvent.setup();
    render(<Harness />);
    screen.getByRole("tab", { name: "Capture" }).focus();
    await user.keyboard("{ArrowRight}");
    const pick = screen.getByRole("tab", { name: "Pick" });
    expect(pick.getAttribute("aria-selected")).toBe("true");
    expect(document.activeElement).toBe(pick);

    screen.getByRole("tab", { name: "Recent" }).focus();
    await user.keyboard("{ArrowLeft}");
    const system = screen.getByRole("tab", { name: "System" });
    expect(system.getAttribute("aria-selected")).toBe("true");
    expect(document.activeElement).toBe(system);
  });

  it("reserves each tab's semibold width, so tabs keep their place when one opens, as in the app", () => {
    render(<Harness />);
    for (const tab of screen.getAllByRole("tab")) {
      const sizer = tab.querySelector('[aria-hidden="true"]');
      expect(sizer, tab.textContent!).not.toBeNull();
      expect(sizer!.className).toContain("font-semibold");
      expect(sizer!.className).toContain("invisible");
      expect(tab.className).not.toContain("font-semibold");
    }
    expect(screen.getByRole("tab", { name: "Capture" })).toBeTruthy();
  });

  it("renders plain tiles when nothing can be removed", () => {
    const { container } = render(<Harness removable={false} />);
    expect(screen.queryAllByRole("button", { name: /^Remove/ })).toHaveLength(0);
    const tile = container.querySelector('[data-tile="zone"]');
    expect(tile).not.toBeNull();
    expect(tile!.tagName).not.toBe("BUTTON");
  });

  it("says so when the panel is empty", async () => {
    const user = userEvent.setup();
    render(<Harness hideAll />);
    await user.click(screen.getByRole("button", { name: "hide all" }));
    expect(await screen.findByText("No tools in the panel.")).toBeTruthy();
  });
});

describe("usePageSwap", () => {
  afterEach(() => vi.useRealTimers());

  it("runs the app's PageSwap: fade out, swap and resize at 90 ms, fade in at 340 ms", () => {
    vi.useFakeTimers();
    const { result, rerender } = renderHook(({ k }) => usePageSwap(k), { initialProps: { k: "capture" } });
    rerender({ k: "pick" });
    expect(result.current.shownKey).toBe("capture");
    expect(result.current.visible).toBe(false);

    act(() => vi.advanceTimersByTime(89));
    expect(result.current.shownKey).toBe("capture");

    act(() => vi.advanceTimersByTime(1));
    expect(result.current.shownKey).toBe("pick");
    expect(result.current.resizing).toBe(true);

    act(() => vi.advanceTimersByTime(249));
    expect(result.current.visible).toBe(false);

    act(() => vi.advanceTimersByTime(1));
    expect(result.current.visible).toBe(true);
    expect(result.current.resizing).toBe(false);
  });

  it("shows the new page at once when the page on screen has gone", () => {
    vi.useFakeTimers();
    const gone = new Set<string>();
    const { result, rerender } = renderHook(({ k }) => usePageSwap(k, (shown) => gone.has(shown)), {
      initialProps: { k: "media" },
    });
    gone.add("media");
    rerender({ k: "capture" });
    expect(result.current).toEqual({ shownKey: "capture", visible: true, resizing: false });
  });

  it("fades the new page in at the swap when the panel keeps its height, as the app does", () => {
    vi.useFakeTimers();
    const { result, rerender } = renderHook(({ k }) => usePageSwap(k, undefined, () => false), {
      initialProps: { k: "pick" },
    });
    rerender({ k: "media" });
    act(() => vi.advanceTimersByTime(89));
    expect(result.current).toEqual({ shownKey: "pick", visible: false, resizing: false });
    act(() => vi.advanceTimersByTime(1));
    expect(result.current).toEqual({ shownKey: "media", visible: true, resizing: false });
  });

  it("asks whether to resize from the page on screen to the next one", () => {
    vi.useFakeTimers();
    const asked: string[] = [];
    const { rerender } = renderHook(({ k }) => usePageSwap(k, undefined, (from, to) => (asked.push(`${from}>${to}`), true)), {
      initialProps: { k: "capture" },
    });
    rerender({ k: "pick" });
    act(() => vi.advanceTimersByTime(90));
    expect(asked).toEqual(["capture>pick"]);
  });

  it("swaps at once when the key changes while the page is already hidden", () => {
    vi.useFakeTimers();
    const { result, rerender } = renderHook(({ k }) => usePageSwap(k), { initialProps: { k: "capture" } });
    rerender({ k: "pick" });
    act(() => vi.advanceTimersByTime(50));
    rerender({ k: "media" });
    expect(result.current).toEqual({ shownKey: "media", visible: false, resizing: true });
    act(() => vi.advanceTimersByTime(249));
    expect(result.current.visible).toBe(false);
    act(() => vi.advanceTimersByTime(1));
    expect(result.current).toEqual({ shownKey: "media", visible: true, resizing: false });
  });
});

describe("ComposePanel's tab change", () => {
  afterEach(() => vi.useRealTimers());

  const busyAt = (ms: number, from: string, to: string) => {
    vi.useFakeTimers();
    render(<Harness />);
    fireEvent.click(screen.getByRole("tab", { name: from }));
    act(() => vi.advanceTimersByTime(400));
    fireEvent.click(screen.getByRole("tab", { name: to }));
    act(() => vi.advanceTimersByTime(ms));
    return screen.getByRole("tabpanel").getAttribute("aria-busy");
  };

  it("shows a page of as many rows at 90 ms (Pick to Media, one row each)", () => {
    expect(busyAt(89, "Pick", "Media")).toBe("true");
    cleanup();
    expect(busyAt(90, "Pick", "Media")).toBe("false");
  });

  it("resizes to a page of another height, shown at 340 ms (Pick to Capture)", () => {
    expect(busyAt(339, "Pick", "Capture")).toBe("true");
    cleanup();
    expect(busyAt(340, "Pick", "Capture")).toBe("false");
  });

  it("does not resize with Reduce Motion: shown at 90 ms (Pick to Capture)", () => {
    vi.useFakeTimers();
    render(<MotionConfig reducedMotion="always"><Harness /></MotionConfig>);
    fireEvent.click(screen.getByRole("tab", { name: "Pick" }));
    act(() => vi.advanceTimersByTime(400));
    fireEvent.click(screen.getByRole("tab", { name: "Capture" }));
    act(() => vi.advanceTimersByTime(90));
    expect(screen.getByRole("tabpanel").getAttribute("aria-busy")).toBe("false");
  });
});
