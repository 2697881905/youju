// 收藏夹（专辑）管理页：创建/重命名/删除收藏夹，点击进入夹内帖子列表
// 顶栏驻留 HdsNavigation，返回键走官方 content.backIcon（40vp 玻璃圆，与详情页同一套栏级材质）。
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import type { HdsNavigationTitleBarOptions } from '@kit.UIDesignKit';
import { buildPageTitleBarOptions, GlassTitleRow, GlassBarInsetRow } from '../design/components/HdsGlassBackSurface';
import { EmptyState } from '../design/components/EmptyState';
import { resolveActionIcon } from '../utils/actionIcons';
import { listBookmarkFolders, createBookmarkFolder, renameBookmarkFolder, deleteBookmarkFolder, resolveDisplayImageUrl } from '../services/api';
import { BookmarkFolderItem } from '../models/types';
import { safeShowToast } from '../utils/toast';
import { FolderNameDialog } from '../components/FolderNameDialog';
import { Pressable } from '../design/motion/Pressable';
import { ColorTokens } from '../design/tokens/color';
import { MotionCurves, MotionTokens } from '../design/tokens/motion';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { getUserId } from '../utils/auth';
import { bumpNavReturnSignal } from '../utils/navReturnSignal';
import { fixedThemeBarStyle } from '../utils/systemBar';

@Entry
@Component
export struct BookmarkFolderPage {
  @State folders: BookmarkFolderItem[] = [];
  @State ready: boolean = false;
  @State error: string = '';
  @State editingFolder: BookmarkFolderItem | null = null;
  // 窗口是全屏沉浸式（EntryAbility 里 setWindowLayoutFullScreen(true)），
  // 内容会画到状态栏下面；顶栏必须自己让出状态栏高度，否则标题被状态栏区域盖掉。
  // 取值由 Index 写入 AppStorage，与其余 27 个路由页同一套（姊妹页 BookmarkFolderDetailPage 亦然）。
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;

  private createController: CustomDialogController | null = null;
  private renameController: CustomDialogController | null = null;
  // 顶栏渐变模糊的滚动源
  private pageScroller: Scroller = new Scroller();

  // 离开本页（返回入口页）时自增返回信号：宿主图标在可见状态下反向复位。
  // 必须用 onPageHide——进入页时发信号会让宿主在不可见期间消费掉复位与动画。
  onPageHide(): void {
    bumpNavReturnSignal();
  }

  aboutToAppear(): void {
    // 登录闸门：收藏夹是「我自己的数据」，未登录进来只会是「加载失败」空壳。
    // 用 replaceUrl 把本页从路由栈里替换掉 —— 取消登录返回时落到**入口页**（我的页）。
    if (getUserId() === 0) {
      this.getUIContext().getRouter().replaceUrl({ url: 'pages/LoginPage' });
      return;
    }
    this.load();
  }

  aboutToDisappear(): void {
    this.createController?.close();
    this.renameController?.close();
  }

  private async load(): Promise<void> {
    this.ready = false;
    this.error = '';
    try {
      const list = await listBookmarkFolders();
      this.folders = list;
      this.ready = true;
    } catch (e) {
      this.error = (e as Error).message;
      this.ready = true;
    }
  }

  // 新建：弹命名窗
  private openCreate(): void {
    this.editingFolder = null;
    this.createController = new CustomDialogController({
      builder: FolderNameDialog({
        title: '新建收藏夹',
        placeholder: '输入收藏夹名称（最多 20 字）',
        onSubmit: (name: string): void => { this.onCreate(name); },
      }),
      autoCancel: true,
      customStyle: true,
    });
    this.createController.open();
  }

  private async onCreate(name: string): Promise<void> {
    try {
      await createBookmarkFolder(name);
      this.load();
      safeShowToast(this.getUIContext(), { message: '已创建收藏夹' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 重命名：弹命名窗（带初始值）
  private openRename(item: BookmarkFolderItem): void {
    this.editingFolder = item;
    this.renameController = new CustomDialogController({
      builder: FolderNameDialog({
        title: '重命名收藏夹',
        placeholder: '输入收藏夹名称（最多 20 字）',
        initial: item.name,
        onSubmit: (name: string): void => { this.onRename(item, name); },
      }),
      autoCancel: true,
      customStyle: true,
    });
    this.renameController.open();
  }

  private async onRename(item: BookmarkFolderItem, name: string): Promise<void> {
    try {
      await renameBookmarkFolder(item.id, name);
      this.load();
      safeShowToast(this.getUIContext(), { message: '已重命名' });
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: (e as Error).message });
    }
  }

  // 删除：二次确认 → 调 API → 刷新
  private confirmDelete(item: BookmarkFolderItem): void {
    this.getUIContext().showAlertDialog({
      title: '删除收藏夹？',
      message: '删除后其中的收藏会移入「未分类」，不会丢失',
      primaryButton: { value: '取消', action: (): void => {} },
      secondaryButton: {
        value: '确认删除',
        fontColor: $r('app.color.semantic_red'),
        action: async (): Promise<void> => {
          try {
            await deleteBookmarkFolder(item.id);
            this.load();
            safeShowToast(this.getUIContext(), { message: '已删除收藏夹' });
          } catch (e) {
            safeShowToast(this.getUIContext(), { message: (e as Error).message });
          }
        },
      },
    });
  }

  // 夹内列表
  private openFolder(item: BookmarkFolderItem): void {
    this.getUIContext().getRouter().pushUrl({
      url: 'pages/BookmarkFolderDetailPage',
      params: { folderId: String(item.id), folderName: item.name },
    });
  }

  @Builder
  folderRow(item: BookmarkFolderItem) {
    Row({ space: SpaceTokens.base }) {
      if (item.cover !== null && item.cover.image !== '') {
        Image(resolveDisplayImageUrl(item.cover.image))
          .width(56).height(56).borderRadius(RadiusTokens.md).objectFit(ImageFit.Cover)
      } else {
        Column() {
          Text(item.cover !== null && item.cover.genre !== '' ? item.cover.genre : '收藏')
            .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.secondary)
        }
        .width(56).height(56).borderRadius(RadiusTokens.md).backgroundColor(ColorTokens.sunken)
        .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
      Column({ space: SpaceTokens.xs }) {
        Text(item.name)
          .fontSize(TypeTokens.body.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.headline.weight)
          .fontColor(ColorTokens.primary)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.count + ' 条收藏')
          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(ColorTokens.secondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      // 操作：重命名 / 删除
      SymbolGlyph($r('sys.symbol.more'))
        .fontSize(18).fontColor([ColorTokens.secondary])
        .width(32)
        .onClick(() => {
          this.getUIContext().showAlertDialog({
            title: '操作',
            message: '',
            primaryButton: { value: '重命名', action: (): void => { this.openRename(item); } },
            secondaryButton: {
              value: '删除收藏夹',
              fontColor: $r('app.color.semantic_red'),
              action: (): void => { this.confirmDelete(item); },
            },
          });
        });
    }
    .width('100%')
    .padding({ left: SpaceTokens.pageCompact, right: SpaceTokens.pageCompact, top: SpaceTokens.sm, bottom: SpaceTokens.sm })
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
    GlassTitleRow({ title: '收藏夹', serif: true })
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
        } else if (this.folders.length === 0) {
          Column() {
            EmptyState({
              icon: this.error !== '' ? resolveActionIcon('warning') : $r('app.media.empty_inbox'),
              title: this.error !== '' ? '加载失败' : '还没有收藏夹',
              message: this.error !== '' ? this.error : '收藏帖子时可选分类归入',
              actionLabel: this.error !== '' ? '重试' : '',
              onAction: (): void => { this.load(); },
            })
          }
          .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center);
        } else {
          List({ scroller: this.pageScroller }) {
            // 穿底让位：内容可画到标题栏下，顶部用「状态栏 + 栏高」空占位补回
            ListItem() {
              GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
            }

            ForEach(this.folders, (item: BookmarkFolderItem) => {
              ListItem() {
                Pressable({
                  fillWidth: true,
                  visualHeight: 72,
                  touchTargetHeight: LayoutTokens.minTouchTarget,
                  action: (): void => { this.openFolder(item); },
                }) {
                  this.folderRow(item)
                }
              }
              // 列表项出现/消失过渡：ForEach key 稳定，仅被删项单独退场，其余项不重播
              .transition(
                TransitionEffect.OPACITY
                  .animation({ duration: MotionTokens.slow, curve: MotionCurves.decelerate })
                  .combine(TransitionEffect.translate({ y: 16 })
                    .animation({ duration: MotionTokens.slow, curve: MotionCurves.decelerate }))
              )
            }, (item: BookmarkFolderItem) => String(item.id));
          }
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .layoutWeight(1).width('100%')
          .scrollBar(BarState.Off);
        }

        // 底部新建按钮
        Button('新建收藏夹')
          .width('calc(100% - 32vp)')
          .height(44)
          .margin({ left: 16, right: 16, top: 8, bottom: 20 })
          .backgroundColor($r('app.color.ds_brand_solid'))
          // 深色 brand 实色底走 ds_brand_solid（#0050A0），白字 7.91:1；
          // 直接用 ds_brand #0A84FF 时白字只有 3.65:1，不达 AA
          .fontColor($r('app.color.ds_on_brand'))
          .borderRadius(22)
          .onClick(() => { this.openCreate(); });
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
