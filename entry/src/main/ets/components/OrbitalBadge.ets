import animator, { AnimatorOptions, AnimatorResult } from '@ohos.animator';
import { Avatar } from '../design/components/Avatar';

// 创始成员动效头像框（A 轨道卫星环·生命档，2026-11-30 创始人选定）
// 卫星沿倾斜椭圆星轨公转，穿越头像前后有真实遮挡——z 序分离：
//   [主环] → [背段轨道] → [背景卫星] → 头像 → [前段轨道] → [呼吸辉光] → [前景卫星]
// 每个卫星前后各一个 Image 拷贝，按 sinθ 交叉淡入淡出（过零点在轨道最宽处，远离头像脸）。
// 全部为位移/透明度/旋转属性动画，@ohos.animator 驱动；页面不可见即 pause 省电。
// 资产由 design/avatar-frame/generate_arkts_assets.mjs 生成（改参数重跑即可）。
@Component
export struct OrbitalBadge {
  @Prop avatar: string = '';
  @Prop name: string = '';
  @Prop avatarSize: number = 114;
  @State thetaBlue: number = 0;
  @State frontBlue: number = 1;
  @State thetaGold: number = 180;
  @State frontGold: number = 0;
  @State haloOpacity: number = 1;
  @State wobbleAngle: number = 0;
  private animBlue: AnimatorResult | undefined = undefined;
  private animGold: AnimatorResult | undefined = undefined;
  private animHalo: AnimatorResult | undefined = undefined;
  private animWobble: AnimatorResult | undefined = undefined;

  private unitScale(): number {
    return this.avatarSize / 104; // 设计稿头像直径 104 单位
  }

  private boxSize(): number {
    return 220 * this.unitScale();
  }

  private satSize(): number {
    return 44 * this.unitScale();
  }

  // 倾斜星轨（rx80 ry30 转 -24°）上的位置，vp 偏移（相对层中心）
  private trackX(thetaDeg: number): number {
    const rad = thetaDeg * Math.PI / 180;
    return (73.08 * Math.cos(rad) + 12.2 * Math.sin(rad)) * this.unitScale();
  }

  private trackY(thetaDeg: number): number {
    const rad = thetaDeg * Math.PI / 180;
    return (-32.54 * Math.cos(rad) + 27.4 * Math.sin(rad)) * this.unitScale();
  }

  // 前/后遮罩系数：sinθ>0 为前半程；过零点在轨道最宽处（远离头像），±8° 内线性淡变
  private frontFactor(thetaDeg: number): number {
    const s = Math.sin(thetaDeg * Math.PI / 180) / 0.14;
    return Math.max(0, Math.min(1, s));
  }

  aboutToAppear(): void {
    this.animBlue = animator.create({
      duration: 8750,
      easing: 'linear',
      iterations: -1,
      direction: 'normal',
      delay: 0,
      fill: 'none',
      begin: 0,
      end: 360
    });
    if (this.animBlue !== undefined) {
      this.animBlue.onframe = (value: number) => {
        this.thetaBlue = value;
        this.frontBlue = this.frontFactor(value);
      };
      this.animBlue.play();
    }
    this.animGold = animator.create({
      duration: 16250,
      easing: 'linear',
      iterations: -1,
      direction: 'normal',
      delay: 0,
      fill: 'none',
      begin: 180,
      end: 540
    });
    if (this.animGold !== undefined) {
      this.animGold.onframe = (value: number) => {
        this.thetaGold = value;
        this.frontGold = this.frontFactor(value);
      };
      this.animGold.play();
    }
    this.animHalo = animator.create({
      duration: 1440,
      easing: 'ease-in-out',
      iterations: -1,
      direction: 'alternate',
      delay: 0,
      fill: 'none',
      begin: 0.4,
      end: 1
    });
    if (this.animHalo !== undefined) {
      this.animHalo.onframe = (value: number) => {
        this.haloOpacity = value;
      };
      this.animHalo.play();
    }
    this.animWobble = animator.create({
      duration: 1600,
      easing: 'ease-in-out',
      iterations: -1,
      direction: 'alternate',
      delay: 0,
      fill: 'none',
      begin: -3,
      end: 3
    });
    if (this.animWobble !== undefined) {
      this.animWobble.onframe = (value: number) => {
        this.wobbleAngle = value;
      };
      this.animWobble.play();
    }
  }

  aboutToDisappear(): void {
    if (this.animBlue !== undefined) {
      this.animBlue.cancel();
      this.animBlue = undefined;
    }
    if (this.animGold !== undefined) {
      this.animGold.cancel();
      this.animGold = undefined;
    }
    if (this.animHalo !== undefined) {
      this.animHalo.cancel();
      this.animHalo = undefined;
    }
    if (this.animWobble !== undefined) {
      this.animWobble.cancel();
      this.animWobble = undefined;
    }
  }

  private pauseAll(): void {
    if (this.animBlue !== undefined) {
      this.animBlue.pause();
    }
    if (this.animGold !== undefined) {
      this.animGold.pause();
    }
    if (this.animHalo !== undefined) {
      this.animHalo.pause();
    }
    if (this.animWobble !== undefined) {
      this.animWobble.pause();
    }
  }

  private resumeAll(): void {
    // SDK 无 resume()；play() 保留播放状态继续（paused 后从原进度恢复）
    if (this.animBlue !== undefined) {
      this.animBlue.play();
    }
    if (this.animGold !== undefined) {
      this.animGold.play();
    }
    if (this.animHalo !== undefined) {
      this.animHalo.play();
    }
    if (this.animWobble !== undefined) {
      this.animWobble.play();
    }
  }

  build() {
    Stack() {
      Image($r('app.media.frame_orbital_ring'))
        .width(this.boxSize())
        .height(this.boxSize())
        .interpolation(ImageInterpolation.High)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_trackback'))
        .width(this.boxSize())
        .height(this.boxSize())
        .interpolation(ImageInterpolation.High)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_sat_blue'))
        .width(this.satSize())
        .height(this.satSize())
        .translate({ x: this.trackX(this.thetaBlue), y: this.trackY(this.thetaBlue) })
        .opacity(1 - this.frontBlue)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_sat_gold'))
        .width(this.satSize())
        .height(this.satSize())
        .translate({ x: this.trackX(this.thetaGold), y: this.trackY(this.thetaGold) })
        .opacity(1 - this.frontGold)
        .hitTestBehavior(HitTestMode.None)
      Avatar({ avatar: this.avatar, name: this.name, avatarSize: this.avatarSize })
      Image($r('app.media.frame_orbital_trackfront'))
        .width(this.boxSize())
        .height(this.boxSize())
        .interpolation(ImageInterpolation.High)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_halo'))
        .width(this.boxSize())
        .height(this.boxSize())
        .interpolation(ImageInterpolation.High)
        .opacity(this.haloOpacity)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_sat_blue'))
        .width(this.satSize())
        .height(this.satSize())
        .translate({ x: this.trackX(this.thetaBlue), y: this.trackY(this.thetaBlue) })
        .opacity(this.frontBlue)
        .hitTestBehavior(HitTestMode.None)
      Image($r('app.media.frame_orbital_sat_gold'))
        .width(this.satSize())
        .height(this.satSize())
        .translate({ x: this.trackX(this.thetaGold), y: this.trackY(this.thetaGold) })
        .opacity(this.frontGold)
        .hitTestBehavior(HitTestMode.None)
    }
    .width(this.boxSize())
    .height(this.boxSize())
    .rotate({ z: 1, angle: this.wobbleAngle })
    .hitTestBehavior(HitTestMode.None)
    .onVisibleAreaChange([0, 1], (isExpanding: boolean, currentRatio: number) => {
      if (isExpanding) {
        this.resumeAll();
      } else {
        this.pauseAll();
      }
    })
  }
}
