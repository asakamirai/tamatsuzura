{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.BackupExport
    ( handleBackupZipAction
    , handleExportModalAction
    , handleRequestBulkExport
    , handleOfflineBulkExportLoaded
    , handleOfflineBulkExportStreamStarted
    , handleOfflineBulkExportDocLoaded
    , handleOfflineBulkExportDocAppended
    , handleCancelBulkExport
    , handleBulkExportStreamStarted
    , handleBulkExportPageLoaded
    , handleBulkExportDocLoaded
    , handleBulkExportBatchLoaded
    , handleBulkExportDocRevisionsLoaded
    , handleBulkExportDocRevisionDetailLoaded
    , handleBulkExportDocAppended
    , handleBulkExportFinished
    , handleToggleBackupIncludeTrashed
    , handleToggleBackupIncludeRevisions
    , handleOpenBackupZipModal
    , handleCloseBackupZipModal
    , handleSetZipExportScope
    , handleRequestZipExport
    , handleCancelZipExport
    , handleZipExportPageLoaded
    , handleZipExportStreamStarted
    , handleZipExportDocLoaded
    , handleZipExportBatchLoaded
    , handleZipExportDocAppended
    , handleOfflineZipExportLoaded
    , handleOfflineZipExportStreamStarted
    , handleOfflineZipExportDocLoaded
    , handleOfflineZipExportDocAppended
    , handleZipExportFinished
    , handleRequestPickBackupJsonFile
    , handleBackupJsonFilePicked
    , handleBackupOrZipFilePicked
    , handleClearBackupRestoreFile
    , handleSetBackupRestoreConflictPolicy
    , handleBackupRestoreExistingPageLoaded
    , handleBackupRestoreExistingOfflineLoaded
    , handleStartBackupRestore
    , handleCancelBackupRestore
    , handleRestoreItemCompleted
    , handleRestoreOfflineItemSaved
    , handleZipRestoreEntryRead
    , handleMultiImportFinished
    , handleMultiImportFileRead
    , handleMultiImportItemCompleted
    , handleMultiImportOfflineItemSaved
    , handleCancelMultiImport
    , handleToggleImportParseFrontmatter
    , handleFileDropped
    , handleDropImportConfirmed
    , handleExportCurrentDocument
    , handleOpenExportModal
    , handleCloseExportModal
    , handleSetExportTarget
    , handleSetExportBoutenOption
    , handleSetExportHtmlBoutenStyle
    , handleSetExportHtmlWritingDirection
    , handleToggleExportStripMarkdown
    , handleExecuteConvertedExport
    , handleCopyConvertedExport
    , handleConvertedExportCopied
    , handleCopyConvertedRichHtml
    , handleConvertedRichHtmlCopied
    , handleExportFinished
    , handleRequestImportDocument
    , handleImportFilePicked
    , handleOfflineImportCreated
    , handleDocumentImported
    ) where

import           Control.Applicative             ((<|>))
import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Either                     (fromRight, isRight)
import           Data.Foldable                   (for_)
import           Data.Function                   ((&))
import           Data.List                       (sortOn)
import           Data.Map.Strict                 (Map)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClient
    , ApiClientError(..)
    , batchFetchDocuments
    , createDocument
    , getDocument
    , getDocumentRevision
    , isAuthMismatchError
    , isUnauthorizedError
    , listDocumentRevisions
    , listDocuments
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupRestoreConflictPolicy(..)
    , BackupRestorePlan(..)
    , ParsedZipArchive(..)
    , ZipEntrySpec
    , ZipExportScope(..)
    , ZipImportCandidate(..)
    , ZipImportPlan(..)
    , backupEntryToCreateRequest
    , buildCreateRequestFromZipEntry
    , buildParsedZipArchive
    , collectZipDirectoryPaths
    , parseBackupBundleJson
    , planBackupRestore
    , planZipImport
    , prepareZipEntry
    )
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorage(..)
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( BackupOrZipPickResult(..)
    , ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportSpec(..)
    , ExportTarget(..)
    , FileDropEvent(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , ZipEntryReadResult(..)
    , buildConvertedExportSpecWithGfmBreaks
    , buildConvertedRichHtmlPayload
    , buildExportSpec
    , filePickToBackupOrZipPick
    , maxBackupRevisionsPerDoc
    , prepareImportedDocumentRequestWithFrontmatter
    , withImportFileName
    )
import           TamaTsuzura.Client.FolderTree
    ( collectFolderListFromSummaries
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , EditorToolsMessages(..)
    , UiMessages(..)
    , formatApiClientError
    , formatBackupParseError
    , formatFileImportError
    , formatValidationError
    )
import           TamaTsuzura.Client.Markdown     (HtmlBoutenStyle, HtmlWritingDirection)
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , NetworkStatus(..)
    , OfflineDocumentFilter(..)
    , DisplaySettings(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , TabSyncEvent(..)
    , collectCachedTagsByStatus
    , enqueuePendingSave
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , isLocalDocumentId
    , mkLocalDocumentId
    )
import           TamaTsuzura.Client.Routing
    ( AppRoute(..)
    , HistoryMode(..)
    )
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , BatchFetchDocumentsResponse(..)
    , CreateDocumentRequest(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , ListLimit
    , ListOffset
    , defaultDocumentListQuery
    , defaultListLimitValue
    , defaultListOffsetValue
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , CsrfToken
    , UserId
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , isSummaryTrashed
    , isTrashed
    , mkTagSet
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Quantity      (nonNegativeIntValue)
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Search       (ParsedSearchQuery(..), parseSearchQueryText)

import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , BackupZipAction(..)
    , ExportModalAction(..)
    , OfflineSyncAction(..)
    )
import           TamaTsuzura.Client.Ids
    ( BackupRestoreTag
    , BulkExportTag
    , BulkStreamTag
    , ImportSessionTag
    , JsHandle
    , MultiImportTag
    , ReqSeq
    , RestoreExistingTag
    , SessionSeq
    , ZipExportTag
    , ZipReaderTag
    , ZipStreamTag
    , nextReqSeq
    )
import           TamaTsuzura.Client.Logic
    ( applyDocumentCreated
    )
import           TamaTsuzura.Client.State
    ( NoticePersistence(..)
    , ClientEnv(..)
    , AuthState(..)
    , currentAuthSession
    , currentUserProfile
    , currentUserId
    , PendingNavigation(..)
    , FilterState(..)
    , defaultFilterState
    , filterStateToOfflineFilter
    , selectedFolderPath
    , EditorDraft(..)
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , BulkOrganizeState(..)
    , MultiImportState(..)
    , isBackupRestoreQuotaError
    , resetMultiImportState
    , ClientState(..)
    , BulkExportState(..)
    , BulkTrashState(..)
    , BulkExportOnlineStage(..)
    , BulkExportOnlineJob(..)
    , BulkExportOfflineStage(..)
    , BulkExportOfflineJob(..)
    , ZipExportOnlineStage(..)
    , ZipExportOnlineJob(..)
    , ZipExportOfflineStage(..)
    , ZipExportOfflineJob(..)
    , RestoreSource(..)
    , RestoreJobState(..)
    , MultiImportJobState(..)
    , ActiveBatchJob(..)
    , RoutingState(..)
    , QuickPaletteState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( insertCachedDocWithLru
    , filterOfflineSummariesForState
    , isCurrentDocumentDirty
    , isSwrPending
    , findOwnedPendingSave
    , overlayPendingSaveOnDocument
    , pendingSaveToDocument
    , buildListQueryFromFilter
    , setAutoDismissNotice
    , setMaybeNotice
    , hasBlockingModalOpen
    , hasActiveBatchJob
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , setFilterStatus
    )
import           TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , withAuthedApi
    , guardAuthResponse
    , guardProfileAuthResponse
    , cacheDocumentLocally
    , refreshOfflineSummariesInState
    , syncEditorFromCurrentState
    , ensureDocumentsListLoaded
    , ensureFullOfflineStoreLoaded
    )
import           TamaTsuzura.Client.Update.Nav
    ( executeNavigation
    )

-- | 'ToggleBackupIncludeTrashed' アクションを処理する: JSON バックアップへゴミ箱文書を含めるかを切り替える (M68 Phase 2)
handleToggleBackupIncludeTrashed :: Effect () () ClientState ClientAction
handleToggleBackupIncludeTrashed =
    modify $ \ s ->
        if s.bulkExport.isBulkExporting || s.backupZip.isZipExporting || s.backupZip.isRestoring
            then s
            else s { backupZip = s.backupZip { backupIncludeTrashed = not s.backupZip.backupIncludeTrashed } }

-- | 'ToggleBackupIncludeRevisions' アクションを処理する: JSON バックアップへリビジョン履歴を含めるかを切り替える (M68 Phase 2)
handleToggleBackupIncludeRevisions :: Effect () () ClientState ClientAction
handleToggleBackupIncludeRevisions =
    modify $ \ s ->
        if s.bulkExport.isBulkExporting || s.backupZip.isZipExporting || s.backupZip.isRestoring
            then s
            else s { backupZip = s.backupZip { backupIncludeRevisions = not s.backupZip.backupIncludeRevisions } }

-- | 'RequestBulkExport' アクションを処理する: 稼働中文書（またはオプションによりゴミ箱・リビジョン履歴含む）を JSON バックアップとして一括エクスポートする
handleRequestBulkExport :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestBulkExport env = do
    st <- get
    when (not (hasActiveBatchJob st) && not st.isLoggingOut) $ do
        let incTrashed :: Bool
            incTrashed = st.backupZip.backupIncludeTrashed
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                let seqNo :: SessionSeq
                    seqNo = st.authSessionSeq

                    nextExportSeq :: ReqSeq BulkExportTag
                    nextExportSeq = nextReqSeq st.bulkExport.bulkExportSeq

                    incRevs :: Bool
                    incRevs = st.backupZip.backupIncludeRevisions

                    firstQuery :: DocumentListQuery
                    firstQuery = defaultDocumentListQuery
                        { status = if incTrashed then StatusAll else StatusActive
                        , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = defaultListOffsetValue
                        }

                    initJob :: BulkExportOnlineJob
                    initJob = BulkExportOnlineJob
                        { beoJobSeq     = nextExportSeq
                        , beoDoneCount  = 0
                        , beoTotalCount = 0
                        , beoStage      = BulkOnlineCollecting []
                        }
                modify $ \ s -> s
                    { bulkExport = s.bulkExport
                        { isBulkExporting           = True
                        , bulkExportSeq             = nextExportSeq
                        , bulkExportProgress        = Just (0, 0)
                        , bulkExportOptions         = (incTrashed, incRevs)
                        , bulkBatchFetchUnsupported = False
                        }
                    , activeBatchJob     = Just (JobBulkExportOnline initJob)
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                withAuthedApi env (\ api -> BackupZipAct . BulkExportPageLoaded seqNo nextExportSeq <$> listDocuments api firstQuery)
            _ | Just uid <- currentUserId st -> do
                let seqNo :: SessionSeq
                    seqNo = st.authSessionSeq

                    nextExportSeq :: ReqSeq BulkExportTag
                    nextExportSeq = nextReqSeq st.bulkExport.bulkExportSeq

                    initJob :: BulkExportOfflineJob
                    initJob = BulkExportOfflineJob
                        { befJobSeq     = nextExportSeq
                        , befDoneCount  = 0
                        , befTotalCount = 0
                        , befStage      = BulkOfflineLoadingSummaries
                        }
                modify $ \ s -> s
                    { bulkExport = s.bulkExport
                        { isBulkExporting           = True
                        , bulkExportSeq             = nextExportSeq
                        , bulkExportProgress        = Just (0, 0)
                        , bulkExportOptions         = (incTrashed, False)
                        , bulkBatchFetchUnsupported = False
                        }
                    , activeBatchJob     = Just (JobBulkExportOffline initJob)
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                io (BackupZipAct . OfflineBulkExportLoaded seqNo nextExportSeq <$> env.offlineStore.listCachedDocumentSummaries uid)
            _ -> pure ()

-- | 'OfflineBulkExportLoaded' アクションを処理する: オフライン一括エクスポート用のキャッシュサマリ一覧読込結果 (認証世代, 出力世代, 結果)
handleOfflineBulkExportLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text [CachedDocumentSummary]
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportLoaded env seqNo exportSeq eStored = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOffline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.befJobSeq == exportSeq
            , BulkOfflineLoadingSummaries <- job.befStage ->
                case currentUserId st of
                    Nothing -> pure ()
                    Just uid -> case eStored of
                        Left err ->
                            io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                        Right summaries -> do
                            let (incTrashed, _) = st.bulkExport.bulkExportOptions

                                memActiveIds :: Set DocumentId
                                memActiveIds = Set.fromList
                                    [ cd.document.id
                                    | cd <- Map.elems st.cachedDocuments
                                    , cd.ownerId == uid
                                    , incTrashed || not (isTrashed cd.document)
                                    ]

                                storedActiveIds :: Set DocumentId
                                storedActiveIds = Set.fromList
                                    [ cs.summary.id
                                    | cs <- summaries
                                    , cs.ownerId == uid
                                    , incTrashed || isNothing cs.summary.deletedAt
                                    ]

                                cachedIdSet :: Set DocumentId
                                cachedIdSet = Set.union memActiveIds storedActiveIds

                                cachedIds :: [DocumentId]
                                cachedIds = Set.toList cachedIdSet

                                localOnlyPending :: [PendingSyncSave]
                                localOnlyPending =
                                    [ ps
                                    | ps <- Map.elems st.pendingSaves
                                    , ps.ownerId == uid
                                    , not (Set.member ps.docId cachedIdSet)
                                    ]

                                totalCnt :: Int
                                totalCnt = length cachedIds + length localOnlyPending
                            if totalCnt == 0
                                then io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Right 0)))))
                                else do
                                    let nextJob :: BulkExportOfflineJob
                                        nextJob = job
                                            { befTotalCount = totalCnt
                                            , befStage      = BulkOfflineStartingStream cachedIds localOnlyPending
                                            }
                                    modify $ \ s -> s
                                        { bulkExport     = s.bulkExport { bulkExportProgress = Just (0, totalCnt) }
                                        , activeBatchJob = Just (JobBulkExportOffline nextJob)
                                        }
                                    io $ do
                                        now <- env.getCurrentUtcTime
                                        eHandle <- env.fileTransfer.beginBulkExportWithOptions now incTrashed False
                                        pure (BackupZipAct (OfflineBulkExportStreamStarted seqNo exportSeq eHandle))
        _ -> pure ()

-- | 'OfflineBulkExportStreamStarted' アクションを処理する: オフラインストリーミング一括エクスポート開始結果 (認証世代, 出力世代, ハンドル結果)
handleOfflineBulkExportStreamStarted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text (JsHandle BulkStreamTag)
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportStreamStarted env seqNo exportSeq eHandle = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOffline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.befJobSeq == exportSeq
            , BulkOfflineStartingStream cachedIds localOnlyPending <- job.befStage ->
                case eHandle of
                    Left err ->
                        io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                    Right handle -> do
                        let totalCnt :: Int
                            totalCnt = length cachedIds + length localOnlyPending

                            nextJob :: BulkExportOfflineJob
                            nextJob = job
                                { befDoneCount  = 0
                                , befTotalCount = totalCnt
                                }
                        modify (\ s -> s { bulkExport = s.bulkExport { bulkExportHandle = Just handle } })
                        stepOfflineBulkExport env seqNo nextJob handle cachedIds localOnlyPending
        _ -> case eHandle of
            Right h -> io_ (env.fileTransfer.abortBulkExport h)
            Left _  -> pure ()

-- | 'OfflineBulkExportDocLoaded' アクションを処理する: オフライン一括エクスポート用の単一キャッシュ文書読込結果
handleOfflineBulkExportDocLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportDocLoaded env seqNo exportSeq eCached = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOffline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.befJobSeq == exportSeq
            , BulkOfflineStreaming handle (Just targetId) rest localOnlyPending <- job.befStage ->
                case eCached of
                    Left err -> do
                        io_ (env.fileTransfer.abortBulkExport handle)
                        io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                    Right (Just cd) | Just cd.ownerId == currentUserId st && (fst st.bulkExport.bulkExportOptions || not (isTrashed cd.document)) -> do
                        let effectiveDoc :: Document
                            effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                                Just ps -> overlayPendingSaveOnDocument ps cd.document
                                Nothing -> cd.document

                            nextJob :: BulkExportOfflineJob
                            nextJob = job
                                { befDoneCount = job.befDoneCount + 1
                                , befStage     = BulkOfflineStreaming handle Nothing rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobBulkExportOffline nextJob) })
                        io (BackupZipAct . OfflineBulkExportDocAppended seqNo exportSeq <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)
                    Right _ ->
                        -- 削除済みまたはキャッシュ消失済みの場合は総件数から除外して次へ進む
                        stepOfflineBulkExport env seqNo (job { befTotalCount = max job.befDoneCount (job.befTotalCount - 1) }) handle rest localOnlyPending
        _ -> pure ()

-- | 'OfflineBulkExportDocAppended' アクションを処理する: オフライン一括エクスポート用の単一文書ストリーム追記結果
handleOfflineBulkExportDocAppended ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportDocAppended env seqNo exportSeq eAppend = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOffline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.befJobSeq == exportSeq
            , BulkOfflineStreaming handle _ rest localOnlyPending <- job.befStage ->
                case eAppend of
                    Left err -> do
                        io_ (env.fileTransfer.abortBulkExport handle)
                        io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                    Right () ->
                        stepOfflineBulkExport env seqNo job handle rest localOnlyPending
        _ -> pure ()

-- | 'CancelBulkExport' アクションを処理する: 実行中の一括エクスポートをキャンセルする
handleCancelBulkExport :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelBulkExport env = do
    st <- get
    when st.bulkExport.isBulkExporting $ do
        modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkExportCancelled s
            { bulkExport = s.bulkExport
                { isBulkExporting    = False
                , bulkExportSeq      = nextReqSeq s.bulkExport.bulkExportSeq
                , bulkExportProgress = Nothing
                , bulkExportHandle   = Nothing
                , bulkExportOptions  = (False, False)
                }
            , activeBatchJob = case s.activeBatchJob of
                Just JobBulkExportOnline{}  -> Nothing
                Just JobBulkExportOffline{} -> Nothing
                other                       -> other
            }
        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExport.bulkExportHandle

-- | 'BulkExportStreamStarted' アクションを処理する: ストリーミング一括エクスポート開始結果 (認証世代, 出力世代, ハンドル結果)
handleBulkExportStreamStarted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text (JsHandle BulkStreamTag)
    -> Effect () () ClientState ClientAction
handleBulkExportStreamStarted env seqNo exportSeq eHandle = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOnline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.beoJobSeq == exportSeq
            , BulkOnlineStartingStream deduped localOnlyPending <- job.beoStage ->
                case eHandle of
                    Left err ->
                        io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                    Right handle -> do
                        let totalCnt :: Int
                            totalCnt = length deduped + length localOnlyPending

                            nextJob :: BulkExportOnlineJob
                            nextJob = job
                                { beoDoneCount  = 0
                                , beoTotalCount = totalCnt
                                }
                        modify (\ s -> s { bulkExport = s.bulkExport { bulkExportHandle = Just handle } })
                        stepBulkExportBodyFetch env seqNo nextJob handle deduped localOnlyPending
        _ -> case eHandle of
            Right h -> io_ (env.fileTransfer.abortBulkExport h)
            Left _  -> pure ()

-- | 'BulkExportPageLoaded' アクションを処理する: 一括エクスポート用の文書一覧ページ取得結果 (認証世代, 出力世代, 結果)
handleBulkExportPageLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleBulkExportPageLoaded env seqNo exportSeq ePage =
    guardAuthResponse env seqNo ePage $ do
        st <- get
        case st.activeBatchJob of
            Just (JobBulkExportOnline job)
                | st.bulkExport.isBulkExporting
                , st.bulkExport.bulkExportSeq == exportSeq
                , job.beoJobSeq == exportSeq
                , BulkOnlineCollecting accSummaries <- job.beoStage ->
                    case ePage of
                        Left apiErr ->
                            modify $ \ s -> s
                                { bulkExport = s.bulkExport
                                    { isBulkExporting    = False
                                    , bulkExportProgress = Nothing
                                    , bulkExportHandle   = Nothing
                                    , bulkExportOptions  = (False, False)
                                    }
                                , activeBatchJob     = Nothing
                                , lastError          = Just (formatApiClientError env.messages apiErr)
                                }
                        Right page ->
                            let merged :: [DocumentSummary]
                                merged = accSummaries <> page.documents

                                nextOff :: Int
                                nextOff = length merged

                                (incTrashed, _) = st.bulkExport.bulkExportOptions
                            in  if not (null page.documents) && nextOff < nonNegativeIntValue page.total
                                    then case mkListOffset nextOff of
                                        Left _ -> startBulkExportBodyFetch env seqNo job merged
                                        Right off -> do
                                            let nextQuery :: DocumentListQuery
                                                nextQuery = defaultDocumentListQuery
                                                    { status = if incTrashed then StatusAll else StatusActive
                                                    , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                                                    , offset = off
                                                    }
                                            modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline job { beoStage = BulkOnlineCollecting merged }) })
                                            withAuthedApi env (\ api -> BackupZipAct . BulkExportPageLoaded seqNo exportSeq <$> listDocuments api nextQuery)
                                    else startBulkExportBodyFetch env seqNo job merged
            _ -> pure ()

-- | 'BulkExportDocLoaded' アクションを処理する: 一括エクスポート用の単一文書本文取得結果 (認証世代, 出力世代, 結果)
handleBulkExportDocLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleBulkExportDocLoaded env seqNo exportSeq eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        case st.activeBatchJob of
            Just (JobBulkExportOnline job)
                | st.bulkExport.isBulkExporting
                , st.bulkExport.bulkExportSeq == exportSeq
                , job.beoJobSeq == exportSeq
                , BulkOnlineStreaming handle remaining localOnlyPending <- job.beoStage ->
                    case eDoc of
                        Left apiErr -> do
                            modify $ \ s -> s
                                { bulkExport = s.bulkExport
                                    { isBulkExporting    = False
                                    , bulkExportProgress = Nothing
                                    , bulkExportHandle   = Nothing
                                    , bulkExportOptions  = (False, False)
                                    }
                                , activeBatchJob     = Nothing
                                , lastError          = Just (formatApiClientError env.messages apiErr)
                                }
                            io_ (env.fileTransfer.abortBulkExport handle)
                        Right doc -> do
                            let uidMay :: Maybe UserId
                                uidMay = currentUserId st

                                effectiveDoc :: Document
                                effectiveDoc = case uidMay >>= \ uid -> findOwnedPendingSave uid doc.id st.pendingSaves of
                                    Just ps -> overlayPendingSaveOnDocument ps doc
                                    Nothing -> doc
                            appendOrFetchBulkExportRevisions env seqNo job handle remaining localOnlyPending effectiveDoc
            _ -> pure ()

-- | 'BulkExportBatchLoaded' アクションを処理する: 一括エクスポート用の複数文書一括取得結果 (M77 RF-API-04)。
-- 取得できた文書を逐次ストリームへ追記し、@missing_ids@ は安全にスキップ、@truncated_ids@ は次チャンクへ再投入する。
-- 旧サーバ (404) のみ単一 @GET /api/documents/{id}@ へ自動フォールバックする。
handleBulkExportBatchLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either ApiClientError BatchFetchDocumentsResponse
    -> Effect () () ClientState ClientAction
handleBulkExportBatchLoaded env seqNo exportSeq eBatch =
    guardAuthResponse env seqNo eBatch $ do
        st <- get
        case st.activeBatchJob of
            Just (JobBulkExportOnline job)
                | st.bulkExport.isBulkExporting
                , st.bulkExport.bulkExportSeq == exportSeq
                , job.beoJobSeq == exportSeq
                , BulkOnlineBatchFetching handle batchTargets afterBatch localOnlyPending <- job.beoStage ->
                    case eBatch of
                        Left apiErr
                            | isBatchFetchNotFoundError apiErr
                            , firstSum : restTargets <- batchTargets -> do
                                modify $ \ s -> s
                                    { bulkExport = s.bulkExport
                                        { bulkBatchFetchUnsupported = True
                                        }
                                    , activeBatchJob = Just (JobBulkExportOnline job { beoStage = BulkOnlineStreaming handle (restTargets <> afterBatch) localOnlyPending })
                                    }
                                withAuthedApi env $ \ api ->
                                    BackupZipAct . BulkExportDocLoaded seqNo exportSeq
                                        <$> getDocument api firstSum.id
                            | otherwise -> do
                                modify $ \ s -> s
                                    { bulkExport = s.bulkExport
                                        { isBulkExporting    = False
                                        , bulkExportProgress = Nothing
                                        , bulkExportHandle   = Nothing
                                        , bulkExportOptions  = (False, False)
                                        }
                                    , activeBatchJob     = Nothing
                                    , lastError          = Just (formatApiClientError env.messages apiErr)
                                    }
                                io_ (env.fileTransfer.abortBulkExport handle)
                        Right batchRes -> do
                            let truncatedSet :: Set DocumentId
                                truncatedSet = Set.fromList batchRes.truncatedIds

                                missingSet :: Set DocumentId
                                missingSet = Set.fromList batchRes.missingIds

                                truncatedSummaries :: [DocumentSummary]
                                truncatedSummaries = filter (\ sm -> Set.member sm.id truncatedSet) batchTargets

                                missingCount :: Int
                                missingCount = length (filter (\ sm -> Set.member sm.id missingSet) batchTargets)
                            case (batchRes.documents, truncatedSummaries) of
                                ([], firstTrunc : restTrunc) -> do
                                    -- 万一サーバ側で 0 件返却＋切り詰めが発生しても単一取得へフォールバックして進捗を保証する
                                    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline job { beoStage = BulkOnlineStreaming handle (restTrunc <> afterBatch) localOnlyPending }) })
                                    withAuthedApi env $ \ api ->
                                        BackupZipAct . BulkExportDocLoaded seqNo exportSeq
                                            <$> getDocument api firstTrunc.id
                                _ -> do
                                    let uidMay :: Maybe UserId
                                        uidMay = currentUserId st

                                        effectiveDocs :: [Document]
                                        effectiveDocs = map (overlayOwnedPending uidMay st.pendingSaves) batchRes.documents

                                        nextDoneCnt :: Int
                                        nextDoneCnt = job.beoDoneCount + length effectiveDocs

                                        nextTotalCnt :: Int
                                        nextTotalCnt = max nextDoneCnt (job.beoTotalCount - missingCount)

                                        nextRemaining :: [DocumentSummary]
                                        nextRemaining = truncatedSummaries <> afterBatch

                                        nextJob :: BulkExportOnlineJob
                                        nextJob = job
                                            { beoDoneCount  = nextDoneCnt
                                            , beoTotalCount = nextTotalCnt
                                            , beoStage      = BulkOnlineStreaming handle nextRemaining localOnlyPending
                                            }
                                    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
                                    io $ do
                                        eAppended <- appendBatchDocs handle effectiveDocs
                                        pure (BackupZipAct (BulkExportDocAppended seqNo exportSeq eAppended))
            _ -> pure ()
  where
    appendBatchDocs :: JsHandle BulkStreamTag -> [Document] -> IO (Either Text ())
    appendBatchDocs _ [] = pure (Right ())
    appendBatchDocs h (d : ds) = do
        eRes <- env.fileTransfer.appendBulkExportDocWithRevisions h d Nothing
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendBatchDocs h ds

-- | 'BulkExportDocRevisionsLoaded' アクションを処理する: 完全 JSON バックアップ用の単一文書リビジョン一覧取得結果 (M68 Phase 2)
handleBulkExportDocRevisionsLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either ApiClientError RevisionListResponse
    -> Effect () () ClientState ClientAction
handleBulkExportDocRevisionsLoaded env seqNo exportSeq eRevPage =
    guardAuthResponse env seqNo eRevPage $ do
        st <- get
        case st.activeBatchJob of
            Just (JobBulkExportOnline job)
                | st.bulkExport.isBulkExporting
                , st.bulkExport.bulkExportSeq == exportSeq
                , job.beoJobSeq == exportSeq
                , BulkOnlineLoadingRevs handle effectiveDoc remaining localOnlyPending accRevs <- job.beoStage ->
                    case eRevPage of
                        Left apiErr -> do
                            modify $ \ s -> s
                                { bulkExport = s.bulkExport
                                    { isBulkExporting    = False
                                    , bulkExportProgress = Nothing
                                    , bulkExportHandle   = Nothing
                                    , bulkExportOptions  = (False, False)
                                    }
                                , activeBatchJob     = Nothing
                                , lastError          = Just (formatApiClientError env.messages apiErr)
                                }
                            io_ (env.fileTransfer.abortBulkExport handle)
                        Right page ->
                            let merged :: [RevisionSummary]
                                merged = take maxBackupRevisionsPerDoc (accRevs <> page.revisions)

                                nextOff :: Int
                                nextOff = length merged

                                remCap :: Int
                                remCap = maxBackupRevisionsPerDoc - nextOff
                            in  if not (null page.revisions) && nextOff < nonNegativeIntValue page.total && remCap > 0
                                    then case (mkListLimit (min 100 remCap), mkListOffset nextOff) of
                                        (Right lim, Right off) -> do
                                            modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline job { beoStage = BulkOnlineLoadingRevs handle effectiveDoc remaining localOnlyPending merged }) })
                                            withAuthedApi env $ \ api ->
                                                BackupZipAct . BulkExportDocRevisionsLoaded seqNo exportSeq
                                                    <$> listDocumentRevisions api effectiveDoc.id (Just lim) (Just off)
                                        _ ->
                                            let orderedRevNums :: [RevisionNumber]
                                                orderedRevNums = map (.revision) (sortOn (.revision) merged)
                                            in  stepBulkExportRevisionDetail env seqNo job handle effectiveDoc remaining localOnlyPending [] orderedRevNums
                                    else
                                        let orderedRevNums :: [RevisionNumber]
                                            orderedRevNums = map (.revision) (sortOn (.revision) merged)
                                        in  stepBulkExportRevisionDetail env seqNo job handle effectiveDoc remaining localOnlyPending [] orderedRevNums
            _ -> pure ()

-- | 'BulkExportDocRevisionDetailLoaded' アクションを処理する: 完全 JSON バックアップ用の単一リビジョン詳細取得結果 (M68 Phase 2)
handleBulkExportDocRevisionDetailLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either ApiClientError RevisionDetail
    -> Effect () () ClientState ClientAction
handleBulkExportDocRevisionDetailLoaded env seqNo exportSeq eDetail =
    guardAuthResponse env seqNo eDetail $ do
        st <- get
        case st.activeBatchJob of
            Just (JobBulkExportOnline job)
                | st.bulkExport.isBulkExporting
                , st.bulkExport.bulkExportSeq == exportSeq
                , job.beoJobSeq == exportSeq
                , BulkOnlineLoadingRevDetails handle effectiveDoc remaining localOnlyPending accDetails restRevNums <- job.beoStage ->
                    case eDetail of
                        Left apiErr -> do
                            modify $ \ s -> s
                                { bulkExport = s.bulkExport
                                    { isBulkExporting    = False
                                    , bulkExportProgress = Nothing
                                    , bulkExportHandle   = Nothing
                                    , bulkExportOptions  = (False, False)
                                    }
                                , activeBatchJob     = Nothing
                                , lastError          = Just (formatApiClientError env.messages apiErr)
                                }
                            io_ (env.fileTransfer.abortBulkExport handle)
                        Right detail ->
                            stepBulkExportRevisionDetail env seqNo job handle effectiveDoc remaining localOnlyPending (detail : accDetails) restRevNums
            _ -> pure ()

-- | 'BulkExportDocAppended' アクションを処理する: 一括エクスポート用の単一文書ストリーム追記結果 (認証世代, 出力世代, 結果)
handleBulkExportDocAppended ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BulkExportTag
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleBulkExportDocAppended env seqNo exportSeq eAppend = do
    st <- get
    case st.activeBatchJob of
        Just (JobBulkExportOnline job)
            | st.authSessionSeq == seqNo
            , st.bulkExport.isBulkExporting
            , st.bulkExport.bulkExportSeq == exportSeq
            , job.beoJobSeq == exportSeq
            , BulkOnlineStreaming handle remaining localOnlyPending <- job.beoStage ->
                case eAppend of
                    Left err -> do
                        io_ (env.fileTransfer.abortBulkExport handle)
                        io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
                    Right () ->
                        stepBulkExportBodyFetch env seqNo job handle remaining localOnlyPending
        _ -> pure ()

-- | 'BulkExportFinished' アクションを処理する: 全文書一括エクスポートの完了結果 (セッション世代番号, 認証エラー / 実行結果件数)
handleBulkExportFinished ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError (Either Text Int)
    -> Effect () () ClientState ClientAction
handleBulkExportFinished env seqNo eResult =
    guardProfileAuthResponse env seqNo eResult $ do
        st <- get
        when st.bulkExport.isBulkExporting $
            modify $ \ s ->
                let base :: ClientState
                    base = s
                        { bulkExport = s.bulkExport
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , bulkExportOptions  = (False, False)
                            }
                        , activeBatchJob = case s.activeBatchJob of
                            Just JobBulkExportOnline{}  -> Nothing
                            Just JobBulkExportOffline{} -> Nothing
                            other                       -> other
                        }
                in  case eResult of
                        Left apiErr ->
                            base { lastError = Just (formatApiClientError env.messages apiErr) }
                        Right (Left exportErr) ->
                            base { lastError = Just (env.messages.errExportFailedPrefix <> " (" <> exportErr <> ")") }
                        Right (Right 0) ->
                            setAutoDismissNotice env.messages.noticeBulkExportEmpty base
                        Right (Right cnt) ->
                            setAutoDismissNotice
                                ( env.messages.noticeBulkExportPrefix
                                    <> Txt.pack (show cnt)
                                    <> env.messages.noticeBulkExportSuffix
                                )
                                base

-- | 'OpenBackupZipModal' アクションを処理する: バックアップ復元・フォルダ階層 ZIP 一括出力モーダルを開く
handleOpenBackupZipModal :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenBackupZipModal env = do
    st <- get
    let isOtherImportBusy :: Bool
        isOtherImportBusy =
            st.isImportingDocument
                || st.isCreatingDocument
                || isJust st.duplicatingDocId
                || st.bulkOrganize.isMutating
                || st.bulkTrash.isBulkTrashMutating
    when (isJust (currentUserProfile st) && not st.isLoggingOut && not (isSwrPending st) && not isOtherImportBusy && (not (hasBlockingModalOpen st) || st.backupZip.backupModalOpen)) $ do
        let shouldRefreshExisting :: Bool
            shouldRefreshExisting =
                not st.backupZip.backupModalOpen
                    && (isJust st.backupZip.parsedBundle || isJust st.backupZip.parsedZipArchive)
                    && not st.backupZip.isRestoring
                    && not st.backupZip.isLoadingExisting
        modify $ \ s -> s
            { backupZip           = s.backupZip
                { backupModalOpen = True
                , zipExportError  = Nothing
                }
            , quickPalette = s.quickPalette
                { commandPaletteOpen  = False
                , commandPaletteQuery = ""
                }
            , settingsModalTab    = Nothing
            , exportModalOpen     = False
            , headerMenuOpen      = False
            , listBottomMenuOpen  = False
            , toolbarMenuOpen     = False
            }
        ensureFullOfflineStoreLoaded env
        if shouldRefreshExisting
            then refreshBackupRestoreExistingSummaries env st.authSessionSeq
            else ensureDocumentsListLoaded env

-- | 'CloseBackupZipModal' アクションを処理する: バックアップ復元・フォルダ階層 ZIP 一括出力モーダルを閉じる
handleCloseBackupZipModal :: Effect () () ClientState ClientAction
handleCloseBackupZipModal = do
    st <- get
    when (not st.backupZip.isZipExporting && not st.backupZip.isRestoring && not st.bulkExport.isBulkExporting) $
        modify (\ s -> s { backupZip = s.backupZip { backupModalOpen = False } })

-- | 'SetZipExportScope' アクションを処理する: ZIP 一括出力の対象範囲を切り替える (稼働中全文書 / 現在絞込条件)
handleSetZipExportScope :: ZipExportScope -> Effect () () ClientState ClientAction
handleSetZipExportScope nextScope =
    modify $ \ s ->
        if s.backupZip.isZipExporting || s.backupZip.isRestoring || s.bulkExport.isBulkExporting
            then s
            else s { backupZip = s.backupZip { zipScope = nextScope, zipExportError = Nothing } }

-- | 'RequestZipExport' アクションを処理する: フォルダ階層＋YAML Frontmatter 付き ZIP 一括エクスポートを開始する
handleRequestZipExport :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestZipExport env = do
    st <- get
    when (not (hasActiveBatchJob st) && not st.isLoggingOut) $ do
        let effectiveScope :: ZipExportScope
            effectiveScope = case (st.backupZip.zipScope, st.filterState.status) of
                (ZipScopeCurrentFilter, StatusTrashed) -> ZipScopeAllActive
                (sc, _)                                -> sc

            nextZipSeq :: ReqSeq ZipExportTag
            nextZipSeq = nextReqSeq st.backupZip.zipExportSeq
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                let seqNo :: SessionSeq
                    seqNo = st.authSessionSeq

                    firstQuery :: DocumentListQuery
                    firstQuery = buildZipListQuery effectiveScope st.filterState defaultListOffsetValue

                    initJob :: ZipExportOnlineJob
                    initJob = ZipExportOnlineJob
                        { zeoJobSeq     = nextZipSeq
                        , zeoScope      = effectiveScope
                        , zeoDoneCount  = 0
                        , zeoTotalCount = 0
                        , zeoStage      = ZipOnlineCollecting []
                        }
                modify $ \ s -> s
                    { backupZip    = s.backupZip
                        { isZipExporting           = True
                        , zipExportSeq             = nextZipSeq
                        , zipExportProgress        = Just (0, 0)
                        , zipExportError           = Nothing
                        , zipBatchFetchUnsupported = False
                        }
                    , activeBatchJob = Just (JobZipExportOnline initJob)
                    , lastError      = Nothing
                    , statusNotice   = Nothing
                    }
                withAuthedApi env (\ api -> BackupZipAct . ZipExportPageLoaded seqNo nextZipSeq <$> listDocuments api firstQuery)
            _ | Just uid <- currentUserId st -> do
                let seqNo :: SessionSeq
                    seqNo = st.authSessionSeq

                    trimmedQuery :: Text
                    trimmedQuery = Txt.strip st.filterState.searchInput

                    initJob :: ZipExportOfflineJob
                    initJob = ZipExportOfflineJob
                        { zefJobSeq     = nextZipSeq
                        , zefScope      = effectiveScope
                        , zefDoneCount  = 0
                        , zefTotalCount = 0
                        , zefStage      = ZipOfflineLoadingSummaries
                        }
                modify $ \ s -> s
                    { backupZip    = s.backupZip
                        { isZipExporting           = True
                        , zipExportSeq             = nextZipSeq
                        , zipExportProgress        = Just (0, 0)
                        , zipExportError           = Nothing
                        , zipBatchFetchUnsupported = False
                        }
                    , activeBatchJob = Just (JobZipExportOffline initJob)
                    , lastError      = Nothing
                    , statusNotice   = Nothing
                    }
                io $ do
                    eStored <- env.offlineStore.listCachedDocumentSummaries uid
                    mBodyIds <- if effectiveScope == ZipScopeCurrentFilter && not (Txt.null trimmedQuery)
                        then do
                            eBody <- env.offlineStore.searchCachedDocumentIds uid trimmedQuery
                            pure $ case eBody of
                                Right ids -> Just (Set.fromList ids)
                                Left _    -> Nothing
                        else pure Nothing
                    pure (BackupZipAct (OfflineZipExportLoaded seqNo nextZipSeq mBodyIds eStored))
            _ -> pure ()

-- | 'CancelZipExport' アクションを処理する: 進行中の ZIP 一括エクスポートをキャンセルする
handleCancelZipExport :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelZipExport env = do
    st <- get
    when st.backupZip.isZipExporting $ do
        modify $ \ s -> setAutoDismissNotice env.messages.backupZipUi.noticeZipExportCancelled s
            { backupZip = s.backupZip
                { isZipExporting    = False
                , zipExportSeq      = nextReqSeq s.backupZip.zipExportSeq
                , zipExportProgress = Nothing
                , zipExportHandle   = Nothing
                , zipExportError    = Nothing
                }
            , activeBatchJob = case s.activeBatchJob of
                Just JobZipExportOnline{}  -> Nothing
                Just JobZipExportOffline{} -> Nothing
                other                      -> other
            }
        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle

-- | 'ZipExportPageLoaded' アクションを処理する: ZIP 出力用の文書一覧ページ取得結果 (認証世代, ZIP世代, 結果)
handleZipExportPageLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleZipExportPageLoaded env seqNo zipSeq ePage =
    guardAuthResponse env seqNo ePage $ do
        st <- get
        case st.activeBatchJob of
            Just (JobZipExportOnline job)
                | st.backupZip.isZipExporting
                , st.backupZip.zipExportSeq == zipSeq
                , job.zeoJobSeq == zipSeq
                , ZipOnlineCollecting accSummaries <- job.zeoStage ->
                    case ePage of
                        Left apiErr ->
                            modify $ \ s -> s
                                { backupZip = s.backupZip
                                    { isZipExporting    = False
                                    , zipExportProgress = Nothing
                                    , zipExportHandle   = Nothing
                                    , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                    }
                                , activeBatchJob = Nothing
                                }
                        Right page ->
                            let merged :: [DocumentSummary]
                                merged = accSummaries <> page.documents

                                nextOff :: Int
                                nextOff = length merged
                            in  if not (null page.documents) && nextOff < nonNegativeIntValue page.total
                                    then case mkListOffset nextOff of
                                        Left _ -> startZipExportBodyFetch env seqNo job merged
                                        Right off -> do
                                            let nextQuery :: DocumentListQuery
                                                nextQuery = buildZipListQuery job.zeoScope st.filterState off
                                            modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline job { zeoStage = ZipOnlineCollecting merged }) })
                                            withAuthedApi env (\ api -> BackupZipAct . ZipExportPageLoaded seqNo zipSeq <$> listDocuments api nextQuery)
                                    else startZipExportBodyFetch env seqNo job merged
            _ -> pure ()

-- | 'ZipExportStreamStarted' アクションを処理する: ZIP ストリーミング出力の開始結果 (認証世代, ZIP世代, ハンドル)
handleZipExportStreamStarted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either Text (JsHandle ZipStreamTag)
    -> Effect () () ClientState ClientAction
handleZipExportStreamStarted env seqNo zipSeq eHandle = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOnline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zeoJobSeq == zipSeq
            , ZipOnlineStartingStream deduped localOnlyPending usedSeed <- job.zeoStage ->
                case eHandle of
                    Left err ->
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                    Right handle -> do
                        let totalCnt :: Int
                            totalCnt = length deduped + length localOnlyPending

                            nextJob :: ZipExportOnlineJob
                            nextJob = job
                                { zeoDoneCount  = 0
                                , zeoTotalCount = totalCnt
                                }
                        modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                        stepZipExportBodyFetch env seqNo nextJob handle usedSeed deduped localOnlyPending
        _ -> case eHandle of
            Right h -> io_ (env.fileTransfer.abortZipExport h)
            Left _  -> pure ()

-- | 'ZipExportDocLoaded' アクションを処理する: ZIP 出力用の単一文書本文取得結果
handleZipExportDocLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleZipExportDocLoaded env seqNo zipSeq eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        case st.activeBatchJob of
            Just (JobZipExportOnline job)
                | st.backupZip.isZipExporting
                , st.backupZip.zipExportSeq == zipSeq
                , job.zeoJobSeq == zipSeq
                , ZipOnlineStreaming handle usedPaths remaining localOnlyPending <- job.zeoStage ->
                    case eDoc of
                        Left apiErr -> do
                            modify $ \ s -> s
                                { backupZip = s.backupZip
                                    { isZipExporting    = False
                                    , zipExportProgress = Nothing
                                    , zipExportHandle   = Nothing
                                    , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                    }
                                , activeBatchJob = Nothing
                                }
                            io_ (env.fileTransfer.abortZipExport handle)
                        Right doc -> do
                            let uidMay :: Maybe UserId
                                uidMay = currentUserId st

                                effectiveDoc :: Document
                                effectiveDoc = case uidMay >>= \ uid -> findOwnedPendingSave uid doc.id st.pendingSaves of
                                    Just ps -> overlayPendingSaveOnDocument ps doc
                                    Nothing -> doc

                                (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc

                                nextJob :: ZipExportOnlineJob
                                nextJob = job
                                    { zeoDoneCount = job.zeoDoneCount + 1
                                    , zeoStage     = ZipOnlineStreaming handle nextUsed remaining localOnlyPending
                                    }
                            modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline nextJob) })
                            io (BackupZipAct . ZipExportDocAppended seqNo zipSeq <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
            _ -> pure ()

-- | 'ZipExportBatchLoaded' アクションを処理する: ZIP 出力用の複数文書一括取得結果 (M77 RF-API-04)。
handleZipExportBatchLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either ApiClientError BatchFetchDocumentsResponse
    -> Effect () () ClientState ClientAction
handleZipExportBatchLoaded env seqNo zipSeq eBatch =
    guardAuthResponse env seqNo eBatch $ do
        st <- get
        case st.activeBatchJob of
            Just (JobZipExportOnline job)
                | st.backupZip.isZipExporting
                , st.backupZip.zipExportSeq == zipSeq
                , job.zeoJobSeq == zipSeq
                , ZipOnlineBatchFetching handle usedPaths batchTargets afterBatch localOnlyPending <- job.zeoStage ->
                    case eBatch of
                        Left apiErr
                            | isBatchFetchNotFoundError apiErr
                            , firstSum : restTargets <- batchTargets -> do
                                modify $ \ s -> s
                                    { backupZip = s.backupZip
                                        { zipBatchFetchUnsupported = True
                                        }
                                    , activeBatchJob = Just (JobZipExportOnline job { zeoStage = ZipOnlineStreaming handle usedPaths (restTargets <> afterBatch) localOnlyPending })
                                    }
                                withAuthedApi env $ \ api ->
                                    BackupZipAct . ZipExportDocLoaded seqNo zipSeq
                                        <$> getDocument api firstSum.id
                            | otherwise -> do
                                modify $ \ s -> s
                                    { backupZip = s.backupZip
                                        { isZipExporting    = False
                                        , zipExportProgress = Nothing
                                        , zipExportHandle   = Nothing
                                        , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                        }
                                    , activeBatchJob = Nothing
                                    }
                                io_ (env.fileTransfer.abortZipExport handle)
                        Right batchRes -> do
                            let truncatedSet :: Set DocumentId
                                truncatedSet = Set.fromList batchRes.truncatedIds

                                missingSet :: Set DocumentId
                                missingSet = Set.fromList batchRes.missingIds

                                truncatedSummaries :: [DocumentSummary]
                                truncatedSummaries = filter (\ sm -> Set.member sm.id truncatedSet) batchTargets

                                missingCount :: Int
                                missingCount = length (filter (\ sm -> Set.member sm.id missingSet) batchTargets)
                            case (batchRes.documents, truncatedSummaries) of
                                ([], firstTrunc : restTrunc) -> do
                                    modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline job { zeoStage = ZipOnlineStreaming handle usedPaths (restTrunc <> afterBatch) localOnlyPending }) })
                                    withAuthedApi env $ \ api ->
                                        BackupZipAct . ZipExportDocLoaded seqNo zipSeq
                                            <$> getDocument api firstTrunc.id
                                _ -> do
                                    let uidMay :: Maybe UserId
                                        uidMay = currentUserId st

                                        effectiveDocs :: [Document]
                                        effectiveDocs = map (overlayOwnedPending uidMay st.pendingSaves) batchRes.documents

                                        nextDoneCnt :: Int
                                        nextDoneCnt = job.zeoDoneCount + length effectiveDocs

                                        nextTotalCnt :: Int
                                        nextTotalCnt = max nextDoneCnt (job.zeoTotalCount - missingCount)

                                        nextRemaining :: [DocumentSummary]
                                        nextRemaining = truncatedSummaries <> afterBatch

                                        (entrySpecs, nextUsed) = prepareZipBatchEntries usedPaths effectiveDocs

                                        nextJob :: ZipExportOnlineJob
                                        nextJob = job
                                            { zeoDoneCount  = nextDoneCnt
                                            , zeoTotalCount = nextTotalCnt
                                            , zeoStage      = ZipOnlineStreaming handle nextUsed nextRemaining localOnlyPending
                                            }
                                    modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline nextJob) })
                                    io $ do
                                        eAppended <- appendZipEntries handle entrySpecs
                                        pure (BackupZipAct (ZipExportDocAppended seqNo zipSeq eAppended))
            _ -> pure ()
  where
    appendZipEntries :: JsHandle ZipStreamTag -> [ZipEntrySpec] -> IO (Either Text ())
    appendZipEntries _ [] = pure (Right ())
    appendZipEntries h (spec : specs) = do
        eRes <- env.fileTransfer.appendZipExportEntry h spec
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendZipEntries h specs

-- | 'ZipExportDocAppended' アクションを処理する: ZIP 出力用の単一エントリ追記結果
handleZipExportDocAppended ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleZipExportDocAppended env seqNo zipSeq eAppend = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOnline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zeoJobSeq == zipSeq
            , ZipOnlineStreaming handle usedPaths remaining localOnlyPending <- job.zeoStage ->
                case eAppend of
                    Left err -> do
                        io_ (env.fileTransfer.abortZipExport handle)
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                    Right () ->
                        stepZipExportBodyFetch env seqNo job handle usedPaths remaining localOnlyPending
        _ -> pure ()

-- | 'OfflineZipExportLoaded' アクションを処理する: オフライン ZIP 出力用のキャッシュサマリ一覧および本文検索一致 ID 取得結果
handleOfflineZipExportLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Maybe (Set DocumentId)
    -> Either Text [CachedDocumentSummary]
    -> Effect () () ClientState ClientAction
handleOfflineZipExportLoaded env seqNo zipSeq mBodyMatchIds eStored = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOffline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zefJobSeq == zipSeq
            , ZipOfflineLoadingSummaries <- job.zefStage ->
                case currentUserId st of
                    Nothing -> pure ()
                    Just uid -> case eStored of
                        Left err ->
                            io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                        Right storedSummaries -> do
                            let (targetIds, localOnlyPending, effectiveFolders) =
                                    selectOfflineZipTargets uid job.zefScope mBodyMatchIds st storedSummaries

                                totalCnt :: Int
                                totalCnt = length targetIds + length localOnlyPending
                            if totalCnt == 0
                                then io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Right 0)))))
                                else do
                                    let usedSeed :: Set Text
                                        usedSeed = collectZipDirectoryPaths effectiveFolders

                                        nextJob :: ZipExportOfflineJob
                                        nextJob = job
                                            { zefTotalCount = totalCnt
                                            , zefStage      = ZipOfflineStartingStream targetIds localOnlyPending usedSeed
                                            }
                                    modify $ \ s -> s
                                        { backupZip      = s.backupZip { zipExportProgress = Just (0, totalCnt) }
                                        , activeBatchJob = Just (JobZipExportOffline nextJob)
                                        }
                                    io $ do
                                        now <- env.getCurrentUtcTime
                                        eHandle <- env.fileTransfer.beginZipExport now
                                        pure (BackupZipAct (OfflineZipExportStreamStarted seqNo zipSeq eHandle))
        _ -> pure ()

-- | 'OfflineZipExportStreamStarted' アクションを処理する: オフライン ZIP ストリーミング開始結果
handleOfflineZipExportStreamStarted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either Text (JsHandle ZipStreamTag)
    -> Effect () () ClientState ClientAction
handleOfflineZipExportStreamStarted env seqNo zipSeq eHandle = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOffline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zefJobSeq == zipSeq
            , ZipOfflineStartingStream targetIds localOnlyPending usedSeed <- job.zefStage ->
                case eHandle of
                    Left err ->
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                    Right handle -> do
                        let totalCnt :: Int
                            totalCnt = length targetIds + length localOnlyPending

                            nextJob :: ZipExportOfflineJob
                            nextJob = job
                                { zefDoneCount  = 0
                                , zefTotalCount = totalCnt
                                }
                        modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                        stepOfflineZipExport env seqNo nextJob handle usedSeed targetIds localOnlyPending
        _ -> case eHandle of
            Right h -> io_ (env.fileTransfer.abortZipExport h)
            Left _  -> pure ()

-- | 'OfflineZipExportDocLoaded' アクションを処理する: オフライン ZIP 出力用の単一キャッシュ文書読込結果
handleOfflineZipExportDocLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineZipExportDocLoaded env seqNo zipSeq eCached = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOffline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zefJobSeq == zipSeq
            , ZipOfflineStreaming handle usedPaths (Just targetId) rest localOnlyPending <- job.zefStage ->
                case eCached of
                    Left err -> do
                        io_ (env.fileTransfer.abortZipExport handle)
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                    Right (Just cd) | Just cd.ownerId == currentUserId st && not (isTrashed cd.document) -> do
                        let effectiveDoc :: Document
                            effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                                Just ps -> overlayPendingSaveOnDocument ps cd.document
                                Nothing -> cd.document

                            (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc

                            nextJob :: ZipExportOfflineJob
                            nextJob = job
                                { zefDoneCount = job.zefDoneCount + 1
                                , zefStage     = ZipOfflineStreaming handle nextUsed Nothing rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobZipExportOffline nextJob) })
                        io (BackupZipAct . OfflineZipExportDocAppended seqNo zipSeq <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                    Right _ ->
                        stepOfflineZipExport env seqNo (job { zefTotalCount = max job.zefDoneCount (job.zefTotalCount - 1) }) handle usedPaths rest localOnlyPending
        _ -> pure ()

-- | 'OfflineZipExportDocAppended' アクションを処理する: オフライン ZIP 出力用の単一エントリ追記結果
handleOfflineZipExportDocAppended ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineZipExportDocAppended env seqNo zipSeq eAppend = do
    st <- get
    case st.activeBatchJob of
        Just (JobZipExportOffline job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isZipExporting
            , st.backupZip.zipExportSeq == zipSeq
            , job.zefJobSeq == zipSeq
            , ZipOfflineStreaming handle usedPaths _ rest localOnlyPending <- job.zefStage ->
                case eAppend of
                    Left err -> do
                        io_ (env.fileTransfer.abortZipExport handle)
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                    Right () ->
                        stepOfflineZipExport env seqNo job handle usedPaths rest localOnlyPending
        _ -> pure ()

-- | 'ZipExportFinished' アクションを処理する: フォルダ階層 ZIP 一括エクスポートの完了結果 (認証世代, ZIP世代, 結果件数)
handleZipExportFinished ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq ZipExportTag
    -> Either ApiClientError (Either Text Int)
    -> Effect () () ClientState ClientAction
handleZipExportFinished env seqNo zipSeq eResult =
    guardProfileAuthResponse env seqNo eResult $ do
        st <- get
        when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
            modify $ \ s ->
                let bUi :: BackupZipUiMessages
                    bUi = env.messages.backupZipUi

                    baseBz :: BackupZipModalState
                    baseBz = s.backupZip
                        { isZipExporting    = False
                        , zipExportProgress = Nothing
                        , zipExportHandle   = Nothing
                        }

                    baseState :: ClientState
                    baseState = s
                        { backupZip      = baseBz
                        , activeBatchJob = case s.activeBatchJob of
                            Just JobZipExportOnline{}  -> Nothing
                            Just JobZipExportOffline{} -> Nothing
                            other                      -> other
                        }
                in  case eResult of
                        Left apiErr ->
                            baseState { backupZip = baseBz { zipExportError = Just (formatApiClientError env.messages apiErr) } }
                        Right (Left exportErr) ->
                            baseState { backupZip = baseBz { zipExportError = Just (env.messages.errExportFailedPrefix <> " (" <> exportErr <> ")") } }
                        Right (Right 0) ->
                            setAutoDismissNotice bUi.noticeZipExportEmpty (baseState { backupZip = baseBz { zipExportError = Nothing } })
                        Right (Right cnt) ->
                            setAutoDismissNotice
                                (bUi.noticeZipExportDonePrefix <> Txt.pack (show cnt) <> bUi.noticeZipExportDoneSuffix)
                                (baseState { backupZip = baseBz { zipExportError = Nothing } })

-- | 'RequestPickBackupJsonFile' アクションを処理する: 復元対象の JSON / ZIP バックアップファイル選択ダイアログを開く
handleRequestPickBackupJsonFile :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestPickBackupJsonFile env = do
    st <- get
    when (isJust (currentUserProfile st) && not (isSwrPending st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting && not st.isImportingDocument && not st.isCreatingDocument && isNothing st.duplicatingDocId && not st.bulkOrganize.isMutating && not st.bulkTrash.isBulkTrashMutating && not st.isLoggingOut) $ do
        let seqNo :: SessionSeq
            seqNo = st.authSessionSeq
        io (BackupZipAct . BackupOrZipFilePicked seqNo <$> env.fileTransfer.pickBackupOrZipFile)

-- | 'BackupJsonFilePicked' アクションを処理する: バックアップ JSON ファイル選択結果 (認証世代, 選択結果、後方互換・テスト用)
handleBackupJsonFilePicked :: ClientEnv -> SessionSeq -> FilePickResult -> Effect () () ClientState ClientAction
handleBackupJsonFilePicked env seqNo pickRes =
    handleBackupOrZipFilePicked env seqNo (filePickToBackupOrZipPick pickRes)

-- | 'BackupOrZipFilePicked' アクションを処理する: JSON または ZIP バックアップファイルの選択・事前スキャン結果
handleBackupOrZipFilePicked :: ClientEnv -> SessionSeq -> BackupOrZipPickResult -> Effect () () ClientState ClientAction
handleBackupOrZipFilePicked env seqNo pickRes = do
    st <- get
    if not (st.authSessionSeq == seqNo && isJust (currentUserProfile st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting)
        then case pickRes of
            BackupPickZip _ handle _ _ _ -> io_ (env.fileTransfer.abortZipImport handle)
            _                            -> pure ()
        else case pickRes of
            BackupPickCancelled -> pure ()
            BackupPickError importErr -> do
                abortExistingZipImportHandle env st.backupZip.parsedZipArchive Nothing
                let errMsg :: Text
                    errMsg = formatBackupPickError env.messages importErr
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { selectedFileName   = Nothing
                        , parsedBundle       = Nothing
                        , parsedZipArchive   = Nothing
                        , parseError         = Just errMsg
                        , existingSummaries  = Nothing
                        , isLoadingExisting  = False
                        , restoreExistingSeq = nextReqSeq s.backupZip.restoreExistingSeq
                        , restoreFirstError  = Nothing
                        , restoreReport      = Nothing
                        }
                    }
            BackupPickZipError fileName parseErr -> do
                abortExistingZipImportHandle env st.backupZip.parsedZipArchive Nothing
                let errMsg :: Text
                    errMsg = formatBackupParseError env.messages.backupZipUi parseErr
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { selectedFileName   = Just fileName
                        , parsedBundle       = Nothing
                        , parsedZipArchive   = Nothing
                        , parseError         = Just errMsg
                        , existingSummaries  = Nothing
                        , isLoadingExisting  = False
                        , restoreExistingSeq = nextReqSeq s.backupZip.restoreExistingSeq
                        , restoreFirstError  = Nothing
                        , restoreReport      = Nothing
                        }
                    }
            BackupPickJson imported -> do
                abortExistingZipImportHandle env st.backupZip.parsedZipArchive Nothing
                applyPickedBackupFile env seqNo imported
            BackupPickZip fileName handle totalCnt scanEntries scanIssues -> do
                abortExistingZipImportHandle env st.backupZip.parsedZipArchive (Just handle)
                let parsedZip :: ParsedZipArchive
                    parsedZip = buildParsedZipArchive handle totalCnt scanEntries scanIssues
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { selectedFileName  = Just fileName
                        , parsedBundle      = Nothing
                        , parsedZipArchive  = Just parsedZip
                        , parseError        = Nothing
                        , restoreFirstError = Nothing
                        , restoreReport     = Nothing
                        }
                    }
                refreshBackupRestoreExistingSummaries env seqNo

-- | 'ClearBackupRestoreFile' アクションを処理する: 選択済みのバックアップファイルとプレビューをクリアする
handleClearBackupRestoreFile :: ClientEnv -> Effect () () ClientState ClientAction
handleClearBackupRestoreFile env = do
    st <- get
    unless (st.backupZip.isRestoring || st.backupZip.isZipExporting) $ do
        abortExistingZipImportHandle env st.backupZip.parsedZipArchive Nothing
        modify $ \ s -> s
            { backupZip = s.backupZip
                { selectedFileName   = Nothing
                , parsedBundle       = Nothing
                , parsedZipArchive   = Nothing
                , parseError         = Nothing
                , existingSummaries  = Nothing
                , isLoadingExisting  = False
                , restoreExistingSeq = nextReqSeq s.backupZip.restoreExistingSeq
                , restoreFirstError  = Nothing
                , restoreReport      = Nothing
                }
            }

-- | 'SetBackupRestoreConflictPolicy' アクションを処理する: バックアップ復元時の重複衝突ポリシーを切り替える
handleSetBackupRestoreConflictPolicy :: BackupRestoreConflictPolicy -> Effect () () ClientState ClientAction
handleSetBackupRestoreConflictPolicy nextPolicy =
    modify $ \ s ->
        if s.backupZip.isRestoring || s.backupZip.isZipExporting || s.bulkExport.isBulkExporting
            then s
            else s { backupZip = s.backupZip { conflictPolicy = nextPolicy } }

-- | 'BackupRestoreExistingPageLoaded' アクションを処理する: 重複スキップ判定用の稼働中文書サマリ一覧取得結果 (オンライン)
handleBackupRestoreExistingPageLoaded ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq RestoreExistingTag
    -> [DocumentSummary]
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleBackupRestoreExistingPageLoaded env seqNo existingSeq accSummaries ePage =
    guardAuthResponse env seqNo ePage $ do
        st <- get
        when (st.backupZip.restoreExistingSeq == existingSeq && st.backupZip.isLoadingExisting) $
            case ePage of
                Left _ ->
                    -- 既存一覧取得が失敗した場合も現在の画面サマリ + ローカル未同期で安全にフォールバックする
                    let fallbackSums :: [DocumentSummary]
                        fallbackSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves st.documentSummaries
                    in  modify $ \ s -> s
                            { backupZip = s.backupZip
                                { existingSummaries = Just fallbackSums
                                , isLoadingExisting = False
                                }
                            }
                Right page ->
                    let merged :: [DocumentSummary]
                        merged = accSummaries <> page.documents

                        nextOff :: Int
                        nextOff = length merged
                    in  if not (null page.documents) && nextOff < nonNegativeIntValue page.total
                            then case mkListOffset nextOff of
                                Left _ ->
                                    let finalSums :: [DocumentSummary]
                                        finalSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves merged
                                    in  modify $ \ s -> s
                                            { backupZip = s.backupZip
                                                { existingSummaries = Just finalSums
                                                , isLoadingExisting = False
                                                }
                                            }
                                Right off ->
                                    let nextQuery :: DocumentListQuery
                                        nextQuery = defaultDocumentListQuery
                                            { status = StatusActive
                                            , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                                            , offset = off
                                            }
                                    in  withAuthedApi env (\ api -> BackupZipAct . BackupRestoreExistingPageLoaded seqNo existingSeq merged <$> listDocuments api nextQuery)
                            else
                                let finalSums :: [DocumentSummary]
                                    finalSums = overlayLocalPendingSummaries (currentUserId st) st.pendingSaves merged
                                in  modify $ \ s -> s
                                        { backupZip = s.backupZip
                                            { existingSummaries = Just finalSums
                                            , isLoadingExisting = False
                                            }
                                        }

-- | 'BackupRestoreExistingOfflineLoaded' アクションを処理する: 重複スキップ判定用のキャッシュサマリ一覧取得結果 (オフライン)
handleBackupRestoreExistingOfflineLoaded ::
       SessionSeq
    -> ReqSeq RestoreExistingTag
    -> Either Text [CachedDocumentSummary]
    -> Effect () () ClientState ClientAction
handleBackupRestoreExistingOfflineLoaded seqNo existingSeq eStored = do
    st <- get
    when (st.authSessionSeq == seqNo && st.backupZip.restoreExistingSeq == existingSeq && st.backupZip.isLoadingExisting) $ do
        let uidMay :: Maybe UserId
            uidMay = currentUserId st

            baseSums :: [DocumentSummary]
            baseSums = case (uidMay, eStored) of
                (Just uid, Right stored) ->
                    let storedMap :: Map DocumentId DocumentSummary
                        storedMap = Map.fromList
                            [ (cs.summary.id, cs.summary)
                            | cs <- stored
                            , cs.ownerId == uid
                            , not (isSummaryTrashed cs.summary)
                            ]

                        memMap :: Map DocumentId DocumentSummary
                        memMap = Map.fromList
                            [ (cd.document.id, toDocumentSummary cd.document)
                            | cd <- Map.elems st.cachedDocuments
                            , cd.ownerId == uid
                            , not (isTrashed cd.document)
                            ]
                    in  Map.elems (Map.union memMap storedMap)
                _ -> st.documentSummaries

            finalSums :: [DocumentSummary]
            finalSums = overlayLocalPendingSummaries uidMay st.pendingSaves baseSums
        modify $ \ s -> s
            { backupZip = s.backupZip
                { existingSummaries = Just finalSums
                , isLoadingExisting = False
                }
            }

-- | 'StartBackupRestore' アクションを処理する: 検証済み JSON / ZIP バックアップからの直列復元インポートを開始する
handleStartBackupRestore :: ClientEnv -> Effect () () ClientState ClientAction
handleStartBackupRestore env = do
    st <- get
    when (isJust (currentUserId st) && not (isSwrPending st) && not (hasActiveBatchJob st) && not st.backupZip.isLoadingExisting && not st.isCreatingDocument && isNothing st.duplicatingDocId && not st.bulkOrganize.isMutating && not st.isLoggingOut) $ do
        let existing :: [DocumentSummary]
            existing = fromMaybe st.documentSummaries st.backupZip.existingSummaries

            seqNo :: SessionSeq
            seqNo = st.authSessionSeq

            nextRestoreSeq :: ReqSeq BackupRestoreTag
            nextRestoreSeq = nextReqSeq st.backupZip.restoreSeq
        case (st.backupZip.parsedBundle, st.backupZip.parsedZipArchive) of
            (Just bundle, _) -> do
                let plan :: BackupRestorePlan
                    plan = planBackupRestore st.backupZip.conflictPolicy existing bundle

                    totalToCreate :: Int
                    totalToCreate = length plan.entriesToImport

                    initJob :: RestoreJobState
                    initJob = RestoreJobState
                        { rjJobSeq       = nextRestoreSeq
                        , rjTotalCount   = totalToCreate
                        , rjCreatedCount = 0
                        , rjSkippedCount = plan.skippedCount
                        , rjFailedCount  = 0
                        , rjFirstError   = Nothing
                        , rjSource       = RestoreSourceJson plan.entriesToImport
                        }
                unless (totalToCreate == 0) $ do
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { isRestoring       = True
                            , restoreSeq        = nextRestoreSeq
                            , restoreProgress   = Just (0, totalToCreate)
                            , restoreLiveCounts = (0, plan.skippedCount, 0)
                            , restoreFirstError = Nothing
                            , restoreReport     = Nothing
                            }
                        , activeBatchJob = Just (JobRestore initJob)
                        , lastError      = Nothing
                        , statusNotice   = Nothing
                        }
                    stepRestore env seqNo initJob
            (_, Just archive) -> do
                let zipPlan :: ZipImportPlan
                    zipPlan = planZipImport st.backupZip.conflictPolicy existing archive

                    totalToCreate :: Int
                    totalToCreate = length zipPlan.zipEntriesToImport

                    initJob :: RestoreJobState
                    initJob = RestoreJobState
                        { rjJobSeq       = nextRestoreSeq
                        , rjTotalCount   = totalToCreate
                        , rjCreatedCount = 0
                        , rjSkippedCount = zipPlan.zipSkippedCount
                        , rjFailedCount  = 0
                        , rjFirstError   = Nothing
                        , rjSource       = RestoreSourceZip archive.zipHandle Nothing zipPlan.zipEntriesToImport
                        }
                unless (totalToCreate == 0) $ do
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { isRestoring       = True
                            , restoreSeq        = nextRestoreSeq
                            , restoreProgress   = Just (0, totalToCreate)
                            , restoreLiveCounts = (0, zipPlan.zipSkippedCount, 0)
                            , restoreFirstError = Nothing
                            , restoreReport     = Nothing
                            }
                        , activeBatchJob = Just (JobRestore initJob)
                        , lastError      = Nothing
                        , statusNotice   = Nothing
                        }
                    stepRestore env seqNo initJob
            (Nothing, Nothing) -> pure ()

-- | 'CancelBackupRestore' アクションを処理する: 進行中のバックアップ復元インポートを中断する
handleCancelBackupRestore :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelBackupRestore env = do
    st <- get
    when st.backupZip.isRestoring $ do
        let (createdCnt, skippedCnt, failedCnt) = st.backupZip.restoreLiveCounts
            totalCnt :: Int
            totalCnt = maybe 0 snd st.backupZip.restoreProgress

            remCnt :: Int
            remCnt = max 0 (totalCnt - createdCnt - failedCnt)

            report :: BackupRestoreReport
            report = BackupRestoreReport
                { createdCount   = createdCnt
                , skippedCount   = skippedCnt
                , failedCount    = failedCnt
                , remainingCount = remCnt
                , stoppedByQuota = False
                , wasCancelled   = True
                , stoppedOffline = False
                , firstError     = st.backupZip.restoreFirstError
                }
        modify $ \ s -> setAutoDismissNotice env.messages.backupZipUi.restoreReportCancelled s
            { backupZip = s.backupZip
                { isRestoring       = False
                , restoreSeq        = nextReqSeq s.backupZip.restoreSeq
                , restoreProgress   = Nothing
                , restoreFirstError = Nothing
                , restoreReport     = Just report
                }
            , activeBatchJob = case s.activeBatchJob of
                Just JobRestore{} -> Nothing
                other             -> other
            }
        refreshAfterBackupRestore env (createdCnt > 0)

-- | 'RestoreItemCompleted' アクションを処理する: オンライン JSON / ZIP 復元 1 件作成完了応答 (M79 RF-CLH-05 単一化)
handleRestoreItemCompleted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BackupRestoreTag
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleRestoreItemCompleted env seqNo rSeq eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        case st.activeBatchJob of
            Just (JobRestore job)
                | st.backupZip.isRestoring
                , st.backupZip.restoreSeq == rSeq
                , job.rjJobSeq == rSeq ->
                    case eDoc of
                        Right createdDoc -> do
                            let nextCreated :: Int
                                nextCreated = job.rjCreatedCount + 1

                                doneCnt :: Int
                                doneCnt = nextCreated + job.rjFailedCount

                                createdSummary :: DocumentSummary
                                createdSummary = toDocumentSummary createdDoc

                                nextJob :: RestoreJobState
                                nextJob = job { rjCreatedCount = nextCreated }
                            modify $ \ s -> s
                                { backupZip = s.backupZip
                                    { restoreProgress   = Just (doneCnt, job.rjTotalCount)
                                    , restoreLiveCounts = (nextCreated, job.rjSkippedCount, job.rjFailedCount)
                                    , existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                                    }
                                , activeBatchJob = Just (JobRestore nextJob)
                                }
                            stepRestore env seqNo nextJob
                        Left apiErr ->
                            let nextFailed :: Int
                                nextFailed = job.rjFailedCount + 1
                            in  if isBackupRestoreQuotaError apiErr
                                    then
                                        let quotaDetail :: Maybe Text
                                            quotaDetail = job.rjFirstError <|> formatBackupRestoreQuotaDetail apiErr
                                        in  finishBackupRestore env BackupRestoreReport
                                                { createdCount   = job.rjCreatedCount
                                                , skippedCount   = job.rjSkippedCount
                                                , failedCount    = nextFailed
                                                , remainingCount = restoreRemainingCount job.rjSource
                                                , stoppedByQuota = True
                                                , wasCancelled   = False
                                                , stoppedOffline = False
                                                , firstError     = quotaDetail
                                                }
                                    else
                                        let errDetail :: Text
                                            errDetail = formatApiClientError env.messages apiErr

                                            nextFirstErr :: Maybe Text
                                            nextFirstErr = job.rjFirstError <|> Just errDetail
                                        in  if isBackupRestoreNetworkError apiErr
                                                then finishBackupRestore env BackupRestoreReport
                                                    { createdCount   = job.rjCreatedCount
                                                    , skippedCount   = job.rjSkippedCount
                                                    , failedCount    = nextFailed
                                                    , remainingCount = restoreRemainingCount job.rjSource
                                                    , stoppedByQuota = False
                                                    , wasCancelled   = False
                                                    , stoppedOffline = True
                                                    , firstError     = nextFirstErr
                                                    }
                                                else do
                                                    let doneCnt :: Int
                                                        doneCnt = job.rjCreatedCount + nextFailed

                                                        nextJob :: RestoreJobState
                                                        nextJob = job
                                                            { rjFailedCount = nextFailed
                                                            , rjFirstError  = nextFirstErr
                                                            }
                                                    modify $ \ s -> s
                                                        { backupZip = s.backupZip
                                                            { restoreProgress   = Just (doneCnt, job.rjTotalCount)
                                                            , restoreLiveCounts = (job.rjCreatedCount, job.rjSkippedCount, nextFailed)
                                                            , restoreFirstError = nextFirstErr
                                                            }
                                                        , activeBatchJob = Just (JobRestore nextJob)
                                                        }
                                                    stepRestore env seqNo nextJob
            _ -> case eDoc of
                -- キャンセル直前にサーバ側で作成完了していた 1 件は重複判定キャッシュ・一覧・キャンセルレポートへ反映する
                Right createdDoc -> do
                    let createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary createdDoc
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                            , restoreReport     = reconcileCancelledRestoreReport s.backupZip.restoreSeq rSeq s.backupZip.restoreReport
                            }
                        }
                    refreshAfterBackupRestore env True
                Left _ -> pure ()

-- | 'RestoreOfflineItemSaved' アクションを処理する: オフライン JSON / ZIP 復元 1 件永続化応答 (M79 RF-CLH-05 単一化)
handleRestoreOfflineItemSaved ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BackupRestoreTag
    -> Either Text (Document, PendingSyncSave, CachedDocument)
    -> Effect () () ClientState ClientAction
handleRestoreOfflineItemSaved env seqNo rSeq eSaved = do
    st <- get
    when (st.authSessionSeq == seqNo) $
        case st.activeBatchJob of
            Just (JobRestore job)
                | st.backupZip.isRestoring
                , st.backupZip.restoreSeq == rSeq
                , job.rjJobSeq == rSeq ->
                    case eSaved of
                        Left dbErr ->
                            finishBackupRestore env BackupRestoreReport
                                { createdCount   = job.rjCreatedCount
                                , skippedCount   = job.rjSkippedCount
                                , failedCount    = job.rjFailedCount + 1
                                , remainingCount = restoreRemainingCount job.rjSource
                                , stoppedByQuota = False
                                , wasCancelled   = False
                                , stoppedOffline = False
                                , firstError     = job.rjFirstError <|> Just dbErr
                                }
                        Right (localDoc, pendingItem, cachedRec) -> do
                            let nextCreated :: Int
                                nextCreated = job.rjCreatedCount + 1

                                doneCnt :: Int
                                doneCnt = nextCreated + job.rjFailedCount

                                createdSummary :: DocumentSummary
                                createdSummary = toDocumentSummary localDoc

                                nextJob :: RestoreJobState
                                nextJob = job { rjCreatedCount = nextCreated }
                            modify $ \ s ->
                                let withLru :: ClientState
                                    withLru = insertCachedDocWithLru cachedRec s

                                    withPending :: ClientState
                                    withPending = withLru
                                        { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                        , backupZip    = withLru.backupZip
                                            { restoreProgress   = Just (doneCnt, job.rjTotalCount)
                                            , restoreLiveCounts = (nextCreated, job.rjSkippedCount, job.rjFailedCount)
                                            , existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                            }
                                        , activeBatchJob = Just (JobRestore nextJob)
                                        }
                                in  refreshOfflineSummariesInState withPending
                            stepRestore env seqNo nextJob
            _ -> case eSaved of
                -- キャンセル直前に IndexedDB へ永続化完了していた 1 件はメモリ状態・キャンセルレポートへも反映して整合性を保つ
                Right (localDoc, pendingItem, cachedRec) -> do
                    let createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary localDoc
                    modify $ \ s ->
                        let withLru :: ClientState
                            withLru = insertCachedDocWithLru cachedRec s

                            withPending :: ClientState
                            withPending = withLru
                                { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                , backupZip    = withLru.backupZip
                                    { existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                    , restoreReport     = reconcileCancelledRestoreReport withLru.backupZip.restoreSeq rSeq withLru.backupZip.restoreReport
                                    }
                                }
                        in  refreshOfflineSummariesInState withPending
                    for_ (currentUserId st) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)
                Left _ -> pure ()

-- | 'ZipRestoreEntryRead' アクションを処理する: ZIP 復元 1 件のオンデマンド本文展開結果
handleZipRestoreEntryRead ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq BackupRestoreTag
    -> ZipEntryReadResult
    -> Effect () () ClientState ClientAction
handleZipRestoreEntryRead env seqNo rSeq readRes = do
    st <- get
    case st.activeBatchJob of
        Just (JobRestore job)
            | st.authSessionSeq == seqNo
            , st.backupZip.isRestoring
            , st.backupZip.restoreSeq == rSeq
            , job.rjJobSeq == rSeq
            , RestoreSourceZip zipHandle (Just cand) rest <- job.rjSource -> do
                let advancedSource :: RestoreSource
                    advancedSource = RestoreSourceZip zipHandle Nothing rest
                case readRes of
                    ZipEntryReadError _ errDetail -> do
                        let nextFailed :: Int
                            nextFailed = job.rjFailedCount + 1

                            doneCnt :: Int
                            doneCnt = job.rjCreatedCount + nextFailed

                            nextFirstErr :: Maybe Text
                            nextFirstErr = job.rjFirstError <|> Just (prefixFileNameForError cand.zipCandPath errDetail)

                            nextJob :: RestoreJobState
                            nextJob = job
                                { rjFailedCount = nextFailed
                                , rjFirstError  = nextFirstErr
                                , rjSource      = advancedSource
                                }
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { restoreProgress   = Just (doneCnt, job.rjTotalCount)
                                , restoreLiveCounts = (job.rjCreatedCount, job.rjSkippedCount, nextFailed)
                                , restoreFirstError = nextFirstErr
                                }
                            , activeBatchJob = Just (JobRestore nextJob)
                            }
                        stepRestore env seqNo nextJob
                    ZipEntryReadOk _ rawContent ->
                        case buildCreateRequestFromZipEntry cand rawContent of
                            Left vErr -> do
                                let nextFailed :: Int
                                    nextFailed = job.rjFailedCount + 1

                                    doneCnt :: Int
                                    doneCnt = job.rjCreatedCount + nextFailed

                                    nextFirstErr :: Maybe Text
                                    nextFirstErr = job.rjFirstError <|> Just (prefixFileNameForError cand.zipCandPath (formatValidationError env.messages vErr))

                                    nextJob :: RestoreJobState
                                    nextJob = job
                                        { rjFailedCount = nextFailed
                                        , rjFirstError  = nextFirstErr
                                        , rjSource      = advancedSource
                                        }
                                modify $ \ s -> s
                                    { backupZip = s.backupZip
                                        { restoreProgress   = Just (doneCnt, job.rjTotalCount)
                                        , restoreLiveCounts = (job.rjCreatedCount, job.rjSkippedCount, nextFailed)
                                        , restoreFirstError = nextFirstErr
                                        }
                                    , activeBatchJob = Just (JobRestore nextJob)
                                    }
                                stepRestore env seqNo nextJob
                            Right createReq -> do
                                let nextJob :: RestoreJobState
                                    nextJob = job { rjSource = advancedSource }
                                modify (\ s -> s { activeBatchJob = Just (JobRestore nextJob) })
                                case st.authState of
                                    AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                                        withAuthedApi env (\ api -> BackupZipAct . RestoreItemCompleted seqNo rSeq <$> createDocument api session.csrfToken createReq)
                                    _ -> case currentUserId st of
                                        Nothing -> pure ()
                                        Just uid -> do
                                            let nextSeq :: Int
                                                nextSeq = st.localDocSeq + 1
                                            modify (\ s -> s { localDocSeq = nextSeq })
                                            io $ do
                                                now <- env.getCurrentUtcTime
                                                eSaved <- persistOfflineCreatedRequest env uid now nextSeq createReq
                                                pure (BackupZipAct (RestoreOfflineItemSaved seqNo rSeq eSaved))
        _ -> pure ()

-- | 'MultiImportFinished' アクションを処理する: 複数ファイル一括インポートの完了結果 (セッション世代番号, 認証エラー / (作成文書一覧, 失敗件数, 先頭エラー))
handleMultiImportFinished ::
       ClientEnv
    -> SessionSeq
    -> Either ApiClientError ([Document], Int, Maybe Text)
    -> Effect () () ClientState ClientAction
handleMultiImportFinished env seqNo eRes =
    guardAuthResponse env seqNo eRes $ do
        stBefore <- get
        let shouldReloadList :: Bool
            shouldReloadList = stBefore.pendingListReloadAfterImport
        case eRes of
            Left apiErr ->
                modify $ \ s -> s
                    { isImportingDocument          = False
                    , pendingListReloadAfterImport = False
                    , pendingImportDiscardDocId    = Nothing
                    , lastError                    = Just (formatApiClientError env.messages apiErr)
                    }
            Right (createdDocs, failCount, mFirstErr) -> do
                let lastCreated :: Maybe Document
                    lastCreated = case reverse createdDocs of
                        (d : _) -> Just d
                        []      -> Nothing

                    okCount :: Int
                    okCount = length createdDocs

                    mDiscardOldId :: Maybe DocumentId
                    mDiscardOldId = if okCount > 0 then stBefore.pendingImportDiscardDocId else Nothing

                    failSuffix :: Text
                    failSuffix
                        | failCount == 0 = ""
                        | otherwise =
                            env.messages.noticeBulkFailCountPrefix
                                <> Txt.pack (show failCount)
                                <> env.messages.noticeBulkFailCountSuffix
                                <> maybe "" (": " <>) mFirstErr
                                <> env.messages.noticeBulkFailDetailClose

                    summaryNotice :: Maybe (NoticePersistence, Text)
                    summaryNotice
                        | okCount == 0 = Nothing
                        | otherwise =
                            let persist :: NoticePersistence
                                persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                            in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeMultiImportSuffix <> failSuffix)

                    summaryErr :: Maybe Text
                    summaryErr
                        | okCount > 0 || failCount == 0 = Nothing
                        | otherwise = Just $ case mFirstErr of
                            Just detail -> detail
                            Nothing     -> env.messages.errImportFailedPrefix <> " (" <> Txt.pack (show failCount) <> ")"
                modify $ \ s ->
                    let base :: ClientState
                        base = case lastCreated of
                            Just doc -> applyDocumentCreated env.messages (Right doc) s
                            Nothing  -> s
                    in  base
                            { isImportingDocument          = False
                            , pendingListReloadAfterImport = False
                            , pendingImportDiscardDocId    = Nothing
                            , storedDrafts                 = maybe base.storedDrafts (`Map.delete` base.storedDrafts) mDiscardOldId
                            , filterState                  = if shouldReloadList && okCount > 0 then defaultFilterState else base.filterState
                            , lastError                    = summaryErr
                            }
                            & setMaybeNotice summaryNotice
                for_ (currentUserId stBefore) $ \ uid ->
                    for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
                for_ lastCreated $ \ doc -> do
                    modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                    syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                    syncEditorFromCurrentState env False
                for_ createdDocs (cacheDocumentLocally env)
                when (okCount > 0) $ do
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env

-- | 'MultiImportFileRead' アクションを処理する: 複数ファイル逐次インポートの 1 ファイル読込結果
handleMultiImportFileRead ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq MultiImportTag
    -> FilePickResult
    -> Effect () () ClientState ClientAction
handleMultiImportFileRead env seqNo importSeq readRes = do
    st <- get
    case st.activeBatchJob of
        Just (JobMultiImport job)
            | st.authSessionSeq == seqNo
            , st.isImportingDocument
            , st.multiImport.multiImportSeq == importSeq
            , job.jobSeq == importSeq ->
                case readRes of
                    FilePickSelected imported ->
                        case prepareImportedDocumentRequestWithFrontmatter job.parseFrontmatter imported job.targetFolder job.targetTags of
                            Left importErr -> do
                                let detail :: Text
                                    detail = formatFileImportError env.messages (withImportFileName imported.fileName importErr)
                                recordSequentialMultiImportFailure detail (job.currentIndex + 1) job.totalFiles
                                stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
                            Right createReq -> do
                                let nextJob :: MultiImportJobState
                                    nextJob = job { currentFileName = imported.fileName }
                                modify (\ s -> s { activeBatchJob = Just (JobMultiImport nextJob) })
                                case st.authState of
                                    AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                                        withAuthedApi env (\ api -> BackupZipAct . MultiImportItemCompleted seqNo importSeq <$> createDocument api session.csrfToken createReq)
                                    _ -> case currentUserId st of
                                        Nothing -> do
                                            io_ (env.fileTransfer.abortImportSession job.handle)
                                            finalizeSequentialMultiImport env False False False
                                        Just uid -> do
                                            let nextSeq :: Int
                                                nextSeq = st.localDocSeq + 1
                                            modify (\ s -> s { localDocSeq = nextSeq })
                                            io $ do
                                                now <- env.getCurrentUtcTime
                                                eSaved <- persistOfflineCreatedRequest env uid now nextSeq createReq
                                                pure (BackupZipAct (MultiImportOfflineItemSaved seqNo importSeq eSaved))
                    FilePickError importErr -> do
                        let detail :: Text
                            detail = formatFileImportError env.messages importErr
                        recordSequentialMultiImportFailure detail (job.currentIndex + 1) job.totalFiles
                        stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
                    _ -> do
                        recordSequentialMultiImportFailure env.messages.errImportFailedPrefix (job.currentIndex + 1) job.totalFiles
                        stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
        _ -> pure ()

-- | 'MultiImportItemCompleted' アクションを処理する: オンライン複数ファイル逐次インポートの 1 件作成完了応答
handleMultiImportItemCompleted ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq MultiImportTag
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleMultiImportItemCompleted env seqNo importSeq eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        case st.activeBatchJob of
            Just (JobMultiImport job)
                | st.isImportingDocument
                , st.multiImport.multiImportSeq == importSeq
                , job.jobSeq == importSeq ->
                    case eDoc of
                        Right createdDoc -> do
                            cacheDocumentLocally env createdDoc
                            modify $ \ s ->
                                let (okCnt, failCnt) = s.multiImport.multiImportLiveCounts
                                in  s
                                        { multiImport = s.multiImport
                                            { multiImportProgress   = Just (job.currentIndex + 1, job.totalFiles)
                                            , multiImportLiveCounts = (okCnt + 1, failCnt)
                                            , multiImportLastDoc    = Just createdDoc
                                            }
                                        }
                            stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
                        Left apiErr -> do
                            let detail :: Text
                                detail = prefixFileNameForError job.currentFileName (formatApiClientError env.messages apiErr)
                            recordSequentialMultiImportFailure detail (job.currentIndex + 1) job.totalFiles
                            if isBackupRestoreQuotaError apiErr
                                then do
                                    io_ (env.fileTransfer.abortImportSession job.handle)
                                    finalizeSequentialMultiImport env False True False
                                else if isBackupRestoreNetworkError apiErr
                                    then do
                                        io_ (env.fileTransfer.abortImportSession job.handle)
                                        finalizeSequentialMultiImport env False False True
                                    else stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
            _ -> case eDoc of
                Right createdDoc -> do
                    cacheDocumentLocally env createdDoc
                    reloadDocumentsForCurrentFilter env
                    reloadTagsAndFolders env
                Left _ -> pure ()

-- | 'MultiImportOfflineItemSaved' アクションを処理する: オフライン複数ファイル逐次インポートの 1 件永続化応答
handleMultiImportOfflineItemSaved ::
       ClientEnv
    -> SessionSeq
    -> ReqSeq MultiImportTag
    -> Either Text (Document, PendingSyncSave, CachedDocument)
    -> Effect () () ClientState ClientAction
handleMultiImportOfflineItemSaved env seqNo importSeq eSaved = do
    st <- get
    when (st.authSessionSeq == seqNo) $
        case st.activeBatchJob of
            Just (JobMultiImport job)
                | st.isImportingDocument
                , st.multiImport.multiImportSeq == importSeq
                , job.jobSeq == importSeq ->
                    case eSaved of
                        Left dbErr -> do
                            recordSequentialMultiImportFailure (prefixFileNameForError job.currentFileName dbErr) (job.currentIndex + 1) job.totalFiles
                            io_ (env.fileTransfer.abortImportSession job.handle)
                            finalizeSequentialMultiImport env False False False
                        Right (localDoc, pendingItem, cachedRec) -> do
                            modify $ \ s ->
                                let (okCnt, failCnt) = s.multiImport.multiImportLiveCounts

                                    withLru :: ClientState
                                    withLru = insertCachedDocWithLru cachedRec s

                                    withPending :: ClientState
                                    withPending = withLru
                                        { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                        , multiImport  = withLru.multiImport
                                            { multiImportProgress   = Just (job.currentIndex + 1, job.totalFiles)
                                            , multiImportLiveCounts = (okCnt + 1, failCnt)
                                            , multiImportLastDoc    = Just localDoc
                                            }
                                        }
                                in  refreshOfflineSummariesInState withPending
                            stepSequentialMultiImport env seqNo (job { currentIndex = job.currentIndex + 1 })
            _ -> case eSaved of
                Right (_, pendingItem, cachedRec) -> do
                    modify $ \ s ->
                        let withLru :: ClientState
                            withLru = insertCachedDocWithLru cachedRec s

                            withPending :: ClientState
                            withPending = withLru
                                { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                }
                        in  refreshOfflineSummariesInState withPending
                    for_ (currentUserId st) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)
                Left _ -> pure ()

-- | 'CancelMultiImport' アクションを処理する: 進行中の複数ファイル逐次インポートを中断する
handleCancelMultiImport :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelMultiImport env = do
    st <- get
    when (st.isImportingDocument && isJust st.multiImport.multiImportProgress) $ do
        maybe (pure ()) (io_ . env.fileTransfer.abortImportSession) st.multiImport.multiImportHandle
        finalizeSequentialMultiImport env True False False

-- | 'ToggleImportParseFrontmatter' アクションを処理する: 通常 @.md@ インポート時の YAML Frontmatter 復元設定を切り替える
handleToggleImportParseFrontmatter :: Effect () () ClientState ClientAction
handleToggleImportParseFrontmatter =
    modify (\ s -> s { importParseFrontmatter = not s.importParseFrontmatter })

-- | 'FileDropped' アクションを処理する: ワークスペースへのドラッグ＆ドロップ取り込みを振り分ける
handleFileDropped :: ClientEnv -> FileDropEvent -> Effect () () ClientState ClientAction
handleFileDropped env dropEvt = do
    st <- get
    let isAuthed :: Bool
        isAuthed = isJust (currentUserProfile st) && isNothing st.publicShareView && not (isSwrPending st)

        canAcceptBackupDrop :: Bool
        canAcceptBackupDrop =
            isAuthed
                && not st.isLoggingOut
                && not (hasActiveBatchJob st)
                && not st.isCreatingDocument
                && isNothing st.duplicatingDocId
                && not st.bulkOrganize.isMutating
                && (not (hasBlockingModalOpen st) || st.backupZip.backupModalOpen)

        canAcceptTextDrop :: Bool
        canAcceptTextDrop =
            isAuthed
                && not st.isLoggingOut
                && not (hasBlockingModalOpen st)
                && not (hasActiveBatchJob st)
                && not st.isCreatingDocument
                && isNothing st.duplicatingDocId
                && not st.bulkOrganize.isMutating
    case dropEvt of
        FileDropBackupOrZip bzPick ->
            if not canAcceptBackupDrop
                then case bzPick of
                    BackupPickZip _ handle _ _ _ -> io_ (env.fileTransfer.abortZipImport handle)
                    _                            -> pure ()
                else do
                    let seqNo :: SessionSeq
                        seqNo = st.authSessionSeq
                    modify $ \ s -> s
                        { backupZip           = s.backupZip
                            { backupModalOpen = True
                            , zipExportError  = Nothing
                            }
                        , quickPalette = s.quickPalette
                            { commandPaletteOpen  = False
                            , commandPaletteQuery = ""
                            }
                        , settingsModalTab    = Nothing
                        , exportModalOpen     = False
                        , headerMenuOpen      = False
                        , listBottomMenuOpen  = False
                        , toolbarMenuOpen     = False
                        }
                    handleBackupOrZipFilePicked env seqNo bzPick
        FileDropMixedBackup _ ->
            when (canAcceptBackupDrop || canAcceptTextDrop) $
                modify (\ s -> s { lastError = Just env.messages.backupZipUi.errDropMixedBackup })
        FileDropUnsupported names ->
            when (canAcceptBackupDrop || canAcceptTextDrop) $ do
                let label :: Text
                    label = Txt.intercalate ", " (take 3 (filter (not . Txt.null) (map Txt.strip names)))
                    msg :: Text
                    msg = env.messages.backupZipUi.errDropUnsupportedPrefix <> label
                modify (\ s -> s { lastError = Just msg })
        FileDropTextPick pickRes unsupNames ->
            if not canAcceptTextDrop
                then case pickRes of
                    FilePickSession handle _ -> io_ (env.fileTransfer.abortImportSession handle)
                    _                        -> pure ()
                else if isCurrentDocumentDirty st
                    then modify (\ s -> s { pendingNavigation = Just (NavDropImport pickRes unsupNames) })
                    else do
                        modify (\ s -> s { pendingImportDiscardDocId = Nothing })
                        handleImportFilePickedWithUnsupported env pickRes unsupNames

-- | 'DropImportConfirmed' アクションを処理する: 未保存確認ダイアログ経由で承認されたドラッグ＆ドロップテキストファイルを取り込む
handleDropImportConfirmed :: ClientEnv -> FilePickResult -> [Text] -> Effect () () ClientState ClientAction
handleDropImportConfirmed = handleImportFilePickedWithUnsupported

-- | 'ExportCurrentDocument' アクションを処理する: 現在編集中の文書を Markdown またはプレーンテキストとしてダウンロードする
handleExportCurrentDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleExportCurrentDocument env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just _  -> do
            let spec :: ExportSpec
                spec = buildExportSpec st.draft.titleInput st.draft.body st.draft.format
            io (ExportModalAct . ExportFinished spec.fileName <$> env.fileTransfer.exportFile spec)

-- | 'OpenExportModal' アクションを処理する: 形式変換エクスポートモーダルを開く
handleOpenExportModal :: Effect () () ClientState ClientAction
handleOpenExportModal =
    modify $ \ s ->
        if isJust s.selectedDocument && not (isSettingsModalBusy s)
            then
                let base :: ClientState
                    base = closeSettingsModalStateIfIdle s
                in  base
                        { exportModalOpen = True
                        , quickPalette = base.quickPalette
                            { commandPaletteOpen  = False
                            , commandPaletteQuery = ""
                            }
                        }
            else s

-- | 'CloseExportModal' アクションを処理する: 形式変換エクスポートモーダルを閉じる
handleCloseExportModal :: Effect () () ClientState ClientAction
handleCloseExportModal =
    modify (\ s -> s { exportModalOpen = False })

-- | 形式変換オプションを更新し、端末ローカルの 'DisplaySettings.lastExportOptions' へ永続化する (M67 Phase 3)。
updateExportOptionsAndPersist ::
       ClientEnv
    -> (ExportConversionOptions -> ExportConversionOptions)
    -> Effect () () ClientState ClientAction
updateExportOptionsAndPersist env f = do
    st <- get
    let nextOpts :: ExportConversionOptions
        nextOpts = f st.exportOptions

        nextDs :: DisplaySettings
        nextDs = st.displaySettings { device = st.displaySettings.device { lastExportOptions = nextOpts } }
    modify $ \ s -> s
        { exportOptions   = nextOpts
        , displaySettings = nextDs
        }
    io_ (env.offlineStore.saveDisplaySettings nextDs)

-- | 'SetExportTarget' アクションを処理する: 形式変換エクスポートの出力形式ターゲットを変更する
handleSetExportTarget :: ClientEnv -> ExportTarget -> Effect () () ClientState ClientAction
handleSetExportTarget env tgt =
    updateExportOptionsAndPersist env (\ opts -> opts { target = tgt })

-- | 'SetExportBoutenOption' アクションを処理する: 外部小説サイト向けテキスト出力時の傍点変換オプションを変更する
handleSetExportBoutenOption :: ClientEnv -> ExportBoutenOption -> Effect () () ClientState ClientAction
handleSetExportBoutenOption env bOpt =
    updateExportOptionsAndPersist env (\ opts -> opts { boutenOption = bOpt })

-- | 'SetExportHtmlBoutenStyle' アクションを処理する: HTML 出力時の傍点表現スタイルを変更する
handleSetExportHtmlBoutenStyle :: ClientEnv -> HtmlBoutenStyle -> Effect () () ClientState ClientAction
handleSetExportHtmlBoutenStyle env hStyle =
    updateExportOptionsAndPersist env (\ opts -> opts { htmlBoutenStyle = hStyle })

-- | 'SetExportHtmlWritingDirection' アクションを処理する: スタンドアロン HTML 出力時の書字方向 (横書き / 縦書き) を変更する
handleSetExportHtmlWritingDirection :: ClientEnv -> HtmlWritingDirection -> Effect () () ClientState ClientAction
handleSetExportHtmlWritingDirection env hDir =
    updateExportOptionsAndPersist env (\ opts -> opts { htmlWritingDirection = hDir })

-- | 'ToggleExportStripMarkdown' アクションを処理する: 外部テキスト出力時の Markdown 装飾除去チェックを切り替える
handleToggleExportStripMarkdown :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleExportStripMarkdown env =
    updateExportOptionsAndPersist env (\ opts -> opts { stripMarkdown = not opts.stripMarkdown })

-- | 'ExecuteConvertedExport' アクションを処理する: 形式変換エクスポートモーダルで選択した設定でファイルをダウンロードする
handleExecuteConvertedExport :: ClientEnv -> Effect () () ClientState ClientAction
handleExecuteConvertedExport env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just _  -> do
            let spec :: ExportSpec
                spec = buildConvertedExportSpecWithGfmBreaks st.displaySettings.device.markdownGfmBreaks st.draft.titleInput st.draft.body st.draft.format st.exportOptions
            modify (\ s -> s { exportModalOpen = False })
            io (ExportModalAct . ExportFinished spec.fileName <$> env.fileTransfer.exportFile spec)

-- | 'CopyConvertedExport' アクションを処理する: 形式変換エクスポートモーダルで選択した設定の変換結果をクリップボードへコピーする
handleCopyConvertedExport :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyConvertedExport env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just _  -> do
            let spec :: ExportSpec
                spec = buildConvertedExportSpecWithGfmBreaks st.displaySettings.device.markdownGfmBreaks st.draft.titleInput st.draft.body st.draft.format st.exportOptions
            modify (\ s -> s { exportModalOpen = False })
            io (ExportModalAct . ConvertedExportCopied st.authSessionSeq <$> env.fileTransfer.copyText spec.content)

-- | 'ConvertedExportCopied' アクションを処理する: 形式変換結果のクリップボードコピー完了結果受信 (認証世代番号, 成否)
handleConvertedExportCopied :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleConvertedExportCopied env seqNo eRes = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eRes of
        Right () ->
            modify $ \ s -> setAutoDismissNotice env.messages.noticeConvertedExportCopied s
                { lastError = Nothing
                }
        Left errTxt ->
            modify (\ s -> s { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })

-- | 'CopyConvertedRichHtml' アクションを処理する: スタンドアロン HTML 出力をリッチテキスト (@text/html@) としてクリップボードへコピーする (M67 Phase 3)
handleCopyConvertedRichHtml :: ClientEnv -> Effect () () ClientState ClientAction
handleCopyConvertedRichHtml env = do
    st <- get
    case st.selectedDocument of
        Nothing -> pure ()
        Just _  -> do
            let (htmlFrag, plainFallback) =
                    buildConvertedRichHtmlPayload st.displaySettings.device.markdownGfmBreaks st.draft.body st.draft.format st.exportOptions
            modify (\ s -> s { exportModalOpen = False })
            io (ExportModalAct . ConvertedRichHtmlCopied st.authSessionSeq <$> env.fileTransfer.copyRichHtml htmlFrag plainFallback)

-- | 'ConvertedRichHtmlCopied' アクションを処理する: リッチテキスト (HTML) コピー完了結果受信 (認証世代番号, 成否, M67 Phase 3)
handleConvertedRichHtmlCopied :: ClientEnv -> SessionSeq -> Either Text () -> Effect () () ClientState ClientAction
handleConvertedRichHtmlCopied env seqNo eRes = do
    st <- get
    when (seqNo == st.authSessionSeq) $ case eRes of
        Right () ->
            modify $ \ s -> setAutoDismissNotice env.messages.editorToolsUi.noticeRichHtmlCopied s
                { lastError = Nothing
                }
        Left errTxt ->
            modify (\ s -> s { lastError = Just (env.messages.errCopyFailedPrefix <> errTxt) })

-- | 'ExportFinished' アクションを処理する: エクスポート処理の結果受信 (ファイル名, 成否)
handleExportFinished :: ClientEnv -> Text -> Either Text () -> Effect () () ClientState ClientAction
handleExportFinished env fileName eRes = case eRes of
    Right () ->
        modify $ \ s -> setAutoDismissNotice (env.messages.noticeExportedPrefix <> fileName) s
            { lastError = Nothing
            }
    Left errMsg ->
        modify $ \ s -> s
            { lastError = Just (env.messages.errExportFailedPrefix <> " (" <> errMsg <> ")")
            }

-- | 'RequestImportDocument' アクションを処理する: ローカルファイルからのインポート開始要求 (未保存変更があれば確認ダイアログ)
handleRequestImportDocument :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestImportDocument env = do
    st <- get
    if isNothing (currentUserProfile st)
        || isSwrPending st
        || hasActiveBatchJob st
        || st.isCreatingDocument
        || isJust st.duplicatingDocId
        || st.bulkOrganize.isMutating
        || st.isLoggingOut
        then pure ()
        else do
            when st.backupZip.backupModalOpen $
                modify (\ s -> s { backupZip = s.backupZip { backupModalOpen = False } })
            if isCurrentDocumentDirty st
                then modify (\ s -> s { pendingNavigation = Just NavImportDocument })
                else do
                    modify (\ s -> s { pendingImportDiscardDocId = Nothing })
                    executeNavigation env NavImportDocument

-- | 'ImportFilePicked' アクションを処理する: ファイル選択ダイアログからの読み込み結果受信
handleImportFilePicked :: ClientEnv -> FilePickResult -> Effect () () ClientState ClientAction
handleImportFilePicked env pickRes =
    handleImportFilePickedWithUnsupported env pickRes []

handleImportFilePickedWithUnsupported :: ClientEnv -> FilePickResult -> [Text] -> Effect () () ClientState ClientAction
handleImportFilePickedWithUnsupported env pickRes unsupNames = case pickRes of
    FilePickCancelled ->
        modify (\ s -> s { pendingImportDiscardDocId = Nothing })
    FilePickError err ->
        modify (\ s -> s { pendingImportDiscardDocId = Nothing, lastError = Just (formatFileImportError env.messages err) })
    FilePickSession handle fileNames -> do
        st <- get
        let fromTrash :: Bool
            fromTrash = st.filterState.status == StatusTrashed

            targetFolder :: Maybe FolderPath
            targetFolder = if fromTrash then Nothing else selectedFolderPath st.filterState

            targetTags :: TagSet
            targetTags =
                if fromTrash || st.filterState.untaggedOnly
                    then emptyTagSet
                    else fromRight emptyTagSet (mkTagSet st.filterState.selectedTags)

            canStart :: Bool
            canStart =
                isJust (currentUserId st)
                    && not (hasActiveBatchJob st)
                    && not st.isCreatingDocument
                    && not st.isLoggingOut
        if not canStart
            then do
                io_ (env.fileTransfer.abortImportSession handle)
                modify (\ s -> s { pendingImportDiscardDocId = Nothing })
            else startSequentialMultiImport env st.authSessionSeq fromTrash targetFolder targetTags handle fileNames unsupNames
    FilePickSelectedMany importedFiles readErrors -> do
        st <- get
        let fromTrash :: Bool
            fromTrash = st.filterState.status == StatusTrashed

            targetFolder :: Maybe FolderPath
            targetFolder = if fromTrash then Nothing else selectedFolderPath st.filterState

            targetTags :: TagSet
            targetTags =
                if fromTrash || st.filterState.untaggedOnly
                    then emptyTagSet
                    else fromRight emptyTagSet (mkTagSet st.filterState.selectedTags)

            seqNo :: SessionSeq
            seqNo = st.authSessionSeq

            parseFm :: Bool
            parseFm = st.importParseFrontmatter

            unsupErrs :: [Text]
            unsupErrs = map (\ fn -> prefixFileNameForError fn env.messages.backupZipUi.errDropUnsupportedFile) unsupNames
        case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not (hasActiveBatchJob st)
                    && not st.isCreatingDocument
                    && not st.isLoggingOut -> do
                    modify $ \ s -> s
                        { isImportingDocument          = True
                        , pendingListReloadAfterImport = fromTrash
                        , lastError                    = Nothing
                        , statusNotice                 = Nothing
                        }
                    withAuthedApi env $ \ api -> BackupZipAct . MultiImportFinished seqNo <$>
                        runMultiImport env.messages parseFm api session.csrfToken targetFolder targetTags importedFiles (map (formatFileImportError env.messages) readErrors <> unsupErrs)
            _ | Just uid <- currentUserId st
              , not (hasActiveBatchJob st)
              , not st.isCreatingDocument
              , not st.isLoggingOut ->
                runOfflineLocalImport env uid seqNo fromTrash targetFolder targetTags parseFm importedFiles (map (formatFileImportError env.messages) readErrors <> unsupErrs)
            _ -> modify (\ s -> s { pendingImportDiscardDocId = Nothing })
    FilePickSelected imported -> do
        st <- get
        let fromTrash :: Bool
            fromTrash = st.filterState.status == StatusTrashed

            targetFolder :: Maybe FolderPath
            targetFolder = if fromTrash then Nothing else selectedFolderPath st.filterState

            targetTags :: TagSet
            targetTags =
                if fromTrash || st.filterState.untaggedOnly
                    then emptyTagSet
                    else fromRight emptyTagSet (mkTagSet st.filterState.selectedTags)

            parseFm :: Bool
            parseFm = st.importParseFrontmatter
        case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not (hasActiveBatchJob st)
                    && not st.isCreatingDocument
                    && not st.isLoggingOut ->
                    case prepareImportedDocumentRequestWithFrontmatter parseFm imported targetFolder targetTags of
                        Left err ->
                            modify (\ s -> s { pendingImportDiscardDocId = Nothing, lastError = Just (formatFileImportError env.messages (withImportFileName imported.fileName err)) })
                        Right createReq -> do
                            modify $ \ s -> s
                                { isImportingDocument          = True
                                , pendingListReloadAfterImport = fromTrash
                                , lastError                    = Nothing
                                , statusNotice                 = Nothing
                                }
                            withAuthedApi env (\ api -> BackupZipAct . DocumentImported st.authSessionSeq imported.fileName <$> createDocument api session.csrfToken createReq)
            _ | Just uid <- currentUserId st
              , not (hasActiveBatchJob st)
              , not st.isCreatingDocument
              , not st.isLoggingOut ->
                runOfflineLocalImport env uid st.authSessionSeq fromTrash targetFolder targetTags parseFm [imported] []
            _ -> modify (\ s -> s { pendingImportDiscardDocId = Nothing })

-- | 'OfflineImportCreated' アクションを処理する: オフラインインポート (@local-*@) の作成・永続化完了応答 (認証世代, 作成レコード群, 失敗件数, 先頭エラー)
handleOfflineImportCreated ::
       ClientEnv
    -> SessionSeq
    -> [(Document, PendingSyncSave, CachedDocument)]
    -> Int
    -> Maybe Text
    -> Effect () () ClientState ClientAction
handleOfflineImportCreated env seqNo createdTuples failCount mFirstErr = do
    stBefore <- get
    when (seqNo == stBefore.authSessionSeq && isJust (currentUserProfile stBefore)) $ do
        let okCount :: Int
            okCount = length createdTuples

            mDiscardOldId :: Maybe DocumentId
            mDiscardOldId = if okCount > 0 then stBefore.pendingImportDiscardDocId else Nothing

            mLastDoc :: Maybe Document
            mLastDoc = case reverse createdTuples of
                ((d, _, _) : _) -> Just d
                []              -> Nothing

            failSuffix :: Text
            failSuffix
                | failCount == 0 = ""
                | otherwise =
                    env.messages.noticeBulkFailCountPrefix
                        <> Txt.pack (show failCount)
                        <> env.messages.noticeBulkFailCountSuffix
                        <> maybe "" (": " <>) mFirstErr
                        <> env.messages.noticeBulkFailDetailClose

            summaryNotice :: Maybe (NoticePersistence, Text)
            summaryNotice
                | okCount == 0 = Nothing
                | otherwise =
                    let persist :: NoticePersistence
                        persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                    in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeMultiImportSuffix <> failSuffix)

            summaryErr :: Maybe Text
            summaryErr
                | okCount > 0 || failCount == 0 = Nothing
                | otherwise = Just $ case mFirstErr of
                    Just detail -> detail
                    Nothing     -> env.messages.errImportFailedPrefix <> " (" <> Txt.pack (show failCount) <> ")"
        modify $ \ s ->
            let withSelected :: ClientState
                withSelected = case mLastDoc of
                    Just doc -> applyDocumentCreated env.messages (Right doc) s
                    Nothing  -> s

                withCaches :: ClientState
                withCaches = foldl'
                    (\ acc (_, ps, cd) ->
                        let accLru :: ClientState
                            accLru = insertCachedDocWithLru cd acc
                        in  accLru { pendingSaves = enqueuePendingSave ps accLru.pendingSaves }
                    )
                    withSelected
                    createdTuples

                nextFilter :: FilterState
                nextFilter =
                    if stBefore.pendingListReloadAfterImport && okCount > 0
                        then defaultFilterState
                        else withCaches.filterState

                base :: ClientState
                base = withCaches
                    { isImportingDocument          = False
                    , pendingListReloadAfterImport = False
                    , pendingImportDiscardDocId    = Nothing
                    , storedDrafts                 = maybe withCaches.storedDrafts (`Map.delete` withCaches.storedDrafts) mDiscardOldId
                    , filterState                  = nextFilter
                    , pendingOfflineWrites         = withCaches.pendingOfflineWrites + okCount
                    , lastError                    = summaryErr
                    }
                    & setMaybeNotice summaryNotice
            in  case currentUserId base of
                    Just uid | okCount > 0 ->
                        let cachedTags :: [Tag]
                            cachedTags = collectCachedTagsByStatus uid base.filterState.status base.cachedDocSummaries
                            cachedFolderRes :: FolderListResponse
                            cachedFolderRes = collectFolderListFromSummaries uid base.filterState.status base.cachedDocSummaries
                            activeSummaries :: [DocumentSummary]
                            activeSummaries = filterOfflineSummariesForState uid base
                        in  base
                                { availableTags         = cachedTags
                                , availableFolders      = cachedFolderRes.folders
                                , folderCountsResponse  = cachedFolderRes
                                , documentSummaries     = if base.isServingOfflineCache || base.networkStatus == NetworkOffline then activeSummaries else base.documentSummaries
                                , totalDocuments        = if base.isServingOfflineCache || base.networkStatus == NetworkOffline then length activeSummaries else base.totalDocuments
                                , isServingOfflineCache = base.isServingOfflineCache || base.networkStatus == NetworkOffline || isNothing (currentAuthSession base)
                                }
                    _ -> base
        for_ (currentUserId stBefore) $ \ uid ->
            for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
        for_ createdTuples $ \ (doc, ps, cd) ->
            io $ do
                eCache <- env.offlineStore.putCachedDocument cd
                eWrite <- env.offlineStore.putPendingSave ps
                when (isRight eWrite) (env.offlineStore.broadcastTabEvent (TabPendingUpdated ps.ownerId))
                pure (OfflineSyncAct (OfflineWriteChecked seqNo (Just doc.id) (eWrite >> eCache)))
        for_ mLastDoc $ \ doc -> do
            modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
            syncBrowserUrl env HistoryPush (RouteDocument doc.id)
            syncEditorFromCurrentState env False
            io_ (env.sendEditorCmd CmdFocus)

-- | 'DocumentImported' アクションを処理する: インポートに伴う @POST /api/documents@ の結果受信 (認証セッション世代番号, 元ファイル名, 結果)
handleDocumentImported ::
       ClientEnv
    -> SessionSeq
    -> Text
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleDocumentImported env seqNo fileName eDoc =
    guardAuthResponse env seqNo eDoc $ do
        stBefore <- get
        let shouldReloadList :: Bool
            shouldReloadList = stBefore.pendingListReloadAfterImport

            mDiscardOldId :: Maybe DocumentId
            mDiscardOldId = case eDoc of
                Right _ -> stBefore.pendingImportDiscardDocId
                Left _  -> Nothing
        modify $ \ s ->
            let base :: ClientState
                base = (applyDocumentCreated env.messages eDoc s)
                    { isImportingDocument          = False
                    , pendingListReloadAfterImport = False
                    , pendingImportDiscardDocId    = Nothing
                    , storedDrafts                 = maybe s.storedDrafts (`Map.delete` s.storedDrafts) mDiscardOldId
                    }
            in  case eDoc of
                    Right _ -> setAutoDismissNotice (env.messages.noticeImportedPrefix <> fileName) base
                        { filterState = if shouldReloadList then defaultFilterState else base.filterState
                        }
                    Left apiErr -> base
                        { lastError = Just (prefixFileNameForError fileName (formatApiClientError env.messages apiErr))
                        }
        for_ (currentUserId stBefore) $ \ uid ->
            for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
        syncEditorFromCurrentState env False
        case eDoc of
            Right doc -> do
                modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
                cacheDocumentLocally env doc
                syncBrowserUrl env HistoryPush (RouteDocument doc.id)
                when shouldReloadList (reloadDocumentsForCurrentFilter env)
                reloadTagsAndFolders env
                io_ (env.sendEditorCmd CmdFocus)
            Left _ -> pure ()

runOfflineLocalImport ::
       ClientEnv
    -> UserId
    -> SessionSeq
    -> Bool
    -> Maybe FolderPath
    -> TagSet
    -> Bool
    -> [ImportedFile]
    -> [Text]
    -> Effect () () ClientState ClientAction
runOfflineLocalImport env uid seqNo fromTrash targetFolder targetTags parseFm importedFiles readErrors = do
    st <- get
    let startSeq :: Int
        startSeq = st.localDocSeq

        fileCount :: Int
        fileCount = length importedFiles
    modify $ \ s -> s
        { isImportingDocument          = True
        , pendingListReloadAfterImport = fromTrash
        , localDocSeq                  = startSeq + fileCount
        , lastError                    = Nothing
        , statusNotice                 = Nothing
        }
    io $ do
        now <- env.getCurrentUtcTime
        let stepFile ::
                   (Int, [(Document, PendingSyncSave, CachedDocument)], Int, [Text])
                -> ImportedFile
                -> (Int, [(Document, PendingSyncSave, CachedDocument)], Int, [Text])
            stepFile (seqIdx, accDocs, accFail, accErrs) imported =
                case prepareImportedDocumentRequestWithFrontmatter parseFm imported targetFolder targetTags of
                    Left importErr ->
                        let msg :: Text
                            msg = formatFileImportError env.messages (withImportFileName imported.fileName importErr)
                        in  (seqIdx + 1, accDocs, accFail + 1, accErrs <> [msg])
                    Right createReq ->
                        case mkLocalDocumentId now seqIdx of
                            Left _ ->
                                let msg :: Text
                                    msg = prefixFileNameForError imported.fileName env.messages.errImportFailedPrefix
                                in  (seqIdx + 1, accDocs, accFail + 1, accErrs <> [msg])
                            Right localId ->
                                let localDoc :: Document
                                    localDoc = Document
                                        { summary = DocumentSummary
                                            { id        = localId
                                            , title     = createReq.title
                                            , format    = createReq.format
                                            , folder    = createReq.folder
                                            , tags      = createReq.tags
                                            , lifecycle = DocActive createReq.isPinned
                                            , revision  = initialRevisionNumber
                                            , createdAt = now
                                            , updatedAt = now
                                            }
                                        , body = createReq.body
                                        }

                                    pendingItem :: PendingSyncSave
                                    pendingItem = PendingSyncSave
                                        { docId         = localId
                                        , ownerId       = uid
                                        , title         = createReq.title
                                        , body          = createReq.body
                                        , format        = createReq.format
                                        , folder        = createReq.folder
                                        , tags          = createReq.tags
                                        , isPinned      = Just createReq.isPinned
                                        , baseRevision  = initialRevisionNumber
                                        , baseUpdatedAt = Just now
                                        , baseMetadata  = Just (BaseMetadataSnapshot createReq.folder createReq.tags (Just createReq.isPinned))
                                        , isLocalCreate = True
                                        , queuedAt      = now
                                        , revisionNote  = createReq.revisionNote
                                        , snapshotLabel = createReq.snapshotLabel
                                        }

                                    cachedRec :: CachedDocument
                                    cachedRec = CachedDocument
                                        { ownerId  = uid
                                        , document = localDoc
                                        , cachedAt = now
                                        }
                                in  (seqIdx + 1, (localDoc, pendingItem, cachedRec) : accDocs, accFail, accErrs)

            (_, createdTuplesRev, totalFails, allErrs) =
                foldl' stepFile (startSeq + 1, [], length readErrors, readErrors) importedFiles
        pure (BackupZipAct (OfflineImportCreated seqNo (reverse createdTuplesRev) totalFails (summarizeImportErrors allErrs)))

startBulkExportBodyFetch :: ClientEnv -> SessionSeq -> BulkExportOnlineJob -> [DocumentSummary] -> Effect () () ClientState ClientAction
startBulkExportBodyFetch env seqNo job summaries = do
    st <- get
    let deduped :: [DocumentSummary]
        deduped = go Set.empty summaries
          where
            go :: Set DocumentId -> [DocumentSummary] -> [DocumentSummary]
            go _ [] = []
            go seen (x : xs)
                | Set.member x.id seen = go seen xs
                | otherwise            = x : go (Set.insert x.id seen) xs

        seenServerIds :: Set DocumentId
        seenServerIds = Set.fromList (map (.id) deduped)

        localOnlyPending :: [PendingSyncSave]
        localOnlyPending = case currentUserId st of
            Nothing  -> []
            Just uid ->
                [ ps
                | ps <- Map.elems st.pendingSaves
                , ps.ownerId == uid
                , not (Set.member ps.docId seenServerIds)
                ]

        totalCnt :: Int
        totalCnt = length deduped + length localOnlyPending
    if totalCnt == 0
        then io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Right 0)))))
        else do
            let (incTrashed, incRevs) = st.bulkExport.bulkExportOptions

                nextJob :: BulkExportOnlineJob
                nextJob = job
                    { beoTotalCount = totalCnt
                    , beoStage      = BulkOnlineStartingStream deduped localOnlyPending
                    }
            modify $ \ s -> s
                { bulkExport     = s.bulkExport { bulkExportProgress = Just (0, totalCnt) }
                , activeBatchJob = Just (JobBulkExportOnline nextJob)
                }
            io $ do
                now <- env.getCurrentUtcTime
                eHandle <- env.fileTransfer.beginBulkExportWithOptions now incTrashed incRevs
                pure (BackupZipAct (BulkExportStreamStarted seqNo job.beoJobSeq eHandle))

appendOrFetchBulkExportRevisions ::
       ClientEnv
    -> SessionSeq
    -> BulkExportOnlineJob
    -> JsHandle BulkStreamTag
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Document
    -> Effect () () ClientState ClientAction
appendOrFetchBulkExportRevisions env seqNo job handle remaining localOnlyPending effectiveDoc = do
    st <- get
    let (_, incRevs) = st.bulkExport.bulkExportOptions
    if incRevs && not (isLocalDocumentId effectiveDoc.id)
        then do
            let firstLim :: Maybe ListLimit
                firstLim = either (const Nothing) Just (mkListLimit (min 100 maxBackupRevisionsPerDoc))

                nextJob :: BulkExportOnlineJob
                nextJob = job
                    { beoStage = BulkOnlineLoadingRevs handle effectiveDoc remaining localOnlyPending []
                    }
            modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
            withAuthedApi env $ \ api ->
                BackupZipAct . BulkExportDocRevisionsLoaded seqNo job.beoJobSeq
                    <$> listDocumentRevisions api effectiveDoc.id firstLim (Just defaultListOffsetValue)
        else do
            let nextJob :: BulkExportOnlineJob
                nextJob = job
                    { beoDoneCount = job.beoDoneCount + 1
                    , beoStage     = BulkOnlineStreaming handle remaining localOnlyPending
                    }
            modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
            io (BackupZipAct . BulkExportDocAppended seqNo job.beoJobSeq <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)

stepBulkExportRevisionDetail ::
       ClientEnv
    -> SessionSeq
    -> BulkExportOnlineJob
    -> JsHandle BulkStreamTag
    -> Document
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> [RevisionDetail]
    -> [RevisionNumber]
    -> Effect () () ClientState ClientAction
stepBulkExportRevisionDetail env seqNo job handle effectiveDoc remaining localOnlyPending accDetails [] = do
    let nextJob :: BulkExportOnlineJob
        nextJob = job
            { beoDoneCount = job.beoDoneCount + 1
            , beoStage     = BulkOnlineStreaming handle remaining localOnlyPending
            }
    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
    io (BackupZipAct . BulkExportDocAppended seqNo job.beoJobSeq <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc (Just (reverse accDetails)))
stepBulkExportRevisionDetail env seqNo job handle effectiveDoc remaining localOnlyPending accDetails (revNum : restRevNums) = do
    let nextJob :: BulkExportOnlineJob
        nextJob = job
            { beoStage = BulkOnlineLoadingRevDetails handle effectiveDoc remaining localOnlyPending accDetails restRevNums
            }
    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
    withAuthedApi env $ \ api ->
        BackupZipAct . BulkExportDocRevisionDetailLoaded seqNo job.beoJobSeq
            <$> getDocumentRevision api effectiveDoc.id revNum

-- | オンライン一括エクスポート (@POST /api/documents/batch-fetch@) で 1 リクエストにまとめる最大文書件数。
-- サーバ上限 (50 件) と 32-bit Wasm のピークメモリ負荷のバランスを取り 25 件とする (M77 RF-API-04)。
exportBatchFetchChunkSize :: Int
exportBatchFetchChunkSize = 25

isBatchFetchNotFoundError :: ApiClientError -> Bool
isBatchFetchNotFoundError (ClientApiError 404 _)                             = True
isBatchFetchNotFoundError (ClientApiError _ ApiError { code = ErrNotFound }) = True
isBatchFetchNotFoundError (ClientHttpError 404 _)                            = True
isBatchFetchNotFoundError _                                                  = False

overlayOwnedPending :: Maybe UserId -> Map DocumentId PendingSyncSave -> Document -> Document
overlayOwnedPending uidMay pendingMap doc =
    case uidMay >>= \ uid -> findOwnedPendingSave uid doc.id pendingMap of
        Just ps -> overlayPendingSaveOnDocument ps doc
        Nothing -> doc

prepareZipBatchEntries :: Set Text -> [Document] -> ([ZipEntrySpec], Set Text)
prepareZipBatchEntries initialUsed = go initialUsed []
  where
    go :: Set Text -> [ZipEntrySpec] -> [Document] -> ([ZipEntrySpec], Set Text)
    go used acc [] = (reverse acc, used)
    go used acc (d : ds) =
        let (spec, nextUsed) = prepareZipEntry used d
        in  go nextUsed (spec : acc) ds

takeUncachedExportBatch ::
       Bool
    -> Maybe UserId
    -> Map DocumentId CachedDocument
    -> Int
    -> [DocumentSummary]
    -> ([DocumentSummary], [DocumentSummary])
takeUncachedExportBatch checkOwner uidMay cachedDocs maxCount = go maxCount []
  where
    go :: Int -> [DocumentSummary] -> [DocumentSummary] -> ([DocumentSummary], [DocumentSummary])
    go 0 acc rest = (reverse acc, rest)
    go _ acc []   = (reverse acc, [])
    go n acc (sm : rest)
        | isCacheFresh sm = (reverse acc, sm : rest)
        | otherwise       = go (n - 1) (sm : acc) rest

    isCacheFresh :: DocumentSummary -> Bool
    isCacheFresh sm = case Map.lookup sm.id cachedDocs of
        Just cd ->
            (not checkOwner || Just cd.ownerId == uidMay)
                && cd.document.revision == sm.revision
                && cd.document.updatedAt == sm.updatedAt
                && cd.document.deletedAt == sm.deletedAt
        Nothing -> False

stepBulkExportBodyFetch ::
       ClientEnv
    -> SessionSeq
    -> BulkExportOnlineJob
    -> JsHandle BulkStreamTag
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepBulkExportBodyFetch env seqNo job handle remaining localOnlyPending = do
    st <- get
    when (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == job.beoJobSeq) $
        case remaining of
            [] -> do
                modify $ \ s -> s
                    { bulkExport     = s.bulkExport { bulkExportProgress = Just (job.beoTotalCount, job.beoTotalCount) }
                    , activeBatchJob = Just (JobBulkExportOnline job { beoStage = BulkOnlineStreaming handle [] localOnlyPending })
                    }
                io $ do
                    eRest <- appendPendingDocs handle localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortBulkExport handle
                            pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishBulkExport handle job.beoTotalCount
                            pure $ BackupZipAct $ BulkExportFinished seqNo $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right job.beoTotalCount
            (summary : rest) -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (job.beoDoneCount, job.beoTotalCount) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid summary.id st.pendingSaves
                case Map.lookup summary.id st.cachedDocuments of
                    Just cd
                        | cd.document.revision == summary.revision
                            && cd.document.updatedAt == summary.updatedAt
                            && cd.document.deletedAt == summary.deletedAt ->
                            let effectiveDoc :: Document
                                effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending
                            in  appendOrFetchBulkExportRevisions env seqNo job handle rest localOnlyPending effectiveDoc
                    _ ->
                        let (_, incRevs) = st.bulkExport.bulkExportOptions
                        in  case (not incRevs && not st.bulkExport.bulkBatchFetchUnsupported, currentAuthSession st) of
                                (True, Just session) -> do
                                    let (batchTargets, afterBatch) =
                                            takeUncachedExportBatch False uidMay st.cachedDocuments exportBatchFetchChunkSize (summary : rest)

                                        nextJob :: BulkExportOnlineJob
                                        nextJob = job
                                            { beoStage = BulkOnlineBatchFetching handle batchTargets afterBatch localOnlyPending
                                            }
                                    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
                                    withAuthedApi env $ \ api ->
                                        BackupZipAct . BulkExportBatchLoaded seqNo job.beoJobSeq
                                            <$> batchFetchDocuments api session.csrfToken (map (.id) batchTargets)
                                _ -> do
                                    let nextJob :: BulkExportOnlineJob
                                        nextJob = job
                                            { beoStage = BulkOnlineStreaming handle rest localOnlyPending
                                            }
                                    modify (\ s -> s { activeBatchJob = Just (JobBulkExportOnline nextJob) })
                                    withAuthedApi env (\ api -> BackupZipAct . BulkExportDocLoaded seqNo job.beoJobSeq <$> getDocument api summary.id)
  where
    appendPendingDocs :: JsHandle BulkStreamTag -> [PendingSyncSave] -> IO (Either Text ())
    appendPendingDocs _ [] = pure (Right ())
    appendPendingDocs h (ps : pss) = do
        eRes <- env.fileTransfer.appendBulkExportDocWithRevisions h (pendingSaveToDocument ps) Nothing
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendPendingDocs h pss

stepOfflineBulkExport ::
       ClientEnv
    -> SessionSeq
    -> BulkExportOfflineJob
    -> JsHandle BulkStreamTag
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepOfflineBulkExport env seqNo job handle remaining localOnlyPending = do
    st <- get
    when (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == job.befJobSeq) $
        case remaining of
            [] -> do
                modify $ \ s -> s
                    { bulkExport     = s.bulkExport { bulkExportProgress = Just (job.befTotalCount, job.befTotalCount) }
                    , activeBatchJob = Just (JobBulkExportOffline job { befStage = BulkOfflineStreaming handle Nothing [] localOnlyPending })
                    }
                io $ do
                    eRest <- appendPendingDocs handle localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortBulkExport handle
                            pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishBulkExport handle job.befTotalCount
                            pure $ BackupZipAct $ BulkExportFinished seqNo $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right job.befTotalCount
            (targetId : rest) -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (job.befDoneCount, job.befTotalCount) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves

                    (incTrashed, _) = st.bulkExport.bulkExportOptions
                case (uidMay, Map.lookup targetId st.cachedDocuments) of
                    (Just uid, Just cd) | cd.ownerId == uid && (incTrashed || not (isTrashed cd.document)) -> do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending

                            nextJob :: BulkExportOfflineJob
                            nextJob = job
                                { befDoneCount = job.befDoneCount + 1
                                , befStage     = BulkOfflineStreaming handle Nothing rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobBulkExportOffline nextJob) })
                        io (BackupZipAct . OfflineBulkExportDocAppended seqNo job.befJobSeq <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)
                    (Just uid, _) -> do
                        let nextJob :: BulkExportOfflineJob
                            nextJob = job
                                { befStage = BulkOfflineStreaming handle (Just targetId) rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobBulkExportOffline nextJob) })
                        io (BackupZipAct . OfflineBulkExportDocLoaded seqNo job.befJobSeq <$> env.offlineStore.getCachedDocument uid targetId)
                    (Nothing, _) ->
                        io_ (env.fileTransfer.abortBulkExport handle)
  where
    appendPendingDocs :: JsHandle BulkStreamTag -> [PendingSyncSave] -> IO (Either Text ())
    appendPendingDocs _ [] = pure (Right ())
    appendPendingDocs h (ps : pss) = do
        eRes <- env.fileTransfer.appendBulkExportDocWithRevisions h (pendingSaveToDocument ps) Nothing
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendPendingDocs h pss

buildZipListQuery :: ZipExportScope -> FilterState -> ListOffset -> DocumentListQuery
buildZipListQuery ZipScopeAllActive _ off = defaultDocumentListQuery
    { status = StatusActive
    , limit  = fromRight defaultListLimitValue (mkListLimit 100)
    , offset = off
    }
buildZipListQuery ZipScopeCurrentFilter flt off =
    let baseQuery :: DocumentListQuery
        baseQuery = case buildListQueryFromFilter (setFilterStatus StatusActive flt) of
            Right q -> q
            Left _  -> defaultDocumentListQuery
    in  baseQuery
            { status = StatusActive
            , limit  = fromRight defaultListLimitValue (mkListLimit 100)
            , offset = off
            }

filterPendingSavesForZipScope :: UserId -> ZipExportScope -> FilterState -> [PendingSyncSave] -> [PendingSyncSave]
filterPendingSavesForZipScope _ ZipScopeAllActive _ pss = pss
filterPendingSavesForZipScope uid ZipScopeCurrentFilter flt pss =
    let offlineFlt :: OfflineDocumentFilter
        offlineFlt = (filterStateToOfflineFilter flt) { offlineStatus = StatusActive }

        matchedIds :: Set DocumentId
        matchedIds = Set.fromList $ map (.id) $ filterCachedDocumentsByFilter
            uid
            offlineFlt
            [ CachedDocument uid (pendingSaveToDocument ps) ps.queuedAt | ps <- pss ]
    in  filter (\ ps -> Set.member ps.docId matchedIds) pss

selectOfflineZipTargets ::
       UserId
    -> ZipExportScope
    -> Maybe (Set DocumentId)
    -> ClientState
    -> [CachedDocumentSummary]
    -> ([DocumentId], [PendingSyncSave], [Maybe FolderPath])
selectOfflineZipTargets uid effectiveScope mBodyMatchIds st storedSummaries =
    let memActive :: Map DocumentId Document
        memActive = Map.fromList
            [ (cd.document.id, effectiveDoc)
            | cd <- Map.elems st.cachedDocuments
            , cd.ownerId == uid
            , not (isTrashed cd.document)
            , let effectiveDoc = case findOwnedPendingSave uid cd.document.id st.pendingSaves of
                      Just ps -> overlayPendingSaveOnDocument ps cd.document
                      Nothing -> cd.document
            ]

        storedActive :: Map DocumentId DocumentSummary
        storedActive = Map.fromList
            [ (cs.summary.id, effectiveSummary)
            | cs <- storedSummaries
            , cs.ownerId == uid
            , not (isSummaryTrashed cs.summary)
            , let effectiveSummary = case findOwnedPendingSave uid cs.summary.id st.pendingSaves of
                      Just ps ->
                          DocumentSummary
                              { id        = cs.summary.id
                              , title     = ps.title
                              , format    = ps.format
                              , folder    = ps.folder
                              , tags      = ps.tags
                              , lifecycle = case cs.summary.lifecycle of
                                  DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
                                  DocTrashed ts       -> DocTrashed ts
                              , revision  = cs.summary.revision
                              , createdAt = cs.summary.createdAt
                              , updatedAt = ps.queuedAt
                              }
                      Nothing -> cs.summary
            ]

        allCachedIdSet :: Set DocumentId
        allCachedIdSet = Set.union (Map.keysSet memActive) (Map.keysSet storedActive)

        rawLocalOnly :: [PendingSyncSave]
        rawLocalOnly =
            [ ps
            | ps <- Map.elems st.pendingSaves
            , ps.ownerId == uid
            , not (Set.member ps.docId allCachedIdSet)
            ]

        (selectedCachedIds, selectedLocalOnly) = case effectiveScope of
            ZipScopeAllActive ->
                (Set.toList allCachedIdSet, rawLocalOnly)
            ZipScopeCurrentFilter ->
                let offlineFlt :: OfflineDocumentFilter
                    offlineFlt = (filterStateToOfflineFilter st.filterState) { offlineStatus = StatusActive }

                    offlineFltNoSearch :: OfflineDocumentFilter
                    offlineFltNoSearch = offlineFlt { offlineRawSearch = "" }

                    parsedSearch :: ParsedSearchQuery
                    parsedSearch = parseSearchQueryText st.filterState.searchInput

                    memMatched :: [DocumentSummary]
                    memMatched = filterCachedDocumentsByFilter
                        uid
                        offlineFlt
                        [ CachedDocument uid doc doc.updatedAt | doc <- Map.elems memActive ]

                    summaryOnly :: [CachedDocumentSummary]
                    summaryOnly =
                        [ CachedDocumentSummary uid sm sm.updatedAt
                        | (did, sm) <- Map.toList storedActive
                        , not (Map.member did memActive)
                        ]

                    metaMatched :: [DocumentSummary]
                    metaMatched =
                        if isJust mBodyMatchIds && not (null parsedSearch.excludeTerms)
                            then []
                            else filterCachedSummariesByFilter
                                uid
                                offlineFlt
                                summaryOnly

                    -- IndexedDB 本文検索で一致したサマリもフォルダ・タグ・形式・ピン留め条件を満たす限り対象へ含める
                    bodyOnlyMatched :: [DocumentSummary]
                    bodyOnlyMatched = case mBodyMatchIds of
                        Nothing -> []
                        Just bodyIdSet ->
                            let bodySummaries :: [CachedDocumentSummary]
                                bodySummaries =
                                    [ cs
                                    | cs <- summaryOnly
                                    , Set.member cs.summary.id bodyIdSet
                                    ]
                            in  filterCachedSummariesByFilter
                                    uid
                                    offlineFltNoSearch
                                    bodySummaries

                    matchedCachedIdSet :: Set DocumentId
                    matchedCachedIdSet = Set.fromList (map (.id) (memMatched <> metaMatched <> bodyOnlyMatched))
                in  (Set.toList matchedCachedIdSet, filterPendingSavesForZipScope uid ZipScopeCurrentFilter st.filterState rawLocalOnly)

        cachedFolders :: [Maybe FolderPath]
        cachedFolders =
            [ case Map.lookup did memActive of
                Just d  -> d.folder
                Nothing -> Map.lookup did storedActive >>= (.folder)
            | did <- selectedCachedIds
            ]

        localFolders :: [Maybe FolderPath]
        localFolders = map (.folder) selectedLocalOnly
    in  (selectedCachedIds, selectedLocalOnly, cachedFolders <> localFolders)

startZipExportBodyFetch ::
       ClientEnv
    -> SessionSeq
    -> ZipExportOnlineJob
    -> [DocumentSummary]
    -> Effect () () ClientState ClientAction
startZipExportBodyFetch env seqNo job summaries = do
    st <- get
    let deduped :: [DocumentSummary]
        deduped = go Set.empty summaries
          where
            go :: Set DocumentId -> [DocumentSummary] -> [DocumentSummary]
            go _ [] = []
            go seen (x : xs)
                | Set.member x.id seen = go seen xs
                | otherwise            = x : go (Set.insert x.id seen) xs

        seenServerIds :: Set DocumentId
        seenServerIds = Set.fromList (map (.id) deduped)

        localOnlyPending :: [PendingSyncSave]
        localOnlyPending = case currentUserId st of
            Nothing  -> []
            Just uid ->
                let rawLocal :: [PendingSyncSave]
                    rawLocal =
                        [ ps
                        | ps <- Map.elems st.pendingSaves
                        , ps.ownerId == uid
                        , not (Set.member ps.docId seenServerIds)
                        ]
                in  filterPendingSavesForZipScope uid job.zeoScope st.filterState rawLocal

        totalCnt :: Int
        totalCnt = length deduped + length localOnlyPending
    if totalCnt == 0
        then io (pure (BackupZipAct (ZipExportFinished seqNo job.zeoJobSeq (Right (Right 0)))))
        else do
            let effectiveSummaryFolders :: [Maybe FolderPath]
                effectiveSummaryFolders =
                    [ case currentUserId st >>= \ uid -> findOwnedPendingSave uid sm.id st.pendingSaves of
                        Just ps -> ps.folder
                        Nothing -> sm.folder
                    | sm <- deduped
                    ]

                usedSeed :: Set Text
                usedSeed = collectZipDirectoryPaths (effectiveSummaryFolders <> map (.folder) localOnlyPending)

                nextJob :: ZipExportOnlineJob
                nextJob = job
                    { zeoTotalCount = totalCnt
                    , zeoStage      = ZipOnlineStartingStream deduped localOnlyPending usedSeed
                    }
            modify $ \ s -> s
                { backupZip      = s.backupZip { zipExportProgress = Just (0, totalCnt) }
                , activeBatchJob = Just (JobZipExportOnline nextJob)
                }
            io $ do
                now <- env.getCurrentUtcTime
                eHandle <- env.fileTransfer.beginZipExport now
                pure (BackupZipAct (ZipExportStreamStarted seqNo job.zeoJobSeq eHandle))

stepZipExportBodyFetch ::
       ClientEnv
    -> SessionSeq
    -> ZipExportOnlineJob
    -> JsHandle ZipStreamTag
    -> Set Text
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepZipExportBodyFetch env seqNo job handle usedPaths remaining localOnlyPending = do
    st <- get
    when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == job.zeoJobSeq) $
        case remaining of
            [] -> do
                modify $ \ s -> s
                    { backupZip      = s.backupZip { zipExportProgress = Just (job.zeoTotalCount, job.zeoTotalCount) }
                    , activeBatchJob = Just (JobZipExportOnline job { zeoStage = ZipOnlineStreaming handle usedPaths [] localOnlyPending })
                    }
                io $ do
                    eRest <- appendPendingZipDocs env handle usedPaths localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortZipExport handle
                            pure (BackupZipAct (ZipExportFinished seqNo job.zeoJobSeq (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishZipExport handle
                            pure $ BackupZipAct $ ZipExportFinished seqNo job.zeoJobSeq $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right job.zeoTotalCount
            (summary : rest) -> do
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (job.zeoDoneCount, job.zeoTotalCount) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid summary.id st.pendingSaves
                case Map.lookup summary.id st.cachedDocuments of
                    Just cd
                        | Just cd.ownerId == uidMay
                            && cd.document.revision == summary.revision
                            && cd.document.updatedAt == summary.updatedAt
                            && cd.document.deletedAt == summary.deletedAt -> do
                            let pinSyncedDoc :: Document
                                pinSyncedDoc = withDocumentSummary
                                    (\ sm -> sm { lifecycle = summary.lifecycle })
                                    cd.document

                                effectiveDoc :: Document
                                effectiveDoc = maybe pinSyncedDoc (`overlayPendingSaveOnDocument` pinSyncedDoc) mPending

                                (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc

                                nextJob :: ZipExportOnlineJob
                                nextJob = job
                                    { zeoDoneCount = job.zeoDoneCount + 1
                                    , zeoStage     = ZipOnlineStreaming handle nextUsed rest localOnlyPending
                                    }
                            modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline nextJob) })
                            io (BackupZipAct . ZipExportDocAppended seqNo job.zeoJobSeq <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                    _ ->
                        case (not st.backupZip.zipBatchFetchUnsupported, currentAuthSession st) of
                            (True, Just session) -> do
                                let (batchTargets, afterBatch) =
                                        takeUncachedExportBatch True uidMay st.cachedDocuments exportBatchFetchChunkSize (summary : rest)

                                    nextJob :: ZipExportOnlineJob
                                    nextJob = job
                                        { zeoStage = ZipOnlineBatchFetching handle usedPaths batchTargets afterBatch localOnlyPending
                                        }
                                modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline nextJob) })
                                withAuthedApi env $ \ api ->
                                    BackupZipAct . ZipExportBatchLoaded seqNo job.zeoJobSeq
                                        <$> batchFetchDocuments api session.csrfToken (map (.id) batchTargets)
                            _ -> do
                                let nextJob :: ZipExportOnlineJob
                                    nextJob = job
                                        { zeoStage = ZipOnlineStreaming handle usedPaths rest localOnlyPending
                                        }
                                modify (\ s -> s { activeBatchJob = Just (JobZipExportOnline nextJob) })
                                withAuthedApi env (\ api -> BackupZipAct . ZipExportDocLoaded seqNo job.zeoJobSeq <$> getDocument api summary.id)

stepOfflineZipExport ::
       ClientEnv
    -> SessionSeq
    -> ZipExportOfflineJob
    -> JsHandle ZipStreamTag
    -> Set Text
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepOfflineZipExport env seqNo job handle usedPaths remaining localOnlyPending = do
    st <- get
    when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == job.zefJobSeq) $
        case remaining of
            [] ->
                if job.zefTotalCount == 0
                    then do
                        io_ (env.fileTransfer.abortZipExport handle)
                        io (pure (BackupZipAct (ZipExportFinished seqNo job.zefJobSeq (Right (Right 0)))))
                    else do
                        modify $ \ s -> s
                            { backupZip      = s.backupZip { zipExportProgress = Just (job.zefTotalCount, job.zefTotalCount) }
                            , activeBatchJob = Just (JobZipExportOffline job { zefStage = ZipOfflineStreaming handle usedPaths Nothing [] localOnlyPending })
                            }
                        io $ do
                            eRest <- appendPendingZipDocs env handle usedPaths localOnlyPending
                            case eRest of
                                Left err -> do
                                    env.fileTransfer.abortZipExport handle
                                    pure (BackupZipAct (ZipExportFinished seqNo job.zefJobSeq (Right (Left err))))
                                Right () -> do
                                    eFinish <- env.fileTransfer.finishZipExport handle
                                    pure $ BackupZipAct $ ZipExportFinished seqNo job.zefJobSeq $ Right $ case eFinish of
                                        Left err -> Left err
                                        Right () -> Right job.zefTotalCount
            (targetId : rest) -> do
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (job.zefDoneCount, job.zefTotalCount) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves
                case (uidMay, Map.lookup targetId st.cachedDocuments) of
                    (Just uid, Just cd) | cd.ownerId == uid && not (isTrashed cd.document) -> do
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending

                            (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc

                            nextJob :: ZipExportOfflineJob
                            nextJob = job
                                { zefDoneCount = job.zefDoneCount + 1
                                , zefStage     = ZipOfflineStreaming handle nextUsed Nothing rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobZipExportOffline nextJob) })
                        io (BackupZipAct . OfflineZipExportDocAppended seqNo job.zefJobSeq <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                    (Just uid, _) -> do
                        let nextJob :: ZipExportOfflineJob
                            nextJob = job
                                { zefStage = ZipOfflineStreaming handle usedPaths (Just targetId) rest localOnlyPending
                                }
                        modify (\ s -> s { activeBatchJob = Just (JobZipExportOffline nextJob) })
                        io (BackupZipAct . OfflineZipExportDocLoaded seqNo job.zefJobSeq <$> env.offlineStore.getCachedDocument uid targetId)
                    (Nothing, _) ->
                        io_ (env.fileTransfer.abortZipExport handle)

appendPendingZipDocs :: ClientEnv -> JsHandle ZipStreamTag -> Set Text -> [PendingSyncSave] -> IO (Either Text ())
appendPendingZipDocs _ _ _ [] = pure (Right ())
appendPendingZipDocs env h used (ps : pss) = do
    let (entrySpec, nextUsed) = prepareZipEntry used (pendingSaveToDocument ps)
    eRes <- env.fileTransfer.appendZipExportEntry h entrySpec
    case eRes of
        Left err -> pure (Left err)
        Right () -> appendPendingZipDocs env h nextUsed pss

abortExistingZipImportHandle :: ClientEnv -> Maybe ParsedZipArchive -> Maybe (JsHandle ZipReaderTag) -> Effect () () ClientState ClientAction
abortExistingZipImportHandle env mPrevZip mKeepHandle =
    case mPrevZip of
        Just prevZip
            | Just prevZip.zipHandle /= mKeepHandle ->
                io_ (env.fileTransfer.abortZipImport prevZip.zipHandle)
        _ -> pure ()

applyPickedBackupFile :: ClientEnv -> SessionSeq -> ImportedFile -> Effect () () ClientState ClientAction
applyPickedBackupFile env seqNo imported =
    case parseBackupBundleJson imported.content of
        Left parseErr ->
            modify $ \ s -> s
                { backupZip = s.backupZip
                    { selectedFileName   = Just imported.fileName
                    , parsedBundle       = Nothing
                    , parsedZipArchive   = Nothing
                    , parseError         = Just (formatBackupParseError env.messages.backupZipUi parseErr)
                    , existingSummaries  = Nothing
                    , isLoadingExisting  = False
                    , restoreExistingSeq = nextReqSeq s.backupZip.restoreExistingSeq
                    , restoreFirstError  = Nothing
                    , restoreReport      = Nothing
                    }
                }
        Right bundle -> do
            modify $ \ s -> s
                { backupZip = s.backupZip
                    { selectedFileName  = Just imported.fileName
                    , parsedBundle      = Just bundle
                    , parsedZipArchive  = Nothing
                    , parseError        = Nothing
                    , restoreFirstError = Nothing
                    , restoreReport     = Nothing
                    }
                }
            refreshBackupRestoreExistingSummaries env seqNo

refreshBackupRestoreExistingSummaries :: ClientEnv -> SessionSeq -> Effect () () ClientState ClientAction
refreshBackupRestoreExistingSummaries env seqNo = do
    st <- get
    let nextExistingSeq :: ReqSeq RestoreExistingTag
        nextExistingSeq = nextReqSeq st.backupZip.restoreExistingSeq
    modify $ \ s -> s
        { backupZip = s.backupZip
            { existingSummaries  = Nothing
            , isLoadingExisting  = True
            , restoreExistingSeq = nextExistingSeq
            }
        }
    case st.authState of
        AuthAuthenticated _ | st.networkStatus == NetworkOnline ->
            let firstQuery :: DocumentListQuery
                firstQuery = defaultDocumentListQuery
                    { status = StatusActive
                    , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                    , offset = defaultListOffsetValue
                    }
            in  withAuthedApi env (\ api -> BackupZipAct . BackupRestoreExistingPageLoaded seqNo nextExistingSeq [] <$> listDocuments api firstQuery)
        _ -> case currentUserId st of
            Just uid ->
                io (BackupZipAct . BackupRestoreExistingOfflineLoaded seqNo nextExistingSeq <$> env.offlineStore.listCachedDocumentSummaries uid)
            Nothing ->
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { existingSummaries = Just st.documentSummaries
                        , isLoadingExisting = False
                        }
                    }

formatBackupRestoreQuotaDetail :: ApiClientError -> Maybe Text
formatBackupRestoreQuotaDetail (ClientApiError _ apiErr)
    | not (Txt.null (Txt.strip apiErr.message)) = Just apiErr.message
    | otherwise                                 = Nothing
formatBackupRestoreQuotaDetail (ClientHttpError _ detail)
    | not (Txt.null (Txt.strip detail)) = Just detail
    | otherwise                         = Nothing
formatBackupRestoreQuotaDetail _ = Nothing

reconcileCancelledRestoreReport ::
       ReqSeq BackupRestoreTag
    -> ReqSeq BackupRestoreTag
    -> Maybe BackupRestoreReport
    -> Maybe BackupRestoreReport
reconcileCancelledRestoreReport curRestoreSeq itemRestoreSeq mReport
    | curRestoreSeq == nextReqSeq itemRestoreSeq
    , Just rep <- mReport
    , rep.wasCancelled =
        Just BackupRestoreReport
            { createdCount   = rep.createdCount + 1
            , skippedCount   = rep.skippedCount
            , failedCount    = rep.failedCount
            , remainingCount = max 0 (rep.remainingCount - 1)
            , stoppedByQuota = rep.stoppedByQuota
            , wasCancelled   = rep.wasCancelled
            , stoppedOffline = rep.stoppedOffline
            , firstError     = rep.firstError
            }
    | otherwise = mReport

overlayLocalPendingSummaries :: Maybe UserId -> Map DocumentId PendingSyncSave -> [DocumentSummary] -> [DocumentSummary]
overlayLocalPendingSummaries Nothing _ baseSums = baseSums
overlayLocalPendingSummaries (Just uid) pendingMap baseSums =
    let baseMap :: Map DocumentId DocumentSummary
        baseMap = Map.fromList [(sm.id, sm) | sm <- baseSums, not (isSummaryTrashed sm)]

        applyPending :: Map DocumentId DocumentSummary -> PendingSyncSave -> Map DocumentId DocumentSummary
        applyPending acc ps
            | ps.ownerId /= uid = acc
            | otherwise = case Map.lookup ps.docId acc of
                Just existing -> Map.insert ps.docId
                    DocumentSummary
                        { id        = existing.id
                        , title     = ps.title
                        , format    = ps.format
                        , folder    = ps.folder
                        , tags      = ps.tags
                        , lifecycle = case existing.lifecycle of
                            DocActive curPinned -> DocActive (fromMaybe curPinned ps.isPinned)
                            DocTrashed ts       -> DocTrashed ts
                        , revision  = existing.revision
                        , createdAt = existing.createdAt
                        , updatedAt = ps.queuedAt
                        }
                    acc
                Nothing ->
                    Map.insert ps.docId (toDocumentSummary (pendingSaveToDocument ps)) acc
    in  Map.elems (foldl' applyPending baseMap (Map.elems pendingMap))

isBackupRestoreNetworkError :: ApiClientError -> Bool
isBackupRestoreNetworkError ClientNetworkError{} = True
isBackupRestoreNetworkError _                    = False

restoreRemainingCount :: RestoreSource -> Int
restoreRemainingCount (RestoreSourceJson rest)    = length rest
restoreRemainingCount (RestoreSourceZip _ _ rest) = length rest

-- | JSON / ZIP 共通の直列復元ステップ実行器 (M79 RF-CLH-05 単一化)。
stepRestore ::
       ClientEnv
    -> SessionSeq
    -> RestoreJobState
    -> Effect () () ClientState ClientAction
stepRestore env seqNo job = do
    st <- get
    when (st.backupZip.isRestoring && st.backupZip.restoreSeq == job.rjJobSeq) $
        case job.rjSource of
            RestoreSourceJson [] ->
                finishBackupRestore env BackupRestoreReport
                    { createdCount   = job.rjCreatedCount
                    , skippedCount   = job.rjSkippedCount
                    , failedCount    = job.rjFailedCount
                    , remainingCount = 0
                    , stoppedByQuota = False
                    , wasCancelled   = False
                    , stoppedOffline = False
                    , firstError     = job.rjFirstError
                    }
            RestoreSourceJson (entry : rest)
                | isSwrPending st -> pure ()
                | otherwise -> do
                    let createReq :: CreateDocumentRequest
                        createReq = backupEntryToCreateRequest entry

                        nextJob :: RestoreJobState
                        nextJob = job { rjSource = RestoreSourceJson rest }
                    modify (\ s -> s { activeBatchJob = Just (JobRestore nextJob) })
                    case st.authState of
                        AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                            withAuthedApi env (\ api -> BackupZipAct . RestoreItemCompleted seqNo job.rjJobSeq <$> createDocument api session.csrfToken createReq)
                        _ -> case currentUserId st of
                            Nothing -> pure ()
                            Just uid -> do
                                let nextSeq :: Int
                                    nextSeq = st.localDocSeq + 1
                                modify (\ s -> s { localDocSeq = nextSeq })
                                io $ do
                                    now <- env.getCurrentUtcTime
                                    eSaved <- persistOfflineCreatedRequest env uid now nextSeq createReq
                                    pure (BackupZipAct (RestoreOfflineItemSaved seqNo job.rjJobSeq eSaved))
            RestoreSourceZip _ _ [] ->
                finishBackupRestore env BackupRestoreReport
                    { createdCount   = job.rjCreatedCount
                    , skippedCount   = job.rjSkippedCount
                    , failedCount    = job.rjFailedCount
                    , remainingCount = 0
                    , stoppedByQuota = False
                    , wasCancelled   = False
                    , stoppedOffline = False
                    , firstError     = job.rjFirstError
                    }
            RestoreSourceZip zipHandle _ (cand : rest)
                | isSwrPending st -> pure ()
                | otherwise -> do
                    let nextJob :: RestoreJobState
                        nextJob = job { rjSource = RestoreSourceZip zipHandle (Just cand) rest }
                    modify (\ s -> s { activeBatchJob = Just (JobRestore nextJob) })
                    io (BackupZipAct . ZipRestoreEntryRead seqNo job.rjJobSeq <$> env.fileTransfer.readZipImportEntry zipHandle cand.zipCandIndex)

finishBackupRestore :: ClientEnv -> BackupRestoreReport -> Effect () () ClientState ClientAction
finishBackupRestore env report = do
    let bUi :: BackupZipUiMessages
        bUi = env.messages.backupZipUi

        isPartial :: Bool
        isPartial = report.stoppedByQuota || report.stoppedOffline || report.wasCancelled || report.failedCount > 0

        noticeTuple :: Maybe (NoticePersistence, Text)
        noticeTuple
            | report.createdCount > 0 && isPartial =
                Just (NoticeSticky, bUi.noticeRestoreDonePrefix <> Txt.pack (show report.createdCount) <> bUi.noticeRestorePartialSuffix)
            | report.createdCount > 0 =
                Just (NoticeAutoDismiss, bUi.noticeRestoreDonePrefix <> Txt.pack (show report.createdCount) <> bUi.noticeRestoreDoneSuffix)
            | otherwise = Nothing
    modify $ \ s ->
        setMaybeNotice noticeTuple s
            { backupZip = s.backupZip
                { isRestoring       = False
                , restoreProgress   = Nothing
                , restoreFirstError = Nothing
                , restoreReport     = Just report
                }
            , activeBatchJob = case s.activeBatchJob of
                Just JobRestore{} -> Nothing
                other             -> other
            }
    refreshAfterBackupRestore env (report.createdCount > 0)

refreshAfterBackupRestore :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
refreshAfterBackupRestore env hasCreated = when hasCreated $ do
    st <- get
    case st.authState of
        AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
            reloadDocumentsForCurrentFilter env
            reloadTagsAndFolders env
        _ ->
            for_ (currentUserId st) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)

formatBackupPickError :: UiMessages -> FileImportError -> Text
formatBackupPickError msgs importErr = case importErr of
    ImportFileErrorWithName fn ImportFileTooLarge{}
        | not (Txt.null (Txt.strip fn)) ->
            Txt.strip fn <> ": " <> msgs.backupZipUi.errBackupFileTooLarge
    ImportFileTooLarge{} -> msgs.backupZipUi.errBackupFileTooLarge
    other                -> formatFileImportError msgs other

prefixFileNameForError :: Text -> Text -> Text
prefixFileNameForError rawName detail =
    let trimmed :: Text
        trimmed = Txt.strip rawName
    in  if Txt.null trimmed
            then detail
            else trimmed <> ": " <> detail

summarizeImportErrors :: [Text] -> Maybe Text
summarizeImportErrors [] = Nothing
summarizeImportErrors errs =
    let shown :: [Text]
        shown = take 3 errs
        suffix :: Text
        suffix = if length errs > 3 then " ..." else ""
    in  Just (Txt.intercalate " / " shown <> suffix)

persistOfflineCreatedRequest ::
       ClientEnv
    -> UserId
    -> UTCTime
    -> Int
    -> CreateDocumentRequest
    -> IO (Either Text (Document, PendingSyncSave, CachedDocument))
persistOfflineCreatedRequest env uid now seqIdx createReq =
    case mkLocalDocumentId now seqIdx of
        Left _ -> pure (Left env.messages.errImportFailedPrefix)
        Right localId -> do
            let localDoc :: Document
                localDoc = Document
                    { summary = DocumentSummary
                        { id        = localId
                        , title     = createReq.title
                        , format    = createReq.format
                        , folder    = createReq.folder
                        , tags      = createReq.tags
                        , lifecycle = DocActive createReq.isPinned
                        , revision  = initialRevisionNumber
                        , createdAt = now
                        , updatedAt = now
                        }
                    , body = createReq.body
                    }

                pendingItem :: PendingSyncSave
                pendingItem = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , title         = createReq.title
                    , body          = createReq.body
                    , format        = createReq.format
                    , folder        = createReq.folder
                    , tags          = createReq.tags
                    , isPinned      = Just createReq.isPinned
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just now
                    , baseMetadata  = Just (BaseMetadataSnapshot createReq.folder createReq.tags (Just createReq.isPinned))
                    , isLocalCreate = True
                    , queuedAt      = now
                    , revisionNote  = createReq.revisionNote
                    , snapshotLabel = createReq.snapshotLabel
                    }

                cachedRec :: CachedDocument
                cachedRec = CachedDocument
                    { ownerId  = uid
                    , document = localDoc
                    , cachedAt = now
                    }
            eCache <- env.offlineStore.putCachedDocument cachedRec
            case eCache of
                Left err -> pure (Left err)
                Right () -> do
                    ePend <- env.offlineStore.putPendingSave pendingItem
                    case ePend of
                        Left err -> do
                            _ <- env.offlineStore.deleteCachedDocument uid localId
                            pure (Left err)
                        Right () -> pure (Right (localDoc, pendingItem, cachedRec))

startSequentialMultiImport ::
       ClientEnv
    -> SessionSeq
    -> Bool
    -> Maybe FolderPath
    -> TagSet
    -> JsHandle ImportSessionTag
    -> [Text]
    -> [Text]
    -> Effect () () ClientState ClientAction
startSequentialMultiImport env seqNo fromTrash targetFolder targetTags handle fileNames unsupNames = do
    st <- get
    let totalFiles :: Int
        totalFiles = length fileNames

        unsupErrs :: [Text]
        unsupErrs = map (\ fn -> prefixFileNameForError fn env.messages.backupZipUi.errDropUnsupportedFile) unsupNames

        nextImportSeq :: ReqSeq MultiImportTag
        nextImportSeq = nextReqSeq st.multiImport.multiImportSeq
    if totalFiles == 0
        then do
            io_ (env.fileTransfer.abortImportSession handle)
            modify $ \ s -> s
                { pendingImportDiscardDocId = Nothing
                , lastError                 = summarizeImportErrors unsupErrs
                }
        else do
            let initJob :: MultiImportJobState
                initJob = MultiImportJobState
                    { jobSeq           = nextImportSeq
                    , handle           = handle
                    , currentIndex     = 0
                    , totalFiles       = totalFiles
                    , currentFileName  = ""
                    , targetFolder     = targetFolder
                    , targetTags       = targetTags
                    , parseFrontmatter = st.importParseFrontmatter
                    }
            modify $ \ s -> s
                { isImportingDocument          = True
                , pendingListReloadAfterImport = fromTrash
                , lastError                    = Nothing
                , statusNotice                 = Nothing
                , multiImport                  = MultiImportState
                    { multiImportSeq        = nextImportSeq
                    , multiImportHandle     = Just handle
                    , multiImportProgress   = Just (0, totalFiles)
                    , multiImportLiveCounts = (0, length unsupErrs)
                    , multiImportLastDoc    = Nothing
                    , multiImportErrorsRev  = reverse unsupErrs
                    }
                , activeBatchJob               = Just (JobMultiImport initJob)
                }
            stepSequentialMultiImport env seqNo initJob

stepSequentialMultiImport ::
       ClientEnv
    -> SessionSeq
    -> MultiImportJobState
    -> Effect () () ClientState ClientAction
stepSequentialMultiImport env seqNo job = do
    st <- get
    when (st.authSessionSeq == seqNo && st.isImportingDocument && st.multiImport.multiImportSeq == job.jobSeq) $
        if job.currentIndex >= job.totalFiles
            then do
                io_ (env.fileTransfer.abortImportSession job.handle)
                finalizeSequentialMultiImport env False False False
            else do
                modify (\ s -> s { activeBatchJob = Just (JobMultiImport job) })
                io (BackupZipAct . MultiImportFileRead seqNo job.jobSeq <$> env.fileTransfer.readImportSessionFile job.handle job.currentIndex)

recordSequentialMultiImportFailure :: Text -> Int -> Int -> Effect () () ClientState ClientAction
recordSequentialMultiImportFailure errMsg doneCnt totalFiles =
    modify $ \ s ->
        let (okCnt, failCnt) = s.multiImport.multiImportLiveCounts
        in  s
                { multiImport = s.multiImport
                    { multiImportProgress   = Just (doneCnt, totalFiles)
                    , multiImportLiveCounts = (okCnt, failCnt + 1)
                    , multiImportErrorsRev  = errMsg : s.multiImport.multiImportErrorsRev
                    }
                }

finalizeSequentialMultiImport ::
       ClientEnv
    -> Bool
    -> Bool
    -> Bool
    -> Effect () () ClientState ClientAction
finalizeSequentialMultiImport env wasCancelled stoppedByQuota stoppedOffline = do
    stBefore <- get
    let bUi :: BackupZipUiMessages
        bUi = env.messages.backupZipUi

        (okCount, failCount) = stBefore.multiImport.multiImportLiveCounts

        lastCreated :: Maybe Document
        lastCreated = stBefore.multiImport.multiImportLastDoc

        allErrs :: [Text]
        allErrs = reverse stBefore.multiImport.multiImportErrorsRev

        mFirstErr :: Maybe Text
        mFirstErr = summarizeImportErrors allErrs

        shouldReloadList :: Bool
        shouldReloadList = stBefore.pendingListReloadAfterImport

        mDiscardOldId :: Maybe DocumentId
        mDiscardOldId = if okCount > 0 then stBefore.pendingImportDiscardDocId else Nothing

        failSuffix :: Text
        failSuffix
            | failCount == 0 = ""
            | otherwise =
                env.messages.noticeBulkFailCountPrefix
                    <> Txt.pack (show failCount)
                    <> env.messages.noticeBulkFailCountSuffix
                    <> maybe "" (": " <>) mFirstErr
                    <> env.messages.noticeBulkFailDetailClose

        summaryNotice :: Maybe (NoticePersistence, Text)
        summaryNotice
            | stoppedByQuota || stoppedOffline =
                if okCount > 0
                    then Just (NoticeSticky, Txt.pack (show okCount) <> bUi.noticeMultiImportPartialSuffix <> failSuffix)
                    else Nothing
            | wasCancelled =
                if okCount > 0
                    then Just (if failCount > 0 then NoticeSticky else NoticeAutoDismiss, Txt.pack (show okCount) <> bUi.noticeMultiImportPartialSuffix <> failSuffix)
                    else Just (NoticeAutoDismiss, bUi.noticeMultiImportCancelled)
            | okCount == 0 = Nothing
            | otherwise =
                let persist :: NoticePersistence
                    persist = if failCount > 0 then NoticeSticky else NoticeAutoDismiss
                in  Just (persist, Txt.pack (show okCount) <> env.messages.noticeMultiImportSuffix <> failSuffix)

        summaryErr :: Maybe Text
        summaryErr
            | stoppedByQuota = Just bUi.noticeMultiImportQuotaStopped
            | stoppedOffline = Just bUi.noticeMultiImportOfflineStopped
            | wasCancelled || okCount > 0 || failCount == 0 = Nothing
            | otherwise = Just $ case mFirstErr of
                Just detail -> detail
                Nothing     -> env.messages.errImportFailedPrefix <> " (" <> Txt.pack (show failCount) <> ")"
    modify $ \ s ->
        let base :: ClientState
            base = case lastCreated of
                Just doc -> applyDocumentCreated env.messages (Right doc) s
                Nothing  -> s

            nextState :: ClientState
            nextState = base
                { isImportingDocument          = False
                , pendingListReloadAfterImport = False
                , pendingImportDiscardDocId    = Nothing
                , multiImport                  = resetMultiImportState base.multiImport
                , activeBatchJob               = case base.activeBatchJob of
                    Just JobMultiImport{} -> Nothing
                    other                 -> other
                , storedDrafts                 = maybe base.storedDrafts (`Map.delete` base.storedDrafts) mDiscardOldId
                , filterState                  = if shouldReloadList && okCount > 0 then defaultFilterState else base.filterState
                , lastError                    = summaryErr
                }
                & setMaybeNotice summaryNotice
        in  if okCount > 0 && (nextState.isServingOfflineCache || nextState.networkStatus == NetworkOffline || isNothing (currentAuthSession nextState))
                then refreshOfflineSummariesInState nextState
                else nextState
    for_ (currentUserId stBefore) $ \ uid ->
        for_ mDiscardOldId (io_ . env.draftStorage.deleteStoredDraft uid)
    for_ lastCreated $ \ doc -> do
        modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
        syncBrowserUrl env HistoryPush (RouteDocument doc.id)
        syncEditorFromCurrentState env False
    when (okCount > 0) $
        case stBefore.authState of
            AuthAuthenticated _ | stBefore.networkStatus == NetworkOnline -> do
                reloadDocumentsForCurrentFilter env
                reloadTagsAndFolders env
            _ ->
                for_ (currentUserId stBefore) (io_ . env.offlineStore.broadcastTabEvent . TabPendingUpdated)

runMultiImport ::
       UiMessages
    -> Bool
    -> ApiClient
    -> CsrfToken
    -> Maybe FolderPath
    -> TagSet
    -> [ImportedFile]
    -> [Text]
    -> IO (Either ApiClientError ([Document], Int, Maybe Text))
runMultiImport msgs parseFm client csrf folder tags files initialErrors =
    let initFailCount :: Int
        initFailCount = length initialErrors

        initErrsRev :: [Text]
        initErrsRev = reverse initialErrors
    in  go files [] initFailCount initErrsRev
  where
    go ::
           [ImportedFile]
        -> [Document]
        -> Int
        -> [Text]
        -> IO (Either ApiClientError ([Document], Int, Maybe Text))
    go [] acc failCnt errsRev =
        pure (Right (reverse acc, failCnt, summarizeImportErrors (reverse errsRev)))
    go (imported : rest) acc failCnt errsRev =
        case prepareImportedDocumentRequestWithFrontmatter parseFm imported folder tags of
            Left importErr ->
                let detail :: Text
                    detail = formatFileImportError msgs (withImportFileName imported.fileName importErr)
                in  go rest acc (failCnt + 1) (detail : errsRev)
            Right createReq -> do
                eCreated <- createDocument client csrf createReq
                case eCreated of
                    Left apiErr
                        | isUnauthorizedError apiErr || isAuthMismatchError apiErr -> pure (Left apiErr)
                        | isBackupRestoreQuotaError apiErr || isBackupRestoreNetworkError apiErr ->
                            let detail :: Text
                                detail = prefixFileNameForError imported.fileName (formatApiClientError msgs apiErr)
                            in  pure (Right (reverse acc, failCnt + 1 + length rest, summarizeImportErrors (reverse (detail : errsRev))))
                        | otherwise ->
                            let detail :: Text
                                detail = prefixFileNameForError imported.fileName (formatApiClientError msgs apiErr)
                            in  go rest acc (failCnt + 1) (detail : errsRev)
                    Right doc ->
                        go rest (doc : acc) failCnt errsRev

-- | 形式変換エクスポートモーダル・コピー・単体エクスポートのサブアクションを処理する。
handleExportModalAction :: ClientEnv -> ExportModalAction -> Effect () () ClientState ClientAction
handleExportModalAction env action = case action of
    ExportCurrentDocument ->
        handleExportCurrentDocument env
    OpenExportModal ->
        handleOpenExportModal
    CloseExportModal ->
        handleCloseExportModal
    SetExportTarget a1 ->
        handleSetExportTarget env a1
    SetExportBoutenOption a1 ->
        handleSetExportBoutenOption env a1
    SetExportHtmlBoutenStyle a1 ->
        handleSetExportHtmlBoutenStyle env a1
    SetExportHtmlWritingDirection a1 ->
        handleSetExportHtmlWritingDirection env a1
    ToggleExportStripMarkdown ->
        handleToggleExportStripMarkdown env
    ExecuteConvertedExport ->
        handleExecuteConvertedExport env
    CopyConvertedExport ->
        handleCopyConvertedExport env
    ConvertedExportCopied a1 a2 ->
        handleConvertedExportCopied env a1 a2
    CopyConvertedRichHtml ->
        handleCopyConvertedRichHtml env
    ConvertedRichHtmlCopied a1 a2 ->
        handleConvertedRichHtmlCopied env a1 a2
    ExportFinished a1 a2 ->
        handleExportFinished env a1 a2

-- | 全文書 JSON バックアップ・フォルダ階層 ZIP エクスポートおよび JSON/ZIP 復元のサブアクションを処理する。
handleBackupZipAction :: ClientEnv -> BackupZipAction -> Effect () () ClientState ClientAction
handleBackupZipAction env action = case action of
    RequestBulkExport ->
        handleRequestBulkExport env
    CancelBulkExport ->
        handleCancelBulkExport env
    BulkExportPageLoaded a1 a2 a3 ->
        handleBulkExportPageLoaded env a1 a2 a3
    BulkExportDocLoaded a1 a2 a3 ->
        handleBulkExportDocLoaded env a1 a2 a3
    BulkExportBatchLoaded a1 a2 a3 ->
        handleBulkExportBatchLoaded env a1 a2 a3
    BulkExportDocAppended a1 a2 a3 ->
        handleBulkExportDocAppended env a1 a2 a3
    BulkExportStreamStarted a1 a2 a3 ->
        handleBulkExportStreamStarted env a1 a2 a3
    OfflineBulkExportLoaded a1 a2 a3 ->
        handleOfflineBulkExportLoaded env a1 a2 a3
    OfflineBulkExportStreamStarted a1 a2 a3 ->
        handleOfflineBulkExportStreamStarted env a1 a2 a3
    OfflineBulkExportDocLoaded a1 a2 a3 ->
        handleOfflineBulkExportDocLoaded env a1 a2 a3
    OfflineBulkExportDocAppended a1 a2 a3 ->
        handleOfflineBulkExportDocAppended env a1 a2 a3
    BulkExportFinished a1 a2 ->
        handleBulkExportFinished env a1 a2
    ToggleBackupIncludeTrashed ->
        handleToggleBackupIncludeTrashed
    ToggleBackupIncludeRevisions ->
        handleToggleBackupIncludeRevisions
    BulkExportDocRevisionsLoaded a1 a2 a3 ->
        handleBulkExportDocRevisionsLoaded env a1 a2 a3
    BulkExportDocRevisionDetailLoaded a1 a2 a3 ->
        handleBulkExportDocRevisionDetailLoaded env a1 a2 a3
    OpenBackupZipModal ->
        handleOpenBackupZipModal env
    CloseBackupZipModal ->
        handleCloseBackupZipModal
    SetZipExportScope a1 ->
        handleSetZipExportScope a1
    RequestZipExport ->
        handleRequestZipExport env
    CancelZipExport ->
        handleCancelZipExport env
    ZipExportPageLoaded a1 a2 a3 ->
        handleZipExportPageLoaded env a1 a2 a3
    ZipExportStreamStarted a1 a2 a3 ->
        handleZipExportStreamStarted env a1 a2 a3
    ZipExportDocLoaded a1 a2 a3 ->
        handleZipExportDocLoaded env a1 a2 a3
    ZipExportBatchLoaded a1 a2 a3 ->
        handleZipExportBatchLoaded env a1 a2 a3
    ZipExportDocAppended a1 a2 a3 ->
        handleZipExportDocAppended env a1 a2 a3
    OfflineZipExportLoaded a1 a2 a3 a4 ->
        handleOfflineZipExportLoaded env a1 a2 a3 a4
    OfflineZipExportStreamStarted a1 a2 a3 ->
        handleOfflineZipExportStreamStarted env a1 a2 a3
    OfflineZipExportDocLoaded a1 a2 a3 ->
        handleOfflineZipExportDocLoaded env a1 a2 a3
    OfflineZipExportDocAppended a1 a2 a3 ->
        handleOfflineZipExportDocAppended env a1 a2 a3
    ZipExportFinished a1 a2 a3 ->
        handleZipExportFinished env a1 a2 a3
    RequestPickBackupJsonFile ->
        handleRequestPickBackupJsonFile env
    BackupJsonFilePicked a1 a2 ->
        handleBackupJsonFilePicked env a1 a2
    BackupOrZipFilePicked a1 a2 ->
        handleBackupOrZipFilePicked env a1 a2
    ClearBackupRestoreFile ->
        handleClearBackupRestoreFile env
    SetBackupRestoreConflictPolicy a1 ->
        handleSetBackupRestoreConflictPolicy a1
    BackupRestoreExistingPageLoaded a1 a2 a3 a4 ->
        handleBackupRestoreExistingPageLoaded env a1 a2 a3 a4
    BackupRestoreExistingOfflineLoaded a1 a2 a3 ->
        handleBackupRestoreExistingOfflineLoaded a1 a2 a3
    StartBackupRestore ->
        handleStartBackupRestore env
    CancelBackupRestore ->
        handleCancelBackupRestore env
    RestoreItemCompleted a1 a2 a3 ->
        handleRestoreItemCompleted env a1 a2 a3
    RestoreOfflineItemSaved a1 a2 a3 ->
        handleRestoreOfflineItemSaved env a1 a2 a3
    ZipRestoreEntryRead a1 a2 a3 ->
        handleZipRestoreEntryRead env a1 a2 a3
    ToggleImportParseFrontmatter ->
        handleToggleImportParseFrontmatter
    RequestImportDocument ->
        handleRequestImportDocument env
    ImportFilePicked a1 ->
        handleImportFilePicked env a1
    DocumentImported a1 a2 a3 ->
        handleDocumentImported env a1 a2 a3
    OfflineImportCreated a1 a2 a3 a4 ->
        handleOfflineImportCreated env a1 a2 a3 a4
    MultiImportFinished a1 a2 ->
        handleMultiImportFinished env a1 a2
    MultiImportFileRead a1 a2 a3 ->
        handleMultiImportFileRead env a1 a2 a3
    MultiImportItemCompleted a1 a2 a3 ->
        handleMultiImportItemCompleted env a1 a2 a3
    MultiImportOfflineItemSaved a1 a2 a3 ->
        handleMultiImportOfflineItemSaved env a1 a2 a3
    CancelMultiImport ->
        handleCancelMultiImport env
    FileDropped a1 ->
        handleFileDropped env a1
    DropImportConfirmed a1 a2 ->
        handleDropImportConfirmed env a1 a2
