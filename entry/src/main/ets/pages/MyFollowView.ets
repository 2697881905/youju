import { FollowUser } from '../models/types';
import { listFollowing, listFollowers, followUser, unfollowUser, resolveDisplayImageUrl } from '../services/api';
import { safeShowToast } from '../utils/toast';
import { buildPageTransition } from '../utils/styles';
import { SpaceTokens } from '../design/tokens/space';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, GlassTitleRow, GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { resolveActionIcon } from '../utils/actionIcons';
import { openUserProfile, takeFollowListIntent } from '../utils/nav';
import { getMainNavStack, UserProfileNavParams } from '../utils/navigationTransition';
import { getUserId } from '../utils/auth';
import { fixedThemeBarStyle } from '../utils/systemBar';

// 我的关注/粉丝「主体视图」：router 壳（pages/MyFollowPage）与 Navigation 壳
// （pages/MyFollowDestination）共用。差异点收敛为注入回调：
// - navMode=true（Navigation 壳）：返回走 onBack，进入主页走 navStack.pushPathByName；
// - navMode=false（router 壳）：保持原 router 行为（router.back / router.pushUrl）。
@Component
export struct MyFollowView {
  // —— 壳注入（Navigation 壳 pages/MyFollowDestination 使用）——
  @Prop navMode: boolean = false;
  onBack?: () => void = undefined;     // Navigation 壳：navStack.pop()
  @State mode: string = 'following';
  @State targetId: number = 0;
  @State list: FollowUser[] = [];
  @State page: number = 1;
  @State loading: boolean = false;
  @State finished: boolean = false;
  @State isRefreshing: boolean = false;
  @State error: string = '';
  @State ready: boolean = false;
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  private pageScroller: Scroller = new Scroller();

  // 统一返回入口：Navigation 壳走 onBack（navStack.pop），router 壳走普通返回
  private backAction(): void {
    if (this.onBack !== undefined) {
      this.onBack();
      return;
    }
    this.getUIContext().getRouter().back();
  }

  aboutToAppear(): void {
    // 登录闸门：关注/粉丝是「我的人际关系」，未登录进来只会是「加载失败」空壳。
    // 用 replaceUrl 把本页从路由栈里替换掉 —— 取消登录返回时落到**入口页**（我的页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    this.resolveParams();
    this.loadAll();
  }

  private resolveParams(): void {
    const intent = takeFollowListIntent();
    if (intent !== null) {
      this.targetId = intent.userId;
      this.mode = intent.mode;
    }
  }

  async loadAll(): Promise<void> {
    this.ready = false;
    await this.refresh();
    this.ready = true;
  }

  async refresh(): Promise<void> {
    this.page = 1;
    this.finished = false;
    await this.fetch(true);
  }

  async loadMore(): Promise<void> {
    if (this.finished || this.loading || this.isRefreshing) {
      return;
    }
    this.page += 1;
    await this.fetch(false);
  }

  // 请求序号：每次发起自增；响应回来时若序号已落后则整体丢弃（最后一次发起的请求生效）。
  // 与 HomeTab.fetch 同一竞态（提审审计 P1-3）：加载更多在途时触发下拉刷新，旧实现
  // refresh 先重置 page=1 再被 if (this.loading) return 静默丢弃 → 分页错位。
  private fetchSeq: number = 0;

  private async fetch(reset: boolean): Promise<void> {
    const seq: number = ++this.fetchSeq;
    if (this.targetId === 0) {
      // 导航意图丢失（takeFollowListIntent 返回 null）时不发无效请求，并给出明确失败态：
      // 否则渲染会落到空态「这里还什么都没有」，让用户误以为自己没有关注/粉丝。
      // 序号已自增：作废在途请求，同时退出加载态（否则 loading 卡死）。
      this.loading = false;
      this.error = '页面参数缺失，请返回重新进入';
      return;
    }
    this.loading = true;
    this.error = '';
    try {
      const res = this.mode === 'following'
        ? await listFollowing(this.targetId, this.page, 20)
        : await listFollowers(this.targetId, this.page, 20);
      if (seq !== this.fetchSeq) {
        return; // 过期响应：期间已有更新的请求发起，整体丢弃
      }
      const data: FollowUser[] = res.list;
      if (reset) {
        this.list = data;
      } else {
        this.list = this.list.concat(data);
      }
      if (data.length < 20) {
        this.finished = true;
      }
    } catch (e) {
      if (seq !== this.fetchSeq) {
        return; // 过期请求的失败不覆盖新请求的状态
      }
      // 分页回滚：loadMore 先 +1 再请求，失败不回滚会让失败那一页被静默跳过
      // （error 只在列表为空时可见，非空列表下用户无感知）
      if (!reset && this.page > 1) {
        this.page -= 1;
      }
      this.error = (e as Error).message;
    } finally {
      // 只有仍是「当前请求」才有资格退出加载态
      if (seq === this.fetchSeq) {
        this.loading = false;
      }
    }
  }

  // 关注/取关（乐观更新，避免对象展开，用显式拷贝）
  private updatedItem(item: FollowUser, isFollowing: boolean): FollowUser {
    return {
      id: item.id,
      nickname: item.nickname,
      avatar: item.avatar,
      bio: item.bio,
      isFollowing: isFollowing,
    };
  }

  async onToggle(item: FollowUser): Promise<void> {
    if (item.id === undefined) {
      return;
    }
    if (item.isFollowing) {
      this.getUIContext().showAlertDialog({
        title: '取消关注',
        message: '确定不再关注 ' + (item.nickname !== '' ? item.nickname : '') + ' 吗？',
        primaryButton: { value: '取消', action: (): void => {} },
        secondaryButton: {
          value: '取消关注',
          fontColor: $r('app.color.semantic_red'),
          action: (): void => {
            this.doToggle(item);
          },
        },
      });
    } else {
      await this.doToggle(item);
    }
  }

  async doToggle(item: FollowUser): Promise<void> {
    if (item.id === undefined) {
      return;
    }
    const id: number = item.id;
    const willFollow: boolean = !item.isFollowing;
    const updated: FollowUser[] = [];
    for (let i = 0; i < this.list.length; i++) {
      const curId: number | undefined = this.list[i].id;
      if (curId === id) {
        updated.push(this.updatedItem(this.list[i], willFollow));
      } else {
        updated.push(this.list[i]);
      }
    }
    this.list = updated;
    try {
      if (willFollow) {
        await followUser(id);
      } else {
        await unfollowUser(id);
      }
    } catch (e) {
      const reverted: FollowUser[] = [];
      for (let i = 0; i < this.list.length; i++) {
        const curId: number | undefined = this.list[i].id;
        if (curId === id) {
          reverted.push(this.updatedItem(this.list[i], !willFollow));
        } else {
          reverted.push(this.list[i]);
        }
      }
      this.list = reverted;
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  private goProfile(item: FollowUser): void {
    if (item.id === undefined) {
      return;
    }
    openUserProfile(item.id);
    if (this.navMode) {
      const nav: NavPathStack | null = getMainNavStack();
      if (nav !== null) {
        const p: UserProfileNavParams = new UserProfileNavParams();
        p.userId = item.id;
        nav.pushPathByName('UserProfile', p);
        return;
      }
    }
    this.getUIContext().getRouter().pushUrl({ url: 'pages/UserProfilePage', params: { userId: String(item.id) } });
  }

  private titleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.backAction(); },
      stackBuilder: (): void => { this.titleRow(); },
    });
  }

  @Builder
  titleRow() {
    GlassTitleRow({ title: this.mode === 'following' ? '我的关注' : '我的粉丝', serif: true })
  }

  build() {
    HdsNavigation() {
      Column() {
      if (!this.ready) {
        Column() {
          LoadingProgress().width(28).height(28);
          Text('加载中…').fontSize(13).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary')).margin({ top: 10 });
        }
        .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
      } else if (this.list.length === 0) {
        Column() {
          EmptyState({
            icon: this.error ? resolveActionIcon('warning') : $r('app.media.empty_inbox'),
            title: this.error ? '加载失败' : '这里还什么都没有',
            message: this.error ? this.error : '',
            actionLabel: this.error ? '重试' : '',
            onAction: (): void => { this.refresh(); },
          })
        }
        .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
      } else {
        Refresh({ refreshing: $$this.isRefreshing }) {
        List({ scroller: this.pageScroller }) {
          // MINI 标题栏穿底：列表首位占位让出「状态栏 + 栏体」
          ListItem() {
            GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
          }
          ForEach(this.list, (item: FollowUser) => {
            ListItem() {
              Row({ space: 12 }) {
                if (item.avatar) {
                  Image(resolveDisplayImageUrl(item.avatar)).width(44).height(44).borderRadius(22).objectFit(ImageFit.Cover);
                } else {
                  Text((item.nickname !== '' ? item.nickname : '?').charAt(0))
                    .width(44).height(44).borderRadius(22).fontSize(18).fontFamily($r('app.string.font_family')).fontColor($r('app.color.ds_on_brand'))
                    .backgroundColor($r('app.color.ds_brand_solid')).textAlign(TextAlign.Center);
                }
                Column({ space: 4 }) {
                  Text(item.nickname).fontSize(15).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_primary'));
                  if (item.bio) {
                    Text(item.bio).fontSize(12).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis });
                  }
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .onClick(() => {
                  this.goProfile(item);
                });

                Button(item.isFollowing ? '已关注' : '回关')
                  .height(32).borderRadius(16).padding({ left: 16, right: 16 })
                  .backgroundColor(item.isFollowing ? $r('app.color.card_bg') : $r('app.color.ds_brand_solid'))
                  .fontColor(item.isFollowing ? $r('app.color.text_primary') : $r('app.color.ds_on_brand'))
                  .onClick(() => {
                    this.onToggle(item);
                  });
              }
              .width('100%').padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 12, bottom: 12 });
            }
          }, (item: FollowUser) => (item.id !== undefined ? item.id.toString() : '') + '-' + (item.isFollowing ? '1' : '0'));
        }
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .width('100%').height('100%')
        .onReachEnd(() => { this.loadMore(); })
        .scrollBar(BarState.Off);
        }
        .layoutWeight(1).width('100%')
        .onRefreshing(() => { this.refresh().finally(() => { this.isRefreshing = false; }); })
      }
      }
      .width('100%').height('100%')
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.titleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_primary'))
    .transition(buildPageTransition())
  }
}
