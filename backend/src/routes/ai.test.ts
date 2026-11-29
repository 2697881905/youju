// AI 辅助创作路由/服务测试。真实 HTTP + JWT + mock fetch + mock sensitiveWordService，
// 与 comments.test.ts 的 mock 风格一致；不依赖真实 LLM 上游。
process.env.NODE_ENV = 'test';

jest.mock('../services/sensitiveWordService', () => ({
  sensitiveWordService: {
    checkText: jest.fn(),
    isLoaded: jest.fn().mockReturnValue(true),
  },
}));

// auth 中间件在鉴权后会查一次 user（注销/封禁校验），必须 mock，否则真实 Prisma
// 因无 DATABASE_URL 抛错 → 被 auth 自己的 catch 转成 500「鉴权失败」。
// aiCallStat/tag：recordAiCall 与 suggest-tags/search-rescue 的落库、白名单查询走 mock。
jest.mock('../prisma', () => ({
  prisma: {
    user: { findUnique: jest.fn() },
    aiCallStat: { create: jest.fn().mockResolvedValue({}) },
    tag: { findMany: jest.fn().mockResolvedValue([]) },
  },
}));

import express from 'express';
import http from 'http';
import jwt from 'jsonwebtoken';
import { env } from '../config/env';
import { prisma } from '../prisma';
import aiRouter from './ai';
import { errorHandler } from '../middleware/errorHandler';
import { sensitiveWordService } from '../services/sensitiveWordService';

const mockPrisma = prisma as any;

const mockCheckText = sensitiveWordService.checkText as jest.Mock;

const TEST_USER_ID = 1;

function authHeader(userId: number = TEST_USER_ID): Record<string, string> {
  const token: string = jwt.sign({ userId }, env.jwtSecret);
  return { Authorization: 'Bearer ' + token };
}

let server: http.Server;
let baseUrl: string;

beforeAll((done) => {
  // 注入测试凭证：aiEnabled() 依赖 env.ai 三项；测试不发真实请求（fetch 被替换）。
  // jwtSecret 同理：worktree 无 backend/.env，env.jwtSecret 为空会让 sign/verify 直接抛错。
  env.jwtSecret = 'test-secret';
  env.ai.apiBase = 'https://ai.test/v1';
  env.ai.apiKey = 'test-key';
  env.ai.model = 'test-model';
  const app = express();
  app.use(express.json());
  app.use('/v1/ai', aiRouter);
  // 必须挂全局 errorHandler：业务错误（ValidationError/SensitiveWordError/AiUnavailableError）
  // 经 asyncHandler 抛出后由它转成 JSON 响应，否则 express 默认 finalhandler 回 HTML
  app.use(errorHandler);
  server = app.listen(0, () => {
    const addr = server.address();
    const port = typeof addr === 'object' && addr ? addr.port : 0;
    baseUrl = `http://127.0.0.1:${port}`;
    done();
  });
});

afterAll((done) => {
  server.close(() => done());
});

beforeEach(() => {
  jest.clearAllMocks();
  mockPrisma.user.findUnique.mockResolvedValue({ deletedAt: null, status: 1 });
  mockCheckText.mockReturnValue(false);
});

function req(
  method: string,
  path: string,
  body?: unknown,
  headers: Record<string, string> = {}
): Promise<{ status: number; json: any }> {
  return new Promise((resolve, reject) => {
    const data = body ? JSON.stringify(body) : undefined;
    const reqHeaders: Record<string, string> = { 'Content-Type': 'application/json', ...headers };
    const r = http.request(
      `${baseUrl}${path}`,
      { method, headers: reqHeaders },
      (res) => {
        let raw = '';
        res.on('data', (chunk) => (raw += chunk));
        res.on('end', () => {
          try {
            resolve({ status: res.statusCode ?? 0, json: raw ? JSON.parse(raw) : null });
          } catch {
            resolve({ status: res.statusCode ?? 0, json: null });
          }
        });
      }
    );
    r.on('error', reject);
    if (data) r.write(data);
    r.end();
  });
}

// mock 一个 OpenAI 兼容的 chat completions 响应
function mockChatContent(content: string): void {
  (globalThis as any).fetch = jest.fn().mockResolvedValue({
    ok: true,
    status: 200,
    json: async () => ({ choices: [{ message: { content } }] }),
  });
}

describe('GET /v1/ai/status', () => {
  it('凭证齐全 → enabled:true；清空凭证 → enabled:false', async () => {
    const enabled = await req('GET', '/v1/ai/status');
    expect(enabled.status).toBe(200);
    expect(enabled.json.data.enabled).toBe(true);

    const saved = env.ai.apiKey;
    env.ai.apiKey = '';
    const disabled = await req('GET', '/v1/ai/status');
    expect(disabled.json.data.enabled).toBe(false);
    env.ai.apiKey = saved;
  });
});

describe('POST /v1/ai/polish-draft', () => {
  const LONG_BODY = '这三周我每天记录这台手机的亮屏时间，平均 8.4 小时，超出官方标称；缺点是 20W 充电回血慢，出门必须带充电宝，体验上有明显取舍。';

  it('缺 Authorization → 401', async () => {
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: '正文内容' });
    expect(res.status).toBe(401);
  });

  it('正文为空 → 400', async () => {
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: '   ' }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('先写点正文');
  });

  it('happy path → 200 + 标题与正文都返回', async () => {
    mockChatContent('{"title":"续航实测：8.4 小时亮屏","content":"三周实测亮屏平均 8.4 小时，超出官方标称；20W 充电回血偏慢，出门需带充电宝。"}');
    const res = await req('POST', '/v1/ai/polish-draft', { title: '随便写写', content: LONG_BODY, genre: 'review', maxContent: 5000 }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.title).toBe('续航实测：8.4 小时亮屏');
    expect(res.json.data.content.length).toBeGreaterThan(0);
  });

  it('maxContent 上限生效：超长润色结果被钳制', async () => {
    const longPolished = '很'.repeat(600);
    mockChatContent(JSON.stringify({ title: '好标题', content: longPolished }));
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY, maxContent: 300 }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.content.length).toBeLessThanOrEqual(300);
  });

  it('润色结果过短（低于原文 30%）→ 503', async () => {
    mockChatContent('{"title":"短","content":"太短了"}');
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('过短');
  });

  it('上游非法 JSON → 503', async () => {
    mockChatContent('我做不到');
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY }, authHeader());
    expect(res.status).toBe(503);
  });

  it('润色内容命中敏感词 → 400', async () => {
    mockChatContent('{"title":"好标题","content":"这句含违禁词。这句含违禁词。这句含违禁词。这句含违禁词。这句含违禁词。"}');
    mockCheckText.mockReturnValue(true);
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('安全检查');
  });

  // 2026-11-29 实测回归：原文只说「超出官方标称」，模型润色时自作主张补了「约 1.2 小时」。
  // 编造数字对「可核验」社区是硬伤，必须拦；mock 恒返回同一段，等价于「重试一次仍然编」。
  it('润色编造原文没有的数字 → 503 且提示具体数字', async () => {
    mockChatContent('{"title":"续航实测","content":"这三周亮屏平均 8.4 小时，续航比官方标称多出约 1.2 小时；20W 充电偏慢，出门得带充电宝，取舍明显。"}');
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY, maxContent: 5000 }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('1.2');
    expect(res.json.message).toContain('原文没有的数字');
  });

  it('中文数字可与阿拉伯数字互通：原文「三周」写成「3 周」不算编造', async () => {
    mockChatContent('{"title":"三周实测","content":"连续 3 周记录亮屏：平均 8.4 小时，高于官方标称。20W 充电回血慢，出门要带充电宝，取舍明显。"}');
    const res = await req('POST', '/v1/ai/polish-draft', { title: 't', content: LONG_BODY, maxContent: 5000 }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.content).toContain('3 周');
  });

  // 单位换算是等价改写（3 个月 = 90 天），拦掉会让润色不可用；只拦凭空冒出来的数
  it('单位换算放行：三个月 → 用满九十天', async () => {
    mockChatContent('{"title":"三个月实测","content":"用满九十天，这台笔记本最出人意料的是续航——稳稳跑赢官方标称值。键盘回弹偏软，连续码字半小时后手指容易发酸。"}');
    const res = await req('POST', '/v1/ai/polish-draft', {
      title: '用了三个月的笔记本',
      content: '这台笔记本用了三个月。续航超出官方标称，这是最大惊喜。键盘手感一般，打字久了有点累。',
      maxContent: 5000,
    }, authHeader());
    expect(res.status).toBe(200);
  });

  // 原文没有任何数字基数可换算 → 凭空写出的具体值必须拦（真机就出过「多出约 1.2 小时」）
  it('凭空编造数字 → 503 且回显该数字', async () => {
    mockChatContent('{"title":"续航实测","content":"这台笔记本跟了我三个月，全程随身出差。电池实际续航比官网标称多出约 1.2 小时；键盘偏软，打字久了略累。"}');
    const res = await req('POST', '/v1/ai/polish-draft', {
      title: '用了三个月的笔记本',
      content: '这台笔记本用了三个月。续航超出官方标称，这是最大惊喜。键盘手感一般，打字久了有点累。',
      maxContent: 5000,
    }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('1.2');
  });

  it('量词不算数量：「一个 / 一些 / 千万不要」不触发拦截', async () => {
    mockChatContent('{"title":"三个月实测","content":"三个月用下来，续航稳稳跑赢官方标称值——这是一个明确的惊喜。键盘回弹偏软，码字久了手指发酸，一些细节还需打磨，千万不要边充电边打游戏。"}');
    const res = await req('POST', '/v1/ai/polish-draft', {
      title: '用了三个月的笔记本',
      content: '这台笔记本用了三个月。续航超出官方标称，这是最大惊喜。键盘手感一般，打字久了有点累。',
      maxContent: 5000,
    }, authHeader());
    expect(res.status).toBe(200);
  });
});

describe('上游故障留痕', () => {
  // 402/401/429 在用户侧都归一化成同一句「AI 服务暂时不可用」，若不落日志就完全不可观测
  // （2026-11-29：DeepSeek 余额耗尽藏了两天）。
  it('上游 402 → 用户侧 503，同时把状态码与上游片段打进日志', async () => {
    const spy = jest.spyOn(console, 'error').mockImplementation((): void => {});
    (globalThis as any).fetch = jest.fn().mockResolvedValue({
      ok: false,
      status: 402,
      text: async () => '{"error":{"message":"Insufficient Balance"}}',
    });
    const res = await req('POST', '/v1/ai/polish-draft', {
      title: 't',
      content: '这几周一直在用这台设备，优点是续航稳，缺点是充电慢，取舍很明显。',
    }, authHeader());
    expect(res.status).toBe(503);
    const logged: string = spy.mock.calls.map((c) => String(c[0])).join('\n');
    expect(logged).toContain('402');
    expect(logged).toContain('Insufficient Balance');
    spy.mockRestore();
  });
});

describe('POST /v1/ai/structure-draft', () => {
  it('正文太短 → 400', async () => {
    const res = await req('POST', '/v1/ai/structure-draft', { content: '太短了', genre: 'review' }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('正文太短');
  });

  it('happy path：过滤已退役的 metric 与未知类型，主视觉指向 insight，响应带推断体裁、骨架与丢弃计数', async () => {
    mockChatContent(JSON.stringify({
      genre: 'review',
      blocks: [
        { type: 'insight', value: '续航是最大惊喜' },
        { type: 'metric', value: '4.8', unit: '分' },
        { type: 'mystery', value: '未知类型应被丢弃' },
        { type: 'compare', leftLabel: '优点', leftValue: '亮屏久', rightLabel: '缺点', rightValue: '充电慢' },
      ],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这三周我每天记录这台手机的亮屏时间，平均 8.4 小时，超出官方标称；缺点是 20W 充电回血慢。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(200);
    const document = res.json.data.document;
    expect(document.schemaVersion).toBe(3);
    expect(document.theme).toBe('editorial');
    expect(document.blocks).toHaveLength(2);
    expect(document.blocks[0].type).toBe('insight');
    expect(document.blocks[0].id).toBe(document.primaryBlockId);
    expect(document.blocks[1].type).toBe('compare');
    // id 由服务端重生成，杜绝模型伪造
    expect(document.blocks[0].id).toMatch(/^ai_\d+_\d+$/);
    expect(res.json.data.genre).toBe('review');
    expect(res.json.data.template).toBe('review_score');
    // C-603/R5：metric 与 mystery 两块因类型不符被丢弃，droppedBlocks 恒为 number
    expect(res.json.data.droppedBlocks).toBe(2);
    expect(typeof res.json.data.droppedBlocks).toBe('number');
  });

  // 信息块会直接进正文，凭空补数字同样是编造。与润色不同：单块丢弃，不整体失败。
  it('整理补了正文没有的数字 → 只丢该块，其余块保留', async () => {
    mockChatContent(JSON.stringify({
      genre: 'review',
      blocks: [
        { type: 'insight', value: '续航超出官方标称，实测多出约 1.2 小时' },
        { type: 'list', items: ['经常出差的人', '预算有限的人'] },
      ],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这台笔记本用了三个月，续航超出官方标称，键盘手感一般。适合经常出差、预算有限的人。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.document.blocks).toHaveLength(1);
    expect(res.json.data.document.blocks[0].type).toBe('list');
    expect(res.json.data.droppedBlocks).toBe(1);
  });

  it('所有块都在编数字 → 503 且文案点明是数字被拦', async () => {
    mockChatContent(JSON.stringify({
      genre: 'review',
      blocks: [{ type: 'insight', value: '续航实测多出约 1.2 小时' }],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这台笔记本用了三个月，续航超出官方标称，键盘手感一般。适合经常出差、预算有限的人。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('没有的数字');
  });

  it('作者未传 genre：LLM 推断体裁生效，模板按推断体裁回表', async () => {    mockChatContent(JSON.stringify({
      genre: 'tutorial',
      blocks: [
        { type: 'steps', items: ['下载固件', '刷入系统'] },
        { type: 'insight', value: '先备份再动手' },
      ],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '给旧手机刷轻量系统前先备份数据，下载对应固件，然后进入开发者模式逐步操作。',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.genre).toBe('tutorial');
    expect(res.json.data.template).toBe('tutorial_path');
    expect(res.json.data.document.blocks).toHaveLength(2);
    expect(res.json.data.droppedBlocks).toBe(0);
  });

  it('模型返回未知 genre → 回退作者标记的体裁；块类型不再因体裁过滤被丢（并集白名单）', async () => {
    mockChatContent(JSON.stringify({
      genre: 'essay',
      blocks: [
        { type: 'insight', value: '结论有效' },
        { type: 'steps', items: ['并集白名单下 steps 不再被体裁过滤丢弃'] },
      ],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，用来验证未知体裁回退到作者标记体裁后，体裁只影响 genre 与模板。',
      genre: 'review',
      zone: 'insight',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.genre).toBe('review');
    // C-601/R2：白名单为四类并集，体裁错判不再导致合法类型被静默丢弃
    expect(res.json.data.document.blocks).toHaveLength(2);
    expect(res.json.data.document.blocks[0].type).toBe('insight');
    expect(res.json.data.document.blocks[1].type).toBe('steps');
    expect(res.json.data.droppedBlocks).toBe(0);
  });

  it('干货模式：模型推断 share → 回退 review，模板回表 review_score', async () => {
    mockChatContent(JSON.stringify({
      genre: 'share',
      blocks: [{ type: 'insight', value: '一句经验见闻' }],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，用来验证随记体裁不会落进干货区，服务端应回退到 review。',
      zone: 'insight',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.genre).toBe('review');
    expect(res.json.data.template).toBe('review_score');
  });

  it('干货模式：作者倾向传 share 且模型也给 share → 仍回退 review', async () => {
    mockChatContent(JSON.stringify({
      genre: 'share',
      blocks: [{ type: 'insight', value: '仍然回退 review' }],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，用来验证作者把 share 当倾向传进来时也不会落进干货区。',
      genre: 'share',
      zone: 'insight',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.genre).toBe('review');
    expect(res.json.data.template).toBe('review_score');
  });

  it('随记内容区（zone=life）→ 400 且不调用 AI', async () => {
    const fetchMock = jest.fn();
    (globalThis as any).fetch = fetchMock;
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '随记正文也足够长，但随记内容不需要 AI 整理，服务端应直接拒绝。',
      zone: 'life',
    }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('随记内容不需要 AI 整理');
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('C-601/R5：droppedBlocks 统计所有因格式不符被丢弃的原始块（非对象/空 value/空 items/空 compare）', async () => {
    mockChatContent(JSON.stringify({
      genre: 'review',
      blocks: [
        '不是对象的原始块',
        { type: 'insight', value: '   ' },
        { type: 'compare', leftLabel: 'A', rightLabel: 'B' },
        { type: 'steps', items: [' ', '  '] },
        { type: 'list', items: ['预算有限的人'] },
      ],
    }));
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，用来验证格式不符的块都被统计进丢弃计数并随响应返回。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.document.blocks).toHaveLength(1);
    expect(res.json.data.document.blocks[0].type).toBe('list');
    expect(res.json.data.droppedBlocks).toBe(4);
  });

  it('C-601/R3/R6：预算对齐（max_tokens 2400 / temperature 0.2）、输入全文不截断、prompt 含判定标准与禁混块', async () => {
    mockChatContent(JSON.stringify({ genre: 'review', blocks: [{ type: 'insight', value: '结论' }] }));
    const tail = '结尾句子必须原样出现在发给模型的输入里。';
    const longContent = '这三周我每天记录这台手机的亮屏时间，平均 8.4 小时，超出官方标称。'.repeat(100) + tail;
    expect(longContent.length).toBeGreaterThan(3000); // 旧实现 slice(0,3000) 会把 tail 截掉
    const res = await req('POST', '/v1/ai/structure-draft', { content: longContent, genre: 'review' }, authHeader());
    expect(res.status).toBe(200);
    const fetchMock = (globalThis as any).fetch as jest.Mock;
    expect(fetchMock).toHaveBeenCalled();
    const payload = JSON.parse(fetchMock.mock.calls[0][1].body);
    expect(payload.max_tokens).toBe(2400);
    expect(payload.temperature).toBe(0.2);
    const systemText: string = payload.messages.find((m: { role: string }) => m.role === 'system').content;
    const userText: string = payload.messages.find((m: { role: string }) => m.role === 'user').content;
    expect(systemText).toContain('禁止混块');
    expect(systemText).toContain('适合什么样的人');
    expect(systemText).toContain('2-4');
    expect(userText).toContain(tail);
  });

  it('AI 返回空 blocks → 503 + 可理解文案', async () => {
    mockChatContent('{"genre":"review","blocks":[]}');
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，但是模型返回了空的块列表，服务应当给出可理解的失败提示。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('没能从正文整理出信息块');
  });

  it('整理结果命中敏感词 → 400（AI 输出不豁免）', async () => {
    mockChatContent('{"genre":"review","blocks":[{"type":"insight","value":"含违禁词的结论"}]}');
    mockCheckText.mockReturnValue(true);
    const res = await req('POST', '/v1/ai/structure-draft', {
      content: '这段正文足够长，用来通过最短长度检查，内容本身并不重要。',
      genre: 'review',
    }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('安全检查');
  });
});

describe('POST /v1/ai/suggest-tags', () => {
  const LONG_BODY = '这三周我每天记录这台手机的亮屏时间，平均 8.4 小时，超出官方标称，充电回血慢是明显短板。';

  it('缺 Authorization → 401', async () => {
    const res = await req('POST', '/v1/ai/suggest-tags', { content: LONG_BODY });
    expect(res.status).toBe(401);
  });

  it('正文太短 → 400', async () => {
    const res = await req('POST', '/v1/ai/suggest-tags', { content: '太短了' }, authHeader());
    expect(res.status).toBe(400);
    expect(res.json.message).toContain('先写点正文');
  });

  it('happy path：白名单外的编造标签被剔除，成功后落一条 aiCallStat', async () => {
    mockPrisma.tag.findMany.mockResolvedValue([{ name: '数码选购' }, { name: '手机' }]);
    mockChatContent('{"tags":["数码选购","手机","编造的新标签"]}');
    const res = await req('POST', '/v1/ai/suggest-tags', { content: LONG_BODY, genre: 'review' }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.tags).toEqual(['数码选购', '手机']);
    expect(mockPrisma.aiCallStat.create).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ endpoint: 'suggest-tags' }) })
    );
  });

  it('excludeTags 生效：已选标签不重复推荐', async () => {
    mockPrisma.tag.findMany.mockResolvedValue([{ name: '数码选购' }, { name: '手机' }]);
    mockChatContent('{"tags":["数码选购","手机"]}');
    const res = await req('POST', '/v1/ai/suggest-tags', { content: LONG_BODY, excludeTags: ['手机'] }, authHeader());
    expect(res.status).toBe(200);
    expect(res.json.data.tags).toEqual(['数码选购']);
  });

  it('LLM 全在白名单外 → 503（宁可不给，不编造）', async () => {
    mockPrisma.tag.findMany.mockResolvedValue([{ name: '数码选购' }]);
    mockChatContent('{"tags":["完全无关","胡编乱造"]}');
    const res = await req('POST', '/v1/ai/suggest-tags', { content: LONG_BODY }, authHeader());
    expect(res.status).toBe(503);
    expect(res.json.message).toContain('挑出合适的标签');
  });
});

describe('POST /v1/ai/search-rescue', () => {
  // 独立 userId：consumeQuota 同文件内跨用例累积，避免挤占 user 1 的 20 次/日测试预算
  const RESCUE_USER = 98;

  it('缺 Authorization → 401', async () => {
    const res = await req('POST', '/v1/ai/search-rescue', { keyword: '续航' });
    expect(res.status).toBe(401);
  });

  it('keyword 为空 → 400', async () => {
    const res = await req('POST', '/v1/ai/search-rescue', { keyword: '   ' }, authHeader(RESCUE_USER));
    expect(res.status).toBe(400);
  });

  it('happy path：改写词返回，成功后落一条 aiCallStat', async () => {
    mockChatContent('{"suggestions":["手机续航","电池实测"]}');
    const res = await req('POST', '/v1/ai/search-rescue', { keyword: '电池不太行' }, authHeader(RESCUE_USER));
    expect(res.status).toBe(200);
    expect(res.json.data.suggestions).toEqual(['手机续航', '电池实测']);
    expect(mockPrisma.aiCallStat.create).toHaveBeenCalledWith(
      expect.objectContaining({ data: expect.objectContaining({ endpoint: 'search-rescue' }) })
    );
  });

  it('超长改写词被钳制到 20 字内', async () => {
    mockChatContent(JSON.stringify({ suggestions: ['很'.repeat(30)] }));
    const res = await req('POST', '/v1/ai/search-rescue', { keyword: '一个查询词' }, authHeader(RESCUE_USER));
    expect(res.status).toBe(200);
    expect(res.json.data.suggestions[0].length).toBeLessThanOrEqual(20);
  });

  it('敏感词逐个过滤：坏词剔除、好词保留；全坏 → 503', async () => {
    mockChatContent('{"suggestions":["好建议","坏建议一"]}');
    mockCheckText.mockImplementation((t: string) => t.startsWith('坏建议'));
    const keep = await req('POST', '/v1/ai/search-rescue', { keyword: '查询词' }, authHeader(RESCUE_USER));
    expect(keep.status).toBe(200);
    expect(keep.json.data.suggestions).toEqual(['好建议']);

    mockChatContent('{"suggestions":["坏建议一","坏建议二"]}');
    const drop = await req('POST', '/v1/ai/search-rescue', { keyword: '查询词' }, authHeader(RESCUE_USER));
    expect(drop.status).toBe(503);
  });
});

describe('AI 配额与管理员豁免', () => {
  // 独立 userId：consumeQuota 是模块级内存计数，与 TEST_USER_ID=1 的既有用例互不污染
  const QUOTA_USER = 99;
  const savedPublishLimit = env.ai.publishDailyLimit;

  afterAll(() => {
    env.ai.publishDailyLimit = savedPublishLimit;
    env.adminUserIds = [];
  });

  it('非管理员超发布整理日配额 → 400 已用完，提示按原文发布', async () => {
    env.ai.publishDailyLimit = 1;
    env.adminUserIds = [];
    mockChatContent('{"genre":"review","blocks":[{"type":"insight","value":"续航实测 8.4 小时"}]}');
    const body = { content: '这三周我每天记录亮屏时间，平均 8.4 小时。', genre: 'review', zone: 'insight' };
    const first = await req('POST', '/v1/ai/structure-draft', body, authHeader(QUOTA_USER));
    expect(first.status).toBe(200);
    const second = await req('POST', '/v1/ai/structure-draft', body, authHeader(QUOTA_USER));
    expect(second.status).toBe(400);
    expect(second.json.message).toContain('已用完');
    expect(second.json.message).toContain('按原文发布');
  });

  it('管理员（ADMIN_USER_IDS）豁免日配额：同账号连续调用不受日上限限制', async () => {
    env.ai.publishDailyLimit = 1;
    env.adminUserIds = [QUOTA_USER];
    const body = { content: '这三周我每天记录亮屏时间，平均 8.4 小时。', genre: 'review', zone: 'insight' };
    for (let i = 0; i < 3; i++) {
      mockChatContent('{"genre":"review","blocks":[{"type":"insight","value":"续航表现稳定"}]}');
      const res = await req('POST', '/v1/ai/structure-draft', body, authHeader(QUOTA_USER));
      expect(res.status).toBe(200);
    }
  });
});

describe('AI 额度分账（publish / assist 互不影响）', () => {
  const savedDailyLimit = env.ai.dailyLimit;
  const savedPublishLimit = env.ai.publishDailyLimit;
  const BODY = '这三周我每天记录这台手机的亮屏时间，平均 8.4 小时。';

  afterAll(() => {
    env.ai.dailyLimit = savedDailyLimit;
    env.ai.publishDailyLimit = savedPublishLimit;
    env.adminUserIds = [];
  });

  it('发布整理额度耗尽，辅助创作额度仍可用', async () => {
    const user = 96;
    env.adminUserIds = [];
    env.ai.publishDailyLimit = 1;
    env.ai.dailyLimit = 5;
    mockChatContent('{"genre":"review","blocks":[{"type":"insight","value":"续航实测 8.4 小时"}]}');
    const body = { content: BODY, zone: 'insight' };
    expect((await req('POST', '/v1/ai/structure-draft', body, authHeader(user))).status).toBe(200);
    const over = await req('POST', '/v1/ai/structure-draft', body, authHeader(user));
    expect(over.status).toBe(400);
    expect(over.json.message).toContain('AI 发布整理次数已用完');

    mockPrisma.tag.findMany.mockResolvedValue([{ name: '数码选购' }]);
    mockChatContent('{"tags":["数码选购"]}');
    const assist = await req('POST', '/v1/ai/suggest-tags', { content: BODY }, authHeader(user));
    expect(assist.status).toBe(200);
    expect(assist.json.data.tags).toEqual(['数码选购']);
  });

  it('辅助创作额度耗尽，发布整理额度仍可用', async () => {
    const user = 95;
    env.adminUserIds = [];
    env.ai.dailyLimit = 1;
    env.ai.publishDailyLimit = 5;
    mockPrisma.tag.findMany.mockResolvedValue([{ name: '数码选购' }]);
    mockChatContent('{"tags":["数码选购"]}');
    expect((await req('POST', '/v1/ai/suggest-tags', { content: BODY }, authHeader(user))).status).toBe(200);
    const over = await req('POST', '/v1/ai/suggest-tags', { content: BODY }, authHeader(user));
    expect(over.status).toBe(400);
    expect(over.json.message).toContain('AI 次数已用完');

    mockChatContent('{"genre":"review","blocks":[{"type":"insight","value":"结论仍有效"}]}');
    const publish = await req('POST', '/v1/ai/structure-draft', { content: BODY, zone: 'insight' }, authHeader(user));
    expect(publish.status).toBe(200);
  });
});
