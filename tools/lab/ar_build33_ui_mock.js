// No.049 UI mock (Build 33): the LIVE MAGIC!! loading meter and the built-in "3Dモデルを準備中…"
// pill, rendered in all 12 languages at standard and AX1 (特大文字) sizes so the text fit can be
// measured without Xcode. It is an illustration, not a device screenshot.
//
// Run:
//   LD_LIBRARY_PATH=/workspace/.browser-libs/usr/lib/x86_64-linux-gnu:/workspace/.browser-libs2/usr/lib/x86_64-linux-gnu:$LD_LIBRARY_PATH \
//   CHROMIUM_PATH=/workspace/.cache/ms-playwright/chromium-1255/chrome-linux64/chrome \
//   /workspace/.toolchain/node/bin/node tools/lab/ar_build33_ui_mock.js --out /workspace/downloads/ar-magic-build33-preview
const fs = require('fs');
const path = require('path');
const http = require('http');
const { chromium } = require('/workspace/tmp-preview/node_modules/playwright-core');

const REPO = path.resolve(__dirname, '../..');
const FONTS = '/workspace/.fonts';
const args = process.argv.slice(2);
function arg(name, fallback) {
  const i = args.indexOf('--' + name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
}
const OUT = arg('out', '/workspace/downloads/ar-magic-build33-preview');
const TMP = arg('tmp', '/workspace/scratch/ar-magic-build33-mock');
fs.mkdirSync(OUT, { recursive: true });
fs.mkdirSync(TMP, { recursive: true });

const catalog = JSON.parse(fs.readFileSync(path.join(REPO, 'localization/catalog.json'), 'utf8'));
const CODES = catalog.codes;
function tr(key, lang) {
  const row = catalog.strings[key];
  if (!row) throw new Error('missing catalog key: ' + key);
  const i = CODES.indexOf(lang);
  return i >= 0 ? row[i] : row[0];
}
function esc(s) { return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); }

const CSS = `
@font-face { font-family: 'NotoJP'; src: url('/fonts/NotoSansJP-Regular.otf'); font-weight: 400; }
@font-face { font-family: 'NotoJP'; src: url('/fonts/NotoSansJP-Bold.otf'); font-weight: 600 800; }
* { box-sizing: border-box; }
html, body { margin: 0; padding: 0; background: #10131a; }
body { font-family: 'NotoJP', sans-serif; -webkit-font-smoothing: antialiased; }
[data-size="L"]    { --headline: 17px; --subheadline: 15px; --caption: 12px; --caption2: 11px; }
[data-size="AX1"]  { --headline: 28px; --subheadline: 21px; --caption: 18px; --caption2: 17px; }
.phone { position: relative; width: 393px; height: 852px; overflow: hidden; color: #fff; background: #1c232b; }
.scene { position: absolute; inset: 0; background:
  radial-gradient(420px 360px at 82% 42%, rgba(150,140,120,.75), rgba(80,82,85,.35) 60%, transparent 75%),
  linear-gradient(160deg, #2a2f33 0%, #4a4640 38%, #77716a 62%, #4b4742 100%);
  filter: blur(2px); transform: scale(1.03); }
.stack { position: absolute; inset: 0; display: flex; flex-direction: column; padding: 48px 12px 12px; gap: 8px; z-index: 10; }
.top-row { display: flex; align-items: center; gap: 8px; flex: none; }
.top-title { font-size: var(--headline); font-weight: 700; white-space: nowrap; }
.spacer { flex: 1 1 auto; min-height: 8px; }
/* No.049: centred loading card (MagicScreen ZStack child, maxWidth 300, padding 16) */
.loading-card { position: absolute; left: 50%; top: 46%; transform: translate(-50%, -50%); width: 300px; max-width: 300px;
  display: flex; flex-direction: column; gap: 10px; padding: 16px; border-radius: 18px;
  background: rgba(0,0,0,.82); border: 1px solid rgba(255,255,255,.24); z-index: 20; }
.loading-head { display: flex; align-items: center; gap: 8px; }
.spinner { width: 16px; height: 16px; border-radius: 50%; border: 2px solid rgba(255,255,255,.3); border-top-color: #fff; flex: none; }
.loading-title { font-size: var(--headline); font-weight: 800; white-space: nowrap; overflow: hidden; min-width: 0; flex: 0 1 auto; }
.loading-pct { margin-left: auto; font-size: var(--subheadline); font-variant-numeric: tabular-nums; white-space: nowrap; flex: none; }
.bar { width: 100%; height: 4px; border-radius: 2px; background: rgba(255,255,255,.22); }
.bar > div { height: 100%; border-radius: 2px; background: #ff9500; }
.loading-step { font-size: var(--caption); font-weight: 600; line-height: 1.25; white-space: normal; overflow-wrap: anywhere; }
.loading-safe { font-size: var(--caption2); opacity: .80; text-align: center; line-height: 1.25; white-space: normal; overflow-wrap: anywhere; }
/* No.049: built-in 3Dモデルを準備中… pill (below the top bar, centred) */
.loading-pill { align-self: center; display: flex; align-items: center; gap: 6px; padding: 6px 12px; border-radius: 999px;
  background: rgba(0,0,0,.72); font-size: var(--caption); font-weight: 600; line-height: 1.2; max-width: calc(100% - 24px); }
.loading-pill span { white-space: normal; overflow-wrap: anywhere; min-width: 0; }
.panel-ghost { flex: none; height: 300px; border-radius: 18px; background: rgba(32,36,44,.55); border: 1px solid rgba(255,255,255,.14); }
`;

function loadingCard(lang) {
  return `<div class="loading-card">
    <div class="loading-head">
      <div class="spinner"></div>
      <div class="loading-title" data-fit>${esc(tr('読み込み中…', lang))}</div>
      <div class="loading-pct">72%</div>
    </div>
    <div class="bar"><div style="width:72%"></div></div>
    <div class="loading-step">${esc(tr('3Dモデルを解析中…', lang))}</div>
    <div class="loading-safe">${esc(tr('端末内で処理中・外部には送信しません', lang))}</div>
  </div>`;
}
function loadingPill(lang) {
  return `<div class="loading-pill"><div class="spinner"></div><span>${esc(tr('3Dモデルを準備中…', lang))}</span></div>`;
}
function phone(o) {
  return `<div class="phone" data-size="${o.size}" data-case="${o.kind}">
    <div class="scene"></div>
    <div class="stack">
      <div class="top-row"><div class="top-title">LIVE MAGIC</div></div>
      ${o.kind === 'pill' ? loadingPill(o.lang) : ''}
      <div class="spacer"></div>
      <div class="panel-ghost"></div>
    </div>
    ${o.kind === 'card' ? loadingCard(o.lang) : ''}
  </div>`;
}
function pageHTML(o) {
  return `<!doctype html><html><head><meta charset="utf-8"><style>${CSS}</style></head><body>${phone(o)}</body></html>`;
}
function serve() {
  const server = http.createServer((req, res) => {
    if (req.url.startsWith('/fonts/')) {
      const f = path.join(FONTS, decodeURIComponent(req.url.slice('/fonts/'.length)));
      if (fs.existsSync(f)) { res.writeHead(200, { 'Content-Type': 'font/otf' }); fs.createReadStream(f).pipe(res); return; }
    }
    res.writeHead(404); res.end();
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}
const MEASURE = `(() => {
  const phone = document.querySelector('.phone');
  const pr = phone.getBoundingClientRect();
  const issues = [];
  for (const el of phone.querySelectorAll('*')) {
    if (el.closest('.scene')) continue;
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    if (r.right > pr.right + 1.5 || r.left < pr.left - 1.5) {
      issues.push({ type: 'horizontal-overflow', cls: String(el.className), text: (el.textContent || '').trim().slice(0, 40), right: Math.round(r.right - pr.left) });
    }
    if (el.hasAttribute('data-fit') && el.scrollWidth > el.clientWidth + 1.5) {
      issues.push({ type: 'text-clipped', cls: String(el.className), text: (el.textContent || '').trim().slice(0, 40), scrollWidth: el.scrollWidth, clientWidth: el.clientWidth });
    }
    if (el.classList.contains('loading-step') || el.classList.contains('loading-safe') || el.classList.contains('loading-pill')) {
      if (el.scrollWidth > el.clientWidth + 1.5) issues.push({ type: 'wrapped-overflow', cls: String(el.className), text: (el.textContent || '').trim().slice(0, 40) });
    }
  }
  return issues;
})()`;

async function main() {
  const server = await serve();
  const base = `http://127.0.0.1:${server.address().port}`;
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH || undefined, args: ['--no-sandbox'] });
  const page = await browser.newPage({ viewport: { width: 393, height: 852 }, deviceScaleFactor: 2 });
  const report = { generatedAt: new Date().toISOString(), cases: [] };
  let shots = 0;
  async function shoot(name, o, measure, keep) {
    await page.setContent(pageHTML(o), { waitUntil: 'load' });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(50);
    let issues = measure ? await page.evaluate(MEASURE) : [];
    const file = path.join(keep ? OUT : TMP, name + '.png');
    await page.screenshot({ path: file, clip: { x: 0, y: 0, width: 393, height: 852 } });
    shots += 1;
    return issues;
  }
  // key preview shots (Japanese)
  await shoot('loading-meter-ja', { lang: 'ja', size: 'L', kind: 'card' }, false, true);
  await shoot('loading-meter-ja-ax1', { lang: 'ja', size: 'AX1', kind: 'card' }, false, true);
  await shoot('builtin-loading-pill-ja', { lang: 'ja', size: 'L', kind: 'pill' }, false, true);
  await shoot('builtin-loading-pill-ja-ax1', { lang: 'ja', size: 'AX1', kind: 'pill' }, false, true);
  // 12 languages × 4 cases = 48 overflow cases (card L / card AX1 / pill L / pill AX1)
  for (const code of CODES) {
    for (const [kind, size] of [['card', 'L'], ['card', 'AX1'], ['pill', 'L'], ['pill', 'AX1']]) {
      const issues = await shoot(`chk-${kind}-${size}-${code}`, { lang: code, size, kind }, true, false);
      report.cases.push({ lang: code, size, kind, issues });
    }
  }
  report.totalIssues = report.cases.reduce((n, c) => n + c.issues.length, 0);
  report.caseCount = report.cases.length;
  fs.writeFileSync(path.join(OUT, 'overflow-check.json'), JSON.stringify(report, null, 2));
  await browser.close();
  server.close();
  console.log('shots:', shots, 'cases:', report.caseCount, 'overflow issues:', report.totalIssues);
  if (report.totalIssues) for (const c of report.cases) if (c.issues.length) console.log(c.lang, c.size, c.kind, JSON.stringify(c.issues.slice(0, 3)));
}
main().catch((e) => { console.error(e); process.exit(1); });
