# Brand asset pipeline

Sources are generated from a single script so the mark, wordmark and app icon
stay in sync.

```bash
node tools/branding/generate.mjs
```

## Rasterize

ImageMagick 7 renders the SVGs (librsvg backend) and refreshes every platform
icon. The dark wordmark and mark are meant to sit on `#0B0C1C`; keep their PNGs
transparent.

```bash
node tools/branding/rasterize.mjs
```

The script writes:

- `logo-mark.png` (512), `logo-wordmark.png` (960×360), `app-icon-1024.png`
- iOS `Icon-App-*.png`, macOS `app_icon_*.png`, Android `ic_launcher.png`
- Windows `app_icon.ico` (256/128/64/48/32/16)
- copies the bundled assets into `app/assets/branding/`

To do it by hand, render `logo-mark.svg`, `logo-wordmark.svg` and
`app-icon.svg` with `magick -background none -density 384 ... -resize ...`.
Flatten the app icon onto white for the iOS 1024 asset: iOS rejects alpha.
macOS and the `.ico` keep transparent corners.

iOS (`Icon-App-*.png`) and macOS (`app_icon_*.png`) follow the sizes in their
`Contents.json`; Android uses 48/72/96/144/192 px for the five densities.

## Colors

| Token | Hex |
|---|---|
| Violet | `#4A30CC` |
| Indigo | `#2B2D6E` |
| Azure | `#1E88D8` |
| Aqua | `#23C7C7` |
| Teal | `#35E0C5` |
| Mint | `#8CF6E5` |
| Canvas dark | `#0B0C1C` |

Do not recolor the mesh or reorder the tile spectrum. For monochrome use,
replace both gradients with a single solid and keep the node shapes.

## Usage

See [`docs/brand.md`](../../docs/brand.md) for clear space, minimum sizes and
do/don't rules.
