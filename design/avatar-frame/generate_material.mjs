// 有据 · 头像挂件框 · 材质版（v8）生成器
// 用法：node design/avatar-frame/generate_material.mjs
// 输出：design/avatar-frame/render/*.svg（含高斯模糊滤镜的材质版）
//       design/avatar-frame/render/compare-material.svg（上一版 v7 vs 材质版 对比）
// 材质版解锁：真·高斯模糊辉光、柔光管面高光、光斑景深 —— 需要 Chrome headless 渲染成 PNG 后进 App
// （SVG 滤镜在 ArkUI 端支持不确定，PNG 资产 100% 保真；App 端 Image 用法与 SVG 完全一致）
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const OUT = join(__dirname, 'render');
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
function polar(r, deg) { const a = deg * Math.PI / 180; return [r * Math.cos(a), r * Math.sin(a)]; }
function attrs(o) { return Object.entries(o).map(([k, v]) => `${k}="${v}"`).join(' '); }
function tag(name, a, inner) { return inner === undefined ? `<${name} ${attrs(a)}/>` : `<${name} ${attrs(a)}>${inner}</${name}>`; }

const FILTERS = '<filter id="b1" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="1.2"/></filter>'
  + '<filter id="b3" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="3"/></filter>'
  + '<filter id="b6" x="-80%" y="-80%" width="260%" height="260%"><feGaussianBlur stdDeviation="4.5"/></filter>'
  + '<filter id="b11" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="8"/></filter>';
const AVGRAD = '<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>';
const STOPS = [[0, '#6E9BFF'], [0.3, '#00C6FB'], [0.6, '#45F0DC'], [1, '#9B8CFF']];

function wrap(id, inner) {
  return `<svg xmlns="${NS}" width="880" height="880" viewBox="-110 -110 220 220">\n<defs>${AVGRAD}${FILTERS}</defs>\n${inner}\n</svg>\n`;
}
function avatar(mk, r) { mk('circle', { r, fill: 'url(#av)' }); }

// 段式渐变环（支持分组滤镜做辉光）
function segRingGroup(mk, r, w, glowPasses) {
  const N = 140;
  const segs = [];
  for (let i = 0; i < N; i++) {
    const a0 = i / N * 360, a1 = (i + 1) / N * 360;
    const c = sample(STOPS, (i + 0.5) / N);
    const p0 = polar(r, a0), pm = polar(r, a0 + 1.2), p1 = polar(r, a1);
    segs.push(tag('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${r} ${r} 0 0 1 ${pm[0].toFixed(1)} ${pm[1].toFixed(1)} A ${r} ${r} 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': w }));
  }
  // 辉光通道：宽环 + 模糊（从弱到强叠加）
  glowPasses.forEach(g => {
    mk('g', { filter: `url(#${g.f})`, opacity: g.op }, segs.map(s => s.replace(`stroke-width="${w}"`, `stroke-width="${g.w}"`)).join(''));
  });
  mk('g', {}, segs.join(''));
}
// 发光球：彗尾辉光（模糊）+ 球体 + 高光
function orbMaterial(mk, gid, x, y, r, c1, c2) {
  mk('circle', { cx: x, cy: y, r: (r * 3.4).toFixed(1), fill: c1, opacity: 0.22, filter: 'url(#b11)' });
  mk('circle', { cx: x, cy: y, r: (r * 2).toFixed(1), fill: c1, opacity: 0.4, filter: 'url(#b6)' });
  mk('circle', { cx: x, cy: y, r, fill: `url(#${gid})` });
  mk('circle', { cx: (x - r * 0.3).toFixed(1), cy: (y - r * 0.3).toFixed(1), r: (r * 0.26).toFixed(1), fill: '#FFFFFF', opacity: 0.9, filter: 'url(#b1)' });
}
function ballGrad(defs, gid, c1, c2) {
  defs.push(`<radialGradient id="${gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></radialGradient>`);
}

// A · 轨道卫星（材质版）
function orbitalMaterial() {
  const parts = [];
  const mk = (n, a, inner) => parts.push(tag(n, a, inner));
  const defs = [AVGRAD, FILTERS];
  const BALLS = [
    { gid: 'bal1', x: -57.19, y: 41.87, r: 7.5, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'bal2', x: 69.9, y: -36.8, r: 5.5, c1: '#2EE6D6', c2: '#0E9C8C' },
    { gid: 'bal3', x: 69.39, y: -14.47, r: 5, c1: '#C9B6FF', c2: '#7B5CD6' },
  ];
  BALLS.forEach(b => ballGrad(defs, b.gid, b.c1, b.c2));
  parts.push(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  // 后轨道 + 辉光
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 3, opacity: 0.5, filter: 'url(#b3)' });
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.4, opacity: 0.75 });
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2, opacity: 0.5, 'stroke-dasharray': '1.2 6.5' });
  // 背景卫星（轨道右上可见段）
  orbMaterial(mk, 'bal2', BALLS[1].x, BALLS[1].y, BALLS[1].r, BALLS[1].c1, BALLS[1].c2);
  // 主环：宽辉光 → 中辉光 → 锐利主体（v8.1 辉光收敛）
  segRingGroup(mk, 64, 7, [
    { w: 15, f: 'b11', op: 0.14 },
    { w: 11, f: 'b6', op: 0.32 },
  ]);
  // 管面高光：柔光 + 锐光
  const h0 = polar(66, -10), h1 = polar(66, -100);
  mk('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A 66 66 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 4, opacity: 0.5, filter: 'url(#b3)' });
  mk('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A 66 66 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.5, opacity: 0.55 });
  const h2 = polar(66, 30), h3 = polar(66, 120);
  mk('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A 66 66 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2, opacity: 0.16, filter: 'url(#b3)' });
  // 镶边
  mk('circle', { r: 60.4, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.35 });
  mk('circle', { r: 67.6, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 0.6, opacity: 0.4 });
  // 前轨道 + 辉光
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 3, opacity: 0.55, filter: 'url(#b3)' });
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.9 });
  // 前景卫星
  orbMaterial(mk, 'bal1', BALLS[0].x, BALLS[0].y, BALLS[0].r, BALLS[0].c1, BALLS[0].c2);
  orbMaterial(mk, 'bal3', BALLS[2].x, BALLS[2].y, BALLS[2].r, BALLS[2].c1, BALLS[2].c2);
  mk('path', { d: 'M 44 -58 L 46.5 -52 L 52 -49.5 L 46.5 -47 L 44 -41.5 L 41.5 -47 L 36 -49.5 L 41.5 -52 Z', fill: '#FFFFFF', opacity: 0.95 });
  mk('circle', { cx: 44, cy: -49.5, r: 1.5, fill: '#FFFFFF' });
  // 环外微尘（柔）
  [[15, 71.5, 0.8], [75, 71, 0.7], [205, 72, 0.8], [300, 71.5, 0.7]].forEach(d => {
    const a = d[0] * Math.PI / 180;
    mk('circle', { cx: (d[1] * Math.cos(a)).toFixed(1), cy: (d[1] * Math.sin(a)).toFixed(1), r: d[2], fill: '#8FB6F8', opacity: 0.4, filter: 'url(#b1)' });
  });
  return wrap('orbitalM', parts.join('\n'));
}

// B · 三环足迹（材质版）：霓虹管
function threeRingMaterial() {
  const parts = [];
  const mk = (n, a, inner) => parts.push(tag(n, a, inner));
  const defs = [AVGRAD, FILTERS];
  const ARCS = [
    { r: 84, len: 0.92, start: -108, c0: '#6E9BFF', c1: '#2EE6D6', cap: '#8FC4FF' },
    { r: 73, len: 0.68, start: -62, c0: '#9B8CFF', c1: '#FF7E96', cap: '#C9B6FF' },
    { r: 62, len: 0.46, start: -28, c0: '#FFB340', c1: '#FF6E96', cap: '#FFD27F' },
  ];
  ARCS.forEach(a => ballGrad(defs, `cap${a.r}`, a.cap, a.c0));
  parts.push(`<defs>${defs.join('')}</defs>`);
  // 轨迹暗环
  ARCS.forEach(a => mk('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: 0.1 }));
  mk('circle', { r: 52, fill: 'url(#av)' });
  ARCS.forEach((a, ai) => {
    const s0 = a.start * Math.PI / 180, e0 = (a.start + 360 * a.len) * Math.PI / 180;
    const p0 = [a.r * Math.cos(s0), a.r * Math.sin(s0)];
    const p1 = [a.r * Math.cos(e0), a.r * Math.sin(e0)];
    const large = a.len > 0.5 ? 1 : 0;
    const arcD = `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${large} 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`;
    // 霓虹辉光：宽模糊 → 中模糊 → 锐利管体（v8.1 收敛）
    mk('g', { filter: 'url(#b11)', opacity: 0.12 }, tag('path', { d: arcD, fill: 'none', stroke: a.c0, 'stroke-width': 16, 'stroke-linecap': 'round' }));
    mk('g', { filter: 'url(#b6)', opacity: 0.3 }, tag('path', { d: arcD, fill: 'none', stroke: a.c0, 'stroke-width': 10, 'stroke-linecap': 'round' }));
    mk('path', { d: arcD, fill: 'none', stroke: `url(#cap${a.r})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    // 管面高光
    const hi0 = a.start + 6, hi1 = a.start + 360 * a.len - 6;
    const hr = a.r - 2.4;
    const q0 = polar(hr, hi0), q1 = polar(hr, hi1);
    mk('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${hr} ${hr} 0 ${large} 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2, opacity: 0.5, 'stroke-linecap': 'round', filter: 'url(#b1)' });
    // 端点能量珠
    orbMaterial(mk, `cap${a.r}`, p1[0], p1[1], 5, a.cap, a.c0);
  });
  return wrap('threeRingM', parts.join('\n'));
}

// C · 粒子星尘（材质版）：真星云 + 粒子辉光
function particleMaterial() {
  const parts = [];
  const mk = (n, a, inner) => parts.push(tag(n, a, inner));
  const defs = [AVGRAD, FILTERS];
  const BALLS = [
    { gid: 'orb1', x: 0, y: -63, r: 5, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'orb2', x: 60, y: 22, r: 4.2, c1: '#C86DD7', c2: '#8E3BC8' },
    { gid: 'orb3', x: -58, y: 30, r: 3.8, c1: '#F2CE72', c2: '#D9A93C' },
  ];
  BALLS.forEach(b => ballGrad(defs, b.gid, b.c1, b.c2));
  // 主打粒子珠光渐变（预生成到主 defs，避免后置引用失效）
  [['hj0', '#498EFF'], ['hj1', '#B476DB'], ['hj2', '#E49360']].forEach(([gid, c]) => defs.push(`<radialGradient id="${gid}" cx="0.35" cy="0.3" r="0.8"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.9"/><stop offset="0.55" stop-color="${c}"/><stop offset="1" stop-color="${c}"/></radialGradient>`));
  parts.push(`<defs>${defs.join('')}</defs>`);
  // 真星云：三团模糊色斑
  mk('ellipse', { cx: 8, cy: 38, rx: 34, ry: 16, transform: 'rotate(-18 8 38)', fill: '#4C8DF0', opacity: 0.28, filter: 'url(#b11)' });
  mk('ellipse', { cx: -42, cy: -30, rx: 26, ry: 13, transform: 'rotate(30 -42 -30)', fill: '#9B8CFF', opacity: 0.2, filter: 'url(#b11)' });
  mk('ellipse', { cx: 48, cy: -44, rx: 22, ry: 11, transform: 'rotate(-40 48 -44)', fill: '#2EC4D6', opacity: 0.16, filter: 'url(#b11)' });
  mk('circle', { r: 52, fill: 'url(#av)' });
  const D_STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#C86DD7'], [1, '#F0A32F']];
  const bigs = [];
  for (let i = 0; i < 84; i++) {
    const th = (i * 137.5) % 360;
    const bottomPull = Math.pow(Math.max(0, Math.sin(th * Math.PI / 180)), 2) * 6;
    const r = 60 + ((i * 31) % 100) / 100 * 15 + bottomPull;
    const dens = Math.abs(Math.sin(th * Math.PI / 180));
    const rad = Math.pow(dens, 1.4);
    const size = 0.7 + ((i * 17) % 100) / 100 * 1.6 * (0.5 + rad);
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    const x = r * Math.cos(a), y = r * Math.sin(a) * 0.97;
    if (size > 1.9) bigs.push([x, y, size, rgbStr(c)]);
    mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: size.toFixed(2), fill: rgbStr(c), opacity: (0.45 + rad * 0.45).toFixed(2) });
  }
  // 底部聚簇
  for (let i = 0; i < 14; i++) {
    const th = 62 + i * 4 + (i % 3) * 1.5;
    const r = 61 + ((i * 23) % 100) / 100 * 8;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: (1.2 + (i % 4) * 0.5).toFixed(2), fill: rgbStr(c), opacity: 0.6 });
  }
  // 大粒子辉光（模糊副本，v8.1 收敛）
  const bloom = bigs.map(b => tag('circle', { cx: b[0].toFixed(1), cy: b[1].toFixed(1), r: (b[2] * 2.6).toFixed(1), fill: b[3], opacity: 0.16 })).join('');
  mk('g', { filter: 'url(#b3)', opacity: 0.75 }, bloom);
  // 主打粒子（珠光体 + 辉光）
  [[38, 3.5], [205, 3.2], [318, 3.4]].forEach((hd, hi) => {
    const a = hd[0] * Math.PI / 180;
    const c1 = rgbStr(sample(D_STOPS, hd[0] / 360));
    const c2 = sample(D_STOPS, hd[0] / 360);
    const hx = 63 * Math.cos(a), hy = 63 * Math.sin(a) * 0.97;
    mk('circle', { cx: hx.toFixed(1), cy: hy.toFixed(1), r: (hd[1] * 2.4).toFixed(1), fill: c1, opacity: 0.22, filter: 'url(#b6)' });
    mk('circle', { cx: hx.toFixed(1), cy: hy.toFixed(1), r: hd[1], fill: `url(#hj${hi % 3})`, stroke: '#062E6E', 'stroke-width': 0.6 });
  });
  // 三颗发光珠
  BALLS.forEach(b => orbMaterial(mk, b.gid, b.x, b.y, b.r, b.c1, b.c2));
  // 白闪点 + 微十字
  [[350, 66], [80, 65], [262, 63], [155, 66], [290, 66], [120, 64]].forEach((sp, si) => {
    const a = sp[0] * Math.PI / 180;
    const x = sp[1] * Math.cos(a), y = sp[1] * Math.sin(a) * 0.97;
    mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: 0.9, fill: '#FFFFFF', opacity: 0.85 });
    if (si % 3 === 0) mk('path', { d: `M ${x.toFixed(1)} ${(y - 3.5).toFixed(1)} L ${x.toFixed(1)} ${(y + 3.5).toFixed(1)} M ${(x - 3.5).toFixed(1)} ${y.toFixed(1)} L ${(x + 3.5).toFixed(1)} ${y.toFixed(1)}`, stroke: '#FFFFFF', 'stroke-width': 0.5, opacity: 0.45, fill: 'none' });
  });
  // 环外逸散
  for (let i = 0; i < 5; i++) {
    const th = 42 + i * 9, r = 76 + i * 3.2;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: Math.max(0.4, 1.4 - i * 0.18).toFixed(2), fill: rgbStr(c), opacity: Math.max(0.1, 0.5 - i * 0.08).toFixed(2), filter: 'url(#b1)' });
  }
  return wrap('particleM', parts.join('\n'));
}

// 上一版（v7 平涂无滤镜）用于对比列
function threeRingPlain() {
  const parts = [];
  const mk = (n, a, inner) => parts.push(tag(n, a, inner));
  const defs = [AVGRAD];
  const ARCS = [
    { r: 84, len: 0.92, start: -108, c0: '#6E9BFF', c1: '#2EE6D6', cap: '#8FC4FF' },
    { r: 73, len: 0.68, start: -62, c0: '#9B8CFF', c1: '#FF7E96', cap: '#C9B6FF' },
    { r: 62, len: 0.46, start: -28, c0: '#FFB340', c1: '#FF6E96', cap: '#FFD27F' },
  ];
  ARCS.forEach(a => defs.push(`<linearGradient id="pg${a.r}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a.c0}"/><stop offset="1" stop-color="${a.c1}"/></linearGradient>`));
  ARCS.forEach(a => defs.push(`<radialGradient id="pcap${a.r}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.c0}"/></radialGradient>`));
  parts.push(`<defs>${defs.join('')}</defs>`);
  ARCS.forEach(a => mk('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: 0.1 }));
  mk('circle', { r: 52, fill: 'url(#av_plain)' });
  ARCS.forEach(a => {
    const s0 = a.start * Math.PI / 180, e0 = (a.start + 360 * a.len) * Math.PI / 180;
    const p0 = [a.r * Math.cos(s0), a.r * Math.sin(s0)];
    const p1 = [a.r * Math.cos(e0), a.r * Math.sin(e0)];
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: `url(#pg${a.r})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    mk('path', { d: `M ${(a.r - 2.4) * Math.cos((a.start + 6) * Math.PI / 180)} ${(a.r - 2.4) * Math.sin((a.start + 6) * Math.PI / 180)} A ${a.r - 2.4} ${a.r - 2.4} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${(a.r - 2.4) * Math.cos((a.start + 360 * a.len - 6) * Math.PI / 180)} ${(a.r - 2.4) * Math.sin((a.start + 360 * a.len - 6) * Math.PI / 180)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-linecap': 'round' });
    mk('circle', { cx: p1[0].toFixed(1), cy: p1[1].toFixed(1), r: 5, fill: `url(#pcap${a.r})` });
  });
  return wrap('threeRingPlain', parts.join('\n'));
}

// 对比图：B 三环 上一版 vs 材质版（质变最直观的款式）
function compareMaterial() {
  const col = (x0, title, svgInner, label, labelColor) => {
    let s = `<text x="${x0 + 115}" y="24" text-anchor="middle" font-size="15" font-weight="600" fill="#1A1A2E" font-family="sans-serif">${title}</text>`;
    s += `<svg x="${x0 + 5}" y="36" width="220" height="220" viewBox="-110 -110 220 220">${svgInner}</svg>`;
    s += `<text x="${x0 + 115}" y="276" text-anchor="middle" font-size="13" fill="${labelColor}" font-family="sans-serif">${label}</text>`;
    return s;
  };
  let inner = '';
  inner += col(0, 'B · 三环足迹', threeRingPlain().replace(/^<svg[^>]*>|<\/svg>\n?$/g, ''), '上一版（无模糊）', '#888890');
  inner += col(230, 'B · 三环足迹', threeRingMaterial().replace(/^<svg[^>]*>|<\/svg>\n?$/g, ''), '材质版（真模糊辉光）', '#1A1A2E');
  return `<svg xmlns="${NS}" width="940" height="580" viewBox="0 0 470 290">\n<rect width="940" height="580" fill="#FFFFFF"/>\n${inner}\n</svg>\n`;
}

writeFileSync(join(OUT, 'orbital-satellite.svg'), orbitalMaterial());
writeFileSync(join(OUT, 'three-ring-traces.svg'), threeRingMaterial());
writeFileSync(join(OUT, 'particle-stardust.svg'), particleMaterial());
writeFileSync(join(OUT, 'compare-material.svg'), compareMaterial());
console.log('材质版已生成：');
console.log(`  ${join(OUT, 'orbital-satellite.svg')}`);
console.log(`  ${join(OUT, 'three-ring-traces.svg')}`);
console.log(`  ${join(OUT, 'particle-stardust.svg')}`);
console.log(`  ${join(OUT, 'compare-material.svg')}`);
