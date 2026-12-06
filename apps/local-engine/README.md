# 本地转写引擎

`engine_cli.py` 是 Windows 客户端调用 Python 转写流水线的入口。它使用 `scripts/transcribe_course.py` 完成实际处理，不依赖 Gradio。整体调用链见[架构文档](../../docs/product/ARCHITECTURE.md)。

## 子命令

在仓库根目录运行；模型查询和转写需要相应文件，视频检查需要 `ffprobe`，实际转写还需要 ffmpeg 和已安装的 faster-whisper：

```bash
python apps/local-engine/engine_cli.py --version
python apps/local-engine/engine_cli.py model-catalog --model-dir models
python apps/local-engine/engine_cli.py model-status --model-dir models
python apps/local-engine/engine_cli.py gpu-status
python apps/local-engine/engine_cli.py probe input/course_01.mp4
```

模型下载会访问外部模型站点，例如：

```bash
python apps/local-engine/engine_cli.py download-model --model-dir models --model-id small
```

转写示例：

```bash
python apps/local-engine/engine_cli.py transcribe input/course_01.mp4 \
  --model-dir models --model-id small --language zh \
  --device cpu --compute-type int8 --segment-seconds 300 \
  --output-dir output/course_01 --jsonl
```

`--model-dir` 指模型父目录，也可选择标准模型子目录；`--model-id` 支持 `large-v3`、`medium`、`small`。完整参数见 `python apps/local-engine/engine_cli.py transcribe --help`；模型文件要求、结果目录和重跑覆盖风险见[使用说明](../../docs/USAGE.zh-CN.md)。

## 与客户端的通信

- 客户端以子进程运行引擎，便携包中优先使用内置 Python、engine、ffmpeg 和 CUDA 路径。
- `--jsonl` 启用转写阶段 JSON 事件，结束时输出 `event=complete` 和结果路径。标准输出还可能包含普通日志，并非每一行都是 JSON；Tauri 后端忽略无法解析为 JSON 的行。
- 当前 Tauri 使用进程结束后收集输出的方式；事件列表在任务结束后返回界面，不能视为实时进度流。
- `AI_AUDIO_FFMPEG_DIR` 和 `AI_AUDIO_CUDA_DIR` 由客户端根据便携目录设置，引擎用其查找对应程序或库。
