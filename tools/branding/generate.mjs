#!/usr/bin/env node
/**
 * Meshgate brand asset generator.
 *
 * Produces the SVG sources used by the app, docs and store listings.
 * Run: node tools/branding/generate.mjs
 */
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const out = join(root, "assets", "branding");
mkdirSync(out, { recursive: true });

const INDIGO = "#2B2D6E";
const TEAL = "#35E0C5";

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

const HEX = hexPath(256, 256, 196, 48);

const mesh = (color, centerFill) => `
    <g stroke="${color}" stroke-width="15" stroke-linecap="round" stroke-linejoin="round" fill="none">
      <path d="M256 148 L364 256 L256 364 L148 256 Z" />
      <path d="M256 256 L256 148 M256 256 L364 256 M256 256 L256 364 M256 256 L148 256" />
    </g>
    <g fill="${color}">
      <circle cx="256" cy="148" r="19" />
      <circle cx="364" cy="256" r="19" />
      <circle cx="256" cy="364" r="19" />
      <circle cx="148" cy="256" r="19" />
    </g>
    <circle cx="256" cy="256" r="25" fill="${centerFill}" stroke="${color}" stroke-width="13" />`;

function mark({ dark = false } = {}) {
  const top = dark ? "#5056C4" : "#4247A8";
  const mid = dark ? "#2E3180" : INDIGO;
  const bottom = dark ? "#1B1D49" : "#1E204E";
  return `<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512" role="img" aria-label="Meshgate">
  <defs>
    <linearGradient id="hex" x1="96" y1="72" x2="424" y2="456" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${top}" />
      <stop offset="0.55" stop-color="${mid}" />
      <stop offset="1" stop-color="${bottom}" />
    </linearGradient>
    <linearGradient id="sheen" x1="256" y1="60" x2="256" y2="300" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.16" />
      <stop offset="1" stop-color="#FFFFFF" stop-opacity="0" />
    </linearGradient>
    <linearGradient id="mesh" x1="148" y1="148" x2="364" y2="364" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#7CF6E2" />
      <stop offset="0.5" stop-color="${TEAL}" />
      <stop offset="1" stop-color="#25C7AF" />
    </linearGradient>
    <radialGradient id="glow" cx="256" cy="256" r="150" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${TEAL}" stop-opacity="0.35" />
      <stop offset="1" stop-color="${TEAL}" stop-opacity="0" />
    </radialGradient>
    <clipPath id="clip"><path d="${HEX}" /></clipPath>
  </defs>
  <path d="${HEX}" fill="url(#glow)" opacity="0.9" />
  <path d="${HEX}" fill="url(#hex)" />
  <g clip-path="url(#clip)">
    <path d="${HEX}" fill="url(#sheen)" />
  </g>
  ${mesh("url(#mesh)", "#EAFFFB")}
  <path d="${HEX}" fill="none" stroke="${TEAL}" stroke-opacity="${dark ? 0.45 : 0.28}" stroke-width="3" />
</svg>
`;
}

const write = (name, svg) =>
  writeFileSync(join(out, name), svg.replace(/[ \t]+$/gm, ""));

write("logo-mark.svg", mark());

write("logo-mark-dark.svg", mark({ dark: true }));

const wordmark = ({ dark = false } = {}) => {
  const ink = dark ? "#F4F6FF" : INDIGO;
  const sub = dark ? "#A9AEDB" : "#5B5F95";
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1280" height="360" viewBox="0 0 1280 360" role="img" aria-label="Meshgate">
  <g transform="translate(36 36) scale(0.5625)">${mark({ dark }).replace(/<\/?svg[^>]*>/g, "")}</g>
  <text x="366" y="196" font-family="Segoe UI Variable Display, Segoe UI, Inter, Helvetica Neue, Arial, sans-serif" font-size="148" font-weight="600" letter-spacing="-5" fill="${ink}">Meshgate</text>
  <text x="372" y="262" font-family="Segoe UI Variable Text, Segoe UI, Inter, Helvetica Neue, Arial, sans-serif" font-size="36" font-weight="500" letter-spacing="1.5" fill="${sub}">FAST · PRIVATE · LOCAL</text>
</svg>
`;
};

write("logo-wordmark.svg", wordmark());
write("logo-wordmark-dark.svg", wordmark({ dark: true }));

const appIcon = () => `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024" role="img" aria-label="Meshgate app icon">
  <defs>
    <linearGradient id="bg" x1="120" y1="40" x2="920" y2="1000" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#16173A" />
      <stop offset="0.55" stop-color="${INDIGO}" />
      <stop offset="1" stop-color="#1A1C44" />
    </linearGradient>
    <radialGradient id="halo" cx="512" cy="440" r="420" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${TEAL}" stop-opacity="0.30" />
      <stop offset="0.65" stop-color="${TEAL}" stop-opacity="0.06" />
      <stop offset="1" stop-color="${TEAL}" stop-opacity="0" />
    </radialGradient>
    <linearGradient id="edge" x1="0" y1="0" x2="1024" y2="1024" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity="0.16" />
      <stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0" />
    </linearGradient>
  </defs>
  <rect width="1024" height="1024" rx="224" fill="url(#bg)" />
  <rect width="1024" height="1024" rx="224" fill="url(#halo)" />
  <g transform="translate(209.9 209.9) scale(1.18)">${mark().replace(/<\/?svg[^>]*>/g, "")}</g>
  <rect x="2" y="2" width="1020" height="1020" rx="222" fill="none" stroke="url(#edge)" stroke-width="4" />
</svg>
`;

write("app-icon.svg", appIcon());

console.log(`Wrote brand assets to ${out}`);
