# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

**M0〜M16 完了済み。現在は M17（セルフホスト本番デプロイ・管理 CLI・セキュリティ仕上げ）を進行中です。**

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
| M8 | デプロイ手段の整備 (CGI パッケージング・インストーラ) | **完了** | [M8.md](./project/history/M8.md) |
| M9 | Wasm 本番バイナリサイズ最適化 (`wasm-opt`) | **完了** | [M9.md](./project/history/M9.md) |
| M10 | オフライン完全対応・データ保護・競合解決の堅牢化 | **完了** | [M10.md](./project/history/M10.md) |
| M11 | 日常執筆の実用性向上（ページネーション・UX・Markdown・モバイル） | **完了** | [M11.md](./project/history/M11.md) |
| M12 | 数 MB 文書・長期運用向け差分エンジンとストレージ性能最適化 | **完了** | [M12.md](./project/history/M12.md) |
| M13 | セルフホスト実運用・アカウント管理・セキュリティ強化 | **完了** | [M13.md](./project/history/M13.md) |
| M14 | クライアント大規模文書性能・32-bit Wasm メモリ最適化・PWA 安定化 | **完了** | [M14.md](./project/history/M14.md) |
| M15 | オフライン同期・データ整合性・マルチタブ競合の完全解消 | **完了** | [M15.md](./project/history/M15.md) |
| M16 | モバイルファースト UI・日常執筆 UX・Haskell 拡張の実用化 | **完了** | [M16.md](./project/history/M16.md) |
| M17 | セルフホスト本番デプロイ・管理 CLI・セキュリティ仕上げ | **進行中** | — |

※ 各マイルストーンの詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

### M17: セルフホスト本番デプロイ・管理 CLI・セキュリティ仕上げ
- [x] Phase 1: デプロイパイプライン・管理 CLI 拡充・スクリプト／OpenAPI 同期（`tamatsuzura-admin` のビルド・同梱・配置、`backup` `0600` 権限強制、`list-users`/`unlock-user`/`purge-rate-limits`/`purge-trash`・`reset-password` ロック解除・`delete-user` レート制限掃除・`--password-stdin` 推奨、`setup.sh` 静的アセットアトミック配置＋`other` 権限ガイド、`run-server.sh` Docker 環境変数転送、`README.md`・`openapi.yaml` 同期）
- [x] Phase 2: 認証・HTTP セキュリティ強化（ログイン・登録・パスワード変更の IP＋ユーザー名複合レート制限、HSTS `includeSubDomains` 環境変数設定化と `.htaccess` 整合、CSP `form-action 'self'`、`.htaccess` DB 遮断 `[NC]`）
- [ ] Phase 3: CGI/Warp 堅牢性・SQLite 最適化（CGI 未捕捉例外の WAI ミドルウェア捕捉、Warp `setOnExceptionResponse` JSON 500・`Server` ヘッダ抑止、1 リクエスト内 SQLite 接続多重 open/close 解消、`PRAGMA journal_mode` 検証、2 版比較トランザクション外 diff、スライディングセッション延長見直し＋手動検証更新）

---

## 未消化の課題 (Backlog)

意図的に先送りした課題や技術的負債は [project/backlog.md](./project/backlog.md) に集約しています。
マイルストーンの計画策定やタスク着手時には必ず確認してください。

---

## 品質と完了条件

各 Phase の実装および開発成果物は、[AGENTS.md](../AGENTS.md) に定める完了条件 (実装6条件、成果物のサブエージェントレビュー等) を満たすことで完了とします。
手動検証が必要な項目は [MANUAL_TESTS.md](./MANUAL_TESTS.md) に手順化してください。
