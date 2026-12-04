import { StructuredBlockType } from '../models/types';

// 自定义信息块常用格式：{块名, 形态}。作者在审稿层把常用块「存为常用格式」后，
// 加号 Menu 里一键复用（按格式加块并预置块名），不再每次手起块名。
// 本机持久化走 PersistentStorage + AppStorage JSON 字符串（postDraftStore 同款先例）。
export interface CustomBlockFormat {
  name: string;
  type: StructuredBlockType;
}

const CUSTOM_BLOCK_FORMATS_KEY: string = 'customBlockFormats';
const MAX_CUSTOM_BLOCK_FORMATS: number = 12;

PersistentStorage.persistProp(CUSTOM_BLOCK_FORMATS_KEY, '[]');

function isKnownBlockType(value: string): boolean {
  return value === 'metric' || value === 'insight' || value === 'list'
    || value === 'steps' || value === 'compare';
}

function parseFormats(raw: string): CustomBlockFormat[] {
  const out: CustomBlockFormat[] = [];
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    const candidates: Object[] = Array.isArray(parsed) ? parsed as Object[] : [];
    for (const item of candidates) {
      const fmt: CustomBlockFormat = item as CustomBlockFormat;
      if (typeof fmt.name === 'string' && fmt.name.length > 0 && typeof fmt.type === 'string'
        && isKnownBlockType(fmt.type)) {
        out.push({ name: fmt.name, type: fmt.type });
      }
    }
  } catch (_) {
    // 损坏数据按空处理，不阻断加块
  }
  return out;
}

export function loadCustomBlockFormats(): CustomBlockFormat[] {
  const raw: string | undefined = AppStorage.get<string>(CUSTOM_BLOCK_FORMATS_KEY);
  return parseFormats(raw ?? '[]');
}

function persist(list: CustomBlockFormat[]): void {
  AppStorage.setOrCreate<string>(CUSTOM_BLOCK_FORMATS_KEY, JSON.stringify(list));
}

// 保存常用格式：同名同形态去重（重复保存 = 置顶），上限 12 条（最新优先，超限挤掉最旧）。
export function saveCustomBlockFormat(name: string, type: StructuredBlockType): void {
  const trimmed: string = name.trim();
  if (trimmed.length === 0) {
    return;
  }
  const list: CustomBlockFormat[] = loadCustomBlockFormats().filter(
    (fmt: CustomBlockFormat): boolean => !(fmt.name === trimmed && fmt.type === type));
  list.unshift({ name: trimmed, type: type });
  while (list.length > MAX_CUSTOM_BLOCK_FORMATS) {
    list.pop();
  }
  persist(list);
}

export function removeCustomBlockFormat(index: number): void {
  const list: CustomBlockFormat[] = loadCustomBlockFormats();
  if (index < 0 || index >= list.length) {
    return;
  }
  list.splice(index, 1);
  persist(list);
}
