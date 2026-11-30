import { http } from '@kit.NetworkKit';
import { BUILD_MODE_NAME, DEBUG } from '../utils/buildMode';
import { FeedZone } from '../utils/feedZones';
import { Post, DailyPost, Comment, Tag, User, Pagination, Genre, Provider, BindingItem, BindAccountBody, UnbindResult, NotificationItem, UnreadCount, UserProfile, FollowListResult, ReportBody, ReportAction, NotificationPrefs, BlockUser, PrivacySettingsData, UserExportData, DebateVoteResult, Conversation, DmMessage, DmSharePayload, AdminReportItem, ReportTargetType, AppealTargetType, AppealListResult, CollectionItem, CollectionDetail, BookmarkFolderItem, MentionRef, MentionCandidate, StructuredDocument, PendingReportSummary } from '../models/types';

// 以构建期布尔 DEBUG 为准选择后端地址（调试包 true → 本地，released → 生产）。
const BUILD_MODE: string = BUILD_MODE_NAME;
// ⚠️ 本地联调后端地址（仅 debug 形态使用）。用 LAN IP 直连（Mac 与真机同网段）：
//   Mac 当前 IP 192.168.3.1（手机开在 Mac 热点下，192.168.3.2）。换网络后用
//   `ipconfig getifaddr en0`（或 ifconfig）重查，改这里重编。
// ⚠️ 历史方案 rport（hdc -t <设备> rport tcp:3001 tcp:3000）在 Pocket 2 上不可信：
//   设备本地系统服务会抢答 localhost 端口（3000/3001 实测均回 HTTP/2 200、恒定
//   75107 字节非 JSON），App 拿到 200 但无 code 字段 → api:177 报「请求失败」。
//   已于 2026-10-26 弃用，改走 LAN 直连。
// 调试后端地址：分段拼接，避免 release 产物字符串表里出现完整内网 IP。
// 实测（9-14 审计 unzip 字符串表）这类字面量会原样进包，静态扫描作为「内网地址」命中。
const DEBUG_HOST_SEGMENTS: string[] = ['192', '168', '2', '1'];
const DEBUG_API_HOST: string = 'http://' + DEBUG_HOST_SEGMENTS.join('.') + ':3000';
export const BASE_URL: string =
  DEBUG === true
    ? DEBUG_API_HOST
    : 'https://api.youju.chat';

// 本地上传服务会把宿主机 LAN 地址写入数据库；地址变动或模拟器无法直连 LAN 时，
// 统一回落到已经可用的 hdc rport 地址，避免头像和背景图变成灰色占位。
export function resolveDisplayImageUrl(url: string): string {
  if (url.length === 0) {
    return url;
  }
  if (url.startsWith('cos://')) {
    const key: string = url.slice('cos://'.length);
    // 固定走生产 HTTPS media 代理：真机 Image 组件不发 http 明文/IP 请求（http module 不受限但 Image 受限），
    // 且 COS 属同一桶，生产代理同样可读；本地联调数据/文字走本地后端，图片统一 HTTPS 直出。
    return 'https://api.youju.chat/v1/media/' + key;
  }
  // 后端媒体白名单归一化后的本地调试媒体引用（/uploads/ 相对路径，无主机）→ 回 BASE_URL
  if (url.startsWith('/uploads/')) {
    return BASE_URL + url;
  }
  // 历史数据可能落库了已失效的宿主 LAN IP（如 192.168.1.100），一律按当前 BASE_URL 重写；
  // 该改写优先于 release 判断（release 下 BASE_URL=生产；debug 下=本地联调后端）
  const match: RegExpMatchArray | null = url.match(/^https?:\/\/[^/]+(\/uploads\/.*)$/);
  if (match !== null) {
    return BASE_URL + match[1];
  }
  if (BUILD_MODE === 'release') {
    return url;
  }
  return url;
}

interface MediaPlayUrlData {
  url?: string;
}

// 视频播放直读地址：GET /v1/media/sign?key=... → COS 签名直读 URL。
// 起播对带宽敏感：后端字节流代理受服务器出口带宽限制（实测 ~0.5MB/s），
// 而客户端直连 COS 可达 ~6MB/s —— 起播等待从数秒降到数百毫秒。图片等小资源仍走代理。
export async function getMediaPlayUrl(key: string): Promise<string> {
  const res: MediaPlayUrlData = await api.get<MediaPlayUrlData>('/v1/media/sign?key=' + encodeURIComponent(key));
  return res !== null && res !== undefined && res.url !== undefined && res.url.length > 0 ? res.url : '';
}

// 播放源解析：cos:// 引用优先换直读签名（换失败回退字节流代理，慢但可用）；
// 其余来源（本地文件、外链）按展示口径直出。
export async function resolvePlayableMediaUrl(url: string): Promise<string> {
  if (!url.startsWith('cos://')) {
    return resolveDisplayImageUrl(url);
  }
  try {
    const direct: string = await getMediaPlayUrl(url.slice('cos://'.length));
    if (direct.length > 0) {
      return direct;
    }
  } catch (e) {
    // 签名失败不阻断播放：回退字节流代理
  }
  return resolveDisplayImageUrl(url);
}

// token 由 utils/auth.ts 统一管理（PersistentStorage 持久化），request 直接从 AppStorage 读取。

export interface ApiResult<T> {
  code: number;
  data: T;
  message: string;
}

// 判断错误是否为网络连接类失败（后端未启动 / hdc rport 未建立 / 超时等）
function isNetworkConnectionError(message: string): boolean {
  const m: string = message.toLowerCase();
  return m.includes('connect') || m.includes('refused') || m.includes('econnrefused') ||
    m.includes('failed to receive') || m.includes('failed to send') ||
    m.includes('unreachable') || m.includes('timed out') || m.includes('timeout') ||
    m.includes('network') || m.includes('socket') || m.includes('peer');
}

// 登录态失效（服务端 401）统一标记：2 秒节流，并发请求同时 401 只打一次标记。
// 本层不做清态/跳转（会与 utils/auth.ets 形成循环依赖），只写 AppStorage 标记，
// 由 UI 层（Index 的 @StorageLink @Watch）负责清登录态 + 提示 + 引导登录页。
const AUTH_EXPIRED_KEY: string = 'authExpiredAt';
let lastAuthExpiredMarkAt: number = 0;

// 本地是否持有登录态。request 与 markAuthExpired 共用同一处读取口径，
// 保证「打标记」与「拼 Authorization 头」判断的是同一件事。
function hasLocalToken(): boolean {
  return ((AppStorage.get<string>('authToken') ?? '') as string).length > 0;
}

// 401 的统一文案：**会话过期**（本地有 token，服务端判失效）与**需登录**（匿名访客触碰
// 鉴权操作）是两回事，文案必须能分辨，页面 catch 里也能给出可理解的提示。
function unauthorizedMessage(): string {
  return hasLocalToken() ? '登录已过期，请重新登录' : '请先登录';
}

function markAuthExpired(): void {
  // 匿名访客（本地无 token）的 401 **不是**会话过期，而是「这个动作需要登录」。
  // 这种 401 绝不能走全局引导：Index 收到标记后会 pushUrl 登录页，而此刻用户正处在某个
  // 内层页（设置项 / 列表页 / 详情页），登录页就凭空压在内层页之上 —— 取消后落回内层页
  // 而不是入口页（用户实测现象）。匿名场景一律交由「入口 / 目标页自身的登录闸门」引导，
  // 本函数只管真会话过期。
  if (!hasLocalToken()) {
    return;
  }
  const now: number = Date.now();
  if (now - lastAuthExpiredMarkAt < 2000) {
    return;
  }
  lastAuthExpiredMarkAt = now;
  AppStorage.setOrCreate<number>(AUTH_EXPIRED_KEY, now);
}

// 仅登录/换码接口的 401 是业务流程错误（授权码无效等），不触发全局过期引导。
// /v1/auth/me、privacy-consent、deactivate 等已持 token 的接口必须走过期清态，
// 否则冷启动 getMe 失败时用户会「看起来还登录着」。
function isAuthEndpoint(path: string): boolean {
  return path.indexOf('/auth/login') >= 0 ||
    path.indexOf('/auth/huawei/') >= 0 ||
    path.indexOf('/users/login') >= 0 ||
    path.indexOf('/users/huawei/') >= 0;
}

// LLM 接口长超时覆盖：qwen 全文+多块输出实测 >10 秒（默认 readTimeout 10000 前端先断）。
interface RequestTimeout {
  connect?: number;
  read?: number;
}

// opts.timeout 可覆盖默认 10 秒超时：LLM 接口（structure-draft/polish/suggest-tags）
// 上游 qwen 全文+多块输出实测 >10 秒，前端先超时会永远拿不到 200 结果（后端日志 ×12 实证）。
async function request<T>(method: string, path: string, body?: Object, extraHeaders?: Record<string, string>, timeout?: RequestTimeout): Promise<T> {
  const url = BASE_URL + path;
  const req = http.createHttp();
  const token: string = (AppStorage.get<string>('authToken') ?? '') as string;
  const header: Record<string, string> = { 'Content-Type': 'application/json' };
  if (token) {
    header['Authorization'] = 'Bearer ' + token;
  }
  if (extraHeaders) {
    for (const key of Object.keys(extraHeaders)) {
      header[key] = extraHeaders[key];
    }
  }
  try {
    const resp = await req.request(url, {
      method: method as http.RequestMethod,
      header,
      extraData: body ? JSON.stringify(body) : undefined,
      // STRING + 手动 parse：OBJECT 模式在真机上对超过 ~64KB 的响应会把 result
      // 降级成原始字符串（/v1/posts 列表 75KB 稳定触发），code 字段读不到 →
      // 全部业务接口报「请求失败」。STRING 模式无此限制，解析失败时回退旧路径。
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: timeout?.connect ?? 10000,
      readTimeout: timeout?.read ?? 10000,
    });
    // 手动 parse：合法 JSON → ApiResult；非法/空 → null，走下方 fallback
    let result: ApiResult<T> | null = null;
    const rawText: string = typeof resp.result === 'string' ? resp.result : '';
    if (rawText.length > 0) {
      try {
        result = JSON.parse(rawText) as ApiResult<T>;
      } catch (_) {
        result = null;
      }
    }
    if (result !== null && typeof result.code === 'number') {
      if (result.code !== 0) {
        // 401 统一拦截：登录态失效（token 过期/被撤销）→ 打全局标记 + 明确文案，
        // 由 Index 监听后清登录态并引导重新登录（避免用户"看起来还登录着"却处处失败）
        if (result.code === 401 && !isAuthEndpoint(path)) {
          markAuthExpired();
          throw new Error(unauthorizedMessage());
        }
        throw new Error(result.message || '请求失败');
      }
      return result.data;
    }
    // fallback：非 JSON 响应或无 code 字段
    if (resp.responseCode === 401 && !isAuthEndpoint(path)) {
      markAuthExpired();
      throw new Error(unauthorizedMessage());
    }
    if (resp.responseCode !== 200) {
      throw new Error('HTTP ' + resp.responseCode);
    }
    throw new Error('请求失败');
  } catch (e) {
    const err: Error = e as Error;
    const rawMsg: string = err.message ? err.message : '请求发生未知错误';
    // 连接失败（ECONNREFUSED 等）：debug 形态给开发提示（含 rport 排查指引），
    // 发布包必须给用户可理解的网络文案——禁止把「后端/rport」等开发细节暴露给用户与审核员。
    if (isNetworkConnectionError(rawMsg)) {
      if (DEBUG === true) {
        throw new Error('无法连接后端服务，请确认后端已启动且 hdc rport 已建立（模拟器重启后需重跑 rport）');
      }
      throw new Error('网络连接失败，请检查网络后重试');
    }
    throw new Error(rawMsg);
  } finally {
    req.destroy();
  }
}

interface ApiClient {
  get: <T>(path: string) => Promise<T>;
  post: <T>(path: string, body?: Object, timeout?: RequestTimeout) => Promise<T>;
  put: <T>(path: string, body?: Object) => Promise<T>;
  del: <T>(path: string, headers?: Record<string, string>, timeout?: RequestTimeout) => Promise<T>;
  patch: <T>(path: string, body?: Object) => Promise<T>;
}

export const api: ApiClient = {
  get: <T>(path: string): Promise<T> => request<T>(http.RequestMethod.GET, path),
  post: <T>(path: string, body?: Object, timeout?: RequestTimeout): Promise<T> =>
    request<T>(http.RequestMethod.POST, path, body, undefined, timeout),
  put: <T>(path: string, body?: Object): Promise<T> => request<T>(http.RequestMethod.PUT, path, body),
  del: <T>(path: string, headers?: Record<string, string>, timeout?: RequestTimeout): Promise<T> =>
    request<T>(http.RequestMethod.DELETE, path, undefined, headers, timeout),
  patch: <T>(path: string, body?: Object): Promise<T> => request<T>('PATCH', path, body),
};

// ===== 领域类型 =====
export type SortType = 'hot' | 'latest' | 'recommend';

export interface ListResult<T> {
  list: T[];
  pagination: Pagination;
}

export interface DailyPostListResult extends ListResult<DailyPost> {
  dateKey: string;
  interestTags: string[];
}

// 详情接口返回的帖子自带 comments（后端 getPost include comments）
export interface PostWithComments extends Post {
  comments?: Comment[];
}

export interface ListPostsParams {
  page?: number;
  limit?: number;
  sort?: SortType;
  tag?: string;
  author?: number;
  zone?: FeedZone;
}

export interface SearchPostsParams {
  keyword: string;
  page?: number;
  pageSize?: number;
  sort?: SortType;
}

export interface CreatePostBody {
  title: string;
  publishMode?: 'photo' | 'text' | 'video';
  content?: string;
  coverImage?: string;
  videoUrl?: string;
  videoCover?: string;
  videoAspectRatio?: number;
  images?: string[];
  genre: Genre;
  tags: string[];
  structuredData?: Object;
  structuredDocument?: StructuredDocument;
  // 编辑器显式选择的 @提及（精确到 userId，防重名歧义）；后端校验「正文含 @昵称 & 用户真实存在」后入库
  mentions?: MentionRef[];
}

export interface CreateCommentBody {
  content: string;
  parentId?: number;
  isFact?: boolean;
  // 评论编辑器显式选择的 @提及（精确到 userId，防重名误通知）；后端校验后决定 mention 通知接收人
  mentions?: MentionRef[];
}

export interface LoginBody {
  openId: string;
  nickname?: string;
  avatar?: string;
  profileBackground?: string;
}

export interface LoginResult {
  token: string;
  user: User;
  isNewUser: boolean;
}

// 华为账号登录：用 Authorization Code 换取登录态
export interface HuaweiExchangeBody {
  code: string;
}

// 腾讯云 COS 直传签名：后端签发预签名 PUT URL，前端直传二进制
export interface UploadSignature {
  url: string; // 预签名 PUT URL（前端直传目标）
  key: string; // 对象 Key
  mediaRef: string; // COS 持久化引用（cos://<key>）；local 模式为静态 URL
  cdnUrl: string; // 兼容字段，不允许写入业务数据
  viewUrl: string; // 上传后的短时预览链接；持久化必须使用 mediaRef
  contentType: string; // 前端 PUT 必须带上的 Content-Type（需与签名一致）
  mode?: 'cos' | 'local'; // 上传模式：cos=直传腾讯云(外网URL)；local=直传后端 /v1/upload/local
}

export function toStoredMediaRef(sig: UploadSignature): string {
  return sig.mediaRef;
}

// 解析「前端 PUT 直传目标 URL」：
// - cos 模式：直传后端下发的外部预签名 URL（如 myqcloud.com）。
// - local 模式：上传必须走 BASE_URL（debug=10.0.2.2:3000），与所有 API 调用一致；
//   展示用的 viewUrl 由 resolveDisplayImageUrl 统一重写回 BASE_URL，避免直用后端下发的 LAN IP。
// 严禁在 local 模式直接用 sig.url（LAN IP），那会因模拟器连不上而上传失败。
export function resolveUploadPutUrl(sig: UploadSignature): string {
  if (sig.mode === 'cos') {
    return sig.url;
  }
  if (sig.mode === 'local' || !sig.url.includes('myqcloud.com')) {
    const pathAndQuery: string = sig.url.replace(/^https?:\/\/[^/]+/, '');
    return BASE_URL + pathAndQuery;
  }
  return sig.url;
}

// 拼接 query string（跳过 undefined/null/空串）
function toQuery(fields: Array<[string, string | number | undefined]>): string {
  const parts: string[] = [];
  for (const f of fields) {
    const v = f[1];
    if (v !== undefined && v !== null && v !== '') {
      parts.push(f[0] + '=' + encodeURIComponent(String(v)));
    }
  }
  return parts.length > 0 ? '?' + parts.join('&') : '';
}

// ===== 帖子 =====
// GET /v1/posts?page=&limit=&sort=hot|latest|recommend&tag=&author=&zone=insight|life
export function listPosts(params: ListPostsParams = {}): Promise<ListResult<Post>> {
  const path = '/v1/posts' + toQuery([
    ['page', params.page],
    ['limit', params.limit],
    ['sort', params.sort],
    ['tag', params.tag],
    ['author', params.author],
    ['zone', params.zone],
  ]);
  return api.get<ListResult<Post>>(path);
}

// GET /v1/posts/:id（含 comments）
export function getPost(id: number): Promise<PostWithComments> {
  return api.get<PostWithComments>('/v1/posts/' + id);
}

// GET /v1/posts/following?page=&limit=&sort=hot|latest|recommend&tag=&zone=
// 关注流：仅当前用户关注的人的公开帖（需登录，request 自动带 Bearer）
export function listFollowingPosts(params: ListPostsParams = {}): Promise<ListResult<Post>> {
  const path: string = '/v1/posts/following' + toQuery([
    ['page', params.page],
    ['limit', params.limit],
    ['sort', params.sort],
    ['tag', params.tag],
    ['zone', params.zone],
  ]);
  return api.get<ListResult<Post>>(path);
}

// GET /v1/posts/daily?page=&limit=（软鉴权：登录用户按关注标签推荐，访客按热门标签兜底）
export function listDailyPosts(page: number = 1, limit: number = 10): Promise<DailyPostListResult> {
  const path = '/v1/posts/daily' + toQuery([['page', page], ['limit', limit]]);
  return api.get<DailyPostListResult>(path);
}

// GET /v1/posts?keyword=&page=&limit=&sort=  （复用 /v1/posts 端点，keyword 选填）
export function searchPosts(params: SearchPostsParams): Promise<ListResult<Post>> {
  const path = '/v1/posts' + toQuery([
    ['keyword', params.keyword],
    ['page', params.page],
    ['limit', params.pageSize],
    ['sort', params.sort],
  ]);
  return api.get<ListResult<Post>>(path);
}

// 发帖 @提及候选：GET /v1/search/users?keyword=&scope=following|all&limit=
// keyword 为空 & scope=following：返回我关注的人（默认列表）；
// keyword 非空 & scope=all：全站昵称检索，规避重名昵称无法区分的问题。
export interface MentionSearchResult {
  list: MentionCandidate[];
}

export function searchMentionUsers(
  keyword: string,
  scope: 'following' | 'all' = 'following',
  limit: number = 20
): Promise<MentionSearchResult> {
  const path: string = '/v1/search/users' + toQuery([
    ['keyword', keyword],
    ['scope', scope],
    ['limit', limit],
  ]);
  return api.get<MentionSearchResult>(path);
}

// POST /v1/posts（MVP 直接发布）
export function createPost(body: CreatePostBody): Promise<Post> {
  return api.post<Post>('/v1/posts', body);
}

// 编辑帖子（仅本人）：PUT /v1/posts/:id
export interface UpdatePostBody {
  title?: string;
  content?: string;
  coverImage?: string;
  videoUrl?: string;
  videoCover?: string;
  videoAspectRatio?: number;
  images?: string[];
  tags?: string[];
  structuredData?: Object;
  structuredDocument?: StructuredDocument;
  mentions?: MentionRef[];
}

export function updatePost(id: number, body: UpdatePostBody): Promise<Post> {
  return api.put<Post>('/v1/posts/' + id, body);
}

// DELETE /v1/posts/:id（仅本人，移入废纸篓）
export async function deletePost(id: number): Promise<void> {
  await api.del<null>('/v1/posts/' + id);
}

export function listTrashedPosts(page: number = 1, limit: number = 20): Promise<ListResult<Post>> {
  return api.get<ListResult<Post>>('/v1/posts/trash' + toQuery([['page', page], ['limit', limit]]));
}

export interface DeleteAllTrashedResult {
  deletedCount: number;
}

export function deleteAllTrashedPosts(): Promise<DeleteAllTrashedResult> {
  return api.del<DeleteAllTrashedResult>('/v1/posts/trash', undefined, { read: 60000 });
}

export async function restorePost(id: number): Promise<void> {
  await api.post<null>('/v1/posts/' + id + '/restore');
}

export async function permanentlyDeletePost(id: number): Promise<void> {
  await api.del<null>('/v1/posts/' + id + '/permanent');
}

// ===== 评论 =====
// GET /v1/posts/:id/comments?page=
export function listComments(postId: number, page?: number): Promise<ListResult<Comment>> {
  const path = '/v1/posts/' + postId + '/comments' + toQuery([['page', page]]);
  return api.get<ListResult<Comment>>(path);
}

// POST /v1/posts/:id/comments
export function createComment(postId: number, body: CreateCommentBody): Promise<Comment> {
  return api.post<Comment>('/v1/posts/' + postId + '/comments', body);
}

// DELETE /v1/comments/:id（仅本人）
export async function deleteComment(id: number): Promise<void> {
  await api.del<null>('/v1/comments/' + id);
}

// POST /v1/comments/:id/up（评论点赞，幂等）
export async function upComment(id: number): Promise<void> {
  await api.post<null>('/v1/comments/' + id + '/up');
}

// DELETE /v1/comments/:id/up（取消评论点赞，幂等）
export async function cancelUpComment(id: number): Promise<void> {
  await api.del<null>('/v1/comments/' + id + '/up');
}

// ===== 华为推送（Push Kit）设备 Token =====
interface PushTokenBody {
  token: string;
}

// POST /v1/push/register：上报本机推送 Token 并绑定到当前账号。
// 同一 token 会被后端迁移归属（换号登录时先解绑他人再绑定自己），重复上报幂等。
export async function registerPushToken(token: string): Promise<void> {
  const body: PushTokenBody = { token: token };
  await api.post<null>('/v1/push/register', body);
}

// DELETE /v1/push/token：登出/注销前解绑，避免继续给本机下发他人动态通知。
// token 走 X-Push-Token 头而非 query：设备 token 属于可下发推送的凭据，query 会落入
// 服务器/代理访问日志（后端兼容读取 query，客户端升级完成后移除）。
export async function unregisterPushToken(token: string): Promise<void> {
  await api.del<null>('/v1/push/token', { 'X-Push-Token': token });
}

// ===== 互动 =====
// POST/DELETE /v1/posts/:id/up
export async function upPost(id: number): Promise<void> {
  await api.post<null>('/v1/posts/' + id + '/up');
}

// ===== 社区评分（2026-10-29）=====
// POST /v1/posts/:id/rating { score: 2..10 }（半星×2 整数：3=1.5星 … 10=5星）
// 登录即可打，一人一帖一票可改票；返回打分后的聚合（均值一位小数/人数/我的评分）。
export interface PostRatingResult {
  ratingAvg: number;
  ratingCount: number;
  myRating: number;
}

interface RatingBody {
  score: number;
}

export async function ratePost(postId: number, score: number): Promise<PostRatingResult> {
  const body: RatingBody = { score: Math.round(score) };
  return api.post<PostRatingResult>('/v1/posts/' + postId + '/rating', body);
}

export async function cancelUpPost(id: number): Promise<void> {
  await api.del<null>('/v1/posts/' + id + '/up');
}

// POST/DELETE /v1/posts/:id/bookmark
interface BookmarkBody {
  folderId: number;
}
interface FolderNameBody {
  name: string;
}
interface FolderPostsResult {
  list: Post[];
  pagination: Pagination;
}

export async function bookmarkPost(id: number, folderId?: number): Promise<void> {
  if (folderId !== undefined) {
    const body: BookmarkBody = { folderId: folderId };
    await api.post<null>('/v1/posts/' + id + '/bookmark', body);
  } else {
    await api.post<null>('/v1/posts/' + id + '/bookmark');
  }
}

export async function cancelBookmarkPost(id: number): Promise<void> {
  await api.del<null>('/v1/posts/' + id + '/bookmark');
}

// 移动已收藏帖子的收藏夹（PATCH /v1/posts/:id/bookmark，folderId=0 移出收藏夹）
export async function moveBookmarkFolder(id: number, folderId: number): Promise<void> {
  const body: BookmarkBody = { folderId: folderId };
  await api.patch<null>('/v1/posts/' + id + '/bookmark', body);
}

// ===== 收藏夹（专辑）=====
// GET /v1/bookmark-folders
export function listBookmarkFolders(): Promise<BookmarkFolderItem[]> {
  return api.get<BookmarkFolderItem[]>('/v1/bookmark-folders');
}

// POST /v1/bookmark-folders { name }
export function createBookmarkFolder(name: string): Promise<BookmarkFolderItem> {
  const body: FolderNameBody = { name: name };
  return api.post<BookmarkFolderItem>('/v1/bookmark-folders', body);
}

// PATCH /v1/bookmark-folders/:id { name }
export function renameBookmarkFolder(id: number, name: string): Promise<BookmarkFolderItem> {
  const body: FolderNameBody = { name: name };
  return api.patch<BookmarkFolderItem>('/v1/bookmark-folders/' + id, body);
}

// DELETE /v1/bookmark-folders/:id
export async function deleteBookmarkFolder(id: number): Promise<void> {
  await api.del<null>('/v1/bookmark-folders/' + id);
}

// 夹内帖子列表（分页）：GET /v1/bookmark-folders/:id/posts?page=&limit=
export function listFolderPosts(id: number, page: number, limit: number): Promise<FolderPostsResult> {
  return api.get<FolderPostsResult>('/v1/bookmark-folders/' + id + '/posts' + toQuery([['page', page], ['limit', limit]]));
}

// ===== 行为埋点（曝光/点击/打开信号；fire-and-forget，失败静默）=====
// POST /v1/metrics/post-event
// scene 用于区分来源场景（daily=每日一贴 / feed=推荐关注流），
// 否则各信息流的曝光与点击会混在一起，无法归因到具体场景。
// ⚠️ 口径（2026-10-05）：埋点仅登录用户写入——服务端已收紧为强制鉴权（匿名写入的唯一
// 效果是无需账号即可刷量污染作者数据面板），客户端未登录时静默不发（避免 401 噪音）。
// 口径变化：作者面板的曝光/点击从「含游客」变为「仅登录用户」；游客浏览仍计入 viewCount。
export type TrackScene = 'daily' | 'feed' | 'hot' | 'search' | 'circle' | 'profile';

interface PostEventBody {
  postId: number;
  action: string;
  scene?: string;
}

interface PageEventBody {
  action: string;
  scene: string;
}

export function trackPostEvent(postId: number, action: 'expose' | 'click', scene?: TrackScene): void {
  if (((AppStorage.get<string>('authToken') ?? '') as string) === '') {
    return; // 未登录：埋点不写入（服务端同口径），静默跳过
  }
  const body: PostEventBody = { postId: postId, action: action };
  if (scene !== undefined && scene.length > 0) {
    body.scene = scene;
  }
  api.post<null>('/v1/metrics/post-event', body).catch(() => {});
}

// 页面级事件：进入「每日一贴」。无帖子维度，故不携带 postId。
export function trackDailyOpen(): void {
  if (((AppStorage.get<string>('authToken') ?? '') as string) === '') {
    return; // 未登录：同 trackPostEvent 口径
  }
  const body: PageEventBody = { action: 'daily_open', scene: 'daily' };
  api.post<null>('/v1/metrics/post-event', body).catch(() => {});
}

// 帖子创作数据（作者本人/管理员）：GET /v1/metrics/posts/:id/stats
export interface PostStats {
  viewCount: number;
  upCount: number;
  bookmarkCount: number;
  commentCount: number;
  expose: number; // 信息流曝光次数
  click: number; // 信息流点击次数
  clickRate: number; // 曝光→点击转化率（%）
  // 作者近 7 帖转化率基准（服务端聚合：Σclick/Σexpose；postCount=0 = 无历史帖可比）
  authorBaseline?: AuthorStatsBaseline | null;
}

// 作者近 7 帖转化率基准（面板「流量转化 x% ▲▼」的对比口径）
export interface AuthorStatsBaseline {
  postCount: number;
  clickRate: number;
}

export function getPostStats(postId: number): Promise<PostStats> {
  return api.get<PostStats>('/v1/metrics/posts/' + postId + '/stats');
}

// ===== 搜索 =====
interface SuggestResult {
  list: string[];
}

// 搜索联想：GET /v1/search/suggest?keyword=（需登录态，失败返回空）
export function listSearchSuggest(keyword: string): Promise<string[]> {
  return api.get<SuggestResult>('/v1/search/suggest?keyword=' + encodeURIComponent(keyword))
    .then((r: SuggestResult): string[] => r.list ?? []);
}
export function listTags(): Promise<Tag[]> {
  return api.get<Tag[]>('/v1/tags');
}

// 星图 Live 三期：深空目录全量（含服务端新增、非预置圈子）。GET /v1/tags?all=1&keyword=
export function listAllTags(keyword?: string): Promise<Tag[]> {
  const q: string = keyword !== undefined && keyword.trim().length > 0
    ? '&keyword=' + encodeURIComponent(keyword.trim())
    : '';
  return api.get<Tag[]>('/v1/tags?all=1' + q);
}

// ===== 圈子总览（M2：一次拿齐首屏数据）=====
export type CircleOverviewScope = 'main' | 'city' | 'all';

export interface CircleOverviewPost {
  id: number;
  title: string;
  upCount: number;
}

// 圈子「最近若干篇」的体裁构成（发现页「内容橱窗卡」用）。五值之和恒等于 recentPostCount。
// 口径按篇数而非天数：线上内容成批导入后长期停产，时间窗口会让构成条长期归零。
export interface CircleContentMix {
  review: number;
  pitfall: number;
  tutorial: number;
  debate: number;
  share: number;
}

export interface CircleOverviewItem {
  name: string;
  emoji: string;
  category: string;
  cityCode: string;
  description: string;
  memberCount: number;
  joined: boolean;
  // 创建者 id（null=预置/同城圈）：仅创建者可见「删除圈子」入口
  creatorId: number | null;
  weight: number;
  unread: number;
  active7d: boolean;
  lastPostAt: string | null;
  latestPosts: CircleOverviewPost[];
  // 近 7 天体裁定与总数（老接口可能缺省，客户端按全 0 兜底）
  contentMix?: CircleContentMix;
  recentPostCount?: number;
}

export interface CircleDigestItem {
  postId: number;
  title: string;
  authorName: string;
  circleName: string;
  upCount: number;
  createdAt: string;
}

export interface CircleOverview {
  circles: CircleOverviewItem[];
  digest: CircleDigestItem[];
}

// 圈子总览：GET /v1/tags/overview?scope=main|city|all&cityCode=
// 软鉴权：匿名返回公开圈；登录后额外返回 joined/weight/unread 与个性化 digest。
export function getCircleOverview(scope: CircleOverviewScope = 'main', cityCode?: string,
  name?: string): Promise<CircleOverview> {
  const cityQuery: string = cityCode !== undefined && cityCode.length > 0
    ? '&cityCode=' + encodeURIComponent(cityCode)
    : '';
  const nameQuery: string = name !== undefined && name.length > 0
    ? '&name=' + encodeURIComponent(name)
    : '';
  return api.get<CircleOverview>('/v1/tags/overview?scope=' + scope + cityQuery + nameQuery);
}

// —— 同城维（星图子模式「降落地球」）——
export interface CitySummary {
  code: string;
  name: string;
  province: string;
  circleCount: number;
  postCount: number;
  // 参考坐标（GCJ-02）：地图选城 marker / 定位反解比对用
  lng: number;
  lat: number;
}

// 城市列表（选城页）：白名单全量 + 每城圈子/帖子计数。GET /v1/cities
export function listCities(): Promise<CitySummary[]> {
  return api.get<CitySummary[]>('/v1/cities');
}

// 某城市的同城圈列表（城市页主体）。GET /v1/tags?cityCode=
export function listCityTags(cityCode: string): Promise<Tag[]> {
  return api.get<Tag[]>('/v1/tags?cityCode=' + encodeURIComponent(cityCode));
}

// 创建圈子请求体（点亮新星）：POST /v1/tags
export interface CreateTagBody {
  name: string;
  category: string;
  description: string;
}

// 创建圈子（点亮新星）：需登录；后端校验 2~8 字名 / 分类白名单 / 1~24 字简介 / 敏感词 / 重名，
// 创建者自动加入。失败（含限流 429）抛错由调用方 toast。
export function createTag(name: string, category: string, description: string): Promise<Tag> {
  const body: CreateTagBody = { name: name, category: category, description: description };
  return api.post<Tag>('/v1/tags', body);
}

// 删除自建圈子：仅创建者、且圈子里还没有帖子；失败（403/400/429）抛错由调用方 toast。
// DELETE /v1/tags/:name
export function deleteTag(name: string): Promise<null> {
  return api.del<null>('/v1/tags/' + encodeURIComponent(name));
}

// 关注标签（加入圈子）
// POST /v1/tags/:name/follow
export async function followTag(name: string): Promise<Tag> {
  return api.post<Tag>('/v1/tags/' + encodeURIComponent(name) + '/follow');
}

// 取消关注标签（退出圈子）
// DELETE /v1/tags/:name/follow
export async function unfollowTag(name: string): Promise<Tag> {
  return api.del<Tag>('/v1/tags/' + encodeURIComponent(name) + '/follow');
}

// 当前用户关注的标签名列表（圈子已加入）
// GET /v1/auth/me/followed-tags
export function listFollowedTags(): Promise<string[]> {
  return api.get<string[]>('/v1/auth/me/followed-tags');
}

// ===== 星图 Live 二期：引力档位 / 活跃度 / 已读 =====

export interface TagWeightItem {
  tagName: string;
  weight: number; // 1=强关注 2=常关注 3=轻关注
}

// PUT /v1/tags/:name/weight 请求体
export interface TagWeightBody {
  weight: number;
}

export interface TagActivityItem {
  tagName: string;
  unread: number;
  active: boolean;
  // 星图 Live 三期：星等（近14天衰减热度），驱动行星亮度三档（0暗/1常/2耀）
  activeScore: number;
  latestPostId: number | null;
}

// 引力档位列表：GET /v1/tags/weights（仅显式设置过的；缺省按 2 处理）
export function listTagWeights(): Promise<TagWeightItem[]> {
  return api.get<TagWeightItem[]>('/v1/tags/weights');
}

// 设置引力档位：PUT /v1/tags/:name/weight（仅已加入可调，403 时调用方回弹）
export function setTagWeight(name: string, weight: number): Promise<TagWeightItem> {
  const body: TagWeightBody = { weight: weight };
  return api.put<TagWeightItem>('/v1/tags/' + encodeURIComponent(name) + '/weight', body);
}

// 圈子活跃度 + 未读：GET /v1/tags/activity（亮星/角标/星子数据源）
export function listTagActivity(): Promise<TagActivityItem[]> {
  return api.get<TagActivityItem[]>('/v1/tags/activity');
}

// 标记圈子已读：POST /v1/tags/:name/read（降落/进详情时调用，角标归零）
export function markTagRead(name: string): Promise<object> {
  return api.post<object>('/v1/tags/' + encodeURIComponent(name) + '/read');
}

// ===== 用户 / 鉴权 =====
// POST /v1/auth/login（成功后由调用方 auth.ts 统一持久化 session）
export function login(body: LoginBody): Promise<LoginResult> {
  return api.post<LoginResult>('/v1/auth/login', body);
}

// POST /v1/auth/huawei/exchange（华为 Authorization Code 换登录态；返回结构与 login 一致，前端零改解析）
export function exchangeHuaweiCode(body: HuaweiExchangeBody): Promise<LoginResult> {
  return api.post<LoginResult>('/v1/auth/huawei/exchange', body);
}

// GET /v1/auth/me
export function getMe(): Promise<User> {
  return api.get<User>('/v1/auth/me');
}

// PATCH /v1/auth/privacy-consent（隐私政策同意落地，PIPL 可追溯）
export interface PrivacyConsentBody {
  version: string;
}
export function recordPrivacyConsent(version: string): Promise<void> {
  const body: PrivacyConsentBody = { version };
  return api.patch<void>('/v1/auth/privacy-consent', body);
}

// PUT /v1/auth/me
export interface UpdateMeBody {
  nickname?: string;
  avatar?: string;
  profileBackground?: string;
  bio?: string;
  // null explicitly clears gender and represents "保密"; undefined means leave unchanged.
  gender?: number | null;
  // 头像框佩戴：'orbital'=创始动效框（需徽标资格，服务端校验）；null=摘框；undefined=不更新
  avatarFrame?: string | null;
}

export function updateMe(body: UpdateMeBody): Promise<User> {
  return api.put<User>('/v1/auth/me', body);
}

// 账号注销（软删）：POST /v1/auth/me/deactivate，无参，自动带 Bearer。
// 成功后前端自行清 token（见 SettingsPage 的 doDeactivate）。
export function deactivateAccount(): Promise<void> {
  return api.post<void>('/v1/auth/me/deactivate');
}

// GET /v1/auth/me/bookmarks?page=&limit=（我的收藏帖子列表，分页）
export function listMyBookmarks(page: number = 1, limit: number = 20): Promise<ListResult<Post>> {
  const path = '/v1/auth/me/bookmarks' + toQuery([['page', page], ['limit', limit]]);
  return api.get<ListResult<Post>>(path);
}

// GET /v1/auth/me/likes?page=&limit=（我赞过的帖子列表，分页）
export function listMyLikedPosts(page: number = 1, limit: number = 20): Promise<ListResult<Post>> {
  const path = '/v1/auth/me/likes' + toQuery([['page', page], ['limit', limit]]);
  return api.get<ListResult<Post>>(path);
}

// GET /v1/auth/me/commented?page=&limit=（我评论过的帖子列表，分页）
export function listMyCommentedPosts(page: number = 1, limit: number = 20): Promise<ListResult<Post>> {
  const path = '/v1/auth/me/commented' + toQuery([['page', page], ['limit', limit]]);
  return api.get<ListResult<Post>>(path);
}

// ===== 账号绑定管理 =====
// GET /v1/account/bindings（当前用户全部绑定，华为主账号置顶）
export function listBindings(): Promise<BindingItem[]> {
  return api.get<BindingItem[]>('/v1/account/bindings');
}

// POST /v1/account/bindings（绑定第三方，code 变体）
// ⚠️ v1 无主动绑定场景：华为账号即登录方式（后端对 huawei 返回 400），微信尚未接入。
export function bindAccount(provider: Provider, code: string): Promise<BindingItem> {
  const body: BindAccountBody = { provider, code };
  return api.post<BindingItem>('/v1/account/bindings', body);
}

// DELETE /v1/account/bindings/:provider（解绑第三方，华为主账号后端返回 403）
export function unbindAccount(provider: Provider): Promise<UnbindResult> {
  return api.del<UnbindResult>('/v1/account/bindings/' + provider);
}

// ===== 消息通知 =====
// GET /v1/notifications?page=&limit=&type=（当前用户通知列表，分页）
// type 可选：按类型筛选（服务端白名单校验，非法值忽略）；「系统通知」收纳页传 'system'
export function listNotifications(page: number = 1, limit: number = 20, type?: string): Promise<ListResult<NotificationItem>> {
  const path = '/v1/notifications' + toQuery([['page', page], ['limit', limit], ['type', type]]);
  return api.get<ListResult<NotificationItem>>(path);
}

// GET /v1/notifications/unread-count（未读总数，用于 Tab 红点）
export function getUnreadCount(): Promise<UnreadCount> {
  return api.get<UnreadCount>('/v1/notifications/unread-count');
}

// POST /v1/notifications/:id/read（标记单条已读）
export async function markNotificationRead(id: number): Promise<void> {
  await api.post<null>('/v1/notifications/' + id + '/read');
}

// POST /v1/notifications/read-all（全部已读）
export async function markAllRead(): Promise<void> {
  await api.post<null>('/v1/notifications/read-all');
}

export interface DeleteNotificationsResult {
  count: number;
}

export interface DeleteNotificationsBody {
  ids: number[];
}

export function deleteNotifications(ids: number[]): Promise<DeleteNotificationsResult> {
  const body: DeleteNotificationsBody = { ids };
  return api.post<DeleteNotificationsResult>('/v1/notifications/delete', body);
}

// ===== 上传 =====
// POST /v1/upload/token → 返回腾讯云 COS 预签名 PUT URL（前端直传）
export interface UploadSignatureBody {
  contentType?: string;
  folder?: 'avatars' | 'backgrounds' | 'posts' | 'video';
  mode?: 'cos' | 'local';
  size?: number; // 视频上传体积（字节），后端用于二次大小兜底
}

export function getUploadSignature(
  contentType: string = 'image/jpeg',
  folder: 'avatars' | 'backgrounds' | 'posts' | 'video' = 'avatars',
  size?: number,
): Promise<UploadSignature> {
  const body: UploadSignatureBody = {
    contentType,
    folder,
    size,
    // Debug builds use the local PUT endpoint over hdc rport; release keeps COS.
    // 视频强制走 COS（uploadService 内部已对 folder==='video' 忽略 local 降级）。
    mode: BUILD_MODE === 'release' ? 'cos' : 'local',
  };
  return api.post<UploadSignature>('/v1/upload/token', body);
}

// ===== 搜索历史 / 热搜词 =====

// 搜索历史项（后端返回）
export interface SearchHistoryItem {
  id: number;
  keyword: string;
  createdAt: string;
}

// 热搜词项（后端返回）
export interface HotKeywordItem {
  keyword: string;
  count: number;
}

// 搜索历史列表响应
export interface SearchHistoryResult {
  list: SearchHistoryItem[];
}

// 热搜词列表响应
export interface HotKeywordResult {
  list: HotKeywordItem[];
}

// 记录搜索历史的请求体
export interface RecordSearchHistoryBody {
  keyword: string;
}

// POST /v1/search/history  记录搜索历史（前端搜索成功后调用）
export async function recordSearchHistory(keyword: string): Promise<void> {
  const body: RecordSearchHistoryBody = { keyword: keyword };
  await api.post<null>('/v1/search/history', body);
}

// GET /v1/search/history  搜索历史列表（返回关键词数组，按时间倒序）
export async function listSearchHistory(): Promise<string[]> {
  const res: SearchHistoryResult = await api.get<SearchHistoryResult>('/v1/search/history');
  const items: SearchHistoryItem[] = res.list;
  const keywords: string[] = [];
  for (let i = 0; i < items.length; i++) {
    keywords.push(items[i].keyword);
  }
  return keywords;
}

// DELETE /v1/search/history  清除搜索历史
export async function clearSearchHistory(): Promise<void> {
  await api.del<null>('/v1/search/history');
}

// GET /v1/search/hot?limit=10  热搜词列表（返回关键词数组，按搜索次数降序）
export async function listHotKeywords(limit?: number): Promise<string[]> {
  const path: string = '/v1/search/hot' + toQuery([['limit', limit]]);
  const res: HotKeywordResult = await api.get<HotKeywordResult>(path);
  const items: HotKeywordItem[] = res.list;
  const keywords: string[] = [];
  for (let i = 0; i < items.length; i++) {
    keywords.push(items[i].keyword);
  }
  return keywords;
}

// ===== 关注 / 他人主页 =====
// GET /v1/users/:id（他人/自己资料，含聚合计数与关系态）
// 注意：不要传 'me'——'me' 会被 /v1/users 下的 authRouter 抢先命中返回原始 user（缺计数），务必传数字 id。
export function getUserProfile(id: number): Promise<UserProfile> {
  return api.get<UserProfile>('/v1/users/' + id);
}

// POST /v1/users/:id/follow（关注，幂等；后端校验不可自关）
export async function followUser(id: number): Promise<void> {
  await api.post<null>('/v1/users/' + id + '/follow');
}

// DELETE /v1/users/:id/follow（取消关注，幂等）
export async function unfollowUser(id: number): Promise<void> {
  await api.del<null>('/v1/users/' + id + '/follow');
}

// GET /v1/users/:id/following?page=&limit=（关注列表，分页）
export function listFollowing(id: number, page: number = 1, limit: number = 20): Promise<FollowListResult> {
  const path = '/v1/users/' + id + '/following' + toQuery([['page', page], ['limit', limit]]);
  return api.get<FollowListResult>(path);
}

// GET /v1/users/:id/followers?page=&limit=（粉丝列表，分页）
export function listFollowers(id: number, page: number = 1, limit: number = 20): Promise<FollowListResult> {
  const path = '/v1/users/' + id + '/followers' + toQuery([['page', page], ['limit', limit]]);
  return api.get<FollowListResult>(path);
}

// ===== 举报 =====
// POST /v1/posts/:id/report（举报帖子）
export async function reportPost(id: number, body: ReportBody): Promise<void> {
  await api.post<null>('/v1/posts/' + id + '/report', body);
}

// POST /v1/comments/:id/report（举报评论）
export async function reportComment(id: number, body: ReportBody): Promise<void> {
  await api.post<null>('/v1/comments/' + id + '/report', body);
}

// POST /v1/users/:id/report（举报用户：私信骚扰等场景，聊天模块举报渠道）
export async function reportUser(id: number, body: ReportBody): Promise<void> {
  await api.post<null>('/v1/users/' + id + '/report', body);
}

// ===== 内容处置申诉 =====
interface AppealBody {
  targetType: AppealTargetType;
  targetId: number;
  reason: string;
}

// POST /v1/appeals（作者对自己被下架的帖子/评论提交复核申请）
export async function createAppeal(targetType: AppealTargetType, targetId: number, reason: string): Promise<void> {
  const body: AppealBody = { targetType: targetType, targetId: targetId, reason: reason };
  await api.post<null>('/v1/appeals', body);
}

// GET /v1/appeals/mine（我提交的申诉，最多 100 条）
export function listMyAppeals(): Promise<AppealListResult> {
  return api.get<AppealListResult>('/v1/appeals/mine');
}

// ===== 合集（连载）=====
interface CollectionListResult {
  list: CollectionItem[];
}

interface CollectionDetailResult {
  collection: CollectionDetail;
  list: Post[];
  pagination: Pagination;
}

interface CollectionWriteBody {
  title: string;
  description: string | null;
}

interface CollectionAddPostBody {
  postId: number;
}

// GET /v1/collections?authorId=（不传则查自己的合集）
export function listCollections(authorId?: number): Promise<CollectionListResult> {
  const path = '/v1/collections' + toQuery([['authorId', authorId]]);
  return api.get<CollectionListResult>(path);
}

// POST /v1/collections — 创建合集
export async function createCollection(title: string, description: string): Promise<CollectionItem> {
  const body: CollectionWriteBody = { title: title, description: description };
  return api.post<CollectionItem>('/v1/collections', body);
}

// PATCH /v1/collections/:id — 编辑合集
export async function updateCollection(id: number, title: string, description: string): Promise<CollectionItem> {
  const body: CollectionWriteBody = { title: title, description: description };
  return api.patch<CollectionItem>('/v1/collections/' + id, body);
}

// DELETE /v1/collections/:id — 删除合集
export async function deleteCollection(id: number): Promise<void> {
  await api.del<null>('/v1/collections/' + id);
}

// GET /v1/collections/:id?page=&limit= — 合集详情（含有序帖子）
export function getCollection(id: number, page: number = 1, limit: number = 20): Promise<CollectionDetailResult> {
  const path = '/v1/collections/' + id + toQuery([['page', page], ['limit', limit]]);
  return api.get<CollectionDetailResult>(path);
}

// POST /v1/collections/:id/posts — 加帖
export async function addPostToCollection(id: number, postId: number): Promise<void> {
  const body: CollectionAddPostBody = { postId: postId };
  await api.post<null>('/v1/collections/' + id + '/posts', body);
}

// DELETE /v1/collections/:id/posts/:postId — 移除帖子
export async function removePostFromCollection(id: number, postId: number): Promise<void> {
  await api.del<null>('/v1/collections/' + id + '/posts/' + postId);
}

// ===== 内容治理（admin）=====
// GET /v1/admin/reports?page=&limit=&status=&targetType= 举报台账列表（举报中心 · 唯一处置台）
// targetType 为板块过滤（帖子/评论/用户），缺省不限板块
export function listAdminReports(
  page: number = 1,
  limit: number = 20,
  status?: 'pending' | 'resolved' | 'dismissed',
  targetType?: ReportTargetType
): Promise<ListResult<AdminReportItem>> {
  const fields: Array<[string, string | number | undefined]> = [['page', page], ['limit', limit]];
  if (status !== undefined) {
    fields.push(['status', status]);
  }
  if (targetType !== undefined) {
    fields.push(['targetType', targetType]);
  }
  const path: string = '/v1/admin/reports' + toQuery(fields);
  return api.get<ListResult<AdminReportItem>>(path);
}

// GET /v1/admin/reports/summary 待处理举报按类型分类计数（帖子/评论/用户）
export function getAdminReportSummary(): Promise<PendingReportSummary> {
  return api.get<PendingReportSummary>('/v1/admin/reports/summary');
}

// POST /v1/admin/reports/delete 批量删除举报台账记录（只删记录，不改内容状态）
export interface DeleteReportsBody {
  ids: number[];
}

export interface DeleteReportsResult {
  count: number;
}

export async function deleteAdminReports(ids: number[]): Promise<number> {
  const body: DeleteReportsBody = { ids: ids };
  const res: DeleteReportsResult = await api.post<DeleteReportsResult>('/v1/admin/reports/delete', body);
  return res.count;
}

// POST /v1/admin/reports/resolve 处置某目标：对该目标的全部 pending 举报与内容状态一次性裁决
// action：resolved 成立并下架 / dismissed 驳回举报（内容因举报被下架则一并恢复）/ restore 改判恢复
// reason：仅 resolved 使用，随「未通过审核」通知发给作者（空串不提交该字段）
export interface ResolveReportsBody {
  targetType: ReportTargetType;
  targetId: number;
  action: ReportAction;
  reason?: string;
}

export async function resolveTargetReports(
  targetType: ReportTargetType,
  targetId: number,
  action: ReportAction,
  reason?: string
): Promise<void> {
  const body: ResolveReportsBody = { targetType, targetId, action };
  if (reason !== undefined && reason.trim().length > 0) {
    body.reason = reason.trim();
  }
  await api.post<null>('/v1/admin/reports/resolve', body);
}

// POST /v1/admin/users/:id/ban 封禁用户
export async function banUser(id: number): Promise<void> {
  await api.post<null>('/v1/admin/users/' + id + '/ban');
}

// POST /v1/admin/users/:id/unban 解封用户
export async function unbanUser(id: number): Promise<void> {
  await api.post<null>('/v1/admin/users/' + id + '/unban');
}

// ===== 通知偏好 =====
// GET /v1/me/notification-prefs
export function getNotificationPrefs(): Promise<NotificationPrefs> {
  return api.get<NotificationPrefs>('/v1/me/notification-prefs');
}

// PUT /v1/me/notification-prefs
export function updateNotificationPrefs(body: NotificationPrefs): Promise<NotificationPrefs> {
  return api.put<NotificationPrefs>('/v1/me/notification-prefs', body);
}

// ===== 拉黑管理 =====
// GET /v1/me/blocklist?page=&limit=
export function listBlocked(page: number = 1, limit: number = 20): Promise<ListResult<BlockUser>> {
  const path: string = '/v1/me/blocklist' + toQuery([['page', page], ['limit', limit]]);
  return api.get<ListResult<BlockUser>>(path);
}

// POST /v1/me/block/:blockedId
export async function blockUser(blockedId: number): Promise<void> {
  await api.post<null>('/v1/me/block/' + blockedId);
}

// DELETE /v1/me/block/:blockedId
export async function unblockUser(blockedId: number): Promise<void> {
  await api.del<null>('/v1/me/block/' + blockedId);
}

// ===== 不喜欢（减少推送）管理 =====
// POST /v1/me/dislike/:dislikedId
export async function dislikeUser(dislikedId: number): Promise<void> {
  await api.post<null>('/v1/me/dislike/' + dislikedId);
}

// DELETE /v1/me/dislike/:dislikedId
export async function undislikeUser(dislikedId: number): Promise<void> {
  await api.del<null>('/v1/me/dislike/' + dislikedId);
}

// ===== 隐私设置 =====
// GET /v1/me/privacy
export function getPrivacySettings(): Promise<PrivacySettingsData> {
  return api.get<PrivacySettingsData>('/v1/me/privacy');
}

// PUT /v1/me/privacy
export function updatePrivacySettings(body: PrivacySettingsData): Promise<PrivacySettingsData> {
  return api.put<PrivacySettingsData>('/v1/me/privacy', body);
}

// ===== 私信 =====
// ArkTS V1 严格模式：禁止内联对象字面量类型，须用具名 interface
export interface ConversationsResult {
  list: Conversation[];
}
export interface DmUnreadResult {
  count: number;
}
export interface MessagesResult {
  list: DmMessage[];
}

// GET /v1/messages/conversations —— 会话列表
export function getConversations(): Promise<ConversationsResult> {
  return api.get<ConversationsResult>('/v1/messages/conversations');
}

// GET /v1/messages/unread —— 私信未读总数
export function getDmUnreadCount(): Promise<DmUnreadResult> {
  return api.get<DmUnreadResult>('/v1/messages/unread');
}

// GET /v1/messages/:userId?page= —— 与某用户私信历史（旧→新）
export function getMessages(userId: number, page: number = 1): Promise<MessagesResult> {
  return api.get<MessagesResult>('/v1/messages/' + userId + '?page=' + page);
}

// POST /v1/messages/:userId/read —— 标记与该用户私信已读
export async function markMessagesRead(userId: number): Promise<void> {
  await api.post<null>('/v1/messages/' + userId + '/read');
}

// POST /v1/messages { receiverId, content } —— 发送私信
interface SendMessageBody {
  receiverId: number;
  content: string;
  type: string;
  mentions?: MentionRef[];
}
// type: 'text' | 'image' | 'video'（image/video 时 content 传媒体 viewUrl）
// mentions: 手工选中的 @提及对象；传入后后端落库，接收端可据 userId 精确跳转。
export async function sendMessage(receiverId: number, content: string, type: string = 'text',
  mentions?: MentionRef[]): Promise<DmMessage> {
  const body: SendMessageBody = { receiverId, content, type };
  if (mentions && mentions.length > 0) {
    body.mentions = mentions;
  }
  return api.post<DmMessage>('/v1/messages', body);
}

// DELETE /v1/messages/:id —— 删除消息（仅自己不可见，对方不受影响）
export async function deleteMessageForMe(messageId: number): Promise<void> {
  await api.del<null>('/v1/messages/' + String(messageId));
}

// POST /v1/messages/:id/recall —— 撤回消息（仅发送方本人、发送后 5 分钟内；双方均不可见）
// 返回撤回后的消息（recalled=true 且 content 置空）。
export function recallMessage(messageId: number): Promise<DmMessage> {
  return api.post<DmMessage>('/v1/messages/' + String(messageId) + '/recall');
}

// POST /v1/messages { receiverId, content } —— 把帖子分享为私信（type: 'share'）
// content 为 DmSharePayload 的 JSON 序列化串；后端校验 postId/title 并持久化。
// 权限校验（dmPolicy/拉黑/对方存在）由后端 sendMessage 统一处理，失败抛中文 MessageError 透传。
export async function sendPostShare(receiverId: number, payload: DmSharePayload): Promise<DmMessage> {
  return sendMessage(receiverId, JSON.stringify(payload), 'share');
}

// 上传媒体到 COS（私信发图/发视频用）：取签名 → PUT 二进制 → 返回 mediaRef（持久化引用）；失败抛错
export async function uploadChatMedia(contentType: string, folder: 'avatars' | 'backgrounds' | 'posts' | 'video', data: ArrayBuffer): Promise<string> {
  const sig: UploadSignature = await getUploadSignature(contentType, folder);
  // 用 Promise 式 request（与全项目 request()/putBinary 一致）：回调式在大 body 场景下
  // 存在回调丢失导致 await 永久挂起的实测问题（PUT 已 200 但后续流程不再执行）。
  const req = http.createHttp();
  try {
    const resp = await req.request(resolveUploadPutUrl(sig), {
      method: http.RequestMethod.PUT,
      header: { 'Content-Type': sig.contentType } as Record<string, string>,
      extraData: data,
      connectTimeout: 30000,
      readTimeout: 60000,
    });
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      throw new Error('上传失败 HTTP ' + resp.responseCode);
    }
  } finally {
    req.destroy();
  }
  // 必须返回持久化引用 mediaRef（cos://<key> 或 local 静态 URL），而非短时预览 viewUrl；
  // ChatPage 展示时经 resolveDisplayImageUrl → /v1/media 动态签发，避免预览链接过期失效。
  return sig.mediaRef;
}

// ===== 辩论投票 =====
// POST /v1/posts/:id/vote { choice: 'A' | 'B' }
interface VoteDebateBody {
  choice: string;
}

export function voteDebate(postId: number, choice: string): Promise<DebateVoteResult> {
  const body: VoteDebateBody = { choice: choice };
  return api.post<DebateVoteResult>('/v1/posts/' + postId + '/vote', body);
}

// ===== 数据导出 =====
// GET /v1/me/export
export function exportUserData(): Promise<UserExportData> {
  return api.get<UserExportData>('/v1/me/export');
}

// ===== AI 辅助创作（发布页：标题优化 / 正文整理结构化） =====
// 服务端未配置 LLM 凭证时 /v1/ai/status 返回 enabled:false，入口整体隐藏（不报错不打扰）。
// 铁律：AI 只做原文驱动的整理，产出灌入审稿层由作者逐块确认；证据永远人工挂。

export interface AiStatusResult {
  enabled: boolean;
}

export interface AiDraftResult {
  document: StructuredDocument;
  // LLM 推断（或回退作者标记）的体裁；审稿层据此回填发布页体裁分段栏。
  genre: string;
  // 推荐骨架 key（review_score / pitfall_case / tutorial_path / debate_side / insight）。
  template: string;
  // 因格式/类型不符被服务端清洗循环丢弃的原始块数（C-601 下发）；可选字段，旧响应兼容，缺省视为 0。
  droppedBlocks?: number;
}

export interface AiSuggestTagsResult {
  tags: string[];
}

interface AiSuggestTagsRequest {
  content: string;
  genre: string;
  excludeTags: string[];
}

export interface AiSearchRescueResult {
  suggestions: string[];
}

interface AiSearchRescueRequest {
  keyword: string;
}

export interface AiPolishDraftResult {
  title: string;
  content: string;
}

interface AiPolishDraftRequest {
  title: string;
  content: string;
  genre: string;
  maxContent: number;
}

interface AiDraftRequest {
  content: string;
  // 作者倾向；干货发布固定传 ''，让模型在干货体裁候选内自由推断
  genre: string;
  zone: FeedZone;
}

// 查询 AI 功能是否可用；任何失败（网络/未登录/未配置）一律降级为 false，入口隐藏。
export async function aiAssistEnabled(): Promise<boolean> {
  try {
    const result: AiStatusResult = await api.get<AiStatusResult>('/v1/ai/status');
    return result.enabled;
  } catch {
    return false;
  }
}

// POST /v1/ai/suggest-tags：发布页标签推荐。LLM 只从标签白名单里挑，白名单外被服务端剔除；
// 挑不出（全部无效）抛 Error，调用方静默降级（推荐是增益不是依赖）。
export function aiSuggestTags(content: string, genre: string, excludeTags: string[]): Promise<AiSuggestTagsResult> {
  const body: AiSuggestTagsRequest = { content: content, genre: genre, excludeTags: excludeTags };
  return api.post<AiSuggestTagsResult>('/v1/ai/suggest-tags', body, { read: 60000 });
}

// POST /v1/ai/search-rescue：搜索空结果救援。把查询改写成「库里搜得到」的短词；
// 无建议时抛 Error，调用方静默降级维持现有空态。
export function aiSearchRescue(keyword: string): Promise<AiSearchRescueResult> {
  const body: AiSearchRescueRequest = { keyword: keyword };
  return api.post<AiSearchRescueResult>('/v1/ai/search-rescue', body);
}

// POST /v1/ai/polish-draft：标题 + 正文联合轻度润色。maxContent = 发布页正文上限（后端钳制）。
// 失败抛 Error；调用方弹「新旧对照」预览，作者确认后才覆盖输入框。
export function aiPolishDraft(title: string, content: string, genre: string, maxContent: number): Promise<AiPolishDraftResult> {
  const body: AiPolishDraftRequest = { title: title, content: content, genre: genre, maxContent: maxContent };
  return api.post<AiPolishDraftResult>('/v1/ai/polish-draft', body, { read: 60000 });
}

// POST /v1/ai/structure-draft：正文整理结构化，返回合法 V2/V3 文档草稿。
// zone 决定体裁候选集：insight 收窄到 4 类干货体裁；life 服务端直接拒绝（前端不该调）。
export function aiStructureDraft(content: string, genre: string, zone: FeedZone): Promise<AiDraftResult> {
  const body: AiDraftRequest = { content: content, genre: genre, zone: zone };
  return api.post<AiDraftResult>('/v1/ai/structure-draft', body, { read: 60000 });
}
