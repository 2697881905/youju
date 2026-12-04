import { Genre, StructuredBlock, StructuredDocument } from '../models/types';
import { createStructuredBlock, emptyStructuredDocument } from './structuredDocument';

export interface StructuredTemplateMeta {
  key: string;
  title: string;
  description: string;
  genres: Genre[];
}

const SKELETON_GENRES: Genre[] = ['review', 'pitfall', 'tutorial', 'debate'];

// 每个体裁一条签名骨架，排在最前；「一句结论」是四个体裁共用的兜底起步。
// 骨架的作用不是给空壳，而是把这个体裁该有的表达顺序摆好、标题填好、数值类型选好，
// 让作者改词而不是搭架子——选完体裁就该看出「这是一篇测评 / 这是一篇教程」。
export const STRUCTURED_TEMPLATES: StructuredTemplateMeta[] = [
  { key: 'review_score', title: '实测速览', description: '结论 + 优缺点 + 适合谁', genres: ['review'] },
  { key: 'review_deep', title: '深度实测', description: '实测表现 + 亮点顾虑 + 值不值', genres: ['review'] },
  { key: 'review_scene', title: '多场景体验', description: '适用场景 + 最亮眼的一点', genres: ['review'] },
  { key: 'pitfall_case', title: '踩坑复盘', description: '坑是什么 + 怎么识别 + 正确做法', genres: ['pitfall'] },
  { key: 'pitfall_check', title: '避坑自查', description: '自查清单 + 中招补救', genres: ['pitfall'] },
  { key: 'tutorial_path', title: '上手路径', description: '准备清单 + 分步操作 + 关键提醒', genres: ['tutorial'] },
  { key: 'tutorial_quick', title: '快速上手', description: '三步搞定 + 避坑提醒', genres: ['tutorial'] },
  { key: 'debate_side', title: '正反对照', description: '双方论点 + 我的立场', genres: ['debate'] },
  { key: 'debate_open', title: '抛出话题', description: '争议在哪 + 两种声音', genres: ['debate'] },
  { key: 'insight', title: '一句结论', description: '先把最重要的判断放大', genres: SKELETON_GENRES },
];

export function structuredTemplatesForGenre(genre?: Genre): StructuredTemplateMeta[] {
  const result: StructuredTemplateMeta[] = [];
  for (const template of STRUCTURED_TEMPLATES) {
    if (genre === undefined || template.genres.indexOf(genre) >= 0) {
      result.push(template);
    }
  }
  return result;
}

function append(document: StructuredDocument, block: StructuredBlock): void {
  document.blocks.push(block);
  if (document.primaryBlockId.length === 0) {
    document.primaryBlockId = block.id;
  }
}

function block(type: 'metric' | 'insight' | 'list' | 'steps' | 'compare', title: string): StructuredBlock {
  const created: StructuredBlock = createStructuredBlock(type);
  created.title = title;
  return created;
}

export function structuredDocumentFromTemplate(key: string): StructuredDocument {
  const document: StructuredDocument = emptyStructuredDocument();
  if (key === 'review_score') {
    append(document, block('insight', '一句话结论'));
    const pros: StructuredBlock = block('compare', '优点与缺点');
    pros.leftLabel = '优点';
    pros.rightLabel = '缺点';
    append(document, pros);
    append(document, block('list', '适合谁'));
    return document;
  }
  if (key === 'review_deep') {
    append(document, block('list', '实测表现'));
    const tradeoff: StructuredBlock = block('compare', '亮点与顾虑');
    tradeoff.leftLabel = '亮点';
    tradeoff.rightLabel = '顾虑';
    append(document, tradeoff);
    append(document, block('insight', '值不值得入手'));
    return document;
  }
  if (key === 'review_scene') {
    append(document, block('list', '适合的场景'));
    append(document, block('insight', '最亮眼的一点'));
    return document;
  }
  if (key === 'pitfall_check') {
    append(document, block('list', '下手前自查'));
    append(document, block('steps', '中招后的补救'));
    return document;
  }
  if (key === 'tutorial_quick') {
    append(document, block('steps', '三步搞定'));
    append(document, block('insight', '避坑提醒'));
    return document;
  }
  if (key === 'debate_open') {
    append(document, block('insight', '争议在哪'));
    const voices: StructuredBlock = block('compare', '两种声音');
    voices.leftLabel = '支持';
    voices.rightLabel = '质疑';
    append(document, voices);
    return document;
  }
  if (key === 'pitfall_case') {
    append(document, block('insight', '这个坑是什么'));
    append(document, block('list', '怎么认出这个坑'));
    append(document, block('steps', '正确做法'));
    return document;
  }
  if (key === 'tutorial_path') {
    append(document, block('steps', '跟着做'));
    append(document, block('list', '开始前准备'));
    append(document, block('insight', '关键提醒'));
    return document;
  }
  if (key === 'debate_side') {
    const sides: StructuredBlock = block('compare', '正反对照');
    sides.leftLabel = '正方';
    sides.rightLabel = '反方';
    append(document, sides);
    append(document, block('insight', '我的立场'));
    return document;
  }
  append(document, block('insight', '核心结论'));
  return document;
}
