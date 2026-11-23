# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M18 完了済み。現在は **M19: モバイル執筆 UX・大容量文書性能・Markdown/拡張・I18n の仕上げ** に着手。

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
| M17 | セルフホスト本番デプロイ・管理 CLI・セキュリティ仕上げ | **完了** | [M17.md](./project/history/M17.md) |
| M18 | データ保護・オフライン同期・3-way マージの最終堅牢化 | **完了** | [M18.md](./project/history/M18.md) |
| M19 | モバイル執筆 UX・大容量文書性能・Markdown/拡張・I18n の仕上げ | **進行中** | - |
| M20 | セルフホスト本番運用・管理 CLI・サーバ堅牢性の仕上げ | 未着手 | - |

※ 各マイルストーンの詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

**M19: モバイル執筆 UX・大容量文書性能・Markdown/拡張・I18n の仕上げ**

- [x] Phase 1: モバイル幅 (`<900px`) ソフトキーボード展開時の `.tt-editor-shell` レイアウト修正・iOS `visualViewport.offsetTop` 対応・Safari/iOS 既知制約ドキュメント整備
- [ ] Phase 2: 大容量文書・一括処理の性能最適化（メタデータ入力時シリアライズ解消・Markdown インライン $O(N^2)$ 解消・VDOM 再描画軽減・一括エクスポート省メモリ化＋未同期反映）
- [ ] Phase 3: Markdown・検索ショートカット・UX・アクセシビリティ修正（見出し ID 衝突防止・CSP/相対リンク・日本語 Markdown 構文・検索ショートカット/上限表示・ゴミ箱/削除確認/ページネーション/モーダルフォーカス）
- [ ] Phase 4: Haskell 拡張機構・I18n 仕上げ（`extensionParams` ユーザー別永続化・文書未選択時設定アクセス・`MarkdownFormatter`/`TrimTrailingSpaces` 修正・`index.js`/`src/extensions/` ハードコード文言の I18n 分離）

---

## 未消化の課題 (Backlog)

意図的に先送りした課題や技術的負債は [project/backlog.md](./project/backlog.md) に集約しています。
マイルストーンの計画策定やタスク着手時には必ず確認してください。

---

## 品質と完了条件

各 Phase の実装および開発成果物は、[AGENTS.md](../AGENTS.md) に定める完了条件 (実装6条件、成果物のサブエージェントレビュー等) を満たすことで完了とします。
手動検証が必要な項目は [MANUAL_TESTS.md](./MANUAL_TESTS.md) に手順化してください。
