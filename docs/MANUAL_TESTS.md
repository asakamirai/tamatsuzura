# MANUAL_TESTS.md — 手動検証手順書

本ドキュメントは、自動テスト (`scripts/test.sh`) では検証できない挙動（ブラウザ UI、WebAssembly 実行、オフライン同期、実際のデプロイ環境など）の手動検証手順を定めたものです。

---

## 運用の原則

1. **第三者が迷わず実行できること**:
   - 本システムの内部実装やコードを知らない人でも、画面に表示されるボタンやテキストだけを頼りに検証できる具体性で記述します。
   - 専門用語や曖昧な指示（例:「適切に保存されること」）は避け、「status 欄に `saved at ...` と表示されること」のように画面上の変化を明記します。
2. **手順と実装の完全同期**:
   - UI の文言、操作フロー、レイアウトを変更した場合は、**その変更と同じコミットで本手順書を修正** してください。
   - 機能が廃止された場合は手順を削除し、新しい手動検証が必要な挙動を追加した場合は手順を追記します。

---

## 項目の追加・更新・削除のルール

- **追加**: 自動テストで確認できない挙動を実装した Phase の完了時に、項目を追加します。
- **更新**: ボタン名、入力欄のプレースホルダー、画面遷移、期待される表示が変わった場合、即時更新します。
- **削除**: 仕様変更で機能がなくなった場合、該当項目を削除します。

---

## 検証項目フォーマット

各テストケースは以下の構造で記述します。

```markdown
### MT-X: <検証項目のタイトル>

**確認したいこと**: 何を確かめるための手順か (1〜2文)

**手順**:
1. 操作内容を具体的に記述
   - 確認項目: 画面のどこに何が出るか
2. 次の操作...
   - 確認項目: ...

**再実施が必要になる変更**: どのようなコード変更を行った際にこのテストを再実施すべきか
```

---

## 検証項目一覧

### MT-1: ブラウザからの新規登録・ログイン・ログアウト・ユーザー間分離・401 再ログイン復元

**確認したいこと**: スマートフォン幅（例: 390px）および PC 幅（例: 1200px）のモダンブラウザで、新規アカウント登録・ログイン・ログアウト・別ユーザー切替による文書および IndexedDB 未保存ドラフトの完全分離、ならびにセッション失効（HTTP 401）時の再ログインと編集内容復元が正常に動作すること。

**手順**:
1. リポジトリルートでネイティブおよび Wasm バンドルをビルドし、一時 SQLite DB を指定して Warp 開発サーバを起動する（Docker 経由で実行する場合は `USE_DOCKER=1` を付与）:
   ```bash
   scripts/build.sh
   TAMATSUZURA_DB_PATH=./tmp-mt1.sqlite3 PORT=18080 scripts/run-server.sh
   ```
   - 確認項目: 標準出力に `Serving static client assets from dist/web` と表示されること。
2. ブラウザで `http://127.0.0.1:18080/` を開く。
   - 確認項目: 「ログイン状態を確認しています...」の表示を経て、**ログイン** / **新規登録** タブを持つ認証画面（見出し **TamaTsuzura へログイン**）が表示され、ヘッダの接続バッジが緑色の **サーバ接続済み** になること（未ログイン時にエラーバナーが出ないこと）。
   - 確認項目: ヘッダに **新規作成** や **ログアウト** ボタンが表示されていないこと。
3. **新規登録** タブへ切り替え、ユーザー名 `Alice_01`、表示名 `アリス`、パスワード `alice-password-123` を入力し、確認用パスワードのみわざと別文字列（例: `wrong-password-123`）を入力して **アカウント作成** を押す。
   - 確認項目: 通信を行わずフォーム内に「入力内容に誤りがあります (確認用パスワードが一致しません)」と表示されること。
4. 確認用パスワードを `alice-password-123` に修正して **アカウント作成** を押す。
   - 確認項目: 通知トースト「アカウントを作成してログインしました。」が表示され、ヘッダにユーザーバッジ **アリス** と **ログアウト** ボタンが表示され、空の文書一覧画面へ遷移すること。
5. **新規作成** を押し、タイトル `アリスの秘密メモ`、本文 `Alice のみの本文` を入力して **保存**（または `Ctrl+S`）を押し、ブラウザを再読み込み (F5) する。
   - 確認項目: 再読み込み後もログイン状態が維持され（`GET /api/me` で復元）、ヘッダに **アリス**、一覧に `アリスの秘密メモ` が表示されること。
6. 本文へ `未保存の追記` を入力して保存状態が **未保存**（および **ドラフト退避済み**）の状態で、ヘッダの **ログアウト** ボタンを押す。
   - 確認項目: 「未保存の変更があります」の確認ダイアログと **変更を破棄してログアウト** ボタンが表示されること。**キャンセル** を押すと編集画面に戻り、再度 **ログアウト** → **変更を破棄してログアウト** を押すと通知トースト「ログアウトしました。」とともにログイン画面へ戻ること。
7. 続いて **新規登録** タブからユーザー名 `bob_01`（表示名は空欄）、パスワード `bob-password-123` で登録する。
   - 確認項目: ヘッダに **@bob_01** が表示され、一覧が **0件** であり、Alice の文書およびドラフトが一切表示されないこと。
8. Bob でログアウトし、**ログイン** タブで誤ったパスワードを入力して **ログイン** を押した後、正しい認証情報（ユーザー名 `alice_01`、パスワード `alice-password-123`）でログインする。
   - 確認項目: 誤パスワード時はフォーム内に「ユーザー名またはパスワードが正しくありません。」と表示され、正しい認証情報では通知トースト「ログインしました。」が表示され、`アリスの秘密メモ` のみが一覧に復元されること。
9. （401 セッション失効＋ローカルドラフト保護確認）`アリスの秘密メモ` を開いて本文を `セッション切れ前の編集` へ変更し **ドラフト退避済み** を確認したあと、別ターミナルから一時 DB の `sessions` テーブルを空にしてセッションを強制失効させる（例: `sqlite3 ./tmp-mt1.sqlite3 'DELETE FROM sessions;'` または CGI 経由のログアウト）してから **保存** ボタンを押す。
   - 確認項目: HTTP 401 を受けて即座にログイン画面へ戻り、上部にエラーバナー「セッションの有効期限が切れたため、再ログインが必要です。」が表示され、画面上の文書内容が消去されること。
   - 確認項目: 同じユーザー `alice_01` で再ログインすると、`セッション切れ前の編集` がローカル IndexedDB から自動復元され、そのまま **保存** でサーバへ保存できること。
10. 検証終了後、一時 DB ファイル (`./tmp-mt1.sqlite3`, `./tmp-mt1.sqlite3-wal`, `./tmp-mt1.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Api,App,View,I18n,DraftStorage}`、`TamaTsuzura.Server.Auth.*`、`src/client/web/styles.css`、または認証 API / Cookie 設定の変更時。

---

### MT-2: Warp / CGI 実バイナリでの認証・所有者分離・REST API 疎通と SQLite 永続化検証

**確認したいこと**: ビルド済み実バイナリ (`tamatsuzura-server` および `tamatsuzura-cgi`) をそれぞれ独立プロセスとして起動し、同一 SQLite ファイルに対してユーザー登録・Cookie セッション認証・CSRF 検証・ユーザー間文書分離・文書 CRUD・ゴミ箱移動・復元・完全削除・ログアウトが一貫して動作すること。

**手順**:
1. リポジトリルートで `scripts/build.sh` を実行し、ワークスペース直下に一時 DB パスを指定する（ホスト実行・Docker 実行の両方から同一ファイルを参照でき、かつ `.gitignore` 対象となる相対パスを使用する）:
   ```bash
   export TAMATSUZURA_DB_PATH=./tmp-mt2.sqlite3
   ```
   - 確認項目: ビルドがエラーなく完了すること。
2. Warp サーバを起動する（Docker 経由で実行する場合は `USE_DOCKER=1` を付与）:
   ```bash
   PORT=18080 scripts/run-server.sh
   ```
   別ターミナルからヘルスチェック・未認証拒否・ユーザー登録 (Alice)・文書作成を実行する:
   ```bash
   curl -i http://127.0.0.1:18080/api/health
   curl -i http://127.0.0.1:18080/api/documents
   curl -i -c ./tmp-mt2-alice.cookies -X POST http://127.0.0.1:18080/api/auth/register \
     -H 'Content-Type: application/json' \
     -d '{"username":"alice","display_name":"アリス","password":"alice-password-123"}'
   ```
   返却 JSON の `csrf_token` を `<ALICE_CSRF>` として控え、CSRF なしの拒否および CSRF ありの文書作成を実行する:
   ```bash
   curl -i -b ./tmp-mt2-alice.cookies -X POST http://127.0.0.1:18080/api/documents \
     -H 'Content-Type: application/json' -d '{}'
   curl -i -b ./tmp-mt2-alice.cookies -X POST http://127.0.0.1:18080/api/documents \
     -H 'Content-Type: application/json' \
     -H "X-CSRF-Token: <ALICE_CSRF>" \
     -d '{"title":"MT-2確認","body":"Warp作成本文","folder":"manual/test","tags":["mt2"]}'
   ```
   - 確認項目: `/api/health` が `HTTP/1.1 200 OK` と `{"status":"ok"}`、未認証 `/api/documents` が `401 Unauthorized` を返すこと。
   - 確認項目: `/api/auth/register` が `HTTP/1.1 201 Created`、および `Set-Cookie: tamatsuzura_session=...; Path=/; HttpOnly; SameSite=Lax; ...` を返すこと。
   - 確認項目: `X-CSRF-Token` なしの `POST /api/documents` が `403 Forbidden` を返し、付与した場合は `HTTP/1.1 201 Created` と生成された `id` を含む JSON を返すこと（返却された `id` を `<DOC_ID>`、`./tmp-mt2-alice.cookies` の `tamatsuzura_session` 値を `<ALICE_TOKEN>` として控える）。
3. 続けて別ユーザー Bob を登録し、Alice の文書が不可視であることを確認する:
   ```bash
   curl -i -c ./tmp-mt2-bob.cookies -X POST http://127.0.0.1:18080/api/auth/register \
     -H 'Content-Type: application/json' \
     -d '{"username":"bob","password":"bob-password-123"}'
   curl -i -b ./tmp-mt2-bob.cookies http://127.0.0.1:18080/api/documents
   curl -i -b ./tmp-mt2-bob.cookies "http://127.0.0.1:18080/api/documents/<DOC_ID>"
   ```
   - 確認項目: Bob の一覧は `{"documents":[],"total":0}`、Alice の `<DOC_ID>` 取得は `404 Not Found` となること。
4. Warp サーバを `Ctrl+C` で停止し、同じ DB ファイルに対して CGI バイナリ (`tamatsuzura-cgi`) を CGI/1.1 環境変数で直接呼び出し、Warp で発行した Cookie セッションが CGI でも有効であることを確認する:
   - ホストに `stack` がある場合:
     ```bash
     GATEWAY_INTERFACE=CGI/1.1 REQUEST_METHOD=GET SCRIPT_NAME=/cgi-bin/tamatsuzura.cgi \
       PATH_INFO="/api/documents/<DOC_ID>" SERVER_PROTOCOL=HTTP/1.1 SERVER_NAME=localhost \
       SERVER_PORT=80 REMOTE_ADDR=127.0.0.1 HTTP_COOKIE="tamatsuzura_session=<ALICE_TOKEN>" \
       TAMATSUZURA_DB_PATH=./tmp-mt2.sqlite3 stack exec tamatsuzura-cgi
     ```
   - Docker 環境 (`USE_DOCKER=1` / ホスト `stack` 未導入) の場合:
     ```bash
     docker compose -f docker/docker-compose.yml run --rm -T \
       -e GATEWAY_INTERFACE=CGI/1.1 -e REQUEST_METHOD=GET -e SCRIPT_NAME=/cgi-bin/tamatsuzura.cgi \
       -e "PATH_INFO=/api/documents/<DOC_ID>" -e SERVER_PROTOCOL=HTTP/1.1 -e SERVER_NAME=localhost \
       -e SERVER_PORT=80 -e REMOTE_ADDR=127.0.0.1 -e "HTTP_COOKIE=tamatsuzura_session=<ALICE_TOKEN>" \
       -e TAMATSUZURA_DB_PATH=./tmp-mt2.sqlite3 \
       dev stack --allow-different-user exec tamatsuzura-cgi
     ```
   - 確認項目: `Status: 200 OK`、`Content-Type: application/json; charset=utf-8`、`Cache-Control: no-store`、および手順 2 で作成した Alice の文書 JSON が標準出力に返ること。
5. 同様に CGI バイナリ経由で `HTTP_COOKIE="tamatsuzura_session=<ALICE_TOKEN>"` および `HTTP_X_CSRF_TOKEN="<ALICE_CSRF>"` を指定し、論理削除 (`REQUEST_METHOD=DELETE`, `PATH_INFO="/api/documents/<DOC_ID>"`)、復元 (`REQUEST_METHOD=POST`, `PATH_INFO="/api/documents/<DOC_ID>/restore"`)、再度の論理削除、完全削除 (`REQUEST_METHOD=DELETE`, `PATH_INFO="/api/documents/<DOC_ID>/permanent"`)、最後にログアウト (`REQUEST_METHOD=POST`, `PATH_INFO="/api/auth/logout"`) を順に実行する。
   - 確認項目: 論理削除で `Status: 200 OK` かつ `deleted_at` が非 null、復元で `Status: 200 OK` かつ `deleted_at` が `null`、完全削除で `Status: 204 No Content` かつボディ空、ログアウトで `Status: 204 No Content` と `Set-Cookie: tamatsuzura_session=; ... Max-Age=0` が返り、ログアウト後の `GET /api/me` が `Status: 401 Unauthorized` となること。
6. 検証終了後、一時 DB ファイル (`./tmp-mt2.sqlite3`, `./tmp-mt2.sqlite3-wal`, `./tmp-mt2.sqlite3-shm`) および一時 Cookie ファイル (`./tmp-mt2-alice.cookies`, `./tmp-mt2-bob.cookies`) を削除する。

**再実施が必要になる変更**: `src/server/app/{WarpMain,CgiMain}.hs`、`TamaTsuzura.Server.{Config,Api,App,Storage}`、`TamaTsuzura.Server.Auth.*`、`TamaTsuzura.Server.Storage.Auth`、`scripts/run-server.sh`、または本番 CGI / Web サーバ設定の変更時。

---

### MT-3: Miso/Wasm クライアントのブラウザ起動と M1 REST API 疎通確認

**確認したいこと**: `scripts/build-wasm.sh` で生成した `dist/web/` の Wasm バンドルおよび CodeMirror 6 バンドルがモダンブラウザ（スマートフォン幅および PC 幅）で正常に起動し、Warp 開発サーバ経由で M1 REST API（ヘルスチェック・文書一覧取得・新規作成）と疎通できること。

**手順**:
1. リポジトリルートでネイティブおよび Wasm バンドルをビルドする（Docker 経由で実行する場合は `USE_DOCKER=1` を付与）:
   ```bash
   scripts/build.sh
   ```
   - 確認項目: `dist/web/` 配下に `index.html`, `index.js`, `messages.js`, `editor-bridge.js`, `browser-bridge.js`, `zip-writer.js`, `zip-reader.js`, `wasi-shim.js`, `ghc_wasm_jsffi.js`, `styles.css`, `styles-deferred.css`, `styles-print.css`, `tamatsuzura-client.wasm`, `manifest.webmanifest`, `sw.js`, `favicon.ico`, `icons/icon-{32,64,192,512}.png`, `icons/apple-touch-icon.png`, `icons/icon-maskable-{192,512}.png`（JS/CSS/Wasm はハッシュ付き）が生成され、Service Worker 生成ログおよび Wasm インポート検証ログが表示されること。
2. 一時 SQLite DB を指定して開発用 Warp サーバを起動する（`dist/web/index.html` が存在するため静的アセット配信が自動で有効になる。Docker 経由で実行する場合は `USE_DOCKER=1` を付与）:
   ```bash
   TAMATSUZURA_DB_PATH=./tmp-mt3.sqlite3 PORT=18080 scripts/run-server.sh
   ```
   - 確認項目: 標準出力に `Serving static client assets from dist/web` と表示されること。
3. ブラウザ（Chromium 系または Firefox）で `http://127.0.0.1:18080/` を開き、開発者ツールでモバイル表示（例: 幅 390px）と PC 表示（幅 1200px）の双方を確認する。表示された認証画面の **新規登録** タブでテスト用アカウント（例: ユーザー名 `mt3_user`、パスワード `mt3-password-123`）を作成してログインする。
   - 確認項目: 「TamaTsuzura を起動しています...」の表示から Miso 画面へ切り替わり、ヘッダに **TamaTsuzura**・緑色のバッジ **サーバ接続済み**・ユーザーバッジ **@mt3_user**・**ログアウト** ボタンが表示されること。
   - 確認項目: ブラウザコンソールに未捕捉のエラー（WASI / JSFFI LinkError、CodeMirror 6 読み込み失敗、404）が出ないこと。
   - 確認項目: 一覧ペインに **文書一覧**・**0件** および「文書はまだありません。「新規作成」から最初のメモを作成できます。」が表示されること。PC 幅では 2 ペイン、モバイル幅では一覧単一ペインで表示されること。
4. ヘッダの **新規作成** ボタンを押す。
   - 確認項目: ボタンが一時的に **作成中...** に切り替わった後、エディタ画面が開き（モバイル幅では一覧からエディタへ遷移）、一覧が **1件** になり、タイトル **無題**・形式 **Markdown** の行が追加されること。ステータスバー右側の拡張機能欄に **行末空白の除去**・**Markdown 書式整形** ボタンが表示されること。
5. ブラウザを再読み込み (F5) し、さらに **再読込** ボタンを押す。
   - 確認項目: 再読み込み後も **サーバ接続済み** となり、手順 4 で作成した文書（**1件** / **無題**）が SQLite から復元表示されること。
6. Warp サーバを停止した状態で **再読込** ボタンを押す。
   - 確認項目: 接続バッジが赤色の **接続エラー** に変わり、「サーバへ接続できませんでした (...)」を含むエラーバナーと **閉じる** ボタンが表示されること。**閉じる** を押すとバナーが消えること。
7. 検証終了後、一時 DB ファイル (`./tmp-mt3.sqlite3`, `./tmp-mt3.sqlite3-wal`, `./tmp-mt3.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Ffi,Api,App,View,I18n,EditorBridge}.hs`、`src/client/app/Main.hs`、`src/client/web/*`、`scripts/build-wasm.sh`、`TamaTsuzura.Server.Static` の変更時。

---

### MT-4: CodeMirror 6 編集・明示的保存・Markdown プレビュー・検索/置換・整理・ゴミ箱操作

**確認したいこと**: スマートフォン幅（例: 390px）および PC 幅（例: 1200px）のブラウザで、CodeMirror 6 を用いた本文編集、Undo/Redo、明示的保存 (`Ctrl+S` / **保存** ボタン)、未保存変更ガード、Markdown プレビュー（編集/分割/プレビュー切替）、エディタ内検索/置換、フォルダ・タグ整理フィルタ、およびゴミ箱への移動・復元・完全削除が一連の操作として正常に動作すること。

**手順**:
1. MT-3 の手順 1〜3 と同様にビルドおよび Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウントで新規登録・ログインする（DB は `./tmp-mt4.sqlite3` を使用）。
2. **新規作成** を押し、タイトル欄に `議事録テスト`、エディタ本文に以下を入力する:
   ```markdown
   # 週次メモ

   - [x] 要件確認
     複数行にわたるリスト項目の継続行
     - [ ] サブタスク確認
   - [ ] 次回タスク
      - 箇条書きネスト（3スペース）
        - 3階層目の確認

   **重要** な内容と ***太字斜体***、最重要事項、[リンク](https://example.com "説明")、`` `x` ``

   | 式 | 説明 |
   | --- | --- |
   | `a | b` | パイプ含むコード |
   ```
   - 確認項目: 入力直後に保存状態バッジが黄色の **未保存** に変わり、**保存** ボタンおよび **戻す** ボタンが有効化され、フッタステータスバーの行数・文字数・カーソル位置がリアルタイムに更新されること。
   - 確認項目: **戻す** / **やり直す**（または `Ctrl+Z` / `Ctrl+Y`）で編集履歴が正常に巻き戻し・やり直しできること。
3. **整理** ボタンを押してメタデータパネルを開き、フォルダに `work/weekly`、タグに `議事録, 重要` を入力して、**保存** ボタン（または `Ctrl+S`）を押す。
   - 確認項目: 緑色の通知トースト「文書を保存しました。」がレイアウトを変動させずに表示され（約 3.5 秒で自動消去）、保存状態バッジが緑色の **保存済み** に戻ること（詳細は MT-51 を参照）。
   - 確認項目: 左一覧（モバイルでは **一覧へ** で戻った一覧画面）にタイトル `議事録テスト`、フォルダ `work/weekly`、タグ `#重要`・`#議事録` が表示されること。
4. モード切替タブで **プレビュー**（PC 幅では **分割** も確認）へ切り替える。
   - 確認項目: 見出し `週次メモ`、チェック済み/未チェックのタスクリストおよび階層ネストされた子リスト（2階層目・3階層目のインデント表示）、太字 `重要`、外部リンクが整形表示されること。
   - 確認項目: `***太字斜体***`、タイトル付きリンク `[例](https://example.com "説明")`、複数バッククォートコード `` `` `x` `` ``、テーブルセル内のコードスパン `` `a | b` ``、および複数行にわたるリスト項目が崩れず正しく描画されること。
   - 確認項目: 日本語 IME 変換中に文字が二重入力・途中確定されず、変換確定時にステータスバーとプレビューが滑らかに更新されること。
   - 確認項目: **編集** へ戻しても CodeMirror 6 の本文内容・Undo 履歴が失われず維持されていること。
5. **検索・置換** ボタン（または `Ctrl+F`）を押して検索欄へ自動フォーカスが移ることを確認し、検索欄に `重要` を入力して `Enter` / `Shift+Enter` で次・前の一致へ移動する。さらに **単語** ボタンで単語単位一致を切り替え、**置換欄** を開いて置換欄に `最優先` を入力する。
   - 確認項目: エディタ本文中の `重要` がハイライトされ、一致カウンタに `1件`（または `1 / 1件`）が表示されること。
   - 確認項目: **次へ** で対象を選択してから **置換** を押す（または置換欄で `Enter` / **すべて置換** を押す）と本文内の `重要` が `最優先` に置換され、保存状態が **未保存** になること。
   - 確認項目: 検索欄・置換欄・エディタ上で `Escape` キーを押すと検索パネルが閉じてハイライトが解除されること。またエディタ上で単語を選択して `Ctrl+D` で次の一致選択が動作すること。
6. 未保存のまま **一覧へ**（モバイル）または **新規作成** を押す。
   - 確認項目: 「未保存の変更があります」の確認ダイアログが表示されること。**キャンセル** を押すと編集内容が維持されたままエディタに戻り、`Ctrl+S` で保存すると **保存済み** になること。
7. 一覧画面の検索欄に `最優先` を入力して **検索** を押し、さらに検索行右端の **絞込 ▸** を押して詳細フィルタを展開し、フォルダ階層ツリーで `work/weekly`、タグドロップダウンで `#重要` を選択する。
   - 確認項目: いずれの条件でも `議事録テスト` が一覧に表示され、**解除** ボタンを押すとフィルタが初期化されること。
8. エディタの **ゴミ箱へ** ボタンを押す。
   - 確認項目: 「文書をゴミ箱へ移動しました。」が表示され、稼働中一覧が **0件** になること。
9. 一覧上部の **ゴミ箱** タブへ切り替え、該当文書を開く。
   - 確認項目: 上部に「ゴミ箱内の文書は閲覧専用です。編集するには「復元」を押してください。」の警告バナーと **閲覧専用** バッジが表示され、本文・タイトルが編集不可であること。
10. **復元** を押して稼働中へ戻し、再度ゴミ箱へ移動した後、**ゴミ箱** タブから **完全削除** を押す。
    - 確認項目: 「文書を完全に削除しますか？」の確認ダイアログが表示され、**完全に削除する** を押すと「文書を完全に削除しました。」が表示されてゴミ箱が「ゴミ箱は空です。」になること。
11. 検証終了後、一時 DB ファイル (`./tmp-mt4.sqlite3`, `./tmp-mt4.sqlite3-wal`, `./tmp-mt4.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,View,I18n,EditorBridge,Markdown}`、`src/client/web/{editor-entry.js,styles.css,index.js}` の変更時。

---

### MT-5: IndexedDB 未保存ドラフト自動退避・再読み込み復元および Markdown/テキストのエクスポート・インポート

**確認したいこと**: 編集中の未保存ドラフトが IndexedDB へ自動退避され、ブラウザ再読み込み後に自動で復元・破棄できること（サーバ更新済み時の競合保護および 404 孤立ドラフト救出を含む）、ならびに Markdown / プレーンテキスト形式のエクスポート（ダウンロード）およびインポート（ファイル読込）がスマートフォン幅・PC 幅双方で正常に動作すること。

**手順**:
1. MT-3 の手順 1〜3 と同様に `scripts/build.sh` および一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt5.sqlite3`) での Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウント（例: ユーザー名 `mt5_user`、パスワード `mt5-password-123`）で新規登録・ログインする。
2. **新規作成** を押し、タイトルに `ドラフト検証`、本文に `保存済みの初期本文` を入力して **保存**（または `Ctrl+S`）を押す。
   - 確認項目: 保存状態が **保存済み** となり、ステータスバーにドラフト退避インジケータが表示されないこと。
3. 本文を `未保存の追記内容（リロード耐性確認）` に変更し、保存ボタンを押さずに約 1 秒待機する。
   - 確認項目: 保存状態が黄色の **未保存** に変わり、一覧の該当文書行に黄色の **ドラフトあり** バッジが表示されること。
   - 確認項目: エディタ下部ステータスバーに **ドラフト退避中...** を経て緑色の **ドラフト退避済み** が表示されること。
4. **保存** を押さずにブラウザを再読み込み (F5) する。
   - 確認項目: 再起動後、対象文書が自動で開き、本文に `未保存の追記内容（リロード耐性確認）` が自動復元されること。
   - 確認項目: エディタ上部に水色のバナー「ローカルに退避されていた未保存ドラフトを復元しました。」と **ドラフトを破棄** ボタンが表示されること。
5. 復元バナーの **ドラフトを破棄** ボタンを押す。
   - 確認項目: 通知トースト「ローカルの未保存ドラフトを破棄しました。」が表示され、本文が `保存済みの初期本文` に戻り、一覧の **ドラフトあり** バッジが消えること。
   - 確認項目: 再度ブラウザを再読み込み (F5) しても、未保存ドラフトが再出現しないこと。
6. （競合保護確認）再度本文を `別更新前のローカルドラフト` へ編集して **ドラフト退避済み** を確認したあと、別ターミナルから同一ユーザー (`mt5_user`) でログインしてセッション Cookie・`csrf_token` (`<CSRF>`) および対象文書 ID (`<DOC_ID>`) を取得し、サーバ側を直接更新してからブラウザを再読み込み (F5) する:
   ```bash
   curl -s -c ./tmp-mt5.cookies -X POST http://127.0.0.1:18080/api/auth/login \
     -H 'Content-Type: application/json' \
     -d '{"username":"mt5_user","password":"mt5-password-123"}'
   curl -s -b ./tmp-mt5.cookies http://127.0.0.1:18080/api/documents
   curl -X PUT -b ./tmp-mt5.cookies http://127.0.0.1:18080/api/documents/<DOC_ID> \
     -H 'Content-Type: application/json' \
     -H "X-CSRF-Token: <CSRF>" \
     -d '{"title":"ドラフト検証","body":"サーバ側の新しい本文","format":"markdown","folder":null,"tags":[]}'
   ```
   - 確認項目: サーバ側の新しい本文が自動上書きされずに表示され、上部に黄色の警告バナー「この文書はサーバ側で更新されていますが、更新前のローカル未保存ドラフトが残っています。」と **ドラフトを適用** / **ドラフトを破棄** ボタンが表示されること。
   - 確認項目: **ドラフトを適用** を押すと本文が `別更新前のローカルドラフト` へ切り替わり、**ドラフトを破棄** を押すと `サーバ側の新しい本文` へ戻ること。
7. （404 孤立ドラフト救出確認）再度本文を `削除前に編集していた内容` へ変更して **ドラフト退避済み** を確認したあと、別ターミナルから対象文書を論理削除→完全削除し、ブラウザを再読み込み (F5) する:
   ```bash
   curl -X DELETE -b ./tmp-mt5.cookies -H "X-CSRF-Token: <CSRF>" http://127.0.0.1:18080/api/documents/<DOC_ID>
   curl -X DELETE -b ./tmp-mt5.cookies -H "X-CSRF-Token: <CSRF>" http://127.0.0.1:18080/api/documents/<DOC_ID>/permanent
   ```
   - 確認項目: 一覧画面へ戻り、上部に黄色の警告バナー「元の文書がサーバ上に見つかりませんでした。ローカルの未保存ドラフトを新規文書として復元するか、破棄できます。」と **新規文書として復元** / **ドラフトを破棄** ボタンが表示されること。
   - 確認項目: **新規文書として復元** を押すと `削除前に編集していた内容` を本文とする新規文書が作成されて開き、警告バナーが消えること。
8. 本文に `# エクスポート確認` と入力した状態で、ツールバーの **エクスポート** ボタンを押す。
   - 確認項目: ブラウザから `ドラフト検証.md` がダウンロードされ、通知トースト「ファイルをエクスポートしました: ドラフト検証.md」が表示されること。ダウンロードしたファイルの内容が `# エクスポート確認` であること。
   - 確認項目: **整理** パネルで形式を **テキスト** に切り替えて再度 **エクスポート** を押すと、`ドラフト検証.txt` がダウンロードされること。
9. ローカルにテスト用ファイル `インポート確認.md`（内容: `# 取り込み見出し\n\nテスト本文`）と `メモ.txt`（内容: `プレーンテキスト内容`）を用意し、先に手順 8 の文書を保存（または未保存のまま **インポート** を押して未保存確認ダイアログが出ることを確認した上で続行）してからヘッダの **インポート** ボタンを押して `インポート確認.md` を選択する。
   - 確認項目: 新規文書としてタイトル `インポート確認`・形式 **Markdown**・本文 `# 取り込み見出し\n\nテスト本文` がサーバへ作成されてエディタに開き、通知トースト「ファイルをインポートしました: インポート確認.md」が表示されること。
   - 確認項目: 続けて `メモ.txt` をインポートすると、タイトル `メモ`・形式 **テキスト**・本文 `プレーンテキスト内容` が作成されること。
10. （任意・異常系）**インポート** を押し、ファイル選択ダイアログの表示対象フィルタを「すべてのファイル (`*.*`)」等へ切り替えてから非 UTF-8 のバイナリファイル（例: PNG 画像など）を選択する。
    - 確認項目: エラーバナー「UTF-8 テキストとして読み込めないファイルのためインポートできません。」が表示され、不正な文書が作成されないこと。
11. 検証終了後、一時 DB ファイル (`./tmp-mt5.sqlite3`, `./tmp-mt5.sqlite3-wal`, `./tmp-mt5.sqlite3-shm`)、一時 Cookie ファイル (`./tmp-mt5.cookies`)、およびブラウザの開発者ツール → Application → IndexedDB → `tamatsuzura`（必要に応じて削除）を整理する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{DraftStorage,FileTransfer,App,View,I18n}`、`src/client/web/{browser-bridge.js,index.js,styles.css}`、`scripts/build-wasm.sh` の変更時。

---

### MT-6: リビジョン履歴の閲覧・差分確認・過去版への復元（モバイル・PC 共通）

**確認したいこと**: 明示的保存ごとに追記型リビジョンが記録され、スマートフォン幅（例: 390px）および PC 幅（例: 1200px）のブラウザから **履歴** パネルを開いて過去リビジョンの本文・unified diff を閲覧でき、確認ダイアログを経て過去版へ安全に復元（新リビジョンとして追記）できること。

**手順**:
1. MT-3 の手順 1〜3 と同様に `scripts/build.sh` および一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt6.sqlite3`) での Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウント（例: ユーザー名 `mt6_user`、パスワード `mt6-password-123`）で新規登録・ログインする。
2. **新規作成** を押し、タイトルに `履歴テスト v1`、本文に `1行目\n初版の内容` を入力して **保存**（または `Ctrl+S`）を押す。
   - 確認項目: ステータスバー左端に `r2`（新規作成時 `r1` から更新で `r2`）が表示され、保存状態が **保存済み** になること。
3. タイトルを `履歴テスト v2`、本文を `1行目\n第2版へ更新` へ変更して再度 **保存** を押す。
   - 確認項目: ステータスバー左端が `r3` に進み、保存状態が **保存済み** になること。
4. エディタツールバーの **履歴** ボタンを押す。
   - 確認項目: 編集履歴パネル（見出し **編集履歴** と件数 **3件**）が開き、一覧に `r3`（**現在** バッジ付き）、`r2`、`r1` が新しい順で表示されること。モバイル幅では一覧と詳細が縦積み、PC 幅では左右 2 カラムで表示されること。
   - 確認項目: `r3` 選択時は「現在表示中の最新リビジョンです。」と表示され、**この版へ復元** ボタンが表示されないこと。また **差分** タブに切り替えると、`r2` からの変更差分として削除行 `-初版の内容`（赤色ハイライト）と追加行 `+第2版へ更新`（緑色ハイライト）が表示されること。
5. 履歴一覧から `r2` を選択し、詳細ビューの **本文** タブおよび **差分** タブを切り替える。
   - 確認項目: **本文** タブに `1行目` / `初版の内容` が表示され、**差分** タブに初期版 `r1`（空本文）からの追加行（緑色ハイライト）が表示されること。
   - 確認項目: `r2` 選択時は **この版へ復元** ボタンが表示されること。
6. **この版へ復元** ボタンを押し、確認ダイアログ「過去のリビジョンへ復元しますか？」で **キャンセル** を押してダイアログが閉じることを確認した後、再度 **この版へ復元** → **この版へ復元する** を押す。
   - 確認項目: 通知トースト「選択したリビジョンへ復元しました。」が表示され、履歴一覧が **4件** になり、最新 `r4`（**現在** バッジ付き）が追加されること。
7. 履歴パネル右上の **閉じる** ボタン（またはツールバーの **履歴** ボタン）を押してエディタへ戻る。
   - 確認項目: タイトルが `履歴テスト v1`、本文が `1行目\n初版の内容`、ステータスバーが `r4`、保存状態が **保存済み** に戻っていること。
8. （ゴミ箱内文書の閲覧専用確認）ツールバーの **ゴミ箱へ** を押し、**ゴミ箱** タブから該当文書を開いて **履歴** ボタンを押す。
   - 確認項目: 過去リビジョン `r2` の閲覧は可能だが、**この版へ復元** ボタンの代わりに「ゴミ箱内の文書は過去リビジョンへ復元できません。先に文書を復元してください。」と表示されること。
9. 検証終了後、一時 DB ファイル (`./tmp-mt6.sqlite3`, `./tmp-mt6.sqlite3-wal`, `./tmp-mt6.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Api,App,View,I18n}`、`TamaTsuzura.Server.Storage.Revision`、`TamaTsuzura.Server.App`、`src/client/web/styles.css` の変更時。

---

### MT-7: 同梱 Haskell 拡張機能の有効化・無効化と拡張コマンド実行（モバイル・PC 共通）

**確認したいこと**: スマートフォン幅（例: 390px）および PC 幅（例: 1200px）のブラウザで、ツールバーの **拡張機能** パネルから同梱拡張（空白・改行の整形 / Markdown 整形 / テキスト変換）の有効・無効を切り替え、各拡張コマンド（Markdown 書式整形・目次生成・行ソート・全角英数半角統一等）をエディタ本文へ適用でき、Markdown 専用コマンドの形式ガードやステータスバーのクイック実行ボタン連動が正常に動作すること。

**手順**:
1. MT-3 の手順 1〜3 と同様に `scripts/build.sh` および一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt7.sqlite3`) での Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウント（例: ユーザー名 `mt7_user`、パスワード `mt7-password-123`）で新規登録・ログインする。
2. **新規作成** を押し、本文へ以下を入力する:
   ```markdown
   #見出しテスト   


   * 項目B
   * 項目A
   Ｔａｍａ　１２３
   ```
   - 確認項目: ステータスバー右側の拡張機能欄に、既定有効な拡張のクイックボタン（**行末空白の除去**・**Markdown 書式整形**）が表示されていること。
3. エディタツールバーの **拡張機能** ボタンを押す。
   - 確認項目: 拡張機能管理パネル（見出し **拡張機能管理**・件数 **2 / 3件**）が開き、**空白・改行の整形**（有効）・**Markdown 整形**（有効）・**テキスト変換**（無効）の 3 カードが表示されること。
4. **Markdown 整形** カード内の **Markdown 書式整形** ボタンを押し、続けて **目次 (TOC) を生成・更新** ボタンを押してから **閉じる** を押してエディタへ戻る。
   - 確認項目: それぞれの実行時に通知トースト「Markdown の書式を整形しました。」および「目次 (TOC) を生成・更新しました。」が表示されること。
   - 確認項目: エディタ本文の先頭に `<!-- TOC -->` ブロックが挿入され、`# 見出しテスト` と `- 項目B` / `- 項目A` へ整形され、保存状態が **未保存**（および **ドラフト退避済み**）になっていること。
5. 再度 **拡張機能** パネルを開き、**テキスト変換** カードのチェックボックスをオン（**有効**）にして、カード内に展開された **全角英数を半角へ統一** ボタンを押し、**閉じる** を押してエディタへ戻る。
   - 確認項目: 件数が **3 / 3件** になり、通知トースト「全角英数字を半角へ統一しました。」が表示され、エディタへ戻ると `Tama 123` へ変換されていること。
   - 確認項目: ステータスバー右側の拡張機能欄にも **行を昇順ソート** クイックボタンが追加されていること。
6. **整理** パネルから文書形式を **テキスト** へ切り替え、再度 **拡張機能** パネルを開く。
   - 確認項目: **Markdown 専用** バッジが付いた **Markdown 書式整形**・**目次 (TOC) を生成・更新** の実行ボタンが無効化 (`disabled`) されており、ステータスバーからも **Markdown 書式整形** が非表示になっていること。
7. 検証終了後、一時 DB ファイル (`./tmp-mt7.sqlite3`, `./tmp-mt7.sqlite3-wal`, `./tmp-mt7.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.ExtensionApi`、`TamaTsuzura.Extensions.*`、`TamaTsuzura.Client.{ExtensionRegistry,App,View,I18n}`、`src/client/web/styles.css` の変更時。

---

### MT-8: PWA Web App Manifest・Service Worker 登録・アプリシェルオフライン起動確認

**確認したいこと**: Web App Manifest (`manifest.webmanifest`) と Service Worker (`sw.js`) が正常に配信・登録され、アプリシェル（HTML/JS/CSS/Wasm/アイコン）がバージョン付きキャッシュにプリキャッシュされて、サーバ停止またはオフライン状態での再読み込み時にも Wasm アプリ本体が起動できること（`/api/*` がキャッシュされないこと）。

**手順**:
1. リポジトリルートで `scripts/build.sh`（本番相当の `wasm-opt` 最適化済みサイズで検証する場合は `WASM_OPT=1 scripts/build.sh` または `scripts/build-client.sh`）を実行し、一時 SQLite DB を指定して Warp 開発サーバを起動する（Docker 経由で実行する場合は `USE_DOCKER=1` を付与）:
   ```bash
   scripts/build.sh
   TAMATSUZURA_DB_PATH=./tmp-mt8.sqlite3 PORT=18080 scripts/run-server.sh
   ```
   - 確認項目: ビルドログに `Generated dist/web/sw.js (cache version: ..., 24 precached entries, ...).` が表示されること。
2. ブラウザ（Chromium 系推奨）で `http://127.0.0.1:18080/` を開き、開発者ツール → **Application** タブを開く。
   - 確認項目: **Manifest** セクションに `TamaTsuzura`（`display: standalone`、`theme_color: #1f5f99`、`icons` 4 種: 192×192 / 512×512 PNG の `any` および `#1f211d` 背景 `maskable`）がエラーなく読み込まれていること。
   - 確認項目: **Service Workers** セクションに `./sw.js` が `activated and is running` として登録されていること。
   - 確認項目: **Cache Storage** に `tamatsuzura-shell-<12桁ハッシュ>` が作成され、`index.html`, `index.js`, `messages.js`, `editor-bridge.js`, `macro-runner.js`, `browser-bridge.js`, `zip-writer.js`, `zip-reader.js`, `wasi-shim.js`, `ghc_wasm_jsffi.js`, `styles.css`, `styles-deferred.css`, `styles-print.css`, `tamatsuzura-client.wasm`, `manifest.webmanifest`, `favicon.ico`, `icons/*` が格納されており、`/api/*` エントリが存在しないこと。
3. 開発者ツール → **Network** タブで **Offline** にチェックを入れる（または Warp サーバを停止する）状態で、ページを再読み込み (F5) する。
   - 確認項目: ブラウザのオフラインエラー画面にならず、Service Worker キャッシュから HTML / JS / CSS / Wasm が読み込まれて Miso アプリシェルが起動すること（オフラインのため API 接続エラー表示または認証確認失敗となっても Wasm 起動自体は成功すること）。
4. ネットワークをオンラインへ戻し、`src/client/web/styles.css` の末尾に一時的なテストコメント（例: `/* sw-update-test */`）を追記して `scripts/build-wasm.sh` で再ビルドし、ページを再読み込みする（確認後に追記コメントは元へ戻す）。
   - 確認項目: 既存タブの編集中に強制リロードされず、画面上部に「新しいバージョンが利用可能です。再読み込みして更新してください。」バナーと **今すぐ更新** / **あとで** ボタンが表示されること。
   - **今すぐ更新** ボタンを押すとページが安全に再読み込みされ、**Cache Storage** に新しいハッシュの `tamatsuzura-shell-...` が作成され、古いキャッシュが自動削除されること。
5. 検証終了後、開発者ツール → Application → Clear site data（必要に応じて）を実行し、一時 DB ファイル (`./tmp-mt8.sqlite3`, `./tmp-mt8.sqlite3-wal`, `./tmp-mt8.sqlite3-shm`) を削除する。

**再実施が必要になる変更**: `src/client/web/{index.html,index.js,manifest.webmanifest,sw.js,icons/*}`、`scripts/build-wasm.sh`、`TamaTsuzura.Server.Static` の変更時。

---

### MT-9: オフライン文書閲覧・未同期保存キュー・オンライン復帰自動同期および競合退避通知（モバイル・PC 共通）

**確認したいこと**: ネットワーク切断状態でも IndexedDB キャッシュから文書一覧・本文を閲覧・編集・明示的保存（未同期保存キュー格納）でき、オンライン復帰時に `base_revision` 付きの自動同期が実行されること。またサーバ側が別更新されていた場合（409 Conflict）はサーバを上書きせずローカル変更が安全に退避・通知され、別文書として救出できること。

**手順**:
1. MT-3 の手順 1〜3 と同様に `scripts/build.sh` および一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt9.sqlite3`) での Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウント（例: ユーザー名 `mt9_user`、パスワード `mt9-password-123`）で新規登録・ログインする。
2. **新規作成** を押し、タイトルに `オフライン検証メモ`、本文に `オンライン時の初期本文` を入力して **保存**（または `Ctrl+S`）を押す。
   - 確認項目: 保存状態が **保存済み**、ステータスバー左端が `r2` になり、開発者ツール → Application → IndexedDB → `tamatsuzura` に `auth_profile` / `cached_docs` / `pending_saves` / `sync_conflicts` ストアが存在すること。
3. 開発者ツール → **Network** タブで **Offline** にチェックを入れる。
   - 確認項目: ヘッダの接続バッジが黄色の **オフライン** へ切り替わること。
   - （オフライン再起動耐性の確認）オフラインのままブラウザを **再読み込み (F5)** する。
   - 確認項目: ログイン画面へ強制遷移せず、スティッキー通知トースト「オフラインのためキャッシュ済みの認証情報で起動しました。オンライン復帰時に自動で再認証します。」が表示され、IndexedDB にキャッシュ済みの文書一覧（`オフライン検証メモ`）がそのまま表示されること。
   - （オフライン新規文書作成の確認）オフラインのまま **新規作成** を押し、タイトルに `オフライン新規文書`、本文に `オフラインで作成した本文` を入力して **保存** を押す。
   - 確認項目: 通知トースト「オフラインのためローカルに新規文書を作成しました。オンライン復帰時に自動同期されます。」および一覧の該当行に **未同期 (ローカル)** バッジが表示され、内容が保持されること（オンライン復帰時にサーバへ `POST` され、本 ID へ自動付け替えされて **未同期 (ローカル)** バッジが消えることも手順 6 で併せて確認する）。確認後、一覧から `オフライン検証メモ` を開き直す。
4. オフラインのまま本文を `オフライン中に追記した本文` へ編集する。
   - （`beforeunload` 離脱確認の検証）未保存状態のままブラウザのタブを閉じるまたは再読み込み (F5) を試行する。
   - 確認項目: ブラウザの離脱確認ダイアログが表示され、意図しないデータ消失を防げること（キャンセルで画面へ戻る）。
   - 続いて **保存**（または `Ctrl+S`）を押す。
   - 確認項目: 通知トースト「オフラインのため未同期保存キューへ保存しました。オンライン復帰時に自動同期されます。」が表示され、ヘッダに **未同期 1件** バッジ（および **今すぐ同期** ボタン）、一覧の該当文書行に **未同期** バッジが表示され、未保存変更が解消されて離脱確認が解除されること。
5. モバイル幅では **一覧へ** を押して一覧へ戻り、再度 `オフライン検証メモ` を開く。
   - 確認項目: オフラインでもローカルキャッシュから文書が開かれ、本文に `オフライン中に追記した本文` が維持されていること。
6. 開発者ツール → **Network** タブの **Offline** チェックを外してオンラインへ復帰させる。
   - 確認項目: ヘッダの接続バッジが緑色の **サーバ接続済み** へ戻り、自動で同期が実行されて通知トースト「未同期の変更をサーバへ同期しました。」が表示され、**未同期** バッジが消えてステータスバーのリビジョン番号が `r3` へ進むこと。
7. （409 競合退避と別文書救出確認）再度 **Network** タブで **Offline** をオンにし、本文を `オフライン競合テスト本文` へ編集して **保存** を押す（**未同期 1件** を確認）。その間に別ターミナルから同一ユーザー (`mt9_user`) でログインしてサーバ側を直接更新（`r3` → `r4`）する:
   ```bash
   curl -s -c ./tmp-mt9.cookies -X POST http://127.0.0.1:18080/api/auth/login \
     -H 'Content-Type: application/json' \
     -d '{"username":"mt9_user","password":"mt9-password-123"}'
   curl -s -b ./tmp-mt9.cookies http://127.0.0.1:18080/api/documents
   curl -X PUT -b ./tmp-mt9.cookies http://127.0.0.1:18080/api/documents/<DOC_ID> \
     -H 'Content-Type: application/json' \
     -H "X-CSRF-Token: <CSRF>" \
     -d '{"title":"オフライン検証メモ","body":"サーバ側の別端末更新","format":"markdown","folder":null,"tags":[]}'
   ```
   その後、ブラウザの **Offline** チェックを外してオンラインへ復帰させる。
   - 確認項目: サーバ側の `サーバ側の別端末更新` は上書きされず、ヘッダに赤色の **競合 1件** バッジ、一覧の該当文書行に **競合退避** バッジ、画面上部に警告バナー「サーバ側で別更新が行われたため、ローカルの変更を安全に退避しました: オフライン検証メモ」と **3-way マージで解決** / **別文書として保存** / **退避内容をエディタへ反映** / **退避を破棄** ボタンが表示されること。
8. 競合退避バナーの **別文書として保存** ボタンを押す。
   - 確認項目: 通知トースト「競合退避された変更を別文書として保存しました。」が表示され、タイトル `オフライン検証メモ (競合退避)`・本文 `オフライン競合テスト本文` の新規文書が作成されて開き、競合バッジおよび警告バナーが解消すること。
9. 検証終了後、一時 DB ファイル (`./tmp-mt9.sqlite3`, `./tmp-mt9.sqlite3-wal`, `./tmp-mt9.sqlite3-shm`) および一時 Cookie ファイル (`./tmp-mt9.cookies`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{OfflineSync,App,View,I18n}`、`src/client/web/{browser-bridge.js,styles.css}` の変更時。

---

### MT-10: 任意 2 リビジョン比較 UI および競合発生時の 3-way マージ手動解決 UI（モバイル・PC 共通）

**確認したいこと**: スマートフォン幅（例: 390px）および PC 幅（例: 1200px）のブラウザで、編集履歴パネルの **2版比較** タブから任意の 2 リビジョンを選択してタイトル/形式変更バッジおよび本文 unified diff を確認できること。またオフライン/同時編集で 409 競合が発生した際に、**3-way マージで解決** モーダルから競合箇所（BASE / LOCAL / SERVER）を確認・選択してマージ保存できること。

**手順**:
1. MT-3 の手順 1〜3 と同様に `scripts/build.sh` および一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt10.sqlite3`) での Warp サーバ起動を行い、ブラウザで `http://127.0.0.1:18080/` を開いてテスト用アカウント（例: ユーザー名 `mt10_user`、パスワード `mt10-password-123`）で新規登録・ログインする。
2. **新規作成** を押し、タイトル `比較マージ検証`、本文 `1行目\n共通の2行目\n3行目` を入力して **保存**（`r2`）し、さらに本文を `1行目\n第2版の2行目\n3行目` に変更して **保存**（`r3`）、タイトルを `比較マージ検証 v3`・本文を `1行目\n第3版の2行目\n3行目` に変更して **保存**（`r4`）する。
3. エディタツールバーの **履歴** ボタンを押して履歴パネルを開き、詳細タブの **2版比較** を押す。
   - 確認項目: 比較元・比較先のドロップダウンと **比較する** ボタンが表示され、初期ペア（例: `r3 → r4`）の差分が自動で表示されること。
4. 比較元を `r2`、比較先を `r4` に変更して **比較する** を押す。
   - 確認項目: `r2 → r4` と **タイトル変更あり** バッジが表示され、本文差分に `-共通の2行目`（赤）と `+第3版の2行目`（緑）が表示されること。
5. 履歴パネルを閉じ、開発者ツール → **Network** タブで **Offline** にチェックを入れ、本文の 2 行目を `ローカル編集の2行目` に変更して **保存** を押す（**未同期 1件** を確認）。
6. 別ターミナルから同一ユーザー (`mt10_user`) でログインして、対象文書の 2 行目を `サーバ編集の2行目` へ直接更新（`r4` → `r5`）した後、ブラウザの **Offline** チェックを外してオンラインへ復帰させる:
   ```bash
   curl -s -c ./tmp-mt10.cookies -X POST http://127.0.0.1:18080/api/auth/login \
     -H 'Content-Type: application/json' \
     -d '{"username":"mt10_user","password":"mt10-password-123"}'
   curl -s -b ./tmp-mt10.cookies http://127.0.0.1:18080/api/documents
   curl -X PUT -b ./tmp-mt10.cookies http://127.0.0.1:18080/api/documents/<DOC_ID> \
     -H 'Content-Type: application/json' \
     -H "X-CSRF-Token: <CSRF>" \
     -d '{"title":"比較マージ検証 v3","body":"1行目\nサーバ編集の2行目\n3行目","format":"markdown","folder":null,"tags":[]}'
   ```
   - 確認項目: 画面上部に競合退避バナーと **3-way マージで解決** ボタンが表示されること。
7. 競合退避バナーの **3-way マージで解決** ボタンを押す。
   - 確認項目: 「競合の 3-way マージ解決」モーダルが開き、`BASE r4 / SERVER r5 — 未解決の競合: 1 / 1件` と、共通祖先 (`BASE`)・ローカル変更 (`LOCAL`)・サーバ変更 (`SERVER`) の競合カードが表示されること。未選択の状態では **マージ結果を保存** ボタンが無効化されていること。
8. 競合カード内の **両方 (ローカル→サーバ)** ボタン（または **ローカルを採用** / **サーバを採用** / **手動編集** で任意テキストを入力）を押す。タイトルやフォルダ・タグに差異がある場合は「メタデータの差異」セクションでローカル／サーバ側を選択する。
   - 確認項目: 選択ボタンがハイライトされ、未解決件数が `0 / 1件` になり、**マージ結果を保存** ボタンが有効化されること（**手動編集** 選択時はテキストエリアで任意編集できること）。
9. **マージ結果を保存** ボタンを押す。
   - 確認項目: モーダルが閉じ、通知トースト「競合を 3-way マージして保存しました。」が表示され、競合バッジが消えてエディタ本文にマージ結果が反映され、ステータスバーのリビジョンが `r6` へ進んでいること。
10. 検証終了後、一時 DB ファイル (`./tmp-mt10.sqlite3`, `./tmp-mt10.sqlite3-wal`, `./tmp-mt10.sqlite3-shm`) および一時 Cookie ファイル (`./tmp-mt10.cookies`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Common.Merge`、`TamaTsuzura.Client.{Api,App,View,I18n}`、`TamaTsuzura.Server.Storage.Revision`、`src/client/web/styles.css` の変更時。

---

### MT-11: 共有ホスティング Apache CGI 向けデプロイバンドル作成・インストール・サブディレクトリ配置疎通検証

**確認したいこと**: `scripts/build-server.sh` / `scripts/build-client.sh` / `scripts/package-deploy.sh` で生成したデプロイバンドルを Apache CGI ホスト（サブディレクトリ配置含む）へ展開・`setup.sh` インストールでき、内部ディレクトリへの DB 隔離・カスタム Cookie 名・`ALLOW_REGISTRATION` 切替・ブラウザからのサブディレクトリ自動 API 接続が正常に動作すること。

**手順**:
1. 開発環境で `deploy_assets/deploy.conf.example` を `deploy_assets/deploy.conf` へコピーし、対象ホストの `INTERNAL_DIR`（Web ルート外）・`PUBLIC_DIR`・`PUBLIC_URL_PATH`（例: `"/editor"`）・`PUBLIC_ORIGIN`・`USE_HTTPS=true`・`COOKIE_NAME`・`ALLOW_REGISTRATION`・`PERMISSION_PRESET` を設定する。
2. 開発環境でサーバ・クライアントのビルドとバンドル作成を実行する:
   ```bash
   scripts/build-server.sh && scripts/build-client.sh
   scripts/package-deploy.sh
   ```
   - 確認項目: `scripts/build-client.sh` のログに `Optimized tamatsuzura-client.wasm with wasm-opt -Oz:` および `Verified Wasm imports (...) and exports (...)` が表示され、`dist/web/tamatsuzura-client.wasm` のサイズが最適化前（約 8.9 MiB / 9.35 MB）から大幅に削減（約 3.6 MiB / 3.79 MB、約 60% 削減）されていること。
   - 確認項目: `dist/tamatsuzura-deploy.tar.gz` がエラーなく生成され、`deploy_assets/deploy.conf` の同梱メッセージが表示されること。
3. デプロイ先ホストへバンドルを転送・展開し、`--dry-run` 確認後に本実行する:
   ```bash
   scp dist/tamatsuzura-deploy.tar.gz <host>:~/
   ssh <host> 'tar xzf tamatsuzura-deploy.tar.gz && cd deploy && ./setup.sh --dry-run && ./setup.sh'
   ```
   - 確認項目: `--dry-run` で配置先・パーミッションが意図通りに表示され、`./setup.sh` がエラーなく完了すること。
   - 確認項目: `<INTERNAL_DIR>/bin/tamatsuzura-cgi` と `<INTERNAL_DIR>/data/tamatsuzura.sqlite3` が生成され、`<PUBLIC_DIR>` 配下に `.sqlite3` が存在しないこと。
4. `curl` で API ヘルスチェック・静的配信・DB 直接遮断を確認する:
   ```bash
   curl -i https://<host>/editor/api/health
   curl -i https://<host>/editor/
   curl -i https://<host>/editor/tamatsuzura.sqlite3
   ```
   - 確認項目: `/editor/api/health` が `200 OK` と `{"status":"ok"}` を返し、`/editor/` が `200 OK`（`Cache-Control: no-cache` 付与）を返し、`.sqlite3` へのアクセスが `403 Forbidden` になること。
5. ブラウザで `https://<host>/editor`（末尾スラッシュなし）を開くと `https://<host>/editor/` へリダイレクトされることを確認し、新規登録（またはログイン）・文書作成・明示的保存・リロード復元を行う。
   - 確認項目: 開発者ツールの Network タブで `/editor/api/auth/*` および `/editor/api/documents` へリクエストが飛び、応答の `Set-Cookie` に `deploy.conf` の `COOKIE_NAME` と `HttpOnly; SameSite=Lax; Secure` が設定されること。
6. `ALLOW_REGISTRATION=false` へ変更して再デプロイし、新規登録タブから登録を試行する。
   - 確認項目: `POST /editor/api/auth/register` が `403 Forbidden` を返し、既存ユーザーでのログイン・既存文書の閲覧は引き続き正常に行えること。

**再実施が必要になる変更**: `scripts/{build-server.sh,build-client.sh,package-deploy.sh}`、`deploy_assets/*`、`TamaTsuzura.Server.{Config,Auth.Cookie,App}`、`TamaTsuzura.Client.{Api,Ffi}` の変更時。

---

### MT-12: 文書一覧・ゴミ箱のページネーション（「さらに読み込む」）およびソート順切替（モバイル・PC 共通）

**確認したいこと**: 51 件以上の文書が存在する状態で、初期表示（50 件）の下部に件数表示（例: `50 / 55件`）と **さらに読み込む** ボタンが表示され、押下により 51 件目以降が重複なく追記されること。また、並び順セレクト（更新が新しい順 / 更新が古い順 / 作成が新しい順 / 作成が古い順 / タイトル昇順 / タイトル降順）の切替がオンライン・オフライン双方で正しく動作し、フィルタ「解除」押下後も並び順が維持されること。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt12.sqlite3`) で起動し、ブラウザでテストアカウントを作成・ログインする。
2. `curl` 等で同一ユーザーの文書を 55 件作成し、ブラウザで **再読込** を押す。
   - 確認項目: 初期一覧に 50 件が表示され、一覧下部に `50 / 55件` と **さらに読み込む** ボタンが表示されること。
3. **さらに読み込む** ボタンを押す。
   - 確認項目: 残り 5 件が重複なく追記されて全 55 件へ到達し、**さらに読み込む** ボタンが消えること。
4. 検索行右端の **絞込 ▸** を押して詳細フィルタを展開し、並び順セレクトを **タイトル昇順** / **更新が古い順** / **作成が新しい順** へ切り替える。
   - 確認項目: 一覧が指定順に並び替わること。さらに検索語を入力してフィルタを適用し **解除** を押した際も、選択中の並び順が維持されること。
5. 検証終了後、一時 DB ファイル (`./tmp-mt12.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Common.Api`、`TamaTsuzura.Server.{Api,App,Storage}`、`TamaTsuzura.Client.{Api,App,View,OfflineSync}`、`docs/api/openapi.yaml` の変更時。

---

### MT-13: モバイル UI 改善（Markdown 入力補助バー・ローカル日時・ダークモード・文字サイズ設定）

**確認したいこと**: スマートフォン幅（例: 390px）および PC 幅のブラウザで、省スペース化されたヘッダ・ツールバー、ソフトキーボード向け Markdown 入力補助バー（見出し・太字・斜体・箇条書き・チェックボックス・コード・引用・リンク・字下げ/字上げ）、ローカルタイムゾーンでの日時表示、および表示設定（テーマ: 自動/ライト/ダーク、文字サイズ: 小/標準/大）の切替とリロード後の永続化が正常に動作すること。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt13.sqlite3`) で起動し、ブラウザのモバイル幅エミュレーション（390px）またはスマートフォン実機でログインする。
2. 文書一覧およびリビジョン履歴のタイムスタンプ表示を確認する。
   - 確認項目: `UTC` ではなくブラウザのローカルタイムゾーンの時刻（例: 日本環境なら JST `YYYY-MM-DD HH:MM`）で表示されること。
3. ヘッダの **表示** ボタンを押し、テーマを **ダーク**、文字サイズを **大** へ切り替えてブラウザを再読み込み (F5) する。
   - 確認項目: 画面全体および CodeMirror 6 エディタが即座にダーク配色・大サイズ文字へ切り替わり、再読み込み後も設定が維持されること。
4. Markdown 形式の文書を開き、エディタ上部の Markdown 入力補助バーから **H1** / **太字** / **・リスト** / **☑ タスク** / **⇥ 字下げ** / **⇤ 字上げ** をタップする。
   - 確認項目: エディタの現在行・選択範囲へ対応する Markdown 記法やインデントが挿入され、エディタのフォーカスが維持されること。また、形式を **テキスト** へ切り替えるか **プレビュー** モードにすると入力補助バーが非表示になること。
5. 検証終了後、一時 DB ファイル (`./tmp-mt13.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,View,I18n,EditorBridge,OfflineSync}`、`src/client/web/{index.html,styles.css,editor-entry.js,browser-bridge.js}` の変更時。

---

### MT-14: フォルダ/タグ補完・全文書一括エクスポート・複数ファイルインポート・ゴミ箱一括操作・拡張設定永続化

**確認したいこと**: メタデータパネルのフォルダ・タグ入力欄で既存フォルダ・タグが補完候補として提示されること、稼働中文書一覧の **一括保存** で JSON バックアップがダウンロードできること、**インポート** で複数テキスト/Markdown ファイルを一括取り込みできること、ゴミ箱タブの **すべて復元** / **ゴミ箱を空にする**（確認モーダル付き）が動作すること、および拡張機能の有効/無効設定がユーザー別に IndexedDB へ永続化されリロード後も維持されること。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt14.sqlite3`) で起動し、ブラウザでユーザー A を新規登録してログインする。
2. 拡張機能パネルを開いて任意の拡張機能を 1 つ無効化し、ブラウザを再読み込み (F5) する。
   - 確認項目: 再読み込み後も無効化した拡張機能が無効のまま維持されていること。別ユーザー B でログインした場合はユーザー B の既定設定（全有効）になっており、ユーザー A の設定が混入しないこと。
3. ローカルに 2 つのテキスト/Markdown ファイル（例: `a.md`, `b.txt`）を用意し、ヘッダの **インポート** ボタンから 2 ファイルを同時選択する。
   - 確認項目: 「2 件のファイルをインポートしました。」と通知され、一覧に両文書が追加されること。
4. 1 件目の文書を開いて **整理** パネルを開き、フォルダ欄・タグ欄および直下の候補チップ一覧を確認する（必要に応じて先頭文字を入力する）。
   - 確認項目: 既存フォルダ・既存タグのアプリ独自インライン候補チップが表示され、クリック／タップで選択・解除および部分一致絞り込みができること（詳細は MT-50 を参照）。
5. 一覧上部の **一括保存** ボタンを押す。
   - 確認項目: `tamatsuzura-backup-YYYY-MM-DD.json` がダウンロードされ、「全 N 件の文書をバックアップへエクスポートしました。」と通知されること。
6. 2 件ともゴミ箱へ移動し、**ゴミ箱** タブへ切り替えて **すべて復元** を押す。
   - 確認項目: 全件が稼働中へ復元されること。再度ゴミ箱へ移動して **ゴミ箱を空にする** → 確認モーダルの **すべて完全に削除する** を押すとゴミ箱が空になること。
7. 検証終了後、一時 DB ファイル (`./tmp-mt14.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,View,I18n,FileTransfer,OfflineSync}`、`src/client/web/browser-bridge.js` の変更時。

---

### MT-15: 数 MB 文書の保存・履歴再構成・2 版比較・3-way マージの Wasm クライアント動作確認

**確認したいこと**: 数 MB 規模（例: 2〜3 MiB、数万行）のテキスト/Markdown 文書をブラウザ（32-bit Wasm クライアント）で作成・編集・明示的保存・リビジョン履歴閲覧・任意 2 版比較・競合時の 3-way マージまで実行しても、メモリ枯渇やタイムアウトなく実用速度で完了すること。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt15.sqlite3`) で起動し、ブラウザでテストアカウントを **新規登録** してログインする。
2. 2 MiB 程度の Markdown ファイル（例: 25,000 行）を用意し、**インポート** ボタンから取り込む。
   - 確認項目: 取り込みおよび初回保存が数秒以内に完了し、エラーが発生しないこと。
3. 文書末尾の数行を編集して **保存** を 2〜3 回繰り返し、**履歴** パネルから過去版詳細および **2版比較** タブを開く。
   - 確認項目: 過去版の本文再構成および unified diff 比較表示がフリーズや Wasm メモリエラーなく表示されること。
4. ブラウザの DevTools でネットワークを **Offline** にして先頭行を編集・保存した後、`curl`（または別ブラウザセッション）から同文書の末尾行をオンライン更新する。ネットワークを **Online** へ戻して競合バナーから **3-way マージで解決** を開く。
   - 確認項目: 3-way マージが自動統合または競合ブロック抽出まで正常に完了し、解決後の保存が成功すること。
5. 検証終了後、一時 DB ファイル (`./tmp-mt15.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Common.{Diff,Merge}`、`TamaTsuzura.Server.Storage.*`、`TamaTsuzura.Client.App` の変更時。

---

### MT-16: クローズド運用管理 CLI (`tamatsuzura-admin`) と新規登録無効化 UI 連動

**確認したいこと**: `TAMATSUZURA_ALLOW_REGISTRATION=false` で新規登録を閉じた状態でも、`tamatsuzura-admin` CLI からユーザー作成・パスワードリセット（既存セッション強制失効）・アカウント削除・期限切れセッション掃除が行え、かつブラウザのログイン画面では `/api/health` の `registration_enabled: false` に連動して **新規登録** タブが非表示になること。

**手順**:
1. `scripts/build.sh` で `tamatsuzura-admin` およびサーバ・クライアントをビルドする。
2. 一時 DB (`./tmp-mt16.sqlite3`) に対して `tamatsuzura-admin` でユーザーを作成する:
   ```bash
   printf '%s\n' 'admin-secret-pass-123' | stack exec tamatsuzura-admin -- --db-path ./tmp-mt16.sqlite3 create-user --username closed_user --display-name '管理作成ユーザー' --password-stdin
   ```
   - 確認項目: `Created user @closed_user (id=...)` と表示され終了コード 0 で完了すること。
3. 新規登録を無効化して Warp サーバを起動する:
   ```bash
   TAMATSUZURA_DB_PATH=./tmp-mt16.sqlite3 TAMATSUZURA_ALLOW_REGISTRATION=false PORT=18080 scripts/run-server.sh
   ```
4. ブラウザで `http://127.0.0.1:18080/` を開き、`GET /api/health` の応答と認証画面を確認する。
   - 確認項目: `/api/health` が `{"registration_enabled":false,"status":"ok"}` を返し、ログイン画面に **新規登録** タブが表示されないこと。
   - 確認項目: `closed_user` / `admin-secret-pass-123` でログインできること。
5. 別ターミナルで `tamatsuzura-admin reset-password` を実行してパスワードを変更し、ブラウザ側で **再読込** を押す:
   ```bash
   printf '%s\n' 'admin-reset-pass-456' | stack exec tamatsuzura-admin -- --db-path ./tmp-mt16.sqlite3 reset-password --username closed_user --password-stdin
   ```
   - 確認項目: 既存セッションが失効してログイン画面へ戻り、新しいパスワード (`admin-reset-pass-456`) で再ログインできること。
6. 期限切れセッション掃除とアカウント削除を実行し、検証終了後に一時 DB (`./tmp-mt16.sqlite3*`) を削除する:
   ```bash
   stack exec tamatsuzura-admin -- --db-path ./tmp-mt16.sqlite3 purge-sessions
   stack exec tamatsuzura-admin -- --db-path ./tmp-mt16.sqlite3 delete-user --username closed_user
   rm -f ./tmp-mt16.sqlite3 ./tmp-mt16.sqlite3-wal ./tmp-mt16.sqlite3-shm
   ```

**再実施が必要になる変更**: `TamaTsuzura.Common.Api`、`TamaTsuzura.Server.{Admin,App,Storage.Auth}`、`TamaTsuzura.Client.{App,View}`、`docs/api/openapi.yaml` の変更時。

---

### MT-17: ユーザー向けアカウント設定（表示名変更・パスワード変更・全端末ログアウト）

**確認したいこと**: ログイン済みユーザーがヘッダーのユーザー名ボタンからアカウント設定モーダルを開き、表示名変更・パスワード変更（他端末セッションの自動失効）・全端末からの強制ログアウトを行えること。

**手順**:
1. 開発サーバ (`scripts/run-server.sh`) を起動し、ブラウザ A（通常ウィンドウ）とブラウザ B（シークレットウィンドウ）の両方で同一ユーザーとしてログインする。
2. ブラウザ A のヘッダー右上にあるユーザー名ボタンをクリックして **アカウント設定** モーダルを開く。
3. **表示名の変更** フォームで表示名を変更して保存し、ヘッダーのユーザー名表記が即座に更新されること・リロード後も維持されることを確認する。
4. **パスワードの変更** フォームで誤った現在のパスワードを入力して送信し、ログアウトされずにエラー表示されることを確認する。続いて正しい現在のパスワードと新しいパスワード（8 文字以上）を入力して変更する。
   - 確認項目: ブラウザ A はそのままログイン状態が維持され、ブラウザ B で **再読込** を押すとセッションが失効してログイン画面へ戻ること。
5. ブラウザ B で新しいパスワードで再ログインした後、ブラウザ A のアカウント設定モーダルから **全端末からログアウト** → 確認ボタンを押下する。
   - 確認項目: ブラウザ A がログイン画面へ戻り、ブラウザ B で **再読込** を押しても 401 でログイン画面へ戻ること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Auth`、`TamaTsuzura.Server.{Api,App,Auth.Middleware,Storage.Auth}`、`TamaTsuzura.Client.{Api,App,I18n,View}`、`src/client/web/styles.css`、`docs/api/openapi.yaml` の変更時。

---

### MT-18: セキュリティヘッダ・ブルートフォース制限・オンラインバックアップ・Warp バインド／ETag・NFS ジャーナルモード

**確認したいこと**: HTTP セキュリティヘッダ（厳格 API CSP / Web App CSP / `Permissions-Policy` / `X-Content-Type-Options` / `X-Frame-Options` / `Referrer-Policy`）、ログイン連続失敗時の 429 バックオフ、`tamatsuzura-admin backup` による稼働中オンラインバックアップ、`TAMATSUZURA_SQLITE_JOURNAL_MODE=delete`、Warp の `--host` 指定および静的配信 `ETag`/`304` がすべて正常に機能すること。

**手順**:
1. ループバック限定バインドで Warp サーバを起動する:
   ```bash
   TAMATSUZURA_DB_PATH=./tmp-mt18.sqlite3 TAMATSUZURA_BIND_HOST=127.0.0.1 PORT=18081 scripts/run-server.sh
   ```
2. `curl -i http://127.0.0.1:18081/api/health` と `curl -i http://127.0.0.1:18081/` を実行し、`/api/health` には厳格 API CSP（`default-src 'none'; frame-ancestors 'none'`）、`/` には Web アプリ向け CSP（`'wasm-unsafe-eval'`・`frame-src 'none'`・`script-src-attr 'none'`・`require-trusted-types-for 'script'`・`trusted-types tamatsuzura-sw` 含む）、双方に `Permissions-Policy`・`X-Content-Type-Options: nosniff`・`X-Frame-Options: DENY`・`Referrer-Policy: no-referrer` が付与されること、および静的アセットの `ETag` を `If-None-Match` に渡すと `304 Not Modified` が返ることを確認する。またブラウザで `/` を開いた際、DevTools コンソールに Trusted Types / CSP 違反が出ず Service Worker 登録・エディタ編集・プレビューが正常動作することを確認する。
3. 同一ユーザー名に対して誤ったパスワードで `POST /api/auth/login` を 5 回連続実行し、6 回目で HTTP `429 Too Many Requests`（`Retry-After` ヘッダ付き・`error: "rate_limited"`）が返ることを確認する。
4. サーバ起動中に別ターミナルでオンラインバックアップを取得する:
   ```bash
   stack exec tamatsuzura-admin -- --db-path ./tmp-mt18.sqlite3 backup --output ./tmp-mt18-backup.sqlite3
   ```
   - 確認項目: `Backed up database to ./tmp-mt18-backup.sqlite3` が出力され、`sqlite3 ./tmp-mt18-backup.sqlite3 "PRAGMA integrity_check;"` が `ok` を返すこと。
5. `TAMATSUZURA_SQLITE_JOURNAL_MODE=delete` で別 DB (`./tmp-mt18-del.sqlite3`) を起動し、`PRAGMA journal_mode;` が `delete` になることを確認した後、一時ファイル (`./tmp-mt18*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Server.{Admin,App,Auth.Cookie,Auth.Middleware,Config,Static,Storage.Auth,Storage.Schema,Storage.Types}`、`app/{CgiMain,WarpMain,AdminMain}.hs`、`deploy_assets/{setup.sh,templates/htaccess.in,templates/api.cgi.in}`、`src/client/web/index.js` の変更時。

---

### MT-19: 大規模文書打鍵性能・オンデマンドキャッシュ・Lie-Fi タイムアウト・PWA Service Worker 更新安定性

**確認したいこと**: 数 MB 文書編集時の打鍵・分割プレビューがデバウンスにより軽快に動作し、複数大規模文書キャッシュ環境でも起動時 OOM が起きないこと、Lie-Fi（無応答）環境で 30 秒以内にタイムアウトしてオフラインフォールバックすること、および Service Worker 更新バナーが Miso 描画と競合せず・他タブを強制リロードしないこと。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt19.sqlite3`) で起動し、ブラウザの DevTools（Network / Application タブ）を開いてログインする。
2. 2 MiB 程度の Markdown 文書を開き、**分割** モードへ切り替えて連続打鍵する。
   - 確認項目: 1 文字目の打鍵直後に未保存インジケータが即座に反応し、連続打鍵中はフリーズせず、入力停止後（約 180ms + 350ms 後）にプレビューが追従更新されること。また、打鍵直後（180ms 以内）に **保存** ボタンや `Ctrl+S` を押しても最新入力が取りこぼされず保存されること。
3. 複数文書を開いてキャッシュさせた後、ブラウザを再読み込み (F5) し、オフラインモードへ切り替えて一覧の文書をクリックする。
   - 確認項目: 再読み込み直後のメモリ使用量（DevTools Memory タブ）が穏当であり、オフラインで文書をクリックした際にネットワーク通信なしで IndexedDB からオンデマンドで本文が開き、通知トースト「`オフラインキャッシュから文書を開きました。`」が表示されること。
4. オンラインへ戻した状態で Lie-Fi（無応答）タイムアウトを検証する:
   - 別ターミナルで起動中の Warp サーバプロセスを一時停止する（例: `pkill -STOP tamatsuzura-server`）。
   - ブラウザでキャッシュ済み文書を開く、または編集して **保存** を押す。
   - 確認項目: 永久ハングせず約 30 秒以内にタイムアウトし、閲覧時はオフラインキャッシュへフォールバック、保存時はオフライン保存キューへ退避されること。確認後、`pkill -CONT tamatsuzura-server` でサーバプロセスを再開する。
5. タブ A とタブ B の 2 タブでアプリを開き、タブ B で文書を未保存編集状態にしたまま、`src/client/web/styles.css` 末尾に一時コメントを 1 行追記して `scripts/build-wasm.sh` を再実行し、タブ A をリロード（または DevTools の Service Workers → Update）する。
   - 確認項目: タブ A 上部に Service Worker 更新バナー（**今すぐ更新** / **あとで**）が表示され、Miso の UI 操作や再描画でバナーが消えないこと。
   - 確認項目: タブ A で **今すぐ更新** を押すとタブ A のみ再読み込みされ、タブ B は強制リロードされず未保存編集が保持されたまま「別タブで新しいバージョンへ更新されました」案内バナーが表示されること。確認後、`styles.css` の一時コメントを元に戻す。
6. 初回訪問相当（Application → Clear site data → リロード）で DevTools の Network タブを確認する。
   - 確認項目: `tamatsuzura-client.wasm` の初回ロード直後に走る SW インストールで、ブラウザ HTTP キャッシュまたは `304 Not Modified` が活用され、数 MB の不要な二重フル転送が軽減されていること。
7. 検証終了後、一時 DB ファイル (`./tmp-mt19.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,EditorBridge,Ffi,OfflineSync,View}`、`src/client/web/{editor-entry.js,browser-bridge.js,index.js,sw.js,styles.css}`、`scripts/build-wasm.sh` の変更時。

---

### MT-20: マルチタブ同期調停・オフライン冪等作成・メタデータ楽観ロック・3-way メタデータ保護・ゴミ箱 409・404 孤立ドラフト救出

**確認したいこと**: 同一アカウントで複数タブを開いた状態でのオフライン復帰同期・同時編集通知、オフライン新規作成の重複防止（`Idempotency-Key`）、フォルダ・タグのみ更新時の他端末変更保護（`base_updated_at` 楽観ロックおよび 3-way マージ既定選択）、ゴミ箱移動済み 409 の専用案内、ならびに 404 孤立ドラフトの複数件救出と 404 競合バナーのボタン制御が破綻なく機能すること。

**手順**:
1. MT-3 と同様に Warp サーバを一時 DB (`TAMATSUZURA_DB_PATH=./tmp-mt20.sqlite3`) で起動し、ブラウザで同一ユーザーのタブ A・タブ B の 2 タブを開いてログインする。
2. **マルチタブ同期排他・冪等作成**:
   - DevTools（Network タブ）で両タブをオフラインにし、タブ A で新規文書を作成して本文を入力・**保存** する（未同期キューへ 1 件積まれる）。
   - タブ A・タブ B の両方を同時にオンラインへ戻す。
   - 確認項目: タブ A・B が同時に同期を開始しても文書が重複作成されず 1 件のみサーバ登録されること。また、タブ A でエディタの Undo (`Ctrl+Z`) 履歴・カーソル位置が ID 昇格後も維持されること。
3. **マルチタブ同時編集通知**:
   - タブ A・タブ B で同じ文書を開く。タブ B で本文を未保存のまま 1 文字追記しておく。
   - タブ A で本文を編集して **保存** する。
   - 確認項目: タブ B の未保存入力は上書きされず、スティッキー通知トースト「`別のタブでこの文書が更新されました。上書きを防ぐため、保存前に内容を確認してください。`」が表示されること。
   - 続いてタブ B で未保存変更を破棄（またはクリーン状態の別タブを用意）してタブ A で再度 **保存** すると、クリーン状態のタブ B が自動的に最新内容へ追従更新されること。
4. **フォルダ・タグのみ更新の楽観ロック & 3-way メタデータ自動保護**:
   - タブ A・タブ B で同一文書（r1）を開く。タブ A でフォルダまたはタグのみを変更して **保存** する（リビジョンは r1 のまま `updated_at` が更新される）。
   - タブ B で本文のみを編集して **保存** する。
   - 確認項目: サイレント上書きされず 409 競合退避バナーが表示されること。バナーの **3-way マージで解決** を開くと、ローカルで変更していないフォルダ／タグは既定で **サーバを採用** が選択されており、そのまま **マージ結果を保存** してもタブ A のフォルダ／タグ変更が巻き戻らないこと。
5. **ゴミ箱移動済み 409 の専用分類**:
   - タブ A・タブ B で同一文書を開く。タブ A でその文書を **ゴミ箱へ移動** する。
   - タブ B で本文を編集して **保存** する。
   - 確認項目: 競合退避バナーに「`この文書は他端末等でゴミ箱へ移動されているため保存できませんでした。ゴミ箱から復元するか、別文書として救出してください。`」と表示され、**3-way マージで解決** および **退避内容をエディタへ反映** ボタンが表示されないこと。
6. **404 競合時ボタン制御 & 複数 404 孤立ドラフト救出**:
   - 文書を 2 件作成し、両方で未保存編集（ローカルドラフト退避）を発生させた後、別タブ（または API）で両文書をゴミ箱経由で完全削除する。
   - 元タブでそれぞれの文書をクリック（404 受信）すると、画面上部に各文書のタイトル付き孤立ドラフト救出バナーが 2 件分表示され、個別に **新規文書として復元** または **ドラフトを破棄** できること。
   - また、オフライン保存キューに入っていた文書がサーバ上で完全削除された状態で同期（404 競合退避）された場合、競合バナーに **3-way マージで解決** および **退避内容をエディタへ反映** ボタンが表示されず、**別文書として保存** と **退避を破棄** のみ選択できること。
7. **オフライン認証 (`ModeOffline`) UI 制御**:
   - オフライン状態のままページをリロードし、オンライン専用ボタン（履歴・ゴミ箱移動・完全削除・復元）が無効化されていること、およびローカル未同期文書のみ破棄可能であることを確認する。
8. 検証終了後、一時 DB ファイル (`./tmp-mt20.sqlite3*`) を削除する。

**再実施が必要になる変更**: `TamaTsuzura.Common.Api`、`TamaTsuzura.Server.{Api,App,Storage,Storage.Schema,Storage.Types}`、`TamaTsuzura.Client.{Api,App,I18n,OfflineSync,View}`、`src/client/web/browser-bridge.js`、`docs/api/openapi.yaml` の変更時。

---

### MT-21: モバイルファースト UI・ソフトキーボード追従・オーバーフローメニュー・フォーカス維持・狭幅 `ModeSplit` フォールバック・ダークモード `theme-color`

**確認したいこと**: スマートフォン幅（例: 390×844px）で画面高さが `100dvh` / `visualViewport` に収まり、ヘッダおよびエディタツールバーの二次操作がオーバーフローメニューに集約されて広い編集領域が確保されること、Undo/Redo や Markdown 補助バーをタップしてもエディタフォーカス（ソフトキーボード）が閉じないこと、標準レイアウト設定時にタッチターゲットが 44px 以上確保されること、画面幅縮小時に `ModeSplit` が `ModeEdit` へフォールバックすること、およびダークモード切替で `<meta name="theme-color">` が動的更新されること。

**手順**:
1. 開発サーバ (`scripts/run-server.sh`) を起動し、スマートフォン実機またはブラウザ DevTools のモバイルエミュレーション（幅 390px）でログインし、Markdown 文書を開く。
2. ヘッダとエディタツールバーのレイアウトを確認する。
   - 確認項目: ヘッダはタイトル・接続バッジ・**新規作成**・**メニュー** ボタンが整理され、**メニュー** をタップすると **表示**・ユーザー名・**インポート**・**再読込**・**ログアウト** がドロップダウン表示され、背景タップで閉じること。
   - 確認項目: エディタツールバーは **一覧へ**・**保存**・モード切替・**戻す**・**やり直す**・**その他** に整理され、**その他** をタップすると **検索・置換**・**整理**・**履歴**・**拡張機能**・**エクスポート**・**ゴミ箱へ** がドロップダウン表示され、項目タップまたは背景タップでメニューが自動的に閉じること。
   - 確認項目: 表示設定の **レイアウト** を **標準** に切り替えているとき、各ボタンおよびタブ・入力欄のタッチ領域が 44px 以上確保されていること（既定の **自動** では 600px 以下の狭幅でコンパクト表示が適用される。コンパクト表示の詳細は MT-39 を参照）。
3. エディタ本文をタップしてフォーカス（ソフトキーボード表示）した状態で、Markdown 補助バー（**H1** / **太字** 等）および **戻す** / **やり直す** ボタンをタップする。
   - 確認項目: エディタのフォーカスが外れずソフトキーボードが閉じないまま入力・Undo/Redo が実行され、ソフトキーボード表示中もエディタ領域がビューポート内に収まってスクロール可能であること。
4. PC 幅（900px 以上）で **分割** モードを選択した後、ブラウザウィンドウ幅を 899px 未満へ縮小する。
   - 確認項目: 自動的に **編集** モードへフォールバックし、狭幅で分割表示に固定されないこと。
5. ヘッダの **メニュー** から **表示** を開き、テーマを **ライト** / **ダーク** へ切り替える。
   - 確認項目: DevTools Elements タブで `<meta name="theme-color">` の `content` 属性がライト時 `#1f5f99`・ダーク時 `#181f29` へ動的に切り替わること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,I18n,OfflineSync,View}`、`src/client/web/{browser-bridge.js,styles.css,index.html}` の変更時。

---

### MT-22: ショートカット・括弧自動閉じ・モーダル操作・保存して移動・タグ補完・一括エクスポート進捗/キャンセル

**確認したいこと**: `Ctrl+S`/`Cmd+S` の未変更時ガード、プレビュー／パネル表示中の `Ctrl+F` 非横取り、macOS `Cmd+Option+F` 置換対応と `Ctrl+H` 非競合、CodeMirror の括弧自動閉じ、モーダルの `Escape`/背景クリック閉じ、未保存確認モーダルの「保存して移動」、検索クリア時自動再検索、2 個目以降のタグ補完、ソート順維持、モバイルファイルインポート、および一括エクスポートの進捗表示・キャンセルがすべて正常に動作すること。

**手順**:
1. 開発サーバ (`scripts/run-server.sh`) を起動し、ブラウザでログインして Markdown 文書を開く。
2. **未変更時 `Ctrl+S`/`Cmd+S` ガード & 括弧自動閉じ**:
   - 未編集（保存済み）状態で `Ctrl+S`（macOS は `Cmd+S`）を押す。
   - 確認項目: DevTools Network タブで不要な `PUT /api/documents/{id}` が送信されず、空リビジョンが増えないこと。
   - エディタで `(` / `[` / `` ` `` / `「` を入力する。
   - 確認項目: 閉じ括弧が自動補完されてカーソルが中央に配置され、直後に `Backspace` を押すと開き括弧のみが削除されて閉じ括弧（`)` / `]` / `` ` `` / `」`）が残ること（M90 で連動ペア削除を廃止）。
3. **検索／置換ショートカット制御**:
   - **プレビュー** モード、または **履歴** / **拡張機能** パネルを開いた状態で `Ctrl+F`（macOS は `Cmd+F`）を押す。
   - 確認項目: エディタ検索パネルに横取りされずブラウザ標準のページ内検索が開くこと。
   - **編集** モードへ戻し、Windows/Linux では `Ctrl+H`、macOS では `Cmd+Option+F` を押す。
   - 確認項目: エディタの置換欄付き検索パネルが開くこと（macOS では `Ctrl+H` が標準の Backspace として機能すること）。
4. **未保存確認モーダルの「保存して移動」＆ `Escape`/背景クリック**:
   - 本文を 1 文字編集し、未保存のまま別文書をクリックして未保存確認モーダルを開く。
   - 確認項目: **キャンセル**・**変更を破棄して移動**・**保存して移動** の 3 ボタンが表示され、背景クリックまたは `Escape` キーでモーダルが閉じること。
   - 再度モーダルを開き **保存して移動** をクリックする。
   - 確認項目: 編集内容が保存された後、選択した別文書へ自動遷移すること。
5. **検索クリア再検索・2 個目以降タグ補完・ソート順維持**:
   - 一覧の検索欄に語句を入力して検索実行した後、入力欄を空にする。
   - 確認項目: 自動的に全件一覧へ再検索されること。
   - **整理** パネルのタグ入力欄で既存タグを 1 つ入力して `, ` を続けた際、2 個目以降の既存タグ候補が補完表示されること。
   - 検索行右端の **絞込 ▸** を展開して一覧の並び順を **タイトル昇順** にした状態で文書を新規作成・保存し、一覧がタイトル昇順のまま維持されること。
6. **一括エクスポート進捗・キャンセル & モバイルファイルインポート**:
   - 一覧ヘッダの **一括保存** をクリックし、件数進捗（`出力中... (x/y)`）と **キャンセル** ボタンが表示されること、**キャンセル** 押下で中断通知が出て停止することを確認する。
   - モバイル実機またはモバイルブラウザで **インポート** からファイルを選択した際、選択画面から戻っても誤キャンセルされず取り込まれることを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,I18n,View}`、`src/client/web/{editor-entry.js,browser-bridge.js,styles.css}` の変更時。

---

### MT-23: Markdown プレビュー改善（TOC リンク・テーブル・オートリンク）と Haskell 拡張実用化（M16 Phase 3）

**目的**: `<!-- TOC -->` 非表示・見出しアンカーリンク・GFM 1 ハイフンテーブル・オートリンクの描画、および選択範囲対象の Haskell 拡張実行・パラメータ設定・コマンドパレット・スクロール位置維持を確認する。

**前提条件**:
- 開発サーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **TOC アンカーリンク・HTML コメント非表示・GFM 記法**:
   - Markdown 文書に複数の見出し（`# 第1章`, `## 節 1.1`）、1 ハイフン区切りの GFM テーブル（`| A | B |\n| - | -: |\n| 1 | 2 |`）、ネスト強調（`` **太字 *斜体* と `*` コード** ``）、オートリンク（`<https://example.com>` および `https://example.org/test`）を入力する。
   - 拡張機能パネルから **目次 (TOC) を生成・更新** を実行し、**プレビュー** モードへ切り替える。
   - 確認項目: `<!-- TOC -->` / `<!-- /TOC -->` が生文字として表示されないこと。TOC の見出しリンクをクリックすると該当見出し（`id` 属性付き）へジャンプすること。1 ハイフンテーブル・ネスト強調・オートリンクが正しく描画されること。
2. **拡張パラメータ設定 & 選択範囲実行 & スクロール維持**:
   - 拡張機能パネルで **テキスト変換** を有効化し、**行をソート** の **並び順** を **降順 (Z → A)** へ変更した後、拡張機能パネルを閉じてエディタへ戻る。
   - 複数行の本文のうち中間の 3 行のみを選択し、コマンドパレット（`Ctrl+Shift+P` / macOS は `Cmd+Shift+P`、またはツールバーの **コマンド** ボタン）を開く。
   - 確認項目: コマンドパレットが開いた直後に検索入力欄へ自動でフォーカスが移ること。検索欄に `ソート` と入力して **行をソート** をクリックすると、選択した 3 行のみが降順に並び替えられ、前後の行は維持され、コマンドパレットが自動で閉じてエディタの選択範囲・スクロール位置が維持されること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Markdown,App,View,I18n,EditorBridge}`、`TamaTsuzura.ExtensionApi`、`TamaTsuzura.Extensions.*`、`src/client/web/{editor-entry.js,styles.css}` の変更時。

---

### MT-24: 本番デプロイバンドル・管理 CLI・複合レート制限・HSTS オプトイン・CGI/Warp 例外堅牢性（M17）

**目的**: 配布バンドルへの `tamatsuzura-admin` 同梱・配置、`backup` の `0600` 権限強制、拡充された管理 CLI コマンド、IP＋ユーザー名複合レート制限、HSTS `includeSubDomains` オプトイン設定、および Warp `Server` ヘッダ抑止と CGI/Warp 構造化 JSON 500 応答を実機相当で確認する。

**前提条件**:
- Linux 環境で `scripts/package-deploy.sh` および `tamatsuzura-admin` / `tamatsuzura-server` / `tamatsuzura-cgi` が実行可能であること。

**手順と確認項目**:
1. **デプロイバンドルと `tamatsuzura-admin` 同梱確認**:
   - `scripts/package-deploy.sh --skip-wasm`（またはフルビルド）を実行し、`dist/` のアーカイブ内および展開先に `bin/tamatsuzura-cgi` と `bin/tamatsuzura-admin` の双方が含まれることを確認する。
   - `deploy_assets/deploy.conf` を作成してテストディレクトリ向けに `deploy_assets/setup.sh` を実行し、静的アセットがアトミック配置され、`tamatsuzura-admin` が配置されること、および設定サマリに `COOKIE_PATH`・`HSTS_INCLUDE_SUBDOMAINS` が表示されることを確認する。
2. **管理 CLI (`backup` `0600`・`list-users`・`unlock-user`・`purge-rate-limits`・`purge-trash`)**:
   - 一時 DB に対し `tamatsuzura-admin create-user`（`--password-stdin` 経由）→ `list-users` → `backup --output ./tmp-mt24-bak.sqlite3` を実行する。
   - 確認項目: `stat -c '%a' ./tmp-mt24-bak.sqlite3` が `600` であること。`list-users` に作成したユーザーが表示されること。
   - 連続ログイン失敗でロックアウトされたユーザーに対し `tamatsuzura-admin unlock-user --username <user>` を実行し、即座にログイン可能になること。`purge-rate-limits` および `purge-trash --older-than-days 0` が正常終了すること。
3. **複合レート制限・HSTS オプトイン・Warp `Server` ヘッダ抑止**:
   - `TAMATSUZURA_TRUST_PROXY_HEADERS=true` で `tamatsuzura-server` を起動し、`curl -i http://127.0.0.1:8080/api/health` のレスポンスに `Server:` ヘッダが含まれないこと、および `Content-Security-Policy` に `form-action 'self'` が含まれることを確認する。
   - `curl -i -H 'X-Forwarded-Proto: https' http://127.0.0.1:8080/api/health` で既定では `Strict-Transport-Security: max-age=31536000`（`includeSubDomains` なし）が返り、`TAMATSUZURA_HSTS_INCLUDE_SUBDOMAINS=true` 指定時のみ `; includeSubDomains` が付加されることを確認する。
   - 同一 IP から誤パスワードで 5 回失敗しても別 IP からの同一ユーザーログインはブロックされないこと、および `POST /api/auth/register`・`PUT /api/auth/password` も連続試行で `429 Too Many Requests` を返すことを確認する。
4. **CGI/Warp 例外堅牢性（構造化 JSON 500/400・内部詳細非漏洩）**:
   - `REQUEST_METHOD=GET SCRIPT_NAME=/api PATH_INFO=/health GATEWAY_INTERFACE=CGI/1.1 SERVER_PROTOCOL=HTTP/1.1 SERVER_NAME=localhost SERVER_PORT=80 REMOTE_ADDR=127.0.0.1 TAMATSUZURA_DB_BUSY_TIMEOUT_MS=invalid stack exec tamatsuzura-cgi` を実行し、`Status: 500`・`Cache-Control: no-store`・`{"error":"internal_error","message":"Internal server error"}` が返り内部詳細が標準出力へ漏洩しないことを確認する。
   - 起動中の `tamatsuzura-server` に対し不正な HTTP リクエスト行（例: `printf 'BADREQUEST\r\n\r\n' | nc 127.0.0.1 8080`）を送出し、`Server:` ヘッダなしで `400 Bad Request`・`Cache-Control: no-store`・構造化 JSON エラーが返ることを確認する。
5. 検証終了後、一時ファイル (`./tmp-mt24*`) を削除する。

**再実施が必要になる変更**: `scripts/{build-server.sh,package-deploy.sh,run-server.sh}`、`deploy_assets/{setup.sh,deploy.conf.example,templates/htaccess.in,templates/api.cgi.in}`、`TamaTsuzura.Server.{Admin,Api,App,Auth.Cookie,Auth.Middleware,Config,Storage,Storage.Auth,Storage.Revision,Storage.Schema}`、`app/{CgiMain,WarpMain}.hs` の変更時。

---

### MT-25: 未保存インポート保護・オフラインローカルログアウト・二段デバウンス離脱フラッシュ（M18 Phase 1 / M33 Phase 1 更新）

**目的**: 未保存確認モーダル経由のインポートキャンセル時のドラフト・Undo 保護、オフライン時のローカルログアウト確認モーダルと全データ消去、未同期キュー残存時のログアウト警告、および 180ms 以内の高速タブ閉鎖時のドラフト保護をブラウザ実機で確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みで文書を 1 件以上保有していること。

**手順と確認項目**:
1. **未保存インポートのキャンセル保護と「保存して移動」案内**:
   - 文書を開いて本文を数文字編集し（未保存状態、Undo 可能）、ヘッダの「インポート」をクリックする。
   - 未保存確認モーダルで「変更を破棄して移動」をクリックし、開いたファイル選択ダイアログを「キャンセル」で閉じる。
   - 確認項目: 編集中の本文が失われず、`Ctrl+Z`（Undo）も機能すること。
   - 再度「インポート」をクリックし、「保存して移動」をクリックする。
   - 確認項目: 文書が保存された後、「保存しました。続けて「インポート」ボタンを押してファイルを選択してください。」と通知され、ユーザージェスチャ切れによる無音ブロックが発生しないこと。
2. **オフラインローカルログアウト確認と未同期・競合残存時のログアウト警告**:
   - DevTools でネットワークを Offline に切り替える。
   - 確認項目: ヘッダの「ログアウト」ボタンが有効であり、ツールチップでローカルデータとキャッシュを消去してログアウトする旨が表示されること。クリックすると「オフラインでのローカルログアウト」確認モーダルが表示され、サーバ側セッション失効はオンライン復帰後または別端末で行う旨が案内され、「キャンセル」で維持できること。
   - ネットワークを Online に戻し、別タブで同一文書を更新保存したうえで元タブから古い版を上書き保存して 409 競合退避（`syncConflicts` が 1 件以上残存する状態）を作成する（または DevTools の Network リクエスト遮断でオンライン状態の未同期キューを残す）。
   - 編集中の未保存変更がない状態でヘッダの「ログアウト」をクリックする。
   - 確認項目: 「ログアウトの確認」モーダルが表示され、未同期保存または未解決競合およびローカルキャッシュがすべて消去される旨の警告と「このままログアウト」「キャンセル」ボタンが表示されること。
3. **180ms＋400ms 二段デバウンス間のタブ閉鎖フラッシュ**:
   - 文書を開き、特徴的な文字列を入力した直後（180ms 未満のタイミングで）即座に別タブへ切替 (`visibilitychange: hidden`) またはページをリロードする（離脱確認ダイアログが出たら離脱を選択）。
   - 確認項目: 再読み込み後に直前に入力した文字列が未保存ドラフトとして復元されること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,DraftStorage,I18n,OfflineSync,View}`、`src/client/web/browser-bridge.js` の変更時。

---

### MT-26: オフラインインポート・8 件超キャッシュ検索・マルチタブ通知・SW 更新整合性（M18 Phase 2 / M33 Phase 2 / M37 更新）

**目的**: オンライン認証済み状態からのオフライン遷移 UI 制御統一、オフラインでのファイルインポート (`local-*`)、8 件超キャッシュ文書の本文検索、複数孤立ドラフト救出、および Service Worker 更新キャンセル耐性とサブディレクトリ末尾スラッシュ付きスコープ（オンライン `.htaccess` 301 補正）を確認する。

**前提条件**:
- Wasm クライアントが HTTPS または `localhost` で Service Worker 有効状態で動作しており、ログイン済みであること。

**手順と確認項目**:
1. **オフライン遷移 UI 制御統一とオフラインインポート**:
   - ログイン後に DevTools で Offline へ切り替える。
   - 確認項目: ユーザー名（アカウント設定）、リビジョン履歴、非 `local-*` 文書のゴミ箱移動／復元／完全削除が無効化されること。一方、「インポート」ボタンは有効であること。
   - オフラインのまま `.md` ファイルをインポートする。
   - 確認項目: エラーにならず `local-*` 文書として作成・編集画面表示され、オンライン復帰時に自動でサーバへ同期されること。
2. **8 件超キャッシュ文書のオフライン本文検索とタグ・フォルダ補完**:
   - 9 件以上の文書を開いて IndexedDB へキャッシュし、そのうち最古（LRU 9 件目以降）の文書に固有キーワードを含めておく。
   - Offline に切り替えてリロードし、サイドバーのタグ／フォルダ選択肢がキャッシュから集計されていること、および固有キーワードで検索して最古の文書がヒットすることを確認する。
3. **Service Worker「今すぐ更新」の未保存確認とサブディレクトリ末尾スラッシュ付きスコープ**:
   - 未保存変更がある状態で新バージョンの SW 更新バナーが表示された際、「今すぐ更新」をクリックする。
   - 確認項目: `SKIP_WAITING` 送出前に確認ダイアログが表示され、「キャンセル」を選ぶと旧キャッシュが維持されたまま再度「今すぐ更新」を押せること。
   - サブディレクトリ配置（例: `/editor/`）環境でオンライン状態のまま `/editor`（末尾 `/` なし）へアクセスし、`.htaccess` の 301 リダイレクトで `/editor/` へ遷移すること、および DevTools の Application > Service Workers で登録スコープが末尾 `/` 付き（`/editor/`）に限定されていること（M33 Phase 2 で同一オリジン隣接パス `/editor2` 等への誤介入を防ぐため、末尾 `/` なしのオフライン SW リダイレクトを廃止し末尾 `/` 付きスコープへ統一。また M37 で旧 M18〜M32 裸パス登録からの自動更新デッドロックを防ぐため既定 `SW_ALLOW_LEGACY_BARE_SCOPE=true` により移行完了まで更新取得を許可し無ノイズ自動移行する。詳細は MT-48 参照）。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,OfflineSync,View}`、`src/client/web/{browser-bridge.js,index.js,sw.js}` の変更時。

---

### MT-27: 3-way マージ (`ChooseCustom`/連続 409/メタデータ BASE 表示・保護) と競合バナー整合性（M18 Phase 3）

**目的**: 3-way マージ手動編集 (`ChooseCustom`) の次行結合防止、CRLF ファイルインポート正規化、連続 409 時の編集維持再マージ、メタデータ競合 UI の BASE 表示と一括「自分の変更を採用」時の未変更メタデータ保護、およびゴミ箱化済み文書へのマージ/適用抑止をブラウザ実機で確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、同一アカウントで 2 タブを開いていること。

**手順と確認項目**:
1. **メタデータ BASE 表示・未変更メタデータ保護・`ChooseCustom` 末尾改行補完**:
   - タブ A で文書（タイトル「元タイトル」、本文 3 行）を開き、タブ B でタイトルを「サーバ変更タイトル」、2 行目を変更して保存する。
   - タブ A でタイトルは変えず 2 行目だけ編集して保存し、409 競合バナーから「3-way マージで解決」を開く。
   - 確認項目: メタデータ差異欄に `共通祖先 (BASE): 元タイトル` が表示され、「すべてローカルを採用」を押しても未変更のタイトルはサーバ側（「サーバ変更タイトル」）が維持されること。
   - 競合ブロックで「手動編集」(`ChooseCustom`) を選び、末尾改行なしで任意の 1 行を入力して「マージ結果を保存」を押す。
   - 確認項目: 保存後の本文で 2 行目と 3 行目が 1 行に結合されず改行が保たれていること。
2. **連続 409 時の最新サーバ版再取得＋編集維持**:
   - 3-way マージモーダルを開いて手動編集を入力した状態で、保存を押す前にタブ B でさらに別行を更新保存する。
   - タブ A で「マージ結果を保存」を押す。
   - 確認項目: モーダルが閉じずに「マージ中にサーバ側で別の更新がありました。編集内容を保持したまま最新版で再マージしました。内容を確認して再度保存してください。」と通知され、手動編集内容が保持されたまま再保存できること。
3. **競合バナー「別文書として保存」とゴミ箱化済み文書の保護**:
   - 同一文書が退避内容と同じ状態で競合バナーの「別文書として保存」をクリックし、不要な未保存確認モーダルなしで即座に新規文書として保存されることを確認する（退避後に追加編集している場合は未保存確認モーダルで保護されること）。
   - 競合発生後にタブ B で対象文書をゴミ箱へ移動し、タブ A で「3-way マージで解決」または「退避内容をエディタへ反映」をクリックした際、ゴミ箱内文書への適用が拒否されてゴミ箱競合へ切り替わることを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Common.Merge`、`TamaTsuzura.Client.{App,FileTransfer,I18n,View}` の変更時。

---

### MT-28: モバイル幅 (`<900px`) ソフトキーボード展開時の編集領域・iOS `visualViewport.offsetTop` 追従（M19 Phase 1）

**目的**: モバイル幅（`<900px`）でソフトキーボードを展開した際、およびメタデータパネル・検索パネルを同時展開した際に `.tt-editor-shell` と編集領域（`.tt-workspace`）が圧迫・崩壊せず快適に執筆できること、および iOS Safari の `visualViewport.offsetTop` パンに追従することを確認する。

**前提条件**:
- スマートフォン実機（Android Chrome / iOS Safari）または iOS Simulator（画面幅 360px〜430px）。※ ソフトキーボードによる `visualViewport` 縮小および手順 3 の iOS ビューポートパンは PC ブラウザの DevTools エミュレーションだけでは再現できないため、実機または Simulator での確認を前提とする。

**手順と確認項目**:
1. **ソフトキーボード展開時の編集領域確保**:
   - モバイル幅で Markdown 文書を開き、本文エディタをタップしてソフトキーボードを表示する。
   - 確認項目: `:root[data-keyboard-open="true"]` が付与され、ヘッダ（`.tt-header`）・表示設定バー（`.tt-display-settings-bar`）・ステータスバー（`.tt-statusbar`）が一時的に折りたたまれ、ツールバー・Markdown 補助バー（Markdown 文書時）・本文エディタ（`.tt-workspace` / `.tt-cm-pane`）が十分な高さ（本文エディタ最小 140px 以上）で表示されること。
2. **「整理」・「検索・置換」パネル同時展開時のスクロール耐性**:
   - ソフトキーボード展開状態でツールバー「その他」から「整理」または「検索・置換」パネルを開く。
   - 確認項目: パネル自体が縦スクロール可能な上限高さに収まり、本文エディタが 0px に潰れず `.tt-editor-shell` の縦スクロールでエディタへ到達・入力できること。
3. **iOS Safari での `visualViewport` 追従・モーダル表示・キーボード収納時の復帰**:
   - iOS Safari で本文下部やタイトル欄をタップしてキーボードを表示・上下スクロールした際、ツールバーが画面外へ消えずに追従すること（`--tt-viewport-offset-top` / `data-vv-offset="true"` 反映）。
   - ソフトキーボード展開状態でコマンドパレット等のモーダルを開いた際、モーダル上下がクリッピングされずスクロールで到達できること。
   - キーボードを閉じた際、`data-keyboard-open` が解除されヘッダおよびステータスバーが元の状態へ復帰すること。

**再実施が必要になる変更**: `src/client/web/browser-bridge.js`、`src/client/web/styles.css`、`docs/BROWSER_COMPATIBILITY.md` の変更時。

---

### MT-29: 大容量文書のメタデータ入力・分割プレビュー・3-way マージ折りたたみ／次競合ジャンプ・ストリーミング一括エクスポート（M19 Phase 2）

**目的**: 数 MB 規模の大容量文書を開いた状態でのタイトル・フォルダ・タグ入力応答性、Markdown 分割プレビュー／リビジョン詳細・差分の初期表示制限と展開ボタン、3-way マージの無競合ブロック折りたたみと「次の未解決競合へ」ジャンプ、および一括エクスポートの未同期 `pendingSaves` 反映を確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **大容量文書でのメタデータ編集（タイトル・フォルダ・タグ）**:
   - 1〜4 MB 程度の本文を持つ Markdown 文書を開き、タイトル欄および「整理」パネルのフォルダ・タグ欄を連続入力する。
   - 確認項目: 入力が引っかからずに追従し、リロード後に変更後のメタデータおよび大容量本文の双方が未保存ドラフトから復元されること。
2. **分割プレビュー・リビジョン履歴の段階表示と展開**:
   - 大容量（300 ブロック超）の Markdown 文書を分割プレビューで開く。
   - 確認項目: 初期状態では先頭 250 ブロックのみ描画され、下部に「大容量文書のため先頭ブロックのみ描画しています。」と「さらに表示」「すべて表示」ボタンが表示され、クリックで残りが展開されること。
   - 履歴パネルで大容量リビジョン本文（50,000 文字超）／差分（400 行超）を開いた際も同様に「さらに表示」「すべて表示」で段階展開できること。
3. **3-way マージの無競合ブロック折りたたみと「次の未解決競合へ」**:
   - 複数箇所（離れた行）に競合を持つ長文で 3-way マージモーダルを開く。
   - 確認項目: 9 行以上の無競合領域が先頭 3 行＋「… 他 N 行を折りたたみ中」「展開」＋末尾 3 行で折りたたまれ、「展開」／「折りたたむ」で開閉できること。
   - 「次の未解決競合へ」ボタンをクリックすると、未解決の競合カードへ順にスクロール移動すること。
4. **ストリーミング一括エクスポートと未同期変更の反映**:
   - オフラインで新規文書を作成し、既存文書 1 件も編集して未同期保存キュー（`pendingSaves`）に残した状態で「一括保存」（一括エクスポート）を実行する。
   - 確認項目: ダウンロードされた JSON バックアップファイルが有効な JSON であり、未同期のローカル新規文書および既存文書の未同期変更内容が含まれていること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,DraftStorage,FileTransfer,Markdown,View}`、`src/client/web/browser-bridge.js` の変更時。

---

### MT-30: Markdown 構文・見出し ID 衝突防止・検索ショートカット・ゴミ箱一括操作・モーダルフォーカストラップ（M19 Phase 3）

**目的**: 見出し DOM `id` プレフィックス (`tt-md-h-`) と TOC リンクの整合、外部画像フォールバックリンクおよび相対リンクの別タブ遷移、日本語 Markdown 構文（`_強調_`・裸 URL・複数行 HTML コメント・リスト内コードブロック）、検索ショートカット（`F3`/`Shift+F3`/`Cmd+G`/`Cmd+Shift+G`・選択語初期入力・macOS `Ctrl+K` 非奪取・`ModePreview` 検索整理・上限超過 `10000+` 表示）、ゴミ箱一括操作の進捗・中断・フィルタ整合、未保存ドラフト付き文書の削除確認、およびモーダルフォーカストラップ／コマンドパレットキーボード操作を確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **見出し ID プレフィックス・TOC・相対リンク・外部画像**:
   - `# tt-cm-editor` のようなアプリ内部 ID と同名になりうる見出しを含む Markdown 文書で TOC を生成し、プレビュー表示する。
   - 確認項目: 見出しの `id` が `tt-md-h-tt-cm-editor` となり、TOC リンク（`#tt-md-h-tt-cm-editor`）クリックで該当見出しへスクロールし、エディタ本体 DOM ID と衝突しないこと。
   - 相対リンク `[メモ](notes/foo.md)` をクリックした際、別タブで開き編集中の SPA タブが離脱しないこと。
   - 外部画像 `![ロゴ](https://example.com/logo.png)` をプレビューした際、既定 CSP で画像が遮断されても別タブで開くフォールバックリンクが表示されること。
2. **日本語 Markdown 構文**:
   - 「日本語の_強調_です」「詳細はhttps://example.com/pathをご覧ください」、複数行 HTML コメント `<!--\n非表示\n-->`、およびリスト項目内のインデント済みコードブロックをプレビューする。
   - 確認項目: `_強調_` が斜体、`https://example.com/path` のみがリンク化、複数行コメントが非表示、リスト内コードブロックがリストを分断せず項目内に描画されること。
3. **検索ショートカット・`ModePreview`・上限超過表示**:
   - 本文中の単語を選択して `Ctrl+F`（macOS は `Cmd+F`）を押すと、選択語が検索欄へ自動入力されること。
   - `F3` / `Shift+F3` および `Cmd+G` / `Cmd+Shift+G`（非 macOS は `Ctrl+G` / `Ctrl+Shift+G`）で一致箇所を前後移動できること。
   - macOS で `Ctrl+K` を押してもリンク挿入・コマンドパレットのいずれも奪われず（リンク挿入は `Cmd+K`、コマンドパレットは `Cmd+Shift+P`）、プレビュー専用モードへ切替時は検索パネルが閉じること。
   - 10,000 件超の一致を含む長文（例: `a` を 12,000 回含む本文）で検索した際、件数カウンタが `10000+件`（選択中は `N / 10000+件`）のように上限超過表示になること。
4. **ゴミ箱一括操作・未保存削除確認・モーダルフォーカストラップ・コマンドパレット操作**:
   - 未保存変更がある文書で「ゴミ箱へ」を押すと「未保存の変更があります。ゴミ箱へ移動しますか？」確認モーダルが表示され、「破棄してゴミ箱へ」で移動できること。
   - ゴミ箱タブで検索／タグ等で絞り込んだ状態で「すべて復元」または「ゴミ箱を空にする」を実行した際、進捗件数と「中断」ボタンが表示され、絞り込み対象のみに作用すること。
   - モーダル表示中に `Tab` / `Shift+Tab` でフォーカスがモーダル内に留まり、コマンドパレット（`Ctrl+Shift+P` / `Cmd+Shift+P`）で `ArrowDown` / `ArrowUp` / `Enter` によりコマンドを選択実行できること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Text`、`TamaTsuzura.Extensions.MarkdownFormatter`、`TamaTsuzura.Client.{App,EditorBridge,I18n,Markdown,View}`、`src/client/web/{browser-bridge.js,editor-entry.js}` の変更時。

---

### MT-31: 拡張パラメータのユーザー別永続化・文書未選択時の拡張設定・MarkdownFormatter/TrimTrailingSpaces・I18n 分離（M19 Phase 4）

**目的**: 拡張コマンドのパラメータ設定 (`extensionParams`) がユーザー別に IndexedDB へ永続化・復元されること、文書未選択状態からヘッダ／空エディタ画面の「拡張機能」ボタンで設定パネルを開閉できること、`MarkdownFormatter`・`TrimTrailingSpaces` のエッジケース保護、および `src/client/web/messages.js` による起動／SW 更新バナー文言の上書き確認を行う。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **文書未選択時の拡張設定アクセスと `extensionParams` 永続化**:
   - 文書を選択していない状態で、ヘッダ（モバイル狭幅時は「メニュー」→「拡張機能」）またはエディタ空状態（「左の一覧から文書を選ぶか、「新規作成」から執筆を始めてください。」）の「拡張機能」ボタンをクリックする。
   - 確認項目: 拡張機能管理パネルが開き、「文書を開くと拡張コマンドを実行できます（有効化・パラメータ設定は文書未選択でも変更可能です）。」バナーが表示され、コマンド実行ボタンは無効のまま拡張機能の有効／無効トグルおよびパラメータ選択（例: 「対象見出しレベル」を `#〜## (H2 まで)`、「箇条書き記号」を `* (アスタリスク)`）を変更できること。
   - ページをリロードし、再度拡張機能管理パネルを開く。
   - 確認項目: 変更した有効状態およびパラメータ設定がリロード後も復元されていること（別ユーザーでログインした場合は別ユーザーの設定が適用され混線しないこと）。
2. **`MarkdownFormatter` と `TrimTrailingSpaces` の保護挙動**:
   - `#define MAX 10`・`#タグ`・リスト内インデント済みコードブロック・YAML Frontmatter（`---`）・インライン装飾付き見出し（`# **第1章**`）を含む Markdown 文書で「Markdown 書式整形」および「目次 (TOC) を生成・更新」を実行する。
   - 確認項目: `#define MAX 10`・`#タグ`・リスト内コードブロックが破壊されず、TOC が Frontmatter の直後へ挿入され、位置移動後も元の `<!-- TOC --> ... <!-- /TOC -->` の位置でインプレース更新され、プレビュー見出しへ正しくジャンプできること。
   - コードブロック内に複数空行を含む文書で「連続空行の整理」を実行した際、コードブロック内の空行が保持され、選択範囲実行時は選択末尾の空行が消えて次段落と結合しないこと。
3. **起動／SW バナー文言の分離・上書き確認**:
   - ブラウザ DevTools で `dist/web/messages.js` が配信・Service Worker プリキャッシュされていること、および `index.js` にハードコード日本語文言が残っていないことを確認する。
   - ブラウザコンソールで `globalThis.__TAMATSUZURA_BOOT_MESSAGES__ = { swUpdateNow: "Update Now" }` を設定して `import("./messages.js").then(m => console.log(m.getBootMessages().swUpdateNow))` を実行し、上書き値 `"Update Now"` が返ること（他の未指定キーは既定値にフォールバックすること）を確認する。

**再実施が必要になる変更**: `TamaTsuzura.Common.Text`、`TamaTsuzura.Extensions.{Internal,MarkdownFormatter,TrimTrailingSpaces}`、`TamaTsuzura.Client.{App,I18n,OfflineSync,View}`、`src/client/web/{index.js,messages.js}`、`scripts/build-wasm.sh` の変更時。

---

### MT-32: デプロイ・管理 CLI 運用安全性（`/api/health` DB 検証・`tamatsuzura-admin` ラッパ・`PERMISSION_PRESET="group"` / `"other"`・Warp 既定バインド・`.htaccess` スキーム保持）（M20 Phase 1）

**目的**: `GET /api/health` が SQLite 疎通・スキーマ互換性を検証すること、`deploy_assets/setup.sh` が `tamatsuzura-admin` 環境変数ラッパを生成し `PERMISSION_PRESET="group"`（最小権限のグループ共有 `750`/`770`/`660`）および `PERMISSION_PRESET="other"`（共有ホスティング向け `755`/`777`/`666`＋警告）を適切に切り替えつつ `.tamatsuzura-assets.manifest` を常に `600` に保護すること、`.htaccess` の末尾スラッシュ補正が `PUBLIC_ORIGIN` のスキームを保持すること、および `tamatsuzura-server` の既定バインドが `127.0.0.1` であることを確認する。

**前提条件**:
- `scripts/build-server.sh`、`scripts/build-client.sh`、`scripts/package-deploy.sh` が完了していること。

**手順と確認項目**:
1. **デプロイバンドル展開・`setup.sh` 検証**:
   - 一時ディレクトリへ `dist/tamatsuzura-deploy.tar.gz` を展開し、`deploy.conf` に `PERMISSION_PRESET="group"`, `USE_HTTPS=true`, `PUBLIC_ORIGIN="https://example.com"`, `PUBLIC_URL_PATH="/editor"`, `SQLITE_JOURNAL_MODE="delete"` を設定して `./setup.sh` を実行する。
   - 確認項目:
     - `<INTERNAL_DIR>/bin/tamatsuzura-admin` が環境変数ラッパ（`TAMATSUZURA_DB_PATH`・`TAMATSUZURA_DB_BUSY_TIMEOUT_MS`・`TAMATSUZURA_SQLITE_JOURNAL_MODE=delete` を export し `tamatsuzura-admin.bin` を exec）として生成され、引数なしの `<INTERNAL_DIR>/bin/tamatsuzura-admin list-users` で対象 DB を正しく参照でき、任意の作業ディレクトリから `<INTERNAL_DIR>/bin/tamatsuzura-admin backup --output ./tmp-bak.sqlite3` を実行した際にカレントディレクトリへバックアップが出力されること。
     - `PERMISSION_PRESET="group"` で権限が `<INTERNAL_DIR>` `750`、`bin/tamatsuzura-cgi` `750`、`data/` `770`、`tamatsuzura.sqlite3` `660`、`.tamatsuzura-assets.manifest` `600` となり、`chgrp` / `setfacl` 案内警告が出力されること。
     - 続けて `PERMISSION_PRESET="other"` に変更して `./setup.sh` を再実行した場合、ワールド書き込み警告が出力され、権限が `<INTERNAL_DIR>` `755`、`bin/tamatsuzura-cgi` `755`、`data/` `777`、`tamatsuzura.sqlite3` `666` となり、`.tamatsuzura-assets.manifest` は `600` のまま維持されること。
     - `<PUBLIC_DIR>/.htaccess` の末尾スラッシュ補正ルールが `RewriteRule "^$" "https://example.com/editor/" [R=301,L]` になっていること。
2. **`GET /api/health` SQLite 疎通検証**:
   - 正常な DB では `GET /api/health` が `200 OK` を返し、`chmod 000 <DB>` や `sqlite3 <DB> 'PRAGMA user_version = 99;'` で読み取り不可／不正スキーマとした場合は `500 Internal Server Error`（JSON `internal_error`）を返すこと。
3. **Warp 既定バインドホスト確認**:
   - `--host` / `TAMATSUZURA_BIND_HOST` 未指定で `tamatsuzura-server` を起動した際、`127.0.0.1`（ループバックのみ）で待ち受けること（Docker 経由の `scripts/run-server.sh` は自動的に `0.0.0.0` で待ち受けホストから到達可能であること）。

**再実施が必要になる変更**: `TamaTsuzura.Server.{App,Config,Storage,Storage.Schema}`、`deploy_assets/{setup.sh,deploy.conf.example,README.md,templates/*}`、`scripts/{package-deploy.sh,run-server.sh}` の変更時。

---

### MT-33: 管理 CLI 対話 `--password-stdin` のエコー抑止と `unlock-ip` 運用（M20 Phase 2）

**目的**: `tamatsuzura-admin` の `--password-stdin` を対話端末（TTY）から直接実行した際にパスワードプロンプトが表示され入力文字がエコーバックされず Enter 1 回で完了すること（およびパイプ入力互換が維持されること）、および `unlock-ip --ip <addr>` で IP ロックを解除できることを確認する。

**前提条件**:
- `tamatsuzura-admin` バイナリがビルド済みであること。

**手順と確認項目**:
1. **対話 TTY での `--password-stdin`**:
   - 端末から `tamatsuzura-admin --db-path ./tmp-mt33.sqlite3 create-user --username ttyuser --password-stdin` を実行する。
   - 確認項目: 標準エラーへ `Password: ` プロンプトが表示され、パスワード入力中に画面へ文字がエコーバックされず、Enter 1 回でユーザーが作成され、終了後に端末エコーが正常に復元されていること。
2. **パイプ入力での `--password-stdin` と `unlock-ip`**:
   - `printf '%s\n' 'NewPass12345!' | tamatsuzura-admin --db-path ./tmp-mt33.sqlite3 reset-password --username ttyuser --password-stdin` がプロンプトを出さずに成功すること。
   - `tamatsuzura-admin --db-path ./tmp-mt33.sqlite3 unlock-ip --ip 203.0.113.10` が正常終了し、解除件数を表示すること（対象 IP のロックが無い場合は `cleared 0 rate-limit record(s)`）。
   - 検証完了後、一時ファイル `./tmp-mt33.sqlite3*` を削除する。

**再実施が必要になる変更**: `src/server/app/AdminMain.hs`、`TamaTsuzura.Server.Admin`、`TamaTsuzura.Server.Storage.Auth` の変更時。

---

### MT-34: 未同期ローカル文書削除の明示・マルチタブ論理削除の競合保護（M21 Phase 1）

**目的**: 未同期 `local-*` 文書の削除操作が「ゴミ箱へ移動」と誤認されず復元不可のローカル削除として明示されること、および他タブでのゴミ箱移動（論理削除）時に未解決の競合退避データとオフラインゴミ箱キャッシュが誤消去されないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **未同期ローカル文書の削除表示と確認モーダル**:
   - ブラウザ DevTools の Network タブで Offline に切り替え、「新規作成」で未同期ローカル文書（`local-*`）を作成する。
   - 確認項目: ツールバーの削除ボタン（モバイル幅 `< 900px` ではツールバーの **その他** メニュー内）が **ゴミ箱へ** ではなく **ローカル削除** と表示されること。
   - **ローカル削除** をクリックする（モバイル幅では **その他** メニューが自動的に閉じること）。
   - 確認項目: 確認モーダルの見出しが「未同期のローカル文書を削除しますか？」、本文にゴミ箱へ移動せずこの端末から完全に削除され取り消せない旨が表示され、確定ボタンが **ローカルから完全削除** になっていること。
   - 確定ボタンを押すとローカル文書が一覧・エディタから削除され、「未同期のローカル文書を削除しました。」が表示されること。
2. **マルチタブ論理削除時の競合・ゴミ箱キャッシュ保護**:
   - オンライン状態で同一アカウントのタブ A・タブ B を開き、同一文書を開く。タブ A をオフラインにして編集・保存し、タブ B で同一文書を別内容へ更新・保存したあと、タブ A をオンラインへ戻して 409 競合退避バナー (`syncConflicts`) を発生させる。
   - タブ B でその文書を **ゴミ箱へ** 移動（論理削除）する。
   - 確認項目: タブ A 側で該当文書の競合退避バナー／退避データが消失しないこと、およびタブ A をオフラインへ切り替えて **ゴミ箱** タブを開いた際に該当文書キャッシュが表示されること。
   - 続けてオンライン状態でタブ B の **ゴミ箱** タブから **完全削除** を実行すると、タブ A 側の競合退避データおよびオフラインキャッシュが整合的に消去されること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,I18n,OfflineSync,View}` の変更時。

---

### MT-35: 画面回転時のモバイルキーボード検知・一覧フィルタ（タグ／並び順・フォルダツリー）・拡張カーソル/UTF-16 維持（M21 Phase 2 / M61 統合）

**目的**: モバイル実機またはレスポンシブモードでフォーカス中の画面回転を行っても `data-keyboard-open` が誤解除されないこと、一覧フィルタ（タグ・並び順の 2 セレクトおよびフォルダ階層ツリー。M61 でフォルダセレクトをツリーへ一本化）が長い名前を含んでも横はみ出しせず収まること、および絵文字を含む文書や無変更拡張実行時にカーソル位置・選択範囲が破綻しないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **モバイル画面回転時のソフトキーボード検知**:
   - スマートフォン実機（または DevTools のデバイスエミュレーションで幅 `< 900px`）で文書を開き、エディタにフォーカスしてソフトキーボードを展開する（`:root[data-keyboard-open="true"]` が付与されること）。
   - キーボードを開いたまま端末を縦↔横へ回転させる。
   - 確認項目: 回転後も縮小高さがベースラインへ誤記録されず、キーボード展開中は `data-keyboard-open="true"` が維持されて編集領域が潰れないこと。キーボードを閉じると `data-keyboard-open` が外れて通常レイアウトへ復帰すること。
2. **一覧フィルタ（タグ／並び順 2 セレクトとフォルダ階層ツリー）のレイアウト**:
   - 長いフォルダ名・タグ名を作成した状態で、モバイル幅（例: 360px）および PC 幅で検索行右端の **絞込 ▸** を押して文書一覧のフィルタ欄を展開し確認する。
   - 確認項目: タグ・並び順の 2 セレクトが 1 行に均等に収まり、フォルダ階層ツリーを含めて横スクロールやはみ出しを起こさないこと。
3. **拡張コマンドの無変更時カーソル維持と絵文字 UTF-16 選択範囲**:
   - 絵文字（例: `🎉🎉`）を含む複数行 Markdown 文書を開き、2 行目末尾にカーソルを置いた状態で **行末空白の除去** を実行する（末尾空白がない状態）。
   - 確認項目: ステータスバーのカーソル表示が `1:1` へリセットされず、元の行・列および選択位置が維持されること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,EditorBridge}`、`src/client/web/{browser-bridge.js,editor-entry.js,styles.css}` の変更時。

---

### MT-36: Markdown 未閉じコメント保護・loose/複数段落リスト描画・引用内見出し含む TOC リンク一致（M21 Phase 3）

**目的**: 執筆途中の未閉じ `<!--` HTML コメントでプレビュー後半が消失しないこと、空行区切りリスト（loose list）および複数段落リスト項目が単一リストとして正しく描画されること、および特殊インライン記法・引用内見出し (`> # Title`) を含む文書で TOC 拡張のアンカーリンクがプレビューの見出し `id` へ正確にジャンプすることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。

**手順と確認項目**:
1. **未閉じ `<!--` コメントと loose / 複数段落リスト**:
   - Markdown 文書に以下を入力し、プレビュー（または分割表示）を確認する:
     - `<!-- 未閉じコメント` の後に `# 後半見出し` と段落を記述 → 後半見出しと段落が消失せず表示されること。`-->` で閉じるとコメントブロックが非表示になること。
     - `1. 一番目`、空行、`2. 二番目` および `- 段落1`、空行、`  段落2`、空行、`- 次項目` を記述 → 単一の `<ol>` / `<ul>` として連番・箇条書きが維持され、`段落2` が 1 項目目の子段落としてインデント描画されること。
2. **引用内見出しおよび複雑インライン見出しの TOC ジャンプ**:
   - `> # Title`、`# Title`、`# [foo](bar baz)`、`# ***unclosed` を含む文書で拡張機能 **目次 (TOC) を生成・更新** を実行し、プレビュー上の TOC リンクをクリックする。
   - 確認項目: 引用内 `> # Title` は `#tt-md-h-title`、直後の `# Title` は `#tt-md-h-title-1` へそれぞれ正確にジャンプし、無効リンク先や未閉じ強調を含む見出しでも TOC リンクとプレビュー見出し `id` が一致すること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Text`、`TamaTsuzura.Client.Markdown`、`TamaTsuzura.Extensions.MarkdownFormatter` の変更時。

---

### MT-37: ルビ・傍点プレビュー、同梱拡張 (`ruby-tools`)、モバイル補助バー入力支援、および形式変換エクスポート（M24）

**目的**: 青空文庫系・半角パイプ・漢字省略・Markdown 拡張 `{親|ルビ}` およびカクヨム形式傍点 `《《強調》》` がライト／ダークモードおよびモバイル幅で崩れず描画されること、モバイル補助バーの `ルビ` / `傍点` ボタンがソフトキーボードを閉じずに適切なカーソル位置へ挿入すること、同梱拡張 `ruby-tools` で記法統一・除去ができること、および形式変換エクスポート（スタンドアロン HTML・小説家になろう／カクヨム／青空文庫／傍点非対応テキスト）が意図通りに出力されることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること。
- モバイル実機またはブラウザ開発者ツールのモバイル幅（例: 390×844）でも確認可能であること。

**手順と確認項目**:
1. **ルビ・傍点プレビューとダークモード・TOC 整合**:
   - Markdown 文書に `# 第一章 ｜序曲《プロローグ》 《《開始》》`、空行、`｜親文字《ルビ》 |半角《はんかく》 漢字《かんじ》 {東京|とうきょう} 《《強調》》`、空行、`` `｜保護《ほご》 {保護|ほご} 《《保護》》` `` を入力し、プレビュー（ライトモード・ダークモード双方およびモバイル幅）を確認する。
   - 確認項目: 4 種のルビがいずれも親文字の上に小さくルビ表示され、傍点に黒丸（`text-emphasis`）が付き、インラインコード内は記号のまま表示されること。また **目次 (TOC) を生成・更新** 実行後、目次リンクから `#tt-md-h-第一章-序曲-開始` へジャンプできること。
2. **モバイル補助バーからの `ルビ` / `傍点` 挿入**:
   - エディタでテキストを選択しない状態で補助バーの **ルビ** をタップ → `｜《》` が挿入され、カーソルが `｜` と `《` の間（親文字位置）に置かれ、ソフトキーボードが閉じないこと。
   - `漢字` を選択した状態で **ルビ** をタップ → `｜漢字《》` に変換され、カーソルが `《` と `》` の間（読み入力位置）に置かれること。
   - テキストを選択（または未選択）して **傍点** をタップ → `《《...》》` が挿入され、ソフトキーボードが閉じないこと。
3. **同梱拡張 `ruby-tools`（ルビ・傍点変換）**:
   - 拡張機能パネル（またはコマンドパレット）から **ルビ・傍点記法を統一** を各種パラメータ（青空標準／青空明示／半角パイプ／Markdown 拡張、傍点変換モード）で実行し、選択範囲のみ・コードブロック保護を含め期待通りに統一されること。
   - **ルビを一括除去** を実行し、傍点維持／傍点も除去の両モードが期待通りに動作すること。
4. **形式変換エクスポート（HTML・小説投稿サイト・傍点有無対応）**:
   - ツールバー（狭幅時は「その他」メニュー）から **形式変換出力** をクリックし、モーダルが開くこと（背景クリック・キャンセル・`Escape` で閉じられること）。各出力形式について **変換してダウンロード** および **変換結果をコピー** の双方で出力できること。
   - **スタンドアロン HTML (.html)** を選択し、HTML 傍点表現（CSS 傍点 / 1 文字ルビ / 傍点なし）を切り替えてダウンロードした `.html` ファイルをオフライン状態のブラウザで単体表示し、ルビ・傍点・TOC ジャンプ・ダークモードが外部リソースなしで正しく描画されること。
   - **小説家になろう向け / カクヨム向け / 青空文庫向け / 汎用テキスト（傍点非対応）** のそれぞれについて、傍点の出力方法切替および「Markdown 装飾記号を除去」のオン／オフを切り替えてダウンロードし、テキストエディタで内容が期待通りであることを確認する。
   - 既存の **エクスポート** ボタンは従来通り 1 クリックで原本（`.md` / `.txt`）がダウンロードされること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Ruby`、`TamaTsuzura.Client.{Markdown,FileTransfer,View,App,I18n,EditorBridge}`、`TamaTsuzura.Extensions.RubyTools`、`src/client/web/{editor-entry.js,styles.css}` の変更時。

---

### MT-38: 文書ごとの一意 URL（ディープリンク）・所有者一致検証・ブラウザ戻る／進む・サブディレクトリ CGI 配信（M25）

**目的**: 文書作成・選択時にブラウザ上の URL が `<base>/documents/<docId>` へ更新されること、その URL への直接アクセス（リロード・未ログイン後のログイン遷移・オフライン起動を含む）で所有者一致の検証を経て最初から対象文書が開かれること、別ユーザーや不存在／不正 URL では拒否されてルート URL へ戻ること、ブラウザの戻る／進む（未保存変更保護含む）および Markdown 見出し TOC リンク・サブディレクトリ CGI 配置が破綻なく動作することを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動していること（Warp ルート配置、および Apache CGI サブディレクトリ配置 `setup.sh` 展開環境の双方で確認可能。自動 E2E は `scripts/test-live-api.py` および `scripts/test-live-e2e.sh` の `05-document-url-and-history.spec.mjs` でも検証可能）。

**手順と確認項目**:
1. **文書ごとの URL 同期とブラウザ戻る／進む**:
   - ログイン後、文書 A・文書 B を順に **新規作成**・タイトル入力・**保存** する。
   - 確認項目: それぞれの文書を開いたタイミングでブラウザのアドレスバーが `<base>/documents/<docA>`・`<base>/documents/<docB>` へ変化すること。
   - ブラウザの **戻る** ボタンを押し、続けて **進む** ボタンを押す。
   - 確認項目: アドレスバーの URL とエディタ上の表示文書が文書 A ⇔ 文書 B で連動して切り替わること。
2. **未保存変更がある状態でのブラウザ戻る／進むと TOC アンカー非衝突**:
   - 文書 B のタイトルまたは本文を編集（未保存状態）し、ブラウザの **戻る** ボタンを押す。
   - 確認項目: 「未保存の変更があります」の確認モーダルが表示され、アドレスバーは編集中文書 B の URL (`/documents/<docB>`) のまま維持されること。**キャンセル** を押すと編集内容と URL が保持されること。
   - 続いて一覧から文書 A をクリックし（または一度文書 A を開いてから文書 B を開き直して未保存編集→**戻る** を押し）、確認モーダルで **変更を破棄して移動** を押す。
   - 確認項目: 文書 A へ遷移し、アドレスバーが `/documents/<docA>` に切り替わること。
   - 見出しと TOC リンクを含む Markdown 文書をプレビュー表示し、目次リンク（`#tt-md-h-...`）をクリックする。
   - 確認項目: 見出しへスクロール移動し、未保存確認モーダルが誤発火せず、文書パス `/documents/<docId>` が維持されること。
3. **URL 直接アクセス・未ログイン後自動オープン・所有者不一致拒否**:
   - 文書 A の URL (`<base>/documents/<docA>`) を直接開く（または F5 再読み込みする）。
   - 確認項目: 最初から文書 A を開いた状態で起動し、コンソールエラーやアセット 404 が発生しないこと。
   - 別ブラウザまたはシークレットウィンドウ（未ログイン状態）で `<base>/documents/<docA>` を直接開く。
   - 確認項目: ログイン画面が表示され、アドレスバーの `/documents/<docA>` が保持された状態で所有者アカウントでログインすると、ログイン完了直後に自動で文書 A が開くこと。
   - 別ユーザーアカウントでログインした状態で他ユーザーの `<base>/documents/<docA>` を直接開く。
   - 確認項目: エラーバナー「指定された URL の文書が見つからないか、現在のアカウントでは閲覧できません。」が表示され、対象文書の内容は一切表示されず、アドレスバーがアプリルート (`<base>/`) へ戻ること。
4. **オフライン起動・仮 ID 昇格・サブディレクトリ CGI 配信**:
   - オンライン時に文書 A を開いてキャッシュしたあと DevTools で Offline にし、`<base>/documents/<docA>` を再読み込みする。
   - 確認項目: Service Worker 経由でオフライン起動し、所有者一致のキャッシュから文書 A が開くこと（未キャッシュの文書 URL をオフラインで開いた場合はエラーバナーが表示され `<base>/` へ戻ること）。
   - オフラインで新規文書を作成（URL が `/documents/local-...` になる）し、オンラインへ復帰して同期または保存する。
   - 確認項目: サーバ ID への昇格と同時にアドレスバーの URL が `/documents/<serverId>` へ自動更新されること。
   - Apache CGI サブディレクトリ配置（`PUBLIC_URL_PATH="/editor"`）で `./setup.sh` を実行した環境において、`curl -i https://example.com/editor/documents/<docId>` が `200 OK` (`text/html`) を返し、生成された `index.html` の CSS/JS 参照が `/editor/...` を向き、`/editor/documents/missing.js` や `POST /editor/documents/<docId>` が `index.html` へフォールバックされない（`404`/`405`）ことを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Routing,Api,Ffi,App,I18n}`、`TamaTsuzura.Server.Static`、`src/client/app/Main.hs`、`src/client/web/{index.html,index.js,sw.js}`、`deploy_assets/{setup.sh,templates/htaccess.in}`、`scripts/{build-wasm.sh,test-live-api.py}`、`e2e/tests/05-document-url-and-history.spec.mjs` の変更時。

---

### MT-39: 小型画面向けコンパクトレイアウト設定・上部メニュー 1 行圧縮・Markdown 補助バー折りたたみ（M26）

**目的**: 画面の小さいスマートフォン（幅 320〜390px・高さ 568〜740px 程度）において既定の **自動** レイアウト設定で上部メニューがコンパクト表示となり、アプリヘッダーとエディタツールバーが折り返さず各 1 行に収まること、表示設定から **自動／標準／コンパクト** の 3 択を切り替えられてリロード後も維持されること、Markdown 入力補助バーを折りたたんでさらに執筆領域を広げられること、および PC 広幅での従来レイアウト・手動コンパクト時の 2 ペイン表示が破綻しないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること（自動 E2E は `scripts/test-live-e2e.sh` の `06-compact-layout-and-helper-bar.spec.mjs` でも検証可能）。

**手順と確認項目**:
1. **小型スマートフォン幅（360×640px・320×568px）での既定「自動」コンパクト表示**:
   - スマートフォン実機またはブラウザ DevTools のモバイルエミュレーション（タッチ有効、幅 360×640px）で Markdown 文書を開く。
   - 確認項目: アプリヘッダーが 1 行に収まり、オンライン接続表示が緑ドット、**新規作成** が `＋`、**メニュー** が `≡` として折り返し・横はみ出しなく表示されること。
   - 確認項目: エディタツールバーが 1 行に収まり、**一覧へ** (`←`)・**保存**＋状態ドット（保存済み: 緑 / 未保存: 橙）・モード切替（`編集` / `閲覧`）・**戻す** (`↶`)・**やり直す** (`↷`)・補助バー開閉 (`¶`)・**その他** (`⋯`) が折り返し・横はみ出しなく表示されること。
   - 確認項目: 幅を `320×568px` へ縮小してもヘッダー・ツールバーが折り返さず 1 行に収まり、`≡` や `⋯` のドロップダウンメニューが画面内に正しく展開・操作できること。
2. **レイアウト密度 3 択切替と永続化・占有高さ比較**:
   - ヘッダの `≡` → **表示** を開き、**レイアウト**（**自動** / **標準** / **コンパクト**）が横はみ出しなく表示されることを確認し、**標準** を選択して表示設定バーを閉じる。
   - 確認項目: ボタンがフルラベル＋高さ 44px 以上の標準表示へ切り替わり、ブラウザを再読み込みしても **標準** 設定が維持されること。
   - 再び **自動**（または **コンパクト**）へ切り替え、上部メニュー合計高さが標準時より大幅に削減されることを確認する。
3. **Markdown 入力補助バーの折りたたみ・フォーカス維持・永続化**:
   - エディタ本文をタップしてフォーカス（ソフトキーボード展開）した状態で、ツールバーの `¶`（標準時は **補助**）ボタンをタップする。
   - 確認項目: ソフトキーボードが閉じないまま Markdown 入力補助バーが非表示（高さ 0）になり、執筆領域が広がること。
   - ページを再読み込みしても折りたたみ状態が維持され、再度 `¶` をタップすると即座に補助バーが再展開されること（**標準** モードへ切り替えた場合も同じボタンから再展開できること）。
4. **エッジケース（ソフトキーボード展開・異常バッジ・ゴミ箱文書・PC 広幅手動コンパクト）**:
   - モバイル実機またはソフトキーボード展開相当状態（`:root[data-keyboard-open="true"]`）で、ツールバーとタイトル欄のコンパクト余白が維持され本文入力領域が潰れないことを確認する。
   - オフライン状態や未同期変更がある状態で、ヘッダにオフライン／未同期バッジと **今すぐ同期** が表示されても右端の `＋`・`≡` ボタンが画面外へ押し出されないことを確認する。
   - ゴミ箱内の文書を開き、閲覧専用ドット・**復元**・**削除** が 1 行に収まり、不要な Undo/Redo・補助バーが表示されないことを確認する。
   - PC 広幅（例: 1280×800px）へ切り替え、**自動** 時は従来の 2 ペイン・標準ボタンサイズで表示され、手動で **コンパクト** を選択すると 2 ペイン（サイドバー表示・**分割** タブ表示・**一覧へ** 非表示）を維持したままヘッダー・ツールバー・タイトル・補助バーが省スペース化されることを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{OfflineSync,App,View,I18n}`、`src/client/web/{browser-bridge.js,styles.css}`、`e2e/tests/06-compact-layout-and-helper-bar.spec.mjs` の変更時。

---

### MT-40: エディタ下段（ステータスバー・拡張クイックバー）のコンパクト表示・折りたたみ・1 行横スクロール展開（M27）

**目的**: 画面の小さいスマートフォン（幅 320〜390px・高さ 568〜740px 程度）において、エディタ下段のステータスバー内拡張クイックバー（`.tt-statusbar` / `.tt-ext-bar`）が既定の **自動** レイアウト設定で 1 行に折りたたまれ執筆領域を確保できること、トグルボタンのタップで折り返さない 1 行横スクロールの小型拡張ボタン列へ展開してコマンドを実行できること、開閉状態がリロード後も永続化されること、**標準** モード切替時（未操作の自動状態）は 44px タッチターゲット付きの展開表示へ戻ること、および PC 広幅での従来表示・手動コンパクト時の整合が保たれることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること（自動 E2E は `scripts/test-live-e2e.sh` の `07-compact-bottom-extension-bar.spec.mjs` でも検証可能）。

**手順と確認項目**:
1. **小型スマートフォン幅（360×640px・320×568px）での既定「自動」1 行折りたたみ**:
   - スマートフォン実機またはブラウザ DevTools のモバイルエミュレーション（タッチ有効、幅 360×640px）で Markdown 文書を開く。
   - 確認項目: 画面下部の `.tt-statusbar` が折り返さず 1 行（高さ約 32px）に収まり、左側にリビジョン・行数・文字数・カーソル座標（コンパクト時は `カーソル` 接頭辞を視覚的に省き `1:1` 表示）、右端に小型の `拡張 ▸` トグルボタンが表示され、クイックコマンドボタン群は折りたたまれていること。
   - 幅を `320×568px` へ縮小して本文を編集し `ドラフト退避済み` バッジを表示させる。
   - 確認項目: ステータスバーが 2 行に折り返されず、右端の `拡張 ▸` トグルボタンが画面外へ押し出されずにタップ可能であること（メトリクス側は横スクロールで吸収されること）。
2. **「標準」モード切替時の自動展開・44px 維持と占有高さ比較**:
   - 幅 `360×640px` でトグルを操作していない（`ExtQuickBarAuto` の）状態のまま、表示設定から **レイアウト** を **標準** へ切り替える。
   - 確認項目: 拡張クイックバーが自動で展開され、トグルおよび各拡張コマンドボタンが高さ 44px 以上の標準タッチターゲットで表示されること。再び **自動** へ戻すと 1 行折りたたみへ復帰し、下段ステータスバーの占有高さが標準時より大幅に削減されること。
3. **トグル展開（1 行横スクロール）・コマンド実行・リロード永続化・フォーカス維持**:
   - `360×640px` の **自動**（または **コンパクト**）状態で `拡張 ▸` をタップする。
   - 確認項目: トグルが `拡張 ▾` に変わり、左端にピン留めされたトグルの右側に、小型ボタン（高さ 26〜30px 程度）の拡張コマンド群が折り返さず 1 行横スクロールで展開されること。
   - 展開されたバーから **行末空白の除去**（または **Markdown 書式整形**）をタップして正常に本文変換されることを確認する。
   - ブラウザを再読み込みして展開状態が維持されることを確認し、続いて `拡張 ▾` で折りたたんで再読み込みした際に折りたたみ状態が維持されることを確認する。
   - エディタ編集中（PC またはハードウェアキーボード環境等）に `拡張 ▸` / `拡張 ▾` をクリック・タップしてもエディタフォーカスが外れないこと（`data-keep-editor-focus="true"`）、およびソフトキーボード展開時（`:root[data-keyboard-open="true"]`）は従来どおり `.tt-statusbar` 全体が非表示になり、キーボードを閉じると元の開閉状態へ復帰することを確認する。
4. **エッジケース（表示可能コマンド 0 件・ゴミ箱閲覧専用・PC 広幅）**:
   - すべての拡張機能を無効化した場合（またはプレーンテキスト文書で Markdown 専用拡張のみ有効な場合）は、`拡張` トグルおよび `.tt-ext-bar` が表示されずメトリクスのみの 1 行になることを確認する。
   - ゴミ箱内の文書を開いた状態で展開した場合、トグルボタン自体は開閉可能で、各拡張コマンドボタンは無効化（`disabled`）されていることを確認する。
   - PC 広幅（例: 1280×800px）へ切り替え、**自動** 時は既定で `拡張機能 ▾` と各コマンドボタンが従来の横並びで展開表示され、手動 **コンパクト** 時も展開を維持しつつ高さ・余白がスリム化され、トグルで開閉できることを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{OfflineSync,App,View,I18n}`、`src/client/web/{browser-bridge.js,styles.css}`、`e2e/tests/07-compact-bottom-extension-bar.spec.mjs` の変更時。

---

### MT-41: スマートフォン片手操作向けボトム操作バー・キーボード展開時 1 行アクセサリバー（M28）

**目的**: 狭幅スマートフォン（幅 320〜390px 程度）において表示設定の **操作バー**（**上部（標準）**／**下部（右手）**／**下部（左手）**）を切り替え・リロード永続化でき、下部モード選択時は通常時に画面最下段の固定ドック（左右ミラー配置・上向きオーバーフローメニュー・`上部`↔`下部` 切替時の Undo 履歴維持）、本文フォーカス＋ソフトキーボード展開時にキーボード直上へ追従する **1 行キーボードアクセサリバー** として破綻なく動作すること、非本文入力欄フォーカス時に誤発動しないこと、および PC 広幅での従来レイアウト・表示設定非表示が維持されることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みであること（自動 E2E は `scripts/test-live-e2e.sh` の `08-one-handed-bottom-toolbar.spec.mjs` でも検証可能。実機ソフトキーボードの追従感・変換候補バー近傍の誤タップ耐性・iOS `safe-area-inset-bottom` は Android Chrome / iOS Safari 実機で確認する）。

**手順と確認項目**:
1. **既定「上部（標準）」維持と「下部（右手）」切替・Undo 履歴保持・上向きメニュー展開**:
   - スマートフォン実機（またはタッチ有効 360×640px）で Markdown 文書を開き、既定でエディタツールバーが画面上部にあることを確認する。
   - 本文へ文字列を追記（保存せず未保存状態＋Undo 履歴あり）した後、ヘッダ `≡` → **表示** を開き、**操作バー** から **下・右**（`下部（右手）`）を選択して表示設定バーを閉じる。
   - 確認項目: エディタ操作バーが画面最下段の固定ドックへ移動し、左側から `←`・`⋯`・`編集/閲覧`、右側（右手親指ゾーン）へ `¶`・`↶`・`↷`・状態ドット・`保存`（最右端）の順に配置されること。また本文を縦スクロールしても最下段ドックが流れないこと。
   - 確認項目: 切替直後も直前の追記内容および **戻す** (`↶`) / **やり直す** (`↷`) の履歴が維持されており、`↶` で追記が元に戻り `↷` で復帰すること。
   - `⋯`（その他）ボタンをタップし、オーバーフローメニューがツールバーの **上向き**（左寄せ、左右端・上端から見切れない位置）に展開され、項目（**検索** 等）をタップできること、背景タップで閉じることを確認する。
2. **「下部（左手）」ミラー配置と上向きメニュー右アンカー**:
   - 表示設定から **操作バー** を **下・左**（`下部（左手）`）へ切り替える。
   - 確認項目: 左端（左手親指ゾーン）に `保存`・状態ドット・`↶`・`↷`（左=`↶`／右=`↷` の直感順維持）・`¶`、右側へ `編集/閲覧`・`⋯`・`←`（最右端）のミラー配置となること。
   - `⋯` をタップし、上向きメニューが右側寄せで画面内に収まることを確認する。
3. **実機ソフトキーボード展開時の 1 行アクセサリバー追従・フォーカス維持・変換候補バー誤タップ確認**:
   - Android Chrome および iOS Safari 実機で、`下部（右手）`（および `下部（左手）`）を選択した状態で本文をタップしてソフトキーボードを展開する。
   - 確認項目: アプリヘッダーとステータスバーが非表示となり、画面最下端（ソフトキーボード直上）へ **1 行キーボードアクセサリバー** が固定追従すること（左手は左に `[保存][●][↶][↷]`＋右に横スクロール MD 補助、右手は左に横スクロール MD 補助＋右に `[↶][↷][●][保存]`、`←`/`⋯`/`編集・閲覧` は一時非表示、下部ホームインジケータ用の不要な隙間が生じないこと）。
   - 確認項目: 横スクロール MD 補助ボタン（例: **太字** / **ルビ**）・`↶`・`↷`・`保存` をタップしてもソフトキーボードが閉じず執筆を継続でき、OS の変換候補バー近傍でも意図しない誤タップが起きにくい視認性・区切り線となっていること。
   - キーボードを閉じて通常表示へ戻した状態で `¶` をタップして Markdown 補助バーを折りたたみ、再び本文をタップしてソフトキーボードを展開する。
   - 確認項目: 1 行バー内に MD 補助ボタン群は表示されず、再展開用の `¶` トグルが残ること。`¶` をタップするとキーボードを閉じずに MD 補助ボタン群がその場で展開されること。
4. **非本文入力欄フォーカス・標準 44px×320px・リロード永続化・ゴミ箱／PC 広幅整合**:
   - タイトル入力欄（または検索欄・メタデータ欄）をタップしてソフトキーボードを展開する。
   - 確認項目: 本文向けの 1 行アクセサリバー（MD 補助ボタン）へ切り替わらず、入力欄と干渉しないこと。
   - 画面幅 `320×568px` で表示設定の **レイアウト** を **標準** へ切り替え、本文フォーカス＋キーボード展開を行う。
   - 確認項目: `保存`・`↶`・`↷` のタッチ高さ 44px 以上を維持したまま 1 行に収まり、MD 補助横スクロール領域が確保され横はみ出しがないこと。
   - **レイアウト** を **自動** へ戻してブラウザを再読み込みし、`下部（右手）`（または `下部（左手）`）設定と下部固定ドックが維持されることを確認する。
   - ゴミ箱内文書（閲覧専用）およびプレビュー表示中・履歴／拡張パネル表示中に 1 行アクセサリバーが誤発動しないこと、また PC 広幅（1280×800px 以上）では下部設定が保存されていても従来の 2 ペイン＋上部ツールバーが維持され、表示設定バー内の **操作バー** グループが非表示であることを確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{OfflineSync,App,View,I18n}`、`src/client/web/{browser-bridge.js,editor-entry.js,styles.css}`、`e2e/tests/08-one-handed-bottom-toolbar.spec.mjs` の変更時。

---

### MT-42: 別端末保存後の同一文書再オープン最新化とオフライン即表示

**目的**: 複数端末（PC とスマートフォン等）で同一文書を開いた状態で片方から編集・保存した際、もう一方の端末で文書一覧へ戻って同じ文書を開き直す（または **再読込** ボタンを押す）だけでブラウザ全体のリロードなしに最新の保存内容が反映されること、かつオフライン時はネットワーク待機やエラーなしにローカル保持中の内容を即座に開けることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、PC ブラウザとスマートフォン（または別ブラウザプロファイル／モバイル幅エミュレーション）の 2 端末で同一アカウントにログイン済みであること。

**手順と確認項目**:
1. **オンライン時の同一文書再オープンによる最新反映**:
   - PC とスマートフォンの双方で同じ文書（例: タイトル「共有テスト」、本文「初版」）を開く。
   - PC 側でタイトルを「共有テスト（PC更新）」、本文を「PCから保存した最新内容」へ編集して **保存** する。
   - スマートフォン側でツールバーの **一覧へ** (`←`) をタップして文書一覧へ戻り、そのまま同じ文書をタップして開き直す（ページリロードは行わない）。
   - 確認項目: エディタへ即座に遷移し、本文が「PCから保存した最新内容」、タイトルが「共有テスト（PC更新）」へ自動更新されること（ステータスバーのリビジョン番号も進むこと）。
2. **アプリ内「再読込」ボタンでの選択中文書最新化**:
   - PC 側で同じ文書の本文をさらに「PCから2回目の更新」へ編集して **保存** する。
   - スマートフォン側で文書を開いたまま（未編集状態で）、ヘッダの **再読込**（狭幅時は **メニュー** / `≡` 内の **再読込**）をタップする。
   - 確認項目: ブラウザ全体のリロードなしでエディタ本文が「PCから2回目の更新」へ更新されること。
3. **オフライン時の即座なローカル表示**:
   - スマートフォン側（または DevTools の Network タブで Offline を有効にしたモバイル表示）で **一覧へ** (`←`) に戻ったあと、端末をオフラインにする。
   - 一覧から同じ文書をタップして開き直す。
   - 確認項目: 通信待機やエラーバナーなしに、直前までローカルに保持していた最新内容（「PCから2回目の更新」）が即座に開いて閲覧・編集できること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,Ffi}` の変更時。

---

### MT-43: 文書ごとのカーソル・スクロール位置の自動記憶と復元（M29）

**確認したいこと**: PC ブラウザおよびスマートフォン実機（狭幅・タッチ環境）において、文書ごとに最後にカーソルを置いていた位置とスクロール位置がブラウザの IndexedDB（ユーザー別）へ常時自動記憶され、文書切替・一覧からの再オープン・即時リロード・ディープリンク再訪・オフライン利用時に正しく復元されること、本文短縮時に末尾へ安全クランプされること、ならびに PC では自動フォーカス・スマートフォンではソフトキーボードを自動展開せず位置とスクロールのみ復元されること。

**手順**:
1. **PC ブラウザ（幅 1280px 以上の非タッチ環境）での複数文書切替・復元と自動フォーカス確認**:
   - ログイン後、長文文書を 2 件（例: 「長文A」90 行、「長文B」80 行）作成してそれぞれ **保存** する。
   - 「長文A」で 65 行目付近へカーソルを移動してその行が画面内に見える状態までスクロールし、続いて一覧から「長文B」を開いて 45 行目付近へカーソルを移動・スクロールする。
   - 一覧から「長文A」を再度クリックする。
   - 確認項目: ステータスバーのカーソル表示が 65 行目付近へ復元され、該当行が画面内に表示され、エディタ本文が自動フォーカス状態（そのままキーボード入力で続きを書ける状態）になること。
   - 続いて「長文B」を再度クリックする。
   - 確認項目: 「長文B」でも 45 行目付近のカーソル位置・スクロール位置・自動フォーカスが独立して復元されること。
2. **デバウンス窓内の即時リロードおよびディープリンク再訪確認**:
   - 「長文A」で 78 行目付近へカーソルを移動した直後（0.1 秒以内）にブラウザを再読み込み（`F5` / `Cmd+R`）する。
   - 確認項目: URL（`/documents/<idA>`）のまま「長文A」が開き、直前に移動した 78 行目付近のカーソル位置とスクロール位置が取りこぼしなく復元されること。
3. **本文短縮時の安全クランプ確認**:
   - 別端末または別タブから「長文A」の本文を短いテキスト（例: `短文😀終了`）へ書き換えて保存したあと、元タブで「長文A」を開き直す（または再読み込みする）。
   - 確認項目: エラーや文字化け・コンソールエラーを出さず、カーソルが短縮後の本文末尾へ安全にクランプされること。
4. **スマートフォン実機（Android Chrome / iOS Safari 等の狭幅・タッチ環境）での非自動フォーカス確認**:
   - スマートフォンで同一アカウントへログインし、「長文B」を開いて 50 行目付近をタップしてカーソルを置き、キーボードを閉じて 0.5 秒以上待つ。
   - ツールバーの **一覧へ**（`←`）をタップして一覧へ戻り（または `/documents/<idB>` を再読み込みし）、「長文B」を再度開く。
   - 確認項目: 50 行目付近のカーソル位置とスクロール位置が復元される一方、**ソフトキーボードが勝手にポップアップしない**こと。続いてエディタ本文をタップすると、復元された 50 行目付近から直ちに編集を再開できること。
5. **オフライン利用および別アカウント分離確認**:
   - ネットワークをオフラインにした状態で「長文B」のカーソルを別行へ移動し、別文書へ切り替えて戻った際に移動先が復元されること。
   - オンライン復帰後にログアウトし、別アカウントで同一ブラウザからログインした際、前アカウントのカーソル位置が一切参照・漏洩しないこと。

**再実施が必要になる変更**: `TamaTsuzura.Client.{OfflineSync,EditorBridge,App}`・`src/client/web/{browser-bridge.js,editor-entry.js}`・`e2e/tests/09-cursor-scroll-restoration.spec.mjs` の変更時。

---

### MT-44: エディタ・Markdown 装飾の標準キーボードショートカットと狭幅キーボード対応（M30）

**確認したいこと**: PC 広幅ブラウザおよび狭い画面幅（小型ウィンドウ・外付けキーボード接続タブレット／スマートフォン等）の双方で、Google ドキュメント準拠の標準キーボードショートカット（保存・Undo／Redo・インライン装飾・見出し 0〜6・リスト 3 種・引用・字下げ／字上げ・ルビ／傍点・プレビュー切替・コマンドパレット `Ctrl/Cmd+Shift+P`・ショートカット一覧ヘルプ `Ctrl/Cmd+/`）が OS（Windows/Linux・macOS）・JIS/US キーボード配列や日本語 IME 変換中・非編集状態・プレーンテキスト文書を適切に保護しながら動作し、既存 Markdown 補助バーボタンとも挙動が統一されていること。

**手順**:
1. **ショートカット一覧ヘルプとボタンツールチップ確認（Windows/Linux および macOS）**:
   - ログイン直後（文書未選択状態）で `Ctrl+/`（macOS は `Cmd+/`）を押す。
   - 確認項目: 「キーボードショートカット」モーダルが開き、Windows/Linux では `Ctrl+...`、macOS では `⌘...` / `⌥...` 表記が表示されること。`Escape`・背景クリック・もう一度 `Ctrl+/`（`Cmd+/`）のいずれでも閉じ、ヘッダの **ショートカット** ボタンからも開閉できること。
   - Markdown 文書を開き、保存・戻す・やり直す・太字・リンク・コマンド等のボタンへマウスカーソルを合わせる。
   - 確認項目: `title` ツールチップに OS に応じたショートカット（例: `保存 (Ctrl+S)` / `太字 (⌘B)` / `リンク (Ctrl+K)` / `コマンド (Ctrl+Shift+P)`）が表示されること。
2. **インライン装飾・見出し・リスト・引用・字下げ／字上げ・ルビ／傍点のトグル＆スマート切替**:
   - Markdown 文書で語句を選択し、`Ctrl/Cmd+B`（太字）→ `Ctrl/Cmd+I`（斜体で `***...***`）→ `Ctrl/Cmd+B`（太字のみ解除で `*...*`）→ `Ctrl/Cmd+I`（解除）を確認する。
   - `Alt+Shift+5`（Win/Linux）または `Ctrl/Cmd+Shift+X`（取り消し線）、`Ctrl/Cmd+E`（インラインコード）、`Ctrl/Cmd+K`（通常語句→`[語句](https://)` で `https://` 選択、URL 選択→`[](URL)` でラベル位置へカーソル）を確認する。
   - `Ctrl+Alt+1`〜`6`（macOS は `Cmd+Option+1`〜`6`）で見出しレベル切替・同一キー再押下解除・`Ctrl+Alt+0`（`Cmd+Option+0`）で見出し解除を確認する。
   - 複数行選択で `Ctrl/Cmd+Shift+8`（箇条書き）→ `Ctrl/Cmd+Shift+7`（連番付き `1. `, `2. `）→ `Ctrl/Cmd+Shift+9`（チェックリスト）→ 再押下解除、および `Ctrl/Cmd+Shift+.`（引用トグル）を確認する。
   - `Tab` / `Shift+Tab` および `Ctrl/Cmd+]` / `Ctrl/Cmd+[` で字下げ・字上げ、さらに `Ctrl+Alt+R`（`Cmd+Option+R`）でルビ挿入、`Ctrl+Alt+D`（`Cmd+Option+D`）で傍点トグルを確認する。
   - 確認項目: 既存 Markdown 補助バーの **太字**・**H1** 等のボタンでも同じトグル／切替挙動になり、装飾直後の `Ctrl/Cmd+Z` で直前入力ごと消えず装飾のみ 1 ステップ元に戻ること。また本文外のボタンにフォーカスがある状態で `Ctrl/Cmd+Z` / `Ctrl+Y`（`Cmd+Shift+Z`）を押してもエディタに作用し、タイトル入力欄フォーカス時はタイトル側の Undo が維持されること。
3. **保存・コマンドパレット・プレビュー切替および各種ガード確認**:
   - `Ctrl/Cmd+S` で保存、`Ctrl/Cmd+Shift+P` で拡張コマンドパレット起動を確認する（`Ctrl/Cmd+Shift+S` では誤保存しないこと）。
   - `Ctrl+Alt+P`（`Cmd+Option+P`）を連続押下し、PC 広幅では `編集 → 分割 → プレビュー → 編集` と巡回して `編集` 復帰時に自動で本文フォーカスが戻ること、プレーンテキスト文書およびゴミ箱内読み取り専用文書では装飾ショートカットが誤発火しないこと、日本語 IME 変換中はショートカットが誤発動しないことを確認する。
4. **狭幅画面（幅 360px 程度／外付けキーボード接続タブレット・スマホ等）での動作確認**:
   - ブラウザ幅を 360px 程度へ狭めてコンパクト自動適用にし、Markdown 補助バーを折りたたんだ状態で本文にフォーカスする。
   - 確認項目: `Ctrl/Cmd+B`・`Ctrl+Alt+2`・`Ctrl/Cmd+Shift+8`・`Ctrl/Cmd+]`・`Ctrl/Cmd+S`・`Ctrl/Cmd+Shift+P`・`Ctrl/Cmd+/` が画面幅を問わず動作し、`Ctrl+Alt+P`（`Cmd+Option+P`）は `編集 ⇄ プレビュー` を直接切り替えること。ショートカット一覧モーダルが 1 列で見切れなくスクロール閲覧できること。**一覧へ**（`←`）で文書一覧画面に戻った状態では、隠しエディタ向け `Ctrl+Alt+P` が誤発火しない一方、`Ctrl/Cmd+Shift+P` は認証済み任意画面から拡張コマンドパレットを起動でき `Escape` で閉じられること（M50 拡張）。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Shortcuts,EditorBridge,OfflineSync,App,View,I18n}`・`src/client/web/{markdown-edit.js,editor-entry.js,browser-bridge.js,styles.css}`・`e2e/tests/10-keyboard-shortcuts.spec.mjs` の変更時。

---

### MT-45: PC ブラウザ向けショートカットキーカスタマイズと拡張コマンド割り当て（M31）

**確認したいこと**: PC ブラウザ環境において既存「ショートカット一覧」モーダル（既定は閲覧専用ビュー）から編集モードへ切り替え、標準 30 操作のキー変更・無効化・個別／一括リセット・競合確認の上書き・禁止キー拒否・同梱 Haskell 拡張コマンドへの単一キー割り当てを行えること。変更結果がボタンツールチップ（`title`）・プレースホルダー・コマンドパレット・JS 側 $O(1)$ ディスパッチ・CodeMirror 動的ガード（旧既定キー非残留、および `Ctrl+Z` 変更／無効化時にブラウザ標準 Undo がタイトル入力欄へフォーカスを奪わないこと）・`Tab`/`Shift+Tab` 固定維持へ即座に反映され、ユーザー別 IndexedDB 永続化・マルチタブ同期・リロード復元が機能すること。さらに狭幅タッチスマートフォン環境では編集 UI が抑止されモバイル操作性を圧迫しないこと。

**手順**:
1. **閲覧ファースト表示・編集モード切替・録音中 `Escape` キャンセル・禁止キー保護**:
   - PC 広幅ブラウザ（幅 1280px 以上）でログインして Markdown 文書を開き、ヘッダの **ショートカット** ボタン（または `Ctrl+/` / `Cmd+/`）で「キーボードショートカット」モーダルを開く。
   - 確認項目: 初期表示は閲覧専用（変更・無効化・拡張セクション非表示、カスタム未設定時は一括リセット非表示）で、ヘッダ・ツールバー・表示設定バーに新規ボタンが増えていないこと。
   - モーダル内の **カスタマイズ** を押して編集モードへ切り替える。
   - **太字** 行の **変更** を押してキー録音状態（待機表示）にし、単独の `Escape` を押す。
   - 確認項目: モーダル全体は閉じず、キー録音のみキャンセルされること。
   - 再び **変更** を押し、ブラウザ予約キー（例: `Ctrl+C` / `Cmd+C`）または修飾なし文字（例: `A`）を押す。
   - 確認項目: 禁止キーのエラー案内が表示され、割り当てが書き換わらないこと。
2. **標準ショートカット変更・旧既定キー非残留・`Tab` 固定維持**:
   - **太字** を `Ctrl+Shift+B`（macOS は `Cmd+Shift+B`）、**元に戻す** を `Ctrl+U`（または任意の空きキー）へ変更し、**字下げ (インデント増)** の補助キー（`Mod+]`）を **無効化** する（`Tab` は固定バッジ表示で維持されること）。
   - モーダルを閉じ、ツールバー／補助バーの `title` ツールチップが `太字 (Ctrl+Shift+B)` / `戻す (Ctrl+U)` へ動的更新されていることを確認する。
   - 本文で語句を選択して旧 `Ctrl+B` を押しても太字にならず、新 `Ctrl+Shift+B` で太字化されること。続いて旧 `Ctrl+Z` を押しても本文が元に戻らず・タイトル入力欄へフォーカスも奪われず、新 `Ctrl+U` で太字化が 1 ステップ元に戻ること。
   - 行頭で無効化した `Ctrl+]` を押しても字下げされず、固定維持された `Tab` / `Shift+Tab` で字下げ・字上げできること。
3. **競合確認の上書き・拡張コマンド割り当て・`Mod+/` 無効化からの復帰**:
   - 再び編集モードを開き、**斜体** に現在 **太字** へ割り当て済みの `Ctrl+Shift+B` を入力する。
   - 確認項目: 競合確認バナー（重複先操作名＋「上書きして適用」「キャンセル」）が表示され、**上書きして適用** を選ぶと **斜体** へ移り、競合元の **太字** が無効状態へ整理され、**太字** ボタンの `title` ツールチップに空括弧 `()` が出ず `太字` のみ表示されること。
   - 同梱拡張セクションの **ルビを一括除去** (`ruby-tools/strip-ruby`) に `Ctrl+Shift+R` を割り当て、さらに **ショートカット一覧を表示** (`Mod+/`) を **無効化** してモーダルを閉じる。
   - 確認項目: `Ctrl+/` を押してもモーダルが開かず CodeMirror のコメントトグルも誤発火しないこと、および本文が空の状態でエディタプレースホルダーから無効化した `Mod+/` の案内が自動的に省略されること（全対象キー無効化時は基本入力案内のみにフォールバック）。コマンドパレット（`Ctrl+Shift+P`）に `Ctrl+Shift+R` バッジが表示されること。`｜漢字《かんじ》` を入力した本文で `Ctrl+Shift+R` を押すと `漢字` へ変換されること。
4. **リロード永続化・マルチタブ同期・一括リセット・モバイル狭幅タッチ保護**:
   - ブラウザを再読み込み（`F5` / `Cmd+R`）してもカスタム割り当てとツールチップ表記が維持され、同一アカウントの別タブを開いて片方で変更した内容がもう一方のタブへ同期されること（別アカウントへログインした際は設定が漏洩しないこと）。
   - 無効化した `Mod+/` の代替導線であるヘッダの **ショートカット** ボタンからモーダルを開き、**すべて既定に戻す** を押すと全割り当て・ツールチップ・`Ctrl+/`・`Ctrl+B` が既定へ復帰すること。
   - スマートフォン実機または DevTools モバイルエミュレーション（幅 360×640px・タッチ有効）でヘッダメニュー → **ショートカット** を開いた際、**カスタマイズ** ボタン・編集操作列・一括リセット・拡張割り当てセクションが表示されず閲覧専用として見やすく表示されること。
   - macOS 実機および JIS 配列実機で、日本語 IME 変換中の入力保護・`⌘`/`⌥` 表記・`Option+Shift` 禁止ルール・`Cmd+[` / `Cmd+]` 入力を確認する。

**再実施が必要になる変更**: `TamaTsuzura.Client.{Shortcuts,EditorBridge,OfflineSync,App,View,I18n}`・`src/client/web/{shortcut-keymap.js,editor-entry.js,browser-bridge.js,styles.css}`・`e2e/tests/11-custom-shortcuts.spec.mjs` の変更時。

---

### MT-46: サーバ・Apache CGI デプロイ・管理 CLI・Docker ビルドセキュリティ強化（M32）

**確認したいこと**: Apache CGI 本番相当環境において HTTP→HTTPS リダイレクトがループせず機能し、外部からの `api.cgi` 直接リクエスト（パーセントエンコード含む）やドットファイルが `403` で遮断される一方、内部リライト経由の `/api/*` が正常応答し、レスポンスヘッダの重複・CSP 衝突が発生しないこと。また `setup.sh` の `0700` ステージング、`package-deploy.sh` の `0600` アーカイブ保護、`tamatsuzura-admin` の `--password` 廃止と IPv6 `/64` ロック解除、および Docker 非 `root`／`127.0.0.1` 公開限定が意図通りに動作すること。

**手順**:
1. **デプロイバンドル `0600` 保護と `setup.sh` `0700` ステージング**:
   - `deploy_assets/deploy.conf` を配置した状態で `scripts/package-deploy.sh` を実行し、`stat -c '%a' dist/tamatsuzura-deploy.tar.gz` が `600` であることを確認する。
   - ターゲットホストで展開し、`TRUST_PROXY_HEADERS=true`・`TRUSTED_PROXIES="127.0.0.1,10.0.0.0/8"`・`USE_HTTPS=true`・`PUBLIC_ORIGIN="https://example.com"`・`PUBLIC_URL_PATH="/editor"` を設定して `./setup.sh` を実行する。
   - 確認項目: `PUBLIC_DIR` 内に `.new` や `.tamatsuzura-tpl.*` の一時ファイルが残らず、`PUBLIC_DIR/api.cgi` に `TAMATSUZURA_PUBLIC_ORIGIN`・`TAMATSUZURA_TRUSTED_PROXIES`・クォータ・セッション上限・IPv6 プレフィックス長が、`INTERNAL_DIR/bin/tamatsuzura-admin` に `TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS` が出力されていること。
2. **Apache CGI の HTTP→HTTPS・外部 `api.cgi` 遮断・ヘッダ分離確認**:
   - `curl -i http://example.com/editor/` を実行し、`301 Moved Permanently` で `https://example.com/editor/` へリダイレクトされリダイレクトループが発生しないことを確認する（リバースプロキシ経由の場合は `X-Forwarded-Proto: https` 時にループしないこと）。
   - `curl -i https://example.com/editor/api.cgi/api/health`、`curl -i https://example.com/editor/%61pi.cgi/api/health`、`curl -i https://example.com/editor/.htaccess` を実行し、いずれも `403 Forbidden` となることを確認する。
   - `curl -i https://example.com/editor/api/health` が `200 OK` で、`Content-Security-Policy: default-src 'none'; frame-ancestors 'none'`・`Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()`・`X-Frame-Options: DENY` がそれぞれ **1 回のみ** 出力され（重複ヘッダなし）、未認証時は `X-TamaTsuzura-User-Id` を含まないことを確認する。
   - `curl -i https://example.com/editor/` が `200 OK` で、Web アプリ向け CSP（`'wasm-unsafe-eval'`, `script-src-attr 'none'`, `frame-src 'none'`, `require-trusted-types-for 'script'`, `trusted-types tamatsuzura-sw`）および `Permissions-Policy` が付与され、ブラウザで開いた際に Trusted Types / CSP 違反が発生せず Service Worker が正常登録されることを確認する。
3. **管理 CLI の平文 `--password` 廃止と IPv6 `/64` 解除**:
   - `<INTERNAL_DIR>/bin/tamatsuzura-admin create-user --username test1 --password secret` および `--password=secret` を実行し、いずれも非ゼロ終了かつエラーメッセージへ `secret` がエコーされず `--password-stdin` 誘導メッセージが表示されることを確認する。
   - `<INTERNAL_DIR>/bin/tamatsuzura-admin unlock-ip --ip 2001:db8:abcd:1234::9` を実行し、`/64` バケット単位でエラーなく解除できることを確認する。
4. **Docker 非 `root` 実行と `127.0.0.1` ポート公開限定**:
   - `docker compose -f docker/docker-compose.yml build` が SHA-256 検証を含め正常終了し、`docker compose -f docker/docker-compose.yml run --rm -T dev id` が `uid=1000(dev)` であることを確認する。
   - `scripts/run-server.sh` を Docker モード（`USE_DOCKER=1`）で起動した際、`docker ps` 上のポート公開が `127.0.0.1:8080->8080/tcp` へ限定されていることを確認する（別ホスト公開が必要な場合のみ `DOCKER_BIND_HOST=0.0.0.0` で明示指定可能）。

**再実施が必要になる変更**: `TamaTsuzura.Server.{App,Admin,Config,Static,Storage,Auth.Middleware,Storage.Auth}`・`deploy_assets/{setup.sh,deploy.conf.example,templates/*}`・`src/client/web/index.js`・`scripts/{package-deploy.sh,run-server.sh,test-live-e2e.sh}`・`docker/{Dockerfile,docker-compose.yml}` の変更時。

---

### MT-47: IndexedDB 複合主キー移行・ログアウト／401 消去・オフライン認証期限とローカルログアウト（M33 Phase 1 / M86 更新）

**目的**: IndexedDB `DB_VERSION = 10` の複合主キー (`["ownerId", "docId"]`) および独立ストア（`cached_templates`・`user_local_state`・`doc_undo_histories`）への無損失移行（v5/v6/v7/v8/v9→v10、`cached_docs` と `cached_doc_bodies` の分離含む）、明示的ログアウト・全セッション失効・オフラインローカルログアウト後の全ストア完全消去（保留デバウンスタイマーの書き戻しなし）、401 失効時のキャッシュ消去、およびオフライン認証キャッシュ期限切れ時の自動復元拒否をブラウザ実機で確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、DevTools の Application > IndexedDB を確認できること。

**手順と確認項目**:
1. **IndexedDB `DB_VERSION = 10` 複合主キー・独立ストア構造確認**:
   - ログインして文書を閲覧・編集後、DevTools の Application > IndexedDB > `tamatsuzura` を開く。
   - 確認項目: DB バージョンが `10` であり、`drafts`・`cached_docs`・`cached_doc_bodies`・`pending_saves`・`sync_conflicts`・`doc_cursor_positions`・`doc_view_modes`・`doc_undo_histories` の主キーがいずれも `["ownerId", "docId"]`、かつ `user_ext_prefs`・`cached_templates`・`user_local_state` が `ownerId` 主キーで分離されていること。
2. **明示的ログアウト／全端末ログアウト後の平文データ全量消去と再書き戻しなし**:
   - 文書を開いて本文編集・プレビュー切替およびカーソル移動を行い、デバウンス中または保存完了直後に「ログアウト」（またはアカウント設定の「全端末からログアウト」→「本当に全端末からログアウトする」）を実行し、1 秒以上待機する。
   - 確認項目: IndexedDB の `drafts`・`cached_docs`・`cached_doc_bodies`・`pending_saves`・`sync_conflicts`・`doc_cursor_positions`・`doc_view_modes`・`doc_undo_histories`・`user_ext_prefs`・`cached_templates`・`user_local_state`・`auth_profile` に該当ユーザーのレコードが 1 件も残っていないこと。
3. **HTTP 401 セッション失効時のキャッシュ消去と未保存ドラフト保護**:
   - 文書を開いて未保存の本文変更がある状態で、別タブまたは管理 CLI 等から当該セッションを失効させ（またはセッション Cookie を削除し）、再読込・タグ取得など認証 API を発火させて HTTP 401 を受信させる。
   - 確認項目: ログイン画面へ遷移し、IndexedDB の `auth_profile` および該当ユーザーの `cached_docs`・`cached_doc_bodies`・`doc_undo_histories` が即時消去される一方、直前の未保存変更は `drafts` へ保護されていること。
4. **オフライン認証期限切れ拒否とオフラインローカルログアウト**:
   - DevTools の IndexedDB で `auth_profile` の `sessionExpiresAt`（または `cachedAt`）を過去日時へ書き換えた状態でネットワークを Offline にしリロードする。
   - 確認項目: 自動復元されずログイン画面へ遷移し、期限切れエラーが表示され、`auth_profile` と該当ユーザーの `cached_docs`・`cached_doc_bodies`・`doc_undo_histories` が消去されていること。
   - 正常なオンラインログイン後に Offline へ切り替え、ヘッダの「ログアウト」→「端末データを消去してログアウト」を実行する。
   - 確認項目: 確認モーダルにリモート失効の案内が表示され、確定後にログイン画面へ戻り、該当ユーザーの IndexedDB 全ストアが消去されていること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,DraftStorage,I18n,OfflineSync,View}`・`src/client/web/browser-bridge.js`・`e2e/tests/12-client-pwa-security.spec.mjs` の変更時。

---

### MT-48: マルチタブ認証切替検知・`X-TamaTsuzura-User-Id` 照合・SW アローリスト／スコープ厳格化・旧裸パス無ノイズ自動移行・TOC エスケープ（M33 Phase 2 / M37 更新）

**目的**: 同一ブラウザ複数タブでのログアウト／別ユーザーログイン切替が即時同期され他ユーザーの文書が IndexedDB へ混線書き込みされないこと、応答ヘッダ `X-TamaTsuzura-User-Id` 不一致やタブ復帰 (`visibilitychange`) で切替を検知できること、Service Worker が App Shell アローリスト外・クエリ付き・`/api.cgi/*`・`Cache-Control: no-store` 応答を一切キャッシュせずサブディレクトリ末尾 `/` 付きスコープ＋旧スコープ自動解除を行うこと、および見出し特殊記号からの TOC 注入・病的見出し入力のフリーズが発生しないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ユーザー A・ユーザー B の 2 アカウントが利用可能であること。

**手順と確認項目**:
1. **マルチタブ認証状態同期 (`TabAuthStateChanged`) と混線防止**:
   - タブ 1・タブ 2 の双方でユーザー A としてログインし、タブ 2 でユーザー A の文書を開いて 1 文字編集（デバウンス窓内）または閲覧状態にする。
   - タブ 1 で **ログアウト** し、そのままユーザー B としてログインしてユーザー B の文書を開く。
   - 確認項目: タブ 2 が即座にユーザー A のワークスペース・保留ローカル書き込みを破棄してログイン画面へ遷移し、エラーバナー「`別タブでログアウトまたはアカウント切替が行われたため、作業画面をリセットしました。必要に応じて再ログインしてください。`」が表示されること。DevTools の IndexedDB でユーザー A 側にユーザー B の文書が一切混入していないこと。
2. **`visibilitychange` 復帰再検証と `X-TamaTsuzura-User-Id` 応答ヘッダ照合**:
   - タブ 1（ユーザー A）をバックグラウンドにした状態で、別ウィンドウ／`curl` 等で同一セッション Cookie を別ユーザー B へ入れ替える（またはサーバ側でセッションを失効させる）。
   - タブ 1 を再度アクティブにする（`visibilitychange: visible`）。
   - 確認項目: `GET /api/auth/me` の再検証が走り、セッション失効時は 401 処理、別ユーザー切替時は即座にワークスペースリセットとアカウント切替エラー通知が行われること。また任意の認証 API 応答で `X-TamaTsuzura-User-Id` が現在ユーザーと不一致となった場合も、応答本文をキャッシュせず即座にログイン画面へ戻ること。
3. **Service Worker アローリスト・`no-store`／`api.cgi` 非キャッシュ・末尾 `/` スコープ＆旧 SW 解除**:
   - DevTools の Application > Cache Storage および Service Workers を確認する。
   - 確認項目: SW キャッシュには `APP_SHELL_ASSETS` の正規パスのみが格納され、クエリ文字列付き URL（例: `/styles.css?v=test`）、`/api/*`、`/api.cgi/*`、`Cache-Control: no-store` や `private` / `Set-Cookie` を含む応答、および隣接パス（例: サブディレクトリ `/editor/` 配置時の `/editor2/`）がキャッシュ・インターセプトされないこと。
   - サブディレクトリ配置環境（`/editor/`、既定 `SW_ALLOW_LEGACY_BARE_SCOPE=true`）で事前に旧 M18〜M32 形式の末尾 `/` なしスコープ（`/editor`）で登録された SW がある場合、ページ再読み込みで `SecurityError` デッドロックを起こさず通常の更新バナーが表示され、「今すぐ更新」後の初回起動時に偽の更新バナーや「別タブで新しいバージョンへ更新されました」案内バナーを出さずに新スコープ `/editor/` が登録され、旧 `/editor` 登録が自動的に `unregister()` されていること。さらに、移行後の次期リリースでも通常どおり更新バナーが表示されること。
4. **Markdown 見出しスラッグ計算の線形時間応答と TOC ラベルエスケープ**:
   - Markdown 文書に `# 見出し](https://evil.example)[攻撃` や未閉じ装飾 `*a *a ...` を多数含む長大見出しを入力し、プレビュー表示および拡張機能 **目次 (TOC) を生成・更新** を実行する。
   - 確認項目: 画面がフリーズせず即座に描画・TOC 生成が完了し、生成された TOC リンクが `https://evil.example` への外部リンクに化けず、`[`・`]`・`\` がエスケープされたアプリ内アンカーリンク (`#tt-md-h-...`) のみになること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Text`・`TamaTsuzura.Extensions.MarkdownFormatter`・`TamaTsuzura.Client.{Ffi,Api,OfflineSync,I18n,App}`・`src/client/web/{sw.js,index.js,browser-bridge.js}`・`deploy_assets/setup.sh`・`e2e/tests/12-client-pwa-security.spec.mjs` の変更時。

---

### MT-49: 文書一覧の文書を開くボタンのリンク化・別タブオープン・通常クリック SPA 維持（M34）

**目的**: 文書一覧（通常一覧およびゴミ箱一覧）の各文書を開く導線が `<base>/documents/<docId>` を指すリンク（`<a href="...">`）として機能し、PC の右クリック／中クリック／`Ctrl+Click`（macOS は `Cmd+Click`）やスマートフォン通常ブラウザの長押しメニューから別タブで対象文書を開けること、同時に通常クリック（またはモバイル通常タップ）での高速 SPA 遷移・未保存確認モーダル・見た目・キーボードフォーカス・ドラッグ非誤爆・PWA スタンドアロン操作性・未同期 `local-*` 文書のボタン維持および同期昇格後の自動リンク化が一貫して破綻なく動作することを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みユーザーで複数文書（通常文書 A・B、ゴミ箱文書 C）を作成できること。
- サブディレクトリ配置確認（手順 6）は `/editor/` 等のサブディレクトリデプロイ環境または疑似環境で行うこと。

**手順と確認項目**:
1. **通常左クリック（SPA 遷移・未保存確認・ドラッグ非誤爆）**:
   - 文書 B を開いてタイトルまたは本文を未保存のまま 1 文字編集する。
   - 文書一覧の文書 A を通常の左クリックで開く。
   - 確認項目: ページ全体がリロードされずに未保存確認モーダル（「未保存の変更があります」）が表示され、「キャンセル」で文書 B の未保存状態が維持されること。また文書 A 上でマウスを数ピクセル微ズレさせながらクリックしてもリンクドラッグが始まらず安定してクリックできること。
2. **PC の別タブオープン（右クリック／中クリック／`Ctrl+Click`・`Cmd+Click`）と元タブ非遷移**:
   - 文書 B に未保存変更を残したまま、文書一覧の文書 A に対して以下の 3 通りをそれぞれ試す：
     - `Ctrl+Click`（macOS は `Cmd+Click`）
     - マウス中クリック（ホイールクリック）
     - 右クリック →「新しいタブで開く」
   - 確認項目: いずれも新しいタブで `<base>/documents/<idA>` が開いて文書 A が表示され、**元タブ側では文書切替や未保存確認モーダル表示が一切起きず**、文書 B の未保存編集状態がそのまま維持されていること。
3. **見た目・キーボード操作・フォーカス表示**:
   - ライトモード・ダークモード双方で一覧を表示し、文書 A をクリック後に一覧の選択中表示および既訪問色を確認する。
   - キーボードの `Tab` キーで一覧項目へフォーカスを移動し、`Enter` キーを押す。
   - 確認項目: 下線や既訪問リンク色（紫等）が付かず現行と同等のカード表示が保たれること。フォーカスリングがカード角丸の内側にクリップなく視認できること。`Enter` キーで SPA 遷移が開き、選択中項目に `aria-current="page"` が付くこと（`Space` キーは `<a>` 標準どおり一覧スクロールとなる）。
4. **ゴミ箱一覧およびオフライン未同期 `local-*` 境界**:
   - ゴミ箱タブで文書 C の行を確認し、右クリック／中クリック／`Ctrl+Click`（`Cmd+Click`）で別タブ表示する。また兄弟の「復元」「完全削除」ボタンが正常に押せることを確認する。
   - ネットワークをオフラインへ切り替えて **新規作成** し、保存した未同期文書（`local-*` 仮 ID）の行を右クリックまたは DevTools で確認する。その後オンライン復帰して同期完了を待つ。
   - 確認項目: ゴミ箱文書 C は別タブで読み取り専用（復元バナー付き）として開き、元タブは変化しないこと。未同期 `local-*` 文書は同期前は `<button>`（リンクメニューなし）で通常行と同じ行高・見た目で表示され、オンライン同期で正規 ID へ昇格すると自動的に `<a href="...">` リンクへ切り替わること。
5. **スマートフォン（Android Chrome / iOS Safari）および PWA スタンドアロンモード**:
   - スマートフォン通常ブラウザで一覧を縦スクロール・通常タップして文書を開く。続いて文書行を長押しし、「新しいタブで開く」を選択する。
   - ホーム画面へ追加した PWA スタンドアロンモードから一覧の文書を通常タップする。
   - 確認項目: 通常タップはフルリロードなし・横はみ出しなしでエディタペインへ遷移すること。通常ブラウザの長押しメニューから対象文書を別タブで開けること。PWA スタンドアロンモードの通常タップで外部ブラウザへ飛ばずアプリ内で遷移すること。
6. **サブディレクトリ配置（例: `/editor/`）**:
   - サブディレクトリ配置環境で一覧の文書リンクを右クリック →「リンクのアドレスをコピー」または別タブで開く。
   - 確認項目: URL が `/editor/documents/<docId>` となっており、別タブで直接開いても対象文書が正常に読み込まれること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,View,Routing}`・`src/client/web/{browser-bridge.js,styles.css}`・`e2e/tests/13-document-list-links.spec.mjs` の変更時。

---

### MT-50: 整理パネルのフォルダ・タグ入力向け独自候補 UI（M35）

**目的**: エディタの「整理」パネル内フォルダ・タグ入力欄から HTML 標準 `<datalist>` 依存を撤去したアプリ独自のインライン候補チップ UI が、PC ブラウザおよびスマートフォン実機ブラウザ（iOS Safari / Android Chrome / Firefox for Android）の双方で確実に表示・絞り込み・ワンタップ選択／解除・2 個目以降のタグ補完・新規自由入力でき、ソフトキーボード展開時やコンパクト／ダークモード・ゴミ箱読み取り専用時にも破綻しないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みユーザーで複数文書に異なる既存フォルダ（例: `work/notes`, `diary/2026`）および既存タグ（例: `メモ`, `Haskell`, `アイデア`）を保存済みであること。

**手順と確認項目**:
1. **PC ブラウザでの候補表示・ワンタップ選択／解除・絞り込み・自由入力**:
   - 新規文書を作成して **整理** パネルを開く。
   - 確認項目: フォルダ欄・タグ欄の直下に既存フォルダ・既存タグの候補チップ群が表示され、ブラウザ標準 `<datalist>` ポップアップと二重表示にならないこと。ラベルクリックで対応する入力欄へフォーカスが移ること。
   - フォルダ候補 `work/notes` をクリック → 続けて `diary/2026` をクリック → もう一度 `diary/2026` をクリックする。
   - 確認項目: 1 クリック目で `work/notes` が入力されアクティブ表示（他フォルダも引き続き表示）、2 クリック目で `diary/2026` へ切替、3 クリック目で空欄（ルート未設定）へ解除されること。また `WORK` のように大文字小文字を混ぜて部分入力すると `work/notes` のみへ絞り込まれること。
   - タグ候補 `#メモ` → `#アイデア` を連続クリックし、再度 `#メモ` をクリックする。続いてタグ欄を `アイデア, has` へ編集して `#Haskell` をクリックし、末尾へ `, 新規タグ` を追記して **保存**・リロードする。
   - 確認項目: ワンタップで複数タグの追加・解除ができ、途中入力 `has` で未選択の一致候補 `#Haskell` のみに絞り込まれてクリックで `アイデア, Haskell` へ補完されること。さらに自由入力の新規タグも含めて保存・リロード後も維持されること。
2. **スマートフォン実機（iOS Safari / Android Chrome / Firefox for Android）での表示・タップ・キーボード展開耐性**:
   - スマートフォン端末で文書を開き、ツールバー **その他** メニューから **整理** パネルを開く。
   - 確認項目: 横はみ出し（横スクロール）なしで既存フォルダ・タグの候補チップが表示され、キーボードを開かなくてもワンタップでフォルダ選択／解除およびタグ複数選択／解除ができること。
   - フォルダ欄またはタグ欄をタップしてソフトキーボードを展開した状態で、部分入力による絞り込みと候補チップのタップ・パネル内縦スクロールを試す。
   - 確認項目: 候補チップがパネル外へクリップされたりタップ直前に消えたりせず、確実に選択が反映されること。
3. **ゴミ箱（読み取り専用）・候補 0 件・大量候補・コンパクト／ダークモード**:
   - ゴミ箱タブから文書を開いて **整理** パネルを開く。また通常文書で既存フォルダ・タグのいずれにも一致しない文字列（例: `zz-no-match`）を入力する（または候補が 0 件のアカウントで整理パネルを開く）。
   - 確認項目: 読み取り専用状態および候補 0 件（不一致入力含む）の状態ではフォルダ・タグ候補チップ領域自体が表示されないこと。
   - 配色テーマを **ダーク** およびレイアウト密度を **標準** / **コンパクト** へ切り替え、さらに既存フォルダ／タグを 10 件以上作成した状態で **整理** パネルを確認する。
   - 確認項目: ダークモードで選択中・未選択チップのコントラストが十分に確保され、候補が多数あっても候補領域内の縦スクロールに収まって編集領域を圧迫しないこと。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,View,I18n}`・`src/client/web/styles.css`・`e2e/tests/14-metadata-suggestions.spec.mjs` の変更時。

---

### MT-51: 正常系メッセージのフローティング・トースト表示と通知分類（M36）

**目的**: すべての `statusNotice` メッセージがレイアウトを押し出さないフローティング・トーストへ移行され、文書保存をはじめとする通常の正常系完了通知は既存の「保存済み」ステータス表示と併用しつつ自動消去（ホバー／フォーカス一時停止、タップ／`×` ボタン／`Escape` 即時クローズ対応）され、注意喚起・次アクション案内系の通知は自動消去しないスティッキートーストとして確実に視認・手動クローズでき、モバイル狭幅・ボトム操作バー・ソフトキーボード展開時および既存バナー・`Escape` 優先順位と干渉しないことを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、ログイン済みユーザーで文書を編集・保存できること。

**手順と確認項目**:
1. **PC ブラウザでのレイアウト非変動・自動消去・ホバー／フォーカス一時停止・即時クローズ**:
   - 文書を編集して **保存**（または `Ctrl+S` / `Cmd+S`）を実行する。
   - 確認項目: 画面右下に緑色のフローティング・トースト「文書を保存しました。」が表示され、ツールバーの **保存済み** バッジが一時的に枠強調され、ヘッダ・ツールバー・エディタ本文の位置や高さが一切ズレないこと。また約 3.5 秒後にトーストが自動で消え、**保存済み** バッジは維持されること。
   - 再度編集・保存し、トーストが表示されたらマウスカーソルをトースト上へ乗せたまま 4 秒以上待つ（または `Tab` で `×` ボタンへフォーカスする）。その後カーソルを外す（またはフォーカスを外す）。
   - 確認項目: ホバー／フォーカス中は 4 秒を超えても消えず、離脱後に残時間（最低 1 秒の猶予あり）経過で自動消去されること。
   - 再度編集・保存を繰り返し、それぞれ「`×` ボタンクリック」「トースト本体クリック」「`Escape` キー押下」で即時クローズできること、また文字入力を再開すると自動消去トーストが即座に消えることを確認する。
2. **スティッキートースト（注意喚起・次アクション案内系）と `Escape` 優先順位・常設バナー維持**:
   - 同一ユーザーで 2 つのタブを開いて同じ文書を表示し、タブ B で未保存編集を行った状態でタブ A から保存する。
   - 確認項目: タブ B に左枠強調付きの黄色系スティッキートースト「別のタブでこの文書が更新されました。上書きを防ぐため、保存前に内容を確認してください。」が表示され、4 秒以上経過しても、さらに文字入力や文書切替を行っても自動消去されず維持されること。
   - タブ B で **出力** モーダル（または検索パネル）を開いた状態で `Escape` キーを 1 回押し、続けてもう 1 回 `Escape` キーを押す。
   - 確認項目: 1 回目の `Escape` ではモーダル／検索パネルのみが閉じてスティッキートーストは維持され、2 回目の `Escape` でスティッキートーストが閉じること。
   - エラー発生時・オフライン表示時・同期競合・孤立ドラフト時は従来通り画面上部に常設バナー（`.tt-banner-error` / `.tt-banner-info` / `.tt-banner-warn`）が表示されること。
3. **スマートフォン実機（iOS Safari / Android Chrome）での配置・ボトムバー／ソフトキーボード非干渉・ダーク／コンパクト／モーション低減**:
   - スマートフォン端末で表示設定の操作バーを **下部（右手）**（または **下部（左手）**）に切り替え、文書を編集・保存する。
   - 確認項目: トーストが画面上部中央の安全領域内へ表示され、最下段のボトム操作バーやソフトキーボードと重ならず、横はみ出しやレイアウトシフトが発生しないこと。
   - ソフトキーボードを展開した状態で保存し、iOS Safari 等で `visualViewport` がパンする状況でもトーストが二重オフセットで画面中央へずれたりクリップされたりしないこと、およびトーストをタップしてもソフトキーボードが閉じずにトーストのみ即時消去されること。
   - 配色テーマを **ダーク**、レイアウト密度を **コンパクト**、OS の「視差効果を減らす（`prefers-reduced-motion: reduce`）」を有効にした状態でも、コントラスト・視認性が良好でアニメーションが抑止されること。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,Ffi,I18n,View}`・`src/client/web/{browser-bridge.js,styles.css}`・`e2e/tests/15-toast-notifications.spec.mjs` の変更時。

---

### MT-52: デプロイバージョン・更新日時・Service Worker 稼働状態の確認モーダル（M38）

**目的**: ヘッダ「表示」設定パネル末尾の深い導線から「バージョン情報」モーダルを開き、未ログイン・ログイン後・オフラインのいずれの状態でも動作中クライアントのビルド／デプロイ情報および Service Worker 稼働状態（登録スコープ・制御状態・待機更新・キャッシュ一覧）を確認でき、ログイン済みオンライン時は認証済み `GET /api/system/version` のサーバ側情報と突合（不一致時の警告表示含む）できること、未認証での `GET /api/system/version` が 401 で保護され `/api/health` に詳細バージョンが露出しないこと、および手動「更新を確認」ボタンと狭幅モバイル表示が正常に機能することを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動していること（実稼働／CGI 環境では `scripts/build-server.sh && scripts/build-client.sh && scripts/package-deploy.sh` 後に `./setup.sh` でデプロイ済みであること）。

**手順と確認項目**:
1. **未認証保護と未ログイン画面での確認**:
   - 未ログイン状態で `curl -i <BASE_URL>/api/system/version` および `curl -i <BASE_URL>/api/health` を実行する。
   - 確認項目: `/api/system/version` は HTTP `401`（`{"error":"unauthorized",...}`、`Cache-Control: no-store`）で拒否され、`/api/health` は `status` と `registration_enabled` のみを返しコミットやデプロイ日時を露出しないこと。
   - ブラウザの未ログイン画面でヘッダの **表示**（モバイルでは **メニュー** → **表示**）を開き、末尾の **バージョン情報** ボタンをクリックする。
   - 確認項目: 「バージョン情報」モーダルが開き、「クライアント（動作中）」セクションにコミット・最終コミット日時・ビルド日時・デプロイ日時（ローカルタイムゾーン整形、ツールチップに元 ISO 文字列）・キャッシュ世代が表示され、「サーバ（接続先）」セクションには「ログイン後にオンライン状態で確認できます。」と表示されること（開発者ツール Network タブで `/api/system/version` が発行されていないこと）。
   - `Escape` キー（または **閉じる** ボタン／背景クリック）でモーダルが閉じることを確認する。
2. **ログイン済みオンライン時のサーバ突合・不一致警告・再取得**:
   - ログイン後に **表示** → **バージョン情報** を開く。
   - 確認項目: `GET /api/system/version` が HTTP `200`（`Cache-Control: no-store`・`X-TamaTsuzura-User-Id` 付き）で取得され、「サーバ（接続先）」セクションにコミット・最終コミット日時・ビルド日時・デプロイ日時が表示されること。クライアントとサーバが一致するデプロイ環境では「クライアントとサーバのバージョンは一致しています。」が表示されること。
   - （デプロイ更新直後で旧キャッシュが残る端末、または DevTools 等で応答コミット／デプロイ日時が異なる状態では）上部に警告バナー（「クライアントとサーバのコミット／デプロイ日時が異なります...」）が表示されること。
   - **再取得** ボタンをクリックすると最新状態へ更新されること。
3. **Service Worker 稼働状態表示と手動「更新を確認」ボタン・オフライン動作**:
   - モーダル内の「Service Worker / 更新状態」セクションを確認し、**更新を確認** ボタンをクリックする。
   - 確認項目: 稼働状態（`有効（制御中）` / `登録済み（未制御・再読み込みで有効化）` / `未登録` / `非対応または非 HTTPS 環境`）、登録スコープ、待機中の更新有無、利用中キャッシュ（`tamatsuzura-shell-*` のみ）が表示され、更新確認完了後に結果メッセージ（最新・新バージョン検出・エラー詳細等）が表示されること。新バージョン待機中（`waiting`）の場合は画面上部の SW 更新バナーも連動して提示されること。
   - ブラウザをオフライン（DevTools Offline または機内モード）にしてモーダルを開くと、サーバ欄に「オフラインのためサーバ情報は取得できません。」と表示され、**更新を確認** では「オフラインのため更新を確認できません。」と表示されること。
4. **スマートフォン狭幅（360×640）・ダークモードでの表示**:
   - 画面幅 360px 相当（およびスマートフォン実機）で **メニュー** → **表示** → **バージョン情報** を開き、ライト／ダーク双方のテーマで表示を確認する。
   - 確認項目: モーダルが横溢れせず、縦スクロールで最下部の **再取得** / **閉じる** ボタンまで確実に到達・操作でき、ダークモードでもコントラストが良好であること。

**再実施が必要になる変更**: `TamaTsuzura.Common.Api`・`TamaTsuzura.Server.{Config,Api,App}`・`TamaTsuzura.Client.{Ffi,Api,App,I18n,View}`・`src/client/web/{index.html,index.js,sw.js,browser-bridge.js,styles.css}`・`scripts/{build-wasm.sh,package-deploy.sh}`・`deploy_assets/{setup.sh,templates/api.cgi.in}`・`e2e/tests/16-version-info.spec.mjs` の変更時。

---

### MT-53: 文書一覧画面（サイドバー）のコンパクト表示と検索／フィルタ折りたたみ（M39 / M61 拡張）

**目的**: 狭幅スマートフォン（360×640 / 320×568、タッチ環境含む）で文書一覧画面の上部クローム（タブ・検索欄・詳細フィルタ／フォルダ階層ツリー・一覧ヘッダ・ゴミ箱一括バー）と各文書カードがコンパクト表示密度（`自動` / `コンパクト`）に連動して省スペース化され、詳細フィルタが既定で折りたたまれ適用中件数バッジ・サマリチップと「解除」導線が維持されること、検索入力時のソフトキーボード展開中に検索結果一覧の表示領域が確保されること、および `標準` モードでの 44px タッチターゲット復帰と PC 広幅での既定折りたたみ・コンパクト圧縮（M61）が整合することを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動し、フォルダ・タグ付きの通常文書およびゴミ箱文書が各 1 件以上存在すること。

**手順と確認項目**:
1. **狭幅（360×640 / 320×568）コンパクト既定表示とフィルタ折りたたみ**:
   - DevTools モバイルエミュレーション（360×640・タッチ有効）またはスマートフォン実機でログインし、文書一覧画面を表示する（レイアウト密度は既定の `自動`）。
   - 確認項目: タブ・検索行・一覧ヘッダおよび文書カードがコンパクト高さ（ボタン `< 40px`）で表示され、詳細フィルタ（タグ・並び順の 2 セレクトおよびフォルダ階層ツリー）は既定で折りたたまれていること。検索行右端に **絞込 ▸** トグルが表示され、横溢れが発生していないこと。文書行が M34 のリンク（`<a href=".../documents/...">`）のままであること。
2. **詳細フィルタ展開・適用中インジケータ・折りたたみ時の解除導線**:
   - **絞込 ▸** をタップして詳細フィルタを展開し、フォルダ階層ツリーからフォルダを選択し、さらに非既定の並び順を選択する。再度 **絞込 ▾** をタップして折りたたむ。
   - 確認項目: 展開時の 2 セレクトおよびフォルダ階層ツリーが 360px / 320px 幅で横溢れしないこと。折りたたみ後もトグルが青系ハイライト＋件数バッジ（例: `2`）となり、適用中のフォルダサマリチップと直下のフィルタ操作行（**解除** ボタン等）からワンタップでフィルタを解除できること。320×568 幅でも検索欄＋検索ボタン＋件数バッジ付きトグルが 1 行に収まり横溢れしないこと。
3. **ゴミ箱一覧の圧縮と検索フォーカス時のソフトキーボード退避**:
   - **ゴミ箱** タブへ切り替え、一括操作バー（すべて復元／ゴミ箱を空にする）および各行の復元／完全削除ボタンを確認する。
   - **文書** タブへ戻し、スマートフォン実機で検索入力欄をタップしてソフトキーボードを展開する。
   - 確認項目: ゴミ箱一括バーおよび各行ボタンがコンパクト高さで横溢れしないこと。ソフトキーボード展開中はヘッダ・タブ・一覧ヘッダが一時退避され、検索入力欄直下に検索結果リストの表示領域が確保されること。
4. **標準モード（44px 復帰）および PC 広幅（1280×800）整合**:
   - ヘッダの **メニュー** → **表示** でレイアウトを **標準** に切り替える。
   - PC 広幅（1280×800）で文書一覧を表示し、**コンパクト** へ切り替える。
   - 確認項目: 狭幅の **標準** でも **絞込** トグルによる折りたたみは維持されつつ、タブ・検索・絞込・一括保存ボタン（および展開時のフィルタ UI）が 44px 以上のタッチターゲットへ戻ること。PC 広幅でも既定折りたたみの **絞込** トグルを備え、**コンパクト** 時は余白・カードがさらに圧縮されること（M61 の詳細検証は MT-73 を参照）。

**再実施が必要になる変更**: `TamaTsuzura.Client.{App,I18n,View}`・`src/client/web/styles.css`（M39 セクション）・`e2e/tests/17-compact-document-list.spec.mjs` の変更時。

---

### MT-54: ヘッダメニュー・表示設定バー・通知バナー・認証画面等のコンパクト表示（M40）

**目的**: 狭幅スマートフォン（360×640 / 320×568、タッチ環境含む）のコンパクト表示時（`自動` / `コンパクト`）に、表示設定バー末尾の「バージョン情報」ボタン（M38）の高さが他セグメントボタンと揃うこと、ヘッダ／ツールバーのオーバーフローメニュー・各種バナー（エラー／競合／ゴミ箱閲覧専用／ドラフト復元／SW 更新バナーの `safe-area-inset-top` 含む）・フローティングトースト・認証画面（ログイン／新規登録）・起動画面・プレビュー余白／省略バーが一貫して省スペース化され横溢れしないこと、および `標準` モードで 44px タッチターゲットが維持されることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動していること。

**手順と確認項目**:
1. **未ログイン画面と表示設定バー（M38 ボタン整合）**:
   - DevTools モバイルエミュレーション（360×640・タッチ有効）で未ログイン画面を開き、**新規登録** タブおよび **メニュー** → **表示** を開く。
   - 確認項目: 認証カードのタブ・入力欄・送信ボタンがいずれもコンパクト高さ（`< 40px`）で横溢れしないこと。表示設定バー内の **バージョン情報** ボタンの高さが隣接するセグメントボタン（`自動`/`標準`/`コンパクト` 等、~28px）と揃っていること。レイアウトを **標準** に切り替えると 44px 以上へ復帰し、**自動** へ戻すと再圧縮されること。
2. **オーバーフローメニューと各種バナー・トースト**:
   - ログイン後、ヘッダの **メニュー**、編集画面ツールバーの **その他**（8 項目）、ゴミ箱文書の閲覧専用バナー、保存時のフローティングトーストを確認する。
   - 確認項目: オーバーフローメニュー内ボタンがコンパクト高さ（~32px）で画面高さ内に収まり横溢れしないこと。バナーおよびバナー内ボタンが圧縮され、トーストも省スペース表示されること。
3. **プレビュー余白と 320px 極小幅・ダークモード・SW 更新バナー**:
   - Markdown 文書をプレビュー表示し、360×640 および 320×568 で左右余白と横溢れを確認する。
   - レイアウトを **標準** へ切り替え、オーバーフローメニューのボタン高さが 44px 以上へ戻ること・プレビュー左右余白が広がることを確認する。
   - （実機ノッチ端末で SW 更新バナー表示時）`env(safe-area-inset-top)` によりノッチ下へ安全に収まることを確認する。

**再実施が必要になる変更**: `src/client/web/styles.css`（M40 セクション）・`e2e/tests/18-compact-menus-banners-auth.spec.mjs` の変更時。

---

### MT-55: エディタ内サブパネル群（検索置換・整理・リビジョン履歴・拡張機能管理）のコンパクト表示（M41）

**目的**: 狭幅スマートフォン（360×640 / 320×568、タッチ環境含む）のコンパクト表示時（`自動` / `コンパクト`）に、エディタツールバーから展開する 4 つのサブパネル（検索・置換、整理、拡張機能管理、リビジョン履歴／2版比較）が一貫して省スペース化され、ボタン多重折り返し・固定 `min-width` による強制段落ち・横溢れを起こさず操作できること、および `標準` モードで 44px タッチターゲットが維持されることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動しており、フォルダ・タグ付きかつ 2 リビジョン以上保存済みの Markdown 文書が開けること。

**手順と確認項目**:
1. **検索・置換パネル（`.tt-search-panel`）**:
   - DevTools モバイルエミュレーション（360×640・タッチ有効）で文書を開き、ツールバー **その他** → **検索・置換** を開き、さらに **置換欄** を展開する。320×568 幅でも確認する。
   - 確認項目: 検索・置換入力欄および `Aa`・`単語`・`.*`・`前へ`・`次へ`・`置換欄`・`閉じる`・`置換`・`すべて置換` ボタンがコンパクト高さ（`< 36px`）に収まり、横溢れや `max-height` 超過による操作不能が起きないこと。
2. **整理パネル（`.tt-metadata-panel`）**:
   - **その他** → **整理** を開く。
   - 確認項目: パネル余白・形式セレクト・フォルダ／タグ入力欄および M35 候補チップがいずれもコンパクト高さ（`< 36px`）へ統一され、横溢れしないこと。
3. **拡張機能管理パネル（`.tt-ext-panel`）**:
   - **その他** → **拡張機能** を開き、`ルビ・傍点変換` を有効にしてパラメータセレクト（`.tt-select-compact`）を表示し、360×640 および 320×568 で確認する。
   - 確認項目: ヘッダ閉じるボタン・有効化トグル・コマンド実行ボタン・パラメータ入力／セレクトがコンパクト高さ（`< 36px`）に圧縮され、320px 幅でも長い日本語選択肢やボタンでカラム潰れ・横溢れが発生しないこと。
4. **リビジョン履歴・2 版比較パネル（`.tt-history-panel`）と標準モード 44px 復帰**:
   - **その他** → **履歴** を開き、**2版比較** タブへ切り替えて 360×640 および 320×568 で確認する。
   - その後、**メニュー** → **表示** でレイアウトを **標準** に切り替え、履歴パネルおよび検索・置換パネルを再確認する。
   - 確認項目: コンパクト時は履歴一覧の高さ上限（~150px）・タブ・比較セレクト／ボタンがコンパクト高さ（`< 36px`）で横溢れしないこと。**標準** へ切り替えると履歴タブ・比較バー・拡張パラメータセレクト・検索入力欄／ボタンが 44px 以上へ戻ること。またダークモード切替時の視認性、および実機で検索入力欄フォーカス中にソフトキーボードを展開した際に検索パネルの `max-height` 制限により本文領域が潰れないこと。

**再実施が必要になる変更**: `src/client/web/styles.css`（M41 セクション）・`e2e/tests/19-compact-editor-subpanels.spec.mjs` の変更時。

---

### MT-56: モーダル画面群（確認・エクスポート・コマンドパレット・アカウント・ショートカット・3-way マージ・バージョン情報）のコンパクト表示（M42）

**目的**: 狭幅スマートフォン（360×640 / 320×568、タッチ環境含む）のコンパクト表示時（`自動` / `コンパクト`）に、共通モーダルシェルおよび全 8 種モーダルダイアログの外側／内側余白・見出し・フォーム入力・ボタン群が一貫して省スペース化され、320px 幅でも十分な内側コンテンツ幅を保ち横溢れなく操作できること、コマンドパレットリストがソフトキーボード展開時も画面内に収まること、および `標準` モードで 44px タッチターゲットと従来余白が維持されることを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動し、ログイン済みで文書が開けること。

**手順と確認項目**:
1. **バージョン情報・アカウント設定・ショートカットモーダル（360×640 / 320×568）**:
   - DevTools モバイルエミュレーション（360×640・タッチ有効、および 320×568）で **メニュー** → **表示** → **バージョン情報**、**メニュー** → ユーザーピル（アカウント設定）、**メニュー** → **ショートカット** を順に開く。
   - 確認項目: 背景余白とカード内パディングが圧縮され（320px でカード幅 `>= 305px`）、入力欄・ボタンがいずれもコンパクト高さ（`< 38px`）で横溢れしないこと。ショートカットモーダルのサブタイトルに余計な下余白が入らず、ラベル・セクション見出しがコンパクトサイズで表示されること。
2. **コマンドパレット・形式変換エクスポート・未保存確認モーダル**:
   - 文書を開き、ツールバー **その他** → **コマンド** および **形式変換出力** を確認する。また本文を未保存変更した状態で **一覧へ** をタップして 3 ボタンの未保存確認モーダルを確認する。
   - 確認項目: 各モーダルの入力欄・セレクト・3 ボタンがコンパクト高さ（`< 38px`）で横溢れせず操作できること。スマートフォン実機でコマンドパレット検索欄にフォーカスしソフトキーボードを展開しても、候補リストが画面外へ溢れたり高さ `0px` に潰れたりせずスクロール選択できること。
3. **3-way 競合マージモーダルと標準モード 44px 復帰・ダークモード**:
   - 同一文書を他端末／別タブで更新したうえでローカル変更を保存して 409 競合を起こし、**3-way マージで解決** を開く（360×640 / 320×568 双方で確認）。
   - その後、**メニュー** → **表示** でレイアウトを **標準** に切り替え、モーダルを再度開いて確認する。
   - 確認項目: コンパクト時の 3-way マージモーダルで一括操作バー・競合ブロックカード・6 択ボタン群がコンパクト高さ（`< 34px`）で横溢れしないこと。**標準** へ切り替えるとモーダルボタンが 44px 以上へ戻り、外側・内側余白が従来サイズへ復帰すること。ダークモードでも視認性が良好であること。

**再実施が必要になる変更**: `src/client/web/styles.css`（M42 セクション）・`e2e/tests/20-compact-modals.spec.mjs` の変更時。

---

### MT-57: キーボードマクロ（操作レコーディング・複数スロット管理・繰り返し／末尾まで再生・モバイルコンパクト表示）（M43）

**目的**: Markdown 形式・プレーンテキスト形式の双方（通常編集・分割表示 `ModeSplit` 含む）において、ショートカットキーのみ（およびコマンドパレット・メニュー・UI）で編集操作・検索移動・Markdown 装飾・同梱 Haskell 拡張コマンドを複数スロットへ記録し、現在カーソル位置から 1 回・任意回数・文書末尾（最終行含む）まで単一 Undo・各種安全ガード付きで繰り返し再生できること、IndexedDB ユーザー別永続化／マルチタブ同期／ログアウト全消去・M31 ショートカットカスタマイズ・狭幅モバイルコンパクト表示＆M28 ボトム操作バー非干渉が一貫して機能することを確認する。

**前提条件**:
- Wasm クライアントとサーバが起動し、ログイン済みで Markdown 文書およびプレーンテキスト文書が作成・編集できること。

**手順と確認項目**:
1. **Markdown 文書でのショートカット完結録画・1 回再生・回数指定再生・末尾まで再生・単一 Undo**:
   - Markdown 文書を開き、`alpha` / `beta` / `gamma` / `delta` の 4 行を入力してカーソルを 1 行目先頭へ置く。
   - `Ctrl+Alt+Shift+R`（macOS は `⌘⌥⇧R`）で録画を開始し、ステータスバーの録画インジケータ（`REC`・操作数・`録画停止` ボタン）が表示されることを確認する。
   - `Shift+End` → `Ctrl+B`（`⌘B`） → `Home` → `- ` 入力 → `ArrowDown` → `Home` を実行し、再度 `Ctrl+Alt+Shift+R`（`⌘⌥⇧R`）で録画を停止する。
   - 確認項目: インジケータが消えて保存トーストが表示されること。`Ctrl+Alt+X`（`⌘⌥X`）で 2 行目へ 1 回再生され、`Ctrl+Z`（`⌘Z`）1 回で再生結果全体が元に戻ること。続いて `Ctrl+Alt+Shift+X`（`⌘⌥⇧X`）で回数指定再生モーダルを開いたとき回数入力欄へ自動フォーカスされ、`2` 入力 → `Enter` で 2 行分実行・単一 Undo で一括取り消しできること。さらに同モーダルで「末尾（最終行）まで繰り返す」を有効にして実行すると最終行 `delta` まで漏れなく処理され、「文書末尾まで完了しました」通知が表示されること。また PC 広幅で **分割**（`ModeSplit`）表示に切り替えてマクロ再生した際も、再生完了後に右ペインのプレビューがデバウンス更新され整合すること。
2. **日本語 IME 変換確定・括弧自動補完・検索移動（折り返し停止）・同梱 Haskell 拡張コマンド協調再生・停滞停止**:
   - 日本語 IME で変換途中を経由して確定入力した操作を録画・再生し、未確定文字列が重複記録されないこと、また `(` 等を入力した際に括弧自動補完の閉じ括弧が二重挿入されないことを確認する（Android Chrome の EditContext 環境含む）。
   - 複数箇所に `TODO` を含む本文で検索パネルを開いて `TODO` を設定し、`F3` → `ArrowRight` → `:` を録画したうえで「末尾（最終行）まで繰り返す」を実行する。
   - 確認項目: 最終一致箇所の処理後に先頭への折り返しを検知して安全停止し、先頭行へ重複追記されないこと。
   - ルビ付き複数行（例: `｜漢字《かんじ》` / `｜東京《とうきょう》` / `｜京都《きょうと》`）で `Shift+End` → コマンドパレットから `ルビを一括除去` → `ArrowRight` → `ArrowDown` → `Home` を録画し、2 回再生および単一 Undo を確認する。
   - 進捗しない操作（例: `ArrowRight` → `ArrowLeft`）を録画して「末尾（最終行）まで繰り返す」を実行し、フリーズせず停滞安全停止通知が表示されることを確認する。
3. **プレーンテキスト文書・複数スロット管理・IndexedDB 永続化・マルチタブ同期・カスタムショートカット・ログアウト消去**:
   - プレーンテキスト文書を開き、録画中に Markdown 専用操作（`Ctrl+B`）が安全に無視されること、通常編集操作（例: `[x] ` 挿入＋次行移動）が末尾まで繰り返し再生・単一 Undo できることを確認する。
   - `Ctrl+Alt+Shift+M`（`⌘⌥⇧M`）でマクロ管理モーダルを開き、別名保存・名前変更・使用スロット切替・リロード後の復元・別タブへの設定反映・スロット削除が機能することを確認する。
   - ショートカットモーダル（`Ctrl+/`）で「キーボードマクロ」カテゴリ 4 操作が表示されること、**カスタマイズ** で編集モードに入り再生キー等を変更・実行・**すべて既定に戻す** で一括リセットできること、macOS ではブラウザ終了キー衝突回避のため `⌘⌥Q` / `⌘⌥⇧Q` が予約禁止となっていることを確認する。
   - ログアウト後に DevTools → Application → IndexedDB（`tamatsuzura` / `user_ext_prefs`）を確認し、当該ユーザーの `keyboardMacros` を含むレコードが完全消去されていることを確認する。
4. **狭幅モバイル（360×640 / 320×568・タッチ有効）・M28 ボトム操作バー非干渉・標準 44px 復帰・ダークモード**:
   - モバイルエミュレーション（360×640・タッチ有効）で操作バーを「下部（右手）」へ設定し、ツールバー **その他** → **マクロ録画開始** で録画を開始する。
   - 確認項目: ステータスバーの録画インジケータが横溢れせず下部操作バーと重ならないこと、インジケータの **録画停止** タップで停止できること。回数指定再生モーダルおよびマクロ管理モーダルが 360px / 320px 双方で横溢れせずコンパクト表示され、レイアウトを **標準** に切り替えるとボタン高さが 44px 以上へ復帰すること。ダークモードでも視認性が良好であること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/Macro.hs`・`src/client/web/macro-engine.js`・`src/client/web/editor-entry.js`・`src/client/src-core/TamaTsuzura/Client/App.hs`・`src/client/src-core/TamaTsuzura/Client/View.hs`・`src/client/web/styles.css`（M43 セクション）・`e2e/tests/21-keyboard-macros.spec.mjs` の変更時。

---

### MT-58: パスワード入力フォームの表示／非表示切替オプション（認証画面・アカウント設定モーダル・コンパクト表示）（M44）

**確認したいこと**: 認証画面（ログイン・新規登録 2 欄）およびアカウント設定モーダル（パスワード変更 3 欄）の全 5 パスワード入力欄で、既定はマスク表示（`type="password"`）のまま各欄個別に表示／非表示を切り替えられ、タブ切替・送信・モーダル閉鎖時に自動で非表示へ戻ること、ならびにラベル押下・`Enter` 送信・入力保護属性・Edge 二重ボタン抑止・3 段階コンパクト表示／標準 44px 維持・ダークモードが破綻なく動作すること。

**手順**:
1. **認証画面（ログイン・新規登録）の個別表示切替・自動リセット・ラベル／Enter 送信互換**:
   - 未ログイン状態でアプリを開き、**ログイン** タブの「パスワード」欄へ任意の文字列（例: `MyPass-123!`）を入力する。
   - 確認項目: 初期状態は伏字表示（`type="password"`）であり、右横のボタンが **表示**（`aria-pressed="false"`・`aria-label="パスワードを表示"`）であること。「パスワード」のラベル文字をクリックしてもトグルボタンが誤反応せず、入力欄へフォーカスが移ること。
   - **表示** ボタンを押す。
   - 確認項目: 入力値が保持されたまま平文（`MyPass-123!`、`type="text"`）で表示され、ボタンが **隠す**（`aria-pressed="true"`・`aria-label="パスワードを隠す"`・強調配色）に変わること。再度押すと伏字表示に戻ること。
   - 表示状態にしたまま **新規登録** タブへ切り替える。
   - 確認項目: タブ切替で「パスワード」欄が自動で伏字表示へリセットされ、「パスワード」「パスワード（確認）」の 2 欄が独立した **表示** ボタンを持つこと。片方のみ **表示** を押しても、もう片方は伏字表示のままであること。
   - 「パスワード」欄で入力中に `Enter` キーを押してフォーム送信を試みる。
   - 確認項目: トグルボタンが誤発火せずフォーム送信が実行され、送信開始と同時に表示状態が自動で伏字表示へ戻ること（送信中は入力欄・トグルボタンとも無効化されること）。
2. **アカウント設定モーダル（パスワード変更 3 欄）の個別表示切替と自動リセット**:
   - ログイン後、ヘッダのユーザーバッジ（またはヘッダメニュー）から **アカウント設定** モーダルを開く。
   - 確認項目: 「現在のパスワード」「新しいパスワード」「新しいパスワード（確認）」の 3 欄すべてが初期状態で伏字表示であり、それぞれ個別の **表示** ボタン（`現在のパスワードを表示` / `新しいパスワードを表示` / `新しいパスワード（確認）を表示`）を持つこと。
   - 3 欄へ入力し、「新しいパスワード」のみ **表示** を押す。
   - 確認項目: 「新しいパスワード」のみ平文表示へ切り替わり、他の 2 欄は伏字表示のままであること。
   - 表示中のままモーダルを閉じて再度開く。
   - 確認項目: 入力値とともに 3 欄すべての表示状態が伏字表示へリセットされていること。
   - 再度 3 欄を入力して表示状態にし、パスワード変更を送信する（現在のパスワード誤り・正常変更の双方）。
   - 確認項目: 送信開始および応答後に 3 欄すべてが自動で伏字表示へ戻ること。
3. **ブラウザ互換・狭幅モバイル（360×640 / 320×568・タッチ有効）・標準 44px 維持・ダークモード**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動**（または **コンパクト**）モードで認証画面（新規登録タブ）およびアカウント設定モーダルを表示する。
   - 確認項目: 各パスワード欄の入力ボックスと **表示** ボタンが 1 行に揃って収まり、横溢れ（`scrollWidth > clientWidth`）が発生せず、コンパクト時のボタン高さが入力欄と揃うこと。レイアウトを **標準** に切り替えるとボタン高さが 44px 以上に復帰すること。
   - ダークモードへ切り替える。
   - 確認項目: 非表示時・表示時（強調配色）の双方でボタン文字と枠線のコントラストが明瞭であること。
   - （Microsoft Edge 利用時）パスワード入力欄に文字を入力した際、ブラウザ標準の目アイコン（`::-ms-reveal`）が重複表示されないこと。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{App,I18n,View}.hs`、`src/client/web/styles.css`（M44 セクション）、`e2e/tests/22-password-visibility-toggle.spec.mjs`、または認証・アカウント設定フォーム構造の変更時。

---

### MT-59: エディタコア品質修正・GFM／コードブロックハイライト・コードコピー・PlainText ルビ/傍点・A11y・印刷対応（M45）

**確認したいこと**: Markdown エディタでの GFM（打ち消し線・タスクリスト・テーブル）および 13 言語フェンスドコードブロックの構文ハイライト、プレビュー内コードブロックの言語表示・ワンクリックコピー、PlainText 文書でのルビ／傍点入力解禁、キーボードマクロ回帰修正（リスト Enter 継続・`Ctrl+Shift+K` 行削除・日本語／拡張漢字単語移動）、`#anchor` 正規化および 250 ブロック超自動展開ジャンプ、オフライン `folder`/`tags` 検索、フィルタ中ゴミ箱一括文言切替、`:focus-visible`・オーバーフローメニュー `Escape` 閉じ、およびアプリ画面／スタンドアロン HTML の複数ページ印刷用 CSS（`@media print`）が一貫して動作すること。

**手順**:
1. **GFM／コードブロック構文ハイライトとプレビュー内コードコピー・`Mod-Alt-g` 抑止**:
   - Markdown 文書を開き、`~~打ち消し線~~`・タスクリスト（`- [x]`）・GFM テーブル・言語付きフェンスドコードブロック（例: ` ```javascript ` / ` ```haskell `）および言語なしコードブロックを入力する。
   - 確認項目: ライト／ダーク双方のテーマで GFM 要素およびコードブロック内のキーワード・文字列・コメントが色分けハイライトされること。またエディタ内で `Ctrl+Alt+G`（macOS は `Cmd+Option+G`）を押しても CodeMirror 標準の未スタイル英語行ジャンプダイアログが開かないこと。
   - **プレビュー** へ切り替える。
   - 確認項目: 言語付きコードブロック上部に言語ラベルと **コピー** ボタンが表示され、クリックするとコード本文がクリップボードへコピーされトースト「コードをクリップボードにコピーしました。」が表示されること（未保存状態にならずエラーも出ないこと）。
2. **PlainText 文書でのルビ／傍点入力解禁**:
   - 形式が **プレーンテキスト** の文書を開き、任意の文字列を選択して `Ctrl+Alt+R`（macOS は `Cmd+Option+R`）および `Ctrl+Alt+D`（`Cmd+Option+D`）を実行する。またツールバー（狭幅時は **その他** メニュー）内の **ルビ** / **傍点** ボタンを確認する。
   - 確認項目: Markdown 入力補助バー（`.tt-md-helper-bar`）は非表示のまま、ショートカットおよびツールバーの **ルビ** / **傍点** ボタンで `｜親文字《》`・`《《強調》》` が挿入できること。
3. **キーボードマクロ回帰・`#anchor` 遅延見出しジャンプ・フィルタ中ゴミ箱文言・A11y**:
   - Markdown リスト行（`- item`）末尾で `Enter` 継続、行削除（`Ctrl+Shift+K`）、および日本語＋サロゲートペア（例: `𠀋漢字 テスト`）での `Ctrl+ArrowRight` 単語移動をマクロ録画・再生し、録画時と再生時で同一結果になり文字化けしないことを確認する。
   - 260 段落以上の長文 Markdown の冒頭に `[最終章へ](#最終章%20テスト)`、末尾に `## 最終章 テスト` を配置してプレビュー表示する。省略表示（「すべて表示」ボタンあり）のままリンクをクリックし、続けて存在しない `[欠損](#missing)` リンクをクリックする。
   - 確認項目: 有効アンカーでプレビューが自動展開されて末尾見出しへスクロール（URL ハッシュは `#tt-md-h-最終章-テスト` へ正規化され未保存モーダルは出ない）し、欠損リンクをクリックしても URL ハッシュや戻る履歴が汚染されないこと。
   - ゴミ箱タブで検索語・フォルダ・タグのいずれかを適用すると、一括操作ボタンが **絞込結果を復元** / **絞込結果を完全削除**（確認モーダルも絞り込み対象明示）へ切り替わること。
   - フォルダ（例: `Novel/Arc-One`）とタグ（例: `設定資料`）を設定した文書を一度開いてローカルキャッシュさせた後、DevTools の Network タブで **Offline** へ切り替え、サイドバー検索欄へ `arc-one` および `設定資料` を入力して **検索** を実行する。
   - 確認項目: オフライン状態でもタイトル・本文だけでなくキャッシュ済み文書のフォルダ名・タグ名に部分一致（大文字小文字無視）して該当文書が一覧に表示されること。
   - 狭幅画面（または 700px 幅）でツールバーの **その他** メニューを開き、`Escape` キーで閉じてトリガーボタンへキーボードフォーカスが戻ること。また `Tab` 操作時にボタン・モード切替・コードコピーボタン・コマンドパレット項目へ明瞭な `:focus-visible` フォーカス枠が表示され欠けないこと。
   - 非 QWERTY キーボード配列（Dvorak / Colemak 等）環境（該当端末がある場合）で `Ctrl+Alt+R` / `Ctrl+Alt+D` 等が論理文字どおりに動作すること。
4. **複数ページ印刷／PDF 保存（`@media print`、アプリ画面およびスタンドアロン HTML）**:
   - ダークモードを有効にし、260 段落以上の長文 Markdown を **分割**（または **プレビュー**）表示した状態でブラウザの印刷プレビュー（`Ctrl+P` / `Cmd+P`、A4 縦）を開く。
   - 確認項目: ヘッダ・サイドバー・ツールバー・ステータスバー・コードコピーボタン・言語なしコードヘッダおよび分割時の生エディタ側が非表示となり、白背景・黒文字（ダークモード残存なし）で最終段落まで複数ページにわたり見切れなく印刷／PDF 保存できること。
   - 同様に **形式変換出力** → **HTML** で保存したスタンドアロン HTML を開き、OS ダークモード下でも印刷プレビューが白背景・黒文字・見出し直後改ページ抑止で出力されること。

**再実施が必要になる変更**: `src/client/web/{code-languages.js,editor-entry.js,macro-engine.js,markdown-edit.js,shortcut-keymap.js,browser-bridge.js,styles.css}`、`src/client/src-core/TamaTsuzura/Client/{App,FileTransfer,I18n,Markdown,OfflineSync,View}.hs`、`e2e/tests/23-m45-editor-polish-and-print.spec.mjs` の変更時。

---

### MT-60: 執筆統計の拡充（選択文字数・Unicode 実文字数・本文実文字数・原稿用紙換算・目標進捗）と形式変換コピー出力（M46）

**確認したいこと**: ステータスバーにサロゲートペアを 1 文字として数える Unicode 実文字数・選択中の文字数・文書別目標達成率（%）が表示され、タップ／クリックで開閉する執筆統計詳細ポップオーバーで空白／改行・ルビ／傍点記号除外の純本文文字数、400 字詰め原稿用紙換算（20×20）、推定読了時間（500 字/分）、文書別目標文字数設定（IndexedDB 永続化・プリセット・解除・`Escape` 優先閉鎖）が狭幅モバイルを含む全画面幅で正しく動作すること、および形式変換エクスポートモーダルの **変換結果をコピー** ボタンから各出力形式の変換結果をワンタップでクリップボードへコピーできること。

**手順**:
1. **Unicode 実文字数・選択文字数・詳細統計ポップオーバー**:
   - 文書を開き、サロゲートペア文字・全角スペース・ルビ・傍点を含む本文（例: `｜東京《とうきょう》の《《秘密》》と{銀河|ぎんが}　𠀋😀` + 改行 + `次行`）を入力し、`𠀋😀`（UTF-16 では 4 単位、Unicode コードポイントでは 2 文字）を選択状態にする。
   - 確認項目: ステータスバーの文字数ボタンに `32文字` と `選択 2` が表示されること。
   - ステータスバーの文字数ボタンをクリックして詳細ポップオーバーを開く。
   - 確認項目: ポップオーバー内に「選択中: 2文字」「総文字数（改行含む）: 32文字」「空白・改行を除く: 30文字」「本文（ルビ・傍点記号除く）: 12文字」「400字原稿用紙 (20×20): 1枚（2行）」「推定読了時間 (500字/分): 約 1分」が表示されること。また 501 文字入力時に `2枚（26行）`・`約 2分` へ更新されること。
2. **文書別目標文字数・バリデーション・永続化・`Escape` 優先順位**:
   - 詳細ポップオーバーの目標文字数欄へ `,` 等の不正文字列を入力して **設定** を押す。
   - 確認項目: エラーメッセージが表示され、既存目標が誤消去されないこと。
   - 目標文字数へ `10` を入力して **設定** を押し、続けてプリセット（`2,000` 等）を押したあと文書を保存してブラウザを再読み込み（F5）する。
   - 確認項目: 目標達成時にプログレスバーと「達成」バッジおよびステータスバー進捗ピルが表示され、再読み込み後も設定した目標文字数が文書単位で復元されること（別文書へ切り替えると別設定となり、完全削除やログアウトで消去されること）。
   - 検索パネル（`Ctrl+F`）を開いた状態で詳細ポップオーバーを開き、`Escape` キーを 1 回押す。
   - 確認項目: 背後の検索パネルではなく詳細ポップオーバーが先に閉じ、キーボードフォーカスがステータスバーの文字数ボタンへ戻ること。
   - 再度ポップオーバーを開いて **解除** を押すと、目標進捗表示が消去されること。
3. **形式変換エクスポートモーダルのクリップボードコピー**:
   - ツールバー（狭幅時は **その他** メニュー）から **形式変換出力** を開く。
   - 確認項目: モーダル下部に **キャンセル**・**変換結果をコピー**・**変換してダウンロード** が並ぶこと。
   - 出力形式に **小説家になろう向けテキスト (.txt)**（「Markdown 装飾記号を除去」ON）や **スタンドアロン HTML** を選び、**変換結果をコピー** をクリックする。
   - 確認項目: モーダルが閉じ、トースト「変換結果をクリップボードにコピーしました。」が表示され、別エディタ等へ貼り付けると選択した形式どおりの変換結果（なろう向けルビ／傍点展開テキストや `<!DOCTYPE html>` 単体 HTML）が貼り付くこと。
   - （コピー失敗時確認）ブラウザのクリップボード権限を拒否した状態で **変換結果をコピー** を押すと、モーダルが閉じて画面上部にエラーバナー「クリップボードへのコピーに失敗しました: ...」が表示されること。
4. **狭幅モバイル（360×640 / 320×568・タッチ有効）・M28 ボトム操作バー・標準 44px・ダークモード・印刷非表示**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動**（または **コンパクト**）モードで、選択文字数・目標 `%` バッジ表示中のステータスバー、統計詳細ポップオーバー、および形式変換モーダルを確認する。
   - 確認項目: ステータスバーが 1 行（高さ 42px 以下・横溢れなし）を維持し、統計詳細ポップオーバーと形式変換モーダルのいずれも画面幅内に横溢れなく収まること。レイアウトを **標準** へ切り替えるとポップオーバー内入力欄・ボタンおよび形式変換コピーボタンが 44px 以上へ復帰すること。
   - スマートフォン下部操作バー（右手／左手）有効時・ダークモード時にもポップオーバーが重なりやコントラスト不足なく表示され、印刷プレビュー（`@media print`）ではポップオーバーが出力されないこと。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{App,EditorBridge,FileTransfer,I18n,OfflineSync,View}.hs`、`src/client/web/{browser-bridge.js,editor-entry.js,macro-engine.js,styles.css}`、`e2e/tests/24-m46-writing-stats-and-export-copy.spec.mjs` の変更時。

---

### MT-61: ライブアウトラインパネル・コード折りたたみ・不可視文字可視化（M47）

**確認したいこと**: 長文 Markdown 文書において、ライブアウトラインパネルの見出し階層表示・現在カーソル見出し追従・エディタ／プレビューへのジャンプ（250 ブロック超省略プレビューの遅延自動展開および折りたたみ内見出しの自動展開を含む）・`Ctrl+Alt+O` / `Cmd+Option+O` ショートカット、CodeMirror 6 の見出し／フェンスドコードブロック折りたたみガターおよび全折畳／全展開、全角スペース・半角スペース・タブ・行末空白・改行の不可視文字可視化トグルとリロード永続化、ならびに狭幅モバイル（360×640 / 320×568・タッチ有効）・M28 ボトム操作バー・標準 44px・ダークモード・印刷非表示が一貫して動作すること。

**手順**:
1. **ライブアウトラインパネル・現在見出し追従・ショートカット・Undo 履歴維持**:
   - Markdown 文書を開き、`# 第一章`・フェンスドコードブロック（内部に `# コード内見出し` を含む）・引用ブロック（`> # 引用見出し`）・`## 引用見出し`・`### 詳細セクション`・`# 第二章` を含む本文を入力する。
   - ツールバー（狭幅時は **その他** メニュー）の **アウトライン** をクリックする。
   - 確認項目: アウトラインパネルが開き、コードブロック内 `#` と引用内 `> #` を除外した 4 見出しが階層インデントと行番号（`L1` 等）付きで表示されること。開閉時にエディタの Undo 履歴が失われないこと。
   - 本文内でカーソルを各セクションへ移動する。
   - 確認項目: 現在カーソル行が属する見出しがアクティブ強調（`aria-current="location"`）へ追従すること。
   - `Ctrl+Alt+O`（macOS は `Cmd+Option+O`）でアウトラインパネルを閉じ、再度押して開けること。また `Ctrl+/`（`Cmd+/`）のショートカット一覧モーダルに「アウトラインパネルの開閉」が登録されており、M31 カスタマイズやマクロ録画除外も破綻しないこと。
2. **コード折りたたみ（ガター・`…` 展開・全折畳／全展開・アウトラインジャンプ自動展開）**:
   - エディタ左側の折りたたみガター（`.cm-foldGutter`）の見出し／コードブロック横のマーカーをクリックする。
   - 確認項目: 該当セクション（見出しまたはフェンスドコードブロック単体）が折りたたまれ、`…` プレースホルダが表示されること。`…` をクリックすると展開され、エディタフォーカスが維持されること。
   - ツールバー（狭幅時は **その他** メニュー）から **全折畳** をクリックし、続いてアウトラインパネルのネスト見出し（例: `### 詳細セクション`）をクリックする。
   - 確認項目: **全折畳** で全見出し・コードブロックが折りたたまれ、アウトラインから内部見出しをクリックすると包含する折りたたみのみが自動展開されて該当行へジャンプすること。**全展開** で全折りたたみが解除されること。
3. **不可視文字可視化トグル・折りたたみ境界・リロード永続化・PlainText ガード**:
   - 本文に全角スペース（`　`）・半角スペース・タブ・行末空白を含めた状態で、ヘッダの **表示** から **不可視文字** を **表示** に切り替える。
   - 確認項目: 全角スペース枠・半角スペース点・タブ記号・行末空白ハイライト・改行記号 `↵` がライト／ダーク双方のテーマで明瞭に視認でき、セクション折りたたみ時の `…` 直前に不要な `↵` が残留しないこと。
   - 文書を保存してブラウザを再読み込み（F5）する。
   - 確認項目: 再読み込み後も不可視文字の **表示** 状態が維持されること。**非表示** に戻すと全記号が消えること。
   - **整理** パネルで文書形式を **プレーンテキスト** へ切り替える。
   - 確認項目: アウトラインパネル／ボタン・全折畳／全展開ボタン・折りたたみガターは非表示になる一方、不可視文字の **表示／非表示** は引き続き動作すること。
4. **プレビュー／分割表示のアウトラインジャンプ（250 ブロック超省略保護と展開）**:
   - 260 段落以上の長文 Markdown（冒頭 `# 冒頭見出し`・末尾 `## 末尾ターゲット`）を **プレビュー** または **分割** 表示し、アウトラインパネルを開く。
   - 先頭の `冒頭見出し` をクリックし、続いて末尾の `末尾ターゲット` をクリックする。
   - 確認項目: 既描画の先頭見出しジャンプでは「すべて表示」ボタン（250 ブロック描画上限保護）が維持され、省略範囲外の `末尾ターゲット` をクリックするとプレビューが自動展開されて該当見出しへスクロールすること（ブラウザ URL ハッシュは汚染されないこと）。
5. **狭幅モバイル（360×640 / 320×568・タッチ有効）・M28 ボトム操作バー・標準 44px・印刷非表示**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動**（または **コンパクト**）モードでアウトラインパネルを開く。
   - 確認項目: パネルがワークスペース上部へコンパクトに収まり横溢れゼロであること。項目タップで該当見出しへ移動でき、**閉じる** ボタン（`アウトラインを閉じる`）で閉じられること。
   - レイアウトを **標準** に切り替えると、アウトライン項目および閉じるボタンが 44px 以上のタッチターゲットへ復帰すること。
   - スマートフォン下部操作バー（**下部（右手）** / **下部（左手）**）有効時もアウトラインパネルと下部ドックが重ならず、印刷プレビュー（`@media print`）ではアウトラインパネル・折りたたみガター・不可視文字装飾が出力されないこと。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{App,EditorBridge,I18n,Markdown,OfflineSync,Shortcuts,View}.hs`、`src/client/web/{browser-bridge.js,editor-entry.js,editor-extensions.js,macro-engine.js,shortcut-keymap.js,styles.css}`、`e2e/tests/25-m47-outline-folding-invisibles.spec.mjs` の変更時。

---

### MT-62: 執筆表示カスタマイズ拡充（書体・行間・本文幅・行番号・折り返し・タイプライター）・集中（Zen）モード・PC サイドバー折りたたみ・分割リサイズ＆双方向スクロール同期／クリックジャンプ（M48）

**確認したいこと**: ヘッダ **表示** パネルの **詳細設定** アコーディオンから書体（等幅／ゴシック／明朝）・行間（狭め／標準／広め）・本文幅（全幅／読書幅）・行番号（表示／非表示）・折り返し（ON／OFF）・中央追従（タイプライタースクロール ON／OFF）・スクロール同期（ON／OFF）を切り替え、プレビュー文字サイズ連動およびブラウザ再読み込み後の永続化が正しく動作すること、集中（Zen）モードがボタンおよび `Ctrl+Alt+Z` / `Cmd+Option+Z` で切り替わり Undo 履歴維持・`Escape` 最低優先順位・常時解除ボタン・検索パネル非重複を満たすこと、PC 広幅（`>= 900px`）のサイドバー折りたたみ・分割ペイン境界のドラッグ／キーボード／ダブルクリック 50:50 リセット・双方向スクロール同期（反復ループなし）・プレビュー要素クリックジャンプが動作し、狭幅モバイル（360×640 / 320×568・タッチ有効）・標準 44px・ダークモード・印刷プレビューと破綻しないこと。

**手順**:
1. **執筆表示カスタマイズ（詳細設定アコーディオン・プレビュー文字サイズ連動・リロード永続化）**:
   - PC 広幅（例: 1280×800）で Markdown 文書を開いて **分割** 表示にし、ヘッダの **表示** → **詳細設定** をクリックして詳細設定セクションを展開する。
   - **文字サイズ** を **大**、**書体** を **明朝**、**行間** を **広め**、**本文幅** を **読書幅**、**行番号** を **非表示**、**折り返し** を **OFF**、**中央追従**（タイプライタースクロール）を **ON** へ切り替える。
   - 確認項目: エディタとプレビュー双方の文字サイズ・書体・行間が連動して変化し、行番号ガターが非表示となり、長い行が折り返されず横スクロール可能になり、エディタ上下に中央追従用余白が付与されること。文書を保存してブラウザを再読み込み（F5）しても、これら全設定が維持されていること。
   - **折り返し** を **ON** に戻して **読書幅**（中央寄せ最大幅制約）が適用されることを確認したあと、既定設定（標準・等幅・標準・全幅・表示・ON・OFF）へ戻す。
   - （タイプライタースクロール操作確認）**中央追従** を **ON** にし、複数行の文書で打鍵や矢印キー移動を行うとカーソル行が画面中央付近へ追従する一方、マウスドラッグでの範囲選択やダブルクリック選択では画面が勝手に跳ねないこと。
2. **集中（Zen）モード・Undo 履歴維持・検索パネル非重複・`Escape` 優先順位**:
   - エディタに 1 行追記してから、ツールバー（狭幅時は **その他** メニュー）の **集中** をクリックする（または `Ctrl+Alt+Z` / macOS `Cmd+Option+Z` を押す）。
   - 確認項目: ヘッダ・サイドバー・ツールバー・ステータスバー・タイトル欄が非表示になり、右上に **集中モード解除 (Esc)** ボタンが表示されること。直前に追記した行を `Ctrl+Z` / `Cmd+Z` で元に戻せること（CodeMirror が再マウントされていないこと）。
   - Zen モード中に `Ctrl+F`（`Cmd+F`）で検索パネルを開き、続いて `Escape` を 2 回押す。また `Ctrl+/`（`Cmd+/`）でショートカット一覧モーダルを開き、「集中（Zen）モードの切替」が登録されていることを確認して `Escape` を押す。
   - 確認項目: 右上の解除ボタンが検索パネルの **閉じる**／置換ボタンに重ならず、1 回目の `Escape` では検索パネル（またはモーダル／トースト）のみが閉じて Zen モードが維持され、オーバーレイがすべて閉じた状態での `Escape` または右上の解除ボタンクリックで通常画面へ復帰すること。
3. **PC 広幅（`>= 900px`）サイドバー折りたたみ・永続化・モバイル非干渉**:
   - PC 広幅でヘッダの **サイドバー** ボタン（`サイドバーを折りたたむ`）をクリックし、ブラウザを再読み込みする。
   - 確認項目: 文書一覧サイドバーが非表示になってエディタ領域が全幅へ広がり、再読み込み後も折りたたみ状態が維持され、再度 **サイドバー** ボタン（`サイドバーを展開`）を押すと展開すること。画面幅を 900px 未満へ縮めた場合は従来どおりモバイルの一覧／エディタ切替が機能し、サイドバー開閉ボタン自体は非表示になること。
4. **分割ペイン幅ドラッグ調整・キーボード操作・ダブルクリックリセット**:
   - PC 広幅で長文 Markdown 文書を **分割** 表示にし、エディタとプレビュー境界の縦リサイズハンドル（`role="separator"`）を左右にドラッグしてリロードする。
   - 確認項目: ドラッグ中に 20%〜80% の範囲で幅比率が滑らかに追従し、リロード後も比率が保持されること。アウトラインパネルを開いた状態でも横溢れせず残余幅を比率配分すること。
   - リサイズハンドルへフォーカスを当て、`ArrowLeft` / `ArrowRight`（5% 刻み）・`Home`（20%）・`End`（80%）・`Enter` または `0`（50% リセット）を試し、最後にリサイズハンドルをダブルクリックする。
   - 確認項目: 各キー操作およびダブルクリックで `aria-valuenow` とペイン幅が即座に更新・50:50 へリセットされること。
5. **双方向スクロール同期（ON/OFF・反復ループ抑止）とプレビュークリックジャンプ**:
   - **分割** 表示のまま（ツールバーの **同期** ボタンがアクティブ状態）、エディタを中盤〜終盤へスクロールする。続いて 0.3 秒以上置いてからプレビューペインを先頭側へスクロールする。
   - 確認項目: エディタスクロールに追従してプレビューが対応箇所へ移動し、逆向きの跳ね返りループが発生しないこと。逆にプレビューをスクロールするとエディタが該当行付近へ追従すること（**中央追従** ON 時も大きくズレないこと）。
   - ツールバーの **同期** ボタン（または詳細設定の **スクロール同期**）を **OFF** にしてエディタをスクロールする。
   - 確認項目: プレビューが追従しなくなり、再度 **ON** に戻すと同期が再開すること。
   - プレビュー内の見出しや段落をクリックする（テキストをドラッグ選択した場合およびリンク／コードブロックの **コピー** ボタンをクリックした場合とも比較する）。
   - 確認項目: 見出しや段落の通常クリックでエディタの対応ソース行へジャンプ（折りたたみ内なら自動展開）し、プレビュー側がクリック位置から勝手に跳ね上がらないこと。一方、テキスト選択ドラッグやリンク・**コピー** ボタンのクリックではエディタへ誤ジャンプしないこと。
6. **狭幅モバイル（360×640 / 320×568・タッチ有効）・標準 44px・ダークモード・印刷プレビュー**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードで **メニュー** → **表示** → **詳細設定** を展開し、さらに **その他** → **集中** で Zen モードへ入る。
   - 確認項目: 詳細設定展開時の表示設定バーが横溢れゼロで画面内縦スクロールに収まり、Zen モード解除ボタンがコンパクト表示（**集中解除**・高さ 40px 未満）となり、検索パネル展開時も重なりやタップ遮蔽がないこと。レイアウトを **標準** に切り替えると解除ボタンが 44px 以上のタッチターゲットへ復帰すること。
   - ダークモードでの視認性および印刷プレビュー（`@media print`）で Zen モード中・読書幅設定中・分割表示中でも UI 解除ボタンやリサイズハンドルが出力されず、タイトル・本文（分割時はプレビュー）が欠損なく印刷されること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{App,EditorBridge,I18n,Markdown,OfflineSync,Shortcuts,View}.hs`、`src/client/web/{browser-bridge.js,editor-entry.js,editor-extensions.js,macro-engine.js,shortcut-keymap.js,styles.css}`、`e2e/tests/26-m48-display-zen-split-sync.spec.mjs` の変更時。

---

### MT-63: 縦書きプレビュー表示（`writing-mode: vertical-rl`）・縦中横・ホイール補助・分割同期方針・縦書きスタンドアロン HTML 出力（M49）

**確認したいこと**: Markdown プレビュー（`ModePreview` / `ModeSplit`）で横書き／縦書き（`writing-mode: vertical-rl`）をツールバーの **縦書き** ボタンまたはヘッダ **表示** → **詳細設定** の **プレビュー組版** から切り替え・リロード永続化できること、ルビ・傍点・2 桁半角数字および 2 文字感嘆符／疑問符（`!?` / `!!` 等）の縦中横（`<span class="tt-md-tcy">`）が正しく描画され 3 桁以上・英字隣接・小数／桁区切り・コード・GFM テーブル・ルビ読み仮名（`<rt>`）へ誤適用されないこと、PC 縦マウスホイールで右から左へ滑らかに横スクロールでき（コード・テーブル等の内部縦スクロール可能アイランドやピンチズーム `Ctrl`/`Meta` には非干渉）、`ModeSplit` の縦書き中は連続スクロール同期が安全に自動一時停止（**同期** ボタン無効化・横書き復帰時に元設定復元）される一方でプレビュー要素クリックジャンプが引き続き機能すること、ダークモード・読書幅・印刷プレビュー（`@media print`）・狭幅モバイル（360×640 / 320×568・コンパクト／標準 44px）で崩壊しないこと、および形式変換エクスポートモーダルから縦書きスタンドアロン HTML（ルビ・傍点・縦中横・テーブル／コード水平アイランド・ダークモード印刷対応・外部依存ゼロ）を出力・閲覧できること。

**手順**:
1. **縦書きプレビュー切替・縦中横・ルビ／傍点・水平アイランド・PC ホイール補助**:
   - PC 広幅（例: 1280×800）でルビ（`｜銀河《ぎんが》`）・傍点（`《《決戦》》`）・2 桁数字（`12`, `99`）・`!?`/`!!`・除外例（`2026`, `v12`, `12.5`, `!!!`, インライン `` `42` ``）・引用・フェンスドコードブロック・GFM テーブル・複数段落を含む Markdown 文書を開き、**プレビュー** モードへ切り替える。
   - ツールバーの **縦書き** ボタンをクリックする（または **表示** → **詳細設定** → **プレビュー組版** で **縦書き** を選択する）。
   - 確認項目: プレビュー領域が右から左へ進む縦書き（`writing-mode: vertical-rl`）へ切り替わり、`12`・`99`・`!?`・`!!` が縦中横で横並び表示される一方、`2026`・`v12`・`12.5`・`!!!`・コード・テーブル・`<rt>` ルビ読みは縦中横化されないこと。ルビ・傍点が右側へ正しく組版され、コードブロックと GFM テーブルは横書きアイランド（`horizontal-tb`）として崩れず表示されること。
   - 縦書きプレビュー上で PC マウスの縦ホイールを下方へ回転させる。
   - 確認項目: 読み進め方向（右から左）へ滑らかに横スクロールでき、縦に長いコードブロック／テーブル上でホイールした場合は内部縦スクロールが優先されること。
2. **読書幅・ダークモード・印刷プレビュー・リロード永続化**:
   - **表示** → **詳細設定** から **本文幅** を **読書幅** に切り替え、続いて **テーマ** を **ダーク** に切り替えて確認し、印刷プレビュー（`@media print`）を開く。
   - 確認項目: 読書幅では縦書き 1 行の高さが読みやすい上限（最大 `40rem`）に中央収まりし、ダークモードで十分な視認性が保たれ、印刷プレビューではヘッダ・ツールバーが出力されず縦書き本文が白背景・黒文字で出力されること。
   - **テーマ**・**本文幅** を元に戻し、文書を保存してブラウザを再読み込み（F5）する。
   - 確認項目: 再読み込み後も **縦書き** 設定が維持されていること。
3. **分割表示（`ModeSplit`）の同期方針・クリックジャンプ・横書き復帰**:
   - **縦書き** が有効な状態で **分割** モードへ切り替える。
   - 確認項目: ツールバーの **同期** ボタンが無効化（`disabled`・ツールチップで一時停止中を案内）され、エディタをスクロールしても縦書きプレビューの横スクロール位置が誤追従しないこと。一方、縦書きプレビュー内の後半見出しや段落をクリックするとエディタが対応行へジャンプすること。
   - **縦書き** ボタンを再度クリックして横書きへ戻す。
   - 確認項目: プレビューが横書きへ戻り、**同期** ボタンが即座に有効化されて元のスクロール同期 ON/OFF 設定が復元されること。
4. **縦書きスタンドアロン HTML 出力（Markdown / プレーンテキスト）**:
   - ツールバー（または **その他** メニュー）から **形式変換出力** を開き、出力形式を **スタンドアロン HTML (.html / ルビ・傍点対応)**、**HTML の書字方向** を **縦書き（小説・日本語文芸向け）** に選択して **変換してダウンロード**（または **変換結果をコピー**）を実行する。
   - ダウンロードした `.html` ファイルをブラウザで直接開く（ライト／ダーク OS 配色および印刷プレビューも確認）。
   - 確認項目: 外部リソース・`<script>` なしで縦書き（`writing-mode: vertical-rl`）・縦中横・ルビ・傍点・スクロール可能な水平コード／テーブルアイランドが正しく表示され、ダークモード OS からの印刷でも白背景・高コントラストの黒文字（引用含む）で出力されること。
5. **狭幅モバイル（360×640 / 320×568・タッチ有効）・コンパクト＆標準 44px**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードで **プレビュー** を開き、ツールバーの **縦書**（コンパクト表記）をタップして縦書きへ切り替える。あわせて **メニュー** → **表示** で表示設定バーを開いた状態も確認する。
   - 確認項目: ページ全体の横溢れゼロのままプレビューペイン内だけで右→左の横スクロールができ、表示設定バー展開時も縦書きプレビューの下端がクリップされず、テーブル／コードブロックが画面幅内に収まること。レイアウトを **標準** に切り替えると **縦書き** ボタンが 44px 以上のタッチターゲットへ復帰すること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{App,FileTransfer,I18n,Markdown,OfflineSync,View}.hs`、`src/client/web/{browser-bridge.js,styles.css}`、`e2e/tests/27-m49-vertical-preview-and-html-export.spec.mjs` の変更時。

---

### MT-64: 文書クイックスイッチャーとコマンドパレット全面拡張（M50）

**確認したいこと**: 認証済みの任意画面（文書未選択時およびモバイル文書一覧画面を含む）から、文書クイックスイッチャー（既定 `Ctrl+Alt+K` / `Cmd+Option+K`・ヘッダ／一覧／空エディタの **クイック切替** ボタン）および拡張コマンドパレット（既定 `Ctrl+Shift+P` / `Cmd+Shift+P`・ヘッダ／ツールバー／空エディタの **コマンド** ボタン）を起動でき、ブラウザ標準印刷（`Ctrl+P` / `Cmd+P`）を奪わないこと（かつ M31 ショートカット設定から `Mod+P` 等へ任意変更可能なこと）、タイトル・フォルダ・タグの複数語／ファジー検索と MRU（最近開いた文書／最近実行したコマンド）優先表示・IME 変換中保護・キーボード選択（`ArrowDown` / `ArrowUp` / `Enter` / `Escape`）・未保存確認モーダル・オフラインキャッシュ切替・M25 URL 同期・全アプリ操作（印刷含む）・拡張コマンド・個別マクロスロット直接実行・WAI-ARIA 1.2 combobox/listbox・狭幅モバイル（360×640 / 320×568・コンパクト／標準 44px）が一貫して動作すること。

**手順**:
1. **文書未選択状態での起動・WAI-ARIA 1.2・無効コマンド保護・グローバル操作実行**:
   - PC 広幅（例: 1280×860）で複数文書（フォルダ・タグ付き）がある状態で文書未選択（ホーム画面）を開く。
   - 確認項目: ヘッダに **クイック切替**・**コマンド**、サイドバー一覧ヘッダに **クイック切替**、空エディタ領域に **クイック切替**・**コマンド** ボタンが表示されていること。
   - `Ctrl+Shift+P`（macOS は `Cmd+Shift+P`）を押して拡張コマンドパレットを開く。
   - 確認項目: 検索入力欄へ自動フォーカスされ、`role="combobox"`・`aria-expanded="true"`・`aria-controls="tt-command-palette-listbox"`・`aria-activedescendant="tt-palette-opt-0"` および候補件数ライブ通知（例: `39 件の候補`）が設定されていること。
   - 検索欄に `現在の文書を印刷` と入力して `Enter` を押す。
   - 確認項目: 文書未選択のため該当候補が無効表示（`aria-disabled="true"`）かつアクティブ枠が維持され、`Enter` を押しても誤実行されずパレットが開いたまま留まること。
   - 続いて `配色テーマ` と入力して `Enter` を押す。
   - 確認項目: パレットが閉じて配色テーマがライトへ切り替わり、直後に `Ctrl+Shift+P` を再起動すると「配色テーマを切替」が **最近** バッジ付きで先頭に表示されること（確認後、テーマを元に戻す）。
2. **文書クイックスイッチャー（複数語／ファジー検索・0 件表示・IME 保護・MRU・未保存確認・M25 URL 同期）**:
   - `Ctrl+Alt+K`（macOS は `Cmd+Option+K`）を押す（またはパレット上部の **文書切替** タブを押す）。
   - 確認項目: タイトル・フォルダ・タグの複数語（例: `novel 星`）で絞り込まれ、件数表示が一致件数へ即時更新され、文字入力後も先頭候補のアクティブハイライトが消えないこと。一致 0 件クエリ入力時は空案内メッセージが表示され `aria-expanded="false"` となること。
   - 日本語 IME で変換候補を確定する際の `Enter` で誤って文書遷移しないこと、通常の `ArrowDown` / `ArrowUp` / `Enter` で文書へ切り替わりブラウザ URL が `/documents/<docId>` へ同期することを確認する。
   - 2 件以上の文書を順に開いたあと再度 `Ctrl+Alt+K` を開く。
   - 確認項目: 現在開いている文書が **現在**・**最近** バッジ付きで最上位、直前に開いた文書が **最近** バッジ付きで 2 番目に並ぶこと。
   - 開いている文書を未保存状態へ編集したうえで `Ctrl+Alt+K` から別文書を選ぶ。
   - 確認項目: 「未保存の変更があります」の確認モーダルが表示され、**キャンセル** で編集内容が保護されること。
3. **アプリ主要操作・同梱拡張・個別マクロスロット直接実行・オフライン切替**:
   - 文書を開いた状態で `Ctrl+Shift+P` を開き、`縦書き`・`アウトライン`・`現在の文書を印刷`・同梱拡張コマンド（例: `行末空白の除去`）を順に検索して `Enter` で実行する。
   - 確認項目: 縦書きプレビュー切替、ライブアウトライン開閉、パレット閉鎖後のブラウザ印刷ダイアログ起動、および同梱拡張コマンドの本文反映と MRU 先頭昇格がいずれも動作すること（またブラウザ標準の `Ctrl+P` / `Cmd+P` もそのまま印刷として機能し、必要に応じて MT-45 のショートカット設定から「文書クイックスイッチャー」を `Mod+P` 等へ変更できること）。
   - キーボードマクロを 1 件録画して **マクロ管理** から名前付きスロット（例: `挨拶定型文`）として保存したうえで `Ctrl+Shift+P` を開き、スロット名で検索して `Enter` を押す。
   - 確認項目: 「マクロ実行: 挨拶定型文」が直接 1 回再生されて本文へ反映され、次回パレット起動時にコマンド MRU で先頭へ表示されること。
   - ブラウザをオフライン（DevTools の Offline 等）へ切り替え、`Ctrl+Alt+K` からキャッシュ済み文書（**オフライン** バッジ付き）を選択する。
   - 確認項目: オフラインのまま対象文書へ切り替わり本文が閲覧できること。
4. **狭幅モバイル（360×640 / 320×568・タッチ有効）・コンパクト＆標準 44px**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードで文書一覧ヘッダの **クイック切替** を 1 タップして起動し、さらにヘッダの **メニュー** → **コマンド** からも起動する。
   - 確認項目: PC キーボードヒントは非表示となり、画面幅内に横溢れゼロ（`scrollWidth <= clientWidth`）かつ縦方向も `dvh` 内に収まり、既に開いていた文書を一覧からクイックスイッチャーで再選択してもエディタ復帰と `/documents/<docId>` URL 同期が行われること。
   - レイアウト密度を **標準** に切り替えてパレットを開く。
   - 確認項目: モード切替タブおよび候補ボタンが 44px 以上のタッチターゲットを維持すること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{QuickPalette,Shortcuts,EditorBridge,I18n,App,View}.hs`、`src/client/web/{shortcut-keymap.js,macro-engine.js,editor-entry.js,browser-bridge.js,styles.css}`、`e2e/tests/28-m50-quick-switcher-and-command-palette.spec.mjs` の変更時。

---

### MT-65: ピン留め・折りたたみフォルダ階層ツリー表示・文書複製機能（M51 / M60・M61 整合）

**確認したいこと**: 既存 v7 SQLite DB から v8（`is_pinned`）へ自動移行され、サイドバー行・エディタツールバー・コマンドパレットから文書のピン留め／解除ができること（編集中ドラフト・`revision`・`updated_at` を破壊せず、全 6 並び順およびリロード・クイックスイッチャーでピン留め優先となり、ゴミ箱移動で自動解除・ゴミ箱内ピン禁止 409 となること）、サイドバーの折りたたみフォルダ階層ツリー（全画面幅で既定折りたたみの **絞込** トグル内に統合された `role="tree"`・重複フォルダ `<select>` 廃止・中間親フォルダ補完・直下／配下合算件数・「配下フォルダも含む」連動・開閉トグル・「未分類 (ルート)」絞り込み・ゴミ箱タブ件数連動）およびオンライン／オフライン双方での文書複製（本文・形式・フォルダ・タグ引き継ぎ、`is_pinned = false`、未保存変更確認ガード）が一貫動作し、モバイル狭幅（360×640 / 320×568・コンパクト／標準 44px）で崩れないこと。

**手順**:
1. **フォルダ階層ツリー・開閉・件数・未分類（ルート）絞り込み**:
   - PC 広幅（例: 1280×860）でルート未分類文書 1 件、および入れ子フォルダ（例: `novel/part1`, `novel/part2`）に属する文書各 1 件を作成する。検索行右端の **絞込 ▸** をクリックして詳細フィルタ領域を展開する。
   - 確認項目: サイドバーにフォルダ階層ツリー（`role="tree"`）が表示され（重複するフォルダ `<select>` は表示されない）、直接文書を持たない中間親フォルダ `novel` が配下合計件数 `2` で自動補完され、配下に `part1 (1)`・`part2 (1)` が階層表示されること。
   - `novel` の展開トグルボタン（`▾`）をクリックして折りたたみ、再度クリックして展開する。
   - 確認項目: 折りたたみ時に子フォルダ `part1` / `part2` が非表示（`aria-expanded="false"`）となり、再展開で復帰すること。
   - `novel` を選択し、「配下フォルダも含む」のチェックを外してから再度オンにする。
   - 確認項目: チェックを外すと `novel` の件数バッジが直下件数 `0` へ切り替わり一覧も 0 件表示となり、再度オンにすると `2` 件へ復帰すること。
   - ツリー内の **未分類 (ルート)** を選択する。
   - 確認項目: ツリー内の **未分類 (ルート)** が選択状態（`aria-current="true"`）となり、フォルダ未設定のルート文書のみが表示されること（確認後 **すべて** へ戻す）。
2. **ピン留め・ピン留め優先並び替え・未保存編集保護・ゴミ箱連動**:
   - 並び順を **タイトル昇順** に切り替えたうえで、タイトルが辞書順で後ろの文書（例: `ZZZ ...`）のサイドバー行右側にある **…**（文書の操作メニュー）アイコンボタンをクリックし、展開メニューから **ピン留め** を選択する。
   - 確認項目: トースト通知が表示され、メニューが自動で閉じて対象行に左側の強調枠と **…** ボタン左隣の塗りつぶしピンアイコンボタンが付与され（冗長な「ピン留め」テキストバッジは出ない）、タイトル昇順のまま一覧の最上位へ移動すること。ページ再読み込み（F5）後もピン留め状態と先頭固定が維持されること。
   - ピン留め済み文書を開いて未保存の編集を加えた状態で、ツールバーの **ピン解除** およびコマンドパレット（`Ctrl+Shift+P` → `現在の文書をピン留め／解除`）でトグルする。
   - 確認項目: 未保存の編集内容や未保存ステータス（`未保存`）が一切失われず、リビジョン番号も増えずにピン状態のみ切り替わること。
   - 別のピン留め済み文書をゴミ箱へ移動し、**ゴミ箱** タブを開く。
   - 確認項目: ゴミ箱タブのフォルダ階層ツリーにゴミ箱内文書の件数が反映され、ゴミ箱行からはピン留めが解除されてピンアイコン／**…** 操作メニューが表示されないこと（復元・完全削除のみ表示）。
3. **文書複製（オンライン・未保存確認ガード・オフライン）**:
   - ピン留め済み文書を未保存編集した状態でツールバーの **複製**（またはコマンドパレットの `現在の文書を複製`）を実行する。
   - 確認項目: 「未保存の変更があります」の確認モーダルが表示され、**変更を破棄して移動** で元文書の本文・形式・フォルダ・タグを引き継ぎタイトル末尾に ` のコピー` を付与した新規文書が作成・選択され、複製直後のピン留め状態は OFF（`ピン留め` 未押下）となること。
   - サイドバー行右側の **…** 操作メニュー内の **複製** からも他文書が即座に複製できることを確認する。
   - ブラウザをオフライン（DevTools の Offline 等）へ切り替え、キャッシュ済み文書に対して **複製** を実行したあとオンラインへ復帰する。
   - 確認項目: オフライン時はローカル新規文書（`local-*`）として即座に複製・編集可能となり、オンライン復帰後に自動同期されて正規 ID へ昇格すること。あわせてオフライン時のピン留め切替もオンライン復帰時に同期され、同時編集競合時は 3-way マージモーダルのメタデータ欄でピン留め状態を選択解決できること。
4. **狭幅モバイル（360×640 / 320×568・タッチ有効）・コンパクト＆標準 44px・ダークモード**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードで文書一覧を開く。
   - 確認項目: 既定で詳細フィルタおよびフォルダ階層ツリーが折りたたまれて上部クロームが省スペース（165px 以下）を維持し、展開時も 360px / 320px ともに横溢れゼロ（`scrollWidth <= clientWidth`）、行右側のピンアイコン／**…** メニューボタンがコンパクト表示（40px 未満）であること。
   - レイアウト密度を **標準** に切り替え、検索行右端の **絞込 ▸** をタップしてフォルダ階層ツリーを展開する。
   - 確認項目: **絞込** トグルボタン、フォルダ階層ツリーの各行・開閉トグルボタンおよび一覧行のピンアイコン／**…** メニューボタンがいずれも 44px 以上のタッチターゲットを維持し、ダークモードでもピンアイコン・メニュー・ツリー選択枠の視認性が保たれること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Document,Api}.hs`、`src/server/src/TamaTsuzura/Server/{Storage,Storage/Schema,Api,App}.hs`、`src/client/src-core/TamaTsuzura/Client/{FolderTree,Api,OfflineSync,QuickPalette,I18n,App,View}.hs`、`src/client/web/{browser-bridge.js,styles.css}`、`scripts/test-live-api.py`、`e2e/tests/29-m51-pin-folder-tree-duplicate.spec.mjs` の変更時。

---

### MT-66: JSON バックアップ復元インポートとフォルダ階層 ZIP 一括エクスポート（M52）

**確認したいこと**: 既存のサイドバー **一括保存**（JSON 全件出力）を維持したまま、サイドバーの **復元・ZIP** ボタンおよびコマンドパレット（`バックアップ復元・ZIP 一括出力を開く`）から統一モーダルを起動でき、（1）フォルダ階層と YAML Frontmatter（タイトル・形式・フォルダ・タグ・ピン留め・作成/更新日時）を保持し OS 予約文字サニタイズ・同名連番化（`-2.md`）を備えたクライアント側ストリーミング ZIP 一括出力（稼働中全文書／現在絞込条件の切替、進捗・キャンセル、オフライン対応）、および（2）`tamatsuzura-backup-*.json`（M51 以前の `is_pinned` 省略形式を含む `version: 1`）の厳格検証・事前プレビュー・衝突処理選択（すべて新規作成／重複スキップ）・CGI 安全な直列復元（進捗・キャンセル・クォータ到達時の安全中断レポート・オフライン `local-*` 復元→自動同期）が動作し、モバイル狭幅（360×640 / 320×568・コンパクト／標準 44px）およびダークモードで崩れないこと。

**手順**:
1. **フォルダ階層 ZIP 一括エクスポート（全稼働中文書＆現在絞込条件・展開確認）**:
   - PC 広幅（例: 1280×860）で、入れ子日本語フォルダ（例: `小説/第一章`）に同一タイトルの Markdown 文書を 2 件（うち 1 件をピン留め・タグ付与）、別フォルダ（例: `メモ`）にプレーンテキスト文書を 1 件作成する。
   - サイドバー一覧ヘッダに既存の **一括保存** と並んで **復元・ZIP** ボタンが表示されていることを確認し、**復元・ZIP** をクリックする。
   - **稼働中のすべての文書** を選んだ状態で **ZIP を出力** をクリックする。
   - 確認項目: `tamatsuzura-archive-YYYY-MM-DD.zip` がダウンロードされ、OS 標準アーカイバまたは `unzip` / Python `zipfile` で文字化けなく展開できること。展開先に `小説/第一章/<タイトル>.md` と `小説/第一章/<タイトル>-2.md`（重複連番）および `メモ/<タイトル>.txt` が生成され、各ファイル冒頭に正しい YAML Frontmatter（`title`, `format`, `folder`, `tags`, `is_pinned`, `created_at`, `updated_at`）と本文が含まれること。
   - モーダルを閉じて検索行右端の **絞込 ▸** を展開し、フォルダ階層ツリーで `メモ` のみに絞り込んだうえで、`Ctrl+Shift+P`（コマンドパレット）から **バックアップ復元・ZIP 一括出力を開く** を実行し、**現在の絞込条件に一致する文書** を選んで **ZIP を出力** する。
   - 確認項目: 展開した ZIP に `メモ/<タイトル>.txt` のみ含まれること。
2. **JSON バックアップ出力→復元インポート往復・不正ファイル拒否・衝突選択・クォータ／オフライン対応**:
   - フォルダフィルタを解除し、サイドバーの **一括保存** から `tamatsuzura-backup-YYYY-MM-DD.json` をダウンロードする。
   - **復元・ZIP** モーダルを開き、まず不正 JSON または未知バージョン（例: `{"version":999,"documents":[]}`）の `.json` ファイルを選択する。
   - 確認項目: モーダル内にエラーアラートが表示され、既存文書へ一切影響しないこと。
   - 次に先ほど出力した正常なバックアップ JSON ファイルを選択する。
   - 確認項目: 事前プレビュー（総件数・復元可能・作成予定・重複スキップ・検証エラー）が表示されること。衝突ポリシーを **既存の稼働中文書と重複するエントリをスキップ** へ切り替えると全件が重複スキップ扱いとなり **復元を実行** が無効化されること。
   - 対象文書のうち 1 件をゴミ箱へ移動して完全削除したうえでモーダルを閉じて再度開く。
   - 確認項目: モーダル再オープン時に既存文書一覧が自動再取得され、**重複スキップ** のまま作成予定が `1件` に更新されること。**復元を実行 (1件)** を押すと結果レポートに `作成 1 / 重複スキップ 2 / 失敗 0` が表示され、削除した文書がタイトル・本文・形式・フォルダ・タグを維持して復元されること。
   - 衝突ポリシーを **すべて新規文書として取り込む** へ切り替えて **復元を実行** する。
   - 確認項目: 全件が新規文書として直列作成され、ピン留めしていた文書は `is_pinned = true`・フォルダ・タグ・本文・形式を保持した状態で復元されること。
   - （任意・オフライン／クォータ検証）ブラウザをオフライン（DevTools の Offline）に切り替えて ZIP 出力および JSON バックアップ復元を実行したあとオンラインへ復帰する。また管理設定で `MAX_DOCUMENTS_PER_USER` を低い上限にしたローカル環境で上限超過件数の JSON を復元する。
   - 確認項目: オフライン時はローカルキャッシュ／未同期保存から ZIP 出力でき、復元文書は `local-*` として作成されてオンライン復帰後にピン留め状態を含め自動同期されること。サーバクォータ到達時は残りのリクエストを送信せず安全中断し、作成済み件数・未処理件数・サーバ上限メッセージを含む部分成功レポートが表示されること。
3. **狭幅モバイル（360×640 / 320×568・タッチ有効）・コンパクト＆標準 44px・ダークモード**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードでサイドバーの **復元・ZIP** ボタンをタップしてモーダルを開く。
   - 確認項目: サイドバーおよびモーダル内ともに横溢れゼロ（`scrollWidth <= clientWidth`）であること。
   - レイアウト密度を **標準** に切り替えてモーダルを開く。
   - 確認項目: ラジオ選択肢（`.tt-backup-radio-option`）および実行ボタンが 44px 以上のタッチターゲットを維持し、ダークモードでもカード枠・進捗バー・警告／成功レポートのコントラストが保たれること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{BackupZip,FileTransfer,QuickPalette,I18n,App,View}.hs`、`src/client/web/{zip-writer.js,browser-bridge.js,styles.css}`、`scripts/build-wasm.sh`、`e2e/tests/30-m52-backup-restore-and-zip-export.spec.mjs` の変更時。

---

### MT-67: 保存前差分確認（Diff before Save）・文字／単語単位インライン差分・Side-by-Side 比較・行番号ガター・コンテキスト行数切替（M53）

**確認したいこと**: 未保存変更がある状態でツールバーの **差分確認** ボタン（狭幅では `その他` メニュー内）またはコマンドパレット（`保存前の差分を確認`）から「保存前の変更差分」モーダルを起動でき、（1）直近保存版 vs 現在の未保存ドラフトのメタデータ変更（タイトル・形式・フォルダ・タグ）・追加／削除行数サマリ・日本語文字／ASCII 英数字単語単位のインライン `<mark>` ハイライト・旧/新 1 始まり行番号ガター・コンテキスト行数切替（`0 / 3 / 5 / 10 / 20 / 全文表示`）および広幅 Side-by-Side／Unified 切替を確認したうえでモーダル内からそのままオンライン／オフライン直接保存できること、（2）リビジョン履歴（**差分**・**2版比較** タブ）へ同一のインライン差分・行番号ガター・Side-by-Side 切替および `GET /api/documents/{id}/revisions/compare?context=...`（`0..50`、既定 `3`）のコンテキスト行数切替が適用されること、（3）409 競合の 3-way マージモーダルでローカル／サーバ競合ブロックに文字／単語単位インラインハイライト（`<mark class="tt-merge-inline-ours">` / `tt-merge-inline-theirs`）が表示されること、ならびに（4）PC コンパクト表示およびモバイル狭幅（360×640 / 320×568）で Side-by-Side が Unified へ自動フォールバックし横溢れゼロ・標準 44px タッチターゲット・ダークモードコントラストを維持すること。

**手順**:
1. **保存前差分確認モーダル（オンライン・メタデータ差分・インライン強調・コンテキスト切替・Side-by-Side・直接保存）**:
   - PC 広幅（例: 1280×860）で 10 行以上の日本語・英語混在文書（例: 6 行目に `吾輩は猫である。名前はまだ無い。英語の brown fox を確認する。`）を作成して保存する。
   - 確認項目: 未変更状態ではエディタツールバーの **差分確認** ボタンが無効化されていること。
   - タイトルを変更し、6 行目を `吾輩は黒猫である。名前はもうある。英語の red fox を確認する。` へ編集して **差分確認** をクリックする。
   - 確認項目: 「保存前の変更差分」モーダルが開き、タイトル変更サマリおよび `+1 行` / `-1 行` が表示され、Unified 表示の旧／新行番号ガターに `6`、削除行に `まだ無い`・`brown`、追加行に `黒`・`もうある`・`red` のインライン `<mark>` 強調が付くこと。
   - コンテキスト行数セレクトを **変更のみ (0行)** と **全文表示** へ切り替える。
   - 確認項目: `0` 選択時は未変更コンテキスト行が 0 行、**全文表示** では前後すべての未変更行（10 行）が表示されること。
   - 表示切替ボタンで **並べて比較**（Side-by-Side）へ切り替える。
   - 確認項目: 「変更前」「変更後」2 カラム構成で左右それぞれの行番号ガターとインライン `<mark>` が表示されること。
   - モーダル内の **この内容で保存** をクリックする。
   - 確認項目: モーダルが閉じてトースト通知「文書を保存しました」が表示され、ステータスバーが `r2` へ進み、変更後タイトル・本文がサーバへ保存されること。
2. **リビジョン履歴（差分・2版比較）とコンテキスト行数 API・デスクトップコンパクト自動フォールバック**:
   - ツールバーの **履歴** → **差分** タブを開く。
   - 確認項目: 直前に選択した Side-by-Side 表示が引き継がれ、行番号ガターとインラインハイライトが表示され、**統合 (Unified)** への切替も行えること。
   - **2版比較** タブへ切り替え、コンテキスト行数セレクトを `3` → `0` → `10` へ変更する。
   - 確認項目: `GET /api/documents/{id}/revisions/compare?...&context=0` / `context=10` が再取得され、表示される未変更コンテキスト行数が `0` 行／全 `10` 行へ切り替わること。
   - **並べて比較** 選択中に表示設定のレイアウト密度を **コンパクト** へ切り替える。
   - 確認項目: 自動的に Unified 表示へフォールバックし、**並べて比較** ボタンが無効化されフォールバック案内注記が表示されること（**自動** へ戻すと Side-by-Side へ復帰すること）。
3. **オフライン保存前差分（コマンドパレット起動・直接オフライン保存）と 3-way マージインライン強調**:
   - ブラウザをオフライン（DevTools の Offline）へ切り替え、6 行目の `黒猫` を `茶猫` へ編集して `Ctrl+Shift+P`（コマンドパレット）から **保存前の差分を確認** を実行する。
   - 確認項目: モーダルにオフライン中の案内と **この内容でオフライン保存** ボタンが表示され、クリックで未同期保存キュー（`未同期 1件`）へ積まれること。
   - 別タブまたは API からサーバ側 6 行目の `黒猫` を `白猫` へ更新したうえでオンラインへ復帰し、409 競合バナーから **3-way マージで解決** を開く。
   - 確認項目: 競合ブロックのローカル側で `茶`、サーバ側で `白` がそれぞれインラインハイライトされ、通常どおりマージ解決して保存できること。
4. **狭幅モバイル（360×640 / 320×568・タッチ有効）・自動フォールバック・標準 44px・ダークモード**:
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードで未保存変更を作り、ツールバーの **その他** → **差分確認** をタップする。
   - 確認項目: Side-by-Side は無効化され Unified 表示へ自動フォールバックし、インラインハイライトと行番号ガターが表示され、360px・320px ともに画面およびモーダル内の横溢れゼロ（`scrollWidth <= clientWidth`）であること。
   - レイアウト密度を **標準** に切り替えてモーダルを開く。
   - 確認項目: 保存ボタン・コンテキストセレクト・表示モード切替ボタンがいずれも 44px 以上のタッチターゲットを維持し、ダークモードでも削除／追加のインラインハイライト文字コントラストが明瞭に視認できること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{InlineDiff,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Revision}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,QuickPalette,I18n,App,View}.hs`、`src/client/web/styles.css`、`docs/api/openapi.yaml`、`scripts/test-live-api.py`、`e2e/tests/31-m53-diff-before-save-inline-and-sbs.spec.mjs` の変更時。

---

### MT-68: ユーザー設定・ショートカット・マクロ・カーソル位置のマルチ端末サーバ同期・端末分離・JSON 入出力（M54）

**確認したいこと**: （1）未ログイン状態のゲスト表示設定（テーマ・レイアウト密度）が `localStorage` に保持され Wasm 起動前の FOUC 防止が維持されること、（2）同一アカウントでログインした 2 つの独立ブラウザ／端末（例: PC 広幅 1280×860 とモバイル 360×640 タッチ）間で、共通表示設定（11 項目）・拡張機能設定（有効化＆パラメータ）・カスタムショートカット・キーボードマクロスロット・文書別目標文字数・文書別カーソル／スクロール位置が `GET/PUT /api/auth/preferences` および `GET/PUT /api/auth/preferences/cursors` を通じて安全に同期されつつ、端末固有 8 項目（レイアウト密度・モバイル操作バー配置・サイドバー折りたたみ・分割比率・補助バー／拡張バー折りたたみ・表示同期トグル・文書ごとの表示モード記憶）は別端末へ誤波及しないこと、（3）詳細表示設定の **表示設定を同期** およびアカウント設定モーダル内「設定・カーソル位置のマルチ端末同期」の **この端末で共通表示設定を同期** を **この端末のみ** に切り替えると表示設定のみ端末独立化でき、**同期済み** バッジおよび手動 **今すぐ同期** ボタンが整合動作すること、（4）マクロ管理モーダルおよびショートカットモーダルから JSON 定義ファイルのエクスポート／インポート往復が行え、不正 JSON・種別不一致ファイル・256 KiB 超過ファイルが安全に拒否されること、（5）明示的ログアウト（M33）時に認証済みユーザーの設定・カーソル位置・キャッシュが完全消去され表示設定が未ログインゲスト基準へ自動復帰すること、ならびに（6）360×640 / 320×568 コンパクト横溢れゼロ・標準 44px タッチターゲット・ダークモードコントラスト・既存 SQLite v8→v9 自動移行およびユーザー／文書完全削除時 `ON DELETE CASCADE` が成立すること。

**手順**:
1. **未ログインゲスト表示設定と Wasm 起動前 FOUC 防止**:
   - 未ログイン状態のログイン画面でヘッダの **表示** パネルを開き、テーマを **ライト**、レイアウト密度を **コンパクト** へ変更してリロードする。
   - 確認項目: ログイン画面では **表示設定を同期** や同期状態バッジが表示されず、リロード直後（Wasm 起動前）から `data-theme="light"`・`data-layout-density="compact"` が即時適用されて FOUC が発生しないこと。
2. **2 端末間（PC 広幅＋モバイル狭幅タッチ）のマルチ端末同期と端末固有設定の非汚染**:
   - ブラウザ A（PC 広幅 1280×860）でアカウント登録またはログインし、長文文書を作成して 35 行目付近へカーソル・スクロールを移動した状態で保存する。
   - ブラウザ A で以下を設定する:
     - 表示設定 → **詳細設定** で文字サイズ **大**・行間 **広め**・本文幅 **読書幅**（端末共通）、レイアウト密度 **標準**（端末固有）へ設定。
     - 拡張機能パネルで **テキスト変換** を有効化。
     - ショートカット一覧モーダルで **カスタマイズ** へ切り替え、**太字** に別キー（例: `Ctrl+Alt+J`）を割り当て。
     - マクロを 1 件録画し、マクロ管理モーダルで名前付きスロット（例: `定型挨拶`）として保存。
   - 別のプロファイル／コンテキストのブラウザ B（モバイル狭幅 360×640・タッチ有効）で、まず表示設定のレイアウト密度を **コンパクト**、操作バー配置を **下部（右手）** へ設定してから同一アカウントでログインする。
   - 確認項目: ブラウザ B に文字サイズ **大**・行間 **広め**・本文幅 **読書幅**・`テキスト変換` 有効化・カスタムショートカット・名前付きマクロ `定型挨拶`・対象文書の 35 行目付近カーソル位置が自動同期される一方、ブラウザ B のレイアウト密度（**コンパクト**）と操作バー配置（**下部（右手）**）はブラウザ A の設定で上書きされず維持されること。またブラウザ A を再読み込みしてもモバイル設定が逆流しないこと。
3. **表示設定の端末独立化（`この端末のみ`）と手動同期・アカウント設定同期セクション**:
   - ブラウザ B で詳細表示設定の **表示設定を同期**（またはアカウント設定モーダル内「設定・カーソル位置のマルチ端末同期」の **この端末で共通表示設定を同期**）を **この端末のみ** へ切り替え、テーマを **ダーク** へ変更する。
   - ブラウザ A でテーマを **ライト** へ変更し、ブラウザ B で **今すぐ同期**（または再読み込み）を実行する。
   - 確認項目: ブラウザ B のテーマは **ダーク** のまま維持されつつ、マクロや拡張機能など他の設定同期は引き続き正常動作し、同期状態バッジが **同期済み** を示すこと。
4. **マクロ／ショートカット定義の JSON エクスポート／インポート往復と異常ファイル拒否**:
   - マクロ管理モーダルで **JSON エクスポート** を実行して `tamatsuzura-macros-*.json` を保存し、スロットを削除してから **JSON インポート** で同ファイルを読み込む。
   - ショートカットモーダルでも **JSON エクスポート** → **すべて既定に戻す** → **JSON インポート** を実行する。
   - さらにマクロ管理モーダルへショートカット用 JSON（種別不一致）および構文破損 JSON、ショートカットモーダルへマクロ用 JSON をそれぞれ読み込ませる。
   - 確認項目: 正常 JSON ではマクロ名／操作手順およびカスタムショートカット割り当てが完全復元されサーバへ再同期されること。種別不一致・不正 JSON・256 KiB 超過ファイルはモーダル内エラーアラートで拒否され既存定義が破壊されないこと（モバイルタッチ環境でもインポート／エクスポートバーが利用でき、エラー表示後にモーダルを閉じるとクリアされること）。
5. **M33 ログアウト全消去とゲスト基準への復帰・360px/320px コンパクト＆標準 44px**:
   - ブラウザ A でログアウトし、ログイン画面の `html[data-theme]`・`data-font-size`・`data-content-width` および DevTools Application の IndexedDB（`user_ext_prefs`, `cached_templates`, `user_local_state`, `doc_cursor_positions`, `doc_view_modes`, `cached_docs`, `cached_doc_bodies`）と `localStorage`（`tamatsuzura_synced_display_prefs` / `tamatsuzura_device_layout_prefs`）を確認する。
   - 確認項目: ログアウト直後に認証済みユーザーの共通表示設定（文字サイズ大・読書幅等）が未ログインゲスト基準へ自動復帰し、IndexedDB から対象ユーザーのデータが完全消去されること。
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動** モードおよび **標準** モードで、詳細表示設定の同期行・アカウント設定の同期セクション・マクロ管理およびショートカットの JSON 入出力バーを確認する。
   - 確認項目: 360px・320px ともに画面・モーダル内の横溢れゼロ（`scrollWidth <= clientWidth`）、同期バッジが折り返して崩れないこと、**標準** モードで各ボタンが 44px 以上のタッチターゲットを維持し、ダークモードでもバッジ／エラー表示のコントラストが保たれること。
6. **（任意・ローカル／オフライン 409 マージ＆DB 移行確認）**:
   - 2 ブラウザで同時オフライン編集（A は拡張有効化、B は別マクロスロット追加）後に順次オンライン復帰させ、409 競合時の自動 3-way マージで双方の変更が消失せず統合されることを確認する。また既存 v8 SQLite DB でサーバを起動し `PRAGMA user_version = 9` への無損失移行と `tamatsuzura-admin delete-user`／文書完全削除時の `user_preferences` / `user_cursor_positions` カスケード削除を確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Preferences.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Schema,Storage/Preferences}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,OfflineSync,Macro,PrefsTransfer,FileTransfer,I18n,App,View}.hs`、`src/client/web/{browser-bridge.js,editor-entry.js,styles.css}`、`docs/api/openapi.yaml`、`scripts/test-live-api.py`、`e2e/tests/32-m54-preferences-and-cursor-sync.spec.mjs` の変更時。

---

### MT-69: 事前圧縮・コンテンツハッシュ `immutable` 配信、SW 差分更新、および Wasm 起動進捗・タイムアウト・自己復旧 UI（M55）

**確認したいこと**: （1）本番ビルド（`scripts/build-client.sh`）で全静的アセットが `esbuild` 一括 minify・12 桁コンテンツハッシュ付与・`.br`/`.gz` 事前圧縮され、Warp および Apache CGI 双方で `Accept-Encoding` に応じた `Content-Encoding: br` / `gzip`・`Vary: Accept-Encoding`・`Cache-Control: public, max-age=31536000, immutable`・正しい MIME（`.wasm` は `application/wasm`）で配信される一方、`index.html`・`sw.js` は無圧縮かつ `Cache-Control: no-cache` を維持すること、（2）`deploy_assets/setup.sh` が Node.js 非依存の純粋 bash によりサブディレクトリ `PUBLIC_URL_PATH` 展開および `.tamatsuzura-assets.manifest` を用いた旧ハッシュ・サイドカー掃除を安全に行えること、（3）Service Worker（`sw.js`）が 1 ファイルのみ更新された再デプロイ時に旧キャッシュから未変更ハッシュアセットを引き継ぐこと、（4）Wasm 起動時に `response.clone()` を使用せず進捗・起動フェーズ（ダウンロード中→初期化中→起動中）を表示し、圧縮応答時は 100% を超過しない不定進捗フォールバックで動作すること、（5）Wasm 取得失敗（HTTP 503 等）・タイムアウト・実行時致命的 Wasm クラッシュ（`WebAssembly.RuntimeError` / `WASI proc_exit(...)`）発生時にローカル IndexedDB ドラフト保護を明示した自己復旧 UI（「再読み込み」「キャッシュを消去して再起動」）が表示されて安全復旧できること、および（6）M38 バージョン情報モーダル内の **キャッシュを再構築** がインライン確認・未保存警告・オフライン遮断・IndexedDB ドラフト保持・狭幅 320px/360px 破綻ゼロを満たすこと。

**手順**:
1. **事前圧縮・`immutable` 配信と `setup.sh --dry-run` 検証**:
   - `scripts/build-server.sh`・`scripts/build-client.sh`・`scripts/package-deploy.sh` を実行し、`dist/web/` に 12 桁ハッシュ付きアセットおよび `.br`/`.gz` サイドカー（`index.html.{br,gz}` / `sw.js.{br,gz}` は不在）が生成されることを確認する。
   - 生成された `dist/tamatsuzura-deploy.tar.gz` を一時ディレクトリへ展開し、`deploy.conf.example` をコピーして `./setup.sh --dry-run` がエラーゼロで完了することを確認する（実 Apache 環境がある場合は実デプロイ後 `curl -I -H 'Accept-Encoding: br'` / `'Accept-Encoding: br;q=0, gzip'` で二重圧縮なし・`Content-Type: application/wasm`・`Vary: Accept-Encoding`・`immutable` を確認し、再デプロイで旧ハッシュと `.br`/`.gz` が自動削除されることも確認する）。
2. **ブラウザでの圧縮配信・SW 差分プリキャッシュ・起動進捗確認**:
   - ブラウザの DevTools Network パネルを開いた状態でサイトへ初回アクセス（必要に応じスロットリング `Slow 3G` を設定）し、`styles.<12hex>.css`・`styles-deferred.<12hex>.css`（低優先度 preload＋CSP 準拠 JS 有効化）・`index.<12hex>.js`・`tamatsuzura-client.<12hex>.wasm` が `Content-Encoding: br`（または `gzip`）・`Cache-Control: public, max-age=31536000, immutable` で配信され、`styles-print.<12hex>.css` は `media="print"` で非レンダーブロッキングであること、および起動画面に進捗バーとフェーズ表示（「アプリケーションをダウンロードしています...」→「WebAssembly モジュールを初期化しています...」→「エディタを起動しています...」）が 100% 超過なく表示されることを確認する。
   - DevTools Application → Cache Storage で `tamatsuzura-shell-*` にハッシュ付きアセット（`styles.<12hex>.css` / `styles-deferred.<12hex>.css` / `styles-print.<12hex>.css` の 3 分割 CSS 含む）がキャッシュされ、`index.html` / `sw.js` は `no-cache` であることを確認する。
3. **起動エラー・タイムアウト・実行時 Wasm クラッシュ自己復旧 UI の確認**:
   - DevTools の Request Blocking で `tamatsuzura-client.*.wasm` をブロックして再読み込み（または `globalThis.__TAMATSUZURA_BOOT_TIMEOUT_MS__ = 150` とスロットリングでタイムアウト再現）し、起動エラー画面に「ローカルに保存された未送信のドラフト・オフラインデータはブラウザ内（IndexedDB）に保護されており...」の案内と **再読み込み**・**キャッシュを消去して再起動** ボタンが表示されることを確認する（狭幅 360px で横溢れゼロ・ボタン高さ 44px 以上）。ブロック解除後に **再読み込み** で正常起動することを確認する。
   - 正常起動後に DevTools Console で `window.dispatchEvent(new ErrorEvent('error', { error: new WebAssembly.RuntimeError('unreachable'), message: 'WebAssembly.RuntimeError: unreachable' }))` を実行し、`#tt-recovery-overlay` が全面オーバーレイ表示され、**キャッシュを消去して再起動** で SW 解除・App Shell キャッシュ消去・再起動が完了することを確認する。
4. **バージョン情報モーダル「キャッシュを再構築」とオフライン保護・ドラフト保持**:
   - ログイン後に文書を編集（未保存状態のまま）し、ヘッダ **表示** → **バージョン情報** を開いて **キャッシュを再構築** を押下する。
   - 確認項目: インライン確認ボックスにローカルドラフト保持案内および「未保存または保存処理中の変更があります」警告が表示され、320×568 幅でもモーダルが横溢れしないこと、**キャンセル** で閉じられること。
   - ブラウザをオフラインへ切り替えて **キャッシュを再構築** → **再構築して再読み込み** を押下し、「オフラインのためキャッシュを再構築できません」と表示されてキャッシュが消去されないことを確認する。
   - オンラインへ復帰させて **キャッシュを再構築** → **再構築して再読み込み** を押下し、ページ再読み込み後も直前の未保存編集が IndexedDB に保持されていることを確認する。

**再実施が必要になる変更**: `src/client/web/{build-assets.mjs,index.html,index.js,messages.js,browser-bridge.js,sw.js,styles.css,styles-deferred.css,styles-print.css}`、`src/client/src-core/TamaTsuzura/Client/{Ffi,I18n,App,View}.hs`、`src/server/src/TamaTsuzura/Server/Static.hs`、`deploy_assets/{setup.sh,templates/htaccess.in}`、`scripts/{build-wasm.sh,build-client.sh,package-deploy.sh,test-live-api.py}`、`e2e/tests/33-m55-delivery-and-boot-recovery.spec.mjs` の変更時。

---

### MT-70: ブラウザタブタイトルへの開いている文書タイトル表示（M58）

**確認したいこと**: （1）未ログイン画面・ログイン直後の文書未選択画面・ログアウト後・ゴミ箱移動による選択解除時・狭幅モバイル（`< 900px`）で **一覧へ** 戻った画面ではブラウザタブタイトルが既定の `TamaTsuzura` となること、（2）文書を開いている間は保存済み文書タイトルを先頭に配置した `<保存済み文書タイトル> - TamaTsuzura`（タイトル空欄時は `無題 - TamaTsuzura`）が表示され、複数タブを開いてもタブバー上で文書を識別できること、（3）ゴミ箱外の文書を編集して未保存状態（本文入力直後・タイトル入力変更）になったときは保存済みタイトルを維持したまま先頭に `* ` が付与され（入力途中のタイトルへは書き換わらない）、保存・過去リビジョン復元・3-way マージ保存・別タブ更新同期で `selectedDocument` が確定更新されたタイミングで新しいタイトルへ反映されて `* ` が消えること、および（4）ゴミ箱内の読み取り専用文書を開いている間は `* ` が付かない `<保存済み文書タイトル> - TamaTsuzura` となること。

**手順**:
1. **未ログイン・新規無題文書・タイトル編集中（保存前）と保存後の更新**:
   - ログイン前の画面でブラウザタブのタイトルが `TamaTsuzura` であることを確認する。
   - ログイン後（文書未選択時）も `TamaTsuzura` であることを確認し、**新規作成** を押下する。
   - 確認項目: タブタイトルが `無題 - TamaTsuzura` に変わること。
   - タイトル入力欄に `仮タイトル` と入力する（まだ保存しない）。
   - 確認項目: タブタイトルは入力途中の文字列へ変わらず `* 無題 - TamaTsuzura` となること。タイトル入力欄を空に戻すと `* ` が消えて `無題 - TamaTsuzura` へ戻ること。
   - タイトル欄に `小説第一章`、本文に任意テキストを入力して **保存** を押下する。
   - 確認項目: 保存前は `* 無題 - TamaTsuzura`、保存完了後は `小説第一章 - TamaTsuzura` へ切り替わること。
2. **保存済み文書の編集・改名・複数タブ識別・戻る／進む・リロード**:
   - `小説第一章` の本文またはタイトル欄を `小説第一章（改訂）` へ変更する（未保存）。
   - 確認項目: 保存完了前は `* 小説第一章 - TamaTsuzura` のまま維持され、保存完了後に `小説第一章（改訂） - TamaTsuzura` へ更新されること。
   - 別の文書（例: `設定メモ`）を別タブで開き（サイドバー文書リンクの `Ctrl`/`Cmd` クリックまたは中クリック）、2 つのブラウザタブを並べて確認する。
   - 確認項目: タブバー上で `小説第一章（改訂） - TamaTsuzura` と `設定メモ - TamaTsuzura` が明確に判別でき、狭いタブ幅でも文書名が先頭に見えて識別できること。また同一タブ内で文書切替・ブラウザの **戻る／進む**・ページ再読み込みを行っても、表示中の文書タイトルとタブタイトルが常に一致すること。
   - （任意）別タブ側で同一文書のタイトルを変更・保存すると、未編集の元タブでもマルチタブ同期後にタブタイトルが新タイトルへ追従すること、および過去リビジョン復元時に復元版タイトルへ更新されることを確認する。
3. **ゴミ箱・狭幅モバイル一覧復帰・ログアウト**:
   - 開いている文書を **ゴミ箱へ** 移動する。
   - 確認項目: 選択解除と同時にタブタイトルが `TamaTsuzura` へ戻ること。サイドバーの **ゴミ箱** タブから同文書を開くと `* ` なしの `<文書タイトル> - TamaTsuzura` が表示されること。
   - 画面幅 360×640 相当（またはスマートフォン実機）で文書を開き、ツールバーの **一覧へ** をタップして一覧画面へ戻る。
   - 確認項目: 文書表示時は `<文書タイトル> - TamaTsuzura`、一覧へ戻ると `TamaTsuzura` へ戻り、再度文書を開くと `<文書タイトル> - TamaTsuzura` へ復帰すること。
   - 文書を開いた状態で **ログアウト** を実行する。
   - 確認項目: ログイン画面へ戻ると同時にタブタイトルが `TamaTsuzura` へ戻ること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Ffi,State,State/Helpers,App}.hs`、`src/client/test/Spec.hs`、`e2e/tests/34-m58-browser-tab-title.spec.mjs` の変更時。

---

### MT-71: Markdown タスクリストのチェックボックス状態視認性向上（M59）

**確認したいこと**: （1）Markdown プレビュー（横書き・縦書き・分割表示・ライト／ダーク・印刷）およびスタンドアロン HTML 出力（横書き・縦書き・OS ダーク・印刷）で、チェック済み（`- [x]` / `- [X]`）が鮮やかなグリーン系塗りつぶし＋くっきりとした白チェックマーク、未チェック（`- [ ]`）が明確な枠線＋空背景で一目で区別でき、ブラウザ既定の `disabled` 退色が発生しないこと、（2）チェック済みタスクの本文テキスト（および直下 2 段落目）が取り消し線なしの控えめなトーンダウン色で表示され、入れ子になった未完了サブタスクや通常小項目へ薄色スタイルが波及しないこと、（3）完了タスク内のインライン `<code>` がライト／ダーク／印刷のいずれでも視認性を保つこと、（4）`ModeSplit` での `- [ ]` ↔ `- [x]` 編集がリアルタイムに状態・見た目へ反映され、文字サイズ切替（小／標準／大）に比例してチェックボックスが正方形のまま追従すること、（5）縦書きプレビュー／縦書き HTML 出力でチェックボックスが直立（`horizontal-tb`）かつ行中央に揃うこと、および（6）狭幅モバイル（360×640）で横溢れゼロであること。

**手順**:
1. **ライト／ダーク・入れ子非波及・文字サイズ・印刷確認**:
   - ログイン後に新規 Markdown 文書を作成し、チェック済みタスク（インラインコード・2 段落目・入れ子未完了サブタスク・通常小項目を含む）、大文字 `- [X]` タスク、単独未完了 `- [ ]` タスク、空タスク（`- [x]` / `- [ ]`）、番号付きタスク（`1. [x]` / `2. [ ]`）、引用内タスク（`> - [x]` / `> - [ ]`）を入力して保存する。
   - ツールバーで **プレビュー** へ切り替え、ライトモードとダークモード双方で確認する。
   - 確認項目: チェック済みチェックボックスがグリーン塗りつぶし＋白チェック（不透明度 1）、未チェックチェックボックスがくっきり枠線＋空背景で一目で区別できること。チェック済み本文および直下 2 段落目のみが控えめに薄く（取り消し線なし）なり、配下の未完了サブタスク・通常小項目は通常コントラストのまま維持されること。インラインコードも十分読みやすいこと。
   - ヘッダ **表示** で文字サイズを **小** / **標準** / **大** へ切り替え、チェックボックスが文字サイズに比例して正方形のまま伸縮することを確認する。
   - ダークモード有効のままブラウザ印刷プレビュー（`Ctrl+P` / `Cmd+P`）を開く。
   - 確認項目: 白背景へ切り替わり、チェック済みの緑塗りつぶし＋白チェック（モノクロ印刷でも高コントラスト）および未チェックの濃い枠線が白抜き消失せず印刷プレビューに表示されること。
2. **分割モードでのリアルタイム切替・縦書きプレビュー確認**:
   - **分割** 表示へ切り替え、エディタ上で `- [ ]` を `- [x]` へ書き換え、続けて `- [ ]` へ戻す。
   - 確認項目: プレビュー側のチェックボックス配色・チェックマーク・本文色の切り替えと復帰が即座に反映されること。
   - **プレビュー** 表示で **縦書き** ボタンを押下する。
   - 確認項目: 本文が縦書き（`vertical-rl`）で描画されつつ、チェックボックスとチェックマークは 90 度回転せず直立・中央揃えで表示されること。
3. **スタンドアロン HTML 出力（横書き・縦書き）および狭幅モバイル・ハイコントラスト確認**:
   - ツールバー（狭幅時は **その他** メニュー）の **形式変換出力** で出力形式を **スタンドアロン HTML (.html / ルビ・傍点対応)** に選択し、書字方向を **横書き（標準）** と **縦書き（小説・日本語文芸向け）** の双方でダウンロードしてブラウザで開く。
   - 確認項目: プレビュー同様にグリーン系チェック済み／くっきり枠線未チェック・取り消し線なし控えめ本文・入れ子非波及・インラインコード視認性がライト／OS ダーク／印刷プレビューのすべてで維持されること。
   - 画面幅 360×640 相当（またはスマートフォン実機）でプレビューを開き、チェックボックス表示が明瞭で横溢れがないことを確認する。
   - （Windows ハイコントラストモード / `forced-colors: active` 環境がある場合）チェック済みがシステム強調色（`Highlight` / `HighlightText`）、未チェックが背景＋枠線（`Canvas` / `CanvasText`）で識別可能であることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/Markdown.hs`、`src/client/web/styles/{tokens,preview,writing-modes,macros-print-stats}.css`、`src/client/test/Spec.hs`、`e2e/tests/35-m59-markdown-task-checkbox-visibility.spec.mjs` の変更時。

---

### MT-72: サイドバー文書行のピン留めアイコン化・重複表示解消と行メニュー導入（M60）

**確認したいこと**: （1）サイドバーの通常文書行から冗長な「ピン留め」テキストバッジおよび独立した下段アクション行が廃止され、未ピン留め行には右側 **…** 操作メニューアイコンのみ、ピン留め行には左側アクセント枠と **…** 左隣の塗りつぶしピン SVG アイコンボタン（クリックで直接ピン解除可）が表示されること、（2）**…** メニュー展開時にアイコン付きの「ピン留め / ピン解除」および「複製」が表示され、実行後・外側クリック・`Escape` キー（トリガーボタンへのフォーカス復元含む）で確実に閉じ、3 件一覧の末尾 1 行および 4 件以上の末尾 2 行（上方に 2 行以上ある末尾近傍行）では上方向展開して見切れないこと（1〜2 件一覧・3 件一覧の 2 行目は下方向展開して上端見切れしないこと）、（3）クイックスイッチャーでは操作ボタンが存在しないためピンアイコン付き「ピン留め」バッジが維持され、エディタツールバーのピンボタンへもピンアイコンが統一表示されること、および（4）ダークモード・ハイコントラスト・狭幅モバイル（360×640 / 320×568、コンパクト `< 40px` および標準 `>= 44px`）で横溢れや崩れがないこと。

**手順**:
1. **未ピン留め行の省スペース横並び・`…` 行メニュー操作・末尾行上方向展開と `Escape` 閉鎖**:
   - PC ブラウザ（例: 1280×800）でログインし、通常文書を 3 件以上用意してサイドバー文書一覧を表示する。
   - 確認項目: 未ピン留めの各文書行には下段アクション行も「ピン留め」バッジもピンアイコンもなく、タイトル／メタ情報の右側に **…** アイコンボタンのみが省スペースに配置されていること。
   - 末尾の文書行（3 件以上の末尾行）の **…** ボタンをクリックしてメニューを開き、`Escape` キーを押す。
   - 確認項目: メニューが上方向へ展開して一覧領域の上端・下端ともに見切れず、「ピン留め」および「複製」がアイコン付きで表示され、`Escape` 押下でメニューが閉じてフォーカスが **…** ボタンへ戻ること。
   - 2 件目の文書行の **…** ボタンをクリックし、一覧外（背景）をクリックする。
   - 確認項目: 2 件目は下方向へ展開して上端見切れを起こさず、外側クリックでメニューが閉じること。
2. **ピン留め時の重複解消表示・直接ピン解除・クイックスイッチャー／ツールバー整合**:
   - 末尾の文書行の **…** メニューから **ピン留め** をクリックする。
   - 確認項目: メニューが自動で閉じ、対象文書が先頭へ移動し、カード左側のアクセント色と **…** ボタン左隣の塗りつぶしピンアイコンボタンが表示されること（メタ情報欄に冗長な「ピン留め」テキストバッジが出ていないこと）。
   - **クイック切替**（または `Ctrl+Alt+K`）を開き、ピン留め済み文書を確認する。
   - 確認項目: クイックスイッチャー上ではピンアイコン付きの **ピン留め** バッジが表示されていること（`Escape` で閉じる）。
   - ピン留め済み文書を開いてエディタツールバーのピンボタンを確認した後、サイドバー行のピンアイコンボタン（**…** の左隣）を直接クリックする。
   - 確認項目: ツールバーのピンボタンに塗りつぶしピンアイコン＋「ピン解除」が表示されており、サイドバーのピンアイコン直接クリックで 1 操作でピン解除され、左側アクセント色とピンアイコンが消えること。
   - 別文書の **…** メニューから **複製** を実行し、文書複製とメニュー自動閉鎖を確認する。
3. **ダークモード・狭幅モバイル（360×640 / 320×568・コンパクト＆標準 44px）・ハイコントラスト確認**:
   - ヘッダ **表示** でテーマを **ダーク** へ切り替え、ピンアイコンおよび展開した **…** メニューのコントラストと枠線を確認する（確認後元のテーマへ戻す）。
   - 画面幅 360×640 および 320×568（タッチ有効）でピン留め済み文書を含む一覧を表示し、**自動**（コンパクト）および **標準** 密度それぞれで **…** メニューを開閉する。
   - 確認項目: いずれの幅・密度でも横溢れゼロ（`scrollWidth <= clientWidth`）であり、コンパクト時はピンアイコン・**…**・メニュー項目が 40px 未満、標準時はいずれも 44px 以上のタッチターゲットを維持すること。
   - （Windows ハイコントラストモード / `forced-colors: active` 環境がある場合）ピン留め行の左側強調線、ピンアイコンボタンおよび展開メニューの枠線がシステム強調色・枠線色で視認できることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{State,Action,State/Helpers,Update/Display,Update/Documents,Update/Editor,App,I18n,View/Common,View/List,View/Modals,View/Editor}.hs`、`src/client/web/bridge/{toast-escape,mobile-viewport}.js`、`src/client/web/editor/shortcuts.js`、`src/client/web/styles/navigation-organize.css`、`e2e/tests/{29-m51-pin-folder-tree-duplicate,36-m60-sidebar-pin-icon-and-row-menu}.spec.mjs` の変更時。

---

### MT-73: サイドバー上部・フィルタ＆フォルダ階層ツリーの折りたたみと一覧表示領域の拡張（M61）

**確認したいこと**: （1）PC ブラウザ（1280×800 / 1280×720）・モバイル狭幅・標準／コンパクトの全画面幅・全密度で、詳細フィルタ（タグ・並び順）および折りたたみフォルダ階層ツリー（`role="tree"`）が検索行右端の **絞込** トグルボタン配下へ統合され、初期状態では折りたたまれていること、（2）重複していたフォルダ `<select>` ドロップダウンが廃止されて展開時のセレクトが「タグ」「並び順」の 2 列 1 行へ簡潔化され、フォルダ絞り込みが階層ツリーへ一本化されていること、（3）折りたたみ中でも適用中フィルタ件数バッジ・青系ハイライト・適用中フォルダ／タグのサマリチップ（長大名称の省略記号 `…`＋フルパス `title` ツールチップ、横溢れゼロ）・「配下フォルダも含む」チェックボックス・ワンクリック **解除** ボタンが常時視認・操作可能であること、（4）PC 細ポインタ環境でのサイドバー上部クローム（タブ・検索欄・一覧ヘッダの 1 行収まり・ツリー最大高さ上限）のスリム化により文書一覧領域が十分に広く確保され、低いデスクトップウィンドウ（例: 1280×560）で詳細フィルタを展開しても一覧領域が最小高さ（約 220px）を割って潰れないこと、および（5）ダークモード・ハイコントラスト・モバイル 360×640 / 320×568 のコンパクト（上部クローム 165px 以下）＆標準（44px タッチターゲット）で崩れないこと。

**手順**:
1. **PC ブラウザ（1280×800 / 1280×720）の既定折りたたみと一覧表示領域の広さ**:
   - PC ブラウザ（1280×800）でログインし、長いフォルダパス（例: `project/長いサブフォルダ名の省略表示確認用パス`）および長いタグ名を持つ文書、同一親配下の別フォルダ文書（例: `project/別章`）、ルート未分類文書の計 3 件以上を用意して文書一覧を表示する。
   - 確認項目: 初期状態で検索行右端に **絞込 ▸** トグル（`aria-expanded="false"`）が表示され、タグ／並び順セレクトとフォルダ階層ツリーは非表示であること。サイドバー上部のタブ・検索行・一覧ヘッダ（`文書一覧`・件数・`一括保存`・`復元・ZIP`・`クイック切替`）が 1 行でスッキリ収まり（上部クローム約 155px 以下）、文書一覧領域が広く確保され横溢れがないこと。1280×720 でも同様に広い一覧領域と 1 行ヘッダが維持されること。
2. **展開時の 2 セレクト 1 行化・フォルダドロップダウン廃止・折りたたみ中サマリ／ダークモード確認＆解除操作**:
   - **絞込 ▸** をクリックして詳細フィルタ領域を展開する。
   - 確認項目: セレクト要素は「タグ」と「並び順」の 2 つのみが横並び 1 行で表示され（重複するフォルダ `<select>` は存在しない）、その下にフォルダ階層ツリー（`role="tree"`）が表示されること。
   - フォルダ階層ツリーで長いフォルダパスを選択し、さらに長いタグと非既定の並び順（例: タイトル昇順）を選択してから、再度 **絞込 ▾** をクリックして折りたたむ。
   - 確認項目: トグルボタンが青系ハイライト＋件数バッジ `3` となり、直下に `フォルダ: ...` および `#...` のサマリチップ（長大テキストは末尾 `…` で省略されホバー時にフルテキストが `title` で確認でき、サイドバー横溢れゼロ）、**配下フォルダも含む** チェックボックス、および **解除** ボタンが表示されること（展開時は重複チップが出ないこと）。
   - フォルダ＋タグのサマリチップが表示された折りたたみ状態のまま、ヘッダ **表示** でテーマを **ダーク** に切り替え、適用中サマリチップおよびアクティブ **絞込** ボタンのコントラストと視認性を確認する（確認後元のテーマへ戻す）。Windows ハイコントラストモード（`forced-colors: active`）環境がある場合は、アクティブトグル枠・件数バッジ枠・サマリチップ枠が判別できることも確認する。
   - 親フォルダ（`project`）選択＋折りたたみ状態で **配下フォルダも含む** のオン／オフがそのまま動作すること、**未分類 (ルート)** 選択＋折りたたみ時は「未分類 (ルート)」チップが出て **配下フォルダも含む** が非表示になること、および折りたたみ状態で **解除** を押すとサマリチップが消えて非既定並び順分のバッジ `1` のみ残ることを確認する。
3. **低い PC ウィンドウ（1280×560）での一覧最小高さ保護・モバイル（360×640 / 320×568）確認**:
   - ブラウザ高さを 1280×560 程度まで縮めた状態で **絞込 ▸** を開いてフォルダ階層ツリーを展開する。
   - 確認項目: 文書一覧領域（`.tt-doc-list-wrap`）が潰れず約 200px 以上の操作可能な高さを維持し、サイドバー縦スクロールで問題なく操作できること。
   - モバイル幅（360×640 および 320×568、タッチ有効）の **自動**（コンパクト）モードで初期上部クロームが 165px 以下であること、長いフォルダ／タグ適用後に折りたたんだ状態でも 320×568 で横溢れゼロであることを確認する。さらにレイアウト密度を **標準** に切り替え、**絞込** トグルボタンおよび展開後の「タグ」「並び順」セレクト・フォルダ階層ツリー・**解除** ボタンがいずれも 44px 以上のタッチターゲットを維持することを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Action,I18n,State,State/Helpers,Update/Display,View/List}.hs`、`src/client/web/styles/{list,responsive,navigation-organize,compact-sidebar-chrome}.css`、`src/client/test/Spec.hs`、`e2e/tests/{17-compact-document-list,29-m51-pin-folder-tree-duplicate,30-m52-backup-restore-and-zip-export,36-m60-sidebar-pin-icon-and-row-menu,37-m61-sidebar-filter-collapse-and-space}.spec.mjs` の変更時。

---

### MT-74: 文書ごとのプレビュー状態ローカル記憶（ブラウザ／PWA 共通・端末設定 ON/OFF 対応）（M62／M67 Phase 1 整合更新）

**確認したいこと**: （1）ブラウザおよびインストール済み PWA（`display-mode: standalone`）で、Markdown およびプレーンテキスト文書ごとのプレビュー状態（編集・分割・閲覧）が端末ローカルの IndexedDB `doc_view_modes`（`DB_VERSION = 7`・複合主キー `["ownerId", "docId"]`・上限 500 件 LRU）のみへ記憶され、サーバ DB や M54 サーバ同期ペイロードへは一切保存されないこと、（2）明示的なモード切替のみが記録され、文書切替・ページ再読み込み・URL 直接アクセス・ブラウザ戻る／進む・オフライン切替で元の表示モードが復元される一方、未記憶文書や新規作成・複製文書は既定の編集モードで開くこと、（3）形式変更（Markdown ↔ プレーンテキスト）および狭幅ウィンドウ（`< 900px`）での `分割`→`編集` 一時フォールバックによって記憶済みモードが上書き・破壊されないこと（M67 Phase 1 以降はプレーンテキストでも表示モードを個別に記憶・復元する）、（4）詳細表示設定の **表示モード記憶**（`記憶する` / `常に編集`・既定 `記憶する`）が端末ローカルに永続化され、`常に編集` にすると記憶済みレコードを破壊せず常に編集モードで開き、`記憶する` へ戻すと元の記憶が復元されること、（5）狭幅モバイル（360×640 / 320×568・タッチ有効）で編集／閲覧の記憶・`分割` 安全フォールバック非破壊・横溢れゼロ（標準 44px タッチターゲット含む）が成立すること、ならびに（6）ゴミ箱移動（論理削除）時は記憶を維持しつつ完全削除時に掃除され、明示的ログアウト時は `doc_view_modes` が全件消去される一方、`localStorage` の端末ローカル設定（`rememberDocViewMode`）は維持されること。

**手順**:
1. **文書ごとの編集／分割／閲覧記憶・未記憶既定編集・リロード／URL 直接アクセス／戻る進む・サーバ非保存**:
   - PC ブラウザ（1280×860）でログインし、Markdown 文書 3 件（文書 A・B・C）およびプレーンテキスト文書 1 件（文書 P）を作成・保存する。
   - 文書 A を **分割**、文書 B を **プレビュー（閲覧）** へ切り替え、文書 C は切り替えず開くだけにする。
   - 確認項目: DevTools Application > IndexedDB > `tamatsuzura`（現行バージョン `9`、v7 で導入）> `doc_view_modes` に文書 A（`split`）と文書 B（`preview`）のみが保存され、文書 C は書き込まれていないこと。
   - 文書 A ↔ 文書 B ↔ 文書 C を切り替え、文書 A 上でリロード、文書 B の URL（`/documents/<idB>`）へ直接移動、ブラウザの **戻る**・**進む** を実行する。
   - 確認項目: 文書 A は **分割**、文書 B は **プレビュー**、文書 C は **編集** で一貫して開くこと。
   - 別のブラウザプロファイル／シークレットウィンドウで同一アカウントにログインし、文書 A の URL を開く。
   - 確認項目: サーバ DB へ同期されていないため、別ブラウザでは既定の **編集** モードで開くこと。
2. **形式切替・プレーンテキスト独立記憶・狭幅縮小→再拡大の非上書き**:
   - 文書 A（記憶: **分割**）を開いた状態で **整理** パネルから形式を一時的に `プレーンテキスト` → `Markdown` へ戻す。またプレーンテキスト文書 P を開いて **プレビュー** へ切り替え、文書 A ↔ 文書 P を往復する。
   - 確認項目: 形式切替後も文書 A が **分割** のまま維持され、文書 P は **プレビュー** として独立に記憶・復元されること。
   - ブラウザウィンドウ幅を 900px 未満（例: 700px）へ縮めて **編集** へのフォールバックを確認したあと、1280px へ戻す。
   - 確認項目: 狭幅中も IndexedDB の文書 A レコードは `split` のまま維持され、広幅へ戻すと自動的に **分割** へ復帰すること。
3. **端末ローカル ON/OFF 切替（`記憶する` / `常に編集`）と非破壊復元**:
   - ヘッダ **表示** → **詳細設定** を開き、**表示モード記憶** を **常に編集** へ切り替えてリロードする。
   - 確認項目: 文書 A・文書 B を開いても **編集** モードで開き、この状態で手動切替しても IndexedDB 上の既存記憶レコード（文書 A: `split`、文書 B: `preview`）が上書きされないこと。
   - 再び **記憶する** へ戻し、文書 A・文書 B を開き直す。
   - 確認項目: 文書 A が **分割**、文書 B が **プレビュー** へ復元されること。
4. **PWA インストール起動およびストレージ共有差・モバイル 360px・オフライン・ゴミ箱／完全削除・ログアウト確認**:
   - （PWA 実機確認）HTTPS 環境でアプリをホーム画面／デスクトップへ PWA インストールし、スタンドアロンウィンドウで起動して文書ごとの編集／閲覧（広幅 PWA では分割含む）記憶と **詳細設定** の ON/OFF 切替を確認する。
   - 確認項目（ストレージ共有の仕様確認）: PC / Android Chrome では通常ブラウザと PWA が同一オリジンの `localStorage` / IndexedDB を共有して記憶と設定を引き継ぐこと。iOS Safari の「ホーム画面に追加」PWA は Safari 本体と独立ストレージのため、Safari と PWA で `記憶する` / `常に編集` を個別に使い分けられること。
   - ネットワークを Offline にしてキャッシュ済み文書 A・文書 B を切り替え、記憶モードがローカル IndexedDB から復元されることを確認する。
   - モバイル幅（360×640 および 320×568、タッチ有効）で文書 B を **プレビュー** にしてリロード復元すること、**詳細設定** 展開時も横溢れゼロ（標準モード 44px タッチターゲット・ダークモード視認性含む）であることを確認する。
   - オンライン復帰後、記憶済みの文書 B（`preview`）を **ゴミ箱へ** 移動して DevTools の IndexedDB `doc_view_modes` を確認し、**ゴミ箱** タブから文書 B を開いたあと **完全削除** を実行する。
   - 確認項目: ゴミ箱移動（論理削除）直後は `doc_view_modes` に文書 B のレコードが保持されておりゴミ箱内でも **プレビュー** で開くこと。完全削除後は `doc_view_modes` から文書 B のレコードが掃除されていること。
   - **表示モード記憶** を **常に編集** にした状態で **ログアウト** を実行し、DevTools の IndexedDB と `localStorage` を確認する。
   - 確認項目: IndexedDB `doc_view_modes` から該当ユーザーのレコードが 0 件へ完全消去される一方、`localStorage("tamatsuzura_device_layout_prefs").rememberDocViewMode` の `false` は端末設定として保持されること。

**再実施が必要になる変更**: `src/client/web/bridge/{db,layout-scroll,offline-store}.js`、`src/client/web/browser-bridge.js`、`src/client/web/browser-bridge.test.mjs`、`src/client/src-core/TamaTsuzura/Client/{OfflineSync,State,Action,I18n,Logic,App,State/Helpers,Update/Auth,Update/Core,Update/Display,Update/Documents,Update/Editor,Update/Nav,Update/OfflineSync,View/Chrome}.hs`、`src/client/test/Spec.hs`、`e2e/tests/{12-client-pwa-security,27-m49-vertical-preview-and-html-export,32-m54-preferences-and-cursor-sync,38-m62-doc-preview-mode-persistence}.spec.mjs` の変更時。

---

### MT-75: 印刷 250 ブロック全展開・日本語 IME 括弧補完・マルチカーソル・Markdown 境界修正（M63 Phase 1）

**確認したいこと**: （1）251 ブロック超の Markdown 文書をプレビュー／分割表示中にエディタの **その他** メニューまたはコマンドパレットの **印刷** から印刷したとき、全ブロックが自動展開されて後半欠落なく印刷プレビューへ反映されること、また「すべて表示」前にブラウザ直接の `Ctrl+P` / `⌘P` を行った場合も印刷末尾に切り詰め警告バーが表示され無警告欠落しないこと、201 行超の編集モード印刷時にプレビュー推奨通知が出ること、（2）日本語 IME（PC および Android Chrome EditContext 環境）で `「` / `『` / `【` / `〈` / `［` / `〔` 等を変換確定した際に変換前かな文字列が破壊されず自動閉じ・選択範囲囲み・重複閉じ括弧畳み込み・マクロ録画整合が機能し、`《` 入力には誤介入しないこと、（3）マルチカーソル（`Mod+D` / `Alt+クリック`）選択時に太字・見出し・番号付きリスト（連続行の連番維持）・リンク・ルビ・括弧自動補完・`Backspace` 開き側単独削除（M90）が副カーソルを失わず全箇所へ適用され、ステータスバーに `N箇所` が強調表示されること、ならびに（4）プレーンテキストでのインデント、リスト内コードフェンス（タブ含む）の折りたたみ誤認識解消、テーブル末尾 `\|`・HTML コメント閉じ行後続テキスト・複数行傍点／ルビ安全挿入が正しく動作すること。

**手順**:
1. **長文印刷の全展開・直接 `Ctrl+P` 警告残存・編集モード案内**:
   - 300 段落（空行区切り）の Markdown 文書を作成し、**プレビュー** 表示にして先頭 250 ブロック制限バーが表示されることを確認する。
   - そのままブラウザの `Ctrl+P` / `⌘P` で印刷プレビューを開き、操作ボタンが非表示で切り詰め警告メッセージのみ紙面末尾に残ることを確認してキャンセルする。
   - 続いてエディタツールバーの **その他** → **印刷**（またはコマンドパレットの **現在の文書を印刷**）を実行する。
   - 確認項目: 印刷プレビュー前に 300 段落すべてが自動展開され、最終段落まで欠落なく印刷プレビューへ表示されること。
   - 同文書を **編集** モードへ切り替えて **その他** → **印刷** を実行し、プレビュー／分割表示・HTML 出力を推奨する通知トーストが表示されることを確認する。
2. **日本語 IME 括弧補完・選択囲み・マクロ整合**:
   - 日本語 IME を ON にして空行で `「` を変換確定（例: `かぎ` → `「` 確定）し、変換前かなが巻き込まれず `「」`（カーソル中央）になることを確認する。続いて `」` を確定して二重にならず右側へ抜けることを確認する。
   - 本文中の単語（例: `書名`）を選択した状態で日本語 IME から `『` を確定し、`『書名』`（内側選択維持）になることを確認する。
   - `《` を確定しても自動閉じされず、ルビ／傍点入力が妨げられないことを確認する。
   - キーボードマクロ録画中に上記 IME 括弧入力／選択囲みを行い、別行へ再生して同一結果になることを確認する。
3. **マルチカーソル操作・ステータスバー表示・PlainText インデント**:
   - `alpha` / `beta` / `gamma` の 3 行にマルチカーソル（`Alt+クリック` または `Mod+D`）を置き、ステータスバーに `3箇所` が強調表示されることを確認する。
   - その状態で番号付きリスト（`Mod+Shift+7`）・太字（`Mod+B`）・括弧囲み・`Backspace` 削除を実行し、3 カーソルすべて維持されたまま `1. alpha` / `2. beta` / `3. gamma` 等へ正しく変換され、`「」` の間にカーソルがある状態での `Backspace` では開き括弧のみ削除されて閉じ括弧が残ることを確認する。
   - プレーンテキスト文書で `Mod+]` / `Mod+[` およびコマンド経由インデントが動作することを確認する。

**再実施が必要になる変更**: `src/client/web/{editor-entry,editor-extensions,markdown-edit}.js`、`src/client/web/editor/{commands,extensions,macro-runner,shortcuts}.js`、`src/client/web/styles/macros-print-stats.css`、`src/client/src-core/TamaTsuzura/Client/{Action,App,EditorBridge,I18n,Markdown,Update/Display,Update/Editor,View/Editor}.hs`、`src/extensions/src/TamaTsuzura/Extensions/MarkdownFormatter.hs` の変更時。

---

### MT-76: インポート失敗ファイル名・ゴミ箱タグ／削除日時ソート・ショートカット競合確認・拡張保護オプション・オフライン同期復旧（M63 Phase 2）

**確認したいこと**: （1）複数ファイルインポート時に一部ファイルが失敗（非 UTF-8・サイズ超過等）した場合、通知／エラー文言に具体的な失敗ファイル名が表示されること、（2）ゴミ箱タブへ切り替えるとゴミ箱内文書に付いたタグで絞り込め、各行に `削除: YYYY-MM-DD HH:MM` の削除日時が表示され、「削除が新しい順」「削除が古い順」で並び替えられること（通常一覧へ戻すと削除日時ソートは既定ソートへ復帰すること）、（3）ショートカット設定モーダルで他操作と競合する個別リセット時に競合確認バナーが表示され、「すべて既定に戻す」ボタン押下時にも確認バーを経由すること、（4）拡張機能「テキスト変換」の「全角英数を半角へ統一」で既定の保護オプションがコードブロック・インラインコード・URL・行頭字下げ全角空白を保護し、通知バナーに変換文字数を含む動的サマリが表示されること、（5）一時的なサーバ停止（`navigator.onLine === true` のまま通信断）や 5xx / 429 応答の後にサーバが復旧すると、手動リロードや Wi-Fi 切替なしで自動的にオンライン復帰・未同期キュー再送が完了すること。

**手順**:
1. **複数ファイルインポートの失敗ファイル名表示**:
   - 正常な UTF-8 テキスト（例: `ok.md`）と、バイナリ／非 UTF-8 ファイル（例: `broken.bin`）を同時にインポート選択する。
   - 確認項目: `ok.md` がインポートされ、通知バナーに「1 件のファイルをインポートしました。（1 件失敗: broken.bin: UTF-8 テキストとして読み込めないファイルのためインポートできません。）」のように失敗ファイル名 `broken.bin` が明示されること。
2. **ゴミ箱タブのタグ絞り込み・削除日時表示・削除日時ソート**:
   - タグ `#trash-only` を付けた文書 A・文書 B を作成し、時間差をつけて順にゴミ箱へ移動する。
   - 一覧の **ゴミ箱** タブへ切り替える。
   - 確認項目: タグ絞り込みプルダウンに `#trash-only` が表示され、選択すると該当のゴミ箱文書のみへ絞り込めること。
   - 確認項目: 各ゴミ箱文書行の日時欄に `削除: YYYY-MM-DD HH:MM` が表示されること。
   - ソート順プルダウンから **削除が新しい順** / **削除が古い順** を切り替える。
   - 確認項目: 後から削除した文書 B が先頭／末尾へ正しく入れ替わること。
   - **通常一覧** タブへ戻し、ソート順から削除日時オプションが隠れ、既定ソート（更新が新しい順）へ自然に戻ること。
3. **ショートカット個別リセット競合確認と一括リセット確認**:
   - ヘッダの **ショートカット一覧** モーダルを開き、**カスタマイズ** を押す。
   - 例として **太字** に `Mod+I`（斜体の既定キー）を上書き割り当てし（斜体は無効になる）、その後 **斜体** の **戻す** ボタンを押す。
   - 確認項目: 即時上書きされず、`Mod+I` が **太字** に割り当てられている旨の競合確認バナーと **競合を解除して戻す** / **キャンセル** ボタンが表示されること。**キャンセル** で変更されず、**競合を解除して戻す** で斜体が既定へ戻り太字が無効化されること。
   - ヘッダの **すべて既定に戻す** ボタンを押す。
   - 確認項目: 即時リセットされず確認バーが表示され、**キャンセル** で維持、**すべてリセット** で全設定が既定へ戻ること。
4. **拡張機能「全角英数を半角へ統一」の保護オプションと動的サマリ**:
   - 拡張機能パネルで **テキスト変換** を有効化し、Markdown 文書へ行頭全角空白 `　段落１`・URL `https://example.com/Ａ１`・インラインコード `` `Ｘ＝１` ``・コードフェンス内 `Ｙ＝２` を入力する。
   - 保護対象が既定の **コード・URL・行頭字下げを保護** のまま **全角英数を半角へ統一** を実行する。
   - 確認項目: `　段落1` のみ変換され、行頭全角空白・URL・コード内はすべて保護されること。通知バナーに `（1 文字変換）` 等の変換文字数が表示されること。
   - 保護対象を **すべて変換（保護なし）** へ切り替えて実行し、すべての全角英数・全角空白が変換されることを確認する。
5. **一時通信断後の自動復帰（`navigator.onLine === true`）**:
   - 開発用サーバ (`scripts/run-server.sh`) を一時停止した状態で文書を編集して保存する（未同期キューへ積まれる）。
   - ブラウザをオフラインへ切り替えず（`navigator.onLine === true` のまま）数秒後に開発用サーバを再起動する。
   - 確認項目: 手動リロードや「今すぐ同期」押下を行わなくても、数秒〜最大 30 秒のバックオフ間隔内に自動でオンライン状態へ復帰し、未同期キューの保存がサーバへ同期完了すること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Api.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage}.hs`、`src/extensions/src/TamaTsuzura/Extensions/TextTransform.hs`、`src/client/web/bridge/offline-store.js`、`src/client/src-core/TamaTsuzura/Client/{Action,Api,App,FileTransfer,I18n,Logic,OfflineSync,State,State/Helpers,Update/Auth,Update/BackupExport,Update/Core,Update/Display,Update/Documents,Update/Editor,Update/Nav,Update/OfflineSync,View/List,View/Modals/Tools}.hs`、`docs/api/openapi.yaml` の変更時。

---

### MT-77: WCAG AA コントラスト・タッチターゲット・キーボード操作・CSS 単一トークン整理（M63 Phase 3）

**確認したいこと**: （1）ライト・ダーク双方のテーマで検索一致選択ハイライト（`.cm-searchMatch-selected`）が WCAG AA（コントラスト比 4.5:1 以上）を満たし視認しやすいこと、（2）狭幅モバイル（360×640）のコンパクト密度でもフォルダ開閉トグル・折りたたみガターマーカー・マクロ録画停止ボタンが WCAG 2.2 AA 最小ターゲットサイズ（24×24px 以上）を満たし、標準密度では主要ボタン 44px が維持されること、（3）キーボード操作のみで本文スキップリンク（`.tt-skip-link` → `#tt-main-content`）・各 `role="tablist"`（認証・文書／ゴミ箱・編集／分割／プレビュー・履歴詳細・コマンドパレット）の矢印／`Home`／`End` 切替・フォルダ階層ツリー（`role="tree"`）の上下左右開閉と親移動・折りたたみガターマーカーの `Tab` フォーカスおよび `Enter`／`Space` 開閉が完結すること、（4）ダークテーマ時の `.tt-input:focus` / `.cm-focused` フォーカスリング視認性、`prefers-contrast: more` の高コントラスト補強、`prefers-reduced-motion: reduce` の遷移・アニメーション一括抑止が機能すること、ならびに（5）明示ダーク・OS ダーク（テーマ「自動」＋OS ダークモード）・ダーク有効時の `@media print` 印刷プレビューが CSS Variables 単一ソース（`:not([data-theme="light"])` 不使用）で正しく配色切替されること。

**手順**:
1. **テーマ・OS ダーク・印刷・検索コントラスト・`prefers-reduced-motion` / `prefers-contrast` 確認**:
   - PC ブラウザ（1280×860）で Markdown 文書を開き、`Ctrl+F` / `Cmd+F` で検索して一致語を選択強調表示する。
   - 確認項目: ライトテーマおよびヘッダ **表示** → **ダーク** の双方で、選択中一致語（`.cm-searchMatch-selected`）の文字色と背景色が明瞭に判別できること（コントラスト比 4.5:1 以上）。あわせてダークテーマでタイトル入力欄やエディタ本文にフォーカスした際、高視認な青系フォーカスリング（`--tt-focus-ring`）が表示されること。
   - ダークテーマ有効のままブラウザの印刷プレビュー（`Ctrl+P` / `Cmd+P`）を開く。
   - 確認項目: 紙面が白背景・黒文字かつライト系トークンへ切り替わること。
   - テーマを **自動** に戻し、OS または DevTools Rendering の `prefers-color-scheme: dark` を有効化する。
   - 確認項目: 明示ダークと同じダーク配色およびトースト／行メニューのダーク影が適用されること。
   - DevTools Rendering（または OS 設定）で `prefers-reduced-motion: reduce` および `prefers-contrast: more` を切り替える。
   - 確認項目: `prefers-reduced-motion: reduce` 時はボタン・トースト等の遷移アニメーションが即時完了し、`prefers-contrast: more` 時は枠線・テキスト・フォーカスリングのコントラストが強化されること。
2. **キーボード完結操作（スキップリンク・タブリスト・フォルダツリー・折りたたみガター）**:
   - 画面先頭から `Tab` キーを 1 回押し、左上に現れる **本文へスキップ** リンクで `Enter` を押す。
   - 確認項目: ヘッダやサイドバーを飛ばして `#tt-main-content`（狭幅モバイル一覧画面では `#tt-doc-sidebar`）へフォーカスが移動すること。
   - サイドバーの **文書** / **ゴミ箱** タブ、およびエディタの **編集** / **分割** / **プレビュー** タブへフォーカスし、`ArrowRight` / `ArrowLeft` / `Home` / `End` キーを押す。
   - 確認項目: 矢印キーでタブ切替とフォーカス移動が連動し、非選択タブは `tabindex="-1"`・選択タブのみ `tabindex="0"` となること。
   - **絞込** を展開し、入れ子フォルダがある状態でフォルダ階層ツリー（`role="tree"`）へフォーカスし、`ArrowDown` / `ArrowUp` で移動、展開中親フォルダで `ArrowLeft`（折りたたみ）・`ArrowRight`（再展開→もう一度 `ArrowRight` で先頭子フォルダへ移動）・子フォルダで `ArrowLeft`（親へ移動）を試す。
   - 確認項目: ツリー全体で `tabindex="0"` が常に 1 箇所のみに保たれ、開閉後もフォーカスが対象フォルダに維持されること。
   - Markdown 見出し行左側の折りたたみガターマーカー（`▾`）へ `Tab` でフォーカスし、`Enter` および `Space` キーを押す。
   - 確認項目: フォーカスリングが表示され、`Enter` で折りたたみ（`aria-expanded="false"`）・`Space` で展開（`aria-expanded="true"`）がマウスなしで操作できること。
3. **狭幅モバイル（360×640）での 24px 最小ターゲットおよび標準 44px 確認**:
   - 画面幅 360×640（タッチ有効・密度「自動」）で入れ子フォルダの **絞込** を展開し、フォルダ開閉トグル（`▸`/`▾`）を確認する。さらに文書を開いて折りたたみガターマーカーおよび **その他** → **マクロ録画開始** 時の停止ボタンを確認する。
   - 確認項目: いずれも 24×24px 以上のタップ領域を確保し、横溢れゼロであること。密度を **標準** に戻した際、既存 44px タッチターゲットが維持されること。

**再実施が必要になる変更**: `src/client/web/styles/{tokens,layout,list,editor,macros-print-stats,navigation-organize,writing-modes}.css`、`src/client/web/{editor-entry,browser-bridge}.js`、`src/client/web/editor/{commands,extensions}.js`、`src/client/web/bridge/{toast-escape,mobile-viewport}.js`、`src/client/src-core/TamaTsuzura/Client/{I18n,View,View/Chrome,View/Diff,View/Editor,View/List,View/Modals}.hs`、`e2e/tests/39-m63-quality-and-accessibility.spec.mjs` の変更時。

---

### MT-78: クライアント描画・スクロール同期・アウトライン／執筆統計の最適化（M64 Phase 1）

**確認したいこと**: （1）矢印キー連打・ドラッグ選択・検索一致移動を行ってもステータスバーのカーソル行・列、選択文字数、および検索一致件数／現在位置（`N / M`）が欠落・遅延残留せず最終位置と正確に一致すること、（2）分割表示（`ModeSplit`）で長文 Markdown を連続スクロールした際に双方向スクロール同期が滑らかに追従し、本文追記・リサイズ・分割比率ドラッグ後も同期位置がずれないこと、（3）横書きプレビュー表示中は通常のホイールスクロールが阻害されず、縦書きプレビュー切替時のみ縦ホイール→横スクロール補助が有効化されること、（4）モーダル開閉時の初期フォーカスおよび閉鎖後のフォーカス復元が従来どおり機能すること、（5）`ModeEdit` でライブアウトラインを展開したまま連続入力しても軽快に追従し（350ms デバウンス後に最新見出し反映）、目標文字数を設定して統計ポップオーバーを閉じた状態で連続入力しても軽快に動作しつつポップオーバーを開いた瞬間に最新の詳細統計が表示されること。

**手順**:
1. **カーソル連打・検索キャッシュ・分割スクロール同期の確認**:
   - 見出し・段落・コードブロックを豊富に含む長文 Markdown（例: 500 行以上）を開く。
   - 矢印キーを長押しまたは本文をドラッグ選択してカーソルを連続移動し、停止直後にステータスバーの行・列および選択文字数が実際のカーソル位置と一致することを確認する。
   - `Ctrl+F` / `Cmd+F` で頻出語を検索し、`Enter` / `Shift+Enter` やクリックで一致箇所を移動して `N / M` 表示が即座かつ正確に追従すること、本文を編集した際に総一致件数が再計算されることを確認する。
   - **分割** モードへ切り替え、エディタ側・プレビュー側それぞれを上下に素早く連続スクロールしたのち、分割リサイズバーのドラッグや本文末尾への段落追加を行い、同期位置が破綻しないことを確認する。
2. **縦書きホイール動的切替・モーダルフォーカス・アウトライン／目標進捗デバウンス確認**:
   - 横書きプレビューから **縦書き** へ切り替え、縦ホイールで右→左へスクロールできること、再び **横書き** へ戻した際に通常縦スクロールへ戻ることを確認する。
   - **ショートカット一覧** や **コマンドパレット** 等のモーダルを開閉し、開いた際の初期フォーカスと `Escape` 閉鎖後のフォーカス復元が動作することを確認する。
   - **編集** モードで **アウトライン** を展開し、新しい `# 見出し` を入力したあと約 0.6 秒後（1 秒以内）にアウトラインへ反映されることを確認する。
   - 統計ポップオーバーから目標文字数（例: `500`）を設定してポップオーバーを閉じ、本文を追加入力する。約 0.7 秒後（1 秒以内）にステータスバーの達成率 `%` が更新され、入力直後にポップオーバーを即座に開いた場合も最新値が即座に表示されることを確認する。

**再実施が必要になる変更**: `src/client/web/{editor-entry,editor-extensions,browser-bridge}.js`、`src/client/web/editor/extensions.js`、`src/client/web/bridge/{layout-scroll,mobile-viewport}.js`、`src/client/src-core/TamaTsuzura/Client/{Action,App,Markdown,State,State/Helpers,Update/Editor,View/Editor}.hs` の変更時。

---

### MT-79: IndexedDB `cached_docs` メタ／本文分離・`IDBKeyRange` 走査・Wasm 並列起動と `preload`/`modulepreload` 配信（M64 Phase 2）

**確認したいこと**: （1）既存ブラウザ（IndexedDB v5 / v7 / v8）から最新版（v9）へ初回アクセスした際に既存のキャッシュ文書が自動かつ無損失で `cached_docs`（軽量メタデータ＋`bodyBytes`、本文なし）と `cached_doc_bodies`（`["ownerId", "docId"]`＋本文）へ分離移行されること、（2）オフライン起動・一覧表示・文書オープン・オフライン本文検索・ログアウト／セッション失効消去がいずれも複数ユーザー分離を維持したまま正常動作すること、（3）初回ロード時に `<link rel="preload" as="fetch" type="application/wasm" crossorigin="anonymous">` およびコア JS / `editor-bridge` の `<link rel="modulepreload">` が出力され（ZIP 出力／入力チャンク `zip-writer`・`zip-reader` は遅延ロードのため除外）、Wasm ダウンロードと `editor-bridge` 動的 `import()` が並列実行されて CSP / Trusted Types / プリロード不一致警告ゼロで起動すること、（4）Apache CGI サブディレクトリ配置（`PUBLIC_URL_PATH="/editor"`）で `setup.sh` 展開後の `index.html` のすべての `preload` / `modulepreload` の `href` が `/editor/...` へ展開されること。

**手順**:
1. **IndexedDB v9 分離構造とオフライン操作・消去確認**:
   - ブラウザでログインし、複数文書を作成・閲覧してキャッシュさせたあと、DevTools の Application → IndexedDB → `tamatsuzura`（version `9`）を確認する。
   - 確認項目: `cached_docs` と `cached_doc_bodies` の両オブジェクトストアが複合主キー `["ownerId", "docId"]` で存在し、`cached_docs` の各レコードには `ownerId`・`docId`・`cachedAt`・`lastAccessedAt`・`bodyBytes`・`summary` の軽量メタデータのみが格納され本文（`document.body`）が含まれないこと、対応する本文が `cached_doc_bodies` に格納されていること。
   - DevTools の Network で Offline にしてページを再読み込みし、文書一覧表示・キャッシュ済み文書オープン・タイトル外本文キーワード検索がいずれも成功することを確認する。
   - オンラインへ戻してログアウトし、IndexedDB の `cached_docs`・`cached_doc_bodies` を含む当該ユーザーの全ストアからレコードが完全に消去されることを確認する。
2. **並列起動・プリロードヒント・サブディレクトリ配置確認**:
   - キャッシュ無効（Disable cache）の状態でアプリを開き、DevTools の Console および Network パネルを確認する。
   - 確認項目: `<head>` 内に `tamatsuzura-client.<hash>.wasm` の `rel="preload"` と `index` / `browser-bridge` / `wasi-shim` / `ghc_wasm_jsffi` / `messages` / `editor-bridge` の `rel="modulepreload"` が存在し、`zip-writer` / `zip-reader` は `modulepreload` へ含まれないこと。Network ウォーターフォール上で `.wasm` と `editor-bridge.<hash>.js` が並列に取得され、Console に CSP・Trusted Types・`preload ... was not used` 警告が一切出ないこと。
   - サブディレクトリ CGI 配置（`PUBLIC_URL_PATH="/editor"`）で `./setup.sh` を実行し、配置先 `index.html` 内の全 `preload` / `modulepreload` タグの `href` が `/editor/...` になっていること、および実ブラウザで 404 なく起動することを確認する。

**再実施が必要になる変更**: `src/client/web/bridge/{db,offline-store,draft-storage}.js`、`src/client/web/{browser-bridge,index}.js`、`src/client/web/build-assets.mjs`、`deploy_assets/setup.sh`、`src/client/src-core/TamaTsuzura/Client/{DraftStorage,OfflineSync,Update/Nav,Update/OfflineSync,Update/BackupExport}.hs` の変更時。

---

### MT-80: サーバ O(1) ストレージ使用量カウンタ（SQLite v10）・整合性再計算 CLI・Warp 静的ルートキャッシュ（M64 Phase 3）

**確認したいこと**: （1）既存 v9 SQLite DB を最新版バイナリで開いた際に無損失で v10 へ自動移行され、`documents.storage_bytes` と `user_storage_usage`（稼働中・ゴミ箱・同期設定の内訳）が実データと完全一致すること、（2）文書作成・更新・リビジョン復元・ゴミ箱移動・復元・完全削除・`purge-trash`・設定同期の各操作後も `tamatsuzura-admin recalculate-storage` でドリフト 0 件となること、（3）手動改ざんや異常系でカウンタ不整合が生じた場合に `tamatsuzura-admin recalculate-storage` で件数レポート付きで修復できること、（4）Warp サーバ（`tamatsuzura-server --static-dir ...`）がシンボリックリンク経由の配信ルートでも静的資産・`.br`/`.gz` サイドカーを正常配信し、ルート外脱出やドットファイル／`.sqlite3` へのアクセスを引き続き 404 で遮断すること。

**手順**:
1. **v9→v10 移行および日常操作の整合性確認**:
   - 既存 v9 SQLite DB（または新規作成 DB）に対して `tamatsuzura-server` を起動し、ブラウザから文書作成・編集保存・ゴミ箱移動・復元・完全削除・設定変更を行う。
   - サーバ側で `tamatsuzura-admin --db-path <DB> recalculate-storage` を実行する。
   - 確認項目: `repaired 0 drifted user(s), 0 drifted document(s)` と出力され、全ユーザー・全文書のカウンタが実 BLOB 合計と完全一致していること。
2. **不整合修復および Warp 静的ルートキャッシュ確認**:
   - テスト用 DB でのみ `sqlite3 <DB> "UPDATE user_storage_usage SET active_bytes = 0;"` などで意図的なドリフトを作り、`tamatsuzura-admin --db-path <DB> recalculate-storage` を再実行する。
   - 確認項目: `repaired 1 drifted user(s)` 等と修復件数が表示され、2 回目の実行では `repaired 0 drifted user(s), 0 drifted document(s)` へ戻ること。
   - `ln -s "$(pwd)/dist/web" /tmp/tt-web-link` を作成し、`tamatsuzura-server --static-dir /tmp/tt-web-link --db-path /tmp/tt-check.sqlite3` を起動して `/`・`Accept-Encoding: br` 付きハッシュ済み `.wasm`/`.js`・`/.env`・`/../etc/passwd` を確認する。
   - 確認項目: 通常資産・事前圧縮サイドカーが 200 で配信され、不正パスは 404 で遮断されること。確認後 `/tmp/tt-web-link` と `/tmp/tt-check.sqlite3*` を削除する。

**再実施が必要になる変更**: `src/server/src/TamaTsuzura/Server/Storage/{Types,Schema,Auth,Preferences}.hs`、`src/server/src/TamaTsuzura/Server/{Storage,Admin,Static,App}.hs`、`src/server/app/WarpMain.hs`、`e2e/tests/40-m64-performance-and-idb-split.spec.mjs` の変更時。

---

### MT-81: FTS5 全文検索・複数語 AND／除外・拡張フィルタ（複数タグ AND/OR・タグなし・形式・ピン留め）とデバウンス検索（M65 Phase 1）

**確認したいこと**: （1）既存 v10 SQLite DB を最新版で開いた際に無損失で v11 へ自動移行され、FTS5 `trigram` インデックスが構築されて日本語 3 文字以上・1〜2 文字（`LIKE` フォールバック）・4 フィールド（タイトル・本文・フォルダ・タグ）の検索が一致すること、（2）サイドバー検索入力欄で Enter を押さなくても約 280ms デバウンス後に自動再検索され、全角／半角スペース区切りの複数語 AND・`-語句` 除外・`"フレーズ"` 引用符検索が機能すること、（3）詳細フィルタ展開時に形式セレクト（すべての形式 / Markdown / テキスト）・ピン留めのみ・タグなし・複数タグチップ追加と AND/OR 切替が機能し、折りたたみ時のサマリチップ・件数バッジや M61 のレイアウト余白が崩れないこと、（4）オフライン時（DevTools Offline）でもオンライン時と同じ複数語 AND・`-語句` 除外・4 フィールド・ASCII 大小文字統一・拡張フィルタ条件でキャッシュ済み文書が絞り込まれること。

**手順**:
1. **デバウンス検索・複数語 AND／除外・引用符検索の確認**:
   - 異なるタイトル・本文・フォルダ・タグ・形式（Markdown / テキスト）・ピン留め状態の文書を複数件作成する（タグなし文書も 1 件以上作成する）。
   - サイドバー検索欄へ `小説　設定`（全角スペース区切り）や `alpha -下書き`、`"exact phrase"` などを入力し、Enter を押さずに 0.5 秒ほど待つ。
   - 確認項目: デバウンス後に一覧が自動更新され、タイトル・本文・フォルダ・タグの 4 フィールド横断で複数語 AND と `-語句` 除外が意図どおり適用されること。1〜2 文字の日本語（例: `猫`）と 3 文字以上の日本語（例: `観察記`）の双方でヒットすること。
2. **拡張フィルタ（形式・ピン留め・タグなし・複数タグ AND/OR）の確認**:
   - サイドバーの「絞込」を展開し、形式セレクトを「テキスト」や「Markdown」へ切り替える。続けて「ピン留めのみ」「タグなし」をトグルし、さらにタグを 2 件以上追加して `AND` / `OR` ボタンを切り替える。
   - 確認項目: タグ選択時に「タグなし」が自動解除され、逆に「タグなし」ON 時に選択中タグがクリアされること。2 タグ選択時に `AND`/`OR` で結果が切り替わること。詳細フィルタを折りたたんだ際、複数タグ選択状態では `#tag1 OR #tag2`・形式・`ピン留めのみ`、タグなし ON 状態では `タグなし`・形式・`ピン留めのみ` の各サマリチップと件数バッジが表示され、解除ボタンで検索・拡張フィルタが一括クリアされること。
3. **オフライン検索仕様統一の確認**:
   - 上記文書を一度開いてキャッシュさせたあとブラウザをオフラインへ切り替え、同じ検索式（複数語 AND・`-語句` 除外・大文字小文字混在）および拡張フィルタ（複数タグ AND/OR・タグなし・形式・ピン留め）を適用する。
   - 確認項目: オンライン時と同一の一致結果（本文にのみ除外語を含むキャッシュ文書も正しく除外）が得られること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Search,Api,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Schema}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,OfflineSync,State,State/Helpers,Action,Logic,I18n,Update/Documents,Update/OfflineSync,Update/BackupExport,View/List}.hs`、`src/client/web/bridge/offline-store.js`、`src/client/web/styles/{list,navigation-organize}.css` の変更時。

---

### MT-82: 検索スニペット・一致行ジャンプ・保存済み検索（スマートビュー）・プレビュー専用モード内検索（M65 Phase 2）

**確認したいこと**: （1）サイドバーで肯定語を含む検索を実行した際、各一致文書行に一致件数バッジ（例: `2件一致`）・本文先頭一致行バッジ（例: `L3`）・ハイライト済み抜粋スニペット（`<mark>`）とタイトルハイライトが表示され、行クリックで対象文書を開くと同時にエディタ内検索へ検索語が自動投入され先頭一致行へスクロールすること、（2）オフライン時でもキャッシュ済み文書に対して同様の本文スニペット・一致件数・先頭一致行ジャンプが機能すること、（3）詳細フィルタ（「絞込」）内の「現在の条件を保存」から保存済み検索（スマートビュー）を登録・1 クリック適用・削除でき、未保存時は折りたたみサイドバーの余白を消費せず（M61 レイアウト維持）、保存後はマルチ端末設定同期（`PUT /api/auth/preferences`）および IndexedDB へ永続化されること、（4）Markdown の「プレビュー」専用モードでツールバー「検索・置換」または `Ctrl+F`（macOS は `Cmd+F`）により検索パネルが開き、`Aa`（大文字小文字）・`単語`・`前へ`/`次へ`・`Enter`/`Shift+Enter`・`F3`/`Shift+F3`・`Esc` でプレビュー内の `<mark>` ハイライト移動と 250 ブロック超の自動展開スクロールが動作し、`.*` ボタンは無効化ツールチップ付き・置換 UI は非表示となり、「編集」モードへ戻すと CodeMirror 側検索へそのまま引き継がれること。

**手順**:
1. **検索スニペット表示・一致行ジャンプ（オンライン＆オフライン）**:
   - タイトルおよび本文の 3 行目以降に特定のキーワード（例: `探索語`）を複数回含む文書を作成する。
   - サイドバー検索欄へ `探索語` を入力し、デバウンス後の検索結果一覧を確認する。
   - 確認項目: 文書行に `<N>件一致` バッジ・`L3` 等の先頭一致行バッジ・キーワードが `<mark>` で強調された抜粋スニペットが表示されること。行をクリックすると対象文書が開き、エディタ内検索パネルに `探索語` が自動投入されて 3 行目付近へスクロールすること。
   - 一度開いてキャッシュさせた状態で DevTools の Network を Offline に切り替え、再検索→行クリックでも同様にスニペットとジャンプが動作することを確認する。
2. **保存済み検索（スマートビュー）の保存・適用・削除・同期**:
   - 保存済み検索が 0 件の初期状態で「絞込」が折りたたまれているとき、検索フォーム直下に保存済み検索帯が表示されないこと（M61 レイアウト維持）を確認する。
   - 「絞込」を展開して検索語・タグ・フォルダ・形式・ピン留め・並び順の任意の組み合わせを設定し、「現在の条件を保存」→名前欄（「検索条件の名前…」）へ名前を入力→「保存」を押す。
   - 確認項目: トースト通知「検索条件を保存しました。」が表示され、検索フォーム下に保存済み検索チップが追加されてアクティブ表示になること。「解除」で条件をリセットしたあとチップを 1 クリックすると全絞込条件が即座に復元されること。ページ再読込や別ブラウザ（同一アカウント）でも保存済み検索が復元され、チップの `×` ボタンで削除できること。
3. **「プレビュー」専用モード内検索（横書き・縦書き・長文・ダークモード）**:
   - 300 段落以上あり末尾付近にもキーワードを含む Markdown 文書を開き、「プレビュー」モードへ切り替える。
   - `Ctrl+F`（macOS は `Cmd+F`）またはツールバーメニューの「検索・置換」をクリックし、キーワードを入力する。
   - 確認項目: 検索パネルが開き、置換トグルおよび置換入力欄は非表示、`.*` ボタンは無効化されてツールチップ案内が出ること。プレビュー本文の一致箇所が `<mark>` でハイライトされ、アクティブ一致が別色で強調されること。`Enter` / `Shift+Enter`・`次へ` / `前へ` で一致箇所を循環移動でき、先頭から「前へ」で 250 ブロック超の末尾一致へ移動した際に省略表示が自動展開されて該当 `<mark>` へスクロールすること。縦書きプレビューおよびダークモードでも視認性が確保され、「編集」モードへ戻すと同一クエリが CodeMirror 側へ自動反映されること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Search,Api,Preferences}.hs`、`src/server/src/TamaTsuzura/Server/Storage.hs`、`src/client/src-core/TamaTsuzura/Client/{Markdown,EditorBridge,OfflineSync,I18n,State,State/Helpers,Action,Logic,App,Update/Core,Update/Documents,Update/Editor,Update/Nav,Update/OfflineSync,Update/PrefsSync,View/List,View/Editor}.hs`、`src/client/web/{editor-entry.js,editor/commands.js,editor/shortcuts.js,bridge/offline-store.js,styles/list.css,styles/preview.css}` の変更時。

---

### MT-83: クイックスイッチャー全件カバレッジ・一致ハイライト・MRU 永続化・`@` 見出し／`:` 行ジャンプ（M65 Phase 3）

**確認したいこと**: （1）サイドバーが別フォルダ・タグ・検索語で絞り込み中であっても、クイックスイッチャー（`Ctrl+Alt+K` / `Cmd+Option+K` または **クイック切替** ボタン）を開くと稼働中全件（最大 200 件＋入力時 200ms デバウンス FTS5 検索）から文書を検索でき、一致文字が `<mark class="tt-palette-match-mark">` でハイライトされること、（2）文書を切り替えた後にページを再読み込みしても MRU 履歴（`user_local_state.recentDocIds`、端末ローカル・サーバ設定未同期）が復元され「最近」バッジ付きで上位表示されること、（3）パレット入力欄の先頭 `@`（全角 `＠` 可）で現在 Markdown 文書の見出しジャンプ、`>`（全角 `＞` 可）でコマンドパレット切替、`:`（全角 `：` 可）で行番号ジャンプ（250 ブロック超の `ModePreview` 自動展開スクロールおよび範囲外行数の最終行クランプ含む）が動作すること、（4）ステータスバーの行・列表示ボタン（`.tt-status-cursor-btn`）をクリックすると `:` 入力済み・末尾キャレット位置で行ジャンプパレットが開き、そのまま数字を打鍵して `Enter` でジャンプでき、360px モバイル画面でも横溢れしないこと。

**手順**:
1. **クイックスイッチャー全件検索・一致ハイライト・MRU リロード永続化**:
   - 異なるフォルダに複数文書を作成し、サイドバーの検索欄やフォルダフィルタで一方の文書のみが表示される状態にする。
   - `Ctrl+Alt+K`（macOS は `Cmd+Option+K`）または **クイック切替** ボタンでクイックスイッチャーを開き、サイドバーに表示されていない別フォルダ文書のキーワードを入力する。
   - 確認項目: サイドバーの絞り込み条件に縛られず対象文書が候補に現れ、タイトル／フォルダ／タグの一致箇所がハイライト表示されること。候補を選択して開いたあとページを再読み込みし、再度クイックスイッチャーを開くと先ほど開いた文書に「最近」バッジが付いて上位に表示されること。
2. **`@` 見出しジャンプ・`:` 行ジャンプ・`>` コマンド切替**:
   - 260 段落以上の長い Markdown 文書（冒頭と末尾付近にそれぞれ見出しを配置）を開き、クイックスイッチャーへ `@終章` 等と入力する。
   - 確認項目: 見出しレベル（`H1`〜`H6`）・ハイライト済み見出し名・行番号（`L...`）が表示され、`Enter` またはクリックで該当見出しへジャンプしてパレットが閉じること（`ModePreview` 中は 250 ブロック超も自動展開されてスクロールすること）。
   - 続いてパレットで `>指定行` を入力して「指定行へジャンプ」を選択するか、エディタ下部ステータスバーの行・列表示ボタンをクリックする。
   - 確認項目: 入力欄に `:` が入力済み・キャレットが末尾に置かれた状態で開き、そのまま数字（半角または全角 `４２` 等）を打鍵して `Enter` を押すと該当行へジャンプすること（総行数超過時は最終行クランプ案内が表示され最終行へ移動すること）。
3. **モバイル 360px・ダークモード・ハイコントラスト確認**:
   - 360×640 の狭幅画面でステータスバー行・列ボタンから行ジャンプモーダルおよびクイックスイッチャーを開閉し、横スクロールが発生せずステータスバーが 1 行に収まることを確認する。ダークモードでも `<mark class="tt-palette-match-mark">` の視認性が保たれることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{QuickPalette,I18n,OfflineSync,State,State/Helpers,Action,App,Update/Editor,Update/Display,Update/PrefsSync,View/Modals,View/Editor}.hs`、`src/client/web/{editor/commands.js,styles/navigation-organize.css,styles/macros-print-stats.css}` の変更時。

---

### MT-84: 文書複数選択・一括操作バー・フォルダ管理・タグ件数＆一括管理（M66 Phase 1）

**確認したいこと**: （1）サイドバーの **複数選択** ボタンで複数選択モードへ切り替え、チェックボックスまたは行クリックで複数文書を選択（全選択・解除・最大 200 件上限制御含む）し、一括操作バーからフォルダ移動（未分類ルート戻し含む）・タグ追加／削除・ピン留め／解除・ゴミ箱移動・ゴミ箱タブでの復元／二段階確認付き完全削除が原子的に機能すること、（2）ゴミ箱タブの「すべて復元」「ゴミ箱を空にする」が `POST /api/documents/batch` バッチ処理で高速完了し、選択中文書やキャッシュ・MRU が整合すること、（3）フォルダ階層ツリー各行の `+` ボタンからそのフォルダ配下へ直接新規文書を作成でき（未保存変更時は確認モーダル経由）、`…` ボタンのインライン管理パネルから配下サブフォルダを含む一括リネーム・削除（ルート退避／二段階確認付きゴミ箱移動）が実行でき、絞り込み中フォルダや折りたたみ状態が追従更新されること、（4）タグ絞込セレクトに `#タグ (件数)` が表示され、**タグ管理** パネルからリネーム／既存タグへの重複マージ・二段階確認付き一括削除（スラッシュ含むタグ例 `C/C++` 含む）が動作し、オフライン時は一括／管理操作が安全に抑止され明快な案内が出ること、（5）360px/320px モバイル画面およびダークモード・`forced-colors: active` で横溢れや操作不能がないこと。

**手順**:
1. **複数選択・一括操作バー（稼働中タブ＆ゴミ箱タブ）**:
   - ログイン後に複数文書（例: 3 件）を作成し、サイドバー一覧ヘッダの **複数選択** をクリックする。
   - 確認項目: 各文書行にチェックボックスが表示され、上部へ一括操作バー（`0件選択`・`全選択`・`解除`・`移動`・`タグ追加`・`タグ削除`・`ピン留め`・`ピン解除`・`ゴミ箱へ`）が現れること。行またはチェックボックスで 2 件を選択し、**移動**→フォルダ名入力→**適用**、**タグ追加**→カンマ区切り入力→**適用**、**ピン留め**、**ゴミ箱へ** を順に実行し、いずれも 1 リクエストで反映され一覧・フォルダ件数・タグ件数が最新化されること。
   - ゴミ箱タブへ切り替えて **複数選択** → 対象選択 → **復元** および **完全削除**（確認モーダル経由）が機能し、「すべて復元」「ゴミ箱を空にする」も正常完了すること。
2. **フォルダツリー行からの配下新規作成＆フォルダリネーム／削除**:
   - 「絞込」を展開してフォルダ階層ツリーを表示し、任意フォルダ行の `+` ボタンをクリックする。
   - 確認項目: そのフォルダが初期設定された新規文書が作成されること（未保存編集中に押した場合は未保存確認ダイアログが開くこと）。
   - 続いてフォルダ行の `…` ボタンを押し、管理パネルからフォルダ名を変更して **名前変更** を押す。
   - 確認項目: 該当フォルダおよび配下サブフォルダの文書が一括改名され、絞り込み中だったフォルダフィルタも新パスへ追従すること。同様に **ルートへ退避して削除** および **配下をゴミ箱へ**（二段階確認ボタン）の動作を確認する。
3. **タグ件数表示・タグ管理（リネーム／統合・スラッシュ付きタグ削除）・オフライン保護・モバイル確認**:
   - タグ絞込セレクトに `#タグ名 (件数)` が表示されること、**タグ管理** を開いてタグを選択し別名へリネーム／既存タグ名へ統合できること、スラッシュ付きタグ（例: `C/C++`）を選択して二段階確認で所有する全文書（ゴミ箱内を含む）から一括削除できることを確認する。
   - DevTools で Network を Offline にして複数選択バーや管理操作を確認し、オンライン専用エラー案内が出て誤動作しないこと、また 360×640 モバイル幅・ダークモードで横スクロールが発生しないことを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Api,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,I18n,OfflineSync,State,State/Helpers,Logic,Action,App,Update/Core,Update/Nav,Update/Documents,View/List,View/Modals}.hs`、`src/client/web/styles/navigation-organize.css` の変更時。

---

### MT-85: ZIP／YAML Frontmatter インポート・通常 `.md` 任意 Frontmatter 復元・ドラッグ＆ドロップ・複数ファイル逐次取込（M66 Phase 2）

**確認したいこと**: （1）M52 のフォルダ階層＋YAML Frontmatter 付き ZIP エクスポートで生成した `.zip` ファイルを「バックアップ復元・ZIP 一括出力」モーダルの **JSON / ZIP ファイルを選択** または画面へのドラッグ＆ドロップで読み込み、事前プレビュー統計（総件数・復元可能・作成予定・重複スキップ・検証エラー）・重複ポリシー（全件新規／既存スキップ）・フォルダ／タグ／ピン留め／形式・本文の完全往復復元（オンライン＆オフライン双方、クォータ到達時の安全中断、キャンセル中断を含む）が機能すること、（2）暗号化 ZIP・パストラバーサル（`../`）・異常圧縮比（ZIP bomb）・破損／非テキスト混在 ZIP が安全に拒否または個別検証エラーとして案内され、macOS 作成 ZIP の `__MACOSX/`・`.DS_Store`・`._*` が無視されること、（3）モーダル内の「通常 `.md` インポート時に YAML Frontmatter を復元」チェックボックスが既定 OFF のまま従来の生本文インポートを維持し、ON にすると単一／複数 `.md` インポートおよびドラッグ＆ドロップ時に先頭 YAML Frontmatter（タイトル・形式・フォルダ・タグ・ピン留め）が安全クランプ付きで復元・本文剥離されること、（4）サイドバー／エディタ／ワークスペースへの `.md`・`.txt`・`.json`・`.zip` ドラッグ＆ドロップでオーバーレイ表示・未保存編集中ドキュメントの保存／破棄／キャンセル確認・未対応拡張子や混在バックアップ時のエラー案内が動作すること、（5）複数 `.md`/`.txt` ファイル同時選択またはドロップ時に 1 ファイルずつ逐次読込・送信され、上部バナーへ進捗バーと **キャンセル** ボタンが表示され、途中キャンセルやクォータ上限到達時に残ファイル読み込みを即中断できること。

**手順**:
1. **フォルダ階層＋YAML Frontmatter 付き ZIP の往復インポート**:
   - 異なるフォルダ（例: `小説/本編`・ルート直下）・タグ・ピン留め ON・Markdown／PlainText 混在・先頭空行付き本文の文書群を用意し、サイドバー **復元・ZIP** → **ZIP を出力** で `.zip` をダウンロードする。
   - **JSON / ZIP ファイルを選択** からダウンロードした `.zip` を選択する。
   - 確認項目: プレビューに総件数・復元可能・作成予定・重複スキップ・検証エラーが表示され、「既存の稼働中文書と重複するエントリをスキップ」に切り替えると既存文書がすべて重複スキップと判定されること。「すべて新規文書として取り込む」で **復元を実行** を押すと進捗バーが順次進み、完了後にタイトル・フォルダ階層・タグ・ピン留め・形式・本文（Frontmatter 剥離済み・先頭空行含む）が完全一致で新規復元されること。
   - 画像ファイル（`.png`）や 5 MiB 超ファイルを含むテスト `.zip` を読み込むと、非対象ファイルのみ「検証エラーとなったエントリ」に一覧表示され、有効な `.md`/`.txt` は問題なく復元できることを確認する。暗号化 ZIP や `../` パスを含む ZIP は読み込み時にエラーバナーで拒否されることを確認する。
2. **通常 `.md` インポートの任意 YAML Frontmatter 復元**:
   - 先頭に `---\ntitle: "FM題名"\nfolder: "検証/FM"\ntags:\n  - "FMタグ"\nis_pinned: true\n---\n\n本文テスト` を含む `sample.md` を用意する。
   - 既定（チェック OFF）のままヘッダ **インポート** から `sample.md` を取り込む。
   - 確認項目: タイトルが `sample`、本文先頭に `---` がそのまま残り、現在のサイドバー絞り込みフォルダ／タグが適用されること。
   - 続いて **復元・ZIP** モーダル内の **通常 .md インポート時に YAML Frontmatter を復元** を ON にし、同じ `sample.md` をインポートする。
   - 確認項目: タイトル `FM題名`・フォルダ `検証/FM`・タグ `FMタグ`・ピン留め ON・本文 `本文テスト` として作成されること。
3. **ドラッグ＆ドロップ取り込みと未保存変更ガード**:
   - ワークスペース画面へ `.md` ファイルをドラッグして重ねる。
   - 確認項目: 画面全体へ破線枠のドロップオーバーレイが表示され、ウィンドウ外へドラッグすると消えること。未保存変更がない状態でドロップすると即インポートされ、未保存変更がある状態でドロップすると「保存して進む／破棄して進む／キャンセル」モーダルが開くこと（キャンセルでインポート中止）。
   - `.zip` または `.json` ファイルをドロップすると「バックアップ復元・ZIP 一括出力」モーダルが自動で開き事前プレビューが表示されること。`.png` 等の未対応ファイル単体や `.zip` と `.md` の同時ドロップでは適切なエラーバナーが表示され、ブラウザ標準のファイル遷移が発生しないこと。
4. **複数ファイル逐次インポート（進捗・キャンセル・オフライン）**:
   - 5 件以上の `.md` / `.txt` ファイルを複数選択（または同時ドロップ）でインポートする。
   - 確認項目: 画面上部通知領域に「ファイルをインポート中... (X / N件)」とプログレスバー・**キャンセル** ボタンが表示され、途中キャンセルすると残ファイルの送信が止まり作成済み件数が通知されること。
   - DevTools で Network を Offline にして複数 `.md` または `.zip` の復元を実行し、ローカル文書として作成されオンライン復帰後に自動同期されること。ダークモード・`forced-colors: active`・360×640 モバイル幅でもモーダルや進捗バナーが横溢れしないこと。

**再実施が必要になる変更**: `src/client/web/bridge/{zip-reader.js,file-transfer.js}`、`src/client/web/{browser-bridge.js,styles/backup-diff-sync.css}`、`src/client/src-core/TamaTsuzura/Client/{BackupZip,FileTransfer,I18n,State,State/Helpers,Action,App,Update/Core,Update/Auth,Update/Documents,Update/OfflineSync,Update/Nav,Update/BackupExport,Update/Editor,View,View/Chrome,View/Modals}.hs` の変更時。

---

### MT-86: 文書テンプレート機能（SQLite 永続化・変数展開・コマンドパレット・オフラインキャッシュ）（M66 Phase 3）

**確認したいこと**: （1）ヘッダ（狭幅時は `≡` メニュー内）の **テンプレート** ボタンまたはコマンドパレット（`テンプレートから新規作成・管理`）から文書テンプレートモーダルを開き、新規テンプレートの登録・編集・二段階確認付き削除・現在開いている文書からの取り込み（タイトル・本文・形式・フォルダ・タグ）が SQLite（`document_templates`、ユーザーあたり上限 100 件・本文 64 KiB 上限）へ永続化されリロード後も維持されること、（2）新規作成タイトル入力欄と展開プレビュー、および **この雛形で作成**／コマンドパレットからの個別テンプレート直接実行で、`{{date}}`・`{{datetime}}`・`{{time}}`・`{{year}}`・`{{month}}`・`{{day}}`・`{{title}}` がブラウザのローカルタイムゾーンで 1 パス展開され（展開結果中の `{{...}}` は二重展開されない）、未保存編集中は確認モーダルで保護されること、（3）オンライン取得済みテンプレートが IndexedDB（`cached_templates` ストア、端末ローカルキャッシュ・M54 設定同期対象外・ログアウト時全消去）へ自動保存され、オフライン時はテンプレート登録／編集／削除が読み取り専用バナー付きで安全抑止されつつキャッシュ済みテンプレートからの新規作成（`local-*` 作成→オンライン復帰同期）が動作すること、（4）別ユーザーから他人のテンプレートへ更新・削除できない所有者分離、および 360×640 モバイル画面・ダークモード・`forced-colors: active` で横溢れゼロ・ボタン操作可能であること。

**手順**:
1. **テンプレート登録・現在文書取り込み・ライブ変数展開プレビュー・新規作成**:
   - ログイン後に任意の文書を開き、ヘッダ（狭幅時は `≡` メニュー内）の **テンプレート** をクリックしてテンプレートモーダルを開く。
   - フォームの **現在の文書を取り込む** を押し、現在文書のタイトル・本文・形式・フォルダ・タグがフォームへ自動入力されることを確認する。
   - テンプレート名（例: `日報テンプレート`）・タイトル雛形（`日報 {{date}} {{title}}`）・本文雛形（`# {{title}}\n作成日時: {{datetime}}\n`）・既定フォルダ・既定タグを設定して **テンプレートを登録** を押す。
   - 確認項目: 一覧へカードが追加され登録数バッジ（`N / 100`）が更新されること。上部の「新規文書のタイトル」欄へ `週次確認` と入力して **プレビュー** を開くと、`日報 YYYY-MM-DD 週次確認` および展開済み本文が表示されること。
   - **この雛形で作成** を押す（未保存変更がある場合は確認ダイアログが出ること）。
   - 確認項目: モーダルが閉じ、変数展開済みのタイトル・本文およびテンプレート既定の形式・フォルダ・タグを持つ新規文書が開くこと。
2. **編集・コマンドパレット直接作成・オフラインキャッシュ作成・二段階削除**:
   - テンプレートモーダルで対象カードの **編集** を押して名前・内容を変更し **変更を保存** を押したあと、ページを再読み込みする。
   - 確認項目: 更新後のテンプレート内容が維持されていること。
   - コマンドパレット（`Ctrl+Shift+P` またはクイックスイッチャーで `>テンプレート名`）から個別テンプレートを選択して実行し、そのままテンプレートから新規文書が作成されることを確認する。
   - DevTools で Network を Offline にしてテンプレートモーダルを開く。
   - 確認項目: オフライン読み取り専用バナーが表示され、編集／削除／登録ボタンは無効化される一方、キャッシュ済みカードの **この雛形で作成** は有効であり、押下するとオフラインローカル文書として作成されオンライン復帰後に自動同期されること。
   - オンライン復帰後、対象カードの **削除** → **削除確定** で二段階削除し、一覧から消えることを確認する。
3. **モバイル 360×640・ダークモード・ハイコントラスト確認**:
   - 画面幅 360×640（タッチ有効）で `≡` メニュー → **テンプレート** を開き、テンプレート一覧とフォームが潰れずスクロール操作でき横溢れゼロであること、ダークモードおよび `forced-colors: active` で視認性が保たれることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Template,Validation,Api}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Schema,Storage/Templates,Storage/Types}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,OfflineSync,QuickPalette,I18n,State,State/Helpers,Action,App,Update/Core,Update/Templates,Update/PrefsSync,Update/Nav,Update/Documents,Update/OfflineSync,Update/Editor,View/Chrome,View/Modals}.hs`、`src/client/web/styles/navigation-organize.css`、`docs/api/openapi.yaml`、`scripts/test-live-api.py`、`e2e/tests/42-m66-organize-import-templates.spec.mjs` の変更時。

---

### MT-87: PlainText プレビュー・拡張 Markdown・プレビュー上タスク直接トグル・コード構文ハイライト（M67 Phase 1）

**確認したいこと**: （1）プレーンテキスト文書（`FormatPlainText`）でも **編集 / 分割 / プレビュー** 切替、`Ctrl+Alt+P` / `⌘⌥P` ショートカット、**縦書き** 組版（縦中横・ルビ・傍点）、分割リサイズ／スクロール同期、および文書別表示モード記憶が利用でき、Markdown 記法（`# 見出し`・`**太字**` 等）は誤解釈されない一方、アウトライン・折りたたみは Markdown 専用ガードのまま維持されること、（2）Markdown プレビューおよびスタンドアロン HTML 出力で、YAML Frontmatter カード（通常水平線との誤認なし）、CJK 文字間ソフトブレイクの不要スペース抑止、表示設定バー詳細設定の **Markdown 改行**（`標準` / `改行を反映`、端末ローカル永続化）、脚注（`[^1]` 出現順連番・双方向ジャンプ・未使用脚注非表示）、5 種コールアウト（`[!NOTE]`/`[!TIP]`/`[!IMPORTANT]`/`[!WARNING]`/`[!CAUTION]`）、参照スタイルリンク／画像（危険スキーム拒否）、動的 `[TOC]`、リンク／画像 `title` 属性がライト／ダーク／縦書き／印刷で正しく描画されること、（3）編集可能な Markdown 文書の分割／プレビュー上でタスクリストのチェックボックスを直接クリックすると元 Markdown の `[ ]` ↔ `[x]` が即座にトグルされて未保存状態になり、CodeMirror 側で `Ctrl+Z` / `⌘Z` により Undo でき、ゴミ箱（読み取り専用）文書では従来通りチェックボックス無効であること、ならびに（4）フェンスコードブロック（JS/TS・JSON・HTML・CSS・Python・Haskell・Shell・SQL・YAML・Rust・Go・C/C++/Java・Diff）がプレビュー・検索ハイライト重畳・スタンドアロン HTML のすべてで視認性の高い構文色分けで描画されること。

**手順**:
1. **PlainText 横書き／縦書き／分割プレビューと表示モード記憶**:
   - 形式を `プレーンテキスト` にした新規文書を作成し、`# 見出しではない\n第12章\n｜漢字《かんじ》と《《傍点》》` を入力する。
   - **分割**・**プレビュー**・**縦書き** ボタンおよび `Ctrl+Alt+P` / `⌘⌥P` ショートカットを操作する。
   - 確認項目: `# 見出しではない` がそのまま段落テキストとして表示され、ルビ・傍点・2 桁縦中横（`12`）が正しく描画されること。アウトラインボタンおよび Markdown 入力補助バーは非表示のまま維持され、他文書へ往復しても当該プレーンテキスト文書の表示モードが記憶・復元されること。
2. **拡張 Markdown 記法・CJK ソフトブレイク・`Markdown 改行` 設定**:
   - Markdown 文書に YAML Frontmatter（`---`〜`---`）・`[TOC]`・日本語改行段落・英語改行段落・脚注（`[^a]`/`[^b]`）・コールアウト 5 種・参照リンク／画像・`title` 付きリンク・Haskell / Diff コードブロックを入力し **プレビュー** で確認する。
   - 確認項目: 先頭メタデータカード、`[TOC]` からの見出しアンカージャンプ、日本語行間のスペース抑止と英語行間のスペース保持、脚注参照 `[1]`→末尾脚注→`↩` 戻りジャンプ、5 種コールアウト枠色、ホバー時 `title` ツールチップ、コードブロック構文色分け（ライト／ダーク／印刷／縦書き）が確認できること。
   - **表示** → **詳細設定** の **Markdown 改行** を **改行を反映** へ切り替え、単一改行が `<br>` として折り返されること、また **形式変換出力**（HTML 形式）にも構文ハイライトと改行設定が反映されることを確認する。
3. **プレビュー上タスクリスト直接トグルと Undo・読み取り専用ガード**:
   - Markdown 文書に `- [ ] タスク1\n- [x] タスク2` を入力し **分割** 表示でプレビュー側の 1 行目チェックボックスをクリックする。
   - 確認項目: 左ペインのエディタ本文が即座に `- [x] タスク1` へ更新され未保存状態になること。エディタ側で `Ctrl+Z` / `⌘Z` を押すと `- [ ] タスク1` へ Undo できること。
   - 文書を保存して **ゴミ箱へ** 移動し、ゴミ箱タブから **プレビュー** で開いてチェックボックスが `disabled` でクリック不可であることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{CodeHighlight,Markdown,OfflineSync,State,State/Helpers,Action,I18n,Logic,App,FileTransfer,Update/Core,Update/Display,Update/Documents,Update/Editor,Update/OfflineSync,Update/BackupExport,View/Chrome,View/Editor}.hs`、`src/client/web/bridge/layout-scroll.js`、`src/client/web/editor/shortcuts.js`、`src/client/web/styles/{tokens,preview,writing-modes,macros-print-stats}.css`、`src/client/test/Spec.hs`、`src/client/web/browser-bridge.test.mjs`、`e2e/tests/{10-keyboard-shortcuts,35-m59-markdown-task-checkbox-visibility,38-m62-doc-preview-mode-persistence,43-m67-markdown-novel-stats-backlinks}.spec.mjs` の変更時。

---

### MT-88: 縦書き組版深化・スタンドアロン縦書き HTML 補助・CodeMirror ルビハイライト／スマートペースト／テーブル編集／タスク完了切替／番号付きリスト自動リナンバリング（M67 Phase 2）

**確認したいこと**: （1）縦書きプレビューおよびスタンドアロン縦書き HTML で、全角 2 文字感嘆符／疑問符（`！？`/`！！`/`？？`/`？！`）および 1 桁半角数字（`第1章`・`9月5日` 等、`v1`/`1px`/`1.5` 除外）が縦中横描画され、ライブ縦書きに `text-align: justify`・`line-break: strict` と **縦書き字下げ** オプション（会話文 `「`/`『`・全角空白始まりは自動除外、端末ローカル永続化）が効くこと、またスタンドアロン縦書き HTML を単体で開いた際に縦マウスホイールで右→左へ横スクロールでき印刷プレビューで文書タイトルが出力されること、（2）CodeMirror エディタ上でルビ・傍点が構文色分けされ、閉じ忘れ（`《《...`・`｜...《...`・単独全角 `｜`）や 10 文字超／64 文字超の親文字にインライン注意表示（ツールチップ付き）が出ること（コード内・ASCII `|` は誤検出なし）、（3）Markdown 編集時に選択テキストへ `https://...` URL を貼り付けると自動で `[選択テキスト](URL)` リンク化され、表計算からの TSV を貼り付けると自動で GFM テーブル化されること（コードブロック／インラインコード内では生テキストのまま貼り付け）、（4）Markdown 補助バーの **表** ボタンまたはコマンドパレットからテーブルを挿入でき、テーブル内で `Tab`/`Shift+Tab` によるセル移動（区切り行スキップ・末尾セルでの新規行自動追加）とコマンドパレットからの行追加／行削除／列追加／列削除が動作すること、（5）`Ctrl+Alt+9` / `⌘⌥9`（`ScToggleTaskDone`、書式切替 `ScChecklist` と独立・カスタマイズ可能）でタスクリスト `[ ]` ↔ `[x]` を切り替えられ、番号付きリスト内の `Enter` / `Tab` / `Shift+Tab` およびコマンドパレット `番号付きリストを連番に振り直す` で連番が自動維持されること。

**手順**:
1. **縦書き組版・縦書き字下げ・スタンドアロン縦書き HTML**:
   - Markdown 文書に `第1章の驚愕！？\n\n通常の地の文段落です。\n\n「会話文は字下げされない」` を入力し、**縦書きプレビュー** へ切り替える。
   - **表示** → **詳細設定** の **縦書き字下げ** を **1字下げ** へ切り替え、地の文段落のみ先頭 1 字下げされ会話文段落は字下げされないこと、および `1` と `！？` が縦中横で描画されることを確認する。
   - **形式変換出力** から `HTML（縦書き）` をダウンロードしてブラウザで直接開き、長文時にマウスホイール上下で右→左へ横スクロールできること、およびブラウザの印刷プレビュー（`Ctrl+P` / `⌘P`）で先頭に文書タイトルが出力されることを確認する。
2. **CodeMirror ルビ・傍点ハイライト＆注意表示・スマートペースト**:
   - エディタに `｜銀河《ぎんが》 《《強調》》 《《閉じ忘れ ｜一二三四五六七八九十壱《ながい》` を入力する。
   - 確認項目: ルビ親文字・読み・傍点がライト／ダーク双方で色分けされ、`《《閉じ忘れ` に赤い波線注意表示、11 文字親文字に黄色の点線注意表示とホバー時ツールチップが表示されること。
   - Markdown モードで任意の単語を選択し、クリップボードにコピーした `https://example.com` を `Ctrl+V` / `⌘V` で貼り付けて `[単語](https://example.com)` になること、また複数行のタブ区切りテキスト（例: `項目\t数\nA\t1`）を貼り付けて GFM テーブルへ自動変換されることを確認する。
3. **Markdown テーブル編集・タスク完了切替ショートカット・番号付きリスト自動リナンバリング**:
   - Markdown 補助バーの **表** を押し、挿入された 3×2 テーブル内で `Tab` / `Shift+Tab` を押して区切り行を飛ばしながらセル移動し、末尾セルで `Tab` を押すと新しい空行が自動追加されることを確認する。コマンドパレットから `テーブル: 右に列を追加` / `テーブル: 現在の列を削除` / `テーブル: 下に行を追加` / `テーブル: 現在の行を削除` を実行し期待通り反映されることを確認する。
   - `- [ ] 確認項目` の行で `Ctrl+Alt+9`（macOS は `⌘⌥9`）を押し `- [x] 確認項目` ↔ `- [ ] 確認項目` がトグルされること（`Ctrl+Shift+9` のチェックリスト書式切替と独立していること）を確認する。
   - `1. 最初\n2. 二番目\n3. 三番目` の 1 行目末尾で `Enter` を押し後続番号が自動で `3. 二番目`・`4. 三番目` へ繰り上がること、および `Tab` で字下げした項目が `1.` へリセットされ後続親項目が詰め直されることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Ruby.hs`、`src/client/src-core/TamaTsuzura/Client/{Markdown,Shortcuts,Macro,OfflineSync,EditorBridge,QuickPalette,I18n,Action,App,Update/Display,Update/Editor,View/Chrome,View/Editor}.hs`、`src/client/web/{editor-assist.js,markdown-edit.js,shortcut-keymap.js,macro-engine.js,editor-entry.js}`、`src/client/web/editor/{extensions,shortcuts,commands,macro-runner}.js`、`src/client/web/bridge/layout-scroll.js`、`src/client/web/styles/writing-modes.css`、`e2e/tests/{27-m49-vertical-preview-and-html-export,43-m67-markdown-novel-stats-backlinks}.spec.mjs` の変更時。

---

### MT-89: 実本文執筆統計・章別文字数・形式変換プレビュー／サイト警告／リッチ HTML コピー・文書間リンク補完＆バックリンク（M67 Phase 3）

**確認したいこと**: （1）Markdown 文書の実本文文字数が YAML Frontmatter・Markdown 記号（`#`, `**`, `[text](url)` の URL、HTML コメント等）・ルビ／傍点記号を除いた真の本文文字数として算出され、PlainText では Markdown 記号をそのまま計上しつつルビ／傍点記号のみ除外されること、（2）ライブアウトラインの各見出しにセクション配下の実本文文字数（例: `450字`）が併記され、執筆統計ポップオーバーに選択範囲の原稿用紙換算・漢字率・会話文比率（`「…」` / `『…』`）・読了速度プリセット（`400 / 500 / 600 / 800 字/分`、端末ローカル永続化）が表示・反映されること、（3）形式変換エクスポートモーダルに変換結果プレビュー（長文時は先頭 4,000 文字表示＋注記）と投稿サイト互換チェック警告（なろう／カクヨム親文字 10 文字・読み 20 文字超過、なろう非対応 `《《...》》` 傍点、長文目安超過）が表示され、HTML 出力時に「リッチテキストをコピー (HTML)」と「HTML ソースをコピー」が利用でき、前回選択した出力オプションがリロード後も復元され、コードブロック／インラインコード内の `《` が小説サイト出力でルビ誤解釈されないこと、（4）Markdown 編集時に `[[` 入力で既存文書タイトルの補完ポップアップが表示され（IME 変換中・コードブロック内・PlainText では抑止）、`Enter` / `Tab` / クリックで `[[タイトル]]` が安全挿入（自動閉じ `]]` を二重化しない）されること、（5）プレビュー上の `[[文書タイトル]]`（一致済み／未作成）および `/documents/<id>` リンクがページ再読み込みなしで SPA 遷移（未保存確認付き・未作成は通知）でき、整理パネル内の「バックリンク（この文書へのリンク）」に参照元一覧と抜粋スニペットが表示され、オフライン時はキャッシュからのローカル算出フォールバック（`オフラインキャッシュ` バッジ付き）が動作すること。

**手順**:
1. **実本文文字数・章別文字数・執筆統計詳細**:
   - Markdown 文書へ YAML Frontmatter・見出し `# 第一章` / `## 第一節`・太字 `**重要**`・リンク `[詳細](https://example.com)`・会話文 `「こんにちは」` を入力する。
   - アウトラインパネルを開き、各見出し右側にセクション配下の実本文文字数が表示されること、およびステータスバーから執筆統計ポップオーバーを開き、漢字率・会話文比率・読了速度プリセット（`400 / 500 / 600 / 800 字/分`）が表示されることを確認する。
   - エディタ上で本文の一部を選択した状態で統計ポップオーバーを開き、選択文字数横に `（原稿用紙 X枚）` が併記されることを確認する。読了速度を `800字/分` へ変更しページ再読み込み後も維持されることを確認する。
2. **形式変換プレビュー・投稿サイト警告・リッチ HTML コピー・前回設定記憶**:
   - `｜一二三四五六七八九十一《よみ》`・`《《傍点》》`・コードブロック内 `a《b》` を含む文書で **形式変換出力** モーダルを開く。
   - 出力形式を **小説家になろう**、傍点変換を **カクヨム形式** に変更し、変換結果プレビューにコード内の `《` が `｜《` へエスケープされていること、および「投稿サイト互換チェック」に親文字 10 文字超過と非対応傍点の警告が表示されることを確認する。
   - ページを再読み込みして再度 **形式変換出力** モーダルを開き、前回の出力形式設定が復元されていることを確認する。
   - 出力形式を **スタンドアロン HTML** へ切り替え、**リッチテキストをコピー (HTML)** をクリックして Word / Google Docs / 任意の `contenteditable` 欄へ貼り付け、見出し・太字・ルビ書式付きで貼り付けられること（対応外環境ではプレーンテキストへ安全フォールバックすること）を確認する。
3. **`[[文書タイトル]]` 補完・プレビュー SPA 遷移・バックリンク（オンライン／オフライン）**:
   - 文書 A（タイトル `世界観設定`）と文書 B（Markdown）を作成する。文書 B で `[[世界` と入力し、補完ポップアップに `世界観設定` が表示されること、`ArrowDown`/`Enter` またはクリックで `[[世界観設定]]` が挿入されることを確認する。コードブロック内や IME 変換中に誤発火しないことも確認する。
   - 文書 B へ `[直接リンク](/documents/<文書AのID>)` および `[[未作成タイトル]]` も追記して保存し、プレビュー表示で `[[世界観設定]]` と直接リンクをクリックしてフルリロードなしに文書 A へ遷移すること、および `[[未作成タイトル]]` クリック時に未一致通知が出ることを確認する。
   - 文書 A で整理パネル（フォルダ・タグ）を開き、「バックリンク（この文書へのリンク）」に文書 B と抜粋スニペットが表示され、クリックで文書 B へ遷移できることを確認する。さらに DevTools で Network を Offline にして **再読込** を押し、`オフラインキャッシュ` バッジ付きでバックリンクが維持されること、および 360×640 モバイル幅・ダークモードでも表示崩れがないことを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{DocLink,Text}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Schema}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Api,EditorBridge,Markdown,FileTransfer,OfflineSync,I18n,State,State/Helpers,Action,App,Update/Core,Update/Display,Update/Documents,Update/BackupExport,Update/Editor,Update/Revisions,View/Editor,View/Modals}.hs`、`src/client/web/{editor-assist.js,editor-entry.js}`、`src/client/web/editor/{extensions,commands}.js`、`src/client/web/bridge/{layout-scroll,file-transfer}.js`、`src/client/web/styles/{preview,writing-modes}.css`、`scripts/test-live-api.py`、`e2e/tests/{24-m46-writing-stats-and-export-copy,43-m67-markdown-novel-stats-backlinks}.spec.mjs` の変更時。

---

### MT-90: リビジョン変更メモ・名前付きスナップショット・履歴フィルタ／検索・編集中ドラフト比較・個別コンテキスト行数・分岐複製・コピー／ダウンロード（M68 Phase 1）

**確認したいこと**: （1）保存前差分モーダル（**差分確認**）で本文・タイトル・形式の変更がある場合に「スナップショット名（任意）」（最大 80 文字）および「リビジョンメモ（任意）」（最大 500 文字）を入力してオンライン／オフライン双方で保存でき、保存後のリビジョン履歴にラベルバッジ・変更メモ・`+N / -M` 行数統計が表示され、メタデータのみ変更時（フォルダ・タグのみ変更）は新リビジョンを作成しない旨の案内が表示されること、（2）履歴パネルの **名前付きのみ** トグルおよびキーワード検索（タイトル・変更メモ・スナップショット名・`rN` を対象とした AND / `-除外` 検索）と **クリア** 導線がページネーションと整合して動作すること、（3）単一リビジョンの **差分** タブで **前後行数** セレクト（`変更のみ (0行)` / `前後 3 行 (標準)` / `前後 5 行` / `前後 10 行` / `前後 20 行` / `前後 50 行`）を切り替えられ、**編集中と比較** タブで選択リビジョンと現在の未保存エディタ内容のライブ差分（`+N / -M`・前後行数切替）を追加 API 通信なしで確認できること、（4）選択リビジョンのスナップショット名・メモを **メモ・ラベル編集** から後から追記／変更／空欄クリアでき（**名前付きのみ** 有効時にラベルを消すと即座に絞り込み一覧から除外）、ゴミ箱文書では編集抑止されること、（5）選択リビジョンから **別文書として複製**（元文書の形式・フォルダ・タグ引き継ぎ・`rN から複製` メモ付与・未保存変更ガード付き）、**本文コピー**、および **ダウンロード**（`_rN.md` / `_rN.txt`）が動作し、360×640 モバイル幅・ダークモード・`forced-colors: active` でもタブ（4 タブ 2×2 折り返し）やフォームが横溢れしないこと。

**手順**:
1. **保存前差分モーダルからのスナップショット名・変更メモ付与（オンライン／オフライン・メタデータのみ変更）**:
   - ログイン後に文書を作成・保存し、本文を編集してツールバーの **差分確認** を開く。
   - 制御文字以外の「スナップショット名（任意）」（例: `第一稿`）と「リビジョンメモ（任意）」（例: `プロローグを加筆`）を入力し、**この内容で保存** を押す。
   - 確認項目: 保存完了後に履歴パネルを開くと、最新リビジョンに `第一稿` ラベルバッジ・変更メモ `プロローグを加筆`・`+N / -M` バッジが表示されること。
   - フォルダのみを変更して **差分確認** を開き、メタデータのみ変更時は新リビジョンを作成しない旨の案内が出てメモ・ラベル欄が非表示であることを確認する。
   - DevTools で Network を Offline にして本文を編集し、**差分確認** からラベル（例: `移動中版`）とメモを付けて **この内容でオフライン保存** を押し、オンライン復帰・同期後に履歴へラベルとメモが反映されることを確認する。
2. **履歴の「名前付きのみ」絞り込み・キーワード検索・事後編集**:
   - 履歴パネルでラベルのない通常保存リビジョンと名前付きリビジョンが混在する状態を作り、**名前付きのみ** を ON にする。
   - 確認項目: スナップショット名を持つリビジョンのみへ絞り込まれ、件数表示も更新されること。
   - 検索欄へ `プロローグ` を入力して **検索** を押し一致リビジョンのみ表示されること、**クリア** で絞り込みと検索が解除されることを確認する。
   - リビジョン詳細で **メモ・ラベル編集** を開き、スナップショット名とメモを変更して **メモ・ラベルを保存**（さらに空欄にしてクリア）し、リロード後も反映されていることを確認する。
3. **単一リビジョン前後行数・編集中と比較タブ・分岐複製・コピー／ダウンロード・モバイル確認**:
   - 履歴の **差分** タブで **前後行数** を `変更のみ (0行)` → `前後 10 行` → `前後 50 行` → `前後 3 行 (標準)` へ切り替え、差分コンテキスト行数が連動して変化することを確認する。
   - エディタ本文に未保存の追記を行ってから履歴パネルを開き、過去リビジョンを選択して **編集中と比較** タブへ切り替える。
   - 確認項目: 過去リビジョン本文と現在編集中の未保存本文との差分（`+N / -M`・前後行数切替）が即座に表示され、**本文コピー** でクリップボードへコピー、**ダウンロード** で `<タイトル>_rN.md` が保存されること。
   - **別文書として複製** を押す（未保存変更がある場合は確認モーダルが表示される）。確定後、複製された新文書が開き、履歴の `r1` に `rN から複製` のメモが付いていることを確認する。
   - 360×640 モバイル幅・ダークモード・`forced-colors: active` で履歴パネル（4 タブ・検索・メタ編集フォーム・保存前差分モーダル）を確認し、横溢れや文字潰れがないことを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Validation,Diff,Revision,Api,Template}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Storage,Storage/Schema,Storage/Revision}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Api,OfflineSync,I18n,State,State/Helpers,Action,Logic,App,Update/Core,Update/Documents,Update/Nav,Update/OfflineSync,Update/BackupExport,Update/Revisions,View/Diff}.hs`、`src/client/web/styles/revisions.css` の変更時。

---

### MT-91: ドラフトセンター・3-way マージ UI 強化・オプトインアイドル自動保存・完全 JSON バックアップ選択肢（M68 Phase 2）

**確認したいこと**: （1）ヘッダ（狭幅時は `≡` メニュー内）の **下書き** ボタン（未保存ドラフト／孤立ドラフト／未同期キュー／競合の総件数バッジ付き）またはコマンドパレットの `ドラフトセンターを開く` から **ドラフトセンター** モーダルを開き、全フォルダ・ページ横断で未保存ローカルドラフト・孤立ドラフト・未同期保存キュー・同期競合の一覧確認、**開く**（未保存確認ガード付き）、個別 **破棄**、二段階確認付きの **未保存ドラフトをすべて破棄** → **本当に全件破棄する**（孤立ドラフトは保持）、**今すぐ一括同期**、および競合からの 3-way マージ起動が行えること、（2）3-way マージモーダルで **競合の解決** / **結果プレビュー** タブを切り替えられ、競合ブロックの **ローカル vs サーバ** / **Base からの差分対比** 切替、**前の競合** / **次の競合** およびキーボードショートカット（`N`/`P`・`Alt+↓`/`Alt+↑`・`1`〜`5`・`E`；入力欄／IME 変換中は無効）、手動編集欄（縦リサイズ可能・行数表示・**ローカルを貼付** / **サーバを貼付** / **両方を貼付** / **Base を貼付** ボタン）、**結果プレビュー** タブの **サーバ最新版との差分** / **共通祖先 (Base) との差分** リッチ差分表示（Unified / Side-by-Side）、および **別文書として保存**（元競合を片付けて新文書を作成・表示）が動作すること、（3）表示設定バー → **詳細設定** の **アイドル自動保存** が既定 **オフ**（明示的保存のみ）であり、`30秒` / `60秒` / `2分` を選択した場合のみ入力停止から指定時間経過後に未保存変更が自動保存され、リビジョン履歴に `アイドル自動保存` メモが付与されること（未編集時やモーダル表示中は誤発火しないこと）、ならびに（4）バックアップ・ZIP モーダルの **JSON バックアップ出力（完全バックアップ選択肢）** で **ゴミ箱の文書も含める**・**リビジョン履歴も含める（オンライン専用・各文書最大 200 版）** を切り替えてダウンロードでき（オフライン時は履歴チェックボックスが無効化）、出力 JSON を復元プレビューで読み込むとゴミ箱由来件数・同梱履歴版数バッジが表示されること。

**手順**:
1. **ドラフトセンター（全フォルダ横断一覧・同期・破棄）**:
   - 異なるフォルダの文書 A・文書 B を順に編集して未保存状態（または DevTools Offline にして未同期保存キューを作成）にしたあと、ヘッダの **下書き** ボタン（件数バッジ付き）またはコマンドパレットの `ドラフトセンターを開く` を実行する。
   - 確認項目: サマリカードに各件数が表示され、現在選択中以外のフォルダにある文書も一覧へ表示されること。**開く** を押すと未保存変更がある場合は確認モーダルが出ること。
   - 未保存ローカルドラフトの **未保存ドラフトをすべて破棄** → **本当に全件破棄する** を実行し、未保存ドラフトのみ破棄され未同期キューや孤立ドラフトが誤削除されないことを確認する。
   - オフライン保存キューがある状態でオンラインへ戻し、ドラフトセンターの **今すぐ一括同期** を押して同期が進むことを確認する。
2. **3-way マージ UI 強化（Base 対比・結果プレビュー・キーボード操作・別文書保存）**:
   - 2 タブまたはオフライン編集→別タブ更新→オンライン復帰で同期競合を発生させ、3-way マージモーダルを開く。
   - **ローカル vs サーバ** と **Base からの差分対比** を切り替え、Base からの差分ハイライトを確認する。
   - テキスト入力欄外にフォーカスを置いた状態で `N` / `P`（または `Alt+↓`/`Alt+↑`）でアクティブ競合カードが移動し、`1`〜`5` で解決方針選択、`E` で手動編集欄が開くことを確認する。手動編集欄で **両方を貼付** 等のテンプレート貼付ボタンおよび縦リサイズが動作すること（入力中に `1` や `N` を押しても誤発火しないこと）を確認する。
   - **結果プレビュー** タブへ切り替え、**サーバ最新版との差分** と **共通祖先 (Base) との差分** のリッチ差分（`+N / -M`）が表示されることを確認する。
   - すべての競合を解決し、**別文書として保存** を押して `<元タイトル> (マージ保存)` の新規文書が開き競合レコードが解消されることを確認する。
3. **オプトインのアイドル自動保存・完全 JSON バックアップ・モバイル表示確認**:
   - **表示** → **詳細設定** を開き、**アイドル自動保存** が既定で **オフ** であることを確認したうえで **30秒** へ変更する（リロード後も端末ローカル設定として維持されること）。
   - 本文を 1 文字編集してモーダルを閉じたまま 30 秒待機し、自動保存が発火してリビジョン履歴に `アイドル自動保存` メモが付いた版が作成されることを確認する。検証後は **オフ** へ戻す。
   - バックアップ・ZIP モーダルを開き、**JSON バックアップ出力（完全バックアップ選択肢）** で **ゴミ箱の文書も含める** と **リビジョン履歴も含める（オンライン専用・各文書最大 200 版）** をチェックして **JSON バックアップをダウンロード** を実行する。ダウンロードした JSON を同モーダルの復元プレビューで読み込み、`ゴミ箱由来:` および `同梱履歴:` バッジが表示されることを確認する。
   - 360×640 モバイル幅・ダークモード・`forced-colors: active` でドラフトセンター・3-way マージモーダル・バックアップモーダルを確認し、横溢れゼロであることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{FileTransfer,BackupZip,OfflineSync,QuickPalette,I18n,State,State/Helpers,Action,App,Update/Display,Update/Editor,Update/OfflineSync,Update/BackupExport,View/Chrome,View/Diff,View/Modals}.hs`、`src/client/web/bridge/{layout-scroll,mobile-viewport}.js`、`src/client/web/browser-bridge.js`、`src/client/web/styles/backup-diff-sync.css`、`src/client/test/Spec.hs`、`src/client/web/browser-bridge.test.mjs` の変更時。

---

### MT-92: 新規同梱拡張 3 種・拡張クイックバー任意コマンドピン留め＆並び替え（M69 Phase 1）

**確認したいこと**: （1）拡張機能パネルに新規同梱拡張 3 種（**日本語原稿整形** `japanese-manuscript-formatter`・**Markdown テーブルツール** `markdown-table-tools`・**Markdown 構造ツール** `markdown-structure-tools`、いずれも既定無効オプトイン）が表示され、有効化して各コマンド（行頭一字下げ付与／解除・三点リーダー／ダッシュ偶数化・！？後全角アキ・句読点統一、全角幅考慮 GFM テーブル列揃え・CSV/TSV 相互変換、見出しレベル一括昇降・参照リンク一括変換・Markdown 記法除去）をコードブロック／YAML Frontmatter 保護付きで実行できること、（2）拡張機能パネル上部の **拡張クイックバー配置** セクションおよび各コマンド行の **バーへ追加 / バー固定中** ボタンにより、従来の「各拡張先頭 1 コマンド固定（`take 1`）」制約を超えて同一拡張の複数コマンドを含む任意のコマンドをピン留め・`↑`/`↓` 並び替え・個別解除・**既定に戻す** できること、ならびに（3）クイックバー配置がリロード後および M54 マルチ端末設定同期（`quick_bar_commands`）を通じて保持されること。

**手順**:
1. **新規同梱拡張 3 種の有効化・実行**:
   - エディタツールバーの **拡張機能** を開き、**日本語原稿整形**・**Markdown テーブルツール**・**Markdown 構造ツール** の 3 種を有効化する。
   - 地の文・会話文・`…`・`―`・`！すごい`・`，`・GFM テーブル（全角混在）・見出し・インラインリンクを含む Markdown 文書で各コマンドを実行し、期待通り変換されフェンスドコードブロックと Frontmatter が保護されること、および動的件数入りトーストが表示されることを確認する。
   - 選択範囲を指定した状態で CSV / TSV → Markdown テーブル、および Markdown テーブル → CSV / TSV の往復変換が正しく動作することを確認する。
2. **拡張クイックバーのピン留め・並び替え・既定復元**:
   - **拡張機能** パネル内で **Markdown 整形** の 2 番目コマンド（**目次 (TOC) を生成・更新**）の **バーへ追加** を押す。
   - 確認項目: 上部 **拡張クイックバー配置** が `カスタム配置` へ切り替わり、**既定に戻す** ボタンが表示されること。パネルを閉じると下段拡張クイックバーに **Markdown 書式整形** と **目次 (TOC) を生成・更新** の両方が表示されること。
   - 配置一覧で `↑` / `↓` を押して順序を入れ替え、エディタ下段クイックバーのボタン順が即座に追従し、リロード後も維持されることを確認する。
   - **既定に戻す** を押して `既定（各拡張の先頭コマンド）` に戻ることを確認する。
   - 360×640 モバイル幅・コンパクト表示・ダークモードで拡張機能パネル（クイックバー配置セクションおよびピン留めボタン）に横溢れや文字潰れがないことを確認する。

**再実施が必要になる変更**: `src/extensions/src/TamaTsuzura/Extensions/{Internal,JapaneseManuscriptFormatter,MarkdownTableTools,MarkdownStructureTools}.hs`、`src/extensions/src/TamaTsuzura/Extensions.hs`、`src/common/src/TamaTsuzura/Common/Preferences.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{OfflineSync,State,State/Helpers,Action,I18n,App,Update/Editor,Update/PrefsSync,View/Editor}.hs`、`src/client/web/styles/{revisions,compact-panels-modals}.css` の変更時。

---

### MT-93: ExtensionApi v2（Frontmatter 双方向同期・保存前自動整形フック・型付き対話パラメータ・日本語校正 Lint パネル／波線／Quick Fix）（M69 Phase 2）

**確認したいこと**: （1）`markdown-structure-tools` の **メタデータ → Frontmatter へ書き出し** / **Frontmatter → メタデータへ反映** でタイトル・フォルダ・タグが YAML Frontmatter と双方向同期（独自キー保持）すること、（2）**空白・改行の整形**・**Markdown 整形** 等の対応コマンドで **保存時に自動実行** をオプトインすると、保存実行直前に自動整形が走った上で保存され、設定がリロード・M54 設定同期（`save_hook_commands`）で保持されること、（3）数値・真偽値・文字列の型付きパラメータ UI が拡張パネルに表示され、`text-transform` の **各行へ接頭辞・接尾辞を付与** や任意コマンドの **指定して実行** から対話パラメータモーダルで実行できること、ならびに（4）新規同梱拡張 **日本語文章校正（Lint）** (`japanese-prose-lint`) を実行すると、校正結果パネルと CodeMirror 波線デコレートが表示され、位置ジャンプ・個別 Quick Fix・すべて自動修正・クリアが一貫して動作すること。

**手順**:
1. **Frontmatter 双方向同期（メタデータ参照／更新）**:
   - **拡張機能** パネルで **Markdown 構造ツール** を有効化し、タイトル・フォルダ・タグを設定した Markdown 文書で **メタデータ → Frontmatter へ書き出し** を実行する。
   - 確認項目: 先頭へ `--- ... ---` の YAML Frontmatter が挿入され、手動で `author: テスト` を追記してから再度実行しても `author` キーが保持されること。
   - Frontmatter 内の `title` / `folder` / `tags` を書き換えて **Frontmatter → メタデータへ反映** を実行し、タイトル入力欄および **整理** パネルのフォルダ・タグ入力欄が更新され未保存状態になることを確認する。
2. **保存前自動整形（Format on Save）フック**:
   - **拡張機能** パネルで **空白・改行の整形** → **行末空白の除去** の **保存時に自動実行** チェックボックスを ON にする（`保存時自動` バッジが付くこと）。
   - 行末に半角スペースを含む本文を編集して **保存**（`Ctrl+S` / `Cmd+S`）を押す。
   - 確認項目: 保存直前に行末空白が自動除去され、CodeMirror 上の表示と保存済み本文の双方に反映されること（Undo 履歴も維持されること）。リロード後も **保存時に自動実行** の ON 状態が保持されること。
3. **型付きパラメータと対話パラメータモーダル**:
   - **テキスト変換** を有効化し、**各行へ接頭辞・接尾辞を付与** を実行すると対話モーダル（`.tt-ext-param-modal`）が開くことを確認する。行頭の接頭辞へ `> ` を入力して **実行** し、全行へ反映されること。
   - また **日本語文章校正（Lint）** の数値入力（`長文警告の文字数しきい値`）・真偽値チェックボックス・文字列入力（`カスタム注意語`）および **指定して実行** ボタンからモーダル経由で実行できることを確認する。
4. **日本語文章校正（Lint）・波線デコレート・ジャンプ・Quick Fix**:
   - **日本語文章校正（Lint）** を有効化し、括弧対応漏れ（`「未閉鎖`）・ら抜き言葉（`見れる`・`食べれない`、仮定形 `見れば` は対象外）・文末連続（`走った。飛んだ。笑った。`）・長文（121 文字超）・表記揺れ（`できる` と `出来る` 混在）を含む文書で **日本語文章を校正チェック** を実行する。
   - 確認項目: 校正結果パネル（`.tt-lint-panel`）とステータスバー件数ボタン（`校正: N件`）が表示され、CodeMirror 上の対象箇所に深刻度別の波線／点線とホバーツールチップが表示されること。
   - 各項目の `L行:列` ボタンで該当範囲が選択・スクロールされ、個別 Quick Fix ボタンおよび **すべて自動修正** ボタンで本文が修正されて診断一覧・波線が自動再チェック更新されること（Undo 1 回で戻せること）。**クリア** で波線とパネルが消去されること。
   - 360×640 モバイル幅・ダークモードで校正結果パネルおよび対話パラメータモーダルに横溢れがないことを確認する。

**再実施が必要になる変更**: `src/extension-api/src/TamaTsuzura/ExtensionApi.hs`、`src/extensions/src/TamaTsuzura/Extensions/{JapaneseProseLint,MarkdownStructureTools,TextTransform}.hs`、`src/common/src/TamaTsuzura/Common/Preferences.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{EditorBridge,OfflineSync,State,State/Helpers,Action,I18n,Logic,App,Update/Core,Update/Editor,Update/PrefsSync,View/Editor,View/Modals}.hs`、`src/client/web/{editor-extensions.js,editor-entry.js,editor/extensions.js,editor/commands.js,styles/revisions.css,styles/writing-modes.css}` の変更時。

---

### MT-94: キーボードマクロ管理高度化・スロット直接ショートカット・ショートカット検索／逆引き／対象拡充・狭幅タッチ外付けキーボード対応（M69 Phase 3）

**確認したいこと**: （1）マクロ管理モーダルで先頭 8 件制限なく全ステップが 1 始まりの順序付きリスト・日本語ラベルで表示され、各ステップの上下並び替え・個別削除、スロット複製、二段階削除確認（削除時に紐づく `TargetMacroSlot` ショートカットも自動解除）、および長時間再生中のステータスバー／モーダル **中断** ボタン・`Escape` 中断が機能すること、（2）録画時に検索クエリ／オプションのスナップショット・置換（単一／すべて置換）・拡張実行時のパラメータスナップショット・行上下移動（`Alt+↑`/`↓`）・行上下複製（`Shift+Alt+↑`/`↓`）が記録・再現されること、（3）ショートカットモーダルでテキスト検索・キー逆引き（任意のキーを押して該当操作へ絞り込み）・変更済みのみフィルタ・`TargetMacroSlot` 直接ショートカット（例: `F8`）・新規 8 種の既定未割当標準操作（新規作成・保存前差分・縦書き切替・サイドバー開閉・全折畳／全展開・履歴／整理パネル開閉）が機能し、コマンドパレット・スロットカードにも反映されること、ならびに（4）狭幅タッチ端末（360×640 / 320×568・`hasTouch: true`）で既定は閲覧専用のまま横溢れゼロを保ちつつ、外付けキーボード検出または「外部キーボードで編集を有効化」オプトインボタンでカスタマイズを解放できること。

**手順**:
1. **マクロ録画（行移動／行複製・検索／置換・拡張パラメータスナップショット）と管理モーダル編集**:
   - Markdown 文書を開き、`行A` / `行B` / `行C` を入力して録画を開始し、`Alt+ArrowDown`（行を下へ移動）→ `Shift+Alt+ArrowDown`（行を下へ複製）→ `!` 入力を実行して録画を停止する。
   - **マクロ管理** モーダル（`Ctrl+Alt+Shift+M`）を開き、10 ステップ超のスロットを含めて先頭 8 件制限なく全ステップが日本語ラベル（`行を下へ移動` / `行を下へ複製` / `文字入力「!」` 等）で表示されることを確認する。
   - 名前付きスロットとして保存し、ステップの `↑` / `↓` 並び替え・`×` 個別削除・**複製**（`<元名> のコピー`）・**削除** の二段階確認（**キャンセル** で保持、**削除を確定** で削除）を確認する。
   - 検索・置換パネルで検索語と置換語を入力して録画中に置換を実行し、別文字列で検索パネルを書き換えたあと再生しても記録時の検索／置換スナップショットで再現されることを確認する。同様にパラメータ付き拡張（`各行へ接頭辞・接尾辞を付与`）を録画し、パラメータを変更してから再生しても記録時のパラメータスナップショットで実行されることを確認する。
   - 大量繰り返し再生（例: 5,000 回）中にステータスバーまたはマクロ管理モーダルの **中断** ボタン（または `Escape` キー）を押し、安全に中断されることを確認する。
2. **ショートカット検索・変更済みフィルタ・キー逆引き・`TargetMacroSlot`・新規 8 操作**:
   - **ショートカット** モーダル（`Ctrl+/`）を開き、**カスタマイズ** で編集モードへ入る。
   - マクロスロット直接実行セクションで先ほどの名前付きスロットへ `F8` を割り当て、検索欄へ `サイドバー` と入力して `サイドバーの開閉`（既定 `未割当`）へ `Ctrl+Alt+B` を割り当てる。
   - 検索欄を空にして **変更済みのみ** チェックボックスを ON にし、変更した 2 操作のみが表示されることを確認する。
   - **キー逆引き** を押して `F8` を押下し、逆引きバナー（`F8`）と該当マクロスロットのみへ絞り込まれること、および **逆引き解除** で解除されることを確認する。
   - モーダルを閉じてエディタ内で `F8` を押すと対象マクロスロットが直接 1 回再生され、`Ctrl+Alt+B` でデスクトップサイドバーが開閉することを確認する。コマンドパレットでも両者の `<kbd>` バッジが表示されることを確認する。
   - マクロ管理モーダルで該当スロットを削除（二段階確認）し、ショートカットモーダルから `macro:<slotId>` バインドも自動解除されることを確認する。
3. **狭幅タッチ端末（360×640 / 320×568）での外付けキーボード対応・ダークモード**:
   - モバイルエミュレーション（360×640 および 320×568、`hasTouch: true`）でショートカットモーダルを開く。
   - 確認項目: 既定では **カスタマイズ** ボタンが非表示で横溢れゼロ（`<= 2px`）であり、「外部キーボードで編集を有効化」ボタン（`.tt-shortcuts-ext-kbd-enable`）を押すと編集モードへ移行できること（または Bluetooth / 外付けキーボードで修飾キー・矢印キーを押下すると自動で編集ボタンが表示されること）。ダークモード・`forced-colors: active` でも視認性が良好であること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Macro,Shortcuts,EditorBridge,I18n,OfflineSync,PrefsTransfer,State,State/Helpers,Logic,Action,App,Update/Display,Update/Editor,View/Editor,View/Modals,View/Modals/Tools}.hs`、`src/client/web/{shortcut-keymap.js,macro-engine.js,editor-entry.js,editor/macro-runner.js,editor/shortcuts.js,editor/commands.js,styles/modals.css,styles/macros-print-stats.css}`、`e2e/tests/45-m69-extensions-macros-shortcuts.spec.mjs` の変更時。

---

### MT-95: モバイル文書一覧片手下部操作バー・構造化「その他」メニュー・モバイル詳細設定シート・キーボード展開時クイック操作・タッチ端末モーダル誤起動抑止（M70 Phase 1）

**確認したいこと**: （1）狭幅モバイル（360×640 および 320×568）で表示設定の「操作バー」を **下部（右手）** / **下部（左手）** に切り替えると、文書一覧画面の下部へ片手操作バー（通常／ゴミ箱タブ・絞込・クイック切替・上向きメニュー・新規作成）が表示され、左右利き手切替に応じて主要操作（新規作成・メニュー）と上向きメニューのアンカー位置が左右反転し、標準密度では `44px`・自動／コンパクト密度では `< 40px`・横溢れゼロ（`<= 2px`）を維持し、一覧検索欄フォーカスによるソフトキーボード展開時は下部操作バーが自動退避して一覧表示領域を確保すること（`上部` 既定および PC 広幅 1280×800 では従来通り非表示）、（2）モバイルエディタの「その他 (`…`)」オーバーフローメニューにカテゴリ見出し（表示・移動／編集・ツール／マクロ／出力・印刷／文書操作）と区切り線が表示され、PC 広幅では見出し・区切り線がインラインツールバーへ漏出しないこと、（3）狭幅モバイルで表示設定バーの **詳細設定** を開くと背景スクリム付きのボトムシートとして表示され、ハンドル・見出し・**閉じる** ボタン・内部スクロール・スクリムクリック・`Escape` キーで快適に開閉でき、PC 広幅では従来のインライン展開が維持されること、（4）エディタ下部操作バー展開かつ本文フォーカスでソフトキーボード展開中の 1 行アクセサリバーから **検索**・**プレビュー** へ 1 タップでアクセスできること（Markdown 入力補助展開中・折りたたみ中・プレーンテキスト文書の全パターン）、ならびに（5）タッチ主体端末（`hasTouch: true`・外付けキーボード未接続）でクイックスイッチャー・コマンドパレット・ショートカット一覧・マクロ繰り返し・アカウント設定等のモーダルを開いた際にテキスト入力欄へ自動フォーカスせずソフトキーボードが誤起動しないこと（PC 環境および外付けキーボード検出時は従来通り入力欄へ自動フォーカスすること）。

**手順**:
1. **文書一覧の片手下部操作バー＆左右利き手切替（360×640 / 320×568 / 1280×800）**:
   - モバイルエミュレーション（360×640、`hasTouch: true`）でログインし、表示設定の「操作バー」を **下部（右手）** に切り替えて文書一覧画面へ戻る。
   - 確認項目: 画面下部へ `.tt-list-bottom-dock` が固定表示され、左から「文書／ゴミ箱タブ → 絞込 → 切替 → メニュー → ＋（新規作成）」の順で配置され、上部に重複した「文書／ゴミ箱」タブが表示されないこと。下部 **メニュー** を押すと上向きにメニューが開き、右端基準で収まり **表示** や **アカウント設定** 等へ到達できること。
   - **下部（左手）** へ切り替えると、左端へ「＋（新規作成） → メニュー」が反転配置され、上向きメニューが左端基準で開くこと（`文書 | ゴミ箱` タブの左右順は維持）。
   - 320×568 で **標準** 密度へ切り替え、各ボタンの高さ `>= 44px`・横スクロールなし（`scrollWidth <= clientWidth`）を確認し、**自動** 密度へ戻すと `< 40px` へ圧縮されることを確認する。一覧検索欄をタップしてソフトキーボードを展開すると下部操作バーが隠れること、および 1280×800 広幅または **上部** 設定では下部操作バーが表示されないことを確認する。
2. **エディタ「その他 (`…`)」メニュー構造化＆モバイル詳細設定ボトムシート**:
   - 360×640 で Markdown 文書を開き、ツールバーの `…` ボタンを開く。
   - 確認項目: 5 カテゴリ見出し（`表示・移動` / `編集・ツール` / `マクロ` / `出力・印刷` / `文書操作`）と区切り線が表示され、ゴミ箱内文書では `文書操作` 見出しが非表示になること。1280×800 広幅では見出し・区切り線が表示されないこと。
   - 360×640 で **表示** → **詳細設定** を押す。
   - 確認項目: 画面下部に丸角ボトムシート（`.tt-display-advanced-section`）と半透明スクリムが表示され、シート内が独立スクロールでき、**閉じる** ボタン・スクリムタップ・`Escape` キーのいずれでも閉じられること。1280×800 広幅では従来のインライン展開が維持されること。
3. **ソフトキーボード展開時下部ドックからの検索／プレビュー＆タッチ端末モーダル誤起動抑止**:
   - 360×640 の **下部（右手）** モードで Markdown 文書本文をタップし、ビューポート高さを `380px` 相当に縮小して 1 行キーボードアクセサリバーを展開する。
   - 確認項目: アクセサリバー先頭から **検索**・**閲覧（プレビュー）** を 1 タップで起動でき、Markdown 入力補助を折りたたんだ状態やプレーンテキスト文書でも同様に **検索**・**閲覧** が表示されて横溢れしないこと。
   - タッチ端末（`pointer: coarse`・外付けキーボード未接続）で一覧下部バーの **切替**（クイックスイッチャー）やメニューの **ショートカット**・**アカウント設定** をタップして開く。
   - 確認項目: モーダル起動直後に `<input>` / `<textarea>` へ自動フォーカスせずソフトキーボードが覆い被さらないこと（入力欄を明示タップすれば通常通り入力できること）。PC ブラウザ（`pointer: fine`）では従来通り検索欄へ自動フォーカスすること。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{EditorBridge,I18n,State,State/Helpers,Action,App,Update/Display,Update/Editor,Update/OfflineSync,View/Chrome,View/List,View/Editor}.hs`、`src/client/web/{browser-bridge.js,bridge/mobile-viewport.js,bridge/toast-escape.js,editor/commands.js,editor/shortcuts.js,styles/modals.css,styles/responsive.css,styles/compact-editor.css,styles/compact-sidebar-chrome.css,styles/writing-modes.css,styles/macros-print-stats.css}` の変更時。

---

### MT-96: セピア（和紙調）・ハイコントラストテーマおよび文字サイズ XL（20px）（M70 Phase 2）

**確認したいこと**: （1）表示設定バーの配色テーマに **セピア** および **ハイコントラスト** が追加され、文字サイズに **XL**（20px）が追加されており、コマンドパレット「配色テーマを切替」が `自動 → ライト → ダーク → セピア → ハイコントラスト → 自動` の 5 段階で循環すること、（2）セピアテーマでは温かみのある和紙調パレット（全 UI・エディタ構文・プレビュー・コードブロック・コールアウト・差分・チェックボックスで WCAG AA >= 4.5:1）、ハイコントラストテーマでは純白地＋漆黒文字／枠＋濃紺／深紅／深緑アクセント（全トークンで WCAG AAA >= 7.0:1・アクティブセグメント枠と `:focus-visible` フォーカスの非競合）が適用され、`<meta name="theme-color">` が `#7a4419` / `#000000` へ追従すること、（3）OS の `prefers-color-scheme: dark` が有効な環境でも明示選択したセピア／ハイコントラストがダークへ上書きされないこと、（4）360×640 / 320×568 狭幅画面（標準 44px およびコンパクト／自動の双方）で 5 ボタンのテーマセグメントが `.tt-display-theme-segmented` により自然に折り返して横溢れゼロ（`<= 2px`）を維持すること、（5）ブラウザ印刷（`Ctrl+P` / `Cmd+P`）時に白背景＋黒文字・単一枠コードブロックへ正しくリセットされること、OS の `forced-colors: active` でもアクティブボタン・チェックボックス・検索ハイライトが判別できること、ならびに（6）M54 マルチ端末設定同期（`theme: "sepia" | "high-contrast"`, `font_size: "xlarge"`）と未ログイン／リロード時 FOUC 防止の `localStorage` 永続化が整合すること。

**手順**:
1. **テーマ・XL 文字サイズ切替とコマンドパレット循環**:
   - **メニュー** → **表示** で表示設定バーを開き、テーマを **セピア**、文字サイズを **XL** へ切り替える。
   - 確認項目: `<html data-theme="sepia" data-font-size="xlarge">` が即時反映され、エディタ本文およびプレビュー本文（横書き／縦書き双方）が `20px` で表示され、セピア調の背景・コードブロック（`#241e18`）・コールアウト・タスクリストチェックボックスが明瞭に視認できること。
   - テーマを **ハイコントラスト** へ切り替え、ボタン・入力欄・差分表示・コードブロック（`#000000` 地＋`2px` 黒枠）・アクティブタブ（内側 `2px` 枠線）およびキーボード `Tab` 移動時の `:focus-visible` フォーカスリングが明確に視認できることを確認する。
   - コマンドパレットから **配色テーマを切替** を連続実行し、`自動 → ライト → ダーク → セピア → ハイコントラスト → 自動` の順に循環することを確認する。
2. **狭幅 320px / 360px 折り返し・OS ダーク非干渉・印刷・`forced-colors: active`**:
   - モバイルエミュレーション（320×568 および 360×640）で表示設定バーを開き、**自動** 密度および **標準** 密度の双方で 5 テーマボタン・4 文字サイズボタンが横溢れせずタップ操作できることを確認する。
   - DevTools の Rendering から `prefers-color-scheme: dark` をエミュレートした状態で **セピア** および **ハイコントラスト** を選択し、ダークテーマへ上書きされないことを確認する。
   - **セピア** および **ハイコントラスト** の各状態で印刷プレビュー（`Ctrl+P` / `@media print` エミュレート）を開き、白背景・黒文字・単一枠コードブロックで正常に印刷レイアウトされることを確認する。
   - DevTools の Rendering から `forced-colors: active` をエミュレートし、アクティブなセグメントボタン・タスクリストチェックボックス・検索ヒットハイライトが判別可能であることを確認する。
3. **M54 同期とリロード FOUC 防止**:
   - ログイン状態で **セピア** + **XL** に設定し、ページ再読み込みおよび別ブラウザ／別プロファイルでのログイン直後に同一設定が復元され、リロード直後の白い閃光（FOUC）が発生しないことを確認する。ログアウト後はゲスト端末設定へ安全に戻ること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Preferences.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{I18n,OfflineSync,Update/Editor,View/Chrome}.hs`、`src/client/web/bridge/layout-scroll.js`、`src/client/web/styles/{tokens,preview,list,macros-print-stats,writing-modes}.css` の変更時。

---

### MT-97: 多言語化対応（日英 UI 動的切替・ブラウザ言語自動判定・拡張／エディタ／起動画面連動・M54 設定同期）（M70 Phase 3）

**確認したいこと**: （1）表示設定バーの **言語 / Language**（`自動 / Auto`・`日本語`・`English`、母語表記 autonym 採用）およびコマンドパレット「表示言語を切替 / Cycle UI language」からページ再読み込みなしでアプリ全体（認証・ヘッダ・サイドバー・フィルタ・エディタツールバー・ステータスバー・Markdown プレビュー TOC／脚注／未解決 WikiLink・全モーダル・同梱 8 拡張の名称／説明／実行結果サマリ／エラー／校正診断および Quick Fix）が日本語⇔英語で即時切り替わり、英語表示時に日本語クロームや全角括弧連結・不自然な語順／単複誤りが残らないこと、（2）`<html lang="ja"|"en">` および `data-locale="auto"|"ja"|"en"` がリアルタイム同期され、CodeMirror 6 のプレースホルダー・折りたたみマーカー `aria-label`/`title`・ルビ警告・テーブル挿入見出し（`Header 1` 等）・WikiLink 候補 `aria-label` も言語切替へ追従すること、（3）`自動 (auto)` 設定かつ `localStorage` 未保存の英語ブラウザ（`navigator.languages = ["en-US"]`）で初回アクセスすると Wasm 起動画面（`src/client/web/messages.js`）からログイン画面まで自動で英語表示されること（`ja-JP` や未対応ロケールは日本語フォールバック）、ならびに（4）選択した言語設定が `localStorage`（FOUC・起動画面連動）および M54 サーバ同期（`GET/PUT /api/auth/preferences` の `display.locale`、不正値 400 拒否）でリロード・マルチ端末間永続化され、ログアウト時はゲスト基準へ安全にスクラブされること。

**手順**:
1. **英語ブラウザ環境での自動英語起動**:
   - `localStorage` を消去した英語ロケールブラウザ（`en-US`）でアプリを開く。
   - 確認項目: Wasm 読み込み中の起動画面が `Starting TamaTsuzura...` / `Downloading application...` で表示され、起動完了後のログイン画面に `<html lang="en" data-locale="auto">` と `Sign in` / `Sign up` が自動表示されること。
2. **ログイン後の動的 JA ⇔ EN 切替・Markdown プレビュー・CodeMirror・同梱拡張**:
   - 日本語ブラウザ（`ja-JP`）でログインし、`[TOC]`・脚注（`[^1]`）・未解決 WikiLink（`[[Missing Reference]]`）・ルビ閉じ忘れ（`《《未閉鎖`）を含む Markdown 文書を開き、分割表示（Split）にする。
   - **表示** バーで **言語** を **English** へ切り替える。
   - 確認項目: `<html lang="en" data-locale="en">` へ即時更新され、ヘッダ・表示バー・ツールバー・ステータスバー・プレビュー（`Table of Contents` / `Footnotes` / `Back to footnote reference` / `Unmatched document link:`）・CodeMirror プレースホルダーおよび折りたたみガターツールチップが英語表示になること。
   - 拡張機能パネルから **Japanese Prose Lint**（日本語文章校正）や **Markdown Table Tools** を実行し、診断メッセージ・Quick Fix ラベル・トーストサマリ・エラー文言が英語で返ること、およびテーブル挿入コマンドで `| Header 1 | Header 2 | Header 3 |` が挿入されることを確認する。
   - コマンドパレットから **Cycle UI language** を連続実行し、`Auto → 日本語 → English → Auto` で循環することを確認する。
3. **リロード永続化・M54 マルチ端末同期・ログアウトスクラブ**:
   - **English** 選択状態でページを再読み込みし、起動画面からワークスペースまで英語のまま復元されることを確認する。
   - 別ブラウザ／プロファイルで同一アカウントへログインして `locale: "en"` が同期されること、およびログアウト後にゲスト基準（`auto` / ブラウザ言語）へ復帰することを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Preferences.hs`、`docs/api/openapi.yaml`、`src/extension-api/src/TamaTsuzura/ExtensionApi.hs`、`src/extensions/src/TamaTsuzura/Extensions/*.hs`、`src/client/src-core/TamaTsuzura/Client/{I18n,I18n/En,OfflineSync,QuickPalette,Macro,Markdown,State,State/Helpers,Action,Logic,App,Update/Auth,Update/Display,Update/Editor,View/*}.hs`、`src/client/web/{messages.js,index.js,browser-bridge.js,bridge/layout-scroll.js,bridge/offline-store.js,editor-assist.js,editor-entry.js,editor/extensions.js,editor/shortcuts.js,editor/macro-runner.js}`、`e2e/tests/46-m70-mobile-themes-i18n.spec.mjs` の変更時。

---

### MT-98: ストレージ使用量・クォータ可視化、IndexedDB ローカルキャッシュ手動クリア、およびゴミ箱自動期限削除（M71 Phase 1）

**確認したいこと**: （1）アカウント設定モーダルを開くと `GET /api/auth/storage-usage` および IndexedDB ローカルキャッシュ集計が自動取得され、稼働中／ゴミ箱文書数と上限の進捗バー、サーバ保存容量（稼働中・ゴミ箱・同期設定内訳）と上限の進捗バー、1 文書あたりのリビジョン上限、および使用率 80% 超過警告（95% 以上は危険アラート）が日本語・英語の双方および Light / Dark / Sepia / High-Contrast / `forced-colors: active` で見やすく表示されること、（2）IndexedDB ローカルキャッシュカードでオフライン文書キャッシュ件数・容量と保護対象（未保存ドラフト・未同期保存キュー・競合退避）の件数が表示され、二段階確認付き **ローカルキャッシュをクリア** で文書キャッシュのみが 0 件へクリアされ、未保存ドラフト・未同期キュー・編集中文書が一切消失しないこと（オフライン時はクリア無効）、ならびに（3）ゴミ箱自動期限削除のプリセット（`無効` / `7日` / `30日` / `90日`）保存（`PUT /api/auth/trash-retention`）で即時反映・ゴミ箱タブの各文書行への残り日数バッジ（3 日以内は強調表示）表示・期限超過時の CGI 互換遅延パージおよび `tamatsuzura-admin purge-trash --user-retention` 連動が正常に動作すること。

**手順**:
1. **アカウント設定モーダルのストレージ使用量・クォータ・リビジョン上限表示**:
   - ログイン後、通常文書とゴミ箱文書をそれぞれ 1 件以上作成した状態でヘッダのユーザー名（アカウント設定）を開く。
   - 確認項目: **ストレージ使用量・クォータ** セクションに **文書数**（稼働中・ゴミ箱内訳付き進捗バー）、**サーバ保存容量**（稼働中／ゴミ箱／設定の内訳付き進捗バー）、および **1 文書あたりの履歴上限** が表示され、**再読込** ボタンで最新化できること。
   - 表示設定から **English** へ切り替えてアカウント設定モーダルを開き、`Storage Usage & Quotas` / `Browser local cache (IndexedDB)` / `Automatic Trash Deletion` の全ラベル・内訳が英語で自然に表示されることを確認する。
   - モバイル狭幅（320×568 / 360×640）および 4 テーマ（Light / Dark / Sepia / High-Contrast）＋`forced-colors: active` で進捗バーと各ボタンが横溢れせず視認できることを確認する。
2. **IndexedDB ローカルキャッシュ集計と安全な手動クリア**:
   - 任意の文書を編集して未保存ドラフトを 1 件残したまま、アカウント設定モーダルの **ブラウザローカルキャッシュ (IndexedDB)** カードを確認する。
   - 確認項目: `キャッシュ済み: N 件（...） / 保護中: ドラフト 1・未同期 0・競合 0` と表示されること。
   - **ローカルキャッシュをクリア** → **キャッシュ消去を確定** をクリックする。
   - 確認項目: 完了通知が表示され、キャッシュ済み件数が `0 件（0 B）` になる一方、保護中ドラフト件数および現在編集中の未保存本文が維持されること。
   - DevTools でオフライン状態に切り替えた場合、キャッシュクリアボタンが無効化されオフライン案内が表示されることを確認する。
3. **ゴミ箱自動期限削除設定と残り日数バッジ・管理 CLI 連動**:
   - アカウント設定モーダルの **ゴミ箱の自動期限削除** で **7日** を選択し、**保持期間を保存** をクリックする。
   - 確認項目: 完了通知が表示され、モーダルを閉じて **ゴミ箱** タブを開くと、ゴミ箱内の各文書行に `あと7日で削除`（英語 UI では `7 days left`、残り 3 日以内は警告色）バッジが表示されること。
   - **無効** へ戻して保存すると、ゴミ箱タブの残り日数バッジが非表示になること。
   - サーバ側で `tamatsuzura-admin --db-path <DB> purge-trash --user-retention` を実行し、各ユーザーの保持期間設定に従った期限超過ゴミ箱文書のみが完全削除され、未設定（`NULL`）ユーザーのゴミ箱文書は保護されることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Auth,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Admin,Storage,Storage/Schema}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Api,OfflineSync,I18n,I18n/En,State,State/Helpers,Action,App,Update/Auth,Update/Nav,View/Modals,View/List}.hs`、`src/client/web/{messages.js,bridge/offline-store.js,styles/modals.css}` の変更時。

---

### MT-99: アクティブセッション管理、オフライン時アカウント設定閲覧、およびセルフサービス退会（M71 Phase 2）

**確認したいこと**: （1）別ブラウザ／別プロファイル等で複数ログインした状態でアカウント設定モーダルを開くと、`GET /api/auth/sessions` により現在の端末（**現在の端末** / `This device` バッジ付き・先頭表示）および他端末のブラウザ／OS 要約（例: `Chrome on macOS`）・ログイン日時・最終アクセス日時・有効期限・IP アドレスが一覧表示され、個別 **サインアウト** ボタン（`DELETE /api/auth/sessions/{sessionId}`）や二段階確認付き **現在の端末以外をすべてサインアウト**（`POST /api/auth/sessions/revoke-others`）で現在の端末のログインを維持したまま他端末のみ即座に失効できること、（2）オフライン状態（DevTools Offline またはオフラインキャッシュ起動 `ModeOffline`）でもヘッダのユーザー名ボタンおよびコマンドパレットからアカウント設定モーダルを開け、オフライン案内バナー・プロフィール（ユーザー名／登録日時）・表示設定の同期切替・IndexedDB ローカルキャッシュ状況が閲覧できつつ、サーバ変更を伴う入力・ボタン（プロフィール保存・パスワード変更・セッション操作・ゴミ箱保持期間保存・キャッシュクリア・退会）が安全に無効化されること、ならびに（3）**アカウントの削除（退会）** セクションで誤ったパスワード入力時は `401` エラー表示のままログイン維持され、正しいパスワード＋二段階最終確認で `DELETE /api/auth/account` が完了して IndexedDB ローカルデータ全消去・未ログイン画面遷移・完了通知表示となり、削除済みアカウントでの再ログインが拒否されること。

**手順**:
1. **アクティブセッション一覧・個別サインアウト・他端末一括サインアウト**:
   - ブラウザ A とブラウザ B（またはシークレットウィンドウ）の 2 つで同一アカウントにログインする。
   - ブラウザ A でヘッダのユーザー名ボタンからアカウント設定モーダルを開き、**全端末のセッション管理**（英語 UI では `All-Device Sessions`）セクションを確認する。
   - 確認項目: 2 件のセッションが表示され、ブラウザ A 側に **現在の端末** バッジ（英語 UI では `This device`）が付与され個別サインアウトボタンが存在しないこと、ブラウザ B 側にブラウザ／OS 要約・日時・IP・**サインアウト** ボタンが表示されること。
   - ブラウザ B の行にある **サインアウト** をクリックし、直後にブラウザ B で画面を再読込または文書一覧更新を行う。
   - 確認項目: ブラウザ A の一覧からブラウザ B が消えて完了通知が表示され、ブラウザ B は `401` により未ログイン画面へ遷移すること。ブラウザ A はログインを維持していること。
   - 再度ブラウザ B・C でログインしたうえで、ブラウザ A で **現在の端末以外をすべてサインアウト** → **他端末の一括サインアウトを確定** を実行する。
   - 確認項目: ブラウザ B・C が失効する一方、ブラウザ A はログイン状態のまま維持されること。
2. **オフライン時のアカウント設定モーダル閲覧モード**:
   - ブラウザ A で DevTools を Offline に切り替え、ヘッダのユーザー名ボタン（およびコマンドパレット「アカウント設定を開く」）からアカウント設定モーダルを開く。
   - 確認項目: 通信エラーを出さずにモーダルが開き、上部にオフライン閲覧案内バナーが表示され、ユーザー名・登録日時・表示設定同期切替・IndexedDB ローカルキャッシュ件数が確認できること。一方で表示名保存・パスワード変更・ゴミ箱保持期間保存・セッション操作・退会フォームが無効化されていること。
3. **パスワード再認証付きセルフサービスアカウント削除（退会）**:
   - 検証用の新規アカウントを作成して文書を 1 件保存し、アカウント設定モーダル最下部の **アカウントの削除（退会）** セクションへ移動する。
   - 誤ったパスワードを入力して **アカウントを削除する...** → **アカウントを完全に削除** を実行する。
   - 確認項目: **アカウントの削除（退会）** セクション内にインラインで「現在のパスワードが正しくありません。」とエラー表示され、パスワード欄がクリアされてログイン状態が維持されること。
   - 正しいパスワードを入力し（表示/非表示トグルの動作も確認）、**アカウントを削除する...** → 最終警告プロンプトを確認して **アカウントを完全に削除** をクリックする。
   - 確認項目: 未ログイン画面へ遷移して削除完了通知が表示され、IndexedDB 内のキャッシュ・ドラフトが消去され、同じユーザー名・パスワードで再ログインできないこと。英語 UI（`English`）およびモバイル狭幅（360×640）・4 テーマ・`forced-colors: active` でも表示崩れがないこと。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Auth,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Auth/Middleware,Storage/Schema,Storage/Auth,Storage/RateLimit,Storage/Types}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Api,I18n,I18n/En,State,Action,App,Update/Auth,View/Chrome,View/Modals}.hs`、`src/client/web/styles/modals.css` の変更時。

---

### MT-100: 読み取り専用公開リンク共有・任意パスコード・有効期限・トークン再発行・公開閲覧ビュー（M71 Phase 3）

**確認したいこと**: （1）オンライン通常文書のエディタオーバーフローメニューまたはコマンドパレットから **公開共有リンク** モーダルを開き、有効期限プリセット（無期限／24時間／7日間／30日間）および任意パスコード（4 文字以上）を設定して高エントロピー URL（`<base>/shared/<token>`）を発行・コピー・更新でき、ゴミ箱内文書・オフライン／未同期 `local-*` 文書では共有が抑止されること、（2）未認証ブラウザ／シークレットウィンドウから `<base>/shared/<token>` を直接開くと、ログイン済みワークスペースやサイドバー・他文書・フォルダ／タグ／所有者名／内部文書 ID を一切露出しない独立の読み取り専用公開閲覧ページが起動し、パスコード設定時はパスコード入力画面（誤入力で 401 インラインエラー＋連続失敗で 429 レート制限、正解で本文表示）を経て Markdown（ルビ・傍点・目次・脚注等）／PlainText の横書き・縦書き切替・配色テーマ／文字サイズ／言語切替付きで閲覧できること、（3）HTTP レスポンス（`/shared/<token>` および `/api/public/shared/<token>`）へ `X-Robots-Tag: noindex, nofollow`・`Cache-Control: no-store`（API）・厳格 CSP・`Referrer-Policy: no-referrer` が付与され、Service Worker が `/api/public/*` をキャッシュしないこと、ならびに（4）二段階確認付き **リンク再発行** で旧トークンが即座に 404 無効化され、**公開を停止** または文書のゴミ箱移動で共有リンクが即座に無効化されること。

**手順**:
1. **オーナー側での共有リンク発行・コピー・更新（ゴミ箱・オフライン保護含む）**:
   - フォルダ・タグおよびルビ記法（例: `｜漢字《かんじ》`）を含む通常文書を開き、ツールバー **その他 (`…`)** → **公開共有リンク**（またはコマンドパレット「公開共有リンクを管理」）を開く。
   - 確認項目: 初期状態が「未共有」と表示され、有効期限（例: **7日間**）とパスコード（例: `share-2026`、4 文字未満はインラインエラーで送信抑止）を入力して **公開リンクを作成** を押すと、`公開中`・`パスコード保護あり` バッジと `<base>/shared/<token>` の共有 URL 欄・**URLをコピー**・**新しいタブで開く** が表示されること。
   - ゴミ箱内文書またはオフライン状態では公開共有モーダルを開けず案内エラーが表示されることを確認する。
2. **未認証ブラウザでの公開閲覧・パスコード解除・横書き／縦書き・表示設定**:
   - シークレットウィンドウ（未認証）で発行した `<base>/shared/<token>` を開く。
   - 確認項目: ワークスペースやログイン画面ではなく独立のパスコード入力カードのみが表示され、誤ったパスコードではインラインエラー（401）＋入力クリア＋表示トグル自動非表示となり、正しいパスコードで読み取り専用記事が表示されること（`<textarea>`・編集 UI・サイドバー・フォルダ名・タグ名・所有者名・文書 ID が一切表示されないこと、ブラウザタブタイトルが `<文書タイトル> - TamaTsuzura` になること）。
   - ヘッダの **縦書き** / **横書き** 切替および **表示** 設定（テーマ 4 種・文字サイズ・言語 JA/EN）を操作し、PC 広幅・モバイル狭幅（360×640）・`forced-colors: active` で横溢れなく読めることを確認する。
   - ブラウザ DevTools の Network / Application タブで、`/shared/<token>` および `/api/public/shared/<token>` に `X-Robots-Tag: noindex, nofollow` が付与され、Service Worker キャッシュに `/api/public/*` が保存されていないことを確認する。
3. **リンク再発行・公開停止・ゴミ箱移動連動・サブディレクトリ Apache CGI 整合**:
   - オーナー側モーダルで **リンクを再発行** → 確認ボタンを押して新 URL を発行する。
   - 確認項目: 旧 URL を未認証ブラウザで開くと「公開文書が見つかりません（404）」表示となり、新 URL はパスコード保護を引き継いで開けること。
   - **公開を停止** → 確認ボタンを押すと新 URL も 404 になること。さらに再度リンクを発行した状態で文書をゴミ箱へ移動すると即座に公開リンクが 404 無効化されることを確認する。
   - Apache CGI サブディレクトリ配置環境では `./setup.sh` 後の `.htaccess` 経由で `<PUBLIC_URL_PATH>/shared/<token>` が `200 text/html`＋`X-Robots-Tag: noindex, nofollow` で配信されることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Share,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api,App,Static,Auth/Crypto,Storage,Storage/Share,Storage/Schema,Storage/RateLimit,Storage/Types}.hs`、`deploy_assets/templates/htaccess.in`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Ffi,Api,Routing,QuickPalette,I18n,I18n/En,State,State/Helpers,Action,App,Update/{Core,Auth,Nav,Editor,Share},View,View/{Editor,Modals,PublicShare}}.hs`、`src/client/web/{sw.js,styles/modals.css}`、`e2e/tests/47-m71-account-storage-trash-share.spec.mjs` の変更時。

---

### MT-101: 管理 CLI 保守・`.htaccess` セキュリティヘッダ＆プロキシ整合・Warp 接続プール／構造化ログ／グレースフルシャットダウン（M72 Phase 1）

**確認したいこと**: （1）`tamatsuzura-admin` の新設サブコマンド（`wal-checkpoint [--mode passive|full|restart|truncate]`・`vacuum`・`integrity-check`・`db-info`・`revoke-sessions --username <name>`）および `deploy_assets/crontab.example` が実 DB で正常に動作し、`db-info` が本体／`-wal`／`-shm` サイズ・ユーザー別使用量・有効／期限切れセッション数を報告すること、（2）Apache `.htaccess` および Warp の双方で `Cross-Origin-Opener-Policy: same-origin`・`Cross-Origin-Resource-Policy: same-origin` と `icons/*` の `Cache-Control: public, max-age=86400` が付与され、`setup.sh` で `USE_HTTPS=true`・`TRUST_PROXY_HEADERS=true`・`TRUSTED_PROXIES` 非空時に未信頼ピアからの偽装 `X-Forwarded-Proto: https` でも HTTP→HTTPS 301 リダイレクトが強制されること、（3）`scripts/build-server.sh` が `MAX_GLIBC_VERSION=2.34` 上限検証を実行すること、ならびに（4）Warp 常駐サーバ（`tamatsuzura-server`）が SQLite 接続プール・標準エラー出力への構造化 JSONL ログ（公開共有トークンとクエリ文字列の秘匿マスク付き）・`SIGTERM` 時のグレースフルシャットダウン（`server_shutdown_start` → 処理中リクエスト完了 → `server_shutdown_complete`）で安全に停止すること。

**手順**:
1. **管理 CLI 保守サブコマンド検証**:
   - 稼働または検証用 SQLite DB に対し、以下を順に実行する:
     - `tamatsuzura-admin --db-path <db> db-info`（`schema_version=17`・`db_file_bytes`・`wal_file_bytes`・`users`・`active_sessions`・`expired_sessions`・`@<user>` 行が出力されること）
     - `tamatsuzura-admin --db-path <db> wal-checkpoint --mode truncate`（`busy=0`・`mode=TRUNCATE` で完了すること）
     - `tamatsuzura-admin --db-path <db> integrity-check`（`Database integrity check passed (ok)` で終了コード 0 となること）
     - `tamatsuzura-admin --db-path <db> vacuum`（`Database VACUUM completed` で終了コード 0 となること）
     - `tamatsuzura-admin --db-path <db> revoke-sessions --username <user>`（対象ユーザーのセッションのみ失効し、次回 API 呼び出しで 401 となること）
2. **Warp 常駐サーバの接続プール・JSONL ログ・SIGTERM グレースフルシャットダウン・ヘッダ確認**:
   - `tamatsuzura-server --host 127.0.0.1 --port 18080 --db-path <tmp-db> --static-dir dist/web --db-pool-size 4 --graceful-shutdown-seconds 5 2> warp.jsonl &` で起動する。
   - `curl -i http://127.0.0.1:18080/api/health`・`curl -i http://127.0.0.1:18080/`・`curl -i http://127.0.0.1:18080/icons/icon-192.png`・`curl -i http://127.0.0.1:18080/favicon.ico`・`curl -i "http://127.0.0.1:18080/shared/SECRET_TOKEN_012345678901234567890123456?foo=bar"` を実行する。
   - 確認項目:
     - `/api/health` と `/` 双方に `Cross-Origin-Opener-Policy: same-origin`・`Cross-Origin-Resource-Policy: same-origin` が付与され、`/icons/icon-192.png` および `/favicon.ico` に `Cache-Control: public, max-age=86400` が付与されること。
     - `warp.jsonl` の各行が有効な JSON オブジェクトであり、`server_start`・`http_access` が記録され、`/shared/...` の `path` が `"/shared/<redacted>"` にマスクされてトークンや `?foo=bar`・Cookie が一切出力されないこと。
   - 起動中プロセスへ `kill -TERM <pid>` を送信し、`warp.jsonl` に `server_shutdown_start` (`"signal":"SIGTERM"`) と `server_shutdown_complete` が記録されて終了コード 0 で停止することを確認する。
3. **Apache CGI `setup.sh` の `TRUSTED_PROXIES` リダイレクト整合・`crontab.example`・glibc 上限確認**:
   - `deploy.conf` に `USE_HTTPS=true`, `TRUST_PROXY_HEADERS=true`, `TRUSTED_PROXIES="127.0.0.1, 10.0.0.0/8"` を設定して `./setup.sh` を実行し、生成された `.htaccess` に `RewriteCond expr "%{REMOTE_ADDR} -ipmatch '127.0.0.1' || %{REMOTE_ADDR} -ipmatch '10.0.0.0/8'"`・`TT_TRUSTED_HTTPS`・COOP/CORP・`icons/*` の `max-age=86400` が含まれること、および `scripts/package-deploy.sh` 展開後に `crontab.example` が同梱されていることを確認する。
   - Docker 環境で `USE_DOCKER=1 scripts/build-server.sh` を実行し、`tamatsuzura-cgi` / `tamatsuzura-admin` が最大 `GLIBC_2.34` 以下で検証通過することを確認する。

**再実施が必要になる変更**: `src/server/src/TamaTsuzura/Server/{Admin,App,Config,Logging,Static,Auth/Middleware,Storage,Storage/Pool,Storage/Schema,Storage/Types}.hs`、`src/server/app/WarpMain.hs`、`deploy_assets/{setup.sh,crontab.example,templates/htaccess.in}`、`scripts/{build-server.sh,package-deploy.sh}`、`.github/workflows/ci.yml` の変更時。

---

### MT-102: 実 CGI＋Apache 2.4 `.htaccess` 検証・Firefox／WebKit クロスブラウザ E2E・追加静的 Lint（M72 Phase 2）

**確認したいこと**: （1）`scripts/verify-cgi-apache.sh` による `tamatsuzura-cgi` 実起動（CGI/1.1 環境変数・`ScriptAlias /api`・`POST /api/auth/register`・未認証 401・不正設定 500 JSON）および実 Apache 2.4 (`AllowOverride FileInfo Limit`) での `.htaccess` ルーティング・`.br`/`.gz` サイドカー無二重圧縮配信・秘匿ファイル＆`api.cgi` 直アクセス 403 遮断・COOP/CORP・`icons/*` キャッシュ・`TRUSTED_PROXIES` 未信頼ピア 301 リダイレクトがすべて成功すること、（2）Playwright の Firefox / WebKit クロスブラウザ主要スモーク（`48-m72-cross-browser-smoke.spec.mjs`）が Wasm 起動・認証・縦書き（`vertical-rl`）＋ルビ／縦中横・オフライン同期・Safari/iOS 既知回避策・公開共有閲覧をエラーゼロで通過し、`e2e/package-lock.json` による `npm ci` 再現性が保たれていること、ならびに（3）`scripts/lint.sh`（および CI `static-lint` ジョブ）が HLint・ShellCheck・JS 構文・CSS モジュール／`--tt-*` カスタムプロパティ・OpenAPI 3.x スキーマ・JSON・CI YAML を一貫して検証し、`native-check` での JS 単体テスト二重実行が解消されていること。

**手順**:
1. **実 CGI / Apache 2.4 自動検証**:
   - `apache2` 導入環境（または GitHub Actions `cgi-apache-verify` ジョブ）で `scripts/verify-cgi-apache.sh --require-apache` を実行する（`apache2` 未導入のローカル環境では `--require-apache` なしで実行し、Direct CGI/1.1 5/5 パスを確認する）。
   - 確認項目: 全チェック（Direct CGI/1.1 5/5、Apache 2.4 ルーティング・サイドカー byte 一致・403 遮断・`/shared/<token>` `X-Robots-Tag`・未信頼ピア 301 リダイレクト）が終了コード 0 で通過すること。
2. **Firefox / WebKit クロスブラウザスモーク＆拡張 E2E**:
   - ローカル Warp サーバ起動状態で `scripts/test-live-e2e.sh http://127.0.0.1:<port> --cross-browser-smoke`（または `--docker` 併用）を実行する。
   - 確認項目: `[firefox-smoke]` と `[webkit-smoke]` の 2/2 がパスし、コンソールエラー／ページエラーゼロで完了すること。
   - 必要に応じてエンジンごとに新規 DB・Warp を起動し `scripts/test-live-e2e.sh http://127.0.0.1:<port> -- --project=firefox tests/49-m72-cross-browser-extended.spec.mjs`（および `--project=webkit`）を実行し、所有者分離・履歴・ゴミ箱・アカウント／セッション・パスコード公開共有・テーマ／i18n がエラーゼロで通過すること。
3. **統合静的 Lint と CI ワークフロー確認**:
   - `scripts/lint.sh`（`shellcheck` / `python3-yaml` 導入環境では `STRICT_LINT=1 scripts/lint.sh`）を実行する。
   - 確認項目: HLint 0 件・ShellCheck 警告 0 件・OpenAPI 3.x 参照整合 OK・CSS 未定義カスタムプロパティ 0 件・全 `.js`/`.mjs` 構文 OK・CI ワークフロー YAML OK で終了コード 0 となること。

**再実施が必要になる変更**: `scripts/{verify-cgi-apache.sh,lint-static.py,lint.sh,test.sh,test-live-e2e.sh}`、`e2e/{package.json,package-lock.json,playwright.config.mjs,helpers/live.mjs,tests/48-m72-cross-browser-smoke.spec.mjs,tests/49-m72-cross-browser-extended.spec.mjs}`、`.github/workflows/ci.yml`、`.gitignore` の変更時。

---

### MT-103: 文書ダイレクト起動高速化・一覧完全遅延ロード・非表示時 VDOM 未構築・未読込ログアウト保護（M73 Phase 1）

**確認したいこと**: （1）モバイル幅（`< 900px`）で個別文書 URL（`/documents/<id>`）を直接開いた際、初期クリティカルパスで `GET /api/auth/me` と `GET /api/documents/<id>` のみが発行され、`GET /api/documents`・`/api/tags`・`/api/folders`・`/api/templates`・`/api/health` が未発行のまま最速でエディタ表示・編集可能になること、（2）非表示状態のサイドバー（モバイル編集画面・PC サイドバー折りたたみ・Zen モード）では `.tt-sidebar` DOM が構築されず `<div id="tt-doc-sidebar" class="tt-slot-empty" aria-hidden="true"></div>` プレースホルダで `.tt-shell` 子インデックスが維持され、PC サイドバー開閉やリサイズで CodeMirror 6 の Undo 履歴や IME 変換状態が破棄されないこと、（3）「一覧へ戻る」・PC サイドバー展開・メタデータ整理パネル・コマンドパレット・`[[Wiki リンク]]` 入力／クリック・ZIP バックアップモーダル・ドラフトセンターの各導線で不足データが遅延取得されること、ならびに（4）全オフラインストア未読込状態で他文書に未保存ドラフト／未同期保存が残存している際にログアウトを押下すると確認モーダルで保護され、未認証（`401`）時は `GET /api/health` で新規登録無効化設定（`registrationEnabled`）が正しく反映されること。

**手順**:
1. **モバイル `/documents/<id>` ダイレクト起動と一覧遅延ロード**:
   - サーバ起動・ログイン済みの状態で文書を複数件作成し、うち 1 件の URL（`<base>/documents/<id>`）を控える。
   - DevTools をモバイル幅（例: 390×844）にし、Network タブを「Fetch/XHR」で絞り込んだ状態で `<base>/documents/<id>` を新規タブまたはリロードで開く。
   - 確認項目: 文書が開くまでの間に発行される API が `/api/auth/me` と `/api/documents/<id>` のみであり、`/api/documents` 一覧・`/api/tags`・`/api/folders`・`/api/templates`・`/api/health` が初期表示前に発行されないこと。Elements タブで `.tt-sidebar` が存在せず `<div id="tt-doc-sidebar" class="tt-slot-empty" aria-hidden="true"></div>` が配置されていること。
   - 続いてツールバーの **一覧へ** をタップする。
   - 確認項目: このタイミングで初めて `/api/documents`・`/api/tags`・`/api/folders` が取得され、文書一覧が表示されること。
2. **PC 2 ペイン展開・折りたたみ起動と CodeMirror Undo 維持**:
   - PC 幅（`>= 900px`）でサイドバーを折りたたんだ状態にし、`<base>/documents/<id>` をリロードする。
   - 確認項目: 一覧 API 未発行のまま対象文書が開き、本文へ数文字追記した直後にサイドバー展開ボタンをクリックすると一覧が遅延取得され、そのまま `Ctrl+Z` / `Cmd+Z` で追記直前の Undo 履歴が維持されていること。
   - サイドバーを展開状態のまま `<base>/documents/<id>` をリロードし、対象文書が先頭で取得・表示された直後に一覧系 API が遅延取得されることを確認する。
3. **依存導線・未読込ログアウト保護・未認証 `registrationEnabled`**:
   - モバイル `/documents/<id>` 直接起動直後に **整理** パネル（タグ・フォルダ補完）、コマンドパレット（テンプレート）、プレビュー内 `[[文書タイトル]]` リンク、**ドラフトセンター**、**バックアップ / ZIP** モーダルが欠落なく遅延取得・動作することを確認する。
   - 別文書に未保存ドラフトを残した状態で `<base>/documents/<id>` を直接開き、一覧へ戻らず即座に **ログアウト** を押下した際、未保存／未同期警告ダイアログ（危険ボタン）が表示されることを確認する。
   - `ALLOW_REGISTRATION=false` 環境で未ログイン状態でトップまたは `/documents/<id>` を開いた際、`401` 後に `/api/health` が取得されて新規登録タブが非表示となることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Action,App,Ffi,Logic,OfflineSync,State,State/{Helpers,SubStates},Update/{Auth,BackupExport,Core,Display,Documents,Editor,Nav,OfflineSync},View,View/{Editor,List,Modals}}.hs`、`src/client/web/bridge/{draft-storage,offline-store}.js`、`e2e/tests/50-m73-direct-document-launch.spec.mjs` の変更時。

---

### MT-104: Wasm 起動中 JS 先行プリフェッチ・SWR キャッシュ即時表示＆裏検証・PWA 限定最終閲覧文書復元（M73 Phase 2）

**確認したいこと**: （1）`/documents/<id>`（および PWA スタンドアロン `/`）の起動時、Wasm バイナリ取得・インスタンス化と並列に同一オリジン・`cache: "no-store"` で `GET /api/me` と対象文書 `GET /api/documents/<id>` が JS から先行発行され、Wasm 起動時に重複リクエストなく単回消費（one-shot）されること（公開共有 `/shared/<token>`・オフライン・`local-*`・クロスオリジン API では未発火、401／別ユーザー検知時は即破棄）、（2）有効期限内のキャッシュ済み認証プロフィールと対象文書キャッシュがある場合にネットワーク応答完了前（または低速回線エミュレーション下）に即座に文書が描画されて編集開始でき、同一ユーザー昇格・オフライン降格時に未保存入力や CodeMirror Undo 履歴が維持され、裏再検証でクリーン時は最新同期・ダーティ時は上書き禁止＋更新／ゴミ箱／404 孤立ドラフト救出通知・401／別ユーザー時は未保存ドラフトを保護したうえでキャッシュ／表示設定／エディタが即座にリセットされ、CSRF 未確定中の状態変更操作が抑止／待機すること、（3）PWA スタンドアロンモード（ホーム画面追加／スタンドアロン起動）でのみ最終閲覧文書がユーザー・ベースパス別に記憶され、メモリ破棄後の `/` 再起動で一覧を経由せず前回文書がダイレクト復元され、通常ブラウザの複数タブ運用には一切干渉せず、「一覧へ戻る」・ゴミ箱タブ切替・ログアウト・削除・404・他タブ削除で記憶がクリアされること。

**手順**:
1. **Wasm 並列 JS 先行プリフェッチと単回消費（重複リクエストゼロ）**:
   - ログイン済み状態で DevTools の Network タブ（Fetch/XHR + WASM）を開き、`<base>/documents/<id>` をハードリロードする。
   - 確認項目: `GET /api/me` と `GET /api/documents/<id>` の Waterfall 開始時刻が `tamatsuzura-client.wasm` のダウンロード完了を待たずに並列開始されており、起動完了までに各エンドポイントが 1 回ずつしか発行されないこと（二重取得なし）。公開共有 URL（`<base>/shared/<token>`）を開いた場合は `/api/me`・`/api/documents/*` の先行プリフェッチが一切発行されないこと。
2. **SWR キャッシュ即時表示・裏検証・ダーティ保護・401 多層防御リセット**:
   - 一度開いて IndexedDB にキャッシュされた文書 URL（`<base>/documents/<id>`）を、DevTools の Network スロットリング（Slow 3G 等）を有効にした状態でリロードする。
   - 確認項目: `/api/me` 応答完了前（ステータスバッジ「接続確認中...」）にキャッシュ本文が CodeMirror へ即座に描画されてキー入力を開始でき、応答完了後に未保存入力と Undo 履歴（`Ctrl+Z`）を保ったままオンライン状態へ昇格すること。昇格前に **ゴミ箱へ移動**・**複製**・**ピン留め** 等の状態変更ボタンを押下できないこと（保存は認証確定後に自動実行されること）。
   - 別端末（または別ブラウザ）から同一文書を更新・保存した直後に、旧キャッシュを持つ端末で Slow 3G 下リロード→即時入力（ダーティ化）を行い、裏再検証完了を待つ。
   - 確認項目: ローカル入力が上書きされず、サーバ側更新通知バナーが表示されること（未編集のままなら最新内容へ静かに同期されること）。同様にサーバ側で削除（404）された場合は孤立ドラフトとして救出されること。
   - 別タブまたは管理操作でセッションを失効（全セッションログアウト等）させた状態でキャッシュ済み文書 URL をリロードする。
   - 確認項目: 裏の `GET /api/me` が `401` を返した瞬間に認証画面へ遷移し、エディタがクリアされ、IndexedDB の `cached_docs` / `auth_profile` が消去される一方、SWR 中に入力した未保存内容があれば `drafts` ストアへ退避保護されていること。
3. **PWA スタンドアロン限定 `/` 直接復元と通常ブラウザ複数タブ非干渉**:
   - **スマートフォン実機（iOS Safari「ホーム画面に追加」または Android Chrome PWA インストール）**でアプリをスタンドアロン起動し、文書 A を開いて編集・閲覧したあと、アプリスイッチャーからタスク終了（または別アプリ切替によるメモリ破棄）後にホーム画面アイコンから `/` を再起動する。
   - 確認項目: 文書一覧画面を経由せず文書 A がダイレクトに開かれること（`GET /api/documents` 一覧 API は未発行）。
   - 続いてツールバーの **一覧へ** をタップして一覧画面へ戻ったあと再度タスク終了→再起動する。
   - 確認項目: 記憶がクリアされており、次回 `/` 起動時は一覧画面が開くこと。
   - **通常ブラウザ（非スタンドアロン）**でタブ 1 に文書 A、タブ 2 に `/`（一覧）を開き、タブ 1 で文書 B を開いたあとにタブ 2 をリロードする。
   - 確認項目: 通常ブラウザでは最終閲覧文書が記録・復元されず、タブ 2 は一覧画面（または未保存ドラフト既定動作）のままでタブ 1 の操作に一切干渉されないこと。

**再実施が必要になる変更**: `src/client/web/{index.js,browser-bridge.js,bridge/boot-prefetch.js,bridge/pwa-restore.js,boot-recovery.test.mjs,browser-bridge.test.mjs,build-assets.test.mjs}`、`src/client/src-core/TamaTsuzura/Client/{Action,App,Ffi,I18n,I18n/En,OfflineSync,State,State/{Helpers,SubStates},Update/{Auth,BackupExport,Core,Documents,Nav,OfflineSync,Revisions,Share,Swr},View/{Chrome,Editor,List}}.hs`、`e2e/tests/50-m73-direct-document-launch.spec.mjs` の変更時。

---

### MT-105: API 統合ブートストラップ・一括文書取得・弱 ETag/304・構造化 `ApiError.reason`（M77 Phase 3）

**確認したいこと**: （1）通常トップ `/` ログイン起動時に従来の 7 本の並列 GET ではなく単一の `GET /api/workspace/bootstrap`（1 リクエスト）で一覧・タグ・フォルダ・テンプレート・設定・カーソル・容量が取得されること、（2）`/documents/<id>` 直接起動後のアイドル補完が `GET /api/workspace/bootstrap?include=preferences,cursors`（1 リクエスト）、サイドバー展開が `GET /api/workspace/bootstrap?include=documents,tags,folders`（1 リクエスト）へ集約されていること、（3）標準 JSON バックアップ出力およびフォルダ階層 ZIP 出力で未キャッシュ文書が `POST /api/documents/batch-fetch`（最大 25 件/チャンク）へバッチ集約されること、（4）認証済み GET 7 エンドポイントで弱 `ETag` が返却され、再検証時に `If-None-Match` → `304 Not Modified`（`Cache-Control: no-store`・`X-TamaTsuzura-User-Id`・空ボディ維持）が機能し、ログアウト／アカウント切替時にクライアント側インメモリ `EtagCache` が破棄されること、ならびに（5）409/413/403 エラー時に `ApiError.reason` に基づく日英ローカライズ文言が表示されること。

**手順**:
1. **通常起動・サイドバー展開の CGI リクエスト数削減**:
   - ログイン済み状態で DevTools の Network タブ（Fetch/XHR）を開き、トップ `/` をリロードする。
   - 確認項目: `GET /api/me` の直後に `GET /api/workspace/bootstrap` が **1 回** だけ発行され、従来の `/api/documents`・`/api/tags`・`/api/folders`・`/api/templates`・`/api/me/preferences`・`/api/me/cursors`・`/api/me/storage-usage` の 7 並列リクエストが発生しないこと（計 2 本）。
   - モバイル幅（390×844）で `<base>/documents/<id>` を直接開き、初期表示後にツールバーの **一覧へ** をタップした際、`GET /api/workspace/bootstrap?include=documents%2Ctags%2Cfolders` の **1 回** のみで一覧・タグ・フォルダが読み込まれること。
2. **一括バックアップ／ZIP エクスポートの `batch-fetch` 集約**:
   - 複数件（例: 30 件以上）の文書を作成後、DevTools の Network タブを開いた状態で JSON バックアップ出力およびフォルダ階層 ZIP 出力を実行する。
   - 確認項目: 未キャッシュ文書の取得に個別 `GET /api/documents/<id>` ではなく `POST /api/documents/batch-fetch`（最大 25 件単位）が使用され、全件が欠落なく出力されること。
3. **弱 `ETag` / `If-None-Match` → `304 Not Modified` と `no-store` 維持**:
   - DevTools の Network タブで `GET /api/workspace/bootstrap` および `GET /api/documents` のレスポンスヘッダを確認し、`ETag: W/"..."`・`Cache-Control: no-store`・`X-TamaTsuzura-User-Id` が付与されていること。
   - 同一セッション内で文書一覧再取得や同一文書再表示を行った際、リクエストヘッダに `If-None-Match: W/"..."` が送出され、未変更時は `304 Not Modified`（ボディ 0 バイト・`Cache-Control: no-store`・`X-TamaTsuzura-User-Id` 維持）で正常表示されること。
   - 続いて文書を 1 件更新・保存した直後の再取得では `200 OK` と新しい `ETag` が返却されること。ログアウト後に別アカウントでログインしても前ユーザーの `ETag` が送信されないこと。
4. **Apache CGI 環境での `HTTP_IF_NONE_MATCH` 転送と `ApiError.reason` 表示**:
   - 実 Apache CGI 環境（または `scripts/verify-cgi-apache.sh` / `scripts/test-live-api.sh`）で `If-None-Match` が `304 Not Modified` を返し、`DELETE /api/documents/<activeId>/permanent` の `409` が `reason: "document_not_trashed"`、CSRF 欠落の `403` が `reason: "csrf_invalid"` を返すことを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Api/{Error,Raw,Workspace}.hs`、`src/server/src/TamaTsuzura/Server/{Api,Api/{ETag,Params},Handler/Workspace,Storage/Workspace,Middleware/AuthContext}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,App,Ffi,I18n,OfflineSync,State,Update/{BackupExport,Core,Nav,Share}}.hs`、`src/client/web/bridge/boot-prefetch.js`、`docs/api/openapi.yaml`、`scripts/{verify-cgi-apache.sh,test-live-api.py}` の変更時。

---

### MT-106: IndexedDB v9 独立ストア移行・ZIP 遅延ロード（SW オフライン含む）・`localStorage` 物理分離とログアウトスクラブ（M78 Phase 2）

**確認したいこと**: （1）既存ブラウザ（IndexedDB v8、`user_ext_prefs` に `cachedTemplates` と `recentDocIds` が同居）から最新版（v9）へアクセスした際、`cached_templates`・`user_local_state` ストアへ無損失で自動分離移行され、`user_ext_prefs` から両フィールドが除去されること（`cached_docs` 全件再走査なし）、（2）初回ページ読み込み時には `zip-writer.<hash>.js` / `zip-reader.<hash>.js` がネットワーク取得・`modulepreload` されず、ZIP 出力／インポート実行時に動的 `import()` で遅延取得され、さらにオフライン時でも Service Worker のプリキャッシュ（`APP_SHELL_ASSETS` 16 エントリ）から正常に動的ロードされて ZIP 出力／インポートが動作すること、（3）表示設定が `localStorage` の `tamatsuzura_synced_display_prefs`（共通 12 項目）・`tamatsuzura_device_layout_prefs`（端末固有 13 項目）・`tamatsuzura_guest_synced_display_prefs`（ゲスト共通基準）へ物理分離され、旧単一キー（`tamatsuzura_display_settings`）しか持たない既存ブラウザからの初回読込で設定が透過引き継ぎされ、保存後に旧キーが掃除され、ログアウト時に同期キーのみゲスト基準へスクラブされて端末固有設定が一切破壊されないこと。

**手順**:
1. **IndexedDB v8→v9 移行と独立ストア動作**:
   - ログイン後にテンプレートを 1 件以上取得し、複数文書を切り替えて MRU 履歴を生成したあと、DevTools の Application → IndexedDB → `tamatsuzura` を確認する。
   - 確認項目: バージョンが `9` であり、`cached_templates` にテンプレート配列、`user_local_state` に `recentDocIds` がそれぞれ独立保存され、`user_ext_prefs` のレコードには `cachedTemplates`・`recentDocIds` が残っていないこと。リロード後にクイックスイッチャーの「最近」バッジおよびオフライン時のテンプレート一覧が維持されること。
2. **ZIP チャンク遅延 `import()`（初回未読込・実行時ロード・オフライン SW 動作）**:
   - キャッシュ無効（Disable cache）でアプリを開き、DevTools の Network タブ（JS フィルタ）および Elements タブの `<head>` を確認する。
   - 確認項目: 初期ロード完了時点で `zip-writer.*.js`・`zip-reader.*.js` が `<link rel="modulepreload">` にも Network 取得一覧にも含まれていないこと。
   - サイドバー **復元・ZIP** → **ZIP を出力**（および ZIP ファイル選択インポート）を実行する。
   - 確認項目: 出力実行時に初めて `zip-writer.*.js` が、ZIP 選択時に初めて `zip-reader.*.js` が動的ロードされて正常完了すること。
   - 一度リロードして Service Worker が有効な状態で DevTools の Network を **Offline** にし、ページ再読み込み後に **ZIP を出力** を実行する。
   - 確認項目: オフラインでも Service Worker の Cache Storage から `zip-writer.*.js` が供給されて ZIP 出力が完了すること。
3. **`localStorage` 物理分離・旧キー透過移行・ログアウトスクラブ**:
   - DevTools Application → Local Storage で、ログイン後に `tamatsuzura_synced_display_prefs` と `tamatsuzura_device_layout_prefs` が別キーで保存され、旧キー `tamatsuzura_display_settings` が存在しないことを確認する。
   - （互換確認）DevTools Console で両新キーを削除し、旧キー `tamatsuzura_display_settings` へ `{"theme":"dark","sidebarCollapsed":true}` を書き込んでリロードする。
   - 確認項目: ダークテーマおよびサイドバー折りたたみが引き継がれ、表示設定を 1 回変更すると新キーへ移行されて旧キーが消去されること。
   - ログアウトを実行する。
   - 確認項目: `tamatsuzura_synced_display_prefs` がゲスト基準（`tamatsuzura_guest_synced_display_prefs`）へスクラブされる一方、`tamatsuzura_device_layout_prefs`（サイドバー折りたたみ・分割比率・自動保存間隔等）がそのまま保持され、IndexedDB の `cached_templates`・`user_local_state` を含むユーザー向け全 10 ストアおよび `auth_profile`（計 11 ストア）からユーザーデータが完全消去されること。

**再実施が必要になる変更**: `src/client/web/bridge/{constants,namespace,lifecycle,display-dom,browser-env,tab-sync,offline-search,idb-repo,ui-bridge,db,offline-store,file-transfer}.js`、`src/client/web/{browser-bridge,editor-entry,index,build-assets}.js/.mjs`、`scripts/build-wasm.sh`、`src/client/src-core/TamaTsuzura/Client/{Ffi,OfflineSync,Update/Core,Update/Editor,Update/Nav,Update/PrefsSync}.hs` の変更時。

---

### MT-107: 統合設定モーダル・共通文書インスペクタ・ツールバー／入出力／マクロ合理化・単一 DOM モバイル下部バー＆`<datalist>` 撤去（M78 Phase 3）

**確認したいこと**: （1）旧来の分散 6 箇所（表示設定バー・モバイル詳細ボトムシート・拡張フルペイン・ショートカットモーダル・アカウントモーダル・バージョン情報モーダル）が単一タブ付き **設定モーダル（`.tt-settings-modal`）** へ統合され、認証済み時は 5 タブ（表示・執筆／拡張機能／ショートカット／アカウント・同期／アプリ情報）、未認証時は 2 タブ（表示・執筆／アプリ情報）、公開共有ページ `/shared/<token>` では閲覧専用設定（テーマ・文字サイズ・言語・縦書き）のみを表示すること（読了速度 CPM は表示・執筆タブへ統合、共通表示設定同期トグルの正本はアカウント・同期タブに置き表示・執筆タブには 1 行ショートカットを配置）、（2）ヘッダが 1 クリック配色テーマ循環ボタン・**設定** ボタン・単一統合ランチャー（**検索・コマンド**、`Ctrl+Alt+K` / `Ctrl+Shift+P` 両維持）へ整理され、PC ツールバーが主要操作＋構造化 `…` ドロップダウン（`.tt-toolbar-more-btn` / `.tt-toolbar-overflow-panel`）、入出力が 2 系統（単文書 **エクスポート・変換** vs 一括 **バックアップ・取込**［JSON / ZIP / 復元 / 取込 / D&D］）、マクロ管理モーダルがインライン繰り返し再生セクションを統合していること、（3）アウトライン・整理＆バックリンク・校正診断が共通の **文書インスペクタドロワー（`.tt-inspector-drawer`）** へ統合され、4 状態（閉・アウトライン・整理・校正）切替中も `.tt-workspace` 子インデックス 1 の CodeMirror 6（`.tt-cm-pane`）が再マウントされず Undo 履歴が維持され、リビジョン履歴とは独立動作すること、ならびに（4）モバイル狭幅（360×640 / 320×568）片手下部バーが上部配置と同一の単一 DOM（`.tt-editor-dock` / `.tt-sidebar-tabs-bar`）＋CSS `order` / 利き手クラスで切り替わり（再マウント・Undo 消失なし）、一括フォルダ移動からも `<datalist>` が撤去され共通インライン候補チップ（`.tt-suggestion-chip`）で補完できること。

**手順**:
1. **統合設定モーダル（認証済み 5 タブ／未認証 2 タブ／公開共有）**:
   - 未ログイン状態でヘッダの **設定** ボタンをクリックする。
   - 確認項目: `.tt-settings-modal` が開き、タブが **表示・執筆** と **アプリ情報** の 2 つのみであること（アカウント・拡張・ショートカットタブ非露出）。
   - ログイン後にヘッダの **設定** ボタンをクリックし、5 タブ（**表示・執筆** / **拡張機能** / **ショートカット** / **アカウント・同期** / **アプリ情報**）を順に切り替える。
   - 確認項目: 表示・執筆タブ内に読了速度（CPM プリセット `400/500/600/800`）とアカウント・同期タブへの 1 行同期ショートカットがあり、共通表示設定同期の ON/OFF 正本がアカウント・同期タブにあること。Zen モード中に `Ctrl+/`（macOS `⌘/`）でショートカットタブを開き `Escape` を押下した際、設定モーダルのみが閉じて Zen モードが維持されること。公開共有 URL（`/shared/<token>`）では編集・アカウントタブを一切含まない閲覧専用設定のみが表示されること。
2. **ヘッダ・ツールバー `…`・統合ランチャー・2 系統入出力・統合マクロ管理**:
   - PC 幅（1280×800）でヘッダのテーマ循環ボタン（自動→ライト→ダーク→セピア→ハイコントラスト→自動）と単一ランチャー（**検索・コマンド**、および `Ctrl+Alt+K` / `Ctrl+Shift+P`）を操作し、コマンドパレット内タブ（文書切替／コマンド）の `ArrowLeft` / `ArrowRight` キーボード移動でフォーカスがタブに維持されることを確認する。
   - エディタツールバーの **その他 (`…`)** を開き、保存前差分・履歴・印刷・エクスポート・変換・マクロ管理・ゴミ箱へ等がカテゴリ見出し付きで整理されていることを確認する。
   - サイドバーの **バックアップ・取込** から JSON / ZIP 出力・復元・通常ファイル取込が 1 モーダルに集約され、ツールバー `…` → **エクスポート・変換** から単文書出力・形式変換が開くことを確認する。
   - ツールバー `…` → **マクロ管理** を開き、同一モーダル内で繰り返し再生（回数・末尾まで・スロット選択）とスロット管理（選択中スロット削除後の残存スロット自動フォールバック再生含む）が行えることを確認する。
3. **共通文書インスペクタドロワーと CodeMirror Undo 維持**:
   - Markdown 文書を開き本文へ数文字追記したあと、ツールバーの **インスペクタ**（または `Ctrl+Alt+O`）でドロワーを開き、**アウトライン** → **整理・リンク** → **校正** → 閉じる と切り替えた直後に `Ctrl+Z` / `Cmd+Z` を押下する。
   - 確認項目: 4 状態の切替後も追記直前の Undo 履歴が破壊されず元に戻ること、および **履歴** パネルを開いてもインスペクタが排他・競合しないこと。
4. **モバイル単一 DOM 下部バーと `<datalist>` 非使用一括フォルダ候補チップ**:
   - 360×640 および 320×568 タッチビューポート（コンパクト／標準 44px 双方）で、設定 → 表示・執筆タブからモバイル操作バー配置を **上部** ↔ **下部（右手）** ↔ **下部（左手）** と切り替える。
   - 確認項目: エディタ編集中に配置を切り替えても CodeMirror の Undo 履歴が維持され、横溢れゼロ（`scrollWidth <= innerWidth + 1`）かつコンパクト密度で設定モーダル外枠に不要な二重パディングが生じないこと。
   - サイドバー **複数選択** → 文書選択 → **フォルダ移動** を開き、`<datalist>` 要素が DOM に 0 件であり、既存フォルダが `.tt-suggestion-chip` 候補チップとして表示・タップ選択できることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Action,Macro,State,State/Helpers,Update/{Core,Display,Documents,Editor,Nav},View,View/{Chrome,Common,Editor,List,Modals,Modals/Tools,PublicShare,Settings}}.hs`、`src/client/web/{bridge/{mobile-viewport,ui-bridge},styles/components/{buttons,editor,header,inspector,modals,sidebar},styles/layout,styles/print}.{js,css}`、`e2e/helpers/live.mjs`、`e2e/tests/51-m78-unified-settings-inspector-toolbar.spec.mjs` の変更時。

---

### MT-108: 正規化キーイベント・Escape 6 段優先順位・メニューフォーカス復帰・3-way マージショートカット（M79 Phase 2 / RF-WEB-03）

**確認したいこと**: （1）JS ショートカット／キーハンドラが DOM スクレイピングや擬似 `.click()` を行わず、Haskell 側から差分同期される `UiKeyContext`（`CmdSyncKeyContext`）と正規化イベント（`EvtEscapePressed` / `EvtMergeShortcut`）のみで動作すること、（2）Escape 押下時に 6 段優先順位（1: フォーカス中トースト → 2: 確認ダイアログ／通常モーダル［処理中ブロッキングモーダル時は下位へ素通り禁止］ → 3: ポップオーバー／オーバーフローメニュー閉鎖＋トリガーボタンへのフォーカス復帰 → 4: 編集／プレビュー検索パネル閉鎖［プレビュー専用モードでは隠しエディタへフォーカスせず、狭幅一覧ペインではトーストを阻害しない］ → 5: 非フォーカストースト → 6: Zen モード解除）が一貫して機能すること、ならびに（3）3-way 競合マージモーダルのキーボードショートカット（`n`/`p`/`Alt+ArrowDown`/`Alt+ArrowUp` で競合間移動、`1`〜`5`/`e` で解決選択、テキストエリア編集中・プレビュータブ・確認ダイアログ・保存中は抑止）がすべて Haskell MVU 経由で動作すること。

**手順**:
1. **Escape 6 段優先順位とメニューフォーカス復帰**:
   - ログイン後に文書を開き、ステータスバーの執筆統計ポップオーバーを開いて `Escape` を押下する。
   - 確認項目: ポップオーバーが閉じ、キーボードフォーカスが執筆統計トリガーボタン（`.tt-stats-trigger-btn`）へ戻ること。
   - 同様に、ツールバー **その他 (`…`)** メニュー・モバイルヘッダメニュー（`#tt-header-menu-trigger`）・文書行メニュー（`#tt-doc-row-menu-trigger-<docId>`）を開いて `Escape` を押下し、各トリガーボタンへフォーカスが戻ること。
   - Zen モード中に検索パネルを開き `Escape` を 1 回押下する。
   - 確認項目: 検索パネルのみが閉じ Zen モードが維持され、続けてもう 1 回 `Escape` を押下して初めて Zen モードが解除されること。
   - プレビュー専用モードで `Ctrl+F` → 検索パネルを開き `Escape` で閉じた際、非表示の CodeMirror へフォーカスが飛ばず、また `Ctrl+F` の初期語がプレビュー選択語から正しく補完されること。
   - 確認ダイアログ表示中に背後にモーダルやトーストがあっても、トースト内フォーカス時はトースト優先、非フォーカス時は確認ダイアログが優先閉鎖されること。また処理中（保存中／共有送信中／エクスポート中）のモーダルで `Escape` を押下しても背後のトーストや Zen モードへ素通りしないこと。
2. **3-way マージモーダルのショートカット動作と抑止**:
   - 競合を発生させて 3-way マージモーダル（解決タブ）を開き、`n` / `p` / `Alt+ArrowDown` / `Alt+ArrowUp` で競合ブロック間を移動し、`1`（ローカルを採用）・`2`（サーバを採用）・`3`（両方: ローカル先）・`4`（両方: サーバ先）・`5`（共通祖先を採用）・`e`（自由編集）で解決状態が切り替わることを確認する。
   - 自由編集テキストエリアへフォーカスした状態で `1` や `n` を入力してもショートカットが誤発火せず通常入力できること、および **プレビュー** タブ切替時にショートカットが抑止されることを確認する。

**再実施が必要になる変更**: `src/client/src-core/TamaTsuzura/Client/{Action,App,EditorBridge,State,State/Helpers,Update/Core,Update/Editor,View/Chrome,View/List}.hs`、`src/client/web/{editor-entry.js,shortcut-keymap.js,bridge/ui-bridge.js,bridge/mobile-viewport.js,editor/{shortcuts,commands}.js,editor/editor-modules.test.mjs}` の変更時。

---

### MT-109: API 名前空間刷新（`/api/me/*`・`POST /api/me/delete`・`PUT /api/documents/{id}/share`・`POST /api/tags/delete`・`GET /api/templates/{id}`・反復 `?tag=`・`Idempotency-Key` 201/200）と過渡期エイリアス互換（M80 Phase 1 / RF-API-05）

**確認したいこと**: （1）ブラウザクライアント（Wasm / `boot-prefetch.js`）が認証・セッション系（`POST /api/auth/register`・`login`・`logout`・`/api/auth/sessions*`）を除き、自アカウント・設定系の全操作を正規名前空間 `/api/me/*`（`GET /api/me`・`PUT /api/me/profile`・`PUT /api/me/password`・`POST /api/me/delete`・`GET /api/me/storage-usage`・`PUT /api/me/trash-retention`・`GET/PUT /api/me/preferences`・`GET/PUT /api/me/cursors`）へ送出すること、（2）`PUT /api/me/trash-retention` が専用応答 `TrashRetentionResponse`（`{"trash_retention_days": Int|null, "purged_count": Int}`）を返し、共有作成・更新が `PUT /api/documents/{id}/share`、タグ削除が `POST /api/tags/delete`（JSON ボディ `{"tag": "..."}`）、単一テンプレート取得が `GET /api/templates/{id}`（200＋弱 `ETag`／`If-None-Match` 304／所有者分離・未知 ID 404）、複数タグ絞り込みが反復クエリ `?tag=a&tag=b`（カンマ含むタグ安全）、`POST /api/documents`＋`Idempotency-Key` が初回 `201 Created`・リプレイ `200 OK`、かつ `TagListResponse` / `FolderListResponse` が冗長な `tags` / `folders` 配列を出力せず `tag_counts` / `folder_counts` に統一されていること、ならびに（3）1 リリース過渡期エイリアス（`GET /api/auth/me`・`PUT /api/auth/profile`・`PUT /api/auth/password`・`DELETE /api/auth/account`・`GET /api/auth/storage-usage`・`PUT /api/auth/trash-retention`［旧 `StorageUsageResponse` 維持］・`GET/PUT /api/auth/preferences`・`GET/PUT /api/auth/preferences/cursors`・`POST /api/documents/{id}/share`・`DELETE /api/tags?tag=...`・`DELETE /api/tags/{tag}`・`?tags=a,b`）が透過互換として引き続き応答すること。

**手順**:
1. **ブラウザ DevTools での正規 `/api/me/*`・`PUT .../share`・`POST /api/tags/delete`・反復 `?tag=` 確認**:
   - ログイン後に DevTools の Network タブ（Fetch/XHR）を開き、リロード・設定モーダル（アカウント・同期タブでのプロフィール更新／ゴミ箱保持期限変更／手動同期）・文書公開共有・タグ管理でのタグ削除・複数タグ絞り込み（カンマ含むタグ `a,b` を作成して選択）を順に実行する。
   - 確認項目:
     - 起動時の認証確認が `GET /api/me` へ発行され、プロフィール更新は `PUT /api/me/profile`、保持期限更新は `PUT /api/me/trash-retention`（応答が `trash_retention_days` と `purged_count` の 2 キーのみ）、設定同期は `GET/PUT /api/me/preferences`、カーソル同期は `GET/PUT /api/me/cursors` へ送出されること。
     - 公開共有の作成・更新が `PUT /api/documents/<id>/share`、タグ削除が `POST /api/tags/delete`（ボディ `{"tag":"..."}`）、複数タグ絞り込みが `?tag=...&tag=...` の反復クエリで発行され、カンマ含むタグが分割されずに正しく一致すること。
     - `GET /api/tags` / `GET /api/folders`（および `GET /api/workspace/bootstrap` 内包部）の JSON に旧冗長キー `tags` / `folders` が含まれず、`tag_counts` / `folder_counts` から UI のタグ・フォルダ一覧および件数バッジが正常描画されること。
2. **単一テンプレート取得（`GET /api/templates/{id}`）・`Idempotency-Key` 201/200・自己退会（`POST /api/me/delete`）**:
   - 使い捨てテストアカウントまたは実稼働サーバに対して `scripts/test-live-api.sh <BASE_URL>` を実行する。
   - 確認項目:
     - `POST /api/documents`＋同一 `Idempotency-Key` が初回 `201`・リプレイ `200` を返し文書が重複しないこと。
     - `GET /api/templates/{id}` が `200`＋弱 `ETag`（`Cache-Control: no-store`・`X-TamaTsuzura-User-Id` 付）、同一 `If-None-Match` で `304 Not Modified`（空ボディ）、未知 ID および他ユーザー所有 ID で `404`、未認証で `401` を返すこと。
     - `POST /api/me/delete` が誤パスワードで `401`、正パスワードで `204` を返し、以降の `GET /api/me` と再ログインが `401` となること。
3. **1 リリース過渡期エイリアスの透過互換確認**:
   - 上記 `scripts/test-live-api.sh <BASE_URL>` の `M80 Phase 1 transitional legacy route aliases` ステップがパスすることを確認する（または `curl` でセッション Cookie＋`X-CSRF-Token` 付きで直接確認する）。
   - 確認項目: `GET /api/auth/me`（200）・`GET /api/auth/preferences`（200）・`PUT /api/auth/trash-retention`（200、`active_documents` / `total_bytes` を含む旧 `StorageUsageResponse` 形式を維持）・`POST /api/documents/{id}/share`（200）・`GET /api/documents?tags=...`（200）・`DELETE /api/tags?tag=...`（200）がいずれも透過的に成功すること。
4. **Playwright E2E による回帰確認**:
   - 実稼働またはローカル Warp サーバに対し `scripts/test-live-e2e.sh <BASE_URL>`（特に関連する `22`, `32`, `38`, `47`, `48`, `50`, `51` を含む全スイート）を実行し、全件パス・コンソールエラー／ページエラーゼロであることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Auth,Api/{Documents,Organize,Raw}}.hs`、`src/server/src/TamaTsuzura/Server/{Api,Api/Params,App,Handler/{Account,Auth,Document,Organize,Preferences,Share,Template},Middleware/{AuthContext,BodyLimit},Storage/{Document,Organize,Templates,Trash}}.hs`、`src/client/src-core/TamaTsuzura/Client/{Api,Action/SubActions,FolderTree,Update/Auth}.hs`、`src/client/web/bridge/boot-prefetch.js`、`docs/api/openapi.yaml`、`scripts/test-live-api.py`、`e2e/{helpers/live.mjs,tests/{22,32,38,47,48,50,51}-*.spec.mjs}` の変更時。

---

### MT-110: カーソルページネーション（文書一覧・リビジョン履歴・一括バックアップ／ZIP）・バックリンク件数仕様統一（`returned_count`/`truncated`・`200+` 表示）・カーソル検証（M80 Phase 2 / RF-API-06）

**確認したいこと**: （1）`GET /api/documents` および `GET /api/documents/{id}/revisions` が不透明キーセットカーソル `next_cursor`（最終ページでは省略）を返し、ブラウザの文書一覧（全 8 種のソート順＋ピン留め先頭優先）・リビジョン履歴・一括 JSON バックアップ／ZIP エクスポートの追加読込がすべて `cursor` ベースで重複・欠落なく完走すること（ページ送り途中で別タブや API から文書を新規作成／削除しても既読行の重複や未読行のスキップが発生せず、最終ページ到達時に **さらに読み込む** ボタンが消えること）、（2）`GET /api/documents/{id}/backlinks` の応答が旧 `total` キーを廃止して `returned_count` / `truncated` に統一され、通常時（200 件以下）は件数のみ、200 件超過による切り詰め時（`truncated: true`）は文書インスペクタの **整理・リンク** タブ内バックリンク件数バッジ（`.tt-backlinks-count`）に `200+` と表示されること（オフラインキャッシュ算出時も同様）、ならびに（3）`cursor` と `offset` の同時指定・不正形式・種別不一致・ソート順不一致・対象文書不一致がいずれも HTTP `400`（`field: "cursor"`）で拒否され、後方互換の `offset` ページネーションも引き続き動作すること。

**手順**:
1. **文書一覧のカーソルページネーション・全ソート順・ページ送り途中の追加／削除ドリフト耐性**:
   - 55 件以上の文書を作成したユーザーでログインし、DevTools の Network タブ（Fetch/XHR）を開いてヘッダの **再読込** を押す。
   - 確認項目: 初回 `GET /api/documents`（または `/api/workspace/bootstrap` 内包部）の JSON に `total`（55 以上）と非空の `next_cursor` が含まれ、一覧下部に `50 / <総件数>件` と **さらに読み込む** ボタン（`.tt-list-pagination`）が表示されること。
   - 2 ページ目を開く前に別タブまたは API から先頭側へ新規文書を 1 件作成（あるいは 1 ページ目の文書を 1 件削除）した上で、元のタブで **さらに読み込む** を押す。
   - 確認項目: 発行されたリクエストが `offset=` ではなく `?cursor=<next_cursor>` を含み、既読文書の重複表示や未読文書のスキップを起こさずに残りが追記され、最終ページ（応答 JSON に `next_cursor` キーなし）へ到達すると `.tt-list-pagination`（**さらに読み込む** ボタン）が消えること。
   - 検索行右端の **絞込 ▸** から並び順セレクトを全ソート順（**更新が新しい順**・**更新が古い順**・**作成が新しい順**・**作成が古い順**・**タイトル昇順**・**タイトル降順**、さらにゴミ箱タブで **削除が新しい順**・**削除が古い順**）かつピン留め文書混在状態で切り替え、いずれも **さらに読み込む** で最終ページまで重複なく取得できること。
2. **リビジョン履歴のカーソルページネーション**:
   - 同一文書で 1 ページ表示上限を超えるリビジョン（例: 51 版以上。既定ページサイズ 50 件超過）が存在する状態でリビジョン履歴パネルを開く。
   - 確認項目: 履歴一覧下部の **さらに読み込む** を押下した際、Network タブに `GET /api/documents/<id>/revisions?...&cursor=<next_cursor>` が発行され、重複や番号飛びなく旧版が追記され、最終ページ（`next_cursor` 省略）で **さらに読み込む** ボタンが非表示になること。**名前付きのみ** トグルやキーワード検索を併用した状態でも同様に動作すること。
3. **一括 JSON バックアップ／ZIP エクスポートのカーソル全件走査**:
   - 101 件以上（一括取得の 1 ページあたり `limit=100` を超える件数）の文書がある状態で、ツールバーの **バックアップ・取込** モーダルを開き **JSON バックアップをダウンロード** および **ZIP を出力** をそれぞれ実行する。
   - 確認項目: Network タブで 2 ページ目以降の `GET /api/documents` が `?cursor=...` を用いて最終ページまで走査され、出力された JSON / ZIP に重複・欠落なく対象文書がすべて含まれること。
4. **バックリンク応答（`returned_count` / `truncated`）と上限超過時 `200+` UI 表示**:
   - 文書 A へリンクする文書を 2 件作成し、文書 A を開いて文書インスペクタの **整理・リンク** タブを開く。
   - 確認項目: Network タブの `GET /api/documents/<AのID>/backlinks` 応答 JSON が `{"backlinks": [...], "returned_count": 2, "truncated": false}` であり旧 `total` キーを含まないこと、およびバックリンク件数バッジ（`.tt-backlinks-count`）に `2` と表示され切り詰め注記（`.tt-backlinks-truncated`）が表示されないこと。
   - （上限切り詰め確認）API スクリプト等で文書 A へ `[[<文書Aタイトル>]]` でリンクする文書を 201 件作成（またはオフラインキャッシュに 201 件保持）し、文書 A のバックリンクを再読込する。
   - 確認項目: API 応答が `returned_count: 200`・`truncated: true` となり、`.tt-backlinks-count` に `200+`、あわせて `.tt-backlinks-truncated` に「上限（200件）を超えるバックリンクがあるため、最新200件のみ表示しています。」が表示されること。さらに DevTools で Offline に切り替えてバックリンクの **再読込** を押した場合も、`オフラインキャッシュ` バッジと併せて `200+` と切り詰め注記が表示されること。
5. **Live API 自動テストおよび Playwright E2E による契約・異常系検証**:
   - 使い捨てテスト環境または実稼働サーバに対し `scripts/test-live-api.sh <BASE_URL>`（`--skip-pagination` を付けずに実行）および `scripts/test-live-e2e.sh <BASE_URL>`（特に関連する `04`, `30`, `43`, `44` を含む全スイート）を実行する。
   - 確認項目:
     - 文書一覧（既定 `updated_desc` および `sort=title_asc`）の `limit=20` カーソル全ページ走査（55 件・重複 0 件・最終ページ `next_cursor` 省略）と後方互換 `offset=50` がパスすること。
     - リビジョン一覧（r4〜r1）の `limit=2` カーソル 2 ページ走査（`[4, 3]` → `[2, 1]`、最終ページ `next_cursor` 省略）がパスすること。
     - `cursor`＋`offset=0` 同時指定、ソート順不一致カーソル（`updated_desc` カーソルを `sort=title_asc` へ指定）、不正文字列（`cursor=invalid!!!`）、種別不一致（文書カーソルを `/revisions` へ指定）、および他文書 ID のリビジョンカーソルがいずれも HTTP `400`（`field: "cursor"`）を返すこと。
     - バックリンク応答が `returned_count` / `truncated: false`（`total` 不在）を満たし、Playwright E2E がコンソールエラー／ページエラーゼロでパスすること。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Api,Api/Documents,Api/Query,DocLink,Revision,Validation}.hs`、`src/server/src/TamaTsuzura/Server/{Api/Params,Handler/Revision,Storage,Storage/Backlink,Storage/Cursor,Storage/DocumentQuery,Storage/Revision}.hs`、`src/client/src-core/TamaTsuzura/Client/{Action/CoreActions,Api,App,I18n/Editor,Logic/Documents,Logic/Revisions,OfflineSync/Query,State,State/DocHelpers,Update/BackupExport,Update/Core/Monad,Update/Core/WorkspaceSync,Update/Documents,Update/OfflineSync,Update/Revisions,View/Diff,View/Editor,View/List}.hs`、`src/client/web/styles/components/inspector.css`、`docs/api/openapi.yaml`、`scripts/test-live-api.py`、`e2e/tests/{04-pwa-offline-merge-multitab-account,30-m52-backup-restore-and-zip-export,43-m67-markdown-novel-stats-backlinks,44-m68-revisions-drafts-merge}.spec.mjs` の変更時。

---

### MT-111: 直接 `Response` Wasm ストリーミング・Page Lifecycle 統合・実機パフォーマンス／メモリ／破棄診断（M83 Phase 1）

**目的**: （1）`src/client/web/index.js` が合成 `Response` ラッパや `response.clone()` を介さず実 `Response` を `WebAssembly.instantiateStreaming` へ直接渡して起動できること、（2）設定モーダル「アプリ情報」タブ内の折りたたみ式 **パフォーマンス・メモリ診断**（`.tt-version-details`）で Wasm 読込経路・起動区間 ms・Wasm リニアメモリ・JS ヒープ参考値・ページ破棄復帰回数・PWA スタンドアロン・永続ストレージ状態を確認およびクリップボードコピーできること、（3）Android Chrome（PWA スタンドアロン）でのバックグラウンド破棄復帰（`document.wasDiscarded`）時に破棄復帰状態とセッション内回数が記録されることを確認する。

**手順**:
1. **直接 `Response` ストリーミングと診断 UI の表示・コピー（PC Chrome / Android Chrome）**:
   - アプリを起動して任意の文書を開いた後、ヘッダの **設定** → **アプリ情報** タブを開く（未ログイン画面からはフッターの **バージョン情報** リンクから開いた場合も同様に確認する。未ログイン時はエディタ未マウントのため「初回編集可能到達」は `—` 表示となる）。
   - 下部の折りたたみセクション **パフォーマンス・メモリ診断** をクリック／タップして展開する。
   - 確認項目:
     - 「Wasm 読込経路」が **直接 Response ストリーミング**（英語 UI では `Direct Response streaming`）になっていること。
     - 「Wasm インスタンス化」「エディタ JS 読込」「WASI 初期化」「アプリ開始 (hs_start)」「初回編集可能到達」に数値（`ms`）が表示されること。
     - 「Wasm リニアメモリ」に `MiB` 単位の現在値が表示され、Chromium 系では「JS ヒープ（参考値）」も `used / total` 形式で表示されること（Firefox / Safari では `—` として破綻なく表示されること）。
     - **診断情報をコピー** ボタンを押下し、「診断情報をクリップボードへコピーしました。」が表示され、貼り付け先へ `TamaTsuzura Diagnostics` 形式の複数行レポートが出力されること。
     - **再取得** ボタンを押下して数値が更新され、エラーやレイアウト崩れ（360px 狭幅・ライト／ダーク含む）がないこと。
2. **Android Chrome（PWA スタンドアロン）での破棄復帰カウント確認**:
   - Android 実機のホーム画面 PWA（または Chrome DevTools `chrome://discards` で対象タブを `Urgent Discard` してから再アクティブ化）でメモリ破棄復帰を発生させる。
   - 復帰後に **設定** → **アプリ情報** → **パフォーマンス・メモリ診断** を開く。
   - 確認項目: 「起動モード」が PWA 時は **PWA スタンドアロン** になり、「メモリ破棄からの復帰」が **はい（セッション内 1 回）**（同一セッションで再度破棄復帰すると 2 回へ増加）と表示されること。

**再実施が必要になる変更**: `src/client/web/{index,browser-bridge,editor-entry}.js`、`src/client/web/bridge/{lifecycle,browser-env,offline-store,diagnostics}.js`、`src/client/web/styles/components/modals.css`、`src/client/src-core/TamaTsuzura/Client/{Ffi,State,State/UiHelpers,Action/SubActions,Action/Classify,Update/Display,Update/Core/Monad,Update/Core/WorkspaceSync,View/Settings,I18n/Settings,OfflineSync,OfflineSync/BrowserEnv,OfflineSync/Store}.hs` の変更時。

---

### MT-112: Wasm 並列単一トランザクション IDB 先読・`BOOT1` 生本文分離エンベロープ・起動デバイススナップショット統合（M83 Phase 2）

**目的**: （1）個別文書 URL（`/documents/<id>`）または PWA スタンドアロン `/`（前回閲覧文書・オフライン新規 `local-*` 含む）の起動時に Wasm コンパイル／インスタンス化と並列に IndexedDB 単一トランザクション先読（`bootIdbPrefetch`）が走り、設定 → アプリ情報 → **パフォーマンス・メモリ診断** に「並列 IDB 先読」の計測値（`ms`）が表示されること、（2）日本語・絵文字（サロゲートペア）・引用符・改行を含む長文文書＋未保存ドラフト＋未同期保存キューが `BOOT1` エンベロープ経由で文字化け・欠損なく復元されること、（3）スリム化された起動時読込で先送りされたテンプレートキャッシュおよび最近開いた文書履歴がアイドル後またはモーダル／クイックスイッチャー即時開放時に欠落なく表示されること、（4）401 失効・別ユーザー切替・ローカル書込時に先読キャッシュが残留せず破棄されることを確認する。

**手順**:
1. **並列 IDB 先読と診断計測値・長文マルチバイト復元確認**:
   - ログイン後、日本語・絵文字（`🎉✨`）・引用符・改行を含む文書を作成して保存し、続けて未保存編集（ドラフト生成）を加えた状態でその文書 URL（`/documents/<docId>`）を再読み込みする（PWA スタンドアロン環境ではホーム画面から `/` を再起動しても確認する）。
   - 確認項目:
     - 対象文書および未保存ドラフトが文字化け・途切れなく即座に表示されること。
     - ヘッダの **設定** → **アプリ情報** → **パフォーマンス・メモリ診断** を展開し、「並列 IDB 先読」に数値（`ms`）が表示され、**診断情報をコピー** の出力に `boot.bootIdbPrefetchMs:` 行が含まれること。
2. **遅延テンプレート・最近開いた文書のオンデマンド／アイドル補完**:
   - テンプレートを 1 件以上作成し、複数文書を開いて履歴を作った状態で、DevTools を Offline にして対象文書 URL を再読み込みする。
   - 再読み込み直後（1.5 秒以内）にテンプレートモーダルおよびクイックスイッチャーを開き、オフラインでもテンプレート一覧および最近開いた文書履歴が表示されることを確認する。
3. **オフライン `local-*` PWA 復元と 401／別ユーザー切替時のフェイルクローズ**:
   - PWA スタンドアロンかつオフライン状態で新規文書（`local-*`）を作成・編集した直後に PWA を再起動し、該当ローカル文書がそのまま復元されることを確認する。
   - オンライン復帰後、別ブラウザ／別タブでログアウトまたは別ユーザーへ切り替えた状態で元の `/documents/<docId>` を再読み込みし、前ユーザーの先読データが表示されずログイン画面またはルートへ安全に遷移することを確認する。

**再実施が必要になる変更**: `src/client/web/{index,browser-bridge}.js`、`src/client/web/bridge/{boot-idb-prefetch,pwa-restore,idb-repo,offline-store,draft-storage,diagnostics}.js`、`src/client/src-core/TamaTsuzura/Client/{Ffi,State,App,Action/{CoreActions,Classify},I18n/Settings,View/Settings,OfflineSync,OfflineSync/{BrowserEnv,Store,SyncModel},Update/{Auth,Nav,Swr,Templates,Editor,Core/WorkspaceSync}}.hs` の変更時。

---

### MT-113: `editor-bridge.js` 軽量化・マクロ遅延チャンク（オフライン含む）・SW Static Routing API・レジューム起動演出（M83 Phase 3）

**目的**: （1）`@lezer/markdown` 直接構成へ刷新された `editor-bridge.<hash>.js` 上で GFM 構文・フェンスコードブロックハイライト・`Enter`/`Backspace` リスト継続・URL 貼り付けリンク化・ルビ／傍点ハイライトが無回帰に動作すること、（2）初期起動では `macro-runner.<hash>.js` を読み込まず、オフライン状態を含め初回マクロ録画／再生時にオンデマンド読込・録画・再生・単一 Undo が正常動作すること、（3）Chromium 123+（Apache `.htaccess` または Warp の `Content-Encoding: br` + `Vary: Accept-Encoding` 環境）で Service Worker Static Routing API が `/api/*` を `network` バイパスしハッシュ付き静的アセットを HTTP キャッシュ無効・オフライン下でも `cache` ソースから欠損なく配信すること、および開いているタブが存在する間は自動 `skipWaiting()` せずクライアント 0 件時のみ自動適用されること、（4）`document.wasDiscarded` または PWA スタンドアロン復元時の起動画面が穏やかな再開スケルトンと 280 ms 遅延進捗表示となり、通常ブラウザタブの初回起動へ干渉しないことを確認する。

**手順**:
1. **スリム Markdown エディタと遅延マクロチャンク（オフライン動作含む）**:
   - 本番ビルド済みクライアント（`WASM_OPT=1 scripts/build-wasm.sh`）を配信し、DevTools の Network タブを開いて文書画面を再読み込みする。
   - 確認項目: 初期ロードの一覧に `editor-bridge.<hash>.js` は含まれるが `macro-runner.<hash>.js` は含まれないこと。エディタで箇条書き `- item`＋`Enter`（次行 `- ` 継続）・`Backspace`（リスト記号解除）・フェンスコードブロック（```` ```js ````）のハイライト・選択語への URL ペーストリンク化・ルビ `｜漢字《かんじ》` ハイライトがいずれも正常に動作すること。
   - 続けて DevTools で **Offline** に切り替え、キーボードマクロ録画（`Ctrl+Alt+Shift+R` / `⌘⌥⇧R` またはツールバー `…` → **マクロ録画開始**）→ 簡単な文字入力 → 録画停止 → 再生（`Ctrl+Alt+X` / `⌘⌥X`）を実行する。
   - 確認項目: オフラインでも Service Worker キャッシュから `macro-runner.<hash>.js` が遅延読込され、録画・再生・`Ctrl+Z` 単一 Undo がエラーなく完了すること。
2. **SW Static Routing API（`Vary: Accept-Encoding` オフライン耐性）と 0 クライアント限定 `skipWaiting()`**:
   - Chromium 系ブラウザの DevTools → Network タブで **Disable cache** にチェックを入れ、さらに **Offline** へ切り替えて文書 URL を再読み込みする（事前に 1 度オンラインで SW を `activated` 状態にしておくこと）。
   - 確認項目: ハッシュ付き静的アセット（`styles.*.css` / `index.*.js` / `editor-bridge.*.js` / `tamatsuzura-client.*.wasm` 等）がいずれも HTTP `200`（ServiceWorker Static Routing `cache` 経路）で成功し、`Vary: Accept-Encoding` に起因するキャッシュミスや起動失敗が発生しないこと。オンライン復帰後の `/api/me` 等は SW 起動を介さず `network` 経路へバイパスされること。
   - 新しいビルドを配置した際、別タブが開いている間は即座に強制リロードされず更新バナーが待機し、全タブを閉じた状態（クライアント 0 件）でのバックグラウンド更新または再起動時は待機 SW が自動で有効化されること。
3. **レジューム起動演出（`P-BOOT-06`）**:
   - Android 実機のホーム画面 PWA（または Chrome DevTools `chrome://discards` で対象タブを `Urgent Discard` した直後の復帰、必要に応じ DevTools の CPU 4x / Slow 4G スロットリング併用）で再起動時の初期画面を目視確認する。
   - 確認項目: 「前回の編集画面を復元しています...」（英語 UI では `Restoring your last document...`）と落ち着いたスケルトンプレースホルダが表示され、280 ms 以内に完了する場合は進捗バーがちらつかず、280 ms を超過した場合のみ進捗バーがフェード表示されること。また通常ブラウザタブの初回起動（`wasDiscarded === false`）では従来の標準起動画面が表示されること。

**再実施が必要になる変更**: `src/client/web/{package.json,text-utils.js,macro-engine.js,editor-entry.js,build-assets.mjs,sw.js,messages.js,index.js}`、`src/client/web/editor/{extensions,macro-runner}.js`、`src/client/web/styles/base.css`、`scripts/build-wasm.sh` の変更時。

---

### MT-114: Wasm バイナリ削減・GHC Wasm RTS チューニング・モバイルキャッシュ上限・遅延言語パーサ・`hidden`/`freeze` メモリ解放（M84 Phase 1〜3）

**目的**: （1）`ghc_wasm_jsffi` 除去・最適化フラグ・`WorkspaceState` 11 サブレコード分割および GHC 9.12 Wasm reactor RTS 構成（`-F1.3 -A512k -I0`）適用後も全主要機能が無回帰に動作し、リニアメモリ高水位線が大幅に低減されていること、（2）モバイル幅（または粗ポインタ）でコードブロック構文ハイライトが遅延生成され Undo 履歴が有界（40 ステップ）かつ `cachedDocLru` 上限 2 件・`EtagCache` 8 件／1 MiB で動作し、デスクトップ幅へ戻すと上限が復元されること、（3）`visibilitychange: hidden` および `freeze` 発火時に編集中ドラフト・未同期保存キュー・保存処理対象・ZIP 復元中計画を一切破壊せず派生キャッシュが解放され、タブ復帰（`visible`）時にプレビュー／アウトラインが必要に応じて再構築されることを確認する。

**手順**:
1. **Wasm バイナリ・GHC Wasm RTS 実行確認**:
   - `WASM_OPT=1 scripts/build-wasm.sh` を実行し、ログで `Stripped ghc_wasm_jsffi custom section` および `tamatsuzura-client.*.wasm` が約 `12.7 MiB`（raw）・`2.7 MiB`（Brotli q11）前後であることを確認する。
   - 本番ビルド済みアプリをモバイルエミュレーション（`390×844`）で開き、228 KiB 程度の Markdown 文書を読み込んだ状態で **設定 → アプリ情報 → パフォーマンス・メモリ診断** を確認する。
   - 確認項目: Wasm リニアメモリが約 `11 MiB` 前後（4.5 KiB 文書では約 `9 MiB`、1.11 MiB 文書では約 `15 MiB`）で安定し、コンソールに RTS 関連エラーや `pageerror` が一切発生しないこと。
2. **遅延言語パーサとモバイル有界 Undo 履歴**:
   - コードブロックを含まない文書を開いて通常入力を行い、続けて ```` ```js ```` や ```` ```rust ```` のコードブロックを追加して構文ハイライトが正常に適用されることを確認する。
   - モバイル幅（`390×844` または Android 実機）で 45 回以上の独立した文字編集を行い、`Undo` を連続実行する。
   - 確認項目: 構文ハイライトが初回表示時にオンデマンドで正常動作すること。モバイル時の Undo 履歴が有界（40 ステップ前後以上保持され、無制限肥大化しない）であり、デスクトップ幅（`>= 900px` 非粗ポインタ）では通常履歴（100 ステップ）が利用可能なこと。
3. **バックグラウンド退避（`hidden` / `freeze`）と復帰（`visible`）のデータ保全**:
   - 編集中の Markdown 文書に未保存文字を入力した状態（プレビュー表示または分割表示＋インスペクタ「アウトライン」を開いた状態）で、別アプリまたは別タブへ切り替えて `visibilitychange: hidden` を発生させる（Android 実機、または Chrome DevTools Console から `document.dispatchEvent(new Event("freeze"))` を発火させる）。
   - 数秒後にタブへ戻る。
   - 確認項目: 入力中の未保存ドラフト本文・ダーティ表示が欠落せずそのまま残り、プレビュー表示・アウトラインが復帰後に正しく再描画されること。また、編集モード（`ModeEdit`・インスペクタ閉）の状態で復帰した場合に不要なプレビュー解析が走らず快適に入力を継続できること。
   - （可能であれば）バックアップ／ZIP 復元ループ実行中に別タブへ切り替えて戻った際も、復元進捗および衝突処理計画が崩れずに完了すること。

**再実施が必要になる変更**: `cabal.project.wasm`、`scripts/build-wasm.sh`、`src/client/cbits/wasm_rts_opts.c`、`src/client/tamatsuzura-client.cabal`、`src/client/src-core/TamaTsuzura/Client/{Api,App,State}.hs`、`src/client/src-core/TamaTsuzura/Client/State/{DocHelpers,Primitives,SessionReset,ViewCacheSync}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Display,Swr}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/Core/Monad.hs`、`src/client/web/{code-languages,editor-entry,editor-extensions}.js`、`src/client/web/editor/extensions.js` の変更時。

---

### MT-115: 離脱保護（`freeze` 10→20→30 フラッシュ・入力要素同期回収・`EditContext` 変換途中退避）・60 秒短時間離脱クールダウン＆64 KiB `keepalive`・Doze 1 回リトライ／SWR 視覚表示／`ETag` 304 更新検知・永続ストレージ要求（M85 Phase 1）

**目的**: （1）Android Chrome / PWA でアプリ切替や `freeze` が発生した際、優先度 `10 → 20 → 30` で CodeMirror（`EditContext` / IME 変換途中の未確定かなを含む）・タイトル／フォルダ／タグ入力欄の未確定 DOM 値・カーソル位置が同期回収されて IndexedDB へ退避されること、（2）60 秒未満の短時間アプリ切替（コピペ往復等）では復帰時の冗長な `GET /api/me` や再同期リクエストが抑止され、離脱時の `PUT /api/me/cursors` は `keepalive: true` 優先・60 KiB 枠超過の大型 `PUT /api/me/preferences` は通常 `fetch` フォールバックでエラーなく送信されること、（3）Doze 復帰直後の一時通信揺らぎ（`navigator.onLine === true` 下のネットワークエラー）で不要なオフライン降格トースト往復が起きず、`ModeSwrPending` 中の保存予約表示（`確認中…` / `確認後に保存…`）および 60 秒以上離脱復帰時のクリーン文書 `If-None-Match` → `304 Not Modified`／最新版更新が機能すること、（4）認証済みアイドル時に `navigator.storage.persist()` が静かに試行され「アプリ情報」の「永続ストレージ」診断へ反映されることを確認する。

**手順**:
1. **`freeze` フラッシュ・IME 変換途中（`EditContext`）・タイトル／フォルダ／タグ入力要素の同期退避（`P-SYNC-01`）**:
   - Android 実機（Gboard 等）または Chrome DevTools で文書を開き、①エディタ本文で日本語かな変換を確定する前（下線付きの変換途中状態）、②タイトル入力欄（`.tt-title-input`）やインスペクタ「整理・リンク」のフォルダ／タグ入力欄に入力した直後に、別アプリへスワイプ切替（または DevTools Console で `document.dispatchEvent(new Event("freeze"))` を実行後、`chrome://discards` で対象タブを `Urgent Discard`）する。
   - タブまたは PWA を再度開く。
   - 確認項目: 変換途中だった本文かなおよびタイトル・フォルダ・タグの入力内容が欠損せず未保存ドラフトとして復元され、カーソル・スクロール位置も維持されること。またゴミ箱内の閲覧専用文書（`readonly`）ではドラフトが誤生成されないこと。
2. **60 秒未満の短時間離脱クールダウンと 60 秒超過後の `ETag` `304`／他端末更新検知（`P-SYNC-02`, `P-SYNC-03`）**:
   - DevTools の Network タブ（Fetch/XHR）を開き、クリーンな文書を開いた状態でカーソルを移動してから別タブへ切り替え、**10〜20 秒以内**に元のタブへ戻る。
   - 確認項目: 離脱時に `PUT /api/me/cursors` が送信される一方、60 秒未満の復帰時には `GET /api/me`・`GET /api/me/preferences`・`GET /api/documents/<id>` が一切発火しないこと。また多数のキーボードマクロを登録して設定ペイロードが 64 KiB を超える状態で設定変更直後にタブを切り替えても、`PUT /api/me/preferences` が `TypeError` で失敗せず通常 `fetch` で送信されること。
   - 続いて別タブへ切り替えて **60 秒以上**経過してから元のタブへ戻る。
   - 確認項目: 他端末更新がない場合は `GET /api/me` と併せて `GET /api/documents/<id>` に `If-None-Match` が付与され HTTP `304 Not Modified`（本文再転送なし）で完了すること。別ブラウザで同文書を更新・保存していた場合は `200 OK` で最新本文へ静かに更新されること（ローカル未保存変更がある場合は決して上書きされないこと）。
3. **SWR 先行表示中の視覚フィードバックと Doze 復帰耐性（`P-SYNC-03`）**:
   - DevTools Network を **Slow 4G** 等に絞った状態でキャッシュ済み文書 URL（`/documents/<id>`）を再読み込みし、`GET /api/me` 完了前の先行表示中にステータス領域と **保存** 操作を確認する。
   - 確認項目: セッション確認完了前はピルに `確認中…`（英語 UI では `Verifying...`）が表示され、先行表示中に 1 文字編集して `Ctrl+S` / **保存** を押すとボタンが `確認後に保存…`（`Saving after check...`）へ変化し、認証確認完了直後に自動で保存が実行されること。
4. **永続ストレージ静粛要求と診断表示（`P-SYNC-05`）**:
   - ログインして数秒アイドル待機した後（カスタムの許可要求ダイアログ等が一切出ないこと）、**設定 → アプリ情報 → パフォーマンス・メモリ診断** を開く。
   - 確認項目: 「永続ストレージ」欄にブラウザ判定結果（PWA インストール済み等で許可された場合は **保護済み (persisted)**、未許可時は **未永続**）が表示されること。

**再実施が必要になる変更**: `src/client/web/{browser-bridge,editor-entry}.js`、`src/client/web/bridge/{draft-storage,offline-store,keepalive-fetch,diagnostics}.js`、`src/client/web/styles/components/editor.css`、`src/client/src-core/TamaTsuzura/Client/{Api,App,Ffi,State}.hs`、`src/client/src-core/TamaTsuzura/Client/Action/{CoreActions,Classify}.hs`、`src/client/src-core/TamaTsuzura/Client/I18n/{Editor,StaticLabels}.hs`、`src/client/src-core/TamaTsuzura/Client/State/SessionReset.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Nav,PrefsSync}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/Core/{AuthGuard,Monad,WorkspaceSync}.hs`、`src/client/src-core/TamaTsuzura/Client/View/Editor.hs` の変更時。

---

### MT-116: 選択範囲・小数先頭表示行・プレビュースクロール（縦書き負 `scrollLeft` 含む）・コード折りたたみ・検索／置換パネル・インスペクタ・一覧フィルタ／スクロール復元と破棄復帰ハイライト＆「続きを入力」再開チップ（M85 Phase 2）

**目的**: （1）Android PWA / Chrome のバックグラウンドメモリ破棄（`chrome://discards` の `Urgent Discard`）またはページ再読み込み後に、文字列の選択範囲（`selectionAnchor`〜`cursorOffset`）・カーソル位置と独立した閲覧スクロール先頭行（`topVisibleLine`）・横書きおよび縦書き（`vertical-rl` の負 `scrollLeft`）プレビュースクロール位置が `DB_VERSION = 9` 後方互換のまま正確に復元されること、（2）Markdown 見出し／フェンスコードブロックの折りたたみ状態・検索／置換パネルのクエリ／オプション・インスペクタタブ・一覧画面のフィルタ／ソート／スクロール位置が `(appBasePath, ownerId)` 単位で復元され、ログアウト・401・別ユーザー切替・文書完全削除時に即時消去されること、（3）メモリ破棄からの復帰時（`document.wasDiscarded`）に復元カーソル行が穏やかにハイライト（`.tt-cm-resume-highlight`）され、破棄直前にエディタ本文へフォーカスしていた場合はモバイルでソフトキーボードを勝手に自動展開せずワンタップの「続きを入力」（英語 UI: `Continue typing`）チップ（`.tt-resume-typing-chip`）から即座に入力再開できることを確認する。

**手順**:
1. **選択範囲・閲覧先頭行・コード折りたたみ・検索／置換パネル・インスペクタ復元と破棄復帰 UX（`P-STATE-01`, `P-STATE-03`, `P-STATE-04`, `P-STATE-05`）**:
   - Android 実機 PWA（または Chrome DevTools モバイルエミュレーション＋タッチ有効）で見出しとフェンスコードブロックを複数含む長文 Markdown 文書を開く。
   - ①いずれかの見出しまたはコードブロックをガターから折りたたみ、②文書内検索・置換パネル（`Ctrl+H` またはツールバー検索）を開いて検索語・置換語・大文字小文字区別を入力し、③インスペクタ「整理・リンク」（または「アウトライン」）を開き、④本文中の語句を範囲選択したまま（かつ本文にフォーカスがある状態で）別タブの `chrome://discards` から当該タブを **Urgent Discard** して再アクティブ化する。
   - 確認項目:
     - 折りたたんでいた見出し／コードブロック、検索・置換パネルの開閉とクエリ／オプション、インスペクタタブ（「整理・リンク」ではバックリンク一覧含む）、および本文の選択範囲・スクロール位置がそのまま復元されること（ゴミ箱文書やプレビュー専用モードでは置換欄が自動抑止されること）。
     - 復元直後にソフトキーボードが勝手にポップアップして画面半分を覆うことがなく、復元カーソル行が約 1.6 秒間穏やかにハイライト（`prefers-reduced-motion: reduce` 時は点滅なしの静的強調）され、エディタ下部に **続きを入力**（`Continue typing`）チップが表示されること。
     - **続きを入力** チップを 1 回タップするとチップが消え、復元された選択範囲／カーソル位置のままソフトキーボードが開いて直ちに入力を再開できること。
   - また、カーソルを 1 行目に置いたまま本文だけを下部（例: 80 行目付近）までスクロールして閲覧中にリロード／破棄復帰した際、1 行目のカーソルへ強制ジャンプせず閲覧していた 80 行目付近の先頭表示行が維持されることを確認する。
2. **横書き・縦書き（`vertical-rl`）および長文 250 ブロック超プレビューのスクロール復元（`P-STATE-01`）**:
   - 300 ブロック超の長文 Markdown 文書を **プレビュー**（`ModePreview`）または **分割**（`ModeSplit`）モードで開き、「全文を表示」展開後の中盤〜終盤までスクロールしてリロード／破棄復帰する。続けて表示設定でプレビュー書字方向を **縦書き**（`vertical-rl`）へ切り替え、左方向（負の `scrollLeft`）へスクロールしてからリロード／破棄復帰する。
   - 確認項目: 横書き（`scrollTop`）・250 ブロック超の自動全文展開・縦書き（負の `scrollLeft`）のいずれでも元の閲覧位置付近へ復元されること。また `ModePreview` で再起動した後に `ModeEdit` へ切り替えた際も、エディタ側の保存済みスクロール位置が `0` に潰れず復元されること。
3. **一覧画面フィルタ／スクロール復元と M33 アカウント境界消去（`P-STATE-04`, `P-STATE-03`）**:
   - 文書一覧画面（`/`、PWA で前回文書自動復元が働く場合は一度「一覧へ戻る」を押した一覧状態）で検索語・タグ／フォルダ／ピン留め／並び順フィルタを設定し、一覧を途中までスクロールしてから `chrome://discards` で破棄復帰（またはリロード）する。
   - 確認項目: フィルタ条件・詳細フィルタ開閉状態・一覧スクロール位置がそのまま復元され、破棄復帰時に無関係な古い未保存下書きが勝手に自動オープンして一覧画面を奪わないこと。また `/documents/<docId>` を直接開いた際に、保存済みだった一覧フィルタ状態が初期化上書きされないこと。
   - ログアウト（または別ユーザーへの切替・文書の完全削除）を実行し、DevTools → Application → Session Storage の `tamatsuzura_session_ui_v1:*` から前ユーザー／削除文書の検索語やフィルタ状態が即座に消去されていることを確認する。

**再実施が必要になる変更**: `src/client/web/{browser-bridge,editor-entry}.js`、`src/client/web/bridge/{constants,db,idb-repo,layout-scroll,mobile-viewport,offline-store,session-ui-state,ui-bridge}.js`、`src/client/web/editor/{commands,extensions,scroll-cursor}.js`、`src/client/web/styles/components/editor.css`、`src/client/src-core/TamaTsuzura/Client/{Action/CoreActions,App,EditorBridge,I18n/Editor,OfflineSync,State}.hs`、`src/client/src-core/TamaTsuzura/Client/OfflineSync/{BrowserEnv,PrefsStorage,Settings,Store}.hs`、`src/client/src-core/TamaTsuzura/Client/State/{Helpers,SessionReset,SubStates,UiHelpers}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Core,Documents,Editor,Nav,OfflineSync,PrefsSync,Swr}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/Core/{AuthGuard,Monad,WorkspaceSync}.hs` の変更時。

### MT-117: Android PWA「戻る」ジェスチャ（`CloseWatcher`＋初回操作後履歴深さ 2）・分割画面ビューポート整合・`launch_handler` 再利用（M85 Phase 3: `P-STATE-06`, `P-STATE-07`, `P-PWA-01`）

**対象環境**: Android 実機（Chrome 126+・ホーム画面にインストール済みの TamaTsuzura PWA スタンドアロンモード）および iOS Safari 16.4+（無回帰確認）。

**確認手順**:
1. **`CloseWatcher` による UI 階層クローズと PWA `/` 復元後の「戻る」→ 一覧遷移（`P-STATE-06`・Android 実機検証ゲート）**:
   - Android PWA で文書を開いた状態で、**インスペクタ**（「アウトライン」等）→ **検索パネル** → **設定モーダル** の順に重ねて開く。
   - Android の画面端スワイプ「戻る」ジェスチャを 1 回ずつ実行し、**設定モーダル閉鎖 → 検索パネル閉鎖（ソフトキーボードが勝手に再ポップアップしないこと）→ インスペクタ閉鎖** の順に 1 段ずつ閉じ、PWA が即終了しないことを確認する。また、通常の **閉じる (`×`)** ボタンでモーダルを閉じた後に端スワイプ「戻る」を行っても二重閉鎖が起きないこと、および自動消去トースト（「保存しました」）表示中に端スワイプ「戻る」を行った場合はトーストに横取りされず画面遷移が働くことを確認する。
   - 文書を開いたまま PWA を一度タスク終了（または `chrome://discards` で破棄）し、ホーム画面アイコンから再起動して前回文書がダイレクト復元された直後に、画面を 1 回タップ（例: 本文タップまたは **続きを入力** チップタップで transient user activation を発生）してから Android の端スワイプ「戻る」を実行し、**PWA が終了せず文書一覧画面（`/`）へ戻る**ことを確認する（未保存変更がある場合は未保存確認ダイアログが開き、そのダイアログも「戻る」でキャンセル閉鎖できること）。
   - 対照確認として、通常ブラウザタブで `/` や `/documents/<docId>` を開いた場合には余分な履歴エントリが挿入されないことを確認する。
2. **Android 分割画面（マルチウィンドウ）移行・復帰時のビューポート／キーボード計測と極小縦幅レイアウト（`P-STATE-07`）**:
   - Android PWA で文書本文（CodeMirror）にフォーカスしてソフトキーボードを開いた状態から、Android の分割画面（マルチウィンドウ）モードへ移行して他アプリ（ブラウザ・辞書等）と上下 2 分割で並べる。
   - 確認項目:
     - 他アプリ側を操作中や分割バー調整後、ソフトキーボードが閉じている状態で `<html>` に `data-keyboard-open="true"` が誤残留せず、ツールバー／ヘッダが正常表示されること。
     - 分割画面のまま TamaTsuzura 側の本文をタップしてソフトキーボードを展開した際（縦幅 `< 360px` の極小領域）、`data-keyboard-open="true"` が正しく付与されて 1 行アクセサリバーへ集約され、CodeMirror 編集領域が `0px` に潰れたり画面外へ押し出されたりせずカーソル行を入力・スクロールできること。
     - 横画面アプリやバックグラウンドから復帰した直後に `--tt-viewport-height` が即座に再同期されること。また iOS Safari で本文フォーカス時のソフトキーボード展開・下部ドック追従（`data-vv-offset`）が従来通り崩れないこと。
3. **`launch_handler`（`focus-existing`）による生存中 PWA クライアント再利用と未保存変更保護（`P-PWA-01`）**:
   - Android PWA で文書 A を開き、未保存のテキストを入力した状態でホーム画面へ戻り（プロセス生存中）、**ホーム画面の TamaTsuzura アイコン**をタップして復帰する。フルリロードや一覧画面へのリセット・不要な未保存確認ダイアログが発生せず、文書 A の編集画面がそのまま前面復帰することを確認する。
   - 同じく文書 A に未保存変更がある状態で、外部アプリ（メモ・ブラウザ等）から同一オリジンの別文書 URL（`<origin><base>/documents/<docB>`）を開いて PWA へ遷移させた際、フルリロードせず既存の未保存確認ダイアログが表示され、「キャンセル」で文書 A を維持、「変更を破棄」で文書 B へ SPA 遷移することを確認する。

**再実施が必要になる変更**: `src/client/web/manifest.webmanifest`、`src/client/web/{browser-bridge,shortcut-keymap}.js`、`src/client/web/bridge/{mobile-viewport,pwa-navigation}.js`、`src/client/web/editor/commands.js`、`src/client/web/styles/layout.css`、`src/client/web/styles/components/editor.css`、`src/client/src-core/TamaTsuzura/Client/{Action,Action/Classify,Action/CoreActions,App,EditorBridge,Ffi,Logic/Documents,Routing,State}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Documents,Editor,Nav,Swr}.hs` の変更時。

---

### MT-118: 文書ダイレクト起動・PWA 復元における本画面 1 回描画統一と物理起動高速化（Miso 同期ブートストラップ・`ModePreview` 時 CodeMirror 遅延構築・CSS クリティカル 3 分割・中間ちらつき／FOUC ゼロ確認）（M87, M88）

**目的**: （1）`/documents/<id>` ダイレクト起動および PWA スタンドアロン `/` 前回閲覧文書復元において、M86 の即時閲覧シェル（`#tt-instant-shell`）による仮の生 `<pre>` テキスト表示が一切出現せず、かつ Wasm `hs_start` 時点で並列 IDB プリリードが解決済みの場合は 1 回の同期 FFI（`SYNCBOOT1`）で `SessionBooting` 中間 VDOM を経由せず直接 `SessionWorkspace`（プレビュー／執筆統計キャッシュ構築済み）として初回マウントされ、編集（`ModeEdit`）・分割（`ModeSplit`）・プレビュー単体（`ModePreview`）の全表示モードで本画面（フル UI＋CodeMirror 6 またはレンダリング済み Markdown HTML）が 1 回で描画されること、（2）初回を `ModePreview` で開く場合は CodeMirror 6 の `EditorState.create`（Lezer 構文解析含む）および `EditorView` DOM 構築が `ModeEdit` / `ModeSplit` への切替時まで遅延されて初回プレビュー描画とプレビュースクロール復元のみが先行完了し、その後 **編集** / **分割** へ切り替えた際に保存済みカーソル・選択範囲・折りたたみ・有界 Undo/Redo 履歴が欠損なく引き継がれること（一度マウントした後のフォアグラウンド往復やプレビュー単体中の検索・タスク切替・離脱フラッシュも無回帰であること）、（3）CSS クリティカル 3 分割（レンダーブロッキング `styles.<12hex>.css`、低優先度 preload＋厳格 CSP 準拠 JS 有効化 `styles-deferred.<12hex>.css`、`media="print"` `styles-print.<12hex>.css`、全 3 エントリ先頭での正規 `@layer` 順序宣言）により、狭幅モバイル（`< 900px`）文書起動では初回ペイント後に非クリティカル CSS が自動有効化され（`data-tt-deferred-css="loaded"`）、デスクトップ 2 ペイン／公開共有 `/shared/<token>`／インスペクタ復元／モバイル 404 サイドバーフォールバック・モーダル開閉・オフライン SW 起動・印刷プレビューのいずれでも FOUC や CSP 違反が発生しないこと、（4）IDB 未解決・対象外ルート時の非同期フォールバック経路でも `index.js` の `#tt-boot-handoff` および `Client/View.hs` の `.tt-app-booting` / `.tt-auth-checking` 遅延表示により、認証確認カードの一瞬露出や白画面フラッシュが発生しないこと、（5）**設定 → アプリ情報 → パフォーマンス・メモリ診断** で `初回編集可能到達`（`firstEditorReadyMs`：`ModePreview` 遅延中は `—`）と `初回プレビュー到達`（`firstPreviewReadyMs`）が区別して記録・表示されること、ならびに並列 `GET /api/me` の 401/403・別ユーザー不一致・期限切れ `CachedAuthProfile` で `bootIdbPrefetch` およびステージ済み Undo 履歴が即時破棄される（M33 セキュリティ境界）ことを確認する。

**手順**:
1. **CPU 4x 下での編集・分割・プレビュー単体 3 モードの本画面 1 回描画確認**:
   - ログイン後に見出し・箇条書き等を含む Markdown 文書を開き、未保存の数行を追記した状態で Chrome DevTools → Performance タブの **CPU: 4x slowdown** を有効化（または Android 実機 PWA で `chrome://discards` から破棄）し、`<base>/documents/<id>`（PWA スタンドアロンでは `/`）をリロードする。
   - 確認項目:
     - 編集モード（`ModeEdit`）：起動画面（PWA 復元時は穏やかなスケルトン＋280 ms 遅延進捗）から、仮の生テキスト枠（`#tt-instant-shell`）や「ログイン状態を確認しています...」カード、白画面フラッシュを挟まず、未保存ドラフト反映済みの本エディタ（CodeMirror 6）へ 1 回で遷移すること。
     - 分割モード（`ModeSplit`）およびプレビュー単体モード（`ModePreview`）：それぞれタブ切替後に同様にリロードし、仮の Markdown 生テキスト表示を挟まずに分割画面またはレンダリング済み Markdown プレビュー HTML が 1 回で描画されること。特に `ModePreview` リロード直後は `#tt-cm-editor` 内に `.cm-editor` が未生成（CodeMirror 6 構築遅延）のままプレビュースクロール・プレビュー内検索・タスクチェックボックス切替が正常動作し、その後 **編集** タブへ切り替えた時点で `.cm-editor` がオンデマンド構築されて保存済みカーソル・選択・折りたたみ・有界 Undo/Redo 履歴がそのまま引き継がれること。
     - **設定 → アプリ情報 → パフォーマンス・メモリ診断** を展開し、旧 `即時閲覧シェル表示` 項目が存在せず、`並列 IDB 先読`・`アプリ開始 (hs_start)`・`初回編集可能到達`（`ModePreview` 起動で編集タブ未遷移の間は `—`、編集切替後に計測値表示）・`初回プレビュー到達`（`ModePreview` / `ModeSplit` 表示時に計測値表示）が正常に表示されること。
2. **CSS クリティカル 3 分割・厳格 CSP・FOUC ゼロ・オフライン／印刷確認（M88 Phase 3）**:
   - モバイル幅（`< 900px`）で `<base>/documents/<id>` をリロードし、DevTools Elements で `<head>` のスタイルシートが `styles.<12hex>.css` → `styles-deferred.<12hex>.css`（`data-tt-deferred-stylesheet="true"`、インライン `onload` 属性なし）→ `styles-print.<12hex>.css`（`media="print"`）の順に配置され、`<html data-tt-deferred-css="loaded">` かつ Console に CSP 違反エラーが 0 件であることを確認する。
   - 続けて **設定** モーダル・文書インスペクタ・サイドバー（一覧画面）・削除済み文書 URL での 404 一覧フォールバック・印刷プレビュー（`Ctrl+P`）を開き、いずれもレイアウト崩れや FOUC が発生しないこと、さらにオフライン切替後のリロードでも SW Cache Storage から 3 分割 CSS がすべてキャッシュヒットすることを確認する。
3. **M33 セキュリティ境界（401 失効・期限切れ・別ユーザー時の即時破棄）**:
   - セッション失効状態（または DevTools → Application → IndexedDB → `tamatsuzura` → `auth_profile` の `sessionExpiresAt` を過去日時に書き換えた状態）で `<base>/documents/<id>` をリロードする。
   - 確認項目: 仮のキャッシュ本文が一瞬たりとも表示されず、`#tt-boot-handoff` が終端画面（ログイン画面または再認証後の本画面）到達時に確実に除去されて残留しないこと。

**再実施が必要になる変更**: `src/client/app/Main.hs`、`src/client/web/bridge/{boot-idb-prefetch,boot-prefetch,pwa-restore,offline-store,undo-history,diagnostics}.js`、`src/client/web/{index.html,index.js,browser-bridge.js,editor-entry.js,messages.js,build-assets.mjs,sw.js,styles.css,styles-deferred.css,styles-print.css}`、`src/client/web/editor/{commands,scroll-cursor}.js`、`src/client/web/styles/{tokens,base,components/buttons,components/header,components/editor,components/sidebar,components/diff,components/inspector,components/modals}.css`、`deploy_assets/setup.sh`、`src/client/src-core/TamaTsuzura/Client/{App,Ffi,I18n/Settings,OfflineSync,View,View/Editor,View/Settings}.hs`、`src/client/src-core/TamaTsuzura/Client/OfflineSync/{BrowserEnv,Store}.hs`、`src/client/src-core/TamaTsuzura/Client/State/SubStates.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Swr}.hs`、`e2e/tests/{33-m55-delivery-and-boot-recovery,52-m86-instant-shell-and-undo-persistence}.spec.mjs` の変更時。

---

### MT-119: 有界 Undo / Redo 履歴のプロセス破棄耐性・本文ハッシュ検証・M33 消去（M86 Phase 2: `P-STATE-02`）

**目的**: （1）Android PWA / Chrome のバックグラウンドメモリ破棄（`chrome://discards` の `Urgent Discard`）またはページ再読み込みの前後で、現在文書の CodeMirror 6 Undo / Redo 履歴（`historyField`）が直近 40 ステップ・最大 256 KiB・ユーザーあたり最大 24 文書 LRU の有界スナップショット（IndexedDB `DB_VERSION = 10` の `doc_undo_histories`、`keyPath: ["ownerId", "docId"]`）として保存・復元されること、（2）閲覧モード（`ModePreview`）切替でエディタがアンマウント中でもバックグラウンド遷移時の `preservedMountState` 解放（優先度 80）より前（優先度 10）に退避されること、（3）復帰時に LF 正規化本文長＋128-bit 本文ハッシュが完全一致した場合のみ `EditorState.fromJSON` で復元され、他端末更新による本文不一致・単一ステップ 256 KiB 超過・過去リビジョン復元（`resetHistory`）・ゴミ箱移動／完全削除・401 失効・ログアウト・別ユーザー切替時には安全に破棄・消去されることを確認する。

**手順**:
1. **プロセス破棄／リロードを跨いだ Undo・Redo 双方の復元（未保存ドラフトおよび保存直後の双方）**:
   - 文書を開き、複数段落に分けて `段落1` → `段落2` → `段落3` と追加入力したあと、**元に戻す（Undo / `Ctrl+Z`）** を 1 回押して `段落2` までの状態（Undo と Redo の双方が有効な状態）にする。
   - 別タブの `chrome://discards` から当該タブに `Urgent Discard` を実行（またはタブをリロード / Android PWA をタスク終了→再起動）して文書へ復帰する。
   - 確認項目:
     - 復帰直後からツールバーの **元に戻す（Undo）**・**やり直す（Redo）** ボタン双方が有効化されていること。
     - **やり直す（Redo / `Ctrl+Y`）** で `段落3` が復元され、続けて **元に戻す（Undo / `Ctrl+Z`）** を複数回押すと破棄前の編集ステップ単位で `段落2` → `段落1` → 編集前へと正確に巻き戻せること。
     - `Ctrl+S` でサーバ保存した直後に同様に破棄・再起動した場合も、保存前の編集ステップを Undo で巻き戻せること。
2. **閲覧モード（`ModePreview`）退避と他端末更新（本文ハッシュ不一致）・削除・ログアウト時の即時破棄**:
   - 本文を数回編集した直後に **閲覧** タブ（`ModePreview`）へ切り替え、バックグラウンド遷移→破棄（またはリロード）→復帰後に **編集** タブへ戻した際も Undo 履歴が維持されていることを確認する。
   - 別ブラウザ（または API）から同一文書の本文を更新したうえで当該タブをリロードし、最新本文が表示された際に古い不一致 Undo 履歴が誤適用されず（Undo ボタン無効）、DevTools → Application → IndexedDB → `tamatsuzura` → `doc_undo_histories` から当該文書のレコードが即時削除されていることを確認する。
   - 文書のゴミ箱移動／完全削除で当該文書の `doc_undo_histories` レコードが消去され、ログアウトまたは `401` 失効で該当ユーザーの全 `doc_undo_histories` レコードが即時消去されることを確認する。

**再実施が必要になる変更**: `src/client/web/bridge/{constants,db,undo-history,boot-idb-prefetch,boot-prefetch,idb-repo,offline-store,draft-storage}.js`、`src/client/web/{browser-bridge,editor-entry}.js`、`src/client/web/editor/scroll-cursor.js`、`src/client/src-core/TamaTsuzura/Client/Ffi.hs` の変更時。

---

### MT-120: PWA App Shortcuts（`./?action=new` / `./?action=list`・初回起動＆`launchQueue` 対応・即時 `replaceState` 掃除・未保存変更保護）（M86 Phase 3: `P-PWA-04`）

**目的**: （1）`manifest.webmanifest` の `shortcuts`（「新規文書を作成」`./?action=new`・「文書一覧を開く」`./?action=list`、`./icons/icon-192.png`）により、Android ホーム画面アイコンの長押しメニューからルート配置・サブディレクトリ配置（`/editor/` 等）・オフライン状態のすべてで直接新規作成／文書一覧を起動できること、（2）ショートカット起動時はレジューム起動画面および M73 の `pwaLastOpenedDoc` / 最新ドラフト自動オープンが抑止され、かつブラウザ URL から `?action=...` クエリが即座に `history.replaceState` で除去されてリロード・戻る操作での二重実行が発生しないこと（コールド起動時の `window.location` と `window.launchQueue` の重複発火も単回実行へ排除されること）、（3）生存中 PWA（`launch_handler: focus-existing`）への `launchQueue` 配信時に現在文書へ未保存変更がある場合は既存の `PendingNavigation` 確認ダイアログで保護されることを確認する。

**手順**:
1. **ホーム画面アイコン長押しからのコールド起動（プロセス破棄後／タスク終了後）**:
   - Android 実機 Chrome でホーム画面にインストール済みの TamaTsuzura PWA（既存 WebAPK の場合は `manifest.webmanifest` 更新後の再ミントまたは再インストール済み状態）で文書 A を開いたあと、PWA をタスク終了（または `chrome://discards` で破棄）する。
   - ホーム画面の TamaTsuzura アイコンを**長押し**し、ショートカットメニューに **新規作成**（`新規文書を作成`）と **文書一覧**（`文書一覧を開く`）の 2 項目がアイコン付きで表示されることを確認する。
   - **文書一覧** をタップして起動し、文書 A のレジューム起動や自動復元が発火せず直接文書一覧画面が開き、URL に `?action=list` が残っていないことを確認する。
   - 再度文書 A を開いてタスク終了したあと、今度はアイコン長押しから **新規作成** をタップして起動する。
   - 確認項目:
     - 文書 A ではなく**新しい空の文書が 1 件だけ**作成されて編集画面が開き、URL が `<base>/documents/<newDocId>`（`?action=new` なし）になっていること。
     - そのままリロードしても 2 件目の新規文書が重複作成されないこと、および Android の「戻る」操作で `<base>/`（文書一覧画面）へ戻れること。
2. **生存中 PWA（`focus-existing`）へのショートカット起動と未保存変更保護・オフライン新規作成**:
   - PWA で文書を編集し、**未保存の変更がある状態**のままホーム画面へ戻り（タスク終了せず生存中）、アイコン長押しから **新規作成**（または **文書一覧**）をタップする。
   - 確認項目: フルリロードせず既存の未保存変更確認ダイアログが表示され、「キャンセル」で編集中文書と未保存テキストがそのまま維持され、「変更を破棄」（または「保存して移動」）で新規文書作成（または文書一覧遷移）が実行されること。
   - 端末を機内モード（オフライン）にした状態でアイコン長押しから **新規作成** をタップし、Service Worker 経由でオフライン起動して `local-*` のローカル新規文書が作成・編集でき、オンライン復帰時にサーバへ自動同期されることを確認する。

**再実施が必要になる変更**: `src/client/web/manifest.webmanifest`、`src/client/web/bridge/{pwa-navigation,pwa-restore,boot-idb-prefetch,boot-prefetch,offline-store}.js`、`src/client/web/{index,browser-bridge}.js`、`src/client/src-core/TamaTsuzura/Client/{Ffi,Routing,State/SubStates}.hs`、`src/client/src-core/TamaTsuzura/Client/Update/{Auth,Documents,Nav,Swr,Core/AuthGuard}.hs` の変更時。

---

### MT-121: アプリケーションアイコン刷新（ファビコン・PWA `any`/`maskable`・iOS `apple-touch-icon`・アプリ内ヘッダ＆ログイン画面表示）（M89）

**確認したいこと**: （1）ブラウザタブ／ブックマークのファビコン（`/favicon.ico`・`/icons/icon-32.png`・`/icons/icon-64.png`）、iOS ホーム画面追加時の `apple-touch-icon`（`/icons/apple-touch-icon.png`、180×180、`#1f211d` 背景）、および PWA マニフェストの `any`（透過 `icon-192.png` / `icon-512.png`）・`maskable`（`#1f211d` 背景＋W3C 80% セーフゾーン内配置 `icon-maskable-192.png` / `icon-maskable-512.png`）・App Shortcuts アイコンがすべて新デザインへ統一され、旧プレースホルダ `T` アイコンが残存しないこと、（2）アプリ内のログイン／新規登録カード上部（`.tt-auth-brand-icon`）・メインヘッダ（`.tt-header-brand-icon`）・公開共有ヘッダ（`/shared/<token>`）に新アイコンがデスクトップ・狭幅モバイル（360px / 320px）・コンパクト密度・ライト／ダーク／セピア／ハイコントラスト各テーマで崩れや横溢れなく表示されること、（3）ルート配置（`/`）およびサブディレクトリ配置（`/editor/`）・オフライン SW 起動のすべてで全アイコンが HTTP 200／キャッシュヒットで表示されること。

**手順**:
1. **ブラウザタブ・ログイン画面・ワークスペースヘッダ・公開共有ヘッダの視覚確認（PC / モバイル・全テーマ）**:
   - `scripts/build.sh` でビルドして Warp サーバを起動し、ブラウザで `<base>/` を開く。
   - 確認項目:
     - ブラウザタブのファビコンが新デザイン（勾玉と組紐リングのエンブレム）になっていること（キャッシュが残る場合はハードリロードで確認）。
     - ログイン／新規登録カードの上部中央に新アイコン（`.tt-auth-brand-icon`）、および上部ヘッダの `TamaTsuzura` タイトル左横に新アイコン（`.tt-header-brand-icon`）が背景透過のままくっきり表示されていること。
     - ログイン後のワークスペース画面および公開共有画面（`/shared/<token>`）のヘッダにも新アイコンが表示され、狭幅 360×640 / 320×568 のコンパクト密度やライト／ダーク／セピア／ハイコントラストテーマへ切り替えても潰れ・横溢れ・視認性低下がないこと。
2. **DevTools Manifest / Service Worker オフライン・サブディレクトリ確認**:
   - Chrome DevTools → **Application → Manifest** で `icons` 4 種（`any` 2 種＋`maskable` 2 種）が警告ゼロで読み込まれ、「Show only the minimum safe area for maskable icons」を有効にしても `icon-maskable-192.png` / `icon-maskable-512.png` の組紐リング外周が欠けないことを確認する。
   - DevTools → **Network → Offline** 状態で再読み込みしてもヘッダおよびログイン画面のアイコンがリンク切れにならず SW Cache Storage から描画されることを確認する。
   - サブディレクトリ配置（例: `PUBLIC_URL_PATH="/editor"` で `deploy_assets/setup.sh` を展開した Apache CGI 環境、または `scripts/verify-cgi-apache.sh`）で `<base>/editor/`・`<base>/editor/documents/<id>`・`<base>/editor/shared/<token>` を開き、HTML `<link>`・`manifest.webmanifest`・アプリ内ヘッダ／ログイン `<img>` が `/editor/favicon.ico`・`/editor/icons/...` として HTTP 200 で配信・描画され（DevTools Network で 404 ゼロ）、`Content-Type: image/x-icon` / `image/png` および `Cache-Control: public, max-age=86400` が付与されることを確認する。
3. **実機 Android PWA / iOS Safari ホーム画面追加の目視確認**:
   - Android Chrome から「ホーム画面に追加（インストール）」を実行し、アプリアイコンが `#1f211d` 背景上で外周が欠けずに収まること、および長押しショートカットに新アイコンが表示されることを確認する。
   - iOS Safari から「ホーム画面に追加」を実行し、180×180 の `apple-touch-icon.png` が意図どおり `#1f211d` 背景＋適切な余白付きで表示されることを確認する。

**再実施が必要になる変更**: `src/client/web/{favicon.ico,index.html,manifest.webmanifest,build-assets.mjs,icons/*}`、`src/client/web/styles/components/{header,public-share}.css`、`src/client/src-core/TamaTsuzura/Client/View/{Common,Chrome,PublicShare}.hs`、`src/client/src-core/TamaTsuzura/Client/View.hs`、`deploy_assets/{setup.sh,templates/htaccess.in}` の変更時。

---

### MT-122: 括弧の開き側削除時に閉じ括弧を残す挙動（M90）

**確認したいこと**: （1）直接入力および日本語 IME 確定で `「`・`『`・`（`・`(`・`[`・`"` 等の開き括弧／引用符を入力したときの自動閉じ（カーソル中央配置）・選択囲み・閉じ括弧スキップが従来通り動作すること、（2）`「」` や `()` のように開き側と閉じ側が隣接する状態で開き側の直後から `Backspace` を押したとき、後ろの閉じ側が連動削除されず開き側のみが削除されて閉じ側（`」` や `)`）が残ること（単一カーソル・マルチカーソル双方）、（3）キーボードマクロ録画中に `「` 入力→`Backspace` を実行して別箇所で再生したとき、`」` が正しく再現されること。

**手順**:
1. **直接入力・日本語 IME での自動補完維持と `Backspace` 単独削除**:
   - エディタで空行に `「`（直接入力または日本語 IME 確定）および `(` を入力し、それぞれ `「」`・`()` が自動補完されてカーソルが中央に配置されることを確認する。
   - カーソルが `「` と `」` の間にある状態で `Backspace` を 1 回押す。
   - 確認項目: 開き側の `「` のみが削除され、後ろの `」` が残ること（`(` → `()` 後の `Backspace` でも `)` が残ること）。
2. **マルチカーソルおよびマクロ録画・再生との整合**:
   - `「」` を 2 行並べ、各行の `「` と `」` の間にマルチカーソルを置いて `Backspace` を 1 回押す。
   - 確認項目: 2 行とも `」` のみが残ること。
   - マクロ録画を開始し、空行で `「` を入力して `「」` にした直後に `Backspace` で `」` にしたあと録画を停止し、別の空行で再生する。
   - 確認項目: 再生結果が `」` となり、閉じ括弧が余分に削除されないこと。

**再実施が必要になる変更**: `src/client/web/editor/extensions.js`、`src/client/web/editor-entry.js`、`src/client/web/editor-extensions.js` の変更時。

---

### MT-123: 全角空白（`U+3000`）によるインデントの改行時維持（M91）

**確認したいこと**: （1）Markdown および PlainText（テキスト）両形式のエディタで、`"　ああああ"`・`"　　ああああ"`・`"  　ああああ"` のように全角空白（`U+3000`）を含むインデントで始まる行から `Enter` / `Shift-Enter` / `Mod-Enter` で改行したとき、次行のインデントが半角スペースへ変換されず元の全角空白インデントがそのまま維持されること、（2）`"　ああああ"` で `Enter` を 2 回続けて押したとき、間の空白行に不要な末尾全角空白が残らず空行になりつつ 3 行目が全角空白インデントで開始されること、（3）マルチカーソルおよびキーボードマクロ録画・再生でも全角空白インデントが一貫して維持されること、（4）従来の半角スペースインデントおよび Markdown リスト／引用の自動継続に回帰がないこと。

**手順**:
1. **Markdown / PlainText 形式での全角空白改行インデント確認（PC / モバイル・日本語 IME）**:
   - Markdown 形式の文書を開き、エディタで `"　ああああ"`（先頭に全角スペース 1 文字）を入力し、行末で `Enter` を押す。
   - 確認項目: 次行の先頭が半角スペースではなく**全角スペース（`U+3000`）** でインデントされ、続けて文字を入力した際に上の行の `"あ"` と先頭位置が揃うこと（不可視文字表示を ON にすると全角空白記号 `□` で確認可能）。
   - そのまま続けて `Enter` をもう 1 回押す。
   - 確認項目: 2 行目の不要な全角空白は除去されて空行となり、3 行目の先頭が全角スペースでインデントされること。
   - `"　　あああ"`（全角スペース 2 文字）での `Enter`、行中での `Ctrl+Enter`（macOS は `Cmd+Enter`）、および PlainText（テキスト）形式へ切り替えた文書での `"　本文"` + `Enter` でも全角空白インデントが維持されることを確認する。
   - あわせて `"  abc"`（半角 2 スペース）+ `Enter` で半角 2 スペース維持、`"- item"` + `Enter` で `"- "` が継続されることを確認する。
2. **マルチカーソル・マクロ録画再生との整合確認**:
   - `"　一行目\n　　一行目"` を入力し、両行の末尾にマルチカーソルを置いて `Enter` を押す。
   - 確認項目: 1 行目の次行に全角 1 文字、2 行目の次行に全角 2 文字のインデントがそれぞれ挿入されること。
   - `"　ああああ"` の行末でマクロ録画を開始し、`Enter` → `"次行"` 入力後に録画を停止して再生する。
   - 確認項目: 再生後 `"　ああああ\n　次行\n　次行"` となり、全角空白インデントが保持されること。

**再実施が必要になる変更**: `src/client/web/editor/extensions.js`、`src/client/web/macro-engine.js`、`src/client/web/editor/macro-runner.js` の変更時。

---

### MT-124: 文書別ストレージ使用量（過去リビジョン含む）のオンデマンド確認および管理 CLI（M92）

**確認したいこと**: （1）通常起動・文書一覧・文書編集保存・設定モーダル「アカウント・同期」タブを開いた時点では `GET /api/me/storage-usage/documents` が一切自動発行されず、通常ユースケースへの負荷がないこと、（2）設定モーダル「アカウント・同期」タブのストレージ使用量セクション内「文書別の容量内訳（過去リビジョン含む）」で **内訳を表示** を押したときにのみ `GET /api/me/storage-usage/documents` が実行され、過去リビジョンを含めた総容量（`storage_bytes`）降順・占有率バー・現在本文 vs 過去リビジョン等内訳・リビジョン数・ゴミ箱バッジ・フォルダが表示されること（現在本文が短くても過去リビジョンが大きい文書が上位に来ること）、（3）ステータスフィルタ（`すべて` / `稼働中` / `ゴミ箱`）、20 件超での **さらに読み込む**、文書行クリックによるモーダル閉鎖＋対象文書への直接遷移（未保存変更時は確認ダイアログ保護）、およびオフライン時の安全抑止が日本語・英語および Light / Dark / Sepia / High-Contrast / `forced-colors: active` で正常に動作すること、（4）管理 CLI `tamatsuzura-admin storage-usage [--username <name>] [--status all|active|trashed] [--limit <1..200>]` が読み取り専用で文書別容量ランキングを出力すること。

**手順**:
1. **通常起動・設定モーダル初期表示での非自動取得確認**:
   - Chrome DevTools → **Network** タブを開き、ログイン後に通常画面のリロードおよびヘッダのアカウントボタンから設定モーダル「アカウント・同期」タブを開く。
   - 確認項目: `GET /api/me/storage-usage` は発行される一方、`GET /api/me/storage-usage/documents` が **0 件** であること、および「文書別の容量内訳（過去リビジョン含む）」が折りたたみ状態（**内訳を表示** ボタン表示）であること。
   - 折りたたんだまま **再読込** を押しても `GET /api/me/storage-usage/documents` が発行されないことを確認する。
2. **オンデマンド展開・過去リビジョン含む容量順表示・フィルタ・直接遷移**:
   - 事前に大きめの本文（例: 40 KiB 以上）で保存したのち短い本文（数文字）へ上書き保存した文書 A、ゴミ箱へ移動した文書 B、小さい稼働中文書 C を用意する。
   - 設定モーダル「アカウント・同期」タブで **内訳を表示** をクリックする。
   - 確認項目:
     - `GET /api/me/storage-usage/documents?status=all&limit=20&offset=0` が 1 回発行され、現在本文が短い文書 A が過去リビジョン容量込みで最上位に表示されること。
     - 各行に合計容量・占有率（%）・プログレスバー・`現在: ... / 過去リビジョン等: ...・N リビジョン` が表示され、文書 B には `ゴミ箱` バッジが表示されること。
     - フィルタを **ゴミ箱** → **稼働中** → **すべて** へ切り替えると対象文書のみが再取得・表示されること。
     - 文書 A の行をクリックすると設定モーダルが閉じ、文書 A が開かれること（未保存変更がある場合は確認ダイアログで保護されること）。
3. **オフライン抑止・多言語・管理 CLI 確認**:
   - DevTools で Offline へ切り替えて **内訳を表示** を開くと、オフライン案内が表示され通信エラー暴発しないことを確認する。
   - 表示設定で UI 言語を English に切り替えて同セクションの見出し・ボタン・内訳表記（`Current: ... / History etc.: ... · N revisions`）を確認する。
   - サーバ側で `tamatsuzura-admin --db-path <path> storage-usage`（および `--username <name> --status active --limit 10`）を実行し、総件数・合計容量および各文書の `storage_bytes` / `current_bytes` / `history_bytes` / `revisions` が容量降順で出力されることを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/Auth.hs`、`src/server/src/TamaTsuzura/Server/{Api,Api/Params,Handler/Account,Handler/Auth,Storage,Storage/Usage,Storage/Trash,Storage/Types,Admin/Cli,Admin/Handlers}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Ids,Api,State,State/UiHelpers,Action/SubActions,Action/Classify,Update/Auth,Update/Core/WorkspaceSync,I18n,I18n/Settings,I18n/Formatter,View/Settings}.hs`、`src/client/web/styles/components/modals.css`、`e2e/tests/53-m92-document-storage-usage.spec.mjs` の変更時。

---

### MT-125: 過去リビジョンの削除によるデータ使用量削減（Web API・アプリ UI・管理 CLI）（M93）

**確認したいこと**: （1）通常起動・文書一覧・編集保存・設定モーダル初期表示で過去リビジョン削除 API（`POST /api/documents/{id}/revisions/prune`）や追加リクエストが一切発行されないこと、（2）設定モーダル「アカウント・同期」タブの文書別ストレージ使用量内訳（稼働中文書かつ `revision > 1`）の **履歴を整理** ボタン、およびリビジョン履歴パネルの **履歴を整理** ボタン／過去版詳細の **この版より前を削除** ボタンから削除モーダルを起動できること（単一リビジョン文書・ゴミ箱文書・オフライン時は安全に抑止されること）、（3）削除モード（直近 `1`/`5`/`10`/`20` 版を残す・カスタム件数 `1..1000000`・`rN より前を削除`）を選択するたびに `dry_run: true` で削除件数・削減見込みバイト数・削除対象に含まれる名前付きスナップショット件数の警告がライブ表示され、対象 0 件時は実行ボタンが無効化されること、（4）二段階確定後に `documents.storage_bytes`・ユーザー総ストレージ使用量が確実に減少し、残存リビジョンの閲覧・2 版比較・復元・新規保存（リビジョン番号の単調増加維持）がすべて正常動作すること、ならびに（5）日本語／英語切替・Light / Dark / Sepia / High-Contrast / `forced-colors: active`・既存 v19 SQLite DB からの v20 自動無損失移行・管理 CLI `tamatsuzura-admin prune-revisions`（`--keep-latest` / `--older-than-days` / `--dry-run` / `--vacuum`）が正しく動作すること。

**手順**:
1. **通常ユースケース無負荷確認と設定モーダル内訳からの履歴整理**:
   - 大きめの本文（例: 40 KiB 以上）で初回作成し、名前付きスナップショット（`snapshot_label`）を含む複数回の上書き保存（計 5 版以上、最新版は短い本文）を行った文書 A を用意する。
   - Chrome DevTools → **Network** タブを開き、通常リロードおよび設定モーダル「アカウント・同期」タブ初期表示で `/revisions/prune` および `/storage-usage/documents` が **0 件** であることを確認する。
   - **内訳を表示** をクリックし、文書 A の行の **履歴を整理** ボタンをクリックする。
   - 確認項目: 過去リビジョン削除モーダルが開き、`dry_run: true` による見積もり（削除予定件数・削減見込み容量・削除対象に含まれる名前付きスナップショット件数の警告バナー・取り消し不可および SQLite 空きページ再利用／`tamatsuzura-admin vacuum` の注記）が表示されること。
   - プリセット（例: **直近 5 版を残す** で対象 0 件となり確定ボタンが無効化されること）やカスタム残存数（例: `3` 件入力→**見積もりを更新**）を切り替えて見積もりが即座に更新されることを確認したうえ、確定ボタン（**過去リビジョンを削除**）を押下する。
   - 確認項目: 完了トーストが表示されて設定モーダル「アカウント・同期」タブへ戻り、総ストレージ使用量および文書 A の `storage_bytes` / `history_bytes` が減少していること。
2. **履歴パネル「この版より前を削除」と残存リビジョンの閲覧・比較・復元・新規保存**:
   - 文書 A を開き、ツールバー `…` → **履歴** パネルを開く。ヘッダに **履歴を整理** ボタンがあることを確認する。
   - 残存リビジョンの最新版（例: `r5`）詳細を開き、**この版より前を削除** ボタンをクリックする。
   - 確認項目: 削除モーダルが `r5 より前を削除` モードで開き、`dry_run` 見積もり確認後に削除を確定すると履歴パネルが最新 1 版（`r5`）のみに再読込され、詳細ビューでは親版が存在しないため **この版より前を削除** ボタンが非表示になり、本文・差分表示が正常に閲覧できること。
   - 文書 A へ追記して新規保存する。
   - 確認項目: リビジョン番号が付け替えられず `r6` として単調増加保存され、`r5` と `r6` の 2 版比較および `r5` への復元が正常動作すること。
3. **保護境界・多言語・v19→v20 移行・管理 CLI 確認**:
   - ゴミ箱へ移動した文書および 1 リビジョンのみの文書では **履歴を整理** が抑止され、オフライン時はモーダル起動・実行がブロックされることを確認する。
   - 表示設定で UI 言語を English に切り替え、削除モーダルの見出し・プリセット・見積もり・名前付きスナップショット警告・確定ボタンが英語表示になること、および 4 テーマ・`forced-colors: active`・360×640 狭幅モバイルで横溢れゼロであることを確認する。
   - サーバ側で既存 v19 SQLite DB に対して `tamatsuzura-admin --db-path <path> prune-revisions --keep-latest 5 --dry-run` を実行し、`PRAGMA user_version = 20` への無損失移行と削除見込みレポートを確認したのち、`--dry-run` なし（必要に応じて `--older-than-days <N>`・`--username <name>`・`--document-id <id>`・`--vacuum`）を実行して論理サイズおよび `--vacuum` 時の物理ファイルサイズが縮小することを確認する。

**再実施が必要になる変更**: `src/common/src/TamaTsuzura/Common/{Validation,Revision,Api/Raw}.hs`、`src/server/src/TamaTsuzura/Server/{Api,Handler/Revision,Storage,Storage/{Schema,Migrations,Revision,Usage,Document,Types},Admin/{Cli,Handlers}}.hs`、`docs/api/openapi.yaml`、`src/client/src-core/TamaTsuzura/Client/{Ids,Api,State,App,Action,Action/{SubActions,Classify},Update/Revisions,I18n,I18n/{Revisions,Formatter},View/{Diff,Modals,Settings}}.hs`、`src/client/web/styles/components/modals.css`、`e2e/tests/54-m93-prune-past-revisions.spec.mjs` の変更時。

---

## 実施記録

| 日付 | 項目番号 | 対象コミット / バージョン | 実施者 | 結果 | 備考 |
| --- | --- | --- | --- | --- | --- |
| — | — | — | — | — | 初期構築 |
