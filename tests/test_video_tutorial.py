import argparse
import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import wave
from pathlib import Path
from unittest.mock import MagicMock, patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS_DIR = ROOT / "scripts"
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import transcribe_course as tc  # noqa: E402

ENGINE_SPEC = importlib.util.spec_from_file_location("engine_cli_test", ROOT / "apps/local-engine/engine_cli.py")
engine = importlib.util.module_from_spec(ENGINE_SPEC)
ENGINE_SPEC.loader.exec_module(engine)


class VideoTutorialAndPipelineTest(unittest.TestCase):
    def test_safe_stem_ascii_compat_and_non_ascii_hash_isolation(self):
        self.assertEqual(tc.safe_stem(Path("course_01.mp4")), "course_01")
        self.assertEqual(tc.safe_stem(Path("demo-1.2.mkv")), "demo-1.2")

        cn1 = tc.safe_stem(Path("第一课.mp4"))
        cn2 = tc.safe_stem(Path("第二课.mp4"))
        self.assertTrue(cn1.startswith("course_"))
        self.assertTrue(cn2.startswith("course_"))
        self.assertNotEqual(cn1, cn2)
        self.assertEqual(cn1, tc.safe_stem(Path("第一课.mp4")))

        mix1 = tc.safe_stem(Path("AI 動畫完整製作流程.mp4"))
        mix2 = tc.safe_stem(Path("AI 工具介绍.mp4"))
        self.assertTrue(mix1.startswith("AI_"))
        self.assertTrue(mix2.startswith("AI_"))
        self.assertNotEqual(mix1, mix2)

    def test_write_video_tutorial_repeat_run_cleans_stale_images_and_zip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tutorial_md = root / "analysis" / "tutorial.md"
            video = root / "lesson.mp4"
            video.write_bytes(b"video")

            segs1 = [
                tc.TranscriptSegment(1, 0.0, 4.0, "先点击打开设置"),
                tc.TranscriptSegment(2, 64.0, 68.0, "然后输入参数"),
            ]
            ok_capture = MagicMock(returncode=0, stdout=b"\xff\xd8\xff\xe0JPEG1")
            with patch.object(tc.subprocess, "run", return_value=ok_capture):
                tc.write_video_tutorial(tutorial_md, video, segs1)

            images_dir = tutorial_md.parent / "images"
            self.assertEqual(
                sorted(p.name for p in images_dir.glob("*.jpg")),
                ["step-01-2000.jpg", "step-02-66000.jpg"],
            )
            stale_zip = tutorial_md.with_suffix(".zip")
            stale_zip.write_bytes(b"old-zip")

            # Repeat run with fewer sections should remove stale images and stale zip
            segs2 = [tc.TranscriptSegment(1, 10.0, 14.0, "上传素材文件")]
            with patch.object(tc.subprocess, "run", return_value=ok_capture):
                tc.write_video_tutorial(tutorial_md, video, segs2)
            self.assertEqual(sorted(p.name for p in images_dir.glob("*.jpg")), ["step-01-12000.jpg"])
            self.assertFalse(stale_zip.exists())
            self.assertNotIn(b"\r\n", tutorial_md.read_bytes())

            # Empty segments fallback should clean images and remove empty images/ dir
            tc.write_video_tutorial(tutorial_md, video, [])
            self.assertFalse(images_dir.exists())
            self.assertIn("# lesson 详细教程", tutorial_md.read_text(encoding="utf-8"))

    def test_write_video_tutorial_handles_ffmpeg_failure_missing_and_timeout(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tutorial_md = root / "analysis" / "tutorial.md"
            video = root / "audio_only.mp3"
            video.write_bytes(b"mp3")
            segs = [tc.TranscriptSegment(1, 2.0, 6.0, "这里演示点击按钮")]

            for side_effect in (
                [MagicMock(returncode=1, stdout=b"")],
                FileNotFoundError("ffmpeg missing"),
                subprocess.TimeoutExpired(cmd=["ffmpeg"], timeout=30),
            ):
                with patch.object(tc.subprocess, "run", side_effect=side_effect):
                    tc.write_video_tutorial(tutorial_md, video, segs)
                content = tutorial_md.read_text(encoding="utf-8")
                self.assertIn("未能提取此帧", content)
                self.assertFalse((tutorial_md.parent / "images").exists())

    def test_cue_word_boundary_and_section_ordering(self):
        self.assertEqual(tc.tutorial_cue_score("enterprise center overview"), 0)
        self.assertEqual(tc.tutorial_cue_score("Please click and enter settings"), 2)
        self.assertEqual(tc.tutorial_cue_score("先选择再上传"), 2)

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tutorial_md = root / "analysis" / "tutorial.md"
            video = root / "order.mp4"
            video.write_bytes(b"v")
            # Intentionally provide bucket 2 before bucket 0
            segs = [
                tc.TranscriptSegment(1, 130.0, 134.0, "第二部分"),
                tc.TranscriptSegment(2, 5.0, 9.0, "第一部分"),
            ]
            with patch.object(tc.subprocess, "run", return_value=MagicMock(returncode=0, stdout=b"\xff\xd8\xff\xe0J")):
                tc.write_video_tutorial(tutorial_md, video, segs)
            text = tutorial_md.read_text(encoding="utf-8")
            self.assertLess(text.index("## 00:00:05"), text.index("## 00:02:10"))

    def test_bundle_tutorial_zip_preserves_relative_paths_and_excludes_orphans(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            tutorial_md = root / "analysis" / "tutorial.md"
            video = root / "zip_demo.mp4"
            video.write_bytes(b"v")
            segs = [tc.TranscriptSegment(1, 4.0, 8.0, "点击开始")]
            with patch.object(tc.subprocess, "run", return_value=MagicMock(returncode=0, stdout=b"\xff\xd8\xff\xe0IMG")):
                tc.write_video_tutorial(tutorial_md, video, segs)
            (tutorial_md.parent / "images" / "orphan.jpg").write_bytes(b"orphan")

            bundle_path = tc.bundle_tutorial_zip(tutorial_md)
            self.assertEqual(bundle_path, tutorial_md.with_suffix(".zip"))
            with ZipFile(bundle_path, "r") as zf:
                self.assertEqual(sorted(zf.namelist()), ["images/step-01-6000.jpg", "tutorial.md"])
                self.assertEqual(zf.read("images/step-01-6000.jpg"), b"\xff\xd8\xff\xe0IMG")

    def test_resolve_segment_offsets_and_skip_audio_validation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            video = root / "course_01.mp4"
            video.write_bytes(b"x" * 1024)
            other_video = root / "course_02.mp4"
            other_video.write_bytes(b"y" * 2048)

            seg_dir = root / "audio" / "segments"
            seg_dir.mkdir(parents=True)
            p0 = seg_dir / "part_000.wav"
            p1 = seg_dir / "part_001.wav"
            p0.write_bytes(b"w0")
            p1.write_bytes(b"w1")
            manifest = {
                "sourceName": video.name,
                "sourceSize": video.stat().st_size,
                "sourceSha256": hashlib.sha256(video.read_bytes()).hexdigest(),
                "segmentSeconds": 300,
                "segments": [
                    {"file": p0.name, "duration": 298.5, "sha256": hashlib.sha256(p0.read_bytes()).hexdigest()},
                    {"file": p1.name, "duration": 140.25, "sha256": hashlib.sha256(p1.read_bytes()).hexdigest()},
                ],
            }
            (seg_dir / tc.SEGMENT_MANIFEST_NAME).write_text(json.dumps(manifest), encoding="utf-8")

            probe = patch.object(tc, "probe_duration", side_effect={p0: 298.5, p1: 140.25}.__getitem__)
            probe.start()
            self.addCleanup(probe.stop)
            offsets = tc.resolve_segment_offsets([p0, p1], seg_dir, 300, video, skip_audio=True)
            self.assertEqual(offsets, [0.0, 298.5])

            with self.assertRaisesRegex(RuntimeError, "segment-seconds"):
                tc.resolve_segment_offsets([p0, p1], seg_dir, 600, video, skip_audio=True)

            with self.assertRaisesRegex(RuntimeError, "do not match"):
                tc.resolve_segment_offsets([p0, p1], seg_dir, 300, other_video, skip_audio=True)

            video.write_bytes(b"y" * 1024)
            with self.assertRaisesRegex(RuntimeError, "--skip-audio"):
                tc.resolve_segment_offsets([p0, p1], seg_dir, 300, video, True)
            video.write_bytes(b"x" * 1024)
            p1.write_bytes(b"w2")
            with self.assertRaisesRegex(RuntimeError, p1.name):
                tc.resolve_segment_offsets([p0, p1], seg_dir, 300, video, True)

            manifest_path = seg_dir / tc.SEGMENT_MANIFEST_NAME
            manifest_path.unlink()
            for contents in (None, "{", "{}", "[]", json.dumps({**manifest, "sourceSha256": None})):
                with self.subTest(contents=contents):
                    if contents is not None:
                        manifest_path.write_text(contents, encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, "--skip-audio"):
                        tc.resolve_segment_offsets([p0, p1], seg_dir, 300, video, True)

            for duration in (0, -1, 302, 280.0, float("nan"), True):
                with self.subTest(duration=duration):
                    manifest["segments"][0]["duration"] = duration
                    manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
                    with self.assertRaisesRegex(RuntimeError, "duration"):
                        tc.resolve_segment_offsets([p0, p1], seg_dir, 300, video, True)

    def test_numeric_segment_order_and_missing_part(self):
        directory = Path("segments")
        paths = [directory / f"part_{index:03d}.wav" for index in range(1001)]
        with patch.object(Path, "glob", return_value=sorted(paths)):
            self.assertEqual(tc.ordered_audio_segments(directory), paths)
        with patch.object(Path, "glob", return_value=[paths[0], paths[2]]):
            with self.assertRaisesRegex(RuntimeError, "Non-contiguous"):
                tc.ordered_audio_segments(directory)

    @unittest.skipUnless(shutil.which("ffmpeg") and shutil.which("ffprobe"), "ffmpeg and ffprobe required")
    def test_split_writes_reusable_manifest(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            audio = root / "课堂.wav"
            with wave.open(str(audio), "wb") as wav:
                wav.setparams((1, 2, 16000, 0, "NONE", "PCM"))
                wav.writeframes(b"\0\0" * 36000)
            directory = root / "segments"
            parts = tc.split_audio(audio, directory, 1, source_video=audio)
            self.assertGreater(len(parts), 1)
            offsets = tc.resolve_segment_offsets(parts, directory, 1, audio, True)
            self.assertAlmostEqual(offsets[1], tc.probe_duration(parts[0]))

    def test_cli_blank_language_uses_automatic_detection(self):
        for extra in ([], ["--language", ""], ["--language", "   "]):
            with patch.object(sys, "argv", ["transcribe_course.py", "video.mp4", *extra]):
                self.assertIsNone(tc.parse_args().language)

    def test_engine_cli_empty_language_and_cuda_dll_handle_retention(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fake_result = tc.ProcessResult(
                output_dir=root / "out",
                full_audio=root / "out/audio/full.wav",
                audio_segments=[],
                srt=root / "out/transcripts/demo.srt",
                transcript_md=root / "out/transcripts/demo.md",
                tutorial_md=root / "out/analysis/tutorial.md",
                implementation_plan_md=root / "out/analysis/implementation_plan.md",
                subtitle_count=0,
                duration_seconds=0.0,
            )
            args = argparse.Namespace(
                video=str(root / "demo.mp4"),
                output_dir=str(root / "out"),
                model=str(root / "models/faster-whisper-small"),
                model_dir=None,
                model_id="small",
                language="   ",
                device="cpu",
                compute_type="int8",
                segment_seconds=300,
                jsonl=False,
            )
            with patch.object(engine, "process_video", return_value=fake_result) as mock_pv, patch.object(engine, "emit"):
                engine.transcribe(args)
            self.assertIsNone(mock_pv.call_args.kwargs["language"])

            cuda_dir = root / "cuda"
            cuda_dir.mkdir()
            sentinel = object()
            engine._WINDOWS_DLL_DIRECTORY_HANDLES.clear()
            with patch.dict(os.environ, {"AI_AUDIO_CUDA_DIR": str(cuda_dir)}, clear=False), \
                 patch.object(sys, "argv", ["engine_cli.py", "--version"]), \
                 patch.object(os, "add_dll_directory", return_value=sentinel, create=True) as mock_add:
                if os.name == "nt":
                    engine.main()
                    mock_add.assert_called_once_with(str(cuda_dir))
                    self.assertIn(sentinel, engine._WINDOWS_DLL_DIRECTORY_HANDLES)

    @unittest.skipUnless(shutil.which("ffmpeg"), "ffmpeg not available in PATH")
    def test_real_ffmpeg_frame_capture_and_zip_roundtrip(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            video = root / "测试视频.mp4"
            subprocess.run(
                [
                    "ffmpeg", "-y", "-v", "error",
                    "-f", "lavfi", "-i", "color=c=blue:s=160x90:d=3",
                    "-pix_fmt", "yuv420p", str(video),
                ],
                check=True,
            )
            tutorial_md = root / "analysis" / "tutorial.md"
            segs = [tc.TranscriptSegment(1, 0.5, 2.0, "打开软件并点击开始")]
            tc.write_video_tutorial(tutorial_md, video, segs)

            img_files = list((tutorial_md.parent / "images").glob("step-*.jpg"))
            self.assertEqual(len(img_files), 1)
            self.assertTrue(img_files[0].read_bytes().startswith(b"\xff\xd8\xff"))
            md_text = tutorial_md.read_text(encoding="utf-8")
            self.assertIn(f"(images/{img_files[0].name})", md_text)

            zip_path = tc.bundle_tutorial_zip(tutorial_md)
            with ZipFile(zip_path, "r") as zf:
                self.assertIn("tutorial.md", zf.namelist())
                self.assertIn(f"images/{img_files[0].name}", zf.namelist())


if __name__ == "__main__":
    unittest.main()
