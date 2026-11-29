// 沉浸光感 / 系统玻璃材质统一入口（替换项目内手工 backdropBlur 模拟玻璃）。
//
// ⚠️ 兼容性铁律（AGC 审核问题①：API 6.0.2(22) 无法启动的根因）：
// hdsMaterial 命名空间与 HdsTabs.barFloatingStyle 均 @since 6.1.0(23)。
// API 22 及以下设备的运行时里不存在 @hms.hds.hdsMaterial 模块——
// 本文件（以及任何启动路径文件）绝不能静态 import hdsMaterial，
// 也不能在模块顶层求值 hdsMaterial.*（两者都会在 API 22 上加载即崩，
// 表现为应用无法启动）。改用 deviceInfo.sdkApiVersion + canIUse 同步探测。
//
// 替换策略：
// - 通用组件（Column/Row/Stack/Button 等）使用系统官方 backgroundBlurStyle(BlurStyle)，
//   替代手工「半透明底色 + backdropBlur」组合，由系统统一控制模糊半径与降级。
// - 华为真机（HarmonyOS 6.1.0 / API 23+）支持 HDS 沉浸光感材质时，
//   组件底色用透明 + 系统材质档位 IMMERSIVE，让系统按设备性能自适应。
// - API 22 及以下、模拟器（OpenHarmony 无 HMS syscap）自动回退到
//   backgroundBlurStyle 材质，绝不让 UI 白屏或崩溃。
//
// 数值对照（来自 SDK @hms.hds.hdsMaterial.d.ets，@since 6.1.0(23)）：
//   hdsMaterial.MaterialType: NONE=0, ADAPTIVE=100, IMMERSIVE=101
//   hdsMaterial.MaterialLevel: EXQUISITE=0, GENTLE=1, SMOOTH=2, ADAPTIVE=10
// 使用处直接传数值字面量（枚举类型在 TS 5.x 下是数值字面量联合，字面量可直接赋值），
// 避免为了枚举值而静态 import 缺失模块。

import deviceInfo from '@ohos.deviceInfo';
import { uiMaterial } from '@kit.ArkUI';

// HDS 沉浸光感相关 API（hdsMaterial / HdsTabs.barFloatingStyle）自 HarmonyOS 6.1.0（API 23）起提供。
const HDS_IMMERSIVE_MIN_API: number = 23;
// canIUse 探测的 HMS 系统能力：HDS 组件核心（HdsTabs/HdsVisualComponent/hdsMaterial 同属此 syscap）。
const HDS_SYSCAP: string = 'SystemCapability.UIDesign.HDSComponent.Core';

// 沉浸光感支持态：true=系统材质（真机 API 23+），false=回退普通背景模糊。
// 进程级缓存：探测一次（同步、确定值，不会在运行期翻转），避免每次 build 都查询。
let immersiveSupported: boolean | null = null;

/**
 * 探测当前设备是否支持 HDS 沉浸光感材质。
 * 同步、确定、进程内缓存；探测异常时返回 false，不抛出。
 * 判定条件（同时满足）：
 * 1) 设备 API 级别 >= 23（hdsMaterial / barFloatingStyle 的 @since）；
 * 2) 设备声明 HDS 组件 syscap（模拟器/OpenHarmony 环境为 false，自动降级）。
 */
export function isImmersiveLightSenseSupported(): boolean {
  if (immersiveSupported === null) {
    try {
      immersiveSupported = deviceInfo.sdkApiVersion >= HDS_IMMERSIVE_MIN_API
        && canIUse(HDS_SYSCAP);
    } catch (e) {
      immersiveSupported = false;
    }
  }
  return immersiveSupported;
}

// 沉浸光感档位。**ADAPTIVE(10) 不等于「系统会挑最好」—— 真机实测它不出折射。**
// 同一颗 content.menu 圆、同一台机、只差这一个字段：
//   EXQUISITE → 玻璃珠：压住色块时边缘出现暗色折射环、内部颜色被汇聚、邻侧色块在圆边处折弯；
//   ADAPTIVE  → 普通半透：只是一个细描边圈，背后内容均匀透过去，无透镜边。
// 所以「要折射就得写 EXQUISITE」。原注释「一律自适应、禁止写死 EXQUISITE」的顾虑是低端机开销，
// 取舍要显式做，不能靠 ADAPTIVE 兜底 —— 它兜出来的是另一种观感。见基准 §7.6.17。
export const HDS_MATERIAL_LEVEL_ADAPTIVE: number = 10;
// hdsMaterial.MaterialLevel.EXQUISITE=0（沉浸光感最高档，带折射）。
export const HDS_MATERIAL_LEVEL_EXQUISITE: number = 0;
// hdsMaterial.MaterialType.IMMERSIVE=101（数值与 SDK 枚举一致，见文件头对照表）。
export const HDS_MATERIAL_TYPE_IMMERSIVE: number = 101;

// 通用组件系统材质档位映射（backgroundBlurStyle），按原手工玻璃的“厚度”对应：
// - 悬浮栏 / 底部导航 / 弹层（原 barSurface+blur24）→ BACKGROUND_THICK（通透厚玻璃）
// - 内容卡片（原 elevated）→ BACKGROUND_REGULAR（中等模糊）
// - 按压按钮 / 分隔浅底 → BACKGROUND_THIN
// 注：BlurStyle BACKGROUND_* 与 COMPONENT_* 系列自带系统着色与半透明，backgroundBlurStyle 由系统统一降级。
export class GlassBlurStyle {
  // 悬浮栏/底部导航/弹层：最接近原「barSurface + blur24」的通透厚玻璃。
  static readonly Floating: BlurStyle = BlurStyle.BACKGROUND_THICK;
  // 内容卡片 / 半透明信息区：中等模糊，保留文字可读性。
  static readonly Card: BlurStyle = BlurStyle.BACKGROUND_REGULAR;
  // 按压态 / 浅色块：轻量模糊，避免过重光感。
  static readonly Press: BlurStyle = BlurStyle.BACKGROUND_THIN;
  // 高强调对话框（隐私弹窗等）：更强玻璃感。
  static readonly Dialog: BlurStyle = BlurStyle.BACKGROUND_THICK;
}

// —— 通用属性 systemMaterial（@since 26.0.0）：普通组件版的沉浸光感 ——
// 与上面的 HDS 轨（hdsMaterial / HdsTabs，API 23+）不同，本轨由 ArkUI 通用属性承载：
//   Row() { ... }.attributeModifier(new TopButtonMaterialModifier())
// 低版本设备上 systemMaterial 属性方法不存在，必须做版本门禁：按官方《ArkTS API 兼容性保护》
// 的示例二/三（Scroll 缩放、Text 跑马灯），把新属性放进 AttributeModifier.applyNormalAttribute
// 的 apiAvailable 分支内调用 —— 门禁不通过就完全不触碰 uiMaterial。
// 门禁写作字面量 deviceInfo.apiAvailable('26.0.0')：编译期由 ets-loader 降级为设备版本比较，
// 低版本设备（API < 26）运行期不会因调用不存在的接口而崩溃。
//
// 档位规范（沉浸光感设计指南 · 场景规范；数值与 uiMaterial.ImmersiveStyle 一致）：
//   顶部悬浮 → ULTRA_THIN(0)；底部悬浮 → THIN(1)；任意位置弹出 → THICK(3)；半模态/弹框 → ULTRA_THICK(4)。

// 材质实例进程级缓存：只会在门禁内创建，低版本设备永不执行构造。
let topButtonMaterial: uiMaterial.Material | null = null;

// 通用属性 systemMaterial（uiMaterial 轨）是否实际生效：与下面的修饰器门禁同源
// （deviceInfo.apiAvailable('26.0.0')，编译期由 ets-loader 降级为设备版本比较）。
// 供使用处在材质生效时撤掉自绘兜底：背景模糊会遮挡材质效果（官方 FAQ），
// 自绘阴影会与材质自带阴影叠加，都必须让位给系统材质。
let systemMaterialActive: boolean | null = null;

export function isSystemMaterialActive(): boolean {
  if (systemMaterialActive === null) {
    try {
      systemMaterialActive = deviceInfo.apiAvailable('26.0.0');
    } catch (e) {
      systemMaterialActive = false;
    }
  }
  return systemMaterialActive;
}

// —— 参数化工厂：7 个单例 getter 共用的构造入口 ——
// spec 化 style / interactive / applyShadow / lightEffect 四个构造字段，
// 新增沉浸材质场景只声明一份 spec，不再复制「单例 + getter + 构造」样板。
// useLightEffect=true 时写入 lightEffect:{color:undefined}（跟随系统色，官方标配写法）。
interface ImmersiveMaterialSpec {
  style: uiMaterial.ImmersiveStyle;
  interactive: boolean;
  applyShadow: boolean;
  useLightEffect: boolean;
}

function createImmersiveMaterial(spec: ImmersiveMaterialSpec): uiMaterial.Material {
  // ArkTS 禁止对象字面量条件展开（arkts-no-spread），lightEffect 用可选字段赋值表达。
  const options: uiMaterial.ImmersiveOptions = {
    style: spec.style,
    interactive: spec.interactive,
    applyShadow: spec.applyShadow,
  };
  if (spec.useLightEffect) {
    options.lightEffect = { color: undefined };
  }
  return new uiMaterial.ImmersiveMaterial(options);
}

function getTopButtonMaterial(): uiMaterial.Material {
  if (topButtonMaterial === null) {
    topButtonMaterial = createImmersiveMaterial({
      // 顶部常驻按钮：ULTRA_THIN（极强通透），与顶栏区域的光感规范一致。
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      // 按压交互形变：指尖触控牵引材质形变，强化 Z 轴空间反馈。
      interactive: true,
      // 投影关闭（API 26 默认 true，真机实证）：ImmersiveMaterial 的投影画在组件外圈，
      // 而挂材质的控件都在 HdsNavigation 标题栏的行内——bottomBuilder 行（BottomCustomNode）
      // clip=true 且只比控件高 4vp，投影被拦腰裁死在「标题区/内容区」交界处，
      // 渲染成一条硬边灰带（比 canvas 暗 8~14 级），正是「分段栏下方图层颜色不一致」的根因。
      // 材质只在标题栏官方生效区内渲染，内容区的同材质实例本就不出图，所以此处关闭
      // 不影响任何内容区按钮；半模态材质（getSheetImmersiveMaterial）保留默认投影。
      applyShadow: false,
      useLightEffect: false,
    });
  }
  return topButtonMaterial;
}

/**
 * 顶部常驻按钮的沉浸光感修饰器（通用属性 systemMaterial）。
 * 低版本设备（API < 26）门禁不通过：不设置材质，组件保留自身的背景/边框/阴影，视觉零变化。
 */
export class TopButtonMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getTopButtonMaterial());
    }
  }
}

// 标题栏文字药丸的加厚档（「圈子」页「已加入 / 发现圈子」、消息页「全部已读」、聊天页「举报」、
// 发布页主钮等标题栏文字钮共用）：
// 档位演进（2026-11-23）：ULTRA_THIN 太透 → REGULAR 真机反馈「不像返回键玻璃珠」→ 升 THICK
// （分段栏定稿档，用户真机确认「效果对了」）。栏级 EXQUISITE 折射玻璃珠只能渲染在官方
// backIcon/content.menu 圆钮上（栏级入口），自绘文字钮的组件级材质以 THICK 为最接近档。
// 独立单例：TopButtonMaterialModifier 的 ULTRA_THIN 被 GlassPillButton / DesignButton 等
// 全站共用，直接改档会波及所有页面，故这里单独一份。
let pillImmersiveMaterial: uiMaterial.Material | null = null;

function getPillImmersiveMaterial(): uiMaterial.Material {
  if (pillImmersiveMaterial === null) {
    pillImmersiveMaterial = createImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THICK,
      // 药丸是按压控件，保留指尖触控牵引形变（与 TopButtonMaterialModifier 同策略）。
      interactive: true,
      // 按压光感反馈：官方 Spatialization 配方与分段栏定稿均带 lightEffect（跟随系统色），
      // 缺它则按压时只有材质形变、没有光效（用户真机反馈「按动没有光效」的根因）。
      useLightEffect: true,
      // 关投影：药丸挂在 stackBuilder 品牌行内（同 bottomBuilder 的窄行裁切场景），
      // 投影会被行 clip 拦腰裁成灰带（见 getTopButtonMaterial 注释）。
      applyShadow: false,
    });
  }
  return pillImmersiveMaterial;
}

/**
 * 标题栏文字药丸的加厚沉浸光感修饰器（REGULAR 档）。
 * 低版本设备（API < 26）门禁不通过：不设置材质，药丸保留自绘兜底色，视觉零变化。
 */
export class PillImmersiveMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getPillImmersiveMaterial());
    }
  }
}

// 首页标题栏下拉 chip（「干货 / 随记」选择器）的加厚档：
// 用户要求与返回键玻璃圆钮（栏级 EXQUISITE）观感对齐——与「已加入 / 发现圈子」药丸同定档
// REGULAR(2)，表面存在感比 FloatingTopButtonMaterialModifier 的 ULTRA_THIN 明显。
// 独立单例：FloatingTopButtonMaterialModifier 被 SearchPanel / SearchResultPage / Index 等共用，
// 直接改档会波及其他页面。
let dropdownChipImmersiveMaterial: uiMaterial.Material | null = null;

function getDropdownChipImmersiveMaterial(): uiMaterial.Material {
  if (dropdownChipImmersiveMaterial === null) {
    dropdownChipImmersiveMaterial = createImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.REGULAR,
      // chip 是按压控件：保留指尖触控牵引形变。
      interactive: true,
      // 按压光感反馈（官方标配）：缺它按压只有形变没有光效（药丸真机反馈的同一根因）。
      useLightEffect: true,
      // 投影保留（与原 FloatingTopButtonMaterialModifier 同策略）：chip 所在标题栏行有净空，
      // 且外层还有 CHIP_SHADOW 自绘阴影层（材质挂内层、阴影挂无材质外层，互不吞掉）。
      applyShadow: true,
    });
  }
  return dropdownChipImmersiveMaterial;
}

/**
 * 标题栏下拉 chip 的加厚沉浸光感修饰器（REGULAR 档）。
 * 低版本设备（API < 26）门禁不通过：不设置材质，chip 保留细描边兜底样式，视觉零变化。
 */
export class DropdownChipImmersiveMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getDropdownChipImmersiveMaterial());
    }
  }
}

// 带投影的顶部材质（与上面的唯一差别就是 applyShadow）：
// getTopButtonMaterial 关投影是被 HdsNavigation 逼出来的——挂材质的控件都在 bottomBuilder 行内，
// 该行 clip=true 且只比控件高 4vp，投影被拦腰裁成灰带（见 docs/tutorial-titlebar-immersive-light.md 案例 9）。
// 但「无投影」在**纯白画布**上代价很大：ULTRA_THIN 材质表面实测 253 vs 画布 255，只差 2 级，
// 控件看起来就是一行浮在白纸上的字，没有系统 App（智慧生活：灰底 240 + 白面 246 + 一条投影）那种浮起感。
// 因此自带下方留白、不会被行裁切的标题栏（搜索面板/搜索结果页工具条）改用这一份。
let floatingTopButtonMaterial: uiMaterial.Material | null = null;

function getFloatingTopButtonMaterial(): uiMaterial.Material {
  if (floatingTopButtonMaterial === null) {
    floatingTopButtonMaterial = createImmersiveMaterial({
      // 与顶部常驻档一致，只放开投影，避免同一行里出现两套表面强度
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      interactive: true,
      applyShadow: true,
      useLightEffect: false,
    });
  }
  return floatingTopButtonMaterial;
}

/**
 * 顶部常驻按钮的沉浸光感修饰器（**保留材质自带投影**）。
 * 只用于「容器给了下方留白、不会裁切投影」的标题栏；
 * HdsNavigation bottomBuilder 一类的窄行仍用 TopButtonMaterialModifier。
 * 档位：浮面钮档 · ULTRA_THIN · 带影 · 无光效。
 * 使用处：SearchPanel（搜索框 + 提交钮）、SearchResultPage、Index。
 */
export class FloatingTopButtonMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getFloatingTopButtonMaterial());
    }
  }
}

// ⚠️ 已证伪、故不实现：把 systemMaterial 挂在 Dock 之上的覆盖层**不出图**。
// 真机一次性判定实验（2026-10-26）：自绘表面全清空、只挂 THIN + applyShadow 材质 →
// 整个胶囊消失（像素 247~254 vs Dock 252，无差）。与 §7.6.26 边界一致：材质只在
// TitleBar 子树渲染，NavBarContent 下的覆盖层拿不到，Dock 指示器只能自绘玻璃。

// 半模态/弹框材质实例进程级缓存：只在门禁内创建，低版本设备永不执行构造。
let sheetImmersiveMaterial: uiMaterial.Material | null = null;/**
 * 半模态（bindSheet）沉浸光感材质工厂。**载体纠正**（本次「面板全透明」根因）：
 * HarmonyOS 7（API 26）起，把 systemMaterial 挂在普通内容组件（如 bindSheet builder 内的
 * Column）属于生效范围外，完全不渲染——之前既把材质挂在内容 Column、又把卡片
 * backgroundColor 置为 Color.Transparent，两者叠加后面板只剩遮罩底层 → 全透明。
 * 官方文档明确：「半模态转场」属弹窗类接口，沉浸光感可在全页面生效，且通过
 * options 参数中的 systemMaterial 字段设置（本 SDK 已声明 SheetOptions.systemMaterial
 * @since 26.0.0）——这才是半模态的唯一正确载体。
 *
 * @returns API ≥ 26（门禁通过）返回 ULTRA_THICK 沉浸光感材质，供 SheetOptions.systemMaterial 使用；
 *          API < 26 / 模拟器 / OpenHarmony 返回 undefined，使用处按 isSystemMaterialActive() 回退
 *          elevated 实色底，且绝不触碰 uiMaterial 构造（避免低版本加载即崩）。
 */
export function getSheetImmersiveMaterial(): uiMaterial.Material | undefined {
  if (!deviceInfo.apiAvailable('26.0.0')) {
    return undefined;
  }
  if (sheetImmersiveMaterial === null) {
    sheetImmersiveMaterial = createImmersiveMaterial({
      // 沉浸光感设计指南 · 场景规范：半模态 / 弹框 → ULTRA_THICK（极强模糊）。
      style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
      // 面板为静态承载容器，非按压控件，关闭触控形变。
      interactive: false,
      // 显式写 true 与原省略写法等价（applyShadow 的 API 26 默认值即 true）。
      applyShadow: true,
      useLightEffect: false,
    });
  }
  return sheetImmersiveMaterial;
}

// 弹出菜单（bindMenu / bindContextMenu 的 MenuOptions.systemMaterial）材质实例。
let menuImmersiveMaterial: uiMaterial.Material | null = null;

/**
 * 弹出菜单的沉浸光感材质。
 * 载体：MenuOptions.systemMaterial（@since 26.0.0）——菜单是系统弹层，
 * 把 systemMaterial 挂在菜单内容组件上属于生效范围外，只能走 options 字段。
 *
 * @returns API ≥ 26 返回 THICK 材质（场景规范「任意位置弹出」档），否则 undefined，
 *          使用处回退 backgroundBlurStyle / 实色底。
 */
export function getMenuImmersiveMaterial(): uiMaterial.Material | undefined {
  if (!deviceInfo.apiAvailable('26.0.0')) {
    return undefined;
  }
  if (menuImmersiveMaterial === null) {
    menuImmersiveMaterial = createImmersiveMaterial({
      // 沉浸光感设计指南 · 场景规范：任意位置弹出 → THICK（强模糊）。
      style: uiMaterial.ImmersiveStyle.THICK,
      // 菜单为静态承载容器，选项形变由菜单项自身的按压态承担。
      interactive: false,
      // 显式写 true 与原省略写法等价（applyShadow 的 API 26 默认值即 true）。
      applyShadow: true,
      useLightEffect: false,
    });
  }
  return menuImmersiveMaterial;
}

// 官方分段按钮（SegmentButton）材质实例。
let segmentImmersiveMaterial: uiMaterial.Material | null = null;

/**
 * 官方 SegmentButton 的沉浸光感材质。
 * 载体：CommonSegmentButtonOptions.backgroundSystemMaterial（@since 26.0.0）——官方组件的
 * 材质只能走 options 字段挂在组件容器上，把 systemMaterial 挂在包裹它的 Row/Column 上
 * 会被组件内部表面覆盖，且官方组件自带轨道/滑块两套表面，材质由系统统一渲染。
 *
 * 2026-11 配方对齐官方沉浸光感示例（HarmonyOS_Samples/Spatialization 的 MaterialUtil）：
 * THICK 是官方「任意位置弹出层」档位（其 openMenu 菜单即 THICK+interactive+lightEffect），
 * lightEffect 为官方标配光感交互反馈（color:undefined=跟随系统）。
 * 观感比旧配方（ULTRA_THIN 顶部驻留档）明显加厚——如需回退对比，THIN(1)/REGULAR(2) 可试。
 *
 * @returns API ≥ 26 返回 THICK 材质（保留投影——宿主 bottomBuilder 行已按
 *          segmentBarShadowRoom 留出净空），否则 undefined，使用处保留官方组件默认底色。
 */
export function getSegmentImmersiveMaterial(): uiMaterial.Material | undefined {
  if (!deviceInfo.apiAvailable('26.0.0')) {
    return undefined;
  }
  // 2026-11-22 定稿（实验 1/2/3 收敛）：THICK + interactive=false + applyShadow + lightEffect。
  // - THICK：官方弹层档（HarmonyOS_Samples/Spatialization 的 MaterialUtil 用在 openMenu 配方），
  //   观感比旧 ULTRA_THIN 明显加厚，用户真机确认「效果对了」。
  // - interactive=false：实验 1 实证——材质按压形变与胶囊轨道不协调（形变时轨道边缘露形），
  //   关闭后按压反馈由官方组件自身承担。
  // - lightEffect：官方标配光感反馈，保留。
  // 配套修复（ImmersiveSegmentBar.buildOptions）：borderRadiusMode=CUSTOM +
  // backgroundBorderRadius=20vp 显式锁定轨道胶囊圆角——官方 auto 圆角在选中切换时退化
  // （整条轨道变矩形，真机实证，与材质无关；实验 2 摘材质仍复现）。
  if (segmentImmersiveMaterial === null) {
    segmentImmersiveMaterial = createImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THICK,
      interactive: false,
      applyShadow: true,
      useLightEffect: true,
    });
  }
  return segmentImmersiveMaterial;
}

/**
 * 标题栏输入框（长条）的沉浸光感修饰器：复用分段栏 THICK 档（带影 + 光效）。
 * 档位谱系：THICK · 带影 · 光效 · 标题栏输入框/分段栏 —— 组件级材质里最接近
 * 栏级 EXQUISITE 玻璃珠的一档（圆钮的折射玻璃珠只能渲染在官方 backIcon/content.menu 上）。
 * 低版本设备（API < 26）门禁不通过：不设置材质，组件回退其自带默认样式。
 */
export class TitleBarThickMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getSegmentImmersiveMaterial());
    }
  }
}

// 内容区底部悬浮操作栏（系统通知页底栏）档位：沉浸光感设计指南·场景规范「底部悬浮 → THIN(1)」。
// 静态承载容器：interactive=false（按压反馈由栏内官方 Button 的 stateEffect 承担）；
// 保留投影（底栏自带底部净空 margin，不在会被裁切的窄行内）；无整栏光效需求。
let noticeBarImmersiveMaterial: uiMaterial.Material | null = null;

function getNoticeBarImmersiveMaterial(): uiMaterial.Material {
  if (noticeBarImmersiveMaterial === null) {
    noticeBarImmersiveMaterial = createImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.THIN,
      interactive: false,
      applyShadow: true,
      useLightEffect: false,
    });
  }
  return noticeBarImmersiveMaterial;
}

/**
 * 内容区底部悬浮操作栏的沉浸光感修饰器（THIN 档）。
 * ⚠️ 载体边界：2026-10-26 真机实验曾证伪「systemMaterial 挂 NavBarContent 下自绘覆盖层」不出图
 * （当时整颗胶囊消失）；本档 2026-11-29 在 API 26 真机复核，出图与否以像素判定为准。
 * 使用处在 isSystemMaterialActive() 为真时撤掉自绘模糊与兜底色，让位给系统材质。
 */
export class NoticeBarMaterialModifier implements AttributeModifier<CommonAttribute> {
  applyNormalAttribute(instance: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      instance.systemMaterial(getNoticeBarImmersiveMaterial());
    }
  }
}
