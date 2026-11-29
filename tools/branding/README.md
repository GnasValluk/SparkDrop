# Brand asset pipeline

Sources are generated from a single script so the mark, wordmark and app icon
stay in sync.

```bash
node tools/branding/generate.mjs
```

Rasterize the SVGs (ImageMagick 7):

```bash
magick -background none assets/branding/logo-mark.svg -resize 512x512 assets/branding/logo-mark.png
magick -background none assets/branding/app-icon.svg -resize 1024x1024 assets/branding/app-icon-1024.png
magick -background none assets/branding/logo-wordmark.svg -resize 1280x360 assets/branding/logo-wordmark.png
```

## Colors

| Token | Hex |
|---|---|
| Indigo | `#2B2D6E` |
| Teal | `#35E0C5` |
| Canvas dark | `#0B0C1C` |

Do not recolor the mesh. For monochrome use, replace both gradients with a
single solid and keep the node shapes.

## Usage

See [`docs/brand.md`](../../docs/brand.md) for clear space, minimum sizes and
do/don't rules.
