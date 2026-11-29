# AGENTS.md

TamaTsuzura リポジトリで作業する Antigravity AI エージェントおよび開発者向けの基本指示書です。
セッション開始時に自動的に読み込まれます。運用上の変更が必要になった場合は適宜更新してください。

---

## 1. 最初に読むもの

| ドキュメント | 用途・タイミング |
| --- | --- |
| [docs/PROJECT.md](docs/PROJECT.md) | 現在地・進行中のマイルストーン・次の Phase。`SessionStart` フックの自動通知で不足する場合や、**開発タスク（実装・マイルストーン作業）に着手するときに読むこと** |
| [docs/CODING_RULES.md](docs/CODING_RULES.md) | 規約の目次（[プロジェクト規約](docs/coding_rules_project.md) / [Haskell規約](docs/coding_rules_haskell.md)）。**コード変更前に読むこと**（`src/` 配下編集時は [src/AGENTS.md](src/AGENTS.md) も自動適用） |

---

## 2. オンデマンド参照

全文を無差別に読まず、タスクに必要な節だけを参照してください。

| ドキュメント | 参照するタイミング |
| --- | --- |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | プロダクト全体の機能要件・制約を確認・調整するとき |
| [docs/project/milestones.md](docs/project/milestones.md) | 各マイルストーンの詳細スコープ・完了条件を確認するとき |
| [docs/project/backlog.md](docs/project/backlog.md) | 意図的な先送り課題・技術的負債を確認または追記するとき |
| [docs/project/architecture.md](docs/project/architecture.md) | 全体アーキテクチャ・データフローを確認・改定するとき |
| [docs/project/features.md](docs/project/features.md) | 各機能の設計方針・データ構造を確認・改定するとき |
| [docs/project/tech_stack.md](docs/project/tech_stack.md) | 採用技術や選定理由を確認するとき |
| [docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md) | 自動テスト不可領域（UI/Wasm/オフライン/デプロイ等）を検証・手順化するとき |
| [docs/LIVE_TESTS.md](docs/LIVE_TESTS.md) | 実稼働サーバ向け外部 API / Playwright E2E テストおよびテストユーザー削除を実行するとき |
| [docs/BROWSER_COMPATIBILITY.md](docs/BROWSER_COMPATIBILITY.md) | 対象ブラウザ方針および Safari / iOS 固有の既知制約・回避策を確認するとき |
| [docs/DEV.md](docs/DEV.md) / [docs/DEPLOY.md](docs/DEPLOY.md) | 開発環境・ビルド実行・デプロイ手順を確認するとき |
| `git log` | 過去の設計意図やトレードオフを調査するとき |

---

## 3. コマンド体系と実行方針

ビルド・テスト・Lint は `scripts/` 配下のラッパースクリプトを**単独コマンド**で実行します（パイプラインやコマンド置換を繋がない）。

| コマンド | 用途 |
| --- | --- |
| `scripts/check.sh` | build → test → lint を一括実行。全ログは `.check.log` に出力し、失敗時は末尾 30 行を表示する（詳細は `.check.log` を確認） |
| `scripts/build.sh` | プロジェクト全体のビルド（ネイティブ Haskell + Wasm クライアント。`SKIP_WASM=1` で Wasm 省略可） |
| `scripts/build-wasm.sh` | Wasm クライアント（`cabal.project.wasm`）単体ビルド |
| `scripts/test.sh` | テストスイートの実行 |
| `scripts/lint.sh` | 静的解析 (`hlint`) の実行 |
| `scripts/run-server.sh` | 開発用サーバの起動 |

※ 本番ビルド・デプロイ梱包（`scripts/build-server.sh`, `scripts/build-client.sh`, `scripts/package-deploy.sh`）は [docs/DEV.md](docs/DEV.md)、実稼働テスト・掃除（`scripts/test-live-api.sh`, `scripts/test-live-e2e.sh`, `scripts/cleanup-live-test-users.sh`）は [docs/LIVE_TESTS.md](docs/LIVE_TESTS.md) を参照してください。

### サンドボックス / Docker 実行方針
- 各スクリプトはホストに `stack` / `hlint` / `wasm32-wasi-cabal` がある場合はホスト側ツールを優先し、未導入環境または `USE_DOCKER=1` 指定時に Docker Compose (`docker/docker-compose.yml`) へフォールバックします。
- まず標準サンドボックス (`BypassSandbox: false`) で実行し、Docker ソケット (`/var/run/docker.sock`) へのアクセスや依存取得でブロックされた場合のみ最小範囲で `BypassSandbox: true` を使用します。

---

## 4. ディレクトリ構造

主要ルート構成（パッケージ依存境界は [docs/project/architecture.md](docs/project/architecture.md)・[src/AGENTS.md](src/AGENTS.md)、ビルド・開発手順は [docs/DEV.md](docs/DEV.md)、技術・ツール構成は [docs/project/tech_stack.md](docs/project/tech_stack.md) を参照）。

- `src/`: Haskell パッケージ群（`common` / `server` / `client` / `extension-api` / `extensions`）および `src/AGENTS.md`
- `docs/`: 要件・設計・規約・OpenAPI 仕様・手動/実稼働テスト手順・完了記録 (`docs/project/history/`)
- `scripts/`: ビルド・テスト・Lint・デプロイ梱包・実稼働テストのラッパースクリプト
- `docker/` / `e2e/` / `deploy_assets/`: 開発用コンテナ、Playwright E2E テスト、CGI デプロイ資産
- `.agents/`: Antigravity カスタマイズ（`skills/`, `hooks.json`, `hooks/`）

---

## 5. 作業の進め方

1. **現在地確認**: [docs/PROJECT.md](docs/PROJECT.md) を読み、対象マイルストーンと次の Phase を把握する。
2. **Phase 分割**: タスクが大きい場合は複数の Phase に分解して [docs/PROJECT.md](docs/PROJECT.md) の「次のタスク」にチェックリスト化する。マイルストーンの追加・再編はスキル `add-milestone` を用いる。
3. **実装・作業**: 各 Phase の作業を実施する。要件の曖昧さや設計の分岐点は独断で進めず、`ask_question` 等で選択肢を整理してユーザーへ確認する。
4. **完了条件の充足**: 下記「6. 完了条件」をすべて満たすまで完了とみなさない。
5. **進捗更新・記録**: [docs/PROJECT.md](docs/PROJECT.md) を更新し、Phase 単位でコミットする。

---

## 6. 完了条件

### 6-1. 実装完了条件 (コード変更を伴う Phase)

以下 6 条件をすべて満たした時点で完了とします。

1. **テスト**: `scripts/test.sh` がエラーゼロで全件パスすること。
2. **Lint**: `scripts/lint.sh` が警告ゼロでパスすること（1〜2 は `scripts/check.sh` で一括検証可）。
3. **AI コードレビュー**: スキル `deliverable-review` を実行し、客観的な品質・設計・規約チェックを通過すること。
4. **再検証**: 指摘修正でコードを変更した場合は、必ず 1〜3 を再通過すること。
5. **ドキュメント同期**:
   - Web API 変更時: [docs/api/openapi.yaml](docs/api/openapi.yaml) を同期更新。
   - 先送り課題・技術的負債発生時: [docs/project/backlog.md](docs/project/backlog.md) に追記。
   - 自動テスト不可の挙動（UI / Wasm / オフライン同期 / デプロイ等）を追加・変更・廃止時: 「目視確認が必要」と放置せず、第三者が再現できる手順を [docs/MANUAL_TESTS.md](docs/MANUAL_TESTS.md) に**同一コミット**で同期更新・削除（エージェントが実機確認できない場合も手順更新までを責務とする）。
   - タスク進捗: [docs/PROJECT.md](docs/PROJECT.md) を更新。
6. **コミット**: 下記「7. コミット規約」に従って作成すること。

### 6-2. 実装以外の成果物（設計・仕様書・手順書・設定等）

1. **整合性確認**: 既存の要件・アーキテクチャ・関連ドキュメントと矛盾がないこと。
2. **AI 成果物レビュー**: 必要に応じてスキル `deliverable-review` を実行し、独立コンテキストの客観レビューを通過すること。
3. **指摘反映・再検証**: 指摘事項を反映し、品質を確認すること。
4. **進捗更新とコミット**: [docs/PROJECT.md](docs/PROJECT.md) を更新し、規約に沿ってコミットすること。

---

## 7. コミット規約

- **粒度**: 原則として Phase 単位（または独立した 1 タスク単位）。
- **Subject**: 英語 1 行で簡潔に記述し、先頭に対象マイルストーンまたは領域を明記する。
  - 例: `M1: Implement document CRUD REST API on Warp server`
  - 例: `docs: Add milestone M4 for revision diff management`
- **Body**: 「何をしたか」の羅列ではなく、**なぜその設計にしたか・何を割り切ったか（トレードオフ）** を中心に記述する。
- **クリーンなツリー**: コミット前に `git status` で一時ファイルや不要な未追跡ファイルがないことを確認する。

---

## 8. Antigravity カスタマイズ

- **スキル (`.agents/skills/`)**:
  - `deliverable-review`: 実装・設計・ドキュメント・設定成果物の体系的な客観レビュー手順と共通ルール。
  - `add-milestone`: マイルストーン追加・変更・完了アーカイブ時のドキュメント同期手順。
- **フック (`.agents/hooks.json`)**:
  - `SessionStart` で現在のマイルストーン・残タスクを軽量通知する。ビルド等の重い処理は同期ブロックを避けるためフックには組み込まない。
