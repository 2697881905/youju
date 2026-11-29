// HdsMiniBarButton —— 浮动迷你栏按钮组件（源码集成本地化）。
//
// 来源：ohpm 三方包 hds_button@1.0.1（作者 SummerKaze，Apache-2.0）
//   https://ohpm.openharmony.cn/#/cn/detail/hds_button
//   https://gitcode.com/SummerKaze/HdsButton_Component
//
// ⚠️ 为什么不直接 ohpm 依赖：该 HAR 声明的 compatibleSdkVersion 高于本工程的
// 6.0.0(20)，hvigor 构建期 SDK 校验（00306004）直接拒绝。本页仅在 API 23+ 设备
// 进入（设置页入口已按 isImmersiveLightSenseSupported() 门禁），运行时安全由入口
// 保证，故将源码落库本地集成。
//
// 原理：内部用「Row 包 HdsTabs」借悬浮态 barFloatingStyle 的官方材质渲染通道，
// 在任意容器里出真沉浸光感玻璃（磨砂/折射/高光）——普通组件挂 systemMaterial
// 在覆盖层不出图（§7.6.26），这是唯一能在覆盖层拿到玻璃质感的通道。
//
// ⚠️⚠️ 与上游 1.0.1 的第二处差异（有据工程铁律，AGC 审核问题①）：上游 import 了
// @hms.hds.hdsMaterial 用于材质参数的枚举类型——该模块在 API 22 及以下设备运行时
// 不存在，任何静态 import 它的文件进启动链路都会加载即崩。本组件被主框架 Index.ets
// （启动页）引用，必须斩断：materialType/materialLevel 参数类型从枚举改为 number，
// 使用处传数值字面量（IMMERSIVE=101 / EXQUISITE=0 / ADAPTIVE=10，对照见
// utils/immersiveMaterial.ets 头部；HdsTabs.barFloatingStyle 的 systemMaterialEffect
// 接受数值字面量，Index.ets 已真机验证）。除上述两处外代码与上游 1.0.1 一致。
//
// ⚠️ 与上游的第三处差异：内部 HdsTabs 加 .scrollable(false)。上游没关内部滑动，
// Tabs 内置滑动手势（子节点）会在手势竞争中吃掉横向滑动，宿主挂在外层的
// PanGesture 永远收不到 onActionUpdate——玻璃珠无法拖动（真机实证 2026-10-26）。
// 本组件作为指示器使用，内部只有一颗空 TabContent，禁滑无副作用。

import { HdsTabs } from '@kit.UIDesignKit';
import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';

// 符号点击动画播放窗口（design §2.2）：isActive 只作播放窗口，播一次即复位，否则下次不播。
const SYMBOL_ANIM_WINDOW_MS: number = 420;

/**
 * HdsMiniBarButton 浮动迷你栏按钮组件
 * 基于 HdsTabs 的沉浸光感浮动按钮，支持全方位自定义配置
 */
@ComponentV2
export struct HdsMiniBarButton {
  // ==================== 尺寸参数 ====================

  /**
   * 按钮栏宽度
   * @default 50
   */
  @Param barWidth: number = 50;

  /**
   * 按钮栏高度
   * @default 50
   */
  @Param barHeight: number = 50;

  /**
   * 容器内边距（防止光效被裁切）
   * @default 8
   */
  @Param contentPadding: number = 8;

  /**
   * 容器尺寸，优先使用此值，未设置时自动计算
   * @default undefined
   */
  @Param containerSize: SizeOptions | undefined = undefined;

  // ==================== 图标参数 ====================

  /**
   * 图标资源（SymbolGlyph 资源类型）
   * @default $r('sys.symbol.plus')
   */
  @Param iconResource: Resource = $r('sys.symbol.plus');

  /**
   * 图标动作名（ACTION_ICONS 键）。非空时走 C-ICON-MORPH@1 形态动画，
   * 此时 iconResource 被忽略；为空则保持原 iconResource 静态渲染。
   * @default ''
   */
  @Param iconName: string = '';

  /**
   * 图标大小
   * @default 27
   */
  @Param iconSize: number = 27;

  /**
   * 图标颜色数组（支持渐变效果）
   * @default [Color.Gray]
   */
  @Param iconColor: ResourceColor[] = [Color.Gray];

  // ==================== 浮动样式参数 ====================

  /**
   * 遮罩颜色
   * @default Color.Transparent
   */
  @Param maskColor: ResourceColor = Color.Transparent;

  /**
   * 按钮栏底部边距
   * @default 8
   */
  @Param barBottomMargin: number = 8;

  /**
   * 材质类型（沉浸式效果）
   * @default hdsMaterial.MaterialType.IMMERSIVE
   */
  @Param materialType: number = 101;

  /**
   * 材质级别
   * @default hdsMaterial.MaterialLevel.ADAPTIVE
   */
  @Param materialLevel: number = 10;

  // ==================== 布局参数 ====================

  /**
   * 按钮栏位置
   * @default BarPosition.End
   */
  @Param barPosition: BarPosition = BarPosition.End;

  /**
   * 按钮栏是否与内容重叠
   * @default true
   */
  @Param barOverlap: boolean = true;

  // ==================== 事件回调 ====================

  /**
   * 按钮点击事件回调
   * @default undefined
   */
  @Param onButtonClick: (() => void) | undefined = undefined;

  // ==================== 点击动画 ====================

  /**
   * 内置符号点击动画开关（默认图标通道生效；自定义内容槽无符号可播）
   * @default true
   */
  @Param symbolAnim: boolean = true;

  @Local iconAnimActive: boolean = false;
  // 窗口内显示第二形态（C-ICON-MORPH@1），窗口结束还原为基础形态
  @Local iconMorph: boolean = false;
  private forwardTimer: number = -1;
  private reverseTimer: number = -1;
  // 点击锁（普通成员，不驱动 UI）：窗口内只认第一次点击，防重复回调与动画叠加
  private tapLocked: boolean = false;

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
  // 靠 if 分支重建播放反向 Replace；再 420ms 关窗口解锁。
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
      if (this.onButtonClick) {
        this.onButtonClick();
      }
      this.forwardTimer = setTimeout((): void => {
        this.forwardTimer = -1;
        this.tapLocked = false;
      }, SYMBOL_ANIM_WINDOW_MS);
      return;
    }
    this.iconMorph = true;
    this.iconAnimActive = true;
    if (this.onButtonClick) {
      this.onButtonClick();
    }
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

  // ==================== 构建函数 ====================

  /**
   * 默认按钮图标构建函数
   * 使用 SymbolGlyph 渲染默认图标；iconName 非空时按 C-ICON-MORPH@1 切换第二形态
   */
  @Builder
  defaultButtonBuilder() {
    // Stack 包裹条件分支：@Builder 根级 if 包裹单组件在真机上不产出节点（已知渲染坑）
    Stack() {
      if (this.symbolAnim && this.iconAnimActive) {
        SymbolGlyph(this.iconMorph ? this.morphIcon() : this.baseIcon())
          .fontSize(this.iconSize)
          .symbolEffect(new ReplaceSymbolEffect(), true)
          .fontColor(this.iconColor)
      } else {
        SymbolGlyph(this.iconMorph ? this.morphIcon() : this.baseIcon())
          .fontSize(this.iconSize)
          .fontColor(this.iconColor)
      }
    }
  }

  private baseIcon(): Resource {
    return this.iconName !== '' ? resolveActionIcon(this.iconName) : this.iconResource;
  }

  private morphIcon(): Resource {
    return this.iconName !== '' ? resolveActionIconMorph(this.iconName) : this.iconResource;
  }

  /**
   * 自定义内容槽位
   * 默认使用图标构建函数，可通过尾随闭包自定义内容
   */
  @BuilderParam buttonContent: () => void = this.defaultButtonBuilder;

  // ==================== 私有方法 ====================

  /**
   * 计算容器尺寸
   * 如果已设置 containerSize 则直接使用，否则根据 barWidth、barHeight 和 padding 计算
   * @returns 容器尺寸配置
   */
  private getComputedContainerSize(): SizeOptions {
    if (this.containerSize !== undefined) {
      return this.containerSize;
    }
    return {
      width: this.barWidth + this.contentPadding * 4,
      height: this.barHeight + this.contentPadding * 4
    };
  }

  // ==================== UI 构建 ====================

  /**
   * 构建组件 UI
   * 使用 Row 包裹 HdsTabs 实现浮动按钮效果
   */
  build() {
    Row() {
      HdsTabs() {
        TabContent()
          .tabBar(this.buttonContent())
      }
      .barWidth(this.barWidth)
      .barHeight(this.barHeight)
      .barOverlap(this.barOverlap)
      .barPosition(this.barPosition)
      // 本地化第三处差异：禁内部滑动——否则 Tabs 内置手势吃掉宿主的 PanGesture（见头注释）。
      .scrollable(false)
      .barFloatingStyle({
        gradientMask: {
          maskColor: this.maskColor
        },
        barBottomMargin: this.barBottomMargin,
        systemMaterialEffect: {
          materialType: this.materialType,
          materialLevel: this.materialLevel
        }
      })
      .onTabBarClick(() => {
        this.handlePress();
      })
    }
    .size(this.getComputedContainerSize())
    .padding(this.contentPadding)
  }
}
