import { defineConfig } from "vite";
import { fileURLToPath } from "node:url";
import vue from "@vitejs/plugin-vue";
import frappeui from "frappe-ui/vite";

export default defineConfig({
  server: {
    watch: {
      // The smoke test's Chrome profile contains files locked on Windows.
      ignored: ["**/salary-sync-smoke-*", "**/salary-sync-smoke-*/**"],
    },
  },
  // Frappe UI ships Vue and TypeScript source. Let Vite transform it before serving it.
  optimizeDeps: {
    exclude: ["frappe-ui"],
    include: [
      "@codemirror/commands",
      "@codemirror/language",
      "@codemirror/lang-yaml",
      "@codemirror/view",
      "jszip",
    ],
  },
  build: {
    rollupOptions: {
      input: {
        main: fileURLToPath(new URL("./index.html", import.meta.url)),
        authSession: fileURLToPath(new URL("./auth-session.html", import.meta.url)),
      },
    },
  },
  plugins: [
    frappeui({ frappeProxy: false, jinjaBootData: false, buildConfig: false }),
    vue(),
  ],
});
