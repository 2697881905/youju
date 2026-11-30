// 有据 · 创始成员头像挂件框 · 三款候选设计生成器（精修版 v2）
// 用法：node design/avatar-frame/generate_frames.mjs
// 输出：design/avatar-frame/frames/*.svg（设计稿，中心粉色圆为头像占位）
// 状态：A/B/C 三款方向已获创始人认可（2026-11-30），本次为精修版，仍待创始人验收后才实装。
// 实装方式：选定一款后生成「透明中心」生产版资产（去掉头像占位圆），
// 由 ProfileIdentity 以 Image 叠加在头像上层，badge 非空时渲染。
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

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
function polar(r, deg) { const a = deg * Math.PI / 180; return [r * Math.cos(a), r * Math.sin(a)]; }
function attrs(o) { return Object.entries(o).map(([k, v]) => `${k}="${v}"`).join(' '); }
function tag(name, a, inner) { return inner === undefined ? `<${name} ${attrs(a)}/>` : `<${name} ${attrs(a)}>${inner}</${name}>`; }
function wrap(id, inner) {
  return `<svg xmlns="${NS}" width="440" height="440" viewBox="-110 -110 220 220">\n<defs>\n<radialGradient id="av_${id}" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>\n</defs>\n${inner}\n</svg>\n`;
}
function avatar(mk, r) { mk('circle', { r, fill: `url(#av)` }); }
function segRing(mk, r, w, stops, glow, n) {
  if (glow) {
    [[24, 0.03], [16, 0.06], [10, 0.12]].forEach(([gw, op]) => {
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
  const N = n || 110;
  for (let i = 0; i < N; i++) {
    const a0 = i / N * 360, a1 = (i + 1) / N * 360;
    const c = sample(stops, (i + 0.5) / N);
    const p0 = [r * Math.cos(a0 * Math.PI / 180), r * Math.sin(a0 * Math.PI / 180)];
    const pm = [r * Math.cos((a0 + 1.2) * Math.PI / 180), r * Math.sin((a0 + 1.2) * Math.PI / 180)];
    const p1 = [r * Math.cos(a1 * Math.PI / 180), r * Math.sin(a1 * Math.PI / 180)];
    mk('path', { d: `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${r} ${r} 0 0 1 ${pm[0].toFixed(1)} ${pm[1].toFixed(1)} A ${r} ${r} 0 0 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`, fill: 'none', stroke: rgbStr(c), 'stroke-width': w });
  }
}
// 卫星/发光珠：光晕（v3 平涂 → v4 径向渐隐 → v6 双层辉光核）+ 球体 + 高光点
function orb(mk, gid, x, y, r, c1, c2, glowOp, v) {
  if (glowOp !== undefined) {
    const eff = glowOp * (v >= 7 ? 1.6 : 1);
    const hid = gid + 'halo';
    if (v >= 6) {
      mk('defs', {}, `<radialGradient id="${hid}" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="${c1}" stop-opacity="${Math.min(0.6, eff * 2.2).toFixed(2)}"/><stop offset="0.42" stop-color="${c1}" stop-opacity="${eff.toFixed(2)}"/><stop offset="1" stop-color="${c1}" stop-opacity="0"/></radialGradient>`);
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * (v >= 7 ? 3.2 : 2.6)).toFixed(1), fill: `url(#${hid})` });
    } else if (v >= 4) {
      mk('defs', {}, `<radialGradient id="${hid}" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="${c1}" stop-opacity="${eff.toFixed(2)}"/><stop offset="1" stop-color="${c1}" stop-opacity="0"/></radialGradient>`);
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * 2.6).toFixed(1), fill: `url(#${hid})` });
    } else {
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * 2.4).toFixed(1), fill: c1, opacity: eff });
    }
  }
  mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r, fill: `url(#${gid})` });
  mk('circle', { cx: (x - r * 0.3).toFixed(1), cy: (y - r * 0.3).toFixed(1), r: (r * 0.28).toFixed(2), fill: '#FFFFFF', opacity: 0.85 });
}
const GLOW_ROT = -14;

// A · 轨道卫星环（精修）：轨道前后穿插 + 背景卫星被头像遮挡 + 轨道刻度点 + 卫星柔光晕
function orbitalInner(v) {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const BALLS = [
    { gid: 'bal1', x: -57.19, y: 41.87, r: 7.5, c1: '#7FB5F5', c2: '#2E62D8' },   // t=150° 前景（左下，压头像前方）
    { gid: 'bal2', x: 25.97, y: -40.0, r: 5.5, c1: '#2EE6D6', c2: '#0E9C8C' },    // t=300° 背景（右上，被头像遮挡一部分）
    { gid: 'bal3', x: 69.39, y: -14.47, r: 5.0, c1: '#C9B6FF', c2: '#7B5CD6' },   // t=30° 前景右
  ];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  parts.push(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  // 后半轨道（远侧）+ 刻度点
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.4, opacity: 0.65 });
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2, opacity: 0.45, 'stroke-dasharray': '1.2 6.5' });
  // 背景卫星：v2 藏在头像正后（被完全遮挡），v3 移到轨道右上可见段
  const backSat = v >= 3 ? { x: 69.9, y: -36.8, r: 5.5 } : { x: 25.97, y: -40.0, r: 5.5 };
  orb(mk, 'bal2', backSat.x, backSat.y, backSat.r, BALLS[1].c1, BALLS[1].c2, 0.22, v);
  // 主渐变环
  // v7 色彩提亮：环体更饱和
  const STOPS = v >= 7
    ? [[0, '#6E9BFF'], [0.3, '#00C6FB'], [0.6, '#45F0DC'], [1, '#9B8CFF']]
    : [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#2EE6D6'], [1, '#8A7BFF']];
  segRing(mk, 64, 7, STOPS, true, v >= 5 ? 140 : 110);
  // v5 镶边：主环内缘暗线 + 外缘亮线（成品收口）+ 环外微尘
  if (v >= 5) {
    mk('circle', { r: 60.4, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.3 });
    mk('circle', { r: 67.6, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 0.6, opacity: 0.35 });
    [[15, 71.5, 0.8], [75, 71, 0.7], [205, 72, 0.8], [300, 71.5, 0.7]].forEach(d => {
      const a = d[0] * Math.PI / 180;
      mk('circle', { cx: (d[1] * Math.cos(a)).toFixed(1), cy: (d[1] * Math.sin(a)).toFixed(1), r: d[2], fill: '#8FB6F8', opacity: 0.35 });
    });
  }
  // v6 主环高光：光落在金属管上的两道反光（左上主高光 + 右下弱反光）；v7 强度提档
  if (v >= 6) {
    const h0 = polar(66, -10), h1 = polar(66, -100);
    mk('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A 66 66 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': v >= 7 ? 3 : 2, opacity: v >= 7 ? 0.55 : 0.3 });
    const h2 = polar(66, 30), h3 = polar(66, 120);
    mk('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A 66 66 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': v >= 7 ? 2 : 1.4, opacity: v >= 7 ? 0.18 : 0.12 });
  }
  // 前半轨道（近侧，压头像下沿）+ v3 前轨道刻度
  mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.85 });
  if (v >= 3) mk('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.8, opacity: 0.45, 'stroke-dasharray': '1.2 7' });
  // 前景卫星两颗（带柔光晕 + 高光）
  orb(mk, 'bal1', BALLS[0].x, BALLS[0].y, BALLS[0].r, BALLS[0].c1, BALLS[0].c2, 0.2, v);
  orb(mk, 'bal3', BALLS[2].x, BALLS[2].y, BALLS[2].r, BALLS[2].c1, BALLS[2].c2, 0.2, v);
  mk('path', { d: 'M 44 -58 L 46.5 -52 L 52 -49.5 L 46.5 -47 L 44 -41.5 L 41.5 -47 L 36 -49.5 L 41.5 -52 Z', fill: '#FFFFFF', opacity: 0.95 });
  mk('circle', { cx: 44, cy: -49.5, r: 1.5, fill: '#FFFFFF' });
  return parts.join('\n');
}
export function orbital(v = 3) { return wrap('orbital', orbitalInner(v)); }

// B · 三环足迹（精修）：轨迹暗环 + 三层呼吸光晕 + 弧长节奏拉开 + 端点球光晕
function threeRingInner(v) {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const ARCS = (v >= 7
    ? [
        { r: 84, len: 0.92, start: -108, c0: '#6E9BFF', c1: '#2EE6D6', cap: '#8FC4FF' },
        { r: 73, len: 0.68, start: -62, c0: '#9B8CFF', c1: '#FF7E96', cap: '#C9B6FF' },
        { r: 62, len: 0.46, start: -28, c0: '#FFB340', c1: '#FF6E96', cap: '#FFD27F' },
      ]
    : [
        { r: 84, len: 0.92, start: -108, c0: '#5B7FFF', c1: '#2EE6D6', cap: '#7FB5F5' },
        { r: 73, len: 0.68, start: -62, c0: '#8A7BFF', c1: '#FF6E8A', cap: '#C9B6FF' },
        { r: 62, len: 0.46, start: -28, c0: '#F0A32F', c1: '#FF5E8A', cap: '#FFD27F' },
      ]);
  ARCS.forEach(a => {
    // v5 渐变沿弧线流向：userSpaceOnUse + 起终点坐标（v4 及以前是斜穿的 bbox 渐变）
    const s0 = a.start * Math.PI / 180, e0 = (a.start + 360 * a.len) * Math.PI / 180;
    a.p0 = [a.r * Math.cos(s0), a.r * Math.sin(s0)];
    a.p1 = [a.r * Math.cos(e0), a.r * Math.sin(e0)];
    const gradAttrs = v >= 5
      ? `gradientUnits="userSpaceOnUse" x1="${a.p0[0].toFixed(1)}" y1="${a.p0[1].toFixed(1)}" x2="${a.p1[0].toFixed(1)}" y2="${a.p1[1].toFixed(1)}"`
      : `x1="0" y1="0" x2="1" y2="1"`;
    defs.push(`<linearGradient id="g${a.r}" ${gradAttrs}><stop offset="0" stop-color="${a.c0}"/><stop offset="1" stop-color="${a.c1}"/></linearGradient>`);
    defs.push(`<radialGradient id="cap${a.r}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.c0}"/></radialGradient>`);
  });
  parts.push(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  // 轨迹暗环（未完成部分，Apple Watch 语言）
  ARCS.forEach(a => mk('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: v >= 7 ? 0.1 : 0.13 }));
  // 外环三层呼吸光晕
  (v >= 7 ? [[26, 0.05], [16, 0.1], [10, 0.2]] : [[26, 0.03], [16, 0.06], [10, 0.12]]).forEach(([gw, op]) => mk('circle', { r: 84, fill: 'none', stroke: '#5B7FFF', 'stroke-width': gw, opacity: op }));
  // 三段弧（圆头）+ v3 同色宽晕（弧自身发光）+ v3 起点标记
  ARCS.forEach(a => {
    const startDeg = a.start;
    const endDeg = startDeg + 360 * a.len;
    const p0 = [a.r * Math.cos(startDeg * Math.PI / 180), a.r * Math.sin(startDeg * Math.PI / 180)];
    const p1 = [a.r * Math.cos(endDeg * Math.PI / 180), a.r * Math.sin(endDeg * Math.PI / 180)];
    const arcD = `M ${p0[0].toFixed(1)} ${p0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${p1[0].toFixed(1)} ${p1[1].toFixed(1)}`;
    if (v >= 3) mk('path', { d: arcD, fill: 'none', stroke: a.c0, 'stroke-width': 13, opacity: v >= 7 ? 0.16 : 0.12, 'stroke-linecap': 'round' });
    mk('path', { d: arcD, fill: 'none', stroke: `url(#g${a.r})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    // v6 管面高光：沿弧内缘跑一道白光（Apple Watch 环的语言）；v7 强度提档
    if (v >= 6) {
      const hi0 = startDeg + 6, hi1 = endDeg - 6;
      const hr = a.r - 2.4;
      const q0 = polar(hr, hi0), q1 = polar(hr, hi1);
      mk('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${hr} ${hr} 0 ${(a.len > 0.5) ? 1 : 0} 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': v >= 7 ? 2.2 : 1.6, opacity: v >= 7 ? 0.5 : 0.3, 'stroke-linecap': 'round' });
    }
    if (v >= 3) mk('circle', { cx: p0[0].toFixed(1), cy: p0[1].toFixed(1), r: 2.2, fill: a.c0, opacity: 0.6 });
    orb(mk, `cap${a.r}`, p1[0], p1[1], 5, a.cap, a.c0, 0.22, v);
  });
  return parts.join('\n');
}
export function threeRing(v = 3) { return wrap('rings3', threeRingInner(v)); }

// C · 粒子星尘环（精修）：底部聚簇 + 环外逸散 + 发光珠大光晕 + 内圈微尘
function particleInner(v) {
  const parts = [];
  const mk = (n, a) => parts.push(tag(n, a));
  const defs = [`<radialGradient id="av" cx="0.4" cy="0.35" r="0.8"><stop offset="0" stop-color="#F9C7DB"/><stop offset="0.55" stop-color="#E2497F"/><stop offset="1" stop-color="#8E2750"/></radialGradient>`];
  const BALLS = [
    { gid: 'orb1', x: 0, y: -63, r: 5, c1: '#7FB5F5', c2: '#2E62D8' },
    { gid: 'orb2', x: 60, y: 22, r: 4.2, c1: '#C86DD7', c2: '#8E3BC8' },
    { gid: 'orb3', x: -58, y: 30, r: 3.8, c1: '#F2CE72', c2: '#D9A93C' },
  ];
  BALLS.forEach(b => defs.push(`<radialGradient id="${b.gid}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="${b.c1}"/><stop offset="1" stop-color="${b.c2}"/></radialGradient>`));
  if (v >= 3) defs.push(`<radialGradient id="neb" cx="0.5" cy="0.5" r="0.5"><stop offset="0.8" stop-color="#4C8DF0" stop-opacity="0"/><stop offset="0.9" stop-color="#4C8DF0" stop-opacity="${v >= 7 ? 0.24 : 0.14}"/><stop offset="0.97" stop-color="#4C8DF0" stop-opacity="0"/></radialGradient>`);
  if (v >= 5) defs.push('<radialGradient id="neb2" cx="0.5" cy="0.5" r="0.5"><stop offset="0.9" stop-color="#4C8DF0" stop-opacity="0"/><stop offset="0.97" stop-color="#4C8DF0" stop-opacity="0.08"/><stop offset="1" stop-color="#4C8DF0" stop-opacity="0"/></radialGradient>');
  parts.push(`<defs>${defs.join('')}</defs>`);
  avatar(mk, 52);
  if (v >= 3) mk('circle', { r: 66, fill: 'url(#neb)' });
  if (v >= 5) mk('circle', { r: 58, fill: 'url(#neb2)' });
  const D_STOPS = [[0, '#5B7FFF'], [0.3, '#00C6FB'], [0.6, '#C86DD7'], [1, '#F0A32F']];
  // 主环粒子 84 粒（黄金角分布 + 底部聚簇），v4 更细腻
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
    mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: size.toFixed(2), fill: rgbStr(c), opacity: (0.45 + rad * 0.45).toFixed(2) });
    if (i % 9 === 0) {
      const c2 = sample(D_STOPS, (th / 360 + 0.04) % 1);
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (size * 0.5).toFixed(2), fill: rgbStr(c2), opacity: 0.9 });
    }
    // v6 大粒子辉光
    if (v >= 6 && size > 2.2) {
      mk('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (size * 2.2).toFixed(2), fill: rgbStr(c), opacity: 0.14 });
    }
  }
  // 底部聚簇补充（θ 62-100 区域加密）
  for (let i = 0; i < 12; i++) {
    const th = 62 + i * 4 + (i % 3) * 1.5;
    const r = 61 + ((i * 23) % 100) / 100 * 8;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: (1.2 + (i % 4) * 0.5).toFixed(2), fill: rgbStr(c), opacity: 0.55 });
  }
  // 环外逸散（右下 + 左上两缕，越远越小越淡）
  for (let i = 0; i < 5; i++) {
    const th = 42 + i * 9;
    const r = 76 + i * 3.2;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: Math.max(0.4, 1.4 - i * 0.18).toFixed(2), fill: rgbStr(c), opacity: Math.max(0.1, 0.5 - i * 0.08).toFixed(2) });
  }
  for (let i = 0; i < 4; i++) {
    const th = 252 + i * 10;
    const r = 77 + i * 3;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: Math.max(0.4, 1.2 - i * 0.15).toFixed(2), fill: rgbStr(c), opacity: Math.max(0.1, 0.45 - i * 0.09).toFixed(2) });
  }
  // 内圈微尘（贴头像边缘）
  for (let i = 0; i < 14; i++) {
    const th = (i * 41) % 360;
    const r = 55 + ((i * 19) % 10) / 10 * 2;
    const c = sample(D_STOPS, th / 360);
    const a = th * Math.PI / 180;
    mk('circle', { cx: (r * Math.cos(a)).toFixed(1), cy: (r * Math.sin(a) * 0.97).toFixed(1), r: (0.35 + (i % 5) * 0.14).toFixed(2), fill: rgbStr(c), opacity: 0.4 });
  }
  // v3 主打粒子 + v5 珠光渐变体 / 白闪点微十字
  if (v >= 3) {
    [[38, 3.5], [205, 3.2], [318, 3.4]].forEach((hd, hi) => {
      const a = hd[0] * Math.PI / 180;
      const c = rgbStr(sample(D_STOPS, hd[0] / 360));
      const hx = (63 * Math.cos(a)).toFixed(1), hy = (63 * Math.sin(a) * 0.97).toFixed(1);
      if (v >= 6) mk('circle', { cx: hx, cy: hy, r: (hd[1] * 2.2).toFixed(1), fill: c, opacity: v >= 7 ? 0.24 : 0.16 });
      if (v >= 5) {
        mk('defs', {}, `<radialGradient id="hj${hi}" cx="0.35" cy="0.3" r="0.8"><stop offset="0" stop-color="#FFFFFF" stop-opacity="0.9"/><stop offset="0.55" stop-color="${c}"/><stop offset="1" stop-color="${c}"/></radialGradient>`);
        mk('circle', { cx: hx, cy: hy, r: hd[1], fill: `url(#hj${hi})`, stroke: '#062E6E', 'stroke-width': 0.6 });
      } else {
        mk('circle', { cx: hx, cy: hy, r: hd[1], fill: c, stroke: '#062E6E', 'stroke-width': 0.6 });
      }
      if (v >= 6) mk('circle', { cx: (63 * Math.cos(a) - hd[1] * 0.3).toFixed(1), cy: (63 * Math.sin(a) * 0.97 - hd[1] * 0.3).toFixed(1), r: (hd[1] * 0.26).toFixed(2), fill: '#FFFFFF', opacity: 0.8 });
    });
    [[350, 66], [80, 65], [262, 63], [155, 66], [290, 66], [120, 64]].forEach((sp, si) => {
      const a = sp[0] * Math.PI / 180;
      const x = (sp[1] * Math.cos(a)).toFixed(1), y = (sp[1] * Math.sin(a) * 0.97).toFixed(1);
      mk('circle', { cx: x, cy: y, r: 0.9, fill: '#FFFFFF', opacity: v >= 7 ? 0.85 : 0.7 });
      if (v >= 5 && si % 3 === 0) {
        mk('path', { d: `M ${x} ${(sp[1] * Math.sin(sp[0] * Math.PI / 180) * 0.97 - 3.5).toFixed(1)} L ${x} ${(sp[1] * Math.sin(sp[0] * Math.PI / 180) * 0.97 + 3.5).toFixed(1)} M ${(sp[1] * Math.cos(sp[0] * Math.PI / 180) - 3.5).toFixed(1)} ${y} L ${(sp[1] * Math.cos(sp[0] * Math.PI / 180) + 3.5).toFixed(1)} ${y}`, stroke: '#FFFFFF', 'stroke-width': 0.5, opacity: 0.45, fill: 'none' });
      }
    });
  }
  BALLS.forEach(b => orb(mk, b.gid, b.x, b.y, b.r, b.c1, b.c2, 0.2, v));
  return parts.join('\n');
}
export function particle(v = 3) { return wrap('dust', particleInner(v)); }

const FRAMES = [
  { id: 'orbital-satellite', svg: orbital() },
  { id: 'three-ring-traces', svg: threeRing() },
  { id: 'particle-stardust', svg: particle() },
];
const IS_MAIN = process.argv[1] !== undefined && import.meta.url === pathToFileURL(process.argv[1]).href;
if (IS_MAIN) {
  FRAMES.forEach(f => writeFileSync(join(OUT, `${f.id}.svg`), f.svg));
  console.log(`精修版已生成 ${FRAMES.length} 款：`);
  FRAMES.forEach(f => console.log(`  ${join(OUT, f.id + '.svg')}`));
}
export { orbitalInner, threeRingInner, particleInner };
