// AI 优化预览页（2026-11-29）：发布页生成新旧对照后 pushUrl 打开。
// 为什么是独立路由页而不是 bindContentCover 弹层：bindContentCover 内嵌 HdsNavigation 的
// 标题栏拿不到官方材质通道（栏体呈实色底，PublishReviewPage 同因迁移）。页面级 HdsNavigation
// 才有完整「栏级沉浸材质 + 官方玻璃圆钮」——玻璃顶栏三件套（options 工厂 / GlassTitleRow /
// 穿底让位条）与右上角取消图标钮（官方 content.menu 圆钮，自动继承 EXQUISITE 玻璃珠）都在本页落地。
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type {
  HdsNavigationTitleBarOptions,
  HdsNavigationMenuItemOptions,
  HdsNavigationIconOptions,
} from '@kit.UIDesignKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { AiPolishPreviewSheet } from '../components/AiPolishPreviewSheet';
import { buildPageTitleBarOptions, GlassTitleRow } from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { ColorTokens } from '../design/tokens/color';
import { resolveActionIcon } from '../utils/actionIcons';
import { aiPolishPreviewStore, AiPolishPreviewDraft } from '../utils/aiPolishPreviewStore';
import { buildPageTransition } from '../utils/styles';
import { fixedThemeBarStyle } from '../utils/systemBar';

@Entry
@Component
struct AiPolishPreviewPage {
  @State private draft: AiPolishPreviewDraft | null = null;
  // 交给 HdsNavigation.bindToScrollable 驱动栏级渐变模糊（内容 Scroll 由预览组件持有，同一实例）
  private pageScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.draft = aiPolishPreviewStore.getDraft();
  }

  // 取消 / 返回：不动原稿，直接回发布页（发布页 onPageShow 取不到 applied，不回填）
  private close(): void {
    this.getUIContext().getRouter().back();
  }

  // 应用所选：结果写回跨页会话，然后返回编辑页回填
  private apply(applyTitle: boolean, applyContent: boolean): void {
    aiPolishPreviewStore.apply(applyTitle, applyContent);
    this.getUIContext().getRouter().back();
  }

  // 右上角「取消」= 官方 content.menu 图标圆钮：与返回键同一栏级 EXQUISITE 玻璃珠通道，
  // 不需要另挂组件级材质；label 承担无障碍语义。
  private cancelMenuItems(): HdsNavigationMenuItemOptions[] {
    const content: HdsNavigationIconOptions = {
      icon: new SymbolGlyphModifier(resolveActionIcon('close'))
        .fontSize(24)
        .fontColor([ColorTokens.primary]),
      label: '取消',
      action: (): void => { this.close(); },
    };
    return [{ content: content }];
  }

  // 标题栏三件套之①：工厂产出栏样式 + 官方玻璃返回键 + 栏级沉浸材质
  private titleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.close(); },
      stackBuilder: (): void => { this.titleRow(); },
      menuItems: this.cancelMenuItems(),
    });
  }

  // 标题栏三件套之②：GlassTitleRow 居中标题（headline 衬线档，与发布预览/审稿页同款）
  @Builder
  titleRow(): void {
    GlassTitleRow({
      title: 'AI 优化预览',
      headlineSerif: true,
      hasSubRow: false,
      hasActions: false,
    })
  }

  // 空态兜底：进程恢复等场景下会话已丢，给返回入口而不是空白页
  @Builder
  missingDraftBody(): void {
    Column() {
      EmptyState({
        title: '优化结果已失效',
        message: '请返回编辑页重新生成 AI 优化预览',
        actionLabel: '返回编辑',
        onAction: (): void => { this.close(); },
      })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    HdsNavigation() {
      Column() {
        if (this.draft === null) {
          this.missingDraftBody()
        } else {
          AiPolishPreviewSheet({
            oldTitle: this.draft.oldTitle,
            newTitle: this.draft.newTitle,
            oldContent: this.draft.oldContent,
            newContent: this.draft.newContent,
            scroller: this.pageScroller,
            onApply: (applyTitle: boolean, applyContent: boolean): void => {
              this.apply(applyTitle, applyContent);
            },

          })
            .layoutWeight(1)
            .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.titleBarOptions())
    // 栏体渐变模糊/沉浸材质的驱动源；缺这行栏体回退实色底
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor(ColorTokens.canvas)
    // 路由页必配转场：缺转场时真实触摸会被转场状态机禁用（全站铁律）
    .transition(buildPageTransition())
  }
}