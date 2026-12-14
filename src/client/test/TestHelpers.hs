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
    ( AuthState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , EditorDraft(..)
    , FilterState(..)
    , SearchPanelState(..)
    , noopNoticeTimerClient
    , noopSystemDiagnosticsClient
    , SystemDiagnosticsClient(..)
    , initialClientState
    , updateClient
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
import           TamaTsuzura.Client.OfflineSync       (noopOfflineStore)
import           TamaTsuzura.Client.Routing           (noopBrowserRouter)
import           TamaTsuzura.Common.Api               (DocumentStatusFilter(..))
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
    , RevisionNumber
    , Tag
    , TagSet
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkTagSet
    )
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
        { id        = docId
        , title     = docTitle
        , body      = DocumentBody "# 見出し\n本文"
        , format    = FormatMarkdown
        , folder    = Nothing
        , tags      = emptyTagSet
        , isPinned  = False
        , revision  = initialRevisionNumber
        , createdAt = sampleUtcTime
        , updatedAt = sampleUtcTime
        , deletedAt = Nothing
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
    { id        = doc.id
    , title     = doc.title
    , body      = nextBody
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = doc.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

-- | 'Document' の論理削除日時のみを差し替えたコピーを返す。
withDocDeletedAt :: Maybe UTCTime -> Document -> Document
withDocDeletedAt mDel doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = doc.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = mDel
    }

-- | 'Document' の更新日時のみを差し替えたコピーを返す。
withDocUpdatedAt :: UTCTime -> Document -> Document
withDocUpdatedAt ts doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = doc.isPinned
    , revision  = doc.revision
    , createdAt = doc.createdAt
    , updatedAt = ts
    , deletedAt = doc.deletedAt
    }

-- | 'Document' のリビジョン番号のみを差し替えたコピーを返す。
withDocRevision :: RevisionNumber -> Document -> Document
withDocRevision rev doc = Document
    { id        = doc.id
    , title     = doc.title
    , body      = doc.body
    , format    = doc.format
    , folder    = doc.folder
    , tags      = doc.tags
    , isPinned  = doc.isPinned
    , revision  = rev
    , createdAt = doc.createdAt
    , updatedAt = doc.updatedAt
    , deletedAt = doc.deletedAt
    }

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
    , selectedTags      = flt.selectedTags
    , tagFilterMode     = flt.tagFilterMode
    , untaggedOnly      = flt.untaggedOnly
    , selectedFormat    = flt.selectedFormat
    , onlyPinned        = flt.onlyPinned
    , folderSelection   = flt.folderSelection
    , includeSubfolders = flt.includeSubfolders
    , sortOrder         = flt.sortOrder
    }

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
withEnvDiagnostics nextDiag env = ClientEnv
    { apiClient          = env.apiClient
    , extensions         = env.extensions
    , messages           = env.messages
    , sendEditorCmd      = env.sendEditorCmd
    , consumePendingBody = env.consumePendingBody
    , delayMs            = env.delayMs
    , noticeTimer        = env.noticeTimer
    , diagnostics        = nextDiag
    , draftStorage       = env.draftStorage
    , offlineStore       = env.offlineStore
    , fileTransfer       = env.fileTransfer
    , getCurrentUtcTime  = env.getCurrentUtcTime
    , router             = env.router
    , setDocumentTitle   = env.setDocumentTitle
    }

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
    bulkStreamRef <- newIORef (1 :: Int, Map.empty :: Map.Map Int (Text, [Text], Int))
    let transport :: HttpTransport
        transport = HttpTransport $ \ req -> do
            modifyIORef' reqRef (\ xs -> xs <> [req])
            handler req

        client :: ApiClient
        client = ApiClient
            { baseUrl        = defaultApiBaseUrl
            , transport      = transport
            , expectedUserId = Nothing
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
                let fName :: Text
                    fName = buildBulkExportFileName exportedAt
                    hdr :: Text
                    hdr = encodeBulkExportHeader exportedAt
                writeIORef bulkStreamRef (nextH + 1, Map.insert nextH (fName, [hdr], 0) active)
                pure (Right nextH)
            , beginBulkExportWithOptions = \ exportedAt incTrashed incRevs -> do
                (nextH, active) <- readIORef bulkStreamRef
                let fName :: Text
                    fName = buildBulkExportFileName exportedAt
                    hdr :: Text
                    hdr = encodeBulkExportHeaderWithOptions exportedAt incTrashed incRevs
                writeIORef bulkStreamRef (nextH + 1, Map.insert nextH (fName, [hdr], 0) active)
                pure (Right nextH)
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
            , beginZipExport = \ _ -> pure (Right 1)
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
            , setDocumentTitle   = \ _ -> pure ()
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
    (initialClientState bundledExtensions)
        { connectionStatus = ConnOnline
        , authState        = AuthAuthenticated session
        , authSessionSeq   = 1
        }
