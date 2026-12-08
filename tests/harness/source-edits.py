"""The port's source edits in a copy of upstream's release, for the harness's C build (run.sh): the C that the converter
reads, built by C's rules.

    python3 source-edits.py TREE BUILD UPSTREAM PREFIX EDITS...

TREE is upstream's release, extracted (its top directory, openssl-3.5.10); BUILD the C build's directory, configured,
whose generated files (`make build_generated`: include/openssl/bio.h from bio.h.in) are edited there; UPSTREAM the
port's upstream/openssl-3.5.10; PREFIX the edits' name for the tree's top (libraries/openssl/); EDITS the
source-edits.txt files (convert/'s and convert/tests/'s), read as kpp's converter reads them
(compiler/src/Converter/SourceEdits.inl): `@ FILE: why`, then the old text's lines after `- ` and the new text's after
`+ ` (a lone `-` or `+` an empty line); every occurrence of the old text in FILE becomes the new text, in the file's
own line endings, and an old text the file does not have is an error.

Then each file of TREE that UPSTREAM has and no edit changed becomes a link to UPSTREAM's, the same bytes: the C build
compiles upstream's files where the converter reads them as they are, so that the coverage that tools/ports/plant.py
reads names them below upstream/ (an edited file is the tree's own, and plant.py leaves its lines out).
"""
import hashlib
import os
import sys


def read_edits(path):
    edits = []
    errors = []
    with open(path, encoding='latin-1', newline='') as f:  # (bytes, as the C files are read)
        lines = f.read().split('\n')
    for number, line in enumerate(lines, 1):
        if line.endswith('\r'):
            line = line[:-1]
        if not line or line.startswith('#'):
            continue
        if line.startswith('@'):
            colon = line.find(': ')
            if len(line) < 3 or line[1] != ' ' or colon < 0:
                errors.append('%s:%d: `%s` is not `@ FILE: why`' % (path, number, line))
                continue
            edits.append({'file': line[2:colon], 'why': line[colon + 2:], 'from': None, 'to': None, 'line': number})
            continue
        if line[0] not in '-+' or (len(line) > 1 and line[1] != ' ') or not edits:
            errors.append('%s:%d: `%s` is not `- old line` or `+ new line` after an `@ FILE: why` line'
                          % (path, number, line))
            continue
        edit = edits[-1]
        text = line[2:]
        key = 'from' if line[0] == '-' else 'to'
        if key == 'from' and edit['to'] is not None:
            errors.append('%s:%d: an old line after the new ones' % (path, number))
            continue
        edit[key] = text if edit[key] is None else edit[key] + '\n' + text
    for edit in edits:
        if edit['from'] is None:
            errors.append('%s:%d: the edit of %s has no old text' % (path, edit['line'], edit['file']))
        if edit['to'] is None:
            edit['to'] = ''
    return edits, errors


def main():
    if len(sys.argv) < 6:
        print(__doc__.strip().split('\n\n')[1], file=sys.stderr)
        sys.exit(2)
    tree, build, upstream, prefix = [os.path.abspath(a) for a in sys.argv[1:4]] + [sys.argv[4]]
    edits, errors = [], []
    for path in sys.argv[5:]:
        e, r = read_edits(path)
        edits += e
        errors += r
    edited = set()
    texts = {}
    for edit in edits:
        if not edit['file'].startswith(prefix):
            errors.append('%s: not below %s' % (edit['file'], prefix))
            continue
        relative = edit['file'][len(prefix):]
        if relative not in texts:
            path = os.path.join(tree, relative)
            if not os.path.isfile(path):
                path = os.path.join(build, relative)
            if not os.path.isfile(path):
                errors.append('%s: no such file in %s or %s' % (relative, tree, build))
                continue
            with open(path, 'rb') as f:
                texts[relative] = (path, f.read().decode('latin-1'))
        path, text = texts[relative]
        crlf = '\r\n' in text
        old = edit['from'].replace('\n', '\r\n') if crlf else edit['from']
        new = edit['to'].replace('\n', '\r\n') if crlf else edit['to']
        count = 0
        at = text.find(old)
        while at >= 0:
            text = text[:at] + new + text[at + len(old):]
            count += 1
            at = text.find(old, at + len(new))
        if count == 0:
            errors.append('%s does not have the edit\'s old text (%s)' % (edit['file'], edit['why'][:100]))
        texts[relative] = (path, text)
        edited.add(relative)
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        sys.exit(1)
    for path, text in texts.values():
        with open(path, 'wb') as f:
            f.write(text.encode('latin-1'))
    linked = 0
    for directory, _, files in os.walk(upstream):
        for name in files:
            source = os.path.join(directory, name)
            relative = os.path.relpath(source, upstream)
            target = os.path.join(tree, relative)
            if relative in edited or not os.path.isfile(target) or os.path.islink(target):
                continue
            with open(source, 'rb') as a, open(target, 'rb') as b:
                if hashlib.sha256(a.read()).digest() != hashlib.sha256(b.read()).digest():
                    print('%s differs from upstream/\'s: the archive is not upstream.json\'s' % relative,
                          file=sys.stderr)
                    sys.exit(1)
            os.remove(target)
            os.symlink(source, target)
            linked += 1
    print('%d edits in %d files; %d files linked to upstream/' % (len(edits), len(edited), linked))


if __name__ == '__main__':
    main()
