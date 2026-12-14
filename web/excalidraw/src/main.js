// Dev Notes — página do editor de desenho (Excalidraw, MIT), usada pela API.
//
// Conversa com o app:
//   app → página: DevNotes.load({ svg, theme, lang }), DevNotes.save(), DevNotes.setTheme(t)
//   página → app: window.webkit.messageHandlers.devnotes.postMessage(JSON)
//     { event: "ready" } | { event: "loaded" } | { event: "changed" }
//     { event: "save", svg } | { event: "error", message }
import React from "react";
import { createRoot } from "react-dom/client";
import {
  Excalidraw,
  MainMenu,
  exportToSvg,
  getSceneVersion,
  loadFromBlob,
} from "@excalidraw/excalidraw";
import "@excalidraw/excalidraw/index.css";

const h = React.createElement;

function post(msg) {
  const text = JSON.stringify(msg);
  try {
    window.webkit.messageHandlers.devnotes.postMessage(text);
  } catch (e) {
    console.log("[devnotes]", text);
  }
}

let api = null;
let loading = false;
// Versão do desenho já carregada/salva: "changed" só quando os elementos mudam
// (não ao rolar, dar zoom ou selecionar).
let baseline = -1;
const state = { theme: "light", lang: "pt-BR" };
let rerender = () => {};

async function load(opts = {}) {
  if (opts.theme) state.theme = opts.theme;
  if (opts.lang) state.lang = opts.lang;
  rerender();
  if (!api) return;
  loading = true;
  try {
    if (opts.svg) {
      const blob = new Blob([opts.svg], { type: "image/svg+xml" });
      const scene = await loadFromBlob(blob, null, null);
      if (scene.files) api.addFiles(Object.values(scene.files));
      api.updateScene({
        elements: scene.elements,
        appState: { ...scene.appState, theme: state.theme },
      });
      await redrawWithFonts();
      api.scrollToContent(api.getSceneElements(), { fitToContent: true });
    } else {
      api.resetScene();
    }
    baseline = getSceneVersion(api.getSceneElementsIncludingDeleted());
    post({ event: "loaded" });
  } catch (e) {
    post({ event: "error", message: String(e && e.message || e) });
  } finally {
    setTimeout(() => { loading = false; }, 0);
  }
}

// Excalidraw only loads the fonts of a scene given at start-up; a scene loaded
// later is drawn with a fallback font. Load the fonts the texts use, then draw
// the texts again (new element objects drop the cached rendering).
const FONT_NAMES = { 1: "Virgil", 2: "Helvetica", 3: "Cascadia", 5: "Excalifont", 6: "Nunito",
  7: "Lilita One", 8: "Comic Shanns", 9: "Liberation Sans", 10: "Assistant" };
async function redrawWithFonts() {
  const texts = api.getSceneElements().filter((e) => e.type === "text");
  if (texts.length === 0) return;
  const loads = [];
  for (const e of texts) {
    const name = FONT_NAMES[e.fontFamily];
    if (name) loads.push(document.fonts.load(`20px "${name}"`, e.text || "a").catch(() => {}));
  }
  await Promise.all(loads);
  api.updateScene({
    elements: api.getSceneElementsIncludingDeleted().map((e) =>
      e.type === "text" ? { ...e, version: e.version + 1, versionNonce: Math.floor(Math.random() * 2 ** 31) } : e),
  });
}

async function save() {
  if (!api) return;
  try {
    const elements = api.getSceneElements();
    const svg = await exportToSvg({
      elements,
      appState: {
        ...api.getAppState(),
        exportEmbedScene: true,
        exportBackground: true,
        exportWithDarkMode: false,
      },
      files: api.getFiles(),
      exportPadding: 16,
    });
    baseline = getSceneVersion(api.getSceneElementsIncludingDeleted());
    post({ event: "save", svg: svg.outerHTML });
  } catch (e) {
    post({ event: "error", message: String(e && e.message || e) });
  }
}

window.DevNotes = {
  load,
  save,
  setTheme(t) { state.theme = t; rerender(); },
  // Usado pelo autoteste.
  elementCount() { return api ? api.getSceneElements().length : -1; },
  addTestText(text) {
    if (!api) return;
    const el = {
      type: "text", id: "devnotes-test-" + Date.now(), x: 80, y: 80, width: 200, height: 25,
      angle: 0, strokeColor: "#1e1e1e", backgroundColor: "transparent", fillStyle: "solid",
      strokeWidth: 1, strokeStyle: "solid", roughness: 1, opacity: 100, groupIds: [],
      frameId: null, roundness: null, seed: 1, version: 1, versionNonce: 1, isDeleted: false,
      boundElements: null, updated: Date.now(), link: null, locked: false, text,
      fontSize: 20, fontFamily: 5, textAlign: "left", verticalAlign: "top",
      containerId: null, originalText: text, autoResize: true, lineHeight: 1.25, index: null,
    };
    api.updateScene({ elements: [...api.getSceneElements(), el] });
  },
};

function App() {
  const [, force] = React.useState(0);
  rerender = () => force((n) => n + 1);
  return h(
    Excalidraw,
    {
      excalidrawAPI: (a) => {
        if (!api && a) { api = a; post({ event: "ready" }); }
      },
      theme: state.theme,
      langCode: state.lang,
      onChange: (elements) => {
        if (loading || baseline < 0) return;
        const v = getSceneVersion(elements);
        if (v !== baseline) { baseline = v; post({ event: "changed" }); }
      },
      UIOptions: {
        canvasActions: {
          loadScene: false,
          saveToActiveFile: false,
          export: false,
          saveAsImage: true,
          toggleTheme: false,
        },
      },
    },
    h(
      MainMenu,
      null,
      h(MainMenu.DefaultItems.SaveAsImage),
      h(MainMenu.DefaultItems.ClearCanvas),
      h(MainMenu.DefaultItems.ChangeCanvasBackground),
    ),
  );
}

createRoot(document.getElementById("root")).render(h(App));
