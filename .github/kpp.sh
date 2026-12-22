#!/bin/sh
# A release of kpp for Linux in the directory DIR, with the FreeBSD 14.3 sysroot of its Windows zip beside it, where kpp
# finds it (kpp's own CI takes it there too: FreeBSD's server, from which tools/sysroot/freebsd.sh makes it, was too slow
# for CI's runners). KPP names it for the job's later steps.
#   sh .github/kpp.sh DIR [TAG]   (no TAG: kpp's Latest)
set -e
mkdir -p "$1"
cd "$1"
gh release download $2 --repo kovarex/kpp --pattern 'kpp-*-linux-x86_64.tar.gz' --pattern 'kpp-*[0-9].zip'
tar xzf kpp-*-linux-x86_64.tar.gz
kpp=$(find "$PWD" -maxdepth 2 -type f -name kpp | head -n 1)
[ -x "$kpp" ] || { echo "the release's Linux tarball has no kpp"; exit 1; }
# (Its names are Windows', with backslashes, which unzip turns into directories, warning with exit code 1.)
unzip -q kpp-*[0-9].zip 'sysroots?freebsd-x86_64?*' -d "$(dirname "$kpp")" || [ $? -eq 1 ]
grep -q '^FreeBSD 14.3-RELEASE ' "$(dirname "$kpp")/sysroots/freebsd-x86_64/kpp-sysroot.txt" ||
  { echo "the release has no FreeBSD 14.3 sysroot"; exit 1; }
"$kpp" --version
echo "KPP=$kpp" >> "$GITHUB_ENV"
