import { Pressable } from '../motion/Pressable';
import { ColorTokens } from '../tokens/color';
import { IconTokens } from '../tokens/icon';
import { RadiusTokens } from '../tokens/radius';
import { LayoutTokens, SpaceTokens } from '../tokens/space';
import { TypeTokens } from '../tokens/type';

@Component
export struct EmptyState {
  @Prop icon: Resource = $r('app.media.empty_search');
  // 官方符号渲染通道（P1 图标官方库化）：传入时以 SymbolGlyph 渲染——sys.symbol 资源不能
  // 走 Image 通道（渲染空白）；插画类图标仍走 icon。
  @Prop iconSymbol?: Resource = undefined;
  @Prop title: string = '';
  @Prop message: string = '';
  @Prop actionLabel: string = '';
  onAction: () => void = () => {};

  private safeTitle(): string {
    return this.title ?? '';
  }

  private safeMessage(): string {
    return this.message ?? '';
  }

  private safeActionLabel(): string {
    return this.actionLabel ?? '';
  }

  build() {
    Column({ space: SpaceTokens.item }) {
      if (this.iconSymbol !== undefined) {
        SymbolGlyph(this.iconSymbol)
          .fontSize(IconTokens.empty)
          .fontColor([ColorTokens.icon])
      } else {
        Image(this.icon)
          .width(IconTokens.empty)
          .height(IconTokens.empty)
          .fillColor(ColorTokens.icon)
      }

      Text(this.safeTitle())
        .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
        .fontWeight(TypeTokens.headline.weight)
        .lineHeight(TypeTokens.headline.lineHeight)
        .letterSpacing(TypeTokens.headline.tracking)
        .fontColor(ColorTokens.primary)
        .textAlign(TextAlign.Center)

      if (this.safeMessage().length > 0) {
        Text(this.safeMessage())
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.callout.weight)
          .lineHeight(TypeTokens.callout.lineHeight)
          .letterSpacing(TypeTokens.callout.tracking)
          .fontColor(ColorTokens.secondary)
          .textAlign(TextAlign.Center)
      }

      if (this.safeActionLabel().length > 0) {
        Pressable({ action: this.onAction }) {
          Row() {
            Text(this.safeActionLabel())
              .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.headline.weight)
              .fontColor(ColorTokens.onBrand)
          }
          .constraintSize({ minWidth: LayoutTokens.minTouchTarget })
          .height(LayoutTokens.minTouchTarget)
          .padding({ left: SpaceTokens.base, right: SpaceTokens.base })
          .justifyContent(FlexAlign.Center)
          .backgroundColor(ColorTokens.brandSolid)
          .borderRadius(RadiusTokens.md)
        }
      }
    }
    .width('100%')
    .padding({ left: SpaceTokens.xl, right: SpaceTokens.xl })
    .alignItems(HorizontalAlign.Center)
    .accessibilityGroup(true)
  }
}
