// 主环贴合度对比图：左=旧半径 r64（悬浮），右=新半径 r56.5（贴合头像边缘 52）
// 产出 render/compare-radius.svg + .png
import { writeFileSync } from 'node:fs';
import { execSync } from 'node:child_process';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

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

function frameA(p, ringR) {
  const defs = [`<radialGradient id="${p}av" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#FFD9E0"/><stop offset="1" stop-color="#F8899F"/></radialGradient>`,
    `<filter id="${p}b5" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="5"/></filter>`,
    `<filter id="${p}b9" x="-90%" y="-90%" width="280%" height="280%"><feGaussianBlur stdDeviation="9"/></filter>`,
    `<radialGradient id="${p}s1" cx="0.35" cy="0.3" r="0.9"><stop offset="0" stop-color="#7FB5F5"/><stop offset="1" stop-color="#2E62D8"/></radialGradient>`,
    `<linearGradient id="${p}gA" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#6E9BFF"/><stop offset="0.4" stop-color="#00C6FB"/><stop offset="0.75" stop-color="#2EE6D6"/><stop offset="1" stop-color="#8A7BFF"/></linearGradient>`];
  const el = [];
  el.push(tag('circle', { r: ringR, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 12, filter: `url(#${p}b5)`, opacity: 0.28 }));
  let core = '';
  for (let i = 0; i < 110; i++) {
    const a0 = i / 110 * 360, a1 = (i + 1) / 110 * 360;
    const q0 = polar(ringR, a0), q1 = polar(ringR, a1);
    core += tag('path', { d: `M ${q0[0].toFixed(1)} ${q0[1].toFixed(1)} A ${ringR} ${ringR} 0 0 1 ${q1[0].toFixed(1)} ${q1[1].toFixed(1)}`, fill: 'none', stroke: rgb(sample(STOPS, (i + 0.5) / 110)), 'stroke-width': 7 });
  }
  el.push(core);
  el.push(tag('circle', { r: ringR - 3.7, fill: 'none', stroke: '#062E6E', 'stroke-width': 0.7, opacity: 0.28 }));
  el.push(tag('circle', { r: ringR + 3.7, fill: 'none', stroke: '#9FBFFF', 'stroke-width': 0.7, opacity: 0.3 }));
  const h0 = polar(ringR, -12), h1 = polar(ringR, -96), h2 = polar(ringR, 28), h3 = polar(ringR, 118);
  el.push(tag('path', { d: `M ${h0[0].toFixed(1)} ${h0[1].toFixed(1)} A ${ringR} ${ringR} 0 0 0 ${h1[0].toFixed(1)} ${h1[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.6, opacity: 0.5, 'stroke-linecap': 'round' }));
  el.push(tag('path', { d: `M ${h2[0].toFixed(1)} ${h2[1].toFixed(1)} A ${ringR} ${ringR} 0 0 1 ${h3[0].toFixed(1)} ${h3[1].toFixed(1)}`, fill: 'none', stroke: '#FFFFFF', 'stroke-width': 1.6, opacity: 0.16, 'stroke-linecap': 'round' }));
  // 背轨
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 0 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.6, opacity: 0.55 }));
  // 头像
  el.push(tag('circle', { r: 52, fill: `url(#${p}av)` }));
  // 前轨
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#8FB6F8', 'stroke-width': 1.8, opacity: 0.85 }));
  el.push(tag('path', { d: 'M 73.08 -32.53 A 80 30 -24 0 1 -73.08 32.53', fill: 'none', stroke: '#FFFFFF', 'stroke-width': 2.2, opacity: 0.5, 'stroke-dasharray': '1.5 9' }));
  // 辉光
  el.push(tag('circle', { r: ringR, fill: 'none', stroke: `url(#${p}gA)`, 'stroke-width': 15, filter: `url(#${p}b9)`, opacity: 0.4 }));
  // 蓝星（θ=60，前半程）
  const s0 = [80 * Math.cos(Math.PI / 3) * 0.9135 + 30 * Math.sin(Math.PI / 3) * 0.4067, -80 * Math.cos(Math.PI / 3) * 0.4067 + 30 * Math.sin(Math.PI / 3) * 0.9135];
  el.push(tag('g', { transform: `translate(${s0[0].toFixed(1)} ${s0[1].toFixed(1)})` },
    tag('circle', { r: 20, fill: '#7FB5F5', opacity: 0.32, filter: `url(#${p}b9)` })
    + tag('circle', { r: 7.5, fill: `url(#${p}s1)` })
    + tag('circle', { cx: -2.3, cy: -2.3, r: 2.2, fill: '#FFFFFF', opacity: 0.9 })));
  return `<svg x="0" y="0" width="330" height="330" viewBox="-110 -110 220 220"><defs>${defs.join('')}</defs>${el.join('')}</svg>`;
}

const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="760" height="430" viewBox="0 0 760 430">
<rect width="760" height="430" fill="#FFFFFF"/>
<text x="205" y="42" text-anchor="middle" font-size="20" font-family="PingFang SC, sans-serif" fill="#8A90A0">旧 · 主环 r64（悬浮）</text>
<text x="555" y="42" text-anchor="middle" font-size="20" font-family="PingFang SC, sans-serif" fill="#3567D6">新 · 主环 r56.5（贴合）</text>
<g transform="translate(40 55)">${frameA('o', 64)}</g>
<g transform="translate(390 55)">${frameA('n', 56.5)}</g>
<line x1="380" y1="70" x2="380" y2="400" stroke="#E3E6EE" stroke-width="1"/>
</svg>
`;
writeFileSync(join(HERE, 'render/compare-radius.svg'), svg);
execSync(`"${CHROME}" --headless=new --disable-gpu --no-sandbox --hide-scrollbars --screenshot="${join(HERE, 'render/compare-radius.png')}" --window-size=760,430 "file://${join(HERE, 'render/compare-radius.svg')}"`, { stdio: 'pipe', timeout: 60000 });
console.log('已生成', join(HERE, 'render/compare-radius.png'));
