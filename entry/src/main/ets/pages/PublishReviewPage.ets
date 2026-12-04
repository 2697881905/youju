// 审稿路由页（2026-11-25）：bindContentCover 模态内嵌 HdsNavigation 的标题栏拿不到官方材质
// 通道（栏体呈实色底），审稿层迁为独立路由页——页面级 HdsNavigation 拥有完整材质通道
// （与全站二级页同款：官方玻璃返回键 + 栏级材质 + 渐变模糊）。
// 内容组件 StructuredReviewSheet 保持纯内容：相位机 / AI 拆块 / EMPTY 预览常驻 / 海报卡 /
// 确认发布与按原文发布出口全部原样，本页只做两件事——把 publishFlowStore 草稿映射成 props、
// 把确认结果走 executePublish（与预览页共用同一发布链路）。
import { aiAssistEnabled } from '../services/api';
import { AI_FEATURE_HIDDEN } from '../utils/aiGating';
import { Genre, MentionRef, StructuredDocument } from '../models/types';
import { PublishDraft } from '../utils/publishDraft';
import { publishFlowStore } from '../utils/publishFlowStore';
import { executePublish, PublishOutcome } from '../utils/publishExecutor';
import { savePostDraft, SavedPostDraft } from '../utils/postDraftStore';
import { getUserId } from '../utils/auth';
import { safeShowToast } from '../utils/toast';
import { collectStructuredData } from '../utils/structuredFields';
import { emptyStructuredDocument, structuredDocumentFromLegacy } from '../utils/structuredDocument';
import { FeedZone } from '../utils/feedZones';
import { zoneOfGenre } from '../utils/publishZones';
import { StructuredReviewSheet } from '../components/StructuredReviewSheet';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions, HdsNavigationIconOptions, HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { buildPageTitleBarOptions, GlassTitleRow } from '../design/components/HdsGlassBackSurface';
import { DesignButton } from '../design/components/DesignButton';
import { buildPageTransition } from '../utils/styles';
import { ColorTokens } from '../design/tokens/color';
import { SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { fixedThemeBarStyle } from '../utils/systemBar';

const INSIGHT_GENRES: string[] = ['review', 'pitfall', 'tutorial', 'debate'];

@Entry
@Component
struct PublishReviewPage {
  @State private draft: PublishDraft | null = null;
  // AI 能力落定前不挂审稿层：StructuredReviewSheet 在 aboutToAppear 里依 aiAvailable 决定是否
  // 发起拆块，早挂会用 false 直接落到空态、让 AI 整理白白失效。
  @State private aiAvailable: boolean = false;
  @State private aiReady: boolean = false;
  // 组件复用时强制重新初始化（bindContentCover 时代的自救开关，路由页只赋一次）
  @State private resetKey: number = 0;
  // 发布请求进行中：审稿层按钮未受父控，用守卫防重复提交
  @State private publishing: boolean = false;
  // 加号 Menu 信号：content.menu 圆钮 action 在本页、openMenu 与 document 在审稿组件内，
  // 跨组件经信号桥接（Index→ProfilePage profileShareSeq 同款先例）
  @State private addBlockSignal: number = 0;
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  // 审稿内容滚动源：传给内容组件 + HdsNavigation.bindToScrollable 驱动栏级渐变模糊（与随记预览页同款）
  private reviewScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.draft = publishFlowStore.getSession().previewDraft;
    this.resetKey = Date.now();
    if (AI_FEATURE_HIDDEN) {
      // AI 功能合规下架期间跳过 AI 可用性请求：审稿层直接手动起步（aiAvailable=false）
      this.aiAvailable = false;
      this.aiReady = true;
      return;
    }
    aiAssistEnabled()
      .then((enabled: boolean): void => {
        this.aiAvailable = enabled;
        this.aiReady = true;
      })
      .catch((): void => {
        this.aiAvailable = false;
        this.aiReady = true;
      });
  }


  private zone(): FeedZone {
    const draft: PublishDraft | null = this.draft;
    if (draft === null) {
      return 'insight';
    }
    return draft.zone ?? zoneOfGenre(draft.genre);
  }

  private initialDocument(): StructuredDocument {
    const draft: PublishDraft | null = this.draft;
    if (draft === null) {
      return emptyStructuredDocument();
    }
    return draft.structuredDocument ?? structuredDocumentFromLegacy(draft.structuredData, draft.genre);
  }

  private hasVideo(): boolean {
    const draft: PublishDraft | null = this.draft;
    return draft !== null && draft.videoUrl !== undefined && draft.videoUrl.length > 0;
  }

  // 与迁移前三页的 reviewSheet() 传参同口径：Photo/Text 不传封面图，Video 传首帧封面
  private draftMediaUrl(): string {
    const draft: PublishDraft | null = this.draft;
    if (draft === null || !this.hasVideo()) {
      return '';
    }
    return draft.videoCover ?? '';
  }

  private draftVideoUrl(): string {
    const draft: PublishDraft | null = this.draft;
    return draft === null ? '' : (draft.videoUrl ?? '');
  }

  // 视频帖媒体位永远进视频分支，样式 key 传空（与原视频页一致）
  private draftPosterStyle(): string {
    const draft: PublishDraft | null = this.draft;
    if (draft === null || this.hasVideo()) {
      return '';
    }
    return draft.textPosterStyle ?? '';
  }

  // 作者倾向体裁：干货固定传空串让模型自推断；随记传已选体裁
  private genreProp(): string {
    const draft: PublishDraft | null = this.draft;
    if (draft === null) {
      return '';
    }
    return this.zone() === 'insight' ? '' : draft.genre;
  }

  private draftTitleProp(): string {
    return this.draft === null ? '' : this.draft.title;
  }

  private draftTagsProp(): string[] {
    return this.draft === null ? [] : this.draft.tags;
  }

  private draftMentionsProp(): MentionRef[] {
    const draft: PublishDraft | null = this.draft;
    return draft === null || draft.mentions === undefined ? [] : draft.mentions;
  }

  // 迁移自三页 confirmPublish：AI 推断体裁优先，否则作者倾向；干货区仍无合法体裁则回退 review
  private async confirmPublish(document: StructuredDocument, genre: string): Promise<void> {
    const base: PublishDraft | null = this.draft;
    if (this.publishing || base === null) {
      return;
    }
    this.publishing = true;
    let nextGenre: Genre = base.genre;
    if (INSIGHT_GENRES.indexOf(genre) >= 0) {
      nextGenre = genre as Genre;
    } else if (this.zone() === 'insight') {
      nextGenre = 'review';
    }
    const outcome: PublishOutcome = await executePublish(this.composeDraft(base, nextGenre, document),
      this.getUIContext());
    this.publishing = false;
    if (outcome.ok) {
      this.finish();
    }
  }

  // 迁移自三页 publishRaw：不结构化、不带信息块，按原文发布并显式豁免干货闸门
  private async publishRaw(): Promise<void> {
    const base: PublishDraft | null = this.draft;
    if (this.publishing || base === null) {
      return;
    }
    this.publishing = true;
    const outcome: PublishOutcome = await executePublish(
      this.composeDraft(base, 'review', emptyStructuredDocument()),
      this.getUIContext(), { allowEmptyStructured: true });
    this.publishing = false;
    if (outcome.ok) {
      this.finish();
    }
  }

  // 存草稿：与随记预览页同款出口（写 latest 草稿 + activeDraftId + 返回编辑页），
  // 写入当前整理结果 document（体裁按草稿原体裁静默保留，草稿字段不与发布口径耦合）。
  private saveDraft(document: StructuredDocument): void {
    const base: PublishDraft | null = this.draft;
    if (base === null) {
      return;
    }
    try {
      const activeDraftId: string = publishFlowStore.getSession().activeDraftId;
      const saved: SavedPostDraft = savePostDraft(getUserId(), this.composeDraft(base, base.genre, document), activeDraftId);
      publishFlowStore.setActiveDraftId(saved.id);
      safeShowToast(this.getUIContext(), { message: '草稿已保存' });
      this.getUIContext().getRouter().back();
    } catch (e) {
      const message: string = e instanceof Error && e.message.length > 0 ? e.message : '未知错误';
      safeShowToast(this.getUIContext(), { message: '草稿保存失败：' + message });
    }
  }

  // 发布提交用的草稿：结构化信息块换成本次审稿结果，其余字段（媒体/合集/提及/海报样式）原样带走。
  // structuredData 仍按最终体裁收敛一次——与原三页「用内存结构化字段按新体裁重算」等价。
  private composeDraft(base: PublishDraft, genre: Genre, document: StructuredDocument): PublishDraft {
    return {
      mode: base.mode,
      title: base.title,
      content: base.content,
      genre: genre,
      zone: base.zone ?? zoneOfGenre(base.genre),
      tags: base.tags,
      structuredData: collectStructuredData(base.structuredData, genre),
      structuredDocument: document,
      images: base.images,
      videoUrl: base.videoUrl,
      videoCover: base.videoCover,
      videoAspectRatio: base.videoAspectRatio,
      textPosterStyle: base.textPosterStyle,
      mentions: base.mentions,
      collectionId: base.collectionId,
    };
  }

  // 发布成功（executePublish 已 completePublish）后回编辑页：发布页收到 reset 会话已清空表单，
  // 与随记路径（预览页 back 回发布页）同一落点。
  private finish(): void {
    this.getUIContext().getRouter().back();
  }

  // 右上角加号钮 = 官方 content.menu 圆钮（sys.symbol.plus）：与返回键同源继承栏级
  // EXQUISITE 玻璃珠。自绘浮层拿不到栏级材质，且 position 伸进栏体区域的触摸会被栏层拦截。
  private reviewMenuItems(): HdsNavigationMenuItemOptions[] {
    const content: HdsNavigationIconOptions = {
      icon: new SymbolGlyphModifier($r('sys.symbol.plus'))
        .fontSize(24)
        .fontColor([ColorTokens.primary]),
      label: '添加信息块',
      action: (): void => { this.addBlockSignal += 1; },
    };
    return [{ content }];
  }

  private reviewTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.topBar(); },
      menuItems: this.reviewMenuItems(),
    });
  }

  // 居中单行标题「预览」：AI 状态副标题已删除（副标题会把标题块撑高，且路由页顶栏只留身份行）
  @Builder
  topBar(): void {
    GlassTitleRow({
      title: '预览',
      headlineSerif: true,
      hasSubRow: false,
      hasActions: false,
    })
  }

  @Builder
  missingDraftBody(): void {
    Column({ space: SpaceTokens.md }) {
      Text('草稿已失效，请返回编辑页重新发布')
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
        .textAlign(TextAlign.Center)
      DesignButton({
        label: '返回编辑',
        variant: 'ghost',
        action: (): void => { this.getUIContext().getRouter().back(); },
      })
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  aiLoadingBody(): void {
    Column({ space: SpaceTokens.md }) {
      LoadingProgress()
        .width(36)
        .height(36)
        .color(ColorTokens.brand)
      Text('正在确认 AI 整理能力')
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.tertiary)
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    HdsNavigation() {
      Column() {
        // 让位条已移入审稿组件内部 Scroll 首行（滚动内容的一部分）——只有让位条在 Scroll 内，
        // 内容才能在滚动时穿过栏体后方（栏后纯 canvas 底会显成实心栏，穿底才有渐变模糊）。
        if (this.draft === null) {
          this.missingDraftBody()
        } else if (!this.aiReady) {
          this.aiLoadingBody()
        } else {
          StructuredReviewSheet({
            zone: this.zone(),
            addBlockSignal: this.addBlockSignal,
            genre: this.genreProp(),
            contentText: this.draft.content,
            initialDocument: this.initialDocument(),
            aiAvailable: this.aiAvailable,
            resetKey: this.resetKey,
            draftTitle: this.draftTitleProp(),
            draftTags: this.draftTagsProp(),
            draftMentions: this.draftMentionsProp(),
            draftMediaUrl: this.draftMediaUrl(),
            draftVideoUrl: this.draftVideoUrl(),
            draftPosterStyle: this.draftPosterStyle(),
            onSaveDraft: (document: StructuredDocument, _genre: string): void => { this.saveDraft(document); },
            onConfirm: (document: StructuredDocument, genre: string): void => {
              this.confirmPublish(document, genre);
            },
            onPublishRaw: (): void => { this.publishRaw(); },
            onClose: (): void => { this.getUIContext().getRouter().back(); },
            scroller: this.reviewScroller,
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
    .titleBar(this.reviewTitleBarOptions())
    // 顶栏渐变模糊的驱动源（随记预览页同款）；缺这行栏体回退实色底
    .bindToScrollable([this.reviewScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor(ColorTokens.canvas)
    // 路由页必配转场：缺转场时真实触摸会被转场状态机禁用（全站铁律，三页同款）
    .transition(buildPageTransition())
  }
}