#!/usr/bin/env python3
"""Acoustic end-to-end test: plays TestSounds/ through the Mac speakers while the app
listens on a real iPhone, then copies the app's event log off the phone and scores it.

Usage: python3 Tools/device_test.py <device-id> [--background] [clip.wav ...]
  --background  switch the phone to the Settings app first, so Whistles listens from the background.
The phone must be unlocked and lying near the Mac speakers.
"""
import json
import pathlib
import subprocess
import sys
import tempfile
import time
from collections import defaultdict

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOUNDS = ROOT / "TestSounds"
BUNDLE = "com.san.whistlecounter"
SETTLE_SECONDS = 4      # let the app learn the room's background level
GAP_SECONDS = 4         # quiet between clips (longer than the detector's cooldown)


def run(*args):
    return subprocess.run(args, capture_output=True, text=True)


def main():
    device = sys.argv[1]
    background = "--background" in sys.argv
    wanted = {a for a in sys.argv[2:] if a != "--background"}
    clips = [c for c in json.loads((SOUNDS / "manifest.json").read_text())
             if not wanted or c["file"] in wanted]

    original_volume = run("osascript", "-e", "output volume of (get volume settings)").stdout.strip()
    run("osascript", "-e", "set volume output volume 75")
    try:
        launch = run("xcrun", "devicectl", "device", "process", "launch", "--device", device,
                     "--terminate-existing", BUNDLE, "--", "-autostart", "-resetlog")
        if launch.returncode != 0:
            sys.exit("Could not launch the app:\n" + launch.stdout[-800:] + launch.stderr[-800:])
        time.sleep(SETTLE_SECONDS)
        if background:
            run("xcrun", "devicectl", "device", "process", "launch", "--device", device, "com.apple.Preferences")
            print("Phone switched to Settings; Whistles is now in the background.", flush=True)
            time.sleep(2)

        windows = []
        for clip in clips:
            print(f"▶ {clip['file']:<28} {clip['note']}", flush=True)
            start = time.time()
            run("afplay", str(SOUNDS / clip["file"]))
            windows.append((clip, start, time.time() + 2.5))
            time.sleep(GAP_SECONDS)
    finally:
        run("osascript", "-e", f"set volume output volume {original_volume or 50}")

    with tempfile.TemporaryDirectory() as tmp:
        dest = pathlib.Path(tmp) / "events.jsonl"
        copy = run("xcrun", "devicectl", "device", "copy", "from", "--device", device,
                   "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE,
                   "--source", "Documents/events.jsonl", "--destination", str(dest))
        if copy.returncode != 0 or not dest.exists():
            sys.exit("Could not copy the event log off the phone:\n" + copy.stderr[-800:])
        events = [json.loads(line) for line in dest.read_text().splitlines() if line.strip()]
        (ROOT / "TestSounds" / "last_device_run.jsonl").write_text(dest.read_text())

    if not any(e["type"] == "start" for e in events):
        sys.exit("The app never started listening (microphone permission not granted?).")

    print("\nRESULT  clip                          expected  counted  peak-above-bg  bass  source           phone heard")
    passed = 0
    for clip, start, end in windows:
        inside = [e for e in events if start <= e["t"] <= end]
        # The app ignores a whistle the recognizer says was a baby, an alarm or an instrument.
        counted = sum(1 for e in inside if e["type"] == "whistle") - sum(1 for e in inside if e["type"] == "whistleIgnored")
        loudest = max((e["aboveFloorDb"] for e in inside if e["type"] == "level"), default=0)
        sources = [e.get("source", "unknown") for e in inside if e["type"] == "level"]
        decided = [s for s in sources if s != "unknown"]
        source = max(set(decided), key=decided.count) if decided else "unknown"
        bass = sorted(e["bassToMidDb"] for e in inside if "bassToMidDb" in e)
        bass_text = f"{bass[len(bass) // 2]:>4} dB" if bass else "   –   "
        best = defaultdict(int)
        for e in inside:
            for item in e.get("labels", []):
                label, conf = item.rsplit(":", 1)
                best[label] = max(best[label], int(conf))
        heard = ", ".join(f"{k} {v}%" for k, v in sorted(best.items(), key=lambda kv: -kv[1])[:3])
        ok = counted == clip["whistles"] and clip.get("source", source) == source
        passed += ok
        print(f"{'PASS' if ok else 'FAIL':<7} {clip['file']:<29} {clip['whistles']:>8} {counted:>8} "
              f"{loudest:>9} dB  {bass_text}  {source:<16} {heard}")
    print(f"\n{passed}/{len(windows)} clips passed on the real phone.")


if __name__ == "__main__":
    main()
