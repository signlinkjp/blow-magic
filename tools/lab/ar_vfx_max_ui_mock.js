// No.038 UI mock generator: a faithful HTML/CSS mock of the LIVE MAGIC and AR MAGIC panels with
// the 魔法の迫力 slider and the モデル調整 section (size / pitch / yaw), rendered to screenshots
// with headless Chromium so the SwiftUI layout can be inspected without Xcode.
//
// Run: /workspace/.toolchain/node/bin/node tools/lab/ar_vfx_max_ui_mock.js --out /workspace/downloads/ar-magic-vfx-max
// (Needs /workspace/tmp-preview/node_modules/playwright-core and /workspace/.fonts/NotoSansJP-*.otf.)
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
const OUT = arg('out', '/workspace/downloads/ar-magic-vfx-max');
const TMP = arg('tmp', '/workspace/scratch/ar-magic-vfx-max-mock');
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
[data-size="L"]    { --headline: 17px; --subheadline: 15px; --caption: 12px; --caption2: 11px; --body: 17px; }
[data-size="XXXL"] { --headline: 23px; --subheadline: 19px; --caption: 16px; --caption2: 15px; --body: 23px; }
[data-size="AX1"]  { --headline: 28px; --subheadline: 21px; --caption: 18px; --caption2: 17px; --body: 28px; }

.phone { position: relative; width: 393px; height: 852px; overflow: hidden; color: #fff; background: #1c232b; }
.scene { position: absolute; inset: 0; background:
  radial-gradient(420px 360px at 82% 42%, rgba(150,140,120,.75), rgba(80,82,85,.35) 60%, transparent 75%),
  radial-gradient(500px 420px at 18% 78%, rgba(190,180,160,.55), transparent 70%),
  linear-gradient(160deg, #2a2f33 0%, #4a4640 38%, #77716a 62%, #4b4742 100%);
  filter: blur(2px); transform: scale(1.03); }
.creature { position: absolute; left: 50%; top: 27%; width: 150px; height: 150px;
  transform-origin: 50% 55%; filter: drop-shadow(0 14px 18px rgba(0,0,0,.45)); }
.creature svg { width: 100%; height: 100%; display: block; }
.flame { position: absolute; left: 50%; top: 27%; width: 170px; height: 170px; pointer-events: none;
  transform-origin: 85% 42%; }
.angle-badge { position: absolute; left: 50%; top: 58%; transform: translateX(-50%);
  background: rgba(0,0,0,.62); border: 1px solid rgba(255,255,255,.25); border-radius: 999px;
  padding: 4px 12px; font-size: 13px; font-weight: 700; letter-spacing: .2px; white-space: nowrap; }

.topbar { position: absolute; top: 50px; left: 14px; right: 14px;
  padding: 10px 12px; border-radius: 18px; background: rgba(34,38,46,.82); border: 1px solid rgba(255,255,255,.22);
  backdrop-filter: blur(22px) saturate(1.15); box-shadow: 0 8px 24px rgba(0,0,0,.28);
  display: flex; flex-direction: column; gap: 6px; }
.tb-row { display: flex; align-items: center; gap: 10px; }
.tb-title { font-size: 17px; font-weight: 700; line-height: 1.15; }
.tb-sub { font-size: 12px; opacity: .9; }
.tb-spacer { flex: 1; }
.tb-btn { font-size: 15px; font-weight: 600; opacity: .95; }
.primary-btn { border: 0; border-radius: 12px; background: linear-gradient(180deg,#3fa9ff,#1f7fe0);
  color: #fff; font-weight: 700; font-size: var(--headline); padding: 9px 12px; min-height: 44px;
  display: flex; align-items: center; justify-content: center; text-align: center; line-height: 1.2;
  width: 100%; }
.secondary-btn { border: 1px solid rgba(255,255,255,.25); border-radius: 12px; background: rgba(255,255,255,.10);
  color: #fff; font-weight: 600; font-size: var(--subheadline); padding: 7px 10px; min-height: 36px;
  display: flex; align-items: center; justify-content: center; gap: 6px; text-align: center; line-height: 1.2; width: 100%; }
.status { font-size: var(--caption); text-align: center; line-height: 1.35; opacity: .95; }

.eye-btn { position: absolute; right: 22px; top: 360px; width: 44px; height: 44px; border-radius: 50%;
  background: rgba(20,20,22,.78); display: flex; align-items: center; justify-content: center; font-size: 19px; }

.panel { position: absolute; left: 12px; right: 12px; bottom: 12px; max-height: 520px; overflow: hidden;
  padding: 12px; display: flex; flex-direction: column; gap: 9px;
  border-radius: 22px; background: rgba(47,53,66,.86); border: 1px solid rgba(255,255,255,.22);
  backdrop-filter: blur(26px) saturate(1.25); box-shadow: 0 10px 30px rgba(0,0,0,.42); }
.row { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex: none; }
.row-label { font-size: var(--caption); line-height: 1.25; }
.chev { opacity: .9; font-size: 13px; }
.seg { display: flex; border-radius: 9px; overflow: hidden; background: rgba(255,255,255,.10); border: 1px solid rgba(255,255,255,.16); }
.seg > div { flex: 1; text-align: center; padding: 6px 4px; font-size: var(--caption); line-height: 1.2; min-width: 0; }
.seg > div.on { background: rgba(255,255,255,.30); font-weight: 700; }
.grid3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 5px; }
.tile { min-height: 42px; border-radius: 10px; display: flex; align-items: center; justify-content: center;
  font-size: calc(var(--subheadline) * 0.85); text-align: center; padding: 3px 1px; line-height: 1.15; background: rgba(255,255,255,.09);
  border: 1px solid rgba(255,255,255,.12); min-width: 0; }
.tile.on { background: rgba(255,140,40,.80); border-color: rgba(255,255,255,.55); font-weight: 700; }

.vfx { display: flex; flex-direction: column; gap: 5px; flex: none; }
.vfx-head { display: flex; align-items: center; justify-content: space-between; gap: 6px; }
.vfx-label { font-size: var(--caption); white-space: nowrap; overflow: hidden; text-overflow: clip; min-width: 0; }
.vfx-val { font-size: var(--caption); font-variant-numeric: tabular-nums; flex: none; }
.slider { position: relative; height: 22px; display: flex; align-items: center; }
.track { position: relative; width: 100%; height: 4px; border-radius: 2px; background: rgba(255,255,255,.25); }
.fill { position: absolute; left: 0; top: 0; bottom: 0; border-radius: 2px; background: #fff; }
.knob { position: absolute; top: 50%; width: 22px; height: 22px; margin-left: -11px; margin-top: -11px;
  border-radius: 50%; background: #fff; box-shadow: 0 2px 6px rgba(0,0,0,.4); }
.chips { display: flex; gap: 4px; }
.chip { flex: 1; min-width: 0; min-height: 30px; border-radius: 8px; display: flex; align-items: center; justify-content: center;
  font-size: var(--caption2); background: rgba(255,255,255,.08); border: 1px solid rgba(255,255,255,.12);
  white-space: nowrap; overflow: hidden; padding: 0 2px; }
.chip.on { background: rgba(255,255,255,.28); border-color: rgba(255,255,255,.6); font-weight: 700; }

.disclosure { border-radius: 12px; background: rgba(255,255,255,.06); border: 1px solid rgba(255,255,255,.10); padding: 7px 9px; flex: none; }
.d-head { display: flex; align-items: center; gap: 8px; font-size: var(--caption); font-weight: 600; }
.d-body { margin-top: 7px; display: flex; flex-direction: column; gap: 8px; }
.sl-row { display: flex; flex-direction: column; gap: 2px; }
.sl-head { display: flex; align-items: center; gap: 6px; }
.sl-label { font-size: var(--caption); line-height: 1.25; min-width: 0; }
.sl-val { margin-left: auto; font-size: var(--caption); font-variant-numeric: tabular-nums; flex: none; }
.zero { flex: none; font-size: var(--caption2); font-weight: 600; padding: 2px 7px; border-radius: 6px;
  background: rgba(255,255,255,.14); line-height: 1.2; }
.cast { border: 0; border-radius: 14px; min-height: 48px; display: flex; align-items: center; justify-content: center;
  font-size: var(--headline); font-weight: 700; color: #fff; text-align: center; padding: 6px 10px; line-height: 1.2;
  background: linear-gradient(135deg,#5b4df0,#9b3bd4); box-shadow: 0 8px 18px rgba(80,60,220,.30); }
.cast.off { background: rgba(120,120,130,.5); box-shadow: none; opacity: .85; }
.media { display: flex; gap: 8px; justify-content: center; }
.media > div { flex: 1; min-height: 36px; border-radius: 10px; background: rgba(255,255,255,.10); border: 1px solid rgba(255,255,255,.14);
  display: flex; align-items: center; justify-content: center; font-size: var(--caption); gap: 5px; white-space: nowrap; overflow: hidden; padding: 0 4px; }
.foot { display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: var(--caption2); }
.mini-btn { border: 1px solid rgba(255,255,255,.22); background: rgba(255,255,255,.10); border-radius: 9px; color: #fff;
  font-size: var(--caption); padding: 5px 9px; min-height: 30px; display: inline-flex; align-items: center; gap: 5px; line-height: 1.15; }
.overlay-label { position: absolute; left: 20px; top: 16px; font-size: 11px; letter-spacing: .4px; color: rgba(255,255,255,.75); font-weight: 700; }
.fit { white-space: nowrap; overflow: hidden; }
`;

function slider(pct, lang) {
  const v = Math.max(0, Math.min(100, pct));
  return `<div class="slider"><div class="track"><div class="fill" style="width:${v}%"></div><div class="knob" style="left:${v}%"></div></div></div>`;
}

function vfxControl(lang, value, compact) {
  const pct = Math.round(value * 100);
  const pos = ((value - 0.5) / 1.5) * 100;
  const presets = [['控えめ', 0.5], ['標準', 1.0], ['大', 1.5], ['MAX', 2.0]];
  let chips = '';
  if (!compact) {
    chips = `<div class="chips">` + presets.map(([k, v]) =>
      `<div class="chip ${Math.abs(value - v) < 0.01 ? 'on' : ''} fit" data-fit>${esc(tr(k, lang))}</div>`).join('') + `</div>`;
  }
  return `<div class="vfx">
    <div class="vfx-head"><div class="vfx-label fit" data-fit>${esc(tr('魔法の迫力', lang))}</div><div class="vfx-val">${pct}%</div></div>
    ${slider(pos, lang)}
    ${chips}
  </div>`;
}

function modelAdjust(lang, modelScale, pitch, yaw) {
  const pct = ((Math.max(0.4, Math.min(2.5, modelScale)) - 0.4) / (2.5 - 0.4)) * 100;
  const ppos = ((pitch + 45) / 90) * 100;
  const ypos = ((yaw + 180) / 360) * 100;
  const pitchTxt = (pitch > 0 ? '+' : '') + Math.round(pitch) + '°';
  const yawTxt = Math.round(yaw) + '°';
  return `<div class="disclosure">
    <div class="d-head"><span>${esc(tr('モデル調整', lang))}</span><span class="chev" style="margin-left:auto">⌃</span></div>
    <div class="d-body">
      <div class="sl-row">
        <div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('大きさ', lang))}</div><div class="sl-val">${modelScale.toFixed(2)}×</div></div>
        ${slider(pct, lang)}
      </div>
      <div class="sl-row">
        <div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('上下の向き', lang))}</div><div class="sl-val">${pitchTxt}</div><div class="zero">0°</div></div>
        ${slider(ppos, lang)}
      </div>
      <div class="sl-row">
        <div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('左右の向き', lang))}</div><div class="sl-val">${yawTxt}</div><div class="zero">0°</div></div>
        ${slider(ypos, lang)}
      </div>
    </div>
  </div>`;
}

function creatureSVG(pitch, modelScale, effect) {
  // Side-view dragon silhouette (facing right) that tilts nose-up for positive pitch and scales
  // with the 大きさ slider — an illustration of what the 3D stage does, not a device render.
  const rot = -pitch; // CSS positive = clockwise; nose-up (up on screen) = negative
  return `<div class="creature" style="transform: translate(-50%,-50%) rotate(${rot}deg) scale(${modelScale})">
    <svg viewBox="0 0 200 200" aria-hidden="true">
      <defs><linearGradient id="body" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0" stop-color="#ff8a3d"/><stop offset="0.55" stop-color="#d8422d"/><stop offset="1" stop-color="#7a1c24"/>
      </linearGradient></defs>
      <path d="M28 138 C42 118 62 108 84 104 C96 88 112 70 136 60 C150 54 166 55 178 62 C170 66 165 72 163 80 C176 82 188 92 190 104 C178 99 168 100 158 104 C150 113 144 124 136 132 C144 138 150 146 152 154 C140 149 126 148 114 150 C94 154 78 158 62 152 C50 148 38 144 28 138 Z"
            fill="url(#body)" stroke="#ffe0c0" stroke-opacity=".35" stroke-width="2"/>
      <path d="M118 72 L104 50 L128 58 Z M132 64 L132 42 L146 60 Z M96 92 L78 78 L104 82 Z" fill="#b02a2a"/>
      <circle cx="160" cy="70" r="3.2" fill="#fff2b0"/>
      <path d="M170 74 C180 76 188 80 192 86" stroke="#ffb36b" stroke-width="4" fill="none" stroke-linecap="round" opacity=".8"/>
      <path d="M72 118 C60 126 50 136 44 150 C58 146 70 140 80 132 Z" fill="#8c1f26" opacity=".9"/>
    </svg>
  </div>`;
}

function flameSVG(vfx, pitch, modelScale) {
  // small additive plume from the snout to hint at the MAX effect size
  const s = 0.55 + 0.45 * vfx;
  const op = 0.55 + 0.35 * (vfx - 0.5) / 1.5;
  const rot = -pitch;
  return `<div class="flame" style="transform: translate(-50%,-50%) translate(84px,-18px) rotate(${rot}deg) scale(${s * modelScale}); opacity:${op.toFixed(2)}">
    <svg viewBox="0 0 200 200" aria-hidden="true">
      <defs><radialGradient id="fl" cx="0.15" cy="0.5" r="0.85">
        <stop offset="0" stop-color="#fffbe8"/><stop offset="0.25" stop-color="#ffd166"/><stop offset="0.6" stop-color="#ff7a1a"/>
        <stop offset="1" stop-color="#c9320c" stop-opacity="0"/></radialGradient></defs>
      <path d="M6 100 C50 60 120 40 192 74 C150 88 122 96 196 108 C132 118 84 130 20 114 Z" fill="url(#fl)"/>
      <path d="M10 100 C60 82 118 70 172 88 C122 96 70 106 16 106 Z" fill="#fff8dd" opacity=".85"/>
    </svg>
  </div>`;
}

function livePhone(o) {
  const { lang, size, vfx, modelScale, pitch, yaw } = o;
  const castLabel = tr('魔法を放つ', lang);
  return `<div class="phone" data-size="${size}" data-mode="live">
    <div class="scene"></div>
    <div class="overlay-label">LIVE MAGIC · desktop mock</div>
    ${creatureSVG(pitch, modelScale, 2)}
    ${flameSVG(vfx, pitch, modelScale)}
    <div class="eye-btn">◉</div>
    <div class="topbar">
      <div class="tb-row">
        <span class="tb-btn">←</span>
        <div><div class="tb-title">LIVE MAGIC</div><div class="tb-sub">${esc(tr('通常カメラ', lang))}</div></div>
        <div class="tb-spacer"></div>
        <span class="tb-btn">AR</span><span class="tb-btn">⟳</span>
      </div>
    </div>
    <div class="panel">
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('追跡設定', lang))}</span><span class="chev">⌄</span></div>
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('3D合成', lang))}</span>
        <div class="seg" style="flex:1"><div>${esc(tr('🐉 ドラゴン', lang))}</div><div class="on">${esc(tr('🦖 恐竜', lang))}</div></div></div>
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('MY MAGIC CREATURE（持ち込み3D）', lang))}</span><span class="chev">›</span></div>
      <div class="grid3">
        ${['🌪️ 風', '🫧 泡', '🔥 炎', '🧊 氷', '💧 水', '🌸 花'].map((k, i) =>
          `<div class="tile ${i === 2 ? 'on' : ''} fit" data-fit>${esc(tr(k, lang))}</div>`).join('')}
      </div>
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('炎の大きさ', lang))}</span>
        <div class="seg" style="flex:1"><div>${esc(tr('小', lang))}</div><div class="on">${esc(tr('標準', lang))}</div><div>${esc(tr('大', lang))}</div></div></div>
      ${vfxControl(lang, vfx, false)}
      ${modelAdjust(lang, modelScale, pitch, yaw)}
      <div class="cast fit" data-fit>${esc(castLabel)}</div>
      <div class="media"><div>📷 ${esc(tr('写真', lang))}</div><div>🎬 ${esc(tr('動画', lang))}</div><div>⇄ ${esc(tr('カメラ切替', lang))}</div></div>
    </div>
  </div>`;
}

function arPhone(o) {
  const { lang, size, vfx, modelScale, pitch, yaw, placed } = o;
  const status = placed ? tr('配置しました。長押しで発射', lang) : tr('画面をタップして目の前に配置', lang);
  const topButton = placed
    ? `<div class="secondary-btn fit" data-fit>↺ ${esc(tr('配置を戻す', lang))}</div>`
    : `<div class="primary-btn fit" data-fit>${esc(tr('ここに置く', lang))}</div>`;
  const castLabel = placed ? tr('魔法を放つ（長押し）', lang) : tr('タップで配置', lang);
  return `<div class="phone" data-size="${size}" data-mode="ar" data-placed="${placed ? 1 : 0}">
    <div class="scene" style="filter:blur(3px) brightness(.8);"></div>
    <div class="overlay-label">AR MAGIC · desktop mock</div>
    ${placed ? creatureSVG(pitch, modelScale, 2) : ''}
    ${placed ? flameSVG(vfx, pitch, modelScale) : ''}
    <div class="topbar">
      <div class="tb-row"><span class="tb-btn fit" data-fit>${esc(tr('〈 通常カメラ', lang))}</span><div class="tb-spacer"></div><span class="tb-title">AR MAGIC</span></div>
      ${topButton}
      <div class="status">${esc(status)}</div>
    </div>
    <div class="eye-btn">◉</div>
    <div class="panel">
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('キャラクター', lang))}</span>
        <div class="seg" style="flex:1"><div>${esc(tr('🐉 ドラゴン', lang))}</div><div class="on">${esc(tr('🦖 恐竜', lang))}</div></div></div>
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('人物を狙う', lang))}</span><span class="tb-spacer"></span><span class="row-label">${esc(tr('自由方向', lang))}</span></div>
      ${vfxControl(lang, vfx, false)}
      ${modelAdjust(lang, modelScale, pitch, yaw)}
      <div class="row"><span class="mini-btn" style="width:auto">${esc(tr('リセット', lang))}</span></div>
      <div class="grid3">
        ${['🌪️ 風', '🫧 泡', '🔥 炎', '🧊 氷', '💧 水', '🌸 花'].map((k, i) =>
          `<div class="tile ${i === 2 ? 'on' : ''} fit" data-fit>${esc(tr(k, lang))}</div>`).join('')}
      </div>
      <div class="cast ${placed ? '' : 'off'} fit" data-fit>${esc(castLabel)}</div>
      <div class="foot"><span class="mini-btn">${esc(tr('配置を戻す', lang))}</span><span>${esc(tr('最大15秒・音声つき', lang))}</span></div>
    </div>
  </div>`;
}

function pageHTML(o) {
  return `<!doctype html><html><head><meta charset="utf-8"><style>${CSS}</style></head><body>${o.mode === 'ar' ? arPhone(o) : livePhone(o)}</body></html>`;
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
    // Decorative camera/scene/creature/flame art is clipped by the phone on purpose.
    if (el.closest('.scene, .creature, .flame')) continue;
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    if (r.right > pr.right + 1.5 || r.left < pr.left - 1.5) {
      issues.push({ type: 'horizontal-overflow', tag: el.tagName, cls: el.className, text: (el.textContent || '').trim().slice(0, 40), right: Math.round(r.right - pr.left), width: Math.round(r.width) });
    }
    if (el.hasAttribute('data-fit')) {
      if (el.scrollWidth > el.clientWidth + 1.5) {
        issues.push({ type: 'text-clipped', tag: el.tagName, cls: el.className, text: (el.textContent || '').trim().slice(0, 40), scrollWidth: el.scrollWidth, clientWidth: el.clientWidth });
      }
    }
  }
  return issues;
})()`;

async function main() {
  const server = await serve();
  const base = `http://127.0.0.1:${server.address().port}`;
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM_PATH || undefined, args: ['--no-sandbox'] });
  const page = await browser.newPage({ viewport: { width: 393, height: 852 }, deviceScaleFactor: 2 });
  const shots = [];
  async function shoot(name, o, measure) {
    await page.setContent(pageHTML(o), { waitUntil: 'load' });
    await page.evaluate(() => document.fonts.ready);
    await page.waitForTimeout(60);
    let issues = [];
    if (measure) issues = await page.evaluate(MEASURE);
    const file = path.join(TMP, name + '.png');
    await page.screenshot({ path: file, clip: { x: 0, y: 0, width: 393, height: 852 } });
    shots.push({ name, file, lang: o.lang, size: o.size, mode: o.mode });
    return issues;
  }

  const baseOpts = { lang: 'ja', size: 'L', vfx: 2.0, modelScale: 1.0, pitch: 0, yaw: 0, placed: true };
  // 迫力 slider states (LIVE + AR)
  for (const [tag, v] of [['min', 0.5], ['standard', 1.0], ['max', 2.0]]) {
    await shoot(`live-slider-${tag}`, { ...baseOpts, mode: 'live', vfx: v });
    await shoot(`ar-slider-${tag}`, { ...baseOpts, mode: 'ar', vfx: v });
  }
  // Model size states (0.40× / 1.00× / 2.50×)
  for (const [tag, s] of [['min', 0.4], ['standard', 1.0], ['max', 2.5]]) {
    await shoot(`live-size-${tag}`, { ...baseOpts, mode: 'live', modelScale: s });
    await shoot(`ar-size-${tag}`, { ...baseOpts, mode: 'ar', modelScale: s });
  }
  // Pitch states (-45° down / 0° front / +45° up)
  for (const [tag, p] of [['down', -45], ['front', 0], ['up', 45]]) {
    await shoot(`live-pitch-${tag}`, { ...baseOpts, mode: 'live', pitch: p });
    await shoot(`ar-pitch-${tag}`, { ...baseOpts, mode: 'ar', pitch: p });
  }
  // AR quick-place (not placed yet) and placed state
  await shoot('ar-quick-place', { ...baseOpts, mode: 'ar', placed: false, size: 'XXXL' });
  await shoot('ar-placed-xxxl', { ...baseOpts, mode: 'ar', placed: true, size: 'XXXL' });

  // 12-language large text overflow check (LIVE + AR, XXXL 特大 and AX1)
  const report = { generatedAt: new Date().toISOString(), cases: [] };
  for (const size of ['XXXL', 'AX1']) {
    for (const code of CODES) {
      for (const mode of ['live', 'ar']) {
        const issues = await shoot(`chk-${mode}-${size}-${code}`, { ...baseOpts, lang: code, size, mode }, true);
        report.cases.push({ lang: code, size, mode, issues });
      }
    }
  }
  const totalIssues = report.cases.reduce((n, c) => n + c.issues.length, 0);
  report.totalIssues = totalIssues;
  fs.writeFileSync(path.join(OUT, 'overflow-check.json'), JSON.stringify(report, null, 2));

  fs.writeFileSync(path.join(TMP, 'shots.json'), JSON.stringify(shots, null, 2));
  await browser.close();
  server.close();
  console.log('shots:', shots.length, 'overflow issues:', totalIssues);
  if (totalIssues) {
    for (const c of report.cases) if (c.issues.length) console.log(c.lang, c.size, c.mode, JSON.stringify(c.issues.slice(0, 3)));
  }
}

main().catch((e) => { console.error(e); process.exit(1); });
