"""Real Chromium checks for the shared vault and task checkpoint.

Creates two marked verification pages; edits only the separately seeded vault demo.
Leaves its skill proposal unapproved. Does not call a model or open external links.
"""
import io
import json
import os
import re
import uuid
import zipfile
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect

BASE=os.environ.get("MEIDAN_URL","http://127.0.0.1:4140").rstrip("/")
OUTPUT=Path(os.environ.get("MEIDAN_BROWSER_OUTPUT",str(Path.home()/".hermes/cache/scratch/meidan-vault-preview")))
OUTPUT.mkdir(parents=True,exist_ok=True)
ENV=Path(os.environ.get("MEIDAN_ENV_FILE",str(Path.home()/".local/share/meidan/local.env")))
values=dict(line.split("=",1) for line in ENV.read_text().splitlines() if line and not line.startswith("#"))
TOKEN=values["MEIDAN_OWNER_TOKEN"]
seed=json.loads((Path.home()/".hermes/cache/scratch/meidan-vault-seed.json").read_text())
suffix=uuid.uuid4().hex[:8]

def capture(page,name):
    page.evaluate("window.scrollTo(0,0)")
    page.screenshot(path=str(OUTPUT/name),full_page=True)

def ready(page,path):
    page.goto(BASE+path)
    page.locator("[data-phx-main].phx-connected").wait_for()

def api(client,method,path,body=None,status=200):
    response=getattr(client,method)(path,data=body) if body is not None else getattr(client,method)(path)
    assert response.status==status,(method,path,response.status)
    return response.json()

with sync_playwright() as pw:
    owner=pw.request.new_context(base_url=BASE,extra_http_headers={"Authorization":"Bearer "+TOKEN})
    initial=api(owner,"get","/api/state")
    by_id={r["id"]:r for r in initial["records"]}
    teammate=next(r for r in initial["records"] if r["kind"]=="member" and r["fields"]["handle"]=="demo-teammate")
    browser=pw.chromium.launch()
    context=browser.new_context(viewport={"width":1600,"height":1100})
    errors,foreign=[],[]
    context.on("page",lambda p:p.on("pageerror",lambda e:errors.append(str(e))))
    context.on("request",lambda r:foreign.append(r.url) if urlparse(r.url).hostname not in {"127.0.0.1","localhost"} else None)
    page=context.new_page()
    page.goto(BASE+"/login")
    page.locator("#owner-token").fill(TOKEN)
    page.locator("#login-form button[type=submit]").click()
    page.locator("[data-phx-main].phx-connected").wait_for()
    ready(page,"/vault/"+seed["index_id"])
    expect(page.locator(".vault-reader-header h2")).to_have_text("Meidan index")
    expect(page.locator("#vault-page-body a")).to_have_count(9)
    assert page.locator("#page-reference").input_value()=="meidan://pages/"+seed["index_id"]
    capture(page,"vault-index.png")
    page.locator("#nav-vault-skills").click()
    expect(page.locator(".page-heading h1")).to_have_text("Skills")
    expect(page.locator(".vault-row")).to_have_count(3)
    page.locator(f".vault-row[href='/vault/{seed['skills'][0]}']").click()
    expect(page.locator("#vault-page-body")).to_contain_text("Procedure")
    capture(page,"skills.png")
    page.locator("#nav-vault-agents").click()
    expect(page.locator(".page-heading h1")).to_have_text("Agents")
    expect(page.locator(".vault-row")).to_have_count(2)
    page.locator(f".vault-row[href='/vault/{seed['agents'][0]}']").click()
    expect(page.locator("#vault-page-body")).to_contain_text("does not replace your host identity")
    capture(page,"agents.png")
    ready(page,"/vault/map?focus="+seed["index_id"])
    assert page.locator(".map-node").count()>8
    assert page.locator("#map-focus").input_value()==seed["index_id"]
    capture(page,"map.png")
    page.locator("#map-focus").select_option(seed["skills"][0])
    expect(page).to_have_url(re.compile("focus="+seed["skills"][0]))
    assert page.locator(".map-node").count()<20
    # Publish a new page through the actual editor, not through a fake API response.
    ready(page,"/vault")
    page.locator("#vault-new-page").click()
    title="Browser guide "+suffix
    body="# Browser guide\n\n[Meidan index](meidan://pages/"+seed["index_id"]+")\n\n<script>window.__meidan_unsafe=1</script>\n\n![remote image](https://example.com/tracker.png)\n"
    page.locator("#page-title").fill(title)
    page.locator("input[name='page[folder]']").fill("Verification")
    page.locator("input[name='page[aliases]']").fill("Previous guide "+suffix)
    page.locator("#page-body").fill(body)
    page.locator("#vault-page-form button[type=submit]").click()
    expect(page.locator(".vault-reader-header h2")).to_have_text(title)
    page_id=page.url.rsplit("/",1)[1]
    doc=api(owner,"get","/api/records/"+page_id)
    assert doc["body"]==body and doc["version"]==1
    assert page.evaluate("window.__meidan_unsafe") is None
    expect(page.locator("#vault-page-body img")).to_have_count(0)
    peer=api(owner,"post","/api/records",{"kind":"document","title":"Browser index "+suffix,"body":"[Guide](meidan://pages/"+page_id+")","fields":{"folder":"Verification"}},status=201)
    expect(page.locator(f"#vault-backlinks a[href='/vault/{peer['id']}']")).to_be_visible()
    page.locator("#vault-edit").click()
    page.locator("#page-title").fill(title+" renamed")
    page.locator("#vault-page-form button[type=submit]").click()
    expect(page.locator(".vault-reader-header h2")).to_have_text(title+" renamed")
    assert page.url.endswith(page_id)
    ready(page,"/vault/"+peer["id"])
    expect(page.locator(".vault-relations a[href='/vault/"+page_id+"']")).to_contain_text("renamed")
    ready(page,"/vault")
    page.locator("#vault-query").fill("Previous guide "+suffix)
    expect(page.locator(".vault-row")).to_have_count(1)
    page.locator(".vault-row").click()
    page.locator("#vault-edit").click()
    unsaved="# Human draft\n\nRetain this unsaved browser edit."
    page.locator("#page-body").fill(unsaved)
    page.locator("#page-title").focus()
    current=api(owner,"get","/api/records/"+page_id)
    other="# Published elsewhere\n\nAnother writer saved this revision."
    api(owner,"patch","/api/records/"+page_id,{"expected_version":current["version"],"body":other})
    expect(page.locator("#page-incoming")).to_be_visible()
    expect(page.locator("#page-body")).to_have_value(unsaved)
    page.locator("#vault-page-form button[type=submit]").click()
    expect(page.locator("#page-body")).to_have_value(unsaved)
    assert api(owner,"get","/api/records/"+page_id)["body"]==other
    # The conflict is deliberate. Discard only this test's local buffer before navigating.
    page.on("dialog",lambda d:d.accept())
    ready(page,"/tasks/"+seed["tasks"][0])
    page.locator("select[name='task[priority]']").select_option("urgent")
    page.locator("#task-description").fill("Illustrative task. Browser verification exercised saved task fields, links, checklist and mentions.")
    page.locator("#task-checklist-form input").fill("Browser verification completed")
    page.locator("#task-checklist-form button").click()
    expect(page.locator(".checklist-row").filter(has_text="Browser verification completed").last).to_be_visible()
    page.locator("select[name='link[target_id]']").select_option(page_id)
    page.locator("input[name='link[label]']").fill("Verification guide")
    page.locator("#task-link-form button").click()
    expect(page.locator(f"#task-links a[href='/vault/{page_id}']")).to_be_visible()
    before_task=api(owner,"get","/api/records/"+seed["tasks"][0])
    page.locator("#save-task").click()
    expect(page.locator("#task-detail-form .task-save")).to_contain_text("r"+str(before_task["version"]+1))
    expect(page.locator("#task-detail-form")).not_to_contain_text("unsaved changes")
    task=api(owner,"get","/api/records/"+seed["tasks"][0])
    assert task["fields"]["priority"]=="urgent"
    assert any(link.get("target_id")==page_id for link in task["fields"]["links"])
    assert any(item["text"]=="Browser verification completed" for item in task["fields"]["checklist"])
    page.locator("#task-comment").fill("Browser check completed; the linked guide and task fields were saved.")
    page.locator("#task-mentions").select_option(teammate["id"])
    page.locator("#task-comment-form button").click()
    expect(page.locator(f".mention-chip[data-member-id='{teammate['id']}']")).to_be_visible()
    capture(page,"task.png")
    ready(page,f"/?project_id={seed['project_id']}&view=reviews&draft_id={seed['proposal_id']}")
    expect(page.locator("#evidence .check-pass")).to_have_count(5)
    expect(page.locator("#evidence")).to_contain_text("Definition metadata")
    expect(page.locator("#approve-button")).to_be_enabled()
    expect(page.locator("#publish-button")).to_be_disabled()
    capture(page,"skill-review.png")
    proposal=api(owner,"get","/api/drafts/"+seed["proposal_id"])["draft"]
    assert proposal["status"]=="draft" and proposal["approval"] is None
    ready(page,"/vault/"+seed["index_id"])
    exported=context.request.get(BASE+"/vault/export")
    assert exported.status==200
    with zipfile.ZipFile(io.BytesIO(exported.body())) as bundle:
        names=bundle.namelist()
        assert "manifest.json" in names and any(n.endswith("SKILL.md") for n in names)
        assert all(not n.startswith("/") and ".." not in Path(n).parts for n in names)
    for path,label in [("/vault/"+seed["index_id"],"vault"),("/tasks/"+seed["tasks"][0],"task"),("/vault/map?focus="+seed["index_id"],"map")]:
        for width in [900,390]:
            page.set_viewport_size({"width":width,"height":1100})
            ready(page,path)
            assert page.evaluate("document.documentElement.scrollWidth <= window.innerWidth+1"),(label,width)
            if width==390: assert page.locator("#nav-vault-pages").evaluate("e=>getComputedStyle(e).fontSize")=="0px"
            capture(page,f"{label}-{width}.png")
    assert not errors,errors
    assert not foreign,foreign
    result={"status":"passed","created_pages":[page_id,peer["id"]],"task_id":task["id"],"proposal_left_unapproved":True,"real_editor_publish":True,"rename_kept_id":True,"aliases_searchable":True,"backlinks_verified":True,"unsaved_edit_retained_on_conflict":True,"task_links_checklist_mentions_verified":True,"zip_export_verified":True,"viewport_widths":[1600,900,390],"browser_errors":errors,"third_party_requests":foreign,"screenshots":str(OUTPUT)}
    (OUTPUT/"report.json").write_text(json.dumps(result,indent=2)+"\n")
    print(json.dumps(result,indent=2))
    browser.close()
