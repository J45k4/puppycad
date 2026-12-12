#!/usr/bin/env python3
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
BIN = ROOT / "workdir" / "flexscript" / "puppycad"
FIXTURE = ROOT / "tests" / "fixtures" / "assembly.pcad"
OUT_STUDIO = ROOT / "workdir" / "render-clean-studio.png"
OUT_DARK = ROOT / "workdir" / "render-dark-planes.png"
OUT_GIF = ROOT / "workdir" / "render-turntable.gif"


def start_xvfb():
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir" / "flexscript" / "headless" / "Xvfb")
    for disp in range(91, 110):
        lock = pathlib.Path(f"/tmp/.X{disp}-lock")
        if lock.exists():
            continue
        proc = subprocess.Popen(
            [xvfb, f":{disp}", "-screen", "0", "1280x800x24", "-nolisten", "tcp"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        time.sleep(0.35)
        if proc.poll() is None:
            return proc, f":{disp}"
    raise RuntimeError("Could not start Xvfb")


def main():
    assert BIN.is_file(), f"Missing {BIN}"
    assert FIXTURE.is_file(), f"Missing {FIXTURE}"
    for p in (OUT_STUDIO, OUT_DARK, OUT_GIF):
        if p.exists():
            p.unlink()

    xvfb_proc, disp = start_xvfb()
    try:
        env = os.environ.copy()
        env["DISPLAY"] = disp
        env["LIBGL_ALWAYS_SOFTWARE"] = "1"
        env["PUPPYCAD_LIVE_DISABLE"] = "1"

        # 1. Clean studio PNG with floor grid + 3D dimensions + hidden planes
        r1 = subprocess.run(
            [str(BIN), "--render", str(FIXTURE), str(OUT_STUDIO), "--clean", "--studio", "--grid", "--dims", "--no-planes", "--fit"],
            env=env, capture_output=True, text=True, timeout=30,
        )
        assert r1.returncode == 0, f"--render studio failed:\n{r1.stderr}\n{r1.stdout}"
        meta1 = json.loads(r1.stdout.strip().splitlines()[-1])
        assert meta1.get("ok") is True and OUT_STUDIO.is_file() and OUT_STUDIO.stat().st_size > 15000, meta1
        print("Studio clean PNG:", meta1, OUT_STUDIO.stat().st_size, "bytes")

        # 2. Clean dark PNG with reference planes + grid
        r2 = subprocess.run(
            [str(BIN), "--render", str(FIXTURE), str(OUT_DARK), "--clean", "--planes", "--grid", "--fit"],
            env=env, capture_output=True, text=True, timeout=30,
        )
        assert r2.returncode == 0, f"--render dark failed:\n{r2.stderr}\n{r2.stdout}"
        meta2 = json.loads(r2.stdout.strip().splitlines()[-1])
        assert meta2.get("ok") is True and OUT_DARK.is_file() and OUT_DARK.stat().st_size > 15000, meta2
        print("Dark planes PNG:", meta2, OUT_DARK.stat().st_size, "bytes")

        # 3. Clean studio turntable GIF (12 frames @ 12 fps)
        r3 = subprocess.run(
            [str(BIN), "--render", str(FIXTURE), str(OUT_GIF), "--clean", "--studio", "--grid", "--dims", "--no-planes", "--frames", "12", "--fps", "12", "--fit"],
            env=env, capture_output=True, text=True, timeout=60,
        )
        assert r3.returncode == 0, f"--render turntable gif failed:\n{r3.stderr}\n{r3.stdout}"
        meta3 = json.loads(r3.stdout.strip().splitlines()[-1])
        assert meta3.get("ok") is True and meta3.get("frames") == 12 and OUT_GIF.is_file() and OUT_GIF.stat().st_size > 10000, meta3
        print("Turntable GIF:", meta3, OUT_GIF.stat().st_size, "bytes")

        # 4. A moving assembly must reach a distinct pose and return to the
        # same image without carrying stale geometry from the previous frame.
        with tempfile.TemporaryDirectory(dir=ROOT / "workdir") as tmp:
            doc = json.loads(FIXTURE.read_bytes())
            doc["selectedPath"] = [2]
            doc["items"][2]["data"]["animations"] = [{
                "id": "test-cycle", "name": "Cycle", "durationMs": 1000,
                "tracks": [{"mateId": "mate-elbow", "easing": "linear", "keyframes": [
                    {"t": 0, "angle": 30}, {"t": 500, "angle": -50}, {"t": 1000, "angle": 30}
                ]}]
            }]
            candidate = pathlib.Path(tmp) / "moving.pcad"
            candidate.write_text(json.dumps(doc))
            frames = pathlib.Path(tmp) / "frames"
            animated = subprocess.run(
                [str(BIN), "--render", candidate, frames, "--record", "--animation", "Cycle",
                 "--frames", "5", "--no-planes", "--width", "480", "--height", "320"],
                env=env, capture_output=True, text=True, timeout=30, check=True,
            )
            assert json.loads(animated.stdout)["frames"] == 5
            images = [p.read_bytes() for p in sorted(frames.glob("frame-*.png"))]
            assert len(images) == 5 and len(set(images)) == 3 and images == images[::-1]
            print("Assembly cycle captured distinct intermediate poses and returned home")
    finally:
        xvfb_proc.terminate()
        try:
            xvfb_proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            xvfb_proc.kill()

    print("capture_render.py: ALL CHECKS PASSED")


if __name__ == "__main__":
    main()
