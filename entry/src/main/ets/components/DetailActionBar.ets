import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';
import { formatCount } from '../utils/format';
import { ColorTokens } from '../design/tokens/color';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { MotionCurves, MotionTokens, MotionFrameRates } from '../design/tokens/motion';
import { curves } from '@kit.ArkUI';
import { Pressable } from '../design/motion/Pressable';
import { GlowInput } from '../design/components/GlowInput';

// 输入框 / 发送键视觉高：对齐官方 TextInput 标准高 40（原 32 紧凑态取消）
const COMPACT_CONTROL_HEIGHT: number = 40;
const COMPACT_ROW_HEIGHT: number = 36;     // 操作行 / 关闭键视觉高
// 两段动画窗口（C-ICON-MORPH-ROUNDTRIP@1）：正向段 420ms → 反向段 420ms → 840ms 结束
const ANIM_FORWARD_MS: number = 420;
const ANIM_REVERSE_MS: number = 420;

@Component
struct DetailActionButton {
  // 图标键（like / bookmark）：基础形态与第二形态统一由 actionIcons 的配对契约解析
  @Prop iconName: string = 'like';
  @Prop label: string = '';
  @Prop active: boolean = false;
  @Prop disabled: boolean = false;
  @Prop activeColor: ResourceColor = ColorTokens.brand;
  @Prop @Watch('onFeedbackChanged') feedbackVersion: number = 0;
  @Prop iconSize: number = 22;
  @State confirmationScale: number = 1;
  // 官方符号 ReplaceSymbolEffect 播放窗口（点赞/收藏两态切换：heart↔heart_fill、bookmark↔bookmark_fill）
  @State iconAnimActive: boolean = false;
  // 正向段形态标记：显示点击目标形态；反向段回退到 active 决定的基础/第二形态
  @State iconMorph: boolean = false;
  onAction: () => void = (): void => {};
  private resetTimer: number = 0;
  private forwardTimer: number = 0;
  private reverseTimer: number = 0;
  // 点击锁（普通成员）：锁跨正反两段（840ms），防重复 action 与替换动画叠加
  private tapLocked: boolean = false;
  aboutToDisappear(): void {
    if (this.resetTimer !== 0) clearTimeout(this.resetTimer);
    if (this.forwardTimer !== 0) clearTimeout(this.forwardTimer);
    if (this.reverseTimer !== 0) clearTimeout(this.reverseTimer);
    this.forwardTimer = 0;
    this.reverseTimer = 0;
  }
  // 点击：正向段开窗口 + 加锁 → 反向段保持窗口重建（形态回退）→ 840ms 关窗口解锁
  private triggerAction(): void {
    if (this.disabled || this.tapLocked) {
      return;
    }
    this.tapLocked = true;
    this.iconMorph = true;
    this.iconAnimActive = true;
    if (this.forwardTimer !== 0) clearTimeout(this.forwardTimer);
    if (this.reverseTimer !== 0) clearTimeout(this.reverseTimer);
    this.forwardTimer = setTimeout((): void => {
      this.forwardTimer = 0;
      // animActive 保持 true：窗口内形态按 active 回退 → 播放反向交叉过渡
      this.iconMorph = false;
      this.reverseTimer = setTimeout((): void => {
        this.iconAnimActive = false;
        this.tapLocked = false;
        this.reverseTimer = 0;
      }, ANIM_REVERSE_MS) as number;
    }, ANIM_FORWARD_MS) as number;
    this.onAction();
  }
  private onFeedbackChanged(): void {
    if (this.feedbackVersion === 0) return;
    if (this.resetTimer !== 0) clearTimeout(this.resetTimer);
    this.confirmationScale = MotionTokens.successScale;
    this.resetTimer = setTimeout((): void => {
      this.confirmationScale = 1;
      this.resetTimer = 0;
    }, MotionTokens.control) as number;
  }
  private baseIcon(): Resource {
    return resolveActionIcon(this.iconName);
  }
  // 第二形态：heart_fill / bookmark_fill（两态点亮时的实心款）
  private secondIcon(): Resource {
    return resolveActionIconMorph(this.iconName);
  }
  // 当前应显示的形态：正向段显示点击目标形态（乐观预览），其余按 active 决定
  private displayIcon(): Resource {
    const target: boolean = !this.active;
    const asMorph: boolean = this.iconMorph ? target : this.active;
    return asMorph ? this.secondIcon() : this.baseIcon();
  }
  build() {
    Pressable({ disabled: this.disabled, visualHeight: COMPACT_ROW_HEIGHT,
      touchTargetHeight: LayoutTokens.minTouchTarget, action: (): void => { this.triggerAction(); } }) {
      Row({ space: SpaceTokens.xs }) {
        // 重建触发范式（与消息页信封官方槽同构）：动画窗口内重建 SymbolGlyph，
        // ReplaceSymbolEffect 首次挂载即播放交叉替换（已挂载组件单纯翻 isActive 不重播）。
        if (this.iconAnimActive) {
          SymbolGlyph(this.displayIcon())
            .fontSize(this.iconSize)
            .fontColor([this.active ? this.activeColor : ColorTokens.icon])
            .symbolEffect(new ReplaceSymbolEffect(), true)
        } else {
          SymbolGlyph(this.displayIcon())
            .fontSize(this.iconSize)
            .fontColor([this.active ? this.activeColor : ColorTokens.icon])
        }
        Text(this.label).fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontColor(this.active ? this.activeColor : ColorTokens.icon).maxLines(1)
      }
      .height(COMPACT_ROW_HEIGHT)
      // 固定 LTR：图标恒在文字左侧——父层镜像（Rtl）时不跟随翻转
      .direction(Direction.Ltr)
      .padding({ left: SpaceTokens.md, right: SpaceTokens.md })
      // 不再给活跃态铺底色：原先是 brandTint 圆角矩形，点赞/收藏点亮时会在按钮范围出现一层蒙层。
      // 状态表达只保留「图标换实心款 + 颜色变 activeColor + 数字变色」；
      // 按压反馈由外层 Pressable 的 stateStyles（透明度 + 缩放）承担，不需要底色。
      .opacity(this.disabled ? 0.55 : 1)
      .scale({ x: this.confirmationScale, y: this.confirmationScale })
      .animation({ duration: MotionTokens.control,
        curve: MotionCurves.springBounce, expectedFrameRateRange: MotionFrameRates.default })
    }
  }
}

@Component
export struct DetailActionBar {
  @Link commenting: boolean;
  @Link commentText: string;
  @Prop upCount: number = 0;
  @Prop bookmarkCount: number = 0;
  @Prop uped: boolean = false;
  @Prop bookmarked: boolean = false;
  @Prop upPending: boolean = false;
  @Prop bookmarkPending: boolean = false;
  @Prop upFeedbackVersion: number = 0;
  @Prop bookmarkFeedbackVersion: number = 0;
  @Prop replyName: string = '';
  @State inputFocused: boolean = false;
  // 内容级底部安全内边距（AGC 反馈：详情页底栏被三键导航遮挡 / 手势指示条压住）。
  // 单一响应源 = utils/navMode.ets 的 'bottomBarInsetVp'（三键 = 栏高+呼吸；手势 = 指示条 16vp）：
  // 两种导航方式按模式给值、改导航方式即时刷新（不取 avoidArea 实测，原因见 navMode.ets）。
  // 直接 @StorageLink 该值，并在下方 padding 属性里**读变量本身**才算建立 UI 绑定
  //（ArkUI 只为「初始渲染时被读过的状态变量」建绑定；挂 link 而 build 不读变量是空操作）。
  // 值的刷新点：settings 观察者回调 / EntryAbility.onForeground / Index.setupFullScreen
  // （首帧实测回写）/ PostDetailView.applyWindowInsets（avoidAreaChange 重测）。
  @StorageLink('bottomBarInsetVp') bottomBarInsetVp: number = 0;
  // 键盘高度（vp）：Index.applyWindowInsets 经 avoidAreaChange 实时刷新（TYPE_KEYBOARD）。
  // >0 = 键盘真实盖住导航条 → 聚焦避让归零贴键盘；=0（云测注入聚焦键盘未弹/收起中）→
  // 保留避让，防输入栏贴屏底 8vp 被判避让不足（Mate 60 Pro 2026-12-02 实锤）。
  @StorageLink('keyboardHeightVp') keyboardHeightVp: number = 0;
  // 点赞/收藏按钮组的自然宽度（未聚焦时实测一次）：输入层的让位 padding 用它计算
  @State actionsW: number = 0;
  // 智感握姿（官方 SmartReach 范式）：输入+发送 与 点赞/收藏 两组随握持手互换侧别，
  // 且两组是**持久节点**——换边只变对齐/方向/让位 padding（全部可插值的布局属性），
  // 在 animateTo 内连续滑动（Title 同款），无节点销毁重建、无叠化、焦点不丢。
  // holdingHandStatus 由 gripAwareness 写入（1=左手 2=右手 0=未握持/不支持，离手不触发迁移）。
  @StorageProp('holdingHandStatus') @Watch('onHoldingHandChanged') holdingHandStatus: number = 0;
  // 布局侧：true = 输入+发送靠右（默认右手布局）；false = 靠左（左手镜像）。
  // 驱动：层1 justifyContent（点赞/收藏滑动）+ 层2 direction（发送始终靠拇指侧）。
  @State inputOnRight: boolean = true;
  // 让位 padding 的方向：与 inputOnRight 分开动画（450ms，慢一拍）——
  // 发送随对齐弹簧先到位，输入框的让位/展宽随后跟上（错峰）。
  @State padOnRight: boolean = true;
  onUp: () => void = (): void => {};
  onBookmark: () => void = (): void => {};
  onSendComment: () => void = (): void => {};
  onCancelReply: () => void = (): void => {};

  // @StorageProp 初始化不触发 @Watch：进入页面时若系统已握持左手
  // （握姿事件早于本页触发并残留 holdingHandStatus=1），@Watch 不会回调，
  // inputOnRight 会停在默认 true（右侧）→ 输入框永远不迁移。这里显式同步一次。
  aboutToAppear(): void {
    const right: boolean = this.holdingHandStatus === 2;
    if (this.inputOnRight !== right) {
      this.inputOnRight = right;
      this.padOnRight = right;
    }
  }

  // 取消键是否可见（聚焦展开时让位）
  private showCancel(): boolean {
    return this.commenting && !this.inputFocused;
  }

  // 输入层的让位宽度：点赞/收藏组自然宽 + 间距；聚焦时归零（输入框铺满整行）
  private actionsReserve(): number {
    return this.inputFocused ? 0 : (this.actionsW > 0 ? this.actionsW + SpaceTokens.md : 0);
  }

  /* 聚焦/失焦：折叠点赞/收藏层 + 让位 padding 归零。必须在 animateTo 内（布局属性逐帧插值）。
   * 依据官方 component-collection 布局动效：width/padding 放进 animateTo 逐帧插值，
   * 输入框的 layoutWeight 随让位 padding 连续变化 → 平滑铺满。 */
  private applyFocusLayout(focused: boolean): void {
    this.getUIContext().animateTo({
      duration: MotionTokens.container,
      curve: MotionCurves.springInteract,
      expectedFrameRateRange: MotionFrameRates.default,
    }, (): void => {
      this.inputFocused = focused;
    });
  }

  private collapseCancel(): void {
    this.getUIContext().animateTo({
      duration: MotionTokens.container,
      curve: MotionCurves.springInteract,
      expectedFrameRateRange: MotionFrameRates.default,
    }, (): void => {
      this.commenting = false;
      this.commentText = '';
    });
  }

  // 握持手变化 → 两组跟手换边（官方 SmartReach 范式）。两次 animateTo 错峰：
  // 对齐/方向（发送随动、先到位）用 350 弹性弹簧（与 Title 握姿动画同款）；
  // 输入层让位 padding 用 450 —— 发送先到，输入框随后跟上。
  // 全程无节点重建：输入聚焦期间换边也安全（输入框带着焦点一起滑动）。
  onHoldingHandChanged(): void {
    const right: boolean = this.holdingHandStatus === 2;
    if (right === this.inputOnRight) {
      return;
    }
    this.getUIContext().animateTo({
      duration: 350,
      curve: curves.interpolatingSpring(0, 1, 170, 17),
    }, (): void => {
      this.inputOnRight = right;
    });
    this.getUIContext().animateTo({
      duration: 450,
      curve: MotionCurves.springInteract,
    }, (): void => {
      this.padOnRight = right;
    });
  }

  build() {
    // 两层 Stack：层1 点赞/收藏（对齐侧翻转）、层2 输入+发送+取消（让位 padding + 方向镜像）。
    // 全部是**属性变化**（justifyContent/padding/direction），无节点销毁重建——
    // 在 animateTo 内连续滑动（Title 同款）。
    // 注意：不用 Row({ space })，间距全走各子元素自己的 margin（镜像时可控）。
    Stack() {
      // 层1：点赞/收藏组
      Row() {
        Row({ space: SpaceTokens.md }) {
          DetailActionButton({ iconName: 'like',
            label: formatCount(this.upCount), active: this.uped, activeColor: ColorTokens.like,
            disabled: this.upPending, feedbackVersion: this.upFeedbackVersion,
            iconSize: 24, onAction: (): void => { this.onUp(); } })
          DetailActionButton({ iconName: 'bookmark',
            label: formatCount(this.bookmarkCount), active: this.bookmarked, activeColor: ColorTokens.bookmark,
            disabled: this.bookmarkPending, feedbackVersion: this.bookmarkFeedbackVersion,
            iconSize: 24, onAction: (): void => { this.onBookmark(); } })
        }
        .onAreaChange((_oldValue: Area, newValue: Area): void => {
          if (this.inputFocused) {
            return;
          }
          const w: number = parseFloat(String(newValue.width));
          if (w > 0 && Math.abs(w - this.actionsW) > 0.5) {
            this.actionsW = w;
          }
        })
      }
      .width('100%')
      .justifyContent(this.inputOnRight ? FlexAlign.Start : FlexAlign.End)
      .opacity(this.inputFocused ? 0 : 1)
      .hitTestBehavior(this.inputFocused ? HitTestMode.None : HitTestMode.Default)

      // 层2：输入框 + 发送 + 取消键（不用 Row({space})，间距走 margin——镜像时可控）
      // hitTestBehavior：层2 全宽且绘制在层1之上，未聚焦时其「让位 padding」区域正好
      // 罩住点赞/收藏按钮——Default 命中后会阻塞兄弟节点（层1），点击全被这层 padding
      // 吃掉（按钮无响应、无 toast 无请求）。None = 自身不参与命中且不阻塞兄弟，
      // 让位区穿透到层1按钮，子节点（输入框/发送/取消）照常可点。
      // 聚焦时回 Default：输入框铺满整行，挡住 opacity=0 但仍挂载的层1，防幽灵点赞。
      Row() {
        // 输入框走官方原生样式（实色填充底 + 无描边 + lg 胶囊圆角，详见 GlowInput）。
        // 不再传 radius → 走默认 lg(20)，与 40vp 高度构成胶囊。
        GlowInput({ placeholder: this.replyName.length > 0 ? ('回复 @' + this.replyName) : '说点什么…',
          text: $commentText, fillWidth: true, inputHeight: COMPACT_CONTROL_HEIGHT,
          fontSize: 14, segmentStyle: false,
          onFocusChanged: (focused: boolean): void => { this.applyFocusLayout(focused); },
          onEnter: (): void => { this.onSendComment(); } })
          .layoutWeight(1)

        // 发送键：系统原生 Button 组件（默认 Capsule 胶囊 + 主题色填充 + 原生按压反馈），
        // 高度与输入框对齐。镜像时按钮随层2 的 direction 翻转，间距 margin 朝输入框一侧。
        Button('发送')
          .height(COMPACT_CONTROL_HEIGHT)
          .fontFamily(TypeTokens.fontFamily)
          .margin(this.inputOnRight ? { left: SpaceTokens.md } : { right: SpaceTokens.md })
          .onClick((): void => { this.onSendComment(); })

        // 取消键：宽度 36 ↔ 0 折叠（镜像时留白边朝向翻转）
        Row() {
          Text('×').width(COMPACT_ROW_HEIGHT).height(COMPACT_ROW_HEIGHT)
            .fontSize(22).textAlign(TextAlign.Center).fontColor(ColorTokens.secondary)
            .onClick((): void => { this.collapseCancel(); this.onCancelReply(); })
        }
        .width(this.showCancel() ? COMPACT_ROW_HEIGHT : 0)
        .opacity(this.showCancel() ? 1 : 0)
        .clip(true)
        .margin(this.inputOnRight
          ? { left: this.showCancel() ? SpaceTokens.md : 0 }
          : { right: this.showCancel() ? SpaceTokens.md : 0 })
      }
      .width('100%')
      .padding({
        left: this.padOnRight ? this.actionsReserve() : 0,
        right: this.padOnRight ? 0 : this.actionsReserve(),
      })
      .direction(this.inputOnRight ? Direction.Ltr : Direction.Rtl)
      .hitTestBehavior(this.inputFocused ? HitTestMode.Default : HitTestMode.None)
    }
    .width('100%')
    // 无栏体背景：只保留互动控件本身（从栏体毛玻璃改为裸控件悬浮）。
    // 底部避让系统导航区仍按模式取值（三键 = 栏高 + 呼吸；手势 = 指示条高度，见 navMode.ets），
    // 键盘弹起后导航条已被键盘盖住 → 聚焦态归零，输入栏贴键盘不留缝（ChatView 同款口径）。
    .padding({ left: SpaceTokens.md, right: SpaceTokens.md, top: SpaceTokens.sm,
      bottom: SpaceTokens.sm + (this.inputFocused && this.keyboardHeightVp > 0 ? 0 : this.bottomBarInsetVp) })
  }
}
