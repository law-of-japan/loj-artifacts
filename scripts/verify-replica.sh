#!/usr/bin/env bash
# 置き場所（1次または複製）から artifacts/ のファイルを取得し、SHA-256がファイル名と一致することを確かめる。
# 追加の手順の5（マージした後、すべての複製に揃っていることの確認）に使う。
#
#   scripts/verify-replica.sh BASE_URL [FILE...]
#
# BASE_URL は --artifact-base に渡す形（末尾に /<16進>.bin を付けて取得できる https:// のURL）。
# FILE を省くと、Gitが追跡する artifacts/ のすべてのファイルを確かめる。
# リダイレクトは追わず、HTTP 200だけを受け付ける（検査器の --artifact-base と同じ条件で引けることを確かめるため）。
# 一致しない、または取得できないファイルがあれば一覧を出して終了コード1で、
# 引数の誤りや確かめるファイルがないときは終了コード2で終わる。
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "usage: $0 BASE_URL [FILE...]" >&2
  exit 2
fi
base=${1%/}
shift
if [[ $base != https://* ]]; then
  echo "BASE_URL は https:// で始めてください: $base" >&2
  exit 2
fi

cd "$(git rev-parse --show-toplevel)"
if [[ $# -gt 0 ]]; then
  files=("$@")
else
  mapfile -d '' files < <(git ls-files -z -- artifacts/)
fi
if [[ ${#files[@]} -eq 0 ]]; then
  echo "確かめるファイルがありません" >&2
  exit 2
fi

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
ok=0
errors=0
for path in "${files[@]}"; do
  name=${path##*/}
  hex=${name%.bin}
  if [[ ! $name =~ ^[0-9a-f]{64}\.bin$ ]]; then
    echo "::error::$path: 名前が「SHA-256の小文字16進64桁.bin」ではありません"
    errors=$((errors + 1))
    continue
  fi
  rc=0
  code=$(curl -q -sS --proto '=https' --max-redirs 0 --retry 3 --max-time 120 \
    -o "$tmp" -w '%{http_code}' "$base/$name") || rc=$?
  if [[ $rc -ne 0 || $code != 200 ]]; then
    echo "::error::$base/$name: 取得できません（HTTP $code、curlの終了コード $rc）"
    errors=$((errors + 1))
    continue
  fi
  actual=$(sha256sum "$tmp" | cut -d' ' -f1)
  if [[ $actual != "$hex" ]]; then
    echo "::error::$base/$name: SHA-256が名前と一致しません（実際は $actual）"
    errors=$((errors + 1))
    continue
  fi
  ok=$((ok + 1))
done

echo "一致: ${ok}件、問題: ${errors}件（$base）"
((errors == 0))
