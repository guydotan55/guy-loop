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

Exact terms: the non-blank lines of the terms file, plus every consultant
`sources` entry in the ledger (session ids, memory files) and the basename of
each such entry. Matching is exact and case-sensitive.

Shape patterns: UUID-like, phone-like, a home folder path, the chat app's
user and group ids, `@lid`. Shape hits are listed for the user, never changed.

scan: the added lines (and new file names) of every commit in B..HEAD, or
B..REF with --upto, every commit message in that range, and the current
branch name. Prints
    {"exact": [{"term_sha256", "commit", "where": "diff|message|branch"}],
     "shape": [{"pattern", "commit", "where", "excerpt"}]}
A branch hit has commit null. Output never contains a term: exact hits carry
only the term's sha256, and every term in an excerpt is `<redacted>`.

fix: replaces every exact term in the tracked files with `<redacted>`, then
squashes onto the squash base (`origin/<branch>` when that exists, else B;
never a pushed commit, so the push needs no force) with one commit whose
message is M, then scans squash-base..HEAD again and prints that scan plus
{"squash_base", "redacted": [{"term_sha256", "files"}]}. The work tree must
have no uncommitted changes to tracked files. A term in a file name or in
the branch name is not rewritten: it stays an exact hit (rename it).

text: the same exact + shape scan of one file (PR title, body, comment);
hits have where "text" and commit null.

Exit codes:
    0  no exact hit (shape hits may be listed); visibility always exits 0
    1  exact hits (scan, text), or still dirty after fix: do not push or post
    2  usage
    3  runtime error (not a repo, bad ref, unreadable ledger or file, dirty
       work tree for fix, a git command failed): do not push or post
    4  terms file missing or unreadable ("terms file missing")
Python 3.9 stdlib only.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

REDACTED = '<redacted>'
EXCERPT_MAX = 200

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

def load_terms(terms_file: str, ledger_file: str) -> List[str]:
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
    return order_terms(terms | ledger_terms(ledger))


def ledger_terms(ledger: Dict[str, Any]) -> Set[str]:
    """Every consultant `sources` entry of the ledger and its basename."""
    terms: Set[str] = set()
    for q in ledger.get('questions') or []:
        if not isinstance(q, dict):
            continue
        for s in q.get('sources') or []:
            if not isinstance(s, str):
                continue
            s = s.strip()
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


def clean(obj: Any, terms: Sequence[str]) -> Any:
    """Every string in the output passes through redact()."""
    if isinstance(obj, str):
        return redact(obj, terms)
    if isinstance(obj, list):
        return [clean(v, terms) for v in obj]
    if isinstance(obj, dict):
        return {k: clean(v, terms) for k, v in obj.items()}
    return obj


# ----------------------------------------------------------------------- git

def git(*args: str, check: bool = True) -> str:
    p = subprocess.run(['git', *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and p.returncode != 0:
        raise Fail(3, 'git %s failed' % args[0])
    return p.stdout.decode('utf-8', 'surrogateescape')


def git_ok(*args: str) -> bool:
    return subprocess.run(['git', *args], stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL).returncode == 0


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
    common = ['-p', '-U0', '--text', '--no-color', '--no-ext-diff', '--no-renames']
    if parents:
        out = git('diff', *common, parents[0], commit)
    else:
        out = git('diff-tree', '--root', *common, commit)
    lines: List[str] = []
    in_hunk = False
    for line in out.split('\n'):
        if line.startswith('diff --git '):
            in_hunk = False
        elif not in_hunk and line.startswith('+++ '):
            lines.append(line[4:])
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

def redact_tracked(terms: Sequence[str]) -> List[Dict[str, Any]]:
    top = git('rev-parse', '--show-toplevel').strip()
    names = [n for n in git('ls-files', '-z').split('\0') if n]
    enc = [(t, t.encode('utf-8')) for t in terms]
    per_term: Dict[str, List[str]] = {}
    for name in names:
        path = os.path.join(top, name)
        if os.path.islink(path) or not os.path.isfile(path):
            continue
        with open(path, 'rb') as f:
            data = f.read()
        new = data
        for t, tb in enc:
            if tb in new:
                new = new.replace(tb, REDACTED.encode())
                per_term.setdefault(t, []).append(name)
        if new != data:
            mode = os.stat(path).st_mode
            tmp = path + '.privacy-scan.tmp'
            with open(tmp, 'wb') as f:
                f.write(new)
            os.chmod(tmp, mode & 0o7777)
            os.replace(tmp, path)
    return [{'term_sha256': term_hash(t), 'files': files} for t, files in per_term.items()]


def cmd_fix(a: argparse.Namespace) -> int:
    terms = load_terms(a.terms, a.ledger)
    os.chdir(git('rev-parse', '--show-toplevel').strip())
    branch = current_branch()
    if not branch:
        raise Fail(3, 'HEAD is not on a branch')
    if git('status', '--porcelain', '--untracked-files=no').strip():
        raise Fail(3, 'uncommitted changes to tracked files; commit them first')
    remote = 'refs/remotes/origin/' + branch
    squash_ref = remote if git_ok('rev-parse', '--verify', '--quiet', remote + '^{commit}') else a.base
    squash_base = resolve(squash_ref)
    redacted = redact_tracked(terms)
    git('reset', '--soft', squash_base)
    git('add', '-u')
    if not git_ok('diff', '--cached', '--quiet'):
        git('commit', '-q', '-m', a.message)
    hits = scan_range(squash_base, 'HEAD', terms)
    out = hits.result()
    out['squash_base'] = squash_base
    out['redacted'] = redacted
    emit(out, terms)
    return 1 if hits.exact else 0


# ------------------------------------------------------------------ commands

def emit(obj: Dict[str, Any], terms: Sequence[str]) -> None:
    sys.stdout.write(json.dumps(clean(obj, terms), indent=2, ensure_ascii=False) + '\n')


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
    terms = load_terms(a.terms, a.ledger)
    hits = scan_range(a.base, a.upto, terms)
    emit(hits.result(), terms)
    return 1 if hits.exact else 0


def cmd_text(a: argparse.Namespace) -> int:
    terms = load_terms(a.terms, a.ledger)
    try:
        with open(a.file, 'r', encoding='utf-8', errors='surrogateescape') as f:
            text = f.read()
    except OSError:
        raise Fail(3, 'text file unreadable')
    hits = Hits(terms)
    for line in text.split('\n'):
        hits.line(line, None, 'text')
    emit(hits.result(), terms)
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
