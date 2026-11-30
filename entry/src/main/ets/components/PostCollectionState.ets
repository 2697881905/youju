import { EmptyState } from '../design/components/EmptyState';
import { ColorTokens } from '../design/tokens/color';
import { IconTokens } from '../design/tokens/icon';
import { SpaceTokens } from '../design/tokens/space';
import { TypeTokens } from '../design/tokens/type';

// 列表容器只在加载或没有内容时使用；实际滚动布局由各页面保留，避免统一组件改变瀑布流/网格行为。
@Component
export struct PostCollectionState {
  @Prop loading: boolean = false;
  @Prop error: string = '';
  @Prop emptyTitle: string = '';
  // 空态副文案（可覆盖）。默认『内容出现后会显示在这里』是通用口径；各分段可传贴切文案
  //（如「我发布」分段传『发布帖子后会显示在这里』），不影响未传参的调用方（UserProfileView 等）。
  @Prop emptyMessage: string = '';
  // 空态主动作（可空）：给空态一个明确去处（如「我发布」空 → 去发布），错误路径仍固定「重试」。
  @Prop emptyActionLabel: string = '';
  onEmptyAction: () => void = (): void => {};
  onRetry: () => void = (): void => {};

  build() {
    Column() {
      if (this.loading) {
        LoadingProgress().width(IconTokens.empty).height(IconTokens.empty)
        Text('加载中…')
          .fontSize(TypeTokens.callout.size).fontFamily(TypeTokens.fontFamily)
          .fontWeight(TypeTokens.callout.weight)
          .lineHeight(TypeTokens.callout.lineHeight)
          .letterSpacing(TypeTokens.callout.tracking)
          .fontColor(ColorTokens.secondary)
          .margin({ top: SpaceTokens.md })
      } else {
        EmptyState({
          title: this.error.length > 0 ? '加载失败' : this.emptyTitle,
          message: this.error.length > 0 ? this.error
            : (this.emptyMessage.length > 0 ? this.emptyMessage : '内容出现后会显示在这里'),
          actionLabel: this.error.length > 0 ? '重试' : this.emptyActionLabel,
          onAction: (): void => {
            if (this.error.length > 0) {
              this.onRetry();
            } else {
              this.onEmptyAction();
            }
          },
        })
      }
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}
