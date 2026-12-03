# M34 Phase 1: 文書一覧「文書を開く」ボタンのリンク化 技術検証・UX 影響評価・設計書

本ドキュメントは、[milestones.md](./milestones.md#m34-文書一覧の文書を開くボタンのリンク化検討と対応) に定める M34 Phase 1 の成果物として、文書一覧（通常一覧・ゴミ箱一覧）における各文書を開く導線のリンク化に関する技術的実現性・通常ユースケースへの UX 影響・方式比較・境界ケース・Go/No-Go 判定案を整理したものです。

---

## 1. 結論（Go/No-Go 判定案）

- **推奨判定**: **Go（案 A を採用し Phase 2 へ進行）**
- **推奨方式**:
  1. **案 A（現行ボタン自体の `<a>` 化）を採用**: 通常一覧およびゴミ箱一覧の正規 ID 文書について、現行 `<button type="button" class="tt-doc-select-btn">` を `<a href="<base>/documents/<docId>" draggable="false" class="tt-doc-select-btn">` へ移行する。
  2. **クリックイベント制御**: `src/client/web/browser-bridge.js` の `document` capture フェーズ `click` リスナで、修飾キーなしの主ボタン左クリックのみ同期的に `event.preventDefault()` して Miso の `HE.onClick (RequestOpenDocument summary.id)` へ流し（SPA 遷移を完全維持）、修飾キー付きクリック（`Ctrl` / `Cmd` / `Shift` / `Alt`）または非左ボタンクリックは `preventDefault()` せず `event.stopPropagation()` する（ブラウザ標準の別タブ遷移を維持しつつ元タブ側での二重発火を完全防止）。
  3. **未同期 `local-*` 文書の扱い（推奨）**: オフライン新規作成の仮 ID（`isLocalDocumentId summary.id`）のみ現行どおり `<button type="button" class="tt-doc-select-btn">` を維持し、同期昇格で正規 ID を取得した時点で自動的に `<a href="...">` へ切り替える（見た目・クラス・クリック挙動は完全統一）。
- **破棄ゲート評価**: Go/No-Go ゲート 3 基準（通常クリック SPA 遷移・モバイル／PWA 使い勝手・見た目／アクセシビリティ／既存機能）のいずれも重大な劣化なしで満たせることを確認した。

---

## 2. 現行実装の精査結果

### 2-1. 文書一覧 DOM 構造と CSS
- `src/client/src-core/TamaTsuzura/Client/View.hs`（`viewDocumentRow`, L1171〜1234）:
  - 各行は `H.li_ [ HP.class_ rowClass ]` の下に 2 要素を持つ：
    1. `H.button_ [ HP.type_ "button", HP.class_ "tt-doc-select-btn", HE.onClick (RequestOpenDocument summary.id) ]`
       - 子要素は `div.tt-doc-title`, `div.tt-doc-meta`（`span` 群）, `div.tt-tag-chips`（`span` 群）のみで、**インタラクティブ要素（`<button>` / `<a>` / `<input>` 等）の入れ子は一切存在しない**。
    2. ゴミ箱内文書時のみ兄弟要素として `viewTrashQuickActions`（`div.tt-doc-row-actions` 内に「復元」「完全削除」ボタン）。
  - HTML5 仕様上、`<li>` 直下の `<a>`（トランスペアレントコンテンツモデル）内に `<div>` / `<span>` を配置するのは正当であり、ゴミ箱クイック操作ボタンとも DOM 上完全に分離されている。
- `src/client/web/styles.css`（L157, L169, L670〜705）:
  - グローバルリセットで `* { box-sizing: border-box; }` が有効であり、グローバルの `a { ... }` 色上書きルールは存在しない。なお L2674〜2693 の `@media (pointer: coarse)` ブロックには `.tt-doc-select-btn` は含まれていない（タイトル＋メタ＋上下パディングで自然に 44px 超となるため。必要に応じ `min-height: 44px;` を明示してもよい）。
  - `.tt-doc-select-btn` は現行 `width: 100%; display: flex; flex-direction: column; gap: 0.25rem; padding: 0.7rem 0.75rem; color: inherit; font-family: inherit; cursor: pointer;` だが、`font-size` / `line-height` が未指定である。ブラウザ UA スタイルでは `<button>` が `line-height: normal` である一方、`<a>` は `body`（L169）の `line-height: 1.6` を継承するため、未調整だと通常行（`<a>`）と `local-*` 行（`<button>`）で行高がわずかにずれる。
  - また親要素 `.tt-doc-item`（L670〜675）に `overflow: hidden;` が指定されているため、`.tt-doc-select-btn:focus-visible` に外側 `outline` を付けるとクリップされる。
  - したがって CSS では `.tt-doc-select-btn` に `text-decoration: none; font-size: inherit; line-height: 1.4; user-select: none; -webkit-user-drag: none;` を統一指定し、`:visited` に `color: inherit;`、`:focus-visible` に内向きフォーカスリング（`outline: 2px solid var(--tt-primary); outline-offset: -2px;`、ライト／ダークモードおよび `.tt-doc-item-active` 併用時の視認性を担保）を設定する。

### 2-2. URL ルーティングと `AppBasePath` の受け渡し
- `src/client/src-core/TamaTsuzura/Client/Routing.hs`（L61〜67）:
  - `formatAppRoute :: AppBasePath -> AppRoute -> Text` がルート配置（`""` → `"/documents/<docId>"`）およびサブディレクトリ配置（`"/editor"` → `"/editor/documents/<docId>"`）の正規化パスを生成する。
- `src/client/src-core/TamaTsuzura/Client/App.hs`（L1086, L11188）:
  - 現状 `AppBasePath` は `ClientEnv.router.appBasePath` にのみ存在し、`ClientState` は保持していない。
  - `ClientState` へ `appBasePath :: !AppBasePath` を追加し、`initialClientState` では既定値 `defaultAppBasePath`（既存単体テスト互換を維持）、`mkClientComponent` 初期化時に `env.router.appBasePath` を設定する。さらに `src/client/test/Spec.hs` のように `mkClientComponent` を通さず `runActionQueue env [Initialize] (initialClientState ...)` を直接呼ぶテストでも一貫して同期されるよう、`updateClientCore` の `Initialize`（L4189〜4190）でも `appBasePath = env.router.appBasePath` を設定する（`resetWorkspace*` 系はレコード更新で既存フィールドを保持する）。これにより `viewClient :: UiMessages -> ClientState -> View () () ClientState ClientAction` の既存公開シグネチャを一切壊さずに `viewDocumentRow` から正しい `href` を生成できる。

### 2-3. Miso 1.15 イベントデリゲーションの実測仕様（最重要検証点）
- `dist/web/ghc_wasm_jsffi.js`（L1049〜1216、`ts/miso/event.ts` 由来）の実コードを精査した結果、以下の重要な挙動が判明した：
  1. Miso 1.15 の `delegator` は `document.body`（`mount`）へ `click`（bubble フェーズ）リスナを登録し、VNode の `options.preventDefault` を参照する。
  2. **`if (options.preventDefault) event.preventDefault();` は `eventObj.runEvent(event, domRef)` の前に無条件で実行される**（L1126, L1162, L1173, L1200）。
  3. したがって、Miso の `onWithOptions (defaultOptions { preventDefault = True })` を `<a href>` へ付けると、`Ctrl+Click` / `Cmd+Click` / `Shift+Click` まで無条件に `preventDefault()` されてしまい、**ブラウザ標準の「別タブで開く」が動作しなくなる**。
  4. 逆に `HE.onClick`（既定 `preventDefault = False`）単体では通常左クリック時に `<a href>` へのフルページ遷移が発生してしまい、SPA 遷移・未保存確認モーダルが壊れる。
- **解決設計（Miso 標準 `HE.onClick` ＋ `browser-bridge.js` capture リスナ）**:
  - `browser-bridge.js` の `initMobileViewportAndFocusBridge()`（既に `document` capture の `mousedown` リスナ等を配置済み）へ、`document.addEventListener("click", handleDocumentListLinkClick, true)` を追加する（約 25 行）。
  - クリック対象が `a.tt-doc-select-btn[href]` のとき、純粋関数 `classifyDocumentLinkClick(event, anchor)` で以下に分岐する：

| ユーザー操作 | 発生イベント・条件 | `browser-bridge.js` の処理 | ブラウザ既定動作 | Miso `HE.onClick` | 結果 |
| --- | --- | --- | --- | --- | --- |
| 通常左クリック / モバイル通常タップ | `click` (`button === 0`, 修飾キーなし, `!defaultPrevented`) | `event.preventDefault()` のみ（伝播継続） | 抑止（リロードなし） | **発火** (`RequestOpenDocument`) | 現行と同一の高速 SPA 遷移・未保存確認モーダル |
| `Ctrl+Click` / `Cmd+Click` / `Shift+Click` / `Alt+Click` | `click` (修飾キーあり) | `event.stopPropagation()` のみ（`preventDefault` しない） | **実行**（新タブ／新ウィンドウ等） | **非発火**（capture で遮断） | 新タブで対象文書を開き、元タブの選択・未保存状態を完全維持 |
| 非左ボタン `click`（合成等） | `click` (`button !== 0`) | `event.stopPropagation()` のみ | **実行** | **非発火** | 元タブ非遷移を保護 |
| 中クリック（ホイールクリック） | `auxclick`（モダンブラウザ） | 関与せず | **実行**（新バックグラウンドタブ） | **非発火** | 新タブで対象文書を開き、元タブ完全維持 |
| 右クリック →「新しいタブで開く」等 | `contextmenu` | 関与せず | **実行**（リンク用メニュー） | **非発火** | 新タブオープン・URL コピー等がネイティブ動作 |
| モバイル長押し →「新しいタブで開く」 | OS 長押しメニュー | 関与せず | **実行** | **非発火** | 新タブオープン・URL コピー等がネイティブ動作 |
| キーボード `Enter`（フォーカス時） | `click` (`button === 0`, 修飾キーなし) | `event.preventDefault()` のみ | 抑止 | **発火** | 現行と同じく SPA 遷移 |
| キーボード `Ctrl+Enter` / `Cmd+Enter` | `click` (修飾キーあり、対応ブラウザ) | `event.stopPropagation()` のみ | **実行**（新タブ） | **非発火** | 新タブオープン＆元タブ非遷移 |

- ※ `event.target` が `Text` ノード等 `Element` 以外の場合に備え、`const el = event.target instanceof Element ? event.target : event.target && event.target.parentElement;` へ正規化してから `el.closest("a.tt-doc-select-btn[href]")` を探索する。
- ※ `anchor.target`（空・`"_self"` 以外）または `anchor.hasAttribute("download")` の場合は `ignore` としてブラウザ既定動作へ委ねる防御条件も含める。
- ※ **他リスナへの非干渉確認**: `browser-bridge.js`・`editor-entry.js`・`index.js` に `document` / `body` レベルの `click` リスナは存在せず、オーバーフローメニュー・モーダル展開時は `.tt-overflow-backdrop` / `.tt-modal-scrim` が一覧前面を覆うため、`stopPropagation()` による他機能への副作用はない。
- ※ CSP（`script-src 'self' 'wasm-unsafe-eval'; script-src-attr 'none'`）にはインライン属性を使わないため 100% 準拠する。

---

## 3. 方式比較（案 A vs 案 B vs 破棄）

| 評価観点 | 案 A: 現行ボタン自体の `<a>` 化（推奨） | 案 B: 現行ボタン維持＋行内補助リンク追加 | 破棄 |
| --- | --- | --- | --- |
| ユーザーの主目的（右クリック・中クリック・`Ctrl`/`Cmd`+Click・モバイル長押しで別タブオープン） | **◎ 完全対応**（カードどこからでも標準操作可能） | **△ 部分的**（カード本体での右クリック／中クリックは不可。専用小アイコンを押す必要あり） | **× 未達** |
| 通常クリック（単一タブ SPA 遷移・未保存確認） | **◎ 完全維持**（`preventDefault` によりリロードなし・現行同等速度） | **◎ 完全維持** | **◎ 維持** |
| モバイル狭幅（320〜375px）の省スペース性・視認性 | **◎ 劣化なし**（DOM 構造・余白を維持、`line-height` 明示統一により `<button>` / `<a>` 間の行高ずれも防止） | **△ 劣化**（全行に補助リンク領域が追加されタイトル幅圧迫・誤タップ増加） | **◎ 維持** |
| PWA スタンドアロンモード（`display: standalone`） | **◎ 劣化なし**（通常タップは SPA 内遷移でウィンドウ外へ飛ばない） | **△ 注意**（`target="_blank"` 付与時は OS により外部ブラウザへ飛ばされやすく体験が分断） | **◎ 維持** |
| キーボード・長押し・ドラッグ等の微細挙動 | **○ ほぼ同等**（`draggable="false"` でドラッグ誤爆防止。`Space` キーはリンク標準のスクロールへ変化、iOS 通常ブラウザ長押しで標準リンクプレビュー表示） | **◎ 現行ボタン完全維持**（ただし Tab 停止数が行あたり 2 倍へ増加） | **◎ 維持** |
| 既存テスト（E2E `.tt-doc-select-btn` 26 箇所・Haskell テスト）互換 | **◎ 100% 互換**（既存 E2E に `getByRole('button')` でカード自体を参照する箇所なし） | **◎ 互換** | **◎ 互換** |
| 実装複雑度・Wasm/JS サイズ影響 | **◎ 極小**（Haskell ~15 行 + JS ~30 行 + CSS ~15 行） | **○ 小〜中**（I18n・レスポンシブ・コンパクト密度・ゴミ箱行のレイアウト調整増） | **◎ ゼロ** |

### 案 A における微細差異の評価（破棄基準に該当するか）
1. **キーボード `Space` キーの差異**: `<button>` では `Enter` / `Space` の双方で開くが、`<a>` では HTML 標準どおり `Enter` で開き `Space` は一覧スクロールとなる。Web 標準のリンク操作と一致しており、日常利用の劣化には当たらない。
2. **PC ホバー時の左下 URL プレビュー**: ブラウザが `<base>/documents/<docId>` を表示するが、むしろ「別タブで開けるリンクである」ことの自然な視覚フィードバックとなる。
3. **PC クリック微ズレ時のリンクドラッグ誤爆**: デフォルトの `<a>` はドラッグ可能だが、`draggable="false"` と CSS `user-select: none; -webkit-user-drag: none;` を付与することで `<button>` と同等のクリック安定性を確保できる。
4. **iOS Safari 通常ブラウザでの長押しプレビュー**: 長押しメニュー（「新規タブで開く」等）を提供する OS 標準機構であり、通常タップ・スクロールには影響しない（`-webkit-touch-callout: none` は「新規タブで開く」自体を消すため設定しない）。

---

## 4. Go/No-Go ゲート 3 基準に対する評価サマリ

| ゲート基準 | 判定 | 根拠 |
| --- | --- | --- |
| 1. 通常クリック・SPA 遷移の劣化なし | **PASS** | `document` capture での条件付き `preventDefault()` により通常左クリックはフルリロードせず `RequestOpenDocument`・未保存確認モーダル・URL 同期・カーソル復元が完全動作。修飾キー／中クリック時は `stopPropagation()` により元タブの二重発火を完全遮断。 |
| 2. モバイル・PWA 使い勝手の劣化なし | **PASS** | レイアウト・タッチ領域・縦スクロールは不変。PWA スタンドアロン内の通常タップは SPA 遷移で外部ブラウザへ飛ばない。通常モバイルブラウザでは長押しで「新しいタブで開く」が可能になる。 |
| 3. 見た目・アクセシビリティ・既存機能の劣化なし | **PASS** | HTML5 仕様準拠（入れ子インタラクティブ要素なし、ゴミ箱操作は兄弟要素）、CSS リセットで見た目・`:visited`・内向き `:focus-visible`・行高統一・ダークモード完全維持、`aria-current="page"` で選択中状態も改善、既存 E2E 26 箇所・単体テスト破壊ゼロ。 |

---

## 5. 境界ケースの実コード検証結果と確定仕様案

### 5-1. ゴミ箱一覧の文書
- **実コード確認**: `TamaTsuzura.Server.Storage.fetchDocumentInTx`（`Storage.hs` L1252〜1272）は `WHERE id = ? AND owner_id = ?` で取得し `deleted_at` で除外しない。クライアントの `App.hs`（`applyDocumentLoaded` / `isTrashed`）もゴミ箱内文書をディープリンク経由で読み取り専用＋「ゴミ箱から復元」バナー付きで安全に表示する。
- **仕様**: 通常一覧・ゴミ箱一覧の双方でリンク化を適用する（ゴミ箱の「復元」「完全削除」ボタンは兄弟要素 `div.tt-doc-row-actions` のため干渉なし）。

### 5-2. オフライン新規作成の未同期文書（`local-*` ID）
- **実コード確認**:
  - `mkLocalDocumentId`（`OfflineSync.hs` L1254）は `local-<micros>-<seq>`（ASCII 英数字と `-`、64 文字以内）であり、`htaccess.in`・`Static.hs`・`sw.js`・`Routing.hs` の `/documents/<docId>` パターンに合致する。
  - `App.hs` の `openDocumentWithMode`（L8870〜8905）も `isLocalDocumentId docId` 時はサーバ API を呼ばず IndexedDB `cached_docs` から `ownerId` 照合付きで読み込む。
- **トレードオフ比較**:
  - **方針 1（推奨）: `isLocalDocumentId summary.id` のみ `<button type="button" class="tt-doc-select-btn">` を維持**
    - オンライン復帰直後に別タブを開くと、元タブの背景同期による正規 ID 昇格（`renameDocumentId`）と競合して新タブが「文書が見つかりません」エラーになるレース、および仮 URL のコピー／ブックマークが同期直後に失効する事故を構造的に防げる。
    - オンライン同期が完了して正規 ID に昇格した瞬間に一覧要素が自動で `<a href="...">` へ切り替わるため実用上の支障もない（オフライン中でも既存のキャッシュ済み正規 ID 文書は `<a>` として別タブオープン可能）。
  - **方針 2（代替）: `local-*` も含め全件 `<a>` 化**
    - 同一ブラウザ内であれば同期前でも別タブで開ける（同期前に開けば `TabDocSaved` で URL も正規 ID へ追従）。ただし上記昇格レースおよび仮 URL 失効リスクが残る。
- **推奨仕様**: 方針 1（`isLocalDocumentId` は `<button>` 維持、正規 ID 文書はすべて `<a>`）を既定案としてユーザー確認する。

### 5-3. オフライン起動時の別タブオープン（正規 ID 文書）
- `src/client/web/sw.js`（L13, L44〜50, L189〜215）は `request.mode === "navigate"` の `/documents/<docId>`（サブディレクトリ配置含む）を Cache-First で `./index.html` へ解決する。
- 起動後の `App.hs` は `AuthOfflineCached` 下で IndexedDB `cached_docs` から `ownerId == currentUserId` を厳格照合して復元し、未キャッシュ時はエラー通知を出してルート URL へ復帰する（M25 / M33 で実装済み）。

### 5-4. サブディレクトリ配置（`<PUBLIC_URL_PATH>/documents/<docId>`）
- `ClientState.appBasePath` に `env.router.appBasePath` を保持し、`formatAppRoute state.appBasePath (RouteDocument summary.id)` を `href` に出力するため、ルート配置（`/documents/<id>`）・サブディレクトリ配置（`/editor/documents/<id>`）の双方で常に正しいパスが生成される。
- `AppBasePath` は `TamaTsuzura.Client.Api.resolveAppBasePath` で同一オリジンパスとして正規化・検証済みであり、プロトコル相対 URL（`//...`）や `javascript:` スキーム混入の余地はない。

### 5-5. マルチタブ同時オープン時の整合性（M15 / M33）
- 同一文書・別文書を複数タブで開いた場合、既存の `BroadcastChannel`（`TabDocSaved` / `TabDocDeleted` / `TabAuthStateChanged`）・同期ロック・409 3-way マージがそのまま動作する。
- なお、同一文書を 2 タブで同時に未保存編集した際のローカルドラフト後勝ちおよび iOS WebKit の多タブ 32-bit Wasm メモリ制約（[BROWSER_COMPATIBILITY.md](../BROWSER_COMPATIBILITY.md) §2-6）は既存マルチタブ特性と同一であり、Phase 3 でドキュメントへ明記する。

---

## 6. Phase 2 実装計画（Go 判定合意後）

1. **`src/client/src-core/TamaTsuzura/Client/App.hs`**:
   - `ClientState` へ `appBasePath :: !AppBasePath` フィールドを追加（`initialClientState` は `defaultAppBasePath` 既定で既存テスト互換を維持）。
   - `mkClientComponent` で `(initialClientState env.extensions) { appBasePath = env.router.appBasePath }` として初期化し、あわせて `updateClientCore` の `Initialize` でも `appBasePath = env.router.appBasePath` を同期する（`runActionQueue env [Initialize]` 経由の単体テスト整合）。
2. **`src/client/src-core/TamaTsuzura/Client/View.hs`**:
   - `viewDocumentRow` を更新し、`isLocalDocumentId summary.id` でない場合は `H.a_`（`HP.href_ (ms (formatAppRoute state.appBasePath (RouteDocument summary.id)))`, `HP.class_ "tt-doc-select-btn"`, `boolProp "draggable" False`, 選択中時 `HP.aria_ "current" "page"`, `HE.onClick (RequestOpenDocument summary.id)`）を出力する。
     - **Miso 1.15 `diffProps` 注意点**: `dist/web/ghc_wasm_jsffi.js`（L760〜761, L777〜778）では `"draggable" in node` が `true` のため DOM プロパティ代入 `node.draggable = newProp` が走る。`textProp "draggable" "false"` は JS の truthy 変換で `draggable === true` になるため使用禁止とし、`View.hs` L245（`boolProp "spellcheck" False`）と同様に必ず **`boolProp "draggable" False`** を使用する。
   - `isLocalDocumentId summary.id` の場合は現行どおり `H.button_`（選択中時は通常行と統一して `HP.aria_ "current" "page"` を付与）を出力する。
3. **`src/client/web/browser-bridge.js`**:
   - 純粋判定関数 `classifyDocumentLinkClick(event, anchor)` と、capture フェーズのハンドラ `handleDocumentListLinkClick(event)`（Text ノード起点の `Element` 正規化含む）を追加・エクスポートし、`initMobileViewportAndFocusBridge()` 内で `document.addEventListener("click", handleDocumentListLinkClick, true)` を登録する。
4. **`src/client/web/styles.css`**:
   - `.tt-doc-select-btn` に `text-decoration: none; font-size: inherit; line-height: 1.4; user-select: none; -webkit-user-drag: none;`、`.tt-doc-select-btn:visited` に `color: inherit;`、`.tt-doc-select-btn:focus-visible` に親 `.tt-doc-item` の `overflow: hidden` でクリップされない内向きフォーカスリング（`outline: 2px solid var(--tt-primary); outline-offset: -2px;`）を追加し、ライト／ダークモードおよび `.tt-doc-item-active` 併用時の視認性を担保する。
5. **単体テスト・E2E 検証ポイント**:
   - `src/client/test/Spec.hs`: ルート／サブディレクトリ配置での `href` 生成（`Initialize` 同期含む）、通常一覧／ゴミ箱一覧での `<a href="...">` 出力、`local-*` 文書での `<button>` 維持、選択中 `aria-current="page"` の検証を追加する（なお Miso の `toHtmlWith` は `boolProp _ False` を HTML 属性文字列として出力しない可能性があるため、`draggable` は Phase 2 で `toHtmlWith` 出力仕様を確認のうえ、実 DOM プロパティ `el.draggable === false` は Phase 3 の Playwright E2E で確実に検証する）。
   - `src/client/web/browser-bridge.test.mjs`: `classifyDocumentLinkClick` および `handleDocumentListLinkClick` について、通常左クリック（`preventDefault` のみ・伝播維持）、`Ctrl`/`Cmd`/`Shift`/`Alt` クリック（`stopPropagation` のみ・`preventDefault` なし）、非左ボタン（`button = 1 / 2`）、`defaultPrevented === true`、`target="_blank"`、`download`、Text ノード起点クリック、非対象要素クリックを網羅テスト。
