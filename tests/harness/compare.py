"""The harness's comparison (run.sh): each run's output and exit code from C's program and from the port's.

    python3 compare.py OUT KPP_RUNS

OUT/runs.txt names the runs; OUT/c-runs/RUN.out, .err and .exit are C's (and .out2, .err2, .exit2 a second time),
OUT/KPP_RUNS/RUN.out, .err and .exit the port's. Their texts are compared as they are, but for what differs from one
process to the next, in C as in kpp:
- the directories of the source files that OpenSSL's messages name (C's `@ ../openssl-3.5.10/test/evp_test.c:1025` is
  kpp's `@ evp_test.c:1025`: its converter writes __FILE__ as the file's name);
- the scratch tree's name, which each process makes its own (/tmp/kpp-openssl-tests-XXXXXX);
- the thread's number that ERR_print_errors puts first in each line (`40877487FA7F0000:error:...`);
- an address that a test prints (`0x7ffda673f593`).
A run whose C output differs from itself, the second time (its random data, its threads' order), is compared by its
results alone: its TAP lines (`ok 3 - test_x`, `not ok`, `1..9`, `# Subtest:`) and its exit code. Prints a line for
each run that differs, then the counts; exit code 0 when no run differs.
"""
import difflib
import os
import re
import sys

NORMALIZED = [
    (re.compile(r'(?:[A-Za-z0-9_.+-]+/)+([A-Za-z0-9_+-]+\.[ch])(?=[^A-Za-z0-9_]|$)', re.M), r'\1'),
    (re.compile(r'kpp-openssl-tests-[A-Za-z0-9]{6}'), 'kpp-openssl-tests-ROOT'),
    (re.compile(r'\b[0-9A-F]{16}(?=:error:)'), 'THREAD'),
    (re.compile(r'\b0x[0-9a-f]{12}\b'), '0xADDRESS'),
]
RESULT = re.compile(r'^\s*(?:(?:not )?ok \d+|1\.\.\d+|# Subtest: )')


def text(path):
    try:
        with open(path, encoding='utf-8', errors='replace') as f:
            s = f.read()
    except FileNotFoundError:
        return None
    for pattern, replacement in NORMALIZED:
        s = pattern.sub(replacement, s)
    return s


def results(s):
    return '\n'.join(line for line in (s or '').split('\n') if RESULT.match(line))


def outputs(directory, run, suffix=''):
    return [text(os.path.join(directory, run + ext + suffix)) for ext in ('.out', '.err', '.exit')]


def main():
    out = sys.argv[1]
    runs = open(os.path.join(out, 'runs.txt')).read().split()
    c_runs, kpp_runs = os.path.join(out, 'c-runs'), os.path.join(out, sys.argv[2])
    same = varying = 0
    differ = []
    lines = 0
    for run in runs:
        c, again, kpp = outputs(c_runs, run), outputs(c_runs, run, '2'), outputs(kpp_runs, run)
        lines += sum(s.count('\n') for s in c[:2] if s)
        if again[2] is not None and again != c:
            varying += 1
            c, kpp = [results(c[0]), results(c[1]), c[2]], [results(kpp[0]), results(kpp[1]), kpp[2]]
        if c == kpp:
            same += 1
            continue
        differ.append(run)
        print('--- %s: C\'s exit %s, kpp\'s %s' % (run, (c[2] or '').strip(), (kpp[2] or '').strip()))
        for a, b, name in ((c[0], kpp[0], 'stdout'), (c[1], kpp[1], 'stderr')):
            if a != b:
                diff = list(difflib.unified_diff((a or '').split('\n'), (b or '').split('\n'), 'C ' + name,
                                                 'kpp ' + name, n=0, lineterm=''))
                print('\n'.join(line[:200] for line in diff[2:10]))
    with open(os.path.join(out, 'differ.txt'), 'w') as f:
        f.write(''.join(run + '\n' for run in differ))
    if differ:
        print('openssl: OUTPUTS DIFFER in %d of %d runs (%s): C\'s in %s, kpp\'s in %s'
              % (len(differ), len(runs), os.path.join(out, 'differ.txt'), c_runs, kpp_runs))
        sys.exit(1)
    print('openssl: the same output from C and kpp in all %d runs (%d lines, and their exit codes; %d runs whose C '
          'output varies from one run to the next by their results)' % (len(runs), lines, varying))


if __name__ == '__main__':
    main()
