// 收藏夹选择弹窗：已有收藏夹 + 新建收藏夹入口（移动归类模式首行另有「未分类」）
import { SpringPanel } from '../design/motion/SpringPanel';
import { resolveActionIcon, resolveActionIconMorph } from '../utils/actionIcons';
import { ColorTokens } from '../design/tokens/color';
import { IconTokens } from '../design/tokens/icon';
import { RadiusTokens } from '../design/tokens/radius';
import { LayoutTokens, SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';
import { Pressable } from '../design/motion/Pressable';
import { IconButton } from '../design/components/IconButton';
import { BookmarkFolderItem } from '../models/types';

interface FolderPickOption {
  id: number; // 0 = 未分类
  name: string;
  count: number;
}

@Component
export struct FolderPickDialog {
  folders: BookmarkFolderItem[] = [];
  // 收藏后归类模式：帖子已完成收藏，弹窗只做可选归类——仅列已有收藏夹与新建入口，
  // 直接关闭弹窗即保持未分类。默认（移动归类）模式首行仍为「未分类」（移出收藏夹）。
  afterBookmark: boolean = false;
  onPick: (folderId: number) => void = (_folderId: number): void => {};
  onNewFolder: () => void = (): void => {};
  onClose: () => void = (): void => {};

  // 收藏夹行书签持久两态：弹窗打开期间保持实心形态，弹窗关闭时才反向复位。
  @State optionMorphId: number = -1;
  @State optionAnimId: number = -1;
  private optionTapLocked: boolean = false;
  // 正向窗口（420ms）：只关闭 Replace 播放窗口，形态保持。
  private optionAnimTimer: number = -1;
  private optionReverseTimer: number = -1;
  // 关闭/回调延迟一档，先让书签形态变化可见。
  private optionActionTimer: number = -1;

  aboutToDisappear(): void {
    if (this.optionAnimTimer >= 0) {
      clearTimeout(this.optionAnimTimer);
      this.optionAnimTimer = -1;
    }
    if (this.optionReverseTimer >= 0) {
      clearTimeout(this.optionReverseTimer);
      this.optionReverseTimer = -1;
    }
    if (this.optionActionTimer >= 0) {
      clearTimeout(this.optionActionTimer);
      this.optionActionTimer = -1;
    }
    this.optionMorphId = -1;
    this.optionAnimId = -1;
    this.optionTapLocked = false;
  }

  private playOptionAnim(id: number): void {
    if (this.optionAnimTimer >= 0) {
      clearTimeout(this.optionAnimTimer);
    }
    if (this.optionReverseTimer >= 0) {
      clearTimeout(this.optionReverseTimer);
    }
    this.optionMorphId = id;
    this.optionAnimId = id;
    this.optionAnimTimer = setTimeout((): void => {
      this.optionAnimTimer = -1;
      // 形态保持：这里只关闭正向播放窗口，不复位 morph。
      this.optionAnimId = -1;
    }, 420);
  }

  // 弹窗关闭（选择收藏夹/新建/关闭钮）→ 反向复位：窗口保持、切回基础形态再播一次 Replace。
  private resetOptionMorph(): void {
    const id: number = this.optionMorphId;
    if (id < 0) {
      return;
    }
    this.optionMorphId = -1;
    this.optionAnimId = id;
    if (this.optionReverseTimer >= 0) {
      clearTimeout(this.optionReverseTimer);
    }
    this.optionReverseTimer = setTimeout((): void => {
      this.optionReverseTimer = -1;
      this.optionAnimId = -1;
      this.optionTapLocked = false;
    }, 420);
  }

  private closeDialog(): void {
    this.resetOptionMorph();
    this.onClose();
  }

  private options(): FolderPickOption[] {
    const opts: FolderPickOption[] = [];
    if (!this.afterBookmark) {
      opts.push({ id: 0, name: '未分类', count: 0 });
    }
    for (const f of this.folders) {
      opts.push({ id: f.id, name: f.name, count: f.count });
    }
    return opts;
  }

  @Builder
  optionRow(opt: FolderPickOption) {
    Pressable({
      fillWidth: true,
      visualHeight: 48,
      touchTargetHeight: LayoutTokens.minTouchTarget,
      action: (): void => {
        if (this.optionTapLocked) {
          return;
        }
        this.optionTapLocked = true;
        this.playOptionAnim(opt.id);
        if (this.optionActionTimer >= 0) {
          clearTimeout(this.optionActionTimer);
        }
        this.optionActionTimer = setTimeout((): void => {
          this.optionActionTimer = -1;
          this.closeDialog();
          this.onPick(opt.id);
        }, 260);
      },
    }) {
      Row({ space: SpaceTokens.sm }) {
        Column({ space: 2 }) {
          Text(opt.name)
            .fontSize(TypeTokens.body.size).fontFamily(TypeTokens.fontFamily)
            .fontColor(ColorTokens.primary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (opt.count > 0) {
            Text(opt.count + ' 条收藏')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.secondary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.optionAnimId === opt.id) {
          SymbolGlyph(this.optionMorphId === opt.id
            ? resolveActionIconMorph('bookmark')
            : resolveActionIcon('bookmark'))
            .fontSize(IconTokens.compact)
            .fontColor([ColorTokens.icon])
            .symbolEffect(new ReplaceSymbolEffect(), true)
        } else {
          SymbolGlyph(this.optionMorphId === opt.id
            ? resolveActionIconMorph('bookmark')
            : resolveActionIcon('bookmark'))
            .fontSize(IconTokens.compact)
            .fontColor([ColorTokens.icon])
        }
      }
      .width('100%')
      .height(48)
      .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm })
      .backgroundColor(ColorTokens.sunken)
      .border({ width: 0.5, color: ColorTokens.separator, style: BorderStyle.Solid })
      .borderRadius(RadiusTokens.md)
    }
  }

  build() {
    // solid 档：elevated 实色暖纸底 + separator 发丝描边 + cardAmbient 阴影，与应用内容卡
    // / PostStatsDialog 同材质。承载文字的浮层不用半透明玻璃（半透明只留给悬浮底栏/分段栏）。
    // 选项行的 sunken 凹陷底在实色纸上才是「凹槽」关系，玻璃底上会变成半透明叠半透明。
    SpringPanel({ panelWidth: 344, panelPadding: SpaceTokens.lg, solid: true }) {
      Column({ space: SpaceTokens.base }) {
        Row({ space: SpaceTokens.sm }) {
          Column({ space: 2 }) {
            Text('收藏到')
              .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
              .fontWeight(TypeTokens.headline.weight)
              .lineHeight(TypeTokens.headline.lineHeight)
              .fontColor(ColorTokens.primary)
            Text(this.afterBookmark ? '已收藏，可放入收藏夹归类' : '选择收藏夹，可按分类整理')
              .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.secondary)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          IconButton({ icon: 'close', a11yText: '关闭', action: (): void => { this.closeDialog(); } })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: SpaceTokens.xs }) {
          ForEach(this.options(), (opt: FolderPickOption) => {
            this.optionRow(opt)
          }, (opt: FolderPickOption) => String(opt.id))
        }
        .width('100%')

        Pressable({
          fillWidth: true,
          visualHeight: 48,
          touchTargetHeight: LayoutTokens.minTouchTarget,
          action: (): void => {
            this.closeDialog();
            this.onNewFolder();
          },
        }) {
          Row({ space: SpaceTokens.sm }) {
            Text('新建收藏夹')
              .fontSize(TypeTokens.body.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.headline.weight)
              .fontColor(ColorTokens.brand)
            Blank()
            Text('+')
              .fontSize(20).fontFamily(TypeTokens.fontFamily)
              .fontColor(ColorTokens.brand)
          }
          .width('100%')
          .height(48)
          .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm })
        }
      }
      .width('100%')
    }
  }
}
