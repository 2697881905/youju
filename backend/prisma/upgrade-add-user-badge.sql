-- 给 User 表追加荣誉徽标字段（创始成员等，人工授予、客户端只读展示）。
-- 存量库升级前请先备份；新建库由 schema.prisma 自动包含该字段。
ALTER TABLE `User`
  ADD COLUMN `badge` VARCHAR(32) NULL;

-- 授予示例（按用户 ID）：
-- UPDATE `User` SET `badge` = '创始成员' WHERE `id` IN (1, 2, 3);
