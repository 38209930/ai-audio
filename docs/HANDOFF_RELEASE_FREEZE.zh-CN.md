# AI Audio 封板前加固修复与开发交接说明

本文档供开发、测试和发布复核人员使用。第 1 至 5 节保留加固分支交付时的状态和接收建议，第 6 节记录接收时的修订与发布范围。已合入主干的 Windows 版本、实机验收结果和发行包校验值见[第 7 节](#7-windows-封板验收记录)。

## 1. 工作空间与分支信息

- **隔离工作树路径**：`E:\AI-PROJECT\ai-audio-freeze-fix`
- **工作分支**：`fix/release-freeze-hardening`（基于 `illustrated-tutorials` 提交 `f2856f9` 切出）
- **原工作区状态**：`E:\AI-PROJECT\ai-audio`（当前位于 `illustrated-tutorials`）**完全未做任何改动**，原有 4 个未提交文件（`README.md`、`docs/DEVELOPMENT.md`、`docs/USAGE.zh-CN.md`、`启动可视化界面.ps1`）原封未动；且本次文档修改已刻意避开这 4 个文件的重叠区块，以降低后续合并冲突。

## 2. 本次修复清单（按模块）

### 2.1 转写流水线与图文教程（`scripts/transcribe_course.py`、`scripts/app.py`）

| 复核项 | 问题 | 修复实现 |
| --- | --- | --- |
| H1 / M6 | 重跑或无字幕回退不清理旧截图；`ffmpeg` 缺失/超时未捕获；章节未排序；Windows 下写出 CRLF；残留空目录或陈旧 ZIP | `write_video_tutorial` 入口先清理既有 `images/step-*.jpg` 与陈旧 `tutorial.zip`；按 `sorted(sections)` 遍历并用 `max(s.end)` 计算间隔；`ffmpeg` 调用包裹 `try/except (OSError, subprocess.TimeoutExpired)`（超时 30s）；仅首张截图成功时创建 `images/`，无图时移除空目录；统一 `newline="\n"`；英文操作词采用词边界正则避免 `"enter"` 误命中。 |
| H2 | `safe_stem` 剥离中文导致不同中文视频碰撞到 `output/course/` 或 `output/AI/` | 纯 ASCII 合法名称保持原样（如 `course_01.mp4` 仍为 `course_01`），仅在归一化结果与原文件名不同时追加基于原 `stem` 的 8 位确定性 SHA-256 短哈希（如 `第一课.mp4` → `course_<hash>`），同文件重跑路径稳定、不同中文文件互不覆盖。 |
| H3 | `--skip-audio` 复用旧切片无来源/时长校验，且固定乘以 `segment_seconds` 易引起时间轴错位 | `split_audio` 在 `audio/segments/` 写入 `manifest.json`（记录原视频名、大小、切片秒数及各切片真实时长）；`resolve_segment_offsets` 在 `--skip-audio` 时校验来源视频和 `--segment-seconds` 一致性，不一致直接报错拒绝执行；`transcribe_segments` 改为累加前置切片真实时长计算 `offset`。 |
| L2 / L3 | Web UI 自建 `missing_model_files` 忽略 0 字节文件；ZIP 逻辑内联难测；顶部文案未同步 | 抽离 `bundle_tutorial_zip` 到 `transcribe_course.py` 供 `app.py` 与单测共用；`app.py` 直接复用 `transcribe_course.missing_model_files`；顶部说明更新为“图文教程”。 |

### 2.2 本地引擎、Windows 客户端与打包脚本

| 复核项 | 问题 | 修复实现 |
| --- | --- | --- |
| M4 | `apps/local-engine/engine_cli.py` 调用 `os.add_dll_directory(cuda_dir)` 未保留句柄，对象 GC 后 DLL 搜索路径失效 | 使用模块级 `_WINDOWS_DLL_DIRECTORY_HANDLES` 保存句柄，并先校验 `Path(cuda_dir).is_dir()`。 |
| M5 | Windows 客户端清空语言代码后传入 `--language ""`，未转为 `None` 导致转写失败 | `engine_cli.py` 将 `(args.language or "").strip() or None` 传入 `process_video`；前端输入框补充 `placeholder="留空自动检测"`。 |
| M8 | Tauri `download_model`、`transcribe_video` 等命令同步调用 `.output()` 阻塞线程 | [main.rs](../apps/windows-client/src-tauri/src/main.rs) 将子进程相关 Tauri command 改造为 `async fn` + `tauri::async_runtime::spawn_blocking`，对外命令名、入参和返回结构 100% 兼容。 |
| L1 / L4 | 客户端界面文案仍写“详细教程”且无 `images/` 提示；`build_windows_portable.ps1` `README.txt` 双引号 here-string 吞掉反引号 | 更新 [main.tsx](../apps/windows-client/src/main.tsx) 文案并提示分享时保留 `images/`；[build_windows_portable.ps1](../scripts/build_windows_portable.ps1) 改用单引号 here-string `@' ... '@` 并补齐图文教程说明。 |

### 2.3 云端 API、数据库迁移与部署脚本

| 复核项 | 问题 | 修复实现 |
| --- | --- | --- |
| H4 | `/v1/auth/session` 未校验 `payload.type == "access"`，允许 `refreshToken` 越权访问 | [auth_session.lua](../services/openresty-api/lua/handlers/auth_session.lua) 显式拒绝非 `guest`/`access` 类型 token，返回 HTTP `401`（`TOKEN_TYPE_INVALID`）。 |
| H5（加固） | 验证码 SVG 含序号明文提示；畸形 `clicks` 数组触发 500；`X-Forwarded-For` 可伪造绕过限流；非 CSPRNG | [captcha.lua](../services/openresty-api/lua/lib/captcha.lua) 增加参数类型/数值校验并移除序号明文 `<text>`；[request.lua](../services/openresty-api/lua/lib/request.lua) 仅信任本机/私网反代传入的 `X-Real-IP` 或 `X-Forwarded-For` 末段；[crypto.lua](../services/openresty-api/lua/lib/crypto.lua) 优先使用 `resty.openssl.rand` CSPRNG。 |
| H6 | `restart-api.sh` 默认执行写入型 `smoke-test.sh`，30 天后 `smoke-device` 过期导致维护重启失败 | [restart-api.sh](../deploy/aliyun/restart-api.sh) 默认改为只读 `/health` 校验（确认 `status=ok`），仅在显式传 `--with-smoke-test` 时执行写入型冒烟测试；[smoke-test.sh](../deploy/aliyun/smoke-test.sh) 支持 `SMOKE_DEVICE_ID` 覆盖并打印写入提示。 |
| M2 / M3 | `002_seed_model_catalog.sql` 与 `models_catalog.lua` 备用清单对 `medium` 文件要求有误且缺 `small`；`apply-migrations.sh` 命令行明文传密码 | 新增 [005_align_model_catalog.sql](../db/migrations/005_align_model_catalog.sql)（不改已发布 `002`）并同步更新 [models_catalog.lua](../services/openresty-api/lua/handlers/models_catalog.lua)；[apply-migrations.sh](../deploy/aliyun/apply-migrations.sh) 纳入 `005` 并改用 `MYSQL_PWD` 环境变量。 |
| 访问日志隐私 | `services/openresty-api/conf/nginx.conf` 默认访问日志打印客户端/代理 IP | [nginx.conf](../services/openresty-api/conf/nginx.conf) 定义脱敏格式 `privacy_minimal`（不含 `$remote_addr` 与查询串）并应用到 `access_log /dev/stdout`。 |

### 2.4 文档补齐与纠偏（M1）

- 全量中文化并纠偏 [OpenResty 服务说明](../services/openresty-api/README.md)（修正 `/v1/auth/refresh` 为 `501` 预留路由、`SMS_DRY_RUN` 默认 `false`、访问日志与冒烟测试说明）。
- 更新 [阿里云部署脚本说明](../deploy/aliyun/README.md)、[部署文档](DEPLOYMENT.zh-CN.md)、[数据库说明](../db/README.md)、[云端接口冒烟测试](../tests/cloud/README.md)（区分 MySQL 迁移 DDL 账号与应用 DML 账号、补齐 `005` 迁移、标明 `restart-api.sh` 覆写 Nginx 配置与默认只读验收行为、注明示例证书路径与宿主 Nginx 日志核查要求）。
- 同步更新 [使用说明书](USAGE.zh-CN.md)、[开发文档](DEVELOPMENT.md)、[云端 API 契约](product/API_CONTRACT.md)、[当前架构与边界](product/ARCHITECTURE.md) 与 [文档中心](README.md)。

## 3. 验证记录

以下验证均在独立工作树 `E:\AI-PROJECT\ai-audio-freeze-fix` 内执行并全部通过：

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| Python 语法编译 | `python -m py_compile scripts/transcribe_course.py scripts/app.py apps/local-engine/engine_cli.py tests/test_model_files.py tests/test_video_tutorial.py` | 通过 |
| 单元测试 + 真实 `ffmpeg` 抽帧与 ZIP 闭环 | `python -m unittest discover -s tests -v` | 通过（9/9，含 `test_model_files` 1 项与 `test_video_tutorial` 8 项，真实调用 `ffmpeg` 合成中文名视频抽帧并打包解压） |
| Windows 客户端前端构建 | `npm ci --no-audit --no-fund && npm --workspace apps/windows-client run build` | 通过（`tsc && vite build` 0 错误） |
| Tauri Rust 后端编译检查 | `cargo check --manifest-path apps/windows-client/src-tauri/Cargo.toml` | 通过（0 错误、0 警告） |
| PowerShell 打包脚本语法检查 | `Parser::ParseFile("scripts/build_windows_portable.ps1")` | 通过 |
| 部署脚本 Shell 语法检查 | `bash -n deploy/aliyun/apply-migrations.sh deploy/aliyun/restart-api.sh deploy/aliyun/smoke-test.sh` | 通过 |
| 文档索引与全量内部链接/锚点检查 | 校验全部 21 个 Markdown 文档内部链接与 GitHub 锚点 | 通过（20/20 索引覆盖，0 失效链接/锚点） |
| 空白与行尾检查 | `git diff --check` | 通过 |
| 原工作区完整性检查 | `E:\AI-PROJECT\ai-audio` 执行 `git status -sb` | 零改动，原 4 个未提交文件完好无损 |

### 未在本机覆盖的动态验证（建议接收方按需补充）

- 未连接实时 MySQL / Redis / OpenResty Docker 容器或阿里云 ECS 执行动态 API 与 `005` 迁移实测（需在目标测试环境运行 `docker compose -f docker-compose.dev.yml up -d --build` 验证 Lua 运行时与 `005` 迁移）。
- 未在独立工作树执行完整 `npm run client:portable`（避免重复下载 embedded Python / ffmpeg / CUDA wheels）；合并至 `main` 后由原工程师统一执行便携包封板构建并在本机启动 `AI Audio.exe` 做一次完整 GPU/CPU 冒烟转写。

## 4. 原开发工程师接收与合并 `main` 建议步骤

按以下顺序操作可确保原有 4 个未提交改动与本分支修复**零丢失、最小冲突**合入主干：

### 步骤 1：先在原工作区妥善提交原有 4 个未提交改动（切勿使用 `reset --hard` 或 `checkout --`）

```powershell
cd E:\AI-PROJECT\ai-audio
git status -sb
# 核对 README.md、docs/DEVELOPMENT.md、docs/USAGE.zh-CN.md、启动可视化界面.ps1 的改动后独立提交：
git add README.md docs/DEVELOPMENT.md docs/USAGE.zh-CN.md 启动可视化界面.ps1
git commit -m "默认启动 Windows 便携客户端并将 WSL Web UI 改为可选参数"
```

### 步骤 2：在 `illustrated-tutorials` 上复核并合入本加固分支

```powershell
cd E:\AI-PROJECT\ai-audio
git log --oneline f2856f9..fix/release-freeze-hardening
git merge --no-ff fix/release-freeze-hardening
```

（若 `README.md` 仍需补充图文教程与 `analysis/images/` 说明，可在合入后顺手微调。）

### 步骤 3：合入 `main` 并清理临时工作树

```powershell
cd E:\AI-PROJECT\ai-audio
git checkout main
git merge --no-ff illustrated-tutorials
# 确认无误后再移除独立工作树和临时分支：
git worktree remove ..\ai-audio-freeze-fix
git branch -d fix/release-freeze-hardening
```

### 步骤 4：封板前统一出包与终验

```powershell
cd E:\AI-PROJECT\ai-audio
python -m unittest discover -s tests -v
npm run client:portable
```

启动新生成的 `dist-portable\AI-Audio-Windows-Portable\AI Audio.exe`，用中文文件名视频验证：
1. 语言留空自动检测与指定 `zh` 均正常；
2. 界面不卡顿，输出目录带 8 位短哈希隔离，生成 `analysis/tutorial.md` 与 `analysis/images/step-*.jpg`；
3. 同视频重跑后 `analysis/images/` 不残留旧截图。

## 5. 封板后待办（P2 延后项）

以下事项在本次封板窗口刻意未做高风险重构，建议纳入下个迭代：

1. **点选验证码栅格化（安全高优）**：当前 `captcha.lua` 虽已移除明文序号并防御畸形入参崩溃，但 SVG 仍包含汉字 `<text>` 坐标属性；后续应在 OpenResty 镜像引入轻量图像处理与中文字体，改为输出 PNG/JPEG 栅格图。
2. **实现 `POST /v1/auth/refresh` 会话刷新与吊销**：当前路由仍返回 `501 NOT_IMPLEMENTED`（本地便携客户端不依赖）。
3. **Tauri 实时流式进度与自定义输出目录**：当前已改为异步不阻塞 UI，但 JSONL 事件仍在任务结束后统一展示；后续可升级为 `Command` 管道逐行 emit Tauri event 并提供输出目录选择。
4. **宿主 Nginx 证书路径参数化与访问日志合规**：部署到新域名 ECS 前替换 `deploy/aliyun/nginx-https.example.conf` 中的示例证书路径，并按合规要求配置宿主 Nginx `access_log` 脱敏或关闭。
5. **OpenResty HTTP Method 约束**：在 `services/openresty-api/conf/nginx.conf` 中为各路由增加 `limit_except` 约束，拒绝非预期 HTTP 方法。

## 6. 接收复核与本次发布范围

原工作区的三个文档及启动脚本已独立保存在 `169646f`。接收时补齐了同名同大小视频被替换、切片内容或时长不符、旧清单缺少指纹和编号跨过 999 的回归覆盖。使用旧输出目录时，先去掉 `--skip-audio` 完整运行一次，随后即可按新清单复用。Web UI 重复上传的副本命名和 CLI 的空语言参数已同步到[使用说明](USAGE.zh-CN.md)。

Windows 完整构建将旧便携目录整体备份，再发布含空 `models/` 和 `output/` 的新目录。备份位置和开发用就地更新选项见[开发文档](DEVELOPMENT.md#8-windows-便携版构建)。

本次发布对象为 Windows 便携客户端。云端 API 上线前仍需复核冒烟脚本的令牌输出、验证码入参边界、随机源失败处理、可信代理范围、健康检查重试及迁移账号配置。目标测试环境另行验证迁移 005、宿主 HTTPS 配置和日志脱敏。

## 7. Windows 封板验收记录

2026 年 12 月 7 日，`illustrated-tutorials` 通过 `88bb68d` 无冲突合入加固分支的 4 个提交。原工作区的 4 个文件可从 `169646f` 单独复核。`main` 快进到 `de87782` 后，在该提交执行完整构建和以下验收。加固工作树与本地临时分支已清理。

| 验收项 | 实测结果 |
| --- | --- |
| 自动化验证 | 在 `main` 执行 `python -m unittest discover -s tests -v`，12 项全部通过。另用临时目录验证发布成功时旧模型和输出完整保留，以及新目录移入失败时旧目录可自动恢复。 |
| 完整构建 | `npm run client:portable` 成功。直接启动新生成的 `dist-portable/AI-Audio-Windows-Portable/AI Audio.exe`，从旧包备份选择本地 `large-v3` 模型。 |
| 中文视频与界面响应 | 在 RTX 5070 Ti 上使用 CUDA 和 `float16` 两次处理 `图文教程验收.mp4`。视频含 95.213 秒合成中文讲解和测试画面。首次将语言留空，转写中切换到“使用帮助”再返回，任务持续运行并完成。第二次对同一文件指定 `zh`，同样完成。 |
| 教程与时间轴 | 两次均写入 `output/course_5d4eb38f/`，各生成 16 条中文字幕和 2 张教程截图。字幕覆盖 0 至 92.480 秒。`analysis/tutorial.md` 引用的两张 JPG 均位于同级 `images/`，用包内 FFmpeg 对原视频在 53.800 秒和 83.199 秒附近重新抽帧，所得图像与教程截图逐字节一致。 |
| 重跑清理 | 两次运行之间放入额外的 `analysis/images/step-99-999999.jpg` 和带标记的 `analysis/tutorial.zip`。第二次结束后两者均已清除，图片目录只含本次教程引用的两张图。 |

发行文件为 `dist-portable/AI-Audio-Windows-Portable-de87782.zip`，大小为 1,624,776,609 字节，SHA-256 为 `a450ac5dd7b2c26693363226070752da5c814a8d88239a7b26324914cf28e104`。ZIP 的 7,781 个条目均通过完整性检查。移出验收样例后，已将发行目录与 ZIP 逐项比对，7,014 个文件的大小和 CRC 均一致，两处的 `models/` 和 `output/` 均为空。原便携目录整体保存在构建机的 `dist-portable-backups/`。

云端加固代码随分支进入主干。本次验收覆盖 Windows 便携版，云端目标环境的 Compose 启动、迁移 005、宿主证书路径和访问日志脱敏仍待云端发布时验证。
