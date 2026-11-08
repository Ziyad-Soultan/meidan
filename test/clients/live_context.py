"""Exercise real Hermes discovery/startup against the local packaged Meidan.

Run with the installed Hermes Python. No model is called. Only the demo builder
profile is revised; a context credential is created and revoked in finally.
"""
import contextlib
import hashlib
import io
import json
import os
import shutil
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
BASE=os.environ.get("MEIDAN_URL","http://127.0.0.1:4140").rstrip("/")
HOME=Path.home()
ENV=Path(os.environ.get("MEIDAN_ENV_FILE",str(HOME/".local/share/meidan/local.env")))
REPORT=Path(os.environ.get("MEIDAN_SEED_REPORT",str(HOME/".hermes/cache/scratch/meidan-vault-seed.json")))

sys.path.insert(0,os.environ.get("HERMES_SOURCE",str(HOME/".hermes/hermes-agent")))
import hermes_bootstrap

def main():
    seed=json.loads(REPORT.read_text())
    owner_values=dict(line.split("=",1) for line in ENV.read_text().splitlines() if line and not line.startswith("#"))
    owner_token=owner_values["MEIDAN_OWNER_TOKEN"]
    def api(path,method="GET",body=None,token=None):
        req=urllib.request.Request(BASE+path,data=json.dumps(body).encode() if body is not None else None,headers={"Authorization":"Bearer "+(token or owner_token),"Content-Type":"application/json"},method=method)
        try:
            with urllib.request.urlopen(req,timeout=15) as res:
                return res.status,json.load(res)
        except urllib.error.HTTPError as error:
            return error.code,{}
    status,profile=api("/api/records/"+seed["agents"][0])
    assert status==200 and profile["title"]=="Meidan builder"
    assert profile["fields"].get("folder")=="Meidan checkpoint"
    sys.path.insert(0,os.environ.get("HERMES_SOURCE",str(HOME/".hermes/hermes-agent")))
    scratch=HOME/".hermes/cache/scratch"
    scratch.mkdir(parents=True,exist_ok=True)
    status,credential=api("/api/tokens","POST",{"name":"Meidan startup verification","access":"context"})
    assert status==201 and credential["role"]=="reader"
    reader=credential["token"]
    try:
        assert api("/api/state",token=reader)[0]==403
        assert api("/api/drafts","POST",{},token=reader)[0]==403
        assert api("/api/records/"+profile["id"],token=reader)[0]==422
        status,pinned_http=api("/api/records/"+profile["id"]+"?version="+str(profile["version"]),token=reader)
        assert status==200 and pinned_http["body"]==profile["body"]
        assert api("/api/records/"+profile["id"]+"/export",token=reader)[0]==403
        with tempfile.TemporaryDirectory(prefix="meidan-hermes-proof-",dir=scratch) as temp:
            temp=Path(temp)
            os.environ["HERMES_HOME"]=str(temp)
            from hermes_constants import set_hermes_home_override, reset_hermes_home_override
            scope_token=set_hermes_home_override(temp)
            os.environ["MEIDAN_CONTEXT_TOKEN"]=reader
            (temp/".env").write_text("MEIDAN_CONTEXT_TOKEN="+reader+"\n")
            (temp/".env").chmod(0o600)
            settings=(ROOT/"clients/hermes/config.example.yaml").read_text()
            settings=settings.replace("http://127.0.0.1:4140",BASE)
            settings=settings.replace("      # Optional: agent_profile_id: UUID copied from the shared Agents collection","      agent_profile_id: "+profile["id"])
            (temp/"config.yaml").write_text(settings)
            shutil.copytree(ROOT/"clients/hermes/meidan_context",temp/"plugins/meidan-context",ignore=shutil.ignore_patterns("__pycache__"))
            from tools.mcp_tool_discovery import discover_mcp_tools
            from tools.mcp_tool_lifecycle import shutdown_mcp_servers
            from tools.registry import registry
            from run_agent import AIAgent
            log=io.StringIO()
            try:
                with contextlib.redirect_stdout(log):
                    names=discover_mcp_tools(allowed_mcp_names=["meidan"])
                    assert len(names)==5,names
                    groups={registry.get_toolset_for_tool(n) for n in names}
                    assert None not in groups
                    toolsets=sorted(str(group) for group in groups)
                    def agent():
                        return AIAgent(model="gpt-4.1",provider="openai",base_url="http://127.0.0.1:1/v1",api_key="unused-test-key",enabled_toolsets=toolsets,quiet_mode=True,skip_context_files=True,skip_memory=True,skip_background_review=True,cwd=str(temp))
                    from tools.mcp_tool_handlers import _make_tool_handler
                    from hermes_cli.plugins import PluginContext
                    first=agent()
                    first_prompt=getattr(first,"_build_system_prompt")()
                    assert "meidan-builder" in first_prompt, next((line for line in first_prompt.splitlines() if "Meidan shared context was not loaded" in line), "Startup section missing")
                    assert all(s in first_prompt for s in seed["skills"])
                    assert "Meidan shared context was not loaded" not in first_prompt
                    assert "mcp_allowlist" not in first_prompt
                    note="Use task links to locate the relevant specification before changing a document."
                    alternative="Read the linked task specification before making a document change."
                    if note in profile["body"]:
                        body=profile["body"].replace(note,alternative,1)
                        note=alternative
                    elif alternative in profile["body"]:
                        body=profile["body"].replace(alternative,note,1)
                    else:
                        body=profile["body"].rstrip()+"\n\n"+note+"\n"
                    status,changed=api("/api/records/"+profile["id"],"PATCH",{"expected_version":profile["version"],"body":body})
                    assert status==200
                    status,fetched=api("/api/records/"+profile["id"])
                    assert status==200 and fetched["body"]==body and fetched["version"]==profile["version"]+1
                    # An existing real agent keeps its frozen prompt across a publication.
                    assert getattr(first,"_build_system_prompt")()==first_prompt
                    second=agent()
                    second_prompt=getattr(second,"_build_system_prompt")()
                    assert note in second_prompt and second_prompt!=first_prompt
                    assert "Meidan shared context was not loaded" not in second_prompt
                    raw=PluginContext._mcp_envelope(_make_tool_handler("meidan","vault_read",15)({"id":profile["id"],"version":profile["version"]}))
                    assert raw["ok"], raw.get("error", "Pinned read failed")
                    pinned=raw["result"]
                    if isinstance(pinned,str): pinned=json.loads(pinned)
                    assert pinned["body"]==profile["body"]
                    assert pinned["version"]==profile["version"]
                result={"status":"passed","client":"real Hermes AIAgent startup and native MCP transport","tools":names,"skills":len(seed["skills"]),"profiles":len(seed["agents"]),"profile_id":profile["id"],"previous_revision":profile["version"],"new_revision":fetched["version"],"existing_session_prompt_unchanged":True,"new_session_received_published_update":True,"old_revision_readable":True,"model_called":False,"live_profile_changed":False,"first_prompt_digest":hashlib.sha256(first_prompt.encode()).hexdigest(),"second_prompt_digest":hashlib.sha256(second_prompt.encode()).hexdigest()}
            finally:
                shutdown_mcp_servers()
                reset_hermes_home_override(scope_token)
    finally:
        status,_=api("/api/tokens/"+credential["id"],"DELETE")
        assert status==200
        status,tokens=api("/api/tokens")
        assert status==200 and next(t for t in tokens if t["id"]==credential["id"])["revoked_at"] is not None
        assert api("/api/context/bootstrap",token=reader)[0]==401
    result["test_credential_revoked"]=True
    output=scratch/"meidan-hermes-context-report.json"
    output.write_text(json.dumps(result,indent=2)+"\n")
    print(json.dumps(result,indent=2))

if __name__=="__main__": main()
