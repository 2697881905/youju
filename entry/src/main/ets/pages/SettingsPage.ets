// 设置页：分区结构（账号与安全 / 隐私 / 通用 / 关于）+ 退出登录 + 账号注销。
// 覆盖全部设置功能：编辑资料、账号绑定、内容审核台、拉黑管理、数据导出、隐私设置、通知设置、清除缓存、关于、隐私政策。

import { getIsAdmin, clearSession, getUserId } from '../utils/auth';
import { clearPushToken } from '../utils/push';
import { deactivateAccount, clearSearchHistory, exportUserData } from '../services/api';
import { safeShowToast } from '../utils/toast';
import { toggleDarkMode, setFollowSystem } from '../utils/theme';
import { buildPageTransition } from '../utils/styles';
import { SpaceTokens } from '../design/tokens/space';
import { barBottomReserve } from '../utils/cardTokens';
import { GroupCardStyle } from '../utils/groupCardStyle';
import { APP_VERSION_NAME } from '../utils/buildMode';
import { resolveSettingsIcon } from '../utils/settingsIcons';
import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { openAppGalleryDetail } from '../utils/storeRating';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import {
  buildPageTitleBarOptions,
  GlassTitleRow,
  GlassBarInsetRow,
} from '../design/components/HdsGlassBackSurface';
import { shareUserDataExport } from '../utils/dataExport';
import { bumpNavReturnSignal } from '../utils/navReturnSignal';
import { fixedThemeBarStyle } from '../utils/systemBar';

@Entry
@Component
export struct SettingsPage {
  @State isAdmin: boolean = getIsAdmin();
  // 登录态（持久化）：用于控制「退出登录 / 账号注销」这类对访客毫无意义的行显隐。
  // 用 @StorageLink 而不是 getUserId() —— 登录成功后返回本页，页面不会重建，
  // 只有 StorageLink 能触发刷新。
  @StorageLink('authUserId') authUserId: string = '';
  @StorageLink('isDarkMode') darkMode: boolean = false;
  @StorageLink('followSystem') followSystem: boolean = true;
  @State statusBarHeight: number = 0;
  // 交给 HdsNavigation.bindToScrollable，驱动顶栏渐变模糊
  private pageScroller: Scroller = new Scroller();
  // ListItemGroup 卡片底板统一样式（圆角/底色/裁剪三件套）；本页即全站基准
  private groupCard: GroupCardStyle = new GroupCardStyle();

  aboutToAppear(): void {
    this.isAdmin = getIsAdmin();
    this.loadStatusBarHeight();
  }

  // 本页自增返回信号：行内图标在从目标页返回时反向复位。
  // ⚠️ 必须在 onPageHide（离开/返回时）发——放在 onPageShow（进入页时）会让宿主 Index
  // 在不可见期间消费掉复位与反向动画，返回时就看不到反向过渡（真机实锤根因）。
  onPageHide(): void {
    bumpNavReturnSignal();
  }

  private async loadStatusBarHeight(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (!ctx) {
        return;
      }
      const win = await window.getLastWindow(ctx);
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.statusBarHeight = this.getUIContext().px2vp(area.topRect.height);
    } catch (e) {
      // 读取失败维持 0
    }
  }

  // 是否已登录（响应式读取，登录/登出后本页立即跟上）
  private loggedIn(): boolean {
    const v: string = (this.authUserId ?? '') as string;
    return v.length > 0 && v !== '0';
  }

  // 需登录的**页面型**设置项统一入口：未登录时不进目标页，就地引导登录。
  // 这里用 push（不是 replaceUrl）—— 设置页要留在路由栈里，登录或取消登录返回后仍在设置页。
  // 目标页自身也有一道 aboutToAppear 闸门（replaceUrl 兜底），两条一起才覆盖所有入口。
  private openGated(url: string): void {
    if (getUserId() === 0) {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/LoginPage' });
      return;
    }
    this.getUIContext().getRouter().pushUrl({ url: url });
  }

  // 需登录的**就地动作**（不跳页，如数据导出）：返回 false 表示已被拦截，调用方直接放弃。
  private gatedActionPassed(): boolean {
    if (getUserId() === 0) {
      safeShowToast(this.getUIContext(), { message: '请先登录后再使用' });
      this.getUIContext().getRouter().pushUrl({ url: 'pages/LoginPage' });
      return false;
    }
    return true;
  }

  // 退出登录：二次确认 → 清态 + 跳登录页 + toast
  private onLogoutClick(): void {
    this.getUIContext().showAlertDialog({
      title: '退出登录？',
      message: '退出后需重新登录才能使用有据。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: {
        value: '确定退出', fontColor: $r('app.color.semantic_red'),
        action: (): void => {
          // 先解绑推送 Token：解绑请求依赖鉴权 Header，必须在 clearSession 之前发出。
          // 失败也不阻断登出（内部已兜底），最多残留旧绑定，换号登录时会随 register 迁移。
          clearPushToken();
          clearSession();
          AppStorage.setOrCreate('authIsAdmin', false);
          safeShowToast(this.getUIContext(), { message: '已退出登录' });
          this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
        },
      },
    });
  }

  // 账号注销：第一层意图确认 → 第二层再次确认
  private onDeactivateClick(): void {
    this.getUIContext().showAlertDialog({
      title: '注销账号？',
      message: '注销后你的账号将被永久关闭，昵称/头像将被匿名化且不可恢复；你的帖子/评论将保留（匿名归属）。请谨慎操作。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '继续注销', fontColor: $r('app.color.semantic_red'), action: (): void => {
        this.getUIContext().showAlertDialog({
          title: '再次确认',
          message: '此操作不可恢复，确定要注销账号吗？',
          primaryButton: { value: '取消', action: (): void => {} },
          secondaryButton: { value: '确认注销', fontColor: $r('app.color.semantic_red'), action: (): void => { this.doDeactivate(); } },
        });
      } },
    });
  }

  private async doDeactivate(): Promise<void> {
    try {
      await deactivateAccount();
      clearPushToken();
      clearSession();
      AppStorage.setOrCreate('authIsAdmin', false);
      safeShowToast(this.getUIContext(), { message: '账号已注销' });
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 清除缓存：确认弹窗 → 清搜索历史（API） + toast
  private onClearCacheClick(): void {
    this.getUIContext().showAlertDialog({
      title: '清除缓存？',
      message: '将清除搜索历史等本地缓存数据，不影响你的帖子与账号。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '确定清除', action: async (): Promise<void> => {
        // 访客没有服务端搜索历史（该接口需鉴权，未登录调用必然 401）→ 直接按「已清除」收尾，
        // 不为清一个空缓存把人踢去登录页。
        if (getUserId() === 0) {
          safeShowToast(this.getUIContext(), { message: '缓存已清除' });
          return;
        }
        try {
          await clearSearchHistory();
          safeShowToast(this.getUIContext(), { message: '缓存已清除' });
        } catch (e) {
          safeShowToast(this.getUIContext(), { message: (e as Error).message });
        }
      } },
    });
  }

  // 给应用评分：拉起应用市场「有据」详情页；华为未开放直接写评价的公开接口，
  // 落详情页后由用户自行点「写评价」。跳转失败降级为手动搜索提示，不阻断页面。
  private async onRateClick(): Promise<void> {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) {
      safeShowToast(this.getUIContext(), { message: '请在应用市场搜索「有据」后进行评分' });
      return;
    }
    try {
      await openAppGalleryDetail(ctx as common.UIAbilityContext);
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '未能打开应用市场，请在应用市场搜索「有据」' });
    }
  }

  // 数据导出：确认弹窗 → 获取已鉴权 JSON → 写缓存文件并交由系统保存/分享。
  private onExportDataClick(): void {
    this.getUIContext().showAlertDialog({
      title: '导出数据',
      message: '将导出你的全部数据（个人信息、帖子、评论、收藏等），导出数据仅你本人可见。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '确认导出', action: async (): Promise<void> => {
        try {
          const data = await exportUserData();
          await shareUserDataExport(this.getUIContext(), data);
          safeShowToast(this.getUIContext(), { message: '数据导出文件已生成' });
        } catch (e) {
          // shareUserDataExport 已带阶段标记（[导出-文件]/[导出-分享面板]）；其余按网络阶段标注
          const msg: string = (e as Error).message ?? '';
          safeShowToast(this.getUIContext(), { message: msg.startsWith('[导出-') ? msg : '[导出-网络] ' + msg });
        }
      } },
    });
  }

  // 标题栏：官方玻璃返回键 + stackBuilder 只放「设置」。
  // 状态栏避让交给 avoidLayoutSafeArea(true)；内容侧 enableComponentSafeArea(false)，
  // 由列表首位占位 ListItem 补回「状态栏 + 栏高」。
  private settingsTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.settingsTitleRow(); },
    });
  }

  @Builder
  settingsTitleRow(): void {
    GlassTitleRow({ title: '设置' });
  }

  @Builder
  sectionRow(icon: string, title: string, onTap: () => void): void {
    ListItem() {
      // 跳页入口：形态保持到从目标页返回（返回信号复位）。
      SettingsRow({ icon: icon, title: title, onTap: onTap, persistToReturn: true })
    }
  }

  build() {
    HdsNavigation() {
      Column() {
        List({ space: 8, scroller: this.pageScroller }) {
          // 穿底让位：状态栏 + MINI 栏高（顶栏已不占布局）
          ListItem() {
            GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
          }

          // ===== 账号与安全 =====
        ListItem() {
          Text('账号与安全')
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: SpaceTokens.pageCompact, top: 8 })
        }

        ListItemGroup() {
          this.sectionRow('phone', '账号绑定', (): void => {
            this.openGated('pages/AccountBindingPage');
          })
          if (this.isAdmin) {
            this.sectionRow('book', '举报中心', (): void => {
              this.openGated('pages/ReportAdminPage');
            })
          }
          this.sectionRow('block', '拉黑管理', (): void => {
            this.openGated('pages/BlocklistPage');
          })
          this.sectionRow('export', '数据导出', (): void => {
            if (this.gatedActionPassed()) {
              this.onExportDataClick();
            }
          })
        }
        .attributeModifier(this.groupCard)

        // ===== 隐私 =====
        ListItem() {
          Text('隐私')
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: SpaceTokens.pageCompact, top: 8 })
        }

        ListItemGroup() {
          this.sectionRow('lock', '隐私设置', (): void => {
            this.openGated('pages/PrivacySettingsPage');
          })
          this.sectionRow('bell', '通知设置', (): void => {
            this.openGated('pages/NotificationSettingsPage');
          })
        }
        .attributeModifier(this.groupCard)

        // ===== 通用 =====
        ListItem() {
          Text('通用')
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: SpaceTokens.pageCompact, top: 8 })
        }

        ListItemGroup() {
          ListItem() {
            Row({ space: 12 }) {
              SymbolGlyph(resolveSettingsIcon('system'))
                .fontSize(22)
                .fontColor([$r('app.color.ds_icon')])
              Column({ space: 2 }) {
                Text('跟随系统')
                  .fontSize(16).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_primary'))
                Text('关闭后可手动选择深浅模式')
                  .fontSize(12).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.followSystem })
                .onChange((on: boolean): void => {
                  if (on === this.followSystem) {
                    return;
                  }
                  setFollowSystem(on);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
          }

          ListItem() {
            Row({ space: 12 }) {
              SymbolGlyph(resolveSettingsIcon('dark'))
                .fontSize(22)
                .fontColor([$r('app.color.ds_icon')])
              Column({ space: 2 }) {
                Text('深色模式')
                  .fontSize(16).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_primary'))
                Text('关闭后使用浅色主题')
                  .fontSize(12).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.darkMode })
                .enabled(!this.followSystem)
                .opacity(!this.followSystem ? 1 : 0.4)
                .onChange((on: boolean): void => {
                  if (this.followSystem || on === this.darkMode) {
                    return;
                  }
                  toggleDarkMode(on);
                })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 14, bottom: 14 })
          }

          ListItem() {
            // 就地动作（不跳页）：保持瞬时两段窗口，不等待返回信号。
            SettingsRow({
              icon: 'trash',
              title: '清除缓存',
              persistToReturn: false,
              onTap: (): void => { this.onClearCacheClick(); },
            })
          }
        }
        .attributeModifier(this.groupCard)

        // ===== 关于 =====
        ListItem() {
          Text('关于')
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
            .padding({ left: SpaceTokens.pageCompact, top: 8 })
        }

        ListItemGroup() {
          this.sectionRow('book', '关于有据 · 版本 ' + APP_VERSION_NAME, (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/AboutPage' });
          })
          this.sectionRow('book', '给有据评分', (): void => {
            this.onRateClick();
          })
          this.sectionRow('policy', '隐私政策', (): void => {
            this.getUIContext().getRouter().pushUrl({ url: 'pages/PrivacyPage' });
          })
        }
        .attributeModifier(this.groupCard)

        // ===== 退出登录 / 账号注销 =====
        if (this.loggedIn()) {
          ListItemGroup() {
            ListItem() {
              SettingsRow({
                icon: 'logout',
                title: '退出登录',
                titleColor: $r('app.color.semantic_red'),
                persistToReturn: false,
                onTap: (): void => { this.onLogoutClick(); },
              })
            }

            ListItem() {
              SettingsRow({
                icon: 'trash',
                title: '账号注销',
                titleColor: $r('app.color.semantic_red'),
                showChevron: false,
                persistToReturn: false,
                onTap: (): void => { this.onDeactivateClick(); },
              })
            }
          }
          .attributeModifier(this.groupCard)
        }
        // 底部滚动余量：以 ListItem 形式垫底（Blank 参与 List 的 items 布局与滚动范围）。
        // ⚠️ 不能用 List 的 padding bottom 垫底：List 的 padding 是视口内边距、不参与滚动范围，
        // 惰性渲染下落在 padding 区内的末组项会被裁剪不实例化——2026-12-02 用户实测「列表滚到
        // 顶部也看不到隐私政策等选项」实锤（dump 无该行、滚动终点钳制在 padding 上方）。
        // Scroll 页不受此限（Scroll 的 padding 参与滚动，隐私/通知设置页 padding 垫底已验证生效）。
        ListItem() {
          Column() {
            Blank().width('100%').height(barBottomReserve())
          }
          .width('100%')
        }
      }
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .layoutWeight(1)
      .width('100%')
      .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 8 })
      .scrollBar(BarState.Off);
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.settingsTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition());
  }
}
// 设置行：图标点击动画内置在组件里（每个实例各自一份动画窗口/点击锁，
// 只弹被点的那一行；共享一个 @State 会让所有行同时跳）。
@Component
struct SettingsRow {
  icon: string = '';
  title: string = '';
  titleColor: ResourceColor = $r('app.color.text_primary');
  showChevron: boolean = true;
  // 跳页行：形态保持到从目标页返回；瞬时行（清除缓存/退出登录/注销）保持短窗口。
  persistToReturn: boolean = true;
  onTap: () => void = (): void => {};

  // 图标持久两态：跳页期间保持第二形态（book 切实心、chevron 切圆底），返回信号才反向复位。
  @State iconMorph: boolean = false;
  @State iconAnimActive: boolean = false;
  // 返回信号（本页 onPageShow 自增）：只复位 morph 中的那一行。
  @StorageLink('navReturnSignal') @Watch('onNavReturn') navReturnSignal: number = 0;
  private tapLocked: boolean = false;
  // 正向窗口（420ms）：只关闭 Replace 播放窗口，形态保持。
  private animTimer: number = -1;
  // 反向段：返回转场（320ms）后切回基础形态，再 420ms 关窗口解锁。
  private returnTimer: number = -1;
  private animReverseTimer: number = -1;
  // 跳页延迟一档，先让形态变化可见。
  private actionTimer: number = -1;

  aboutToDisappear(): void {
    if (this.animTimer >= 0) {
      clearTimeout(this.animTimer);
      this.animTimer = -1;
    }
    if (this.returnTimer >= 0) {
      clearTimeout(this.returnTimer);
      this.returnTimer = -1;
    }
    if (this.animReverseTimer >= 0) {
      clearTimeout(this.animReverseTimer);
      this.animReverseTimer = -1;
    }
    if (this.actionTimer >= 0) {
      clearTimeout(this.actionTimer);
      this.actionTimer = -1;
    }
  }

  private onNavReturn(): void {
    if (!this.persistToReturn || !this.iconMorph) {
      return;
    }
    if (this.returnTimer >= 0) {
      clearTimeout(this.returnTimer);
    }
    // 返回转场（320ms）结束后再切形态，反向 Replace 才在页面可见时播放。
    this.returnTimer = setTimeout((): void => {
      this.returnTimer = -1;
      if (!this.iconMorph) {
        return;
      }
      this.iconMorph = false;
      this.iconAnimActive = true;
      this.animReverseTimer = setTimeout((): void => {
        this.animReverseTimer = -1;
        this.iconAnimActive = false;
        this.tapLocked = false;
      }, 420);
    }, 320);
  }

  // 左侧图标第二形态：设置行里只有 book 有配对（book_open_fill），其余保持原图标。
  private rowIcon(morph: boolean): Resource {
    if (morph && this.icon === 'book') {
      return $r('sys.symbol.book_open_fill');
    }
    return resolveSettingsIcon(this.icon);
  }

  private playAnim(): void {
    if (this.animTimer >= 0) {
      clearTimeout(this.animTimer);
    }
    if (this.animReverseTimer >= 0) {
      clearTimeout(this.animReverseTimer);
    }
    this.iconMorph = true;
    this.iconAnimActive = true;
    if (this.persistToReturn) {
      this.animTimer = setTimeout((): void => {
        this.animTimer = -1;
        // 形态保持：这里只关闭正向播放窗口，不复位 morph。
        this.iconAnimActive = false;
      }, 420);
      // 导航锁覆盖到转场结束（900ms）再释放：420ms（跳页 260 + 转场未结束）释放过早，
      // 转场中的第二次点击会再次 pushUrl → 双跳（与消息/搜索同款问题）。
      setTimeout((): void => {
        this.tapLocked = false;
      }, 900);
      return;
    }
    this.animTimer = setTimeout((): void => {
      this.animTimer = -1;
      // 重新打开反向播放窗口（窗口内换回基础形态才出反向过渡，窗口外变更=无动画）
      this.iconMorph = false;
      this.iconAnimActive = true;
      this.animReverseTimer = setTimeout((): void => {
        this.animReverseTimer = -1;
        this.iconAnimActive = false;
        this.tapLocked = false;
      }, 420);
    }, 420);
  }

  build() {
    Row({ space: 12 }) {
      if (this.iconAnimActive) {
        SymbolGlyph(this.rowIcon(this.iconMorph))
          .fontSize(22)
          .fontColor([$r('app.color.ds_icon')])
          .symbolEffect(new ReplaceSymbolEffect(), true)
      } else {
        SymbolGlyph(this.rowIcon(this.iconMorph))
          .fontSize(22)
          .fontColor([$r('app.color.ds_icon')])
      }
      Text(this.title)
        .fontSize(16).fontFamily($r('app.string.font_family'))
        .fontColor(this.titleColor)
        .layoutWeight(1);
      if (this.showChevron) {
        if (this.iconAnimActive) {
          SymbolGlyph(this.iconMorph
            ? $r('sys.symbol.chevron_right_circle')
            : $r('sys.symbol.chevron_right'))
            .fontSize(18)
            .fontColor([$r('app.color.ds_icon')])
            .symbolEffect(new ReplaceSymbolEffect(), true)
        } else {
          SymbolGlyph(this.iconMorph
            ? $r('sys.symbol.chevron_right_circle')
            : $r('sys.symbol.chevron_right'))
            .fontSize(18)
            .fontColor([$r('app.color.ds_icon')])
        }
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .onClick(() => {
      if (this.tapLocked) {
        return;
      }
      this.tapLocked = true;
      this.playAnim();
      if (this.actionTimer >= 0) {
        clearTimeout(this.actionTimer);
      }
      this.actionTimer = setTimeout((): void => {
        this.actionTimer = -1;
        this.onTap();
      }, 260);
    })
  }
}
