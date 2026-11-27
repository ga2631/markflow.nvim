#!/usr/bin/env node
// Pure in-memory LaTeX -> SVG (MathJax TeX font) -> PNG (@resvg/resvg-js) renderer.
// Reads LaTeX expression from stdin, writes JSON { width, height, png_b64 } to stdout.
// Zero temporary files, zero PNG files written to disk.

import { createRequire } from "node:module";
import path from "node:path";

const installDir = process.env.MARKFLOW_MATH_DIR || "";
const req = createRequire(
  installDir ? path.join(installDir, "package.json") : import.meta.url
);

const { mathjax } = req("mathjax-full/js/mathjax.js");
const { TeX } = req("mathjax-full/js/input/tex.js");
const { SVG } = req("mathjax-full/js/output/svg.js");
const { liteAdaptor } = req("mathjax-full/js/adaptors/liteAdaptor.js");
const { RegisterHTMLHandler } = req("mathjax-full/js/handlers/html.js");
const { AllPackages } = req("mathjax-full/js/input/tex/AllPackages.js");
const { Resvg } = req("@resvg/resvg-js");

const color = process.env.MARKFLOW_MATH_COLOR || "#E6EDF3";
const displayMode = process.env.MARKFLOW_MATH_DISPLAY !== "0";
const fontSizePx = Number(process.env.MARKFLOW_MATH_FONT_PX || (displayMode ? "26" : "22"));
const scale = Number(process.env.MARKFLOW_MATH_SCALE || "2.2");
const pad = Number(process.env.MARKFLOW_MATH_PAD || (displayMode ? "10" : "2"));

let input = "";
process.stdin.setEncoding("utf8");
process.stdin.on("data", (chunk) => {
  input += chunk;
});

process.stdin.on("end", () => {
  try {
    const latex = input.trim();
    if (!latex) {
      process.stderr.write("empty latex input\n");
      process.exit(1);
    }

    const adaptor = liteAdaptor();
    RegisterHTMLHandler(adaptor);

    const tex = new TeX({ packages: AllPackages });
    const svg = new SVG({ fontCache: "none" });
    const html = mathjax.document("", { InputJax: tex, OutputJax: svg });

    const node = html.convert(latex, { display: displayMode });
    let svgStr = adaptor.innerHTML(node);

    // MathJax outputs width/height in `ex` units; convert to explicit `px` with padding
    const exToPx = fontSizePx * 0.5;
    const wMatch = svgStr.match(/width="([\d.]+)ex"/);
    const hMatch = svgStr.match(/height="([\d.]+)ex"/);
    const wPx = Math.max(20, Math.ceil((wMatch ? parseFloat(wMatch[1]) : 10) * exToPx));
    const hPx = Math.max(16, Math.ceil((hMatch ? parseFloat(hMatch[1]) : 3) * exToPx));

    svgStr = svgStr
      .replace(/width="[\d.]+ex"/, `width="${wPx}px"`)
      .replace(/height="[\d.]+ex"/, `height="${hPx}px"`)
      .replace(/currentColor/g, color);

    // Wrap in padded SVG canvas so strokes/accents never clip at edges
    const totalW = wPx + pad * 2;
    const totalH = hPx + pad * 2;
    const wrappedSvg = `<svg xmlns="http://www.w3.org/2000/svg" width="${totalW}" height="${totalH}" viewBox="0 0 ${totalW} ${totalH}"><g transform="translate(${pad}, ${pad})">${svgStr}</g></svg>`;

    const resvg = new Resvg(wrappedSvg, {
      fitTo: {
        mode: "zoom",
        value: scale,
      },
      background: "rgba(0, 0, 0, 0)",
    });

    const rendered = resvg.render();
    const pngBuf = rendered.asPng();

    process.stdout.write(
      JSON.stringify({
        width: rendered.width,
        height: rendered.height,
        png_b64: pngBuf.toString("base64"),
      })
    );
  } catch (err) {
    process.stderr.write(String(err && err.stack ? err.stack : err) + "\n");
    process.exit(1);
  }
});
