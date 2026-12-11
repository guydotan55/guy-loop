#!/usr/bin/env python3
"""Privacy check for what an autonomous guy-loop run pushes or posts
(references/autonomous.md, section 13).

    privacy-scan.py visibility
    privacy-scan.py scan --base B [--upto REF] --terms FILE --ledger L
    privacy-scan.py fix  --base B --terms FILE --ledger L --message M
    privacy-scan.py text --file F --terms FILE --ledger L

Run inside the repo. `L` is the run ledger's path (scripts/ledger.py).

visibility: prints `public` or `private` from `gh repo view --json
visibility`. Any error, no remote or an odd answer prints `public`.

Exact terms: the non-blank lines of the terms file, plus, from the ledger,
every consultant `sources` entry and its basename, and every
`written_by_session`. A source written `recall:<id>`, `memory:<file>` or
`item:<id>` adds the bare value (and its basename); `repo:<path>:<line>`
points into the repo itself and adds nothing. Matching is exact and
case-sensitive. Terms shorter than 3 characters are skipped; only their
count is reported (stderr, and "short_terms_skipped" in the output).

Shape patterns: UUID-like, phone-like, a home folder path, the chat app's
user and group ids, `@lid`. Shape hits are listed for the user, never changed.

scan: the added lines (and new file names) of every commit in B..HEAD, or
B..REF with --upto, every commit message in that range, and the current
branch name. Prints
    {"exact": [{"term_sha256", "commit", "where": "diff|message|branch"}],
     "shape": [{"pattern", "commit", "where", "excerpt"}]}
A branch hit has commit null. Output never contains a term: exact hits carry
only the term's sha256, and every term in an excerpt or a file name is
`<redacted>` (the hex fields commit, term_sha256 and squash_base are printed
whole).

fix: replaces every exact term with `<redacted>` in the tracked files the
branch changed (merge-base(B, HEAD)..HEAD; files the branch never touched
stay as the base has them), then squashes onto the squash base with one
commit whose message is M. The squash base is `origin/<branch>` when that
exists (exit 3 if it is not an ancestor of HEAD), else the merge base of B
and HEAD, so newer commits on B are never reverted; never a pushed commit,
so the push needs no force. Then it scans squash-base..HEAD again and
prints that scan plus {"squash_base", "redacted": [{"term_sha256", "files"}], "unfixable": […]}.
The work tree must have no uncommitted changes to tracked files. Symlinks
(the file or a folder on its way) are never followed, and a file with NUL
bytes is never rewritten: it is listed under "unfixable" and fix exits 1. A
term in a file name or in the branch name is not rewritten: it stays an exact
hit (rename it).

text: the same exact + shape scan of one file (PR title, body, comment);
hits have where "text" and commit null.

Exit codes:
    0  no exact hit (shape hits may be listed); visibility always exits 0
    1  exact hits (scan, text), or still dirty or unfixable after fix: do not
       push or post
    2  usage
    3  runtime error (not a repo, bad ref, unreadable ledger or file, dirty
       work tree for fix, origin/<branch> not an ancestor of HEAD, a git
       command failed or timed out): do not push
       or post. Each git call times out after PRIVACY_SCAN_GIT_TIMEOUT
       seconds (default 300).
    4  terms file missing or unreadable ("terms file missing")
Python 3.9 stdlib only.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REDACTED = '<redacted>'
EXCERPT_MAX = 200
MIN_TERM = 3            # shorter terms would redact half the repo; they are skipped and counted
GIT_TIMEOUT_DEFAULT = 300.0

# Two of these, written out, would trip the repo's own hygiene grep, so they
# are built by concatenation (plan review P-4).
_HOME = '/Us' + 'ers/'
_USER_ID = '@s\\.whats' + 'app\\.net'
_GROUP_ID = '@g' + '\\.us'
SHAPES: List[Tuple[str, 're.Pattern[str]']] = [
    ('UUID-like', re.compile(
        r'(?<![0-9A-Fa-f])[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-'
        r'[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}(?![0-9A-Fa-f])')),
    # +<country><number> with optional separators, or a bare 11-15 digit run
    # (the chat app's ids). Ten-digit epoch seconds stay out.
    ('phone-like', re.compile(
        r'(?<![\w+])\+\d[\d ().-]{6,18}\d(?!\w)|(?<![\w-])\d{11,15}(?![\w-])')),
    (_HOME, re.compile(re.escape(_HOME))),
    (_USER_ID.replace('\\', ''), re.compile(_USER_ID)),
    ('@lid', re.compile(r'@lid\b')),
    (_GROUP_ID.replace('\\', ''), re.compile(_GROUP_ID + r'\b')),
]


class Fail(Exception):
    def __init__(self, code: int, msg: str) -> None:
        super().__init__(msg)
        self.code = code
        self.msg = msg


# --------------------------------------------------------------------- terms

def load_terms(terms_file: str, ledger_file: str) -> Tuple[List[str], int]:
    """The exact terms, and how many were skipped as shorter than MIN_TERM."""
    try:
        with open(terms_file, 'r', encoding='utf-8') as f:
            raw = f.read()
    except (OSError, UnicodeDecodeError):
        raise Fail(4, 'terms file missing')
    terms = set(t.strip() for t in raw.splitlines())
    try:
        with open(ledger_file, 'r', encoding='utf-8') as f:
            ledger = json.load(f)
    except (OSError, ValueError):
        raise Fail(3, 'ledger unreadable')
    if not isinstance(ledger, dict):
        raise Fail(3, 'ledger unreadable')
    terms = set(t for t in terms | ledger_terms(ledger) if t)
    short = set(t for t in terms if len(t) < MIN_TERM)
    if short:
        print('privacy-scan: skipped %d terms shorter than %d characters' % (len(short), MIN_TERM),
              file=sys.stderr)
    return order_terms(terms - short), len(short)


SOURCE_PREFIXES = ('recall:', 'memory:', 'item:')     # the bare value after these is private
PUBLIC_SOURCE = 'repo:'                                 # repo:<path>:<line> points into the repo itself


def ledger_terms(ledger: Dict[str, Any]) -> Set[str]:
    """Every consultant `sources` value of the ledger (prefix stripped) and its
    basename, and every `written_by_session`."""
    terms: Set[str] = set()
    for q in ledger.get('questions') or []:
        if not isinstance(q, dict):
            continue
        w = q.get('written_by_session')
        if isinstance(w, str):
            terms.add(w.strip())
        for s in q.get('sources') or []:
            if not isinstance(s, str):
                continue
            s = s.strip()
            if s.startswith(PUBLIC_SOURCE):
                continue
            for p in SOURCE_PREFIXES:
                if s.startswith(p):
                    s = s[len(p):].strip()
                    break
            terms.add(s)
            terms.add(os.path.basename(s.rstrip('/')))
    return terms


def order_terms(terms: Set[str]) -> List[str]:
    """Drop blanks; longest first, so a term inside a longer term never splits it."""
    return sorted((t for t in terms if t), key=lambda t: (-len(t), t))


def term_hash(term: str) -> str:
    return hashlib.sha256(term.encode('utf-8')).hexdigest()


def redact(s: str, terms: Sequence[str]) -> str:
    for t in terms:
        if t in s:
            s = s.replace(t, REDACTED)
    return s


HEX_FIELDS = ('commit', 'term_sha256', 'squash_base')   # never text: printed whole


def clean(obj: Any, terms: Sequence[str]) -> Any:
    """Every output string passes through redact(), except the hex fields."""
    if isinstance(obj, str):
        return redact(obj, terms)
    if isinstance(obj, list):
        return [clean(v, terms) for v in obj]
    if isinstance(obj, dict):
        return {k: v if k in HEX_FIELDS and isinstance(v, str) else clean(v, terms)
                for k, v in obj.items()}
    return obj


# ----------------------------------------------------------------------- git

def git_timeout() -> float:
    """Seconds per git call: PRIVACY_SCAN_GIT_TIMEOUT if set and positive, else 300."""
    try:
        t = float(os.environ.get('PRIVACY_SCAN_GIT_TIMEOUT', ''))
    except ValueError:
        return GIT_TIMEOUT_DEFAULT
    return t if t > 0 else GIT_TIMEOUT_DEFAULT


def _git_name(args: Sequence[str]) -> str:
    for a in args:
        if not a.startswith('-') and '=' not in a:
            return a
    return '?'


def _run_git(args: Sequence[str], **kw: Any) -> 'subprocess.CompletedProcess[bytes]':
    try:
        return subprocess.run(['git', *args], timeout=git_timeout(), **kw)
    except subprocess.TimeoutExpired:
        raise Fail(3, 'git %s timed out' % _git_name(args)) from None
    except OSError:
        raise Fail(3, 'git could not be run') from None


def git(*args: str, check: bool = True) -> str:
    p = _run_git(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and p.returncode != 0:
        raise Fail(3, 'git %s failed' % _git_name(args))
    return p.stdout.decode('utf-8', 'surrogateescape')


def git_ok(*args: str) -> bool:
    return _run_git(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def resolve(ref: str) -> str:
    out = git('rev-parse', '--verify', '--quiet', ref + '^{commit}', check=False).strip()
    if not out:
        raise Fail(3, 'unknown ref')
    return out


def current_branch() -> Optional[str]:
    out = git('symbolic-ref', '--quiet', '--short', 'HEAD', check=False).strip()
    return out or None


def added_lines(commit: str) -> List[str]:
    """Added lines and new file names of one commit (first parent for merges)."""
    parents = git('rev-list', '--parents', '-n', '1', commit).split()[1:]
    common = ['--no-color', '--no-ext-diff', '--no-textconv', '--no-renames']
    if parents:
        cmd, rng = ['diff'], [parents[0], commit]
    else:
        cmd, rng = ['diff-tree', '--root', '-r', '--no-commit-id'], [commit]
    raw = ['-c', 'core.quotePath=false'] + cmd + common
    # New file names, unquoted and NUL-separated (never parsed out of `+++` lines).
    lines = [n for n in git(*raw, '--name-only', '-z', '--diff-filter=A', *rng).split('\0') if n]
    out = git(*raw, '-p', '-U0', '--text', *rng)
    in_hunk = False
    for line in out.split('\n'):
        if line.startswith('diff --git '):
            in_hunk = False
        elif line.startswith('@@'):
            in_hunk = True
        elif in_hunk and line.startswith('+'):
            lines.append(line[1:])
    return lines


# ---------------------------------------------------------------------- scan

class Hits:
    def __init__(self, terms: Sequence[str]) -> None:
        self.terms = terms
        self.exact: List[Dict[str, Any]] = []
        self.shape: List[Dict[str, Any]] = []
        self._seen = set()

    def line(self, text: str, commit: Optional[str], where: str) -> None:
        for t in self.terms:
            if t in text:
                h = term_hash(t)
                key = ('e', h, commit, where)
                if key not in self._seen:
                    self._seen.add(key)
                    self.exact.append({'term_sha256': h, 'commit': commit, 'where': where})
        for name, rx in SHAPES:
            if rx.search(text):
                excerpt = redact(text.strip(), self.terms)[:EXCERPT_MAX]
                key = ('s', name, commit, where, excerpt)
                if key not in self._seen:
                    self._seen.add(key)
                    self.shape.append({'pattern': name, 'commit': commit,
                                       'where': where, 'excerpt': excerpt})

    def result(self) -> Dict[str, Any]:
        return {'exact': self.exact, 'shape': self.shape}


def scan_range(base: str, upto: str, terms: Sequence[str]) -> Hits:
    b = resolve(base)
    u = resolve(upto)
    hits = Hits(terms)
    commits = git('rev-list', '--reverse', '%s..%s' % (b, u)).split()
    for c in commits:
        for line in added_lines(c):
            hits.line(line, c, 'diff')
        for line in git('log', '-1', '--format=%B', c).split('\n'):
            hits.line(line, c, 'message')
    branch = current_branch()
    if branch:
        hits.line(branch, None, 'branch')
    return hits


# ----------------------------------------------------------------------- fix

def _read_regular(path: str) -> Optional[Tuple[bytes, int]]:
    """(bytes, mode) of a regular file reached without any symlink, else None."""
    if os.path.realpath(path) != path:          # a symlink: the file or a folder on the way
        return None
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    except OSError:
        return None
    with os.fdopen(fd, 'rb') as f:
        st = os.fstat(f.fileno())
        if not stat.S_ISREG(st.st_mode):
            return None
        return f.read(), st.st_mode & 0o7777


def _write_beside(path: str, data: bytes, mode: int) -> None:
    """Replace path with data: a private temp file in the same folder, then rename."""
    fd, tmp = tempfile.mkstemp(prefix='.privacy-scan.', dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, 'wb') as f:
            os.fchmod(f.fileno(), mode)
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


def redact_tracked(terms: Sequence[str], since: str) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    """Redact terms in the tracked regular files changed in since..HEAD. Returns
    (redacted, unfixable): files with NUL bytes are never rewritten and come
    back as unfixable."""
    top = os.path.realpath(git('rev-parse', '--show-toplevel').strip())
    tracked = set(n for n in git('ls-files', '-z').split('\0') if n)
    changed = git('-c', 'core.quotePath=false', 'diff', '--name-only', '-z', '--no-renames',
                  '--no-ext-diff', since, 'HEAD').split('\0')
    names = sorted(set(n for n in changed if n) & tracked)
    enc = [(t, t.encode('utf-8')) for t in terms]
    per_term: Dict[str, List[str]] = {}
    unfixable: Dict[str, List[str]] = {}
    for name in names:
        got = _read_regular(os.path.join(top, name))
        if got is None:
            continue
        data, mode = got
        if b'\0' in data:
            for t, tb in enc:
                if tb in data:
                    unfixable.setdefault(t, []).append(name)
            continue
        new = data
        for t, tb in enc:
            if tb in new:
                new = new.replace(tb, REDACTED.encode())
                per_term.setdefault(t, []).append(name)
        if new != data:
            _write_beside(os.path.join(top, name), new, mode)
    return ([{'term_sha256': term_hash(t), 'files': f} for t, f in per_term.items()],
            [{'term_sha256': term_hash(t), 'files': f} for t, f in unfixable.items()])


def cmd_fix(a: argparse.Namespace) -> int:
    terms, short = load_terms(a.terms, a.ledger)
    os.chdir(git('rev-parse', '--show-toplevel').strip())
    branch = current_branch()
    if not branch:
        raise Fail(3, 'HEAD is not on a branch')
    if git('status', '--porcelain', '--untracked-files=no').strip():
        raise Fail(3, 'uncommitted changes to tracked files; commit them first')
    head = resolve('HEAD')
    fork = git('merge-base', resolve(a.base), head, check=False).strip()
    if not fork:
        raise Fail(3, 'no merge base with the base ref')
    remote = 'refs/remotes/origin/' + branch
    if git_ok('rev-parse', '--verify', '--quiet', remote + '^{commit}'):
        squash_base = resolve(remote)
        if not git_ok('merge-base', '--is-ancestor', squash_base, head):
            raise Fail(3, 'origin/<branch> is not an ancestor of HEAD; fetch and rebase first')
    else:
        squash_base = fork                  # never the base's tip: that would revert its newer commits
    redacted, unfixable = redact_tracked(terms, fork)
    git('reset', '--soft', squash_base)
    git('add', '-u')
    if not git_ok('diff', '--cached', '--quiet'):
        git('commit', '-q', '-m', a.message)
    hits = scan_range(squash_base, 'HEAD', terms)
    out = hits.result()
    out['squash_base'] = squash_base
    out['redacted'] = redacted
    out['unfixable'] = unfixable
    emit(out, terms, short)
    return 1 if hits.exact or unfixable else 0


# ------------------------------------------------------------------ commands

def emit(obj: Dict[str, Any], terms: Sequence[str], short: int = 0) -> None:
    if short:
        obj['short_terms_skipped'] = short
    sys.stdout.write(json.dumps(clean(obj, terms), indent=2, ensure_ascii=True) + '\n')


def cmd_visibility(a: argparse.Namespace) -> int:
    vis = 'public'
    try:
        p = subprocess.run(['gh', 'repo', 'view', '--json', 'visibility'],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=60)
        if p.returncode == 0:
            v = json.loads(p.stdout.decode('utf-8'))
            if isinstance(v, dict) and v.get('visibility') == 'PRIVATE':
                vis = 'private'
    except (OSError, ValueError, subprocess.SubprocessError):
        pass
    print(vis)
    return 0


def cmd_scan(a: argparse.Namespace) -> int:
    terms, short = load_terms(a.terms, a.ledger)
    hits = scan_range(a.base, a.upto, terms)
    emit(hits.result(), terms, short)
    return 1 if hits.exact else 0


def cmd_text(a: argparse.Namespace) -> int:
    terms, short = load_terms(a.terms, a.ledger)
    try:
        with open(a.file, 'r', encoding='utf-8', errors='surrogateescape') as f:
            text = f.read()
    except OSError:
        raise Fail(3, 'text file unreadable')
    hits = Hits(terms)
    for line in text.split('\n'):
        hits.line(line, None, 'text')
    emit(hits.result(), terms, short)
    return 1 if hits.exact else 0


def _parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog='privacy-scan.py', description=__doc__.split('\n')[0])
    sub = p.add_subparsers(dest='cmd', required=True)
    sub.add_parser('visibility', help='public|private (unknown = public)')

    def common(s: argparse.ArgumentParser) -> None:
        s.add_argument('--terms', required=True, help='private file, one exact term per line')
        s.add_argument('--ledger', required=True, help='the run ledger path')

    s = sub.add_parser('scan', help='scan commits, messages and the branch name')
    s.add_argument('--base', required=True)
    s.add_argument('--upto', default='HEAD')
    common(s)
    s = sub.add_parser('fix', help='redact exact terms and squash onto an unpushed base')
    s.add_argument('--base', required=True)
    s.add_argument('--message', required=True)
    common(s)
    s = sub.add_parser('text', help='scan one file of PR text')
    s.add_argument('--file', required=True)
    common(s)
    return p


def main(argv: Optional[List[str]] = None) -> int:
    a = _parser().parse_args(argv)
    cmds = {'visibility': cmd_visibility, 'scan': cmd_scan, 'fix': cmd_fix, 'text': cmd_text}
    try:
        return cmds[a.cmd](a)
    except Fail as e:
        print('privacy-scan: ' + e.msg, file=sys.stderr)
        return e.code


if __name__ == '__main__':
    sys.exit(main())
