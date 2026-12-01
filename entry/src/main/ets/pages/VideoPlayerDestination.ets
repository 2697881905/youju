// 独立视频播放器页（Navigation 壳）：承接 Navigation 栈里的 pushPathByName('VideoPlayer')。
//
// 解耦要点：播放器不再以「页内浮层」形式挂在帖子详情等宿主页面里（那会与宿主布局、
// 返回守卫、状态机耦合，并且整屏图层会参与宿主列布局），而是作为独立页面存在：
// - 播放参数只经导航参数传入，页面对宿主一无所知；
// overlay-back-guard: exempt —— 本页本身就是全屏播放器，没有「底下的宿主内容」要返回；
//                      系统返回手势/返回键直接 pop 该页即正确行为，故不登记 overlayBackGuard。
// - 页面卸载即销毁播放器，音频必然停止，无需宿主额外停播。
// 沉浸式（UX 测试项·导航条 4)：全屏播放期间隐藏底部导航条（手势指示条 + 三键栏），
// 状态栏保留（右上角关闭按钮仍可读）；离开本页自动恢复，隐藏期间系统支持底部上滑唤出。
import { VideoViewer } from '../components/VideoViewer';
import { getMainNavStack, VideoPlayerNavParams } from '../utils/navigationTransition';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'VideoPlayerDestination';

@Component
export struct VideoPlayerDestination {
  @State url: string = '';
  @State poster: string = '';
  // 状态栏避让：让右上角关闭按钮落在状态栏之下（窗口是全屏沉浸式布局）
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;

  private close(): void {
    const nav: NavPathStack | null = getMainNavStack();
    if (nav !== null) {
      nav.pop();
    }
  }

  aboutToAppear(): void {
    this.setBottomNavBarsHidden(true);
  }

  aboutToDisappear(): void {
    this.setBottomNavBarsHidden(false);
  }

  // 隐藏/恢复底部导航条：'navigationIndicator' = 手势指示条、'navigation' = 三键栏
  // （@ohos.window setSpecificSystemBarEnabled @since 11）。官方语义：enable=false 隐藏，
  // 系统自动支持从底部上滑恢复显示；仅在全屏/最大化主窗口生效
  // （EntryAbility 已 setWindowLayoutFullScreen(true)）。失败静默降级，不影响播放主功能。
  private setBottomNavBarsHidden(hidden: boolean): void {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (!ctx) {
        return;
      }
      window.getLastWindow(ctx).then((win: window.Window): void => {
        win.setSpecificSystemBarEnabled('navigationIndicator', !hidden, true).catch((e: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, 'set navigationIndicator failed: %{public}s', e.message);
        });
        win.setSpecificSystemBarEnabled('navigation', !hidden, true).catch((e: BusinessError): void => {
          hilog.warn(DOMAIN, TAG, 'set navigation failed: %{public}s', e.message);
        });
      }).catch((e: BusinessError): void => {
        hilog.warn(DOMAIN, TAG, 'getLastWindow failed: %{public}s', e.message);
      });
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setBottomNavBarsHidden threw: %{public}s', (e as Error).message);
    }
  }

  build() {
    NavDestination() {
      // 黑底铺满整页：视频 Contain 留边（含状态栏避让区）时观感与全屏播放一致
      Stack() {
        if (this.url.length > 0) {
          VideoViewer({
            url: this.url,
            poster: this.poster,
            onClose: (): void => { this.close(); },
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Black)
      .padding({ top: this.statusBarHeight })
    }
    .hideTitleBar(true)
    .backgroundColor(Color.Black)
    .onReady((ctx: NavDestinationContext) => {
      const param: VideoPlayerNavParams = ctx.pathInfo.param as VideoPlayerNavParams;
      if (param === undefined || param === null || typeof param.url !== 'string') {
        return;
      }
      this.url = param.url;
      this.poster = typeof param.poster === 'string' ? param.poster : '';
    })
  }
}