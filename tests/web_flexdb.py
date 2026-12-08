#!/usr/bin/env python3
import asyncio
import base64
import json
import os
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import websockets

ROOT = pathlib.Path(__file__).resolve().parent.parent
SERVER_BIN = ROOT / "workdir" / "flexscript" / "puppycad-server"
WEB_DIR = ROOT / "workdir" / "flexscript" / "web"
WASM_FILE = WEB_DIR / "puppycad.wasm"
SAMPLE_PCAD = ROOT / "untitled.pcad"
ASSEMBLY_PCAD = ROOT / "tests" / "fixtures" / "assembly.pcad"
SCREENSHOT_WEBGL2 = ROOT / "workdir" / "web-puppycad-webgl2.png"
SCREENSHOT_WEBGPU = ROOT / "workdir" / "web-puppycad-webgpu.png"


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def wait_for_health(base_url, timeout=10.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(f"{base_url}/api/health", timeout=1.0) as r:
                if r.status == 200:
                    return json.loads(r.read().decode("utf-8"))
        except Exception:
            time.sleep(0.1)
    raise RuntimeError("Timed out waiting for puppycad-server /api/health")


def http_req(url, method="GET", data=None, headers=None):
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=10.0) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()


def cdp_run(chromium, url, out_path, tmp, backend):
    user_data = pathlib.Path(tmp) / f"chrome-profile-{backend}"
    cfg_dir = pathlib.Path(tmp) / "xdg-config"
    cache_dir = pathlib.Path(tmp) / "xdg-cache"
    user_data.mkdir(exist_ok=True)
    cfg_dir.mkdir(exist_ok=True)
    cache_dir.mkdir(exist_ok=True)
    env = os.environ.copy()
    env["HOME"] = tmp
    env["XDG_CONFIG_HOME"] = str(cfg_dir)
    env["XDG_CACHE_HOME"] = str(cache_dir)

    cmd = [
        chromium,
        "--headless=new",
        "--no-sandbox",
        "--disable-setuid-sandbox",
        "--disable-dev-shm-usage",
        "--disable-gpu-sandbox",
        "--disable-crash-reporter",
        "--remote-debugging-port=0",
        "--enable-webgl",
        "--enable-unsafe-webgpu",
        "--enable-features=Vulkan",
        "--use-vulkan=swiftshader",
        "--use-gl=angle",
        "--use-angle=swiftshader",
        "--enable-unsafe-swiftshader",
        "--ignore-gpu-blocklist",
        f"--user-data-dir={user_data}",
        "--window-size=1280,800",
        url,
    ]
    proc = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        ws_port = None
        deadline = time.monotonic() + 15.0
        while time.monotonic() < deadline:
            line = proc.stderr.readline()
            if not line:
                if proc.poll() is not None:
                    raise RuntimeError(f"Chromium exited early ({proc.returncode})")
                continue
            m = re.search(r"DevTools listening on ws://127\.0\.0\.1:(\d+)/", line)
            if m:
                ws_port = int(m.group(1))
                break
        if not ws_port:
            raise RuntimeError("Timed out waiting for Chromium DevTools port")

        page_ws = None
        deadline = time.monotonic() + 10.0
        while time.monotonic() < deadline:
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{ws_port}/json/list", timeout=2.0) as r:
                    targets = json.loads(r.read().decode("utf-8"))
                    for t in targets:
                        if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
                            page_ws = t["webSocketDebuggerUrl"]
                            break
                    if page_ws:
                        break
            except Exception:
                pass
            time.sleep(0.1)
        if not page_ws:
            raise RuntimeError("No Chromium page target found")

        async def interact():
            errors = []
            async with websockets.connect(page_ws, max_size=32 * 1024 * 1024) as ws:
                msg_id = 0

                async def call(method, params=None):
                    nonlocal msg_id
                    msg_id += 1
                    cid = msg_id
                    await ws.send(json.dumps({"id": cid, "method": method, "params": params or {}}))
                    while True:
                        raw = await asyncio.wait_for(ws.recv(), timeout=15.0)
                        data = json.loads(raw)
                        if data.get("id") == cid:
                            if "error" in data:
                                raise RuntimeError(f"CDP {method} error: {data['error']}")
                            return data.get("result", {})
                        ev = data.get("method")
                        if ev == "Runtime.exceptionThrown":
                            desc = data["params"].get("exceptionDetails", {}).get("text", "JS exception")
                            exc = data["params"].get("exceptionDetails", {}).get("exception", {}).get("description", "")
                            errors.append(f"{desc}: {exc}")
                        elif ev == "Runtime.consoleAPICalled" and data["params"].get("type") == "error":
                            args = " ".join(str(a.get("value") or a.get("description") or "") for a in data["params"].get("args", []))
                            errors.append(f"console.error: {args}")
                        elif ev == "Log.entryAdded" and data["params"].get("entry", {}).get("level") == "error":
                            entry = data["params"]["entry"]
                            if "favicon.ico" not in (entry.get("url") or ""):
                                errors.append(f"log.error: {entry.get('text', '')} ({entry.get('url', '')})")

                await call("Page.enable")
                await call("Runtime.enable")
                await call("Log.enable")
                await call("Emulation.setDeviceMetricsOverride", {
                    "width": 1280, "height": 800, "deviceScaleFactor": 1, "mobile": False,
                })

                state = None
                end_t = time.monotonic() + 25.0
                while time.monotonic() < end_t:
                    res = await call("Runtime.evaluate", {
                        "expression": """(() => {
                            const s = document.getElementById('status-pill')?.textContent || '';
                            const gpu = document.getElementById('btn-gfx-webgpu')?.classList.contains('active') || false;
                            const gl2 = document.getElementById('btn-gfx-webgl2')?.classList.contains('active') || false;
                            return { status: s, gpu, gl2 };
                        })()""",
                        "returnByValue": True,
                    })
                    state = res.get("result", {}).get("value") or {}
                    st_text = state.get("status", "")
                    if st_text and st_text != "Loading WebAssembly…":
                        if st_text.startswith("Error:") or st_text.startswith("Open failed:"):
                            raise RuntimeError(f"PuppyCAD ({backend}) failed in browser: {st_text} | errors={errors}")
                        break
                    await asyncio.sleep(0.25)

                await asyncio.sleep(0.8)
                shot = await call("Page.captureScreenshot", {"format": "png"})
                out_path.write_bytes(base64.b64decode(shot["data"]))
                return state, errors

        state, errors = asyncio.run(interact())
        assert state and state.get("status") and state["status"] != "Loading WebAssembly…", f"Timed out loading ({backend}): {state}, errors={errors}"
        if backend == "webgpu":
            assert state.get("gpu") is True, f"Expected WebGPU active, got {state}, errors={errors}"
        else:
            assert state.get("gl2") is True, f"Expected WebGL2 active, got {state}, errors={errors}"
        assert not errors, f"Browser errors for {backend}: {errors}"
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()


def main():
    assert SERVER_BIN.is_file(), f"Missing {SERVER_BIN} (run ./build.sh web)"
    assert WASM_FILE.is_file() and WASM_FILE.stat().st_size > 1_000_000, f"Invalid {WASM_FILE}"
    assert SAMPLE_PCAD.is_file(), f"Missing {SAMPLE_PCAD}"

    sample_bytes = SAMPLE_PCAD.read_bytes()
    large_bytes = os.urandom(16384)  # > 4 KiB threshold to exercise FlexDB external blobs

    with tempfile.TemporaryDirectory(prefix="puppycad-web-test-") as tmp:
        db_path = pathlib.Path(tmp) / "test.flexdb"
        port = free_port()
        base_url = f"http://127.0.0.1:{port}"

        proc = subprocess.Popen(
            [
                str(SERVER_BIN),
                "--host", "127.0.0.1",
                "--port", str(port),
                "--db", str(db_path),
                "--web", str(WEB_DIR),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            health = wait_for_health(base_url)
            assert health.get("ok") is True and health.get("storage") == "flexdb", health

            # Static files & WASM MIME type
            st, hdrs, body = http_req(f"{base_url}/")
            assert st == 200 and b"puppycad-canvas" in body
            st, hdrs, wasm_body = http_req(f"{base_url}/puppycad.wasm")
            assert st == 200 and "application/wasm" in hdrs.get("Content-Type", "")
            assert len(wasm_body) == WASM_FILE.stat().st_size

            # PUT small .pcad project
            st, _, put_resp = http_req(
                f"{base_url}/api/projects/demo?name=Demo%20Part.pcad",
                method="PUT",
                data=sample_bytes,
                headers={"Content-Type": "application/octet-stream"},
            )
            assert st == 200, (st, put_resp)
            meta = json.loads(put_resp.decode("utf-8"))
            assert meta["ok"] is True and meta["id"] == "demo" and meta["name"] == "Demo Part.pcad"
            assert meta["sizeBytes"] == len(sample_bytes)

            # PUT large (>16 KiB) external blob
            st, _, put_large = http_req(
                f"{base_url}/api/projects/large-asm?name=Large%20Asm.pcad",
                method="PUT",
                data=large_bytes,
                headers={"Content-Type": "application/octet-stream"},
            )
            assert st == 200, (st, put_large)

            # List & verify GET byte-for-byte
            st, _, list_body = http_req(f"{base_url}/api/projects")
            assert st == 200
            items = json.loads(list_body.decode("utf-8"))
            ids = {it["id"]: it for it in items}
            assert "demo" in ids and "large-asm" in ids

            st, hdrs, got_sample = http_req(f"{base_url}/api/projects/demo")
            assert st == 200 and got_sample == sample_bytes
            assert hdrs.get("X-Project-Name") == "Demo Part.pcad"
            st, _, got_large = http_req(f"{base_url}/api/projects/large-asm")
            assert st == 200 and got_large == large_bytes
        finally:
            proc.terminate()
            proc.wait(timeout=5)

        # Restart server against the SAME FlexDB file to verify durable persistence
        port2 = free_port()
        base_url2 = f"http://127.0.0.1:{port2}"
        proc2 = subprocess.Popen(
            [
                str(SERVER_BIN),
                "--host", "127.0.0.1",
                "--port", str(port2),
                "--db", str(db_path),
                "--web", str(WEB_DIR),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            wait_for_health(base_url2)
            st, _, got_sample2 = http_req(f"{base_url2}/api/projects/demo")
            assert st == 200 and got_sample2 == sample_bytes, "demo did not persist across FlexDB restart"
            st, _, got_large2 = http_req(f"{base_url2}/api/projects/large-asm")
            assert st == 200 and got_large2 == large_bytes, "large-asm did not persist across FlexDB restart"

            # Delete large-asm and upload assembly.pcad so browser screenshots show 3D geometry
            st, _, del_resp = http_req(f"{base_url2}/api/projects/large-asm", method="DELETE")
            assert st == 200
            st, _, _ = http_req(f"{base_url2}/api/projects/large-asm")
            assert st == 404
            if ASSEMBLY_PCAD.is_file():
                st, _, _ = http_req(
                    f"{base_url2}/api/projects/demo?name=Assembly.pcad",
                    method="PUT",
                    data=ASSEMBLY_PCAD.read_bytes(),
                    headers={"Content-Type": "application/octet-stream"},
                )
                assert st == 200

            # Headless Chromium visual + WebGL2 + WebGPU + WASM test
            chromium = shutil.which("chromium") or shutil.which("chromium-browser") or shutil.which("google-chrome")
            if chromium:
                for backend, out_path in [("webgl2", SCREENSHOT_WEBGL2), ("webgpu", SCREENSHOT_WEBGPU)]:
                    url = f"{base_url2}/?backend={backend}"
                    if out_path.exists():
                        out_path.unlink()
                    cdp_run(chromium, url, out_path, tmp, backend)
                    assert out_path.is_file() and out_path.stat().st_size > 25000, f"Screenshot missing or blank for {backend}"
                    print(f"Captured headless {backend} screenshot: {out_path} ({out_path.stat().st_size} bytes)")
            else:
                print("WARNING: chromium not found, skipped headless browser screenshot")
        finally:
            proc2.terminate()
            proc2.wait(timeout=5)

    print("web_flexdb.py: ALL CHECKS PASSED")


if __name__ == "__main__":
    main()
