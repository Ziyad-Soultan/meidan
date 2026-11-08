"""Real-browser acceptance test. This is a test client, not a model integration.

Run against a disposable/local Meidan instance. Creates its own project; never
clears existing records. Requires Playwright Chromium and an owner credential.
The application itself has no Python runtime dependency.
"""
import json
import os
import re
import uuid
from pathlib import Path
from urllib.parse import urlparse

from playwright.sync_api import expect, sync_playwright

BASE = os.environ.get("MEIDAN_URL", "http://127.0.0.1:4140").rstrip("/")
OUTPUT = Path(os.environ.get("MEIDAN_BROWSER_OUTPUT", str(Path.home() / ".hermes/cache/scratch/meidan-browser")))
OUTPUT.mkdir(parents=True, exist_ok=True)
TOKEN = os.environ.get("MEIDAN_OWNER_TOKEN")
if not TOKEN:
    private_env = Path(os.environ.get("MEIDAN_ENV_FILE", str(Path.home() / ".local/share/meidan/development.env")))
    values = dict(line.split("=", 1) for line in private_env.read_text().splitlines() if line and not line.startswith("#"))
    TOKEN = values["MEIDAN_OWNER_TOKEN"]
TITLE = "Review storyboard " + uuid.uuid4().hex[:8]
BEFORE = "# Launch invitation\n\nWe launch on December 1, 2026.\n\nA place to begin.\n"
PROPOSED = "# Launch invitation\n\nJoin us on December 1, 2026.\n\nA shared place for thoughtful work.\n"
HUMAN_EDIT = PROPOSED + "\nA human review note that must survive a live update.\n"
FINAL = "# Launch invitation\n\nJoin us on December 8, 2026.\n\nA shared place for thoughtful work.\n"


def login(context):
    page = context.new_page()
    page.goto(BASE + "/login")
    page.locator("#owner-token").fill(TOKEN)
    page.locator("#login-form button[type=submit]").click()
    expect(page.locator("#workspace")).to_be_visible()
    page.locator("[data-phx-main].phx-connected").wait_for()
    return page


def call(client, method, path, body=None, status=200):
    response = getattr(client, method)(path, data=body) if body is not None else getattr(client, method)(path)
    assert response.status == status, f"{method} {path}: {response.status} {response.text()[:1000]}"
    return response.json()


def modal_submit(page):
    page.locator("#record-form button[type=submit]").click()
    expect(page.locator("#record-modal")).to_have_count(0)


def capture(page, name):
    page.evaluate("window.scrollTo(0, 0)")
    page.screenshot(path=str(OUTPUT / name), full_page=True)


def edit_proposal(page, text):
    if page.locator("#proposal-editor").get_attribute("open") is None:
        page.locator("#proposal-editor summary").click()
    page.locator("#proposal-body").fill(text)
    page.locator("#proposal-form button[type=submit]").click()
    expect(page.locator("#proposal-body")).to_have_value(text)
    expect(page.locator("#proposal-form")).not_to_contain_text("unsaved changes")


with sync_playwright() as pw:
    browser = pw.chromium.launch()
    context = browser.new_context(viewport={"width": 1600, "height": 1050})
    errors, foreign_requests = [], []
    context.on("page", lambda p: p.on("pageerror", lambda error: errors.append(str(error))))
    context.on("request", lambda request: foreign_requests.append(request.url) if urlparse(request.url).hostname not in {"127.0.0.1", "localhost"} else None)
    owner = pw.request.new_context(base_url=BASE, extra_http_headers={"Authorization": "Bearer " + TOKEN})
    page = login(context)
    page.locator("#new-project-button").click()
    page.locator("#record-title").fill(TITLE)
    page.locator("#record-date").fill("2026-12-01")
    modal_submit(page)
    expect(page.locator("#project-form")).to_be_visible()
    page.locator("#new-task-button").click()
    page.locator("#record-title").fill("Refresh the launch invitation")
    page.locator("#record-owner").fill("Reviewer")
    page.locator("#record-acceptance").fill("Use the current launch date and keep the invitation clear.")
    modal_submit(page)
    page.locator("#nav-documents").click()
    page.get_by_role("button", name="+ New document", exact=True).click()
    page.locator("#record-title").fill("Launch invitation")
    page.locator("#record-body").fill(BEFORE)
    modal_submit(page)
    state = call(owner, "get", "/api/state")
    project = next(r for r in state["records"] if r["kind"] == "project" and r["title"] == TITLE)
    task = next(r for r in state["records"] if r["kind"] == "task" and project["id"] in [r["fields"].get("project_id"), *r["fields"].get("project_ids", [])])
    document = next(r for r in state["records"] if r["kind"] == "document" and project["id"] in [r["fields"].get("project_id"), *r["fields"].get("project_ids", [])])
    credential = call(owner, "post", "/api/tokens", {"name": "Browser smoke client (not an LLM)"}, 201)
    agent = pw.request.new_context(base_url=BASE, extra_http_headers={"Authorization": "Bearer " + credential["token"]})
    draft = call(agent, "post", "/api/drafts", {"task_id": task["id"], "target_id": document["id"], "body": PROPOSED}, 201)
    assert draft["created_by"]["id"] == credential["id"]
    draft_path = "/api/drafts/" + draft["id"]
    call(agent, "post", draft_path + "/approve", {"expected_version": 1}, 403)
    call(agent, "post", draft_path + "/publish", {"expected_version": 1}, 403)
    page.locator("#nav-reviews").click()
    page.locator("#draft-" + draft["id"]).click()
    expect(page.locator("#split-diff .inline-change").first).to_be_visible()
    diff_font = page.locator("#split-diff code").first.evaluate("el => parseFloat(getComputedStyle(el).fontSize)")
    assert diff_font >= 12, f"Review text is too small: {diff_font}px"
    expect(page.locator("#approve-button")).to_be_disabled()
    capture(page, "01-proposal.png")
    page.locator("#proposal-editor summary").click()
    page.locator("#proposal-body").fill(HUMAN_EDIT)
    expect(page.locator("#proposal-form")).to_contain_text("unsaved changes")
    second_context = browser.new_context(viewport={"width": 1440, "height": 1000})
    second = login(second_context)
    second.get_by_role("button", name=TITLE, exact=True).click()
    second.locator("#launch-date").fill("2026-12-08")
    second.locator("#project-form button[type=submit]").click()
    expect(second.locator("#board [data-due='2026-12-08']")).to_be_visible()
    capture(second, "02-linked-board.png")
    second.locator("#nav-calendar").click()
    expect(second.locator("#calendar [data-date='2026-12-08']")).to_contain_text("Refresh the launch invitation")
    capture(second, "03-linked-calendar.png")
    expect(page.locator("#stale-warning")).to_contain_text("Inputs changed")
    expect(page.locator("#proposal-body")).to_have_value(HUMAN_EDIT)
    expect(page.locator("#approve-button")).to_be_disabled()
    capture(page, "04-stale-inputs.png")
    page.locator("#input-" + project["id"]).click()
    expect(page.locator("#detail-panel")).to_contain_text("2026-12-01")
    page.get_by_role("button", name="Close inspection").click()
    page.locator("#proposal-form button[type=submit]").click()
    expect(page.locator("#proposal-form")).not_to_contain_text("unsaved changes")
    page.locator("#refresh-inputs").click()
    expect(page.locator("#stale-warning")).to_have_count(0)
    expect(page.locator("#proposal-body")).to_have_value(HUMAN_EDIT)
    edit_proposal(page, FINAL)
    page.locator("#diff-unified").click()
    expect(page.locator("#unified-diff")).to_contain_text("December 8, 2026")
    page.locator("#diff-preview").click()
    expect(page.locator("#rendered-diff section").nth(1)).to_contain_text("December 8, 2026")
    capture(page, "05-outcome.png")
    page.locator("#diff-split").click()
    page.locator("#checks-button").click()
    expect(page.locator("#evidence .check-pass")).to_have_count(4)
    expect(page.locator("#approve-button")).to_be_enabled()
    expect(page.locator("#publish-button")).to_be_disabled()
    page.locator("#comment-text").fill("Date checked against project revision 2. Ready to publish.")
    page.locator("#comment-form button[type=submit]").click()
    expect(page.locator("#trace-list")).to_contain_text("Date checked against project revision 2")
    page.locator("#approve-button").click()
    expect(page.locator("#publish-button")).to_be_enabled()
    capture(page, "06-reviewed.png")
    page.locator("#publish-button").click()
    expect(page.locator(".published-banner")).to_contain_text("document revision 2")
    expect(page.locator("#publish-button")).to_be_disabled()
    capture(page, "07-published.png")
    final_document = call(owner, "get", "/api/records/" + document["id"])
    assert final_document["body"] == FINAL and final_document["version"] == 2
    review = call(owner, "get", draft_path)
    events = call(owner, "get", "/api/events?entity_id=" + draft["id"])
    publications = [e for e in events if e["kind"] == "draft.published"]
    assert len(publications) == 1
    assert publications[0]["details"]["git_merged"] is False
    assert publications[0]["details"]["deployed"] is False
    assert publications[0]["details"]["approval"]["digest"] == review["draft"]["digest"]
    assert events[0]["actor"]["id"] == credential["id"]
    assert review["draft"]["context"][project["id"]]["version"] == 2
    original = call(owner, "get", f"/api/records/{project['id']}/revisions/1")
    assert original["fields"]["launch_date"] == "2026-12-01"
    exported = context.request.get(f"{BASE}/documents/{document['id']}/export")
    assert exported.status == 200 and exported.text() == FINAL
    for width in [900, 390]:
        page.set_viewport_size({"width": width, "height": 1000})
        assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), f"Page overflow at width {width}"
        capture(page, f"08-width-{width}.png")
    call(owner, "delete", "/api/tokens/" + credential["id"])
    call(agent, "get", "/api/state", status=401)
    assert not errors, errors
    assert not foreign_requests, foreign_requests
    report = {"status": "passed", "project_id": project["id"], "task_id": task["id"], "document_id": document["id"],
              "draft_id": draft["id"], "published_revision": final_document["version"], "trace_events": len(events),
              "browser_errors": errors, "third_party_requests": foreign_requests, "screenshots": str(OUTPUT),
              "agent_client": "Deterministic HTTP test client, not an LLM", "git_merged": False, "deployed": False}
    (OUTPUT / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    browser.close()
