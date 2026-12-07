import { easeInOut, motion, useTransform, type MotionValue } from "motion/react";
import { ComposePanel } from "@/components/compose-panel";
import { Click, Flash, GenericWindow, Keycap, Loupe, Pointer } from "@/components/scene";
import { Story, type StoryStep } from "@/components/story";
import { useToolbox } from "@/compose/toolbox";
import { img } from "@/content";

// The Color Picker window on the stage (its picture is 380 × 358 points).
const WIN = { x: 70, y: 70, w: 380, h: 358 };
const SHOT = { src: img("shots/color-harmonies.png"), ...WIN };
// The area copied: the harmonies' swatches, in the window's points.
const SEL = { x: 258, y: 100, w: 114, h: 246 };
// The Copy Area tile in the panel, where the pointer goes (measured on the stage).
const TILE = { x: 552, y: 242 };
// The message the area is pasted into.
const MSG = { x: 500, y: 150, w: 330 };

const STEPS: StoryStep[] = [
  { at: 0, title: "Choose Copy Area", text: "In the panel, one click from the menu bar." },
  { at: 0.24, title: "Click one corner, then the other", text: "The screen holds still and the loupe helps you aim, down to the pixel." },
  { at: 0.62, title: "Paste it anywhere with ⌘V", text: "In a message, a document, a chat with an assistant. No file left on the desktop." },
];

export function CopyAreaStory() {
  return (
    <Story
      id="copy-area"
      tool="clip"
      title="Copy a piece of the screen, paste it anywhere"
      steps={STEPS}
      renderStage={(p) => <Stage p={p} />}
      still={<Still />}
    />
  );
}

function Stage({ p }: { p: MotionValue<number> }) {
  const box = useToolbox();
  const at = (input: number[], output: number[]) => useTransform(p, input, output, { clamp: true, ease: easeInOut });

  // Step 1: the panel is open, the pointer goes to Copy Area and clicks it.
  const panelOpacity = at([0.19, 0.23], [1, 0]);
  const pointerX = at([0.03, 0.13], [430, TILE.x]);
  const pointerY = at([0.03, 0.13], [380, TILE.y]);
  const pointerOpacity = at([0.19, 0.23], [1, 0]);
  // Step 2: the screen dims; a click at one corner, the area follows the pointer, a click at the other.
  const dim = at([0.22, 0.26, 0.58, 0.62], [0, 1, 1, 0]);
  const selW = at([0.3, 0.53], [0, SEL.w]);
  const selH = at([0.3, 0.53], [0, SEL.h]);
  const cornerX = useTransform(selW, (w) => WIN.x + SEL.x + w);
  const cornerY = useTransform(selH, (h) => WIN.y + SEL.y + h);
  const crossOpacity = at([0.24, 0.27, 0.56, 0.6], [0, 1, 1, 0]);
  const flash = at([0.56, 0.58, 0.64], [0, 0.85, 0]);
  // Step 3: the message window comes in, ⌘V, the swatches land in it.
  const msgOpacity = at([0.62, 0.68], [0, 1]);
  const msgY = at([0.62, 0.7], [24, 0]);
  const keyOpacity = at([0.72, 0.75, 0.82, 0.85], [0, 1, 1, 0]);
  const pasted = at([0.84, 0.9], [0, 1]);
  const pastedScale = at([0.84, 0.92], [0.9, 1]);

  return (
    <div className="relative size-full">
      <ColorPickerShot />

      <motion.div className="absolute right-[18px] top-[10px]" style={{ opacity: panelOpacity }}>
        <ComposePanel box={box} highlight="clip" />
      </motion.div>

      {/* The screen frozen and dimmed, the area clear. */}
      <motion.div className="pointer-events-none absolute inset-0" style={{ opacity: dim }}>
        <motion.div
          className="absolute outline outline-1 outline-white/90"
          style={{ left: WIN.x + SEL.x, top: WIN.y + SEL.y, width: selW, height: selH, boxShadow: "0 0 0 2000px rgb(0 0 0 / 0.38)" }}
        />
      </motion.div>
      <Flash opacity={flash} rect={{ x: WIN.x + SEL.x, y: WIN.y + SEL.y, w: SEL.w, h: SEL.h }} />

      {/* Crosshair and loupe at the moving corner. */}
      <motion.div className="pointer-events-none absolute" style={{ left: cornerX, top: cornerY, opacity: crossOpacity }}>
        <span className="absolute -left-[9px] top-0 h-px w-[18px] bg-white mix-blend-difference" />
        <span className="absolute -top-[9px] left-0 h-[18px] w-px bg-white mix-blend-difference" />
        <Click p={p} clicks={[0.285, 0.54]} />
        <Loupe x={cornerX} y={cornerY} image={SHOT} />
      </motion.div>

      <motion.div className="pointer-events-none absolute" style={{ left: pointerX, top: pointerY, opacity: pointerOpacity }}>
        <Click p={p} clicks={[0.14]} />
        <Pointer />
      </motion.div>

      <GenericWindow title="New message" x={MSG.x} y={MSG.y} w={MSG.w} style={{ opacity: msgOpacity, y: msgY }}>
        <div className="relative min-h-[230px] px-4 py-3 text-[14px] leading-[1.45]">
          <p>Here are the harmonies for the new header.</p>
          <motion.div style={{ opacity: pasted, scale: pastedScale }} className="mt-3 origin-top-left">
            <PastedArea />
          </motion.div>
          <Keycap className="absolute left-1/2 top-[110px] -translate-x-1/2" style={{ opacity: keyOpacity }}>⌘V</Keycap>
        </div>
      </GenericWindow>
    </div>
  );
}

function ColorPickerShot() {
  return (
    <img src={SHOT.src} alt="" width={WIN.w} height={WIN.h}
      className="absolute rounded-[10px] mac-surface" style={{ left: WIN.x, top: WIN.y, width: WIN.w, height: WIN.h }} />
  );
}

/** The copied swatches, as pasted in the message. */
function PastedArea() {
  const k = 0.62;
  return (
    <div className="overflow-hidden rounded-[6px] shadow-[0_0_0_0.5px_rgb(0_0_0/0.2)]"
      style={{
        width: SEL.w * k, height: SEL.h * k,
        backgroundImage: `url(${SHOT.src})`,
        backgroundSize: `${WIN.w * k}px ${WIN.h * k}px`,
        backgroundPosition: `-${SEL.x * k}px -${SEL.y * k}px`,
      }} />
  );
}

/** The story's last frame: the copied area pasted in the message. */
function Still() {
  return (
    <div className="relative size-full">
      <ColorPickerShot />
      <div className="absolute outline outline-1 outline-white/90"
        style={{ left: WIN.x + SEL.x, top: WIN.y + SEL.y, width: SEL.w, height: SEL.h }} />
      <GenericWindow title="New message" x={MSG.x} y={MSG.y} w={MSG.w}>
        <div className="min-h-[230px] px-4 py-3 text-[14px] leading-[1.45]">
          <p>Here are the harmonies for the new header.</p>
          <div className="mt-3"><PastedArea /></div>
        </div>
      </GenericWindow>
    </div>
  );
}
