#!/usr/bin/env bash
# 共通アーカイブの検査。
#
#   scripts/check-artifacts.sh [BASE]
#
# 1. artifacts/ のGitが追跡するすべてのファイルについて、通常のファイル（モード100644。
#    シンボリックリンクや実行可能なファイルでない）で、
#    名前が「小文字16進64桁.bin」で、SHA-256が名前と一致し、16 MiB以下であることを確かめる。
# 2. BASE（コミット）を渡したときは、BASEからHEADまでの間に、
#    artifacts/ の既存のファイルを変えたり、消したり、名前を変えたりしていないこと、
#    加えたファイルが通常のファイル（モード100644）であることを確かめる。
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

# 1. 種類・名前・ハッシュ・大きさ。Gitが追跡しているファイルを、インデックスのモードとともに見る。
#    バイト列は作業ツリーではなくGitのblobから読む（改行の変換等の影響を受けない）
count=0
while IFS= read -r -d '' entry; do
  count=$((count + 1))
  read -r mode blob _ <<< "${entry%%$'	'*}"
  path=${entry#*$'	'}
  name=${path#artifacts/}
  if [[ $mode != 100644 ]]; then
    fail "$path: 通常のファイル（モード100644）ではありません（モード$mode）"
    continue
  fi
  if [[ ! $name =~ ^[0-9a-f]{64}\.bin$ ]]; then
    fail "$path: 名前が「SHA-256の小文字16進64桁.bin」ではありません"
    continue
  fi
  actual=$(git cat-file blob "$blob" | sha256sum | cut -d' ' -f1)
  if [[ $actual != "${name%.bin}" ]]; then
    fail "$path: SHA-256が名前と一致しません（実際は $actual）"
  fi
  size=$(git cat-file -s "$blob")
  if ((size > max_size)); then
    fail "$path: ${size}バイトで、上限の${max_size}バイト（16 MiB）を超えています"
  fi
done < <(git ls-files -s -z -- artifacts/)
echo "artifacts/ のファイル: ${count}件"

# 2. 既存のファイルの変更・削除
if [[ $# -ge 1 && -n $1 ]]; then
  base=$1
  if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    echo "::error::基点のコミット $base が履歴にありません（fetch-depth: 0 で取得しているか確かめてください）"
    exit 1
  fi
  # BASEとHEADの2点で比べる。PRではHEADが基点の上のマージコミットなので、
  # 基点が進んでいても、差分はPRの変更だけになる。
  # --raw -z: 「:旧モード 新モード 旧ID 新ID 状態」NUL パス NUL の並び。
  # --no-renames: 名前の変更は「削除と追加」として出し、削除で検出する。
  diff_out=$(mktemp)
  trap 'rm -f "$diff_out"' EXIT
  git diff --no-renames --raw -z "$base" HEAD -- artifacts/ > "$diff_out"
  while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
    read -r _ new_mode _ _ status <<< "$meta"
    case $status in
      A)
        if [[ $new_mode != 100644 ]]; then
          fail "$path: 加えたファイルのモードが${new_mode}です（100644の通常のファイルだけを加えます）"
        else
          echo "追加: $path"
        fi
        ;;
      D) fail "$path: 既存のファイルを消しています" ;;
      M | T) fail "$path: 既存のファイルを変えています" ;;
      *) fail "$path: 想定しない変更です（$status）" ;;
    esac
  done < "$diff_out"
fi

if ((errors > 0)); then
  echo "問題: ${errors}件"
  exit 1
fi
echo "問題はありません"
