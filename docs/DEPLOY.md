# DEPLOY.md — デプロイメントガイド

本ドキュメントは、TamaTsuzura の本番・検証環境へのデプロイ形態および検証手順の概要を定めます。

---

## 1. デプロイ形態

本システムは以下の 2 つの形態をサポートし、**レンタルサーバ等の CGI 環境での運用を最優先** とします。

1. **CGI + 静的配信環境（最優先・主軸）**:
   - C 言語互換 CGI として動作する Haskell バイナリ（`tamatsuzura-cgi`、`wai-extra` の `Network.Wai.Handler.CGI` ベース）を `/api/*` に配置。
   - HTML / JS / CSS / Wasm / PWA（`manifest.webmanifest`, `sw.js`, `icons/*`）の静的フロントエンドアセットは Web サーバ（Apache / Nginx 等）から直接配信。
     - **PWA / Service Worker 配信要件**:
       - HTTPS で配信すること（ローカル検証の `localhost` / `127.0.0.1` を除く）。
       - `.wasm` に `application/wasm`、`.webmanifest` に `application/manifest+json; charset=utf-8` の MIME タイプを設定すること。
       - `sw.js`・`index.html`・`manifest.webmanifest` には `Cache-Control: no-cache` を付与し、ブラウザの Service Worker 更新チェックを阻害しないこと。アイコン画像（`icons/*` の `.png` / `.ico` / `.svg`）には 1 日キャッシュ（`Cache-Control: public, max-age=86400`）を、コンテンツハッシュ付き静的アセット（`<stem>.<12hex>.(js|mjs|css|wasm)`）には `Cache-Control: public, max-age=31536000, immutable` を付与し、`Accept-Encoding` に応じて事前圧縮サイドカー（`.br` / `.gz`）を `Content-Encoding` + `Vary: Accept-Encoding` + 正しい MIME（`application/wasm` 等）付きで配信する（Warp の `TamaTsuzura.Server.Static` および Apache `.htaccess` テンプレートの双方で自動設定済み。Apache `.htaccess` は共有ホスティングの制限付き `AllowOverride` 制約に従い `Options` / `Require` / `MultiViews` に依存せず、`<IfModule mod_headers.c>` 配下の `mod_rewrite` + Pass-2 `[E=no-gzip:1,E=no-brotli:1,L]` + `RemoveEncoding`/`RemoveLanguage` で二重圧縮・MIME 衝突を防ぎ、非対応環境では無圧縮へ安全フォールバックする）。なお `index.html`・`sw.js` はデプロイ先での純粋 bash 置換互換を保つため事前圧縮しない。
       - **Service Worker スコープとキャッシュ境界（M33 / M37）**: 同一オリジン隣接パス（例: `/editor/` に対する `/editor2/`）への誤インターセプトを防ぐため、サブディレクトリ配置時もクライアント (`index.js`) は常に末尾スラッシュ付きスコープ（`<PUBLIC_URL_PATH>/`、ルート配置時は `/`）で登録し、`sw.js` 側も末尾 `/` 正規化済みの `scopeBase` 外およびオフラインキャッシュ対象（`APP_SHELL_ASSETS` の正規パス・クエリ文字列なし・`Cache-Control: no-store` / `private` / `Set-Cookie` 非該当）以外を厳格拒否します。オンライン時の末尾スラッシュなしアクセス（`/editor` → `/editor/`）は `.htaccess` の 301 リダイレクトで補正します。なお、M18〜M32 の旧裸パス SW 登録（`/editor`）が残っている既存ブラウザが `Service-Worker-Allowed` 縮小により更新不能（`SecurityError` デッドロック）になるのを防ぐため、`deploy_assets/setup.sh` は既定（`SW_ALLOW_LEGACY_BARE_SCOPE=true`）で `Service-Worker-Allowed: <PUBLIC_URL_PATH>` を出力し、旧ブラウザが更新バナー経由で最新版へ到達した初回アクセス時に `index.js` が無ノイズで `<PUBLIC_URL_PATH>/` へ移行して旧登録を自動 `unregister()` します（新規環境や全端末移行完了後にヘッダレベルでも厳格化したい場合は `deploy.conf` で `SW_ALLOW_LEGACY_BARE_SCOPE=false` を指定してください）。
     - **外部 HTTPS 画像と Content-Security-Policy (CSP) 方針**:
       - 既定の Web アプリ向け CSP はプライバシー保護・オフライン整合性・DOM XSS 封鎖のため `img-src 'self' data: blob:`、`frame-src 'none'`、`script-src-attr 'none'`、`require-trusted-types-for 'script'`、`trusted-types tamatsuzura-sw` を含み、Markdown プレビュー内の外部 `http(s)://` 画像の自動フェッチやフレーム・インラインイベントハンドラ・未許可 DOM シンク（`innerHTML` 等）を遮断します（プレビュー側には別タブで開くフォールバックリンクを併設。Trusted Types は Service Worker 登録 URL 専用の `tamatsuzura-sw` ポリシーのみ許可し、非対応ブラウザでは安全に無視されます）。
       - `script-src 'self' 'wasm-unsafe-eval'` について: TamaTsuzura 自体は JSONP・AngularJS・ユーザーアップロードファイル配信を持たず、かつ静的 Apache 配信 + オフライン PWA (`sw.js` Cache-First) および ES Modules 静的 `import` 構成の制約上、動的 nonce や `'strict-dynamic'` への置換ではなく `'self'` を採用しています。同一オリジン上でユーザーアップロード配信やレガシーアプリを同居させる場合は、専用サブドメイン（オリジン分離）での運用を推奨します。
       - `/api/*` レスポンスには独立した厳格 CSP（`default-src 'none'; frame-ancestors 'none'`）、`Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()`、`Cross-Origin-Opener-Policy: same-origin`、`Cross-Origin-Resource-Policy: same-origin`、および `Cache-Control: no-store` を適用し、`.htaccess` 側は `<FilesMatch "^(?!api\.cgi$)">` で静的アセット側にも同一の COOP/CORP・基本セキュリティヘッダを付与しつつ `api.cgi` とのヘッダ責務を分離して Apache 2xx ヘッダ重複・CSP 衝突を防止します。また認証済み GET 7 エンドポイント（`/api/workspace/bootstrap`・`/api/auth/preferences`・`/api/documents`・`/api/documents/{id}`・`/api/tags`・`/api/folders`・`/api/templates`）は弱 `ETag` と `If-None-Match` による `304 Not Modified`（`Cache-Control: no-store`・`X-TamaTsuzura-User-Id`・空ボディ維持）に対応し、Apache 2.4 CGI の `HTTP_IF_NONE_MATCH` 転送整合は `scripts/verify-cgi-apache.sh` で自動検証されます。
       - セルフホスト運用で外部 HTTPS 画像のインライン表示を明示的に許可したい場合は、`.htaccess` またはリバースプロキシの静的配信側 `Content-Security-Policy` の `img-src` へ `https:` を追加してください。
   - SQLite DB ファイルは Web 公開ディレクトリ外に配置し、環境変数で指定する（WAL モード + `busy_timeout` は初回接続時に自動適用）。
   - ルーティング配置は `SCRIPT_NAME=/cgi-bin/tamatsuzura.cgi, PATH_INFO=/api/...` 方式および `ScriptAlias /api /path/to/tamatsuzura-cgi`（`SCRIPT_NAME=/api, PATH_INFO=/...`）方式の双方に対応。
   - 必須・任意環境変数:
     - `TAMATSUZURA_DB_PATH`: SQLite DB ファイルパス（例: `/var/lib/tamatsuzura/tamatsuzura.sqlite3`、未指定時は `data/tamatsuzura.sqlite3`）。
     - `TAMATSUZURA_DB_BUSY_TIMEOUT_MS`: SQLite ロック待機時間ミリ秒（`0..300000`、既定値 `5000`）。
     - `TAMATSUZURA_SQLITE_JOURNAL_MODE`: SQLite ジャーナルモード（`wal` / `delete`、既定値 `wal`。WAL 共有メモリ非対応の NFS 共有ホスティングでは `delete` を指定）。
     - `TAMATSUZURA_ALLOW_REGISTRATION`: ブラウザからの新規ユーザー登録許可（`true` / `false`、既定値 `true`。クローズド運用時は `false`）。
     - `TAMATSUZURA_SESSION_TTL_SECONDS`: SQLite セッションおよび Cookie `Max-Age` 有効期間秒数（`60..31536000`、既定値 `604800` = 7 日）。
     - `TAMATSUZURA_MAX_SESSIONS_PER_USER`: ユーザーあたりの同時有効セッション数上限（`1..1000`、既定値 `30`。超過時は `last_accessed_at` 最古を自動追い出し）。
     - `TAMATSUZURA_RATE_LIMIT_IPV6_PREFIX_BITS`: IPv6 クライアント IP の認証レート制限バケッティング用プレフィックス長（`32..128`、既定値 `64`。`tamatsuzura-admin` にも同値を渡すこと）。
     - `TAMATSUZURA_MAX_DOCUMENTS_PER_USER` / `TAMATSUZURA_MAX_REVISIONS_PER_DOCUMENT` / `TAMATSUZURA_MAX_USER_STORAGE_BYTES`: ユーザー別 SQLite ストレージクォータ（既定 `5000` 文書・`5000` リビジョン/文書・`268435456` バイト = 256 MiB。超過時は HTTP `413` `payload_too_large`）。
     - `TAMATSUZURA_COOKIE_SECURE`: セッション Cookie の `Secure` 属性方針（`auto` / `always` / `never`、既定値 `auto`。CGI の `HTTPS=on` / `REQUEST_SCHEME=https` を自動検出）。
     - `TAMATSUZURA_COOKIE_NAME`: セッション Cookie 名（1〜64 文字、`[A-Za-z0-9._-]`、既定値 `tamatsuzura_session`。同一オリジンに複数アプリを配置する場合に変更。`__Host-` / `__Secure-` プレフィックスは `never` と併用不可）。
     - `TAMATSUZURA_COOKIE_PATH`: セッション Cookie の `Path` 属性（`/` 始まり最大 128 文字、既定値 `/`。「`__Host-`」プレフィックス使用時は `/` 固定必須。同一オリジンのサブディレクトリ配置で `__Host-` を使わない場合は `PUBLIC_URL_PATH` と一致するパス例 `/editor` の指定を推奨）。
     - `TAMATSUZURA_PUBLIC_ORIGIN`: 公開オリジン（`https://example.com` 等、パス・クエリ・末尾スラッシュなし）。指定時は `Host` / `X-Forwarded-Host` より優先して `Origin` / `Referer` 検証の正本として使用される。
     - `TAMATSUZURA_TRUST_PROXY_HEADERS`: リバースプロキシ配下で `X-Forwarded-Proto` / `X-Forwarded-Host` / `X-Forwarded-Port` / `X-Forwarded-For` を信頼するか（`true` / `false`、既定値 `false`）。
     - `TAMATSUZURA_TRUSTED_PROXIES`: 信頼するリバースプロキシのカンマ区切り IP / CIDR リスト（例: `127.0.0.1,10.0.0.0/8,::1`）。非空時は直接ピア（`REMOTE_ADDR` / `Wai.remoteHost`）が一致した場合のみ `X-Forwarded-*` を信頼するフェイルクローズ動作となり、`X-Forwarded-For` を右から左へ信頼プロキシ分だけストリップして実クライアント IP を解決する。あわせて `deploy_assets/setup.sh` も `USE_HTTPS=true` かつ `TRUST_PROXY_HEADERS=true` で `TRUSTED_PROXIES` 非空時に、Apache 2.4 の `RewriteCond expr "%{REMOTE_ADDR} -ipmatch '...'"` によるフェイルクローズな HTTP→HTTPS リダイレクトルールを `.htaccess` へ自動生成し、未信頼ピアからの偽装 `X-Forwarded-Proto: https` によるリダイレクト回避を遮断する。`TAMATSUZURA_TRUST_PROXY_HEADERS=true` かつ未指定時は既存構成との後方互換（単段最右ホップ参照）で動作するが、`setup.sh` 実行時に許可リスト設定を促す警告を出力する。
     - `TAMATSUZURA_HSTS_INCLUDE_SUBDOMAINS`: HTTPS 応答の `Strict-Transport-Security` へ `; includeSubDomains` を付加するか（`true` / `false`、既定値 `false`。共有ホスティングでの他サブドメインへの副作用防止のため明示オプトイン）。
     - `TAMATSUZURA_BUILD_COMMIT` / `TAMATSUZURA_BUILD_COMMIT_DATE` / `TAMATSUZURA_BUILD_BUILT_AT` / `TAMATSUZURA_DEPLOYED_AT`: 認証済み `GET /api/system/version` が返却するビルド・デプロイ診断メタデータ（`scripts/package-deploy.sh` が生成した `build-meta.env` と `deploy_assets/setup.sh` 実行時のデプロイ日時から `api.cgi` へ自動注入。未設定時は JSON `null` を返却し、未認証 `/api/health` には一切露出しない）。
   - **オンラインバックアップ・DB メンテナンス・セッション強制失効・ストレージ使用量カウンタ再計算**:
     - 稼働中の SQLite DB は `tamatsuzura-admin backup --output /path/to/backup.sqlite3`（内部で `VACUUM INTO` を実行、0600 権限強制）で安全にスナップショット取得できます（`DELETE` モード運用時は `TAMATSUZURA_SQLITE_JOURNAL_MODE=delete` を付与して実行してください。`setup.sh` が生成する `<INTERNAL_DIR>/bin/tamatsuzura-admin` ラッパはこれを自動設定します）。
     - 長期運用保守向けに `wal-checkpoint [--mode passive|full|restart|truncate]`、`vacuum`、`integrity-check`（`PRAGMA integrity_check` に加え外部コンテンツ FTS5 の `'integrity-check'` も実施、不整合検出時は非ゼロ終了）、`db-info`（本体／`-wal`／`-shm` サイズ・ページ統計・ユーザー別使用量 [`active_bytes`/`trashed_bytes`/`preferences_bytes`/`templates_bytes`/`total_bytes`]・有効／期限切れセッション数・公開共有数）、および `revoke-sessions --username <name>`（指定ユーザーの全アクティブセッション強制失効）を提供します。定期実行の雛形は `deploy_assets/crontab.example` を参照してください。
     - ユーザー別ゴミ箱自動期限削除（M71）を定期実行する場合は、`tamatsuzura-admin purge-trash --user-retention` を cron 等で実行してください（未設定ユーザー `NULL` のゴミ箱は保護され、オンラインアクセス時の CGI 互換遅延パージとも併用可能です）。
     - `documents.storage_bytes` および `user_storage_usage`（`active_bytes`・`trashed_bytes`・`preferences_bytes`・`templates_bytes`。文書本文・リビジョン・リビジョンメモ／ラベル・文書間リンク・ユーザー設定・テンプレートを単一計上式で網羅）によりクォータ判定を O(1) で行います。手動 DB 操作や異常系後にカウンタ整合性を検証・再集計したい場合は `tamatsuzura-admin recalculate-storage` を実行してください。
   - **文書ごとの一意 URL（ディープリンク）・読み取り専用公開共有ルートとサブディレクトリ配置時のベースパス解決**:
     - 文書ごとに一意の URL パス（`<PUBLIC_URL_PATH>/documents/<docId>`、ルート配置時は `/documents/<docId>`）および読み取り専用公開共有 URL（`<PUBLIC_URL_PATH>/shared/<token>`、M71 Phase 3）を割り当てます。CGI 実体パス（`api.cgi`）自体は変更せず、`.htaccess`（Apache CGI）および `TamaTsuzura.Server.Static`（Warp）が `GET`/`HEAD` かつ有効な文書 ID（`[A-Za-z0-9_-]{1,64}`）または共有トークン（`[A-Za-z0-9_-]{32,128}`、末尾スラッシュ任意）に対して `index.html` へ内部フォールバックします（`/shared/<token>` および `/api/public/*` には検索エンジンインデックス防止のため `X-Robots-Tag: noindex, nofollow` を自動付与し、`/api/*`・`.sqlite3` 遮断・存在しない静的アセットの 404・非 `GET`/`HEAD` は維持。また `sw.js` は `/api/public/*` を一切インターセプト・キャッシュしません）。
     - `index.html` の既定アセットパスは Warp ルート配信向けに `/` 基準（`/styles.<12hex>.css`・`/index.<12hex>.js`・Wasm `<link rel="preload">`・コア JS `<link rel="modulepreload">` 等）となっており、`deploy_assets/setup.sh` 実行時に Node.js 非依存の純粋 bash により `PUBLIC_URL_PATH` プレフィックスおよび `<meta name="tamatsuzura-api-base">`・`<meta name="tamatsuzura-app-base">`・`sw.js` のデプロイキャッシュタグへ自動展開され、`.tamatsuzura-assets.manifest` を用いて旧ハッシュアセットと `.br`/`.gz` サイドカーを安全に掃除します（`<base href>` はページ内 `#` 見出し TOC リンクを破壊するため使用しません）。
     - **既存 CGI 環境への更新および手動配置時の注意点**: 既存デプロイ済み環境へ本機能を反映する際は、`.htaccess`・`index.html`・`sw.js` を更新するため **`./setup.sh` を再実行** してください。`setup.sh` を経由せず `dist/web/` を手動でサブディレクトリ（例: `/editor/`）へ配置する場合は、`index.html` の静的アセットパスおよび `<meta name="tamatsuzura-api-base">` / `<meta name="tamatsuzura-app-base">` にサブディレクトリプレフィックスを設定し、Web サーバ側で `/documents/<docId>` および `/shared/<token>` の `GET`/`HEAD` を `index.html` へフォールバックさせてください。
     - `<meta name="tamatsuzura-api-base">`（または `globalThis.__TAMATSUZURA_API_BASE__`）が空の場合は、`index.js` の `import.meta.url` または `window.location.pathname`（`/documents/<docId>`・`/shared/<token>` 除去後）から自動的に API ベース URL を解決します。明示値を設定した場合は明示値が優先され、同一オリジンのルーティング用アプリベースパス (`tamatsuzura-app-base`) とは独立して扱われます。
2. **スタンドアロン HTTP サーバ / Docker コンテナ**:
   - Warp HTTP サーバ（`tamatsuzura-server`、`warp` ベース）と静的アセットを同梱した構成。ローカル開発や VPS / リバースプロキシ（Nginx / Cloudflare 等）背後での常駐運用に使用。
   - 常駐運用向けに SQLite 接続プール（既定 `8` 本、遅延リクエスト借用・例外／`SqliteOperationError` 時接続破棄・取得待機タイムアウト超過時 HTTP `503`）、標準エラー出力への構造化 JSONL アクセス／エラー／ライフサイクルログ（クエリ文字列除去および `/shared/<token>`・`/api/public/shared/<token>` 秘匿マスク付き）、および `SIGTERM` / `SIGINT` 受信時のグレースフルシャットダウン（既定 `15` 秒ドレイン後に接続プールをクローズ）を内蔵しています。
   - 起動例: `tamatsuzura-server --host 127.0.0.1 --port 8080 --db-path /var/lib/tamatsuzura/tamatsuzura.sqlite3 --busy-timeout-ms 5000 --db-pool-size 8 --graceful-shutdown-seconds 15`（環境変数 `PORT` / `TAMATSUZURA_BIND_HOST` / `TAMATSUZURA_DB_PATH` / `TAMATSUZURA_DB_BUSY_TIMEOUT_MS` / `TAMATSUZURA_DB_POOL_SIZE` / `TAMATSUZURA_DB_POOL_ACQUIRE_TIMEOUT_MS` / `TAMATSUZURA_SQLITE_JOURNAL_MODE` / `TAMATSUZURA_GRACEFUL_SHUTDOWN_SECONDS` / `TAMATSUZURA_ACCESS_LOG` も使用可能。アクセスログ抑止は `--no-access-log` または `TAMATSUZURA_ACCESS_LOG=false`）。

---

## 2. 共有ホスティング CGI 向けパッケージングとデプロイ手順

Apache + CGI 環境向けのデプロイ資材一式を [../deploy_assets/](../deploy_assets/) に用意しています（詳細・トラブルシュートは [../deploy_assets/README.md](../deploy_assets/README.md) を参照）。

### 2-1. 初回設定（開発環境）

```bash
cp deploy_assets/deploy.conf.example deploy_assets/deploy.conf
vi deploy_assets/deploy.conf
```

`deploy_assets/deploy.conf` はホスト固有パス・ドメインを含むため `.gitignore` 対象です。Web ルート外の `INTERNAL_DIR` と公開ディレクトリ `PUBLIC_DIR` を必ず分離して指定します。

### 2-2. ビルドとデプロイバンドル作成（開発環境）

```bash
scripts/build-server.sh && scripts/build-client.sh
scripts/package-deploy.sh
# => dist/tamatsuzura-deploy.tar.gz
```

`scripts/build-server.sh` はデプロイ先サーバとの glibc 互換性確保のため、Docker が利用可能な環境では既定で Docker イメージ（Ubuntu 22.04 / 最大要求 `GLIBC_2.34`）を使用してビルドし、`objdump`/`readelf` による最大 `GLIBC_*` シンボル上限検査（Docker 時既定 `MAX_GLIBC_VERSION=2.34`、CI の `native-check` も `ubuntu-22.04` ランナー＋`MAX_GLIBC_VERSION=2.34` で厳格検証）を行います（ホストの `stack` を強制する場合は `USE_DOCKER=0 scripts/build-server.sh`）。
`scripts/build-client.sh` は既定で `WASM_OPT=1` を有効化し、`wasm-opt -Oz` による Wasm バイナリサイズ最適化（約 31.4 MB → 約 13.7 MB）、`src/client/web/build-assets.mjs` による `esbuild` 一括 minify・12 桁コンテンツハッシュ付与・最高圧縮事前サイドカー生成（`WASM_OPT=1` または `PRECOMPRESS_MAX=1` で Brotli q11 / Gzip lv9 が有効化。Wasm 単体 13,369.0 KiB [約 13.1 MiB] → 1,909.4 KiB [約 1.86 MiB] Brotli・全アセット合計 14,409.2 KiB [約 14.1 MiB] → 2,150.9 KiB [約 2.10 MiB] Brotli [-85.1%]）、import/export 検証、および `index.html` の `<meta>` タグへのクライアントビルドメタデータ（Git コミットハッシュ・最終コミット日時・ビルド日時・`sw.js` 共通のキャッシュ世代）自動注入を行います（一時的に `wasm-opt` をスキップする場合は `WASM_OPT=0 scripts/build-client.sh`、その状態で最高圧縮のみ有効化したい場合は `PRECOMPRESS_MAX=1` を併用してください）。
`scripts/package-deploy.sh` はバンドル内へビルドメタデータ（`build-meta.env`）を自動同梱します。`deploy_assets/deploy.conf` を作成済みの場合はバンドルへ自動同梱され、生成アーカイブ `dist/tamatsuzura-deploy.tar.gz` のパーミッションは自動的に `0600` に制限されます。

### 2-3. ホスト上での展開とインストール

```bash
scp dist/tamatsuzura-deploy.tar.gz <host>:~/
ssh <host>
tar xzf tamatsuzura-deploy.tar.gz
cd deploy
./setup.sh --dry-run
./setup.sh
```

`setup.sh` は以下を実行します。
- `deploy.conf` の全項目・HTTPS 整合・`INTERNAL_DIR` の公開領域外チェック（M32 以前の `deploy.conf` も安全な既定値でそのまま移行可能。`TRUST_PROXY_HEADERS=true` かつ `TRUSTED_PROXIES` 未指定時は許可リスト設定を促す警告を表示）
- `INTERNAL_DIR/bin/tamatsuzura-cgi` へのアトミック配置と `INTERNAL_DIR/data/tamatsuzura.sqlite3` の初回準備（既存 DB は保持）
- `PUBLIC_DIR/` へのクライアント資産アトミック配置（非エントリポイントのハッシュ付きアセット・`.br`/`.gz` サイドカーを先行配置してから `index.html` / `sw.js` を更新、`index.html` へのベースパス・デプロイ日時 `<meta>` 展開および `sw.js` への `DEPLOY_BASE_PATH` / `DEPLOY_TIMESTAMP` 反映、`.tamatsuzura-assets.manifest` による旧ハッシュ・サイドカー掃除）、および `0700` 一時ステージディレクトリ経由での `api.cgi`（`build-meta.env`・デプロイ日時環境変数含む）・`.htaccess` 原子的生成（HTTP→HTTPS リダイレクト、事前圧縮 `.br`/`.gz` ネゴシエーションと `immutable` キャッシュ、外部からの `api.cgi` 直接アクセス遮断、ドットファイル・DB 遮断、`/api/*` リライト、静的側と `api.cgi` の CSP/ヘッダ責務分離）
- `PERMISSION_PRESET` (`own` / `group` / `other`) または個別上書きモードに応じたパーミッション設定

---

## 3. 新世代 SQLite スキーマ（v19 / M77）への移行手順

M77 では SQLite スキーマを新世代ベースライン（`PRAGMA user_version = 19`）へ一括刷新しました。主な構造変更は以下のとおりです。

- **外部コンテンツ FTS5 化（案 B）**: `document_fts_map` を廃止し、`documents.seq_id` + `VIRTUAL` 生成列（`title_lower`, `body_lower`）を参照する外部コンテンツ FTS5 へ移行（DB サイズ削減・フォルダリネーム時の再索引撤廃・CGI 検索メモリ削減）。
- **認証レート制限の構造化**: `auth_rate_limits` を廃止し、`auth_backoff_limits` / `auth_burst_limits` の 2 テーブル＋専用インデックスへ分離。
- **制約・インデックス・時刻表現の刷新**: 複合外部キー、ゴミ箱ピン禁止・JSON 妥当性・リンク排他・セッション制約の強化、重複インデックス削除と最適部分／複合インデックス新設、および全時刻列の Unix マイクロ秒 `INTEGER` 化。
- **使用量計上の統一**: `user_storage_usage.templates_bytes` を追加し、リビジョンメモ／ラベル・文書間リンク・テンプレートを単一経路で正確に計上。

### 旧世代 DB（v18 以前）の非破壊エラーガード

v18 以前の SQLite DB ファイル（または `user_version = 0` で既存テーブルを含む未管理 DB）を M77 以降の `tamatsuzura-server` / `tamatsuzura-cgi` / `tamatsuzura-admin` で誤って開いた場合、**DB ファイルや既存行を一切書き換えず即座にエラー（`LegacySchemaVersion`）で停止**し、移行手順を案内します。

### エクスポート＆インポートによる移行手順

1. **アップグレード前（旧バージョン稼働中）**:
   - 各ユーザーで UI の **バックアップエクスポート（JSON または ZIP）** を実行し、文書データを手元へ保存します。
   - 念のため旧バージョンの `tamatsuzura-admin backup --output /path/to/legacy-backup.sqlite3` で旧 SQLite DB の物理バックアップも退避します。
2. **旧 SQLite DB ファイルの退避**:
   - サービスを停止し、既存の `tamatsuzura.sqlite3`（および `-wal` / `-shm` サイドカーファイル）を別ディレクトリへ移動・保管します。
3. **M77 以降のバイナリ配置と新規 v19 DB 初期化**:
   - 新バージョンのバイナリ・静的アセットをデプロイ（`./setup.sh`）し、空の DB ファイルを v19 スキーマとして自動初期化させます。
   - ユーザーアカウントを作成します（オープン登録時はブラウザから登録、クローズド運用時は `tamatsuzura-admin create-user` を使用）。
4. **バックアップのインポート**:
   - 各ユーザーでログインし、UI の **バックアップインポート** から手順 1 でエクスポートした JSON / ZIP を取り込みます。
5. **移行時の仕様上の注意点（非復元項目）**:
   - 現行 UI バックアップ仕様により、**過去の変更履歴（リビジョン履歴）・文書テンプレート・公開共有リンク（トークン／パスコード）・アクティブセッション・揮発性レート制限レコード** はインポート対象外となりリセットされます。必要に応じて新環境で再作成してください。

---

## 4. デプロイ後の手動検証

デプロイ完了後は、必ず [MANUAL_TESTS.md](./MANUAL_TESTS.md) に基づき、共有ホスティング CGI 疎通（MT-11）・実機サーバの API 疎通（MT-2）・UI 統合後の基本保存（MT-1）を検証してください。
検証結果は `MANUAL_TESTS.md` の実施記録テーブルに追記します。
