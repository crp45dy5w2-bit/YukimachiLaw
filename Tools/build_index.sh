#!/bin/zsh
# アプリに入れる判例の索引（YukimachiLaw/cases.sqlite）を作りなおす。
#
# 先に、判例データセット（CC0、約1GB）を取ってくる:
#   curl -L -o data_set.tar.gz https://codeload.github.com/japanese-law-analysis/data_set/tar.gz/refs/heads/master
# 使い方:
#   ./Tools/build_index.sh data_set.tar.gz
set -euo pipefail
SRC="${1:A}"
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
python3 -I Tools/extract_cases.py "$SRC" "$WORK/cases.jsonl"
swiftc -O Tools/build_index/main.swift YukimachiLaw/Law.swift YukimachiLaw/Courts.swift -o "$WORK/build_index"
"$WORK/build_index" "$WORK/cases.jsonl" YukimachiLaw/cases.sqlite
ls -lh YukimachiLaw/cases.sqlite
