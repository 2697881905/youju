import { Avatar } from '../design/components/Avatar';
import { OrbitalFrameLayer, startFrameWobble } from './OrbitalFrameLayer';
import animator, { AnimatorResult } from '@ohos.animator';
import { ColorTokens } from '../design/tokens/color';
import { RadiusTokens } from '../design/tokens/radius';
import { SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';

// 资料身份信息不包含关注、编辑或私信等权限动作，可由本人和他人主页安全复用。
@Component
export struct ProfileIdentity {
  @Prop avatar: string = '';
  @Prop name: string = '';
  @Prop gender: number = 0;
  @Prop bio: string = '';
  @Prop userId: number = 0;
  @Prop deleted: boolean = false;
  @Prop badge: string = ''; // 资格凭据（如「创始成员」）：人工授予、客户端只读
  @Prop avatarFrame: string = ''; // 当前佩戴的头像框（'orbital'=创始动效框）；用户自选、编辑页可换
  @State wobbleAngle: number = 0; // 佩戴态整体摆动角（框+头像一起晃，单一驱动源）
  private animWobble: AnimatorResult | undefined = undefined;

  aboutToAppear(): void {
    this.animWobble = startFrameWobble((v: number): void => {
      this.wobbleAngle = v;
    });
  }

  aboutToDisappear(): void {
    if (this.animWobble !== undefined) {
      this.animWobble.cancel();
      this.animWobble = undefined;
    }
  }
  @Prop onBackground: boolean = false;
  // 本人主页点头像 → 宿主拉起「更换头像框」半页面；他人主页不传（默认空，点击无动作）
  onAvatarTap: () => void = (): void => {};

  private genderLabel(): string {
    return this.gender === 1 ? '男' : this.gender === 2 ? '女' : '保密';
  }

  private genderColor(): ResourceColor {
    // 男=淡蓝底蓝字（用户定稿的是「淡底 + 同色相深字」这层关系）；
    // 深浅成对，深色侧换深底提亮字，色相身份保留。与 EditableProfilePreview 同款，改色需两处同步。
    return this.gender === 1 ? ColorTokens.genderMaleText
      : this.gender === 2 ? ColorTokens.genderFemaleText : ColorTokens.secondary;
  }

  private genderSurface(): ResourceColor {
    return this.gender === 1 ? ColorTokens.genderMaleSurface
      : this.gender === 2 ? ColorTokens.genderFemaleSurface : ColorTokens.sunken;
  }

  build() {
    Row({ space: SpaceTokens.sm }) {
      Stack() {
        if (this.deleted) {
          Text('?')
            .width(this.onBackground ? 94 : 114)
            .height(this.onBackground ? 94 : 114)
            .borderRadius(RadiusTokens.pill)
            .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
            .fontWeight(TypeTokens.headline.weight)
            // 注销占位：quaternary #9E9EA3 是亮灰，白字压上去只有 2.67:1（深色 3.43:1，都不达小字 AA）。
            // 改成 sunken 底 + secondary 字（浅 5.65:1 / 深 8.21:1），'?' 依旧读得出是占位而不是头像。
            .fontColor(ColorTokens.secondary)
            .backgroundColor(ColorTokens.sunken)
            .textAlign(TextAlign.Center)
        } else {
          Column()
            .width(this.onBackground ? 124 : 150)
            .height(this.onBackground ? 124 : 150)
            .position({ x: -9, y: -7 })
            .radialGradient({
              center: [70, 74],
              radius: 74,
              colors: [['#5CFF84B4', 0.0], ['#28FF9BC3', 0.48], [ColorTokens.glassClear, 1.0]],
            })
            .borderRadius(RadiusTokens.pill)
            .clip(true)
            .hitTestBehavior(HitTestMode.None)
          if (this.avatarFrame === 'orbital' && this.badge.length > 0) {
            // 创始成员动效头像框（佩戴态）：组合容器统转 ±3°——框与头像一起晃（用户要求）。
            // 背层垫头像下、前层盖头像上形成真实遮挡；容器尺寸=头像尺寸、原 Avatar 同 position。
            Stack({ alignContent: Alignment.Center }) {
              OrbitalFrameLayer({ avatarSize: this.onBackground ? 94 : 114, part: 'back' })
              Avatar({ avatar: this.avatar, name: this.name, avatarSize: this.onBackground ? 94 : 114 })
              OrbitalFrameLayer({ avatarSize: this.onBackground ? 94 : 114, part: 'front' })
              // 点击热区叠最上层：框层会吞下层兄弟点击（编辑页同款实证），保证佩戴态也能唤起换框
              Column()
                .width(this.onBackground ? 94 : 114)
                .height(this.onBackground ? 94 : 114)
                .onClick((): void => { this.onAvatarTap(); })
            }
            .width(this.onBackground ? 94 : 114)
            .height(this.onBackground ? 94 : 114)
            .rotate({ z: 1, angle: this.wobbleAngle })
            .position({ x: this.onBackground ? 10 : 12, y: this.onBackground ? 12 : 16 })
          } else {
            Avatar({ avatar: this.avatar, name: this.name, avatarSize: this.onBackground ? 94 : 114 })
              .position({ x: this.onBackground ? 10 : 12, y: this.onBackground ? 12 : 16 })
              .onClick((): void => { this.onAvatarTap(); })
          }
        }
      }
      .width(this.onBackground ? 124 : 150)
      .height(this.onBackground ? 118 : 146)

      Column({ space: SpaceTokens.inlineTight }) {
        Row({ space: SpaceTokens.inline }) {
          Text(this.deleted ? '已注销用户' : this.name)
            .fontSize(TypeTokens.headline.size).fontFamily(TypeTokens.fontFamilySerif)
            .fontWeight(TypeTokens.headline.weight)
            .lineHeight(TypeTokens.headline.lineHeight)
            .letterSpacing(TypeTokens.headline.tracking)
            .fontColor(this.onBackground ? ColorTokens.onHero : ColorTokens.primary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (!this.deleted) {
            Text(this.genderLabel())
              .fontSize(TypeTokens.overline.size).fontFamily(TypeTokens.fontFamily)
              .fontWeight(TypeTokens.overline.weight)
              .lineHeight(TypeTokens.overline.lineHeight)
              .letterSpacing(TypeTokens.overline.tracking)
              .fontColor(this.genderColor())
              .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm, top: SpaceTokens.inlineTight, bottom: SpaceTokens.inlineTight })
              .backgroundColor(this.genderSurface())
              .borderRadius(RadiusTokens.pill)
          }
        }
        if (this.bio.length > 0) {
          Text(this.bio)
            .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
            .fontWeight(TypeTokens.caption.weight)
            .lineHeight(TypeTokens.caption.lineHeight)
            .letterSpacing(TypeTokens.caption.tracking)
            .fontColor(this.onBackground ? ColorTokens.onHeroSecondary : ColorTokens.secondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        Text('ID: ' + String(this.userId > 0 ? this.userId : '-'))
          .fontSize(TypeTokens.caption.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.caption.weight)
          .lineHeight(TypeTokens.caption.lineHeight)
          .letterSpacing(TypeTokens.caption.tracking)
          .fontFeature(TypeTokens.tabularFeature)
          .fontColor(this.onBackground ? ColorTokens.onHeroTertiary : ColorTokens.tertiary)
      }
      .alignItems(HorizontalAlign.End)
      .layoutWeight(1)
    }
    .width('100%')
    .height(this.onBackground ? 118 : 146)
    .padding({ left: SpaceTokens.sm, right: SpaceTokens.sm, top: SpaceTokens.xs, bottom: SpaceTokens.xs })
  }
}
