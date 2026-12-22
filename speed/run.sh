#!/bin/bash
# README.md's table "Speed and timing", on Linux: src/Main.kpp with the port (kpp --release), and the same program,
# speed.c, with upstream's C library built twice by clang -O3, OpenSSL's own flags: as the port's build is (README.md,
# "The C build it mirrors") and with its assembly, Configure's default. One thread, each program run twice in turn; the
# table has the better run of each.
#   speed/run.sh [OUT]   (OUT: build/speed; KPP: kpp, else the one on PATH; CC: clang, else KPP_CLANG;
#   OPENSSL_TARBALL: upstream's release archive, else downloaded from upstream/upstream.json's URL; JOBS: compiles at
#   once, else the processors')
# The two C libraries stay in OUT for the next time. Give it an idle machine.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
port=$(cd "$here/.." && pwd)
OUT=${1:-$port/build/speed}
KPP=${KPP:-kpp}
CC=${CC:-${KPP_CLANG:-clang}}
JOBS=${JOBS:-$(getconf _NPROCESSORS_ONLN)}
mkdir -p "$OUT" && OUT=$(cd "$OUT" && pwd)
field() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' \
  "$port/upstream/upstream.json" "$1"; }
url=$(field url) top=$(field directory)

archive=${OPENSSL_TARBALL:-$OUT/$(basename "$url")}
if [ ! -f "$archive" ]; then
  curl -fsSL -o "$archive.part" "$url"
  mv "$archive.part" "$archive"
fi
echo "$(field sha256)  $archive" | sha256sum --check --quiet

# c_library NAME OPTIONS: upstream's libcrypto.a and libssl.a in OUT/NAME, and speed.c with them, OUT/speed-NAME
c_library() {
  if [ ! -f "$OUT/$1/built" ]; then
    rm -rf "${OUT:?}/$1"
    mkdir -p "$OUT/$1/source" "$OUT/$1/build"
    tar xzf "$archive" -C "$OUT/$1/source"
    (cd "$OUT/$1/build" && perl "../source/$top/Configure" linux-x86_64-clang $2 --openssldir=/etc/ssl CC="$CC" &&
      make -j"$JOBS" build_libs) > "$OUT/$1/log.txt" 2>&1 || { tail -n 20 "$OUT/$1/log.txt"; exit 1; }
    touch "$OUT/$1/built"
  fi
  "$CC" -O2 -o "$OUT/speed-$1" "$here/speed.c" -I"$OUT/$1/build/include" -I"$OUT/$1/source/$top/include" \
    "$OUT/$1/build/libssl.a" "$OUT/$1/build/libcrypto.a" -pthread -ldl
}
c_library c "no-asm no-shared no-dso no-module -DPEDANTIC -D__STDC_NO_ATOMICS__"
c_library assembly "no-shared no-module"
(cd "$here" && "$KPP" --no-server --release)

for round in 1 2; do
  "$here/build/release/speed" > "$OUT/port-$round.txt"
  "$OUT/speed-c" > "$OUT/c-$round.txt"
  "$OUT/speed-assembly" > "$OUT/assembly-$round.txt"
done
awk -F ': ' '
  FNR == 1 { file = FILENAME; sub(/.*\//, "", file); sub(/-[12]\.txt$/, "", file) }
  { split($2, value, " "); unit[$1] = value[2]; if (value[1] + 0 > best[$1, file] + 0) best[$1, file] = value[1] }
  !($1 in seen) { seen[$1] = 1; name[++names] = $1 }
  END {
    print "| | the port | C, the same build | C with its assembly |\n|---|---|---|---|"
    for (i = 1; i <= names; ++i)
      printf "| %s | %d %s | %d %s | %d %s |\n", name[i], best[name[i], "port"] + 0.5, unit[name[i]],
        best[name[i], "c"] + 0.5, unit[name[i]], best[name[i], "assembly"] + 0.5, unit[name[i]]
  }' "$OUT"/port-?.txt "$OUT"/c-?.txt "$OUT"/assembly-?.txt
