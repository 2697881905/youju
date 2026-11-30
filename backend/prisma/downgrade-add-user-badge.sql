-- 回滚 User.badge 荣誉徽标字段。
ALTER TABLE `User`
  DROP COLUMN `badge`;
