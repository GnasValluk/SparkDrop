#!/usr/bin/env node
/**
 * Rasterize the generated brand SVGs and refresh every platform icon.
 *
 * Requires ImageMagick 7 (`magick`) on PATH.
 * Run: node tools/branding/rasterize.mjs
 */
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const assets = join(root, "assets", "branding");
const app = join(root, "app");

const magick = (...args) => execFileSync("magick", args, { stdio: "inherit" });

const render = (src, dest, size, { transparent = true } = {}) => {
  mkdirSync(dirname(dest), { recursive: true });
  magick(
    "-background",
    transparent ? "none" : "white",
    "-density",
    "384",
    join(assets, src),
    "-resize",
    `${size}x${size}`,
    ...(transparent ? [] : ["-alpha", "off"]),
    "-strip",
    "-depth",
    "8",
    dest,
  );
};

/* Source assets used by docs, README and the app. */
render("logo-mark.svg", join(assets, "logo-mark.png"), 512);
render("app-icon.svg", join(assets, "app-icon-1024.png"), 1024);
magick(
  "-background",
  "none",
  "-density",
  "384",
  join(assets, "logo-wordmark.svg"),
  "-resize",
  "960x360",
  "-strip",
  "-depth",
  "8",
  join(assets, "logo-wordmark.png"),
);

const icon = join(assets, "app-icon-1024.png");

/* macOS appiconset */
for (const size of [16, 32, 64, 128, 256, 512, 1024]) {
  render("app-icon.svg", join(app, "macos", "Runner", "Assets.xcassets", "AppIcon.appiconset", `app_icon_${size}.png`), size);
}

/* iOS appiconset */
const ios = [
  ["20x20@1x", 20],
  ["20x20@2x", 40],
  ["20x20@3x", 60],
  ["29x29@1x", 29],
  ["29x29@2x", 58],
  ["29x29@3x", 87],
  ["40x40@1x", 40],
  ["40x40@2x", 80],
  ["40x40@3x", 120],
  ["60x60@2x", 120],
  ["60x60@3x", 180],
  ["76x76@1x", 76],
  ["76x76@2x", 152],
  ["83.5x83.5@2x", 167],
  ["1024x1024@1x", 1024],
];
for (const [name, size] of ios) {
  render("app-icon.svg", join(app, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset", `Icon-App-${name}.png`), size, { transparent: false });
}

/* Android legacy launcher icons */
const android = [
  ["mdpi", 48],
  ["hdpi", 72],
  ["xhdpi", 96],
  ["xxhdpi", 144],
  ["xxxhdpi", 192],
];
for (const [density, size] of android) {
  render("app-icon.svg", join(app, "android", "app", "src", "main", "res", `mipmap-${density}`, "ic_launcher.png"), size);
}

/* Windows .ico with the sizes Explorer and the taskbar ask for. */
mkdirSync(join(app, "windows", "runner", "resources"), { recursive: true });
magick(icon, "-define", "icon:auto-resize=256,128,64,48,32,16", join(app, "windows", "runner", "resources", "app_icon.ico"));

/* Assets bundled by Flutter. */
const bundled = join(app, "assets", "branding");
mkdirSync(bundled, { recursive: true });
for (const name of ["logo-mark.png", "logo-wordmark.png", "app-icon-1024.png", "logo-mark-dark.svg"]) {
  copyFileSync(join(assets, name), join(bundled, name));
}

console.log("Rasterized brand assets and refreshed platform icons.");
