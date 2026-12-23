#!/usr/bin/env python3
"""Raise PuppyCAD WASM linear memory ceiling from 1 GiB (16384 pages) to ~2 GiB (32767 pages)."""

import pathlib
import sys

OLD_PAGES = 16384
OLD_PAGES_BYTES = bytes.fromhex("808001")
NEW_PAGES = 32767
NEW_PAGES_BYTES = bytes.fromhex("ffff01")
NEW_LIMIT_BYTES = NEW_PAGES * 65536  # 2,147,418,112 (< 2 GiB, positive signed i32)

OLD_LIMIT_OP = bytes.fromhex("428080808004")  # i64.const 1073741824
NEW_LIMIT_OP = bytes.fromhex("428080fcff07")  # i64.const 2147418112


def read_uleb(buf: bytes, pos: int) -> tuple[int, int, int]:
    val = shift = 0
    start = pos
    while True:
        b = buf[pos]
        pos += 1
        val |= (b & 0x7F) << shift
        if not (b & 0x80):
            return val, start, pos
        shift += 7


def decode_sleb(buf: bytes) -> int:
    val = shift = 0
    b = 0
    for b in buf:
        val |= (b & 0x7F) << shift
        shift += 7
        if not (b & 0x80):
            break
    if shift < 64 and (b & 0x40):
        val |= -(1 << shift)
    return val


def patch_wasm(src: bytes) -> bytes:
    if src[:8] != b"\x00asm\x01\x00\x00\x00":
        raise RuntimeError("Invalid WASM magic/version header")
    if decode_sleb(NEW_LIMIT_OP[1:]) != NEW_LIMIT_BYTES:
        raise RuntimeError("Internal SLEB128 constant mismatch")
    if decode_sleb(OLD_LIMIT_OP[1:]) != OLD_PAGES * 65536:
        raise RuntimeError("Internal old SLEB128 constant mismatch")

    out = bytearray(src)
    patched_mem = False
    patched_alloc = False
    pos = 8
    while pos < len(out):
        sid = out[pos]
        pos += 1
        slen, _, pos = read_uleb(out, pos)
        end = pos + slen
        if end > len(out):
            raise RuntimeError(f"Truncated WASM section {sid} at offset {pos}")
        if sid == 5:
            cnt, _, p = read_uleb(out, pos)
            if cnt != 1:
                raise RuntimeError(f"Expected 1 WASM memory entry, found {cnt}")
            flags = out[p]
            p += 1
            init_pages, _, p = read_uleb(out, p)
            max_pages, max_start, max_end = read_uleb(out, p)
            raw_max = bytes(out[max_start:max_end])
            if flags != 1 or max_pages != OLD_PAGES or raw_max != OLD_PAGES_BYTES:
                raise RuntimeError(
                    f"Unexpected WASM memory limits: flags={flags} init={init_pages} "
                    f"max={max_pages} raw={raw_max.hex()}"
                )
            out[max_start:max_end] = NEW_PAGES_BYTES
            patched_mem = True
        elif sid == 10:
            cnt, _, p = read_uleb(out, pos)
            if cnt <= 0:
                raise RuntimeError("Empty WASM code section")
            last_start = last_end = 0
            for i in range(cnt):
                flen, _, p = read_uleb(out, p)
                if i == cnt - 1:
                    last_start, last_end = p, p + flen
                p += flen
            if p != end:
                raise RuntimeError("WASM code section length mismatch")
            body = bytes(out[last_start:last_end])
            hits = []
            idx = 0
            while True:
                k = body.find(OLD_LIMIT_OP, idx)
                if k < 0:
                    break
                hits.append(k)
                idx = k + len(OLD_LIMIT_OP)
            if len(hits) != 2:
                raise RuntimeError(
                    f"Expected exactly 2 allocator limit ops in last WASM func, found {len(hits)}: {hits}"
                )
            for h in hits:
                out[last_start + h : last_start + h + len(OLD_LIMIT_OP)] = NEW_LIMIT_OP
            patched_alloc = True
        pos = end

    if not patched_mem:
        raise RuntimeError("WASM memory section (id=5) not found")
    if not patched_alloc:
        raise RuntimeError("WASM code section (id=10) not found")
    return bytes(out)


def main() -> int:
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <puppycad.wasm>", file=sys.stderr)
        return 2
    path = pathlib.Path(sys.argv[1])
    patched = patch_wasm(path.read_bytes())
    path.write_bytes(patched)
    print(f"Patched {path}: max={NEW_PAGES} pages ({NEW_LIMIT_BYTES:,} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
