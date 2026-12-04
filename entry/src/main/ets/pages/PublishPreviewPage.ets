// 随记发布预览页（2026-11-25 内容区统一）：内容区直接复用干货审稿页的 StructuredReviewSheet
// 纯预览模式（previewOnly=true），做到「预览即详情页同款」——标题 + 海报/媒体卡 + 正文内容列。
// 顶栏（HdsNavigation 官方玻璃返回键 + 标题行）与底部「存草稿/确认发布」透明叠层栏保留在本页。
import { getUserId } from '../utils/auth';
import { PublishDraft } from '../utils/publishDraft';
import { savePostDraft, SavedPostDraft } from '../utils/postDraftStore';
import { publishFlowStore } from '../utils/publishFlowStore';
import { executePublish, PublishOutcome } from '../utils/publishExecutor';
import { safeShowToast } from '../utils/toast';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, GlassTitleRow } from '../design/components/HdsGlassBackSurface';
import { DesignButton } from '../design/components/DesignButton';
import { ColorTokens } from '../design/tokens/color';
import { SpaceTokens } from '../design/tokens/space';
import { computeBottomBarInset } from '../utils/navMode';
import { TypeTokens } from '../design/tokens/type';
import { MentionRef, StructuredDocument } from '../models/types';
import { emptyStructuredDocument } from '../utils/structuredDocument';
import { FALLBACK_VIDEO_ASPECT_RATIO } from '../utils/video';
import { resolveTextPosterStyle } from '../utils/poster/posterTokens';
import { FeedZone } from '../utils/feedZones';
import { zoneOfGenre } from '../utils/publishZones';
import { StructuredReviewSheet } from '../components/StructuredReviewSheet';
import { fixedThemeBarStyle } from '../utils/systemBar';

@Entry
@Component
struct PublishPreviewPage {
  @State draft: PublishDraft | null = null;
  @State publishing: boolean = false;
  @State error: string = '';
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  @StorageProp('currentBreakpoint') currentBreakpoint: string = 'sm';
  // 一次性初始化键：进入预览页固定一次，传给审稿组件 resetKey（预览内容只读，不需要重拆）
  private resetKey: number = 0;
  // 交给 HdsNavigation.bindToScrollable，驱动顶栏渐变模糊（内容 Scroll 由审稿组件持有）
  private pageScroller: Scroller = new Scroller();

  // 预览/编辑是单列表单：展开屏满幅 707vp 会让海报与输入行拉得过长。限宽后整列居中，
  // 顶栏与底部主操作同宽对齐（sm 不变）。
  private formWidth(): Length {
    if (this.currentBreakpoint === 'lg') {
      return 640;
    }
    if (this.currentBreakpoint === 'md') {
      return 560;
    }
    return '100%';
  }

  aboutToAppear(): void {
    this.draft = publishFlowStore.getSession().previewDraft;
    this.resetKey = Date.now();
    if (this.draft === null) {
      this.error = '草稿已失效，请返回编辑页重新预览';
    }
  }

  private currentDraft(): PublishDraft {
    return this.draft ?? {
      mode: 'photo', title: '', content: '', genre: 'share', tags: [], structuredData: {},
      structuredDocument: emptyStructuredDocument(), images: [], videoUrl: '', videoCover: '',
      videoAspectRatio: FALLBACK_VIDEO_ASPECT_RATIO,
    };
  }

  // —— 媒体字段口径：视频 > 首图 > 文字海报，与详情页媒体优先级一致 ——
  // 有图帖取首图作封面（StructuredReviewSheet 单图媒体位）；视频帖走视频分支；纯文字帖走海报分支。
  private draftMediaUrl(): string {
    const draft: PublishDraft = this.currentDraft();
    return draft.images.length > 0 ? draft.images[0] : '';
  }

  private draftVideoUrl(): string {
    return this.currentDraft().videoUrl ?? '';
  }

  // textPosterStyle 只由文本发布页写入；「照片帖但没放图」的草稿该字段缺省，
  // 必须经 resolveTextPosterStyle 归一化兜底到默认款，否则无图帖海报卡不出现（DraftBoxPage 同类实证）。
  private draftPosterStyle(): string {
    return resolveTextPosterStyle(this.currentDraft().textPosterStyle).key;
  }

  private draftZone(): FeedZone {
    const draft: PublishDraft = this.currentDraft();
    return draft.zone ?? zoneOfGenre(draft.genre);
  }

  private draftMentions(): MentionRef[] {
    const draft: PublishDraft | null = this.draft;
    return draft === null || draft.mentions === undefined ? [] : draft.mentions;
  }

  // 发布动作全部委托 executePublish（与审稿弹层共用同一份链路：校验→登录→海报→createPost→completePublish）。
  // 本页只管 publishing 状态与路由；进度/失败提示由执行器内部 toast。
  private async publish(): Promise<void> {
    if (this.publishing || this.draft === null) {
      return;
    }
    this.publishing = true;
    const outcome: PublishOutcome = await executePublish(this.currentDraft(), this.getUIContext());
    this.publishing = false;
    if (outcome.ok) {
      this.getUIContext().getRouter().back();
    }
  }

  // 存草稿：把当前预览内容持久化为草稿，并把草稿 id 同步给编辑页（下次保存覆盖同一份），
  // 然后按需求自动跳转回发布编辑界面继续修改。
  private saveCurrentDraft(): void {
    if (this.draft === null) {
      return;
    }
    try {
      const activeDraftId: string = publishFlowStore.getSession().activeDraftId;
      const saved: SavedPostDraft = savePostDraft(getUserId(), this.currentDraft(), activeDraftId);
      // intent='sync'：编辑页据此持有最新草稿 id，避免「存草稿 → 返回 → 再存」产出重复草稿。
      publishFlowStore.setActiveDraftId(saved.id);
      safeShowToast(this.getUIContext(), { message: '草稿已保存' });
      // 需求：执行存草稿后，由预览页自动跳转回发布编辑界面（预览页由编辑页 pushUrl 打开，back 即返回）。
      this.getUIContext().getRouter().back();
    } catch (e) {
      const message: string = e instanceof Error && e.message.length > 0 ? e.message : '未知错误';
      safeShowToast(this.getUIContext(), { message: '草稿保存失败：' + message });
    }
  }

  // 标题栏：官方 40vp 玻璃返回键 + stackBuilder 标题行。
  private publishPreviewTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.topBar(); },
    });
  }

  @Builder
  topBar(): void {
    GlassTitleRow({
      title: '预览',
      headlineSerif: true,
      hasSubRow: false,
      hasActions: false,
    })
  }

  build() {
    HdsNavigation() {
      // 与干货审稿页（PublishReviewPage）同标准：内容全高可穿底，底部操作栏完全透明叠在 Bottom
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          if (this.draft !== null) {
            StructuredReviewSheet({
              previewOnly: true,
              zone: this.draftZone(),
              genre: this.currentDraft().genre,
              contentText: this.currentDraft().content,
              initialDocument: emptyStructuredDocument(),
              aiAvailable: false,
              resetKey: this.resetKey,
              draftTitle: this.currentDraft().title,
              draftTags: this.currentDraft().tags,
              draftMentions: this.draftMentions(),
              draftMediaUrl: this.draftMediaUrl(),
              draftVideoUrl: this.draftVideoUrl(),
              draftPosterStyle: this.draftPosterStyle(),
              // previewOnly 下组件底部审稿按钮不渲染，以下回调不会被触发，给安全默认即可
              onConfirm: (_document: StructuredDocument, _genre: string): void => {},
              onPublishRaw: (): void => {},
              onClose: (): void => {},
              scroller: this.pageScroller,
            })
              .layoutWeight(1)
              .width('100%')
          } else {
            Column({ space: SpaceTokens.md }) {
              Text(this.error)
                .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
                .fontColor(ColorTokens.secondary)
                .textAlign(TextAlign.Center)
              DesignButton({ label: '返回编辑', variant: 'ghost', action: (): void => { this.getUIContext().getRouter().back(); } })
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
          }
        }
        .width(this.formWidth())
        .height('100%')
        .alignItems(HorizontalAlign.Start)

        // 底部操作栏：完全透明穿底（内容从按钮后方穿过，无背景/无模糊）
        if (this.draft !== null) {
          Row({ space: SpaceTokens.sm }) {
            // 次级操作 → outlined；主级 CTA → primary（与 CircleOnboarding 确认 / PublishTagPanel 完成同档）
            DesignButton({
              label: '存草稿',
              variant: 'outlined',
              fillWidth: true,
              disabled: this.publishing,
              action: (): void => { this.saveCurrentDraft(); },
            })
            .layoutWeight(1)
            DesignButton({
              label: this.publishing ? '发布中' : '确认发布',
              fillWidth: true,
              disabled: this.publishing,
              action: (): void => { this.publish(); },
            })
            .layoutWeight(1)
          }
          .width(this.formWidth())
          .padding({ left: SpaceTokens.md, right: SpaceTokens.md, top: SpaceTokens.sm, bottom: SpaceTokens.md + computeBottomBarInset() })
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.publishPreviewTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor(ColorTokens.canvas)
  }
}
