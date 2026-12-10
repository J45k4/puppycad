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


def make_box_part(part_id, name, hx, hy, hz, color="#4a90d9"):
    return {
        "id": part_id,
        "type": "part",
        "name": name,
        "data": {
            "features": [],
            "cad": {
                "rootNodeIds": ["plane-top", "sk-1", "ext-1"],
                "nodes": [
                    {"id": "plane-top", "type": "referencePlane", "name": "Top", "plane": "XY"},
                    {"id": "sk-1", "type": "sketch", "name": "Sketch 1", "targetId": "plane-top", "relations": [], "variables": [], "dimensions": []},
                    {"id": "rect-1", "type": "sketchCornerRectangle", "sketchId": "sk-1", "p0": {"x": -hx, "y": -hy}, "p1": {"x": hx, "y": hy}},
                    {"id": "ext-1", "type": "extrude", "name": "Extrude 1", "sketchId": "sk-1", "profileId": "sk-1-profile-1", "operation": "newBody", "depth": 2 * hz, "symmetric": True, "color": color},
                ],
            },
        },
    }


def make_cyl_part(part_id, name, r, hh, color="#22262b"):
    return {
        "id": part_id,
        "type": "part",
        "name": name,
        "data": {
            "features": [],
            "cad": {
                "rootNodeIds": ["plane-top", "sk-1", "ext-1"],
                "nodes": [
                    {"id": "plane-top", "type": "referencePlane", "name": "Top", "plane": "XY"},
                    {"id": "sk-1", "type": "sketch", "name": "Sketch 1", "targetId": "plane-top", "relations": [], "variables": [], "dimensions": []},
                    {"id": "circ-1", "type": "sketchPrimitive", "sketchId": "sk-1", "primitive": {"type": "circle", "id": "circ-1", "segments": 16, "center": {"x": 0, "y": 0}, "radius": r}},
                    {"id": "ext-1", "type": "extrude", "name": "Extrude 1", "sketchId": "sk-1", "profileId": "sk-1-profile-1", "operation": "newBody", "depth": 2 * hh, "symmetric": True, "color": color},
                ],
            },
        },
    }


def build_falling_cube_doc():
    return {
        "schema": "puppycad/v4",
        "version": 4,
        "name": "FallingCube",
        "selectedPath": [1],
        "items": [
            make_box_part("part-cube", "Cube", 20.0, 20.0, 20.0, "#e67e22"),
            {
                "id": "asm-1",
                "type": "assembly",
                "name": "Assembly",
                "data": {
                    "instances": [
                        {
                            "id": "inst-cube",
                            "name": "Cube",
                            "partId": "part-cube",
                            "transform": {
                                "translation": {"x": 0.0, "y": 0.0, "z": 120.0},
                                "rotation": {"x": 0.0, "y": 0.0, "z": 0.0},
                            },
                        }
                    ],
                    "connectors": [],
                    "mates": [],
                    "actuators": [],
                    "couplings": [],
                    "animations": [
                        {
                            "id": "anim-drop",
                            "name": "Drop",
                            "mode": "physics",
                            "freeBase": True,
                            "durationMs": 600,
                            "dtMs": 2,
                            "iterations": 24,
                            "tracks": [],
                        }
                    ],
                },
            },
        ],
    }


def build_rear_drive_car_doc():
    r = 34.0
    hw = 12.0
    l_half = 92.0
    y_wheel = 97.0
    z_chassis = 65.0
    return {
        "schema": "puppycad/v4",
        "version": 4,
        "name": "RearDriveCar",
        "selectedPath": [3],
        "items": [
            make_box_part("part-chassis", "Chassis", 110.0, 60.0, 20.0, "#3b82f6"),
            make_cyl_part("part-pinion", "Pinion", 15.0, 8.0, "#d4a017"),
            make_cyl_part("part-wheel", "Wheel", r, hw, "#1e2228"),
            {
                "id": "asm-1",
                "type": "assembly",
                "name": "CarAssembly",
                "data": {
                    "instances": [
                        {
                            "id": "inst-chassis",
                            "name": "Chassis",
                            "partId": "part-chassis",
                            "transform": {"translation": {"x": 0.0, "y": 0.0, "z": z_chassis}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        },
                        {
                            "id": "inst-pinion",
                            "name": "Pinion",
                            "partId": "part-pinion",
                            "transform": {"translation": {"x": -l_half, "y": 0.0, "z": r}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        },
                        {
                            "id": "inst-rl",
                            "name": "RearLeftWheel",
                            "partId": "part-wheel",
                            "transform": {"translation": {"x": -l_half, "y": y_wheel, "z": r}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        },
                        {
                            "id": "inst-rr",
                            "name": "RearRightWheel",
                            "partId": "part-wheel",
                            "transform": {"translation": {"x": -l_half, "y": -y_wheel, "z": r}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        },
                        {
                            "id": "inst-fl",
                            "name": "FrontLeftWheel",
                            "partId": "part-wheel",
                            "transform": {"translation": {"x": l_half, "y": y_wheel, "z": r}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        },
                        {
                            "id": "inst-fr",
                            "name": "FrontRightWheel",
                            "partId": "part-wheel",
                            "transform": {"translation": {"x": l_half, "y": -y_wheel, "z": r}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        },
                    ],
                    "connectors": [
                        {"id": "c-origin", "instanceId": None, "position": {"x": 0.0, "y": 0.0, "z": z_chassis}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-world", "instanceId": "inst-chassis", "position": {"x": 0.0, "y": 0.0, "z": 0.0}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-ch-pin", "instanceId": "inst-chassis", "position": {"x": -l_half, "y": 0.0, "z": r - z_chassis}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-pin", "instanceId": "inst-pinion", "position": {"x": 0.0, "y": 0.0, "z": 8.0}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-ch-rl", "instanceId": "inst-chassis", "position": {"x": -l_half, "y": y_wheel, "z": r - z_chassis}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-rl", "instanceId": "inst-rl", "position": {"x": 0.0, "y": 0.0, "z": hw}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-ch-rr", "instanceId": "inst-chassis", "position": {"x": -l_half, "y": -y_wheel, "z": r - z_chassis}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-rr", "instanceId": "inst-rr", "position": {"x": 0.0, "y": 0.0, "z": hw}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-ch-fl", "instanceId": "inst-chassis", "position": {"x": l_half, "y": y_wheel, "z": r - z_chassis}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-fl", "instanceId": "inst-fl", "position": {"x": 0.0, "y": 0.0, "z": hw}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-ch-fr", "instanceId": "inst-chassis", "position": {"x": l_half, "y": -y_wheel, "z": r - z_chassis}, "rotation": {"x": -90.0, "y": 0.0, "z": 0.0}},
                        {"id": "c-fr", "instanceId": "inst-fr", "position": {"x": 0.0, "y": 0.0, "z": hw}, "rotation": {"x": 0.0, "y": 0.0, "z": 0.0}},
                    ],
                    "mates": [
                        {"id": "mate-world", "type": "fasten", "a": {"instanceId": None, "connectorId": "c-origin"}, "b": {"instanceId": "inst-chassis", "connectorId": "c-world"}},
                        {"id": "mate-pinion", "type": "revolute", "a": {"instanceId": "inst-chassis", "connectorId": "c-ch-pin"}, "b": {"instanceId": "inst-pinion", "connectorId": "c-pin"}},
                        {"id": "mate-rl", "type": "revolute", "a": {"instanceId": "inst-chassis", "connectorId": "c-ch-rl"}, "b": {"instanceId": "inst-rl", "connectorId": "c-rl"}},
                        {"id": "mate-rr", "type": "revolute", "a": {"instanceId": "inst-chassis", "connectorId": "c-ch-rr"}, "b": {"instanceId": "inst-rr", "connectorId": "c-rr"}},
                        {"id": "mate-fl", "type": "revolute", "a": {"instanceId": "inst-chassis", "connectorId": "c-ch-fl"}, "b": {"instanceId": "inst-fl", "connectorId": "c-fl"}},
                        {"id": "mate-fr", "type": "revolute", "a": {"instanceId": "inst-chassis", "connectorId": "c-ch-fr"}, "b": {"instanceId": "inst-fr", "connectorId": "c-fr"}},
                    ],
                    "actuators": [],
                    "couplings": [
                        {"id": "coup-gear", "type": "gear", "masterMateId": "mate-pinion", "slaveMateId": "mate-rl", "ratio": -0.666667},
                        {"id": "coup-axle", "type": "gear", "masterMateId": "mate-rl", "slaveMateId": "mate-rr", "ratio": 1.0},
                    ],
                    "animations": [
                        {
                            "id": "anim-drive",
                            "name": "Drive",
                            "mode": "physics",
                            "freeBase": True,
                            "durationMs": 1200,
                            "dtMs": 2,
                            "iterations": 32,
                            "friction": 0.95,
                            "tracks": [
                                {
                                    "mateId": "mate-pinion",
                                    "drive": "velocity",
                                    "maxTorqueNm": 3.0,
                                    "keyframes": [
                                        {"t": 0, "velocityDegPerSec": -900.0},
                                        {"t": 1200, "velocityDegPerSec": -900.0},
                                    ],
                                }
                            ],
                        }
                    ],
                },
            },
        ],
    }


def main():
    assert BIN.is_file(), f"Missing {BIN}"
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = pathlib.Path(tmp)

        # 1. Falling cube test
        cube_json = tmp_path / "cube.json"
        cube_json.write_text(json.dumps(build_falling_cube_doc()))
        r1 = subprocess.run(
            [str(BIN), "--simulate", str(cube_json), "--animation", "Drop", "--duration", "600"],
            capture_output=True, text=True, timeout=30,
        )
        assert r1.returncode == 0, f"--simulate cube failed:\n{r1.stderr}\n{r1.stdout}"
        tel1 = json.loads(r1.stdout.strip().splitlines()[-1])
        assert tel1.get("ok") is True and tel1.get("fault") == 0, tel1
        cube_z = tel1["instances"][0]["posMm"]["z"]
        assert -2.0 <= cube_z <= 2.0, f"Cube did not settle on floor: z={cube_z}"
        print(f"Test 1 (falling cube) PASS: z={cube_z:.2f} mm, steps={tel1['steps']}")

        # 2. Rear-driven 4-wheel car test
        car_json = tmp_path / "car.json"
        car_json.write_text(json.dumps(build_rear_drive_car_doc()))
        r2 = subprocess.run(
            [str(BIN), "--simulate", str(car_json), "--animation", "Drive", "--duration", "1200"],
            capture_output=True, text=True, timeout=30,
        )
        assert r2.returncode == 0, f"--simulate car failed:\n{r2.stderr}\n{r2.stdout}"
        tel2 = json.loads(r2.stdout.strip().splitlines()[-1])
        assert tel2.get("ok") is True and tel2.get("fault") == 0, tel2
        by_id = {b["id"]: b for b in tel2["instances"]}
        ch = by_id["inst-chassis"]
        fl = by_id["inst-fl"]
        cx = ch["posMm"]["x"]
        vx = ch["velMmPerSec"]["x"]
        wy_fl = fl["omegaRadPerSec"]["y"]
        v_wheel = wy_fl * 34.0  # mm/s
        slip_ratio = abs(vx - v_wheel) / max(abs(vx), 1.0)
        print(f"Test 2 (rear-drive car) PASS: x={cx:.1f} mm, vx={vx:.1f} mm/s, fl_omega_y={wy_fl:.2f} rad/s (v_wheel={v_wheel:.1f} mm/s, slip={slip_ratio:.3f})")
        assert cx > 150.0, f"Car did not drive forward: x={cx}"
        assert wy_fl > 4.0, f"Passive front wheel did not spin forward: wy={wy_fl}"
        assert slip_ratio < 0.20, f"Excessive front wheel slip: {slip_ratio}"

        # 3. Headless --render of physics clip under Xvfb
        out_gif = tmp_path / "car-drive.gif"
        xvfb_proc, disp = start_xvfb()
        try:
            env = os.environ.copy()
            env["DISPLAY"] = disp
            env["LIBGL_ALWAYS_SOFTWARE"] = "1"
            env["PUPPYCAD_LIVE_DISABLE"] = "1"
            r3 = subprocess.run(
                [str(BIN), "--render", str(car_json), str(out_gif), "--clean", "--studio", "--grid", "--animation", "Drive", "--frames", "12", "--fps", "12"],
                env=env, capture_output=True, text=True, timeout=60,
            )
            assert r3.returncode == 0, f"--render physics car failed:\n{r3.stderr}\n{r3.stdout}"
            meta3 = json.loads(r3.stdout.strip().splitlines()[-1])
            assert meta3.get("ok") is True and out_gif.is_file() and out_gif.stat().st_size > 10000, meta3
            print(f"Test 3 (--render physics clip) PASS: {out_gif.stat().st_size} bytes, frames={meta3['frames']}")
        finally:
            xvfb_proc.terminate()
            try:
                xvfb_proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                xvfb_proc.kill()

    print("physics_sim.py: ALL CHECKS PASSED")


if __name__ == "__main__":
    main()
