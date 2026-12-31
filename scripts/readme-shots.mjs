// node scripts/readme-shots.mjs <folder with pt-BR/ and en/>
// Dresses the panels that the CI draws (artifacts/readme) for the README: on the wallpaper of the film, hanging from the
// notch. Writes docs/assets/screenshots. Needs Playwright and ffmpeg. With --scenes it only says which scenes it wants.
import {createRequire} from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
import {execFileSync} from 'node:child_process';

// picture: [scene, wallpaper]
const SHOTS = {
  home: ['home-next-event', 0], assistant: ['assistant-conversation', 0], approval: ['assistant-approval', 0],
  meeting: ['meetings-live', 1], summary: ['meetings-past', 1], notes: ['notes-list', 2], captures: ['capture-editor', 2],
  connections: ['connections-list', 0], settings: ['settings-ai', 1], welcome: ['onboarding-1-welcome', 0],
};
if (process.argv[2] === '--scenes') { console.log(Object.values(SHOTS).map(s => s[0]).join()); process.exit() }

const {chromium} = createRequire(import.meta.url)('playwright');
const root = path.resolve(import.meta.dirname, '..'), src = path.resolve(process.argv[2]);
const font = `file://${root}/Packages/NocthlyKit/Sources/NocthlyDesign/Resources/Fonts/Geist-Medium.ttf`;
const MARGIN = 24, k = .6, a = 16, r = 28; // the margin and the outline of the snapshots, so that nothing of their background is left
const browser = await chromium.launch();

async function dress(lang, app, name, scene, alt) {
  const file = path.join(src, lang, scene + '.png'), dir = path.join(root, 'docs/assets/screenshots', lang);
  if (!fs.existsSync(file)) return console.log('missing', lang, scene);
  fs.mkdirSync(dir, {recursive: true});
  const png = fs.readFileSync(file), scale = png.readUInt32BE(16) > 1100 ? 2 : 1, W = png.readUInt32BE(16) / scale, H = png.readUInt32BE(20) / scale - MARGIN;
  const panel = W - 2 * MARGIN, L = MARGIN, R = MARGIN + panel, VW = panel + 180, VH = H + 92, q = 1 - k;
  const d = `M${L - a} 0C${L - a * q} 0 ${L} ${a * q} ${L} ${a}V${H - r}C${L} ${H - r * q} ${L + r * q} ${H} ${L + r} ${H}H${R - r}C${R - r * q} ${H} ${R} ${H - r * q} ${R} ${H - r}V${a}C${R} ${a * q} ${R + a * q} 0 ${R + a} 0Z`;
  const page = await browser.newPage({viewport: {width: VW, height: VH}, deviceScaleFactor: 2});
  await page.goto('file://' + path.join(root, 'README.md'));
  await page.setContent(`<style>@font-face{font-family:G;src:url(${font})}*{margin:0}body{background:#000;font:500 12.5px G;color:#fff;overflow:hidden}
canvas{position:absolute;inset:10px 0 0;width:${VW}px;height:${VH - 10}px;border-radius:10px 10px 0 0}.m{position:absolute;top:17px;left:20px;opacity:.92}
.p{position:absolute;top:10px;left:${(VW - W) / 2}px;filter:drop-shadow(0 18px 30px #0009)}
.p div{width:${W}px;height:${H}px;background:#000 url(data:image/png;base64,${png.toString('base64')}) 0 0/${W}px auto;clip-path:path('${d}')}</style>
<canvas width=${VW * 2} height=${VH * 2} data-alt=${alt}></canvas><div class=m>${app}</div><div class=p><div></div></div>`);
  await page.addScriptTag({path: path.join(root, 'docs/video/wallpaper.js')});
  await page.evaluate(async () => { wall(document.querySelector('canvas')); await document.fonts.ready });
  const shot = path.join(dir, name + '.png');
  await page.screenshot({path: shot});
  execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', shot, '-c:v', 'libwebp', '-quality', '86', path.join(dir, name + '.webp')]);
  fs.unlinkSync(shot);
  await page.close();
}

for (const [lang, app] of [['pt-BR', 'Notas'], ['en', 'Notes']]) {
  await Promise.all(Object.entries(SHOTS).map(([name, [scene, alt]]) => dress(lang, app, name, scene, alt)));
}
await browser.close();
