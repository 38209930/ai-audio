"""Remove the optional PyAV decoder from the Windows portable runtime.

The engine already extracts every audio segment as a 16 kHz, mono, signed
16-bit WAV using the portable FFmpeg executable. The PyAV Windows wheel
ships an additional FFmpeg build with GPL codecs.
"""

import base64
import csv
import hashlib
import importlib.metadata
from pathlib import Path


def prepare() -> None:
    dist = importlib.metadata.distribution("faster-whisper")
    if dist.version != "1.2.1":
        raise RuntimeError("Review the portable WAV decoder before updating faster-whisper")

    audio_file = Path(dist.locate_file("faster_whisper/audio.py"))
    audio_source = audio_file.read_text(encoding="utf-8")
    marker = "\ndef pad_or_trim("
    if "import av\n" not in audio_source or audio_source.count(marker) != 1:
        raise RuntimeError("Unexpected faster-whisper audio module")

    decoder = '''"""Read PCM audio prepared by the AI Audio portable FFmpeg."""

import wave

import numpy as np


def decode_audio(input_file, sampling_rate=16000, split_stereo=False):
    with wave.open(input_file, "rb") as reader:
        channels = reader.getnchannels()
        if (
            reader.getsampwidth() != 2
            or reader.getframerate() != sampling_rate
            or channels != (2 if split_stereo else 1)
        ):
            raise ValueError("Expected a signed 16-bit PCM WAV at the requested sample rate")
        pcm = reader.readframes(reader.getnframes())
    audio = np.frombuffer(pcm, dtype="<i2").astype(np.float32) / 32768.0
    if split_stereo:
        return audio[0::2], audio[1::2]
    return audio

'''
    audio_file.write_text(decoder + marker + audio_source.split(marker, 1)[1], encoding="utf-8", newline="\n")

    dist_dir = Path(dist.locate_file("faster_whisper-1.2.1.dist-info"))
    metadata_file = dist_dir / "METADATA"
    metadata = metadata_file.read_text(encoding="utf-8")
    dependency = "Requires-Dist: av>=11\n"
    if metadata.count(dependency) != 1:
        raise RuntimeError("Unexpected faster-whisper dependency metadata")
    metadata_file.write_text(metadata.replace(dependency, ""), encoding="utf-8", newline="\n")

    changed_files = {
        "faster_whisper/audio.py": audio_file,
        f"{dist_dir.name}/METADATA": metadata_file,
    }
    record = dist_dir / "RECORD"
    with record.open(encoding="utf-8", newline="") as handle:
        rows = list(csv.reader(handle))
    with record.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        for row in rows:
            if row[0] in changed_files:
                content = changed_files[row[0]].read_bytes()
                digest = base64.urlsafe_b64encode(hashlib.sha256(content).digest()).decode().rstrip("=")
                row = [row[0], "sha256=" + digest, str(len(content))]
            writer.writerow(row)


if __name__ == "__main__":
    prepare()
