// 结构化审稿弹层（2026-11-07 发布流改版的核心）：发布页点「发布」→ 全屏 bindSheet 挂载。
// 三态：loading（AI 拆块中）→ ready（块折叠单行卡，点开微调/排序/删块）→ 确认即发布；
// AI 失败或不可用 → empty 态（选骨架或手动加块），发布永不被 AI 卡死。
// 编辑页手填过块时直接进 ready 展示现有块，不重调 AI、不覆盖手填内容。
import { image } from '@kit.ImageKit';
import {
  Genre,
  MentionRef,
  StructuredBlock,
  StructuredBlockType,
  StructuredDocument,
} from '../models/types';
import {
  addStructuredBlock,
  collectStructuredDocument,
  emptyStructuredDocument,
  moveStructuredBlock,
  removeStructuredBlock,
  structuredBlockTypeHint,
  structuredBlockTypeLabel,
  structuredBlockTypesForGenre,
  structuredItemsText,
  withStructuredBlockItems,
  withStructuredBlockText,
} from '../utils/structuredDocument';
import { structuredDocumentFromTemplate, structuredTemplatesForGenre,
  StructuredTemplateMeta, STRUCTURED_TEMPLATES } from '../utils/structuredTemplates';
import { aiStructureDraft, AiDraftResult, resolveDisplayImageUrl } from '../services/api';
import { FeedZone } from '../utils/feedZones';
import { safeShowToast } from '../utils/toast';
import { ComponentContent, UIContext } from '@kit.ArkUI';


import { DetailPostHeader } from './DetailPostHeader';
import { DetailPostContent } from './DetailPostContent';
import { GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { AiContentBadge } from '../design/components/AiContentBadge';
import { AI_FEATURE_HIDDEN } from '../utils/aiGating';
import { VideoPlayer } from './VideoPlayer';
import { DesignButton } from '../design/components/DesignButton';
import { SoftChip } from '../design/components/SoftChip';
import { Pressable } from '../design/motion/Pressable';
import { ColorTokens } from '../design/tokens/color';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { computeBottomBarInset } from '../utils/navMode';
import { CustomBlockFormat, loadCustomBlockFormats, removeCustomBlockFormat, saveCustomBlockFormat } from '../utils/customBlockFormats';
import { publishGenreMeta } from '../utils/publishGenres';
import { getCurrentUser } from '../utils/auth';
import { FALLBACK_VIDEO_ASPECT_RATIO } from '../utils/video';
import { StructuredFieldPair } from '../utils/structuredFields';
import { renderPosterPixelMap } from '../utils/poster/posterRender';
import { resolveTextPosterStyle } from '../utils/poster/posterTokens';

// 审稿阶段：0=AI 拆块中 1=就绪（可编辑可发布） 2=手动起步（AI 失败/不可用）
const PHASE_LOADING: number = 0;
const PHASE_READY: number = 1;
const PHASE_EMPTY: number = 2;

const MAX_BLOCKS: number = 8;

// 组件内持状态必须具体化：三元不能直接当 @State 初始化的 Record 索引读取
function genreDisplayName(genre: string): string {
  switch (genre) {
    case 'review': return '测评';
    case 'pitfall': return '避坑';
    case 'tutorial': return '教程';
    case 'debate': return '辩论';
    case 'share': return '分享';
    default: return '结构化';
  }
}

function templateTitle(key: string): string {
  for (const template of STRUCTURED_TEMPLATES) {
    if (template.key === key) {
      return template.title;
    }
  }
  return '';
}

function toGenre(value: string): Genre | undefined {
  if (value === 'review' || value === 'pitfall' || value === 'tutorial'
    || value === 'debate' || value === 'share') {
    return value as Genre;
  }
  return undefined;
}


// 加号钮锚点 id：openMenu 的 target 必须是真实组件 id（圆钮 HDS 内部渲染无 id）
const REVIEW_ADD_BLOCK_BTN_ID: string = 'review-add-block-btn';

// 加号 Menu 的动作闭包（ComponentContent 全局 @Builder 无法捕获组件 this，
// 经 params class 闭包转发——PostDetail moreMenuBuilder 同款做法）。
class AddMenuActions {
  readonly onCustom: () => void;
  readonly onRetry: () => void;
  readonly onFormats: () => void;

  constructor(onCustom: () => void, onRetry: () => void, onFormats: () => void) {
    this.onCustom = onCustom;
    this.onRetry = onRetry;
    this.onFormats = onFormats;
  }
}

// 加号 Menu content builder（openMenu 专用，wrapBuilder 封装）：固定三项。
@Builder
function addMenuBuilder(actions: AddMenuActions): void {
  Menu() {
    MenuItem({ content: '自定义结构化样式' })
      .onClick((): void => { actions.onCustom(); })
    MenuItem({ content: '常用样式' })
      .onClick((): void => { actions.onFormats(); })
    MenuItem({ content: '使用默认结构化模版' })
      .onClick((): void => { actions.onRetry(); })
  }
}

// 加号气泡引导（EMPTY 态关整理弹窗后一次性指向加号钮）：动作闭包同款转发
class AddHintBubbleActions {
  readonly onTap: () => void;

  constructor(onTap: () => void) {
    this.onTap = onTap;
  }
}

// 引导气泡 content builder（openMenu 专用）：单条提示，点击直达「新建信息块」面板。
@Builder
function addHintBubbleBuilder(actions: AddHintBubbleActions): void {
  Menu() {
    MenuItem({ content: '在这里自定义结构化信息' })
      .onClick((): void => { actions.onTap(); })
  }
}

@Component
export struct StructuredReviewSheet {
  // 作者倾向体裁（不是「已选体裁」）：干货发布固定传空串，让模型在干货候选内自由推断；
  // 最终回传的体裁由 onConfirm 的 inferredGenre 优先决定。
  @Prop genre: string = '';
  // 内容区：随记不做结构化（不调 AI，直接给骨架/原文出口）
  @Prop zone: FeedZone = 'insight';
  // AI 拆块的原料 = 发布页正文（AI 只做原文驱动的整理，没有正文就没有依据）
  @Prop contentText: string = '';
  // 发布页已手填的结构化文档：非空时直接进 ready，不重调 AI
  @Prop initialDocument: StructuredDocument = emptyStructuredDocument();
  @Prop aiAvailable: boolean = false;
  // 每次打开弹层自增：全屏 bindSheet 可能复用组件实例（不重新 aboutToAppear），
  // 靠 key 变化强制重新初始化，保证「改完正文再点发布」拿到的是最新拆块结果。
  @Prop @Watch('onResetKeyChanged') resetKey: number = 0;
  // 宿主页 content.menu 加号圆钮的弹菜单信号（@Prop 初始化不触发 @Watch，只在父递增时触发）
  @Prop @Watch('onAddBlockSignalChanged') addBlockSignal: number = 0;
  // 内容滚动源由宿主页面传入（bindToScrollable 驱动顶栏渐变模糊）；普通成员传参（@Prop 不支持 Scroller 类实例）
  scroller: Scroller = new Scroller();
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  // 存草稿出口（干货审稿页传入；未传则按钮区不出现存草稿钮）；带当前整理结果与体裁
  onSaveDraft?: (document: StructuredDocument, genre: string) => void = undefined;
  // 纯预览模式（随记预览页）：零 AI / 零引导 / 零审稿交互，phase 恒 READY，直接渲染详情页同款内容；
  // false 时行为与干货审稿页完全一致（零回归）。普通成员，构造时传。
  previewOnly: boolean = false;

  // 预览数据由发布页草稿传入（C-302）：ready 态渲染 = 详情页内容列，作者发布前所见即所得
  @Prop draftTitle: string = '';
  @Prop draftTags: string[] = [];
  @Prop draftMentions: MentionRef[] = [];
  @Prop draftMediaUrl: string = '';
  @Prop draftVideoUrl: string = '';
  // C-304/C-303：无图无视频帖的封面海报样式 key；非空时媒体位渲染与发布产物同源的海报卡
  // （长文/图文页传各自 textPosterStyle，视频页恒传 ''——视频帖媒体位永远进海报分支）
  @Prop draftPosterStyle: string = '';

  // 确认发布：document 为审稿后的最终文档，genre 为 AI 推断体裁（供发布页回填分段栏）
  onConfirm: (document: StructuredDocument, genre: string) => void =
    (_document: StructuredDocument, _genre: string): void => {};
  onClose: () => void = (): void => {};
  // 「按原文发布」出口：无信息块、不结构化，由发布页显式豁免闸门
  onPublishRaw: () => void = (): void => {};

  @State private document: StructuredDocument = emptyStructuredDocument();
  @State private phase: number = PHASE_LOADING;
  @State private expandedBlockId: string = '';
  @State private aiBusy: boolean = false;
  @State private inferredGenre: string = '';

  @State private skeletonShown: boolean = false;
  // C-402 整理弹窗显隐：EMPTY 进入路径自动弹出（首次），可关闭；关闭后经预览尾部轻提示条重开
  @State private guideSheetShown: boolean = false;
  // AI 失败的具体原因（额度用尽 / 服务不可用 / 拆不出块）：空态标题与副标题据此区分，避免一律「拆不出块」
  @State private emptyReason: string = '';
  // 空态骨架 chips 的选中态：最近一次应用的骨架 key，选中面走 brandTint（屏4）
  @State private appliedTemplateKey: string = '';

  // C-303 海报卡成品（scale=1 全尺寸 ≈5.9MiB）：渲染完成前为 null，媒体位显示底色占位。
  // 渲染放 setTimeout 异步执行，避免阻塞弹层首帧；离场/复用重渲染时按先例释放旧图。
  @State private posterMap: image.PixelMap | null = null;
  // 组件销毁后 setTimeout 回调可能仍在队列：置位守卫，避免销毁后赋值导致 PixelMap 泄漏
  private posterDisposed: boolean = false;
  // 右上角加号钮的 Menu 载体（openMenu 需自行维护 content 支持换选项集）
  private addBlockMenuContent: ComponentContent<AddMenuActions> | null = null;
  // 「新建信息块」半模态面板：选样式 + 块名/内容全自定义（可勾选同时存为常用格式）
  @State private addBlockSheetShown: boolean = false;
  @State private newBlockStyle: StructuredBlockType = 'insight';
  @State private newBlockName: string = '';
  @State private newBlockContent: string = '';
  @State private newBlockLeft: string = '';
  @State private newBlockRight: string = '';
  @State private newBlockSaveFormat: boolean = false;
  // 「常用样式」管理弹层：查看/一键复用/删除已存格式 + 直达「新建常用样式」
  @State private formatSheetShown: boolean = false;
  // 引导气泡（指向加号钮）的 openMenu 载体与延迟弹出的定时器（等整理弹窗收起动画播完）
  private hintBubbleContent: ComponentContent<AddHintBubbleActions> | null = null;
  private hintBubbleTimer: number = -1;
  // 常用格式 @State 镜像：AppStorage 直读（loadCustomBlockFormats）不建立响应绑定——
  // 删除后 AppStorage 更新但组件不重渲染，列表项不消失（2026-12-05 用户报根因）。
  // 所有打开弹层/增删路径同步刷新此镜像，ForEach 只消费它。
  @State private customFormats: CustomBlockFormat[] = [];

  aboutToAppear(): void {
    this.posterDisposed = false;
    this.setup();
    this.requestPosterRender();
  }

  aboutToDisappear(): void {
    this.addBlockMenuContent = null;
    if (this.hintBubbleTimer >= 0) {
      clearTimeout(this.hintBubbleTimer);
      this.hintBubbleTimer = -1;
    }
    this.hintBubbleContent = null;
    this.posterDisposed = true;
    const map: image.PixelMap | null = this.posterMap;
    if (map !== null) {
      map.release().catch((): void => {});
      this.posterMap = null;
    }
  }

  private onResetKeyChanged(): void {
    this.setup();
    this.requestPosterRender();
  }

  // 宿主页加号圆钮 → 弹加号 Menu（自定义结构化样式 / 常用样式 / 使用默认结构化模版）
  private onAddBlockSignalChanged(): void {
    this.showAddBlockMenu();
  }

  private setup(): void {
    this.document = this.initialDocument;
    this.inferredGenre = this.genre;
    this.expandedBlockId = '';
    this.skeletonShown = false;
    this.guideSheetShown = false;
    this.appliedTemplateKey = '';

    if (this.previewOnly) {
      // 纯预览：不读 AI、不弹 guideSheet，恒 READY。空 blocks 时正文走 DetailPostContent 纯文本兜底
      this.emptyReason = '';
      this.phase = PHASE_READY;
      return;
    }
    if (this.zone === 'life') {
      // 随记是轻量图文，不做结构化：不发起 AI 请求，直接给骨架与「按原文发布」出口
      this.emptyReason = '';
      this.phase = PHASE_EMPTY;
      this.guideSheetShown = true;
      return;
    }
    if (this.document.blocks.length > 0) {
      // 手填块直接审稿：AI 不再插手，避免覆盖作者已确认的内容
      this.phase = PHASE_READY;
      return;
    }
    if (!this.aiAvailable || this.contentText.trim().length === 0) {
      // 未发起请求的空态没有后端原因，空态文案回到默认口径
      this.emptyReason = '';
      this.phase = PHASE_EMPTY;
      this.guideSheetShown = true;
      return;
    }
    this.phase = PHASE_LOADING;
    this.requestAiDraft();
  }

  // —— AI 拆块（进层自动一次；ready 态「重新拆块」复用） ——
  private requestAiDraft(): void {
    // 纯预览模式零 AI 请求（防御性守卫，覆盖任何可能的调用路径）
    if (this.previewOnly || this.aiBusy) {
      return;
    }
    this.aiBusy = true;
    aiStructureDraft(this.contentText, this.genre, this.zone)
      .then((result: AiDraftResult): void => {
        this.document = result.document;
        this.inferredGenre = result.genre;

        this.phase = PHASE_READY;
        this.expandedBlockId = '';
        // C-602 丢弃可见化：旧后端响应无 droppedBlocks 字段，缺省视为 0，零行为变化
        const dropped: number = result.droppedBlocks ?? 0;
        if (dropped > 0) {
          safeShowToast(this.getUIContext(), {
            message: 'AI 有 ' + String(dropped) + ' 块内容因格式不符未采用，可手动补充',
          });
        }
      })
      .catch((e: Object): void => {
        const err: Error = e as Error;
        safeShowToast(this.getUIContext(), {
          message: (err.message.length > 0 ? err.message : 'AI 拆块失败') + '，可在下方选骨架手动起步',
        });
        this.emptyReason = err.message.length > 0 ? err.message : 'AI 拆块失败';
        this.phase = PHASE_EMPTY;
        this.guideSheetShown = true;
      })
      .finally((): void => {
        this.aiBusy = false;
      });
  }

  private requestRedraft(): void {
    if (this.document.blocks.length > 0) {
      this.getUIContext().showAlertDialog({
        title: '重新拆块？',
        message: 'AI 会按正文重新整理，替换当前 ' + String(this.document.blocks.length) + ' 个信息块。',
        primaryButton: { value: '取消', action: (): void => {} },
        secondaryButton: { value: '重新拆', action: (): void => { this.requestAiDraft(); } },
      });
      return;
    }
    this.requestAiDraft();
  }

  private applyTemplate(key: string): void {
    this.skeletonShown = false;
    if (this.document.blocks.length > 0) {
      this.getUIContext().showAlertDialog({
        title: '换成「' + templateTitle(key) + '」骨架？',
        message: '当前信息块会被清空，从新骨架重新填起。',
        primaryButton: { value: '取消', action: (): void => {} },
        secondaryButton: {
          value: '换骨架',
          action: (): void => {
            this.document = structuredDocumentFromTemplate(key);
            this.appliedTemplateKey = key;
            this.expandedBlockId = '';
            this.guideSheetShown = false;
          },
        },
      });
      return;
    }
    this.document = structuredDocumentFromTemplate(key);
    this.appliedTemplateKey = key;
    this.expandedBlockId = '';
    // 选完骨架自动收起引导层：主界面立即可见骨架块并可编辑（引导层无块列表反馈，
    // 停留在弹层会让「选骨架/手动加块」看起来没生效——AI 下架期间手动起步的体感修复）
    this.guideSheetShown = false;
  }

  // —— document 回查：@Builder 参数是值快照，编辑面板一律按 blockId 从 this.document 取最新值 ——
  private blockById(blockId: string): StructuredBlock | null {
    for (const block of this.document.blocks) {
      if (block.id === blockId) {
        return block;
      }
    }
    return null;
  }

  private indexOfBlock(blockId: string): number {
    for (let i = 0; i < this.document.blocks.length; i++) {
      if (this.document.blocks[i].id === blockId) {
        return i;
      }
    }
    return -1;
  }

  // 加号 Menu：固定三项。①自定义结构化样式 → 面板；②常用样式 → 管理弹层；③使用默认结构化模版。
  private showAddBlockMenu(): void {
    const uiContext: UIContext = this.getUIContext();
    const actions: AddMenuActions = new AddMenuActions(
      (): void => { this.showAddBlockPanel(); },
      (): void => { this.retryAiOrTemplate(); },
      (): void => { this.showFormatsSheet(); },
    );
    if (this.addBlockMenuContent === null) {
      this.addBlockMenuContent = new ComponentContent<AddMenuActions>(uiContext, wrapBuilder(addMenuBuilder), actions);
    } else {
      this.addBlockMenuContent.update(actions);
    }
    uiContext.getPromptAction().openMenu(this.addBlockMenuContent, { id: REVIEW_ADD_BLOCK_BTN_ID }, { placement: Placement.BottomRight })
      .catch((): void => {});
  }

  // ③使用默认结构化模版：落体裁骨架模版选择弹层（structuredTemplatesForGenre）。
  // 「重试 AI」分支已随文案更名移除——AI 拆块重试入口在整理弹窗/卡片「重新拆块」，不在加号 Menu。
  private retryAiOrTemplate(): void {
    if (this.phase === PHASE_LOADING) {
      return;
    }
    this.skeletonShown = true;
  }

  // 加号面板主入口：AI 拆块中的块会被请求结果整体覆盖，此时不加块（AI 下架期间恒
  // EMPTY/READY，不可达）。每次打开重置表单。
  private showAddBlockPanel(): void {
    if (this.phase === PHASE_LOADING) {
      return;
    }
    this.newBlockStyle = 'insight';
    this.newBlockName = '';
    this.newBlockContent = '';
    this.newBlockLeft = '';
    this.newBlockRight = '';
    this.newBlockSaveFormat = false;
    this.customFormats = loadCustomBlockFormats();
    this.addBlockSheetShown = true;
  }

  // 加号 Menu 第三项：常用样式管理弹层（查看列表无风险，不加 LOADING 守卫；
  // 从列表点击格式加块由 appendBlock 统一守卫）
  private showFormatsSheet(): void {
    this.customFormats = loadCustomBlockFormats();
    this.formatSheetShown = true;
  }

  // 「新建常用样式」直达：打开自定义面板并预置「同时存为常用格式」勾选
  private openPanelForSave(): void {
    this.formatSheetShown = false;
    this.showAddBlockPanel();
    this.newBlockSaveFormat = true;
  }

  // EMPTY 态关掉整理弹窗 → 弹气泡指向右上角加号钮（每次都弹：未起步用户需要引导；
  // 选骨架/加块后关闭有信息块不打扰，纯预览态不打扰。原「只弹一次」标记在 openMenu
  // 之前就写入——首测未弹成功标记也已消耗，之后永不弹，2026-12-05 用户报「还是没有
  // 引导提示弹窗」根因，标记逻辑已删）
  private maybeShowAddHintBubble(): void {
    if (this.previewOnly || this.phase !== PHASE_EMPTY || this.document.blocks.length > 0) {
      return;
    }
    if (this.hintBubbleTimer >= 0) {
      clearTimeout(this.hintBubbleTimer);
    }
    // 等 bindSheet 收起动画播完再弹气泡，避免两个弹层动画相互干扰
    this.hintBubbleTimer = setTimeout((): void => {
      this.hintBubbleTimer = -1;
      if (this.phase === PHASE_EMPTY && this.document.blocks.length === 0) {
        this.showAddHintBubble();
      }
    }, 350);
  }

  private showAddHintBubble(): void {
    const uiContext: UIContext = this.getUIContext();
    const actions: AddHintBubbleActions = new AddHintBubbleActions(
      (): void => { this.showAddBlockPanel(); },
    );
    if (this.hintBubbleContent === null) {
      this.hintBubbleContent = new ComponentContent<AddHintBubbleActions>(uiContext, wrapBuilder(addHintBubbleBuilder), actions);
    } else {
      this.hintBubbleContent.update(actions);
    }
    uiContext.getPromptAction().openMenu(this.hintBubbleContent, { id: REVIEW_ADD_BLOCK_BTN_ID }, { placement: Placement.BottomRight })
      .catch((): void => {});
  }

  // 追加一个块：样式 + 标题 + 内容全部来自面板（标题可空=样式默认名，内容可空=稍后
  // 编辑卡里填）；内容按样式落位（核心→一句话 / 清单步骤→逐行 / 对比→左右两侧）。
  private appendBlock(type: StructuredBlockType, title: string, content: string,
    left: string, right: string, saveFormat: boolean): void {
    // AI 拆块中的块会被请求结果整体覆盖，此时不加块（面板/常用样式两入口统一守卫）
    if (this.phase === PHASE_LOADING) {
      return;
    }
    this.document = addStructuredBlock(this.document, type);
    const blocks: StructuredBlock[] = this.document.blocks;
    if (blocks.length === 0) {
      return;
    }
    const lastId: string = blocks[blocks.length - 1].id;
    const trimmedTitle: string = title.trim();
    if (trimmedTitle.length > 0) {
      this.document = withStructuredBlockText(this.document, lastId, 'title', trimmedTitle);
    }
    const trimmedContent: string = content.trim();
    const trimmedLeft: string = left.trim();
    const trimmedRight: string = right.trim();
    if (type === 'insight') {
      if (trimmedContent.length > 0) {
        this.document = withStructuredBlockText(this.document, lastId, 'value', trimmedContent);
      }
    } else if (type === 'list' || type === 'steps') {
      if (trimmedContent.length > 0) {
        this.document = withStructuredBlockItems(this.document, lastId, content);
      }
    } else if (type === 'compare') {
      if (trimmedLeft.length > 0) {
        this.document = withStructuredBlockText(this.document, lastId, 'leftValue', trimmedLeft);
      }
      if (trimmedRight.length > 0) {
        this.document = withStructuredBlockText(this.document, lastId, 'rightValue', trimmedRight);
      }
    }
    if (saveFormat) {
      saveCustomBlockFormat(trimmedTitle.length > 0 ? trimmedTitle : structuredBlockTypeLabel(type), type);
      this.customFormats = loadCustomBlockFormats();
    }
    this.expandedBlockId = lastId;
    this.guideSheetShown = false;
    this.addBlockSheetShown = false;
    // 常用样式弹层的「一键复用」入口同走此方法：双弹层收尾都关（来源弹层关掉后
    // 主界面才可见新块卡展开——只关新建面板会让常用样式弹层继续遮着主界面）
    this.formatSheetShown = false;
  }

  // 标题输入的占位文案按样式变化：提示「起什么名」并给贴合该样式的示例
  private panelTitlePlaceholderOf(type: StructuredBlockType): string {
    switch (type) {
      case 'insight': return '给这个结论起个名，如：总体评价';
      case 'list': return '给这组要点起个名，如：适合人群';
      case 'steps': return '给这组步骤起个名，如：设置步骤';
      case 'compare': return '给这组对比起个名，如：优缺点';
      default: return '给这块信息起个名';
    }
  }

  // 内容输入的占位文案按样式变化：提示「怎么填」并给贴合该样式的示例
  // （对比样式走左右两个独立输入，占位在面板分支里各自给出）
  private panelContentPlaceholderOf(type: StructuredBlockType): string {
    switch (type) {
      case 'insight': return '一句话写下你的判断，如：续航表现优秀';
      case 'list': return '每行一个要点，如：适合学生党';
      case 'steps': return '每行一个步骤，如：1. 先做基础设置';
      default: return '写下内容，可留空稍后补填';
    }
  }

  // 样式不再用文字标签——面板里渲染各样式的实际视觉形态（所见即所得），无名称文字。

  // 折叠行的标题与摘要：一眼看懂这块装了什么。@Builder 内不能写复杂表达式，
  // 统一回查方法里做完判空与 fallback。
  private blockTitleOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    if (block === null) {
      return '';
    }
    return block.title.length > 0 ? block.title : structuredBlockTypeLabel(block.type);
  }

  private blockSummaryOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    if (block === null) {
      return '';
    }
    return this.blockSummary(block);
  }

  private blockSummary(block: StructuredBlock): string {
    if (block.type === 'insight') {
      return block.value;
    }
    if (block.type === 'compare') {
      return block.leftLabel + '：' + block.leftValue + '　' + block.rightLabel + '：' + block.rightValue;
    }
    if (block.type === 'metric') {
      return block.value + (block.unit.length > 0 ? ' ' + block.unit : '');
    }
    return structuredItemsText(block);
  }

  private updateText(blockId: string, field: 'title' | 'value' | 'unit'
    | 'leftLabel' | 'leftValue' | 'rightLabel' | 'rightValue', value: string): void {
    this.document = withStructuredBlockText(this.document, blockId, field, value);
  }

  private updateItems(blockId: string, text: string): void {
    this.document = withStructuredBlockItems(this.document, blockId, text);
  }

  private moveBlock(blockId: string, offset: number): void {
    const from: number = this.indexOfBlock(blockId);
    const to: number = from + offset;
    if (from < 0 || to < 0 || to >= this.document.blocks.length) {
      return;
    }
    this.document = moveStructuredBlock(this.document, blockId, offset);
  }


  @Builder
  private loadingBody(): void {
    Column({ space: SpaceTokens.md }) {
      LoadingProgress()
        .width(36)
        .height(36)
        .color(ColorTokens.brand)
      Text('AI 正在把正文拆成信息块')
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
      Text('通常需要几秒钟，期间可以随时返回')
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.tertiary)
    }
    .width('100%')
    .padding({ top: 96 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private blockTypeBadge(type: string): void {
    Text(structuredBlockTypeLabel(type as StructuredBlockType))
      .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
      .fontWeight(600)
      .fontColor(ColorTokens.primary)
      .backgroundColor(ColorTokens.brandTint)
      .borderRadius(RadiusTokens.pill)
      .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm, top: 5, bottom: 5 })
  }

  // 折叠单行卡：类型徽标 + 标题/摘要 + 「微调」。点卡片展开编辑。
  @Builder
  private blockCard(blockId: string): void {
    Column({ space: SpaceTokens.sm }) {
      Pressable({
        fillWidth: true,
        visualHeight: LayoutTokens.minTouchTarget,
        action: (): void => {
          this.expandedBlockId = this.expandedBlockId === blockId ? '' : blockId;
        },
      }) {
        Row({ space: SpaceTokens.sm }) {
          this.blockTypeBadge(this.blockTypeOf(blockId))
          Column({ space: 2 }) {
            Text(this.blockTitleOf(blockId))
              .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(600)
              .fontColor(ColorTokens.primary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.blockSummaryOf(blockId))
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.secondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text(this.expandedBlockId === blockId ? '收起' : '微调')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.brand)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      if (this.expandedBlockId === blockId) {
        this.blockEditor(blockId)
      }
    }
    .width('100%')
    .padding(SpaceTokens.md)
    .backgroundColor(ColorTokens.elevated)
    .borderRadius(RadiusTokens.md)
    .border({ width: LayoutTokens.hairlineWidth, color: ColorTokens.separator, style: BorderStyle.Solid })
    .alignItems(HorizontalAlign.Start)
  }

  private blockTypeOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    return block === null ? 'insight' : block.type;
  }

  // 展开编辑区：标题 + 按类型的核心字段 + 排序/删除。证据仍回编辑页挂（审稿层保持轻）。
  @Builder
  private blockEditor(blockId: string): void {
    Column({ space: SpaceTokens.sm }) {
      TextInput({ text: this.blockById(blockId)?.title ?? '', placeholder: '这块信息叫什么' })
        .width('100%')
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontWeight(600)
        .fontColor(ColorTokens.primary)
        .placeholderColor(ColorTokens.tertiary)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.sm)
        .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
        .maxLength(30)
        .onChange((value: string): void => { this.updateText(blockId, 'title', value); })
      Text(this.blockTypeHintOf(blockId))
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.tertiary)
        .width('100%')
      this.blockFields(blockId)
      Row({ space: SpaceTokens.sm }) {
        Blank().layoutWeight(1)
        if (this.indexOfBlock(blockId) > 0) {
          SoftChip({ label: '上移', tone: 'neutral', action: (): void => { this.moveBlock(blockId, -1); } })
        }
        if (this.indexOfBlock(blockId) < this.document.blocks.length - 1) {
          SoftChip({ label: '下移', tone: 'neutral', action: (): void => { this.moveBlock(blockId, 1); } })
        }
        SoftChip({
          label: '存为常用格式',
          tone: 'neutral',
          action: (): void => {
            const block: StructuredBlock | null = this.blockById(blockId);
            if (block === null) {
              return;
            }
            const name: string = block.title.trim().length > 0
              ? block.title.trim() : structuredBlockTypeLabel(block.type);
            saveCustomBlockFormat(name, block.type);
            this.customFormats = loadCustomBlockFormats();
            safeShowToast(this.getUIContext(), { message: '已存为常用格式，新建信息块时可一键复用' });
          },
        })
        SoftChip({
          label: '删除',
          tone: 'danger',
          action: (): void => {
            this.document = removeStructuredBlock(this.document, blockId);
            if (this.expandedBlockId === blockId) {
              this.expandedBlockId = '';
            }
          },
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private blockTypeHintOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    return block === null ? '' : structuredBlockTypeHint(block.type);
  }

  @Builder
  private blockFields(blockId: string): void {
    if (this.blockById(blockId)?.type === 'insight') {
      TextArea({ text: this.blockById(blockId)?.value ?? '', placeholder: '一句话写清你的判断' })
        .width('100%')
        .height(82)
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.primary)
        .placeholderColor(ColorTokens.tertiary)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.sm)
        .padding(SpaceTokens.md)
        .maxLength(300)
        .onChange((value: string): void => { this.updateText(blockId, 'value', value); })
    } else if (this.blockById(blockId)?.type === 'compare') {
      Row({ space: SpaceTokens.sm }) {
        this.compareSide(blockId, true)
        this.compareSide(blockId, false)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    } else if (this.blockById(blockId)?.type === 'metric') {
      // metric 已退役不再新增；存量块给最小编辑保住内容
      Row({ space: SpaceTokens.sm }) {
        TextInput({ text: this.blockById(blockId)?.value ?? '', placeholder: '数值' })
          .layoutWeight(1)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.primary)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.sm)
          .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
          .maxLength(30)
          .onChange((value: string): void => { this.updateText(blockId, 'value', value); })
        TextInput({ text: this.blockById(blockId)?.unit ?? '', placeholder: '单位' })
          .width(88)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.secondary)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.sm)
          .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm })
          .maxLength(16)
          .onChange((value: string): void => { this.updateText(blockId, 'unit', value); })
      }
      .width('100%')
    } else {
      TextArea({
        text: this.itemsTextOf(blockId),
        placeholder: this.itemsPlaceholderOf(blockId),
      })
        .width('100%')
        .height(104)
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.primary)
        .placeholderColor(ColorTokens.tertiary)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.sm)
        .padding(SpaceTokens.md)
        .maxLength(800)
        .onChange((value: string): void => { this.updateItems(blockId, value); })
    }
  }

  @Builder
  private compareSide(blockId: string, left: boolean): void {
    Column({ space: SpaceTokens.sm }) {
      TextInput({
        text: left ? this.blockById(blockId)?.leftLabel ?? '' : this.blockById(blockId)?.rightLabel ?? '',
        placeholder: left ? 'A 标签' : 'B 标签',
      })
        .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.brand)
        .backgroundColor(Color.Transparent)
        .maxLength(12)
        .onChange((value: string): void => { this.updateText(blockId, left ? 'leftLabel' : 'rightLabel', value); })
      TextArea({
        text: left ? this.blockById(blockId)?.leftValue ?? '' : this.blockById(blockId)?.rightValue ?? '',
        placeholder: left ? '第一种选择' : '第二种选择',
      })
        .width('100%')
        .height(72)
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.primary)
        .placeholderColor(ColorTokens.tertiary)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.sm)
        .padding(SpaceTokens.sm)
        .maxLength(180)
        .onChange((value: string): void => { this.updateText(blockId, left ? 'leftValue' : 'rightValue', value); })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }


  // ready 态顶部动作行：体裁徽标 + 重新拆块（AI 可用）+ 换骨架
  @Builder
  private readyToolbar(): void {
    Row({ space: SpaceTokens.sm }) {
      Text(genreDisplayName(this.currentGenre()))
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontWeight(600)
        .fontColor(ColorTokens.brandPress)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.pill)
        .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm, top: 6, bottom: 6 })
      Blank().layoutWeight(1)
      if (this.aiAvailable && this.contentText.trim().length > 0) {
        SoftChip({
          label: this.aiBusy ? '拆块中…' : '重新拆块',
          tone: 'neutral',
          disabled: this.aiBusy,
          action: (): void => { this.requestRedraft(); },
        })
      }
      SoftChip({ label: '换骨架', tone: 'neutral', action: (): void => { this.skeletonShown = true; } })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  // empty 态（AI 失败/不可用）：骨架选择是主要起步路径
  @Builder
  private skeletonList(): void {
    Column({ space: SpaceTokens.sm }) {
      ForEach(structuredTemplatesForGenre(this.currentGenre()), (template: StructuredTemplateMeta) => {
        Pressable({
          fillWidth: true,
          fullResponseRegion: true,
          action: (): void => { this.applyTemplate(template.key); },
        }) {
          Row({ space: SpaceTokens.md }) {
            Column({ space: SpaceTokens.inlineTight }) {
              Text(template.title)
                .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamilySerif)
                .fontWeight(600)
                .fontColor(ColorTokens.primary)
              Text(template.description)
                .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
                .fontColor(ColorTokens.secondary)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text('选用')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.brandPress)
          }
          .width('100%')
          .padding(SpaceTokens.md)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.md)
          .alignItems(VerticalAlign.Center)
        }
      }, (template: StructuredTemplateMeta) => template.key)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 体裁三级回退：AI 推断 → 作者倾向 → 内容区兜底（干货=测评 / 随记=分享）
  private currentGenre(): Genre {
    const inferred: Genre | undefined = toGenre(this.inferredGenre);
    if (inferred !== undefined) {
      return inferred;
    }
    const preferred: Genre | undefined = toGenre(this.genre);
    if (preferred !== undefined) {
      return preferred;
    }
    return this.zone === 'insight' ? 'review' : 'share';
  }

  // list/steps 编辑区取值与占位：@Builder 内不允许局部变量声明，抽成方法
  private itemsTextOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    return block !== null ? structuredItemsText(block) : '';
  }

  private itemsPlaceholderOf(blockId: string): string {
    const block: StructuredBlock | null = this.blockById(blockId);
    return block !== null && block.type === 'steps' ? '每行一个条目，按执行顺序填写' : '每行一个要点';
  }

  // 预览作者 = 当前用户；预览时间 = 当前时刻（@Builder 内不写表达式，抽方法）
  private currentUserName(): string {
    return getCurrentUser()?.nickname ?? '';
  }

  private currentUserAvatar(): string {
    return getCurrentUser()?.avatar ?? '';
  }

  private previewCreatedAt(): string {
    return new Date().toISOString();
  }

  // V2 结构化帖走 structuredDocument，pairs 传空数组（与详情页同口径）
  private previewPairs(): StructuredFieldPair[] {
    return [];
  }

  // C-303 海报渲染：进入条件与 mediaPreview 海报分支严格同口径（无视频、无图、样式 key 非空），
  // 其余情况零渲染零内存。setTimeout 让弹层先出首帧（底色占位），渲染完成后再赋值刷新。
  private requestPosterRender(): void {
    if (this.draftVideoUrl.length > 0 || this.draftMediaUrl.length > 0
      || this.draftPosterStyle.length === 0) {
      return;
    }
    setTimeout((): void => {
      if (this.posterDisposed) {
        return;
      }
      try {
        const map: image.PixelMap = renderPosterPixelMap(this.draftTitle, this.contentText, this.draftPosterStyle);
        const old: image.PixelMap | null = this.posterMap;
        this.posterMap = map;
        if (old !== null) {
          old.release().catch((): void => {});
        }
      } catch (e) {
        // 渲染失败保持底色占位，不阻断审稿（先例：TextPosterCover / PublishPreviewPage 同口径）
      }
    }, 0) as number;
  }

  // 海报未就绪/渲染失败时的占位底色 = 所选样式的海报 background（契约 C-303）
  private posterPlaceholderColor(): string {
    return resolveTextPosterStyle(this.draftPosterStyle).background;
  }

  // 媒体预览：draft 单图/单视频，圆角/宽度/观感对齐详情页 mediaSlot（不复刻多图轮播/封帧细节）
  // C-303 海报分支：无视频无图且样式非空时渲染 3:4 海报卡；占位与成品共用同一容器，
  // 未就绪只见底色不发生尺寸跳变。（海报容器内联于本 @Builder——@Builder 方法根级 if
  // 包裹单组件真机不产出节点，故不抽独立海报 @Builder，只在容器内部条件渲染 Image。）
  @Builder
  private mediaPreview(): void {
    if (this.draftVideoUrl.length > 0) {
      VideoPlayer({ src: this.draftVideoUrl })
        .width('100%')
        .aspectRatio(FALLBACK_VIDEO_ASPECT_RATIO)
        .backgroundColor(Color.Black)
        .borderRadius(12)
        .clip(true)
    } else if (this.draftMediaUrl.length > 0) {
      Image(resolveDisplayImageUrl(this.draftMediaUrl))
        .width('100%')
        .aspectRatio(LayoutTokens.cardMediaAspectRatio)
        .objectFit(ImageFit.Cover)
        .backgroundColor(ColorTokens.sunken)
        .borderRadius(12)
        .clip(true)
        .draggable(false)
    } else if (this.draftPosterStyle.length > 0) {
      Column() {
        if (this.posterMap !== null) {
          Image(this.posterMap)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .draggable(false)
        }
      }
      .width('100%')
      .aspectRatio(1080 / 1440)
      .backgroundColor(this.posterPlaceholderColor())
      .borderRadius(12)
      .clip(true)
    }
  }

  @Builder
  private readyBody(): void {
    Column({ space: SpaceTokens.base }) {
      // 体裁徽标 + 重新拆块（AI 可用）+ 换骨架：曾经脱挂成死代码——「重新拆块」在 AI
      // 恢复后的唯一入口，挂回；纯预览态零审稿交互不挂
      if (!this.previewOnly) {
        this.readyToolbar()
      }
      DetailPostHeader({
        title: this.draftTitle,
        genreLabel: publishGenreMeta(this.currentGenre()).label,
        genreIcon: publishGenreMeta(this.currentGenre()).iconRes,
        tags: this.draftTags,
        authorName: this.currentUserName(),
        authorAvatar: this.currentUserAvatar(),
        createdAt: this.previewCreatedAt(),
        postId: 0,
        ratingAvg: null, ratingCount: 0, myRating: 0,
        onRatingUpdated: (): void => {},
        onExpandRequest: (): boolean => true,
        onOpenAuthor: (): void => {},
      })
      // 媒体与正文编为一组（组内间距 8）：图/视频紧贴正文，对齐 detailBodyScroll
      Column({ space: SpaceTokens.sm }) {
        this.mediaPreview()
        DetailPostContent({
          navMode: false,
          pairs: this.previewPairs(),
          structuredDocument: collectStructuredDocument(this.document),
          genre: this.currentGenre(),
          // 所见即所得：块上下移动（编辑卡排序）实时反映到预览顺序（详情页仍固定版式）
          followBlockOrder: true,
          content: this.contentText,
          coverOnlyTextPoster: false,
          // 预览场景豁免：随记预览无信息块也支持正文收起展开（与干货审稿页一致）
          previewCollapse: true,
          planA: '', planB: '',
          votePostId: 0,
          mentions: this.draftMentions,
          onVote: (_choice: string): void => {},
          onLongPressContent: (_event: GestureEvent): void => {},
          onBodyCollapsed: (): void => {},
        })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ForEach 数据源：块 id 列表。document 变化（增删/排序）时重新求值驱动卡片刷新。
  private blockIdList(): string[] {
    const ids: string[] = [];
    for (const block of this.document.blocks) {
      ids.push(block.id);
    }
    return ids;
  }

  // 块编辑卡列表：折叠单行卡 + 点开微调（编辑/排序/删块）。key 携带块序号与展开态，
  // document 变化或展开切换时重建卡片（a501712f 旧版同款 key 公式）。
  @Builder
  private blockCardList(): void {
    Column({ space: SpaceTokens.sm }) {
      ForEach(this.blockIdList(), (blockId: string) => {
        this.blockCard(blockId)
      }, (blockId: string) => blockId + '_' + String(this.indexOfBlock(blockId))
        + '_x' + String(this.expandedBlockId === blockId ? 1 : 0))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 回传体裁：AI 推断优先，否则回作者倾向（可能为空串，由发布页按内容区兜底）
  private confirmGenre(): string {
    return this.inferredGenre.length > 0 ? this.inferredGenre : this.genre;
  }

  // 空态标题优先用后端给出的具体原因（@Builder 内不写表达式，抽成方法）；
  // AI 下架期间无后端原因，兜底口径「敬请期待」——AI 不可用是服务状态不是故障
  private emptyTitle(): string {
    if (this.emptyReason.length > 0) {
      return this.emptyReason;
    }
    return 'AI 整理服务敬请期待';
  }

  // 空态说明按场景区分：AI 真失败（后端给了原因）不再说「服务上线前」——失败提示要告诉
  // 作者还能怎么办；未发起请求（服务下架/随记空态）才用敬请期待口径
  private emptyBodyHint(): string {
    if (this.emptyReason.length > 0) {
      return '可以先选一副骨架手动起步，或按原文直接发布。';
    }
    return 'AI 服务上线前，可以先选一副骨架手动起步，或按原文直接发布。';
  }


  // 「按原文发布」文案按内容区区分口径：干货区直称目标（屏4 主按钮文案），随记区不是干货回退通用文案
  private rawPublishLabel(): string {
    return this.zone === 'life' ? '按原文发布' : '按原文发布到干货';
  }

  // empty 态（屏4 视觉重排）：17/700 标题直陈原因 → 13 说明 → 骨架 wrap chips → 虚线框加块入口。
  // 骨架 chips 专供空态（panel 底一行 wrap），ready 态「换骨架」弹层仍用 skeletonList 卡片列表。
  @Builder
  private emptyBody(): void {
    Column({ space: SpaceTokens.md }) {
      Text(this.emptyTitle())
        .fontSize(17).fontFamily(TypeTokens.fontFamily)
        .fontWeight(700)
        .fontColor(ColorTokens.primary)
      Text(this.emptyBodyHint())
        .fontSize(13).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
      this.skeletonChipRow()

    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // 空态骨架选择：一行 wrap chips（panel 底 + glassBorder 描边 + 圆角 16），最近应用的骨架选中面走 brandTint
  @Builder
  private skeletonChipRow(): void {
    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
      ForEach(structuredTemplatesForGenre(this.currentGenre()), (template: StructuredTemplateMeta) => {
        Pressable({
          fullResponseRegion: true,
          action: (): void => { this.applyTemplate(template.key); },
        }) {
          Text(template.title)
            .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(this.appliedTemplateKey === template.key ? ColorTokens.primary : ColorTokens.secondary)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .backgroundColor(this.appliedTemplateKey === template.key ? ColorTokens.brandTint : ColorTokens.panel)
            .borderRadius(16)
            .border({
              width: LayoutTokens.glassBorderWidth,
              color: ColorTokens.barBorder,
              style: BorderStyle.Solid,
            })
            .margin({ right: SpaceTokens.sm, bottom: SpaceTokens.sm })
        }
      }, (template: StructuredTemplateMeta) => template.key)
    }
    .width('100%')
  }


  // 纯内容组件（2026-11-25 回退）：顶栏与 MINI 栏体让位由宿主页面（PublishReviewPage）的
  // HdsNavigation 负责，这里只保留内容与两个半模态；状态栏让位保留在本组件（padding top）。
  // 双 bindSheet 仍分节点挂载（同组件双 bindSheet 互斥）：整理弹窗挂内容节点、换骨架挂最外层。
  build() {
    Column() {
      // 内容与底部操作栏叠层：Scroll 全高（内容可穿到底部玻璃栏后方），底栏叠在 Bottom
        Stack({ alignContent: Alignment.Bottom }) {
        // 加号钮=官方 content.menu 圆钮（宿主页 titleBar，与返回键同源玻璃珠），点击经
        // addBlockSignal 信号桥接弹加号 Menu；本透明节点不响应事件，作 openMenu 同位定位
        // 锚点（圆钮 HDS 内部渲染无 id）+ 第三个 bindSheet 宿主（前两个=整理弹窗/换骨架）。
        Row()
          .id(REVIEW_ADD_BLOCK_BTN_ID)
          .width(40)
          .height(40)
          .hitTestBehavior(HitTestMode.None)
          .position({ x: '100%', y: this.statusBarHeight + 8 })
          .markAnchor({ x: 52, y: 0 })
          .bindSheet(this.addBlockSheetShown, this.addBlockPanel(), {
            height: '70%',
            dragBar: true,
            showClose: true,
            maskColor: '#33000000',
            onDisappear: (): void => { this.addBlockSheetShown = false; },
          })
        // 第四个 bindSheet 宿主（常用样式管理弹层）：1×1 透明节点，不参与视觉与触摸
        Row()
          .width(1)
          .height(1)
          .hitTestBehavior(HitTestMode.None)
          .bindSheet(this.formatSheetShown, this.formatsSheet(), {
            height: '48%',
            dragBar: true,
            showClose: true,
            maskColor: '#33000000',
            onDisappear: (): void => { this.formatSheetShown = false; },
          })
        Scroll(this.scroller) {
          Column({ space: SpaceTokens.md }) {
            // 顶栏让位条必须在滚动内容内：初始内容自栏下起始，滚动时从栏体后方穿过（穿底+渐变模糊）。
            GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
            // AI 生成内容显式标识（合规）：仅 AI 拆块态挂（previewOnly 纯预览零 AI 不标识；
            // AI 功能合规下架期间发布走手动起步，无 AI 参与同样不标识）
            if (!this.previewOnly && !AI_FEATURE_HIDDEN) {
              AiContentBadge()
            }
            // C-401 预览常驻：READY 与 EMPTY 同走 readyBody——EMPTY 无块时正文走 DetailPostContent
            // 的纯文本兜底（hasStructuredFlow 对空 blocks 返回 false，已验证），海报卡经
            // mediaPreview 的 draftPosterStyle 分支自动生效；仅 LOADING 保持 loadingBody
            if (this.phase === PHASE_LOADING) {
              this.loadingBody()
            } else {
              this.readyBody()
            }
            // 块编辑卡列表：旧版块卡在详情化预览改造中脱挂，手动加块后无处可见/填写——
            // 挂回预览下方（previewOnly 纯预览零编辑不挂；块卡点开即微调编辑面板）
            if (!this.previewOnly && this.blockIdList().length > 0) {
              this.blockCardList()
            }

            // 底部栏让位：内容滚到玻璃底栏后方（穿底不截断），末尾留出栏高（双按钮上限 + 底部安全区）
            Row().height(160 + computeBottomBarInset()).width('100%')
          }
          .width('100%')
          .padding({ left: SpaceTokens.lg, right: SpaceTokens.lg, top: SpaceTokens.md })
          .alignItems(HorizontalAlign.Start)
        }
        // 全高叠层：内容可滚到底部玻璃栏后方（穿底）；底部栏高让位由内容尾部 Row 承担
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

        // 组件底部审稿按钮区：纯预览模式下不渲染（随记预览页自己的透明叠层底栏承接存草稿/确认发布）。
        // 布局恒定（2026-12-05 用户口径：确认发布恒在最底部整宽，只随块数解禁/禁用与文案切换，
        // 不做布局重组；EMPTY 态按原文发布与存草稿在 Row 内并排）——上轮曾统一成「确认发布进
        // Row」方向反了，已纠正回原空态形态。
        if (!this.previewOnly) {
          Column({ space: SpaceTokens.sm }) {
            Row({ space: SpaceTokens.sm }) {
              if (this.onSaveDraft !== undefined) {
                DesignButton({
                  label: '存草稿',
                  variant: 'outlined',
                  fillWidth: true,
                  action: (): void => { this.onSaveDraft?.(this.document, this.confirmGenre()); },
                })
                .layoutWeight(1)
              }
              // 按原文发布出口：EMPTY 态或任何态下删光信息块（blocks=0）都保留——
              // 否则 READY 态删光块后确认发布禁用+原文出口消失，陷入双死锁（审查发现）
              if (this.phase === PHASE_EMPTY || this.document.blocks.length === 0) {
                DesignButton({
                  label: this.rawPublishLabel(),
                  fillWidth: true,
                  action: (): void => { this.onPublishRaw(); },
                })
                .layoutWeight(1)
              }
            }
            .width('100%')
            DesignButton({
              label: this.document.blocks.length === 0 ? '确认发布（先加一个信息块）' : '确认发布',
              fillWidth: true,
              disabled: this.document.blocks.length === 0,
              action: (): void => { this.onConfirm(this.document, this.confirmGenre()); },
            })
          }
          .width('100%')
          .padding({ left: SpaceTokens.lg, right: SpaceTokens.lg, top: SpaceTokens.sm, bottom: SpaceTokens.md + computeBottomBarInset() })
        }

      }
      .width('100%')
      .height('100%')
      .backgroundColor(ColorTokens.canvas)
      // 整理弹窗（C-402）：分节点挂载——最外层节点已占换骨架 bindSheet，
      // 「同组件双 bindSheet」互斥（两页并行实证过），故挂内容节点。
      .bindSheet(this.guideSheetShown, this.guideSheet(), {
        height: '48%',
        dragBar: true,
        showClose: true,
        maskColor: '#33000000',
        onDisappear: (): void => {
          this.guideSheetShown = false;
          this.maybeShowAddHintBubble();
        },
      })
    }
    .width('100%')
    .height('100%')

    .backgroundColor(ColorTokens.canvas)
    // 换骨架：半模态底部弹层（另一宿主节点，与整理弹窗分挂）
    .bindSheet(this.skeletonShown, this.skeletonSheet(), {
      height: '48%',
      dragBar: true,
      showClose: false,
      maskColor: '#33000000',
      onDisappear: (): void => { this.skeletonShown = false; },
    })
  }

  // 「新建信息块」面板：样式四选一 + 块名自定（可空=样式默认名）+ 可勾选同时存为常用格式；
  // 已存常用格式区一键复用。样式只是形态，块名与内容完全由作者自定义。
  @Builder
  private addBlockPanel(): void {
    // 内容（样式卡+标题+内容输入+格式区+按钮）可能超面板高：包 Scroll 保证底部按钮可达
    Scroll() {
      Column({ space: SpaceTokens.md }) {
      Text('新建信息块')
        .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
        .fontWeight(TypeTokens.headline.weight)
        .fontColor(ColorTokens.primary)
      Text('样式与结构由应用提供，标题和内容都由你填写')
        .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
      this.styleCardRow()
      TextInput({ text: this.newBlockName, placeholder: this.panelTitlePlaceholderOf(this.newBlockStyle) })
        .width('100%')
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.primary)
        .placeholderColor(ColorTokens.tertiary)
        .backgroundColor(ColorTokens.subtle)
        .borderRadius(RadiusTokens.sm)
        .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
        .maxLength(30)
        .onChange((value: string): void => { this.newBlockName = value; })
      if (this.newBlockStyle === 'compare') {
        TextArea({ text: this.newBlockLeft, placeholder: '写下优点，如：上手快、做工扎实' })
          .width('100%')
          .height(64)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.primary)
          .placeholderColor(ColorTokens.tertiary)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.sm)
          .padding(SpaceTokens.md)
          .maxLength(120)
          .onChange((value: string): void => { this.newBlockLeft = value; })
        TextArea({ text: this.newBlockRight, placeholder: '写下缺点，如：发热明显、续航一般' })
          .width('100%')
          .height(64)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.primary)
          .placeholderColor(ColorTokens.tertiary)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.sm)
          .padding(SpaceTokens.md)
          .maxLength(120)
          .onChange((value: string): void => { this.newBlockRight = value; })
      } else {
        TextArea({
          text: this.newBlockContent,
          placeholder: this.panelContentPlaceholderOf(this.newBlockStyle),
        })
          .width('100%')
          .height(72)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.primary)
          .placeholderColor(ColorTokens.tertiary)
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.sm)
          .padding(SpaceTokens.md)
          .maxLength(this.newBlockStyle === 'insight' ? 300 : 800)
          .onChange((value: string): void => { this.newBlockContent = value; })
      }
      if (this.customFormats.length > 0) {
        Text('常用格式（点击直接添加）')
          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.tertiary)
        this.formatChipRow()
      }
      Row({ space: SpaceTokens.sm }) {
        Toggle({ type: ToggleType.Checkbox, isOn: this.newBlockSaveFormat })
          .selectedColor(ColorTokens.brand)
          .onChange((isOn: boolean): void => { this.newBlockSaveFormat = isOn; })
        Text('同时存为常用格式')
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.secondary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      DesignButton({
        label: '添加信息块',
        fillWidth: true,
        action: (): void => {
          this.appendBlock(this.newBlockStyle, this.newBlockName, this.newBlockContent,
            this.newBlockLeft, this.newBlockRight, this.newBlockSaveFormat);
        },
      })
      }
      .width('100%')
      .padding(SpaceTokens.lg)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  // 样式选择卡网格（两列）：每张卡渲染该样式的实际视觉形态，选中面 brandTint + brand 描边。
  @Builder
  private styleCardRow(): void {
    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
      ForEach(['insight', 'list', 'steps', 'compare'], (type: string): void => {
        this.styleCard(type as StructuredBlockType)
      }, (type: string): string => type)
    }
    .width('100%')
  }

  @Builder
  private styleCard(type: StructuredBlockType): void {
    Column() {
      this.styleMiniPreview(type)
    }
    .width('48%')
    .height(84)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.newBlockStyle === type ? ColorTokens.brandTint : ColorTokens.panel)
    .borderRadius(RadiusTokens.md)
    .border({
      width: this.newBlockStyle === type ? 1.5 : LayoutTokens.hairlineWidth,
      color: this.newBlockStyle === type ? ColorTokens.brand : ColorTokens.separator,
      style: BorderStyle.Solid,
    })
    .margin({ bottom: SpaceTokens.sm })
    .onClick((): void => { this.newBlockStyle = type; })
  }

  // mini 样式预览：渲染真实示例内容，视觉与详情流对应槽位同款（所见即所得，非样式名标签）。
  @Builder
  private styleMiniPreview(type: StructuredBlockType): void {
    if (type === 'insight') {
      // 论点行：色点 + 粗体总结判断 + 结论小字（贴合「核心结论」的语义）
      Column({ space: 4 }) {
        Row({ space: 5 }) {
          Text().width(6).height(6).borderRadius(3).backgroundColor(ColorTokens.brand)
          Text('整体值得入手')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(600).fontColor(ColorTokens.primary)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        Text('真实使用后的结论')
          .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.tertiary)
          .maxLines(1)
      }
    } else if (type === 'list') {
      // 要点 chips：真实示例词，chip 视觉与详情流同款（brand 字 + subtle 底）
      Row({ space: 4 }) {
        Text('学生党')
          .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.brand)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.pill)
        Text('重度使用')
          .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.brand)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(ColorTokens.subtle)
          .borderRadius(RadiusTokens.pill)
      }
      .alignItems(VerticalAlign.Center)
    } else if (type === 'steps') {
      // 步骤路径：序号 + 真实示例步骤，两步示意
      Column({ space: 4 }) {
        Row({ space: 4 }) {
          Text('1.').fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(700).fontColor(ColorTokens.brand)
          Text('先做基础设置')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.primary)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        Row({ space: 4 }) {
          Text('2.').fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(700).fontColor(ColorTokens.brand)
          Text('再调高级参数')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.primary)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
      }
    } else {
      // 优劣对照：左右两块各含「标签 + 示例内容」，语义色与详情流 success/danger 同源
      Row({ space: 5 }) {
        Column({ space: 2 }) {
          Text('优点')
            .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.success)
          Text('上手快')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(600).fontColor(ColorTokens.success)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .borderRadius(6)
        .border({ width: LayoutTokens.hairlineWidth, color: ColorTokens.success, style: BorderStyle.Solid })
        Column({ space: 2 }) {
          Text('缺点')
            .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.danger)
          Text('发热明显')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(600).fontColor(ColorTokens.danger)
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 8, right: 8, top: 5, bottom: 5 })
        .borderRadius(6)
        .border({ width: LayoutTokens.hairlineWidth, color: ColorTokens.danger, style: BorderStyle.Solid })
      }
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private formatChipRow(): void {
    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap }) {
      ForEach(this.customFormats, (fmt: CustomBlockFormat): void => {
        Text(fmt.name)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.brandPress)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .backgroundColor(ColorTokens.brandTint)
          .borderRadius(16)
          .border({
            width: LayoutTokens.glassBorderWidth,
            color: ColorTokens.barBorder,
            style: BorderStyle.Solid,
          })
          .margin({ right: SpaceTokens.sm, bottom: SpaceTokens.sm })
          .onClick((): void => { this.appendBlock(fmt.type, fmt.name, '', '', '', false); })
      }, (fmt: CustomBlockFormat): string => fmt.name + ':' + fmt.type)
    }
    .width('100%')
  }

  // 单条常用格式行：名称 + 形态标签（点击整行=按该格式加块），右侧删除。
  @Builder
  private formatRow(fmt: CustomBlockFormat, index: number): void {
    Row({ space: SpaceTokens.sm }) {
      Column({ space: 2 }) {
        Text(fmt.name)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(600).fontColor(ColorTokens.primary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(structuredBlockTypeLabel(fmt.type))
          .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.tertiary)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick((): void => { this.appendBlock(fmt.type, fmt.name, '', '', '', false); })
      SymbolGlyph($r('sys.symbol.trash'))
        .fontSize(18)
        .fontColor([ColorTokens.danger])
        .onClick((): void => {
          removeCustomBlockFormat(index);
          this.customFormats = loadCustomBlockFormats();
          safeShowToast(this.getUIContext(), { message: '已删除常用样式' });
        })
    }
    .width('100%')
    .padding(SpaceTokens.md)
    .backgroundColor(ColorTokens.elevated)
    .borderRadius(RadiusTokens.md)
    .border({ width: LayoutTokens.hairlineWidth, color: ColorTokens.separator, style: BorderStyle.Solid })
    .alignItems(VerticalAlign.Center)
  }

  // 「常用样式」管理弹层：已存格式列表（点击一键复用 / 右侧删除）+ 空态引导
  // + 「新建常用样式」直达（预置保存勾选）。上限 12 条（saveCustomBlockFormat 内挤出最旧）。
  @Builder
  private formatsSheet(): void {
    Scroll() {
      Column({ space: SpaceTokens.md }) {
        Text('常用样式')
          .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
          .fontWeight(TypeTokens.headline.weight)
          .fontColor(ColorTokens.primary)
        Text('记录常用的样式组合，添加信息块时一键复用')
          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.secondary)
        if (this.customFormats.length === 0) {
          Text('还没有常用样式。自定义信息块时勾选「同时存为常用格式」，或在卡片编辑里点「存为常用格式」。')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.tertiary)
        } else {
          ForEach(this.customFormats, (fmt: CustomBlockFormat, index: number): void => {
            this.formatRow(fmt, index)
          }, (fmt: CustomBlockFormat): string => fmt.name + ':' + fmt.type)
        }
        DesignButton({
          label: '新建常用样式',
          fillWidth: true,
          action: (): void => { this.openPanelForSave(); },
        })
      }
      .width('100%')
      .padding(SpaceTokens.lg)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  private skeletonSheet(): void {
    Column({ space: SpaceTokens.md }) {
      Text('选一副骨架')
        .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
        .fontWeight(TypeTokens.headline.weight)
        .fontColor(ColorTokens.primary)
      Scroll() {
        this.skeletonList()
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .padding(SpaceTokens.lg)
    .alignItems(HorizontalAlign.Start)
  }

  // 整理弹窗（C-402）：标题 + 原 emptyBody 全量（emptyTitle/说明/骨架 chips/手动加块/类型行）
  // 原样搬入、行为不变；emptyBody 定义保留，仅不再被 build 直接调用（C-404 防引用断裂）。
  // 形态与换骨架弹窗同构（标题 + Scroll 内容 + lg padding）。
  @Builder
  private guideSheet(): void {
    Column({ space: SpaceTokens.md }) {
      Text('整理内容')
        .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
        .fontWeight(TypeTokens.headline.weight)
        .fontColor(ColorTokens.primary)
      Scroll() {
        this.emptyBody()
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .padding(SpaceTokens.lg)
    .alignItems(HorizontalAlign.Start)
  }

}
