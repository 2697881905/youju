// 收藏夹内帖子列表页：分页展示夹内收藏的帖子（复用 PostCard 网格），支持取消收藏 / 移入其他收藏夹
// 顶栏驻留 HdsNavigation，返回键走官方 content.backIcon（40vp 玻璃圆，与详情页同一套栏级材质）。
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, GlassTitleRow, GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { SpaceTokens } from '../design/tokens/space';
import { resolveActionIcon } from '../utils/actionIcons';
import { listFolderPosts, cancelBookmarkPost, listBookmarkFolders, createBookmarkFolder, moveBookmarkFolder} from '../services/api';
import { Post, BookmarkFolderItem } from '../models/types';
import { PostCard } from '../components/PostCard';
import { openPostDetail } from '../utils/nav';
import { safeShowToast } from '../utils/toast';
import { FolderPickDialog } from '../components/FolderPickDialog';
import { FolderNameDialog } from '../components/FolderNameDialog';
import { getUserId } from '../utils/auth';
import { gridColumnsForBreakpoint } from '../utils/responsive';
import { AppModalController } from '../utils/modal';
import { ComponentContent } from '@kit.ArkUI';
import { fixedThemeBarStyle } from '../utils/systemBar';

// —— 移动收藏夹弹窗参数对象（ComponentContent 需要「全局 @Builder + class 参数」，回调闭包
// 捕获宿主 this 在 open 时构造；关闭走 closeCustomDialog(content) 同步可靠，不依赖
// dialogId——其 Promise 真机在弹窗关闭时才回填，2026-11-25 双层弹窗实锤）——
export class MovePickDialogParams {
  folders: BookmarkFolderItem[] = [];
  onPick: (folderId: number) => void = (_f: number) => {};
  onNewFolder: () => void = (): void => {};
  onClose: () => void = (): void => {};
}

export class MoveNameDialogParams {
  onSubmit: (name: string) => void = (_n: string) => {};
  onClose: () => void = (): void => {};
}

@Builder
function movePickDialogBuilder(p: MovePickDialogParams) {
  FolderPickDialog({
    folders: p.folders,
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

@Builder
function moveNameDialogBuilder(p: MoveNameDialogParams) {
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

@Entry
@Component
export struct BookmarkFolderDetailPage {
  // 独立 @Entry 页无主框架顶部安全区：读全局状态栏高度，标题栏避让不顶到屏幕外
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  @StorageProp('currentBreakpoint') currentBreakpoint: string = 'sm';
  @State folderId: number = 0;
  @State folderName: string = '';
  @State posts: Post[] = [];
  @State page: number = 1;
  @State loading: boolean = false;
  @State finished: boolean = false;
  @State ready: boolean = false;
  @State error: string = '';
  @State moveFolders: BookmarkFolderItem[] = [];
  private moveTarget: Post | null = null;
  private movePickModal: AppModalController = new AppModalController();
  private moveNameModal: AppModalController = new AppModalController();
  // 顶栏渐变模糊的滚动源
  private pageScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    // 登录闸门：收藏夹内容属于「我自己的数据」，未登录进来只会是「加载失败」空壳。
    // 用 replaceUrl 把本页从路由栈里替换掉 —— 取消登录返回时落到**入口页**（我的页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    const params = this.getUIContext().getRouter().getParams() as Record<string, string> | undefined;
    this.folderId = Number(params?.folderId ?? 0);
    this.folderName = params?.folderName ?? '收藏夹';
    // 参数可能缺失（router.getParams() 在 API 24 不稳定）→ 统一交给 load() 进可重试的失败态，
    // 绝不能留在「ready 仍为 false」的初始分支，否则会永久停在「加载中…」且没有出口。
    this.load(true);
  }

  private async load(reset: boolean): Promise<void> {
    // 参数非法（NaN / <= 0）时不发无效请求，直接进可重试的失败态。
    // 注意用 !(x > 0) 而非 x <= 0，这样 NaN 也会被判为非法。
    if (!(this.folderId > 0)) {
      this.loading = false;
      this.ready = true;
      this.error = '收藏夹参数缺失，请返回重新进入';
      return;
    }
    if (!reset && (this.loading || this.finished)) {
      return;
    }
    this.loading = true;
    if (reset) {
      this.page = 1;
      this.finished = false;
      this.posts = [];
    }
    try {
      const res = await listFolderPosts(this.folderId, this.page, 20);
      if (reset) {
        this.posts = res.list;
      } else {
        this.posts = this.posts.concat(res.list);
      }
      if (res.list.length < 20) {
        this.finished = true;
      }
      this.page += 1;
      this.ready = true;
      this.error = '';
    } catch (e) {
      this.error = (e as Error).message;
      this.ready = true;
    } finally {
      this.loading = false;
    }
  }

  private onReachEnd(): void {
    this.load(false);
  }

  private goDetail(p: Post): void {
    if (p.id !== undefined) {
      openPostDetail(String(p.id));
      this.getUIContext().getRouter().pushUrl({ url: 'pages/DetailPage' });
    }
  }

  // 取消收藏：从列表移除
  private onUnbookmark(p: Post): void {
    if (p.id === undefined) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '取消收藏？',
      message: '取消后该帖将从当前收藏夹移除',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: {
        value: '确认取消',
        fontColor: $r('app.color.semantic_red'),
        action: async (): Promise<void> => {
          try {
            await cancelBookmarkPost(p.id ?? 0);
            const idx: number = this.posts.indexOf(p);
            if (idx >= 0) {
              this.posts.splice(idx, 1);
            }
            safeShowToast(this.getUIContext(), { message: '已取消收藏' });
          } catch (e) {
            safeShowToast(this.getUIContext(), { message: (e as Error).message });
          }
        },
      },
    });
  }

  // 移入其他收藏夹：加载收藏夹列表 → 弹选择弹窗（排除当前夹）
  private async onMoveTo(p: Post): Promise<void> {
    if (p.id === undefined) {
      return;
    }
    this.moveTarget = p;
    try {
      const folders = await listBookmarkFolders();
      this.moveFolders = folders;
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '收藏夹加载失败，请稍后重试' });
      return;
    }
    const params: MovePickDialogParams = new MovePickDialogParams();
    params.folders = this.moveFolders;
    params.onPick = (folderId: number): void => { this.onMovePick(folderId); };
    params.onNewFolder = (): void => { this.openMoveNewFolder(); };
    params.onClose = (): void => { this.movePickModal.close(); };
    const content: ComponentContent<MovePickDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(movePickDialogBuilder), params);
    this.movePickModal.openContent(this.getUIContext(), content, { onDismiss: (): void => { this.movePickModal.close(); } });
  }

  // 选择目标夹：folderId=0 移出收藏夹；=当前夹 则无变化
  private async onMovePick(folderId: number): Promise<void> {
    const target = this.moveTarget;
    if (target === null || target.id === undefined) {
      return;
    }
    if (folderId === this.folderId) {
      safeShowToast(this.getUIContext(), { message: '已在当前收藏夹' });
      return;
    }
    if (folderId > 0) {
      // 目标夹已存在：仅允许移动到其他收藏夹，移出收藏夹走 folderId=0
      await this.move(target.id, folderId);
    } else {
      await this.move(target.id, 0);
    }
  }

  private async move(postId: number, folderId: number): Promise<void> {
    try {
      await moveBookmarkFolder(postId, folderId);
      const target = this.moveTarget;
      if (target !== null) {
        const idx: number = this.posts.indexOf(target);
        if (idx >= 0) {
          this.posts.splice(idx, 1);
        }
      }
      safeShowToast(this.getUIContext(), { message: folderId > 0 ? '已移入收藏夹' : '已移出收藏夹' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    } finally {
      this.moveTarget = null;
    }
  }

  // 新建收藏夹并移入
  private openMoveNewFolder(): void {
    const params: MoveNameDialogParams = new MoveNameDialogParams();
    params.onSubmit = (name: string): void => { this.onCreateMoveFolder(name); };
    params.onClose = (): void => { this.moveNameModal.close(); };
    const content: ComponentContent<MoveNameDialogParams> =
      new ComponentContent(this.getUIContext(), wrapBuilder(moveNameDialogBuilder), params);
    this.moveNameModal.openContent(this.getUIContext(), content, { onDismiss: (): void => { this.moveNameModal.close(); } });
  }

  private async onCreateMoveFolder(name: string): Promise<void> {
    const target = this.moveTarget;
    if (target === null || target.id === undefined) {
      return;
    }
    try {
      const folder = await createBookmarkFolder(name);
      await moveBookmarkFolder(target.id, folder.id);
      const idx: number = this.posts.indexOf(target);
      if (idx >= 0) {
        this.posts.splice(idx, 1);
      }
      safeShowToast(this.getUIContext(), { message: '已移入新收藏夹' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    } finally {
      this.moveTarget = null;
    }
  }

  // 列数随断点（sm2/md3/lg4）：第 i 项落在 i % 列数 列，列号进 key 保证换档重建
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

  // 夹内帖子卡片 + 操作行（移动到… / 取消收藏），多列卡片流
  @Builder
  folderPostCard(p: Post) {
    Column({ space: 6 }) {
      PostCard({
        post: p,
        compact: true,
        onOpen: (): void => { this.goDetail(p); },
      })
      Row({ space: 16 }) {
        Text('移动到…')
          .fontSize(12).fontFamily($r('app.string.font_family')).fontColor($r('app.color.brand_primary'))
          .onClick(() => { this.onMoveTo(p); });
        Text('取消收藏')
          .fontSize(12).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary'))
          .onClick(() => { this.onUnbookmark(p); });
      }
      .width('100%').padding({ left: SpaceTokens.pageCompact });
    }
    .width('100%')
  }

  private folderTitleBarOptions(): HdsNavigationTitleBarOptions {
    return buildPageTitleBarOptions({
      back: (): void => { this.getUIContext().getRouter().back(); },
      stackBuilder: (): void => { this.folderTitleRow(); },
    });
  }

  // 左内缩让开官方返回键（stackBuilder 行是返回键的后一个兄弟节点，z 序更高会吃掉点击）
  @Builder
  folderTitleRow(): void {
    GlassTitleRow({ title: this.folderName, serif: true })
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
        } else if (this.posts.length === 0) {
          Column() {
            EmptyState({
              icon: this.error !== '' ? resolveActionIcon('warning') : $r('app.media.empty_inbox'),
              title: this.error !== '' ? '加载失败' : '这个收藏夹还是空的',
              message: this.error !== '' ? this.error : '',
              actionLabel: this.error !== '' ? '重试' : '',
              onAction: (): void => { this.load(true); },
            })
          }
          .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
        } else {
          // 双列卡片流：偶数项固定左列、奇数项固定右列（与个人主页帖子网格一致的瀑布流效果）
          Scroll(this.pageScroller) {
            Column() {
              // 穿底让位：内容可画到标题栏下，顶部用「状态栏 + 栏高」空占位补回
              GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })

              Row({ space: 6 }) {
                ForEach(this.columnIndexes(), (colIdx: number) => {
                  Column({ space: 8 }) {
                    ForEach(this.posts.filter((_p: Post, idx: number) => idx % this.columnCount() === colIdx), (p: Post) => {
                      this.folderPostCard(p)
                    }, (p: Post) => 'col' + colIdx + '-' + String(p.id))
                  }
                  .layoutWeight(1)
                }, (colIdx: number) => colIdx.toString())
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              if (!this.finished) {
                Row({ space: 8 }) {
                  LoadingProgress().width(20).height(20);
                  Text('加载更多…').fontSize(12).fontFamily($r('app.string.font_family')).fontColor($r('app.color.text_secondary'));
                }
                .width('100%').justifyContent(FlexAlign.Center).padding({ top: 8, bottom: 8 });
              }
              Column() {
                Blank().width('100%').height(24)
              }
              .width('100%')
            }
            .width('100%')
            // constraintSize minHeight 撑满视口：内容不足一屏时从顶部贴齐（规避 Scroll 内容垂直居中）
            .constraintSize({ minHeight: '100%' })
            .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: 4, bottom: 8 })
          }
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .layoutWeight(1)
          .width('100%')
          .scrollable(ScrollDirection.Vertical)
          .onScrollEdge((edge: Edge) => {
            if (edge === Edge.Bottom) {
              this.onReachEnd();
            }
          })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%').height('100%');
    }
    .mode(NavigationMode.Stack)
    .titleMode(HdsNavigationTitleMode.MINI)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.folderTitleBarOptions())
    .bindToScrollable([this.pageScroller])
    .clip(false)
    .width('100%').height('100%')
    .backgroundColor($r('app.color.bg_primary'));
  }
}
