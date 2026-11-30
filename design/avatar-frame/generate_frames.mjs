// 有据 · 创始成员头像挂件框 · 三款候选设计生成器
// 用法：node design/avatar-frame/generate_frames.mjs
// 输出：design/avatar-frame/frames/*.svg（设计稿，中心粉色圆为头像占位）
// 状态：三款方向已获创始人认可（2026-11-30），细节仍待精修，非定稿。
// 实装方式：选定一款后生成「透明中心」生产版资产（去掉头像占位圆），
// 由 ProfileIdentity 以 Image 叠加在头像上层，badge 非空时渲染。
import { writeFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const __dirname = dirname(fileURLToPath(import.meta.url));
const OUT = join(__dirname, 'frames');
mkdirSync(OUT, { recursive: true });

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
function attrs(o) { return Object.entries(o).map(([k, v]) => `${k}="${v}"`).join(' '); }
function tag(name, a, inner) { return inner === undefined ? `<${name} ${attrs(a)}/>` : `<${name} ${attrs(a)}>${inner}</${name}>`; }
function wrap(id, inner) {
  return `<svg xmlns="${NS}" width="440" height="440" viewBox="-110 -110 220 220">\n<defs>\n<radialGradient id="av_${id}" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>\n</defs>\n${inner}\n</svg>\n`;
}
function avatar(mk, r) { mk('circle', { r, fill: `url(#av)` }); }
function segRing(mk, r, w, stops, glow) {
  if (glow) {
    [[16, 0.05], [11, 0.1], [7.5, 0.16]].forEach(([gw, op]) => {
      const N = 60;
      for (let i = 0; i < N; i++) {
        const a0 = i / N * 360, a1 = (i + 1) / N * 360;
        const c = sample(stops, i / N);
        const p0 = [r * Math.cos(a0 * Math.PI / 180), r * Math.sin(a0 * Math.PI / 180)];
        const p1 = [r * Math.cos(a1 * Math.PI / 180), r * Math.sin(a1 * Math.PI / 180)];
        mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${r} ${r} 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': gw, opacity: op });
      }
    });
  }
  const N = 80;
  for (let i = 0; i < N; i++) {
    const a0 = i / N * 360, a1 = (i + 1) / N * 360;
    const c = sample(stops, (i + 0.5) / N);
    const p0 = [r * Math.cos(a0 * Math.PI / 180), r * Math.sin(a0 * Math.PI / 180)];
    const pm = [r * Math.cos((a0 + 1.4) * Math.PI / 180), r * Math.sin((a0 + 1.4) * Math.PI / 180)];
    const p1 = [r * Math.cos(a1 * Math.PI / 180), r * Math.sin(a1 * Math.PI / 180)];
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${r} ${r} 0 0 1 ${pm[0].toFixed(1)} ${pm[1].toFixed(1)} A ${r} ${r} 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': w });
  }
}
function ball(mk, gid, x, y, r, c1, c2) {
  mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r, fill: `url(#${gid})` });
}
const GLOW_BASE = -14; // 三款统一的整体转势

// A · 轨道卫星环：斜椭圆轨道穿头像前后，三颗渐变卫星
function orbital() {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const BALLS = [
    { gid: 'bal1', x: -57.2, y: 41.9, r: 7, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'bal2', x: 26.0, y: -40.0, r: 5.5, c1: '#2EE6D6', c2: '#0E9C8C' },
    { gid: 'bal3', x: 55.4, y: 32.0, r: 4.5, c1: '#C9B6FF', c2: '#7B5CD6' },
  ];
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  parts.unshift(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  // 后半轨道（头像后面，远侧）
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.7 });
  const STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#2EE6D6'], [1, '#8A7BFF']];
  segRing(mk, 64, 7, STOPS, true);
  // 前半轨道（头像前面，近侧）
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 });
  BALLS.forEach(b => ball(mk, b.gid, b.x, b.y, b.r, b.c1, b.c2));
  mk('path', { d: 'M 44 -58 L 46.5 -52 L 52 -49.5 L 46.5 -47 L 44 -41.5 L 41.5 -47 L 36 -49.5 L 41.5 -52 Z', fill: '#FFFFFF', opacity: 0.95 });
  mk('circle', { cx: 44, cy: -49.5, r: 1.5, fill: '#FFFFFF' });
  return wrap('orbital', parts.join('\n'));
}

// B · 三环足迹：三段未闭合圆弧带圆头，端点小球收尾
function threeRing() {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const ARCS = [
    { r: 84, len: 0.86, mid: '#3BA0EC', cap: '#7FB5F5' },
    { r: 73, len: 0.72, mid: '#C75EA4', cap: '#C9B6FF' },
    { r: 62, len: 0.58, mid: '#F0775C', cap: '#FFD27F' },
  ];
  ARCS.forEach(a => defs.push(`<linearGradient id="g${a.r}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.mid}"/></linearGradient>`));
  parts.unshift(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  [[16, 0.05], [10, 0.1]].forEach(([gw, op]) => mk('circle', { r: 84, fill: 'none', stroke: '#5B7FFF', 'stroke-width': gw, opacity: op }));
  ARCS.forEach((a, ai) => {
    const startDeg = -90 + ai * 14;
    const endDeg = startDeg + 360 * a.len;
    const p0 = [a.r * Math.cos(startDeg * Math.PI / 180), a.r * Math.sin(startDeg * Math.PI / 180)];
    const p1 = [a.r * Math.cos(endDeg * Math.PI / 180), a.r * Math.sin(endDeg * Math.PI / 180)];
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: `url(#g${a.r})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    ball(mk, `cap${a.r}`, p1[0], p1[1], 5.2, a.cap, '#FFFFFF');
  });
  return wrap('rings3', parts.join('\n'));
}

// C · 粒子星尘环：渐变粒子沿环聚散，下密上散，三颗发光珠
function particle() {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const BALLS = [
    { gid: 'orb1', x: 0, y: -63, r: 5.5, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'orb2', x: 60, y: 22, r: 4.5, c1: '#C86DD7', c2: '#8E3BC8' },
    { gid: 'orb3', x: -58, y: 30, r: 4, c1: '#F2CE72', c2: '#D9A93C' },
  ];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  parts.unshift(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  const D_STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#C86DD7'], [1, '#F0A32F']];
  for (let i = 0; i < 64; i++) {
    const th = (i * 137.5) % 360;
    const dens = Math.abs(Math.sin(th * Math.PI / 180));
    const r = 60 + ((i * 31) % 100) / 100 * 16 + (th > 180 && th < 360 ? 4 : 0);
    const rad = Math.pow(dens, 1.4);
    const size = 0.7 + ((i * 17) % 100) / 100 * 2.4 * (0.5 + rad);
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    const x = r * Math.cos(a), y = r * Math.sin(a) * 0.97;
    mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: size.toFixed(2), fill: rgbStr(c), opacity: (0.35 + rad * 0.5).toFixed(2) });
    if (i % 9 === 0) {
      const c2 = sample(D_STOPS, (th / 360 + 0.04) % 1);
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (size * 0.5).toFixed(2), fill: rgbStr(c2), opacity: 0.9 });
    }
  }
  BALLS.forEach(b => ball(mk, b.gid, b.x, b.y, b.r, b.c1, b.c2));
  return wrap('dust', parts.join('\n'));
}

const FRAMES = [
  { id: 'orbital-satellite', svg: orbital() },
  { id: 'three-ring-traces', svg: threeRing() },
  { id: 'particle-stardust', svg: particle() },
];
FRAMES.forEach(f => writeFileSync(join(OUT, `${f.id}.svg`), f.svg));
console.log(`已生成 ${FRAMES.length} 款设计稿：`);
FRAMES.forEach(f => console.log(`  ${join(OUT, f.id + '.svg')}`));
