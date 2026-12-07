# AI Audio Windows 便携版封板发布独立复核报告（`70bf4f0..86eec08`）

本归档保留针对旧便携包 `de87782` 的独立复核结论。归档时概述了验证码漏洞的复现细节。

- **复核日期**：2026-12-07
- **复核基线**：`38209930/ai-audio` `70bf4f0..86eec08`（当前 `main`）
- **发行 ZIP 基线**：`de87782`（`dist-portable/AI-Audio-Windows-Portable-de87782.zip`）
- **对应验收记录**：[封板交接与验收记录第 7 节](HANDOFF_RELEASE_FREEZE.zh-CN.md#7-windows-封板验收记录)

---

## 一、总体复核结论

- **正式对外公开发行 / 商业分发结论：不通过（暂缓发布，存在 P0/P1 阻断项）**
- **内部试用 / 个人非商业灰度结论：有条件可放行**（核心本地转写、图文教程抽帧、重跑清理、发行包 SHA-256 及清洁度均已实测成立，但存在控制台黑框、升级路径粘滞和前端吞错等体验缺陷）

### 结论依据摘要

1. **主干整合与产物一致性达标**：原工作区 4 项改动（`169646f`）与加固分支 4 个提交（`a8b8039`、`1e05c81`、`20fc6f3`、`d77a7d3`）均已完整进入 `main`；`de87782..86eec08` 仅含文档更新，无代码差异；发行 ZIP 大小、SHA-256、条目数、空 `models/`/`output/` 与第 7 节实测一致。
2. **Windows 便携版存在 1 项 P0（公开发行合规）+ 3 项 P1（桌面体验/升级/错误处理）**：
   - 包内 FFmpeg 为 GPLv3 构建且 ZIP 顶层无任何开源/第三方许可文件，同时 `build_windows_portable.ps1` 硬编码缓存文件名导致自定义 `-FfmpegUrl` 静默复用旧 GPL 缓存；
   - `AI Audio.exe` 编译为控制台子系统（实测 PE Subsystem = `3 / CUI`），双击必弹黑框，用户误关黑框会强杀转写任务；
   - 升级/移动便携目录后 WebView2 共享的 `localStorage` 旧 `ai-audio-model-dir` 粘滞；
   - 选视频/刷新/打开目录缺 `try/catch` 导致异常静默吞错，`segmentSeconds` 缺乏前端边界校验。
3. **预留 OpenResty API 存在 P0 安全漏洞**。点选验证码坐标校验缺少有限值检查，可能错误签发验证码令牌。此项列为云端上线阻断项。

---

## 二、主干整合与发行产物实测核对

### 1. 提交进入主干核对（已实测均为 `main` 祖先提交）

| 提交 | 说明 | 核对结果 |
| --- | --- | --- |
| `c3bae97` | 按讲解时间截取视频画面并生成 Markdown 图文教程 | 已进入 `main` |
| `f2856f9` | 完善中文文档与使用说明 | 已进入 `main` |
| `169646f` | 原工作区 4 个文件（`README.md`、`docs/DEVELOPMENT.md`、`docs/USAGE.zh-CN.md`、`启动可视化界面.ps1`） | 完整独立进入 `main` |
| `a8b8039` / `1e05c81` / `20fc6f3` / `d77a7d3` | 封板加固分支 4 个提交（经 `88bb68d` 无冲突合并） | 全部完整进入 `main`，临时工作树已清理 |
| `de87782` | 校验音频切片与时间轴并隔离便携包发布目录（发行 ZIP 构建基线） | 已进入 `main` |
| `86eec08` | 记录 Windows 便携版封板实机验收（仅改 `docs/HANDOFF_RELEASE_FREEZE.zh-CN.md` 与 `docs/README.md`） | `main` HEAD，较 `de87782` 无代码变动 |

### 2. 发行 ZIP 与便携目录实测核对

| 核对项 | 文档记录（第 7 节） | 本次独立实测 | 结论 |
| --- | --- | --- | --- |
| 文件大小 | `1,624,776,609` 字节 | `1,624,776,609` 字节 | 一致 |
| SHA-256 | `a450ac5dd7b2c26693363226070752da5c814a8d88239a7b26324914cf28e104` | `a450ac5dd7b2c26693363226070752da5c814a8d88239a7b26324914cf28e104` | 一致 |
| 条目 / 文件数 | 7,781 条目 / 7,014 文件 | 7,781 条目（7,014 文件、767 目录），顶层单目录 `AI-Audio-Windows-Portable/` | 一致 |
| 目录清洁度 | `models/` 和 `output/` 为空 | 均为空；`.env`/`.log`/`.mp4`/`.wav`/`scripts/__pycache__` 均为 0 | 一致 |
| 核心脚本一致性 | 构建自 `de87782` | ZIP 内 `engine/engine_cli.py`、`scripts/transcribe_course.py` 与当前 `main`/`de87782` SHA-256 完全一致 | 一致 |
| 内置 Python/CUDA | 携带 Python、CUDA/cuDNN 运行库 | 包内 `python.exe` 执行 `engine_cli.py --version` 返回 `0.2.0`、`gpu-status` 返回 RTX 5070 Ti；含 16 个 NVIDIA DLL | 正常 |
| 旧包备份 | 保存在 `dist-portable-backups/` | `dist-portable-backups/AI-Audio-Windows-Portable-20261207-091251-bf16501c/` 完整保留原 `models/faster-whisper-large-v3` 和 `output/` | 一致 |
| 内置 FFmpeg 许可 | 未在发行包中声明 | 实测 `ffmpeg.exe -version` 为 `8.1.1-essentials_build-www.gyan.dev`（`--enable-gpl --enable-version3`）；ZIP 顶层无 `LICENSE` | **合规阻断（P0-1）** |
| `AI Audio.exe` PE 子系统 | 桌面 GUI 应用 | 实测 PE Subsystem = `3`（`IMAGE_SUBSYSTEM_WINDOWS_CUI`，启动附带黑框控制台） | **体验/可靠性阻断（P1-1）** |

### 3. 用户入口核心链路核查摘要

- **本地免登录转写**：入口（`AI Audio.exe` / `启动可视化界面.ps1`）免登录、不请求云端 API；存在黑框控制台与前端吞错（P1-1、P1-3）。
- **语言留空**：桌面端（`main.tsx` → `main.rs` → `engine_cli.py:206`）、Web UI（`app.py:193`）和 CLI（`transcribe_course.py:680`）均将空串/纯空白归一为 `None` 自动检测，单测通过。
- **中文文件名与输出目录**：`safe_stem` 纯 ASCII 保持原样，中文/特殊字符追加 8 位确定性短哈希；不同目录下的同名视频在桌面端仍共用输出目录（文档已说明）。
- **切片复用与时间轴**：`de87782` 已补齐源视频 SHA-256、连续编号（跨过 999）、切片 SHA-256、实测时长容差 `0.001s` 校验与真实累计 `offset`；全量转写也会计算整视频 SHA-256（P3-1）。
- **按讲解时间抽帧与同视频重跑清理**：分桶排序、操作词打分、`ffmpeg` 30s 超时及 `OSError` 降级、空图删空目录、重跑清理旧 `step-*.jpg` 与旧 `tutorial.zip` 均已实现并通过 12/12 单测。
- **便携包备份与失败恢复**：`build_windows_portable.ps1` 已实现 `.cache/portable/stage-<BuildId>` 暂存 + `dist-portable-backups/` 整体备份 + `catch` 回滚；存在 `-FfmpegUrl` 缓存键硬编码（P0-1）及失败残留 staging 目录 / 回滚掩盖原错（P2-1）。

---

## 三、问题清单（按 P0–P3 排序）

### P0（发布阻断级）

#### P0-1. [Windows 发行包合规 + 构建脚本] 发行 ZIP 内置 GPLv3 FFmpeg 且 ZIP 根目录缺少许可入口，且 `-FfmpegUrl` 切换 LGPL 包时静默复用旧 GPL 缓存
- **文件与行号**：
  - `scripts/build_windows_portable.ps1` 第 4、64–67、138–148 行
  - 对照策略：`docs/product/MODEL_POLICY.md` 第 38–40 行、`docs/product/IMPLEMENTATION_PLAN.md` 第 78 行
- **触发条件**：
  1. 默认参数运行 `npm run client:portable` 对外分发 ZIP；
  2. `.cache/portable/ffmpeg-release-essentials.zip` 已存在后，传入 `-FfmpegUrl "<LGPL 包地址>"` 尝试替换 FFmpeg。
- **用户/发布影响**：
  1. 实测发行包内 `ffmpeg.exe` 为 `--enable-gpl --enable-version3` 构建，且 ZIP 顶层仅有 `AI Audio.exe` 与 `README.txt`，缺少 MIT `LICENSE`、FFmpeg GPLv3 文本/源码获取说明及 NVIDIA redistributable 声明，直接公开发行或商业分发存在许可违约风险；
  2. `build_windows_portable.ps1:138` 硬编码缓存文件名 `"ffmpeg-release-essentials.zip"`，`Download-File` 检测到旧文件即直接返回，导致指定自定义 `-FfmpegUrl` 时静默打入旧 GPL 包。
- **修复建议**：
  1. 替换为合规 LGPL FFmpeg 发行包（若确需以非商业开源形式附带 GPLv3 FFmpeg，须随包附带完整 `LICENSE`、`THIRD_PARTY_NOTICES/` 与 GPLv3 源码对应说明）；
  2. 将第 138 行缓存文件名改为包含 `$FfmpegUrl` 文件名或 URL 短哈希，并在构建流程中将项目 `LICENSE` 及第三方许可文件复制到便携包根目录。
- **回归验证方法**：
  - 在 `.cache/portable/ffmpeg-release-essentials.zip` 存在的前提下传入不同 `-FfmpegUrl`，确认下载并使用新压缩包；
  - 执行打包后 `ffmpeg/bin/ffmpeg.exe -version` 核对构建配置（确认无 `--enable-gpl` 或许可文件齐全），并核查 ZIP 顶层包含 `LICENSE` 与第三方声明。

#### P0-2. 验证码校验和尝试次数限制

- `services/openresty-api/lua/lib/captcha.lua` 会在点击坐标校验中接受非有限值，导致校验结果错误并可能签发有效令牌。
- 点击数量错误分支未计入尝试限制并会刷新生命期，字库中存在重复字符。
- 验收时核对非有限值拒绝、错误次数上限、有效期和字符唯一性。

### P1（高危）

#### P1-1. [Windows 便携客户端] `AI Audio.exe` 为控制台子系统（CUI），双击附带弹出黑框，误关黑框强杀转写
- **文件与行号**：`apps/windows-client/src-tauri/src/main.rs` 第 1 行、第 74–87 行
- **触发条件**：双击发行包 `AI Audio.exe` 或通过 `启动可视化界面.ps1` 启动桌面端。
- **用户影响**：实测发行包 `AI Audio.exe` PE Subsystem = `3`（`IMAGE_SUBSYSTEM_WINDOWS_CUI`）。打开界面时伴随黑色命令行窗口，用户关闭黑框即强制终止主程序与正在执行的转写/下载子进程。
- **修复建议**：在 `main.rs` 首行增加 `#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]`，并在 `build_engine_command` 中对 Windows 设置 `CommandExt::creation_flags(0x08000000)`（`CREATE_NO_WINDOW`）隐藏 `python.exe` 子进程黑框。
- **回归验证方法**：重编后验证 PE Subsystem = `2`（`IMAGE_SUBSYSTEM_WINDOWS_GUI`），实机双击启动及执行模型扫描、视频探测与转写全程无黑框闪烁或驻留。

#### P1-2. [Windows 便携客户端] 升级或移动便携目录后，`localStorage` 旧 `ai-audio-model-dir` 粘滞指向失效路径
- **文件与行号**：`apps/windows-client/src/main.tsx` 第 117–143、183 行
- **触发条件**：用户在目录 A 运行过旧便携包后，解压新版到目录 B 并删除/移动目录 A，再启动目录 B 的 `AI Audio.exe`。
- **用户影响**：同 `identifier`（`com.ai-audio.desktop`）共享 WebView2 `localStorage`，`settings.modelDir` 仍优先读取已失效的目录 A 路径；点击下载模型时会在旧路径重新建目录或因盘符不存在报错，而非落入当前便携包 `models/`。
- **修复建议**：启动时校验缓存的 `modelDir` 是否存在，不存在则自动回退到 `default_model_dir` 并提示用户；在“模型管理”页增加“恢复为当前便携目录 `models/`”按钮。
- **回归验证方法**：在目录 A 启动后退出并删除/改名目录 A，在目录 B 启动 `AI Audio.exe`，验证默认模型目录自动切回 `B\models`。

#### P1-3. [Windows 便携客户端] 选片/刷新/打开目录缺 `try/catch` 静默吞错，`segmentSeconds` 缺前端校验
- **文件与行号**：`apps/windows-client/src/main.tsx` 第 148–177、400–409、590–595 行
- **触发条件**：选择损坏/无时长视频文件、清空或输入超范围（`0` / `900`）切片秒数后点击转写、或刷新硬件/模型/打开目录报错。
- **用户影响**：`chooseVideo`/`refreshModels`/`refreshGpu`/`chooseModelDir`/`PathBox.open` 发生未捕获 Promise rejection，界面无任何提示；清空切片秒数传入 `0` 或 `NaN`，仅在调用后端后抛出晦涩报错。
- **修复建议**：为上述异步回调统一加 `try/catch` 输出中文错误信息至 `message` 横幅；提交转写前校验 `segmentSeconds` 为 `1..600` 整数。
- **回归验证方法**：选择伪装 `.mp4` 损坏文件及输入 `0`/空串切片秒数，确认界面清晰显示中文错误提示。

#### P1-4. [预留 OpenResty API — 仅阻塞云端上线] `restart-api.sh` 重试提前退出、`smoke-test.sh` 明文输出 JWT、`request.lua` 可信代理过宽、`crypto.lua` 静默降级弱随机与迁移账号分离不便
- **文件与行号**：
  - `deploy/aliyun/restart-api.sh` 第 34–51 行
  - `deploy/aliyun/smoke-test.sh` 第 19–26 行
  - `services/openresty-api/lua/lib/request.lua` 第 18–31 行
  - `services/openresty-api/lua/lib/crypto.lua` 第 16–43、65–66、100–103 行
  - `deploy/aliyun/apply-migrations.sh` 第 16–31 行
- **触发条件与影响**：
  1. `restart-api.sh` 在 `/health` 返回 HTTP 200（`status="degraded"`）时首次请求即 `break` 并报错，未真正等待依赖就绪；
  2. `smoke-test.sh` 直接向 stdout 打印包含有效 JWT `accessToken` 的完整 JSON，违反文档脱敏规范，且未断言 `status=ok`；
  3. `request.lua` 信任所有 RFC1918 私网 IP，同 VPC 其他主机可伪造转发头绕过限流；
  4. `crypto.lua` 忽略 `openssl_rand.bytes` 错误且无告警，静默降级到 `math.random`；`verify_jwt` 非恒定时间比较且未校验 `header.alg == "HS256"`；
  5. `apply-migrations.sh` 未支持独立的 `MYSQL_MIGRATION_USER`/`MYSQL_MIGRATION_PASSWORD` 变量，不利于 DDL/DML 账号隔离。
- **修复建议**：
  1. `restart-api.sh` 仅在响应包含 `'"status":"ok"'` 时 `break`；
  2. `smoke-test.sh` 脱敏 `accessToken` 并显式断言 `status=ok`；
  3. `request.lua` 改为读取环境变量 `TRUSTED_PROXY_IPS` 白名单（默认 `127.0.0.1,::1,172.17.0.1`）；
  4. `crypto.lua` 记录 CSPRNG 异常并禁止安全路径静默降级，`verify_jwt` 校验 `alg == "HS256"` 与恒定时间比较；
  5. `apply-migrations.sh` 支持 `${MYSQL_MIGRATION_USER:-${MYSQL_USER}}` 与 `${MYSQL_MIGRATION_PASSWORD:-${MYSQL_PASSWORD}}`。
- **回归验证方法**：在本地 Docker Compose 栈分别验证依赖延迟就绪重试、`smoke-test.sh` 输出不含明文 token、非白名单私网伪造头被忽略、独立 DDL 账号执行迁移。

---

### P2（中危）

#### P2-1. [便携包构建脚本] 构建失败残留约 1.6GB 暂存目录，回滚二次失败时掩盖原异常
- **文件与行号**：`scripts/build_windows_portable.ps1` 第 18、54–61、93 行
- **触发条件**：完整构建中途失败，或发布阶段移入失败后紧接着回滚移回原目录也因文件锁定失败。
- **用户/构建影响**：`.cache/portable/stage-<BuildId>` 长期残留占满磁盘；回滚失败异常覆盖原错误且不提示手动恢复目录 `$backupPath`。
- **修复建议**：外层加 `try/finally` 在非发布成功时清理或提示暂存目录；回滚内层加 `try/catch` 打印 `$backupPath` 手动恢复指引后再重抛原异常。
- **回归验证方法**：在临时目录模拟发布失败与回滚失败，确认输出包含原始异常与备份恢复路径且不残留孤儿 staging 目录。

#### P2-2. [Windows 客户端 UI] “稳定模式”复选框切页丢失勾选态，外部下载链接未统一走系统浏览器
- **文件与行号**：`apps/windows-client/src/main.tsx` 第 423–426、516–517 行
- **触发条件**：在“转写任务”勾选稳定模式后切到其他页签再返回；点击模型管理页外部链接。
- **用户影响**：返回后复选框显示未勾选，但 `segmentSeconds=300`/`computeType=int8_float16` 仍生效，界面与实际参数不一致；`target="_blank"` 行为依赖 WebView2 默认策略。
- **修复建议**：将稳定模式勾选态改为受控状态（由 `settings` 或 `App` state 驱动）；外部链接改由 Tauri shell/opener 显式唤起系统浏览器。
- **回归验证方法**：勾选稳定模式 → 切至“使用帮助” → 返回“转写任务”，验证仍保持勾选；点击镜像下载链接验证由默认浏览器打开。

#### P2-3. [本地启动脚本 `启动可视化界面.ps1`] 7860 端口被他用时误开浏览器，且 WSL 路径转换不兼容单引号/UNC 路径
- **文件与行号**：`启动可视化界面.ps1` 第 30–56 行
- **触发条件**：使用 `-UseWslWebUi` 且 7860 端口已被其他程序监听，或仓库路径含 `'` / 位于 UNC 共享路径。
- **用户影响**：打开非 AI Audio 页面，或 `wsl.exe` 内 `cd` 失败等待 30 秒超时。
- **修复建议**：改用 `wslpath -a` 转换路径并转义单引号；端口已占用时提示确认或引导传入 `-Port`。
- **回归验证方法**：占用 7860 端口及在含特殊字符目录运行 `-UseWslWebUi`，核对提示准确。

#### P2-4. [文档与版本一致性] `README.md` 模型说明滞后于中文文档，`tauri.conf.json` 版本号与引擎不一致
- **文件与行号**：`README.md` 第 160–179 行、`apps/windows-client/src-tauri/tauri.conf.json` 第 4 行（`0.1.0`）对比 `apps/local-engine/engine_cli.py` 第 36 行（`0.2.0`）
- **触发条件**：按英文 README 准备 `medium`/`small` 模型，或比对二进制版本号。
- **用户影响**：英文 README 仍仅写 `large-v3` 所需的 `preprocessor_config.json`/`vocabulary.json` 与 Web UI 下载；客户端版本与引擎版本未统一。
- **修复建议**：同步 `README.md` `## Model Files` 段落；发版前统一对齐桌面端与引擎版本号。
- **回归验证方法**：人工对照 `README.md` 与 `docs/USAGE.zh-CN.md` 模型清单一致，检查 `AI Audio.exe` 属性版本号。

---

### P3（低危）

#### P3-1. [转写流水线] 正常全量转写仍对大视频全盘计算 SHA-256；无字幕回退缺提示文案；存在死代码 `validate_segment_lengths`
- **文件与行号**：`scripts/transcribe_course.py` 第 230–232、389–408、663–671 行
- **触发条件与影响**：机械硬盘处理数 GB 视频时切分后额外耗时数几十秒且无进度事件；静音视频生成空白骨架教程缺少说明；`validate_segment_lengths` 已无引用。
- **修复建议**：为摘要计算增加进度事件或在文档说明耗时；`write_tutorial` 在 `not segments` 时写入“未识别到语音字幕”提示；清理死代码 `validate_segment_lengths`。
- **回归验证方法**：新增 `segments=[]` 单测断言提示文案，全仓搜索确认无 `validate_segment_lengths` 引用。

#### P3-2. [预留 OpenResty API] 路由未限制 HTTP Method，宿主反代模板写死示例证书路径
- **文件与行号**：`services/openresty-api/conf/nginx.conf` 第 55–97 行、`deploy/aliyun/nginx-https.example.conf` 第 11–12 行
- **修复建议**：补充 `limit_except` 约束；将 `nginx-https.example.conf` 与 `render-nginx-conf.sh` 中的证书路径参数化。
- **回归验证方法**：`GET` 请求 `POST` 路由返回 `405`；自定义证书路径渲染通过 `nginx -t`。

---

## 四、预留 OpenResty API 目标环境待验证事项（单列）

云端 API 上线前须在目标测试/预发环境逐项实测：

1. **容器启动与 Lua 依赖实测**：运行 `docker compose -f docker-compose.dev.yml up -d --build` 及 `docker-compose.aliyun.yml`，确认 `resty.openssl.rand` 与 `resty.openssl.hmac` 正常加载未降级。
2. **迁移 `001`–`005` 幂等与账号分层**：分别在空库和存量库用 DDL 账号执行 `apply-migrations.sh`，核对 `005_align_model_catalog.sql` 结果，再以仅 DML 应用账号验证 `/v1/models/catalog`（`source="mysql"`）。
3. **鉴权与验证码动态边界测试**。核对会话接口拒绝刷新令牌，验证码拒绝非有限坐标与畸形点击数据，达到五次失败后失效，失败期间有效期保持递减。
4. **反代 IP、HTTPS 证书与日志脱敏**：经真实宿主 Nginx/SLB 验证客户端 IP 获取与伪造头拦截，替换示例证书路径，抽检容器 `docker logs` 与宿主 `access.log` 无明文 IP/手机号/验证码/JWT。
5. **重启脚本与短信闭环**：验证修复后 `restart-api.sh` 在依赖预热期间正确重试且默认只读不写库；封闭测试 `SMS_DRY_RUN=true` 及正式阿里云短信凭据发送。

---

## 五、发布阻断项与实测证据边界

### 发布阻断项

- **Windows 便携版正式公开发行阻断项**：`P0-1`（GPLv3 FFmpeg 合规 + 缺失 `LICENSE` + `-FfmpegUrl` 缓存键 bug）、`P1-1`（`AI Audio.exe` 控制台黑框误关强杀转写）；强烈建议同步修复 `P1-2`（升级后 `localStorage` 旧路径粘滞）与 `P1-3`（前端异常吞错与切片秒数校验）后重打发行 ZIP。
- **云端 OpenResty API 上线阻断项（不阻塞离线 Windows 便携版）**：`P0-2`、`P1-4` 及第四节全部目标环境动态验证。

### 已实测结论 vs 仍缺证据项

| 类别 | 明细 |
| --- | --- |
| **本次已独立实测** | ① `70bf4f0..86eec08` 提交祖先关系与合并完整性；② 发行 ZIP 大小（`1,624,776,609` 字节）、SHA-256（`a450ac5d...`）、7,781 条目/7,014 文件、空 `models/`/`output/`、0 残留、脚本哈希一致；③ 包内 `python.exe` 执行 `engine_cli.py --version` 与 `gpu-status` 正常；④ 包内 `ffmpeg.exe -version` 确认为 `gyan.dev` GPLv3 构建；⑤ `AI Audio.exe` PE Subsystem = `3 (CUI)`；⑥ `python -B -m unittest discover -s tests -v` 12/12 通过（含真实 `ffmpeg` 抽帧与切片 manifest）；⑦ 全仓库 21 个 Markdown 文件 74 条内部链接/锚点 0 失效、`docs/README.md` 索引 20/20 覆盖；⑧ `dist-portable-backups/` 旧包模型与输出完整保留。 |
| **仍缺独立实测证据** | ① 干净无开发环境的 Windows 机器解压 `AI-Audio-Windows-Portable-de87782.zip` 实机跑通双击启动、在线下载模型与完整 GPU/CPU 转写（第 7 节验收是在原开发构建机 RTX 5070 Ti 复用备份模型完成）；② 无 NVIDIA 显卡（CPU-only）机器自动切 CPU/`int8` 转写与显存不足稳定模式；③ 旧目录被占用锁定时的 `Publish-PortableDirectory` 失败恢复实测；④ Gradio Web UI 下载并解压 `tutorial.zip` 实测；⑤ 实时 Docker/MySQL/Redis/ECS 环境中 OpenResty Lua 代码、迁移 `005` 与 HTTPS 反代实测。 |
