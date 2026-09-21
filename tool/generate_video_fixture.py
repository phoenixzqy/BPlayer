"""Generate original split AVC/AAC fragmented MP4 for demo-only checks."""
import math
import os
import struct
import subprocess
import wave
from pathlib import Path

root = Path("assets/video")
root.mkdir(parents=True, exist_ok=True)
width, height, fps, seconds = 96, 54, 6, 24
with (root / "original-colour.y4m").open("wb") as video:
    video.write(f"YUV4MPEG2 W{width} H{height} F{fps}:1 Ip A1:1 C420jpeg\n".encode())
    for frame in range(fps * seconds):
        video.write(b"FRAME\n")
        video.write(bytes(
            220 if abs(x - (frame * 2) % width) < 10 and 12 <= y < 42
            else 50 + (x * 120 // width)
            for y in range(height) for x in range(width)
        ))
        video.write(bytes(80 if x < width // 4 else 170
                          for y in range(height // 2) for x in range(width // 2)))
        video.write(bytes(170 if x < width // 4 else 80
                          for y in range(height // 2) for x in range(width // 2)))
with wave.open(str(root / "original-tone.wav"), "wb") as audio:
    audio.setnchannels(1)
    audio.setsampwidth(2)
    audio.setframerate(16000)
    audio.writeframes(b"".join(
        struct.pack("<h", round(5000 * math.sin(2 * math.pi * 330 * i / 16000)))
        for i in range(16000 * seconds)
    ))

ffmpeg = os.environ.get("FFMPEG", "ffmpeg")
subprocess.run([
    ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
    "-i", str(root / "original-colour.y4m"),
    "-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-profile:v", "baseline",
    "-g", str(fps), "-movflags", "+frag_keyframe+empty_moov+default_base_moof",
    str(root / "original-colour.mp4"),
], check=True)
subprocess.run([
    ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
    "-i", str(root / "original-tone.wav"),
    "-vn", "-c:a", "aac", "-b:a", "64k",
    "-movflags", "+frag_keyframe+empty_moov+default_base_moof",
    str(root / "original-tone.m4a"),
], check=True)
