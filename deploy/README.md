# Deploying PuppyCAD Service + Remote MCP

Pure Flexscript single-host deployment with HTTPS (Caddy), FlexDB persistence, multiplayer SSE, OAuth 2.1 + PKCE + Dynamic Client Registration, scoped Bearer API keys, sandboxed `--mcp-exec` CAD execution, and zero-X11 headless EGL screenshots.

## 1. Build & Start

From the repository root:

```sh
flexscript build && flexscript build --target wasm32

cat > deploy/.env <<'EOF'
DOMAIN=cad.example.com
PUPPYCAD_AUTH_TOKEN=pcad_$(openssl rand -hex 24)
EOF

docker compose -f deploy/docker-compose.yml up -d --build
```

Verify health:

```sh
curl -sS https://cad.example.com/api/health
```

## 2. Create Scoped API Keys

Keep `PUPPYCAD_AUTH_TOKEN` as your admin key. Create per-user or per-agent keys with `POST /api/keys`:

```sh
curl -sS -X POST https://cad.example.com/api/keys \
  -H "Authorization: Bearer $PUPPYCAD_AUTH_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"owner":"alice","name":"ChatGPT","scopes":"projects:read projects:write"}'
```

Revoke a key with `DELETE /api/keys/<prefix>`.

## 3. Connect Clients

- **ChatGPT / Claude.ai (Remote MCP with OAuth 2.1 + PKCE):**
  - MCP URL: `https://cad.example.com/mcp`
  - Discovery endpoints (`/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server`, `/oauth/register`, `/oauth/authorize`, `/oauth/token`) are built in.
  - When prompted by the consent page, paste your PuppyCAD API key (`pcad_...`).
- **Claude Code / Codex / T3 Code / scripts (Bearer API key):**
  - Remote HTTP MCP: `https://cad.example.com/mcp` with header `Authorization: Bearer <pcad_...>`.
  - Or local CLI bridge:
    ```sh
    puppycad --mcp --server https://cad.example.com --project my-robot --token "$PUPPYCAD_TOKEN"
    ```
- **Browser editor:**
  - Open `https://cad.example.com/` and enter your API key when prompted (sets an `HttpOnly; SameSite=Lax; Secure` session cookie).
  - Share read-only views via `POST /api/projects/<slug>/share` or the `cad_share` MCP tool.

## 4. Backups

`puppycad-server` handles `SIGTERM` cleanly via `signalfd4` and flushes FlexDB before exiting. Back up the persistent `/data` volume:

```sh
docker compose -f deploy/docker-compose.yml stop puppycad
docker run --rm -v deploy_puppycad-data:/data:ro -v "$PWD:/backup" debian:bookworm-slim \
  tar czf /backup/puppycad-flexdb-$(date +%F).tar.gz -C /data .
docker compose -f deploy/docker-compose.yml start puppycad
```
