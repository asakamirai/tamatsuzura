# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

**M0〜M12 が完了しました。次は最終マイルストーン M13（セルフホスト実運用・アカウント管理・セキュリティ強化）に着手します。**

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
| M13 | セルフホスト実運用・アカウント管理・セキュリティ強化 | **進行中** | — |

※ 各マイルストーンの詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

### M13: セルフホスト実運用・アカウント管理・セキュリティ強化
- [x] Phase 1: クローズド運用向け管理 CLI（ユーザー作成・パスワードリセット・アカウント削除・期限切れセッション掃除）および `/api/health` 登録可否通知＋認証 UI 連動
- [x] Phase 2: ユーザー向けアカウント・セッション管理（パスワード変更・表示名変更・全端末セッション強制失効 `deleteUserSessions`・スライディングセッション延長 `touchSessionAt`・OpenAPI/UI 接続）
- [ ] Phase 3: セキュリティ・運用保守強化（認証ボディ上限分離＆ブルートフォース制限、HTTP セキュリティヘッダ、Cookie `Path`/`X-Forwarded-Port`、SQLite オンラインバックアップ＆ジャーナルモード選択、`setup.sh` 掃除＆`&` エスケープ、Warp バインド指定＆ETag、CGI JSON 500 保護）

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
