import { ColorTokens } from '../design/tokens/color';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { AiContentBadge } from '../design/components/AiContentBadge';
import { computeBottomBarInset } from '../utils/navMode';

// AI 联合优化（标题 + 正文）的新旧对照预览内容：由 pages/AiPolishPreviewPage 承载。
// 顶栏（玻璃返回键 + 居中标题 + 右上角取消圆钮）由页面级 HdsNavigation 提供，本组件只留纯内容。
// 只有作者点「应用优化」才回填输入框；取消 / 返回原稿不动。
// 对照排法：原稿 subtle 底 + 次要字，优化后 elevated 底 + 主文字 + ✦ 标记，全部走 design tokens 随主题翻。
@Component
export struct AiPolishPreviewSheet {
  @Prop oldTitle: string = '';
  @Prop @Watch('syncChecks') newTitle: string = '';
  @Prop oldContent: string = '';
  @Prop @Watch('syncChecks') newContent: string = '';
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  // 页面 HdsNavigation.bindToScrollable 的同一实例（普通属性非 @Prop：@Prop 复制实例会绑空）
  scroller: Scroller = new Scroller();
  // 分项采纳（2026-11-07 spec 1c）：作者可以只要标题或只要正文，
  // 消除「只想改标题却被迫接受正文重写」的摩擦。零 AI 调用，纯交互粒度改进。
  @State applyTitle: boolean = true;
  @State applyContent: boolean = true;
  onApply: (applyTitle: boolean, applyContent: boolean) => void = (): void => {};

  // 默认按新旧差异预勾选：哪部分真的变了就勾哪部分
  private syncChecks(): void {
    this.applyTitle = this.newTitle !== this.oldTitle;
    this.applyContent = this.newContent !== this.oldContent;
  }

  aboutToAppear(): void {
    this.syncChecks();
  }

  // 分项勾选（2026-11-29 改官方 Checkbox）：原实现是自绘 16vp 方框 + '✓' 字符，
  // 由 @Builder 按值接收布尔量 —— ArkUI 的 @Builder 值参不建立状态依赖，点了状态确实变了
  // （「应用所选」按钮会跟着置灰），但方框纹丝不动，用户看到的就是「勾不上」。
  // 官方 Checkbox 走 .select() 属性通道，天然跟随 @State 重绘。
  // which 只表达「哪一项」，是可变的常量；真正建立依赖的是内部直接读 this.applyTitle/Content。
  @Builder
  applyCheck(which: string, label: string): void {
    Row({ space: SpaceTokens.xs }) {
      Checkbox()
        .select(which === 'title' ? this.applyTitle : this.applyContent)
        .selectedColor(ColorTokens.brandSolid)
        .shape(CheckBoxShape.ROUNDED_SQUARE)
        .width(24)
        .height(24)
        // 整行是唯一点击源：让 Checkbox 不参与命中，避免它内部翻转与 @State 各说各话
        .hitTestBehavior(HitTestMode.None)
      Text(label)
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
    }
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      if (which === 'title') {
        this.applyTitle = !this.applyTitle;
      } else {
        this.applyContent = !this.applyContent;
      }
    })
  }

  @Builder
  compareBlock(label: string, oldText: string, newText: string): void {
    Column({ space: SpaceTokens.sm }) {
      Text(label)
        .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
        .fontWeight(TypeTokens.overline.weight)
        .lineHeight(TypeTokens.overline.lineHeight)
        .letterSpacing(TypeTokens.overline.tracking)
        .fontColor(ColorTokens.tertiary)
      // 原稿：作者自己写的，是判断优化好坏的基准
      Column({ space: SpaceTokens.xs }) {
        Text('原稿')
          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.tertiary)
        Text(oldText.trim().length === 0 ? '（无）' : oldText)
          .fontSize(TypeTokens.body.size).fontFamily(TypeTokens.fontFamily)
          .lineHeight(TypeTokens.body.lineHeight)
          .fontColor(ColorTokens.secondary)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(SpaceTokens.md)
      .backgroundColor(ColorTokens.subtle)
      .borderRadius(RadiusTokens.md)
      // 优化后：AI 只做轻度润色，应用前可整段审阅
      Column({ space: SpaceTokens.xs }) {
        Row({ space: SpaceTokens.xs }) {
          Text('✦')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.brandPress)
          Text('优化后')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.brandPress)
        }
        Text(newText)
          .fontSize(TypeTokens.body.size).fontFamily(TypeTokens.fontFamily)
          .lineHeight(TypeTokens.body.lineHeight)
          .fontColor(ColorTokens.primary)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(SpaceTokens.md)
      .backgroundColor(ColorTokens.elevated)
      .borderRadius(RadiusTokens.md)
      .border({ width: LayoutTokens.hairlineWidth, color: ColorTokens.separator, style: BorderStyle.Solid })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }

  build() {
    Column() {
      Scroll(this.scroller) {
        Column({ space: SpaceTokens.lg }) {
          // 穿底让位条（玻璃顶栏三件套之③）：必须在 Scroll 内容首行，内容才能滚到栏体后方被采样；
          // 高度 = 状态栏 + MINI 栏体高，与全站二级页同口径。
          GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
          // AI 生成内容显式标识（合规：《人工智能生成合成内容标识办法》）
          AiContentBadge()
          this.compareBlock('标题', this.oldTitle, this.newTitle)
          this.compareBlock('正文', this.oldContent, this.newContent)
        }
        .width('100%')
        .padding({ bottom: SpaceTokens.xl })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .width('100%')
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

      Row({ space: SpaceTokens.lg }) {
        this.applyCheck('title', '替换标题')
        this.applyCheck('content', '替换正文')
        Blank()
      }
      .width('100%')

      Button('应用所选')
        .width('100%')
        .height(LayoutTokens.minTouchTarget)
        .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamily)
        .fontWeight(TypeTokens.headline.weight)
        .fontColor(ColorTokens.onBrand)
        .backgroundColor(ColorTokens.brandSolid)
        .borderRadius(RadiusTokens.pill)
        .opacity(this.applyTitle || this.applyContent ? 1 : 0.4)
        .enabled(this.applyTitle || this.applyContent)
        .onClick((): void => { this.onApply(this.applyTitle, this.applyContent); })
    }
    .width('100%')
    .height('100%')
    .padding({

      left: SpaceTokens.lg,
      right: SpaceTokens.lg,
      bottom: SpaceTokens.xl + computeBottomBarInset(),
    })
    .backgroundColor(ColorTokens.canvas)
  }
}
