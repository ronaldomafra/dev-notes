import { defineConfig } from "vite";

// Caminhos relativos: a página é servida pelo app (devnotes://), sem servidor.
export default defineConfig({
  base: "./",
  build: {
    outDir: "app",
    emptyOutDir: false,
    assetsDir: "assets",
    chunkSizeWarningLimit: 10000,
    // Nomes fixos (sem hash): remontar sobrescreve os mesmos arquivos e o
    // histórico do git só guarda a diferença.
    rollupOptions: {
      output: {
        entryFileNames: "assets/[name].js",
        chunkFileNames: "assets/[name].js",
        assetFileNames: "assets/[name][extname]",
      },
    },
  },
  define: {
    "process.env.IS_PREACT": JSON.stringify("false"),
  },
});
