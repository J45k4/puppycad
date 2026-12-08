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
        const res = await fetch("/api/health", { cache: "no-store" });
        if (!res.ok) return null;
        return await res.json();
    } catch {
        return null;
    }
}

export async function listServerProjects() {
    const res = await fetch("/api/projects", { cache: "no-store" });
    if (!res.ok) throw new Error(`Server returned ${res.status}`);
    return await res.json();
}

export async function getServerProject(id) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}`, { cache: "no-store" });
    if (!res.ok) throw new Error(`Failed to load project '${id}' (${res.status})`);
    const buf = new Uint8Array(await res.arrayBuffer());
    const name = res.headers.get("X-Project-Name") || `${id}.pcad`;
    return { id, name, data: buf };
}

export async function putServerProject(id, name, data) {
    const bytes = data instanceof Uint8Array ? data : new Uint8Array(data);
    const res = await fetch(
        `/api/projects/${encodeURIComponent(id)}?name=${encodeURIComponent(name)}`,
        {
            method: "PUT",
            headers: {
                "Content-Type": "application/octet-stream",
                "X-Project-Name": name,
            },
            body: bytes,
        }
    );
    if (!res.ok) throw new Error(`Failed to save project '${id}' to FlexDB (${res.status})`);
    return await res.json();
}

export async function deleteServerProject(id) {
    const res = await fetch(`/api/projects/${encodeURIComponent(id)}`, { method: "DELETE" });
    if (!res.ok) throw new Error(`Failed to delete project '${id}' (${res.status})`);
    return await res.json();
}
