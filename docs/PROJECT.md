# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M92（全 93 件）が完了済みです。現在は **M93（過去リビジョンの削除によるデータ使用量削減機能）** に着手しています。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M92 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）〜全 6 段階実装（M75〜M80）・Android PWA 切替 UX 改善（M81〜M86）・文書起動時の視覚的ちらつき解消（M87）・文書表示起動の物理高速化（M88）・アプリケーションアイコン刷新（M89）・括弧開き側削除時の閉じ括弧連動削除廃止（M90）・全角空白（`U+3000`）インデント改行時維持対応（M91）・文書別ストレージ使用量（過去リビジョン含む）取得確認機能（M92）（全 93 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M93 | 過去リビジョンの削除によるデータ使用量削減機能（Web API・アプリ UI・管理 CLI・v19→v20 移行・通常負荷ゼロ） | **進行中** | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画・評価カタログは [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計は [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

- [ ] **M93 Phase 1**: SQLite v19→v20 移行・共通 DTO・サーバ削除 API・クォータ整合・管理 CLI・OpenAPI 契約
- [ ] **M93 Phase 2**: クライアント UI・遅延 CSS・日英 i18n・E2E 検証・ドキュメント同期＆完了アーカイブ

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
