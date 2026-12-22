// Rebuild the approved "porcelain waveform" vector artwork at each native size.
// npm ci --prefix tool/pages-tests && node tool/generate_icons.cjs
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('./pages-tests/node_modules/playwright');

const palettes = {
  wave: ['#278bff', '#6854f7', '#ca4cdf', '#ff627e'],
  indigo: ['#436cff', '#4330dc', '#20228e'],
  mint: ['#00b9ab', '#007980', '#064659'],
  violet: ['#a55dff', '#622ce0', '#392176'],
  cherry: ['#fc506b', '#c41358', '#800849'],
  glacier: ['#1ba9ff', '#1156e6', '#19299a'],
};

function artwork(colors, playing, size) {
  // Keep the bars (and the gaps between them) distinct at tray resolution.
  const bars = playing ? [[37, 21, 66], [70, 21, 66]]
    : size <= 20 ? [[18, 12, 36], [38, 12, 76], [58, 12, 56], [78, 12, 40], [98, 12, 24]]
    : [[22, 11.5, 34], [40, 13, 72], [59, 13, 54], [78, 13, 36], [97, 10, 18]];
  const wave = bars.map(([x, w, h]) => {
    const r = w / 2;
    return `M${x} ${64 - h / 2 + r}a${r} ${r} 0 0 1 ${w} 0v${h - w}a${r} ${r} 0 0 1 -${w} 0Z`;
  });
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 128 128">
    <defs>
      <linearGradient id="wave" x2="1" y2="0.25">
        ${colors.map((c, i) => `<stop offset="${i / (colors.length - 1)}" stop-color="${c}"/>`).join('')}
      </linearGradient>
      <linearGradient id="tile" x1="0.2" y1="0.2" x2="0.5" y2="1">
        <stop stop-color="#fff"/><stop offset="0.5" stop-color="#fafbff"/><stop offset="1" stop-color="#e1e6fa"/>
      </linearGradient>
    </defs>
    <rect x="4" y="4" width="120" height="120" rx="31" fill="url(#tile)" stroke="#c6cce3" stroke-width="1.3"/>
    <path d="${wave.join(' ')}" fill="url(#wave)"/>
  </svg>`;
}

function ico(frames) {
  const header = Buffer.alloc(6 + frames.length * 16);
  header.writeUInt16LE(1, 2);
  header.writeUInt16LE(frames.length, 4);
  let offset = header.length;
  frames.forEach((png, i) => {
    const p = 6 + i * 16;
    header[p] = header[p + 1] = png.readUInt32BE(16) % 256;
    header.writeUInt16LE(1, p + 4);
    header.writeUInt16LE(32, p + 6);
    header.writeUInt32LE(png.length, p + 8);
    header.writeUInt32LE(offset, p + 12);
    offset += png.length;
  });
  return Buffer.concat([header, ...frames]);
}

async function generate() {
  const root = path.join(__dirname, '..');
  const write = (file, data) => fs.writeFileSync(path.join(root, file), data);
  const browser = await chromium.launch({channel: process.env.PAPERPLAY_BROWSER_CHANNEL || 'chrome'});
  try {
    const page = await browser.newPage();
    for (const [name, colors] of Object.entries(palettes)) {
      for (const playing of [false, true]) {
        const suffix = (name === 'wave' ? '' : '_' + name) + (playing ? '_playing' : '');
        const frames = [];
        for (const size of [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]) {
          const url = await page.evaluate(async svg => {
            const image = new Image();
            image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
            await image.decode();
            const canvas = document.createElement('canvas');
            canvas.width = canvas.height = image.naturalWidth;
            canvas.getContext('2d').drawImage(image, 0, 0);
            return canvas.toDataURL();
          }, artwork(colors, playing, size));
          frames.push(Buffer.from(url.split(',')[1], 'base64'));
        }
        const png = frames.at(-1);
        const windows = ico(frames);
        write('assets/logo' + suffix + '.png', png);
        write('assets/tray' + suffix + '.ico', windows);
        write('docs/icon' + suffix.replaceAll('_', '-') + '.png', png);
        if (!suffix) write('windows/runner/resources/app_icon.ico', windows);
      }
    }
  } finally {
    await browser.close();
  }
}
generate().catch(error => { console.error(error); process.exitCode = 1; });
