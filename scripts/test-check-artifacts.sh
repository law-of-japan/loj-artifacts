#!/usr/bin/env bash
# scripts/check-artifacts.sh の回帰テスト。一時リポジトリで、検出すべき変更を一つずつ作って確かめる。
#
#   bash scripts/test-check-artifacts.sh
set -euo pipefail

checker=$(cd "$(dirname "$0")" && pwd)/check-artifacts.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q -b main
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false

add() { # add CONTENT: 内容のSHA-256の名前で artifacts/ に置き、パスを出す
  local h
  h=$(printf '%s' "$1" | sha256sum | cut -d' ' -f1)
  mkdir -p artifacts
  printf '%s' "$1" > "artifacts/$h.bin"
  echo "artifacts/$h.bin"
}

existing=$(add existing)
other=$(add other)
git add -A
git commit -qm base
base=$(git rev-parse HEAD)

passed=0
failed=0
run() { # run NAME EXPECT(pass|fail) SETUP
  local name=$1 expect=$2 setup=$3 got
  git checkout -q -f "$base"
  git clean -qfdx
  eval "$setup"
  git add -A
  git commit -qm "$name" --allow-empty
  if bash "$checker" "$base" > out.log 2>&1; then got=pass; else got=fail; fi
  if [[ $got == "$expect" ]]; then
    passed=$((passed + 1))
    echo "ok: $name"
  else
    failed=$((failed + 1))
    echo "NG: $name（期待 $expect、結果 $got）"
    sed 's/^/    /' out.log
  fi
}

run "正しい追加" pass 'add new >/dev/null'
run "変更なし" pass ':'
run "ハッシュの不一致" fail 'printf x > artifacts/$(printf %064d 0).bin'
run "名前の誤り（拡張子）" fail 'printf x > artifacts/x.jpg'
run "名前の誤り（大文字）" fail 'p=$(add upper); mv "$p" "artifacts/$(basename "$p" .bin | tr a-f A-F).bin"'
run "ちょうど16 MiB" pass 'f=$(mktemp); head -c 16777216 /dev/zero > "$f"; h=$(sha256sum "$f" | cut -d" " -f1); mv "$f" "artifacts/$h.bin"'
run "16 MiB超" fail 'f=$(mktemp); head -c 16777217 /dev/zero > "$f"; h=$(sha256sum "$f" | cut -d" " -f1); mv "$f" "artifacts/$h.bin"'
run "既存のファイルの変更" fail 'printf x >> "$existing"'
run "既存のファイルの削除" fail 'git rm -q "$existing"'
run "既存のファイルの名前の変更" fail 'git mv "$existing" "artifacts/$(basename "$other")x"'
# core.filemodeがtrueの環境ではgit add -Aが作業ツリーのモードを読むので、chmodも行う
run "既存のファイルを実行可能にする" fail 'chmod +x "$existing"; git update-index --chmod=+x "$existing"'
run "実行可能なファイルの追加" fail 'p=$(add exec); chmod +x "$p"; git add "$p"; git update-index --chmod=+x "$p"'
run "既存と同じ名前へ別のファイルを移す" fail 'git rm -q "$other"; cp "$existing" "$other"'
if ln -s "$(basename "$existing")" artifacts/probe 2>/dev/null && [[ -L artifacts/probe ]]; then
  rm artifacts/probe
  run "シンボリックリンク" fail 'h=$(basename "$existing" .bin); ln -s "$h.bin" "artifacts/$(printf %s "link" | sha256sum | cut -d" " -f1).bin"'
else
  rm -f artifacts/probe
  echo "skip: シンボリックリンク（この環境では作れない）"
fi

echo "合格 ${passed}件、不合格 ${failed}件"
((failed == 0))
