import { describe, expect, it } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MotionConfig } from "motion/react";
import { Hero } from "@/components/hero";
import { TOOLS } from "@/content";
import { render as prerender } from "@/entry-server";

const heading = (name: RegExp) => screen.findByRole("heading", { level: 1, name });

function renderHero({ reduce = true } = {}) {
  return render(reduce ? <MotionConfig reducedMotion="always"><Hero /></MotionConfig> : <Hero />);
}

describe("Hero", () => {
  it("is prerendered with every tool in the panel", () => {
    const doc = new DOMParser().parseFromString(prerender(), "text/html");
    const h1 = doc.querySelector("h1")!.textContent!;
    expect(h1).toContain("Seventeen tools in your menu bar.");
    expect(h1).toContain("Keep the ones you use.");
  });

  it("takes a tool out from the tray", async () => {
    const user = userEvent.setup();
    const { container } = renderHero();
    const slot = screen.getByRole("button", { name: "Capture Area, in the panel" });
    await user.click(slot);
    await heading(/^Sixteen tools in your menu bar\./);
    expect(slot.getAttribute("aria-pressed")).toBe("false");
    await waitFor(() => expect(container.querySelector('[data-tile="zone"]')).toBeNull());
  });

  it("takes a tool out from the panel and moves focus to its slot", async () => {
    const user = userEvent.setup();
    const { container } = renderHero();
    await user.click(screen.getByRole("button", { name: "Remove Copy Area from the panel" }));
    await heading(/^Sixteen tools in your menu bar\./);
    expect(document.activeElement).toBe(container.querySelector('[data-slot="clip"]'));
  });

  it("empties the panel, then counts the one tool put back", async () => {
    const user = userEvent.setup();
    renderHero();
    for (const t of TOOLS) await user.click(screen.getByRole("button", { name: `${t.name}, in the panel` }));
    await heading(/^No tools in your menu bar\./);
    expect(screen.getByText("No tools in the panel.")).toBeTruthy();
    await user.click(screen.getByRole("button", { name: "Color Picker, not in the panel" }));
    await heading(/^One tool in your menu bar\./);
  });

  it("settles after a quick double click on a slot", async () => {
    const user = userEvent.setup();
    const { container } = renderHero({ reduce: false });
    const slot = screen.getByRole("button", { name: "Capture Area, in the panel" });
    await user.click(slot);
    await user.click(slot);
    await heading(/^Seventeen tools in your menu bar\./);
    await waitFor(() => {
      const tiles = [...container.querySelectorAll<HTMLElement>("[data-tile]")];
      expect(tiles.filter((t) => t.style.opacity === "0")).toHaveLength(0);
      expect(document.querySelectorAll("[data-flights] img")).toHaveLength(0);
    }, { timeout: 1500 });
  });

  it("ends the tray with a slot for tools to come, which is not a button", () => {
    renderHero();
    const more = screen.getByText("More tools to come");
    expect(more.closest("button")).toBeNull();
  });
});
