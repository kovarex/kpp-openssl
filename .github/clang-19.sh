#!/bin/sh
# Clang 19, its lld and its sanitizers' runtimes on an Ubuntu runner, with which kpp's Linux release builds and links, and
# KPP_CLANG for the job's later steps (kpp's .github/actions/linux-tools; apt with time limits, tried 3 times).
apt="-q -o Acquire::Retries=3 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30"
for attempt in 1 2 3; do
  if timeout 300 sudo apt-get update $apt && timeout 600 sudo apt-get install -y $apt clang-19 lld-19 libclang-rt-19-dev; then
    echo "KPP_CLANG=/usr/bin/clang-19" >> "$GITHUB_ENV"
    exit 0
  fi
  echo "apt-get attempt $attempt failed"
  sleep 30
done
exit 1
