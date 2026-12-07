# AI Audio 使用说明书

AI Audio 是一个本地视频课程转写工具，可以把课程视频转换为：

- `SRT` 字幕文件
- 带时间轴的 Markdown 文稿
- 含视频画面的图文教程草稿
- 实施方案草稿

当前推荐普通用户使用 **Windows 便携客户端**。开发者或高级用户也可以使用本地 Web UI 和命令行。

## 1. 适用场景

AI Audio 适合处理：

- 视频课程
- 录屏教程
- 会议录制
- 访谈视频
- 需要二次整理成学习笔记或执行方案的视频资料

不适合直接处理：

- 背景噪声非常大的视频
- 多人同时说话严重重叠的视频
- 音频缺失、音轨损坏或加密保护的视频文件

## 2. Windows 便携版快速开始

便携版无需另装 Python、WSL 或 ffmpeg，解压后即可运行。首次准备模型需要网络，或由用户手动放入已下载的模型文件；运行界面需要 Microsoft Edge WebView2 Runtime。

移动便携目录后，默认模型位置会随程序移动。若此前选用了自定义目录且该目录仍可访问，程序会继续使用它。可以在“模型管理”切回默认目录。

目录结构：

```text
AI-Audio-Windows-Portable/
  AI Audio.exe
  README.txt
  engine/
  scripts/
  python/
  ffmpeg/
  cuda/
  models/
  output/
```

使用步骤：

1. 解压 `AI-Audio-Windows-Portable`。
2. 双击 `AI Audio.exe`。
3. 点击“准备转写模型”，选择“下载并使用”即可。已有模型或需要离线准备时，参见[模型准备](#5-模型准备)。
4. 进入“转写任务”，选择视频文件。
5. 确认语言、设备、精度、切片秒数。
6. 点击“开始转写并生成文档”。
7. 完成后点击“打开目录”查看结果。

便携版默认本地免登录使用，不需要手机号、验证码或游客试用 token。

## 3. 视频文件要求

支持格式：

- `.mp4`
- `.mkv`
- `.mov`
- `.webm`
- `.avi`
- `.flv`

推荐格式：

- 视频编码：H.264
- 音频编码：AAC
- 容器格式：`.mp4`

可以直接选择中文文件名的视频。`course_01.mp4` 的默认输出目录为 `course_01/`。文件名中的中文、空格等会替换为下划线，首尾的点、下划线和连字符会去掉。名称发生变化时追加根据原名（去扩展名）计算的 8 位短哈希，例如 `第一课.mp4` 会生成 `course_<8位哈希>/`。同一输出位置下，来自不同目录的同名视频会共用结果目录。处理这类视频时可改名，或使用 CLI 的 `--output-dir`。命令行示例采用以下名称。

```text
course_01.mp4
```

## 4. 视频时长建议

AI Audio 会先提取音频，再按片段转写，不会把整条视频一次性放入显存。

建议：

- `0-60 分钟`：可直接处理。
- `60-120 分钟`：可处理，建议保持电脑不要休眠。
- `超过 120 分钟`：建议按章节拆成多个视频。

默认切片长度：

```text
600 秒
```

如果显存不足、处理失败或机器不稳定，建议开启稳定模式：

```text
切片秒数：300
计算精度：int8_float16
```

CPU 模式也可使用，但速度会明显慢于 NVIDIA GPU。

## 5. 模型准备

Windows 便携包需要单独准备一个语音转写模型。三个受支持的模型任选一个，文件就绪后可以离线转写。

### 在客户端内下载

1. 打开“模型管理”。首次使用推荐 `small`（约 500 MB，CPU 可用）。也可以按下表选择其他模型。
2. 点击“下载并使用”。客户端通过镜像站下载，放入该模型卡片显示的目录，并在检查必需文件后自动选中。
3. 看到“已就绪”后，点击“前往转写任务”。若下载失败，按下文手动准备。

| 模型 | 预计下载量 | 适用场景 | 目录名 |
| --- | --- | --- | --- |
| `small` | 约 500 MB | 初次使用、CPU 或低显存 | `faster-whisper-small` |
| `medium` | 约 1.5 GB | 平衡速度与质量，推荐 NVIDIA GPU | `faster-whisper-medium` |
| `large-v3` | 约 3 GB | 优先考虑转写质量，推荐 8 GB 及以上显存的 NVIDIA GPU | `faster-whisper-large-v3` |

### 手动下载或复制模型

1. 在模型卡片打开“镜像文件列表”或“Hugging Face 文件列表”，下载同一模型的全部必需文件。离线电脑可以先在联网电脑上下载，再复制整套文件。
2. 在该卡片的“手动放入目录”点击“打开目录”，客户端会打开或创建对应目录。将文件直接放进这一层。
3. 点击“重新扫描”。看到“文件齐全”后点击“使用”。如果仍提示缺失，按卡片列出的文件名核对存放目录、后缀和文件大小。

| 模型 | 文件列表 | 必需文件 |
| --- | --- | --- |
| `small` | [镜像](https://hf-mirror.com/Systran/faster-whisper-small/tree/main) · [Hugging Face](https://huggingface.co/Systran/faster-whisper-small/tree/main) | `config.json`、`model.bin`、`tokenizer.json`、`vocabulary.txt` |
| `medium` | [镜像](https://hf-mirror.com/Systran/faster-whisper-medium/tree/main) · [Hugging Face](https://huggingface.co/Systran/faster-whisper-medium/tree/main) | `config.json`、`model.bin`、`tokenizer.json`、`vocabulary.txt` |
| `large-v3` | [镜像](https://hf-mirror.com/Systran/faster-whisper-large-v3/tree/main) · [Hugging Face](https://huggingface.co/Systran/faster-whisper-large-v3/tree/main) | `config.json`、`model.bin`、`tokenizer.json`、`preprocessor_config.json`、`vocabulary.json` |

请保留原文件名，并从页面的下载按钮取得实际的 `model.bin`。该文件通常有数百 MB 至数 GB。如果只有几 KB，可能误存了网页或 Git LFS 指针，需要重新下载。客户端扫描只检查必需文件是否存在且非空。

### 保存位置和旧模型复用

默认根目录是 `AI Audio.exe` 旁的 `models`。例如，程序解压在 `D:\AI Audio` 时，`small` 使用以下结构。

```text
D:\AI Audio\
├── AI Audio.exe
└── models\
    └── faster-whisper-small\
        ├── config.json
        ├── model.bin
        ├── tokenizer.json
        └── vocabulary.txt
```

如果文件在压缩包、`main` 或 `snapshots` 子目录中，请提取到上述同一层。已在其他位置准备好模型时，点击“选择已有模型目录”，选中原来的模型根目录或表中的标准模型子目录，扫描后即可使用。自定义位置以客户端显示的“当前模型根目录”和各模型的“手动放入目录”为准。

## 6. 转写参数说明

常用参数：

| 参数 | 推荐值 | 说明 |
| --- | --- | --- |
| 语言代码 | `zh` | 便携客户端和 Web UI 默认填入 `zh`，清空后自动检测。CLI 省略 `--language` 或传入空字符串也会自动检测 |
| 切片秒数 | `600` | 默认每段 10 分钟以内 |
| 设备 | `cuda` | NVIDIA GPU 用户推荐 |
| 计算精度 | `float16` | GPU 默认推荐 |

语言字段留空时自动检测。音频切片长度填写 1 到 600 秒之间的整数。
| 稳定模式 | 关闭 | 失败或显存不足时开启 |

GPU 稳定模式会自动使用：

```text
切片秒数：300
计算精度：int8_float16
```

CPU 模式建议：

```text
设备：cpu
计算精度：int8
切片秒数：300
```

客户端切换到 CPU 时会选择 `int8`；Web UI 中请手动确认 CPU 的计算精度为 `int8`。

## 7. 输出文件说明

默认输出目录：

```text
output/<规范化后的视频名>/
```

输出结构：

```text
output/<规范化后的视频名>/
  audio/
    full.wav
    segments/
      manifest.json
      part_000.wav
      part_001.wav
  transcripts/
    <规范化后的视频名>.srt
    <规范化后的视频名>.md
  analysis/
    tutorial.md
    implementation_plan.md
    images/
      step-01-<时间毫秒>.jpg
```

文件说明：

- `transcripts/<规范化后的视频名>.srt`：字幕文件，可导入播放器或剪辑软件。
- `transcripts/<规范化后的视频名>.md`：带时间轴的 Markdown 转写文稿。
- `analysis/tutorial.md`：按字幕时间和操作词选择视频画面的图文教程草稿。
- `analysis/images/`：教程引用的视频截图；与 `tutorial.md` 保持相对位置，复制或分享时一并携带。截图提取失败时教程会标记该时间点；没有识别出字幕时会退回文本教程。若全部截图失败或无字幕，不会残留空的 `images/` 目录。
- `analysis/tutorial.zip`：仅在使用 Web UI 时额外生成的教程压缩包（包含 `tutorial.md` 及引用的 `images/`）。
- `analysis/implementation_plan.md`：根据课程内容整理出的实施方案草稿。
- `audio/full.wav`：从视频提取出的完整音频。
- `audio/segments/` 保存 WAV 切片和 `manifest.json`。清单记录源视频与各切片的内容指纹、切片参数及每段实测时长，供 CLI 复用。

生成的教程和实施方案是规则化草稿，画面与讲解不一定完全对应，正式发布或交付前应对照视频人工校对。

**注意重复运行：**便携客户端默认写入便携包下的 `output/`，CLI 默认写入当前工作目录下的 `output/`。对同一视频重复运行会覆盖同名结果、替换音频切片，并自动清理旧的 `analysis/images/step-*.jpg` 与陈旧 `analysis/tutorial.zip` 以保证结果一致。若需保留历史版本，请先备份旧目录，或在 CLI 中用 `--output-dir` 指定独立目录。

## 8. 可选 WSL Web UI 使用

Windows 便携客户端是默认路径。Web UI 仅适合需要 Gradio 界面且已配置 WSL 环境的开发者或高级用户。

在 PowerShell 进入项目目录：

```powershell
cd E:\AI-PROJECT\ai-audio
```

启动：

```powershell
.\启动可视化界面.ps1 -UseWslWebUi
```

浏览器打开：

```text
http://127.0.0.1:7860
```

操作流程：

1. 检查 GPU 和模型状态。
2. 上传一个视频文件。
3. 设置语言、设备、精度和切片秒数。
4. 点击开始转写。
5. 下载生成的 SRT、Markdown 文稿、图文教程 ZIP 和实施方案。解压 ZIP 后打开其中的 `tutorial.md`；如包含 `images/`，请保留其与教程的相对位置。

Web UI 会将上传的视频另存到项目的 `input/uploads/`。重复上传遇到同名文件时，副本依次加上 `_1`、`_2` 等后缀，输出目录也随副本名变化。处理完成后，可按需清理这些副本及其输出。

## 9. 命令行使用

在 WSL 或已配置 Python 环境中执行。

GPU 默认模式：

```bash
source ~/venvs/faster-whisper/env.sh
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 600 \
  --device cuda \
  --compute-type float16
```

GPU 稳定模式：

```bash
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 300 \
  --device cuda \
  --compute-type int8_float16
```

CPU 模式：

```bash
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 300 \
  --device cpu \
  --compute-type int8
```

为任务指定独立输出目录，可在上述命令中追加 `--output-dir output/course_01_run2`。CLI 不指定 `--language` 时自动检测；`--segment-seconds` 必须在 1 到 600 之间。

要复用已有 WAV 切片，在相同输出目录运行时加上 `--skip-audio`。程序会核对源视频文件名、大小和 SHA-256，核对切片参数、连续编号、各切片内容和实测时长，再按实际时长累计字幕时间。若提示清单缺失、旧版本缺少校验信息或内容不匹配，去掉 `--skip-audio` 重新运行一次即可重建。要保留旧结果，可同时指定新的 `--output-dir`。

## 10. 硬件与耗时参考

实际速度取决于视频音质、模型大小、CPU/GPU、磁盘速度和显存状态。

粗略参考：

| 硬件 | 推荐模型 | 25 分钟视频参考 |
| --- | --- | --- |
| NVIDIA GPU 8GB+ | large-v3 | 通常明显快于 CPU |
| NVIDIA GPU 低显存 | medium 或 small | 建议稳定模式 |
| 普通 CPU | small 或 medium | 可能需要数倍视频时长 |

如果电脑风扇明显升高、显存占满或任务失败，优先切换稳定模式。

## 11. 常见问题

### 模型未就绪

进入“模型管理”，按卡片上的“缺失或为空”提示检查文件。详细文件清单与目录示例见[模型准备](#5-模型准备)。

### GPU 不可用

Windows 便携版需要本机 NVIDIA 驱动正常，并且 CUDA/cuDNN 运行库可被本地 engine 加载。若 GPU 模式失败，先切换：

```text
设备：cpu
计算精度：int8
```

### 显存不足

使用稳定模式：

```text
切片秒数：300
计算精度：int8_float16
```

也可以换用 `medium` 或 `small` 模型。

### 转写内容有错字

专有名词、品牌名、人名、软件名可能识别不准。正式使用前建议人工校对 SRT 和 Markdown 文稿。

### 可选 WSL Web UI 打不开

检查服务是否运行：

```powershell
wsl.exe -d Ubuntu-22.04 -- pgrep -af scripts/app.py
```

停止服务：

```powershell
wsl.exe -d Ubuntu-22.04 -- pkill -f scripts/app.py
```

### 便携版打不开

确认系统已安装 Microsoft Edge WebView2 Runtime。Windows 11 通常已自带。

### 输出目录没有文件

检查界面错误提示。常见原因：

- 视频文件路径无权限访问
- 模型文件不完整
- ffmpeg 运行失败
- GPU 模式加载失败
- 磁盘空间不足

## 12. 数据与隐私

Windows 便携版和本地 Web UI 的视频处理默认在本机完成：

- 视频、字幕、截图和 Markdown 文稿由本地流水线处理，不上传到项目云端 API。
- 模型文件保存在本地模型目录。
- 模型下载会连接外部模型站点；Web UI 会另存视频副本，输出、音频和截图保存在本地目录。

后续如接入云端账号、版本更新或大模型 API，应以对应版本的隐私说明为准。
