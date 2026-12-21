# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

計画済みマイルストーン M0〜M81 が完了済み（M81 で Android PWA アプリ切替 UX 改善の全 5 カテゴリ・28 観点を策定）。現在 **M82（技術評価・採否決定および実装マイルストーン M83〜 起票）の Phase 1 が完了** し、**Phase 2（ユーザーとの採否決定・M83〜 起票）** の確認待ちです。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M81 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）および全 6 段階実装（M75〜M80）・Android PWA アプリ切替 UX 観点洗い出し（M81）（全 82 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M82 | Android PWA アプリ切替 UX 改善の技術評価・採否決定および実装マイルストーン（M83〜）起票 | **進行中** | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、Android PWA 切替 UX 改善計画は [project/android-pwa-switching/README.md](./project/android-pwa-switching/README.md)、全体リファクタリング設計・全 50 項目カタログは [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・次期メジャーリリースでの過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

### M82: Android PWA アプリ切替 UX 改善の技術評価・採否決定および実装マイルストーン起票
- [x] **Phase 1**: ベースライン実測（Wasm 肥大化内訳・JS/CSS 内訳・起動タイムライン・V8 コードキャッシュ・メモリ水位）および全 28 観点の評価カタログ `docs/project/android-pwa-switching/evaluation.md` 作成・客観レビュー
- [ ] **Phase 2**: ユーザーとの採否決定、実装マイルストーン（M83〜）起票、および完了アーカイブ（← 次）

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
