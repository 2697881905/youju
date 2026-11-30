import animator, { AnimatorOptions, AnimatorResult } from '@ohos.animator';

// 创始成员动效头像框图层（A 轨道卫星环·生命档，2026-11-30 创始人定稿）。
// ⚠️ 架构（H7 真机实证）：头像一个组件是布局歧义源头——本组件只渲染框层，
// 按 part 拆两份实例夹住头像（三明治遮挡）：
//   Stack { OrbitalFrameLayer(part='back')  ← 背轨+背景卫星（垫头像下）
//           Avatar(原路径显式 position)      ← 遮挡分界
//           OrbitalFrameLayer(part='front') ← 主环+前轨+辉光+前景卫星（盖头像上） }
// 卫星沿倾斜椭圆星轨（rx80 ry30 -24°）公转，前半程压头像、后半程被头像挡住，
// 按 sinθ 交叉淡入淡出（过零点在轨道最宽处）。两个实例同参数 animator 同帧
// 创建 → 永远同相位；页面不可见时系统自动停帧。
// ⚠️ root Stack 尺寸 = avatarSize（与 Avatar 同值），框层 Image(boxSize) 靠
// Stack Center 对齐溢出居中——与 Avatar 完全同 position 值即必然同心
// （金环版同款定位方式，真机验证可靠）。boxSize = 220 设计单位（中心对称，
// 含辉光溢出边距），asset 由 design/avatar-frame/generate_arkts_assets.mjs 生成。
// 摆动动效公共入口：由宿主创建并绑定到「框+头像」组合容器（头像随框一起晃）。
// 导出函数而非组件内部动画——back/front 两层与头像必须同相位，单一驱动源在宿主。
export function startFrameWobble(onTick: (v: number) => void): AnimatorResult {
  const anim: AnimatorResult = animator.create({
    duration: 1600,
    easing: 'ease-in-out',
    iterations: -1,
    direction: 'alternate',
    delay: 0,
    fill: 'none',
    begin: -3,
    end: 3
  } as AnimatorOptions);
  anim.onframe = (value: number): void => {
    onTick(value);
  };
  anim.play();
  return anim;
}

@Component
export struct OrbitalFrameLayer {
  @Prop avatarSize: number = 114;
  @Prop part: string = 'front'; // 'back'=头像下层（背轨+背星）；'front'=头像上层（主环+前轨+辉光+前星）
  @State thetaBlue: number = 0;
  @State frontBlue: number = 1;
  @State thetaGold: number = 180;
  @State frontGold: number = 0;
  @State haloOpacity: number = 1;
  private animBlue: AnimatorResult | undefined = undefined;
  private animGold: AnimatorResult | undefined = undefined;
  private animHalo: AnimatorResult | undefined = undefined;

  private unitScale(): number {
    return this.avatarSize / 104; // 设计稿头像直径 104 单位
  }

  private boxSize(): number {
    return 220 * this.unitScale(); // 设计盒（含辉光溢出边距），Center 对齐溢出 root
  }

  private satSize(): number {
    // 卫星图 viewBox 已扩到 56（光晕改为 r26 径向渐变到 0 透明，避免方形硬裁）；
    // 按 56 渲染可保持球体视觉直径仍为 15vp（7.5*2 设计单位）。
    return 56 * this.unitScale();
  }

  // 倾斜星轨上的位置，vp 偏移（相对层中心）。轨道椭圆 rx70 ry26（2026-11-30 用户要求收拢，原 80/30）
  private trackX(thetaDeg: number): number {
    const rad = thetaDeg * Math.PI / 180;
    return (63.95 * Math.cos(rad) + 10.57 * Math.sin(rad)) * this.unitScale();
  }

  private trackY(thetaDeg: number): number {
    const rad = thetaDeg * Math.PI / 180;
    return (-28.47 * Math.cos(rad) + 23.75 * Math.sin(rad)) * this.unitScale();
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
    // 与蓝色卫星同周期（8750ms 走 360°）→ 两球角速度完全一致，保持 180° 相位差对称运行
    this.animGold = this.createAnim(8750, 'linear', false, 180, 540, (v: number) => {
      this.thetaGold = v;
      this.frontGold = this.frontFactor(v);
    });
    this.animHalo = this.createAnim(1440, 'ease-in-out', true, 0.4, 1, (v: number) => {
      this.haloOpacity = v;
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
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.part === 'back') {
        Image($r('app.media.frame_orbital_trackback'))
          .width(this.boxSize())
          .height(this.boxSize())
          .interpolation(ImageInterpolation.High)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_sat_blue'))
          .width(this.satSize())
          .height(this.satSize())
          .translate({ x: this.trackX(this.thetaBlue), y: this.trackY(this.thetaBlue) })
          .opacity(1 - this.frontBlue)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_sat_gold'))
          .width(this.satSize())
          .height(this.satSize())
          .translate({ x: this.trackX(this.thetaGold), y: this.trackY(this.thetaGold) })
          .opacity(1 - this.frontGold)
          .hitTestBehavior(HitTestMode.Transparent)
      } else {
        Image($r('app.media.frame_orbital_ring'))
          .width(this.boxSize())
          .height(this.boxSize())
          .interpolation(ImageInterpolation.High)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_trackfront'))
          .width(this.boxSize())
          .height(this.boxSize())
          .interpolation(ImageInterpolation.High)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_halo'))
          .width(this.boxSize())
          .height(this.boxSize())
          .interpolation(ImageInterpolation.High)
          .opacity(this.haloOpacity)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_sat_blue'))
          .width(this.satSize())
          .height(this.satSize())
          .translate({ x: this.trackX(this.thetaBlue), y: this.trackY(this.thetaBlue) })
          .opacity(this.frontBlue)
          .hitTestBehavior(HitTestMode.Transparent)
        Image($r('app.media.frame_orbital_sat_gold'))
          .width(this.satSize())
          .height(this.satSize())
          .translate({ x: this.trackX(this.thetaGold), y: this.trackY(this.thetaGold) })
          .opacity(this.frontGold)
          .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
