// 独立视频播放器页（router 壳）：main_pages.json「pages/VideoPlayerPage」入口，
// 服务非 Navigation 栈的入口（路由壳详情页 / 分享链接冷启动等）。
// 与 VideoPlayerDestination 同为独立页面：参数经 utils/nav 的意图通道传入，返回走 router。
// overlay-back-guard: exempt —— 本页本身就是全屏播放器，返回退出该页即正确行为，
//                      没有宿主内容需要留在原地，故不登记 overlayBackGuard。
// 沉浸式（UX 测试项·导航条 4)：全屏播放期间隐藏底部导航条（手势指示条 + 三键栏），
// 状态栏保留（右上角关闭按钮仍可读）；离开本页自动恢复，隐藏期间系统支持底部上滑唤出。
import { VideoViewer } from '../components/VideoViewer';
import { takeVideoPlayerIntent, VideoPlayerIntent } from '../utils/nav';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'VideoPlayerPage';

@Entry
@Component
struct VideoPlayerPage {
  @State url: string = '';
  @State poster: string = '';
  // 状态栏避让：让右上角关闭按钮落在状态栏之下（窗口是全屏沉浸式布局）
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;

  aboutToAppear(): void {
    const intent: VideoPlayerIntent | null = takeVideoPlayerIntent();
    if (intent !== null) {
      this.url = intent.url;
      this.poster = intent.poster;
    }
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
    Stack() {
      if (this.url.length > 0) {
        VideoViewer({
          url: this.url,
          poster: this.poster,
          onClose: (): void => { this.getUIContext().getRouter().back(); },
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
    .padding({ top: this.statusBarHeight })
  }
}