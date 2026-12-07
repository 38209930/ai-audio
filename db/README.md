# 数据库迁移

`db/migrations/` 包含云端 API 使用的 MySQL 迁移。迁移会修改目标数据库；执行前确认环境、连接、权限、备份和写入授权。

## 迁移顺序

1. `001_base_schema.sql`：基础表结构。
2. `002_seed_model_catalog.sql`：模型目录初始种子数据。
3. `003_seed_app_versions.sql`：版本信息种子数据。
4. `004_guest_trials.sql`：游客试用表。
5. `005_align_model_catalog.sql`：对齐 `faster-whisper-medium` 文件清单并补齐 `faster-whisper-small`。

阿里云部署脚本 `deploy/aliyun/apply-migrations.sh` 按此顺序执行，通过 `MYSQL_PWD` 传递密码并从人工准备的 `deploy/aliyun/.env` 读取目标连接（首次或含 DDL 的迁移需要具备建表/改表权限的数据库账号）。具体准备和操作见[部署文档](../docs/DEPLOYMENT.zh-CN.md#4-mysql-初始化)；不要将环境文件或凭据提交到仓库。

新增迁移应使用新编号。已在目标环境执行过的迁移不要直接改写；执行前核对迁移内容和目标环境状态。

## 数据边界

服务端使用哈希和掩码字段处理部分身份信息；日志及代理层仍需单独核查。本地视频、音频、字幕和生成文档不由本地转写流程写入该数据库。
