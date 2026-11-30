// App 端动效头像框资产生成（A 轨道卫星环·生命档，卫星沿斜轨公转版）
// 卫星沿倾斜椭圆星轨运动，前后遮挡靠 z 序分离：每层独立 PNG，App 端按序叠放
//   frame_orbital_ring.png     660×660 主环（核+镶边+高光+基线微光）——最底层
//   frame_orbital_trackback.png 660×660 背段轨道（被头像遮的远侧）
//   frame_orbital_trackfront.png 660×660 前段轨道（压头像的近侧）
//   frame_orbital_halo.png     660×660 强辉光层（App 端透明度呼吸）
//   frame_orbital_sat_blue.png / frame_orbital_sat_gold.png 160×160 卫星（前后各用一次）
import { writeFileSync, mkdirSync, rmSync } from 'node:fs';
import { execSync } from 'node:child_process';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const TMP = join(HERE, 'arkts-svg');
const MEDIA = '/Users/itxiaobai/HarmonyProject1/entry/src/main/resources/base/media';
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
mkdirSync(TMP, { recursive: true });

const hex = h => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const rgb = c => `rgb(${c[0]},${c[1]},${c[2]})`;
const STOPS = [[0, '#6E9BFF'], [0.32, '#00C6FB'], [0.62, '#2EE6D6'], [1, '#8A7BFF']];
const RING_R = 56.5; // 主环中心线半径（设计单位）：内缘 53，贴合头像边缘 52（留 1 单位发丝缝）
function sample(stops, t) {
  t = Math.max(0, Math.min(0.999, t));
  for (let i = 0; i < stops.length - 1; i++) {
    if (t <= stops[i + 1][0]) {
      const k = (t - stops[i][0]) / (stops[i + 1][0] - stops[i][0]);
      return mix(hex(stops[i][1]), hex(stops[i + 1][1]), k);
    }
  }
  return hex(stops[stops.length - 1][1]);
}
const polar = (r, deg) => [r * Math.cos(deg * Math.PI / 180), r * Math.sin(deg * Math.PI / 180)];
const tag = (n, a = {}, ch) => {
  let s = `<${n}`;
  for (const k in a) s += ` ${k}="${a[k]}"`;
  return ch === undefined ? `${s}/>` : `${s}>${ch}</${n}>`;
};
const FILTERS = '<filter id="b5" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="5"/></filter>'
  + '<filter id="b9" x="-90%" y="-90%" width="280%" height="280%"><feGaussianBlur stdDeviation="9"/></filter>'
  + '<filter id="b6" x="-80%" y="-80%" width="260%" height="260%"><feGaussianBlur stdDeviation="6"/></filter>';
const GA = '<linearGradient id="gA" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E9BFF"/><stop offset="0.4" stop-color="#00C6FB"/><stop offset="0.75" stop-color="#2EE6D6"/><stop offset="1" stop-color="#8A7BFF"/></linearGradient>';
const HEAD = `<svg xmlns="http://www.w3.org/2000/svg" width="660" height="660" viewBox="-110 -110 220 220"><defs>${GA}${FILTERS}</defs>`;
// 轨道椭圆 rx70 ry26（2026-11-30 用户要求收拢，原 80/30）；起点/终点 = 椭圆 θ=0/180 两端
const ORBIT_RX = 70;
const ORBIT_RY = 26;
const FRONT = 'M 63.95 -28.47 A 70 26 -24 0 1 -63.95 28.47';
const BACK = 'M 63.95 -28.47 A 70 26 -24 0 0 -63.95 28.47';

// ---- 主环层（最底）----
const ringParts = [];
ringParts.push(tag('circle', { r: RING_R, fill: 'none', stroke: 'url(#gA)', 'stroke-width': 12, filter: 'url(#b5)', opacity: 0.28 }));
let core = '';
for (let i = 0; i < 110; i++) {
  const a0 = i / 110 * 360, a1 = (i + 1) / 110 * 360;
  const q0 = polar(RING_R, a0), q1 = polar(RING_R, a1);
  core += tag('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: rgb(sample(STOPS, (i + 0.5) / 110)), 'stroke-width': 7 });
}
ringParts.push(core);
ringParts.push(tag('circle', { r: RING_R - 3.7, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.28 }));
ringParts.push(tag('circle', { r: RING_R + 3.7, fill: 'none', stroke: '#9FBFFF', 'stroke-width': 0.7, opacity: 0.3 }));
const h0 = polar(RING_R, -12), h1 = polar(RING_R, -96), h2 = polar(RING_R, 28), h3 = polar(RING_R, 118);
ringParts.push(tag('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.6, opacity: 0.5, 'stroke-linecap': 'round' }));
ringParts.push(tag('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.6, opacity: 0.16, 'stroke-linecap': 'round' }));
const ringSvg = `${HEAD}${ringParts.join('')}</svg>\n`;

// ---- 背段轨道（远侧，画在头像下层）----
const backSvg = `${HEAD}`
  + tag('g', { filter: 'url(#b5)', opacity: 0.16 }, tag('path', { d: BACK, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 }))
  + tag('path', { d: BACK, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.55 })
  + tag('path', { d: BACK, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.32, 'stroke-dasharray': '1.5 9' })
  + `</svg>\n`;

// ---- 前段轨道（近侧，压在头像上层）----
const frontSvg = `${HEAD}`
  + tag('g', { filter: 'url(#b5)', opacity: 0.2 }, tag('path', { d: FRONT, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 }))
  + tag('path', { d: FRONT, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 })
  + tag('path', { d: FRONT, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-dasharray': '1.5 9' })
  + `</svg>\n`;

// ---- 呼吸辉光层 ----
const haloSvg = `${HEAD}`
  + tag('circle', { r: RING_R, fill: 'none', stroke: 'url(#gA)', 'stroke-width': 15, filter: 'url(#b9)', opacity: 0.55 })
  + tag('circle', { r: RING_R, fill: 'none', stroke: 'url(#gA)', 'stroke-width': 9, filter: 'url(#b5)', opacity: 0.6 })
  + `</svg>\n`;

// ---- 卫星小图（画布中心即球心，App 端按轨道角做椭圆位移）----
function satSvg(gid, c1, c2, glowC) {
  // 光晕改用径向渐变并在 r=26 处收敛到 0 透明（旧版 feGaussianBlur 光晕延伸到方形画布边缘
  // 被硬裁，真机表现为「矩形光晕」）；viewBox 扩到 56 给光晕留边距，球仍为 r7.5。
  return `<svg xmlns="http://www.w3.org/2000/svg" width="200" height="200" viewBox="-28 -28 56 56"><defs>`
    + `<radialGradient id="${gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></radialGradient>`
    + `<radialGradient id="${gid}glow" cx="0.5" cy="0.5" r="0.5">`
    + `<stop offset="0" stop-color="${glowC}" stop-opacity="0.32"/>`
    + `<stop offset="0.55" stop-color="${glowC}" stop-opacity="0.16"/>`
    + `<stop offset="1" stop-color="${glowC}" stop-opacity="0"/>`
    + `</radialGradient></defs>`
    + tag('circle', { r: 26, fill: `url(#${gid}glow)` })
    + tag('circle', { r: 7.5, fill: `url(#${gid})` })
    + tag('circle', { cx: -2.3, cy: -2.3, r: 2.2, fill: '#FFFFFF', opacity: 0.9 })
    + `</svg>\n`;
}

const jobs = [
  { name: 'frame_orbital_ring', svg: ringSvg, size: 660 },
  { name: 'frame_orbital_trackback', svg: backSvg, size: 660 },
  { name: 'frame_orbital_trackfront', svg: frontSvg, size: 660 },
  { name: 'frame_orbital_halo', svg: haloSvg, size: 660 },
  { name: 'frame_orbital_sat_blue', svg: satSvg('sb', '#7FB5F5', '#2E62D8', '#7FB5F5'), size: 200 },
  { name: 'frame_orbital_sat_gold', svg: satSvg('sg', '#F2CE72', '#D9A93C', '#F2CE72'), size: 200 },
];

// ---- 款式缩略图（更换头像框半页面卡片）：orbital/traces/stardust 三款，中性「据」字头像占位 ----
const AVN = '<radialGradient id="avn" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#3E8BFF"/><stop offset="1" stop-color="#0A62D8"/></radialGradient>'
  + '<radialGradient id="tb" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#7FB5F5"/><stop offset="1" stop-color="#2E62D8"/></radialGradient>'
  + '<filter id="b5" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="5"/></filter>'
  + '<filter id="b9" x="-90%" y="-90%" width="280%" height="280%"><feGaussianBlur stdDeviation="9"/></filter>';
const GA2 = '<linearGradient id="gA2" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E9BFF"/><stop offset="0.4" stop-color="#00C6FB"/><stop offset="0.75" stop-color="#2EE6D6"/><stop offset="1" stop-color="#8A7BFF"/></linearGradient>';
const HEAD2 = `<svg xmlns="http://www.w3.org/2000/svg" width="360" height="360" viewBox="-110 -110 220 220"><defs>${AVN}${GA2}${FILTERS}</defs>`;
const avatarNeutral = tag('circle', { r: 52, fill: 'url(#avn)' })
  + `<text x="0" y="2" text-anchor="middle" dominant-baseline="central" font-family="STSongti-SC, Songti SC, serif" font-size="46" font-weight="700" fill="#FFFFFF">据</text>`;

// orbital 缩略：贴合主环 + 斜轨 + 双卫星静态
function thumbOrbital() {
  const el = [];
  el.push(tag('circle', { r: RING_R, fill: 'none', stroke: 'url(#gA2)', 'stroke-width': 12, filter: 'url(#b5)', opacity: 0.28 }));
  let core = '';
  for (let i = 0; i < 110; i++) {
    const a0 = i / 110 * 360, a1 = (i + 1) / 110 * 360;
    const q0 = polar(RING_R, a0), q1 = polar(RING_R, a1);
    core += tag('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: rgb(sample(STOPS, (i + 0.5) / 110)), 'stroke-width': 7 });
  }
  el.push(core);
  el.push(tag('circle', { r: RING_R - 3.7, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.28 }));
  el.push(tag('circle', { r: RING_R + 3.7, fill: 'none', stroke: '#9FBFFF', 'stroke-width': 0.7, opacity: 0.3 }));
  const h0 = polar(RING_R, -12), h1 = polar(RING_R, -96), h2 = polar(RING_R, 28), h3 = polar(RING_R, 118);
  el.push(tag('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.6, opacity: 0.5, 'stroke-linecap': 'round' }));
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.55 }));
  el.push(avatarNeutral);
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 }));
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-dasharray': '1.5 9' }));
  el.push(tag('circle', { r: RING_R, fill: 'none', stroke: 'url(#gA2)', 'stroke-width': 15, filter: 'url(#b9)', opacity: 0.4 }));
  const s0 = [73.08 * Math.cos(Math.PI / 3) + 12.2 * Math.sin(Math.PI / 3), -32.54 * Math.cos(Math.PI / 3) + 27.4 * Math.sin(Math.PI / 3)];
  el.push(tag('g', { transform: `translate(${s0[0].toFixed(1)} ${s0[1].toFixed(1)})` },
    tag('circle', { r: 20, fill: '#7FB5F5', opacity: 0.32, filter: 'url(#b9)' })
    + tag('circle', { r: 7.5, fill: 'url(#tb)' })
    + tag('circle', { cx: -2.3, cy: -2.3, r: 2.2, fill: '#FFFFFF', opacity: 0.9 })));
  return `${HEAD2}${el.join('')}</svg>\n`;
}

// traces 缩略（B 三环足迹）：三段渐变弧 + 轨迹暗环 + 端点珠
function thumbTraces() {
  const ARCS = [
    { r: 84, len: 0.92, start: -108, c0: '#6E9BFF', c1: '#2EE6D6', cap: '#7FB5F5' },
    { r: 73, len: 0.68, start: -62, c0: '#8A7BFF', c1: '#FF6E8A', cap: '#C9B6FF' },
    { r: 62, len: 0.46, start: -28, c0: '#F0A32F', c1: '#FF5E8A', cap: '#FFD27F' },
  ];
  const defs = [];
  ARCS.forEach((a, i) => {
    defs.push(`<linearGradient id="tg${i}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a.c0}"/><stop offset="1" stop-color="${a.c1}"/></linearGradient>`);
    defs.push(`<radialGradient id="tc${i}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#FFFFFF"/><stop offset="0.5" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.c0}"/></radialGradient>`);
  });
  const el = [];
  ARCS.forEach(a => el.push(tag('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: 0.1 })));
  el.push(avatarNeutral);
  ARCS.forEach((a, i) => {
    const start = a.start, end = start + 360 * a.len;
    const P0 = polar(a.r, start), P1 = polar(a.r, end);
    const laf = a.len > 0.5 ? 1 : 0;
    const d = `M ${P0[0].toFixed(1)} ${P0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${laf} 1 ${P1[0].toFixed(1)} ${P1[1].toFixed(1)}`;
    el.push(tag('path', { d, fill: 'none', stroke: a.c0, 'stroke-width': 20, filter: 'url(#b9)', opacity: 0.3, 'stroke-linecap': 'round' }));
    el.push(tag('path', { d, fill: 'none', stroke: a.c0, 'stroke-width': 11, filter: 'url(#b5)', opacity: 0.42, 'stroke-linecap': 'round' }));
    el.push(tag('path', { d, fill: 'none', stroke: `url(#tg${i})`, 'stroke-width': 8, 'stroke-linecap': 'round' }));
    el.push(tag('circle', { cx: P1[0].toFixed(1), cy: P1[1].toFixed(1), r: 13, fill: a.cap, opacity: 0.3, filter: 'url(#b9)' }));
    el.push(tag('circle', { cx: P1[0].toFixed(1), cy: P1[1].toFixed(1), r: 5, fill: `url(#tc${i})` }));
    el.push(tag('circle', { cx: (P1[0] - 1.5).toFixed(1), cy: (P1[1] - 1.5).toFixed(1), r: 1.4, fill: '#FFFFFF', opacity: 0.9 }));
  });
  return `<svg xmlns="http://www.w3.org/2000/svg" width="360" height="360" viewBox="-110 -110 220 220"><defs>${AVN}${FILTERS}${defs.join('')}</defs>${el.join('')}</svg>\n`;
}

// stardust 缩略（C 粒子星尘）：粒子环 + 三珠 + 星云衬底
function thumbStardust() {
  const el = [];
  el.push(tag('ellipse', { cx: 0, cy: -28, rx: 56, ry: 24, fill: '#4C8DF0', opacity: 0.13, filter: 'url(#b9)' }));
  el.push(tag('ellipse', { cx: -36, cy: 24, rx: 46, ry: 22, fill: '#7B5CE0', opacity: 0.11, filter: 'url(#b9)' }));
  el.push(tag('ellipse', { cx: 32, cy: 30, rx: 48, ry: 20, fill: '#2EC8D6', opacity: 0.1, filter: 'url(#b9)' }));
  el.push(avatarNeutral);
  for (let i = 0; i < 84; i++) {
    const th = (i * 137.5) % 360;
    const rad0 = th * Math.PI / 180;
    const bottomPull = Math.pow(Math.max(0, Math.sin(rad0)), 2) * 6;
    const r = 60 + ((i * 31) % 100) / 100 * 13 + bottomPull;
    const rad = Math.pow(Math.abs(Math.sin(rad0)), 1.4);
    const size = 0.7 + ((i * 17) % 100) / 100 * 1.6 * (0.5 + rad);
    el.push(tag('circle', { cx: (r * Math.cos(rad0)).toFixed(1), cy: (r * Math.sin(rad0) * 0.97).toFixed(1), r: size.toFixed(2), fill: rgb(sample(STOPS, th / 360)), opacity: (0.45 + rad * 0.5).toFixed(2) }));
  }
  const BALLS = [[-90, 63, 5.5, '#7FB5F5', '#2E62D8'], [20, 63.8, 4.8, '#C86DD7', '#8E3BC8'], [153, 65.4, 4.4, '#F2CE72', '#D9A93C']];
  BALLS.forEach(([th, dist, r, c1, c2]) => {
    const x = dist * Math.cos(th * Math.PI / 180), y = dist * Math.sin(th * Math.PI / 180);
    el.push(tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * 2.8).toFixed(1), fill: c1, opacity: 0.32, filter: 'url(#b9)' }));
    el.push(tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r, fill: c1 }));
    el.push(tag('circle', { cx: (x - r * 0.3).toFixed(1), cy: (y - r * 0.3).toFixed(1), r: (r * 0.3).toFixed(2), fill: '#FFFFFF', opacity: 0.9 }));
  });
  return `${HEAD2}${el.join('')}</svg>\n`;
}

jobs.push(
  { name: 'frame_thumb_orbital', svg: thumbOrbital(), size: 360 },
  { name: 'frame_thumb_traces', svg: thumbTraces(), size: 360 },
  { name: 'frame_thumb_stardust', svg: thumbStardust(), size: 360 },
);
// 清掉旧版单一 base 资产（已拆分废弃）
try { rmSync(join(MEDIA, 'frame_orbital_base.png')); console.log('已移除旧 frame_orbital_base.png'); } catch { /* 不存在则跳过 */ }
for (const j of jobs) {
  const svgPath = join(TMP, `${j.name}.svg`);
  writeFileSync(svgPath, j.svg);
  const out = join(MEDIA, `${j.name}.png`);
  execSync(`"${CHROME}" --headless=new --disable-gpu --no-sandbox --hide-scrollbars --default-background-color=00000000 --screenshot="${out}" --window-size=${j.size},${j.size} "file://${svgPath}"`, { stdio: 'pipe', timeout: 60000 });
  console.log('已生成', out);
}
