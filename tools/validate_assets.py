from __future__ import annotations

import pathlib
import plistlib
import wave

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main() -> None:
    for name in ["Info.plist", "ShuoYiJu.entitlements", "ShuoYiJu-CriticalAlerts.entitlements"]:
        path = ROOT / "ShuoYiJu" / name
        with open(path, "rb") as handle:
            data = plistlib.load(handle)
        print(name, "OK", len(data), "keys")

    for path in sorted((ROOT / "ShuoYiJu" / "Sounds").glob("*.wav")):
        with wave.open(str(path), "rb") as wav:
            duration = wav.getnframes() / wav.getframerate()
            print(path.name, "channels", wav.getnchannels(), "rate", wav.getframerate(), "duration", round(duration, 2))

    try:
        import yaml
    except ImportError:
        print("PyYAML not installed; skipped project.yml check")
        return
    with open(ROOT / "project.yml", encoding="utf-8") as handle:
        parsed = yaml.safe_load(handle)
    print("project.yml OK", list(parsed.keys()))


if __name__ == "__main__":
    main()
