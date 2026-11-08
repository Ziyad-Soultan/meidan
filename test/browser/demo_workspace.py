"""Read-only Chromium check of the seeded Meidan project demo.

Does not create projects, edit tasks, run checks, approve, or publish.
The application has no Python runtime dependency; this is a test harness.
"""
import json
import os
from collections import Counter
from pathlib import Path
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright

base = os.environ.get("MEIDAN_URL", "http://127.0.0.1:4140").rstrip("/")
output = Path(os.environ.get("MEIDAN_BROWSER_OUTPUT", str(Path.home() / ".hermes/cache/scratch/meidan-demo-preview")))
output.mkdir(parents=True, exist_ok=True)
fixture = json.loads((Path(__file__).resolve().parents[1] / "fixtures/meidan_demo.json").read_text())
private_env = Path(os.environ.get("MEIDAN_ENV_FILE", str(Path.home() / ".local/share/meidan/local.env")))
values = dict(line.split("=", 1) for line in private_env.read_text().splitlines() if line and not line.startswith("#"))
token = values["MEIDAN_OWNER_TOKEN"]


def capture(page, name):
    page.evaluate("window.scrollTo(0, 0)")
    page.screenshot(path=str(output / name), full_page=True)


with sync_playwright() as pw:
    owner = pw.request.new_context(base_url=base, extra_http_headers={"Authorization": "Bearer " + token})
    response = owner.get("/api/state")
    assert response.status == 200
    state = response.json()
    project = next(r for r in state["records"] if r["kind"] == "project" and r["title"] == fixture["project"]["title"])
    tasks = [r for r in state["records"] if r["kind"] == "task" and r["fields"].get("project_id") == project["id"]]
    docs = [r for r in state["records"] if r["kind"] == "document" and project["id"] in [r["fields"].get("project_id"), *r["fields"].get("project_ids", [])]]
    documents = {r["title"]: r for r in docs}
    draft_by_document = {d["target_id"]: d for d in state["drafts"] if d["task_id"] in {t["id"] for t in tasks}}
    assert len(tasks) == len(fixture["tasks"])
    assert set(fixture["documents"]) <= set(documents)
    statuses = Counter(t["fields"]["status"] for t in tasks)
    browser = pw.chromium.launch()
    context = browser.new_context(viewport={"width": 1600, "height": 1100})
    errors, foreign_requests = [], []
    page = context.new_page()
    page.on("pageerror", lambda error: errors.append(str(error)))
    context.on("request", lambda request: foreign_requests.append(request.url) if urlparse(request.url).hostname not in {"127.0.0.1", "localhost"} else None)
    page.goto(base + "/login")
    expect(page.locator("h1")).to_have_text("Owner access")
    assert "YOUR WORK, WITH A CLEARER VIEW" not in page.locator("body").inner_text()
    page.locator("#owner-token").fill(token)
    page.locator("#login-form button[type=submit]").click()
    page.locator("[data-phx-main].phx-connected").wait_for()
    page.get_by_role("button", name=project["title"], exact=True).click()
    expect(page.locator(".page-heading h1")).to_have_text("Board")
    expect(page.locator(".page-heading p")).to_have_count(0)
    expect(page.locator("#board .task-card")).to_have_count(len(tasks))
    for index, status in enumerate(["open", "in_progress", "review", "done"]):
        expect(page.locator(".board-column").nth(index).locator(".task-card")).to_have_count(statuses[status])
    assert "The final say stays with you" not in page.locator("body").inner_text()
    capture(page, "board.png")
    page.locator("#nav-documents").click()
    expect(page.locator(".page-heading h1")).to_have_text("Documents")
    expect(page.locator(".document-list > button")).to_have_count(len(docs))
    page.locator("#document-" + documents[next(iter(fixture["documents"]))]["id"]).click()
    expect(page.locator("#published-document")).to_contain_text("Demo workspace")
    page.locator("#document-" + documents["Task model"]["id"]).click()
    headings = [line.lstrip("#").strip() for line in documents["Task model"]["body"].splitlines() if line.startswith(("# ", "## ", "### "))]
    for heading in headings[:3]:
        expect(page.locator("#published-document").get_by_role("heading", name=heading, exact=True)).to_be_visible()
    page.locator("#nav-reviews").click()
    expect(page.locator(".page-heading h1")).to_have_text("Reviews")
    checked = draft_by_document[documents["Task model"]["id"]]
    page.locator("#draft-" + checked["id"]).click()
    expect(page.locator("#evidence .check-pass")).to_have_count(4)
    if checked["status"] == "published":
        expect(page.locator("#approve-button")).to_be_disabled()
        assert documents["Task model"]["version"] >= checked["published_version"]
        revision = owner.get(f"/api/records/{checked['target_id']}/revisions/{checked['published_version']}")
        assert revision.status == 200 and revision.json()["body"] == checked["body"]
    else:
        expect(page.locator("#approve-button")).to_be_enabled()
    expect(page.locator("#publish-button")).to_be_disabled()
    expect(page.locator("#trace-list")).to_contain_text("Demo review note")
    capture(page, "review.png")
    stale = draft_by_document[documents["Milestone plan"]["id"]]
    page.locator("#draft-" + stale["id"]).click()
    expect(page.locator("#stale-warning")).to_contain_text("Inputs changed")
    expect(page.locator("#approve-button")).to_be_disabled()
    capture(page, "stale-inputs.png")
    unchecked = draft_by_document[documents["Agent connection guide"]["id"]]
    page.locator("#draft-" + unchecked["id"]).click()
    expect(page.locator("#evidence")).to_contain_text("No checks run")
    expect(page.locator("#approve-button")).to_be_disabled()
    page.locator("#nav-calendar").click()
    expect(page.locator(".page-heading h1")).to_have_text("Calendar")
    visible_dates = set(page.locator(".calendar-day").evaluate_all("days => days.map(day => day.dataset.date)"))
    expected_visible = sum(t["effective_due_date"] in visible_dates for t in tasks)
    expect(page.locator(".calendar-task")).to_have_count(expected_visible)
    capture(page, "calendar.png")
    page.locator("#nav-board").click()
    for width in [900, 390]:
        page.set_viewport_size({"width": width, "height": 1100})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), f"Overflow at {width}px"
        capture(page, f"board-{width}.png")
    assert not errors, errors
    assert not foreign_requests, foreign_requests
    # Explicitly read back reviews to establish that inspection did not approve/publish.
    for draft in [checked, stale, unchecked]:
        response = owner.get("/api/drafts/" + draft["id"])
        assert response.status == 200
        current = response.json()["draft"]
        assert (current["status"], current["version"], current["approval"]) == (draft["status"], draft["version"], draft["approval"])
    report = {"status": "passed", "project_id": project["id"], "project": project["title"], "tasks": len(tasks),
              "documents": len(docs), "drafts": len(draft_by_document), "statuses": dict(statuses),
              "browser_errors": errors, "third_party_requests": foreign_requests,
              "inspection_was_read_only": True, "screenshots": str(output)}
    (output / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    browser.close()
