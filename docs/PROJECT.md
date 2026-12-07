# PROJECT.md

プロジェクトの**現在地**と**次に行うべきタスク**を記録するドキュメントです。
本ファイルは常に短く簡潔に保ちます (目安 80 行以内)。
完了したタスクの詳細な記録は [project/history/](./project/history/) にマイルストーン単位で切り出します。

作業の進め方および実装完了条件は [AGENTS.md](../AGENTS.md) を参照してください。

---

## 現在地

M0〜M43 完了済み。次は **M44: パスワード入力フォームの表示／非表示切替オプション対応** に着手予定。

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
| M19 | モバイル執筆 UX・大容量文書性能・Markdown/拡張・I18n の仕上げ | **完了** | [M19.md](./project/history/M19.md) |
| M20 | セルフホスト本番運用・管理 CLI・サーバ堅牢性の仕上げ | **完了** | [M20.md](./project/history/M20.md) |
| M21 | クライアントデータ保護・オフライン整合性・拡張/Markdown UX の修正 | **完了** | [M21.md](./project/history/M21.md) |
| M22 | サーバ運用安全性・認証バースト防御と大容量差分/マージ省メモリ化 | **完了** | [M22.md](./project/history/M22.md) |
| M23 | 実稼働サーバ向け外部自動テスト基盤とテストユーザー削除ツール | **完了** | [M23.md](./project/history/M23.md) |
| M24 | ルビ記法（および傍点）の方式検討・対応と変換/入力/出力支援 | **完了** | [M24.md](./project/history/M24.md) |
| M25 | 文書ごとの一意 URL（ディープリンク）と履歴ナビゲーション対応 | **完了** | [M25.md](./project/history/M25.md) |
| M26 | 小型画面向けコンパクトレイアウト設定とエディタ上部メニュー最適化 | **完了** | [M26.md](./project/history/M26.md) |
| M27 | エディタ下段（ステータスバー・拡張クイックバー）のコンパクト化対応 | **完了** | [M27.md](./project/history/M27.md) |
| M28 | スマートフォン片手操作向けボトム操作バー・キーボード統合バー対応 | **完了** | [M28.md](./project/history/M28.md) |
| M29 | 文書ごとのカーソル・スクロール位置の自動記憶と復元 | **完了** | [M29.md](./project/history/M29.md) |
| M30 | エディタ・Markdown 装飾の標準キーボードショートカット対応 | **完了** | [M30.md](./project/history/M30.md) |
| M31 | PC ブラウザ向けショートカットキーのカスタマイズ対応（影響評価ゲート付き） | **完了** | [M31.md](./project/history/M31.md) |
| M32 | サーバ・デプロイ・ビルド系セキュリティ強化 | **完了** | [M32.md](./project/history/M32.md) |
| M33 | クライアント・PWA・IndexedDB セキュリティ強化 | **完了** | [M33.md](./project/history/M33.md) |
| M34 | 文書一覧の文書を開くボタンのリンク化検討と対応（影響評価ゲート付き） | **完了** | [M34.md](./project/history/M34.md) |
| M35 | 整理パネルのフォルダ・タグ入力向け独自候補 UI 対応 | **完了** | [M35.md](./project/history/M35.md) |
| M36 | 正常系メッセージのフローティング・トースト化と通知分類の整理 | **完了** | [M36.md](./project/history/M36.md) |
| M37 | サブディレクトリ配置での Service Worker 更新デッドロック解消と無ノイズ自動移行 | **完了** | [M37.md](./project/history/M37.md) |
| M38 | デプロイバージョン・更新日時・Service Worker 稼働状態の確認機能 | **完了** | [M38.md](./project/history/M38.md) |
| M39 | 文書一覧画面（サイドバー）のコンパクト表示対応と検索／フィルタ折りたたみ | **完了** | [M39.md](./project/history/M39.md) |
| M40 | ヘッダメニュー・表示設定バー・通知バナー・認証画面等のコンパクト表示対応 | **完了** | [M40.md](./project/history/M40.md) |
| M41 | エディタ内サブパネル群（検索置換・整理・リビジョン履歴・拡張機能管理）のコンパクト表示対応 | **完了** | [M41.md](./project/history/M41.md) |
| M42 | モーダル画面群（確認・エクスポート・コマンドパレット・アカウント・ショートカット・3-way マージ・バージョン情報）のコンパクト表示対応 | **完了** | [M42.md](./project/history/M42.md) |
| M43 | キーボードマクロ（操作レコーディング・複数スロット管理・繰り返し再生）対応 | **完了** | [M43.md](./project/history/M43.md) |
| M44 | パスワード入力フォームの表示／非表示切替オプション対応 | 進行中 (Phase 1 完了) | - |

※ 詳細な目的・完了条件は [project/milestones.md](./project/milestones.md) を参照してください。

---

## 次のタスク

### M44: パスワード入力フォームの表示／非表示切替オプション対応
- [x] Phase 1: 全 5 パスワード欄の個別表示トグル状態・ビュー・I18n・コンパクト CSS 実装と単体テスト (`scripts/check.sh`)
- [ ] Phase 2: Playwright E2E 検証・ドキュメント同期・完了アーカイブ (`M44.md`)

※ 先送り課題は [project/backlog.md](./project/backlog.md)、完了条件は [AGENTS.md](../AGENTS.md)、手動検証手順は [MANUAL_TESTS.md](./MANUAL_TESTS.md) を参照。
