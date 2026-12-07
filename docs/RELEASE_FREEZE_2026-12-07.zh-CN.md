# AI Audio 封板记录（2026-12-07）

本次封板对象为 Windows 便携版内部候选包和对应的 `main` 源码。Windows 对外公开及商业分发暂缓，OpenResty API 上线暂缓。第三方复核覆盖的旧包及其结论已归档。[第三方封板复核](RELEASE_AUDIT_86eec08.zh-CN.md)

## Windows 便携版

| 项目 | 记录 |
| --- | --- |
| 构建提交 | `abf0438c384cea3c5f37b09f91c47c175c5981d7` |
| 构建命令 | `npm run client:portable` |
| 归档文件 | `dist-portable/AI-Audio-Windows-Portable-abf0438.zip` |
| 字节数 | 1,519,750,510 |
| SHA-256 | `1c42d9a42c92cfe787f270f91e17d3695908732e10e92cdb1ef4b650a12bd95c` |
| ZIP 内容 | 7,483 个条目，含 6,733 个文件。已完整解压校验，`models/` 和 `output/` 均为空 |

- 历史归档 `AI-Audio-Windows-Portable-de87782.zip` 的 SHA-256 复核与原有记录一致。
- 便携包使用 FFmpeg 8.1.4 LGPL 共享库构建，默认构建校验上游签名及源码 SHA-256。包内附工程许可、FFmpeg 对应源码及构建配方、第三方组件清单、Python 依赖通知和对应到所附 DLL 的 Intel OpenMP 法律文本。便携引擎直接读取预处理生成的 PCM WAV，包中已移除 PyAV 及其 x264/x265 DLL。
- 桌面 release 主进程采用 Windows GUI 子系统，后台子进程使用 `CREATE_NO_WINDOW`。已修复失效自定义模型路径回退、转写与模型交互错误提示、切片秒数限制和稳定模式切页保留。
- 12 项本地单元测试通过，使用包内 FFmpeg 的同一套测试也通过。Windows 11 x64 开发机上的独立解压副本通过 CPU（`int8`）和 RTX 5070 Ti（`cuda/float16`）真实转写。92.008 秒中文文件名视频在语言留空时识别为中文，生成 3 个音频切片、17 条字幕、`analysis/tutorial.md` 和 2 张 JPEG。两次输出目录均为 `course_5d4eb38f`。同输入重跑后预置的旧 `step-999.jpg` 和 `tutorial.zip` 均消失，教程中的图片引用与目录一致。
- 解压版引擎使用独立 Hugging Face 缓存，以匿名方式从镜像下载了 `small` 模型。权重文件为 483,546,902 字节，SHA-256 为 `3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671`。下载完成后用该模型跑通 CPU 转写，生成 24 条字幕和 2 张 JPEG。
- 客户端在不同目录解压、新 WebView2 数据目录及精简 PATH 下启动并加载首页，首次扫描显示 0 个模型。当前桌面锁定期间未完成界面交互验收。全新 Windows 机器上的首次双击、在线下载及完整转写，以及物理无 NVIDIA 显卡机器的 CPU 验收，均仍待验证。
- 公开分发门禁仍需核对最终发布页和应用条款对 CUDA、cuDNN 转分发条款的落实，以及 Intel 所附 oneTBB 补充条款对本包的适用范围。[FFmpeg 许可说明](https://ffmpeg.org/legal.html) · [NVIDIA CUDA 许可](https://docs.nvidia.com/cuda/eula/) · [NVIDIA cuDNN 许可](https://docs.nvidia.com/cudnn/latest/reference/eula/) · [Intel OpenMP 对应 NuGet 包](https://www.nuget.org/packages/intelopenmp.redist.win/2025.3.0.640)

## OpenResty API

- 云端整改纳入 `8253ad6`。验证码坐标校验要求有限数字，Redis 原子累计失败次数并沿用原有效期，签发凭证使用 OpenSSL 安全随机且只能使用一次。反代只信任显式配置的地址。宿主 Nginx 模板覆写客户端 IP 头，访问日志使用脱敏格式。
- `restart-api.sh` 按响应体的健康状态继续重试。冒烟脚本输出已去除令牌和验证码图片内容。迁移脚本支持独立 DDL 账号变量，数据库升级仍按既有迁移顺序。
- 22 个 Lua 文件通过 LuaJIT 编译检查，验证码回归通过。部署脚本通过 Bash 语法检查以及健康降级重试、日志脱敏和迁移账号的模拟验证。
- 本次证据限于源码、LuaJIT 和脚本模拟。目标 Docker/MySQL/Redis/ECS 的动态验收、`005_align_model_catalog.sql` 实际迁移、宿主证书路径及运行时日志脱敏仍待验证。[云端部署文档](DEPLOYMENT.zh-CN.md) · [云端测试说明](../tests/cloud/README.md)
