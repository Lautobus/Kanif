import { StrictMode } from "react";
import { createRoot, hydrateRoot } from "react-dom/client";
import { MotionConfig } from "motion/react";
import App from "./App";
import "./index.css";

const root = document.getElementById("root")!;
const app = (
  <StrictMode>
    {/* Motion follows the system's Reduce Motion setting everywhere. */}
    <MotionConfig reducedMotion="user">
      <App />
    </MotionConfig>
  </StrictMode>
);

// The build pre-renders the page into index.html (scripts/prerender.mjs); the dev server doesn't.
if (root.hasChildNodes()) hydrateRoot(root, app);
else createRoot(root).render(app);
