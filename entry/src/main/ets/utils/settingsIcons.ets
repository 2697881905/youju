// 设置页 → 官方符号映射（P1 图标官方库化，2026-11-26）：值一律 sys.symbol.* 官方符号，
// 消费点由 Image 改 SymbolGlyph 渲染（换值=换渲染组件，成对改动，避免 Image 渲染符号空白）。
// phone（device_phone）官方库无对应且当前无消费点，保留自定义 SVG 资源占位。
const SETTINGS_ICONS: Map<string, Resource> = new Map<string, Resource>([
  // 导航 / 复用主界面
  ['back', $r('sys.symbol.chevron_left')],
  ['gear', $r('sys.symbol.gearshape')],
  // 账号绑定行（键名沿用 phone）：官方符号库无电话类符号，语义改用 link（账号关联/绑定）——
  // 保留 SVG 值会因渲染端已改 SymbolGlyph 而空白（2026-11-26 用户实报账号绑定丢图标）。
  ['phone', $r('sys.symbol.link')],
  ['lock', $r('sys.symbol.lock')],
  ['book', $r('sys.symbol.book')],
  ['chevronRight', $r('sys.symbol.chevron_right')],
  // 设置项专属
  ['edit', $r('sys.symbol.pencil_line')],
  ['block', $r('sys.symbol.nosign')],
  ['export', $r('sys.symbol.share')],
  ['bell', $r('sys.symbol.bell')],
  ['system', $r('sys.symbol.gearshape')],
  ['dark', $r('sys.symbol.moon')],
  ['trash', $r('sys.symbol.trash')],
  ['policy', $r('sys.symbol.doc_text')],
  ['logout', $r('sys.symbol.arrow_right_and_square')],
  ['shield', $r('sys.symbol.checkmark_shield')],
]);

// 按名称解析设置页图标资源；未命中回退 chevronRight（箭头），避免空白
export function resolveSettingsIcon(name: string): Resource {
  const found: Resource | undefined = SETTINGS_ICONS.get(name);
  if (found !== undefined) {
    return found;
  }
  return $r('app.media.chevron_right');
}
