"""Read recent sent messages from an explicitly supplied Discord Data Package, offline."""
import argparse
import datetime as dt
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import zipfile

UTC = dt.timezone.utc
TRANSCRIPT = re.compile(r"messages/c?([0-9]+)/messages\.json", re.I)
MAX_FILE = 32 * 1024 * 1024
MAX_TOTAL = 256 * 1024 * 1024


@contextmanager
def open_package(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as source:
        info = os.fstat(source.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > 1024**3:
            raise ValueError()
        with zipfile.ZipFile(source) as package:
            yield package


def recent(path, now):
    """Read transcript JSON in memory. Never extract the archive or open an attachment."""
    found = False
    remaining = MAX_TOTAL
    messages = {}
    with open_package(path) as package:
        for entry in package.infolist():
            match = TRANSCRIPT.fullmatch(entry.filename)
            if not match:
                continue
            found = True
            limit = min(MAX_FILE, remaining)
            if entry.file_size > limit or entry.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
                raise ValueError()
            with package.open(entry) as stream:
                raw = stream.read(limit + 1)
            if len(raw) > limit or len(raw) != entry.file_size:
                raise ValueError()
            remaining -= len(raw)
            rows = json.loads(raw)
            if not isinstance(rows, list):
                raise ValueError()
            for row in rows:
                fields = {k.lower(): v for k, v in row.items()}
                stamp = dt.datetime.fromisoformat(fields["timestamp"].replace("Z", "+00:00"))
                if stamp.tzinfo is None:
                    stamp = stamp.replace(tzinfo=UTC)
                if not now - dt.timedelta(days=7) <= stamp <= now:
                    continue
                text = fields.get("contents")
                if text is None:
                    continue
                if not isinstance(text, str) or not str(fields["id"]).isdigit():
                    raise ValueError()
                if not text.strip():
                    continue
                key = hashlib.sha256((match[1] + "/" + str(fields["id"])).encode()).hexdigest()
                messages[key] = dict(key=key, sent=stamp.astimezone(UTC).isoformat(),
                                     excerpt=text[:500], truncated=len(text) > 500)
                if len(messages) > 200:
                    newest = sorted(messages.values(), key=lambda m: m["sent"], reverse=True)[:101]
                    messages = {m["key"]: m for m in newest}
    if not found:
        raise ValueError()
    ordered = sorted(messages.values(), key=lambda row: row["sent"], reverse=True)
    return {"source": "Discord export · sent only", "more": len(ordered) > 100, "messages": ordered[:100]}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    try:
        print(json.dumps(recent(parser.parse_args().archive, dt.datetime.now(UTC))))
    except (OSError, ValueError, TypeError, AttributeError, KeyError, RuntimeError, RecursionError, zipfile.BadZipFile):
        sys.exit("Cannot verify this Discord export. Use a local Data Package ZIP with Messages transcripts.")
