#!/usr/bin/env bash
# S3互換のオブジェクトストレージの複製に、まだないファイルを送る。
#
#   scripts/sync-replica.sh ENDPOINT BUCKET [FILE...]
#
# 例: scripts/sync-replica.sh https://s3.isk01.sakurastorage.jp loj-artifacts
#
# - FILE を省くと、Gitが追跡する artifacts/ のすべてのファイルを対象にする。
# - 複製にあるファイルは送らない。大きさが違えば問題として出し、上書きも削除もしない。
# - バイト列は作業ツリーではなくGitのblobから読み、送る前にSHA-256が名前と一致することを確かめる。
# - ブラウザで開けるように、先頭のバイトで判定した媒体の種類と、拡張子の付いた保存名を付けて公開する。
#   キーは artifacts/<16進>.bin のままにする。判定できないものは application/octet-stream とする。
# - 送った後、鍵を使わずに取得できることと、媒体の種類が返ることを確かめる。
# - 環境変数 SENT_LIST にファイル名を渡すと、送ったファイルのパスを1行に一つ書く。
#
# 鍵は AWS_ACCESS_KEY_ID と AWS_SECRET_ACCESS_KEY で渡す。AWS CLI v2が要る。
# 問題があれば終了コード1で、引数の誤りや対象のファイルがないときは終了コード2で終わる。
# 一覧を取得できないときは、AWS CLIの終了コードで終わる。
set -euo pipefail

if [[ $# -lt 2 || $1 != https://* ]]; then
  echo "usage: $0 https://ENDPOINT BUCKET [FILE...]" >&2
  exit 2
fi
endpoint=${1%/}
bucket=$2
shift 2

# AWS CLIが既定で付けるチェックサムは、S3互換のサービスが受け付けないことがある
export AWS_REQUEST_CHECKSUM_CALCULATION=when_required
export AWS_RESPONSE_CHECKSUM_VALIDATION=when_required

cd "$(git rev-parse --show-toplevel)"
if [[ $# -gt 0 ]]; then
  files=("$@")
else
  mapfile -d '' files < <(git ls-files -z -- artifacts/)
fi
if [[ ${#files[@]} -eq 0 ]]; then
  echo "対象のファイルがありません" >&2
  exit 2
fi

tmp=$(mktemp)
listing=$(mktemp)
trap 'rm -f "${tmp:?}" "${listing:?}"' EXIT
if [[ -n ${SENT_LIST:-} ]]; then : > "$SENT_LIST"; fi
sent=0
present=0
errors=0
fail() {
  echo "::error::$*"
  errors=$((errors + 1))
}

# 一覧を取得できないときは、ここで止まる（複製が空だと取り違えて送らない）
aws --endpoint-url "$endpoint" s3api list-objects-v2 --bucket "$bucket" --prefix artifacts/ \
  --query 'Contents[].[Key,Size]' --output text > "$listing"
declare -A remote=()
while read -r key size; do
  if [[ $key == artifacts/* ]]; then remote[$key]=$size; fi
done < "$listing"

for path in "${files[@]}"; do
  if [[ ! $path =~ ^artifacts/([0-9a-f]{64})\.bin$ ]]; then
    fail "$path: パスが「artifacts/SHA-256の小文字16進64桁.bin」ではありません"
    continue
  fi
  hex=${BASH_REMATCH[1]}
  if ! git cat-file blob "HEAD:$path" > "$tmp"; then
    fail "$path: HEADにありません"
    continue
  fi
  size=$(wc -c < "$tmp")
  size=$((size))
  if [[ -n ${remote[$path]:-} ]]; then
    if [[ ${remote[$path]} == "$size" ]]; then
      present=$((present + 1))
    else
      fail "$path: 複製にあるファイルの大きさが違います（複製 ${remote[$path]}、正 $size）。上書きしません"
    fi
    continue
  fi
  actual=$(sha256sum < "$tmp" | cut -d' ' -f1)
  if [[ $actual != "$hex" ]]; then
    fail "$path: SHA-256が名前と一致しないので送りません（実際は $actual）"
    continue
  fi
  case $(head -c 8 "$tmp" | od -An -v -tx1 | tr -d ' \n') in
    ffd8ff*) type=image/jpeg ext=jpg ;;
    25504446*) type=application/pdf ext=pdf ;;
    89504e470d0a1a0a) type=image/png ext=png ;;
    *) type=application/octet-stream ext=bin ;;
  esac
  if ! aws --endpoint-url "$endpoint" s3api put-object --bucket "$bucket" --key "$path" --body "$tmp" \
    --acl public-read --content-type "$type" \
    --content-disposition "inline; filename=\"$hex.$ext\"" > /dev/null; then
    fail "$path: 送れません"
    continue
  fi
  sent=$((sent + 1))
  if [[ -n ${SENT_LIST:-} ]]; then echo "$path" >> "$SENT_LIST"; fi
  echo "送信: $path（$type、${size}バイト）"
  rc=0
  got=$(curl -q -sS -I --proto '=https' --max-redirs 0 --retry 3 --max-time 60 \
    -o /dev/null -w '%{http_code} %{content_type}' "$endpoint/$bucket/$path") || rc=$?
  if [[ $rc -ne 0 || $got != "200 $type" ]]; then
    fail "$path: 公開のURLの応答が「200 $type」ではありません（$got、curlの終了コード $rc）"
  fi
done

echo "送信: ${sent}件、複製にある: ${present}件、問題: ${errors}件（$endpoint/$bucket）"
((errors == 0))
