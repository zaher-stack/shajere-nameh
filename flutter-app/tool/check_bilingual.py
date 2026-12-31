#!/usr/bin/env python3
"""Bilingual coverage gate (report mode; --strict makes it a release blocker).

Scans Dart string literals under lib/, converts interpolations to positional
{0},{1},... templates, and checks every Arabic-script literal against the
generated catalog (lib/i18n_strings.dart):
  - wrapped in tr()/trf() and present in catalog  -> OK
  - wrapped but missing from catalog              -> MISSING KEY (falls back to fa)
  - bare literal not wrapped                      -> UNCOVERED (not migrated yet)
RegExp-pattern literals (technical) are allowlisted. Comments are ignored.

Exit code: 0 in report mode; with --strict, 1 if anything is uncovered/missing.
"""
import io, json, os, re, sys, unicodedata

ROOT = os.path.join(os.path.dirname(__file__), '..')
ALLOW_FILES = {'i18n.dart', 'i18n_strings.dart', 'jalali.dart'}
PATTERNS = {
    '[()\\[\\]{}،,._\\-*/\\\\|~+=<>@#$%^&!?;:]',
    '(بگ|خان|آغا|آقا|سلطان|میرزا|شیخ|حاج)',
    '(خانم|بیگم|بانو)',
    'شناسه:\\s*([0-9A-Za-z_-]+)',
    '(?:شخص مورد نظر|پروفایل دارای مغایرت):\\s*(.+?)\\s*(?:—|-|\\n|$)',
    'گزارش‌دهنده:\\s*(.+?)\\s*(?:\\(|$|\\n)',
    '(?:اصلاح مورد نیاز در Family Echo:|توضیحات:)\\s*\\r?\\n?',
    '[^\\d۰-۹٠-٩]',
    '[^ء-یa-z0-9\\s]',
}
ID_RE = re.compile(r'\$[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*')

def dart_decode(s):
    out, i = [], 0
    simple = {'n': '\n', 'r': '\r', 't': '\t', '\\': '\\', "'": "'", '"': '"', '$': '$'}
    while i < len(s):
        c = s[i]
        if c == '\\' and i + 1 < len(s):
            n = s[i + 1]
            if n in simple:
                out.append(simple[n]); i += 2; continue
            if n == 'u' and i + 2 < len(s) and s[i + 2] == '{':
                j = s.find('}', i + 3)
                if j > 0:
                    out.append(chr(int(s[i + 3:j], 16))); i = j + 1; continue
            if n == 'u' and i + 5 < len(s):
                try:
                    out.append(chr(int(s[i + 2:i + 6], 16))); i += 6; continue
                except ValueError:
                    pass
            out.append(c); i += 1; continue
        out.append(c); i += 1
    return ''.join(out)

def has_arabic_letters(s):
    for ch in s:
        if ord(ch) >= 0x0600 and unicodedata.category(ch).startswith('L'):
            return True
    return False

def load_catalog():
    path = os.path.join(ROOT, 'lib', 'i18n_strings.dart')
    cat = {}
    pair = re.compile(r'^\s*("(?:\\.|[^"])*"):\s*("(?:\\.|[^"])*"),?$')
    for ln in io.open(path, encoding='utf-8'):
        m = pair.match(ln.rstrip('\n'))
        if m:
            cat[json.loads(m.group(1))] = json.loads(m.group(2))
    return cat

def scan_literals(src):
    """Yield (start_offset, template_with_{k}, was_raw). Comments skipped."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if src.startswith('/*', i):
            depth = 1; i += 2
            while i < n and depth:
                if src.startswith('/*', i): depth += 1; i += 2
                elif src.startswith('*/', i): depth -= 1; i += 2
                else: i += 1
            continue
        raw = False
        qpos = i
        if c in 'rR' and i + 1 < n and src[i + 1] in '\'"':
            raw = True; qpos = i + 1; c = src[qpos]
        if c in '\'"':
            start = qpos
            triple = src.startswith(c * 3, qpos)
            j = qpos + (3 if triple else 1)
            buf = []
            counter = 0
            while j < n:
                if not raw and src[j] == '\\' and j + 1 < n:
                    buf.append(src[j:j + 2]); j += 2; continue
                if triple and src.startswith(c * 3, j):
                    j += 3; break
                if not triple and src[j] == c:
                    j += 1; break
                if not raw and src[j] == '$' and j + 1 < n:
                    if src[j + 1] == '{':
                        depth = 1; k = j + 2
                        while k < n and depth:
                            if src[k] == '{': depth += 1
                            elif src[k] == '}': depth -= 1
                            k += 1
                        buf.append('{%d}' % counter); counter += 1; j = k; continue
                    m = ID_RE.match(src, j)
                    if m:
                        buf.append('{%d}' % counter); counter += 1; j = m.end(); continue
                buf.append(src[j]); j += 1
            templ = ''.join(buf)
            if not raw:
                templ = dart_decode(templ)
            yield start, templ, i
            i = j; continue
        i += 1

def main():
    strict = '--strict' in sys.argv
    catalog = load_catalog()
    ok = wrapped_missing = uncovered = 0
    problems = []
    lib = os.path.join(ROOT, 'lib')
    for dirpath, _, files in os.walk(lib):
        for fn in sorted(files):
            if not fn.endswith('.dart') or fn in ALLOW_FILES:
                continue
            path = os.path.join(dirpath, fn)
            src = io.open(path, encoding='utf-8').read()
            for start, templ, _ in scan_literals(src):
                if not has_arabic_letters(templ) or templ in PATTERNS:
                    continue
                before = src[max(0, start - 24):start].rstrip()
                wrapped = before.endswith('tr(') or before.endswith('trf(')
                line = src.count('\n', 0, start) + 1
                rel = os.path.relpath(path, ROOT)
                if wrapped and templ in catalog:
                    ok += 1
                elif wrapped:
                    wrapped_missing += 1
                    problems.append(f'MISSING-KEY {rel}:{line} {templ[:60]!r}')
                else:
                    uncovered += 1
                    problems.append(f'UNCOVERED  {rel}:{line} {templ[:60]!r}')
    print(f'catalog entries: {len(catalog)}')
    print(f'wrapped+translated literals: {ok}')
    print(f'wrapped but missing key:     {wrapped_missing}')
    print(f'uncovered bare literals:     {uncovered}')
    for p in problems[:60]:
        print(' ', p)
    if len(problems) > 60:
        print(f'  ... and {len(problems) - 60} more')
    if strict and (wrapped_missing or uncovered):
        print('STRICT GATE: FAILED')
        return 1
    print('STRICT GATE: PASSED' if strict else 'report mode (use --strict for release gate)')
    return 0

if __name__ == '__main__':
    sys.exit(main())
