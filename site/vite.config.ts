import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  base: "./",
  plugins: [react()],
  build: { outDir: "../build/site", emptyOutDir: true, assetsInlineLimit: 0, target: "safari15", cssTarget: "safari15", chunkSizeWarningLimit: 700 },
});
