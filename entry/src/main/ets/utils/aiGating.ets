// AI 功能合规下架开关（2026-12-03，AGC 问题 1「算法备案」打回的上架路径）：
// 生成式 AI 服务须先完成互联网信息服务算法备案（个人服务提供者备案办理中，周期约 30 个工作日）。
// 备案期间 AI 入口前端整体下线（发布页 Ai 润色 chip 隐藏、发布流跳过 AI 拆块直接手动起步、
// 轻确认跳过），后端接口与全部 AI 组件保留——备案编号下来后本常量改回 false 重出包即恢复
// （AI 显式标识 AiContentBadge 已在包内，恢复即合规闭环）。
// 消费点：TextPublishPage / PhotoPublishPage / VideoPublishPage（chip + 轻确认 + aiStatus 调用）、
// PublishReviewPage（aiAssistEnabled 请求跳过）、StructuredReviewSheet（AiContentBadge 挂载条件）。
export const AI_FEATURE_HIDDEN: boolean = true;