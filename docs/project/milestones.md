# マイルストーン定義

本ドキュメントは、TamaTsuzura 全体の開発計画と各マイルストーンのスコープ・完了条件を定義します。
進捗と現在地は [../PROJECT.md](../PROJECT.md) を参照してください。
マイルストーンの追加や変更は Antigravity スキル `add-milestone` を通じて行います。

---

## M0: プロジェクト骨格と開発基盤の整備
- **目的**: 開発・テスト・検証を迅速かつ安全に行うための要件確定・プロジェクト構造・ビルド（サーバ + Wasm）・CI 基盤を整える。
- **作業項目**:
  - 要件定義の確定 (`docs/REQUIREMENTS.md` および関連設計書の同期)
  - リポジトリ構成の初期化 (`src/{common,server,client,extension-api,extensions}/`, `scripts/`, `docker/`)
  - Haskell パッケージ構成（サーバ/共通向け Stack・Cabal およびクライアント向け GHC Wasm / `wasm32-wasi-cabal` 方針）の設定
  - Docker 開発環境および自動化スクリプト (`scripts/check.sh`, `scripts/build.sh`, `scripts/test.sh`, `scripts/lint.sh`) の整備
  - OpenAPI 仕様の雛形作成 (`docs/api/openapi.yaml`)
- **完了条件**: `scripts/check.sh` がエラーなく実行でき、サーバ/共通パッケージの空テスト・Lint および Wasm クライアントの最小ビルド疎通がパスすること。

---

## M1: MVP サーバ (文書 CRUD + CGI / Warp 両対応)
- **目的**: 文書の作成・読み取り・更新・論理削除（ゴミ箱）を行う RESTful API サーバを構築し、レンタルサーバ等の CGI 環境と Warp スタンドアロン双方での動作基盤を作る。
- **作業項目**:
  - WAI / Servant による完全ステートレス HTTP アプリ基盤の実装
  - **CGI（`wai-extra` の `Network.Wai.Handler.CGI`）および Warp（`warp`）の両エントリポイント実装**
  - SQLite（WAL モード + `busy_timeout`）による文書ストレージと論理削除（ゴミ箱・復元・完全削除）・整理メタデータの実装
  - 文書 CRUD エンドポイント (`/api/documents` 等) の実装と OpenAPI 同期
  - 単体テストおよび CGI / Warp 双方の統合・疎通テストの作成
- **完了条件**: **CGI 環境および Warp スタンドアロン双方** で REST API 経由の文書 CRUD・論理削除が正常に動作し、SQLite に永続化されること。

---

## M2: MVP クライアント (モバイルファースト最小エディタ UI)
- **目的**: Haskell (Miso + GHC Wasm) と CodeMirror 6（薄い JSFFI）でスマートフォン優先のテキストエディタ UI を構築し、M1 サーバと接続して日常執筆できるようにする。
- **作業項目**:
  - Miso + GHC Wasm クライアント骨格と最小 JSFFI グルーの実装
  - CodeMirror 6 統合と**モバイルファースト**のレスポンシブ UI 構築（検索・置換、Markdown プレビュー、日本語優先の文言分離）
  - 文書一覧・整理（フィルタ/タグ等）・新規作成・編集・明示的保存・ゴミ箱・Markdown/テキストのエクスポート/インポート実装
  - 編集中未保存ドラフトの IndexedDB 自動退避
  - M1 サーバとの REST API 疎通
- **完了条件**: スマートフォンおよび PC のモダンブラウザで文書を入力・編集・プレビュー・明示的保存・ゴミ箱移動/復元・エクスポート/インポートでき、未保存ドラフト退避および再読み込み後の復元が正常に動作すること。

---

## M3: 認証・ユーザ管理
- **目的**: 複数ユーザーが個別の文書空間を安全に扱えるよう、CGI 完全互換のユーザー登録・認証機能を実装する。
- **作業項目**:
  - ブラウザからのユーザー新規登録（Sign up）・ログイン・ログアウト API および UI の実装
  - SQLite 永続化 Cookie セッション（インメモリ状態非依存）と安全なパスワードハッシュの実装
  - 将来のクローズド運用・登録制限に向けた設定分離の土台設計
  - 文書の所有者制御（本人の文書のみアクセス可能にする）
- **完了条件**: CGI / Warp 双方で別々のユーザーアカウントを作成・ログインでき、互いの文書が不可視・分離されていること。

---

## M4: 差分管理 Phase 1 (リビジョン履歴)
- **目的**: 明示的保存ごとの編集履歴を差分 (unified diff) として追記型で保持し、過去のリビジョン閲覧・復元を可能にする。
- **作業項目**:
  - `src/common/` での純粋な unified diff 生成・適用ロジックの実装（`hspec` + `QuickCheck`）
  - リビジョン履歴テーブルおよび取得・復元 API の実装
  - 過去リビジョンの閲覧・特定版へのロールバック UI（モバイル対応）
- **完了条件**: 明示的保存ごとにリビジョンが記録され、任意のリビジョンの内容を閲覧・復元できること。

---

## M5: Haskell 拡張機構 (MVP: 同梱拡張)
- **目的**: `src/extension-api/` を通じて、同梱・ビルド時組み込みの Haskell 拡張機能をクライアント側で有効化・実行できるようにする。
- **作業項目**:
  - 拡張用公開インターフェース (`src/extension-api/`) の定義と Haddock ドキュメント整備（将来の外部 `.wasm` / Web Worker 分離を見据えた疎結合設計）
  - Miso クライアントへの同梱拡張レジストリ・有効化/設定 UI・コマンド実行基盤の実装
  - サンプル拡張（文字列変換・Markdown 書式整形など）の作成と動作検証
- **完了条件**: 同梱サンプル拡張を UI から有効化し、エディタ内のテキストに対して拡張コマンドを実行できること。

---

## M6: PWA / オフライン対応
- **目的**: ネットワーク切断時でも文書編集を継続でき、再接続時にサーバと同期できるモバイル向け PWA 体験を完成させる。
- **作業項目**:
  - Service Worker と Web App Manifest の導入（PWA インストール対応、Wasm バイナリ等のキャッシュによる高速起動）
  - IndexedDB を利用したオフライン文書キャッシュ・未同期保存キューの整備
  - オンライン復帰時の自動同期ロジックと同期状態インジケータ（`parent_revision_id` 不一致などの競合検出時はサーバ側を上書きせず、ローカル未同期ドラフトを安全に退避・通知する。3-way マージ解決 UI は M7 で提供）
- **完了条件**: オフライン状態で文書を編集・保存し、オンライン復旧後にサーバ側へ変更が安全に同期され、競合時もデータ消失せず退避・通知されること。

---

## M7: 差分管理 Phase 2 (リビジョン比較とマージ)
- **目的**: 任意のリビジョン間の差分可視化、およびオフライン/同時編集時の 3-way マージ・競合解決 UI を提供する。
- **作業項目**:
  - 任意 2 リビジョン間の diff 計算・モバイル対応比較 UI
  - `src/common/` での純粋な 3-way マージアルゴリズムの実装（`hspec` + `QuickCheck`）
  - 競合発生時の手動解決 UI
- **完了条件**: 競合を含む同時更新が発生した際、競合箇所が表示され、ユーザーが解決してマージ保存できること。

---

## M8: デプロイ手段の整備 (共有ホスティング CGI 向けパッケージング・インストーラ)
- **目的**: 共有ホスティング等の Apache + CGI 環境へ安全かつ再現性高くデプロイするためのビルド・パッケージング・インストーラ一式を、TamaTsuzura 現行の環境変数ベース CGI 構成に合わせてゼロから整備する。
- **前提・制約**:
  - 想定デプロイ環境は Web ルート外の内部ディレクトリ（`tamatsuzura-cgi` バイナリ・SQLite DB）と公開ディレクトリ（`dist/web/` 静的資産・`api.cgi`・`.htaccess`）を厳密に分離した Apache CGI 環境とする。
  - ローカル転送用ラッパ（`deploy_editor.sh` 相当）自体は対象外とし、ビルド → バンドル作成 → 転送 → ホスト上での展開・インストーラ実行という一連のワークフローに無理なく組み込める構成とする。
  - 旧レイアウトからの DB 移行（`--clean-legacy`）および管理コマンド用ラッパ（`admin.sh`）は対象外とする。
  - `tmp/` 配下のファイルは将来削除予定のため直接参照・コピーせず、すべてのスクリプト・テンプレート・ドキュメントを新規作成する。
- **作業項目**:
  - サブディレクトリ配置（例: `/editor/`）でも動作するようクライアントの API ベース URL 解決を調整
  - 同一オリジンでの複数アプリ運用に備え、サーバ側のセッション Cookie 名を環境変数（`TAMATSUZURA_COOKIE_NAME` 等）でカスタマイズ可能にする
  - デプロイ用バンドル（`dist/tamatsuzura-deploy.tar.gz` 等）を組み立てるスクリプト（`scripts/package-deploy.sh` および必要に応じたサーバ/クライアント個別ビルド整備）の作成
  - デプロイ資材一式（`deploy_assets/`: `setup.sh`, `deploy.conf.example`, `templates/api.cgi.in`, `templates/htaccess.in`, `README.md`）の新規作成（設定検証、`--dry-run`、パーミッションプリセット `own`/`other` + 個別上書き、アトミックなバイナリ配置、`TAMATSUZURA_ALLOW_REGISTRATION` 等の既存環境変数制御、`.gitignore` 同期）
  - `docs/DEPLOY.md` および `docs/MANUAL_TESTS.md` の同期更新と、ローカル疑似 CGI・`--dry-run` による動作検証
- **完了条件**: ビルドからデプロイバンドル生成までをスクリプトで完結でき、生成されたバンドルを展開して `setup.sh --dry-run` および疑似環境での `setup.sh` 実行・サブディレクトリ配置 CGI 疎通（`/api/health`・認証・Cookie 名・環境変数反映）がエラーなく完了すること。

---

## M9: Wasm 本番バイナリサイズ最適化 (`wasm-opt`)
- **目的**: クライアントの Wasm バイナリを `wasm-opt` で最適化し、モバイル回線での初回ロード時間および PWA キャッシュ容量を削減する（[backlog.md](./backlog.md) 取り込み）。
- **作業項目**:
  - 開発環境（Docker イメージおよびホスト検出）への `binaryen` (`wasm-opt`) 導入
  - 開発時のビルド速度を維持しつつ、本番・デプロイ向けビルドで `wasm-opt` を適用する仕組み（`scripts/build-wasm.sh` のモード切替等）の整備
  - 最適化前後での Wasm バイナリサイズ計測、import/export 整合性検証、およびブラウザ・PWA 動作確認手順の更新
- **完了条件**: 本番向け Wasm ビルドで `wasm-opt` が自動適用され、既存テスト・import/export 検証およびクライアント動作を損なわずにバイナリサイズが削減されること。

---

## M10: オフライン完全対応・データ保護・競合解決の堅牢化
- **目的**: 要件 3-2（オフライン時の閲覧・作成・編集と安全な同期）を完全充足し、未保存データの消失リスク・同期不整合・3-way マージ欠陥・PWA 更新時の不整合を解消する。
- **作業項目**:
  - オフライン起動・リロード耐性：IndexedDB への直近認証プロファイルキャッシュと、ネットワークエラー時のオフラインセッション復元（HTTP 401 のみ強制ログアウト）
  - オフライン時の新規文書作成（ローカル仮 ID・作成キュー・オンライン復帰時の ID 付け替えと後続保存同期）
  - データ保護・同期の堅牢化：未保存変更／保存通信中の `beforeunload` 離脱確認、IndexedDB 書き込み完了保証、起動時キャッシュ読み込みレース条件・`pendingSaves` 上書き・同期キュー先頭詰まり（Head-of-line blocking）・`networkStatus` 復帰不能の修正
  - 3-way マージ・競合管理の修正：本文だけでなくメタデータ（タイトル・形式・フォルダ・タグ）の競合比較・選択、競合ブロックの手動編集欄（`ChooseCustom`）接続、404 退避競合でのマージボタン制御、手動反映→保存後の競合バナー自動解消、過去リビジョン復元時の未同期キュー整合
  - PWA / Service Worker 更新整合性（新旧アセット混在防止と更新通知・リロード導線）およびサブディレクトリ配置時の末尾スラッシュ補完（`.htaccess` 等）
- **完了条件**: オフライン状態でアプリ再起動・新規文書作成・既存文書編集ができ、オンライン復帰時に競合なく安全に同期され、競合時もメタデータ含めデータ消失なく手動解決できること。

---

## M11: 日常執筆の実用性向上（ページネーション・エディタ UX・Markdown・モバイル改善）
- **目的**: モバイルファーストの日常的なテキストエディタとして実用に耐える操作性・到達性・表示品質を仕上げる（[backlog.md](./backlog.md) から拡張設定永続化を取り込み）。
- **作業項目**:
  - 文書一覧・ゴミ箱一覧のページネーション（「さらに読み込む」UI 接続による 51 件目以降の到達性確保）およびソート順切替（更新日時・作成日時・タイトル）
  - エディタ操作性改善：`Ctrl+F`/`Ctrl+H` の自動フォーカスおよび `Enter`/`Shift+Enter`/`Escape` 操作、`searchKeymap`（`Ctrl+D` 等）・単語単位検索、IME 変換中（`view.composing`）の過剰イベント発火抑止、Markdown プレビューのメモ化／デバウンスによる入力遅延解消
  - モバイルファースト UI 改善：ヘッダ／ツールバーの省スペース集約、ソフトキーボード向け Markdown 入力補助バー（見出し・箇条書き・チェックボックス・Tab インデント等）、スクロール競合解消（`interactive-widget=resizes-content` 等）、ローカルタイムゾーン日時表示、ダークモード・表示設定（フォントサイズ等）
  - Markdown プレビュー構文バグ修正（タイトル付きリンク/画像、`***bold+italic***`、テーブル内コードスパン、複数バッククォート、リスト継続行）
  - 文書整理・入出力・拡張 UX 強化：フォルダ／タグ入力補完、全文書一括エクスポート（バックアップ）、複数ファイルインポート、ゴミ箱一括操作、拡張機能の有効・無効設定のユーザー別 IndexedDB 永続化
- **完了条件**: 51 件超の文書管理・検索/置換・日本語 IME 入力・モバイルでの Markdown 執筆・プレビュー・一括エクスポート・拡張設定のリロード維持がストレスなく動作すること。

---

## M12: 数 MB 文書・長期運用向け差分エンジンとストレージ性能最適化
- **目的**: 要件 3-3（1 文書あたり最大数 MB 程度の編集・保存・差分計算を実用速度で扱う）および長期運用時の履歴・検索スケーラビリティを担保する（[backlog.md](./backlog.md) から差分計算量制限・チェックポイントを取り込み）。
- **作業項目**:
  - `src/common/` 差分・マージエンジンの高速化・省メモリ化：行インターン化／ハッシュ比較、フラット配列ベースまたは線形空間アルゴリズムへの刷新、密集変更時の `O(K^2)` ハンク連結修正、計算量上限・安全フォールバックの見直し、32-bit Wasm クライアントでの大規模差分・3-way マージの安全動作確認
  - 保存時の SQLite 書き込みロック保持時間最小化（diff 計算のトランザクション外実行または楽観競合チェック分離）
  - 追記型リビジョンのチェックポイント（定期スナップショット）導入による過去版再構成コスト削減、比較 API の二重巻き戻し解消、初版 `r1` の冗長 diff 改善
  - SQLite スキーマ段階マイグレーション機構（`PRAGMA user_version` 移行）の実装、および全文検索の高速化（二重フルスキャン解消・テーブル列順/FTS5 等の最適化）
- **完了条件**: 数 MB 規模の文書保存・履歴参照・2 版比較・3-way マージがタイムアウトやメモリ枯渇なく実用速度で完了し、既存 DB からのスキーママイグレーションが自動・安全に動作すること。

---

## M13: セルフホスト実運用・アカウント管理・セキュリティ強化
- **目的**: 公開レンタルサーバ等での個人〜少人数セルフホスト実運用を安全に継続できる管理・認証・セキュリティ・運用保守基盤を整備する（[backlog.md](./backlog.md) からクローズド運用・CLI ユーザー作成を取り込み）。
- **作業項目**:
  - クローズド運用向け管理 CLI（ユーザー作成・パスワードリセット・アカウント削除・期限切れセッション掃除）の実装、および `/api/health` 等による登録可否通知と認証 UI の新規登録タブ連動
  - ユーザー向けアカウント・セッション管理：パスワード変更、表示名変更、全端末セッション強制失効（`deleteUserSessions` 接続）、スライディングセッション延長（`touchSessionAt` 接続）
  - セキュリティ強化：認証系エンドポイントのボディ上限分離とブルートフォース対策（試行制限／バックオフ）、HTTP セキュリティヘッダ（CSP・`X-Content-Type-Options`・`X-Frame-Options`・`Referrer-Policy`）のサーバ・`.htaccess` 双方への整備、Cookie `Path` 設定対応・`X-Forwarded-Port` 対応
  - 運用保守・デプロイ改善：SQLite オンラインバックアップ手順／スクリプト、ジャーナルモード切替設定（NFS 共有サーバ向け `WAL`/`DELETE` 選択）、`setup.sh` の旧静的アセット掃除・テンプレート `&` エスケープ修正、Warp バインドアドレス指定・静的配信 ETag/圧縮対応、CGI トップレベル未捕捉例外の JSON 500 保護
- **完了条件**: 新規登録無効化状態でも管理 CLI から安全にユーザー作成・復旧でき、パスワード変更・全セッション失効・ブルートフォース防御・セキュリティヘッダ・オンラインバックアップが一貫して動作すること。

---

## M14: クライアント大規模文書性能・32-bit Wasm メモリ最適化・PWA 安定化
- **目的**: 要件 3-3（数 MB 文書の実用速度編集）および要件 3-2（PWA 安定起動・更新整合性）を阻害するクライアント側の重大な性能・メモリ・DOM 競合欠陥を解消する。
- **作業項目**:
  - 数 MB 文書編集時の打鍵ボトルネック解消：毎打鍵の JS↔Wasm 間全文コピー・シリアライズ往復のデバウンス集約、`updateClient` における全アクション毎の `isDraftDirty` 二重全文比較の廃止（ダーティ状態の増分管理）、分割モード時の Markdown プレビュー更新デバウンス化
  - 32-bit Wasm メモリ最適化：起動時 `cached_docs` 全件フル本文一括ロードの廃止（一覧メタデータのみ読込＋本文オンデマンド取得＋キャッシュ容量/LRU 上限）、`jsFetchRaw` の二重 JSON エンコード解消
  - ネットワーク耐性向上：`fetchRaw` へのタイムアウト（`AbortSignal.timeout` 等）導入による Lie-Fi 環境での起動・保存・同期ハング防止
  - PWA / Service Worker 整合性修正：SW 更新バナーの `document.body` (Miso マウント先) との DOM 競合・消去レース解消、Navigation のバージョン整合キャッシュ優先化（旧 SW 稼働中の新 HTML＋旧 Wasm 混在・キャッシュ汚染防止、502/503 フォールバック）、`isApiPathname` のスコープ基準判定化、初回訪問時の Wasm 二重ダウンロード軽減、`controllerchange` による他タブ強制リロード抑止
- **完了条件**: 数 MB 規模の文書編集・カーソル移動・分割プレビュー・複数文書キャッシュ環境での起動がフリーズや OOM なく軽快に動作し、PWA 更新バナー・オフライン起動・Lie-Fi フォールバックが破綻なく機能すること。

---

## M15: オフライン同期・データ整合性・マルチタブ競合の完全解消
- **目的**: オフライン保存・起動時同期・マルチタブ操作・IndexedDB 障害・3-way マージにおけるデータ消失リスクおよび操作不能バグを根絶する。
- **作業項目**:
  - オフライン保存・起動時同期のデータ消失防止：未同期 `pendingSaves` 保有文書をオンラインで開く際のサーバ旧版上書き防止、起動時 `OfflineStoreLoaded` と `DraftsLoaded` のレース条件解消（オフライン新規作成ドラフト消失防止）、オフライン作成文書 ID 昇格時の `currentDocId` 同期および Undo 履歴・カーソル位置維持、`queuedAt` 基準統一
  - IndexedDB 障害耐性と離脱保護：`QuotaExceededError` 等の書き込み失敗時に `beforeunload` ガードを早期解除しない完了待ち・ロールバック制御、`putCachedDocument` 失敗ハンドリング、`pagehide` 時の解決済み DB 参照による同期的フラッシュ開始
  - オフライン認証 (`AuthOfflineCached`) 時の UI 整合：オンライン専用操作の明示的制御と、完全削除・履歴復元モーダルが閉じ不能になるスタックバグの修正
  - マルチタブ調停と冪等同期：`BroadcastChannel` / `navigator.locks` 等によるタブ間同期排他・通知（オンライン復帰時の重複 `POST`・偽 409・同時編集無警告上書き防止）、およびオフライン新規作成同期の冪等キー導入
  - 競合解決・メタデータ整合性強化：フォルダ・タグのみ更新時の楽観ロック整合（他端末変更のサイレント巻き戻り防止）、3-way マージにおけるメタデータ既定値の `baseDetail` 基準 3-way 自動解決（サーバ側メタデータ変更の保護）、ゴミ箱移動済み文書 (`DocumentInTrash`) 409 の専用分類・案内、404 孤立ドラフト救出の複数件・HTTP 404 対応および 404 競合時ボタン制御
- **完了条件**: オフライン編集・複数タブ同時利用・IndexedDB 容量エラー・他端末とのメタデータ/ゴミ箱競合を含むシナリオでデータ消失・重複作成・モーダルスタックが発生しないこと。

---

## M16: モバイルファースト UI・日常執筆 UX・Haskell 拡張の実用化
- **目的**: モバイルファースト要件（3-2）・日常執筆エディタ要件（2-1）・Haskell 拡張要件（2-4）・UI 文言分離要件（3-3）の実用ギャップを埋め、ストレスなく執筆できる体験を完成させる。
- **作業項目**:
  - モバイルファースト UI 再設計：モバイル幅での `100dvh` 固定＋ソフトキーボード追従レイアウト、ヘッダ／ツールバーのオーバーフローメニュー集約による編集領域確保、タッチ操作（Undo/Redo・Markdown 補助バー）時のフォーカス維持（ソフトキーボード非クローズ）、タッチターゲット 44px 以上確保、画面幅縮小時の `ModeSplit` フォールバック、ダークモード時の `theme-color` 動的更新
  - エディタ・ショートカット・モーダル UX 改善：`Ctrl+S` / `Cmd+S` の未変更時ガード（空リビジョン量産防止）、プレビュー・パネル表示中の `Ctrl+F` 横取り解消、macOS 置換ショートカット (`Cmd+Option+F`) 対応と `Ctrl+H` 競合解消、モーダルの `Escape`/背景クリック対応および `aria-label`・フォーカス管理、CodeMirror 括弧自動閉じ等の基本編集補助
  - 文書整理・入出力 UX 改善：未保存確認モーダルへの「保存して移動」追加とドラフト保護、一覧検索クリア時の再検索連動、2 個目以降のタグ補完改善、新規作成・保存時のソート順維持、モバイルでのファイルインポート 350ms 誤キャンセル解消、一括エクスポートの進捗表示・キャンセル対応
  - Markdown プレビューおよび I18n 改善：`<!-- TOC -->` コメント非表示、見出し `id` アンカー付与と TOC リンク生成、ネスト強調・エスケープ・コード内記号のパース修正、GFM テーブル 1 ハイフン対応、オートリンク対応、クライアント・拡張内のハードコード UI 文言の `I18n` 分離
  - Haskell 拡張機構の実用化：`ExtensionContext` / `ExtensionResult` のカーソル位置・選択範囲対応と適用後のカーソル/スクロール位置維持、拡張パラメータ設定 UI（要件 2-4 充足）、全拡張コマンドのクイック実行導線（コマンドパレット等）、未接続レガシー経路 (`ApplyExtension`) の整理
- **完了条件**: スマートフォン実画面幅でのソフトキーボード執筆・検索/置換・Markdown プレビュー（TOC リンク含む）・選択範囲対象の Haskell 拡張実行とパラメータ設定・タグ/一覧操作が破綻なく快適に動作すること。

---

## M17: セルフホスト本番デプロイ・管理 CLI・セキュリティ仕上げ
- **目的**: 共有ホスティング CGI 環境および Warp 運用におけるデプロイ資材の欠落・セキュリティ脆弱性・SQLite 運用上の落とし穴を解消し、安心して本番運用できる状態にする。
- **作業項目**:
  - デプロイパイプライン・管理 CLI の実運用対応：`scripts/build-server.sh` / `scripts/package-deploy.sh` / `deploy_assets/setup.sh` への `tamatsuzura-admin` ビルド・同梱・配置追加、`tamatsuzura-admin backup` 出力の `0600` 権限強制、管理 CLI コマンド拡充（`list-users`・`unlock-user`・`purge-rate-limits`・`purge-trash`、`reset-password` 時ロック解除、`delete-user` 時レート制限掃除、`--password-stdin` 推奨化）、`PERMISSION_PRESET="other"` 時の DB/WAL 権限運用ガイド整備
  - デプロイ・スクリプト整合性改善：`deploy_assets/setup.sh` の静的アセット配置アトミック化および設定サマリ同期、`scripts/run-server.sh` Docker 実行時の新設環境変数 3 種（`TAMATSUZURA_SQLITE_JOURNAL_MODE`, `TAMATSUZURA_COOKIE_PATH`, `TAMATSUZURA_BIND_HOST`）転送、`deploy_assets/README.md` と `docs/api/openapi.yaml`（`COOKIE_PATH`・413 応答）の同期
  - 認証・HTTP セキュリティ強化：ログイン・新規登録・パスワード変更のレート制限改善（IP＋ユーザー名複合制限によるアカウントロックアウト DoS・パスワードスプレー・Argon2id 枯渇防御）、HSTS `includeSubDomains` の環境変数設定化（共有ドメイン副作用防止・既定オフ）と `.htaccess` 整合、CSP `form-action 'self'` 追加、`.htaccess` の DB 遮断ルール `[NC]` 付与
  - CGI/Warp 堅牢性・SQLite 最適化：CGI 未捕捉例外の WAI ミドルウェア層捕捉（ヘッダ送出後の二重出力防止）、Warp の `setOnExceptionResponse` による JSON 500 保証および `Server` ヘッダ抑止、1 リクエスト内の SQLite 接続多重 open/close 解消、`PRAGMA journal_mode` 切替結果の検証（WAL 非対応環境での `synchronous = NORMAL` 誤適用防止）、2 版比較のトランザクション外 diff 計算、API 利用時のスライディングセッション延長見直し
- **完了条件**: 配布バンドル展開のみで CGI 本体と `tamatsuzura-admin` の双方が本番配置され、`backup` の `0600` 権限・複合レート制限・HSTS 設定化・アトミック配置・CGI/Warp 例外保護・OpenAPI 同期が一貫して検証できること。

---

## M18: データ保護・オフライン同期・3-way マージの最終堅牢化
- **目的**: オフライン操作・未保存確認・認証失効・3-way マージ・Service Worker 更新・マルチタブ連携に残るデータ消失・ロックアウト・行連結破壊・スタック経路を完全に解消する。
- **作業項目**:
  - データ消失・ロックアウト防止：未保存確認モーダルで「インポート」続行時にファイルピッカー表示前でドラフトと Undo 履歴が消失するバグの修正および非同期 `input.click()` 制限への配慮、オフライン認証 (`AuthOfflineCached`) でのログアウト抑止／未同期キュー・競合残存時の警告、明示保存 (`DocumentSaved`) の 404 応答の `ConflictServerNotFound` 退避、LRU 追い出し後の保存通信失敗での `sentDraft` 消失修正、背景 API 401 時の `consumePendingEditorBody` 回収による直近 180ms 入力保護、タブ閉鎖・`pagehide` 時の 180ms＋400ms 二段デバウンス間の取りこぼし解消
  - オフライン操作・マルチタブ・PWA 更新整合性：`AuthAuthenticated` のままオフライン遷移 (`NetworkOffline`) した際のオンライン専用操作制御統一とオフラインインポート (`local-*` フォールバック) 対応、オフライン起動時のタグ・フォルダ一覧キャッシュ再集計と 8 件超キャッシュ文書の本文検索対応、複数孤立ドラフトの救出導線と未同期 `local-*` のオンライン一覧維持、マルチタブ同期の `TabSyncLockReleased` 取りこぼし・削除/復元通知漏れ・`TabPendingReloaded` 同期範囲不足・競合書込失敗時ロールバック・Lie-Fi 再試行導線の修正、Service Worker「今すぐ更新」後の `beforeunload` キャンセルによる旧キャッシュ消失・再更新不能の解消およびサブディレクトリ終端 `/` なしオフライン遷移・定期更新確認対応
  - 3-way マージ・競合解決の修正：`ChooseCustom` 解決時の末尾改行保証による次行結合破壊の修正、インポート時 CRLF 正規化等による全行競合防止、連続 409 時の最新サーバ版再取得＋編集状態維持による再マージ導線、`DismissSyncConflict` 時の `storedDrafts` 同期削除、競合バナー「新規文書として救出」時の不要な未保存確認抑止、ゴミ箱化済み文書への競合適用・マージ防止、メタデータ競合 UI での BASE 表示と一括「自分の変更を採用」時の未変更メタデータ保護
- **完了条件**: 未保存インポートキャンセル・オフラインログアウト・404 保存・LRU 追い出し後タイムアウト・連続 409 マージ・`ChooseCustom` 手動編集・SW 更新キャンセル・マルチタブ同時復帰のいずれでもデータ消失・ロックアウト・行破壊・スタックが発生しないこと。

---

## M19: モバイル執筆 UX・大容量文書性能・Markdown/拡張・I18n の仕上げ
- **目的**: 要件 3-2（モバイルファーストおよび Safari/iOS 既知制約の文書化）、要件 3-3（数 MB 文書の実用速度・UI 文言分離）、要件 2-1/2-4（日常執筆・Markdown・Haskell 拡張）の残存ギャップを埋め、ストレスのない執筆体験を完成させる。
- **作業項目**:
  - モバイルファースト・Safari/iOS 制約対応：モバイル幅（`<900px`）ソフトキーボード展開時の `.tt-editor-shell` 圧迫・領域崩壊修正（編集領域の最小高さ確保・ツールバー/パネルのスクロール・折りたたみ調整・iOS `visualViewport.offsetTop` 考慮）、および要件 3-2 必須の **Safari / iOS 既知制約ドキュメント** 整備
  - 大容量文書・一括処理の性能最適化：タイトル・フォルダ・タグ入力時の毎打鍵 5 MiB JSON シリアライズ解消（メタデータ変更のデバウンス・差分退避）、Markdown インラインパーサ (`parseDelimited`/`parseInlineCode`/`splitBalanced`) の最悪 $O(N^2)$ 解消、分割プレビュー・3-way マージ（`MergeClean` 折りたたみ・次競合ジャンプ）・リビジョン詳細/差分の VDOM 再描画負荷軽減、一括エクスポートの 32-bit Wasm メモリ負荷軽減と `pendingSaves` 未同期変更の反映
  - Markdown・検索ショートカット・UX・アクセシビリティ修正：見出し DOM `id` へのプレフィックス付与と TOC リンク整合によるアプリ内部 ID 衝突防止、外部 HTTPS 画像に対する CSP 方針の整理（遮断時案内または許可方針の明確化）と相対リンクの同一タブ SPA 離脱防止、日本語文中での `_強調_`・裸 URL 境界・複数行 HTML コメント・コード内包リスト継続の修正、`F3`/`Shift+F3`/`Cmd+G`/`Cmd+Shift+G` 検索移動・選択語での `Ctrl+F` 初期入力・macOS `Ctrl+K` 衝突回避・`ModePreview` での検索パネル整理・検索件数上限超過表示と入力時負荷軽減、ゴミ箱一括操作の進捗/キャンセル/フィルタ整合・未保存ドラフト付き文書の削除確認・ページネーションずれ修正・モーダルフォーカストラップとコマンドパレットキーボード操作
  - Haskell 拡張機構・I18n 仕上げ：`extensionParams` のユーザー別 IndexedDB 永続化と文書未選択時の拡張設定アクセス改善、`MarkdownFormatter`（`#define`/`#タグ` 誤変換・インデント済みリスト内コードフェンス・TOC 挿入位置とスラッグ一致）および `TrimTrailingSpaces`（コードブロック内空行・選択末尾空行）の修正、`src/client/web/index.js` および `src/extensions/` 内ハードコード文言の I18n 分離（`src/extensions/` から `src/client/` へ依存しないパッケージ境界規約を維持）
- **完了条件**: モバイル実画面幅のソフトキーボード展開下で快適に執筆でき、Safari/iOS 制約が文書化され、数 MB 文書や日本語 Markdown・検索/置換・拡張パラメータ永続化・I18n 分離が破綻なく動作すること。

---

## M20: セルフホスト本番運用・管理 CLI・サーバ堅牢性の仕上げ
- **目的**: 共有ホスティング CGI および Warp 本番運用におけるヘルスチェック不整合・管理 CLI の DB/WAL 事故リスク・権限プリセット過大露出・楽観ロック誤 409・レート制限の隙を解消する。
- **作業項目**:
  - デプロイ・管理 CLI 運用安全性：`GET /api/health` での軽量 SQLite 疎通・スキーマ互換検証（および `setup.sh`・`deploy_assets/README.md` との整合）、`deploy_assets/setup.sh` による `tamatsuzura-admin` 用環境変数ラッパ生成（`--db-path` / `TAMATSUZURA_SQLITE_JOURNAL_MODE` 忘れによる別 DB 作成や WAL 汚染の防止）、`PERMISSION_PRESET="other"` の過大権限（`777`/`666`）見直し（グループ共有/ACL ガイド整備と `.tamatsuzura-assets.manifest` 誤適用修正）、Warp 既定バインドホスト見直し（`127.0.0.1` 既定化または明示化）と `.htaccess` 末尾スラッシュ補正のスキーム配慮
  - サーバ楽観ロック・認証レート制限・運用 CLI 拡充：`updateDocumentAt` の楽観ロック再検査修正（`base_revision` のみ指定時のメタデータ並行更新による誤 409 解消、`base_updated_at` 不一致時のエラーフィールド正確化）、ログインレート制限の Argon2id 計算前チェックによる CGI 同時バースト DoS 防御とダミーハッシュ正格評価の確実化、`tamatsuzura-admin` への IP レート制限解除コマンド (`unlock-ip` 等) 追加と `--password-stdin` 対話利用時の改善
  - プロキシヘッダ・セッション・OpenAPI 整合：リバースプロキシヘッダ (`X-Forwarded-Proto/Host/Port` と `X-Forwarded-For`) の優先側整合、極短セッション TTL (`60..240` 秒) でのスライディング延長閾値修正、OpenAPI 仕様 (`docs/api/openapi.yaml`) と実装バリデーション・エラー応答間の軽微な差分同期
- **完了条件**: `/api/health` が DB 障害を正しく検知し、ラッパ経由の `tamatsuzura-admin` 実行で DB/WAL 事故が起きず、楽観ロック誤 409・ログイン同時バースト・過大権限・OpenAPI 差分が解消されていること。

---

## M21: クライアントデータ保護・オフライン整合性・拡張/Markdown UX の修正
- **目的**: 実利用時にデータ消失・表示崩れ・文書取りこぼしを引き起こすクライアント側の残存不具合（未同期ローカル削除・拡張カーソル/UTF-16・ページネーション・画面回転キーボード検知・マルチタブ/冪等性・Markdown/TOC 整合）を解消する。
- **作業項目**:
  - オフラインデータ保護と同期・マルチタブ整合性：未同期 `local-*` 文書削除時の「ゴミ箱へ」誤認防止（復元不可のローカル削除である旨の明示・確認文言と導線の分離、またはオフラインゴミ箱対応）、冪等リプレイ不一致 (`idempotencyReplayMismatch`) 時のサイドバー `local-*` ゴースト行除去、マルチタブ `TabDocDeleted` での論理削除/完全削除区別（他タブの `syncConflicts`・オフラインゴミ箱キャッシュ誤消去防止）
  - 一覧・モバイル・拡張 UX 修正：非 `UpdatedDesc` ソート時の新規作成後ページネーション (`LoadMoreDocuments`) のオフセットずれ・サーバ文書取りこぼし修正、モバイル画面回転時の `data-keyboard-open` ベースライン誤計測修正（フォーカス中の縮小高さ誤記録防止）、拡張コマンド実行時の無変更ケースでのカーソル `1:1` リセット防止および UTF-16/コードポイント混在による選択範囲ずれ修正、`NavOpenDocument` でのドラフト復元通知上書き解消および一覧フィルタ 3 セレクトのレイアウト調整
  - Markdown プレビュー・TOC スラッグ整合性修正：未閉じ `<!--` HTML コメントによるプレビュー後半全消失の防止、CommonMark の loose list（空行区切りリスト）・複数段落リスト項目の描画修正、`Common.Text.stripInlineMarkdownForSlug` と `Client.Markdown.inlinesPlainText` のパーサ仕様統一（無効リンク先・ネストリンク・未閉じ `***`/`___`・`\t`・angle autolink）および引用内見出し (`> # Title`) を含む TOC アンカー ID 一致の保証
- **完了条件**: 未同期ローカル文書の誤完全削除・ソート切替後のページネーション欠落・画面回転時のモバイルキーボード崩壊・拡張実行時のカーソル/選択範囲ずれ・マルチタブ/冪等リプレイ不整合・Markdown プレビュー消失および TOC リンク不一致がいずれも解消され、自動テストおよび `docs/MANUAL_TESTS.md` で検証できること。

---

## M22: サーバ運用安全性・認証バースト防御と大容量差分/マージ省メモリ化
- **目的**: セルフホスト本番運用における認証同時バースト DoS・SQLite 権限露出・管理 CLI 誤操作リスクを解消し、32-bit Wasm 環境を含む数 MB 文書の差分・3-way マージ時のメモリ消費と `src/common/` テスト網羅性を引き上げる。
- **作業項目**:
  - 認証レート制限と SQLite/管理 CLI の運用安全性強化：`POST /api/auth/register` および `PUT /api/auth/password` のレート制限を `handleLogin` 同様の Argon2id 計算前原子的予約 (`BEGIN IMMEDIATE`) へ統一し同時バーストによる CPU/RAM 枯渇を防止、スタンドアロン Warp・管理 CLI 初期化時の新規 SQLite DB ファイル権限の `0600` 保護（既存グループ共有 DB 権限は維持）、`tamatsuzura-admin` の `create-user` 以外のサブコマンド（`backup` / `list-users` / `purge-*` / `unlock-*` 等）で未存在 `--db-path` へのサイレント新規 DB 作成を防止し明示エラー終了化、IPv6 正規化対応 (`unlock-ip`)・`tamatsuzura-server --help` 終了コード・Warp 例外フォールバック CSP・`docs/api/openapi.yaml` 軽微差分同期
  - 大容量文書向け差分・3-way マージ省メモリ最適化と `src/common/` 検証強化：`Diff.computeEditScript` での `internLines` 実行前の共通接頭辞/接尾辞トリミング、`buildHunks` での等価行全量走査削減および大コンテキスト値オーバーフロー対策、`Merge.mergeThreeWay` での同一テキスト短絡および `baseText` 行分割重複の解消（32-bit Wasm での数 MB・短行文書ピークメモリ削減）、`RevokeSessionsResponse` の非負検証統一および `src/common/test/Spec.hs` の境界・QuickCheck カバレッジ拡充（`base_updated_at`・`toHeadingAnchorId`・TOC/Markdown パーサ一致・Unicode/Myers 上限到達ケース）
- **完了条件**: 登録/パスワード変更の同時バーストで Argon2id 並列実行が抑止され、新規 DB の過大権限や管理 CLI のパス誤指定による空バックアップ事故が起きず、数 MB 文書の差分/3-way マージの不要アロケーション削減と追加テスト・OpenAPI 整合が確認できること。

---

## M23: 実稼働サーバ向け外部自動テスト基盤とテストユーザー削除ツール
- **目的**: デプロイ済みの実稼働サーバ（サブディレクトリ配置・HTTPS・CGI/Warp 問わず）の URL を指定し、`docs/MANUAL_TESTS.md` のうち外部から API またはブラウザ経由で検証可能な項目を一通り自動検証できるテストスクリプト群と、テスト用に作成したユーザーおよび全所有データを安全に一括削除する運用ツールを整備する。
- **作業項目**:
  - テストユーザー＆データ一括削除ツール（`scripts/cleanup-live-test-users.sh`）の作成：既存稼働サーバの再デプロイを不要とするため既存の `tamatsuzura-admin`（`list-users` / `delete-user`）を利用し、プレフィックス一致による一括削除・`--dry-run`・最小プレフィックス長ガード・SSH 経由リモート実行に対応
  - 実稼働サーバ向け外部 API 自動テスト（`scripts/test-live-api.py` / ラッパ）の作成：Python 3 標準ライブラリのみ（外部依存ゼロ）で、ヘルスチェック・認証・CSRF・所有者分離・文書 CRUD/ゴミ箱・リビジョン履歴/2 版比較/復元・楽観ロック 409・ページネーション/ソート・アカウント設定・セキュリティヘッダ/ETag・`.sqlite3` 直接アクセス遮断を検証（`ALLOW_REGISTRATION=false` サーバ向け既存テストユーザー指定オプション、およびオプトインのレート制限検証を含む）
  - 実稼働サーバ向けブラウザ E2E 自動テスト（`e2e/` — Node.js + Playwright + `scripts/test-live-e2e.sh`）の作成：Wasm 起動・認証/分離・CodeMirror 6 編集/検索置換・Markdown プレビュー/TOC・IndexedDB ドラフト復元/404 救出・エクスポート/インポート・リビジョン履歴/比較・同梱 Haskell 拡張・PWA/SW・オフライン作成/同期・409 競合/3-way マージ・マルチタブ・アカウント設定・モバイル幅レイアウト/表示設定を自動検証
  - `docs/MANUAL_TESTS.md` との自動化カバレッジ対応表（外部自動検証可能／対象外）および実行・クリーンアップ手順のドキュメント整備
- **完了条件**: ローカル起動した Warp サーバ（およびサブディレクトリ相当構成）に対して外部 API テストと Playwright ブラウザ E2E がパスし、テストで作成したプレフィックス付きユーザーおよび全所有データ（文書・リビジョン・セッション・レート制限）を `scripts/cleanup-live-test-users.sh` の `--dry-run` および本実行で安全・確実に削除できること。

---

## M24: ルビ記法（および傍点）の方式検討・対応と変換/入力/出力支援
- **目的**: 青空文庫や小説投稿サイト等で広く使われるルビ（振り仮名）および可能な範囲での傍点（圏点）を TamaTsuzura 上で快適に執筆・プレビュー・変換・出力できるよう、複数方式の比較検討と方針確定を経たうえで、決定方式のパーサ／プレビュー・同梱 Haskell 拡張・モバイル入力支援・エクスポート変換を一貫して整備する。
- **前提・制約**:
  - Phase 1 で方式比較・設計案を取りまとめ、ユーザーと採用方針を合意してから Phase 2 以降の実装へ進む（対応可能な妥当案がない場合は結論と理由を文書化してスコープを再調整する）。
  - 縦書きプレビュー機能は本マイルストーンの対象外とし、[backlog.md](./backlog.md) へ先送りする。
  - 既存の `FormatMarkdown` / `FormatPlainText` 文書に対する後方互換性（意図しない誤変換の防止・XSS 耐性・`src/common/` 純粋性・32-bit Wasm 性能）を維持する。
- **作業項目**:
  - **Phase 1（方式検討・比較と設計確定）**:
    - 候補方式の技術的実現性・既存 Markdown 記法との衝突リスク・モバイル/日本語 IME 入力性・既存機能（見出し TOC スラッグ・CodeMirror 6・既存拡張 API・入出力・DB/API 互換・差分/マージ）との親和性を比較検討し、設計検討書として整理する
      - Markdown 拡張方式：青空文庫系ルビ記法（全角 `｜` / `《》` および漢字自動親文字）、半角記号化したルビ記法、その他主要ルビ記法（小説投稿サイト系・Markdown 拡張系）、および複数記法を受理しつつ拡張機能で統一する運用案
      - 独立フォーマット追加方式：Markdown とは別のルビ対応フォーマットを `DocumentFormat` に追加する案との比較
    - 傍点（圏点）の同時対応可否・記法衝突・プレビュー表現の検討
    - ルビ記法統一/変換の同梱 Haskell 拡張、モバイル入力補助、および HTML / 外部小説サイト向けエクスポート変換の仕様策定と採用方針の最終決定
  - **Phase 2（コア構文・プレビューレンダリング実装）**:
    - 決定方式に基づく純粋パーサの実装（エスケープ、コードスパン／コードブロック内での非解釈、見出し TOC プレーンテキスト抽出との整合、境界ケース対応、傍点採用時は傍点構文も含む）
    - Miso プレビューでの安全な HTML `<ruby>` / `<rt>` / `<rp>`（および傍点採用時は対応表現）レンダリングとモバイル／ダークモード向け CSS 調整
    - 独立フォーマット追加や API 変更を伴う場合のサーバ／SQLite／`docs/api/openapi.yaml` 同期、および `hspec` / `QuickCheck` 単体・プロパティテスト整備
  - **Phase 3（同梱 Haskell 拡張・モバイル入力支援・エクスポート変換と検証）**:
    - ルビ記法間の相互変換・指定記法への統一・ルビ一括除去等を提供する同梱 Haskell 拡張（`src/extensions/`、パラメータ設定・選択範囲対応・I18n 分離、傍点採用時は Phase 1 の確定仕様に従い対応）の実装
    - モバイル入力補助バー等からのルビ挿入支援（選択範囲へのルビ記法付与・カーソル配置・ソフトキーボード非クローズ維持）および必要に応じたエディタ表示補助
    - HTML 出力（`<ruby>` 要素付き）や外部小説サイト向け形式（Phase 1 で確定した対象、傍点採用時は確定仕様に従う）へのエクスポート変換機能
    - 自動テストおよび `docs/MANUAL_TESTS.md`・関連設計ドキュメント（必要に応じ `docs/REQUIREMENTS.md`・`docs/project/features.md`）の同期更新
- **完了条件**: Phase 1 の方式比較に基づき採用方式が確定し、決定方式によるルビ（および採用時の傍点）のプレビュー表示・コードブロックや既存 Markdown 記法との非衝突・同梱 Haskell 拡張による記法統一/変換・モバイル入力補助からのルビ付与・HTML/外部形式エクスポート変換が自動テストおよび `docs/MANUAL_TESTS.md` で一貫して検証できること（なお、Phase 1 で対応見送りまたはスコープ変更に合意した場合は、検討結果・理由の文書化とマイルストーン再調整に従う）。

---

## M25: 文書ごとの一意 URL（ディープリンク）と履歴ナビゲーション対応
- **目的**: 各文書に一意の URL パス（`<PUBLIC_URL_PATH>/documents/<docId>`、ルート配置時は `/documents/<docId>`）を割り当て、文書オープン時のブラウザ URL 同期、URL 直接アクセス時の初期文書オープン（所有者一致検証および未ログイン時のログイン後自動オープンを含む）、およびブラウザの戻る／進む（History API）に対応する。あわせて CGI 実体パス（`api.cgi`）を変えずに配下パスでも静的アセット・API・PWA が正しく動作するようデプロイ資材・サーバ静的配信・Service Worker を整備する。
- **前提・制約**:
  - URL 表現はパス方式（`<base>/documents/<docId>`）を採用する（既存の `DocumentId` は URL パス安全な ASCII 識別子であり、Markdown プレビューの見出し TOC アンカー `#tt-md-heading-...` とも衝突しない）。
  - CGI バイナリおよび公開 `api.cgi` の実体パスは変更せず、`deploy_assets/templates/htaccess.in`・`deploy_assets/setup.sh` および Warp 静的配信 (`TamaTsuzura.Server.Static`) で配下パスのフォールバックとアセット／ベースパス解決を担う（既存 CGI 環境への適用時は `setup.sh` の再実行を案内し、`setup.sh` を経由しない手動サブディレクトリ配置時の注意点も `docs/DEPLOY.md` に明記する）。
  - `<base href>` はページ内 `#` アンカーリンクの遷移先をアプリルートへ飛ばす HTML 仕様上の副作用があるため採用せず、現行 CSP（インラインスクリプト禁止）を維持したままアセットパスおよびベースパスを解決する。
  - 所有者一致の確認は、オンライン時はサーバ API の `owner_id` 検証（他ユーザー所有・不存在は 404 で秘匿）に依拠し、オフライン時（`AuthOfflineCached` / IndexedDB キャッシュ参照）でも `ownerId == currentUserId` を厳格に照合する。
- **作業項目**:
  - **Phase 1（サーバ・デプロイ資材・アセット／SW ベースパス解決基盤）**:
    - `deploy_assets/templates/htaccess.in` へ文書 URL（`GET`/`HEAD` かつ `^documents/[A-Za-z0-9_-]{1,64}/?$` 等、`Common.Document.mkDocumentId` と整合する範囲）の `index.html` 内部フォールバックを追加（`/api/*`・`.sqlite3` 遮断・存在しない静的アセットの 404 および非 `GET`/`HEAD` の扱いは維持）
    - `src/server/src/TamaTsuzura/Server/Static.hs` へ Warp 側の文書 URL パス（`GET`/`HEAD` のみ、末尾スラッシュおよび ID 文字種・長さ上限の受理境界を `.htaccess` と統一）→ `index.html` フォールバックを追加
    - `src/client/web/index.html`・`src/client/web/index.js`・`src/client/web/sw.js`・`deploy_assets/setup.sh`・`scripts/build-wasm.sh` を更新し、配下パス `/documents/<docId>` からでも CSS/JS/manifest/icons/Wasm/SW がアプリルート基準で正しく読み込まれるよう整備（`index.html` の既定アセットパスは Warp ルート配信向けに `/` 基準とし、`setup.sh` で `PUBLIC_URL_PATH` プレフィックスおよびベースパス `<meta>` へ展開、`index.js` 内は `import.meta.url` 基準で `.wasm`/`sw.js` を解決、`setup.sh` の純粋 bash 制約を守りつつデプロイパス変更時の SW キャッシュ整合およびオフライン直接起動へ対応）
    - `TamaTsuzura.Client.Api` の `ApiBaseUrl` 解決（外部オリジン許容を維持しつつ `/documents/<docId>` 配下でも正しいアプリルートを導出）と、それとは独立した同一オリジン専用のルーティング用アプリベースパス導出（`history.pushState`/`replaceState` のクロスオリジン `SecurityError` 防止）を整備し、サーバ単体テストおよび `setup.sh --dry-run` / 疑似環境で検証
  - **Phase 2（クライアント URL ルーティング・ディープリンク・History API 実装）**:
    - ブラウザ URL 読み取りおよび History API（`pushState` / `replaceState` / `popstate` 購読）の薄い JSFFI ブリッジと、純粋な文書 URL パース／生成ロジックを実装
    - 起動時ディープリンク処理の実装：URL に文書 ID が含まれる場合、既存の起動時最新未保存ドラフト自動復元 (`maybeAutoOpenLatestDraft`) よりディープリンク対象を優先して抑止し、認証済み（オンライン）なら対象文書を初期オープン、未ログインならログイン画面を表示しログイン成功後に自動オープン、ユーザー不一致・不存在（404）・不正 ID の場合はエラー通知を表示して `replaceState` でアプリルート URL へ復帰（ルート URL 起動時の自動ドラフト復元時は `replaceState` で URL 同期）
    - オフライン認証（`AuthOfflineCached`）時のディープリンク対応（IndexedDB キャッシュ／ドラフト参照時の `ownerId == currentUserId` 厳格検証、不一致・未キャッシュ時は通知してルートへ復帰）およびゴミ箱内文書 URL 直接アクセス時の安全な整合
    - URL 同期・履歴管理の網羅対応：文書切替・新規文書作成（オンライン／オフライン `local-*`）・インポート時の `pushState` 更新（同一 URL への重複 `pushState` 抑止）、ブラウザの戻る／進む（`popstate`）追従と未保存変更確認モーダル連携（キャンセル時は元の文書 URL へ復帰）、オフライン仮 ID（`local-*`）のオンライン昇格時およびマルチタブ同期（`TabDocDeleted` による表示中文書削除・他タブでの `local-*` 昇格）時の `replaceState` 追従、文書未選択・削除・ログアウト・セッション失効（背景 401）・未ログイン直リンク後の新規登録（Sign up）完了時の保留ディープリンク整理およびルート URL 復帰、ならびに Markdown TOC アンカーリンクとの非衝突確認
  - **Phase 3（自動テスト拡充とドキュメント同期）**:
    - `src/server/test/StaticSpec.hs`（および必要に応じ関連 Spec）・`src/client/test/Spec.hs` の境界テスト拡充（サブディレクトリ配置、不正 ID／HTTP メソッド境界、未ログイン→ログイン後オープン、ユーザー不一致、既存ドラフト自動復元との優先順位、オフライン所有者一致、`local-*` 昇格・マルチタブ追従、`popstate`＋未保存キャンセル、TOC ハッシュ非衝突）
    - `scripts/test-live-api.py`（配下パス SPA フォールバック・アセット参照・404/405 境界）および `e2e/` Playwright テスト（URL 変化・直リンク再読み込み・未ログイン→ログイン後自動オープン・別ユーザーアクセス拒否・戻る／進む）の追加
    - `docs/DEPLOY.md`・`deploy_assets/README.md`・`docs/MANUAL_TESTS.md`・`docs/project/features.md` の同期更新
- **完了条件**: ルート配置（Warp 等）およびサブディレクトリ CGI 配置（Apache + `setup.sh`）の双方で、文書を開くとブラウザ URL が `<base>/documents/<docId>` へ更新され、その URL への直接アクセス（オンライン／オフライン・未ログイン後のログイン遷移を含む）で所有者一致の検証を経て対象文書が開かれ、別ユーザー・不存在文書は拒否されてルートへ戻り、戻る／進む（未保存変更保護含む）および Markdown TOC リンク・PWA オフライン起動が自動テストおよび `docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M26: 小型画面向けコンパクトレイアウト設定とエディタ上部メニュー最適化
- **目的**: 画面の小さいスマートフォン（幅 360〜390px・高さ 640〜740px 程度）でエディタ上部のヘッダー・ツールバー・補助バー群が画面の半分近くを占めてしまう問題を解消するため、表示設定にレイアウト密度（自動／標準／コンパクト）および Markdown 入力補助バーの折りたたみ機能を導入し、PC ブラウザでの実用性を維持しつつ小型画面での執筆領域を大幅に拡大する。
- **前提・制約**:
  - 表示設定（`DisplaySettings`）にレイアウト密度 3 択（`自動` / `標準` / `コンパクト`、既定は `自動`）を追加し、既存のテーマ・文字サイズと同様にブラウザ単位（`localStorage`）で永続化する（既存保存データの後方互換デコードを保証する）。
  - 「自動」設定時は狭い画面幅（小型スマートフォン相当、例: 幅 600px 以下を目安）のみコンパクトレイアウトを適用し、PC ブラウザや広幅画面では従来の標準レイアウトを維持する。手動で「標準」「コンパクト」を選んだ場合は画面幅を問わず明示設定を優先する（ただし PC 広幅 `>= 900px` での手動「コンパクト」時は、2 ペイン前提の要素である「一覧へ」非表示・分割モード維持を保ちつつ、ヘッダー／ツールバーの省スペース圧縮および必要に応じたメニュー集約・横溢れ防止を行う）。
  - エディタ画面上部の 2 段構成（アプリヘッダー＋エディタツールバー）は操作体系維持のため残しつつ、コンパクト時はボタンの小型化・ラベル短縮／記号アイコン化・状態表示とメニューの集約により各段を折り返さない 1 行ずつへ圧縮する。
  - 記号・アイコン化したボタンには必ず I18n 経由の `aria-label` / `title` を既存操作名（`一覧へ` / `その他` / `新規作成` 等）と整合させて付与し、アクセシビリティとテスト識別性を維持する。また「標準」モード時は既存の 44px タッチターゲットを維持し、「コンパクト」モード時のみ `@media (pointer: coarse)` 側ルールも含めて最小高さ・余白を意図的に緩和する。
  - 文書一覧画面（サイドバー）のフィルタ折りたたみ等のコンパクト化は本マイルストーンの対象外とし、[backlog.md](./backlog.md) へ先送りする。
- **作業項目**:
  - **Phase 1（レイアウト密度・補助バー開閉設定モデルと永続化・表示設定 UI 拡張）**:
    - `TamaTsuzura.Client.OfflineSync` の `DisplaySettings` へレイアウト密度（`LayoutDensity`: `DensityAuto` / `DensityStandard` / `DensityCompact`、既定 `DensityAuto`）および Markdown 補助バーの折りたたみ状態（既定: 展開、ブラウザ単位で永続化）を追加し、旧 JSON からの後方互換デコードおよびフォールバック JSON 整合を実装
    - ブラウザブリッジ（`src/client/web/browser-bridge.js` の `readDisplaySettingsFromStorage` / `applyDisplaySettingsToDom` / `saveDisplaySettings` ホワイトリスト拡張、および `TamaTsuzura.Client.OfflineSync` の `OfflineStore`）で `:root` の `data-layout-density` 属性等を同期反映し、起動時チラつきを抑止
    - 表示設定バー（`viewDisplaySettingsBar`）へレイアウト密度の 3 択セグメントを追加し、狭幅・コンパクト時にも見やすく収まるスタイルへ調整
    - 追加 UI 文言・短縮ラベル・記号ボタン用 `aria-label` / `title` をすべて `TamaTsuzura.Client.I18n` へ集約
  - **Phase 2（エディタ上部メニューの 1 行圧縮・集約と補助バー折りたたみ実装）**:
    - アプリヘッダー（`.tt-header`）のコンパクト最適化：`flex-wrap: nowrap` で 1 行固定とし、タイトル省略表示（`min-width: 0`）・通常オンライン時の接続インジケータ省スペース化（オフライン／エラー／未同期／競合時は明確に表示しつつ、複数バッジと「今すぐ同期」ボタンが重なっても「メニュー」ボタンが画面外へ押し出されない短縮表記・優先配置等を配慮）・「新規作成」「メニュー」ボタンの小型化および短縮／アイコン化を実装
    - エディタツールバー（`.tt-editor-toolbar`）のコンパクト最適化：`flex-wrap: nowrap` で 1 行固定とし、「一覧へ」の小型アイコン化（`←`）、保存ボタンと未保存／保存済み状態の統合（既存状態クラスの整合配慮）、編集／プレビュー切替の省スペース集約（超小型タブまたは 1 ボタン切替）、Undo／Redo の小型記号ボタン化（`↶`/`↷`、`data-keep-editor-focus="true"` 維持）、「その他」メニューボタン（`⋯`）への集約、ゴミ箱内読み取り専用文書表示時の整合、および広幅（`>= 900px`）手動コンパクト時の `App.hs`（`ViewportNarrowChanged`）との整合を実装
    - タイトル入力欄（`.tt-doc-header-fields`）の上下余白・高さ圧縮、および Markdown 入力補助バー（`.tt-md-helper-bar`）のボタン小型化＋開閉（折りたたみ）トグル実装（トグルには `data-keep-editor-focus="true"` を付与し、「標準」モードへ切替時も再展開不能にならない導線または自動展開とする）
    - `styles.css` の `@media (pointer: coarse)` 44px 強制ルールをコンパクト時に確実に上書きする詳細度・記述順調整、およびソフトキーボード展開時（`data-keyboard-open="true"`）・ダークモード・オーバーフローメニュー配置・極小幅（320〜375px）での非破綻を検証・調整
  - **Phase 3（自動テスト拡充・E2E・ドキュメント同期）**:
    - `src/client/test/Spec.hs` へ `DisplaySettings` の JSON 往復・旧フォーマット後方互換・レイアウト密度切替・補助バー折りたたみ・ビュー属性（`aria-label` 等）の単体テストを追加
    - `e2e/` Playwright テストへ狭幅モバイルビューポート（360〜375px）でのコンパクト自動適用、ヘッダー／ツールバー各 1 行収容（折り返し無し・占有高さ削減・タッチ環境相当での 44px 非強制確認）、標準／コンパクト手動切替とリロード永続化、補助バー折りたたみの検証を追加し、既存モバイル E2E（`02-editor-markdown-search-trash.spec.mjs` 等）とのロール／セレクタ整合を確認・同期更新
    - `docs/MANUAL_TESTS.md`（小型スマホ実機・狭幅検証手順の追加、および既存 `MT-21` の 44px タッチ領域確認条件を「標準モード時」へ整合更新）および必要に応じて `docs/project/features.md` を同期更新
- **完了条件**: 狭幅画面（360〜390px 幅）において既定の「自動」設定でコンパクトレイアウトが適用され、アプリヘッダーとエディタツールバーが折り返さず各 1 行に収まり、Undo/Redo の小型記号ボタン・Markdown 補助バーの折りたたみ・表示設定からの「自動／標準／コンパクト」切替とリロード維持・PC 広幅での従来レイアウト維持および手動コンパクト時の整合が、自動テスト（Haskell 単体テスト＋Playwright E2E）および `docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M27: エディタ下段（ステータスバー・拡張クイックバー）のコンパクト化対応
- **目的**: 小型スマートフォンにおいて、エディタ下段のステータスバー内拡張クイックバー（`.tt-statusbar` / `.tt-ext-bar`）がモバイル 44px タッチターゲット強制と折り返しによって画面下部の 140〜180px を占有してしまう問題を解消し、M26 で整備したレイアウト密度設定（自動／標準／コンパクト）と連動したコンパクト表示および折りたたみ機能によって執筆領域をさらに拡大する。
- **前提・制約**:
  - 対象範囲はエディタ下段のステータスバー（`.tt-statusbar`）およびその内部の拡張クイックバー（`.tt-ext-bar`）とする。ツールバーから開く拡張機能管理パネル（`.tt-ext-panel`）のコンパクト化は本マイルストーンの対象外とし、[backlog.md](./backlog.md) へ先送りする。
  - 表示設定（`DisplaySettings`）へ拡張クイックバー表示モード（`ExtQuickBarMode`: `ExtQuickBarAuto` / `ExtQuickBarExpanded` / `ExtQuickBarCollapsed`、既定は `ExtQuickBarAuto`）を追加し、既存の `localStorage`（`tamatsuzura_display_settings`）へブラウザ単位で永続化する（旧 JSON からの後方互換デコードを保証する）。
  - 既定の `ExtQuickBarAuto` では、狭幅コンパクト表示が有効なとき（`layoutDensity = auto` かつ幅 600px 以下、または `layoutDensity = compact` かつ幅 899px 以下）は初期状態で折りたたまれ、ステータスバー全体が 1 行（~32px、右端に `拡張 ▸` トグル）に収まる。PC 広幅（`>= 900px`）および「標準」モード時は従来どおり展開状態を維持する。
  - トグルボタンタップ時は現在の実効展開状態を反転して `ExtQuickBarExpanded` / `ExtQuickBarCollapsed` として永続化し、展開時も狭幅コンパクト下では折り返さない 1 行横スクロールの小型ボタン列（~26〜28px、`@media (pointer: coarse)` 44px 強制を意図的に上書き）として表示する。トグルボタンは全密度モードで常に操作可能とし、再展開不能にならない構成とする（`aria-expanded` / `aria-label` / `data-keep-editor-focus="true"` を付与）。
  - 「標準」モード時は既存の 44px タッチターゲットと折り返し展開表示を維持し、既存のソフトキーボード展開時非表示（`:root[data-keyboard-open="true"] .tt-pane-editor .tt-statusbar`）や E2E ステータス文言検証（`r2`・`ドラフト退避済み` 等）との互換性を損なわない。
- **作業項目**:
  - **Phase 1（拡張クイックバー開閉状態モデル・小型画面判定・永続化基盤）**:
    - `TamaTsuzura.Client.OfflineSync` の `DisplaySettings` へ `ExtQuickBarMode`（`ExtQuickBarAuto` / `ExtQuickBarExpanded` / `ExtQuickBarCollapsed`、既定 `ExtQuickBarAuto`）を追加し、旧 JSON からの後方互換デコード・エンコード・フォールバック JSON 整合を実装
    - `src/client/web/browser-bridge.js`（`normalizeDisplaySettings` / `saveDisplaySettings` ホワイトリストおよび `max-width: 600px` 判定・監視）・`TamaTsuzura.Client.OfflineSync`（`OfflineStore.isViewportCompact` および Miso Subscription `viewportCompactSub`）・`TamaTsuzura.Client.App`（`isCompactViewport` / `ViewportCompactChanged` / `ToggleExtQuickBar` / `mkClientComponent` の `subs` 登録 / 純粋判定関数 `isExtQuickBarExpanded`）を実装
    - 拡張クイックバー開閉ボタン用のラベル・短縮ラベル・`aria-label`・カーソル短縮表示文言を `TamaTsuzura.Client.I18n` へ集約し、`src/client/test/Spec.hs` に JSON 往復・旧 JSON 互換・実効展開判定・トグル永続化の単体テストを追加
  - **Phase 2（エディタ下段ステータスバー・拡張クイックバーのコンパクト UI・CSS 実装）**:
    - `TamaTsuzura.Client.View` の `viewEditorStatusBar` および `viewExtensionQuickActions` を更新し、開閉トグルボタン（`aria-expanded` / `aria-label` / `title` / `data-keep-editor-focus="true"`）・コンパクト向け短縮ラベル（`viewAdaptiveLabel`）・折りたたみ／展開クラス切り替え・表示可能な有効拡張コマンド 0 件時（プレーンテキスト文書で Markdown 専用拡張のみ有効な場合を含む）の非表示・ゴミ箱読み取り専用時のボタン無効化整合を実装
    - `src/client/web/styles.css` 末尾の M26 コンパクトレイアウトセクション（`@media (max-width: 899px)`・`@media (pointer: coarse)` 後方）へ、`.tt-statusbar` / `.tt-status-metrics` / `.tt-ext-bar` / `.tt-ext-bar-toggle` および `.tt-statusbar` 配下適応ラベルのコンパクトルールを追加（全幅手動コンパクトのスリム化、`< 900px` 手動コンパクトおよび `<= 600px` 自動コンパクトの 1 行折りたたみ＆1 行横スクロール展開、`ドラフト退避済み` 表示時も含めた 320〜359px 極小幅での `.tt-status-metrics` 横スクロール吸収とトグル押し出し防止、`:root[data-keyboard-open="true"]` 非表示ルール非上書き、safe-area-inset-bottom およびダークモード整合）
    - `src/client/test/Spec.hs` にビュー出力単体テスト（コンパクト既定折りたたみ、展開時クイックボタン出力、`aria-expanded` / `aria-label` / `data-keep-editor-focus`、標準／PC 広幅での既定展開、表示可能コマンド 0 件・読み取り専用ケース）を追加
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/tests/06-compact-layout-and-helper-bar.spec.mjs`（または専用 spec）へタッチ有効 360×640 / 320×568 ビューポートでの下段拡張バー検証を追加（自動コンパクト既定 1 行折りたたみ・高さ削減、`ExtQuickBarAuto` 状態からの標準モード切替時の展開＆44px 維持、タップ展開時の 1 行横スクロール＆非折り返し＆44px 上書き＆コマンド実行、展開／折りたたみ状態のリロード永続化、1280×800 PC 広幅での従来レイアウト維持・手動コンパクト整合）
    - ローカル Warp サーバに対する Playwright E2E 実行（既存 `02` / `03` / `04` / `06` 含む）でリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`（MT-40 追加・必要に応じ MT-39 整合）・`docs/project/features.md`・`docs/project/history/M27.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: 狭幅スマートフォン（360〜390px 幅、320px 極小幅含む）において既定の「自動」設定でエディタ下段の拡張クイックバーが初期折りたたみされステータスバー全体が 1 行に収まり、タップで折り返さない 1 行横スクロールの小型ボタン列へ展開してコマンド実行でき、開閉状態のリロード永続化・標準モード切替時の展開および 44px 維持・PC 広幅での従来表示維持が自動テスト（Haskell 単体テスト＋Playwright E2E）および `docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M28: スマートフォン片手操作向けボトム操作バー・キーボード統合バー対応
- **目的**: スマートフォンを片手（右手／左手）で操作する際、エディタ上部にある「保存」「Undo／Redo」「その他」等へ親指が届きにくい課題を解消するため、表示設定で切り替え可能なスマートフォン専用のボトム操作バー（右手／左手ミラー配置）と、ソフトキーボード展開時に画面最下段（キーボード直上）へ執筆操作を集約する 1 行キーボードアクセサリバーを導入する。
- **前提・制約**:
  - 対象画面はエディタ画面の操作バー（`.tt-editor-toolbar`）および Markdown 入力補助バー（`.tt-md-helper-bar`）とする。文書一覧画面（サイドバー）の主要操作（新規作成・メニュー等）の片手操作最適化は本マイルストーンの対象外とし、[backlog.md](./backlog.md) へ先送りする。
  - 表示設定（`DisplaySettings`）へスマートフォン向け操作バー配置（`MobileToolbarPosition`: `ToolbarTop` / `ToolbarBottomRight` / `ToolbarBottomLeft`、JSON 値 `"top"` / `"bottom-right"` / `"bottom-left"`、既定は現行互換の `ToolbarTop`）を追加し、既存の `localStorage`（`tamatsuzura_display_settings`）へブラウザ単位で永続化する（旧 JSON からの後方互換デコードを保証する）。
  - 本設定はスマートフォン狭幅（`< 900px`、`state.isViewportNarrow` および `@media (max-width: 899px)`）のみに適用し、PC 広幅（`>= 900px`）では設定値にかかわらず従来のレイアウトを維持する（表示設定バー内の当該グループも PC 広幅では `.tt-mobile-only` 相当で非表示とし、設定値自体の永続化は画面幅によらず維持する）。また既定値（`上部`）では現行の DOM・CSS・既存テスト挙動を完全に保持し、別ブランチに分けず表示設定からいつでも現行レイアウトと比較・切替できるようにする。
  - **ハイブリッド配置仕様（案 B）**:
    - **DOM 分離構造**: M26 コンパクト CSS（`.tt-editor-shell .tt-editor-toolbar` 等）およびパネル状態クラス（`tt-history-open` / `tt-extensions-open`）との互換を維持するため、`.tt-editor-shell` は外殻として維持し、内部を「縦スクロール領域（例: `.tt-editor-scroll`、タイトル・メタデータ・検索・履歴／拡張パネル・バナー・ワークスペース・ステータスバーを包含し、既存 `.tt-editor-shell > .tt-banner` 等のセレクタも整合更新）」と「最下段固定ドック（例: `.tt-editor-bottom-dock`、`flex-shrink: 0`）」へ分離する。下部モード（`state.isViewportNarrow` かつ `ToolbarBottomRight` / `ToolbarBottomLeft`）時は通常時から `.tt-md-helper-bar` と `.tt-editor-toolbar` を最下段固定ドック内へ配置し、DOM の二重描画や JS→Wasm 往復なしに CSS のみでキーボード展開時の 1 行集約へ切り替えられる構成とする。
    - **通常時（キーボード非表示・下部モード時）**: 最下段固定ドック内で利き手側に最頻出の `保存`（＋状態ドット）・`↶`（Undo）・`↷`（Redo）を集約し、誤操作による画面離脱を避けたい `←`（一覧へ）を反対端へ退避した左右ミラー構成とする（右手：`[←][⋯][編集/プレ][¶] … [↶][↷][●保存]`、左手：`[保存●][↶][↷] … [¶][編集/プレ][⋯][←]` 相当。`←` と `保存` を分離できるグルーピングへ整理）。その他メニュー（`⋯`）は上向きポップアップ（`bottom: calc(100% + 4px)`）へ反転し、右手モードは左アンカー（`left: 0.5rem; right: auto`）・左手モードは右アンカー（`right: 0.5rem; left: auto`）とすることで左右どちらの端からも見切れない配置とする。
    - **ソフトキーボード展開時（`:root[data-keyboard-open="true"]`・下部モード時）**: 既存の `interactive-widget=resizes-content` および `window.visualViewport` 追従基盤（`--tt-viewport-height` / `--tt-viewport-offset-top`）を活かしつつ、`browser-bridge.js` で CodeMirror 本文フォーカスを識別する属性（例: `data-keyboard-target="editor"`）を付与し、**本文フォーカスかつ編集可能コンテキスト時**（`not readOnly && editorViewMode /= ModePreview && not isHistoryOpen && not extensionsPanelOpen`）に限って最下段固定ドックを **1 行キーボードアクセサリバー** へ自動集約する（利き手側に `↶`・`↷`・`保存` をピン留め固定し、残り幅へ横スクロールの Markdown 入力補助ボタン群を配置、非執筆ボタンの `←`・`編集/プレビュー` 等は一時非表示）。`mdHelperCollapsed == True` の場合は M26 の折りたたみ設定を尊重して Markdown 補助ボタン群を非表示に保ちつつ、再展開用の `¶` トグル（`data-keep-editor-focus="true"`）を 1 行バー内に残してキーボードを閉じずに展開できるようにする。ピン留め操作および Markdown 補助ボタンは `data-keep-editor-focus="true"` によりソフトキーボードを閉じずに操作できる設計とする（iOS Safari のキーボード高速開閉直後に生じうる 1〜数フレームの追従遅延は [BROWSER_COMPATIBILITY.md](../BROWSER_COMPATIBILITY.md) の既知制約に準ずる）。
    - **非本文入力欄・レイアウト密度「標準」との整合**: タイトル入力欄・検索／置換欄（ゴミ箱読み取り専用文書を含む）・メタデータ欄・拡張パラメータ欄にフォーカスしてキーボードが開いた場合は 1 行アクセサリバー（本文向け Markdown 補助）へは切り替えず、入力欄と干渉しない挙動とする。またレイアウト密度「標準」×下部モードではタッチ領域の最小高さ 44px を維持しつつ、通常時の最下段ドックは折り返し許容とし、キーボード展開時の 1 行アクセサリバーではピン留め側 `↶`/`↷` を記号表示（`aria-label`/`title` 維持）にすることで 320px 極小幅でも横スクロール補助領域を確保する。
  - ゴミ箱内読み取り専用文書・プレーンテキスト文書・履歴／拡張管理パネル表示中・`safe-area-inset-bottom`（二重余白およびキーボード展開時余白の防止）・ダークモード・極小幅（320px）と一貫して整合させる。
- **作業項目**:
  - **Phase 1（スマホ操作バー配置設定モデル・永続化・表示設定 UI 拡張）**:
    - `TamaTsuzura.Client.OfflineSync` の `DisplaySettings` へ `MobileToolbarPosition`（`ToolbarTop` / `ToolbarBottomRight` / `ToolbarBottomLeft`、既定 `ToolbarTop`）を追加し、旧 JSON からの後方互換デコード・エンコード・フォールバック JSON 整合を実装
    - `src/client/web/browser-bridge.js`（`normalizeDisplaySettings` / `applyDisplaySettingsToDom` / `saveDisplaySettings` ホワイトリスト拡張）で起動時同期に `:root[data-mobile-toolbar]` を反映し、初回描画チラつきを抑止
    - `TamaTsuzura.Client.App`（`SetMobileToolbarPosition` 等）・`TamaTsuzura.Client.View`（`viewDisplaySettingsBar` へ狭幅スマートフォン限定 `.tt-mobile-only` 相当の 3 択セグメント追加。320px 幅×「標準」密度でも溢れない短縮選択肢表記＋完全名 `aria-label`/`title` および折り返し配慮）・`TamaTsuzura.Client.I18n`（設定ラベル・選択肢・`aria-label` 文言集約）を実装
    - `src/client/test/Spec.hs` へ `DisplaySettings` の JSON 往復・旧 JSON 後方互換・操作バー配置切替の単体テストを追加
  - **Phase 2（エディタ下部固定ドック＆キーボード展開時 1 行アクセサリバーの UI・CSS 実装）**:
    - `TamaTsuzura.Client.View` のエディタ構造（`viewActiveEditor` / `viewEditorToolbar` / `viewMarkdownHelperBar`）を整理し、`.tt-editor-shell` 外殻を保ったまま内部のスクロール領域と最下段固定ドックを分離。`state.isViewportNarrow` かつ下部モード時は通常時から `.tt-md-helper-bar` と `.tt-editor-toolbar` を最下段固定ドック内へ統合配置し、左右ミラー配置向けグルーピング（`←` と `保存` の分離）・`mdHelperCollapsed == True` 時の `¶` 再展開トグル保持・プレーンテキスト／ゴミ箱読み取り専用／パネル展開時の整合・`保存` 等の `data-keep-editor-focus="true"` 適用を実装
    - `src/client/web/browser-bridge.js` で CodeMirror 本文（`.cm-content`）フォーカスを識別する属性（`data-keyboard-target="editor"` 等）の同期更新を追加し、タイトル／検索／メタデータ／拡張パラメータ入力時の 1 行アクセサリバー誤発動を防止
    - `src/client/web/styles.css` へ狭幅（`< 900px`）限定の下部配置ルール（`data-mobile-toolbar="bottom-right"` / `"bottom-left"`）を追加：右手／左手ミラー配置、上向きオーバーフローメニュー展開（右手は左アンカー・左手は右アンカー、`.tt-editor-pane` の `overflow: hidden` 等による上端クリップ回避・`max-height` 調整・モーダル `z-index: 50` 未満維持）、`env(safe-area-inset-bottom)` の最下段移管とキーボード展開時の余白抑止、`:root[data-keyboard-open="true"][data-keyboard-target="editor"]` 下の 1 行アクセサリバー固定追従と本文最小高さ維持、標準（44px・通常時折り返し許容・1 行バー時 `↶`/`↷` 記号化）／コンパクト（~30px）両密度・ダークモード・320px 極小幅セーフガードを整備
    - `src/client/test/Spec.hs` に下部モード・ミラー配置・フォーカス維持属性・`mdHelperCollapsed`・読み取り専用／プレーンテキスト整合・PC 広幅非適用のビュー単体テストを追加
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へタッチ有効狭幅ビューポート（360×640 / 320×568）での E2E テストを追加（既定 `上部` の従来維持、`下部（右手）` / `下部（左手）` 切替による画面最下段配置と左右ミラー座標検証、上向きオーバーフローメニュー展開と操作、本文フォーカス＋ソフトキーボード展開相当状態での 1 行アクセサリバー集約・縦高さ削減・MD 補助挿入・`mdHelperCollapsed` 時の `¶` 再展開・Undo/Redo・保存・フォーカス維持、非本文入力欄フォーカス時の非誤発動、標準密度 320px 整合、リロード永続化、1280×800 PC 広幅での従来レイアウト不変および表示設定グループ非表示確認）
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 `02` / `03` / `04` / `06` / `07` 含む）でリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`（実機 Android Chrome / iOS Safari での片手操作・キーボード直上追従・変換候補バー近傍の誤タップ確認手順を追加）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・必要に応じ `docs/BROWSER_COMPATIBILITY.md`・`docs/project/history/M28.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: 狭幅スマートフォン（360〜390px 幅、320px 極小幅含む）において表示設定から「上部（既定）／下部（右手）／下部（左手）」を切り替え・リロード永続化でき、下部選択時は通常時に最下段固定ドック（左右ミラー配置・上向きメニュー展開）、本文フォーカス＋ソフトキーボード展開時にキーボード直上の 1 行アクセサリバー（利き手側ピン留めの保存・Undo/Redo＋横スクロール Markdown 補助または `¶` 再展開トグル、キーボード非クローズ）として非本文入力欄とも干渉せず破綻なく動作し、標準／コンパクト両密度・PC 広幅および既定「上部」設定の既存レイアウトを一切損なわないことが、自動テスト（Haskell 単体テスト＋Playwright E2E）および `docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M29: 文書ごとのカーソル・スクロール位置の自動記憶と復元
- **目的**: 文書ごとに最後にカーソルを置いていた位置およびスクロール位置をブラウザのローカルストレージ（IndexedDB・ユーザー別）へ常時自動記憶し、別文書からの切り替え・一覧からの再オープン・ページリロード・ディープリンク再訪時にその位置へカーソルと表示位置を復元することで、長文執筆や複数文書を行き来する作業の再開性を高める。
- **前提・制約**:
  - **保存先・所有者分離・スコープ**: 記憶の永続化先はブラウザ単位の IndexedDB（既存 DB のスキーマバージョンを `DB_VERSION = 5` へ段階移行して新規オブジェクトストア例 `doc_cursor_positions` を複合キー `keyPath: ["ownerId", "docId"]` 相当で追加）とし、同一ブラウザ上の別アカウントへの情報漏洩および `local-*` ID 等の衝突を防ぐ。サーバ API や SQLite スキーマは変更せず、オフライン状態でも同等に動作させる（複数端末間でのカーソル位置サーバ同期は本マイルストーンの対象外とし、[backlog.md](./backlog.md) へ先送りする）。
  - **記憶内容と常時有効**: 記憶対象は文書ごとのカーソル位置（CodeMirror 6 の UTF-16 文字オフセット `cursorOffset`、選択範囲がある場合は選択先端 `head` を採用）およびエディタ内スクロール位置（`scrollTop`）とする。表示設定への ON/OFF トグルは設けず常時有効とする。復元時に他端末更新やドラフト変化等で本文長が変わっていた場合は、現在の本文長 `[0, doc.length]`（およびサロゲートペア境界を壊さない範囲）へ安全にクランプしたうえでスクロール位置を復元し、復元されたカーソル位置が画面外に隠れる場合は可視領域へ収まるよう補正する。
  - **復元時のフォーカス挙動（PC / モバイル分離）**: 文書を再度開いてカーソル・スクロール位置を復元する際、PC 広幅・非タッチ環境かつ編集可能状態（ゴミ箱の読み取り専用文書・プレビューモード・モーダル表示中・履歴／拡張管理パネル展開中・検索パネル操作中、および背景リフレッシュによる既存フォーカス非奪取ケースを除く）ではエディタへ自動フォーカスして即座に入力を再開できるようにする。一方、スマートフォン等の狭幅／タッチ環境（`isViewportNarrow` または `matchMedia("(pointer: coarse)")` 相当）ではソフトキーボードの意図しない自動展開を避けるため自動フォーカスは行わず、カーソル配置とスクロール位置の復元のみを行う（ユーザーが本文をタップすれば復元位置から即座に編集可能）。
  - **性能・ライフサイクル整合**:
    - 毎打鍵・毎スクロールでの過剰な IndexedDB 書き込みを防ぐためデバウンス（例: 300〜500ms 程度）で永続化しつつ、文書切替・エディタアンマウント・`visibilitychange`（タブ非表示）・`pagehide` 時は既存の `capturePendingEditorBody()` と同様に JS 側からアクティブな `(ownerId, docId)` 文脈とエディタの最新 `(cursorOffset, scrollTop)` を同期回収し、解決済み IndexedDB 接続 (`resolvedDb`) へ同一ターンでフラッシュ開始してデバウンス窓内の取りこぼしを防ぐ。
    - 起動時の省メモリ方針（M14）に従い、ストアの件数上限と古い記録の LRU 追い出し（例: ユーザーあたりまたは全体で上限件数管理）を設ける。また起動時読込は既存のブートストラップ合流（`offlineStoreLoading` / `draftsLoading` 完了後の `maybeOpenInitialDocument`）と同期し、リロード・ディープリンク初期オープン時の未読込レースを防止する。
    - オフライン作成文書（`local-*`）がオンライン同期・明示保存・マルチタブ同期（`TabDocSaved`）で正規 ID へ昇格する際（`renameDocumentId` / `CmdRenameDocumentId` 経路）は旧 ID の記録を新 ID へ引き継ぎ、文書の完全削除（単体削除・ゴミ箱一括削除・未同期ローカル文書破棄・マルチタブ `TabDocDeleted` 永久削除通知含む）時には対応レコードを掃除する。
    - 既存機能（Haskell 拡張適用時の明示的選択範囲・検索／置換ジャンプ・Markdown TOC アンカー遷移・未保存ドラフト復元・エディタ再マウント時の `preservedMountState`・同一文書再オープン／背景リフレッシュ）と競合せず、明示的なジャンプや拡張結果のカーソル指定が記憶値で上書きされないこと。
- **作業項目**:
  - **Phase 1（カーソル・スクロール位置データモデル・環境判定と IndexedDB 永続化基盤）**:
    - `TamaTsuzura.Client.OfflineSync`（および `OfflineStore`）へ文書カーソル・スクロール位置レコード型（例: `DocumentCursorPosition`: `ownerId` / `docId` / `cursorOffset` / `scrollTop` / `updatedAt` 等）、純粋な値正規化・UTF-16 長クランプ（サロゲートペア境界保護含む）・JSON シリアライズ／デシリアライズ関数、読込・保存・ID 付け替え・削除メソッド、および粗ポインタ判定（`isCoarsePointer` と必要に応じ `coarsePointerSub`、M27 の `isViewportCompact` と同パターン）を追加
    - `src/client/web/browser-bridge.js` の IndexedDB スキーマを `DB_VERSION = 5` へ段階移行して複合キー（`keyPath: ["ownerId", "docId"]` 相当）のカーソル位置オブジェクトストア（例: `doc_cursor_positions`、上限件数 LRU 整理付き）および `matchMedia("(pointer: coarse)")` 検出を追加し、デバウンス書き込みとアクティブ `(ownerId, docId)` 文脈の `pagehide` / `visibilitychange` 同期回収フラッシュ連携を実装
    - `src/client/test/Spec.hs` へ JSON 往復・不正値／負値フォールバック・本文長超過クランプ（改行正規化・絵文字サロゲートペア境界含む）・所有者分離・`local-*` ID 昇格付け替えの単体テストを追加
  - **Phase 2（CodeMirror 6 ブリッジ拡張とクライアント状態遷移・ライフサイクル統合）**:
    - `src/client/web/editor-entry.js` および `TamaTsuzura.Client.EditorBridge` を拡張し、カーソル移動・編集・スクロール停止時の位置採取（デバウンス通知、`unmount`/文書切替時の最新カーソル・`scrollTop` 採取、および `pagehide`/`visibilitychange` 同期回収用アクセサ）、ならびに `syncDocument` / `mount` 時の初期カーソル位置・`scrollTop` 復元（クランプ＋カーソル可視領域補正）と自動フォーカス制御（PC 広幅・非タッチ・編集可能時のみ自動フォーカス、狭幅／粗ポインタ・読み取り専用・プレビュー・モーダル／パネル展開時は非フォーカス、`editor-entry.js` 側でも防御的チェック）を実装
    - `TamaTsuzura.Client.App` へ起動時ブートストラップ合流（`maybeOpenInitialDocument` 実行前のカーソル位置読込完了保証）を含む文書オープン時（文書一覧選択・ディープリンク起動・起動時ドラフト自動復元・戻る／進む・オフラインキャッシュ表示・同一文書再オープン）の位置復元連携、文書切替・文書クローズ・ログアウト前の最新位置フラッシュ、`local-*` 昇格時（明示保存・背景同期・マルチタブ `TabDocSaved` 含む）のキー引き継ぎ、完全削除時（単体削除・ゴミ箱一括削除・未同期ローカル破棄・マルチタブ `TabDocDeleted` 含む）の記録削除、および背景リフレッシュ（`SelectedDocumentRefreshed`）・拡張適用・検索ジャンプ・`preservedMountState` 再マウントとの非衝突制御を実装
    - `src/client/test/Spec.hs` へ文書オープン時の復元ペイロード生成、起動時ブートストラップ合流、編集・切替・再オープン時の保存／復元遷移、PC／モバイル（狭幅・粗ポインタ）での純粋自動フォーカス判定、読み取り専用・プレビュー・パネル展開時の非フォーカス、`local-*` 昇格・完全削除時の状態整合の単体テストを追加
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ文書ごとのカーソル・スクロール位置記憶＆復元 E2E テストを追加（長文文書で任意行・列へカーソル移動およびスクロール → 別文書へ切替 → 元文書へ戻ってカーソル行／列・スクロール位置・PC 自動フォーカスが復元されること、デバウンス窓内の即時リロードおよびディープリンク再訪後も復元されること、複数文書で個別に記憶されること、別アカウントへ漏洩しないこと、モバイル狭幅・タッチ環境では位置とスクロールは復元されるが自動フォーカスされないこと、本文短縮後に末尾へ安全クランプされること、オフライン編集・再オープンでも復元されること）
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 spec 含む）でリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`（PC / モバイル実機でのカーソル・スクロール復元およびモバイル非自動フォーカスの検証手順追加）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M29.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: 複数文書を行き来した際やページリロード・ディープリンク再訪・オフライン利用時に、文書ごとに記憶された最後のカーソル位置およびスクロール位置（本文短縮時は末尾へ安全クランプ）がユーザー分離された IndexedDB から自動復元され、PC では自動フォーカスで即座に執筆を再開でき、スマートフォン狭幅／タッチ環境ではソフトキーボードを自動展開せずにカーソル・スクロール位置のみが復元されること。あわせてデバウンス窓内のリロード／離脱耐性・`local-*` ID 昇格・完全削除時の掃除・既存検索／拡張／再マウント／背景リフレッシュ機能との非衝突が、自動テスト（Haskell 単体テスト＋Playwright E2E）および `docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M30: エディタ・Markdown 装飾の標準キーボードショートカット対応
- **目的**: PC ブラウザでの執筆効率を高めるとともに、狭い画面幅（タブレット・小型ウィンドウ・外付けキーボード接続スマートフォン等）で物理キーボードを利用できる環境でも画面幅を問わず一貫して動作するよう、Google ドキュメント準拠の標準キーボードショートカット（保存・Undo／Redo・Markdown 装飾・見出し・リスト・引用・字下げ／字上げ・ルビ／傍点・プレビュー切替・コマンドパレット・ショートカット一覧ヘルプ）を体系的に整備する。あわせて Markdown 装飾コマンドをトグル／スマート切替へ統一し、既存の Markdown 入力補助バーボタンとも挙動を一致させる。
- **前提・制約**:
  - **画面幅・レイアウト非依存とコンテキスト別ガード**: ショートカット受付は `isViewportNarrow` やレイアウト密度（標準／コンパクト）・操作バー配置（上部／下部）・Markdown 補助バーの折りたたみ状態に依存させず、物理キーボードが使えるあらゆる画面幅で動作させる。編集・装飾系ショートカットは、ゴミ箱内読み取り専用文書・プレビュー専用モード（`ModePreview`）・履歴／拡張管理パネル表示中・モーダル表示中・IME 変換中（`isComposing` / `keyCode === 229`）での誤編集ガードを徹底する。一方、非編集系ショートカットのうち `Ctrl+Alt+P` / `Cmd+Option+P`（Markdown 文書の編集／プレビュー切替、広幅は `ModeEdit → ModeSplit → ModePreview → ModeEdit`・狭幅は `ModeEdit ⇄ ModePreview`、ゴミ箱内読み取り専用 Markdown 文書でも現行タブ同様に切替可）および `Mod+S`・`Mod+Shift+P`・`Mod+/` は `ModePreview` 中も有効とする（なお `Mod+/` は認証済み画面であれば文書未選択時でも利用可、ただしモーダル表示中・IME 変換中は抑止）。またプレーンテキスト文書（`FormatPlainText`）では Markdown 装飾・見出し・リスト・引用・ルビ・傍点・プレビュー切替を発火させず（保存・Undo／Redo・検索／置換・字下げ／字上げ・コマンドパレット・ヘルプは利用可）、既存の `canRunMarkdownHelper` 方針と整合させる。
  - **OS 別修飾キー・キーボード配列・ブラウザ／CodeMirror 予約キー配慮**:
    - Windows / Linux は `Ctrl`、macOS / iPadOS は `Cmd (⌘)` を主修飾キー（以下 `Mod`）とし、macOS 標準の `Ctrl+K`（行末削除）等のシステムキーバインドは奪わない。
    - macOS の `Option` 併用による `event.key` の特殊記号化（`F`→`ƒ`・`P`→`π`・`R`→`®`・`D`→`∂` および数字キー等）や JIS / US 配列間の `Shift+数字` 差異を吸収するため、数字・記号・`Option` 併用アルファベットキーは `event.code`（`Digit0`〜`Digit9`・`Period`・`KeyP`・`KeyR`・`KeyD` 等）を適切に併用して判定する。一方、**JIS / US 配列間で物理キー位置が異なる `[` / `]`（`Mod+[` / `Mod+]`）は `BracketLeft` / `BracketRight` を使わず `event.key`（`"["` / `"]"`）で判定する**。また Windows の一部欧州キーボード配列での `AltGr`（`Ctrl+Alt` 同時入力）誤発火にも配慮する。
    - `Mod+S` に加え `Mod+B`/`I`/`E`/`K`/`F`/`Ctrl+H`/`Mod+Y`/`Mod+/` 等の非 Shift ショートカット全般へ `!event.shiftKey` ガードを適用し、`Ctrl+Shift+I`（DevTools）・`Mod+Shift+K`・macOS `Cmd+?` 等との衝突を防ぐ。さらに CodeMirror `@codemirror/commands` の `defaultKeymap` に含まれる `Mod-i`（`selectParentSyntax`）等がプレーンテキスト文書等で誤発火しないよう keymap / `guardKeymap` 側でも適切に制御する。
    - ブラウザ予約キー（特に macOS の `Cmd+[` / `Cmd+]` による履歴移動や一部ブラウザの `Ctrl+Shift+P` 等）はエディタ内で可能な限り `preventDefault()` を行いつつ、環境依存でブラウザが優先される場合の代替手段（`Tab` / `Shift+Tab`、ツールバー／メニューボタン等）をヘルプおよび [BROWSER_COMPATIBILITY.md](../BROWSER_COMPATIBILITY.md) に明記する。
  - **ショートカットキー割り当て方針（Google ドキュメント標準ベース）**:
    - **基本・検索操作**: 保存 `Mod+S`（既存、`Shift` 併用誤発火抑止・未変更ガード維持）、Undo `Mod+Z`、Redo `Ctrl+Y` / `Ctrl+Shift+Z`（Win/Linux）および `Cmd+Shift+Z` / `Cmd+Y`（macOS）（本文外の非入力欄フォーカス時にも安全にエディタの Undo/Redo を実行でき、タイトル欄・検索欄等 `<input>` / `<textarea>` フォーカス時はブラウザ標準入力 Undo/Redo を邪魔しない）、検索 `Mod+F`・置換 `Ctrl+H`（Win/Linux）/ `Cmd+Option+F`・`Cmd+Shift+H`（macOS、Google Docs 準拠補完）・次／前へ `F3` / `Shift+F3` / `Mod+G` / `Mod+Shift+G`
    - **インライン Markdown 装飾（トグル対応）**: 太字（`**...**`）`Mod+B`、斜体（`*...*`）`Mod+I`、取り消し線（`~~...~~`）`Alt+Shift+5`（Win/Linux・Google Docs 標準）および `Mod+Shift+X`（macOS・Google Docs 標準、Win/Linux でも併用可）、インラインコード（`` `...` ``）`Mod+E`、リンク挿入（`[...](https://)`）`Mod+K`（Google Docs 標準へ統一）
    - **見出し・ブロック書式（スマート切替・トグル対応）**: 標準テキスト（見出し解除）`Ctrl+Alt+0` / `Cmd+Option+0`、見出し 1〜6（`# ` 〜 `###### `）`Ctrl+Alt+1` 〜 `Ctrl+Alt+6` / `Cmd+Option+1` 〜 `Cmd+Option+6`、番号付きリスト（`1. `）`Mod+Shift+7`、箇条書きリスト（`- `）`Mod+Shift+8`、チェックリスト（`- [ ] `）`Mod+Shift+9`、引用（`> `）`Mod+Shift+.`
    - **字下げ・字上げ（インデント増減）**: 字下げ `Tab`（既存）および `Mod+]`（Google Docs 標準）、字上げ `Shift+Tab`（既存）および `Mod+[`（Google Docs 標準）
    - **TamaTsuzura 固有記法**: ルビ（`｜...《》`）`Ctrl+Alt+R` / `Cmd+Option+R`、傍点（`《《...》》`・トグル対応）`Ctrl+Alt+D` / `Cmd+Option+D`
    - **表示・ツール操作**: 編集／プレビュー切替 `Ctrl+Alt+P` / `Cmd+Option+P`（Markdown 文書時のみ、広幅は `Edit → Split → Preview → Edit`・狭幅は `Edit ⇄ Preview`、切替前に 180ms デバウンス窓内の未同期本文をフラッシュ）、コマンドパレット（拡張クイック実行）`Mod+Shift+P`（従来の `Mod+K` から移行しリンク挿入との競合を解消）、ショートカット一覧ヘルプ `Mod+/`（Google Docs 標準、およびヘッダ内メニュー `≡` からの起動導線）
  - **トグル・スマート切替仕様と性能要件**:
    - インライン装飾（太字・斜体・取り消し線・インラインコード・傍点）は、選択範囲または隣接マーカーが既に該当装飾で囲まれている場合に再押下で解除する（`**` と `*` の入れ子 `***...***` を誤判定しないこと）。未選択時は空マーカーを挿入して内側へカーソルを配置し、連続押下で空マーカーを解除する。
    - ブロック書式（見出し 0〜6・箇条書き・番号付き・チェックリスト・引用）は複数行選択に対応し、見出しレベル変更時は既存 `# ` 群を置換、見出し 0 または同一見出し再押下で解除する。リスト種別間の切替時は既存インデントを保持したままリスト接頭辞を置換し、同一種別再押下で解除する（番号付きリストの複数行選択時は `1. `, `2. `, ... と連番付与する）。
    - リンク挿入（`Mod+K`）は選択文字列が `http://` / `https://` URL の場合は `[](選択URL)` としてラベル位置へカーソル配置、通常文字列の場合は `[選択文字列](https://)` として URL 部分を選択状態にする。
    - 数 MB 文書での M14 性能方針を維持するため、装飾・トグル変換は Wasm への全文往復を行わず CodeMirror 6 側の選択範囲トランザクション（Undo 1 ステップ）で完結させ、既存の Markdown 入力補助バーボタンからも同一コマンドを呼び出すよう統一する。
  - **スコープ境界（先送り事項）**: ユーザーによるキーバインドの自由なカスタマイズ（リマップ）設定は本マイルストーンの対象外とし、引き続き [backlog.md](./backlog.md) で管理する（将来の拡張を見据え、ショートカット定義は一元カタログで管理する）。
- **作業項目**:
  - **Phase 1（ショートカット定義カタログ・プラットフォーム判定・プロトコル拡張と Markdown スマート変換基盤）**:
    - `TamaTsuzura.Client.Shortcuts`（新規純粋モジュール、`src/client/tamatsuzura-client.cabal` の `client-core` `exposed-modules` および公開ライブラリ `reexported-modules` 双方へ登録）と `TamaTsuzura.Client.I18n` へ、カテゴリ別の標準ショートカット一覧定義（操作名・Win/Linux 表記・macOS 表記・補足注記）とボタン `title` 付与ヘルパーを集約し、`TamaTsuzura.Client.OfflineSync` / `src/client/web/browser-bridge.js` にプラットフォーム判定（macOS / iPadOS 判定の同期取得）を追加
    - `TamaTsuzura.Client.EditorBridge` の `EditorCommand` / `EditorEvent` を拡張（インライン装飾トグル・見出しレベル 0〜6・リスト種別切替・引用トグル・リンクスマート挿入、プレビュー切替・ショートカット一覧ヘルプ起動イベント、コマンドパレット `Mod+Shift+P` 移行に伴う Haddock・テスト更新および既存 `CmdInsertMarkdownSnippet` との整理・互換方針確定）
    - `src/client/web/` に CodeMirror 6 向け Markdown スマート変換・トグルロジック（純粋関数モジュールとして分離：太字／斜体／取り消し線／コード／傍点のトグルと `***` 入れ子保護、見出し 0〜6 置換・解除、箇条書き／番号付き連番／チェックリストのインデント保持切替・解除、引用トグル、URL 判定付きリンク挿入）を実装し、`scripts/test.sh`（および必要に応じ `src/client/web/package.json`）を更新して `node --test` による JS 単体テストを `scripts/test.sh` / `scripts/check.sh` へ自動統合する
    - JS 単体テスト（`src/client/web/` の Markdown スマート変換・トグル境界ケース）および `src/client/test/Spec.hs`（`Shortcuts` カタログ・OS 表記・`EditorBridge` プロトコル・プラットフォーム判定）で境界ケースを網羅検証
  - **Phase 2（キーボードショートカット統合・補助バー統一・ヘルプモーダル＆ツールチップ UI）**:
    - `src/client/web/editor-entry.js` へ全対象ショートカット（保存・Undo／Redo クロスプラットフォーム統一および非入力欄フォーカス時の安全な連携・置換 `Cmd+Shift+H` 補完・インライン装飾・見出し 0〜6・リスト 3 種・引用・字下げ／字上げ `Tab`/`Shift+Tab`/`Mod+]`/`Mod+[`・ルビ／傍点・プレビュー切替・コマンドパレット `Mod+Shift+P`・ヘルプ `Mod+/`）を画面幅非依存で実装（`event.code` 併用による macOS `Option`＋文字／数字および JIS/US 配列吸収、`Mod+[`/`Mod+]` の `event.key` 判定、非 Shift ショートカットへの `!event.shiftKey` ガード、`defaultKeymap` の `Mod-i` 等に対する `guardKeymap` 制御、IME 変換中・読み取り専用・プレーンテキスト・`ModePreview`・モーダル・パネル表示中の厳密ガード、CodeMirror 1 トランザクション完結）
    - `TamaTsuzura.Client.App` / `TamaTsuzura.Client.View` / `TamaTsuzura.Client.I18n` を更新し、既存 Markdown 入力補助バーのボタン（H1・H2・太字・斜体・箇条書き・タスク・コード・引用・リンク・傍点等）を新スマート変換コマンドへ統一、`TogglePreviewShortcut`（`requiresPendingBodyFlush` 連携による未同期本文フラッシュ付き、広幅 `Edit → Split → Preview → Edit`／狭幅 `Edit ⇄ Preview`）・ショートカット一覧ヘルプモーダル（`Mod+/` およびヘッダ内メニュー `≡` の簡潔ラベル「ショートカット」導線、認証済みなら文書未選択時も開閉可、OS 別 `Ctrl` / `⌘` 表記、`Escape` / 背景クリック / フォーカストラップ対応）、`editorBodyPlaceholder` の OS 別ショートカット表記反映、ならびに主要ツールバー・補助バーボタンの `title` 属性へのショートカット表記付与（既存テスト互換のため `aria-label` および表示テキストは変更しない）を実装
    - `src/client/web/styles.css` へショートカット一覧モーダル（カテゴリ別 2 列／狭幅 1 列レスポンシブ、`<kbd>` キートップ表現、ダークモード・狭幅モバイル対応）のスタイルを追加
    - `src/client/test/Spec.hs` へショートカットイベント遷移・プレーンテキスト／読み取り専用／`ModePreview`／モーダル中ガード・プレビュー切替サイクル・ヘルプモーダル開閉（文書未選択時含む）・OS 別表記およびボタン `title`（`aria-label` 不変含む）・既存補助バーアクション更新の単体テストを追加
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へキーボードショートカット総合 E2E テストを追加（PC 広幅および狭幅モバイル 360×640 の両ビューポートで、保存 `Mod+S`・Undo/Redo・太字／斜体／取り消し線／コード／リンクの適用＆トグル解除・見出し 1〜6 切替＆見出し 0 解除・箇条書き／番号付き／チェックリスト切替＆解除・引用・字下げ／字上げ・ルビ／傍点・プレビュー切替サイクル＆`ModePreview` からの復帰・コマンドパレット `Mod+Shift+P`・ショートカット一覧モーダル `Mod+/` 開閉、ならびにプレーンテキスト文書・読み取り専用文書・タイトル欄フォーカス時の非誤発動を検証）
    - 既存 E2E テスト（コマンドパレット起動や補助バー挙動を含む spec 群）との整合確認・更新、およびローカル Warp サーバに対する Playwright E2E 全件実行でリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`（新規ショートカット検証手順追加および既存 `Ctrl+K` / `Cmd+K` 言及の `Ctrl+Shift+P` / `Cmd+Shift+P` 同期更新）・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`（2-7 のコマンドパレット移行および `Cmd+[`/`Cmd+]`・`Ctrl+Shift+P` 等のブラウザ予約キー制約追記）・`docs/project/features.md`・`docs/project/backlog.md`（L33 の「対応予定」→「実装済み」更新）・`docs/project/history/M30.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: PC 広幅および狭幅画面（物理キーボード利用環境）の双方において、Google ドキュメント標準ベースのキーボードショートカット（保存・Undo／Redo・検索／置換・太字／斜体／取り消し線／コード／リンク・見出し 0〜6・番号付き／箇条書き／チェックリスト・引用・字下げ／字上げ・ルビ／傍点・プレビュー切替・コマンドパレット `Mod+Shift+P`・ショートカット一覧ヘルプ `Mod+/`）が、OS（Windows/Linux・macOS）・キーボード配列差異（JIS `[`/`]`・macOS `Option` 併用含む）や IME 変換中・非編集状態・プレーンテキスト文書を適切に保護しながら動作し、Markdown 装飾のトグル／スマート切替が既存補助バーボタンとも統一され、ショートカット一覧モーダルおよびボタン `title` による発見性と合わせて、`scripts/check.sh` 組み込み済みの自動テスト（Haskell 単体テスト＋JS 単体テスト）および Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M31: PC ブラウザ向けショートカットキーのカスタマイズ対応
- **目的**: 主に PC ブラウザでの執筆効率を高めるため、M30 で整備した標準キーボードショートカット（30 操作）および同梱 Haskell 拡張コマンドに対するキー割り当てを、ユーザーがブラウザ上で自由にカスタマイズ（変更・無効化・個別／一括リセット）できる機能を提供する。**ただし、既存機能の性能（数 MB 文書での打鍵応答・起動時間・Wasm/JS サイズ）や利便性（通常文字入力・IME・ブラウザ標準操作・CodeMirror 6 編集・モバイル UI の簡潔さ）が大きく低下すると判明した場合は本マイルストーンを破棄（中止）する**ことを前提とし、Phase 1 でベースライン実測・客観的な影響評価および Go/No-Go 判定を経てから実装へ進む。
- **前提・制約**:
  - **破棄（Go/No-Go）ゲート基準（Phase 1 完了時にユーザーと合意）**: 以下のいずれかに該当する場合は実装へ進まず、評価結果と理由を文書化したうえで本マイルストーンを破棄（またはスコープ再調整）する。
    1. **性能・サイズ劣化**: 通常打鍵ごとの JS↔Wasm 往復が発生する、数 MB 文書での打鍵応答が目立って低下する、または Phase 1 の実測ベースラインに対して本番最適化 Wasm バイナリ／JS バンドルサイズが合意済み許容増分を大きく超過する。
    2. **編集・入力の安全性劣化**: 単一文字入力・IME 変換中・`<input>`/`<textarea>`・CodeMirror 組み込みキーバインド（`defaultKeymap` / `historyKeymap` / `filteredSearchKeymap` / `indentWithTab` 等）や OS／ブラウザ標準操作と不整合・二重発火・旧キー残留発火を起こし、安全な制御が困難になる。
    3. **UI・モバイル利便性の劣化**: 既存の「ショートカット一覧」モーダルの閲覧性や、スマートフォン狭幅 UI（ヘッダ・ツールバー・表示設定バー等）の省スペース性・操作性を大きく損なう。
  - **カスタマイズ対象・パッケージ境界・キー制約**:
    - 対象は M30 標準ショートカット 30 操作（`TamaTsuzura.Client.Shortcuts.ShortcutId` 全件）および同梱 Haskell 拡張コマンド（有効な拡張コマンドへ任意キーを割り当て可能）とする。`src/client/tamatsuzura-client.cabal` の依存境界に従い、`client-core`（`TamaTsuzura.Client.Shortcuts` 等）は `tamatsuzura-extensions` へ依存させず、`TamaTsuzura.ExtensionApi` の抽象識別子（`ExtensionId` / `CommandId`）および実行時 `extensionCatalog` 駆動で扱う。
    - 単一キーコード（修飾キー＋主キー、例: `Mod+Shift+K` 等）を対象とし、Emacs 風の 2 ストローク連続入力は複雑化・入力遅延回避のため本マイルストーンの対象外（[backlog.md](./backlog.md) 管理）とする。複数キー既定バインドを持つ 7 操作（`ScRedo`・`ScReplace`・`ScFindNext`・`ScFindPrevious`・`ScStrikethrough`・`ScIndentMore`・`ScIndentLess`）を変更／無効化した際のエイリアス扱い、および特殊キー（`Tab` / `Shift+Tab` / `F1`–`F12` 等）の録音許可境界は Phase 1 で仕様確定する。
    - 通常文字入力や基本操作を破壊する修飾なし文字キー・`Enter`・`Backspace`・`Space`・`Escape` 単独・OS 必須操作（`Mod+C`/`V`/`X`/`A` 等）などの危険な割り当ては検証で拒否または安全ガードし、他操作とのキー重複時は明確な警告と解決導線（上書き／キャンセル等）を提供する。
    - `ScShortcutsHelp` 自体が無効化・誤変更されても、ヘッダ内メニュー `≡` →「ショートカット」から必ずモーダルを再オープンして個別／一括リセットできる復帰導線を保証する。
    - 未カスタマイズ状態（既定値）では現行 M30 の挙動・性能・表示を 100% 維持する。
  - **実行性能・アーキテクチャ方針**:
    - 数 MB 文書での M14 性能方針を維持するため、打鍵ごとの Wasm 往復は行わず、確定済みのキーマップを JS 側（`src/client/web/editor-entry.js`）へ同期して事前構築済みディスパッチテーブルで $O(1)$ ルックアップする設計を基本とする（拡張コマンドのカスタムショートカットのみ、キー一致時に既存 `EditorEvent` 経由で Wasm 側の拡張実行処理へ通知する）。
    - CodeMirror 組み込みキーバインド（`defaultKeymap`・`historyKeymap`・`filteredSearchKeymap`・`indentWithTab` 等）との衝突・二重発火・**変更または無効化した旧既定キー（`Mod-z`・`Mod-i`・`Tab`・`Mod-]`/`Mod-[` 等）の残留発火**を防ぐため、`guardKeymap`（および必要に応じ組み込みキーマップフィルタ）を `Compartment` で動的に再構成する。
    - OS 別修飾キー（Win/Linux `Ctrl`・macOS `Cmd`）、JIS/US 配列差異（`[`/`]` の `event.key` 判定等）、macOS `Option` 記号化および `AltGraph` 保護は M30 の方針を継承する。
  - **保存先とスコープ**:
    - 設定の保存先はブラウザローカル（`localStorage` または既存のユーザー別 IndexedDB、アカウント分離要否・起動時同期性を踏まえて Phase 1 で最適方式を確定）とし、サーバ API・SQLite スキーマは変更せず、オフライン状態でも完全に動作させる。
    - 複数端末間でのショートカット設定のサーバ側同期は本マイルストーンの対象外とし、[backlog.md](./backlog.md) で管理する。
  - **UI 方針（PC 主軸・モバイル非圧迫）**:
    - 既存の「ショートカット一覧」モーダル（`Mod+/` およびヘッダ内メニュー `≡`）に、キー録音（押下したキー組み合わせを自動記録）・変更・無効化・個別リセット・すべて既定に戻す操作を統合する。キー録音中は `browser-bridge.js` のモーダル `Escape`（閉鎖）/`Tab`（フォーカストラップ）ハンドラおよび `editor-entry.js` の `ScShortcutsHelp` トグル閉鎖と協調し、録音キャンセル意図の `Escape` でモーダル全体が閉じないよう安全に制御する。
    - スマートフォン狭幅／タッチ環境では従来の閲覧用一覧表示を主軸とし、ヘッダ・ツールバー・表示設定バーへ余分な操作を追加せずモバイル UI を圧迫しない構成とする。
    - カスタマイズ後のキー表記は、ショートカット一覧モーダルに加えてボタン `title` ツールチップ・エディタプレースホルダー・コマンドパレット表示へ一貫して反映する（既存アクセシビリティ／E2E 互換の `aria-label`・表示テキストは変更しない）。対象操作が無効化（キー未割当）された場合は、`formatTitleWithShortcut`（空括弧の抑止）および `formatEditorPlaceholder`（該当案内片の省略等）で自然な文言へ安全にフォールバックする。
- **作業項目**:
  - **Phase 1（ベースライン実測・影響評価・技術設計・Go/No-Go 判定）**:
    - 現行コード（`TamaTsuzura.Client.Shortcuts`・`src/client/web/editor-entry.js`・`src/client/web/browser-bridge.js`・`TamaTsuzura.Client.View`・`TamaTsuzura.Client.App`・`TamaTsuzura.Client.ExtensionRegistry`）の精査と現行ベースライン値（本番最適化 Wasm バイナリ・`editor-bridge.js`・`browser-bridge.js` サイズおよびキー処理負荷）の実測に基づき、以下をまとめた影響評価・設計案を作成する：
      - キー表現モデル（正規化キー仕様、OS 別 `Mod` 抽象化・JIS/US・macOS `Option`・`AltGraph` の扱い、複数キー既定 7 操作の変更／無効化仕様、特殊キー `Tab`/`F1`–`F12` の録音許可境界、禁止キーおよび重複競合の解決ルール）
      - 拡張コマンド向けバインド識別子（`client-core` 非依存境界を維持した `ExtensionId` + `CommandId` 表現、無効化・未存在コマンドへの安全フォールバック、読み取り専用／フォーマット別ガード）
      - 性能・サイズ・互換性評価（JS 側 $O(1)$ ディスパッチ、変更・無効化時の旧既定キー残留を防ぐ動的 `guardKeymap`／組み込みキーマップ `Compartment` 設計、キー録音中の `browser-bridge.js` モーダル `Escape`/`Tab` および `ScShortcutsHelp` 協調制御、数 MB 文書打鍵性能への影響、ベースラインに対する Wasm／JS サイズ許容増分の定量基準）
      - ローカル保存先比較（`localStorage` vs ユーザー別 IndexedDB、アカウント切替・マルチタブ整合、後方互換スキーマ）および既存ショートカット一覧モーダルへの編集 UI 統合案（PC キー録音 UX・無効化時空キー表記フォールバック・`ScShortcutsHelp` 復帰導線・モバイル非圧迫方針）
    - 定量・定性の破棄基準に照らした Go / No-Go 判定案をユーザーへ提示して合意する（破棄決定時は結論と理由を `docs/project/history/M31.md` および `docs/project/backlog.md` へ記録し、`docs/PROJECT.md` の M31 状態を `破棄`＋完了記録リンクへ同期してクローズする）。
  - **Phase 2（カスタムキーマップデータモデル・検証ロジック・永続化・JS ディスパッチ基盤）**:
    - `TamaTsuzura.Client.Shortcuts`（および必要に応じ `TamaTsuzura.Client.OfflineSync`・`TamaTsuzura.Client.EditorBridge`・`TamaTsuzura.Client.I18n`、`client-core` の `tamatsuzura-extensions` 非依存境界を維持）へ、カスタムキー表現型・標準 30 操作＋拡張コマンド統合ターゲット型・禁止キー／重複競合バリデーション・既定値とのオーバーライド合成（複数キー既定操作の置換／無効化／個別・一括リセット）・後方互換 JSON シリアライズ／デシリアライズ・ボタン `title` およびプレースホルダーの動的キー表記解決（無効化時の安全フォールバック含む）を実装
    - `src/client/web/browser-bridge.js`（ローカル永続化・フォールバック、およびキー録音中のモーダル `Escape`/`Tab` 協調制御）および `src/client/web/editor-entry.js`（JS 側純粋キー正規化モジュール・$O(1)$ ディスパッチテーブル・旧既定キー残留を防ぐ動的 `guardKeymap`／組み込みキーマップ `Compartment`・キー録音中の通常ショートカットおよび `ScShortcutsHelp` 抑止・拡張コマンド起動イベント通知）を実装し、既定／カスタム双方で M30 の全ガード（IME・ネイティブ入力欄・読み取り専用・プレーンテキスト・`ModePreview`・モーダル・サイドパネル・非表示エディタ）を維持
    - `scripts/test.sh` および `src/client/web/package.json` を `src/client/web/*.test.mjs` 一括実行へ更新して統合し、`src/client/test/Spec.hs` および `src/client/web/*.test.mjs` で、キー正規化・禁止キー拒否・重複検出・JIS/US・macOS `Option`・複数キー既定操作の変更/無効化・旧キー非発火・リセット・空キー表記フォールバック・拡張コマンドバインド・旧データ互換を網羅検証
  - **Phase 3（ショートカット一覧モーダルへの編集 UI 統合・拡張連携・表示反映）**:
    - `TamaTsuzura.Client.App`・`TamaTsuzura.Client.View`・`TamaTsuzura.Client.I18n`・`src/client/web/styles.css` を更新し、既存のショートカット一覧モーダル（`Mod+/`・ヘッダメニュー `≡`）へ PC 向けの編集 UI（キー録音入力と `Escape` 録音キャンセル、重複時の警告・上書き／キャンセル確認、無効化、個別リセット、全リセット、同梱拡張コマンドセクション、変更済み表示等）を統合（狭幅モバイル・タッチ環境では既存閲覧性を維持し UI を圧迫しないこと）
    - カスタム割り当てをボタン `title`・エディタプレースホルダー・コマンドパレットのキー表記へ即時反映（無効化時の空キーフォールバック含む）し、拡張コマンドへのカスタムショートカット実行（無効拡張・読み取り専用・フォーマット不一致ガードおよび未同期本文フラッシュ連携）および `ScShortcutsHelp` 無効化時のヘッダメニュー復帰導線を接続
    - `src/client/test/Spec.hs` へ UI 状態遷移（キー録音・キャンセル・重複確認・上書き・無効化・個別／全リセット・拡張コマンド実行・動的 `title`/プレースホルダー反映・モバイル表示整合）の単体テストを追加
  - **Phase 4（性能／サイズ再計測・Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - 本番最適化済み Wasm バイナリサイズ・JS バンドルサイズ・数 MB 文書相当での打鍵応答への影響を再計測し、Phase 1 で合意した実測ベースライン・定量基準から大きく劣化していないことを最終確認（重大な劣化が確認された場合は修正または破棄判断をユーザーへ報告）
    - `e2e/` へカスタムショートカット総合 E2E テストを追加（PC 広幅での標準ショートカット変更・旧キー非発火＆新キー発火・CodeMirror 組み込み重複キーの変更/無効化・重複警告＆上書き・キー録音中 `Escape` キャンセル・無効化・拡張コマンドへのキー割り当て＆実行・個別／一括リセット・リロード永続化・ボタン `title` 反映・`ScShortcutsHelp` 変更/無効化後のメニュー復帰確認、および狭幅モバイル 360×640 での非圧迫・既存機能無劣化の検証）
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 `01`〜`10` 含む）を実行しリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M31.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: Phase 1 のベースライン実測・影響評価に基づき Go 判定が得られた場合、PC ブラウザ（および物理キーボード環境）で既存のショートカット一覧モーダルから M30 標準ショートカット 30 操作および同梱 Haskell 拡張コマンドのキー割り当てを変更・無効化・個別／一括リセットしてローカル永続化でき、重複検出・禁止キー保護・旧既定キー残留を防ぐ動的 `guardKeymap`・録音中モーダル協調制御・IME／非編集状態ガード・ツールチップ／プレースホルダー（無効化フォールバック含む）／コマンドパレット表記連動・ヘッダメニューからの復帰導線が一貫して動作し、かつ既存機能の性能・Wasm/JS サイズ・モバイル UI 利便性を大きく損なわないことが、自動テスト（Haskell 単体テスト＋JS 単体テスト＋Playwright E2E）および `docs/MANUAL_TESTS.md` で検証できること（なお、Phase 1 の評価または実装検証で既存機能の性能・利便性が大きく低下すると判明し破棄に合意した場合は、その評価結果と破棄理由を `docs/project/history/M31.md`・`docs/project/backlog.md` へ記録し、`docs/PROJECT.md` の状態を `破棄` へ同期してクローズすること）。

---

## M32: サーバ・デプロイ・ビルド系セキュリティ強化
- **目的**: 現行のサーバ（CGI / Warp）・共通検証・Apache デプロイ資材・管理 CLI・Docker ビルドパイプラインに対するセキュリティ監査で検出されたリスク（IPv6 `/64` によるレート制限回避、正常認証連打による Argon2id DoS と並行ロック解除レース、クォータ未設定によるディスク／メモリ枯渇、JSON AST メモリ増幅、プロキシヘッダ信頼境界、HTTP→HTTPS リダイレクトおよびヘッダ重複、Warp 静的配信の防御境界、管理 CLI の平文パスワード引数、ビルドサプライチェーン）を網羅的に解消し、公開セルフホスト運用に耐えるサーバ側セキュリティ基盤を完成させる。
- **前提・制約**:
  - **対象外（既知事項）**: ブラウザからの新規ユーザー登録に招待制・承認制等の制限がない点は既知の未定課題として本マイルストーンの対象外とする（クローズド運用向け `TAMATSUZURA_ALLOW_REGISTRATION=false` は実装済み、招待制は引き続き [backlog.md](./backlog.md) で管理）。
  - **CGI 完全互換・ステートレス維持**: すべてのレート制限・クォータ・セッション上限は既存の SQLite ベース設計（インメモリ状態非依存・`BEGIN IMMEDIATE`）を維持し、共有ホスティング CGI と Warp スタンドアロンの双方で同一の防御挙動を保証する。
  - **後方互換と安全な既定値**: 新規環境変数（クォータ上限、信頼プロキシ許可リスト、明示的公開オリジン、IPv6 レート制限プレフィックス長等）は未指定でも安全に動作する既定値を設け、`TAMATSUZURA_TRUST_PROXY_HEADERS=true` かつ `TAMATSUZURA_TRUSTED_PROXIES` 未指定時の扱い（互換性維持時の警告または明示フェイルクローズ方針）と既存 `deploy.conf` からの移行手順を `docs/DEPLOY.md`・`deploy_assets/README.md` に明記する。
- **作業項目**:
  - **Phase 1（認証レート制限・IPv6/並行 DoS 防御・セッション上限・所有者ヘッダ基盤）**:
    - `TamaTsuzura.Server.Auth.Middleware`・`TamaTsuzura.Server.Storage.Auth`・`TamaTsuzura.Server.App` を更新し、レート制限キー生成時の IPv6 `/64` サブネットバケッティング（設定可能プレフィックス長、既定 `/64`）を導入。あわせて `parseValidatedIp` で `normalizeIpv6` 失敗時の不正文字列（`":::::::"` 等）を厳格拒否し、IPv4 先頭ゼロ表記を正規化／拒否する。さらに分散・IPv6 クレデンシャルスタッフィング緩和のため、単発ロックアウト DoS を避けた高閾値・段階バックオフの IP 非依存ユーザー別レート制限を追加する
    - `/api/auth/login` および `/api/auth/password` に対して、成功時にリセットされない独立の Argon2id 実行スロットリング（IP／ユーザー単位）を追加し、有効アカウントによる連続並列 Argon2id DoS を遮断する。あわせてユーザーあたりアクティブセッション数上限（例: 既定 30 件、超過時は `last_accessed_at` 最古を追い出し）を導入する
    - `releaseRateLimitSuccessAt` の並行ロック解除レースを修正し、`failure_count - 1` が閾値未満へ戻った場合のみ `locked_until` を解除するとともに、減衰窓超過時の古い失敗カウンタが共有 NAT 環境で永続化しないようリセット条件を整備する
    - 管理 CLI およびアカウント操作との整合を保つため、`unlockIpRateLimits`（IPv6 プレフィックス正規化または CIDR 対応＋Argon2id IP スロットリングキー削除）・`deleteUserRateLimitsInTx`（IP 非依存ユーザーキー＋Argon2id ユーザースロットリングキー削除）・`AdminMain.hs`・`deploy_assets/templates/admin-wrapper.sh.in`（設定可能 IPv6 プレフィックス長の参照連携）を同期更新する
    - M33 のクライアント多層防御およびオフライン期限整合と連携するため、認証済み API レスポンスへ認証済みユーザー ID を示す応答ヘッダ（例: `X-TamaTsuzura-User-Id`）を付与し、必要に応じ `AuthSessionResponse` へ任意の後方互換フィールド（`session_expires_at` 等）を追加する（`docs/api/openapi.yaml` 同期）
    - `src/server/test/` へ IPv6 `/64` バケッティング・不正 IPv6 拒否・正常認証連打スロットリング・セッション数上限追い出し・並行ロック解除レース防止・`unlockIpRateLimits` / `deleteUserRateLimitsInTx` 新キー解除・認証済みユーザー ID ヘッダの単体／統合テストを追加
  - **Phase 2（ユーザー別クォータ・JSON AST メモリ防御・信頼プロキシ許可リスト）**:
    - `TamaTsuzura.Server.Storage`・`TamaTsuzura.Server.Storage.Revision`・`TamaTsuzura.Server.Config` へ、設定可能なユーザー別クォータ（総文書数・文書あたりリビジョン数・総ストレージバイト数、既定値は日常執筆を妨げない十分値かつ `SQLITE_FULL` 防止）を導入し、超過時は構造化エラー（既存 `ErrPayloadTooLarge` (HTTP 413) 再利用、または新 `ApiErrorCode` 追加時は `TamaTsuzura.Common.Api`・クライアント `isPermanentSyncError` / `I18n`・`openapi.yaml` を同期）を返す。また本文サイズを超過する巨大差分の連続蓄積・巻き戻しによる OOM を防ぐため、差分サイズ閾値超過時のチェックポイント強制および巻き戻し読み込み総量ガードを実装する
    - `TamaTsuzura.Server.App`・`TamaTsuzura.Server.Api`・`TamaTsuzura.Common.Document` を更新し、JSON デコード前の軽量スキャナでネスト深度上限（例: 最大 16 階層）を強制して AST メモリ増幅を遮断する。あわせて小ペイロード専用エンドポイント（`/api/documents/:id/revisions/:rev/restore` 等）へ 16 KiB ボディ上限を適用し、`FromJSON TagSet` を `Aeson.withArray` で要素数事前検証（`maxTagsPerDocument` 超過を要素デコード前に拒否）へ改める
    - `TamaTsuzura.Server.Config`・`TamaTsuzura.Server.Auth.Middleware`・`TamaTsuzura.Server.App` へ信頼プロキシ IP/CIDR 許可リスト（`TAMATSUZURA_TRUSTED_PROXIES`、`Wai.remoteHost` 一致時のみ `X-Forwarded-*` を信頼し、`X-Forwarded-For` を右から左へ信頼プロキシ分だけストリップして実クライアント IP を解決、`TRUST_PROXY_HEADERS=true` かつ `TRUSTED_PROXIES` 未指定時は後方互換またはフェイルクローズ方針を明確化）および明示的公開オリジン設定（`TAMATSUZURA_PUBLIC_ORIGIN`、`Origin`/`Referer` 検証の正本として利用）を導入する。あわせて CGI 環境の `REMOTE_ADDR`（IPv4/IPv6）が `Wai.remoteHost` へ正しく反映されることを確認・必要に応じ `CgiConfig` / `cgiRequestMiddleware` で補完する
    - `src/common/test/Spec.hs`・`src/server/test/` へクォータ上限・巨大差分チェックポイント／巻き戻し防御・JSON ネスト超過拒否・`TagSet` 大量要素早期拒否・信頼プロキシ許可リスト／多段ホップ／`PUBLIC_ORIGIN`・CGI `REMOTE_ADDR`（IPv4/IPv6）検証のテストを追加
  - **Phase 3（デプロイ・HTTP ヘッダ・Warp 静的配信・Admin CLI・Docker ビルド堅牢化）**:
    - `deploy_assets/templates/htaccess.in`・`deploy_assets/templates/api.cgi.in`・`deploy_assets/setup.sh`・`deploy_assets/deploy.conf.example`・`scripts/run-server.sh` を更新し、以下を実装・配線する：
      - Phase 1〜2 で新設した環境変数（`TAMATSUZURA_PUBLIC_ORIGIN`・`TAMATSUZURA_TRUSTED_PROXIES`・クォータ系・IPv6 プレフィックス長等）の `deploy.conf.example`・`setup.sh`・`api.cgi.in`・`run-server.sh` への配線
      - `USE_HTTPS=true` 時の一般的な HTTP→HTTPS リダイレクト（直接 TLS 時は `%{HTTPS} !=on`、`TRUST_PROXY_HEADERS=true` 時は `%{HTTPS} !=on` かつ `%{HTTP:X-Forwarded-Proto} !^https$ [NC]` 等の AND 条件でリダイレクトループを防止）
      - 外部からの `api.cgi` 直接リクエスト遮断（内部 `/api/*` の `[PT]` リライトを壊さないよう `%{THE_REQUEST}` または `%{ENV:REDIRECT_STATUS} ^$` 条件で外部直アクセスのみ 403 拒否）およびサブディレクトリ配置時の推奨 `COOKIE_PATH` ガイド整備
    - `TamaTsuzura.Server.Auth.Middleware`・`TamaTsuzura.Server.App`・`deploy_assets/templates/htaccess.in` を更新し、`/api/*` 応答へ厳格 CSP（`default-src 'none'; frame-ancestors 'none'`）を適用、Web アプリ側 CSP へ `frame-src 'none'; script-src-attr 'none'` を追加、`Permissions-Policy`（`camera=(), microphone=(), geolocation=(), payment=()` 等）をサーバ・`.htaccess` 双方へ追加する。あわせて `.htaccess` 側で `api.cgi` と静的アセットのセキュリティヘッダ／CSP 責務を分離し、Apache CGI 環境での 2xx ヘッダ重複および CSP 衝突を解消する
    - `TamaTsuzura.Server.Static` の `isSafeSegment` / パス解決を更新し、ドットファイル（`.` 始まりセグメント）および機密拡張子（`.cgi`, `.sqlite`, `.sqlite3`, `.db`, `-wal`/`-shm`/`-journal`, `.bak`, `.swp`）の配信を防御的に拒否する
    - `TamaTsuzura.Server.Admin`・`src/server/app/AdminMain.hs` から平文 `--password <pw>` CLI 引数を廃止し、既存の `--password-stdin`（パイプ＋非エコー TTY 入力対応）へ統一する。あわせて `scripts/test-live-e2e.sh` の Docker 実行時シークレット受け渡し（`TT_TEST_PASSWORD` および認証ヘッダを含み得る `TT_EXTRA_HEADERS`）を `argv` 非露出形式（`-e TT_TEST_PASSWORD` / `-e TT_EXTRA_HEADERS`）へ改善する
    - `TamaTsuzura.Server.Storage` の DB 親ディレクトリ自動作成時に `0700`（`setOwnerOnlyDirMode`）を適用し、`deploy_assets/setup.sh` の `api.cgi`・`.htaccess` 生成を `0700` 一時ディレクトリ経由の原子的配置へ改めて `PUBLIC_DIR` 内への `.new` 一時露出を解消、`scripts/package-deploy.sh` で `deploy.conf` 同梱時のアーカイブ権限を `0600` に制限する
    - `docker/Dockerfile` のベースイメージダイジェスト固定・`ghc-wasm-meta` コミット SHA 固定・ダウンロード成果物（`stack` / `hlint` 等）の SHA-256 検証・`pnpm` バージョン固定・非 `root` 実行方針を整備し、`docker/docker-compose.yml` のボリュームマウント先／UID・GID 整合を合わせつつ、ポート公開を既定で `127.0.0.1` 限定（`DOCKER_BIND_HOST` で変更可）へ改める
  - **Phase 4（統合検証・ドキュメント同期・完了アーカイブ）**:
    - `scripts/check.sh`（build / test / lint）およびローカル Warp サーバに対する Playwright E2E 全件・CGI 統合テストでリグレッションなしを確認
    - `docs/api/openapi.yaml`・`docs/DEPLOY.md`・`deploy_assets/README.md`・`docs/DEV.md`・`docs/LIVE_TESTS.md`・`docs/MANUAL_TESTS.md`・`docs/project/backlog.md`・`docs/project/history/M32.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: IPv6 `/64` バケッティング・不正 IPv6 拒否・正常認証 Argon2id スロットリング・セッション上限・並行ロック解除レース解消・管理 CLI レート制限解除整合・ユーザー別クォータ・JSON ネスト／`TagSet` 事前拒否・信頼プロキシ許可リスト／`PUBLIC_ORIGIN`・`.htaccess` HTTP→HTTPS リダイレクトおよび `api.cgi` 外部直アクセス遮断・厳格 API CSP／`Permissions-Policy`／ヘッダ重複解消・Warp `Static.hs` ドットファイル／機密拡張子遮断・`tamatsuzura-admin` の平文 `--password` 廃止・権限／ステージング改善・Docker ビルドサプライチェーン／非 `root`／`127.0.0.1` 公開限定がすべて実装され、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` および `docs/api/openapi.yaml` で一貫して検証できること。

---

## M33: クライアント・PWA・IndexedDB セキュリティ強化
- **目的**: クライアント（Miso/Wasm・JSFFI・IndexedDB・Service Worker・共通テキスト処理・拡張）のセキュリティ監査で検出されたリスク（マルチタブでのログアウト／アカウント切替時の別ユーザー IndexedDB キャッシュ汚染、明示的ログアウト・全セッション失効後の平文データ残留、オフライン認証キャッシュの無期限保持とオフライン時ログアウト不可、IndexedDB 主要 4 ストアの非複合主キーと一部 `ownerId` 検証漏れ、Service Worker による `Cache-Control: no-store` 無視および `/api.cgi/*` キャッシュ・スコープ接頭辞衝突、`stripInlineMarkdownForSlug` の $O(N^2)$ フリーズ DoS）を解消し、共有端末・マルチタブ・オフライン環境を含むクライアント側データ分離と PWA キャッシュ境界を堅牢化する。
- **前提・制約**:
  - **依存関係**: M32 完了後に着手する（M32 で導入する `.htaccess` の外部 `api.cgi` 直接アクセス遮断および認証済み API のユーザー ID 応答ヘッダ・任意セッション期限情報と連携し、サーバ・クライアント双方の多層防御を完結させる）。
  - **既存データ互換・無損失マイグレーション**: IndexedDB スキーマを `DB_VERSION = 6` へ段階移行する際は、既存の `drafts`・`cached_docs`・`pending_saves`・`sync_conflicts` レコードを `["ownerId", "docId"]` 複合主キーへ無損失移行する（破損・`ownerId` 欠損レコードは安全に隔離／破棄）。
  - **スコープ境界**: ログイン中セッションの IndexedDB 静止時暗号化（パスフレーズ／WebAuthn PRF 等を要する機能）は本マイルストーンの対象外とし、引き続き [backlog.md](./backlog.md) で管理する。
- **作業項目**:
  - **Phase 1（IndexedDB 複合主キー化・ログアウト時全量消去・オフライン認証期限とローカルログアウト）**:
    - `src/client/web/browser-bridge.js`・`TamaTsuzura.Client.OfflineSync`・`TamaTsuzura.Client.DraftStorage` を更新し、IndexedDB スキーマを `DB_VERSION = 6` へ段階移行して `drafts`・`cached_docs`・`pending_saves`・`sync_conflicts` の主キーを `["ownerId", "docId"]` 複合キーへ統一する（既存レコードの無損失マイグレーション付き）。`DraftStorage.deleteStoredDraft`・`OfflineStore` の全操作（`getCachedDocument`・`deleteCachedDocument`・`deletePendingSave`・`deleteSyncConflict` 等）および `browser-bridge.js`（`readExistingDraftBody`・`flushPending`・`deleteDraft`・`deleteStoreRecord` 等）へ `ownerId` 引数・一致検証を必須化し、JS 側の保留デバウンスマップ（`pendingTimers`・`pendingRecords`・`docWriteGen`・カーソル位置タイマー）も `(ownerId, docId)` キー化する。あわせて `TamaTsuzura.Client.App` の `OfflineBulkExportDocLoaded` における `cd.ownerId == uid` 照合漏れを修正する
    - `src/client/web/browser-bridge.js` および `TamaTsuzura.Client.OfflineSync` へユーザー単位の全ローカルデータ消去メソッド（`clearUserOfflineData(ownerId)`：該当 `ownerId` の JS 側保留デバウンスタイマー取消を先行させたうえで、`cached_docs`・`drafts`・`pending_saves`・`sync_conflicts`・`doc_cursor_positions`・`user_ext_prefs` の該当レコードおよび `rec.user?.id === ownerId` 一致時限定の `auth_profile` を削除）およびキャッシュ専用消去（`clearUserCachedDocs(ownerId)`）を追加する
    - `TamaTsuzura.Client.App` の `LoggedOut`・`AllSessionsRevoked` で `clearUserOfflineData` を確実に実行（ログアウト直前の `flushSelectedCursorPosition` を抑止）し、401 セッション失効（`handleSessionExpired`）時も再取得可能な `cached_docs` を即時消去する
    - `CachedAuthProfile.cachedAt`（および M32 でサーバから返却される場合は `session_expires_at` との最小値 `min(session_expires_at, cachedAt + maxOfflineTtl)`、未取得の既存レコードは既定 7 日上限へフォールバック）による最大オフライン有効期限の検証を導入し、期限切れ時は自動復元を拒否して `auth_profile` および `cached_docs` を破棄する。あわせてオフライン中（`NetworkOffline` / `AuthOfflineCached`）でもユーザーが明示的に「ローカルセッションとオフラインキャッシュを消去してログアウト」できる導線（未同期変更がある場合の警告確認およびリモート失効はオンライン復帰／別端末で行う旨の案内付き）を UI・状態遷移へ追加する
    - `src/client/test/Spec.hs` および JS 単体テストへ、複合キー分離・ログアウト／全セッション失効後の保留タイマー取消と全ストア消去・`auth_profile` 所有者一致削除・401 失効時のキャッシュ消去・`OfflineBulkExportDocLoaded` 所有者検証・オフライン認証期限切れ拒否・オフラインローカルログアウト遷移のテストを追加
  - **Phase 2（マルチタブ認証同期・応答所有者検証・Service Worker 厳格化・Slug $O(N)$ 化）**:
    - `TamaTsuzura.Client.OfflineSync`・`TamaTsuzura.Client.App`・`src/client/web/browser-bridge.js` を更新し、`TabSyncEvent` へ `TabAuthStateChanged !(Maybe UserId)` を追加、`LoggedOut`・`AllSessionsRevoked`・`AuthSubmitted`・`handleSessionExpired` で他タブへ即時ブロードキャストする。現在の `currentUserId` と不一致の通知を受信したタブは即座にメモリ内ワークスペースとエディタ（`CmdResetEditor`）をリセットし、別ユーザー応答の描画・IndexedDB 書き込みを防ぐ
    - 多層防御として、`TamaTsuzura.Client.Ffi`・`TamaTsuzura.Client.Api`・`TamaTsuzura.Client.App` で M32 の認証済みユーザー ID 応答ヘッダ（`X-TamaTsuzura-User-Id`）を応答から抽出・照合し、`currentUserId` と不一致の応答を検知した場合は直ちにセッション不一致としてワークスペースをリセット（IndexedDB へ一切書き込まない）するとともに、`visibilitychange`（タブ復帰時）の軽量認証整合チェックを導入する
    - `src/client/web/sw.js` を堅牢化し、ランタイム `cache.put` を `APP_SHELL_ASSETS` 由来の正規パス集合ホワイトリスト（任意クエリ文字列の無制限蓄積を防止）のみに厳格制限、`isApiPathname` で `${base}api.cgi` / `${base}api.cgi/` を除外、`isCacheableShellResponse` で `Cache-Control` に `no-store` / `private` を含む応答および `Set-Cookie` 付き応答を必ず拒否する。あわせて `deploy_assets/setup.sh`・`deploy_assets/templates/htaccess.in`・`src/client/web/index.js` のサブディレクトリ配置時 SW スコープを既定で末尾スラッシュ付き（`${PUBLIC_URL_PATH}/`）へ移行し、`index.js` で M18〜M31 由来の旧末尾スラッシュなしスコープ（`${PUBLIC_URL_PATH}`）SW 登録を明示的に `unregister()` する逆方向マイグレーションを実装する（同一オリジンの接頭辞衝突防止を M18 のオフライン末尾 `/` なし誘導より優先するトレードオフとし、オンライン時は `.htaccess` 301 を継続維持する旨を `docs/DEPLOY.md` / `deploy_assets/README.md` へ明記）
    - `TamaTsuzura.Common.Text` の `stripInlineMarkdownForSlug` へ `Client/Markdown.hs` と同様の EOF 失敗メモ化（`failedTicks`・`failedDelims`・`unmatchedOpens`）を導入して $O(N)$ 線形時間保証し、`TamaTsuzura.Extensions.MarkdownFormatter` の `formatTocEntry` で見出し文字列中の `[` / `]` をエスケープする
    - `src/common/test/Spec.hs`・`src/extensions/test/Spec.hs`・`src/client/test/Spec.hs`・`src/client/web/*.test.mjs` へ、マルチタブ認証同期・応答所有者ヘッダ不一致リセット・SW ホワイトリスト／`no-store`／`api.cgi` 拒否・旧末尾スラッシュなし SW スコープ解除マイグレーション・長大不正見出しでの線形時間スラグ生成および TOC エスケープのテストを追加
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へクライアント／PWA セキュリティ総合 E2E テストを追加（マルチタブで User A ログアウト→User B ログイン時に別タブが即時リセットされ User B の文書が User A 側 IndexedDB へ漏洩しないこと、ログアウト・全セッション失効後に保留タイマーの再書き戻しを含め IndexedDB 全ストアから平文データが消去されること、複合キーによる別ユーザー同 ID 分離、オフライン認証期限超過の復元拒否とオフラインローカルログアウト、Service Worker が `Cache-Control: no-store` や非 App Shell パス・`/api.cgi/*` を Cache Storage へ保存しないこと）
    - ローカル Warp サーバに対する Playwright E2E 全件を実行しリグレッションなしを確認
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/DEPLOY.md`・`deploy_assets/README.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M33.md`・`docs/PROJECT.md` を同期更新
- **完了条件**: 共有ブラウザのマルチタブ環境でログアウト・アカウント切替を行っても別ユーザーの文書が他タブ表示や IndexedDB へ混入せず、明示的ログアウト・全セッション失効後（およびオフラインローカルログアウト時）に保留デバウンスタイマーの取消を含め該当ユーザーの平文文書・ドラフト・メタデータが IndexedDB 全ストアから完全に消去され、IndexedDB 主要 4 ストアが `["ownerId", "docId"]` 複合主キーへ無損失移行され、オフライン認証キャッシュの期限検証・Service Worker の App Shell ホワイトリスト＆`no-store`/`api.cgi` 拒否＆スコープ衝突解消（旧登録解除含む）・`stripInlineMarkdownForSlug` 線形時間化が、`scripts/check.sh`（Haskell＋JS 単体テスト）・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M34: 文書一覧の文書を開くボタンのリンク化検討と対応
- **目的**: 文書一覧（通常一覧およびゴミ箱一覧）に並んだ各文書を開くボタン（現行 `<button class="tt-doc-select-btn">`）について、M25 で整備した文書一意 URL（`<base>/documents/<docId>`）を指すリンク（`<a href="...">` 等）へ移行・対応できないかを検討し、ブラウザ標準の「リンク先を新しいタブで開く」（右クリックメニュー・中クリック・`Ctrl+Click` / `Cmd+Click`・スマートフォン長押し等）で対象文書を別タブで開きたいユースケースに対応する。**ただし、現在の通常のユースケース（単一タブでの SPA 高速切替・未保存変更保護・キーボード操作・スマートフォンでのタップ／スクロール／PWA 挙動・一覧の視認性等）の使い勝手が劣化すると判明した場合は本マイルストーンを破棄（中止）する**ことを前提とし、Phase 1 で技術検証・UX 影響評価・方式比較および Go/No-Go 判定を経てから実装へ進む。
- **前提・制約**:
  - **破棄（Go/No-Go）ゲート基準（Phase 1 完了時にユーザーと合意）**: 現行ボタン自体の `<a>` 化（案 A）を第一候補としつつ、使い勝手劣化が見込まれる場合は行内への独立した別タブ用リンク配置（案 B）や破棄も含めて比較検討する。以下のいずれかに該当し妥当な回避策がない場合は実装へ進まず、評価結果と理由を `docs/project/history/M34.md`（および必要に応じ `docs/project/backlog.md`）へ記録したうえで、`docs/PROJECT.md` の M34 状態を `破棄` へ同期してクローズする。
    1. **通常クリック・SPA 遷移の劣化**: 通常左クリック時にページフルリロードが発生する、未保存変更確認モーダル（`RequestOpenDocument`）が機能しない、あるいは Miso のイベントモデル／JS 側イベント制御で修飾キー（`Ctrl` / `Cmd` / `Shift` / `Alt`）や中クリック・右クリックの分岐を安全に制御できない。
    2. **モバイル・PWA 使い勝手の劣化**: スマートフォン（Android Chrome / iOS Safari / PWA スタンドアロン）で、一覧スクロール・タップ応答・長押し挙動（意図しないリンクプレビューやコンテキストメニュー誤爆、ドラッグ選択誤発火、PWA ウィンドウ外遷移等）が現行ボタンより明確に悪化する。
    3. **見た目・アクセシビリティ・既存機能の劣化**: 一覧カードのレイアウト・余白・フォーカス表示・テキスト選択／ドラッグ挙動・キーボード操作（`Tab` / `Enter` 等）・ゴミ箱クイック操作（復元／完全削除）や既存テスト互換が大きく損なわれる（補助リンク案を検討する場合は一覧の情報密度・省スペース性・誤タップ増加も評価対象に含める）。
  - **対象範囲と URL 解決**:
    - 対象一覧は通常一覧（アクティブ文書）およびゴミ箱一覧（`viewDocumentRow`）の双方とする。
    - 生成する URL は M25 の `TamaTsuzura.Client.Routing.formatAppRoute` と同一の `AppBasePath` 基準（ルート配置時は `/documents/<docId>`、サブディレクトリ配置時は `<PUBLIC_URL_PATH>/documents/<docId>`）を用いる（サーバ API・SQLite スキーマ・`.htaccess` は既存 M25 基盤を前提とし原則変更しない）。
    - オフライン新規作成の未同期文書（`local-*` ID）はサーバ上に存在しないため、別タブで開いた場合の挙動（オフライン／IndexedDB 参照でのディープリンク可否、あるいは `local-*` のみボタン維持／リンク無効化とするか）を Phase 1 で実コードに基づき検証して仕様を確定する。
    - 複数タブで同一文書または別文書を開いた際の編集競合・同期・認証整合は、既存の M15 / M33 マルチタブ機構（`BroadcastChannel`・同期ロック・409 競合解決・認証同期）との整合性を確認する。
- **作業項目**:
  - **Phase 1（技術検証・UX 影響評価・方式比較・Go/No-Go 判定）**:
    - 現行実装（`TamaTsuzura.Client.View.viewDocumentRow`・`TamaTsuzura.Client.Routing`・`TamaTsuzura.Client.App`・`src/client/web/browser-bridge.js`・`src/client/web/styles.css`・Miso イベント API）を精査し、以下を評価・設計案として取りまとめる：
      - **方式比較**: 案 A（`.tt-doc-select-btn` 自体の `<a href="...">` 化＋通常左クリック時のみ `preventDefault()` で `RequestOpenDocument` を発火し修飾キー／中クリック／右クリック／長押しはブラウザ標準へ委譲）を第一候補として、Miso（Wasm）でのクリック修飾キー判定・`preventDefault()` の実装方式（Miso イベントデコーダ vs 薄い JS 補助、およびネイティブ単体テストへの影響）を検証。使い勝手劣化リスクが大きい場合の代替案（案 B: 現行ボタン維持＋行内独立リンク追加、`target="_blank"` / `rel="noopener"` 採否とモバイル PWA 挙動含む）および破棄案と比較する
      - **通常ユースケース影響評価**: 通常クリックの SPA 遷移速度・未保存変更確認モーダル・`AppBasePath` の `View` 層への受け渡し・HTML 仕様整合（`<a>` 内の要素構成、ゴミ箱クイックアクションボタンとの分離）・CSS リセット（`text-decoration`・`:visited` 色・フォーカスリング・ドラッグ／テキスト選択抑止）・キーボード操作（`<button>` の `Space` と `<a>` の `Enter` 差異）・モバイル／iOS Safari／PWA スタンドアロンでのタップ・スクロール・長押し挙動
      - **境界ケース検証**: ゴミ箱一覧文書の別タブオープン挙動、オフライン未同期 `local-*` 文書の扱い（オンライン／オフライン両状態）、オフライン起動時の別タブディープリンク、サブディレクトリ配置（`<PUBLIC_URL_PATH>/documents/<docId>`）、同一文書の複数タブ同時オープン時のマルチタブ整合、および既存 E2E テスト（`.tt-doc-select-btn` ロケータ等）への影響
    - 破棄ゲート基準に照らした Go / No-Go 判定案（採用方式・仕様含む）をユーザーへ提示して合意する（破棄決定時は評価結果と理由を `docs/project/history/M34.md` および必要に応じ `docs/project/backlog.md` へ記録し、`docs/PROJECT.md` の M34 状態を `破棄`＋完了記録リンクへ同期してクローズする）。
  - **Phase 2（確定方式に基づく文書一覧リンク化実装と単体テスト）**:
    - Phase 1 で Go 判定・合意された方式に基づき、`TamaTsuzura.Client.View`・`TamaTsuzura.Client.App`（`AppBasePath` 参照・クリックアクション連携）・必要に応じ `src/client/web/browser-bridge.js`・`src/client/web/styles.css`・`TamaTsuzura.Client.I18n` を更新する
    - 通常左クリック時の SPA 遷移（未保存確認モーダル・履歴更新・URL 同期・カーソル復元を含む既存動作の完全維持）と、修飾キー付きクリック（`Ctrl` / `Cmd` / `Shift`）・中クリック・右クリック「新しいタブで開く」・モバイル長押しによる別タブオープン（ルート配置・サブディレクトリ配置双方で正しい `href`、かつ修飾キー／中クリック時に元タブ側で `RequestOpenDocument` が二重発火せず選択文書・未保存編集状態が維持されること）を実装する
    - Phase 1 で確定したゴミ箱一覧および `local-*` 未同期文書の扱いを実装し、見た目・フォーカス・モバイルタッチターゲット（標準／コンパクト両密度）・ダークモード・HTML/アクセシビリティ整合を維持する
    - `src/client/test/Spec.hs`（および JS 補助を導入した場合は `src/client/web/*.test.mjs`）へ、ルート／サブディレクトリ配置での `href` 生成・通常一覧／ゴミ箱一覧／`local-*` 境界・クリックイベント分岐・ビュー出力の単体テストを追加する
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ文書一覧リンク化の E2E テストを追加（通常クリックでの SPA 遷移・ページ非リロード・未保存変更確認モーダル維持、`href` 属性検証、`Ctrl`/`Cmd` クリックまたは新タブ遷移での対象文書オープン・元タブ側の非遷移／未保存状態維持・別ユーザー非漏洩、ゴミ箱文書および `local-*` 境界、狭幅モバイル 360×640 でのタップ・レイアウト非破綻）
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 `01`〜`12` 含む）を実行し、既存ロケータ・動作のリグレッションなしを確認する
    - `docs/MANUAL_TESTS.md`（PC の右クリック／中クリック／修飾キー＋クリック、モバイル／PWA での通常タップ・スクロール・長押し「新しいタブで開く」およびサブディレクトリ配置の実機確認手順を追加）・`docs/LIVE_TESTS.md`・必要に応じ `docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/history/M34.md`・`docs/PROJECT.md` を同期更新する
- **完了条件**: Phase 1 の技術検証・UX 影響評価に基づき Go 判定が得られた場合、文書一覧（通常一覧およびゴミ箱一覧、`local-*` は Phase 1 確定仕様に従う）の各文書を開く導線が M25 の文書一意 URL（ルート配置およびサブディレクトリ配置の双方）を指すリンクとして機能し、ブラウザ標準の「新しいタブで開く」（右クリック・中クリック・`Ctrl`/`Cmd` クリック・モバイル長押し等）で対象文書を別タブで開けるとともに、通常クリックでの SPA 遷移・未保存確認・見た目・モバイル操作性・既存機能が劣化していないことが、`scripts/check.sh`（Haskell＋JS 単体テスト）・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること（なお、Phase 1 の評価または実装検証で通常ユースケースの使い勝手が劣化すると判明し破棄に合意した場合は、その評価結果と破棄理由を `docs/project/history/M34.md` および必要に応じ `docs/project/backlog.md` へ記録し、`docs/PROJECT.md` の状態を `破棄` へ同期してクローズすること）。

---

## M35: 整理パネルのフォルダ・タグ入力向け独自候補 UI 対応
- **目的**: エディタの「整理」パネル内フォルダ・タグ入力欄が HTML 標準 `<datalist>` に依存しているため、スマートフォンブラウザ（iOS Safari / Android Chrome / Firefox for Android 等）で既存フォルダ・タグの選択肢が表示されない（または視認・選択しづらい）問題を解消する。`<datalist>` 依存を撤去してアプリ独自のインライン候補チップ UI へ刷新し、PC・スマートフォン双方で既存フォルダ・タグのワンタップ選択／解除・部分一致絞り込み・2 個目以降のタグ補完・新規自由入力を一貫して快適に行えるようにする。
- **前提・制約**:
  - **API・DB 非変更**: 既存の `availableFolders` / `availableTags`（サーバ API およびオフラインキャッシュ由来）をそのまま利用し、サーバ API・SQLite スキーマは変更しない。
  - **自由入力・既存整理機能の完全維持**: 新規フォルダパスおよびカンマ区切り（`,` / `、` / `，`）による新規タグ自由入力、未保存ドラフトの軽量メタ退避（`syncLocalDraftMetaForCurrentState`）、dirty 判定、保存・競合解決、ゴミ箱閲覧等の読み取り専用ガードを損なわない。
  - **インライン候補 UI 採用と HTML/A11y 整合**: `.tt-metadata-panel` のスクロール領域内でのクリップ、iOS Safari ソフトキーボード展開時の位置ズレ、および `blur` 閉鎖レースを原理的に避けるため、フローティングポップオーバーではなく入力欄直下のインライン候補チップ群（`display: flex; flex-wrap: wrap` + 候補リスト自体の最大高さと縦スクロール）を採用する。また `<label>` 内に複数インタラクティブ要素を含めないよう `<div class="tt-field">` + `<label for=...>` + `<input id=...>` 構成とし、候補チップは `<button type="button" aria-pressed=...>` でキーボード操作（`Tab` / `Enter` / `Space`）とスクリーンリーダーに対応する。
  - **絞り込み・選択挙動**:
    - **フォルダ**: 入力欄が空、または正規化後に既存フォルダと完全一致している場合は全既存フォルダを表示（現在選択中を `aria-pressed="true"` でハイライトし、再タップでルート未設定へ解除）。途中入力中（不一致の非空文字列）は `toCaseFold` 部分一致で絞り込み、タップで入力欄へ設定する。
    - **タグ**: カンマ区切り末尾トークンが空、または既存タグと完全一致している場合は全既存タグを表示（設定済みタグを `aria-pressed="true"` でハイライトし、未設定はタップで追加・設定済みは再タップで解除）。末尾トークンが既存タグと不一致の非空文字列（入力途中）のときは、`toCaseFold` 部分一致する未選択既存タグへ絞り込み、タップで末尾の入力途中トークンを確定タグへ置換する。
    - **非表示条件**: 読み取り専用状態、または表示すべき候補が 0 件の場合は候補チップ領域を描画しない。
- **作業項目**:
  - **Phase 1（マイルストーン計画起票・仕様整理）**:
    - `docs/project/milestones.md` および `docs/PROJECT.md` へ M35 の目的・仕様・Phase 分割・完了条件を追記し、着手可能な状態へ同期する。
  - **Phase 2（整理パネル独自候補 UI 実装と単体テスト）**:
    - `TamaTsuzura.Client.App` へフォルダ／タグ候補の純粋ロジック（`FolderSuggestionItem` / `TagSuggestionItem` 計算、フォルダ選択・解除適用、タグ追加・解除・末尾トークン補完適用）および `ClientAction`（`SelectDraftFolderSuggestion` / `ToggleDraftTagSuggestion`、読み取り専用ガード・dirty 同期・軽量ドラフト退避付き）を実装する。
    - `TamaTsuzura.Client.View` の `viewMetadataPanel` から `<datalist>` / `list` 属性を撤去し、`<div class="tt-field">` + `<label for=...>` + `<input id=...>` と独自インライン候補チップ UI（`aria-pressed`・`role="group"`・`aria-label`、既存 `.tt-metadata-panel` / `select.tt-select` セレクタ互換維持）へ刷新する。
    - `TamaTsuzura.Client.I18n` へ候補グループのアクセシビリティラベルを追加し、`src/client/web/styles.css` へ候補チップ・アクティブ状態・スクロール上限・狭幅モバイル／ソフトキーボード展開時／コンパクトモード／ダークモード対応スタイルを追加する。
    - `src/client/test/Spec.hs` へフォルダ／タグ候補絞り込み・選択／解除・2 個目以降のタグ補完・全角区切り・重複除去・読み取り専用ガード・`viewClient` の `<datalist>` 撤去および候補チップ出力の単体テストを追加する。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/tests/14-metadata-suggestions.spec.mjs` を追加し、PC 広幅および狭幅モバイル（360×640）の双方で、既存フォルダ／タグ候補の表示（`<datalist>` 不在）、ワンタップ選択・再タップ解除、部分一致絞り込み、2 個目以降のタグ補完・連続複数選択、新規フォルダ／新規タグの自由入力＆保存永続化、ゴミ箱読み取り専用文書での候補非表示、狭幅横溢れゼロを検証する。
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 `01`〜`13` 含む）を実行し、リグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（独自候補 UI の実機検証手順追加および既存タグ補完記述の同期）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M35.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: エディタの「整理」パネルから `<datalist>` 依存が完全に撤去され、PC ブラウザおよびスマートフォン狭幅ブラウザの双方で、既存フォルダ・タグの候補チップが確実に表示・絞り込み・ワンタップ選択／解除・2 個目以降のタグ補完でき、新規フォルダ・新規タグの自由入力、ドラフト保護、読み取り専用ガード、狭幅／コンパクト／ダークモードの視認性が維持されていることが、`scripts/check.sh`（Haskell 単体テスト＋JS 単体テスト＋HLint）・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M36: 正常系メッセージのフローティング・トースト化と通知分類の整理
- **目的**: 文書保存をはじめとする正常系メッセージ（`statusNotice`）が画面上部バナー（`.tt-banner-notice`）としてレイアウトを押し出し編集領域を狭め、かつ「閉じる」ボタンをクリックするまで消えない UX 上の課題を解消する。すべての `statusNotice` をレイアウト非影響のフローティング・トーストへ移行し、通常の正常系完了通知は数秒で自動消去される軽快なフィードバック（文書保存時は既存の「保存済み」ステータス表示との併用・視覚連動を含む）とする一方、見落とすと困る注意喚起・次アクション案内系の通知は自動消去しないスティッキートーストとして分類整理することで、画面の広さ・操作性と確実な情報伝達を両立する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント UI・状態遷移・CSS・JS ブリッジ（およびテスト・ドキュメント）のみで完結し、サーバ API および SQLite スキーマは変更しない。
  - **非正常系・常設バナーの維持**: エラーバナー（`lastError` / `.tt-banner-error`）、オフラインキャッシュ表示中バナー（`offlineCacheBanner` / `.tt-banner-info`）、同期競合バナー（`syncConflicts` / `.tt-conflict-banner`）、孤立ドラフトバナー（`orphanedDrafts` / `.tt-banner-warn`）は引き続き画面上部通知領域（`.tt-notifications`）のバナーとして維持する。
  - **通知の 2 分類（自動消去トースト vs スティッキートースト）**:
    - **自動消去トースト（既定約 3〜4 秒で自動消去）**: 文書保存（`noticeSaved`）、ゴミ箱移動・復元・完全削除・未同期ローカル文書削除、リビジョン復元、拡張機能適用、ドラフト復元・破棄、エクスポート・インポート、一括操作の正常完了／キャンセル、同期完了、オフラインキャッシュ閲覧・オフライン保存／作成・再認証、競合救出・破棄、マージ保存完了、認証・アカウント設定の完了通知など、通常の正常系完了メッセージ。
    - **スティッキートースト（自動消去せず手動クローズまで維持）**: 別タブでの更新／削除（`noticeOtherTabUpdated` / `noticeOtherTabDeleted`）、マージ中のサーバ更新による再マージ案内（`noticeMergeReloaded`）、保存後のインポート再試行案内（`noticeSavedRetryImport`）、オフラインキャッシュ認証での起動案内（`noticeOfflineAuthRestored`）、オフラインローカルログアウト後のリモート失効案内（`noticeOfflineLocalLoggedOut`）、一括操作の一部失敗を含む通知（`noticeBulkFailCountPrefix` 付き）など、ユーザーの確認や次の操作を要する注意喚起系メッセージ。
    - 新規通知が発生した場合は既存トーストを上書き・タイマーリセットし、世代トークン等により古いタイマーの発火で新しい通知を誤消去しないこと。またマージモーダル表示中も含めフローティング層で一貫表示し、モーダル内の重複バナー描画は撤去する。
  - **レイアウト非影響・配置・干渉回避**:
    - `position: fixed` のフローティングコンテナ（例: `z-index: 60`、モーダル `z-index: 50` より前面かつ SW 更新バナー `z-index: 1200` より背面）に配置し、トーストの表示・消失によってヘッダ・ツールバー・エディタ・一覧のレイアウトシフト（高さ・位置変動）が一切発生しないこと。
    - トーストコンテナ自体は `pointer-events: none` としトースト本体のみ `pointer-events: auto` とすることで、背後の編集領域やボタン操作を阻害しない。
    - PC 広幅・狭幅モバイル（`<900px`）・ボトム操作バー・キーボード統合バー・ソフトキーボード展開時（`data-keyboard-open="true"`）および `env(safe-area-inset-*)` を考慮し、操作バーやソフトキーボードと重ならない位置へ自動調整する。
  - **操作性・アクセシビリティ・保存ステータス連携**:
    - 自動消去トーストはホバー中（`mouseenter` / `mouseleave`）およびキーボードフォーカス中（`focusin` / `focusout`）に自動消去タイマーを一時停止し、離脱時に再開する。
    - トースト本体のタップ／クリック、軽量な `×` クローズボタン（適切な `aria-label` 付き）、および `Escape` キーで即時クローズできること（`Escape` はショートカット録音・モーダル・検索パネル・メニュー等の既存優先度より後順位とし、既存ショートカット／モーダル操作を阻害しない）。
    - `role="status"` / `aria-live="polite"`・スティッキー識別スタイル・`prefers-reduced-motion: reduce` 時のアニメーション抑止によりアクセシビリティを確保し、文書保存時は既存の「保存済み」ステータス表示（`.tt-state-saved`）と併用（必要に応じレイアウト幅を変えない保存完了時のさりげない視覚フィードバック連動を含む）する。
- **作業項目**:
  - **Phase 1（マイルストーン計画起票・仕様整理）**:
    - `docs/project/milestones.md` および `docs/PROJECT.md` へ M36 の目的・通知分類・配置/操作仕様・Phase 分割・完了条件を追記し、着手可能な状態へ同期する。
  - **Phase 2（フローティング・トースト実装・通知分類移行と単体テスト）**:
    - `TamaTsuzura.Client.App` の `statusNotice` を通知種別（自動消去 vs スティッキー）および世代トークンを持つ構造へ拡張し、全通知発火箇所を分類整理する。あわせて自動消去タイマー起動／一時停止／再開／取消および世代一致検証付き自動消去アクションを実装する。
    - `TamaTsuzura.Client.Ffi`・`src/client/app/Main.hs`・`src/client/web/browser-bridge.js` へ自動消去タイマー管理（上書き・手動クローズ時の確実な取消、ホバー／フォーカス時の一時停止と再開）および既存優先度を尊重した `Escape` トーストクローズ連携を実装する。
    - `TamaTsuzura.Client.View`・`TamaTsuzura.Client.I18n`・`src/client/web/styles.css` を更新し、`viewNoticeBanner`（通常画面およびマージモーダル内）をレイアウト非影響のフローティング・トースト UI（`.tt-toast-region` / `.tt-toast` / `.tt-toast-sticky`・タップ／軽量 `×` ボタンでの即時クローズ・狭幅モバイル／ボトム操作バー／ソフトキーボード展開時／コンパクトモード／ダークモード／`prefers-reduced-motion` 対応、必要に応じた「保存済み」ステータス表示のさりげない保存完了強調）へ刷新する。
    - `src/client/test/Spec.hs` および `src/client/web/*.test.mjs` へ、自動消去／スティッキー分類、世代トークンによる旧タイマー無視・上書きリセット、自動消去・一時停止・再開・手動クローズ、ビュー出力（`.tt-notifications` 内に正常系バナーが残らないこと、スティッキー／自動消去のクラス・ARIA 属性）、`Escape` 優先順位の単体テストを追加・更新する。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - 既存 E2E テスト（`.tt-banner-notice` 参照箇所）を新しいトースト UI へ同期更新するとともに、`e2e/tests/15-toast-notifications.spec.mjs` を追加し、文書保存時および各種正常系操作でフローティング・トーストが表示されエディタ領域の位置・高さが変化しないこと、自動消去トーストが数秒後に自動消失すること、ホバーで自動消去が一時停止すること、タップ／`×` ボタン／`Escape` で即時クローズできること、注意喚起系がスティッキートーストとして自動消去されず手動で閉じられること、狭幅モバイル（360×640）およびボトム操作バー併用時に操作バーと重ならないことを検証する。
    - ローカル Warp サーバに対する Playwright E2E 全件（既存 `01`〜`14` 含む）を実行し、リグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（トースト表示・レイアウト非変動・自動消去・ホバー停止・即時クローズ・スティッキー通知・モバイル／ソフトキーボード干渉回避の実機確認手順追加および既存バナー記述の同期）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M36.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: すべての `statusNotice` が画面レイアウトを押し出さないフローティング・トーストへ移行され、文書保存を含む通常の正常系通知は既存の「保存済み」ステータス表示と併用しつつ約 3〜4 秒で自動消去（ホバー／フォーカス中は一時停止、タップ／`×` ボタン／`Escape` で即時クローズ可能）され、注意喚起・操作案内系の通知は自動消去しないスティッキートーストとして確実に視認・手動クローズでき、エラー・競合・孤立ドラフト・オフライン表示バナーや既存 `Escape` 優先順位・モバイルボトム操作バー／ソフトキーボード操作と干渉しないことが、`scripts/check.sh`（Haskell 単体テスト＋JS 単体テスト＋HLint）・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M37: サブディレクトリ配置での Service Worker 更新デッドロック解消と無ノイズ自動移行
- **目的**: サブディレクトリ配置（例: `PUBLIC_URL_PATH="/editor"`）で M18〜M32 以前の末尾スラッシュなし Service Worker スコープ（`scope: "/editor"`）が登録済みの既存ブラウザ（特にスマートフォン）に対し、M33 以降をデプロイした際に `Service-Worker-Allowed: /editor/` への縮小によって SW の更新チェックが `SecurityError` で失敗し続け、更新バナーが出ず旧 Cache-First アセットから永遠に脱出できなくなる更新デッドロックを解消する。あわせて、旧裸パススコープから末尾スラッシュ付きスコープ（`/editor/`）へ自動移行する瞬間の不要な重複バナー表示を抑止し、M33 の同一オリジン隣接パス非干渉（`/editor2/` 等へ介入しない）を維持したまま安全・無ノイズに自動移行できるようにする。
- **前提・制約**:
  - **API・DB・Haskell 業務ロジック非変更**: デプロイインストーラ（`deploy_assets/setup.sh`, `deploy_assets/deploy.conf.example`）、クライアント Service Worker 登録・移行ロジック（`src/client/web/index.js`）、テストおよびドキュメントで完結させる。
  - **デプロイ設定の安全な既定値と厳格化オプション**:
    - `deploy_assets/setup.sh` に `SW_ALLOW_LEGACY_BARE_SCOPE`（boolean、既定 `true`）を導入する。
    - サブディレクトリ配置（`PUBLIC_URL_PATH` が非空）で `SW_ALLOW_LEGACY_BARE_SCOPE=true` のときは `.htaccess` の `Service-Worker-Allowed` を `${PUBLIC_URL_PATH}`（末尾スラッシュなし）として旧端末からの `sw.js` 更新取得を許可し、新 `index.js` 到達後に自動で末尾スラッシュ付きスコープ（`${PUBLIC_URL_PATH}/`）へ移行・旧登録を `unregister()` する。
    - 新規構築環境または全端末移行完了後に HTTP ヘッダ単位でも末尾スラッシュ付きへ厳格化したい運用者向けに、`SW_ALLOW_LEGACY_BARE_SCOPE=false` で `Service-Worker-Allowed: ${PUBLIC_URL_PATH}/` を出力できるようにする。
    - ルート配置（`PUBLIC_URL_PATH=""`）では従来どおり常に `Service-Worker-Allowed: /` とする。
  - **セキュリティ境界の維持**:
    - 新規アクセス端末は常に `index.js` により末尾スラッシュ付きスコープ（`${PUBLIC_URL_PATH}/`）のみで登録される。
    - 移行途中の一時期間（旧裸パススコープ上で M33+ `sw.js` が動作する間）も、`sw.js` 側の `getScopeBasePath()` が末尾 `/` へ正規化して `!url.pathname.startsWith(scopeBase)` を即透過するため、同一オリジン隣接パス（例: `/editor2/`, `/editor-admin/`）への誤インターセプトは一切発生しない。
  - **無ノイズ自動移行**:
    - 旧裸パス登録（`/editor`）から末尾スラッシュ付き登録（`/editor/`）への初回移行時（`!hadActiveTrailingReg && hadLegacyBareReg`）は、同一バージョンのスコープ切替に伴う初回 `installing` / `clients.claim()` (`controllerchange`) で偽の更新バナーや「別タブで新しいバージョンへ更新されました」案内バナーを出さずに裏で移行・旧登録解除を完了させ、移行完了後の真正リリースでは通常どおり更新バナーおよび他タブ再読み込み案内が発火すること。
- **作業項目**:
  - **Phase 1（マイルストーン計画起票）**:
    - `docs/project/milestones.md` および `docs/PROJECT.md` へ M37 の目的・前提・Phase 分割・完了条件を追記し、着手可能な状態へ同期する。
  - **Phase 2（デプロイ設定・SW 無ノイズ自動移行実装と単体テスト）**:
    - `deploy_assets/setup.sh`・`deploy_assets/deploy.conf.example` へ `SW_ALLOW_LEGACY_BARE_SCOPE`（既定 `true`・boolean バリデーション・Deployment plan 出力・`.htaccess` テンプレート展開）を実装する。
    - `src/client/web/index.js` の Service Worker 登録・移行処理を整理し、旧裸パススコープからの初回移行検知、初回移行時の偽更新バナー／偽 `controllerchange` バナー抑止、および `updatefound` 経路を含む確実な旧登録 `unregister()` を実装する。
    - `src/client/web/sw.test.mjs` へ、旧裸パススコープ上での `sw.js` 隣接パス非干渉検証、無ノイズ初回スコープ移行＆移行後の通常更新バナー発火検証、および `deploy_assets/setup.sh` 実実行による `.htaccess` 生成検証（サブディレクトリ既定 `true` / `false` / ルート配置 / 不正値拒否）を追加する。
    - `scripts/check.sh`（ネイティブ＋Wasm 再ビルド・全テスト・HLint）および `deliverable-review` を通過させる。
  - **Phase 3（実ブラウザ移行検証・ドキュメント同期・完了アーカイブ）**:
    - Playwright を用いた実ブラウザ検証（サブディレクトリ配置における旧裸パス SW → 更新バナー → 新 `index.js` による `/editor/` 無ノイズ自動移行＆旧登録解除、および既存 Playwright E2E スイートのリグレッション確認）を実施する。
    - `deploy_assets/README.md`・`docs/DEPLOY.md`・`docs/MANUAL_TESTS.md`（MT-26 / MT-48 同期）・`docs/project/history/M37.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: サブディレクトリ配置において M18〜M32 の旧裸パス SW（`/editor`）が残るブラウザでも `SecurityError` による更新デッドロックを起こさず、更新バナー経由で最新版へ自動更新された直後に無ノイズで末尾スラッシュ付きスコープ（`/editor/`）へ移行・旧登録が自動 `unregister()` されること、移行中・移行後ともに隣接パス（`/editor2/` 等）へ介入しないこと、および任意で `SW_ALLOW_LEGACY_BARE_SCOPE=false` による厳格ヘッダ運用へ切り替えられることが、`scripts/check.sh`・実ブラウザ検証・ドキュメントで一貫して確認できること。

---

## M38: デプロイバージョン・更新日時・Service Worker 稼働状態の確認機能
- **目的**: M37 で解消したような Service Worker キャッシュ滞留やクライアント／サーバ間の更新ずれが将来再発した際に、ブラウザ上から「現在動作中のクライアント」と「接続先サーバ」のバージョン・更新日時・Service Worker 稼働状態を一目で確認・切り分けできるようにする。日常執筆の導線を圧迫しないようヘッダ「表示」設定パネル（モバイルは「メニュー」→「表示」）末尾の深い導線に「バージョン情報」モーダルを配置し、未ログイン・ログイン後・オフラインのいずれの状態でもクライアント側情報と Service Worker 状態の確認および手動更新チェックができ、ログイン済みオンライン時は認証済み API 経由で取得したサーバ側情報との突合も行えるようにする。
- **前提・制約**:
  - **セキュリティ境界（未認証への情報露出防止）**: サーバ側のバージョン／デプロイ情報（コミットハッシュ・最終コミット日時・ビルド日時・デプロイ日時）は未認証の `GET /api/health` には含めず、**認証済み専用エンドポイント（`GET /api/system/version`、セッション認証必須、`Cache-Control: no-store`・`X-TamaTsuzura-User-Id` 付き）** からのみ返却する（M32 の情報露出最小化方針を維持）。未ログイン時およびオフライン時はサーバ側取得を行わず、クライアント側情報と Service Worker 状態のみを表示する。
  - **ビルド・デプロイメタデータの自動埋め込み（外部依存ゼロ・キャッシュ非破壊）**:
    - **クライアント側**: `scripts/build-wasm.sh` で Git 短縮コミットハッシュ（未コミット変更時は `-dirty` 付与、Git 不在時は `unknown`）・最終コミット日時（ISO 8601）・クライアントビルド日時（UTC ISO 8601）・`sw.js` の `CACHE_VERSION`（12 桁アセットコンテンツハッシュ）を自動取得し、`dist/web/index.html` の `<meta>` タグ群へ埋め込む。
    - **サーバ／デプロイ側**: Haskell バイナリのコンパイル時埋め込み（Template Haskell や外部パッケージ追加・ビルドキャッシュ無効化）を避け、`scripts/package-deploy.sh` がバンドル内にビルドメタデータ（コミットハッシュ・最終コミット日時・ビルド日時）を自動同梱し、`deploy_assets/setup.sh` 実行時にデプロイ日時（UTC ISO 8601）を生成して `index.html` のデプロイ日時 `<meta>` および `api.cgi` の環境変数（`TAMATSUZURA_BUILD_COMMIT`, `TAMATSUZURA_BUILD_COMMIT_DATE`, `TAMATSUZURA_BUILD_BUILT_AT`, `TAMATSUZURA_DEPLOYED_AT`）へ反映する。ローカル Warp 開発時（環境変数未設定時）は安全に未設定（`Nothing`）として扱う。あわせて同一ビルド再デプロイ時にも `sw.js` のキャッシュと `index.html` のデプロイ日時が乖離しないようキャッシュ世代整合を担保する。
  - **UI 配置・表示項目・操作性**:
    - ヘッダ「表示」設定パネル（`viewDisplaySettingsBar`）末尾に「バージョン情報」ボタンを配置し、クリックで専用モーダルを開く（通常ヘッダ・エディタツールバーへはボタンを増やさない）。
    - モーダルは「クライアント（動作中）」「サーバ（接続先）」「Service Worker / 更新状態」の 3 セクションで構成し、コミットハッシュ・最終コミット日時・ビルド日時・デプロイ日時（ローカルタイムゾーン整形表示）・SW キャッシュ世代・SW 登録スコープ・コントローラ状態・待機更新有無・キャッシュ名一覧を表示する。
    - クライアントとサーバ双方にバージョン情報（コミットハッシュまたはデプロイ日時）が存在し不一致の場合は視覚的な注意表示を出し、キャッシュ滞留や片側未更新を即座に判別できるようにする。
    - モーダル内に手動で `registration.update()` を実行する「更新を確認」ボタンを配置し、新バージョン検出時は既存の SW 更新バナーと連動して適用でき、更新がない場合やオフライン／SW 非対応時はその旨を明示する。
    - 既存モーダル規約（`role="dialog"`, `aria-modal="true"`, 背景クリック・`Escape` クローズ、全 UI 文言の `I18n` 分離、ダークモード、コンパクトモード、狭幅モバイル 360×640 対応）を遵守する。
- **作業項目**:
  - **Phase 1（マイルストーン計画起票・要件整理）**:
    - `docs/project/milestones.md` および `docs/PROJECT.md` へ M38 の目的・前提・Phase 分割・完了条件を追記し、着手可能な状態へ同期する。
  - **Phase 2（共通型・認証済みバージョン API・ビルド／デプロイメタデータ注入と単体テスト）**:
    - `TamaTsuzura.Common.Api` へ `SystemVersionInfo` DTO（`commit` / `commitDate` / `builtAt` / `deployedAt`）および JSON 変換を追加する。
    - `TamaTsuzura.Server.Config`・`TamaTsuzura.Server.Api`・`TamaTsuzura.Server.App` へビルド／デプロイ環境変数読み込みと認証済みエンドポイント `GET /api/system/version` を実装し、`docs/api/openapi.yaml` を同期更新する。
    - `scripts/build-wasm.sh`・`src/client/web/index.html`・`src/client/web/sw.js`・`scripts/package-deploy.sh`・`deploy_assets/setup.sh`・`deploy_assets/templates/api.cgi.in` を更新し、クライアント `<meta>` タグおよびサーバ `api.cgi` 環境変数へのメタデータ自動埋め込みと `sw.js` キャッシュ世代整合（`--dry-run` 出力含む）を実装する。
    - `src/common/test/Spec.hs`・`src/server/test/Spec.hs`・`src/client/web/sw.test.mjs` へ DTO・認証必須（401）／応答ヘッダ／環境変数反映・`setup.sh` メタデータ展開の単体テストを追加する。
  - **Phase 3（クライアント「バージョン情報」モーダル・SW 状態表示／手動更新確認実装と単体テスト）**:
    - `src/client/web/browser-bridge.js`・`src/client/web/index.js`・`TamaTsuzura.Client.Ffi` へ、`<meta>` タグからのクライアントバージョン情報取得、Service Worker 稼働状態（登録スコープ・コントローラ・待機更新・キャッシュ一覧）取得、および手動 `registration.update()` 実行ブリッジを実装する。
    - `TamaTsuzura.Client.Api`・`TamaTsuzura.Client.App`・`TamaTsuzura.Client.View`・`TamaTsuzura.Client.I18n`・`src/client/web/styles.css` を更新し、「表示」設定パネル末尾の導線と「バージョン情報」モーダル（クライアント／サーバ情報・不一致警告・SW 状態・手動「更新を確認」・再取得・ローカル日時整形・未ログイン／オフライン対応・`Escape` クローズ・ダークモード／狭幅対応）を実装する。
    - `src/client/test/Spec.hs` および `src/client/web/*.test.mjs` へバージョン情報取得・クライアント／サーバ不一致検知・未ログイン／オフライン状態遷移・SW 状態取得／手動更新確認・ビュー出力の単体テストを追加する。
  - **Phase 4（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へバージョン情報モーダルの E2E テストを追加し、未ログイン／ログイン後双方から「表示」パネル経由で開けること、クライアント情報および SW 状態表示、ログイン済みオンライン時の `GET /api/system/version` 取得と未認証 401 保護、不一致警告・手動「更新を確認」動作、狭幅モバイル（360×640）でのレイアウト非破綻を検証する。
    - ローカル Warp サーバに対する Playwright E2E 全件および関連 API 検証を実行しリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/DEPLOY.md`・`deploy_assets/README.md`・`docs/project/features.md`・`docs/project/history/M38.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: ビルドおよびデプロイ時にコミットハッシュ・最終コミット日時・ビルド日時・SW キャッシュ世代・デプロイ日時が自動埋め込みされ、ヘッダ「表示」設定パネル末尾から開く「バージョン情報」モーダルで未ログイン・オフライン状態を含めクライアント側情報と Service Worker 稼働状態の確認および手動「更新を確認」ができ、ログイン済みオンライン時は認証済み `GET /api/system/version` から取得したサーバ側情報およびクライアントとの一致／不一致状態を確認でき、未認証での `GET /api/system/version` は 401 で拒否されることが、`scripts/check.sh`（Haskell＋JS 単体テスト＋HLint）・Playwright E2E・OpenAPI 仕様・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M39: 文書一覧画面（サイドバー）のコンパクト表示対応と検索／フィルタ折りたたみ
- **目的**: M26・M27 でエディタ画面の上下メニューをコンパクト化した一方で先送りしていた文書一覧画面（`.tt-sidebar`）について、幅 360×640 / 320×568 程度の小型スマートフォンでタブ・検索欄・フォルダ／タグ／ソート選択・一覧ヘッダ・ゴミ箱一括操作バーが画面の半分以上を占有し、一覧カードが 1〜2 件しか見えない（かつ検索入力時のソフトキーボード展開で結果欄がほぼ 0px になる）課題を解消する（[backlog.md](./backlog.md) の M26 先送り課題を取り込み）。
- **前提・制約**:
  - **API・DB 非変更**: クライアント UI・状態・CSS（およびテスト・ドキュメント）のみで完結し、サーバ API・SQLite スキーマは変更しない。
  - **M26/M27 の 3 段階レイアウト密度ルールとの完全整合**: 既存の `:root[data-layout-density]`（`auto` は `<= 600px` のみ狭幅コンパクト、`compact` は全幅で圧縮かつ `< 900px` で狭幅最適化、`standard` は 44px タッチターゲットと従来余白を完全維持）をそのまま連動させる。新規に `styles.css` の `@media (max-width: 899px)` および `@media (pointer: coarse)` より後方へ規則を配置し、実機タッチ環境でも確実に反映させる。
  - **検索・フィルタ領域の折りたたみと視認性**:
    - 狭幅コンパクト時に詳細フィルタ・ソート群（フォルダ・タグ・ソート・クリア）の折りたたみ／展開を切り替えられるトグルを設け、セッション内状態として `isNarrowCompactActive` に連動する既定値（狭幅コンパクト時は検索入力行＋軽量フィルタトグルのみ表示して詳細フィルタを折りたたみ、標準モードおよび PC 広幅では従来どおり展開。一時的な閲覧操作のため `localStorage` への永続化は行わない）とし、任意のタイミングで 1 タップ展開／折りたたみできるようにする。あわせて適用中フィルタ件数／状態の可視インジケータを備え、フォルダ・タグ・ソート等の条件が適用中であることが折りたたみ時も見落とされないこと。
    - 文書一覧画面で検索入力にフォーカスしてソフトキーボードが展開した際（`:root[data-keyboard-open="true"] .tt-pane-list`）、ヘッダや不要な上部クロームを一時退避して検索結果一覧の表示領域を確保する。
  - **一覧カード・ゴミ箱操作・ページネーションの圧縮**:
    - ステータス切替タブ（`.tt-segmented`）、一覧ヘッダ（`.tt-list-header`・一括エクスポート）、ゴミ箱一括操作バー（`.tt-trash-bulk-bar`）、各文書行（`.tt-doc-item`・`.tt-doc-select-btn`・`.tt-doc-meta`・`.tt-tag-chips`・`.tt-doc-row-actions`）、ページネーション（`.tt-list-pagination`）の余白・フォント・ボタン高さをコンパクト密度に連動して圧縮する。
    - M34 で導入した文書一覧行リンク（`<a href="...">` の通常 SPA 遷移および別タブオープン）と M28 先送り課題（一覧画面の片手下部配置・利き手切替）とは責務を分離し、M34 挙動を損なわず M28 課題は引き続きバックログに残す。
- **作業項目**:
  - **Phase 1（文書一覧のフィルタ折りたたみ状態・ビュー・コンパクト CSS 実装と単体テスト）**:
    - `TamaTsuzura.Client.App`・`TamaTsuzura.Client.View`・`TamaTsuzura.Client.I18n` を更新し、一覧フィルタ折りたたみトグル（適用中フィルタ件数／状態の可視バッジ・`aria-expanded` / `aria-controls`・全密度モードでの安全な操作性）を実装する。
    - `src/client/web/styles.css` へ `.tt-sidebar` 一式（タブ・フィルタ・ヘッダ・ゴミ箱一括バー・文書行カード・ゴミ箱行アクション・ページネーション・`data-keyboard-open="true"` 時の `.tt-pane-list` 退避・`<= 359px` 極小幅セーフガード）の 3 段階コンパクト CSS を追加する。
    - `src/client/test/Spec.hs` へフィルタ開閉状態遷移・適用中条件数算出・ビュー出力（`aria-expanded`・インジケータ・M34 リンク維持）の単体テストを追加する。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ文書一覧コンパクト表示の E2E テスト（`hasTouch: true` / `isMobile: true`、360×640・320×568・1280×800 での占有高さ削減・標準切替時 44px 維持・フィルタ折りたたみ／展開と適用中インジケータ・ゴミ箱一覧圧縮・M34 リンク互換・横溢れゼロ）を追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M39.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 360×640 および 320×568 のタッチ有効モバイル環境で、コンパクト表示時（`auto` 既定および `compact`）に文書一覧上部クロームの占有高さが標準モード比で大幅に削減され、フィルタ折りたたみ／展開・適用中条件の可視化・ゴミ箱一覧・検索フォーカス時の結果領域確保が横溢れなく動作し、標準モードおよび PC 広幅では従来レイアウトと 44px タッチターゲットが維持されることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M40: ヘッダメニュー・表示設定バー・通知バナー・認証画面等のコンパクト表示対応
- **目的**: エディタ本体および文書一覧以外の周辺メニュー・設定バー・通知バナー・補助画面（表示設定バーの M38 ボタン未対応箇所、ヘッダ／ツールバーのオーバーフローメニュー、エラー／オフライン／競合／孤立ドラフト／ゴミ箱閲覧専用／ドラフト復元／Service Worker 更新バナー、フローティングトースト、ログイン／新規登録画面、起動／エラー画面、プレビュー余白・省略バー）を一貫してコンパクトレイアウト密度に対応させ、320〜360px の小型画面での高さ圧迫・不揃い・横溢れを解消する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント CSS（および必要最小限の `View.hs` / `index.js` クラス整理・テスト・ドキュメント）のみで完結する。
  - **M26/M27 の 3 段階レイアウト密度ルール準拠**: `standard` 時は 44px タッチターゲットと従来スタイルを維持し、`compact`（全幅＋`< 900px`）および `auto`（`<= 600px`）で一貫して圧縮する。
  - **対象要素と個別課題の解消**:
    - **表示設定バー（`.tt-display-settings-bar`）**: M38 で追加された `.tt-version-trigger-btn` がコンパクト時も 44px のまま残っていた不整合を解消し（`styles.css` 末尾の M38 `@media (max-width: 520px)` より後方／高詳細度で適用）、グループ間余白・行高・ラベルサイズを整えて 320〜360px での縦占有高さを圧縮する。
    - **オーバーフローメニュー（`.tt-overflow-panel`）とオフライン時 `.tt-user-pill`**: ヘッダメニュー・エディタツールバーメニューのパネル内パディング・項目間隔・ボタン高さ・オフライン時 `.tt-user-pill`（PC 広幅 `compact` 時の `.tt-header .tt-user-pill` 含む）をコンパクト化し、8 項目あるツールバーメニューも小型画面内に収まりやすくする（画面高さ超過時の内部縦スクロール安全策を含む）。
    - **通知バナー・SW 更新バナー・トースト**: `.tt-banner`（グローバル通知およびエディタ内バナー）、`.tt-conflict-banner`（4 ボタンの圧縮折り返し）、`.tt-sw-update-banner`（`#tt-sw-update-banner`、コンパクト高さ＋`env(safe-area-inset-top)` 対応）、`.tt-toast` のコンパクト調整。
    - **認証・起動・プレビュー・省略バー**: `.tt-auth-shell` / `.tt-auth-card` / `.tt-auth-form`（新規登録フォームが 320×568 で画面外へ大きく溢れない圧縮）、`.tt-boot-screen` / `.tt-boot-error`（狭幅時の左右余白確保）、`.tt-editor-empty`、`.tt-preview-pane`（狭幅時パディング圧縮）および `.tt-truncate-bar`（ボタン高さ圧縮）。
- **作業項目**:
  - **Phase 1（メニュー・表示設定バー・バナー・補助画面のコンパクト CSS 実装と単体テスト）**:
    - `src/client/web/styles.css`（および必要に応じ `View.hs`）へ上記対象要素の 3 段階コンパクト規則（`compact` 全幅・`compact` `< 900px`・`auto` `<= 600px`・`<= 359px` セーフガード）を実装する。
    - 既存および新規の単体テスト（`src/client/test/Spec.hs`・`src/client/web/*.test.mjs`）でクラス構造や破壊がないことを検証し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へメニュー・表示設定バー（`.tt-version-trigger-btn` 高さ整合含む）・オーバーフローメニュー・認証画面・通知バナー／プレビュー領域の狭幅モバイル（360×640 / 320×568）コンパクト E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M40.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 小型スマートフォン幅（360×640 / 320×568）のコンパクト表示時、表示設定バー内の「バージョン情報」ボタンを含む全コントロールの高さ・余白が統一され、オーバーフローメニュー・各種通知／競合／SW 更新バナー・認証画面・プレビュー領域が標準モード比で明確に省スペース化され横溢れやクリッピングが起きず、標準モードでは 44px タッチターゲットが維持されることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M41: エディタ内サブパネル群（検索置換・整理・リビジョン履歴・拡張機能管理）のコンパクト表示対応
- **目的**: エディタツールバーから展開する 4 つのサブパネル（検索・置換パネル、整理パネル、リビジョン履歴パネル、拡張機能管理パネル）がコンパクト表示に未対応（整理パネルは M35 の候補チップのみ対応）であるため、小型画面でパネル展開時に 44px ボタンの多重折り返しや固定 `min-width` によって本文編集領域や差分・履歴表示が大きく圧迫される課題を解消する（[backlog.md](./backlog.md) の M27 先送り課題 `.tt-ext-panel` コンパクト化を取り込み）。
- **前提・制約**:
  - **API・DB 非変更**: クライアント CSS・ビュー構造の軽微な整理（およびテスト・ドキュメント）のみで完結する。
  - **対象 4 サブパネルの要件**:
    - **検索・置換パネル（`.tt-search-panel`）**: 検索／置換入力欄と 1 段目検索行の 7 ボタン（`Aa`・`単語`・`.*`（正規表現）・`前へ`・`次へ`・`置換欄`・`閉じる`）、2 段目置換行の 2 ボタン（`置換`・`すべて置換`）、および件数表示をコンパクト化し、320〜360px 幅で多重折り返しにより `max-height` を超過して操作ボタンが隠れる問題を解消する。
    - **整理パネル（`.tt-metadata-panel`）**: M35 のコンパクト候補チップに合わせ、パネル本体余白・フィールドラベル・形式セレクト・フォルダ／タグ入力欄をコンパクト密度へ統一する。
    - **拡張機能管理パネル（`.tt-ext-panel`）**: M27 先送り課題を取り込み、ヘッダ・カード余白・トグル・コマンド行ボタンをコンパクト化するとともに、狭幅時に強制折り返しを起こしていた `min-width: 200px` / `180px` を緩和し、`View.hs` で付与されている未定義クラス `.tt-input-compact` / `.tt-select-compact` のスタイルを適切に定義する。
    - **リビジョン履歴パネル（`.tt-history-panel`）**: パネルヘッダ・リビジョン一覧列（高さ・行余白）・詳細列・3 タブ（`.tt-rev-tabs`）・復元バー・2 版比較バー（`.tt-compare-bar` の 2 セレクト＋比較ボタン 3 段積みの省スペース化）・本文／差分ビュー（`.tt-rev-body-pre` / `.tt-diff-view`）をコンパクト化する。
  - **標準モード・アクセシビリティ維持**: `standard` 時は 44px タッチターゲットと従来スタイルを維持し、フォーカス操作・ダークモード・ソフトキーボード展開時（`data-keyboard-open="true"`）の既存保護を損なわない。
- **作業項目**:
  - **Phase 1（エディタ内 4 サブパネルのコンパクト UI・CSS 実装と単体テスト）**:
    - `src/client/web/styles.css`（および必要に応じ `TamaTsuzura.Client.View`）へ 4 サブパネルの 3 段階コンパクト CSS および `.tt-input-compact` / `.tt-select-compact` 定義を実装する。
    - `src/client/test/Spec.hs` のビューテストを確認・拡充し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ 4 サブパネルすべての狭幅モバイル（360×640 / 320×568）コンパクト表示 E2E テスト（検索・置換の折り返し圧縮とボタン到達性、整理パネル入力欄＆候補チップ整合、拡張機能管理パネルのカード・トグル・パラメータ入力圧縮、リビジョン履歴一覧・比較バー圧縮、標準モード 44px 維持、横溢れゼロ）を追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M41.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 小型スマートフォン幅（360×640 / 320×568）のコンパクト表示時、検索・置換、整理、拡張機能管理、リビジョン履歴の 4 サブパネルすべてが標準モード比で明確に省スペース化され、ボタン多重折り返し・強制段落ち・横溢れなく操作でき、標準モードでは 44px タッチターゲットが維持されることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M42: モーダル画面群（確認・エクスポート・コマンドパレット・アカウント・ショートカット・3-way マージ・バージョン情報）のコンパクト表示対応
- **目的**: 共通モーダルシェルおよびアプリ内の全 8 種モーダルダイアログ（確認モーダル、未保存移動確認モーダル、エクスポート変換モーダル、コマンドパレットモーダル、アカウント設定モーダル、キーボードショートカットモーダル、3-way 競合マージモーダル、バージョン情報＆SW 診断モーダル）がコンパクト表示に未対応であり、320〜360px 幅で外側・内側パディング合計 72px が横幅を削り、3-way マージの 6 択ボタン群やアカウント／ショートカット／バージョン情報モーダルが過剰な縦スクロールを引き起こしている課題を解消する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント CSS（および必要に応じ `View.hs` の軽微な調整・テスト・ドキュメント）のみで完結する。
  - **共通シェルと個別モーダルの最適化**:
    - **共通モーダルシェル（`.tt-modal-backdrop` / `.tt-modal-card` / `.tt-modal-actions`）**: コンパクト時に背景余白・カード内パディング・タイトル／本文余白・アクションボタン高さを圧縮し、320px 幅での実質コンテンツ幅を拡大する。未保存移動確認の 3 ボタン等も省スペースに収める。
    - **3-way 競合マージモーダル（`.tt-merge-modal`）**: 一括操作バー・競合ブロックカード・6 択ボタン群（`.tt-merge-choices`）・メタデータ競合選択・一致ブロック折りたたみバー・差分コード表示をコンパクト化する。
    - **コマンドパレット（`.tt-command-palette`）**: 検索入力・候補行・閉じるボタンをコンパクト化するとともに、リストの `max-height: 50vh` をソフトキーボード展開時も画面内に収まる `dvh` / `--tt-viewport-height` 基準へ改善する。
    - **アカウント設定・エクスポート変換・ショートカット・バージョン情報モーダル**: 各セクション余白・フォーム入力／セレクト・定義リスト行・ボタン高さをコンパクト化し、`.tt-shortcuts-row-actions .tt-btn-xs` に残っていた狭幅時の `min-width: 44px` 漏れもあわせて修正する（`.tt-version-modal` のコンパクト規則は `styles.css` 末尾の M38 `@media (max-width: 520px)` との詳細度・配置順に留意する）。
  - **標準モード・アクセシビリティ維持**: `standard` 時は 44px タッチターゲットと従来スタイルを維持し、モーダルフォーカストラップ・`Escape` / 背景クリッククローズ・ダークモード・スクロール到達性を損なわない。
- **作業項目**:
  - **Phase 1（全モーダル画面群のコンパクト CSS 実装と単体テスト）**:
    - `src/client/web/styles.css` へ共通モーダルシェルおよび個別スタイルを持つ 6 種モーダル（全 8 種モーダル対応）の 3 段階コンパクト CSS、コマンドパレットの `dvh` / `--tt-viewport-height` 対応、ショートカット行アクションボタンの幅整合を実装する。
    - `scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ主要モーダル群（未保存確認・エクスポート・コマンドパレット・アカウント設定・ショートカット・3-way 競合マージ・バージョン情報）の狭幅モバイル（360×640 / 320×568）コンパクト表示 E2E テスト（内側コンテンツ幅拡大・ボタン／フォーム高さ圧縮・標準切替時 44px 維持・横溢れゼロ・スクロール到達性）を追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M42.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 小型スマートフォン幅（360×640 / 320×568）のコンパクト表示時、全モーダルダイアログで横余白と縦占有高さが標準モード比で明確に改善され、3-way マージの選択肢群やアカウント・ショートカット・コマンドパレット・バージョン情報・エクスポート・確認モーダルが横溢れや操作不能なく利用でき、標準モードでは 44px タッチターゲットが維持されることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で一貫して検証できること。

---

## M43: キーボードマクロ（操作レコーディング・複数スロット管理・繰り返し再生）対応
- **目的**: Vim や Emacs などに備わるキーボードマクロ機能（ユーザーの編集操作を記憶し、現在のカーソル位置から任意の回数または文書末尾まで繰り返し実行できる機能）を TamaTsuzura のクライアント標準機能として提供する。Markdown 形式・プレーンテキスト形式の双方で利用でき、ショートカットキーのみで録画開始／停止・再生・回数指定再生を完結できるとともに、複数スロット（名前付き／レジスタ風）管理・ユーザー別 IndexedDB 永続化・同梱 Haskell 拡張コマンドの記録再生に対応する。
- **前提・制約**:
  - **実装方式（クライアント標準機能）**: 現行 `src/extension-api/` はワンショット本文変換（`ExtensionContext -> Either ExtensionError ExtensionResult`）でありリアルタイムな打鍵・カーソル移動フックを持たないため、CodeMirror 6 層および Miso クライアントの標準機能として実装する。サーバ API・SQLite スキーマは非変更とし、オフライン環境でも完全に動作させる。
  - **対象フォーマット・表示モードと保護ガード**: Markdown（`FormatMarkdown`）・プレーンテキスト（`FormatPlainText`）の双方、および編集可能モード（通常編集・`ModeSplit` 分割表示）で動作する（`ModeSplit` の連続再生時は完了後に既存プレビュー更新デバウンスと整合）。読み取り専用文書（ゴミ箱閲覧等）・`ModePreview`・ネイティブ入力欄（タイトル・検索欄等）・モーダル展開中・IME 変換中（`composing`）の誤録画・誤再生を防ぎ、プレーンテキスト文書で Markdown 専用操作ステップや `markdownOnly` 拡張コマンドに遭遇した場合は既存ガードに沿って安全処理（スキップまたは中断通知）する。録画中に文書切替・文書削除・`ModePreview` 遷移・ログアウト／他タブログアウト（`TabAuthStateChanged`）が発生した場合は安全に録画を自動停止する（破棄／確定方針は Phase 1 で確定）。
  - **記録対象操作と除外対象**:
    - 記録対象: 文字入力（IME 確定テキスト・貼り付け入力テキスト含む、変換途中は除外）、削除（Backspace/Delete・単語／行削除等）、改行、カーソル移動（上下左右・単語・行頭／行末・文書先頭／末尾・PageUp/PageDown 等）、選択拡張・全選択、インデント（`Tab`/`Shift+Tab`/字下げ／字上げ）、検索移動（`ScFindNext`/`ScFindPrevious`）、標準編集・Markdown 装飾ショートカット（太字・斜体・見出し・リスト・引用・ルビ・傍点等）、および同梱 Haskell 拡張コマンド実行（`ExtensionId` + `CommandId` ベースで記録し、`client-core` の `tamatsuzura-extensions` 非依存境界を維持）。なお `autoCloseBracketsExtension` による閉じ括弧の二重挿入を防ぐ記録・再生粒度を Phase 1 で確定する。
    - 除外・安全ガード: 文書保存（`ScSave`）、履歴スタック依存で非決定的な `ScUndo`/`ScRedo`、文書切替・削除・ログアウト、設定／ヘルプモーダル開閉自体、およびマクロ自身の再帰再生（録画中の再生呼出は安全ガードまたは録画停止）。また 1 マクロあたりの最大ステップ数上限（例: 2,000 ステップ）を設けて暴走およびストレージ肥大化を防ぐ。
  - **複数スロット管理とユーザー別永続化**:
    - ショートカットだけで即座に録画→再生できるアクティブ／クイックスロットと、複数の名前付き／レジスタ風スロット（保存・アクティブ切替・名前変更・削除・手順プレビュー、上限例: 32 件）を両立する。
    - ユーザー別 IndexedDB（既存 `user_ext_prefs` 拡張＋個別破損フォールバック vs `DB_VERSION = 7` 複合主キー別ストアを Phase 1 で比較確定）へ永続化し、M33 のセキュリティ境界（`ownerId` 分離、ログアウト・全セッション失効・オフラインローカルログアウト時の `clearUserOfflineData(ownerId)` 完全消去、マルチタブ `BroadcastChannel` 同期）を厳守する。複数端末間でのマクロのサーバ同期やファイル共有は対象外とし、[backlog.md](./backlog.md) で管理する。
  - **任意回数・末尾まで繰り返し再生と安全性**:
    - 1 回再生ショートカットおよび回数指定再生ショートカット（軽量プロンプト／モーダルで数値入力→`Enter` 実行・`Esc` キャンセル、スロット選択・前回値保持にも対応）を提供し、コマンドパレット・メニュー・モバイル UI からも操作可能とする。
    - 回数指定時に **「末尾（最終行）まで繰り返し」** オプションを選択可能とする。最終行自体が未処理のまま残らない終了条件（最終行を処理したうえで次反復での終端到達・停滞／後退時に停止）と、`@codemirror/search` の `findNext`/`findPrevious` による先頭へのラップアラウンドおよび一致なし検知による自動停止を備える。
    - 無限ループ・フリーズ・メモリ枯渇を防ぐため、1 反復でカーソル位置・選択範囲・本文のいずれも進捗しない停滞／後退ループ検知による自動停止、最大反復回数上限（例: 10,000 回）、文書サイズ上限（5 MiB）超過検知、拡張エラー／無効拡張／フォーマット不一致時の中断通知、および単一 Undo グループ化（拡張ステップ混在時を含め `Mod+Z` 1 回で連続再生結果全体を取り消し可能）を実装する。
  - **ショートカット統合とコンパクト UI 整合**:
    - マクロ操作（録画開始／停止トグル、1 回再生、回数指定／末尾まで再生、マクロ管理モーダル開閉）を `TamaTsuzura.Client.Shortcuts.ShortcutId` へ追加し、M30 標準ショートカット・M31 PC 向けカスタマイズ（変更・無効化・重複検証・ツールチップ反映）と統合する（既存操作やブラウザ予約キーと衝突しない既定キーを Phase 1 で選定）。
    - 録画中インジケータ（REC 状態・ステップ数表示とワンタップ停止導線）および新規モーダルは M26/M27/M40〜M42 の 3 段階コンパクトレイアウト密度・ダークモード・狭幅モバイル（320〜360px）に対応し、M28 下部操作バー・キーボード統合アクセサリバーとも干渉しない配置とする。
- **作業項目**:
  - **Phase 1（マクロデータモデル・JS 純粋エンジン・ショートカット／永続化基盤）**:
    - マクロステップ表現（テキスト挿入・CodeMirror 編集コマンド・検索移動・Markdown 編集・同梱 Haskell 拡張コマンド `ExtensionId`/`CommandId`、`autoCloseBracketsExtension` 二重補完防止粒度）、複数スロットモデル、録画中ライフサイクル遷移時の自動停止方針、IndexedDB 永続化スキーマ（`user_ext_prefs` 拡張 vs `DB_VERSION = 7` 別ストア）、既定ショートカットキー、および JS↔Wasm 協調リプレイプロトコル（通常ステップの高速バッチ実行＋拡張ステップ到達時の Wasm 実行・反映・継続ループ、および仮想 `EditorState` 適用または `Transaction.addToHistory.of(false)` 中間適用→開始前状態から最終結果への単一トランザクション＋`isolateHistory.of("full")` コミットによる単一 Undo グループ化、末尾／最終行処理・検索ラップアラウンド・停滞／上限／5 MiB ガード）を確定する。
    - `src/client/web/` に純粋 JS マクロモジュール（`macro-engine.js` ＋ `macro-engine.test.mjs`）を作成し、ステップ正規化・記録フィルタ（IME/`ScUndo`/`ScRedo`/再帰/上限）・進捗／停滞判定・最終行および検索ラップアラウンド終了判定・スロット検証を実装・単体テストする。
    - `TamaTsuzura.Client.Shortcuts`・`src/client/web/shortcut-keymap.js`（`buildDefaultShortcutBindings` 同期）・`TamaTsuzura.Client.OfflineSync`・`src/client/web/browser-bridge.js`（選定スキーマに応じた永続化・`clearUserOfflineData`・マルチタブ同期）・`TamaTsuzura.Client.EditorBridge`・`TamaTsuzura.Client.I18n` を更新し、マクロ型・JSON 互換シリアライズ・新規 `ShortcutId` 追加・ユーザー別永続化基盤を実装し、`src/client/test/Spec.hs` および `src/client/web/*.test.mjs` へ単体テストを追加する。
  - **Phase 2（CodeMirror 6 記録／再生フック・拡張コマンド協調リプレイ・永続化接続）**:
    - `src/client/web/editor-entry.js` を更新し、CodeMirror 6 の入力（IME 確定・貼り付け・`autoCloseBracketsExtension` 整合含む）・カーソル移動・選択・削除・インデント・検索移動（ラップアラウンド検知含む）・標準／Markdown ショートカット操作の記録フックと、1 回／任意回数／末尾まで再生エンジン（単一 Undo コミット・安全停止ガード・読み取り専用／`ModePreview`／フォーマット保護）を実装する。
    - `TamaTsuzura.Client.App`・`TamaTsuzura.Client.EditorBridge` を更新し、録画中の同梱 Haskell 拡張コマンド実行のステップ記録、録画中ライフサイクル遷移時の自動停止、再生時の JS↔Wasm セグメント協調リプレイ（最新本文・選択範囲同期、拡張エラー／無効拡張／`markdownOnly` 時の安全中断、5 MiB 上限保護）、および Phase 1 で整備したユーザー別 IndexedDB 永続化・マルチタブ同期のアプリ状態接続を実装する。
    - `src/client/test/Spec.hs` および `src/client/web/*.test.mjs` へ状態遷移・協調リプレイ・エラー中断・単一 Undo 統合・検索ラップアラウンド停止・IndexedDB 所有者分離／ログアウト全消去のテストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 3（録画インジケータ・回数指定再生プロンプト・複数スロット管理 UI・コンパクト表示対応）**:
    - `TamaTsuzura.Client.View`・`TamaTsuzura.Client.App`・`TamaTsuzura.Client.I18n`・`src/client/web/styles.css` を更新し、録画中インジケータ（REC バッジ・ステップ数・停止ボタン、M28 下部操作バー／キーボード統合バー非干渉）、キーボード完結の回数指定再生モーダル（「末尾（最終行）まで繰り返し」オプション・スロット選択・前回値保持・`Enter` 実行／`Esc` キャンセル）、複数スロット管理モーダル（一覧・アクティブ切替・保存／リネーム・削除・ステッププレビュー・直接再生）、コマンドパレット／メニュー／ショートカットカスタマイズ連携、および 3 段階コンパクト CSS・ダークモード対応を実装する。
    - `src/client/test/Spec.hs` へ UI 状態遷移・キーボード完結フロー・スロット管理・ビュー出力の単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 4（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へキーボードマクロ総合 E2E テストを追加（Markdown・プレーンテキスト双方でのショートカット完結録画→1 回再生→回数指定再生→末尾まで繰り返し再生（最終行処理＆検索ラップアラウンド停止含む）、単一 Undo 取り消し、複数スロット保存・切替・リネーム・削除とリロード永続化、ログアウト後の IndexedDB 消去、同梱 Haskell 拡張コマンドを含むマクロの記録・複数回再生、停滞／上限安全停止、カスタムショートカット変更、および狭幅モバイル 360×640 コンパクト表示・M28 下部バー非干渉を検証）し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M43.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: Markdown・プレーンテキスト双方の文書（通常編集・`ModeSplit` 含む）において、ショートカットキーのみ（および UI／コマンドパレット）で編集操作（文字入力・IME 確定・移動・選択・削除・インデント・検索移動・装飾ショートカット・同梱 Haskell 拡張コマンド）を複数スロットへ記録・IndexedDB 永続化し、現在カーソル位置から 1 回・任意回数・文書末尾（最終行含む）まで安全に繰り返し再生でき、単一 Undo・検索ラップアラウンド／停滞／上限ガード・M31 ショートカットカスタマイズ・M33 ユーザー分離／ログアウト消去・コンパクト UI／M28 下部バー整合が一貫して動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M44: パスワード入力フォームの表示／非表示切替オプション対応
- **目的**: アプリ内の全パスワード入力欄（認証画面のログイン・新規登録 2 欄およびアカウント設定モーダルのパスワード変更 3 欄、計 5 欄）に対し、入力中のパスワードを一時的に可視化できる個別トグルボタンを提供する。モバイル端末のソフトキーボード入力時や長いパスフレーズ入力時のタイプミスを軽減しつつ、NIST SP 800-63B 等の認証ガイドラインに沿った安全な既定動作とコンパクト UI・アクセシビリティを両立する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント（Miso 状態・ビュー・I18n・CSS・テスト・ドキュメント）のみで完結する。
  - **対象フォーム（全 5 欄）と UI 方式**:
    - 認証画面（`viewAuthScreen`）: パスワード（ログイン／新規登録共通）、パスワード（確認）（新規登録時）の 2 欄。
    - アカウント設定モーダル（`viewAccountSettingsModal`）: 現在のパスワード、新しいパスワード、新しいパスワード（確認）の 3 欄。
    - 各入力欄の横に個別の「表示 / 隠す」トグルボタン（`type="button"`）を配置し、欄ごとに独立して表示／非表示を切り替えられるようにする。
  - **セキュリティ・入力保護・互換性**:
    - 初期状態は必ず非表示（`type="password"`）とし、タブ切替（`SwitchAuthMode`）・フォーム送信開始／成功・モーダル閉鎖・パスワード変更成功・ログアウト時にはすべての表示フラグを確実に `False` へリセットする（`visibilitychange` での自動再マスクやタイマー再マスクは過剰複雑化を避けるため対象外とする）。
    - 表示中（`type="text"`）にブラウザ・OS のスペルチェック・自動大文字化・自動修正／予測学習が働かないよう、`spellcheck="false"`・`autocapitalize="none"`・`autocorrect="off"` を付与し、`autocomplete`（`current-password` / `new-password`）と `name` 属性を維持する。
    - Microsoft Edge 等のブラウザ標準リビールボタンとの二重表示を防ぐため、CSS で `::-ms-reveal` / `::-ms-clear` を抑止する。
    - あわせて `AuthFormState` の `Show` インスタンスも `AccountSettingsState` と同様にパスワード値を `<redacted>` 出力へ統一する。
  - **アクセシビリティ・コンパクト UI 整合**:
    - `<label>` 内に `<button>` をネストせず（`<label for="...">` と `<input id="...">` の明示紐付け＋入力ラッパー）、ラベルクリック時のボタン誤発火を防ぐとともに、`aria-pressed` および欄ごとの明示的 `aria-label`・送信中 `disabled` 連動・`Enter` 送信互換を担保する。
    - 標準モードでは 44px タッチターゲットを維持し、M26/M40/M42 の 3 段階コンパクト表示（`compact` 全幅・`compact` `< 900px`・`auto` `<= 600px`・`<= 359px` セーフガード）およびダークモードでも 320〜360px 狭幅で横溢れや入力領域圧迫が起きないレイアウトとする。
- **作業項目**:
  - **Phase 1（パスワード表示トグルの状態・ビュー・I18n・コンパクト CSS 実装と単体テスト）**:
    - `TamaTsuzura.Client.App` の `AuthFormState` / `AccountSettingsState` に全 5 欄の個別表示フラグとトグルアクション、およびモード切替・送信・モーダル閉鎖・変更成功・ログアウト時の自動リセットを実装し、`AuthFormState` の `Show` を `<redacted>` 化する。
    - `TamaTsuzura.Client.I18n` へ表示／隠すラベルおよび各欄向け `aria-label` 文言を追加する。
    - `TamaTsuzura.Client.View` の認証画面・アカウント設定モーダル全 5 欄へ個別トグル付き入力コンポーネント（`<label for>` 紐付け、`type="button"`、`aria-pressed`、`spellcheck`/`autocapitalize`/`autocorrect` 保護、`autocomplete` 維持）を実装する。
    - `src/client/web/styles.css` へ入力＋トグルラッパー、Edge `::-ms-reveal`/`::-ms-clear` 抑止、ダークモード、および 3 段階コンパクト CSS（320px 狭幅セーフガード含む）を追加する。
    - `src/client/test/Spec.hs` へ 5 欄の個別切替・自動リセット・ビュー属性・`AuthFormState` レダクトの単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ認証画面（ログイン・新規登録）およびアカウント設定モーダル（パスワード変更）での個別表示／非表示切替、入力値維持、モード切替／モーダル閉鎖／送信時の自動非表示リセット、`Enter` キー送信、狭幅モバイル（360×640 / 320×568）コンパクト＆標準モード（44px 維持・横溢れゼロ）の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M44.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 認証画面（ログイン・新規登録 2 欄）およびアカウント設定モーダル（パスワード変更 3 欄）の全 5 欄において、既定非表示のまま各欄個別に表示／非表示を切り替えられ、モード切替・送信・モーダル閉鎖時に自動で非表示へ戻り、`spellcheck`/`autocapitalize`/`autocorrect`・`autocomplete`・`aria-pressed`・`Enter` 送信・Edge 二重ボタン抑止・3 段階コンパクト表示および標準 44px 維持が一貫して動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M45: エディタコア品質修正・GFM／コードブロックハイライトと印刷対応
- **目的**: コードベース精査で確認されたエディタコア・キーボードマクロ・Markdown プレビュー・ショートカット・オフライン検索・アクセシビリティの既知不具合および仕様ギャップを一括解消し、あわせて GFM／コードブロック内シンタックスハイライト、プレビュー内コードコピーボタン、および印刷用 CSS (`@media print`) を整備する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント（CodeMirror 6・Miso・JS ブリッジ・CSS・テスト・ドキュメント）のみで完結する。
  - **GFM・コードブロックハイライトとコードコピー**:
    - `src/client/web/editor-entry.js` の `markdown()` 無引数呼び出しを `markdown({ base: markdownLanguage, codeLanguages: ... })` へ変更し、`~~打ち消し線~~`・テーブル・タスクリストのハイライトと主要言語のコードブロック内ハイライトを有効化する（既存推移依存の HTML/CSS/JS 等および `@codemirror/language-data` 導入時のバンドルサイズ影響を Phase 1 で評価し、適切な言語集合を確定する）。
    - `TamaTsuzura.Client.Markdown` のプレビュー `<pre><code>` へ言語ラベル表示とワンクリックコピーボタン（`navigator.clipboard`＋フォールバック・トースト通知）を追加する。
  - **PlainText でのルビ・傍点入力解禁**:
    - `ruby-tools` 拡張およびエクスポート仕様と整合させるため、プレーンテキスト文書でも `Mod+Alt+R`（ルビ）・`Mod+Alt+D`（傍点）および入力補助導線が動作するよう `isMarkdownFormatActive()` 遮断を見直す。
  - **マクロ・エディタ・Markdown・ショートカットの不具合修正**:
    - キーボードマクロ: Markdown リスト／引用での Enter・Backspace 継続の録画／再生整合、日本語単語移動のカテゴリ判定統一と拡張漢字サロゲートペア誤分類修正、`deleteLine`（`Mod+Shift+K`）の録画キーマップ接続、逆方向検索 10,000 件超での誤ジャンプ修正、`EditContext` 変換確定テキスト蓄積の欠落防止。
    - `syncDocument`: `computeMinimalDocChange` による最小差分適用化と `clampUtf16Offset` によるサロゲートペア境界保護。
    - Markdown・ショートカット: プレビュー内 `#anchor` リンクの `slugifyHeading` 正規化および 250 ブロック制限超え見出しへのジャンプ対応、`markdown-edit.js` の前後空白付き太字・空見出し・空チェックリスト・`1)` リストのエッジケース修正、`Mod-Alt-g` の未スタイル英語行ジャンプダイアログの日本語化または抑止、非 QWERTY 配列での `shortcut-keymap.js` `event.code` 優先誤爆修正。
  - **オフライン検索・ゴミ箱 UI・アクセシビリティ修正**:
    - `browser-bridge.js` の `searchCachedDocumentIds` を `OfflineSync.hs` の仕様どおり `folder`/`tags` 検索にも対応させる。
    - ゴミ箱一括操作ボタンの文言・確認表示をフィルタ適用状態と整合させ、フィルタ中の全件誤認を防ぐ。
    - 主要ボタン・セグメント・パレット項目への `:focus-visible` 統一、およびオーバーフローメニューの `Escape` キー閉鎖を実装する。
  - **印刷用 CSS (`@media print`)**:
    - `src/client/web/styles.css` およびスタンドアロン HTML 出力（`TamaTsuzura.Client.Markdown`）へ `@media print` を追加し、`.tt-app` の `100dvh`/`overflow: hidden` 制約を解除してヘッダ・サイドバー・ツールバー・バナーを非表示化し、複数ページにまたがる本文／プレビューを白背景・黒文字で欠損なく印刷／PDF 保存できるようにする。
- **作業項目**:
  - **Phase 1（エディタコア GFM／コードハイライト・PlainText ルビ/傍点・マクロ／ショートカット／編集エッジケース修正）**:
    - `src/client/web/editor-entry.js`・`macro-engine.js`・`markdown-edit.js`・`shortcut-keymap.js`（および必要に応じ `package.json`）を更新し、GFM／コードブロックハイライト・PlainText ルビ/傍点解禁・マクロ乖離／逆方向検索／`syncDocument`／`Mod-Alt-g`／非 QWERTY キー解決修正を実装する。
    - `src/client/web/*.test.mjs` および `src/client/test/Spec.hs` へ回帰テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（プレビュー `#anchor`・コードコピー・オフライン検索／ゴミ箱 UI・A11y・印刷 CSS 実装）**:
    - `TamaTsuzura.Client.Markdown`・`View.hs`・`App.hs`・`I18n.hs`・`browser-bridge.js`・`styles.css` を更新し、プレビューコードコピー・`#anchor` 正規化／遅延見出しジャンプ・オフライン `folder`/`tags` 検索・ゴミ箱一括文言整合・`:focus-visible`・オーバーフローメニュー `Escape` 閉じ・`@media print` を実装する。
    - Haskell / JS 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ GFM／コードブロックハイライト・コードコピー・PlainText ルビ/傍点・マクロ回帰・`#anchor`・オーバーフロー `Escape`・`@media print` メディアエミュレーション（複数ページ非クリッピング）の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/history/M45.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: エディタでの GFM／コードブロックハイライト・プレビューコードコピー・PlainText ルビ/傍点・マクロ／`#anchor`／オフライン検索／A11y 修正・複数ページ印刷用 CSS がすべて正常動作し、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M46: 執筆統計の拡充（選択文字数・本文実文字数・原稿用紙換算）と形式変換コピー出力
- **目的**: 日常執筆および小説原稿作成で頻繁に必要となる精密な文字数統計（選択範囲文字数・実文字数・空白/改行/ルビ除外の本文文字数・400 字詰め原稿用紙換算・推定読了時間・目標文字数進捗）をステータスバーへ提供し、あわせて形式変換エクスポートモーダルから変換結果をワンタップでクリップボードへコピーできるようにする。
- **前提・制約**:
  - **API・DB 非変更**: クライアント完結とする。
  - **執筆統計の拡充**:
    - 既存 `EditorStats` の `selectionStart`/`selectionEnd` を活用し、テキスト選択中は選択文字数をステータスバーへ併記する。
    - UTF-16 コード単位ではなく Unicode コードポイント基準の実文字数（サロゲートペアを 1 文字として計上）を算出する。
    - 空白・改行除外文字数、`Common.Ruby` 連携によるルビ記法・読みおよび傍点記号（`《《...》》`）を除外した純本文文字数（傍点対象語自体は本文文字として計上）、400 字詰め原稿用紙換算枚数、推定読了時間、および任意の目標文字数と進捗率（保存先をローカル設定または文書別ローカルキャッシュとする方針を Phase 1 で確定）を提供する。
    - 数 MB 文書での打鍵遅延を防ぐため、詳細統計算出はデバウンスまたは詳細パネル展開時計算とし、狭幅モバイルおよび M27/M40〜M42 コンパクト表示ではステータスバーの 1 行性を維持しつつタップ／クリックで統計詳細ポップオーバーを開閉できる設計とする。
  - **形式変換モーダルのクリップボードコピー**:
    - 既存のエクスポート変換モーダル（原本・HTML・小説家になろう・カクヨム・青空文庫・汎用テキスト）にダウンロードボタンと並べて「変換結果をコピー」ボタンを追加する（`navigator.clipboard.writeText`＋非対応環境フォールバック・コピー結果トースト通知・3 段階コンパクト表示対応）。
- **作業項目**:
  - **Phase 1（純粋統計算出ロジックとステータスバー詳細 UI・目標進捗実装）**:
    - `TamaTsuzura.Client.EditorBridge`・`Common.Ruby`（必要時ヘルパ）・`OfflineSync.hs`・`browser-bridge.js`（目標文字数永続化時）・`App.hs`・`View.hs`・`I18n.hs`・`styles.css`・`editor-entry.js` を更新し、選択文字数・実文字数・空白/ルビ/傍点記号除外文字数・400 字原稿用紙換算・読了時間・目標文字数進捗およびステータスバー統計詳細ポップオーバーを実装する。
    - `src/client/test/Spec.hs`・`src/common/test/Spec.hs` へサロゲートペア・ルビ/傍点・選択範囲・目標進捗の単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（形式変換モーダルのクリップボードコピー機能実装）**:
    - `browser-bridge.js`・`Ffi.hs`・`App.hs`・`View.hs`・`I18n.hs`・`styles.css` を更新し、形式変換結果のクリップボードコピー導線・エラーハンドリング・トースト通知・コンパクト CSS を実装する。
    - 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ選択文字数・実文字数・原稿用紙換算・目標進捗ポップオーバー・形式変換クリップボードコピーおよび 360×640 / 320×568 コンパクト表示の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M46.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 選択文字数・Unicode 実文字数・空白/ルビ除外本文文字数・400 字詰め原稿用紙換算・読了時間・目標進捗が狭幅モバイルを含む全画面幅で確認でき、形式変換モーダルから変換結果をクリップボードへコピーできることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M47: ライブアウトラインパネル・コード折りたたみ・不可視文字可視化
- **目的**: 長文 Markdown・技術文書・小説原稿の構造把握と編集効率を高めるため、見出し一覧から瞬時に移動できるライブアウトラインパネル、CodeMirror 6 のコード折りたたみ、および全角スペース・タブ・改行／行末空白の可視化トグルを提供する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント完結とする。
  - **ライブアウトライン（見出しナビゲーション）パネル**:
    - 編集画面から開閉できるサブパネルとして Markdown 見出し（`#`〜`######`、ソース行番号付き）を階層インデント表示し、クリック／タップでエディタ該当行（プレビュー時は該当アンカー）へジャンプする。現在カーソル位置の属する見出しをアクティブ強調する。
    - コードブロック内 `#` の誤認識や M48 との二重実装を避けるため、見出し抽出は `TamaTsuzura.Client.Markdown` にソース行番号付きで設計し（または M48 で利用する AST 行番号付与を前倒し整備して共有し）、M48 と共通利用する。
    - M30/M31 ショートカット体系へアウトライン開閉を統合し、M41 準拠の 3 段階コンパクト表示および狭幅モバイル（320〜360px）・M28 下部操作バーと整合させる。
  - **CodeMirror 6 コード折りたたみ (`foldGutter` / `codeFolding`)**:
    - 既に依存導入済みの `@codemirror/language` の折りたたみ拡張を組み込み、Markdown 見出しセクション・フェンスドコードブロックの折りたたみ／展開および全折りたたみ・全展開コマンドを提供する（行番号ガター・ダークモード・コンパクト密度と整合）。
  - **不可視文字の可視化トグル**:
    - 全角スペース (`\u3000`)・半角スペース・タブ・行末空白（および必要に応じ改行記号）を視認できる CodeMirror 拡張と表示設定トグル（`DisplaySettings` 永続化）を追加する。
- **作業項目**:
  - **Phase 1（コード折りたたみ・不可視文字可視化拡張と表示設定永続化）**:
    - `src/client/web/editor-entry.js`・`styles.css`・`OfflineSync.hs`・`App.hs`・`View.hs`・`I18n.hs` を更新し、コード折りたたみガター／コマンドおよび不可視文字可視化トグルを実装し、単体テストを追加する。
  - **Phase 2（ライブアウトラインパネル・現在見出し追従・ジャンプ連携・ショートカット統合）**:
    - `TamaTsuzura.Client.Markdown` のソース行番号付き見出し抽出・現在カーソル見出し算出・エディタ／プレビューへのジャンプブリッジ・アウトラインサブパネル UI・M30/M31 ショートカット統合（`Shortcuts.hs` および `src/client/web/shortcut-keymap.js` 同期）・コンパクト CSS を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へライブアウトライン表示／ジャンプ／現在見出し強調、コード折りたたみ／展開、不可視文字（全角スペース・タブ・行末空白）表示トグル＆リロード永続化、および 360×640 コンパクト表示の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M47.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 長文 Markdown においてライブアウトラインからのジャンプ・現在見出し追従、見出し／コードブロックの折りたたみ、全角スペースを含む不可視文字の可視化トグルがデスクトップおよびモバイル狭幅で安定動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M48: 執筆表示カスタマイズ拡充（フォント・行間・本文幅・Zen モード）と分割ペイン強化
- **目的**: 利用端末や文書種別（小説・メモ・技術文書）に応じて執筆画面を柔軟に調整できるよう、フォント・行間・本文幅・行番号／折り返し・集中（Zen）モードを整備し、さらに分割表示のペイン幅ドラッグ調整・PC サイドバー折りたたみ・エディタ↔プレビューの双方向スクロール同期およびクリックジャンプを実装する。
- **前提・制約**:
  - **API・DB 非変更**: クライアント完結とする。
  - **表示カスタマイズ拡充（`DisplaySettings` 拡張）**:
    - フォントファミリ切替（等幅 / ゴシック / 明朝）、行間切替（狭め / 標準 / 広め 等）、本文最大幅（全幅 / 中央寄せ読書幅）、プレビュー文字サイズ連動、行番号 ON/OFF、行折り返し ON/OFF、タイプライタースクロール（任意オプトイン）を追加する。
    - 既存表示設定バーの肥大化を防ぐため、設定項目のグルーピングまたは詳細表示設定 UI・コンパクト CSS を整理する。
  - **集中（Zen）モード**:
    - ヘッダ・サイドバー・ツールバー・ステータスバーを一時的に非表示にし、本文執筆に集中できるモードを提供する（ショートカットおよびメニューから切替、`Esc` または常時アクセス可能な解除ボタンで確実に復帰できること。なお `Esc` による解除は、モーダル・検索パネル・トースト・オーバーフローメニュー等の他オーバーレイが開いていないときのみ発動する優先順位とし、既存 `Escape` 消費と衝突させない）。
  - **分割ペイン＆サイドバー強化**:
    - `ModeSplit` のエディタ／プレビュー境界にドラッグ可能なリサイズハンドル（ダブルクリックで 50:50 リセット、キーボード調整対応、比率のローカル保持）を追加する。
    - デスクトップ広幅（`>= 900px`）で文書一覧サイドバーを折りたたみ／展開できるトグルを追加する。
  - **エディタ ↔ プレビュー双方向スクロール同期とクリックジャンプ**:
    - `TamaTsuzura.Client.Markdown` の `MarkdownBlock` AST へソース行範囲（`startLine` / `endLine`）を付与し、分割表示時の双方向スクロール同期（ON/OFF トグル付き・相互イベント発火ループ抑止）およびプレビュー要素クリックでのエディタ該当行ジャンプを実装する。
- **作業項目**:
  - **Phase 1（表示カスタマイズ拡充・Zen モード・タイプライタースクロール実装）**:
    - `OfflineSync.hs`・`App.hs`・`View.hs`・`I18n.hs`・`Shortcuts.hs`・`shortcut-keymap.js`・`editor-entry.js`・`browser-bridge.js`・`styles.css` を更新し、フォント・行間・本文最大幅・行番号／折り返しトグル・タイプライタースクロール・Zen モードを実装し、`scripts/check.sh` を通過させる。
  - **Phase 2（分割ペイン幅ドラッグ調整・PC サイドバー折りたたみ・AST 行範囲付与＆スクロール同期／クリックジャンプ実装）**:
    - `TamaTsuzura.Client.Markdown` へソース行範囲（`data-source-line` 等）を付与し、`editor-entry.js`・`browser-bridge.js`・`View.hs`・`styles.css` で分割リサイズハンドル・PC サイドバー折りたたみ・双方向スクロール同期・クリックジャンプを実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へフォント／行間／本文幅／行番号／折り返し切替とリロード永続化、Zen モード切替＆解除、分割ペイン幅リサイズ、PC サイドバー折りたたみ、およびエディタ↔プレビュー双方向スクロール同期／クリックジャンプの E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M48.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: フォント・行間・本文幅・行番号・折り返し・Zen モード・分割ペイン幅調整・サイドバー折りたたみ・双方向スクロール同期／クリックジャンプがダークモード・コンパクト表示・リロード永続化を含めて破綻なく動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M49: 縦書きプレビュー表示と縦書き HTML 出力対応
- **目的**: M24 のルビ・傍点対応および M48 の明朝フォント表示を小説・日本語文芸執筆向けに発展させ、プレビュー画面での縦書きレイアウト切替と縦書きスタンドアロン HTML 出力を提供する（[backlog.md](./backlog.md) から取り込み）。
- **前提・制約**:
  - **API・DB 非変更**: クライアント完結とする。
  - **縦書きプレビュー組版（`writing-mode: vertical-rl`）**:
    - プレビュー画面（`ModePreview` / `ModeSplit`）で横書き／縦書きを切り替え可能とし（表示設定へ永続化またはトグル提供）、ルビ・傍点・2 桁数字等の縦中横（`text-combine-upright`）・右から左への横スクロール・PC 縦マウスホイールから横スクロールへの変換補助に対応する。
    - コードブロック・GFM テーブル・画像・水平線など縦書きで崩れやすい要素の安全な組版ルールを定義する。
    - M48 で導入した `ModeSplit` の双方向スクロール同期・クリックジャンプとの軸不整合（縦書きプレビューは横スクロール `scrollLeft` かつブラウザ間で基準・符号差あり）を防ぐため、縦書き有効時の同期方針（要素位置ベースの横スクロール同期とするか、スクロール同期を安全に自動抑止してクリックジャンプのみ維持するか）を Phase 1 で確定する。
    - 狭幅モバイル（320〜360px）・コンパクトレイアウト・ダークモード・M45 印刷 CSS (`@media print`) と整合させ、Safari / iOS 固有の挙動制約があれば `docs/BROWSER_COMPATIBILITY.md` へ文書化する。
  - **縦書きスタンドアロン HTML エクスポート**:
    - 形式変換エクスポートモーダルのスタンドアロン HTML 出力へ縦書きレイアウトオプションを追加し、ルビ・傍点・ダークモード対応を含めて単一 HTML として閲覧・印刷できるようにする。
- **作業項目**:
  - **Phase 1（縦書きプレビュー切替・組版 CSS・ホイール補助・縦書き HTML 出力実装）**:
    - `OfflineSync.hs`・`App.hs`・`View.hs`・`I18n.hs`・`Markdown.hs`・`FileTransfer.hs`・`browser-bridge.js`・`styles.css` を更新し、縦書きプレビュー・縦中横・ホイール補助・縦書き HTML 出力を実装する。
    - Haskell / JS 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ縦書きプレビュー切替（`writing-mode: vertical-rl`・ルビ/傍点・ダークモード・狭幅モバイル非崩壊）および縦書きスタンドアロン HTML 出力検証の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M49.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: ルビ・傍点を含む Markdown 文書をプレビューで縦書き／横書き切替でき、PC・モバイル双方で快適にスクロール閲覧でき、スタンドアロン HTML へも縦書き出力できることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M50: 文書クイックスイッチャーとコマンドパレット全面拡張
- **目的**: 既存の拡張専用コマンドパレットをアプリ全体の中枢ランチャーへ発展させ、あわせてキーボードだけで文書を瞬時に検索・切替できる文書クイックスイッチャーを提供することで、PC・モバイル双方での文書往来および操作到達速度を飛躍的に高める。
- **前提・制約**:
  - **API・DB 非変更**: クライアント完結とする（一覧読み込み済み文書およびオフラインキャッシュ文書を対象とする）。
  - **文書クイックスイッチャー**:
    - 既定ショートカットは、M45 で整備した印刷機能（ブラウザ標準 `Ctrl+P` / `Cmd+P`）および macOS 規約（`Ctrl+P` を奪わず主修飾は `Mod`）との共存方針（別キー既定候補の選定、または `Mod+P` 採用時にメニュー／コマンドパレットから印刷導線を確保する方針）を Phase 1 で確定し、M31 カスタマイズ対象として統合する。あわせてヘッダ／一覧導線からも起動可能とし、タイトル・フォルダ・タグの複数語／ファジー検索、最近開いた文書 (MRU) の上位優先表示、キーボード完結での文書切替（未保存確認モーダル・オフライン閲覧・M25 ディープリンク URL 同期と整合）を提供する。
  - **コマンドパレット全面拡張**:
    - 文書未選択時・モバイル一覧画面からも起動可能とする。
    - 同梱拡張コマンド・マクロ基本操作に加え、アプリ主要操作全般（新規作成・保存・ゴミ箱移動・エクスポート・インポート・リビジョン履歴・整理パネル・表示モード切替・アウトライン・Zen モード・縦書き・テーマ／密度切替・手動同期等）および **個別マクロスロットの直接実行** を検索・実行可能とし、最近使用したコマンド優先表示を備える。
  - **アクセシビリティ・コンパクト UI 整合**:
    - パレットへ `role="combobox"` / `role="listbox"` / `role="option"` / `aria-activedescendant` および候補件数ライブ通知を整備し、M42 準拠の 3 段階コンパクト表示および `dvh` / `--tt-viewport-height` 収まりを維持する。
- **作業項目**:
  - **Phase 1（クイックスイッチャー＆拡張コマンドパレットのデータモデル・ファジー検索／MRU・ショートカット統合）**:
    - 既定キー・印刷ショートカット共存方針・ファジーマッチ／スコア算出・MRU 管理・`ShortcutId` 追加（M31 カスタマイズ連動）を設計・実装し、Haskell / JS 単体テストを追加して `scripts/check.sh` を通過させる。
  - **Phase 2（アプリ操作全般／個別マクロスロット統合・ARIA 改善・UI／コンパクト CSS 実装）**:
    - `App.hs`・`View.hs`・`I18n.hs`・`browser-bridge.js`・`editor-entry.js`・`styles.css` を更新し、文書未選択時起動・全アプリコマンド＆マクロスロット統合・ARIA combobox/listbox 対応・モバイル起動導線・コンパクト CSS を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ文書クイックスイッチャー（ファジー検索・MRU・未保存確認・オフライン切替）、拡張コマンドパレット（文書未選択時起動・アプリ操作実行・個別マクロスロット実行・ARIA 属性・キーボード操作）、および狭幅モバイル 360×640 コンパクト表示の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/history/M50.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: キーボードおよびモバイル UI から文書クイックスイッチャーで瞬時に文書を切り替えられ、拡張コマンドパレットからアプリ主要操作・拡張コマンド・個別マクロスロットを文書選択有無を問わず検索・実行でき、ARIA 準拠・M31 カスタマイズ・コンパクト UI が一貫動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M51: ピン留め・フォルダ階層ツリー表示・文書複製機能
- **目的**: 文書数が増えた状態でも重要文書へ即座に到達し、階層構造を見通しよく整理・再利用できるよう、ピン留め（お気に入り）、サイドバーの折りたたみフォルダ階層ツリー表示（件数・未分類対応）、および文書複製機能を実装する。
- **前提・制約**:
  - **SQLite スキーママイグレーション（v8）・REST API・OpenAPI 同期**:
    - `documents` テーブルへ `is_pinned` 列（既定 `0`、インデックス整備）を追加する自動マイグレーション（`PRAGMA user_version = 8`）を実装する。
    - `TamaTsuzura.Common.Document`（`Document` / `DocumentSummary`）・`Common.Api`・`docs/api/openapi.yaml` を同期更新し、一覧ソート時のピン留め優先表示、本文全再送を伴わない軽量ピン留め切替手段（`documents.revision` のインクリメント有無とオフライン保存キュー `expected_revision` への影響、およびゴミ箱文書に対するピン留め可否／論理削除時のピン解除有無を Phase 1 で確定）、およびルート直下（未分類 `folder IS NULL`）フィルタ・フォルダ別文書件数取得（ゴミ箱タブ整合含む）に対応する。
    - オフラインキャッシュ・未同期保存キュー・3-way メタデータマージ・マルチタブ同期でも `is_pinned` を一貫保持する。
  - **フォルダ階層ツリー表示**:
    - 既存 `FolderPath` の `/` 区切り階層構造をサイドバー上で折りたたみツリーとして描画し、フォルダごとの件数表示・親フォルダ配下一括絞り込み・未分類（ルート直下）絞り込みを提供する（M39 狭幅コンパクト表示では詳細フィルタ折りたたみと整合し、縦領域を圧迫しない設計とする）。
  - **文書複製**:
    - 一覧／エディタメニュー／コマンドパレットから既存文書（タイトルへ複製ラベル付与、本文・形式・フォルダ・タグ引き継ぎ、`is_pinned = False` 既定）を新規文書として複製できる（オンライン／オフライン両対応）。
- **作業項目**:
  - **Phase 1（SQLite スキーマ v8・ピン留め／ルート直下フィルタ／フォルダ件数サーバ API・OpenAPI 同期）**:
    - `Common.Document`・`Common.Api`・`Server.Storage.Schema`・`Server.Storage`・`Server.Api`・`Server.App`・`docs/api/openapi.yaml` を更新し、スキーママイグレーション（v7→v8）・ピン留め・未分類フィルタ・フォルダ件数 API を実装する。
    - サーバ・共通単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（クライアント ピン留め・フォルダ階層ツリー・文書複製・オフライン整合実装）**:
    - `Client.Api`・`OfflineSync`・`App`・`View`・`I18n`・`browser-bridge.js`・`styles.css` を更新し、ピン留めトグル＆先頭固定・フォルダ階層ツリー UI（件数・開閉・未分類）・文書複製（オンライン／オフライン両対応）・3-way メタデータマージおよびコンパクト CSS を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（実稼働 API テスト・Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `scripts/test-live-api.py` へピン留め・未分類フィルタ・フォルダ件数検証を追加し、`e2e/` へピン留め切替＆並び順・フォルダ階層ツリー開閉＆絞り込み・文書複製（オンライン／オフライン）・360×640 コンパクト表示の E2E テストを追加して既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M51.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 既存 v7 SQLite DB から v8 へ自動移行され、ピン留めによる先頭固定、フォルダ階層ツリー（件数・未分類含む）での絞り込み、およびオンライン／オフライン双方での文書複製が一貫動作することが、`scripts/check.sh`・実稼働 API テスト・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M52: JSON バックアップ復元インポートとフォルダ階層 ZIP 一括エクスポート
- **目的**: 既存の JSON 全件バックアップ出力に対して欠落している復元インポートを実現してバックアップ／リストアの対称性を確立するとともに、フォルダ階層と YAML Frontmatter を保持した汎用 ZIP 一括エクスポートを提供し、他ツール移行・ローカル保管の利便性を高める。
- **前提・制約**:
  - **JSON バックアップ復元インポート**:
    - 既存の `tamatsuzura-backup-*.json`（`version: 1` および M51 `is_pinned` 等を含む後方互換スキーマ）を読み込み、タイトル・本文・形式・フォルダ・タグ・ピン留め状態を維持して一括インポートできる。
    - 不正 JSON・サイズ上限（5 MiB／文書）・件数上限の厳格検証、既存文書との衝突処理選択（新規作成として取り込む／同一タイトル・フォルダ等をスキップ等、仕様を Phase 1 で確定）、共有ホスティング CGI 環境でのプロセス暴発を防ぐ直列／低並列リクエスト制御、サーバ側クォータ（`MAX_DOCUMENTS_PER_USER` / `MAX_USER_STORAGE_BYTES`）到達時の安全な部分成功・中断レポート、進捗表示・キャンセル、およびオフライン環境対応を備える。
  - **フォルダ階層付き ZIP 一括エクスポート**:
    - フォルダ階層をそのままディレクトリ構造へ展開し、YAML Frontmatter（タイトル・タグ・形式・ピン留め・作成/更新日時）付き `.md` / `.txt` ファイル群を単一 ZIP アーカイブとして出力する（全稼働中文書／現在フィルタ条件対象の切替対応）。
    - パストラバーサル防止・OS 予約文字サニタイズ・同一フォルダ内同名ファイル連番化を純粋関数で保証する。
    - 32-bit Wasm メモリ制約および共有ホスティング CGI の実行時間・メモリ制限を踏まえ、クライアント側ストリーミング ZIP 生成 vs サーバ側 ZIP 生成 API のトレードオフを Phase 1 で評価確定する（サーバ API を追加する場合は `docs/api/openapi.yaml` を同期）。
- **作業項目**:
  - **Phase 1（スキーマ・ZIP 生成方式設計と純粋ロジック・単体テスト実装）**:
    - JSON バックアップ復元パーサ／バリデータ、ZIP 向けパスサニタイズ・YAML Frontmatter 生成・同名衝突解決ロジック、および ZIP 生成方式（クライアント／サーバ）を設計・実装し、Haskell / JS 単体テストを追加して `scripts/check.sh` を通過させる。
  - **Phase 2（バックアップ復元インポート UI と ZIP 一括エクスポート UI 実装）**:
    - 復元インポート導線（ファイル選択・衝突ポリシー確認・進捗・キャンセル・結果サマリ）と ZIP 一括エクスポート導線（対象範囲選択・進捗・キャンセル・コンパクト CSS）を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（実稼働 API テスト・Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - サーバ API 追加時は `scripts/test-live-api.py` を拡充し、`e2e/` へ JSON バックアップ出力→復元インポート往復検証（フォルダ・タグ・形式・ピン留め一致・不正ファイル拒否）および ZIP 一括エクスポートのアーカイブ展開検証 E2E テストを追加して既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M52.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 出力した JSON バックアップからフォルダ・タグ・形式・ピン留めを含めて安全に復元インポートでき、フォルダ階層＋Frontmatter 付き ZIP アーカイブを一括エクスポートして正しく展開できることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M53: 保存前差分確認（Diff before Save）と文字単位インライン差分・Side-by-Side 比較
- **目的**: 差分・リビジョン管理の実用性を大幅に高めるため、保存前の未保存変更差分確認、長文日本語段落でも変更箇所が一目で識別できる単語／文字単位インライン差分ハイライト、および広幅向け Side-by-Side（並べて比較）表示・行番号ガター・コンテキスト行数切替を実装する（[backlog.md](./backlog.md) から単語単位差分を取り込み）。
- **前提・制約**:
  - **保存前差分確認（Diff before Save）**:
    - クライアント Wasm に同梱済みの `TamaTsuzura.Common.Diff` を用い、未保存変更がある状態で保存前に「直近保存版 vs 現在の未保存ドラフト」の差分を即時確認できるモーダル／パネルを提供する（オフライン時も利用可能とし、差分確認後にそのまま「この内容で保存」できる導線を備える）。
  - **単語／文字単位インライン差分ハイライト**:
    - `src/common/` に純粋関数として行ペア間の文字／単語レベル差分アルゴリズムを追加し（`hspec` + `QuickCheck` で可逆性・境界を検証）、リビジョン履歴差分・2 版比較・保存前差分・3-way マージ競合ブロックへ適用する。
    - 数 MB 文書や極端に長い単一行での計算量爆発・Wasm OOM を防ぐ文字数／編集距離上限と行単位への安全フォールバックを必ず備える。
  - **Side-by-Side 比較・行番号ガター・コンテキスト行数切替**:
    - 広幅画面向けに Unified / Side-by-Side 表示切替と旧/新行番号ガターを提供し、狭幅モバイル（`< 900px`）およびコンパクト表示では横溢れを防ぐため Unified 表示へ自動フォールバックする。
    - 既存 `Diff.generateDiffWithContext` を活用し、差分表示のコンテキスト行数切替に対応する（SQLite に保存済みの単一リビジョン差分は `defaultContextLines = 3` 固定であるため、切替対象範囲を保存前差分＋2 版比較 API とするか単一リビジョン再構成も含めるかを Phase 1 で確定し、サーバ比較 API へ任意 `context` クエリを追加する場合は `docs/api/openapi.yaml` を同期する）。なお 3-way マージのカスタムマージルール等のさらなる高度化は引き続き [backlog.md](./backlog.md) に残す。
- **作業項目**:
  - **Phase 1（`src/common/` インライン差分エンジンとコンテキスト行数 API 対応）**:
    - `TamaTsuzura.Common.Diff`（または `Common.InlineDiff`）へ文字／単語単位インライン差分アルゴリズムと計算量上限ガードを実装し、`src/common/test/Spec.hs` へ `hspec` + `QuickCheck` テストを追加する。必要に応じサーバ比較 API の `context` クエリ・OpenAPI 同期とテストを実装し、`scripts/check.sh` を通過させる。
  - **Phase 2（保存前差分モーダル・Side-by-Side／Unified 切替・行番号ガター・インライン差分 UI 実装）**:
    - `App.hs`・`View.hs`・`I18n.hs`・`styles.css` を更新し、保存前差分確認モーダル（直接保存導線含む）、Unified / Side-by-Side 切替、行番号ガター、コンテキスト行数切替、および履歴／2 版比較／保存前差分／3-way マージへのインライン差分ハイライト適用とコンパクト CSS を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ保存前差分確認→そのまま保存、日本語長文段落のインライン文字差分ハイライト、広幅 Side-by-Side／行番号／コンテキスト切替、3-way マージのインライン強調、および 360×640 狭幅フォールバックの E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M53.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 保存前に未保存ドラフトと最新版の差分を確認してそのまま保存でき、履歴・2 版比較・保存前差分・3-way マージで日本語を含む細粒度インライン差分と Side-by-Side／行番号／コンテキスト切替が安全・軽快に動作することが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M54: ユーザー設定・ショートカット・マクロ・カーソル位置のマルチ端末サーバ同期
- **目的**: PC とスマートフォンなど複数端末間で執筆環境と直前の執筆位置をシームレスに引き継げるよう、拡張機能設定・カスタムショートカット・キーボードマクロ・文書別カーソル／スクロール位置・端末共通表示設定のサーバ同期 API を整備し、あわせて `DisplaySettings` のユーザー分離とマクロ／ショートカット定義の JSON ファイル入出力を実現する（[backlog.md](./backlog.md) から同期課題 4 件およびマクロ定義入出力を一括取り込み）。
- **前提・制約**:
  - **SQLite スキーママイグレーション（v9・M51 完了前提）・API・セキュリティ・OpenAPI 同期**:
    - `PRAGMA user_version = 9`（`v8→v9` 自動マイグレーション）としてユーザー別設定ストアテーブル（例: `user_preferences`、楽観ロック `version`/`updated_at`・サイズ上限・クォータ保護）および文書別カーソル位置同期用テーブル（または統合設計）を新設し、`GET/PUT /api/auth/preferences` 系 API と `docs/api/openapi.yaml` を整備する。
    - 新規エンドポイントは既存の不変セキュリティ要件（`SessionCsrfAuth` による CSRF 検証、全認証 2xx 応答への `X-TamaTsuzura-User-Id` ヘッダ付与、`Cache-Control: no-store`）に準拠し、新規テーブルは `users(id)` / `documents(id)` に対する `ON DELETE CASCADE`（`tamatsuzura-admin delete-user` および文書完全削除時の孤立データ残留防止）を備える。
    - CGI 環境での不要なプロセス起動・SQLite 書き込み負荷を抑えるため、カーソル位置同期はデバウンス・文書切替／保存／タブ非表示タイミング集約など軽量バッチ送信設計とする。
  - **端末共通設定・端末固有設定・未ログイン表示の責務分離と永続化設計**:
    - モバイル固有の操作設定（スマホ下部操作バー配置・レイアウト密度等）が PC 側へ誤波及しないよう、また未ログイン状態の認証画面・バージョン情報モーダルでのテーマ／レイアウト密度切替および Wasm 起動前の FOUC 防止（既存 M38/M40/M44 E2E 非破壊）を維持するため、① **認証済みユーザー同期設定**（拡張設定・カスタムショートカット・キーボードマクロ・文書別カーソル位置・テーマ／フォント／行間等の共通設定。ユーザー分離・マルチタブ同期・ログアウト時に `clearUserOfflineData` で完全消去）、② **非機密な端末ローカル／起動前 FOUC 用キャッシュおよび端末固有レイアウト設定**（モバイル下部バー配置・レイアウト密度・未ログイン時のテーマ／密度保持）、および ③ 既存 `localStorage("tamatsuzura_display_settings")` からの移行・整理とクライアント IndexedDB スキーマ方針（既存 `user_ext_prefs` 拡張 vs `DB_VERSION = 7` 新ストア）の責務境界を Phase 1 で確定する。
  - **オフライン耐性と定義ファイル入出力**:
    - オフライン時はローカル IndexedDB へ保持し、オンライン復帰時にバージョン／タイムスタンプ比較で安全にマージ同期する（409 競合時も設定消失を起こさない）。
    - キーボードマクロおよびカスタムショートカット定義を JSON ファイルとしてエクスポート／インポート共有できる UI を提供する。
- **作業項目**:
  - **Phase 1（同期仕様設計・SQLite マイグレーション v9・設定／カーソル位置同期 API・OpenAPI 同期）**:
    - 同期対象スキーマ・端末固有／未ログイン表示分離ルール・IndexedDB スキーマ方針・楽観ロック／マージ方針・CGI 通信抑制方針を確定し、サーバ側ストレージ（`v8→v9` 自動移行・`ON DELETE CASCADE`）・API（`SessionCsrfAuth`・`X-TamaTsuzura-User-Id`・`no-store`）・バリデーション・`docs/api/openapi.yaml` とサーバ単体テストを実装して `scripts/check.sh` を通過させる。
  - **Phase 2（クライアント設定の責務分離・設定／拡張／ショートカット／マクロ／カーソル位置のサーバ同期統合）**:
    - `OfflineSync.hs`・`Client.Api`・`App.hs`・`browser-bridge.js` を更新し、認証済みユーザー設定のユーザー分離＆マルチタブ同期・未ログイン／FOUC 防止設定との共存・ログイン／オンライン復帰時の設定＆カーソル位置同期・競合解決・ログアウト時の `clearUserOfflineData` 完全消去を実装し、`scripts/check.sh` を通過させる。
  - **Phase 3（マクロ／ショートカット定義 JSON エクスポート／インポート UI・同期設定 UI 実装）**:
    - マクロ管理モーダル・ショートカットモーダルへ JSON エクスポート／インポート導線を追加し、表示設定／アカウント画面へ同期状態・端末固有分離設定を整備し、`scripts/check.sh` を通過させる。
  - **Phase 4（実稼働 API テスト・Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `scripts/test-live-api.py` へ設定同期 API・楽観ロック・CSRF・所有者分離・削除カスケードテストを追加し、`e2e/` へ 2 ブラウザコンテキスト間での拡張設定・ショートカット・マクロ・カーソル位置・共通表示設定の同期（モバイル固有設定の非汚染・未ログイン画面表示設定の維持含む）、JSON 入出力往復、およびログアウト消去の E2E テストを追加して既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M54.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 既存 v8 SQLite DB から v9 へ自動移行され、同一アカウントで別ブラウザ／別端末からログインした際に拡張設定・カスタムショートカット・キーボードマクロ・文書別カーソル位置・共通表示設定が CSRF／所有者分離／`ON DELETE CASCADE` を満たしつつ安全に同期され、端末固有のモバイル配置および未ログイン画面・FOUC 防止動作が損なわれず、マクロ／ショートカット定義の JSON 入出力と M33 ログアウト全消去が一貫動作することが、`scripts/check.sh`・実稼働 API テスト・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M55: フロントエンド配信最適化（事前圧縮・ハッシュキャッシュバスティング）と Wasm 起動・復旧体験改善
- **目的**: モバイル回線を含む初回起動時間・更新時転送量を大幅に削減し、あわせて Wasm ロード時の進捗可視化・タイムアウト防御・障害時自己復旧 UI を整備する（[backlog.md](./backlog.md) からコンテンツハッシュ付きキャッシュバスティングを取り込み）。
- **前提・制約**:
  - **事前圧縮配信とコンテンツハッシュ付きキャッシュバスティング**:
    - `scripts/build-wasm.sh`・`scripts/build-client.sh`・`scripts/package-deploy.sh` を更新し、`styles.css`・`browser-bridge.js`・`index.js` 等の `esbuild` 一括 minify、静的アセットへのコンテンツハッシュ付与（`index.html` / `sw.js` マニフェスト自動書換）、および `.wasm.br` / `.wasm.gz`（および JS/CSS）事前圧縮アセット生成を実装する。なおハッシュ付きファイル名移行後も、`deploy_assets/setup.sh` が共有ホスティング環境で Node.js 非依存の純粋 bash によりサブディレクトリ `PUBLIC_URL_PATH` 展開および `.tamatsuzura-assets.manifest` を用いた旧ハッシュ・`.br`/`.gz` サイドカーファイルの安全掃除を維持すること。
    - Apache CGI（`deploy_assets/templates/htaccess.in`・`deploy_assets/setup.sh`）および Warp（`TamaTsuzura.Server.Static`）双方で `Accept-Encoding` に応じた事前圧縮配信と、ハッシュ付きアセットへの長期 `Cache-Control: public, max-age=31536000, immutable` を適用する（`index.html`・`sw.js`・`manifest.webmanifest` は `no-cache` 維持）。Apache `.htaccess` は共有ホスティングの制限付き `AllowOverride` 制約（`Options` / `Require` / `MultiViews` 非依存）を守りつつ `mod_rewrite` + `mod_headers` 等で `Content-Encoding`・`Vary: Accept-Encoding`・正しい MIME（`application/wasm` 等）を保証する。
    - `src/client/web/sw.js` のプリキャッシュをファイル単位ハッシュ差分更新へ改善し、旧キャッシュから未変更アセットを引き継ぐことで 1 ファイル変更時の全アセット再ダウンロードを防ぐ（M37 サブディレクトリ移行互換を維持）。
    - 本番 Wasm ビルドでの不要な `Show` インスタンス（`ClientState` / `ClientAction` 等）削減余地およびリンク最適化を検証・適用する（ネイティブ単体テスト `Spec.hs` の `shouldBe` 互換を維持するため `#ifndef WASM` 等で条件分岐する）。
  - **Wasm 起動 UX・耐障害性・自己復旧**:
    - `src/client/web/index.js` の Wasm 取得へダウンロード進捗／起動フェーズ表示、`fetch` タイムアウト、および `response.clone()` 不要化（iOS WebKit ピークメモリ削減）を導入する。なお `.wasm.br` / `.wasm.gz` 圧縮配信時は `Content-Length`（圧縮後サイズ）と `ReadableStream` 読込バイト数（展開後サイズ）が乖離し得るため、100% 超過を防ぐ上限クランプまたは圧縮応答時の不定進捗フォールバックを備える。
    - 起動エラー画面および実行時 Wasm クラッシュ／未捕捉例外時の自己復旧 UI（「再読み込み」「SW 解除＋キャッシュ消去して再起動」「ローカルドラフト保護案内」）と、M38 バージョン情報モーダル内のキャッシュ再構築アクションを提供する。
- **作業項目**:
  - **Phase 1（ビルドパイプラインの minify・コンテンツハッシュ・事前圧縮・Wasm サイズ最適化）**:
    - `scripts/build-wasm.sh`・`scripts/build-client.sh`・`scripts/package-deploy.sh`・`src/client/web/package.json` および必要に応じ `cabal.project.wasm` / Haskell ガードを更新し、ハッシュ付きアセット・事前圧縮ファイル生成とサイズ計測検証を行う。
  - **Phase 2（Warp / Apache 事前圧縮＆`immutable` 配信と `sw.js` 差分キャッシュ更新）**:
    - `TamaTsuzura.Server.Static`・`deploy_assets/templates/htaccess.in`・`deploy_assets/setup.sh`・`src/client/web/sw.js`・`sw.test.mjs` を更新し、サーバ単体テスト・JS テスト・`setup.sh --dry-run` を通過させる。
  - **Phase 3（Wasm 起動進捗・タイムアウト・メモリ削減・自己復旧 UI 実装）**:
    - `src/client/web/index.html`・`index.js`・`messages.js`・`View.hs`・`App.hs`・`I18n.hs`・`styles.css` を更新し、起動進捗表示・タイムアウト・起動／クラッシュ自己復旧 UI・診断モーダルキャッシュ再構築を実装し、`scripts/check.sh` を通過させる。
  - **Phase 4（Playwright E2E・配信検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` および `scripts/test-live-api.py` へ圧縮配信／`immutable` ヘッダ・SW 差分更新・起動復旧フロー検証を追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/DEPLOY.md`・`docs/DEV.md`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/backlog.md`・`docs/project/history/M55.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: コンテンツハッシュ付き minified アセットおよび `.wasm.br`/`.wasm.gz` が Warp・Apache CGI 双方で正しく圧縮＋長期キャッシュ配信され、SW 差分更新・Wasm 起動進捗・タイムアウト・自己復旧 UI が破綻なく動作することが、`scripts/check.sh`・Playwright E2E・`setup.sh --dry-run`・`docs/MANUAL_TESTS.md` で検証できること。

---

## M56: クライアント／CSS 巨大ファイルのモジュール分割リファクタリング
- **目的**: コードベース全体の約 50% を占める巨大 5 ファイル（`App.hs`・`styles.css`・`View.hs`・`browser-bridge.js`・`editor-entry.js`）および肥大化したサーバ認証ストレージを責務別モジュールへ分割し、長期的な保守性・ビルド／レビュー効率・拡張耐性を高める。
- **前提・制約**:
  - **外部振る舞い非変更**: 純粋な構造リファクタリングに徹し、API・SQLite スキーマ・UI 仕様・既存テストの期待挙動を変更しない。
  - **対象モジュールと分割方針**:
    - `src/client/web/styles.css`（7,000 行超）を機能別 CSS モジュール群（`tokens`, `layout`, `auth`, `list`, `editor`, `preview`, `modals`, `mobile` 等）へ分割し、M55 の `esbuild` パイプラインへ統合する。
    - `src/client/web/browser-bridge.js`（3,400 行超）および `src/client/web/editor-entry.js`（3,200 行超）を機能別 ES モジュールへ分割し、`esbuild` バンドルと既存 `*.test.mjs` 全件パスを維持する。
    - `src/client/src-core/TamaTsuzura/Client/View.hs`（5,100 行超）および `TamaTsuzura.Client.App`（12,700 行超）を機能別サブモジュール（`State`, `Action`, `Update/*`, `View/*`）へ分割し、`src/AGENTS.md`・`docs/coding_rules_haskell.md`・`-Wall -Werror`・`hlint` 警告ゼロを厳守する。
    - `src/server/src/TamaTsuzura/Server/Storage/Auth.hs`（2,000 行超）から IPv6/CIDR パーサおよびレート制限ロジックを分離し、`Storage.hs` の重複トランザクション処理を共通化する。
- **作業項目**:
  - **Phase 1（Web フロントエンド CSS / JS のモジュール分割）**:
    - `styles.css`・`browser-bridge.js`・`editor-entry.js` を機能別ファイルへ分割して `esbuild` バンドルへ統合し、サブディレクトリ化に伴うテスト探索パス（`scripts/test.sh` および `src/client/web/package.json`）も整合させて JS 単体テストおよび `scripts/check.sh` を通過させる。
  - **Phase 2（Haskell クライアント `View.hs` / `App.hs` のモジュール分割）**:
    - `TamaTsuzura.Client.View` および `TamaTsuzura.Client.App` を段階的に機能別サブモジュールへ分割し、`tamatsuzura-client.cabal` を更新してネイティブ・Wasm ビルドおよび `scripts/check.sh` を通過させる。
  - **Phase 3（サーバストレージの責務分離）**:
    - `Server/Storage/Auth.hs`・`Server/Storage.hs` の責務分離と重複整理を行い、`src/server/tamatsuzura-server.cabal` を更新して `scripts/check.sh` を通過させる。
  - **Phase 4（全テスト・E2E リグレッション検証・ドキュメント同期・完了アーカイブ）**:
    - 全単体テスト・Wasm ビルド＋サイズ確認・`scripts/test-live-api.sh`・Playwright E2E 全件を無改変パスで検証する。
    - `docs/project/architecture.md`（必要時）・`docs/DEV.md`・`docs/project/history/M56.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: 対象巨大ファイルが責務ごとの見通しの良いモジュール群へ分割され、`-Wall -Werror`・`hlint` 警告ゼロ・Wasm ビルド（サイズ退行なし）・全単体テスト・外部 API テスト・Playwright E2E 全件がリグレッションゼロで通過すること。

---

## M57: GitHub Actions CI ワークフロー整備と自動検証パイプライン構築
- **目的**: push および Pull Request ごとにビルド・単体テスト・静的解析・Wasm ビルド・サイズ監視・API テスト・Playwright E2E・デプロイバンドル構築を自動検証する CI ワークフローを整備し、継続的な品質保証基盤を確立する（[backlog.md](./backlog.md) から取り込み）。
- **前提・制約**:
  - **既存スクリプトの単一ソース活用**: `scripts/check.sh`（または `SKIP_WASM=1` 併用）・`scripts/build-server.sh`・`scripts/build-client.sh`・`scripts/package-deploy.sh`・`scripts/test-live-api.sh`・`scripts/test-live-e2e.sh` を呼び出し、ローカル開発手順と CI 検証手順の二重管理を避ける。
  - **実行効率とセキュリティ**: Stack / Cabal / pnpm / Playwright / Wasm ツールチェーンのキャッシュとジョブ並列化により実用的な実行時間へ収め、ワークフローには最小権限 `permissions`・アクションバージョン固定を適用する。
- **作業項目**:
  - **Phase 1（`.github/workflows/ci.yml` の構築とローカル検証）**:
    - Native Haskell ビルド／テスト／HLint、JS 単体テスト（`pnpm test`）、Wasm クライアントビルド＋`wasm-opt`＋import/export 検証＋サイズサマリ、Warp サーバ起動での外部 API テストおよび Playwright E2E テスト、デプロイバンドル検証（`scripts/build-server.sh` → `scripts/build-client.sh` → `scripts/package-deploy.sh` → 展開・`deploy.conf.example` 複製による仮設定生成・`./setup.sh --dry-run`）を含む `.github/workflows/ci.yml` を作成する。
    - YAML 構文・ワークフロー設定・ローカル実行スクリプト互換を検証する。
  - **Phase 2（ドキュメント同期・完了アーカイブ）**:
    - `docs/DEV.md` へ CI 構成・ジョブ一覧・ローカル再現手順を追記し、`docs/project/backlog.md`・`docs/project/history/M57.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: `.github/workflows/ci.yml` が既存スクリプト群と整合して定義され、Native・JS・Wasm・API・Playwright E2E・デプロイ梱包の自動検証フローおよび運用手順が `docs/DEV.md` に整備されていること。

---

## M58: ブラウザタブタイトルへの開いている文書タイトル表示
- **目的**: ブラウザで複数タブを開いて利用する際にタブのタイトルからどの文書を開いているか一目で判別できるよう、開いている文書の保存済みタイトルおよび未保存状態に応じて `document.title` を動的に更新する。
- **前提・制約**:
  - **表示フォーマットと未保存インジケータ**:
    - 文書を開いているとき（認証済み・`selectedDocument = Just doc` かつ狭幅モバイルの一覧ペイン表示時でないとき、すなわち `currentAppRoute` が `RouteDocument` となる状態と整合）は、`<文書タイトル> - TamaTsuzura` 形式で表示する（タブ幅が狭い場合も文書名が先頭で判別しやすい配置）。
    - 文書タイトルが空の場合は既存 UI カタログ（`msgs.untitledDocument` = `無題`）へ補完し、`無題 - TamaTsuzura` とする。
    - ゴミ箱外の文書に未保存変更がある場合（`isCurrentDocumentDirty` が真）は先頭に `* ` を付与し、`* <文書タイトル> - TamaTsuzura`（無題時は `* 無題 - TamaTsuzura`）と表示する。ゴミ箱内の読み取り専用文書や未変更時は `* ` を付けない。
  - **タイトル反映タイミング（保存済みタイトル基準）**:
    - タブタイトルに用いる文書タイトルは**保存済みタイトル**（`doc.title`）のみとし、タイトル入力欄の編集中（保存前）は入力途中文字列へ書き換えない。タイトル欄を編集して未保存状態になった時点では保存済みタイトルのまま `* ` が付与され、オンライン保存・オフライン保存・リビジョン復元・3-way マージ保存・マルチタブ同期反映等により `selectedDocument` が更新されたタイミングで新しいタイトルへ反映する。
  - **既定タイトルへの復帰**:
    - 未認証（認証確認中・ログイン／新規登録画面）・文書未選択（一覧画面）・ゴミ箱移動／完全削除による選択解除・ログアウト／セッション失効・狭幅モバイルで一覧ペイン（`PaneList`）へ戻ったときは、既定の `TamaTsuzura`（`msgs.appTitle`）へ戻す。
  - **設計・性能・テスト容易性**:
    - クライアント単体で完結し、サーバ API や SQLite スキーマの変更は行わない。
    - `TamaTsuzura.Client.Ffi`（および `BrowserRouter` または `ClientEnv` 経由の依存注入）に `document.title` 更新用 JSFFI を用意し、純粋関数から算出したタイトルを `ClientState` に保持した直近同期済みタイトルと比較して、変化があった場合のみ `updateClient` 末尾の単一同期ポイントから更新する（毎打鍵での不要な DOM 更新を抑止し、ネイティブ単体テストで呼び出し履歴を検証可能とする）。
- **作業項目**:
  - **Phase 1（タブタイトル算出・JSFFI・MVU 同期ロジック実装と単体テスト）**:
    - `TamaTsuzura.Client.Ffi`・`Routing`（または `State` / `ClientEnv`）へ `document.title` 更新用 JSFFI とテスト可能な注入インターフェースを追加する。
    - `TamaTsuzura.Client.State`・`State.Helpers`・`App` へ純粋タイトル算出関数と直近同期済みタイトル管理を追加し、`updateClient` 末尾で変化時のみ `document.title` を同期する（未認証・一覧・狭幅 `PaneList`・文書表示・無題・ゴミ箱文書・未保存 `* ` 付与・保存済みタイトル基準・オフライン保存／復元／マージ／`popstate`／マルチタブ同期／ログアウトを網羅）。
    - `src/client/test/Spec.hs` へ純粋算出ロジックおよび `updateClient` を通じた状態遷移・重複呼び出し抑止の単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ実ブラウザでの `page.title()` 検証（ログイン前 `TamaTsuzura` → 文書オープン `<タイトル> - TamaTsuzura` → 本文／タイトル編集中の `* <保存済みタイトル> - TamaTsuzura`（入力中タイトル非反映確認）→ 保存後の `<新タイトル> - TamaTsuzura` → 無題文書 `無題 - TamaTsuzura` → 狭幅モバイル一覧復帰およびログアウト時の `TamaTsuzura` 復帰）の E2E テストを追加し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M58.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: ブラウザで文書を開いている間は `<保存済み文書タイトル> - TamaTsuzura`（空タイトルは `無題 - TamaTsuzura`、未保存変更あり時は先頭 `* ` 付与、タイトル入力欄編集中は保存済みタイトル維持＋保存完了後に更新）が表示され、未ログイン・文書未選択・狭幅モバイルの一覧画面・ログアウト時は `TamaTsuzura` へ戻ることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M59: Markdown タスクリストのチェックボックス状態視認性向上
- **目的**: Markdown のタスクリスト表示において、チェック済み（`- [x]` / `- [X]`）と未チェック（`- [ ]`）の状態が一目で判別できるよう、ブラウザ既定の `disabled` 退色描画を排した高コントラストなカスタムチェックボックス配色と控えめな完了本文表現を導入する。
- **前提・制約**:
  - **配色とコントラスト方針（グリーン系・WCAG AA 準拠）**:
    - チェック済みチェックボックスは鮮やかなグリーン系塗りつぶし背景＋くっきりとした白チェックマーク、未チェックチェックボックスは明確な枠線＋空背景とし、ライトモード・ダークモード・印刷（`@media print`）・ハイコントラストモード（`forced-colors: active`）のすべてで一目で状態を区別できるコントラストを確保する。
    - プレビューおよびスタンドアロン HTML のチェックボックスは引き続き読み取り専用（`<input type="checkbox" disabled>`）とし、意味構造・アクセシビリティを保ったまま `appearance: none` と純 CSS（`clip-path` ポリゴン、`data:` URI 非依存で厳格 CSP 準拠）によりブラウザ既定の `disabled` 退色を解消する。
  - **完了タスク本文の装飾方針**:
    - チェック済みタスクの本文テキストは**控えめに薄く（トーンダウン）**表示し、**取り消し線（`line-through`）は付与しない**。
    - 親タスクの本文要素のみを明示ラッパー（`.tt-md-task-text`）および直下段落へ限定してスタイル適用し、入れ子になった子リスト（例：完了親タスク配下の未完了子タスク）へ薄色スタイルが波及しないようにする。
  - **適用範囲と組版整合**:
    - **Markdown プレビュー**（横書き・縦書き `vertical-rl`・分割ペイン・ライト／ダーク・文字サイズ連動・印刷）および **スタンドアロン HTML 出力**（横書き・縦書き・OS ダーク・印刷）の双方へ一貫したスタイルを適用する。
    - 編集ペイン（CodeMirror 6）上の生 Markdown 構文ハイライトは変更対象外とし、サーバ API・SQLite スキーマも変更しない。
    - 縦書き表示時はチェックボックス本体を `writing-mode: horizontal-tb`・`vertical-align: middle` で直立中央揃えとし、チェックマークが 90 度回転しないようにする。印刷時は `print-color-adjust: exact` により背景色・チェックマークが白抜き消失しないことを保証する。
- **作業項目**:
  - **Phase 1（Markdown レンダラ・テーマトークン・プレビュー／縦書き／印刷／HTML 出力 CSS 実装と単体テスト）**:
    - `TamaTsuzura.Client.Markdown` の `renderListItem`・`renderHtmlListItem`・`wrapStandaloneHtmlDocument` を更新し、チェック状態クラス（`tt-md-task-item-checked` / `tt-md-task-item-unchecked`、`tt-md-task-box-checked` / `tt-md-task-box-unchecked`）・本文ラッパー（`tt-md-task-text`）・スタンドアロン HTML（横書き／縦書き）用タスクチェックボックス CSS を実装する。
    - `src/client/web/styles/{tokens,preview,writing-modes,macros-print-stats}.css` を更新し、ライト／ダーク（明示・OS 連動）・縦書き・印刷・`forced-colors` 対応スタイルを整備する。
    - `src/client/test/Spec.hs` の既存タスクリスト検証を整合させたうえで M59 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/tests/35-m59-markdown-task-checkbox-visibility.spec.mjs` を追加し、ライト／ダーク・入れ子タスク非波及・`ModeSplit` リアルタイム編集切替・縦書き・印刷エミュレーション・文字サイズ連動・横書き／縦書きスタンドアロン HTML 出力実描画・狭幅 360px レイアウトを実ブラウザ検証し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（MT-71）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M59.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: Markdown プレビュー（横書き・縦書き・ライト／ダーク・印刷）およびスタンドアロン HTML 出力（横書き・縦書き）において、チェック済みタスクがグリーン系塗りつぶし＋白チェック＋取り消し線なしの控えめな本文色（子リスト非波及）で表示され、未チェックタスクがくっきりした枠線＋空背景＋通常本文色で一目で判別できることが、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M60: サイドバー文書行のピン留めアイコン化・重複表示解消と行メニュー導入
- **目的**: サイドバーの文書一覧におけるピン留め状態の冗長な多重表示（「文書左側の色」・「ピン留め」バッジ・「ピン済」ボタンの 3 重変化）を解消するとともに、各文書行の独立した下段アクション行を廃止して右側の行メニュー（`…`）＋ピンアイコンへ集約することで、ピン操作の直感性と 1 画面あたりの文書一覧表示件数を大幅に向上させる。
- **前提・制約**:
  - **ピン留め表示の重複解消とアイコン化**:
    - サイドバー文書一覧の各行から冗長な「ピン留め」テキストバッジ（`.tt-doc-pin-badge`）を削除する。
    - ピン留め状態の可視表現は「カード左側のアクセント枠（`.tt-doc-item-pinned`）」と「メニューアイコン（`…`）の左隣に表示する塗りつぶしピン SVG アイコンボタン（`.tt-doc-pin-btn-active`）」へ整理する。ピンアイコンボタンはクリック／タップで直接ピン解除できるトグルボタンとし、`aria-pressed="true"`・`aria-label`・`title` を付与する。
    - 未ピン留め時はカード右側にメニューアイコン（`…`）のみを配置し、ピンアイコンは表示しない（行の視覚的ノイズと横幅消費を最小化する）。
    - アイコンは外部依存および `data:` URI を使わない純インライン SVG（厳格 CSP 準拠・ライト／ダーク／ハイコントラスト `forced-colors` 対応、`aria-hidden="true"`）で描画し、OS／ブラウザ間の絵文字描画差を排する。
    - クイックスイッチャー（文書検索モーダル）には操作ボタンが存在しないため、既存のピン留めバッジ（`.tt-palette-badge-pinned`）を維持する（インライン SVG ピンアイコンを添えて視覚言語を統一）。エディタツールバーのピン留めボタンも既存ラベル・`aria-pressed` を維持しつつインライン SVG ピンアイコンを添えて統一感を高める。
  - **文書行アクションメニュー（`…`）とカード省スペース化**:
    - 通常文書行の独立した下段アクション行（`.tt-doc-row-actions-active` の下段配置）を廃止し、カード右側に `…` メニューアイコンボタン（`.tt-doc-row-menu-btn`、ピン留め時はその左隣にピンアイコンボタン）を配置する横並び構造とする（HTML5 準拠で `<a>` と兄弟要素を維持し、入れ子インタラクティブ要素を避ける）。
    - `…` メニュー選択時にフローティングメニュー（`.tt-doc-row-menu-panel`）を展開し、内部にアイコン付きで「ピン留め / ピン解除」および「複製」を配置する。メニュー操作後は自動で閉じ、背景クリック・`Escape` キー（モーダル／ショートカット記録中より下位、エディタ内検索パネル・トースト・Zen 解除より上位とし、フォーカスをトリガーボタンへ復元）・ヘッダ／ツールバーメニュー／モーダル開閉・文書切替・タブ切替・別行メニュー開閉・ログアウト／ワークスペースリセット・フィルタ変更や削除等で対象行が `documentSummaries` から消えた場合に確実に閉じる（孤立バックドロップや残留状態を防ぐ）。
    - `.tt-doc-item` のクリッピング防止（メニュー展開時の `overflow: visible`・`z-index` 昇格）および複数行ある場合の先頭行を除く末尾近傍行での上方向展開フォールバック（`.tt-doc-row-menu-up`：1 件のみ表示時は下方向展開して上端見切れを防ぐ）により、スクロール可能な `.tt-doc-list-wrap` 内でもメニューが見切れないようにする。
    - ゴミ箱タブの文書行は従来通りピン／複製メニューを表示せず、「復元」「完全削除」のみを表示する。
    - PC 細ポインタ環境ではカード余白・行間・アイコンボタンサイズをスリム化し、狭幅モバイルのコンパクト表示（360px / 320px）では横溢れゼロ・ボタン `< 40px`、標準密度（`standard`）および粗ポインタではピンアイコンボタン・メニューボタン・メニュー内各項目の 44px タッチターゲットを維持する。
  - **非変更範囲**: サーバ API（`PUT /api/documents/{id}/pin` 等）・SQLite スキーマは変更しない。
- **作業項目**:
  - **Phase 1（ピン／行メニュー状態管理・インライン SVG アイコン・文書行レイアウト／CSS・Escape 優先制御と単体テスト）**:
    - `Client.State`・`Action`・`State.Helpers`・`Update.Display`・`Update.Documents`・`App` へ文書行メニュー開閉状態（`openDocRowMenuId :: !(Maybe DocumentId)`）と開閉／自動クローズ遷移を追加する。
    - `Client.View.Common`（共通インライン SVG アイコン描画ヘルパー）・`Client.View.List`・`Client.View.Editor`・`Client.View.Modals`・`Client.I18n` を更新し、サイドバー行の重複 `.tt-doc-pin-badge` 削除、右側 `…` メニュー＋ピン留め時左隣ピンアイコンボタン配置、メニュー内「ピン留め / ピン解除」「複製」実装、クイックスイッチャー＆ツールバーの視覚統一を行う。
    - `src/client/web/bridge/{toast-escape,mobile-viewport}.js`・`src/client/web/browser-bridge.js`・`src/client/web/editor/shortcuts.js`・`src/client/web/browser-bridge.test.mjs` を更新し、行メニュー展開中の `Escape` 閉鎖・フォーカス復元・優先順位制御を統合する。
    - `src/client/web/styles/{list,navigation-organize,compact-sidebar-chrome}.css` を更新し、横並び省スペースカード・フローティング行メニュー（上方向フォールバック含む）・PC 細ポインタ密度・コンパクト 3 段階＆標準 44px タッチターゲット・ダークモード／`forced-colors` 対応を整備する。
    - `src/client/test/Spec.hs` の既存 M51 検証を新仕様へ整合させるとともに M60 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/tests/29-m51-pin-folder-tree-duplicate.spec.mjs` 等の既存 E2E を新 UI 契約へ整合させるとともに、M60 専用検証（`…` メニュー経由のピン留め／解除・複製、未ピン留め時のピンアイコン非表示、ピン留め時の左側色＋左隣ピンアイコン単発解除・冗長バッジ不在、クイックスイッチャーのピンバッジ維持、最下部行メニュー非見切れ、`Escape`/外側クリック閉鎖、360px/320px コンパクト＆標準 44px・ダークモード、カード高さ短縮確認）を実ブラウザ検証し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（MT-65 更新・MT-72 追加）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M60.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: サイドバー文書一覧で未ピン留め行には右側 `…` メニューのみ、ピン留め行には左側アクセント色とメニュー左隣のピンアイコンボタン（直接解除可・重複「ピン留め」バッジなし）が表示され、メニューからピン留め／解除・複製が実行でき、クイックスイッチャーのピン表示維持・文書行の高さ短縮・PC／モバイル（コンパクト＆標準 44px）の崩れなしが `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M61: サイドバー上部・フィルタ＆フォルダ階層ツリーの折りたたみと一覧表示領域の拡張
- **目的**: PC ブラウザを含む全画面幅で文書一覧サイドバーの上部領域（タブ・検索・詳細フィルタ・フォルダ階層ツリー・一覧ヘッダ）が縦幅を大きく占有して一覧が狭く感じられる課題を解消し、フォルダ絞り込みの重複 UI 整理・PC ブラウザでの既定折りたたみ対応・一覧領域の十分な表示高さ確保を実現する。
- **前提・制約**:
  - **全画面幅（PC ブラウザ含む）での詳細フィルタ＆フォルダ階層ツリー折りたたみと既定折りたたみ**:
    - 従来は狭幅コンパクト時のみ表示していた **絞込** トグルボタン（`.tt-filter-toggle-btn`・適用中件数バッジ `.tt-filter-active-badge`・`aria-expanded`・`aria-controls="tt-list-filter-details"`）を PC ブラウザ広幅および標準密度を含む全画面幅で表示し、既定で折りたたみ状態とする。
    - 折りたたみ中も検索入力欄、適用中件数バッジ（フォルダ・タグ・非既定並び順の件数）、およびフィルタ適用時のサブ行（`.tt-filter-subrow`：折りたたみ時は適用中フォルダ［未分類含む］・タグの可視チップサマリ、「配下フォルダも含む」チェックボックス、ワンタップの **解除** ボタン；非既定並び順は既存どおりバッジ＋展開時セレクトで確認・解除非対象を維持）を常時アクセス可能に保ち、絞り込み中であることを見失わないようにする。
  - **フォルダ絞り込み UI のフォルダ階層ツリー一本化**:
    - `#tt-list-filter-details` 内で機能が重複していたフォルダ選択ドロップダウン（`<select aria-label="フォルダ">`）を削除し、フォルダ絞り込みを折りたたみフォルダ階層ツリー（`role="tree"`：`すべて`・`未分類 (ルート)`・階層フォルダ＋件数）へ一本化する。
    - 残る **タグ**（`<select aria-label="タグ">`）と **並び順**（`<select aria-label="並び順">`）の 2 つのセレクトを 1 行の 2 カラムへ収め、展開時の上部高さを大幅に削減する。
  - **PC ブラウザ向けサイドバー上部クロームのスリム化とスクロール保護**:
    - デスクトップ細ポインタ（`@media (min-width: 900px) and (pointer: fine)`）向けに、サイドバー内のタブ・検索入力・セレクト・一覧ヘッダ（見出し・件数・一括保存・復元/ZIP・クイック切替）の余白と高さをモバイル向け 42px〜44px 前提からデスクトップ適正サイズへ最適化し、一覧ヘッダの不要な 2 行折り返しを抑止する。
    - デスクトップ広幅（`>= 900px`）でフィルタおよびフォルダツリーを展開した際や画面高が低いウィンドウ（例: `1280×720`）でも、`.tt-doc-list-wrap` が極端に潰れないよう適切な最小高さとフォルダツリー上限高およびスクロール連携を確保する。
    - 狭幅モバイルのコンパクト表示（360×640 / 320×568・`chromeHeight <= 165`・横溢れゼロ）および標準密度（`standard`・44px タッチターゲット維持）を損なわない。
  - **非変更範囲**: サーバ API・SQLite スキーマ・`TamaTsuzura.Client.FolderTree` のツリー構築アルゴリズムは変更しない。
- **作業項目**:
  - **Phase 1（フィルタ折りたたみ全幅統一・フォルダドロップダウン廃止・アクティブ条件表示・デスクトップ CSS 最適化と単体テスト）**:
    - `Client.State.Helpers`（`isListFiltersExpanded` の全幅既定折りたたみ統一）・`Client.View.List`（`viewFilterToggleBtn` 全幅表示、重複フォルダ `<select>` 削除とタグ／並び順 1 行化、折りたたみ時の適用中フィルタサマリ表示）・`Client.I18n`（不要文言整理・必要文言追加）・`Client.Update.Display` を更新する。
    - `src/client/web/styles/{list,responsive,compact-sidebar-chrome,navigation-organize}.css` を更新し、2 列セレクト・デスクトップ細ポインタ向けサイドバー上部スリム化・一覧ヘッダ省スペース化・フィルタ展開時の `.tt-doc-list-wrap` 最小高さ保証・コンパクト＆標準 44px 維持を実装する。
    - `src/client/test/Spec.hs` の既存 M39/M51 フィルタ検証を新仕様へ整合させるとともに M61 単体テストを追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/tests/{02,17,29,30}-*.spec.mjs` 等の既存 E2E におけるフィルタ展開・フォルダ選択手順を新 UI 契約（既定折りたたみ＋フォルダ階層ツリー一本化）へ整合させ、M61 専用検証（PC 1280×720 / 1280×800 での既定折りたたみによる文書一覧高さ拡張、展開時のフォルダツリー＋1 行セレクト・重複フォルダ `<select>` 不在、折りたたみ中の適用中バッジ＆サマリ＆解除動作、低画面高での一覧潰れ防止、モバイル 360×640 / 320×568 コンパクト＆標準 44px）を実ブラウザ検証し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（MT-4 / MT-35 / MT-53 / MT-65 更新・MT-73 追加）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M61.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: PC ブラウザ（例: 1280×720 / 1280×800）で初期表示時に詳細フィルタとフォルダ階層ツリーが折りたたまれ、上部クロームのスリム化と合わせて文書一覧の表示領域が大幅に広がり、絞込トグル展開時は重複ドロップダウンなしの 1 行セレクト＋フォルダ階層ツリーで快適に絞り込めること、およびモバイル（コンパクト＆標準 44px）との整合が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M62: 文書ごとの Markdown プレビュー状態ローカル記憶（ブラウザ／PWA 共通・端末設定 ON/OFF 対応）
- **目的**: ブラウザ（通常ブラウザ・PWA 共通）で Markdown 文書を開く際、前回その文書で利用していたプレビュー状態（編集・分割・閲覧）を端末ローカルに記憶・復元できるようにし、閲覧中心の文書と執筆・分割プレビュー中心の文書を行き来したりリロード／再訪問した際の手間をなくす。あわせて端末ローカルの ON/OFF 設定により、スマートフォン PWA 等で「常に編集モードで開く」運用にも切り替えられるようにする。
- **前提・制約**:
  - **保存範囲とサーバ非依存（ローカル完結）**:
    - 記憶対象は Markdown 文書ごとのプレビュー状態（`ModeEdit` / `ModeSplit` / `ModePreview`）とし、**サーバ DB には一切保存しない**（REST API・SQLite スキーマ・M54 マルチ端末サーバ同期ペイロード `UserPreferencesPayload` は変更しない）。
    - クライアント側 IndexedDB のスキーマを `DB_VERSION = 7` へ安全にアップグレード（既存ストアのデータ保持）し、複合主キー `["ownerId", "docId"]` で所有者分離した専用オブジェクトストア `doc_view_modes`（`{ ownerId, docId, viewMode, updatedAt }`・ユーザー上限 500 件 LRU 整理）に永続化する。
  - **ブラウザ・PWA 共通動作と端末ローカル ON/OFF 設定**:
    - `DisplaySettings` の端末固有項目（サーバ同期対象外の 8 項目目・`localStorage` 保存・`scrubSyncedDisplaySettingsToGuest` 維持）として `rememberDocViewMode :: !Bool`（既定 `True`＝記憶する）を追加する。
    - 表示設定バー内の **詳細設定** アコーディオンから、端末ローカル設定として **文書ごとの表示モード記憶**（`記憶する` / `常に編集`）を切り替えられるようにする。通常ブラウザと PWA（`display-mode: standalone`）で共通に動作しつつ、端末・用途ごとに ON/OFF を使い分けられる（iOS ホーム画面追加 PWA は独立ストレージのため Safari 本体と個別設定可能。PC/Android Chrome の PWA は同オリジン `localStorage`/IndexedDB を共有する）。
    - `rememberDocViewMode == False`（常に編集）のときは、文書オープン時に記憶値を適用せず `ModeEdit` で開き、モード切替時も既存の記憶済みレコードを破壊・新規記録しない（再度 ON に戻した際に以前の記憶を復元できる）。
  - **明示切替のみ記録・一時フォールバック非上書き**:
    - 記憶の書き込みは、`rememberDocViewMode == True` かつ Markdown 文書（`FormatMarkdown`）に対してユーザーが明示的にモードを切り替えた操作のみ（モード切替ボタン `SetEditorViewMode`、`Ctrl+Alt+P` / `Cmd+Option+P` トグル `EvtTogglePreview`、コマンドパレットの表示モード切替、縦書き切替に伴うプレビュー自動遷移）で行う。未記憶文書を開いた初期状態や復元自体では書き込まず、LRU 500 件枠の浪費を防ぐ。
    - プレーンテキスト文書（`FormatPlainText`）の表示・形式変更による `ModeEdit` 正規化、および狭幅モバイル（`< 900px`）でのオープンやウィンドウ幅縮小（`ViewportNarrowChanged True` / `ViewportCompactChanged True`）に伴う `ModeSplit` → `ModeEdit` の一時フォールバックでは、IndexedDB 上の記憶値を上書きしない（広幅で再度開いた際や Markdown へ戻した際に元の `ModeSplit` / `ModePreview` 記憶を保持する）。
  - **文書オープン・起動レース・ライフサイクル・マルチタブ整合**:
    - `rememberDocViewMode == True` で Markdown 文書を開いたとき（一覧選択・クイックスイッチャー・ブラウザ戻る／進む `popstate`・URL 直接アクセス／リロード・オフラインキャッシュ起動・ゴミ箱内 Markdown 文書閲覧）は、その文書の記憶モードを復元する（狭幅時は `ModeSplit` のみ一時的に `ModeEdit` 表示）。未記憶文書および新規作成・複製文書は既定の `ModeEdit` で開く。
    - 起動時やディープリンク直接アクセス時に `DocumentLoaded` が IndexedDB `DocViewModesLoaded` より先行するレースに備え、セッション内で手動切替済みの文書を追跡（`viewModeTouchedDocIds` 等）し、未操作の開いている Markdown 文書へ `DocViewModesLoaded` 到着時に安全に遅延適用する（`ModePreview` 復元時はエディタ自動フォーカス抑止・検索パネル整合を維持）。
    - 既存の `doc_cursor_positions` と同様のライフサイクル保護を実装する：オフライン仮 ID（`local-*`）の正規 ID 昇格時キー付け替え、文書完全削除（単体削除・ゴミ箱一括空にする・オフライン `local-*` 削除）時の掃除（ゴミ箱への論理削除時は保持）、明示的ログアウト／全セッション失効／オフラインローカルログアウト時の対象ユーザー全件消去、401 失効／別ユーザー切替時のメモリ状態リセット、および `BroadcastChannel` 経由のマルチタブ間メモリマップ同期（他タブの現在表示中モードは強制変更せず次回オープン時に反映）。
- **作業項目**:
  - **Phase 1（IndexedDB `doc_view_modes`・端末ローカル ON/OFF 設定・MVU 記憶／復元／ライフサイクル実装と単体テスト）**:
    - `src/client/web/bridge/{db,layout-scroll,offline-store}.js`・`src/client/web/browser-bridge.js`・`src/client/web/browser-bridge.test.mjs` を更新し、`DB_VERSION = 7` マイグレーション、`doc_view_modes` の所有者分離 CRUD・LRU 500 件整理・ID 昇格 rename・ユーザー全件消去・マルチタブ通知、`DisplaySettings.rememberDocViewMode` の正規化／ゲストスクラブ維持を実装・単体テストする。
    - `TamaTsuzura.Client.{OfflineSync,State,Action,Ffi,I18n,App}`・`State.Helpers`・`Update/{Display,Documents,Editor,OfflineSync,Auth,Core}`・`View.Chrome` を更新し、端末ローカル設定 UI、文書別記憶マップ管理、明示切替記録、一時フォールバック非上書き、起動時レース遅延適用、`local-*` 昇格／完全削除／ログアウト／マルチタブ整合を実装する。
    - `src/client/test/Spec.hs` へ既存モード切替テストの整合および M62 単体テスト（文書別記憶／未記憶 `ModeEdit`、ON/OFF 切替と非破壊保持、プレーンテキスト／狭幅フォールバック非上書き、起動レース遅延適用、昇格／完全削除／ログアウト／マルチタブ）を追加し、`scripts/check.sh` を通過させる。
  - **Phase 2（Playwright E2E 検証・ドキュメント同期・完了アーカイブ）**:
    - `e2e/` へ M62 専用 E2E テストを追加し、実ブラウザで複数 Markdown 文書ごとの編集／分割／閲覧の記憶・文書切替・リロード／URL 直接アクセス復元、プレーンテキスト経由およびウィンドウ幅縮小→再拡大での `ModeSplit` 記憶非破壊、表示設定 OFF（「常に編集」）切替と再 ON 復元、狭幅モバイル（360px）での編集／閲覧記憶と `ModeSplit` 安全フォールバック、オフライン利用、ログアウト時データ消去を検証し、既存 E2E 全件のリグレッションなしを確認する。
    - `docs/MANUAL_TESTS.md`（PWA インストール起動での確認および iOS／Chrome ストレージ共有差の留意点含む）・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M62.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新し、完了アーカイブする。
- **完了条件**: ブラウザおよび PWA で Markdown 文書ごとに編集・分割・閲覧のプレビュー状態が端末内 IndexedDB へローカル記憶（サーバ DB 非保存）され、文書再オープン・リロード・URL 直接アクセス時に同じ状態で開くこと、プレーンテキスト表示や一時的な狭幅縮小で記憶値が破壊されないこと、端末ローカルの表示設定で ON/OFF を切り替えられること、およびログアウト消去・オフライン仮 ID 昇格・完全削除掃除が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M63: エディタ品質・既存不具合修正とアクセシビリティ改善
- **目的**: 既存機能に残る印刷時の長文欠落・日本語 IME 括弧補完・マルチカーソル不整合・インポート／ゴミ箱／ショートカット／オフライン同期・Markdown パーサ境界の不具合、および WCAG AA コントラスト／タッチターゲット／フォーカス視認性の課題をまとめて解消し、後続機能拡張の土台を整える。
- **前提・制約**:
  - 既存の厳格 CSP（`data:` URI 非依存・インラインスクリプト禁止）、CGI / Warp 両対応、およびモバイルファースト（コンパクト表示時の操作性と標準 44px 維持）を損なわない。
  - `GET /api/tags` への `status` クエリ追加やゴミ箱並び順（`deleted_desc` / `deleted_asc`）追加は既存クライアントに対する後方互換を維持し、`docs/api/openapi.yaml` を同期更新する。
- **作業項目**:
  - **Phase 1（エディタコア・IME 括弧補完・マルチカーソル・Markdown 境界バグ修正）**:
    - 印刷時の 250 ブロック無警告欠落を解消する（`AppCmdPrintDocument` 実行時の全ブロック展開または印刷用全展開、`src/client/web/styles/macros-print-stats.css` の切り詰め通知制御見直し、ツールバー／メニューへの印刷導線追加、`ModeEdit` 長文印刷時の案内整合）。
    - 日本語 IME 入力中／確定直後の括弧自動閉じ・選択範囲囲み挙動を修正し、小説・日本語執筆向けペア（`『』`・`【】`・`〈〉` 等）を追加する（`src/client/web/editor/extensions.js`）。
    - マルチカーソル利用時に独自コマンド（`applyInlineFormat`・`applyLineBlockEdit`・`applyInsertLink`・`applyInsertRuby`・`insertMarkdownSnippet`・括弧補完）が副カーソルを破棄せず全選択範囲へ適用されるよう改修し、ステータスバーへ選択箇所数を表示する。あわせて `insertMarkdownSnippet` へ `isolateHistory.of("full")` を付与して Undo 粒度を統一し、インデントコマンドとショートカットのフォーマット制約を整合させる。
    - Markdown パーサ・折りたたみ・ルビ／傍点挿入の境界バグを修正する（`TamaTsuzura.Client.Markdown` のテーブル末尾エスケープ `\|`・HTML コメント閉じ行後続テキスト消失・空タイトル見出しスラグの `MarkdownFormatter` 整合、`src/client/web/editor-extensions.js` のリスト内インデント済みコードフェンス誤認識、`src/client/web/markdown-edit.js` の複数行／長文選択時の傍点・ルビ挿入安全化）。
  - **Phase 2（インポート・ゴミ箱・ショートカット・拡張・オフライン同期の不整合修正）**:
    - `TamaTsuzura.Client.FileTransfer` の `parseImportErrorObject`（`FromJSON FileImportError`）で JS 側から返却される `fileName` を保持・表示し、複数ファイルインポートの一部失敗時に失敗ファイル名を明示する。
    - `TamaTsuzura.Server.Storage.listTags` および `GET /api/tags` へ `status=active|trashed|all` クエリを追加してゴミ箱タブのタグ絞り込み不整合を解消し、ゴミ箱一覧行の日時表示を `updatedAt` から `deletedAt` へ改めるとともに `deleted_desc` / `deleted_asc` 並び順を追加する（`docs/api/openapi.yaml` 同期）。
    - `Update/Display.hs` の `OpResetTarget` に既存の `findResetConflicts` 連携を復活して衝突確認バナーを提示し、`OpResetAll` に確認ダイアログを追加する。
    - `I18n.hs` の `localizeExtensionSummary` を見直して拡張が返す動的 `ExtensionResult.summary` を活かせるようにし、`TextTransform.normalizeFullwidthAlnum` へコードブロック／URL／行頭字下げ全角空白の保護オプションを追加する。
    - `src/client/web/bridge/offline-store.js` の `persistCursorRecords`（`doc_cursor_positions`）における複数ユーザー利用時の他ユーザーレコード誤エビクションを所有者分離へ修正し、`putDocViewMode` の不要全件走査と併せて `IDBKeyRange` による所有者単位件数判定へ統一する。
    - `Update/OfflineSync.hs` および `Update/Documents.hs` で一時通信エラー時に `navigator.onLine === true` のまま `NetworkOffline` へ固着しないよう状態遷移を是正し、5xx / 429 応答時の指数バックオフ自動再試行と `localStorage` フォールバック同期ロックのリース延長（ハートビート）を実装する。
  - **Phase 3（WCAG AA・アクセシビリティ・CSS トークン整理・E2E 検証と完了アーカイブ）**:
    - `.cm-searchMatch-selected`（`src/client/web/editor-entry.js`）の配色を WCAG AA（コントラスト比 4.5:1 以上）へ修正し、マクロ録画停止ボタン等の 24px 未満タッチターゲットを最低 24px 以上（標準密度では 44px）へ是正する。
    - 折りたたみガターマーカーへ `tabindex="0"`・キーボード（`Enter` / `Space`）操作を追加し、`.tt-input:focus` / `.cm-focused` のダークテーマ時フォーカスリング視認性改善、`role="tablist"` / `role="tree"` の WAI-ARIA・矢印キー補完、本文スキップリンク、`prefers-contrast: more`・`prefers-reduced-motion` のカバー漏れを修正する。
    - `src/client/web/styles/tokens.css` のダークトークン重複を整理し、`tokens.css` および `src/client/web/styles/navigation-organize.css` の `:not([data-theme="light"])`（および `src/client/web/styles/layout.css` の `.tt-toast` OS ダーク対応漏れ）を将来テーマ追加に耐えるセレクタ構造（`:root:is([data-theme="system"], :not([data-theme]))` 相当）へ統一する。
    - Haskell / JS 単体テストおよび Playwright E2E を追加・実行し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M63.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: 対象とした既存不具合・不整合・WCAG AA コントラスト／フォーカス／キーボード操作欠損がすべて解消され、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で回帰なく検証できること。

---

## M64: クライアント描画・IndexedDB・Wasm 起動とサーバ書き込みの性能最適化
- **目的**: 数 MB の長文編集・大量文書キャッシュ・モバイル回線での初回起動・高頻度保存におけるクライアント／サーバ双方の実測ボトルネックを解消し、大容量・長期運用でも軽快な操作感を維持する（[backlog.md](./backlog.md) の並行書き込みロック最適化取り込み）。
- **前提・制約**:
  - 既存のセキュリティ境界（所有者分離・複合主キー `["ownerId", "docId"]`・ログアウト時完全消去・厳格 CSP）および CGI ステートレス設計を維持する。
  - SQLite スキーマ変更および IndexedDB スキーマアップグレード時は既存データの無損失移行と整合性検証・再計算手段を用意する。
- **作業項目**:
  - **Phase 1（クライアント描画・イベント・スクロール同期の最適化）**:
    - `editor-entry.js` の `cursorMoved` 通知を rAF／短時間スロットル化し、矢印キー連打やドラッグ選択時の不要なアプリ全体 VDOM 再構築を抑止する。
    - 検索パネル展開中のマッチ件数算出（`computeSearchStatus`）を文書バージョン単位のキャッシュ＋二分探索 O(log N) へ改め、カーソル移動ごとの最大 10,000 件フルスキャンを廃止する。
    - `src/client/web/bridge/layout-scroll.js` の `collectPreviewSourceBlocks` による毎アニメーションフレームの `querySelectorAll` + `getBoundingClientRect()` を廃止し、プレビュー更新／リサイズ時のみブロック座標テーブルをキャッシュして O(log N) 二分探索で双方向スクロール同期する。
    - `src/client/web/bridge/mobile-viewport.js` の `document.body` 全配下 `MutationObserver` をモーダル専用領域または状態通知へ限定し、non-passive `wheel` リスナーを縦書きプレビュー有効時／プレビュー要素限定へ絞る。
    - `ModeEdit` でアウトライン展開中の 180ms ごと全文 Markdown パースを軽量見出しスキャン＋デバウンス化し、目標文字数設定時の非表示統計ポップオーバー算出も遅延／デバウンス化する。
  - **Phase 2（IndexedDB ストア最適化と Wasm 並列起動・サイズ削減）**:
    - IndexedDB `cached_docs` を軽量メタデータストアと本文ストアへ分離（安全マイグレーション付き）し、一覧取得・LRU タイムスタンプ更新時の全件本文デシリアライズおよび数 MB 本文フル書き換えを廃止する。
    - `offline-store.js`・`draft-storage.js` の全ユーザー別クエリへ `IDBKeyRange` による所有ユーザー範囲走査を適用する。
    - `src/client/web/index.js` の静的トップレベル `import "./editor-bridge.js"` を動的 `import()` へ変更して Wasm ダウンロードと並列化（またはエディタ表示時遅延ロード）し、`src/client/web/build-assets.mjs` でハッシュ付き `.wasm` / コア JS へ `<link rel="preload">` / `<link rel="modulepreload">` ヒントを自動注入する。あわせて `deploy_assets/setup.sh` の `PUBLIC_URL_PATH` 展開処理およびデプロイバンドル検証を同期更新し、サブディレクトリ CGI 配置時にも preload / modulepreload パスが正しく展開されることを保証する。
    - `src/client/src-core/` に残存する不要な `Show` 導出を `#ifndef WASM` で整理し、Wasm バイナリサイズの増加を抑制する。
  - **Phase 3（サーバ書き込みロック短縮・静的配信最適化・計測検証と完了アーカイブ）**:
    - `TamaTsuzura.Server.Storage.Schema` の `userStorageBytesInTx` による `BEGIN IMMEDIATE` 保持中の全 BLOB フルスキャンを廃止し、ユーザー単位の使用バイトカウンタ（稼働中・ゴミ箱別の内訳または文書別サイズ列を保持し M71 のゴミ箱占有量表示でも再スキャン不要とする設計、トランザクション内差分更新＋整合性再計算用管理 CLI サブコマンド付き）へ移行する。
    - `TamaTsuzura.Server.Static` の `canonicalizePath rootDir` を起動時キャッシュして Warp 静的配信のリクエスト毎 I/O を削減する。
    - 大容量文書・多数文書での前後計測、単体テスト・Playwright E2E・Wasm サイズガード確認を行い、`docs/MANUAL_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M64.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: 対象ボトルネック（カーソル移動再描画・分割スクロール毎フレームリフロー・IndexedDB 全件本文読込・Wasm 起動ウォーターフォール・サーバ書込トランザクション内全 BLOB スキャン）が解消・計測確認され、`scripts/check.sh`・Playwright E2E・Wasm サイズガードを通過すること。

---

## M65: 全文検索（FTS5）と高度な横断検索・文書クイックジャンプ強化
- **目的**: 数千文書規模でも高速かつ高精度に文書を探せる SQLite FTS5 全文検索と複数語／複数タグ／スニペット付き横断検索を実現し、あわせてクイックスイッチャー・コマンドパレットからの文書内見出し／行番号ジャンプを整備する（[backlog.md](./backlog.md) 取り込み）。
- **前提・制約**:
  - **FTS5 トークナイザ事前検証ゲート**: `direct-sqlite` および配布ターゲット環境（Ubuntu 22.04 ベース等）の SQLite3 ビルドで FTS5 および `trigram` トークナイザが利用可能かを実装着手前に実測検証し、1〜2 文字の日本語クエリ時の安全なフォールバック（`LIKE` 併用等）を含めて正確な日本語部分一致を保証する。
  - CGI の 1 リクエスト 1 プロセス制約とモバイル狭幅画面での操作性を両立し、API 拡張時は `docs/api/openapi.yaml` を同期更新する。
- **作業項目**:
  - **Phase 1（SQLite FTS5 導入・クエリ表現力強化・オンライン／オフライン検索仕様統一）**:
    - 事前検証ゲート通過後、`documents` と同期する FTS5 仮想テーブル・トリガおよび既存データ再構築マイグレーションを実装する。
    - 横断検索クエリを拡張し、スペース区切り複数語 AND、除外（`-term`）、複数タグ AND/OR 絞り込み（`tags=...&tag_mode=and|or`）、`untagged=true`・形式（`format`）・ピン留め（`pinned=true`）フィルタに対応する。
    - オンライン検索とオフライン検索の対象フィールド（タイトル・本文・フォルダ・タグ）および大文字小文字正規化仕様を統一し、サイドバー検索入力へデバウンス検索を導入する。
  - **Phase 2（検索結果スニペット表示・一致箇所ジャンプ・保存済み検索・プレビュー内検索）**:
    - 検索結果 API／UI に本文一致スニペットと一致件数ハイライトを追加し、結果クリックで文書を開いた際にエディタ内検索へ自動連携して先頭ヒット行へジャンプできるようにする。
    - 頻用する複合フィルタを保存・1 クリック呼び出しできる保存済み検索（スマートビュー、M54 `UserPreferencesPayload` 経由のマルチ端末同期＋ローカル IndexedDB 永続化対象）を追加する。
    - プレビュー専用モード（`ModePreview`）でも文書内検索・ハイライト移動を利用可能にする。
  - **Phase 3（クイックスイッチャー全件カバレッジ・`@` 見出し／`:` 行ジャンプ・E2E・完了アーカイブ）**:
    - クイックスイッチャーがサイドバーの現フィルタや 1 ページ目外の文書を取りこぼさないよう検索連携を強化し、一致文字ハイライトと MRU 履歴の IndexedDB 永続化を追加する。
    - パレットへ `@`（現在文書の見出しジャンプ）、`:`（行番号ジャンプ）、`>`（コマンドモード切替）を導入し、ステータスバーの行・列表示クリックからも行ジャンプ UI（既存 `jumpToSourceLine` 活用）を開けるようにする。
    - 単体テスト・Live API テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M65.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: FTS5 による高速な日本語部分一致検索・複数語／複数タグ／除外検索・スニペット＆一致箇所ジャンプ・プレビュー内検索・パレット `@`/`:` ジャンプおよび行ジャンプ UI がオンライン／オフライン整合を含めて動作し、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M66: 文書一括操作・フォルダ／タグ管理・ZIP／Frontmatter ＆ D&D インポート・テンプレート
- **目的**: 増えた文書の複数選択バッチ整理・フォルダ／タグの一括メンテナンス・ZIP／YAML Frontmatter 往復インポート・ドラッグ＆ドロップ取り込み・文書テンプレートにより、日常の文書整理と外部資産移行を完結させる。
- **前提・制約**:
  - 一括更新系 API はすべて CSRF 検証付き単一 SQLite トランザクションで原子的に実行し、共有ホスティング CGI のタイムアウト・メモリ上限および 32-bit Wasm メモリ制約を超えないようバッチ件数上限・逐次ストリーミング処理を徹底する。
  - ZIP インポートは外部 npm 依存ゼロの軽量デコーダでファイルサイズ・エントリ数・圧縮比（ZIP bomb 対策）・パストラバーサルを厳格検証する。
- **作業項目**:
  - **Phase 1（文書複数選択・バッチ操作 API とフォルダ／タグ管理）**:
    - サーバ側へ `POST /api/documents/batch`（一括フォルダ移動・タグ追加／削除・ピン切替・ゴミ箱移動・復元・完全削除）を追加し、既存のゴミ箱一括直列 HTTP 処理もバッチ API へ置き換える。
    - サイドバーへ複数選択モードと一括操作バー（モバイル狭幅・コンパクト対応）を追加する。
    - フォルダ管理 API/UI（`POST /api/folders/rename` による子孫パス含む一括リネーム、`POST /api/folders/delete` によるルート退避または配下ゴミ箱移動、ツリー行からの配下直接新規作成）およびタグ管理 API/UI（`GET /api/tags` 件数返却、`POST /api/tags/rename` 統合対応、`DELETE /api/tags/{tag}` 一括削除）を実装する（`docs/api/openapi.yaml` 同期）。
  - **Phase 2（ZIP／Frontmatter インポート・ドラッグ＆ドロップ・複数ファイル逐次取込）**:
    - M52 のフォルダ階層＋YAML Frontmatter 付き ZIP エクスポートと対称な ZIP インポート機能（事前プレビュー・重複方針・フォルダ／タグ／ピン／形式の復元・安全クランプ＆ZIP bomb 検証）を実装する。
    - 通常 `.md` インポート時にも任意で YAML Frontmatter のメタデータ復元に対応し、エディタ／サイドバーへの `.md` / `.txt` / `.json` / `.zip` ドラッグ＆ドロップ取り込みを追加する。
    - 既存の複数 `.md`/`.txt` 一括インポートを 1 ファイルずつ逐次読込・送信（32-bit Wasm 省メモリ化）へ改修し、進捗表示・キャンセル・クォータ超過時の早期停止を追加する。
  - **Phase 3（文書テンプレート機能・E2E・完了アーカイブ）**:
    - 文書テンプレートの登録・管理（SQLite 永続化＋オフラインキャッシュ対応の専用フラグまたはテンプレート管理 API）と、`{{date}}`・`{{datetime}}`・`{{title}}` 等の変数展開付き「テンプレートから新規作成」導線（新規作成メニュー＆コマンドパレット）を実装する。
    - 単体テスト・Live API テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M66.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: 複数選択による一括整理、フォルダ／タグのリネーム・統合・削除、ZIP／Frontmatter 往復復元と D&D インポート、およびテンプレート新規作成がオンライン／オフライン整合と安全制約のもと動作し、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M67: Markdown プレビュー・日本語／小説執筆・縦書き・執筆統計・文書間リンクの深化
- **目的**: TamaTsuzura の強みである日本語執筆・小説原稿・Markdown プレビュー体験を大幅に引き上げ、PlainText 縦書きプレビュー・拡張 Markdown 記法・直接タスク切替・章別文字数・文書間リンクを一貫して提供する（[backlog.md](./backlog.md) の `Common.Ruby` 傍点エッジケース取り込み）。
- **前提・制約**:
  - ゼロ外部 CDN・厳格 CSP 準拠を維持し、プレビュー側コードハイライトや拡張 Markdown は純粋 Haskell または既存の軽量ロジックで安全に描画する（`SafeUrl` 検証と XSS 防御を維持）。
  - 既存の縦書き互換制約（[BROWSER_COMPATIBILITY.md](../BROWSER_COMPATIBILITY.md)）との整合を保つ。
- **作業項目**:
  - **Phase 1（PlainText プレビュー解禁・Markdown 拡張・タスク直接トグル・プレビューハイライト）**:
    - 既存の PlainText ルビ・傍点・縦書き HTML レンダラを画面プレビューへ接続し、`FormatPlainText` でも横書き／縦書きプレビュー（および分割プレビュー）を利用可能にする。あわせて M62 の文書別表示モード記憶（`doc_view_modes`）および `FormatPlainText` の `ModeEdit` 強制正規化・関連テスト契約をプレビュー対応へ整合更新する。
    - `TamaTsuzura.Client.Markdown` に YAML Frontmatter の認識（メタデータカード表示または非表示）、CJK 文字間ソフトブレイクの不要半角スペース抑止（＋GFM 改行設定）、脚注（`[^1]`）、コールアウト（`> [!NOTE]` 等）、参照スタイルリンク、動的 `[TOC]`、リンク `title` 属性保持を追加する。
    - プレビュー上のタスクリストチェックボックスをクリックして元 Markdown の `[ ]` / `[x]` を直接トグルできる機能（読み取り専用／ゴミ箱時は従来通り無効）、およびプレビュー・スタンドアロン HTML のコードブロック構文ハイライトを実装する。
  - **Phase 2（日本語・小説組版・エディタ入力補助・ルビエッジケース修正）**:
    - `splitTateChuYoko` を全角 `！？` / `！！` / `？？` / `？！` および 1 桁半角数字へ拡張し、ライブ縦書き CSS に `text-align: justify`・`line-break: strict`・段落字下げオプション、スタンドアロン縦書き HTML にマウスホイール横スクロール補助と印刷時タイトル出力を追加する。
    - CodeMirror 側へルビ・傍点のシンタックスハイライト＆閉じ忘れ／長文親文字のインライン注意表示、スマートペースト（選択テキストへの URL ペースト自動リンク化・TSV の Markdown テーブル化）、Markdown テーブル編集支援（挿入・Tab セル移動・行／列操作）、タスクリスト完了状態（`[ ]` ↔ `[x]`）切替ショートカット（既存の書式切替 `ScChecklist` とは別操作）、番号付きリスト自動リナンバリングを追加する。
    - `TamaTsuzura.Common.Ruby.normalizeRubyText` の傍点内ネスト記法・バッククォート隣接時の非べき等エッジケース（[backlog.md](./backlog.md) 記載）を修正する。
  - **Phase 3（執筆統計精度向上・形式変換エクスポート改善・文書間リンク／バックリンク）**:
    - `TamaTsuzura.Client.EditorBridge.computeWritingStats` で Markdown 記法・URL・HTML コメントを除外した実本文文字数を算出し、アウトライン見出し（章・節）ごとの文字数表示、選択範囲の原稿用紙換算、漢字率／会話文比率、読了速度設定を追加する。
    - 形式変換エクスポートモーダルへ変換結果プレビュー、投稿サイト固有制限（小説家になろうのルビ文字数上限等）警告、HTML 形式の `text/html` リッチテキストコピー、前回選択オプション永続化、`renderBlocksAsNovelPlainText` のコード内 `《` エスケープ保護を追加する。
    - 文書間リンク（`[[文書タイトル]]` 補完・アプリ内 `/documents/<id>` の SPA 遷移）およびメタデータ／サブパネルでのバックリンク一覧表示（サーバ側リンク索引／`GET /api/documents/{id}/backlinks` API＋オフラインキャッシュ内フォールバック）を実装する。
  - **Phase 4（Playwright E2E・ドキュメント同期・完了アーカイブ）**:
    - 単体テスト・QuickCheck プロパティテスト・Live API テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M67.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: PlainText 縦書きプレビュー、YAML Frontmatter・脚注・コールアウト・タスク直接トグル・コードハイライト、縦書き組版＆スマートペースト＆テーブル支援、正確な執筆統計＆章別文字数、形式変換プレビュー＆リッチコピー、および文書間リンク／バックリンクが `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M68: リビジョン履歴・ドラフト管理・3-way マージの高度化
- **目的**: 長期執筆やマルチ端末編集において、目的の過去版を素早く見つけて安全に再利用でき、書きかけドラフトの見落としや複雑な競合解決の負荷を減らす（[backlog.md](./backlog.md) の競合解決 UI 改善項目取り込み）。
- **前提・制約**:
  - [REQUIREMENTS.md](../REQUIREMENTS.md) の「明示的保存によるリビジョン確定」を既定モデルとして厳守し、自動保存系オプションを設ける場合も明示的オプトインかつ履歴を不必要に肥大化させない設計とする。
  - 共有ホスティング CGI での再構成負荷を抑える既存方針（[features.md](./features.md)）との整合を保ち、`GET /api/documents/{id}/revisions/{revision}` は `context` 未指定または既定 `3` のときは従来通り保存済み `diff` を無再構成で返す高速パスを維持し、明示的に別コンテキスト行数（`0..50`）を指定された場合のみチェックポイントから再構成する。
  - SQLite スキーマ拡張・API 変更は後方互換を維持し、`docs/api/openapi.yaml` を同期更新する。
- **作業項目**:
  - **Phase 1（リビジョンメモ・名前付きスナップショット・変更量サマリ・過去版フォーク）**:
    - `document_revisions` へ任意メモ（`note`）・名前付きスナップショットラベル（`snapshot_label`）・変更行数（`added_lines` / `removed_lines`）を追加し、保存前差分モーダルおよび履歴パネルからメモ／ラベル付与と名前付き版フィルタを行えるようにする。
    - 履歴パネルへ過去版の別文書複製（フォーク）・エクスポート／コピー、履歴キーワード検索、現在編集中の未保存ドラフトと過去版の直接比較、および単一リビジョン詳細 API（`GET /api/documents/{id}/revisions/{revision}`）の任意 `context` 行数切替（`context` 未指定／`3` 時の無再構成高速パス維持）を追加する。
  - **Phase 2（ドラフトセンター・3-way マージ UI 強化・完全バックアップ選択肢）**:
    - 全フォルダ・ページ横断で未保存ローカルドラフトおよび未同期保存キューを一望・確認・一括同期・破棄できる「ドラフトセンター」モーダルを追加する。
    - 3-way マージモーダルのカスタム編集欄を拡張し、マージ結果全文の事前差分プレビュー、共通祖先（Base）からの双方変更対比、キーボード操作（次競合移動・採用切替）、および解決結果の別名文書保存導線を追加する（[backlog.md](./backlog.md) の競合解決 UI 高度化の一部取り込み）。
    - オプトインのアイドル自動保存設定（または履歴を汚さない下書き退避運用）と、ゴミ箱・リビジョン履歴を含めた完全バックアップ出力オプションを検討・実装する。
  - **Phase 3（Playwright E2E・ドキュメント同期・完了アーカイブ）**:
    - 単体テスト・Live API テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M68.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: リビジョンメモ・名前付きスナップショット・変更行数表示・過去版フォーク・ドラフトセンターおよび強化された 3-way マージモーダルがオンライン／オフライン整合を保って動作し、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M69: Haskell 拡張機構 v2・同梱拡張拡充・マクロ＆ショートカット強化
- **目的**: TamaTsuzura のコアコンセプトである Haskell 拡張の表現力と実用カタログを飛躍的に広げ、キーボードマクロ・ショートカット管理をパワーユーザーの日常自動化に耐える水準へ仕上げる。
- **前提・制約**:
  - `src/extension-api/` の純粋値型ベース疎結合境界を維持し、将来の外部 `.wasm` 動的ロード／Web Worker 分離（[backlog.md](./backlog.md)）へ後方互換で移行できる設計とする。
  - 拡張設定・マクロ・ショートカットの新規フィールドは M54 マルチ端末サーバ同期および JSON 入出力と後方互換を保つ。
- **作業項目**:
  - **Phase 1（新規同梱拡張の追加と拡張クイックバー改善）**:
    - 同梱拡張として `japanese-manuscript-formatter`（行頭一字下げ付与／解除・三点リーダー／ダッシュ偶数化・`！？` 後全角アキ・句読点統一）、`markdown-table-tools`（全角幅考慮の GFM テーブル列揃え・CSV/TSV 相互変換）、`markdown-structure-tools`（見出しレベル一括昇降・参照リンク変換・Markdown 記法除去）を追加する。
    - 拡張クイックバーの「各拡張先頭 1 コマンド固定（`take 1`）」制約を解消し、ユーザーが任意の拡張コマンドをピン留め・並び替えできるようにする。
  - **Phase 2（`ExtensionApi` v2：メタデータ・保存前フック・校正診断・対話パラメータ）**:
    - `ExtensionContext` / `ExtensionResult` を拡張し、文書メタデータ（タイトル・フォルダ・タグ）の参照／変更（Frontmatter 双方向同期等）、保存前フック（Format on Save 等のオプトイン自動実行）、および型付き・実行時対話パラメータ入力（`Bool` トグル・`Int` 範囲・自由入力）をサポートする。
    - 診断プロトコル（範囲・重要度・メッセージ・修正候補）と校正結果パネル／CodeMirror 波線ハイライト／Quick Fix を導入し、同梱校正拡張 `japanese-prose-lint`（表記揺れ・文末連続・括弧対応漏れ・ら抜き言葉・長文警告等）を実装する。
  - **Phase 3（キーボードマクロ＆ショートカット管理の高度化・E2E・完了アーカイブ）**:
    - マクロ管理モーダルで全ステップ閲覧（先頭 8 件制限撤廃）・日本語ステップラベル化・ステップ削除／並び替え・スロット複製・削除確認・再生中断に対応し、`ShortcutTarget` へ `TargetMacroSlot` を追加して任意スロットへの直接ショートカット割り当てを可能にする。あわせて検索クエリ・置換・拡張パラメータのスナップショット記録および行移動／行複製の録画に対応する。
    - ショートカットモーダルへ検索・キー逆引き・変更済みフィルタを追加し、新規作成・縦書き・保存前差分・サイドバー開閉・全折畳／展開・履歴／整理開閉等を割り当て対象へ拡充する。さらに狭幅タッチ端末でも外部キーボード利用時はカスタマイズを許可する。
    - 単体テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`（`UserPreferencesPayload` 同期フィールド拡張）・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M69.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: 新規同梱拡張群・拡張クイックバーピン留め・`ExtensionApi` v2（メタデータ／保存前フック／日本語校正診断／対話入力）・マクロ編集＆スロット直接ショートカット・ショートカット検索が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M70: モバイル片手操作・テーマ拡充・多言語化 (i18n)
- **目的**: モバイルファースト体験の残課題である文書一覧側の片手操作最適化とメニュー構造化を完了し、長文執筆向け追加テーマおよび日英 UI 言語切替を実現する（[backlog.md](./backlog.md) の片手操作最適化・多言語化 2 件取り込み）。
- **前提・制約**:
  - 既存のレイアウト密度（自動／標準 44px／コンパクト）および M54 マルチ端末同期（`SyncedDisplaySettings`）・ゲスト表示設定（FOUC 防止）と後方互換を維持する。
  - テーマ追加時は M63 で整理した `tokens.css` 構造に基づき、印刷（`@media print`）および `forced-colors: active` との整合を検証する。
- **作業項目**:
  - **Phase 1（文書一覧サイドバー片手操作とモバイルメニュー／モーダル最適化）**:
    - 狭幅モバイルの文書一覧画面へ片手操作向け下部操作バー（新規作成・メニュー・通常／ゴミ箱タブ・検索／絞込・クイック切替等）および左右利き手配置切替を導入する（[backlog.md](./backlog.md) 取り込み）。
    - エディタの「その他 (`…`)」オーバーフローメニュー（約 20 項目）をカテゴリ見出し・区切り線で構造化し、モバイル詳細設定のシート化、ソフトキーボード展開時下部ドックからのプレビュー／検索アクセス改善、およびタッチ端末モーダル起動時の自動キーボード誤起動抑止を実装する。
  - **Phase 2（セピア／和紙調・ハイコントラストテーマと文字サイズ拡充）**:
    - 配色テーマへ **セピア（和紙調）** および **ハイコントラスト** を追加し、文字サイズへ XL（20px / 22px）を追加する（`Common/Preferences.hs`・`OfflineSync.hs`・`docs/api/openapi.yaml` 同期）。
    - エディタ・プレビュー・差分・コードハイライト・チェックボックスの全トークンで WCAG AA（ハイコントラストは AAA 相当）コントラストを検証する。
  - **Phase 3（多言語化対応：英語 UI・動的切替・残存直書き文言解消と完了アーカイブ）**:
    - 英語メッセージカタログ（`enMessages`）と複数形・語順対応フォーマッタを実装し、`DisplaySettings.locale`（自動／日本語／英語、M54 `SyncedDisplaySettings` 同期対象かつ起動画面 `src/client/web/messages.js` 連動のためゲスト `localStorage` にも保持）による動的切替と `<html lang>` 同期を整備する（[backlog.md](./backlog.md) 取り込み）。
    - `src/client/web/editor/{extensions,macro-runner}.js`・`src/extension-api/src/TamaTsuzura/ExtensionApi.hs`・`src/client/src-core/TamaTsuzura/Client/View/{Editor,List}.hs` 等に残存する直書き日本語／英語文言・全角括弧連結を解消する。
    - 単体テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/history/M70.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: モバイル文書一覧の片手下部操作と構造化メニュー、セピア／ハイコントラストテーマ＋XL 文字サイズ、および日英 UI 言語切替（直書き文言ゼロ）が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M71: アカウント・ストレージ可視化・ゴミ箱自動削除・読み取り専用公開共有
- **目的**: ユーザーが自身のストレージ消費やログイン中端末を安全に管理でき、ゴミ箱の自動整理や執筆物の安全な読み取り専用共有までアプリ内で完結できるようにする。
- **前提・制約**:
  - すべての新機能は CGI 互換の完全ステートレス設計（SQLite 永続化）とし、公開共有リンクは未認証アクセス境界を厳格に限定（読み取り専用・他文書および非公開メタデータ非露出・`Cache-Control` / `Referrer-Policy` / 厳格 CSP 準拠）する。
  - アカウント削除・セッション失効・公開設定変更には CSRF 検証（退会はパスワード再認証も必須）を強制する。
- **作業項目**:
  - **Phase 1（ストレージ使用量・クォータ可視化とゴミ箱自動期限削除）**:
    - M64 の使用量カウンタを活用し、`GET /api/auth/storage-usage`（稼働中文書数・ゴミ箱文書数・上限・総使用量・ゴミ箱占有量・容量上限）を実装し、アカウント設定モーダルへ進捗バー・80% 警告・文書別リビジョン上限表示および IndexedDB ローカルキャッシュ使用量表示／手動クリアボタンを追加する。
    - ゴミ箱の自動期限削除（ユーザー別保持期間設定：無効／7／30／90 日等、一覧での残り日数表示、CGI 互換の遅延パージ＋管理 CLI 連動）を実装する。
  - **Phase 2（アクティブセッション管理とセルフサービス退会）**:
    - `sessions` テーブルへ公開用 `session_id`・User-Agent 要約・作成／最終アクセス元 IP を追加し、`GET /api/auth/sessions`・`DELETE /api/auth/sessions/{sessionId}` および「現在の端末以外をすべてサインアウト」UI を実装する。
    - オフライン時でもアカウント設定モーダルのローカル設定・プロフィール閲覧を可能にし、パスワード再認証付きのセルフサービスアカウント削除（`DELETE /api/auth/account`）を追加する。
  - **Phase 3（読み取り専用公開リンク共有・E2E・完了アーカイブ）**:
    - ランダム高エントロピートークン・有効期限・任意パスコード（ブルートフォース防御用レート制限付き）・公開停止／トークン再発行を備えた読み取り専用共有テーブル・API（`POST/DELETE /api/documents/{id}/share`・公開閲覧エンドポイント）および共有管理モーダル・公開閲覧ビュー（横書き／縦書きプレビュー対応）を実装する。あわせて公開閲覧ルート（例: `/shared/<token>`）向けに `deploy_assets/templates/htaccess.in`・`TamaTsuzura.Server.Static`・`src/client/web/sw.js`（公開 API 応答の非キャッシュ・ナビゲーション整合）を同期更新する。
    - 単体テスト・Live API テスト・Playwright E2E を追加し、`docs/api/openapi.yaml`・`docs/DEPLOY.md`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/history/M71.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: ストレージ使用量＆ゴミ箱自動削除、セッション一覧＆個別失効、セルフサービス退会、および読み取り専用公開リンク共有が CGI / Warp 双方で安全に動作し、`scripts/check.sh`・Live API・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M72: セルフホスト運用強化・CI クロスブラウザ／実 CGI 検証・テスト／状態管理リファクタリング
- **目的**: セルフホスト長期運用の管理性・セキュリティ・観測性を完成させるとともに、実 CGI・クロスブラウザ CI 検証と巨大テスト／状態管理モジュールの構造改善によって中長期の開発速度と品質を担保する（[backlog.md](./backlog.md) の Warp 接続プール取り込み）。
- **前提・制約**:
  - 既存の機能仕様・外部 API 契約・CGI デプロイ手順を破壊しないリファクタリング・運用拡充とする。
  - CI 実行時間の過度な膨張を避けるため、クロスブラウザ E2E は重点スモークスイートとフル実行（定期／手動トリガ等）を適切に設計する。
- **作業項目**:
  - **Phase 1（セルフホスト運用・管理 CLI・セキュリティ・Warp 接続プール）**:
    - `tamatsuzura-admin` へ `wal-checkpoint`・`vacuum`・`integrity-check`・`db-info`（DB/WAL サイズ・ユーザー別使用量・期限切れセッション数）・`revoke-sessions --username <name>` および `deploy_assets/` の定期メンテ用 cron サンプルを追加する。
    - `deploy_assets/setup.sh` の `.htaccess` HTTPS リダイレクトにおける `TRUSTED_PROXIES` 整合、`Middleware.hs` / `htaccess.in` への `Cross-Origin-Opener-Policy` / `Cross-Origin-Resource-Policy` ヘッダおよび `icons/*` キャッシュ制御追加、CI サーババイナリの配布ターゲット glibc 整合を確認・整備する。
    - Warp 常駐モードへ SQLite 接続プール（[backlog.md](./backlog.md) 取り込み）・構造化アクセス／エラーログ・グレースフルシャットダウン設定を導入する。
  - **Phase 2（CI の実 CGI 検証・クロスブラウザ E2E・Lint／ロックファイル整備）**:
    - GitHub Actions CI に `tamatsuzura-cgi` 実起動（CGI/1.1 環境変数）および Apache `.htaccess` ルーティング／サイドカー圧縮／秘匿ファイル遮断の自動検証ジョブを追加する。
    - Playwright へ WebKit / Firefox の主要スモーク E2E（Safari/iOS 既知回避策・縦書き・オフライン・認証等）を追加し、`e2e/` へロックファイルを導入（`.gitignore` の `e2e/package-lock.json` 整合または `pnpm` ロックファイル統一を含む）するとともに、`.github/workflows/ci.yml` の JS 単体テスト二重実行を解消する。
    - `scripts/lint.sh` または CI へ JS/CSS/Shell（ShellCheck）・OpenAPI スキーマ検証を統合する。
  - **Phase 3（巨大テスト・状態管理モジュール分割リファクタリングと完了アーカイブ）**:
    - `src/client/test/Spec.hs`（22,385 行）をドメイン別テストモジュール（Auth / Documents / Editor / Markdown / OfflineSync / Revisions / Extensions / Macros / Shortcuts / BackupZip 等）へ分割し、コンパイル速度と保守性を改善する。
    - `ClientState`（178 フィールド）および `ClientAction`（361 コンストラクタ）をドメイン別サブステート／サブアクションへ段階的に再編し、アクション分類器（`mayAffectPreview`・`mayAffectWritingStats` 等）の書き漏れリスクを型構造で低減する。
    - `scripts/check.sh`・Playwright E2E・`docs/DEPLOY.md`・`docs/DEV.md`・`docs/MANUAL_TESTS.md`・`docs/project/architecture.md`・`docs/project/backlog.md`・`docs/project/history/M72.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新する。
- **完了条件**: 拡張された `tamatsuzura-admin`・セキュリティヘッダ・Warp 接続プール＆構造化ログ、CI での実 CGI 検証・WebKit/Firefox スモーク E2E・追加 Lint、および `Spec.hs` / `ClientState` / `ClientAction` の分割リファクタリングが全既存テスト無回帰で完了し、`scripts/check.sh`・CI・`docs/MANUAL_TESTS.md` で検証できること。

---

## M73: 文書ダイレクト起動の高速化（一覧遅延ロード・先行プリフェッチ・SWR・PWA 復帰最適化）
- **目的**: スマートフォン端末等において、個別文書 URL（`/documents/<id>`）を直接開いた場合や PWA がメモリ不足で破棄された後に再アクティブ化された場合に、文書一覧の API 取得・IndexedDB 全件走査・DOM 構築を経由せず対象文書を最速で開いて編集開始できるようにする。
- **前提・制約**:
  - **PC 2 ペイン構成と VDOM スロット不変条件の維持**: デスクトップ広幅（`>= 900px`）の 2 ペイン UI およびサイドバー折りたたみ機能は維持する。非表示時（モバイル `PaneEditor` 表示時・PC サイドバー折りたたみ時・Zen モード時）は文書一覧ペインの VDOM 構築および一覧系 API 呼び出しを行わず、`H.div_ [ HP.class_ "tt-slot-empty" ] []` プレースホルダで `.tt-shell` 内の `viewEditorPane` 子インデックスを不変に保ち CodeMirror 6 の再マウントおよび Undo 履歴／IME 変換状態破壊を防ぐ。PC 2 ペイン展開時も対象文書を最優先で表示・編集可能にしてから一覧系データをバックグラウンド遅延取得する。
  - **セキュリティ境界とデータ保護の厳守**:
    - Wasm 起動中の JS 先行プリフェッチは同一オリジン `credentials: "same-origin"`・`cache: "no-store"` の `GET`（`/api/auth/me`・`/api/documents/<id>`）に限定し、`X-TamaTsuzura-User-Id` 応答ヘッダを保持・照合して単回消費（one-shot）する。公開共有ルート（`/shared/<token>`）・不正パス・オフライン時（`navigator.onLine === false`）・仮 ID（`local-*`）・クロスオリジン API 設定時は発火させず、認証失敗（`401`）や別ユーザーセッション検知時は即座に破棄する。
    - キャッシュ済み文書の即時表示（Stale-While-Revalidate: SWR）は、有効期限内の `CachedAuthProfile`（IndexedDB `auth_profile` ストア）と所有者一致（`ownerId`）のローカルレコードのみを対象とする。裏検証の `GET /api/auth/me` で `401` または別ユーザーを検知した場合は、既存の多層防御境界（M33）に従い未保存ドラフト／未同期キューを誤消去せず即座にエディタリセット・`cancelPendingLocalWrites`・`clearUserCachedDocs`・`deleteCachedAuthProfile`・同期表示設定のゲスト基準スクラブ（`resetSyncedDisplayToBaseline`）・認証画面遷移を行う。
    - SWR 先行表示中に同一ユーザーで `AuthAuthenticated` 昇格または通信不能による `AuthOfflineCached` 降格を行う際は、`selectedDocument`・`draft`・`canUndo`・CodeMirror 状態を破壊せず非破壊に引き継ぐ。既存ローカル `pendingSaves` がある対象文書は `applyPendingSaveToDocument` を重畳して旧サーバ応答での上書きを防ぎ、認証確定後の通常同期へ渡す。
    - SWR 先行表示中にサーバ側で新リビジョン・削除・ゴミ箱移動を検知した場合、ローカル未編集（クリーン）なら最新状態へ安全に同期し、編集開始済み（ダーティ）なら入力を決して上書きせずドラフト保護・更新／競合通知（404 時は既存 `orphanedDrafts` 孤立ドラフト救出、ゴミ箱移動時は退避・通知）へ繋ぐ。また `AuthAuthenticated`（CSRF トークン）未確定の間は、オンライン保存だけでなくピン留め・ゴミ箱移動・複製・共有設定・過去版復元等の全 CSRF 必須状態変更操作を安全に抑止／待機させる。
    - 実運用での UX 評価に応じて将来的に SWR 無効化（サーバ確認後表示）や設定切替へ移行できるよう、キャッシュ先行表示パスを他起動処理から疎結合に分離して実装する（再検討トリガは [backlog.md](./backlog.md) へ記録）。
  - **PWA 限定復元と通常ブラウザ複数タブ非干渉**: ルート（`/`）再起動時の「前回閲覧文書の自動ダイレクト復元」は **PWA スタンドアロンモード限定** とし、記録・参照の双方を PWA コンテキスト（同一アプリベースパス・所有者分離）に閉じることで、通常ブラウザで複数タブを開いている際に他タブの閲覧履歴が別タブの URL・表示状態へ干渉しないことを保証する。起動時オープン優先順位は **明示的 `/documents/<id>` URL > PWA スタンドアロン最終閲覧文書 > 既存 `maybeAutoOpenLatestDraft`（最新未保存ドラフト）** とする。
  - 既存の CGI 1 リクエスト 1 プロセス制約・厳格 CSP / Trusted Types・オフライン同期・API 契約（後方互換）を維持し、CGI 環境での起動時同時プロセス数削減（初期クリティカルパスの最小リクエスト化）を重視する。
- **作業項目**:
  - **Phase 1（文書ファースト起動パイプライン・一覧完全遅延ロード・非表示時 VDOM 未構築・単一キー IDB 読込）**:
    - `src/client/web/bridge/{offline-store,draft-storage}.js` および Haskell 側 FFI（`OfflineSync` / `DraftStorage`）へ、対象文書 1 件分だけのローカル状態（キャッシュ文書・未保存ドラフト・未同期保存キュー・競合・カーソル位置・表示モード記憶）を全件走査なしで取得するポイントルックアップ API を追加する。
    - `View.hs` 等を改修し、モバイル `PaneEditor` 表示時・PC サイドバー折りたたみ時・Zen モード時は `viewListPane` を構築せず `H.div_ [ HP.class_ "tt-slot-empty" ] []` プレースホルダで `.tt-shell` の子インデックスを不変に保つ。あわせて初期ルートが個別文書（`/documents/<id>`）の場合は起動直後から `PaneEditor` を初期表示し、初期ビューポート判定（`isNarrowViewport`）・折りたたみ設定（`sidebarCollapsed`）確定前の一時的な一覧ペイン露出・マウントを防ぐ。
    - `loadAuthenticatedWorkspace` / `loadOfflineWorkspace` および初期起動合流ロジックを再編し、対象文書がある場合は一覧・付随系 API（`GET /api/documents`・`GET /api/tags`・`GET /api/folders`・`GET /api/templates`・`GET /api/auth/preferences`・`GET /api/auth/preferences/cursors`・`GET /api/auth/storage-usage`・他文書ドラフトプローブ・認証済み起動クリティカルパス上の `GET /api/health`）および IDB 全件走査の 4 重バリア待ちを初期クリティカルパスから外し、対象文書 1 件のオープンを最優先実行する。なお、未認証（`401`）確定時やログアウト後の認証画面遷移時は `GET /api/health` を確実に取得して `registrationEnabled`（新規登録無効化設定）を正しく反映する。
    - 一覧・タグ・フォルダ・テンプレート・全オフラインストアの遅延ロード状態管理を導入し、以下すべての依存導線でオンデマンド取得されるようにする：モバイル「一覧へ戻る」・PC サイドバー展開（および PC 2 ペイン展開状態での文書表示完了後）・Zen モード解除や狭幅 `< 900px` → 広幅 `>= 900px` リサイズ／回転時のサイドバー再可視化・クイックスイッチャー・コマンドパレット（テンプレート一覧）・メタデータ補完パネル・プレビュー内 `[[文書タイトル]]` クリック解決＆`[[Wiki リンク]]` 補完・テンプレート／ZIP バックアップモーダル・ドラフトセンター。
    - 遅延ロード時のデータ消失・同期漏れ防止として、`RequestLogout` 実行時に全オフラインストアが未読込であれば IndexedDB の残存ドラフト／未同期保存／競合を事前確認（または確認ダイアログ保護）してからログアウトし、さらに文書表示完了後のアイドル／バックグラウンドで設定同期および軽量な他文書未同期キュー確認・自動同期を行う。
  - **Phase 2（Wasm 起動中 JS 先行プリフェッチ・認証／文書並列取得・SWR 即時表示・PWA 限定最終閲覧文書復元）**:
    - `src/client/web/index.js`（プリフェッチ補助処理は `browser-bridge.js` 配下統合または `src/client/web/build-assets.mjs` のハッシュ置換・`modulepreload`・`sw.js` `APP_SHELL_ASSETS`・`build-assets.test.mjs` 同期更新を含む）および `Client.Ffi` / `Client.Api` を拡張し、Wasm バイナリ取得・インスタンス化および `editor-bridge.js` 動的 import と並列に、`<meta name="tamatsuzura-app-base">` / `<meta name="tamatsuzura-api-base">` / `APP_BASE_URL` から解決した同一オリジン API に対して `GET /api/auth/me` および対象文書 `GET /api/documents/<id>`（`cache: "no-store"`・`X-TamaTsuzura-User-Id` 保持・単回消費）を先行 `fetch` 開始し、Wasm 起動時に重複リクエストなく引き継げるようにする（`/shared/<token>`・不正パス・オフライン・`local-*`・クロスオリジン除外、401／セッション不一致時破棄）。
    - キャッシュ済み文書の即時表示（SWR）を独立モジュール／明確な分離パスとして実装し、有効期限内の `CachedAuthProfile` と一致 `ownerId` の対象文書キャッシュ（＋単一キーのドラフト／`pendingSaves` 重畳／カーソル／表示モード）がある場合はネットワーク応答完了前に CodeMirror へ即座に描画してローカル編集・ドラフト退避を開始可能にしつつ、裏で `GET /api/auth/me` と `GET /api/documents/<docId>` を検証する。同一ユーザー昇格・オフライン降格時の非破壊状態維持、リビジョン一致シームレス継続、クリーン時最新反映、ダーティ時上書き防止＆更新／競合／孤立ドラフト（404）通知、401／別ユーザー検知時の多層防御リセット、および CSRF 未確定時の全状態変更操作ガードを一貫して処理する。
    - `display-mode: standalone` / `navigator.standalone` 等によるテスト容易な PWA スタンドアロン判定を導入し、PWA スタンドアロンモードでの文書オープン時のみユーザー別・アプリベースパス分離で最終閲覧文書 ID をローカル記憶する。`local-*` の同期後正規 ID 昇格へ追従し、明示的な「一覧へ戻る」・`PopState` の `RouteHome` 遷移・ゴミ箱タブ切替・ログアウト・401 失効・退会・別ユーザー切替・対象文書削除／404・他タブ削除通知（`TabDocDeleted`）時に記憶をクリアする。PWA スタンドアロンモードでルート（`/`）が起動された場合のみ（JS 先行プリフェッチ／SWR 連携を含め）一覧を経由せず前回文書へダイレクト復元し、通常ブラウザモードおよび複数タブ利用時には記録・自動復元とも一切干渉しないことを保証する。
  - **Phase 3（単体テスト・Playwright E2E・前後計測・ドキュメント同期・完了アーカイブ）**:
    - クライアント Haskell 単体テストおよび JS 単体テスト（`boot-recovery.test.mjs` / `browser-bridge.test.mjs` / `build-assets.test.mjs` 等）へ、単一キー IDB 読込・`.tt-slot-empty` 維持による非表示時 VDOM 未構築・一覧オンデマンド遅延ロード（全依存導線＋未読込ログアウト保護＋未認証 `health` `registrationEnabled` 反映）・JS 先行プリフェッチ引継ぎ／ヘッダ照合／破棄・SWR 各ケース（一致／非破壊昇格・降格／`pendingSaves` 重畳／クリーン更新／ダーティ保護＆404 孤立救出／401 多層防御リセット／CSRF 全ミューテーション待機）・PWA 限定復元（優先順位・`local-*` 昇格・全クリア契機・通常ブラウザ複数タブ非干渉）のテストを追加する。
    - Playwright E2E テストを追加し、モバイル幅での `/documents/<id>` 直接アクセス時に一覧 API 未発行・`.tt-sidebar` 未マウントのまま最速で編集開始でき「一覧へ戻る」で遅延取得されること、PC 2 ペイン展開時でも文書優先表示後に一覧が遅延取得されること（折りたたみ時は未発行・展開／リサイズ時に遅延取得され CodeMirror Undo 履歴が維持されること）、SWR 即時表示と裏検証、および `addInitScript` による `matchMedia("(display-mode: standalone)")` スタブを用いた PWA スタンドアロン復帰と通常ブラウザ複数タブ非干渉を自動検証する。
    - 文書ダイレクト起動時の初期 API 発行本数（CGI プロセス起動数）と編集開始までの所要時間を前後計測し、`docs/project/architecture.md`・`docs/project/features.md`・`docs/MANUAL_TESTS.md`（スマホ実機 PWA メモリ破棄復帰・ディープリンク直接オープン・SWR 挙動確認手順）・`docs/LIVE_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/backlog.md`・`docs/project/history/M73.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: モバイル・PC 双方で `/documents/<id>` 直接アクセス時および PWA スタンドアロンでのメモリ破棄復帰時に、文書一覧 API 呼び出し・IDB 全件走査・一覧 DOM 構築を待たずに対象文書を最速で編集開始でき、一覧や補完・スイッチャー・パレット等の必要時遅延ロードと未読込時ログアウト／他文書同期保護、SWR 裏検証とセキュリティ境界、および通常ブラウザ複数タブへの非干渉が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md` で検証できること。

---

## M74: 全体リファクタリングのあるべき姿設計・ギャップ分析・項目カタログ策定
- **目的**: M0〜M73 の機能拡充を経て約 22.5 万行規模へ成長したコードベース全体（API 仕様・構成、DB スキーマ、モジュール構成、データ構造、関数の粒度、命名、および波及合理化効果の大きい UI 仕様）について、現行ソースコードの延長にとらわれず「本来あるべき姿」を検討し、現状とのギャップから網羅的なリファクタリング項目カタログ（変更概要・変更規模・リスク・メリット）を文書化するとともに、実対応する項目の採否と実装マイルストーン（M75〜）の計画を確定する。
- **前提・制約**:
  - **ゼロベース検討と評価軸**: 現行コードをベースにする前提を置かず、可読性・拡張性・型による保証範囲（「Make Illegal States Unrepresentable」）・パフォーマンス（応答速度・実行速度・32-bit Wasm メモリ効率・CGI 1 リクエスト 1 プロセス起動効率）・スケーラビリティの観点から本来あるべき姿を設計する。UI 仕様を合理化することで状態管理・View・JSFFI・CSS・API 等が大きく簡素化できる場合は、UI 仕様の見直しも積極的に対象に含める。
  - **データ保全と移行方針**: 既存ユーザーデータ（SQLite 内の文書・履歴・アカウント等）はマイグレーションによる保全をベースとしつつ、直接マイグレーションのコストや制約が大きい構造刷新については、一括エクスポート（JSON/ZIP）→ 刷新後システムへのインポートによるデータ保全方式も許容する（現在実用ユーザーは 1 名想定のため、一括エクスポートでの移行が現実的である前提）。API 仕様・DB スキーマ・UI 仕様・IndexedDB 構造の刷新案も検討段階では制約を置かず積極的に洗い出し、採用可否はカタログ化後に規模・リスク・メリットを比較して判断する。
  - **根幹要件の維持**: CGI 最優先＋Warp 両対応（完全ステートレス）、SQLite 標準採用、Haskell（Miso + GHC Wasm）によるモバイルファースト PWA、厳格 CSP / セキュリティ境界、日本語優先・多言語化（i18n）など [REQUIREMENTS.md](../REQUIREMENTS.md) のプロダクト根幹要件は維持する。
  - **ドキュメント永続化**: リファクタリング項目は実際に対応するか否かにかかわらず、すべて変更概要・規模・リスク・メリット・採否判断理由を含めて `docs/project/refactoring/` 配下にドキュメントとして残し、見送り・先送り項目は必要に応じて [backlog.md](./backlog.md) と連携する。
  - **2 段階構成（M74 の責務境界）**: M74 は「本来あるべき姿の設計・ギャップ分析・項目カタログ文書化・採否決定・実装マイルストーン（M75〜）の起票」までをスコープとし、実コードのリファクタリング実装本体は M74 で合意した M75 以降の領域別マイルストーンで段階的に実施する。
- **作業項目**:
  - **Phase 1（本来あるべき姿の設計：API・DB・共通／拡張・サーバ・クライアント・Web／UI 仕様・横断規約）**:
    - `docs/project/refactoring/README.md`（検討方針・評価軸・移行スタンス・文書構成）および `docs/project/refactoring/target-architecture.md`（本来あるべき姿設計書）を作成する。
    - 以下の全対象領域について、現行コードに引きずられずに理想設計を明文化する（括弧内の項目は事前調査で見えた代表的な検討観点であり、これに限定せずゼロベースで設計する）：
      1. **API 仕様・構成**：リソース境界（`/api/auth/*` とユーザーリソースの分離等）、HTTP メソッド・ステータス・エラーコード体系・`ApiError.field` 契約、Servant 型保証（ドメイン型 `Capture`/`QueryParam`・`Wai.vault` 活用）、OpenAPI 契約の一元化／自動検証、CGI ラウンドトリップ最適化（ブートストラップ・バッチ取得・条件付き GET/`ETag` 等）。
      2. **DB スキーマ・永続化**：テーブル正規化・制約（`PRIMARY KEY`/`UNIQUE`/`CHECK`/複合 FK/時刻形式等）、宣言的マイグレーション基盤、FTS5 索引・マルチユーザー分離・省メモリ検索、レート制限テーブル正規化、使用量カウンタ整合、集合指向／ストリーミング SQL、接続プール障害処理等。
      3. **共通層・拡張機構（`src/common/`・`src/extension-api/`・`src/extensions/`）**：依存グラフ（`ToText` 葉モジュール化・Markdown 構文共通基盤・Myers 差分エンジン共通化等）、型保証強化（`Preferences.keyboardMacros` の `MacroStore` 共通型化・`SavedSearch`/`Share`/`ExtensionParamSpec`・検証前後型区別・非負整数型等）、`ExtensionApi` の多言語メタデータ・構造化エラー設計、32-bit Wasm・数 MB 文書向けの計算量（O(N²) 解消）・正格性・メモリ設計等。
      4. **サーバ実装（`src/server/`）**：巨大モジュール（`Storage`/`App`/`Schema`/`Config` 等）のドメイン別分割方針、ファントム型トランザクション境界（`ReadOnly`/`ReadWrite`）、設定・ミドルウェア・ハンドラ・CLI の責務分離とレガシー互換層の整理等。
      5. **クライアント Haskell（`src/client/src-core/`）**：セッション境界（`AuthState` への `WorkspaceState` 封じ込め）・排他モーダル（`ActiveModal` ADT）・状態機械の直和型化、`Action` サブアクション体系と単一効果分類器・世代／ハンドル `newtype` 化、レイヤリング健全化（`View/*` の `App` 依存排除、`OfflineSync`/`Markdown`/`I18n`/`Update.Core` 分割等）、Miso 描画メモ化・Keyed VDOM・`ClientEnv` DI 徹底・IndexedDB エンベロープ分離等。
      6. **Web / JS / CSS・UI 仕様（`src/client/web/`・`View/*`）**：設定 UI の統合モーダル集約・モーダル構造整理・ヘッダ／ツールバー／入出力導線／文書インスペクタ／モバイル下部バー DOM の合理化、CSS Cascade Layers (`@layer`)・密度トークン化・ブレークポイント／`z-index` 統一、JSFFI 境界の純化（DOM スクレイピング＋疑似 `.click()` に依存しない構造、`offline-store.js`/`editor-entry.js` 分割、`user_ext_prefs` 責務分離、グローバル名前空間・定数統一等）。
      7. **横断規約（関数の粒度・命名規則）**：モジュール配置基準、関数分割基準、レコードフィールド接頭辞・`newtype`・アクション・エラー・JSON キー・ストレージキー・DOM/CSS 命名の一貫基準等。
  - **Phase 2（現状ギャップ分析と全リファクタリング項目カタログの文書化）**:
    - Phase 1 の「本来あるべき姿」と現行コードベース全体（[openapi.yaml](../api/openapi.yaml) および `src/{common,server,client,extension-api,extensions}/`）を対比し、構造的ギャップ・実バグ・仕様ドリフト・性能／メモリボトルネック・重複・型保証の穴・命名不統一・UI 冗長性を漏れなく洗い出す。
    - `docs/project/refactoring/catalog.md`（必要に応じて領域別補助文書を含む）へ、すべてのリファクタリング項目を採番 ID 付きで整理し、各項目に **対象領域・該当箇所／現状と理想のギャップ／変更の概要／変更規模（S・M・L・XL 目安）／リスク（互換性・データ移行・回帰影響）／メリット（可読性・拡張性・型保証・性能・スケーラビリティ）／移行方式（直接マイグレーション・エクスポート＆インポート・移行不要）／依存関係／採否ステータス** を記録する。
    - 既存の [backlog.md](./backlog.md) 記載項目との関連・包含関係も整理する。
  - **Phase 3（客観レビュー・ユーザーとの採否決定・実装マイルストーン M75〜 起票・完了アーカイブ）**:
    - `docs/project/refactoring/` 配下の設計書・カタログについて `deliverable-review` スキル（独立コンテキストの読み取り専用サブエージェント）で整合性・網羅性・実現可能性をレビューし、指摘事項を反映する。
    - 全リファクタリング項目カタログと推奨優先順位・依存関係・領域別マイルストーン分割案をユーザーへ提示し、対話を通じて各項目の **採否（採用／保留／見送り）および移行方式** を決定する。
    - 採否結果と判断理由を `docs/project/refactoring/catalog.md` へ確定記録し、見送り・先送り項目のうち追跡が必要なものを [backlog.md](./backlog.md) へ反映する。
    - 採用項目について `add-milestone` スキルで後続の実装マイルストーン群（M75〜）を `docs/project/milestones.md`・[PROJECT.md](../PROJECT.md) へ追加し、M74 の完了記録（`docs/project/history/M74.md`・`docs/project/history/README.md`）を同期更新したうえで、`add-milestone` スキルに基づく最終整合性検証（確定版カタログおよび M75〜 定義の `deliverable-review` を含む）を経て完了アーカイブする。
- **完了条件**: `docs/project/refactoring/` 配下に「本来あるべき姿設計書」と「全リファクタリング項目カタログ（対応有無にかかわらず変更概要・規模・リスク・メリット・採否判断理由を網羅）」が整備され、ユーザーとの合意のもとで採用項目の実装マイルストーン（M75〜）が起票され、関連ドキュメント（`docs/project/milestones.md`・[backlog.md](./backlog.md)・[PROJECT.md](../PROJECT.md)・完了履歴）の整合性検証および `deliverable-review` を通過して同期・完了アーカイブされていること。

---

## M75: 全体リファクタリング Phase A（P0 緊急品質・O(N²)/OOM・実バグ・描画ホットパス修正）
- **目的**: M74 で策定した [target-architecture.md](./refactoring/target-architecture.md) および [catalog.md](./refactoring/catalog.md) のうち、外部契約やデータの破壊的変更を伴わない最優先（P0）の実バグ・仕様ドリフト・32-bit Wasm O(N²)/OOM 地雷・SQLite 書き込みボトルネック・Miso 描画ホットパスを最速で解消する。
- **前提・制約**:
  - 既存の外部 API 契約・UI 仕様・SQLite v17 既存データ互換を維持し、全既存テスト・Playwright E2E・Live API テストの無回帰を保証する。
  - `RF-DB-01` は本マイルストーンでは `[(SchemaVersion, SQLite.Connection -> IO ())]` で宣言的マイグレーション基盤を導入し、M77 の `RF-SRV-01` で `StorageTx 'ReadWrite ()` へ昇格する。
  - `RF-CLH-07` の Keyed VDOM 導入は採用中の `miso-1.15.0.0` 公開 API（`Miso.Property.key_` / `keyProp` 等）に準拠し、CodeMirror 6 の `.tt-shell` 子インデックス不変条件（Undo 履歴・IME 変換状態保護）を破壊しないこと。
- **対象カタログ項目（9 件）**: `RF-DB-01`, `RF-DB-02`, `RF-DB-03`, `RF-CMN-01`, `RF-CMN-02`, `RF-SRV-03`, `RF-CLH-07`, `RF-WEB-04`（実ドリフト 2 件）, `RF-UI-04`（`isSwrPending` ガード漏れ）
- **作業項目**:
  - **Phase 1（サーバ・DB・ミドルウェア P0 解消：`RF-DB-01`, `RF-DB-02`, `RF-DB-03`, `RF-SRV-03`）**:
    - `Schema.hs` のマイグレーションを宣言的配列へ刷新し、`sessions.session_id NOT NULL` 乖離修正および「旧版移行後 DB vs 新規作成 DB の `sqlite_master` 一致テスト」を追加する（`RF-DB-01`）。
    - `Storage/Pool.hs` の `Left (SqliteOperationError ...)` 返却時接続破棄、`Data.Sequence` キュー化、取得タイムアウト（`503`）を実装する（`RF-DB-02`）。
    - `batchMutateDocumentsAt`・`upsertUserCursorPositionsAt`・`rewindBodyToRevisionInTx` の集合指向／ストリーミング SQL 化と不要な `SELECT COUNT(*)`・`snapshot_body` フェッチの撤廃を行う（`RF-DB-03`）。
    - Warp セキュリティミドルウェア二重実行解消、ルート属性表ゲート付き WAI `AuthContext`＋`Wai.vault`（`vault` 依存追加）および `handleRegister`/`handleLogin` の Servant `Headers` 直接返却による `IORef` 2 本・合成ヘッダ廃止、6 ハンドラ共通の `withAuthRateLimit` 抽出を行う（`RF-SRV-03`）。
  - **Phase 2（共通層・拡張機構 P0 解消：`RF-CMN-01`, `RF-CMN-02`）**:
    - `JapaneseProseLint` の単一パス・早期打ち切り・ゼロ 4 タプル展開刷新、`MarkdownStructureTools`/`Ruby`/`DocLink`/`TextTransform`/`MarkdownTableTools` の O(N²) 修正、`splitAtUtf16` 等の `!` 正格化・末尾再帰化、`Ruby`/`Search` の不要走査除去を行い、病的入力・大容量テストを追加する（`RF-CMN-01`）。
    - `Common.ToText` 葉モジュール独立と `Common.Markdown.{Syntax,Frontmatter,Inline,Slug}` 抽出により 3〜5 重重複とマジックナンバー `255` を撤去し、`MarkdownFormatter` の YAML Frontmatter 破壊バグを修正する（`RF-CMN-02`）。
  - **Phase 3（クライアント描画ホットパス・実ドリフト／ガード修正・検証・完了アーカイブ：`RF-CLH-07`, `RF-WEB-04` 一部, `RF-UI-04` 一部）**:
    - `View/*` 内 8 ホットパス（Export / BackupPlan / MergePreview / CommandPalette / PublicShare / Diff / CodeHighlight / 日時整形）のメモ化キャッシュ化、Miso 1.15 Keyed VDOM 導入、`App.hs` の軽量メタ比較化を実装する（`RF-CLH-07`）。
    - `boot-prefetch.js` の `SHARE_TOKEN_PATTERN`（16→32 文字）・`OfflineSync.hs` の FFI フォールバック JSON 欠落（`RF-WEB-04` 一部）および `View/List.hs` `viewListBottomDock` の `isSwrPending` ガード漏れ（`RF-UI-04` 一部）を修正する。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review` を通過し、`docs/project/architecture.md`・`docs/project/history/M75.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: 対象 9 項目の実バグ・O(N²)/OOM リスク・障害接続再利用・SQL 増幅・描画未メモ化・実ドリフトがすべて解消され、`scripts/check.sh`（実 Wasm ビルド含む）・Playwright E2E・`deliverable-review` を全件パスすること。

---

## M76: 全体リファクタリング Phase B（共通層・拡張機構の型安全化と基盤統一）
- **目的**: サーバ・クライアント双方の土台である `src/common/`・`src/extension-api/`・`src/extensions/` について、型によるコンパイル時保証の最大化・差分エンジン共通化・`ExtensionApi` v3 刷新（多言語メタデータ＆JSON 境界）・JSON `toEncoding` 最適化・モジュール＆テスト分割を完了させる。
- **前提・制約**:
  - `src/common/` の完全純粋・IO 非依存原則、および `src/extension-api/`・`src/extensions/` の一方向依存境界（[coding_rules_project.md](../coding_rules_project.md)）を厳守する。
  - `RF-CMN-06`（`ExtensionApi` v3 刷新）は外部 `.wasm` 拡張公開前の最終仕様刷新として位置付け、刷新完了後に公開契約を凍結する。
  - `RF-CMN-04` / `RF-CMN-05` / `RF-API-07` は既存の保存済み `user_preferences.preferences_json` やバックアップ JSON を互換吸収で安全に読み込めること。`toEncoding` は `Aeson.pairs` 明示実装を基本とし、Wasm バイナリサイズ増分を監視する。
- **対象カタログ項目（7 件）**: `RF-CMN-03`, `RF-CMN-04`, `RF-CMN-05`, `RF-CMN-06`, `RF-CMN-07`, `RF-CMN-08`, `RF-API-07`
- **作業項目**:
  - **Phase 1（差分共通化・設定型昇格・JSON 最適化：`RF-CMN-03`, `RF-CMN-04`, `RF-API-07`）**:
    - 多相 Myers エンジン `Common.Myers` 抽出（約 380 行重複撤去）と `Diff`/`Merge` の `Data.Text.Lazy.Builder` 省メモリ化を実装する（`RF-CMN-03`）。
    - `Common.Macro`（`MacroStore`）と `Common.Display`（表示設定 7 Enum）を `src/common/` へ昇格し、`UserPreferencesPayload.keyboardMacros` 型安全化（64 vs 128 文字実ドリフト解消）・`SavedSearch` での `TagFilter`/`FolderFilter` 再利用・`Client.OfflineSync` Enum 重複撤去を行う（`RF-CMN-04`）。
    - 全共通 DTO への `toEncoding` 導入、`DocumentId` の `ToJSONKey`/`FromJSONKey`、`SearchQuery` `FromJSON` 追加、`.:?`/`.:!` および `null`/省略ポリシー統一を行う（`RF-API-07`）。
  - **Phase 2（ドメイン／DTO 不正状態排除と `ExtensionApi` v3 刷新：`RF-CMN-05`, `RF-CMN-06`）**:
    - `NonNegativeInt`/`PositiveInt`/`TrashRetentionDays`/`ConflictIndex` 導入、`Share`/`InlineDiff` 直和型化、`Document`/`RevisionDetail` メタデータ合成、冗長派生フィールド除去、`ValidationError` 構造化整理を行う（`RF-CMN-05`）。
    - `ExtensionApi` へ `ExtensionParamType` ADT・`NonEmpty ExtensionCommand`・`ExtensionCommandKey`・`PatchField`・`ResolvedLocale`・`LocalizedText`・`ExtensionError`・全境界型の `ToJSON`/`FromJSON` を導入し、死蔵 `transformBuffer` と `Client/I18n.hs` の拡張 270 行ハードコード・拡張内日本語エラー逆翻訳を撤去する（`RF-CMN-06`）。
  - **Phase 3（巨大モジュール／テスト分割・検証・完了アーカイブ：`RF-CMN-07`, `RF-CMN-08`）**:
    - `Common/{Preferences,InlineDiff,Api,Diff,Ruby}.hs`・`Extensions/{MarkdownStructureTools,JapaneseProseLint,...}.hs` の責務別分割と小ユーティリティ重複整理を行う（`RF-CMN-07`）。
    - `src/common/test/Spec.hs`（4,387 行）および `src/extensions/test/Spec.hs`（1,163 行）をドメイン／拡張別テストモジュールへ分割する（`RF-CMN-08`）。
    - `scripts/check.sh`（Wasm バイナリサイズ確認含む）・Playwright E2E・`deliverable-review` を通過し、`docs/project/architecture.md`・`docs/project/history/M76.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: 共通層・拡張機構の対象 7 項目がすべて実装され、`Client/I18n.hs` からの拡張ハードコード撤去・`MacroStore` 上限一致・`ExtensionApi` JSON ラウンドトリップテスト・`scripts/check.sh`・Playwright E2E・`deliverable-review` を全件パスすること。

---

## M77: 全体リファクタリング Phase C（サーバ・DB 新世代刷新・API 契約＆CGI 最適化）
- **目的**: サーバ実装をファントム型トランザクション境界とドメイン別モジュール構成へ刷新し、新世代 SQLite スキーマ（案 B 外部コンテンツ FTS5・構造化レート制限・完全制約・Unix マイクロ秒整数時刻）および API 契約修復・OpenAPI 自動検証・CGI ラウンドトリップ最適化を完成させる。
- **前提・制約**:
  - **新世代 DB スキーマへの移行方式（M74 確定）**: `RF-DB-04`（案 B：`seq_id INTEGER PRIMARY KEY`＋`VIRTUAL` 生成列 `title_lower`/`body_lower`＋外部コンテンツ FTS5 `content='documents', content_rowid='seq_id'`、`document_fts_map` 完全廃止）・`RF-DB-05`・`RF-DB-06`（全制約＋全時刻列の Unix マイクロ秒 `INTEGER` 化）・`RF-DB-07` は新世代スキーマとして一括刷新し、本番移行は **現行 UI バックアップ（JSON / ZIP）によるエクスポート＆インポート**（最新本文保全・過去履歴／テンプレート／共有リンクはリセット許容）とする。
  - **旧世代 DB 誤オープン防止ガード（必須）**: 旧世代スキーマ（v18 以前の既存 DB）の DB ファイルを新世代サーバ／管理 CLI で誤って開いた場合、サイレント破壊や自動初期化を行わず、明示的なエラーメッセージとバックアップ移行手順を返して安全終了するガードを実装する。新世代スキーマ以降の将来変更は M75 で導入した宣言的マイグレーション基盤（`StorageTx 'ReadWrite ()` 昇格済み）で管理する。
  - **プライバシーと ETag 両立**: `RF-API-04` の条件付き GET は `Cache-Control: no-store` を維持したままクライアント側（`Client.Api` / IndexedDB）で ETag 保持＋手動 `If-None-Match` 送信・`304` 処理を行う（Apache CGI での `HTTP_IF_NONE_MATCH` 透過も CI 実 CGI 検証で確認）。
- **対象カタログ項目（13 件）**: `RF-API-01`, `RF-API-02`, `RF-API-03`, `RF-API-04`, `RF-DB-04`（案 B）, `RF-DB-05`, `RF-DB-06`（制約＋Unix μs 整数時刻）, `RF-DB-07`, `RF-SRV-01`, `RF-SRV-02`, `RF-SRV-04`, `RF-SRV-05`, `RF-SRV-06`
- **作業項目**:
  - **Phase 1（サーバ基盤・モジュール分割・設定／エラー／CLI 刷新：`RF-SRV-01`, `RF-SRV-02`, `RF-SRV-04`, `RF-SRV-05`, `RF-SRV-06`）**:
    - `Storage/Tx.hs` へファントム型 `StorageTx (m :: TxMode) a`（`ReadOnly` / `ReadWrite`）を導入し、接続オープン初期化の一元化と `withOptimisticRetry` 抽出を行う（`RF-SRV-01`）。
    - `Storage.hs`（2,604 行）・`App.hs`（2,074 行）・`Schema.hs`（1,695 行）を `Handler/*`・`Storage/*` へドメイン別分割し、アプリ構築を `ServerAppOptions` 1 本へ集約、未使用レガシーラッパ 20+ 個を撤去する（`RF-SRV-02`）。
    - 設定型の責務分離（`HttpSecurityConfig`/`AuthSessionConfig`/`StorageConfig`/`WarpConfig`）・`ConfigError` ADT・単一 Origin パーサ化（`RF-SRV-04`）、`StorageError` 構造化・`FromRow` レコード化・重複ヘルパ整理（`RF-SRV-05`）、`Admin` 分割・構造化 CLI パーサ化・`CgiMain.hs` 構造化 JSONL ログ統一（`RF-SRV-06`）を行う。
  - **Phase 2（新世代 DB スキーマ刷新：`RF-DB-04`, `RF-DB-05`, `RF-DB-06`, `RF-DB-07`）**:
    - 案 B 外部コンテンツ FTS5（`seq_id INTEGER PRIMARY KEY`＋`VIRTUAL` 生成列 `title_lower`/`body_lower`＋`'delete'` コマンドトリガ・`folder` 分離カバリング索引スキャン・`SQLite.fold` ストリーミングスニペット・`document_fts_map` 完全廃止）と `VACUUM`/`integrity-check`/`rebuild` 検証テストを実装する（`RF-DB-04`）。
    - `RateLimitKey` ADT＋構造化レート制限テーブル／索引へ刷新しフルスキャンと二重 `SELECT` を廃止する（`RF-DB-05`）。
    - 全テーブルの `PK`/`UNIQUE`/`CHECK`/複合 FK/`json_valid` 制約、重複・冗長索引削除＋最適複合／部分索引、および全時刻列の Unix マイクロ秒 `INTEGER` 化を実装し、旧世代 DB 誤オープン時の安全エラーガードおよび移行手順（`docs/DEPLOY.md`）を整備する（`RF-DB-06`）。
    - `user_storage_usage` の計上対象整合・`Storage/Usage.hs` 単一経路化およびテンプレートのタグ／フォルダ連動更新を実装する（`RF-DB-07`）。
  - **Phase 3（API 契約修復・OpenAPI 自動検証・CGI ラウンドトリップ最適化・完了アーカイブ：`RF-API-01`, `RF-API-02`, `RF-API-03`, `RF-API-04`）**:
    - 構文デコードとドメイン検証の 2 段階分離により全 JSON ボディ検証エラーで `ApiError.field` を保証し、`Common.Preferences` 検証を統合する（`RF-API-01`）。
    - `ApiError` へ機械判別可能な詳細エラー理由（`reason`）を導入し、クライアント分岐を英語メッセージ非依存化する（`RF-API-02`）。
    - Servant の全 `Capture`/`QueryParam` をドメイン型・クエリレコードへ置換し、Servant ルート・DTO・`docs/api/openapi.yaml` の自動契約テストを追加して既存乖離を一掃する（`RF-API-03`）。
    - `GET /api/workspace/bootstrap?include=...`・`POST /api/documents/batch-fetch`・クライアント主導 `If-None-Match`/`304` を実装し、CGI 起動本数の前後計測を行う（`RF-API-04`）。
    - `scripts/check.sh`・実 CGI 検証・Live API テスト・Playwright E2E・`deliverable-review` を通過し、`docs/api/openapi.yaml`・`docs/DEPLOY.md`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/architecture.md`・`docs/project/history/M77.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: 対象 13 項目すべてが実装され、新世代 SQLite スキーマの `VACUUM`/`integrity-check`/`rebuild`・旧 DB 安全ガード・OpenAPI 自動契約テスト・CGI ラウンドトリップ削減・`scripts/check.sh`・実 CGI／Playwright E2E・`deliverable-review` を全件パスすること。

---

## M78: 全体リファクタリング Phase D（UI 仕様合理化＋CSS 密度トークン／`@layer`＋JS／IndexedDB 境界刷新）
- **目的**: 機能追加の積み重ねで肥大・分散した UI 導線（設定 6 分散・ツールバー 25+ 項目・入出力 5 導線・補助パネル 8 系統・モバイル下部バー二股分岐）を合理化し、CSS 約 4,000 行の重複削減・`@layer` 導入、および JS/IndexedDB 層の責務分離・書換増幅解消を一気に達成する。
- **前提・制約**:
  - 既存の全機能・全キーボードショートカット・オフライン同期・CodeMirror 6 の Undo 履歴／IME 保護・厳格 CSP / Trusted Types・WCAG AA/AAA（5 テーマ＋`forced-colors`）および Safari / iOS 16.4+ 互換性を維持する。
  - CSS `@layer` 導入時は CodeMirror 6（`style-mod`）無層 `<style>` との共存（`EditorView.theme(...)` 側移行または無層維持）と `@layer print` 以前の `!important` 撤去を厳守する。
  - `RF-UI-01`（統合設定モーダル）実装時は、M79 の `ActiveModal` ADT（`RF-CLH-03`）へ最小手戻りで収束できる構造で設計する。
  - UI 導線の変更に伴い `docs/MANUAL_TESTS.md`・`docs/project/features.md`・`docs/BROWSER_COMPATIBILITY.md` §2-7・Playwright E2E を同一マイルストーンで完全に同期更新する。
- **対象カタログ項目（10 件）**: `RF-UI-01`, `RF-UI-02`, `RF-UI-03`, `RF-UI-04`（単一 DOM 化・`<datalist>` 置換）, `RF-UI-05`, `RF-WEB-01`, `RF-WEB-02`, `RF-WEB-04`（残り分割・統合）, `RF-WEB-05`, `RF-WEB-06`
- **作業項目**:
  - **Phase 1（CSS アーキテクチャ刷新：`RF-WEB-01`, `RF-WEB-02`）**:
    - `data-effective-density="standard|compact"`（`matchMedia('(max-width: 600px)')` 初期評価＋`change` 追従＋初回ペイント整合）と密度トークンを導入し、934 セレクタの二重コピペ（約 3,000〜4,000 行）を撤廃する（`RF-WEB-01`）。
    - `@layer tokens, base, components, layout, density, utilities, print;` 導入、責務別 CSS ファイル再編、3 ブレークポイント（`900px`/`600px`/`359px`）統一、`z-index` トークン化、独立 `print.css` 化（テーマ変数リセット・`!important` 削減）、死んだ CSS・フォールバック hex 乖離整理、`build-assets.mjs` 同期を行う（`RF-WEB-02`）。
  - **Phase 2（JS・IndexedDB・設定ストレージ境界刷新：`RF-WEB-04` 残り, `RF-WEB-05`, `RF-WEB-06`, `RF-UI-05`）**:
    - `offline-store.js` を 5 モジュールへ分割、`editor-entry.js` から非エディタ DOM 操作を `ui-bridge.js` へ分離、ライフサイクル調停一元化、`globalThis.__tamatsuzura` 単一名前空間と `bridge/constants.js` 集約を行う（`RF-WEB-04` 残り）。
    - IndexedDB `DB_VERSION = 9` へ移行し、`user_ext_prefs` から `cached_templates`・`user_local_state`（`recentDocIds`）を分離、`upgradeTamatsuzuraDb` を `event.oldVersion` 段階移行へ修正する（`RF-WEB-05`）。
    - FFI 結果エンベロープ・ショートカットイベントプロトコルを統一し、`src/client/web/bridge/zip-reader.js` と `src/client/web/zip-writer.js` をオンデマンド動的 `import()` 化する（`RF-WEB-06`）。
    - `DisplaySettings` を `SyncedDisplayPrefs`（同期 12 項目）と `DeviceLayoutPrefs`（端末固有）へ分離し、既存 `tamatsuzura_display_settings` / `tamatsuzura_guest_display_settings` からの互換吸収読込を実装する（`RF-UI-05`）。
  - **Phase 3（UI 仕様全面合理化・E2E・ドキュメント同期・完了アーカイブ：`RF-UI-01`, `RF-UI-02`, `RF-UI-03`, `RF-UI-04` 残り）**:
    - 分散 6 箇所の設定 UI を単一タブ付き「設定モーダル（表示・執筆 / 拡張機能 / ショートカット / アカウント・同期 / アプリ情報）」へ統合し、表示設定バー・モバイル詳細ボトムシート・拡張フルペイン・重複同期 UI を撤廃する（`RF-UI-01`）。
    - クイック切替／コマンドのランチャー入口一本化、PC ツールバー主要 7〜8 操作＋構造化 `…` 整理、入出力 2 系統集約、マクロ繰返再生の統合を行う（`RF-UI-02`）。
    - アウトライン・整理／バックリンク・校正診断を共通の「文書インスペクタ（タブ切替ドロワー）」へ統一する（`RF-UI-03`）。
    - モバイル片手下部バーを単一 DOM 構造＋CSS 順序／利き手属性へ統一し、一括フォルダ移動の `<datalist>` を共通インライン候補チップ UI へ置換する（`RF-UI-04` 残り）。
    - `scripts/check.sh`・クロスブラウザ Playwright E2E（デスクトップ・モバイル・印刷・5 テーマ）・`deliverable-review` を通過し、`docs/MANUAL_TESTS.md`・`docs/project/features.md`・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/architecture.md`・`docs/project/history/M78.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: 対象 10 項目すべてが実装され、統合設定モーダル・共通インスペクタ・整理されたツールバー／入出力・単一 DOM 下部バー・CSS 密度トークン＆`@layer`・IDB v9 分離・ZIP 遅延ロードが `scripts/check.sh`・全 Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を通過すること。

---

## M79: 全体リファクタリング Phase E（クライアント Haskell 状態モデル・モジュール／I18n 刷新＆JS 逆流廃止）
- **目的**: クライアント Haskell コア（約 8.5 万行）の最大負債である `ClientState` 150 フィールド平坦保持・モーダル散在・状態機械の `Bool`+`Maybe` 袋詰め・2,900 行アクション分類器・`View -> App` レイヤ逆転・巨大モジュール＆I18n モノリス・JS DOM スクレイピング＋疑似 `.click()` 逆流を根治する。
- **前提・制約**:
  - 既存の全機能・M78 刷新後 UI・M33 セキュリティ境界・M73 ダイレクト起動／SWR・テスト網羅率を維持しつつ、段階的コミットで `-Wall -Werror` コンパイル保証を活かして安全に移行する。
  - `RF-CLH-08` の静的 `MisoString` 事前エンコード導入は、ネイティブ Haskell テスト互換および GHC Wasm バイナリサイズ／描画速度の実測トレードオフを確認して採否を判断する。
- **対象カタログ項目（9 件）**: `RF-CLH-01`, `RF-CLH-02`, `RF-CLH-03`, `RF-CLH-04`, `RF-CLH-05`, `RF-CLH-06`, `RF-CLH-08`, `RF-CLH-09`, `RF-WEB-03`
- **作業項目**:
  - **Phase 1（レイヤリング健全化・アクション圧縮・DI 境界＆IDB エンベロープ：`RF-CLH-01`, `RF-CLH-05`, `RF-CLH-09`）**:
    - `View/*` 8 モジュールの `Client.App` 依存を全廃し、`App.hs` を最上位 MVU 組立層へ限定する（`RF-CLH-01`）。
    - 残り全アクションのドメイン別サブアクション化（`Action.*` 集約）、6 分類器（約 2,900 行）の単一 `classifyAction :: ClientAction -> ActionEffects` 統合、世代／ハンドル `newtype` 導入、`ActiveBatchJob` 状態化による 10〜11 引数アクションおよび `Update/BackupExport.hs` 復元重複の撤去を行う（`RF-CLH-05`）。
    - 直接 `Ffi.*` 呼び出し 15 箇所を `ClientEnv` へ収容して `guardAuthResponse` を統一し、IndexedDB 大容量本文経路（`putCachedDocument`/`getCachedDocument`/`saveDraft`/`putPendingSave`）へメタ JSON＋生本文エンベロープ分離を導入する（`RF-CLH-09`）。
  - **Phase 2（状態モデル全面刷新＆JS 疑似クリック廃止：`RF-CLH-02`, `RF-CLH-03`, `RF-CLH-04`, `RF-WEB-03`）**:
    - `ClientState` を `DeviceState`＋`SessionState`（`SessionBooting | SessionUnauthenticated | SessionPublicShare | SessionWorkspace`）へ階層化し、440 行の手書きリセット重複を撤去する（`RF-CLH-02`）。
    - 全排他モーダル・確認ダイアログ・オーバーフローメニューを `ActiveModal` / `ConfirmDialog` / `ActiveMenu` 単一 ADT へ統合する（`RF-CLH-03`）。
    - `AsyncData e a`・`ActiveEditor`・`ActiveSaveOp`・`LruCache`・`SyncLockState`・`SecretText`（手書きマスク `Show` 5 箇所撤廃）でサブステート状態機械を直和型化する（`RF-CLH-04`）。
    - JS 側 `mobile-viewport.js` / `toast-escape.js` / `editor/shortcuts.js` から 30+ セレクタの DOM スクレイピング＋疑似 `.click()`・二重 rAF ハックを撤廃し、正規化キーイベント通知（`EscapePressed` / `GlobalShortcut`）＋純粋フォーカストラップ補助へ純化する（`RF-WEB-03`）。
  - **Phase 3（巨大モジュール・I18n 分割・検証・完了アーカイブ：`RF-CLH-06`, `RF-CLH-08`）**:
    - `OfflineSync.hs`（4,059 行・56 フィールド `OfflineStore`）・`Markdown.hs`（5,541 行・検索レンダラ 1 系統統合含む）・`View/Modals.hs`（4,078 行・共通部品 `modalShell`/`emptySlot`/`segmentedControl` 抽出）・`Update/Core.hs`・`State/Helpers.hs`・`Logic.hs` を責務別モジュールへ分割する（`RF-CLH-06`）。
    - `I18n.hs`（6,095 行・fan_in=31）をドメイン別モジュールへ分割し、`isEnglishMessages` 二値分岐をロケール別 `LocaleFormatter` へ置換、静的 `MisoString` 化を実測検証のうえ適用する（`RF-CLH-08`）。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review` を通過し、`docs/project/architecture.md`・`docs/project/history/M79.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期更新して完了アーカイブする。
- **完了条件**: 対象 9 項目すべてが実装され、`View -> App` 依存ゼロ・セッション切替時の型レベル分離・`ActiveModal`＋JS 疑似クリック完全廃止・6 分類器単一化・巨大モジュール＆I18n 分割が `scripts/check.sh`・Playwright E2E・`deliverable-review` を全件パスすること。

---

## M80: 全体リファクタリング Phase F（API 名前空間刷新・カーソルページネーション・横断命名／粒度仕上げ）
- **目的**: 外部 API のリソース構造・HTTP メソッド・タグ/フォルダ対称性・大規模一覧向けカーソルページネーションを理想設計へ仕上げるとともに、全パッケージ横断の命名統一・巨大関数分割・死蔵ラッパ撤去によって M74 全体リファクタリング計画（全 50 項目）を完結させる。
- **前提・制約**:
  - **過渡期ルートエイリアス 1 リリース併置（M74 確定）**: `RF-API-05` の新ルート（`/api/me/*`, `POST /api/me/delete`, `PUT /api/documents/{id}/share`, `POST /api/tags/delete`, `?tag=...` 反復クエリ等）へクライアント・`boot-prefetch.js`・SW・OpenAPI を全面移行しつつ、旧 PWA / Service Worker キャッシュが残存する過渡窓で未同期オフライン変更が `404` にならないよう、旧ルートへの透過エイリアスを 1 リリース分併置する（エイリアス撤去時期は完了時に [backlog.md](./backlog.md) へ明記）。
  - `RF-XCT-01` で既存 `localStorage` / IndexedDB キー名を変更する場合は、既存キーからの互換吸収読込を実装してユーザー設定を失わないこと。
- **対象カタログ項目（4 件）**: `RF-API-05`（過渡期エイリアス併置）, `RF-API-06`, `RF-XCT-01`, `RF-XCT-02`
- **作業項目**:
  - **Phase 1（API 名前空間・HTTP メソッド・タグ/フォルダ対称化＆過渡期エイリアス：`RF-API-05`）**:
    - `/api/auth/*`（認証・セッション）と `/api/me/*`（プロファイル・設定・クォータ・退会）を分離し、`POST /api/me/delete`・`PUT /api/documents/{id}/share`・`POST /api/tags/delete`・`GET /api/templates/{id}`・`GET /api/documents?tag=a&tag=b` 反復クエリ（カンマ含有タグ検索バグ根本解消）・`PUT /api/me/trash-retention` 専用応答・冗長配列整理・`Idempotency-Key` 200/201 明確化を実装する。
    - クライアント（`Client/Api.hs`・`bridge/boot-prefetch.js`・`sw.js`・`browser-bridge.test.mjs`）・Live API テスト・Playwright E2E・`docs/api/openapi.yaml` を新ルートへ全面切替しつつ、旧ルート過渡期エイリアスと両経路の回帰テストを整備する。
  - **Phase 2（カーソルページネーション導入＆`total` 意味統一：`RF-API-06`）**:
    - `GET /api/documents` および `GET /api/documents/{id}/revisions` へ不透明カーソル（`next_cursor`・全 6 ソート順＋ピン留めタイブレーク対応）を導入し、クライアント側一覧追加読込・重複排除ワークアラウンドを整理する。
    - `BacklinksResponse` の件数・切り詰め表現（`returned_count` / `truncated`）を統一し、`docs/api/openapi.yaml` と契約テストを同期更新する。
  - **Phase 3（横断命名統一・巨大関数分割・死蔵ラッパ撤去・最終同期＆完了アーカイブ：`RF-XCT-01`, `RF-XCT-02`）**:
    - 全パッケージでレコードフィールド接頭辞・開閉フラグ・`newtype` `unWrap`・`Show`/`ToText`・`*Action` 命名・Storage 関数命名・JSON/ストレージキー命名を [target-architecture.md](./refactoring/target-architecture.md) §7-2 に統一する（`RF-XCT-01`）。
    - 残存する巨大関数（`viewListFilters`, `viewShortcutsHelpModal`, `viewRevisionHistoryPanel`, `updateClientCore`/`updateClient`, `extractNetProseLines` 等）を適正粒度へ分割し、`normalizeViewMode` 等の死蔵／no-op 互換ラッパと不要な `<> [x]` 結合を撤去する（`RF-XCT-02`）。
    - `scripts/check.sh`・実 CGI 検証・Live API テスト・全 Playwright E2E・`deliverable-review` を通過し、旧ルートエイリアス撤去トラッキングを [backlog.md](./backlog.md) へ記録、全関連ドキュメント（`docs/api/openapi.yaml`・`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/architecture.md`・`docs/project/features.md`・`docs/project/history/M80.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を同期更新して完了アーカイブする。
- **完了条件**: 対象 4 項目すべてが実装され、新 API 契約＋過渡期エイリアス回帰・カンマ含有タグ検索・カーソルページネーション・横断命名／関数粒度統一・死蔵コード撤去が `scripts/check.sh`・OpenAPI 自動契約テスト・Live API・Playwright E2E・`deliverable-review` を全件パスすること。

---

## M81: Android PWA アプリ切替時の UX 改善観点の洗い出し
- **目的**: Android 端末上の PWA スタンドアロン運用において、他アプリへの切替・バックグラウンド遷移に伴う OS メモリ回収（LMK / Chromium タブ破棄）やプロセス再起動にまつわる UX 課題を構造化し、既知の 2 観点（「文書デフォルトオープン時のさらなる起動高速化」「使用中メモリ使用量の節約」）に加えて、それ以外の有効な改善観点をバイアスなく網羅的に洗い出して文書化する。
- **前提・制約**:
  - 技術的実装難易度や現行制約による早計な枝刈りを避け、まず「Android PWA で他アプリと行き来する執筆者の体験」を軸に全フェーズ（バックグラウンド離脱前・バックグラウンド滞在中・破棄後の復帰開始〜描画〜編集再開・非破棄凍結復帰・状態連続性）を網羅する。
  - M73（文書ダイレクト起動高速化・SWR・PWA 限定最終閲覧復元）および M75〜M80（全体リファクタリング）完了後の最新実装を前提とし、既に実装済みの領域と未着手・残存ギャップを正確に区別する。
  - 各観点の実現可能性・具体的手法・メリット／デメリットの詳細技術評価および採否決定は後続の M82 で実施する（M81 は観点の網羅的抽出・分類・課題構造化までを責務とする）。
- **作業項目**:
  - Android Chrome（WebAPK / Chrome PWA）のアプリ切替・バックグラウンド凍結（Page Lifecycle `hidden` / `freeze` / `resume` / `discard`）・LMK プロセス破棄の挙動整理、および現行 TamaTsuzura クライアント実装（起動フロー・メモリ保持・状態永続化・UI 復元）の現状棚卸し。
  - 既知の 2 観点（文書ダイレクト起動のさらなる高速化、使用中メモリ使用量の節約）の細分化と、それ以外の UX 改善観点（復帰までの体感待ち時間・視覚的連続性、編集コンテキスト・操作状態の完全復元、バックグラウンド遷移時のメモリ退避・データ保護、再認証・同期・通知ノイズ軽減、PWA 起動インフラ・OS 連携等）の網羅的洗い出し。
  - 成果物 `docs/project/android-pwa-switching/README.md` および `docs/project/android-pwa-switching/perspectives.md` の作成、`deliverable-review` による網羅性・整合性レビューと指摘反映、および完了アーカイブ（`docs/project/history/M81.md`・`docs/project/history/README.md`・`docs/PROJECT.md` 同期）。
- **完了条件**: `docs/project/android-pwa-switching/perspectives.md` に Android PWA アプリ切替にまつわる現状分析と網羅的な UX 改善観点一覧（ID・カテゴリ・対象フェーズ・ユーザー痛点・現行実装とのギャップ）が整備され、`deliverable-review` を通過して完了アーカイブされていること。

---

## M82: Android PWA アプリ切替 UX 改善の技術評価・採否決定および実装マイルストーン起票
- **目的**: M81 で洗い出した全 UX 改善観点について、現行 TamaTsuzura（GHC Wasm + Miso + CodeMirror 6 + IndexedDB + Service Worker + CGI/Warp）および Android Chrome PWA の仕様・実測データに基づき実現可能性・具体的手法・メリット・デメリット・期待効果・リスクを詳細に調査・比較評価し、ユーザーとの合意のうえで実行する改善を選択して後続の実装マイルストーン（M83〜）を起票する。
- **前提・制約**:
  - 推測に頼らず、現行コードベース（Wasm バイナリサイズ・ビルド設定・RTS メモリ・JS/CSS バンドル・起動ウォーターフォール・メモリ常駐オブジェクト・ライフサイクル処理）の調査・実測ベースラインと Android Chrome / Web 標準仕様の根拠に基づいて評価する。
  - CGI 最優先・厳格 CSP / Trusted Types・オフライン同期のデータ保護境界（M33）・PC 2 ペイン／通常ブラウザ複数タブ非干渉（M73）といった [REQUIREMENTS.md](../REQUIREMENTS.md) の根幹要件とのトレードオフを明示する。
  - 採否決定（Phase 2）は必ずユーザーと合意のうえ確定し、見送り・先送りとした観点も判断理由と再検討トリガを含めてドキュメント（および必要に応じて [backlog.md](./backlog.md)）へ永続化する。
- **作業項目**:
  - **Phase 1（技術調査・ベースライン計測・評価カタログ作成・客観レビュー）**:
    - 現行クライアントの起動クリティカルパス内訳（HTML/JS/CSS/Wasm ロード・Wasm コンパイル／初期化・GHC RTS ヒープ・Miso 初回描画・CodeMirror 6 マウント・IDB/API 待機）およびメモリ使用内訳（Wasm リニアメモリ・GHC RTS ヒープ・JS/CodeMirror ヒープ・DOM・キャッシュ構造）の実態調査・ベースライン計測を実施する。
    - M81 の全観点について、実現可能性（可／条件付き可／不可・制約大）、具体的な実装手法案、期待効果、メリット、デメリット（複雑性・保守性・互換性・トレードオフ）、実装規模目安、依存関係を整理した `docs/project/android-pwa-switching/evaluation.md` および推奨採用セット・マイルストーン分割案（M83〜案）を作成する。
    - `deliverable-review`（独立コンテキスト読み取り専用サブエージェント）で技術的妥当性・根拠の正確性・見落としの有無を検証し、指摘事項を反映する。
  - **Phase 2（ユーザーとの採否決定・実装マイルストーン M83〜 起票・完了アーカイブ）**:
    - `perspectives.md`・`evaluation.md` と推奨採用案・マイルストーン分割案をユーザーへ提示し、対話を通じて実行対象・見送り対象を決定する。
    - 採否結果と判断理由を `docs/project/android-pwa-switching/evaluation.md`（および `README.md`）へ確定記録し、先送り・再検討対象を [backlog.md](./backlog.md) へ反映する。
    - 採用項目について `add-milestone` スキルで実装マイルストーン（M83〜）を `docs/project/milestones.md`・[PROJECT.md](../PROJECT.md) へ起票し、`deliverable-review` による整合性検証を経て M82 を完了アーカイブ（`docs/project/history/M82.md`・`docs/project/history/README.md`）する。
- **完了条件**: `docs/project/android-pwa-switching/evaluation.md` に M81 全観点の実現可能性・手法・メリット・デメリット・根拠・採否判断理由が網羅され、ユーザー合意のもとで実装マイルストーン（M83〜）が起票され、関連ドキュメントの整合性確認および `deliverable-review` を通過して M82 が完了アーカイブされていること。

---

## M83: Android PWA 起動即効高速化・SW バイパス・Page Lifecycle／実機診断基盤
- **目的**: M82 の実測ベースラインで特定した、Wasm 本体大規模改修なしで即効効果が得られる起動クリティカルパス上のボトルネック（合成 `Response` ラッパ・起動後直列 IDB 読込・巨大単一 JSON 往復・起動時 12 本個別 `io`・`editor-bridge.js` の余剰 166.8 KiB と二重 `EditorState.create`・Service Worker コールド起動）を一掃するとともに、後続 M84〜M86 の前提となる Page Lifecycle API 基盤（`freeze`/`resume`/`document.wasDiscarded`）および Android 実機向け診断画面を整備する。
- **前提・制約**:
  - **セキュリティ境界（M33）と通常ブラウザ非干渉（M73）の厳守**: Wasm 並列 IDB プリリードは単回消費（one-shot）・有効期限内 `CachedAuthProfile` および `ownerId` 一致を厳格照合し、401・別ユーザー検知・ログアウト時は即座に破棄する。レジューム判定は `document.wasDiscarded` または PWA スタンドアロン＋`pwaLastDoc` に限定する。
  - **SW Static Routing API の `Vary: Accept-Encoding` 検証ゲート（要件 3-2）**: `/api/*`・`/api.cgi/*` の `source: "network"` バイパスと `sw.js` 内部メモ化は無条件導入しつつ、ハッシュ付き静的アセット（`.js`/`.mjs`/`.css`/`.wasm`）の `source: { cacheName: CACHE_NAME }` ルート（非キャプチャ・拡張子別ワイルドカード＋`requestMethod: "GET"`＋`search: ""`）は Apache `.htaccess` の `Vary: Accept-Encoding` 下でのオフライン起動検証を必須ゲートとし、オフラインミスが発生する場合は無理に有効化せず安全性を最優先する。また待機中 SW の自動 `skipWaiting()` は未制御含むクライアント 0 件時のみに厳格限定する。
  - **CodeMirror Markdown 機能回帰防止**: `@codemirror/lang-markdown` の `markdown()`／モジュールトップレベル `htmlNoMatch` 経路を排して `@lezer/markdown`（`GFM` + `parseCode`）＋`LRLanguage`＋`LanguageSupport` で直接構成する際、`markdownKeymap`（`Enter`/`Backspace` リスト継続）・`pasteURLAsLink`・既存ルビ／傍点ハイライト・フェンスコードブロックハイライトの無回帰をテストし、`esbuild --metafile` で HTML/JS/CSS Lezer パーサ群（~131.2 KiB）の完全除去を確認する。
  - **厳格 CSP / Trusted Types・Safari / iOS 互換性維持**: `addRoutes`・`freeze`/`resume`・`wasDiscarded`・`performance.memory` 等の非対応ブラウザ環境で安全にフォールバックする。
- **対象観点（6 観点＋`P-MEM-04` 一部）**: `P-BOOT-01`, `P-BOOT-03`, `P-BOOT-04`, `P-BOOT-06`, `P-SYNC-04`, `P-PWA-05`, `P-MEM-04`（JS バンドル削減分）
- **作業項目**:
  - **Phase 1（Page Lifecycle 基盤・実機診断可視化・直接 `Response` Wasm インスタンス化：`P-SYNC-04`, `P-PWA-05`, `P-BOOT-01`）**:
    - `src/client/web/bridge/lifecycle.js` へ `freeze` / `resume` イベントを優先度付き調停へ統合し、`bridge/browser-env.js`・`Ffi`・`OfflineSync` へ `wasDiscarded()` ヘルパを公開する（`P-SYNC-04`）。
    - `index.js` および各ブリッジへ軽量な `performance.now()` 起動内訳タイムスタンプ・Wasm リニアメモリ（`instance.exports.memory.buffer.byteLength`）・補助 `performance.memory`・`wasDiscarded`／破棄復帰回数・`navigator.storage.persisted()` 状態の収集基盤を導入し、設定モーダル「アプリ情報」タブへ折りたたみ可能な診断表示＋クリップボードコピー機能を追加する（`P-PWA-05`）。
    - `index.js` の `instantiateWasm` で `new Response(trackedStream, ...)` 合成ラップを撤廃し、`fetch` 実 `Response` を直接 `WebAssembly.instantiateStreaming(response, imports)` へ渡す方式（`AbortController` タイムアウト＋不定進捗表示）へ刷新して V8 Wasm コードキャッシュとインスタンス化高速化を実現する（`P-BOOT-01`）。
  - **Phase 2（Wasm 並列 IDB プリリード・スリムブートストラップ＆生本文分離・起動アクション集約：`P-BOOT-03` 前半）**:
    - `index.js` の `boot()` 冒頭で Wasm ロードと並列に IndexedDB を開き、単一 read-only トランザクション内で `auth_profile` 読取→同一 Tx 内チェイン取得により対象文書 1 件（PWA 復元／`/documents/<id>`、`local-*` 対応）のローカル状態を先行取得する `bridge/boot-idb-prefetch.js`（単回消費・401/別ユーザー破棄）を実装する。
    - `loadDocumentLocalBootstrap` から初回描画不要の `cached_templates`・`user_local_state` をアイドル水和へ分離し、キャッシュ本文・ドラフト本文のメタ JSON＋生本文エンベロープ分離（M79 `RF-CLH-09` 方式）を導入する。
    - `handleInitialize` の同期読取系 `io` アクション群を単一 `BootDeviceSnapshot` FFI 呼び出し＋単一アクションへ集約し、起動時の Miso VDOM 多重再計算を削減する。
  - **Phase 3（`editor-bridge.js` 軽量化・二重 `EditorState.create` 統合・SW Static Routing・レジューム演出・計測＆アーカイブ：`P-BOOT-03` 後半, `P-MEM-04` 一部, `P-BOOT-04`, `P-BOOT-06`）**:
    - `editor/extensions.js` の Markdown 言語サポートを `@lezer/markdown` + `LRLanguage` + `LanguageSupport` 直接構成へ刷新して未使用 HTML/JS/CSS Lezer パーサ群（~131.2 KiB）を除去し、`countCodePointsFromIter` を極小モジュールへ切り出したうえで `macro-engine.js`＋`editor/macro-runner.js`（35.6 KiB）をオンデマンド動的 `import()` 化（`build-assets.mjs` / `sw.js` 遅延チャンク対応含む）する。さらに `editor-entry.js`（`mount()` L1049–L1055・`syncDocument()` L1345–L1352）の二重 `EditorState.create` を `Text.of` ベースの単一構築へ統合し、`print.css` の `media="print"` 分離等の安全な CSS 最適化を検討・適用する。
    - `sw.js` へ Static Routing API（`event.addRoutes`：`/api/*`・`/api.cgi/*` の `network` バイパス、および `Vary: Accept-Encoding` オフライン検証ゲートを通過した場合のハッシュ付き静的アセット `cacheName` ルート）、`CACHE_NAME` / 許可パス `Set` のモジュールスコープメモ化、および 0 クライアント限定 `skipWaiting()` を導入する（`P-BOOT-04`）。
    - `document.wasDiscarded` または PWA スタンドアロン復元時のブート演出を最適化し、250〜300 ms 遅延進捗表示・穏やかな再開スケルトン表現へ改善する（`P-BOOT-06`）。
    - CPU 4x Playwright ベンチマークで M80 ベースライン（1.62 秒）からの短縮幅と `editor-bridge.js` 削減量を前後実測し、`scripts/check.sh`・Playwright E2E・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md`・`docs/BROWSER_COMPATIBILITY.md` §2-6・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M83.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: 対象 6 観点＋JS バンドル削減が実装され、`editor-bridge.js` の HTML/JS/CSS パーサ群除去（`esbuild --metafile` 確認）・直接 `Response` 渡し・並列 IDB プリリード・起動アクション集約・SW バイパス（`Vary` オフライン無回帰）・実機診断画面・レジューム演出が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M84: Android PWA Wasm バイナリ＆メモリフットプリント抜本削減（LMK 耐性強化）
- **目的**: Android LMK によるバックグラウンド破棄頻度を下げつつ起動速度をさらに引き上げるため、M82 で特定した 2 層メモリ構造（縮小不可の Wasm コード／リニアメモリ vs GC で最大 72% 縮小する JS ヒープ）へ抜本対処し、本番 Wasm バイナリサイズ・関数数・Wasm リニアメモリ高水位線・JS/DOM 常駐およびバックグラウンド時メモリを大幅に削減する。
- **前提・制約**:
  - **`wizer` プリイニシャライズは不採用確定（M82 合意）**: `wasi.initialize` 所要時間（4x で 27.7 ms）に対し `data` 最大 +8.44 MiB 膨張で逆効果のため実施しない。
  - **型安全性と機能無回帰**: `WorkspaceState`（107 フィールド）のドメイン別サブレコード分割は `-Wall -Werror` と既存全テスト無回帰で段階実施する。型安全な I18n カタログを破壊する変更を行う場合は事前にトレードオフと削減効果を実測比較する。
  - **GHC RTS チューニング実測ゲート（`P-MEM-02`）**: `-no-hs-main -optl-mexec-model=reactor` 環境でどの注入経路（`wasi-shim.js` `GHCRTS`＋`-rtsopts` / 極小 C スタブ `ghc_rts_opts` / `-with-rtsopts`）が実効するかを最初に検証し、CPU 4x での打鍵・プレビュー・起動レイテンシ悪化が許容内に収まる設定のみを採用する。
  - **オフライン機能とフォアグラウンド体験維持**: モバイルキャッシュ上限縮小後も全キャッシュ文書は IndexedDB から問題なく閲覧でき、フォアグラウンドでのプレビュー⇔編集往復中の Undo 履歴（`preservedMountState`）は破壊しない。
- **対象観点（6 観点）**: `P-BOOT-02`（`wizer` 除く）, `P-MEM-01`, `P-MEM-02`, `P-MEM-03`, `P-MEM-04`（残り）, `P-MEM-05`
- **作業項目**:
  - **Phase 1（ビルド最適化検証・`ghc_wasm_jsffi` 除去・`WorkspaceState` サブレコード分割：`P-BOOT-02`, `P-MEM-01`）**:
    - `scripts/build-wasm.sh` で `post-link.mjs` 抽出完了後に `ghc_wasm_jsffi` カスタムセクション（-110.0 KiB）を除去する。
    - `cabal.project.wasm` の最適化フラグ（`-O1` vs `-O2`、`-funfolding-use-threshold`、`-split-sections` / `--gc-sections`、`shared: True` の影響有無）を実測比較して最適設定を選定する。
    - `WorkspaceState`（107 フィールド）をドメイン別サブレコード（エディタ・ドキュメント一覧・オフライン同期・UI パネル・モーダル/バッチ・設定等）へ段階分割し、`.o` コード 35.7% を占める `Client.Update.*` の巨大レコード更新展開を大幅に削減する。あわせて `Common` / `View` / `I18n` / 不要 `deriving (Eq)` のコード・`data` サイズ削減施策を実測しつつ適用する。
  - **Phase 2（GHC RTS チューニング・Haskell キャッシュ最適化・JS/CodeMirror 常駐メモリ削減：`P-MEM-02`, `P-MEM-03`, `P-MEM-04` 残り）**:
    - `P-MEM-02` 実測ゲートを通過した RTS 設定（`-c` コンパクト GC・`-F`・`-A`・`-I0` 等の最適値）を導入し、`wasi.initialize` 直後および長文編集時の Wasm リニアメモリ高水位線を抑止する。
    - モバイル狭幅／粗ポインタ環境向けに `cachedDocLru`（8→2 件）・`EtagCache`（32 件/4 MiB→8 件/1 MiB/単体 256 KiB）の動的上限を導入し、非表示パネル閉鎖・文書切替時の `previewCache` / `outline` / `writingStats` / `viewCache` 旧参照クリアおよび `storedDrafts` メタ／本文分離を実施する（`P-MEM-03`）。
    - `code-languages.js`（13 言語 StreamLanguage）のコードブロック含有時オンデマンド生成化、モバイル向け CodeMirror `history` 深度／サイズ有界化、および一覧表示・別文書切替時の `preservedMountState` 解放を実装する（`P-MEM-04` 残り）。
  - **Phase 3（バックグラウンド遷移時 `hidden`/`freeze` メモリ解放・前後実測＆アーカイブ：`P-MEM-05`）**:
    - `visibilitychange: hidden`（軽量即解放＋短時間デバウンス）および `freeze`（M83 `P-SYNC-04` 連携による即解放）時に、ドラフト・カーソルフラッシュ完了後、Haskell 側の非アクティブキャッシュ／`EtagCache`／非表示 `viewCache` クリア＋`System.Mem.performMajorGC`（`JSVal` 早期最終化）と、JS/DOM 側の非表示 `preservedMountState` 解放（紐づく `WeakMap` 3 種の自動 GC 回収促進）・非表示プレビュー DOM クリア・プレビューブロック計測キャッシュ解放を実行する。
    - M80 / M83 ベースラインに対する本番 Wasm サイズ（raw/br/関数数）・Wasm リニアメモリ・JS ヒープ推移・CPU 4x 起動時間を前後実測し、`scripts/check.sh`・Playwright E2E・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md`・`docs/project/architecture.md`・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M84.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: 本番 Wasm バイナリ・関数数・Wasm リニアメモリ高水位線・JS ヒープ（特にバックグラウンド遷移後）がいずれも定量改善され、オフライン保護・フォアグラウンド操作性を損なうことなく `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M85: Android PWA 切替同期・状態連続性・モバイル操作性・`launch_handler`
- **目的**: 他アプリとの頻繁な切替・バックグラウンド凍結・プロセス破棄復帰の前後を通じて、編集コンテキスト（選択範囲・スクロール・検索・折りたたみ等）の完全な連続性、離脱時のデータ保護・無駄な通信の削減・復帰ノイズ解消、Android 特有の「戻る」ジェスチャ誤終了防止・分割画面計測整合、および `launch_handler` による生存クライアント再利用を一貫して実現する。
- **前提・制約**:
  - **M33 セキュリティ境界と M73 通常ブラウザ非干渉**: 新たに保存する UI コンテキスト（選択範囲・スクロール・検索クエリ・折りたたみ・一覧フィルタ等）は `(appBasePath, ownerId, docId)` で分離し、ログアウト・401 失効・退会・別ユーザー切替時に即時全消去する。PWA 履歴補完は PWA スタンドアロンモードの `/` 復元時限定とし通常ブラウザの戻る履歴へ干渉しない。
  - **WHATWG Fetch `keepalive` 累積 64 KiB 制約**: `keepalive: true` は同時 in-flight 全リクエスト合算 64 KiB 上限のため、`PUT /api/me/cursors` を優先して合算バイト予算を管理し、超過するペイロード（最大 256 KiB の `UserPreferencesPayload` 等）は通常 `fetch` へ自動フォールバックする。
  - **Android Chrome History Manipulation Intervention（`P-STATE-06`）**: 起動直後の無操作 `pushState` は Chrome にスキップされる仕様のため、`CloseWatcher` による UI 階層クローズと初回ユーザー操作（transient user activation）後の遅延履歴深さ 2 補完を組み合わせ、Android 実機検証ゲートで挙動を確認する。
  - **iOS Safari 互換維持**: `mobile-viewport.js` 改修時は既存の iOS 回避策（[BROWSER_COMPATIBILITY.md](../BROWSER_COMPATIBILITY.md) §2-1）を無回帰に保つ。
- **対象観点（11 観点）**: `P-SYNC-01`, `P-SYNC-02`, `P-SYNC-03`, `P-SYNC-05`, `P-STATE-01`, `P-STATE-03`, `P-STATE-04`, `P-STATE-05`, `P-STATE-06`, `P-STATE-07`, `P-PWA-01`
- **作業項目**:
  - **Phase 1（離脱保護・`keepalive`＆クールダウン・Doze／SWR／更新検知・Persistent Storage：`P-SYNC-01`, `P-SYNC-02`, `P-SYNC-03`, `P-SYNC-05`）**:
    - `lifecycle.js` の `freeze` イベントへ優先度 10→20→30 フラッシュ連鎖を接続し、タイトル・フォルダ・タグ `<input>` の離脱時同期回収フォールバックおよび `EditContext` 変換途中バッファ退避の保護・テストを整備する（`P-SYNC-01`）。
    - `handleTabBecameVisible` へ短時間離脱クールダウン（例: 60 秒未満の無駄な `GET /api/me`・設定同期スキップ）を導入し、`Ffi.fetchRaw` へ累積 64 KiB 予算管理付き `keepalive: true` 経路を追加して `PUT /api/me/cursors`・`PUT /api/me/preferences` の離脱時送信成功率を高める（`P-SYNC-02`）。
    - 復帰直後の Doze 揺らぎ（`navigator.onLine === true` 時のネットワークエラー）に対する 1 回短時間リトライ、SWR 確認中（`ModeSwrPending` / `swrPendingSave`）の明示的視覚フィードバック（[backlog.md](./backlog.md) 連動）、およびクールダウン経過後復帰時のクリーン文書 `ETag` `304` 更新検知（`refreshSelectedDocumentIfClean`）を実装する（`P-SYNC-03`）。
    - 認証済みアイドル時の静かな `navigator.storage.persist()` 要求と診断表示連携を追加する（`P-SYNC-05`）。
  - **Phase 2（選択範囲・スクロール・検索・折りたたみ・一覧コンテキスト・復帰視認性復元：`P-STATE-01`, `P-STATE-03`, `P-STATE-04`, `P-STATE-05`）**:
    - ローカルカーソル記憶へ選択範囲（`selectionAnchor`/`selectionHead`）・相対先頭表示行（`topVisibleLine`）・プレビュー縦書き／横書きスクロール位置（`previewScrollTop`/`previewScrollLeft`/`[data-source-line]`）を後方互換拡張し、離脱時保存・復帰時復元を実装する（`P-STATE-01`）。
    - 検索・置換パネル状態とクエリ（`P-STATE-03`）、コード折りたたみ行範囲（`foldedRanges`）・インスペクタタブ・一覧画面フィルタ／スクロール位置（`P-STATE-04`）を所有者分離＋401/ログアウト消去付きで復元する。
    - 破棄復帰時の復元カーソル行ハイライトアニメーションと、直前フォーカス中だった場合のワンタップ「続きを入力」再開導線を実装する（`P-STATE-05`）。
  - **Phase 3（Android「戻る」ジェスチャ・分割画面ビューポート整合・`launch_handler`・検証＆アーカイブ：`P-STATE-06`, `P-STATE-07`, `P-PWA-01`）**:
    - `ActiveModal`/`ConfirmDialog`/`ActiveMenu`/`inspectorTab`/`searchPanel` へ `CloseWatcher` を統合し、PWA スタンドアロン `/` 復元時の初回ユーザー操作後遅延履歴深さ 2 補完を実装する（`P-STATE-06`）。
    - `mobile-viewport.js` へ `onVisible`/`onPageShow` 再同期、フォーカス中分割画面移行時の `baselineHeights` 誤保持修正（`innerHeight` 縮小と `visualViewport.height` 低下の分離）、および極小縦幅向け最小高さ CSS 調整を実装する（`P-STATE-07`）。
    - `manifest.webmanifest` へ `launch_handler: { client_mode: ["focus-existing", "auto"] }` を追加し、`window.launchQueue.setConsumer` をサブディレクトリ正規化・未保存確認保護（`PendingNavigation`）付き SPA ルーティングへ接続する（`P-PWA-01`）。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md` の Android 実機「戻る」／分割画面／Doze 検証手順・`docs/BROWSER_COMPATIBILITY.md`・`docs/project/backlog.md`・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M85.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: 対象 11 観点すべてが実装され、離脱時データ保護・クールダウン＆合算 64 KiB `keepalive`・Doze/SWR/更新検知・編集コンテキスト復元・`CloseWatcher`＋遅延履歴補完・分割画面計測整合・`launch_handler` が `scripts/check.sh`・Playwright E2E（iOS/WebKit 無回帰含む）・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M86: Android PWA 即時閲覧シェル（案 A）・Undo 履歴永続化・App Shortcuts
- **目的**: M83〜M85 で実現した物理起動短縮・LMK 耐性・状態連続性の上積みとして、破棄復帰直後の体感待ち時間を約 0.2 秒へ縮める即時閲覧シェル（案 A）、破棄を跨いだ有界 Undo/Redo 履歴復元、およびホーム画面アイコン長押しからのダイレクト起動（PWA App Shortcuts）を実装し、Android PWA 執筆体験を仕上げる。
- **前提・制約**:
  - **即時閲覧シェルは案 A（読み取り専用スナップショット）限定（M82 合意）**: 案 B（先行入力）は高複雑性・IME 途切れリスクのため採用せず [backlog.md](./backlog.md) へ保留済み。案 A では M33 セキュリティ境界（有効期限内 `CachedAuthProfile`＋`ownerId` 一致のみ表示、401／別ユーザー検知時は即時消去）を厳守し、未保存 `storedDraft` / `pendingSave` が存在する場合は `cached_doc_bodies` より優先して最新未保存本文を表示する。
  - **有界 Undo 履歴の安全性**: `view.state.toJSON({ history: historyField })` / `EditorState.fromJSON` の保存対象は直近ステップ数・最大バイト上限（例: 256〜512 KiB）で厳格に有界化し、本文ハッシュ一致時のみ復元、他端末更新・文書削除・ログアウト・401 失効・別ユーザー切替時は即時破棄する。
  - **App Shortcuts の安全な遷移**: クエリ（`?action=new` / `?action=list`）処理後は即座に `history.replaceState` で URL を掃除し、未認証・オフライン・未保存ドラフト存在時は既存の確認保護フローへ接続する。
- **対象観点（3 観点）**: `P-BOOT-05`（案 A）, `P-STATE-02`, `P-PWA-04`
- **作業項目**:
  - **Phase 1（Wasm 起動前 0.2 秒即時閲覧シェル案 A：`P-BOOT-05` 案 A）**:
    - M83 の並列 IDB プリリード完了時点（t ≈ 150〜250 ms）で、有効期限内 `CachedAuthProfile` と所有者一致文書（未保存 `storedDraft` / `pendingSave` 優先）がある場合、実エディタと同一テーマ・フォント・余白でタイトル＋本文テキスト＋控えめな起動中インジケータおよび直前スクロール位置を DOM 描画する即時閲覧シェルを実装する。
    - Miso + CodeMirror 6 マウント完了時の無縫合差し替え（1 フレームちらつき防止）および 401／期限切れ／別ユーザー時の即時消去テストを整備する。
  - **Phase 2（有界 Undo / Redo 履歴の破棄耐性：`P-STATE-02`）**:
    - `hidden` / `freeze` / `pagehide` 時（および必要に応じアイドル時）に、M84 `P-MEM-05` の `preservedMountState` 解放より前の優先順位で（プレビュー単体モード等でアンマウント中の場合は `preservedMountState` から参照し）、上限バイト数・ステップ数以内の現在文書 Undo/Redo 履歴スナップショット（`historyField`）を本文ハッシュ・所有者 ID 付きで IndexedDB へ退避する。
    - 破棄復帰時に本文ハッシュが完全一致した場合のみ `EditorState.fromJSON` で Undo/Redo 履歴を復元し、サイズ超過・不一致・401・ログアウト・文書削除時の安全破棄を単体テストおよび E2E で検証する。
  - **Phase 3（PWA App Shortcuts・総合検証＆完了アーカイブ：`P-PWA-04`）**:
    - `manifest.webmanifest` へ `shortcuts`（「新規文書を作成」`./?action=new`・「文書一覧を開く」`./?action=list`）を追加し、初回起動および M85 の `launchQueue` 双方でアクションクエリを処理（即時 `replaceState` 掃除・未保存変更保護付き、かつ `?action=new` / `?action=list` 起動時は M86 Phase 1 の直前文書即時閲覧シェルを抑止）する。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md`・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M86.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: 0.2 秒即時閲覧シェル（案 A・ドラフト優先・M33 境界厳守）、有界 Undo/Redo 履歴復元、および PWA App Shortcuts が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M87: 文書起動時の視覚的ちらつき解消（即時閲覧シェル廃止・本画面 1 回描画統一）
- **目的**: 特定文書をデフォルトで開く起動（`/documents/<id>` ダイレクト起動および PWA スタンドアロン前回閲覧文書復元）において、Wasm 起動前に一瞬だけ生の `<pre>` テキスト簡易枠（M86 で導入した即時閲覧シェル `#tt-instant-shell`）が表示されてから本画面（フル UI・CodeMirror 6 または Markdown プレビュー HTML）へ再構築される 2 段階描画のちらつきを解消し、常に本画面への滑らかな 1 回描画へ統一する。あわせて不要となる即時閲覧シェル実装・スタイルを撤去し、初期 JS/CSS バンドルと保守複雑性を削減する。
- **前提・制約**:
  - **並列プリフェッチ・プリリード・同期スナップショット参照およびレジューム起動演出の維持**: M73 の JS 先行 HTTP プリフェッチ（`bridge/boot-prefetch.js`）、M83 の Wasm 並列単一トランザクション IndexedDB プリリード（`bridge/boot-idb-prefetch.js`）、および `P-BOOT-06` のレジューム起動演出（`document.wasDiscarded` または PWA 前回文書復元時の穏やかなスケルトン＋280 ms 遅延進捗表示）はそのまま維持し、起動速度を一切退行させない。なお `boot-idb-prefetch.js` のプリリード結果同期参照（`instantSnapshotRef` / `peekInstantSnapshot` 相当）は後続 M88 Phase 1 の同期ブートストラップで流用するため削除せず保持（必要に応じて汎用名へ整理）し、さらに `boot-prefetch.js` での HTTP 401/403 および HTTP 200 ユーザー不一致検知（旧 `instantShell.onServerAuthOutcome` が担っていた遮断連携）を `boot-idb-prefetch.js` 側へ直接引き継いでフェイルクローズ境界を維持する。
  - **PWA App Shortcuts クエリ抑止判定の無回帰移設**: `boot-idb-prefetch.js`・`boot-prefetch.js`・`index.js` が `instant-shell.js` から参照している `?action=new|list` 抑止ヘルパは、循環依存が生じない軽量リーフモジュール `bridge/pwa-restore.js`（または `pwa-navigation.js`）へ適切に移設・改名し、M86 Phase 3 の App Shortcuts 挙動を無回帰に保つ。
  - **Miso 初回マウント境界でのフラッシュ防止と M88 との役割分担**: `index.js` が `hs_start()` 直前に `document.body.textContent = ""` してから Miso が初期状態（`SessionBooting`）→ 文書表示（`SessionWorkspace`）へ遷移する区間で、`Client/View.hs` の認証確認カード（`.tt-auth-card.tt-auth-checking`、`styles/components/header.css`）の一瞬露出や白画面フラッシュが起きないよう視覚遷移を整える（M87 ではレジューム演出から本画面への視覚遷移統一までを担保し、`SessionBooting` 初回 VDOM 描画自体の排除は M88 Phase 1 で実施する。また PC 2 ペイン展開時の左サイドバー遅延読込に伴う視覚変化は本マイルストーンのスコープ外とし、[backlog.md](./backlog.md) で管理する）。
  - **診断指標とテスト・ドキュメント整合**: 設定モーダル「アプリ情報 → パフォーマンス・メモリ診断」および `Ffi.hs` / `diagnostics.js` / `I18n/Settings.hs`（`versionFieldInstantShellReady`）の即時閲覧シェル関連項目（`instantShellReadyMs` / `instantShellShown`）を廃止に合わせてクリーンに整理し、既存単体テスト・E2E・手動テスト手順を一貫更新する。
- **作業項目**:
  - **Phase 1（即時閲覧シェル `#tt-instant-shell` の撤去と本画面 1 回描画フローの整備）**:
    - `src/client/web/bridge/instant-shell.js` および `styles/base.css`・`styles/tokens.css`（`--tt-z-instant-shell`）・`messages.js` 等から `#tt-instant-shell` 描画・監視ロジック・専用スタイル・文言を撤去し、App Shortcuts クエリ判定ヘルパを `bridge/pwa-restore.js` 等へ移設する。
    - `index.js`・`browser-bridge.js`・`boot-prefetch.js`・`boot-idb-prefetch.js`（同期スナップショット peek 保持＋HTTP 401/403 および HTTP 200 別ユーザー不一致時の即時無効化連携を含む）・`offline-store.js`・`editor-entry.js`・`diagnostics.js`・`Ffi.hs`・`View/Settings.hs`・`I18n/Settings.hs` から `instantShell` 連携フックと診断表示項目を整理し、レジューム起動演出（280 ms 遅延進捗）から Miso 本画面（編集／分割／プレビュー各モード）へ中間テキスト表示なしで 1 回遷移する構成へ統一する。
    - `hs_start()` 〜 Miso 初回マウント間（`Client/View.hs` の `.tt-auth-checking` および `styles/components/header.css` 含む）で認証確認カードや空白フレームがちらつかないことを確認・調整し、Haskell / Node.js 単体テスト（`src/client/test/ApiRoutingSpec.hs`・`src/client/web/boot-recovery.test.mjs`・`browser-bridge.test.mjs`・`editor/editor-modules.test.mjs`）を更新する。
  - **Phase 2（Playwright E2E 検証・バンドル削減確認・ドキュメント同期＆完了アーカイブ）**:
    - Playwright E2E（`52-m86-instant-shell-and-undo-persistence.spec.mjs` 等の改訂・追加）で、`/documents/<id>` ダイレクト起動および PWA スタンドアロン復元時に編集・分割・プレビュー単体の全モードで仮の生テキスト表示が出ず本画面が 1 回で描画されること、ならびに有界 Undo 履歴復元・App Shortcuts・M33 セキュリティ境界が無回帰であることを検証する。
    - `browser-bridge.js` / `styles.css` の初期バンドル削減量と起動時間（`firstEditorReadyMs`）無回帰を確認し、`scripts/check.sh`・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M87.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: `/documents/<id>` ダイレクト起動および PWA 前回閲覧文書復元において、編集・分割・プレビューいずれの表示モードでも仮テキスト表示や中間画面のちらつきなしに本画面が 1 回で描画され、初期 JS/CSS バンドル削減および Undo 履歴永続化・App Shortcuts・M33 セキュリティ境界の無回帰が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M88: 文書表示起動の物理高速化（Miso 同期ブートストラップ・プレビュー時 CodeMirror 遅延構築・CSS クリティカル分割）
- **目的**: M83・M84・M87 完了後も残存している起動クリティカルパス上の物理ボトルネック 3 点（① `hs_start` 後の `SessionBooting` 中間 VDOM 描画と初期非同期アクション往復、② `ModePreview` 起動時の非表示 CodeMirror 6 全文 State 構築＋Lezer 構文解析の二重実行、③ 初回文書表示に不要なスタイル約 55%［生バイト計約 192 KiB / 350 KiB］を含む単一レンダーブロッキング `styles.css`）を解消し、文書表示・編集可能到達までの実時間をさらに短縮する。
- **前提・制約**:
  - **M33 セキュリティ境界・SWR 整合性・通常ブラウザ非干渉（M73）の厳守**:
    - `hs_start` 時の同期ブートストラップ注入は、`boot-idb-prefetch.js` が既に解決済みかつ有効期限内 `CachedAuthProfile`・所有者一致・並列 `GET /api/me` 未失効（HTTP 401/403 に加え、HTTP 200 かつ `X-TamaTsuzura-User-Id` またはボディ `user.id` 不一致のケースも確実に拒否・破棄）を満たす場合のみ適用し、IDB 未解決時や対象外ルート（通常ブラウザ `/`・`/shared/<token>`・`?action=new|list` 等）では既存の非同期起動フローへ完全フォールバックする。
    - 同期ブートストラップ経路でも、冗長ドラフト掃除・拡張設定反映・ブラウザ URL 同期・初期エディタ／プレビュー同期・並列 `GET /api/me` 応答時の昇格／降格／401 多層防御リセット（`Update/Swr.hs`）が一切欠落しないことを保証する。
  - **`ModePreview` 遅延構築時の DOM 不変条件・状態連続性・Undo 履歴・離脱保護の無回帰**:
    - 初回を `ModePreview`（プレビュー単体）で開く場合は、`ModeEdit` / `ModeSplit` への切替時（または十分なアイドル後）まで CodeMirror 6 の `EditorState.create` / `EditorView` 生成を遅延して初回プレビュー描画を最速化する。その際、`View/Editor.hs` の `.tt-workspace` 内における `<tt-codemirror-editor>` 親スロット（子要素インデックス 1）の不変性を維持し、`editor-entry.js` Custom Element の `connectedCallback()` 側で遅延マウント境界を制御することで、編集／プレビュー切替やインスペクタ開閉時の DOM 再マウントを防止する。
    - M86 Phase 2 のステージ済み有界 Undo 履歴（`bridge/undo-history.js`）・保存済みカーソル／選択／折りたたみ位置・プレビュー内検索・タスクチェックボックス操作・離脱時フラッシュ／リビジョン操作時の整合性、および一度 `ModeEdit` / `ModeSplit` でマウントした後のフォアグラウンド往復時の Undo・カーソル保持を完全に維持する。
  - **CSS クリティカル分割における厳格 CSP・`@layer` 順序・Service Worker・Apache CGI `setup.sh` 整合**:
    - 厳格 CSP（`script-src-attr 'none'` によりインラインスクリプトおよび `onload="..."` 等のインラインイベントハンドラ禁止）、正規の CSS `@layer` カスケード宣言順序（`tokens, base, components, layout, density, utilities, print`：分割した非クリティカル CSS 先頭でも同一順序宣言を維持）、および CodeMirror 6（`.cm-*`）のランタイム `style-mod` と共存するための意図的 unlayered 方針（`styles.css` L4–L6）を厳守する。
    - `src/client/web/build-assets.mjs`（`REQUIRED_INDEX_MARKERS`・ハッシュ付与・`.br`/`.gz` 事前圧縮）・`src/client/web/sw.js`（`APP_SHELL_ASSETS` プリキャッシュおよび Static Routing での 12 桁ハッシュ付き分割 CSS 完全一致リテラルパス登録）・`deploy_assets/setup.sh`（`index.html` の CSS マーカー検証 L398、`rel="(module)?preload" href="/..."` 正規属性順序検証 L402–L406、およびサブディレクトリ `PUBLIC_URL_PATH` 置換 L573）を一体更新し、オフライン起動時の 100% キャッシュヒットとモーダル／差分／インスペクタ開閉時の未スタイル表示（FOUC）ゼロを保証する。
- **作業項目**:
  - **Phase 1（Miso 初回マウントの同期ブートストラップ統合）**:
    - `boot-idb-prefetch.js` / `boot-prefetch.js` / `browser-bridge.js` と `Ffi.hs` / `OfflineSync` / `Main.hs` / `App.hs` / `Update/Auth.hs`（`handleInitialize` での同期初期化済み判定・状態リセット抑止、および必要に応じた `Update/Nav.hs`）/ `Update/Swr.hs` を連携させ、`hs_start` 時点で端末スナップショット（`BootDeviceSnapshot`）および解決済み単一文書ローカルブートストラップが揃っている場合は 1 回の同期 FFI で初期 `ClientState`（`SessionWorkspace (ModeSwrPending ...)`、初期プレビューキャッシュ／執筆統計同期済み）を組み立てて `startApp` へ渡す経路を実装する。
    - `SessionBooting` 初回 VDOM 構築→即差し替えの二重計算と初期アクション往復を排除しつつ、マウント直後の初期 Effect（URL 正規化・初期エディタ／プレビュー同期・認証セッション確認接続）、HTTP 401/403・HTTP 200 別ユーザー不一致時のフェイルクローズ遮断、および IDB 未解決時の従来非同期フォールバックを単体テストで網羅検証する。
  - **Phase 2（`ModePreview` 起動時の CodeMirror 6 構築遅延化）**:
    - `View/Editor.hs`（子要素インデックス 1 不変性維持）および `editor-entry.js`（`connectedCallback()` / `syncDocument()` 遅延マウント制御）を改修し、初回起動時の実効表示モードが `ModePreview` の場合に CodeMirror 6 の `EditorState.create`（Lezer Markdown 構文解析含む）および `EditorView` DOM 構築を起動クリティカルパスから外して、Haskell 側の Markdown プレビュー描画とプレビュースクロール復元のみを先行完了させる。あわせて `diagnostics.js` / `Ffi.hs` では既存の `firstEditorReadyMs` の意味を曖昧化せず、プレビュー起動完了を区別して計測・確認できるよう整備する。
    - `ModeEdit` / `ModeSplit` への切替時（および必要に応じたアイドル水和時）に保存済みカーソル・選択・折りたたみ・有界 Undo 履歴を欠損なく引き継いでマウントできること、ならびにプレビュー単体中のタスク切替・検索・離脱フラッシュが無回帰であることを単体テスト・E2E で検証する。
  - **Phase 3（CSS クリティカル分割・前後ベンチマーク実測・総合検証＆完了アーカイブ）**:
    - `src/client/web/styles/` を初回文書表示のクリティカル CSS（`tokens`・`base`・`layout`・`header`・`buttons`・`editor`・`preview` 等の初期描画必須層）と非クリティカル／媒体限定 CSS（`print.css` の `media="print"` 分離、`modals`・`diff`・`inspector`・`sidebar`・`public-share` 等の非ブロッキング読込・事前ロード制御、全分割ファイルでの `@layer tokens, base, components, layout, density, utilities, print;` 順序維持）へ再編し、`build-assets.mjs`・`sw.js`・`deploy_assets/setup.sh`（サブディレクトリ置換・属性順序検証対応）を更新する。
    - CPU 1x / CPU 4x Playwright ベンチマーク（4.5 KiB / 228 KiB 文書、編集起動およびプレビュー起動）で前後実測を行い、さらなる大規模施策（Wasm `Client.I18n` 非使用ロケール外出し等）の再検討判断を [backlog.md](./backlog.md) へ反映する。
    - `scripts/check.sh`・実 CGI セットアップ／オフライン検証・Playwright クロスブラウザ E2E・`deliverable-review`・ドキュメント同期（`docs/MANUAL_TESTS.md`・`docs/project/architecture.md`・`docs/project/features.md`・`docs/project/backlog.md`・`docs/project/android-pwa-switching/README.md`・`docs/project/history/M88.md`・`docs/project/history/README.md`・`docs/PROJECT.md`）を完了する。
- **完了条件**: 同期ブートストラップ統合・`ModePreview` 時の CodeMirror 遅延構築・CSS クリティカル分割が実装され、編集起動・プレビュー起動双方の物理起動時間が定量短縮されるとともに、オフライン動作・Apache CGI サブディレクトリ配備・FOUC ゼロ・Undo/カーソル/SWR/M33 保護が `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M89: アプリケーションアイコン刷新（ファビコン・PWA・iOS・アプリ内ブランド表示）
- **目的**: 暫定ディレクトリ `./tmp/icon/` に用意されたオリジナルのアプリアイコン画像を正式な配信アセット形式・解像度へ整えてリポジトリ内（`src/client/web/` 配下）へ配置し、ブラウザファビコン・iOS ホーム画面アイコン（`apple-touch-icon`）・PWA マニフェスト（`any` / `maskable` / App Shortcuts）・アプリ内 UI（ヘッダおよびログイン／新規登録画面）の全箇所で一貫して新アイコンが表示される状態にする。
- **前提・制約**:
  - **`./tmp/icon/` への非依存**: `./tmp/icon/` は作業用の一時パスであり、ビルドスクリプト・設定・テスト・HTML・コードのいずれからも参照しない。必要なアイコン資産はすべて `src/client/web/` 配下に適切なフォーマットで正式配置する。
  - **背景・セーフゾーン方針（ユーザー確定）**:
    - 通常アイコン（`any` 用 `icon-192.png` / `icon-512.png`、ファビコン `favicon.ico` / `icon-32.png` / `icon-64.png`、およびアプリ内 UI 表示）は元画像の透過背景をそのまま活かす。
    - Android `maskable` アイコン（`icon-maskable-192.png` / `icon-maskable-512.png`）および iOS `apple-touch-icon.png`（180×180）は、透過部分の黒塗りや適応アイコンマスクによる外周クリップを防ぐため、ダーク背景 **`#1f211d`** 上にセーフゾーン余白付き（`maskable` は W3C 80% セーフゾーン内に収まる約 76% スケール、`apple-touch-icon` は約 84% スケール）で生成する。
    - 旧プレースホルダ `src/client/web/icons/icon.svg` は撤去する。
  - **サブディレクトリ配備・オフライン SW・厳格 CSP 整合**:
    - ルート配置（`/`）および Apache CGI サブディレクトリ配置（`/editor/` 等）、ならびに `/documents/<id>`・`/shared/<token>` ディープリンク配下でも全アイコン（HTML `<link>`・`manifest.webmanifest`・アプリ内 `<img>`）が 404 なく解決され、Service Worker プリキャッシュおよび 1 日キャッシュ（`public, max-age=86400`）で配信されること。
- **作業項目**:
  - **Phase 1（アイコンアセット生成・PWA／ファビコン／デプロイ基盤刷新）**:
    - `src/client/web/favicon.ico`（16×16 / 32×32 / 48×48 マルチ解像度 ICO）および `src/client/web/icons/{icon-32.png,icon-64.png,apple-touch-icon.png,icon-192.png,icon-512.png,icon-maskable-192.png,icon-maskable-512.png}` を高品質リサンプリング・`#1f211d` 背景合成で生成・配置し、旧 `src/client/web/icons/icon.svg` を削除する。
    - `src/client/web/index.html`・`src/client/web/manifest.webmanifest`・`src/client/web/build-assets.mjs`・`deploy_assets/setup.sh`・`scripts/{verify-cgi-apache.sh,test-live-api.py}`・JS 単体テスト（`build-assets.test.mjs`・`sw.test.mjs`・`browser-bridge.test.mjs`）を新アイコン構成へ同期更新する。
  - **Phase 2（アプリ内ブランドアイコン表示・総合検証＆完了アーカイブ）**:
    - `TamaTsuzura.Client.View.{Common,Chrome,PublicShare}` および `src/client/web/styles/components/{header,public-share}.css` を更新し、ヘッダ（通常画面・公開共有画面の `TamaTsuzura` タイトル横）およびログイン／新規登録画面に `AppBasePath` 基準の装飾ブランドアイコン（`alt=""`・`aria-hidden="true"`）を表示する（デスクトップ・モバイル・コンパクト密度・全テーマ対応）。
    - Haskell 単体テスト・Playwright E2E・`scripts/check.sh`・`scripts/build-client.sh`・`scripts/verify-cgi-apache.sh`・`deliverable-review` を全件パスさせ、`docs/MANUAL_TESTS.md`・`docs/project/history/M89.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期・完了アーカイブする。
- **完了条件**: `./tmp/icon/` に依存しない正式アイコン資産一式が配置され、ファビコン・`apple-touch-icon`・PWA マニフェスト（`any` / `#1f211d` 背景 `maskable` / App Shortcuts）・アプリ内ヘッダ＆ログイン画面の表示・Apache CGI サブディレクトリ展開・Service Worker プリキャッシュが `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M90: 括弧の開き側削除時に閉じ括弧を連動削除しない挙動変更
- **目的**: エディタ内で `「」` などの括弧ペアの開き側（前側）を `Backspace` で削除した際に後ろの閉じ括弧まで連動削除される挙動を廃止し、開き側のみを削除して閉じ括弧を残すことで意図しない閉じ括弧消失を防ぐ。
- **前提・制約**:
  - **設定オプション不要（一律挙動）**: ユーザー要件により専用の ON/OFF 設定は追加せず、全括弧・引用符ペア（`AUTO_CLOSE_PAIRS`：`「」`・`『』`・`（）`・`【】`・`〈〉`・`［］`・`〔〕`・`()`・`[]`・`{}`・`` `` ``・`""`・`''`）に対して一貫して `Backspace` 連動ペア削除を行わない。
  - **入力時の自動補完・選択囲み・閉じ括弧スキップの維持**: 開き括弧入力時の自動閉じ（例: `「` 入力 → `「」` でカーソル中央、直接入力および IME 確定の双方）、選択範囲の括弧囲み、および閉じ括弧入力時の重複スキップ挙動はそのまま維持する。
  - **キーボードマクロ録画・再生との整合**: 連動ペア削除廃止に伴い `editor-entry.js` のマクロ録画 `Backspace` 二重記録抑止ガードを撤去し、括弧ペア間での `Backspace` が通常の `deleteCharBackward` として 1 ステップ正しく記録・再生されること。
- **作業項目**:
  - **Phase 1（`Backspace` 連動ペア削除の廃止・マクロ録画整合・テスト＆ドキュメント同期・完了アーカイブ）**:
    - `src/client/web/editor/extensions.js` の `buildAutoCloseBracketsExtension` から `Backspace` 連動ペア削除キーマップを撤去し、通常の単一文字削除（単一カーソル・マルチカーソル双方）へ戻す。
    - `src/client/web/editor-entry.js` の `macroKeyObserver` から `autoCloseBracketsExtension` 連動ペア削除前提の `Backspace` 記録スキップ分岐を撤去し、マクロ録画・再生の整合性を保つ。
    - Node.js 単体テスト（`src/client/web/editor/editor-modules.test.mjs`：入力時自動閉じ維持・選択囲み維持・閉じスキップ維持・`Backspace` 時の開き側単独削除［単一／マルチカーソル］・マクロ録画 `deleteCharBackward` 記録）および Playwright E2E（`e2e/tests/39-m63-quality-and-accessibility.spec.mjs`）を追加・実行する。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review` を通過させ、`docs/MANUAL_TESTS.md`（MT-22・MT-75 の同期更新および MT-122 新設）・`docs/LIVE_TESTS.md`・`docs/project/history/M90.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期・完了アーカイブする。
- **完了条件**: `「` や `(` 等の入力時自動補完・選択囲み・閉じスキップ挙動を維持したまま、`「」` 等の開き側を `Backspace` で削除しても閉じ側が消えず（単一カーソル・マルチカーソル・マクロ録画含む）、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M91: 全角空白（`U+3000`）によるインデントの改行時維持対応
- **目的**: `"　ああああ"` のように全角空白（`U+3000`）で始まる行で改行した際、CodeMirror 6 標準の `insertNewlineAndIndent` が `/^\s*/` で全角空白を列数カウントした後に半角スペースへ正規化してしまう不具合を解消し、全角空白による字下げを改行後の次行でも全角空白のまま維持できるようにする。
- **前提・制約**:
  - **全角空白インデントの正確な維持**: 行頭空白に全角空白（`U+3000`）を含む行で `Enter` / `Shift-Enter` / `Mod-Enter` による改行を行った場合、次行へ挿入されるインデント文字を半角スペースへ変換せず、元の行頭空白（単一全角空白・連続全角空白・半角空白／タブとの混在を含む）をそのまま維持する。
  - **既存の改行・Markdown 補助・インデント挙動の維持**: 全角空白を含まない通常行（半角スペース／タブ・無インデント）、Markdown リスト／引用の自動継続（`insertNewlineContinueMarkup`・順序付きリスト連番更新）、Wiki リンク補完の `Enter` 確定、括弧ペア展開（`()` / `[]` / `{}`）、および `Tab` / `Shift-Tab`（`indentMore` / `indentLess`）の挙動はすべて従来通り維持する。
  - **キーボードマクロ録画・再生との整合**: `macro-engine.js` の `applyEditorCommandToDoc` における `insertNewlineAndIndent` 処理でも行頭の全角空白（`U+3000`）を認識・維持し、全角空白行での改行を含むマクロ録画・再生が実編集結果と一致すること。
- **作業項目**:
  - **Phase 1（全角空白維持改行コマンド導入・マクロ整合・テスト＆ドキュメント同期・完了アーカイブ）**:
    - `src/client/web/editor/extensions.js` に全角空白（`U+3000`）を半角化せず維持する改行コマンド（`insertNewlineAndIndentPreserveFullwidth`・`insertBlankLinePreserveFullwidth`）を実装し、`filteredDefaultKeymap` 内の `insertNewlineAndIndent`（`Enter` / `Shift-Enter`）および `insertBlankLine`（`Mod-Enter`）を差し替える（単一カーソル・マルチカーソル・行中分割・空白のみ行の末尾空白整理・括弧展開・Markdown / PlainText 両形式対応）。
    - `src/client/web/macro-engine.js` の `applyEditorCommandToDoc`（`insertNewlineAndIndent` 分岐）で全角空白（`U+3000`）を行頭インデントとして保持・空白のみ行整理と整合させる。
    - Node.js 単体テスト（`src/client/web/editor/editor-modules.test.mjs`・`src/client/web/macro-engine.test.mjs`）および Playwright E2E（`e2e/tests/39-m63-quality-and-accessibility.spec.mjs`）を追加・実行する。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review` を通過させ、`docs/MANUAL_TESTS.md`（MT-123 新設）・`docs/LIVE_TESTS.md`・`docs/project/history/M91.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期・完了アーカイブする。
- **完了条件**: `"　ああああ"` 等の全角空白で始まる行（Markdown / PlainText 両形式、単一／連続／混在全角空白、行末／行中／空白のみ行、`Enter` / `Shift-Enter` / `Mod-Enter`、マルチカーソル、キーボードマクロ録画・再生を含む）で改行しても半角スペースへ変換されず全角空白インデントが維持され、既存の半角インデント・Markdown リスト／引用継続・Wiki リンク補完に影響を与えず、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M92: 文書別ストレージ使用量（過去リビジョン含む）の取得・確認機能
- **目的**: 既存のユーザー単位総容量サマリ（`GET /api/me/storage-usage`・`documents.storage_bytes` カウンタ）を活かし、将来的にディスク容量やクォータが逼迫した際に「どの文書が過去リビジョンを含めてどれだけのデータ量を占めているか」を特定できる文書別ストレージ使用量取得・確認機能を追加する。
- **前提・制約**:
  - **通常ユースケースへの負荷ゼロ**: 文書一覧（`GET /api/documents`）・文書取得（`GET /api/documents/{id}`）・ワークスペース起動（`GET /api/workspace/bootstrap`）・文書保存／編集パスおよび SQLite スキーマ（v19・追加書き込みインデックスなし）・クリティカル CSS（`styles.css`）を一切変更しない。
  - **オンデマンド取得・読み取り専用最適化**: 専用の読み取り API（`GET /api/me/storage-usage/documents`）および管理 CLI（`tamatsuzura-admin storage-usage`）でのみ `documents.storage_bytes`（現在本文＋全過去リビジョン＋リンク索引の既存 O(1) 累積カウンタ）の降順集計を実行する。現在本文バイト数（`current_bytes`）および過去リビジョン等（`history_bytes`）の内訳は返却対象ページ（最大 200 件）の行に対してのみ算出し、`document_revisions` テーブルのフルスキャンを行わない。
  - **UI の遅延取得**: 設定モーダル「アカウント・同期」タブを開いただけでは文書別一覧を自動取得せず、ユーザーが「文書別の容量内訳を確認」を明示的に開いたときにのみ取得する。
- **作業項目**:
  - **Phase 1（共通 DTO・サーバ API・ストレージ集計・管理 CLI・OpenAPI 契約）**:
    - `src/common`（`TamaTsuzura.Common.Auth`）に `DocumentStorageUsageItem`・`DocumentStorageUsageListResponse`（`storage_bytes` / `current_bytes` / `history_bytes` / `revision` / `deleted_at` / `total` / `total_storage_bytes`）を追加し、JSON ラウンドトリップ／`toEncoding` 一致／境界値テストを整備する。
    - `src/server` に読み取り専用ストレージクエリ（`listDocumentStorageUsage` / `listDocumentStorageUsageAt` / `listAdminDocumentStorageUsage`）、専用エンドポイント `GET /api/me/storage-usage/documents`（クエリ `status=all|active|trashed`［既定 `all`］・`limit=1..200`［既定 `50`］・`offset=0..`［既定 `0`］、`SessionAuth`、`resolveApiRoutePolicy` 登録）、および管理 CLI サブコマンド `tamatsuzura-admin storage-usage [--username <name>] [--status active|trashed|all] [--limit <1..200>]` を実装する。
    - `docs/api/openapi.yaml` および `OpenApiContractSpec.hs` を同期更新し、サーバ単体テスト（ストレージ・API・所有者分離・ゴミ箱／履歴サイズ・管理 CLI）と `scripts/check.sh`・`deliverable-review` を通過させる。
  - **Phase 2（クライアント オンデマンド UI・i18n・E2E 検証・ドキュメント同期＆完了アーカイブ）**:
    - `src/client` に `fetchDocumentStorageUsage` API 呼び出しと設定モーダル「アカウント・同期」タブ内のオンデマンド展開セクション（初期折りたたみ・手動展開時のみ取得・すべて／稼働中／ゴミ箱フィルタ・容量降順ランキング・占有率バー・現在本文 vs 過去リビジョン等内訳＆リビジョン数・さらに読み込む・文書クリックで直接遷移・オフライン時抑止・ログアウト／ユーザー切替時リセット）を実装し、`styles/components/modals.css`（非ブロッキング遅延 CSS）および日英 i18n を整備する。
    - クライアント単体テストおよび Playwright E2E（通常起動／設定モーダル初期表示で文書別 API が自動発行されないこと＋オンデマンド展開・容量順表示・過去リビジョン増分反映・フィルタ・文書遷移の検証）を追加・実行する。
    - `scripts/check.sh`・Playwright E2E・`deliverable-review` を通過させ、`docs/MANUAL_TESTS.md`・`docs/project/history/M92.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期・完了アーカイブする。
- **完了条件**: 過去リビジョンを含めた文書別データ総量と現在本文／過去リビジョン等内訳が Web API（`GET /api/me/storage-usage/documents`）・アプリ UI（オンデマンド展開）・管理 CLI（`tamatsuzura-admin storage-usage`）から容量降順で確認でき、通常起動・文書一覧・編集保存・設定モーダル初期表示の性能に一切影響を与えず、`scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。

---

## M93: 過去リビジョンの削除によるデータ使用量削減機能
- **目的**: リビジョンを重ねたことにより肥大化している文書について、古い過去リビジョンを安全に削除してデータ使用量（`documents.storage_bytes`・`user_storage_usage` および SQLite 空きページ再利用／管理 CLI `VACUUM` による物理領域回収）を削減できる機能を、Web API・アプリ UI・管理 CLI の 3 系統で整備する。
- **前提・制約**:
  - **通常ユースケースへの負荷ゼロ**: 通常の起動・文書一覧・文書取得・編集保存（`currentRev < maxRevisionsPerDocument` 時の O(1) クォータ判定維持）・ワークスペースブートストラップ・クリティカル CSS（`styles.css`）へ一切の追加コストを発生させない。Web API 削除時は全 DB ロックや CGI タイムアウトを避けるため `VACUUM` を自動実行せず、空きページの再利用と管理 CLI（`tamatsuzura-admin vacuum` / `prune-revisions --vacuum`）による物理ファイル縮小に責務分離する。
  - **リビジョン番号の単調性と既存機構の完全維持**: 削除方式は「古い側からの連続削除（直近 N 版を残す／指定リビジョンより前を削除／管理 CLI では指定日数より前を削除）」とし、最新リビジョン（`documents.revision`）は必ず保護する。残存リビジョンの番号（例: `r50..r100`）と `documents.revision` は付け替えずに維持することで、楽観ロック（`base_revision`）・オフライン未同期キュー・マルチタブ同期・ETag・残存リビジョン間の再構成／比較／復元を無破壊に保つ。
  - **SQLite スキーマ v19 → v20 無損失自動移行**: 最古残存リビジョン（`revision > 1`）の `parent_revision_id` を `NULL` として切り離せるよう、`document_revisions` の `CHECK` 制約のみを緩和する増分マイグレーション（`v19 -> v20`、`minSupportedSchemaVersion = 19` 維持）を導入する。移行後の通常リクエストは `user_version == 20` 判定のみで書き込みロック非取得の高速パスを維持する。
  - **データ保護と明確な確認**: Web API での削除は CSRF 検証・所有者分離・稼働中文書限定（ゴミ箱文書は `409 DocumentInTrash`）・任意 `base_revision` 楽観ロック・`dry_run` 事前見積もりに対応し、アプリ UI では削除件数・削減見込みバイト数・削除対象に含まれる名前付きスナップショット件数の警告を表示した二段階確認で誤操作を防ぐ。
- **作業項目**:
  - **Phase 1（SQLite v19→v20 移行・共通 DTO・サーバ削除 API・クォータ整合・管理 CLI・OpenAPI 契約）**:
    - `src/server`（`Storage/Schema.hs`・`Storage/Migrations.hs`）で `currentSchemaVersion = 20` への増分マイグレーション（`document_revisions` の `CHECK (revision > 1 OR parent_revision_id IS NULL)` 緩和）を実装し、既存 v19 DB からの自動無損失移行テストを整備する。
    - `src/common`（`Common.Revision`・`Common.Api.Raw`・`Common.Validation`）に `PruneRevisionsRequest`（`keep_latest` / `before_revision` 排他指定・任意 `base_revision`・`dry_run`）および `PruneRevisionsResponse`（`deleted_count` / `remaining_count` / `freed_bytes` / `deleted_named_snapshot_count` / `oldest_remaining_revision` / `current_revision` / `storage_bytes` / `dry_run`）を追加する。
    - `src/server`（`Storage/Revision.hs`・`Storage/Usage.hs`・`Handler/Revision.hs`・`Api.hs`・`Middleware/AuthContext.hs`）に過去リビジョン削除処理（新最古版の `parent_revision_id = NULL` / `diff = ''` 化・最新版単独残存時の冗長 `snapshot_body = NULL` 化・`documents.storage_bytes` と `user_storage_usage` の厳密原子更新・親なし最古版の詳細／任意コンテキスト差分取得対応・`QuotaRevisionsPerDocument` の実存続件数フォールバック）および `POST /api/documents/{id}/revisions/prune`（`SessionCsrfAuth`）を実装する。
    - 管理 CLI サブコマンド `tamatsuzura-admin prune-revisions (--keep-latest <1..1000000> | --older-than-days <1..3650>) [--username <name>] [--document-id <id>] [--status all|active|trashed] [--dry-run] [--vacuum]` を追加する。
    - `docs/api/openapi.yaml` および `OpenApiContractSpec.hs` を同期更新し、共通／サーバ単体テスト・`scripts/check.sh`・`deliverable-review` を通過させる。
  - **Phase 2（クライアント UI・遅延 CSS・日英 i18n・E2E 検証・ドキュメント同期＆完了アーカイブ）**:
    - `src/client` に `pruneDocumentRevisions` API 呼び出しと過去リビジョン削除モーダル（`ActiveModal` 新バリアント：プリセット選択・カスタム残存数・`before_revision` 指定・`dry_run` ライブ見積もり・名前付きスナップショット警告・二段階確定・完了後の履歴一覧／ストレージ使用量自動再読込）を実装する。
    - リビジョン履歴パネル（ヘッダ「履歴を整理」ボタンおよび過去版詳細の「この版より前を削除」ボタン）および設定モーダル「アカウント・同期」タブの文書別ストレージ使用量内訳（M92）から対象文書の履歴削除モーダルを起動できるように接続し、非ブロッキング遅延 CSS（`styles/components/modals.css` 等、クリティカル `styles.css` 無変更）および日英 i18n を整備する。
    - クライアント単体テストおよび Playwright E2E（見積もり表示・名前付きスナップショット警告・削除後の履歴再構成／比較／復元・文書別ストレージ使用量および総容量の減少確認・通常起動／設定初期表示の追加リクエストゼロ確認）を追加・実行する。
    - `scripts/check.sh`・本番 Wasm ビルド検証・Playwright E2E・`deliverable-review` を通過させ、`docs/MANUAL_TESTS.md`・`docs/LIVE_TESTS.md`・`docs/project/architecture.md`・`docs/project/features.md`・`docs/project/history/M93.md`・`docs/project/history/README.md`・`docs/PROJECT.md` を同期・完了アーカイブする。
- **完了条件**: 肥大化文書の過去リビジョンを Web API（`POST /api/documents/{id}/revisions/prune`）・アプリ UI（リビジョン履歴パネルおよび設定モーダル文書別ストレージ使用量内訳）・管理 CLI（`tamatsuzura-admin prune-revisions`）から安全に削除でき、削除後に `storage_bytes`・ユーザー総容量が減少し残存リビジョンの閲覧・比較・復元・新規保存がすべて正常動作し、通常ユースケースの動作負荷を増やさずに `scripts/check.sh`・Playwright E2E・`docs/MANUAL_TESTS.md`・`deliverable-review` を全件パスすること。
