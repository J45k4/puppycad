"""Headless Xvfb end-to-end test for PCB silkscreen label constraint solver."""
import ctypes as C
import json
import os
import secrets
import shutil
import subprocess
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
PUPPYBOT_PCAD = ROOT / "workdir/puppybot.pcad"
SHOT_2D = ROOT / "workdir/pcb-silk-puppybot-2d.png"
SHOT_3D = ROOT / "workdir/pcb-silk-puppybot-3d.png"


class McpClient:
    def __init__(self, cmd: list[str], env: dict[str, str]):
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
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
                raise RuntimeError(f"MCP EOF: {self.proc.stderr.read() if self.proc.stderr else ''}")
            raw = raw.strip()
            if raw:
                msg = json.loads(raw)
                if msg.get("id") == req_id:
                    return msg

    def call(self, name: str, arguments: dict | None = None) -> tuple[dict, dict]:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        return json.loads(result["content"][0]["text"]), result

    def close(self) -> None:
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=5)


def wait_for_x11(server: subprocess.Popen[bytes], display: str, auth: Path) -> None:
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
            raise RuntimeError("Xvfb exited early")
        time.sleep(0.05)
    raise RuntimeError("Xvfb timeout")


def drc_issues(mcp: McpClient, board: str | None = None) -> tuple[dict, list[dict]]:
    args = {"include_pcb": True}
    if board:
        args["board"] = board
    q, _ = mcp.call("cad_query", args)
    drc = q["drc"]
    return drc, drc.get("issues", [])


def launch_session(tmp: Path, pcad_path: Path, env: dict[str, str], sock_name: str):
    sock_path = str(tmp / sock_name)
    reg_path = str(tmp / f"{sock_name}.reg.json")
    s_env = env.copy()
    s_env.update(PUPPYCAD_LIVE_SOCK=sock_path, PUPPYCAD_LIVE_REGISTRY=reg_path, PUPPYCAD_BIN=str(PUPPYCAD))
    gui = subprocess.Popen(
        [str(PUPPYCAD), str(pcad_path)],
        cwd=ROOT, env=s_env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
    )
    for _ in range(120):
        if Path(sock_path).exists():
            probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=s_env, text=True, capture_output=True)
            if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                break
        time.sleep(0.05)
    mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], s_env)
    mcp.request("initialize", {"protocolVersion": "2024-11-05"})
    return gui, mcp


def main() -> None:
    assert PUPPYCAD.exists(), f"Missing binary: {PUPPYCAD}"
    assert PUPPYBOT_PCAD.exists(), f"Missing fixture: {PUPPYBOT_PCAD}"
    xvfb_bin = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")
    tmp = Path(tempfile.mkdtemp(prefix="puppycad-silk-"))
    number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
    display = f":{number}"
    auth = tmp / "Xauth"
    auth.touch()
    subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
    xvfb = subprocess.Popen([xvfb_bin, display, "-screen", "0", "1280x800x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
    try:
        wait_for_x11(xvfb, display, auth)
        env = os.environ.copy()

        # --- Test 1, 2, 3: Dense 6-resistor bank + board text + manual override + bake ---
        synth_pcad = tmp / "silk-test.pcad"
        gui, mcp = launch_session(tmp, synth_pcad, env, "s1.sock")
        try:
            ops = [
                {"op": "set_board_outline", "width": 50.0, "height": 35.0, "thickness": 1.6},
            ]
            for idx in range(1, 7):
                ops.append({"op": "add_component", "reference": f"R{idx}", "value": "10k", "footprint": "0603"})
            for idx in range(1, 7):
                ops.append({"op": "place_footprint", "component": f"R{idx}", "at": [12.0 + (idx - 1) * 3.0, 18.0], "rotation": 0, "side": "front"})
            # Add board-level silkscreen text right above R2..R3 where naive top labels would collide
            ops.append({"op": "add_pcb_text", "text": "MOTOR BANK", "at": [16.5, 20.4], "layer": "F.SilkS", "size": 1.2, "thickness": 0.18})
            res, _ = mcp.call("cad_apply", {"ops": ops})
            assert res["ok"], res

            drc, issues = drc_issues(mcp)
            silk_issues = [i for i in issues if i["code"] in ("silk_overlap", "silk_over_pad", "silk_off_board")]
            assert not silk_issues, f"Unexpected silkscreen DRC issues on solved dense bank: {silk_issues}"

            fab_dir = tmp / "fab"
            res_fab, _ = mcp.call("cad_apply", {"ops": [{"op": "export_pcb_fab", "dir": str(fab_dir), "prefix": "silk"}]})
            assert res_fab["ok"], res_fab
            f_silk = fab_dir / "silk-F_SilkS.gto"
            assert f_silk.exists() and f_silk.stat().st_size > 200

            # Test 2: Manual override placing R1's label onto its own pad -> triggers silk_over_pad
            res_ov, _ = mcp.call("cad_apply", {"ops": [
                {"op": "place_ref_label", "component": "R1", "at": [11.2, 18.0], "rotation": 0, "size": 0.95, "locked": True},
            ]})
            assert res_ov["ok"], res_ov
            _, issues2 = drc_issues(mcp)
            codes2 = {i["code"] for i in issues2}
            assert "silk_over_pad" in codes2, f"Expected silk_over_pad when locked onto pad, got {issues2}"

            # Reset R1 override -> solver recovers and clears warning
            res_rst, _ = mcp.call("cad_apply", {"ops": [
                {"op": "place_ref_label", "component": "R1", "reset": True},
            ]})
            assert res_rst["ok"], res_rst
            _, issues3 = drc_issues(mcp)
            silk_issues3 = [i for i in issues3 if i["code"] in ("silk_overlap", "silk_over_pad", "silk_off_board")]
            assert not silk_issues3, f"Expected clean silkscreen after reset, got {silk_issues3}"

            # Test 3: Bake solved placements and verify ref_at/ref_rot/ref_size persisted
            res_bk, _ = mcp.call("cad_apply", {"ops": [{"op": "solve_silkscreen", "bake": True}]})
            assert res_bk["ok"], res_bk
            insp, _ = mcp.call("cad_inspect", {})
            pls = insp["document"]["electrical"]["boards"][0]["placements"]
            for p in pls:
                assert "ref_at" in p and isinstance(p["ref_at"], list) and len(p["ref_at"]) == 2, f"Missing baked ref_at: {p}"
                assert "ref_rot" in p and "ref_size" in p, f"Missing baked ref_rot/ref_size: {p}"
            print("Tests 1-3 passed: dense 6-resistor bank solved (0 silk DRC), override+reset, bake verified")
        finally:
            mcp.close()
            gui.kill()
            gui.wait(timeout=5)

        # --- Test 4: PuppyBot CM5 live check + organized tree + 2D/3D visual screenshots ---
        cm5_copy = tmp / "puppybot-cm5.pcad"
        shutil.copyfile(PUPPYBOT_PCAD, cm5_copy)
        gui2, mcp2 = launch_session(tmp, cm5_copy, env, "s2.sock")
        try:
            q_cm5, _ = mcp2.call("cad_query", {})
            assert not q_cm5.get("readOnly"), f"Expected editable PuppyBot project, got readOnly: {q_cm5}"
            assert len(q_cm5.get("objects", [])) >= 170, f"Expected all assembly instances, got {len(q_cm5.get('objects', []))}"
            insp_cm5, _ = mcp2.call("cad_inspect", {})
            top_items = insp_cm5["document"]["items"]
            assert len(top_items) == 2 and top_items[0].get("type") == "assembly" and top_items[1].get("kind") == "folder" and top_items[1].get("name") == "Parts", f"Expected [PuppyBot, Parts], got {[(x.get('type') or x.get('kind'), x.get('name')) for x in top_items]}"
            assert len(top_items[1].get("items", [])) == 9, f"Expected 9 subsystem folders under Parts, got {len(top_items[1].get('items', []))}"
            assert insp_cm5["document"]["electrical"].get("name") == "PuppyBot Electronics", insp_cm5["document"]["electrical"].get("name")
            tree_shot = ROOT / "workdir/puppybot-organized-tree.png"
            mcp2.call("cad_screenshot", {"out": str(tree_shot)})
            assert tree_shot.exists() and tree_shot.stat().st_size > 10000

            drc_cm5, issues_cm5 = drc_issues(mcp2)
            overlaps = [i for i in issues_cm5 if i["code"] == "silk_overlap"]
            over_pads = [i for i in issues_cm5 if i["code"] == "silk_over_pad"]
            off_board = [i for i in issues_cm5 if i["code"] == "silk_off_board"]
            print(f"PuppyBot CM5 silk DRC: overlap={len(overlaps)}, over_pad={len(over_pads)}, off_board={len(off_board)}")
            for it in overlaps + over_pads + off_board:
                print(f"  - [{it['code']}] {it['message']} @ {it.get('at')}")
            assert len(overlaps) <= 5, f"Too many silk_overlap warnings on PuppyBot CM5: {overlaps}"

            # 2D PCB screenshot
            mcp2.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "2d", "fit": True}]})
            time.sleep(0.3)
            mcp2.call("cad_screenshot", {"out": str(SHOT_2D)})
            assert SHOT_2D.exists() and SHOT_2D.stat().st_size > 10000

            # 3D PCB close-up screenshot (angled top view of PuppyBot CM5 carrier board)
            mcp2.call("cad_apply", {"ops": [
                {"op": "open_pcb", "open": True, "view": "3d", "preset": "iso"},
                {"op": "set_camera", "yaw": 10.0, "pitch": 62.0, "zoom": 55.0, "pan": [-10.0, 5.0, 0.0]},
            ]})
            time.sleep(0.35)
            mcp2.call("cad_screenshot", {"out": str(SHOT_3D)})
            assert SHOT_3D.exists() and SHOT_3D.stat().st_size > 10000
            print(f"PuppyBot CM5 screenshots saved: {SHOT_2D.name}, {SHOT_3D.name}")
        finally:
            mcp2.close()
            gui2.kill()
            gui2.wait(timeout=5)

        print("ALL SILKSCREEN SOLVER TESTS PASSED")
    finally:
        xvfb.kill()
        xvfb.wait(timeout=5)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
