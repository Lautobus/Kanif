import { useState } from "react";
import { easeInOut, motion, useMotionValueEvent, useTransform, type MotionValue } from "motion/react";
import { ColorWindow } from "@/components/color-window";
import { ComposePanel } from "@/components/compose-panel";
import { Click, GenericWindow, Loupe, Pointer } from "@/components/scene";
import { Story, type StoryStep } from "@/components/story";
import { useToolbox } from "@/compose/toolbox";

// The color every shots/color-*.png was rendered on, the Pick category's yellow: the pixel the loupe picks.
const PICKED: string = "#FFD129";
// A plain document, and the block of color in it, on the 880 × 520 stage.
const DOC = { x: 46, y: 58, w: 400 };
const BLOCK = { x: 70, y: 226, w: 352, h: 132 };
// The Color Picker window that opens once the color is picked.
const COLOR_WINDOW = { x: 474, y: 44 };
// The Color Picker tile in the panel, where the pointer goes.
const TILE = { x: 672, y: 144 };

const STEPS: StoryStep[] = [
  { at: 0, title: "Choose Color Picker", text: "In the panel, one click from the menu bar." },
  { at: 0.26, title: "Click any pixel on the screen", text: "The loupe helps you aim." },
  { at: 0.56, title: "Its color is copied", text: "The Color Picker window shows it in every format, with its shades, harmonies and contrast." },
];

export function ColorPickerStory() {
  return (
    <Story
      id="color-picker"
      tool="color-picker"
      title="Pick any color on the screen"
      steps={STEPS}
      renderStage={(p) => <Stage p={p} />}
      still={<Still />}
    />
  );
}

const inBlock = (x: number, y: number) =>
  x >= BLOCK.x && x <= BLOCK.x + BLOCK.w && y >= BLOCK.y && y <= BLOCK.y + BLOCK.h;

/** The Color Picker window's view at a point of the story: Codes, then Harmonies, then Contrast. */
const viewAt = (p: number) => (p >= 0.84 ? 3 : p >= 0.7 ? 1 : 0);

function Stage({ p }: { p: MotionValue<number> }) {
  const box = useToolbox("pick");
  const at = (input: number[], output: number[]) => useTransform(p, input, output, { clamp: true, ease: easeInOut });

  // Step 1: the panel is open on Pick, the pointer goes to Color Picker and clicks it.
  const panelOpacity = at([0.19, 0.23], [1, 0]);
  const pointerX = at([0.03, 0.13], [430, TILE.x]);
  const pointerY = at([0.03, 0.13], [380, TILE.y]);
  const pointerOpacity = at([0.19, 0.23], [1, 0]);
  // Step 2: the loupe glides over the page to the block of color, and clicks.
  const loupeX = at([0.27, 0.46], [330, 236]);
  const loupeY = at([0.27, 0.46], [150, 300]);
  const loupeOpacity = at([0.24, 0.27, 0.53, 0.56], [0, 1, 1, 0]);
  const loupeScale = at([0.48, 0.49, 0.5], [1, 0.9, 1]);
  const loupeColor = useTransform([loupeX, loupeY], ([x, y]: number[]): string => (inBlock(x, y) ? PICKED : "#ffffff"));
  // Step 3: the Color Picker window opens and goes through its views.
  const windowOpacity = at([0.54, 0.6], [0, 1]);
  const windowY = at([0.54, 0.62], [16, 0]);
  const [view, setView] = useState(() => viewAt(p.get()));
  useMotionValueEvent(p, "change", (v) => setView(viewAt(v)));

  return (
    <div className="relative size-full">
      <Document />

      <motion.div className="absolute right-[18px] top-[10px]" style={{ opacity: panelOpacity }}>
        <ComposePanel box={box} highlight="color-picker" />
      </motion.div>

      <motion.div className="pointer-events-none absolute" style={{ left: loupeX, top: loupeY, opacity: loupeOpacity, scale: loupeScale }}>
        <Click p={p} clicks={[0.48]} />
        <Loupe x={loupeX} y={loupeY} color={loupeColor} className="-left-[44px] -top-[44px]" />
      </motion.div>

      <motion.div className="pointer-events-none absolute" style={{ left: pointerX, top: pointerY, opacity: pointerOpacity }}>
        <Click p={p} clicks={[0.14]} />
        <Pointer />
      </motion.div>

      <motion.div className="absolute" style={{ left: COLOR_WINDOW.x, top: COLOR_WINDOW.y, opacity: windowOpacity, y: windowY }}>
        <ColorWindow view={view} />
      </motion.div>
    </div>
  );
}

/** A plain page with a block of color in it. Another app's window: generic, no brand. */
function Document() {
  return (
    <>
      <GenericWindow title="Untitled" x={DOC.x} y={DOC.y} w={DOC.w}>
        <div className="h-[340px] space-y-3 px-6 pt-6">
          <div className="h-[14px] w-[46%] rounded-full bg-black/[0.16]" />
          <div className="h-[9px] w-[92%] rounded-full bg-black/[0.08]" />
          <div className="h-[9px] w-[84%] rounded-full bg-black/[0.08]" />
          <div className="h-[9px] w-[88%] rounded-full bg-black/[0.08]" />
        </div>
      </GenericWindow>
      <div className="absolute rounded-[6px]" style={{ left: BLOCK.x, top: BLOCK.y, width: BLOCK.w, height: BLOCK.h, background: PICKED }} />
    </>
  );
}

/** The story's last frame: the block of color, and the Color Picker window on Harmonies. */
function Still() {
  return (
    <div className="relative size-full">
      <Document />
      <div className="absolute" style={{ left: COLOR_WINDOW.x, top: COLOR_WINDOW.y }}>
        <ColorWindow view={1} />
      </div>
    </div>
  );
}
