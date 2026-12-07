import { afterEach, describe, expect, it, vi } from "vitest";
import { act, render, renderHook, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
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

  it("starts over when the key changes mid-sequence", () => {
    vi.useFakeTimers();
    const { result, rerender } = renderHook(({ k }) => usePageSwap(k), { initialProps: { k: "capture" } });
    rerender({ k: "pick" });
    act(() => vi.advanceTimersByTime(50));
    rerender({ k: "media" });
    act(() => vi.advanceTimersByTime(89));
    expect(result.current.shownKey).toBe("capture");
    act(() => vi.advanceTimersByTime(1));
    expect(result.current.shownKey).toBe("media");
  });
});
