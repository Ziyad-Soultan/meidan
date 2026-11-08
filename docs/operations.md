# Local operations and security

This is a single-owner local prototype. The Compose configuration publishes only `127.0.0.1:4140`. PostgreSQL has no published host port. The application runs as an unprivileged user, with a read-only root filesystem, dropped capabilities, and no-new-privileges. Its workspace volume is writable.

## Install and inspect

Run the two setup commands in [README](../README.md) from the checkout. `bin/setup-env` uses OpenSSL random values and creates a mode-0600 file; it refuses to overwrite existing files. Keep it outside a shared checkout. Build-time dependency and image downloads require internet. Application operation does not require a model provider.

Inspect service state without printing resolved secrets:

```sh
docker compose --env-file "$HOME/.local/share/meidan/local.env" ps
```

Validate configuration with `config --quiet`. Plain `docker compose config` prints interpolated environment secrets, so do not paste its output into chats or tickets. `docker inspect` can expose them too.

For access from another computer, keep the loopback binding and use an SSH local forward to port 4140 on the Docker host. Do not publish the app to the LAN or internet by changing one flag. The HTTP host allowlist is intentionally restricted to localhost/127.0.0.1, and enterprise identity, TLS termination, secure-cookie policy, rate limiting, and tenant isolation need a separate design.

## Durable state

PostgreSQL is authoritative for records, immutable revision snapshots, draft/check/approval state, credential digests, and audit events. A workspace-wide PostgreSQL advisory transaction lock serializes Workspace mutations for this first single-workspace implementation. Expected revisions reject lost updates. PubSub only notifies views; it does not enforce consistency.

The `database` volume holds PostgreSQL data. The `workspace` volume holds app-owned Git repositories and draft worktrees under `/var/lib/meidan`. Treat both as required state. Exporting Markdown is portable document content, not a full workspace backup.

Database transactions do not make filesystem/Git writes atomic. A crash or failed write can leave orphaned worktrees or a file/proposal mismatch. The mismatch blocks approval/publication until explicitly imported and reviewed. There is no automatic orphan cleanup. Do not edit the backing database, repository metadata, or data volumes while the app is running.

## Backup and upgrade

Stop the application before taking a paired PostgreSQL dump and workspace-volume archive. Preserve the private environment separately; never put credentials or unencrypted workspace backups in Git or the Samba source checkout. Restore the workspace at the same container path because Git worktrees contain path relationships.

Startup applies pending database migrations before serving requests. Take a backup and retain the running image before replacement. Use a private mode-0700 backup directory and mode-0600 dump/archive files. Check that `pg_restore --list` accepts the archive and record checksums. The vault checkpoint exercised paired backups and data-preserving replacement, not a full restore or schema rollback. `stop` preserves volumes. Avoid `down --volumes`, `mix ecto.reset` and manual volume removal unless deletion is explicitly intended.

## Trust boundaries

- The browser owner can change shared records, approve and publish. Propose credentials have workspace-wide read/propose access. Context-only credentials read canonical records and published context; drafts/activity and all writes are forbidden. Neither mode has per-project isolation.
- Directory members are stable assignment/mention identities, not teammate logins. Agent profiles are reusable instructions, not authenticated connections or running processes.
- MCP tools are read-only and use POST responses; GET server push is disabled. Revoke a connection to stop subsequent authenticated calls. Configure clients at a new session boundary so old prompts/tool schemas remain stable.
- Owner sessions are stamped against the current installation secret. Rotating it invalidates new HTTP/session checks; restart the app and disconnect existing sessions during rotation.
- Worktrees are organization and review mechanisms, not isolation against another process with filesystem access as the app user. No arbitrary agent or repository code is executed.
- Markdown rendering uses a safe allowlist. Script/event handlers and unsafe link schemes are not executed; external images are placeholders rather than fetched media. It is not full Obsidian/CommonMark compatibility. Private reasoning, arbitrary transcripts and attachment/media ingestion are not included.
- Self-hosting controls storage placement. A Claude/Codex/Copilot client may send retrieved context to its own provider. Fully local inference and network-egress policy are the operator's separate responsibility.

## Development and validation

Use Elixir 1.19/compatible OTP, Git, and PostgreSQL 17. `Dockerfile.dev` provides the container-local toolchain used for this slice. Runtime configuration requires `DATABASE_URL`, `MEIDAN_OWNER_TOKEN`, and `SECRET_KEY_BASE`; test configuration uses a separate database whose name must end in `_test`. Set `TMPDIR` to an app-owned scratch directory when running tools.

Run `mix deps.get`, `mix assets.setup`, and `mix assets.build` before starting a native development server. Then run `mix format --check-formatted`, `MIX_ENV=test mix compile --warnings-as-errors`, and `mix test`. Never point tests at a live workspace database.

Optional browser verification requires Python/uv and Playwright Chromium. These are test dependencies, not application dependencies:

```sh
uv run --with playwright==1.64.1 playwright install chromium
```

```sh
env -u MEIDAN_OWNER_TOKEN MEIDAN_ENV_FILE="$HOME/.local/share/meidan/local.env" uv run --no-project --with playwright==1.64.1 python test/browser/storyboard.py
```

The explicit environment file avoids accidentally using an exported development token against the packaged preview. The harness creates a uniquely named test project and a deterministic HTTP proposal client. It does not call an LLM or erase existing data. The test credential is revoked on successful completion. Screenshots/report go to `~/.hermes/cache/scratch/meidan-browser` by default; `MEIDAN_BROWSER_OUTPUT` overrides the directory. Set `MEIDAN_URL` to override the base address.
