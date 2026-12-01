#!/usr/bin/env node
/**
 * Meshgate brand asset generator.
 *
 * Produces the SVG sources used by the app, docs and store listings.
 * Run: node tools/branding/generate.mjs
 *
 * Visual language: a soft, rounded hexagon tile filled with the brand
 * spectrum (violet -> azure -> aqua -> mint) and a glassy mint mesh
 * floating on top with a soft ambient shadow.
 */
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const out = join(root, "assets", "branding");
mkdirSync(out, { recursive: true });

/** Brand spectrum, sampled from the reference mark. */
const C = {
  violet: "#4A30CC",
  indigo: "#3B44D2",
  azure: "#1E88D8",
  aqua: "#23C7C7",
  teal: "#35E0C5",
  mint: "#8CF6E5",
  ink: "#2B2D6E",
  inkSoft: "#5B5F95",
  shadow: "#241A6B",
};

const f = (n) => Number(n.toFixed(2));

/** Rounded flat-top hexagon path. */
function hexPath(cx, cy, radius, corner) {
  const t = corner / Math.sqrt(3);
  const pts = Array.from({ length: 6 }, (_, i) => {
    const a = (Math.PI / 180) * (60 * i);
    return [cx + radius * Math.cos(a), cy + radius * Math.sin(a)];
  });
  let d = "";
  for (let i = 0; i < 6; i++) {
    const prev = pts[(i + 5) % 6];
    const v = pts[i];
    const next = pts[(i + 1) % 6];
    const uin = [(v[0] - prev[0]) / radius, (v[1] - prev[1]) / radius];
    const uout = [(next[0] - v[0]) / radius, (next[1] - v[1]) / radius];
    const pin = [v[0] - uin[0] * t, v[1] - uin[1] * t];
    const pout = [v[0] + uout[0] * t, v[1] + uout[1] * t];
    d += `${i === 0 ? "M" : "L"}${f(pin[0])} ${f(pin[1])}Q${f(v[0])} ${f(v[1])} ${f(pout[0])} ${f(pout[1])}`;
  }
  return `${d}Z`;
}

const HEX = hexPath(256, 256, 212, 82);

/* Mesh geometry, tuned to the reference proportions. */
const ARM = 102; // centre -> node
const LINE = 17; // connector thickness
const NODE = 18; // outer node radius
const CORE = 27; // centre disc radius

const diamond = `M256 ${256 - ARM} L${256 + ARM} 256 L256 ${256 + ARM} L${256 - ARM} 256 Z`;
const spokes = `M256 256 L256 ${256 - ARM} M256 256 L${256 + ARM} 256 M256 256 L256 ${256 + ARM} M256 256 L${256 - ARM} 256`;
const nodes = [
  [256, 256 - ARM],
  [256 + ARM, 256],
  [256, 256 + ARM],
  [256 - ARM, 256],
];

/** Classic blur+offset shadow — works in librsvg as well as browsers. */
const shadowFilter = (id, { blur, dy, color, opacity }) => `
    <filter id="${id}" x="-45%" y="-45%" width="190%" height="200%">
      <feGaussianBlur in="SourceAlpha" stdDeviation="${blur}" result="b" />
      <feOffset in="b" dy="${dy}" result="o" />
      <feComponentTransfer in="o" result="s">
        <feFuncA type="linear" slope="${opacity}" />
      </feComponentTransfer>
      <feFlood flood-color="${color}" />
      <feComposite in2="s" operator="in" result="shadow" />
      <feMerge><feMergeNode in="shadow" /><feMergeNode in="SourceGraphic" /></feMerge>
    </filter>`;

/**
 * The mark, as a fragment so it can be embedded in the wordmark / app icon.
 * `p` prefixes every id to keep documents with several marks valid.
 */
function markBody(p, { dark = false } = {}) {
  const id = (n) => `${p}-${n}`;
  const tileTop = dark ? "#5537DA" : C.violet;
  const tileDeep = dark ? "#232E86" : "#2A2380";

  return `
  <defs>
    <linearGradient id="${id("tile")}" x1="82" y1="58" x2="430" y2="462" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${tileTop}" />
      <stop offset="0.24" stop-color="${C.indigo}" />
      <stop offset="0.48" stop-color="#2A66D8" />
      <stop offset="0.7" stop-color="${C.azure}" />
      <stop offset="0.87" stop-color="${C.aqua}" />
      <stop offset="1" stop-color="${C.teal}" />
    </linearGradient>
    <radialGradient id="${id("violetGlow")}" cx="0.18" cy="0.06" r="0.78">
      <stop offset="0" stop-color="#8163FF" stop-opacity="${dark ? 0.55 : 0.38}" />
      <stop offset="0.55" stop-color="#7A5BFF" stop-opacity="0.1" />
      <stop offset="1" stop-color="#7A5BFF" stop-opacity="0" />
    </radialGradient>
    <radialGradient id="${id("mintGlow")}" cx="0.84" cy="0.9" r="0.72">
      <stop offset="0" stop-color="#68F6D8" stop-opacity="${dark ? 0.7 : 0.58}" />
      <stop offset="0.6" stop-color="#4FEDD0" stop-opacity="0.12" />
      <stop offset="1" stop-color="#4FEDD0" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="${id("sheen")}" x1="256" y1="48" x2="256" y2="300" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.2" />
      <stop offset="0.55" stop-color="#FFFFFF" stop-opacity="0.04" />
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0" />
    </linearGradient>
    <linearGradient id="${id("shade")}" x1="256" y1="340" x2="256" y2="470" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${tileDeep}" stop-opacity="0" />
      <stop offset="1" stop-color="${tileDeep}" stop-opacity="0.22" />
    </linearGradient>
    <linearGradient id="${id("rim")}" x1="120" y1="70" x2="400" y2="450" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.52" />
      <stop offset="0.42" stop-color="#FFFFFF" stop-opacity="0.14" />
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0.06" />
    </linearGradient>
    <radialGradient id="${id("glyphHalo")}" cx="0.5" cy="0.5" r="0.46">
      <stop offset="0" stop-color="#9BFFED" stop-opacity="0.16" />
      <stop offset="1" stop-color="#9BFFED" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="${id("line")}" x1="256" y1="${256 - ARM}" x2="256" y2="${256 + ARM}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#D8FFF8" />
      <stop offset="0.45" stop-color="#A6FAEC" />
      <stop offset="1" stop-color="#6FEDDA" />
    </linearGradient>
    <linearGradient id="${id("lineLight")}" x1="180" y1="150" x2="330" y2="360" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.55" />
      <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0.12" />
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0" />
    </linearGradient>
    <radialGradient id="${id("node")}" cx="0.36" cy="0.3" r="0.78">
      <stop offset="0" stop-color="#F4FFFD" />
      <stop offset="0.38" stop-color="#C6FCF2" />
      <stop offset="0.78" stop-color="${C.mint}" />
      <stop offset="1" stop-color="#5CE5D0" />
    </radialGradient>
    <radialGradient id="${id("core")}" cx="0.4" cy="0.3" r="0.82">
      <stop offset="0" stop-color="#FFFFFF" />
      <stop offset="0.4" stop-color="#F4FFFC" />
      <stop offset="0.78" stop-color="#E2FCF6" />
      <stop offset="1" stop-color="#CFF8EF" />
    </radialGradient>
    <clipPath id="${id("clip")}"><path d="${HEX}" /></clipPath>
    ${shadowFilter(id("tileShadow"), { blur: dark ? 14 : 16, dy: 12, color: C.shadow, opacity: dark ? 0.5 : 0.32 })}
    ${shadowFilter(id("glyphShadow"), { blur: 7, dy: 8, color: "#0C1A55", opacity: 0.42 })}
    ${shadowFilter(id("coreShadow"), { blur: 5, dy: 4, color: "#0C1A55", opacity: 0.32 })}
    ${
      dark
        ? `<filter id="${id("halo")}" x="-40%" y="-40%" width="180%" height="180%">
      <feGaussianBlur in="SourceAlpha" stdDeviation="22" result="b" />
      <feComponentTransfer in="b" result="s"><feFuncA type="linear" slope="0.5" /></feComponentTransfer>
      <feFlood flood-color="${C.teal}" />
      <feComposite in2="s" operator="in" />
    </filter>`
        : ""
    }
  </defs>
  ${dark ? `<path d="${HEX}" fill="${C.teal}" filter="url(#${id("halo")})" />` : ""}
  <g filter="url(#${id("tileShadow")})">
    <path d="${HEX}" fill="url(#${id("tile")})" />
    <g clip-path="url(#${id("clip")})">
      <path d="${HEX}" fill="url(#${id("violetGlow")})" />
      <path d="${HEX}" fill="url(#${id("mintGlow")})" />
      <path d="${HEX}" fill="url(#${id("sheen")})" />
      <path d="${HEX}" fill="url(#${id("shade")})" />
      <path d="${HEX}" fill="url(#${id("glyphHalo")})" />
    </g>
  </g>
  <path d="${HEX}" fill="none" stroke="url(#${id("rim")})" stroke-width="2.6" />
  <g filter="url(#${id("glyphShadow")})">
    <g stroke="url(#${id("line")})" stroke-width="${LINE}" stroke-linecap="round" stroke-linejoin="round" fill="none">
      <path d="${diamond}" />
      <path d="${spokes}" />
    </g>
    <g stroke="url(#${id("lineLight")})" stroke-width="5" stroke-linecap="round" stroke-linejoin="round" fill="none" transform="translate(-1.4 -2.2)">
      <path d="${diamond}" />
      <path d="${spokes}" />
    </g>
    <g fill="url(#${id("node")})">
      ${nodes.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="${NODE}" />`).join("\n      ")}
    </g>
    <g fill="#FFFFFF" opacity="0.34">
      ${nodes.map(([x, y]) => `<circle cx="${x - 4}" cy="${y - 5}" r="3.4" />`).join("\n      ")}
    </g>
  </g>
  <g filter="url(#${id("coreShadow")})">
    <circle cx="256" cy="256" r="${CORE}" fill="url(#${id("core")})" />
  </g>
  <ellipse cx="245" cy="241" rx="9" ry="6" transform="rotate(-28 245 241)" fill="#FFFFFF" opacity="0.75" />`;
}

const wrap = (body, attrs) =>
  `<svg xmlns="http://www.w3.org/2000/svg" ${attrs} role="img" aria-label="Meshgate">${body}\n</svg>\n`;

function mark({ dark = false } = {}) {
  return wrap(markBody(dark ? "mkd" : "mk", { dark }), `width="512" height="512" viewBox="0 0 512 512"`);
}

const write = (name, svg) => writeFileSync(join(out, name), svg.replace(/[ \t]+$/gm, ""));

write("logo-mark.svg", mark());
write("logo-mark-dark.svg", mark({ dark: true }));

const wordmark = ({ dark = false } = {}) => {
  const ink = dark ? "#F4F6FF" : C.ink;
  const sub = dark ? "#A9B6E8" : C.inkSoft;
  return wrap(
    `  <g transform="translate(40 56) scale(0.46)">${markBody(dark ? "wmd" : "wm", { dark })}</g>
  <text x="330" y="202" font-family="Segoe UI Variable Display, Segoe UI, Inter, Helvetica Neue, Arial, sans-serif" font-size="142" font-weight="600" letter-spacing="-5" fill="${ink}">Meshgate</text>
  <text x="336" y="266" font-family="Segoe UI Variable Text, Segoe UI, Inter, Helvetica Neue, Arial, sans-serif" font-size="34" font-weight="500" letter-spacing="2.4" fill="${sub}">FAST · PRIVATE · LOCAL</text>`,
    `width="960" height="360" viewBox="0 0 960 360"`,
  );
};

write("logo-wordmark.svg", wordmark());
write("logo-wordmark-dark.svg", wordmark({ dark: true }));

const appIcon = () =>
  wrap(
    `  <defs>
    <linearGradient id="ai-bg" x1="90" y1="20" x2="940" y2="1010" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" />
      <stop offset="0.55" stop-color="#F7FBFF" />
      <stop offset="1" stop-color="#EAFBF7" />
    </linearGradient>
    <radialGradient id="ai-lavender" cx="0.16" cy="0.1" r="0.72">
      <stop offset="0" stop-color="#DCD6FF" stop-opacity="0.55" />
      <stop offset="1" stop-color="#DCD6FF" stop-opacity="0" />
    </radialGradient>
    <radialGradient id="ai-mint" cx="0.86" cy="0.9" r="0.7">
      <stop offset="0" stop-color="#B9FBEC" stop-opacity="0.7" />
      <stop offset="1" stop-color="#B9FBEC" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="ai-edge" x1="0" y1="0" x2="1024" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.9" />
      <stop offset="0.6" stop-color="#FFFFFF" stop-opacity="0.15" />
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0.5" />
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" rx="224" fill="url(#ai-bg)" />
  <rect width="1024" height="1024" rx="224" fill="url(#ai-lavender)" />
  <rect width="1024" height="1024" rx="224" fill="url(#ai-mint)" />
  <g transform="translate(46 46) scale(1.82)">${markBody("ai")}</g>
  <rect x="1.5" y="1.5" width="1021" height="1021" rx="222.5" fill="none" stroke="url(#ai-edge)" stroke-width="3" />`,
    `width="1024" height="1024" viewBox="0 0 1024 1024"`,
  );

write("app-icon.svg", appIcon());

console.log(`Wrote brand assets to ${out}`);
