"""Add compact review controls to trusted Checklist --review-html output on stdin."""
from pathlib import Path
import sys


def compact(page):
    before, end, tail = page.rpartition('</body>')
    if (not end or tail.strip() != '</html>' or 'id="brief"' not in before
            or 'id="compact-review"' in before):
        raise ValueError('Expected one unmodified Checklist HTML review.')
    overlay = Path(__file__).with_name('compact.html').read_text()
    # Inline frames measure content height. Only adjust the native editor CSS.
    head, close, body = before.partition('</head>')
    if not close:
        raise ValueError('Missing Checklist header.')
    head = head.replace('min-height:100vh', 'min-height:auto').replace('calc(100vh - 16px)', '400px')
    head = head.replace('<html ', '<html data-compact-review ', 1)
    return head + close + body + overlay + end + tail


if __name__ == '__main__':
    try:
        sys.stdout.write(compact(sys.stdin.read()))
    except ValueError as error:
        sys.exit(str(error))
