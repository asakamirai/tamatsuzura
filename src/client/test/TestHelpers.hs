{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | クライアントテストスイート共通のモック環境・サンプルデータ・MVU 実行ヘルパ。
module TestHelpers
    ( recordingTransport
    , encodeStrict
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , withDocUpdatedAt
    , withDocRevision
    , expectPureTagSet
    , withDraftTitle
    , withDraftBody
    , withDraftFormat
    , withDraftFolder
    , withDraftTags
    , withFilterStatus
    , lruCacheEmpty
    , lruCacheSingleton
    , lruCacheFromList
    , mkTagsFilter
    , ActiveSaveOp(..)
    , mkActiveSaveOp
    , ActiveMenu(..)
    , isMenuOpen
    , openDocRowMenuMaybe
    , isStatsPopoverOpen
    , ConfirmDialog(..)
    , pendingNavigationMaybe
    , confirmSoftDeleteMaybe
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , isConfirmEmptyTrashOpen
    , isConfirmBulkPermanentDeleteOpen
    , ActiveModal(..)
    , settingsModalTabMaybe
    , conflictMergeMaybe
    , extParamPromptMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , isMacroManagerModalOpen
    , isCommandPaletteOpen
    , isExportModalOpen
    , isTemplateModalOpen
    , isShareModalOpen
    , isDraftCenterOpen
    , ActiveEditor(..)
    , mkActiveEditor
    , mkCleanActiveEditor
    , selectedDocumentMaybe
    , selectedDocId
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , isActiveBodyDirty
    , isActiveMetaDirty
    , hasPendingBody
    , canEditorUndo
    , canEditorRedo
    , mapActiveEditor
    , setActiveDraft
    , withEditorDoc
    , withEditorDocAndDraft
    , LruCache(..)
    , emptyLruCache
    , lruLookup
    , lruMember
    , lruResize
    , lruSize
    , maxInMemoryCachedDocs
    , maxMobileInMemoryCachedDocs
    , lruNull
    , lruKeys
    , lruInsert
    , lruInsertWithTieBreaker
    , lruTouch
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , mkTagFilterFromList
    , mkTestSearchPanel
    , withEnvDiagnostics
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    , mkUnauthenticatedState
    , mkOfflineStateFor
    , PriorSessionAuth(..)
    , WorkspaceAuthMode(..)
    , DeviceState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsEditorState(..)
    , WsDraftState(..)
    , WsCacheState(..)
    , WsSyncState(..)
    , WsCursorState(..)
    , WsUiState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsAccountState(..)
    , WorkspaceState(..)
    , SessionState(..)
    , SessionResetCounters(..)
    , initialSessionResetCounters
    , freshWorkspaceState
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSwrDocId
    , authModeSession
    , authModeUserProfile
    , authModeUserId
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    , withWorkspaceOr
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceWithDevice
    , modifyWorkspaceMode
    , publicShareViewMaybe
    , authFormMaybe
    , isBootingSession
    , isUnauthenticatedSession
    , isPublicShareSession
    , isWorkspaceSession
    , expectWorkspace
    , withWs
    , withDev
    , wsField
    , setDisplayDevice
    , setRegistrationEnabled
    , setWsCustomShortcuts
    , setWsListRequestSeq
    , setSearchPanelOpen
    , setRevisionHistoryOpen
    , setWorkspaceTemplates
    , renderMarkdownView
    , mkOfflineTestFilter
    ) where

import qualified Data.Aeson                           as Aeson
import           Data.ByteString                      (ByteString)
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef
    ( IORef
    , modifyIORef'
    , newIORef
    , readIORef
    , writeIORef
    )
import qualified Data.Map.Strict                      as Map
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import           Data.Time.Calendar                   (fromGregorian)
import           Data.Time.Clock                      (UTCTime(..), secondsToDiffTime)
import           Miso                                 (View)
import           Miso.DSL                             (jsNull)
import           Miso.Effect                          (Schedule(..), mkComponentInfo, runEffect)
import           TamaTsuzura.Client.Api
    ( ApiClient(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , HttpTransport(..)
    , defaultApiBaseUrl
    , defaultAppBasePath
    )
import           TamaTsuzura.Client.App
    ( ActiveEditor(..)
    , ActiveMenu(..)
    , ActiveModal(..)
    , ActiveSaveOp(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , canEditorRedo
    , canEditorUndo
    , hasPendingBody
    , isActiveBodyDirty
    , isActiveMetaDirty
    , mapActiveEditor
    , mkActiveEditor
    , mkCleanActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , setActiveDraft
    , BulkStreamTag
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConfirmDialog(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , EditorDraft(..)
    , FilterState(..)
    , JsHandle(..)
    , LruCache(..)
    , PriorSessionAuth(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , setSearchPanelOpen
    , SessionResetCounters(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsEditorState(..)
    , WsDraftState(..)
    , WsCacheState(..)
    , WsSyncState(..)
    , WsCursorState(..)
    , WsUiState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsAccountState(..)
    , WorkspaceState(..)
    , authFormMaybe
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSession
    , authModeSwrDocId
    , authModeUserId
    , authModeUserProfile
    , confirmPermanentDeleteMaybe
    , confirmRestoreRevMaybe
    , confirmSoftDeleteMaybe
    , emptyAuthFormState
    , emptyLruCache
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , freshWorkspaceState
    , initialSessionResetCounters
    , isBootingSession
    , isConfirmBulkPermanentDeleteOpen
    , isConfirmEmptyTrashOpen
    , isMenuOpen
    , isPublicShareSession
    , isStatsPopoverOpen
    , isUnauthenticatedSession
    , isWorkspaceSession
    , conflictMergeMaybe
    , extParamPromptMaybe
    , isBackupModalOpen
    , isCommandPaletteOpen
    , isDiffModalOpen
    , isDraftCenterOpen
    , isExportModalOpen
    , isMacroManagerModalOpen
    , isShareModalOpen
    , isTemplateModalOpen
    , modifyDevice
    , modifyWorkspace
    , modifyWorkspaceMode
    , modifyWorkspaceWithDevice
    , publicShareViewMaybe
    , settingsModalTabMaybe
    , lruFromMap
    , lruInsert
    , lruInsertWithTieBreaker
    , lruKeys
    , lruLookup
    , lruMember
    , lruNull
    , lruResize
    , lruSize
    , lruTouch
    , mkActiveSaveOp
    , mkJsHandle
    , mkSessionSeq
    , mkTagFilterFromList
    , openDocRowMenuMaybe
    , pendingNavigationMaybe
    , DocsListTag
    , ReqSeq
    , noopNoticeTimerClient
    , noopSystemDiagnosticsClient
    , SystemDiagnosticsClient(..)
    , initialClientState
    , updateClient
    , withWorkspaceOr
    , workspaceMaybe
    , workspaceModeMaybe
    , workspaceWithMode
    )
import           TamaTsuzura.Client.DraftStorage      (DraftStorage(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge      (EditorCommand(..))
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.FileTransfer
    ( BackupOrZipPickResult(..)
    , ExportSpec(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ZipEntryReadResult(..)
    , buildBulkExportFileName
    , encodeBulkExportDocJson
    , encodeBulkExportDocWithRevisionsJson
    , encodeBulkExportFooter
    , encodeBulkExportHeader
    , encodeBulkExportHeaderWithOptions
    )
import           TamaTsuzura.Client.I18n              (jaMessages)
import           TamaTsuzura.Client.Shortcuts         (CustomShortcutMap)
import           TamaTsuzura.Client.Markdown
    ( defaultMarkdownPreviewOptions
    , parseMarkdownLocated
    , renderLocatedMarkdownBlocksWithFullOptions
    )
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument
    , DeviceLayoutPrefs
    , DisplaySettings(..)
    , OfflineDocumentFilter(..)
    , maxInMemoryCachedDocs
    , maxMobileInMemoryCachedDocs
    , noopOfflineStore
    )
import           TamaTsuzura.Client.Routing           (noopBrowserRouter)
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder
    , DocumentStatusFilter(..)
    , FolderFilter
    , TagFilter(..)
    , defaultTagFilterMode
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , CsrfToken
    , UserId
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , RevisionNumber
    , Tag
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkTagSet
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Template          (DocumentTemplate)
import           Test.Hspec                           (expectationFailure)

-- | 受信した 'HttpRequest' を記録し固定結果を返すテスト用 'HttpTransport'。
recordingTransport ::
       IORef (Maybe HttpRequest)
    -> Either Text HttpResponse
    -> HttpTransport
recordingTransport ref fixedResult = HttpTransport $ \ req -> do
    writeIORef ref (Just req)
    pure fixedResult

-- | JSON 値を正格な 'ByteString' へエンコードする。
encodeStrict :: Aeson.ToJSON a => a -> ByteString
encodeStrict = LazyBS.toStrict . Aeson.encode

-- | テスト用の基準 UTC 時刻。
sampleUtcTime :: UTCTime
sampleUtcTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime (9 * 3600 + 30 * 60))

-- | テスト用の後続 UTC 時刻。
sampleLaterUtcTime :: UTCTime
sampleLaterUtcTime = UTCTime (fromGregorian 2026 11 20) (secondsToDiffTime (9 * 3600 + 35 * 60))

-- | テスト用の標準 Markdown 'Document' を生成する。
mkSampleDocument :: Text -> Text -> IO Document
mkSampleDocument rawId rawTitle = do
    docId    <- expectRight (mkDocumentId rawId)
    docTitle <- expectRight (mkDocumentTitle rawTitle)
    pure Document
        { summary = DocumentSummary
            { id        = docId
            , title     = docTitle
            , format    = FormatMarkdown
            , folder    = Nothing
            , tags      = emptyTagSet
            , lifecycle = DocActive False
            , revision  = initialRevisionNumber
            , createdAt = sampleUtcTime
            , updatedAt = sampleUtcTime
            }
        , body = DocumentBody "# 見出し\n本文"
        }

-- | 'Right' 値を取り出し、'Left' の場合はテストを失敗させる。
expectRight :: Show e => Either e a -> IO a
expectRight (Right val) = pure val
expectRight (Left err)  = do
    expectationFailure ("Expected Right, got Left: " <> show err)
    fail ("Expected Right, got Left: " <> show err)

-- | 'Either' が 'Left' かどうかを判定する。
isLeftEither :: Either a b -> Bool
isLeftEither (Left _)  = True
isLeftEither (Right _) = False

-- | 'Document' の本文のみを差し替えたコピーを返す。
withDocBody :: DocumentBody -> Document -> Document
withDocBody nextBody doc = Document
    { summary = doc.summary
    , body    = nextBody
    }

-- | 'Document' の論理削除日時のみを差し替えたコピーを返す。
withDocDeletedAt :: Maybe UTCTime -> Document -> Document
withDocDeletedAt mDel =
    withDocumentSummary $ \ sm -> sm
        { lifecycle = case mDel of
            Just ts -> DocTrashed ts
            Nothing -> DocActive False
        }

-- | 'Document' の更新日時のみを差し替えたコピーを返す。
withDocUpdatedAt :: UTCTime -> Document -> Document
withDocUpdatedAt ts = withDocumentSummary (\ sm -> sm { updatedAt = ts })

-- | 'Document' のリビジョン番号のみを差し替えたコピーを返す。
withDocRevision :: RevisionNumber -> Document -> Document
withDocRevision rev = withDocumentSummary (\ sm -> sm { revision = rev })

-- | 単一 'Tag' から 'TagSet' を純粋に構築する（テスト補助用）。
expectPureTagSet :: Tag -> TagSet
expectPureTagSet t = case mkTagSet [t] of
    Right ts -> ts
    Left _   -> emptyTagSet

-- | 'EditorDraft' のタイトル入力値を差し替える。
withDraftTitle :: Text -> EditorDraft -> EditorDraft
withDraftTitle nextTitle d = EditorDraft
    { titleInput  = nextTitle
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 'EditorDraft' の本文を差し替える。
withDraftBody :: DocumentBody -> EditorDraft -> EditorDraft
withDraftBody nextBody d = EditorDraft
    { titleInput  = d.titleInput
    , body        = nextBody
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 'EditorDraft' のフォーマットを差し替える。
withDraftFormat :: DocumentFormat -> EditorDraft -> EditorDraft
withDraftFormat nextFmt d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = nextFmt
    , folderInput = d.folderInput
    , tagsInput   = d.tagsInput
    }

-- | 'EditorDraft' のフォルダ入力値を差し替える。
withDraftFolder :: Text -> EditorDraft -> EditorDraft
withDraftFolder nextFolder d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = nextFolder
    , tagsInput   = d.tagsInput
    }

-- | 'EditorDraft' のタグ入力値を差し替える。
withDraftTags :: Text -> EditorDraft -> EditorDraft
withDraftTags nextTags d = EditorDraft
    { titleInput  = d.titleInput
    , body        = d.body
    , format      = d.format
    , folderInput = d.folderInput
    , tagsInput   = nextTags
    }

-- | 'FilterState' の文書ステータスフィルタを差し替える。
withFilterStatus :: DocumentStatusFilter -> FilterState -> FilterState
withFilterStatus nextStatus flt = FilterState
    { status            = nextStatus
    , searchInput       = flt.searchInput
    , tagSelection      = flt.tagSelection
    , selectedFormat    = flt.selectedFormat
    , onlyPinned        = flt.onlyPinned
    , folderSelection   = flt.folderSelection
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = flt.sortOrder
    }

-- | 既定上限の空キャッシュを構築する。
lruCacheEmpty :: LruCache DocumentId CachedDocument
lruCacheEmpty = emptyLruCache maxInMemoryCachedDocs

-- | 1 件のみ格納した既定上限キャッシュを構築する。
lruCacheSingleton :: DocumentId -> CachedDocument -> LruCache DocumentId CachedDocument
lruCacheSingleton docId cd = lruFromMap maxInMemoryCachedDocs (Map.singleton docId cd)

-- | 複数エントリから既定上限キャッシュを構築する。
lruCacheFromList :: [(DocumentId, CachedDocument)] -> LruCache DocumentId CachedDocument
lruCacheFromList pairs = lruFromMap maxInMemoryCachedDocs (Map.fromList pairs)

-- | タグ一覧から既定モード (AND) の 'TagFilter' を構築する。
mkTagsFilter :: [Tag] -> TagFilter
mkTagsFilter ts = mkTagFilterFromList ts defaultTagFilterMode

-- | テスト用の展開済み 'SearchPanelState' を構築する。
mkTestSearchPanel :: Text -> Int -> Int -> Maybe Text -> SearchPanelState
mkTestSearchPanel q cnt act err = SearchPanelState
    { isOpen        = True
    , showReplace   = False
    , query         = q
    , replacement   = ""
    , caseSensitive = False
    , wholeWord     = False
    , useRegex      = False
    , matchCount    = cnt
    , activeMatch   = act
    , matchCapped   = False
    , regexError    = err
    }

-- | 'ClientEnv' の診断クライアントを差し替える。
withEnvDiagnostics :: SystemDiagnosticsClient -> ClientEnv -> ClientEnv
withEnvDiagnostics nextDiag env = env { diagnostics = nextDiag }

-- | HTTP ハンドラのみを注入した標準テスト用 'ClientEnv' を構築する。
mkMockClientEnv ::
       (HttpRequest -> IO (Either Text HttpResponse))
    -> IO (ClientEnv, IORef [HttpRequest], IORef [EditorCommand])
mkMockClientEnv handler = do
    (env, reqRef, cmdRef, _, _, _) <- mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)
    pure (env, reqRef, cmdRef)

-- | ドラフト・ファイル転送・一括エクスポートの記録器を備えたテスト用 'ClientEnv' を構築する。
mkFullMockClientEnv ::
       (HttpRequest -> IO (Either Text HttpResponse))
    -> IO (Either Text [StoredDraft])
    -> IO FilePickResult
    -> IO
        ( ClientEnv
        , IORef [HttpRequest]
        , IORef [EditorCommand]
        , IORef [StoredDraft]
        , IORef [DocumentId]
        , IORef [ExportSpec]
        )
mkFullMockClientEnv handler listDraftsIo pickFileIo = do
    reqRef <- newIORef []
    cmdRef <- newIORef []
    savedDraftsRef <- newIORef []
    deletedIdsRef <- newIORef []
    exportsRef <- newIORef []
    bulkStreamRef <- newIORef (1 :: Int, Map.empty :: Map.Map (JsHandle BulkStreamTag) (Text, [Text], Int))
    let transport :: HttpTransport
        transport = HttpTransport $ \ req -> do
            modifyIORef' reqRef (\ xs -> xs <> [req])
            handler req

        client :: ApiClient
        client = ApiClient
            { baseUrl        = defaultApiBaseUrl
            , transport      = transport
            , expectedUserId = Nothing
            , etagCache      = Nothing
            }

        storage :: DraftStorage
        storage = DraftStorage
            { scheduleSaveDraft     = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , scheduleSaveDraftMeta = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , saveDraftImmediately  = \ sd -> modifyIORef' savedDraftsRef (\ xs -> xs <> [sd])
            , setActiveDraftContext = \ _ -> pure ()
            , deleteStoredDraft     = \ _ did -> modifyIORef' deletedIdsRef (\ xs -> xs <> [did])
            , listStoredDrafts      = const listDraftsIo
            }

        transfer :: FileTransferClient
        transfer = FileTransferClient
            { exportFile = \ exportSpec -> do
                modifyIORef' exportsRef (\ xs -> xs <> [exportSpec])
                pure (Right ())
            , pickImportFile = pickFileIo
            , readImportSessionFile = \ _ _ -> pure (FilePickError (ImportReadFailed "mock session unavailable"))
            , abortImportSession = \ _ -> pure ()
            , pickBackupOrZipFile = pure BackupPickCancelled
            , readZipImportEntry = \ _ _ -> pure (ZipEntryReadError "unavailable" "mock zip unavailable")
            , abortZipImport = \ _ -> pure ()
            , pickPrefsJsonFile = pure FilePickCancelled
            , beginBulkExport = \ exportedAt -> do
                (nextH, active) <- readIORef bulkStreamRef
                let h :: JsHandle BulkStreamTag
                    h = mkJsHandle nextH
                    fName :: Text
                    fName = buildBulkExportFileName exportedAt
                    hdr :: Text
                    hdr = encodeBulkExportHeader exportedAt
                writeIORef bulkStreamRef (nextH + 1, Map.insert h (fName, [hdr], 0) active)
                pure (Right h)
            , beginBulkExportWithOptions = \ exportedAt incTrashed incRevs -> do
                (nextH, active) <- readIORef bulkStreamRef
                let h :: JsHandle BulkStreamTag
                    h = mkJsHandle nextH
                    fName :: Text
                    fName = buildBulkExportFileName exportedAt
                    hdr :: Text
                    hdr = encodeBulkExportHeaderWithOptions exportedAt incTrashed incRevs
                writeIORef bulkStreamRef (nextH + 1, Map.insert h (fName, [hdr], 0) active)
                pure (Right h)
            , appendBulkExportDoc = \ h doc -> do
                (nextH, active) <- readIORef bulkStreamRef
                case Map.lookup h active of
                    Nothing -> pure (Left "Bulk export session not found")
                    Just (fName, chunks, cnt) -> do
                        let sep :: [Text]
                            sep = ["," | cnt > 0]
                            nextChunks :: [Text]
                            nextChunks = chunks <> sep <> [encodeBulkExportDocJson doc]
                        writeIORef bulkStreamRef (nextH, Map.insert h (fName, nextChunks, cnt + 1) active)
                        pure (Right ())
            , appendBulkExportDocWithRevisions = \ h doc mRevs -> do
                (nextH, active) <- readIORef bulkStreamRef
                case Map.lookup h active of
                    Nothing -> pure (Left "Bulk export session not found")
                    Just (fName, chunks, cnt) -> do
                        let sep :: [Text]
                            sep = ["," | cnt > 0]
                            nextChunks :: [Text]
                            nextChunks = chunks <> sep <> [encodeBulkExportDocWithRevisionsJson doc mRevs]
                        writeIORef bulkStreamRef (nextH, Map.insert h (fName, nextChunks, cnt + 1) active)
                        pure (Right ())
            , finishBulkExport = \ h docCnt -> do
                (nextH, active) <- readIORef bulkStreamRef
                case Map.lookup h active of
                    Nothing -> pure (Left "Bulk export session not found")
                    Just (fName, chunks, _) -> do
                        writeIORef bulkStreamRef (nextH, Map.delete h active)
                        let fullJson :: Text
                            fullJson = Txt.concat (chunks <> [encodeBulkExportFooter docCnt])
                        modifyIORef' exportsRef (\ xs -> xs <> [ExportSpec fName "application/json;charset=utf-8" fullJson])
                        pure (Right ())
            , abortBulkExport = \ h -> do
                (nextH, active) <- readIORef bulkStreamRef
                writeIORef bulkStreamRef (nextH, Map.delete h active)
            , beginZipExport = \ _ -> pure (Right (mkJsHandle 1))
            , appendZipExportEntry = \ _ _ -> pure (Right ())
            , finishZipExport = \ _ -> pure (Right ())
            , abortZipExport = \ _ -> pure ()
            , copyText = \ _ -> pure (Right ())
            , copyRichHtml = \ _ _ -> pure (Right ())
            }

        env :: ClientEnv
        env = ClientEnv
            { apiClient          = client
            , extensions         = bundledExtensions
            , messages           = jaMessages
            , sendEditorCmd      = \ cmd -> modifyIORef' cmdRef (\ xs -> xs <> [cmd])
            , consumePendingBody = pure Nothing
            , delayMs            = \ _ -> pure ()
            , noticeTimer        = noopNoticeTimerClient
            , diagnostics        = noopSystemDiagnosticsClient
            , draftStorage       = storage
            , offlineStore       = noopOfflineStore
            , fileTransfer       = transfer
            , getCurrentUtcTime  = pure sampleLaterUtcTime
            , router             = noopBrowserRouter defaultAppBasePath
            , setDocumentTitle          = \ _ -> pure ()
            , readLocationOrigin        = pure ""
            , scrollElementIntoViewById = \ _ -> pure ()
            , discardBootPrefetch       = pure ()
            , syncKeyContext            = \ _ -> pure ()
            }
    pure (env, reqRef, cmdRef, savedDraftsRef, deletedIdsRef, exportsRef)

-- | 'updateClient' を 1 ステップ実行し、次状態とスケジュールされた後続アクション一覧を返す。
runUpdateStep ::
       ClientEnv
    -> ClientAction
    -> ClientState
    -> IO (ClientState, [ClientAction])
runUpdateStep env action state = do
    let info = mkComponentInfo 0 0 jsNull () ()
        (nextState, schedules) = runEffect (updateClient env action) info state
    emittedRef <- newIORef []
    let sink :: ClientAction -> IO ()
        sink act = modifyIORef' emittedRef (\ xs -> xs <> [act])
    mapM_ (runSchedule sink) schedules
    emitted <- readIORef emittedRef
    pure (nextState, emitted)
  where
    runSchedule :: (ClientAction -> IO ()) -> Schedule () ClientAction -> IO ()
    runSchedule sink (Schedule _ actionIo) = actionIo sink
    runSchedule _    _                     = pure ()

-- | アクションキューと後続スケジュールを再帰的にすべて消化し最終状態を返す。
runActionQueue ::
       ClientEnv
    -> [ClientAction]
    -> ClientState
    -> IO (ClientState, [ClientAction])
runActionQueue _ [] state = pure (state, [])
runActionQueue env (act : rest) state = do
    (nextState, emitted) <- runUpdateStep env act state
    runActionQueue env (rest <> emitted) nextState

-- | テスト用の 'UserId' を生成する。
mkSampleUserId :: Text -> IO UserId
mkSampleUserId = expectRight . mkUserId

-- | テスト用の固定 'CsrfToken' を生成する。
mkSampleCsrfToken :: IO CsrfToken
mkSampleCsrfToken = expectRight (mkCsrfToken "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")

-- | テスト用の認証セッション応答を生成する。
mkSampleAuthSession :: Text -> Text -> Maybe Text -> IO AuthSessionResponse
mkSampleAuthSession rawUid rawUsername mRawDisplay = do
    uid   <- mkSampleUserId rawUid
    uname <- expectRight (mkUsername rawUsername)
    mDisp <- traverse (expectRight . mkDisplayName) mRawDisplay
    csrf  <- mkSampleCsrfToken
    pure AuthSessionResponse
        { user = UserProfile
            { id          = uid
            , username    = uname
            , displayName = mDisp
            , createdAt   = sampleUtcTime
            }
        , csrfToken        = csrf
        , sessionExpiresAt = Nothing
        }

-- | 既定の認証済みユーザー（alice）で初期化した 'ClientState' を生成する。
mkAuthenticatedState :: IO ClientState
mkAuthenticatedState = do
    session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
    pure (mkAuthenticatedStateFor session)

-- | 指定セッションで認証済みの 'ClientState' を構築する。
mkAuthenticatedStateFor :: AuthSessionResponse -> ClientState
mkAuthenticatedStateFor session =
    let base :: ClientState
        base = initialClientState bundledExtensions
        ws :: WorkspaceState
        ws = freshWorkspaceState base.device.extensionCatalog base.device.resetCounters False False maxInMemoryCachedDocs
    in  ClientState
            { device  = base.device
                { connectionStatus = ConnOnline
                , authSessionSeq   = mkSessionSeq 1
                }
            , session = SessionWorkspace (ModeOnline session) ws
            }

-- | 未認証ログイン画面の 'ClientState' を構築する。
mkUnauthenticatedState :: ClientState
mkUnauthenticatedState =
    let base :: ClientState
        base = initialClientState bundledExtensions
    in  ClientState
            { device  = base.device
            , session = SessionUnauthenticated emptyAuthFormState Nothing False
            }

-- | 指定ユーザーでオフラインキャッシュ起動済みの 'ClientState' を構築する。
mkOfflineStateFor :: UserProfile -> ClientState
mkOfflineStateFor user =
    let base :: ClientState
        base = initialClientState bundledExtensions
        ws :: WorkspaceState
        ws = freshWorkspaceState base.device.extensionCatalog base.device.resetCounters False True maxInMemoryCachedDocs
    in  ClientState
            { device  = base.device
                { authSessionSeq = mkSessionSeq 1
                }
            , session = SessionWorkspace (ModeOffline user) ws
            }

-- | 'SessionWorkspace' から 'WorkspaceState' を取り出し、ワークスペース外ならテストを失敗させる。
expectWorkspace :: ClientState -> IO WorkspaceState
expectWorkspace st = case workspaceMaybe st of
    Just ws -> pure ws
    Nothing -> do
        expectationFailure ("Expected SessionWorkspace, got: " <> show st.session)
        fail ("Expected SessionWorkspace, got: " <> show st.session)

-- | テスト用の 'modifyWorkspace' 短縮別名。
withWs :: (WorkspaceState -> WorkspaceState) -> ClientState -> ClientState
withWs = modifyWorkspace

-- | テスト用の 'modifyDevice' 短縮別名。
withDev :: (DeviceState -> DeviceState) -> ClientState -> ClientState
withDev = modifyDevice

-- | ワークスペース内であれば指定フィールドを取り出すテストヘルパ。
wsField :: (WorkspaceState -> a) -> ClientState -> Maybe a
wsField f = fmap f . workspaceMaybe

-- | 'DisplaySettings' の端末ローカル設定部分のみを安全に差し替える（'ClientState.device' との曖昧性回避）。
setDisplayDevice :: DeviceLayoutPrefs -> DisplaySettings -> DisplaySettings
setDisplayDevice nextDev ds = DisplaySettings
    { synced = ds.synced
    , device = nextDev
    }

-- | 'DeviceState' の新規登録可否フラグを安全に差し替える（'HealthResponse.registrationEnabled' との曖昧性回避）。
setRegistrationEnabled :: Bool -> DeviceState -> DeviceState
setRegistrationEnabled enabled d = d { registrationEnabled = enabled }

-- | 'WsToolsState' のカスタムショートカット設定を安全に差し替える（'UserExtensionPrefs.customShortcuts' との曖昧性回避）。
setWsCustomShortcuts :: CustomShortcutMap -> WsToolsState -> WsToolsState
setWsCustomShortcuts nextMap t = t { customShortcuts = nextMap }

-- | 'WsListState' の文書一覧取得世代番号を安全に差し替える（'RevisionHistoryState.listRequestSeq' との曖昧性回避）。
setWsListRequestSeq :: ReqSeq DocsListTag -> WsListState -> WsListState
setWsListRequestSeq nextSeq l = WsListState
    { filterState                  = l.filterState
    , documentSummaries            = l.documentSummaries
    , totalDocuments               = l.totalDocuments
    , documentsNextCursor          = l.documentsNextCursor
    , listRequestSeq               = nextSeq
    , listSearchDebounceSeq        = l.listSearchDebounceSeq
    , isLoadingDocuments           = l.isLoadingDocuments
    , isLoadingMoreDocuments       = l.isLoadingMoreDocuments
    , isCreatingDocument           = l.isCreatingDocument
    , isImportingDocument          = l.isImportingDocument
    , pendingListReloadAfterCreate = l.pendingListReloadAfterCreate
    , pendingListReloadAfterImport = l.pendingListReloadAfterImport
    }

-- | 指定文書をクリーン状態で選択した 'ClientState' を構築するテストヘルパ。
withEditorDoc :: Document -> ClientState -> ClientState
withEditorDoc doc = modifyWorkspace (\ ws -> ws { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) } })

-- | 指定文書とドラフトを設定した 'ClientState' を構築するテストヘルパ。
withEditorDocAndDraft :: Document -> EditorDraft -> ClientState -> ClientState
withEditorDocAndDraft doc dr =
    let base :: ActiveEditor
        base = mkCleanActiveEditor doc
    in  modifyWorkspace (\ ws -> ws { editor = ws.editor { activeEditor = Just base { draft = dr } } })

-- | 'RevisionHistoryState' の開閉フラグのみを安全に差し替える（'SearchPanelState.isOpen' との曖昧性回避）。
setRevisionHistoryOpen :: Bool -> RevisionHistoryState -> RevisionHistoryState
setRevisionHistoryOpen open rh = RevisionHistoryState
    { isOpen              = open
    , documentId          = rh.documentId
    , listRequestSeq      = rh.listRequestSeq
    , isLoadingList       = rh.isLoadingList
    , isLoadingMore       = rh.isLoadingMore
    , revisions           = rh.revisions
    , totalRevisions      = rh.totalRevisions
    , nextCursor          = rh.nextCursor
    , namedOnly           = rh.namedOnly
    , revSearchInput      = rh.revSearchInput
    , appliedSearchQuery  = rh.appliedSearchQuery
    , selectedRevision    = rh.selectedRevision
    , detailRequestSeq    = rh.detailRequestSeq
    , isLoadingDetail     = rh.isLoadingDetail
    , revisionDetail      = rh.revisionDetail
    , detailContextLines  = rh.detailContextLines
    , activeTab           = rh.activeTab
    , draftDiffContext    = rh.draftDiffContext
    , draftDiffParsed     = rh.draftDiffParsed
    , draftDiffAdded      = rh.draftDiffAdded
    , draftDiffRemoved    = rh.draftDiffRemoved
    , compareFromRev      = rh.compareFromRev
    , compareToRev        = rh.compareToRev
    , compareContextLines = rh.compareContextLines
    , compareRequestSeq   = rh.compareRequestSeq
    , isLoadingCompare    = rh.isLoadingCompare
    , compareResult       = rh.compareResult
    , editingMetaRev      = rh.editingMetaRev
    , editNoteInput       = rh.editNoteInput
    , editLabelInput      = rh.editLabelInput
    , editMetaError       = rh.editMetaError
    , isSavingMeta        = rh.isSavingMeta
    , isForkingRev        = rh.isForkingRev
    , bodyDisplayLimit    = rh.bodyDisplayLimit
    , diffLineLimit       = rh.diffLineLimit
    }

-- | 'WorkspaceState' のテンプレート一覧のみを安全に差し替える（'TemplateListResponse.templates' との曖昧性回避）。
setWorkspaceTemplates :: [DocumentTemplate] -> WorkspaceState -> WorkspaceState
setWorkspaceTemplates nextTpls ws = ws { tools = ws.tools { templates = nextTpls } }

-- | Markdown テキストを既定オプションで Miso 'View' へ描画するテストヘルパ。
renderMarkdownView :: Text -> View context props model action
renderMarkdownView =
    renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions . parseMarkdownLocated

-- | テスト用の 'OfflineDocumentFilter' を簡潔に構築するヘルパ。
mkOfflineTestFilter ::
       DocumentStatusFilter
    -> Text
    -> Maybe Tag
    -> FolderFilter
    -> DocumentSortOrder
    -> OfflineDocumentFilter
mkOfflineTestFilter stFilter query mTag folderFlt sortOrd = OfflineDocumentFilter
    { status       = stFilter
    , rawSearch    = query
    , tagFilter    = maybe TagFilterAll (\ t -> mkTagsFilter [t]) mTag
    , folderFilter = folderFlt
    , formatFilter = Nothing
    , pinnedOnly   = False
    , sortOrder    = sortOrd
    }
