# BROWSER_COMPATIBILITY.md — 対象ブラウザおよび Safari / iOS 既知制約

本ドキュメントは、[REQUIREMENTS.md](./REQUIREMENTS.md)（3-2. クライアント環境）に基づき、TamaTsuzura の対象ブラウザ方針および Apple 系ブラウザ（Safari / iOS WebKit）における既知制約・回避策をまとめたものです。

---

## 1. 対象ブラウザとサポート方針

| カテゴリ | 対象ブラウザ | サポート位置づけ |
| --- | --- | --- |
| 主要対象 | Chromium 系（Chrome / Edge / Android Chrome 等）、Firefox（PC / Android） | フルサポート対象 |
| 制約付き対応 | Safari（macOS）、Safari / WebKit 系ブラウザ（iOS / iPadOS） | 日常利用できるよう配慮しつつ、OS・エンジン固有制約は下記「既知制約」として明示 |

### 最低要件（共通）
- WebAssembly（JS BigInt Integration 対応）・ES Modules・IndexedDB・CSS `100dvh` 対応バージョン（目安: Chrome / Edge 108+、Firefox 101+、Safari / iOS 16.4+）。
- PWA / Service Worker のオフライン機能を利用する場合は HTTPS 配信（ローカル検証の `localhost` / `127.0.0.1` を除く）が必要。

---

## 2. Safari / iOS 固有の既知制約と回避策

### 2-1. ソフトキーボード展開時のビューポート挙動（`interactive-widget=resizes-content` 非対応・`visualViewport.offsetTop`）
- **現象**: iOS Safari は `<meta name="viewport" content="..., interactive-widget=resizes-content">` をサポートしておらず、ソフトキーボード展開時にレイアウトビューポートを縮小せず、ビジュアルビューポートのみを縮小・パンします（`window.visualViewport.offsetTop > 0` が発生）。
- **実装上の配慮**:
  - `src/client/web/bridge/mobile-viewport.js` で `window.visualViewport` の `resize` / `scroll`、ウィンドウの `focus` / `blur`、および `visibilitychange` / `pageshow` 復帰イベントを監視し、`--tt-viewport-height`・`--tt-viewport-offset-top`・`data-vv-offset`・`data-keyboard-open`・`data-keyboard-target`（CodeMirror 本文フォーカス識別）を追従更新しています。Android 分割画面（マルチウィンドウ）移行時に `.cm-content` が `document.activeElement` に残ったままウィンドウフォーカスが外れた場合（`document.hasFocus() === false`）も基準高さを再較正しつつ、iOS Safari の `visualViewport.pageTop` / `offsetTop` パン挙動を維持しています。
  - モバイル幅（`<900px`）の編集画面でソフトキーボード展開中は、ヘッダおよびステータスバーを一時的に折りたたみ、編集領域（`.tt-workspace`）の最小高さを確保しつつ縦スクロール可能とすることで領域崩壊を防いでいます。スマートフォン操作バー配置で下部（右手／左手）を選択している場合は、CodeMirror 本文フォーカスかつ編集可能コンテキスト時に限り画面最下段固定ドック（`.tt-editor-bottom-dock`）をキーボード直上の 1 行アクセサリバーへ集約します。また M67 の `[[文書タイトル]]` 補完ポップアップ（`.tt-wikilink-menu`）は `.tt-app` の CSS `transform` 補正の影響を受けないよう `document.body` 直下へマウントし、`view.requestMeasure()` 経由でビューポート座標を安全に反映しています。
- **残存する制約**: ピンチズーム操作直後やキーボードの高速な開閉時に、OS 側のビューポート通知タイミングにより 1〜数フレーム程度のレイアウト追従遅延（下部固定ドック／1 行アクセサリバー追従を含む）が生じる場合があります。

### 2-2. IndexedDB / Cache Storage の 7 日間自動削除（ITP / Script-Writable Storage Eviction）
- **現象**: Safari（特に通常ブラウザタブでの利用時）では、7 日間以上ユーザーが当該サイトへ直接操作を行わない場合、IndexedDB（未保存ドラフト・オフライン文書キャッシュ・未同期保存キュー `pendingSaves`）および Service Worker のキャッシュが OS 側で自動削除されることがあります。
- **回避策・推奨運用**:
  - オンライン時にこまめに明示保存（`Ctrl+S` / `Cmd+S` または「保存」ボタン）を行い、未同期キューを長期放置しないでください。
  - iOS でオフライン利用を頻繁に行う場合は、Safari の共有メニューから「ホーム画面に追加」して PWA スタンドアロンモードとして起動すると削除対象外となりやすくなります。

### 2-3. バックグラウンド同期（Background Sync API）非対応
- **現象**: Safari / iOS は Service Worker の `SyncManager`（Background Sync API）に非対応です。
- **実装上の配慮**: アプリを完全にバックグラウンド終了した状態での自動同期には依存せず、次回起動時・オンライン復帰時（`online` イベント）・他タブ同期ロック解放時および手動「今すぐ同期」ボタンから未同期キューを安全に再送する設計としています（`visibilitychange` はタブ非表示時のドラフト即時退避と復帰時の Service Worker 更新確認に使用しています）。

### 2-4. 非同期確認モーダル経由でのファイルインポート制約
- **現象**: iOS Safari は、ユーザータップの同期コールスタックを外れた非同期処理（未保存確認モーダルで「変更を破棄して移動」を押した後のコールバック等）からの `input[type="file"].click()` をセキュリティ制限でブロックする場合があります。
- **回避策**: 未保存確認モーダルで「変更を破棄して移動」を選んでもファイルピッカーが開かない場合は、通知案内に従い「インポート」ボタンを直接タップしてください。また「保存して移動」を選んだ場合は、非同期保存完了後に自動起動せず、再タップを促す通知を表示する設計としています。

### 2-5. `beforeunload` ダイアログ非表示とタブ離脱時の保護
- **現象**: iOS Safari では `beforeunload` の離脱確認ダイアログが表示されません。またページ遷移・リロード直前に開始した非同期 IndexedDB トランザクションが `oncomplete` 前に中断される場合があります。
- **実装上の配慮**: `pagehide` および `visibilitychange`（`hidden`）イベント発火時に、デバウンス待ちの本文変更および IME 変換中の入力を含めて即座に IndexedDB ドラフトへ退避する設計としています。さらに、M55 で追加したバージョン情報モーダルの「キャッシュを再構築」や障害復旧画面からの再読み込み実行時は、リロード発火前に `flushPending()` による IndexedDB トランザクション完了を明示的に待機してから遷移します。

### 2-6. 32-bit Wasm メモリ上限と大容量文書・一括エクスポート・起動時メモリ最適化
- **現象**: iOS WebKit は単一タブあたりのメモリ制限がデスクトップブラウザより厳しく、Wasm 起動時のバッファ複製、数 MB クラスの文書を複数同時に扱う一括エクスポート、または複数タブでの同時起動時にタブが強制リロードされる場合があります。
- **実装上の配慮・回避策**:
  - M55 より `src/client/web/index.js` の Wasm 起動処理から `response.clone()` を撤廃し、さらに M83（`P-BOOT-01`）では合成 `ReadableStream`／`Response` ラッパも廃して取得済み実 `Response` を `WebAssembly.instantiateStreaming` へ直接ストリーミング供給する方式へ刷新しました。これにより起動ピークメモリを低く保ったまま（iOS WebKit 対策維持）、Chromium / V8 の Wasm コードキャッシュ生成・再利用条件およびストリーミングコンパイル効率を最大化しています（直接ストリーミング時は不定進捗表示へ自動切替し、`application/wasm` 以外の MIME や非対応環境では `response.clone()` なしのフォールバック読込へ安全縮退）。また Safari 固有の `[wasm code]` スタックフレームや `WASI proc_exit(...)` を含む致命的ランタイム異常を検知した場合、ローカル IndexedDB ドラフト保護を明示した自己復旧オーバーレイから安全に再読み込み・キャッシュ消去できます。
  - 大容量文書を扱う際は不要なタブを閉じ、一括エクスポートでメモリ不足が生じる場合は文書単位のエクスポートを利用してください。

### 2-7. macOS / iPadOS およびブラウザ予約のキーボードショートカット
- **現象**:
  - macOS / iPadOS では `Ctrl+K` がシステム標準の「カーソルから行末まで削除」として使われます。
  - 一部ブラウザ環境（特に macOS Safari / Chrome の `Cmd+[` / `Cmd+]` による履歴の戻る／進む、Firefox / Chrome の `Ctrl+Shift+P` 等）では、ページ側の `preventDefault()` よりブラウザ自身の予約ショートカットが優先される場合があります。
- **実装上の配慮**:
  - macOS / iPadOS では主修飾キーを `Cmd (⌘)` に統一し、リンク挿入は `Cmd+K` のみを受け付けて `Ctrl+K` を奪いません。拡張コマンドパレットは `Cmd+Shift+P`（Windows / Linux は `Ctrl+Shift+P`）、文書クイックスイッチャーはブラウザ標準の印刷（`Cmd+P` / `Ctrl+P`）と衝突しない `Cmd+Option+K`（Windows / Linux は `Ctrl+Alt+K`）を既定としています（M31 設定から `Mod+P` 等へ任意変更も可能であり、コマンドパレット内から「現在の文書を印刷」を実行できます）。
  - `Option` 併用ショートカット（`Cmd+Option+0`〜`6`・`Cmd+Option+K`・`Cmd+Option+P`・`Cmd+Option+O`・`Cmd+Option+Z`・`Cmd+Option+R`・`Cmd+Option+D`・`Cmd+Option+F`、および M43 キーボードマクロの `Cmd+Option+Shift+R` / `Cmd+Option+X` / `Cmd+Option+Shift+X` / `Cmd+Option+Shift+M`）は macOS に限り `event.code`（および `Option+K` の `˚`/`` 等）を併用して macOS 固有の特殊記号化を吸収しています（Windows / Linux では非 QWERTY 配列での誤爆を防ぐため論理 ASCII `event.key` を優先します）。置換は `Cmd+Option+F` に加え Google ドキュメント準拠の `Cmd+Shift+H` にも対応し、CodeMirror 標準の未スタイル英語行ジャンプダイアログ (`Mod-Alt-g`) は抑止しています。
  - ブラウザ予約キーが優先される環境向けに、字下げ／字上げは `Tab` / `Shift+Tab`（`Cmd+]` / `Cmd+[` の代替・カスタマイズ対象外の固定基本キーとして常に維持）、文書クイックスイッチャーおよびコマンドパレットはヘッダ・空エディタの単一統合ランチャー **検索・コマンド** ボタン（モーダル内タブで文書切替／コマンドを切替、文書未選択時およびモバイル一覧画面を含む認証済み任意画面から起動可能）、ショートカット一覧は `Cmd+/` に加えヘッダの **設定** ボタン→「ショートカット」タブ、キーボードマクロ操作はツールバーの **その他 (`…`)** メニューおよびコマンドパレット（個別マクロスロット直接実行含む）から常に利用できるよう代替導線を提供しています。
  - PC ブラウザ向けのショートカットキーカスタマイズ機能（M31）では、OS・ブラウザ必須操作の破壊および特殊文字入力との衝突を防ぐため、修飾なし文字／`Shift` 単独・`Alt`（`Option`）単独・macOS の `Option+Shift` 単独・ブラウザ予約キー（`Mod+C`/`V`/`X`/`A`/`W`/`T`/`N`/`R`/`Q`/`L`/`0`、`F1`/`F5`/`F11`/`F12`、macOS の `Cmd+H`/`M` および Safari/Chrome 終了・即時終了系の `Cmd+Option+Q` / `Cmd+Option+Shift+Q`）・`[`/`]` への `Shift`/`Alt` 併用を割り当て禁止としています。また、カスタマイズ時に `Mod+/` を無効化した場合もヘッダの **設定** ボタン→「ショートカット」タブから開いて復元できます。
  - なお、iOS Safari 含むモバイルブラウザ間で表示差・非表示が生じやすい `<datalist>` 要素は、整理・リンクパネル（M35）に続き M78 で一括フォルダ移動パネルからも完全撤去し、共通インライン候補チップ UI（`.tt-suggestion-chip`）へ統一しています。

### 2-8. 文書一覧リンクの長押しリンクプレビューと PWA スタンドアロン挙動（M34）
- **現象**: 文書一覧（通常・ゴミ箱一覧）の正規 ID 行は `<a href="<base>/documents/<docId>">` として描画されるため、iOS Safari（通常ブラウザ）で一覧行を長押しすると、OS 標準のリンクプレビューおよびコンテキストメニュー（「新規タブで開く」「バックグラウンドで開く」「コピー」等）が表示されます。また PWA スタンドアロンモード（ホーム画面追加時）では OS 仕様上ブラウザタブバーを持たないため、長押しメニューの項目は OS／ブラウザ依存となります。
- **実装上の配慮**:
  - 通常タップは `browser-bridge.js` の capture `click` ガードで `preventDefault()` されるため、通常ブラウザ・PWA スタンドアロン双方でフルリロードや外部ブラウザへの逸脱を起こさず SPA 遷移します。
  - `-webkit-user-select: none; user-select: none; -webkit-user-drag: none;` と `draggable="false"`（`boolProp`）により、クリック・タップ時の微ズレによるテキスト選択やドラッグ誤爆を防ぎつつ、通常ブラウザの長押し「新しいタブで開く」を妨げないよう `-webkit-touch-callout` は抑止していません。なお、複数タブで同時に大容量文書を開く場合は上記 §2-6 の iOS WebKit メモリ制約に留意してください。

### 2-9. キーボードマクロ記録時の IME 変換・Android `EditContext` 挙動（M43）
- **現象**: 日本語 IME 入力時、通常の `compositionstart`/`compositionend` に加えて Android Chrome 等では CodeMirror 6 が `EditContext` API 経路を使用する場合があり、未確定文字列の中間更新がトランザクションとして観測されたり、確定直後の DOM/トランザクション反映が二重発火する可能性があります。
- **実装上の配慮**:
  - `src/client/web/editor-entry.js` では `compositionstart`/`compositionend` に加え、CodeMirror の `view.composing` 状態遷移を監視して IME 変換途中のステップ記録を除外し、確定テキストのみを単一の `insertText` ステップとして記録しています（150ms の確定重複排除ウィンドウ付き）。
  - また括弧自動補完（`autoCloseBrackets`）には専用トランザクション注釈を付与し、録画・再生時の閉じ括弧二重挿入を防いでいます。なお `color-mix()` に依存せず既存テーマ CSS 変数のみで録画インジケータおよびマクロモーダルのライト／ダーク配色を構成しており、Safari 16.4 以降を含む対象ブラウザ全体で一貫したコントラストを維持しています。

### 2-10. 印刷プレビュー（`@media print`）とクリップボードコピーのフォールバック（M45）
- **現象**:
  - iOS Safari や非 HTTPS のローカル検証環境では、`navigator.clipboard.writeText` がユーザージェスチャ制約またはセキュアコンテキスト制約により利用できない・拒否される場合があります。また、編集モード（`ModeEdit`）の CodeMirror 6 は長文時に仮想ビューポート描画を行うため、数千行の文書を `ModeEdit` のまま印刷すると画面外の行が DOM に存在せず一部省略される場合があります。
- **実装上の配慮・推奨運用**:
  - `TamaTsuzuraFileTransferBridge.copyText` は `navigator.clipboard.writeText` 失敗時に、`font-size: 16px`・`focus({ preventScroll: true })` 付き非表示 `<textarea>` と `document.execCommand("copy")` によるフォールバックを実行し、iOS Safari の自動ズームやスクロールジャンプを抑止しながらコピーを試行します。M67 で追加したリッチテキスト HTML コピー（`copyRichHtml`）は `navigator.clipboard.write([new ClipboardItem(...)])` 失敗時にオフスクリーン選択済み一時要素＋`copy` イベント経由の `execCommand("copy")` へフォールバックし、それも不可な環境ではプレーンテキストコピーへ安全に縮退します。
  - `@media print` では `.tt-app` / `.tt-editor-pane` / `.tt-preview-pane` の `100dvh`・`overflow: hidden`・`flex` 制約を解除し、ダークモード変数も白背景・黒文字へリセットしたうえで、分割表示（`ModeSplit`）時はプレビューペインのみを重複なく印刷します。数千行におよぶ長文 Markdown を欠損なく印刷／PDF 保存したい場合は、**プレビュー** または **分割** 表示（あるいはスタンドアロン HTML 出力）からの印刷を推奨します。

### 2-11. 縦書きプレビュー（`writing-mode: vertical-rl`）・縦中横・`scrollLeft` および縦書き印刷（M49 / M67）
- **現象**:
  - CSS の自動桁指定 `text-combine-upright: digits 2` は Chromium 系および Safari / WebKit で未実装です。
  - `writing-mode: vertical-rl` コンテナにおける横スクロール座標 `scrollLeft` の基準・符号仕様はブラウザ世代間で差異があり（現行 Chrome / Firefox / Safari 15.4+ は右端 `0` から左へ負値、旧 WebKit は右端正値から左へ `0`）、縦書きプレビューと横書き CodeMirror エディタの間で連続スクロール同期を強行するとスクロール方向の逆転やガタつきを生じやすくなります。
  - Safari / iOS WebKit では、極端に長い `writing-mode: vertical-rl` 文書をブラウザから複数ページ印刷（PDF 保存）する際にページ分割位置が他ブラウザと異なったり一部列が折り返される場合があります。
- **実装上の配慮・推奨運用**:
  - 縦中横は `digits 2` に依存せず、`TamaTsuzura.Client.Markdown.splitTateChuYoko` が独立した 1〜2 桁半角数字および半角／全角 2 文字感嘆符／疑問符（`!?` / `!!` / `！？` / `！！` / `？？` / `？！` 等）を明示的に `<span class="tt-md-tcy">` へ包んだうえで `-webkit-text-combine: horizontal; text-combine-upright: all;` を適用し、Chrome・Firefox・Safari 全ブラウザで一貫描画しています（コード・GFM テーブル・`<rt>` ルビ読み・3 桁以上数字・小数／桁区切り・3 連以上記号は除外）。
  - ライブ縦書き CSS およびスタンドアロン縦書き HTML には `text-align: justify` と `line-break: strict` を適用し、さらに表示設定の詳細設定からオプトインで **縦書き字下げ**（`text-indent: 1em`、鍵括弧 `「`/`『`/`（` や全角空白始まりの段落は自動除外）を有効化できます。
  - `ModeSplit` の縦書きプレビュー有効時は、横書きエディタとの連続双方向スクロール同期を自動一時停止（ツールバー **同期** ボタンを無効化し横書き復帰時に元の設定を自動復元）する一方、プレビュー要素のクリックジャンプ（`[data-source-line]`）およびアウトライン／目次アンカージャンプ（`scrollIntoView({ block: "start", inline: "start" })`）を維持しています。また PC 縦マウスホイール補助はライブプレビュー・スタンドアロン縦書き HTML 双方で読み進め方向（右→左）へ `scrollLeft` を減算する実装とし、現行負値系・旧 WebKit 正値系の双方で正しい向きへスクロールします（`Ctrl`/`Meta` ピンチズーム、トラックパッド横スワイプ、および内部縦スクロール可能なコード／テーブル／Frontmatter／TOC アイランドには非干渉）。
  - 縦書き長文を綺麗に複数ページ印刷／PDF 保存したい場合は、**形式変換出力** の縦書きスタンドアロン HTML（印刷時に文書タイトル `<header class="tt-print-doc-title">` を自動出力）を書き出してデスクトップ Chromium / Firefox 等から印刷することを推奨します。

### 2-12. PWA スタンドアロン直接起動・メモリ破棄復帰・SW Static Routing API と SWR 挙動（M73 / M83）
- **現象**:
  - iOS Safari（ホーム画面に追加）および Android Chrome の PWA スタンドアロンモードでは、バックグラウンド遷移中に OS のメモリ回収（Jetsam / LMK）でプロセスが破棄されると、再アクティブ化時にルート URL（`/`）からコールド再起動されます。
  - スタンドアロン判定 API は標準の `matchMedia("(display-mode: standalone)")` に加え、iOS Safari 固有の `navigator.standalone` ブール値が存在します。また §2-2 の通り、長期非操作時には OS 側で IndexedDB キャッシュが消去されることがあります。
  - Service Worker Static Routing API（`InstallEvent.addRoutes`）、Page Lifecycle API（`freeze` / `resume` / `document.wasDiscarded`）、`CloseWatcher` API、Web App Launch Handler（`manifest.webmanifest` の `launch_handler` / `window.launchQueue`）、および `performance.memory` は Chromium 系ブラウザ（Android Chrome / Desktop Chrome・Edge 等）中心の機能であり、Firefox や Safari / iOS WebKit では未実装または限定的です（`navigator.storage.persist()` もブラウザごとの自動許可基準が異なります）。
- **実装上の配慮**:
  - `src/client/web/bridge/pwa-restore.js` は `matchMedia("(display-mode: standalone)").matches` と `navigator.standalone === true` の双方で PWA スタンドアロンモードを判定し、PWA コンテキストに限定して `(appBasePath, ownerId)` 分離で最終閲覧文書 ID を `localStorage`（`tamatsuzura_pwa_last_doc:*`）へ記録します。メモリ破棄後の `/` 再起動時は Wasm 起動並列プリフェッチ（`bridge/boot-prefetch.js`）・Wasm 並列単一トランザクション IDB 先読（`bridge/boot-idb-prefetch.js`）・単一キー IndexedDB ポイントルックアップ・疎結合 SWR（`Update/Swr.hs`）と連携し、文書一覧 API 呼び出しや IDB 全件走査・一覧 DOM 構築を経由せず直前の文書を最速でダイレクト復元します。
  - `src/client/web/sw.js` は `typeof event.addRoutes === "function"` を確認した環境（Chromium 123+）に限り `/api{/*}?`・`/api.cgi{/*}?` の `network` バイパスおよび 12 桁ハッシュ付き App Shell 静的アセットの `cacheName` 直接配信ルートを登録し、`Content-Encoding: br`＋`Vary: Accept-Encoding` 配信下でも HTTP キャッシュ無効・オフライン状態で全ハッシュ付きアセットが `cache` ルートから正常配信されることを実ブラウザで検証済みです。Firefox / Safari 等の非対応ブラウザでは `addRoutes` 登録を安全にスキップし、メモ化された既存の `fetch` ハンドラ（`ignoreVary: true`）へ透過的にフォールバックします。
  - `document.wasDiscarded` または PWA スタンドアロン＋前回閲覧文書記録が存在する復帰起動時は、`src/client/web/index.js` が穏やかなスケルトン表示と 280 ms 遅延進捗表示（`P-BOOT-06`）を適用します。非対応ブラウザで `document.wasDiscarded` が未定義であっても、PWA スタンドアロン時は `pwaLastDoc` 記録でレジューム演出が機能し、通常ブラウザタブの初回起動には干渉しません。
  - 通常ブラウザモードでは最終閲覧文書の記録・自動復元の双方を行わないため、Safari / Chrome / Firefox の複数タブで異なる文書や一覧を開いていても他タブへ一切干渉しません。
  - ITP 等で IndexedDB キャッシュ（`auth_profile` / `cached_docs`）が消去されていた場合、SWR は自動的にスキップされ並列プリフェッチ済みの `GET /api/me`・`GET /api/documents/<id>` 応答へフォールバックします（セッション失効 401 時は M33 多層防御リセットを実行）。
  - M85 で導入した `CloseWatcher`（Android「戻る」ジェスチャによるモーダル／メニュー／検索パネル／インスペクタ／Zen 閉鎖）、`window.launchQueue.setConsumer`（`launch_handler: focus-existing` による既存 PWA ウィンドウ再利用）、および認証済みアイドル時の静かな `navigator.storage.persist()` 要求はすべて機能検出（プログレッシブエンハンスメント）で実装されており、非対応の Safari / Firefox では既存の `Escape` キー操作・通常ルーティング・ベストエフォート診断表示へ安全にフォールバックします。
