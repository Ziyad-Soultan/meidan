# Hermes context adapter

This optional client adapter loads the published Meidan catalog for new Hermes sessions. Definitions stay in Meidan; the installed files contain adapter code only. No model provider is contacted by the adapter.

## One-time setup

Use the intended Hermes profile. Resolve its home as `${HERMES_HOME:-$HOME/.hermes}`. The commands below are setup instructions, not changes already applied to a user's active session. Finish the current conversation before changing its MCP/plugin configuration.

1. In Meidan, open Connect an agent and create a context-only connection. Store its token as `MEIDAN_CONTEXT_TOKEN` in the profile's private `.env` or configured secret backend. Keep the owner token out of agent configuration.
2. Copy `meidan_context/` to the profile's `plugins/meidan-context/`. Refuse to overwrite an existing plugin. From the repository root, this stdlib command copies only adapter code and fails if the destination exists:

   ```sh
   python -c 'import os,pathlib,shutil; home=pathlib.Path(os.environ.get("HERMES_HOME",str(pathlib.Path.home()/".hermes"))); shutil.copytree("clients/hermes/meidan_context",home/"plugins/meidan-context",ignore=shutil.ignore_patterns("__pycache__"))'
   ```

3. Register the one server through Hermes's configuration CLI, rather than replacing an existing config file:

   ```sh
   hermes config set mcp_servers.meidan '{"url":"http://127.0.0.1:4140/mcp","headers":{"Authorization":"Bearer ${MEIDAN_CONTEXT_TOKEN}"},"connect_timeout":15,"timeout":20,"sampling":{"enabled":false}}'
   ```

   ```sh
   hermes config set plugins.entries.meidan-context.mcp_allowlist '["meidan"]'
   ```

   ```sh
   hermes plugins enable --no-allow-tool-override meidan-context
   ```

4. Optionally select a profile. Replace `PROFILE_UUID` with the actual UUID from its Meidan Reference field, not the entire URI:

   ```sh
   hermes config set --force plugins.entries.meidan-context.agent_profile_id PROFILE_UUID
   ```

5. Start a fresh Hermes CLI process for first activation. An already-running gateway may require an operator-approved restart to load a newly installed plugin; the CLI proof is not a gateway restart test. After activation, later Meidan publications are picked up by new conversations. Existing conversation prompts remain pinned. Use the documented plugin lifecycle rather than rewriting prior context.[4]

For a remote host, keep the preview bound to loopback and use an SSH tunnel. Corporate HTTPS hosting and authentication are separate work.

## Behavior

The adapter calls `context_bootstrap` through Hermes's native MCP client and its explicit per-plugin server allowlist. It does not create another HTTP client, copy local Skills, run scripts or grant permissions.

Startup contains compact names, descriptions, IDs, revisions and digests, plus the selected profile. Full skill procedures are read through `vault_read(id, version)` when relevant. The complete rendered section must fit the current 4,000-character contract. An oversized, failed, malformed or truncated response produces an explicit not-loaded notice rather than partial instructions. Large catalogs remain available through paginated MCP tools.

The current adapter uses Hermes's `register_system_prompt_section` and `call_mcp` plugin APIs. The runtime integration test exercises those APIs rather than substituting a fake context.

## Verification

From the repository root:

```sh
python -m unittest discover -s test/clients -p 'test_*.py'
```

On a machine with the installed Hermes source/runtime and the seeded local Meidan preview:

```sh
python test/clients/live_context.py
```

The live test activates Hermes's managed runtime before creating credentials, uses a temporary context-local Hermes home, exercises real `AIAgent` startup/native discovery, publishes a new revision of the explicitly marked demo builder profile, and verifies old-session stability and new-session adoption. It makes no model call, leaves the user's live profile untouched, and revokes its credential in `finally`. The profile revision is a real demo edit, not a synthesized API response.

`HERMES_SOURCE`, `MEIDAN_URL`, `MEIDAN_ENV_FILE` and `MEIDAN_SEED_REPORT` override the documented local defaults. A result is not a provider execution benchmark.

## Sources

[4] https://hermes-agent.nousresearch.com/docs/developer-guide/plugins
