// 有据 · 头像挂件框 A/B/C 精修前后对比图生成器（一次性工具）
// 用法：node design/avatar-frame/generate_compare.mjs
// 输出：design/avatar-frame/compare-ABC.svg（三列：每列上=精修前 v1，下=精修后 v2）
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));

const NS = 'http://www.w3.org/2000/svg';
function hex2rgb(h) { return [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)]; }
function sample(stops, t) {
  if (t <= stops[0][0]) return hex2rgb(stops[0][1]);
  for (let i = 0; i < stops.length - 1; i++) {
    if (t <= stops[i + 1][0]) {
      const u = (t - stops[i][0]) / (stops[i + 1][0] - stops[i][0]);
      const a = hex2rgb(stops[i][1]), b = hex2rgb(stops[i + 1][1]);
      return [Math.round(a[0] + (b[0] - a[0]) * u), Math.round(a[1] + (b[1] - a[1]) * u), Math.round(a[2] + (b[2] - a[2]) * u)];
    }
  }
  return hex2rgb(stops[stops.length - 1][1]);
}
function rgbStr(c) { return `rgb(${c[0]},${c[1]},${c[2]})`; }
function polar(r, deg) { const a = deg * Math.PI / 180; return [r * Math.cos(a), r * Math.sin(a)]; }

function makePainter(parts) {
  return function mk(name, a, inner) { parts.push(inner === undefined ? `<${name} ${Object.entries(a).map(([k, v]) => `${k}="${v}"`).join(' ')}/>` : `<${name} ${Object.entries(a).map(([k, v]) => `${k}="${v}"`).join(' ')}>${inner}</${name}>`); };
}

// ---------- A 轨道卫星 ----------
function paintA(mk, refined) {
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const BALLS = [
    { gid: 'bal1', x: -57.19, y: 41.87, r: refined ? 7.5 : 7, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'bal2', x: 25.97, y: -40.0, r: 5.5, c1: '#2EE6D6', c2: '#0E9C8C' },
    { gid: 'bal3', x: 69.39, y: -14.47, r: refined ? 5 : 4.5, c1: '#C9B6FF', c2: '#7B5CD6' },
  ];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  mk('defs', {}, defs.join(''));
  mk('circle', { r: 52, fill: 'url(#av)' });
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.7 });
  if (refined) {
    mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.4, opacity: 0.45, 'stroke-dasharray': '1.5 8' });
    // 背景卫星（被头像遮挡）
    mk('circle', { cx: BALLS[1].x, cy: BALLS[1].y, r: 13.2, fill: BALLS[1].c1, opacity: 0.22 });
    mk('circle', { cx: BALLS[1].x, cy: BALLS[1].y, r: 5.5, fill: `url(#bal2)` });
  }
  const STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#2EE6D6'], [1, '#8A7BFF']];
  const glowLayers = refined ? [[24, 0.03], [16, 0.06], [10, 0.12]] : [[16, 0.05], [11, 0.1], [7.5, 0.16]];
  glowLayers.forEach(([gw, op]) => {
    const N = 60;
    for (let i = 0; i < N; i++) {
      const a0 = i / N * 360, a1 = (i + 1) / N * 360;
      const c = sample(STOPS, i / N);
      const p0 = polar(64, a0), p1 = polar(64, a1);
      mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A 64 64 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': gw, opacity: op });
    }
  });
  const N = 80;
  for (let i = 0; i < N; i++) {
    const a0 = i / N * 360, a1 = (i + 1) / N * 360;
    const c = sample(STOPS, (i + 0.5) / N);
    const p0 = polar(64, a0), pm = polar(64, a0 + 1.4), p1 = polar(64, a1);
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A 64 64 0 0 1 ${pm[0].toFixed(1)} ${pm[1].toFixed(1)} A 64 64 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': 7 });
  }
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 });
  // 前景两颗卫星
  [BALLS[0], BALLS[2]].forEach(b => {
    if (refined) {
      mk('circle', { cx: b.x, cy: b.y, r: (b.r * 2.4).toFixed(1), fill: b.c1, opacity: 0.2 });
      mk('circle', { cx: (b.x - b.r * 0.3).toFixed(1), cy: (b.y - b.r * 0.3).toFixed(1), r: (b.r * 0.28).toFixed(2), fill: '#FFFFFF', opacity: 0.85 });
    }
    mk('circle', { cx: b.x, cy: b.y, r: b.r, fill: `url(#${b.gid})` });
  });
  mk('path', { d: 'M 44 -58 L 46.5 -52 L 52 -49.5 L 46.5 -47 L 44 -41.5 L 41.5 -47 L 36 -49.5 L 41.5 -52 Z', fill: '#FFFFFF', opacity: 0.95 });
  mk('circle', { cx: 44, cy: -49.5, r: 1.5, fill: '#FFFFFF' });
}

// ---------- B 三环足迹 ----------
function paintB(mk, refined) {
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const ARCS = [
    { r: 84, len: refined ? 0.92 : 0.86, start: refined ? -108 : -90, c0: '#5B7FFF', c1: '#2EE6D6', cap: '#7FB5F5' },
    { r: 73, len: refined ? 0.68 : 0.72, start: -62, c0: '#8A7BFF', c1: '#FF6E8A', cap: '#C9B6FF' },
    { r: 62, len: refined ? 0.46 : 0.58, start: refined ? -28 : -62, c0: '#F0A32F', c1: '#FF5E8A', cap: '#FFD27F' },
  ];
  ARCS.forEach((a, i) => {
    defs.push(`<linearGradient id="g${i}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a.c0}"/><stop offset="1" stop-color="${a.c1}"/></linearGradient>`);
    defs.push(`<radialGradient id="cap${i}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.c0}"/></radialGradient>`);
  });
  mk('defs', {}, defs.join(''));
  if (refined) ARCS.forEach(a => mk('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: 0.13 }));
  (refined ? [[26, 0.03], [16, 0.06], [10, 0.12]] : [[16, 0.05], [10, 0.1]]).forEach(([gw, op]) => mk('circle', { r: 84, fill: 'none', stroke: '#5B7FFF', 'stroke-width': gw, opacity: op }));
  mk('circle', { r: 52, fill: 'url(#av)' });
  ARCS.forEach((a, i) => {
    const s0 = a.start, e0 = a.start + 360 * a.len;
    const p0 = polar(a.r, s0), p1 = polar(a.r, e0);
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: `url(#g${i})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    if (refined) {
      mk('circle', { cx: p1[0].toFixed(1), cy: p1[1].toFixed(1), r: 13, fill: a.cap, opacity: 0.22 });
      mk('circle', { cx: (p1[0] - 1.6).toFixed(1), cy: (p1[1] - 1.6).toFixed(1), r: 1.5, fill: '#FFFFFF', opacity: 0.85 });
    }
    mk('circle', { cx: p1[0].toFixed(1), cy: p1[1].toFixed(1), r: 5.4, fill: `url(#cap${i})` });
  });
}

// ---------- C 粒子星尘 ----------
function paintC(mk, refined) {
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const BALLS = [
    { gid: 'orb1', x: 0, y: -63, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'orb2', x: 60, y: 22, c1: '#C86DD7', c2: '#8E3BC8' },
    { gid: 'orb3', x: -58, y: 30, c1: '#F2CE72', c2: '#D9A93C' },
  ];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  mk('defs', {}, defs.join(''));
  const D_STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#C86DD7'], [1, '#F0A32F']];
  mk('circle', { r: 52, fill: 'url(#av)' });
  const n = refined ? 70 : 64;
  for (let i = 0; i < n; i++) {
    const th = (i * 137.5) % 360;
    const bottomPull = refined ? Math.pow(Math.max(0, Math.sin(th * Math.PI / 180)), 2) * 6 : 0;
    const r = 60 + ((i * 31) % 100) / 100 * 15 + bottomPull;
    const dens = Math.abs(Math.sin(th * Math.PI / 180));
    const rad = Math.pow(dens, 1.4);
    const size = 0.7 + ((i * 17) % 100) / 100 * 2.5 * (0.5 + rad);
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: size.toFixed(2), fill: rgbStr(c), opacity: (0.35 + rad * 0.5).toFixed(2) });
  }
  if (refined) {
    for (let i = 0; i < 12; i++) {
      const th = 62 + i * 4 + (i % 3) * 1.5;
      const r = 61 + ((i * 23) % 100) / 100 * 8;
      const c = sample(D_STOPS, th / 360);
      const a = th * Math.PI / 180;
      mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: (1.2 + (i % 4) * 0.5).toFixed(2), fill: rgbStr(c), opacity: 0.55 });
    }
    for (let i = 0; i < 5; i++) {
      const th = 42 + i * 9, r = 76 + i * 3.2;
      const c = sample(D_STOPS, th / 360);
      const a = th * Math.PI / 180;
      mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: Math.max(0.4, 1.4 - i * 0.18).toFixed(2), fill: rgbStr(c), opacity: Math.max(0.1, 0.5 - i * 0.08).toFixed(2) });
    }
    for (let i = 0; i < 4; i++) {
      const th = 252 + i * 10, r = 77 + i * 3;
      const c = sample(D_STOPS, th / 360);
      const a = th * Math.PI / 180;
      mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: Math.max(0.4, 1.2 - i * 0.15).toFixed(2), fill: rgbStr(c), opacity: Math.max(0.1, 0.45 - i * 0.09).toFixed(2) });
    }
    for (let i = 0; i < 14; i++) {
      const th = (i * 41) % 360, r = 55 + ((i * 19) % 10) / 10 * 2;
      const c = sample(D_STOPS, th / 360);
      const a = th * Math.PI / 180;
      mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: (0.35 + (i % 5) * 0.14).toFixed(2), fill: rgbStr(c), opacity: 0.4 });
    }
  }
  BALLS.forEach(b => {
    if (refined) {
      mk('circle', { cx: b.x, cy: b.y, r: 13.2, fill: b.c1, opacity: 0.2 });
      mk('circle', { cx: (b.x - 1.6).toFixed(1), cy: (b.y - 1.6).toFixed(1), r: 1.4, fill: '#FFFFFF', opacity: 0.85 });
    }
    mk('circle', { cx: b.x, cy: b.y, r: 5, fill: `url(#${b.gid})` });
  });
}

// ---------- 组装对比总图 ----------
const COLS = [
  { title: 'A · 轨道卫星环', paint: paintA },
  { title: 'B · 三环足迹', paint: paintB },
  { title: 'C · 粒子星尘环', paint: paintC },
];
const COLW = 230, ROWH = 250;
let inner = '';
COLS.forEach((col, idx) => {
  const cx = 15 + idx * COLW + COLW / 2;
  inner += `<text x="${cx}" y="26" text-anchor="middle" font-size="15" font-weight="600" fill="#1A1A2E" font-family="sans-serif">${col.title}</text>`;
  [['精修前', 145, false], ['精修后', 395, true]].forEach(([label, cy, refined]) => {
    inner += `<g transform="translate(${cx} ${cy})">`;
    const parts = [];
    col.paint(makePainter(parts), refined);
    inner += parts.join('\n');
    inner += `</g>`;
    inner += `<text x="${cx}" y="${cy + 105}" text-anchor="middle" font-size="13" fill="${refined ? '#1A1A2E' : '#888890'}" font-family="sans-serif">${label}</text>`;
  });
});
const svg = `<svg xmlns="${NS}" width="690" height="560" viewBox="0 0 690 560">\n<rect width="690" height="560" fill="#FFFFFF"/>\n${inner}\n</svg>\n`;
writeFileSync(join(__dirname, 'compare-ABC.svg'), svg);
console.log(`对比图已生成：${join(__dirname, 'compare-ABC.svg')}`);
