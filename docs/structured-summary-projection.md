# 一份数据，五种表达：ArkUI 社区应用的结构化内容投影实践

> 项目：有据（com.youju.app），HarmonyOS NEXT 原生内容社区
> 技术栈：ArkTS / ArkUI，结构化内容协议 V2

## 一、要解决的问题

社区产品有个绕不开的矛盾：让用户自由写，信息流里全是没法快速判断的长文；强制模板，用户干脆不写了。

「有据」的定位是"记录判断"——一篇有价值的帖子，核心往往只是**一个数字**（这个价位我觉得值 8 分）、**一组对比**（A 方案比 B 方案省 4 小时）、或者**一份清单**（装修踩过的 7 个坑）。这些东西埋在正文第三段，信息流里就废了。

我们的做法是：**正文照旧自由写，结构化信息块单独存**。信息流不渲染整篇正文，而是把信息块投影成一张摘要卡。

这带来一个设计约束：同一份数据，在详情页要完整渲染，在信息流里要压缩成一眼能读懂的卡片，在对比视图里又要能横向比较。**如果为每个场景各存一份数据，一致性立刻失控**。

所以定了原则：**存储只有一份，展示形态靠投影派生**。

## 二、数据模型

```typescript
// entry/src/main/ets/models/types.ets（节选）
export interface StructuredDocument {
  schemaVersion: number;        // 协议版本，当前 2
  primaryBlockId: string;       // 主视觉块，信息流卡片以它为准
  theme: StructuredDocumentTheme;
  blocks: StructuredBlock[];
}
```

三个字段值得说：

**`schemaVersion`** 不是为了好看。旧帖子存的是扁平字段（`StructuredData`），新帖子存文档结构。投影函数第一件事就是判版本，低于 2 直接返回 null，让调用方回退到旧路径。没有这个字段，历史数据就只能靠字段猜测。

**`primaryBlockId`** 决定信息流卡片展示哪个块。用户写三个块，可能只有"对比"那块最值得当封面，让他自己指定。

**`blocks`** 是数组，元素是五类之一：

| 类型 | 语义 | 信息流里的压缩方式 |
|---|---|---|
| `metric` | 突出一个数字 | 值截断 18 字符，取前 2 条附注 |
| `compare` | 两个选项放同一视线 | 左值截断 24 字符，右值作副行 |
| `steps` | 可执行路径 | 直接显示「N 步」+ 前 2 步 |
| `list` | 并列要点 | 前 3 项用「·」串起来 |
| `insight` | 一句话结论 | 截断 60 字符 |

## 三、用体裁约束块类型

如果五种块随便加，用户会在"教程"里塞一堆对比表，信息流就乱了。所以按体裁给了白名单：

```typescript
// entry/src/main/ets/utils/structuredDocument.ets
export function structuredBlockTypesForGenre(genre?: Genre): StructuredBlockType[] {
  switch (genre) {
    case 'review':   return ['metric', 'insight', 'compare', 'list'];
    case 'pitfall':  return ['insight', 'steps', 'list'];
    case 'tutorial': return ['steps', 'list', 'insight'];
    case 'debate':   return ['compare', 'insight', 'metric'];
    default:         return [];   // 普通分享不做结构化
  }
}
```

这里踩过一个坑。最初 `review` 的白名单里没有 `compare`，理由很直觉：测评嘛，主要是打分（metric）和结论（insight）。但测评的签名骨架里就是"优缺点对比"，切到测评体裁时，如果已有一个 compare 块，它会被过滤掉——**用户看到的是自己刚写的内容凭空消失**。

代码里现在留着这条注释，就是提醒自己别再删：

```typescript
// 测评的体裁副标题就是「优缺点与推荐指数」，所以 compare 必须在允许列表里：
// 缺了它，签名骨架的优缺点块会在切体裁时被 filterStructuredDocumentForGenre 丢掉。
```

## 四、投影：一份数据，五种卡片

核心投影函数只有 80 行，但承担了信息流的表达质量：

```typescript
export function structuredSummaryFromDocument(
  document: StructuredDocument | null | undefined,
  genre?: string
): StructuredSummary | null
```

它做的事：找到主块 → 统计全篇证据条数 → 按块类型走不同分支，产出统一的 `StructuredSummary`：

```typescript
export interface StructuredSummary {
  mode: StructuredSummaryMode;   // metric | compare | steps | insight | list
  eyebrow: string;               // 角标：测评 / 避坑 / 教程 / 观点
  label: string;                 // 块标题
  primary: string;               // 卡片主视觉：大字
  secondary: string[];           // 副行
  helper: string;                // 辅助说明
  theme?: StructuredDocumentTheme;
  evidenceCount?: number;        // 全篇证据总数
}
```

信息流组件只认 `StructuredSummary`，不认 `StructuredDocument`。这样详情页改版、编辑器改版，都不会影响卡片渲染。

有个细节值得单独说：**角标统计的是全篇证据总数，不是主块自己的**。

```typescript
let totalEvidence: number = 0;
for (const item of document.blocks) {
  totalEvidence += evidenceOf(item).length;
}
```

一开始写成了 `evidenceOf(block).length`，结果用户给主块只挂了 1 条依据、另外两个块各挂 3 条，卡片角标显示「1 条依据」——比自己实际写的少，用户会觉得应用在丢数据。

## 五、三个真实踩过的坑

### 坑一：后端返回的是 null，不是 undefined

投影函数的第一道闸门：

```typescript
if (document === undefined || document === null || document.schemaVersion < 2) {
  return null;
}
```

三种判断缺一不可。原因是 JSON 序列化：后端把缺失字段写成 `null` 而不是省略。只判 `undefined`，`document.schemaVersion` 那一句立刻抛 `Cannot read property schemaVersion of null`。

而且这个错误只在**没写过结构化内容的旧帖子**上出现——开发者自己测试时发的都是新帖，最容易漏。

### 坑二：切体裁会让主块悬空

白名单过滤之后，`primaryBlockId` 指向的块可能已经被删了：

```typescript
next.blocks = next.blocks.filter(
  (block: StructuredBlock): boolean => allowed.indexOf(block.type) >= 0
);
// primaryBlockId 可能指向一个已被过滤掉的块
let primaryExists: boolean = false;
for (const block of next.blocks) {
  if (block.id === next.primaryBlockId) { primaryExists = true; break; }
}
if (!primaryExists) {
  next.primaryBlockId = next.blocks.length > 0 ? next.blocks[0].id : '';
}
```

不修这一步，信息流卡片的 `primaryBlockOf()` 会走到兜底分支（取第一个有内容的块），看着"好像还能用"，但用户指定的主块已经失效，下次编辑时高亮状态也会错乱。**这种"看起来正常"的 bug 最难查**。

### 坑三：前后端常量各写各的

证据链有三个上限：每块最多 6 条、备注 60 字、来源 200 字。前端和后端各有一份定义：

```typescript
// entry/src/main/ets/utils/structuredDocument.ets
// 证据链上限与长度口径，必须与后端 backend/src/utils/structuredDocument.ts 保持一致：
// 前端放过的提交若被后端按「超长」拒绝，用户在发布最后一步才会看见错误，代价极高。
export const MAX_EVIDENCE_PER_BLOCK: number = 6;
export const MAX_EVIDENCE_NOTE: number = 60;
export const MAX_EVIDENCE_SOURCE_REF: number = 200;
```

不改成一个共享常量包，是因为前后端是独立构建的，跨仓库引用会引入构建耦合。代价就是必须靠注释和 code review 守住。

这里的判断是：**宁可写死两份加醒目注释，也不为了 DRY 把前端绑到后端的构建产物上**。在这个规模下，注释 + 测试比抽象更可靠。

## 六、小结

这套设计跑下来，我认为值得复用的只有两点：

**一是把"存储"和"展示"解耦成投影关系。** 一份 `StructuredDocument` 派生出详情页渲染、信息流摘要、对比视图三种形态，任何一侧改版都不动另一侧。

**二是给数据结构加上显式的版本号和主键。** `schemaVersion` 让历史数据有明确的回退路径，`primaryBlockId` 让"展示什么"成为用户可表达的信息，而不是代码里写死的遍历顺序。

至于 ArkUI 层面的实现——瀑布流、跨帖转场、手势这些，社区里已经有足够多文章了。真正花时间的是上面这三类"数据契约"问题，它们不炫技，但每一个都能让用户丢掉自己写的东西。

---

*项目地址：华为应用市场搜索「有据」。协议实现见 `entry/src/main/ets/utils/structuredDocument.ets` 与 `structuredBlocks.ets`。*
