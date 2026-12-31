// WebGPU rendering backend for PuppyCAD WebAssembly (implements libwebgpu.so FFI).

const VERTEX_FORMATS = {
    "f32:1": "float32",
    "f32:2": "float32x2",
    "f32:3": "float32x3",
    "f32:4": "float32x4",
    "u8n:4": "unorm8x4",
    "u8:4": "uint8x4",
};

const TOPOLOGIES = {
    0: "point-list",
    1: "line-list",
    2: "line-strip", // LINE_LOOP emulated via closed index buffer
    3: "line-strip",
    4: "triangle-list",
};

function parseWgslBindings(wgsl) {
    const entries = [];
    const seen = new Set();
    const re = /@group\(0\)\s+@binding\((\d+)\)\s+var(?:<([^>]+)>)?\s+\w+\s*:\s*([^;\n]+)/g;
    let m;
    while ((m = re.exec(wgsl)) !== null) {
        const binding = Number(m[1]);
        if (seen.has(binding)) continue;
        seen.add(binding);
        const space = (m[2] || "").trim();
        const typeStr = m[3].trim();
        if (space === "uniform") {
            entries.push({
                binding,
                kind: "uniform",
                visibility: GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT,
                buffer: { type: "uniform" },
            });
        } else if (typeStr.startsWith("texture_2d")) {
            entries.push({
                binding,
                kind: "texture",
                visibility: GPUShaderStage.FRAGMENT,
                texture: { sampleType: "float" },
            });
        } else if (typeStr === "sampler") {
            entries.push({
                binding,
                kind: "sampler",
                visibility: GPUShaderStage.FRAGMENT,
                sampler: { type: "filtering" },
            });
        }
    }
    entries.sort((a, b) => a.binding - b.binding);
    return entries;
}

function buildPointQuadShaders(vsCode, fsCode) {
    if (!fsCode.includes("= vec2f(0.5f, 0.5f);")) return null;
    const retMatch = vsCode.match(/return\s+sw_Output\(([^)]+)\);/);
    if (!retMatch) return null;
    const retArgs = retMatch[1].split(",").map((s) => s.trim());
    const posVar = retArgs[0];
    let ptSizeVar = null;
    const privRe = /var<private>\s+(sw_r\d+)\s*:\s*f32\s*;/g;
    let pm;
    while ((pm = privRe.exec(vsCode)) !== null) {
        if (!retArgs.includes(pm[1])) {
            ptSizeVar = pm[1];
            break;
        }
    }
    if (!ptSizeVar) return null;

    let ptVs = "@group(0) @binding(15) var<uniform> _wgpu_vp: vec4f;\n" + vsCode;
    ptVs = ptVs.replace(/(struct\s+sw_Output\s*\{[\s\S]*?)(\n\})/, "$1\n@location(7) _wgpu_pt_uv: vec2f,$2");
    ptVs = ptVs.replace(/(@vertex\s+fn\s+main\()([^\n]*?)(\)\s*->\s*sw_Output)/, (_m, pre, params, post) => {
        let p = params.replace(/@builtin\(vertex_index\)/g, "@builtin(instance_index)");
        p = p.trim().length > 0 ? p + ", @builtin(vertex_index) _wgpu_qi: u32" : "@builtin(vertex_index) _wgpu_qi: u32";
        return `${pre}${p}${post}`;
    });
    const quadCode = [
        "var _wgpu_c = array<vec2f, 6>(vec2f(-1.0,-1.0), vec2f(1.0,-1.0), vec2f(1.0,1.0), vec2f(-1.0,-1.0), vec2f(1.0,1.0), vec2f(-1.0,1.0));",
        "var _wgpu_u = array<vec2f, 6>(vec2f(0.0,1.0), vec2f(1.0,1.0), vec2f(1.0,0.0), vec2f(0.0,1.0), vec2f(1.0,0.0), vec2f(0.0,0.0));",
        `let _wgpu_p = ${posVar};`,
        `${posVar} = vec4f(_wgpu_p.xy + _wgpu_c[_wgpu_qi] * (${ptSizeVar} / max(_wgpu_vp.xy, vec2f(1.0, 1.0))) * _wgpu_p.w, _wgpu_p.z, _wgpu_p.w);`,
        `return sw_Output(${retArgs.join(", ")}, _wgpu_u[_wgpu_qi]);`,
    ].join("\n");
    ptVs = ptVs.replace(/return\s+sw_Output\([^)]+\);/, quadCode);

    let ptFs = fsCode.replace(/(@fragment\s+fn\s+main\()([^\n]*?)(\)\s*->\s*sw_Output)/, (_m, pre, params, post) => {
        const p = params.trim().length > 0 ? params + ", @location(7) _wgpu_pt_uv: vec2f" : "@location(7) _wgpu_pt_uv: vec2f";
        return `${pre}${p}${post}`;
    });
    ptFs = ptFs.replace("= vec2f(0.5f, 0.5f);", "= _wgpu_pt_uv;");
    return { ptVs, ptFs };
}

export function createWebGpuBackend({
    canvas,
    device,
    context,
    format,
    getU8,
    getDv,
    readCString,
}) {
    let nextId = 1;
    const programs = new Map();
    const buffers = new Map();
    const vaos = new Map();
    const textures = new Map();
    const pipelines = new Map();

    const defaultSampler = device.createSampler({
        magFilter: "nearest",
        minFilter: "nearest",
        addressModeU: "clamp-to-edge",
        addressModeV: "clamp-to-edge",
    });
    const linearSampler = device.createSampler({
        magFilter: "linear",
        minFilter: "linear",
        addressModeU: "clamp-to-edge",
        addressModeV: "clamp-to-edge",
    });

    // 16-byte zeroed buffer for unbound vertex attributes (e.g. normal in colored meshes).
    const dummyZeroBuffer = device.createBuffer({
        size: 16,
        usage: GPUBufferUsage.VERTEX,
    });

    // 4 MB per-frame uniform ring buffer (256-byte aligned per bind_block).
    const uniformCapacity = 4 * 1024 * 1024;
    let uniformBuffer = device.createBuffer({
        size: uniformCapacity,
        usage: GPUBufferUsage.UNIFORM | GPUBufferUsage.COPY_DST,
    });
    let uniformCursor = 0;

    // Reusable index buffer for LINE_LOOP emulation (1 MB per-frame ring).
    const loopIdxCapacity = 1024 * 1024;
    let loopIdxBuffer = device.createBuffer({
        size: loopIdxCapacity,
        usage: GPUBufferUsage.INDEX | GPUBufferUsage.COPY_DST,
    });
    let loopIdxCursor = 0;

    let frameRetiredBuffers = [];
    let frameRetiredTextures = [];

    let depthTexture = null;
    let sceneDepth = null;
    let depthWidth = 0;
    let depthHeight = 0;
    let curTexWidth = 0;
    let curTexHeight = 0;

    let frameActive = false;
    let clearColor = { r: 0.94, g: 0.95, b: 0.97, a: 1.0 };
    let encoder = null;
    let pass = null;
    let vpX = 0;
    let vpY = 0;
    let vpW = 0;
    let vpH = 0;

    let activeProgram = 0;
    const boundBlocks = new Map();
    const boundTextures = new Map();

    const state = {
        blend: 0,
        depthTest: 1,
        depthWrite: 1,
        depthLequal: 0,
        cull: 1,
        frontCcw: 1,
    };

    function ensureDepthTexture(w, h) {
        if (depthTexture && depthWidth === w && depthHeight === h) return;
        if (depthTexture) depthTexture.destroy();
        depthWidth = Math.max(1, w);
        depthHeight = Math.max(1, h);
        depthTexture = device.createTexture({
            size: { width: depthWidth, height: depthHeight },
            format: "depth24plus",
            usage: GPUTextureUsage.RENDER_ATTACHMENT,
        });
    }

    function ensurePass() {
        if (pass) return pass;
        const curTex = context.getCurrentTexture();
        const w = Math.max(1, curTex.width);
        const h = Math.max(1, curTex.height);
        curTexWidth = w;
        curTexHeight = h;
        if (!sceneDepth) ensureDepthTexture(w, h);
        if (!encoder) {
            encoder = device.createCommandEncoder();
        }
        const colorView = curTex.createView();
        pass = encoder.beginRenderPass({
            colorAttachments: [{
                view: colorView,
                clearValue: clearColor,
                loadOp: sceneDepth ? "load" : "clear",
                storeOp: "store",
            }],
            depthStencilAttachment: {
                view: sceneDepth ?? depthTexture.createView(),
                depthClearValue: 1.0,
                depthLoadOp: sceneDepth ? "load" : "clear",
                depthStoreOp: "store",
            },
        });
        applyViewport();
        return pass;
    }

    function applyViewport() {
        if (!pass) return;
        const cw = curTexWidth || Math.max(1, canvas.width);
        const ch = curTexHeight || Math.max(1, canvas.height);
        const w = vpW > 0 ? vpW : cw;
        const h = vpH > 0 ? vpH : ch;
        const x = Math.max(0, Math.min(cw - 1, vpX));
        const yTop = Math.max(0, Math.min(ch - 1, ch - (vpY + h)));
        const clampedW = Math.max(1, Math.min(cw - x, w));
        const clampedH = Math.max(1, Math.min(ch - yTop, h));
        pass.setViewport(x, yTop, clampedW, clampedH, 0, 1);
    }

    function getPipeline(prog, vao, topology, isPointQuad, isIndexedLoop = false) {
        const layoutKey = vao ? vao.layoutKey : "none";
        const key = [
            prog.id,
            layoutKey,
            topology,
            isPointQuad ? "ptq" : "std",
            isIndexedLoop ? "loop" : "noloop",
            state.blend,
            state.depthTest,
            state.depthWrite,
            state.depthLequal,
            state.cull,
            state.frontCcw,
        ].join("|");
        let pipe = pipelines.get(key);
        if (pipe) return pipe;

        const stepMode = isPointQuad ? "instance" : "vertex";
        const buffersDesc = [];
        const presentLocs = new Set();
        if (vao && vao.bufferId && vao.attrs.length > 0) {
            for (const a of vao.attrs) presentLocs.add(a.loc);
            buffersDesc.push({
                arrayStride: vao.stride,
                stepMode,
                attributes: vao.attrs.map((a) => ({
                    shaderLocation: a.loc,
                    offset: a.offset,
                    format: a.format,
                })),
            });
        }
        const missingAttrs = [];
        for (const loc of prog.vsLocations) {
            if (!presentLocs.has(loc)) {
                missingAttrs.push({ shaderLocation: loc, offset: 0, format: "float32x4" });
            }
        }
        if (missingAttrs.length > 0) {
            buffersDesc.push({
                arrayStride: 0,
                stepMode,
                attributes: missingAttrs,
            });
        }

        const effectiveTopology = isPointQuad ? "triangle-list" : topology;
        const isTriangle = !isPointQuad && effectiveTopology === "triangle-list";
        pipe = device.createRenderPipeline({
            layout: isPointQuad ? prog.ptPipelineLayout : prog.pipelineLayout,
            vertex: {
                module: isPointQuad ? prog.ptVsModule : prog.vsModule,
                entryPoint: "main",
                buffers: buffersDesc,
            },
            fragment: {
                module: isPointQuad ? prog.ptFsModule : prog.fsModule,
                entryPoint: "main",
                targets: [{
                    format,
                    blend: state.blend ? {
                        color: { srcFactor: "src-alpha", dstFactor: "one-minus-src-alpha", operation: "add" },
                        alpha: { srcFactor: "one", dstFactor: "one-minus-src-alpha", operation: "add" },
                    } : undefined,
                }],
            },
            primitive: {
                topology: effectiveTopology,
                stripIndexFormat: isIndexedLoop ? "uint32" : undefined,
                frontFace: state.frontCcw ? "ccw" : "cw",
                cullMode: (state.cull && isTriangle) ? "back" : "none",
            },
            depthStencil: {
                format: "depth24plus",
                depthWriteEnabled: state.depthTest ? (state.depthWrite !== 0) : false,
                depthCompare: !state.depthTest
                    ? "always"
                    : (state.depthLequal ? "less-equal" : "less"),
            },
        });
        pipelines.set(key, pipe);
        return pipe;
    }

    function buildBindGroup(prog, isPointQuad, vpOffset) {
        const list = isPointQuad ? prog.ptBindings : prog.bindings;
        if (list.length === 0) return null;
        const entries = [];
        for (const b of list) {
            if (b.kind === "uniform") {
                if (isPointQuad && b.binding === 15) {
                    entries.push({
                        binding: 15,
                        resource: { buffer: uniformBuffer, offset: vpOffset, size: 16 },
                    });
                    continue;
                }
                const blk = boundBlocks.get(b.binding);
                if (!blk) return null;
                entries.push({
                    binding: b.binding,
                    resource: {
                        buffer: uniformBuffer,
                        offset: blk.offset,
                        size: blk.size,
                    },
                });
            } else if (b.kind === "texture") {
                const texId = boundTextures.get(Math.floor(b.binding / 2)) || boundTextures.get(0);
                const tex = textures.get(texId);
                if (!tex) return null;
                tex.usedInFrame = true;
                entries.push({ binding: b.binding, resource: tex.view });
            } else if (b.kind === "sampler") {
                const texId = boundTextures.get(Math.floor(b.binding / 2)) || boundTextures.get(0);
                const tex = textures.get(texId);
                entries.push({
                    binding: b.binding,
                    resource: (tex && tex.linear) ? linearSampler : defaultSampler,
                });
            }
        }
        return device.createBindGroup({
            layout: isPointQuad ? prog.ptBindGroupLayout : prog.bindGroupLayout,
            entries,
        });
    }

    function ensureLoopIndexBuffer(first, count) {
        const needed = (count + 1) * 4;
        const offset = loopIdxCursor;
        if (offset + needed > loopIdxCapacity) {
            const overflow = device.createBuffer({
                size: Math.max(4, needed),
                usage: GPUBufferUsage.INDEX | GPUBufferUsage.COPY_DST,
            });
            const indices = new Uint32Array(count + 1);
            for (let i = 0; i < count; i++) indices[i] = first + i;
            indices[count] = first;
            device.queue.writeBuffer(overflow, 0, indices);
            frameRetiredBuffers.push(overflow);
            return { buffer: overflow, offset: 0, size: needed };
        }
        loopIdxCursor += needed;
        const indices = new Uint32Array(count + 1);
        for (let i = 0; i < count; i++) indices[i] = first + i;
        indices[count] = first;
        device.queue.writeBuffer(loopIdxBuffer, offset, indices);
        return { buffer: loopIdxBuffer, offset, size: needed };
    }

    const procs = {
        wgpu_open: () => 1n,
        wgpu_close: () => {
            if (depthTexture) { depthTexture.destroy(); depthTexture = null; }
            if (uniformBuffer) { uniformBuffer.destroy(); uniformBuffer = null; }
            if (dummyZeroBuffer) { dummyZeroBuffer.destroy(); }
            if (loopIdxBuffer) { loopIdxBuffer.destroy(); loopIdxBuffer = null; }
            for (const b of buffers.values()) {
                if (b.gpu) b.gpu.destroy();
            }
            for (const t of textures.values()) {
                if (t.gpu) t.gpu.destroy();
            }
            buffers.clear();
            textures.clear();
            vaos.clear();
            programs.clear();
            pipelines.clear();
            return 0n;
        },
        wgpu_program: (_ctx, vsPtr, fsPtr) => {
            const vsCode = readCString(vsPtr);
            const fsCode = readCString(fsPtr);
            const id = nextId++;
            const bindings = parseWgslBindings(vsCode + "\n" + fsCode);
            const bindGroupLayout = device.createBindGroupLayout({
                entries: bindings.map((b) => {
                    const entry = { binding: b.binding, visibility: b.visibility };
                    if (b.buffer) entry.buffer = b.buffer;
                    if (b.texture) entry.texture = b.texture;
                    if (b.sampler) entry.sampler = b.sampler;
                    return entry;
                }),
            });
            const pipelineLayout = device.createPipelineLayout({
                bindGroupLayouts: bindings.length > 0 ? [bindGroupLayout] : [],
            });
            const vsLocations = [];
            const locRe = /@location\((\d+)\)/g;
            let lm;
            while ((lm = locRe.exec(vsCode)) !== null) {
                const loc = Number(lm[1]);
                if (!vsLocations.includes(loc)) vsLocations.push(loc);
            }
            const ptShaders = buildPointQuadShaders(vsCode, fsCode);
            let ptExtra = { hasPointQuad: false };
            if (ptShaders) {
                const ptBindings = bindings.concat([{
                    binding: 15,
                    kind: "uniform",
                    visibility: GPUShaderStage.VERTEX,
                    buffer: { type: "uniform" },
                }]);
                const ptBindGroupLayout = device.createBindGroupLayout({
                    entries: ptBindings.map((b) => {
                        const entry = { binding: b.binding, visibility: b.visibility };
                        if (b.buffer) entry.buffer = b.buffer;
                        if (b.texture) entry.texture = b.texture;
                        if (b.sampler) entry.sampler = b.sampler;
                        return entry;
                    }),
                });
                const ptPipelineLayout = device.createPipelineLayout({
                    bindGroupLayouts: [ptBindGroupLayout],
                });
                ptExtra = {
                    hasPointQuad: true,
                    ptVsModule: device.createShaderModule({ code: ptShaders.ptVs }),
                    ptFsModule: device.createShaderModule({ code: ptShaders.ptFs }),
                    ptBindings,
                    ptBindGroupLayout,
                    ptPipelineLayout,
                };
            }
            programs.set(id, {
                id,
                vsCode,
                fsCode,
                vsLocations,
                vsModule: device.createShaderModule({ code: vsCode }),
                fsModule: device.createShaderModule({ code: fsCode }),
                bindings,
                bindGroupLayout,
                pipelineLayout,
                ...ptExtra,
            });
            return BigInt(id);
        },
        wgpu_buffer: () => {
            const id = nextId++;
            buffers.set(id, { id, gpu: null, size: 0, usedInFrame: false });
            return BigInt(id);
        },
        wgpu_array: () => {
            const id = nextId++;
            vaos.set(id, { id, bufferId: 0, stride: 0, attrs: [], layoutKey: "none" });
            return BigInt(id);
        },
        wgpu_delete: (_ctx, kind, idBig) => {
            const id = Number(idBig);
            const k = Number(kind);
            if (k === 1) {
                programs.delete(id);
            } else if (k === 2) {
                const b = buffers.get(id);
                if (b && b.gpu) b.gpu.destroy();
                buffers.delete(id);
            } else if (k === 3) {
                vaos.delete(id);
            } else if (k === 4) {
                const t = textures.get(id);
                if (t && t.gpu) t.gpu.destroy();
                textures.delete(id);
            }
            return 0n;
        },
        wgpu_buffer_data: (_ctx, bufIdBig, _target, bytesBig, dataPtr, _usage) => {
            const b = buffers.get(Number(bufIdBig));
            const bytes = Number(bytesBig);
            if (!b || bytes <= 0 || !dataPtr) return 0n;
            const aligned = (bytes + 3) & ~3;
            if (b.usedInFrame && b.gpu) {
                frameRetiredBuffers.push(b.gpu);
                b.gpu = null;
                b.size = 0;
            }
            b.usedInFrame = false;
            if (!b.gpu || b.size < aligned) {
                if (b.gpu) b.gpu.destroy();
                b.gpu = device.createBuffer({
                    size: Math.max(4, aligned),
                    usage: GPUBufferUsage.VERTEX | GPUBufferUsage.COPY_DST,
                });
                b.size = aligned;
            }
            const src = getU8().subarray(Number(dataPtr), Number(dataPtr) + bytes);
            if (aligned === bytes) {
                device.queue.writeBuffer(b.gpu, 0, src);
            } else {
                const padded = new Uint8Array(aligned);
                padded.set(src);
                device.queue.writeBuffer(b.gpu, 0, padded);
            }
            return 1n;
        },
        wgpu_layout: (_ctx, vaoIdBig, bufIdBig, strideBig, attrsPtr, countBig) => {
            const vao = vaos.get(Number(vaoIdBig));
            if (!vao) return 0n;
            const dv = getDv();
            const count = Number(countBig);
            const base = Number(attrsPtr);
            const attrs = [];
            for (let i = 0; i < count; i++) {
                const p = base + i * 48;
                const loc = Number(dv.getBigInt64(p, true));
                const comps = Number(dv.getBigInt64(p + 8, true));
                const glType = Number(dv.getBigInt64(p + 16, true));
                const norm = Number(dv.getBigInt64(p + 24, true)) !== 0;
                const offset = Number(dv.getBigInt64(p + 32, true));
                const key = (glType === 0x1406 ? "f32" : (norm ? "u8n" : "u8")) + ":" + comps;
                const fmt = VERTEX_FORMATS[key];
                if (!fmt) throw new Error("Unsupported WebGPU vertex attribute: " + key);
                attrs.push({ loc, offset, format: fmt });
            }
            vao.bufferId = Number(bufIdBig);
            vao.stride = Number(strideBig);
            vao.attrs = attrs;
            vao.layoutKey = vao.stride + ":" + attrs.map((a) => `${a.loc}@${a.offset}:${a.format}`).join(",");
            return 1n;
        },
        wgpu_texture_create: () => {
            const id = nextId++;
            textures.set(id, { id, gpu: null, view: null, w: 0, h: 0, linear: false, usedInFrame: false });
            return BigInt(id);
        },
        wgpu_texture_upload: (_ctx, texIdBig, rgbaPtr, wBig, hBig, linearBig) => {
            const t = textures.get(Number(texIdBig));
            const w = Math.max(1, Number(wBig));
            const h = Math.max(1, Number(hBig));
            if (!t || !rgbaPtr) return 0n;
            t.linear = Number(linearBig) !== 0;
            if (t.usedInFrame && t.gpu) {
                frameRetiredTextures.push(t.gpu);
                t.gpu = null;
                t.view = null;
            }
            t.usedInFrame = false;
            if (!t.gpu || t.w !== w || t.h !== h) {
                if (t.gpu) t.gpu.destroy();
                t.gpu = device.createTexture({
                    size: { width: w, height: h },
                    format: "rgba8unorm",
                    usage: GPUTextureUsage.TEXTURE_BINDING | GPUTextureUsage.COPY_DST,
                });
                t.view = t.gpu.createView();
                t.w = w;
                t.h = h;
            }
            const src = getU8().subarray(Number(rgbaPtr), Number(rgbaPtr) + w * h * 4);
            device.queue.writeTexture(
                { texture: t.gpu },
                src,
                { bytesPerRow: w * 4, rowsPerImage: h },
                { width: w, height: h },
            );
            return 1n;
        },
        wgpu_texture_sub: (_ctx, texIdBig, rgbaPtr, wBig, hBig) => {
            const t = textures.get(Number(texIdBig));
            const w = Math.max(1, Number(wBig));
            const h = Math.max(1, Number(hBig));
            if (!t || !rgbaPtr) return 0n;
            if (t.usedInFrame && t.gpu) {
                frameRetiredTextures.push(t.gpu);
                t.gpu = null;
                t.view = null;
            }
            t.usedInFrame = false;
            if (!t.gpu || t.w !== w || t.h !== h) {
                return procs.wgpu_texture_upload(_ctx, texIdBig, rgbaPtr, wBig, hBig, t.linear ? 1n : 0n);
            }
            const src = getU8().subarray(Number(rgbaPtr), Number(rgbaPtr) + w * h * 4);
            device.queue.writeTexture(
                { texture: t.gpu },
                src,
                { bytesPerRow: w * 4, rowsPerImage: h },
                { width: w, height: h },
            );
            return 1n;
        },
        wgpu_begin: (_ctx, wBig, hBig) => {
            frameActive = true;
            sceneDepth = null;
            uniformCursor = 0;
            loopIdxCursor = 0;
            for (const b of buffers.values()) b.usedInFrame = false;
            for (const t of textures.values()) t.usedInFrame = false;
            vpX = 0;
            vpY = 0;
            vpW = Number(wBig) || canvas.width;
            vpH = Number(hBig) || canvas.height;
            encoder = device.createCommandEncoder();
            pass = null;
            return 1n;
        },
        wgpu_clear_color: (_ctx, rMilli, gMilli, bMilli, aMilli) => {
            clearColor = {
                r: Number(rMilli) / 1000,
                g: Number(gMilli) / 1000,
                b: Number(bMilli) / 1000,
                a: Number(aMilli) / 1000,
            };
            // Defer the clear until the first draw. A retained 3D pass may
            // supply both attachments before the first editor overlay.
            return 1n;
        },
        wgpu_viewport: (_ctx, x, y, w, h) => {
            vpX = Number(x);
            vpY = Number(y);
            vpW = Number(w);
            vpH = Number(h);
            applyViewport();
            return 1n;
        },
        wgpu_state: (_ctx, kindBig, valBig) => {
            const k = Number(kindBig);
            const v = Number(valBig) !== 0 ? 1 : 0;
            if (k === 0) state.blend = v;
            else if (k === 1) state.depthTest = v;
            else if (k === 2) state.depthWrite = v;
            else if (k === 3) state.depthLequal = v;
            else if (k === 4) state.cull = v;
            else if (k === 5) state.frontCcw = v;
            return 1n;
        },
        wgpu_bind_program: (_ctx, progIdBig) => {
            activeProgram = Number(progIdBig);
            return 1n;
        },
        wgpu_bind_block: (_ctx, bindingBig, dataPtr, bytesBig) => {
            const bytes = Number(bytesBig);
            if (!dataPtr || bytes <= 0) return 0n;
            const aligned = (bytes + 255) & ~255;
            if (uniformCursor + aligned > uniformCapacity) {
                return 0n;
            }
            const offset = uniformCursor;
            uniformCursor += aligned;
            const src = getU8().subarray(Number(dataPtr), Number(dataPtr) + bytes);
            device.queue.writeBuffer(uniformBuffer, offset, src);
            boundBlocks.set(Number(bindingBig), { offset, size: bytes });
            return 1n;
        },
        wgpu_bind_texture: (_ctx, unitBig, texIdBig) => {
            boundTextures.set(Number(unitBig), Number(texIdBig));
            return 1n;
        },
        wgpu_draw: (_ctx, vaoIdBig, modeBig, firstBig, countBig) => {
            const count = Number(countBig);
            if (count <= 0) return 1n;
            const prog = programs.get(activeProgram);
            if (!prog) return 0n;
            const vao = vaos.get(Number(vaoIdBig));
            const mode = Number(modeBig);
            const topology = TOPOLOGIES[mode] || "triangle-list";
            const first = Number(firstBig);

            const isPointQuad = mode === 0 && prog.hasPointQuad;
            let vpOffset = 0;
            if (isPointQuad) {
                if (uniformCursor + 256 > uniformCapacity) return 0n;
                vpOffset = uniformCursor;
                uniformCursor += 256;
                const vw = vpW > 0 ? vpW : canvas.width;
                const vh = vpH > 0 ? vpH : canvas.height;
                device.queue.writeBuffer(uniformBuffer, vpOffset, new Float32Array([vw, vh, 0, 0]));
            }

            const p = ensurePass();
            const pipe = getPipeline(prog, vao, topology, isPointQuad, mode === 2);
            p.setPipeline(pipe);
            const bg = buildBindGroup(prog, isPointQuad, vpOffset);
            if (bg) p.setBindGroup(0, bg);
            if (vao && vao.bufferId) {
                const buf = buffers.get(vao.bufferId);
                if (!buf || !buf.gpu) return 0n;
                buf.usedInFrame = true;
                p.setVertexBuffer(0, buf.gpu);
                if (prog.vsLocations.some((loc) => !vao.attrs.some((a) => a.loc === loc))) {
                    p.setVertexBuffer(1, dummyZeroBuffer);
                }
            } else if (prog.vsLocations.length > 0) {
                p.setVertexBuffer(0, dummyZeroBuffer);
            }
            if (isPointQuad) {
                p.draw(6, count, 0, first);
            } else if (mode === 2) {
                const ib = ensureLoopIndexBuffer(first, count);
                p.setIndexBuffer(ib.buffer, "uint32", ib.offset, ib.size);
                p.drawIndexed(count + 1);
            } else {
                p.draw(count, 1, first, 0);
            }
            return 1n;
        },
        wgpu_finish: () => {
            if (!frameActive) return 1n;
            if (!pass && !sceneDepth) ensurePass();
            if (pass) {
                pass.end();
                pass = null;
            }
            if (encoder) {
                device.queue.submit([encoder.finish()]);
                encoder = null;
            }
            for (const b of frameRetiredBuffers) b.destroy();
            for (const t of frameRetiredTextures) t.destroy();
            frameRetiredBuffers = [];
            frameRetiredTextures = [];
            frameActive = false;
            return 1n;
        },
    };

    return {
        procs,
        useSceneDepth(view) {
            if (!frameActive || pass || !view) throw Error("Invalid WebGPU scene pass order");
            sceneDepth = view;
        },
    };
}
