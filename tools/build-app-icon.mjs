// Builds the app icon, src-tauri/icons/icon.ico, from the Quadrant mark.
//
// Plain Node, no packages: the mark is drawn here with a small anti-aliased
// rasteriser and the PNG and ICO files are written by hand (zlib is built in).
//
//   node tools/build-app-icon.mjs                 writes src-tauri/icons/icon.ico
//   node tools/build-app-icon.mjs --preview DIR   also writes one PNG per size and
//                                                 preview.png (every size on a light
//                                                 and a dark taskbar colour, enlarged and at 1x)
//
// The geometry is the same as the .brand-mark SVG in ui/index.html and
// tools/build-logo.mjs: a 34-unit box, four arcs of radius 13 round (17, 17),
// stroke 4.2 with round caps, and a centre dot of radius 3.4. Colours are the
// dark theme tokens in ui/css/tokens.css. Rebuild the app after changing it.

import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { deflateSync } from "node:zlib";

const SIZES = [16, 24, 32, 48, 64, 256];

const BG = hex("#131210"); // --bg
const EDGE = hex("#4a453d"); // --border-strong, a hairline so the tile edge shows on dark taskbars
const BRASS = hex("#d2a85c"); // --accent
const BONE = hex("#ece7de"); // --fg

// Arc opacities from ui/css/pages.css (1, 0.72, 0.48, 0.28). At small sizes the
// faint arcs disappear into the charcoal, so they are raised and the stroke is
// thickened a little. The order of brightness, and so the mark, stays the same.
// gap: the smallest clear gap between arcs, in pixels. Thick round caps would
// otherwise close the gaps and turn the mark into a plain ring.
// mark: the share of the tile the 34-unit box fills. edge: hairline width in px.
function styleFor(size) {
  if (size <= 16) return { opacity: [1, 0.86, 0.7, 0.55], stroke: 5.0, dot: 3.6, mark: 0.92, gap: 1.6, edge: 0 };
  if (size <= 24) return { opacity: [1, 0.82, 0.64, 0.48], stroke: 4.8, dot: 3.5, mark: 0.88, gap: 1.6, edge: 0 };
  if (size <= 32) return { opacity: [1, 0.78, 0.58, 0.4], stroke: 4.5, dot: 3.5, mark: 0.8, gap: 1.4, edge: 1 };
  if (size <= 64) return { opacity: [1, 0.75, 0.52, 0.34], stroke: 4.3, dot: 3.4, mark: 0.76, gap: 1.3, edge: 1 };
  return { opacity: [1, 0.72, 0.48, 0.28], stroke: 4.2, dot: 3.4, mark: 0.72, gap: 0, edge: 1 };
}

const TAU = Math.PI * 2;
const norm = (a) => ((a % TAU) + TAU) % TAU;

// Arc end points in the 34-unit box, from the SVG paths. Each arc is drawn
// clockwise (increasing angle in screen coordinates) from start to end.
const ARCS = [
  [19.6, 4.3, 29.7, 14.4],
  [29.7, 19.6, 19.6, 29.7],
  [14.4, 29.7, 4.3, 19.6],
  [4.3, 14.4, 14.4, 4.3],
].map(([x0, y0, x1, y1]) => ({
  a0: Math.atan2(y0 - 17, x0 - 17),
  a1: Math.atan2(y1 - 17, x1 - 17),
}));

// The gap between neighbouring arcs, along the circle, in mark units.
const GAP = (2 * Math.PI - ARCS.reduce((s, a) => s + norm(a.a1 - a.a0), 0)) / ARCS.length * 13;

function hex(s) {
  return [1, 3, 5].map((i) => parseInt(s.slice(i, i + 2), 16) / 255);
}


// Distance from (x, y) to an arc of radius 13 round (17, 17), in mark units,
// with each end pulled back by trim radians.
function arcDistance(x, y, arc, trim) {
  const dx = x - 17;
  const dy = y - 17;
  const a0 = arc.a0 + trim;
  const span = norm(arc.a1 - arc.a0) - 2 * trim;
  if (norm(Math.atan2(dy, dx) - a0) <= span) return Math.abs(Math.hypot(dx, dy) - 13);
  const end = (a) => Math.hypot(x - 17 - 13 * Math.cos(a), y - 17 - 13 * Math.sin(a));
  return Math.min(end(a0), end(a0 + span));
}

// Signed distance to a rounded square of side s with corner radius r (negative inside).
function roundedSquare(x, y, s, r) {
  const qx = Math.abs(x - s / 2) - (s / 2 - r);
  const qy = Math.abs(y - s / 2) - (s / 2 - r);
  return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - r;
}

// Source-over in premultiplied form: dst and the return value are [r, g, b, a].
function over(dst, rgb, a) {
  return [rgb[0] * a + dst[0] * (1 - a), rgb[1] * a + dst[1] * (1 - a), rgb[2] * a + dst[2] * (1 - a), a + dst[3] * (1 - a)];
}

// Renders one size to straight (not premultiplied) RGBA bytes, top row first.
function render(size) {
  const st = styleFor(size);
  const radius = size * 0.22;
  const markPx = size * st.mark; // the 34-unit box is scaled to this many pixels
  const unit = 34 / markPx; // mark units per pixel
  const off = (size - markPx) / 2;
  // Pull the arc ends back just far enough to leave st.gap clear pixels.
  const trim = Math.max(0, (st.gap * unit - (GAP - st.stroke)) / 2 / 13);
  const SS = 8; // 8 x 8 samples per pixel
  const out = Buffer.alloc(size * size * 4);
  for (let py = 0; py < size; py++) {
    for (let px = 0; px < size; px++) {
      let acc = [0, 0, 0, 0];
      for (let sy = 0; sy < SS; sy++) {
        for (let sx = 0; sx < SS; sx++) {
          const x = px + (sx + 0.5) / SS;
          const y = py + (sy + 0.5) / SS;
          const d = roundedSquare(x, y, size, radius);
          if (d > 0) continue; // outside the tile: transparent
          let c = [0, 0, 0, 0];
          c = over(c, d > -st.edge ? EDGE : BG, 1);
          const mx = (x - off) * unit;
          const my = (y - off) * unit;
          ARCS.forEach((arc, i) => {
            if (arcDistance(mx, my, arc, trim) <= st.stroke / 2) c = over(c, BRASS, st.opacity[i]);
          });
          if (Math.hypot(mx - 17, my - 17) <= st.dot) c = over(c, BONE, 1);
          acc = acc.map((v, k) => v + c[k]);
        }
      }
      const n = SS * SS;
      const a = acc[3] / n;
      const i = (py * size + px) * 4;
      out[i + 3] = Math.round(a * 255);
      for (let k = 0; k < 3; k++) out[i + k] = a > 0 ? Math.round(Math.min(1, acc[k] / n / a) * 255) : 0;
    }
  }
  return out;
}

// ── PNG ──────────────────────────────────────────────────────────────────────

const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const td = Buffer.concat([Buffer.from(type, "ascii"), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(td));
  return Buffer.concat([len, td, crc]);
}
function png(rgba, w, h) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0);
  ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // RGBA
  const raw = Buffer.alloc((w * 4 + 1) * h);
  for (let y = 0; y < h; y++) rgba.copy(raw, y * (w * 4 + 1) + 1, y * w * 4, (y + 1) * w * 4);
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr),
    chunk("IDAT", deflateSync(raw, { level: 9 })),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

// ── ICO ──────────────────────────────────────────────────────────────────────

// Sizes below 256 are stored as 32-bit DIBs, which every Windows tool reads;
// 256 is stored as PNG, as Windows itself does.
function dib(rgba, size) {
  const header = Buffer.alloc(40);
  header.writeUInt32LE(40, 0);
  header.writeInt32LE(size, 4);
  header.writeInt32LE(size * 2, 8); // colour rows plus mask rows
  header.writeUInt16LE(1, 12);
  header.writeUInt16LE(32, 14);
  const pixels = Buffer.alloc(size * size * 4);
  const maskRow = Math.ceil(size / 32) * 4;
  const mask = Buffer.alloc(maskRow * size);
  for (let y = 0; y < size; y++) {
    const row = size - 1 - y; // bottom-up
    for (let x = 0; x < size; x++) {
      const s = (y * size + x) * 4;
      const d = (row * size + x) * 4;
      pixels[d] = rgba[s + 2];
      pixels[d + 1] = rgba[s + 1];
      pixels[d + 2] = rgba[s];
      pixels[d + 3] = rgba[s + 3];
      if (rgba[s + 3] === 0) mask[row * maskRow + (x >> 3)] |= 0x80 >> (x & 7);
    }
  }
  return Buffer.concat([header, pixels, mask]);
}

function ico(images) {
  const head = Buffer.alloc(6 + 16 * images.length);
  head.writeUInt16LE(0, 0);
  head.writeUInt16LE(1, 2);
  head.writeUInt16LE(images.length, 4);
  let offset = head.length;
  images.forEach(({ size, data }, i) => {
    const e = 6 + 16 * i;
    head[e] = size >= 256 ? 0 : size;
    head[e + 1] = size >= 256 ? 0 : size;
    head.writeUInt16LE(1, e + 4); // planes
    head.writeUInt16LE(32, e + 6); // bits per pixel
    head.writeUInt32LE(data.length, e + 8);
    head.writeUInt32LE(offset, e + 12);
    offset += data.length;
  });
  return Buffer.concat([head, ...images.map((im) => im.data)]);
}

// ── Preview sheet ────────────────────────────────────────────────────────────

// Every size blown up to 256 px (nearest neighbour) and at 1x, on a light
// and a dark taskbar colour, so small sizes can be checked by eye.
function sheet(rendered) {
  const PAD = 16;
  const bands = [hex("#f3f3f3"), hex("#202020")];
  const width = PAD + rendered.length * (256 + PAD);
  const bandH = PAD + 256 + PAD + 256 + PAD;
  const height = bandH * bands.length;
  const img = Buffer.alloc(width * height * 4);
  bands.forEach((bg, b) => {
    for (let y = b * bandH; y < (b + 1) * bandH; y++)
      for (let x = 0; x < width; x++) {
        const i = (y * width + x) * 4;
        img[i] = bg[0] * 255;
        img[i + 1] = bg[1] * 255;
        img[i + 2] = bg[2] * 255;
        img[i + 3] = 255;
      }
    let x0 = PAD;
    for (const { size, rgba } of rendered) {
      blit(img, width, rgba, size, x0, b * bandH + PAD, Math.floor(256 / size));
      blit(img, width, rgba, size, x0, b * bandH + PAD + 256 + PAD, 1);
      x0 += 256 + PAD;
    }
  });
  return png(img, width, height);
}
function blit(dst, dw, src, size, x0, y0, zoom) {
  for (let y = 0; y < size * zoom; y++)
    for (let x = 0; x < size * zoom; x++) {
      const s = (Math.floor(y / zoom) * size + Math.floor(x / zoom)) * 4;
      const d = ((y0 + y) * dw + x0 + x) * 4;
      const a = src[s + 3] / 255;
      for (let k = 0; k < 3; k++) dst[d + k] = Math.round(src[s + k] * a + dst[d + k] * (1 - a));
    }
}

// ── Main ─────────────────────────────────────────────────────────────────────

const rendered = SIZES.map((size) => ({ size, rgba: render(size) }));
const images = rendered.map(({ size, rgba }) => ({ size, data: size >= 256 ? png(rgba, size, size) : dib(rgba, size) }));
writeFileSync("src-tauri/icons/icon.ico", ico(images));
console.log(`saved src-tauri/icons/icon.ico (${SIZES.join(", ")} px)`);

const at = process.argv.indexOf("--preview");
if (at !== -1) {
  const dir = process.argv[at + 1];
  if (!dir) throw new Error("--preview needs a folder");
  mkdirSync(dir, { recursive: true });
  for (const { size, rgba } of rendered) writeFileSync(join(dir, `icon-${size}.png`), png(rgba, size, size));
  writeFileSync(join(dir, "preview.png"), sheet(rendered));
  console.log(`saved previews in ${dir}`);
}
