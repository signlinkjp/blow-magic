// No.046 UI mock generator (Build 30): a faithful HTML/CSS mock of the LIVE MAGIC!! and AR MAGIC!!
// screens after Build 30:
//   * モデル調整 header subtitle 「指で直接可能・首のみ推奨」 (12 languages),
//   * 長押しドラッグで位置を移動 hint + 位置を戻す inside the LIVE モデル調整 panel and beside the pill row
//     once the creature has been moved,
//   * the Build 29 compact 40% glass panel, 👀 viewing mode mini buttons and 自動モード are kept.
// Rendered with headless Chromium so the SwiftUI layout + 12-language text fit can be inspected
// without Xcode. It is an illustration, not a device screenshot.
//
// Run: /workspace/.toolchain/node/bin/node tools/lab/ar_build30_ui_mock.js --out /workspace/downloads/ar-magic-build30-preview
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
const OUT = arg('out', '/workspace/downloads/ar-magic-build30-preview');
const TMP = arg('tmp', '/workspace/scratch/ar-magic-build30-mock');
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
.creature { position: absolute; left: 46%; top: 26%; width: 170px; height: 170px; filter: drop-shadow(0 14px 18px rgba(0,0,0,.45)); }
.creature svg { width: 100%; height: 100%; display: block; }
.overlay-label { position: absolute; left: 20px; bottom: 8px; font-size: 10px; letter-spacing: .4px;
  color: rgba(255,255,255,.65); font-weight: 700; z-index: 30; }
.stack { position: absolute; inset: 0; display: flex; flex-direction: column; padding: 48px 12px 12px; gap: 8px; z-index: 10; }
.spacer { flex: 1 1 auto; min-height: 8px; }
.top-row { display: flex; align-items: center; gap: 8px; flex: none; }
.back-cap { display: inline-flex; align-items: center; min-height: 44px; padding: 0 12px;
  border-radius: 999px; background: rgba(20,20,22,.78); font-size: var(--caption); font-weight: 600; white-space: nowrap; }
.top-title { font-size: var(--headline); font-weight: 700; margin-left: auto; white-space: nowrap; }
.controls-row { display: flex; align-items: center; justify-content: flex-end; gap: 8px; flex: none; }
.pill { display: flex; gap: 4px; padding: 4px; border-radius: 999px; background: rgba(20,20,22,.78); }
.pill > div { display: flex; align-items: center; gap: 4px; padding: 0 10px; min-height: 36px; border-radius: 999px; font-size: var(--caption); white-space: nowrap; }
.pill > div.on { background: rgba(255,255,255,.30); font-weight: 700; }
.circle-btn { width: 44px; height: 44px; border-radius: 50%; background: rgba(20,20,22,.78); display: flex; align-items: center; justify-content: center; font-size: 17px; font-weight: 600; flex: none; }
.panel { flex: none; max-height: 40%; overflow: hidden; padding: 12px; display: flex; flex-direction: column; gap: 8px;
  border-radius: 18px; background: rgba(32,36,44,.70); border: 1px solid rgba(255,255,255,.20);
  backdrop-filter: blur(18px) saturate(1.15); box-shadow: 0 6px 18px rgba(0,0,0,.26); }
.panel.glass { border-radius: 18px; }
.panel.dark { background: rgba(24,28,36,.70); }
.flame { position: absolute; left: 40%; top: 22%; width: 190px; height: 210px; border-radius: 50%;
  background: radial-gradient(closest-side, rgba(255,255,255,.98) 0%, rgba(255,238,150,.95) 22%, rgba(255,170,40,.85) 48%, rgba(255,110,20,.45) 68%, rgba(255,110,20,0) 80%);
  filter: blur(1px); transform: rotate(-18deg); z-index: 2; }
.eye-controls { display: flex; align-items: center; gap: 8px; flex: none; }
.eye-mini { width: 40px; height: 40px; border-radius: 50%; background: rgba(20,20,22,.78); display: flex; align-items: center; justify-content: center;
  font-size: 17px; font-weight: 700; flex: none; color: #fff; }
.eye-mini.rec { background: #ff3b30; border: 2px solid rgba(255,255,255,.95); box-shadow: 0 0 12px rgba(255,59,48,.8); }
.eye-mini .sq { width: 12px; height: 12px; background: #fff; border-radius: 2px; }
.stop-pill { align-self: center; background: #0a84ff; border: 1px solid rgba(255,255,255,.3); border-radius: 12px; padding: 8px 18px; font-size: var(--subheadline); font-weight: 700; }
.row { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex: none; }
.row-label { font-size: var(--subheadline); line-height: 1.25; }
.row-label.bold { font-weight: 700; }
.grow { flex: 1; }
.seg { display: flex; border-radius: 9px; overflow: hidden; background: rgba(255,255,255,.10); border: 1px solid rgba(255,255,255,.16); }
.seg > div { flex: 1; text-align: center; padding: 6px 4px; font-size: var(--caption); line-height: 1.2; min-width: 0; white-space: nowrap; overflow: hidden; }
.seg > div.on { background: rgba(255,255,255,.30); font-weight: 700; }
.grid3 { display: grid; grid-template-columns: repeat(3, 1fr); gap: 5px; }
.tile { min-height: 42px; border-radius: 10px; display: flex; align-items: center; justify-content: center;
  font-size: calc(var(--subheadline) * 0.85); text-align: center; padding: 3px 1px; line-height: 1.15; background: rgba(255,255,255,.09);
  border: 1px solid rgba(255,255,255,.12); min-width: 0; }
.tile.on { background: rgba(255,140,40,.80); border-color: rgba(255,255,255,.55); font-weight: 700; }
.vfx { display: flex; flex-direction: column; gap: 5px; flex: none; }
.vfx-head { display: flex; align-items: center; justify-content: space-between; gap: 6px; }
.vfx-label { font-size: var(--caption); white-space: nowrap; overflow: hidden; min-width: 0; }
.vfx-val { font-size: var(--caption); font-variant-numeric: tabular-nums; flex: none; }
.slider { position: relative; height: 22px; display: flex; align-items: center; }
.track { position: relative; width: 100%; height: 4px; border-radius: 2px; background: rgba(255,255,255,.25); }
.fill { position: absolute; left: 0; top: 0; bottom: 0; border-radius: 2px; background: #fff; }
.knob { position: absolute; top: 50%; width: 22px; height: 22px; margin-left: -11px; margin-top: -11px; border-radius: 50%; background: #fff; box-shadow: 0 2px 6px rgba(0,0,0,.4); }
.chip-row { display: flex; gap: 4px; }
.chip { flex: 1; min-width: 0; min-height: 30px; border-radius: 8px; display: flex; align-items: center; justify-content: center; font-size: var(--caption2); background: rgba(255,255,255,.08); border: 1px solid rgba(255,255,255,.12); }
.chip.on { background: rgba(255,255,255,.28); border-color: rgba(255,255,255,.6); font-weight: 700; }
/* No.044 bold モデル調整 header */
.model-head { display: flex; align-items: center; gap: 8px; min-height: 48px; padding: 8px 12px; border-radius: 14px;
  background: linear-gradient(90deg, rgb(255,158,41), rgb(250,82,133)); border: 1.6px solid rgba(255,255,255,.78);
  box-shadow: 0 3px 8px rgba(255,140,40,.42); font-size: var(--headline); font-weight: 800; flex: none; }
.model-head .chev { margin-left: auto; font-size: calc(var(--headline) * 0.8); }
.model-head .model-title { display: flex; flex-direction: column; align-items: flex-start; gap: 1px; min-width: 0; }
.model-head .sub { display: block; font-size: var(--caption2); font-weight: 600; opacity: .95; line-height: 1.2; white-space: normal; overflow-wrap: anywhere; }
.move-row { display: flex; align-items: center; gap: 6px; font-size: var(--caption2); line-height: 1.25; }
.move-row .move-hint { flex: 1; min-width: 0; white-space: normal; overflow-wrap: anywhere; }
.mini-btn.reset-pos { flex: none; white-space: nowrap; opacity: .55; background: rgba(255,255,255,.08); }
.mini-btn.reset-pos.on { opacity: 1; background: rgba(255,255,255,.18); }
.mini-btn.reset-pill { background: rgba(20,20,22,.78); border-color: rgba(255,255,255,.16); }
.model-body { display: flex; flex-direction: column; gap: 8px; }
.hint { font-size: var(--caption2); opacity: .85; line-height: 1.3; }
.sl-row { display: flex; flex-direction: column; gap: 2px; }
.sl-head { display: flex; align-items: center; gap: 6px; }
.sl-label { font-size: var(--caption); line-height: 1.25; min-width: 0; }
.sl-val { margin-left: auto; font-size: var(--caption); font-variant-numeric: tabular-nums; flex: none; }
.zero { flex: none; font-size: var(--caption2); font-weight: 600; padding: 2px 7px; border-radius: 6px; background: rgba(255,255,255,.14); line-height: 1.2; }
/* No.044 自動モード */
.auto-card { display: flex; flex-direction: column; gap: 4px; flex: none; }
.auto-row { display: flex; align-items: center; gap: 8px; }
.auto-title { font-size: var(--subheadline); font-weight: 700; white-space: nowrap; }
.toggle { margin-left: auto; width: 46px; height: 28px; border-radius: 999px; background: rgba(255,255,255,.22); position: relative; flex: none; }
.toggle::after { content: ''; position: absolute; top: 3px; left: 3px; width: 22px; height: 22px; border-radius: 50%; background: #fff; }
.toggle.on { background: #34c759; }
.toggle.on::after { left: 21px; }
.size-row { display: flex; flex-direction: column; align-items: stretch; gap: 2px; flex: none; }
.size-label { font-size: var(--caption); white-space: nowrap; overflow: hidden; min-width: 0; }
.size-row .seg { flex: 1; }
.cast { border: 0; border-radius: 14px; min-height: 48px; display: flex; align-items: center; justify-content: center;
  font-size: var(--headline); font-weight: 700; color: #fff; text-align: center; padding: 6px 10px; line-height: 1.2;
  background: linear-gradient(135deg,#5b4df0,#9b3bd4); box-shadow: 0 8px 18px rgba(80,60,220,.30); }
.media { display: flex; gap: 8px; justify-content: center; }
.media > div { flex: 1; min-height: 36px; border-radius: 10px; background: rgba(255,255,255,.10); border: 1px solid rgba(255,255,255,.14);
  display: flex; align-items: center; justify-content: center; font-size: var(--caption); gap: 5px; white-space: nowrap; overflow: hidden; padding: 0 4px; }
.foot { display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: var(--caption2); }
.mini-btn { border: 1px solid rgba(255,255,255,.22); background: rgba(255,255,255,.10); border-radius: 9px; color: #fff;
  font-size: var(--caption); padding: 5px 9px; min-height: 30px; display: inline-flex; align-items: center; gap: 5px; line-height: 1.15; }
.fit { white-space: nowrap; overflow: hidden; }
.panel-inner { display: flex; flex-direction: column; gap: 8px; }
.panel .panel-inner { flex: none; }
`;

function slider(pct) {
  const v = Math.max(0, Math.min(100, pct));
  return `<div class="slider"><div class="track"><div class="fill" style="width:${v}%"></div><div class="knob" style="left:${v}%"></div></div></div>`;
}
function vfxControl(lang, value, compact) {
  const pct = Math.round(value * 100);
  const pos = ((value - 0.5) / 1.5) * 100;
  const presets = [['控えめ', 0.5], ['標準', 1.0], ['大', 1.5], ['MAX', 2.0]];
  const chips = compact ? '' : `<div class="chip-row">` + presets.map(([k, v]) =>
    `<div class="chip fit ${Math.abs(value - v) < 0.01 ? 'on' : ''}">${esc(tr(k, lang))}</div>`).join('') + `</div>`;
  return `<div class="vfx">
    <div class="vfx-head"><div class="vfx-label fit">${esc(tr('魔法の迫力', lang))}</div><div class="vfx-val">${pct}%</div></div>
    ${slider(pos)}
    ${chips}
  </div>`;
}
// No.044: 小/標準/大 for every spell (fire = 炎の大きさ, others = 魔法の大きさ).
function spellSizePicker(lang, effect, level) {
  const fire = effect === 2;
  const label = fire ? tr('炎の大きさ', lang) : tr('魔法の大きさ', lang);
  const steps = [tr('小', lang), tr('標準', lang), tr('大', lang)];
  return `<div class="size-row">
    <div class="size-label fit" data-fit>${esc(label)}</div>
    <div class="seg">${steps.map((s, i) => `<div class="${i === level ? 'on ' : ''}fit" data-fit>${esc(s)}</div>`).join('')}</div>
  </div>`;
}
// No.044: 自動モード / 手動モード with 手動 / 3秒ごと / 5秒ごと.
function autoModeControls(lang, autoOn, timing, compact) {
  const modes = [[0, tr('手動', lang)], [3, tr('3秒ごと', lang)], [5, tr('5秒ごと', lang)]];
  return `<div class="auto-card">
    <div class="auto-row">
      <span>✦</span>
      <span class="auto-title fit" data-fit>${esc(tr(autoOn ? '自動モード' : '手動モード', lang))}</span>
      <div class="toggle ${autoOn ? 'on' : ''}"></div>
    </div>
    ${autoOn ? `<div class="vfx">
      <div class="vfx-label fit" data-fit>${esc(tr('魔法のタイミング', lang))}</div>
      <div class="seg">${modes.map(([t, name]) => `<div class="fit" data-fit style="${t === timing ? 'background:rgba(255,255,255,.30);font-weight:700' : ''}">${esc(name)}</div>`).join('')}</div>
    </div>` : ''}
    ${autoOn && !compact ? `<div class="hint">${esc(tr('自動で首を動かし、選んだ間隔で魔法を放ちます', lang))}</div>` : ''}
  </div>`;
}
// No.044 bold モデル調整 header + No.041 body (open by default).
function modelAdjust(lang, o) {
  const { modelScale, pitch, yaw, headYaw, headPitch } = o;
  const pct = ((Math.max(0.4, Math.min(2.5, modelScale)) - 0.4) / (2.5 - 0.4)) * 100;
  const ppos = ((pitch + 45) / 90) * 100;
  const ypos = ((yaw + 180) / 360) * 100;
  const hpos = ((Math.max(-45, Math.min(45, headYaw)) + 45) / 90) * 100;
  const vpos = ((Math.max(-20, Math.min(20, headPitch)) + 20) / 40) * 100;
  const sgn = (n) => (n > 0 ? '+' : '') + Math.round(n) + '°';
  return `<div class="model-wrap" style="display:flex;flex-direction:column;gap:8px;flex:none">
    <div class="model-head" data-n46="model-head"><span>⚙</span><span class="model-title"><span class="fit" data-fit>${esc(tr('モデル調整', lang))}</span><span class="sub fit" data-fit data-n46="subtitle">${esc(tr('指で直接可能・首のみ推奨', lang))}</span></span><span class="chev">▾</span></div>
    <div class="model-body">
      <div class="sl-row"><div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('大きさ', lang))}</div><div class="sl-val">${modelScale.toFixed(2)}×</div></div>${slider(pct)}</div>
      <div class="sl-row"><div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('上下の向き', lang))}</div><div class="sl-val">${Math.round(pitch)}°</div><div class="zero">0°</div></div>${slider(ppos)}</div>
      <div class="sl-row"><div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('左右の向き', lang))}</div><div class="sl-val">${Math.round(yaw)}°</div><div class="zero">0°</div></div>${slider(ypos)}</div>
      <div class="hint">${esc(tr('ドラッグで向き・ピンチで大きさ', lang))}</div>
      <div class="sl-row"><div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('顔の左右', lang))}</div><div class="sl-val">${sgn(headYaw)}</div><div class="zero">0°</div></div>${slider(hpos)}</div>
      <div class="sl-row"><div class="sl-head"><div class="sl-label fit" data-fit>${esc(tr('顔の上下', lang))}</div><div class="sl-val">${sgn(headPitch)}</div><div class="zero">0°</div></div>${slider(vpos)}</div>
      <div class="move-row" data-n46="move-row"><span>✋</span><span class="move-hint" data-fit>${esc(tr('長押しドラッグで位置を移動', lang))}</span><span class="mini-btn reset-pos ${o.moved ? 'on' : ''} fit" data-fit>${esc(tr('位置を戻す', lang))}</span></div>
    </div>
  </div>`;
}
function adjustPill(lang, mode) {
  return `<div class="pill">
    <div class="fit ${mode === 0 ? 'on' : ''}">◈ ${esc(tr('体', lang))}</div>
    <div class="fit ${mode === 1 ? 'on' : ''}">☺ ${esc(tr('顔', lang))}</div>
  </div>`;
}
function creatureSVG(dx = 0, dy = 0) {
  return `<div class="creature" style="margin-left:${dx}px;margin-top:${dy}px"><svg viewBox="0 0 200 200" aria-hidden="true">
    <defs><linearGradient id="body" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff8a3d"/><stop offset="0.55" stop-color="#d8422d"/><stop offset="1" stop-color="#7a1c24"/></linearGradient></defs>
    <path d="M28 138 C42 118 62 108 84 104 C96 88 112 70 136 60 C150 54 166 55 178 62 C170 66 165 72 163 80 C176 82 188 92 190 104 C178 99 168 100 158 104 C150 113 144 124 136 132 C144 138 150 146 152 154 C140 149 126 148 114 150 C94 154 78 158 62 152 C50 148 38 144 28 138 Z" fill="url(#body)" stroke="#ffe0c0" stroke-opacity=".35" stroke-width="2"/>
    <circle cx="160" cy="70" r="3.2" fill="#fff2b0"/></svg></div>`;
}
function tiles(lang, effect) {
  return ['🌪️ 風', '🫧 泡', '🔥 炎', '🧊 氷', '💧 水', '🌸 花'].map((k, i) =>
    `<div class="tile ${i === effect ? 'on' : ''} fit" data-fit>${esc(tr(k, lang))}</div>`).join('');
}
function eyeRow(rec) {
  return `<div class="controls-row"><div class="eye-controls">
    <div class="eye-mini">✦</div><div class="eye-mini">📷</div>
    ${rec ? `<div class="eye-mini rec"><span class="sq"></span></div>` : `<div class="eye-mini">⏺</div>`}
    <div class="circle-btn">◉</div></div></div>`;
}
function livePhone(o) {
  const { lang, size, vfx, effect, level, autoOn, timing, displayMode } = o;
  if (displayMode === 2) {
    return `<div class="phone" data-size="${size}" data-mode="live-eye">
      <div class="scene"></div>
      <div class="overlay-label">LIVE MAGIC · No.045 viewing mode kept (Build 30) · HTML mock</div>
      ${o.flame ? '<div class="flame"></div>' : ''}${creatureSVG()}
      <div class="stack">
        <div class="spacer"></div>
        ${eyeRow(o.recording)}
        ${o.recording ? `<div class="stop-pill fit" data-fit>${esc(tr('録画停止', lang))}</div>` : ''}
      </div>
    </div>`;
  }
  const panel = displayMode === 1
    ? `<div class="panel glass">
        ${vfxControl(lang, vfx, true)}
        ${spellSizePicker(lang, effect, level)}
        ${autoModeControls(lang, autoOn, timing, true)}
        <div class="cast fit" data-fit>${esc(tr('魔法を放つ', lang))}</div>
        <div class="media"><div>📷 ${esc(tr('写真', lang))}</div><div>🎬 ${esc(tr('動画', lang))}</div></div>
      </div>`
    : `<div class="panel glass"><div class="panel-inner" style="transform:translateY(-${o.scroll || 0}px)">
        <div class="row"><span class="row-label fit" data-fit>▸ ${esc(tr('追跡設定', lang))}</span></div>
        <div class="row"><span class="row-label fit" data-fit>${esc(tr('3D合成', lang))}</span>
          <div class="seg" style="flex:1"><div>${esc(tr('🐉 ドラゴン', lang))}</div><div class="on">${esc(tr('🦖 恐竜', lang))}</div></div></div>
        <div class="grid3">${tiles(lang, effect)}</div>
        ${spellSizePicker(lang, effect, level)}
        ${vfxControl(lang, vfx, false)}
        ${autoModeControls(lang, autoOn, timing, false)}
        ${modelAdjust(lang, o)}
        <div class="cast fit" data-fit>${esc(tr('魔法を放つ', lang))}</div>
        <div class="media"><div>📷 ${esc(tr('写真', lang))}</div><div>🎬 ${esc(tr('動画', lang))}</div></div>
      </div></div>`;
  return `<div class="phone" data-size="${size}" data-mode="live">
    <div class="scene"></div>
    <div class="overlay-label">LIVE MAGIC · No.046 Build 30 (model-adjust subtitle + long-press move) · HTML mock</div>
    ${o.flame ? '<div class="flame"></div>' : ''}${creatureSVG(o.dx || 0, o.dy || 0)}
    <div class="stack">
      <div class="top-row"><div class="back-cap">⌂</div>
        <div><div style="font-size:var(--headline);font-weight:700;line-height:1.15">LIVE MAGIC</div><div style="font-size:var(--caption)">${esc(tr('通常カメラ', lang))}</div></div>
        <div class="grow"></div><span style="font-size:var(--subheadline);font-weight:600">AR</span><span style="font-size:20px">⟳</span></div>
      <div class="spacer"></div>
      <div class="controls-row">${o.moved ? `<div class="circle-btn reset-pill" data-n46="reset-pill" title="${esc(tr('位置を戻す', lang))}" aria-label="${esc(tr('位置を戻す', lang))}">◎</div>` : ''}${adjustPill(lang, o.adjustMode)}<div class="circle-btn">◉</div></div>
      ${panel}
    </div>
  </div>`;
}
function arPhone(o) {
  const { lang, size, vfx, effect, level, autoOn, timing, displayMode } = o;
  if (displayMode === 2) {
    return `<div class="phone" data-size="${size}" data-mode="ar-eye">
      <div class="scene" style="filter:blur(3px) brightness(.8);"></div>
      <div class="overlay-label">AR MAGIC · No.045 viewing mode kept (Build 30) · HTML mock</div>
      ${o.flame ? '<div class="flame"></div>' : ''}${creatureSVG()}
      <div class="stack">
        <div class="spacer"></div>
        ${eyeRow(o.recording)}
        ${o.recording ? `<div class="stop-pill fit" data-fit>${esc(tr('録画停止', lang))}</div>` : ''}
      </div>
    </div>`;
  }
  const panelFull = `<div class="panel dark">
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('キャラクター', lang))}</span>
        <div class="seg" style="flex:1"><div>${esc(tr('🐉 ドラゴン', lang))}</div><div class="on">${esc(tr('🦖 恐竜', lang))}</div></div></div>
      <div class="row"><span class="row-label fit" data-fit>${esc(tr('人物を狙う', lang))}</span><span class="grow"></span><span class="row-label fit" data-fit>${esc(tr('自由方向', lang))}</span></div>
      ${vfxControl(lang, vfx, false)}
      ${spellSizePicker(lang, effect, level)}
      ${autoModeControls(lang, autoOn, timing, false)}
      ${modelAdjust(lang, o)}
      <div class="row"><span class="mini-btn" style="width:auto">${esc(tr('リセット', lang))}</span></div>
      <div class="grid3">${tiles(lang, effect)}</div>
      <div class="cast fit" data-fit>${esc(tr('魔法を放つ（長押し）', lang))}</div>
      <div class="media"><div>📷 ${esc(tr('写真', lang))}</div><div>🎬 ${esc(tr('動画', lang))}</div></div>
      <div class="foot"><span class="mini-btn fit" data-fit>${esc(tr('配置を戻す', lang))}</span><span class="fit" data-fit>${esc(tr('最大15秒・音声つき', lang))}</span></div>
    </div>`;
  const panelEssential = `<div class="panel dark">
      ${vfxControl(lang, vfx, true)}
      ${spellSizePicker(lang, effect, level)}
      ${autoModeControls(lang, autoOn, timing, true)}
      <div class="cast fit" data-fit>${esc(tr('魔法を放つ（長押し）', lang))}</div>
      <div class="media"><div>📷 ${esc(tr('写真', lang))}</div><div>🎬 ${esc(tr('動画', lang))}</div></div>
    </div>`;
  const panel = displayMode === 1 ? panelEssential : panelFull;
  return `<div class="phone" data-size="${size}" data-mode="ar">
    <div class="scene" style="filter:blur(3px) brightness(.8);"></div>
    <div class="overlay-label">AR MAGIC · No.046 Build 30 (モデル調整 subtitle) · HTML mock</div>
    ${o.flame ? '<div class="flame"></div>' : ''}${creatureSVG()}
    <div class="stack">
      <div class="top-row"><div class="back-cap fit" data-fit>${esc(tr('〈 通常カメラ', lang))}</div></div>
      <div class="spacer"></div>
      <div class="controls-row">${adjustPill(lang, o.adjustMode)}<div class="circle-btn">↺</div><div class="circle-btn">◉</div></div>
      ${panel}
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
    if (el.closest('.scene, .creature')) continue;
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    if (r.right > pr.right + 1.5 || r.left < pr.left - 1.5) {
      issues.push({ type: 'horizontal-overflow', tag: el.tagName, cls: String(el.className), text: (el.textContent || '').trim().slice(0, 40), right: Math.round(r.right - pr.left), width: Math.round(r.width) });
    }
    if (el.hasAttribute('data-fit') && el.scrollWidth > el.clientWidth + 1.5) {
      issues.push({ type: 'text-clipped', tag: el.tagName, cls: String(el.className), text: (el.textContent || '').trim().slice(0, 40), scrollWidth: el.scrollWidth, clientWidth: el.clientWidth });
    }
  }
  return issues;
})()`;

async function main() {
  const server = await serve();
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
  const L = { lang: 'ja', size: 'L', vfx: 2.0, modelScale: 1.0, pitch: 0, yaw: 0, headYaw: 0, headPitch: 0, adjustMode: 0, effect: 0, level: 1, autoOn: true, timing: 3, displayMode: 0 };
  // No.046 key single-state shots (Build 30)
  const KEY = ['live-default', 'live-moved', 'ar-subtitle', 'live-moved-ax1', 'ar-ax1'];
  await shoot('live-default', { ...L, mode: 'live', effect: 2, level: 2, autoOn: false, timing: 3, flame: true, scroll: 300 });
  await shoot('live-moved', { ...L, mode: 'live', effect: 2, level: 2, autoOn: false, timing: 3, flame: true, moved: true, dx: 80, dy: 20, adjustMode: 1, scroll: 420 });
  await shoot('ar-subtitle', { ...L, mode: 'ar', effect: 2, level: 2, autoOn: false, timing: 3, flame: true });
  await shoot('live-moved-ax1', { ...L, mode: 'live', effect: 2, level: 2, autoOn: false, size: 'AX1', flame: true, moved: true, dx: 60, dy: 18, scroll: 560 });
  await shoot('ar-ax1', { ...L, mode: 'ar', effect: 2, level: 2, autoOn: false, size: 'AX1', flame: true });
  const report = { generatedAt: new Date().toISOString(), cases: [] };
  for (const size of ['XXXL', 'AX1']) {
    for (const code of CODES) {
      for (const [mode, extra] of [['live', { flame: true, moved: true, dx: 70, dy: 20 }], ['ar', { flame: true }]]) {
        const issues = await shoot(`chk-${mode}-${size}-${code}`, { ...L, lang: code, size, mode, ...extra }, true);
        report.cases.push({ lang: code, size, mode, issues });
      }
    }
  }
  const totalIssues = report.cases.reduce((n, c) => n + c.issues.length, 0);
  report.totalIssues = totalIssues;
  fs.writeFileSync(path.join(OUT, 'overflow-check.json'), JSON.stringify(report, null, 2));
  fs.writeFileSync(path.join(TMP, 'shots.json'), JSON.stringify(shots, null, 2));
  for (const n of KEY) {
    fs.copyFileSync(path.join(TMP, n + '.png'), path.join(OUT, n + '.png'));
  }
  await browser.close();
  server.close();
  console.log('shots:', shots.length, 'overflow issues:', totalIssues);
  if (totalIssues) {
    for (const c of report.cases) if (c.issues.length) console.log(c.lang, c.size, c.mode, JSON.stringify(c.issues.slice(0, 4)));
  }
}
main().catch((e) => { console.error(e); process.exit(1); });
