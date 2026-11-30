import { updateMe } from '../services/api';
import { safeShowToast } from '../utils/toast';
import { OrbitalBadge } from './OrbitalBadge';
import { Avatar } from '../design/components/Avatar';
import { ColorTokens } from '../design/tokens/color';
import { RadiusTokens } from '../design/tokens/radius';
import { SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';

// 「更换头像框」半页面视图（命令式 openBindSheet 用）：
// 声明式 bindSheet 挂在本页（@Entry + HdsNavigation 场景）实测不弹（onAppear 不触发），
// 改走 UIContext.openBindSheet + ComponentContent，见 EditProfilePage.openFrameSheet。
// ⚠️ @ObjectLink 在 ComponentContent 渲染树（无标准父组件链）里注入失败（实测崩溃
// "avatarFrame of undefined"），故用 @Prop 快照传值——半页面打开期间数据不变，无响应式需求。
// 交互自含：选中即 updateMe 保存，成功后经 onSaved 通知页面回写状态、onClose 关闭半页面。
export class FrameSheetParams {
  avatar: string = '';
  nickname: string = '';
  badge: string = ''; // 头像框资格凭据
  avatarFrame: string = ''; // 当前佩戴
  onClose: () => void = (): void => {};
  onSaved: (frame: string) => void = (): void => {};
}

@Component
export struct FrameSheetView {
  @Prop avatar: string = '';
  @Prop nickname: string = '';
  @Prop badge: string = '';
  @Prop avatarFrame: string = '';
  onClose: () => void = (): void => {};
  onSaved: (frame: string) => void = (): void => {};
  @State selected: string = ''; // 本次打开期间的选中款（即改即存即关）
  @State saving: boolean = false;

  aboutToAppear(): void {
    this.selected = this.avatarFrame;
  }

  private async saveFrame(kind: string | null): Promise<void> {
    if (this.saving) return;
    this.saving = true;
    try {
      await updateMe({ avatarFrame: kind });
      this.selected = kind ?? '';
      this.onSaved(kind ?? '');
      safeShowToast(this.getUIContext(), { message: kind ? '头像框已更新' : '已摘下头像框' });
      this.onClose();
    } catch (e) {
      // 失败保持半页面打开，用户可重试或下拉关闭
      safeShowToast(this.getUIContext(), { message: '更新失败，请重试' });
    } finally {
      this.saving = false;
    }
  }

  @Builder
  private framePreview(): void {
    Stack() {
      if (this.selected === 'orbital' && this.badge !== '') {
        // ⚠️ 尾随闭包组件后不能直接链式 .position（编译器解析断裂），包一层 Stack 承载定位
        Stack() {
          OrbitalBadge({ avatarSize: 96 }) {
            Avatar({ avatar: this.avatar, name: this.nickname, avatarSize: 96 })
          }
        }
        .position({ x: -21.5, y: -21.5 })
      } else {
        Avatar({ avatar: this.avatar, name: this.nickname, avatarSize: 96 })
      }
    }
    .width(160)
    .height(160)
  }

  @Builder
  private frameCard(thumbRes: ResourceStr | null, label: string, value: string,
    locked: boolean, lockTip: string): void {
    Column({ space: 4 }) {
      Stack() {
        if (thumbRes !== null) {
          Image(thumbRes)
            .width(72).height(72)
            .opacity(locked ? 0.4 : 1)
        } else {
          Column() {
            Text('无框')
              .fontSize(12).fontFamily(TypeTokens.fontFamily)
              .fontColor(this.selected === '' ? ColorTokens.brand : ColorTokens.tertiary)
          }
          .width(72).height(72)
          .borderRadius(RadiusTokens.pill)
          .border({ width: 1.5, color: this.selected === '' ? ColorTokens.brand : ColorTokens.barBorder, style: BorderStyle.Dashed })
          .backgroundColor(ColorTokens.subtle)
        }
        if (locked) {
          SymbolGlyph($r('sys.symbol.lock'))
            .fontSize(13).fontColor([ColorTokens.tertiary])
            .position({ x: 50, y: 3 })
        }
      }
      Text(label)
        .fontSize(11).fontFamily(TypeTokens.fontFamily)
        .fontWeight(TypeTokens.headline.weight)
        .fontColor(!locked && value === this.selected ? ColorTokens.brand : ColorTokens.primary)
      Text(locked ? '敬请期待' : (value === this.selected ? '佩戴中' : (value === 'orbital' && this.badge === '' ? '前1000名' : '可佩戴')))
        .fontSize(9).fontFamily(TypeTokens.fontFamily)
        .fontColor(locked ? ColorTokens.tertiary : (value === this.selected ? ColorTokens.brand : ColorTokens.tertiary))
    }
    .width(84)
    .padding({ top: 6, bottom: 6, left: 4, right: 4 })
    .borderRadius(RadiusTokens.lg)
    .border({
      width: !locked && value === this.selected ? 2 : 0,
      color: ColorTokens.brand,
      style: BorderStyle.Solid,
    })
    .onClick((): void => {
      if (this.saving) return;
      if (locked) {
        safeShowToast(this.getUIContext(), { message: lockTip });
        return;
      }
      if (value === this.selected) {
        this.onClose();
        return;
      }
      this.saveFrame(value === '' ? null : value);
    })
  }

  build() {
    Column({ space: SpaceTokens.md }) {
      Text('更换头像框')
        .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
        .fontWeight(TypeTokens.headline.weight).fontColor(ColorTokens.primary)
      this.framePreview()
      // 款式四卡：无框 / 创始动效框（badge 资格）/ 三环足迹（锁）/ 粒子星尘（锁）
      Row({ space: SpaceTokens.xs }) {
        this.frameCard(null, '无框', '', false, '')
        this.frameCard($r('app.media.frame_thumb_orbital'), '创始成员', 'orbital', this.badge === '', '该框为前 1000 名用户专属')
        this.frameCard($r('app.media.frame_thumb_traces'), '三环足迹', 'traces', true, '敬请期待，后续版本开放')
        this.frameCard($r('app.media.frame_thumb_stardust'), '粒子星尘', 'stardust', true, '敬请期待，后续版本开放')
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      Text('头像框跟随荣誉发放 · 创始成员框为前 1000 名用户专属')
        .fontSize(10).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.tertiary)
    }
    .width('100%')
    .padding({ left: SpaceTokens.lg, right: SpaceTokens.lg, top: SpaceTokens.md, bottom: SpaceTokens.lg })
    .alignItems(HorizontalAlign.Center)
  }
}

// ComponentContent 要求 wrapBuilder 包全局 @Builder（逐字段透传快照）
@Builder
function renderFrameSheet($$: FrameSheetParams): void {
  FrameSheetView({
    avatar: $$.avatar,
    nickname: $$.nickname,
    badge: $$.badge,
    avatarFrame: $$.avatarFrame,
    onClose: $$.onClose,
    onSaved: $$.onSaved,
  })
}
