"""Local example receipts only. No access to calendar events, threads or tasks."""
import json
from contextlib import closing
from pathlib import Path
import sqlite3

DB = Path(__file__).resolve().parent / 'SampleData' / 'review.sqlite'
# A material change to a prompt or debrief starts a fresh sample review.
REVIEW = '2026-12-25/debrief-dec29-1545/v1'
QUESTIONS = ('accept_debrief', 'move_setup_chat')


def change(state, action, args):
    if action == 'submit_sample_decisions':
        answers = args['answers']
        if (not isinstance(answers, dict) or not answers or
                any(key not in QUESTIONS or value not in ('yes', 'skip')
                    for key, value in answers.items())):
            raise ValueError
        if state['answers'].keys() & answers.keys():
            raise RuntimeError
        state['answers'].update(answers)
        state['lastBatch'] = list(answers)
    elif action == 'undo_sample_decisions':
        if not state['lastBatch']:
            raise RuntimeError
        for key in state['lastBatch']:
            del state['answers'][key]
        state['lastBatch'] = []
    elif action == 'mark_sample_debrief':
        if type(args['read']) is not bool:
            raise ValueError
        state['read'] = args['read']
    else:
        raise ValueError


def review(action=None, args=None):
    state = dict(revision=0, answers={}, lastBatch=[], read=False)
    if not action and not DB.exists():
        return state
    if DB.is_symlink() or DB.parent.is_symlink():
        raise ValueError
    with closing(sqlite3.connect(DB, timeout=2)) as db, db:
        if action:
            db.execute('BEGIN IMMEDIATE')
            db.execute('CREATE TABLE IF NOT EXISTS reviews (id TEXT PRIMARY KEY, data TEXT NOT NULL)')
        elif not db.execute("SELECT 1 FROM sqlite_master WHERE name='reviews'").fetchone():
            return state
        row = db.execute('SELECT data FROM reviews WHERE id=?', (REVIEW,)).fetchone()
        if row:
            state = json.loads(row[0])
        if action:
            if type(args['revision']) is not int:
                raise ValueError
            if args['revision'] != state['revision']:
                raise RuntimeError
            change(state, action, args)
            state['revision'] += 1
            db.execute('INSERT OR REPLACE INTO reviews VALUES (?, ?)', (REVIEW, json.dumps(state)))
    return state
