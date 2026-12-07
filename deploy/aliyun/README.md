# 阿里云 ECS 部署手册

本目录包含 AI Audio 云端 API 在阿里云 ECS 上部署所需的脚本和模板。完整说明见：

```text
docs/DEPLOYMENT.zh-CN.md
```

## 部署约定（示例）

以下路径和证书文件名为默认模板约定，部署到新环境前请按实际服务器和域名核对并替换：

- 项目目录：`/home/ai-audio/api`
- API 容器：`ai-audio-openresty`
- 容器监听：`127.0.0.1:8080`
- HTTPS 入口：ECS Nginx
- SSL 证书示例：`/home/ssl/ccun.net.pem`（须替换为目标域名证书路径）
- SSL 私钥示例：`/home/ssl/ccun.net.key`（须替换为目标域名私钥路径）
- 推荐 Redis：ECS 本机 Redis，`REDIS_HOST=172.17.0.1`

## 文件说明

```text
env.example                 环境变量模板，复制为 .env 后填写
docker-compose.aliyun.yml   OpenResty API 容器编排
nginx-https.example.conf    Nginx HTTPS 反代模板（需替换证书路径并核查宿主访问日志）
apply-migrations.sh         按顺序执行 001~005 MySQL migrations（需 DDL 权限账号）
render-nginx-conf.sh        使用 sudo 覆写 /etc/nginx/conf.d/ai-audio-api.conf 并 reload Nginx
restart-api.sh              构建、重启 API、渲染 Nginx 配置，并默认执行只读 /health 检查（加 --with-smoke-test 才运行冒烟测试）
smoke-test.sh               写入型 API 冒烟测试（会写入 MySQL guest_trials 和 Redis 状态）
```

`.env` 包含密钥和服务器信息，已被 `.gitignore` 忽略，禁止提交。

重启及冒烟脚本需要宿主机有 `python3`。重启脚本等待 `/health` 的 `data.status` 为 `ok`，依赖降级时会在预算内继续检查。冒烟脚本只记录游客登录和验证码图像检查结果。

迁移可从其进程环境成对接收 `MYSQL_MIGRATION_USER` 和 `MYSQL_MIGRATION_PASSWORD`。使用会话内安全注入，迁移凭据不要放进 Compose 的 `.env`。两项都未设置时，脚本使用现有 `MYSQL_USER` 和 `MYSQL_PASSWORD`。

## 快速部署

```bash
sudo mkdir -p /home/ai-audio/api
sudo chown -R "$USER":"$USER" /home/ai-audio
git clone https://github.com/38209930/ai-audio.git /home/ai-audio/api
cd /home/ai-audio/api
cp deploy/aliyun/env.example deploy/aliyun/.env
vim deploy/aliyun/.env
bash deploy/aliyun/apply-migrations.sh
bash deploy/aliyun/restart-api.sh
```

## Redis 推荐配置

ECS 本机 Redis 推荐绑定：

```text
bind 127.0.0.1 ::1 172.17.0.1
protected-mode yes
requirepass <REDIS_PASSWORD>
```

`.env` 中配置：

```text
REDIS_HOST=172.17.0.1
REDIS_PORT=6379
```

## HTTPS

`.env` 中设置：

```text
API_DOMAIN=<你的 API 域名>
```

容器如果经宿主 Nginx 公网反代，按目标拓扑设置 `TRUSTED_PROXY_IPS` 为容器看到的直接反代对端 IP。模板覆盖传入的 `X-Real-IP`、清除 `X-Forwarded-For`，并为 HTTP 和 HTTPS 启用省略客户端 IP 和查询串的访问日志。核查该地址仅供选定反代使用，并核查宿主生效的访问日志配置。

渲染 Nginx：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/render-nginx-conf.sh
```

公网 DNS 需要添加：

```text
<API_DOMAIN> -> ECS 公网 IP
```

如果 DNS 尚未生效，可以在 ECS 上验证：

```bash
curl -k -fsS --resolve <API_DOMAIN>:443:127.0.0.1 https://<API_DOMAIN>/health
```

## 验收

只读健康检查：

```bash
curl -fsS http://127.0.0.1:8080/health
```

如需完整冒烟测试（**注意**：会向 MySQL `guest_trials` 写入 `SMOKE_DEVICE_ID` 记录并向 Redis 写入验证码/限流状态，执行前请确认已获授权）：

```bash
cd /home/ai-audio/api
bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

如默认 `smoke-device` 的 30 天试用已过期，可通过环境变量指定其他测试设备 ID：

```bash
SMOKE_DEVICE_ID=smoke-device-2 bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

验收通过时应满足：

- `/health` 返回 `status=ok`
- MySQL 为 `ok`
- Redis 为 `ok`
- 游客登录返回 30 天试用 token
- 验证码 challenge 返回 base64 PNG

## 短信登录

短信资料未配置时：

```text
SMS_DRY_RUN=false
ALIYUN_SMS_ACCESS_KEY_ID=
ALIYUN_SMS_ACCESS_KEY_SECRET=
ALIYUN_SMS_SIGN_NAME=
ALIYUN_SMS_TEMPLATE_CODE=
```

此时 `/v1/auth/sms/send` 返回 `SMS_NOT_CONFIGURED`，不影响游客试用。

仅闭环测试时可设置：

```text
SMS_DRY_RUN=true
```

该模式会返回 `devCode`，不得用于公网测试。

## 维护

更新并重启（注意：`restart-api.sh` 会通过 `render-nginx-conf.sh` 覆写宿主 Nginx 配置并重载 Nginx；默认仅执行只读 `/health` 校验，如需附带写入型冒烟测试请显式追加 `--with-smoke-test`）：

```bash
cd /home/ai-audio/api
git pull
bash deploy/aliyun/apply-migrations.sh
bash deploy/aliyun/restart-api.sh
```

查看日志：

```bash
docker logs -f ai-audio-openresty
```

容器状态：

```bash
cd /home/ai-audio/api/deploy/aliyun
docker compose -f docker-compose.aliyun.yml --env-file .env ps
```
