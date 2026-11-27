import { prisma } from '../prisma';
import { DELETED_NICKNAME } from '../utils/userView';
import { isNotificationAllowed } from './notificationPrefService';
import { pushToUser } from './huaweiPush';
// @提及 昵称提取统一走 mentionService（与发帖正文同一口径/正则）
import { MentionRef, extractMentionNames } from './mentionService';
export { extractMentionNames };

// 通知类型（与前端 NotificationType 单一来源对齐）
export type NotificationType = 'comment' | 'up' | 'bookmark' | 'follow' | 'mention' | 'system';

// 依赖帖子的通知类型：帖子被删除（软删除/彻底删除）后，这类通知不应再出现在通知中心
const POST_RELATED_TYPES = ['comment', 'up', 'bookmark', 'mention'];
// 列表可选的类型筛选白名单（前端「系统通知」收纳页只取 system 消息）；
// 非法/未知类型忽略（不过滤），与分页参数「优雅降级」的既有约定一致。
const FILTERABLE_TYPES = ['comment', 'up', 'bookmark', 'follow', 'mention', 'system'];

export interface CreateNotificationInput {
  userId: number; // 接收者
  actorId?: number | null; // 触发者（系统消息为 null）
  type: NotificationType;
  postId?: number | null;
  commentId?: number | null; // 关联评论（@提及通知用于「点击定位到该评论」）
  content: string;
  pinned?: boolean; // 置顶（举报受理/审核等系统重要消息，列表恒在最前）
}

// 列表项（含触发者脱敏信息，便于前端直接渲染）
export interface NotificationItem {
  id: number;
  userId: number;
  actorId: number | null;
  type: string;
  postId: number | null;
  commentId: number | null;
  content: string;
  read: boolean;
  pinned: boolean;
  createdAt: Date;
  actor?: { id: number; nickname: string; avatar: string | null } | null;
}

export interface ListResult {
  list: NotificationItem[];
  pagination: { page: number; limit: number; total: number };
}

// 创建一条通知（内部/触发调用），写入前检查通知偏好：用户关闭该类通知时静默跳过。
export async function createNotification(input: CreateNotificationInput): Promise<void> {
  // 检查用户是否允许此类通知（不存在记录时默认允许）
  const allowed = await isNotificationAllowed(input.userId, input.type);
  if (!allowed) return;

  const created = await prisma.notification.create({
    data: {
      userId: input.userId,
      actorId: input.actorId ?? null,
      type: input.type,
      postId: input.postId ?? null,
      commentId: input.commentId ?? null,
      content: input.content,
      read: false,
      pinned: input.pinned ?? false,
    },
  });

  // 华为推送：通知落库后下发系统推送（未配置凭证 / 无设备 token 时静默降级，绝不阻断）。
  // data 随通知点击透传回客户端（want.parameters），客户端据此跳详情页而非只开首页。
  pushToUser(input.userId, pushTitle(input.type), toPushBody(input.type, input.content), {
    type: input.type,
    postId: input.postId ?? null,
    commentId: input.commentId ?? null,
    nid: created.id,
  }).catch(() => {});
}

// 推送标题按通知类型本地化（正文复用预渲染 content）
function pushTitle(type: string): string {
  switch (type) {
    case 'comment':
      return '新评论';
    case 'up':
      return '新赞';
    case 'bookmark':
      return '新收藏';
    case 'follow':
      return '新粉丝';
    case 'mention':
      return '有人提到了你';
    case 'system':
      return '系统通知';
    default:
      return '有据';
  }
}

// 推送文案 ≠ 通知中心文案。
// 站内通知中心保持中性措辞（用户在 App 内阅读，不需要额外关系标签）；
// 推送侧必须体现社交关系 —— 华为「订阅（社交动态类）」分类的要求，且要与 AGC 提交的
// 自分类权益申请示例口径一致，否则复审时可能被质疑「实际下发内容与申请不符」。
function toPushBody(type: string, content: string): string {
  if (type === 'comment' || type === 'up' || type === 'bookmark' || type === 'mention') {
    return `好友 ${content}`;
  }
  if (type === 'follow') {
    return `新粉丝 ${content}`;
  }
  return content;
}

// 用户帖子类通知中，帖子仍有效（存在且未移入废纸篓）的 postId 集合
// 用于列表/未读数过滤：帖子删除后其点赞/收藏/评论通知不应出现在通知中心
async function visiblePostIds(userId: number): Promise<number[]> {
  const rows = await prisma.notification.findMany({
    where: { userId, type: { in: POST_RELATED_TYPES }, postId: { not: null } },
    select: { postId: true },
    distinct: ['postId'],
  });
  const postIds: number[] = rows.map((r) => r.postId as number);
  if (postIds.length === 0) return [];
  const posts = await prisma.post.findMany({
    where: { id: { in: postIds }, deletedAt: null },
    select: { id: true },
  });
  return posts.map((p) => p.id);
}

// 构建可展示通知的查询条件：帖子类通知仅在帖子仍有效时返回；follow/system 等无帖子依赖的通知始终返回
async function visibleWhere(userId: number): Promise<any> {
  const validPostIds = await visiblePostIds(userId);
  return validPostIds.length > 0
    ? {
        userId,
        OR: [
          { type: { notIn: POST_RELATED_TYPES } },
          { postId: { in: validPostIds } },
        ],
      }
    : { userId, type: { notIn: POST_RELATED_TYPES } };
}

// 用户通知列表（分页，按时间倒序，含触发者信息）
// - type 可选：按通知类型筛选，支持逗号分隔多类（'up,bookmark'、'comment,mention'），
//   白名单外忽略，与帖子有效性过滤按 AND 合并，
//   避免直接覆盖 visibleWhere 里可能存在的 type 约束（如 { type: { notIn: POST_RELATED_TYPES } }）。
//   跨类型视图必须由服务端分页：前端三类快捷筛选里「赞和收藏」「评论」各含两种类型，
//   若客户端只对混合首页做本地过滤，未读数（跨全部分页）与可见行（仅第 1 页）口径不一致，
//   会出现「红点亮着但页面上找不到未读条目」且永远无法翻页清掉。
// 设计取舍：Notification 不建 @relation，actor 昵称/头像用单独查询按需补全，避免 Prisma include 推断为 never。
export async function listForUser(
  userId: number,
  params: { page?: number; limit?: number; type?: string } = {},
): Promise<ListResult> {
  const page = Math.max(1, Number(params.page ?? 1));
  const limit = Math.min(50, Math.max(1, Number(params.limit ?? 20)));
  const skip = (page - 1) * limit;

  const baseWhere = await visibleWhere(userId);
  const typeList: string[] = (typeof params.type === 'string' ? params.type : '')
    .split(',')
    .map((t: string) => t.trim())
    .filter((t: string) => FILTERABLE_TYPES.indexOf(t) >= 0);
  const where =
    typeList.length > 0 ? { AND: [baseWhere, { type: { in: typeList } }] } : baseWhere;
  const [rows, total] = await Promise.all([
    prisma.notification.findMany({
      where,
      // 置顶通知恒在最前（举报受理/审核等系统重要消息）；其余按时间倒序
      orderBy: [{ pinned: 'desc' }, { createdAt: 'desc' }],
      skip,
      take: limit,
    }),
    prisma.notification.count({ where }),
  ]);

  // 收集 actorId，批量查触发者昵称/头像
  const actorIds: number[] = rows
    .filter((n) => n.actorId !== null && n.actorId !== undefined)
    .map((n) => n.actorId as number);
  const actorMap = new Map<number, { id: number; nickname: string; avatar: string | null }>();
  if (actorIds.length > 0) {
    const actors = await prisma.user.findMany({
      where: { id: { in: actorIds } },
      select: { id: true, nickname: true, avatar: true, deletedAt: true },
    });
    for (const a of actors) {
      if (a.deletedAt) {
        // 已注销触发者：匿名化昵称/头像，前端据 nickname 显示「已注销用户」
        actorMap.set(a.id, { id: a.id, nickname: DELETED_NICKNAME, avatar: null });
      } else {
        actorMap.set(a.id, { id: a.id, nickname: a.nickname, avatar: a.avatar });
      }
    }
  }

  return {
    list: rows.map((n) => ({
      id: n.id,
      userId: n.userId,
      actorId: n.actorId,
      type: n.type,
      postId: n.postId,
      commentId: n.commentId,
      content: n.content,
      read: n.read,
      pinned: n.pinned,
      createdAt: n.createdAt,
      actor: n.actorId !== null && n.actorId !== undefined ? (actorMap.get(n.actorId) ?? null) : null,
    })),
    pagination: { page, limit, total },
  };
}

// 未读总数（与列表同源过滤：不存在的帖子相关通知不计入未读）
export async function unreadCount(userId: number): Promise<number> {
  const where = await visibleWhere(userId);
  return prisma.notification.count({ where: { ...where, read: false } });
}

// 未读按类型分布（与 unreadCount 同源可见性过滤，六类恒有键、缺省 0）。
// 消息页三类快捷筛选红点的数据源——此前客户端从「已加载的一页列表」里数未读项，
// 未读不在第一页时红点永远为 0（形同虚设），必须由服务端按类型给权威计数。
export async function unreadCountByType(userId: number): Promise<Record<string, number>> {
  const where = await visibleWhere(userId);
  const grouped = await prisma.notification.groupBy({
    by: ['type'],
    where: { ...where, read: false },
    _count: { _all: true },
  });
  const out: Record<string, number> = { comment: 0, up: 0, bookmark: 0, follow: 0, mention: 0, system: 0 };
  for (const g of grouped) {
    out[g.type] = g._count._all;
  }
  return out;
}

// 标记单条已读（校验归属，否则抛错由路由转 403）
export async function markRead(id: number, userId: number): Promise<void> {
  const n = await prisma.notification.findUnique({ where: { id } });
  if (!n) return; // 幂等：不存在视为已处理
  if (n.userId !== userId) {
    const err = new Error('只能操作自己的通知');
    (err as any).reason = 'forbidden';
    throw err;
  }
  await prisma.notification.update({ where: { id }, data: { read: true } });
}

// 全部已读
export async function markAllRead(userId: number): Promise<number> {
  const res = await prisma.notification.updateMany({
    where: { userId, read: false },
    data: { read: true },
  });
  return res.count;
}

export async function deleteForUser(userId: number, ids: number[]): Promise<number> {
  const uniqueIds = Array.from(new Set(ids));
  if (uniqueIds.length === 0) return 0;
  const res = await prisma.notification.deleteMany({
    where: { id: { in: uniqueIds }, userId },
  });
  return res.count;
}

// ===== 安全触发辅助（供评论/互动服务调用，绝不阻断主流程） =====

// 评论中 @提及：命中真实用户则发 mention 通知
// commentId：被提及评论的 id，随通知落库（前端点通知据此定位到该评论）
// excludeIds：自己/帖子作者/被回复的评论作者等已收过通知的对象，避免重复打扰
// mentionRefs：编辑器显式选择（精确到 userId，调用方已用 resolveMentionRefs 校验）——
//   提供时仅通知选择到的用户（重名用户不会被误@）；缺失时回退按昵称解析（兼容老客户端/手输场景）
export async function notifyCommentMentions(
  postId: number,
  commentId: number,
  actorId: number,
  content: string,
  excludeIds: ReadonlySet<number>,
  mentionRefs?: MentionRef[]
): Promise<void> {
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';

  // 显式路径：只通知点选到的精确用户（重名用户不会被误扰）
  if (mentionRefs !== undefined && mentionRefs.length > 0) {
    for (const ref of mentionRefs) {
      if (excludeIds.has(ref.userId)) {
        continue;
      }
      await createNotification({
        userId: ref.userId,
        actorId,
        type: 'mention',
        postId,
        commentId,
        content: `${nickname} 在评论中提到了你`,
      });
    }
    return;
  }

  // 回退路径：按昵称命中全部真实同名用户（保证手输场景不遗漏）
  const names = extractMentionNames(content);
  if (names.length === 0) {
    return;
  }
  const users = await prisma.user.findMany({
    where: { nickname: { in: names }, deletedAt: null },
    select: { id: true },
  });
  if (users.length === 0) {
    return;
  }
  for (const u of users) {
    if (excludeIds.has(u.id)) {
      continue;
    }
    await createNotification({
      userId: u.id,
      actorId,
      type: 'mention',
      postId,
      commentId,
      content: `${nickname} 在评论中提到了你`,
    });
  }
}

// 评论：通知帖子作者（自己评论自己不发通知）
// commentId：新评论 id，随通知落库（点击通知精准定位到该条评论）
export async function notifyOnComment(postId: number, actorId: number, commentId: number): Promise<void> {
  const post = await prisma.post.findUnique({ where: { id: postId }, select: { userId: true } });
  if (!post || post.userId === actorId) return;
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';
  await createNotification({
    userId: post.userId,
    actorId,
    type: 'comment',
    postId,
    commentId,
    content: `${nickname} 评论了你的帖子`,
  });
}

// 楼中楼回复：通知被回复的评论作者（自己回复自己不发；
// 若被回复人恰为帖子作者，则已有「评论了你的帖子」通知，不重复打扰）
// commentId：新回复的 id，随通知落库（点击通知精准定位到该条回复）
export async function notifyOnCommentReply(
  postId: number,
  actorId: number,
  parentUserId: number | null,
  commentId: number
): Promise<void> {
  if (parentUserId === null || parentUserId === actorId) return; // 自己回复自己不发通知
  // 被回复人是否即帖子作者：需查帖子真实作者（不能拿帖子 ID 比对）
  const post = await prisma.post.findUnique({ where: { id: postId }, select: { userId: true } });
  if (!post || post.userId === parentUserId) return; // 作者已有「评论了你的帖子」，不重复打扰
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';
  await createNotification({
    userId: parentUserId,
    actorId,
    type: 'comment',
    postId,
    commentId,
    content: `${nickname} 回复了你的评论`,
  });
}

// 顶/收藏：通知帖子作者（自己操作自己不发通知）
export async function notifyOnInteract(
  postId: number,
  actorId: number,
  type: 'up' | 'bookmark',
): Promise<void> {
  const post = await prisma.post.findUnique({ where: { id: postId }, select: { userId: true } });
  if (!post || post.userId === actorId) return;
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';
  const verb = type === 'up' ? '顶了' : '收藏了';
  await createNotification({
    userId: post.userId,
    actorId,
    type,
    postId,
    content: `${nickname} ${verb}你的帖子`,
  });
}

// 评论点赞（顶评论）：通知评论作者（自己顶自己评论不发）
// postId + commentId 都带上：点击通知精准定位到该条评论
export async function notifyOnCommentUp(commentId: number, actorId: number): Promise<void> {
  const comment = await prisma.comment.findUnique({
    where: { id: commentId },
    select: { userId: true, postId: true },
  });
  if (!comment || comment.userId === actorId) return; // 评论不存在 / 自己顶自己评论不发
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';
  await createNotification({
    userId: comment.userId,
    actorId,
    type: 'up',
    postId: comment.postId,
    commentId,
    content: `${nickname} 赞了你的评论`,
  });
}

// 关注：通知被关注者（自己关注自己不发通知；与 notifyOnComment 同构）
export async function notifyOnFollow(receiverId: number, actorId: number): Promise<void> {  if (receiverId === actorId) return; // 自己关注自己不发通知
  const actor = await prisma.user.findUnique({
    where: { id: actorId },
    select: { nickname: true },
  });
  const nickname = actor?.nickname ?? '有人';
  await createNotification({
    userId: receiverId,
    actorId,
    type: 'follow',
    content: `${nickname} 关注了你`,
  });
}

// 系统通知（actorId=null, type='system'）
// 用于：帖子被举报下架 → 通知作者；审核通过/拒绝 → 通知作者；举报处理完成 → 通知举报人。
// pinned 为 true 时该通知在消息中心恒置顶（举报受理/审核等重要系统消息）。
// commentId：评论类系统消息（评论被下架/审核结果/举报回执）的精准定位目标。
export async function notifySystem(
  userId: number,
  content: string,
  postId?: number | null,
  pinned?: boolean,
  commentId?: number | null
): Promise<void> {
  await createNotification({
    userId,
    actorId: null,
    type: 'system',
    content,
    postId: postId ?? null,
    commentId: commentId ?? null,
    pinned: pinned ?? false,
  });
}
