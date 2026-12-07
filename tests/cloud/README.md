# 云端 API 冒烟测试

`deploy/aliyun/smoke-test.sh` 检查健康状态、模型目录、版本、游客登录和验证码 challenge。它默认使用 `SMOKE_DEVICE_ID=smoke-device`，会新增或更新游客数据库记录，并写入 Redis 验证码及限流状态。只在确认目标环境和写入范围已获授权后运行：

```bash
bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

HTTP 成功并不代表所有依赖正常；还需检查 `/health` 中的 `status`、MySQL 和 Redis 状态。默认测试设备的 30 天试用若已过期，脚本中的游客请求会失败，可通过 `SMOKE_DEVICE_ID=<测试ID> bash deploy/aliyun/smoke-test.sh ...` 指定新测试设备，不要为让测试通过而擅自修改数据库。常规重启 `deploy/aliyun/restart-api.sh` 默认仅做只读 `/health` 检查，需显式传入 `--with-smoke-test` 才会调用本脚本。

完整的验证码和短信登录需要人工测试：先请求 `/v1/captcha/challenge`，展示返回的 `imageBase64`，将顺序点击坐标提交到 `/v1/captcha/verify`，再使用 `captchaToken` 请求短信发送。`SMS_DRY_RUN=true` 时返回的 `devCode` 仅供封闭测试；真实短信涉及外部发送，应另行确认授权。接口详情见[API 契约](../../docs/product/API_CONTRACT.md)。

在仓库根目录运行 `luajit tests/cloud/captcha_spec.lua` 可检查点选输入校验、失败次数上限和单次消费行为。该测试使用 Redis 和渲染器替身。目标环境验收需核对实际 PNG 图像、Redis 有效期、MySQL 迁移、反代信任和宿主日志。
