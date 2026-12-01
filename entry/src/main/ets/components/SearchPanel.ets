import { LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { listSearchHistory, clearSearchHistory, listHotKeywords, listSearchSuggest } from '../services/api';
import { safeShowToast } from '../utils/toast';
import { GlassPanel } from '../design/components/GlassPanel';
import { Pressable } from '../design/motion/Pressable';
import { IconButton } from '../design/components/IconButton';
import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';
import { ColorTokens } from '../design/tokens/color';
import { IconTokens } from '../design/tokens/icon';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { TitleBarThickMaterialModifier } from '../utils/immersiveMaterial';
import { EmptyState } from '../design/components/EmptyState';
import { buildPageTitleBarOptions, GlassBarInsetRow, HDS_BACK_SLOT_END_VP, HDS_MENU_SLOT_END_VP } from '../design/components/HdsGlassBackSurface';
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';
import { fixedThemeBarStyle } from '../utils/systemBar';
import type {
  HdsNavigationTitleBarOptions,
  HdsNavigationBackButtonItemOptions,
  HdsNavigationMenuItemOptions,
  HdsNavigationIconOptions,
} from '@kit.UIDesignKit';

// 搜索框 / 返回按钮的标准控件高度：与系统搜索栏一致。
// 原生 Search 不显式定高时整体偏高（且返回按钮会跟着放大），故统一收敛到标准值。
const SEARCH_FIELD_HEIGHT: number = 40;

// 首页内的搜索探索页：玻璃工具栏 + 最近搜索 + 双列热搜。
// 选项胶囊/格子复用首页「推荐/关注」分段栏的 outlined 风格：透明底 + 细边框 + 大圆角 + 无阴影。
// 顶部工具栏（返回 + 搜索框 + 搜索按钮）驻留 Navigation 标题栏 —— uiMaterial 沉浸光感的官方生效区域；
// 下方联想/最近搜索/热搜为内容区。
@Component
export struct SearchPanel {
  onKeywordSelect: (keyword: string) => void = (keyword: string) => {};
  onCancel: () => void = () => {};
  // 宿主每次重新显示本面板（NavDestination.onShown）自增，触发最近搜索/热搜重拉：
  // 结果页是 router 覆盖，返回时本组件保活不重建，aboutToAppear 不会再跑。
  // @Watch 只在值变化时回调，首帧不重复加载（aboutToAppear 已加载一次）。
  @Prop @Watch('onReloadTick') reloadTick: number = 0;

  // 全屏沉浸式布局下标题栏不代为避让状态栏：由标题栏 Builder 手动下移
  @StorageLink('statusBarHeight') statusBarHeight: number = 0;
  // 搜索框的系统材质修饰器（沉浸光感）：THICK 档（复用分段栏配方，带影 + 光效），
  // 是组件级材质里最接近栏级玻璃珠的一档；低版本自动跳过。
  private titleBarMaterial: TitleBarThickMaterialModifier = new TitleBarThickMaterialModifier();
  // 内容区滚动源（交给 HdsNavigation.bindToScrollable 驱动栏体渐变模糊）：没有它栏后拿不到
  // 内容可采样，浅色画布上材质表面只差 2~3 级看不出（配方同 SearchResultPage.ets:410）。
  private panelScroller: Scroller = new Scroller();

  @State keyword: string = '';
  @State suggestions: string[] = []; // 搜索联想（输入时防抖拉取）
  @State historyList: string[] = [];
  @State hotList: string[] = [];
  @State loadingState: boolean = true;
  @State inputFocused: boolean = false; // 输入框聚焦（键盘弹出）时隐藏历史/热词，避免与联想卡粘连
  // 返回圆钮形态动画（design §3.4 两段窗口）：chevron_left ↔ chevron_left_circle（各 420ms），
  // 点击锁跨正反两段，返回延后 260ms
  @State backAnimActive: boolean = false;
  @State backMorph: boolean = false;
  // 搜索提交按钮的形态动画窗口（2026-11-26 用户要求样式材质尺寸全部复用首页搜索圆钮）：
  // magnifyingglass → magnifyingglass_circle（首页同源形态切换），420ms 单段窗口后导航
  //（信封教训：同批次跳页吞动画，须窗口结束再走宿主回调）。
  @State submitAnimActive: boolean = false;
  @State submitMorph: boolean = false;
  private submitNavTimer: number = 0;
  private backTapLocked: boolean = false;
  private backNavTimer: number = 0;
  private backForwardTimer: number = 0;
  private backReverseTimer: number = 0;
  private suggestTimer: number = 0; // 联想防抖句柄

  // 卸载时清掉在途的防抖：否则回调会在已销毁的组件上写 suggestions，
  // 甚至继续发起 listSearchSuggest 请求。
  aboutToDisappear(): void {
    if (this.suggestTimer !== 0) {
      clearTimeout(this.suggestTimer);
      this.suggestTimer = 0;
    }
    // 形态动画定时器：销毁后回调不再写已销毁实例的状态
    if (this.submitNavTimer !== 0) {
      clearTimeout(this.submitNavTimer);
      this.submitNavTimer = 0
    }
    if (this.backNavTimer !== 0) {
      clearTimeout(this.backNavTimer);
      this.backNavTimer = 0;
    }
    if (this.backForwardTimer !== 0) {
      clearTimeout(this.backForwardTimer);
      this.backForwardTimer = 0;
    }
    if (this.backReverseTimer !== 0) {
      clearTimeout(this.backReverseTimer);
      this.backReverseTimer = 0;
    }
  }

  aboutToAppear(): void {
    this.loadData();
  }

  // 重新显示（从结果页返回）：只刷新最近搜索/热搜，不动输入框与在途防抖等用户状态
  private onReloadTick(): void {
    this.loadData();
  }

  async loadData(): Promise<void> {
    this.loadingState = true;
    try {
      this.historyList = await listSearchHistory();
      this.hotList = await listHotKeywords(10);
    } catch (e) {
      this.historyList = [];
      this.hotList = [];
    } finally {
      this.loadingState = false;
    }
  }

  // 提交按钮点击：先播 420ms 形态替换（magnifyingglass→circle，首页搜索圆钮同源动画），
  // 窗口结束再走 doSearch 原链（校验→宿主 onKeywordSelect）；空关键词直接提示不播动画。
  // 窗口内只认第一次点击（防连点叠加动画与重复导航）。
  private onSearchClick(): void {
    if (this.keyword.trim() === '') {
      safeShowToast(this.getUIContext(), { message: '请输入搜索内容' });
      return;
    }
    if (this.submitAnimActive) {
      return;
    }
    this.submitAnimActive = true;
    this.submitMorph = true;
    this.submitNavTimer = setTimeout((): void => {
      this.submitAnimActive = false;
      this.submitMorph = false;
      this.submitNavTimer = 0;
      this.doSearch();
    }, 420);
  }

  private doSearch(): void {
    const kw: string = this.keyword.trim();
    if (kw === '') {
      safeShowToast(this.getUIContext(), { message: '请输入搜索内容' });
      return;
    }
    this.clearSuggestions();
    this.onKeywordSelect(kw);
  }

  private clearSuggestions(): void {
    if (this.suggestTimer !== 0) {
      clearTimeout(this.suggestTimer);
      this.suggestTimer = 0;
    }
    this.suggestions = [];
  }

  async clearHistory(): Promise<void> {
    try {
      await clearSearchHistory();
      this.historyList = [];
    } catch (e) {
      safeShowToast(this.getUIContext(), { message: '清除失败，请重试' });
    }
  }

  private rankColor(index: number): ResourceColor {
    if (index === 0) return '#FF3B30';
    if (index === 1) return '#FF9500';
    if (index === 2) return '#34C759';
    return ColorTokens.tertiary;
  }

  private visibleHotKeywords(): string[] {
    return this.hotList.slice(0, 10);
  }

  // 整页空态：无历史、无热词、无联想、非加载、未聚焦输入。命中时由 HdsNavigation 的
  // overlay 把提示放在屏幕物理中心（而不是 Scroll 内容流的顶部）。
  private isPageEmpty(): boolean {
    return !this.loadingState && !this.inputFocused
      && this.suggestions.length === 0
      && this.historyList.length === 0
      && this.visibleHotKeywords().length === 0;
  }

  // 整页空态覆盖层：overlay 默认按内容尺寸居中于组件（= 屏幕物理中心）。
  // 必须是 None（不是 Transparent）：Transparent 仍让覆盖层参与命中，会整片盖住标题栏，
  // 导致点搜索框/返回键无反应（用户实测）；None 表示自身与子节点都不参与命中测试，
  // 事件直接穿透到底层 Scroll 与标题栏槽位。
  @Builder
  private emptyOverlay(): void {
    if (this.isPageEmpty()) {
      Column() {
        EmptyState({
          iconSymbol: $r('sys.symbol.magnifyingglass'),
          title: '暂时没有热门搜索',
          message: '稍后再来看看大家在搜什么',
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .hitTestBehavior(HitTestMode.None)
    }
  }


  // 输入防抖拉取联想（300ms；失败/无结果静默清空）
  private debounceSuggest(value: string): void {
    if (this.suggestTimer !== 0) {
      clearTimeout(this.suggestTimer);
      this.suggestTimer = 0;
    }
    if (value.trim().length === 0) {
      this.suggestions = [];
      return;
    }
    this.suggestTimer = setTimeout((): void => {
      this.suggestTimer = 0;
      const kw: string = value.trim();
      listSearchSuggest(kw)
        .then((list: string[]): void => {
          this.suggestions = list;
        })
        .catch((e: Error): void => {
          this.suggestions = [];
        });
    }, 300) as number;
  }

  // 输入框聚焦/失焦共用处理（历史/热词卡片的显隐由 inputFocused 驱动）
  private handleInputFocus(focused: boolean): void {
    this.inputFocused = focused;
    if (focused) {
      // 聚焦时恢复联想：失焦清空了 suggestions，若有已输入关键词则重新拉取
      const kw: string = this.keyword.trim();
      if (kw.length > 0) {
        this.debounceSuggest(kw);
      }
    } else {
      // 失焦（返回键收起键盘等）清空联想，避免与历史/热词卡片粘连
      this.clearSuggestions();
    }
  }

  // 搜索框：ArkUI 原生 Search 组件，**纯默认样式**。
  // 工程 targetSdk 已升 26 —— Search 的默认背景材质/圆角/阴影即 H7 原生设计，
  // 由系统按设备版本渲染；此前「老样式」观感源于旧 targetSdk 24 编译 + 自拍覆盖值。
  // 现在只保留两处必要覆盖：① 高度取标准控件高度（原生默认偏高）；② 底色写在材质之前
  // （让系统材质把它清除为透明，避免与 Search 自带默认材质叠加成双层玻璃）。
  // 搜索按钮不再走 Search 自带的 searchButton：它是搜索框内部的文字子节点，
  // systemMaterial 只接管组件自身表面、管不到内部子节点，永远拿不到沉浸光感
  // （同 docs/tutorial-titlebar-immersive-light.md 案例 4）。改由标题栏右侧的
  // 独立原生 Button 承载，与返回键同一块材质表面。
  @Builder
  searchInput(): void {
    Search({ placeholder: '搜索你关心的经验和问题', value: this.keyword })
      .layoutWeight(1)
      .height(SEARCH_FIELD_HEIGHT)
      // 关键：底色写在材质之前 —— 材质生效时由系统强制清除为透明（官方行为），
      // 避免「Search 自带默认材质 + 我们叠加的材质」双层玻璃；低版本则作为兜底底色。
      .backgroundColor($r('sys.color.comp_background_tertiary'))
      // 沉浸光感：标题栏内由系统材质接管搜索框表面（低版本自动跳过，保留系统默认样式）
      .attributeModifier(this.titleBarMaterial)
      .onChange((v: string): void => {
        // 必须回写 keyword：搜索提交钮是标题栏 content.menu 圆钮，走 doSearch() 读 this.keyword，
        // 不再由 Search 自带的 searchButton 触发 onSubmit 传值（那样只有回车一条路能拿到关键词）。
        // 清除 × 也经这里把 keyword 收回空串。
        this.keyword = v;
        this.debounceSuggest(v);
      })
      .onSubmit((v: string): void => {
        this.keyword = v;
        this.doSearch();
      })
      .onFocus((): void => { this.handleInputFocus(true); })
      .onBlur((): void => { this.handleInputFocus(false); })
  }

  // 提交钮：走官方 content.menu 圆钮（与返回键同属栏级材质通道，40vp 圆 + 折射玻璃珠），
  // 点击形态动画 magnifyingglass ↔ magnifyingglass_circle 由 options 重建触发——官方槽无
  // if 分支，submitMorph/submitAnimActive 变化使 build() 重跑、本方法重新求值、槽重新挂载播放。
  private searchMenuItems(): Array<HdsNavigationMenuItemOptions> {
    const content: HdsNavigationIconOptions = {
      icon: new SymbolGlyphModifier(this.submitMorph
        ? $r('sys.symbol.magnifyingglass_circle') : $r('sys.symbol.magnifyingglass'))
        .fontSize(24).fontColor([ColorTokens.primary])
        .symbolEffect(new ReplaceSymbolEffect(), this.submitAnimActive),
      label: '搜索',
      action: (): void => { this.onSearchClick(); },
    };
    return [{ content: content }];
  }

  // 选项胶囊：首页分段栏 outlined 同款（透明底 + 细边框 + 大圆角 + 无阴影），高度与分段栏一致
  @Builder
  private historyChip(keyword: string): void {
    Pressable({
      visualHeight: LayoutTokens.segmentedHeight,
      touchTargetHeight: LayoutTokens.minTouchTarget,
      action: (): void => { this.onKeywordSelect(keyword); },
    }) {
      Row({ space: SpaceTokens.inlineTight }) {
        Image($r('app.media.history'))
          .width(IconTokens.compact)
          .height(IconTokens.compact)
          .fillColor(ColorTokens.icon)
        Text(keyword)
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.callout.weight)
          .fontColor(ColorTokens.primary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .height(LayoutTokens.segmentedHeight)
      .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
      .backgroundColor(Color.Transparent)
      .border({ width: LayoutTokens.glassBorderWidth, color: ColorTokens.barBorder, style: BorderStyle.Solid })
      .borderRadius(RadiusTokens.lg)
      .alignItems(VerticalAlign.Center)
    }
  }

  // 返回点击唯一实现：官方返回键的 back 与 customBackIcon.action 共用本方法引用。
  // 形态动画两段窗口：chevron_left ↔ chevron_left_circle（各 420ms），点击锁跨正反两段，
  // 返回延后 260ms。
  private onSearchPanelBack(): void {
    // 防连点：只认第一次，避免重复 onCancel 与动画叠加
    if (this.backTapLocked) {
      return;
    }
    this.backTapLocked = true;
    this.backMorph = true;
    this.backAnimActive = true;
    this.backNavTimer = setTimeout((): void => {
      this.onCancel();
    }, 260);
    this.backForwardTimer = setTimeout((): void => {
      this.backMorph = false;
    }, 420);
    this.backReverseTimer = setTimeout((): void => {
      this.backAnimActive = false;
      this.backTapLocked = false;
    }, 840);
  }

  // 标题栏：官方返回键（backIcon，见 searchTitleBarOptions）+ 系统原生搜索框；提交钮由官方
  // content.menu 圆钮承接（与返回键同一栏级材质通道）。修复（测试反馈「搜索面板顶部未做
  // 沉浸光感适配」）：返回钮由自绘 Button 改为 HdsNavigation 官方 backIcon（40vp 玻璃圆，
  // 配方同 SearchResultPage）——深色实测自绘钮 35 vs 官方圆 31，两者材质链路不同源；
  // 工具行左右内缩让开官方返回键/菜单圆钮的点击热区（z 序更高）。
  @Builder
  private searchTitleBar(): void {
    Row() {
      this.searchInput()
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: HDS_BACK_SLOT_END_VP,
      right: HDS_MENU_SLOT_END_VP,
    })
  }

  // HdsNavigation 标题栏配置（配方同 SearchResultPage，基准 §7.6.31）：
  // MINI + 官方 backIcon（返回行为走 onCancel）+ stackBuilder 工具行（搜索框+搜索按钮）
  // + 栏级 EXQUISITE 沉浸光感（官方生效区，材质出图）。
  private searchTitleBarOptions(): HdsNavigationTitleBarOptions {
    // 返回键保留自写 SymbolGlyphModifier 形态动画通道（chevron_left↔circle 两段窗口），
    // 经工厂 customBackIcon 槽原样写入；action 与 back 指向同一方法引用（防行为漂移）。
    const customBackIcon: HdsNavigationBackButtonItemOptions = {
      // 官方槽无 if 分支：morph 驱动 icon 换资源、animActive 只作 Replace 开关；
      // 420ms 仅切 morph（窗口内重建播放反向），840ms 才关 animActive。
      icon: new SymbolGlyphModifier(
        this.backMorph ? resolveActionIconMorph('back') : resolveActionIcon('back'))
        .fontSize(24).fontColor([ColorTokens.primary])
        .symbolEffect(new ReplaceSymbolEffect(), this.backAnimActive),
      label: '返回',
      action: (): void => { this.onSearchPanelBack(); },
    };
    // 三件套迁工厂：scrollEffect（blurEffectiveEndOffset 32 与工厂默认同值）、backIconStyle
    // primary、低版本 GRADIENT_BLUR 门禁、EXQUISITE 栏级材质均由工厂产出。搜索框材质走
    // immersiveMaterial.ets 的 THICK 档（标题栏子树内）；提交钮经 menuItems 走官方圆钮。
    // 穿底：内容从窗口原点起算，滚动内容进到栏体之后被栏级材质采样；让位由 Scroll 首行
    // GlassBarInsetRow 承担。
    return buildPageTitleBarOptions({
      back: (): void => { this.onSearchPanelBack(); },
      stackBuilder: (): void => { this.searchTitleBar(); },
      customBackIcon: customBackIcon,
      menuItems: this.searchMenuItems(),
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: false,
    });
  }

  build() {
    // 根容器：HdsNavigation（沉浸光感官方生效区，见 searchTitleBarOptions）——标题栏走
    // titleBar(options)，状态栏避让由栏体承担（avoidLayoutSafeArea）；内容区穿底（enableComponentSafeArea: false），
    // 让位由 Scroll 首行 GlassBarInsetRow 承担，滚动内容可进到栏体之后。
    // 内容区包进 Scroll 并经 bindToScrollable 挂给栏体：为栏体引入可采样滚动源
    // （结果页配方，SearchResultPage.ets:409-410——没有它，栏后拿不到内容可采样，
    // 浅色画布上材质表面只差 2~3 级看不出）。
    HdsNavigation() {
      // 空态覆盖层必须与 Scroll 并列才能物理居中：overlay 通道实测会整片吞掉触摸，
      // 导致标题栏里点搜索框/返回键无反应。
      Stack() {
      Scroll(this.panelScroller) {
      Column() {
        // 穿底让位行：必须位于 Scroll 内容最外层 Column 的第一行（两态共用），
        // 放在 Scroll 之外会让视口从栏下才开始，内容永远滚不进栏后。
        GlassBarInsetRow({ statusBarHeight: this.statusBarHeight })
        if (this.loadingState) {
        Column() {
          LoadingProgress().width(IconTokens.empty).height(IconTokens.empty)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Column() {
          // 搜索联想（输入时展示，置顶于历史/热词之上）
          if (this.suggestions.length > 0) {
            Column() {
              GlassPanel({ panelPadding: SpaceTokens.xs, radius: RadiusTokens.lg }) {
                Column({ space: SpaceTokens.none }) {
                  ForEach(this.suggestions, (kw: string, idx: number) => {
                    Pressable({
                      fillWidth: true,
                      visualHeight: LayoutTokens.minTouchTarget,
                      touchTargetHeight: LayoutTokens.minTouchTarget,
                      action: (): void => { this.onKeywordSelect(kw); },
                    }) {
                      Row({ space: SpaceTokens.inline }) {
                        Image($r('app.media.empty_search'))
                          .width(IconTokens.compact)
                          .height(IconTokens.compact)
                          .opacity(0.75)
                          .fillColor(ColorTokens.icon)
                        Text(kw)
                          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
                          .fontColor(ColorTokens.primary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Blank()
                        Text('搜索')
                          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
                          .fontColor(ColorTokens.tertiary)
                      }
                      .width('100%')
                      .height(LayoutTokens.minTouchTarget)
                      .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
                    }
                    if (idx < this.suggestions.length - 1) {
                      Divider()
                        .strokeWidth(LayoutTokens.hairlineWidth)
                        .color(ColorTokens.separator)
                        .margin({ left: SpaceTokens.md, right: SpaceTokens.md })
                    }
                  }, (kw: string, idx: number) => 'suggest-' + idx.toString() + '-' + kw)
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding({ left: SpaceTokens.base, right: SpaceTokens.base, top: SpaceTokens.xs })
          }

          // 输入框聚焦（键盘弹出）时仅展示联想，隐藏最近搜索/大家都在搜，避免两张卡片粘连
          if (!this.inputFocused) {
          Column({ space: SpaceTokens.md }) {
            if (this.historyList.length > 0) {
              Column({ space: SpaceTokens.md }) {
                Row() {
                  Text('最近搜索')
                    .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
                    .fontWeight(TypeTokens.headline.weight)
                    .fontColor(ColorTokens.primary)
                  Blank()
                  IconButton({ icon: 'trash', a11yText: '清空搜索历史', action: (): void => { this.clearHistory(); } })
                }
                .width('100%')
                // 换行容器：胶囊按实测宽度流式断行 —— 固定「每行 3 个」时长词整行溢出、短词留大片空白
                Flex({
                  wrap: FlexWrap.Wrap,
                  justifyContent: FlexAlign.Start,
                  space: { main: LengthMetrics.vp(SpaceTokens.inline), cross: LengthMetrics.vp(SpaceTokens.md) },
                }) {
                  ForEach(this.historyList.slice(0, 6), (kw: string) => {
                    this.historyChip(kw)
                  }, (kw: string) => 'history-' + kw)
                }
                .width('100%')
              }
              .width('100%')
              .padding(SpaceTokens.md)
            }

            // 整页空态由 HdsNavigation 的 .overlay 承担（屏幕物理中心）；此处只渲染有热词时的区块。
            if (this.visibleHotKeywords().length > 0) {
              Column({ space: SpaceTokens.md }) {
                Text('大家都在搜')
                  .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
                  .fontWeight(TypeTokens.headline.weight)
                  .fontColor(ColorTokens.primary)
                // 平铺两列（与最近搜索同构）：不用 Grid —— 嵌套可滚容器会吞掉「内容高度
                // == 容器高度、无滚动量」时的垂直拖动，整页只剩外层 Scroll 一个滚动容器。
                Flex({
                  wrap: FlexWrap.Wrap,
                  justifyContent: FlexAlign.Start,
                  space: { main: LengthMetrics.vp(SpaceTokens.sm), cross: LengthMetrics.vp(SpaceTokens.sm) },
                }) {
                  ForEach(this.visibleHotKeywords(), (kw: string, idx: number) => {
                    // Column 只承载宽度：Pressable 是自定义组件，不能直接链通用属性 .width()。
                    Column() {
                    Pressable({
                      fillWidth: true,
                      visualHeight: LayoutTokens.segmentedHeight,
                      touchTargetHeight: LayoutTokens.minTouchTarget,
                      action: (): void => { this.onKeywordSelect(kw); },
                    }) {
                      // 热搜格子：分段栏 outlined 同款（透明底 + 细边框 + 大圆角 + 无阴影）
                      Row({ space: SpaceTokens.sm }) {
                        Text(String(idx + 1))
                          .width(18)
                          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
                          .fontWeight(TypeTokens.headline.weight)
                          .fontColor(this.rankColor(idx))
                        Text(kw)
                          .layoutWeight(1)
                          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
                          .fontWeight(TypeTokens.callout.weight)
                          .fontColor(ColorTokens.primary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .width('100%')
                      .height(LayoutTokens.segmentedHeight)
                      .padding({ left: SpaceTokens.md, right: SpaceTokens.sm })
                      .backgroundColor(Color.Transparent)
                      .border({ width: LayoutTokens.glassBorderWidth, color: ColorTokens.barBorder, style: BorderStyle.Solid })
                      .borderRadius(RadiusTokens.lg)
                      .alignItems(VerticalAlign.Center)
                    }
                    }
                    // 两列等宽：扣除一列间距后对半分（SpaceTokens.sm = 8vp）
                    .width('calc((100% - 8vp) / 2)')
                  }, (kw: string, idx: number) => 'hot-' + idx.toString() + '-' + kw)
                }
                .width('100%')
              }
              .width('100%')
              .padding(SpaceTokens.md)
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.Start)
          .padding({ left: SpaceTokens.base, right: SpaceTokens.base, top: 0, bottom: SpaceTokens.x3l })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      }
      .width('100%')
      // 视口必须撑满整个内容区：不写 height 时 Scroll 高度收缩到内容高度，下方空白不属于
      // Scroll，手指落在空白处就完全不动（用户实测「只有最近搜索/热搜区域能滚」）。
      .height('100%')
      .align(Alignment.Top)
      }
      // 画布色铺满 Scroll 视口（内容不足一屏时视口下部不露透底）
      .backgroundColor(ColorTokens.canvas)
      // 页面唯一滚动容器：内容区无嵌套可滚组件，垂直拖动在任意位置都作用于本 Scroll。
      // 必须是 Spring（不是 None）：内容不足一屏时没有真实滚动量，只有回弹能给「拖得动」
      // 的反馈；设 None 后整页在任何位置都完全不动（去掉嵌套 Grid 后实测「全部无法滚动」）。
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .scrollBar(BarState.Off)
      // 整页空态：与 Scroll 并列的 Stack 覆盖层，撑满后垂直居中 = 屏幕物理中心。
      // Transparent 放行点击（消息页空态同款，真机已验证）。
      if (this.isPageEmpty()) {
        Column() {
          EmptyState({
            iconSymbol: $r('sys.symbol.magnifyingglass'),
            title: '暂时没有热门搜索',
            message: '稍后再来看看大家在搜什么',
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      }
      .width('100%')
      .height('100%')
    }
    .mode(NavigationMode.Stack)
    .systemBarStyle(fixedThemeBarStyle(), fixedThemeBarStyle())
    .titleBar(this.searchTitleBarOptions())
    .titleMode(HdsNavigationTitleMode.MINI)
    // 渐变模糊的滚动源：没有它，栏后拿不到内容可采样，材质在纯白画布上只差 2~3 级看不出
    .bindToScrollable([this.panelScroller])
    // 与结果页同构——HdsNavigation 自身不裁切（结果页同款属性），
    // 排除栏体裁切对材质渲染链路的干扰
    .clip(false)

    .width('100%')
    .height('100%')
  }
}
