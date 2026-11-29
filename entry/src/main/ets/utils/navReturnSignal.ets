// 页面返回信号（单一出处）：宿主页 onPageShow 自增，目标按钮据此复位图标形态。
//
// 背景：跳转类图标（设置/合集/行内 chevron 等）点击后第二形态要**持久保持**到用户回到
// 本页，不能在 420ms 后自己回弹。回到本页的唯一可靠时机是宿主页 onPageShow（router 返回、
// TabContent 常驻页不重建组件），因此用 AppStorage 计数值广播「我回来了」。
// 复位必须在页面可见后播放：后台复位会直接跳变，真机反馈生硬（同 systemNoticeReturnSignal）。
//
// 键名 'navReturnSignal' 与 design.md §5.2 契约一致，勿改名。

const NAV_RETURN_SIGNAL_KEY: string = 'navReturnSignal';

export function bumpNavReturnSignal(): void {
  const cur: number = AppStorage.get<number>(NAV_RETURN_SIGNAL_KEY) ?? 0;
  AppStorage.setOrCreate<number>(NAV_RETURN_SIGNAL_KEY, cur + 1);
}