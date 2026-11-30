// 动作 / 状态 / 通知类型 → 线条图标资源 映射（Apple 风格极简线条 Logo）
// 与 tagIcons.ets 同源：用 Map<string, Resource> + 字面量 $r()，
// 既规避 ArkTS 索引访问禁令，又能在编译期校验资源确实存在。

import { NotificationType } from '../models/types';

const ACTION_ICONS: Map<string, Resource> = new Map<string, Resource>([
  // 动作（官方符号化，2026-11-26 P1：sys.symbol 资源须由 SymbolGlyph 渲染、不可走 Image）
  ['like', $r('sys.symbol.heart')],
  ['likeActive', $r('sys.symbol.heart_fill')],
  ['comment', $r('sys.symbol.message')],
  // 选中态填充形态（P1 fill 变体，快捷入口形态替换动画用）
  ['messageFill', $r('sys.symbol.message_fill')],
  ['likeFill', $r('sys.symbol.heart_fill')],
  ['bookmark', $r('sys.symbol.bookmark')],
  ['bookmarkActive', $r('sys.symbol.bookmark_fill')],
  ['share', $r('sys.symbol.share')],
  ['more', $r('sys.symbol.more')],
  ['send', $r('sys.symbol.paperplane')],
  ['follow', $r('sys.symbol.person_badge_plus')],
  // 通知类型
  ['system', $r('sys.symbol.bell')],
  // 状态 / 空态（guide/inbox/search 为插画，保留 SVG）
  ['lock', $r('sys.symbol.lock')],
  ['warning', $r('sys.symbol.exclamationmark_triangle')],
  ['guide', $r('app.media.empty_guide')],
  ['inbox', $r('app.media.empty_inbox')],
  ['search', $r('app.media.empty_search')],
  // 导航 / 控件
  ['back', $r('sys.symbol.chevron_left')],
  ['close', $r('sys.symbol.xmark')],
  ['chevronDown', $r('sys.symbol.chevron_down')],
  ['chevronUp', $r('sys.symbol.chevron_up')],
  ['chevronRight', $r('sys.symbol.chevron_right')],
  ['phone', $r('app.media.device_phone')],
  ['book', $r('sys.symbol.book')],
  // 编辑动作（编辑资料页「修改背景/修改头像」玻璃胶囊钮）：官方铅笔符号
  ['edit', $r('sys.symbol.pencil_line')],
  // 复制文案（主页分享）：官方叠文档符号，走 SymbolGlyph 通道
  ['copyText', $r('sys.symbol.doc_text_on_doc_text')],
  ['draftBox', $r('sys.symbol.archivebox')],
  ['trash', $r('sys.symbol.trash')],
  ['check', $r('sys.symbol.checkmark')],

  // 分享类型按钮
  ['shareWechat', $r('app.media.share_wechat')],
  ['shareLink', $r('app.media.share_link')],
  ['shareCard', $r('app.media.share_card')],
]);

// 按动作名解析线条图标资源；未命中回退 close（x）
export function resolveActionIcon(name: string): Resource {
  const found: Resource | undefined = ACTION_ICONS.get(name);
  if (found !== undefined) {
    return found;
  }
  return $r('sys.symbol.xmark');
}

// 基础形态 → 点击后第二形态（C-ICON-MORPH@1）。仅列有配对的键，无配对键回落自身。
const ACTION_ICON_MORPHS: Map<string, Resource> = new Map<string, Resource>([
  ['like', $r('sys.symbol.heart_fill')],
  ['likeActive', $r('sys.symbol.heart')],
  ['comment', $r('sys.symbol.message_fill')],
  ['bookmark', $r('sys.symbol.bookmark_fill')],
  ['bookmarkActive', $r('sys.symbol.bookmark')],
  ['share', $r('sys.symbol.arrowshape_turn_up_right_fill')],
  ['more', $r('sys.symbol.more_fill')],
  ['send', $r('sys.symbol.paperplane_fill')],
  ['follow', $r('sys.symbol.person_badge_checkmark')],
  ['lock', $r('sys.symbol.lock_fill')],
  ['warning', $r('sys.symbol.exclamationmark_triangle_fill')],
  ['back', $r('sys.symbol.chevron_left_circle')],
  ['close', $r('sys.symbol.xmark_circle')],
  ['chevronDown', $r('sys.symbol.chevron_up')],
  ['chevronUp', $r('sys.symbol.chevron_down')],
  ['chevronRight', $r('sys.symbol.chevron_right_circle')],
  ['book', $r('sys.symbol.book_open_fill')],
  ['trash', $r('sys.symbol.trash_fill')],
  ['check', $r('sys.symbol.checkmark_circle_fill')],
]);

// 解析点击后的形态资源；插画/SVG 等无配对图标原样返回自身（跳过形态动画）
export function resolveActionIconMorph(name: string): Resource {
  const found: Resource | undefined = ACTION_ICON_MORPHS.get(name);
  if (found !== undefined) {
    return found;
  }
  return resolveActionIcon(name);
}

// 通知类型 → 图标资源（ArkTS V1 不支持 obj[key] 索引访问，用 switch 分发）
export function notifIconRes(type: NotificationType | undefined): Resource {
  const t: NotificationType = type ?? 'system';
  switch (t) {
    case 'comment':
      return $r('sys.symbol.message');
    case 'up':
      return $r('sys.symbol.heart');
    case 'bookmark':
      return $r('sys.symbol.bookmark');
    case 'follow':
      return $r('sys.symbol.person_badge_plus');
    case 'mention':
      return $r('sys.symbol.paperplane');
    default:
      return $r('sys.symbol.bell');
  }
}
