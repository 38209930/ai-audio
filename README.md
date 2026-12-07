# AI Audio Course Transcription

AI Audio turns a local course video into editable notes. It extracts and transcribes the audio with faster-whisper, then uses timestamps in the transcript to select frames from the video.

- SRT subtitles
- Markdown timeline transcript
- Illustrated tutorial draft with timestamped video frames
- Implementation-plan draft

It includes a Windows portable client, an optional WSL Gradio Web UI, and a command-line workflow. The Windows portable client is the default path and does not require users to install WSL, Python, or ffmpeg.

## Features

- Local Web UI at `http://127.0.0.1:7860`
- Windows portable client with local model management
- GPU transcription with faster-whisper and CTranslate2
- Automatic audio extraction and chunking with ffmpeg
- Default 10-minute audio segments to reduce failure risk
- Automatic model check and optional download from `hf-mirror.com`
- Offline local model support
- Subtitles, transcript, illustrated tutorial and implementation plan in the local output directory
- Stable mode for lower VRAM usage: 5-minute chunks and `int8_float16`

## Windows workflow

1. Open `AI Audio.exe`. Local transcription requires no account.
2. Open **模型管理** to select an existing local model or download one.
3. In **转写任务**, choose a video. Clear the language field for automatic detection.
4. Start transcription and open the output directory when the task finishes.
5. Share `analysis/tutorial.md` together with its sibling `images/` folder. The optional Web UI offers a tutorial ZIP containing both.

## Requirements

Recommended Windows portable environment:

- Windows 11
- NVIDIA GPU with Windows CUDA/cuDNN runtime support for GPU mode
- GitHub CLI only if you plan to publish or contribute

The project has been validated on RTX 5070 Ti with faster-whisper `large-v3`.

## Quick Start

Clone the repository:

```bash
git clone https://github.com/38209930/ai-audio.git
cd ai-audio
```

Build the Windows portable client:

```powershell
npm install
npm run client:portable
```

Building the portable client requires Rust, Cargo, Microsoft x64 C++ Build Tools, the Windows SDK, and Git for Windows with Bash and GnuPG. The package includes the FFmpeg source and license materials under `THIRD_PARTY_NOTICES/`.

Run:

```text
dist-portable/AI-Audio-Windows-Portable/AI Audio.exe
```

On first use, open **模型管理** and download one ASR model, or place model files manually under `models/<model-id>/`.

## Optional WSL Web UI Quick Start

Install inside WSL:

```bash
bash scripts/setup_wsl_faster_whisper.sh
```

Start the Web UI from PowerShell:

```powershell
.\启动可视化界面.ps1 -UseWslWebUi
```

Open:

```text
http://127.0.0.1:7860
```

If the model is missing, click **检查/下载模型** in the Web UI. The default model is:

- Mirror: https://hf-mirror.com/Systran/faster-whisper-large-v3/tree/main
- Original: https://huggingface.co/Systran/faster-whisper-large-v3

## Optional WSL Command-Line Usage

Activate the environment and run:

```bash
source ~/venvs/faster-whisper/env.sh
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 600 \
  --device cuda \
  --compute-type float16
```

For a more conservative mode:

```bash
python scripts/transcribe_course.py input/course_01.mp4 \
  --language zh \
  --model models/faster-whisper-large-v3 \
  --segment-seconds 300 \
  --device cuda \
  --compute-type int8_float16
```

## Output

For `input/course_01.mp4`, output is written to:

```text
output/course_01/
  audio/full.wav
  audio/segments/manifest.json
  audio/segments/part_000.wav
  transcripts/course_01.srt
  transcripts/course_01.md
  analysis/tutorial.md
  analysis/images/step-*.jpg
  analysis/implementation_plan.md
```

Large media files, generated outputs, and model files are ignored by Git.

## Documentation

- 文档中心: [docs/README.md](docs/README.md)
- 使用说明书: [docs/USAGE.zh-CN.md](docs/USAGE.zh-CN.md)
- 开发文档: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)
- 部署文档: [docs/DEPLOYMENT.zh-CN.md](docs/DEPLOYMENT.zh-CN.md)
- Contributing guide: [CONTRIBUTING.md](CONTRIBUTING.md)
- Commercial product roadmap: [docs/product/IMPLEMENTATION_PLAN.md](docs/product/IMPLEMENTATION_PLAN.md)
- Product architecture: [docs/product/ARCHITECTURE.md](docs/product/ARCHITECTURE.md)
- Aliyun deployment scripts: [deploy/aliyun/README.md](deploy/aliyun/README.md)

## Commercial Desktop Roadmap

The current repository now includes a staged commercial desktop plan:

- Windows first with Tauri + React
- OpenResty/Lua cloud API
- MySQL account, SMS, model catalog, and version data
- Required model management before transcription
- Optional user-configured LLM API for `solution.md`
- Future subtitle translation and macOS DMG support

The original local Gradio tool and CLI remain available while the desktop product is developed.

## Model Files

By default, the local model directory is:

```text
models/faster-whisper-large-v3/
```

Required files:

```text
config.json
model.bin
preprocessor_config.json
tokenizer.json
vocabulary.json
```

The Web UI can download them automatically from `hf-mirror.com`. Manual download is also supported.

## Project Status

This project is a practical local workflow tool. The transcription pipeline is implemented and tested; the tutorial and implementation-plan outputs are deterministic drafts generated from the transcript and are intended for review and editing.

## License

MIT License. See [LICENSE](LICENSE).
