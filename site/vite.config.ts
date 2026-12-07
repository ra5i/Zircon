import { defineConfig } from "vite";

// The page is built here, then tools/build_site.py fills in the version, the source URL and the
// compatibility cards from the profiles, and adds the APT repo next to it.
export default defineConfig({
  base: "./",
  build: { outDir: "../build/site", emptyOutDir: true, assetsInlineLimit: 0, target: "es2020", chunkSizeWarningLimit: 700 },
});
