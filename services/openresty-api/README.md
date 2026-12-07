# OpenResty 云端 API 服务

面向商业桌面端演进的 OpenResty/Lua 云端 API 服务。当前 Windows 便携客户端的本地转写流程不依赖本服务；接口细节见[云端 API 契约](../../docs/product/API_CONTRACT.md)。

## 本地启动

安装 OpenResty 后，在仓库根目录运行：

```bash
openresty -p services/openresty-api -c conf/nginx.conf
```

停止：

```bash
openresty -p services/openresty-api -c conf/nginx.conf -s stop
```

## 路由清单

- `GET /health`：服务与 MySQL/Redis 依赖健康检查（依赖异常时仍返回 HTTP 200，需检查 `data.status`）。
- `POST /v1/captcha/challenge`：生成 PNG 图形点选验证码挑战。
- `POST /v1/captcha/verify`：校验点击坐标并签发一次性 `captchaToken`。
- `POST /v1/auth/sms/send`：发送登录短信验证码（需先完成图形验证码校验）。
- `POST /v1/auth/sms/login`：手机号短信验证码登录。
- `POST /v1/auth/guest/login`：按 `deviceId` 开启或恢复 30 天游客试用。
- `POST /v1/auth/refresh`：**预留路由**，当前固定返回 HTTP `501` 与 `NOT_IMPLEMENTED`。
- `GET /v1/auth/session`：校验 Bearer Token 并返回当前会话（仅接受 `guest` 或 `access` 类型 token，拒绝 `refreshToken`）。
- `GET /v1/models/catalog`：返回 MySQL 模型目录，数据库不可用时回退内置备用清单。
- `POST /v1/devices/report`：上报客户端设备信息。
- `GET /v1/versions/check`：返回最新版本记录与更新说明。

处理器使用 Redis 保存验证码与限流状态，使用 MySQL 保存用户、短信记录、设备、模型目录、版本与游客试用数据。`SMS_DRY_RUN` 在服务代码中**默认关闭（`false`）**，未配置阿里云短信凭据时 `/v1/auth/sms/send` 返回 `SMS_NOT_CONFIGURED`；仅本地开发编排 `docker-compose.dev.yml` 会显式设置 `SMS_DRY_RUN=true` 供封闭测试使用。

## Docker 本地开发栈

服务 `Dockerfile` 内置以下 Lua 依赖：

- `lua-resty-redis`
- `lua-resty-mysql`
- `lua-resty-http`
- `lua-resty-openssl`

在仓库根目录启动完整本地栈：

```bash
docker compose -f docker-compose.dev.yml up -d --build
```

冒烟测试（注意：会向 MySQL 写入游客记录并在 Redis 写入验证码与限流状态，仅在已授权的测试环境运行）：

```bash
bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

## 关键环境变量

阿里云 ECS 部署请复制 `deploy/aliyun/env.example` 为 `deploy/aliyun/.env` 后按实际环境填写，严禁提交 `.env`。

- `MYSQL_*`：RDS 或自建 MySQL 连接参数。
- `TRUSTED_PROXY_IPS`：以逗号分隔的直接反代对端 IP。留空时使用 TCP 对端地址，配置后仅从匹配对端读取反代覆盖写入的 `X-Real-IP`。
- `REDIS_*`：Redis 连接参数。
- `HMAC_SECRET`：手机号、IP、验证码哈希签名密钥。
- `JWT_SECRET`：登录会话 JWT 签名密钥。
- `SMS_DRY_RUN`：默认 `false`；仅封闭测试环境可设为 `true`（会返回 `devCode`，不得用于公网）。
- `ALIYUN_SMS_*`：阿里云短信凭据、签名与模板编码。

## 隐私与日志说明

- 数据库中手机号与 IP 以 `*_hash`（HMAC）和 `*_mask` 掩码字段存储。
- `conf/nginx.conf` 已使用脱敏格式 `privacy_minimal` 输出访问日志，不打印原始客户端 IP 和查询串；若前方部署了宿主 Nginx 或云负载均衡，仍需单独核查其访问日志配置。
- `lua/lib/request.lua` 仅在直连来源属于本机或私网反代时解析 `X-Real-IP` / `X-Forwarded-For`，避免外网客户端直接伪造请求头绕过 IP 限流。
- 日志与测试记录中严禁写入明文手机号、短信验证码、token 或密钥。
