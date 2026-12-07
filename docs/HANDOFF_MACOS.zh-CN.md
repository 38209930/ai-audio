# AI Audio macOS 客户端开工说明

仓库为 [38209930/ai-audio](https://github.com/38209930/ai-audio)。从最新 `origin/main` 接手。Windows 封板归档提交为 `373fa83`，候选包的构建提交为 `abf0438`。这些记录提供现有行为和回归基线。[文档索引](README.md) · [当前架构与边界](product/ARCHITECTURE.md) · [Windows 封板记录](RELEASE_FREEZE_2026-12-07.zh-CN.md)

## 首阶段交付

在 Apple Silicon Mac 上交付可启动的原生 `.app`，跑通 CPU 本地免登录转写，再构建内部测试 DMG。根据实机证据记录最低验证的 macOS 版本、芯片架构和运行时依赖。Intel Mac、硬件加速、签名与公证按各自的验证结果记录交付状态。

1. 从最新 `origin/main` 建立 `feat/macos-client`。使用现有 Mac 工作区，检查未提交改动并保护已有成果。先核对 Mac 架构、Xcode 工具链和当前仓库可用的运行时。
2. 从 [Tauri + React 客户端](../apps/windows-client/README.md)、[本地引擎](../apps/local-engine/README.md)和 [转写流水线](../scripts/transcribe_course.py)入手。优先复用界面、引擎命令与 JSON 响应、模型目录结构和输出契约。在平台边界适配运行时定位、任务进程、打开输出目录和设备提示，保留 Windows 现有入口与构建命令。
3. 在 Mac 验证实际运行时后再定打包方案。检查 Python、faster-whisper/CTranslate2 和 FFmpeg 的架构、可用性与包内启动路径。开发模式可用本机工具链，候选包应在 Finder 双击和精简 PATH 下运行，包内依赖应可复现并附对应许可。模型、缓存和输出写到用户可写位置，保留自定义模型目录。模型首次可下载或手动放入，模型就绪后能够离线转写。
4. 首先用中文文件名视频完成端到端验收。语言留空时自动识别，输出 SRT、Markdown 时间轴、`analysis/tutorial.md`、`analysis/images/` 和实施方案。核对输出目录短哈希、图片相对链接、重跑清理旧图和旧教程 ZIP。验证转写中界面可响应、输出目录可打开，并分别验证开发启动与从 DMG 拷贝后的启动。转写和下载失败需在界面可见。
5. 运行 `python -m unittest discover -s tests -v` 及受影响的前端、Rust 检查。用中文记录构建命令、实测硬件和系统、模型数据位置、产物、通过项和未验项。若提供 DMG，记录 SHA-256。提交并推送任务分支，保留主干可审阅。

## 业务边界

本地转写沿用免登录和本地保存视频与产物的方式。OpenResty API 的联调和上线属于独立交付。模型及第三方二进制沿用项目的许可核验要求，外部发行需在签名、公证、许可和干净机验收具备证据后单独处理。[模型策略](product/MODEL_POLICY.md) · [使用说明](USAGE.zh-CN.md)
