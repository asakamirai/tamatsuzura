{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | UI レイアウト・離脱保護・通知トースト・エディタ／ショートカット同期・パレット候補・
-- モーダル／設定／インスペクタ判定に関する純粋ヘルパ群 (M79 RF-CLH-06)。
module TamaTsuzura.Client.State.UiHelpers
    ( -- * 離脱保護・ブラウザタイトル・レイアウト／表示判定
      shouldGuardUnload
    , computeBrowserTitle
    , isNarrowCompactActive
    , canUseSideBySideDiff
    , effectiveDiffDisplayMode
    , isExtQuickBarExpanded
    , effectiveQuickBarCommands
    , knownSaveHookCommandKeys
    , isListFiltersExpanded
    , activeDetailFilterCount
    , isMobileBottomToolbarActive
    , shouldRenderListPane
    , isSwrAuthUnconfirmed
    , isSwrPending
    , shouldAutoFocusModalInput
    , resolveStateLocale
    , resolveStateMessages
    , canCustomizeShortcuts
    , safeIndexList
      -- * エディタ／ショートカット同期ペイロードと自動フォーカス・セッション UI 継続
    , shouldAutoFocusEditorOnOpen
    , lookupClampedCursorRecord
    , lookupClampedCursorPosition
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadForOpenWithResume
    , buildEditorSyncPayloadWithSelection
    , buildShortcutSyncPayload
    , buildSessionUiSyncPayload
    , sessionListUiToFilterContext
      -- * クイックスイッチャー／見出しパレット候補
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , resetQuickSwitcherSearchState
      -- * エラーおよび通知トースト制御
    , dismissError
    , dismissNotice
    , setStatusNotice
    , setAutoDismissNotice
    , setStickyNotice
    , setAutoDismissNoticeIfEmpty
    , setMaybeNotice
    , clearAutoDismissNotice
    , expireNoticeIfMatches
    , setNoticePaused
    , statusNoticeMessage
      -- * 表示モード切替・デバウンス定数・エディタ／設定／モーダル判定
    , nextEditorViewModeForToggle
    , listSearchDebounceMs
    , quickSwitcherSearchDebounceMs
    , splitPreviewDebounceMs
    , writingStatsDebounceMs
    , currentDocWritingGoal
    , canRunEditableHelper
    , canRunMarkdownHelper
    , canFoldMarkdownEditor
    , canToggleOutlinePanel
    , canToggleZenMode
    , toggleZenModeState
    , isEditorPaneVisible
    , isEditorEditableForMacro
    , isSettingsTabOpen
    , isInspectorTabOpen
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , availableSettingsTabs
    , hasBlockingModalOpen
    , hasActiveBatchJob
    ) where

import qualified Data.Map.Strict                     as Map
import           Data.Maybe                          (fromMaybe, isJust, isNothing)
import           Data.Set                            (Set)
import qualified Data.Set                            as Set
import           Data.Text                           (Text)
import qualified Data.Text                           as Txt
import           TamaTsuzura.Client.EditorBridge
    ( EditorStats(..)
    , EditorSyncPayload(..)
    , ShortcutSyncPayload(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    )
import           TamaTsuzura.Client.I18n
    ( EditorToolsUiMessages(..)
    , ResolvedLocale
    , UiMessages(..)
    )
import           TamaTsuzura.Client.I18n.En          (resolveUiMessages)
import           TamaTsuzura.Client.Ids
    ( NoticeTag
    , ReqSeq
    , nextReqSeq
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroStore(..)
    )
import           TamaTsuzura.Client.Markdown
    ( OutlineHeading
    , activeOutlineHeadingIndex
    , extractOutlineHeadingsFast
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , DocumentCursorPosition(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , LocalCursorContinuity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , SessionActiveDocSync(..)
    , SessionListSync(..)
    , SessionListUiState(..)
    , SessionSearchUiState(..)
    , SessionUiSyncPayload(..)
    , SyncedDisplaySettings(..)
    , clampCursorPositionToBody
    , resolveUiLocale
    )
import           TamaTsuzura.Client.QuickPalette
    ( EffectivePaletteInput(..)
    , QuickDocCandidate
    , QuickHeadingCandidate
    , mergeQuickDocSummaries
    , rankQuickDocCandidatesWithServerMatches
    , rankQuickHeadingCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts
    ( buildShortcutSyncEntriesWithMacros
    , formatEditorPlaceholderWithCustom
    )
import           TamaTsuzura.Client.State
    ( AccountSettingsState(..)
    , ActiveEditor(..)
    , ActiveModal(..)
    , BackupZipModalState(..)
    , BulkExportState(..)
    , BulkOrganizeState(..)
    , BulkTrashState(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , FilterState(..)
    , InspectorTab
    , MergeSession(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , OutlineEntry(..)
    , OutlineState(..)
    , QuickPaletteState(..)
    , RevisionHistoryState(..)
    , RoutingState(..)
    , SearchPanelState(..)
    , SessionState(..)
    , SettingsTab(..)
    , StatusNotice(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , WorkspaceLoadState(..)
    , WsAccountState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsTransferState(..)
    , WorkspaceState(..)
    , WritingStatsState(..)
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSession
    , authModeUserId
    , closeAllMenus
    , closeOverflowMenusOnly
    , defaultFilterState
    , emptyAccountSettingsState
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , isAccountSettingsBusy
    , isBlockingActiveModal
    , mkTagFilterFromList
    , modifyDevice
    , modifyWorkspace
    , publicShareDocumentMaybe
    , settingsModalTabMaybe
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.State.DocHelpers (isCurrentDocumentDirty)
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , TagFilter(..)
    , defaultDocumentSortOrder
    )
import           TamaTsuzura.Common.Auth             (UserId)
import           TamaTsuzura.Common.Document
    ( Document
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , Tag
    , isTrashed
    , mkFolderPath
    , mkTag
    , toDocumentSummary
    )
import           TamaTsuzura.Common.InlineDiff       (DiffDisplayMode(..))
import           TamaTsuzura.Common.Share            (PublicSharedDocument(..))
import           TamaTsuzura.Common.Text             (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , isMarkdownOnlyScope
    , profileSupportsSaveHook
    )

-- | 未保存変更または保存・同期・削除・復元通信中のためブラウザ離脱確認 (@beforeunload@) を
-- 有効にすべき状態か判定する。
shouldGuardUnload :: ClientState -> Bool
shouldGuardUnload state = withWorkspaceOr False checkWs state
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        isCurrentDocumentDirty state
            || ws.sync.pendingOfflineWrites > 0
            || not (Set.null ws.sync.failedOfflineWriteDocIds)
            || isJust ws.editor.activeSave
            || isJust ws.sync.syncingDocId
            || isJust ws.editor.mutatingDocumentId
            || not (Set.null ws.organize.pinningDocIds)
            || isJust ws.organize.duplicatingDocId
            || isJust ws.editor.restoringRevisionDoc
            || ws.transfer.bulkTrash.isBulkTrashMutating
            || ws.organize.bulkOrganize.isMutating
            || ws.list.isImportingDocument
            || ws.transfer.backupZip.isRestoring
            || ws.tools.templateModal.saving
            || isJust ws.tools.templateModal.deletingId
            || case ws.ui.activeModal of
                Just (ModalConflictMerge (MergeReady ms)) -> ms.isSavingMerge
                _                                         -> False

-- | 現在のクライアント状態からブラウザタブタイトル (@document.title@) に設定すべき文字列を算出する。
-- 未認証・文書未選択・狭幅モバイルの一覧ペイン表示時は既定アプリ名 (@msgs.appTitle@) を返し、
-- 文書表示時は保存済み文書タイトル (空タイトルは @msgs.untitledDocument@) を先頭に配置した
-- @\<title\> - \<appTitle\>@ 形式とする。ゴミ箱外の文書に未保存変更がある場合は先頭に @\"* \"@ を付与する。
-- タイトル入力欄の編集中 (保存前) は入力途中文字列ではなく保存済みタイトル ('Document.title') を維持し、
-- 保存完了等で 'ActiveEditor.selectedDoc' が更新された時点で新しいタイトルを反映する。
computeBrowserTitle :: UiMessages -> ClientState -> Text
computeBrowserTitle msgs state =
    case state.session of
        SessionPublicShare pv _ _ ->
            case publicShareDocumentMaybe pv of
                Just pubDoc ->
                    let rawTitle :: Text
                        rawTitle = toText pubDoc.title

                        docLabel :: Text
                        docLabel = if Txt.null rawTitle then msgs.untitledDocument else rawTitle
                    in  docLabel <> " - " <> msgs.appTitle
                Nothing ->
                    msgs.appTitle
        SessionWorkspace _ ws ->
            case ws.editor.activeEditor of
                Just ed | isEditorPaneVisible state ->
                    let doc :: Document
                        doc = ed.selectedDoc

                        rawTitle :: Text
                        rawTitle = toText doc.title

                        docLabel :: Text
                        docLabel = if Txt.null rawTitle then msgs.untitledDocument else rawTitle

                        dirtyPrefix :: Text
                        dirtyPrefix =
                            if not (isTrashed doc) && (ed.hasPendingEditorBody || ed.bodyDirty || ed.metaDirty)
                                then "* "
                                else ""
                    in  dirtyPrefix <> docLabel <> " - " <> msgs.appTitle
                _ ->
                    msgs.appTitle
        _ ->
            msgs.appTitle

-- | 現在のレイアウト密度設定とビューポート幅において、狭幅コンパクト表示が有効かを判定する。
-- @styles.css@ の 3 段階ルール（@compact@ は @<= 899px@、@auto@ は @<= 600px@）と同期させる。
isNarrowCompactActive :: ClientState -> Bool
isNarrowCompactActive state = case state.device.displaySettings.device.layoutDensity of
    DensityStandard -> False
    DensityCompact  -> state.device.isNarrowViewport || state.device.isCompactViewport
    DensityAuto     -> state.device.isCompactViewport

-- | 現在の画面幅およびレイアウト密度で Side-by-Side (並べて比較) 表示が利用可能かを判定する。
-- 狭幅モバイル (@< 900px@) およびコンパクト表示では横溢れを防ぐため @False@ を返す。
canUseSideBySideDiff :: ClientState -> Bool
canUseSideBySideDiff state =
    not state.device.isNarrowViewport
        && state.device.displaySettings.device.layoutDensity /= DensityCompact

-- | 現在の画面幅・密度設定と希望モードから実効的な差分表示モードを決定する。
effectiveDiffDisplayMode :: ClientState -> DiffDisplayMode
effectiveDiffDisplayMode state
    | canUseSideBySideDiff state = withWorkspaceOr DiffModeUnified (.transfer.diffViewMode) state
    | otherwise                  = DiffModeUnified

-- | エディタ下段の拡張クイックバーを現在展開表示すべきかを判定する。
isExtQuickBarExpanded :: ClientState -> Bool
isExtQuickBarExpanded state = case state.device.displaySettings.device.extQuickBarMode of
    ExtQuickBarExpanded  -> True
    ExtQuickBarCollapsed -> False
    ExtQuickBarAuto      -> not (isNarrowCompactActive state)

-- | 現在の有効化済み拡張とピン留め設定 ('pinnedQuickCommands') から、拡張クイックバーの表示対象コマンド列を順序通りに解決する。
-- 'pinnedQuickCommands' が 'Nothing' の場合は各有効拡張の先頭 1 コマンド（既定挙動）を返す。
effectiveQuickBarCommands :: ClientState -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
effectiveQuickBarCommands state = withWorkspaceOr [] resolveForWs state
  where
    catalog :: [ExtensionCatalogEntry]
    catalog = state.device.extensionCatalog

    resolveForWs :: WorkspaceState -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    resolveForWs ws = case ws.tools.extRuntime.pinnedQuickCommands of
        Nothing ->
            [ (entry, cmd)
            | entry <- catalog
            , Set.member entry.metadata.extensionId ws.tools.extRuntime.enabledExtensions
            , cmd <- take 1 entry.commands
            ]
        Just pins ->
            [ (entry, cmd)
            | (extId, cmdId) <- pins
            , Set.member extId ws.tools.extRuntime.enabledExtensions
            , Just (entry, cmd) <- [lookupCatalogCmd extId cmdId]
            ]

    lookupCatalogCmd :: ExtensionId -> CommandId -> Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
    lookupCatalogCmd extId cmdId =
        case filter (\ e -> e.metadata.extensionId == extId) catalog of
            (entry : _) ->
                case filter (\ c -> c.commandId == cmdId) entry.commands of
                    (cmd : _) -> Just (entry, cmd)
                    []        -> Nothing
            [] -> Nothing

-- | カタログ内の保存前自動整形 (Format on Save) 対応コマンド @(ExtensionId, CommandId)@ 集合を返す (M69 Phase 2)。
knownSaveHookCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
knownSaveHookCommandKeys state = Set.fromList
    [ (entry.metadata.extensionId, cmd.commandId)
    | entry <- state.device.extensionCatalog
    , cmd <- entry.commands
    , profileSupportsSaveHook cmd.executionProfile
    ]

-- | 文書一覧サイドバーの詳細フィルタ（タグ・並び順・フォルダ階層ツリー）を展開表示すべきかを判定する。
-- PC ブラウザ広幅・モバイル狭幅・標準／コンパクトを問わず既定で折りたたみとし、
-- セッション内のトグル操作 ('ToggleListFilters') によって展開／折りたたみを切り替える。
isListFiltersExpanded :: ClientState -> Bool
isListFiltersExpanded = withWorkspaceOr False (\ ws -> fromMaybe False ws.organize.listFiltersExpandedOverride)

-- | 詳細フィルタ領域内に隠れる非既定条件（フォルダ・タグ/タグなし・形式・ピン留め・並び順）の適用件数を数える。
-- 折りたたみ時の可視インジケータ表示に用いる。
activeDetailFilterCount :: FilterState -> Int
activeDetailFilterCount flt =
    folderCount + tagCount + formatCount + pinnedCount + sortCount
  where
    folderCount :: Int
    folderCount = if flt.folderSelection /= FolderSelectAll then 1 else 0

    tagCount :: Int
    tagCount = if flt.tagSelection /= TagFilterAll then 1 else 0

    formatCount :: Int
    formatCount = if isJust flt.selectedFormat then 1 else 0

    pinnedCount :: Int
    pinnedCount = if flt.onlyPinned then 1 else 0

    sortCount :: Int
    sortCount = if flt.sortOrder /= defaultDocumentSortOrder then 1 else 0

-- | 現在のビューポート幅と表示設定から、スマートフォン向け下部固定操作バーを適用するか判定する。
-- PC 広幅 (@>= 900px@) では設定値にかかわらず常に @False@ を返し、従来レイアウトを維持する。
isMobileBottomToolbarActive :: ClientState -> Bool
isMobileBottomToolbarActive state =
    (state.device.isNarrowViewport || state.device.isCompactViewport)
        && state.device.displaySettings.device.mobileToolbarPosition /= ToolbarTop

-- | 文書一覧サイドバーペイン ('viewListPane') の VDOM を構築すべきか判定する (M73 Phase 1)。
-- モバイル狭幅のエディタ表示中・PC 広幅のサイドバー折りたたみ中・Zen モード中・公開共有表示中、
-- およびディープリンク起動直後のビューポート／表示設定確定前は @False@ を返し、
-- @.tt-shell@ 内では空プレースホルダ (@tt-slot-empty@) へ置換して子インデックス不変条件を保つ。
shouldRenderListPane :: ClientState -> Bool
shouldRenderListPane st = case st.session of
    SessionWorkspace _ ws -> canShowListPane ws
    _                     -> False
  where
    dev :: DeviceState
    dev = st.device

    isNarrow :: Bool
    isNarrow = dev.isNarrowViewport || dev.isCompactViewport

    canShowListPane :: WorkspaceState -> Bool
    canShowListPane ws
        | dev.routing.initialRoutePending             = False
        | ws.ui.zenModeActive                            = False
        | isNarrow                                    = ws.editor.mobilePane == PaneList
        | dev.displaySettings.device.sidebarCollapsed = False
        | (not dev.viewportNarrowResolved || not dev.displaySettingsResolved)
            && (isJust dev.routing.pendingDeepLinkDocId
                || isJust ws.editor.openingDocumentId
                || ws.editor.mobilePane == PaneEditor) = False
        | otherwise = True

-- | キャッシュ先行表示 (SWR) 中で、まだオンライン認証 (CSRF トークン) が確定していない状態か判定する (M73 Phase 2)。
-- @True@ の間はセッション・ログアウト等の認証確定前ガードとして機能する。
isSwrAuthUnconfirmed :: ClientState -> Bool
isSwrAuthUnconfirmed = maybe False authModeIsSwrUnconfirmed . workspaceModeMaybe

-- | キャッシュ先行表示 (SWR) の認証確認または昇格後の対象文書再検証が完了待ちか判定する (M73 Phase 2)。
-- @True@ の間はローカル編集・ドラフト自動退避および保存予約 ('swrPendingSave') のみを許可し、
-- CSRF 必須の状態変更操作・再認証・保護データ破棄・未確定文書への PWA 記憶書込を抑止／待機する。
isSwrPending :: ClientState -> Bool
isSwrPending = maybe False authModeIsSwrPending . workspaceModeMaybe

-- | 文書オープン時に CodeMirror 6 エディタへ自動フォーカスしてよいかを純粋に判定する。
-- PC 広幅・非粗ポインタかつ編集可能な通常執筆状態のみ 'True' とし、
-- モバイル狭幅・タッチ環境（ソフトキーボードの誤展開防止）や、
-- ゴミ箱の読み取り専用文書・プレビューモード・モーダル／補助パネル展開中は 'False' を返す。
shouldAutoFocusEditorOnOpen :: ClientState -> Bool
shouldAutoFocusEditorOnOpen state = withWorkspaceOr False checkWs state
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws = case ws.editor.activeEditor of
        Nothing -> False
        Just ed ->
            not (isTrashed ed.selectedDoc)
                && not state.device.isNarrowViewport
                && not state.device.hasCoarsePointer
                && ws.editor.editorViewMode /= ModePreview
                && not ws.tools.revisionHistory.isOpen
                && not ws.editor.searchPanel.isOpen
                && isNothing ws.ui.activeModal
                && isNothing ws.ui.activeConfirm

-- | 指定文書の記憶済みカーソル・選択・スクロール・折りたたみレコードを現在ユーザー所有分で参照し、
-- 現在の本文長・総行数へ安全にクランプした 'DocumentCursorPosition' を返す (M85 P-STATE-01 / P-STATE-04)。
lookupClampedCursorRecord :: DocumentId -> Text -> ClientState -> Maybe DocumentCursorPosition
lookupClampedCursorRecord docId bodyText state = do
    (mode, ws) <- workspaceWithMode state
    pos <- Map.lookup docId ws.cursorState.cursorPositions
    if pos.ownerId == authModeUserId mode
        then Just (clampCursorPositionToBody bodyText pos)
        else Nothing

-- | 指定文書の記憶済みカーソル・スクロール位置を現在ユーザー所有分で参照し、
-- 現在の本文長へ安全にクランプした @(cursorOffset, scrollTop)@ を返す。
lookupClampedCursorPosition :: DocumentId -> Text -> ClientState -> Maybe (Int, Int)
lookupClampedCursorPosition docId bodyText state =
    fmap (\ pos -> (pos.cursorOffset, pos.scrollTop)) (lookupClampedCursorRecord docId bodyText state)

-- | 現在のクライアント状態から CodeMirror 6 同期ペイロードを構築する (非オープン更新向け、自動フォーカスなし)。
buildEditorSyncPayload :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayload msgs shouldResetHistory =
    buildEditorSyncPayloadWithSelection msgs shouldResetHistory Nothing

-- | 文書オープン／再オープン向けに、記憶済みカーソル・スクロール位置の復元および
-- 環境別の自動フォーカス判定を組み込んだ CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadForOpen :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayloadForOpen msgs shouldResetHistory =
    buildEditorSyncPayloadForOpenWithResume msgs shouldResetHistory False False

-- | メモリ破棄復帰時のカーソル行ハイライトおよび 1 タップ入力再開チップ指定を伴って
-- 文書オープン用 CodeMirror 6 同期ペイロードを構築する (M85 P-STATE-01 / P-STATE-04 / P-STATE-05)。
buildEditorSyncPayloadForOpenWithResume ::
       UiMessages
    -> Bool
    -> Bool
    -> Bool
    -> ClientState
    -> Maybe EditorSyncPayload
buildEditorSyncPayloadForOpenWithResume msgs shouldResetHistory resumeHighlightFlag showResumeChipFlag state = do
    ws <- workspaceMaybe state
    ed <- ws.editor.activeEditor
    let doc :: Document
        doc = ed.selectedDoc

        bodyText :: Text
        bodyText = toText ed.draft.body

        mRestored :: Maybe DocumentCursorPosition
        mRestored = lookupClampedCursorRecord doc.id bodyText state

        readOnlyDoc :: Bool
        readOnlyDoc = isTrashed doc

        effMsgs :: UiMessages
        effMsgs = resolveStateMessages state
    Just EditorSyncPayload
        { docId                    = toText doc.id
        , version                  = state.device.editorSyncVersion
        , body                     = bodyText
        , format                   = ed.draft.format
        , readOnly                 = readOnlyDoc
        , placeholder              = formatEditorPlaceholderWithCustom msgs state.device.shortcutPlatform ws.tools.customShortcuts
        , resetHistory             = shouldResetHistory
        , selection                = Nothing
        , initialCursorOffset      = fmap (.cursorOffset) mRestored
        , initialSelectionAnchor   = mRestored >>= (.continuity.selectionAnchor)
        , initialScrollTop         = fmap (.scrollTop) mRestored
        , initialTopVisibleLine    = mRestored >>= (.continuity.topVisibleLine)
        , initialPreviewScrollTop  = mRestored >>= (.continuity.previewScrollTop)
        , initialPreviewScrollLeft = mRestored >>= (.continuity.previewScrollLeft)
        , initialPreviewSourceLine = mRestored >>= (.continuity.previewSourceLine)
        , initialFoldedRanges      =
            if ed.draft.format == FormatMarkdown
                then maybe [] (.continuity.foldedRanges) mRestored
                else []
        , autoFocus                = shouldAutoFocusEditorOnOpen state
        , isPreviewOnlyMode        = ws.editor.editorViewMode == ModePreview
        , resumeHighlight          = resumeHighlightFlag
        , showResumeFocusChip      = showResumeChipFlag && not readOnlyDoc
        , resumeChipLabel          = effMsgs.editorToolsUi.actionResumeTyping
        }

-- | 任意の選択範囲指定付きで CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadWithSelection ::
       UiMessages
    -> Bool
    -> Maybe (Int, Int)
    -> ClientState
    -> Maybe EditorSyncPayload
buildEditorSyncPayloadWithSelection msgs shouldResetHistory mSel state = do
    ws <- workspaceMaybe state
    ed <- ws.editor.activeEditor
    Just EditorSyncPayload
        { docId                    = toText ed.selectedDoc.id
        , version                  = state.device.editorSyncVersion
        , body                     = toText ed.draft.body
        , format                   = ed.draft.format
        , readOnly                 = isTrashed ed.selectedDoc
        , placeholder              = formatEditorPlaceholderWithCustom msgs state.device.shortcutPlatform ws.tools.customShortcuts
        , resetHistory             = shouldResetHistory
        , selection                = mSel
        , initialCursorOffset      = Nothing
        , initialSelectionAnchor   = Nothing
        , initialScrollTop         = Nothing
        , initialTopVisibleLine    = Nothing
        , initialPreviewScrollTop  = Nothing
        , initialPreviewScrollLeft = Nothing
        , initialPreviewSourceLine = Nothing
        , initialFoldedRanges      = []
        , autoFocus                = False
        , isPreviewOnlyMode        = ws.editor.editorViewMode == ModePreview
        , resumeHighlight          = False
        , showResumeFocusChip      = False
        , resumeChipLabel          = ""
        }

-- | 現在のクライアント状態から @sessionStorage@ UI 継続ストアへ同期すべきペイロードを純粋に構築する (M85 P-STATE-03 / P-STATE-04)。
-- 初回文書 UI 復元完了前 ('initialDocUiRestorePending') は @activeDoc@ を省略し、
-- 文書ダイレクト起動で一覧未要求の間は @listState@ を省略して既存の @sessionStorage@ 記録を保護する。
buildSessionUiSyncPayload :: ClientState -> Maybe SessionUiSyncPayload
buildSessionUiSyncPayload state = case state.session of
    SessionWorkspace mode ws | not ws.ui.isLoggingOut ->
        let uid :: UserId
            uid = authModeUserId mode

            appBase :: Text
            appBase = toText state.device.routing.appBasePath

            mActiveDoc :: Maybe SessionActiveDocSync
            mActiveDoc
                | ws.account.workspaceLoad.initialDocUiRestorePending = Nothing
                | otherwise = fmap
                    (\ ed -> SessionActiveDocSync
                        { docId        = ed.selectedDoc.id
                        , searchPanel  = SessionSearchUiState
                            { isOpen        = ws.editor.searchPanel.isOpen
                            , showReplace   = ws.editor.searchPanel.showReplace
                            , query         = ws.editor.searchPanel.query
                            , replacement   = ws.editor.searchPanel.replacement
                            , caseSensitive = ws.editor.searchPanel.caseSensitive
                            , wholeWord     = ws.editor.searchPanel.wholeWord
                            , useRegex      = ws.editor.searchPanel.useRegex
                            }
                        , inspectorTab = ws.ui.inspectorTab
                        }
                    )
                    ws.editor.activeEditor

            mListSync :: Maybe SessionListSync
            mListSync
                | ws.account.workspaceLoad.listDataRequested || ws.cache.isServingOfflineCache =
                    let flt :: FilterState
                        flt = ws.list.filterState

                        (mFolderTxt, isUnfoldered) = case flt.folderSelection of
                            FolderSelectAll     -> (Nothing, False)
                            FolderSelectRoot    -> (Nothing, True)
                            FolderSelectPath fp -> (Just (toText fp), False)
                    in  Just SessionListSync
                            { status            = flt.status
                            , searchInput       = flt.searchInput
                            , tags              = map toText (filterSelectedTags flt)
                            , tagMode           = filterTagFilterMode flt
                            , untagged          = filterUntaggedOnly flt
                            , folder            = mFolderTxt
                            , unfoldered        = isUnfoldered
                            , includeSubfolders = flt.includeSubfolders
                            , selectedFormat    = flt.selectedFormat
                            , onlyPinned        = flt.onlyPinned
                            , sortOrder         = flt.sortOrder
                            , filtersExpanded   = ws.organize.listFiltersExpandedOverride
                            }
                | otherwise = Nothing
        in  if isJust mActiveDoc || isJust mListSync
                then Just SessionUiSyncPayload
                    { appBasePath = appBase
                    , ownerId     = uid
                    , activeDoc   = mActiveDoc
                    , listState   = mListSync
                    }
                else Nothing
    _ -> Nothing

-- | @sessionStorage@ から読み取った 'SessionListUiState' を検証済みの 'FilterState'・
-- 詳細フィルタ開閉オーバーライド・一覧スクロール復元値・非既定コンテキスト有無へ純粋に変換する (M85 P-STATE-04)。
sessionListUiToFilterContext ::
       SessionListUiState
    -> (FilterState, Maybe Bool, Maybe (Int, Int), Bool)
sessionListUiToFilterContext listUi =
    let parsedTags :: [Tag]
        parsedTags =
            [ tg
            | rawTag <- listUi.tags
            , Right tg <- [mkTag rawTag]
            ]

        tagSel :: TagFilter
        tagSel
            | listUi.untagged = TagFilterUntagged
            | otherwise       = mkTagFilterFromList parsedTags listUi.tagMode

        folderSel :: FolderSelection
        folderSel
            | listUi.unfoldered = FolderSelectRoot
            | otherwise =
                maybe
                    FolderSelectAll
                    FolderSelectPath
                    (listUi.folder >>= (either (const Nothing) Just . mkFolderPath))

        effSort :: DocumentSortOrder
        effSort = case (listUi.status, listUi.sortOrder) of
            (StatusTrashed, ord) -> ord
            (_, SortDeletedDesc) -> defaultDocumentSortOrder
            (_, SortDeletedAsc)  -> defaultDocumentSortOrder
            (_, ord)             -> ord

        restoredFilter :: FilterState
        restoredFilter = FilterState
            { status            = listUi.status
            , searchInput       = listUi.searchInput
            , tagSelection      = tagSel
            , selectedFormat    = listUi.selectedFormat
            , onlyPinned        = listUi.onlyPinned
            , folderSelection   = folderSel
            , includeSubfolders = listUi.includeSubfolders
            , sortOrder         = effSort
            }

        mScroll :: Maybe (Int, Int)
        mScroll =
            if listUi.listScrollTop > 0 || listUi.sidebarScrollTop > 0
                then Just (max 0 listUi.listScrollTop, max 0 listUi.sidebarScrollTop)
                else Nothing

        hasNonDefault :: Bool
        hasNonDefault =
            restoredFilter /= defaultFilterState
                || isJust listUi.filtersExpanded
                || isJust mScroll
    in  (restoredFilter, listUi.filtersExpanded, mScroll, hasNonDefault)

-- | 現在のプラットフォーム・有効拡張・非空マクロスロット・カスタムショートカットから JS 側ディスパッチ同期ペイロードを構築する。
buildShortcutSyncPayload :: UiMessages -> ClientState -> ShortcutSyncPayload
buildShortcutSyncPayload msgs state =
    let (customMap, enabledExtCmds, activeMacroSlots) = case workspaceMaybe state of
            Nothing -> (Map.empty, [], [])
            Just ws ->
                ( ws.tools.customShortcuts
                , [ (entry.metadata.extensionId, cmd.commandId, isMarkdownOnlyScope cmd.formatScope)
                  | entry <- state.device.extensionCatalog
                  , Set.member entry.metadata.extensionId ws.tools.extRuntime.enabledExtensions
                  , cmd <- entry.commands
                  ]
                , [ slot.slotId
                  | slot <- ws.tools.macroStore.slots
                  , not (null slot.steps)
                  ]
                )
        (bs, gks) = buildShortcutSyncEntriesWithMacros state.device.shortcutPlatform customMap enabledExtCmds activeMacroSlots
    in  ShortcutSyncPayload
            { bindings    = bs
            , guardKeys   = gks
            , placeholder = formatEditorPlaceholderWithCustom msgs state.device.shortcutPlatform customMap
            }

-- | モーダル起動時にテキスト入力欄へ自動フォーカスしてよいかを純粋に判定する (M70 Phase 1)。
-- タッチ主体の環境 (@hasCoarsePointer@ かつ外付けキーボード未検出) では、
-- 意図しないソフトキーボードの自動展開を防ぐため 'False' を返す。
shouldAutoFocusModalInput :: ClientState -> Bool
shouldAutoFocusModalInput state =
    not state.device.hasCoarsePointer || state.device.hasExternalKeyboard

-- | 現在の 'ClientState'（ユーザー設定 'DisplaySettings.locale' とブラウザ検出ロケール）から
-- 解決済み UI ロケールを算出する (M70 Phase 3)。
resolveStateLocale :: ClientState -> ResolvedLocale
resolveStateLocale state =
    resolveUiLocale state.device.displaySettings.synced.locale state.device.browserLocale

-- | 現在の 'ClientState' に対応する解決済み 'UiMessages' メッセージカタログを返す (M70 Phase 3)。
resolveStateMessages :: ClientState -> UiMessages
resolveStateMessages = resolveUiMessages . resolveStateLocale

-- | 現在のビューポート・ポインタ種別・外部キーボード検出状態からショートカットカスタマイズ可否を判定する (M69 Phase 3)。
canCustomizeShortcuts :: ClientState -> Bool
canCustomizeShortcuts state =
    not (state.device.isNarrowViewport && state.device.hasCoarsePointer) || state.device.hasExternalKeyboard

-- | 範囲外でも例外を投げない安全なリスト添字参照。
safeIndexList :: Int -> [a] -> Maybe a
safeIndexList idx xs
    | idx < 0   = Nothing
    | otherwise = case drop idx xs of
        (y : _) -> Just y
        []      -> Nothing

-- | 文書クイックスイッチャー向けのランキング済み文書候補一覧を純粋に構築する。
-- 一覧読み込み済み文書・現在ユーザー所有のオフラインキャッシュ文書・現在選択中文書を統合し、
-- ゴミ箱文書を除外した上で複数語／ファジー検索および MRU 優先順位を適用する。
buildQuickDocCandidates :: UiMessages -> ClientState -> [QuickDocCandidate]
buildQuickDocCandidates msgs state = case state.session of
    SessionWorkspace mode ws ->
        let uid :: UserId
            uid = authModeUserId mode

            ownerCachedSummaries :: [CachedDocumentSummary]
            ownerCachedSummaries =
                [ cd
                | cd <- Map.elems ws.cache.cachedDocSummaries
                , cd.ownerId == uid
                ]

            cachedDocIdSet :: Set DocumentId
            cachedDocIdSet = Set.fromList (map (\ cd -> cd.summary.id) ownerCachedSummaries)

            effectiveQuery :: Text
            effectiveQuery = case resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery of
                PaletteInputDocs q -> q
                _                  -> ws.tools.quickPalette.commandPaletteQuery

            isOnlineAuthed :: Bool
            isOnlineAuthed =
                state.device.networkStatus /= NetworkOffline
                    && isJust (authModeSession mode)

            liveQuickSwitcherDocs :: [DocumentSummary]
            liveQuickSwitcherDocs =
                if isOnlineAuthed
                    then ws.tools.quickPalette.quickSwitcherDocs
                    else []

            mergedActiveDocs :: [DocumentSummary]
            mergedActiveDocs =
                mergeQuickDocSummaries
                    (liveQuickSwitcherDocs <> ws.list.documentSummaries)
                    (map (.summary) ownerCachedSummaries)
                    (toDocumentSummary . (.selectedDoc) <$> ws.editor.activeEditor)

            serverMatchedIds :: Set DocumentId
            serverMatchedIds
                | isOnlineAuthed
                    && not (Txt.null (Txt.strip effectiveQuery))
                    && Txt.strip ws.tools.quickPalette.quickSwitcherSearchQuery == Txt.strip effectiveQuery =
                    Set.fromList (map (.id) liveQuickSwitcherDocs)
                | otherwise = Set.empty

            mCurrentId :: Maybe DocumentId
            mCurrentId = fmap (\ ed -> ed.selectedDoc.id) ws.editor.activeEditor
        in  rankQuickDocCandidatesWithServerMatches
                effectiveQuery
                msgs.untitledDocument
                ws.tools.quickPalette.recentDocIds
                mCurrentId
                cachedDocIdSet
                serverMatchedIds
                mergedActiveDocs
    _ -> []

-- | パレット @\@@ 見出しジャンプモードの候補一覧を構築する。
-- Markdown 文書が開かれていない場合は空リストを返す。
buildQuickHeadingCandidates :: ClientState -> Text -> [QuickHeadingCandidate]
buildQuickHeadingCandidates state rawHeadingQuery = withWorkspaceOr [] buildForWs state
  where
    buildForWs :: WorkspaceState -> [QuickHeadingCandidate]
    buildForWs ws = case ws.editor.activeEditor of
        Just ed | ed.draft.format == FormatMarkdown ->
            let rawBody :: Text
                rawBody = toText ed.draft.body

                headings :: [OutlineHeading]
                headings
                    | ws.editor.outline.hasCachedOutline && ws.editor.outline.cachedOutlineSource == rawBody = map (.heading) ws.editor.outline.cachedOutlineEntries
                    | otherwise                                                              = extractOutlineHeadingsFast rawBody

                activeIdx :: Maybe Int
                activeIdx = activeOutlineHeadingIndex ed.editorStats.cursorLine headings
            in  rankQuickHeadingCandidates rawHeadingQuery activeIdx headings
        _ -> []

-- | クイックスイッチャーの一時検索結果キャッシュおよび進行中リクエスト・デバウンス世代を破棄する。
resetQuickSwitcherSearchState :: ClientState -> ClientState
resetQuickSwitcherSearchState = modifyWorkspace $ \ ws -> ws
    { tools = ws.tools
        { quickPalette = ws.tools.quickPalette
        { quickSwitcherDocs        = []
        , quickSwitcherSearchQuery = ""
        , quickSwitcherLoading     = False
        , quickSwitcherReqSeq      = nextReqSeq ws.tools.quickPalette.quickSwitcherReqSeq
        , quickSwitcherDebSeq      = nextReqSeq ws.tools.quickPalette.quickSwitcherDebSeq
        }
        }
    }

-- | 表示中のエラーメッセージをクリアする。
dismissError :: ClientState -> ClientState
dismissError = modifyDevice $ \ d -> d
    { lastError = Nothing
    , routing   = d.routing { pendingRouteError = Nothing }
    }

-- | 表示中の通知トーストをクリアする。
dismissNotice :: ClientState -> ClientState
dismissNotice = modifyDevice (\ d -> d { statusNotice = Nothing })

-- | 指定した持続方式で通知トーストを発行し、単調増加の世代トークンを進める。
setStatusNotice :: NoticePersistence -> Text -> ClientState -> ClientState
setStatusNotice persist msg = modifyDevice $ \ d ->
    let nextSeq :: ReqSeq NoticeTag
        nextSeq = nextReqSeq d.noticeSeqCounter
    in  d
            { statusNotice     = Just StatusNotice
                { message     = msg
                , persistence = persist
                , noticeSeq   = nextSeq
                , isPaused    = False
                }
            , noticeSeqCounter = nextSeq
            }

-- | 一定時間後に自動消去される通常の正常系通知を発行する。
setAutoDismissNotice :: Text -> ClientState -> ClientState
setAutoDismissNotice = setStatusNotice NoticeAutoDismiss

-- | 手動クローズまで表示を維持する注意喚起・次アクション案内通知を発行する。
setStickyNotice :: Text -> ClientState -> ClientState
setStickyNotice = setStatusNotice NoticeSticky

-- | すでに通知が表示されていない場合のみ自動消去通知を発行する。
setAutoDismissNoticeIfEmpty :: Text -> ClientState -> ClientState
setAutoDismissNoticeIfEmpty msg state = case state.device.statusNotice of
    Just _  -> state
    Nothing -> setAutoDismissNotice msg state

-- | 任意の通知設定 ('Just (persist, msg)') があれば発行し、'Nothing' なら通知をクリアする。
setMaybeNotice :: Maybe (NoticePersistence, Text) -> ClientState -> ClientState
setMaybeNotice Nothing               state = dismissNotice state
setMaybeNotice (Just (persist, msg)) state = setStatusNotice persist msg state

-- | 自動消去対象の正常系通知のみをクリアし、スティッキー通知は維持する。
clearAutoDismissNotice :: ClientState -> ClientState
clearAutoDismissNotice = modifyDevice $ \ d -> case d.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss -> d { statusNotice = Nothing }
    _                                           -> d

-- | 指定世代の自動消去通知が未停止のまま表示中であれば消去する。
-- 世代不一致・スティッキー通知・ホバー／フォーカス一時停止中の場合は何もしない。
expireNoticeIfMatches :: ReqSeq NoticeTag -> ClientState -> ClientState
expireNoticeIfMatches seqNo = modifyDevice $ \ d -> case d.statusNotice of
    Just n
        | n.noticeSeq == seqNo
        , n.persistence == NoticeAutoDismiss
        , not n.isPaused ->
            d { statusNotice = Nothing }
    _ -> d

-- | 自動消去トーストのホバー／フォーカス一時停止状態を切り替える。
-- スティッキー通知や非表示時は状態を変更しない。
setNoticePaused :: Bool -> ClientState -> ClientState
setNoticePaused paused = modifyDevice $ \ d -> case d.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss ->
        d { statusNotice = Just n { isPaused = paused } }
    _ -> d

-- | 表示中の通知文言のみを取り出す。
statusNoticeMessage :: ClientState -> Maybe Text
statusNoticeMessage state = (.message) <$> state.device.statusNotice

-- | 編集 / プレビュー切替ショートカット (@Ctrl+Alt+P@ / @Cmd+Option+P@) 押下時の次モードを算出する。
-- 広幅時は @ModeEdit -> ModeSplit -> ModePreview -> ModeEdit@、狭幅時は @ModeEdit <-> ModePreview@ を巡回する
-- (M67 Phase 1 より Markdown / プレーンテキスト両形式で利用可能)。
nextEditorViewModeForToggle :: Bool -> DocumentFormat -> EditorViewMode -> EditorViewMode
nextEditorViewModeForToggle True  _ ModeEdit    = ModePreview
nextEditorViewModeForToggle True  _ ModeSplit   = ModePreview
nextEditorViewModeForToggle True  _ ModePreview = ModeEdit
nextEditorViewModeForToggle False _ ModeEdit    = ModeSplit
nextEditorViewModeForToggle False _ ModeSplit   = ModePreview
nextEditorViewModeForToggle False _ ModePreview = ModeEdit

-- | サイドバー検索入力の自動再検索デバウンス待機時間 (ミリ秒)。
listSearchDebounceMs :: Int
listSearchDebounceMs = 280

-- | クイックスイッチャー全件検索の自動再検索デバウンス待機時間 (ミリ秒)。
quickSwitcherSearchDebounceMs :: Int
quickSwitcherSearchDebounceMs = 200

-- | 分割プレビュー更新のデバウンス待機時間 (ミリ秒)。
splitPreviewDebounceMs :: Int
splitPreviewDebounceMs = 350

-- | 目標文字数設定中に統計ポップオーバーが閉じている際の本文変更統計再計算デバウンス間隔 (ミリ秒)。
writingStatsDebounceMs :: Int
writingStatsDebounceMs = 450

-- | 現在選択中の文書に設定されている目標文字数を取得する。
currentDocWritingGoal :: ClientState -> Maybe Int
currentDocWritingGoal = withWorkspaceOr Nothing $ \ ws ->
    ws.editor.activeEditor >>= (\ ed -> Map.lookup ed.selectedDoc.id ws.editor.writingStats.writingGoals)

-- | 選択文書が編集可能状態（ゴミ箱外・エディタ表示中・非プレビュー専用・履歴閉鎖中）かを判定する。
canRunEditableHelper :: ClientState -> Bool
canRunEditableHelper st = withWorkspaceOr False checkWs st
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        maybe False (\ ed -> not (isTrashed ed.selectedDoc)) ws.editor.activeEditor
            && isEditorPaneVisible st
            && ws.editor.editorViewMode /= ModePreview
            && not ws.tools.revisionHistory.isOpen

-- | 選択文書が編集可能な Markdown 文書であり、Markdown 補助操作を実行できるかを判定する。
canRunMarkdownHelper :: ClientState -> Bool
canRunMarkdownHelper st =
    canRunEditableHelper st && withWorkspaceOr False (\ ws -> maybe False (\ ed -> ed.draft.format == FormatMarkdown) ws.editor.activeEditor) st

-- | コード折りたたみ操作（全折畳・全展開）は本文を変更しない表示操作のため、
-- ゴミ箱内の読み取り専用 Markdown 文書でもエディタ表示中であれば許可する。
canFoldMarkdownEditor :: ClientState -> Bool
canFoldMarkdownEditor st = withWorkspaceOr False checkWs st
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        maybe False (\ ed -> ed.draft.format == FormatMarkdown) ws.editor.activeEditor
            && isEditorPaneVisible st
            && ws.editor.editorViewMode /= ModePreview
            && not ws.tools.revisionHistory.isOpen
            && isNothing (settingsModalTabMaybe st)

-- | ライブアウトラインパネルの開閉・ジャンプ操作を受け付けられる Markdown 表示コンテキストか判定する。
-- 編集・分割・プレビューの全モードおよびゴミ箱内の読み取り専用 Markdown 文書で許可する。
canToggleOutlinePanel :: ClientState -> Bool
canToggleOutlinePanel st = withWorkspaceOr False checkWs st
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        maybe False (\ ed -> ed.draft.format == FormatMarkdown) ws.editor.activeEditor
            && isEditorPaneVisible st
            && not ws.tools.revisionHistory.isOpen
            && isNothing (settingsModalTabMaybe st)

-- | 集中（Zen）モードを有効・維持できる編集コンテキストか判定する。
-- Markdown / プレーンテキスト双方で利用でき、文書未選択・一覧ペイン・履歴展開・設定モーダル処理中時は抑止する。
canToggleZenMode :: ClientState -> Bool
canToggleZenMode st = withWorkspaceOr False checkWs st
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws =
        isJust ws.editor.activeEditor
            && isEditorPaneVisible st
            && not ws.tools.revisionHistory.isOpen
            && not (isSettingsModalBusy st)

-- | 集中（Zen）モードの ON/OFF 遷移を純粋に適用する。
-- ツールバーボタン ('ToggleZenMode') とショートカット ('EvtBuiltinShortcut ScToggleZenMode') で単一ソース化し、
-- 突入時は競合する設定モーダル・文書インスペクタ・統計ポップオーバー・オーバーフローメニューを閉じる。
toggleZenModeState :: ClientState -> ClientState
toggleZenModeState s = case workspaceMaybe s of
    Nothing -> s
    Just ws ->
        let nextZen :: Bool
            nextZen = not ws.ui.zenModeActive

            base :: ClientState
            base = if nextZen then closeAllMenus (closeSettingsModalStateIfIdle s) else closeOverflowMenusOnly s
        in  modifyWorkspace
                (\ w -> w
                    { ui = w.ui
                        { zenModeActive = nextZen
                        , inspectorTab  = if nextZen then Nothing else w.ui.inspectorTab
                        }
                    })
                base

-- | 現在の画面幅・モバイルペイン選択状態でエディタペインが画面上に表示されているかを判定する。
isEditorPaneVisible :: ClientState -> Bool
isEditorPaneVisible st = not (st.device.isNarrowViewport && withWorkspaceOr True (\ ws -> ws.editor.mobilePane == PaneList) st)

-- | 現在エディタがキーボードマクロの録画・再生を受け付けられる状態かを判定する。
-- ビュー層 ('View.hs') と更新層 ('App.hs') で判定を単一ソース化するために公開する。
isEditorEditableForMacro :: ClientState -> Bool
isEditorEditableForMacro stNow = withWorkspaceOr False checkWs stNow
  where
    checkWs :: WorkspaceState -> Bool
    checkWs ws = case ws.editor.activeEditor of
        Just ed ->
            not (isTrashed ed.selectedDoc)
                && isEditorPaneVisible stNow
                && ws.editor.editorViewMode /= ModePreview
                && not ws.tools.revisionHistory.isOpen
                && isNothing ws.editor.activeSave
                && isNothing ws.editor.mutatingDocumentId
                && isNothing ws.editor.restoringRevisionDoc
        Nothing ->
            False

-- | 統合設定モーダルが指定タブで開かれているかを判定する (M78 RF-UI-01)。
isSettingsTabOpen :: SettingsTab -> ClientState -> Bool
isSettingsTabOpen tab st = settingsModalTabMaybe st == Just tab

-- | 共通文書インスペクタが指定タブで開かれているかを判定する (M78 RF-UI-03)。
isInspectorTabOpen :: InspectorTab -> ClientState -> Bool
isInspectorTabOpen tab = withWorkspaceOr False (\ ws -> ws.ui.inspectorTab == Just tab)

-- | 統合設定モーダル内で中断不可な処理（アカウント変更・キャッシュ再構築等）が進行中かを判定する。
isSettingsModalBusy :: ClientState -> Bool
isSettingsModalBusy st =
    st.device.versionInfo.isRebuildingCache
        || withWorkspaceOr False (isAccountSettingsBusy . (.account.accountSettings)) st

-- | 進行中のアカウント変更・キャッシュ再構築がない場合のみ統合設定モーダルを閉じ、
-- パスワード入力値や確認ステップ等の一時状態を安全に初期化する (M78 RF-UI-01)。
closeSettingsModalStateIfIdle :: ClientState -> ClientState
closeSettingsModalStateIfIdle s
    | isSettingsModalBusy s = s
    | isNothing (settingsModalTabMaybe s) = s
    | otherwise =
        let nextDev :: DeviceState
            nextDev = s.device
                { versionInfo = s.device.versionInfo
                    { runtimeDiagCopyOutcome = Nothing
                    , isCheckingSw           = False
                    , confirmingCacheRebuild = False
                    , isRebuildingCache      = False
                    , fetchSeq               = nextReqSeq s.device.versionInfo.fetchSeq
                    }
                }
        in  case s.session of
                SessionWorkspace m ws -> ClientState
                    { device  = nextDev
                    , session = SessionWorkspace m ws
                        { ui      = ws.ui { activeModal = Nothing }
                        , account = ws.account
                            { accountSettings = emptyAccountSettingsState
                            { sessionsFetchSeq        = nextReqSeq ws.account.accountSettings.sessionsFetchSeq
                            , docStorageUsageFetchSeq = nextReqSeq ws.account.accountSettings.docStorageUsageFetchSeq
                            }
                            }
                        }
                    }
                SessionUnauthenticated form _ menuOpen -> ClientState
                    { device  = nextDev
                    , session = SessionUnauthenticated form Nothing menuOpen
                    }
                SessionPublicShare pv prior _ -> ClientState
                    { device  = nextDev
                    , session = SessionPublicShare pv prior Nothing
                    }
                SessionBooting -> s

-- | 現在の認証・公開共有コンテキストで利用可能な統合設定モーダルタブ一覧を返す。
availableSettingsTabs :: ClientState -> [SettingsTab]
availableSettingsTabs st = case st.session of
    SessionPublicShare{} ->
        [ SettingsTabDisplay ]
    SessionWorkspace{} ->
        [ SettingsTabDisplay
        , SettingsTabExtensions
        , SettingsTabShortcuts
        , SettingsTabAccount
        , SettingsTabAbout
        ]
    _ ->
        [ SettingsTabDisplay
        , SettingsTabAbout
        ]

-- | 背景キーボード操作やショートカット実行を抑止すべきモーダルダイアログが開いているかを判定する。
hasBlockingModalOpen :: ClientState -> Bool
hasBlockingModalOpen st = case st.session of
    SessionWorkspace _ ws           -> isJust ws.ui.activeConfirm || maybe False isBlockingActiveModal ws.ui.activeModal
    SessionUnauthenticated _ mTab _ -> isJust mTab
    SessionPublicShare _ _ mTab     -> isJust mTab
    SessionBooting                  -> False

-- | 共有スロット ('activeBatchJob') を使用するバッチ処理（JSON/ZIP エクスポート・バックアップ復元・
-- 複数ファイルインポート・ゴミ箱一括操作）がいずれか進行中かを判定する (M79 RF-CLH-05)。
hasActiveBatchJob :: ClientState -> Bool
hasActiveBatchJob = withWorkspaceOr False $ \ ws ->
    isJust ws.transfer.activeBatchJob
        || ws.transfer.bulkExport.isBulkExporting
        || ws.transfer.backupZip.isZipExporting
        || ws.transfer.backupZip.isRestoring
        || ws.list.isImportingDocument
        || ws.transfer.bulkTrash.isBulkTrashMutating
