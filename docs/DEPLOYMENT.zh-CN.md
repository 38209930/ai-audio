# AI Audio 部署文档

本文档说明如何把 OpenResty/Lua 云端 API 部署到阿里云 ECS。以下路径和证书名称为默认示例约定，部署前须按目标服务器与域名核对替换：

- 项目目录：`/home/ai-audio/api`
- API 容器监听：`127.0.0.1:8080`
- 对外 HTTPS：Nginx 反向代理到 `127.0.0.1:8080`
- SSL 证书示例：`/home/ssl/ccun.net.pem`（按实际域名替换）
- SSL 私钥示例：`/home/ssl/ccun.net.key`（按实际域名替换）
- Redis 推荐：ECS 本机 Redis，容器通过 Docker 网关访问 `172.17.0.1:6379`

## 1. 服务器准备

推荐系统：

```text
Ubuntu 22.04 LTS
```

安装基础组件：

```bash
sudo apt-get update
sudo apt-get install -y git docker.io docker-compose-plugin mysql-client redis-server redis-tools nginx curl ca-certificates
sudo systemctl enable --now docker nginx
```

安全组建议：

- 放行 `80/tcp` 和 `443/tcp`。
- SSH 端口只允许可信 IP。
- MySQL 和 Redis 不对公网开放。

## 2. 代码目录

首次部署：

```bash
sudo mkdir -p /home/ai-audio/api
sudo chown -R "$USER":"$USER" /home/ai-audio
git clone https://github.com/38209930/ai-audio.git /home/ai-audio/api
cd /home/ai-audio/api
```

更新代码：

```bash
cd /home/ai-audio/api
git pull
```

## 3. 环境变量

复制模板：

```bash
cp deploy/aliyun/env.example deploy/aliyun/.env
```

编辑：

```bash
vim deploy/aliyun/.env
```

必须配置：

```text
API_DOMAIN=<你的 API 域名>
HMAC_SECRET=<随机长密钥>
JWT_SECRET=<随机长密钥>
MYSQL_HOST=<MySQL 地址>
MYSQL_PORT=3306
MYSQL_DATABASE=ai_audio
MYSQL_USER=<MySQL 用户>
MYSQL_PASSWORD=<MySQL 密码>
REDIS_HOST=172.17.0.1
REDIS_PORT=6379
REDIS_PASSWORD=<Redis 密码>
REDIS_DB=0
SMS_DRY_RUN=false
```

短信未配置时，保留阿里云短信字段为空即可。此时手机号登录接口会返回 `SMS_NOT_CONFIGURED`，游客试用仍可用。

## 4. MySQL 初始化

创建数据库及**运行时应用账号**（最小权限，仅 DML）：

```sql
CREATE DATABASE ai_audio CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER 'ai_audio_api'@'%' IDENTIFIED BY 'replace-with-strong-password';
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_audio.* TO 'ai_audio_api'@'%';
FLUSH PRIVILEGES;
```

**注意迁移权限**：`001_base_schema.sql` 与 `004_guest_trials.sql` 包含 `CREATE TABLE`（DDL），仅具备 DML 权限的 `ai_audio_api` 无法执行建表迁移。首次初始化或新增表结构迁移时，请使用具备 `CREATE, ALTER, INDEX` 权限的运维/迁移账号执行（或临时使用管理员账号执行迁移，运行时 `.env` 仍保持使用最小权限的 `ai_audio_api`）：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/apply-migrations.sh
```

迁移包含（按顺序 `001`~`005`）：

- `001_base_schema.sql`：基础用户、验证码、设备、模型、版本表。
- `002_seed_model_catalog.sql`：模型清单初始种子数据。
- `003_seed_app_versions.sql`：版本种子数据。
- `004_guest_trials.sql`：游客 30 天试用表。
- `005_align_model_catalog.sql`：对齐 `medium` 文件要求并补齐 `small` 模型记录。

## 5. Redis 配置

推荐使用 ECS 本机 Redis，不对公网开放。

编辑 `/etc/redis/redis.conf`：

```text
bind 127.0.0.1 ::1 172.17.0.1
protected-mode yes
requirepass <REDIS_PASSWORD>
```

重启：

```bash
sudo systemctl enable --now redis-server
sudo systemctl restart redis-server
```

验证：

```bash
redis-cli -h 172.17.0.1 -p 6379 -a "$REDIS_PASSWORD" ping
```

应返回：

```text
PONG
```

如果使用阿里云托管 Redis，需要确认 ECS 主机和 Docker 容器都能连接该 Redis 地址。

## 6. 启动 API

```bash
cd /home/ai-audio/api
bash deploy/aliyun/restart-api.sh
```

该脚本会：

- 构建 OpenResty 镜像并启动 `ai-audio-openresty` 容器。
- 调用 `render-nginx-conf.sh`，使用 `sudo` 覆写 `/etc/nginx/conf.d/ai-audio-api.conf` 并重载宿主 Nginx（执行前确认已有配置无需保留定制改动）。
- 默认执行只读本机 `/health` 检查并校验 `status=ok`（不会写入 MySQL/Redis，也不会因 `smoke-device` 30 天过期阻断重启）；仅在显式追加 `--with-smoke-test` 时才会运行写入型 `smoke-test.sh`。

手动查看状态：

```bash
cd /home/ai-audio/api/deploy/aliyun
docker compose -f docker-compose.aliyun.yml --env-file .env ps
docker logs --tail 100 ai-audio-openresty
```

## 7. HTTPS 和域名

模板默认引用以下示例证书路径，正式部署前请先编辑 `deploy/aliyun/nginx-https.example.conf` 替换为目标域名的实际证书，并按合规要求核查宿主 Nginx 的 `access_log` 配置（容器内 OpenResty 已采用不打印原 IP 的脱敏访问日志，但宿主 Nginx 默认仍会记录客户端 IP）：

```text
/home/ssl/ccun.net.pem
/home/ssl/ccun.net.key
```

渲染 Nginx：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/render-nginx-conf.sh
```

验证 Nginx：

```bash
sudo nginx -t
sudo systemctl reload nginx
```

DNS 必须添加 A 记录：

```text
<API_DOMAIN> -> ECS 公网 IP
```

如果 DNS 尚未生效，可以在 ECS 上临时验证 HTTPS：

```bash
curl -k -fsS --resolve <API_DOMAIN>:443:127.0.0.1 https://<API_DOMAIN>/health
```

## 8. 验收测试

以下 smoke test 不只是只读检查：它使用 `SMOKE_DEVICE_ID`（默认 `smoke-device`）发起游客登录，可能新增或更新 MySQL 记录，并创建验证码和限流等 Redis 状态。执行前请确认目标环境及写入范围已获授权；只需检查存活和依赖状态时可单独请求 `/health`。若默认 `smoke-device` 30 天试用已过期，可通过 `SMOKE_DEVICE_ID=<临时ID>` 覆盖。

本机容器 API：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

应检查：

- `/health` 返回 `status=ok`。
- MySQL 为 `ok`。
- Redis 为 `ok`。
- `/v1/models/catalog` 使用 MySQL 数据源。
- `/v1/versions/check` 使用 MySQL 数据源。
- `/v1/auth/guest/login` 返回游客 token。
- `/v1/captcha/challenge` 返回 base64 SVG 验证码。

公网验证：

```bash
curl -fsS https://<API_DOMAIN>/health
```

如果公网失败但 `--resolve` 成功，优先检查 DNS 解析。

## 9. 常见故障

### Docker 构建卡住

优先使用当前 `openresty/openresty:jammy` 镜像。旧 Alpine 构建可能在 ECS 网络下卡住 `apk add`。

### 容器启动后立刻退出

查看日志：

```bash
docker logs --tail 100 ai-audio-openresty
```

常见原因：

- 把代码目录挂载到了 `/usr/local/openresty/nginx`，覆盖了镜像自带 OpenResty。
- Nginx 临时目录或日志目录指向只读挂载路径。

当前正确挂载路径：

```text
/opt/ai-audio-api
```

### MySQL 正常但 Redis unavailable

检查 ECS 本机：

```bash
redis-cli -h 172.17.0.1 -p 6379 -a "$REDIS_PASSWORD" ping
```

检查容器配置：

```bash
docker inspect ai-audio-openresty --format '{{range .Config.Env}}{{println .}}{{end}}' | grep REDIS
```

### HTTPS 本机正常但公网不通

在 ECS 上：

```bash
curl -k -fsS --resolve <API_DOMAIN>:443:127.0.0.1 https://<API_DOMAIN>/health
```

如果成功，说明 Nginx 和证书可用，问题通常是 DNS A 记录未配置或未生效。

## 10. 维护命令

重启 API：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/restart-api.sh
```

只重启容器：

```bash
cd /home/ai-audio/api/deploy/aliyun
docker compose -f docker-compose.aliyun.yml --env-file .env restart openresty
```

查看日志：

```bash
docker logs -f ai-audio-openresty
```

更新代码并部署：

```bash
cd /home/ai-audio/api
git pull
bash deploy/aliyun/apply-migrations.sh
bash deploy/aliyun/restart-api.sh
```
