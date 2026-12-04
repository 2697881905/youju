// 隐私设置页：帖子可见性选择 + 允许关注/私信开关 + 保存按钮

import { getPrivacySettings, updatePrivacySettings } from '../services/api';
import { PrivacySettingsData } from '../models/types';
import { safeShowToast } from '../utils/toast';
import { buildPageTransition } from '../utils/styles';
import { CARD_RADIUS, CARD_SHADOW } from '../utils/cardTokens';
import { SpaceTokens } from '../design/tokens/space';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import {
  buildPageTitleBarOptions,
  GlassTitleRow,
  GlassBarInsetRow,
} from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { getUserId } from '../utils/auth';
import { bumpNavReturnSignal } from '../utils/navReturnSignal';
import { fixedThemeBarStyle } from '../utils/systemBar';
import { barBottomReserve } from '../utils/cardTokens';

@Entry
@Component
export struct PrivacySettingsPage {
  @State settings: PrivacySettingsData = { postVisibility: 'public', allowFollow: true, dmPolicy: 'all', personalizedRecommendation: true };
  @State loadFinished: boolean = false;
  @State loadError: string = '';
  @State saving: boolean = false;
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  private pageScroller: Scroller = new Scroller();

  // 行内 chevron 持久两态：点击后保持圆底形态直到「处于目标页」结束，返回本页信号才反向复位。
  @State interestChevronMorph: boolean = false;
  @State appealChevronMorph: boolean = false;
  @State interestChevronAnimActive: boolean = false;
  @State appealChevronAnimActive: boolean = false;
  // 返回信号（本页 onPageShow 自增）：目标页返回时反向复位。
  @StorageLink('navReturnSignal') @Watch('onNavReturn') navReturnSignal: number = 0;
  // 点击锁：连续点只认第一次，防重复 pushUrl 与动画叠加。
  private interestChevronLocked: boolean = false;
  private appealChevronLocked: boolean = false;
  // 正向窗口（420ms）：只关闭 Replace 播放窗口，形态保持。
  private interestChevronTimer: number = -1;
  private appealChevronTimer: number = -1;
  // 反向段：返回转场（320ms）后切回基础形态，再 420ms 关窗口解锁。
  private interestReturnTimer: number = -1;
  private appealReturnTimer: number = -1;
  private interestReverseTimer: number = -1;
  private appealReverseTimer: number = -1;
  // 跳页延迟一档，先让 chevron 形态变化可见。
  private interestChevronActionTimer: number = -1;
  private appealChevronActionTimer: number = -1;

  onPageShow(): void {
    bumpNavReturnSignal();
  }

  aboutToDisappear(): void {
    if (this.interestChevronTimer >= 0) {
      clearTimeout(this.interestChevronTimer);
      this.interestChevronTimer = -1;
    }
    if (this.appealChevronTimer >= 0) {
      clearTimeout(this.appealChevronTimer);
      this.appealChevronTimer = -1;
    }
    if (this.interestReturnTimer >= 0) {
      clearTimeout(this.interestReturnTimer);
      this.interestReturnTimer = -1;
    }
    if (this.appealReturnTimer >= 0) {
      clearTimeout(this.appealReturnTimer);
      this.appealReturnTimer = -1;
    }
    if (this.interestReverseTimer >= 0) {
      clearTimeout(this.interestReverseTimer);
      this.interestReverseTimer = -1;
    }
    if (this.appealReverseTimer >= 0) {
      clearTimeout(this.appealReverseTimer);
      this.appealReverseTimer = -1;
    }
    if (this.interestChevronActionTimer >= 0) {
      clearTimeout(this.interestChevronActionTimer);
      this.interestChevronActionTimer = -1;
    }
    if (this.appealChevronActionTimer >= 0) {
      clearTimeout(this.appealChevronActionTimer);
      this.appealChevronActionTimer = -1;
    }
    this.interestChevronMorph = false;
    this.appealChevronMorph = false;
    this.interestChevronAnimActive = false;
    this.appealChevronAnimActive = false;
    this.interestChevronLocked = false;
    this.appealChevronLocked = false;
  }

  private onNavReturn(): void {
    if (this.interestReturnTimer >= 0) {
      clearTimeout(this.interestReturnTimer);
    }
    if (this.appealReturnTimer >= 0) {
      clearTimeout(this.appealReturnTimer);
    }
    // 返回转场（320ms）结束后再切形态，反向 Replace 才在页面可见时播放。
    this.interestReturnTimer = setTimeout((): void => {
      this.interestReturnTimer = -1;
      this.resetInterestChevron();
    }, 320);
    this.appealReturnTimer = setTimeout((): void => {
      this.appealReturnTimer = -1;
      this.resetAppealChevron();
    }, 320);
  }

  private playInterestChevronAnim(): void {
    if (this.interestChevronTimer >= 0) {
      clearTimeout(this.interestChevronTimer);
    }
    if (this.interestReverseTimer >= 0) {
      clearTimeout(this.interestReverseTimer);
    }
    this.interestChevronMorph = true;
    this.interestChevronAnimActive = true;
    this.interestChevronTimer = setTimeout((): void => {
      this.interestChevronTimer = -1;
      this.interestChevronAnimActive = false;
    }, 420);
  }

  private playAppealChevronAnim(): void {
    if (this.appealChevronTimer >= 0) {
      clearTimeout(this.appealChevronTimer);
    }
    if (this.appealReverseTimer >= 0) {
      clearTimeout(this.appealReverseTimer);
    }
    this.appealChevronMorph = true;
    this.appealChevronAnimActive = true;
    this.appealChevronTimer = setTimeout((): void => {
      this.appealChevronTimer = -1;
      this.appealChevronAnimActive = false;
    }, 420);
  }

  private resetInterestChevron(): void {
    if (!this.interestChevronMorph) {
      return;
    }
    // 反向段：窗口保持，仅切回 chevron_right → if 分支重建并播反向交叉过渡。
    this.interestChevronMorph = false;
    this.interestChevronAnimActive = true;
    this.interestReverseTimer = setTimeout((): void => {
      this.interestReverseTimer = -1;
      this.interestChevronAnimActive = false;
      this.interestChevronLocked = false;
    }, 420);
  }

  private resetAppealChevron(): void {
    if (!this.appealChevronMorph) {
      return;
    }
    this.appealChevronMorph = false;
    this.appealChevronAnimActive = true;
    this.appealReverseTimer = setTimeout((): void => {
      this.appealReverseTimer = -1;
      this.appealChevronAnimActive = false;
      this.appealChevronLocked = false;
    }, 420);
  }

  private visibilityOptions: string[] = [
    'public',
    'followers',
    'private',
  ];

  private visibilityLabels: string[] = [
    '公开 — 所有人可见',
    '仅粉丝 — 仅关注你的人可见',
    '私密 — 仅自己可见',
  ];

  private dmPolicyOptions: string[] = ['all', 'mutual', 'followers'];
  private dmPolicyLabels: string[] = ['所有人可发', '仅互关好友', '仅粉丝'];
  private dmPolicyDesc: string[] = [
    '所有用户都能给你发私信',
    '只有互相关注的好友能给你发私信',
    '只有你的粉丝能给你发私信',
  ];

  aboutToAppear(): void {
    // 登录闸门：隐私设置是「我自己的账号设置」，未登录进来只会是「加载失败」空壳。
    // 用 replaceUrl 把本页从路由栈里替换掉 —— 取消登录返回时落到**入口页**（设置页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    this.loadSettings();
  }

  private async loadSettings(): Promise<void> {
    this.loadError = '';
    this.loadFinished = false;
    try {
      const s = await getPrivacySettings();
      this.settings = s;
    } catch (e) {
      this.loadError = (e as Error).message;
    }
    this.loadFinished = true;
  }

  private async onSave(): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    try {
      await updatePrivacySettings(this.settings);
      safeShowToast(this.getUIContext(), { message: '隐私设置已保存' });
      this.getUIContext().getRouter().back();
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '保存失败：' + (e as Error).message });
    }
    this.saving = false;
  }

  // 返回键走官方 backIcon（40vp 玻璃圆），action 槽仍是 router.back()，返回行为不变。
  private privacySettingsTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.privacySettingsTitleRow(); },
    });
  }

  @Builder
  privacySettingsTitleRow(): void {
    GlassTitleRow({
      title: '隐私设置',
      hasActions: true,
      actions: (): void => { this.privacySaveAction(); },
    });
  }

  // 保存按钮原样留在右侧
  @Builder
  privacySaveAction(): void {
    Text(this.saving ? '保存中' : '保存')
      .fontSize(15).fontFamily($r('app.string.font_family'))
      .fontColor(this.saving ? $r('app.color.text_secondary') : $r('app.color.ds_brand'))
      .width(56)
      .textAlign(TextAlign.Center)
      .onClick(() => { this.onSave(); });
  }

  build() {
    HdsNavigation() {
      Column() {
        if (!this.loadFinished) {
          Column() {
            LoadingProgress().width(40).height(40).color($r('app.color.text_secondary'));
          }
          .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
        } else if (this.loadError) {
          Column() {
            EmptyState({
              title: '加载失败',
              message: this.loadError,
              actionLabel: '重试',
              onAction: (): void => { this.loadSettings(); },
            })
          }
          .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
        } else {
          Scroll(this.pageScroller) {
            Column({ space: 24 }) {
              // 标题栏由 HdsNavigation 承担，内容先让出「状态栏 + 栏高」再排正文。
              GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })

              // 帖子可见性
              Column({ space: 10 }) {
                Text('帖子可见性')
                  .fontSize(13).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_secondary'))
                  .alignSelf(ItemAlign.Start)
                  .padding({ left: SpaceTokens.pageCompact });

                Column({ space: 0 }) {
                  ForEach(this.visibilityOptions, (opt: string, idx: number) => {
                    Row() {
                      Text(this.visibilityLabels[idx])
                        .fontSize(15).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_primary'))
                        .layoutWeight(1);
                      Radio({ value: opt, group: 'visibilityGroup' })
                        .checked(this.settings.postVisibility === opt)
                        .onChange((isChecked: boolean) => {
                          if (isChecked) {
                            this.settings.postVisibility = opt;
                          }
                        });
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                    .backgroundColor($r('app.color.card_bg'));
                    if (idx < this.visibilityOptions.length - 1) {
                      Divider().color($r('app.color.divider')).margin({ left: 16 });
                    }
                  });
                }
                .width('100%')
                .backgroundColor($r('app.color.card_bg'))
                .borderRadius(CARD_RADIUS)
                .shadow(CARD_SHADOW)
                .clip(true);
              }
              .width('100%');

              // 允许关注
              Column({ space: 10 }) {
                Text('互动权限')
                  .fontSize(13).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_secondary'))
                  .alignSelf(ItemAlign.Start)
                  .padding({ left: SpaceTokens.pageCompact });

                Row() {
                  Column() {
                    Text('允许他人关注')
                      .fontSize(15).fontFamily($r('app.string.font_family'))
                      .fontColor($r('app.color.text_primary'));
                    Text('关闭后其他用户将无法关注你')
                      .fontSize(12).fontFamily($r('app.string.font_family'))
                      .fontColor($r('app.color.text_secondary'))
                      .margin({ top: 2 });
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start);

                  Toggle({ type: ToggleType.Switch, isOn: this.settings.allowFollow })
                    .onChange((isOn: boolean) => {
                      this.settings.allowFollow = isOn;
                    });
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 16 })
                .backgroundColor($r('app.color.card_bg'))
                .borderRadius(CARD_RADIUS)
                .shadow(CARD_SHADOW);

                Column({ space: 0 }) {
                  ForEach(this.dmPolicyOptions, (opt: string, idx: number) => {
                    Row() {
                      Column() {
                        Text(this.dmPolicyLabels[idx])
                          .fontSize(15).fontFamily($r('app.string.font_family'))
                          .fontColor($r('app.color.text_primary'))
                        Text(this.dmPolicyDesc[idx])
                          .fontSize(12).fontFamily($r('app.string.font_family'))
                          .fontColor($r('app.color.text_secondary'))
                          .margin({ top: 2 })
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start);

                      Radio({ value: opt, group: 'dmPolicyGroup' })
                        .checked(this.settings.dmPolicy === opt)
                        .onChange((isChecked: boolean) => {
                          if (isChecked) {
                            this.settings.dmPolicy = opt;
                          }
                        });
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                    .backgroundColor($r('app.color.card_bg'))
                    if (idx < this.dmPolicyOptions.length - 1) {
                      Divider().color($r('app.color.divider')).margin({ left: 16 });
                    }
                  });
                }
                .width('100%')
                .backgroundColor($r('app.color.card_bg'))
                .borderRadius(CARD_RADIUS)
                .shadow(CARD_SHADOW)
                .clip(true);
              }
              .width('100%');

              // 个性化推荐（合规：《互联网信息服务算法推荐管理规定》第 17 条——
              // 须提供便捷的关闭选项，且用户应能查看/选择/删除用于推荐的标签）
              Column({ space: 10 }) {
                Text('个性化推荐')
                  .fontSize(13).fontFamily($r('app.string.font_family'))
                  .fontColor($r('app.color.text_secondary'))
                  .alignSelf(ItemAlign.Start)
                  .padding({ left: SpaceTokens.pageCompact });

                Column({ space: 0 }) {
                  Row() {
                    Column() {
                      Text('接收个性化推荐')
                        .fontSize(15).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_primary'));
                      Text('关闭后「每日一贴」按热度与时间排序，不再依据你的浏览与互动记录')
                        .fontSize(12).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_secondary'))
                        .margin({ top: 2 });
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    Toggle({ type: ToggleType.Switch, isOn: this.settings.personalizedRecommendation })
                      .onChange((isOn: boolean) => {
                        this.settings.personalizedRecommendation = isOn;
                      });
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 16, bottom: 16 })
                  .backgroundColor($r('app.color.card_bg'));

                  Divider().color($r('app.color.divider')).margin({ left: 16 });

                  Row() {
                    Column() {
                      Text('兴趣标签管理')
                        .fontSize(15).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_primary'));
                      Text('查看并删除用于个性化推荐的标签')
                        .fontSize(12).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_secondary'))
                        .margin({ top: 2 });
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    if (this.interestChevronAnimActive) {
                      SymbolGlyph(this.interestChevronMorph
                        ? $r('sys.symbol.chevron_right_circle')
                        : $r('sys.symbol.chevron_right'))
                        .fontSize(18)
                        .fontColor([$r('app.color.text_secondary')])
                        .symbolEffect(new ReplaceSymbolEffect(), true)
                    } else {
                      SymbolGlyph(this.interestChevronMorph
                        ? $r('sys.symbol.chevron_right_circle')
                        : $r('sys.symbol.chevron_right'))
                        .fontSize(18)
                        .fontColor([$r('app.color.text_secondary')])
                    }
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 16, bottom: 16 })
                  .backgroundColor($r('app.color.card_bg'))
                  .onClick(() => {
                    if (this.interestChevronLocked) {
                      return;
                    }
                    this.interestChevronLocked = true;
                    this.playInterestChevronAnim();
                    if (this.interestChevronActionTimer >= 0) {
                      clearTimeout(this.interestChevronActionTimer);
                    }
                    this.interestChevronActionTimer = setTimeout((): void => {
                      this.interestChevronActionTimer = -1;
                      this.getUIContext().getRouter().pushUrl({ url: 'pages/InterestTagsPage' });
                    }, 260);
                    // 导航锁覆盖到转场结束（900ms）再释放，杜绝转场中二次点击双跳。
                    setTimeout((): void => {
                      this.interestChevronLocked = false;
                    }, 900);
                  });

                  Divider().color($r('app.color.divider')).margin({ left: 16 });

                  // 算法申诉入口（PIPL 第 24 条：自动化决策的说明请求与拒绝权）
                  Row() {
                    Column() {
                      Text('对推荐结果有疑问？')
                        .fontSize(15).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_primary'));
                      Text('了解推荐原理，或按隐私政策第 8 节向我们申诉与反馈')
                        .fontSize(12).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.text_secondary'))
                        .margin({ top: 2 });
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start);

                    if (this.appealChevronAnimActive) {
                      SymbolGlyph(this.appealChevronMorph
                        ? $r('sys.symbol.chevron_right_circle')
                        : $r('sys.symbol.chevron_right'))
                        .fontSize(18)
                        .fontColor([$r('app.color.text_secondary')])
                        .symbolEffect(new ReplaceSymbolEffect(), true)
                    } else {
                      SymbolGlyph(this.appealChevronMorph
                        ? $r('sys.symbol.chevron_right_circle')
                        : $r('sys.symbol.chevron_right'))
                        .fontSize(18)
                        .fontColor([$r('app.color.text_secondary')])
                    }
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 16, bottom: 16 })
                  .backgroundColor($r('app.color.card_bg'))
                  .onClick(() => {
                    if (this.appealChevronLocked) {
                      return;
                    }
                    this.appealChevronLocked = true;
                    this.playAppealChevronAnim();
                    if (this.appealChevronActionTimer >= 0) {
                      clearTimeout(this.appealChevronActionTimer);
                    }
                    this.appealChevronActionTimer = setTimeout((): void => {
                      this.appealChevronActionTimer = -1;
                      this.getUIContext().getRouter().pushUrl({ url: 'pages/PrivacyPage' });
                    }, 260);
                    // 导航锁覆盖到转场结束（900ms）再释放，杜绝转场中二次点击双跳。
                    setTimeout((): void => {
                      this.appealChevronLocked = false;
                    }, 900);
                  });
                }
                .width('100%')
                .backgroundColor($r('app.color.card_bg'))
                .borderRadius(CARD_RADIUS)
                .shadow(CARD_SHADOW)
                .clip(true);
              }
              .width('100%');
            }
            .width('100%')
            .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 8, bottom: barBottomReserve() });
          }
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .layoutWeight(1)
          .width('100%')
          .scrollBar(BarState.Off);
        }
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.privacySettingsTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition())
  }
}
