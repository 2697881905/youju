import animator, { AnimatorOptions, AnimatorResult } from '@ohos.animator';

// 三环足迹 / 粒子星尘 头像框动效层：静态框层 PNG（中心只有头像占位圆）+ 程序驱动旋转/呼吸，
// 宿主把真实头像叠在上层遮住中心占位圆（与 OrbitalFrameLayer 的三明治结构同思路，只是框层不拆前/后）。
// 节奏：三环 24s/圈慢转；星尘 32s/圈反向慢转 + 2.6s 明暗呼吸——与轨道卫星的卫星公转形成不同质感。
export const FRAME_KIND_TRACES: string = 'traces';
export const FRAME_KIND_STARDUST: string = 'stardust';

@Component
export struct RingFrameLayer {
  @Prop ring: string = FRAME_KIND_TRACES;
  @Prop frameSize: number = 72;
  @State angle: number = 0;
  @State pulse: number = 1;
  private animRotate: AnimatorResult | undefined = undefined;
  private animPulse: AnimatorResult | undefined = undefined;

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
    if (this.ring === FRAME_KIND_TRACES) {
      this.animRotate = this.createAnim(24000, 'linear', false, 0, 360, (v: number): void => {
        this.angle = v;
      });
    } else {
      this.animRotate = this.createAnim(32000, 'linear', false, 360, 0, (v: number): void => {
        this.angle = v;
      });
      this.animPulse = this.createAnim(2600, 'ease-in-out', true, 0.55, 1,
        (v: number): void => {
          this.pulse = v;
        });
    }
  }

  aboutToDisappear(): void {
    if (this.animRotate !== undefined) {
      this.animRotate.cancel();
      this.animRotate = undefined;
    }
    if (this.animPulse !== undefined) {
      this.animPulse.cancel();
      this.animPulse = undefined;
    }
  }

  private ringRes(): Resource {
    return this.ring === FRAME_KIND_TRACES
      ? $r('app.media.frame_traces_ring')
      : $r('app.media.frame_stardust_ring');
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image(this.ringRes())
        .width(this.frameSize)
        .height(this.frameSize)
        .interpolation(ImageInterpolation.High)
        .rotate({ angle: this.angle })
        .opacity(this.ring === FRAME_KIND_STARDUST ? this.pulse : 1)
        .hitTestBehavior(HitTestMode.Transparent)
    }
    .width(this.frameSize)
    .height(this.frameSize)
    .hitTestBehavior(HitTestMode.Transparent)
  }
}