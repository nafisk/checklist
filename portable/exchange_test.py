"""Exercise both adapters against the isolated CLI produced by standup/verify.sh."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo
from mcp import checklist

cli = Path(sys.argv[1]).resolve()
assert cli.name == "cli-fixture"
checklist.CLI = cli
with tempfile.TemporaryDirectory() as home:
    os.environ["FIXTURE_HOME"] = home
    folder = Path(home,"Library/Application Support/Stand-up Checklist")
    folder.mkdir(parents=True)
    file = folder / "standup.json"
    today = datetime.now(ZoneInfo("America/New_York")).date().isoformat()
    row = ["Read example",False,"","","fictional-id"]
    before = json.dumps(dict(date=today, revision=3, groups=[[],[row],[]], deleted=[])).encode()
    file.write_bytes(before)
    (folder / "location.json").write_text(json.dumps(dict(file=file.as_uri(), id=str(uuid.uuid4()))))
    base = subprocess.check_output([cli,"--proposal-base"])
    draft = subprocess.check_output(["node","-e", """
        const model = require('./web/model.js');
        const list = model.load(JSON.parse(require('fs').readFileSync(0,'utf8')));
        list.rows[1][0].done=true;
        list.rows[1].push({title:'Write notes',done:false,time:''});
        process.stdout.write(JSON.stringify(model.proposal(list)));
    """],input=base)
    assert json.loads(draft)["changes"][0] == {"op":"complete","id":"fictional-id","done":True}
    subprocess.run([cli,"--check-proposal"],input=draft,check=True)
    session = {}
    def call(tool, args):
        result = checklist.invoke(tool,args,list(checklist.TOOLS),session)
        assert not result['isError']
        return result['content'][0]['text']
    public = json.loads(call("checklist_base",{}))
    assert "fictional-id" not in json.dumps(public)
    task = public["groups"][1][0]
    change = dict(id=task["id"], op="complete", done=True)
    request = dict(proposal=dict(draft=public["draft"],agent="Example",changes=[change]))
    call("checklist_validate",request)
    call("checklist_propose",request)
    assert call("checklist_status",{}).strip()=="pending" and file.read_bytes()==before
    print("PASS: web and MCP drafts validated by Mac, approval still required")
