import animator, { AnimatorOptions, AnimatorResult } from '@ohos.animator';

// 创始成员动效头像框（A 轨道卫星环·生命档，2026-11-30 创始人定稿）
// 卫星沿倾斜椭圆星轨公转，穿越头像前后有真实遮挡——z 序分离：
//   [主环] → [背段轨道] → [背景卫星] → 头像层 → [前段轨道] → [呼吸辉光] → [前景卫星]
// 每个卫星前后各一个 Image 拷贝，按 sinθ 交叉淡入淡出（过零点在轨道最宽处，远离头像脸）。
// 头像内容由调用方经尾随闭包提供（URL Avatar / 本地 PixelMap 预览均可）——框与头像解耦，
// 编辑资料卡的 PixelMap 预览无法走 @Prop 深拷贝（PixelMap 引用语义），插槽是唯一稳妥通路。
// 动画在 aboutToAppear 创建即播放（真机实证：@ohos.animator 在 Tab 预构建的隐藏态下
// 也能正常跑）；不用 onVisibleAreaChange 门控——本容器内切 Tab 时该事件不触发，
// 曾导致「启动即 pause 且永不恢复」的冻结。App 退后台时系统自动停帧，常驻开销可忽略。
@Builder
function emptyAvatar(): void {
  Column()
}

@Component
export struct OrbitalBadge {
  @Prop avatarSize: number = 114;
  @BuilderParam avatarContent: () => void = emptyAvatar;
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

  private createAnim(duration: number, easing: string, alternate: boolean, begin: number,
    end: number, onTick: (v: number) => void): AnimatorResult {
    const anim: AnimatorResult = animator.create({
      duration: duration,
      easing: easing,
      iterations: -1,
      direction: alternate ? 'alternate' : 'normal',
      delay: 0,
      fill: 'none',
      begin: begin,
      end: end
    } as AnimatorOptions);
    anim.onframe = (value: number): void => {
      onTick(value);
    };
    anim.play();
    return anim;
  }

  aboutToAppear(): void {
    this.animBlue = this.createAnim(8750, 'linear', false, 0, 360, (v: number) => {
      this.thetaBlue = v;
      this.frontBlue = this.frontFactor(v);
    });
    this.animGold = this.createAnim(16250, 'linear', false, 180, 540, (v: number) => {
      this.thetaGold = v;
      this.frontGold = this.frontFactor(v);
    });
    this.animHalo = this.createAnim(1440, 'ease-in-out', true, 0.4, 1, (v: number) => {
      this.haloOpacity = v;
    });
    this.animWobble = this.createAnim(1600, 'ease-in-out', true, -3, 3, (v: number) => {
      this.wobbleAngle = v;
    });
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
      // 头像层：内容由调用方尾随闭包提供（遮挡分界在此层上下）
      Stack() {
        this.avatarContent()
      }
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
  }
}
