#!/usr/bin/env bash
# 共通アーカイブの検査。
#
#   scripts/check-artifacts.sh [BASE]
#
# 1. artifacts/ のすべてのファイルについて、名前が「小文字16進64桁.bin」で、
#    SHA-256が名前と一致し、16 MiB以下であることを確かめる。
# 2. BASE（コミット）を渡したときは、BASEから作業ツリーのHEADまでの間に、
#    artifacts/ の既存のファイルを変えたり、消したり、名前を変えたりしていないことを確かめる。
#
# 問題があれば一覧を出して終了コード1で終わる。
set -euo pipefail

max_size=16777216 # 16 MiB。検査器が読む上限
errors=0
fail() {
  echo "::error::$*"
  errors=$((errors + 1))
}

cd "$(git rev-parse --show-toplevel)"

# 1. 名前・ハッシュ・大きさ
count=0
while IFS= read -r -d '' path; do
  count=$((count + 1))
  name=${path#artifacts/}
  if [[ ! $name =~ ^[0-9a-f]{64}\.bin$ ]]; then
    fail "$path: 名前が「SHA-256の小文字16進64桁.bin」ではありません"
    continue
  fi
  actual=$(sha256sum -- "$path" | cut -d' ' -f1)
  if [[ $actual != "${name%.bin}" ]]; then
    fail "$path: SHA-256が名前と一致しません（実際は $actual）"
  fi
  size=$(stat -c %s -- "$path")
  if ((size > max_size)); then
    fail "$path: ${size}バイトで、上限の${max_size}バイト（16 MiB）を超えています"
  fi
done < <([[ -d artifacts ]] && find artifacts -type f -print0 | sort -z)
echo "artifacts/ のファイル: ${count}件"

# 2. 既存のファイルの変更・削除
if [[ $# -ge 1 && -n $1 ]]; then
  base=$1
  # --no-renames: 名前の変更は「削除と追加」として出し、削除で検出する
  while IFS=$'\t' read -r status path; do
    case $status in
      A) echo "追加: $path" ;;
      D) fail "$path: 既存のファイルを消しています" ;;
      M | T) fail "$path: 既存のファイルを変えています" ;;
      *) fail "$path: 想定しない変更です（$status）" ;;
    esac
  done < <(git diff --no-renames --name-status "$base" HEAD -- artifacts/)
fi

if ((errors > 0)); then
  echo "問題: ${errors}件"
  exit 1
fi
echo "問題はありません"
