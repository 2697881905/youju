// AI 优化预览的跨页会话（单一出处）：发布页生成新旧对照后写入，预览路由页读取；
// 预览页点「应用所选」把结果写回，发布页 onPageShow 一次性取走。
// 走 store 而不是路由参数：标题 + 正文可能上千字，pushUrl 参数不适合承载整份稿件。
export interface AiPolishPreviewDraft {
  oldTitle: string;
  newTitle: string;
  oldContent: string;
  newContent: string;
}

export interface AiPolishApplied {
  applyTitle: boolean;
  applyContent: boolean;
  newTitle: string;
  newContent: string;
}

class AiPolishPreviewStoreImpl {
  private draft: AiPolishPreviewDraft | null = null;
  private applied: AiPolishApplied | null = null;

  open(oldTitle: string, newTitle: string, oldContent: string, newContent: string): void {
    this.draft = {
      oldTitle: oldTitle,
      newTitle: newTitle,
      oldContent: oldContent,
      newContent: newContent,
    };
    this.applied = null;
  }

  getDraft(): AiPolishPreviewDraft | null {
    return this.draft;
  }

  // 分项采纳：只记录作者勾选的部分，回填时按勾选落到发布页输入框
  apply(applyTitle: boolean, applyContent: boolean): void {
    const draft: AiPolishPreviewDraft | null = this.draft;
    if (draft === null) {
      return;
    }
    this.applied = {
      applyTitle: applyTitle,
      applyContent: applyContent,
      newTitle: draft.newTitle,
      newContent: draft.newContent,
    };
  }

  // 一次性取走：发布页消费后清空，避免下次 onPageShow 误回填上一次的结果
  takeApplied(): AiPolishApplied | null {
    const applied: AiPolishApplied | null = this.applied;
    this.applied = null;
    return applied;
  }

  clear(): void {
    this.draft = null;
    this.applied = null;
  }
}

export const aiPolishPreviewStore: AiPolishPreviewStoreImpl = new AiPolishPreviewStoreImpl();