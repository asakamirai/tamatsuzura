# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

**現在進行中: M8 (デプロイ手段の整備 — 共有ホスティング CGI 向けパッケージング・インストーラ)**

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0 | プロジェクト骨格と開発基盤の整備 | **完了** | [M0.md](./project/history/M0.md) |
| M1 | MVP サーバ (文書 CRUD + CGI / Warp 両対応) | **完了** | [M1.md](./project/history/M1.md) |
| M2 | MVP クライアント (モバイルファースト Miso/Wasm UI) | **完了** | [M2.md](./project/history/M2.md) |
| M3 | 認証・ユーザ管理 (CGI 互換 SQLite セッション) | **完了** | [M3.md](./project/history/M3.md) |
| M4 | 差分管理 Phase 1 (リビジョン履歴) | **完了** | [M4.md](./project/history/M4.md) |
| M5 | Haskell 拡張機構 (MVP: 同梱拡張) | **完了** | [M5.md](./project/history/M5.md) |
| M6 | PWA / オフライン対応と同期 | **完了** | [M6.md](./project/history/M6.md) |
| M7 | 差分管理 Phase 2 (リビジョン比較・マージ) | **完了** | [M7.md](./project/history/M7.md) |
| M8 | デプロイ手段の整備 (CGI パッケージング・インストーラ) | **進行中** | - |
| M9 | Wasm 本番バイナリサイズ最適化 (`wasm-opt`) | 未着手 | - |

※ 各マイルストーンの詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

### M8: デプロイ手段の整備
- [ ] **Phase 1**: 本番 CGI 配置向けアプリ対応（クライアントのサブディレクトリ相対 API ベース解決、サーバのセッション Cookie 名環境変数カスタマイズ）
- [ ] **Phase 2**: ビルド・デプロイバンドル生成スクリプト整備（`scripts/package-deploy.sh` 等）
- [ ] **Phase 3**: デプロイ資材・インストーラのゼロベース作成（`deploy_assets/` 一式、既存環境変数制御、`.gitignore` 同期）
- [ ] **Phase 4**: `--dry-run`・疑似 CGI 疎通検証およびドキュメント同期（`DEPLOY.md` / `MANUAL_TESTS.md`）

※ マイルストーンの新規追加や調整は Antigravity スキル `add-milestone` を利用してください。
完了時は記録を [project/history/](./project/history/) へ移行し、この節を更新します。

---

## 未消化の課題 (Backlog)

意図的に先送りした課題や技術的負債は [project/backlog.md](./project/backlog.md) に集約しています。
マイルストーンの計画策定やタスク着手時には必ず確認してください。

---

## 品質と完了条件

各 Phase の実装および開発成果物は、[AGENTS.md](../AGENTS.md) に定める完了条件 (実装6条件、成果物のサブエージェントレビュー等) を満たすことで完了とします。
手動検証が必要な項目は [MANUAL_TESTS.md](./MANUAL_TESTS.md) に手順化してください。
