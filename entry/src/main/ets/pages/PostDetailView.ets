// 帖子详情页（真实内容）：标签 → 体裁 → 标题 → 九宫格图 → 结构化字段 → 正文 → 评论区 → 底部操作栏
import { buildPageTransition, buildFadePageTransition } from '../utils/styles';
import { TypeTokens } from '../design/tokens/type';
import { ColorTokens } from '../design/tokens/color';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type {
  HdsNavigationTitleBarOptions,
  TitleBarContentOptions,
  TitleBarStyleOptions,



  HdsNavigationIconOptions,
  HdsNavigationBackButtonItemOptions,
  HdsNavigationMenuContentOptions,
  HdsNavigationMenuItemOptions,

} from '@kit.UIDesignKit';
import { ComponentContent, SymbolGlyphModifier } from '@kit.ArkUI';
import { isSystemMaterialActive, getMenuImmersiveMaterial, getSheetImmersiveMaterial } from '../utils/immersiveMaterial';
import { requestSystemBarRefresh } from '../utils/systemBar';
import {
  getPost,
  createComment,
  upPost,
  cancelUpPost,
  bookmarkPost,
  cancelBookmarkPost,
  moveBookmarkFolder,
  listBookmarkFolders,
  createBookmarkFolder,
  deletePost,
  restorePost,
  permanentlyDeletePost,
  voteDebate,
  reportPost,
  reportComment,
  createAppeal,
  resolveDisplayImageUrl,
  PostWithComments,
  getPostStats,
  PostStats,
  listPosts,
  ListResult,
} from '../services/api';
import { Post, Genre, ReportReason, DebateVoteResult, DmSharePayload, Comment, BookmarkFolderItem, MentionRef, MentionCandidate } from '../models/types';
import { ReportDialog } from '../components/ReportDialog';
import { AppModalController } from '../utils/modal';
import { FolderPickDialog } from '../components/FolderPickDialog';
import { FolderNameDialog } from '../components/FolderNameDialog';
import { PostStatsDialog } from '../components/PostStatsDialog';
import { openUserProfile, openVideoPlayer, takePostDetailId, takePostDetailCommentId, takePostDetailIntent, PostDetailIntent } from '../utils/nav';
import { safeShowToast } from '../utils/toast';
import { getUserId, getToken, ensureLogin, getCurrentUser } from '../utils/auth';
import { startGripTracking, stopGripTracking, KEY_GRIP_ON_RIGHT } from '../utils/gripAwareness';
import { likeStore } from '../utils/likeStore';
import { postDeletionStore } from '../utils/postDeletionStore';
import { debateVoteStore, DebateVoteInfo } from '../utils/debateVoteStore';
import { structuredFieldPairs, pairValueOf, StructuredFieldPair } from '../utils/structuredFields';
import { ShareSheet } from '../components/ShareSheet';
import { ShareToDmSheet } from '../components/ShareToDmSheet';
import { buildPostShareText, buildPostShareUrl, copyToClipboard, EXTERNAL_SHARE_ENABLED, DM_SHARE_ENABLED, sharePostToSystem } from '../utils/share';
import { markClipboardIdHandled } from '../utils/clipboardJump';
import { generateShareCardBytes } from '../utils/shareCard';
import { structuredSummaryOf, StructuredSummary } from '../utils/structuredBlocks';
import { image } from '@kit.ImageKit';
import { curves, window, KeyboardAvoidMode } from '@kit.ArkUI';
import { DetailMediaCarousel } from '../components/DetailMediaCarousel';
import { ImageViewer } from '../components/ImageViewer';
import { OVERLAY_GUARD_POST_DETAIL, registerOverlayBackGuard, unregisterOverlayBackGuard } from '../utils/overlayBackGuard';
import { VideoPlayer } from '../components/VideoPlayer';
import { DetailPostHeader } from '../components/DetailPostHeader';
import { DetailPostContent } from '../components/DetailPostContent';
import { DetailCommentsSection } from '../components/DetailCommentsSection';
import { commentAnchorId } from '../components/CommentList';
import { DetailActionBar } from '../components/DetailActionBar';
import { AtMentionSuggest } from '../components/AtMentionSuggest';
import { findActiveAtMention, applyAtMention, AtMentionMatch } from '../utils/atMention';
import { barBottomReserve } from '../utils/cardTokens';
import { reportBottomAvoid } from '../utils/navMode';
import { KEY_CURRENT_BREAKPOINT, KEY_IS_WIDE_PANE } from '../utils/breakpointCenter';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { RadiusTokens } from '../design/tokens/radius';
import { FALLBACK_VIDEO_ASPECT_RATIO, normalizeVideoAspectRatio } from '../utils/video';
import { MotionCurves, MotionTokens } from '../design/tokens/motion';
import { postContentTextOf } from '../utils/postPlainText';
import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';
import { buildGlassBackIcon, buildGlassTitleBarStyle } from '../design/components/HdsGlassBackSurface';
import { PointerMenu, PointerMenuEntry } from '../design/components/PointerMenu';

import { hilog } from '@kit.PerformanceAnalysisKit';

// 分享卡片链路的诊断输出统一走 hilog：console.* 在 H7 真机不进 hilog，抓日志会看不到。
const SHARE_CARD_DOMAIN: number = 0x0000;
const SHARE_CARD_TAG: string = 'shareCard';

// ── 一镜到底的「对应节点」id（PostDetailDestination 也会引用，单一出处防漂移）──
// 真实内容里的媒体 Stack：整页缩放到「该节点宽 == 卡片宽」再展开。
export const DETAIL_HERO_ID: string = 'detailHeroMedia';
// 加载壳里的媒体占位 id：**必须与真实 hero 不同名** —— 两个分支虽然互斥，
// 但同名会被编译器判 duplicate id（发布构建实测报 WARN），且壳与真内容短暂共存时
// getFrameNodeById 会取到不确定节点。数据是异步的，转场开始那一刻只有壳，
// 量不到真实 hero 就回退量这个壳占位（宽高由飞行目标框比例 flightAspect 决定，与真实 hero 一致）。
export const DETAIL_HERO_SHELL_ID: string = 'detailHeroShellMedia';
// 详情内容滚动视口 id：通知「跳转到具体评论」时量取视口矩形，换算滚动目标偏移
const DETAIL_CONTENT_SCROLL_ID: string = 'detailContentScroll';
// 收起正文后的锚定目标 id：挂在 detailBodyScroll() 的 DetailPostContent 实例上
//（结构化信息流顶部节点），见 anchorScrollToBodyTop()
const DETAIL_BODY_TOP_ID: string = 'detailBodyTop';
// 宽屏双栏下评论区自己的滚动视口 id（评论锚点定位改量这一侧，见 locateTargetComment）
const DETAIL_COMMENT_SCROLL_ID: string = 'detailCommentScroll';
// 双栏分割线宽（vp）：SideBarContainer 的 divider 与加载壳的右栏占位共用同一出处
const DETAIL_SPLIT_DIVIDER_VP: number = 0.5;
// 「更多」系统 Menu 的弹出锚点 id：与标题栏「更多」官方圆钮同位的透明锚点组件（见 build()）
const DETAIL_MORE_ANCHOR_ID: string = 'detailMoreMenuAnchor';

// 「更多」系统 Menu 的 content builder（PromptAction.openMenu 专用，全局 @Builder 供 wrapBuilder 封装）。
// 与原 bindMenu(postActionsMenu) 完全同构：直接 Menu/MenuItem，不包容器、不加箭头——
// openMenu 渲染的就是系统 Menu，builder 内容一致则观感一致（此前丑是 Column+width('80%')+箭头所致）。
// 选项集由 moreActionEntries() 动态给出（作者/他人分流），ForEach 渲染。
@Builder
function moreMenuBuilder(entries: MoreActionEntry[]): void {
  Menu() {
    ForEach(entries, (entry: MoreActionEntry, idx: number): void => {
      MenuItem({ symbolStartIcon: entry.symbol, content: entry.label })
        .contentFontColor(entry.color)
        .onClick((): void => { entry.action(); })
    }, (entry: MoreActionEntry, idx: number): string => `${idx}`)
  }
}

// 底部互动使用不可变快照。每次替换顶层 @State，保证 ArkUI 当帧重新渲染计数和选中态。
class DetailInteractionState {
  uped: boolean;
  upCount: number;
  bookmarked: boolean;
  bookmarkCount: number;

  constructor(uped: boolean, upCount: number, bookmarked: boolean, bookmarkCount: number) {
    this.uped = uped;
    this.upCount = upCount;
    this.bookmarked = bookmarked;
    this.bookmarkCount = bookmarkCount;
  }
}

interface GenreMeta {
  label: string;
  iconRes: Resource;
}

// 「更多」操作菜单的选项集条目：图标 + 标签 + 文字色 + 触发动作。openMenu 系统 Menu 的
// MenuItem 支持 startIcon 图标 + content 文本 + contentFontColor 色。颜色仍用于建立视觉
// 层级：破坏性动作=danger 红，其余=primary（与 actionSheet 阶段同口径）。
interface MoreActionEntry {
  // P1 图标官方库化：sys.symbol 资源不能走 MenuItem.startIcon（Image 渲染空白），
  // 改 SymbolGlyphModifier 走官方 symbolStartIcon 通道。
  symbol: SymbolGlyphModifier;
  label: string;
  color: ResourceColor;
  action: () => void;
}

function genreMeta(genre?: Genre): GenreMeta {
  switch (genre) {
    case 'review':
      return { label: '测评报告', iconRes: $r('app.media.genre_review') };
    case 'pitfall':
      return { label: '避坑指南', iconRes: $r('app.media.genre_pitfall') };
    case 'tutorial':
      return { label: '实操教程', iconRes: $r('app.media.genre_tutorial') };
    case 'debate':
      return { label: '辩论投票', iconRes: $r('app.media.genre_debate') };
    case 'share':
      return { label: '经验分享', iconRes: $r('app.media.genre_share') };
    default:
      return { label: '经验分享', iconRes: $r('app.media.genre_share') };
  }
}

// 帖子详情「主体视图」：router 壳（pages/DetailPage）与 Navigation 壳（pages/PostDetailDestination）共用。
// 差异点全部收敛为注入回调：Navigation 壳负责返回和二级跳转，router 壳使用系统 router。
// —— 弹窗参数对象（ComponentContent 需要「全局 @Builder + class 参数」，回调闭包捕获宿主
// this 在 open 时构造；关闭走 closeCustomDialog(content) 同步可靠，不依赖 dialogId——其
// Promise 真机在弹窗关闭时才回填，2026-11-25 双层弹窗实锤）——
export class PostReportDialogParams {
  onSubmit: (reason: ReportReason, description: string) => void = (_r: ReportReason, _d: string) => {};
  onClose: () => void = (): void => {};
}

export class CommentReportDialogParams {
  onSubmit: (reason: ReportReason, description: string) => void = (_r: ReportReason, _d: string) => {};
  onClose: () => void = (): void => {};
}

export class FolderNameDialogParams {
  onSubmit: (name: string) => void = (_n: string) => {};
  onClose: () => void = (): void => {};
}

export class FolderPickDialogParams {
  folders: BookmarkFolderItem[] = [];
  onPick: (folderId: number) => void = (_f: number) => {};
  onNewFolder: () => void = (): void => {};
  onClose: () => void = (): void => {};
}

@Builder
function postReportDialogBuilder(p: PostReportDialogParams) {
  ReportDialog({
    targetType: 'post',
    targetId: 0,
    onSubmit: (reason: ReportReason, description: string): void => {
      p.onSubmit(reason, description);
    },
    onClose: (): void => {
      p.onClose();
    },
  })
}

@Builder
function commentReportDialogBuilder(p: CommentReportDialogParams) {
  ReportDialog({
    targetType: 'comment',
    targetId: 0,
    onSubmit: (reason: ReportReason, description: string): void => {
      p.onSubmit(reason, description);
    },
    onClose: (): void => {
      p.onClose();
    },
  })
}

@Builder
function folderNameDialogBuilder(p: FolderNameDialogParams) {
  FolderNameDialog({
    title: '新建收藏夹',
    onSubmit: (name: string): void => {
      p.onSubmit(name);
    },
    onClose: (): void => {
      p.onClose();
    },
  })
}

@Builder
function folderPickDialogBuilder(p: FolderPickDialogParams) {
  FolderPickDialog({
    folders: p.folders,
    afterBookmark: true,
    onPick: (folderId: number): void => {
      p.onPick(folderId);
    },
    onNewFolder: (): void => {
      p.onNewFolder();
    },
    onClose: (): void => {
      p.onClose();
    },
  })
}

@Component
export struct PostDetailView {
  // —— 壳注入（Navigation 壳 pages/PostDetailDestination 使用）——
  // navMode=true：返回/二级跳走 Navigation 回调；navMode=false 使用 router。
  @Prop navMode: boolean = false;
  onBack?: () => void = undefined;                    // Navigation 壳：navStack.pop()
  onOpenProfile?: (userId: number) => void = undefined; // Navigation 壳：pushPathByName('UserProfile')
  // 点视频 → 独立播放器页：Navigation 壳注入（pushPathByName('VideoPlayer')）；
  // 未注入（router 壳）时本页自行 router.pushUrl('pages/VideoPlayerPage')。
  onOpenVideo?: (url: string, poster: string) => void = undefined;
  // Navigation 壳 + 一镜到底：真媒体首帧画出来时回调一次。
  // 目的地页据此把「卡片截图」淡出——截图顶住媒体位，直到真内容能接手，避免中途露灰底/空白。
  onHeroReady?: () => void = undefined;
  // 一镜到底：真媒体首帧是否已就绪（navMode 下就地决定 hero 的可见性）
  @State mediaReady: boolean = false;
  private heroReadyFired: boolean = false;
  @State postId: string = '';
  // 「一镜到底」意图：卡片进入时携带的展示快照（cover 非空才有一镜到底）
  @State intent: PostDetailIntent | null = null;
  // 「通知 → 跳转到具体评论」：待定位评论 id（>0 时加载完滚动定位并短暂高亮）
  @State targetCommentId: number = 0;
  @State highlightCommentId: number = 0;
  // 详情内容滚动器：定位评论时按目标偏移平滑滚动
  private detailScroller: Scroller = new Scroller();
  // 宽屏双栏下评论区独立的滚动器（正文侧仍是 detailScroller，顶栏模糊只认它）
  private commentScroller: Scroller = new Scroller();
  // 断点：宽屏（md/lg，窗口 ≥600vp）走 SideBarContainer 双栏，窄屏走单条 Scroll
  @StorageProp(KEY_IS_WIDE_PANE) isWidePane: boolean = false;
  @StorageProp(KEY_CURRENT_BREAKPOINT) currentBreakpoint: string = 'sm';
  @State post: PostWithComments | null = null;
  // 评论区计数独立快照：与 interaction 同理，评论删除走顶层替换 @State 才能当帧刷新；
  // 直接改 post.commentCount 这类嵌套属性刷新不稳定，会出现「删了评论但计数不变」。
  @State commentCount: number = 0;
  @State fields: StructuredFieldPair[] = [];
  // 社区评分（2026-10-29）：随详情加载初始化，打分回调回写触发重渲染
  @State ratingAvg: number | null = null;
  @State ratingCount: number = 0;
  @State myRating: number = 0;
  @State images: string[] = [];
  @State videoUrl: string = '';
  @State videoCover: string = '';
  @State videoAspectRatio: number = FALLBACK_VIDEO_ASPECT_RATIO;
  @State activeImageIndex: number = 0;
  @State loading: boolean = true;
  @State error: string = '';
  @State interaction: DetailInteractionState = new DetailInteractionState(false, 0, false, 0);
  @State upPending: boolean = false;
  @State bookmarkPending: boolean = false;
  @State upFeedbackVersion: number = 0;
  @State bookmarkFeedbackVersion: number = 0;
  @State commenting: boolean = false;
  @State commentText: string = '';
  @State commentAsFact: boolean = false;
  // 楼中楼回复目标：replyTargetId>0 时当前输入处于「回复 @xxx」态（清零即退出）
  @State replyTargetId: number = 0;
  @State replyTargetName: string = '';
  // 评论输入内显式选择的 @提及（精确 userId，随发送透传，后端防重名误通知）
  private commentMentionRefs: MentionRef[] = [];
  @State commentReportId: number = 0;
  // 自己被下架帖子的申诉面板：仅在作者查看 status=0 帖子时出现
  @State appealPanelVisible: boolean = false;
  @State appealReason: string = '';
  @State appealSubmitting: boolean = false;
  @State viewingImage: string = ''; // 全屏看图
  @State shareCardPreview: image.PixelMap | null = null; // 分享卡图 App 内预览
  // ===== 长按结构化内容小菜单：复制正文（自绘浮层，替代 bindContextMenu）=====
  // 标题与正文 Text 已开启系统文本选择复制（copyOption，见 DetailPostHeader / DetailPostContent），
  // 长按它们走原生选择；「复制正文」长按菜单只挂结构化卡片（DetailPostContent 内部），
  // 不与正文文本选择的长按竞争。bindContextMenu 会被子组件 onClick 竞争掉（同 ChatView
  // 消息菜单的结论），故用共享 PointerMenu 遮罩浮层。
  @State contentMenuVisible: boolean = false;
  @State pressGx: number = 0; // 按压点全局坐标（GestureEvent 提取，PointerMenu 内做本地换算与钳制）
  @State pressGy: number = 0;
  // 内容区 Stack 的全局原点与尺寸：按压点全局坐标 → 本地坐标换算 & 边界钳制依赖它
  private contentAreaGlobalX: number = 0;
  private contentAreaGlobalY: number = 0;
  private contentAreaWidth: number = 0;
  private contentAreaHeight: number = 0;
  // 顶部避让状态栏：用「构造时即就位」的全局值（Index 启动时写入 AppStorage），
  // 不能本页异步测量——一镜到底在转场开始那一刻量「媒体位」的落点，若 padding
  // 晚一帧才从 0 变为状态栏高度，整页会在量测之后整体下移一个状态栏高度：
  // 海报落点偏高、交接真图时"瞬移下来"（本轮修的残余偏移）。
  // 与 LoginView / 圈子页等 20+ 页保持一致（同一 AppStorage 键）。
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  // 顶栏（返回/分享/更多）驻留 Navigation 标题栏：返回键走官方 backIcon，分享/更多走官方
  // content.menu 圆钮——三者共享栏级 systemMaterialEffect(IMMERSIVE+EXQUISITE) 出玻璃珠
  // （rim+落影+折射）。此前分享/更多是自绘按钮挂 uiMaterial（FloatingTopButtonMaterialModifier），
  // 与返回键的 HDS 玻璃珠材质体系不同、观感不一致；迁官方圆钮后统一复用。
  // 「更多」的弹菜单走系统 Menu（PromptAction.openMenu，API 18+）——官方 content.menu item 的
  // action 是 Callback<void>、无编程弹菜单入口（SDK 确认无 submenu/builder 字段），openMenu 是
  // 官方「不依赖 UI 组件的全局菜单」，builder 与原 bindMenu 同构（纯 Menu/MenuItem）观感一致。
  // 「更多」系统 Menu 的 ComponentContent 载体（openMenu 需自行维护 content 以支持 update 换选项集）。
  private moreMenuContent: ComponentContent<MoreActionEntry[]> | null = null;
  // 穿底架构（复用「我的」页三件套）：MINI 栏 56vp + 官方返回键 + content.menu 动作行；
  // 模糊出图开关——IMMERSIVE 变体的 blurRadius 由**绝对偏移** >0 门控（松手回弹打不灭，
  // 基准 §36 / 2026-10-25 消息页同款修复）
  @State detailBarScrolled: boolean = false;
  // 官方圆钮形态动画（design §5.1 持久两态）：分享/更多各自独立——
  // 点击即 morph 持久置第二形态（分享面板 / 系统菜单打开中），animActive 只开 420ms 正向播放窗口；
  // 面板/菜单关闭回调（onDidDisappear）才 morph 复位并开 420ms 反向窗口。
  // 弹层延后 260ms 执行，让形态变化先可见。定时器句柄成对保存，销毁时清理。
  @State detailShareAnimActive: boolean = false;
  @State detailShareMorph: boolean = false;
  private detailShareTapLocked: boolean = false;
  private detailShareNavTimer: number = 0;
  private detailShareForwardTimer: number = 0;
  private detailShareReverseTimer: number = 0;
  @State detailMoreAnimActive: boolean = false;
  @State detailMoreMorph: boolean = false;
  private detailMoreTapLocked: boolean = false;
  private detailMoreNavTimer: number = 0;
  private detailMoreForwardTimer: number = 0;
  private detailMoreReverseTimer: number = 0;
  // 滚动内容顶部让位 = 状态栏 + 56vp 标题行（enableComponentSafeArea:false 后自管）
  private detailListInset(): number {
    return this.statusBarHeight + 56;
  }

  // 双栏右栏宽（单一出处）：SideBarContainer.sideBarWidth 与加载壳的右栏占位都读它。
  // 改这里两处同步，否则壳量出的 hero 宽与真实 hero 不一致，一镜到底首帧就会错位。
  private commentPaneWidthVp(): number {
    return this.currentBreakpoint === 'lg' ? 380 : 320;
  }

  // 滚动态 → 模糊出图开关 + 系统栏补设（绝对偏移，同消息页 msgBarScrolled 口径）
  private syncBarScrolled(): void {
    const offset: number = this.detailScroller?.currentOffset()?.yOffset ?? 0;
    const scrolled: boolean = offset > 0;
    if (scrolled !== this.detailBarScrolled) {
      this.detailBarScrolled = scrolled;
    }
    if (offset <= 0) {
      requestSystemBarRefresh();
    }
  }
  // 系统栏测量来源（挂着 avoidAreaChange 监听，页面销毁时注销）
  private navSourceWin: window.Window | undefined = undefined;
  // 进页前的键盘避让模式（退页还原）。本页切入 RESIZE：输入栏锚在页面底部，
  // 默认 OFFSET 只按「聚焦节点可见」上移整页，底部互动栏会有一部分留在键盘后面
  //（用户实测「输入框没有完全上抬到键盘上方」）；RESIZE 下页面高度收缩到键盘上沿，
  // 底栏天然停在上沿之上，与 ChatView 同一套口径。
  private originalKeyboardMode: KeyboardAvoidMode | null = null;
  // 收藏夹选择（收藏时归类）
  @State folderPickFolders: BookmarkFolderItem[] = [];
  private folderPickModal: AppModalController = new AppModalController();
  private folderNameModal: AppModalController = new AppModalController();
  // 帖子数据面板（作者本人）
  @State postStats: PostStats | null = null;
  @State statsLoading: boolean = false;
  @State statsError: string = '';
  // 帖子数据面板：页内覆盖层（if 分支渲染），由本状态驱动挂载/卸载。
  // 不用 CustomDialog —— 动态 new CustomDialogController 的 builder 传 @Link 会闪退，
  // 传 @Prop 又不随父组件刷新（两个坑都踩过，见 PostStatsDialog 头注释）。
  @State statsPanelShow: boolean = false;
  private statsPostId: number = 0;
  // 面板基准：自己近 7 帖均值（▲▼ 对比日常水准 + 解读文案用；0 / null = 无基准）
  @State avgView: number = 0;
  @State avgUp: number = 0;
  @State avgBookmark: number = 0;
  @State avgComment: number = 0;
  @State avgRating: number | null = null;
  @State avgPostCount: number = 0;
  // 转化率基准兜底（旧后端 stats 无 authorBaseline 时，前端拉近 7 帖 stats 汇总曝光/点击）
  @State fallbackClickCount: number = 0;
  @State fallbackClickRate: number = 0;
  // 监听登录账号：切换账号/登出时重新加载本帖，以服务器为准校准点赞/收藏/投票态（避免 likeStore 单例残留串号）
  @StorageLink('authUserId') @Watch('onAccountSwitch') accountId: string = '';
  // 智感握姿：原始握持手状态（gripAwareness 写入；1=左手 2=右手 0=未握持/不支持）
  @StorageProp('holdingHandStatus') @Watch('onHoldingHandStatusChanged') holdingHandStatus: number = 0;
  // 当前整组贴边侧：true=居右（右手握持）；用于去重，避免同侧重复触发动画
  private gripSideIsRight: boolean = false;

  private get pid(): number {
    return Number(this.postId);
  }

  private authorId(): number | undefined {
    if (typeof this.post?.user?.id === 'number') {
      return this.post.user.id;
    }
    return typeof this.post?.userId === 'number' ? this.post.userId : undefined;
  }

  private isDeletedAuthor(): boolean {
    return this.post?.user?.deleted === true || this.post?.user?.nickname === '已注销用户';
  }

  private authorName(): string {
    if (this.isDeletedAuthor()) {
      return '已注销用户';
    }
    return this.post?.user?.nickname ?? (this.authorId() !== undefined ? '贴主' : '匿名用户');
  }

  private authorAvatar(): string {
    return this.isDeletedAuthor() ? '' : (this.post?.user?.avatar ?? '');
  }

  // 一镜到底（navMode）下，详情媒体框的**阅读**比例（转场结束后长期生效）：
  // 整页缩放展开需要「媒体高度在转场期间稳定」，否则首图解码出真实比例时会二次跳位；
  // 普通 router 入口返回 0，媒体按真实比例展示。
  private readingAspect(): number {
    if (!this.navMode || this.intent === null || !(this.intent.aspect > 0)) {
      return 0;
    }
    return this.intent.aspect;
  }

  // 一镜到底的**飞行目标框**比例（转场进行时生效）：= 卡面比例，让截图落点严丝合缝。
  // 与阅读比例解耦（如卡堆：卡面 4:3、阅读 3:4，同一个值无法两全）；
  // 未提供时回退阅读比例。真媒体首帧就绪后，媒体框再从该比例平滑过渡到阅读比例
  // （图片轮播见 DetailMediaCarousel 的 applyReadingAspect，视频见 videoBoxAspect）。
  private flightAspect(): number {
    const fa: number = this.intent?.flightAspect ?? 0;
    return fa > 0 ? fa : this.readingAspect();
  }

  private openAuthorProfile(): void {
    const authorId: number | undefined = this.authorId();
    if (authorId === undefined || this.isDeletedAuthor()) {
      return;
    }
    if (this.onOpenProfile !== undefined) {
      this.onOpenProfile(authorId);
      return;
    }
    openUserProfile(authorId);
    this.getUIContext().getRouter().pushUrl({ url: 'pages/UserProfilePage' });
  }

  // 独立播放器页（与作者主页同款双壳分发）：Navigation 壳注入 onOpenVideo 走主栈 push，
  // router 壳经 utils/nav 意图通道 + router.pushUrl。播放器页是独立页面，不在此处叠浮层。
  private openPlayerPage(): void {
    if (this.videoUrl.length === 0) {
      return;
    }
    if (this.onOpenVideo !== undefined) {
      this.onOpenVideo(this.videoUrl, this.videoCover);
      return;
    }
    openVideoPlayer(this.videoUrl, this.videoCover);
    this.getUIContext().getRouter().pushUrl({ url: 'pages/VideoPlayerPage' });
  }

  // 统一返回入口：模态/Navigation 壳走 onBack（动画关闭/栈 pop），router 壳普通返回
  private navigateBack(): void {
    if (this.onBack !== undefined) {
      this.onBack();
      return;
    }
    this.getUIContext().getRouter().back();
  }

  // 帖子举报弹窗控制器
  private reportModal: AppModalController = new AppModalController();

  // 评论举报弹窗控制器
  private commentReportModal: AppModalController = new AppModalController();

  // 打开帖子举报弹窗（more 菜单入口；builder 闭包 open 时求值，读宿主现值）
  private openPostReportDialog(): void {
    const params: PostReportDialogParams = new PostReportDialogParams();
    params.onSubmit = (reason: ReportReason, description: string): void => {
      this.submitReport(reason, description);
    };
    params.onClose = (): void => { this.reportModal.close(); };
    const content: ComponentContent<PostReportDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(postReportDialogBuilder), params);
    this.reportModal.openContent(this.getUIContext(), content, {
      onDismiss: (): void => {
        this.reportModal.close();
      },
    });
  }

  // 分享面板控制器（底部拉起式菜单：关注头像直发私信/更多/复制链接/复制标题/系统分享/分享卡片）
  private shareController: CustomDialogController = new CustomDialogController({
    builder: ShareSheet({
      getPayload: (): DmSharePayload | null => this.buildSharePayload(),
      onShared: (receiverId: number, nickname: string): void => {
        this.bumpDmSignal();
      },
      onShareCard: (): void => {
        this.doShareCard();
      },
      onCopyLink: (): void => {
        this.doShareLink();
      },
      onCopyTitle: (): void => {
        this.doShareTitle();
      },
      onSystemShare: (): void => {
        this.doSystemShare();
      },
      onShareToDm: (): void => {
        this.onShareToDm();
      },
    }),
    alignment: DialogAlignment.Bottom,
    customStyle: true,
    autoCancel: true,
    // 面板关闭（关闭钮 / 遮罩 / 返回键 / 内部动作 close）一律复位分享钮的第二形态
    onDidDisappear: (): void => {
      this.resetDetailShareMorph();
    },
  });

  // 分享到私信：联系人选择弹窗（底部 bottom sheet）
  private shareDmController: CustomDialogController = new CustomDialogController({
    builder: ShareToDmSheet({
      getPayload: (): DmSharePayload | null => this.buildSharePayload(),
      onShared: (receiverId: number, nickname: string): void => {
        this.bumpDmSignal();
      },
    }),
    alignment: DialogAlignment.Bottom,
    customStyle: true,
    autoCancel: true,
    // 分享面板 → 私信面板是同一「分享流」：分享面板已复位过，这里只在私信面板先关时兜底复位
    onDidDisappear: (): void => {
      this.resetDetailShareMorph();
    },
  });

  // 分享私信成功后自增 dmRefreshSignal，驱动消息页会话列表与红点刷新
  private bumpDmSignal(): void {
    const cur: number = (AppStorage.get<number>('dmRefreshSignal') ?? 0) as number;
    AppStorage.setOrCreate('dmRefreshSignal', cur + 1);
  }

  aboutToAppear(): void {
    // 读取系统栏高度（全屏布局下顶部内容避让 + 底部栏高随导航模式实时变化）
    this.loadWindowInsets();
    // 键盘避让切 RESIZE：输入栏贴键盘上沿（详见字段说明）
    this.captureKeyboardAvoidMode();
    this.intent = takePostDetailIntent();
    this.postId = takePostDetailId().trim();
    // 通知「跳转到这条评论」：读取待定位评论 id（0 = 普通进入，不定位）
    this.targetCommentId = takePostDetailCommentId();
    // 智感握姿：订阅握持手原始状态（holdingHandStatus），由本页派生 gripOnRight 并带过渡提交
    startGripTracking();
    // @StorageProp 初始化不触发 @Watch：进入页面时若系统已握持左手/右手
    // （握姿事件早于本页触发并残留 holdingHandStatus），onHoldingHandStatusChanged 不会回调，
    // gripOnRight 会停在默认假值 → 头部/输入框不迁移到正确一侧。这里按当前状态派生一次。
    const right: boolean = this.holdingHandStatus === 2;
    if (this.gripSideIsRight !== right) {
      this.gripSideIsRight = right;
      AppStorage.setOrCreate<boolean>(KEY_GRIP_ON_RIGHT, right);
    }
    this.load();
    // 页内覆盖层（图片查看器 / 分享卡预览 / 数据面板）的返回拦截：
    // 它们是 if 分支渲染的页内图层，不由路由或 Navigation 托管，系统返回手势不会先关它们，
    // 而是直接 pop 掉整页 —— 首页卡片走 openDetailViaNav 把详情页 push 进 Navigation 栈，
    // 表现就是「看图后返回一下回到首页」。登记守卫，交由两套壳的返回拦截先消费一次。
    registerOverlayBackGuard(OVERLAY_GUARD_POST_DETAIL,
      (): boolean => this.hasPageOverlay(),
      (): void => { this.closeTopPageOverlay(); });
  }

  // 读取系统栏高度（全屏布局下顶部内容需避让），并监听 avoidAreaChange：
  // 三键/手势导航切换会触发回调 → 重新测量 → AppStorage 更新 → 底部功能栏高度实时响应。
  private async loadWindowInsets(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext();
      if (!ctx) {
        return;
      }
      const win = await window.getLastWindow(ctx);
      this.navSourceWin = win;
      this.applyWindowInsets(win);
      win.on('avoidAreaChange', this.handleAvoidAreaChanged);
    } catch (e) {
      // 读取失败维持已有效果（不阻塞页面渲染）
    }
  }

  private handleAvoidAreaChanged = (_opts: window.AvoidAreaOptions): void => {
    if (this.navSourceWin) {
      this.applyWindowInsets(this.navSourceWin);
    }
  };

  // 键盘避让切 RESIZE（记录原模式，退页还原）：页面高度收缩到键盘上沿，
  // 底部输入栏天然停在上沿之上，不再出现「部分留在键盘后面」。
  private captureKeyboardAvoidMode(): void {
    try {
      const ui = this.getUIContext();
      this.originalKeyboardMode = ui.getKeyboardAvoidMode();
      ui.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (e) {
      // UIContext 未就绪时忽略，不影响页面渲染
    }
  }

  private applyWindowInsets(win: window.Window): void {
    try {
      const sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const indicator = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.statusBarHeight = this.getUIContext().px2vp(sys.topRect.height);
      const sysH: number = this.getUIContext().px2vp(sys.bottomRect.height);
      const navH: number = this.getUIContext().px2vp(indicator.bottomRect.height);
      // 高度 + 宽度占比一起上报（兜底判据要区分手势条与三键栏，见 navMode 文件头）
      reportBottomAvoid(Math.max(sysH, navH),
        this.getUIContext().px2vp(navH >= sysH ? indicator.bottomRect.width : sys.bottomRect.width),
        this.getUIContext().px2vp(win.getWindowProperties().windowRect.width));
    } catch (e) {
      // 单独一次测量失败不影响已生效值
    }
  }

  aboutToDisappear(): void {
    // 注销返回守卫：回调闭包持有本页实例，不成对注销会拖住已销毁的页面
    unregisterOverlayBackGuard(OVERLAY_GUARD_POST_DETAIL);
    // 形态动画定时器：销毁后回调不再写已销毁实例的状态
    if (this.detailShareNavTimer !== 0) {
      clearTimeout(this.detailShareNavTimer);
      this.detailShareNavTimer = 0;
    }
    if (this.detailShareForwardTimer !== 0) {
      clearTimeout(this.detailShareForwardTimer);
      this.detailShareForwardTimer = 0;
    }
    if (this.detailShareReverseTimer !== 0) {
      clearTimeout(this.detailShareReverseTimer);
      this.detailShareReverseTimer = 0;
    }
    if (this.detailMoreNavTimer !== 0) {
      clearTimeout(this.detailMoreNavTimer);
      this.detailMoreNavTimer = 0;
    }
    if (this.detailMoreForwardTimer !== 0) {
      clearTimeout(this.detailMoreForwardTimer);
      this.detailMoreForwardTimer = 0;
    }
    if (this.detailMoreReverseTimer !== 0) {
      clearTimeout(this.detailMoreReverseTimer);
      this.detailMoreReverseTimer = 0;
    }
    // 智感握姿退订（详情页关闭即退订，官方功耗建议）
    stopGripTracking();
    // 还原进页前的键盘避让模式（勿把 RESIZE 泄漏给其它页面）
    if (this.originalKeyboardMode !== null) {
      try {
        this.getUIContext().setKeyboardAvoidMode(this.originalKeyboardMode);
      } catch (e) {
        // 忽略
      }
    }
    if (this.navSourceWin) {
      try {
        this.navSourceWin.off('avoidAreaChange', this.handleAvoidAreaChanged);
      } catch (e) {
        // 注销失败可忽略
      }
      this.navSourceWin = undefined;
    }
  }

  // 握持手变化 → 整组换边。对齐/justifyContent 是瞬变布局属性，
  // 状态变化必须包进 animateTo，头部内容才会连续滑动到对侧而非瞬跳。
  onHoldingHandStatusChanged(): void {
    // 仅单手状态驱动：2=右手→整组居右，1=左手→整组居左；离手/双手保持当前侧
    const right: boolean = this.holdingHandStatus === 2;
    if (right === this.gripSideIsRight) {
      return;
    }
    this.gripSideIsRight = right;
    this.getUIContext().animateTo({
      duration: 350,
      curve: curves.interpolatingSpring(0, 1, 170, 17),
    }, () => {
      AppStorage.setOrCreate<boolean>(KEY_GRIP_ON_RIGHT, right);
    });
  }

  async load(): Promise<void> {
    const raw: string = this.postId;
    if (raw === '') {
      this.loading = false;
      this.error = '帖子参数缺失(raw empty)';
      return;
    }
    const idNum: number = parseInt(raw, 10);
    if (isNaN(idNum)) {
      this.loading = false;
      this.error = '帖子参数缺失(raw=' + JSON.stringify(raw) + ',type=' + typeof raw + ')';
      return;
    }
    this.loading = true;
    this.error = '';
    try {
      const p = await getPost(idNum);
      if (!p) {
        this.error = '帖子不存在或已下架';
        return;
      }
      this.post = p;
      this.commentCount = p.commentCount ?? 0;
      this.ratingAvg = p.ratingAvg ?? null;
      this.ratingCount = p.ratingCount ?? 0;
      this.myRating = p.myRating ?? 0;
      // 依据后端返回的 myUp/myBookmark 初始化互动态，确保已点赞/已收藏帖进入详情时
      // 高亮态正确（避免初始 false 导致再次点击「顶」重复 upPost 造成 upCount 膨胀）。
      this.interaction = new DetailInteractionState(
        p.myUp ?? false,
        p.upCount ?? 0,
        p.myBookmark ?? false,
        p.bookmarkCount ?? 0,
      );
      // 校准全局点赞仓库：详情页打开时以服务器为准，回写后首页卡片也即时同步
      if (p.id !== undefined) {
        likeStore.syncFromServer(p.id, this.interaction.uped, this.interaction.upCount);
      }

      this.fields = this.buildFields(p);
      this.images = this.imagesOf(p);
      this.videoUrl = resolveDisplayImageUrl(p.videoUrl ?? '');
      this.videoCover = resolveDisplayImageUrl(p.videoCover ?? '');
      this.videoAspectRatio = normalizeVideoAspectRatio(p.videoAspectRatio ?? FALLBACK_VIDEO_ASPECT_RATIO);
      this.activeImageIndex = 0;
      // 辩论投票数据初始化
      debateVoteStore.syncFromServer(
        p.id ?? 0,
        (p as Record<string, Object>).planAVotes as number ?? 0,
        (p as Record<string, Object>).planBVotes as number ?? 0,
        (p as Record<string, Object>).myVote as string ?? '',
      );
    } catch (e) {
      this.error = (e as Error).message;
    } finally {
      this.loading = false;
      // 一镜到底兜底：视频等形态没有「首图就绪」事件，给个上限无条件交接，
      // 避免卡片截图长期压住媒体位（正常情况下轮播 onFirstReady 会先到，此处即空跑）。
      if (this.navMode && this.post !== null) {
        setTimeout((): void => { this.markHeroReady(); }, 900);
      }
      // 通知「跳转到这条评论」：内容渲染后滚动定位（量测晚于数据赋值，方法内自带重试）
      if (this.post !== null && this.targetCommentId > 0) {
        this.locateTargetComment(0);
      }
    }
  }

  // 通知「跳转到这条评论」：量取评论锚点与滚动视口矩形，换算目标偏移后平滑滚动，
  // 并把该条短暂高亮。评论随详情接口一起返回，加载完成即可定位；组件量测晚于数据赋值，
  // 按「320ms 起、失败重试 2 次」的节奏补偿；始终量不到（评论不在返回窗口内）则放弃，
  // 停留在帖子顶部，与旧行为一致（不阻断、不报错）。
  private locateTargetComment(attempt: number): void {
    const cid: number = this.targetCommentId;
    if (cid <= 0) {
      return;
    }
    setTimeout((): void => {
      // 目标已变（页面重载/二次跳转）→ 放弃本次定位，避免滚到错误位置
      if (this.targetCommentId !== cid) {
        return;
      }
      let deltaVp: number = Number.NaN;
      // 宽屏双栏下评论挂在右栏独立的滚动容器里，参照视口与滚动器都要换成右栏那一侧；
      // 窄屏仍是正文与评论同一条 Scroll，走原口径。
      const paneScroller: Scroller = this.isWidePane ? this.commentScroller : this.detailScroller;
      const paneScrollId: string = this.isWidePane ? DETAIL_COMMENT_SCROLL_ID : DETAIL_CONTENT_SCROLL_ID;
      try {
        const utils = this.getUIContext().getComponentUtils();
        const commentRect = utils.getRectangleById(commentAnchorId(cid));
        const scrollRect = utils.getRectangleById(paneScrollId);
        if (commentRect && scrollRect) {
          deltaVp = this.getUIContext().px2vp(
            (commentRect.windowOffset?.y ?? 0) - (scrollRect.windowOffset?.y ?? 0)
          );
        }
      } catch (e) {
        deltaVp = Number.NaN;
      }
      if (isNaN(deltaVp)) {
        if (attempt < 2) {
          this.locateTargetComment(attempt + 1);
        }
        return;
      }
      // 评论当前在视口内的相对偏移 + 已滚动量 = 目标绝对偏移；上留 12vp 呼吸空间
      const target: number = Math.max(0, paneScroller.currentOffset().yOffset + deltaVp - 12);
      paneScroller.scrollTo({
        xOffset: 0,
        yOffset: target,
        animation: { duration: 360, curve: Curve.EaseOut },
      });
      this.targetCommentId = 0;
      this.highlightCommentId = cid;
      // 高亮只做「一眼定位」，随后撤下（瞬时切换，不做颜色动画）
      setTimeout((): void => {
        if (this.highlightCommentId === cid) {
          this.highlightCommentId = 0;
        }
      }, 2600);
    }, attempt === 0 ? 320 : 480);
  }

  // 「收起正文」后的锚定滚动：量正文区顶部（DETAIL_BODY_TOP_ID）与滚动视口的窗口 y 差值，
  // px2vp 换算后加已滚动量得到目标绝对偏移，平滑滚回正文顶部（结构化信息流起点）。
  // 复用 locateTargetComment 的 getRectangleById 测量模式；量不到（异常/NaN）静默降级
  // ——不滚动、不提示。窄/宽屏正文列共用 detailScroller，评论区右栏滚动器不涉及。
  private anchorScrollToBodyTop(): void {
    try {
      const utils = this.getUIContext().getComponentUtils();
      const bodyRect = utils.getRectangleById(DETAIL_BODY_TOP_ID);
      const scrollRect = utils.getRectangleById(DETAIL_CONTENT_SCROLL_ID);
      if (!bodyRect || !scrollRect) {
        return;
      }
      const deltaVp: number = this.getUIContext().px2vp(
        (bodyRect.windowOffset?.y ?? 0) - (scrollRect.windowOffset?.y ?? 0)
      );
      if (Number.isNaN(deltaVp)) {
        return;
      }
      // 正文顶部当前在视口内的相对偏移 + 已滚动量 = 目标绝对偏移；上留 16vp 呼吸空间
      const target: number = Math.max(0, this.detailScroller.currentOffset().yOffset + deltaVp - 16);
      this.detailScroller.scrollTo({
        xOffset: 0,
        yOffset: target,
        animation: { duration: 360, curve: Curve.EaseOut },
      });
    } catch (e) {
      // 静默降级：锚定失败不影响收起动作本身
    }
  }

  // 账号切换/登出：已登录则重新加载本帖，以服务器为准校准点赞/收藏/投票态；
  // 避免 likeStore 单例残留上个账号的 liked/upCount 导致串号
  onAccountSwitch(): void {
    if (getToken() !== '') {
      this.load();
    }
  }

  // 结构化字段的展示投影：字段表、读取与空值过滤都在 utils/structuredFields 的唯一定义处。
  private buildFields(p: PostWithComments): StructuredFieldPair[] {
    return structuredFieldPairs(p.structuredData, p.genre);
  }

  // 取某方案（方案A/方案B）的介绍文字，用于把方案介绍合并进投票卡片
  private planTextOf(planLabel: string): string {
    return pairValueOf(this.fields, planLabel);
  }

  private imagesOf(p: PostWithComments): string[] {
    const source: string[] = p.images ?? [];
    const images: string[] = [];
    for (let index = 0; index < source.length && index < 9; index++) {
      const image: string = source[index];
      if (image.length > 0) {
        images.push(resolveDisplayImageUrl(image));
      }
    }
    // 无图时回退显示封面（含纯文字海报封面：coverOnlyTextPoster），保证详情页与卡片封面一致
    if (images.length === 0 && typeof p.coverImage === 'string' && p.coverImage.length > 0) {
      images.push(resolveDisplayImageUrl(p.coverImage));
    }
    return images;
  }

  private setInteraction(uped: boolean, upCount: number, bookmarked: boolean, bookmarkCount: number): void {
    this.interaction = new DetailInteractionState(
      uped,
      Math.max(0, upCount),
      bookmarked,
      Math.max(0, bookmarkCount),
    );
  }

  async onUp(): Promise<void> {
    if (this.upPending || !this.post || this.post.id === undefined) {
      return;
    }
    const id = this.post.id;
    const previous: DetailInteractionState = this.interaction;
    const willUp = !previous.uped;
    this.upPending = true;
    this.setInteraction(willUp, previous.upCount + (willUp ? 1 : -1), previous.bookmarked, previous.bookmarkCount);
    this.upFeedbackVersion = this.upFeedbackVersion + 1;
    // 同步写入全局仓库：首页卡片随详情点赞即时变化
    const prev = likeStore.applyOptimistic(id, willUp);
    try {
      if (willUp) {
        await upPost(id);
      } else {
        await cancelUpPost(id);
      }
    } catch (e) {
      this.setInteraction(previous.uped, previous.upCount, previous.bookmarked, previous.bookmarkCount);
      likeStore.revert(id, prev);
      safeShowToast(this.getUIContext(),{ message: '操作失败，请先登录' });
    } finally {
      this.upPending = false;
    }
  }

  async onBookmark(): Promise<void> {
    if (this.bookmarkPending || !this.post || this.post.id === undefined) {
      return;
    }
    const id = this.post.id;
    const previous: DetailInteractionState = this.interaction;
    const willMark = !previous.bookmarked;
    if (!willMark) {
      // 取消收藏：保持原逻辑
      this.bookmarkPending = true;
      this.setInteraction(previous.uped, previous.upCount, false, previous.bookmarkCount - 1);
      this.bookmarkFeedbackVersion = this.bookmarkFeedbackVersion + 1;
      try {
        await cancelBookmarkPost(id);
      } catch (e) {
        this.setInteraction(previous.uped, previous.upCount, previous.bookmarked, previous.bookmarkCount);
        safeShowToast(this.getUIContext(), { message: '操作失败，请先登录' });
      } finally {
        this.bookmarkPending = false;
      }
      return;
    }
    // 收藏：点击即完成收藏（未分类），随即弹出收藏夹选择供可选归类（关闭弹窗=不放进收藏夹）。
    // 不再「先选夹再收藏」——收藏主流程不依赖弹窗；收藏夹列表与收藏请求并行拉取，弹窗尽快出现。
    this.bookmarkPending = true;
    this.setInteraction(previous.uped, previous.upCount, true, previous.bookmarkCount + 1);
    this.bookmarkFeedbackVersion = this.bookmarkFeedbackVersion + 1;
    const foldersTask: Promise<BookmarkFolderItem[] | null> = listBookmarkFolders()
      .then((list: BookmarkFolderItem[]): BookmarkFolderItem[] | null => list)
      .catch((): BookmarkFolderItem[] | null => null);
    try {
      await bookmarkPost(id);
    } catch (e) {
      this.setInteraction(previous.uped, previous.upCount, previous.bookmarked, previous.bookmarkCount);
      safeShowToast(this.getUIContext(), { message: '操作失败，请先登录' });
      this.bookmarkPending = false;
      return;
    }
    this.bookmarkPending = false;
    // 收藏夹列表加载失败不算收藏失败：帖子已进未分类，仅跳过归类弹窗
    const folders: BookmarkFolderItem[] | null = await foldersTask;
    if (folders !== null) {
      this.folderPickFolders = folders;
      this.openFolderPick();
    }
  }

  // 归类结果：>0 移入指定收藏夹（弹窗不列「未分类」行，关闭弹窗即保持未分类，无需请求）
  private async onFolderPick(folderId: number): Promise<void> {
    if (folderId <= 0) {
      return;
    }
    const id = this.post?.id;
    if (id === undefined || !this.interaction.bookmarked) {
      return; // 弹窗期间已取消收藏：忽略归类
    }
    try {
      await moveBookmarkFolder(id, folderId);
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 新建收藏夹（从收藏夹选择弹窗进入）
  private onNewFolderFromPick(): void {
    const params: FolderNameDialogParams = new FolderNameDialogParams();
    params.onSubmit = (name: string): void => {
      this.onCreateFolderAndBookmark(name);
    };
    params.onClose = (): void => { this.folderNameModal.close(); };
    const content: ComponentContent<FolderNameDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(folderNameDialogBuilder), params);
    this.folderNameModal.openContent(this.getUIContext(), content, {
      onDismiss: (): void => {
        this.folderNameModal.close();
      },
    });
  }

  // 新建收藏夹后归入该夹（帖子已在收藏态，走移动；弹窗期间恰已取消收藏则仅建夹不归入）
  private async onCreateFolderAndBookmark(name: string): Promise<void> {
    const id = this.post?.id;
    if (id === undefined) {
      return;
    }
    try {
      const folder = await createBookmarkFolder(name);
      if (this.interaction.bookmarked) {
        await moveBookmarkFolder(id, folder.id);
      }
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  private openFolderPick(): void {
    const params: FolderPickDialogParams = new FolderPickDialogParams();
    params.folders = this.folderPickFolders;
    params.onPick = (folderId: number): void => { this.onFolderPick(folderId); };
    params.onNewFolder = (): void => { this.onNewFolderFromPick(); };
    params.onClose = (): void => { this.folderPickModal.close(); };
    const content: ComponentContent<FolderPickDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(folderPickDialogBuilder), params);
    this.folderPickModal.openContent(this.getUIContext(), content, {
      onDismiss: (): void => { this.folderPickModal.close(); },
    });
  }

  // 分享钮正向段：morph 持久置第二形态，animActive 只开 420ms 播放窗口（形态保持期间关闭）
  private startDetailShareMorph(): void {
    if (this.detailShareForwardTimer !== 0) {
      clearTimeout(this.detailShareForwardTimer);
    }
    this.detailShareMorph = true;
    this.detailShareAnimActive = true;
    this.detailShareForwardTimer = setTimeout((): void => {
      this.detailShareAnimActive = false;
      this.detailShareForwardTimer = 0;
    }, 420);
  }

  // 分享钮反向段：分享面板关闭后复位基础形态，窗口内重建播放反向动画，420ms 后解锁
  private resetDetailShareMorph(): void {
    if (this.detailShareForwardTimer !== 0) {
      clearTimeout(this.detailShareForwardTimer);
      this.detailShareForwardTimer = 0;
    }
    // 已复位（分享面板 → 私信面板链路的第二次关闭信号）：不打断在播的反向窗口，只兜底解锁
    if (!this.detailShareMorph) {
      return;
    }
    if (this.detailShareReverseTimer !== 0) {
      clearTimeout(this.detailShareReverseTimer);
    }
    this.detailShareMorph = false;
    this.detailShareAnimActive = true;
    this.detailShareReverseTimer = setTimeout((): void => {
      this.detailShareAnimActive = false;
      this.detailShareTapLocked = false;
      this.detailShareReverseTimer = 0;
    }, 420);
  }

  // 更多钮正向段（同上，复位信号 = 系统菜单 MenuOptions.onDidDisappear）
  private startDetailMoreMorph(): void {
    if (this.detailMoreForwardTimer !== 0) {
      clearTimeout(this.detailMoreForwardTimer);
    }
    this.detailMoreMorph = true;
    this.detailMoreAnimActive = true;
    this.detailMoreForwardTimer = setTimeout((): void => {
      this.detailMoreAnimActive = false;
      this.detailMoreForwardTimer = 0;
    }, 420);
  }

  private resetDetailMoreMorph(): void {
    if (this.detailMoreForwardTimer !== 0) {
      clearTimeout(this.detailMoreForwardTimer);
      this.detailMoreForwardTimer = 0;
    }
    if (!this.detailMoreMorph) {
      return;
    }
    if (this.detailMoreReverseTimer !== 0) {
      clearTimeout(this.detailMoreReverseTimer);
    }
    this.detailMoreMorph = false;
    this.detailMoreAnimActive = true;
    this.detailMoreReverseTimer = setTimeout((): void => {
      this.detailMoreAnimActive = false;
      this.detailMoreTapLocked = false;
      this.detailMoreReverseTimer = 0;
    }, 420);
  }

  onShare(): void {
    if (!EXTERNAL_SHARE_ENABLED && !DM_SHARE_ENABLED) {
      // 面板不会打开：立即复位，避免分享钮停在第二形态且被点击锁挡住
      this.resetDetailShareMorph();
      return;
    }
    this.shareController.open();
  }

  // 分享到私信：先校验登录，再打开联系人选择弹窗
  private onShareToDm(): void {
    if (getToken() === '') {
      safeShowToast(this.getUIContext(), { message: '请先登录后再分享' });
      return;
    }
    this.shareController.close();
    this.shareDmController.open();
  }

  // 构造分享到私信的帖子摘要负载（封面取详情页展示首图，正文截断为摘要）
  private buildSharePayload(): DmSharePayload | null {
    const post = this.post;
    if (!post || post.id === undefined) {
      return null;
    }
    const summaryRaw: string = post.content ?? '';
    const summary: string = summaryRaw.length > 100 ? summaryRaw.substring(0, 100) + '…' : summaryRaw;
    const cover: string = this.images.length > 0
      ? this.images[0]
      : (post.coverImage ? resolveDisplayImageUrl(post.coverImage) : '');
    return {
      postId: post.id,
      title: post.title ?? '有据帖子',
      summary: summary,
      coverImage: cover,
      authorName: this.authorName(),
      authorId: this.authorId() ?? 0,
      authorAvatar: this.authorAvatar(),
      categoryLabel: (post.tags ?? []).length > 0
        ? (post.tags ?? [])[0] + ' · ' + genreMeta(post.genre).label.replace('报告', '')
        : genreMeta(post.genre).label,
      commentCount: post.commentCount ?? 0,
      upCount: post.upCount ?? this.interaction.upCount,
    };
  }

  // 复制抖音式分享文案（帖主 + 标题 + 标签 + 链接）到剪贴板
  private doShareLink(): void {
    if (!this.post || this.post.id === undefined) {
      return;
    }
    try {
      copyToClipboard(buildPostShareText(this.authorName(), this.post.title ?? '', this.post.tags ?? [], this.post.id));
      // 应用内刚复制过的链接不再参与剪贴板检查：避免自己复制完回前台被提示打开同一帖子
      markClipboardIdHandled(this.post.id);
      safeShowToast(this.getUIContext(), { message: '文案已复制，去粘贴给好友吧' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '复制失败，请重试' });
    }
    this.shareController.close();
  }

  // 复制帖子标题到剪贴板
  private doShareTitle(): void {
    if (!this.post) {
      return;
    }
    try {
      copyToClipboard(this.post.title ?? '有据帖子');
      safeShowToast(this.getUIContext(), { message: '标题已复制' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '复制失败，请重试' });
    }
    this.shareController.close();
  }

  // ===== 长按结构化内容 → 复制正文 =====

  private closeContentMenu(): void {
    this.contentMenuVisible = false;
  }

  // 长按定位：提取按压点全局坐标（兜底内容区中心）；上方放置/顶部翻转与边界钳制收敛进
  // 共享 PointerMenu（placement 'above'：卡片底边距按压点 10vp，不遮住被长按的文字）
  private openContentMenu(event: GestureEvent): void {
    // 兜底中心点（fingerList 理论上必有值，防御性处理）
    let gx: number = this.contentAreaGlobalX + this.contentAreaWidth / 2;
    let gy: number = this.contentAreaGlobalY + this.contentAreaHeight / 2;
    if (event.fingerList.length > 0) {
      gx = event.fingerList[0].globalX;
      gy = event.fingerList[0].globalY;
    }
    this.pressGx = gx;
    this.pressGy = gy;
    this.contentMenuVisible = true;
  }

  // 正文纯文本：结构化信息（V2 文档优先，旧帖回退字段投影）+ 正文，不含标题
  private postContentText(): string {
    if (!this.post) {
      return '';
    }
    return postContentTextOf(
      this.post.content ?? '',
      this.post.structuredDocument ?? null,
      this.fields,
    );
  }

  private copyPostContent(): void {
    this.closeContentMenu();
    const text: string = this.postContentText();
    if (text.length === 0) {
      safeShowToast(this.getUIContext(), { message: '没有可复制的内容' });
      return;
    }
    try {
      copyToClipboard(text);
      safeShowToast(this.getUIContext(), { message: '正文已复制，去粘贴吧' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '复制失败，请重试' });
    }
  }

  // 菜单项构造（长按结构化卡片固定单项：复制正文；点击先关菜单由 PointerMenu 统一处理）
  private contentMenuEntries(): PointerMenuEntry[] {
    const entries: PointerMenuEntry[] = [];
    entries.push({ label: '复制正文', action: (): void => { this.copyPostContent(); } });
    return entries;
  }

  // 系统分享占位：真实域名确定后接入 @ohos.application.SystemShareKit 系统分享面板
  private async doSystemShare(): Promise<void> {
    this.shareController.close();
    if (!this.post || this.post.id === undefined) {
      return;
    }
    // 封面图取详情页展示的第一张图（封面或首图）；无图则纯文本分享
    const cover: string = this.images.length > 0 ? this.images[0] : '';
    safeShowToast(this.getUIContext(), { message: '正在准备分享…' });
    try {
      await sharePostToSystem(this.getUIContext(), this.post.id, this.post.title ?? '', cover);
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '分享失败，请重试' });
    }
  }

  // 分享卡片：生成卡图并在 App 内全屏预览（不依赖系统分享/相册弹窗）。
  // 带走方式：复制链接到微信（自动渲染落地卡片）或系统截图保存卡图。
  private async doShareCard(): Promise<void> {
    this.shareController.close();
    if (!this.post || this.post.id === undefined) {
      return;
    }
    const cover: string = this.images.length > 0 ? this.images[0] : '';
    safeShowToast(this.getUIContext(), { message: '正在生成分享卡片…' });
    try {
      const bytes: ArrayBuffer = await generateShareCardBytes(
        this.getUIContext(),
        this.post.title ?? '',
        this.shareCardExcerpt(),
        this.authorName(),
        resolveDisplayImageUrl(this.authorAvatar()),
        cover,
      );
      const source: image.ImageSource = image.createImageSource(bytes);
      try {
        this.shareCardPreview = source.createPixelMapSync();
      } finally {
        // ImageSource 只用于解码一次，立即释放（否则每点一次分享都留一份句柄）
        source.release().catch((): void => {});
      }
    } catch (e) {
      hilog.error(SHARE_CARD_DOMAIN, SHARE_CARD_TAG, 'DetailPage 分享卡片异常: %{public}s',
        String((e as Error).message ?? e));
      safeShowToast(this.getUIContext(), { message: '卡片生成失败，请重试' });
    }
  }

  private shareCardExcerpt(): string {
    if (this.post === null) return '';
    const summary: StructuredSummary | null = structuredSummaryOf(
      this.post.structuredData, this.post.genre, this.post.structuredDocument);
    if (summary === null) return this.post.content ?? '';
    let text: string = summary.label + '：' + summary.primary;
    if (summary.secondary.length > 0) text += ' · ' + summary.secondary.join(' · ');
    return text;
  }

  private closeShareCardPreview(): void {
    if (this.shareCardPreview !== null) {
      this.shareCardPreview.release().catch((): void => {});
      this.shareCardPreview = null;
    }
  }

  // 是否有页内覆盖层打开（返回手势要先关它们，而不是退出详情页）
  private hasPageOverlay(): boolean {
    return this.viewingImage.length > 0 || this.shareCardPreview !== null || this.statsPanelShow
      || this.contentMenuVisible;
  }

  // 关掉最上层那个覆盖层。层级从高到低：图片查看器(999) → 分享卡预览(200) → 数据面板(210) → 长按菜单。
  private closeTopPageOverlay(): void {
    if (this.viewingImage.length > 0) {
      this.viewingImage = '';
      return;
    }
    if (this.shareCardPreview !== null) {
      this.closeShareCardPreview();
      return;
    }
    if (this.contentMenuVisible) {
      this.closeContentMenu();
      return;
    }
    this.statsPanelShow = false;
  }

  // 辩论投票：乐观更新票数
  private async onDebateVote(choice: string): Promise<void> {
    if (!this.post || this.post.id === undefined) {
      return;
    }
    const postId: number = this.post.id;
    const current: DebateVoteInfo | undefined = debateVoteStore.get(postId);
    if (current?.choice === choice) {
      return;
    }
    // 广播后由正文组件写入自己的 @State，投票数字和进度会在请求返回前立即更新。
    const previous: DebateVoteInfo = debateVoteStore.applyOptimistic(postId, choice);
    try {
      // 投票请求失败自动重试一次（自愈模拟器 rport 偶发抖动），仍失败才回滚
      await this.voteWithRetry(postId, choice);
      // 该请求只作为提交确认。当前后端/连接组合可能返回事务提交前的聚合票数，
      // 成功时回写它会把已显示的即时结果覆盖掉；下一次进入详情页再由 load() 校准。
    } catch (e) {
      debateVoteStore.revert(postId, previous);
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 投票请求：最多尝试 2 次，任一次成功即返回最新票数；全部失败才抛出
  private async voteWithRetry(postId: number, choice: string): Promise<DebateVoteResult> {
    let lastErr: Error = new Error('投票失败，请重试');
    for (let i = 0; i < 2; i++) {
      try {
        return await voteDebate(postId, choice);
      } catch (e) {
        lastErr = e as Error;
      }
    }
    throw lastErr;
  }

  // 删除帖子：二次确认 → 移入废纸篓 → toast + 返回
  private onDeletePost(): void {
    this.getUIContext().showAlertDialog({
      title: '删除帖子？',
      message: '帖子会先移入废纸篓，可在“我的”中恢复。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '确认删除', fontColor: $r('app.color.semantic_red'), action: async (): Promise<void> => {
        try {
          if (!this.post || this.post.id === undefined) return;
          await deletePost(this.post.id);
          // 广播删除事件：所有订阅的列表宿主（首页/我的/他人主页）立即移除该帖，无需刷新
          postDeletionStore.notifyDeleted(this.post.id);
          safeShowToast(this.getUIContext(), { message: '已移入废纸篓' });
          this.navigateBack();
        } catch (e) {
          safeShowToast(this.getUIContext(), { message: (e as Error).message });
        }
      } },
    });
  }

  // 恢复帖子（仅废纸篓中的帖子）：二次确认 → 恢复 → 返回列表
  private onRestorePost(): void {
    if (!this.post || this.post.id === undefined) return;
    const id: number = this.post.id;
    this.getUIContext().showAlertDialog({
      title: '恢复帖子？',
      message: '恢复后帖子会重新出现在你的主页与信息流中。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '恢复', action: (): void => {
        restorePost(id).then((): void => {
          safeShowToast(this.getUIContext(), { message: '帖子已恢复' });
          this.navigateBack();
        }).catch((e: Error): void => {
          safeShowToast(this.getUIContext(), { message: e.message });
        });
      } },
    });
  }

  // 彻底删除（仅废纸篓中的帖子）：不可恢复，同时广播删除事件清列表
  private onPermanentlyDelete(): void {
    if (!this.post || this.post.id === undefined) return;
    const id: number = this.post.id;
    this.getUIContext().showAlertDialog({
      title: '彻底删除帖子？',
      message: '彻底删除后无法恢复，帖子相关评论和互动也会被清除。',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '彻底删除', fontColor: ColorTokens.danger, action: (): void => {
        permanentlyDeletePost(id).then((): void => {
          postDeletionStore.notifyDeleted(id);
          safeShowToast(this.getUIContext(), { message: '帖子已彻底删除' });
          this.navigateBack();
        }).catch((e: Error): void => {
          safeShowToast(this.getUIContext(), { message: e.message });
        });
      } },
    });
  }

  // 是否本帖作者（菜单选项集按此分流）
  private isPostOwner(): boolean {
    return this.post != null && this.post.userId === getUserId();
  }

  // 「更多」操作菜单的选项集（作者 / 他人共用分流）：数据面板/恢复+删除/举报(+分享)。
  // showMoreActions() 把它装进 moreMenuContent 供 openMenu 渲染；破坏性动作 danger 红字。
  private moreActionEntries(): MoreActionEntry[] {
    if (this.isPostOwner()) {
      const entries: MoreActionEntry[] = [
        { symbol: new SymbolGlyphModifier(resolveActionIcon('book')).fontSize(24).fontColor([ColorTokens.primary]), label: '数据面板', color: ColorTokens.primary, action: (): void => { this.showPostStats(); } },
      ];
      if (this.postInTrash()) {
        entries.push({ symbol: new SymbolGlyphModifier(resolveActionIcon('check')).fontSize(24).fontColor([ColorTokens.primary]), label: '恢复帖子', color: ColorTokens.primary, action: (): void => { this.onRestorePost(); } });
        entries.push({ symbol: new SymbolGlyphModifier(resolveActionIcon('trash')).fontSize(24).fontColor([ColorTokens.danger]), label: '彻底删除', color: ColorTokens.danger, action: (): void => { this.onPermanentlyDelete(); } });
      } else {
        entries.push({ symbol: new SymbolGlyphModifier(resolveActionIcon('trash')).fontSize(24).fontColor([ColorTokens.danger]), label: '删除帖子', color: ColorTokens.danger, action: (): void => { this.onDeletePost(); } });
      }
      return entries;
    }
    const others: MoreActionEntry[] = [
      { symbol: new SymbolGlyphModifier(resolveActionIcon('warning')).fontSize(24).fontColor([ColorTokens.primary]), label: '举报该帖子', color: ColorTokens.primary, action: (): void => { this.openPostReportDialog(); } },
    ];
    if (EXTERNAL_SHARE_ENABLED) {
      others.push({ symbol: new SymbolGlyphModifier(resolveActionIcon('share')).fontSize(24).fontColor([ColorTokens.primary]), label: '分享', color: ColorTokens.primary, action: (): void => { this.onShare(); } });
    }
    return others;
  }

  // 弹「更多」系统 Menu（官方 content.menu 圆钮 action 回调里唯一可编程弹菜单入口）：
  // ComponentContent 复用 + update 换选项集（作者/他人分流动态变化，不复用会串菜单项）。
  // target：右上角与「更多」官方圆钮同位的透明锚点（build() 里 detailMoreMenuAnchor，
  // string id）。content.menu 圆钮是 HDS 内部渲染、无 id 可引用；用根节点首子节点当锚
  // 会把菜单弹在屏幕中间（全屏锚点的默认落点，真机实测）——必须用同位小锚点定位。
  private showMoreActions(): void {
    const entries: MoreActionEntry[] = this.moreActionEntries();
    if (entries.length === 0) {
      this.resetDetailMoreMorph();
      return;
    }
    const uiContext: UIContext = this.getUIContext();
    if (this.moreMenuContent === null) {
      this.moreMenuContent = new ComponentContent<MoreActionEntry[]>(uiContext, wrapBuilder(moreMenuBuilder), entries);
    } else {
      this.moreMenuContent.update(entries);
    }
    // placement 显式 BottomRight：菜单顶边贴锚点底边、右缘对齐锚点右缘——与 bindMenu 对
    // 右上角按钮的系统默认观感一致（默认 BottomLeft 会把菜单弹到按钮左下方、出场动画
    // 原点跑到菜单左上角，真机实测）。
    // 弹层材质：沉浸玻璃配方·弹层菜单档（THICK，他人主页「更多」openMenu 定稿配方）；
    // @since 26.0.0 的 systemMaterial 字段走 isSystemMaterialActive() 门禁，低版本不传退系统默认底。
    const menuOptions: MenuOptions = {
      placement: Placement.BottomRight,
      // 系统菜单关闭（选中项 / 点外 / 返回）→ 更多钮反向复位（design §5.3 菜单类复位信号）
      onDidDisappear: (): void => {
        this.resetDetailMoreMorph();
      },
    };
    if (isSystemMaterialActive()) {
      const material: SystemUiMaterial | undefined = getMenuImmersiveMaterial();
      if (material !== undefined) {
        menuOptions.systemMaterial = material;
      }
    }
    uiContext.getPromptAction().openMenu(this.moreMenuContent, { id: DETAIL_MORE_ANCHOR_ID }, menuOptions)
      .catch((): void => {
        // 无有效 target 等异常：菜单未弹出 → 立即复位，避免停在第二形态
        this.resetDetailMoreMorph();
      });
  }

  // 打开帖子数据面板（作者本人）：重置旧数据防串帖 → 弹出半模态 → 拉取
  private showPostStats(): void {
    const postId: number = this.post?.id ?? this.pid;
    if (isNaN(postId) || postId <= 0) {
      safeShowToast(this.getUIContext(), { message: '无效帖子ID' });
      return;
    }
    // 先清掉上一帖的数据：sheet 内容经 @Prop 同步，带着旧数据弹出会串帖
    this.postStats = null;
    this.statsLoading = true;
    this.statsError = '';
    this.statsPostId = postId;
    // 基准重置防上一轮残留；随后异步拉近 7 帖均值（失败静默降级为无基准标记）
    this.avgView = 0;
    this.avgUp = 0;
    this.avgBookmark = 0;
    this.avgComment = 0;
    this.avgRating = null;
    this.avgPostCount = 0;
    this.fallbackClickCount = 0;
    this.fallbackClickRate = 0;
    this.statsPanelShow = true;
    this.loadPostStats(postId);
    this.loadStatsBaseline();
  }

  // 拉自己近 7 帖（排除当前帖）算均值：面板 ▲▼ 基准与解读文案用。
  // 数据来自 listPosts（author=自己，latest 8 条）；口径与面板一致（互动 = 顶 + 收藏 + 评论）。
  private loadStatsBaseline(): void {
    const uid: number = getUserId();
    if (uid <= 0) {
      return;
    }
    // limit 20 与 ProfilePage「我发布」同口径：取更多历史帖供排除当前帖后凑满近 7 帖
    listPosts({ author: uid, limit: 20, sort: 'latest' }).then((res: ListResult<Post>): void => {
      const all: Post[] = res.list ?? [];
      const others: Post[] = all.filter((p: Post): boolean => (p.id ?? 0) !== this.statsPostId);
      const n: number = Math.min(others.length, 7);
      if (n <= 0) {
        return;
      }
      let view: number = 0;
      let up: number = 0;
      let bookmark: number = 0;
      let comment: number = 0;
      let ratingSum: number = 0;
      let ratingN: number = 0;
      for (let i: number = 0; i < n; i++) {
        const p: Post = others[i];
        view += p.viewCount ?? 0;
        up += p.upCount ?? 0;
        bookmark += p.bookmarkCount ?? 0;
        comment += p.commentCount ?? 0;
        if (typeof p.ratingAvg === 'number') {
          ratingSum += p.ratingAvg;
          ratingN += 1;
        }
      }
      this.avgView = Math.round(view / n);
      this.avgUp = Math.round(up / n);
      this.avgBookmark = Math.round(bookmark / n);
      this.avgComment = Math.round(comment / n);
      this.avgRating = ratingN > 0 ? Math.round(ratingSum * 10 / ratingN) / 10 : null;
      this.avgPostCount = n;
    }).catch((): void => {
      // 基准失败不影响面板主体：保持无基准态（不显示 ▲▼ 与对比句）
    });
  }

  // 数据面板半模态内容：sheet builder 与宿主同渲染上下文，@Prop 随父组件刷新，
  // 无 CustomDialog 的 @Prop 断联坑（见 PostStatsDialog 头注释）。
  // 评分随帖传入（post.ratingAvg/ratingCount），stats 接口不含评分。
  @Builder
  statsSheetContent(): void {
    PostStatsDialog({
      stats: this.postStats,
      loading: this.statsLoading,
      error: this.statsError,
      ratingAvg: this.post?.ratingAvg ?? null,
      ratingCount: this.post?.ratingCount ?? 0,
      avgView: this.avgView,
      avgUp: this.avgUp,
      avgBookmark: this.avgBookmark,
      avgComment: this.avgComment,
      avgRating: this.avgRating,
      baselineCount: this.avgPostCount,
      fallbackClickCount: this.fallbackClickCount,
      fallbackClickRate: this.fallbackClickRate,
      onRetry: (): void => {
        this.loadPostStats(this.statsPostId);
        this.loadStatsBaseline();
      },
    })
  }

  // 拉取聚合数据（也供面板内「重试」复用，不重挂覆盖层）
  private loadPostStats(postId: number): void {
    this.statsLoading = true;
    this.statsError = '';
    getPostStats(postId).then((s: PostStats): void => {
      this.postStats = s;
      this.statsLoading = false;
      this.maybeLoadClickBaseline(s);
    }).catch((e: Error): void => {
      this.statsLoading = false;
      this.statsError = (e as Error).message;
    });
  }

  // 转化率基准兜底：新后端 stats 已带 authorBaseline 时直接用（不产生额外请求）；
  // 旧后端字段缺失时并发拉近 7 帖 stats 汇总 Σclick/Σexpose——转化率 ▲▼ 不依赖
  // 后端部署节奏（2026-11-23 用户反馈「流量转化还是没有▲▼」的后端未部署场景）。
  private maybeLoadClickBaseline(s: PostStats): void {
    this.fallbackClickCount = 0;
    this.fallbackClickRate = 0;
    if (s.authorBaseline !== null && s.authorBaseline !== undefined) {
      return;
    }
    const uid: number = getUserId();
    if (uid <= 0) {
      return;
    }
    listPosts({ author: uid, limit: 20, sort: 'latest' }).then((res: ListResult<Post>): void => {
      const others: Post[] = (res.list ?? [])
        .filter((p: Post): boolean => (p.id ?? 0) !== this.statsPostId)
        .slice(0, 7);
      if (others.length <= 0) {
        return;
      }
      const tasks: Promise<PostStats>[] = [];
      for (let i: number = 0; i < others.length; i++) {
        const pid: number = others[i].id ?? 0;
        if (pid > 0) {
          tasks.push(getPostStats(pid));
        }
      }
      Promise.all(tasks).then((arr: PostStats[]): void => {
        let expose: number = 0;
        let click: number = 0;
        for (let i: number = 0; i < arr.length; i++) {
          expose += arr[i].expose ?? 0;
          click += arr[i].click ?? 0;
        }
        this.fallbackClickCount = arr.length;
        this.fallbackClickRate = expose > 0 ? Math.round(click * 1000 / expose) / 10 : 0;
      }).catch((): void => {
        // 兜底失败：保持无基准态（不显示 ▲▼）
      });
    }).catch((): void => {
      // 同上
    });
  }

  // 提交帖子举报
  private async submitReport(reason: ReportReason, description: string): Promise<void> {
    // 优先用服务端已加载帖子的权威 id，兜底 URL 解析 id（pid）。
    // 从分享/落地/通知等特殊入口进入时 URL id 可能解析失败，服务器端校验会报"无效帖子ID"。
    const targetId: number = (typeof this.post?.id === 'number' && this.post.id > 0) ? this.post.id : this.pid;
    if (isNaN(targetId) || targetId <= 0) {
      this.reportModal.close();
      safeShowToast(this.getUIContext(), { message: '无效帖子ID' });
      return;
    }
    try {
      await reportPost(targetId, { reason, description: description || undefined });
      this.reportModal.close();
      safeShowToast(this.getUIContext(), { message: '举报已提交，我们会在48小时内处理' });
    } catch (e) {
      const msg: string = (e as Error).message;
      this.reportModal.close();
      safeShowToast(this.getUIContext(), { message: msg });
    }
  }

  // 打开评论举报弹窗
  private openCommentReport(commentId: number): void {
    this.commentReportId = commentId;
    const params: CommentReportDialogParams = new CommentReportDialogParams();
    params.onSubmit = (reason: ReportReason, description: string): void => {
      this.submitCommentReport(reason, description);
    };
    params.onClose = (): void => { this.commentReportModal.close(); };
    const content: ComponentContent<CommentReportDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(commentReportDialogBuilder), params);
    this.commentReportModal.openContent(this.getUIContext(), content, {
      onDismiss: (): void => {
        this.commentReportModal.close();
      },
    });
  }

  // 提交评论举报
  private async submitCommentReport(reason: ReportReason, description: string): Promise<void> {
    try {
      await reportComment(this.commentReportId, { reason, description: description || undefined });
      this.commentReportModal.close();
      safeShowToast(this.getUIContext(), { message: '举报已提交，我们会在48小时内处理' });
    } catch (e) {
      const msg: string = (e as Error).message;
      this.commentReportModal.close();
      safeShowToast(this.getUIContext(), { message: msg });
    }
  }

  // 仅「自己的、被举报处置下架」的帖子可申诉；status=0 还包含待审核，需用 reportCount 区分。
  private canAppealPost(): boolean {
    const p: PostWithComments | null = this.post;
    return p !== null && p.status === 0 && (p.reportCount ?? 0) > 0 && p.userId === getUserId();
  }

  // 提交帖子处置申诉；失败保留输入，便于修改理由后重试。
  private async submitPostAppeal(): Promise<void> {
    const targetId: number = (typeof this.post?.id === 'number' && this.post.id > 0) ? this.post.id : this.pid;
    const reason: string = this.appealReason.trim();
    if (!Number.isInteger(targetId) || targetId <= 0) {
      safeShowToast(this.getUIContext(), { message: '无效帖子ID' });
      return;
    }
    if (reason.length === 0 || reason.length > 500) {
      safeShowToast(this.getUIContext(), { message: '申诉理由须在 1–500 字之间' });
      return;
    }
    if (this.appealSubmitting) {
      return;
    }
    this.appealSubmitting = true;
    try {
      await createAppeal('post', targetId, reason);
      this.appealPanelVisible = false;
      this.appealReason = '';
      safeShowToast(this.getUIContext(), { message: '申诉已提交，复核后会通知你' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    } finally {
      this.appealSubmitting = false;
    }
  }

  // —— 评论输入 @提及 编辑辅助 ——
  // 文尾正在输入「@昵称」时显示候选（与发帖页/私信同策略：只看文本，不额外要求输入态）。
  // 此前这里有 `if (!this.commenting) return null` 守卫，但 commenting 全文件只在
  // onReplyComment（点「回复评论」）时置 true —— 直接在底部输入框聚焦打字时它仍是 false，
  // 于是候选永远不弹。改为只看文本：commentText 为空时 findActiveAtMention 自身返回 null，
  // 不需要额外的输入态守卫。
  private commentMentionMatch(): AtMentionMatch | null {
    return findActiveAtMention(this.commentText);
  }

  private commentMentionKeyword(): string {
    const m = this.commentMentionMatch();
    return m !== null ? m.keyword : '';
  }

  // 点选候选：回填「@昵称 」并记录精确 userId（随发送透传，后端按此发通知）
  private pickCommentMention(c: MentionCandidate): void {
    const m = this.commentMentionMatch();
    if (m === null) {
      return;
    }
    const nickname: string = c.nickname.trim();
    if (nickname.length === 0) {
      return;
    }
    const nextText: string = applyAtMention(this.commentText, m.atIndex, nickname);
    if (nextText.length > 2000) {
      safeShowToast(this.getUIContext(), { message: '评论最多 2000 字' });
      return;
    }
    this.commentText = nextText;
    let exists: boolean = false;
    for (const r of this.commentMentionRefs) {
      if (r.userId === c.id) {
        exists = true;
        break;
      }
    }
    if (!exists) {
      const next: MentionRef[] = this.commentMentionRefs.slice();
      next.push({ name: nickname, userId: c.id });
      this.commentMentionRefs = next;
    }
  }

  private clearCommentMentions(): void {
    this.commentMentionRefs = [];
  }

  async onSendComment(): Promise<void> {
    const text = this.commentText.trim();
    if (!text || !this.post || this.post.id === undefined) {
      return;
    }
    try {
      // 楼中楼：处于回复态（replyTargetId>0）时携带 parentId，回复后清除回复目标回到普通评论态
      const parentId: number | undefined = this.replyTargetId > 0 ? this.replyTargetId : undefined;
      const mentionRefs: MentionRef[] | undefined =
        this.commentMentionRefs.length > 0 ? this.commentMentionRefs : undefined;
      await createComment(this.post.id, { content: text, parentId: parentId, mentions: mentionRefs });
      this.commentText = '';
      this.commenting = false;
      this.replyTargetId = 0;
      this.replyTargetName = '';
      this.clearCommentMentions();
      await this.load();
    } catch (e) {
      // 透传后端错误 message（如"内容含敏感词，请修改后重试"）
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 楼中楼：点击评论下「回复」进入回复态（以目标评论为父评论）
  private onReplyComment(comment: Comment): void {
    const name: string = (comment.user?.nickname ?? '') || (comment.userId !== undefined ? String(comment.userId) : '');
    this.replyTargetId = comment.id ?? 0;
    this.replyTargetName = name;
    this.commenting = true;
  }

  // 取消回复态（返回普通评论输入）
  private onCancelReply(): void {
    this.replyTargetId = 0;
    this.replyTargetName = '';
    this.clearCommentMentions();
  }

  // 评论删除成功的父级同步：CommentList 只 splice 自己的 @Prop 深拷贝，若不同步 post，
  // 评论计数不减（互动栏/评论区头部与服务端不一致），且 post 被重赋值时已删行会复活。
  // 计数按「本次 UI 树中移除的条数」扣减：一级评论连带其可见 replies；服务端按实际
  // 删除条数扣减，差额（不可见的孙级/被隐藏回复）由下次 load() 以服务器为准校准。
  private onCommentDeleted(c: Comment): void {
    const post = this.post;
    if (!post || c.id === undefined) {
      return;
    }
    const id: number = c.id;
    const oldComments: Comment[] = post.comments ?? [];
    const nextComments: Comment[] = [];
    let removedCount: number = 0;
    for (const root of oldComments) {
      if (root.id === id) {
        removedCount += 1 + (root.replies?.length ?? 0);
        continue;
      }
      const replies: Comment[] | undefined = root.replies;
      if (replies !== undefined && replies.length > 0) {
        const idx: number = replies.findIndex((r: Comment): boolean => r.id === id);
        if (idx >= 0) {
          const nextReplies: Comment[] = replies.slice();
          nextReplies.splice(idx, 1);
          root.replies = nextReplies;
          removedCount += 1;
        }
      }
      nextComments.push(root);
    }
    // ArkUI V1 对 @State 对象「嵌套属性」直接赋值刷新不稳定（本项目点赞已改用
    // DetailInteractionState 顶层快照、跨组件用 likeStore，同理）。post.comments 仍需
    // 同步写回（防止父级重渲染时已删行复活），显示计数则走顶层替换的 commentCount
    // 快照触发重渲染——否则评论行已消失但「评论 N」计数不变。
    const nextCount: number = Math.max(0, (post.commentCount ?? 0) - removedCount);
    post.comments = nextComments;
    post.commentCount = nextCount;
    this.commentCount = nextCount;
  }

  // 详情页「分层进入」转场：媒体区先到（无延迟的缩放淡入），标题/正文/评论区按
  // delay 错峰进入（共享动势 + 错峰）。仅动 transform/opacity，不参与布局属性动画。
  // duration 从 320ms 缩短到 280ms，translate 从 10px 减到 6px，让各层入场更紧凑轻盈。
  private animLayerEnter(delay: number): TransitionEffect {
    // 一镜到底（navMode）：真内容是「长镜头」的落点，它自己再滑一下就会被看成"跳一下"，
    // 因此只保留透明度、去掉 6vp 位移与错峰。router 入口无长镜头，保留完整入场动势。
    if (this.navMode) {
      return TransitionEffect.OPACITY
        .animation({ duration: 200, curve: MotionCurves.decelerate, delay: delay });
    }
    return TransitionEffect.OPACITY
      .animation({ duration: 280, curve: MotionCurves.decelerate, delay: delay })
      .combine(TransitionEffect.translate({ y: 6 })
        .animation({ duration: 280, curve: MotionCurves.decelerate, delay: delay }));
  }

  // 详情页媒体区：以缩放起步（与列表卡片视觉动量一致的共享动势），无延迟先到
  // duration 从 320ms 缩短到 280ms，让媒体区更快就位。
  private animMediaEnter(): TransitionEffect {
    return TransitionEffect.OPACITY
      .animation({ duration: 280, curve: MotionCurves.decelerate })
      .combine(TransitionEffect.scale({ x: MotionTokens.enterScale, y: MotionTokens.enterScale })
        .animation({ duration: 280, curve: MotionCurves.decelerate }));
  }

  private mediaEnterTransition(): TransitionEffect {
    // 一镜到底由目的地页整体变形负责媒体动势，详情媒体本身不能再缩放一次。
    if (this.navMode) {
      return TransitionEffect.OPACITY.animation({ duration: 1, curve: MotionCurves.linear });
    }
    return this.animMediaEnter();
  }

  // 视频媒体框比例：飞行段用「飞行目标框」比例（与截图落点一致）；
  // 首帧就绪（mediaReady，随 markHeroReady 的 animateTo 一起）后过渡到阅读比例 /
  // 视频真实比例 —— 视频不接管轮播的 initialAspect，这里显式分阶段。
  // 末项是 router 入口（他人主页/消息，无 intent）唯一的取值来源，必须过同一道竖长钳制：
  // videoAspectRatio 下限是 0.45，不钳则 9:16 视频在详情里就是 9:16 高框。
  private videoBoxAspect(): number {
    const phaseAspect: number = this.mediaReady ? this.readingAspect() : this.flightAspect();
    const source: number = phaseAspect > 0 ? phaseAspect : this.videoAspectRatio;
    return Math.max(source, LayoutTokens.cardMediaAspectRatio);
  }

  // 媒体进入：仅透明度淡入（无缩放），避免加载完成切媒体时"缩一下"。
  @Builder
  videoFace(): void {
    Column() {
      VideoPlayer({
        src: this.videoUrl,
        poster: this.videoCover,
        // 视频帖点击媒体区/播放按钮 → 独立播放器页（不再内联播放暂停、不再页内浮层）
        onOpen: (): void => { this.openPlayerPage(); },
        // 关键接线：视频帖此前没有任何「媒体可显示」信号，hero 只能等 900ms 兜底计时器
        // （计时器还在 getPost 返回之后才起算）→ 进详情后媒体位空白约 1 秒。
        // 现在封面解码完成 / 视频首帧就绪 / 出错任一发生即放行（VideoPlayer 内已做只发一次；
        // markHeroReady 自身幂等；转场侧的截图交接有 MIN 300ms 下限保护，早调用不会抢跳）。
        onReady: (): void => { this.markHeroReady(); },
      })
    }
    .width('100%')
    .aspectRatio(this.videoBoxAspect())
    .backgroundColor(Color.Black)
    .borderRadius(12)
    .clip(true)
    .transition(this.mediaEnterTransition())
  }

  @Builder
  carouselFace(): void {
    DetailMediaCarousel({
      images: this.images,
      activeIndex: $activeImageIndex,
      // 飞行段锁「飞行目标框」比例（截图落点严丝合缝）；
      // 首图就绪后轮播自己平滑切到 readingAspect（竖图不被压横）
      initialAspect: this.flightAspect(),
      readingAspect: this.readingAspect(),
      onFirstReady: (): void => { this.markHeroReady(); },
      onOpenImage: (url: string): void => { this.viewingImage = url; },
    })
      .transition(this.mediaEnterTransition())
  }

  @Builder
  mediaSlot(): void {
    if (this.videoUrl.length > 0) {
      this.videoFace()
    } else if (this.images.length > 0) {
      this.carouselFace()
    }
  }

  // 长按结构化内容菜单浮层：共享 PointerMenu（全屏透明遮罩点击关闭 + 按压点上方定位 + 进场动效）。
  // 遮罩 zIndex 2 盖过底部互动栏（zIndex 1）：菜单打开时点互动栏先关菜单，不误触发点赞/评论
  @Builder
  private contentActionSheet(): void {
    PointerMenu({
      entries: this.contentMenuEntries(),
      pressX: this.pressGx,
      pressY: this.pressGy,
      areaX: this.contentAreaGlobalX,
      areaY: this.contentAreaGlobalY,
      areaWidth: this.contentAreaWidth,
      areaHeight: this.contentAreaHeight,
      placement: 'above',
      overlayZ: 2,
      onClose: (): void => { this.closeContentMenu(); },
    })
  }

  // 帖子在废纸篓中（软删标记非空）→ 作者菜单给的选项集不同
  private postInTrash(): boolean {
    return (this.post?.deletedAt ?? '').length > 0;
  }

  // 操作菜单已改用官方 Menu（挂在标题栏「更多」按钮上，见 postActionsMenu）——
  // 原先自绘的居中面板（遮罩 + SpringPanel + postActionRow）整体下线，
  // 遮罩/定位/返回拦截一并交回系统 Menu 处理。

  // 一镜到底（navMode）下 hero 的可见性：真媒体首帧就绪前**保持透明**，
  // 让下层的卡片截图透出来顶住媒体位。若直接显示，轮播图自带的 sunken 灰底会盖住截图，
  // 观感就是「卡片图 → 灰块 → 照片」闪一下（本轮修的跳动主因）。
  // 走 router 入口（非 navMode）没有截图层，必须立即显示。
  private heroVisible(): boolean {
    return !this.navMode || this.mediaReady;
  }

  private heroOpacity(): number {
    return this.heroVisible() ? 1 : 0;
  }

  // 真媒体首帧就绪（轮播 onFirstReady / 兜底超时）：淡入真媒体并通知目的地页淡出卡片截图。
  private markHeroReady(): void {
    if (this.heroReadyFired) {
      return;
    }
    this.heroReadyFired = true;
    this.getUIContext().animateTo(
      { duration: 180, curve: MotionCurves.decelerate },
      (): void => { this.mediaReady = true; });
    if (this.onHeroReady !== undefined) {
      this.onHeroReady();
    }
  }

  // 详情接口还在加载时，先用卡片意图绘制同尺寸的标题/媒体锚点。
  // 这样「一镜到底」在转场开始那一刻就有可量的对应节点（否则量不到 → 动画不出现），
  // 也不会先闪一下 LoadingProgress；真实内容返回后复用相同布局，媒体帧不会跳位。
  @Builder
  transitionLoadingShell(): void {
    if (this.intent !== null && this.flightAspect() > 0) {
      // ⚠️ 壳必须与真实正文列**同宽、同顶**，两处缺一不可：
      // ① 顶部让位同式（16 + 状态栏 + 56 标题行）。原先只写 .padding(16)，壳整体高
      //    95.04vp（实测壳 hero y=152.32 vs 真实 274.88）。
      // ② header 也得关进左栏宽度内。真实 header 在左栏（386.6vp）里这句标题折两行
      //    （实测 174px），壳若按整页宽铺（707.2vp）同一句标题只占一行（87px，且右端
      //    溢出到 x=1232 > 栏沿 1208），差出的 87px 正是余下那 27.84vp 偏上量。
      //    所以右侧要撑出与右栏等宽的空洞包住**整列**，而不是只把占位塞进 Row。
      Row() {
        Column({ space: 16 }) {
          DetailPostHeader({
            title: this.intent.title,
            genreLabel: genreMeta(this.intent.genre as Genre).label,
            genreIcon: genreMeta(this.intent.genre as Genre).iconRes,
            tags: this.intent.tags,
            authorName: this.intent.authorName,
            authorAvatar: this.intent.authorAvatar,
            createdAt: this.intent.createdAt,
            onOpenAuthor: (): void => {},
          })
          // 这个盒子只承担一个职责：给一镜到底提供**可量的「对应节点」**
          // （转场开始那一刻就要量它的宽高与位置，量不到动画整体不出现）。
          // 因此它必须与真实 hero 同比例（飞行目标框比例 flightAspect），但**不能画任何东西**：
          // 卡片截图位于内容层**之下**，这里一旦有底色就会把截图盖住
          // （观感变成「卡片图 → 灰块 → 照片」）；不加 opacity 也免得赌
          // 「完全透明是否被渲染层裁掉」这种实现细节——空盒子照样能量。
          // id 用独立的 DETAIL_HERO_SHELL_ID：与真实 hero 不同名（防 duplicate id）。
          Stack()
            .width('100%')
            .aspectRatio(this.flightAspect())
            .id(DETAIL_HERO_SHELL_ID)
        }
        .layoutWeight(1)
        .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 16 + this.detailListInset(), bottom: 16 })
        if (this.isWidePane) {
          Column()
            .width(this.commentPaneWidthVp() + DETAIL_SPLIT_DIVIDER_VP)
        }
      }
      .width('100%')
    } else {
      Column() {
        LoadingProgress().width(28).height(28)
        Text('加载中…')
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
          .margin({ top: 10 })
      }
      .layoutWeight(1)
      .width('100%')
      .justifyContent(FlexAlign.Center)
    }
  }

  // 页面进入转场：模态/Navigation 壳由外层负责；普通 router 入口保留轻量进入动画。
  private pageEnterTransition(): TransitionEffect {
    const i: PostDetailIntent | null = this.intent;
    if (i !== null) {
      return buildFadePageTransition()
        .combine(TransitionEffect.scale({ x: 0.985, y: 0.985 })
          .animation({ duration: 280, curve: MotionCurves.decelerate }));
    }
    return buildPageTransition();
  }

  // Navigation 壳：不叠加页面级转场（无动画直切；NavDestination 系统转场已在跳转侧关闭）
  private navNoopTransition(): TransitionEffect {
    return TransitionEffect.OPACITY
      .animation({ duration: 1, curve: MotionCurves.linear });
  }

  // 顶栏迁入标题栏后的栏高：状态栏 + 上间距(sm) + 44 触控行 + 下间距(xs)。
  // 与 detailTitleBar 的行内边距严格同源；内容固定（图标按钮，无折行/媒体等不定因素），
  // 按教程 Step 3「固定内容用 token 表达式直算」，无需 onAreaChange 实测回写。
  // HdsNavigation 标题栏配置（草稿箱模板 + 消息页模糊配方）：
  // MINI + 官方返回键 backIcon（action 槽接 navigateBack，不换成栈默认 pop）+ content.menu 动作行
  //（分享/更多官方圆钮，与返回键共享栏级 systemMaterialEffect(IMMERSIVE+EXQUISITE) 玻璃珠）
  // + IMMERSIVE_GRADIENT_BLUR + 栏级 EXQUISITE 材质（栏级材质会盖掉普通 GRADIENT_BLUR 的透过
  // 模糊，共存必须 IMMERSIVE 变体 + 动态 blurRadius——基准 §36）+ 穿底（safeArea:false）。
  // menuStyle 只写 originalStyle：与返回键 backIconStyle 同策略——originalStyle 只管 scroll
  // 特效生效之前，接管后读 HDS 默认（深色画布上图标翻白），三钮滚动后同观感。
  private detailTitleBarOptions(): HdsNavigationTitleBarOptions {
    // 栏样式走玻璃三件套共享入口；定制=滚动后常驻模糊门控（detailBarScrolled）+ menuStyle
    // 官方圆钮钮色（与返回键 backIconStyle 同策略，两态同值 primary）。
    const style: TitleBarStyleOptions = buildGlassTitleBarStyle({
      scrolledBlur: (): boolean => this.detailBarScrolled,
      menuIconColor: ColorTokens.primary,
    });
    const backIcon: HdsNavigationBackButtonItemOptions = buildGlassBackIcon((): void => {
      this.navigateBack();
    });
    // 分享/更多官方圆钮（content.menu）：与返回键同为官方圆钮、同出栏级玻璃珠。
    // SDK 类型：MenuItemOptions = BadgeIconOptions { content?: IconOptions }——icon/label/action 嵌在 content 里。
    // 「更多」action 走 showMoreActions()（openMenu 系统 Menu，见 moreActionEntries/moreMenuBuilder）。
    const shareItem: HdsNavigationMenuItemOptions = {
      content: {
        // 形态变化：share → arrowshape_turn_up_right_fill（C-ICON-MORPH@1 share 配对）。
        // 持久两态（design §5.1）：点击即 morph 置第二形态并保持，animActive 只开 420ms 正向窗口；
        // 分享面板关闭（shareController.onDidDisappear）才反向复位。
        icon: new SymbolGlyphModifier(
          this.detailShareMorph ? resolveActionIconMorph('share') : resolveActionIcon('share'))
          .fontSize(24).fontColor([ColorTokens.primary])
          .symbolEffect(new ReplaceSymbolEffect(), this.detailShareAnimActive),
        label: '分享',
        action: (): void => {
          // 防连点：面板打开期间不再重复触发
          if (this.detailShareTapLocked) {
            return;
          }
          this.detailShareTapLocked = true;
          this.startDetailShareMorph();
          this.detailShareNavTimer = setTimeout((): void => {
            this.onShare();
          }, 260);
        },
      } as HdsNavigationIconOptions,
    };
    const moreItem: HdsNavigationMenuItemOptions = {
      content: {
        // 形态变化：more → more_fill（C-ICON-MORPH@1 more 配对）
        // 持久两态：点击即 morph 置第二形态并保持，animActive 只开 420ms 正向窗口；
        // 系统菜单关闭（MenuOptions.onDidDisappear）才反向复位。
        icon: new SymbolGlyphModifier(
          this.detailMoreMorph ? resolveActionIconMorph('more') : resolveActionIcon('more'))
          .fontSize(24).fontColor([ColorTokens.primary])
          .symbolEffect(new ReplaceSymbolEffect(), this.detailMoreAnimActive),
        label: '更多操作',
        action: (): void => {
          if (this.detailMoreTapLocked) {
            return;
          }
          this.detailMoreTapLocked = true;
          this.startDetailMoreMorph();
          this.detailMoreNavTimer = setTimeout((): void => {
            this.showMoreActions();
          }, 260);
        },
      } as HdsNavigationIconOptions,
    };
    const content: TitleBarContentOptions = {
      menu: { value: [shareItem, moreItem] } as HdsNavigationMenuContentOptions,
      backIcon: backIcon,
    };
    return {
      content: content,
      style: style,
      avoidLayoutSafeArea: true,
      // 穿底前提（基准 §7.6.9）：内容从窗口原点起算，让位由滚动内容顶部 inset 承担
      enableComponentSafeArea: false,
    };
  }

  // 标题栏动作钮（分享/更多）已迁官方 content.menu 圆钮（与返回键同规格 40vp、同出栏级玻璃珠），
  // 自绘 detailTitleActionButton/detailTitleRow/TITLE_ACTION 常量随迁移下线。此前「更多」的
  // bindMenu 挂在 stackBuilder（StackCustomNode 非标准树节点）内失效——点击无反应（真机实测），
  // 迁 content.menu + openMenu 后修复。
  // ── 宽屏左右分栏（官方 SideBarContainer）── 三段式装配：正文列 / 评论流 / 评论右栏
  // build() 里 `else if (this.post)` 的类型收窄不会带进独立 @Builder，故正文值统一走这个
  // 非空读口 —— 三个 builder 只在 post 非空的分支里被调用，渲染期取不到 null。
  private dp(): PostWithComments {
    return this.post as PostWithComments;
  }

  // 评论区（窄屏挂在正文 Scroll 内、宽屏挂在右栏 Scroll 内，两处共用同一份，不复制 JSX）
  @Builder
  detailCommentsFlow() {
    DetailCommentsSection({
      comments: this.dp().comments ?? [],
      commentCount: this.commentCount,
      highlightCommentId: this.highlightCommentId,
      postAuthorId: this.authorId() ?? 0,
      navMode: this.navMode,
      onReportComment: (commentId: number): void => { this.openCommentReport(commentId); },
      onReplyComment: (comment: Comment): void => { this.onReplyComment(comment); },
      onDeletedComment: (comment: Comment): void => { this.onCommentDeleted(comment); },
    })
      .transition(this.animLayerEnter(180))
  }

  // 正文列（含待审核横幅/标题/媒体+正文）。窄屏时后面接评论流，宽屏时评论搬去右栏。
  @Builder
  detailBodyScroll() {
    Scroll(this.detailScroller) {
      Column({ space: 16 }) {
        // status=0 横幅（作者可见）：待审核只提示；被举报处置下架则额外给申诉入口
        if (this.dp().status === 0 && this.dp().userId === getUserId()) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text(this.canAppealPost() ? '该帖子已被处置，仅你自己可见' : '该帖子正在审核中，仅你自己可见')
                .fontSize(13).fontFamily($r('app.string.font_family'))
                .fontColor('#FF9500')
                .layoutWeight(1)
              if (this.canAppealPost()) {
                Text(this.appealPanelVisible ? '收起' : '申诉')
                  .fontSize(13).fontFamily($r('app.string.font_family'))
                  .fontColor(ColorTokens.brand)
                  .onClick(() => { this.appealPanelVisible = !this.appealPanelVisible; })
              }
            }
            .width('100%')
            if (this.canAppealPost() && this.appealPanelVisible) {
              Column({ space: 8 }) {
                TextInput({ text: this.appealReason, placeholder: '请说明申诉理由（1-500字）' })
                  .width('100%')
                  .height(40)
                  .fontSize(13).fontFamily($r('app.string.font_family'))
                  .fontColor(ColorTokens.primary)
                  .placeholderColor(ColorTokens.tertiary)
                  .backgroundColor(ColorTokens.elevated)
                  .borderRadius(RadiusTokens.sm)
                  .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm })
                  .maxLength(500)
                  .onChange((value: string): void => { this.appealReason = value; })
                Button(this.appealSubmitting ? '提交中…' : '提交申诉')
                  .width('100%')
                  .height(40)
                  .fontSize(14)
                  .enabled(!this.appealSubmitting)
                  .onClick(() => { this.submitPostAppeal(); })
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .backgroundColor($r('app.color.warning_surface'))
          .borderRadius(8)
        }

        DetailPostHeader({
          title: this.dp().title ?? '',
          genreLabel: genreMeta(this.dp().genre).label,
          genreIcon: genreMeta(this.dp().genre).iconRes,
          tags: this.dp().tags ?? [],
          authorName: this.authorName(),
          authorAvatar: this.authorAvatar(),
          createdAt: this.dp().createdAt,
          postId: this.dp().id ?? 0,
          ratingAvg: this.ratingAvg,
          ratingCount: this.ratingCount,
          myRating: this.myRating,
          onRatingUpdated: (avg: number, count: number, my: number): void => {
            this.ratingAvg = avg;
            this.ratingCount = count;
            this.myRating = my;
          },
          onExpandRequest: (): boolean => {
            const user = getCurrentUser();
            if (user !== null && getToken() !== '') {
              return true;
            }
            ensureLogin();
            return false;
          },
          onOpenAuthor: (): void => { this.openAuthorProfile(); },
        })
          .transition(this.animLayerEnter(80))

        // 媒体+正文编为一组（组内间距 8）：图/视频紧贴正文。
        // 不用负 margin——Column({ space }) 对负 margin 不生效（实测间距无变化）；
        // 组外与 标题/评论区 之间仍是父容器的 16，两层间距互不干扰。
        Column({ space: 8 }) {
          // 媒体区（视频/轮播）：真实媒体直接展示。这个 id 是「一镜到底的对应节点」——
          // 目的地页把它缩放/挪移到卡片帧，因此加载壳里的占位必须挂同一个 id。
          Stack() {
            this.mediaSlot()
          }
          .width('100%')
          .id(DETAIL_HERO_ID)
          .opacity(this.heroOpacity())

          DetailPostContent({
            navMode: this.navMode,
            pairs: this.fields,
            structuredDocument: this.dp().structuredDocument ?? null,
            genre: this.dp().genre ?? '',
            content: this.dp().content ?? '',
            coverOnlyTextPoster: this.dp().structuredData?.coverOnlyTextPoster ?? false,
            planA: this.planTextOf('方案A'),
            planB: this.planTextOf('方案B'),
            votePostId: this.dp().id ?? 0,
            mentions: this.dp().mentions ?? [],
            onVote: (choice: string): void => { this.onDebateVote(choice); },
            // 长按结构化卡片弹「复制正文」菜单（正文 Text 自带系统文本选择，见组件内说明）
            onLongPressContent: (event: GestureEvent): void => { this.openContentMenu(event); },
            // 收起正文 → 锚定滚动回正文顶部（结构化信息流起点），见 anchorScrollToBodyTop
            onBodyCollapsed: (): void => { this.anchorScrollToBodyTop(); },
          })
            // 收起锚定的测量目标：结构化信息流顶部节点（正文列窄/宽屏共用）
            .id(DETAIL_BODY_TOP_ID)
            .transition(this.animLayerEnter(120))
        }

        // 窄屏：评论接在正文之后，与正文共用这一条滚动容器（连续单列语义一字不改）。
        if (!this.isWidePane) {
          this.detailCommentsFlow()
        }

        // 真实滚动内容占位，末尾评论可完整滑出悬浮互动栏下方。
        Blank()
          .width('100%')
          .height(barBottomReserve())
      }
      .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 16 + this.detailListInset(), bottom: 16 })
      .width('100%')
      // 宽屏限宽居中：折叠展开/平板上正文列不再拉满全宽（通用对齐默认水平居中）
      .constraintSize({ maxWidth: LayoutTokens.contentMaxWidth })
    }
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .width('100%')
    .height('100%')
    .id(DETAIL_CONTENT_SCROLL_ID)
    // 模糊出图开关：绝对偏移驱动（增量正负会被回弹负帧打灭——基准 §36 同款修复）；
    // 滚回顶部时触发系统栏内容色补设（HDS 回写竞速，见 utils/systemBar.ets）
    .onDidScroll((): void => { this.syncBarScrolled(); })
    .onScrollStop((): void => { this.syncBarScrolled(); })
    // 滚动条关闭（全站滚动视口同款惯例，BarState.Auto 默认滚动时显示影响观感）
    .scrollBar(BarState.Off)
  }

  // 宽屏右栏：SideBarContainer 的第一个子组件（侧边栏，靠 End 落到右侧）= 独立滚动的评论区
  @Builder
  detailCommentPane() {
    Scroll(this.commentScroller) {
      Column({ space: 16 }) {
        this.detailCommentsFlow()
        Blank()
          .width('100%')
          .height(barBottomReserve())
      }
      .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 16 + this.detailListInset(), bottom: 16 })
      .width('100%')
    }
    // SideBarContainer 给侧边栏画了自带底（实测 #F3F3F3，与页面 canvas #FFF 不同色）。
    // 底色必须压在 Scroll 上而不是内层 Column 上 —— 评论不满一屏时 Column 到底就是视口，
    // 露出来的那段是 Scroll 自己的高度（实测右栏底部一块灰底，2026-10-30 Mate X7）。
    .backgroundColor(ColorTokens.canvas)
    // Scroll 默认把不满视口的子节点**垂直居中**：正文列永远超长看不出来，右栏只有两条评论时
    // 顶出来就是 100vp 空洞（Mate X7 实测子节点落在 140.5vp 而非视口顶 + 内边距处）。
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .id(DETAIL_COMMENT_SCROLL_ID)
  }

  build() {
    Stack() {
      HdsNavigation() {
        Column() {
          this.detailBody()
        }
        .width('100%')
        .height('100%')
      }
      .titleMode(HdsNavigationTitleMode.MINI)
      .titleBar(this.detailTitleBarOptions())
      // 默认 Auto 在展开宽度切 Split，navBar 列被压成 240vp、右栏常驻预留 → 整页挤在左侧。
      .mode(NavigationMode.Stack)
      // 滚动源绑定：IMMERSIVE_GRADIENT_BLUR 的滚动特效与内容穿栏都由它驱动（§7.6.12）
      .bindToScrollable([this.detailScroller])
      .width('100%')
      .height('100%')
      // 一镜到底飞行/材质圆溢出各行边界，链路不留 clip
      .clip(false)

      // 「更多」系统 Menu 弹出锚点：与标题栏「更多」官方圆钮同位（右上、MINI 栏区内）。
      // openMenu 的 target 必须是真实组件 id，而 content.menu 圆钮是 HDS 内部渲染无 id——
      // 补一个不响应事件的透明锚点供菜单定位。position+markAnchor 贴右上：右缘让出 12vp
      //（HDS 圆钮栏内右边距量级）、y=statusBarHeight+8（MINI 栏 56vp、圆钮 40vp 垂直居中）。
      Row()
        .id(DETAIL_MORE_ANCHOR_ID)
        .width(40)
        .height(40)
        .hitTestBehavior(HitTestMode.None)
        .position({ x: '100%', y: this.statusBarHeight + 8 })
        .markAnchor({ x: 52, y: 0 })

      // —— 全屏覆盖层（if 分支渲染）：必须盖过标题栏与状态栏 ——
      // STANDARD 标题栏为占位式，Navigation 内容区从栏下开始：覆盖层若留在内容区会被压到
      // 栏下、盖不住顶栏（且顶栏返回键会在看图时绕过覆盖层返回拦截），故全部迁到 Navigation
      // 之外作为 Stack 兄弟节点（叠放，不挤占布局）。根容器的状态栏避让已移交标题栏
      // （避让只此一处）→ 覆盖层内容自行补回状态栏下移量，保持与迁移前一致的内容落点
      // （数据面板为居中卡片，无需补偿）。

      // 分享卡图全屏预览（无系统依赖，可截图/复制链接带走）
      if (this.shareCardPreview !== null) {
        Stack({ alignContent: Alignment.TopEnd }) {
          Column() {
            Text('分享卡片 · 生成好了')
              .fontSize(16).fontFamily($r('app.string.font_family'))
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
              .margin({ top: 8 })
            Text('把它发给朋友：复制链接到微信，或截图保存这张卡片')
              .fontSize(12).fontFamily($r('app.string.font_family'))
              .fontColor('rgba(255,255,255,0.7)')
              .margin({ top: 6 })
            Image(this.shareCardPreview)
              .width('88%')
              .aspectRatio(3 / 4)
              .objectFit(ImageFit.Contain)
              .borderRadius(12)
              .margin({ top: 12 })
            Row({ space: 12 }) {
              Button('关闭')
                .layoutWeight(1)
                .backgroundColor('rgba(255,255,255,0.14)')
                .fontColor(Color.White)
                .onClick(() => { this.closeShareCardPreview(); })
              Button('复制链接')
                .layoutWeight(1)
                .backgroundColor('#34C759')
                .fontColor(Color.White)
                .onClick(() => {
                  if (this.post?.id !== undefined) {
                    copyToClipboard(buildPostShareUrl(this.post.id));
                    safeShowToast(this.getUIContext(), { message: '链接已复制，去微信粘贴即可自动显示卡片' });
                  }
                })
            }
            .width('88%')
            .margin({ top: 16, bottom: 32 })
          }
          // 整组内容（标题+卡图+按钮）在预览层内垂直居中：卡图 88% 宽在竖屏上只占一半高度，
          // 顶对齐会让下方留出一大块空（右上角 X 由 Stack 的 TopEnd 单独定位，不受影响）
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 24, bottom: 24 })

          Text('X')
            .fontSize(18).fontFamily($r('app.string.font_family'))
            .fontColor(Color.White)
            .width(40).height(40)
            .textAlign(TextAlign.Center)
            .margin({ top: 20, right: 12 })
            .onClick(() => { this.closeShareCardPreview(); })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#E8000000')
        .padding({ top: this.statusBarHeight })
        .zIndex(200)
      }

      // 全屏图片查看器：支持双击/双指缩放、拖动平移、单击或按钮关闭。
      // 外层补状态栏 padding：关闭按钮 position(top:16) 的落点与迁移前一致（避让已由
      // 标题栏接管，组件内不再自带该偏移）。
      if (this.viewingImage.length > 0) {
        ImageViewer({
          url: this.viewingImage,
          onClose: (): void => { this.viewingImage = ''; },
        })
          .padding({ top: this.statusBarHeight })
      }

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    // Navigation 壳和 bindContentCover 模态都由外层的明确转场状态机负责，
    // 页面本身不再叠加 fade/scale，避免与封面飞行产生双重动效。
    .transition(this.navMode ? this.navNoopTransition() : this.pageEnterTransition())
    // 帖子数据面板（作者侧）：系统半模态（2026-11-23 从自绘覆盖层迁入）——遮罩/系统关闭钮/
    // 下滑拖拽/进出场全部系统承担；detents 单档 FIT_CONTENT（数据区高度固定）。
    // 材质沿用全站半模态配方：API ≥ 26 沉浸玻璃、低版本回退 canvas 实色。
    .bindSheet($$this.statsPanelShow, this.statsSheetContent(), {
      detents: [SheetSize.FIT_CONTENT],
      systemMaterial: getSheetImmersiveMaterial(),
      blurStyle: isSystemMaterialActive() ? BlurStyle.NONE : BlurStyle.COMPONENT_THICK,
      backgroundColor: isSystemMaterialActive() ? undefined : ColorTokens.canvas,
      showClose: true,
      dragBar: true,
    })
  }

  // 详情主体（加载壳 / 错误 / 帖子内容）：原 build 根 Column 的三分支原样平移进
  // Navigation 内容区（仅换壳，内部结构零改动）。状态栏避让已移交标题栏，
  // 内容区不再持有 padding({ top: statusBarHeight })。
  @Builder
  detailBody(): void {
    if (this.loading) {
      this.transitionLoadingShell()
    } else if (this.error) {
      Column() {
        Text(this.error)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.callout.weight)
          .lineHeight(TypeTokens.callout.lineHeight)
          .fontColor(ColorTokens.secondary)
        Button('重试')
          .margin({ top: 16 })
          .onClick(() => this.load())
      }
      .layoutWeight(1)
      .width('100%')
      .justifyContent(FlexAlign.Center)
    } else if (this.post) {
      Stack({ alignContent: Alignment.Bottom }) {
        if (this.isWidePane) {
          // 官方「分栏布局」里，图文详情+评论区被点名归入**侧边栏**那一类（侧边栏不控制
          // 内容区路由），不是单/双栏那一类（Navigation 分栏的右栏是可被返回手势 pop 的
          // NavDestination，评论不该是一级可返回页）。故用 SideBarContainer。
          // 约定：第一个子组件=侧边栏（sideBarPosition End → 落在右侧）=评论区；第二个=内容区=正文。
          SideBarContainer(SideBarContainerType.Embed) {
            this.detailCommentPane()
            this.detailBodyScroll()
          }
          .sideBarPosition(SideBarPosition.End)
          .sideBarWidth(this.commentPaneWidthVp())
          .minSideBarWidth(300)
          .maxSideBarWidth(460)
          .showSideBar(true)
          .showControlButton(false)
          .divider({ strokeWidth: DETAIL_SPLIT_DIVIDER_VP, color: ColorTokens.separator })
          .width('100%')
          .height('100%')
        } else {
          this.detailBodyScroll()
        }

        // @提及候选 + 底部互动栏：评论输入态下输入「@昵称」时在栏上方弹候选，点选回填精确 userId
        Column() {
          if (this.commentMentionMatch() !== null) {
            Column() {
              AtMentionSuggest({
                keyword: this.commentMentionKeyword(),
                onPick: (c: MentionCandidate): void => { this.pickCommentMention(c); },
              })
                .width('100%')
            }
            .width('100%')
            .padding({ left: 12, right: 12, bottom: 8 })
          }
          DetailActionBar({
            commenting: $commenting,
            commentText: $commentText,
            upCount: this.interaction.upCount,
            bookmarkCount: this.interaction.bookmarkCount,
            uped: this.interaction.uped,
            bookmarked: this.interaction.bookmarked,
            upPending: this.upPending,
            bookmarkPending: this.bookmarkPending,
            upFeedbackVersion: this.upFeedbackVersion,
            bookmarkFeedbackVersion: this.bookmarkFeedbackVersion,
            onUp: (): void => { this.onUp(); },
            onBookmark: (): void => { this.onBookmark(); },
            onSendComment: (): void => { this.onSendComment(); },
            replyName: this.replyTargetName,
            onCancelReply: (): void => { this.onCancelReply(); },
          })
            .transition(this.animLayerEnter(80))
        }
        .width('100%')
        .zIndex(1)

        // 长按结构化内容菜单浮层：置于 Stack 最上层，遮罩点击关闭
        if (this.contentMenuVisible) {
          this.contentActionSheet()
        }
      }
      .layoutWeight(1)
      .width('100%')
      // 采集内容区全局原点与尺寸：长按菜单按压点定位的坐标换算与边界钳制依赖它
      .onAreaChange((_old: Area, area: Area): void => {
        this.contentAreaGlobalX = area.globalPosition.x as number;
        this.contentAreaGlobalY = area.globalPosition.y as number;
        this.contentAreaWidth = area.width as number;
        this.contentAreaHeight = area.height as number;
      })
    }
  }
}
