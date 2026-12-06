import { useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import { Dock, DockIcon } from "@/components/ui/dock";
import { spring } from "@/lib/springs";
import { img, tool } from "@/content";

/**
 * The three media tools as they sit in the Dock: each one is a small app with its own icon
 * (Magic UI's Dock, magnifying like the real one). Pointing at an icon shows its name above it,
 * as macOS does.
 */
const DOCK_TOOLS = ["download-video", "convert-video", "convert-image"].map(tool);

export function ToolDock() {
  const [shown, setShown] = useState<string | null>(null);
  return (
    <Dock
      iconSize={56}
      iconMagnification={80}
      iconDistance={150}
      direction="bottom"
      className="mt-0 h-[72px] gap-1 rounded-[18px] border-white/15 bg-white/12 px-2 pb-2 pt-0"
    >
      {DOCK_TOOLS.map((t) => (
        <DockIcon
          key={t.id}
          padding={0}
          className="relative rounded-none"
          onMouseEnter={() => setShown(t.id)}
          onMouseLeave={() => setShown(null)}
        >
          <img src={img(`icons/${t.id}.png`)} alt={t.name} draggable={false} className="size-full" />
          <AnimatePresence>
            {shown === t.id && (
              <motion.span
                initial={{ opacity: 0, y: 4 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, transition: spring.fast.exit }}
                transition={spring.fast}
                className="pointer-events-none absolute -top-9 left-1/2 -translate-x-1/2 whitespace-nowrap rounded-[6px] bg-[#2a2d33]/90 px-2.5 py-1 text-[13px] text-white shadow-[0_0_0_0.5px_rgb(0_0_0/0.4)]"
              >
                {t.name}
              </motion.span>
            )}
          </AnimatePresence>
        </DockIcon>
      ))}
    </Dock>
  );
}
