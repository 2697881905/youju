// 动效预览生成器：三款头像框（静态 vs 动效）并排 HTML
// 动效全部用 SMIL animateTransform / CSS 动画——均为 ArkUI 原生属性动画可 1:1 复刻的子集
import { writeFileSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const OUT = join(dirname(fileURLToPath(import.meta.url)), 'render');
mkdirSync(OUT, { recursive: true });

const hex = h => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16)];
const mix = (a, b, t) => a.map((v, i) => Math.round(v + (b[i] - v) * t));
const rgb = c => `rgb(${c[0]},${c[1]},${c[2]})`;
const STOPS = [[0, '#6E9BFF'], [0.32, '#00C6FB'], [0.62, '#2EE6D6'], [1, '#8A7BFF']];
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

// ---------- A 轨道卫星环 ----------
function frameA(p, animated) {
  const defs = [AV(p), FILTERS(p),
    `<radialGradient id="${p}s1" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#7FB5F5"/><stop offset="1" stop-color="#2E62D8"/></radialGradient>`,
    `<radialGradient id="${p}s2" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#F2CE72"/><stop offset="1" stop-color="#D9A93C"/></radialGradient>`,
    `<linearGradient id="${p}gA" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E9BFF"/><stop offset="0.4" stop-color="#00C6FB"/><stop offset="0.75" stop-color="#2EE6D6"/><stop offset="1" stop-color="#8A7BFF"/></linearGradient>`];
  const FRONT = 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53';
  const BACK = 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53';
  const el = [];
  el.push(tag('g', { filter: `url(#${p}b5)`, opacity: 0.16 }, tag('path', { d: BACK, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 })));
  el.push(tag('path', { d: BACK, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.55 }));
  el.push(tag('path', { d: BACK, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.32, 'stroke-dasharray': '1.5 9' }));
  el.push(tag('circle', { r: 52, fill: `url(#${p}av)` }));
  el.push(tag('g', { filter: `url(#${p}b5)`, opacity: 0.2 }, tag('path', { d: FRONT, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 5 })));
  el.push(tag('path', { d: FRONT, fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 }));
  el.push(tag('path', { d: FRONT, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-dasharray': '1.5 9' }));
  const glow = tag('circle', { r: 64, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 15, filter: `url(#${p}b9)`, opacity: 0.42 })
    + tag('circle', { r: 64, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 9, filter: `url(#${p}b5)`, opacity: 0.5 });
  el.push(animated ? tag('g', { class: 'breathe' }, glow) : glow);
  let core = '';
  for (let i = 0; i < 110; i++) {
    const a0 = i / 110 * 360, a1 = (i + 1) / 110 * 360;
    const q0 = polar(64, a0), q1 = polar(64, a1);
    core += tag('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A 64 64 0 0 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: rgb(sample(STOPS, (i + 0.5) / 110)), 'stroke-width': 7 });
  }
  el.push(core);
  el.push(tag('circle', { r: 60.3, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.28 }));
  el.push(tag('circle', { r: 67.7, fill: 'none', stroke: '#9FBFFF', 'stroke-width': 0.7, opacity: 0.3 }));
  const h0 = polar(64, -12), h1 = polar(64, -96), h2 = polar(64, 28), h3 = polar(64, 118);
  el.push(tag('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A 64 64 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.6, opacity: 0.5, 'stroke-linecap': 'round' }));
  el.push(tag('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A 64 64 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.6, opacity: 0.16, 'stroke-linecap': 'round' }));
  const sat = (gid, glowC, r, angle, dur, rev) => {
    const pos = polar(64, angle);
    const ch = tag('circle', { cx: pos[0].toFixed(1), cy: pos[1].toFixed(1), r: (r * 2.7).toFixed(1), fill: glowC, opacity: 0.32, filter: `url(#${p}b9)` })
      + tag('circle', { cx: pos[0].toFixed(1), cy: pos[1].toFixed(1), r, fill: `url(#${p}${gid})` })
      + tag('circle', { cx: (pos[0] - r * 0.3).toFixed(1), cy: (pos[1] - r * 0.3).toFixed(1), r: (r * 0.3).toFixed(2), fill: '#FFFFFF', opacity: 0.9 });
    const anim = animated ? `<animateTransform attributeName="transform" type="rotate" from="${rev ? 360 : 0} 0 0" to="${rev ? 0 : 360} 0 0" dur="${dur}s" repeatCount="indefinite"/>` : '';
    return tag('g', {}, ch + anim);
  };
  el.push(sat('s1', '#7FB5F5', 7.5, -90, 14, false));
  el.push(sat('s2', '#F2CE72', 5.5, 150, 26, true));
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
  const DUR = [36, 28, 22], DIR = [1, -1, 1];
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
        `<animate attributeName="opacity" values="0;0.9;0" dur="2.6s" begin="${(i * 0.45).toFixed(2)}s" repeatCount="indefinite"/>`);
    });
  }
  const BALLS = [[-90, 63, 5.5, 'b1', '#7FB5F5'], [20, 63.8, 4.8, 'b2', '#C86DD7'], [153, 65.4, 4.4, 'b3', '#F2CE72']];
  const balls = BALLS.map(([th, dist, r, gid, glowC], i) => {
    const x = dist * Math.cos(th * Math.PI / 180), y = dist * Math.sin(th * Math.PI / 180);
    const glow = tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r: (r * 2.8).toFixed(1), fill: glowC, opacity: 0.32, filter: `url(#${p}b9)` });
    const ballAnim = animated ? `<animate attributeName="r" values="${r};${(r * 1.14).toFixed(2)};${r}" dur="4s" begin="${(i * 1.3).toFixed(1)}s" repeatCount="indefinite"/>` : '';
    const ball = tag('circle', { cx: x.toFixed(1), cy: y.toFixed(1), r, fill: `url(#${p}${gid})` }, ballAnim);
    const hi = tag('circle', { cx: (x - r * 0.3).toFixed(1), cy: (y - r * 0.3).toFixed(1), r: (r * 0.3).toFixed(2), fill: '#FFFFFF', opacity: 0.9 });
    return tag('g', {}, glow + ball + hi);
  }).join('');
  const rotAnim = animated ? `<animateTransform attributeName="transform" type="rotate" from="0 0 0" to="360 0 0" dur="90s" repeatCount="indefinite"/>` : '';
  const dustLayer = tag('g', {}, parts.join('') + rotAnim);
  const body = (animated ? tag('g', { class: 'nebPulse' }, neb) : neb)
    + tag('circle', { r: 52, fill: `url(#${p}av)` }) + dustLayer + balls + twinkles;
  return `<svg class="frame" viewBox="-110 -110 220 220"><defs>${defs.join('')}</defs>${body}</svg>`;
}

// ---------- HTML ----------
const listA = ['双卫星沿主环公转：蓝星 14s/圈、金星反向 26s/圈', '整框陀螺微摆 ±5°（7s 往复）', '主环辉光与彗尾呼吸（4.6s）'];
const listB = ['三段弧差速旋转：36s / 28s / 22s（中外环反向）', '端点能量珠随弧巡游', '环组整体呼吸（4.6s）'];
const listC = ['粒子环 90s 极慢漂移', '六粒星尘错峰闪烁（2.6s 循环）', '三颗发光珠脉动 + 星云吐纳'];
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
<title>头像框动效方案预览</title>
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
svg.gyro{animation:gyro 7s ease-in-out infinite alternate}
@keyframes gyro{from{transform:rotateY(-5deg)}to{transform:rotateY(5deg)}}
.breathe{animation:breathe 4.6s ease-in-out infinite}
@keyframes breathe{0%,100%{opacity:1}50%{opacity:.88}}
.nebPulse{animation:breathe 6s ease-in-out infinite}
.motionList{font-size:12px;color:#4a4f5c;line-height:1.8;margin:2px 0 0;padding-left:18px}
.note{margin-top:26px;background:#fff;border-radius:14px;padding:16px 18px;font-size:12.5px;color:#4a4f5c;line-height:1.9;box-shadow:0 4px 16px rgba(28,32,45,.06)}
.note b{color:#1c1e24}
</style>
</head>
<body>
<div class="wrap">
<h1>头像框动效方案预览</h1>
<p class="sub">上：静态（同构图）｜ 下：动效版。所有动效（旋转 / 透明度 / 缩放）均为 ArkUI 原生属性动画可 1:1 复刻的子集，实装不需要 Lottie 或序列帧。</p>
<div class="grid">
${col('A 轨道卫星环', frameA('a0', false), frameA('a1', true), listA)}
${col('B 三环足迹', frameB('b0', false), frameB('b1', true), listB)}
${col('C 粒子星尘', frameC('c0', false), frameC('c1', true), listC)}
</div>
<div class="note">
<b>实现路线（App 端）</b>：主材质为静态资产（辉光烤在图里），动的是薄层——卫星层整体旋转、三弧层差速旋转、粒子层慢旋 + 闪烁层。旋转/透明度/缩放都是 GPU 属性动画，开销极低。<br>
<b>性能护栏</b>：页面不可见即暂停动画（onPageShow/onPageHide + 可见性监听），回前台恢复；系统开启「减弱动态效果」时自动退化为静态。<br>
<b>A 款动效取舍</b>：卫星从「倾斜椭圆轨道上的静态点」改为「沿主环公转的双星」——沿倾斜椭圆跑会从头像脸上穿过，观感不对；倾斜轨道保留为静态纵深装饰。
</div>
</div>
</body>
</html>
`;
writeFileSync(join(OUT, 'motion-preview.html'), html);
console.log('已生成', join(OUT, 'motion-preview.html'));
