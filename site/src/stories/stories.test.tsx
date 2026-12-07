import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { MotionConfig } from "motion/react";
import { render as prerender } from "@/entry-server";
import { ColorWindow } from "@/components/color-window";
import { CLICK_LENGTH, clickPhase } from "@/components/scene";
import { FADE_SECONDS, HOLD_SECONDS, PLAY_SECONDS, storyFrame } from "@/components/story";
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

  it("shows its still with Reduce Motion", () => {
    const { container } = render(<MotionConfig reducedMotion="always"><CopyAreaStory /></MotionConfig>);
    expect(container.querySelector("section#copy-area")).not.toBeNull();
    expect(container.querySelector("[data-story-still]")).not.toBeNull();
  });

  it("plays its scene by itself once the page is live, as a video: the scroll drives nothing", () => {
    const { container } = render(<CopyAreaStory />);
    expect(container.querySelector("[data-story-still]")).toBeNull();
    expect(container.querySelector(".sticky")).toBeNull();
    expect(container.querySelector("section#copy-area")!.className).not.toMatch(/\bh-\[/);
  });
});

describe("a story's playback", () => {
  it("plays slowly, in about a quarter of a minute", () => {
    expect(PLAY_SECONDS).toBeGreaterThanOrEqual(12);
    expect(storyFrame(0)).toEqual({ progress: 0, opacity: 1 });
    expect(storyFrame(PLAY_SECONDS / 2).progress).toBeCloseTo(0.5);
  });

  it("holds its last frame, fades, then starts over", () => {
    expect(storyFrame(PLAY_SECONDS + 1)).toEqual({ progress: 1, opacity: 1 });
    const end = PLAY_SECONDS + HOLD_SECONDS;
    expect(storyFrame(end + FADE_SECONDS / 2).opacity).toBeCloseTo(0.5);
    expect(storyFrame(end + FADE_SECONDS * 1.5).progress).toBe(0);
    const cycle = end + FADE_SECONDS * 2;
    expect(storyFrame(cycle + 3).progress).toBeCloseTo(storyFrame(3).progress);
  });
});

describe("a click on the stage", () => {
  it("shows as a dark circle that fades out just after the click, as macOS draws it", () => {
    const clicks = [0.2, 0.6];
    expect(clickPhase(0.1, clicks)).toBe(0);
    expect(clickPhase(0.2, clicks)).toBe(0);
    expect(clickPhase(0.2 + CLICK_LENGTH / 2, clicks)).toBeCloseTo(0.5);
    expect(clickPhase(0.4, clicks)).toBe(0);
    expect(clickPhase(0.6 + CLICK_LENGTH / 4, clicks)).toBeCloseTo(0.25);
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
