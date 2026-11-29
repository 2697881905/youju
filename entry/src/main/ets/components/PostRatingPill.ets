import { ColorTokens } from '../design/tokens/color';
import { TypeTokens } from '../design/tokens/type';
import { ratePost, PostRatingResult } from '../services/api';

// 两段动画窗口（C-ICON-MORPH-ROUNDTRIP@1）：正向段 420ms → 反向段 420ms → 840ms 结束
const ANIM_FORWARD_MS: number = 420;
const ANIM_REVERSE_MS: number = 420;

// 帖子社区评分胶囊（2026-10-29 替代作者主观「推荐指数」主视觉）：
// 胶囊 = ★均值 · N人（无人打分 = 「评分」引导位），挂在详情页标题区体裁行右侧；
// 打分条默认展开（2026-11-24，半星打分：5 颗星、每颗左右半区各 0.5 步进），点星即提交
// （upsert 可改票）；点胶囊可收起/再展开。未登录点星走 onNeedLogin 由宿主接登录流程；
// 提交后回写聚合（均值/人数/我的评分）。
@Component
export struct PostRatingPill {
  @Prop postId: number = 0;
  @Prop ratingAvg: number | null = null;
  @Prop ratingCount: number = 0;
  @Prop myRating: number = 0; // 半星×2（0 = 未打）
  onUpdated: (avg: number, count: number, my: number) => void = (): void => {};
  // 展开打分条前询问宿主：已登录返回 true（组件展开）；未登录宿主拉起登录并返回 false
  onExpandRequest: () => boolean = (): boolean => true;

  // 打分条默认展开（2026-11-24：点星即评分的引导前置，胶囊点击变为收起/再展开开关）
  @State private expanded: boolean = true;
  @State private submitting: boolean = false;
  // 胶囊星图标的两态形态（star_fill ↔ star）播放窗口 + 点击锁（连点只认第一次）
  @State private starAnimActive: boolean = false;
  // 正向段形态（空心 star）：基态保持既有实心星，正向段交叉替换一次、反向段再变回实心
  @State private starMorphActive: boolean = false;
  private starTapLocked: boolean = false;
  private starForwardTimer: number = 0;
  private starReverseTimer: number = 0;

  aboutToDisappear(): void {
    if (this.starForwardTimer !== 0) clearTimeout(this.starForwardTimer);
    if (this.starReverseTimer !== 0) clearTimeout(this.starReverseTimer);
    this.starForwardTimer = 0;
    this.starReverseTimer = 0;
  }

  // 胶囊点击：正向段开窗口 + 加锁 → 反向段保持窗口重建（形态回退）→ 840ms 关窗口解锁
  private triggerPillTap(): void {
    if (this.starTapLocked) {
      return;
    }
    this.starTapLocked = true;
    this.starAnimActive = true;
    this.starMorphActive = true;
    if (this.starForwardTimer !== 0) clearTimeout(this.starForwardTimer);
    if (this.starReverseTimer !== 0) clearTimeout(this.starReverseTimer);
    this.starForwardTimer = setTimeout((): void => {
      this.starForwardTimer = 0;
      // animActive 保持 true：窗口内形态回退到 star_fill → 播放反向交叉过渡
      this.starMorphActive = false;
      this.starReverseTimer = setTimeout((): void => {
        this.starAnimActive = false;
        this.starTapLocked = false;
        this.starReverseTimer = 0;
      }, ANIM_REVERSE_MS) as number;
    }, ANIM_FORWARD_MS) as number;
    if (this.expanded) {
      this.expanded = false;
      return;
    }
    if (this.postId <= 0) {
      return;
    }
    // 登录门控在宿主：未登录时宿主拉起登录页且不展开
    if (this.onExpandRequest()) {
      this.expanded = true;
    }
  }

  // 我的评分显示（星，一位小数）：0 = 未打
  private myStars(): number {
    return this.myRating / 2;
  }

  // 第 i 颗星（0-based）在给定分数下的填充：2=全星 1=半星 0=空
  private fillOf(starIndex: number, scoreX2: number): number {
    const filled: number = scoreX2 - starIndex * 2;
    if (filled >= 2) {
      return 2;
    }
    return filled === 1 ? 1 : 0;
  }

  private async submit(scoreX2: number): Promise<void> {
    if (this.submitting) {
      return;
    }
    if (this.postId <= 0) {
      return;
    }
    // 默认展开后登录门控移到点星时：未登录由宿主拉起登录页且不发起提交
    if (!this.onExpandRequest()) {
      return;
    }
    this.submitting = true;
    try {
      const result: PostRatingResult = await ratePost(this.postId, scoreX2);
      this.onUpdated(result.ratingAvg, result.ratingCount, result.myRating);
      // 提交成功收起打分条（胶囊回写新均值）
      this.expanded = false;
    } catch (e) {
      // 失败保持展开态，用户可重试；错误提示由 api 层统一弹
    }
    this.submitting = false;
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 4 }) {
        // 重建触发范式：播放窗口内重建 SymbolGlyph，ReplaceSymbolEffect 首次挂载即播 star↔star_fill
        if (this.starAnimActive) {
          SymbolGlyph(this.starMorphActive ? $r('sys.symbol.star') : $r('sys.symbol.star_fill'))
            .fontSize(13)
            .fontColor([ColorTokens.brandPress])
            .symbolEffect(new ReplaceSymbolEffect(), true)
        } else {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(13)
            .fontColor([ColorTokens.brandPress])
        }
        Text(this.ratingAvg !== null && this.ratingAvg !== undefined
          && this.ratingAvg > 0
          ? this.ratingAvg.toFixed(1) + (this.ratingCount > 0 ? ' · ' + this.ratingCount + '人' : '')
          : '评分')
          .fontSize(12).fontFamily($r('app.string.font_family'))
          .fontWeight(TypeTokens.headline.weight)
          .fontColor(ColorTokens.primary)
      }
      .backgroundColor(ColorTokens.brandTint)
      .borderRadius(10)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .onClick((): void => {
        this.triggerPillTap();
      })

      if (this.expanded) {
        // 半星打分条：每颗星左/右半区各 0.5 步进，点星即提交
        Row({ space: 2 }) {
          ForEach([0, 1, 2, 3, 4], (starIndex: number) => {
            Stack({ alignContent: Alignment.Start }) {
              Text('★')
                .fontSize(24).fontFamily($r('app.string.font_family'))
                .fontColor(ColorTokens.tertiary)
              // 实星按填充比例裁宽：全星 100% / 半星 50% / 空 0
              Text('★')
                .fontSize(24).fontFamily($r('app.string.font_family'))
                .fontColor('#F5A623')
                .width(this.fillOf(starIndex, this.myRating) === 2 ? '100%'
                  : (this.fillOf(starIndex, this.myRating) === 1 ? '50%' : '0%'))
                .clip(true)
            }
            .width(26)
            .height(28)
            .hitTestBehavior(HitTestMode.Transparent)
            .gesture(
              // 左半区 = 0.5 步进，右半区 = 整星
              TapGesture()
                .onAction((event: GestureEvent) => {
                  const localX: number = event.fingerList.length > 0
                    && event.fingerList[0].localX !== undefined
                    ? event.fingerList[0].localX : 0;
                  const half: number = localX < 13 ? 1 : 2;
                  this.submit(starIndex * 2 + half);
                })
            )
          }, (starIndex: number): string => String(starIndex))

          Text(this.myRating > 0 ? '我的 ' + this.myStars().toFixed(1) : '点星评分')
            .fontSize(11).fontFamily($r('app.string.font_family'))
            .fontColor(ColorTokens.tertiary)
        }
        .justifyContent(this.gripAligned ? FlexAlign.End : FlexAlign.Start)
      }
    }
    .alignItems(this.gripAligned ? HorizontalAlign.End : HorizontalAlign.Start)
  }

  // 智感握姿：评分胶囊所在端由 gripOnRight 决定（false=左手/未握持→左端，true=右手→右端），
  // 展开打分条按所在端对齐（与 DetailPostHeader 的 translate 互换口径一致）。
  @StorageProp('gripOnRight') gripAligned: boolean = false;
}
