"""Dogfood all new native PuppyCAD features directly on puppybot-cm5.pcad & cm5-stack.pcad (without mutating originals)."""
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
CM5_DIR = ROOT / "workdir/puppybot-designs/cm5-stack"
CM5_ROBOT = CM5_DIR / "puppybot-cm5.pcad"
CM5_STACK = CM5_DIR / "cm5-stack.pcad"

OUT_STEP = ROOT / "workdir/cm5-native-full.step"
OUT_SECTION = ROOT / "workdir/cm5-wheel-section.svg"
OUT_STUDIO = ROOT / "workdir/cm5-studio.png"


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


def run() -> None:
    assert CM5_ROBOT.exists() and CM5_STACK.exists(), "Missing cm5-stack .pcad files"

    # 1. Single-shot native full-robot STEP export (> 2 MiB!)
    if OUT_STEP.exists():
        OUT_STEP.unlink()
    subprocess.run([str(PUPPYCAD), "--export", str(CM5_ROBOT), str(OUT_STEP)], check=True)
    step_sz = OUT_STEP.stat().st_size
    assert step_sz > 2 * 1024 * 1024, f"Expected >2 MiB single-shot STEP, got {step_sz}"
    print(f"1. Single-shot native STEP export: {OUT_STEP.name} = {step_sz:,} bytes ({step_sz / (1024*1024):.2f} MiB)")

    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        robot_copy = tmp_dir / "puppybot-cm5.pcad"
        shutil.copy2(CM5_ROBOT, robot_copy)

        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen([xvfb, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
        sock_path = str(tmp_dir / "live.sock")
        reg_path = str(tmp_dir / "live-active.json")
        app = mcp = None
        try:
            wait_for_x11(server, display, auth)
            env = os.environ.copy()
            env.update(PUPPYCAD_LIVE_SOCK=sock_path, PUPPYCAD_LIVE_REGISTRY=reg_path, PUPPYCAD_BIN=str(PUPPYCAD))
            app = subprocess.Popen([str(PUPPYCAD), str(robot_copy)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(120):
                if Path(sock_path).exists():
                    probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True)
                    if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                        break
                time.sleep(0.05)
            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)
            mcp.request("initialize", {"protocolVersion": "2024-11-05"})

            # 2. Native 4-layer PCB DRC + PDN resistance on puppybot-cm5.pcad
            insp, _ = mcp.call("cad_inspect", {})
            elec = insp["document"]["electrical"]
            nets = {n["name"]: n for n in elec["nets"]}
            q_pcb, _ = mcp.call("cad_query", {"include_pcb": True})
            drc = q_pcb["drc"]
            print(f"2. Native 4-layer DRC: status={drc['status']}, tracks={drc['trackCount']}, vias={drc['viaCount']}, unrouted={drc['unroutedCount']}, errors={drc['errorCount']}")

            # Find a power net with U6 & M1 (or L2 & M1)
            pdn_net = next((nm for nm in ("5V", "+5V", "VCC_SYSIN", "5V_CM5", "V5_CM5") if nm in nets), None)
            if pdn_net:
                q_pdn, _ = mcp.call("cad_query", {
                    "include_pdn": True,
                    "pdn": {"net": pdn_net, "fromRef": "L2", "toRef": "M1", "gridMm": 0.5},
                })
                print(f"3. Native PDN ({pdn_net} L2->M1):", q_pdn["pdn"])
            else:
                print("3. Power nets available:", [nm for nm in nets if "5V" in nm or "BAT" in nm or "SYS" in nm][:8])

            # 4. Exact BVH clearances on the solved robot
            for target in ("SteerServoBody", "UpperDeck", "Battery3S"):
                m_res, _ = mcp.call("cad_measure", {"a": "PuppyBotCM5Carrier", "b": target, "clearance": True})
                print(f"4. Exact BVH clearance Carrier <-> {target}: {m_res.get('minClearanceMm')} mm")

            # 5. Native 2D Wheel Cross-Section SVG (X = 92 mm front axle plane)
            mcp.call("cad_apply", {"ops": [
                {"op": "export_section", "axis": "X", "offsetMm": 92.0, "out": str(OUT_SECTION), "title": "PuppyBot CM5 Front Axle & Wheels (X = 92 mm)"},
            ]})
            sec_q, _ = mcp.call("cad_query", {"include_section": True, "axis": "X", "offsetMm": 92.0})
            assert OUT_SECTION.exists() and sec_q["section"]["segmentCount"] > 10, sec_q["section"]
            print(f"5. Native 2D cross-section SVG: {OUT_SECTION.name} ({sec_q['section']['partCount']} parts, {sec_q['section']['segmentCount']} segments)")

            # 6. Native Studio render
            mcp.call("cad_screenshot", {"out": str(OUT_STUDIO), "yaw": 36, "pitch": 22, "zoom": 145, "pan": [10, 0, 45], "studio": True})
            assert OUT_STUDIO.exists() and OUT_STUDIO.stat().st_size > 1000
            print(f"6. Native Studio render: {OUT_STUDIO.name} ({OUT_STUDIO.stat().st_size:,} bytes)")
            print("ALL CM5 NATIVE DOGFOOD CHECKS PASSED")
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
