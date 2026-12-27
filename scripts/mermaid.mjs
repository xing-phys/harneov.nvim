// Local, browser-free rendering. Read Mermaid source on stdin and emit PNG bytes.
import { readFileSync } from "node:fs";
import { renderMermaidSVG } from "beautiful-mermaid";
import { Resvg } from "@resvg/resvg-js";

const source = readFileSync(0, "utf8").trim();
if (source.length > 20000) throw new Error("Diagram too large");
const colors = {
  bg: "#152337", fg: "#e7f2fa", _text: "#e7f2fa", "_text-sec": "#b9d5e7",
  "_text-muted": "#a0c0df", "_node-fill": "#203b55", "_node-stroke": "#74cfc2",
  "_group-fill": "#192d44", "_group-hdr": "#284966", "_inner-stroke": "#49738b",
  "_key-badge": "#337078", _line: "#79a7c8", _arrow: "#86e4ca",
};
let svg = renderMermaidSVG(source.replace(/^((?:graph|flowchart)\s+\w+)\s*;\s*/, "$1\n"),
  { font: "DejaVu Sans", padding: 22, transparent: true });
// resvg has no CSS variable resolver. Use a fixed palette and local fonts.
svg = svg.replace(/<style>[\s\S]*?<\/style>/gi, "")
  .replace(/var\(--([\w-]+)\)/g, (_, name) => colors[name] ?? colors.fg);
if (/<(?:image|script|foreignObject|use)\b|href\s*=|url\((?!#)|<!DOCTYPE/i.test(svg))
  throw new Error("External resources are not supported");
const { width, height } = new Resvg(svg).innerBBox();
if (!Number.isFinite(width + height) || width > 8000 || height > 8000)
  throw new Error("Diagram exceeds size limit");
const image = new Resvg(svg, {
  background:colors.bg, font:{defaultFontFamily:"DejaVu Sans"},
  fitTo:{mode:"zoom",value:Math.min(2,1800/(width+50),1400/(height+50))},
});
process.stdout.write(image.render().asPng());
