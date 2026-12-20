import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { defineConfig, loadEnv } from "vite";
import react from "@vitejs/plugin-react";

const here = path.dirname(fileURLToPath(import.meta.url));

function readAppVersion(): string {
  for (const candidate of [
    path.resolve(here, "../VERSION"),
    path.resolve(here, "VERSION"),
    "/VERSION",
  ]) {
    try {
      const value = fs.readFileSync(candidate, "utf8").trim();
      if (value) return value.split(/\r?\n/)[0].trim();
    } catch {
      /* fichier absent dans ce contexte de build */
    }
  }
  return "0.0.0";
}

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), "");
  const apiProxyTarget = env.VITE_DEV_PROXY_TARGET || "http://127.0.0.1:8001";

  return {
    plugins: [react()],
    define: {
      __APP_VERSION__: JSON.stringify(readAppVersion()),
    },
    server: {
      port: 5173,
      proxy: {
        "/api": apiProxyTarget,
        "/health": apiProxyTarget,
      },
    },
  };
});
