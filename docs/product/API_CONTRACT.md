# 云端 API 契约

本文记录仓库中 OpenResty 服务的当前接口。Windows 便携客户端的本地转写不依赖这些接口；计划中的客户端接入见[架构文档](ARCHITECTURE.md)。

接口返回 JSON，成功响应的外层结构为：

```json
{
  "ok": true,
  "data": {},
  "error": null,
  "requestId": "req_xxx"
}
```

失败响应的外层结构为：

```json
{
  "ok": false,
  "data": null,
  "error": {
    "code": "RATE_LIMITED",
    "message": "Too many requests"
  },
  "requestId": "req_xxx"
}
```

下文的“响应 `data` 示例”只展示外层的 `data` 内容；`expiresIn` 等数值是示例，可能受配置影响。接口列表使用预期的 HTTP 方法描述；使用时应按接口和部署配置核对行为。

## GET /health

返回服务及 MySQL、Redis 依赖状态。依赖异常时 `data.status` 为 `degraded`，不能仅凭 HTTP 成功判断依赖就绪。

## POST /v1/auth/guest/login

按提交的设备 ID 开始或恢复 30 天游客试用；会写入或更新数据库。

请求：

```json
{
  "deviceId": "device_xxx",
  "osName": "Windows",
  "osVersion": "11",
  "appVersion": "0.1.0"
}
```

响应 `data` 示例：

```json
{
  "accessToken": "jwt_access",
  "expiresIn": 7200,
  "guest": {
    "id": "gst_xxx",
    "trialStartedAt": "2026-05-06 10:00:00",
    "trialExpiresAt": "2026-06-05 10:00:00",
    "remainingDays": 30
  }
}
```

试用过期返回 `GUEST_TRIAL_EXPIRED`。

## GET /v1/auth/session

需要 `Authorization: Bearer <accessToken>`。

游客响应 `data` 示例：

```json
{
  "type": "guest",
  "isGuest": true,
  "id": "gst_xxx",
  "trialStartedAt": "2026-05-06 10:00:00",
  "trialExpiresAt": "2026-06-05 10:00:00",
  "remainingDays": 30
}
```

用户响应 `data` 示例：

```json
{
  "type": "user",
  "isGuest": false,
  "id": "usr_xxx",
  "phoneMask": "138****8000"
}
```

## POST /v1/captcha/challenge

请求：

```json
{
  "phone": "13800138000",
  "deviceId": "device_xxx"
}
```

响应 `data` 示例：

```json
{
  "challengeId": "cap_xxx",
  "imageBase64": "data:image/svg+xml;base64,...",
  "prompt": "请按顺序点击：学 习 工 具",
  "expiresIn": 120
}
```

## POST /v1/captcha/verify

请求：

```json
{
  "challengeId": "cap_xxx",
  "clicks": [
    { "x": 123, "y": 88 },
    { "x": 210, "y": 90 },
    { "x": 264, "y": 70 },
    { "x": 318, "y": 92 }
  ]
}
```

响应 `data` 示例：

```json
{
  "captchaToken": "ct_xxx",
  "expiresIn": 300
}
```

## POST /v1/auth/sms/send

短信使用真实服务时需要配置阿里云短信；`SMS_DRY_RUN=false` 且缺少配置时返回 `SMS_NOT_CONFIGURED`。发送前必须先完成验证码验证。

请求：

```json
{
  "phone": "13800138000",
  "captchaToken": "ct_xxx",
  "deviceId": "device_xxx"
}
```

短信配置可用时的响应 `data` 示例：

```json
{
  "cooldownSeconds": 60,
  "expiresIn": 300,
  "provider": "aliyun",
  "phoneMask": "138****8000"
}
```

`SMS_DRY_RUN=true` 时，响应还包含 `devCode`，仅供封闭测试。

## POST /v1/auth/sms/login

请求：

```json
{
  "phone": "13800138000",
  "code": "123456",
  "deviceId": "device_xxx",
  "osName": "Windows",
  "osVersion": "11",
  "appVersion": "0.2.0"
}
```

响应 `data` 示例：

```json
{
  "accessToken": "jwt_access",
  "refreshToken": "jwt_refresh",
  "expiresIn": 7200,
  "user": {
    "id": "usr_xxx",
    "phoneMask": "138****8000"
  }
}
```

## POST /v1/auth/refresh

当前仅预留路由，返回 HTTP `501` 和错误码 `NOT_IMPLEMENTED`，不能使用短信登录返回的 `refreshToken` 刷新会话。

## GET /v1/models/catalog

返回模型元数据和手动下载链接，`data.source` 标识 `mysql` 或 `fallback`。数据库查询失败时返回服务端静态备用清单；该清单与本地引擎的模型清单并非同一来源，备用清单中的文件要求可能不一致。准备便携客户端模型时，以本地“模型管理”检查结果为准。

## POST /v1/devices/report

上报设备 ID、操作系统及应用版本，并写入或更新数据库记录。

请求：

```json
{
  "deviceId": "device_xxx",
  "osName": "Windows",
  "osVersion": "11",
  "appVersion": "0.2.0"
}
```

## GET /v1/versions/check?platform=windows&version=0.8.0

返回最新版本记录、更新说明、强制更新标记、下载地址和 `source`。服务端回显 `version` 参数作为 `currentVersion`，不在该接口中比较版本；数据库不可用或无记录时返回备用结果。

## 安全与运行注意事项

- 游客试用按 `deviceId` 在服务端记录，期限为 30 天。
- 验证码状态及限流计数使用 Redis；短信发送会消耗一次性 `captchaToken`。
- 数据库中的手机号和 IP 使用哈希与掩码字段。服务端启用了 Nginx 访问日志，默认格式可能包含客户端或代理 IP；部署时需另行核查访问日志和反向代理配置。
- 不要将手机号、验证码、token、密钥等敏感信息写入日志或测试记录。更多目标约束见[安全与隐私规划](SECURITY_PRIVACY.md)。
