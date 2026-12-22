#!/bin/bash
# OpenSSL's differential harness, on Linux: OpenSSL's own tests, each run of tests/Programs.kpp, made by upstream's C
# and by the port, whose outputs must be the same. The C is upstream's release with the port's source edits and the
# harness's own of C's main (source-edits.py, c-edits.txt), built by OpenSSL's own build as README.md's C build is
# (linux-x86_64-clang no-asm no-shared no-dso no-module --openssldir=/etc/ssl, -DPEDANTIC -D__STDC_NO_ATOMICS__, and
# _GNU_SOURCE, as kpp reads glibc); the port's is kpp --test's program, src/ and tests/converted/. That program makes
# each run both ways, in the same scratch tree, directory and environment and with the same arguments:
# `--openssl-program RUN` with the converted program, and with `--openssl-c DIR` the C build's (tests/OpenSSLTests.kpp).
# The runs have one seed of test_random (OPENSSL_TEST_RAND_SEED), and C's are made twice. So are the port's: with the
# processor's instructions, instructions/'s code, and without them (OPENSSL_ia32cap), the converted C code in its place.
# compare.py compares each run's stdout, stderr and exit code, but for what differs from one process to the next (the
# source files' directories, the scratch tree's name, threads' numbers, addresses); a run whose C output varies from one
# time to the next (random data, threads' order) is compared by its results.
#   tests/harness/run.sh [OUT]   (OUT: build/harness; KPP: kpp, else the one on PATH; CC: clang, else KPP_CLANG;
#   OPENSSL_TARBALL: upstream's release archive, else downloaded from upstream/upstream.json's URL; RELEASE=1: kpp
#   --release; JOBS: runs at once, else the processors')
# Exit code 0 when every run's outputs are the same. The C build, and the outputs of its runs, stay in OUT for the next
# time with the same archive, source edits, CC and runs; OUT/c-harness is the C build's libcrypto and libssl whole, the
# program whose coverage tools/ports/plant.py reads (the runs' processes write its counts).
set -u
here=$(cd "$(dirname "$0")" && pwd)
port=$(cd "$here/../.." && pwd)
OUT=${1:-$port/build/harness}
KPP=${KPP:-kpp}
CC=${CC:-${KPP_CLANG:-clang}}
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}
mkdir -p "$OUT" && OUT=$(cd "$OUT" && pwd)
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) target=linux-x86_64-clang ;;
  *) echo "openssl: the harness runs on Linux, x86-64 (README.md's C build)"; exit 2 ;;
esac
field() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' \
  "$port/upstream/upstream.json" "$1"; }
digest() { if command -v sha256sum > /dev/null; then sha256sum "$@" | cut -d' ' -f1; else sha256 -q "$@"; fi; }
url=$(field url); sum=$(field sha256); top=$(field directory)

# The archive, upstream.json's.
archive=${OPENSSL_TARBALL:-$OUT/$(basename "$url")}
if [ ! -f "$archive" ]; then
  curl -fsSL -o "$archive.part" "$url" && mv "$archive.part" "$archive" ||
    { echo "openssl: no archive: give OPENSSL_TARBALL, or let curl download $url"; exit 1; }
fi
[ "$(digest "$archive")" = "$sum" ] ||
  { echo "openssl: $archive is not upstream.json's archive (SHA-256 $sum)"; exit 1; }

# The C build: upstream's tree with the source edits, the recipe's and the harness's own (c-edits.txt: C's main), after
# Configure and the generated files, which an edit may change; made again when the archive, the edits, CC or the
# build's options change. It reads the C library's headers with
# _GNU_SOURCE, as kpp imports glibc's (docs/design.md), which the edits take (o_str.c's GNU strerror_r).
options="$target no-asm no-shared no-dso no-module --openssldir=/etc/ssl"
options="$options -DPEDANTIC -D__STDC_NO_ATOMICS__ -D_GNU_SOURCE="
edits=("$port/convert/source-edits.txt" "$port/convert/tests/source-edits.txt" "$here/c-edits.txt")
stamp=$({ echo "$sum $CC $options"; cat "${edits[@]}" "$here/source-edits.py"; } | digest)
if [ "$(cat "$OUT/c-stamp" 2> /dev/null)" != "$stamp" ]; then
  rm -rf "$OUT/c-src" "$OUT/c-build" "$OUT/c-runs" "$OUT/c-stamp" "$OUT/c-harness"
  mkdir -p "$OUT/c-src" "$OUT/c-build"
  tar xzf "$archive" -C "$OUT/c-src" || { echo "openssl: $archive does not extract"; exit 1; }
  (cd "$OUT/c-build" && perl "$OUT/c-src/$top/Configure" $options CC="$CC" && make build_generated) \
    > "$OUT/c-configure.txt" 2>&1 ||
    { echo "openssl: C's Configure failed: $OUT/c-configure.txt"; tail -20 "$OUT/c-configure.txt"; exit 1; }
  python3 "$here/source-edits.py" "$OUT/c-src/$top" "$OUT/c-build" "$port/upstream/$top" libraries/openssl/ \
    "${edits[@]}" > "$OUT/c-source-edits.txt" 2>&1 ||
    { echo "openssl: the source edits failed: $OUT/c-source-edits.txt"; head -20 "$OUT/c-source-edits.txt"; exit 1; }
  (cd "$OUT/c-build" && make -j"$JOBS" build_programs) > "$OUT/c-build.txt" 2>&1 ||
    { echo "openssl: C build failed: $OUT/c-build.txt"; grep -m10 -A3 "error" "$OUT/c-build.txt"; exit 1; }
  echo 'int main(void) { return 0; }' > "$OUT/c-harness.c"
  "$CC" -o "$OUT/c-harness" "$OUT/c-harness.c" -Wl,--whole-archive "$OUT/c-build/libssl.a" "$OUT/c-build/libcrypto.a" \
    -Wl,--no-whole-archive -pthread -ldl > "$OUT/c-harness.txt" 2>&1 ||
    { echo "openssl: C's c-harness does not link: $OUT/c-harness.txt"; head -20 "$OUT/c-harness.txt"; exit 1; }
  echo "$stamp" > "$OUT/c-stamp"
fi

# The port's tests' program.
(cd "$port" && "$KPP" --test ${RELEASE:+--release} --no-run) > "$OUT/kpp-build.txt" 2>&1 ||
  { echo "openssl: kpp build failed: $OUT/kpp-build.txt"; grep -m20 "error" "$OUT/kpp-build.txt"; exit 1; }
program=$(sed -n 's/^kpp --test: built \(.*\) (not run: --no-run)$/\1/p' "$OUT/kpp-build.txt" | tail -1)
[ -x "$program" ] || { echo "openssl: kpp build failed: $OUT/kpp-build.txt names no program"; exit 1; }
(cd "$port" && "$program" --openssl-runs) > "$OUT/runs.txt" && [ -s "$OUT/runs.txt" ] ||
  { echo "openssl: the tests' program lists no runs"; exit 1; }

# The runs, each made both ways, twice; C's outputs are made again only when the C build or the runs change.
export OPENSSL_TEST_RAND_SEED=1
runs=$({ echo "$OPENSSL_TEST_RAND_SEED"; cat "$OUT/c-stamp" "$port/tests/Programs.kpp" "$port/tests/OpenSSLTests.kpp"
  cat "$port/upstream/upstream.json";
  find "$port/tests/build-tree" -type f | sort | xargs cat; } | digest)
if [ "$(cat "$OUT/c-runs/stamp" 2> /dev/null)" != "$runs" ]; then
  rm -rf "$OUT/c-runs"; mkdir -p "$OUT/c-runs"; again=1
else
  again=0
fi
rm -rf "$OUT/kpp-runs" "$OUT/kpp-c-code-runs"; mkdir -p "$OUT/kpp-runs" "$OUT/kpp-c-code-runs"
make_run() {
  cd "$port" || exit 1
  if [ "$again" = 1 ]; then
    for time in "" 2; do
      "$program" --openssl-program "$1" --openssl-c "$OUT/c-build/test" > "$OUT/c-runs/$1.out$time" \
        2> "$OUT/c-runs/$1.err$time"
      echo $? > "$OUT/c-runs/$1.exit$time"
    done
  fi
  "$program" --openssl-program "$1" > "$OUT/kpp-runs/$1.out" 2> "$OUT/kpp-runs/$1.err"
  echo $? > "$OUT/kpp-runs/$1.exit"
  OPENSSL_ia32cap='~0x200000200000000:~0x20000000' "$program" --openssl-program "$1" \
    > "$OUT/kpp-c-code-runs/$1.out" 2> "$OUT/kpp-c-code-runs/$1.err"
  echo $? > "$OUT/kpp-c-code-runs/$1.exit"
}
export -f make_run
export port program OUT again
xargs -P "$JOBS" -n 1 bash -c 'make_run "$1"' make_run < "$OUT/runs.txt"
[ "$again" = 1 ] && echo "$runs" > "$OUT/c-runs/stamp"

# The comparisons.
python3 "$here/compare.py" "$OUT" kpp-runs; with=$?
echo "without the processor's instructions:"
python3 "$here/compare.py" "$OUT" kpp-c-code-runs && [ $with = 0 ]
