#!/usr/bin/env python3
"""The run ledger of an autonomous guy-loop run (references/autonomous.md).

One JSON object per run at ${XDG_STATE_HOME:-~/.local/state}/guy-loop/<run-id>.json,
outside every repo. The session changes it only through this script, so the
model never hand-writes ledger JSON. The ask-human CLI reads the same file
(version 1; readers ignore unknown fields).

    ledger.py init --machine mac|server [--pid N]
    ledger.py set --run R key=<json>...
    ledger.py progress --run R --step S
    ledger.py question-add --run R --qid Q --kind K --deadline E [--code C]
                           [--q-file F] [--batch B] [--asked-at A] [--expires-at X]
    ledger.py question-set --run R --qid Q key=<json>...
    ledger.py outage-open --run R --verb V --error E
    ledger.py outage-close --run R
    ledger.py skip --run R --text T
    ledger.py list-add --run R --field F --text T
    ledger.py privacy-alert-add --run R --json <object>
    ledger.py show --run R

Rules:
- `progress` is the only command that touches `updated_at` (the stuck watch
  reads it as "real progress").
- `ran` (per irreversible call) is never written. It is derived from the
  hook-owned <run-id>.ran.jsonl; `show` derives it in its output only, and
  every write drops a `ran` key found in the file.
- An irreversible question stores the canonical sha256 of every call of its
  saved question file (q.json `calls`) plus each call's `files[]`, the
  ask-time copy that the pre-step check re-hashes against. Every file entry
  needs its own `sha256` (the daemon refuses one without); the q.json's
  top-level `files` apply to every call and are folded into each call's list,
  as the daemon reads them.
- An irreversible question's `expires_at` is the daemon's (`lookup <code>`:
  ask time + 24 h, pushed out by the quiet window). `--expires-at` is required
  with `--code`; without a code (an outage ask) it defaults to asked_at + 24 h
  until the code's value replaces it (`question-set irreversible.expires_at=`).
- Python 3.9 stdlib only. Exit 0 ok, 1 runtime error, 2 usage or refused input.
"""
from __future__ import annotations

import argparse
import contextlib
import fcntl
import hashlib
import json
import os
import re
import secrets
import sys
import tempfile
import time
from pathlib import Path
from typing import Any, Dict, Iterator, List, Mapping, Optional, Set, Tuple

VERSION = 1
MACHINES = ('mac', 'server')
STATES = ('running', 'pr-opened', 'ended')
KINDS = ('question', 'your_call', 'irreversible', 'mode')
TOP_FIELDS = ('version', 'run_id', 'machine', 'mode', 'state', 'step', 'updated_at', 'worktree',
              'pid', 'codex_attempt', 'questions', 'outages', 'skipped', 'fable_count')
QUESTION_FIELDS = ('qid', 'code', 'kind', 'asked_at', 'deadline', 'status', 'answer', 'source',
                   'answered_by', 'written_by_session')
IRREVERSIBLE_FIELDS = ('step', 'branch', 'commit', 'pr_url', 'expires_at', 'q_file', 'calls')
CALL_FIELDS = ('i', 'sha256', 'files')
FILE_FIELDS = ('path', 'sha256')
# Extra list fields of plain strings (readers ignore unknown fields).
TEXT_LISTS = ('privacy_redactions', 'shape_hits', 'still_to_do', 'not_done', 'old_worktrees',
              'majors_left', 'disputed_not_fixed', 'leftover_minors', 'warnings')
# Keys `set` refuses: identity, and the two fields only `progress` writes.
SET_REFUSED = ('version', 'run_id', 'updated_at', 'step')
EXPIRY_S = 86400        # fallback only: the daemon's expires_at adds the quiet-window overlap
OPEN = 'open'
RAN = 'ran'
RUN_ID_RE = re.compile(r'run-[0-9]{8}-[0-9]{4}-[0-9a-f]{4}')
SHA_RE = re.compile(r'[0-9a-f]{64}')
MAX_LEDGER_BYTES = 16 * 1024 * 1024
MAX_RAN_BYTES = 4 * 1024 * 1024
MAX_Q_BYTES = 4 * 1024 * 1024


class Refused(Exception):
    """Bad input or a refused change: exit 2, nothing written."""


class LedgerError(Exception):
    """The ledger is missing, unreadable or not a version-1 ledger: exit 1."""


# -- canonical call form ------------------------------------------------------------
# Copied from the ask-human CLI's canonical module; the shared vectors in
# tests/fixtures/canonical-vectors.json pin the bytes. UTF-8 JSON, sorted keys,
# separators (',', ':'), ensure_ascii=False. Bash = {tool, command};
# MCP = {tool, arguments}. The value domain is narrowed to what the Python and
# Node sides serialize identically: strings without lone surrogates, booleans,
# null, integers with |n| <= 2**53 - 1, arrays and objects with string keys.
# Anything else raises NotCanonical, and such a call can never be approved by hash.

MAX_SAFE_INT = 2 ** 53 - 1
_MCP_TOOL = re.compile(r'mcp__[A-Za-z0-9_-]+')       # used with fullmatch (no `$` newline gap)
_SURROGATE = re.compile('[\ud800-\udfff]')


class NotCanonical(ValueError):
    """The call has no canonical form (wrong shape or a value outside the domain)."""


def _check_str(s: str, where: str) -> None:
    if _SURROGATE.search(s):
        raise NotCanonical('lone surrogate in %s' % where)


def _check_value(v: Any, where: str) -> None:
    # bool before int: bool is a subclass of int in Python.
    if v is None or isinstance(v, bool):
        return
    if isinstance(v, int):
        if -MAX_SAFE_INT <= v <= MAX_SAFE_INT:
            return
        raise NotCanonical('integer outside +-(2**53-1) at %s' % where)
    if isinstance(v, str):
        _check_str(v, where)
        return
    if isinstance(v, list):
        for n, item in enumerate(v):
            _check_value(item, '%s[%d]' % (where, n))
        return
    if isinstance(v, dict):
        for k, item in v.items():
            if not isinstance(k, str):
                raise NotCanonical('non-string key at %s' % where)
            _check_str(k, where + ' key')
            _check_value(item, '%s.%s' % (where, k))
        return
    if isinstance(v, float):
        raise NotCanonical('float at %s' % where)
    raise NotCanonical('unsupported %s at %s' % (type(v).__name__, where))


def validate(call: dict) -> None:
    """Raise NotCanonical unless `call` is a canonical Bash or MCP call."""
    if not isinstance(call, dict):
        raise NotCanonical('call is not an object')
    tool = call.get('tool')
    if not isinstance(tool, str):
        raise NotCanonical('tool is not a string')
    keys = set(call)
    if tool == 'Bash':
        if keys != {'tool', 'command'}:
            raise NotCanonical('a Bash call is exactly {tool, command}')
        if not isinstance(call['command'], str):
            raise NotCanonical('command is not a string')
        _check_str(call['command'], 'command')
        return
    if _MCP_TOOL.fullmatch(tool):
        if keys != {'tool', 'arguments'}:
            raise NotCanonical('an MCP call is exactly {tool, arguments}')
        if not isinstance(call['arguments'], dict):
            raise NotCanonical('arguments is not an object')
        try:
            _check_value(call['arguments'], 'arguments')
        except RecursionError:
            raise NotCanonical('arguments nested too deep') from None
        return
    raise NotCanonical('tool is neither Bash nor mcp__*')


def canonical_bytes(call: dict) -> bytes:
    validate(call)
    try:
        text = json.dumps(call, sort_keys=True, separators=(',', ':'), ensure_ascii=False)
    except (RecursionError, ValueError, TypeError) as e:     # belt and braces after validate
        raise NotCanonical(str(e)) from None
    return text.encode('utf-8')


def call_hash(call: dict) -> str:
    return hashlib.sha256(canonical_bytes(call)).hexdigest()


# -- paths ---------------------------------------------------------------------------

def state_base(env: Mapping[str, str] = os.environ) -> Path:
    xdg = env.get('XDG_STATE_HOME', '')
    if xdg:
        return Path(xdg) / 'guy-loop'
    home = env.get('HOME', '') or os.path.expanduser('~')
    return Path(home) / '.local' / 'state' / 'guy-loop'


def valid_run_id(s: Any) -> bool:
    return isinstance(s, str) and RUN_ID_RE.fullmatch(s) is not None


def ledger_path(run_id: str) -> Path:
    if not valid_run_id(run_id):
        raise Refused('bad run id %r (want run-<yyyymmdd-hhmm>-<4 hex>)' % (run_id,))
    return state_base() / (run_id + '.json')


# -- checks (same rules as the ask-human CLI's reader) --------------------------------

def _is_int(v: Any) -> bool:
    return isinstance(v, int) and not isinstance(v, bool)


def _need(obj: Any, fields, where: str) -> None:
    if not isinstance(obj, dict):
        raise LedgerError('%s is not an object' % where)
    for k in fields:
        if k not in obj:
            raise LedgerError('%s has no %r' % (where, k))


def _need_int(v: Any, where: str, nullable: bool = False) -> None:
    if v is None and nullable:
        return
    if not _is_int(v):
        raise LedgerError('%s is not an integer' % where)


def _need_str(v: Any, where: str, nullable: bool = False) -> None:
    if v is None and nullable:
        return
    if not isinstance(v, str):
        raise LedgerError('%s is not a string' % where)


def _check_irreversible(irr: Any, where: str) -> None:
    _need(irr, IRREVERSIBLE_FIELDS, where)
    _need_int(irr['expires_at'], where + '.expires_at')
    if not isinstance(irr['calls'], list):
        raise LedgerError('%s.calls is not a list' % where)
    for n, c in enumerate(irr['calls']):
        cw = '%s.calls[%d]' % (where, n)
        _need(c, CALL_FIELDS, cw)
        _need_int(c['i'], cw + '.i')
        _need_str(c['sha256'], cw + '.sha256')
        if not isinstance(c['files'], list):
            raise LedgerError('%s.files is not a list' % cw)
        for m, f in enumerate(c['files']):
            fw = '%s.files[%d]' % (cw, m)
            _need(f, FILE_FIELDS, fw)
            _need_str(f['path'], fw + '.path')
            _need_str(f['sha256'], fw + '.sha256')


def check(l: Any) -> None:
    """Raise LedgerError unless `l` is a version-1 ledger object."""
    _need(l, TOP_FIELDS, 'ledger')
    if not _is_int(l['version']) or l['version'] != VERSION:
        raise LedgerError('ledger version %r is not %d' % (l['version'], VERSION))
    if not valid_run_id(l['run_id']):
        raise LedgerError('bad run id %r' % (l['run_id'],))
    _need_str(l['step'], 'step')
    _need_int(l['updated_at'], 'updated_at')
    _need_str(l['codex_attempt'], 'codex_attempt', nullable=True)
    for k in ('questions', 'outages', 'skipped'):
        if not isinstance(l[k], list):
            raise LedgerError('%s is not a list' % k)
    for n, q in enumerate(l['questions']):
        w = 'questions[%d]' % n
        _need(q, QUESTION_FIELDS, w)
        _need_str(q['qid'], w + '.qid')
        _need_str(q['code'], w + '.code', nullable=True)
        _need_int(q['asked_at'], w + '.asked_at')
        _need_int(q['deadline'], w + '.deadline')
        if q['kind'] == 'irreversible':
            if 'irreversible' not in q:
                raise LedgerError('%s is irreversible but has no irreversible block' % w)
            _check_irreversible(q['irreversible'], w + '.irreversible')


def _check_write(l: Dict[str, Any]) -> None:
    """Stricter checks before a write: the values this script owns."""
    try:
        check(l)
    except LedgerError as e:
        raise Refused(str(e)) from None
    if l['machine'] not in MACHINES:
        raise Refused('machine must be one of %s' % '|'.join(MACHINES))
    if l['state'] not in STATES:
        raise Refused('state must be one of %s' % '|'.join(STATES))
    for k in ('mode', 'worktree'):
        if l[k] is not None and not isinstance(l[k], str):
            raise Refused('%s must be a string or null' % k)
    for k in ('pid', 'fable_count'):
        if not _is_int(l[k]):
            raise Refused('%s must be an integer' % k)
    qids = [q['qid'] for q in l['questions']]
    if len(set(qids)) != len(qids):
        raise Refused('question ids must be unique')
    for k in TEXT_LISTS + ('skipped',):
        if k in l and (not isinstance(l[k], list) or not all(isinstance(x, str) for x in l[k])):
            raise Refused('%s must be a list of strings' % k)
    if 'privacy_alerts' in l and (not isinstance(l['privacy_alerts'], list)
                                  or not all(isinstance(x, dict) for x in l['privacy_alerts'])):
        raise Refused('privacy_alerts must be a list of objects')


def _has_ran(v: Any) -> bool:
    if isinstance(v, dict):
        return RAN in v or any(_has_ran(x) for x in v.values())
    if isinstance(v, list):
        return any(_has_ran(x) for x in v)
    return False


def _drop_ran(l: Dict[str, Any]) -> None:
    for q in l.get('questions') or []:
        irr = q.get('irreversible') if isinstance(q, dict) else None
        if isinstance(irr, dict) and isinstance(irr.get('calls'), list):
            for c in irr['calls']:
                if isinstance(c, dict):
                    c.pop(RAN, None)


# -- file I/O ------------------------------------------------------------------------

def _read(path: Path) -> Dict[str, Any]:
    try:
        with open(path, 'rb') as f:
            data = f.read(MAX_LEDGER_BYTES + 1)
    except FileNotFoundError:
        raise LedgerError('no ledger at %s' % path) from None
    except OSError as e:
        raise LedgerError('cannot read ledger %s: %s' % (path, e)) from None
    if len(data) > MAX_LEDGER_BYTES:
        raise LedgerError('ledger %s is too large' % path)
    try:
        l = json.loads(data.decode('utf-8'))
    except ValueError as e:
        raise LedgerError('ledger %s is not JSON: %s' % (path, e)) from None
    check(l)
    return l


def _dump(l: Dict[str, Any]) -> bytes:
    return (json.dumps(l, indent=2, ensure_ascii=False) + '\n').encode('utf-8')


def _write(path: Path, l: Dict[str, Any]) -> None:
    _drop_ran(l)
    _check_write(l)
    data = _dump(l)
    fd, tmp = tempfile.mkstemp(prefix='.' + path.name + '.', dir=str(path.parent))
    try:
        with os.fdopen(fd, 'wb') as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.chmod(tmp, 0o600)
        os.replace(tmp, str(path))
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


@contextlib.contextmanager
def _locked(path: Path) -> Iterator[None]:
    """One writer at a time per run (parallel tool calls would lose updates)."""
    lock = path.with_name(path.stem + '.ledger.lock')
    fd = os.open(str(lock), os.O_RDWR | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def _update(run_id: str, change) -> Dict[str, Any]:
    path = ledger_path(run_id)
    if not path.exists():
        raise LedgerError('no ledger at %s' % path)
    with _locked(path):
        l = _read(path)
        change(l)
        _write(path, l)
    return l


def read_ran(run_id: str) -> Set[Tuple[str, int]]:
    """(code, i) of every call in <run-id>.ran.jsonl; bad or torn lines are skipped."""
    p = state_base() / (run_id + '.ran.jsonl')
    try:
        with open(p, 'rb') as f:
            data = f.read(MAX_RAN_BYTES + 1)
    except FileNotFoundError:
        return set()
    except OSError as e:
        raise LedgerError('cannot read %s: %s' % (p, e)) from None
    if len(data) > MAX_RAN_BYTES:
        raise LedgerError('%s is too large' % p)
    out: Set[Tuple[str, int]] = set()
    for line in data.split(b'\n'):
        try:
            rec = json.loads(line.decode('utf-8'))
        except ValueError:
            continue
        if isinstance(rec, dict) and isinstance(rec.get('code'), str) and _is_int(rec.get('i')):
            out.add((_fold(rec['code']), rec['i']))
    return out


# -- helpers -------------------------------------------------------------------------

def _fold(s: Any) -> Any:
    """A question code in its compare form: ASCII strings lowercased, anything else as is."""
    return s.lower() if isinstance(s, str) and s.isascii() else s


def _now() -> int:
    return int(time.time())


def _pairs(items: List[str]) -> List[Tuple[List[str], Any]]:
    """key=<json> arguments -> [(key path, value)]; a dotted key walks into objects."""
    if not items:
        raise Refused('give at least one key=<json>')
    out = []
    for item in items:
        key, sep, raw = item.partition('=')
        if not sep or not key:
            raise Refused('%r is not key=<json>' % item)
        parts = key.split('.')
        if any(not p for p in parts):
            raise Refused('bad key %r' % key)
        try:
            value = json.loads(raw)
        except ValueError:
            raise Refused('the value of %s is not JSON: %r (quote strings: %s=\'"text"\')'
                          % (key, raw, key)) from None
        if RAN in parts or _has_ran(value):
            raise Refused('%r is never written: it comes from the run\'s ran.jsonl' % RAN)
        out.append((parts, value))
    return out


def _assign(obj: Dict[str, Any], parts: List[str], value: Any, where: str) -> None:
    for p in parts[:-1]:
        nxt = obj.get(p)
        if not isinstance(nxt, dict):
            raise Refused('%s has no object %r' % (where, p))
        obj = nxt
    obj[parts[-1]] = value


def _question(l: Dict[str, Any], qid: str) -> Dict[str, Any]:
    for q in l['questions']:
        if q.get('qid') == qid:
            return q
    raise Refused('no question %r in run %s' % (qid, l['run_id']))


def _file_entries(raw: Any, where: str) -> List[Dict[str, str]]:
    """q.json file entries, checked as the daemon checks them: exactly {path, sha256},
    an absolute path and a lowercase hex sha256 (`shasum -a 256 <file>`)."""
    if raw is None:
        return []
    if not isinstance(raw, list):
        raise Refused('%s is not a list' % where)
    out = []
    for f in raw:
        if not isinstance(f, dict) or not isinstance(f.get('path'), str) or not f['path'].startswith('/'):
            raise Refused('%s: each file needs an absolute path' % where)
        if 'sha256' not in f:
            raise Refused('%s: %s has no sha256 (compute it with shasum -a 256)' % (where, f['path']))
        if not isinstance(f['sha256'], str) or not SHA_RE.fullmatch(f['sha256']):
            raise Refused('%s: bad sha256 for %s' % (where, f['path']))
        if set(f) != {'path', 'sha256'}:
            raise Refused('%s: a file entry is exactly {path, sha256}' % where)
        out.append({'path': f['path'], 'sha256': f['sha256']})
    return out


def _irreversible_block(q_file: str, asked_at: int, expires_at: int) -> Dict[str, Any]:
    path = os.path.abspath(q_file)
    try:
        with open(path, 'rb') as f:
            data = f.read(MAX_Q_BYTES + 1)
    except OSError as e:
        raise Refused('cannot read %s: %s' % (path, e)) from None
    if len(data) > MAX_Q_BYTES:
        raise Refused('%s is too large' % path)
    try:
        qj = json.loads(data.decode('utf-8'))
    except ValueError as e:
        raise Refused('%s is not JSON: %s' % (path, e)) from None
    if not isinstance(qj, dict):
        raise Refused('%s is not an object' % path)
    raw_calls = qj.get('calls')
    if not isinstance(raw_calls, list) or not raw_calls:
        raise Refused('%s has no calls' % path)
    top_files = _file_entries(qj.get('files'), 'files')
    calls = []
    for n, c in enumerate(raw_calls, 1):
        if not isinstance(c, dict):
            raise Refused('call %d is not an object' % n)
        call = {k: v for k, v in c.items() if k != 'files'}
        try:
            sha = call_hash(call)
        except NotCanonical as e:
            raise Refused('call %d has no canonical form: %s' % (n, e)) from None
        # The call's own files, then the step's top-level ones (deduped), as the daemon reads them.
        files, seen = [], set()
        for f in _file_entries(c.get('files'), 'call %d files' % n) + top_files:
            if (f['path'], f['sha256']) not in seen:
                seen.add((f['path'], f['sha256']))
                files.append(f)
        calls.append({'i': n, 'sha256': sha, 'files': files})
    step = qj.get('step') if isinstance(qj.get('step'), str) else qj.get('title')
    if not isinstance(step, str) or not step.strip():
        raise Refused('%s has no title' % path)
    for k in ('branch', 'commit'):
        if not isinstance(qj.get(k), str) or not qj[k]:
            raise Refused('%s has no %s' % (path, k))
    pr_url = qj.get('pr_url')
    if pr_url is not None and not isinstance(pr_url, str):
        raise Refused('%s: pr_url must be a string or null' % path)
    return {'step': step, 'branch': qj['branch'], 'commit': qj['commit'], 'pr_url': pr_url,
            'expires_at': expires_at, 'q_file': path, 'calls': calls}


def _pid(arg: Optional[int]) -> int:
    if arg is not None:
        return arg
    env = os.environ.get('CLAUDE_PID', '')
    if env.isdigit():
        return int(env)
    return os.getppid()


# -- commands ------------------------------------------------------------------------

def cmd_init(a: argparse.Namespace) -> int:
    base = state_base()
    base.mkdir(parents=True, exist_ok=True, mode=0o700)
    now = _now()
    stamp = time.strftime('%Y%m%d-%H%M', time.localtime(now))
    for _ in range(64):
        run_id = 'run-%s-%s' % (stamp, secrets.token_hex(2))
        path = base / (run_id + '.json')
        l = {
            'version': VERSION, 'run_id': run_id, 'machine': a.machine, 'mode': None,
            'state': 'running', 'step': 'start', 'updated_at': now, 'worktree': None,
            'pid': _pid(a.pid), 'codex_attempt': None, 'questions': [], 'outages': [],
            'skipped': [], 'fable_count': 0,
        }
        _check_write(l)
        try:
            fd = os.open(str(path), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        except FileExistsError:
            continue
        with os.fdopen(fd, 'wb') as f:
            f.write(_dump(l))
            f.flush()
            os.fsync(f.fileno())
        print('%s %s' % (run_id, path))
        return 0
    raise LedgerError('could not find a free run id in %s' % base)


def cmd_set(a: argparse.Namespace) -> int:
    pairs = _pairs(a.pairs)
    for parts, _ in pairs:
        if parts[0] in SET_REFUSED:
            raise Refused('set never writes %r (use progress for step and updated_at)' % parts[0])

    def change(l):
        for parts, value in pairs:
            _assign(l, parts, value, 'ledger')
    _update(a.run, change)
    return 0


def cmd_progress(a: argparse.Namespace) -> int:
    def change(l):
        l['step'] = a.step
        l['updated_at'] = max(_now(), l['updated_at'] + 1)
    _update(a.run, change)
    return 0


def cmd_question_add(a: argparse.Namespace) -> int:
    asked_at = a.asked_at if a.asked_at is not None else _now()
    irr = None
    if a.expires_at is not None and a.kind != 'irreversible':
        raise Refused('--expires-at is only for an irreversible question')
    if a.kind == 'irreversible':
        if not a.q_file:
            raise Refused('an irreversible question needs --q-file')
        if a.code is not None and a.expires_at is None:
            raise Refused("an irreversible question with a code needs --expires-at "
                          "(the daemon's, from lookup <code> --run <id>)")
        if a.expires_at is not None and a.expires_at <= asked_at:
            raise Refused('--expires-at must be after the ask time')
        irr = _irreversible_block(a.q_file, asked_at,
                                  a.expires_at if a.expires_at is not None else asked_at + EXPIRY_S)

    def change(l):
        if any(q.get('qid') == a.qid for q in l['questions']):
            raise Refused('question %r already exists (use question-set)' % a.qid)
        q = {'qid': a.qid, 'code': _fold(a.code), 'kind': a.kind}
        if a.batch is not None:
            q['batch'] = a.batch
        q.update({'asked_at': asked_at, 'deadline': a.deadline, 'status': OPEN, 'answer': None,
                  'source': None, 'answered_by': None, 'written_by_session': None})
        if a.q_file and irr is None:
            q['q_file'] = os.path.abspath(a.q_file)
        if irr is not None:
            q['irreversible'] = irr
        l['questions'].append(q)
    _update(a.run, change)
    return 0


def cmd_question_set(a: argparse.Namespace) -> int:
    pairs = _pairs(a.pairs)
    for parts, _ in pairs:
        if parts[0] == 'qid':
            raise Refused('question-set never changes qid')

    def change(l):
        q = _question(l, a.qid)
        for parts, value in pairs:
            _assign(q, parts, value, 'question %s' % a.qid)
        if any(parts == ['code'] for parts, _ in pairs):
            q['code'] = _fold(q['code'])
        if q.get('kind') not in KINDS:
            raise Refused('kind must be one of %s' % '|'.join(KINDS))
    _update(a.run, change)
    return 0


def cmd_outage_open(a: argparse.Namespace) -> int:
    def change(l):
        for o in l['outages']:
            if o.get('to') is None and o.get('verb') == a.verb and o.get('error') == a.error:
                return
        l['outages'].append({'from': _now(), 'to': None, 'verb': a.verb, 'error': a.error})
    _update(a.run, change)
    return 0


def cmd_outage_close(a: argparse.Namespace) -> int:
    def change(l):
        now = _now()
        for o in l['outages']:
            if isinstance(o, dict) and o.get('to') is None:
                o['to'] = max(now, o['from']) if _is_int(o.get('from')) else now
    _update(a.run, change)
    return 0


def cmd_skip(a: argparse.Namespace) -> int:
    _update(a.run, lambda l: l['skipped'].append(a.text))
    return 0


def cmd_list_add(a: argparse.Namespace) -> int:
    if a.field not in TEXT_LISTS:
        raise Refused('--field must be one of %s' % ', '.join(TEXT_LISTS))
    _update(a.run, lambda l: l.setdefault(a.field, []).append(a.text))
    return 0


def cmd_privacy_alert_add(a: argparse.Namespace) -> int:
    try:
        obj = json.loads(a.json)
    except ValueError:
        raise Refused('--json is not JSON: %r' % a.json) from None
    if not isinstance(obj, dict):
        raise Refused('--json must be one JSON object')
    if _has_ran(obj):
        raise Refused('%r is never written: it comes from the run\'s ran.jsonl' % RAN)

    def change(l):
        alerts = l.setdefault('privacy_alerts', [])
        if obj not in alerts:          # an alert is recorded once, never sent again
            alerts.append(obj)
    _update(a.run, change)
    return 0


def cmd_show(a: argparse.Namespace) -> int:
    l = _read(ledger_path(a.run))
    ran = read_ran(l['run_id'])
    for q in l['questions']:
        irr = q.get('irreversible') if q['kind'] == 'irreversible' else None
        if not irr:
            continue
        for c in irr['calls']:
            c[RAN] = q['code'] is not None and (_fold(q['code']), c['i']) in ran
    sys.stdout.write(json.dumps(l, indent=2, ensure_ascii=False) + '\n')
    return 0


def _parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog='ledger.py', description='The run ledger of an autonomous guy-loop run.')
    sub = p.add_subparsers(dest='cmd', required=True)

    s = sub.add_parser('init', help='make a run id and write a new ledger')
    s.add_argument('--machine', required=True, choices=MACHINES)
    s.add_argument('--pid', type=int, help='session pid (default: $CLAUDE_PID, else the parent pid)')
    s.set_defaults(fn=cmd_init)

    s = sub.add_parser('set', help='set top-level fields: key=<json>')
    s.add_argument('--run', required=True)
    s.add_argument('pairs', nargs='+', metavar='key=<json>')
    s.set_defaults(fn=cmd_set)

    s = sub.add_parser('progress', help='record a step change (the only writer of updated_at)')
    s.add_argument('--run', required=True)
    s.add_argument('--step', required=True)
    s.set_defaults(fn=cmd_progress)

    s = sub.add_parser('question-add', help='record a new question')
    s.add_argument('--run', required=True)
    s.add_argument('--qid', required=True)
    s.add_argument('--kind', required=True, choices=KINDS)
    s.add_argument('--deadline', required=True, type=int, help='epoch seconds')
    s.add_argument('--code')
    s.add_argument('--q-file', dest='q_file')
    s.add_argument('--batch')
    s.add_argument('--asked-at', dest='asked_at', type=int, help='epoch seconds (default: now)')
    s.add_argument('--expires-at', dest='expires_at', type=int,
                   help="irreversible: the daemon's expires_at (lookup <code>); required with --code")
    s.set_defaults(fn=cmd_question_add)

    s = sub.add_parser('question-set', help='set question fields: key=<json>')
    s.add_argument('--run', required=True)
    s.add_argument('--qid', required=True)
    s.add_argument('pairs', nargs='+', metavar='key=<json>')
    s.set_defaults(fn=cmd_question_set)

    s = sub.add_parser('outage-open', help='record an outage (an open one with the same verb and error is kept)')
    s.add_argument('--run', required=True)
    s.add_argument('--verb', required=True)
    s.add_argument('--error', required=True)
    s.set_defaults(fn=cmd_outage_open)

    s = sub.add_parser('outage-close', help='close every open outage')
    s.add_argument('--run', required=True)
    s.set_defaults(fn=cmd_outage_close)

    s = sub.add_parser('skip', help='record a skipped step')
    s.add_argument('--run', required=True)
    s.add_argument('--text', required=True)
    s.set_defaults(fn=cmd_skip)

    s = sub.add_parser('list-add', help='append text to one of the report lists')
    s.add_argument('--run', required=True)
    s.add_argument('--field', required=True)
    s.add_argument('--text', required=True)
    s.set_defaults(fn=cmd_list_add)

    s = sub.add_parser('privacy-alert-add', help='append one object to privacy_alerts (kept once)')
    s.add_argument('--run', required=True)
    s.add_argument('--json', required=True, help='one JSON object, e.g. {"term_sha256": …, "commit": …}')
    s.set_defaults(fn=cmd_privacy_alert_add)

    s = sub.add_parser('show', help='print the ledger, with ran derived from ran.jsonl')
    s.add_argument('--run', required=True)
    s.set_defaults(fn=cmd_show)
    return p


def main(argv: Optional[List[str]] = None) -> int:
    a = _parser().parse_args(argv)
    try:
        return a.fn(a)
    except Refused as e:
        print('ledger.py: %s' % e, file=sys.stderr)
        return 2
    except (LedgerError, OSError) as e:
        print('ledger.py: %s' % e, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
