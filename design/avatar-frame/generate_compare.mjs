// 有据 · 头像挂件框对比图生成器
// 用法：node design/avatar-frame/generate_compare.mjs
// 输出：design/avatar-frame/compare-ABC.svg（三列：每列上=上一轮 v2，下=本轮 v3）
// 每轮精修固定产出对比图（用户 2026-11-30 要求）。
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { orbitalInner, threeRingInner, particleInner } from './generate_frames.mjs';

const __dirname = dirname(fileURLToPath(import.meta.url));

const COLS = [
  { title: 'A · 轨道卫星环', inner: v => orbitalInner(v) },
  { title: 'B · 三环足迹', inner: v => threeRingInner(v) },
  { title: 'C · 粒子星尘环', inner: v => particleInner(v) },
];
const COLW = 230;
let inner = '';
COLS.forEach((col, idx) => {
  const x0 = idx * COLW;
  inner += `<text x="${x0 + 115}" y="22" text-anchor="middle" font-size="15" font-weight="600" fill="#1A1A2E" font-family="sans-serif">${col.title}</text>`;
  [['上一轮 v2', 2, 32], ['本轮 v3', 3, 290]].forEach(([label, v, y]) => {
    inner += `<svg x="${x0 + 5}" y="${y}" width="220" height="220" viewBox="-110 -110 220 220">${col.inner(v)}</svg>`;
    inner += `<text x="${x0 + 115}" y="${y + 236}" text-anchor="middle" font-size="13" fill="${label.includes('v3') ? '#1A1A2E' : '#888890'}" font-family="sans-serif">${label}</text>`;
  });
});
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="690" height="545" viewBox="0 0 690 545">\n<rect width="690" height="545" fill="#FFFFFF"/>\n${inner}\n</svg>\n`;
writeFileSync(join(__dirname, 'compare-ABC.svg'), svg);
console.log(`对比图已更新：${join(__dirname, 'compare-ABC.svg')}`);
