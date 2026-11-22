# deploy_assets

共有ホスティング等の Apache + CGI 環境へ TamaTsuzura をデプロイするための資材一式です。
背景・環境変数仕様・手動検証手順は [../docs/DEPLOY.md](../docs/DEPLOY.md) および [../docs/MANUAL_TESTS.md](../docs/MANUAL_TESTS.md) を参照してください。

## 配置レイアウト

Web 公開ディレクトリ (`PUBLIC_DIR`) と Web ルート外の内部ディレクトリ (`INTERNAL_DIR`) を厳密に分離します。

```text
<INTERNAL_DIR>/                    (Web ルート外)
├── bin/tamatsuzura-cgi            CGI 実行バイナリ
└── data/tamatsuzura.sqlite3       SQLite データベース (WAL ファイル含む)

<PUBLIC_DIR>/                      (公開 URL: <PUBLIC_ORIGIN><PUBLIC_URL_PATH>/)
├── index.html, index.js, sw.js, ...  クライアント静的資産 (dist/web/)
├── icons/...
├── api.cgi                        環境変数を渡して内部バイナリを exec する薄いラッパ
└── .htaccess                      /api/* リライト・MIME・キャッシュ再検証・防御ルール
```

## 同梱ファイル一覧

| ファイル | 役割 |
| --- | --- |
| `setup.sh` | デプロイ先ホスト上で実行するインストーラ (`--dry-run` 対応) |
| `deploy.conf.example` | 環境固有設定のテンプレート (`deploy.conf` へコピーして使用。`deploy.conf` は `.gitignore` 済み) |
| `templates/api.cgi.in` | 公開ディレクトリへ生成する `api.cgi` のテンプレート |
| `templates/htaccess.in` | 公開ディレクトリへ生成する `.htaccess` のテンプレート |

## デプロイ手順

### 1. 設定ファイルの作成 (初回のみ)

```bash
cp deploy_assets/deploy.conf.example deploy_assets/deploy.conf
vi deploy_assets/deploy.conf
```

主な設定項目:

| 項目 | 説明 |
| --- | --- |
| `INTERNAL_DIR` | 内部ディレクトリ。`$HOME` そのものや `PUBLIC_DIR` 配下は指定不可 |
| `PUBLIC_DIR` | Apache 公開ディレクトリ |
| `PUBLIC_URL_PATH` | 公開 URL のパスプレフィックス（例: `"/editor"`、オリジン直下なら `""`） |
| `PUBLIC_ORIGIN` | 公開オリジン（例: `"https://example.com"`、末尾スラッシュなし） |
| `USE_HTTPS` | HTTPS 公開時は `true`（`TAMATSUZURA_COOKIE_SECURE=always`） |
| `ALLOW_REGISTRATION` | ブラウザからの新規ユーザー登録許可（`true` / `false`） |
| `COOKIE_NAME` | セッション Cookie 名（既定 `tamatsuzura_session`、同一オリジン複数アプリ運用時に変更） |
| `SESSION_TTL_SECONDS` | セッション有効期間秒数（`60..31536000`、既定 `604800`） |
| `DB_BUSY_TIMEOUT_MS` | SQLite `busy_timeout` ミリ秒（`0..300000`、既定 `5000`） |
| `TRUST_PROXY_HEADERS` | リバースプロキシの `X-Forwarded-*` ヘッダ信頼（`true` / `false`） |
| `PERMISSION_PRESET` | `own`（suexec 等で自アカウント実行、既定）または `other`（Web サーバ別ユーザ実行） |

### 2. ビルドとバンドル作成 (開発環境)

```bash
scripts/build-server.sh && scripts/build-client.sh
scripts/package-deploy.sh
# => dist/tamatsuzura-deploy.tar.gz
```

`scripts/build-server.sh` はデプロイ先との glibc 互換性確保のため Docker 利用可能時は既定で Docker 環境でビルドします（ホスト `stack` 強制は `USE_DOCKER=0`）。`deploy_assets/deploy.conf` が存在する場合はバンドル内へ自動同梱されます。

### 3. 転送とインストール (デプロイ先ホスト)

```bash
scp dist/tamatsuzura-deploy.tar.gz <host>:~/
ssh <host>
tar xzf tamatsuzura-deploy.tar.gz
cd deploy
./setup.sh --dry-run
./setup.sh
```

### 4. 疎通確認

```bash
curl -i https://example.com/editor/api/health
curl -i https://example.com/editor/
```

サブディレクトリ配置の場合、生成された `.htaccess` により末尾スラッシュなしのアクセス (`https://example.com/editor`) も自動的に `https://example.com/editor/` へリダイレクトされ、クライアントは `window.location.pathname` から自動的に `/editor/api/...` を解決します。

## 更新 (2 回目以降)

開発環境で再度 `scripts/build-server.sh && scripts/build-client.sh && scripts/package-deploy.sh` を実行し、バンドルを転送・展開して `./setup.sh` を再実行します。

- 既存の SQLite データベース (`<INTERNAL_DIR>/data/tamatsuzura.sqlite3`) は保持されます。
- CGI バイナリ・`api.cgi`・`.htaccess` は一時ファイルへ書き出してから `mv` で原子的に差し替えます。

## トラブルシュート

| 症状 | 原因と対処 |
| --- | --- |
| `/api/health` が `404` または `api.cgi` の中身がそのまま表示される | ホスト側で `.cgi` 実行が許可されていないか `.htaccess` の `AllowOverride` が制限されています。Apache 設定で `ExecCGI` および `AddHandler cgi-script .cgi` が有効か確認してください。 |
| `/api/health` が `500` でエラーログに `unable to open database file` や権限エラーが出る | Web サーバが別ユーザで動作している可能性があります。`deploy.conf` の `PERMISSION_PRESET="other"` に変更して `./setup.sh` を再実行してください。 |
| `/api/health` が `500` で共有ライブラリエラー (`GLIBC_*` / `libgmp.so.10` 等) が出る | 開発環境とデプロイ先ホストの OS・アーキテクチャ（`x86_64` Linux）・`glibc` / `libgmp` 互換性が一致していません。ターゲットホストと互換性のある環境（Docker コンテナ等）で `scripts/build-server.sh` をビルドしてください。 |
| ログインや保存など状態変更 API が `403` (`Origin` 不一致) になる | リバースプロキシ配下で TLS 終端されており、CGI 側に `HTTPS=on` が渡っていない可能性があります。`deploy.conf` で `TRUST_PROXY_HEADERS=true` を設定して再実行してください。 |
| サブディレクトリ配置で画面や API 接続が壊れる | `.htaccess` の `mod_rewrite` リダイレクトが効かず末尾スラッシュなし（例: `/editor`）のまま配信されている可能性があります。`AllowOverride FileInfo` を確認するか、末尾スラッシュ付き（`/editor/`）でアクセスしてください。 |
| `USE_HTTPS=true` のまま HTTP でアクセスするとログイン状態が維持されない | `Secure` 属性付き Cookie は平文 HTTP では送信されません。HTTPS でアクセスするか、検証用途のみ `USE_HTTPS=false` にしてください。 |
