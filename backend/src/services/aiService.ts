import { env } from '../config/env';
import { AiUnavailableError, SensitiveWordError, ValidationError } from '../utils/errors';
import { sensitiveWordService } from './sensitiveWordService';
import { validateStructuredDocument } from '../utils/structuredDocument';
import { prisma } from '../prisma';
import * as tagService from './tagService';

// ============================================================================
// AI 辅助创作服务（发布页：标题优化 / 正文整理结构化）。
//
// 定位铁律（2026-11-05 产品决策）：AI 只做「原文驱动的整理」，不做内容生成。
//   - structure-draft 只允许把正文已有的事实搬进信息块，禁止新增/推测/夸大；
//   - 禁止生成任何出处或证据——证据只能由作者本人挂（幻觉出处 = 砸「可核验」招牌）；
//   - 输出必须通过 validateStructuredDocument 硬校验（字段白名单/长度上限全继承），
//     并与用户内容同过敏感词闸（UGC 三道防线不因 AI 豁免）。
//
// Provider 抽象：OpenAI 兼容 chat completions（DeepSeek / 火山方舟 / 通义均兼容），
// 换服务商只改 .env 的 AI_API_BASE / AI_API_KEY / AI_MODEL，不动代码。
// ============================================================================

// [已废弃 2026-11-25 C-601] 体裁专属块类型过滤退役：白名单改为四类并集 ALLOWED_BLOCK_TYPES，
// 体裁只用于推断 genre（模板/展示名），不再约束块类型——消除「体裁错判 → 类型被静默丢弃」链。
// 常量保留仅供回溯，不再参与任何过滤。
const GENRE_BLOCK_TYPES: Record<string, string[]> = {
  review: ['insight', 'compare', 'list'],
  pitfall: ['insight', 'steps', 'list'],
  tutorial: ['steps', 'list', 'insight'],
  debate: ['compare', 'insight'],
};

// 块类型白名单：四类并集（C-601/R2）。体裁错判不再导致合法类型被静默丢弃；
// 白名单外（含已退役的 metric）仍被丢弃并计入 droppedBlocks 反馈给作者（R5）。
const ALLOWED_BLOCK_TYPES: string[] = ['insight', 'compare', 'steps', 'list'];

// AI 推断体裁的白名单与推荐骨架：响应带 { document, genre, template }，
// 前端审稿层据此回填体裁分段栏、展示「参考了哪副骨架」。share 是轻量体裁，骨架用通用「一句结论」。
const GENRE_WHITELIST: string[] = ['review', 'pitfall', 'tutorial', 'debate', 'share'];
// 干货（insight）内容区只接受这 4 个体裁：share 属随记区，
// 模型给出 share 或未知体裁时一律回退 review，绝不把 share 落进干货区。
const INSIGHT_GENRES: string[] = ['review', 'pitfall', 'tutorial', 'debate'];
const GENRE_TEMPLATE: Record<string, string> = {
  review: 'review_score',
  pitfall: 'pitfall_case',
  tutorial: 'tutorial_path',
  debate: 'debate_side',
  share: 'insight',
};

// 长度上限与后端 validateStructuredDocument 的校验口径对齐；AI 输出先截断再校验，
// 避免「模型话多」直接变成用户可见的 400。
const LIMIT_VALUE = 300;
const LIMIT_ITEM = 120;
const LIMIT_SIDE_LABEL = 12;
const LIMIT_SIDE_VALUE = 180;
const LIMIT_TITLE = 30;
const MAX_BLOCKS = 4;
const DRAFT_MIN_CONTENT = 20;

export function aiEnabled(): boolean {
  return env.ai.apiBase.length > 0 && env.ai.apiKey.length > 0 && env.ai.model.length > 0;
}

// —— 每用户每日配额（内存计数）：进程重启清零。定位是防刷兜底，不是计费口径。 ——
// 两套额度分账独立计数：发布整理（publish）与辅助创作（assist）互不挤占。
type AiQuotaScope = 'assist' | 'publish';

const usage: Record<AiQuotaScope, Map<number, { day: string; count: number }>> = {
  assist: new Map<number, { day: string; count: number }>(),
  publish: new Map<number, { day: string; count: number }>(),
};

function quotaLimitOf(scope: AiQuotaScope): number {
  return scope === 'publish' ? env.ai.publishDailyLimit : env.ai.dailyLimit;
}

function consumeQuota(userId: number, scope: AiQuotaScope): void {
  // ADMIN_USER_IDS 内的账号豁免日配额：管理员测试/运营操作不受日上限限制
  // （2026-11-07：真机联调连点发布撞 429；普通用户防刷不变）。突刺限流豁免在 rateLimit.aiLimiter。
  if (env.adminUserIds.includes(userId)) {
    return;
  }
  const limit: number = quotaLimitOf(scope);
  const bucket: Map<number, { day: string; count: number }> = usage[scope];
  const day: string = new Date().toISOString().slice(0, 10);
  const hit = bucket.get(userId);
  const count: number = hit && hit.day === day ? hit.count : 0;
  if (count >= limit) {
    throw new ValidationError(scope === 'publish'
      ? '今天的 AI 发布整理次数已用完（' + limit + ' 次），可点「按原文发布」'
      : '今天的 AI 次数已用完（' + limit + ' 次），明天再来');
  }
  bucket.set(userId, { day: day, count: count + 1 });
}

// —— AI 调用统计（2026-11-07）：每成功一次 LLM 调用落一行，采用率按 endpoint×day 聚合 ——
// 定位是「先证明 AI 功能有效」的度量地基：只记成功=只记真实拿到的价值（配额拒绝/上游失败不计）。
// 落库失败静默吞掉——统计永不影响主流程，量级小（20 次/日/人上限），偶发丢失可接受。
// day 与配额 usage Map 同口径（UTC）。管理员调用也落库，查询侧 /v1/admin/ai-stats 按需排除。
export function recordAiCall(endpoint: string, userId: number): void {
  try {
    const day: string = new Date().toISOString().slice(0, 10);
    prisma.aiCallStat.create({ data: { endpoint: endpoint, day: day, userId: userId } }).catch((): void => {
      // 异步失败同样静默：统计不参与任何业务判断
    });
  } catch {
    // 同步异常（客户端异常等）也不影响主流程
  }
}

function stripFence(text: string): string {
  let t: string = text.trim();
  if (t.startsWith('```')) {
    t = t.replace(/^```[a-zA-Z]*\n?/, '').replace(/```\s*$/, '');
  }
  return t.trim();
}

// 取第一个 { 到最后一个 } 的片段：容忍模型在 JSON 前后带少量杂讯。
function extractJson(text: string): Record<string, unknown> {
  const start: number = text.indexOf('{');
  const end: number = text.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw new AiUnavailableError();
  }
  try {
    return JSON.parse(text.slice(start, end + 1)) as Record<string, unknown>;
  } catch {
    throw new AiUnavailableError();
  }
}

interface AiChatMessage {
  role: string;
  content: string;
}

// —— 上游失败留痕（2026-11-29）——
// 业务侧把所有上游异常都归一化成同一句「AI 服务暂时不可用」，这对用户是对的，对运维是灾难：
// 402（余额耗尽）藏了两天没人发现，因为容器日志里一行痕迹都没有。
// 这里只记状态码 + 上游返回片段（截 200 字），不记 prompt、不记 key。
async function logUpstreamFailure(reason: string, resp?: Response): Promise<void> {
  let detail: string = '';
  if (resp !== undefined) {
    try {
      detail = (await resp.text()).slice(0, 200);
    } catch {
      detail = '';
    }
  }
  console.error('[ai] 上游调用失败：' + reason + (detail.length > 0 ? ' | ' + detail : ''));
}

async function chatJson(system: string, user: string, maxTokens: number = 800, temperature: number = 0.3): Promise<string> {
  if (!aiEnabled()) {
    throw new AiUnavailableError();
  }
  const messages: AiChatMessage[] = [
    { role: 'system', content: system },
    { role: 'user', content: user },
  ];
  const controller = new AbortController();
  const timer: ReturnType<typeof setTimeout> = setTimeout((): void => controller.abort(), env.ai.timeoutMs);
  try {
    const resp: Response = await fetch(env.ai.apiBase.replace(/\/+$/, '') + '/chat/completions', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + env.ai.apiKey },
      body: JSON.stringify({ model: env.ai.model, messages: messages, temperature: temperature, max_tokens: maxTokens }),
      signal: controller.signal,
    });
    if (!resp.ok) {
      // 402 欠费 / 401 key 失效 / 429 限流 → 统一 503 给用户，但状态码必须落日志
      await logUpstreamFailure('HTTP ' + String(resp.status), resp);
      throw new AiUnavailableError();
    }
    const data = (await resp.json()) as { choices?: Array<{ message?: { content?: string } }> };
    const content: string = data.choices?.[0]?.message?.content ?? '';
    if (content.length === 0) {
      throw new AiUnavailableError();
    }
    return stripFence(content);
  } catch (e) {
    if (e instanceof AiUnavailableError) {
      throw e;
    }
    // 超时 / 网络 / JSON 解析失败同样留痕：AbortError 要能看出是哪个超时阈值触发的
    const name: string = e instanceof Error ? e.name : 'unknown';
    const detail: string = e instanceof Error ? e.message : String(e);
    await logUpstreamFailure(name === 'AbortError'
      ? '超时（' + String(env.ai.timeoutMs) + 'ms 无响应）'
      : name + ': ' + detail.slice(0, 120));
    // 统一降级为「AI 暂不可用」，不向外泄露上游细节
    throw new AiUnavailableError();
  } finally {
    clearTimeout(timer);
  }
}

function asText(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

function clampText(value: unknown, max: number): string {
  const s: string = asText(value);
  return s.length > max ? s.slice(0, max) : s;
}

// —— P0：正文整理结构化。产出合法 V2/V3 文档草稿，前端灌入审稿层由作者逐块确认。
// 本接口只服务「干货」发布区的审稿层：zone='life'（随记）不走 AI，直接抛 ValidationError。
// genre 允许为空：空则由 LLM 从正文自行推断体裁（隐式发布流不再强迫作者先懂「体裁」）；
// 非空且属于干货 4 类时作为作者倾向传入，模型优先尊重、明显不符才推翻。
// 响应 { document, genre, template, droppedBlocks }，genre 恒为干货体裁；droppedBlocks 是
// 清洗循环里因格式/类型不符被丢弃的原始块数（R5 丢弃可见化，前端 ready 态 >0 时提示补块）。
export async function structureDraft(
  userId: number,
  content: string,
  genre: string,
  zone: 'insight' | 'life'
): Promise<{ document: Record<string, unknown>; genre: string; template: string; droppedBlocks: number }> {
  if (zone === 'life') {
    throw new ValidationError('随记内容不需要 AI 整理');
  }
  consumeQuota(userId, 'publish');
  const body: string = content.trim();
  if (body.length < DRAFT_MIN_CONTENT) {
    throw new ValidationError('正文太短（至少 ' + DRAFT_MIN_CONTENT + ' 字），AI 整理不出有价值的结构');
  }
  const userGenre: string = INSIGHT_GENRES.indexOf(genre) >= 0 ? genre : '';
  const genreLine: string = userGenre.length > 0
    ? '作者在发布页标记的体裁是「' + userGenre + '」，优先尊重；只有正文明显不符时才推翻。'
    : '作者未标记体裁，请从正文内容判断。';
  const system: string = [
    '你是社区「有据」的结构化编辑助手。任务：先判断正文的体裁，再把正文整理成结构化信息块草稿。',
    '体裁候选：review（测评/实测对比）、pitfall（踩坑与正确做法）、tutorial（教程/步骤拆解）、debate（正反观点对照）。',
    genreLine,
    '铁律：',
    '1. 只允许使用正文里已有的事实与表述，禁止新增、推测、夸大任何内容；',
    '2. 禁止生成任何出处、来源、证据——证据只能由作者本人提供；',
    '3. 语言风格与正文保持一致，不写套话；',
    '4. 块数量 2-' + MAX_BLOCKS + ' 个，宁缺毋滥；每条 item 不超过 40 字。',
    '5. 禁止混块：一个块只承载正文中一个独立信息点，不得把多个主题塞进同一块。',
    '块类型判定标准（按内容特征选型，内容与类型必须对得上）：',
    '- insight（结论）：从整段正文提炼出的一句核心判断/结论。正例：「续航超出官方标称，是最大惊喜」。反例：把多个要点罗列进一句——那该拆成 list/steps。',
    '- list（适合什么样的人）：人群/条件/适用对象清单，每条 item 描述「适合谁」。正例：「预算 3000 以内的人」「经常出差的人」。反例：优缺点罗列（该用 compare）、操作步骤（该用 steps）。',
    '- steps（清单）：把过程拆成有先后顺序的可执行路径，items 按执行顺序排列。正例：「备份数据」「下载固件」「刷入系统」。反例：没有先后关系的并列要点（该用 list）。',
    '- compare（对比）：正文中确实存在两方对照时才用，leftLabel/leftValue 与 rightLabel/rightValue 均有值。正例：优点对缺点、A 方案对 B 方案。反例：只有单方评价（该用 insight/list）。',
    '示例形态：{"type":"insight","value":"一句话结论"}；{"type":"compare","leftLabel":"优点","leftValue":"...","rightLabel":"缺点","rightValue":"..."}；{"type":"steps","items":["步骤一","步骤二"]}；{"type":"list","items":["适合谁一","适合谁二"]}。',
    '输出：仅一个 JSON 对象 {"genre":"体裁","blocks":[...]}，不要输出任何解释或 markdown 代码块。',
  ].join('\n');
  // C-601/R4：输入用全文不再截断 3000——长文后半段丢失会把对应块整块挤掉。
  const user: string = '体裁倾向：' + (userGenre.length > 0 ? userGenre : '未指定') + '\n正文：' + body;
  // C-601/R3/R6：2400 token 容纳 4 块满额中文 + JSON 骨架（1200 会把第 4 块硬截成半句）；
  // temperature 0.2 降低改写幅度，让内容与类型对得上。仅本接口显式传参，chatJson 默认值不动。
  const raw: Record<string, unknown> = extractJson(await chatJson(system, user, 2400, 0.2));
  // 推断体裁必须落在干货 4 类内：模型给出 share（随记）或未知体裁时回退作者标记，再回退 review。
  const inferred: string = asText(raw.genre);
  const finalGenre: string = INSIGHT_GENRES.indexOf(inferred) >= 0 ? inferred
    : (userGenre.length > 0 ? userGenre : 'review');
  const allowed: string[] = ALLOWED_BLOCK_TYPES;
  const rawBlocks: unknown[] = Array.isArray(raw.blocks) ? raw.blocks : [];

  // 清洗：类型白名单过滤（未知/已退役的 metric 直接丢弃）+ 键白名单 + 截断 + id 服务端重生成。
  // droppedBlocks（R5）：因格式/类型不符被 continue 跳过的原始块数，随响应返回给前端做可见反馈；
  // 达到 MAX_BLOCKS 后 break 截断属于容量上限而非「不符」，不计入丢弃。
  const blocks: Array<Record<string, unknown>> = [];
  let dropped: number = 0;
  // 因「编造正文没有的数字」被丢弃的块数：与格式不符区分开，空结果时才能给准文案
  let inventedDropped: number = 0;
  let seq: number = 0;
  for (const item of rawBlocks) {
    if (typeof item !== 'object' || item === null || Array.isArray(item)) { dropped += 1; continue; }
    const rb = item as Record<string, unknown>;
    const type: string = asText(rb.type);
    if (allowed.indexOf(type) < 0) { dropped += 1; continue; }
    const block: Record<string, unknown> = {
      id: 'ai_' + String(Date.now()) + '_' + String(++seq),
      type: type,
      // 校验器对 8 个文本字段是「存在性」检查（undefined 即拒，空串放行，见 textError），
      // 与前端 createStructuredBlock 恒带全键一致 —— AI 块补齐空串，按类型再覆盖真实值。
      title: '', value: '', unit: '', helper: '',
      leftLabel: '', leftValue: '', rightLabel: '', rightValue: '',
      items: [],
    };
    if (type === 'insight') {
      const value: string = clampText(rb.value, LIMIT_VALUE);
      if (value.length === 0) { dropped += 1; continue; }
      block.value = value;
    } else if (type === 'compare') {
      const leftValue: string = clampText(rb.leftValue, LIMIT_SIDE_VALUE);
      const rightValue: string = clampText(rb.rightValue, LIMIT_SIDE_VALUE);
      if (leftValue.length === 0 && rightValue.length === 0) { dropped += 1; continue; }
      block.leftLabel = clampText(rb.leftLabel, LIMIT_SIDE_LABEL).length > 0 ? clampText(rb.leftLabel, LIMIT_SIDE_LABEL) : 'A';
      block.rightLabel = clampText(rb.rightLabel, LIMIT_SIDE_LABEL).length > 0 ? clampText(rb.rightLabel, LIMIT_SIDE_LABEL) : 'B';
      block.leftValue = leftValue;
      block.rightValue = rightValue;
    } else {
      const items: unknown[] = Array.isArray(rb.items) ? rb.items : [];
      const cleaned: string[] = [];
      for (const it of items) {
        const t: string = clampText(it, LIMIT_ITEM);
        if (t.length > 0) cleaned.push(t);
      }
      if (cleaned.length === 0) { dropped += 1; continue; }
      block.items = cleaned.slice(0, 12);
    }
    // 数字白名单与润色同源（2026-11-29）：整理只许搬运正文事实，凭空补一个「1.2 小时」就是编造。
    // 这里是单块丢弃而非整体失败——丢一块不影响其余块，全丢才落到下面的空结果分支。
    if (fabricatedNumbers(body, blockText(block)).length > 0) {
      dropped += 1;
      inventedDropped += 1;
      continue;
    }
    blocks.push(block);
    if (blocks.length >= MAX_BLOCKS) break;
  }
  if (blocks.length === 0) {
    if (inventedDropped > 0) {
      throw new AiUnavailableError('AI 整理时补了正文里没有的数字，已拦截；请手动填写信息块');
    }
    throw new AiUnavailableError('AI 没能从正文整理出信息块，请补充更多细节或手动填写');
  }

  // 敏感词闸与用户内容同源：AI 输出不豁免（序列化整块覆盖全部文本字段）
  for (const block of blocks) {
    if (sensitiveWordService.checkText(JSON.stringify(block))) {
      throw new SensitiveWordError('AI 整理的内容未通过安全检查，请修改正文后重试');
    }
  }

  let primary: Record<string, unknown> = blocks[0];
  for (const block of blocks) {
    if (block.type === 'insight') {
      primary = block;
      break;
    }
  }
  const document: Record<string, unknown> = {
    schemaVersion: 3,
    primaryBlockId: primary.id,
    theme: 'editorial',
    blocks: blocks,
  };
  const invalid: string | null = validateStructuredDocument(document);
  if (invalid !== null) {
    throw new AiUnavailableError('AI 整理结果未通过校验，请重试');
  }
  recordAiCall('structure-draft', userId);
  return { document: document, genre: finalGenre, template: GENRE_TEMPLATE[finalGenre] ?? '', droppedBlocks: dropped };
}

// —— P2：标题 + 正文联合润色。保持原意与段落结构，但表达要有可感知的升级：
// 实测教训——prompt 只说「改语病」时，DeepSeek 对通顺的原稿几乎原样返回（101 字只改 4 字），
// 用户观感就是「正文没变」。因此指令必须是「可见的改进」，并用 normalizeSame + 重试兜底。
// 与 structureDraft 同一铁律：禁止新增/推测任何事实、数字、证据；输出不豁免敏感词闸。
// maxContent 由前端按发布页限制传入（图文说明 300 / 长文 5000），后端钳制到 [200, 5000]。
const POLISH_MIN_KEEP_RATIO = 0.3; // 底线：润色结果不得短于原文 30%（防模型偷懒只回一半）
const POLISH_MAX_TOKENS = 2000;   // 正文可长达数千字，800 token 会截断 JSON

// 归一化后比对是否「原样返回」：剔除空白与标点，只看实义字符序列
function normalizeSame(a: string, b: string): boolean {
  const strip = (s: string): string => s.replace(/[\s，。、；：！？「」『』（）【】,.:;!?'"\-—…·]/g, '');
  return strip(a) === strip(b) && strip(a).length > 0;
}

// —— 数字白名单（2026-11-29）——
// 「不改变任何事实、数字」是润色铁律，但模型的默认行为就是顺手补个具体值让句子更可信：
// 原文「续航超出官方标称」→ 实测输出「多出约 1.2 小时」。这不是润色，是编造，砸「可核验」招牌。
// 口径：输出里每个阿拉伯数字，都必须在「原文数字集合」里出现过；
// 原文的中文数字（三天 / 两百 / 十三）先归一化成阿拉伯再入集合，避免「三天 → 3 天」被误杀。
// 只查数字、不查全文相似度：换个说法是润色的本职，编一个数才是事故。
function cnDigit(ch: string): number {
  if (ch === '零' || ch === '〇') return 0;
  if (ch === '一') return 1;
  if (ch === '两' || ch === '二') return 2;
  if (ch === '三') return 3;
  if (ch === '四') return 4;
  if (ch === '五') return 5;
  if (ch === '六') return 6;
  if (ch === '七') return 7;
  if (ch === '八') return 8;
  if (ch === '九') return 9;
  return -1;
}

function cnUnit(ch: string): number {
  if (ch === '十') return 10;
  if (ch === '百') return 100;
  if (ch === '千') return 1000;
  if (ch === '万') return 10000;
  return 0;
}

// 中文数字 → 阿拉伯。只覆盖常规写法（十三 / 二十 / 两百 / 三千五按字面 3005，口语的 3500 不追）。
// 换算偏差只会让白名单偏松或偏紧，而这里只用于「是否出现过」的比对，够用。
function cnToArabic(cn: string): number {
  let total: number = 0;
  let section: number = 0;
  let digit: number = -1;
  for (let i: number = 0; i < cn.length; i += 1) {
    const ch: string = cn.charAt(i);
    const d: number = cnDigit(ch);
    if (d >= 0) {
      digit = d;
      continue;
    }
    const u: number = cnUnit(ch);
    if (u === 0) continue;
    if (u === 10000) {
      section += digit >= 0 ? digit : 0;
      total += (section === 0 ? 1 : section) * 10000;
      section = 0;
      digit = -1;
      continue;
    }
    // 「十二」的十 = 1×10：前面没写数字时按 1 计
    section += (digit >= 0 ? digit : 1) * u;
    digit = -1;
  }
  section += digit >= 0 ? digit : 0;
  return total + section;
}

function normNum(s: string): string {
  if (s.indexOf('.') < 0) return s;
  const t: string = s.replace(/0+$/, '').replace(/\.$/, '');
  return t.length > 0 ? t : '0';
}

// 单位换算容忍：qwen-plus 实测会把「三周」写成「过去二十一天」、「20W」写成「20 瓦」——
// 语义没变、事实没加，只是换了计量单位。这类改写逐个拦会把润色直接拦成不可用，
// 所以只要新数字是原文某个数字的常见换算倍数（周→天 ×7、月→天 ×30、天→小时 ×24、
// 比例 ×100、W→mW ×1000），就按「等价改写」放行；凭空冒出来的（原文无任何数字基数）照拦。
const CONVERT_RATIOS: number[] = [7, 24, 30, 100, 1000];

function isConvertedValue(n: number, allowed: Set<string>): boolean {
  // 只对整数做换算判定：周→天、月→天、比例 这类换算的落点都是整数。
  // 允许小数会让「多出约 1.2 小时」被当成「8.4 的 1/7」误判放过（2026-11-29 实测踩到）。
  if (!Number.isInteger(n)) return false;
  for (const key of allowed) {
    const base: number = Number(key);
    if (!Number.isInteger(base) || base <= 0) continue;
    for (const r of CONVERT_RATIOS) {
      if (n === base * r || n * r === base) {
        return true;
      }
    }
  }
  return false;
}

// 原文允许出现的数字集合：阿拉伯数字 + 中文数字归一化结果
function collectNumbers(text: string): Set<string> {
  const out: Set<string> = new Set<string>();
  const merged: string = text.replace(/(\d),(\d{3})/g, '$1$2');
  const arabic = /\d+(?:\.\d+)?/g;
  let m: RegExpExecArray | null = arabic.exec(merged);
  while (m !== null) {
    out.add(normNum(m[0]));
    m = arabic.exec(merged);
  }
  const chinese = /[零〇一二两三四五六七八九十百千万]+/g;
  m = chinese.exec(merged);
  while (m !== null) {
    out.add(String(cnToArabic(m[0])));
    m = chinese.exec(merged);
  }
  return out;
}

// 返回输出里「原文没有」的数字（最多 3 个，用于错误提示）。空数组 = 干净。
function fabricatedNumbers(source: string, output: string): string[] {
  const allowed: Set<string> = collectNumbers(source);
  const out: string[] = [];
  const merged: string = output.replace(/(\d),(\d{3})/g, '$1$2');
  const arabic = /\d+(?:\.\d+)?/g;
  let m: RegExpExecArray | null = arabic.exec(merged);
  while (m !== null) {
    const n: string = normNum(m[0]);
    if (!allowed.has(n) && !isConvertedValue(Number(n), allowed) && out.indexOf(n) < 0) {
      out.push(n);
    }
    m = arabic.exec(merged);
  }
  // 中文数字同样是逃逸通道：实测「三个月」被润色成「用满九十天」，只查阿拉伯数字就漏了。
  // 只认「两字以上」或单独的量级字（十/百/千/万）：单字「一/三/两」在「一个、一些、第一」里
  // 是量词不是数量，全查会把正常改写误杀成编造；「千万」在「千万不要」里是语气词，直接放过。
  const chinese = /[零〇一二两三四五六七八九十百千万]+/g;
  m = chinese.exec(merged);
  while (m !== null) {
    const cn: string = m[0];
    const multiChar: boolean = cn.length >= 2 && cn !== '千万';
    const magnitude: boolean = cn.length === 1 && '十百千万'.indexOf(cn) >= 0;
    if (multiChar || magnitude) {
      const value: number = cnToArabic(cn);
      const n: string = String(value);
      if (!allowed.has(n) && !isConvertedValue(value, allowed) && out.indexOf(n) < 0) {
        out.push(n);
      }
    }
    m = chinese.exec(merged);
  }
  return out.slice(0, 3);
}

// 信息块里参与校验的文本：只取内容字段。
// 不能直接 JSON.stringify(block)——id 形如 ai_1795957891957_1，时间戳会被当成一堆数字。
function blockText(block: Record<string, unknown>): string {
  const parts: string[] = [];
  const keys: string[] = ['title', 'value', 'unit', 'helper', 'leftLabel', 'leftValue', 'rightLabel', 'rightValue'];
  for (const key of keys) {
    const v: unknown = block[key];
    if (typeof v === 'string' && v.length > 0) {
      parts.push(v);
    }
  }
  const items: unknown = block.items;
  if (Array.isArray(items)) {
    for (const it of items) {
      if (typeof it === 'string') {
        parts.push(it);
      }
    }
  }
  return parts.join('\n');
}

export async function polishDraft(
  userId: number,
  title: string,
  content: string,
  genre: string,
  maxContent: number
): Promise<{ title: string; content: string }> {
  consumeQuota(userId, 'assist');
  const body: string = content.trim();
  if (body.length === 0) {
    throw new ValidationError('先写点正文，AI 才有依据润色');
  }
  const requested: number = Number.isFinite(maxContent) ? Math.floor(maxContent) : 0;
  const cap: number = Math.max(200, Math.min(requested > 0 ? requested : 5000, 5000));
  const system: string = [
    '你是社区「有据」的代笔编辑。任务：读懂作者的帖子，然后【用你自己的话把同一件事重新讲一遍】——事实、数字、体验、结论与原文完全一致，但表达整体重写。',
    '硬性要求：不要复用原句的措辞和句式（目数、型号、专有名词除外）；语序重组、句式替换、口语换书面、啰嗦句提炼成利落短句，都是你的手段。',
    '改前：今天用了这个锅觉得还挺不错的，导热挺快的，然后清洗也方便，价格也不贵，总的来说值得买。',
    '改后：一口锅三天用下来，值不值看三点：导热快、好清洗、价格不虚高。这台都占了。',
    '交付标准：润色稿与原稿并排放，读者应一眼看出被重新写过。',
    '铁律：',
    '1. 不改变任何事实、数字、体验或结论，禁止新增、推测、夸大；原文里没出现过的具体数字（时长、数量、金额、百分比）一律不许写，宁可模糊表述；原文已有的数字原样沿用，不要换算单位（「三周」不要写成「二十一天」，「20W」不要写成「20 瓦」）；',
    '2. 禁止生成任何出处、来源、证据——证据只能由作者本人提供；',
    '3. 不堆砌感叹号与夸张词，不写套话；标题不超过 24 个字；',
    '4. 润色后的正文不超过 ' + cap + ' 个字。',
    '输出：仅一个 JSON 对象 {"title":"...","content":"..."}，不要输出任何解释或 markdown 代码块。',
  ].join('\n');
  const user: string = '体裁：' + (genre.length > 0 ? genre : '未指定')
    + '\n当前标题：' + (asText(title).length > 0 ? asText(title) : '（无）')
    + '\n正文：' + body.slice(0, 4000);

  // 两轮机会，但退路不同：原样返回 → 0.9 逼它真改；编造数字 → 0.3 让它收着写。
  // 两轮都不合格就如实拒绝——不硬造差异，也绝不放过编出来的数字。
  let raw: Record<string, unknown> = extractJson(await chatJson(system, user, POLISH_MAX_TOKENS, 0.7));
  let drafted: string = asText(raw.content);
  const sameText: boolean = normalizeSame(drafted, body);
  if (sameText || fabricatedNumbers(body, drafted).length > 0) {
    raw = extractJson(await chatJson(system, user, POLISH_MAX_TOKENS, sameText ? 0.9 : 0.3));
    drafted = asText(raw.content);
  }
  if (normalizeSame(drafted, body)) {
    throw new AiUnavailableError('这篇正文已经写得很干净，AI 没找到值得润色的地方');
  }
  const invented: string[] = fabricatedNumbers(body, drafted);
  if (invented.length > 0) {
    throw new AiUnavailableError('AI 润色引入了原文没有的数字（' + invented.join('、') + '），请手动修改');
  }
  const polishedTitle: string = clampText(raw.title, LIMIT_TITLE);
  const polishedContent: string = clampText(drafted, cap);
  if (polishedTitle.length === 0 || polishedContent.length === 0) {
    throw new AiUnavailableError();
  }
  if (polishedContent.length < body.length * POLISH_MIN_KEEP_RATIO) {
    throw new AiUnavailableError('AI 润色结果过短，请重试');
  }
  if (sensitiveWordService.checkText(polishedTitle + '\n' + polishedContent)) {
    throw new SensitiveWordError('AI 润色的内容未通过安全检查，请手动修改');
  }
  recordAiCall('polish-draft', userId);
  return { title: polishedTitle, content: polishedContent };
}

// —— 标签推荐（2026-11-07）：LLM 只从现有标签白名单里挑，服务端交集兜底 ——
// 标签是检索基建（搜索按 tags 过滤），编造的标签搜不到东西还污染体系。
// 所以铁律是「挑选而非创造」：白名单外的名字一律剔除，挑不出就宁可不给。
export async function suggestTags(userId: number, content: string, genre: string, excludeTags: string[]): Promise<{ tags: string[] }> {
  consumeQuota(userId, 'assist');
  const body: string = content.trim();
  if (body.length < 10) {
    throw new ValidationError('先写点正文，AI 才有依据推荐标签');
  }
  // 白名单与 GET /v1/tags 同源（tagService.listTags，按 useCount 降序）；截前 60 个防 prompt 膨胀
  const allTags = await tagService.listTags();
  const names: string[] = [];
  for (const t of allTags) {
    if (typeof t.name === 'string' && t.name.length > 0) {
      names.push(t.name);
    }
    if (names.length >= 60) break;
  }
  if (names.length === 0) {
    throw new AiUnavailableError('标签库为空，请手动选择标签');
  }
  const genreLine: string = GENRE_WHITELIST.indexOf(genre) >= 0 ? '（体裁：' + genre + '）' : '';
  const system: string = [
    '你是社区「有据」的标签助手。任务：读完帖子正文，从「可选标签」列表里挑出 2-3 个最能帮帖子被搜到的标签。',
    '铁律：只能从可选标签里挑，禁止创造列表外的新标签；禁止输出列表里与正文无关的标签。',
    '输出：仅一个 JSON 对象 {"tags":["标签1","标签2"]}，不要输出任何解释或 markdown 代码块。',
  ].join('\n');
  const user: string = '可选标签：' + names.join('、') + genreLine + '\n正文：' + body.slice(0, 2000);
  const raw: Record<string, unknown> = extractJson(await chatJson(system, user, 300));
  const picked: unknown[] = Array.isArray(raw.tags) ? raw.tags : [];
  const exclude = new Set<string>(excludeTags);
  const out: string[] = [];
  for (const p of picked) {
    const name: string = asText(p);
    if (name.length === 0 || exclude.has(name) || out.indexOf(name) >= 0) continue;
    if (names.indexOf(name) < 0) continue; // 白名单外一律剔除
    out.push(name);
    if (out.length >= 3) break;
  }
  if (out.length === 0) {
    throw new AiUnavailableError('AI 没有从标签库里挑出合适的标签，可手动选择');
  }
  recordAiCall('suggest-tags', userId);
  return { tags: out };
}

// —— 搜索空结果救援（2026-11-07）：把用户查询改写成「库里搜得到」的短词 ——
// 定位：内容量小阶段关键词命中率低是常态，救援把「搜不到」变成「知道该搜什么」；
// 输出是改写词不是内容生成，不引入事实；内容量上来后空结果自然变少，本功能自然闲置。
export async function searchRescue(userId: number, keyword: string): Promise<{ suggestions: string[] }> {
  consumeQuota(userId, 'assist');
  const q: string = asText(keyword).slice(0, 50);
  if (q.length === 0) {
    throw new ValidationError('搜索词为空');
  }
  const allTags = await tagService.listTags();
  const names: string[] = [];
  for (const t of allTags) {
    if (typeof t.name === 'string' && t.name.length > 0) {
      names.push(t.name);
    }
    if (names.length >= 60) break;
  }
  const system: string = [
    '你是社区「有据」的搜索助手。用户刚搜过一个词但没有结果。任务：把用户的搜索词改写成 2-3 个更常见的说法或近义词，让内容更容易被搜到。',
    '铁律：只输出改写后的搜索词本身；参考「标签库」里的既有词优先；禁止编造产品型号、品牌或任何事实；每个词不超过 12 个字。',
    '输出：仅一个 JSON 对象 {"suggestions":["词1","词2"]}，不要输出任何解释或 markdown 代码块。',
  ].join('\n');
  const user: string = '标签库：' + (names.length > 0 ? names.join('、') : '（空）') + '\n用户搜索词：' + q;
  const raw: Record<string, unknown> = extractJson(await chatJson(system, user, 300));
  const picked: unknown[] = Array.isArray(raw.suggestions) ? raw.suggestions : [];
  const out: string[] = [];
  for (const p of picked) {
    const w: string = clampText(p, 20);
    if (w.length === 0 || w === q || out.indexOf(w) >= 0) continue;
    out.push(w);
    if (out.length >= 3) break;
  }
  // 敏感词逐个过滤而非整体失败：一个坏词不该连累其他干净建议
  const clean: string[] = out.filter((w: string): boolean => !sensitiveWordService.checkText(w));
  if (clean.length === 0) {
    throw new AiUnavailableError();
  }
  recordAiCall('search-rescue', userId);
  return { suggestions: clean };
}
