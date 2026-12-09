# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M61 完了済み。現在は **M62（文書ごとの Markdown プレビュー状態ローカル記憶）** を進行中です（Phase 1 完了、次: Phase 2）。

| マイルストーン | 内容 | 状態 | 完了記録 |
| --- | --- | --- | --- |
| M0〜M61 | 基盤・MVP・認証・差分・拡張・PWA・性能・セキュリティ・コンパクト UI・マクロ・パスワード表示切替・品質修正＆印刷対応・執筆統計＆形式変換コピー・ライブアウトライン＆折りたたみ＆不可視文字・執筆表示カスタマイズ＆Zen＆分割ペイン強化・縦書きプレビュー＆縦書き HTML 出力・文書クイックスイッチャー＆拡張コマンドパレット・ピン留め＆フォルダ階層ツリー＆文書複製・JSON バックアップ復元＆フォルダ階層 ZIP 一括出力・保存前差分確認＆インライン差分＆Side-by-Side 比較・ユーザー設定／ショートカット／マクロ／カーソル位置のマルチ端末サーバ同期・フロントエンド事前圧縮＆ハッシュキャッシュバスティング＆Wasm 起動・復旧体験改善・クライアント／CSS／サーバストレージのモジュール分割リファクタリング・GitHub Actions CI ワークフロー整備・ブラウザタブタイトルへの文書タイトル表示・Markdown タスクリストのチェックボックス状態視認性向上・サイドバー文書行のピン留めアイコン化＆行メニュー導入・サイドバー上部フィルタ＆フォルダ階層ツリー折りたたみと一覧表示領域の拡張（全 62 件） | **完了** | [完了履歴一覧](./project/history/README.md) |
| M62 | 文書ごとの Markdown プレビュー状態ローカル記憶（ブラウザ／PWA 共通・端末設定 ON/OFF 対応） | **進行中** | - |

※ 各マイルストーンの詳細は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

- [x] **M62 Phase 1**: IndexedDB `doc_view_modes`（`DB_VERSION = 7`・複合主キー `["ownerId", "docId"]`・LRU 500 件）・端末ローカル設定 `rememberDocViewMode`（ON/OFF・既定 ON）・MVU 記憶／復元／一時フォールバック非上書き／起動レース遅延適用／ライフサイクル連携（`local-*` 昇格・完全削除・ログアウト・マルチタブ）の実装と単体テスト（JS + Haskell・`scripts/check.sh` 通過）
- [ ] **M62 Phase 2**: Playwright E2E 検証（複数文書記憶・リロード／URL 直接アクセス復元・一時フォールバック非上書き・ON/OFF 切替・モバイル狭幅・オフライン・ログアウト消去＋既存 E2E リグレッション確認）、`docs/MANUAL_TESTS.md`（PWA 確認含む）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M62.md`・`docs/PROJECT.md` の同期更新および完了アーカイブ

※ 完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md)、実稼働テスト手順は [LIVE_TESTS.md](./LIVE_TESTS.md) を参照。
