// Dual storage client:
// 1. Browser-local IndexedDB ("puppycad-local-v1") for offline persistence
// 2. Server-side FlexDB REST API ("/api/projects") for durable server persistence

const DB_NAME = "puppycad-local-v1";
const DB_VERSION = 1;
const STORE_NAME = "projects";

function openLocalDB() {
    return new Promise((resolve, reject) => {
        const req = indexedDB.open(DB_NAME, DB_VERSION);
        req.onupgradeneeded = () => {
            const db = req.result;
            if (!db.objectStoreNames.contains(STORE_NAME)) {
                db.createObjectStore(STORE_NAME, { keyPath: "id" });
            }
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error);
    });
}

export async function listLocalProjects() {
    const db = await openLocalDB();
    return new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, "readonly");
        const req = tx.objectStore(STORE_NAME).getAll();
        req.onsuccess = () => {
            const rows = (req.result || []).map((r) => ({
                id: r.id,
                name: r.name,
                updatedAt: r.updatedAt || 0,
                sizeBytes: r.data ? r.data.byteLength : 0,
            }));
            rows.sort((a, b) => b.updatedAt - a.updatedAt);
            resolve(rows);
        };
        req.onerror = () => reject(req.error);
    });
}

export async function getLocalProject(id) {
    const db = await openLocalDB();
    return new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, "readonly");
        const req = tx.objectStore(STORE_NAME).get(id);
        req.onsuccess = () => resolve(req.result || null);
        req.onerror = () => reject(req.error);
    });
}

export async function putLocalProject({ id, name, data }) {
    const db = await openLocalDB();
    const bytes = data instanceof Uint8Array ? new Uint8Array(data) : new Uint8Array(data);
    const record = {
        id,
        name,
        updatedAt: Date.now(),
        data: bytes,
    };
    return new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, "readwrite");
        const req = tx.objectStore(STORE_NAME).put(record);
        req.onsuccess = () => resolve(record);
        req.onerror = () => reject(req.error);
    });
}

export async function deleteLocalProject(id) {
    const db = await openLocalDB();
    return new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, "readwrite");
        const req = tx.objectStore(STORE_NAME).delete(id);
        req.onsuccess = () => resolve(true);
        req.onerror = () => reject(req.error);
    });
}

export async function checkServerHealth() {
    try {
        const res = await fetch("/api/health", { cache: "no-store", credentials: "same-origin" });
        if (!res.ok) return null;
        return await res.json();
    } catch {
        return null;
    }
}

export async function checkAuthStatus() {
    try {
        const res = await fetch("/api/auth/me", { cache: "no-store", credentials: "same-origin" });
        if (!res.ok) return { authEnabled: false, authenticated: true };
        return await res.json();
    } catch {
        return { authEnabled: false, authenticated: true };
    }
}

export async function loginWithToken(token) {
    const res = await fetch("/api/auth/session", {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token }),
    });
    if (!res.ok) {
        const err = new Error(`Invalid API key (${res.status})`);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function logoutSession() {
    await fetch("/api/auth/logout", { method: "POST", credentials: "same-origin" });
}

export async function getSharedProject(token) {
    const res = await fetch(`/api/share/${encodeURIComponent(token)}`, { cache: "no-store" });
    if (!res.ok) {
        const err = new Error(`Failed to load shared design (${res.status})`);
        err.status = res.status;
        throw err;
    }
    const buf = new Uint8Array(await res.arrayBuffer());
    return {
        id: `share-${token.slice(0, 8)}`,
        name: res.headers.get("X-Project-Name") || "Shared.pcad",
        data: buf,
        revision: parseInt(res.headers.get("X-Project-Revision") || "1", 10) || 1,
        readOnly: true,
    };
}

export async function listServerProjects(opts = {}) {
    const qs = new URLSearchParams();
    if (opts.q) qs.set("q", opts.q);
    if (opts.domain && opts.domain !== "all") qs.set("domain", opts.domain);
    if (opts.live) qs.set("live", "1");
    if (opts.sort) qs.set("sort", opts.sort);
    const qstr = qs.toString();
    const res = await fetch(qstr ? `/api/projects?${qstr}` : "/api/projects", {
        cache: "no-store",
        credentials: "same-origin",
    });
    if (!res.ok) {
        const err = new Error(`Server returned ${res.status}`);
        err.status = res.status;
        throw err;
    }
    const list = await res.json();
    if (opts.sort === "name") {
        list.sort((a, b) => (a.name || a.id).localeCompare(b.name || b.id));
    } else if (opts.sort === "size") {
        list.sort((a, b) => (b.sizeBytes || 0) - (a.sizeBytes || 0));
    } else {
        list.sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    }
    return list;
}

export async function getServerProject(id) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}`, {
        cache: "no-store",
        credentials: "same-origin",
    });
    if (!res.ok) {
        const err = new Error(`Failed to load project '${id}' (${res.status})`);
        err.status = res.status;
        throw err;
    }
    const buf = new Uint8Array(await res.arrayBuffer());
    const name = res.headers.get("X-Project-Name") || `${id}.pcad`;
    const revRaw = res.headers.get("X-Project-Revision");
    return {
        id,
        name,
        data: buf,
        revision: revRaw ? parseInt(revRaw, 10) || 1 : 1,
        author: res.headers.get("X-Project-Author") || "You",
        lastLabel: res.headers.get("X-Edit-Label") || "",
        domain: res.headers.get("X-Project-Domain") || "3d",
        summary: res.headers.get("X-Project-Summary") || "",
    };
}

export async function putServerProject(id, name, data, meta = {}) {
    const bytes = data instanceof Uint8Array ? data : new Uint8Array(data);
    const headers = {
        "Content-Type": "application/octet-stream",
        "X-Project-Name": name,
    };
    if (meta.expectedRevision > 0) headers["X-Expected-Revision"] = String(meta.expectedRevision);
    if (meta.author) headers["X-Author"] = meta.author;
    if (meta.label) headers["X-Edit-Label"] = meta.label;
    if (meta.clientId) headers["X-Client-Id"] = meta.clientId;
    if (meta.domain) headers["X-Project-Domain"] = meta.domain;
    if (meta.summary) headers["X-Project-Summary"] = meta.summary;
    if (meta.description) headers["X-Project-Description"] = meta.description;
    if (meta.tags) headers["X-Project-Tags"] = meta.tags;
    const res = await fetch(
        `/api/projects/${encodeURIComponent(id)}?name=${encodeURIComponent(name)}`,
        { method: "PUT", credentials: "same-origin", headers, body: bytes }
    );
    if (!res.ok) {
        let msg = `Failed to save project '${id}' to FlexDB (${res.status})`;
        if (res.status === 409) {
            try {
                const body = await res.json();
                msg = `Revision conflict (server is at rev ${body.currentRevision}). Reload to get latest.`;
            } catch {
                msg = "Revision conflict. Reload to get latest.";
            }
        }
        const err = new Error(msg);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function deleteServerProject(id) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}`, {
        method: "DELETE",
        credentials: "same-origin",
    });
    if (!res.ok) {
        const err = new Error(`Failed to delete project '${id}' (${res.status})`);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function getServerProjectMeta(id) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}/meta`, {
        cache: "no-store",
        credentials: "same-origin",
    });
    if (!res.ok) {
        const err = new Error(`Failed to load project meta '${id}' (${res.status})`);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function updateServerProjectMeta(id, meta) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}/meta`, {
        method: "POST",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(meta || {}),
    });
    if (!res.ok) {
        const err = new Error(`Failed to update project meta '${id}' (${res.status})`);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function duplicateServerProject(id, toId, name) {
    const qs = new URLSearchParams({ to: toId, name });
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}/duplicate?${qs.toString()}`, {
        method: "POST",
        credentials: "same-origin",
    });
    if (!res.ok) {
        const err = new Error(`Failed to duplicate project '${id}' (${res.status})`);
        err.status = res.status;
        throw err;
    }
    return await res.json();
}

export async function putServerThumbnail(id, pngBlob) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}/thumbnail`, {
        method: "PUT",
        credentials: "same-origin",
        headers: { "Content-Type": "image/png" },
        body: pngBlob,
    });
    return res.ok;
}

export async function sendServerPresence(id, payload) {
    try {
        const res = await fetch(`/api/projects/${encodeURIComponent(id)}/presence`, {
            method: "POST",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(payload || {}),
        });
        if (!res.ok) return null;
        return await res.json();
    } catch {
        return null;
    }
}

export function openRoomEvents(id, { clientId, name, kind = "browser", color = "#4cd98c" }) {
    const qs = new URLSearchParams({ clientId, name, kind, color });
    return new EventSource(`/api/projects/${encodeURIComponent(id)}/events?${qs.toString()}`);
}

export function openCatalogEvents() {
    return new EventSource("/api/events");
}
