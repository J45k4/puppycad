import { createPuppyCadHost } from "./puppycad-host.js";
import {
    listLocalProjects,
    getLocalProject,
    putLocalProject,
    deleteLocalProject,
    checkServerHealth,
    listServerProjects,
    getServerProject,
    putServerProject,
    deleteServerProject,
} from "./storage.js";

const canvas = document.getElementById("puppycad-canvas");
const btnWebMenu = document.getElementById("btn-web-menu");
const webMenuPopover = document.getElementById("web-menu-popover");
const currentProjectLabel = document.getElementById("current-project-label");
const btnModeBrowser = document.getElementById("btn-mode-browser");
const btnModeServer = document.getElementById("btn-mode-server");
const serverDot = document.getElementById("server-dot");
const serverDotMenu = document.getElementById("server-dot-menu");
const projectSelect = document.getElementById("project-select");
const btnNew = document.getElementById("btn-new");
const btnSync = document.getElementById("btn-sync");
const fileImport = document.getElementById("file-import");
const btnDownload = document.getElementById("btn-download");
const btnDelete = document.getElementById("btn-delete");
const btnGfxWebGpu = document.getElementById("btn-gfx-webgpu");
const btnGfxWebGl2 = document.getElementById("btn-gfx-webgl2");
const chkCapStudio = document.getElementById("chk-cap-studio");
const chkCapGrid = document.getElementById("chk-cap-grid");
const chkCapPlanes = document.getElementById("chk-cap-planes");
const chkCapDims = document.getElementById("chk-cap-dims");
const btnCapturePng = document.getElementById("btn-capture-png");
const btnRecordWebm = document.getElementById("btn-record-webm");

const urlParams = new URLSearchParams(window.location.search);
const requestedBackend = (urlParams.get("backend") || "").toLowerCase(); // "webgpu" | "webgl2" | ""
let webgpuContext = null;
let activeBackendName = "webgl2";

async function initGraphicsBackend() {
    if (requestedBackend !== "webgl2" && navigator.gpu) {
        try {
            const adapter = await navigator.gpu.requestAdapter();
            if (adapter) {
                const device = await adapter.requestDevice();
                device.addEventListener("uncapturederror", (ev) => {
                    console.error("[WebGPU uncapturederror]", ev.error && ev.error.message ? ev.error.message : ev.error);
                });
                const context = canvas.getContext("webgpu");
                if (context) {
                    const format = navigator.gpu.getPreferredCanvasFormat();
                    context.configure({
                        device,
                        format,
                        alphaMode: "opaque",
                    });
                    webgpuContext = { device, context, format };
                    activeBackendName = "webgpu";
                }
            }
        } catch (err) {
            console.warn("[PuppyCAD Web] WebGPU init failed, falling back to WebGL2:", err);
        }
    }
    if (!webgpuContext && requestedBackend === "webgpu") {
        throw new Error("WebGPU requested (?backend=webgpu) but unavailable in this browser");
    }
    document.documentElement.dataset.backend = activeBackendName;
    if (btnGfxWebGpu && btnGfxWebGl2) {
        btnGfxWebGpu.classList.toggle("active", activeBackendName === "webgpu");
        btnGfxWebGl2.classList.toggle("active", activeBackendName === "webgl2");
        btnGfxWebGpu.disabled = !navigator.gpu;
        btnGfxWebGpu.addEventListener("click", () => {
            const u = new URL(window.location.href);
            u.searchParams.set("backend", "webgpu");
            window.location.href = u.toString();
        });
        btnGfxWebGl2.addEventListener("click", () => {
            const u = new URL(window.location.href);
            u.searchParams.set("backend", "webgl2");
            window.location.href = u.toString();
        });
    }
}

let wasmModulePromise = null;
let activeHost = null;
let activeExports = null;
let rafId = 0;

let storageMode = "browser"; // "browser" | "server"
let serverOnline = false;
let projects = [];
let currentProjectId = null;
let currentProjectName = "Untitled.pcad";

function setStatus(text) {
    document.title = text || "PuppyCAD";
    document.documentElement.dataset.status = text || "";
}

function setMenuOpen(open) {
    webMenuPopover.hidden = !open;
    btnWebMenu.setAttribute("aria-expanded", open ? "true" : "false");
}

btnWebMenu.addEventListener("click", (e) => {
    e.stopPropagation();
    setMenuOpen(webMenuPopover.hidden);
});

document.addEventListener("click", (e) => {
    if (!webMenuPopover.hidden && !webMenuPopover.contains(e.target) && e.target !== btnWebMenu) {
        setMenuOpen(false);
    }
});

document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && !webMenuPopover.hidden) {
        setMenuOpen(false);
    }
});

function slugify(name) {
    const s = String(name || "untitled")
        .replace(/\.pcad(\.json)?$/i, "")
        .replace(/\.json$/i, "")
        .replace(/[^a-zA-Z0-9._-]+/g, "-")
        .replace(/^-+|-+$/g, "");
    return (s || "untitled").slice(0, 64);
}

function getWasmModule() {
    if (!wasmModulePromise) {
        if (WebAssembly.compileStreaming) {
            wasmModulePromise = WebAssembly.compileStreaming(fetch("puppycad.wasm"))
                .catch(async () => {
                    const res = await fetch("puppycad.wasm");
                    return WebAssembly.compile(await res.arrayBuffer());
                });
        } else {
            wasmModulePromise = fetch("puppycad.wasm")
                .then((r) => r.arrayBuffer())
                .then((b) => WebAssembly.compile(b));
        }
    }
    return wasmModulePromise;
}

async function persistBytes(mode, id, name, bytes) {
    if (mode === "server") {
        await putServerProject(id, name, bytes);
        setStatus(`Saved "${name}" to Server FlexDB`);
    } else {
        await putLocalProject({ id, name, data: bytes });
        setStatus(`Saved "${name}" to Browser IndexedDB`);
    }
}

async function exportCurrentBytes() {
    if (!activeExports || !activeHost) return null;
    const outPath = "/export.pcad";
    const ok = activeExports.puppy_web_export(activeHost.allocCString(outPath));
    if (!ok) return null;
    return activeHost.vfs.readFile(outPath);
}

async function refreshServerStatus() {
    const health = await checkServerHealth();
    serverOnline = Boolean(health && health.ok);
    serverDot.className = `status-dot ${serverOnline ? "online" : "offline"}`;
    if (serverDotMenu) serverDotMenu.className = `status-dot ${serverOnline ? "online" : "offline"}`;
    btnModeServer.disabled = !serverOnline;
    btnSync.disabled = !serverOnline;
    btnSync.textContent = storageMode === "browser" ? "Sync → FlexDB" : "Copy → Browser";
    return serverOnline;
}

async function refreshProjectList(selectId = currentProjectId) {
    if (storageMode === "server" && serverOnline) {
        projects = await listServerProjects();
    } else {
        projects = await listLocalProjects();
    }
    projectSelect.innerHTML = "";
    for (const p of projects) {
        const opt = document.createElement("option");
        opt.value = p.id;
        opt.textContent = p.name || p.id;
        if (p.id === selectId) opt.selected = true;
        projectSelect.appendChild(opt);
    }
    if (projects.length === 0) {
        const opt = document.createElement("option");
        opt.value = "";
        opt.textContent = "(No saved projects)";
        projectSelect.appendChild(opt);
    }
    btnDelete.disabled = projects.length === 0;
}

async function openProjectInWasm(id, name, bytes) {
    if (rafId) {
        cancelAnimationFrame(rafId);
        rafId = 0;
    }
    if (activeExports && activeHost) {
        try { activeExports.puppy_web_close(); } catch {}
        activeHost.detach();
    }

    currentProjectId = id;
    currentProjectName = name;
    if (currentProjectLabel) currentProjectLabel.textContent = name;
    btnWebMenu.title = `${name} (${storageMode === "server" ? "Server FlexDB" : "Browser IndexedDB"})`;

    const host = createPuppyCadHost({
        canvas,
        webgpu: webgpuContext,
        onTitle: (title) => {
            if (title) setStatus(title);
        },
        onProjectSaved: async (_path, savedBytes) => {
            try {
                await persistBytes(storageMode, currentProjectId, currentProjectName, savedBytes);
                await refreshProjectList(currentProjectId);
            } catch (err) {
                console.error(err);
                setStatus(err.message);
            }
        },
    });

    if (bytes && bytes.byteLength > 0) {
        host.vfs.writeFile("/project.pcad", bytes);
    }

    const mod = await getWasmModule();
    const instance = await WebAssembly.instantiate(mod, host.imports);
    host.attachInstance(instance);
    activeHost = host;
    activeExports = instance.exports;

    const ok = activeExports.puppy_web_open(host.allocCString("/project.pcad"));
    if (!ok) {
        const err = host.readCString(activeExports.puppy_web_last_error());
        setStatus(`Open failed: ${err || "unknown error"}`);
        return;
    }

    // If this was a newly created project, persist its initial state immediately.
    if (!bytes || bytes.byteLength === 0) {
        const initialBytes = await exportCurrentBytes();
        if (initialBytes) {
            await persistBytes(storageMode, currentProjectId, currentProjectName, initialBytes);
            await refreshProjectList(currentProjectId);
        }
    }

    const tick = () => {
        if (!activeExports) return;
        const running = activeExports.puppy_web_step();
        if (running !== 0n) {
            rafId = requestAnimationFrame(tick);
        }
    };
    rafId = requestAnimationFrame(tick);
}

async function loadFromActiveStorage(id) {
    if (!id) return;
    if (storageMode === "server") {
        const rec = await getServerProject(id);
        await openProjectInWasm(rec.id, rec.name, rec.data);
    } else {
        const rec = await getLocalProject(id);
        if (rec) {
            await openProjectInWasm(rec.id, rec.name, rec.data);
        }
    }
}

async function switchStorageMode(nextMode) {
    if (nextMode === "server" && !serverOnline) return;
    storageMode = nextMode;
    btnModeBrowser.classList.toggle("active", storageMode === "browser");
    btnModeServer.classList.toggle("active", storageMode === "server");
    btnSync.textContent = storageMode === "browser" ? "Sync → FlexDB" : "Copy → Browser";

    await refreshProjectList();
    if (projects.length > 0) {
        await loadFromActiveStorage(projects[0].id);
    } else {
        await openProjectInWasm("untitled", "Untitled.pcad", null);
    }
}

btnModeBrowser.addEventListener("click", () => switchStorageMode("browser"));
btnModeServer.addEventListener("click", () => switchStorageMode("server"));

projectSelect.addEventListener("change", () => {
    const id = projectSelect.value;
    setMenuOpen(false);
    if (id) loadFromActiveStorage(id);
});

btnNew.addEventListener("click", async () => {
    setMenuOpen(false);
    const raw = window.prompt("New project name:", "NewDesign.pcad");
    if (!raw) return;
    const name = raw.endsWith(".pcad") || raw.endsWith(".json") ? raw : `${raw}.pcad`;
    const id = slugify(name);
    await openProjectInWasm(id, name, null);
});

btnSync.addEventListener("click", async () => {
    if (!serverOnline) return;
    const bytes = await exportCurrentBytes();
    if (!bytes) return;
    const targetMode = storageMode === "browser" ? "server" : "browser";
    await persistBytes(targetMode, currentProjectId, currentProjectName, bytes);
});

fileImport.addEventListener("change", async () => {
    const file = fileImport.files && fileImport.files[0];
    fileImport.value = "";
    if (!file) return;
    const bytes = new Uint8Array(await file.arrayBuffer());
    const id = slugify(file.name);
    await persistBytes(storageMode, id, file.name, bytes);
    await refreshProjectList(id);
    await openProjectInWasm(id, file.name, bytes);
});

btnDownload.addEventListener("click", async () => {
    const bytes = await exportCurrentBytes();
    if (!bytes) return;
    const blob = new Blob([bytes], { type: "application/octet-stream" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = currentProjectName || "design.pcad";
    a.click();
    URL.revokeObjectURL(url);
});

btnDelete.addEventListener("click", async () => {
    if (!currentProjectId) return;
    if (storageMode === "server") {
        await deleteServerProject(currentProjectId);
    } else {
        await deleteLocalProject(currentProjectId);
    }
    await refreshProjectList();
    if (projects.length > 0) {
        await loadFromActiveStorage(projects[0].id);
    } else {
        await openProjectInWasm("untitled", "Untitled.pcad", null);
    }
});

function captureOptsArgs() {
    const studio = chkCapStudio && chkCapStudio.checked ? 1n : 0n;
    const grid = chkCapGrid && chkCapGrid.checked ? 1n : 0n;
    const planes = chkCapPlanes && chkCapPlanes.checked ? 1n : 0n;
    const dims = chkCapDims && chkCapDims.checked ? 1n : 0n;
    return [1n, studio, planes, grid, -1n, dims];
}

function downloadBlob(blob, filename) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    a.click();
    URL.revokeObjectURL(url);
}

if (btnCapturePng) {
    btnCapturePng.addEventListener("click", () => {
        if (!activeExports) return;
        setMenuOpen(false);
        requestAnimationFrame(() => {
            const [clean, studio, planes, grid, sketches, dims] = captureOptsArgs();
            activeExports.puppy_web_set_capture_opts(clean, studio, planes, grid, sketches, dims);
            activeExports.puppy_web_draw_now();
            canvas.toBlob((blob) => {
                activeExports.puppy_web_set_capture_opts(0n, 0n, -1n, 0n, -1n, 0n);
                activeExports.puppy_web_draw_now();
                if (blob) downloadBlob(blob, `${slugify(currentProjectName)}-3d.png`);
            }, "image/png");
        });
    });
}

if (btnRecordWebm) {
    btnRecordWebm.addEventListener("click", () => {
        if (!activeExports || typeof MediaRecorder === "undefined") return;
        setMenuOpen(false);
        if (rafId) { cancelAnimationFrame(rafId); rafId = 0; }
        const stream = canvas.captureStream(30);
        const chunks = [];
        const recorder = new MediaRecorder(stream, { mimeType: "video/webm" });
        recorder.ondataavailable = (ev) => { if (ev.data && ev.data.size > 0) chunks.push(ev.data); };
        recorder.onstop = () => {
            activeExports.puppy_web_set_capture_opts(0n, 0n, -1n, 0n, -1n, 0n);
            activeExports.puppy_web_draw_now();
            const blob = new Blob(chunks, { type: "video/webm" });
            downloadBlob(blob, `${slugify(currentProjectName)}-turntable.webm`);
            const tick = () => {
                if (!activeExports) return;
                if (activeExports.puppy_web_step() !== 0n) rafId = requestAnimationFrame(tick);
            };
            rafId = requestAnimationFrame(tick);
        };
        const [clean, studio, planes, grid, sketches, dims] = captureOptsArgs();
        activeExports.puppy_web_set_capture_opts(clean, studio, planes, grid, sketches, dims);
        recorder.start();
        let frame = 0;
        const totalFrames = 120;
        const stepOrbit = () => {
            if (!activeExports || frame >= totalFrames) {
                recorder.stop();
                return;
            }
            activeExports.puppy_web_orbit_step(3000n, 0n);
            activeExports.puppy_web_draw_now();
            frame++;
            requestAnimationFrame(stepOrbit);
        };
        requestAnimationFrame(stepOrbit);
    });
}

async function bootstrap() {
    try {
        await initGraphicsBackend();
        await refreshServerStatus();
        await refreshProjectList();
        if (projects.length > 0) {
            await loadFromActiveStorage(projects[0].id);
        } else if (serverOnline) {
            const serverList = await listServerProjects();
            if (serverList.length > 0) {
                await switchStorageMode("server");
                return;
            }
            await openProjectInWasm("untitled", "Untitled.pcad", null);
        } else {
            await openProjectInWasm("untitled", "Untitled.pcad", null);
        }
    } catch (err) {
        console.error(err);
        setStatus(`Error: ${err.message}`);
    }
}

bootstrap();
