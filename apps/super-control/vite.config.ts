import { defineConfig } from "vite";
import vue from "@vitejs/plugin-vue";
import { superControlLocalApi } from "./dev/localApi";

const localApi = superControlLocalApi();
export default defineConfig({
  plugins: [vue(), localApi.plugin],
  server: {
    port: 5176,
    strictPort: true,
    proxy: {
      "/api": {
        target: "http://127.0.0.1:8788",
        proxyTimeout: 30000,
        configure: localApi.configureProxy,
      },
    },
  },
});
