import { ColorTokens } from '../tokens/color';
import { RadiusTokens } from '../tokens/radius';
import { resolveActionIcon } from '../../utils/actionIcons';
import { Pressable } from '../motion/Pressable';
import { IconTokens } from '../tokens/icon';
import { LayoutTokens } from '../tokens/space';

// 所有二级页面共用的返回入口：44vp 触控面积；图标基准=官方 backIcon（24vp 图标 + 40vp 玻璃圆底）。
// 玻璃圆底用系统 COMPONENT_THIN 背景模糊近似栏级材质（模态内无 HdsNavigation 栏，uiMaterial 不渲染）。
@Component
export struct BackButton {
  action: () => void = (): void => {};

  build() {
    Pressable({
      visualHeight: LayoutTokens.minTouchTarget,
      touchTargetHeight: LayoutTokens.minTouchTarget,
      action: this.action,
    }) {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(40)
          .height(40)
          .borderRadius(RadiusTokens.pill)
          .backgroundBlurStyle(BlurStyle.COMPONENT_THIN)
        SymbolGlyph(resolveActionIcon('back'))
          .fontSize(IconTokens.standard)
          .fontColor([ColorTokens.icon])
      }
      .width(LayoutTokens.minTouchTarget)
      .height(LayoutTokens.minTouchTarget)
      .accessibilityText('返回')
    }
  }
}
