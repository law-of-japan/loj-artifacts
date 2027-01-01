#!/usr/bin/env bash
# scripts/sync-replica.sh の回帰テスト。awsとcurlを偽物に置き換えるので、通信も鍵も要らない。
#
#   bash scripts/test-sync-replica.sh
set -euo pipefail

sync=$(cd "$(dirname "$0")" && pwd)/sync-replica.sh
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
mkdir "$work/bin" "$work/repo"
# 偽のaws: 一覧は $FAKE_DIR/listing を返し、put-objectの引数を $FAKE_DIR/puts に1行で書く
cat > "$work/bin/aws" <<'FAKE'
#!/usr/bin/env bash
case " $* " in
  *" list-objects-v2 "*) [[ ! -e $FAKE_DIR/list-fails ]] || exit 254; cat "$FAKE_DIR/listing" ;;
  *" put-object "*) [[ ! -e $FAKE_DIR/put-fails ]] || exit 254; echo "$*" >> "$FAKE_DIR/puts" ;;
  *) exit 99 ;;
esac
FAKE
# 偽のcurl: 最後のputと同じ媒体の種類を返す。$FAKE_DIR/private があれば403を返す
cat > "$work/bin/curl" <<'FAKE'
#!/usr/bin/env bash
if [[ -e $FAKE_DIR/private ]]; then printf '403 application/xml'; exit 0; fi
printf '200 %s' "$(tail -n 1 "$FAKE_DIR/puts" | sed 's/.*--content-type \([^ ]*\).*/\1/')"
FAKE
chmod +x "$work/bin/aws" "$work/bin/curl"
export PATH="$work/bin:$PATH"

cd "$work/repo"
git init -q -b main
git config user.name test
git config user.email test@example.invalid
git config core.autocrlf false
mkdir artifacts
add() { # add PRINTF_FORMAT: 内容のSHA-256の名前で置き、パスを出す
  local h
  h=$(printf "$1" | sha256sum | cut -d' ' -f1)
  printf "$1" > "artifacts/$h.bin"
  echo "artifacts/$h.bin"
}
jpg=$(add '\xff\xd8\xff\xe0jpeg')
pdf=$(add '%%PDF-1.7')
png=$(add '\x89PNG\r\n\x1a\nx')
html=$(add '<html></html>')
bad=artifacts/$(printf %064d 0).bin
git add -A
git commit -qm base

passed=0
failed=0
case_no=0
run() { # run NAME EXIT PUTS SETUP CHECK [ARG...]: 終了コード、送った件数、追加の条件を確かめる
  local name=$1 want=$2 puts=$3 setup=$4 check=$5 rc=0 n
  shift 5
  case_no=$((case_no + 1))
  dir=$work/case$case_no # 場合ごとに新しいフォルダを使う
  mkdir "$dir"
  export FAKE_DIR=$dir SENT_LIST=$dir/sent
  touch "$dir/puts"
  echo None > "$dir/listing" # 空のバケットで、AWS CLIが出す文字列
  eval "$setup"
  bash "$sync" https://s3.example.invalid bucket "$@" > "$dir/out.log" 2>&1 || rc=$?
  n=$(wc -l < "$dir/puts")
  if [[ $rc == "$want" && $((n)) == "$puts" ]] && eval "$check"; then
    passed=$((passed + 1))
    echo "ok: $name"
  else
    failed=$((failed + 1))
    echo "NG: $name（終了コード $rc、送った件数 $((n))）"
    sed 's/^/    /' "$dir/out.log" "$dir/puts"
  fi
}
put() { # put PATH TYPE EXT: PATHを、この媒体の種類と保存名で、公開して送ったか
  local hex=${1#artifacts/}
  grep -F -- "--key $1 " "$dir/puts" | grep -F -- '--acl public-read' | grep -F -- "--content-type $2 " |
    grep -qF -- "filename=\"${hex%.bin}.$3\""
}

run "空の複製にすべて送る" 0 4 ':' \
  'put "$jpg" image/jpeg jpg && put "$pdf" application/pdf pdf && put "$png" image/png png && put "$html" application/octet-stream bin && [[ $(wc -l < "$SENT_LIST") -eq 4 ]]'
run "あるファイルは送らない" 0 3 'printf "%s\t8\n" "$jpg" > "$dir/listing"' '! grep -qF "$jpg" "$dir/puts"'
run "大きさが違っても上書きしない" 1 0 'printf "%s\t7\n" "$jpg" > "$dir/listing"' ':' "$jpg"
run "指定したファイルだけ送る" 0 1 ':' 'put "$pdf" application/pdf pdf' "$pdf"
run "一覧を取得できないときは送らない" 254 0 'touch "$dir/list-fails"' ':'
run "送信の失敗" 1 0 'touch "$dir/put-fails"' '[[ ! -s $SENT_LIST ]]' "$jpg"
run "公開されていない" 1 1 'touch "$dir/private"' ':' "$jpg"
run "名前の誤り" 1 0 ':' ':' artifacts/x.jpg
run "HEADにないファイル" 1 0 ':' ':' "$bad"
printf x > "$bad"
git add -A
git commit -qm bad
run "SHA-256の不一致は送らない" 1 0 ':' ':' "$bad"

echo "合格 ${passed}件、不合格 ${failed}件"
((failed == 0))
