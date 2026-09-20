"""Generate original, redistributable 30-second PCM listening samples (no inputs)."""
import math
import pathlib
import struct
import wave

root = pathlib.Path(__file__).resolve().parents[1] / "assets" / "audio"
root.mkdir(parents=True, exist_ok=True)
for index, notes in enumerate(((220, 261.63, 329.63, 293.66), (196, 246.94, 293.66, 392))):
    with wave.open(str(root / f"chapter-{index + 1}.wav"), "wb") as out:
        rate = 22050
        out.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        frames = bytearray()
        for frame in range(rate * 30):
            t = frame / rate
            frequency = notes[int(t / 2) % len(notes)]
            envelope = min(t / 0.1, (30 - t) / 0.3, 1)
            pulse = 0.55 + 0.45 * math.sin(math.pi * (t % 2) / 2)
            value = envelope * pulse * (math.sin(2 * math.pi * frequency * t) +
                                       0.2 * math.sin(2 * math.pi * frequency * 2 * t))
            frames.extend(struct.pack("<h", int(6000 * value)))
        out.writeframes(frames)
