{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.State.Helpers
    ( resetWorkspaceForUnauthenticated
    , draftFromDocument
    , editorDraftFromStored
    , toStoredDraft
    , reconcileDocumentWithDraft
    , buildRecoveryRequestFromStoredDraft
    , diffBeforeSaveHasChanges
    , buildDiffBeforeSaveState
    , validateRevisionMetaInputs
    , computeRevisionDraftDiff
    , buildForkDocumentRequest
    , collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , buildMergedPreviewText
    , buildMergePreviewDiff
    , buildMergeSaveAsNewRequest
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForAuthenticated
    , filterDraftsForOwner
    , buildCreateRequestFromFilter
    , parseDisplayNameInput
    , validateLoginForm
    , validateRegisterForm
    , parseFolderInput
    , parseTagsInput
    , formatTagsInput
    , buildFolderSuggestionItems
    , applyFolderSuggestion
    , buildTagSuggestionItems
    , applyTagSuggestion
    , validateEditorDraft
    , mergeDraftAfterSave
    , isDraftDirty
    , applyPendingSaveToDocument
    , documentFromPendingSave
    , insertCachedDocWithLru
    , touchCachedDoc
    , filterOfflineSummariesForState
    , computeOfflineSearchMatchesForState
    , isCurrentDocumentDirty
    , syncDirtyFlagsKeepPending
    , syncAllDirtyFlags
    , syncBodyDirtyFlag
    , syncMetaDirtyFlag
    , clearDirtyFlags
    , shouldGuardUnload
    , computeBrowserTitle
    , findOwnedPendingSave
    , overlayPendingSaveOnDocument
    , pendingSaveToDocument
    , applyPendingSavesToBulkDocs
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
    , buildListQueryFromFilter
    , hasActiveFilters
    , shouldAutoFocusEditorOnOpen
    , lookupClampedCursorPosition
    , buildEditorSyncPayload
    , buildEditorSyncPayloadForOpen
    , buildEditorSyncPayloadWithSelection
    , buildShortcutSyncPayload
    , canCustomizeShortcuts
    , safeIndexList
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , resetQuickSwitcherSearchState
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
    , nextEditorViewModeForToggle
    , listSearchDebounceMs
    , quickSwitcherSearchDebounceMs
    , splitPreviewDebounceMs
    , writingStatsDebounceMs
    , currentDocWritingGoal
    , syncWritingStatsCache
    , invalidateOutlineCache
    , syncPreviewCache
    , syncPreviewSearchStatus
    , stepPreviewSearchMatch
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
    , setDraftTitle
    , setDraftBody
    , setDraftFormat
    , setDraftFolder
    , setDraftTags
    , setFilterStatus
    , setFilterIncludeSubfolders
    , setSearchQueryText
    , setSearchReplaceText
    , toggleSearchCase
    , toggleSearchWholeWord
    , toggleSearchRegexMode
    , setSearchStatus
    , normalizeViewMode
    , resolveDocumentViewMode
    , mergeLoadedDocViewModes
    , clearSelectedDocumentState
    , isStickyRouteError
    , buildDocLinkCandidatesForState
    , resolveWikiLinkTitleInState
    , computeOfflineBacklinksForState
    , sameSelectedDocumentLightweight
    , diffContextCode
    , mkRevDetailDiffKey
    , mkRevCompareDiffKey
    , mkRevDraftDiffKey
    , mkSaveDiffKey
    , mkMergePreviewDiffKey
    , computeUnifiedDiffRendered
    , computeParsedDiffRendered
    , syncExportModalCache
    , resolveExportModalResult
    , syncBackupPlanCache
    , resolveBackupPlanStats
    , syncMergePreviewCache
    , resolveMergePreviewDiff
    , syncPublicShareCache
    , resolvePublicShareRender
    , syncDiffRenderCache
    , resolveDiffRenderedContent
    , syncDocTimestampsCache
    , resolveDocRowTimestamp
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (when)
import           Data.Either                     (fromRight)
import           Data.List                       (sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import           Data.Ord                        (Down(..))
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           TamaTsuzura.Client.BackupZip
    ( BackupDocumentEntry(..)
    , BackupEntryIssue(..)
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ParsedZipArchive(..)
    , ZipImportPlan(..)
    , planBackupRestore
    , planZipImport
    )
import           TamaTsuzura.Client.CodeHighlight
    ( CodeTokenKind
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftSyncState(..)
    , StoredDraft(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( DocLinkCandidate(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , ShortcutSyncPayload(..)
    , computeOutlineSectionCharCounts
    , computeWritingStatsWithOptions
    , defaultReadingSpeedCpm
    , emptyEditorStats
    , emptyWritingStats
    , sanitizeReadingSpeedCpm
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportConversionOptions(..)
    , ExportSiteWarningKind(..)
    , ExportSpec(..)
    , buildConvertedExportSpecWithGfmBreaks
    , collectExportSiteWarnings
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , OrganizeUiMessages(..)
    , ResolvedLocale(..)
    , UiMessages(..)
    , formatValidationError
    )
import           TamaTsuzura.Client.I18n.En      (resolveUiMessages)
import           TamaTsuzura.Client.Ids
    ( NoticeTag
    , ReqSeq
    , nextReqSeq
    , nextSessionSeq
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId
    , MacroStore(..)
    , defaultMacroStore
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock(..)
    , OutlineHeading(..)
    , PreviewSearchResult(..)
    , PreviewSearchSpec(..)
    , activeOutlineHeadingIndex
    , evaluatePreviewSearch
    , extractOutlineHeadings
    , extractOutlineHeadingsFast
    , firstPreviewMatchForLine
    , parseMarkdownLocated
    , parsePlainTextLocated
    , pretokenizeCodeBlocks
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , DocumentCursorPosition(..)
    , ExtQuickBarMode(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter(..)
    , PendingSyncSave(..)
    , clampCursorOffsetToBody
    , computeOfflineBacklinks
    , computeOfflineSearchMatches
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , insertCachedDocumentLru
    , maxInMemoryCachedDocs
    , normalizeScrollTop
    , resetSyncedDisplayToBaseline
    , resolveUiLocale
    , sortDocumentSummaries
    , toCachedDocumentSummary
    )
import           TamaTsuzura.Client.QuickPalette
    ( EffectivePaletteInput(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , mergeQuickDocSummaries
    , rankQuickDocCandidatesWithServerMatches
    , rankQuickHeadingCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.Shortcuts
    ( buildShortcutSyncEntriesWithMacros
    , formatEditorPlaceholderWithCustom
    )
import           TamaTsuzura.Common.Api
    ( CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultDocumentListQuery
    , defaultDocumentSortOrder
    , emptyFolderListResponse
    , mkSearchQuery
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , DisplayName
    , LoginRequest(..)
    , RegisterRequest(..)
    , UserId
    , UserProfile(..)
    , mkDisplayName
    , mkPassword
    , mkUsername
    , validateNewPassword
    , validateRegisterRequest
    , validatedNewPassword
    )
import           TamaTsuzura.Common.Diff
    ( ParsedDiff(..)
    , UnifiedDiff
    , countParsedDiffLines
    , defaultContextLines
    , generateDiffWithContext
    , parseUnifiedDiff
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , resolveConflictBlock
    , resolveMergeOutcome
    )
import           TamaTsuzura.Common.DocLink
    ( BacklinksResponse(..)
    , normalizeDocLinkTitle
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionNote
    , RevisionSummary(..)
    , SnapshotLabel
    , mkOptionalRevisionNote
    , mkOptionalSnapshotLabel
    , mkRevisionNote
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , Tag
    , TagSet
    , emptyDocumentTitle
    , emptyTagSet
    , isSummaryTrashed
    , isTrashed
    , mkDocumentTitle
    , mkFolderPath
    , mkTagSet
    , mkTagSetFromTexts
    , tagSetToList
    , toDocumentSummary
    , validateDocumentBody
    )
import           TamaTsuzura.Common.Quantity      (ConflictIndex, zeroNonNegativeInt)
import           TamaTsuzura.Common.InlineDiff
    ( DiffDisplayMode(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    )
import           TamaTsuzura.Common.Share        (PublicSharedDocument(..))
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.Common.Search       (SearchMatchInfo)
import           TamaTsuzura.Common.Validation
    ( ValidationError
    , maxDocumentTitleLength
    , maxRevisionNoteLength
    , minDiffContextLines
    )
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , isMarkdownOnlyScope
    , profileSupportsSaveHook
    )

import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , StatusNotice(..)
    , AuthFormState(..)
    , AccountSettingsState(..)
    , emptyAccountSettingsState
    , isAccountSettingsBusy
    , SettingsTab(..)
    , InspectorTab(..)
    , VersionInfoModalState(..)
    , emptyVersionInfoModalState
    , AuthState(..)
    , currentAuthSession
    , currentUserId
    , MobilePane(..)
    , EditorViewMode(..)
    , FilterState(..)
    , defaultFilterState
    , filterStateToTagFilter
    , filterStateToOfflineFilter
    , selectedFolderPath
    , filterStateToFolderFilter
    , EditorDraft(..)
    , emptyEditorDraft
    , DraftReconcileResult(..)
    , SearchPanelState(..)
    , emptySearchPanelState
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , defaultRevBodyDisplayLimit
    , MergePreviewBaseline(..)
    , MergeViewTab(..)
    , MergeSession(..)
    , resolveMergeMetadata
    , resetRevisionHistory
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , initialDiffBeforeSaveState
    , closeDiffBeforeSaveState
    , defaultDiffLineLimit
    , ConflictMergeState(..)
    , ExtensionCatalogEntry(..)
    , emptyShortcutEditorState
    , MacroUiState(..)
    , emptyMacroUiState
    , BackupZipModalState(..)
    , resetBackupZipModalState
    , resetMultiImportState
    , BulkOrganizeState(..)
    , emptyBulkOrganizeState
    , TemplateModalState(..)
    , resetTemplateModalState
    , resetBacklinksState
    , DocumentShareModalState(..)
    , PublicShareViewState(..)
    , resetDocumentShareModalState
    , FolderSuggestionItem(..)
    , TagSuggestionItem(..)
    , ClientState(..)
    , PreviewCacheState(..)
    , resetPreviewCacheState
    , OutlineState(..)
    , emptyOutlineState
    , BulkExportState(..)
    , resetBulkExportState
    , BulkTrashState(..)
    , resetBulkTrashState
    , DraftCenterState(..)
    , resetDraftCenterState
    , WritingStatsState(..)
    , resetWritingStatsState
    , resetPrefsSyncState
    , RoutingState(..)
    , resetRoutingTransientState
    , SwrStatus(..)
    , WorkspaceLoadState(..)
    , resetWorkspaceLoadForSession
    , emptySavedSearchState
    , QuickPaletteState(..)
    , resetQuickPaletteState
    , ExtensionRuntimeState(..)
    , resetExtensionRuntimeState
    , formatLocalTimestamp
    , ExportModalCache(..)
    , BackupPlanSourceKey(..)
    , BackupPlanCache(..)
    , MergePreviewCache(..)
    , PublicShareRenderCache(..)
    , DiffRenderSlot(..)
    , DiffRenderKey(..)
    , DiffRenderedContent(..)
    , DiffRenderCache(..)
    , DocTimestampsCache(..)
    , ViewCacheState(..)
    , resetViewCacheState
    )

-- | サーバから取得した 'Document' から編集ドラフトを初期化する。
draftFromDocument :: Document -> EditorDraft
draftFromDocument doc = EditorDraft
    { titleInput  = toText doc.title
    , body        = doc.body
    , format      = doc.format
    , folderInput = maybe "" toText doc.folder
    , tagsInput   = formatTagsInput doc.tags
    }

-- | IndexedDB に退避された 'StoredDraft' をエディタ上の 'EditorDraft' へ復元変換する。
editorDraftFromStored :: StoredDraft -> EditorDraft
editorDraftFromStored sd = EditorDraft
    { titleInput  = sd.titleInput
    , body        = sd.body
    , format      = sd.format
    , folderInput = sd.folderInput
    , tagsInput   = sd.tagsInput
    }

-- | 現在の認証済みユーザー ID・保存済み 'Document'・編集中 'EditorDraft' から
-- IndexedDB 退避用 'StoredDraft' を構築する。
-- 所有者 ID を常に記録することで、同一ブラウザで別ユーザーへ切り替えた際のドラフト誤露出を防ぐ。
toStoredDraft :: UserId -> Document -> EditorDraft -> UTCTime -> StoredDraft
toStoredDraft ownerUid doc currentDraft now = StoredDraft
    { docId         = doc.id
    , ownerId       = Just ownerUid
    , titleInput    = currentDraft.titleInput
    , body          = currentDraft.body
    , format        = currentDraft.format
    , folderInput   = currentDraft.folderInput
    , tagsInput     = currentDraft.tagsInput
    , baseUpdatedAt = doc.updatedAt
    , savedAt       = now
    }

-- | サーバ文書とローカルドラフトを照合し、自動復元・自動掃除・警告提示のいずれを取るか判定する。
reconcileDocumentWithDraft :: Document -> Maybe StoredDraft -> DraftReconcileResult
reconcileDocumentWithDraft _ Nothing = NoLocalDraft
reconcileDocumentWithDraft doc (Just sd)
    | isTrashed doc = PromptStaleLocalDraft sd
    | not (isDraftDirty doc (editorDraftFromStored sd)) = RedundantLocalDraft
    | sd.baseUpdatedAt == doc.updatedAt = RestoreLocalDraft sd
    | otherwise = PromptStaleLocalDraft sd

-- | サーバ上で削除済み (404) となった孤立ドラフトから新規作成リクエストを安全に構築する。
-- タイトル・フォルダ・タグに編集途中の不正値が含まれていた場合でも本文救出を優先して既定値へフォールバックする。
buildRecoveryRequestFromStoredDraft :: StoredDraft -> Either ValidationError CreateDocumentRequest
buildRecoveryRequestFromStoredDraft sd = do
    validBody <- validateDocumentBody sd.body
    let validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle sd.titleInput)

        validFolder :: Maybe FolderPath
        validFolder = fromRight Nothing (parseFolderInput sd.folderInput)

        validTags :: TagSet
        validTags = fromRight emptyTagSet (parseTagsInput sd.tagsInput)
    Right CreateDocumentRequest
        { title    = validTitle
        , body     = validBody
        , format        = sd.format
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = False
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- | 保存前差分確認モーダルに本文またはメタデータの変更が含まれるか判定する。
diffBeforeSaveHasChanges :: DiffBeforeSaveState -> Bool
diffBeforeSaveHasChanges ds =
    not (null ds.saveDiffParsed.hunks)
        || isJust ds.saveDiffTitleChange
        || isJust ds.saveDiffFmtChange
        || isJust ds.saveDiffFolderChange
        || isJust ds.saveDiffTagsChange

-- | 直近保存済み 'Document' と現在の 'EditorDraft' から保存前差分モーダル状態を純粋に構築する。
buildDiffBeforeSaveState :: DiffBeforeSaveContext -> Document -> EditorDraft -> DiffBeforeSaveState
buildDiffBeforeSaveState ctxOpt doc currentDraft =
    let (parsed, addCnt, remCnt) = computeRevisionDraftDiff ctxOpt doc.body currentDraft

        mTitleChange :: Maybe (Text, Text)
        mTitleChange =
            if mkDocumentTitle currentDraft.titleInput /= Right doc.title
                then Just (toText doc.title, either (const currentDraft.titleInput) toText (mkDocumentTitle currentDraft.titleInput))
                else Nothing

        mFmtChange :: Maybe (DocumentFormat, DocumentFormat)
        mFmtChange =
            if currentDraft.format /= doc.format
                then Just (doc.format, currentDraft.format)
                else Nothing

        mFolderChange :: Maybe (Maybe FolderPath, Text)
        mFolderChange =
            if parseFolderInput currentDraft.folderInput /= Right doc.folder
                then Just (doc.folder, either (const currentDraft.folderInput) (maybe "" toText) (parseFolderInput currentDraft.folderInput))
                else Nothing

        mTagsChange :: Maybe (TagSet, Text)
        mTagsChange =
            if parseTagsInput currentDraft.tagsInput /= Right doc.tags
                then Just (doc.tags, either (const currentDraft.tagsInput) formatTagsInput (parseTagsInput currentDraft.tagsInput))
                else Nothing

        contentChanged :: Bool
        contentChanged = not (null parsed.hunks) || isJust mTitleChange || isJust mFmtChange

        mValErr :: Maybe ValidationError
        mValErr = either Just (const Nothing) (validateEditorDraft currentDraft)
    in  DiffBeforeSaveState
            { diffModalOpen          = True
            , saveDiffContext        = ctxOpt
            , saveDiffLineLimit      = defaultDiffLineLimit
            , saveDiffParsed         = parsed
            , saveDiffAddedCount     = addCnt
            , saveDiffRemovedCount   = remCnt
            , saveDiffTitleChange    = mTitleChange
            , saveDiffFmtChange      = mFmtChange
            , saveDiffFolderChange   = mFolderChange
            , saveDiffTagsChange     = mTagsChange
            , saveDiffValidation     = mValErr
            , saveDiffNoteInput      = ""
            , saveDiffLabelInput     = ""
            , saveDiffContentChanged = contentChanged
            }

-- | フォーム入力から任意のリビジョンメモ・名前付きスナップショットラベルを検証する (M68 Phase 1)。
validateRevisionMetaInputs ::
       Text
    -> Text
    -> Either ValidationError (Maybe RevisionNote, Maybe SnapshotLabel)
validateRevisionMetaInputs rawNote rawLabel = do
    mNote  <- mkOptionalRevisionNote rawNote
    mLabel <- mkOptionalSnapshotLabel rawLabel
    Right (mNote, mLabel)

-- | 基準本文 (保存版または過去リビジョン) と現在の編集ドラフト本文の構造化差分および追加・削除行数を算出する (M68 Phase 1)。
computeRevisionDraftDiff ::
       DiffBeforeSaveContext
    -> DocumentBody
    -> EditorDraft
    -> (ParsedDiff, Int, Int)
computeRevisionDraftDiff ctxOpt baseBody currentDraft =
    let ctxInt :: Int
        ctxInt = case ctxOpt of
            SaveDiffContextLines n -> max minDiffContextLines n
            SaveDiffContextFull    -> maxBound

        parsed :: ParsedDiff
        parsed = generateDiffWithContext ctxInt (toText baseBody) (toText currentDraft.body)

        (addCnt, remCnt) = countParsedDiffLines parsed
    in  (parsed, addCnt, remCnt)

-- | 選択中の過去リビジョン詳細から別文書複製（フォーク）用の 'CreateDocumentRequest' を構築する (M68 Phase 1)。
-- タイトルは上限 ('maxDocumentTitleLength') 内で安全に切り詰めてリビジョン接尾辞を付与し、
-- 現行文書のフォルダ・タグおよび過去リビジョン時点の形式・本文を引き継ぐ。
buildForkDocumentRequest ::
       Text
       -- ^ 元タイトルが空の場合に用いる既定ラベル
    -> Text
       -- ^ 接尾辞の前半 (例: @" (r"@)
    -> Text
       -- ^ 接尾辞の後半 (例: @" から複製)"@)
    -> Text
       -- ^ 初版へ付与する既定メモの後半 (例: @" から複製"@)
    -> Document
       -- ^ 親文書 (フォルダ・タグの引き継ぎ元)
    -> RevisionDetail
       -- ^ フォーク対象の過去リビジョン詳細
    -> Either ValidationError CreateDocumentRequest
buildForkDocumentRequest untitledLabel suffixPrefix suffixSuffix noteSuffix doc detail = do
    validBody <- validateDocumentBody detail.body
    let revText :: Text
        revText = toText detail.revision

        suffix :: Text
        suffix = suffixPrefix <> revText <> suffixSuffix

        rawBase :: Text
        rawBase = Txt.strip (toText detail.title)

        baseTitle :: Text
        baseTitle = if Txt.null rawBase then untitledLabel else rawBase

        maxBaseLen :: Int
        maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length suffix)

        candidateTitle :: Text
        candidateTitle = Txt.take maxDocumentTitleLength (Txt.take maxBaseLen baseTitle <> suffix)

        validTitle :: DocumentTitle
        validTitle = fromRight emptyDocumentTitle (mkDocumentTitle candidateTitle)

        mForkNote :: Maybe RevisionNote
        mForkNote = either (const Nothing) Just (mkRevisionNote ("r" <> revText <> noteSuffix))
    Right CreateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = detail.format
        , folder        = doc.folder
        , tags          = doc.tags
        , isPinned      = False
        , revisionNote  = mForkNote
        , snapshotLabel = Nothing
        }

-- | ワークスペース上の全ユーザーデータを破棄し、未認証状態へ戻すための純粋リセット関数。
-- 接続状態および拡張メタデータは保持しつつ、文書一覧・選択文書・編集ドラフト・フィルタ・
-- 進行中リクエストフラグをすべて初期化し、@listRequestSeq@ と @authSessionSeq@ を進めて
-- 旧セッションの遅延応答による状態汚染を構造的に遮断する。
resetWorkspaceForUnauthenticated ::
       AuthFormState
    -> Maybe Text
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForUnauthenticated nextForm mErr mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthUnauthenticated nextForm
    , authSessionSeq               = nextSessionSeq state.authSessionSeq
    , displaySettings              =
        if isJust (currentUserId state)
            then resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            else state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , mobilePane                   = if isJust state.routing.pendingDeepLinkDocId then PaneEditor else PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableTagCounts           = Map.empty
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , bulkOrganize                 = emptyBulkOrganizeState
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = nextReqSeq state.listRequestSeq
    , listSearchDebounceSeq        = nextReqSeq state.listSearchDebounceSeq
    , savedSearch                  = emptySavedSearchState
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , bulkExport                   = resetBulkExportState state.bulkExport
    , bulkTrash                    = resetBulkTrashState state.bulkTrash
    , activeBatchJob               = Nothing
    , accountSettings              = emptyAccountSettingsState
    , shareModal                   = resetDocumentShareModalState state.shareModal
    , trashRetentionDays           = Nothing
    , trashNowUtc                  = Nothing
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = nextReqSeq state.selectedRefreshSeq
    , autoOpeningDraftId           = Nothing
    , routing                      = resetRoutingTransientState state.routing
    , workspaceLoad                = resetWorkspaceLoadForSession state.workspaceLoad
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , savingRevisionNote           = Nothing
    , savingSnapshotLabel          = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewCache                 = resetPreviewCacheState state.previewCache
    , outline                      = emptyOutlineState
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncRetryAttempt             = 0
    , syncRetrySeq                 = nextReqSeq state.syncRetrySeq
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = False
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , docViewModesLoading          = False
    , docViewModes                 = Map.empty
    , viewModeTouchedDocIds        = Set.empty
    , splitFallbackSuppressed      = False
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = nextReqSeq state.mergeRequestSeq
    , draftCenter                  = resetDraftCenterState state.draftCenter
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingStats                 = resetWritingStatsState state.writingStats
    , canUndo                      = False
    , canRedo                      = False
    , inspectorTab                 = Nothing
    , lastInspectorTab             = InspectorOutline
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extRuntime                   = resetExtensionRuntimeState state.extRuntime
    , settingsModalTab             = Nothing
    , headerMenuOpen               = False
    , listBottomMenuOpen           = False
    , toolbarMenuOpen              = False
    , openDocRowMenuId             = Nothing
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , prefsSync                    = resetPrefsSyncState state.prefsSync
    , quickPalette                 = resetQuickPaletteState state.quickPalette
    , exportModalOpen              = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = mErr <|> state.routing.pendingRouteError
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = nextReqSeq state.versionInfo.fetchSeq }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , importParseFrontmatter       = False
    , multiImport                  = resetMultiImportState state.multiImport
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    , templates                    = []
    , templateModal                = resetTemplateModalState state.templateModal
    , backlinksState               = resetBacklinksState state.backlinksState
    , viewCache                    = resetViewCacheState state.viewCache
    }

-- | 任意の表示名入力欄の生文字列を検証する。空白のみの入力は未設定 ('Nothing') とみなす。
parseDisplayNameInput :: Text -> Either ValidationError (Maybe DisplayName)
parseDisplayNameInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkDisplayName trimmed

-- | ログインフォームの入力値を検証して 'LoginRequest' を構築する。
validateLoginForm :: UiMessages -> AuthFormState -> Either Text LoginRequest
validateLoginForm msgs form = do
    validUser <- mapValErr (mkUsername form.usernameInput)
    validPass <- mapValErr (mkPassword form.passwordInput)
    Right LoginRequest
        { username = validUser
        , password = validPass
        }
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | 新規ユーザー登録フォームの入力値を検証して 'RegisterRequest' を構築する。
-- パスワード確認欄の一致確認と 'validateRegisterRequest' の最小文字数検証を送信前に完了させる。
validateRegisterForm :: UiMessages -> AuthFormState -> Either Text RegisterRequest
validateRegisterForm msgs form = do
    validUser    <- mapValErr (mkUsername form.usernameInput)
    validDisplay <- mapValErr (parseDisplayNameInput form.displayNameInput)
    rawPass      <- mapValErr (mkPassword form.passwordInput)
    validPass    <- mapValErr (validateNewPassword rawPass)
    when (form.passwordInput /= form.passwordConfirmInput) $
        Left (msgs.errValidationPrefix <> " (" <> msgs.valPasswordMismatch <> ")")
    let req :: RegisterRequest
        req = RegisterRequest
            { username    = validUser
            , displayName = validDisplay
            , password    = validatedNewPassword validPass
            }
    _ <- mapValErr (validateRegisterRequest req)
    Right req
  where
    mapValErr :: Either ValidationError a -> Either Text a
    mapValErr = either (Left . formatValidationError msgs) Right

-- | フォルダ入力欄の生文字列を検証する。空白のみの入力はルート ('Nothing') とみなす。
parseFolderInput :: Text -> Either ValidationError (Maybe FolderPath)
parseFolderInput raw =
    let trimmed :: Text
        trimmed = Txt.strip raw
    in  if Txt.null trimmed
            then Right Nothing
            else Just <$> mkFolderPath trimmed

-- | タグ入力欄の区切り文字 (半角カンマ・全角読点・全角カンマ) を判定する。
isTagInputDelimiter :: Char -> Bool
isTagInputDelimiter ch = ch == ',' || ch == '、' || ch == '，'

-- | カンマ区切り (全角読点・全角カンマ含む) のタグ入力文字列を検証して 'TagSet' へ変換する。
-- 空入力および区切り文字のみによる空要素は除去する。
parseTagsInput :: Text -> Either ValidationError TagSet
parseTagsInput raw =
    let parts :: [Text]
        parts = filter (not . Txt.null) (map Txt.strip (Txt.split isTagInputDelimiter raw))
    in  if null parts
            then Right emptyTagSet
            else mkTagSetFromTexts parts

-- | 'TagSet' を編集フォーム用のカンマ区切りテキストへ整形する。
formatTagsInput :: TagSet -> Text
formatTagsInput tags = Txt.intercalate ", " (map toText (tagSetToList tags))

-- | 整理パネルのフォルダ候補リストを生成する。
-- 入力が空、または正規化後に既存フォルダと完全一致している場合は全既存フォルダを表示して
-- 現在選択中をハイライトする（他フォルダへの切替や再タップ解除を容易にするため）。
-- 途中入力中（既存フォルダと不一致の非空文字列）の場合は大文字・小文字を区別しない部分一致で絞り込む。
buildFolderSuggestionItems :: Text -> [FolderPath] -> [FolderSuggestionItem]
buildFolderSuggestionItems rawInput folders =
    let trimmed :: Text
        trimmed = Txt.strip rawInput

        mCurrent :: Maybe FolderPath
        mCurrent = case parseFolderInput rawInput of
            Right (Just fp) -> Just fp
            _               -> Nothing

        isExactExisting :: Bool
        isExactExisting = case mCurrent of
            Just fp -> fp `elem` folders
            Nothing -> False

        queryFold :: Text
        queryFold = Txt.toCaseFold trimmed
    in  if Txt.null trimmed || isExactExisting
            then map (\ fp -> FolderSuggestionItem { folder = fp, isActive = mCurrent == Just fp }) folders
            else
                [ FolderSuggestionItem { folder = fp, isActive = False }
                | fp <- folders
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText fp)
                ]

-- | フォルダ候補タップ後の入力文字列を計算する。
-- 現在すでに同じフォルダが設定されていれば解除（空欄＝ルート）し、それ以外は選択フォルダパスを設定する。
applyFolderSuggestion :: Text -> FolderPath -> Text
applyFolderSuggestion rawInput target =
    case parseFolderInput rawInput of
        Right (Just current) | current == target -> ""
        _                                        -> toText target

-- | カンマ区切りタグ入力文字列を「確定済み非空パート列」と「末尾のトリム済みトークン」へ分解する。
splitTagsInputParts :: Text -> ([Text], Text)
splitTagsInputParts rawInput =
    let rawParts :: [Text]
        rawParts = map Txt.strip (Txt.split isTagInputDelimiter rawInput)
    in  case reverse rawParts of
            []              -> ([], "")
            trailing : rest -> (reverse (filter (not . Txt.null) rest), trailing)

-- | 順序を保ったままテキスト列から重複を除去する。
dedupTextsPreserveOrder :: [Text] -> [Text]
dedupTextsPreserveOrder = go Set.empty
  where
    go :: Set Text -> [Text] -> [Text]
    go _    []       = []
    go seen (x : xs)
        | Set.member x seen = go seen xs
        | otherwise         = x : go (Set.insert x seen) xs

-- | 整理パネルのタグ候補リストを生成する。
-- 末尾トークンが空、または既存タグと完全一致している場合は全既存タグを表示し、
-- 設定済みタグをアクティブとして返す（複数タグの連続ワンタップ追加・解除を可能にするため）。
-- 末尾トークンが既存タグと不一致の非空文字列（入力途中）の場合は、未選択既存タグを部分一致で絞り込む。
buildTagSuggestionItems :: Text -> [Tag] -> [TagSuggestionItem]
buildTagSuggestionItems rawInput tags =
    let availableSet :: Set Text
        availableSet = Set.fromList (map toText tags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        selectedSet :: Set Text
        selectedSet =
            if isTrailingFiltering || Txt.null trailingToken
                then Set.fromList precedingParts
                else Set.fromList (trailingToken : precedingParts)

        queryFold :: Text
        queryFold = Txt.toCaseFold trailingToken
    in  if not isTrailingFiltering
            then map (\ tg -> TagSuggestionItem { tag = tg, isActive = Set.member (toText tg) selectedSet }) tags
            else
                [ TagSuggestionItem { tag = tg, isActive = False }
                | tg <- tags
                , not (Set.member (toText tg) selectedSet)
                , queryFold `Txt.isInfixOf` Txt.toCaseFold (toText tg)
                ]

-- | タグ候補タップ後の入力文字列を計算する。
-- 既に入力済みのタグなら除去（トグル解除）し、末尾トークンが未確定の絞り込み入力中なら
-- その末尾トークンを候補タグで置換、それ以外は末尾へ重複なく追加する。
applyTagSuggestion :: [Tag] -> Text -> Tag -> Text
applyTagSuggestion knownTags rawInput targetTag =
    let target :: Text
        target = toText targetTag

        availableSet :: Set Text
        availableSet = Set.fromList (map toText knownTags)

        (precedingParts, trailingToken) = splitTagsInputParts rawInput

        isTrailingFiltering :: Bool
        isTrailingFiltering = not (Txt.null trailingToken) && not (Set.member trailingToken availableSet)

        allEnteredParts :: [Text]
        allEnteredParts =
            if Txt.null trailingToken
                then precedingParts
                else precedingParts <> [trailingToken]

        nextParts :: [Text]
        nextParts
            | not isTrailingFiltering && target `elem` allEnteredParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering && target `elem` precedingParts =
                filter (/= target) allEnteredParts
            | isTrailingFiltering =
                dedupTextsPreserveOrder (precedingParts <> [target])
            | otherwise =
                dedupTextsPreserveOrder (allEnteredParts <> [target])
    in  Txt.intercalate ", " nextParts

-- | 現在の 'EditorDraft' を厳格検証し、@PUT /api/documents/{id}@ 用 'UpdateDocumentRequest' を生成する。
validateEditorDraft :: EditorDraft -> Either ValidationError UpdateDocumentRequest
validateEditorDraft currentDraft = do
    validTitle  <- mkDocumentTitle currentDraft.titleInput
    validBody   <- validateDocumentBody currentDraft.body
    validFolder <- parseFolderInput currentDraft.folderInput
    validTags   <- parseTagsInput currentDraft.tagsInput
    Right UpdateDocumentRequest
        { title         = validTitle
        , body          = validBody
        , format        = currentDraft.format
        , folder        = validFolder
        , tags          = validTags
        , isPinned      = Nothing
        , baseRevision  = Nothing
        , baseUpdatedAt = Nothing
        , revisionNote  = Nothing
        , snapshotLabel = Nothing
        }

-- | 保存送信時点のドラフト (@sentDraft@)、サーバ正規化済みドラフト (@savedDraft@)、
-- および応答到着時点の現在ドラフト (@currentDraft@) をフィールド単位で合成する。
-- 保存通信中にユーザーが追記したフィールドは保持し、未変更フィールドのみサーバ正規化値へ揃えることで
-- Model と CodeMirror 6 の乖離や追加入力の無言消失を防ぐ。
mergeDraftAfterSave :: EditorDraft -> EditorDraft -> EditorDraft -> EditorDraft
mergeDraftAfterSave sentDraft savedDraft currentDraft = EditorDraft
    { titleInput  =
        if currentDraft.titleInput == sentDraft.titleInput
            then savedDraft.titleInput
            else currentDraft.titleInput
    , body        =
        if currentDraft.body == sentDraft.body
            then savedDraft.body
            else currentDraft.body
    , format      =
        if currentDraft.format == sentDraft.format
            then savedDraft.format
            else currentDraft.format
    , folderInput =
        if currentDraft.folderInput == sentDraft.folderInput
            then savedDraft.folderInput
            else currentDraft.folderInput
    , tagsInput   =
        if currentDraft.tagsInput == sentDraft.tagsInput
            then savedDraft.tagsInput
            else currentDraft.tagsInput
    }

-- | 保存済み 'Document' の本文と現在の 'EditorDraft' 本文に差分があるか判定する。
isDraftBodyDirty :: Document -> EditorDraft -> Bool
isDraftBodyDirty doc currentDraft =
    not (isTrashed doc) && currentDraft.body /= doc.body

-- | 保存済み 'Document' のメタデータと現在の 'EditorDraft' メタデータに差分があるか判定する。
-- 本文比較を行わないため、数 MB の文書編集中にタイトル・フォルダ・タグを入力しても O(1) で判定できる。
isDraftMetaDirty :: Document -> EditorDraft -> Bool
isDraftMetaDirty doc currentDraft
    | isTrashed doc = False
    | otherwise =
        currentDraft.format /= doc.format
            || mkDocumentTitle currentDraft.titleInput /= Right doc.title
            || parseFolderInput currentDraft.folderInput /= Right doc.folder
            || parseTagsInput currentDraft.tagsInput /= Right doc.tags

-- | 保存済み 'Document' と現在の 'EditorDraft' を比較し、未保存変更があるか判定する。
-- ゴミ箱内の文書は読み取り専用のため常に 'False' を返す。
-- タイトル・フォルダ・タグに未検証/不正な入力がある場合も変更あり ('True') とみなす。
isDraftDirty :: Document -> EditorDraft -> Bool
isDraftDirty doc currentDraft
    | isTrashed doc = False
    | otherwise     = isDraftBodyDirty doc currentDraft || isDraftMetaDirty doc currentDraft

-- | サーバまたはキャッシュの 'Document' へ未同期保存キュー ('PendingSyncSave') の最新内容を上書き適用する。
-- 未同期のオフライン保存がある文書をオンラインで開いた際、サーバ旧版でローカル変更が巻き戻るのを防ぐ。
applyPendingSaveToDocument :: PendingSyncSave -> Document -> Document
applyPendingSaveToDocument ps doc =
    let nextLifecycle :: DocumentLifecycle
        nextLifecycle = case doc.lifecycle of
            DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
            DocTrashed ts       -> DocTrashed ts
    in  Document
            { summary = DocumentSummary
                { id        = doc.id
                , title     = ps.title
                , format    = ps.format
                , folder    = ps.folder
                , tags      = ps.tags
                , lifecycle = nextLifecycle
                , revision  = doc.revision
                , createdAt = doc.createdAt
                , updatedAt = doc.updatedAt
                }
            , body = ps.body
            }

-- | キャッシュから LRU 退避された場合でも未同期保存キュー ('PendingSyncSave') 単体から閲覧・編集用の 'Document' を復元する。
documentFromPendingSave :: PendingSyncSave -> Document
documentFromPendingSave ps = Document
    { summary = DocumentSummary
        { id        = ps.docId
        , title     = ps.title
        , format    = ps.format
        , folder    = ps.folder
        , tags      = ps.tags
        , lifecycle = DocActive (fromMaybe False ps.isPinned)
        , revision  = ps.baseRevision
        , createdAt = ps.queuedAt
        , updatedAt = ps.queuedAt
        }
    , body = ps.body
    }

-- | メモリ上のキャッシュマップへ LRU 上限付きで文書を追加し、軽量メタデータマップおよびアクセス順位も同時更新する。
insertCachedDocWithLru :: CachedDocument -> ClientState -> ClientState
insertCachedDocWithLru cd state =
    let baseProtected :: Set DocumentId
        baseProtected = maybe
            (Map.keysSet state.pendingSaves)
            (\ sel -> Set.insert sel.id (Map.keysSet state.pendingSaves))
            state.selectedDocument

        protected :: Set DocumentId
        protected = maybe
            baseProtected
            (\ (savingId, _) -> Set.insert savingId baseProtected)
            state.savingDocument

        nextTick :: Int
        nextTick = state.cacheAccessSeq + 1

        (nextCached, nextOrder) =
            insertCachedDocumentLru maxInMemoryCachedDocs protected state.cacheAccessOrder nextTick cd state.cachedDocuments
    in  state
            { cachedDocuments    = nextCached
            , cachedDocSummaries = Map.insert cd.document.id (toCachedDocumentSummary cd) state.cachedDocSummaries
            , cacheAccessSeq     = nextTick
            , cacheAccessOrder   = nextOrder
            }

-- | メモリ上本文キャッシュにヒットした文書の LRU アクセス順位を最新へ更新する。
touchCachedDoc :: DocumentId -> ClientState -> ClientState
touchCachedDoc docId state =
    let nextTick :: Int
        nextTick = state.cacheAccessSeq + 1
    in  state
            { cacheAccessSeq   = nextTick
            , cacheAccessOrder = Map.insert docId nextTick state.cacheAccessOrder
            }

-- | 軽量メタデータキャッシュとメモリ上本文キャッシュを統合し、現在のフィルタ・ソート順でオフライン一覧を構築する。
-- 本文がメモリ上に存在する文書については本文検索も行い、それ以外はメタデータ (タイトル等) 検索で補完する。
filterOfflineSummariesForState :: UserId -> ClientState -> [DocumentSummary]
filterOfflineSummariesForState uid state =
    let offlineFlt :: OfflineDocumentFilter
        offlineFlt = filterStateToOfflineFilter state.filterState

        bodyMatched :: [DocumentSummary]
        bodyMatched = filterCachedDocumentsByFilter
            uid
            offlineFlt
            (Map.elems state.cachedDocuments)

        summaryOnly :: [CachedDocumentSummary]
        summaryOnly = Map.elems (Map.difference state.cachedDocSummaries state.cachedDocuments)

        metaMatched :: [DocumentSummary]
        metaMatched = filterCachedSummariesByFilter
            uid
            offlineFlt
            summaryOnly

        combined :: Map DocumentId DocumentSummary
        combined = Map.fromList [ (s.id, s) | s <- metaMatched <> bodyMatched ]
    in  sortDocumentSummaries state.filterState.sortOrder (Map.elems combined)

-- | メモリ上キャッシュ済み文書群から現在の検索クエリに対するスニペット・一致件数マップを算出する。
computeOfflineSearchMatchesForState :: UserId -> ClientState -> Map DocumentId SearchMatchInfo
computeOfflineSearchMatchesForState uid state =
    computeOfflineSearchMatches uid (filterStateToOfflineFilter state.filterState) (Map.elems state.cachedDocuments)

-- | 現在選択中の文書に未保存変更があるかどうかを増分管理キャッシュから O(1) で返す。
isCurrentDocumentDirty :: ClientState -> Bool
isCurrentDocumentDirty state =
    state.hasPendingEditorBody || state.draftBodyDirty || state.draftMetaDirty

-- | 本文・メタデータ双方のダーティキャッシュを再計算しつつ、CodeMirror 側の未同期本文フラグは維持する。
-- エディタをリセットしない保存・バックグラウンド同期完了時に、通信中の追加入力による未保存状態を保護する。
syncDirtyFlagsKeepPending :: ClientState -> ClientState
syncDirtyFlagsKeepPending state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty = isDraftBodyDirty doc state.draft
        , draftMetaDirty = isDraftMetaDirty doc state.draft
        }

-- | 本文・メタデータ双方のダーティキャッシュを選択中ドキュメントとドラフトから再計算する。
syncAllDirtyFlags :: ClientState -> ClientState
syncAllDirtyFlags state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty       = isDraftBodyDirty doc state.draft
        , draftMetaDirty       = isDraftMetaDirty doc state.draft
        , hasPendingEditorBody = False
        }

-- | 本文ダーティキャッシュのみを再計算し、メタデータ側の再検証を避ける。
syncBodyDirtyFlag :: ClientState -> ClientState
syncBodyDirtyFlag state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftBodyDirty       = isDraftBodyDirty doc state.draft
        , hasPendingEditorBody = False
        }

-- | メタデータダーティキャッシュのみを再計算し、数 MB 本文の比較を回避する。
syncMetaDirtyFlag :: ClientState -> ClientState
syncMetaDirtyFlag state = case state.selectedDocument of
    Nothing  -> clearDirtyFlags state
    Just doc -> state
        { draftMetaDirty = isDraftMetaDirty doc state.draft
        }

-- | ダーティキャッシュおよび未同期本文フラグをすべてクリアする。
clearDirtyFlags :: ClientState -> ClientState
clearDirtyFlags state = state
    { draftBodyDirty       = False
    , draftMetaDirty       = False
    , hasPendingEditorBody = False
    }

-- | 未保存変更または保存・同期・削除・復元通信中のためブラウザ離脱確認 (@beforeunload@) を
-- 有効にすべき状態か判定する。
shouldGuardUnload :: ClientState -> Bool
shouldGuardUnload state =
    isCurrentDocumentDirty state
        || state.pendingOfflineWrites > 0
        || not (Set.null state.failedOfflineWriteDocIds)
        || isJust state.savingDocument
        || isJust state.syncingDocId
        || isJust state.mutatingDocumentId
        || not (Set.null state.pinningDocIds)
        || isJust state.duplicatingDocId
        || isJust state.restoringRevisionDoc
        || state.bulkTrash.isBulkTrashMutating
        || state.bulkOrganize.isMutating
        || state.isImportingDocument
        || state.backupZip.isRestoring
        || state.templateModal.tplSaving
        || isJust state.templateModal.tplDeletingId
        || case state.conflictMerge of
            Just (MergeReady ms) -> ms.isSavingMerge
            _                    -> False

-- | 現在のクライアント状態からブラウザタブタイトル (@document.title@) に設定すべき文字列を算出する。
-- 未認証・文書未選択・狭幅モバイルの一覧ペイン表示時は既定アプリ名 (@msgs.appTitle@) を返し、
-- 文書表示時は保存済み文書タイトル (空タイトルは @msgs.untitledDocument@) を先頭に配置した
-- @\<title\> - \<appTitle\>@ 形式とする。ゴミ箱外の文書に未保存変更がある場合は先頭に @\"* \"@ を付与する。
-- タイトル入力欄の編集中 (保存前) は入力途中文字列ではなく保存済みタイトル ('Document.title') を維持し、
-- 保存完了等で 'ClientState.selectedDocument' が更新された時点で新しいタイトルを反映する。
computeBrowserTitle :: UiMessages -> ClientState -> Text
computeBrowserTitle msgs state =
    case state.publicShareView of
        Just pv ->
            case pv.pubShareDocument of
                Just pubDoc ->
                    let rawTitle :: Text
                        rawTitle = toText pubDoc.title

                        docLabel :: Text
                        docLabel = if Txt.null rawTitle then msgs.untitledDocument else rawTitle
                    in  docLabel <> " - " <> msgs.appTitle
                Nothing ->
                    msgs.appTitle
        Nothing ->
            case (currentUserId state, state.selectedDocument) of
                (Just _, Just doc)
                    | isEditorPaneVisible state ->
                        let rawTitle :: Text
                            rawTitle = toText doc.title

                            docLabel :: Text
                            docLabel = if Txt.null rawTitle then msgs.untitledDocument else rawTitle

                            dirtyPrefix :: Text
                            dirtyPrefix =
                                if not (isTrashed doc) && isCurrentDocumentDirty state
                                    then "* "
                                    else ""
                        in  dirtyPrefix <> docLabel <> " - " <> msgs.appTitle
                _ ->
                    msgs.appTitle

-- | 現在のレイアウト密度設定とビューポート幅において、狭幅コンパクト表示が有効かを判定する。
-- @styles.css@ の 3 段階ルール（@compact@ は @<= 899px@、@auto@ は @<= 600px@）と同期させる。
isNarrowCompactActive :: ClientState -> Bool
isNarrowCompactActive state = case state.displaySettings.device.layoutDensity of
    DensityStandard -> False
    DensityCompact  -> state.isNarrowViewport || state.isCompactViewport
    DensityAuto     -> state.isCompactViewport

-- | 現在の画面幅およびレイアウト密度で Side-by-Side (並べて比較) 表示が利用可能かを判定する。
-- 狭幅モバイル (@< 900px@) およびコンパクト表示では横溢れを防ぐため @False@ を返す。
canUseSideBySideDiff :: ClientState -> Bool
canUseSideBySideDiff state =
    not state.isNarrowViewport
        && state.displaySettings.device.layoutDensity /= DensityCompact

-- | 現在の画面幅・密度設定と希望モードから実効的な差分表示モードを決定する。
effectiveDiffDisplayMode :: ClientState -> DiffDisplayMode
effectiveDiffDisplayMode state
    | canUseSideBySideDiff state = state.diffViewMode
    | otherwise                  = DiffModeUnified

-- | エディタ下段の拡張クイックバーを現在展開表示すべきかを判定する。
isExtQuickBarExpanded :: ClientState -> Bool
isExtQuickBarExpanded state = case state.displaySettings.device.extQuickBarMode of
    ExtQuickBarExpanded  -> True
    ExtQuickBarCollapsed -> False
    ExtQuickBarAuto      -> not (isNarrowCompactActive state)

-- | 現在の有効化済み拡張とピン留め設定 ('pinnedQuickCommands') から、拡張クイックバーの表示対象コマンド列を順序通りに解決する。
-- 'pinnedQuickCommands' が 'Nothing' の場合は各有効拡張の先頭 1 コマンド（既定挙動）を返す。
effectiveQuickBarCommands :: ClientState -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
effectiveQuickBarCommands state = case state.extRuntime.pinnedQuickCommands of
    Nothing ->
        [ (entry, cmd)
        | entry <- state.extRuntime.extensionCatalog
        , Set.member entry.metadata.extensionId state.extRuntime.enabledExtensions
        , cmd <- take 1 entry.commands
        ]
    Just pins ->
        [ (entry, cmd)
        | (extId, cmdId) <- pins
        , Set.member extId state.extRuntime.enabledExtensions
        , Just (entry, cmd) <- [lookupCatalogCmd extId cmdId]
        ]
  where
    lookupCatalogCmd :: ExtensionId -> CommandId -> Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
    lookupCatalogCmd extId cmdId =
        case filter (\ e -> e.metadata.extensionId == extId) state.extRuntime.extensionCatalog of
            (entry : _) ->
                case filter (\ c -> c.commandId == cmdId) entry.commands of
                    (cmd : _) -> Just (entry, cmd)
                    []        -> Nothing
            [] -> Nothing

-- | カタログ内の保存前自動整形 (Format on Save) 対応コマンド @(ExtensionId, CommandId)@ 集合を返す (M69 Phase 2)。
knownSaveHookCommandKeys :: ClientState -> Set (ExtensionId, CommandId)
knownSaveHookCommandKeys state = Set.fromList
    [ (entry.metadata.extensionId, cmd.commandId)
    | entry <- state.extRuntime.extensionCatalog
    , cmd <- entry.commands
    , profileSupportsSaveHook cmd.executionProfile
    ]

-- | 文書一覧サイドバーの詳細フィルタ（タグ・並び順・フォルダ階層ツリー）を展開表示すべきかを判定する。
-- PC ブラウザ広幅・モバイル狭幅・標準／コンパクトを問わず既定で折りたたみとし、
-- セッション内のトグル操作 ('ToggleListFilters') によって展開／折りたたみを切り替える。
isListFiltersExpanded :: ClientState -> Bool
isListFiltersExpanded state = fromMaybe False state.listFiltersExpandedOverride

-- | 詳細フィルタ領域内に隠れる非既定条件（フォルダ・タグ/タグなし・形式・ピン留め・並び順）の適用件数を数える。
-- 折りたたみ時の可視インジケータ表示に用いる。
activeDetailFilterCount :: FilterState -> Int
activeDetailFilterCount flt =
    folderCount + tagCount + formatCount + pinnedCount + sortCount
  where
    folderCount :: Int
    folderCount = if flt.folderSelection /= FolderSelectAll then 1 else 0

    tagCount :: Int
    tagCount = if flt.untaggedOnly || not (null flt.selectedTags) then 1 else 0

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
    (state.isNarrowViewport || state.isCompactViewport)
        && state.displaySettings.device.mobileToolbarPosition /= ToolbarTop

-- | 文書一覧サイドバーペイン ('viewListPane') の VDOM を構築すべきか判定する (M73 Phase 1)。
-- モバイル狭幅のエディタ表示中・PC 広幅のサイドバー折りたたみ中・Zen モード中・公開共有表示中、
-- およびディープリンク起動直後のビューポート／表示設定確定前は @False@ を返し、
-- @.tt-shell@ 内では空プレースホルダ (@tt-slot-empty@) へ置換して子インデックス不変条件を保つ。
shouldRenderListPane :: ClientState -> Bool
shouldRenderListPane st = case st.authState of
    AuthAuthenticated{} -> canShowListPane
    AuthOfflineCached{} -> canShowListPane
    _                   -> False
  where
    isNarrow :: Bool
    isNarrow = st.isNarrowViewport || st.isCompactViewport

    canShowListPane :: Bool
    canShowListPane
        | st.routing.initialRoutePending      = False
        | isJust st.publicShareView           = False
        | st.zenModeActive                    = False
        | isNarrow                            = st.mobilePane == PaneList
        | st.displaySettings.device.sidebarCollapsed = False
        | (not st.workspaceLoad.viewportNarrowResolved || not st.workspaceLoad.displaySettingsResolved)
            && (isJust st.routing.pendingDeepLinkDocId
                || isJust st.openingDocumentId
                || st.mobilePane == PaneEditor) = False
        | otherwise = True

-- | キャッシュ先行表示 (SWR) 中で、まだ @AuthAuthenticated@ (CSRF トークン) が確定していない状態か判定する (M73 Phase 2)。
-- @True@ の間はセッション・ログアウト等の認証確定前ガードとして機能する。
isSwrAuthUnconfirmed :: ClientState -> Bool
isSwrAuthUnconfirmed st = case st.workspaceLoad.swrStatus of
    SwrActive{} -> isNothing (currentAuthSession st)
    SwrInactive -> False

-- | キャッシュ先行表示 (SWR) の認証確認または昇格後の対象文書再検証が完了待ちか判定する (M73 Phase 2)。
-- @True@ の間はローカル編集・ドラフト自動退避および保存予約 ('swrPendingSave') のみを許可し、
-- CSRF 必須の状態変更操作・再認証・保護データ破棄・未確定文書への PWA 記憶書込を抑止／待機する。
isSwrPending :: ClientState -> Bool
isSwrPending st = case st.workspaceLoad.swrStatus of
    SwrActive{} -> True
    SwrInactive -> st.workspaceLoad.swrRevalidateDocPending

-- | 現在のフィルタ状態から @GET /api/documents@ 用の検証済み 'DocumentListQuery' を構築する。
buildListQueryFromFilter :: FilterState -> Either ValidationError DocumentListQuery
buildListQueryFromFilter flt = do
    mSearch <- mkSearchQuery flt.searchInput
    Right defaultDocumentListQuery
        { status       = flt.status
        , tagFilter    = filterStateToTagFilter flt
        , folderFilter = filterStateToFolderFilter flt
        , formatFilter = flt.selectedFormat
        , pinnedOnly   = flt.onlyPinned
        , search       = mSearch
        , sort         = flt.sortOrder
        }

-- | 検索語・タグ/タグなし・形式・ピン留め・フォルダのいずれかのフィルタが適用されているか判定する。
hasActiveFilters :: FilterState -> Bool
hasActiveFilters flt =
    not (Txt.null (Txt.strip flt.searchInput))
        || flt.untaggedOnly
        || not (null flt.selectedTags)
        || isJust flt.selectedFormat
        || flt.onlyPinned
        || flt.folderSelection /= FolderSelectAll

-- | 文書オープン時に CodeMirror 6 エディタへ自動フォーカスしてよいかを純粋に判定する。
-- PC 広幅・非粗ポインタかつ編集可能な通常執筆状態のみ 'True' とし、
-- モバイル狭幅・タッチ環境（ソフトキーボードの誤展開防止）や、
-- ゴミ箱の読み取り専用文書・プレビューモード・モーダル／補助パネル展開中は 'False' を返す。
shouldAutoFocusEditorOnOpen :: ClientState -> Bool
shouldAutoFocusEditorOnOpen state = case state.selectedDocument of
    Nothing  -> False
    Just doc ->
        not (isTrashed doc)
            && not state.isNarrowViewport
            && not state.hasCoarsePointer
            && state.editorViewMode /= ModePreview
            && not state.revisionHistory.isHistoryOpen
            && not state.searchPanel.isOpen
            && not state.quickPalette.commandPaletteOpen
            && not state.exportModalOpen
            && isNothing state.settingsModalTab
            && not state.backupZip.backupModalOpen
            && not state.diffBeforeSave.diffModalOpen
            && not state.bulkTrash.confirmEmptyTrash
            && isNothing state.bulkTrash.confirmSoftDelete
            && isNothing state.confirmPermanentDelete
            && isNothing state.pendingNavigation
            && isNothing state.conflictMerge

-- | 指定文書の記憶済みカーソル・スクロール位置を現在ユーザー所有分で参照し、
-- 現在の本文長へ安全にクランプした @(cursorOffset, scrollTop)@ を返す。
lookupClampedCursorPosition :: DocumentId -> Text -> ClientState -> Maybe (Int, Int)
lookupClampedCursorPosition docId bodyText state = do
    uid <- currentUserId state
    pos <- Map.lookup docId state.cursorPositions
    if pos.ownerId == uid
        then Just (clampCursorOffsetToBody bodyText pos.cursorOffset, normalizeScrollTop pos.scrollTop)
        else Nothing

-- | 現在のクライアント状態から CodeMirror 6 同期ペイロードを構築する (非オープン更新向け、自動フォーカスなし)。
buildEditorSyncPayload :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayload msgs shouldResetHistory =
    buildEditorSyncPayloadWithSelection msgs shouldResetHistory Nothing

-- | 文書オープン／再オープン向けに、記憶済みカーソル・スクロール位置の復元および
-- 環境別の自動フォーカス判定を組み込んだ CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadForOpen :: UiMessages -> Bool -> ClientState -> Maybe EditorSyncPayload
buildEditorSyncPayloadForOpen msgs shouldResetHistory state = case state.selectedDocument of
    Nothing  -> Nothing
    Just doc ->
        let bodyText :: Text
            bodyText = toText state.draft.body

            mRestored :: Maybe (Int, Int)
            mRestored = lookupClampedCursorPosition doc.id bodyText state
        in  Just EditorSyncPayload
                { docId               = toText doc.id
                , version             = state.editorSyncVersion
                , body                = bodyText
                , format              = state.draft.format
                , readOnly            = isTrashed doc
                , placeholder         = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
                , resetHistory        = shouldResetHistory
                , selection           = Nothing
                , initialCursorOffset = fmap fst mRestored
                , initialScrollTop    = fmap snd mRestored
                , autoFocus           = shouldAutoFocusEditorOnOpen state
                }

-- | 任意の選択範囲指定付きで CodeMirror 6 同期ペイロードを構築する。
buildEditorSyncPayloadWithSelection ::
       UiMessages
    -> Bool
    -> Maybe (Int, Int)
    -> ClientState
    -> Maybe EditorSyncPayload
buildEditorSyncPayloadWithSelection msgs shouldResetHistory mSel state = case state.selectedDocument of
    Nothing  -> Nothing
    Just doc -> Just EditorSyncPayload
        { docId               = toText doc.id
        , version             = state.editorSyncVersion
        , body                = toText state.draft.body
        , format              = state.draft.format
        , readOnly            = isTrashed doc
        , placeholder         = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
        , resetHistory        = shouldResetHistory
        , selection           = mSel
        , initialCursorOffset = Nothing
        , initialScrollTop    = Nothing
        , autoFocus           = False
        }

-- | 現在のプラットフォーム・有効拡張・非空マクロスロット・カスタムショートカットから JS 側ディスパッチ同期ペイロードを構築する。
buildShortcutSyncPayload :: UiMessages -> ClientState -> ShortcutSyncPayload
buildShortcutSyncPayload msgs state =
    let enabledExtCmds :: [(ExtensionId, CommandId, Bool)]
        enabledExtCmds =
            [ (entry.metadata.extensionId, cmd.commandId, isMarkdownOnlyScope cmd.formatScope)
            | entry <- state.extRuntime.extensionCatalog
            , Set.member entry.metadata.extensionId state.extRuntime.enabledExtensions
            , cmd <- entry.commands
            ]

        activeMacroSlots :: [MacroSlotId]
        activeMacroSlots =
            [ slot.slotId
            | slot <- state.macroStore.slots
            , not (null slot.steps)
            ]

        (bs, gks) = buildShortcutSyncEntriesWithMacros state.shortcutPlatform state.customShortcuts enabledExtCmds activeMacroSlots
    in  ShortcutSyncPayload
            { bindings    = bs
            , guardKeys   = gks
            , placeholder = formatEditorPlaceholderWithCustom msgs state.shortcutPlatform state.customShortcuts
            }

-- | モーダル起動時にテキスト入力欄へ自動フォーカスしてよいかを純粋に判定する (M70 Phase 1)。
-- タッチ主体の環境 (@hasCoarsePointer@ かつ外付けキーボード未検出) では、
-- 意図しないソフトキーボードの自動展開を防ぐため 'False' を返す。
shouldAutoFocusModalInput :: ClientState -> Bool
shouldAutoFocusModalInput state =
    not state.hasCoarsePointer || state.hasExternalKeyboard

-- | 現在の 'ClientState'（ユーザー設定 'DisplaySettings.locale' とブラウザ検出ロケール）から
-- 解決済み UI ロケールを算出する (M70 Phase 3)。
resolveStateLocale :: ClientState -> ResolvedLocale
resolveStateLocale state =
    resolveUiLocale state.displaySettings.synced.locale state.browserLocale

-- | 現在の 'ClientState' に対応する解決済み 'UiMessages' メッセージカタログを返す (M70 Phase 3)。
resolveStateMessages :: ClientState -> UiMessages
resolveStateMessages = resolveUiMessages . resolveStateLocale

-- | 現在のビューポート・ポインタ種別・外部キーボード検出状態からショートカットカスタマイズ可否を判定する (M69 Phase 3)。
canCustomizeShortcuts :: ClientState -> Bool
canCustomizeShortcuts state =
    not (state.isNarrowViewport && state.hasCoarsePointer) || state.hasExternalKeyboard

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
buildQuickDocCandidates msgs state =
    let mUid :: Maybe UserId
        mUid = currentUserId state

        ownerCachedSummaries :: [CachedDocumentSummary]
        ownerCachedSummaries =
            [ cd
            | cd <- Map.elems state.cachedDocSummaries
            , mUid == Just cd.ownerId
            ]

        cachedDocIdSet :: Set DocumentId
        cachedDocIdSet = Set.fromList (map (\ cd -> cd.summary.id) ownerCachedSummaries)

        effectiveQuery :: Text
        effectiveQuery = case resolveEffectivePaletteInput state.quickPalette.paletteMode state.quickPalette.commandPaletteQuery of
            PaletteInputDocs q -> q
            _                  -> state.quickPalette.commandPaletteQuery

        isOnlineAuthed :: Bool
        isOnlineAuthed =
            state.networkStatus /= NetworkOffline
                && isJust (currentAuthSession state)

        liveQuickSwitcherDocs :: [DocumentSummary]
        liveQuickSwitcherDocs =
            if isOnlineAuthed
                then state.quickPalette.quickSwitcherDocs
                else []

        mergedActiveDocs :: [DocumentSummary]
        mergedActiveDocs =
            mergeQuickDocSummaries
                (liveQuickSwitcherDocs <> state.documentSummaries)
                (map (.summary) ownerCachedSummaries)
                (toDocumentSummary <$> state.selectedDocument)

        serverMatchedIds :: Set DocumentId
        serverMatchedIds
            | isOnlineAuthed
                && not (Txt.null (Txt.strip effectiveQuery))
                && Txt.strip state.quickPalette.quickSwitcherSearchQuery == Txt.strip effectiveQuery =
                Set.fromList (map (.id) liveQuickSwitcherDocs)
            | otherwise = Set.empty

        mCurrentId :: Maybe DocumentId
        mCurrentId = fmap (.id) state.selectedDocument
    in  rankQuickDocCandidatesWithServerMatches
            effectiveQuery
            msgs.untitledDocument
            state.quickPalette.recentDocIds
            mCurrentId
            cachedDocIdSet
            serverMatchedIds
            mergedActiveDocs

-- | パレット @\@@ 見出しジャンプモードの候補一覧を構築する。
-- Markdown 文書が開かれていない場合は空リストを返す。
buildQuickHeadingCandidates :: ClientState -> Text -> [QuickHeadingCandidate]
buildQuickHeadingCandidates state rawHeadingQuery
    | isNothing state.selectedDocument || state.draft.format /= FormatMarkdown = []
    | otherwise =
        let rawBody :: Text
            rawBody = toText state.draft.body

            headings :: [OutlineHeading]
            headings
                | state.outline.hasCachedOutline && state.outline.cachedOutlineSource == rawBody = state.outline.cachedOutlineHeadings
                | otherwise                                                      = extractOutlineHeadingsFast rawBody

            activeIdx :: Maybe Int
            activeIdx = activeOutlineHeadingIndex state.editorStats.cursorLine headings
        in  rankQuickHeadingCandidates rawHeadingQuery activeIdx headings

-- | クイックスイッチャーの一時検索結果キャッシュおよび進行中リクエスト・デバウンス世代を破棄する。
resetQuickSwitcherSearchState :: ClientState -> ClientState
resetQuickSwitcherSearchState s = s
    { quickPalette = s.quickPalette
        { quickSwitcherDocs        = []
        , quickSwitcherSearchQuery = ""
        , quickSwitcherLoading     = False
        , quickSwitcherReqSeq      = nextReqSeq s.quickPalette.quickSwitcherReqSeq
        , quickSwitcherDebSeq      = nextReqSeq s.quickPalette.quickSwitcherDebSeq
        }
    }

-- | 表示中のエラーメッセージをクリアする。
dismissError :: ClientState -> ClientState
dismissError state = state { lastError = Nothing, routing = state.routing { pendingRouteError = Nothing } }

-- | 表示中の通知トーストをクリアする。
dismissNotice :: ClientState -> ClientState
dismissNotice state = state { statusNotice = Nothing }

-- | 指定した持続方式で通知トーストを発行し、単調増加の世代トークンを進める。
setStatusNotice :: NoticePersistence -> Text -> ClientState -> ClientState
setStatusNotice persist msg state =
    let nextSeq :: ReqSeq NoticeTag
        nextSeq = nextReqSeq state.noticeSeqCounter
    in  state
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
setAutoDismissNoticeIfEmpty msg state = case state.statusNotice of
    Just _  -> state
    Nothing -> setAutoDismissNotice msg state

-- | 任意の通知設定 ('Just (persist, msg)') があれば発行し、'Nothing' なら通知をクリアする。
setMaybeNotice :: Maybe (NoticePersistence, Text) -> ClientState -> ClientState
setMaybeNotice Nothing               state = state { statusNotice = Nothing }
setMaybeNotice (Just (persist, msg)) state = setStatusNotice persist msg state

-- | 自動消去対象の正常系通知のみをクリアし、スティッキー通知は維持する。
clearAutoDismissNotice :: ClientState -> ClientState
clearAutoDismissNotice state = case state.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss -> state { statusNotice = Nothing }
    _                                           -> state

-- | 指定世代の自動消去通知が未停止のまま表示中であれば消去する。
-- 世代不一致・スティッキー通知・ホバー／フォーカス一時停止中の場合は何もしない。
expireNoticeIfMatches :: ReqSeq NoticeTag -> ClientState -> ClientState
expireNoticeIfMatches seqNo state = case state.statusNotice of
    Just n
        | n.noticeSeq == seqNo
        , n.persistence == NoticeAutoDismiss
        , not n.isPaused ->
            state { statusNotice = Nothing }
    _ -> state

-- | 自動消去トーストのホバー／フォーカス一時停止状態を切り替える。
-- スティッキー通知や非表示時は状態を変更しない。
setNoticePaused :: Bool -> ClientState -> ClientState
setNoticePaused paused state = case state.statusNotice of
    Just n | n.persistence == NoticeAutoDismiss ->
        state { statusNotice = Just n { isPaused = paused } }
    _ -> state

-- | 表示中の通知文言のみを取り出す。
statusNoticeMessage :: ClientState -> Maybe Text
statusNoticeMessage state = (.message) <$> state.statusNotice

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
currentDocWritingGoal state =
    state.selectedDocument >>= (\ doc -> Map.lookup doc.id state.writingStats.writingGoals)


-- | 執筆統計詳細ポップオーバー展開中または現在文書に目標文字数が設定されている場合のみ、
-- 本文・フォーマット・読了速度の変更差分に応じて 'cachedWritingStats' を遅延再計算・メモ化する。
syncWritingStatsCache :: ClientState -> ClientState
syncWritingStatsCache state = case state.selectedDocument of
    Nothing ->
        if Txt.null state.writingStats.cachedWritingStatsSource
            && state.writingStats.cachedWritingStatsFormat == FormatMarkdown
            && state.writingStats.cachedWritingStatsSpeed == defaultReadingSpeedCpm
            && state.writingStats.cachedWritingStats == emptyWritingStats
            then state
            else state
                { writingStats = state.writingStats
                    { cachedWritingStatsSource = ""
                    , cachedWritingStatsFormat = FormatMarkdown
                    , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
                    , cachedWritingStats       = emptyWritingStats
                    }
                }
    Just _
        | not state.writingStats.statsPopoverOpen && isNothing (currentDocWritingGoal state) ->
            state
        | otherwise ->
            let rawBody :: Text
                rawBody = toText state.draft.body

                curFmt :: DocumentFormat
                curFmt = state.draft.format

                speedCpm :: Int
                speedCpm = sanitizeReadingSpeedCpm state.displaySettings.device.readingSpeedCpm
            in  if rawBody == state.writingStats.cachedWritingStatsSource
                    && curFmt == state.writingStats.cachedWritingStatsFormat
                    && speedCpm == state.writingStats.cachedWritingStatsSpeed
                    then state
                    else state
                        { writingStats = state.writingStats
                            { cachedWritingStatsSource = rawBody
                            , cachedWritingStatsFormat = curFmt
                            , cachedWritingStatsSpeed  = speedCpm
                            , cachedWritingStats       = computeWritingStatsWithOptions curFmt speedCpm rawBody
                            }
                        }

-- | 文書切替やアウトライン閉鎖時にライブアウトラインのキャッシュを O(1) で無効化・解放する。
invalidateOutlineCache :: ClientState -> ClientState
invalidateOutlineCache state
    | not state.outline.hasCachedOutline
        && Txt.null state.outline.cachedOutlineSource
        && null state.outline.cachedOutlineHeadings
        && null state.outline.cachedOutlineCharCounts =
        state
    | otherwise =
        state
            { outline = state.outline
                { hasCachedOutline        = False
                , cachedOutlineSource     = ""
                , cachedOutlineHeadings   = []
                , cachedOutlineCharCounts = []
                }
            }

-- | プレビュー表示中またはライブアウトライン表示中かつ本文・形式が変更された場合のみ、
-- ソース行番号付きプレビュー AST ('parseMarkdownLocated' / 'parsePlainTextLocated') を
-- 1 回だけパースしてキャッシュ更新する。
-- 文書未選択時は旧文書の AST・見出し一覧を解放してメモリ残留を防ぐ。
syncPreviewCache :: ClientState -> ClientState
syncPreviewCache state
    | isNothing state.selectedDocument =
        if not state.previewCache.hasCachedPreview
            && Txt.null state.previewCache.cachedPreviewSource
            && null state.previewCache.cachedPreviewBlocks
            && null state.previewCache.cachedPreviewHeadings
            && Map.null state.previewCache.cachedPreviewCodeTokens
            && not state.outline.hasCachedOutline
            && Txt.null state.outline.cachedOutlineSource
            && null state.outline.cachedOutlineHeadings
            && null state.outline.cachedOutlineCharCounts
            then state
            else state
                { previewCache = state.previewCache
                    { hasCachedPreview        = False
                    , cachedPreviewFormat     = FormatMarkdown
                    , cachedPreviewSource     = ""
                    , cachedPreviewBlocks     = []
                    , cachedPreviewHeadings   = []
                    , cachedPreviewCodeTokens = Map.empty
                    }
                , outline = state.outline
                    { hasCachedOutline        = False
                    , cachedOutlineSource     = ""
                    , cachedOutlineHeadings   = []
                    , cachedOutlineCharCounts = []
                    }
                }
    | state.draft.format /= FormatMarkdown =
        let clearedOutline :: ClientState
            clearedOutline =
                if not state.outline.hasCachedOutline
                    && Txt.null state.outline.cachedOutlineSource
                    && null state.outline.cachedOutlineHeadings
                    && null state.outline.cachedOutlineCharCounts
                    then state
                    else state
                        { outline = state.outline
                            { hasCachedOutline        = False
                            , cachedOutlineSource     = ""
                            , cachedOutlineHeadings   = []
                            , cachedOutlineCharCounts = []
                            }
                        }
        in  if previewStale
                then clearedOutline
                    { previewCache = clearedOutline.previewCache
                        { hasCachedPreview        = True
                        , cachedPreviewFormat     = state.draft.format
                        , cachedPreviewSource     = rawBody
                        , cachedPreviewBlocks     = parsePlainTextLocated rawBody
                        , cachedPreviewHeadings   = []
                        , cachedPreviewCodeTokens = Map.empty
                        }
                    }
                else clearedOutline
    | not previewStale && not outlineStale =
        state
    | not previewStale && outlineStale =
        let headings :: [OutlineHeading]
            headings
                | state.previewCache.hasCachedPreview
                    && state.previewCache.cachedPreviewFormat == FormatMarkdown
                    && state.previewCache.cachedPreviewSource == rawBody =
                    state.previewCache.cachedPreviewHeadings
                | otherwise =
                    extractOutlineHeadingsFast rawBody

            charCounts :: [Int]
            charCounts = computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) headings)
        in  state
                { outline = state.outline
                    { hasCachedOutline        = True
                    , cachedOutlineSource     = rawBody
                    , cachedOutlineHeadings   = headings
                    , cachedOutlineCharCounts = charCounts
                    }
                }
    | otherwise =
        let located :: [LocatedMarkdownBlock]
            located = parseMarkdownLocated rawBody

            headings :: [OutlineHeading]
            headings = extractOutlineHeadings located

            codeTokens :: Map (Maybe Text, Text) [(CodeTokenKind, Text)]
            codeTokens = pretokenizeCodeBlocks located

            withPreview :: ClientState
            withPreview = state
                { previewCache = state.previewCache
                    { hasCachedPreview        = True
                    , cachedPreviewFormat     = FormatMarkdown
                    , cachedPreviewSource     = rawBody
                    , cachedPreviewBlocks     = located
                    , cachedPreviewHeadings   = headings
                    , cachedPreviewCodeTokens = codeTokens
                    }
                }
        in  if outlineStale
                then
                    let charCounts :: [Int]
                        charCounts = computeOutlineSectionCharCounts FormatMarkdown rawBody (map (\ h -> (h.level, h.sourceLine)) headings)
                    in  withPreview
                            { outline = withPreview.outline
                                { hasCachedOutline        = True
                                , cachedOutlineSource     = rawBody
                                , cachedOutlineHeadings   = headings
                                , cachedOutlineCharCounts = charCounts
                                }
                            }
                else withPreview
  where
    rawBody :: Text
    rawBody = toText state.draft.body

    needsPreview :: Bool
    needsPreview = state.editorViewMode /= ModeEdit

    needsOutline :: Bool
    needsOutline = isJust state.inspectorTab && state.draft.format == FormatMarkdown

    previewStale :: Bool
    previewStale =
        needsPreview
            && not (state.previewCache.hasCachedPreview
                        && state.previewCache.cachedPreviewFormat == state.draft.format
                        && state.previewCache.cachedPreviewSource == rawBody)

    outlineStale :: Bool
    outlineStale =
        needsOutline && not (state.outline.hasCachedOutline && state.outline.cachedOutlineSource == rawBody)

-- | プレビュー専用モード (@ModePreview@) の検索一致件数・アクティブ一致番号・ブロック展開上限を同期する。
-- @mTargetLine@ が 'Just ln' の場合は該当ソース行以降で最初に出現する一致を選択し、
-- アクティブ一致が 250 ブロック制限外にある場合は自動で 'previewRenderLimit' を拡張する。
syncPreviewSearchStatus :: Maybe Int -> ClientState -> ClientState
syncPreviewSearchStatus mTargetLine state
    | state.editorViewMode /= ModePreview || not state.searchPanel.isOpen = state
    | Txt.null state.searchPanel.query =
        state
            { searchPanel = updatePreviewSearchPanel False 0 0 False state.searchPanel
            }
    | otherwise =
        let synced :: ClientState
            synced = syncPreviewCache state

            blocks :: [LocatedMarkdownBlock]
            blocks = synced.previewCache.cachedPreviewBlocks

            sp :: SearchPanelState
            sp = synced.searchPanel

            probeSpec :: PreviewSearchSpec
            probeSpec = PreviewSearchSpec
                { psQuery         = sp.query
                , psCaseSensitive = sp.caseSensitive
                , psWholeWord     = sp.wholeWord
                , psActiveMatch   = 0
                }

            probeRes :: PreviewSearchResult
            probeRes = evaluatePreviewSearch probeSpec blocks

            chosenActive :: Int
            chosenActive
                | probeRes.psMatchCount <= 0 = 0
                | Just ln <- mTargetLine =
                    let hitIdx :: Int
                        hitIdx = firstPreviewMatchForLine probeSpec ln blocks
                    in  if hitIdx >= 1 && hitIdx <= probeRes.psMatchCount then hitIdx else 1
                | sp.activeMatch >= 1 && sp.activeMatch <= probeRes.psMatchCount = sp.activeMatch
                | otherwise = 1

            locatedRes :: PreviewSearchResult
            locatedRes =
                if chosenActive > 0
                    then evaluatePreviewSearch (probeSpec { psActiveMatch = chosenActive }) blocks
                    else probeRes

            nextLimit :: Int
            nextLimit = case locatedRes.psActiveBlockIdx of
                Just blkIdx | blkIdx >= synced.previewCache.previewRenderLimit -> blkIdx + 1
                _                                                 -> synced.previewCache.previewRenderLimit
        in  synced
                { previewCache = synced.previewCache { previewRenderLimit = nextLimit }
                , searchPanel        = updatePreviewSearchPanel False locatedRes.psMatchCount chosenActive locatedRes.psMatchCapped sp
                }

updatePreviewSearchPanel :: Bool -> Int -> Int -> Bool -> SearchPanelState -> SearchPanelState
updatePreviewSearchPanel showRep cnt act capped sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = showRep
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = cnt
    , activeMatch   = act
    , matchCapped   = capped
    , regexError    = Nothing
    }

-- | プレビュー専用モード (@ModePreview@) の検索一致位置を次 (@True@) または前 (@False@) へ循環移動する。
stepPreviewSearchMatch :: Bool -> ClientState -> ClientState
stepPreviewSearchMatch forward state =
    let synced :: ClientState
        synced = syncPreviewSearchStatus Nothing state

        sp :: SearchPanelState
        sp = synced.searchPanel

        cnt :: Int
        cnt = sp.matchCount

        cur :: Int
        cur = sp.activeMatch
    in  if cnt <= 0
            then synced
            else
                let nextIdx :: Int
                    nextIdx
                        | forward   = if cur < 1 || cur >= cnt then 1 else cur + 1
                        | otherwise = if cur <= 1 || cur > cnt then cnt else cur - 1
                in  syncPreviewSearchStatus Nothing synced
                        { searchPanel = updatePreviewSearchPanel False cnt nextIdx sp.matchCapped sp
                        }

-- | 選択文書が編集可能状態（ゴミ箱外・エディタ表示中・非プレビュー専用・履歴閉鎖中）かを判定する。
canRunEditableHelper :: ClientState -> Bool
canRunEditableHelper st =
    maybe False (not . isTrashed) st.selectedDocument
        && isEditorPaneVisible st
        && st.editorViewMode /= ModePreview
        && not st.revisionHistory.isHistoryOpen

-- | 選択文書が編集可能な Markdown 文書であり、Markdown 補助操作を実行できるかを判定する。
canRunMarkdownHelper :: ClientState -> Bool
canRunMarkdownHelper st =
    canRunEditableHelper st && st.draft.format == FormatMarkdown

-- | コード折りたたみ操作（全折畳・全展開）は本文を変更しない表示操作のため、
-- ゴミ箱内の読み取り専用 Markdown 文書でもエディタ表示中であれば許可する。
canFoldMarkdownEditor :: ClientState -> Bool
canFoldMarkdownEditor st =
    isJust st.selectedDocument
        && st.draft.format == FormatMarkdown
        && isEditorPaneVisible st
        && st.editorViewMode /= ModePreview
        && not st.revisionHistory.isHistoryOpen
        && isNothing st.settingsModalTab

-- | ライブアウトラインパネルの開閉・ジャンプ操作を受け付けられる Markdown 表示コンテキストか判定する。
-- 編集・分割・プレビューの全モードおよびゴミ箱内の読み取り専用 Markdown 文書で許可する。
canToggleOutlinePanel :: ClientState -> Bool
canToggleOutlinePanel st =
    isJust st.selectedDocument
        && st.draft.format == FormatMarkdown
        && isEditorPaneVisible st
        && not st.revisionHistory.isHistoryOpen
        && isNothing st.settingsModalTab

-- | 集中（Zen）モードを有効・維持できる編集コンテキストか判定する。
-- Markdown / プレーンテキスト双方で利用でき、文書未選択・一覧ペイン・履歴展開・設定モーダル処理中時は抑止する。
canToggleZenMode :: ClientState -> Bool
canToggleZenMode st =
    isJust st.selectedDocument
        && isEditorPaneVisible st
        && not st.revisionHistory.isHistoryOpen
        && not (isSettingsModalBusy st)

-- | 集中（Zen）モードの ON/OFF 遷移を純粋に適用する。
-- ツールバーボタン ('ToggleZenMode') とショートカット ('EvtBuiltinShortcut ScToggleZenMode') で単一ソース化し、
-- 突入時は競合する設定モーダル・文書インスペクタ・統計ポップオーバー・オーバーフローメニューを閉じる。
toggleZenModeState :: ClientState -> ClientState
toggleZenModeState s =
    let nextZen :: Bool
        nextZen = not s.zenModeActive

        base :: ClientState
        base = if nextZen then closeSettingsModalStateIfIdle s else s
    in  base
            { zenModeActive      = nextZen
            , inspectorTab       = if nextZen then Nothing else base.inspectorTab
            , writingStats       = base.writingStats { statsPopoverOpen = not nextZen && base.writingStats.statsPopoverOpen }
            , headerMenuOpen     = False
            , listBottomMenuOpen = False
            , toolbarMenuOpen    = False
            , openDocRowMenuId   = Nothing
            }

-- | 現在の画面幅・モバイルペイン選択状態でエディタペインが画面上に表示されているかを判定する。
isEditorPaneVisible :: ClientState -> Bool
isEditorPaneVisible st = not (st.isNarrowViewport && st.mobilePane == PaneList)

-- | 現在エディタがキーボードマクロの録画・再生を受け付けられる状態かを判定する。
-- ビュー層 ('View.hs') と更新層 ('App.hs') で判定を単一ソース化するために公開する。
isEditorEditableForMacro :: ClientState -> Bool
isEditorEditableForMacro stNow = case stNow.selectedDocument of
    Just doc ->
        not (isTrashed doc)
            && isEditorPaneVisible stNow
            && stNow.editorViewMode /= ModePreview
            && not stNow.revisionHistory.isHistoryOpen
            && isNothing stNow.savingDocument
            && isNothing stNow.mutatingDocumentId
            && isNothing stNow.restoringRevisionDoc
    Nothing ->
        False

-- | 統合設定モーダルが指定タブで開かれているかを判定する (M78 RF-UI-01)。
isSettingsTabOpen :: SettingsTab -> ClientState -> Bool
isSettingsTabOpen tab st = st.settingsModalTab == Just tab

-- | 共通文書インスペクタが指定タブで開かれているかを判定する (M78 RF-UI-03)。
isInspectorTabOpen :: InspectorTab -> ClientState -> Bool
isInspectorTabOpen tab st = st.inspectorTab == Just tab

-- | 統合設定モーダル内で中断不可な処理（アカウント変更・キャッシュ再構築等）が進行中かを判定する。
isSettingsModalBusy :: ClientState -> Bool
isSettingsModalBusy st =
    isAccountSettingsBusy st.accountSettings || st.versionInfo.isRebuildingCache

-- | 進行中のアカウント変更・キャッシュ再構築がない場合のみ統合設定モーダルを閉じ、
-- パスワード入力値や確認ステップ等の一時状態を安全に初期化する (M78 RF-UI-01)。
closeSettingsModalStateIfIdle :: ClientState -> ClientState
closeSettingsModalStateIfIdle s
    | isSettingsModalBusy s = s
    | isNothing s.settingsModalTab = s
    | otherwise = s
        { settingsModalTab = Nothing
        , accountSettings  = emptyAccountSettingsState
            { sessionsFetchSeq = nextReqSeq s.accountSettings.sessionsFetchSeq
            }
        , versionInfo      = s.versionInfo
            { isCheckingSw           = False
            , confirmingCacheRebuild = False
            , isRebuildingCache      = False
            , fetchSeq               = nextReqSeq s.versionInfo.fetchSeq
            }
        }

-- | 現在の認証・公開共有コンテキストで利用可能な統合設定モーダルタブ一覧を返す。
availableSettingsTabs :: ClientState -> [SettingsTab]
availableSettingsTabs st
    | isJust st.publicShareView = [SettingsTabDisplay]
    | otherwise = case st.authState of
        AuthAuthenticated{} ->
            [ SettingsTabDisplay
            , SettingsTabExtensions
            , SettingsTabShortcuts
            , SettingsTabAccount
            , SettingsTabAbout
            ]
        AuthOfflineCached{} ->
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
hasBlockingModalOpen st =
    isJust st.settingsModalTab
        || st.backupZip.backupModalOpen
        || st.diffBeforeSave.diffModalOpen
        || st.macroUiState.macroManagerModalOpen
        || isJust st.conflictMerge
        || isJust st.pendingNavigation
        || isJust st.bulkTrash.confirmSoftDelete
        || isJust st.confirmPermanentDelete
        || st.bulkTrash.confirmEmptyTrash
        || st.bulkOrganize.confirmBulkPermanentDelete
        || st.templateModal.tplModalOpen
        || st.shareModal.shareModalOpen
        || st.draftCenter.draftCenterOpen
        || isJust st.revisionHistory.confirmRestoreRev
        || isJust st.extRuntime.extParamPrompt

-- | 共有スロット ('activeBatchJob') を使用するバッチ処理（JSON/ZIP エクスポート・バックアップ復元・
-- 複数ファイルインポート・ゴミ箱一括操作）がいずれか進行中かを判定する (M79 RF-CLH-05)。
hasActiveBatchJob :: ClientState -> Bool
hasActiveBatchJob st =
    isJust st.activeBatchJob
        || st.bulkExport.isBulkExporting
        || st.backupZip.isZipExporting
        || st.backupZip.isRestoring
        || st.isImportingDocument
        || st.bulkTrash.isBulkTrashMutating

-- | オフライン起動時にキャッシュ済みユーザープロフィールからローカルワークスペースを初期化する。
-- CSRF トークンを持たない 'AuthOfflineCached' 状態とし、オフラインキャッシュ一覧表示モードを有効化する。
resetWorkspaceForOfflineCached ::
       UserProfile
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForOfflineCached profile mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthOfflineCached profile
    , authSessionSeq               = nextSessionSeq state.authSessionSeq
    , displaySettings              =
        case currentUserId state of
            Just prevUid | prevUid /= profile.id ->
                resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            _ -> state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , networkStatus                = NetworkOffline
    , mobilePane                   = if isJust state.routing.pendingDeepLinkDocId then PaneEditor else PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableTagCounts           = Map.empty
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , bulkOrganize                 = emptyBulkOrganizeState
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = nextReqSeq state.listRequestSeq
    , listSearchDebounceSeq        = nextReqSeq state.listSearchDebounceSeq
    , savedSearch                  = emptySavedSearchState
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , bulkExport                   = resetBulkExportState state.bulkExport
    , bulkTrash                    = resetBulkTrashState state.bulkTrash
    , activeBatchJob               = Nothing
    , accountSettings              = emptyAccountSettingsState
    , shareModal                   = resetDocumentShareModalState state.shareModal
    , trashRetentionDays           = Nothing
    , trashNowUtc                  = Nothing
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = nextReqSeq state.selectedRefreshSeq
    , autoOpeningDraftId           = Nothing
    , routing                      = resetRoutingTransientState state.routing
    , workspaceLoad                = resetWorkspaceLoadForSession state.workspaceLoad
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , savingRevisionNote           = Nothing
    , savingSnapshotLabel          = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewCache                 = resetPreviewCacheState state.previewCache
    , outline                      = emptyOutlineState
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncRetryAttempt             = 0
    , syncRetrySeq                 = nextReqSeq state.syncRetrySeq
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = True
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , docViewModesLoading          = False
    , docViewModes                 = Map.empty
    , viewModeTouchedDocIds        = Set.empty
    , splitFallbackSuppressed      = False
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = nextReqSeq state.mergeRequestSeq
    , draftCenter                  = resetDraftCenterState state.draftCenter
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingStats                 = resetWritingStatsState state.writingStats
    , canUndo                      = False
    , canRedo                      = False
    , inspectorTab                 = Nothing
    , lastInspectorTab             = InspectorOutline
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extRuntime                   = resetExtensionRuntimeState state.extRuntime
    , settingsModalTab             = Nothing
    , headerMenuOpen               = False
    , listBottomMenuOpen           = False
    , toolbarMenuOpen              = False
    , openDocRowMenuId             = Nothing
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , prefsSync                    = resetPrefsSyncState state.prefsSync
    , quickPalette                 = resetQuickPaletteState state.quickPalette
    , exportModalOpen              = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = state.routing.pendingRouteError
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = nextReqSeq state.versionInfo.fetchSeq }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , importParseFrontmatter       = False
    , multiImport                  = resetMultiImportState state.multiImport
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    , templates                    = []
    , templateModal                = resetTemplateModalState state.templateModal
    , backlinksState               = resetBacklinksState state.backlinksState
    , viewCache                    = resetViewCacheState state.viewCache
    }

-- | 新たな認証セッション確立時にワークスペース上の旧ユーザー状態を初期化し、新セッションの実行準備を整える。
resetWorkspaceForAuthenticated ::
       AuthSessionResponse
    -> Maybe (NoticePersistence, Text)
    -> ClientState
    -> ClientState
resetWorkspaceForAuthenticated session mNotice state =
    setMaybeNotice mNotice state
    { authState                    = AuthAuthenticated session
    , authSessionSeq               = nextSessionSeq state.authSessionSeq
    , displaySettings              =
        case currentUserId state of
            Just prevUid | prevUid /= session.user.id ->
                resetSyncedDisplayToBaseline state.guestDisplaySettings state.displaySettings
            _ -> state.displaySettings
    , isLoggingOut                 = False
    , isRevalidatingAuth           = False
    , isCheckingVisibilityAuth     = False
    , mobilePane                   = if isJust state.routing.pendingDeepLinkDocId then PaneEditor else PaneList
    , editorViewMode               = ModeEdit
    , filterState                  = defaultFilterState
    , availableTags                = []
    , availableTagCounts           = Map.empty
    , availableFolders             = []
    , folderCountsResponse         = emptyFolderListResponse
    , bulkOrganize                 = emptyBulkOrganizeState
    , collapsedFolders             = Set.empty
    , pinningDocIds                = Set.empty
    , duplicatingDocId             = Nothing
    , documentSummaries            = []
    , totalDocuments               = 0
    , serverListOffset             = 0
    , listRequestSeq               = nextReqSeq state.listRequestSeq
    , listSearchDebounceSeq        = nextReqSeq state.listSearchDebounceSeq
    , savedSearch                  = emptySavedSearchState
    , isLoadingDocuments           = False
    , isLoadingMoreDocuments       = False
    , isCreatingDocument           = False
    , isImportingDocument          = False
    , bulkExport                   = resetBulkExportState state.bulkExport
    , bulkTrash                    = resetBulkTrashState state.bulkTrash
    , activeBatchJob               = Nothing
    , accountSettings              = emptyAccountSettingsState
    , shareModal                   = resetDocumentShareModalState state.shareModal
    , trashRetentionDays           = Nothing
    , trashNowUtc                  = Nothing
    , pendingListReloadAfterCreate = False
    , pendingListReloadAfterImport = False
    , openingDocumentId            = Nothing
    , selectedRefreshSeq           = nextReqSeq state.selectedRefreshSeq
    , autoOpeningDraftId           = Nothing
    , routing                      = resetRoutingTransientState state.routing
    , workspaceLoad                = resetWorkspaceLoadForSession state.workspaceLoad
    , savingDocument               = Nothing
    , savingBaseDocument           = Nothing
    , savingRevisionNote           = Nothing
    , savingSnapshotLabel          = Nothing
    , mutatingDocumentId           = Nothing
    , restoringRevisionDoc         = Nothing
    , selectedDocument             = Nothing
    , draft                        = emptyEditorDraft
    , draftBodyDirty               = False
    , draftMetaDirty               = False
    , hasPendingEditorBody         = False
    , previewCache                 = resetPreviewCacheState state.previewCache
    , outline                      = emptyOutlineState
    , storedDrafts                 = Map.empty
    , draftSyncState               = DraftSyncIdle
    , restoredDraftDocId           = Nothing
    , staleDraftPrompt             = Nothing
    , orphanedDrafts               = Map.empty
    , cachedDocuments              = Map.empty
    , cachedDocSummaries           = Map.empty
    , cacheAccessSeq               = 0
    , cacheAccessOrder             = Map.empty
    , pendingSaves                 = Map.empty
    , syncConflicts                = Map.empty
    , syncingDocId                 = Nothing
    , syncingItem                  = Nothing
    , syncSkippedDocIds            = Set.empty
    , syncRetryAttempt             = 0
    , syncRetrySeq                 = nextReqSeq state.syncRetrySeq
    , syncLockHeld                 = False
    , syncLockRequesting           = False
    , retrySyncAfterLockFail       = False
    , isServingOfflineCache        = False
    , offlineStoreLoading          = False
    , draftsLoading                = False
    , cursorPositionsLoading       = False
    , cursorPositions              = Map.empty
    , dirtyCursorDocIds            = Set.empty
    , cursorPushInFlight           = False
    , cursorTouchedInSession       = Set.empty
    , cursorNeedsStamp             = Set.empty
    , cursorPendingServerResp      = Nothing
    , docViewModesLoading          = False
    , docViewModes                 = Map.empty
    , viewModeTouchedDocIds        = Set.empty
    , splitFallbackSuppressed      = False
    , pendingOfflineWrites         = 0
    , failedOfflineWriteDocIds     = Set.empty
    , pendingSaveRollbacks         = Map.empty
    , conflictWriteRollbacks       = Map.empty
    , conflictMerge                = Nothing
    , mergeRequestSeq              = nextReqSeq state.mergeRequestSeq
    , draftCenter                  = resetDraftCenterState state.draftCenter
    , editorSyncVersion            = state.editorSyncVersion + 1
    , editorStats                  = emptyEditorStats
    , writingStats                 = resetWritingStatsState state.writingStats
    , canUndo                      = False
    , canRedo                      = False
    , inspectorTab                 = Nothing
    , lastInspectorTab             = InspectorOutline
    , searchPanel                  = emptySearchPanelState
    , revisionHistory              = resetRevisionHistory state.revisionHistory
    , extRuntime                   = resetExtensionRuntimeState state.extRuntime
    , settingsModalTab             = Nothing
    , headerMenuOpen               = False
    , listBottomMenuOpen           = False
    , toolbarMenuOpen              = False
    , openDocRowMenuId             = Nothing
    , zenModeActive                = False
    , listFiltersExpandedOverride  = Nothing
    , customShortcuts              = Map.empty
    , macroStore                   = defaultMacroStore
    , macroUiState                 = emptyMacroUiState
        { macroRecordSeq = state.macroUiState.macroRecordSeq + 1
        , macroReplaySeq = state.macroUiState.macroReplaySeq + 1
        }
    , prefsSync                    = resetPrefsSyncState state.prefsSync
    , quickPalette                 = resetQuickPaletteState state.quickPalette
    , exportModalOpen              = False
    , shortcutEditor               = emptyShortcutEditorState
    , shortcutsTransferError       = Nothing
    , pendingNavigation            = Nothing
    , pendingNavAfterSave          = Nothing
    , pendingImportDiscardDocId    = Nothing
    , confirmPermanentDelete       = Nothing
    , lastError                    = state.routing.pendingRouteError
    , versionInfo                  = emptyVersionInfoModalState { fetchSeq = nextReqSeq state.versionInfo.fetchSeq }
    , backupZip                    = resetBackupZipModalState state.backupZip
    , importParseFrontmatter       = False
    , multiImport                  = resetMultiImportState state.multiImport
    , diffViewMode                 = DiffModeUnified
    , diffBeforeSave               = initialDiffBeforeSaveState
    , templates                    = []
    , templateModal                = resetTemplateModalState state.templateModal
    , backlinksState               = resetBacklinksState state.backlinksState
    , viewCache                    = resetViewCacheState state.viewCache
    }

-- | IndexedDB から読み込んだドラフト一覧を、指定された所有ユーザー ID に一致するものだけに絞り込む。
filterDraftsForOwner :: UserId -> [StoredDraft] -> [StoredDraft]
filterDraftsForOwner uid = filter (\ sd -> sd.ownerId == Just uid)

-- | 現在のフォルダ・タグ・形式フィルタ選択状態を引き継いで新規文書作成リクエストを構築する。
buildCreateRequestFromFilter :: FilterState -> CreateDocumentRequest
buildCreateRequestFromFilter flt
    | flt.status == StatusTrashed = defaultCreateDocumentRequest
    | otherwise =
        let initialTags :: TagSet
            initialTags =
                if flt.untaggedOnly
                    then emptyTagSet
                    else fromRight emptyTagSet (mkTagSet flt.selectedTags)
        in  CreateDocumentRequest
                { title         = defaultCreateDocumentRequest.title
                , body          = defaultCreateDocumentRequest.body
                , format        = fromMaybe defaultCreateDocumentRequest.format flt.selectedFormat
                , folder        = selectedFolderPath flt
                , tags          = initialTags
                , isPinned      = False
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                }

-- | 編集ドラフトのタイトル入力文字列を更新する。
setDraftTitle :: Text -> EditorDraft -> EditorDraft
setDraftTitle nextTitle d = EditorDraft
    { titleInput  = nextTitle
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトの本文を更新する。
setDraftBody :: DocumentBody -> EditorDraft -> EditorDraft
setDraftBody nextBody d = EditorDraft
    { titleInput  = d.titleInput
    , body        = nextBody
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのフォーマット種別を更新する。
setDraftFormat :: DocumentFormat -> EditorDraft -> EditorDraft
setDraftFormat nextFmt d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = nextFmt
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのフォルダ入力文字列を更新する。
setDraftFolder :: Text -> EditorDraft -> EditorDraft
setDraftFolder nextFolder d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = nextFolder
    , tagsInput   = d.tagsInput
    }

-- | 編集ドラフトのタグ入力文字列を更新する。
setDraftTags :: Text -> EditorDraft -> EditorDraft
setDraftTags nextTags d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = nextTags
    }

-- | 一覧フィルタのステータス種別（通常／ゴミ箱）を更新する。
-- ゴミ箱タブから通常一覧へ戻る際に削除日時ソートが選択されていた場合は既定ソートへ戻す。
setFilterStatus :: DocumentStatusFilter -> FilterState -> FilterState
setFilterStatus nextStatus flt = FilterState
    { status            = nextStatus
    , searchInput       = flt.searchInput
    , selectedTags      = flt.selectedTags
    , tagFilterMode     = flt.tagFilterMode
    , untaggedOnly      = flt.untaggedOnly
    , selectedFormat    = flt.selectedFormat
    , onlyPinned        = flt.onlyPinned
    , folderSelection   = flt.folderSelection
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = case (nextStatus, flt.sortOrder) of
        (StatusTrashed, ord) -> ord
        (_, SortDeletedDesc) -> defaultDocumentSortOrder
        (_, SortDeletedAsc)  -> defaultDocumentSortOrder
        (_, ord)             -> ord
    }

-- | 一覧フィルタの配下フォルダ包含フラグを更新する。
setFilterIncludeSubfolders :: Bool -> FilterState -> FilterState
setFilterIncludeSubfolders inc flt = flt
    { includeSubfolders = inc
    }

-- | 検索パネルの検索クエリ文字列を更新する。
setSearchQueryText :: Text -> SearchPanelState -> SearchPanelState
setSearchQueryText nextQuery sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = nextQuery
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの置換文字列を更新する。
setSearchReplaceText :: Text -> SearchPanelState -> SearchPanelState
setSearchReplaceText nextReplace sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = nextReplace
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの大文字／小文字区別フラグを反転する。
toggleSearchCase :: SearchPanelState -> SearchPanelState
toggleSearchCase sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = not sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの単語単位一致フラグを反転する。
toggleSearchWholeWord :: SearchPanelState -> SearchPanelState
toggleSearchWholeWord sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = not sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | 検索パネルの正規表現検索フラグを反転する。
toggleSearchRegexMode :: SearchPanelState -> SearchPanelState
toggleSearchRegexMode sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = not sp.useRegex
    , matchCount    = sp.matchCount
    , activeMatch   = sp.activeMatch
    , matchCapped   = sp.matchCapped
    , regexError    = sp.regexError
    }

-- | CodeMirror 6 から通知された最新の一致件数・位置ステータスを検索パネルへ反映する。
setSearchStatus :: EditorSearchStatus -> SearchPanelState -> SearchPanelState
setSearchStatus st sp = SearchPanelState
    { isOpen        = sp.isOpen
    , showReplace   = sp.showReplace
    , query         = sp.query
    , replacement   = sp.replacement
    , caseSensitive = sp.caseSensitive
    , wholeWord     = sp.wholeWord
    , useRegex      = sp.useRegex
    , matchCount    = st.matchCount
    , activeMatch   = st.activeMatch
    , matchCapped   = st.matchCapped
    , regexError    = st.regexError
    }

-- | 文書フォーマットに応じて表示モードを正規化する (M67 Phase 1 より両形式で全モード有効)。
normalizeViewMode :: DocumentFormat -> EditorViewMode -> EditorViewMode
normalizeViewMode _ mode = mode

-- | 文書オープン時に適用する表示モードと、狭幅による 'ModeSplit' 一時フォールバック有無を決定する。
-- @rememberDocViewMode@ が有効な場合は Markdown / プレーンテキスト双方で当該文書の端末ローカル記憶値を復元し、
-- 狭幅ビューポート時の 'ModeSplit' は記憶値を破壊せず表示上のみ 'ModeEdit' へフォールバックする
-- (第 2 要素 'True')。未記憶文書・記憶 OFF 時は常に @(ModeEdit, False)@ を返す。
resolveDocumentViewMode ::
       DisplaySettings
    -> Bool
    -> Map DocumentId EditorViewMode
    -> DocumentId
    -> DocumentFormat
    -> (EditorViewMode, Bool)
resolveDocumentViewMode ds isNarrow viewModeMap docId _fmt
    | not ds.device.rememberDocViewMode = (ModeEdit, False)
    | otherwise = case Map.lookup docId viewModeMap of
        Just ModeSplit | isNarrow -> (ModeEdit, True)
        Just savedMode            -> (savedMode, False)
        Nothing                   -> (ModeEdit, False)

-- | IndexedDB から読み込んだ文書別表示モードマップを、セッション内で記録済みの現在マップと合成する。
-- セッション開始後に本タブの手動切替や他タブ通知で記録された最新エントリ (左辺) を優先して保護する。
mergeLoadedDocViewModes ::
       Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
    -> Map DocumentId EditorViewMode
mergeLoadedDocViewModes = Map.union

-- | 現在選択中の文書・編集ドラフト・ダーティフラグ・関連パネル状態をすべてクリアする。
clearSelectedDocumentState :: ClientState -> ClientState
clearSelectedDocumentState s = clearDirtyFlags s
    { selectedDocument         = Nothing
    , draft                    = emptyEditorDraft
    , editorViewMode           = ModeEdit
    , splitFallbackSuppressed  = False
    , editorStats              = emptyEditorStats
    , canUndo                  = False
    , canRedo                  = False
    , draftSyncState           = DraftSyncIdle
    , restoredDraftDocId       = Nothing
    , staleDraftPrompt         = Nothing
    , revisionHistory          = resetRevisionHistory s.revisionHistory
    , settingsModalTab         = if s.settingsModalTab == Just SettingsTabExtensions then Nothing else s.settingsModalTab
    , inspectorTab             = Nothing
    , extRuntime = s.extRuntime
        { lintDiagnostics          = []
        , lastLintCommand          = Nothing
        , extParamPrompt           = Nothing
        }
    , quickPalette = s.quickPalette
        { commandPaletteOpen       = False
        , commandPaletteQuery      = ""
        }
    , exportModalOpen          = False
    , diffBeforeSave           = closeDiffBeforeSaveState s.diffBeforeSave
    , searchPanel              = emptySearchPanelState
    , writingStats = s.writingStats
        { statsPopoverOpen         = False
        , goalInput                = ""
        , goalInputError           = Nothing
        , cachedWritingStatsSource = ""
        , cachedWritingStatsFormat = FormatMarkdown
        , cachedWritingStatsSpeed  = defaultReadingSpeedCpm
        , cachedWritingStats       = emptyWritingStats
        , writingStatsDebounceSeq  = nextReqSeq s.writingStats.writingStatsDebounceSeq
        }
    , backlinksState           = resetBacklinksState s.backlinksState
    , shareModal               = resetDocumentShareModalState s.shareModal
    , previewCache             = s.previewCache { previewDebounceSeq = nextReqSeq s.previewCache.previewDebounceSeq }
    , viewCache                = s.viewCache
        { vcDraftBodySeq = s.viewCache.vcDraftBodySeq + 1
        , vcExportModal  = Nothing
        , vcPalette      = Nothing
        , vcDiffRender   = Map.delete DiffSlotRevDetail
            (Map.delete DiffSlotRevCompare
                (Map.delete DiffSlotRevDraft
                    (Map.delete DiffSlotSaveDiff s.viewCache.vcDiffRender)))
        }
    }

-- | 一覧取得・オフラインキャッシュ反映時に上書き消去すべきでないルーティング／ディープリンク・一括取込中断由来エラーかを判定する。
isStickyRouteError :: UiMessages -> Maybe Text -> Bool
isStickyRouteError msgs mErr =
    mErr == Just msgs.errInvalidDocumentUrl
        || mErr == Just msgs.errDeepLinkUnavailable
        || mErr == Just msgs.errDeepLinkOfflineUnavailable
        || mErr == Just msgs.backupZipUi.noticeMultiImportQuotaStopped
        || mErr == Just msgs.backupZipUi.noticeMultiImportOfflineStopped

-- | 所有者一致の未同期保存キューエントリを検索する。
findOwnedPendingSave :: UserId -> DocumentId -> Map DocumentId PendingSyncSave -> Maybe PendingSyncSave
findOwnedPendingSave uid targetId pendingMap =
    case Map.lookup targetId pendingMap of
        Just ps | ps.ownerId == uid -> Just ps
        _                           -> Nothing

-- | 未同期保存キュー ('PendingSyncSave') の最新内容を既存 'Document' へ上書き合成する。
overlayPendingSaveOnDocument :: PendingSyncSave -> Document -> Document
overlayPendingSaveOnDocument ps doc =
    let nextLifecycle :: DocumentLifecycle
        nextLifecycle = case doc.lifecycle of
            DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
            DocTrashed ts       -> DocTrashed ts
    in  Document
            { summary = DocumentSummary
                { id        = doc.id
                , title     = ps.title
                , format    = ps.format
                , folder    = ps.folder
                , tags      = ps.tags
                , lifecycle = nextLifecycle
                , revision  = doc.revision
                , createdAt = doc.createdAt
                , updatedAt = ps.queuedAt
                }
            , body = ps.body
            }

-- | サーバ未同期のローカル新規文書 ('PendingSyncSave') をエクスポート用 'Document' へ変換する。
pendingSaveToDocument :: PendingSyncSave -> Document
pendingSaveToDocument = documentFromPendingSave

-- | 一括エクスポート対象文書一覧へ、該当ユーザーの未同期保存キュー ('pendingSaves') を
-- 上書き合成およびローカル新規文書の追加として反映する。
applyPendingSavesToBulkDocs :: UserId -> Map DocumentId PendingSyncSave -> [Document] -> [Document]
applyPendingSavesToBulkDocs uid pendingMap baseDocs =
    let baseMap :: Map DocumentId Document
        baseMap = Map.fromList [(d.id, d) | d <- baseDocs]

        ownedPending :: [PendingSyncSave]
        ownedPending = [ps | ps <- Map.elems pendingMap, ps.ownerId == uid]

        mergedMap :: Map DocumentId Document
        mergedMap = foldl' applyOne baseMap ownedPending
    in  Map.elems mergedMap
  where
    applyOne :: Map DocumentId Document -> PendingSyncSave -> Map DocumentId Document
    applyOne acc ps = case Map.lookup ps.docId acc of
        Just existing -> Map.insert ps.docId (overlayPendingSaveOnDocument ps existing) acc
        Nothing       -> Map.insert ps.docId (pendingSaveToDocument ps) acc

-- | 現在の認証済みクライアント状態からアクティブ文書の最新サマリマップ（ID キー）を構築する。
-- 未同期保存キュー・選択中文書・一覧サマリ・IndexedDB 軽量キャッシュ・クイックスイッチャー検索結果を
-- 優先順で統合し、ゴミ箱文書は除外する (M67 Phase 3)。
collectActiveLinkSummaryMap :: ClientState -> Map DocumentId (Text, Maybe FolderPath, UTCTime)
collectActiveLinkSummaryMap state = case currentUserId state of
    Nothing  -> Map.empty
    Just uid ->
        let fromQuick :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromQuick = Map.fromList
                [ (sm.id, (toText sm.title, sm.folder, sm.updatedAt))
                | sm <- state.quickPalette.quickSwitcherDocs
                , not (isSummaryTrashed sm)
                ]

            fromCached :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromCached = Map.fromList
                [ (cs.summary.id, (toText cs.summary.title, cs.summary.folder, cs.summary.updatedAt))
                | cs <- Map.elems state.cachedDocSummaries
                , cs.ownerId == uid
                , not (isSummaryTrashed cs.summary)
                ]

            fromList :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromList = Map.fromList
                [ (sm.id, (toText sm.title, sm.folder, sm.updatedAt))
                | sm <- state.documentSummaries
                , not (isSummaryTrashed sm)
                ]

            fromSelected :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromSelected = case state.selectedDocument of
                Just doc | not (isTrashed doc) ->
                    Map.singleton doc.id (toText doc.title, doc.folder, doc.updatedAt)
                _ -> Map.empty

            fromPending :: Map DocumentId (Text, Maybe FolderPath, UTCTime)
            fromPending = Map.fromList
                [ (ps.docId, (toText ps.title, ps.folder, ps.queuedAt))
                | ps <- Map.elems state.pendingSaves
                , ps.ownerId == uid
                ]
        in  Map.unions [fromPending, fromSelected, fromList, fromCached, fromQuick]

-- | CodeMirror 6 の @[[文書タイトル]]@ 入力補完へ同期する文書候補一覧を純粋に構築する (M67 Phase 3)。
-- 未ログイン時は空リストを返し、タイトルが空の文書は補完対象から除外する。
buildDocLinkCandidatesForState :: ClientState -> [DocLinkCandidate]
buildDocLinkCandidatesForState state =
    let entries :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        entries = Map.toList (collectActiveLinkSummaryMap state)

        nonEmpty :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        nonEmpty = filter (\ (_, (ttl, _, _)) -> not (Txt.null (Txt.strip ttl))) entries

        ordered :: [(DocumentId, (Text, Maybe FolderPath, UTCTime))]
        ordered = take 500 (sortOn (\ (did, (ttl, _, _)) -> (Txt.toCaseFold ttl, toText did)) nonEmpty)
    in  [ DocLinkCandidate
            { docId  = toText did
            , title  = Txt.strip ttl
            , folder = fmap toText mFolder
            }
        | (did, (ttl, mFolder, _)) <- ordered
        ]

-- | @[[文書タイトル]]@ のターゲットタイトルをクライアント保持中の稼働中文書から解決する (M67 Phase 3)。
-- サーバ側 SQLite の @lower(trim(title))@ と同一の 'normalizeDocLinkTitle' で照合し、
-- 同名文書が複数ある場合は更新日時降順・文書 ID 昇順で一意に選択する。
resolveWikiLinkTitleInState :: ClientState -> Text -> Maybe DocumentId
resolveWikiLinkTitleInState state rawTitle =
    let targetNorm :: Text
        targetNorm = normalizeDocLinkTitle rawTitle
    in  if Txt.null targetNorm
            then Nothing
            else
                let matches :: [(DocumentId, UTCTime)]
                    matches =
                        [ (did, updAt)
                        | (did, (ttl, _, updAt)) <- Map.toList (collectActiveLinkSummaryMap state)
                        , normalizeDocLinkTitle ttl == targetNorm
                        ]
                in  case sortOn (\ (did, updAt) -> (Down updAt, did)) matches of
                        ((bestId, _) : _) -> Just bestId
                        []                -> Nothing

-- | オフライン時・ローカル仮文書向けに、クライアントのメモリ上キャッシュ文書と未同期保存キューから
-- 対象文書へのバックリンク一覧を純粋に算出する (M67 Phase 3)。
computeOfflineBacklinksForState :: Document -> ClientState -> BacklinksResponse
computeOfflineBacklinksForState targetDoc state = case currentUserId state of
    Nothing  -> BacklinksResponse { backlinks = [], total = zeroNonNegativeInt }
    Just uid ->
        let cachedOwned :: [Document]
            cachedOwned =
                [ cd.document
                | cd <- Map.elems state.cachedDocuments
                , cd.ownerId == uid
                ]

            mergedDocs :: [Document]
            mergedDocs = applyPendingSavesToBulkDocs uid state.pendingSaves cachedOwned
        in  computeOfflineBacklinks targetDoc.id targetDoc.title mergedDocs

-- | ドラフトセンターに表示する未保存ローカルドラフト一覧を全フォルダ横断で収集する (M68 Phase 2)。
-- 現在編集中の文書に未保存変更があり IndexedDB デバウンス前（'storedDrafts' 未反映）の場合も漏れなく含め、
-- 更新日時降順で返す。各タプルは @(文書ID, ドラフト, 現在選択中文書か)@。
collectDraftCenterStoredDrafts :: ClientState -> [(DocumentId, StoredDraft, Bool)]
collectDraftCenterStoredDrafts state =
    let mSelectedId :: Maybe DocumentId
        mSelectedId = fmap (.id) state.selectedDocument

        baseMap :: Map DocumentId StoredDraft
        baseMap =
            let withLive :: Map DocumentId StoredDraft
                withLive = case (currentUserId state, state.selectedDocument) of
                    (Just uid, Just doc) | not (isTrashed doc) && isCurrentDocumentDirty state ->
                        let liveDraft :: StoredDraft
                            liveDraft = case Map.lookup doc.id state.storedDrafts of
                                Just prev -> toStoredDraft uid doc state.draft prev.savedAt
                                Nothing   -> toStoredDraft uid doc state.draft doc.updatedAt
                        in  Map.insert doc.id liveDraft state.storedDrafts
                    _ -> state.storedDrafts
            in  Map.difference withLive state.orphanedDrafts

        ordered :: [(DocumentId, StoredDraft)]
        ordered = sortOn (\ (did, sd) -> (Down sd.savedAt, toText did)) (Map.toList baseMap)
    in  [ (did, sd, mSelectedId == Just did)
        | (did, sd) <- ordered
        ]

-- | ドラフトセンターで注意・確認対象となる全項目（未保存ドラフト・孤立ドラフト・未同期キュー・競合）の総件数を返す (M68 Phase 2)。
countDraftCenterItems :: ClientState -> Int
countDraftCenterItems state =
    length (collectDraftCenterStoredDrafts state)
        + Map.size state.orphanedDrafts
        + Map.size state.pendingSaves
        + Map.size state.syncConflicts

-- | 3-way マージセッションの現在の選択状態からマージ結果全文と未解決競合件数を生成する (M68 Phase 2)。
-- 未解決の競合ブロックが残っている場合は、事前差分確認用に競合マーカーで仮展開する。
buildMergedPreviewText :: Text -> Text -> MergeSession -> (Text, Int)
buildMergedPreviewText oursLabel theirsLabel ms =
    let stepRegion :: MergeRegion -> (Text, Int)
        stepRegion (MergeClean ls) = (Txt.concat ls, 0)
        stepRegion (MergeConflict cb) = case Map.lookup cb.conflictIndex ms.choices of
            Just choice -> (resolveConflictBlock choice cb, 0)
            Nothing     ->
                let marker :: Text
                    marker =
                        "<<<<<<< " <> oursLabel <> "\n"
                            <> Txt.concat cb.oursLines
                            <> "=======\n"
                            <> Txt.concat cb.theirsLines
                            <> ">>>>>>> " <> theirsLabel <> "\n"
                in  (marker, 1)

        parts :: [(Text, Int)]
        parts = map stepRegion ms.mergeOutcome.regions
    in  (Txt.concat (map fst parts), sum (map snd parts))

-- | 3-way マージ結果全文と基準版（サーバ最新版または共通祖先 Base）の事前差分プレビューを算出する (M68 Phase 2)。
buildMergePreviewDiff :: Text -> Text -> MergeSession -> (ParsedDiff, Int, Int, Int)
buildMergePreviewDiff oursLabel theirsLabel ms =
    let (mergedTxt, unresolvedCnt) = buildMergedPreviewText oursLabel theirsLabel ms

        baselineTxt :: Text
        baselineTxt = case ms.previewBaseline of
            MergePreviewVsServer -> toText ms.serverDocument.body
            MergePreviewVsBase   -> toText ms.baseBody

        parsed :: ParsedDiff
        parsed = generateDiffWithContext defaultContextLines baselineTxt mergedTxt

        (addedCnt, removedCnt) = countParsedDiffLines parsed
    in  (parsed, addedCnt, removedCnt, unresolvedCnt)

-- | 解決済み 3-way マージ結果から別文書新規作成用 'CreateDocumentRequest' を構築する (M68 Phase 2)。
-- 未解決の競合ブロックが残っている場合は 'Left' を返す（呼出元でエラー表示）。
buildMergeSaveAsNewRequest ::
       Text
    -> Text
    -> Text
    -> MergeSession
    -> Either (Either ConflictIndex ValidationError) CreateDocumentRequest
buildMergeSaveAsNewRequest untitledLabel titleSuffix noteSuffix ms =
    case resolveMergeOutcome ms.choices ms.mergeOutcome of
        Left unresolvedIdx -> Left (Left unresolvedIdx)
        Right mergedTxt ->
            case validateDocumentBody (DocumentBody mergedTxt) of
                Left vErr -> Left (Right vErr)
                Right validBody ->
                    let (resolvedTitle, resolvedFormat, resolvedFolder, resolvedTags, _) = resolveMergeMetadata ms

                        rawBase :: Text
                        rawBase =
                            let t = Txt.strip (toText resolvedTitle)
                            in  if Txt.null t then untitledLabel else t

                        safeSuffix :: Text
                        safeSuffix = Txt.take maxDocumentTitleLength titleSuffix

                        maxBaseLen :: Int
                        maxBaseLen = max 0 (maxDocumentTitleLength - Txt.length safeSuffix)

                        candidateTitle :: Text
                        candidateTitle = Txt.take maxBaseLen rawBase <> safeSuffix

                        rawNote :: Text
                        rawNote = Txt.take maxRevisionNoteLength ("r" <> toText ms.serverDocument.revision <> noteSuffix)
                    in  case mkDocumentTitle candidateTitle of
                            Left vErr -> Left (Right vErr)
                            Right newTitle ->
                                Right CreateDocumentRequest
                                    { title         = newTitle
                                    , body          = validBody
                                    , format        = resolvedFormat
                                    , folder        = resolvedFolder
                                    , tags          = resolvedTags
                                    , isPinned      = False
                                    , revisionNote  = either (const Nothing) Just (mkRevisionNote rawNote)
                                    , snapshotLabel = ms.localSave.snapshotLabel
                                    }

-- | 選択中文書 ('selectedDocument') の同一性を O(1) のメタデータ・リビジョン比較のみで判定する (RF-CLH-07)。
-- 最大 5 MiB になり得る本文 ('DocumentBody') の全走査を避けつつ、文書切替・保存・復元・ゴミ箱移動・
-- メタデータ更新に伴うリフレッシュ世代 ('selectedRefreshSeq') インクリメントを漏れなく検知する。
sameSelectedDocumentLightweight :: Maybe Document -> Maybe Document -> Bool
sameSelectedDocumentLightweight Nothing Nothing = True
sameSelectedDocumentLightweight (Just a) (Just b) =
    a.id == b.id
        && a.revision == b.revision
        && a.updatedAt == b.updatedAt
        && a.createdAt == b.createdAt
        && a.title == b.title
        && a.format == b.format
        && a.folder == b.folder
        && a.tags == b.tags
        && a.isPinned == b.isPinned
        && a.deletedAt == b.deletedAt
sameSelectedDocumentLightweight _ _ = False

-- | 'DiffBeforeSaveContext' を差分キャッシュキー用の整数コードへ正規化する。
diffContextCode :: DiffBeforeSaveContext -> Int
diffContextCode (SaveDiffContextLines n) = n
diffContextCode SaveDiffContextFull      = -1

-- | リビジョン詳細「差分」タブ用の軽量キャッシュキーを構築する。
mkRevDetailDiffKey :: ClientState -> RevisionDetail -> DiffRenderKey
mkRevDetailDiffKey state detail =
    let raw :: Text
        raw = toText detail.diff
    in  DiffKeyRevDetail
            state.revisionHistory.documentId
            detail.revision
            state.revisionHistory.detailContextLines
            state.revisionHistory.detailRequestSeq
            (Txt.take 32 raw)
            (Txt.takeEnd 32 raw)
            (effectiveDiffDisplayMode state)
            state.revisionHistory.diffLineLimit

-- | リビジョン履歴「2 版比較」タブ用の軽量キャッシュキーを構築する。
mkRevCompareDiffKey :: ClientState -> RevisionCompareResponse -> DiffRenderKey
mkRevCompareDiffKey state cmp =
    let raw :: Text
        raw = toText cmp.bodyDiff
    in  DiffKeyRevCompare
            state.revisionHistory.documentId
            cmp.fromRevision.revision
            cmp.toRevision.revision
            state.revisionHistory.compareContextLines
            state.revisionHistory.compareRequestSeq
            (Txt.take 32 raw)
            (Txt.takeEnd 32 raw)
            (effectiveDiffDisplayMode state)
            state.revisionHistory.diffLineLimit

-- | リビジョン履歴「編集中と比較」タブ用の軽量キャッシュキーを構築する。
mkRevDraftDiffKey :: ClientState -> DiffRenderKey
mkRevDraftDiffKey state =
    DiffKeyRevDraft
        state.revisionHistory.documentId
        state.revisionHistory.selectedRevision
        (diffContextCode state.revisionHistory.draftDiffContext)
        state.revisionHistory.draftDiffAdded
        state.revisionHistory.draftDiffRemoved
        state.viewCache.vcDraftBodySeq
        (effectiveDiffDisplayMode state)
        state.revisionHistory.diffLineLimit

-- | 保存前差分確認モーダル用の軽量キャッシュキーを構築する。
mkSaveDiffKey :: ClientState -> DiffRenderKey
mkSaveDiffKey state =
    DiffKeySaveDiff
        (fmap (.id) state.selectedDocument)
        (fmap (.revision) state.selectedDocument)
        (diffContextCode state.diffBeforeSave.saveDiffContext)
        state.diffBeforeSave.saveDiffAddedCount
        state.diffBeforeSave.saveDiffRemovedCount
        state.viewCache.vcDraftBodySeq
        (effectiveDiffDisplayMode state)
        state.diffBeforeSave.saveDiffLineLimit

-- | 3-way マージ「結果プレビュー」タブ用の軽量キャッシュキーを構築する。
mkMergePreviewDiffKey :: UiMessages -> ClientState -> MergeSession -> DiffRenderKey
mkMergePreviewDiffKey msgs state mSess =
    DiffKeyMergePreview
        mSess.docId
        mSess.baseRevision
        mSess.serverDocument.revision
        (mSess.previewBaseline == MergePreviewVsBase)
        mSess.choices
        msgs.mergeLabelOurs
        msgs.mergeLabelTheirs
        (effectiveDiffDisplayMode state)
        mSess.previewDiffLineLimit

-- | 生の Unified Diff テキストからパースおよび文字単位インライン差分済みの描画データを算出する。
computeUnifiedDiffRendered :: DiffDisplayMode -> Int -> UnifiedDiff -> DiffRenderedContent
computeUnifiedDiffRendered effMode lineLimit diff
    | Txt.null (toText diff) = DiffRenderedEmpty
    | otherwise = case parseUnifiedDiff diff of
        Left _       -> DiffRenderedRaw (Txt.take defaultRevBodyDisplayLimit (toText diff))
        Right parsed -> computeParsedDiffRendered effMode lineLimit parsed

-- | パース済み 'ParsedDiff' から Unified / Side-by-Side 描画用ハンクと省略フラグを算出する。
computeParsedDiffRendered :: DiffDisplayMode -> Int -> ParsedDiff -> DiffRenderedContent
computeParsedDiffRendered effMode lineLimit parsed
    | null parsed.hunks = DiffRenderedEmpty
    | otherwise = case effMode of
        DiffModeUnified ->
            let (uHunks, trunc) = buildUnifiedDiffView lineLimit parsed
            in  DiffRenderedUnified uHunks trunc
        DiffModeSideBySide ->
            let (sHunks, trunc) = buildSideBySideDiffView lineLimit parsed
            in  DiffRenderedSideBySide sHunks trunc

-- | 形式変換エクスポートモーダル表示中のみ、変換結果とサイト別警告を状態キャッシュへ同期する (RF-CLH-07)。
syncExportModalCache :: ClientState -> ClientState
syncExportModalCache state = case (state.exportModalOpen, state.selectedDocument) of
    (True, Just doc) ->
        let gfmBreaks :: Bool
            gfmBreaks = state.displaySettings.device.markdownGfmBreaks

            docTitle :: Text
            docTitle = state.draft.titleInput

            docFmt :: DocumentFormat
            docFmt = state.draft.format

            opts :: ExportConversionOptions
            opts = state.exportOptions

            bodySeq :: Int
            bodySeq = state.viewCache.vcDraftBodySeq

            isFresh :: Bool
            isFresh = case state.viewCache.vcExportModal of
                Just cached ->
                    cached.emcDocId == doc.id
                        && cached.emcDraftBodySeq == bodySeq
                        && cached.emcGfmBreaks == gfmBreaks
                        && cached.emcTitle == docTitle
                        && cached.emcFormat == docFmt
                        && cached.emcOptions == opts
                Nothing -> False
        in  if isFresh
                then state
                else
                    let spec :: ExportSpec
                        spec = buildConvertedExportSpecWithGfmBreaks gfmBreaks docTitle state.draft.body docFmt opts

                        warnings :: [ExportSiteWarningKind]
                        warnings = collectExportSiteWarnings opts.target spec.content

                        nextCache :: ExportModalCache
                        nextCache = ExportModalCache
                            { emcDocId        = doc.id
                            , emcDraftBodySeq = bodySeq
                            , emcGfmBreaks    = gfmBreaks
                            , emcTitle        = docTitle
                            , emcFormat       = docFmt
                            , emcOptions      = opts
                            , emcSpec         = spec
                            , emcSiteWarnings = warnings
                            }
                    in  state { viewCache = state.viewCache { vcExportModal = Just nextCache } }
    _ ->
        if isNothing state.viewCache.vcExportModal
            then state
            else state { viewCache = state.viewCache { vcExportModal = Nothing } }

-- | 形式変換エクスポートモーダル描画用の変換結果と警告一覧をキャッシュ優先で解決する。
-- キャッシュ未構築の純粋 View テスト等では安全にオンデマンド算出へフォールバックする。
resolveExportModalResult ::
       ClientState
    -> Text
    -> DocumentBody
    -> DocumentFormat
    -> Bool
    -> ExportConversionOptions
    -> (ExportSpec, [ExportSiteWarningKind])
resolveExportModalResult state docTitle docBody docFmt gfmBreaks opts =
    case (state.selectedDocument, state.viewCache.vcExportModal) of
        (Just doc, Just cached)
            | cached.emcDocId == doc.id
                && cached.emcDraftBodySeq == state.viewCache.vcDraftBodySeq
                && cached.emcGfmBreaks == gfmBreaks
                && cached.emcTitle == docTitle
                && cached.emcFormat == docFmt
                && cached.emcOptions == opts ->
                (cached.emcSpec, cached.emcSiteWarnings)
        _ ->
            let spec :: ExportSpec
                spec = buildConvertedExportSpecWithGfmBreaks gfmBreaks docTitle docBody docFmt opts
            in  (spec, collectExportSiteWarnings opts.target spec.content)

backupPlanSourceKey :: BackupZipModalState -> Maybe BackupPlanSourceKey
backupPlanSourceKey bz = case (bz.parsedBundle, bz.parsedZipArchive) of
    (Just bundle, _) ->
        let entryKeys :: [(DocumentTitle, Maybe FolderPath, DocumentFormat)]
            entryKeys = map (\ e -> (e.title, e.folder, e.format)) bundle.validEntries
        in  Just (BackupSourceBundle bundle.exportedAt bundle.totalCount (length bundle.validEntries) (length bundle.entryIssues) bundle.trashedCount bundle.totalRevisionCount entryKeys)
    (_, Just archive) ->
        Just (BackupSourceZip archive.zipHandle archive.zipTotalCount (length archive.zipValidCandidates) (length archive.zipEntryIssues))
    (Nothing, Nothing) ->
        Nothing

computeBackupPlanStats :: ClientState -> Maybe (Int, Int, Int, Int, [BackupEntryIssue])
computeBackupPlanStats state =
    let bz :: BackupZipModalState
        bz = state.backupZip

        existing :: [DocumentSummary]
        existing = fromMaybe state.documentSummaries bz.existingSummaries
    in  case (bz.parsedBundle, bz.parsedZipArchive) of
            (Just bundle, _) ->
                let plan :: BackupRestorePlan
                    plan = planBackupRestore bz.conflictPolicy existing bundle
                in  Just
                        ( bundle.totalCount
                        , length bundle.validEntries
                        , length plan.entriesToImport
                        , plan.skippedCount
                        , bundle.entryIssues
                        )
            (_, Just archive) ->
                let zipPlan :: ZipImportPlan
                    zipPlan = planZipImport bz.conflictPolicy existing archive
                in  Just
                        ( archive.zipTotalCount
                        , length archive.zipValidCandidates
                        , length zipPlan.zipEntriesToImport
                        , zipPlan.zipSkippedCount
                        , archive.zipEntryIssues
                        )
            (Nothing, Nothing) -> Nothing

-- | バックアップ／ZIP モーダル表示中のみ、復元プレビュー計画を状態キャッシュへ同期する (RF-CLH-07)。
-- 復元ループ実行中 (@isRestoring == True@) は復元開始前の計画スナップショットを凍結保持し、
-- 1 件ごとの進捗更新に伴う再計算を抑止する。
syncBackupPlanCache :: ClientState -> ClientState
syncBackupPlanCache state
    | not state.backupZip.backupModalOpen =
        if isNothing state.viewCache.vcBackupPlan
            then state
            else state { viewCache = state.viewCache { vcBackupPlan = Nothing } }
    | otherwise = case backupPlanSourceKey state.backupZip of
        Nothing ->
            if isNothing state.viewCache.vcBackupPlan
                then state
                else state { viewCache = state.viewCache { vcBackupPlan = Nothing } }
        Just srcKey ->
            let bz :: BackupZipModalState
                bz = state.backupZip

                fromModal :: Bool
                fromModal = isJust bz.existingSummaries

                existing :: [DocumentSummary]
                existing = fromMaybe state.documentSummaries bz.existingSummaries
            in  case state.viewCache.vcBackupPlan of
                    Just cached
                        | bz.isRestoring
                            && cached.bpcPolicy == bz.conflictPolicy
                            && cached.bpcSourceKey == srcKey
                            && cached.bpcFileName == bz.selectedFileName ->
                            if cached.bpcFrozenForRestore
                                then state
                                else state { viewCache = state.viewCache { vcBackupPlan = Just cached { bpcFrozenForRestore = True } } }
                    _ ->
                        let existingSig :: [(DocumentId, DocumentTitle, Maybe FolderPath, DocumentFormat, Bool)]
                            existingSig = map (\ s -> (s.id, s.title, s.folder, s.format, isSummaryTrashed s)) existing

                            isFresh :: Bool
                            isFresh = case state.viewCache.vcBackupPlan of
                                Just cached ->
                                    not cached.bpcFrozenForRestore
                                        && cached.bpcPolicy == bz.conflictPolicy
                                        && cached.bpcSourceKey == srcKey
                                        && cached.bpcFileName == bz.selectedFileName
                                        && cached.bpcExistingFromModal == fromModal
                                        && cached.bpcExistingSig == existingSig
                                Nothing -> False
                        in  if isFresh
                                then state
                                else case computeBackupPlanStats state of
                                    Nothing -> state { viewCache = state.viewCache { vcBackupPlan = Nothing } }
                                    Just stats ->
                                        let nextCache :: BackupPlanCache
                                            nextCache = BackupPlanCache
                                                { bpcPolicy            = bz.conflictPolicy
                                                , bpcSourceKey         = srcKey
                                                , bpcFileName          = bz.selectedFileName
                                                , bpcExistingFromModal = fromModal
                                                , bpcExistingSig       = existingSig
                                                , bpcFrozenForRestore  = bz.isRestoring
                                                , bpcStats             = stats
                                                }
                                        in  state { viewCache = state.viewCache { vcBackupPlan = Just nextCache } }

-- | バックアップ／ZIP モーダルの復元プレビュー集計をキャッシュ優先で解決する。
resolveBackupPlanStats :: ClientState -> Maybe (Int, Int, Int, Int, [BackupEntryIssue])
resolveBackupPlanStats state =
    let bz :: BackupZipModalState
        bz = state.backupZip
    in  case (backupPlanSourceKey bz, state.viewCache.vcBackupPlan) of
            (Just srcKey, Just cached)
                | cached.bpcPolicy == bz.conflictPolicy
                    && cached.bpcSourceKey == srcKey
                    && cached.bpcFileName == bz.selectedFileName
                    && (bz.isRestoring && cached.bpcFrozenForRestore
                        || (not bz.isRestoring
                            && not cached.bpcFrozenForRestore
                            && cached.bpcExistingFromModal == isJust bz.existingSummaries)) ->
                    Just cached.bpcStats
            _ -> computeBackupPlanStats state

-- | 3-way マージモーダルの「結果プレビュー」タブ表示中のみ、Myers 差分を状態キャッシュへ同期する (RF-CLH-07)。
syncMergePreviewCache :: UiMessages -> ClientState -> ClientState
syncMergePreviewCache msgs state = case state.conflictMerge of
    Just (MergeReady mSess) | mSess.mergeViewTab == MergeTabPreview ->
        let vsBase :: Bool
            vsBase = mSess.previewBaseline == MergePreviewVsBase

            isFresh :: Bool
            isFresh = case state.viewCache.vcMergePreview of
                Just cached ->
                    cached.mpcDocId == mSess.docId
                        && cached.mpcBaseRevision == mSess.baseRevision
                        && cached.mpcServerRevision == mSess.serverDocument.revision
                        && cached.mpcVsBase == vsBase
                        && cached.mpcChoices == mSess.choices
                        && cached.mpcOursLabel == msgs.mergeLabelOurs
                        && cached.mpcTheirsLabel == msgs.mergeLabelTheirs
                Nothing -> False
        in  if isFresh
                then state
                else
                    let (parsed, addedCnt, removedCnt, unresolvedCnt) =
                            buildMergePreviewDiff msgs.mergeLabelOurs msgs.mergeLabelTheirs mSess

                        nextCache :: MergePreviewCache
                        nextCache = MergePreviewCache
                            { mpcDocId          = mSess.docId
                            , mpcBaseRevision   = mSess.baseRevision
                            , mpcServerRevision = mSess.serverDocument.revision
                            , mpcVsBase         = vsBase
                            , mpcChoices        = mSess.choices
                            , mpcOursLabel      = msgs.mergeLabelOurs
                            , mpcTheirsLabel    = msgs.mergeLabelTheirs
                            , mpcParsedDiff     = parsed
                            , mpcAddedCount     = addedCnt
                            , mpcRemovedCount   = removedCnt
                            , mpcUnresolved     = unresolvedCnt
                            }
                    in  state { viewCache = state.viewCache { vcMergePreview = Just nextCache } }
    _ ->
        if isNothing state.viewCache.vcMergePreview
            then state
            else state { viewCache = state.viewCache { vcMergePreview = Nothing } }

-- | 3-way マージ結果プレビューの Myers 差分をキャッシュ優先で解決する。
resolveMergePreviewDiff :: UiMessages -> ClientState -> MergeSession -> (ParsedDiff, Int, Int, Int)
resolveMergePreviewDiff msgs state mSess =
    let vsBase :: Bool
        vsBase = mSess.previewBaseline == MergePreviewVsBase
    in  case state.viewCache.vcMergePreview of
            Just cached
                | cached.mpcDocId == mSess.docId
                    && cached.mpcBaseRevision == mSess.baseRevision
                    && cached.mpcServerRevision == mSess.serverDocument.revision
                    && cached.mpcVsBase == vsBase
                    && cached.mpcChoices == mSess.choices
                    && cached.mpcOursLabel == msgs.mergeLabelOurs
                    && cached.mpcTheirsLabel == msgs.mergeLabelTheirs ->
                    (cached.mpcParsedDiff, cached.mpcAddedCount, cached.mpcRemovedCount, cached.mpcUnresolved)
            _ ->
                buildMergePreviewDiff msgs.mergeLabelOurs msgs.mergeLabelTheirs mSess

parsePublicShareDocument ::
       PublicSharedDocument
    -> ([LocatedMarkdownBlock], [OutlineHeading], Map (Maybe Text, Text) [(CodeTokenKind, Text)])
parsePublicShareDocument doc =
    let bodyRaw :: Text
        bodyRaw = toText doc.body
    in  case doc.format of
            FormatMarkdown ->
                let blocks :: [LocatedMarkdownBlock]
                    blocks = parseMarkdownLocated bodyRaw
                in  (blocks, extractOutlineHeadings blocks, pretokenizeCodeBlocks blocks)
            FormatPlainText ->
                (parsePlainTextLocated bodyRaw, [], Map.empty)

-- | 公開共有閲覧ルート (@/shared/\<token\>@) の Markdown AST・見出し・コードハイライトをキャッシュ同期する (RF-CLH-07)。
syncPublicShareCache :: ClientState -> ClientState
syncPublicShareCache state = case state.publicShareView of
    Just pv | Just doc <- pv.pubShareDocument ->
        let isFresh :: Bool
            isFresh = case state.viewCache.vcPublicShare of
                Just cached ->
                    cached.psrcToken == pv.pubShareToken
                        && cached.psrcFetchSeq == pv.pubShareFetchSeq
                        && cached.psrcUpdatedAt == doc.updatedAt
                        && cached.psrcFormat == doc.format
                Nothing -> False
        in  if isFresh
                then state
                else
                    let (blocks, headings, codeTokens) = parsePublicShareDocument doc
                        nextCache :: PublicShareRenderCache
                        nextCache = PublicShareRenderCache
                            { psrcToken      = pv.pubShareToken
                            , psrcFetchSeq   = pv.pubShareFetchSeq
                            , psrcUpdatedAt  = doc.updatedAt
                            , psrcFormat     = doc.format
                            , psrcBlocks     = blocks
                            , psrcHeadings   = headings
                            , psrcCodeTokens = codeTokens
                            }
                    in  state { viewCache = state.viewCache { vcPublicShare = Just nextCache } }
    _ ->
        if isNothing state.viewCache.vcPublicShare
            then state
            else state { viewCache = state.viewCache { vcPublicShare = Nothing } }

-- | 公開共有文書のパース済み AST・見出し一覧・コードハイライトトークンをキャッシュ優先で解決する。
resolvePublicShareRender ::
       ClientState
    -> PublicShareViewState
    -> PublicSharedDocument
    -> ([LocatedMarkdownBlock], [OutlineHeading], Map (Maybe Text, Text) [(CodeTokenKind, Text)])
resolvePublicShareRender state pv doc = case state.viewCache.vcPublicShare of
    Just cached
        | cached.psrcToken == pv.pubShareToken
            && cached.psrcFetchSeq == pv.pubShareFetchSeq
            && cached.psrcUpdatedAt == doc.updatedAt
            && cached.psrcFormat == doc.format ->
            (cached.psrcBlocks, cached.psrcHeadings, cached.psrcCodeTokens)
    _ -> parsePublicShareDocument doc

-- | 表示中の差分ビュー（履歴詳細・2 版比較・ドラフト比較・保存前差分・3-way マージプレビュー）の
-- パース結果および文字単位インライン差分ハンクをスロット別キャッシュへ同期する (RF-CLH-07)。
-- 非表示になったスロットは即座に削除してメモリ残留を防ぐ。
syncDiffRenderCache :: UiMessages -> ClientState -> ClientState
syncDiffRenderCache msgs state =
    let prevMap :: Map DiffRenderSlot DiffRenderCache
        prevMap = state.viewCache.vcDiffRender

        effMode :: DiffDisplayMode
        effMode = effectiveDiffDisplayMode state

        rh :: RevisionHistoryState
        rh = state.revisionHistory

        reuseOrCompute ::
               DiffRenderSlot
            -> DiffRenderKey
            -> DiffRenderedContent
            -> (Map DiffRenderSlot DiffRenderCache, Bool)
            -> (Map DiffRenderSlot DiffRenderCache, Bool)
        reuseOrCompute slot key computed (!acc, !changed) = case Map.lookup slot prevMap of
            Just existing | existing.drcKey == key ->
                (Map.insert slot existing acc, changed)
            _ ->
                (Map.insert slot (DiffRenderCache key computed) acc, True)

        s1 :: (Map DiffRenderSlot DiffRenderCache, Bool)
        s1 = case (rh.isHistoryOpen && rh.activeTab == RevTabDiff, rh.revisionDetail) of
            (True, Just detail) ->
                let key :: DiffRenderKey
                    key = mkRevDetailDiffKey state detail
                in  reuseOrCompute DiffSlotRevDetail key (computeUnifiedDiffRendered effMode rh.diffLineLimit detail.diff) (Map.empty, False)
            _ -> (Map.empty, False)

        s2 :: (Map DiffRenderSlot DiffRenderCache, Bool)
        s2 = case (rh.isHistoryOpen && rh.activeTab == RevTabCompare, rh.compareResult) of
            (True, Just cmp) ->
                let key :: DiffRenderKey
                    key = mkRevCompareDiffKey state cmp
                in  reuseOrCompute DiffSlotRevCompare key (computeUnifiedDiffRendered effMode rh.diffLineLimit cmp.bodyDiff) s1
            _ -> s1

        s3 :: (Map DiffRenderSlot DiffRenderCache, Bool)
        s3
            | rh.isHistoryOpen && rh.activeTab == RevTabDraftDiff && isJust rh.revisionDetail =
                let key :: DiffRenderKey
                    key = mkRevDraftDiffKey state
                in  reuseOrCompute DiffSlotRevDraft key (computeParsedDiffRendered effMode rh.diffLineLimit rh.draftDiffParsed) s2
            | otherwise = s2

        s4 :: (Map DiffRenderSlot DiffRenderCache, Bool)
        s4
            | state.diffBeforeSave.diffModalOpen && isJust state.selectedDocument =
                let key :: DiffRenderKey
                    key = mkSaveDiffKey state
                in  reuseOrCompute DiffSlotSaveDiff key (computeParsedDiffRendered effMode state.diffBeforeSave.saveDiffLineLimit state.diffBeforeSave.saveDiffParsed) s3
            | otherwise = s3

        (m5, anyChanged) = case state.conflictMerge of
            Just (MergeReady mSess) | mSess.mergeViewTab == MergeTabPreview ->
                let key :: DiffRenderKey
                    key = mkMergePreviewDiffKey msgs state mSess

                    (parsed, _, _, _) = resolveMergePreviewDiff msgs state mSess
                in  reuseOrCompute DiffSlotMergePreview key (computeParsedDiffRendered effMode mSess.previewDiffLineLimit parsed) s4
            _ -> s4
    in  if not anyChanged && Map.size m5 == Map.size prevMap
            then state
            else state { viewCache = state.viewCache { vcDiffRender = m5 } }

-- | 指定スロット・キーの差分描画データをキャッシュから O(1) で取得し、未キャッシュ時はフォールバックを評価する。
resolveDiffRenderedContent ::
       DiffRenderSlot
    -> DiffRenderKey
    -> ClientState
    -> DiffRenderedContent
    -> DiffRenderedContent
resolveDiffRenderedContent slot key state fallback =
    case Map.lookup slot state.viewCache.vcDiffRender of
        Just cached | cached.drcKey == key -> cached.drcContent
        _                                  -> fallback

formatSummaryRowTimestamp :: Int -> Text -> DocumentSummary -> Text
formatSummaryRowTimestamp tzOffset delPrefix summary = case summary.deletedAt of
    Just delAt -> delPrefix <> formatLocalTimestamp tzOffset delAt
    Nothing    -> formatLocalTimestamp tzOffset summary.updatedAt

-- | 文書一覧サマリ行のローカルタイムスタンプ整形結果を差分再利用付きでキャッシュ同期する (RF-CLH-07)。
-- タイムゾーンと削除日時接頭辞が変化していない場合、@(updatedAt, deletedAt)@ が一致する行は
-- 'formatLocalTimestamp' を再実行せず既存文字列をそのまま引き継ぐ。
syncDocTimestampsCache :: UiMessages -> ClientState -> ClientState
syncDocTimestampsCache msgs state =
    let tzOffset :: Int
        tzOffset = state.tzOffsetMinutes

        delPrefix :: Text
        delPrefix = msgs.organizeUi.docDeletedAtPrefix

        prev :: DocTimestampsCache
        prev = state.viewCache.vcDocTimestamps

        canReusePrev :: Bool
        canReusePrev = prev.dtcTzOffset == tzOffset && prev.dtcDeletedPrefix == delPrefix

        stepEntry ::
               (Map DocumentId (UTCTime, Maybe UTCTime, Text), Bool)
            -> DocumentSummary
            -> (Map DocumentId (UTCTime, Maybe UTCTime, Text), Bool)
        stepEntry (!acc, !changed) sm =
            case if canReusePrev then Map.lookup sm.id prev.dtcEntries else Nothing of
                Just entry@(prevUpd, prevDel, _)
                    | prevUpd == sm.updatedAt && prevDel == sm.deletedAt ->
                        (Map.insert sm.id entry acc, changed)
                _ ->
                    let formatted :: Text
                        formatted = formatSummaryRowTimestamp tzOffset delPrefix sm
                    in  (Map.insert sm.id (sm.updatedAt, sm.deletedAt, formatted) acc, True)

        (nextEntries, anyRecomputed) = foldl' stepEntry (Map.empty, False) state.documentSummaries
    in  if canReusePrev && not anyRecomputed && Map.size nextEntries == Map.size prev.dtcEntries
            then state
            else state
                { viewCache = state.viewCache
                    { vcDocTimestamps = DocTimestampsCache
                        { dtcTzOffset      = tzOffset
                        , dtcDeletedPrefix = delPrefix
                        , dtcEntries       = nextEntries
                        }
                    }
                }

-- | 文書一覧行の表示用ローカル日時文字列をキャッシュ優先で解決する。
resolveDocRowTimestamp :: UiMessages -> ClientState -> DocumentSummary -> Text
resolveDocRowTimestamp msgs state summary =
    let cache :: DocTimestampsCache
        cache = state.viewCache.vcDocTimestamps

        delPrefix :: Text
        delPrefix = msgs.organizeUi.docDeletedAtPrefix
    in  if cache.dtcTzOffset == state.tzOffsetMinutes && cache.dtcDeletedPrefix == delPrefix
            then case Map.lookup summary.id cache.dtcEntries of
                Just (updAt, delAt, cachedTxt)
                    | updAt == summary.updatedAt && delAt == summary.deletedAt -> cachedTxt
                _ -> formatSummaryRowTimestamp state.tzOffsetMinutes delPrefix summary
            else formatSummaryRowTimestamp state.tzOffsetMinutes delPrefix summary


