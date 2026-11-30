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
const FRONT = 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53';
const BACK = 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53';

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
  return `<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160" viewBox="-22 -22 44 44"><defs>`
    + `<radialGradient id="${gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></radialGradient>${FILTERS}</defs>`
    + tag('circle', { r: 20.3, fill: glowC, opacity: 0.32, filter: 'url(#b6)' })
    + tag('circle', { r: 7.5, fill: `url(#${gid})` })
    + tag('circle', { cx: -2.3, cy: -2.3, r: 2.2, fill: '#FFFFFF', opacity: 0.9 })
    + `</svg>\n`;
}

const jobs = [
  { name: 'frame_orbital_ring', svg: ringSvg, size: 660 },
  { name: 'frame_orbital_trackback', svg: backSvg, size: 660 },
  { name: 'frame_orbital_trackfront', svg: frontSvg, size: 660 },
  { name: 'frame_orbital_halo', svg: haloSvg, size: 660 },
  { name: 'frame_orbital_sat_blue', svg: satSvg('sb', '#7FB5F5', '#2E62D8', '#7FB5F5'), size: 160 },
  { name: 'frame_orbital_sat_gold', svg: satSvg('sg', '#F2CE72', '#D9A93C', '#F2CE72'), size: 160 },
];
// 清掉旧版单一 base 资产（已拆分废弃）
try { rmSync(join(MEDIA, 'frame_orbital_base.png')); console.log('已移除旧 frame_orbital_base.png'); } catch { /* 不存在则跳过 */ }
for (const j of jobs) {
  const svgPath = join(TMP, `${j.name}.svg`);
  writeFileSync(svgPath, j.svg);
  const out = join(MEDIA, `${j.name}.png`);
  execSync(`"${CHROME}" --headless=new --disable-gpu --no-sandbox --hide-scrollbars --default-background-color=00000000 --screenshot="${out}" --window-size=${j.size},${j.size} "file://${svgPath}"`, { stdio: 'pipe', timeout: 60000 });
  console.log('已生成', out);
}
