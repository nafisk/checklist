import datetime as dt
import json
from pathlib import Path
import runpy
import tempfile
import zipfile

recent = runpy.run_path(str(Path(__file__).with_name("discord_export.py")))["recent"]
now = dt.datetime(2026, 12, 19, 18, tzinfo=dt.timezone.utc)
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp, "fixture.zip")
    sent = {"ID": "123", "Timestamp": "2026-12-19 17:10:00", "Contents": "Pick up books", "Attachments": "private"}
    with zipfile.ZipFile(path, "w") as package:
        package.writestr("Messages/c42/messages.json", json.dumps([
            sent, sent, dict(sent, Timestamp="2026-12-11T00:00:00Z", ID=10),
            dict(sent, Timestamp="2026-12-20T12:00:00Z", ID=11)]))
        package.writestr("messages/32/messages.json", json.dumps([
            {"id": 22, "timestamp": "2026-12-19T11:45:00-05:00", "contents": "x" * 700}]))
        package.writestr("../messages/12/messages.json", "ignored")
        package.writestr("Account/user.json", "private")
    result = recent(path, now)
    assert len(result["messages"]) == 2 and result["messages"][0]["excerpt"] == "Pick up books"
    assert result["messages"][1]["truncated"] and "private" not in str(result)
    assert not recent(path, now + dt.timedelta(days=8))["messages"]
    link = Path(tmp, "link.zip")
    link.symlink_to(path)
    for name in ["Account/messages.json", "messages/c42/messages.json"]:
        with zipfile.ZipFile(path, "w") as package:
            package.writestr(name, "invalid")
        for invalid in (link, path):
            try:
                recent(invalid, now)
                raise AssertionError("Invalid input accepted")
            except ValueError:
                pass
    assert len(list(Path(tmp).iterdir())) == 2
print("PASS: offline sent-only Discord ZIP, time window, redaction, duplicates, traversal and invalid data")
