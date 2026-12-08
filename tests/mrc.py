"""Headless Xvfb end-to-end test for PuppyCAD's Mechanical Rules Check (MRC)."""
import ctypes as C
import json
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
SCREENSHOT_OUT = ROOT / "workdir/mrc-panel.png"


class McpClient:
    """Persistent line-delimited JSON-RPC 2.0 MCP client over stdio."""

    def __init__(self, cmd: list[str], env: dict[str, str]):
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        self.next_id = 1

    def request(self, method: str, params: dict | None = None) -> dict:
        req_id = self.next_id
        self.next_id += 1
        line = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}})
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        while True:
            raw = self.proc.stdout.readline()
            if not raw:
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"MCP server closed unexpectedly (stderr={err!r})")
            raw = raw.strip()
            if raw:
                msg = json.loads(raw)
                if msg.get("id") == req_id:
                    return msg

    def call(self, name: str, arguments: dict | None = None) -> tuple[dict, dict]:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        payload = json.loads(result["content"][0]["text"])
        return payload, result

    def close(self) -> None:
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=5)


def wait_for_x11(server: subprocess.Popen[bytes], display: str, auth: Path) -> None:
    """Wait until Xvfb accepts X11 connections via abstract or Unix socket."""
    os.environ.update(DISPLAY=display, XAUTHORITY=str(auth))
    xlib = C.CDLL("libX11.so.6")
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    for _ in range(80):
        conn = xlib.XOpenDisplay(None)
        if conn:
            xlib.XCloseDisplay(conn)
            return
        if server.poll() is not None:
            err = server.stderr.read().decode() if server.stderr else ""
            raise RuntimeError(f"Xvfb exited early: {err}")
        time.sleep(0.05)
    raise RuntimeError(f"Xvfb failed to accept XOpenDisplay on {display}")


def make_plate_ops(name: str, w: float, d: float, h: float, holes: list[tuple[float, float, float]] | None = None) -> list[dict]:
    """Build ops for a rectangular plate centered at XY=(0,0), Z in [0, h], with optional vertical holes."""
    ops = [
        {"op": "create_part", "name": name},
        {"op": "add_sketch", "plane": "Top", "name": "BodySketch"},
        {"op": "add_rectangle", "sketch": "BodySketch", "cx": 0.0, "cy": 0.0, "width": w, "height": d},
        {"op": "extrude", "name": "BodyPad", "sketch": "BodySketch", "profile": 1, "depth": h, "endCondition": "blind"},
    ]
    if holes:
        for idx, (hx, hy, r) in enumerate(holes):
            sk_name = f"HoleSk{idx}"
            ops.append({"op": "add_sketch", "plane": "Top", "name": sk_name})
            ops.append({"op": "add_circle", "sketch": sk_name, "cx": hx, "cy": hy, "radius": r, "segments": 16})
            ops.append({
                "op": "extrude",
                "name": f"HoleCut{idx}",
                "sketch": sk_name,
                "profile": 1,
                "depth": h + 2.0,
                "operation": "cut",
                "endCondition": "through-all",
            })
    return ops


def query_mrc(mcp: McpClient, sweep_joints: bool = False, samples: int = 9) -> dict:
    q, _ = mcp.call("cad_query", {"include_mrc": True, "sweep_joints": sweep_joints, "samples": samples})
    assert "mrc" in q, f"Missing mrc in cad_query response: {q.keys()}"
    return q["mrc"]


def diag_codes(mrc: dict) -> set[str]:
    return {d["code"] for d in mrc.get("issues", [])}


def run() -> None:
    if not os.access(PUPPYCAD, os.X_OK):
        raise SystemExit(f"Missing built binary: {PUPPYCAD}")
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    if not os.access(xvfb, os.X_OK):
        raise SystemExit("Headless MRC test requires Xvfb.")

    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(
        SDL_VIDEODRIVER="x11",
        SDL_AUDIODRIVER="dummy",
        LIBGL_ALWAYS_SOFTWARE="1",
        GALLIUM_DRIVER="llvmpipe",
        LP_NUM_THREADS="2",
    )

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen(
            [xvfb, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            start_new_session=True,
        )
        sock_path = str(tmp_dir / "live.sock")
        reg_path = str(tmp_dir / "live-active.json")
        doc_path = tmp_dir / "mrc-suite.pcad"

        app = None
        mcp = None
        try:
            wait_for_x11(server, display, auth)
            env = os.environ.copy()
            env.update(
                PUPPYCAD_LIVE_SOCK=sock_path,
                PUPPYCAD_LIVE_REGISTRY=reg_path,
                PUPPYCAD_BIN=str(PUPPYCAD),
            )
            app = subprocess.Popen([str(PUPPYCAD), str(doc_path)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(100):
                if Path(sock_path).exists():
                    probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True)
                    if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                        break
                if app.poll() is not None:
                    raise RuntimeError(f"GUI exited early: {app.stderr.read().decode()}")
                time.sleep(0.05)
            else:
                raise RuntimeError("Timed out waiting for PuppyCAD live socket")

            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)
            mcp.request("initialize", {"protocolVersion": "2024-11-05"})

            # 1. Build a clean bolted assembly: BasePlate (Z=[0,4]) + TopPlate (Z=[4,8]) with 4x M3 holes on 20x20 grid
            grid_holes = [(-10.0, -10.0, 1.6), (10.0, -10.0, 1.6), (-10.0, 10.0, 1.6), (10.0, 10.0, 1.6)]
            setup_ops = [
                {"op": "set_mech_rules", "minClearanceMm": 0.2, "seatingToleranceMm": 0.5, "alignmentToleranceMm": 0.5, "minWallMm": 2.0, "checkSupport": True, "checkBom": False},
                *make_plate_ops("BasePlate", 40.0, 40.0, 4.0, grid_holes),
                *make_plate_ops("TopPlate", 40.0, 40.0, 4.0, grid_holes),
                {
                    "op": "add_mount_interface",
                    "part": "BasePlate",
                    "name": "TopMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 4.0],
                    "axis": [0, 0, 1],
                    "uAxis": [1, 0, 0],
                    "grid": [20.0, 20.0],
                },
                {
                    "op": "add_mount_interface",
                    "part": "TopPlate",
                    "name": "BottomMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 0.0],
                    "axis": [0, 0, -1],
                    "uAxis": [1, 0, 0],
                    "grid": [20.0, 20.0],
                },
                {"op": "create_assembly", "name": "TestAsm"},
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "BasePlate", "name": "BaseInst", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "TestAsm", "instance": "BaseInst"},
                {"op": "set_collision", "assembly": "TestAsm", "instance": "BaseInst", "enabled": True},
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "TopPlate", "name": "TopInst", "translation": [0, 0, 4.0]},
                {"op": "set_collision", "assembly": "TestAsm", "instance": "TopInst", "enabled": True},
                {
                    "op": "add_mech_connection",
                    "assembly": "TestAsm",
                    "name": "BaseToTop",
                    "kind": "bolted",
                    "a": {"instance": "BaseInst", "interface": "TopMount"},
                    "b": {"instance": "TopInst", "interface": "BottomMount"},
                    "fastener": "M3x10",
                },
            ]
            mcp.call("cad_apply", {"ops": setup_ops})
            mrc = query_mrc(mcp)
            assert mrc["status"] == "passed" and mrc["errorCount"] == 0, f"Expected clean pass, got: {mrc}"

            # 2. Thread mismatch: change TopPlate BottomMount to M2
            mcp.call("cad_apply", {"ops": [{
                "op": "add_mount_interface",
                "part": "TopPlate",
                "name": "BottomMount",
                "kind": "bolt_pattern",
                "role": "clearance",
                "thread": "M2",
                "thicknessMm": 4.0,
                "origin": [0, 0, 0.0],
                "axis": [0, 0, -1],
                "uAxis": [1, 0, 0],
                "grid": [20.0, 20.0],
            }]})
            mrc2 = query_mrc(mcp)
            codes = diag_codes(mrc2)
            if "thread_mismatch" not in codes:
                insp, _ = mcp.call("cad_inspect", {})
                raise AssertionError(f"Expected thread_mismatch, got mrc={mrc2}, mech={insp.get('document', {}).get('mechanical')}")

            # Restore M3
            mcp.call("cad_apply", {"ops": [{
                "op": "add_mount_interface",
                "part": "TopPlate",
                "name": "BottomMount",
                "kind": "bolt_pattern",
                "role": "clearance",
                "thread": "M3",
                "thicknessMm": 4.0,
                "origin": [0, 0, 0.0],
                "axis": [0, 0, -1],
                "uAxis": [1, 0, 0],
                "grid": [20.0, 20.0],
            }]})

            # 3. Hole misaligned: shift TopInst by +3 mm in X
            mcp.call("cad_apply", {"ops": [{"op": "move_occurrence", "assembly": "TestAsm", "instance": "TopInst", "translation": [3.0, 0, 4.0]}]})
            codes = diag_codes(query_mrc(mcp))
            assert "hole_misaligned" in codes, f"Expected hole_misaligned, got: {codes}"
            mcp.call("cad_apply", {"ops": [{"op": "move_occurrence", "assembly": "TestAsm", "instance": "TopInst", "translation": [0, 0, 4.0]}]})

            # 4. Insufficient wall: ThinWallPlate (40x40) with corner hole at (18.0, 18.0) -> 0.4mm wall on two sides < minWallMm (2.0mm)
            mcp.call("cad_apply", {"ops": [
                *make_plate_ops("ThinWallPlate", 40.0, 40.0, 4.0, [(18.0, 18.0, 1.6)]),
                {
                    "op": "add_mount_interface",
                    "part": "ThinWallPlate",
                    "name": "ThinMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 4.0],
                    "axis": [0, 0, 1],
                    "uAxis": [1, 0, 0],
                    "holes": [[18.0, 18.0]],
                },
                {
                    "op": "add_mount_interface",
                    "part": "ThinWallPlate",
                    "name": "ThinBottom",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 0.0],
                    "axis": [0, 0, -1],
                    "uAxis": [1, 0, 0],
                    "holes": [[18.0, 18.0]],
                },
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "ThinWallPlate", "name": "ThinInst", "translation": [80.0, 0, 0]},
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "ThinWallPlate", "name": "ThinInst2", "translation": [80.0, 0, 4.0]},
                {
                    "op": "add_mech_connection",
                    "assembly": "TestAsm",
                    "name": "ThinConn",
                    "kind": "bolted",
                    "a": {"instance": "ThinInst", "interface": "ThinMount"},
                    "b": {"instance": "ThinInst2", "interface": "ThinBottom"},
                },
            ]})
            codes = diag_codes(query_mrc(mcp))
            assert "insufficient_wall" in codes, f"Expected insufficient_wall, got: {codes}"
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_mech_connection", "assembly": "TestAsm", "connection": "ThinConn"},
                {"op": "remove_occurrence", "assembly": "TestAsm", "instance": "ThinInst"},
                {"op": "remove_occurrence", "assembly": "TestAsm", "instance": "ThinInst2"},
            ]})

            # 5. Missing clearance hole: create SolidPlate with no holes, mount with clearance role in a connection
            mcp.call("cad_apply", {"ops": [
                *make_plate_ops("SolidPlate", 40.0, 40.0, 4.0, None),
                {
                    "op": "add_mount_interface",
                    "part": "SolidPlate",
                    "name": "SolidMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 0.0],
                    "axis": [0, 0, -1],
                    "uAxis": [1, 0, 0],
                    "grid": [20.0, 20.0],
                },
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "SolidPlate", "name": "SolidInst", "translation": [0, 0, 4.0]},
                {
                    "op": "add_mech_connection",
                    "assembly": "TestAsm",
                    "name": "SolidConn",
                    "kind": "bolted",
                    "a": {"instance": "BaseInst", "interface": "TopMount"},
                    "b": {"instance": "SolidInst", "interface": "SolidMount"},
                },
            ]})
            codes = diag_codes(query_mrc(mcp))
            assert "missing_clearance_hole" in codes, f"Expected missing_clearance_hole, got: {codes}"

            # 6. Target missing material: interface on BasePlate outside its 40x40 bounds (grid 60x60)
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_mech_connection", "assembly": "TestAsm", "connection": "SolidConn"},
                {"op": "remove_occurrence", "assembly": "TestAsm", "instance": "SolidInst"},
                {"op": "remove_mount_interface", "part": "SolidPlate", "interface": "SolidMount"},
                {
                    "op": "add_mount_interface",
                    "part": "BasePlate",
                    "name": "TopMount",
                    "kind": "bolt_pattern",
                    "role": "threaded",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 4.0],
                    "axis": [0, 0, 1],
                    "uAxis": [1, 0, 0],
                    "grid": [60.0, 60.0],
                },
                {
                    "op": "add_mount_interface",
                    "part": "TopPlate",
                    "name": "BottomMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 0.0],
                    "axis": [0, 0, -1],
                    "uAxis": [1, 0, 0],
                    "grid": [60.0, 60.0],
                },
            ]})
            codes = diag_codes(query_mrc(mcp))
            assert "target_missing_material" in codes, f"Expected target_missing_material, got: {codes}"

            # Restore BasePlate TopMount and TopPlate BottomMount to valid 20x20 clearance
            mcp.call("cad_apply", {"ops": [
                {
                    "op": "add_mount_interface",
                    "part": "BasePlate",
                    "name": "TopMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 4.0],
                    "axis": [0, 0, 1],
                    "uAxis": [1, 0, 0],
                    "grid": [20.0, 20.0],
                },
                {
                    "op": "add_mount_interface",
                    "part": "TopPlate",
                    "name": "BottomMount",
                    "kind": "bolt_pattern",
                    "role": "clearance",
                    "thread": "M3",
                    "thicknessMm": 4.0,
                    "origin": [0, 0, 0.0],
                    "axis": [0, 0, -1],
                    "uAxis": [1, 0, 0],
                    "grid": [20.0, 20.0],
                },
            ]})

            # 7. Unsupported part + BOM fastener shortage
            mcp.call("cad_apply", {"ops": [
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "SolidPlate", "name": "FloaterInst", "translation": [80.0, 0, 0]},
                {"op": "set_collision", "assembly": "TestAsm", "instance": "FloaterInst", "enabled": True},
                {"op": "set_mech_rules", "checkSupport": True, "checkBom": True},
            ]})
            codes = diag_codes(query_mrc(mcp))
            assert "unsupported_part" in codes, f"Expected unsupported_part, got: {codes}"
            assert "bom_fastener_shortage" in codes, f"Expected bom_fastener_shortage, got: {codes}"

            # Remove FloaterInst and disable checkBom for joint sweep test
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_occurrence", "assembly": "TestAsm", "instance": "FloaterInst"},
                {"op": "set_mech_rules", "checkSupport": True, "checkBom": False},
            ]})

            # 8. Joint sweep collision: add rotating ArmBar + obstacle Post
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "ArmBar"},
                {"op": "add_sketch", "plane": "Top", "name": "ArmSketch"},
                {"op": "add_rectangle", "sketch": "ArmSketch", "cx": 18.0, "cy": 0.0, "width": 44.0, "height": 8.0},
                {"op": "extrude", "name": "ArmPad", "sketch": "ArmSketch", "profile": 1, "depth": 4.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ObstaclePost"},
                {"op": "add_sketch", "plane": "Top", "name": "PostSketch"},
                {"op": "add_rectangle", "sketch": "PostSketch", "cx": 0.0, "cy": 0.0, "width": 8.0, "height": 8.0},
                {"op": "extrude", "name": "PostPad", "sketch": "PostSketch", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "ArmBar", "name": "ArmInst", "translation": [0, 0, 10.0]},
                {"op": "set_collision", "assembly": "TestAsm", "instance": "ArmInst", "enabled": True},
                {"op": "insert_occurrence", "assembly": "TestAsm", "part": "ObstaclePost", "name": "PostInst", "translation": [0, 25.0, 4.0]},
                {"op": "set_collision", "assembly": "TestAsm", "instance": "PostInst", "enabled": True},
                {
                    "op": "add_mate",
                    "assembly": "TestAsm",
                    "name": "ArmPivot",
                    "type": "revolute",
                    "a": {"instance": "TopInst", "position": [0, 0, 4.0]},
                    "b": {"instance": "ArmInst", "position": [0, 0, 0.0]},
                },
                {"op": "set_mate_limits", "assembly": "TestAsm", "mate": "ArmPivot", "min": 0.0, "max": 120.0},
            ]})
            sweep_mrc = query_mrc(mcp, sweep_joints=True, samples=9)
            assert sweep_mrc["collisionCount"] > 0 and "mesh_collision" in diag_codes(sweep_mrc), f"Expected mesh_collision on sweep, got: {sweep_mrc}"

            # Move PostInst out of reach -> collision clears
            mcp.call("cad_apply", {"ops": [{"op": "move_occurrence", "assembly": "TestAsm", "instance": "PostInst", "translation": [0, 60.0, 4.0]}]})
            clear_mrc = query_mrc(mcp, sweep_joints=True, samples=9)
            assert clear_mrc["collisionCount"] == 0, f"Expected 0 collisions after moving post, got: {clear_mrc}"

            # 9. cad_measure(mesh=True)
            m_clear, _ = mcp.call("cad_measure", {"mesh": True})
            assert m_clear.get("mesh") is True and m_clear["overlapCount"] == 0, f"Expected 0 mesh overlaps, got: {m_clear}"
            mcp.call("cad_apply", {"ops": [{"op": "move_occurrence", "assembly": "TestAsm", "instance": "PostInst", "translation": [25.0, 0.0, 10.0]}]})
            m_hit, _ = mcp.call("cad_measure", {"mesh": True})
            assert m_hit.get("mesh") is True and m_hit["overlapCount"] > 0, f"Expected overlapCount > 0, got: {m_hit}"

            # 10. Trigger a visible issue and screenshot the MRC panel
            mcp.call("cad_apply", {"ops": [{"op": "open_mrc"}]})
            mcp.call("cad_screenshot", {"out": str(SCREENSHOT_OUT)})
            assert SCREENSHOT_OUT.exists() and SCREENSHOT_OUT.stat().st_size > 1000, "MRC panel screenshot missing or empty"
            print("ALL MRC TESTS PASSED")
        finally:
            if mcp is not None:
                mcp.close()
            if app is not None:
                app.terminate()
                try:
                    app.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    app.kill()
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    run()
