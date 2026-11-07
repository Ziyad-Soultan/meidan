# Meidan project demo

Select **Meidan · demo** in the project sidebar. Existing projects were preserved. The dataset is based on the real prototype and proposed next work, but task statuses, dates, and assignee labels are illustrative.

## Board and documents

There are 14 tasks: 5 to do, 2 in progress, 3 in review, and 4 done. Topics include the shipped review lifecycle/worktrees/release, people and task assignment, project-scoped tags, mentions, an agent connection, backup/restore, exports, and credential scope.

Four documents describe the project brief, current/proposed task model, current/proposed agent interface, and a milestone planning exercise. The Done cards reflect first-slice capabilities; the other cards are example future work, not implementations or real assigned commitments.

## Reviews to inspect

- **Task model:** current inputs and four passing server checks. Inspect the proposed fields, real assignees, project tags, and mentions. Approval remains a human action.
- **Agent connection guide:** a draft with no checks yet. It separates working HTTP access from a proposed cross-client handoff.
- **Milestone plan:** deliberately stale after the shared demo date changed. Board/calendar references use the new date; the draft retains its pinned original until explicitly refreshed.

No proposal was approved or published by the seed. The connection named `Demo setup (not a provider run)` was used to attribute proposals, then revoked. Review notes are labelled as demo notes. No provider executed and no notifications were sent.

## Current limitations

Task owners are text labels. Real workspace members, typed assignees, project tags, task comments/mentions, custom columns, and priority controls are not implemented. The task-model proposal is there to discuss these decisions rather than pretend the controls already exist.

`test/fixtures/meidan_demo.json` records the illustrative dataset, not credentials or live IDs. There is no general JSON importer yet; this instance was seeded through the owner-authorized HTTP interface.

The read-only browser check is:

```sh
uv run --with playwright==1.64.1 python test/browser/demo_workspace.py
```

It uses the private local environment file and does not add another project or alter the three review scenarios. Screenshots/report are saved under the configured scratch directory.
