import { ColorTokens } from '../tokens/color';
import { IconTokens } from '../tokens/icon';
import { LayoutTokens, SpaceTokens } from '../tokens/space';
import { RadiusTokens } from '../tokens/radius';
import { TypeTokens } from '../tokens/type';
import { isSystemMaterialActive, NoticeBarMaterialModifier } from '../../utils/immersiveMaterial';

// 底栏几何 = 系统「信息」App 通知页底栏真机实测（2026-11-29 dumpLayout，逐层）：
// 背板 176×56、侧 padding 12、两颗 Button 等宽铺满零间隙、内层按压面内缩 2、
// 图标 24、图标-文字间距 2。这些值在系统件里没有共享 token（HdsActionBar 是纯图标栏、
// 无文字 label，信息 App 也未用它），故组件自立常量并钉住实测出处；改任一项前先复量信息 App。
export const NOTICE_STYLE_BAR_WIDTH_VP: number = 176;
export const NOTICE_STYLE_BAR_HEIGHT_VP: number = 56;
const NOTICE_BAR_SIDE_PADDING_VP: number = 12;
const NOTICE_ACTION_PRESS_INSET_VP: number = 2;
const NOTICE_ACTION_ICON_GAP_VP: number = 2;
const NOTICE_BAR_BLUR_RADIUS_VP: number = 40;

// 系统「信息」App 通知页同款底部栏（居中悬浮胶囊，双「图标 + 文字」动作项等宽均分）。
// 2026-11-29 从 SystemNoticePage 提取为共享组件，举报中心复用同一配方（用户要求「直接照搬」）：
// - 形态/材质/尺寸逐项同款：沉浸光感 THIN 档 / 信息 App 高透光兜底双轨
// - 状态字段用 @Prop（随父组件重建刷新），动作回调走普通成员（闭包捕获宿主 this）
// - 宿主页面把本组件作为根 Stack 的底部子节点挂载（Dock 同款通道），
//   并给滚动内容底部补 NOTICE_STYLE_BAR_HEIGHT_VP 让位
@Component
export struct NoticeStyleActionBar {
  @Prop primarySymbol: Resource = $r('sys.symbol.checkmark_square_on_square');
  @Prop primaryLabel: string = '';
  @Prop primaryEnabled: boolean = true;
  @Prop secondarySymbol: Resource = $r('sys.symbol.trash');
  @Prop secondaryLabel: string = '';
  @Prop secondaryEnabled: boolean = true;
  // 底部安全区让位（宿主 @StorageLink('bottomBarInsetVp') 透传）
  @Prop bottomInset: number = 0;
  onPrimary: () => void = (): void => {};
  onSecondary: () => void = (): void => {};

  build() {
    Row() {
      // 主钮（左）
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Column({ space: NOTICE_ACTION_ICON_GAP_VP }) {
            SymbolGlyph(this.primarySymbol)
              .fontSize(IconTokens.tabBar)
              .fontColor([this.primaryEnabled ? ColorTokens.primary : ColorTokens.tertiary])
            Text(this.primaryLabel)
              .fontSize(TypeTokens.navLabel.size)
              .fontFamily(TypeTokens.fontFamily)
              .fontColor(this.primaryEnabled ? ColorTokens.primary : ColorTokens.tertiary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderWidth(0)
        .borderRadius(RadiusTokens.lg)
        // onClick 挂在接收触摸的内层 Button：内层是系统件、自带点按识别器，
        // 挂外层要依赖点击向外传递，不稳妥。
        .enabled(this.primaryEnabled)
        .onClick((): void => {
          this.onPrimary();
        })
      }
      .layoutWeight(1)
      .height('100%')
      .padding(NOTICE_ACTION_PRESS_INSET_VP)
      .backgroundColor(Color.Transparent)
      .borderWidth(0)
      .enabled(this.primaryEnabled)
      .accessibilityText(this.primaryLabel)

      // 次钮（右）
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Column({ space: NOTICE_ACTION_ICON_GAP_VP }) {
            SymbolGlyph(this.secondarySymbol)
              .fontSize(IconTokens.tabBar)
              .fontColor([this.secondaryEnabled ? ColorTokens.primary : ColorTokens.tertiary])
            Text(this.secondaryLabel)
              .fontSize(TypeTokens.navLabel.size)
              .fontFamily(TypeTokens.fontFamily)
              .fontColor(this.secondaryEnabled ? ColorTokens.primary : ColorTokens.tertiary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderWidth(0)
        .borderRadius(RadiusTokens.lg)
        .enabled(this.secondaryEnabled)
        .onClick((): void => {
          this.onSecondary();
        })
      }
      .layoutWeight(1)
      .height('100%')
      .padding(NOTICE_ACTION_PRESS_INSET_VP)
      .backgroundColor(Color.Transparent)
      .borderWidth(0)
      .enabled(this.secondaryEnabled)
      .accessibilityText(this.secondaryLabel)
    }
    .width(NOTICE_STYLE_BAR_WIDTH_VP)
    .height(NOTICE_STYLE_BAR_HEIGHT_VP)
    .padding({ left: NOTICE_BAR_SIDE_PADDING_VP, right: NOTICE_BAR_SIDE_PADDING_VP })
    .margin({ bottom: this.bottomInset + SpaceTokens.md })
    .borderRadius(RadiusTokens.pill)
    // 材质双轨：API 26+ 走沉浸光感 THIN 档（NoticeBarMaterialModifier，场景规范「底部悬浮」），
    // 生效时撤掉自绘模糊与兜底色让位给系统材质（官方 FAQ：背景模糊会遮挡材质效果）；
    // 门禁不通过回退信息 App 同款高透光配方：backgroundEffect 纯高斯 + 8% scrim
    // （backgroundBlurStyle 深色暗罩会把 scrim 与透光一起压没，#F028282C 实测只 +4 阶）。
    .attributeModifier(new NoticeBarMaterialModifier())
    .backgroundEffect({ radius: isSystemMaterialActive() ? 0 : NOTICE_BAR_BLUR_RADIUS_VP })
    .backgroundColor(isSystemMaterialActive() ? Color.Transparent : ColorTokens.noticeBarSurface)
    .border({ width: LayoutTokens.glassBorderWidth, color: ColorTokens.barBorder, style: BorderStyle.Solid })
    .clip(true)
  }
}