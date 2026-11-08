# Demo walkthrough

## Shared vault checkpoint

1. Open Vault below Projects, then select Meidan index. The same index is associated with both demo projects. Choose Meidan · vault demo in the project filter to hide unrelated verification pages.
2. Open Skills and Agents. There are three shared procedures and two role profiles. Their references and revisions are canonical records, not separate client copies. The profiles do not run agents or grant permissions.
3. Open the index's local map. Change Focus to inspect a page or project. Connections represent explicit references, not semantic similarity.
4. Open Meidan · vault demo on the board. Its five illustrative tasks demonstrate stable directory owners, a separate executor, priority, project tags, checklist, links and comments. Open a card for task detail. These are examples, not release commitments.
5. Inspect the checked shared-skill proposal in Reviews. It has the four mechanical checks and a Definition metadata check. It remains unapproved; publication is a separate owner action.

The sample project and definitions can be added through the real owner HTTP API with `python bin/seed-vault-demo.py`. This optional developer client is not an application dependency. It reuses its existing records without overwriting edits, and records the real IDs under the configured scratch report path.

## Earlier project demo

Meidan · demo began with 14 tasks, four documents and three review scenarios: checked, unchecked and deliberately stale. Existing review/publication edits were preserved rather than reseeded. The shared index is now linked as a fifth document. Older specification pages describe the earlier slice; they were not silently rewritten to announce new capabilities.

`test/fixtures/meidan_demo.json` holds illustrative definitions, not credentials or live IDs. The read-only browser check verifies the current records and leaves their status, versions and approval state unchanged:

```sh
uv run --no-project --with playwright==1.64.1 python test/browser/demo_workspace.py
```

## Verification artifacts

The preview also has explicitly marked Review storyboard projects and Verification pages from real acceptance tests. They are not team projects or commitments. The tests do not erase existing records to produce a clean-looking screenshot.

See [verification](verification.md) for the executed sequences and [Hermes setup](../clients/hermes/README.md) for the first client integration. No actual model/provider ran these demo tasks.
