"""生成 App 图标、闹钟铃声和保活音频。

用法：
    python tools/generate_assets.py

依赖 Pillow（仅生成图标时需要）。铃声和保活音频只用标准库。
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "ShuoYiJu"
ICON_DIR = APP / "Assets.xcassets" / "AppIcon.appiconset"
SOUND_DIR = APP / "Sounds"


def write_wav(path: Path, samples: list[int], sample_rate: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(sample_rate)
        wav.writeframes(b"".join(struct.pack("<h", max(-32768, min(32767, s))) for s in samples))


def make_alarm() -> None:
    """约 27 秒的“滴滴滴—停顿”循环，可循环播放，也满足通知铃声 ≤30 秒限制。"""
    sr = 22050
    amp = 0.52
    groups = 14
    group_silence = 0.82
    beep = 0.18
    gap = 0.10
    freqs = [880, 880, 1100, 1100]
    fade = 0.012

    samples: list[int] = []
    for _ in range(groups):
        for freq in freqs:
            n = int(sr * beep)
            for i in range(n):
                t = i / sr
                env = 1.0
                if t < fade:
                    env = t / fade
                elif t > beep - fade:
                    env = max(0.0, (beep - t) / fade)
                value = math.sin(2 * math.pi * freq * t) + 0.18 * math.sin(4 * math.pi * freq * t)
                samples.append(int(32767 * amp * env * value / 1.18))
            samples.extend([0] * int(sr * gap))
        samples.extend([0] * int(sr * group_silence))
    write_wav(SOUND_DIR / "alarm.wav", samples, sr)


def make_keepalive() -> None:
    """1 秒几乎无声的白噪声，循环播放以让 App 保持后台音频会话。"""
    sr = 22050
    rng = random.Random(20261221)
    samples = [rng.randint(-3, 3) for _ in range(sr)]
    write_wav(SOUND_DIR / "keepalive.wav", samples, sr)


def make_icon() -> None:
    from PIL import Image, ImageDraw

    size = 1024
    scale = 2
    w = h = size * scale
    img = Image.new("RGB", (w, h))
    px = img.load()

    # 斜向渐变：深靛蓝 -> 亮蓝 -> 近黑
    c0 = (43, 75, 255)
    c1 = (37, 99, 235)
    c2 = (8, 15, 40)
    for y in range(h):
        for x in range(w):
            u = (x + y) / (w + h - 2)
            v = (x * 0.35 + (h - 1 - y) * 0.65) / (w + h)
            if u < 0.55:
                k = u / 0.55
                a = tuple(int(c0[i] * (1 - k) + c1[i] * k) for i in range(3))
            else:
                k = (u - 0.55) / 0.45
                a = tuple(int(c1[i] * (1 - k) + c2[i] * k) for i in range(3))
            glow = max(0.0, 1.0 - math.hypot(x - w * 0.28, y - h * 0.22) / (w * 0.72))
            r = min(255, int(a[0] + 90 * glow * v))
            g = min(255, int(a[1] + 80 * glow * v))
            b = min(255, int(a[2] + 70 * glow * v))
            px[x, y] = (r, g, b)

    draw = ImageDraw.Draw(img, "RGBA")
    white = (255, 255, 255, 255)
    soft = (255, 255, 255, 60)
    cx, cy = w // 2, int(h * 0.56)
    radius = int(w * 0.245)
    stroke = int(w * 0.032)

    # 顶部两个铃铛 + 小锤
    bell_r = int(w * 0.085)
    draw.ellipse((cx - int(w * 0.27) - bell_r, cy - radius - bell_r + int(w * 0.03),
                  cx - int(w * 0.27) + bell_r, cy - radius + bell_r + int(w * 0.03)), fill=white)
    draw.ellipse((cx + int(w * 0.27) - bell_r, cy - radius - bell_r + int(w * 0.03),
                  cx + int(w * 0.27) + bell_r, cy - radius + bell_r + int(w * 0.03)), fill=white)
    draw.ellipse((cx - bell_r + int(w * 0.03), cy - radius - bell_r - int(w * 0.04),
                  cx + bell_r - int(w * 0.03), cy - radius + bell_r - int(w * 0.04)), outline=white, width=int(w * 0.018))

    # 底脚
    leg = int(w * 0.15)
    draw.line((cx - radius * 0.62, cy + radius * 0.80, cx - radius * 0.95, cy + radius * 1.08), fill=white, width=int(w * 0.036))
    draw.line((cx + radius * 0.62, cy + radius * 0.80, cx + radius * 0.95, cy + radius * 1.08), fill=white, width=int(w * 0.036))

    # 表盘
    draw.ellipse((cx - radius, cy - radius, cx + radius, cy + radius), outline=white, width=stroke)
    draw.ellipse((cx - radius + stroke * 2, cy - radius + stroke * 2,
                  cx + radius - stroke * 2, cy + radius - stroke * 2), fill=(255, 255, 255, 18))

    # 刻度
    for i in range(12):
        angle = math.radians(i * 30)
        outer = radius * 0.83
        inner = radius * 0.72 if i % 3 == 0 else radius * 0.78
        x1, y1 = cx + math.sin(angle) * inner, cy - math.cos(angle) * inner
        x2, y2 = cx + math.sin(angle) * outer, cy - math.cos(angle) * outer
        draw.line((x1, y1, x2, y2), fill=(255, 255, 255, 190), width=int(w * (0.012 if i % 3 == 0 else 0.007)))

    # 指针指向 5:00
    def hand(angle_deg: float, length: float, width: int) -> None:
        angle = math.radians(angle_deg)
        x1 = cx - math.sin(angle) * length * 0.18
        y1 = cy + math.cos(angle) * length * 0.18
        x2 = cx + math.sin(angle) * length
        y2 = cy - math.cos(angle) * length
        draw.line((x1, y1, x2, y2), fill=white, width=width)
        r = width / 2
        draw.ellipse((x2 - r, y2 - r, x2 + r, y2 + r), fill=white)

    hand(150, radius * 0.56, int(w * 0.030))  # 时针
    hand(0, radius * 0.78, int(w * 0.022))    # 分针
    hand(210, radius * 0.42, int(w * 0.010))  # 秒针
    dot = int(w * 0.025)
    draw.ellipse((cx - dot, cy - dot, cx + dot, cy + dot), fill=white)

    # 右上角小星光
    for sx, sy, sr in [(w * 0.79, h * 0.20, w * 0.024), (w * 0.86, h * 0.27, w * 0.012), (w * 0.17, h * 0.70, w * 0.011)]:
        draw.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=(255, 255, 255, 150))

    img = img.resize((size, size), Image.LANCZOS)
    ICON_DIR.mkdir(parents=True, exist_ok=True)
    img.save(ICON_DIR / "AppIcon-1024.png", "PNG")


if __name__ == "__main__":
    make_alarm()
    make_keepalive()
    try:
        make_icon()
    except ImportError:
        print("未安装 Pillow，跳过图标生成（仓库已附带 AppIcon-1024.png）")
    print("assets generated")
