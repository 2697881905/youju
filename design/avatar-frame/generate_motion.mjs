// 动效预览生成器：三款头像框（静态 vs 动效）并排 HTML · 生命档（速度 ×1.6）
// 动效全部用 SMIL animateMotion / animateTransform / CSS——均为 ArkUI 原生属性动画可 1:1 复刻的子集
// A 款：卫星沿倾斜星轨公转，前后遮挡用「双拷贝 + z 序 + 相位交叉淡入淡出」
import { writeFileSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const OUT = join(dirname(fileURLToPath(import.meta.url)), 'render');
mkdirSync(OUT, { recursive: true });

const hex = h => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const rgb = c => `rgb(${c[0]},${c[1]},${c[2]})`;
const STOPS = [[0, '#6E9BFF'], [0.32, '#00C6FB'], [0.62, '#2EE6D6'], [1, '#8A7BFF']];
const RING_R = 56.5; // 主环中心线半径：内缘 53 贴合头像边缘 52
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
const FILTERS = p => `<filter id="${p}b5" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="5"/></filter>`
  + `<filter id="${p}b9" x="-90%" y="-90%" width="280%" height="280%"><feGaussianBlur stdDeviation="9"/></filter>`;
const AV = p => `<radialGradient id="${p}av" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#FFD9E0"/><stop offset="1" stop-color="#F8899F"/></radialGradient>`;
const GA = p => `<linearGradient id="${p}gA" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E9BFF"/><stop offset="0.4" stop-color="#00C6FB"/><stop offset="0.75" stop-color="#2EE6D6"/><stop offset="1" stop-color="#8A7BFF"/></linearGradient>`;
const FRONT_D = 'M 63.95 -28.47 A 70 26 -24 0 1 -63.95 28.47';
const BACK_D = 'M 63.95 -28.47 A 70 26 -24 0 0 -63.95 28.47';

// 倾斜星轨全路径（θ 从 0 增到 360，起点 = 轨道最右点，前半程在前、后半程在后）
function trackPathD() {
  const pts = [];
  for (let i = 0; i <= 72; i++) {
    const th = i * 5 * Math.PI / 180;
    const lx = 70 * Math.cos(th), ly = 26 * Math.sin(th);
    const x = lx * 0.9135 - ly * (-0.4067);
    const y = lx * (-0.4067) + ly * 0.9135;
    pts.push(`${x.toFixed(2)} ${y.toFixed(2)}`);
  }
  return 'M ' + pts.join(' L ') + ' Z';
}
const TRACK_D = trackPathD();

// 卫星拷贝：front=true 画在头像上层（前半程可见），false 画在下层（后半程可见）
function satCopy(p, animated, gid, glowC, r, dur, begin, front, sx, sy) {
  const ch = tag('circle', { r: (r * 2.7).toFixed(1), fill: glowC, opacity: 0.32, filter: `url(#${p}b9)` })
    + tag('circle', { r, fill: `url(#${p}${gid})` })
    + tag('circle', { cx: (-r * 0.3).toFixed(2), cy: (-r * 0.3).toFixed(2), r: (r * 0.3).toFixed(2), fill: '#FFFFFF', opacity: 0.9 });
  if (!animated) {
    return tag('g', { transform: `translate(${sx.toFixed(2)} ${sy.toFixed(2)})`, opacity: front ? 1 : 0 }, ch);
  }
  const opVals = front ? '1;1;0;0;1' : '0;0;1;1;0';
  return tag('g', {}, ch
    + `<animateMotion dur="${dur}s" repeatCount="indefinite" begin="${begin}s" path="${TRACK_D}"/>`
    + `<animate attributeName="opacity" values="${opVals}" keyTimes="0;0.47;0.53;0.97;1" dur="${dur}s" begin="${begin}s" repeatCount="indefinite"/>`);
}

// ---------- A 轨道卫星环 ----------
function frameA(p, animated) {
  const defs = [AV(p), FILTERS(p),
    `<radialGradient id="${p}s1" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#7FB5F5"/><stop offset="1" stop-color="#2E62D8"/></radialGradient>`,
    `<radialGradient id="${p}s2" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#F2CE72"/><stop offset="1" stop-color="#D9A93C"/></radialGradient>`,
    GA(p)];
  const el = [];
  // 主环层（最底：核 + 镶边 + 高光 + 基线微光）
  el.push(tag('circle', { r: RING_R, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 12, filter: `url(#${p}b5)`, opacity: 0.28 }));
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
  el.push(tag('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A ${RING_R} ${RING_R} 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.6, opacity: 0.16, 'stroke-linecap': 'round' }));
  // 背段轨道（远侧）
  el.push(tag('g', { filter: `url(#${p}b5)`, opacity: 0.16 }, tag('path', { d: BACK_D, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 })));
  el.push(tag('path', { d: BACK_D, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.55 }));
  el.push(tag('path', { d: BACK_D, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.32, 'stroke-dasharray': '1.5 9' }));
  // 背景卫星（后半程可见；静态稿摆在轨道外侧可见点）
  el.push(satCopy(p, animated, 's1', '#7FB5F5', 7.5, 8.75, '0s', false, 47.08, 7.42));
  el.push(satCopy(p, animated, 's2', '#F2CE72', 5.5, 16.25, '-8.125s', false, -71.38, 17.86));
  // 头像（遮挡分界）
  el.push(tag('circle', { r: 52, fill: `url(#${p}av)` }));
  // 前段轨道（近侧）
  el.push(tag('g', { filter: `url(#${p}b5)`, opacity: 0.2 }, tag('path', { d: FRONT_D, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 })));
  el.push(tag('path', { d: FRONT_D, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 }));
  el.push(tag('path', { d: FRONT_D, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-dasharray': '1.5 9' }));
  // 呼吸辉光
  const halo = tag('circle', { r: RING_R, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 15, filter: `url(#${p}b9)`, opacity: 0.42 })
    + tag('circle', { r: RING_R, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 9, filter: `url(#${p}b5)`, opacity: 0.5 });
  el.push(animated ? tag('g', { class: 'breathe' }, halo) : halo);
  // 前景卫星（前半程可见）
  el.push(satCopy(p, animated, 's1', '#7FB5F5', 7.5, 8.75, '0s', true, 47.08, 7.42));
  el.push(satCopy(p, animated, 's2', '#F2CE72', 5.5, 16.25, '-8.125s', true, -71.38, 17.86));
  return `<svg class="frame${animated ? ' gyro' : ''}" viewBox="-110 -110 220 220"><defs>${defs.join('')}</defs>${el.join('')}</svg>`;
}

// ---------- B 三环足迹 ----------
const ARCS = [
  { r: 84, len: 0.92, start: -108, c0: '#6E9BFF', c1: '#2EE6D6', cap: '#7FB5F5' },
  { r: 73, len: 0.68, start: -62, c0: '#8A7BFF', c1: '#FF6E8A', cap: '#C9B6FF' },
  { r: 62, len: 0.46, start: -28, c0: '#F0A32F', c1: '#FF5E8A', cap: '#FFD27F' },
];
function frameB(p, animated) {
  const defs = [AV(p), FILTERS(p)];
  ARCS.forEach((a, i) => {
    defs.push(`<linearGradient id="${p}g${i}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a.c0}"/><stop offset="1" stop-color="${a.c1}"/></linearGradient>`);
    defs.push(`<radialGradient id="${p}c${i}" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#FFFFFF"/><stop offset="0.5" stop-color="${a.cap}"/><stop offset="1" stop-color="${a.c0}"/></radialGradient>`);
  });
  const traces = ARCS.map(a => tag('circle', { r: a.r, fill: 'none', stroke: a.c0, 'stroke-width': 8, opacity: 0.1 })).join('');
  const DUR = [22.5, 17.5, 13.75], DIR = [1, -1, 1];
  const arcs = ARCS.map((a, i) => {
    const start = a.start, end = start + 360 * a.len;
    const P0 = polar(a.r, start), P1 = polar(a.r, end);
    const laf = a.len > 0.5 ? 1 : 0;
    const d = `M ${P0[0].toFixed(1)} ${P0[1].toFixed(1)} A ${a.r} ${a.r} 0 ${laf} 1 ${P1[0].toFixed(1)} ${P1[1].toFixed(1)}`;
    const hr = a.r - 2.5;
    const q0 = polar(hr, start + 6), q1 = polar(hr, end - 6);
    const glow = tag('path', { d, fill: 'none', stroke: a.c0, 'stroke-width': 20, filter: `url(#${p}b9)`, opacity: 0.3, 'stroke-linecap': 'round' })
      + tag('path', { d, fill: 'none', stroke: a.c0, 'stroke-width': 11, filter: `url(#${p}b5)`, opacity: 0.42, 'stroke-linecap': 'round' });
    const core = tag('path', { d, fill: 'none', stroke: `url(#${p}g${i})`, 'stroke-width': 8, 'stroke-linecap': 'round' });
    const hi = tag('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${hr} ${hr} 0 ${laf} 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.45, 'stroke-linecap': 'round' });
    const cap = tag('circle', { cx: P1[0].toFixed(1), cy: P1[1].toFixed(1), r: 13, fill: a.cap, opacity: 0.3, filter: `url(#${p}b9)` })
      + tag('circle', { cx: P1[0].toFixed(1), cy: P1[1].toFixed(1), r: 5, fill: `url(#${p}c${i})` })
      + tag('circle', { cx: (P1[0] - 1.5).toFixed(1), cy: (P1[1] - 1.5).toFixed(1), r: 1.4, fill: '#FFFFFF', opacity: 0.9 });
    const anim = animated ? `<animateTransform attributeName="transform" type="rotate" from="${DIR[i] > 0 ? 0 : 360} 0 0" to="${DIR[i] > 0 ? 360 : 0} 0 0" dur="${DUR[i]}s" repeatCount="indefinite"/>` : '';
    return tag('g', {}, glow + core + hi + cap + anim);
  }).join('');
  const ringLayer = traces + arcs;
  const body = tag('circle', { r: 52, fill: `url(#${p}av)` })
    + (animated ? tag('g', { class: 'breathe' }, ringLayer) : ringLayer);
  return `<svg class="frame" viewBox="-110 -110 220 220"><defs>${defs.join('')}</defs>${body}</svg>`;
}

// ---------- C 粒子星尘 ----------
function frameC(p, animated) {
  const defs = [AV(p), FILTERS(p),
    `<radialGradient id="${p}b1" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#7FB5F5"/><stop offset="1" stop-color="#2E62D8"/></radialGradient>`,
    `<radialGradient id="${p}b2" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#C86DD7"/><stop offset="1" stop-color="#8E3BC8"/></radialGradient>`,
    `<radialGradient id="${p}b3" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#F2CE72"/><stop offset="1" stop-color="#D9A93C"/></radialGradient>`];
  const neb = tag('ellipse', { cx: 0, cy: -28, rx: 56, ry: 24, fill: '#4C8DF0', opacity: 0.13, filter: `url(#${p}b9)` })
    + tag('ellipse', { cx: -36, cy: 24, rx: 46, ry: 22, fill: '#7B5CE0', opacity: 0.11, filter: `url(#${p}b9)` })
    + tag('ellipse', { cx: 32, cy: 30, rx: 48, ry: 20, fill: '#2EC8D6', opacity: 0.1, filter: `url(#${p}b9)` });
  const parts = [];
  for (let i = 0; i < 84; i++) {
    const th = (i * 137.5) % 360;
    const rad0 = th * Math.PI / 180;
    const bottomPull = Math.pow(Math.max(0, Math.sin(rad0)), 2) * 6;
    const r = 60 + ((i * 31) % 100) / 100 * 13 + bottomPull;
    const dens = Math.abs(Math.sin(rad0));
    const rad = Math.pow(dens, 1.4);
    const size = 0.7 + ((i * 17) % 100) / 100 * 1.6 * (0.5 + rad);
    const c = rgb(sample(STOPS, th / 360));
    parts.push(tag('circle', { cx: (r * Math.cos(rad0)).toFixed(1), cy: (r * Math.sin(rad0) * 0.97).toFixed(1), r: size.toFixed(2), fill: c, opacity: (0.45 + rad * 0.5).toFixed(2) }));
  }
  for (let i = 0; i < 12; i++) {
    const th = 55 + i * 7.5, r = 67 + ((i * 13) % 100) / 100 * 8;
    parts.push(tag('circle', { cx: (r * Math.cos(th * Math.PI / 180)).toFixed(1), cy: (r * Math.sin(th * Math.PI / 180)).toFixed(1), r: (0.8 + ((i * 7) % 10) / 10).toFixed(2), fill: rgb(sample(STOPS, 0.92)), opacity: 0.6 }));
  }
  [[35, [80, 86, 91, 95, 98], [2.2, 1.7, 1.3, 0.9, 0.6], [0.5, 0.4, 0.3, 0.2, 0.15]],
   [215, [79, 85, 90], [1.8, 1.3, 0.9], [0.45, 0.35, 0.25]]].forEach(w => {
    w[1].forEach((r, j) => {
      const th = w[0] + j * 6;
      parts.push(tag('circle', { cx: (r * Math.cos(th * Math.PI / 180)).toFixed(1), cy: (r * Math.sin(th * Math.PI / 180)).toFixed(1), r: w[2][j], fill: '#6E9BFF', opacity: w[3][j] }));
    });
  });
  for (let i = 0; i < 14; i++) {
    const th = (i * 257) % 360;
    parts.push(tag('circle', { cx: (55.5 * Math.cos(th * Math.PI / 180)).toFixed(1), cy: (55.5 * Math.sin(th * Math.PI / 180)).toFixed(1), r: (0.5 + ((i * 11) % 10) / 25).toFixed(2), fill: '#9FBFFF', opacity: 0.3 }));
  }
  [15, 80, 140, 200, 255, 300, 335, 110].forEach((th, i) => {
    const r = 63.5 + (i % 3) * 2;
    const c = rgb(sample(STOPS, th / 360));
    const size = 2.4 + (i % 4) * 0.25;
    const x = r * Math.cos(th * Math.PI / 180), y = r * Math.sin(th * Math.PI / 180) * 0.97;
    parts.push(tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (size * 2.3).toFixed(1), fill: c, opacity: 0.3, filter: `url(#${p}b5)` }));
    parts.push(tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: size.toFixed(2), fill: c, opacity: 0.9 }));
  });
  let twinkles = '';
  if (animated) {
    [350, 80, 262, 155, 290, 120].forEach((th, i) => {
      const r = 65 + (i % 2) * 2;
      twinkles += tag('circle', { cx: (r * Math.cos(th * Math.PI / 180)).toFixed(1), cy: (r * Math.sin(th * Math.PI / 180) * 0.97).toFixed(1), r: 1.1, fill: '#FFFFFF' },
        `<animate attributeName="opacity" values="0;0.9;0" dur="1.6s" begin="${(i * 0.28).toFixed(2)}s" repeatCount="indefinite"/>`);
    });
  }
  const BALLS = [[-90, 63, 5.5, 'b1', '#7FB5F5'], [20, 63.8, 4.8, 'b2', '#C86DD7'], [153, 65.4, 4.4, 'b3', '#F2CE72']];
  const balls = BALLS.map(([th, dist, r, gid, glowC], i) => {
    const x = dist * Math.cos(th * Math.PI / 180), y = dist * Math.sin(th * Math.PI / 180);
    const glow = tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * 2.8).toFixed(1), fill: glowC, opacity: 0.32, filter: `url(#${p}b9)` });
    const ballAnim = animated ? `<animate attributeName="r" values="${r};${(r * 1.22).toFixed(2)};${r}" dur="2.5s" begin="${(i * 0.8).toFixed(1)}s" repeatCount="indefinite"/>` : '';
    const ball = tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r, fill: `url(#${p}${gid})` }, ballAnim);
    const hi = tag('circle', { cx: (x - r * 0.3).toFixed(1), cy: (y - r * 0.3).toFixed(1), r: (r * 0.3).toFixed(2), fill: '#FFFFFF', opacity: 0.9 });
    return tag('g', {}, glow + ball + hi);
  }).join('');
  const rotAnim = animated ? `<animateTransform attributeName="transform" type="rotate" from="0 0 0" to="360 0 0" dur="56s" repeatCount="indefinite"/>` : '';
  const dustLayer = tag('g', {}, parts.join('') + rotAnim);
  const body = (animated ? tag('g', { class: 'nebPulse' }, neb) : neb)
    + tag('circle', { r: 52, fill: `url(#${p}av)` }) + dustLayer + balls + twinkles;
  return `<svg class="frame" viewBox="-110 -110 220 220"><defs>${defs.join('')}</defs>${body}</svg>`;
}

// ---------- HTML ----------
const listA = ['双卫星沿斜轨公转：蓝星 8.75s/圈、金星 16.25s/圈同向错峰', '前后真实遮挡：前半程压头像、后半程被头像挡住（相位交叉淡入淡出）', '整框 ±3° 摆动（3.2s）+ 主环辉光呼吸（2.9s）'];
const listB = ['三段弧差速旋转：22.5s / 17.5s / 13.75s（中外环反向）', '端点能量珠随弧巡游', '环组整体呼吸（2.9s）'];
const listC = ['粒子环 56s 极慢漂移', '六粒星尘错峰闪烁（1.6s 循环）', '三颗发光珠脉动 + 星云吐纳'];
const col = (name, stat, motion, list) => `
<section class="col">
  <h2>${name}</h2>
  <div class="card"><span class="tag">静态</span><div class="persp">${stat}</div></div>
  <div class="card motion"><span class="tag hot">动效版</span><div class="persp">${motion}</div></div>
  <ul class="motionList">${list.map(x => `<li>${x}</li>`).join('')}</ul>
</section>`;

const html = `<!DOCTYPE html>
<html lang="zh">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>头像框动效方案预览（生命档）</title>
<style>
body{margin:0;background:#EEF0F5;font-family:-apple-system,'PingFang SC','Helvetica Neue',sans-serif;color:#1c1e24}
.wrap{max-width:1080px;margin:0 auto;padding:28px 20px 48px}
h1{font-size:22px;margin:0 0 6px}
.sub{color:#5a5f6b;font-size:13px;margin:0 0 22px;line-height:1.7}
.grid{display:grid;grid-template-columns:repeat(3,1fr);gap:16px}
.col h2{font-size:15px;margin:2px 0 6px}
.card{background:#fff;border-radius:18px;padding:14px;box-shadow:0 6px 22px rgba(28,32,45,.08);position:relative}
.card.motion{background:linear-gradient(180deg,#ffffff,#f3f7ff)}
.tag{position:absolute;top:10px;left:12px;z-index:2;font-size:11px;color:#8a90a0;background:rgba(240,242,248,.92);border-radius:999px;padding:2px 10px}
.tag.hot{color:#3567d6;background:#e8efff}
.persp{perspective:560px}
svg.frame{width:100%;height:auto;display:block}
svg.gyro{animation:gyro 3.2s ease-in-out infinite alternate}
@keyframes gyro{from{transform:rotate(-3deg)}to{transform:rotate(3deg)}}
.breathe{animation:breathe 2.9s ease-in-out infinite}
@keyframes breathe{0%,100%{opacity:1}50%{opacity:.88}}
.nebPulse{animation:breathe 3.75s ease-in-out infinite}
.motionList{font-size:12px;color:#4a4f5c;line-height:1.8;margin:2px 0 0;padding-left:18px}
.note{margin-top:26px;background:#fff;border-radius:14px;padding:16px 18px;font-size:12.5px;color:#4a4f5c;line-height:1.9;box-shadow:0 4px 16px rgba(28,32,45,.06)}
.note b{color:#1c1e24}
</style>
</head>
<body>
<div class="wrap">
<h1>头像框动效方案预览（生命档）</h1>
<p class="sub">上：静态（同构图）｜ 下：动效版。A 款卫星沿倾斜星轨公转、穿越头像前后有真实遮挡。所有动效（旋转 / 位移 / 透明度）均为 ArkUI 原生属性动画可 1:1 复刻的子集，实装不需要 Lottie 或序列帧。</p>
<div class="grid">
${col('A 轨道卫星环', frameA('a0', false), frameA('a1', true), listA)}
${col('B 三环足迹', frameB('b0', false), frameB('b1', true), listB)}
${col('C 粒子星尘', frameC('c0', false), frameC('c1', true), listC)}
</div>
<div class="note">
<b>实现路线（App 端）</b>：分层 PNG 资产（主环 / 背轨 / 前轨 / 辉光 / 卫星）+ @ohos.animator 驱动轨道角与透明度；遮挡靠 z 序（背层卫星在头像下、前层卫星在头像上）+ 按 sinθ 交叉淡入淡出；动画在 aboutToAppear 创建即播放（真机实证隐藏态创建也能跑，onVisibleAreaChange 在 Tab 容器内不可靠已弃用）。<br>
<b>性能护栏</b>：动画常驻运行（4 个微型属性动画，开销可忽略），App 退后台系统自动停帧；如需严格省电可后续接 Tab active 信号门控。<br>
<b>定稿标注</b>：A 款（轨道卫星环·生命档·主环贴合 r56.5）已于 2026-11-30 经创始人验收定稿并实装进 App；B/C 为保留候选，供未来徽章复用。
</div>
</div>
</body>
</html>
`;
writeFileSync(join(OUT, 'motion-preview.html'), html);
console.log('已生成', join(OUT, 'motion-preview.html'));
