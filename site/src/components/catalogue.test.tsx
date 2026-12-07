import { describe, expect, it } from "vitest";
import { render, screen, within } from "@testing-library/react";
import { Catalogue } from "@/components/catalogue";
import { TOOLS, TOOL_DETAILS } from "@/content";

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

  it("shows every card at once, with nothing to scroll sideways", () => {
    render(<Catalogue />);
    expect(screen.queryByRole("button", { name: "Next" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Previous" })).toBeNull();
    expect(screen.queryByRole("region", { name: "All tools, by category" })).toBeNull();
  });
});
