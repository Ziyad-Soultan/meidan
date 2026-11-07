# Plain UI copy and Meidan demo

## Scope

Keep the existing layout. Remove promotional headings, repeated subtitles, and decorative captions. Preserve actual revision, attribution, permission, and stale-input information. Seed an isolated, explicitly labelled demo using this project; preserve existing workspace records. Discuss richer tasks, people, project-scoped tags, and mentions without implementing them in this pass.

## 1. Copy regression tests

Modify `test/meidan_web/live/workspace_live_test.exs` to require plain view names, no heading subtitles, a functional empty state, and no login slogans. Run it RED before editing the templates.

## 2. Copy implementation

Edit `lib/meidan_web/live/workspace_live.ex`, its HEEx template, and `controllers/session_html/login.html.heex`. Keep IDs, events, layout, permissions, and review behavior unchanged. Run `mix format`, compilation with warnings as errors, and ExUnit. Record the UI writing rule in `docs/ui-writing.md`. The optional protected AGENTS.md link was not applied because its approval prompt timed out.

## 3. Demo data

Use authenticated HTTP to create a separate `Meidan · demo` project. Include realistic tasks across every existing status, useful project documents, current proposals, and one deliberately stale proposal. Label dates, owners, and unfinished work as demo scenarios rather than actual commitments or account membership. Leave proposals unapproved. Read back the exact project, records, and review states; do not edit or delete existing projects.

## 4. Verify and deliver

Build the packaged app and exercise the populated board, documents, current/stale reviews, and plain headings in Chromium. Verify core behavior with ExUnit and the read-only demo browser check; avoid creating more throwaway workspaces during a copy-only update. Commit only source/tests/docs, read back private GitHub, and sync the same source commit to the clean Samba checkout without changing share policy. Discuss next product priorities and lessons without quietly building task/tag/user features.
