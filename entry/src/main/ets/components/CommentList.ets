// 评论列表组件（楼中楼盖楼式展示：一级评论 + 子回复面板，含"事实补充"徽标 + 举报入口 + 作者删除 + 回复入口）
import { ColorTokens } from '../design/tokens/color';
import { Comment } from '../models/types';
import { timeAgo, formatCount } from '../utils/format';
import { deleteComment, upComment, cancelUpComment } from '../services/api';
import { safeShowToast } from '../utils/toast';
import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';
import { openUserProfile } from '../utils/nav';
import { getMainNavStack, UserProfileNavParams } from '../utils/navigationTransition';
import { getUserId, getCurrentUser } from '../utils/auth';
import { Avatar } from '../design/components/Avatar';
import { HighlightedText } from './HighlightedText';

// 评论锚点 id：详情页「通知 → 跳转到具体评论」按 id 量矩形并滚动定位。
// 单一出处：CommentList（挂 id）与 PostDetailView（取矩形）共用，防止命名漂移。
export function commentAnchorId(id: number): string {
  return 'detail_cmt_' + id;
}

// 两段动画窗口（C-ICON-MORPH-ROUNDTRIP@1）：正向段 420ms → 反向段 420ms → 840ms 结束
const ANIM_FORWARD_MS: number = 420;
const ANIM_REVERSE_MS: number = 420;

@Component
export struct CommentList {
  @Prop comments: Comment[] = [];
  // 待定位评论 id（>0 时该条短暂高亮；由详情页滚动到位后置位、延时清除）
  @Prop highlightCommentId: number = 0;
  // 帖子作者 id：若当前登录用户即帖主，可直接删除本帖子下的任意评论（无需举报）
  @Prop postAuthorId: number = 0;
  // 宿主是否已在主 Navigation 栈内：评论正文的话题/提及跳转与头像跳主页随之入栈
  @Prop navMode: boolean = false;
  // 举报回调（由 DetailPage 传入，打开 ReportDialog）
  reportCommentHandler: (commentId: number) => void = (_id: number) => {};
  // P1-1 楼中楼：点击评论下「回复」时上报该评论（上层构建回复目标）
  // 参数命名为 cmt 避免与类型 Comment 在 Rollup 中冲突
  onReplyComment: (cmt: Comment) => void = (_cmt: Comment): void => {};
  // 删除成功回调：本组件只 splice 自己的 @Prop 拷贝，父级（详情页）需同步
  // post.comments 与 commentCount，否则计数不减、父级重灌旧数据时已删行复活
  onDeleted: (cmt: Comment) => void = (_cmt: Comment): void => {};
  // 评论点赞本地态：用 Map/Set 保存（@State 顶层替换触发重渲染），避免直接改 ForEach 项不刷新
  @State likedIds: Set<number> = new Set<number>();
  @State upCounts: Map<number, number> = new Map<number, number>();
  // 点赞图标 ReplaceSymbolEffect 播放窗口（按评论 id 集合）：点击后加入、840ms 后移除
  @State likeAnimIds: Set<number> = new Set<number>();
  // 正向段形态标记（按评论 id）：显示点赞目标形态，反向段回退到 isLiked 决定的基础形态
  @State likeMorphIds: Set<number> = new Set<number>();
  // 点击锁（普通成员，按评论 id）：锁跨正反两段，播放窗口内的连点只认第一次
  private likeTapLocks: Set<number> = new Set<number>();
  // 每条评论的播放窗口定时器句柄（正向/反向各一，卸载时统一清理）
  private likeForwardTimers: Map<number, number> = new Map<number, number>();
  private likeReverseTimers: Map<number, number> = new Map<number, number>();

  aboutToDisappear(): void {
    this.likeForwardTimers.forEach((t: number, _key: number): void => {
      clearTimeout(t);
    });
    this.likeReverseTimers.forEach((t: number, _key: number): void => {
      clearTimeout(t);
    });
    this.likeForwardTimers.clear();
    this.likeReverseTimers.clear();
    this.likeTapLocks.clear();
  }

  // 点赞点击：正向段开窗口 + 加锁 → 反向段保持窗口重建（形态回退）→ 840ms 关窗口解锁
  private triggerLike(c: Comment): void {
    const id: number | undefined = c.id;
    if (id === undefined) {
      this.onLike(c);
      return;
    }
    if (this.likeTapLocks.has(id)) {
      return;
    }
    this.likeTapLocks.add(id);
    const anim: Set<number> = new Set<number>(this.likeAnimIds);
    anim.add(id);
    this.likeAnimIds = anim;
    const morph: Set<number> = new Set<number>(this.likeMorphIds);
    morph.add(id);
    this.likeMorphIds = morph;
    const prevForward: number | undefined = this.likeForwardTimers.get(id);
    if (prevForward !== undefined) clearTimeout(prevForward);
    const prevReverse: number | undefined = this.likeReverseTimers.get(id);
    if (prevReverse !== undefined) clearTimeout(prevReverse);
    this.onLike(c);
    const forward: number = setTimeout((): void => {
      this.likeForwardTimers.delete(id);
      // animActive 保持：窗口内形态按 isLiked 回退 → 播放反向交叉过渡
      const back: Set<number> = new Set<number>(this.likeMorphIds);
      back.delete(id);
      this.likeMorphIds = back;
      const reverse: number = setTimeout((): void => {
        const next: Set<number> = new Set<number>(this.likeAnimIds);
        next.delete(id);
        this.likeAnimIds = next;
        this.likeTapLocks.delete(id);
        this.likeReverseTimers.delete(id);
      }, ANIM_REVERSE_MS) as number;
      this.likeReverseTimers.set(id, reverse);
    }, ANIM_FORWARD_MS) as number;
    this.likeForwardTimers.set(id, forward);
  }

  // 删除评论：二次确认 → 调 API → 乐观移除（一级评论删整条，子回复从其父的 replies 中移除）
  private onDeleteComment(c: Comment): void {
    this.getUIContext().showAlertDialog({
      title: '删除评论？',
      message: '删除后不可恢复，确定要删除吗？',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: { value: '确认删除', fontColor: $r('app.color.semantic_red'), action: async (): Promise<void> => {
        try {
          if (c.id !== undefined) {
            await deleteComment(c.id);
          }
          // 乐观移除：一级评论在整个列表中剔除（连带其 replies）；子回复从其父的 replies 中剔除
          const idx: number = this.comments.indexOf(c);
          if (idx >= 0) {
            this.comments.splice(idx, 1);
          } else {
            for (const root of this.comments) {
              const rs = root.replies ?? [];
              const ri: number = rs.indexOf(c);
              if (ri >= 0) {
                rs.splice(ri, 1);
                break;
              }
            }
          }
          safeShowToast(this.getUIContext(), { message: '评论已删除' });
          this.onDeleted(c);
        } catch (e) {
          safeShowToast(this.getUIContext(), { message: (e as Error).message });
        }
      } },
    });
  }

  // 评论作者是否已注销（后端软删匿名化）
  private isDeletedCommentUser(c: Comment): boolean {
    const u = c.user;
    if (u === undefined) {
      return false;
    }
    if (u.deleted === true) {
      return true;
    }
    if (u.nickname === '已注销用户') {
      return true;
    }
    return false;
  }

  // 该条是否为「通知跳转定位」的目标评论（短暂高亮）
  private isHighlighted(c: Comment): boolean {
    return c.id !== undefined && this.highlightCommentId > 0 && c.id === this.highlightCommentId;
  }

  // 取评论当前展示点赞数（优先本地乐观态）
  private commentUp(c: Comment): number {
    if (c.id === undefined) {
      return c.upCount ?? 0;
    }
    if (this.upCounts.has(c.id)) {
      return this.upCounts.get(c.id) ?? 0;
    }
    return c.upCount ?? 0;
  }

  // 当前用户是否已赞该评论（本地态）
  private isLiked(c: Comment): boolean {
    if (c.id === undefined) {
      return false;
    }
    return this.likedIds.has(c.id);
  }

  // 当前应显示的点赞形态：正向段显示点赞目标形态（乐观预览），其余按 isLiked 决定
  private likeDisplayIcon(c: Comment): Resource {
    const liked: boolean = this.isLiked(c);
    const asMorph: boolean = this.likeMorphIds.has(c.id ?? 0) ? !liked : liked;
    return asMorph ? resolveActionIconMorph('like') : resolveActionIcon('like');
  }

  // 评论点赞：乐观更新 + 失败回滚；通过替换 @State 的 Map/Set 触发即时重渲染
  private async onLike(c: Comment): Promise<void> {
    if (c.id === undefined) {
      return;
    }
    const id: number = c.id;
    const base: number = this.commentUp(c);
    const willLike: boolean = !this.isLiked(c);
    const newLiked: Set<number> = new Set<number>(this.likedIds);
    if (willLike) {
      newLiked.add(id);
    } else {
      newLiked.delete(id);
    }
    const newCounts: Map<number, number> = new Map<number, number>(this.upCounts);
    newCounts.set(id, base + (willLike ? 1 : -1));
    this.likedIds = newLiked;
    this.upCounts = newCounts;
    try {
      if (willLike) {
        await upComment(id);
      } else {
        await cancelUpComment(id);
      }
    } catch (e) {
      const rbLiked: Set<number> = new Set<number>(this.likedIds);
      if (willLike) {
        rbLiked.delete(id);
      } else {
        rbLiked.add(id);
      }
      const rbCounts: Map<number, number> = new Map<number, number>(this.upCounts);
      rbCounts.set(id, base);
      this.likedIds = rbLiked;
      this.upCounts = rbCounts;
    }
  }

  // 点击评论者头像跳转其主页（已注销用户不跳转，与 PostCard.goUser 一致）
  private goUser(c: Comment): void {
    if (this.isDeletedCommentUser(c)) {
      return;
    }
    const uid: number | undefined = c.userId ?? c.user?.id;
    if (uid === undefined) {
      return;
    }
    if (this.navMode) {
      const nav: NavPathStack | null = getMainNavStack();
      if (nav !== null) {
        const p: UserProfileNavParams = new UserProfileNavParams();
        p.userId = uid;
        nav.pushPathByName('UserProfile', p);
        return;
      }
    }
    openUserProfile(uid);
    this.getUIContext().getRouter().pushUrl({ url: 'pages/UserProfilePage' });
  }

  // 解析评论头像 URL：优先服务端头像；若该项属于当前登录用户且服务端未带出头像
  // （如刚发完评论服务端尚未回填、或本账号头像仅存于本地登录态），用本地 authAvatar 兜底，
  // 与个人主页（读 authAvatar）保持一致，避免「主页有头像、评论区却显示首字」。
  private commentAvatarUrl(c: Comment): string {
    const remote: string = c.user?.avatar ?? '';
    if (remote.length > 0) {
      return remote;
    }
    if (c.userId !== undefined && c.userId === getUserId()) {
      return getCurrentUser()?.avatar ?? '';
    }
    return '';
  }

  // 评论展示昵称（已注销用户统一展示"已注销用户"）
  private displayName(c: Comment): string {
    return this.isDeletedCommentUser(c) ? '已注销用户' : (c.user?.nickname ?? '匿名用户');
  }

  // 评论者昵称（未注销时取原始昵称，用于回复态「回复 @xxx」）
  private rawName(c: Comment): string {
    return this.isDeletedCommentUser(c) ? '已注销用户' : (c.user?.nickname ?? '匿名用户');
  }

  // 一级评论头像（36）
  @Builder
  avatar(c: Comment) {
    if (this.isDeletedCommentUser(c)) {
      Text('?')
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor('#3A3A3C')
        .fontColor(Color.White)
        .fontSize(14).fontFamily($r('app.string.font_family'))
        .textAlign(TextAlign.Center)
    } else {
      Column() {
        Avatar({
          avatar: this.commentAvatarUrl(c),
          name: c.user?.nickname ?? '匿',
          avatarSize: 36,
        })
      }
      .width(36)
      .height(36)
      .onClick(() => {
        this.goUser(c);
      })
    }
  }

  // 子回复头像（28）
  @Builder
  subAvatar(c: Comment) {
    if (this.isDeletedCommentUser(c)) {
      Text('?')
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor('#3A3A3C')
        .fontColor(Color.White)
        .fontSize(12).fontFamily($r('app.string.font_family'))
        .textAlign(TextAlign.Center)
    } else {
      Column() {
        Avatar({
          avatar: this.commentAvatarUrl(c),
          name: c.user?.nickname ?? '匿',
          avatarSize: 28,
        })
      }
      .width(28)
      .height(28)
      .onClick(() => {
        this.goUser(c);
      })
    }
  }

  // 点赞 + 回复 操作条（一级/子回复共用）
  @Builder
  actionStrip(c: Comment, compact: boolean) {
    Row({ space: 14 }) {
      Row({ space: 2 }) {
        // 重建触发范式：播放窗口内重建 SymbolGlyph，ReplaceSymbolEffect 首次挂载即播 heart↔heart_fill；
        // 窗口按评论 id 隔离（多条评论同时点赞互不串扰）
        if (this.likeAnimIds.has(c.id ?? 0)) {
          SymbolGlyph(this.likeDisplayIcon(c))
            .fontSize(compact ? 12 : 13)
            .fontColor([this.isLiked(c) ? ColorTokens.like : ColorTokens.icon])
            .symbolEffect(new ReplaceSymbolEffect(), true)
        } else {
          SymbolGlyph(this.likeDisplayIcon(c))
            .fontSize(compact ? 12 : 13)
            .fontColor([this.isLiked(c) ? ColorTokens.like : ColorTokens.icon])
        }
        Text(formatCount(this.commentUp(c)))
          .fontSize(compact ? 11 : 12).fontFamily($r('app.string.font_family'))
          .fontColor(this.isLiked(c) ? $r('app.color.ds_like') : $r('app.color.text_secondary'))
      }
      .onClick(() => {
        this.triggerLike(c);
      })
      Text('回复')
        .fontSize(compact ? 11 : 12).fontFamily($r('app.string.font_family'))
        .fontColor($r('app.color.text_secondary'))
        .onClick(() => {
          this.onReplyComment(c);
        })
    }
  }

  // 当前登录用户是否为「本帖子作者」：帖主对自己帖子下的所有评论都有直接删除权
  private isPostAuthor(): boolean {
    const uid: number = getUserId();
    return uid > 0 && this.postAuthorId > 0 && this.postAuthorId === uid;
  }

  // 评论操作菜单（评论作者本人 / 帖主可删除；他人只能举报）
  @Builder
  menuButton(c: Comment) {
    // ⋯ 字符 → 官方符号（P0 图标官方库化：字符符号不属于图标库）
    SymbolGlyph($r('sys.symbol.more'))
      .fontSize(18)
      .fontColor([$r('app.color.text_secondary')])
      .width(32)
      .onClick(() => {
        // 评论作者删自己的评论；帖主删自己帖子下的评论（后端 deleteComment 同步支持两种身份）
        const canDelete: boolean = c.userId === getUserId() || this.isPostAuthor();
        if (canDelete) {
          this.getUIContext().showAlertDialog({
            title: '操作',
            message: '',
            primaryButton: { value: '取消', action: (): void => {} },
            secondaryButton: {
              value: '删除该评论',
              fontColor: $r('app.color.semantic_red'),
              action: (): void => {
                this.onDeleteComment(c);
              },
            },
          });
        } else {
          this.getUIContext().showAlertDialog({
            title: '操作',
            message: '',
            primaryButton: {
              value: '举报该评论',
              fontColor: $r('app.color.semantic_red'),
              action: (): void => {
                if (c.id !== undefined) {
                  this.reportCommentHandler(c.id);
                }
              },
            },
            secondaryButton: { value: '取消', action: (): void => {} },
          });
        }
      })
  }

  // 子回复行：回复 @xxx + 内容 + 操作条
  @Builder
  subRow(r: Comment, parentName: string) {
    Row({ space: 8 }) {
      this.subAvatar(r)
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.displayName(r))
            .fontSize(13).fontFamily($r('app.string.font_family'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
          if (r.isFact === 1) {
            Text('事实补充')
              .fontSize(10).fontFamily($r('app.string.font_family'))
              .fontColor($r('app.color.brand_primary'))
              .border({ width: 0.5, color: $r('app.color.brand_primary') })
              .borderRadius(3)
              .padding({ left: 3, right: 3, top: 0, bottom: 0 })
          }
        }
        // 评论正文（含「回复 @某人：」）走高亮组件：@提及 蓝可点、#话题# 棕可点。
        // 传 comments 自带的 mentions：精确映射到 userId；历史数据为 null 时退回「按昵称全站搜索」。
        HighlightedText({
          text: '回复 @' + parentName + '：' + (r.content ?? ''),
          mentions: r.mentions ?? [],
          navMode: this.navMode,
          fontSize: 14,
          lineHeight: 21,
          maxLines: 3,
        })
        Row({ space: 4 }) {
          Text(timeAgo(r.createdAt))
            .fontSize(11).fontFamily($r('app.string.font_family'))
            .fontColor($r('app.color.text_secondary'))
          this.actionStrip(r, true)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      this.menuButton(r)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .backgroundColor(this.isHighlighted(r) ? $r('app.color.ds_brand_tint') : Color.Transparent)
    .borderRadius(8)
    .id(commentAnchorId(r.id ?? 0))
  }

  build() {
    Column({ space: 12 }) {
      if (this.comments.length === 0) {
        Text('还没有评论，来抢沙发')
          .fontSize(13).fontFamily($r('app.string.font_family'))
          .fontColor($r('app.color.text_secondary'))
      } else {
        ForEach(
          this.comments,
          (c: Comment) => {
            Column({ space: 6 }) {
              Row({ space: 10 }) {
                this.avatar(c)
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.displayName(c))
                      .fontSize(14).fontFamily($r('app.string.font_family'))
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_secondary'))
                    if (c.isFact === 1) {
                      Text('事实补充')
                        .fontSize(11).fontFamily($r('app.string.font_family'))
                        .fontColor($r('app.color.brand_primary'))
                        .border({ width: 0.5, color: $r('app.color.brand_primary') })
                        .borderRadius(4)
                        .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    }
                  }
                  HighlightedText({
                    text: c.content ?? '',
                    mentions: c.mentions ?? [],
                    navMode: this.navMode,
                    fontSize: 15,
                    lineHeight: 22,
                  })
                  Row({ space: 4 }) {
                    Text(timeAgo(c.createdAt))
                      .fontSize(12).fontFamily($r('app.string.font_family'))
                      .fontColor($r('app.color.text_secondary'))
                    this.actionStrip(c, false)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                this.menuButton(c)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)

              // 楼中楼：该一级评论下的全部回复（浅色面板 + 缩进对齐头像内侧）
              // 宽度用 calc 扣除左缩进，避免 100%＋margin 导致右侧溢出、操作按钮丢出屏幕
              if ((c.replies ?? []).length > 0) {
                Column({ space: 8 }) {
                  ForEach(
                    c.replies ?? [],
                    (r: Comment) => {
                      this.subRow(r, c.user?.nickname ?? '该条评论')
                    },
                    (r: Comment) => 'r' + (r.id?.toString() ?? '')
                  )
                }
                .width('calc(100% - 46vp)')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                .backgroundColor($r('app.color.card_bg'))
                .borderRadius(10)
                .margin({ top: 4, left: 46 })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .backgroundColor(this.isHighlighted(c) ? $r('app.color.ds_brand_tint') : Color.Transparent)
            .borderRadius(10)
            .id(commentAnchorId(c.id ?? 0))
          },
          (c: Comment) => c.id?.toString() ?? ''
        )
      }
    }
    .width('100%')
  }
}