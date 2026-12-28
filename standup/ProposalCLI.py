"""Use only the test-only executable compiled with CLI_FIXTURE."""
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid
from zoneinfo import ZoneInfo


def run(flag, data=b"", ok=True, code=None):
    result = subprocess.run([sys.argv[1], "--" + flag], input=data, capture_output=True, timeout=10)
    assert (result.returncode == 0) == ok, (flag, result.stderr)
    if code is not None:
        assert result.returncode == code, (flag,result.returncode,code)
    return result.stdout.strip()


def check_limit(flag, valid, limit):
    run(flag, valid.ljust(limit))
    run(flag, valid.ljust(limit + 1), ok=False, code=2)
    run(flag, b"{", ok=False)


with tempfile.TemporaryDirectory() as home:
    os.environ["FIXTURE_HOME"] = home
    folder = Path(home, "Library/Application Support/Stand-up Checklist")
    folder.mkdir(parents=True)
    file = folder / "standup.json"
    today = datetime.datetime.now(ZoneInfo("America/New_York")).date().isoformat()
    saved = json.dumps(dict(date=today, revision=0, groups=[[], [], []], deleted=[])).encode()
    file.write_bytes(saved)
    assert not run("proposal-base", ok=False, code=6)
    check_limit("render-html", json.dumps(dict(date=today, groups=[[], [], []])).encode(), 1_999_999)
    (folder / "location.json").write_text(json.dumps(dict(file=file.as_uri(), id=str(uuid.uuid4()))))
    file.unlink()
    for flag in ("check-suggestions", "stage-suggestions", "propose", "check-proposal"):
        run(flag, b"{", ok=False, code=6)
    event = dict(url="https://calendar.google.com/calendar/event?eid=example",day=today,time="2 PM",cancelled=False)
    linked = dict(date=today, revision=0, groups=[[], [["Meeting",False,today,"2 PM","key"]], []],
                  deleted=[], events={"key":event})
    file.write_text(json.dumps(linked))
    assert json.loads(run("calendar-base"))["groups"][1][0]["event"] == event
    for flag in ["export-json","export-html","proposal-base"]:
        assert b"?eid=example" not in run(flag)
    linked["events"]["key"]["cancelled"]=True
    file.write_text(json.dumps(linked))
    preview = run("review-html",run("export-json"))
    assert b'Canceled' in preview and b"?eid=example" not in preview
    assert b'100vh' not in preview, "Inline briefs must size to their content"
    payload = preview.split(b'id="brief">', 1)[1].split(b'</script>', 1)[0]
    assert json.loads(payload)["calendarRows"] == ["1/0"] and b'data-layout="grouped"' in preview
    assert b'calendarRows' not in run("export-json")
    assert json.loads(payload)["easternMinutes"] == {"1/0": 840}
    assert b'easternMinutes' not in run("export-json")
    linked["events"]["key"]["url"]="https://outside.invalid/calendar/event?eid=example"
    file.write_text(json.dumps(linked))
    assert "event" not in json.loads(run("calendar-base"))["groups"][1][0]
    assert b"Meeting" in run("export-json")
    event["url"]="https://www.google.com/calendar/event?action=VIEW&eid=test123&ctz=America/New_York&tok=dummy&authuser=1"
    del event["cancelled"]
    linked["events"]["orphan"]=event
    file.write_text(json.dumps(linked))
    safe=run("calendar-base")
    clean=json.loads(safe)["groups"][1][0]["event"]
    assert clean["url"]=="https://calendar.google.com/calendar/event?eid=test123" and not clean["cancelled"]
    assert b"dummy" not in safe and b"authuser" not in safe
    linked["events"]["key"]={"broken":True}
    file.write_text(json.dumps(linked))
    assert b"Meeting" in run("export-json") and b"broken" not in run("calendar-base")
    file.write_bytes(saved)
    assert run("proposal-status") == b"none"
    seed = run("suggestion-base").decode()
    item = dict(key="secret-key", evidence="private-reference", title="Borrow books", day=today,
                why="</script>Just a test", slots=[])
    payload = json.dumps(dict(base=seed, items=[item])).encode()
    check_limit("check-suggestions", payload, 65_536)
    assert run("suggestion-base").decode() == seed
    run("stage-suggestions", payload)
    run("stage-suggestions", payload, ok=False)
    assert file.read_bytes() == saved and b"Borrow books" not in run("export-json")
    review = run("review-html", run("export-json"))
    assert b"Borrow books" in review and b"secret-key" not in review and b"private-reference" not in review
    assert b"</script>Just a test" not in review and b"Borrow books" not in run("export-html")
    run("review-html", json.dumps(dict(date=today, groups=[[], [["Other", False, "", ""]], []])).encode(), ok=False)
    queue = next((folder / "Suggestions").glob("*.json"))
    queue.write_bytes(b"damaged")
    assert b'"reviewUnavailable":true' in run("review-html", run("export-json"))
    reset = json.dumps(dict(base=run("suggestion-base").decode(), items=[])).encode()
    run("stage-suggestions", reset)
    assert next(queue.parent.glob("*.bak")).read_bytes() == b"damaged"
    assert file.read_bytes() == saved and b'"suggestions":[]' in run("review-html", run("export-json"))
    base = json.loads(run("proposal-base"))
    assert base.pop("savedDate") == today and base.pop("groups") == [[], [], []]
    assert base["baseDigest"] == base64.b64encode(hashlib.sha256(saved).digest()).decode()
    change = dict(op="add", title="Fixture", done=False, day=today, time="")
    draft = json.dumps(dict(base, agent="Test", changes=[change])).encode()
    check_limit("check-proposal", draft, 512_000)
    run("propose", draft)
    assert run("proposal-status") == b"pending" and file.read_bytes() == saved
    run("propose", draft, ok=False, code=4)
    file.write_bytes(saved + b" ")
    assert run("proposal-status") == b"stale"
    run("check-proposal",draft,ok=False,code=3)
    print("PASS: proposal commands, unconfigured, pending, oversized input and stale base")
