#!/usr/bin/env python3
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from tempfile import NamedTemporaryFile
from typing import Callable, Iterable
from zipfile import ZipFile

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")
if hasattr(sys.stderr, "reconfigure"):
    sys.stderr.reconfigure(encoding="utf-8")

DEFAULT_MODEL = "models/faster-whisper-large-v3"
REQUIRED_MODEL_FILES = (
    "config.json",
    "model.bin",
    "preprocessor_config.json",
    "tokenizer.json",
    "vocabulary.json",
)

_WINDOWS_DLL_DIRECTORY_HANDLES: list[object] = []
SEGMENT_MANIFEST_NAME = "manifest.json"
ZH_TUTORIAL_CUES = ("选择", "上传", "点击", "输入", "设置", "安装", "打开")
EN_TUTORIAL_CUE_PATTERNS = tuple(
    re.compile(rf"\b{word}\b", re.IGNORECASE) for word in ("select", "click", "upload", "enter")
)


def required_model_files(path: Path) -> tuple[str, ...]:
    if path.name in {"faster-whisper-small", "faster-whisper-medium"} or (
        path.name != "faster-whisper-large-v3" and (path / "vocabulary.txt").is_file()
    ):
        return ("config.json", "model.bin", "tokenizer.json", "vocabulary.txt")
    return REQUIRED_MODEL_FILES


def missing_model_files(path: Path) -> list[str]:
    return [name for name in required_model_files(path)
            if not (path / name).is_file() or not (path / name).stat().st_size]


@dataclass
class TranscriptSegment:
    index: int
    start: float
    end: float
    text: str


@dataclass
class ProcessResult:
    output_dir: Path
    full_audio: Path
    audio_segments: list[Path]
    srt: Path
    transcript_md: Path
    tutorial_md: Path
    implementation_plan_md: Path
    subtitle_count: int
    duration_seconds: float


def media_process_flags() -> int:
    if os.name == "nt" and os.environ.get("AI_AUDIO_DESKTOP") == "1":
        return subprocess.CREATE_NO_WINDOW
    return 0


def run(command: list[str]) -> None:
    print("+ " + " ".join(command), flush=True)
    subprocess.run(command, check=True, creationflags=media_process_flags())


def safe_stem(path: Path) -> str:
    raw = path.stem
    stem = re.sub(r"[^A-Za-z0-9._-]+", "_", raw).strip("._-")
    base = stem or "course"
    if base != raw:
        digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:8]
        return f"{base}_{digest}"
    return base


def looks_like_local_path(value: str) -> bool:
    return (
        value.startswith("~")
        or value.startswith(".")
        or "/" in value
        or "\\" in value
    )


def resolve_model_argument(model: str, allow_download: bool) -> str:
    if looks_like_local_path(model):
        model_path = Path(model).expanduser()
        missing = missing_model_files(model_path)
        if missing:
            missing_text = ", ".join(missing)
            raise FileNotFoundError(
                f"Local model directory is incomplete: {model_path}\n"
                f"Missing files: {missing_text}\n"
                "Check the selected model directory and download the missing or empty files."
            )
        return str(model_path.resolve())

    if not allow_download:
        raise ValueError(
            f"Model '{model}' is a remote model name and would trigger automatic download.\n"
            "Use --model ~/models/faster-whisper-large-v3 after downloading the model manually, "
            "or pass --allow-download if online download is intentional."
        )

    return model


def format_srt_time(seconds: float) -> str:
    milliseconds = int(round(seconds * 1000))
    hours, remainder = divmod(milliseconds, 3_600_000)
    minutes, remainder = divmod(remainder, 60_000)
    secs, millis = divmod(remainder, 1000)
    return f"{hours:02d}:{minutes:02d}:{secs:02d},{millis:03d}"


def format_md_time(seconds: float) -> str:
    total = int(round(seconds))
    hours, remainder = divmod(total, 3600)
    minutes, secs = divmod(remainder, 60)
    return f"{hours:02d}:{minutes:02d}:{secs:02d}"


def probe_duration(path: Path) -> float:
    result = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-show_entries",
            "format=duration",
            "-of",
            "default=noprint_wrappers=1:nokey=1",
            str(path),
        ],
        check=True,
        text=True,
        capture_output=True,
        creationflags=media_process_flags(),
    )
    return float(result.stdout.strip())


def extract_audio(video: Path, full_audio: Path) -> None:
    full_audio.parent.mkdir(parents=True, exist_ok=True)
    run(
        [
            "ffmpeg",
            "-y",
            "-i",
            str(video),
            "-vn",
            "-ac",
            "1",
            "-ar",
            "16000",
            "-c:a",
            "pcm_s16le",
            str(full_audio),
        ]
    )


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        while block := source.read(1024 * 1024):
            digest.update(block)
    return digest.hexdigest()


def ordered_audio_segments(directory: Path) -> list[Path]:
    found = set(directory.glob("part_*.wav"))
    ordered = [directory / f"part_{index:03d}.wav" for index in range(len(found))]
    if set(ordered) != found:
        raise RuntimeError(f"Non-contiguous audio segments in {directory}. Remove --skip-audio to rebuild.")
    return ordered


def split_audio(
    full_audio: Path,
    segment_dir: Path,
    segment_seconds: int,
    source_video: Path | None = None,
    source_stat: os.stat_result | None = None,
) -> list[Path]:
    segment_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = segment_dir / SEGMENT_MANIFEST_NAME
    manifest_path.unlink(missing_ok=True)
    for old_file in segment_dir.glob("part_*.wav"):
        old_file.unlink()

    run(
        [
            "ffmpeg",
            "-y",
            "-i",
            str(full_audio),
            "-f",
            "segment",
            "-segment_time",
            str(segment_seconds),
            "-reset_timestamps",
            "1",
            "-c",
            "copy",
            str(segment_dir / "part_%03d.wav"),
        ]
    )
    segment_paths = ordered_audio_segments(segment_dir)
    if segment_paths:
        manifest: dict[str, object] = {
            "segmentSeconds": segment_seconds,
            "segments": [
                {"file": path.name, "duration": probe_duration(path), "sha256": file_sha256(path)}
                for path in segment_paths
            ],
        }
        if source_video is not None:
            before = source_stat or source_video.stat()
            manifest["sourceSha256"] = file_sha256(source_video)
            after = source_video.stat()
            if (
                not os.path.samestat(before, after)
                or before.st_size != after.st_size
                or before.st_mtime_ns != after.st_mtime_ns
            ):
                raise RuntimeError(f"Source video changed during audio extraction: {source_video}")
            manifest["sourceName"] = source_video.name
            manifest["sourceSize"] = after.st_size
        with NamedTemporaryFile(dir=segment_dir, delete=False) as tmp:
            temp_path = Path(tmp.name)
        try:
            temp_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            temp_path.replace(manifest_path)
        finally:
            temp_path.unlink(missing_ok=True)
    return segment_paths


def resolve_segment_offsets(
    segment_paths: list[Path],
    segment_dir: Path,
    segment_seconds: int,
    video: Path,
    skip_audio: bool,
) -> list[float]:
    manifest_path = segment_dir / SEGMENT_MANIFEST_NAME
    invalid = f"Invalid or incomplete {manifest_path}. Remove --skip-audio to re-extract audio."
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise RuntimeError(invalid) from exc
    if not isinstance(manifest, dict):
        raise RuntimeError(invalid)
    if type(manifest.get("segmentSeconds")) is not int or manifest["segmentSeconds"] != segment_seconds:
        raise RuntimeError(f"Unmatched --segment-seconds. {invalid}")
    if skip_audio and (
        manifest.get("sourceName") != video.name
        or type(manifest.get("sourceSize")) is not int
        or manifest.get("sourceSize") != video.stat().st_size
        or manifest.get("sourceSha256") != file_sha256(video)
    ):
        raise RuntimeError(f"Cached segments do not match '{video.name}'. {invalid}")
    entries = manifest.get("segments")
    if not isinstance(entries, list) or len(entries) != len(segment_paths):
        raise RuntimeError(invalid)
    offsets: list[float] = []
    elapsed = 0.0
    for path, entry in zip(segment_paths, entries):
        if not isinstance(entry, dict) or entry.get("file") != path.name:
            raise RuntimeError(invalid)
        duration = entry.get("duration")
        if type(duration) not in (int, float) or not 0 < duration <= segment_seconds + 1:
            raise RuntimeError(f"Invalid duration for {path.name}. {invalid}")
        if skip_audio:
            if entry.get("sha256") != file_sha256(path):
                raise RuntimeError(f"Audio segment content changed: {path.name}. {invalid}")
            measured = probe_duration(path)
            if not abs(duration - measured) <= 0.001:
                raise RuntimeError(f"Cached duration does not match {path.name}. {invalid}")
            duration = measured
        offsets.append(elapsed)
        elapsed += duration
    return offsets


def transcribe_segments(
    model,
    audio_segments: Iterable[Path],
    segment_seconds: int,
    language: str | None,
    beam_size: int,
    vad_filter: bool,
    progress: Callable[[str, dict[str, object]], None] | None = None,
    segment_offsets: list[float] | None = None,
) -> list[TranscriptSegment]:
    output: list[TranscriptSegment] = []
    next_index = 1

    for idx, segment_path in enumerate(audio_segments):
        match = re.search(r"part_(\d+)\.wav$", segment_path.name)
        part_index = int(match.group(1)) if match else idx
        offset = segment_offsets[idx] if segment_offsets is not None and idx < len(segment_offsets) else float(part_index * segment_seconds)
        if progress:
            progress(
                "transcribe_segment",
                {
                    "file": segment_path.name,
                    "partIndex": part_index,
                    "offset": offset,
                },
            )
        print(f"Transcribing {segment_path.name} at offset {format_md_time(offset)}", flush=True)

        segments, info = model.transcribe(
            str(segment_path),
            language=language,
            beam_size=beam_size,
            vad_filter=vad_filter,
            word_timestamps=False,
        )
        print(f"Detected language: {info.language} ({info.language_probability:.2f})", flush=True)

        for item in segments:
            text = " ".join(item.text.strip().split())
            if not text:
                continue
            output.append(
                TranscriptSegment(
                    index=next_index,
                    start=offset + float(item.start),
                    end=offset + float(item.end),
                    text=text,
                )
            )
            next_index += 1

    return output


def write_srt(path: Path, segments: list[TranscriptSegment]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as file:
        for segment in segments:
            file.write(f"{segment.index}\n")
            file.write(f"{format_srt_time(segment.start)} --> {format_srt_time(segment.end)}\n")
            file.write(f"{segment.text}\n\n")


def write_transcript_md(path: Path, title: str, segments: list[TranscriptSegment]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as file:
        file.write(f"# {title} Transcript\n\n")
        for segment in segments:
            file.write(
                f"- [{format_md_time(segment.start)} - {format_md_time(segment.end)}] {segment.text}\n"
            )


def group_segments(segments: list[TranscriptSegment], group_minutes: int = 10) -> list[tuple[str, list[TranscriptSegment]]]:
    if not segments:
        return []
    groups: dict[int, list[TranscriptSegment]] = {}
    group_seconds = group_minutes * 60
    for segment in segments:
        key = int(segment.start // group_seconds)
        groups.setdefault(key, []).append(segment)

    result = []
    for key in sorted(groups):
        start = key * group_seconds
        end = (key + 1) * group_seconds
        result.append((f"{format_md_time(start)} - {format_md_time(end)}", groups[key]))
    return result


def write_tutorial(path: Path, title: str, segments: list[TranscriptSegment]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    groups = group_segments(segments)
    with path.open("w", encoding="utf-8", newline="\n") as file:
        file.write(f"# {title} 详细教程\n\n")
        file.write("本文档根据字幕时间轴自动整理，保留课程顺序，适合作为二次学习和人工润色的基础稿。\n\n")
        file.write("## 课程结构\n\n")
        for label, items in groups:
            preview = " ".join(item.text for item in items[:6])
            file.write(f"- `{label}`：{preview}\n")
        file.write("\n## 分段教程\n\n")
        for label, items in groups:
            text = " ".join(item.text for item in items)
            file.write(f"### {label}\n\n")
            file.write("#### 课程内容整理\n\n")
            file.write(f"{text}\n\n")
            file.write("#### 学习提示\n\n")
            file.write("- 先对照本段时间轴回看视频，确认工具界面和操作位置。\n")
            file.write("- 将本段提到的工具、参数、素材和产物记录到自己的项目清单中。\n")
            file.write("- 如果涉及实际操作，建议完成一次小样测试后再进入下一段。\n\n")


def tutorial_cue_score(text: str) -> int:
    zh_hits = sum(cue in text for cue in ZH_TUTORIAL_CUES)
    en_hits = sum(bool(pattern.search(text)) for pattern in EN_TUTORIAL_CUE_PATTERNS)
    return zh_hits + en_hits


def write_video_tutorial(path: Path, video: Path, segments: list[TranscriptSegment]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    images = path.parent / "images"
    if images.is_dir():
        for old_image in images.glob("step-*.jpg"):
            old_image.unlink(missing_ok=True)
    path.with_suffix(".zip").unlink(missing_ok=True)

    if not segments:
        if images.is_dir() and not any(images.iterdir()):
            images.rmdir()
        write_tutorial(path, video.stem, segments)
        return

    max_end = max(segment.end for segment in segments)
    interval = max(60, math.ceil(max_end / 24))
    sections: dict[int, list[TranscriptSegment]] = {}
    for segment in segments:
        sections.setdefault(int(segment.start // interval), []).append(segment)

    lines = [f"# {video.stem} 图文教程", ""]
    for number, key in enumerate(sorted(sections), 1):
        items = sections[key]
        middle = (items[0].start + items[-1].end) / 2
        focus = max(items, key=lambda item: (tutorial_cue_score(item.text), -abs(item.start - middle)))
        moment = (focus.start + focus.end) / 2
        stamp = format_md_time(moment)
        frame = images / f"step-{number:02d}-{int(moment * 1000)}.jpg"
        try:
            capture = subprocess.run(
                [
                    "ffmpeg",
                    "-v",
                    "error",
                    "-ss",
                    f"{moment:.3f}",
                    "-i",
                    str(video),
                    "-map",
                    "0:v:0",
                    "-frames:v",
                    "1",
                    "-q:v",
                    "3",
                    "-f",
                    "image2pipe",
                    "-c:v",
                    "mjpeg",
                    "pipe:1",
                ],
                capture_output=True,
                timeout=30,
                creationflags=media_process_flags(),
            )
            frame_bytes = capture.stdout if capture.returncode == 0 and capture.stdout else b""
        except (OSError, subprocess.TimeoutExpired):
            frame_bytes = b""

        lines.extend([f"## {format_md_time(items[0].start)} · {focus.text[:60]}", ""])
        pos = items.index(focus) + 1
        lines.extend([" ".join(item.text for item in items[:pos]), ""])
        if frame_bytes:
            images.mkdir(parents=True, exist_ok=True)
            frame.write_bytes(frame_bytes)
            lines.extend([f"![{stamp} 视频画面](images/{frame.name})", "", f"画面时间 {stamp}", ""])
        else:
            lines.extend([f"画面时间 {stamp}（未能提取此帧）", ""])
        if pos < len(items):
            lines.extend([" ".join(item.text for item in items[pos:]), ""])

    if images.is_dir() and not any(images.iterdir()):
        images.rmdir()

    with path.open("w", encoding="utf-8", newline="\n") as file:
        file.write("\n".join(lines))


def bundle_tutorial_zip(tutorial_md: Path) -> Path:
    tutorial_bundle = tutorial_md.with_suffix(".zip")
    with ZipFile(tutorial_bundle, "w") as bundle:
        bundle.write(tutorial_md, "tutorial.md")
        content = tutorial_md.read_text(encoding="utf-8")
        seen: set[str] = set()
        for name in re.findall(r"^!\[.*?\]\((images/step-[0-9-]+\.jpg)\)$", content, re.MULTILINE):
            if name in seen:
                continue
            seen.add(name)
            image_path = tutorial_md.parent / name
            if image_path.is_file():
                bundle.write(image_path, name)
    return tutorial_bundle


def write_implementation_plan(path: Path, title: str, segments: list[TranscriptSegment]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    duration = segments[-1].end if segments else 0
    with path.open("w", encoding="utf-8", newline="\n") as file:
        file.write(f"# {title} 实施方案\n\n")
        file.write("## 目标\n\n")
        file.write("- 将课程内容转化为可执行项目步骤。\n")
        file.write("- 依据时间轴逐段复盘，提取工具、素材、操作和验收标准。\n\n")
        file.write("## 前置条件\n\n")
        file.write("- 已阅读 `transcripts/*.md` 时间轴文稿。\n")
        file.write("- 已准备课程中涉及的软件、账号、素材和测试项目。\n")
        file.write("- 已确认每个阶段的输出文件保存位置。\n\n")
        file.write("## 执行步骤\n\n")
        for number, (label, _) in enumerate(group_segments(segments), start=1):
            file.write(f"{number}. 复盘 `{label}` 对应课程内容，完成该阶段素材或操作产物，并记录问题。\n")
        if not segments:
            file.write("1. 转写完成后补充执行步骤。\n")
        file.write("\n## 验收标准\n\n")
        file.write("- 每个阶段都有明确输入、输出和保存路径。\n")
        file.write("- 关键参数和工具选择已记录，可重复执行。\n")
        file.write("- 最终产物可被打开、预览或导入后续软件继续处理。\n\n")
        file.write("## 风险与备选方案\n\n")
        file.write("- 若某个工具效果不稳定，保留同类替代工具和候选输出。\n")
        file.write("- 若生成结果不一致，回到参考图、提示词和素材顺序重新控制。\n")
        file.write("- 若课程中有专有名词识别错误，以视频画面和人工校对为准。\n\n")
        file.write("## 转写统计\n\n")
        file.write(f"- 字幕片段数：{len(segments)}\n")
        file.write(f"- 估算课程时长：{format_md_time(duration)}\n")


def process_video(
    video: Path,
    output_dir: Path | None = None,
    model: str = DEFAULT_MODEL,
    language: str | None = None,
    device: str = "cuda",
    compute_type: str = "float16",
    segment_seconds: int = 600,
    beam_size: int = 5,
    vad_filter: bool = True,
    skip_audio: bool = False,
    allow_download: bool = False,
    progress: Callable[[str, dict[str, object]], None] | None = None,
) -> ProcessResult:
    add_windows_nvidia_dll_dirs()
    video = video.expanduser().resolve()
    if not video.exists():
        raise FileNotFoundError(video)
    if segment_seconds <= 0 or segment_seconds > 600:
        raise ValueError("segment_seconds must be between 1 and 600.")

    if progress:
        progress("prepare", {"video": str(video)})

    title = safe_stem(video)
    output_dir = output_dir.expanduser().resolve() if output_dir else Path("output", title).resolve()
    audio_dir = output_dir / "audio"
    segment_dir = audio_dir / "segments"
    transcript_dir = output_dir / "transcripts"
    analysis_dir = output_dir / "analysis"
    full_audio = audio_dir / "full.wav"

    if progress:
        progress("load_model", {"model": model, "device": device, "computeType": compute_type})
    model_arg = resolve_model_argument(model, allow_download)
    from faster_whisper import WhisperModel

    try:
        whisper_model = WhisperModel(model_arg, device=device, compute_type=compute_type)
        if os.name == "nt" and whisper_model.model.device == "cuda":
            # Model construction alone does not load all CUDA libraries. Run one decode before extracting long audio.
            import numpy as np
            probe, _ = whisper_model.transcribe(np.zeros(8000, dtype=np.float32), language="en",
                                                beam_size=1, max_new_tokens=2, vad_filter=False)
            list(probe)
    except (RuntimeError, OSError, ValueError) as exc:
        if device != "cpu":
            raise RuntimeError(f"模型或 GPU 初始化失败，可改用 CPU / int8 重试。原始错误：{exc}") from exc
        raise

    if not skip_audio:
        source_stat = video.stat()
        if progress:
            progress("extract_audio", {"target": str(full_audio)})
        extract_audio(video, full_audio)
        if progress:
            progress("split_audio", {"segmentSeconds": segment_seconds})
        segment_paths = split_audio(full_audio, segment_dir, segment_seconds, source_video=video, source_stat=source_stat)
    else:
        segment_paths = ordered_audio_segments(segment_dir)

    if not segment_paths:
        raise RuntimeError(f"No audio segments found in {segment_dir}. Re-extract audio without --skip-audio.")

    segment_offsets = resolve_segment_offsets(
        segment_paths=segment_paths,
        segment_dir=segment_dir,
        segment_seconds=segment_seconds,
        video=video,
        skip_audio=skip_audio,
    )

    segments = transcribe_segments(
        model=whisper_model,
        audio_segments=segment_paths,
        segment_seconds=segment_seconds,
        language=language,
        beam_size=beam_size,
        vad_filter=vad_filter,
        progress=progress,
        segment_offsets=segment_offsets,
    )

    srt_path = transcript_dir / f"{title}.srt"
    transcript_path = transcript_dir / f"{title}.md"
    tutorial_path = analysis_dir / "tutorial.md"
    plan_path = analysis_dir / "implementation_plan.md"

    if progress:
        progress("write_files", {"subtitleCount": len(segments)})
    write_srt(srt_path, segments)
    write_transcript_md(transcript_path, title, segments)
    write_video_tutorial(tutorial_path, video, segments)
    write_implementation_plan(plan_path, title, segments)

    duration_seconds = segments[-1].end if segments else 0.0
    return ProcessResult(
        output_dir=output_dir,
        full_audio=full_audio,
        audio_segments=segment_paths,
        srt=srt_path,
        transcript_md=transcript_path,
        tutorial_md=tutorial_path,
        implementation_plan_md=plan_path,
        subtitle_count=len(segments),
        duration_seconds=duration_seconds,
    )


def add_windows_nvidia_dll_dirs() -> None:
    if os.name != "nt" or not hasattr(os, "add_dll_directory"):
        return
    for base in map(Path, sys.path):
        nvidia_dir = base / "nvidia"
        if not nvidia_dir.is_dir():
            continue
        for candidate in nvidia_dir.glob("*/*"):
            if candidate.is_dir() and any(candidate.glob("*.dll")):
                path_text = str(candidate)
                os.environ["PATH"] = path_text + os.pathsep + os.environ.get("PATH", "")
                handle = os.add_dll_directory(path_text)
                _WINDOWS_DLL_DIRECTORY_HANDLES.append(handle)


def validate_segment_lengths(segment_paths: list[Path], max_seconds: int) -> None:
    failures = []
    for path in segment_paths:
        duration = probe_duration(path)
        if duration > max_seconds + 1:
            failures.append((path.name, duration))
    if failures:
        details = ", ".join(f"{name}={duration:.2f}s" for name, duration in failures)
        raise RuntimeError(f"Audio segments exceed {max_seconds}s: {details}")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Transcribe a course video with faster-whisper.")
    parser.add_argument("video", type=Path, help="Input video path.")
    parser.add_argument("--output-dir", type=Path, help="Output directory. Defaults to output/<video-stem>.")
    parser.add_argument("--model", default=DEFAULT_MODEL, help="Model name or local model directory.")
    parser.add_argument("--allow-download", action="store_true", help="Allow remote model names that may auto-download.")
    parser.add_argument("--language", type=lambda value: value.strip() or None,
                        help="Language code, for example zh or en. Default: auto.")
    parser.add_argument("--device", default="cuda", choices=["cuda", "cpu", "auto"], help="Whisper device.")
    parser.add_argument("--compute-type", default="float16", help="CTranslate2 compute type.")
    parser.add_argument("--segment-seconds", type=int, default=600, help="Maximum audio segment length.")
    parser.add_argument("--beam-size", type=int, default=5, help="Whisper beam size.")
    parser.add_argument("--no-vad", action="store_true", help="Disable VAD filtering.")
    parser.add_argument("--skip-audio", action="store_true", help="Reuse existing extracted/split audio.")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    result = process_video(
        video=args.video,
        output_dir=args.output_dir,
        model=args.model,
        language=args.language,
        device=args.device,
        compute_type=args.compute_type,
        segment_seconds=args.segment_seconds,
        beam_size=args.beam_size,
        vad_filter=not args.no_vad,
        skip_audio=args.skip_audio,
        allow_download=args.allow_download,
    )

    print("Done.")
    print(f"SRT: {result.srt}")
    print(f"Markdown transcript: {result.transcript_md}")
    print(f"Tutorial draft: {result.tutorial_md}")
    print(f"Implementation plan draft: {result.implementation_plan_md}")


if __name__ == "__main__":
    main()
