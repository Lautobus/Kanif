// What the site says about Kanif. Tool names and help come word for word from the app
// (Sources/Kanif/Tools.swift), so the site and the panel never disagree.

export const VERSION = __KANIF_VERSION__;

/** The GitHub repository: every link uses it. */
export const REPO_URL = "https://github.com/Lautobus/Kanif";
export const DOWNLOAD_URL = `${REPO_URL}/releases/latest`;

/** Where the pictures live (public/img), relative so the site works under any path. */
// Relative on purpose: the site is one page, so "./img" works at a domain's root and under a
// project path (GitHub Pages' /kanif/) alike, and the prerendered HTML matches the client's.
export const img = (path: string) => `./img/${path}`;

export type Category = "capture" | "pick" | "media" | "system";

export interface Tool {
  id: string;
  name: string;
  category: Category;
  help: string;
  /** For on/off tools: the line under the name, off and on. */
  states?: [string, string];
}

export const TOOLS: Tool[] = [
  { id: "zone", name: "Capture Area", category: "capture",
    help: "Click one corner, then the other (the loupe helps you aim). Then click the thumbnail to mark up or crop." },
  { id: "window", name: "Capture Window", category: "capture",
    help: "Click the window to capture. Esc to cancel." },
  { id: "screen", name: "Capture Screen", category: "capture",
    help: "Captures the screen under the pointer." },
  { id: "clip", name: "Copy Area", category: "capture",
    help: "Select an area: it goes to the clipboard, without creating a file." },
  { id: "clip-window", name: "Copy Window", category: "capture",
    help: "Click a window: it goes to the clipboard, without creating a file. Esc to cancel." },
  { id: "clip-screen", name: "Copy Screen", category: "capture",
    help: "The screen under the pointer goes to the clipboard, without creating a file." },
  { id: "video-zone", name: "Record Area", category: "capture",
    help: "Select an area and recording starts. Stop it with the floating Stop button." },
  { id: "video-window", name: "Record Window", category: "capture",
    help: "Click a window and recording starts on its area (keep the window in place). Stop it with the floating Stop button." },
  { id: "video-screen", name: "Record Screen", category: "capture",
    help: "Records the screen under the pointer. Stop it with the floating Stop button." },
  { id: "text-zone", name: "Text from Area", category: "pick",
    help: "Select an area: the text it contains is copied to the clipboard (recognized by macOS, offline)." },
  { id: "color-picker", name: "Color Picker", category: "pick",
    help: "Click any pixel on the screen (the loupe helps you aim): its color is copied, and the Color Picker window shows it in every format, with its shades, harmonies and contrast." },
  { id: "download-video", name: "Download Video", category: "media",
    help: "Downloads the video of a web page from its link (copied, pasted or dropped)." },
  { id: "convert-video", name: "Convert Video", category: "media",
    help: "Converts videos to MP4 (H.264 or HEVC) or MOV ProRes, keeping or reducing the size." },
  { id: "convert-image", name: "Convert Image", category: "media",
    help: "Converts images (HEIC from the iPhone, PNG, TIFF…) to JPEG, PNG, HEIC or TIFF, keeping or reducing the size." },
  { id: "awake", name: "Stay Awake", category: "system", states: ["Off", "On"],
    help: "Keeps the Mac and the display awake until you turn it off." },
  { id: "hidden", name: "Hidden Files", category: "system", states: ["Hidden", "Shown"],
    help: "Shows or hides hidden files in the Finder." },
  { id: "sleep", name: "Sleep Display", category: "system",
    help: "Turns the display off right away." },
];

export const tool = (id: string) => {
  const found = TOOLS.find((t) => t.id === id);
  if (!found) throw new Error(`Unknown tool ${id}`);
  return found;
};

/** The panel's tabs, in the app's order. "Recent" shows the last tools used. */
export const PANEL_TABS = [
  { id: "recent", title: "Recent" },
  { id: "capture", title: "Capture" },
  { id: "pick", title: "Pick" },
  { id: "media", title: "Media" },
  { id: "system", title: "System" },
] as const;
export type PanelTab = (typeof PANEL_TABS)[number]["id"];

/** A plausible "Recent" tab for the demo. */
export const DEMO_RECENTS = ["zone", "color-picker", "text-zone", "download-video", "clip", "awake"];
