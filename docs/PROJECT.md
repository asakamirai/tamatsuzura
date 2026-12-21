# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

計画済みマイルストーン M0〜M80 が完了済み。現在、Android PWA アプリ切替時の UX 向上に向けた調査・計画フェーズとして **M81（UX 改善観点の洗い出し）** に着手しています（後続 **M82** で技術評価・採否決定・実装マイルストーン M83〜 の起票を実施予定）。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M80 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・印刷・執筆統計・ライブアウトライン・縦書き・クイックスイッチャー・ピン留め／フォルダツリー・バックアップ／ZIP・保存前差分／Side-by-Side・マルチ端末同期・配信最適化／CI・FTS5・一括操作／テンプレート・リビジョン／ドラフト／3-way マージ・拡張 v2・モバイル／テーマ／i18n・アカウント／公開共有・セルフホスト／実 CGI・文書ダイレクト起動高速化・全体リファクタリング設計（M74）および全 6 段階実装（M75〜M80：全 50 項目完了）（全 81 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M81 | Android PWA アプリ切替時の UX 改善観点の洗い出し | **進行中** | — |
| M82 | Android PWA アプリ切替 UX 改善の技術評価・採否決定および実装マイルストーン（M83〜）起票 | 未着手 | — |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md)、全体リファクタリング設計・全 50 項目カタログは [project/refactoring/README.md](./project/refactoring/README.md)、先送り課題・次期メジャーリリースでの過渡期 API エイリアス撤去トラッキングは [project/backlog.md](./project/backlog.md) を参照してください。

---

## 次のタスク

### M81: Android PWA アプリ切替時の UX 改善観点の洗い出し
- [ ] Android Chrome PWA のアプリ切替・バックグラウンド破棄挙動と現行 TamaTsuzura クライアント実装の棚卸し
- [ ] UX 改善観点の網羅的洗い出しと `docs/project/android-pwa-switching/{README,perspectives}.md` 作成
- [ ] `deliverable-review` による網羅性・整合性レビュー、指摘反映、および完了アーカイブ

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
