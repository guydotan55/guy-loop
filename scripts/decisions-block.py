#!/usr/bin/env python3
"""The Decisions block at the top of an autonomous run's PR
(references/autonomous.md, section 13).

    decisions-block.py (--ledger L | --run R) --visibility public|private
                       [--sync-refused F]

Reads the run ledger (scripts/ledger.py; `--run` finds it in the state dir)
and prints Markdown, one `### <name>` section each, empty sections left out,
in this order:

    Decisions                  every question: its answer and who gave it
    Not done / still to do     irreversible steps not fully run, not_done,
                               still_to_do (or "dependents: none found")
    Skipped steps              the ledger's skipped texts
    Majors left by consultant
    Disputed, not fixed
    Outages                    every window, open or closed (public: the
                               verb and the times only, plus the fixed
                               `bridge down (queued)`; private adds the
                               CLI's error line)
    Old worktrees (option A)
    Shape hits to check
    Refused sync items         from F, the CLI's <run-id>.sync-refused.jsonl
    Leftover Minors
    Warnings

Who answered: `Guy`; a consultant answer as `<label> — <reason> (<basis>)`;
`default — no consultant answer`. Private adds the answer's source, its
`sources` and the session id that wrote it. Public never prints them, and
every term privacy-scan.py takes from the ledger (each consultant source's
bare value and basename, each writing session id) is replaced with
`<redacted>` anywhere in the output; the home folder becomes `~`. Run privacy-scan.py text on the PR body all the same.

Whether an irreversible call ran comes from <run-id>.ran.jsonl in the state
dir, as `ledger.py show` reads it.

Exit codes: 0 ok (an empty run prints nothing), 1 ledger or refused-items
file missing or unreadable, 2 usage. Python 3.9 stdlib only.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True      # an installed skill folder stays clean

import argparse
import importlib.util
import json
import os
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ledger as L  # noqa: E402  (scripts/ledger.py)


def _load_privacy_scan() -> Any:
    spec = importlib.util.spec_from_file_location('privacy_scan', str(HERE / 'privacy-scan.py'))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)            # type: ignore[union-attr]
    return mod


PS = _load_privacy_scan()

MAX_REFUSED_BYTES = 4 * 1024 * 1024
DEFAULT_WHO = 'default — no consultant answer'
SECTIONS = (
    'Decisions',
    'Not done / still to do',
    'Skipped steps',
    'Majors left by consultant',
    'Disputed, not fixed',
    'Outages',
    'Old worktrees (option A)',
    'Shape hits to check',
    'Refused sync items',
    'Leftover Minors',
    'Warnings',
)
# Ledger text lists shown as they are (section name -> ledger field).
TEXT_SECTIONS = {
    'Skipped steps': 'skipped',
    'Majors left by consultant': 'majors_left',
    'Disputed, not fixed': 'disputed_not_fixed',
    'Old worktrees (option A)': 'old_worktrees',
    'Shape hits to check': 'shape_hits',
    'Leftover Minors': 'leftover_minors',
    'Warnings': 'warnings',
}


class Usage(Exception):
    pass


def one_line(v: Any) -> str:
    """Any ledger value as one line of text."""
    if not isinstance(v, str):
        v = json.dumps(v, ensure_ascii=False)
    return ' '.join(v.split())


def utc(t: Any) -> str:
    if not L._is_int(t):
        return '?'
    return time.strftime('%Y-%m-%d %H:%M UTC', time.gmtime(t))


def str_list(l: Dict[str, Any], field: str) -> List[str]:
    v = l.get(field)
    if not isinstance(v, list):
        return []
    return [one_line(x) for x in v if isinstance(x, str) and x.strip()]


# -- Decisions ---------------------------------------------------------------------

def who(q: Dict[str, Any], private: bool) -> Optional[str]:
    by = q.get('answered_by')
    if by == 'guy':
        text = 'Guy'
        if private and isinstance(q.get('source'), str):
            text += ' via ' + one_line(q['source'])
    elif by == 'default':
        text = DEFAULT_WHO
    elif by == 'consultant':
        text = one_line(q['label']) if isinstance(q.get('label'), str) and q['label'].strip() else 'consultant'
        if isinstance(q.get('reason'), str) and q['reason'].strip():
            text += ' — ' + one_line(q['reason'])
        if q.get('basis') in ('grounded', 'guess'):
            text += ' (%s)' % q['basis']
        sources = [one_line(s) for s in q.get('sources') or [] if isinstance(s, str) and s.strip()]
        if private and sources:
            text += '; sources: ' + ', '.join(sources)
    else:
        return None
    if private and isinstance(q.get('written_by_session'), str) and q['written_by_session']:
        text += '; session ' + one_line(q['written_by_session'])
    return text


def question_name(q: Dict[str, Any]) -> str:
    tags = [one_line(q.get('kind'))]
    if isinstance(q.get('code'), str):
        tags.append(q['code'])
    name = '%s (%s)' % (one_line(q.get('qid')), ', '.join(tags))
    irr = q.get('irreversible')
    if q.get('kind') == 'irreversible' and isinstance(irr, dict) and isinstance(irr.get('step'), str):
        name += ' "%s"' % one_line(irr['step'])
    return name


def decisions(l: Dict[str, Any], private: bool) -> List[str]:
    out = []
    for q in l['questions']:
        w = who(q, private)
        if q.get('answer') is None and w is None:
            status = q.get('status')
            tail = 'no answer' if status in (None, L.OPEN) else 'no answer (%s)' % one_line(status)
        else:
            tail = one_line(q.get('answer')) if q.get('answer') is not None else 'no answer'
            if w is not None:
                tail += ' — ' + w
        out.append('%s: %s' % (question_name(q), tail))
    return out


# -- Not done / still to do --------------------------------------------------------

def ran_calls(q: Dict[str, Any], ran: Set[Tuple[str, int]]) -> Tuple[int, int]:
    """(calls that ran in order from call 1, all calls) of an irreversible question."""
    calls = q['irreversible']['calls']
    k = 0
    if isinstance(q.get('code'), str):
        for c in sorted(calls, key=lambda c: c['i']):
            if (L._fold(q['code']), c['i']) not in ran:
                break
            k += 1
    return k, len(calls)


def not_done(l: Dict[str, Any], ran: Set[Tuple[str, int]]) -> List[str]:
    out = []
    steps = 0
    for q in l['questions']:
        if q.get('kind') != 'irreversible':
            continue
        answer = q.get('answer')
        if isinstance(answer, str) and answer.startswith(('superseded by', 'moved to')):
            continue                    # its calls live on under the new code
        k, n = ran_calls(q, ran)
        if n and k >= n:
            continue
        irr = q['irreversible']
        a = answer.strip().lower() if isinstance(answer, str) else None
        if a == 'no':
            state = 'answered No, never runs'
        elif a == 'yes':
            state = 'answered yes, not run'
        else:
            state = 'no answer yet; a yes before %s still runs it' % utc(irr.get('expires_at'))
        if k:
            state += '; partly ran: calls 1..%d' % k
        ref = one_line(q.get('qid'))
        if isinstance(q.get('code'), str):
            ref += ', ' + q['code']
        out.append('%s (%s): %s' % (one_line(irr.get('step')), ref, state))
        steps += 1
    listed = str_list(l, 'not_done')
    out += listed
    deps = str_list(l, 'still_to_do')
    out += ['still to do: ' + d for d in deps]
    if (steps or listed) and not deps:
        out.append('dependents: none found')
    return out


# -- Outages, refused sync items ---------------------------------------------------

BRIDGE_QUEUED = 'bridge down (queued)'      # the one fixed error text public mode shows


def outages(l: Dict[str, Any], private: bool) -> List[str]:
    """Every outage window. Public prints only the verb and the times (the CLI's
    raw error line can name a host), except the fixed bridge text."""
    rows = [o for o in l['outages'] if isinstance(o, dict)]
    rows.sort(key=lambda o: o['from'] if L._is_int(o.get('from')) else 0)
    out = []
    for o in rows:
        error = one_line(o.get('error'))
        if not private and error != BRIDGE_QUEUED:
            error = 'outage'
        line = '%s: %s, from %s' % (one_line(o.get('verb')), error, utc(o.get('from')))
        if o.get('to') is None:
            line += ', still open'
        else:
            line += ' to %s' % utc(o['to'])
            if L._is_int(o.get('from')) and L._is_int(o['to']):
                line += ' (%d min)' % max(0, (o['to'] - o['from']) // 60)
        out.append(line)
    return out


def refused(path: Optional[str]) -> List[str]:
    if not path:
        return []
    try:
        with open(path, 'rb') as f:
            data = f.read(MAX_REFUSED_BYTES + 1)
    except FileNotFoundError:
        return []
    except OSError as e:
        raise L.LedgerError('cannot read %s: %s' % (path, e)) from None
    if len(data) > MAX_REFUSED_BYTES:
        raise L.LedgerError('%s is too large' % path)
    out, seen = [], set()
    for raw in data.split(b'\n'):
        try:
            rec = json.loads(raw.decode('utf-8'))
        except ValueError:
            continue
        if not isinstance(rec, dict) or not isinstance(rec.get('key'), str) or rec['key'] in seen:
            continue
        seen.add(rec['key'])
        out.append('%s (%s): %s' % (one_line(rec.get('verb')), one_line(rec['key']), one_line(rec.get('error'))))
    return out


# -- the block ---------------------------------------------------------------------

def build(l: Dict[str, Any], private: bool, refused_file: Optional[str]) -> str:
    ran = L.read_ran(l['run_id'])
    rows: Dict[str, List[str]] = {
        'Decisions': decisions(l, private),
        'Not done / still to do': not_done(l, ran),
        'Outages': outages(l, private),
        'Refused sync items': refused(refused_file),
    }
    for name, field in TEXT_SECTIONS.items():
        rows[name] = str_list(l, field)
    parts = []
    for name in SECTIONS:
        if rows[name]:
            parts.append('### %s\n\n%s\n' % (name, '\n'.join('- ' + r for r in rows[name])))
    text = '\n'.join(parts)
    if not private:
        text = scrub(text, l)
    return text


def scrub(text: str, l: Dict[str, Any]) -> str:
    """Public: no consultant source, basename or session id, and no home folder."""
    terms = PS.ledger_terms(l)
    # The block folds whitespace (one_line), so redact each term's folded form too.
    terms |= set(one_line(t) for t in terms)
    text = PS.redact(text, PS.order_terms(terms))
    home = os.path.expanduser('~').rstrip('/')
    if len(home) > 1:
        text = text.replace(home + '/', '~/')
    return text


def _parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog='decisions-block.py',
                                description='The Decisions block for the top of the PR.')
    src = p.add_mutually_exclusive_group(required=True)
    src.add_argument('--ledger', help='the run ledger path')
    src.add_argument('--run', help='the run id (ledger in the state dir)')
    p.add_argument('--visibility', required=True, choices=('public', 'private'))
    p.add_argument('--sync-refused', dest='sync_refused',
                   help="the CLI's <run-id>.sync-refused.jsonl (a missing file = none)")
    return p


def main(argv: Optional[List[str]] = None) -> int:
    a = _parser().parse_args(argv)
    try:
        path = Path(a.ledger) if a.ledger else L.ledger_path(a.run)
        l = L._read(path)
        text = build(l, a.visibility == 'private', a.sync_refused)
    except L.Refused as e:
        print('decisions-block.py: %s' % e, file=sys.stderr)
        return 2
    except (L.LedgerError, OSError) as e:
        print('decisions-block.py: %s' % e, file=sys.stderr)
        return 1
    sys.stdout.write(text)
    return 0


if __name__ == '__main__':
    sys.exit(main())
