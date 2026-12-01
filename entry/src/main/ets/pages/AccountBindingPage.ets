// 账号绑定管理页：展示当前可用于登录有据的账号。
// ⚠️ v1 采用单一登录方式：只用华为账号（AccountKit → unionID）登录，登录即绑定。
//    早期并列的「鸿蒙账号（openId）」已废弃（生产禁用 openId 登录、新用户 openId 恒为 null），
//    故本页只展示华为主账号（不可解绑）+ 未来接入的第三方（如微信，可解绑），
//    不再提供「去绑定华为」入口——重复绑定会覆盖 User.unionID，存在串号风险。
// 入口：设置页 → 账号绑定。遵循现有深色主题与 safeShowToast 提示风格。

import { BindingItem, Provider } from '../models/types';
import { listBindings, unbindAccount } from '../services/api';
import { getUserId } from '../utils/auth';
import { safeShowToast } from '../utils/toast';
import { buildPageTransition } from '../utils/styles';
import { CARD_RADIUS, CARD_SHADOW } from '../utils/cardTokens';
import { SpaceTokens } from '../design/tokens/space';
import { brandIconRes, brandTileTint } from '../utils/brandIcons';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { fixedThemeBarStyle } from '../utils/systemBar';
import {
  buildPageTitleBarOptions,
  GlassTitleRow,
  GlassBarInsetRow,
} from '../design/components/HdsGlassBackSurface';

@Entry
@Component
struct AccountBindingPage {
  @State bindings: BindingItem[] = [];
  @State loading: boolean = false;
  @State pendingUnbindProvider: Provider = 'wechat';
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  private pageScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    // 登录闸门：账号绑定天然以「已登录」为前提。用 replaceUrl 把本页从路由栈里替换掉 ——
    // 用户取消登录返回时落到**入口页**（设置页），而不是露出本页（旧行为：本页留在栈里，
    // 由 init() 里的 ensureLogin 把登录页压在自己之上，取消后停在本页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    this.init();
  }

  private async init(): Promise<void> {
    // 登录闸门已在 aboutToAppear 前置（未登录根本走不到这里），此处只负责拉绑定列表。
    await this.loadBindings();
  }

  private async loadBindings(): Promise<void> {
    this.loading = true;
    try {
      const list: BindingItem[] = await listBindings();
      this.bindings = list;
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    } finally {
      this.loading = false;
    }
  }

  // 二次确认后执行解绑（仅第三方账号；华为主账号由后端 403 兜底）
  private async confirmUnbind(): Promise<void> {
    const provider: Provider = this.pendingUnbindProvider;
    try {
      await unbindAccount(provider);
      safeShowToast(this.getUIContext(), { message: '解绑成功' });
      await this.loadBindings();
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 绑定时间格式化：'YYYY-MM-DD 绑定'
  private formatBoundAt(iso: string): string {
    const d: Date = new Date(iso);
    if (isNaN(d.getTime())) {
      return '';
    }
    const y: number = d.getFullYear();
    const m: string = (d.getMonth() + 1).toString().padStart(2, '0');
    const day: string = d.getDate().toString().padStart(2, '0');
    return `${y}-${m}-${day} 绑定`;
  }

  // 品牌 Logo 块：44 圆角方底（品牌色低透明）承载彩色品牌 Logo，替代纯色实心圆点/单色图标。
  @Builder
  providerTile(provider: Provider) {
    Stack() {
      Image(brandIconRes(provider))
        .width(27)
        .height(27)
        .objectFit(ImageFit.Contain)
    }
    .width(44)
    .height(44)
    .borderRadius(12)
    .backgroundColor(brandTileTint(provider))
    .margin({ right: 13 })
  }

  // 华为主账号行：置顶、标记主账号、无解绑入口
  @Builder
  primaryRow(item: BindingItem) {
    Row() {
      this.providerTile('huawei')
      Column({ space: 4 }) {
        Row() {
          Text('华为账号')
            .fontSize(17).fontFamily($r('app.string.font_family'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('主账号')
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
            .margin({ left: 8 })
        }
        Text(this.primarySubtitle(item))
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(CARD_RADIUS)
    .shadow(CARD_SHADOW)
  }

  // 主账号副标题：脱敏尾号 + 绑定时间
  private primarySubtitle(item: BindingItem): string {
    const time: string = this.formatBoundAt(item.boundAt);
    const masked: string = item.externalId ? item.externalId : '****';
    if (time === '') {
      return masked;
    }
    return masked + ' · ' + time;
  }

  // 第三方已绑定行（当前仅预留给微信等未来接入的 provider）
  @Builder
  boundRow(item: BindingItem) {
    Row() {
      this.providerTile(item.provider)
      Column({ space: 4 }) {
        Text(item.displayName)
          .fontSize(17).fontFamily($r('app.string.font_family'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.primarySubtitle(item))
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Text('解绑')
        .fontSize(15).fontFamily($r('app.string.font_family'))
        .fontColor($r('app.color.text_secondary'))
        .onClick(() => {
          this.pendingUnbindProvider = item.provider;
          this.getUIContext().showAlertDialog({
            title: '解绑该账号？',
            message: '解绑后你将无法使用该账号登录有据，华为账号仍可正常登录。',
            primaryButton: {
              value: '确定解绑',
              fontColor: $r('app.color.semantic_red'),
              action: (): void => {
                this.confirmUnbind();
              },
            },
            secondaryButton: {
              value: '取消',
              action: (): void => {
                // 取消无需操作
              },
            },
          });
        })
    }
    .width('100%')
    .padding(16)
    .backgroundColor($r('app.color.card_bg'))
    .borderRadius(CARD_RADIUS)
    .shadow(CARD_SHADOW)
  }

  // 返回键走官方 backIcon（40vp 玻璃圆），action 槽仍是 router.back()，返回行为不变。
  private accountBindingTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.accountBindingTitleRow(); },
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: false,
    });
  }

  @Builder
  accountBindingTitleRow(): void {
    GlassTitleRow({ title: '账号绑定', serif: true })
  }

  build() {
    HdsNavigation() {
      Column() {
        // 标题栏由 HdsNavigation 承担，内容先让出「状态栏 + 栏高」再排正文。
        GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })

        // 说明
        Text('以下账号可用于登录有据')
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 4, bottom: 8 })

        // 列表区
        if (this.loading) {
          Column() {
            LoadingProgress().width(28).height(28)
            Text('加载中…').fontSize(13).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary')).margin({ top: 10 })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          Column({ space: 12 }) {
            ForEach(this.bindings, (item: BindingItem) => {
              if (item.provider === 'huawei') {
                this.primaryRow(item)
              } else {
                this.boundRow(item)
              }
            }, (item: BindingItem) => item.provider)
          }
          .width('100%')
          .padding(16)
          .layoutWeight(1)
        }

        // 底部安全提示
        Text('华为账号是你的登录方式，登录即完成绑定，不支持解绑。')
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding(16)
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.accountBindingTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition())
  }
}