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
    , handleBackupRestoreItemCompleted
    , handleBackupRestoreOfflineItemSaved
    , handleZipRestoreEntryRead
    , handleZipRestoreItemCompleted
    , handleZipRestoreOfflineItemSaved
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
    ( BackupDocumentEntry(..)
    , BackupRestoreConflictPolicy(..)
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
    , isSettingsModalBusy
    , closeSettingsModalStateIfIdle
    , setFilterStatus
    )
import           TamaTsuzura.Client.Update.Core
    ( syncBrowserUrl
    , reloadTagsAndFolders
    , reloadDocumentsForCurrentFilter
    , handleSessionExpired
    , handleAuthUserMismatch
    , withAuthedApi
    , guardAuthResponse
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
    when (not st.bulkExport.isBulkExporting && not st.isLoggingOut) $ do
        let incTrashed :: Bool
            incTrashed = st.backupZip.backupIncludeTrashed
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextExportSeq :: Int
                    nextExportSeq = st.bulkExport.bulkExportSeq + 1

                    incRevs :: Bool
                    incRevs = st.backupZip.backupIncludeRevisions

                    firstQuery :: DocumentListQuery
                    firstQuery = defaultDocumentListQuery
                        { status = if incTrashed then StatusAll else StatusActive
                        , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                        , offset = defaultListOffsetValue
                        }
                modify $ \ s -> s
                    { bulkExport = s.bulkExport
                        { isBulkExporting           = True
                        , bulkExportSeq             = nextExportSeq
                        , bulkExportProgress        = Just (0, 0)
                        , bulkExportOptions         = (incTrashed, incRevs)
                        , bulkBatchFetchUnsupported = False
                        }
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                withAuthedApi env (\ api -> BackupZipAct . BulkExportPageLoaded seqNo nextExportSeq [] <$> listDocuments api firstQuery)
            _ | Just uid <- currentUserId st -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    nextExportSeq :: Int
                    nextExportSeq = st.bulkExport.bulkExportSeq + 1
                modify $ \ s -> s
                    { bulkExport = s.bulkExport
                        { isBulkExporting           = True
                        , bulkExportSeq             = nextExportSeq
                        , bulkExportProgress        = Just (0, 0)
                        , bulkExportOptions         = (incTrashed, False)
                        , bulkBatchFetchUnsupported = False
                        }
                    , lastError          = Nothing
                    , statusNotice       = Nothing
                    }
                io (BackupZipAct . OfflineBulkExportLoaded seqNo nextExportSeq <$> env.offlineStore.listCachedDocumentSummaries uid)
            _ -> pure ()

-- | 'OfflineBulkExportLoaded' アクションを処理する: オフライン一括エクスポート用のキャッシュサマリ一覧読込結果 (認証世代, 出力世代, 結果)
handleOfflineBulkExportLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Either Text [CachedDocumentSummary]
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportLoaded env seqNo exportSeq eStored = do
    st <- get
    when (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq) $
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
                            modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (0, totalCnt) } })
                            io $ do
                                now <- env.getCurrentUtcTime
                                eHandle <- env.fileTransfer.beginBulkExportWithOptions now incTrashed False
                                pure (BackupZipAct (OfflineBulkExportStreamStarted seqNo exportSeq cachedIds localOnlyPending eHandle))

-- | 'OfflineBulkExportStreamStarted' アクションを処理する: オフラインストリーミング一括エクスポート開始結果 (認証世代, 出力世代, 対象ID一覧, ローカル専用未同期, ハンドル結果)
handleOfflineBulkExportStreamStarted ::
       ClientEnv
    -> Int
    -> Int
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Either Text Int
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportStreamStarted env seqNo exportSeq cachedIds localOnlyPending eHandle = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
        then case eHandle of
            Right h -> io_ (env.fileTransfer.abortBulkExport h)
            Left _  -> pure ()
        else case eHandle of
            Left err ->
                io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
            Right handle -> do
                let totalCnt :: Int
                    totalCnt = length cachedIds + length localOnlyPending
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportHandle = Just handle } })
                stepOfflineBulkExport env seqNo exportSeq handle 0 totalCnt cachedIds localOnlyPending

-- | 'OfflineBulkExportDocLoaded' アクションを処理する: オフライン一括エクスポート用の単一キャッシュ文書読込結果
handleOfflineBulkExportDocLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> DocumentId
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportDocLoaded env seqNo exportSeq handle doneCnt totalCnt targetId rest localOnlyPending eCached = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
        then io_ (env.fileTransfer.abortBulkExport handle)
        else case eCached of
            Left err -> do
                io_ (env.fileTransfer.abortBulkExport handle)
                io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
            Right (Just cd) | Just cd.ownerId == currentUserId st && (fst st.bulkExport.bulkExportOptions || not (isTrashed cd.document)) -> do
                let effectiveDoc :: Document
                    effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                        Just ps -> overlayPendingSaveOnDocument ps cd.document
                        Nothing -> cd.document
                io (BackupZipAct . OfflineBulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt rest localOnlyPending <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)
            Right _ ->
                -- 削除済みまたはキャッシュ消失済みの場合は総件数から除外して次へ進む
                stepOfflineBulkExport env seqNo exportSeq handle doneCnt (max doneCnt (totalCnt - 1)) rest localOnlyPending

-- | 'OfflineBulkExportDocAppended' アクションを処理する: オフライン一括エクスポート用の単一文書ストリーム追記結果
handleOfflineBulkExportDocAppended ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineBulkExportDocAppended env seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending eAppend = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
        then io_ (env.fileTransfer.abortBulkExport handle)
        else case eAppend of
            Left err -> do
                io_ (env.fileTransfer.abortBulkExport handle)
                io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
            Right () ->
                stepOfflineBulkExport env seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending

-- | 'CancelBulkExport' アクションを処理する: 実行中の一括エクスポートをキャンセルする
handleCancelBulkExport :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelBulkExport env = do
    st <- get
    when st.bulkExport.isBulkExporting $ do
        modify $ \ s -> setAutoDismissNotice env.messages.noticeBulkExportCancelled s
            { bulkExport = s.bulkExport
                { isBulkExporting    = False
                , bulkExportSeq      = s.bulkExport.bulkExportSeq + 1
                , bulkExportProgress = Nothing
                , bulkExportHandle   = Nothing
                , bulkExportOptions  = (False, False)
                }
            }
        maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExport.bulkExportHandle

-- | 'BulkExportStreamStarted' アクションを処理する: ストリーミング一括エクスポート開始結果 (認証世代, 出力世代, サーバサマリ, 未同期ローカル専用文書, ハンドル結果)
handleBulkExportStreamStarted ::
       ClientEnv
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either Text Int
    -> Effect () () ClientState ClientAction
handleBulkExportStreamStarted env seqNo exportSeq deduped localOnlyPending eHandle = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
        then case eHandle of
            Right h -> io_ (env.fileTransfer.abortBulkExport h)
            Left _  -> pure ()
        else case eHandle of
            Left err ->
                io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
            Right handle -> do
                let totalCnt :: Int
                    totalCnt = length deduped + length localOnlyPending
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportHandle = Just handle } })
                stepBulkExportBodyFetch env seqNo exportSeq handle 0 totalCnt deduped localOnlyPending

-- | 'BulkExportPageLoaded' アクションを処理する: 一括エクスポート用の文書一覧ページ取得結果 (認証世代, 出力世代, 収集済みサマリ, 結果)
handleBulkExportPageLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> [DocumentSummary]
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleBulkExportPageLoaded env seqNo exportSeq accSummaries ePage =
    guardAuthResponse env seqNo ePage $ do
        st <- get
        when (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq) $
            case ePage of
                Left apiErr ->
                    modify $ \ s -> s
                        { bulkExport = s.bulkExport
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , bulkExportOptions  = (False, False)
                            }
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
                                Left _ -> startBulkExportBodyFetch env seqNo exportSeq merged
                                Right off ->
                                    let nextQuery :: DocumentListQuery
                                        nextQuery = defaultDocumentListQuery
                                            { status = if incTrashed then StatusAll else StatusActive
                                            , limit  = fromRight defaultListLimitValue (mkListLimit 100)
                                            , offset = off
                                            }
                                    in  withAuthedApi env (\ api -> BackupZipAct . BulkExportPageLoaded seqNo exportSeq merged <$> listDocuments api nextQuery)
                            else startBulkExportBodyFetch env seqNo exportSeq merged

-- | 'BulkExportDocLoaded' アクションを処理する: 一括エクスポート用の単一文書本文取得結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 残サマリ, 未同期ローカル専用文書, 結果)
handleBulkExportDocLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleBulkExportDocLoaded env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        if not (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eDoc of
                Left apiErr -> do
                    modify $ \ s -> s
                        { bulkExport = s.bulkExport
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , bulkExportOptions  = (False, False)
                            }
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
                    appendOrFetchBulkExportRevisions env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending effectiveDoc

-- | 'BulkExportBatchLoaded' アクションを処理する: 一括エクスポート用の複数文書一括取得結果 (M77 RF-API-04)。
-- 取得できた文書を逐次ストリームへ追記し、@missing_ids@ は安全にスキップ、@truncated_ids@ は次チャンクへ再投入する。
-- 旧サーバ (404) のみ単一 @GET /api/documents/{id}@ へ自動フォールバックする。
handleBulkExportBatchLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either ApiClientError BatchFetchDocumentsResponse
    -> Effect () () ClientState ClientAction
handleBulkExportBatchLoaded env seqNo exportSeq handle doneCnt totalCnt batchTargets afterBatch localOnlyPending eBatch =
    guardAuthResponse env seqNo eBatch $ do
        st <- get
        if not (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eBatch of
                Left apiErr
                    | isBatchFetchNotFoundError apiErr
                    , firstSum : restTargets <- batchTargets -> do
                        modify $ \ s -> s
                            { bulkExport = s.bulkExport
                                { bulkBatchFetchUnsupported = True
                                }
                            }
                        withAuthedApi env $ \ api ->
                            BackupZipAct . BulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt (restTargets <> afterBatch) localOnlyPending
                                <$> getDocument api firstSum.id
                    | otherwise -> do
                        modify $ \ s -> s
                            { bulkExport = s.bulkExport
                                { isBulkExporting    = False
                                , bulkExportProgress = Nothing
                                , bulkExportHandle   = Nothing
                                , bulkExportOptions  = (False, False)
                                }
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
                        ([], firstTrunc : restTrunc) ->
                            -- 万一サーバ側で 0 件返却＋切り詰めが発生しても単一取得へフォールバックして進捗を保証する
                            withAuthedApi env $ \ api ->
                                BackupZipAct . BulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt (restTrunc <> afterBatch) localOnlyPending
                                    <$> getDocument api firstTrunc.id
                        _ -> do
                            let uidMay :: Maybe UserId
                                uidMay = currentUserId st

                                effectiveDocs :: [Document]
                                effectiveDocs = map (overlayOwnedPending uidMay st.pendingSaves) batchRes.documents

                                nextDoneCnt :: Int
                                nextDoneCnt = doneCnt + length effectiveDocs

                                nextTotalCnt :: Int
                                nextTotalCnt = max nextDoneCnt (totalCnt - missingCount)

                                nextRemaining :: [DocumentSummary]
                                nextRemaining = truncatedSummaries <> afterBatch
                            io $ do
                                eAppended <- appendBatchDocs handle effectiveDocs
                                pure (BackupZipAct (BulkExportDocAppended seqNo exportSeq handle nextDoneCnt nextTotalCnt nextRemaining localOnlyPending eAppended))
  where
    appendBatchDocs :: Int -> [Document] -> IO (Either Text ())
    appendBatchDocs _ [] = pure (Right ())
    appendBatchDocs h (d : ds) = do
        eRes <- env.fileTransfer.appendBulkExportDocWithRevisions h d Nothing
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendBatchDocs h ds

-- | 'BulkExportDocRevisionsLoaded' アクションを処理する: 完全 JSON バックアップ用の単一文書リビジョン一覧取得結果 (M68 Phase 2)
handleBulkExportDocRevisionsLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Document
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> [RevisionSummary]
    -> Either ApiClientError RevisionListResponse
    -> Effect () () ClientState ClientAction
handleBulkExportDocRevisionsLoaded env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending accRevs eRevPage =
    guardAuthResponse env seqNo eRevPage $ do
        st <- get
        if not (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eRevPage of
                Left apiErr -> do
                    modify $ \ s -> s
                        { bulkExport = s.bulkExport
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , bulkExportOptions  = (False, False)
                            }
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
                                (Right lim, Right off) ->
                                    withAuthedApi env $ \ api ->
                                        BackupZipAct . BulkExportDocRevisionsLoaded seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending merged
                                            <$> listDocumentRevisions api effectiveDoc.id (Just lim) (Just off)
                                _ ->
                                    let orderedRevNums :: [RevisionNumber]
                                        orderedRevNums = map (.revision) (sortOn (.revision) merged)
                                    in  stepBulkExportRevisionDetail env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending [] orderedRevNums
                            else
                                let orderedRevNums :: [RevisionNumber]
                                    orderedRevNums = map (.revision) (sortOn (.revision) merged)
                                in  stepBulkExportRevisionDetail env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending [] orderedRevNums

-- | 'BulkExportDocRevisionDetailLoaded' アクションを処理する: 完全 JSON バックアップ用の単一リビジョン詳細取得結果 (M68 Phase 2)
handleBulkExportDocRevisionDetailLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Document
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> [RevisionDetail]
    -> [RevisionNumber]
    -> Either ApiClientError RevisionDetail
    -> Effect () () ClientState ClientAction
handleBulkExportDocRevisionDetailLoaded env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending accDetails restRevNums eDetail =
    guardAuthResponse env seqNo eDetail $ do
        st <- get
        if not (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
            then io_ (env.fileTransfer.abortBulkExport handle)
            else case eDetail of
                Left apiErr -> do
                    modify $ \ s -> s
                        { bulkExport = s.bulkExport
                            { isBulkExporting    = False
                            , bulkExportProgress = Nothing
                            , bulkExportHandle   = Nothing
                            , bulkExportOptions  = (False, False)
                            }
                        , lastError          = Just (formatApiClientError env.messages apiErr)
                        }
                    io_ (env.fileTransfer.abortBulkExport handle)
                Right detail ->
                    stepBulkExportRevisionDetail env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending (detail : accDetails) restRevNums

-- | 'BulkExportDocAppended' アクションを処理する: 一括エクスポート用の単一文書ストリーム追記結果 (認証世代, 出力世代, JSハンドル, 完了件数, 総件数, 残サマリ, 未同期ローカル専用文書, 結果)
handleBulkExportDocAppended ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleBulkExportDocAppended env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending eAppend = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq)
        then io_ (env.fileTransfer.abortBulkExport handle)
        else case eAppend of
            Left err -> do
                io_ (env.fileTransfer.abortBulkExport handle)
                io (pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err)))))
            Right () ->
                stepBulkExportBodyFetch env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending

-- | 'BulkExportFinished' アクションを処理する: 全文書一括エクスポートの完了結果 (セッション世代番号, 認証エラー / 実行結果件数)
handleBulkExportFinished ::
       ClientEnv
    -> Int
    -> Either ApiClientError (Either Text Int)
    -> Effect () () ClientState ClientAction
handleBulkExportFinished env seqNo eResult = do
    st <- get
    when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $
        case eResult of
            Left apiErr | isAuthMismatchError apiErr -> do
                maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExport.bulkExportHandle
                handleAuthUserMismatch env
            Left apiErr | isUnauthorizedError apiErr && isJust (currentAuthSession st) -> do
                maybe (pure ()) (io_ . env.fileTransfer.abortBulkExport) st.bulkExport.bulkExportHandle
                handleSessionExpired env
            _ | st.bulkExport.isBulkExporting ->
                modify $ \ s ->
                    let base :: ClientState
                        base = s
                            { bulkExport = s.bulkExport
                                { isBulkExporting    = False
                                , bulkExportProgress = Nothing
                                , bulkExportHandle   = Nothing
                                , bulkExportOptions  = (False, False)
                                }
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
            _ -> pure ()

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
    when (not st.backupZip.isZipExporting && not st.backupZip.isRestoring && not st.bulkExport.isBulkExporting && not st.isLoggingOut) $ do
        let effectiveScope :: ZipExportScope
            effectiveScope = case (st.backupZip.zipScope, st.filterState.status) of
                (ZipScopeCurrentFilter, StatusTrashed) -> ZipScopeAllActive
                (sc, _)                                -> sc

            nextZipSeq :: Int
            nextZipSeq = st.backupZip.zipExportSeq + 1
        case st.authState of
            AuthAuthenticated _ | st.networkStatus == NetworkOnline -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    firstQuery :: DocumentListQuery
                    firstQuery = buildZipListQuery effectiveScope st.filterState defaultListOffsetValue
                modify $ \ s -> s
                    { backupZip    = s.backupZip
                        { isZipExporting           = True
                        , zipExportSeq             = nextZipSeq
                        , zipExportProgress        = Just (0, 0)
                        , zipExportError           = Nothing
                        , zipBatchFetchUnsupported = False
                        }
                    , lastError    = Nothing
                    , statusNotice = Nothing
                    }
                withAuthedApi env (\ api -> BackupZipAct . ZipExportPageLoaded seqNo nextZipSeq effectiveScope [] <$> listDocuments api firstQuery)
            _ | Just uid <- currentUserId st -> do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    trimmedQuery :: Text
                    trimmedQuery = Txt.strip st.filterState.searchInput
                modify $ \ s -> s
                    { backupZip    = s.backupZip
                        { isZipExporting           = True
                        , zipExportSeq             = nextZipSeq
                        , zipExportProgress        = Just (0, 0)
                        , zipExportError           = Nothing
                        , zipBatchFetchUnsupported = False
                        }
                    , lastError    = Nothing
                    , statusNotice = Nothing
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
                    pure (BackupZipAct (OfflineZipExportLoaded seqNo nextZipSeq effectiveScope mBodyIds eStored))
            _ -> pure ()

-- | 'CancelZipExport' アクションを処理する: 進行中の ZIP 一括エクスポートをキャンセルする
handleCancelZipExport :: ClientEnv -> Effect () () ClientState ClientAction
handleCancelZipExport env = do
    st <- get
    when st.backupZip.isZipExporting $ do
        modify $ \ s -> setAutoDismissNotice env.messages.backupZipUi.noticeZipExportCancelled s
            { backupZip = s.backupZip
                { isZipExporting    = False
                , zipExportSeq      = s.backupZip.zipExportSeq + 1
                , zipExportProgress = Nothing
                , zipExportHandle   = Nothing
                , zipExportError    = Nothing
                }
            }
        maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle

-- | 'ZipExportPageLoaded' アクションを処理する: ZIP 出力用の文書一覧ページ取得結果 (認証世代, ZIP世代, 対象範囲, 蓄積サマリ, 結果)
handleZipExportPageLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> ZipExportScope
    -> [DocumentSummary]
    -> Either ApiClientError DocumentListResponse
    -> Effect () () ClientState ClientAction
handleZipExportPageLoaded env seqNo zipSeq effectiveScope accSummaries ePage =
    guardAuthResponse env seqNo ePage $ do
        st <- get
        when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
            case ePage of
                Left apiErr ->
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { isZipExporting    = False
                            , zipExportProgress = Nothing
                            , zipExportHandle   = Nothing
                            , zipExportError    = Just (formatApiClientError env.messages apiErr)
                            }
                        }
                Right page ->
                    let merged :: [DocumentSummary]
                        merged = accSummaries <> page.documents

                        nextOff :: Int
                        nextOff = length merged
                    in  if not (null page.documents) && nextOff < nonNegativeIntValue page.total
                            then case mkListOffset nextOff of
                                Left _ -> startZipExportBodyFetch env seqNo zipSeq effectiveScope merged
                                Right off ->
                                    let nextQuery :: DocumentListQuery
                                        nextQuery = buildZipListQuery effectiveScope st.filterState off
                                    in  withAuthedApi env (\ api -> BackupZipAct . ZipExportPageLoaded seqNo zipSeq effectiveScope merged <$> listDocuments api nextQuery)
                            else startZipExportBodyFetch env seqNo zipSeq effectiveScope merged

-- | 'ZipExportStreamStarted' アクションを処理する: ZIP ストリーミング出力の開始結果 (認証世代, ZIP世代, 対象サマリ, ローカル専用未同期, 予約パス集合, ハンドル)
handleZipExportStreamStarted ::
       ClientEnv
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Set Text
    -> Either Text Int
    -> Effect () () ClientState ClientAction
handleZipExportStreamStarted env seqNo zipSeq deduped localOnlyPending usedSeed eHandle = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
        then case eHandle of
            Right h -> io_ (env.fileTransfer.abortZipExport h)
            Left _  -> pure ()
        else case eHandle of
            Left err ->
                io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
            Right handle -> do
                let totalCnt :: Int
                    totalCnt = length deduped + length localOnlyPending
                modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                stepZipExportBodyFetch env seqNo zipSeq handle 0 totalCnt usedSeed deduped localOnlyPending

-- | 'ZipExportDocLoaded' アクションを処理する: ZIP 出力用の単一文書本文取得結果
handleZipExportDocLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleZipExportDocLoaded env seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        if not (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then io_ (env.fileTransfer.abortZipExport handle)
            else case eDoc of
                Left apiErr -> do
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { isZipExporting    = False
                            , zipExportProgress = Nothing
                            , zipExportHandle   = Nothing
                            , zipExportError    = Just (formatApiClientError env.messages apiErr)
                            }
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
                    io (BackupZipAct . ZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed remaining localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)

-- | 'ZipExportBatchLoaded' アクションを処理する: ZIP 出力用の複数文書一括取得結果 (M77 RF-API-04)。
handleZipExportBatchLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentSummary]
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either ApiClientError BatchFetchDocumentsResponse
    -> Effect () () ClientState ClientAction
handleZipExportBatchLoaded env seqNo zipSeq handle doneCnt totalCnt usedPaths batchTargets afterBatch localOnlyPending eBatch =
    guardAuthResponse env seqNo eBatch $ do
        st <- get
        if not (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
            then io_ (env.fileTransfer.abortZipExport handle)
            else case eBatch of
                Left apiErr
                    | isBatchFetchNotFoundError apiErr
                    , firstSum : restTargets <- batchTargets -> do
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { zipBatchFetchUnsupported = True
                                }
                            }
                        withAuthedApi env $ \ api ->
                            BackupZipAct . ZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths (restTargets <> afterBatch) localOnlyPending
                                <$> getDocument api firstSum.id
                    | otherwise -> do
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { isZipExporting    = False
                                , zipExportProgress = Nothing
                                , zipExportHandle   = Nothing
                                , zipExportError    = Just (formatApiClientError env.messages apiErr)
                                }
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
                        ([], firstTrunc : restTrunc) ->
                            withAuthedApi env $ \ api ->
                                BackupZipAct . ZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths (restTrunc <> afterBatch) localOnlyPending
                                    <$> getDocument api firstTrunc.id
                        _ -> do
                            let uidMay :: Maybe UserId
                                uidMay = currentUserId st

                                effectiveDocs :: [Document]
                                effectiveDocs = map (overlayOwnedPending uidMay st.pendingSaves) batchRes.documents

                                nextDoneCnt :: Int
                                nextDoneCnt = doneCnt + length effectiveDocs

                                nextTotalCnt :: Int
                                nextTotalCnt = max nextDoneCnt (totalCnt - missingCount)

                                nextRemaining :: [DocumentSummary]
                                nextRemaining = truncatedSummaries <> afterBatch

                                (entrySpecs, nextUsed) = prepareZipBatchEntries usedPaths effectiveDocs
                            io $ do
                                eAppended <- appendZipEntries handle entrySpecs
                                pure (BackupZipAct (ZipExportDocAppended seqNo zipSeq handle nextDoneCnt nextTotalCnt nextUsed nextRemaining localOnlyPending eAppended))
  where
    appendZipEntries :: Int -> [ZipEntrySpec] -> IO (Either Text ())
    appendZipEntries _ [] = pure (Right ())
    appendZipEntries h (spec : specs) = do
        eRes <- env.fileTransfer.appendZipExportEntry h spec
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendZipEntries h specs

-- | 'ZipExportDocAppended' アクションを処理する: ZIP 出力用の単一エントリ追記結果
handleZipExportDocAppended ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleZipExportDocAppended env seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending eAppend = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
        then io_ (env.fileTransfer.abortZipExport handle)
        else case eAppend of
            Left err -> do
                io_ (env.fileTransfer.abortZipExport handle)
                io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
            Right () ->
                stepZipExportBodyFetch env seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending

-- | 'OfflineZipExportLoaded' アクションを処理する: オフライン ZIP 出力用のキャッシュサマリ一覧および本文検索一致 ID 取得結果
handleOfflineZipExportLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> ZipExportScope
    -> Maybe (Set DocumentId)
    -> Either Text [CachedDocumentSummary]
    -> Effect () () ClientState ClientAction
handleOfflineZipExportLoaded env seqNo zipSeq effectiveScope mBodyMatchIds eStored = do
    st <- get
    when (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
        case currentUserId st of
            Nothing -> pure ()
            Just uid -> case eStored of
                Left err ->
                    io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
                Right storedSummaries -> do
                    let (targetIds, localOnlyPending, effectiveFolders) =
                            selectOfflineZipTargets uid effectiveScope mBodyMatchIds st storedSummaries

                        totalCnt :: Int
                        totalCnt = length targetIds + length localOnlyPending
                    if totalCnt == 0
                        then io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Right 0)))))
                        else do
                            let usedSeed :: Set Text
                                usedSeed = collectZipDirectoryPaths effectiveFolders
                            modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (0, totalCnt) } })
                            io $ do
                                now <- env.getCurrentUtcTime
                                eHandle <- env.fileTransfer.beginZipExport now
                                pure (BackupZipAct (OfflineZipExportStreamStarted seqNo zipSeq targetIds localOnlyPending usedSeed eHandle))

-- | 'OfflineZipExportStreamStarted' アクションを処理する: オフライン ZIP ストリーミング開始結果
handleOfflineZipExportStreamStarted ::
       ClientEnv
    -> Int
    -> Int
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Set Text
    -> Either Text Int
    -> Effect () () ClientState ClientAction
handleOfflineZipExportStreamStarted env seqNo zipSeq targetIds localOnlyPending usedSeed eHandle = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
        then case eHandle of
            Right h -> io_ (env.fileTransfer.abortZipExport h)
            Left _  -> pure ()
        else case eHandle of
            Left err ->
                io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
            Right handle -> do
                let totalCnt :: Int
                    totalCnt = length targetIds + length localOnlyPending
                modify (\ s -> s { backupZip = s.backupZip { zipExportHandle = Just handle } })
                stepOfflineZipExport env seqNo zipSeq handle 0 totalCnt usedSeed targetIds localOnlyPending

-- | 'OfflineZipExportDocLoaded' アクションを処理する: オフライン ZIP 出力用の単一キャッシュ文書読込結果
handleOfflineZipExportDocLoaded ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> DocumentId
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Either Text (Maybe CachedDocument)
    -> Effect () () ClientState ClientAction
handleOfflineZipExportDocLoaded env seqNo zipSeq handle doneCnt totalCnt usedPaths targetId rest localOnlyPending eCached = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
        then io_ (env.fileTransfer.abortZipExport handle)
        else case eCached of
            Left err -> do
                io_ (env.fileTransfer.abortZipExport handle)
                io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
            Right (Just cd) | Just cd.ownerId == currentUserId st && not (isTrashed cd.document) -> do
                let effectiveDoc :: Document
                    effectiveDoc = case findOwnedPendingSave cd.ownerId targetId st.pendingSaves of
                        Just ps -> overlayPendingSaveOnDocument ps cd.document
                        Nothing -> cd.document

                    (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                io (BackupZipAct . OfflineZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
            Right _ ->
                stepOfflineZipExport env seqNo zipSeq handle doneCnt (max doneCnt (totalCnt - 1)) usedPaths rest localOnlyPending

-- | 'OfflineZipExportDocAppended' アクションを処理する: オフライン ZIP 出力用の単一エントリ追記結果
handleOfflineZipExportDocAppended ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Either Text ()
    -> Effect () () ClientState ClientAction
handleOfflineZipExportDocAppended env seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending eAppend = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq)
        then io_ (env.fileTransfer.abortZipExport handle)
        else case eAppend of
            Left err -> do
                io_ (env.fileTransfer.abortZipExport handle)
                io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err)))))
            Right () ->
                stepOfflineZipExport env seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending

-- | 'ZipExportFinished' アクションを処理する: フォルダ階層 ZIP 一括エクスポートの完了結果 (認証世代, ZIP世代, 結果件数)
handleZipExportFinished ::
       ClientEnv
    -> Int
    -> Int
    -> Either ApiClientError (Either Text Int)
    -> Effect () () ClientState ClientAction
handleZipExportFinished env seqNo zipSeq eResult = do
    st <- get
    when (st.authSessionSeq == seqNo && isJust (currentUserProfile st)) $
        case eResult of
            Left apiErr | isAuthMismatchError apiErr -> do
                maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
                handleAuthUserMismatch env
            Left apiErr | isUnauthorizedError apiErr && isJust (currentAuthSession st) -> do
                maybe (pure ()) (io_ . env.fileTransfer.abortZipExport) st.backupZip.zipExportHandle
                handleSessionExpired env
            _ | st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq ->
                modify $ \ s ->
                    let bUi :: BackupZipUiMessages
                        bUi = env.messages.backupZipUi

                        baseBz :: BackupZipModalState
                        baseBz = s.backupZip
                            { isZipExporting    = False
                            , zipExportProgress = Nothing
                            , zipExportHandle   = Nothing
                            }
                    in  case eResult of
                            Left apiErr ->
                                s { backupZip = baseBz { zipExportError = Just (formatApiClientError env.messages apiErr) } }
                            Right (Left exportErr) ->
                                s { backupZip = baseBz { zipExportError = Just (env.messages.errExportFailedPrefix <> " (" <> exportErr <> ")") } }
                            Right (Right 0) ->
                                setAutoDismissNotice bUi.noticeZipExportEmpty (s { backupZip = baseBz { zipExportError = Nothing } })
                            Right (Right cnt) ->
                                setAutoDismissNotice
                                    (bUi.noticeZipExportDonePrefix <> Txt.pack (show cnt) <> bUi.noticeZipExportDoneSuffix)
                                    (s { backupZip = baseBz { zipExportError = Nothing } })
            _ -> pure ()

-- | 'RequestPickBackupJsonFile' アクションを処理する: 復元対象の JSON / ZIP バックアップファイル選択ダイアログを開く
handleRequestPickBackupJsonFile :: ClientEnv -> Effect () () ClientState ClientAction
handleRequestPickBackupJsonFile env = do
    st <- get
    when (isJust (currentUserProfile st) && not (isSwrPending st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting && not st.isImportingDocument && not st.isCreatingDocument && isNothing st.duplicatingDocId && not st.bulkOrganize.isMutating && not st.bulkTrash.isBulkTrashMutating && not st.isLoggingOut) $ do
        let seqNo :: Int
            seqNo = st.authSessionSeq
        io (BackupZipAct . BackupOrZipFilePicked seqNo <$> env.fileTransfer.pickBackupOrZipFile)

-- | 'BackupJsonFilePicked' アクションを処理する: バックアップ JSON ファイル選択結果 (認証世代, 選択結果、後方互換・テスト用)
handleBackupJsonFilePicked :: ClientEnv -> Int -> FilePickResult -> Effect () () ClientState ClientAction
handleBackupJsonFilePicked env seqNo pickRes =
    handleBackupOrZipFilePicked env seqNo (filePickToBackupOrZipPick pickRes)

-- | 'BackupOrZipFilePicked' アクションを処理する: JSON または ZIP バックアップファイルの選択・事前スキャン結果
handleBackupOrZipFilePicked :: ClientEnv -> Int -> BackupOrZipPickResult -> Effect () () ClientState ClientAction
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
                        , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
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
                        , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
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
                , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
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
    -> Int
    -> Int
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
       Int
    -> Int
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
    when (isJust (currentUserId st) && not (isSwrPending st) && not st.backupZip.isRestoring && not st.backupZip.isZipExporting && not st.bulkExport.isBulkExporting && not st.backupZip.isLoadingExisting && not st.isImportingDocument && not st.isCreatingDocument && isNothing st.duplicatingDocId && not st.bulkOrganize.isMutating && not st.bulkTrash.isBulkTrashMutating && not st.isLoggingOut) $ do
        let existing :: [DocumentSummary]
            existing = fromMaybe st.documentSummaries st.backupZip.existingSummaries

            seqNo :: Int
            seqNo = st.authSessionSeq

            nextRestoreSeq :: Int
            nextRestoreSeq = st.backupZip.restoreSeq + 1
        case (st.backupZip.parsedBundle, st.backupZip.parsedZipArchive) of
            (Just bundle, _) -> do
                let plan :: BackupRestorePlan
                    plan = planBackupRestore st.backupZip.conflictPolicy existing bundle

                    totalToCreate :: Int
                    totalToCreate = length plan.entriesToImport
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
                        , lastError    = Nothing
                        , statusNotice = Nothing
                        }
                    stepBackupRestore env seqNo nextRestoreSeq totalToCreate 0 plan.skippedCount 0 Nothing plan.entriesToImport
            (_, Just archive) -> do
                let zipPlan :: ZipImportPlan
                    zipPlan = planZipImport st.backupZip.conflictPolicy existing archive

                    totalToCreate :: Int
                    totalToCreate = length zipPlan.zipEntriesToImport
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
                        , lastError    = Nothing
                        , statusNotice = Nothing
                        }
                    stepZipRestore env seqNo nextRestoreSeq archive.zipHandle totalToCreate 0 zipPlan.zipSkippedCount 0 Nothing zipPlan.zipEntriesToImport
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
                , restoreSeq        = s.backupZip.restoreSeq + 1
                , restoreProgress   = Nothing
                , restoreFirstError = Nothing
                , restoreReport     = Just report
                }
            }
        refreshAfterBackupRestore env (createdCnt > 0)

-- | 'BackupRestoreItemCompleted' アクションを処理する: オンライン復元 1 件完了応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, API結果)
handleBackupRestoreItemCompleted ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [BackupDocumentEntry]
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleBackupRestoreItemCompleted env seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
            then case eDoc of
                Right createdDoc -> do
                    let nextCreated :: Int
                        nextCreated = createdCnt + 1

                        doneCnt :: Int
                        doneCnt = nextCreated + failedCnt

                        createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary createdDoc
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { restoreProgress   = Just (doneCnt, totalCnt)
                            , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                            , existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                            }
                        }
                    stepBackupRestore env seqNo rSeq totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
                Left apiErr ->
                    let nextFailed :: Int
                        nextFailed = failedCnt + 1
                    in  if isBackupRestoreQuotaError apiErr
                            then
                                let quotaDetail :: Maybe Text
                                    quotaDetail = mFirstErr <|> formatBackupRestoreQuotaDetail apiErr
                                in  finishBackupRestore env BackupRestoreReport
                                        { createdCount   = createdCnt
                                        , skippedCount   = skippedCnt
                                        , failedCount    = nextFailed
                                        , remainingCount = length rest
                                        , stoppedByQuota = True
                                        , wasCancelled   = False
                                        , stoppedOffline = False
                                        , firstError     = quotaDetail
                                        }
                            else
                                let errDetail :: Text
                                    errDetail = formatApiClientError env.messages apiErr

                                    nextFirstErr :: Maybe Text
                                    nextFirstErr = mFirstErr <|> Just errDetail
                                in  if isBackupRestoreNetworkError apiErr
                                        then finishBackupRestore env BackupRestoreReport
                                            { createdCount   = createdCnt
                                            , skippedCount   = skippedCnt
                                            , failedCount    = nextFailed
                                            , remainingCount = length rest
                                            , stoppedByQuota = False
                                            , wasCancelled   = False
                                            , stoppedOffline = True
                                            , firstError     = nextFirstErr
                                            }
                                        else do
                                            let doneCnt :: Int
                                                doneCnt = createdCnt + nextFailed
                                            modify $ \ s -> s
                                                { backupZip = s.backupZip
                                                    { restoreProgress   = Just (doneCnt, totalCnt)
                                                    , restoreLiveCounts = (createdCnt, skippedCnt, nextFailed)
                                                    , restoreFirstError = nextFirstErr
                                                    }
                                                }
                                            stepBackupRestore env seqNo rSeq totalCnt createdCnt skippedCnt nextFailed nextFirstErr rest
            else case eDoc of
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

-- | 'BackupRestoreOfflineItemSaved' アクションを処理する: オフライン復元 1 件永続化応答 (認証世代, 復元世代, 予定総数, 作成数, スキップ数, 失敗数, 先頭エラー, 残エントリ, 永続化結果)
handleBackupRestoreOfflineItemSaved ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [BackupDocumentEntry]
    -> Either Text (Document, PendingSyncSave, CachedDocument)
    -> Effect () () ClientState ClientAction
handleBackupRestoreOfflineItemSaved env seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eSaved = do
    st <- get
    when (st.authSessionSeq == seqNo) $
        if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
            then case eSaved of
                Left dbErr ->
                    finishBackupRestore env BackupRestoreReport
                        { createdCount   = createdCnt
                        , skippedCount   = skippedCnt
                        , failedCount    = failedCnt + 1
                        , remainingCount = length rest
                        , stoppedByQuota = False
                        , wasCancelled   = False
                        , stoppedOffline = False
                        , firstError     = mFirstErr <|> Just dbErr
                        }
                Right (localDoc, pendingItem, cachedRec) -> do
                    let nextCreated :: Int
                        nextCreated = createdCnt + 1

                        doneCnt :: Int
                        doneCnt = nextCreated + failedCnt

                        createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary localDoc
                    modify $ \ s ->
                        let withLru :: ClientState
                            withLru = insertCachedDocWithLru cachedRec s

                            withPending :: ClientState
                            withPending = withLru
                                { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                , backupZip    = withLru.backupZip
                                    { restoreProgress   = Just (doneCnt, totalCnt)
                                    , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                                    , existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                    }
                                }
                        in  refreshOfflineSummariesInState withPending
                    stepBackupRestore env seqNo rSeq totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
            else case eSaved of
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
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> ZipImportCandidate
    -> [ZipImportCandidate]
    -> ZipEntryReadResult
    -> Effect () () ClientState ClientAction
handleZipRestoreEntryRead env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr cand rest readRes = do
    st <- get
    when (st.authSessionSeq == seqNo && st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq) $
        case readRes of
            ZipEntryReadError _ errDetail -> do
                let nextFailed :: Int
                    nextFailed = failedCnt + 1

                    doneCnt :: Int
                    doneCnt = createdCnt + nextFailed

                    nextFirstErr :: Maybe Text
                    nextFirstErr = mFirstErr <|> Just (prefixFileNameForError cand.zipCandPath errDetail)
                modify $ \ s -> s
                    { backupZip = s.backupZip
                        { restoreProgress   = Just (doneCnt, totalCnt)
                        , restoreLiveCounts = (createdCnt, skippedCnt, nextFailed)
                        , restoreFirstError = nextFirstErr
                        }
                    }
                stepZipRestore env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt nextFailed nextFirstErr rest
            ZipEntryReadOk _ rawContent ->
                case buildCreateRequestFromZipEntry cand rawContent of
                    Left vErr -> do
                        let nextFailed :: Int
                            nextFailed = failedCnt + 1

                            doneCnt :: Int
                            doneCnt = createdCnt + nextFailed

                            nextFirstErr :: Maybe Text
                            nextFirstErr = mFirstErr <|> Just (prefixFileNameForError cand.zipCandPath (formatValidationError env.messages vErr))
                        modify $ \ s -> s
                            { backupZip = s.backupZip
                                { restoreProgress   = Just (doneCnt, totalCnt)
                                , restoreLiveCounts = (createdCnt, skippedCnt, nextFailed)
                                , restoreFirstError = nextFirstErr
                                }
                            }
                        stepZipRestore env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt nextFailed nextFirstErr rest
                    Right createReq ->
                        case st.authState of
                            AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                                withAuthedApi env (\ api -> BackupZipAct . ZipRestoreItemCompleted seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr rest <$> createDocument api session.csrfToken createReq)
                            _ -> case currentUserId st of
                                Nothing -> pure ()
                                Just uid -> do
                                    let nextSeq :: Int
                                        nextSeq = st.localDocSeq + 1
                                    modify (\ s -> s { localDocSeq = nextSeq })
                                    io $ do
                                        now <- env.getCurrentUtcTime
                                        eSaved <- persistOfflineCreatedRequest env uid now nextSeq createReq
                                        pure (BackupZipAct (ZipRestoreOfflineItemSaved seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eSaved))

-- | 'ZipRestoreItemCompleted' アクションを処理する: オンライン ZIP 復元 1 件作成完了応答
handleZipRestoreItemCompleted ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [ZipImportCandidate]
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleZipRestoreItemCompleted env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
            then case eDoc of
                Right createdDoc -> do
                    let nextCreated :: Int
                        nextCreated = createdCnt + 1

                        doneCnt :: Int
                        doneCnt = nextCreated + failedCnt

                        createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary createdDoc
                    modify $ \ s -> s
                        { backupZip = s.backupZip
                            { restoreProgress   = Just (doneCnt, totalCnt)
                            , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                            , existingSummaries = fmap (createdSummary :) s.backupZip.existingSummaries
                            }
                        }
                    stepZipRestore env seqNo rSeq zipHandle totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
                Left apiErr ->
                    let nextFailed :: Int
                        nextFailed = failedCnt + 1
                    in  if isBackupRestoreQuotaError apiErr
                            then
                                let quotaDetail :: Maybe Text
                                    quotaDetail = mFirstErr <|> formatBackupRestoreQuotaDetail apiErr
                                in  finishBackupRestore env BackupRestoreReport
                                        { createdCount   = createdCnt
                                        , skippedCount   = skippedCnt
                                        , failedCount    = nextFailed
                                        , remainingCount = length rest
                                        , stoppedByQuota = True
                                        , wasCancelled   = False
                                        , stoppedOffline = False
                                        , firstError     = quotaDetail
                                        }
                            else
                                let errDetail :: Text
                                    errDetail = formatApiClientError env.messages apiErr

                                    nextFirstErr :: Maybe Text
                                    nextFirstErr = mFirstErr <|> Just errDetail
                                in  if isBackupRestoreNetworkError apiErr
                                        then finishBackupRestore env BackupRestoreReport
                                            { createdCount   = createdCnt
                                            , skippedCount   = skippedCnt
                                            , failedCount    = nextFailed
                                            , remainingCount = length rest
                                            , stoppedByQuota = False
                                            , wasCancelled   = False
                                            , stoppedOffline = True
                                            , firstError     = nextFirstErr
                                            }
                                        else do
                                            let doneCnt :: Int
                                                doneCnt = createdCnt + nextFailed
                                            modify $ \ s -> s
                                                { backupZip = s.backupZip
                                                    { restoreProgress   = Just (doneCnt, totalCnt)
                                                    , restoreLiveCounts = (createdCnt, skippedCnt, nextFailed)
                                                    , restoreFirstError = nextFirstErr
                                                    }
                                                }
                                            stepZipRestore env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt nextFailed nextFirstErr rest
            else case eDoc of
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

-- | 'ZipRestoreOfflineItemSaved' アクションを処理する: オフライン ZIP 復元 1 件永続化応答
handleZipRestoreOfflineItemSaved ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [ZipImportCandidate]
    -> Either Text (Document, PendingSyncSave, CachedDocument)
    -> Effect () () ClientState ClientAction
handleZipRestoreOfflineItemSaved env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eSaved = do
    st <- get
    when (st.authSessionSeq == seqNo) $
        if st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq
            then case eSaved of
                Left dbErr ->
                    finishBackupRestore env BackupRestoreReport
                        { createdCount   = createdCnt
                        , skippedCount   = skippedCnt
                        , failedCount    = failedCnt + 1
                        , remainingCount = length rest
                        , stoppedByQuota = False
                        , wasCancelled   = False
                        , stoppedOffline = False
                        , firstError     = mFirstErr <|> Just dbErr
                        }
                Right (localDoc, pendingItem, cachedRec) -> do
                    let nextCreated :: Int
                        nextCreated = createdCnt + 1

                        doneCnt :: Int
                        doneCnt = nextCreated + failedCnt

                        createdSummary :: DocumentSummary
                        createdSummary = toDocumentSummary localDoc
                    modify $ \ s ->
                        let withLru :: ClientState
                            withLru = insertCachedDocWithLru cachedRec s

                            withPending :: ClientState
                            withPending = withLru
                                { pendingSaves = enqueuePendingSave pendingItem withLru.pendingSaves
                                , backupZip    = withLru.backupZip
                                    { restoreProgress   = Just (doneCnt, totalCnt)
                                    , restoreLiveCounts = (nextCreated, skippedCnt, failedCnt)
                                    , existingSummaries = fmap (createdSummary :) withLru.backupZip.existingSummaries
                                    }
                                }
                        in  refreshOfflineSummariesInState withPending
                    stepZipRestore env seqNo rSeq zipHandle totalCnt nextCreated skippedCnt failedCnt mFirstErr rest
            else case eSaved of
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

-- | 'MultiImportFinished' アクションを処理する: 複数ファイル一括インポートの完了結果 (セッション世代番号, 認証エラー / (作成文書一覧, 失敗件数, 先頭エラー))
handleMultiImportFinished ::
       ClientEnv
    -> Int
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
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe FolderPath
    -> TagSet
    -> Bool
    -> FilePickResult
    -> Effect () () ClientState ClientAction
handleMultiImportFileRead env seqNo importSeq handle idx totalFiles targetFolder targetTags parseFm readRes = do
    st <- get
    if not (st.authSessionSeq == seqNo && st.isImportingDocument && st.multiImport.multiImportSeq == importSeq)
        then io_ (env.fileTransfer.abortImportSession handle)
        else case readRes of
            FilePickSelected imported ->
                case prepareImportedDocumentRequestWithFrontmatter parseFm imported targetFolder targetTags of
                    Left importErr -> do
                        let detail :: Text
                            detail = formatFileImportError env.messages (withImportFileName imported.fileName importErr)
                        recordSequentialMultiImportFailure detail (idx + 1) totalFiles
                        stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm
                    Right createReq ->
                        case st.authState of
                            AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                                withAuthedApi env (\ api -> MultiImportItemCompleted seqNo importSeq handle idx totalFiles imported.fileName targetFolder targetTags parseFm <$> createDocument api session.csrfToken createReq)
                            _ -> case currentUserId st of
                                Nothing -> do
                                    io_ (env.fileTransfer.abortImportSession handle)
                                    finalizeSequentialMultiImport env False False False
                                Just uid -> do
                                    let nextSeq :: Int
                                        nextSeq = st.localDocSeq + 1
                                    modify (\ s -> s { localDocSeq = nextSeq })
                                    io $ do
                                        now <- env.getCurrentUtcTime
                                        eSaved <- persistOfflineCreatedRequest env uid now nextSeq createReq
                                        pure (MultiImportOfflineItemSaved seqNo importSeq handle idx totalFiles imported.fileName targetFolder targetTags parseFm eSaved)
            FilePickError importErr -> do
                let detail :: Text
                    detail = formatFileImportError env.messages importErr
                recordSequentialMultiImportFailure detail (idx + 1) totalFiles
                stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm
            _ -> do
                recordSequentialMultiImportFailure env.messages.errImportFailedPrefix (idx + 1) totalFiles
                stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm

-- | 'MultiImportItemCompleted' アクションを処理する: オンライン複数ファイル逐次インポートの 1 件作成完了応答
handleMultiImportItemCompleted ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Text
    -> Maybe FolderPath
    -> TagSet
    -> Bool
    -> Either ApiClientError Document
    -> Effect () () ClientState ClientAction
handleMultiImportItemCompleted env seqNo importSeq handle idx totalFiles fileName targetFolder targetTags parseFm eDoc =
    guardAuthResponse env seqNo eDoc $ do
        st <- get
        if not (st.isImportingDocument && st.multiImport.multiImportSeq == importSeq)
            then do
                io_ (env.fileTransfer.abortImportSession handle)
                case eDoc of
                    Right createdDoc -> do
                        cacheDocumentLocally env createdDoc
                        reloadDocumentsForCurrentFilter env
                        reloadTagsAndFolders env
                    Left _ -> pure ()
            else case eDoc of
                Right createdDoc -> do
                    cacheDocumentLocally env createdDoc
                    modify $ \ s ->
                        let (okCnt, failCnt) = s.multiImport.multiImportLiveCounts
                        in  s
                                { multiImport = s.multiImport
                                    { multiImportProgress   = Just (idx + 1, totalFiles)
                                    , multiImportLiveCounts = (okCnt + 1, failCnt)
                                    , multiImportLastDoc    = Just createdDoc
                                    }
                                }
                    stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm
                Left apiErr -> do
                    let detail :: Text
                        detail = prefixFileNameForError fileName (formatApiClientError env.messages apiErr)
                    recordSequentialMultiImportFailure detail (idx + 1) totalFiles
                    if isBackupRestoreQuotaError apiErr
                        then do
                            io_ (env.fileTransfer.abortImportSession handle)
                            finalizeSequentialMultiImport env False True False
                        else if isBackupRestoreNetworkError apiErr
                            then do
                                io_ (env.fileTransfer.abortImportSession handle)
                                finalizeSequentialMultiImport env False False True
                            else stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm

-- | 'MultiImportOfflineItemSaved' アクションを処理する: オフライン複数ファイル逐次インポートの 1 件永続化応答
handleMultiImportOfflineItemSaved ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Text
    -> Maybe FolderPath
    -> TagSet
    -> Bool
    -> Either Text (Document, PendingSyncSave, CachedDocument)
    -> Effect () () ClientState ClientAction
handleMultiImportOfflineItemSaved env seqNo importSeq handle idx totalFiles fileName targetFolder targetTags parseFm eSaved = do
    st <- get
    when (st.authSessionSeq == seqNo) $
        if not (st.isImportingDocument && st.multiImport.multiImportSeq == importSeq)
            then do
                io_ (env.fileTransfer.abortImportSession handle)
                case eSaved of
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
            else case eSaved of
                Left dbErr -> do
                    recordSequentialMultiImportFailure (prefixFileNameForError fileName dbErr) (idx + 1) totalFiles
                    io_ (env.fileTransfer.abortImportSession handle)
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
                                    { multiImportProgress   = Just (idx + 1, totalFiles)
                                    , multiImportLiveCounts = (okCnt + 1, failCnt)
                                    , multiImportLastDoc    = Just localDoc
                                    }
                                }
                        in  refreshOfflineSummariesInState withPending
                    stepSequentialMultiImport env seqNo importSeq handle (idx + 1) totalFiles targetFolder targetTags parseFm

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
                && not st.isImportingDocument
                && not st.isCreatingDocument
                && isNothing st.duplicatingDocId
                && not st.bulkOrganize.isMutating
                && not st.bulkTrash.isBulkTrashMutating
                && not st.backupZip.isRestoring
                && not st.backupZip.isZipExporting
                && (not (hasBlockingModalOpen st) || st.backupZip.backupModalOpen)

        canAcceptTextDrop :: Bool
        canAcceptTextDrop =
            isAuthed
                && not st.isLoggingOut
                && not (hasBlockingModalOpen st)
                && not st.isImportingDocument
                && not st.isCreatingDocument
                && isNothing st.duplicatingDocId
                && not st.bulkOrganize.isMutating
                && not st.bulkTrash.isBulkTrashMutating
                && not st.backupZip.isRestoring
                && not st.backupZip.isZipExporting
    case dropEvt of
        FileDropBackupOrZip bzPick ->
            if not canAcceptBackupDrop
                then case bzPick of
                    BackupPickZip _ handle _ _ _ -> io_ (env.fileTransfer.abortZipImport handle)
                    _                            -> pure ()
                else do
                    let seqNo :: Int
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
handleConvertedExportCopied :: ClientEnv -> Int -> Either Text () -> Effect () () ClientState ClientAction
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
handleConvertedRichHtmlCopied :: ClientEnv -> Int -> Either Text () -> Effect () () ClientState ClientAction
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
        || st.isImportingDocument
        || st.isCreatingDocument
        || isJust st.duplicatingDocId
        || st.bulkOrganize.isMutating
        || st.bulkTrash.isBulkTrashMutating
        || st.backupZip.isRestoring
        || st.backupZip.isZipExporting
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
                    && not st.isImportingDocument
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

            seqNo :: Int
            seqNo = st.authSessionSeq

            parseFm :: Bool
            parseFm = st.importParseFrontmatter

            unsupErrs :: [Text]
            unsupErrs = map (\ fn -> prefixFileNameForError fn env.messages.backupZipUi.errDropUnsupportedFile) unsupNames
        case currentAuthSession st of
            Just session
                | st.networkStatus == NetworkOnline
                    && not st.isImportingDocument
                    && not st.isCreatingDocument -> do
                    modify $ \ s -> s
                        { isImportingDocument          = True
                        , pendingListReloadAfterImport = fromTrash
                        , lastError                    = Nothing
                        , statusNotice                 = Nothing
                        }
                    withAuthedApi env $ \ api -> MultiImportFinished seqNo <$>
                        runMultiImport env.messages parseFm api session.csrfToken targetFolder targetTags importedFiles (map (formatFileImportError env.messages) readErrors <> unsupErrs)
            _ | Just uid <- currentUserId st
              , not st.isImportingDocument
              , not st.isCreatingDocument ->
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
                    && not st.isImportingDocument
                    && not st.isCreatingDocument ->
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
                            withAuthedApi env (\ api -> DocumentImported st.authSessionSeq imported.fileName <$> createDocument api session.csrfToken createReq)
            _ | Just uid <- currentUserId st
              , not st.isImportingDocument
              , not st.isCreatingDocument ->
                runOfflineLocalImport env uid st.authSessionSeq fromTrash targetFolder targetTags parseFm [imported] []
            _ -> modify (\ s -> s { pendingImportDiscardDocId = Nothing })

-- | 'OfflineImportCreated' アクションを処理する: オフラインインポート (@local-*@) の作成・永続化完了応答 (認証世代, 作成レコード群, 失敗件数, 先頭エラー)
handleOfflineImportCreated ::
       ClientEnv
    -> Int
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
                pure (OfflineWriteChecked seqNo (Just doc.id) (eWrite >> eCache))
        for_ mLastDoc $ \ doc -> do
            modify (\ s -> s { routing = s.routing { pendingDeepLinkDocId = Nothing } })
            syncBrowserUrl env HistoryPush (RouteDocument doc.id)
            syncEditorFromCurrentState env False
            io_ (env.sendEditorCmd CmdFocus)

-- | 'DocumentImported' アクションを処理する: インポートに伴う @POST /api/documents@ の結果受信 (認証セッション世代番号, 元ファイル名, 結果)
handleDocumentImported ::
       ClientEnv
    -> Int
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
    -> Int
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
        pure (OfflineImportCreated seqNo (reverse createdTuplesRev) totalFails (summarizeImportErrors allErrs))

startBulkExportBodyFetch :: ClientEnv -> Int -> Int -> [DocumentSummary] -> Effect () () ClientState ClientAction
startBulkExportBodyFetch env seqNo exportSeq summaries = do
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
            modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (0, totalCnt) } })
            io $ do
                now <- env.getCurrentUtcTime
                eHandle <- env.fileTransfer.beginBulkExportWithOptions now incTrashed incRevs
                pure (BackupZipAct (BulkExportStreamStarted seqNo exportSeq deduped localOnlyPending eHandle))

appendOrFetchBulkExportRevisions ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Document
    -> Effect () () ClientState ClientAction
appendOrFetchBulkExportRevisions env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending effectiveDoc = do
    st <- get
    let (_, incRevs) = st.bulkExport.bulkExportOptions
    if incRevs && not (isLocalDocumentId effectiveDoc.id)
        then
            let firstLim :: Maybe ListLimit
                firstLim = either (const Nothing) Just (mkListLimit (min 100 maxBackupRevisionsPerDoc))
            in  withAuthedApi env $ \ api ->
                    BackupZipAct . BulkExportDocRevisionsLoaded seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending []
                        <$> listDocumentRevisions api effectiveDoc.id firstLim (Just defaultListOffsetValue)
        else
            io (BackupZipAct . BulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt remaining localOnlyPending <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)

stepBulkExportRevisionDetail ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Document
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> [RevisionDetail]
    -> [RevisionNumber]
    -> Effect () () ClientState ClientAction
stepBulkExportRevisionDetail env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending accDetails [] =
    io (BackupZipAct . BulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt remaining localOnlyPending <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc (Just (reverse accDetails)))
stepBulkExportRevisionDetail env seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending accDetails (revNum : restRevNums) =
    withAuthedApi env $ \ api ->
        BackupZipAct . BulkExportDocRevisionDetailLoaded seqNo exportSeq handle doneCnt totalCnt effectiveDoc remaining localOnlyPending accDetails restRevNums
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
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepBulkExportBodyFetch env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending = do
    st <- get
    when (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq) $
        case remaining of
            [] -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (totalCnt, totalCnt) } })
                io $ do
                    eRest <- appendPendingDocs handle localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortBulkExport handle
                            pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishBulkExport handle totalCnt
                            pure $ BackupZipAct $ BulkExportFinished seqNo $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right totalCnt
            (summary : rest) -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (doneCnt, totalCnt) } })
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
                            in  appendOrFetchBulkExportRevisions env seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending effectiveDoc
                    _ ->
                        let (_, incRevs) = st.bulkExport.bulkExportOptions
                        in  case (not incRevs && not st.bulkExport.bulkBatchFetchUnsupported, currentAuthSession st) of
                                (True, Just session) ->
                                    let (batchTargets, afterBatch) =
                                            takeUncachedExportBatch False uidMay st.cachedDocuments exportBatchFetchChunkSize (summary : rest)
                                    in  withAuthedApi env $ \ api ->
                                            BackupZipAct . BulkExportBatchLoaded seqNo exportSeq handle doneCnt totalCnt batchTargets afterBatch localOnlyPending
                                                <$> batchFetchDocuments api session.csrfToken (map (.id) batchTargets)
                                _ ->
                                    withAuthedApi env (\ api -> BackupZipAct . BulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt rest localOnlyPending <$> getDocument api summary.id)
  where
    appendPendingDocs :: Int -> [PendingSyncSave] -> IO (Either Text ())
    appendPendingDocs _ [] = pure (Right ())
    appendPendingDocs h (ps : pss) = do
        eRes <- env.fileTransfer.appendBulkExportDocWithRevisions h (pendingSaveToDocument ps) Nothing
        case eRes of
            Left err -> pure (Left err)
            Right () -> appendPendingDocs h pss

stepOfflineBulkExport ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepOfflineBulkExport env seqNo exportSeq handle doneCnt totalCnt remaining localOnlyPending = do
    st <- get
    when (st.bulkExport.isBulkExporting && st.bulkExport.bulkExportSeq == exportSeq) $
        case remaining of
            [] -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (totalCnt, totalCnt) } })
                io $ do
                    eRest <- appendPendingDocs handle localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortBulkExport handle
                            pure (BackupZipAct (BulkExportFinished seqNo (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishBulkExport handle totalCnt
                            pure $ BackupZipAct $ BulkExportFinished seqNo $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right totalCnt
            (targetId : rest) -> do
                modify (\ s -> s { bulkExport = s.bulkExport { bulkExportProgress = Just (doneCnt, totalCnt) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves

                    (incTrashed, _) = st.bulkExport.bulkExportOptions
                case (uidMay, Map.lookup targetId st.cachedDocuments) of
                    (Just uid, Just cd) | cd.ownerId == uid && (incTrashed || not (isTrashed cd.document)) ->
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending
                        in  io (BackupZipAct . OfflineBulkExportDocAppended seqNo exportSeq handle (doneCnt + 1) totalCnt rest localOnlyPending <$> env.fileTransfer.appendBulkExportDocWithRevisions handle effectiveDoc Nothing)
                    (Just uid, _) ->
                        io (BackupZipAct . OfflineBulkExportDocLoaded seqNo exportSeq handle doneCnt totalCnt targetId rest localOnlyPending <$> env.offlineStore.getCachedDocument uid targetId)
                    (Nothing, _) ->
                        io_ (env.fileTransfer.abortBulkExport handle)
  where
    appendPendingDocs :: Int -> [PendingSyncSave] -> IO (Either Text ())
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
    -> Int
    -> Int
    -> ZipExportScope
    -> [DocumentSummary]
    -> Effect () () ClientState ClientAction
startZipExportBodyFetch env seqNo zipSeq effectiveScope summaries = do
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
                in  filterPendingSavesForZipScope uid effectiveScope st.filterState rawLocal

        totalCnt :: Int
        totalCnt = length deduped + length localOnlyPending
    if totalCnt == 0
        then io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Right 0)))))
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
            modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (0, totalCnt) } })
            io $ do
                now <- env.getCurrentUtcTime
                eHandle <- env.fileTransfer.beginZipExport now
                pure (BackupZipAct (ZipExportStreamStarted seqNo zipSeq deduped localOnlyPending usedSeed eHandle))

stepZipExportBodyFetch ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentSummary]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepZipExportBodyFetch env seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending = do
    st <- get
    when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
        case remaining of
            [] -> do
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (totalCnt, totalCnt) } })
                io $ do
                    eRest <- appendPendingZipDocs env handle usedPaths localOnlyPending
                    case eRest of
                        Left err -> do
                            env.fileTransfer.abortZipExport handle
                            pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err))))
                        Right () -> do
                            eFinish <- env.fileTransfer.finishZipExport handle
                            pure $ BackupZipAct $ ZipExportFinished seqNo zipSeq $ Right $ case eFinish of
                                Left err -> Left err
                                Right () -> Right totalCnt
            (summary : rest) -> do
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (doneCnt, totalCnt) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid summary.id st.pendingSaves
                case Map.lookup summary.id st.cachedDocuments of
                    Just cd
                        | Just cd.ownerId == uidMay
                            && cd.document.revision == summary.revision
                            && cd.document.updatedAt == summary.updatedAt
                            && cd.document.deletedAt == summary.deletedAt ->
                            let pinSyncedDoc :: Document
                                pinSyncedDoc = withDocumentSummary
                                    (\ sm -> sm { lifecycle = summary.lifecycle })
                                    cd.document

                                effectiveDoc :: Document
                                effectiveDoc = maybe pinSyncedDoc (`overlayPendingSaveOnDocument` pinSyncedDoc) mPending

                                (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                            in  io (BackupZipAct . ZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                    _ ->
                        case (not st.backupZip.zipBatchFetchUnsupported, currentAuthSession st) of
                            (True, Just session) ->
                                let (batchTargets, afterBatch) =
                                        takeUncachedExportBatch True uidMay st.cachedDocuments exportBatchFetchChunkSize (summary : rest)
                                in  withAuthedApi env $ \ api ->
                                        BackupZipAct . ZipExportBatchLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths batchTargets afterBatch localOnlyPending
                                            <$> batchFetchDocuments api session.csrfToken (map (.id) batchTargets)
                            _ ->
                                withAuthedApi env (\ api -> BackupZipAct . ZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths rest localOnlyPending <$> getDocument api summary.id)

stepOfflineZipExport ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Set Text
    -> [DocumentId]
    -> [PendingSyncSave]
    -> Effect () () ClientState ClientAction
stepOfflineZipExport env seqNo zipSeq handle doneCnt totalCnt usedPaths remaining localOnlyPending = do
    st <- get
    when (st.backupZip.isZipExporting && st.backupZip.zipExportSeq == zipSeq) $
        case remaining of
            [] ->
                if totalCnt == 0
                    then do
                        io_ (env.fileTransfer.abortZipExport handle)
                        io (pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Right 0)))))
                    else do
                        modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (totalCnt, totalCnt) } })
                        io $ do
                            eRest <- appendPendingZipDocs env handle usedPaths localOnlyPending
                            case eRest of
                                Left err -> do
                                    env.fileTransfer.abortZipExport handle
                                    pure (BackupZipAct (ZipExportFinished seqNo zipSeq (Right (Left err))))
                                Right () -> do
                                    eFinish <- env.fileTransfer.finishZipExport handle
                                    pure $ BackupZipAct $ ZipExportFinished seqNo zipSeq $ Right $ case eFinish of
                                        Left err -> Left err
                                        Right () -> Right totalCnt
            (targetId : rest) -> do
                modify (\ s -> s { backupZip = s.backupZip { zipExportProgress = Just (doneCnt, totalCnt) } })
                let uidMay :: Maybe UserId
                    uidMay = currentUserId st

                    mPending :: Maybe PendingSyncSave
                    mPending = uidMay >>= \ uid -> findOwnedPendingSave uid targetId st.pendingSaves
                case (uidMay, Map.lookup targetId st.cachedDocuments) of
                    (Just uid, Just cd) | cd.ownerId == uid && not (isTrashed cd.document) ->
                        let effectiveDoc :: Document
                            effectiveDoc = maybe cd.document (`overlayPendingSaveOnDocument` cd.document) mPending

                            (entrySpec, nextUsed) = prepareZipEntry usedPaths effectiveDoc
                        in  io (BackupZipAct . OfflineZipExportDocAppended seqNo zipSeq handle (doneCnt + 1) totalCnt nextUsed rest localOnlyPending <$> env.fileTransfer.appendZipExportEntry handle entrySpec)
                    (Just uid, _) ->
                        io (BackupZipAct . OfflineZipExportDocLoaded seqNo zipSeq handle doneCnt totalCnt usedPaths targetId rest localOnlyPending <$> env.offlineStore.getCachedDocument uid targetId)
                    (Nothing, _) ->
                        io_ (env.fileTransfer.abortZipExport handle)

appendPendingZipDocs :: ClientEnv -> Int -> Set Text -> [PendingSyncSave] -> IO (Either Text ())
appendPendingZipDocs _ _ _ [] = pure (Right ())
appendPendingZipDocs env h used (ps : pss) = do
    let (entrySpec, nextUsed) = prepareZipEntry used (pendingSaveToDocument ps)
    eRes <- env.fileTransfer.appendZipExportEntry h entrySpec
    case eRes of
        Left err -> pure (Left err)
        Right () -> appendPendingZipDocs env h nextUsed pss

abortExistingZipImportHandle :: ClientEnv -> Maybe ParsedZipArchive -> Maybe Int -> Effect () () ClientState ClientAction
abortExistingZipImportHandle env mPrevZip mKeepHandle =
    case mPrevZip of
        Just prevZip
            | Just prevZip.zipHandle /= mKeepHandle ->
                io_ (env.fileTransfer.abortZipImport prevZip.zipHandle)
        _ -> pure ()

applyPickedBackupFile :: ClientEnv -> Int -> ImportedFile -> Effect () () ClientState ClientAction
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
                    , restoreExistingSeq = s.backupZip.restoreExistingSeq + 1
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

refreshBackupRestoreExistingSummaries :: ClientEnv -> Int -> Effect () () ClientState ClientAction
refreshBackupRestoreExistingSummaries env seqNo = do
    st <- get
    let nextExistingSeq :: Int
        nextExistingSeq = st.backupZip.restoreExistingSeq + 1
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

reconcileCancelledRestoreReport :: Int -> Int -> Maybe BackupRestoreReport -> Maybe BackupRestoreReport
reconcileCancelledRestoreReport curRestoreSeq itemRestoreSeq mReport
    | curRestoreSeq == itemRestoreSeq + 1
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

stepBackupRestore ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [BackupDocumentEntry]
    -> Effect () () ClientState ClientAction
stepBackupRestore env seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr entries = do
    st <- get
    when (st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq) $
        case entries of
            [] ->
                finishBackupRestore env BackupRestoreReport
                    { createdCount   = createdCnt
                    , skippedCount   = skippedCnt
                    , failedCount    = failedCnt
                    , remainingCount = 0
                    , stoppedByQuota = False
                    , wasCancelled   = False
                    , stoppedOffline = False
                    , firstError     = mFirstErr
                    }
            (entry : rest)
                | isSwrPending st -> pure ()
                | otherwise       -> case st.authState of
                    AuthAuthenticated session | st.networkStatus == NetworkOnline ->
                        let req :: CreateDocumentRequest
                            req = backupEntryToCreateRequest entry
                        in  withAuthedApi env (\ api -> BackupZipAct . BackupRestoreItemCompleted seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest <$> createDocument api session.csrfToken req)
                    _ -> case currentUserId st of
                        Nothing -> pure ()
                        Just uid -> do
                            let nextSeq :: Int
                                nextSeq = st.localDocSeq + 1
                            modify (\ s -> s { localDocSeq = nextSeq })
                            io $ do
                                now <- env.getCurrentUtcTime
                                case mkLocalDocumentId now nextSeq of
                                    Left _ ->
                                        pure (BackupZipAct (BackupRestoreOfflineItemSaved seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest (Left env.messages.errImportFailedPrefix)))
                                    Right localId -> do
                                        let localDoc :: Document
                                            localDoc = Document
                                                { summary = DocumentSummary
                                                    { id        = localId
                                                    , title     = entry.title
                                                    , format    = entry.format
                                                    , folder    = entry.folder
                                                    , tags      = entry.tags
                                                    , lifecycle = DocActive entry.isPinned
                                                    , revision  = initialRevisionNumber
                                                    , createdAt = now
                                                    , updatedAt = now
                                                    }
                                                , body = entry.body
                                                }

                                            pendingItem :: PendingSyncSave
                                            pendingItem = PendingSyncSave
                                                { docId         = localId
                                                , ownerId       = uid
                                                , title         = entry.title
                                                , body          = entry.body
                                                , format        = entry.format
                                                , folder        = entry.folder
                                                , tags          = entry.tags
                                                , isPinned      = Just entry.isPinned
                                                , baseRevision  = initialRevisionNumber
                                                , baseUpdatedAt = Just now
                                                , baseMetadata  = Just (BaseMetadataSnapshot entry.folder entry.tags (Just entry.isPinned))
                                                , isLocalCreate = True
                                                , queuedAt      = now
                                                , revisionNote  = Nothing
                                                , snapshotLabel = Nothing
                                                }

                                            cachedRec :: CachedDocument
                                            cachedRec = CachedDocument
                                                { ownerId  = uid
                                                , document = localDoc
                                                , cachedAt = now
                                                }
                                        eCache <- env.offlineStore.putCachedDocument cachedRec
                                        eRes <- case eCache of
                                            Left err -> pure (Left err)
                                            Right () -> do
                                                ePend <- env.offlineStore.putPendingSave pendingItem
                                                case ePend of
                                                    Left err -> do
                                                        -- pending_saves 書込失敗時は直前の cached_docs 仮文書をロールバックして孤立文書を防ぐ
                                                        _ <- env.offlineStore.deleteCachedDocument uid localId
                                                        pure (Left err)
                                                    Right () -> pure (Right (localDoc, pendingItem, cachedRec))
                                        pure (BackupZipAct (BackupRestoreOfflineItemSaved seqNo rSeq totalCnt createdCnt skippedCnt failedCnt mFirstErr rest eRes))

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

stepZipRestore ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe Text
    -> [ZipImportCandidate]
    -> Effect () () ClientState ClientAction
stepZipRestore env seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr candidates = do
    st <- get
    when (st.backupZip.isRestoring && st.backupZip.restoreSeq == rSeq) $
        case candidates of
            [] ->
                finishBackupRestore env BackupRestoreReport
                    { createdCount   = createdCnt
                    , skippedCount   = skippedCnt
                    , failedCount    = failedCnt
                    , remainingCount = 0
                    , stoppedByQuota = False
                    , wasCancelled   = False
                    , stoppedOffline = False
                    , firstError     = mFirstErr
                    }
            (cand : rest) ->
                io (BackupZipAct . ZipRestoreEntryRead seqNo rSeq zipHandle totalCnt createdCnt skippedCnt failedCnt mFirstErr cand rest <$> env.fileTransfer.readZipImportEntry zipHandle cand.zipCandIndex)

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
    -> Int
    -> Bool
    -> Maybe FolderPath
    -> TagSet
    -> Int
    -> [Text]
    -> [Text]
    -> Effect () () ClientState ClientAction
startSequentialMultiImport env seqNo fromTrash targetFolder targetTags handle fileNames unsupNames = do
    st <- get
    let totalFiles :: Int
        totalFiles = length fileNames

        unsupErrs :: [Text]
        unsupErrs = map (\ fn -> prefixFileNameForError fn env.messages.backupZipUi.errDropUnsupportedFile) unsupNames

        nextImportSeq :: Int
        nextImportSeq = st.multiImport.multiImportSeq + 1
    if totalFiles == 0
        then do
            io_ (env.fileTransfer.abortImportSession handle)
            modify $ \ s -> s
                { pendingImportDiscardDocId = Nothing
                , lastError                 = summarizeImportErrors unsupErrs
                }
        else do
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
                }
            stepSequentialMultiImport env seqNo nextImportSeq handle 0 totalFiles targetFolder targetTags st.importParseFrontmatter

stepSequentialMultiImport ::
       ClientEnv
    -> Int
    -> Int
    -> Int
    -> Int
    -> Int
    -> Maybe FolderPath
    -> TagSet
    -> Bool
    -> Effect () () ClientState ClientAction
stepSequentialMultiImport env seqNo importSeq handle nextIdx totalFiles targetFolder targetTags parseFm = do
    st <- get
    when (st.authSessionSeq == seqNo && st.isImportingDocument && st.multiImport.multiImportSeq == importSeq) $
        if nextIdx >= totalFiles
            then do
                io_ (env.fileTransfer.abortImportSession handle)
                finalizeSequentialMultiImport env False False False
            else io (MultiImportFileRead seqNo importSeq handle nextIdx totalFiles targetFolder targetTags parseFm <$> env.fileTransfer.readImportSessionFile handle nextIdx)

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
    BulkExportPageLoaded a1 a2 a3 a4 ->
        handleBulkExportPageLoaded env a1 a2 a3 a4
    BulkExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 ->
        handleBulkExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportBatchLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleBulkExportBatchLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9
    BulkExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 ->
        handleBulkExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportStreamStarted a1 a2 a3 a4 a5 ->
        handleBulkExportStreamStarted env a1 a2 a3 a4 a5
    OfflineBulkExportLoaded a1 a2 a3 ->
        handleOfflineBulkExportLoaded env a1 a2 a3
    OfflineBulkExportStreamStarted a1 a2 a3 a4 a5 ->
        handleOfflineBulkExportStreamStarted env a1 a2 a3 a4 a5
    OfflineBulkExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleOfflineBulkExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9
    OfflineBulkExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 ->
        handleOfflineBulkExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8
    BulkExportFinished a1 a2 ->
        handleBulkExportFinished env a1 a2
    ToggleBackupIncludeTrashed ->
        handleToggleBackupIncludeTrashed
    ToggleBackupIncludeRevisions ->
        handleToggleBackupIncludeRevisions
    BulkExportDocRevisionsLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        handleBulkExportDocRevisionsLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    BulkExportDocRevisionDetailLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 ->
        handleBulkExportDocRevisionDetailLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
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
    ZipExportPageLoaded a1 a2 a3 a4 a5 ->
        handleZipExportPageLoaded env a1 a2 a3 a4 a5
    ZipExportStreamStarted a1 a2 a3 a4 a5 a6 ->
        handleZipExportStreamStarted env a1 a2 a3 a4 a5 a6
    ZipExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleZipExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9
    ZipExportBatchLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        handleZipExportBatchLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    ZipExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleZipExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8 a9
    OfflineZipExportLoaded a1 a2 a3 a4 a5 ->
        handleOfflineZipExportLoaded env a1 a2 a3 a4 a5
    OfflineZipExportStreamStarted a1 a2 a3 a4 a5 a6 ->
        handleOfflineZipExportStreamStarted env a1 a2 a3 a4 a5 a6
    OfflineZipExportDocLoaded a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        handleOfflineZipExportDocLoaded env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    OfflineZipExportDocAppended a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleOfflineZipExportDocAppended env a1 a2 a3 a4 a5 a6 a7 a8 a9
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
    BackupRestoreItemCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleBackupRestoreItemCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9
    BackupRestoreOfflineItemSaved a1 a2 a3 a4 a5 a6 a7 a8 a9 ->
        handleBackupRestoreOfflineItemSaved env a1 a2 a3 a4 a5 a6 a7 a8 a9
    ZipRestoreEntryRead a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 ->
        handleZipRestoreEntryRead env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11
    ZipRestoreItemCompleted a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        handleZipRestoreItemCompleted env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    ZipRestoreOfflineItemSaved a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 ->
        handleZipRestoreOfflineItemSaved env a1 a2 a3 a4 a5 a6 a7 a8 a9 a10
    ToggleImportParseFrontmatter ->
        handleToggleImportParseFrontmatter
