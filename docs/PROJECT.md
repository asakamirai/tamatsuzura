# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M79（全 80 件）完了済み。現在 **M80（全体リファクタリング Phase F：API 名前空間刷新・カーソルページネーション・横断命名／粒度仕上げ）** の Phase 1〜2 が完了し、最終 Phase 3 へ進行中です（最終マイルストーン）。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M79 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）・Phase A P0 修正（M75）・Phase B 共通層＆拡張 v3 刷新（M76）・Phase C サーバ基盤／新世代 DB／API 契約＆CGI 最適化（M77）・Phase D UI 全面合理化＋CSS `@layer`／密度トークン＋JS／IDB v9 刷新（M78）・Phase E クライアント Haskell 状態モデル／モジュール＆I18n 刷新＋JS 疑似クリック廃止（M79）（全 80 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M80 | 全体リファクタリング Phase F：API 名前空間刷新（過渡期エイリアス併置）・カーソルページネーション・横断命名／粒度仕上げ（4 件） | 進行中（Phase 2 完了） | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、全体リファクタリング設計・全 50 項目カタログ（うち `RF-WEB-04`・`RF-UI-04` の 2 件は M75/M78 へ段階分割）は [project/refactoring/README.md](./project/refactoring/README.md) を参照してください。

---

## 次のタスク

**M80: 全体リファクタリング Phase F（API 名前空間刷新・カーソルページネーション・横断命名／粒度仕上げ）**

- [x] **Phase 1**: API 名前空間・HTTP メソッド・タグ/フォルダ対称化＆過渡期エイリアス（`RF-API-05` `/api/auth/*` vs `/api/me/*` 分離・`POST /api/me/delete`・`PUT /api/documents/{id}/share`・`POST /api/tags/delete`・`GET /api/templates/{id}`・`?tag=...` 反復クエリ・`PUT /api/me/trash-retention` 専用応答・冗長配列整理・`Idempotency-Key` 200/201 明確化＋1 リリース過渡期ルートエイリアス併置、クライアント・OpenAPI・Live API・E2E 同期）
- [x] **Phase 2**: カーソルページネーション導入＆`total`／バックリンク件数仕様統一（`RF-API-06` `GET /api/documents`・`GET /api/documents/{id}/revisions` 不透明 `next_cursor` 導入、`BacklinksResponse` の `returned_count` / `truncated` 統一、クライアント追加読込簡素化、OpenAPI・契約テスト・Live API・E2E 同期）
- [ ] **Phase 3**: 横断命名統一・巨大関数分割・死蔵ラッパ撤去・最終検証＆完了アーカイブ（`RF-XCT-01` 全パッケージ命名統一、`RF-XCT-02` 巨大関数分割・死蔵／no-op ラッパ撤去、旧ルートエイリアス撤去トラッキングの `backlog.md` 記録、全検証・全ドキュメント同期・M80 完了アーカイブ）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
