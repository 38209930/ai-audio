# AI Audio 开发文档

本文档面向参与开发和维护的工程师，说明项目结构、开发环境、核心流程、接口边界和验证方式。

## 1. 项目结构

```text
apps/windows-client       Tauri + React Windows 客户端
apps/local-engine         面向桌面端的本地 Python 引擎封装
services/openresty-api    OpenResty/Lua 云端 API
db/migrations             MySQL 数据库迁移
scripts                   本地 Gradio Web UI、CLI 和 WSL 安装脚本
deploy/aliyun             阿里云 ECS 部署脚本和模板
docs                      用户、开发、部署和产品文档
```

## 2. 核心能力

本地转写流水线：

1. 校验视频路径和模型目录。
2. 使用 ffmpeg 提取 16 kHz 单声道 WAV。
3. 按固定秒数切分音频，默认 600 秒。
4. 使用 faster-whisper 转写每个音频片段。
5. 将片段时间轴偏移合并成全局时间轴。
6. 根据字幕时间和操作词从视频抽帧，输出 SRT、Markdown 时间轴文稿、图文教程及实施方案草稿。

Web UI 将教程和引用的图片打成 ZIP；桌面客户端和 CLI 在输出目录中生成 `analysis/tutorial.md`，有成功截图时会创建 `analysis/images/`。重跑或无字幕回退时会自动清理旧 `step-*.jpg` 和陈旧 `tutorial.zip`，避免新旧产物混杂。截图提取失败（含 `ffmpeg` 缺失或超时）会降级保留时间提示；无字幕时回退为文本教程。这些产物仍需人工核对。

`safe_stem` 以去扩展名的文件名生成默认输出目录。规范化会替换中文、空格等字符，并去掉首尾的点、下划线和连字符。原名有变化时追加原名 SHA-256 的前 8 位，相同原名仍映射到同一目录。

`split_audio` 按从零起连续的数字编号排列切片，并在全部完成后替换 `audio/segments/manifest.json`。清单记录源文件名、大小、SHA-256、切片参数及各 WAV 的名称、SHA-256 和实测时长。`--skip-audio` 会复核这些信息，并用前置切片的实测时长累加时间偏移。旧清单缺少指纹或文件不匹配时，去掉该选项重新提取一次即可。见[使用说明](USAGE.zh-CN.md#7-输出文件说明)。

云端 API：

- 游客试用 30 天。
- 手机号验证码登录接口，短信未配置时返回 `SMS_NOT_CONFIGURED`。
- 图形点选验证码。
- 模型清单。
- 版本检查。
- 设备上报。

客户端：

- Windows 便携客户端使用 Tauri + React。
- 客户端通过 Tauri command 调用本地 Python engine。
- 当前便携版默认本地免登录，云端登录能力保留为后续商业版能力。
- `transcribe_video`、`download_model` 等耗时 Tauri 命令已使用异步 `spawn_blocking` 在后台线程执行（不阻塞 UI 线程），在引擎进程结束后解析输出行中的 JSON 事件，并非实时流式推送；普通日志可能与 JSON 行混合。

当前组件调用链及规划边界见[架构文档](product/ARCHITECTURE.md)，引擎子命令见[本地引擎说明](../apps/local-engine/README.md)。

## 3. 本地开发环境

Windows 便携客户端默认不依赖 WSL。若开发可选 Gradio Web UI，再准备以下 WSL 环境：

- Windows 11
- WSL2 Ubuntu 22.04
- Python 3.10+
- Node.js 20+
- ffmpeg
- NVIDIA GPU 和 WSL CUDA 支持

安装 faster-whisper 环境：

```bash
bash scripts/setup_wsl_faster_whisper.sh
source ~/venvs/faster-whisper/env.sh
```

启动可选 WSL Web UI：

```bash
bash scripts/run_webui.sh
```

从 PowerShell 启动同一可选 Web UI：

```powershell
.\启动可视化界面.ps1 -UseWslWebUi
```

启动 Windows 客户端开发构建：

```bash
npm install
npm --workspace apps/windows-client run build
```

## 4. 本地 CLI 开发

示例：

```bash
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 600 \
  --device cuda \
  --compute-type float16
```

稳定模式：

```bash
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 300 \
  --device cuda \
  --compute-type int8_float16
```

开发要求：

- CLI 必须能独立运行，不依赖 Gradio 或 Windows 客户端。
- 输出目录结构保持兼容。
- 不提交模型、视频、音频、输出文件和日志。

## 5. 云端 API 开发

服务目录：

```text
services/openresty-api/
```

核心约定：

- 所有响应包含 `ok`、`data`、`error`、`requestId`。
- MySQL 连接配置来自环境变量。
- Redis 用于验证码、验证码 token、限流和短期状态。
- 手机号、IP、验证码、API Key 不得写入应用日志明文；容器 OpenResty 已配置脱敏 `privacy_minimal` 访问日志（不打印原 IP），部署宿主 Nginx 或云反代时仍需单独核查其访问日志配置。
- `.env` 不提交仓库。

主要接口见：

```text
docs/product/API_CONTRACT.md
```

本地 Docker 栈：

```bash
docker compose -f docker-compose.dev.yml up -d --build
```

注意：OpenResty 容器将 API 代码挂载到 `/opt/ai-audio-api`，不能覆盖镜像自带的 `/usr/local/openresty/nginx`。

## 6. 数据库迁移

迁移文件位于：

```text
db/migrations/
```

当前迁移：

- `001_base_schema.sql`
- `002_seed_model_catalog.sql`
- `003_seed_app_versions.sql`
- `004_guest_trials.sql`
- `005_align_model_catalog.sql`

新增迁移规则：

- 只新增新编号文件，不修改已上线迁移，除非该迁移尚未发布。
- 表结构要兼容 MySQL 8。
- `TIMESTAMP NOT NULL` 字段必须给默认值或由 INSERT 明确写入，避免严格模式失败。

## 7. Windows 客户端开发

目录：

```text
apps/windows-client/
```

当前页面：

- 首页
- 转写任务
- 模型管理
- 使用帮助
- 版本更新
- 捐助

本地 engine 命令：

```text
apps/local-engine/engine_cli.py
```

Tauri 后端会优先从便携版运行目录查找：

```text
python/python.exe
engine/engine_cli.py
scripts/transcribe_course.py
ffmpeg/bin/
cuda/bin/
models/
output/
```

开发模式下回退到仓库中的 engine 和系统 `python`、`ffmpeg`。

捐助图片：

```text
apps/windows-client/src/assets/donate/wechat-pay.png
apps/windows-client/src/assets/donate/wechat-official-account.png
```

开发要求：

- 页面文案使用 UTF-8 中文。
- 不展示视频预览，只展示文件名、大小、格式、时长。
- 用户视频、音频、字幕、文稿不上传云端。
- 用户自有 LLM API Key 后续必须存本机安全存储，不上传云端。

## 8. Windows 便携版构建

构建命令：

```powershell
npm run client:portable
```

输出目录：

```text
dist-portable/AI-Audio-Windows-Portable/
```

构建脚本会：

1. 构建 React 前端。
2. 构建 Tauri release 可执行文件。
3. 复制本地引擎和转写脚本，创建初始为空的 `models/` 和 `output/` 目录。
4. 校验 FFmpeg 8.1.4 上游源包的 SHA-256 和签名，再用 Visual Studio x64 C++ Build Tools 构建 LGPL 共享库、`ffmpeg.exe` 和 `ffprobe.exe`。构建机还需要 Git for Windows 自带的 Bash 和 GnuPG。
5. 准备内置 Python 运行时，并从构建工具链的可再发行目录复制所需的 Visual C++ DLL 到 `python/`。
6. 安装 faster-whisper、CTranslate2、Hugging Face Hub 及 NVIDIA 运行库。构建机可在 `downloads/cuda-wheels/` 放置匹配的 Windows wheel 供 pip 复用。
7. 应用 WAV 读取适配并校验内置依赖。
8. 写入项目 `LICENSE` 和 `THIRD_PARTY_NOTICES/`。其中包含 FFmpeg 对应源码、构建方式和校验值，并记录 Python 依赖版本。

便携包使用 FFmpeg 提取的 16 kHz 单声道 PCM WAV。构建时对 faster-whisper 的读取模块做定向适配，避免 PyAV wheel 引入另一套 FFmpeg。WSL 和独立 Python 环境保持现有依赖安装方式。

替换默认 FFmpeg 时，同时提供 `-FfmpegUrl`、`-FfmpegSha256` 和 `-FfmpegSourceArchive`。替代包需包含 LGPL 共享库、相邻 DLL 和许可全文，源码压缩包需包含与替代二进制对应的源码、补丁、构建脚本及附带组件资料。构建脚本以 URL 和 SHA-256 共同区分二进制缓存，并检查两个工具的许可自报结果。

完整构建先写入 `.cache/portable/stage-<构建标识>/`。发布时，脚本把已有便携目录整体移到 `dist-portable-backups/AI-Audio-Windows-Portable-<构建标识>/`，再将新目录移入正式位置。替换失败时会尝试恢复原目录。旧模型、转写结果和用户自行加入的文件都随旧目录保留。需要复用旧模型时，在新客户端的“模型管理”里选择旧目录下的 `models/`。

默认完整构建携带 cuBLAS、cuDNN 和 NVRTC，无需终端用户手动安装这三项。也可以改用自己的 DLL 压缩包：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_windows_portable.ps1 -CudaDllZipUrl "<cuda-dll-zip-url>"
```

指定压缩包时，脚本会跳过 NVIDIA wheel 并把压缩包内的 DLL 复制到 `cuda/bin/`。自备 DLL 选项适用于内部调试，正式发行的第三方运行库和许可随默认构建复核。两种方式都需要正常的 NVIDIA 显卡驱动。Windows CUDA 转写会在提取音频之前先做一次短样本解码，失败可改用 CPU / int8。

开发时可在现有目录就地更新客户端、引擎与脚本，沿用已有运行时、模型和输出。该模式不会创建备份，正式发布使用上面的完整构建命令。

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build_windows_portable.ps1 -SkipRuntimeDownload
```

## 9. 验证命令

Python 编译与单元测试检查：

```bash
python -m py_compile scripts/transcribe_course.py scripts/app.py apps/local-engine/engine_cli.py
python -m unittest discover -s tests -v
```

Windows 客户端构建：

```bash
npm --workspace apps/windows-client run build
```

Tauri 后端构建：

```powershell
cargo build --release --manifest-path apps/windows-client/src-tauri/Cargo.toml
```

Git 空白检查：

```bash
git diff --check
```

ECS API smoke test：

```bash
bash deploy/aliyun/smoke-test.sh http://127.0.0.1:8080
```

该脚本会发起游客登录和验证码请求，可能写入数据库并创建 Redis 状态；运行前确认目标是获准测试的环境。仅检查存活时可请求 `/health`，并同时检查响应中的依赖状态。

## 10. 发布前检查

发布前必须确认：

- 本地构建和 Python 编译检查通过。
- ECS `/health` 返回 `status=ok`。
- MySQL 和 Redis 均为 `ok`。
- 游客登录可返回 30 天试用 token。
- 验证码 challenge 可生成。
- `.env`、密钥、密码、模型和媒体文件未进入 Git。
- README、使用文档、部署文档与当前行为一致。

## 11. 已知限制

- Windows 便携版不内置模型文件，用户需首次下载或手动放入模型。
- 手机号短信登录在短信资料未配置前不可用。
- 教程和实施方案是规则化草稿，正式使用前建议人工修订。
- 云端 `/v1/auth/refresh` 当前返回 `NOT_IMPLEMENTED`，客户端本地转写不依赖该接口。
- 云端模型目录已通过 `005_align_model_catalog.sql` 与备用清单对齐本地引擎（`large-v3`、`medium`、`small`）；在已部署环境执行该迁移前，便携客户端模型准备仍以本地“模型管理”检查结果为准。
- 图形点选验证码当前仍以 SVG 下发，服务端栅格图（PNG）化留待封板后迭代。
- macOS DMG 尚未开始实现。
