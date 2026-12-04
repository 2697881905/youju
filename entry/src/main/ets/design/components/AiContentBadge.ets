import { ColorTokens } from '../tokens/color';
import { SpaceTokens } from '../tokens/space';
import { TypeTokens } from '../tokens/type';

// AI 生成内容显式标识（合规：《人工智能生成合成内容标识办法》，AGC「AI 生成合成内容
// 标识材料」截图素材）。挂在 AI 输出内容的展示位置：AI 润色预览（AiPolishPreviewSheet）、
// AI 拆块审稿层（StructuredReviewSheet 的非 previewOnly 态）。纯预览模式（previewOnly，
// 零 AI 参与）不挂——标识语义只在 AI 参与生成时成立。
@Component
export struct AiContentBadge {
  build() {
    Row({ space: SpaceTokens.xs }) {
      Text('AI')
        .fontSize(10)
        .fontWeight(FontWeight.Bold)
        .fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.onBrand)
        .padding({ left: 4, right: 4, top: 1, bottom: 1 })
        .backgroundColor(ColorTokens.brand)
        .borderRadius(3)
      Text('内容由 AI 生成')
        .fontSize(12).fontFamily(TypeTokens.fontFamily)
        .fontColor(ColorTokens.secondary)
    }
    .alignItems(VerticalAlign.Center)
    .margin({ bottom: SpaceTokens.xs })
  }
}