// IconButton —— 图标珠 / 纯图标动作件（家族唯一样式源）
//
// 弹窗 close、清空历史等同款。新增图标动作钮一律引用本组件，禁止再手搓 Pressable+Image。
// 两档表面：
// - bead=false：纯图标无表面（触控 44vp，弹窗标题行关闭等）
// - bead=true：glassWhite 浅玻璃圆珠（地图悬浮关闭等）——玻璃珠上的图标用**固定深墨**：
//   glassWhite 是常量浅底不随主题翻转，主题 icon 色在深色模式下是浅色、压白珠不可读
//   （地图选城关闭钮实证 2026-10-26）。
import { Pressable } from '../motion/Pressable';
import { ColorTokens } from '../tokens/color';
import { IconTokens } from '../tokens/icon';
import { RadiusTokens } from '../tokens/radius';
import { LayoutTokens } from '../tokens/space';
import { resolveActionIcon, resolveActionIconMorph } from '../../utils/actionIcons';
import { isSystemMaterialActive, TopButtonMaterialModifier, PillImmersiveMaterialModifier } from '../../utils/immersiveMaterial';

// 浅玻璃珠上的固定墨色（不随深浅模式翻转）
const BEAD_INK: string = '#2B2B2B';

// 符号点击动画播放窗口（design §2.2）：isActive 只作播放窗口，播一次即复位，否则下次不播。
const SYMBOL_ANIM_WINDOW_MS: number = 420;

@Component
export struct IconButton {
  // ACTION_ICONS 名（back/close/trash…），默认 close
  @Prop icon: string = 'close';
  @Prop bead: boolean = false;
  @Prop a11yText: string = '';
  // 沉浸玻璃配方·驻留钮档（ULTRA_THIN）：仅在标题栏子树内出图（内容区/弹窗面板内白挂，
  // 见 project-glass-design-system）；bead 常量浅底在材质生效时让位透明。
  @Prop useSystemMaterial: boolean = false;
  // 档位选择：false = 驻留钮档（ULTRA_THIN 无影）；true = 文字药丸档（THICK+光效，
  // 与「发现圈子」玻璃感同档，圆形图标钮用户实测需要明显玻璃感时启用）。
  @Prop materialPill: boolean = false;
  private materialModifier: TopButtonMaterialModifier = new TopButtonMaterialModifier();
  private pillModifier: PillImmersiveMaterialModifier = new PillImmersiveMaterialModifier();
  // 内置点击动画开关：个别场景不需要动画时传 false（其余使用点默认获得）
  @Prop symbolAnim: boolean = true;
  @State private iconAnimActive: boolean = false;
  // 窗口内显示第二形态（C-ICON-MORPH@1），窗口结束还原为基础形态
  @State private iconMorph: boolean = false;
  private forwardTimer: number = -1;
  private reverseTimer: number = -1;
  // 点击锁（普通成员，不驱动 UI）：窗口内只认第一次点击，防重复 action 与动画叠加成图标重叠
  private tapLocked: boolean = false;
  action: () => void = (): void => {};

  aboutToDisappear(): void {
    if (this.forwardTimer !== -1) {
      clearTimeout(this.forwardTimer);
      this.forwardTimer = -1;
    }
    if (this.reverseTimer !== -1) {
      clearTimeout(this.reverseTimer);
      this.reverseTimer = -1;
    }
  }

  // 两段窗口（C-ICON-MORPH-ROUNDTRIP@1）：正向段播放第二形态，420ms 后切回基础形态但保持窗口，
  // 靠 if 分支重建播放反向 Replace；再 420ms 关窗口解锁，让「变回基础态」也有过渡而非瞬间跳回。
  private handlePress(): void {
    if (this.tapLocked) {
      return;
    }
    this.tapLocked = true;
    if (this.forwardTimer !== -1) {
      clearTimeout(this.forwardTimer);
    }
    if (this.reverseTimer !== -1) {
      clearTimeout(this.reverseTimer);
    }
    if (!this.symbolAnim) {
      this.action();
      this.forwardTimer = setTimeout((): void => {
        this.forwardTimer = -1;
        this.tapLocked = false;
      }, SYMBOL_ANIM_WINDOW_MS);
      return;
    }
    this.iconMorph = true;
    this.iconAnimActive = true;
    this.action();
    this.forwardTimer = setTimeout((): void => {
      this.forwardTimer = -1;
      // 反向段：仅切回基础形态，iconAnimActive 保持 true → 重建基础形态并播放反向交叉过渡
      this.iconMorph = false;
      this.reverseTimer = setTimeout((): void => {
        this.reverseTimer = -1;
        this.iconAnimActive = false;
        this.tapLocked = false;
      }, SYMBOL_ANIM_WINDOW_MS);
    }, SYMBOL_ANIM_WINDOW_MS);
  }

  build() {
    Pressable({
      visualHeight: this.bead ? 36 : LayoutTokens.minTouchTarget,
      touchTargetHeight: LayoutTokens.minTouchTarget,
      action: (): void => {
        this.handlePress();
      },
    }) {
      Row() {
        // 重建触发范式（与消息页信封官方槽同构）：动画窗口内重建 SymbolGlyph 并切到第二形态，
        // symbolEffect 首次挂载即播放交叉替换（已挂载组件上单纯翻 isActive 不重播 = 用户实测「跟没加一样」）；
        // 窗口结束重建回基础形态，同尺寸同位置无抖动。
        if (this.symbolAnim && this.iconAnimActive) {
          SymbolGlyph(this.iconMorph ? resolveActionIconMorph(this.icon) : resolveActionIcon(this.icon))
            .fontSize(IconTokens.compact)
            .symbolEffect(new ReplaceSymbolEffect(), true)
            .fontColor([this.bead ? BEAD_INK : ColorTokens.icon])
        } else {
          SymbolGlyph(this.iconMorph ? resolveActionIconMorph(this.icon) : resolveActionIcon(this.icon))
            .fontSize(IconTokens.compact)
            .fontColor([this.bead ? BEAD_INK : ColorTokens.icon])
        }
      }
      .width(this.bead ? 36 : LayoutTokens.minTouchTarget)
      .height(this.bead ? 36 : LayoutTokens.minTouchTarget)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.useSystemMaterial && isSystemMaterialActive() ? Color.Transparent : (this.bead ? ColorTokens.glassWhite : Color.Transparent))
      .attributeModifier(this.useSystemMaterial ? (this.materialPill ? this.pillModifier : this.materialModifier) : undefined)
      .borderRadius(RadiusTokens.pill)
      .accessibilityText(this.a11yText)
    }
  }
}
