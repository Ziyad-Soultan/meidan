"""Seed a separate, illustrative vault checkpoint through the real owner API.

This is an optional developer/demo client, not part of the Elixir application's runtime.
Existing records are reused by stable identifiers and never overwritten.
"""
import datetime
import json
import os
import uuid
import urllib.error
import urllib.request
from pathlib import Path

BASE = os.environ.get("MEIDAN_URL", "http://127.0.0.1:4140").rstrip("/")
ENV = Path(os.environ.get("MEIDAN_ENV_FILE", str(Path.home()/".local/share/meidan/local.env")))
FOLDER = "Meidan checkpoint"

def run():
    values = dict(line.split("=",1) for line in ENV.read_text().splitlines() if line and not line.startswith("#"))
    token = values["MEIDAN_OWNER_TOKEN"]
    def api(path, method="GET", payload=None):
        request = urllib.request.Request(BASE+path, data=json.dumps(payload).encode() if payload is not None else None,
            headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"},method=method)
        try:
            with urllib.request.urlopen(request,timeout=20) as response:
                return json.loads(response.read())
        except urllib.error.HTTPError as error:
            raise RuntimeError(f"Owner API returned {error.code} for {method} {path}") from None
    before = api("/api/state")
    records = list(before["records"])
    baseline = {r["id"]:r["version"] for r in records}
    def ensure(kind,title,body="",fields=None,match=None):
        fields = fields or {}
        found = [r for r in records if r["kind"]==kind and (match(r) if match else r["title"]==title)]
        if found:
            if len(found)!=1:
                raise RuntimeError("Ambiguous demo identity: "+title)
            return found[0]
        created = api("/api/records","POST",{"kind":kind,"title":title,"body":body,"fields":fields})
        fetched = api("/api/records/"+created["id"])
        assert fetched["title"]==title and fetched["body"]==body
        assert all(fetched["fields"].get(k)==v for k,v in fields.items())
        records.append(fetched)
        return fetched
    def link(page,label=None):
        return f"[{label or page['title']}](meidan://pages/{page['id']})"
    date=(datetime.datetime.now(datetime.timezone.utc).date()+datetime.timedelta(days=7)).isoformat()
    project=ensure("project","Meidan · vault demo","Illustrative checkpoint tasks, not release commitments.",{"launch_date":date})
    old_demo=next((r for r in records if r["kind"]=="project" and r["title"]=="Meidan · demo"),None)
    person=ensure("member","Ziyad",fields={"handle":"ziyad"},match=lambda r:r["fields"].get("handle")=="ziyad")
    teammate=ensure("member","Demo teammate",fields={"handle":"demo-teammate"},match=lambda r:r["fields"].get("handle")=="demo-teammate")
    tags={}
    for name,color in [("vault","#dce9de"),("agents","#e4e1ef"),("review","#eee5ce"),("ui","#dfe9ef")]:
        tags[name]=ensure("tag",name,fields={"project_id":project["id"],"color":color},match=lambda r,name=name:r["title"]==name and r["fields"].get("project_id")==project["id"])
    if old_demo:
        other_tag=ensure("tag","review",fields={"project_id":old_demo["id"],"color":"#eee5ce"},match=lambda r:r["title"]=="review" and r["fields"].get("project_id")==old_demo["id"])
        assert other_tag["id"]!=tags["review"]["id"]
    def page(title,body,collection="pages",projects=None):
        fields={"collection":collection,"folder":FOLDER,"project_ids":projects if projects is not None else [project["id"]]}
        return ensure("document",title,body,fields,match=lambda r:r["title"]==title and r["fields"].get("folder")==FOLDER and r["fields"].get("collection","pages")==collection)
    architecture=page("Vault architecture","""# Vault architecture

PostgreSQL owns canonical records and immutable revisions. Markdown exports are portable content, not another live source of truth.

## Identity and links

A page's UUID is its identity. A folder or title can change without changing that identity. Authored link labels remain authored text; references and backlinks resolve the current target.

A page can be linked to several projects. Project associations organize content; they are not per-project security boundaries in this prototype.

## Search and maps

Text search and explicit links are implemented. Maps show page, task and project relationships. Embeddings, semantic similarity and attachment ingestion are not implemented.
""")
    review=page("Review contract","""# Review contract

Agents propose. The workspace owner reviews, approves and separately publishes.

A draft pins the task, project, target revision and directly linked inputs. Changed inputs make it stale. Refreshing inputs does not rewrite prose. A changed target requires a new draft.

Checks verify mechanics, not factual correctness. Instruction definitions also require valid metadata and skill references. Publication updates Meidan content only. It does not merge repository code or deploy software.

Owner edits made directly in the page editor explicitly publish a new canonical revision. Directory member records do not authenticate an author.
""")
    context=page("Agent context guide","""# Agent context guide

Connect one MCP server to this self-hosted workspace. New Hermes sessions can load the shared catalog through the optional bootstrap adapter.

Read names and descriptions first. Fetch full skill and role definitions by stable ID and the listed published revision. Do not substitute newer instructions halfway through an attempt.

Agent profiles are reusable role definitions. They are not running agents, credentials or permission grants. A context-only connection cannot submit proposals.

## Data handling

Meidan makes no model-provider calls. An external agent can still send retrieved context to its own provider. Local storage alone does not enforce local inference or network-egress policy.

External task links are bookmarks. No Teams, Git repository, or linked page is fetched automatically.
""")
    discussion=page("Checkpoint decisions","""# Checkpoint decisions

These are notes from the Meidan planning conversation, not an imported Teams meeting.

- One shared workspace vault, reusable across projects.
- Directory members with stable IDs; owner-only sign-in remains.
- Accountable human owner separate from the executor.
- Skills and agent profiles declared once in the shared vault.
- Hermes/Astro is the first client integration proof.
- Embeddings, teammate sign-in, corporate repository connections and general code review are later work.
""")
    def definition(name,description,body,skills=None):
        header="---\nname: "+name+"\ndescription: "+json.dumps(description)
        if skills is not None:
            header+="\nskills:\n"+"\n".join("  - "+sk["id"] for sk in skills)
        return header+"\n---\n\n"+body
    sk_review=page("Meidan proposal review",definition("meidan-review","Review a Meidan proposal against its exact request and pinned input revisions.","# Procedure\n\n1. Read the task, target and pinned inputs.\n2. Inspect the diff and resulting document, not only a summary.\n3. Name stale inputs, missing evidence and unresolved questions.\n4. Leave a specific review note; do not approve or publish with an agent credential.\n\nSee "+link(review)+".\n"),"skills",projects=[])
    sk_vault=page("Meidan vault maintenance",definition("meidan-vault-maintenance","Maintain shared Markdown pages and inspect explicit references, backlinks and aliases.","# Procedure\n\n1. Find the canonical page before creating another copy.\n2. Link by ID. Keep external resources as explicit bookmarks.\n3. Check backlinks and unresolved references after editing.\n4. Use expected revisions; do not overwrite another writer's update.\n\nSee "+link(architecture)+".\n"),"skills",projects=[])
    sk_context=page("Meidan context handoff",definition("meidan-context-handoff","Start or hand off workspace work using published definitions and explicit revisions.","# Procedure\n\n1. Read the current context manifest at a session boundary.\n2. Record the chosen profile and skill IDs with their revisions.\n3. Load only the definitions relevant to the task.\n4. Keep credentials and private reasoning out of shared notes.\n\nSee "+link(context)+".\n"),"skills",projects=[])
    builder=page("Meidan builder",definition("meidan-builder","Implement bounded Meidan tasks using the shared vault and review contract.","# Responsibilities\n\nUse this role for Meidan work only. It does not replace your host identity or permissions.\n\nRead the task and linked specifications. Make a small tested change, preserve human edits, and submit reviewable outcomes. Explain what was actually exercised and what remains unverified. Do not publish or merge without the appropriate human action.\n",[sk_vault,sk_context]),"agents",projects=[])
    reviewer=page("Meidan reviewer",definition("meidan-reviewer","Review outcomes, source revisions and evidence without taking over publication authority.","# Responsibilities\n\nReview the actual proposed result. Trace it to its task and inputs. Distinguish mechanical checks from claims about correctness. State concrete requested changes. Do not treat this profile as permission to approve, publish or execute repository code.\n",[sk_review,sk_context]),"agents",projects=[])
    index_projects=[project["id"]]+([old_demo["id"]] if old_demo else [])
    index_body="# Meidan index\n\nShared pages for the vault checkpoint. This same page is linked to both demo projects; it is not copied.\n\n## Project notes\n\n"+"\n".join("- "+link(p) for p in [architecture,review,context,discussion])+"\n\n## Shared skills\n\n"+"\n".join("- "+link(p) for p in [sk_review,sk_vault,sk_context])+"\n\n## Agent profiles\n\n"+"\n".join("- "+link(p) for p in [builder,reviewer])+"\n"
    index=page("Meidan index",index_body,projects=index_projects)
    task_specs=[
        ("Check page links and rename behavior","in_progress","high",["vault","ui"],[architecture,index],"Create a page, link it, rename its target and inspect backlinks."),
        ("Review a shared skill revision","review","high",["agents","review"],[sk_review,review],"Inspect the definition proposal and its server checks before approval."),
        ("Verify Hermes session bootstrap","open","high",["agents"],[context,builder],"Prove actual MCP discovery and startup context without a model call."),
        ("Inspect task ownership and project tags","done","normal",["ui"],[discussion,index],"Keep member IDs, connection identities and role profiles distinct."),
        ("Try maps and text search","open","normal",["vault"],[index,architecture],"Navigate explicit links and find a page by its content or alias.")
    ]
    tasks=[]
    for title,status,priority,tag_names,docs,acceptance in task_specs:
        links=[{"id":str(uuid.uuid4()),"target_id":p["id"]} for p in docs]
        links.append({"id":str(uuid.uuid4()),"label":"Private source repository","url":"https://github.com/Ziyad-Soultan/meidan"})
        fields={"project_id":project["id"],"status":status,"priority":priority,"owner_member_id":person["id"],"executor_type":"member","executor_id":teammate["id"],"tag_ids":[tags[n]["id"] for n in tag_names],"links":links,"acceptance":acceptance,
            "checklist":[{"id":str(uuid.uuid4()),"text":"Inspect the linked source page","done":True},{"id":str(uuid.uuid4()),"text":"Record the result and any limitation","done":status=="done"}]}
        task=ensure("task",title,"Illustrative demo task. Assignees and dates are not real commitments.",fields,match=lambda r,title=title:r["title"]==title and r["fields"].get("project_id")==project["id"])
        tasks.append(task)
    # Create one real, unapproved instruction proposal. Never approve or publish demo proposals.
    current=api("/api/state")
    draft=next((d for d in current["drafts"] if d["task_id"]==tasks[1]["id"] and d["target_id"]==sk_review["id"]),None)
    if draft is None:
        draft=api("/api/drafts","POST",{"task_id":tasks[1]["id"],"target_id":sk_review["id"],"body":sk_review["body"]+"\nRecord the exact revision identifiers in the handoff note.\n"})
        draft=api(f"/api/drafts/{draft['id']}/checks","POST",{"expected_version":draft["version"]})
    verified=api("/api/drafts/"+draft["id"])
    assert verified["draft"]["status"]=="draft" and verified["draft"]["approval"] is None
    assert any(c["name"]=="Definition metadata" and c["passed"] for c in verified["draft"]["checks"])
    final=api("/api/state")
    assert all(next(r["version"] for r in final["records"] if r["id"]==key)==version for key,version in baseline.items())
    report={"status":"seeded","project_id":project["id"],"project":project["title"],"index_id":index["id"],"index_url":BASE+"/vault/"+index["id"],"tasks":[t["id"] for t in tasks],"skills":[s["id"] for s in [sk_review,sk_vault,sk_context]],"agents":[builder["id"],reviewer["id"]],"proposal_id":draft["id"],"old_record_revisions_preserved":len(baseline)}
    output=Path(os.environ.get("MEIDAN_SEED_REPORT",str(Path.home()/".hermes/cache/scratch/meidan-vault-seed.json")))
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n")
    print(json.dumps(report,ensure_ascii=False,indent=2))

if __name__=="__main__":
    run()
