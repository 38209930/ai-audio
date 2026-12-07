# Windows 客户端

Tauri + React 便携客户端提供视频选择、本地模型管理、转写参数和结果路径。当前版本本地免登录；转写、图文教程与实施方案均由本地引擎生成。操作步骤见[使用说明](../../docs/USAGE.zh-CN.md)。

## 开发

在仓库根目录安装依赖并启动 Tauri 开发模式：

```bash
npm install
npm --workspace apps/windows-client run tauri dev
```

仅构建前端可运行 `npm --workspace apps/windows-client run build`。Tauri 开发和构建需要 Rust、Cargo 及对应平台构建工具；开发模式还需可用的 Python、ffmpeg、依赖和模型。

## 便携包构建

在具备 Windows 构建工具的机器上运行：

```powershell
npm run client:portable
```

输出为 `dist-portable/AI-Audio-Windows-Portable/`，包含 `AI Audio.exe`、`engine/`、`scripts/`、`python/`、`ffmpeg/`、`cuda/`、`models/` 和 `output/`。模型不会内置，用户需下载或手动准备。默认完整构建包含 NVIDIA 运行库，GPU 模式仍需要可用的显卡和驱动；构建选项见[开发文档](../../docs/DEVELOPMENT.md#8-windows-便携版构建)。

完整构建在独立目录准备新包，发布时把已有便携目录整体保存到 `dist-portable-backups/AI-Audio-Windows-Portable-<构建标识>/`。新包的 `models/` 和 `output/` 为空。升级后可在“模型管理”中选择备份里的 `models/`，原有转写结果也在备份中。开发用的 `-SkipRuntimeDownload` 会在现有便携目录就地更新程序与脚本。

## 界面行为

- 视频选择页显示文件名、大小、格式、时长和本地路径，不预览视频或图片。
- 便携目录自带的默认模型路径随位置变化，已失效的自定义路径会提示并回退到默认值。仍有效的自定义路径会继续使用，“恢复默认目录”可切回便携包内的 `models/`。
- 分段秒数可填 1 到 600 的整数。语言留空时由转写引擎检测。
- 转写完成后显示结果路径，用户可点击打开输出目录。
- 教程 Markdown 以相对路径引用截图；复制时需保留图片目录。
