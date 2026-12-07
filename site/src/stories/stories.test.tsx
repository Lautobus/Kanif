import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { MotionConfig } from "motion/react";
import { render as prerender } from "@/entry-server";
import { ColorWindow } from "@/components/color-window";
import { CopyAreaStory } from "@/stories/copy-area";
import { DownloadRow } from "@/stories/download-video";
import { tool } from "@/content";
import { contrast, textColor, token } from "@/test/contrast";

const page = () => new DOMParser().parseFromString(prerender(), "text/html");

describe("every story", () => {
  it("leaves its still's scale to CSS in the prerendered page, read without JavaScript", () => {
    const doc = page();
    for (const id of ["copy-area", "color-picker", "download-video"]) {
      const stage = doc.querySelector(`section#${id} [data-stage]`) as HTMLElement | null;
      expect(stage, id).not.toBeNull();
      expect(stage!.style.transform, id).toBe("");
    }
  });

  it("dims the steps not reached yet to a gray that stays readable (4.5:1 on the ground)", () => {
    const { container } = render(<CopyAreaStory />);
    const waiting = [...container.querySelectorAll("li")].filter((li) => !li.hasAttribute("aria-current"));
    expect(waiting.length).toBeGreaterThan(0);
    for (const li of waiting) {
      for (const p of li.querySelectorAll("p")) {
        expect(contrast(textColor(p), token("ground")), p.textContent!).toBeGreaterThanOrEqual(4.5);
      }
    }
  });

  it("is headed by its tool's icon, the one in the panel", () => {
    const doc = page();
    for (const [section, icon] of [["copy-area", "clip"], ["color-picker", "color-picker"], ["download-video", "download-video"]]) {
      const head = doc.querySelector(`section#${section} [data-story-icon]`) as HTMLImageElement | null;
      expect(head, section).not.toBeNull();
      expect(head!.getAttribute("src")!.endsWith(`icons/${icon}.png`), section).toBe(true);
      expect(head!.compareDocumentPosition(doc.querySelector(`section#${section} h2`)!) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    }
  });
});

describe("Copy Area story", () => {
  it("is prerendered word for word", () => {
    const doc = page();
    const section = doc.querySelector("section#copy-area")!;
    expect(section).not.toBeNull();
    expect(section.querySelector("h2")!.textContent).toBe("Copy a piece of the screen, paste it anywhere");
    const text = section.textContent!;
    for (const s of [
      "Choose Copy Area", "In the panel, one click from the menu bar.",
      "Click one corner, then the other", "The screen holds still and the loupe helps you aim, down to the pixel.",
      "Paste it anywhere with ⌘V", "In a message, a document, a chat with an assistant. No file left on the desktop.",
    ]) expect(text).toContain(s);
  });

  it("never promises a shortcut", () => {
    expect(page().body.textContent!.toLowerCase()).not.toContain("shortcut");
  });

  it("shows its still, not a scroll scene, with Reduce Motion", () => {
    const { container } = render(<MotionConfig reducedMotion="always"><CopyAreaStory /></MotionConfig>);
    expect(container.querySelector("section#copy-area")).not.toBeNull();
    expect(container.querySelector("[data-story-still]")).not.toBeNull();
    expect(container.querySelector(".sticky")).toBeNull();
  });

  it("plays its scene from the scroll once the page is live", () => {
    const { container } = render(<CopyAreaStory />);
    expect(container.querySelector(".sticky")).not.toBeNull();
    expect(container.querySelector("[data-story-still]")).toBeNull();
  });

  it("gives its scene's height to the CSS that pins it in the middle of the window", () => {
    const height = vi.spyOn(HTMLElement.prototype, "offsetHeight", "get").mockReturnValue(480);
    try {
      const { container } = render(<CopyAreaStory />);
      const pinned = container.querySelector<HTMLElement>(".sticky")!;
      expect(pinned.style.getPropertyValue("--story-h")).toBe("480px");
    } finally {
      height.mockRestore();
    }
  });

  it("shows its still when the window is too short for the scene (a phone held sideways)", () => {
    const real = window.matchMedia;
    window.matchMedia = ((query: string) => ({ ...real(query), matches: query.includes("max-height") })) as typeof window.matchMedia;
    try {
      const { container } = render(<CopyAreaStory />);
      expect(container.querySelector("[data-story-still]")).not.toBeNull();
      expect(container.querySelector(".sticky")).toBeNull();
    } finally {
      window.matchMedia = real;
    }
  });
});

describe("Color Picker story", () => {
  it("is prerendered word for word", () => {
    const section = page().querySelector("section#color-picker")!;
    expect(section).not.toBeNull();
    expect(section.querySelector("h2")!.textContent).toBe("Pick any color on the screen");
    const text = section.textContent!;
    for (const s of [
      "Choose Color Picker", "In the panel, one click from the menu bar.",
      "Click any pixel on the screen", "The loupe helps you aim.",
      "Its color is copied", "The Color Picker window shows it in every format, with its shades, harmonies and contrast.",
    ]) expect(text).toContain(s);
  });

  it("shows the view it is given in the Color Picker window", () => {
    render(<ColorWindow view={3} />);
    expect(screen.getByRole("tab", { name: "Contrast" }).getAttribute("aria-selected")).toBe("true");
    expect(screen.getByRole("tab", { name: "Codes" }).getAttribute("aria-selected")).toBe("false");
  });
});

describe("Download Video story", () => {
  it("is prerendered word for word, with the tool's own help", () => {
    const section = page().querySelector("section#download-video")!;
    expect(section).not.toBeNull();
    expect(section.querySelector("h2")!.textContent).toBe("Download a video from its link");
    const text = section.textContent!;
    for (const s of [
      "Copy the link of a page", "From the browser’s address bar.",
      "Paste it in Download Video", tool("download-video").help,
      "Find it in the Finder", "Show in Finder selects the file.",
    ]) expect(text).toContain(s);
  });

  it("names no video site or player", () => {
    const html = page().querySelector("section#download-video")!.outerHTML.toLowerCase();
    for (const brand of ["youtube", "vlc", "vimeo"]) expect(html).not.toContain(brand);
  });

  it("draws a finished download like the app", () => {
    render(<DownloadRow state="done" />);
    expect(screen.getByText("Saved to Downloads")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Show in Finder" })).toBeTruthy();
  });
});
