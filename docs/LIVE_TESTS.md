# LIVE_TESTS.md — 実稼働サーバ向け外部自動テスト＆クリーンアップ手順

本ドキュメントは、デプロイ済みの実稼働サーバ（共有ホスティング Apache CGI / サブディレクトリ配置 / HTTPS / スタンドアロン Warp 問わず）に対し、外部から URL を指定して自動テストを実行し、テスト用に作成したユーザーおよび全所有データを安全に削除する手順をまとめたものです。

---

## 1. 構成概要

外部自動テストは以下の 2 層＋クリーンアップツールで構成されます。

| ツール | 役割 | 必要なランタイム |
| --- | --- | --- |
| `scripts/test-live-api.sh` (`scripts/test-live-api.py`) | **API 自動テスト**: HTTP / REST API・認証・CSRF・所有者分離・CRUD・履歴/比較/復元・楽観ロック・ページネーション・セキュリティヘッダ・DB 遮断を検証 | Python 3（標準ライブラリのみ、追加依存ゼロ） |
| `scripts/test-live-e2e.sh` (`e2e/`) | **ブラウザ E2E 自動テスト**: Playwright (Chromium / Firefox / WebKit) で実ブラウザ上の Wasm 起動・編集・プレビュー・検索/置換・IndexedDB・拡張機能・PWA/SW・オフライン同期・3-way マージ・マルチタブ・モバイル UI・公開共有を検証 | Node.js + Playwright（または Playwright Docker イメージ） |
| `scripts/cleanup-live-test-users.sh` | **テストユーザー一括削除ツール**: 既存 `tamatsuzura-admin`（`list-users` / `delete-user`）を用いてプレフィックス一致のテストユーザーと全所有データ（文書・タグ・リビジョン・セッション・レート制限）を安全に削除 | bash + 既存 `tamatsuzura-admin`（SSH 経由リモート実行対応・サーバ再デプロイ不要） |

---

## 1-1. 外部 API 自動テストの実行手順

Python 3 標準ライブラリのみで動作します。対象サーバのベース URL（ルートまたはサブディレクトリ）を渡して実行します。

```bash
# 基本実行（新規登録有効なサーバ）
scripts/test-live-api.sh https://example.com/editor

# プレフィックス・カスタム Cookie 名を指定する場合
scripts/test-live-api.sh https://example.com/editor \
  --user-prefix tt_smoke_ \
  --cookie-name my_editor_session

# 新規登録無効 (ALLOW_REGISTRATION=false) なサーバへ既存テストアカウントで実行する場合
TT_TEST_USERNAME=e2e_tester TT_TEST_PASSWORD='...' \
  scripts/test-live-api.sh https://example.com/editor

# 任意の追加 HTTP ヘッダを送出する場合（既定で Accept-Language: ja,ja-JP;q=0.9,en;q=0.8 を送出済み）
scripts/test-live-api.sh https://example.com/editor --header "Accept-Language: ja"

# ブルートフォース 429 検証も含める場合（※実行元 IP が一時ロックされる点に注意）
scripts/test-live-api.sh https://example.com/editor --include-rate-limit
```

実行終了時に、作成されたテストユーザー一覧と削除コマンド（`scripts/cleanup-live-test-users.sh --prefix ...`）が自動で案内されます。

## 1-2. ブラウザ E2E 自動テストの実行手順

Node.js がローカルにあればそのまま（`e2e/package-lock.json` に基づく `npm ci` で依存固定）、未導入環境（または `--docker` 指定時）は公式 Playwright Docker イメージ (`mcr.microsoft.com/playwright:v1.52.0-noble`) を用いて実行します。既定では Chromium 全スイート（`--project=chromium`）を実行し、`--cross-browser-smoke` 指定時は Firefox + WebKit の主要スモークスイート（`48-m72-cross-browser-smoke.spec.mjs`）を実行します。Docker 実行時は `TT_TEST_PASSWORD` および `TT_EXTRA_HEADERS` を `argv` 非露出形式（`-e VAR`）でコンテナへ引き継ぎます。既定で `Accept-Language: ja,ja-JP;q=0.9,en;q=0.8` を送出します（`--header "Name: Value"` で上書き・追加可能）。また `e2e/helpers/live.mjs` は共有テストユーザーの有効セッション Cookie を再利用し、連続テスト実行時でもサーバ側のユーザー単位 Argon2id バースト上限（15 回/分）を超過しないよう最適化されています。

```bash
# 基本実行 (Chromium 全スイート)
scripts/test-live-e2e.sh https://example.com/editor

# Firefox / WebKit クロスブラウザ主要スモーク実行 (MT-102)
scripts/test-live-e2e.sh https://example.com/editor --cross-browser-smoke

# 特定テストのみ絞り込んで実行
scripts/test-live-e2e.sh https://example.com/editor -- --grep "MT-4"

# 新規登録無効サーバへ既存テストアカウントで実行
TT_TEST_USERNAME=e2e_tester TT_TEST_PASSWORD='...' \
  scripts/test-live-e2e.sh https://example.com/editor
```

---

## 2. テストユーザーの命名規則とクリーンアップ

外部自動テストは既定でプレフィックス `tt_e2e_`（例: `tt_e2e_<run_id>_a`, `tt_e2e_<run_id>_b`）を付けた新規ユーザーを作成します。プレフィックスは `--user-prefix` オプションで変更できます。

### 2-1. サーバ側へ SSH ログインして削除する場合

デプロイ済みの環境変数ラッパ（例: `~/tamatsuzura-internal/bin/tamatsuzura-admin`）を指定して実行します。

```bash
# まず --dry-run で削除対象を確認
./cleanup-live-test-users.sh \
  --admin-bin ~/tamatsuzura-internal/bin/tamatsuzura-admin \
  --prefix tt_e2e_ \
  --dry-run

# 問題なければ削除実行（--yes を省略すると対話確認）
./cleanup-live-test-users.sh \
  --admin-bin ~/tamatsuzura-internal/bin/tamatsuzura-admin \
  --prefix tt_e2e_ \
  --yes
```

※ `scripts/cleanup-live-test-users.sh` は単一ファイルで完結しており、サーバ側へコピーするだけでそのまま動作します。

### 2-2. ローカル端末から SSH 経由でリモート削除する場合

```bash
scripts/cleanup-live-test-users.sh \
  --ssh user@example.com \
  --admin-bin /home/user/tamatsuzura-internal/bin/tamatsuzura-admin \
  --prefix tt_e2e_ \
  --dry-run
```

### 2-3. ローカル検証用 DB に対して削除する場合

```bash
scripts/cleanup-live-test-users.sh \
  --db-path ./tmp-live-test.sqlite3 \
  --prefix tt_e2e_ \
  --yes
```

### 安全ガードとレート制限への注意
- `--prefix` は **4〜32 文字の英小文字・数字・`_`・`-`（先頭は英数字）** のみ許可（短いプレフィックスによる誤削除防止）。
- 削除時は SQLite の `ON DELETE CASCADE` および `deleteUserById` により、対象ユーザーの **文書・タグ・リビジョン・文書テンプレート（`document_templates`）・セッション・ユーザー設定（`user_preferences`）・カーソル位置（`user_cursor_positions`）・ユーザー単位のレート制限レコード** がすべて削除されます。
- 非対話環境では `--yes`（または `--dry-run`）を明示しない限り削除を実行しません。
- **新規登録の IP レート制限 (`register-ip:<ip>`)**: サーバ側はブルートフォース防御のため、同一 IP からの新規登録を 24 時間あたり 5 回で一時バックオフ（HTTP 429）します。本テストスイートは 1 回の実行あたり最大 2 名（API テスト 2 名 / E2E テスト 2 名、合計 4 名）のみ登録するよう抑制していますが、短時間にテストを繰り返し実行して 429 になった場合は、サーバ側で以下を実行して実行元 IP のレート制限を解除してください:
  ```bash
  ~/tamatsuzura-internal/bin/tamatsuzura-admin unlock-ip --ip <実行元IPアドレス>
  ```

---

## 3. `docs/MANUAL_TESTS.md` との自動化カバレッジ対応表

`docs/MANUAL_TESTS.md`（MT-1〜MT-107）の各項目について、外部テストでの自動化対象・対象外を以下に整理します。備考欄に「一部手動」とある項目は、記載したサブ項目のみ引き続き手動検証対象です。

### 外部から自動検証可能（本スイートでカバー）

| MT 番号 | 検証領域 | カバー層 | 備考 |
| --- | --- | --- | --- |
| MT-1 | 新規登録・ログイン・ログアウト・ユーザー間分離・未保存ログアウト確認 | API + E2E | DB 直接操作による 401 失効は MT-17 の全端末ログアウトで代替 |
| MT-2 | REST API 認証・CSRF 403・所有者分離 404・文書 CRUD・ゴミ箱・復元・完全削除・ログアウト | API | CGI バイナリ直接起動は対象外（実稼働 CGI への HTTP 疎通で代替） |
| MT-3 | Wasm 起動・コンソールエラーゼロ・新規作成・リロード復元 | E2E | サーバ停止時の接続エラーは対象外 |
| MT-4 | CodeMirror 6 編集・Undo/Redo・明示的保存・Markdown プレビュー・検索/置換・整理フィルタ・ゴミ箱 | E2E | 日本語 IME 変換途中挙動は実機確認（手動） |
| MT-5 | IndexedDB 未保存ドラフト退避/復元/破棄・サーバ側更新競合保護・404 孤立ドラフト救出・エクスポート/インポート・非 UTF-8 拒否 | E2E | — |
| MT-6 | リビジョン履歴閲覧・過去版復元 | API + E2E | ゴミ箱内文書の履歴パネル復元抑止は一部手動 |
| MT-7 | 同梱 Haskell 拡張の有効/無効・Markdown 整形・TOC・テキスト変換 | E2E | テキスト形式切替時の Markdown 専用ボタン無効化ガードは一部手動 |
| MT-8 | PWA Manifest・Service Worker 登録・アプリシェルキャッシュ（`/api/*` 非キャッシュ） | E2E | オフライン再読み込み起動・ソース改変を伴う SW 更新バナーは一部手動 |
| MT-9 | オフライン遷移・未同期保存キュー・オンライン復帰同期・409 競合退避 | E2E | オフライン再読み込み (`AuthOfflineCached`)・別文書救出ボタンは一部手動 |
| MT-10 | 任意 2 リビジョン比較 UI・競合時の 3-way マージ手動解決（`ChooseCustom` 含む） | API + E2E | — |
| MT-11 | サブディレクトリ配置 URL 疎通・`.sqlite3` 直接アクセス遮断・`ALLOW_REGISTRATION=false` 確認 | API + E2E | バンドル生成・`setup.sh` 展開自体は対象外 |
| MT-12 | 51 件超のページネーション（「さらに読み込む」）・ソート順切替 | API + E2E | ソート順切替は API 層で検証（UI ソートセレクト切替は一部手動） |
| MT-13 | 表示設定（ダークモード・文字サイズ永続化） | E2E | Markdown 入力補助バー・ローカル日時表示は一部手動 |
| MT-14 | 全文書一括エクスポート・複数ファイルインポート・拡張設定永続化 | E2E | ゴミ箱一括操作は一部手動（整理パネルのフォルダ/タグ独自候補 UI は MT-50 で E2E カバー済み） |
| MT-16 | `/api/health` の `registration_enabled` とログイン画面タブ連動 | API + E2E | クローズド運用時の管理 CLI 操作は対象外 |
| MT-17 | アカウント設定（表示名変更・パスワード変更と他端末失効・全端末ログアウト） | API + E2E | 既存アカウントモード時はパスワード保護のためスキップ |
| MT-18 | セキュリティヘッダ（厳格 API CSP / Web App CSP［Trusted Types 含む］/ `Permissions-Policy` / `X-Content-Type-Options` / `X-Frame-Options` / `Referrer-Policy`）・ETag 304・レート制限 429・実ブラウザでの Trusted Types 違反ゼロ＆シンク遮断確認（`12-client-pwa-security.spec.mjs`） | API + E2E | 429 検証は `--include-rate-limit` でオプトイン。バックアップ/`journal_mode` は対象外 |
| MT-20 | マルチタブ同時編集通知・`Idempotency-Key` 冪等作成・`base_updated_at` 楽観ロック・ゴミ箱 409 | API + E2E | 複数 404 孤立ドラフト・オフライン認証 UI 制御は一部手動 |
| MT-21 | モバイルオーバーフローメニュー・狭幅 `ModeSplit` フォールバック・ダークモード `theme-color` 動的更新 | E2E | 実機ソフトキーボードのフォーカス維持は対象外 |
| MT-22 | 未変更時 `Ctrl+S` ガード・フィルタ解除 | E2E | 括弧自動閉じ・モーダル `Escape`・保存して移動・検索クリア自動再検索は一部手動 |
| MT-23 | TOC アンカーリンク・GFM 1 ハイフンテーブル・オートリンク・コマンドパレット実行 | E2E | 選択範囲限定実行・スクロール位置維持は一部手動 |
| MT-24 | `CSP form-action 'self'` 確認 | API | HSTS 設定・バンドル・管理 CLI・不正生 TCP 送信は対象外 |
| MT-25 | オフラインローカルログアウト確認モーダル（キャンセル・確定） | E2E | 未保存インポート保護・二段デバウンス離脱フラッシュは一部手動 |
| MT-26 | オフライン遷移時の認証 UI 制御（一部） | E2E | オフラインインポート (`local-*`)・9 件超キャッシュ検索・SW 更新キャンセルは一部手動 |
| MT-27 | 3-way マージ (`ChooseCustom` 末尾改行補完・メタデータ BASE 表示) | E2E | 連続 409 再マージ・ゴミ箱化済み文書へのマージ抑止は一部手動 |
| MT-30 | 見出し `tt-md-h-` プレフィックス・相対リンク別タブ・日本語 Markdown・未保存削除確認・コマンドパレット操作 | E2E | 検索ショートカット (`F3`/`Cmd+G`)・上限 `10000+`・フォーカストラップは一部手動 |
| MT-31 | 文書未選択時の拡張設定・永続化・`MarkdownFormatter` (`#タグ` 保護)・`messages.js` 配信確認 | API + E2E | 選択末尾空行保護・`__TAMATSUZURA_BOOT_MESSAGES__` 上書きは一部手動 |
| MT-34 | 未同期ローカル文書削除表示・確認モーダル | E2E | マルチタブ論理削除時の競合保護は一部手動 |
| MT-35 | 一覧フィルタ（タグ・並び順 2 セレクト）の横はみ出し確認 | E2E | 無変更拡張実行時のカーソル維持・実機画面回転キーボード検知は一部手動 |
| MT-36 | 未閉じ `<!--` 保護・loose リスト描画・引用内見出し含む TOC リンク一致 | E2E | — |
| MT-38 | 文書ごとの一意 URL 同期・直リンク再読み込み・未ログイン後自動オープン・別ユーザー拒否・戻る／進む（未保存ガード・TOC 非衝突）・SPA フォールバック境界 | API + E2E | オフライン直リンク起動・`local-*` 昇格 URL 追従・Apache CGI 実機展開はユニットテストおよび一部手動で補完 |
| MT-39 | 小型画面向けコンパクトレイアウト設定（自動／標準／コンパクト）・上部メニュー 1 行圧縮・Markdown 補助バー折りたたみと永続化・PC 広幅 2 ペイン整合 | E2E | 実機ソフトキーボード展開下でのフォーカス非クローズ・異常バッジ複合時の実機表示は一部手動 |
| MT-40 | エディタ下段ステータスバー・拡張クイックバーの既定 1 行折りたたみ・1 行横スクロール展開とコマンド実行・開閉永続化・標準モード 44px 維持・PC 広幅整合 | E2E | 実機ソフトキーボード展開時の非表示復帰・表示可能コマンド 0 件／ゴミ箱無効化の視覚確認はユニットテストおよび一部手動で補完 |
| MT-41 | スマートフォン片手操作向けボトム操作バー（右手／左手ミラー・上向きメニュー・Undo 履歴維持）・本文フォーカス限定 1 行キーボードアクセサリバー・`¶` 再展開・標準 44px×320px・永続化・PC 広幅不変 | E2E | Android Chrome / iOS Safari 実機ソフトキーボードのフレーム追従・変換候補バー近傍の操作感・`safe-area-inset-bottom` は一部手動 |
| MT-43 | 文書ごとのカーソル・スクロール位置の自動記憶と復元（文書切替・即時リロード・ディープリンク・本文短縮クランプ・オフライン・ユーザー分離・モバイルタッチ非自動フォーカス） | E2E | Android Chrome / iOS Safari 実機でのソフトキーボード非自動展開およびタップ再開の体感確認は一部手動 |
| MT-44 | 標準キーボードショートカット（Google ドキュメント準拠の装飾トグル・見出し 0〜6・リスト・引用・字下げ／字上げ・ルビ／傍点・Undo/Redo・保存・プレビュー切替・コマンドパレット `Ctrl+Shift+P`・ヘルプ `Ctrl+/`、狭幅 360px ＆ `PaneList` ガード含む） | E2E | macOS 実機（`⌘`/`⌥` 表記・`Ctrl+K` 非奪取・ブラウザ予約キー）、JIS 配列実機、日本語 IME 変換中ガードは一部手動 |
| MT-45 | PC ブラウザ向けショートカットキーカスタマイズ（標準 30 操作変更・無効化・競合上書き・禁止キー拒否・拡張コマンド割り当て・旧既定キー非残留・`Tab` 固定維持・通常打鍵時 `querySelector` 0 回・リロード永続化・一括リセット・モバイル狭幅タッチ閲覧専用） | E2E | マルチタブ設定同期・macOS 実機（`⌘`/`⌥`・`Option+Shift` 保護）・JIS 配列実機・日本語 IME 変換中保護はユニットテストおよび一部手動で補完 |
| MT-46 | サーバセキュリティ強化の一部（厳格 API CSP vs Web App CSP［Trusted Types 含む］・`Permissions-Policy`・`/.htaccess`/`/.env`/`/api.cgi` 遮断・ネスト JSON 400） | API + E2E | Apache 実機 HTTP→HTTPS リダイレクト・パーセントエンコード `/%61pi.cgi`・ヘッダ重複目視・`setup.sh` ステージング・Docker 非 `root`／`127.0.0.1` 公開・管理 CLI 実機は手動 |
| MT-47 | IndexedDB `DB_VERSION = 10` v5/v7/v8/v9→v10 無損失複合主キー＆独立ストア移行（`cached_docs`＋`cached_doc_bodies`・`doc_view_modes`・`doc_undo_histories`・`cached_templates`・`user_local_state` 含む）・複合キー分離・ログアウト／全端末失効／オフラインローカルログアウト全量消去（保留タイマー再書き戻しなし）・オフライン認証期限切れ拒否（`12-client-pwa-security.spec.mjs`） | E2E | 既存アカウントモード時は他セッション保護のため全端末失効をスキップ。401 セッション失効時の未保存ドラフト保持＋`cached_docs`/`cached_doc_bodies`/`doc_undo_histories` 消去はクライアント単体テストおよび一部手動で補完 |
| MT-48 | マルチタブ認証切替 (`TabAuthStateChanged`)・`X-TamaTsuzura-User-Id` 不一致リセット・SW App Shell アローリスト／クエリ・非シェル・`/api/*`・`/api.cgi/*` 非キャッシュ・TOC ラベルエスケープ・Trusted Types（`require-trusted-types-for 'script'` / `trusted-types tamatsuzura-sw`）強制下での起動／SW 登録／CodeMirror 6 編集／Markdown プレビュー違反ゼロ＆生 `innerHTML`／未許可・重複ポリシー遮断（`12-client-pwa-security.spec.mjs`） | E2E | App Shell 資産への `Cache-Control: no-store` / `private` / `Set-Cookie` 拒否・サブディレクトリ配置時の旧 M18〜M32 裸パス SW 更新デッドロック解消＆無ノイズ自動移行（`SW_ALLOW_LEGACY_BARE_SCOPE` 含む）・`visibilitychange` バックグラウンド再検証・長大病的見出し入力はユニットテスト（`sw.test.mjs` / `Spec.hs`）および一部手動で補完 |
| MT-49 | 文書一覧リンク化（通常・ゴミ箱文書の `<a href>`・`draggable=false`・`aria-current="page"`）・通常クリック SPA 遷移／未保存確認維持・修飾キー＋クリック別タブオープン＆元タブ非遷移・未同期 `local-*` ボタン維持→同期昇格後リンク化・モバイル狭幅タップ SPA（`13-document-list-links.spec.mjs`） | E2E | PC の右クリックメニュー／中クリック実機操作、iOS Safari / Android Chrome 実機長押し「新しいタブで開く」、PWA スタンドアロン実機およびサブディレクトリ実機展開はユニットテスト（`Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-50 | 整理パネルの独自インライン候補チップ UI（`<datalist>` 撤去・`label htmlFor`・フォルダ／タグのワンタップ選択／解除・大文字小文字無視部分一致絞り込み・2 個目以降タグ補完・自由入力保存永続化・ゴミ箱読み取り専用非表示・モバイル 360×640 タッチ＆横溢れゼロ）（`14-metadata-suggestions.spec.mjs`） | E2E | iOS Safari / Android Chrome / Firefox for Android 実機のソフトキーボード展開下でのスクロール・タップ体感およびダーク／コンパクト・大量候補スクロールの視覚確認は一部手動 |
| MT-51 | 正常系メッセージのフローティング・トースト化と通知分類（保存時レイアウトシフトゼロ・`aria-live="polite"`・約 3.5 秒自動消去・ホバー一時停止＆離脱再開・`×`/本体/`Escape` 即時クローズ・モーダル優先 `Escape`・マルチタブ更新スティッキートースト非自動消去・モバイル 360×640 ボトム操作バー非干渉＆タップ消去）（`15-toast-notifications.spec.mjs`） | E2E | iOS Safari / Android Chrome 実機のソフトキーボード展開＋`visualViewport` パン時の表示位置・キーボード非クローズタップ・キーボードフォーカス一時停止・ダーク／コンパクト／`prefers-reduced-motion` の視覚確認は一部手動 |
| MT-52 | デプロイバージョン・更新日時・Service Worker 稼働状態の確認モーダル（`/api/system/version` の未認証 401 保護・`/api/health` 非露出・未ログイン時の「表示」パネル→モーダル起動＆API 非送信・認証済み `/api/system/version` 取得＆不一致警告・手動「更新を確認」ボタン・`Escape`／閉じるボタン・モバイル 360×640 横溢れゼロ）（API + `16-version-info.spec.mjs`） | API + E2E | HTTPS 実稼働環境での Service Worker 待機更新検出→更新バナー連動、オフライン実機表示、およびダークモードの視覚確認はユニットテスト（`sw.test.mjs` / `browser-bridge.test.mjs` / `Spec.hs`）および一部手動で補完 |
| MT-53 | 文書一覧画面（サイドバー）のコンパクト表示と検索／フィルタ折りたたみ（360×640・320×568 タッチ環境での上部クローム圧縮・既定折りたたみ・展開／適用中件数バッジ／解除導線・ゴミ箱一覧圧縮・`data-keyboard-open` 時上部退避・標準モード 44px 復帰・PC 広幅整合［M61 既定折りたたみ＋明示コンパクト圧縮］・M34 リンク互換）（`17-compact-document-list.spec.mjs`） | E2E | Android Chrome / iOS Safari 実機のソフトキーボード展開時のスクロール体感およびダークモードの視覚確認は一部手動 |
| MT-54 | ヘッダメニュー・表示設定バー・通知バナー・認証画面等のコンパクト表示（M38 `.tt-version-trigger-btn` 高さ整合・オーバーフローメニュー・ゴミ箱閲覧専用バナー・トースト・新規登録／ログイン認証カード・360px/320px プレビュー余白圧縮・標準モード 44px 復帰）（`18-compact-menus-banners-auth.spec.mjs`） | E2E | ノッチ実機での SW 更新バナー `safe-area-inset-top`・同期競合 4 ボタンバナー・オフライン時 `.tt-user-pill`・ダークモードの視覚確認は一部手動 |
| MT-55 | エディタ内 4 サブパネル（検索・置換、整理、拡張機能管理・パラメータセレクト、リビジョン履歴・2版比較）の 360×640 / 320×568 タッチコンパクト表示・横溢れゼロ・標準モード 44px 復帰（`19-compact-editor-subpanels.spec.mjs`） | E2E | 実機ソフトキーボード展開時の検索パネル `max-height` 追従およびダークモードの視覚確認は一部手動 |
| MT-56 | モーダル画面群（バージョン情報・アカウント設定・ショートカット・コマンドパレット・形式変換出力・未保存確認・3-way 競合マージ）の 360×640 / 320×568 タッチコンパクト表示・内側幅拡大・横溢れゼロ・標準モード 44px 復帰（`20-compact-modals.spec.mjs`） | E2E | 実機ソフトキーボード展開時のコマンドパレット候補スクロールおよびダークモードの視覚確認は一部手動 |
| MT-57 | キーボードマクロ（Markdown・プレーンテキスト双方でのショートカット完結録画・1 回／回数指定／末尾まで繰り返し再生・単一 Undo・検索移動折り返し停止・同梱 Haskell 拡張コマンド協調再生・停滞停止・複数スロット保存／改名／切替／削除＆リロード永続化・M31 カスタムショートカット連携・M33 ログアウト IndexedDB 消去・360×640/320×568 コンパクト UI＆M28 ボトム操作バー非干渉・標準 44px 復帰）（`21-keyboard-macros.spec.mjs`） | E2E | `ModeSplit` 分割表示のプレビュー連動・日本語 IME 変換確定・Android EditContext・括弧自動補完実機打鍵・macOS 実機（`⌘⌥⇧R` / `⌘⌥Q` 予約保護）・マルチタブ同期およびダークモードの視覚確認はユニットテスト（`Spec.hs` / `macro-engine.test.mjs` / `shortcut-keymap.test.mjs`）および一部手動で補完 |
| MT-58 | パスワード入力フォームの表示／非表示切替オプション（認証画面ログイン・新規登録 2 欄＋アカウント設定パスワード変更 3 欄での個別切替、入力値維持、`spellcheck`/`autocorrect`/`autocapitalize`/`autocomplete`、`<label for>` フォーカス非誤発火、モード切替・モーダル閉鎖・送信時の自動非表示リセット、`Enter` 送信互換、360×640/320×568 コンパクト表示＆横溢れゼロ・標準 44px 復帰）（`22-password-visibility-toggle.spec.mjs`） | E2E | Microsoft Edge 実機での標準リビールボタン（`::-ms-reveal`）重複抑止、ダークモードの視覚確認、およびパスワード変更 200 成功時の実ブラウザ自動リセット（共有アカウント非破壊方針のため E2E では 401 経路を検証し 200 経路は `Spec.hs` 単体テストで網羅）は一部手動で補完 |
| MT-59 | エディタコア品質修正・GFM／コードブロックハイライト・プレビューコードコピー・PlainText ルビ/傍点解禁・マクロ回帰修正・`#anchor` 正規化／250 ブロック超自動展開ジャンプ・オーバーフロー `Escape` 閉鎖＆フォーカス復元・フィルタ中ゴミ箱一括文言・`@media print` 複数ページ／ダークモード白紙化印刷（`23-m45-editor-polish-and-print.spec.mjs`） | E2E | 実ブラウザの印刷プレビュー（PDF ページ分割目視）・スタンドアロン HTML の OS ダークモード印刷・非 QWERTY 物理配列・オフライン `folder`/`tags` 検索実機操作・Safari クリップボードフォールバック体感は単体テスト（`Spec.hs` / `browser-bridge.test.mjs` / `shortcut-keymap.test.mjs`）および一部手動で補完 |
| MT-60 | 執筆統計の拡充（選択文字数・サロゲートペア対応 Unicode 実文字数・空白/ルビ/傍点除外純本文文字数・400 字詰め原稿用紙換算・推定読了時間・文書別目標文字数設定＆IndexedDB リロード永続化・`Escape` 優先閉鎖）と形式変換モーダルクリップボードコピー（なろう／HTML 変換コピー・失敗時エラーバナー・360×640/320×568 コンパクト＆標準 44px 復帰）（`24-m46-writing-stats-and-export-copy.spec.mjs`） | E2E | M28 下部操作バー展開＋実機ソフトキーボード表示中のポップオーバー追従、ダークモード／`@media print` 抑止目視、および iOS Safari `<textarea>` クリップボードフォールバック体感は単体テスト（`Spec.hs` / `browser-bridge.test.mjs` / `macro-engine.test.mjs`）および一部手動で補完 |
| MT-61 | ライブアウトラインパネル（階層表示・現在カーソル見出し追従・Undo 履歴非破壊・`Ctrl+Alt+O` ショートカット・250 ブロック超プレビューの遅延展開＆先頭見出し保護・引用見出し重複スラグ整合）、コード折りたたみ（見出し／フェンスドコードブロック単体ガタークリック・`…` 展開＆フォーカス維持・全折畳／全展開・折りたたみ内見出しへのアウトラインジャンプ自動展開）、不可視文字可視化トグル（全角／半角スペース・タブ・行末空白・改行・折りたたみ境界・リロード永続化・PlainText 挙動）、および 360×640/320×568 コンパクト・標準 44px・M28 ボトム操作バー非干渉（`25-m47-outline-folding-invisibles.spec.mjs`） | E2E | ダークモード時の不可視文字・アウトライン視覚コントラスト目視、macOS 実機 `Cmd+Option+O`（`ø`）打鍵、実機ソフトキーボード展開時のアウトライン最大高さ追従、および `@media print` 抑止目視は単体テスト（`Spec.hs` / `editor-extensions.test.mjs` / `shortcut-keymap.test.mjs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-62 | 執筆表示カスタマイズ拡充（詳細設定アコーディオン・文字サイズ＆プレビュー連動・書体・行間・読書幅・行番号・折り返し・タイプライタースクロールとリロード永続化）、集中（Zen）モード（ツールバー＆`Ctrl+Alt+Z` 切替・Undo 履歴維持・検索パネル非重複・`Escape` 最低優先順位・常時解除ボタン）、PC サイドバー折りたたみ＆永続化、分割ペイン幅ドラッグ／キーボード／ダブルクリック 50:50 リセット、AST `data-source-line` 双方向スクロール同期（ON/OFF・反復ループ抑止）＆プレビュークリックジャンプ（コピーボタン非誤爆）、および 360×640/320×568 コンパクト＆標準 44px（`26-m48-display-zen-split-sync.spec.mjs`） | E2E | macOS 実機 `Cmd+Option+Z`（`Ω`）打鍵、マウスドラッグ選択中のタイプライタースクロール非干渉体感、ダークモード視覚コントラスト、および Zen／読書幅／分割時の `@media print` 印刷プレビュー目視は単体テスト（`Spec.hs` / `editor-extensions.test.mjs` / `browser-bridge.test.mjs` / `shortcut-keymap.test.mjs`）および一部手動で補完 |
| MT-63 | 縦書きプレビュー表示（`writing-mode: vertical-rl` 切替＆リロード永続化・ルビ／傍点・2 桁数字＆`!?`/`!!` の縦中横 `<span class="tt-md-tcy">` と除外ルール・水平コード／テーブルアイランド・PC 縦ホイール→右→左横スクロール補助・縦書き読書幅上限・ダークモード＆`@media print` エミュレーション・`ModeSplit` 同期自動一時停止＆クリックジャンプ維持・横書き復帰時復元）、縦書きスタンドアロン HTML ダウンロード＆実ブラウザ描画／ダーク印刷コントラスト検証、および 360×640/320×568 モバイル非崩壊＆標準 44px（`27-m49-vertical-preview-and-html-export.spec.mjs`） | E2E | Safari / iOS 実機での縦書きタッチ慣性スクロール体感・縦書き複数ページ印刷プレビュー、および長い水平アイランド上での実マウスホイール切替体感は単体テスト（`Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-64 | 文書クイックスイッチャー（`Ctrl+Alt+K` / ヘッダ・一覧・空エディタ導線・タイトル／フォルダ／タグ複数語ファジー検索・MRU 優先表示・IME 変換中保護・`ArrowDown`/`ArrowUp`/`Enter`/`Escape`・未保存確認・オフライン切替・M25 URL 同期）および拡張コマンドパレット（文書未選択時＆モバイル一覧起動・全 33 アプリ操作［縦書き／アウトライン／テーマ／印刷スタブ／ピン留め／複製／復元・ZIP／保存前差分確認 等］・同梱拡張・個別マクロスロット直接実行＆MRU・無効コマンド保護・WAI-ARIA 1.2 combobox/listbox・360×640/320×568 コンパクト＆標準 44px）（`28-m50-quick-switcher-and-command-palette.spec.mjs`） | E2E | macOS 実機での `Cmd+Option+K`（`˚`/``）打鍵・スクリーンリーダー読み上げ実機確認・実ブラウザ印刷ダイアログ目視、およびダークモード視覚確認は単体テスト（`Spec.hs` / `shortcut-keymap.test.mjs` / `macro-engine.test.mjs`）および一部手動で補完 |
| MT-65 | ピン留め（`PUT /api/documents/{id}/pin` 200/409・リビジョン／`updated_at` 維持・全 6 並び順でのピン優先・リロード永続化・未保存編集非破壊・ゴミ箱自動解除＆所有者分離）、折りたたみフォルダ階層ツリー（**絞込** 展開後の `GET /api/folders?status=...`・中間親補完＆件数合算・展開/折りたたみ・`includeSubfolders` 連動・`unfoldered=true` 未分類フィルタ・重複フォルダ `<select>` 廃止・400 競合・ゴミ箱タブ件数連動）、文書複製（サイドバー／ツールバー／コマンドパレット・未保存確認ガード・`is_pinned=false`・オンライン／オフライン複製→自動同期）、および 360×640/320×568 コンパクト＆標準 44px（API + `29-m51-pin-folder-tree-duplicate.spec.mjs`） | API + E2E | 既存 v7 SQLite DB の実機アップグレード・オフライン時ピン切替→3-way 競合マージ（`MetaFieldPinned`）実ブラウザ操作・マルチタブ `TabDocPinned` 実機確認・ダークモード視覚確認は単体テスト（`StorageSpec.hs` / `ApiSpec.hs` / `Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-66 | フォルダ階層付き ZIP 一括エクスポート（`tamatsuzura-archive-*.zip` 実バイナリ展開・UTF-8 フラグ `0x0800`・日本語入れ子フォルダ・同名 `-2.md` 連番化・YAML Frontmatter・全稼働中文書／現在絞込条件切替・コマンドパレット起動）、JSON バックアップ出力→復元インポート往復（既存 `一括保存` 維持・未知バージョン拒否・事前プレビュー・モーダル再オープン再取得・`SkipDuplicate`／`CreateAll` での `is_pinned`/フォルダ/タグ/形式/本文一致）、および 360×640/320×568 コンパクト＆標準 44px（`30-m52-backup-restore-and-zip-export.spec.mjs`） | E2E | 共有ホスティング実機クォータ（403/413）中断、オフライン ZIP 出力／`local-*` バックアップ復元→自動同期、実行中キャンセルおよびダークモード視覚確認は単体テスト（`Spec.hs` / `zip-writer.test.mjs`）および一部手動で補完 |
| MT-67 | 保存前差分確認モーダル（オンライン／オフライン直接保存・メタデータ差分・`+N/-M`・コンテキスト `0`／全文切替・コマンドパレット起動）、日本語文字／ASCII 単語インライン `<mark>` ハイライト、広幅 Side-by-Side／Unified 切替＆旧新行番号ガター、2 版比較 `GET /revisions/compare?context=0..50`（境界 `0`/`10`/`50`/`-1`/`51` 検証含む）、409 競合 3-way マージインライン強調、および PC コンパクト／モバイル 360×640・320×568 自動 Unified フォールバック＆標準 44px（API + `31-m53-diff-before-save-inline-and-sbs.spec.mjs`） | API + E2E | 極端に長い単一行（4,096 文字超）や 300 ペア超での行単位フォールバック・大量差分「すべて表示」展開、およびダークモードでのインライン強調コントラスト目視確認は単体テスト（`common/test/Spec.hs` / `client/test/Spec.hs`）および一部手動で補完 |
| MT-68 | ユーザー設定・ショートカット・マクロ・カーソル位置のマルチ端末サーバ同期（`GET/PUT /api/me/preferences` 401/403/409/413・16 KiB 超正常 PUT・`GET/PUT /api/me/cursors` LWW バッチ・所有者分離・文書完全削除カスケード・`X-TamaTsuzura-User-Id`・`no-store`）、未ログインゲスト表示 FOUC 維持、2 ブラウザ（PC 1280×860＋モバイル 360×640 タッチ）間同期と端末固有 8 項目非汚染、表示設定の端末独立化（`この端末のみ`）＆手動同期、マクロ／ショートカット JSON 入出力往復＆不正／種別不一致拒否、M33 ログアウト全消去＆ゲスト基準復帰、および 360px/320px 横溢れゼロ＆標準 44px（API + `32-m54-preferences-and-cursor-sync.spec.mjs`） | API + E2E | 既存 v8 SQLite DB 実機マイグレーション・`tamatsuzura-admin delete-user` カスケード・2 端末同時オフライン編集の 409 自動 3-way マージ・256 KiB 超過ファイル拒否（ブラウザ側）およびダークモード視覚確認は単体テスト（`StorageSpec.hs` / `AuthApiSpec.hs` / `client/test/Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-69 | 12 桁コンテンツハッシュ付き minified/事前圧縮アセット（`.br`/`.gz`）配信、`Accept-Encoding` ネゴシエーション（`br` / `br;q=0, gzip` / `identity`）・`Vary: Accept-Encoding`・`Cache-Control: public, max-age=31536000, immutable`・`application/wasm`・`index.html`/`sw.js` `no-cache` 維持、SW プリキャッシュ＆差分再利用構造確認、起動 503 失敗／起動タイムアウト／実行時 `WebAssembly.RuntimeError` クラッシュ自己復旧 UI（IndexedDB ドラフト保護案内・44px タッチターゲット・360px ゼロ横溢れ・再読み込み／キャッシュ消去復帰）、および M38 バージョン情報モーダル「キャッシュを再構築」（インライン確認・未保存警告・オフライン遮断・320px コンパクト・リロード前 IndexedDB ドラフト確定＆保持）（API + `33-m55-delivery-and-boot-recovery.spec.mjs`） | API + E2E | Apache 実共有ホスティングでの `mod_rewrite` + `mod_headers` 二重圧縮非発生確認・iOS Safari 実機での起動メモリ削減体感および低速回線での進捗バー目視確認は単体テスト（`StaticSpec.hs` / `sw.test.mjs` / `boot-recovery.test.mjs` / `browser-bridge.test.mjs` / `Spec.hs`）・`setup.sh --dry-run` および一部手動で補完 |
| MT-70 | ブラウザタブタイトル（`document.title`）への開いている文書タイトル同期（未ログイン／未選択／ゴミ箱移動後／ログアウト後／狭幅 360×640 モバイル一覧復帰時の `TamaTsuzura` 復帰、無題時 `無題 - TamaTsuzura`、未保存変更時の先頭 `* ` 付与とタイトル入力中における保存済みタイトル維持、保存後の新タイトル反映、一覧切替・戻る／進む・リロード追従、およびゴミ箱文書閲覧時の `* ` なし表示）（`34-m58-browser-tab-title.spec.mjs`） | E2E | 複数ブラウザタブを並べた際のブラウザタブバー上の視覚判別、およびマルチタブ同期・過去リビジョン復元・3-way マージ保存・オフライン保存・401 失効経路はクライアント単体テスト（`Spec.hs`）および一部手動で補完 |
| MT-71 | Markdown タスクリストのチェックボックス状態視認性向上（ライト／ダーク／印刷エミュレーションでのグリーン系チェック済み＋白チェック・未チェック枠線・完了本文トーンダウン［取り消し線なし・入れ子未完了サブタスク／通常子項目非波及］・完了タスク内インラインコード視認性・文字サイズ比例スケーリング・`ModeSplit` リアルタイム切替・縦書き `vertical-rl` 直立中央揃え・横書き／縦書きスタンドアロン HTML 出力実描画［ライト／OS ダーク／印刷］・狭幅 360×640 ゼロ横溢れ）（`35-m59-markdown-task-checkbox-visibility.spec.mjs`） | E2E | 実ブラウザ印刷ダイアログ／モノクロ印刷目視、iOS Safari 実機での `::before` 描画体感、および Windows ハイコントラストモード（`forced-colors: active`）実機確認は単体テスト（`Spec.hs`）および一部手動で補完 |
| MT-72 | サイドバー文書行のピン留めアイコン化・重複表示解消と行メニュー導入（未ピン留め行の右側 `…` アイコン単独配置・ピン留め時の左側アクセント色＋`…` 左隣ピン SVG アイコン直接解除・冗長「ピン留め」バッジ不在・メニュー内アイコン付き「ピン留め／ピン解除」「複製」・WAI-ARIA `role="menuitem"` 準拠・末尾行上方向展開と非見切れ・`Escape` 閉鎖＆フォーカス復元／外側クリック閉鎖・クイックスイッチャーピンバッジ維持・ツールバー SVG ピンアイコン・ダークモード・360×640/320×568 コンパクト＆標準 44px）（`36-m60-sidebar-pin-icon-and-row-menu.spec.mjs`） | E2E | Windows ハイコントラストモード（`forced-colors: active`）および実機タッチ長押し操作の視覚・体感確認は単体テスト（`Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-73 | サイドバー上部・フィルタ＆フォルダ階層ツリーの折りたたみと一覧表示領域の拡張（PC 1280×800・1280×720 での既定折りたたみ・スリム上部クローム・一覧ヘッダ 1 行収まり・広い一覧表示領域、展開時のタグ／並び順 2 セレクト 1 行化＆重複フォルダ `<select>` 廃止＆`role="tree"` 階層ツリー、折りたたみ中の件数バッジ・`role="group"` サマリチップ［`text-overflow: ellipsis`＋フルパス `title`］・`配下フォルダも含む`・直接 `解除`・ルート未分類チップ、1280×560 短縦展開時の一覧最小高さ保証、ダークモード、モバイル 360×640/320×568 コンパクト＆標準 44px）（`37-m61-sidebar-filter-collapse-and-space.spec.mjs`） | E2E | Windows ハイコントラストモード（`forced-colors: active`）でのアクティブトグル・件数バッジ・サマリチップ枠線の視覚確認および実機 OS 文字拡大時の表示確認は単体テスト（`Spec.hs`）および一部手動で補完 |
| MT-74 | 文書ごとの Markdown プレビュー状態ローカル記憶（IndexedDB `DB_VERSION = 10` `doc_view_modes` への文書別 `edit`/`split`/`preview` 明示切替記憶・未記憶文書 `ModeEdit` 既定・文書切替／リロード／URL 直接アクセス／戻る進む復元・サーバ DB 非保存＆別ブラウザ独立検証・プレーンテキスト経由／形式一時変更／狭幅縮小→再拡大の `ModeSplit` 記憶非破壊・詳細表示設定の端末ローカル ON/OFF［`記憶する`／`常に編集`］＆非破壊復元・オフライン切替復元・モバイル 360×640 タッチでの閲覧＆編集記憶／`ModeSplit` 安全フォールバック／横溢れゼロ・ログアウト時 `doc_view_modes` 全消去＋`rememberDocViewMode` 保持）（`38-m62-doc-preview-mode-persistence.spec.mjs`） | E2E | インストール済み PWA 実機（iOS Safari 独立ストレージ vs PC/Android Chrome ストレージ共有）、320×568・標準 44px・ダークモード視覚確認、マルチタブ `TabDocViewModeUpdated`、`local-*` 仮 ID 昇格 rename、上限 500 件 LRU 整理、完全削除／一括空にする掃除、および 401 失効経路は単体テスト（`browser-bridge.test.mjs` / `Spec.hs`）および一部手動で補完 |
| MT-75 | 印刷 250 ブロック全展開・日本語 IME 括弧補完・マルチカーソル一貫化＆ステータスバー `N箇所` 表示・PlainText インデント・Markdown 境界修正（`39-m63-quality-and-accessibility.spec.mjs`） | E2E | 日本語 IME（PC / Android Chrome EditContext）実機変換確定、および 300 段落実ブラウザ印刷プレビュー PDF 目視確認は単体テスト（`editor-extensions.test.mjs` / `markdown-edit.test.mjs` / `Spec.hs`）および一部手動で補完 |
| MT-76 | ゴミ箱タグ絞り込み（`GET /api/tags?status=trashed`）・`削除:` 日時表示・`deleted_desc`/`deleted_asc` 並び順切替と通常一覧復帰リセット・ショートカット個別リセット競合確認＆一括リセット確認バー・`text-transform` 全角英数変換のコード／URL／行頭字下げ保護＆動的文字数トースト（`39-m63-quality-and-accessibility.spec.mjs`・`11`/`21`/`32` 更新含む） | E2E | 複数ファイルインポートの失敗ファイル名表示・IndexedDB 所有者分離エビクション・一時通信断（`navigator.onLine === true`）後の指数バックオフ自動復帰および `localStorage` 同期ロックハートビートは単体テスト（`ApiSpec.hs` / `Spec.hs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-77 | CSS Variables 単一ソースによるライト／明示ダーク／OS ダーク／`@media print` 配色切替・検索選択ハイライト WCAG AA（`>= 4.5:1`）コントラスト・`prefers-reduced-motion: reduce` 抑止・キーボード操作（スキップリンク・`tablist`・`role="tree"`・折りたたみガターマーカー `Enter`/`Space`）・モバイル 360×640 コンパクト 24px 最小タッチターゲット（`39-m63-quality-and-accessibility.spec.mjs`） | E2E | `prefers-contrast: more` の実機視覚確認およびスクリーンリーダー読み上げ実機確認は単体テスト（`Spec.hs` / `browser-bridge.test.mjs` / `editor-modules.test.mjs`）および一部手動で補完 |
| MT-78 / MT-79 / MT-80 | M64 性能最適化統合検証：`preload`/`modulepreload` ヒント（ZIP チャンク遅延ロード除外）・並列起動・未使用プリロード警告ゼロ・IndexedDB `DB_VERSION = 10` v7/v8→v10 ストリーミング分離移行（`cached_docs` 軽量メタ＋`cached_doc_bodies` 本文分離＋`cached_templates`/`user_local_state` 分離）・`lastAccessedAt` 更新・オフライン本文検索＆オープン、カーソル連続移動・検索キャッシュ二分探索（`45件`→`N / 45`）・`ModeSplit` スクロール同期・`ModeEdit` デバウンスアウトライン・`.tt-modals` 限定フォーカストラップ、および SQLite v10 O(1) 使用量カウンタ下の文書 CRUD／ゴミ箱／復元／完全削除往復（`40-m64-performance-and-idb-split.spec.mjs`・`12`/`32`/`38` 更新含む） | E2E | Apache CGI サブディレクトリ配置での `setup.sh` `preload`/`modulepreload` 実展開、v9→v10 DB 実機移行、`tamatsuzura-admin recalculate-storage` 修復、およびシンボリックリンク経由 Warp 配信は単体テスト（`StorageSpec.hs` / `AuthStorageSpec.hs` / `StaticSpec.hs` / `build-assets.test.mjs` / `browser-bridge.test.mjs`）および一部手動で補完 |
| MT-81 / MT-82 / MT-83 | M65 全文検索（FTS5）・高度な横断検索・文書クイックジャンプ統合検証：SQLite FTS5 `trigram`（3 文字以上日本語部分一致）＋1〜2 文字 `LIKE` フォールバック・複数語 AND／フレーズ／除外（`-term`）・複数タグ AND/OR・`untagged`/`format`/`pinned` フィルタ・デバウンス検索、`search_matches` スニペット／一致件数／クリック時エディタ検索連携＆先頭ヒット行ジャンプ、保存済み検索（スマートビュー、未保存時 M61 折りたたみ維持・保存／適用／リロード永続化／削除・M54 設定同期）、`ModePreview` プレビュー内検索（`Ctrl+F`・`<mark>` ハイライト・250 ブロック超自動展開・`ModeEdit` 引き継ぎ・`Escape`）、クイックスイッチャー全件カバレッジ（サイドバーフィルタ外文書検索・一致ハイライト・MRU IndexedDB リロード永続化）、パレット `@` 見出し／`:` 行番号／`>` コマンド切替、およびステータスバー行・列ボタンクリック行ジャンプ（モバイル 360px ゼロ横溢れ含む）（API + `41-m65-fts5-search-and-quick-jump.spec.mjs`） | API + E2E | 既存 v10 SQLite DB 実機移行、オフライン状態でのスニペット＆一致行ジャンプ実ブラウザ操作、縦書きプレビュー内検索／ダークモード／`forced-colors: active` の視覚確認、および全角記号（`＠`/`：`）実 IME 入力は単体テスト（`Common/Search`・`StorageSpec.hs`・`ApiSpec.hs`・`client/test/Spec.hs`・`editor-modules.test.mjs`）および一部手動で補完 |
| MT-84 / MT-85 / MT-86 | M66 文書一括操作・フォルダ／タグ管理・ZIP／Frontmatter ＆ D&D インポート・文書テンプレート統合検証：`POST /api/documents/batch`（フォルダ移動・タグ追加／削除・ピン切替・ゴミ箱移動・復元・完全削除・CSRF 403）・`POST /api/folders/rename`（子孫パス書換）・`POST /api/folders/delete`（ルート退避／ゴミ箱移動）・`GET /api/tags`（`tag_counts`）・`POST /api/tags/rename`・`POST /api/tags/delete`（スラッシュ／カンマ含むタグ対応）、複数選択一括操作バー・フォルダツリー行 `+` 直接新規作成／`…` 管理パネル・タグ管理パネル、ZIP／YAML Frontmatter 往復エクスポート＆インポート（`SkipDuplicate` / `CreateAll`）、通常 `.md` 任意 Frontmatter 復元（既定 OFF→ON 切替）、ワークスペースへの `.md` ドラッグ＆ドロップ取り込み、`GET/POST /api/templates`, `GET/PUT/DELETE /api/templates/{id}`（401/403/413/ETag 304/所有者分離 404）・テンプレートモーダル CRUD／現在文書取り込み／ライブ変数展開プレビュー（`{{date}}`・`{{datetime}}`・`{{title}}`）／新規作成・コマンドパレット直接実行・オフラインキャッシュ作成（読み取り専用抑止＋作成許可）・二段階削除、およびモバイル 360×640 `≡` メニュー起動＆ゼロ横溢れ（API + `42-m66-organize-import-templates.spec.mjs`） | API + E2E | 既存 v11 SQLite DB 実機移行、暗号化／ZIP bomb／パストラバーサル実ファイル読み込み、5 件超複数ファイル逐次インポート途中キャンセル・クォータ到達早期中断、未保存変更時の D&D／テンプレート作成確認モーダル、およびダークモード・`forced-colors: active` 視覚確認は単体テスト（`Common/Template`・`StorageSpec.hs`・`ApiSpec.hs`・`client/test/Spec.hs`・`zip-reader.test.mjs`・`file-transfer.test.mjs`）および一部手動で補完 |
| MT-87 / MT-88 / MT-89 | M67 Markdown プレビュー・日本語／小説執筆・縦書き・執筆統計・文書間リンク統合検証：PlainText 横書き／縦書き／分割プレビュー（ルビ・傍点・全角 `！？`／1 桁数字縦中横・縦書き段落字下げ＋会話文除外・M62 表示モード記憶整合）、拡張 Markdown（YAML Frontmatter カード・CJK ソフトブレイク抑止・脚注・コールアウト・参照リンク `title`・動的 `[TOC]`・コードブロック構文ハイライト `tt-syn-*`）、プレビュー上タスクリスト直接トグル、`Ctrl+Alt+9` タスク完了切替＆番号付きリスト自動リナンバリング、実本文執筆統計（Markdown 記法・URL・コメント除外・選択範囲原稿用紙換算・漢字率／会話文比率・読了速度 800 字/分永続化・アウトライン章別文字数）、形式変換モーダルライブプレビュー／なろう投稿サイト制限警告／リッチテキスト HTML コピー／前回設定永続化、`[[` 補完ポップアップ挿入、プレビュー `[[文書タイトル]]`・`/documents/<id>` SPA 遷移、および `GET /api/documents/{id}/backlinks`（401/404 所有者分離・ゴミ箱／復元・リビジョン復元追従＋オフラインキャッシュフォールバック・モバイル 360×640 ゼロ横溢れ）（API + `43-m67-markdown-novel-stats-backlinks.spec.mjs`・`10`/`24`/`27`/`35`/`38` 更新含む） | API + E2E | 既存 v12 SQLite DB 実機移行、IME 変換中 `[[` 補完抑止、スマートペースト（URL／TSV）実機クリップボード操作、スタンドアロン縦書き HTML 単体実ブラウザのホイール横スクロール＆印刷タイトル目視、およびダークモード・`forced-colors: active` 視覚確認は単体テスト（`Common/DocLink`・`Common/Ruby`・`StorageSpec.hs`・`ApiSpec.hs`・`client/test/Spec.hs`・`editor-assist.test.mjs`・`browser-bridge.test.mjs`）および一部手動で補完 |
| MT-90 / MT-91 | M68 リビジョン履歴・ドラフトセンター・3-way マージ高度化・オプトインアイドル自動保存・完全バックアップ統合検証：初回作成／保存前差分モーダルからのリビジョンメモ（`note`）・名前付きスナップショットラベル（`snapshot_label`）付与、`GET /api/documents/{id}/revisions` の変更行数（`added_lines`/`removed_lines`）・`named_only=true`・`q` 検索（`-除外`・`rN` 含む）、単一リビジョン詳細 `GET /revisions/{rev}?context=0..50`（境界 400 含む）、`PUT /revisions/{rev}/metadata`（CSRF 403・正常 200・制御文字 400・所有者分離 404・クリア・ゴミ箱 409）と履歴パネル内インライン編集、未保存ドラフトとの直接比較（`編集中と比較`）、未保存ガード付き過去版フォーク複製、ヘッダ件数バッジ付きドラフトセンターモーダル（全件破棄二段階確認・競合マージ起動）、オプトインアイドル自動保存（既定オフ・30秒選択＆端末ローカル永続化）、ゴミ箱＋リビジョン履歴込み完全 JSON バックアップ出力、および実 409 競合 3-way マージ（Base からの差分対比・`E` キーボードショートカット＆等幅リサイズカスタム編集＋テンプレート貼付・結果プレビュー［サーバ版／Base 基準］・別名文書保存・モバイル 360×640 ゼロ横溢れ）（API + `44-m68-revisions-drafts-merge.spec.mjs`・回帰 `03`/`04`/`30`/`31` 確認含む） | API + E2E | 既存 v13 SQLite DB 実機移行、孤立ドラフト救出／一括同期／個別破棄、アイドル自動保存の 30 秒実時間経過トリガと `アイドル自動保存` メモ自動付与、バックアップ復元プレビューのメタデータバッジ目視、およびダークモード・`forced-colors: active` 視覚確認は単体テスト（`Common/Revision`・`StorageSpec.hs`・`ApiSpec.hs`・`client/test/Spec.hs`・`browser-bridge.test.mjs`）および一部手動で補完 |
| MT-92 / MT-93 / MT-94 | M69 Haskell 拡張機構 v2・同梱拡張拡充・マクロ＆ショートカット強化統合検証：`PUT/GET /api/me/preferences` での `quick_bar_commands`・`save_hook_commands`・`macro:<slotId>`／新規 `builtin:*` カスタムショートカット・拡張マクロステップ往復同期、新規同梱拡張（`japanese-manuscript-formatter`・`markdown-table-tools`・`markdown-structure-tools`・`japanese-prose-lint`）の有効化・実行、拡張クイックバーの同一拡張複数コマンドピン留め（`take 1` 撤廃）、保存前自動整形フック（`空白・改行の整形` 保存時行末空白除去）、対話パラメータモーダル（`text-transform/prefix-suffix-lines`）、校正結果パネル＋CodeMirror 波線デコレート（`.tt-cm-lint-*`）＋すべて自動修正 Quick Fix、マクロ録画（`Alt+↓` 行移動・`Shift+Alt+↓` 行複製・文字入力）・管理モーダル日本語ステップ一覧／並び替え／削除／複製／二段階削除確認、ショートカットモーダル検索／変更済みのみ／キー逆引き／`TargetMacroSlot` 直接実行（`F8`）／新規標準対象（`Ctrl+Alt+B` サイドバー開閉）、およびモバイル 360×640・320×568 タッチ環境での横溢れゼロ＆外付けキーボード編集オプトイン解放（API + `45-m69-extensions-macros-shortcuts.spec.mjs`・回帰 `03`/`11`/`21`/`32` 更新確認含む） | API + E2E | 10 ステップ超の長大マクロスクロール、検索／置換・拡張パラメータスナップショット再生、大量反復マクロ実行中の途中中断（`Escape`／中断ボタン）、Frontmatter 双方向同期実ブラウザ操作、実機 Bluetooth／Magic Keyboard 自動検出、およびダークモード・`forced-colors: active` 視覚確認は単体テスト（`tamatsuzura-extension-api-test`・`tamatsuzura-extensions-test`・`client/test/Spec.hs`・`macro-engine.test.mjs`・`shortcut-keymap.test.mjs`）および一部手動で補完 |
| MT-95 / MT-96 / MT-97 | M70 モバイル片手操作・テーマ拡充・多言語化 (i18n) 統合検証：`PUT/GET /api/me/preferences` での `theme: "sepia" | "high-contrast"`・`font_size: "xlarge"`・`locale: "en" | "ja" | "auto"` 往復同期および不正 `locale` 400 拒否、狭幅モバイル 360×640 タッチ環境での文書一覧片手下部操作バー（`.tt-list-bottom-dock`・右手／左手ミラー配置・ゼロ横溢れ・エディタ遷移時のサイドバー非表示維持）、構造化エディタオーバーフローメニュー（カテゴリ見出し）、モバイル詳細設定ボトムシート開閉、キーボードアクセサリバーのクイック検索／閲覧ボタン存在、タッチ端末コマンドパレット自動フォーカス抑止、セピア（`#7a4419`）／ハイコントラスト（`#000000`）テーマ＋XL（20px）文字サイズ切替、日英動的切替（`<html lang>`・`data-locale`・表示バー・Markdown プレビュー TOC／脚注／未解決 WikiLink・リロード永続化）、および新規未認証 `en-US` コンテキストでの自動英語起動（API + `46-m70-mobile-themes-i18n.spec.mjs`・回帰 `08`/`17`/`32`/`37` 確認含む） | API + E2E | 実機 Android Chrome / iOS Safari のソフトキーボード展開時挙動・320×568 標準 44px 密度視覚確認、OS `prefers-color-scheme: dark`／`forced-colors: active`／実ブラウザ印刷プレビュー、および全 8 拡張の英語実行サマリ・診断メッセージは単体テスト（`common`・`extensions`・`client`・`browser-bridge.test.mjs` WCAG AA/AAA 70+ ペア・`boot-recovery.test.mjs`・`editor-assist.test.mjs`）および一部手動で補完 |
| MT-98 / MT-99 / MT-100 | M71 アカウント・ストレージ可視化・ゴミ箱自動期限削除・アクティブセッション管理・セルフサービス退会・読み取り専用公開リンク共有統合検証：`GET /api/me/storage-usage`・`PUT /api/me/trash-retention`（`TrashRetentionResponse`）・アカウント設定のストレージ使用量＆ゴミ箱保持期間設定＋残り日数バッジ（`あと30日`）、`GET /api/auth/sessions`・`DELETE /api/auth/sessions/{session_id}`・`POST /api/auth/sessions/revoke-others`（2 端末一覧・現在の端末バッジ・他端末即時失効）、`POST /api/me/delete`（誤パスワード 401 インライン維持→正パスワード 204 退会・再ログイン拒否）、および `GET/PUT/DELETE /api/documents/{id}/share`・`GET /api/public/shared/{token}`・`POST /api/public/shared/{token}/unlock`・`/shared/<token>`（`X-Robots-Tag: noindex, nofollow`・非公開メタデータ非露出・パスコード 401/200 解除・ルビ描画・横書き／縦書き切替・トークン再発行による旧 URL 404・公開停止 404）（API + `47-m71-account-storage-trash-share.spec.mjs`） | API + E2E | 既存 v14〜v16 SQLite DB 実機移行、`tamatsuzura-admin purge-trash --user-retention` 実機実行、オフライン時アカウント設定モーダル閲覧モード・IndexedDB ローカルキャッシュ手動クリア体感、共有パスコード 429 ブルートフォース上限、Apache CGI サブディレクトリ `.htaccess` 実機展開、および 4 テーマ／`forced-colors: active`／モバイル 360px 視覚確認は単体テスト（`common`・`AuthStorageSpec`・`AuthApiSpec`・`StaticSpec`・`client/test/Spec.hs`・`sw.test.mjs`）および一部手動で補完 |
| MT-101 | M72 Phase 1 セキュリティヘッダ＆キャッシュ制御検証：API（`/api/health`）および Web アプリ（`/`）双方の `Cross-Origin-Opener-Policy: same-origin`・`Cross-Origin-Resource-Policy: same-origin` と `/icons/icon-192.png`・`/favicon.ico` の `Cache-Control: public, max-age=86400` を Live API で自動検証 | API | `tamatsuzura-admin` の `wal-checkpoint` / `vacuum` / `integrity-check` / `db-info` / `revoke-sessions`、Warp 接続プール・JSONL ログ・`SIGTERM` グレースフルシャットダウン、`setup.sh` の `TRUSTED_PROXIES` リダイレクト整合および `MAX_GLIBC_VERSION=2.34` 検証は単体テスト（`AuthStorageSpec`・`ApiSpec`・`StaticSpec`・`sw.test.mjs`）・ローカル検証および一部手動で補完 |
| MT-102 | M72 Phase 2 クロスブラウザ主要スモーク E2E（Firefox & WebKit）：Wasm ストリーミング起動・認証・Markdown 編集＆保存・ディープリンク再オープン・縦書き（`writing-mode: vertical-rl`）＋ルビ／縦中横＋ホイール補助・オフライン IndexedDB ドラフト＆オンライン復帰同期・モバイル 390px ビューポート＆`pagehide`＆クリップボードブリッジ・未認証 `/shared/<token>` 閲覧を Firefox / WebKit 双方で自動検証（`48-m72-cross-browser-smoke.spec.mjs`、`--cross-browser-smoke`） | E2E | 実 Apache 2.4＋`tamatsuzura-cgi` 検証（`scripts/verify-cgi-apache.sh`）・ShellCheck・OpenAPI／CSS／JS 静的 Lint（`scripts/lint.sh`）は CI ジョブ（`cgi-apache-verify` / `static-lint`）およびローカルスクリプトで検証 |
| MT-103 / MT-104 | M73 文書ダイレクト起動高速化統合検証（Chromium / Firefox / WebKit）：モバイル 390×844 での `/documents/<id>` 直接起動時一覧系 API 0 件・先行プリフェッチ単回消費・`.tt-slot-empty` 維持と「一覧へ」遅延取得、PC 1280×840 展開／折りたたみ起動とサイドバー展開・幅リサイズ跨ぎ CodeMirror Undo 維持、SWR キャッシュ即時描画・ダーティ編集保護＆更新通知・CSRF 未確定中ミューテーション抑止・401 多層防御リセット、および `matchMedia("(display-mode: standalone)")` スタブによる PWA スタンドアロン `/` 直接復元＆「一覧へ」クリア・通常ブラウザ複数タブ非干渉（`50-m73-direct-document-launch.spec.mjs`；Firefox / WebKit 実行時は `-- --project=firefox --project=webkit tests/50-m73-direct-document-launch.spec.mjs` を指定） | E2E | iOS Safari / Android Chrome 実機ホーム画面追加 PWA での OS メモリ破棄後再起動体感、低速モバイル実回線での SWR 差し替え UX 評価、およびオフラインキャッシュ起動時の細部確認はクライアント単体テスト（`ApiRoutingSpec`・`OfflineSyncSpec`・`boot-recovery.test.mjs`・`browser-bridge.test.mjs`・`build-assets.test.mjs`）および一部手動で補完 |
| MT-105 | M77 Phase 3 API 統合ブートストラップ・一括文書取得・弱 `ETag`/`If-None-Match` → `304 Not Modified`・構造化 `ApiError.reason` 検証（`GET /api/workspace/bootstrap` 全件／部分／不正 `include`、`If-None-Match` 304＋`Cache-Control: no-store`＋`X-TamaTsuzura-User-Id`＋空ボディ、`POST /api/documents/batch-fetch`、および 403 `csrf_invalid`／409 `document_not_trashed` の `reason` 契約を `scripts/test-live-api.py` および `scripts/verify-cgi-apache.sh` で自動検証） | API | ブラウザ側 `EtagCache` による再検証および 25 件チャンク `batch-fetch` の実ブラウザ Network パネル目視は単体テスト（`ApiSpec`・`OpenApiContractSpec`・`ApiRoutingSpec`・`BackupTransferSpec`・`browser-bridge.test.mjs`）および一部手動で補完 |
| MT-106 / MT-107 | M78 CSS `@layer`／密度トークン・IDB v9 独立ストア＆ZIP 遅延ロード・`localStorage` 物理分離・UI 全面合理化統合検証：単一タブ統合設定モーダル（認証 5 タブ・未認証 2 タブ・公開共有閲覧専用・CPM 表示タブ統合・同期設定正本＆1 行ショートカット・Zen 中 `Ctrl+/`→`Escape` 維持）、ヘッダ 1 クリックテーマ循環＆単一統合ランチャー、PC ツールバー構造化 `…` ドロップダウン、2 系統入出力、統合マクロ管理モーダル、共通 3 タブ文書インスペクタドロワー（4 状態跨ぎ CodeMirror Undo 維持）、単一 DOM モバイル下部バー（360px/320px ゼロ横溢れ・利き手切替 Undo 維持）、および `<datalist>` 完全撤去＋一括フォルダ候補チップ（`51-m78-unified-settings-inspector-toolbar.spec.mjs`・共通ヘルパ `e2e/helpers/live.mjs`・既存全 50 スペック追従更新＋Firefox/WebKit スモーク） | E2E | 既存 IndexedDB v8→v9 実機自動移行、オフライン SW 経由 ZIP 動的 `import()`、旧 `localStorage` キー透過吸収、および Windows ハイコントラスト／実機印刷プレビュー目視確認は単体テスト（`client/test/`・`src/client/web/`）および一部手動で補完 |
| MT-109 | M80 Phase 1（`RF-API-05`）API 名前空間刷新＆過渡期エイリアス検証：`/api/me/*`（`GET /api/me`・`PUT /api/me/profile`・`PUT /api/me/password`・`POST /api/me/delete`・`GET /api/me/storage-usage`・`PUT /api/me/trash-retention` 専用応答 `TrashRetentionResponse`・`GET/PUT /api/me/preferences`・`GET/PUT /api/me/cursors`）、`PUT /api/documents/{id}/share`、`POST /api/tags/delete`、`GET /api/templates/{id}`（弱 `ETag`/304・所有者分離 404）、反復 `?tag=`（カンマ含有タグ対応）、`POST /api/documents`＋`Idempotency-Key` 201/200、`TagListResponse`/`FolderListResponse` 冗長配列廃止、および 1 リリース過渡期旧ルートエイリアス 13 本＋`?tags=` の透過互換を `scripts/test-live-api.py` および `e2e/tests/{22,32,38,42,47,48,50,51}-*.spec.mjs` で自動検証 | API + E2E | ブラウザ DevTools Network パネル上での旧 `/api/auth/*` 不発行目視および実 Service Worker 更新過渡窓での旧キャッシュ併用挙動は単体テスト（`OpenApiContractSpec`・`ApiSpec`・`AuthApiSpec`・`ApiRoutingSpec`・`browser-bridge.test.mjs`）および一部手動で補完 |
| MT-110 | M80 Phase 2（`RF-API-06`）不透明カーソルページネーション＆バックリンク件数仕様統一検証：`GET /api/documents`（既定 `updated_desc`・`title_asc` 全ページ `next_cursor` 走査・重複 0・最終ページ `next_cursor` 省略・後方互換 `offset=50`）および `GET /api/documents/{id}/revisions`（`limit=2` カーソル 2 ページ走査）の完走、`cursor`＋`offset` 同時指定・ソート不一致・不正文字列・種別不一致・他文書 ID の 400（`field: "cursor"`）拒否、ならびに `BacklinksResponse` の `returned_count` / `truncated`（旧 `total` 不在）を `scripts/test-live-api.py` および `e2e/tests/{04,30,43,44}-*.spec.mjs` で自動検証 | API + E2E | 全 8 ソート順・ピン留め混在・途中作成／削除のドリフト耐性、51 版超リビジョン履歴／101 件超一括バックアップ／ZIP のカーソル走査、および 201 件バックリンク切り詰め時 `200+`＋注記 UI 表示は単体テスト（`StorageSpec`・`RevisionSpec`・`ApiSpec`・`IntegrationSpec`・`DocumentsOrganizeSpec`・`BackupTransferSpec`・`MarkdownViewSpec`）および一部手動で補完 |
| MT-118 / MT-119 / MT-120 | M87 本画面 1 回描画統一（即時閲覧シェル廃止）・M86 有界 Undo / Redo 履歴破棄耐性・PWA App Shortcuts 検証：`/documents/<id>` ダイレクト起動および PWA スタンドアロン `/` 復元時の編集・分割・プレビュー単体全モードでの `#tt-instant-shell` 非出現・`#tt-boot-handoff` による中間 `.tt-auth-checking` 露出ゼロ 1 回描画・`bootPhases.instantShellReadyMs` 撤去＆`firstEditorReadyMs` 計測・期限切れ `auth_profile` 拒否、IndexedDB `DB_VERSION = 10` `doc_undo_histories` によるリロード／破棄跨ぎ Undo・Redo 双方復元・`ModePreview` 退避保持・単一ステップ 256 KiB 超過拒否・他端末更新（本文ハッシュ不一致）即時削除・ゴミ箱／完全削除掃除・ログアウト全消去、ならびに `manifest.webmanifest` `shortcuts`（`./?action=new` / `./?action=list`）・コールド起動時レジューム演出／`pwaLastDoc` 抑止＆即時 `replaceState` クエリ除去＆`launchQueue` 重複排除・生存中 `launchQueue` 未保存変更保護（`PendingNavigation`）・オフライン SW `local-*` 新規作成（`52-m86-instant-shell-and-undo-persistence.spec.mjs`） | E2E | Android 実機ホーム画面 WebAPK アイコン長押しメニュー表示および `chrome://discards` / CPU 4x スロットリング目視は一部手動で補完 |
| MT-121 | M89 アプリケーションアイコン刷新検証：正式アイコン資産（`/favicon.ico`・`/icons/icon-{32,64,192,512}.png`・`/icons/apple-touch-icon.png`・`/icons/icon-maskable-{192,512}.png`）の HTTP 200／1 日キャッシュ配信およびログイン画面・ワークスペースヘッダ・公開共有ヘッダ内のブランドアイコン実描画ロード（`complete && naturalWidth > 0`）を Live API および `01-auth-and-isolation.spec.mjs`・`47-m71-account-storage-trash-share.spec.mjs` で自動検証 | API + E2E | Android ホーム画面 `maskable` 適応マスク・iOS Safari `apple-touch-icon` 実機ホーム画面追加および全テーマ／狭幅モバイル視覚確認は単体テスト（`AuthAccountSpec`・`build-assets.test.mjs`・`sw.test.mjs`・`browser-bridge.test.mjs`）および一部手動で補完 |
| MT-122 | M90 括弧の開き側削除時に閉じ括弧を残す挙動検証：`「` / `(` 入力時の自動補完維持、`Backspace` 押下時の開き側単独削除（単一カーソル・マルチカーソル双方で `」` / `)` が残存）、および `「` 入力→`Backspace` のマクロ録画・再生整合を `39-m63-quality-and-accessibility.spec.mjs` で自動検証 | E2E | 日本語 IME（PC / Android Chrome EditContext）実機変換確定直後の `Backspace` 挙動は単体テスト（`editor-extensions.test.mjs`・`editor/editor-modules.test.mjs`）および一部手動で補完 |
| MT-123 | M91 全角空白（`U+3000`）によるインデントの改行時維持検証：Markdown / PlainText 両形式での単一・連続全角空白インデント維持、連続 `Enter` 時の空白行末尾整理、`Mod-Enter`・マルチカーソル・マクロ録画再生整合、および既存半角インデント／Markdown リスト継続無回帰を `39-m63-quality-and-accessibility.spec.mjs` で自動検証 | E2E | 実機 Android Chrome / iOS Safari ソフトキーボード改行・不可視文字表示の目視確認は単体テスト（`editor/editor-modules.test.mjs`・`macro-engine.test.mjs`）および一部手動で補完 |
| MT-124 | M92 文書別ストレージ使用量（過去リビジョン含む）オンデマンド確認検証：通常リロードおよび設定モーダル「アカウント・同期」タブ初期表示での `GET /api/me/storage-usage/documents` 非自動発行、**内訳を表示** クリック時のオンデマンド取得、過去リビジョン優勢文書の最上位表示・`現在`／`過去リビジョン等`・リビジョン数・`ゴミ箱` バッジ表示、`ゴミ箱`／`稼働中` ステータスフィルタ切替、および文書行クリックによる直接遷移を `53-m92-document-storage-usage.spec.mjs` で自動検証 | E2E | 20 件超ページネーション（**さらに読み込む**）・オフライン抑止・日英切替・4 テーマ／`forced-colors: active` 視覚確認および `tamatsuzura-admin storage-usage` 実機実行は単体テスト（`ApiAuthSpec`・`AuthApiSpec`・`AuthStorageSpec`・`OpenApiContractSpec`・`AuthAccountSpec`）および一部手動で補完 |
| MT-125 | M93 過去リビジョンの削除によるデータ使用量削減検証：通常起動・設定初期表示での `/revisions/prune` 非自動発行、設定モーダル文書別内訳 **履歴を整理** からのモーダル起動・`dry_run` 見積もり＆名前付きスナップショット警告・カスタム残存数入力・二段階確定後の総容量／文書別 `storage_bytes` 減少、履歴パネル **履歴を整理**・過去版詳細 **この版より前を削除**・最古版でのボタン非表示、ならびに削除後の残存リビジョン閲覧・単調増加新規保存・2 版比較・過去版復元を `54-m93-prune-past-revisions.spec.mjs` で自動検証 | E2E | 既存 v19 SQLite DB の実機 v20 移行、オフライン／ゴミ箱抑止の実ブラウザ操作、日英切替・4 テーマ／`forced-colors: active`・360×640 狭幅モバイル視覚確認、および `tamatsuzura-admin prune-revisions`（`--keep-latest` / `--older-than-days` / `--vacuum`）実機実行は単体テスト（`RevisionShareSpec`・`StorageSpec`・`RevisionSpec`・`AuthStorageSpec`・`OpenApiContractSpec`・`RevisionsDiffSpec`）および一部手動で補完 |

### 外部からの自動化対象外（引き続き手動検証またはローカル検証）

| MT 番号 | 対象外の理由 |
| --- | --- |
| MT-15, MT-19（一部）, MT-29（一部） | 数 MB 大容量文書の負荷テスト・メモリ計測・`pkill -STOP` によるサーバ無応答（Lie-Fi）は実稼働サーバへの負荷・停止操作を伴うため既定対象外 |
| MT-28 | iOS Safari / Android Chrome 実機のソフトキーボード展開および `visualViewport.offsetTop` パンはデスクトップ Headless ブラウザでは再現不可 |
| MT-32, MT-33 | サーバ側ファイル権限 (`setup.sh` / `chmod 000`)・`PRAGMA user_version` 改変・対話 TTY パスワード入力など、サーバローカル操作が前提 |
| MT-37 | ルビ・傍点の視覚描画（ライト／ダーク・モバイル幅）、モバイル補助バーでのソフトキーボード非クローズ挿入、およびオフライン単体 HTML 表示の確認（コア変換ロジックは単体テストで網羅済み） |
| MT-42 | 別端末保存後の同一文書再オープン最新化とオフライン即表示の手動確認項目（コア挙動はクライアント単体テストで網羅済み） |
