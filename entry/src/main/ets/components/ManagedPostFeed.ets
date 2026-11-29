// 管理 / 搜索类列表共用的「首页同款」卡片双列列表。
// 单一出处：搜索结果页、废纸篓、草稿箱三处共用，避免各写一份双列布局导致观感漂移。
//
// 与 HomeTab.feedScroll 同构：Scroll + 显式双列（偶数项左列 / 奇数项右列），
// 列内间距 SpaceTokens.xs、两列间距 SpaceTokens.xs、外层 Column 间距 SpaceTokens.sm。
// 为什么用 Scroll 而不是 Grid/List：与首页同口径 —— 懒加载容器的滚动终点会被钳制在
// 底部非安全区之上，露出窗口底色横带截断末卡（首页实测结论，这里沿用）。
//
// 卡片 = PostCard(compact) + 可选状态角标 + 可选删除按钮；
// 入场过渡走 feedItemTransition（与首页同一函数，含 idx 错峰延迟）。
import { Post } from '../models/types';
import { PostCard } from './PostCard';
import { Pressable } from '../design/motion/Pressable';
import { ColorTokens } from '../design/tokens/color';
import { IconTokens } from '../design/tokens/icon';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { feedItemTransition } from '../utils/feedMotion';
import { gridColumnsForBreakpoint } from '../utils/responsive';
import { image } from '@kit.ImageKit';
import { effectKit } from '@kit.ArkGraphics2D';
import { resolveDisplayImageUrl } from '../services/api';

// 列内单元：把「稳定 key」与「列内错峰下标」在分列时一次算好，
// 避免在 ForEach 里再按过滤后下标反查原数组（原数组下标 ≠ 列内下标）。
class FeedCell {
  key: string = '';
  idx: number = 0;
  // 原数组下标：用于回查与 posts 同序的旁路字段（如 textPosterStyles）
  srcIdx: number = 0;
  post: Post = {};
}

@Component
export struct ManagedPostFeed {
  @Prop @Watch('onPostsChanged') posts: Post[] = [];
  // 稳定 key（与 posts 同序）。草稿的 Post 本身没有 id，必须由调用方提供；
  // 为空数组时回退 post.id。
  @Prop itemKeys: string[] = [];
  // 状态角标文案（'' = 不显示）：废纸篓「已删除」/ 草稿箱「草稿」
  @Prop badgeText: string = '';
  // 文字海报样式 key（与 posts 同序，'' = 无）：纯文本草稿用本地渲染海报作封面
  @Prop textPosterStyles: string[] = [];
  // 列表底部预留高度（页面自行决定）
  @Prop bottomPadding: number = SpaceTokens.x3l;
  // 是否已到底（显示「没有更多了」尾注）
  @Prop finished: boolean = false;
  // 卡片是否带删除按钮（草稿箱；废纸篓与搜索结果页为 false）
  @Prop deletable: boolean = false;
  // 信息区是否显示互动数据行（StatRow 点赞/评论）。
  // 首页信息流 / 废纸篓：true（帖子有真实互动数据）；草稿：false（未发布，无真实数据）。
  @Prop showStats: boolean = true;
  // 外层顶栏要驱动渐变模糊时，需要这个 Scroll 的滚动源（HdsNavigation.bindToScrollable）。
  // ⚠️ 普通成员而非 @Prop：@Prop 会对传入对象做值语义处理，Scroller 实例一旦被复制，
  // 外层拿到的就是另一个对象，bindToScrollable 绑不上真实滚动源。
  // ⚠️ Scroll() 构造器收的是 Scroller 本身（本 SDK 的 ScrollOptions 是 scrollTo 的参数，
  // 没有 scroller 字段），所以这里直传、不包 { scroller }。
  scroller: Scroller = new Scroller();
  // 穿底让位量（vp）：宿主把 `enableComponentSafeArea` 关掉让内容画到顶栏之下时，
  // 用这个字段补回「状态栏 + 栏高」，静止态首屏仍落在栏下，滚动时才穿进去被模糊。
  // 默认 0 = 不额外让位（配合 enableComponentSafeArea: true 的旧用法）。
  @Prop topInset: number = 0;
  // 列表表头插槽：渲染在 Scroll > Column 第一项（双列 Row 之前），位于 topInset 让位之后、
  // 列表画布之上；未传时为空 builder（零尺寸），既有消费方观感不变。
  // 表头内部自行补左右 SpaceTokens.sm，不再叠加 statusBarHeight。
  @BuilderParam header: () => void = this.emptyHeader;
  // 点击卡片：回传 Post 与该单元的稳定 key（草稿场景 Post 无 id，需靠 key 反查业务对象）
  onOpen: (post: Post, key: string) => void = (): void => {};
  // 删除回调：回传该单元的稳定 key（= itemKeys 对应值）
  onDelete: (key: string) => void = (): void => {};
  onReachEnd?: () => void = undefined;
  @StorageProp('currentBreakpoint') currentBreakpoint: string = 'sm';

  private columnCount(): number {
    return gridColumnsForBreakpoint(this.currentBreakpoint);
  }

  private columnIndexes(): number[] {
    const out: number[] = [];
    for (let i = 0; i < this.columnCount(); i++) {
      out.push(i);
    }
    return out;
  }

  // 分列：colIdx 为列号（第 i 项落在 i % 列数 列）。列内下标用于错峰延迟。
  private columns(colIdx: number): FeedCell[] {
    const out: FeedCell[] = [];
    let inCol: number = 0;
    for (let i = 0; i < this.posts.length; i++) {
      if (i % this.columnCount() === colIdx) {
        const cell: FeedCell = new FeedCell();
        cell.post = this.posts[i];
        cell.idx = inCol;
        cell.srcIdx = i;
        cell.key = (i < this.itemKeys.length && this.itemKeys[i].length > 0)
          ? this.itemKeys[i] : String(this.posts[i].id ?? i);
        out.push(cell);
        inCol++;
      }
    }
    return out;
  }

  // 角标背景明暗（cell.key → 是否暗背景）：封面图左上区域（角标所在处）平均亮度判定，
  // 驱动角标配色自适应——暗图浅胶囊深字、亮图深胶囊浅字，胶囊形状与文字双可见。
  // 分析走 effectKit ColorPicker（API 10+ 区域取色，ImageSource 支持网络地址），结果按 url 缓存。
  @State badgeDark: Map<string, boolean> = new Map();
  private brightnessCache: Map<string, boolean> = new Map();

  aboutToAppear(): void {
    // @Prop 初始赋值不触发 @Watch，首帧数据在这里补一次分析
    this.onPostsChanged();
  }

  onPostsChanged(): void {
    if (this.badgeText.length === 0 || this.posts.length === 0) {
      return;
    }
    for (let i = 0; i < this.posts.length; i++) {
      const post: Post = this.posts[i];
      const key: string = this.itemKeys[i] ?? String(post.id ?? i);
      if (this.badgeDark.get(key) !== undefined) {
        continue;
      }
      const raw: string = post.coverImage ?? post.videoCover ?? '';
      if (raw.length === 0) {
        continue; // 无封面：角标浮在信息区浅背景，保持默认配色
      }
      this.analyzeCoverBrightness(key, resolveDisplayImageUrl(raw));
    }
  }

  private async analyzeCoverBrightness(key: string, url: string): Promise<void> {
    const cached: boolean | undefined = this.brightnessCache.get(url);
    if (cached !== undefined) {
      this.badgeDark.set(key, cached);
      return;
    }
    try {
      const src: image.ImageSource = image.createImageSource(url);
      const pm: image.PixelMap = await src.createPixelMap({
        desiredSize: { width: 48, height: 48 },
      });
      const picker: effectKit.ColorPicker = await effectKit.createColorPicker(pm, [0, 0, 0.6, 0.4]);
      const avg: effectKit.Color = picker.getAverageColor();
      const lum: number = 0.299 * avg.red + 0.587 * avg.green + 0.114 * avg.blue;
      const dark: boolean = lum < 128;
      await src.release();
      this.brightnessCache.set(url, dark);
      this.badgeDark.set(key, dark);
    } catch (e) {
      // 分析失败保持默认（亮背景深字兜底），不打扰列表渲染
    }
  }

  // @BuilderParam header 未传时的空默认插槽（零尺寸）
  @Builder
  emptyHeader(): void {}

  @Builder
  badge(cell: FeedCell): void {
    Text(this.badgeText)
      .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
      .fontWeight(TypeTokens.headline.weight)
      // 角标浮在卡片封面图上：按封面左上区域（角标所在处）亮度自适应——暗图浅胶囊
      //（85% 白底 + 品牌蓝深字）、亮图深胶囊（60% 黑底 + 白字），胶囊形状与文字双可见。
      .fontColor(this.badgeDark.get(cell.key) === true ? ColorTokens.primary : Color.White)
      .padding({
        left: SpaceTokens.sm, right: SpaceTokens.sm,
        top: SpaceTokens.inlineTight, bottom: SpaceTokens.inlineTight,
      })
      .backgroundColor(this.badgeDark.get(cell.key) === true ? '#D9FFFFFF' : '#99000000')
      .borderRadius(RadiusTokens.lg)
      .position({ top: SpaceTokens.sm, left: SpaceTokens.sm })
  }

  // 删除按钮：叠在卡片**右上角**（与左上「草稿/已删除」角标成对），不占用卡片信息区 ——
  // 信息区必须与首页卡片完全一致（标题 + 互动/作者），不能塞操作行。
  @Builder
  deleteButton(cell: FeedCell): void {
    Stack({ alignContent: Alignment.Center }) {
      Pressable({
        fillWidth: true,
        visualHeight: IconTokens.small,
        touchTargetHeight: LayoutTokens.minTouchTarget,
        action: (): void => { this.onDelete(cell.key); },
      }) {
        Row() {
          Image($r('app.media.set_trash'))
            .width(IconTokens.compact)
            .height(IconTokens.compact)
            .fillColor(ColorTokens.icon)
        }
        .width(28)
        .height(IconTokens.small)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(Color.Transparent)
        .border({ width: LayoutTokens.glassBorderWidth, color: ColorTokens.barBorder, style: BorderStyle.Solid })
        .borderRadius(RadiusTokens.lg)
      }
    }
    .width(LayoutTokens.minTouchTarget)
    .height(IconTokens.small)
    .position({ top: SpaceTokens.sm, right: SpaceTokens.sm })
  }

  private posterStyleOf(cell: FeedCell): string {
    return cell.srcIdx < this.textPosterStyles.length ? this.textPosterStyles[cell.srcIdx] : '';
  }

  @Builder
  cellView(cell: FeedCell): void {
    Stack() {
      // 卡片参数与首页信息流对齐（互动数据行是否显示由 showStats 控制），
      // 仅关闭点赞写操作（草稿无 id；废纸篓里的帖子已不可互动）。
      PostCard({
        post: cell.post,
        compact: true,
        allowLike: false,
        showStats: this.showStats,
        textPosterStyle: this.posterStyleOf(cell),
        onOpen: (): void => { this.onOpen(cell.post, cell.key); },
      });
      if (this.badgeText.length > 0) {
        this.badge(cell)
      }
      if (this.deletable) {
        this.deleteButton(cell)
      }
    }
    .width('100%')
    .transition(feedItemTransition(cell.idx))
  }

  build() {
    Scroll(this.scroller) {
      Column({ space: SpaceTokens.sm }) {
        // 表头（可选）：第一项、双列 Row 之前 —— 位于 topInset 让位之后、列表画布之上
        this.header()
        Row({ space: SpaceTokens.xs }) {
          ForEach(this.columnIndexes(), (colIdx: number) => {
            Column({ space: SpaceTokens.xs }) {
              ForEach(this.columns(colIdx), (cell: FeedCell) => {
                this.cellView(cell)
              }, (cell: FeedCell) => 'c' + colIdx + '-' + cell.key)
            }
            .layoutWeight(1)
          }, (colIdx: number) => colIdx.toString())
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        if (this.finished) {
          // 与首页信息流尾注同款
          Text('没有更多了')
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(TypeTokens.caption.weight)
            .lineHeight(TypeTokens.caption.lineHeight)
            .letterSpacing(TypeTokens.caption.tracking)
            .fontColor(ColorTokens.tertiary)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding(SpaceTokens.base)
        }

        // 底部预留：滚动终点与页面底边之间的呼吸 / 贴底栏避让
        Blank().width('100%').height(this.bottomPadding)
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
      // 左右留白与首页信息流同值（SpaceTokens.sm）；top 在 5vp 呼吸之外叠加穿底让位量
      .padding({
        left: SpaceTokens.sm, right: SpaceTokens.sm,
        top: 5 + this.topInset, bottom: SpaceTokens.md,
      })
    }
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .width('100%')
    // 用 height('100%') 而非 layoutWeight：既适配 Column 父级（废纸篓/草稿箱），
    // 也适配 Refresh 父级（搜索结果页的 Refresh 不参与 flex 权重分配）
    .height('100%')
    .scrollBar(BarState.Off)
    // 与首页同口径：滚到内容底部触发加载更多
    .onScrollEdge((edge: Edge): void => {
      if (edge === Edge.Bottom && this.onReachEnd !== undefined) {
        this.onReachEnd();
      }
    })
  }
}
