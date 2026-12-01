// 帖子关键词搜索结果页：顶栏(官方返回键玻璃珠+原生搜索框+官方菜单圆钮+排序分段行)
// + 首页同款双列卡片列表 + 三态(加载/空/失败)。
// 数据来源：searchPosts（services/api.ets，复用 /v1/posts 端点）
// 列表与废纸篓 / 草稿箱共用 ManagedPostFeed —— 双列布局、卡片样式、入场错峰过渡同一出处
//
// 顶栏已迁 HdsNavigation（配方见基准 §7.6.31）：返回键走官方 backIcon、提交钮走官方
// content.menu，栏接沉浸光感材质；两行结构映射成 stackBuilder（工具栏）+ bottomBuilder
// （排序分段行），结果计数搬进列表表头（header 槽）随列表滚动。

import { Post } from '../models/types';
import { searchPosts, trackPostEvent, aiSearchRescue, AiSearchRescueResult } from '../services/api';
import { ManagedPostFeed } from '../components/ManagedPostFeed';
import { openPostDetail, takeSearchKeyword } from '../utils/nav';
import { safeShowToast } from '../utils/toast';
import { buildPageTransition } from '../utils/styles';
// 空态图标改走 EmptyState.iconSymbol（SymbolGlyph 通道），不再经 resolveActionIcon 的 Image 通道
import { buildPageTitleBarOptions, HDS_BACK_SLOT_END_VP, HDS_MENU_SLOT_END_VP, HDS_MINI_BAR_ROW_VP } from '../design/components/HdsGlassBackSurface';
import { GRID_GAP } from '../utils/cardTokens';
import { EmptyState } from '../design/components/EmptyState';
import { ImmersiveSegmentBar, SegmentedItem } from '../design/components/ImmersiveSegmentBar';
import { TitleBarThickMaterialModifier } from '../utils/immersiveMaterial';
import { Skeleton } from '../design/motion/Skeleton';
import { ColorTokens } from '../design/tokens/color';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { fixedThemeBarStyle } from '../utils/systemBar';
import type {
  HdsNavigationTitleBarOptions,
  HdsNavigationMenuItemOptions,
  HdsNavigationIconOptions,
} from '@kit.UIDesignKit';

// 搜索框 / 搜索按钮的标准控件高度：与搜索探索页（SearchPanel）完全一致
const SEARCH_FIELD_HEIGHT: number = 40;
// 官方返回键占 16~56vp（40vp 圆 + 16vp 左内缩）；stackBuilder 那行是全宽的且 z 序在返回键之上，
// 不留开就会吃掉它的点击（基准 §7.6.31 / 防漂移第 31 条）
// bottomBuilder 分段行高 = 官方分段栏本体 + 材质投影净空 + 行底留白
//（投影净空必须给足，否则材质落影被行裁成一条硬边灰带，见 immersiveMaterial.ets 顶部注释）
// 自绘分段栏行高：上 xs 呼吸位 + 底部 28vp 材质投影净空（与首页/消息同口径）
const RESULTS_SEG_ROW_VP: number = LayoutTokens.segmentedHeight + SpaceTokens.xs + LayoutTokens.segmentBarShadowRoom;
// 渐变模糊生效区间终点（vp）：与草稿箱/聊天页同量级

const SEARCH_SORTS: SegmentedItem[] = [
  { key: 'latest', label: '最新' },
  { key: 'hot', label: '热门' },
];

// AI 搜索救援缓存（spec 1e）：本页是 @Entry 路由页，每次进入都是新实例，
// 组件级 @State 跨不了会话——「同关键词不重复请求」必须放模块级 Map（App 冷启动即清）。
const rescueCache: Map<string, string[]> = new Map();

@Entry
@Component
struct SearchResultPage {
  @State keyword: string = '';
  @State searchList: Post[] = [];
  @State total: number = 0;
  // 初始必须为 false：fetch 的并发守卫 `if (this.loading) return` 会拦截首次加载。
  // aboutToAppear→refresh→fetch 会在首个 await 前同步置 loading=true，build 仍能正常展示加载态。
  @State loading: boolean = false;
  @State error: string = '';
  @State finished: boolean = false;
  // 交给 HdsNavigation.bindToScrollable 驱动顶栏渐变模糊（配方同草稿箱/废纸篓）
  private feedScroller: Scroller = new Scroller();
  // 系统材质修饰器（沉浸光感）：标题栏内搜索框/搜索按钮共用（低版本设备门禁自动跳过）
  // 搜索框的系统材质修饰器（沉浸光感）：THICK 档（与搜索面板同源，带影 + 光效）；低版本自动跳过
  private titleBarMaterial: TitleBarThickMaterialModifier = new TitleBarThickMaterialModifier();
  // 穿底让位：状态栏 + 栏高 + 排序分段行高（内容画到顶栏之下时用于恢复静止态首屏位置）
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  @State isRefreshing: boolean = false;
  @State pageNum: number = 1;
  @State sortIndex: number = 0;
  private readonly limitNum: number = 10;
  // AI 搜索救援（spec 1e）：空结果时把查询改写成「搜得到」的词；失败静默，空态维持原样。
  @State rescueWords: string[] = [];
  @State rescueBusy: boolean = false;
  private rescueAsked: string = '';

  aboutToAppear(): void {
    this.keyword = takeSearchKeyword();
    this.refresh();
  }

  // 重置并加载第一页
  async refresh(): Promise<void> {
    this.pageNum = 1;
    this.finished = false;
    await this.fetch(true);
  }

  // 追加下一页
  async loadMore(): Promise<void> {
    if (this.finished || this.loading || this.isRefreshing) {
      return;
    }
    this.pageNum += 1;
    await this.fetch(false);
  }

  // 二次搜索：更新 keyword 后重搜（保留本页作为搜索结果页）
  private doSearch(raw: string): void {
    const kw = raw.trim();
    if (!kw) {
      safeShowToast(this.getUIContext(),{ message: '请输入搜索内容' });
      return;
    }
    this.keyword = kw;
    this.rescueWords = [];
    this.refresh();
  }

  // AI 搜索救援（spec 1e）：空结果时自动请求一次；同关键词走模块级缓存/去重，不烧配额。
  // AI 不可用/未登录/无建议一律静默降级——救援是增益不是依赖，空态文案不因此变化。
  private maybeRescue(): void {
    const kw: string = this.keyword.trim();
    if (kw.length === 0 || this.rescueAsked === kw || this.rescueBusy) {
      return;
    }
    this.rescueAsked = kw;
    const hit: string[] | undefined = rescueCache.get(kw);
    if (hit !== undefined) {
      this.rescueWords = hit;
      return;
    }
    this.rescueBusy = true;
    this.rescueWords = [];
    aiSearchRescue(kw)
      .then((result: AiSearchRescueResult): void => {
        const words: string[] = result.suggestions ?? [];
        rescueCache.set(kw, words);
        // 竞态守卫：期间用户已换关键词则只写缓存不展示
        if (this.keyword.trim() === kw) {
          this.rescueWords = words;
        }
      })
      .catch((): void => {
        // 静默降级
      })
      .finally((): void => {
        this.rescueBusy = false;
      });
  }

  private onSortChange(index: number): void {
    if (this.sortIndex === index) {
      return;
    }
    this.sortIndex = index;
    this.refresh();
  }

  // 列表稳定 key（PostCard 一镜到底未启用，仅用于 ForEach 复用）
  private searchKeys(): string[] {
    return this.searchList.map((p: Post): string => String(p.id ?? ''));
  }

  // 跳详情：照抄 HomeTab 父级包裹模式
  private goDetail(post: Post): void {
    if (post.id !== undefined) {
      // 搜索结果点击带 search 场景：用于区分搜索与信息流的点击归因
      trackPostEvent(post.id, 'click', 'search');
      const id = post.id.toString();
      openPostDetail(id);
      this.getUIContext().getRouter().pushUrl({ url: 'pages/DetailPage' });
    }
  }

  // 请求序号：每次发起自增；响应回来时若序号已落后则整体丢弃（最后一次发起的请求生效）。
  // 与 HomeTab.fetch 同一竞态（提审审计 P1-3）：加载更多在途时换关键词/排序/下拉刷新，
  // 旧实现 refresh 先重置 pageNum=1 再被 if (this.loading) return 静默丢弃 → 旧页回包
  // concat 进旧列表、之后 loadMore 再拉同一页，结果重复且可能展示旧关键词的结果。
  private fetchSeq: number = 0;

  private async fetch(reset: boolean): Promise<void> {
    const seq: number = ++this.fetchSeq;
    this.loading = true;
    this.error = '';
    try {
      const res = await searchPosts({
        keyword: this.keyword,
        page: this.pageNum,
        pageSize: this.limitNum,
        sort: this.sortIndex === 1 ? 'hot' : 'latest',
      });
      if (seq !== this.fetchSeq) {
        return; // 过期响应：期间已有更新的请求发起，整体丢弃
      }
      if (reset) {
        this.searchList = res.list;
        this.total = res.pagination.total;
        // 空结果且无错误 → 触发 AI 搜索救援（同关键词模块级缓存不重复请求）
        if (this.searchList.length === 0) {
          this.maybeRescue();
        }
      } else {
        this.searchList = this.searchList.concat(res.list);
      }
      if (res.list.length < this.limitNum) {
        this.finished = true;
      }
    } catch (e) {
      if (seq !== this.fetchSeq) {
        return; // 过期请求的失败不覆盖新请求的状态
      }
      // 分页回滚：loadMore 先 +1 再请求，失败不回滚会让失败那一页被静默跳过
      if (!reset && this.pageNum > 1) {
        this.pageNum -= 1;
      }
      this.error = (e as Error).message;
    } finally {
      // 只有仍是「当前请求」才有资格退出加载态
      if (seq === this.fetchSeq) {
        this.loading = false;
      }
    }
  }

  @Builder
  refreshBuilder(): void {
    Row({ space: 8 }) {
      LoadingProgress().width(20).height(20)
      Text('刷新中…').fontSize(12).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary'))
    }
    // 内容常驻（if 条件化会让指示区塌陷），显隐与命中走属性门控
    .opacity(this.isRefreshing ? 1 : 0)
    .hitTestBehavior(this.isRefreshing ? HitTestMode.Default : HitTestMode.None)
  }

  @Builder
  private resultSkeleton(): void {
    Column({ space: GRID_GAP }) {
      Row({ space: GRID_GAP }) {
        Column({ space: SpaceTokens.sm }) {
          Skeleton({ skeletonHeight: 180, radius: RadiusTokens.md })
          Skeleton({ skeletonWidth: '76%', skeletonHeight: 16 })
          Skeleton({ skeletonWidth: '48%', skeletonHeight: 12 })
        }
        .layoutWeight(1)
        Column({ space: SpaceTokens.sm }) {
          Skeleton({ skeletonHeight: 220, radius: RadiusTokens.md })
          Skeleton({ skeletonWidth: '70%', skeletonHeight: 16 })
          Skeleton({ skeletonWidth: '52%', skeletonHeight: 12 })
        }
        .layoutWeight(1)
      }
      Row({ space: GRID_GAP }) {
        Column({ space: SpaceTokens.sm }) {
          Skeleton({ skeletonHeight: 210, radius: RadiusTokens.md })
          Skeleton({ skeletonWidth: '68%', skeletonHeight: 16 })
        }
        .layoutWeight(1)
        Column({ space: SpaceTokens.sm }) {
          Skeleton({ skeletonHeight: 170, radius: RadiusTokens.md })
          Skeleton({ skeletonWidth: '74%', skeletonHeight: 16 })
        }
        .layoutWeight(1)
      }
    }
    .width('100%')
    .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: SpaceTokens.item })
  }

  // 工具栏行（stackBuilder）：系统原生搜索框（原生清除 ×）。提交钮由官方 content.menu
  // 放大镜圆钮承接（与返回键同一栏级材质通道，见 searchMenuItems）。
  // ⚠️ 左内缩 64vp 让开官方返回键、右内缩 56vp 让开官方菜单圆钮：这一行 width('100%') 且
  // 住在 StackCustomNode 里，是返回键/菜单钮的后一个兄弟节点（z 序更高），不留开会吃掉点击。
  @Builder
  searchToolbar(): void {
    Row() {
      // 系统原生搜索框：清除 × 为原生自带 —— 不再自绘清除按钮。
      // 不用自带的 searchButton：那是搜索框内部的文字子节点，systemMaterial 只接管
      // 组件自身表面、管不到内部子节点，拿不到沉浸光感；改由官方 content.menu 圆钮承载。
      Search({ placeholder: '搜索', value: this.keyword })
        .layoutWeight(1)
        .height(SEARCH_FIELD_HEIGHT)
        // 底色写在材质之前 —— 材质生效时由系统强制清除为透明（官方行为），低版本则作为兜底底色
        .backgroundColor($r('sys.color.comp_background_tertiary'))
        // 沉浸光感：标题栏内由系统材质接管搜索框表面（低版本自动跳过，保留系统默认样式）
        .attributeModifier(this.titleBarMaterial)
        .onChange((v: string): void => { this.keyword = v; })
        .onSubmit((v: string): void => { this.doSearch(v); })
    }
    .width('100%')
    .height('100%')
    .padding({ left: HDS_BACK_SLOT_END_VP, right: HDS_MENU_SLOT_END_VP })
    .alignItems(VerticalAlign.Center)
  }

  // 提交钮：官方 content.menu 放大镜圆钮（40vp 圆 + 栏级材质，与返回键同档）。
  private searchMenuItems(): Array<HdsNavigationMenuItemOptions> {
    const content: HdsNavigationIconOptions = {
      icon: new SymbolGlyphModifier($r('sys.symbol.magnifyingglass'))
        .fontSize(24).fontColor([ColorTokens.primary]),
      label: '搜索',
      action: (): void => { this.doSearch(this.keyword); },
    };
    return [{ content: content }];
  }

  // 顶栏配置：栏样式/返回键/栏级材质由玻璃工厂产出；stackBuilder 工具栏 + bottomBuilder 排序行。
  private resultsTitleBarOptions(): HdsNavigationTitleBarOptions {
    // 穿底：内容从窗口原点起算，让位由 ManagedPostFeed.topInset 与三态容器内边距承担。
    // 计数行已搬进列表表头（它有自己的画布，不再以裸小字压 tint）。
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.searchToolbar(); },
      menuItems: this.searchMenuItems(),
      bottomBuilder: {
        builder: (): void => { this.resultsSegRow(); },
        height: RESULTS_SEG_ROW_VP,
      },
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: false,
    });
  }

  // 结果列表表头：结果计数（随列表滚动，站到列表画布上）。
  // 左右补 sm（Feed 外层已有 8vp，合起来与 pageCompact 16vp 对齐）。
  @Builder
  private resultsHeader(): void {
    Text(this.loading ? '正在查找相关帖子' : ('找到 ' + this.total + ' 篇内容'))
      .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
      .fontColor(ColorTokens.secondary)
      .width('100%')
      .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm })
  }

  // bottomBuilder 行：最新/热门 排序分段栏。
  // 上下净空按首页同法配平：分段栏本体 + 材质投影净空，避免落影被行裁成硬边灰带。
  @Builder
  private resultsSegRow(): void {
    Row() {
      // 排序分段（官方 SegmentButton）：标题栏生效区内浮起档材质接管表面
      ImmersiveSegmentBar({
        items: SEARCH_SORTS,
        selectedIndex: $sortIndex,
        overrideTrackMaterial: true,
        onSelect: (index: number): void => { this.onSortChange(index); },
      })
    }
    .width('100%')
    .height(RESULTS_SEG_ROW_VP)
    .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    HdsNavigation() {
      Column() {
        this.resultsBody()
      }
      .width('100%')
      .height('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .mode(NavigationMode.Stack)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.resultsTitleBarOptions())
    .titleMode(HdsNavigationTitleMode.MINI)
    // 渐变模糊的滚动源：没有它，栏后拿不到内容可采样，材质在纯白画布上只差 2~3 级看不出
    .bindToScrollable([this.feedScroller])
    // 穿底绘制链路：HdsNavigation 自身不裁切（内容需画到栏下被模糊采样）
    .clip(false)
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition())
  }

  // 三态主体：加载骨架 / 失败重试 / 空态 / 结果网格（原 build 内容整体下沉为内容区）
  @Builder
  resultsBody(): void {
      if (this.searchList.length === 0 && this.loading) {
        Column() {
          this.resultSkeleton()
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: this.statusBarHeight + HDS_MINI_BAR_ROW_VP + RESULTS_SEG_ROW_VP })
      } else if (this.searchList.length === 0 && this.error !== '') {
        Column() {
          EmptyState({
            // iconSymbol 走 SymbolGlyph 通道：resolveActionIcon 返回 sys.symbol.*，
            // 喂 Image 的 icon 通道会渲染成黑图/空白（三通道陷阱）。
            iconSymbol: $r('sys.symbol.exclamationmark_circle'),
            title: '搜索暂时不可用',
            message: this.error,
            actionLabel: '重试',
            onAction: (): void => { this.refresh(); },
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        // 失败态对齐屏幕物理中心：不加顶部让位 padding（layoutWeight 区域即整页高度）
      } else if (this.searchList.length === 0) {
        // 空态：搜索救援建议词（spec 1e）——点选即用该词重搜；AI 不可用时静默维持原空态
        Column({ space: SpaceTokens.md }) {
          EmptyState({
            iconSymbol: $r('sys.symbol.magnifyingglass'),
            title: '暂时没有相关内容',
            message: '换个关键词，可能会有新发现',
            // 无结果时给一个明确去处：返回首页推荐流（搜索页是压在首页之上的 router 页）
            actionLabel: '去首页逛逛',
            onAction: (): void => { this.getUIContext().getRouter().back(); },
          })
          if (this.rescueBusy) {
            Text('正在帮你换个说法…')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.tertiary)
          } else if (this.rescueWords.length > 0) {
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
              ForEach(this.rescueWords, (w: string) => {
                Text('✦ ' + w)
                  .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
                  .fontColor(ColorTokens.brand)
                  .padding({
                    left: SpaceTokens.md,
                    right: SpaceTokens.md,
                    top: SpaceTokens.xs,
                    bottom: SpaceTokens.xs,
                  })
                  .border({
                    width: LayoutTokens.hairlineWidth,
                    color: ColorTokens.brandPress,
                    style: BorderStyle.Solid,
                  })
                  .borderRadius(RadiusTokens.pill)
                  .margin({ right: SpaceTokens.sm, bottom: SpaceTokens.sm })
                  .onClick((): void => { this.doSearch(w); })
              }, (w: string) => w)
            }
            .width('100%')
            .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        // 空态对齐屏幕物理中心：不加顶部让位 padding
      } else {
        // 结果列表：与首页信息流同款双列布局 + 卡片样式 + 入场错峰过渡（ManagedPostFeed）
        // refreshing 走 $$ 双向绑定，置位交给组件内部状态机；勿在 onRefreshing 里手动置 true（见 HomeTab.ets:831）
        Refresh({ refreshing: $$this.isRefreshing, builder: this.refreshBuilder }) {
          ManagedPostFeed({
            posts: this.searchList,
            itemKeys: this.searchKeys(),
            finished: this.finished,
            bottomPadding: SpaceTokens.x3l,
            // 滚动源仍交给顶栏：静止态不穿底，但渐变模糊需要滚动量来决定栏面强度
            scroller: this.feedScroller,
            // 计数行随列表滚动（列表画布之上），穿底让位交给组件内 topInset。
            // 必须用箭头函数转发：直接传 this.resultsHeader 会把 builder 的 this 绑到
            // ManagedPostFeed 上，this.total/this.loading 变 undefined → 「找到 undefined 篇内容」。
            header: (): void => { this.resultsHeader(); },
            topInset: this.statusBarHeight + HDS_MINI_BAR_ROW_VP + RESULTS_SEG_ROW_VP,
            onOpen: (post: Post, _key: string): void => { this.goDetail(post); },
            onReachEnd: (): void => { this.loadMore(); },
          })
        }
        .onRefreshing(() => {
          this.refresh().finally(() => {
            this.isRefreshing = false;
          });
        })
        .layoutWeight(1)
        .width('100%')
      }
  }
}
