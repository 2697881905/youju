-- avatarFrame 佩戴字段：用户自选头像框（'orbital'=创始动效框）
-- badge 仅作资格凭据（服务端授予），佩戴与否由本字段表达
ALTER TABLE `User` ADD COLUMN `avatarFrame` VARCHAR(32) NULL;

-- 存量迁移：已授予徽标的用户自动佩戴创始动效框
UPDATE `User` SET `avatarFrame` = 'orbital' WHERE `badge` IS NOT NULL AND `avatarFrame` IS NULL;
