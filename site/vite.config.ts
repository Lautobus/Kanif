/// <reference types="vitest/config" />
import { readFileSync } from "node:fs";
import path from "node:path";
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

// The site shows the version of the app it sits next to (../VERSION).
const version = readFileSync(path.resolve(import.meta.dirname, "../VERSION"), "utf8").trim();

export default defineConfig({
  base: "./", // works on a GitHub Pages project path (/kanif/) as well as a custom domain
  plugins: [react(), tailwindcss()],
  resolve: { alias: { "@": path.resolve(import.meta.dirname, "./src") } },
  define: { __KANIF_VERSION__: JSON.stringify(version) },
  test: { environment: "jsdom", setupFiles: ["./src/test/setup.ts"] },
});
