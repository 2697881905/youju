import { AbilityConstant, UIAbility, Want, ConfigurationConstant, Configuration } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import web_webview from '@ohos.web.webview';
import settings from '@ohos.settings';
import { initNavModeWatcher, refreshNavMode, refreshBottomNavInset } from '../utils/navMode';
import { initBreakpointCenter } from '../utils/breakpointCenter';
import { initSessionStore } from '../utils/sessionStore';
import { stepCheckStore } from '../utils/stepCheckStore';
import { initThemeContext, loadThemeFromPrefs, applyLaunchTheme, applySystemFollowMode, isDarkMode } from '../utils/theme';
import { setSystemBarRefresher } from '../utils/systemBar';
import { enqueuePushRoute, readPushRoute, readDeepLinkRoute } from '../utils/push';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  // 主窗口引用：主题切换时重设导航条/状态栏背景
  private winStage: window.WindowStage | null = null;
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // Web 引擎预初始化（官方性能清单，@ohos.web.webview @since 9）：后台异步加载内核并预连
    // 常访站点——首次进入隐私政策/用户协议页（Web 加载托管声明）时不再同步初始化引擎，
    // 消除转场卡顿（云测「性能·卡顿率」项，2026-12-03）。主线程调用、应用生命周期一次。
    web_webview.WebviewController.initializeWebEngine();
    // 登录态水合必须最先执行：早于任何页面/模块的 AppStorage 读取。
    // PersistentStorage 在覆盖安装后的冷启动读不回旧文件（详见 utils/sessionStore.ets 头注释），
    // 会话改由 dataPreferences 独立文件恢复；此处传双上下文（应用级存会话，ability 级定位旧文件迁移）。
    initSessionStore(this.context.getApplicationContext(), this.context);
    initThemeContext(this.context.getApplicationContext());
    // 系统栏补设通道（见 utils/systemBar.ets）：滚动回顶时由各页触发去抖补设
    setSystemBarRefresher((): void => { this.applySystemBarColor(); });
    stepCheckStore.init(this.context.getApplicationContext());
    loadThemeFromPrefs();
    const sysDark: boolean = Number(this.context.config.colorMode) === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', sysDark);
    // 统一由 applyLaunchTheme 应用主题：跟随系统时显式交还系统接管，
    // 清除历史残留的强制模式，避免与 isDarkMode 标记错位（浅色 app + 深色底栏）。
    applyLaunchTheme();
    // 冷启动可能来自「点击通知」：把服务端透传的路由意图落盘，等 Index 就绪后消费跳转。
    this.consumePushWant(want);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
  }

  // 应用已在前台/后台存活时点击通知走这里（单实例模式）。不重走 onCreate，
  // 只更新待处理路由信号，由 Index 的监听回调消费。
  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.consumePushWant(want);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onNewWant');
  }

  // 取出的推送意图写入 AppStorage 并递增序号。非推送来源（普通冷启动）时 readPushRoute 返回 null，
  // 再试 youju:// deep link（分享落地页「去有据看看」按钮拉起）——两者共用待处理路由通道，
  // Index 侧消费逻辑不变（冷启动由 startInit 补消费，热启动由 Index 的 @Watch 实时消费）。
  private consumePushWant(want: Want): void {
    const route = readPushRoute(want);
    if (route !== null) {
      enqueuePushRoute(route);
      return;
    }
    const link = readDeepLinkRoute(want);
    if (link !== null) {
      enqueuePushRoute(link);
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const sysDark: boolean = Number(newConfig.colorMode) === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', sysDark);
    const follow: boolean = AppStorage.get<boolean>('followSystem') ?? true;
    if (follow) {
      // 跟随系统：强改窗口颜色模式后再交还系统接管，修复「切回浅色残留深色」（审核反馈问题2）。
      // applySystemFollowMode 内部按系统深浅变化标记去重，setColorMode 回派的重入回调会跳过，不会递归。
      applySystemFollowMode(sysDark);
    }
    // 深浅切换后重设导航条/状态栏背景色
    this.applySystemBarColor();
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');
    this.winStage = windowStage;
    // 导航方式检测（三键/悬浮球/手势）：settings 'float_navigation_info' + 变化监听。
    // 尽早初始化，保证首帧前 AppStorage 已有 navMode；内部全兜底，任何失败不影响启动。
    initNavModeWatcher(this.context);
    // 全局断点中心：全 app 唯一的窗口尺寸监听（sm/md/lg + 折叠态写 AppStorage）。
    // 宽屏形态（消息双栏）与卡片列数统一消费它；失败静默降级为 sm。
    initBreakpointCenter(this.context);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // 窗口创建完成后再切全屏布局：loadContent 前 getMainWindowSync 会抛 1300002（窗口状态异常），
      // 此前在 onWindowStageCreate 直接取主窗口设置的代码实际从未生效——底部因此一直是系统
      // 按深浅模式着色的导航区（浅色白条/深色黑条），内容滚不进最底部 2mm。
      // 先 setWindowLayoutFullScreen(true) 再补系统栏配色（全屏切换可能重置系统栏状态）。
      try {
        const win = windowStage.getMainWindowSync();
        win.setWindowLayoutFullScreen(true)
          .then(() => {
            this.applySystemBarColor();
          })
          .catch(() => {
            // 全屏切换失败不阻断：直接补系统栏配色（部分设备全屏后无需额外设置）
            this.applySystemBarColor();
          });
        // ⚠️ HDS 标题栏/系统层在挂载期会回写系统栏属性，把首帧的设置覆盖掉（真机实证
        // 2026-10-25：首帧调用返回 OK 但图标仍按系统深浅渲白，首帧后 3s 补设一次即恢复）。
        // 该补设与 onForeground / onConfigurationUpdate 的重设共同覆盖后续窗口状态变化。
        setTimeout((): void => {
          this.applySystemBarColor();
        }, 3000);
      } catch (e) {
        this.applySystemBarColor();
      }
    });
  }

  // 顶部/底部系统栏区域的底色治理（窗口为全屏沉浸式：setWindowLayoutFullScreen(true)）：
  // - 手势导航下 navigationBarColor 不生效（官方论坛确认，仅三键导航可着色），该区域默认
  //   透传「窗口背景色」，而窗口背景默认黑色 → 全屏内容未铺满物理屏底时底部露出黑带，截断卡片。
  // - 正确做法：窗口背景色 = 主题画布色（与 ColorTokens.canvas 浅 #FFFFFF / 深 #121212 一致），
  //   两条系统栏都设透明，让页面背景与内容一路铺到物理屏上下沿，消除上下横带。
  // - 各页负责自己让出状态栏高度（pages/Index 统一写 AppStorage['statusBarHeight']，
  //   路由页在根节点或顶栏加 padding），否则全屏下标题会被状态栏区域盖住。
  private applySystemBarColor(): void {
    if (this.winStage === null) {
      return;
    }
    const dark: boolean = isDarkMode();
    // 与 ColorTokens.canvas（浅 #FFFFFF / 深 #121212）保持一致
    const barColor: string = dark ? '#FF121212' : '#FFFFFFFF';
    // 状态栏/导航条内容色必须显式跟随应用主题（审核问题④：仅设背景色时内容由系统按
    // 「系统深浅」自选，应用内主题与系统深浅不一致时就出现浅底白字/深底黑字（对比度 1.1 < 3）。
    // 纯黑/纯白 vs 画布色对比度均 > 15，稳过 ≥3 要求。
    const barContentColor: string = dark ? '#FFFFFFFF' : '#FF000000';
    try {
      const win = this.winStage.getMainWindowSync();
      win.setWindowBackgroundColor(barColor);
      win.setWindowSystemBarProperties({
        // 上下两条系统栏统一设透明：窗口背景色（= 主题画布色）+ 各页自身背景一路铺到物理屏上下沿，
        // 系统不再额外画一条自己的色带。
        // 顶部此前是 barColor（不透明画布色），在全屏布局下有两个后果：
        //   1) 它会盖住画到状态栏下面的页面内容 —— 例如收藏夹管理页的标题上半截被截断；
        //   2) 下拉通知栏时，这条系统色带不随页面一起变暗/虚化，顶部就出现一条有轻微色差的横带。
        // 透明后该区域显示的就是页面自己的背景，随页面一起响应，两处现象一并消除。
        // 内容色之外还必须显式给**图标**开关（真机实证 2026-10-25）：statusBarContentColor
        // 只染住了时间等文字，右侧信号/WiFi/电池图标仍按系统默认渲成白色（浅色模式白底上
        // 不可见）。isStatusBarLightIcon(@since 7) 才是图标的语义位，按主题显式设：
        // 浅色 false=深色图标 / 深色 true=浅色图标；两处同设，谁生效用谁。
        isStatusBarLightIcon: dark,
        isNavigationBarLightIcon: dark,
        navigationBarColor: '#00000000',
        navigationBarContentColor: barContentColor,
        statusBarColor: '#00000000',
        statusBarContentColor: barContentColor,
      }).then((): void => {
        hilog.info(DOMAIN, 'testTag', 'setWindowSystemBarProperties OK icon=%{public}s', String(dark));
      }).catch((e: Error): void => {
        // 系统栏着色失败记日志（排查期）：窗口背景色已兜底底部区域配色
        hilog.warn(DOMAIN, 'testTag', 'setWindowSystemBarProperties FAIL: %{public}s', JSON.stringify(e));
      });
    } catch (e) {
      // 窗口不可用时跳过（如页面销毁竞态），下次主题变化/前台恢复会重试
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // 导航方式可能在后台被切换（设置里切三键/手势后返回应用）：avoidAreaChange 在后台
    // 切换时不派发，且后台期的 AppStorage 写入不足以驱动可见重渲染 → 前台恢复时强制
    // 重读配置并重算避让量，挂了 @StorageLink('bottomNavInsetVp') 的贴底栏立即抬高。
    refreshNavMode(this.context);
    refreshBottomNavInset();
    // 前台恢复时直读系统当前深浅（后台切换深浅时 onConfigurationUpdate 可能不派发，
    // 缓存的 systemDark 是旧值 → 界面不跟随。用 context.config 保证拿到最新并走完整应用链路）
    const sysDark: boolean = Number(this.context.config.colorMode) === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', sysDark);
    const follow: boolean = AppStorage.get<boolean>('followSystem') ?? true;
    if (follow) {
      applySystemFollowMode(sysDark);
    } else {
      applyLaunchTheme();
    }
    // 主题可能已变（后台切换/手动开闭深色），重设导航条/状态栏背景色
    this.applySystemBarColor();
    // 暖前台回切：触发一次剪贴板分享链接检查（Index @Watch 消费；冷启动由 Index 侧显式触发，
    // 此处首次递增发生在 Index 挂载前后皆可，节流与去重由 utils/clipboardJump.ets 收口）
    const clipSeq: number = (AppStorage.get<number>('clipboardCheckSeq') ?? 0) as number;
    AppStorage.setOrCreate('clipboardCheckSeq', clipSeq + 1);
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}
