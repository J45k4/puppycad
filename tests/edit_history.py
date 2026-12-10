#!/usr/bin/env python3
"""Headless GUI & persistence test for PuppyCAD's branching Edit History & Checkpoints."""

import ctypes as C
import json
import os
import secrets
import shutil
import socket
import subprocess
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
XVFB = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
PUPPYCAD = str(ROOT / "workdir/flexscript/puppycad")
SRC_PCAD = ROOT / "workdir/puppybot.pcad"


class McpClient:
    def __init__(self, cmd, env):
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        self.next_id = 1
        self.request("initialize", {"protocolVersion": "2024-11-05"})

    def request(self, method, params=None):
        req_id = self.next_id
        self.next_id += 1
        line = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}})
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

    def call(self, name, arguments=None):
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        return json.loads(result["content"][0]["text"])

    def close(self):
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=5)


def live_cmd(sock_path, payload):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(30.0)
        s.connect(sock_path)
        s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        buf = b""
        while b"\n" not in buf:
            ch = s.recv(65536)
            if not ch:
                break
            buf += ch
    return json.loads(buf.split(b"\n", 1)[0].decode("utf-8"))


def wait_for_x11(server, display, auth):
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


def launch_app(tmp_dir, pcad_path, display, auth):
    sock_path = str(tmp_dir / f"live_{secrets.token_hex(4)}.sock")
    reg_path = str(tmp_dir / f"reg_{secrets.token_hex(4)}.json")
    env = os.environ.copy()
    env.update(
        DISPLAY=display,
        XAUTHORITY=str(auth),
        PUPPYCAD_LIVE_SOCK=sock_path,
        PUPPYCAD_LIVE_REGISTRY=reg_path,
        PUPPYCAD_BIN=PUPPYCAD,
    )
    app = subprocess.Popen([PUPPYCAD, str(pcad_path)], cwd=str(ROOT), env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    for _ in range(120):
        if Path(sock_path).exists():
            probe = subprocess.run([PUPPYCAD, "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True)
            if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                break
        time.sleep(0.05)
    mcp = McpClient([PUPPYCAD, "--mcp", "--socket", sock_path], env)
    return app, mcp, sock_path


def run():
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(
        SDL_VIDEODRIVER="x11",
        SDL_AUDIODRIVER="dummy",
        LIBGL_ALWAYS_SOFTWARE="1",
        GALLIUM_DRIVER="llvmpipe",
        LP_NUM_THREADS="2",
    )
    tmp_dir = Path(tempfile.mkdtemp(prefix="puppy_ehist_"))
    tmp_pcad = tmp_dir / "puppybot_ehist.pcad"
    shutil.copy2(SRC_PCAD, tmp_pcad)
    auth = tmp_dir / "auth"
    auth.touch()
    number = next(
        n for n in range(250, 350)
        if not Path(f"/tmp/.X11-unix/X{n}").exists() and not Path(f"/tmp/.X{n}-lock").exists()
    )
    display = f":{number}"
    subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
    server = subprocess.Popen(
        [XVFB, display, "-screen", "0", "1280x800x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        start_new_session=True,
    )
    app = mcp = None
    try:
        wait_for_x11(server, display, auth)
        app, mcp, sock_path = launch_app(tmp_dir, tmp_pcad, display, auth)

        # 1. Open 3D PCB View, create persistent checkpoint, edit main trunk, jump back & fork amber branch
        mcp.call("cad_apply", {"ops": [
            {"op": "open_pcb", "board": "board-1", "view": "3d", "preset": "iso"},
            {"op": "create_checkpoint", "name": "Pre-autoroute baseline"},
            {"op": "add_pcb_text", "board": "board-1", "text": "REV_MAIN", "layer": "F.SilkS", "at": [15, 72], "size": 1.5},
        ]})
        st1 = mcp.call("cad_status", {})
        eh1 = st1.get("editHistory", {})
        cp_node = next((n for n in eh1.get("nodes", []) if n.get("label") == "Pre-autoroute baseline"), None)
        assert cp_node and cp_node.get("pinned") is True, eh1

        # Jump back to checkpoint and fork a sibling branch
        mcp.call("cad_apply", {"ops": [
            {"op": "restore_history", "name": "Pre-autoroute baseline"},
            {"op": "add_pcb_text", "board": "board-1", "text": "ALT_BRANCH", "layer": "F.SilkS", "at": [18, 72], "size": 1.5},
            {"op": "open_history", "open": True, "filter": "all"},
        ]})

        st2 = mcp.call("cad_status", {})
        eh2 = st2.get("editHistory", {})
        assert eh2.get("open") is True, eh2
        assert eh2.get("count", 0) >= 4, eh2
        assert eh2.get("checkpointCount", 0) >= 1, eh2
        assert any(n.get("branchCol") == 1 for n in eh2.get("nodes", [])), f"Expected forked branchCol==1 node: {eh2}"

        # Screenshot 1: History sidebar + 3D CM5 Carrier PCB
        shot1 = ROOT / "workdir/edit-history-3d-pcb.png"
        assert live_cmd(sock_path, {"cmd": "screenshot", "out": str(shot1)}).get("ok")

        # Screenshot 2: Compare banner active against checkpoint
        mcp.call("cad_apply", {"ops": [
            {"op": "open_history", "open": True, "compareId": cp_node["id"]},
        ]})
        shot2 = ROOT / "workdir/edit-history-compare.png"
        assert live_cmd(sock_path, {"cmd": "screenshot", "out": str(shot2)}).get("ok")

        # Save to disk (persists checkpoints inside binary .pcad)
        mcp.call("cad_apply", {"ops": [{"op": "save"}]})
        mcp.close()
        app.terminate()
        app.wait(timeout=5)
        mcp = app = None

        # 2. Restart PuppyCAD on saved .pcad and verify checkpoint persisted cleanly
        app, mcp, sock_path = launch_app(tmp_dir, tmp_pcad, display, auth)
        st_reload = mcp.call("cad_status", {})
        eh_reload = st_reload.get("editHistory", {})
        assert eh_reload.get("checkpointCount", 0) >= 1, f"Checkpoint did not persist across reload: {eh_reload}"
        cp_reloaded = next((n for n in eh_reload.get("nodes", []) if n.get("label") == "Pre-autoroute baseline"), None)
        assert cp_reloaded and cp_reloaded.get("pinned") is True and cp_reloaded.get("saved") is True, eh_reload

        # Restore persisted checkpoint cleanly
        mcp.call("cad_apply", {"ops": [{"op": "restore_history", "name": "Pre-autoroute baseline"}]})
        st_restored = mcp.call("cad_status", {})
        assert st_restored.get("editHistory", {}).get("activeId") == cp_reloaded["id"], st_restored
        print("ALL EDIT HISTORY TESTS PASSED")
    finally:
        if mcp is not None:
            mcp.close()
        if app is not None:
            if app.poll() is not None and app.stderr:
                print("APP STDERR:", app.stderr.read().decode(errors="replace"))
            app.terminate()
            try:
                app.wait(timeout=5)
            except subprocess.TimeoutExpired:
                app.kill()
        server.terminate()
        server.wait(timeout=5)
        shutil.rmtree(tmp_dir, ignore_errors=True)


if __name__ == "__main__":
    run()
