# AI Audio 文档中心

本索引是仓库文档入口。先选择使用场景；涉及当前行为时，以源码和实际运行结果为准。产品规划描述的是目标，不代表相应功能已经交付。

## 使用 AI Audio

- [使用说明书](USAGE.zh-CN.md)：Windows 便携版、模型准备、转写参数、图文教程、Web UI、命令行和常见问题。
- [新视频处理流程](../VIDEO_TRANSCRIPTION_WORKFLOW.md)：兼容旧链接的简要入口。
- [项目 README](../README.md)：项目概览和快速开始。

## 开发和维护

- [开发文档](DEVELOPMENT.md)：开发环境、转写流程、客户端构建、云端服务和验证命令。
- [当前架构与边界](product/ARCHITECTURE.md)：已实现的本地调用链、文件和网络边界，以及尚未实现的规划。
- [本地引擎说明](../apps/local-engine/README.md)：引擎子命令、客户端通信方式和输出约定。
- [Windows 客户端说明](../apps/windows-client/README.md)：Tauri 开发、便携包构建和运行要求。
- [macOS 客户端开工说明](HANDOFF_MACOS.zh-CN.md)记录 Apple Silicon 首阶段交付、现有能力复用与实机验收范围。
- [云端 API 契约](product/API_CONTRACT.md)：响应结构、各接口和已知实现限制。
- [OpenResty 服务说明](../services/openresty-api/README.md)：服务路由、本地 Docker 栈和环境变量类别。
- [数据库说明](../db/README.md)：迁移顺序与数据边界。
- [贡献指南](../CONTRIBUTING.md)：贡献与开发协作约定。

## 部署和验证

- [部署文档](DEPLOYMENT.zh-CN.md)：ECS、MySQL、Redis、HTTPS 和运维流程；其中的服务器路径和域名是部署示例，须按目标环境确认。
- [阿里云脚本说明](../deploy/aliyun/README.md)：部署脚本、Nginx 模板和环境变量模板。
- [云端接口冒烟测试](../tests/cloud/README.md)：测试范围及验证码人工验证方式。脚本会产生游客记录和验证码状态，运行前须确认目标环境。
- [封板修复与工程师交接说明](HANDOFF_RELEASE_FREEZE.zh-CN.md)汇总了加固分支改动、接收复核及云端待验事项。查找 Windows 构建提交、实机转写结果或发行包校验值，请见[封板验收记录](HANDOFF_RELEASE_FREEZE.zh-CN.md#7-windows-封板验收记录)。
- [第三方封板复核归档](RELEASE_AUDIT_86eec08.zh-CN.md)记录了旧便携包 `de87782` 的审阅结论。
- [2026-12-07 封板记录](RELEASE_FREEZE_2026-12-07.zh-CN.md)记录当前 Windows 候选包校验值、实机验收和云端上线状态。

## 产品规划和约束

以下文档记录产品目标、历史阶段和设计约束，不作为当前功能验收证明：

- [实施计划](product/IMPLEMENTATION_PLAN.md)
- [版本交付清单](product/VERSIONED_DELIVERABLES.md)
- [模型策略](product/MODEL_POLICY.md)
- [硬件与耗时估计](product/HARDWARE_ESTIMATES.md)
- [安全与隐私规划](product/SECURITY_PRIVACY.md)

推荐阅读顺序：用户先看使用说明；开发者依次阅读当前架构、开发文档和相关组件说明；部署人员先核对部署文档、环境配置和脚本的实际目标。
