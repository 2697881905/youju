// 系统通知页：三类互动视图之外的 system 消息收纳处。
// 进入页不再自动标读；底部「全部已读」由用户主动触发。
// 点「删除」进入多选态，每条尾部使用系统 Checkbox，底部切换为「删除 / 全选」。
import { NotificationItem } from '../models/types';
import { listNotifications, markNotificationRead, getUnreadCount, deleteNotifications } from '../services/api';
import { getToken, getIsAdmin } from '../utils/auth';
import { openPostDetail, openPostDetailAtComment } from '../utils/nav';
import { timeAgo } from '../utils/format';
import { notifIconRes } from '../utils/actionIcons';
import { buildPageTransition } from '../utils/styles';
import { safeShowToast } from '../utils/toast';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions, TitleBarContentOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, buildGlassTitleBarStyle, GlassTitleRow, HDS_MINI_BAR_ROW_VP } from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { Reveal } from '../design/motion/Reveal';
import { ColorTokens } from '../design/tokens/color';
import { IconTokens } from '../design/tokens/icon';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { RadiusTokens } from '../design/tokens/radius';
import { TypeTokens } from '../design/tokens/type';
import { isSystemMaterialActive, NoticeBarMaterialModifier } from '../utils/immersiveMaterial';


const PAGE_SIZE: number = 50;
// 底栏几何 = 系统「信息」App 通知页底栏真机实测（2026-11-29 dumpLayout，逐层）：
// 背板 176×56、侧 padding 12、两颗 Button 等宽铺满零间隙、内层按压面内缩 2、图标 24、图标-文字间距 2。
// 这些值在系统件里没有共享 token（HdsActionBar 是纯图标栏、无文字 label，信息 App 也未用它），
// 故本页自立常量并钉住实测出处；改任一项前先复量信息 App。
const NOTICE_BOTTOM_BAR_WIDTH_VP: number = 176;
const NOTICE_BOTTOM_BAR_HEIGHT_VP: number = 56;
const NOTICE_BAR_SIDE_PADDING_VP: number = 12;
const NOTICE_ACTION_PRESS_INSET_VP: number = 2;
const NOTICE_ACTION_ICON_GAP_VP: number = 2;
const NOTICE_BAR_BLUR_RADIUS_VP: number = 40;


@Entry
@Component
export struct SystemNoticePage {
  @State list: NotificationItem[] = [];
  @State loading: boolean = true;
  @State error: string = '';
  @State refreshing: boolean = false;
  @State selecting: boolean = false;
  @State selectedIds: number[] = [];
  @State deleting: boolean = false;
  @State markingAll: boolean = false;
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  @StorageLink('bottomBarInsetVp') bottomBarInset: number = 0;
  private pageScroller: Scroller = new Scroller();

  private isReportCenterItem(item: NotificationItem): boolean {
    if (item.pinned !== true) {
      return false;
    }
    const content: string = item.content ?? '';
    return content.startsWith('举报中心') || content.includes('收到新举报');
  }

  private isVisibleNotice(item: NotificationItem): boolean {
    if (item.type !== 'system') {
      return false;
    }
    return !(getIsAdmin() && this.isReportCenterItem(item));
  }

  aboutToAppear(): void {
    if (getToken() === '') {
      this.getUIContext().getRouter().back();
      return;
    }
    this.load();
  }

  async load(): Promise<void> {
    this.loading = true;
    this.error = '';
    try {
      const res = await listNotifications(1, PAGE_SIZE, 'system');
      this.list = res.list.filter((it: NotificationItem): boolean => this.isVisibleNotice(it));
      this.loading = false;
    } catch (e) {
      this.error = (e as Error).message || '加载失败';
      this.loading = false;
    }
  }

  private hasUnread(): boolean {
    return this.list.some((it: NotificationItem): boolean => it.read !== true);
  }

  private selectedCount(): number {
    return this.selectedIds.length;
  }

  private allSelected(): boolean {
    return this.list.length > 0 && this.selectedIds.length === this.list.length;
  }

  private isSelected(id: number): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  private setSelected(id: number, selected: boolean): void {
    if (id <= 0) {
      return;
    }
    if (selected) {
      if (this.selectedIds.indexOf(id) < 0) {
        this.selectedIds = this.selectedIds.concat([id]);
      }
    } else {
      this.selectedIds = this.selectedIds.filter((selectedId: number): boolean => selectedId !== id);
    }
  }

  private toggleSelection(item: NotificationItem): void {
    if (item.id === undefined) {
      return;
    }
    this.setSelected(item.id, !this.isSelected(item.id));
  }

  private enterSelection(): void {
    if (this.list.length === 0 || this.deleting) {
      return;
    }
    this.selectedIds = [];
    this.selecting = true;
  }

  private exitSelection(): void {
    this.selecting = false;
    this.selectedIds = [];
  }

  private toggleSelectAll(): void {
    if (this.allSelected()) {
      this.selectedIds = [];
      return;
    }
    const ids: number[] = [];
    for (const item of this.list) {
      if (item.id !== undefined) {
        ids.push(item.id);
      }
    }
    this.selectedIds = ids;
  }

  private primaryActionEnabled(): boolean {
    if (this.deleting || this.markingAll) {
      return false;
    }
    return this.selecting ? this.selectedCount() > 0 : this.hasUnread();
  }

  private secondaryActionEnabled(): boolean {
    return !this.deleting && !this.markingAll && this.list.length > 0;
  }

  private async markAllRead(): Promise<void> {
    const unreadIds: number[] = [];
    const next: NotificationItem[] = [];
    for (const it of this.list) {
      if (it.read !== true && it.id !== undefined) {
        unreadIds.push(it.id);
        next.push({
          id: it.id,
          type: it.type,
          actor: it.actor,
          postId: it.postId,
          commentId: it.commentId,
          content: it.content,
          read: true,
          pinned: it.pinned ?? false,
          createdAt: it.createdAt,
        });
      } else {
        next.push(it);
      }
    }
    if (unreadIds.length === 0) {
      return;
    }
    this.list = next;
    for (const id of unreadIds) {
      try {
        await markNotificationRead(id);
      } catch (e) {
        // 已读失败不影响本次阅读，下次进页重试。
      }
    }
    try {
      const res = await getUnreadCount();
      AppStorage.setOrCreate('unreadMessageCount', res.count);
    } catch (e) {
      // 红点计数刷新失败不阻断本页。
    }
    this.bumpRefreshSignal();
  }

  private async onMarkAllPressed(): Promise<void> {
    if (this.markingAll || !this.hasUnread()) {
      return;
    }
    this.markingAll = true;
    try {
      await this.markAllRead();
      safeShowToast(this.getUIContext(), { message: '已全部标为已读' });
    } finally {
      this.markingAll = false;
    }
  }

  private async deleteSelected(): Promise<void> {
    if (this.deleting || this.selectedCount() === 0) {
      return;
    }
    this.deleting = true;
    try {
      const result = await deleteNotifications(this.selectedIds);
      this.exitSelection();
      await this.load();
      this.bumpRefreshSignal();
      safeShowToast(this.getUIContext(), { message: '已删除 ' + String(result.count) + ' 条通知' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    } finally {
      this.deleting = false;
    }
  }

  private bumpRefreshSignal(): void {
    const cur: number = (AppStorage.get<number>('systemNoticeRefreshSignal') ?? 0) as number;
    AppStorage.setOrCreate('systemNoticeRefreshSignal', cur + 1);
  }

  private onRowClick(item: NotificationItem): void {
    if (item.postId === undefined || item.postId === null) {
      return;
    }
    const cid: number | null | undefined = item.commentId;
    if (cid !== undefined && cid !== null && cid > 0) {
      openPostDetailAtComment(String(item.postId), cid);
    } else {
      openPostDetail(String(item.postId));
    }
    this.getUIContext().getRouter().pushUrl({ url: 'pages/DetailPage' });
  }

  private titleBarOptions(): HdsNavigationTitleBarOptions {
    if (this.selecting) {
      const content: TitleBarContentOptions = {
        backIcon: {
          icon: $r('sys.symbol.xmark'),
          label: '退出选择',
          action: (): void => { this.exitSelection(); },
        },
        stackBuilder: (): void => { this.titleRow(); },
      } as TitleBarContentOptions;
      return {
        content: content,
        style: buildGlassTitleBarStyle(),
        avoidLayoutSafeArea: true,
        enableComponentSafeArea: false,
      };
    }
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.titleRow(); },
    });
  }

  private titleText(): string {
    if (!this.selecting) {
      return '系统通知';
    }
    return this.selectedCount() > 0 ? '已选择 ' + String(this.selectedCount()) + ' 项' : '未选择';
  }

  @Builder
  titleRow(): void {
    GlassTitleRow({ title: this.titleText(), serif: false })
  }

  private refresh(): void {

    this.refreshing = true;
    this.load().finally((): void => {
      this.refreshing = false;
    });
  }

  @Builder
  noticeRow(item: NotificationItem) {
    Row({ space: SpaceTokens.item }) {
      SymbolGlyph(notifIconRes('system'))
        .fontSize(IconTokens.empty)
        .fontColor([ColorTokens.icon])
      Column({ space: SpaceTokens.xs }) {
        Text(item.content ?? '')
          .fontSize(TypeTokens.body.size)
          .fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.headline.weight)
          .lineHeight(TypeTokens.body.lineHeight)
          .letterSpacing(TypeTokens.body.tracking)
          .fontColor(ColorTokens.primary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Column({ space: SpaceTokens.xs }) {
        Text(timeAgo(item.createdAt))
          .fontSize(TypeTokens.overline.size)
          .fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.caption.weight)
          .lineHeight(TypeTokens.overline.lineHeight)
          .letterSpacing(TypeTokens.overline.tracking)
          .fontColor(ColorTokens.tertiary)
          .maxLines(1)
        if (this.selecting) {
          Checkbox()
            .select(item.id !== undefined && this.isSelected(item.id))
            .selectedColor(ColorTokens.brand)
            .width(20)
            .height(20)
            .onChange((value: boolean): void => {
              if (item.id !== undefined) {
                this.setSelected(item.id, value);
              }
            })
        } else {
          Circle({ width: SpaceTokens.sm, height: SpaceTokens.sm })
            .fill(ColorTokens.danger)
            .opacity(item.read !== true ? 1 : 0)
        }
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding({ top: SpaceTokens.item, bottom: SpaceTokens.item })
    .alignItems(VerticalAlign.Center)
    .onClick((): void => {
      if (this.selecting) {
        this.toggleSelection(item);
      } else {
        this.onRowClick(item);
      }
    })
    Divider()
      .height(LayoutTokens.hairlineWidth)
      .color(ColorTokens.separator)
      .margin({ left: IconTokens.empty + SpaceTokens.item })
  }

  @Builder
  stateArea(): void {
    if (this.loading && this.list.length === 0) {
      Column() {
        LoadingProgress().width(IconTokens.empty).height(IconTokens.empty)
        Text('加载中…')
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.callout.weight)
          .lineHeight(TypeTokens.callout.lineHeight)
          .letterSpacing(TypeTokens.callout.tracking)
          .fontColor(ColorTokens.secondary)
          .margin({ top: SpaceTokens.md })
      }
      .width('100%')
      .padding({ top: SpaceTokens.x3l, bottom: SpaceTokens.x3l })
      .justifyContent(FlexAlign.Center)
    } else if (this.error !== '' && this.list.length === 0) {
      EmptyState({
        title: '加载失败',
        message: this.error,
        actionLabel: '重试',
        onAction: (): void => { this.load(); },
      })
    } else if (this.list.length === 0) {
      EmptyState({
        title: '暂无系统通知',
        message: '审核结果与举报处理进度会显示在这里',
      })
    } else {
      Column({ space: SpaceTokens.none }) {
        ForEach(
          this.list,
          (item: NotificationItem) => {
            Reveal({ index: 0 }) {
              this.noticeRow(item)
            }
          },
          (item: NotificationItem): string => String(item.id ?? 0) + (item.read ? '-r' : '-u') +
            (this.selecting ? '-s' : '-n') + (item.id !== undefined && this.isSelected(item.id) ? '-c' : '-o'),
        )
      }
      .width('100%')
      .constraintSize({ minHeight: '100%' })
    }
  }

  // 底栏 = 系统「信息」App 通知页底栏真机逐层复刻（2026-11-29 dumpLayout）：
  // 背板 Row 176×56 + 侧 padding 12；两颗官方 Button 等宽铺满内宽、零间隙；
  // 外层 Button 满背板高、stateEffect 关，承载点击与可访问性文本；
  // 内层 Button 靠外层 padding 内缩 2vp、stateEffect 开，作按压态面；
  // 内容 Column = 图标 24 + 间距 2 + navLabel。禁用态 = enabled(false) + tertiary 灰。
  @Builder
  bottomBar(): void {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Column({ space: NOTICE_ACTION_ICON_GAP_VP }) {
            SymbolGlyph(this.selecting ? $r('sys.symbol.trash') : $r('sys.symbol.checkmark_square_on_square'))
              .fontSize(IconTokens.tabBar)
              .fontColor([this.primaryActionEnabled() ? ColorTokens.primary : ColorTokens.tertiary])
            Text(this.selecting ? '删除' : (this.markingAll ? '标记中…' : '全部已读'))
              .fontSize(TypeTokens.navLabel.size)
              .fontFamily(TypeTokens.fontFamily)
              .fontColor(this.primaryActionEnabled() ? ColorTokens.primary : ColorTokens.tertiary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderWidth(0)
        .borderRadius(RadiusTokens.lg)
        // onClick 挂在接收触摸的内层 Button：内层是系统件、自带点按识别器，
        // 挂外层要依赖点击向外传递，不稳妥。
        .enabled(this.primaryActionEnabled())
        .onClick((): void => {
          if (this.selecting) {
            this.deleteSelected();
          } else {
            this.onMarkAllPressed();
          }
        })
      }
      .layoutWeight(1)
      .height('100%')
      .padding(NOTICE_ACTION_PRESS_INSET_VP)
      .backgroundColor(Color.Transparent)
      .borderWidth(0)
      .enabled(this.primaryActionEnabled())
      .accessibilityText(this.selecting ? '删除' : '全部已读')

      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Button({ type: ButtonType.Normal, stateEffect: true }) {
          Column({ space: NOTICE_ACTION_ICON_GAP_VP }) {
            SymbolGlyph(this.selecting ? $r('sys.symbol.checkmark_square_on_square') : $r('sys.symbol.trash'))
              .fontSize(IconTokens.tabBar)
              .fontColor([this.secondaryActionEnabled() ? ColorTokens.primary : ColorTokens.tertiary])
            Text(this.selecting ? (this.allSelected() ? '取消全选' : '全选') : '删除')
              .fontSize(TypeTokens.navLabel.size)
              .fontFamily(TypeTokens.fontFamily)
              .fontColor(this.secondaryActionEnabled() ? ColorTokens.primary : ColorTokens.tertiary)
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderWidth(0)
        .borderRadius(RadiusTokens.lg)
        .enabled(this.secondaryActionEnabled())
        .onClick((): void => {
          if (this.selecting) {
            this.toggleSelectAll();
          } else {
            this.enterSelection();
          }
        })
      }
      .layoutWeight(1)
      .height('100%')
      .padding(NOTICE_ACTION_PRESS_INSET_VP)
      .backgroundColor(Color.Transparent)
      .borderWidth(0)
      .enabled(this.secondaryActionEnabled())
      .accessibilityText(this.selecting ? '全选' : '删除')
    }
    .width(NOTICE_BOTTOM_BAR_WIDTH_VP)
    .height(NOTICE_BOTTOM_BAR_HEIGHT_VP)
    .padding({ left: NOTICE_BAR_SIDE_PADDING_VP, right: NOTICE_BAR_SIDE_PADDING_VP })
    .margin({ bottom: this.bottomBarInset + SpaceTokens.md })
    .borderRadius(RadiusTokens.pill)
    // 材质双轨：API 26+ 走沉浸光感 THIN 档（NoticeBarMaterialModifier，场景规范「底部悬浮」），
    // 生效时撤掉自绘模糊与兜底色让位给系统材质（官方 FAQ：背景模糊会遮挡材质效果）；
    // 门禁不通过回退信息App同款高透光配方：backgroundEffect 纯高斯 + 8% scrim
    // （backgroundBlurStyle 深色暗罩会把 scrim 与透光一起压没，#F028282C 实测只 +4 阶）。
    .attributeModifier(new NoticeBarMaterialModifier())
    .backgroundEffect({ radius: isSystemMaterialActive() ? 0 : NOTICE_BAR_BLUR_RADIUS_VP })
    .backgroundColor(isSystemMaterialActive() ? Color.Transparent : ColorTokens.noticeBarSurface)
    .border({ width: LayoutTokens.glassBorderWidth, color: ColorTokens.barBorder, style: BorderStyle.Solid })
    .clip(true)
  }

  build() {
    // Dock 同款通道：全宽玻璃条作为根 Stack 底部子节点（width('100%') 相对 Stack 恒可靠，
    // 不走 .overlay——overlay wrap 容器下百分比宽度曾退化成内容宽）。
    Stack({ alignContent: Alignment.Bottom }) {
      HdsNavigation() {
        Stack() {
          Refresh({ refreshing: $$this.refreshing, offset: 80, friction: 48 }) {
            Scroll(this.pageScroller) {
              Column() {
                this.stateArea()
              }
              .width('100%')
              .constraintSize({ minHeight: '100%' })
              .justifyContent(this.loading || this.list.length === 0 ? FlexAlign.Center : FlexAlign.Start)
                .padding({
                  top: this.statusBarHeight + HDS_MINI_BAR_ROW_VP,
                  left: SpaceTokens.pageCompact,
                  right: SpaceTokens.pageCompact,
                  bottom: NOTICE_BOTTOM_BAR_HEIGHT_VP + SpaceTokens.md + this.bottomBarInset,
                })
            }
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .width('100%')
            .height('100%')
            .scrollBar(BarState.Off)
          }
          .onRefreshing((): void => { this.refresh(); })
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .height('100%')
      }
      .mode(NavigationMode.Stack)
      .titleMode(HdsNavigationTitleMode.MINI)
      .titleBar(this.titleBarOptions())
      .bindToScrollable([this.pageScroller])
      .clip(false)
      .width('100%')
      .height('100%')
      .backgroundColor(ColorTokens.canvas)

      this.bottomBar()

    }
    .width('100%')
    .height('100%')
    .transition(buildPageTransition())
  }
}
