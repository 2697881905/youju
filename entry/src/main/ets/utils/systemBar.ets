// 系统栏内容色的"补设"通道：HDS 标题栏在挂载期与滚动特效回位（滚回顶部）时会回写
// 系统栏属性，把应用按自身主题显式设置的 statusBarContentColor/isStatusBarLightIcon
// 覆盖成按**系统**深浅渲染（系统深+应用浅的组合态下渲成白色，浅色画布上不可见——
// 真机实证 2026-10-25，两次复现）。SDK 无关停该联动的人口（只有整体隐藏的 hideStatusBar），
// 只能在每次被覆盖后补设。入口统一收敛在此：滚动宿主在"偏移回到 0"时调
// requestSystemBarRefresh()，400ms 去抖后由 EntryAbility 注册的刷新器补设一次
//（必须晚于 HDS 的回写帧，立即补设会被下一帧覆盖——同挂载期 3s 补设的教训）。
import { window } from '@kit.ArkUI';
import { isDarkMode } from './theme';

let refresher: (() => void) | null = null;
// 多段连发时刻：HDS 的回写发生在回弹沉降后、时刻不定（真机两次复现分别在 <0.6s 与 ~2.9s，
// 路由页挂载/转场实测可能更晚）。短闪用 32/120ms 抢在肉眼可辨前恢复，尾部 4.5/6/8s
// 兜住晚回写；HDS 回写只发生一次，连发不会互相打架。
const REFRESH_SHOTS_MS: number[] = [32, 120, 400, 1000, 1800, 3000, 4500, 6000, 8000];
let pendingTimers: number[] = [];


// HdsNavigation/HdsNavDestination 页面级固定主题内容色（systemBarStyle 双态同值）：
// HDS 会在挂载期与滚动回位时回写系统栏内容色——按**系统**深浅而非应用主题渲染（见文件头
// 真机实证），系统深+应用浅组合态下浅色画布上白字不可见，云测判定「信息文本与背景色
// 对比度小于3」（Mate X7 2026-12-01 隐私政策页/帖子详情页两次失败）。
// 显式传双态同值后，HDS 的任何回写都落在主题色上：纯黑/纯白 vs 画布对比度 >15，稳过 ≥3。
// 全站 HdsNavigation 页统一挂载（PublishPageShell 2026-12-01 先例推广）。
export function fixedThemeBarStyle(): window.SystemBarStyle {
  const dark: boolean = isDarkMode();
  return { statusBarContentColor: dark ? '#FFFFFFFF' : '#FF000000' } as window.SystemBarStyle;
}

export function setSystemBarRefresher(fn: () => void): void {
  refresher = fn;
}

export function requestSystemBarRefresh(): void {
  for (const t of pendingTimers) {
    clearTimeout(t);
  }
  pendingTimers = [];
  for (const delay of REFRESH_SHOTS_MS) {
    const id: number = setTimeout((): void => {
      if (refresher !== null) {
        refresher();
      }
      pendingTimers = pendingTimers.filter((t: number): boolean => t !== id);
    }, delay) as number;
    pendingTimers.push(id);
  }
}
