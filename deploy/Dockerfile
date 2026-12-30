# Single-host production image for PuppyCAD (pure Flexscript server + headless EGL renderer).
# Build on the host with flexscript build && flexscript build --target wasm32
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    libssl3 \
    libegl1 \
    libgl1 \
    libgl1-mesa-dri \
    libgles2 \
    libsdl2-2.0-0 \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --system --create-home --home-dir /home/puppycad puppycad \
    && mkdir -p /data /app/web \
    && chown -R puppycad:puppycad /data /app

WORKDIR /app
COPY workdir/flexscript/puppycad /app/puppycad
COPY workdir/flexscript/puppycad-server /app/puppycad-server
COPY workdir/flexscript/web/ /app/web/

USER puppycad
ENV HOME=/home/puppycad \
    PUPPYCAD_BIN=/app/puppycad \
    LIBGL_ALWAYS_SOFTWARE=1 \
    GALLIUM_DRIVER=llvmpipe

EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
    CMD ["/bin/sh", "-c", "exec 3<>/dev/tcp/127.0.0.1/8080 && printf 'GET /api/health HTTP/1.1\\r\\nHost: localhost\\r\\nConnection: close\\r\\n\\r\\n' >&3 && grep -q '\"ok\":true' <&3"]

ENTRYPOINT ["/app/puppycad-server"]
CMD ["--host", "0.0.0.0", "--port", "8080", "--db", "/data/puppycad.flexdb", "--web", "/app/web", "--puppycad-bin", "/app/puppycad", "--auth-required"]
