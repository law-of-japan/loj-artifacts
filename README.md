# loj-artifacts

Law of Japan（LoJ）の法令リポジトリが本文の根拠として記録する、原典資料の画像やPDF等（Artifact）を置く共通アーカイブです。官報や御署名原本の画像を、取得したときのバイト列のまま、そのSHA-256で引けるように置いています。

このリポジトリは**暫定の置き場所**です。容量が1 GBに近づく前に、最終の置き場所（オブジェクトストレージ等）へ移します。決め方と規則の全体は、ガイドラインの[原典の画像等を保存するとき](https://github.com/law-of-japan/loj-repository-management-guideline/blob/master/docs/source-artifacts.md)にあります。

## 置き方

- 画像等は`artifacts/<SHA-256の小文字16進64桁>.bin`に置きます。ファイル名がそのバイト列のSHA-256です。
- 媒体型（JPEG等）によらず、拡張子は`.bin`です。媒体型は、法令リポジトリの記録（`mediaType`、`loj-history/v1alpha1`の間は`fixed`の文字列）で示します。
- 1ファイルは16 MiB（16,777,216バイト）までです。
- Git LFSは使いません。`.gitattributes`の`* -text`で、すべてのファイルを改行の変換から外しています。
- 置いたファイルは、加えるだけで、変えたり消したりしません。

どの法令のどの資料かは、このリポジトリには書きません。法令リポジトリの記録がハッシュでここを指します。

## 引き方

記録の`digest`が`sha256:<16進>`なら、次のURLで取得できます。リダイレクトしないので、[loj-validator](https://github.com/law-of-japan/loj-validator)の`--artifact-base`にそのまま渡せます。

```text
https://raw.githubusercontent.com/law-of-japan/loj-artifacts/main/artifacts/<16進>.bin
```

```sh
loj-validator check REPO --check L3/sourceMatch --format json \
  --artifact-base https://raw.githubusercontent.com/law-of-japan/loj-artifacts/main/artifacts
```

取得したバイト列は、必ずSHA-256を求めて記録の`digest`と照合してから使ってください（検査器は自動で照合します）。一致しないときや取得できないときは、[複製](#複製)（複製ができるまでは控え）から取り直し、このリポジトリのissueで報告してください。記録の`digest`は書き換えません。

## 複製

同じ内容を、GitHubとは別の事業者にも置きます。どの置き場所でも`artifacts/<16進>.bin`の形で引けます。

**複製はまだありません**（[loj-repository-management-guideline#43](https://github.com/law-of-japan/loj-repository-management-guideline/issues/43)）。それまでは、ガイドラインの[複製ができるまで](https://github.com/law-of-japan/loj-repository-management-guideline/blob/master/docs/source-artifacts.md#複製ができるまで)のとおり、管理者がGitHubの外に持つclone（控え）で補います。控えは公開していません。

控えを持つ人（GitHubのアカウント）：

- [pinfort](https://github.com/pinfort)

| 置き場所 | 事業者 | ベースURL（`--artifact-base`） |
|---|---|---|
| 1次 | GitHub | `https://raw.githubusercontent.com/law-of-japan/loj-artifacts/main/artifacts` |

<!-- 複製の行は、複製を作ったときに加える -->

### 複製への同期

`main`に`artifacts/`のファイルが加わると、ワークフロー`sync-replica`が、さくらのオブジェクトストレージ（石狩第1サイト）のバケット`loj-artifacts`へ、まだないファイルを送ります。送った後、そのファイルを公開のURLから取得し、SHA-256がファイル名と一致することを確かめます。

- 既存のファイルは、上書きも削除もしません。大きさが違うファイルがあれば、失敗して知らせます。
- キーは`artifacts/<16進>.bin`のままで、ブラウザで開けるように、媒体の種類（`Content-Type`）と拡張子の付いた保存名を付けます。種類は先頭のバイトで判定します（JPEG・PDF・PNG。ほかは`application/octet-stream`）。
- すべてのファイルを照合し直すときや、失敗した同期をやり直すときは、Actionsの画面から`sync-replica`を手動で実行します。`files`にファイルを書くと、それだけを対象にします。
- 鍵は、Actionsのシークレット`SAKURA_ACCESS_KEY_ID`と`SAKURA_SECRET_ACCESS_KEY`に置きます。
- スクリプトを変えたときは、`bash scripts/test-sync-replica.sh`で確かめます（通信しません。CIでも実行します）。

## 追加の手順

ガイドラインの[追加の手順](https://github.com/law-of-japan/loj-repository-management-guideline/blob/master/docs/source-artifacts.md#追加の手順)に従います。要点は次のとおりです。

1. 公開元から取得したままのバイト列を使います。編集・再圧縮・切り抜きをしてはいけません。
2. 公開元の利用条件を確かめ、再配布できない資料は加えません。
3. 作業ブランチで`artifacts/<16進>.bin`を加えてPRを出します。PRには、その資料を記録する法令リポジトリのPR（または記録のあるコミット）、取得元（取得したURLと取得日）、利用条件の根拠を書きます。`main`へは、PRを通してだけ変更できます。
4. CI（`check`）が、各ファイルが通常のファイルで、SHA-256がファイル名と一致すること、16 MiB以下であること、既存のファイルを変えたり消したりしていないことを確かめます。PRの検査には、PRの基点にある`scripts/check-artifacts.sh`を使います（PRでスクリプトを変えても、その変更はマージした後から効きます）。ただし、ワークフロー（`.github/`）はPRの側のものが動くので、PRが`.github/`や`scripts/`を変えるときは、検査を弱めていないかをレビューで確かめます。レビューでは、利用条件の根拠も確かめてからマージします。
5. マージした後、すべての置き場所から同じファイルを取得し、SHA-256がファイル名と一致することを確かめます。複製ができるまでは、1次の置き場所での照合に加えて、控えを`main`まで進めて照合します（ガイドラインの[複製ができるまで](https://github.com/law-of-japan/loj-repository-management-guideline/blob/master/docs/source-artifacts.md#複製ができるまで)）。[複製](#複製)の表の各ベースURLについて、次を実行します（ファイルを省くと、Gitが追跡する`artifacts/`のすべてのファイルを確かめます）。揃うまで、その資料を引く法令リポジトリのPRはマージしません。

   ```sh
   bash scripts/verify-replica.sh <ベースURL> [artifacts/<16進>.bin ...]
   ```

   リダイレクトは追いません。検査器の`--artifact-base`と同じ条件で引けることを確かめるためです。

手元で検査するときは、次を実行します（Git Bash等）。`BASE`を渡すと、そのコミットからの既存のファイルの変更・削除も確かめます。

```sh
bash scripts/check-artifacts.sh [BASE]
```

検査スクリプトを変えたときは、`bash scripts/test-check-artifacts.sh`で、ハッシュの不一致や既存のファイルの変更・削除等を検出できることを確かめます（CIでも実行します）。

## GitHub Actions の依存の固定

ワークフローが使う Actions は、`.github/workflows/actions.lock` に記録したコミットで実行されます（[Workflow dependency lockfiles](https://docs.github.com/en/actions/concepts/security/workflow-dependency-lockfiles)、[loj-spec#249](https://github.com/law-of-japan/loj-spec/issues/249)）。このファイルは `gh actions-lock` が生成するもので、手で編集しません。

- 準備：`gh extension install github/gh-actions-lock`
- ワークフローを加えたとき、`uses:` を変えたとき：リポジトリの根で `gh actions-lock` を実行し、ワークフローと `actions.lock` の変更を同じPRに含めます。`@v4` のような参照は、`@v4.4.0` のような完全なタグに書き換わります。
- 記録したコミットを上流の新しいコミットへ進めるとき：`gh actions-lock --relock` を実行します。
- `--accept-moved` は、記録したコミットが上流から消えた理由を確かめるまで使いません。
- PRでは、`verify-lockfile` ワークフローが `gh actions-lock --verify` で食い違いを検査します。手元では、`gh actions-lock --verify-local` でネットワークを使わずに確かめられます。
- レビューでは、`actions.lock` の差分で、加わった・変わった依存の `commit` と出所（`owner_id`・`repo_id`）が意図したものかを確かめます。lockfile は意図しない変更を防ぐもので、依存が安全であることを保証するものではありません。
