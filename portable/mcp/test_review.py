"""A disposable Mac list, real stdio adapter and CLI_FIXTURE. Never use an installed app."""
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid
from zoneinfo import ZoneInfo

out = Path(sys.argv[1]).resolve()
cli = out / "cli-fixture"
server = Path(__file__).with_name("checklist.py")
today = datetime.now(ZoneInfo("America/New_York")).date()
tomorrow = str(today + timedelta(days=1))
prompts = dict(questions=["Use the later slot?", "Prepare a draft?"], debrief="New start time")
picks = [dict(index=0, slot=""), dict(index=1, slot="10:30-10:45")]


def run(command, body=b"", *args):
    return subprocess.run([cli, "--" + command, *args], input=body, capture_output=True,
                          check=True, timeout=10).stdout.strip()


def rpc(method, confirm=True, **params):
    req = dict(id=1, jsonrpc="2.0", method=method, params=params)
    proc = subprocess.run([sys.executable, "-IB", server, "--allow-review"],
                          env=dict(os.environ, FIXTURE_CONFIRM="yes" if confirm else "no"),
                          input=json.dumps(req).encode(), capture_output=True, check=True, timeout=15)
    return json.loads(proc.stdout)


def call(name, base=None, confirm=True, context=prompts, **extra):
    args = dict(context, **extra)
    if base:
        args.update(scope=base["scope"], token=base["token"])
    return rpc("tools/call", confirm, name=name, arguments=args)["result"]


def read(**kwargs):
    return call("checklist_review", **kwargs)["structuredContent"]


def stage():
    items = [dict(key="private-" + title, evidence="hidden-source", title=title, day=day,
                  why="Use <script> as text", slots=slots) for title, day, slots in [
        ("Outline", str(today), []),
        ("Walk", tomorrow, ["10:00-10:15", "10:30-10:45"]),
        ("Review", tomorrow, ["10:05-10:20"])]]
    items[1]["kind"] = "break"
    run("stage-suggestions", json.dumps(dict(base=run("suggestion-base").decode(), items=items)).encode())


with tempfile.TemporaryDirectory() as home:
    os.environ.update(FIXTURE_HOME=home, CHECKLIST_CLI=str(cli))
    root = Path(home, "Library/Application Support/Stand-up Checklist")
    root.mkdir(parents=True)
    file = root / "standup.json"
    file.write_text(json.dumps(dict(date=str(today), revision=0, groups=[[], [], []], deleted=[])))
    selected = dict(file=file.as_uri(), id=str(uuid.uuid4()))
    pointer = root / "location.json"
    pointer.write_text(json.dumps(selected))
    tools = {t["name"]: t for t in rpc("tools/list")["result"]["tools"]}
    assert tools["review_add"]["_meta"]["ui"]["visibility"] == ["app"]
    assert all(t["_meta"]["ui"]["visibility"] == ["app"] for n, t in tools.items() if n.startswith("review_"))
    uri = tools["checklist_review"]["_meta"]["ui"]["resourceUri"]
    html = rpc("resources/read", uri=uri)["result"]["contents"][0]["text"]
    assert "Outline" not in html and "review_" in html
    assert "error" in rpc("tools/call", name="checklist_review", arguments=dict(action="add"))
    stage()
    old = read()
    stage()
    assert call("review_add", old, choices=picks)["isError"]
    initial = read()
    assert all(s not in json.dumps(initial) for s in ["private-", "hidden-source", selected["id"], home])
    assert len(initial["suggestions"]) == 3
    assert call("review_add", initial, confirm=False, choices=picks)["structuredContent"] == {"cancelled": True}
    for bad in [picks[:1]*2, [dict(index=1, slot="")], [dict(index=1, slot="09:00-09:30")],
                [dict(index=1, slot="10:00-10:15"), dict(index=2, slot="10:05-10:20")]]:
        assert call("review_add", initial, choices=bad)["isError"]
    assert read() == initial
    single = call("review_add", initial, choices=picks[:1])["structuredContent"]
    assert single["groups"][1][0][0] == "Outline" and single["canUndo"]
    undone = call("review_undo", single)["structuredContent"]
    assert undone.pop("widgetRequested")
    assert not undone["canUndo"] and undone["groups"] == initial["groups"] and undone == read()
    assert call("review_undo", single)["isError"]
    with ThreadPoolExecutor(2) as pool:
        results = list(pool.map(lambda _: call("review_add", undone, choices=picks), range(2)))
    assert sum("structuredContent" in result for result in results) == 1
    batch = read()
    assert batch["groups"][2][0][5] == "break" and batch["suggestions"][0]["title"] == "Review"
    assert len(batch["groups"][1]) == len(batch["groups"][2]) == len(batch["suggestions"]) == 1
    assert json.loads(run("export-json"))["groups"] == batch["groups"]
    widget = json.loads((root / "widget.json").read_text())
    tap = widget["groups"][1][0]["actionID"]
    run("fixture-widget-tap", b"", "nafis-standup://check/" + tap)
    assert call("review_undo", batch)["isError"]
    current = read()
    assert not current["canUndo"] and current["groups"][1][0][1]
    assert json.loads(run("export-json"))["groups"] == current["groups"]
    assert json.loads((root / "widget.json").read_text())["groups"][1][0]["done"]
    print("PASS: cancel, restage, invalid slots, single, undo, concurrent batch, widget tap and stale undo")

    assert call("review_answer", current, answers={"0":"skip"}, context=dict(prompts, questions=["Changed?"]))["isError"]
    answered = call("review_answer", current, answers={"0":"yes"})["structuredContent"]
    assert answered["answers"] == {"0":"yes"}
    assert call("review_answer", answered, answers={"0":"skip"})["isError"]
    hidden = call("review_dismiss", answered)["structuredContent"]
    assert hidden["token"] == read()["token"] and hidden["read"] and hidden["answers"] == {"0":"yes"}
    changed = read(context=dict(prompts, debrief="Time changed again"))
    assert not changed["read"] and changed["answers"] == hidden["answers"]
    restored = call("review_restore", hidden)["structuredContent"]
    assert not restored["read"] and restored["groups"] == current["groups"]
    pointer.write_text(json.dumps(dict(selected, id=str(uuid.uuid4()))))
    assert call("review_answer", restored, answers={"1":"skip"})["isError"]
    assert not read()["answers"]
    print("PASS: partial answers, changed prompts, dismiss, restore and list switch")

    # Replay the real display payloads through a WebKit host without a live list.
    fixture = dict(initial=undone, batch=batch, current=current, answered=answered, hidden=hidden, picks=picks)
    script = Path(__file__).with_name("test_review.js").read_text()
    script = "window.reviewPayload=" + json.dumps(fixture).replace("<",r"\u003c") + ";\n" + script
    (out / "live.html").write_text(html.replace("</head>", "<script>" + script + "</script></head>"))
