import { createPuppyCadHost } from "./puppycad-host.js";
import {
    listLocalProjects,
    getLocalProject,
    putLocalProject,
    deleteLocalProject,
    checkServerHealth,
    checkAuthStatus,
    loginWithToken,
    getSharedProject,
    listServerProjects,
    getServerProject,
    putServerProject,
    deleteServerProject,
    getServerProjectMeta,
    updateServerProjectMeta,
    duplicateServerProject,
    putServerThumbnail,
    sendServerPresence,
    openRoomEvents,
    openCatalogEvents,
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

const btnCatalog = document.getElementById("btn-catalog");
const btnLivePill = document.getElementById("btn-live-pill");
const liveDot = document.getElementById("live-dot");
const livePillText = document.getElementById("live-pill-text");
const livePopover = document.getElementById("live-popover");
const btnLiveToggle = document.getElementById("btn-live-toggle");
const inputPeerName = document.getElementById("input-peer-name");
const livePeerCount = document.getElementById("live-peer-count");
const livePeersList = document.getElementById("live-peers-list");
const liveActivityList = document.getElementById("live-activity-list");
const agentMcpCmd = document.getElementById("agent-mcp-cmd");
const btnCopyMcp = document.getElementById("btn-copy-mcp");
const btnCopyShare = document.getElementById("btn-copy-share");
const liveToast = document.getElementById("live-toast");

const catalogOverlay = document.getElementById("catalog-overlay");
const catalogStorageBadge = document.getElementById("catalog-storage-badge");
const catalogCountLabel = document.getElementById("catalog-count-label");
const catalogSearch = document.getElementById("catalog-search");
const catalogSort = document.getElementById("catalog-sort");
const catalogGrid = document.getElementById("catalog-grid");
const btnCatNew = document.getElementById("btn-cat-new");
const catFileImport = document.getElementById("cat-file-import");
const btnCatClose = document.getElementById("btn-cat-close");
const catalogMetaEditor = document.getElementById("catalog-meta-editor");
const catEditName = document.getElementById("cat-edit-name");
const catEditTags = document.getElementById("cat-edit-tags");
const catEditDesc = document.getElementById("cat-edit-desc");
const btnCatMetaSave = document.getElementById("btn-cat-meta-save");
const btnCatMetaCancel = document.getElementById("btn-cat-meta-cancel");

const newProjectOverlay = document.getElementById("new-project-overlay");
const newProjectForm = document.getElementById("new-project-form");
const newProjectName = document.getElementById("new-project-name");
const newProjectDesc = document.getElementById("new-project-desc");
const newProjectTags = document.getElementById("new-project-tags");
const newProjectError = document.getElementById("new-project-error");
const btnNewProjectCancel = document.getElementById("btn-new-project-cancel");
const btnNewProjectClose = document.getElementById("btn-new-project-close");
let newProjectFromCatalog = false;

function getProjectIdFromLocation(loc = window.location) {
    const m = String(loc.pathname || "").match(/^\/project\/([^/]+)\/?$/);
    if (m) {
        try { return decodeURIComponent(m[1]).trim(); } catch { return m[1].trim(); }
    }
    return (new URLSearchParams(loc.search || "").get("project") || "").trim();
}

function buildProjectUrl(id, { live } = {}) {
    const u = new URL(window.location.href);
    u.pathname = id ? `/project/${encodeURIComponent(id)}` : "/";
    u.searchParams.delete("project");
    if (live !== undefined) {
        if (live) u.searchParams.set("live", "1");
        else u.searchParams.delete("live");
    }
    return u;
}

const urlParams = new URLSearchParams(window.location.search);
const requestedBackend = (urlParams.get("backend") || "").toLowerCase(); // "webgpu" | "webgl2" | ""
const requestedProject = getProjectIdFromLocation(window.location);
const requestedLive = urlParams.get("live");
const requestedCatalog = urlParams.get("catalog") === "1";
const requestedUserName = (urlParams.get("name") || "").trim();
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
                        usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC,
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
let activeTickFn = null;

let storageMode = "browser"; // "browser" | "server"
let serverOnline = false;
let projects = [];
let currentProjectId = null;
let currentProjectName = "Untitled.pcad";

const clientId = (typeof crypto !== "undefined" && crypto.randomUUID)
    ? crypto.randomUUID().slice(0, 12)
    : `tab-${Math.random().toString(16).slice(2, 10)}`;
let peerName = requestedUserName || localStorage.getItem("puppycad.peerName") || "Browser";
let multiplayerEnabled = requestedLive !== "0";
let serverRevision = 1;
let lastSyncedDocGen = 0;
let lastSyncPushAt = 0;
let syncPushInFlight = false;
let remotePullInFlight = false;
let roomEventSource = null;
let catalogEventSource = null;
let roomPeers = [];
let roomActivity = [];
let catalogFilter = "all";
let editingMetaId = null;
let toastTimer = 0;
let lastPresenceAt = 0;
let lastThumbUploadId = null;

if (inputPeerName) {
    inputPeerName.value = peerName;
    inputPeerName.addEventListener("change", () => {
        peerName = inputPeerName.value.trim() || "Browser";
        inputPeerName.value = peerName;
        localStorage.setItem("puppycad.peerName", peerName);
        if (multiplayerEnabled && storageMode === "server" && serverOnline && currentProjectId) {
            connectRoomEvents(currentProjectId);
        }
    });
}

function showLiveToast(text) {
    if (!liveToast) return;
    liveToast.textContent = text;
    liveToast.hidden = false;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { liveToast.hidden = true; }, 3500);
}

function relTime(ts) {
    if (!ts) return "";
    const s = Math.max(0, Math.floor((Date.now() - ts) / 1000));
    if (s < 10) return "just now";
    if (s < 60) return `${s}s ago`;
    if (s < 3600) return `${Math.floor(s / 60)}m ago`;
    if (s < 86400) return `${Math.floor(s / 3600)}h ago`;
    return `${Math.floor(s / 86400)}d ago`;
}

function formatBytes(n) {
    if (!n || n < 1024) return `${n || 0} B`;
    if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
    return `${(n / (1024 * 1024)).toFixed(2)} MB`;
}

function escapeHtml(s) {
    return String(s || "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" }[c]));
}

function updateLiveHud() {
    const active = storageMode === "server" && serverOnline && multiplayerEnabled;
    if (btnLivePill) btnLivePill.classList.toggle("live-active", active);
    if (liveDot) liveDot.className = `status-dot ${active ? "online" : "offline"}`;
    if (btnLiveToggle) {
        btnLiveToggle.textContent = multiplayerEnabled ? "Live ON" : "Live OFF";
        btnLiveToggle.classList.toggle("active", multiplayerEnabled);
    }
    const cnt = active ? Math.max(1, roomPeers.length) : 0;
    const agents = active ? roomPeers.filter((p) => p.kind === "agent").length : 0;
    if (livePillText) {
        if (!serverOnline || storageMode !== "server") livePillText.textContent = "Solo";
        else if (!multiplayerEnabled) livePillText.textContent = "Live OFF";
        else if (agents > 0) livePillText.textContent = `Live · ${cnt} (${agents} AI)`;
        else livePillText.textContent = `Live · ${cnt}`;
    }
    if (livePeerCount) livePeerCount.textContent = String(roomPeers.length);
    document.documentElement.dataset.livePeers = String(roomPeers.length);
    document.documentElement.dataset.serverRevision = String(serverRevision);
    if (agentMcpCmd) {
        const slug = currentProjectId || "untitled";
        agentMcpCmd.textContent = `puppycad --mcp --server ${window.location.origin} --project ${slug}`;
    }
    if (livePeersList) {
        livePeersList.innerHTML = roomPeers.length === 0
            ? `<div class="live-item"><span class="live-item-meta">No active peers in room</span></div>`
            : roomPeers.map((p) => `
                <div class="live-item">
                    <span class="live-item-left">
                        <span class="status-dot online" style="background:${escapeHtml(p.color || "#4cd98c")}"></span>
                        <span>${escapeHtml(p.name || "Peer")}</span>
                        <span class="peer-badge ${p.kind === "agent" ? "agent" : ""}">${p.kind === "agent" ? "AI Agent" : "Browser"}</span>
                    </span>
                    <span class="live-item-meta">${escapeHtml(p.action || p.view || "")}</span>
                </div>`).join("");
    }
    if (liveActivityList) {
        liveActivityList.innerHTML = roomActivity.length === 0
            ? `<div class="live-item"><span class="live-item-meta">No live edits yet</span></div>`
            : roomActivity.slice(0, 6).map((a) => `
                <div class="live-item">
                    <span class="live-item-left">
                        <strong>${escapeHtml(a.author || "You")}</strong>
                        <span>${escapeHtml(a.label || "Edited")}</span>
                    </span>
                    <span class="live-item-meta">r${a.revision || 1} · ${relTime(a.updatedAt)}</span>
                </div>`).join("");
    }
}

function disconnectRoomEvents() {
    if (roomEventSource) {
        roomEventSource.close();
        roomEventSource = null;
    }
}

function connectRoomEvents(slug) {
    disconnectRoomEvents();
    if (!multiplayerEnabled || storageMode !== "server" || !serverOnline || !slug) {
        roomPeers = [];
        updateLiveHud();
        return;
    }
    const es = openRoomEvents(slug, { clientId, name: peerName, kind: "browser", color: "#4cd98c" });
    roomEventSource = es;
    es.addEventListener("hello", (ev) => {
        try {
            const d = JSON.parse(ev.data);
            if (d.revision) serverRevision = d.revision;
            if (Array.isArray(d.peers)) roomPeers = d.peers;
            if (Array.isArray(d.activity)) roomActivity = d.activity;
            updateLiveHud();
        } catch {}
    });
    es.addEventListener("presence", (ev) => {
        try {
            const d = JSON.parse(ev.data);
            if (Array.isArray(d.peers)) roomPeers = d.peers;
            updateLiveHud();
        } catch {}
    });
    es.addEventListener("doc_update", async (ev) => {
        try {
            const d = JSON.parse(ev.data);
            if (Array.isArray(d.activity)) roomActivity = d.activity;
            if (d.clientId && d.clientId === clientId) {
                if (d.revision > serverRevision) serverRevision = d.revision;
                updateLiveHud();
                return;
            }
            if (d.revision && d.revision <= serverRevision) {
                updateLiveHud();
                return;
            }
            if (remotePullInFlight || !activeExports || !activeHost) return;
            remotePullInFlight = true;
            try {
                const rec = await getServerProject(slug);
                if (rec && rec.data && rec.data.byteLength > 0) {
                    const isAgent = d.author === "Agent" || (d.clientId && d.clientId.startsWith("agent-")) ? 1n : 0n;
                    const lbl = d.label || rec.lastLabel || "Remote update";
                    let syncedOk = false;
                    try {
                        // Keep incoming bytes separate from user files such as remote.pcad.
                        const incoming = "/.puppycad/remote.pcad";
                        activeHost.vfs.writeFile(incoming, rec.data);
                        syncedOk = Boolean(activeExports.puppy_web_sync_doc(
                            activeHost.allocCString(incoming),
                            isAgent,
                            activeHost.allocCString(lbl)
                        ));
                    } catch (wasmErr) {
                        console.warn("[Live sync] In-place WASM sync hit memory limit, reloading fresh WASM instance:", wasmErr);
                    }
                    if (!syncedOk) {
                        const nextRev = d.revision || rec.revision || serverRevision + 1;
                        remotePullInFlight = false;
                        await openProjectInWasm(rec.id, rec.name, rec.data, { revision: nextRev });
                        showLiveToast(`${d.author || "Collaborator"} · ${lbl} · rev ${nextRev}`);
                        setStatus(`Synced rev ${nextRev} (${d.author || "Remote"}: ${lbl})`);
                        return;
                    }
                    serverRevision = d.revision || rec.revision || serverRevision + 1;
                    lastSyncedDocGen = Number(activeExports.puppy_web_doc_gen());
                    showLiveToast(`${d.author || "Collaborator"} · ${lbl} · rev ${serverRevision}`);
                    setStatus(`Synced rev ${serverRevision} (${d.author || "Remote"}: ${lbl})`);
                }
            } finally {
                remotePullInFlight = false;
                updateLiveHud();
            }
        } catch (err) {
            console.error("[Live sync pull failed]", err && err.stack ? err.stack : err);
        }
    });
}

function setStatus(text) {
    document.title = text || "PuppyCAD";
    document.documentElement.dataset.status = text || "";
}

function setMenuOpen(open) {
    if (open && activeExports && chkCapStudio) {
        chkCapStudio.checked = activeExports.puppy_web_viewport_mode() === 2n;
    }
    webMenuPopover.hidden = !open;
    btnWebMenu.setAttribute("aria-expanded", open ? "true" : "false");
    if (open && livePopover) {
        livePopover.hidden = true;
        btnLivePill.setAttribute("aria-expanded", "false");
    }
}

function setLivePopoverOpen(open) {
    if (!livePopover) return;
    livePopover.hidden = !open;
    btnLivePill.setAttribute("aria-expanded", open ? "true" : "false");
    if (open) setMenuOpen(false);
}

if (btnLivePill) {
    btnLivePill.addEventListener("click", (e) => {
        e.stopPropagation();
        setLivePopoverOpen(livePopover.hidden);
    });
}

if (btnLiveToggle) {
    btnLiveToggle.addEventListener("click", () => {
        multiplayerEnabled = !multiplayerEnabled;
        if (multiplayerEnabled && storageMode === "server" && serverOnline && currentProjectId) {
            connectRoomEvents(currentProjectId);
        } else {
            disconnectRoomEvents();
            roomPeers = [];
        }
        updateLiveHud();
    });
}

if (btnCopyMcp) {
    btnCopyMcp.addEventListener("click", async () => {
        const text = agentMcpCmd ? agentMcpCmd.textContent : "";
        try { await navigator.clipboard.writeText(text); showLiveToast("Copied AI Agent MCP command"); } catch {}
    });
}

if (btnCopyShare) {
    btnCopyShare.addEventListener("click", async () => {
        const u = buildProjectUrl(currentProjectId, { live: true });
        try { await navigator.clipboard.writeText(u.toString()); showLiveToast("Copied Multiplayer Share Link"); } catch {}
    });
}

btnWebMenu.addEventListener("click", (e) => {
    e.stopPropagation();
    setMenuOpen(webMenuPopover.hidden);
});

document.addEventListener("click", (e) => {
    if (!webMenuPopover.hidden && !webMenuPopover.contains(e.target) && e.target !== btnWebMenu) {
        setMenuOpen(false);
    }
    if (livePopover && !livePopover.hidden && !livePopover.contains(e.target) && e.target !== btnLivePill) {
        setLivePopoverOpen(false);
    }
});

document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") {
        if (newProjectOverlay && !newProjectOverlay.hidden) {
            closeNewProjectDialog();
            return;
        }
        if (!webMenuPopover.hidden) setMenuOpen(false);
        if (livePopover && !livePopover.hidden) setLivePopoverOpen(false);
        if (catalogOverlay && !catalogOverlay.hidden) setCatalogOpen(false);
    }
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setCatalogOpen(catalogOverlay ? catalogOverlay.hidden : true);
    }
});

function generateProjectId(len = 10) {
    const letters = "abcdefghijklmnopqrstuvwxyz";
    const chars = "abcdefghijklmnopqrstuvwxyz0123456789";
    const rnd = new Uint32Array(len);
    if (typeof crypto !== "undefined" && crypto.getRandomValues) {
        crypto.getRandomValues(rnd);
    } else {
        for (let i = 0; i < len; i++) rnd[i] = Math.floor(Math.random() * 0xffffffff);
    }
    let out = letters[rnd[0] % letters.length];
    for (let i = 1; i < len; i++) out += chars[rnd[i] % chars.length];
    return out;
}

function slugify(name) {
    const s = String(name || "untitled")
        .replace(/\.pcad(?:\.json|\.ir)?$/i, "")
        .replace(/\.json$/i, "")
        .replace(/[^a-zA-Z0-9._-]+/g, "-")
        .replace(/^-+|-+$/g, "");
    return (s || "untitled").slice(0, 64);
}

function getWasmModule() {
    if (!wasmModulePromise) {
        if (WebAssembly.compileStreaming) {
            wasmModulePromise = WebAssembly.compileStreaming(fetch("/puppycad.wasm"))
                .catch(async () => {
                    const res = await fetch("/puppycad.wasm");
                    return WebAssembly.compile(await res.arrayBuffer());
                });
        } else {
            wasmModulePromise = fetch("/puppycad.wasm")
                .then((r) => r.arrayBuffer())
                .then((b) => WebAssembly.compile(b));
        }
    }
    return wasmModulePromise;
}

async function persistBytes(mode, id, name, bytes, meta = {}) {
    if (readOnlyShare) {
        setStatus("Read-only shared view — changes are not saved to server");
        return;
    }
    if (mode === "server") {
        const res = await putServerProject(id, name, bytes, {
            expectedRevision: meta.expectedRevision || serverRevision || 0,
            author: meta.author || peerName,
            label: meta.label || "Saved",
            clientId,
            domain: meta.domain || "",
            summary: meta.summary || "",
        });
        if (res && res.revision) serverRevision = res.revision;
        updateLiveHud();
        setStatus(`Saved "${name}" to Server FlexDB (rev ${serverRevision})`);
    } else {
        await putLocalProject({ id, name, data: bytes });
        setStatus(`Saved "${name}" to Browser IndexedDB`);
    }
}

async function captureAndUploadThumbnail(id) {
    if (storageMode !== "server" || !serverOnline || !id || !canvas) return;
    try {
        if (activeExports) activeExports.puppy_web_draw_now();
        const off = document.createElement("canvas");
        off.width = 360;
        off.height = 220;
        const ctx = off.getContext("2d");
        if (!ctx) return;
        ctx.drawImage(canvas, 0, 0, off.width, off.height);
        const blob = await new Promise((resolve) => off.toBlob(resolve, "image/png"));
        if (blob && blob.size >= 8) {
            await putServerThumbnail(id, blob);
            lastThumbUploadId = id;
        }
    } catch {}
}

function readWasmMeta() {
    if (!activeExports || !activeHost) return { label: "Edited", summary: "", domain: "3d", view: "3d" };
    return {
        label: activeHost.readCString(activeExports.puppy_web_last_edit_label()) || "Edited",
        summary: activeHost.readCString(activeExports.puppy_web_project_summary()) || "",
        domain: activeHost.readCString(activeExports.puppy_web_project_domain()) || "3d",
        view: activeHost.readCString(activeExports.puppy_web_active_view()) || "3d",
    };
}

async function exportCurrentBytes() {
    if (!activeExports || !activeHost) return null;
    const outPath = "/.puppycad/export.pcad";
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

function selectProject(id, name, opts = {}) {
    currentProjectId = id;
    currentProjectName = name;
    serverRevision = opts.revision || 1;
    lastThumbUploadId = null;
    if (currentProjectLabel) currentProjectLabel.textContent = name;
    btnWebMenu.title = `${name} (${storageMode === "server" ? "Server FlexDB" : "Browser IndexedDB"})`;
    if (storageMode === "server" && id) {
        try {
            const curMatch = String(window.location.pathname || "").match(/^\/project\/([^/]+)\/?$/);
            let curUrlId = "";
            if (curMatch) {
                try { curUrlId = decodeURIComponent(curMatch[1]).trim(); } catch { curUrlId = curMatch[1].trim(); }
            }
            const u = buildProjectUrl(id);
            if (!opts.fromPopState && curUrlId && curUrlId !== id && !opts.replaceUrl) {
                window.history.pushState({ projectId: id }, "", u.toString());
            } else {
                window.history.replaceState({ projectId: id }, "", u.toString());
            }
        } catch {}
    }
}

async function openProjectInWasm(id, name, bytes, opts = {}) {
    if (rafId) {
        cancelAnimationFrame(rafId);
        rafId = 0;
    }
    activeTickFn = null;
    disconnectRoomEvents();
    if (activeExports && activeHost) {
        try { activeExports.puppy_web_close(); } catch {}
        activeHost.detach();
    }

    selectProject(id, name, opts);
    let projectPath = "/" + (name.split("/").pop() || "project.pcad");
    const host = createPuppyCadHost({
        canvas,
        webgpu: webgpuContext,
        onTitle: (title) => {
            if (title) setStatus(title);
        },
        onResize: () => {
            if (activeExports) activeExports.puppy_web_mark_dirty();
        },
        shouldIgnoreKey: () => Boolean(
            (catalogOverlay && !catalogOverlay.hidden) ||
            (newProjectOverlay && !newProjectOverlay.hidden)
        ),
        onProjectSaved: async (target, savedBytes) => {
            // The VFS also renames temporary files for exports. Wait for
            // the editor to finish switching paths before publishing a save.
            await Promise.resolve();
            if (activeHost !== host || target !== host.readCString(activeExports.puppy_web_project_path())) return;
            try {
                const switched = target !== projectPath;
                if (switched) {
                    const copy = host.vfs.hasFile(projectPath);
                    disconnectRoomEvents();
                    selectProject(copy ? generateProjectId() : currentProjectId, target.split("/").pop());
                    projectPath = target;
                }
                const wm = readWasmMeta();
                await persistBytes(storageMode, currentProjectId, currentProjectName, savedBytes, {
                    label: wm.label || "Saved",
                    domain: wm.domain,
                    summary: wm.summary,
                });
                lastSyncedDocGen = activeExports ? Number(activeExports.puppy_web_doc_gen()) : lastSyncedDocGen;
                await refreshProjectList(currentProjectId);
                if (switched) connectRoomEvents(currentProjectId);
                captureAndUploadThumbnail(currentProjectId);
            } catch (err) {
                console.error(err);
                setStatus(err.message);
            }
        },
    });

    if (bytes && bytes.byteLength > 0) {
        host.vfs.writeFile(projectPath, bytes);
    }

    const mod = await getWasmModule();
    const instance = await WebAssembly.instantiate(mod, host.imports);
    host.attachInstance(instance);
    activeHost = host;
    activeExports = instance.exports;

    const ok = activeExports.puppy_web_open(host.allocCString(projectPath));
    if (!ok) {
        const err = host.readCString(activeExports.puppy_web_last_error());
        setStatus(`Open failed: ${err || "unknown error"}`);
        return;
    }

    lastSyncedDocGen = Number(activeExports.puppy_web_doc_gen());
    lastSyncPushAt = performance.now();
    lastPresenceAt = performance.now();

    // If this was a newly created project, persist its initial state immediately.
    if (!bytes || bytes.byteLength === 0) {
        const initialBytes = await exportCurrentBytes();
        if (initialBytes) {
            const wm = readWasmMeta();
            await persistBytes(storageMode, currentProjectId, currentProjectName, initialBytes, {
                label: "Created project",
                domain: wm.domain,
                summary: wm.summary,
            });
            await refreshProjectList(currentProjectId);
        }
    }

    if (storageMode === "server" && serverOnline) {
        if (multiplayerEnabled) connectRoomEvents(id);
        else updateLiveHud();
        setTimeout(() => {
            if (currentProjectId === id && lastThumbUploadId !== id) {
                captureAndUploadThumbnail(id);
            }
        }, 1200);
    } else {
        updateLiveHud();
    }

    const tick = () => {
        if (!activeExports) return;
        const running = activeExports.puppy_web_step();
        const viewport = ["tools", "design", "studio"][Number(activeExports.puppy_web_viewport_mode())];
        if (canvas.dataset.viewport !== viewport) canvas.dataset.viewport = viewport;
        if (storageMode === "server" && serverOnline && multiplayerEnabled) {
            const now = performance.now();
            if (!syncPushInFlight && !remotePullInFlight && now - lastSyncPushAt >= 400) {
                const curGen = Number(activeExports.puppy_web_doc_gen());
                if (curGen !== lastSyncedDocGen) {
                    lastSyncPushAt = now;
                    syncPushInFlight = true;
                    const pushedGen = curGen;
                    exportCurrentBytes().then(async (outBytes) => {
                        if (outBytes && currentProjectId) {
                            const wm = readWasmMeta();
                            await persistBytes("server", currentProjectId, currentProjectName, outBytes, {
                                label: wm.label,
                                domain: wm.domain,
                                summary: wm.summary,
                            });
                            lastSyncedDocGen = pushedGen;
                            captureAndUploadThumbnail(currentProjectId);
                        }
                    }).catch((err) => {
                        console.warn("[Live sync push failed]", err);
                    }).finally(() => {
                        syncPushInFlight = false;
                    });
                }
            }
            if (now - lastPresenceAt >= 12000) {
                lastPresenceAt = now;
                const wm = readWasmMeta();
                sendServerPresence(currentProjectId, {
                    clientId,
                    name: peerName,
                    kind: "browser",
                    color: "#4cd98c",
                    view: wm.view,
                });
            }
        }
        if (running !== 0n) {
            rafId = requestAnimationFrame(tick);
        }
    };
    activeTickFn = tick;
    activeExports.puppy_web_mark_dirty();
    rafId = requestAnimationFrame(tick);
}

async function loadFromActiveStorage(id, opts = {}) {
    if (!id) return;
    if (storageMode === "server") {
        const rec = await getServerProject(id);
        await openProjectInWasm(rec.id, rec.name, rec.data, { ...opts, revision: rec.revision });
    } else {
        const rec = await getLocalProject(id);
        if (rec) {
            await openProjectInWasm(rec.id, rec.name, rec.data, opts);
        }
    }
}

async function switchStorageMode(nextMode, targetProjectId = null) {
    if (nextMode === "server" && !serverOnline) return;
    storageMode = nextMode;
    btnModeBrowser.classList.toggle("active", storageMode === "browser");
    btnModeServer.classList.toggle("active", storageMode === "server");
    btnSync.textContent = storageMode === "browser" ? "Sync → FlexDB" : "Copy → Browser";

    await refreshProjectList(targetProjectId);
    if (targetProjectId && projects.some((p) => p.id === targetProjectId)) {
        await loadFromActiveStorage(targetProjectId);
    } else if (targetProjectId) {
        await openProjectInWasm(targetProjectId, `${targetProjectId}.pcad`, null);
    } else if (projects.length > 0) {
        await loadFromActiveStorage(projects[0].id);
    } else {
        await openProjectInWasm(generateProjectId(), "Untitled.pcad", null);
    }
}

btnModeBrowser.addEventListener("click", () => switchStorageMode("browser"));
btnModeServer.addEventListener("click", () => switchStorageMode("server"));

projectSelect.addEventListener("change", () => {
    const id = projectSelect.value;
    setMenuOpen(false);
    if (id) loadFromActiveStorage(id);
});

function closeNewProjectDialog() {
    if (newProjectOverlay) newProjectOverlay.hidden = true;
    if (newProjectError) {
        newProjectError.textContent = "";
        newProjectError.hidden = true;
    }
}

function openNewProjectDialog({ fromCatalog = false } = {}) {
    newProjectFromCatalog = fromCatalog;
    setMenuOpen(false);
    setLivePopoverOpen(false);
    if (!newProjectOverlay) return;
    if (newProjectName) newProjectName.value = "NewDesign.pcad";
    if (newProjectDesc) newProjectDesc.value = "";
    if (newProjectTags) newProjectTags.value = "";
    if (newProjectError) {
        newProjectError.textContent = "";
        newProjectError.hidden = true;
    }
    newProjectOverlay.hidden = false;
    if (newProjectName) {
        setTimeout(() => {
            newProjectName.focus();
            newProjectName.setSelectionRange(0, "NewDesign".length);
        }, 20);
    }
}

if (btnNewProjectCancel) btnNewProjectCancel.addEventListener("click", closeNewProjectDialog);
if (btnNewProjectClose) btnNewProjectClose.addEventListener("click", closeNewProjectDialog);
if (newProjectOverlay) {
    newProjectOverlay.addEventListener("click", (e) => {
        if (e.target === newProjectOverlay) closeNewProjectDialog();
    });
}
if (newProjectForm) {
    newProjectForm.addEventListener("submit", async (e) => {
        e.preventDefault();
        const raw = newProjectName ? newProjectName.value.trim() : "";
        if (!raw) {
            if (newProjectError) {
                newProjectError.textContent = "Please enter a project name.";
                newProjectError.hidden = false;
            }
            if (newProjectName) newProjectName.focus();
            return;
        }
        const name = raw.endsWith(".pcad") || raw.endsWith(".pcad.ir") || raw.endsWith(".json") ? raw : `${raw}.pcad`;
        const id = generateProjectId();
        const desc = newProjectDesc ? newProjectDesc.value.trim() : "";
        const tags = newProjectTags ? newProjectTags.value.trim() : "";
        if (newProjectFromCatalog && serverOnline && storageMode !== "server") {
            storageMode = "server";
            btnModeBrowser.classList.toggle("active", false);
            btnModeServer.classList.toggle("active", true);
        }
        closeNewProjectDialog();
        if (newProjectFromCatalog) setCatalogOpen(false);
        await openProjectInWasm(id, name, null);
        if ((desc || tags) && storageMode === "server" && serverOnline) {
            await updateServerProjectMeta(id, { name, description: desc, tags });
            await refreshProjectList(id);
        }
    });
}

btnNew.addEventListener("click", () => {
    openNewProjectDialog({ fromCatalog: false });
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
    const id = generateProjectId();
    await persistBytes(storageMode, id, file.name, bytes);
    await refreshProjectList(id);
    await openProjectInWasm(id, file.name, bytes);
});

btnDownload.addEventListener("click", async () => {
    const bytes = await exportCurrentBytes();
    if (!bytes) return;
    const type = currentProjectName.endsWith(".pcad.ir") ? "text/plain;charset=utf-8" : "application/octet-stream";
    const blob = new Blob([bytes], { type });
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
        await openProjectInWasm(generateProjectId(), "Untitled.pcad", null);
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
            try {
                const [clean, studio, planes, grid, sketches, dims] = captureOptsArgs();
                activeExports.puppy_web_set_capture_opts(clean, studio, planes, grid, sketches, dims);
                activeExports.puppy_web_draw_now();
                canvas.toBlob((blob) => {
                    try {
                        if (blob) downloadBlob(blob, `${slugify(currentProjectName)}-3d.png`);
                    } finally {
                        if (activeExports) {
                            activeExports.puppy_web_set_capture_opts(0n, 0n, -1n, 0n, -1n, 0n);
                            activeExports.puppy_web_mark_dirty();
                        }
                    }
                }, "image/png");
            } catch (err) {
                console.error(err);
                if (activeExports) {
                    activeExports.puppy_web_set_capture_opts(0n, 0n, -1n, 0n, -1n, 0n);
                    activeExports.puppy_web_mark_dirty();
                }
            }
        });
    });
}

if (btnRecordWebm) {
    btnRecordWebm.addEventListener("click", () => {
        if (!activeExports || typeof MediaRecorder === "undefined") return;
        setMenuOpen(false);
        if (rafId) { cancelAnimationFrame(rafId); rafId = 0; }
        let restored = false;
        const restoreFromRecord = () => {
            if (restored) return;
            restored = true;
            if (activeExports) {
                activeExports.puppy_web_set_capture_opts(0n, 0n, -1n, 0n, -1n, 0n);
                activeExports.puppy_web_mark_dirty();
            }
            if (activeTickFn && !rafId) {
                rafId = requestAnimationFrame(activeTickFn);
            }
        };
        try {
            const stream = canvas.captureStream(30);
            const chunks = [];
            const recorder = new MediaRecorder(stream, { mimeType: "video/webm" });
            recorder.ondataavailable = (ev) => { if (ev.data && ev.data.size > 0) chunks.push(ev.data); };
            recorder.onerror = () => restoreFromRecord();
            recorder.onstop = () => {
                restoreFromRecord();
                const blob = new Blob(chunks, { type: "video/webm" });
                downloadBlob(blob, `${slugify(currentProjectName)}-turntable.webm`);
            };
            const [clean, studio, planes, grid, sketches, dims] = captureOptsArgs();
            activeExports.puppy_web_set_capture_opts(clean, studio, planes, grid, sketches, dims);
            recorder.start();
            let frame = 0;
            const totalFrames = 120;
            const stepOrbit = () => {
                if (!activeExports || frame >= totalFrames) {
                    try { recorder.stop(); } catch { restoreFromRecord(); }
                    return;
                }
                activeExports.puppy_web_orbit_step(3000n, 0n);
                activeExports.puppy_web_draw_now();
                frame++;
                requestAnimationFrame(stepOrbit);
            };
            requestAnimationFrame(stepOrbit);
        } catch (err) {
            console.error(err);
            restoreFromRecord();
        }
    });
}

function disconnectCatalogEvents() {
    if (catalogEventSource) {
        catalogEventSource.close();
        catalogEventSource = null;
    }
}

let lastCatalogItems = [];

async function refreshCatalog() {
    if (!catalogGrid) return;
    const q = catalogSearch ? catalogSearch.value.trim() : "";
    const sort = catalogSort ? catalogSort.value : "updated";
    const useServer = serverOnline;
    if (catalogStorageBadge) {
        catalogStorageBadge.textContent = useServer ? "Server FlexDB" : "Browser IndexedDB";
    }
    let items = [];
    if (useServer) {
        items = await listServerProjects({
            q,
            domain: (catalogFilter === "3d" || catalogFilter === "pcb") ? catalogFilter : "all",
            live: catalogFilter === "live",
            sort,
        });
    } else {
        items = await listLocalProjects();
        if (q) {
            const ql = q.toLowerCase();
            items = items.filter((it) => (it.name || it.id || "").toLowerCase().includes(ql));
        }
    }
    if (catalogCountLabel) {
        catalogCountLabel.textContent = `${items.length} design${items.length === 1 ? "" : "s"}`;
    }
    lastCatalogItems = items;
    if (items.length === 0) {
        catalogGrid.innerHTML = `<div class="cat-empty">No matching designs found. Click <strong>+ New Design</strong> or import a <code>.pcad</code>, <code>.pcad.ir</code> or <code>.json</code> file.</div>`;
        return;
    }
    catalogGrid.innerHTML = items.map((p) => {
        const isCurrent = p.id === currentProjectId && (useServer ? storageMode === "server" : storageMode === "browser");
        const dom = (p.domain || "3d").toUpperCase();
        const tags = String(p.tags || "").split(",").map((t) => t.trim()).filter(Boolean);
        const liveText = p.liveCount > 0
            ? `<span class="cat-pill live">● ${p.liveCount} live${p.agentCount > 0 ? ` (${p.agentCount} AI)` : ""}</span>`
            : "";
        const thumbHtml = (useServer && p.hasThumbnail)
            ? `<img src="/api/projects/${encodeURIComponent(p.id)}/thumbnail?t=${p.updatedAt || 0}" alt="${escapeHtml(p.name || p.id)}">`
            : `<div class="cat-thumb-placeholder">${escapeHtml(dom)} Design</div>`;
        const summaryLine = p.description || p.summary || p.lastLabel || "No description";
        return `
        <div class="cat-card ${isCurrent ? "active" : ""}" data-id="${escapeHtml(p.id)}">
            <div class="cat-thumb" data-act="open" data-id="${escapeHtml(p.id)}">
                ${thumbHtml}
                <div class="cat-thumb-badges">
                    <span class="cat-pill">${escapeHtml(dom)}</span>
                    ${liveText}
                </div>
            </div>
            <div class="cat-body">
                <div class="cat-card-title" data-act="open" data-id="${escapeHtml(p.id)}" title="${escapeHtml(p.name || p.id)}">${escapeHtml(p.name || p.id)}</div>
                <div class="cat-card-summary" title="${escapeHtml(summaryLine)}">${escapeHtml(summaryLine)}</div>
                ${tags.length ? `<div class="cat-tags">${tags.slice(0, 4).map((t) => `<span class="cat-tag">${escapeHtml(t)}</span>`).join("")}</div>` : ""}
                <div class="cat-card-meta">rev ${p.revision || 1} · ${escapeHtml(p.author || "You")} · ${relTime(p.updatedAt)} · ${formatBytes(p.sizeBytes)}</div>
            </div>
            <div class="cat-card-actions">
                <button class="bar-btn primary" type="button" data-act="open" data-id="${escapeHtml(p.id)}">Open</button>
                ${useServer ? `<button class="bar-btn" type="button" data-act="meta" data-id="${escapeHtml(p.id)}">Edit Info</button>` : ""}
                ${useServer ? `<button class="bar-btn" type="button" data-act="dup" data-id="${escapeHtml(p.id)}">Duplicate</button>` : ""}
                <button class="bar-btn danger" type="button" data-act="del" data-id="${escapeHtml(p.id)}">Delete</button>
            </div>
        </div>`;
    }).join("");
}

function setCatalogOpen(open) {
    if (!catalogOverlay) return;
    catalogOverlay.hidden = !open;
    if (open) {
        setMenuOpen(false);
        setLivePopoverOpen(false);
        refreshCatalog();
        if (serverOnline && !catalogEventSource) {
            catalogEventSource = openCatalogEvents();
            catalogEventSource.addEventListener("catalog_update", () => {
                if (!catalogOverlay.hidden) refreshCatalog();
            });
        }
        if (catalogSearch) setTimeout(() => catalogSearch.focus(), 40);
    } else {
        disconnectCatalogEvents();
        if (catalogMetaEditor) catalogMetaEditor.hidden = true;
    }
}

if (btnCatalog) btnCatalog.addEventListener("click", () => setCatalogOpen(true));
if (btnCatClose) btnCatClose.addEventListener("click", () => setCatalogOpen(false));
if (catalogOverlay) {
    catalogOverlay.addEventListener("click", (e) => {
        if (e.target === catalogOverlay) setCatalogOpen(false);
    });
}
if (catalogSearch) {
    let catSearchTimer = 0;
    catalogSearch.addEventListener("input", () => {
        if (catSearchTimer) clearTimeout(catSearchTimer);
        catSearchTimer = setTimeout(() => refreshCatalog(), 140);
    });
}
if (catalogSort) catalogSort.addEventListener("change", () => refreshCatalog());
document.querySelectorAll(".cat-filter").forEach((btn) => {
    btn.addEventListener("click", () => {
        catalogFilter = btn.dataset.filter || "all";
        document.querySelectorAll(".cat-filter").forEach((b) => b.classList.toggle("active", b === btn));
        refreshCatalog();
    });
});
if (btnCatNew) {
    btnCatNew.addEventListener("click", () => {
        openNewProjectDialog({ fromCatalog: true });
    });
}
if (catFileImport) {
    catFileImport.addEventListener("change", async () => {
        const file = catFileImport.files && catFileImport.files[0];
        catFileImport.value = "";
        if (!file) return;
        const bytes = new Uint8Array(await file.arrayBuffer());
        const id = generateProjectId();
        if (serverOnline && storageMode !== "server") {
            storageMode = "server";
            btnModeBrowser.classList.toggle("active", false);
            btnModeServer.classList.toggle("active", true);
        }
        await persistBytes(storageMode, id, file.name, bytes, { label: "Imported file" });
        await refreshProjectList(id);
        setCatalogOpen(false);
        await openProjectInWasm(id, file.name, bytes);
    });
}
if (btnCatMetaCancel) {
    btnCatMetaCancel.addEventListener("click", () => {
        editingMetaId = null;
        if (catalogMetaEditor) catalogMetaEditor.hidden = true;
    });
}
if (btnCatMetaSave) {
    btnCatMetaSave.addEventListener("click", async () => {
        if (!editingMetaId) return;
        await updateServerProjectMeta(editingMetaId, {
            name: catEditName ? catEditName.value.trim() : "",
            tags: catEditTags ? catEditTags.value.trim() : "",
            description: catEditDesc ? catEditDesc.value.trim() : "",
        });
        editingMetaId = null;
        if (catalogMetaEditor) catalogMetaEditor.hidden = true;
        await refreshCatalog();
        await refreshProjectList(currentProjectId);
    });
}
if (catalogGrid) {
    catalogGrid.addEventListener("click", async (e) => {
        const target = e.target.closest("[data-act]");
        if (!target) return;
        const act = target.dataset.act;
        const id = target.dataset.id;
        if (!id) return;
        if (act === "open") {
            setCatalogOpen(false);
            if (serverOnline && storageMode !== "server") {
                await switchStorageMode("server", id);
            } else {
                await loadFromActiveStorage(id);
                await refreshProjectList(id);
            }
        } else if (act === "meta" && serverOnline) {
            const meta = await getServerProjectMeta(id);
            editingMetaId = id;
            if (catEditName) catEditName.value = meta.name || `${id}.pcad`;
            if (catEditTags) catEditTags.value = meta.tags || "";
            if (catEditDesc) catEditDesc.value = meta.description || "";
            if (catalogMetaEditor) catalogMetaEditor.hidden = false;
        } else if (act === "dup" && serverOnline) {
            const src = lastCatalogItems.find((it) => it.id === id);
            const baseName = String(src?.name || id).replace(/\.pcad(?:\.json|\.ir)?$/i, "");
            const toId = generateProjectId();
            const suffix = src?.name?.endsWith(".pcad.ir") ? ".pcad.ir" : ".pcad";
            await duplicateServerProject(id, toId, baseName + " Copy" + suffix);
            await refreshCatalog();
            await refreshProjectList(currentProjectId);
        } else if (act === "del") {
            if (serverOnline) await deleteServerProject(id);
            else await deleteLocalProject(id);
            await refreshCatalog();
            await refreshProjectList();
        }
    });
}

let readOnlyShare = false;

function getShareTokenFromLocation(loc) {
    const m = String(loc?.pathname || "").match(/^\/share\/([^/]+)\/?$/);
    if (!m) return null;
    try { return decodeURIComponent(m[1]).trim() || null; } catch { return m[1].trim() || null; }
}

function promptForApiKey() {
    return new Promise((resolve) => {
        const existing = document.getElementById("pcad-auth-modal");
        if (existing) existing.remove();
        const wrap = document.createElement("div");
        wrap.id = "pcad-auth-modal";
        wrap.style.cssText = "position:fixed;inset:0;z-index:9999;background:rgba(10,12,16,0.78);display:flex;align-items:center;justify-content:center;font-family:system-ui,sans-serif;";
        wrap.innerHTML = `<form style="background:#1b2028;border:1px solid #2e3744;border-radius:12px;padding:24px;width:90%;max-width:380px;color:#eef2f6;">
            <h2 style="margin:0 0 8px;font-size:16px;">Sign in to PuppyCAD</h2>
            <p style="margin:0 0 14px;font-size:12px;color:#a7b2c2;">Enter your API key to access server projects.</p>
            <input name="token" type="password" autocomplete="off" required placeholder="pcad_..." style="width:100%;box-sizing:border-box;padding:10px;border-radius:8px;border:1px solid #3b4656;background:#0e1116;color:#fff;font-size:13px;">
            <div data-err style="color:#ff7b7b;font-size:12px;margin-top:8px;min-height:16px;"></div>
            <div style="display:flex;gap:8px;margin-top:12px;justify-content:flex-end;">
                <button type="button" data-cancel style="padding:8px 12px;border-radius:8px;border:1px solid #3b4656;background:transparent;color:#cbd5e1;cursor:pointer;">Work locally</button>
                <button type="submit" style="padding:8px 14px;border-radius:8px;border:0;background:#38d9f5;color:#081018;font-weight:600;cursor:pointer;">Sign in</button>
            </div>
        </form>`;
        document.body.appendChild(wrap);
        const form = wrap.querySelector("form");
        const input = wrap.querySelector("input");
        const errEl = wrap.querySelector("[data-err]");
        wrap.querySelector("[data-cancel]").addEventListener("click", () => {
            wrap.remove();
            resolve(false);
        });
        form.addEventListener("submit", async (e) => {
            e.preventDefault();
            errEl.textContent = "";
            try {
                await loginWithToken(input.value.trim());
                wrap.remove();
                resolve(true);
            } catch (err) {
                errEl.textContent = err.message || "Invalid key";
            }
        });
        setTimeout(() => input.focus(), 20);
    });
}

async function bootstrap() {
    try {
        await initGraphicsBackend();
        const shareToken = getShareTokenFromLocation(window.location);
        if (shareToken) {
            readOnlyShare = true;
            storageMode = "browser";
            const shared = await getSharedProject(shareToken);
            await openProjectInWasm(shared.id, shared.name, shared.data, { revision: shared.revision });
            setStatus(`Viewing shared design "${shared.name}" (read-only)`);
            return;
        }
        await refreshServerStatus();
        if (serverOnline) {
            const auth = await checkAuthStatus();
            if (auth.authEnabled && !auth.authenticated) {
                const signedIn = await promptForApiKey();
                if (!signedIn) {
                    serverOnline = false;
                }
            }
        }
        await refreshProjectList();
        if (requestedProject && serverOnline) {
            await switchStorageMode("server", requestedProject);
        } else if (projects.length > 0) {
            await loadFromActiveStorage(projects[0].id);
        } else if (serverOnline) {
            const serverList = await listServerProjects();
            if (serverList.length > 0) {
                await switchStorageMode("server");
            } else {
                await openProjectInWasm(generateProjectId(), "Untitled.pcad", null);
            }
        } else {
            await openProjectInWasm(generateProjectId(), "Untitled.pcad", null);
        }
        if (requestedCatalog) setCatalogOpen(true);
    } catch (err) {
        console.error(err);
        setStatus(`Error: ${err.message}`);
    }
}

window.addEventListener("popstate", () => {
    const id = getProjectIdFromLocation(window.location);
    if (id && id !== currentProjectId && serverOnline) {
        loadFromActiveStorage(id, { fromPopState: true }).catch((err) => {
            console.warn("[popstate load failed]", err);
        });
    }
});

bootstrap();
