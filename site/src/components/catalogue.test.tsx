import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Catalogue } from "@/components/catalogue";
import { TOOLS, TOOL_DETAILS } from "@/content";

// jsdom lays nothing out: give the strip more cards than it shows, as on a real screen.
function withOverflow() {
  vi.spyOn(HTMLElement.prototype, "scrollWidth", "get").mockReturnValue(2200);
  vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(900);
}

afterEach(() => vi.restoreAllMocks());

describe("Catalogue", () => {
  it("is titled with the number of tools, in words", () => {
    render(<Catalogue />);
    expect(screen.getByRole("heading", { level: 2 }).textContent).toBe("All seventeen tools");
  });

  it("has a card per category and the card of tools to come", () => {
    const { container } = render(<Catalogue />);
    expect(container.querySelectorAll("[data-card]").length).toBe(5);
  });

  it("gives the help of every tool outside Capture word for word, then the site's details", () => {
    const { container } = render(<Catalogue />);
    const text = container.textContent!;
    for (const t of TOOLS.filter((t) => t.category !== "capture")) expect(text).toContain(t.help);
    const details = Object.values(TOOL_DETAILS);
    expect(details.length).toBe(5);
    for (const d of details) expect(text).toContain(d!);
  });

  it("shows the nine capture tools once, in their table, each with its help on hover", () => {
    render(<Catalogue />);
    const card = screen.getByRole("article", { name: "Capture" });
    expect(within(card).queryAllByRole("listitem")).toHaveLength(0);
    for (const t of TOOLS.filter((t) => t.category === "capture")) {
      const icon = within(card).getByRole("img", { name: t.name });
      expect(icon.getAttribute("title")).toBe(`${t.name}. ${t.help}`);
    }
  });

  it("links « Suggest a tool » to a new GitHub issue", () => {
    render(<Catalogue />);
    expect(screen.getByRole("link", { name: "Suggest a tool" }).getAttribute("href"))
      .toBe("https://github.com/Lautobus/Kanif/issues/new");
  });

  it("scrolls one card on with « Next »", async () => {
    withOverflow();
    const scrollBy = vi.spyOn(Element.prototype, "scrollBy");
    render(<Catalogue />);
    await userEvent.click(screen.getByRole("button", { name: "Next" }));
    expect(scrollBy).toHaveBeenCalled();
    const [arg] = scrollBy.mock.calls.at(-1)! as unknown as [ScrollToOptions];
    expect(arg.left).toBeGreaterThan(0);
  });

  it("does the same with the right arrow on the strip", () => {
    withOverflow();
    const scrollBy = vi.spyOn(Element.prototype, "scrollBy");
    render(<Catalogue />);
    fireEvent.keyDown(screen.getByRole("region", { name: "All tools, by category" }), { key: "ArrowRight" });
    expect(scrollBy).toHaveBeenCalled();
    const [arg] = scrollBy.mock.calls.at(-1)! as unknown as [ScrollToOptions];
    expect(arg.left).toBeGreaterThan(0);
  });

  it("cannot go back from the first card", () => {
    withOverflow();
    render(<Catalogue />);
    expect((screen.getByRole("button", { name: "Previous" }) as HTMLButtonElement).disabled).toBe(true);
    expect((screen.getByRole("button", { name: "Next" }) as HTMLButtonElement).disabled).toBe(false);
  });
});
