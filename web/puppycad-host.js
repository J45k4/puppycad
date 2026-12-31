// Browser runtime host for PuppyCAD WebAssembly (--target wasm32).
// Provides POSIX VFS syscalls, SDL2 window/input/cursor FFI, WebGPU & WebGL2 FFI,
// Canvas2D FreeType/HarfBuzz/Fontconfig FFI, and ffi_call_words thunking.

import { createWebGpuBackend } from "./webgpu-backend.js";
import { createEngineViewport } from "./engine/web.js";

const HID_SCANCODES = {
    KeyA: 4, KeyB: 5, KeyC: 6, KeyD: 7, KeyE: 8, KeyF: 9, KeyG: 10, KeyH: 11,
    KeyI: 12, KeyJ: 13, KeyK: 14, KeyL: 15, KeyM: 16, KeyN: 17, KeyO: 18, KeyP: 19,
    KeyQ: 20, KeyR: 21, KeyS: 22, KeyT: 23, KeyU: 24, KeyV: 25, KeyW: 26, KeyX: 27,
    KeyY: 28, KeyZ: 29,
    Digit1: 30, Digit2: 31, Digit3: 32, Digit4: 33, Digit5: 34,
    Digit6: 35, Digit7: 36, Digit8: 37, Digit9: 38, Digit0: 39,
    Enter: 40, NumpadEnter: 40, Escape: 41, Backspace: 42, Tab: 43, Space: 44,
    Minus: 45, Equal: 46, BracketLeft: 47, BracketRight: 48, Backslash: 49,
    Semicolon: 51, Quote: 52, Backquote: 53, Comma: 54, Period: 55, Slash: 56,
    F1: 58, F2: 59, F3: 60, F4: 61, F5: 62, F6: 63, F7: 64, F8: 65,
    F9: 66, F10: 67, F11: 68, F12: 69,
    Home: 74, PageUp: 75, Delete: 76, End: 77, PageDown: 78,
    ArrowRight: 79, ArrowLeft: 80, ArrowDown: 81, ArrowUp: 82,
    ControlLeft: 224, ShiftLeft: 225, AltLeft: 226, MetaLeft: 227,
    ControlRight: 228, ShiftRight: 229, AltRight: 230, MetaRight: 231,
};

function translateShaderToES300(src) {
    if (/^\s*#version\s+300\s+es\b/m.test(src)) return src;
    let out = src.replace(/^\s*#version\s+\d+(\s+(core|es))?\s*\r?\n?/m, "");
    return "#version 300 es\nprecision highp float;\nprecision highp int;\n" + out;
}

export function createPuppyCadHost({ canvas, webgpu, onTitle, onProjectSaved, onResize, shouldIgnoreKey, onLog, onEvent, onContextLost, lowMemory = false }) {
    const encoder = new TextEncoder();
    const decoder = new TextDecoder();

    const gl = webgpu ? null : canvas.getContext("webgl2", {
        antialias: !lowMemory,
        alpha: false,
        depth: true,
        stencil: false,
        preserveDrawingBuffer: true,
    });
    if (!webgpu && !gl) {
        throw new Error("WebGL2 or WebGPU is required to run PuppyCAD in the browser");
    }

    let instance = null;
    let memory = null;
    let allocFn = null;

    const u8 = () => new Uint8Array(memory.buffer);
    const dv = () => new DataView(memory.buffer);

    function alloc(bytes) {
        const ptr = allocFn(BigInt(Math.max(1, bytes)));
        if (ptr < 0n) throw new Error("WASM out of memory allocating " + bytes + " bytes");
        return ptr;
    }

    function readCString(ptr) {
        if (!ptr) return "";
        const buf = u8();
        let end = Number(ptr);
        while (end < buf.length && buf[end] !== 0) end++;
        return decoder.decode(buf.subarray(Number(ptr), end));
    }

    function writeCString(ptr, text) {
        const bytes = encoder.encode(text);
        const buf = u8();
        buf.set(bytes, Number(ptr));
        buf[Number(ptr) + bytes.length] = 0;
        return bytes.length;
    }

    function allocCString(text) {
        const bytes = encoder.encode(text);
        const ptr = alloc(bytes.length + 1);
        const buf = u8();
        buf.set(bytes, Number(ptr));
        buf[Number(ptr) + bytes.length] = 0;
        return ptr;
    }

    function readU32(ptr) { return dv().getUint32(Number(ptr), true); }
    function readI32(ptr) { return dv().getInt32(Number(ptr), true); }
    function readU64(ptr) { return dv().getBigUint64(Number(ptr), true); }
    function readI64(ptr) { return dv().getBigInt64(Number(ptr), true); }
    function writeU8(ptr, v) { dv().setUint8(Number(ptr), Number(v) & 0xff); }
    function writeU16(ptr, v) { dv().setUint16(Number(ptr), Number(v) & 0xffff, true); }
    function writeU32(ptr, v) { dv().setUint32(Number(ptr), Number(v) >>> 0, true); }
    function writeI32(ptr, v) { dv().setInt32(Number(ptr), Number(v) | 0, true); }
    function writeI64(ptr, v) { dv().setBigInt64(Number(ptr), BigInt(v), true); }

    // --- Virtual POSIX Filesystem ---
    const files = new Map();
    const openFds = new Map();
    let nextFd = 3;
    const jitThunks = new Set();

    const vfs = {
        writeFile(path, data) {
            const bytes = data instanceof Uint8Array ? new Uint8Array(data) : encoder.encode(String(data));
            files.set(path, { data: bytes, mtimeMs: Date.now() });
        },
        readFile(path) {
            const f = files.get(path);
            return f ? new Uint8Array(f.data) : null;
        },
        hasFile(path) { return files.has(path); },
        deleteFile(path) { files.delete(path); },
        listFiles() { return Array.from(files.keys()); },
    };

    function writeStat(statPtr, size, mtimeMs) {
        const base = Number(statPtr);
        u8().fill(0, base, base + 144);
        writeU32(base + 24, 0o100644);
        writeI64(base + 48, BigInt(size));
        writeI64(base + 88, BigInt(Math.floor(mtimeMs / 1000)));
        return 0n;
    }

    function sysOpen(pathPtr, flags) {
        const path = readCString(pathPtr);
        const f = Number(flags);
        const O_CREAT = 0x40;
        const O_EXCL = 0x80;
        const O_TRUNC = 0x200;
        const O_APPEND = 0x400;
        const accMode = f & 3;
        let entry = files.get(path);
        if (!entry) {
            if ((f & O_CREAT) === 0) return -2n;
            entry = { data: new Uint8Array(0), mtimeMs: Date.now() };
            files.set(path, entry);
        } else {
            if ((f & O_CREAT) && (f & O_EXCL)) return -17n;
            if ((f & O_TRUNC) && accMode !== 0) {
                entry.data = new Uint8Array(0);
                entry.mtimeMs = Date.now();
            }
        }
        const fd = nextFd++;
        openFds.set(fd, {
            path,
            pos: (f & O_APPEND) ? entry.data.length : 0,
            flags: f,
        });
        return BigInt(fd);
    }

    function sysRead(fdNum, bufPtr, count) {
        const h = openFds.get(fdNum);
        if (!h) return -9n;
        const entry = files.get(h.path);
        if (!entry) return -2n;
        const avail = Math.max(0, entry.data.length - h.pos);
        const n = Math.min(avail, Number(count));
        if (n > 0) {
            u8().set(entry.data.subarray(h.pos, h.pos + n), Number(bufPtr));
            h.pos += n;
        }
        return BigInt(n);
    }

    function sysWrite(fdNum, bufPtr, count) {
        const n = Number(count);
        if (fdNum === 1 || fdNum === 2) {
            const text = decoder.decode(u8().subarray(Number(bufPtr), Number(bufPtr) + n));
            if (onLog) onLog(fdNum, text);
            else if (fdNum === 2) console.warn("[PuppyCAD]", text.trimEnd());
            else console.log("[PuppyCAD]", text.trimEnd());
            return BigInt(n);
        }
        const h = openFds.get(fdNum);
        if (!h) return -9n;
        const entry = files.get(h.path);
        if (!entry) return -2n;
        const end = h.pos + n;
        if (end > entry.data.length) {
            const grown = new Uint8Array(end);
            grown.set(entry.data);
            entry.data = grown;
        }
        entry.data.set(u8().subarray(Number(bufPtr), Number(bufPtr) + n), h.pos);
        h.pos = end;
        entry.mtimeMs = Date.now();
        return BigInt(n);
    }

    function sysRename(oldPath, newPath, noreplace) {
        const entry = files.get(oldPath);
        if (!entry) return -2n;
        if (noreplace && files.has(newPath)) return -17n;
        files.set(newPath, { data: new Uint8Array(entry.data), mtimeMs: Date.now() });
        files.delete(oldPath);
        for (const h of openFds.values()) {
            if (h.path === oldPath) h.path = newPath;
        }
        if (onProjectSaved && !newPath.includes(".tmp-")) {
            onProjectSaved(newPath, new Uint8Array(files.get(newPath).data));
        }
        return 0n;
    }

    function syscall(nr, a1, a2, a3, a4, a5, a6) {
        switch (Number(nr)) {
            case 0: return sysRead(Number(a1), a2, a3);
            case 1: return sysWrite(Number(a1), a2, a3);
            case 2: return sysOpen(a1, a2);
            case 3: openFds.delete(Number(a1)); return 0n;
            case 4:
            case 6: {
                const entry = files.get(readCString(a1));
                return entry ? writeStat(a2, entry.data.length, entry.mtimeMs) : -2n;
            }
            case 5: {
                const h = openFds.get(Number(a1));
                const entry = h && files.get(h.path);
                return entry ? writeStat(a2, entry.data.length, entry.mtimeMs) : -9n;
            }
            case 10: { // mprotect: record JIT thunk pages (PROT_EXEC = 4)
                if ((a3 & 4n) !== 0n) jitThunks.add(a1);
                return 0n;
            }
            case 11: return 0n; // munmap
            case 35: return 0n; // nanosleep
            case 39: return 1000n; // getpid
            case 77: { // ftruncate
                const h = openFds.get(Number(a1));
                if (!h) return -9n;
                const entry = files.get(h.path);
                if (!entry) return -2n;
                const sz = Number(a2);
                const next = new Uint8Array(sz);
                next.set(entry.data.subarray(0, Math.min(sz, entry.data.length)));
                entry.data = next;
                return 0n;
            }
            case 82: return sysRename(readCString(a1), readCString(a2), false);
            case 83: return 0n; // mkdir
            case 87: { // unlink
                const p = readCString(a1);
                return files.delete(p) ? 0n : -2n;
            }
            case 90: return 0n; // chmod
            case 91: return 0n; // fchmod
            case 228: { // clock_gettime
                const ms = performance.timeOrigin + performance.now();
                const sec = Math.floor(ms / 1000);
                const nsec = Math.floor((ms - sec * 1000) * 1000000);
                writeI64(a2, BigInt(sec));
                writeI64(a2 + 8n, BigInt(nsec));
                return 0n;
            }
            case 316: { // renameat2
                return sysRename(readCString(a2), readCString(a4), (a5 & 1n) !== 0n);
            }
            default: return -38n; // ENOSYS
        }
    }

    // --- SDL2 Window, Input, Cursor, Clipboard State ---
    const eventQueue = [];
    let pointerX = 0;
    let pointerY = 0;
    let mouseButtonsMask = 0;
    let modState = 0;
    let lastErrorStrPtr = 0n;
    let clipboardTextPtr = 0n;
    let clipboardText = "";
    let canvasFocused = true;

    function updateCanvasPixelSize() {
        const cw = Math.max(1, Math.round(canvas.clientWidth));
        const ch = Math.max(1, Math.round(canvas.clientHeight));
        // The embed can run inside another page on a high-DPI phone. Bound
        // both the scale and the backing store, including on orientation change.
        const ratio = window.devicePixelRatio || 1;
        const dpr = lowMemory ? Math.min(ratio, 1.5, Math.sqrt(800000 / (cw * ch))) : ratio;
        const pw = Math.max(1, Math.round(cw * dpr));
        const ph = Math.max(1, Math.round(ch * dpr));
        if (canvas.width !== pw || canvas.height !== ph) {
            canvas.width = pw;
            canvas.height = ph;
            return true;
        }
        return false;
    }

    function updateModifiers(e) {
        let m = 0;
        if (e.shiftKey) m |= 1;
        if (e.ctrlKey) m |= 64;
        if (e.altKey) m |= 256;
        if (e.metaKey) m |= 1024;
        modState = m;
    }

    function domButtonToSDL(btn) {
        if (btn === 0) return 1; // SDL_BUTTON_LEFT
        if (btn === 1) return 2; // SDL_BUTTON_MIDDLE
        if (btn === 2) return 3; // SDL_BUTTON_RIGHT
        return btn + 1;
    }

    function domButtonBit(sdlBtn) {
        return 1 << (sdlBtn - 1);
    }

    function canvasCoords(e) {
        const rect = canvas.getBoundingClientRect();
        return {
            x: Math.round(e.clientX - rect.left),
            y: Math.round(e.clientY - rect.top),
        };
    }

    function enqueueEvent(ev) {
        if (eventQueue.length > 512) eventQueue.shift();
        eventQueue.push(ev);
        if (onEvent) onEvent();
    }

    const activeTouches = new Map();
    let pendingTouch = false;
    let pinchLastDist = 0;
    let pinchWheelAccum = 0;
    let touchPanActive = false;

    function twoTouchMetrics() {
        const pts = Array.from(activeTouches.values());
        const a = pts[0], b = pts[1];
        const mx = Math.round((a.x + b.x) / 2);
        const my = Math.round((a.y + b.y) / 2);
        const dist = Math.hypot(b.x - a.x, b.y - a.y);
        return { mx, my, dist };
    }

    const onContextMenu = (e) => { e.preventDefault(); };
    const onPointerDown = (e) => {
        canvas.focus({ preventScroll: true });
        canvasFocused = true;
        updateModifiers(e);
        const { x, y } = canvasCoords(e);
        if (e.pointerType === "touch") {
            try { canvas.setPointerCapture(e.pointerId); } catch {}
            activeTouches.set(e.pointerId, { x, y });
            if (activeTouches.size === 1) {
                if (x !== pointerX || y !== pointerY) {
                    enqueueEvent({ kind: 1024, state: mouseButtonsMask, x, y, dx: x - pointerX, dy: y - pointerY });
                }
                // A second finger can still turn this into a pinch. Sending
                // down/up now would select whatever lies under the first one.
                pendingTouch = true;
                pointerX = x; pointerY = y;
                return;
            }
            if (activeTouches.size === 2) {
                pendingTouch = false;
                if (mouseButtonsMask & 1) {
                    mouseButtonsMask &= ~1;
                    enqueueEvent({ kind: 1026, button: 1, x: pointerX, y: pointerY });
                }
                const { mx, my, dist } = twoTouchMetrics();
                pinchLastDist = dist;
                pinchWheelAccum = 0;
                touchPanActive = true;
                pointerX = mx; pointerY = my;
                mouseButtonsMask |= 2;
                enqueueEvent({ kind: 1025, button: 2, x: mx, y: my });
                return;
            }
            return;
        }
        const btn = domButtonToSDL(e.button);
        if (x !== pointerX || y !== pointerY) {
            enqueueEvent({ kind: 1024, state: mouseButtonsMask, x, y, dx: x - pointerX, dy: y - pointerY });
        }
        mouseButtonsMask |= domButtonBit(btn);
        pointerX = x; pointerY = y;
        try { canvas.setPointerCapture(e.pointerId); } catch {}
        enqueueEvent({ kind: 1025, button: btn, x, y });
    };
    const onPointerMove = (e) => {
        updateModifiers(e);
        const { x, y } = canvasCoords(e);
        if (e.pointerType === "touch" && activeTouches.has(e.pointerId)) {
            activeTouches.set(e.pointerId, { x, y });
            if (activeTouches.size >= 2 && touchPanActive) {
                const { mx, my, dist } = twoTouchMetrics();
                const dx = mx - pointerX;
                const dy = my - pointerY;
                pointerX = mx; pointerY = my;
                if (dx !== 0 || dy !== 0) {
                    enqueueEvent({ kind: 1024, state: 2, x: mx, y: my, dx, dy });
                }
                pinchWheelAccum += dist - pinchLastDist;
                pinchLastDist = dist;
                while (pinchWheelAccum >= 18) {
                    pinchWheelAccum -= 18;
                    enqueueEvent({ kind: 1027, dx: 0, dy: 1 });
                }
                while (pinchWheelAccum <= -18) {
                    pinchWheelAccum += 18;
                    enqueueEvent({ kind: 1027, dx: 0, dy: -1 });
                }
                return;
            }
            if (activeTouches.size === 1) {
                const dx = x - pointerX;
                const dy = y - pointerY;
                if (pendingTouch) {
                    if (Math.abs(dx) + Math.abs(dy) < 4) return;
                    pendingTouch = false;
                    mouseButtonsMask |= 1;
                    enqueueEvent({ kind: 1025, button: 1, x: pointerX, y: pointerY });
                }
                pointerX = x; pointerY = y;
                enqueueEvent({ kind: 1024, state: mouseButtonsMask, x, y, dx, dy });
                return;
            }
            return;
        }
        const dx = x - pointerX;
        const dy = y - pointerY;
        pointerX = x; pointerY = y;
        enqueueEvent({ kind: 1024, state: mouseButtonsMask, x, y, dx, dy });
    };
    const onPointerUp = (e) => {
        updateModifiers(e);
        const { x, y } = canvasCoords(e);
        if (e.pointerType === "touch") {
            try { canvas.releasePointerCapture(e.pointerId); } catch {}
            activeTouches.delete(e.pointerId);
            if (pendingTouch) {
                pendingTouch = false;
                if (e.type === "pointercancel") return;
                mouseButtonsMask |= 1;
                enqueueEvent({ kind: 1025, button: 1, x: pointerX, y: pointerY });
            }
            if (touchPanActive && activeTouches.size < 2) {
                touchPanActive = false;
                pinchLastDist = 0;
                pinchWheelAccum = 0;
                if (mouseButtonsMask & 2) {
                    mouseButtonsMask &= ~2;
                    enqueueEvent({ kind: 1026, button: 2, x: pointerX, y: pointerY });
                }
                return;
            }
            if (activeTouches.size === 0 && (mouseButtonsMask & 1)) {
                mouseButtonsMask &= ~1;
                pointerX = x; pointerY = y;
                enqueueEvent({ kind: 1026, button: 1, x, y });
                return;
            }
            return;
        }
        const btn = domButtonToSDL(e.button);
        mouseButtonsMask &= ~domButtonBit(btn);
        pointerX = x; pointerY = y;
        try { canvas.releasePointerCapture(e.pointerId); } catch {}
        enqueueEvent({ kind: 1026, button: btn, x, y });
    };
    const onWheel = (e) => {
        e.preventDefault();
        updateModifiers(e);
        const dy = e.deltaY < 0 ? 1 : (e.deltaY > 0 ? -1 : 0);
        const dx = e.deltaX < 0 ? -1 : (e.deltaX > 0 ? 1 : 0);
        if (dx !== 0 || dy !== 0) {
            enqueueEvent({ kind: 1027, dx, dy });
        }
    };
    const onKeyDown = (e) => {
        if (shouldIgnoreKey && shouldIgnoreKey(e)) return;
        const active = document.activeElement;
        if (active && (active.tagName === "INPUT" || active.tagName === "TEXTAREA" || active.tagName === "SELECT")) {
            return;
        }
        updateModifiers(e);
        const scancode = HID_SCANCODES[e.code] || 0;
        if (scancode) {
            if (e.ctrlKey || e.key === "Tab" || e.key === "Escape" || e.key.startsWith("Arrow")) {
                e.preventDefault();
            }
            enqueueEvent({ kind: 768, scancode, repeat: e.repeat ? 1 : 0, mod: modState });
        }
        if (e.key && e.key.length === 1 && !e.ctrlKey && !e.metaKey && !e.altKey) {
            enqueueEvent({ kind: 771, text: e.key });
        }
    };
    const onKeyUp = (e) => {
        if (shouldIgnoreKey && shouldIgnoreKey(e)) return;
        updateModifiers(e);
        const scancode = HID_SCANCODES[e.code] || 0;
        if (scancode) {
            enqueueEvent({ kind: 769, scancode, repeat: 0, mod: modState });
        }
    };
    const onBlur = () => {
        canvasFocused = false;
        pendingTouch = false;
        touchPanActive = false;
        activeTouches.clear();
        mouseButtonsMask = 0;
        modState = 0;
        enqueueEvent({ kind: 512, action: 13 });
    };
    const onFocus = () => {
        canvasFocused = true;
        enqueueEvent({ kind: 512, action: 12 });
    };

    const handleResize = () => {
        if (updateCanvasPixelSize()) {
            enqueueEvent({ kind: 512, action: 5 });
            enqueueEvent({ kind: 512, action: 3 });
            if (onResize) onResize();
        }
    };

    const onContextLostHandler = (e) => {
        e.preventDefault();
        if (onContextLost) onContextLost(e);
    };

    const resizeObserver = new ResizeObserver(handleResize);

    function attachListeners() {
        canvas.addEventListener("contextmenu", onContextMenu);
        canvas.addEventListener("pointerdown", onPointerDown);
        canvas.addEventListener("pointermove", onPointerMove);
        canvas.addEventListener("pointerup", onPointerUp);
        canvas.addEventListener("pointercancel", onPointerUp);
        canvas.addEventListener("wheel", onWheel, { passive: false });
        canvas.addEventListener("blur", onBlur);
        canvas.addEventListener("focus", onFocus);
        canvas.addEventListener("webglcontextlost", onContextLostHandler);
        window.addEventListener("keydown", onKeyDown);
        window.addEventListener("keyup", onKeyUp);
        window.addEventListener("resize", handleResize);
        resizeObserver.observe(canvas);
        updateCanvasPixelSize();
    }

    function detachListeners() {
        canvas.removeEventListener("contextmenu", onContextMenu);
        canvas.removeEventListener("pointerdown", onPointerDown);
        canvas.removeEventListener("pointermove", onPointerMove);
        canvas.removeEventListener("pointerup", onPointerUp);
        canvas.removeEventListener("pointercancel", onPointerUp);
        canvas.removeEventListener("wheel", onWheel);
        canvas.removeEventListener("blur", onBlur);
        canvas.removeEventListener("focus", onFocus);
        canvas.removeEventListener("webglcontextlost", onContextLostHandler);
        window.removeEventListener("keydown", onKeyDown);
        window.removeEventListener("keyup", onKeyUp);
        window.removeEventListener("resize", handleResize);
        resizeObserver.disconnect();
    }

    // --- WebGL2 Object & FFI Table ---
    const glObjects = new Map();
    const boundBuf = new Map();
    const bufSizes = new Map();
    let boundVao = 0;
    let nextGlId = 1;
    function wrapGlObj(obj) {
        if (!obj) return 0;
        const id = nextGlId++;
        glObjects.set(id, obj);
        return id;
    }
    function getGlObj(id) { return id ? glObjects.get(Number(id)) || null : null; }

    function glDeleteList(count, ptr, deleter) {
        const n = Number(count);
        for (let i = 0; i < n; i++) {
            const id = readU32(ptr + BigInt(i * 4));
            const obj = glObjects.get(id);
            if (obj) {
                deleter(obj);
                glObjects.delete(id);
                bufSizes.delete(id);
                for (const [t, b] of boundBuf) { if (b === id) boundBuf.delete(t); }
                if (boundVao === id) boundVao = 0;
            }
        }
        return 0n;
    }

    const glProcs = {
        glCreateShader: (type) => BigInt(wrapGlObj(gl.createShader(Number(type)))),
        glShaderSource: (shaderId, count, stringPtrArr, lengthPtr) => {
            const shader = getGlObj(shaderId);
            if (!shader) return 0n;
            let src = "";
            for (let i = 0; i < Number(count); i++) {
                const strPtr = readU64(stringPtrArr + BigInt(i * 8));
                src += readCString(strPtr);
            }
            gl.shaderSource(shader, translateShaderToES300(src));
            return 0n;
        },
        glCompileShader: (shaderId) => {
            const shader = getGlObj(shaderId);
            if (shader) gl.compileShader(shader);
            return 0n;
        },
        glGetShaderiv: (shaderId, pname, paramsPtr) => {
            const shader = getGlObj(shaderId);
            const p = Number(pname);
            if (!shader) { writeI32(paramsPtr, 0); return 0n; }
            if (p === 0x8b81) { // GL_COMPILE_STATUS
                writeI32(paramsPtr, gl.getShaderParameter(shader, gl.COMPILE_STATUS) ? 1 : 0);
            } else if (p === 0x8b84) { // GL_INFO_LOG_LENGTH
                const log = gl.getShaderInfoLog(shader) || "";
                writeI32(paramsPtr, log.length + 1);
            } else {
                writeI32(paramsPtr, 0);
            }
            return 0n;
        },
        glGetShaderInfoLog: (shaderId, maxLen, lenPtr, logPtr) => {
            const shader = getGlObj(shaderId);
            const log = shader ? (gl.getShaderInfoLog(shader) || "") : "";
            const bytes = encoder.encode(log).subarray(0, Math.max(0, Number(maxLen) - 1));
            u8().set(bytes, Number(logPtr));
            writeU8(logPtr + BigInt(bytes.length), 0);
            if (lenPtr) writeI32(lenPtr, bytes.length);
            if (log) console.error("[WebGL2 Shader]", log);
            return 0n;
        },
        glDeleteShader: (shaderId) => {
            const shader = getGlObj(shaderId);
            if (shader) { gl.deleteShader(shader); glObjects.delete(Number(shaderId)); }
            return 0n;
        },
        glCreateProgram: () => BigInt(wrapGlObj(gl.createProgram())),
        glAttachShader: (progId, shaderId) => {
            const p = getGlObj(progId), s = getGlObj(shaderId);
            if (p && s) gl.attachShader(p, s);
            return 0n;
        },
        glLinkProgram: (progId) => {
            const p = getGlObj(progId);
            if (p) gl.linkProgram(p);
            return 0n;
        },
        glGetProgramiv: (progId, pname, paramsPtr) => {
            const p = getGlObj(progId);
            const pn = Number(pname);
            if (!p) { writeI32(paramsPtr, 0); return 0n; }
            if (pn === 0x8b82) {
                writeI32(paramsPtr, gl.getProgramParameter(p, gl.LINK_STATUS) ? 1 : 0);
            } else if (pn === 0x8b84) {
                const log = gl.getProgramInfoLog(p) || "";
                writeI32(paramsPtr, log.length + 1);
            } else {
                writeI32(paramsPtr, 0);
            }
            return 0n;
        },
        glGetProgramInfoLog: (progId, maxLen, lenPtr, logPtr) => {
            const p = getGlObj(progId);
            const log = p ? (gl.getProgramInfoLog(p) || "") : "";
            const bytes = encoder.encode(log).subarray(0, Math.max(0, Number(maxLen) - 1));
            u8().set(bytes, Number(logPtr));
            writeU8(logPtr + BigInt(bytes.length), 0);
            if (lenPtr) writeI32(lenPtr, bytes.length);
            if (log) console.error("[WebGL2 Program]", log);
            return 0n;
        },
        glDeleteProgram: (progId) => {
            const p = getGlObj(progId);
            if (p) { gl.deleteProgram(p); glObjects.delete(Number(progId)); }
            return 0n;
        },
        glUseProgram: (progId) => { gl.useProgram(getGlObj(progId)); return 0n; },
        glGenBuffers: (count, ptr) => {
            for (let i = 0; i < Number(count); i++) writeU32(ptr + BigInt(i * 4), wrapGlObj(gl.createBuffer()));
            return 0n;
        },
        glDeleteBuffers: (count, ptr) => glDeleteList(count, ptr, (b) => gl.deleteBuffer(b)),
        glBindBuffer: (target, bufId) => {
            const t = Number(target), id = Number(bufId);
            if (boundBuf.get(t) === id) return 0n;
            boundBuf.set(t, id);
            gl.bindBuffer(t, getGlObj(id));
            return 0n;
        },
        glBindBufferBase: (target, index, bufId) => {
            gl.bindBufferBase(Number(target), Number(index), getGlObj(bufId));
            return 0n;
        },
        glBufferData: (target, size, dataPtr, usage) => {
            const t = Number(target), sz = Number(size);
            const curId = boundBuf.get(t) || 0;
            if (dataPtr && (t === 0x8a11 || (lowMemory && t === 0x8892)) && curId && bufSizes.get(curId) === sz) {
                gl.bufferSubData(t, 0, u8().subarray(Number(dataPtr), Number(dataPtr) + sz));
                return 0n;
            }
            if (dataPtr) {
                gl.bufferData(t, u8().subarray(Number(dataPtr), Number(dataPtr) + sz), Number(usage));
            } else {
                gl.bufferData(t, sz, Number(usage));
            }
            if (curId) bufSizes.set(curId, sz);
            return 0n;
        },
        glGenVertexArrays: (count, ptr) => {
            for (let i = 0; i < Number(count); i++) writeU32(ptr + BigInt(i * 4), wrapGlObj(gl.createVertexArray()));
            return 0n;
        },
        glDeleteVertexArrays: (count, ptr) => glDeleteList(count, ptr, (v) => gl.deleteVertexArray(v)),
        glBindVertexArray: (vaoId) => {
            const id = Number(vaoId);
            if (boundVao === id) return 0n;
            boundVao = id;
            gl.bindVertexArray(getGlObj(id));
            return 0n;
        },
        glEnableVertexAttribArray: (idx) => { gl.enableVertexAttribArray(Number(idx)); return 0n; },
        glVertexAttribPointer: (idx, size, type, normalized, stride, offset) => {
            gl.vertexAttribPointer(Number(idx), Number(size), Number(type), normalized !== 0n, Number(stride), Number(offset));
            return 0n;
        },
        glVertexAttribIPointer: (idx, size, type, stride, offset) => {
            gl.vertexAttribIPointer(Number(idx), Number(size), Number(type), Number(stride), Number(offset));
            return 0n;
        },
        glGenTextures: (count, ptr) => {
            for (let i = 0; i < Number(count); i++) writeU32(ptr + BigInt(i * 4), wrapGlObj(gl.createTexture()));
            return 0n;
        },
        glDeleteTextures: (count, ptr) => glDeleteList(count, ptr, (t) => gl.deleteTexture(t)),
        glBindTexture: (target, texId) => { gl.bindTexture(Number(target), getGlObj(texId)); return 0n; },
        glActiveTexture: (tex) => { gl.activeTexture(Number(tex)); return 0n; },
        glTexImage2D: (target, level, internalFmt, w, h, border, fmt, type, pixelsPtr) => {
            const width = Number(w), height = Number(h);
            let data = null;
            if (pixelsPtr) {
                const bpp = Number(fmt) === 0x1908 ? 4 : (Number(fmt) === 0x1907 ? 3 : 1);
                data = u8().subarray(Number(pixelsPtr), Number(pixelsPtr) + width * height * bpp);
            }
            gl.texImage2D(Number(target), Number(level), Number(internalFmt), width, height, Number(border), Number(fmt), Number(type), data);
            return 0n;
        },
        glTexSubImage2D: (target, level, xoff, yoff, w, h, fmt, type, pixelsPtr) => {
            const width = Number(w), height = Number(h);
            const bpp = Number(fmt) === 0x1908 ? 4 : (Number(fmt) === 0x1907 ? 3 : 1);
            const data = pixelsPtr ? u8().subarray(Number(pixelsPtr), Number(pixelsPtr) + width * height * bpp) : null;
            gl.texSubImage2D(Number(target), Number(level), Number(xoff), Number(yoff), width, height, Number(fmt), Number(type), data);
            return 0n;
        },
        glTexParameteri: (target, pname, param) => { gl.texParameteri(Number(target), Number(pname), Number(param)); return 0n; },
        glGenerateMipmap: (target) => { gl.generateMipmap(Number(target)); return 0n; },
        glPixelStorei: (pname, param) => { gl.pixelStorei(Number(pname), Number(param)); return 0n; },
        glGenFramebuffers: (count, ptr) => {
            for (let i = 0; i < Number(count); i++) writeU32(ptr + BigInt(i * 4), wrapGlObj(gl.createFramebuffer()));
            return 0n;
        },
        glDeleteFramebuffers: (count, ptr) => glDeleteList(count, ptr, (f) => gl.deleteFramebuffer(f)),
        glBindFramebuffer: (target, fboId) => { gl.bindFramebuffer(Number(target), getGlObj(fboId)); return 0n; },
        glFramebufferTexture2D: (target, attachment, texTarget, texId, level) => {
            gl.framebufferTexture2D(Number(target), Number(attachment), Number(texTarget), getGlObj(texId), Number(level));
            return 0n;
        },
        glCheckFramebufferStatus: (target) => BigInt(gl.checkFramebufferStatus(Number(target))),
        glDrawBuffer: (buf) => {
            if (Number(buf) === 0) gl.drawBuffers([gl.NONE]);
            else if (Number(buf) >= 0x8ce0) gl.drawBuffers([Number(buf)]);
            return 0n;
        },
        glReadBuffer: (buf) => { gl.readBuffer(Number(buf)); return 0n; },
        glGetUniformLocation: (progId, namePtr) => {
            const p = getGlObj(progId);
            if (!p) return -1n;
            const loc = gl.getUniformLocation(p, readCString(namePtr));
            return loc ? BigInt(wrapGlObj(loc)) : -1n;
        },
        glGetUniformBlockIndex: (progId, namePtr) => {
            const p = getGlObj(progId);
            return p ? BigInt(gl.getUniformBlockIndex(p, readCString(namePtr))) : 0xffffffffn;
        },
        glGetActiveUniformBlockiv: (progId, idx, pname, paramsPtr) => {
            const p = getGlObj(progId);
            if (!p) return 0n;
            const val = gl.getActiveUniformBlockParameter(p, Number(idx), Number(pname));
            writeI32(paramsPtr, typeof val === "number" ? val : 0);
            return 0n;
        },
        glUniformBlockBinding: (progId, idx, binding) => {
            const p = getGlObj(progId);
            if (p) gl.uniformBlockBinding(p, Number(idx), Number(binding));
            return 0n;
        },
        glUniform1i: (locId, v0) => { const loc = getGlObj(locId); if (loc) gl.uniform1i(loc, Number(v0)); return 0n; },
        glUniform2i: (locId, v0, v1) => { const loc = getGlObj(locId); if (loc) gl.uniform2i(loc, Number(v0), Number(v1)); return 0n; },
        glUniform2fv: (locId, count, valPtr) => {
            const loc = getGlObj(locId);
            if (loc) gl.uniform2fv(loc, new Float32Array(memory.buffer, Number(valPtr), Number(count) * 2));
            return 0n;
        },
        glUniform3fv: (locId, count, valPtr) => {
            const loc = getGlObj(locId);
            if (loc) gl.uniform3fv(loc, new Float32Array(memory.buffer, Number(valPtr), Number(count) * 3));
            return 0n;
        },
        glUniformMatrix4fv: (locId, count, transpose, valPtr) => {
            const loc = getGlObj(locId);
            if (loc) gl.uniformMatrix4fv(loc, transpose !== 0n, new Float32Array(memory.buffer, Number(valPtr), Number(count) * 16));
            return 0n;
        },
        glViewport: (x, y, w, h) => { gl.viewport(Number(x), Number(y), Number(w), Number(h)); return 0n; },
        glClear: (mask) => { gl.clear(Number(mask)); return 0n; },
        glClearBufferfv: (buffer, drawbuffer, valPtr) => {
            const vals = new Float32Array(memory.buffer, Number(valPtr), 4);
            gl.clearBufferfv(Number(buffer), Number(drawbuffer), vals);
            return 0n;
        },
        glEnable: (cap) => {
            const c = Number(cap);
            if (c !== 0x8642 && c !== 0x809d) gl.enable(c);
            return 0n;
        },
        glDisable: (cap) => {
            const c = Number(cap);
            if (c !== 0x8642 && c !== 0x809d) gl.disable(c);
            return 0n;
        },
        glDepthFunc: (func) => { gl.depthFunc(Number(func)); return 0n; },
        glDepthMask: (flag) => { gl.depthMask(flag !== 0n); return 0n; },
        glBlendFunc: (sfactor, dfactor) => { gl.blendFunc(Number(sfactor), Number(dfactor)); return 0n; },
        glFrontFace: (mode) => { gl.frontFace(Number(mode)); return 0n; },
        glDrawArrays: (mode, first, count) => { gl.drawArrays(Number(mode), Number(first), Number(count)); return 0n; },
        glFinish: () => { gl.finish(); return 0n; },
        glGetError: () => BigInt(gl.getError()),
        glGetIntegerv: (pname, ptr) => {
            const val = gl.getParameter(Number(pname));
            writeI32(ptr, typeof val === "number" ? val : 0);
            return 0n;
        },
        glReadPixels: (x, y, w, h, fmt, type, pixelsPtr) => {
            const width = Number(w), height = Number(h);
            const out = u8().subarray(Number(pixelsPtr), Number(pixelsPtr) + width * height * 4);
            gl.readPixels(Number(x), Number(y), width, height, Number(fmt), Number(type), out);
            return 0n;
        },
    };

    // --- Canvas2D FreeType / HarfBuzz / Fontconfig Shim ---
    const glyphCanvas = document.createElement("canvas");
    glyphCanvas.width = 256;
    glyphCanvas.height = 256;
    const glyphCtx = glyphCanvas.getContext("2d", { willReadFrequently: true });
    const glyphCache = new Map();
    const fcPatterns = new Map();
    const ftFaces = new Map();
    let lastLoadedFace = null;
    const hbFonts = new Map();
    const hbBuffers = new Map();
    let nextFontHandle = 1;

    // Reusable WASM scratch buffers for text shaping & glyph rasterization.
    let sharedSlotPtr = 0n;
    let sharedBitmapBufPtr = 0n;
    let sharedBitmapBufCap = 0;
    let sharedHbInfoPtr = 0n;
    let sharedHbPosPtr = 0n;
    let sharedHbCap = 0;

    function cssFont(family, pixels, style) {
        const weight = (style & 1) ? "bold " : "";
        const italic = (style & 2) ? "italic " : "";
        const fam = family.includes("mono")
            ? "ui-monospace, 'DejaVu Sans Mono', monospace"
            : "system-ui, -apple-system, 'Segoe UI', 'DejaVu Sans', sans-serif";
        return `${italic}${weight}${pixels}px ${fam}`;
    }

    function rasterizeGlyph(faceObj, codepoint) {
        const key = `${faceObj.family}|${faceObj.pixels}|${faceObj.style}|${codepoint}`;
        let cached = glyphCache.get(key);
        if (!cached) {
            const ch = String.fromCodePoint(codepoint > 0 ? codepoint : 32);
            glyphCtx.font = cssFont(faceObj.family, faceObj.pixels, faceObj.style);
            glyphCtx.textBaseline = "alphabetic";
            glyphCtx.textAlign = "left";
            const m = glyphCtx.measureText(ch);
            const adv = Math.max(0, Math.round(m.width * 64));
            const ascent = Math.ceil(m.actualBoundingBoxAscent || faceObj.ascent);
            const descent = Math.ceil(m.actualBoundingBoxDescent || faceObj.descent);
            const cw = Math.min(256, Math.max(32, Math.ceil(m.width) + 24));
            const chPx = Math.min(256, Math.max(32, ascent + descent + 16));
            glyphCtx.clearRect(0, 0, cw, chPx);
            const drawX = 8;
            const drawY = ascent + 6;
            glyphCtx.fillStyle = "#ffffff";
            glyphCtx.fillText(ch, drawX, drawY);
            const img = glyphCtx.getImageData(0, 0, cw, chPx).data;
            let minX = cw, minY = chPx, maxX = -1, maxY = -1;
            for (let y = 0; y < chPx; y++) {
                for (let x = 0; x < cw; x++) {
                    if (img[(y * cw + x) * 4 + 3] > 0) {
                        if (x < minX) minX = x;
                        if (y < minY) minY = y;
                        if (x > maxX) maxX = x;
                        if (y > maxY) maxY = y;
                    }
                }
            }
            if (maxX < minX) {
                cached = { rows: 0, cols: 0, left: 0, top: 0, adv, alpha: new Uint8Array(0) };
            } else {
                const cols = maxX - minX + 1;
                const rows = maxY - minY + 1;
                const alpha = new Uint8Array(rows * cols);
                for (let y = 0; y < rows; y++) {
                    for (let x = 0; x < cols; x++) {
                        alpha[y * cols + x] = img[((minY + y) * cw + (minX + x)) * 4 + 3];
                    }
                }
                cached = {
                    rows,
                    cols,
                    left: minX - drawX,
                    top: drawY - minY,
                    adv,
                    alpha,
                };
            }
            glyphCache.set(key, cached);
        }
        return cached;
    }

    const fontProcs = {
        FcNameParse: (namePtr) => {
            const id = nextFontHandle++;
            fcPatterns.set(id, { family: readCString(namePtr), style: 0, filePtr: 0n });
            return BigInt(id);
        },
        FcPatternAddInteger: (patId, objPtr, val) => {
            const p = fcPatterns.get(Number(patId));
            if (p) {
                const k = readCString(objPtr);
                if (k === "weight" && Number(val) >= 180) p.style |= 1;
                if (k === "slant" && Number(val) > 0) p.style |= 2;
            }
            return 1n;
        },
        FcCharSetCreate: () => 1n,
        FcCharSetAddChar: () => 1n,
        FcPatternAddCharSet: () => 1n,
        FcCharSetDestroy: () => 0n,
        FcConfigSubstitute: () => 1n,
        FcDefaultSubstitute: () => 0n,
        FcFontMatch: (_cfg, patId, _resPtr) => {
            const src = fcPatterns.get(Number(patId));
            const id = nextFontHandle++;
            fcPatterns.set(id, {
                family: src ? src.family : "sans-serif",
                style: src ? src.style : 0,
                filePtr: allocCString(`web-font:${src ? src.family : "sans-serif"}:${src ? src.style : 0}`),
            });
            return BigInt(id);
        },
        FcPatternGetString: (patId, _objPtr, _n, outPtr) => {
            const p = fcPatterns.get(Number(patId));
            if (!p) return 1n;
            writeI64(outPtr, p.filePtr);
            return 0n;
        },
        FcPatternGetInteger: (_patId, _objPtr, _n, outPtr) => {
            writeI32(outPtr, 0);
            return 0n;
        },
        FcPatternDestroy: (patId) => { fcPatterns.delete(Number(patId)); return 0n; },

        FT_Init_FreeType: (outLibPtr) => {
            writeI64(outLibPtr, 1n);
            return 0n;
        },
        FT_Done_FreeType: () => 0n,
        FT_New_Face: (_lib, pathPtr, _idx, outFacePtr) => {
            const spec = readCString(pathPtr);
            const parts = spec.split(":");
            const family = parts[1] || spec || "sans-serif";
            const style = Number(parts[2] || 0);
            const facePtr = alloc(256);
            const sizePtr = alloc(128);
            if (!sharedSlotPtr) sharedSlotPtr = alloc(256);
            u8().fill(0, Number(facePtr), Number(facePtr) + 256);
            u8().fill(0, Number(sizePtr), Number(sizePtr) + 128);
            writeI64(facePtr + 152n, sharedSlotPtr);
            writeI64(facePtr + 160n, sizePtr);
            ftFaces.set(Number(facePtr), {
                facePtr,
                sizePtr,
                family,
                style,
                pixels: 15,
                ascent: 12,
                descent: 3,
            });
            writeI64(outFacePtr, facePtr);
            return 0n;
        },
        FT_Done_Face: (facePtr) => { ftFaces.delete(Number(facePtr)); return 0n; },
        FT_Set_Pixel_Sizes: (facePtr, _w, h) => {
            const face = ftFaces.get(Number(facePtr));
            if (!face) return 1n;
            const px = Math.max(1, Number(h));
            face.pixels = px;
            face.ascent = Math.ceil(px * 0.82);
            face.descent = Math.max(1, Math.ceil(px * 0.22));
            const height = face.ascent + face.descent;
            const metrics = face.sizePtr + 24n;
            writeU16(metrics + 2n, px);
            writeI64(metrics + 24n, BigInt(face.ascent * 64));
            writeI64(metrics + 32n, BigInt(-face.descent * 64));
            writeI64(metrics + 40n, BigInt(height * 64));
            return 0n;
        },
        FT_Select_Size: () => 0n,
        FT_Get_Char_Index: (_facePtr, cp) => cp || 1n,
        FT_Load_Glyph: (facePtr, glyphIndex, _flags) => {
            const face = ftFaces.get(Number(facePtr));
            if (!face) return 1n;
            face.lastGlyph = Number(glyphIndex);
            lastLoadedFace = face;
            return 0n;
        },
        FT_Render_Glyph: (slotPtr, _mode) => {
            const activeFace = lastLoadedFace;
            if (!activeFace) return 0n;
            const g = rasterizeGlyph(activeFace, activeFace.lastGlyph);
            const needed = Math.max(1, g.alpha.length);
            if (needed > sharedBitmapBufCap) {
                sharedBitmapBufCap = Math.max(4096, needed);
                sharedBitmapBufPtr = alloc(sharedBitmapBufCap);
            }
            if (g.alpha.length > 0) {
                u8().set(g.alpha, Number(sharedBitmapBufPtr));
            }
            const bmp = slotPtr + 152n;
            writeU32(bmp + 0n, g.rows);
            writeU32(bmp + 4n, g.cols);
            writeI32(bmp + 8n, g.cols);
            writeI64(bmp + 16n, sharedBitmapBufPtr);
            writeU8(bmp + 26n, 2); // FT_PIXEL_MODE_GRAY
            writeI32(slotPtr + 192n, g.left);
            writeI32(slotPtr + 196n, g.top);
            return 0n;
        },

        hb_ft_font_create_referenced: (facePtr) => {
            const id = nextFontHandle++;
            hbFonts.set(id, ftFaces.get(Number(facePtr)));
            return BigInt(id);
        },
        hb_font_destroy: (id) => { hbFonts.delete(Number(id)); return 0n; },
        hb_ft_font_set_load_flags: () => 0n,
        hb_buffer_create: () => {
            const id = nextFontHandle++;
            hbBuffers.set(id, { text: "", codepoints: [], clusters: [], direction: 4 });
            return BigInt(id);
        },
        hb_buffer_destroy: (id) => { hbBuffers.delete(Number(id)); return 0n; },
        hb_buffer_add_utf8: (bufId, textPtr, textLen, itemOffset, itemLen) => {
            const buf = hbBuffers.get(Number(bufId));
            if (!buf) return 0n;
            const n = Number(textLen);
            const raw = u8().subarray(Number(textPtr), Number(textPtr) + n);
            const off = Number(itemOffset);
            const len = Number(itemLen) < 0 ? n - off : Number(itemLen);
            const slice = raw.subarray(off, off + len);
            const text = decoder.decode(slice);
            buf.text = text;
            buf.codepoints = [];
            buf.clusters = [];
            let byteOffset = 0;
            for (const ch of text) {
                buf.codepoints.push(ch.codePointAt(0));
                buf.clusters.push(byteOffset);
                byteOffset += encoder.encode(ch).length;
            }
            return 0n;
        },
        hb_buffer_guess_segment_properties: () => 0n,
        hb_buffer_set_direction: (bufId, dir) => {
            const buf = hbBuffers.get(Number(bufId));
            if (buf) buf.direction = Number(dir);
            return 0n;
        },
        hb_shape: (fontId, bufId) => {
            const face = hbFonts.get(Number(fontId));
            const buf = hbBuffers.get(Number(bufId));
            if (!face || !buf) return 0n;
            const count = buf.codepoints.length;
            if (count > sharedHbCap) {
                sharedHbCap = Math.max(256, count * 2);
                sharedHbInfoPtr = alloc(sharedHbCap * 20);
                sharedHbPosPtr = alloc(sharedHbCap * 20);
            }
            for (let i = 0; i < count; i++) {
                const cp = buf.codepoints[i];
                const g = rasterizeGlyph(face, cp);
                const infoBase = sharedHbInfoPtr + BigInt(i * 20);
                writeU32(infoBase + 0n, cp);
                writeU32(infoBase + 8n, buf.clusters[i]);
                const posBase = sharedHbPosPtr + BigInt(i * 20);
                writeI32(posBase + 0n, g.adv);
                writeI32(posBase + 4n, 0);
                writeI32(posBase + 8n, 0);
                writeI32(posBase + 12n, 0);
            }
            return 0n;
        },
        hb_buffer_get_length: (bufId) => {
            const buf = hbBuffers.get(Number(bufId));
            return BigInt(buf ? buf.codepoints.length : 0);
        },
        hb_buffer_get_glyph_infos: () => sharedHbInfoPtr,
        hb_buffer_get_glyph_positions: () => sharedHbPosPtr,
        hb_buffer_get_direction: (bufId) => {
            const buf = hbBuffers.get(Number(bufId));
            return BigInt(buf ? buf.direction : 4);
        },
        hb_unicode_funcs_get_default: () => 1n,
        hb_unicode_script: () => 0x5a79797an,
        hb_font_get_glyph_h_advance: (fontId, cp) => {
            const face = hbFonts.get(Number(fontId));
            if (!face) return 0n;
            return BigInt(rasterizeGlyph(face, Number(cp)).adv);
        },
        hb_ot_layout_get_ligature_carets: () => 0n,
    };

    // --- SDL2 FFI Table ---
    const sdlProcs = {
        SDL_GetVersion: (verPtr) => {
            writeU8(verPtr, 2);
            writeU8(verPtr + 1n, 30);
            writeU8(verPtr + 2n, 0);
            return 0n;
        },
        SDL_InitSubSystem: () => 0n,
        SDL_QuitSubSystem: () => 0n,
        SDL_GetError: () => {
            if (!lastErrorStrPtr) lastErrorStrPtr = allocCString("");
            return lastErrorStrPtr;
        },
        SDL_GL_ResetAttributes: () => 0n,
        SDL_GL_SetAttribute: () => 0n,
        SDL_GL_SetSwapInterval: () => 0n,
        SDL_CreateWindow: (titlePtr) => {
            updateCanvasPixelSize();
            if (onTitle && titlePtr) onTitle(readCString(titlePtr));
            return 1n;
        },
        SDL_DestroyWindow: () => 0n,
        SDL_GetWindowID: () => 1n,
        SDL_GetWindowFlags: () => canvasFocused ? 512n : 0n,
        SDL_SetWindowTitle: (_win, titlePtr) => {
            if (onTitle && titlePtr) onTitle(readCString(titlePtr));
            return 0n;
        },
        SDL_SetWindowSize: (_win, w, h) => {
            canvas.style.width = `${Number(w)}px`;
            canvas.style.height = `${Number(h)}px`;
            updateCanvasPixelSize();
            return 0n;
        },
        SDL_GetWindowSize: (_win, wPtr, hPtr) => {
            const w = Math.max(1, Math.round(canvas.clientWidth));
            const h = Math.max(1, Math.round(canvas.clientHeight));
            if (wPtr) writeI32(wPtr, w);
            if (hPtr) writeI32(hPtr, h);
            return 0n;
        },
        SDL_GL_GetDrawableSize: (_win, wPtr, hPtr) => {
            if (!webgpu) updateCanvasPixelSize();
            if (wPtr) writeI32(wPtr, canvas.width);
            if (hPtr) writeI32(hPtr, canvas.height);
            return 0n;
        },
        SDL_GetWindowSizeInPixels: (_win, wPtr, hPtr) => {
            if (!webgpu) updateCanvasPixelSize();
            if (wPtr) writeI32(wPtr, canvas.width);
            if (hPtr) writeI32(hPtr, canvas.height);
            return 0n;
        },
        SDL_ShowWindow: () => 0n,
        SDL_HideWindow: () => 0n,
        SDL_MaximizeWindow: () => 0n,
        SDL_MinimizeWindow: () => 0n,
        SDL_RestoreWindow: () => 0n,
        SDL_SetWindowFullscreen: () => 0n,
        SDL_SetWindowGrab: () => 0n,
        SDL_CaptureMouse: () => 0n,
        SDL_SetRelativeMouseMode: () => 0n,
        SDL_GL_CreateContext: () => 1n,
        SDL_GL_MakeCurrent: () => 0n,
        SDL_GL_DeleteContext: () => 0n,
        SDL_GL_SwapWindow: () => 0n,
        SDL_GL_GetProcAddress: (namePtr) => {
            const name = readCString(namePtr);
            return registerSymbol(name, glProcs[name]);
        },
        SDL_GetTicks64: () => BigInt(Math.floor(performance.now())),
        SDL_GetModState: () => BigInt(modState),
        SDL_Delay: () => 0n,
        SDL_WaitEventTimeout: () => eventQueue.length > 0 ? 1n : 0n,
        SDL_PumpEvents: () => 0n,
        SDL_StartTextInput: () => 0n,
        SDL_StopTextInput: () => 0n,
        SDL_SetTextInputRect: () => 0n,
        SDL_CreateSystemCursor: (id) => id + 1n,
        SDL_GetDefaultCursor: () => 1n,
        SDL_SetCursor: (cur) => {
            const c = Number(cur) - 1;
            canvas.style.cursor = c === 7 ? "ew-resize" : (c === 8 ? "ns-resize" : "default");
            return 0n;
        },
        SDL_FreeCursor: () => 0n,
        SDL_SetClipboardText: (ptr) => {
            clipboardText = readCString(ptr);
            if (navigator.clipboard && navigator.clipboard.writeText) {
                navigator.clipboard.writeText(clipboardText).catch(() => {});
            }
            return 0n;
        },
        SDL_GetClipboardText: () => {
            clipboardTextPtr = allocCString(clipboardText);
            return clipboardTextPtr;
        },
        SDL_free: () => 0n,
        SDL_GetCurrentVideoDriver: () => allocCString("web"),
        SDL_GetNumVideoDrivers: () => 1n,
        SDL_GetVideoDriver: () => allocCString("web"),
        SDL_PollEvent: (rawPtr) => {
            if (eventQueue.length === 0) return 0n;
            const ev = eventQueue.shift();
            u8().fill(0, Number(rawPtr), Number(rawPtr) + 64);
            writeU32(rawPtr, ev.kind);
            writeU32(rawPtr + 8n, 1); // windowID = 1
            if (ev.kind === 512) {
                writeU8(rawPtr + 12n, ev.action);
            } else if (ev.kind === 768 || ev.kind === 769) {
                writeU8(rawPtr + 13n, ev.repeat || 0);
                writeI32(rawPtr + 16n, ev.scancode);
                writeU16(rawPtr + 24n, ev.mod || 0);
            } else if (ev.kind === 771) {
                const bytes = encoder.encode(ev.text || "").subarray(0, 31);
                u8().set(bytes, Number(rawPtr) + 12);
                writeU8(rawPtr + 12n + BigInt(bytes.length), 0);
            } else if (ev.kind === 1024) {
                writeU32(rawPtr + 16n, ev.state);
                writeI32(rawPtr + 20n, ev.x);
                writeI32(rawPtr + 24n, ev.y);
                writeI32(rawPtr + 28n, ev.dx);
                writeI32(rawPtr + 32n, ev.dy);
            } else if (ev.kind === 1025 || ev.kind === 1026) {
                writeU8(rawPtr + 16n, ev.button);
                writeI32(rawPtr + 20n, ev.x);
                writeI32(rawPtr + 24n, ev.y);
            } else if (ev.kind === 1027) {
                writeI32(rawPtr + 16n, ev.dx);
                writeI32(rawPtr + 20n, ev.dy);
                writeU32(rawPtr + 24n, 0);
            }
            return 1n;
        },
    };

    const libcProcs = {
        getenv: () => 0n,
        dlclose: () => 0n,
    };

    const wgpu = webgpu ? createWebGpuBackend({
        canvas,
        device: webgpu.device,
        context: webgpu.context,
        format: webgpu.format,
        getU8: u8,
        getDv: dv,
        readCString,
    }) : null;

    // The engine borrows this canvas. The editor continues to own input,
    // precise picking and the depth-tested tools drawn after the model.
    const viewports = new Map();
    function engine_viewport(op, packet, capacity) {
        try {
            if (op === 0n) {
                const scene = createEngineViewport(canvas, instance.exports, Number(capacity), {gl, webgpu});
                viewports.set(packet, scene);
                return BigInt(scene.capabilities);
            }
            const scene = viewports.get(packet);
            if (!scene) return 0n;
            if (op === 1n) {
                const depth = scene.draw(packet);
                if (wgpu) wgpu.useSceneDepth(depth);
                return 1n;
            }
            if (op === 2n) {
                viewports.delete(packet);
                scene.close();
                return 1n;
            }
        } catch (error) {
            console.error("[PuppyCAD viewport]", error);
        } finally {
            if (gl) {
                boundVao = -1;
                boundBuf.clear();
                gl.activeTexture(gl.TEXTURE0);
            }
        }
        return 0n;
    }

    // --- FFI Dispatch Registry ---
    const libraries = new Map([
        [1, { name: "libc.so.6", procs: libcProcs }],
        [2, { name: "libSDL2-2.0.so.0", procs: sdlProcs }],
        [3, { name: "libfreetype.so.6", procs: fontProcs }],
        [4, { name: "libharfbuzz.so.0", procs: fontProcs }],
        [5, { name: "libfontconfig.so.1", procs: fontProcs }],
        [7, { name: "libflexscript-viewport.so", procs: {engine_viewport} }],
    ]);
    if (wgpu) {
        libraries.set(6, { name: "libwebgpu.so", procs: wgpu.procs });
    }
    const symbols = new Map();
    const symbolNames = new Map();
    let nextSymId = 1000n;

    function registerSymbol(name, fn) {
        if (!fn) {
            if (!registerSymbol.warned.has(name)) {
                registerSymbol.warned.add(name);
                console.warn("[PuppyCAD Web] Unimplemented FFI symbol:", name);
            }
            return 0n;
        }
        for (const [id, existingName] of symbolNames.entries()) {
            if (existingName === name) return id;
        }
        const id = nextSymId++;
        symbols.set(id, fn);
        symbolNames.set(id, name);
        return id;
    }
    registerSymbol.warned = new Set();

    function ffi_open(namePtr) {
        const name = readCString(namePtr);
        for (const [id, lib] of libraries.entries()) {
            if (lib.name === name) return BigInt(id);
        }
        return 0n;
    }

    function ffi_symbol(libHandle, namePtr) {
        const lib = libraries.get(Number(libHandle));
        const name = readCString(namePtr);
        if (!lib) return 0n;
        return registerSymbol(name, lib.procs[name]);
    }

    function dispatchSymbol(fnId, args) {
        const fn = symbols.get(fnId);
        if (!fn) return 0n;
        const res = fn(...args);
        return typeof res === "bigint" ? res : BigInt(res || 0);
    }

    function ffi_call(fn, a, b, c, d, e, f) {
        if (jitThunks.has(fn)) {
            // ffi_words_call descriptor: [function, arg0..arg11]
            const targetFn = readU64(a);
            const args = [];
            for (let i = 0; i < 12; i++) {
                args.push(readU64(a + BigInt((i + 1) * 8)));
            }
            return dispatchSymbol(targetFn, args);
        }
        return dispatchSymbol(fn, [a, b, c, d, e, f]);
    }

    const imports = {
        flex: {
            syscall,
            ffi_open,
            ffi_symbol,
            ffi_call,
            ffi_call_i32: (fn, a, b, c, d, e, f) => BigInt(BigInt.asIntN(32, ffi_call(fn, a, b, c, d, e, f))),
            ffi_call_u32: (fn, a, b, c, d, e, f) => BigInt(BigInt.asUintN(32, ffi_call(fn, a, b, c, d, e, f))),
            read_word: (addr) => readU64(addr),
            write_word: (addr, val) => { writeI64(addr, val); return val; },
        },
    };

    return {
        imports,
        vfs,
        gl,
        backend: webgpu ? "webgpu" : "webgl2",
        attachInstance(wasmInstance) {
            instance = wasmInstance;
            memory = instance.exports.memory;
            allocFn = instance.exports.__flex_alloc;
            attachListeners();
        },
        detach: detachListeners,
        allocCString,
        readCString,
        enqueueResize() {
            if (updateCanvasPixelSize()) {
                enqueueEvent({ kind: 512, action: 5 });
            }
        },
        get hasQueuedEvents() { return eventQueue.length > 0; },
        get isPointerDown() { return mouseButtonsMask !== 0 || activeTouches.size > 0; },
    };
}
