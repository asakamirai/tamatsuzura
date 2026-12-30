{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | リビジョン履歴・2 版比較・保存前差分確認・3-way 競合マージテスト。
module RevisionsDiffSpec
    ( spec
    ) where

import           Control.Monad                        (when)
import qualified Data.Aeson                           as Aeson
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isJust)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( ApiBaseUrl
    , ApiClient(..)
    , ApiClientError(..)
    , HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , HttpTransport(..)
    , buildCompareRevisionsRequest
    , buildCompareRevisionsRequestWithContext
    , buildGetRevisionRequest
    , buildListRevisionsRequest
    , buildListRevisionsRequestWithFilter
    , buildGetRevisionRequestWithContext
    , buildPruneDocumentRevisionsRequest
    , buildUpdateRevisionMetadataRequest
    , buildRestoreRevisionRequest
    , buildRevisionListQueryString
    , compareDocumentRevisions
    , csrfHeaderName
    , defaultApiBaseUrl
    , getDocumentRevision
    , listDocumentRevisions
    , mkApiBaseUrl
    , mkHttpResponse
    , restoreDocumentRevision
    )
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AsyncData(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , EditorDraft(..)
    , FilterState(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , PruneRevisionsModalState(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsSource(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , WorkspaceAuthMode(..)
    , WsAccountState(..)
    , applyDocumentLoaded
    , applyDocumentSoftDeleted
    , applyRevisionCompareLoaded
    , applyRevisionDetailLoaded
    , applyRevisionListLoaded
    , applyRevisionRestored
    , asyncFreshMaybe
    , asyncReadyMaybe
    , buildForkDocumentRequest
    , computeRevisionDraftDiff
    , validateRevisionMetaInputs
    , canUseSideBySideDiff
    , currentUserId
    , initialReqSeq
    , mapPruneRevisionsModal
    , pruneRevisionsModalMaybe
    , resolveEscapeModalAction
    , settingsModalTabMaybe
    , SettingsTab(..)
    , statusNoticeMessage
    , draftFromDocument
    , emptyAuthFormState
    , emptyRevisionHistoryState
    , defaultDiffLineLimit
    , diffBeforeSaveHasChanges
    , effectiveDiffDisplayMode
    , resetRevisionHistory
    , resetWorkspaceForUnauthenticated
    , BackupZipAction(..)
    , RevisionDiffAction(..)
    , DraftCenterMergeAction(..)
    , DocsListTag
    , ReqSeq(..)
    , mkReqSeq
    , mkSessionSeq
    , nextReqSeq
    , DocumentsAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.DraftStorage      (StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge      (EditorCommand(..), EditorSyncPayload(..), PendingEditorBody(..), computeTextStats)
import           TamaTsuzura.Client.FileTransfer      (ExportSpec(..), FilePickResult(..))
import           TamaTsuzura.Client.I18n              (DiffUiMessages(..), UiMessages(..), formatDocumentFormat, jaMessages)
import           TamaTsuzura.Client.OfflineSync
    ( CachedDocument(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , defaultDeviceLayoutPrefs
    , LayoutDensity(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , buildSyncUpdateRequest
    , decodeSyncConflictListJson
    , defaultDisplaySettings
    , encodePendingSyncSaveJson
    , encodeSyncConflictJson
    , enqueuePendingSave
    , isMergeableConflict
    , noopOfflineStore
    )
import           TamaTsuzura.Client.QuickPalette      (AppCommandId(..))
import           TamaTsuzura.Client.View              (viewClient)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , mkApiError
    , CreateDocumentRequest(..)
    , DocumentSortOrder(..)
    , UpdateDocumentRequest(..)
    , emptyFolderListResponse
    , emptyTagListResponse
    , mkDocumentListResponse
    , mkListCursor
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth              (mkCsrfToken)
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , ParsedDiff(..)
    , UnifiedDiff(..)
    , emptyUnifiedDiff
    , generateUnifiedDiff
    )
import           TamaTsuzura.Common.InlineDiff        (DiffDisplayMode(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , RevisionNumber
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , nextRevisionNumber
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , mergeThreeWay
    )
import           TamaTsuzura.Common.Quantity
    ( PositiveInt
    , clampNonNegativeInt
    , clampNonNegativeInt64
    , mkPositiveInt
    , nextConflictIndex
    , zeroConflictIndex
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( PruneRevisionsRequest(..)
    , PruneRevisionsResponse(..)
    , PruneRevisionsTarget(..)
    , RestoreRevisionRequest(..)
    , RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , UpdateRevisionMetadataRequest(..)
    , mkContentHash
    , mkPruneKeepLatest
    , mkRevisionId
    , mkRevisionNote
    , mkSnapshotLabel
    , toRevisionSummary
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , RevisionValidationError(..)
    , ValidationError(..)
    )
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldNotSatisfy
    , shouldReturn
    , shouldSatisfy
    )
import           TestHelpers
    ( encodeStrict
    , setDisplayDevice
    , ActiveEditor(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , mapActiveEditor
    , mkCleanActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , conflictMergeMaybe
    , confirmRestoreRevMaybe
    , isBackupModalOpen
    , isDiffModalOpen
    , lruCacheFromList
    , pendingNavigationMaybe
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , withDocRevision
    , expectPureTagSet
    , withDraftTitle
    , withDraftBody
    , withDraftFolder
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , mkAuthenticatedState
    , DeviceState(..)
    , SessionState(..)
    , WsCacheState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , expectWorkspace
    , isUnauthenticatedSession
    , withDev
    , withWs
    , wsField
    )

-- | リビジョン履歴・2 版比較・保存前差分確認・3-way 競合マージテスト。
spec :: Spec
spec = do
    describe "M4 Phase 3: Revision history API, MVU flow, and View" $ do
        it "builds revision list/detail/restore requests with query encoding and CSRF header" $ do
            docId <- expectRight (mkDocumentId "doc-rev")
            rev2  <- expectRight (mkRevisionNumber 2)
            rev3  <- expectRight (mkRevisionNumber 3)
            lim   <- expectRight (mkListLimit 10)
            off   <- expectRight (mkListOffset 5)
            csrf  <- mkSampleCsrfToken
            let base :: ApiBaseUrl
                base = mkApiBaseUrl "/app/"

                listDefaultReq :: HttpRequest
                listDefaultReq = buildListRevisionsRequest base docId Nothing Nothing

                listPagedReq :: HttpRequest
                listPagedReq = buildListRevisionsRequest base docId (Just lim) (Just off)

                detailReq :: HttpRequest
                detailReq = buildGetRevisionRequest base docId rev2

                restoreReq :: HttpRequest
                restoreReq = buildRestoreRevisionRequest base csrf docId rev2 (RestoreRevisionRequest (Just rev3))

            buildRevisionListQueryString Nothing Nothing `shouldBe` ""
            buildRevisionListQueryString (Just lim) (Just off) `shouldBe` "?limit=10&offset=5"
            (listDefaultReq.method, listDefaultReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions")
            (listPagedReq.method, listPagedReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions?limit=10&offset=5")
            (detailReq.method, detailReq.url) `shouldBe` (MethodGet, "/app/api/documents/doc-rev/revisions/2")
            (restoreReq.method, restoreReq.url) `shouldBe` (MethodPost, "/app/api/documents/doc-rev/revisions/2/restore")
            lookup csrfHeaderName restoreReq.headers `shouldBe` Just (toText csrf)
            restoreReq.body `shouldSatisfy` maybe False (Txt.isInfixOf "\"base_revision\":3" . TxtEnc.decodeUtf8Lenient)

        it "executes listDocumentRevisions, getDocumentRevision, and restoreDocumentRevision against HttpTransport" $ do
            doc <- mkSampleDocument "doc-rev-io" "最新タイトル"
            revId1 <- expectRight (mkRevisionId "rev-1")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            csrf   <- mkSampleCsrfToken
            let detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = doc.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = doc.title
                        , format           = doc.format
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = doc.body
                    , diff = generateUnifiedDiff "" (toText doc.body)
                    }
                listRes :: RevisionListResponse
                listRes = RevisionListResponse
                    { revisions  = [toRevisionSummary detail1]
                    , total      = clampNonNegativeInt 1
                    , nextCursor = Nothing
                    }
                mkClient :: HttpResponse -> ApiClient
                mkClient fixed = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = HttpTransport (\ _ -> pure (Right fixed))
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    }
            eList <- listDocumentRevisions (mkClient (mkHttpResponse 200 (encodeStrict listRes))) doc.id Nothing Nothing
            eList `shouldBe` Right listRes
            eDetail <- getDocumentRevision (mkClient (mkHttpResponse 200 (encodeStrict detail1))) doc.id initialRevisionNumber
            eDetail `shouldBe` Right detail1
            eRestored <- restoreDocumentRevision
                (mkClient (mkHttpResponse 200 (encodeStrict doc)))
                csrf
                doc.id
                initialRevisionNumber
                (RestoreRevisionRequest (Just doc.revision))
            eRestored `shouldBe` Right doc

        it "handles pure revision state transitions with stale-sequence guards and resetRevisionHistory" $ do
            authBase <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-pure-rev" "版2タイトル"
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-p1")
            revId2 <- expectRight (mkRevisionId "rev-p2")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "1"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "2"))
            let docAtRev2 :: Document
                docAtRev2 = withDocRevision rev2 doc1

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = doc1.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = doc1.title
                        , format           = FormatMarkdown
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "初版本文"
                    , diff = generateUnifiedDiff "" "初版本文"
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId2
                        , documentId       = doc1.id
                        , revision         = rev2
                        , parentRevisionId = Just revId1
                        , title            = doc1.title
                        , format           = FormatMarkdown
                        , contentHash      = hash2
                        , createdAt        = sampleLaterUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "第2版本文"
                    , diff = generateUnifiedDiff "初版本文" "第2版本文"
                    }

                listRes :: RevisionListResponse
                listRes = RevisionListResponse
                    { revisions  = [toRevisionSummary detail2, toRevisionSummary detail1]
                    , total      = clampNonNegativeInt 2
                    , nextCursor = Nothing
                    }

                sOpen :: ClientState
                sOpen = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor docAtRev2) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen         = True
                        , documentId     = Just doc1.id
                        , listRequestSeq = mkReqSeq 1
                        , isLoadingList  = True
                        }
                        }
                    }) authBase

                -- Stale list sequence must be ignored
                sStaleList :: ClientState
                sStaleList = applyRevisionListLoaded jaMessages (mkReqSeq 999) doc1.id False (Right listRes) sOpen

                -- Closed panel response must be ignored without touching lastError
                sClosedPanel :: ClientState
                sClosedPanel = applyRevisionListLoaded
                    jaMessages
                    (mkReqSeq 1)
                    doc1.id
                    False
                    (Left (ClientNetworkError "closed"))
                    (withDev (\ d -> d { lastError = Just "keep-me" })
                        (withWs (\ ws -> ws { tools = ws.tools { revisionHistory = ws.tools.revisionHistory { isOpen = False } } }) sOpen))

                sListLoaded :: ClientState
                sListLoaded = applyRevisionListLoaded jaMessages (mkReqSeq 1) doc1.id False (Right listRes) sOpen

                sDetailWait :: ClientState
                sDetailWait = withWs (\ ws -> ws
                    { tools = ws.tools
                        { revisionHistory = ws.tools.revisionHistory
                        { detailRequestSeq = mkReqSeq 2
                        , isLoadingDetail  = True
                        }
                        }
                    }) sListLoaded

                -- Stale detail sequence must be ignored
                sStaleDetail :: ClientState
                sStaleDetail = applyRevisionDetailLoaded jaMessages (mkReqSeq 1) doc1.id rev2 (Right detail2) sDetailWait

                sDetailLoaded :: ClientState
                sDetailLoaded = applyRevisionDetailLoaded jaMessages (mkReqSeq 2) doc1.id rev2 (Right detail2) sDetailWait

                restoredDoc :: Document
                restoredDoc = withDocRevision rev3 (withDocBody (DocumentBody "初版本文") docAtRev2)

                -- Unmatched restoringRevisionDoc must be ignored
                sStaleRestore :: ClientState
                sStaleRestore = applyRevisionRestored jaMessages doc1.id (Right restoredDoc) sDetailLoaded

                sRestored :: ClientState
                sRestored = applyRevisionRestored
                    jaMessages
                    doc1.id
                    (Right restoredDoc)
                    (withWs (\ ws -> ws { editor = ws.editor { restoringRevisionDoc = Just doc1.id } }) sDetailLoaded)

            wsStaleList <- expectWorkspace sStaleList
            wsListLoaded <- expectWorkspace sListLoaded
            wsStaleDetail <- expectWorkspace sStaleDetail
            wsDetailLoaded <- expectWorkspace sDetailLoaded
            wsRestored <- expectWorkspace sRestored
            let rhReset :: RevisionHistoryState
                rhReset = resetRevisionHistory wsDetailLoaded.tools.revisionHistory
            wsStaleList.tools.revisionHistory.revisions `shouldBe` []
            sClosedPanel.device.lastError `shouldBe` Just "keep-me"
            wsListLoaded.tools.revisionHistory.totalRevisions `shouldBe` 2
            wsListLoaded.tools.revisionHistory.selectedRevision `shouldBe` Just rev2
            wsStaleDetail.tools.revisionHistory.revisionDetail `shouldBe` Nothing
            wsDetailLoaded.tools.revisionHistory.revisionDetail `shouldBe` Just detail2
            fmap (.revision) (selectedDocumentMaybe sStaleRestore) `shouldBe` Just rev2
            fmap (.revision) (selectedDocumentMaybe sRestored) `shouldBe` Just rev3
            wsRestored.editor.restoringRevisionDoc `shouldBe` Nothing
            (activeDraftOrEmpty sRestored).body `shouldBe` DocumentBody "初版本文"
            statusNoticeMessage sRestored `shouldBe` Just jaMessages.noticeRevisionRestored
            rhReset.isOpen `shouldBe` False
            rhReset.listRequestSeq `shouldBe` nextReqSeq wsDetailLoaded.tools.revisionHistory.listRequestSeq
            rhReset.detailRequestSeq `shouldBe` nextReqSeq wsDetailLoaded.tools.revisionHistory.detailRequestSeq

        it "runs full MVU revision browse, detail inspect, restore, and save auto-refresh flow" $ do
            baseState <- mkAuthenticatedState
            docBase <- mkSampleDocument "doc-mvu-rev" "v2 タイトル"
            titleV1 <- expectRight (mkDocumentTitle "v1 タイトル")
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-m1")
            revId2 <- expectRight (mkRevisionId "rev-m2")
            revId3 <- expectRight (mkRevisionId "rev-m3")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "b"))
            hash3  <- expectRight (mkContentHash (Txt.replicate 64 "c"))

            let docV2 :: Document
                docV2 = withDocRevision rev2 (withDocBody (DocumentBody "line1\nline2-v2\n") docBase)

                docV3 :: Document
                docV3 = withDocumentSummary
                    (\ sm -> sm
                        { title     = titleV1
                        , format    = FormatMarkdown
                        , lifecycle = DocActive docV2.isPinned
                        , revision  = rev3
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "line1\nline2-v1\n") docV2)

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = docV2.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = titleV1
                        , format           = FormatMarkdown
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "line1\nline2-v1\n"
                    , diff = generateUnifiedDiff "" "line1\nline2-v1\n"
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId2
                        , documentId       = docV2.id
                        , revision         = rev2
                        , parentRevisionId = Just revId1
                        , title            = docV2.title
                        , format           = FormatMarkdown
                        , contentHash      = hash2
                        , createdAt        = sampleLaterUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = docV2.body
                    , diff = generateUnifiedDiff "line1\nline2-v1\n" "line1\nline2-v2\n"
                    }

                detail3 :: RevisionDetail
                detail3 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId3
                        , documentId       = docV2.id
                        , revision         = rev3
                        , parentRevisionId = Just revId2
                        , title            = titleV1
                        , format           = FormatMarkdown
                        , contentHash      = hash3
                        , createdAt        = sampleLaterUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "line1\nline2-v1\n"
                    , diff = generateUnifiedDiff "line1\nline2-v2\n" "line1\nline2-v1\n"
                    }

            restoredFlagRef <- newIORef False
            let handler :: HttpRequest -> IO (Either Text HttpResponse)
                handler req
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions" = do
                        wasRestored <- readIORef restoredFlagRef
                        let summaries :: [RevisionSummary]
                            summaries =
                                if wasRestored
                                    then [toRevisionSummary detail3, toRevisionSummary detail2, toRevisionSummary detail1]
                                    else [toRevisionSummary detail2, toRevisionSummary detail1]
                            res :: RevisionListResponse
                            res = RevisionListResponse
                                { revisions  = summaries
                                , total      = clampNonNegativeInt (length summaries)
                                , nextCursor = Nothing
                                }
                        pure (Right (mkHttpResponse 200 (encodeStrict res)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/1" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail1)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/2" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail2)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-mvu-rev/revisions/3" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail3)))
                    | req.method == MethodPost && req.url == "/api/documents/doc-mvu-rev/revisions/1/restore" = do
                        writeIORef restoredFlagRef True
                        pure (Right (mkHttpResponse 200 (encodeStrict docV3)))
                    | req.method == MethodPut && req.url == "/api/documents/doc-mvu-rev" =
                        pure (Right (mkHttpResponse 200 (encodeStrict docV3)))
                    | req.method == MethodGet && req.url == "/api/tags" =
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    | req.method == MethodGet && req.url == "/api/folders" =
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    | otherwise =
                        pure (Left ("unexpected request: " <> showMethodUrl req))

                showMethodUrl :: HttpRequest -> Text
                showMethodUrl r = toText r.method <> " " <> r.url

            (env, reqRef, cmdRef, _, deletedDraftsRef, _) <-
                mkFullMockClientEnv handler (pure (Right [])) (pure FilePickCancelled)

            let s0 :: ClientState
                s0 = withWs (\ ws -> ws
                    { list   = ws.list
                        { documentSummaries = [toDocumentSummary docV2]
                        , totalDocuments    = 1
                        }
                    , editor = ws.editor
                        { activeEditor = Just (mkCleanActiveEditor docV2)
                        , mobilePane   = PaneEditor
                        }
                    }) baseState

            -- 1. Open history panel -> loads list and auto-fetches latest revision detail (r2)
            (s1, _) <- runActionQueue env [RevisionDiffAct ToggleRevisionHistory] s0
            ws1 <- expectWorkspace s1
            ws1.tools.revisionHistory.isOpen `shouldBe` True
            ws1.tools.revisionHistory.totalRevisions `shouldBe` 2
            ws1.tools.revisionHistory.selectedRevision `shouldBe` Just rev2
            ws1.tools.revisionHistory.revisionDetail `shouldBe` Just detail2

            -- 2. Requesting restore on current revision (r2) is a no-op
            (s1Noop, _) <- runActionQueue env [RevisionDiffAct (RequestRestoreRevision rev2)] s1
            confirmRestoreRevMaybe s1Noop `shouldBe` Nothing

            -- 3. Select older revision (r1) -> fetches detail1 and opens restore confirmation modal
            (s2, _) <- runActionQueue env
                [ RevisionDiffAct (SelectRevision initialRevisionNumber)
                , RevisionDiffAct (SetRevisionDetailTab RevTabDiff)
                , RevisionDiffAct (RequestRestoreRevision initialRevisionNumber)
                ]
                s1
            ws2 <- expectWorkspace s2
            ws2.tools.revisionHistory.selectedRevision `shouldBe` Just initialRevisionNumber
            ws2.tools.revisionHistory.revisionDetail `shouldBe` Just detail1
            ws2.tools.revisionHistory.activeTab `shouldBe` RevTabDiff
            confirmRestoreRevMaybe s2 `shouldBe` Just initialRevisionNumber

            -- Verify view renders history panel, diff lines, and confirmation modal
            let htmlWithModal :: Text
                htmlWithModal =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s2 (viewClient jaMessages s2)))
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.historyHeading
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.historyCurrentBadge
            htmlWithModal `shouldSatisfy` Txt.isInfixOf "tt-diff-add"
            htmlWithModal `shouldSatisfy` Txt.isInfixOf jaMessages.confirmRestoreRevTitle
            htmlWithModal `shouldSatisfy` Txt.isInfixOf "r2"

            -- 4. Confirm restore -> calls POST restore, updates doc to r3, resets editor, reloads list (3 items)
            (s3, _) <- runActionQueue env [RevisionDiffAct (ConfirmRestoreRevision initialRevisionNumber)] s2
            ws3 <- expectWorkspace s3
            fmap (.revision) (selectedDocumentMaybe s3) `shouldBe` Just rev3
            (activeDraftOrEmpty s3).body `shouldBe` DocumentBody "line1\nline2-v1\n"
            (activeDraftOrEmpty s3).titleInput `shouldBe` "v1 タイトル"
            ws3.tools.revisionHistory.totalRevisions `shouldBe` 3
            ws3.tools.revisionHistory.selectedRevision `shouldBe` Just rev3
            ws3.tools.revisionHistory.revisionDetail `shouldBe` Just detail3
            statusNoticeMessage s3 `shouldBe` Just jaMessages.noticeRevisionRestored

            deletedIds <- readIORef deletedDraftsRef
            deletedIds `shouldSatisfy` elem docV2.id

            let isResetSyncCmd :: EditorCommand -> Bool
                isResetSyncCmd (CmdSyncDocument payload) =
                    payload.resetHistory && payload.body == "line1\nline2-v1\n"
                isResetSyncCmd _ = False
            cmds <- readIORef cmdRef
            cmds `shouldSatisfy` any isResetSyncCmd

            reqs <- readIORef reqRef
            reqs `shouldSatisfy` any (\ r ->
                r.method == MethodPost
                    && r.url == "/api/documents/doc-mvu-rev/revisions/1/restore"
                    && maybe False (Txt.isInfixOf "\"base_revision\":2" . TxtEnc.decodeUtf8Lenient) r.body)

            -- 5. CancelRestoreRevision and RefreshRevisionHistory work cleanly, and SaveCurrentDocument auto-refreshes open history
            (s3Cancel, _) <- runActionQueue env
                [ RevisionDiffAct (RequestRestoreRevision initialRevisionNumber)
                , RevisionDiffAct CancelRestoreRevision
                , RevisionDiffAct RefreshRevisionHistory
                ]
                s3
            confirmRestoreRevMaybe s3Cancel `shouldBe` Nothing

            writeIORef reqRef []
            (sSaved, _) <- runActionQueue env
                [ DocumentsAct (UpdateDraftTitle "v3 保存タイトル")
                , DocumentsAct SaveCurrentDocument
                ]
                s3Cancel
            reqsAfterSave <- readIORef reqRef
            reqsAfterSave `shouldSatisfy` any (\ r ->
                r.method == MethodGet && r.url == "/api/documents/doc-mvu-rev/revisions")

            -- 6. Close history panel
            (s4, _) <- runActionQueue env [RevisionDiffAct ToggleRevisionHistory] sSaved
            ws4 <- expectWorkspace s4
            ws4.tools.revisionHistory.isOpen `shouldBe` False

        it "handles pagination (LoadMoreRevisions), 409 conflict, 401 expiry, and in-flight restore doc-switch race safely" $ do
            baseState <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-page" "ページ文書"
            doc2 <- mkSampleDocument "doc-other" "別文書"
            rev2 <- expectRight (mkRevisionNumber 2)
            rev3 <- expectRight (mkRevisionNumber 3)
            revId1 <- expectRight (mkRevisionId "rev-pg1")
            revId2 <- expectRight (mkRevisionId "rev-pg2")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "e"))
            hash2  <- expectRight (mkContentHash (Txt.replicate 64 "f"))
            let doc1V2 :: Document
                doc1V2 = withDocRevision rev2 doc1

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = doc1.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = doc1.title
                        , format           = FormatMarkdown
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "v1-no-nl"
                    , diff = generateUnifiedDiff "" "v1-no-nl"
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId2
                        , documentId       = doc1.id
                        , revision         = rev2
                        , parentRevisionId = Just revId1
                        , title            = doc1.title
                        , format           = FormatMarkdown
                        , contentHash      = hash2
                        , createdAt        = sampleLaterUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "lineA\nv2"
                    , diff = generateUnifiedDiff "lineA\nv1" "lineA\nv2"
                    }

            revCur1 <- expectRight (mkListCursor "rev_cur_1")
            let page1 :: RevisionListResponse
                page1 = RevisionListResponse
                    { revisions  = [toRevisionSummary detail2]
                    , total      = clampNonNegativeInt 2
                    , nextCursor = Just revCur1
                    }

                page2 :: RevisionListResponse
                page2 = RevisionListResponse
                    { revisions  = [toRevisionSummary detail1]
                    , total      = clampNonNegativeInt 2
                    , nextCursor = Nothing
                    }

                conflictErr :: ApiError
                conflictErr = mkApiError ErrConflict "base_revision mismatch" Nothing

                unauthErr :: ApiError
                unauthErr = mkApiError ErrUnauthorized "session expired" Nothing

            let pageHandler :: HttpRequest -> IO (Either Text HttpResponse)
                pageHandler req
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions" =
                        pure (Right (mkHttpResponse 200 (encodeStrict page1)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions?cursor=rev_cur_1" =
                        pure (Right (mkHttpResponse 200 (encodeStrict page2)))
                    | req.method == MethodGet && req.url == "/api/documents/doc-page/revisions/2" =
                        pure (Right (mkHttpResponse 200 (encodeStrict detail2)))
                    | req.method == MethodPost && req.url == "/api/documents/doc-page/revisions/1/restore" =
                        pure (Right (mkHttpResponse 409 (encodeStrict conflictErr)))
                    | otherwise =
                        pure (Right (mkHttpResponse 401 (encodeStrict unauthErr)))

            (env, _, cmdRef, _, _, _) <- mkFullMockClientEnv pageHandler (pure (Right [])) (pure FilePickCancelled)

            let s0 :: ClientState
                s0 = withEditorDoc doc1V2 baseState

            -- Page 1 loads 1/2 revisions with nextCursor and renders load-more button + diff lines (ctx/del/add)
            (s1, _) <- runActionQueue env [RevisionDiffAct ToggleRevisionHistory, RevisionDiffAct (SetRevisionDetailTab RevTabDiff)] s0
            ws1 <- expectWorkspace s1
            length ws1.tools.revisionHistory.revisions `shouldBe` 1
            ws1.tools.revisionHistory.nextCursor `shouldBe` Just revCur1
            let htmlPage1 :: Text
                htmlPage1 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s1 (viewClient jaMessages s1)))
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "1 / 2件"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreHistory
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-ctx"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-del"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf "tt-diff-add"
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.diffNoTrailingNewline

            -- LoadMoreRevisions sends cursor=rev_cur_1, appends page 2, clears nextCursor, and hides load-more button
            (s2, _) <- runActionQueue env [RevisionDiffAct LoadMoreRevisions] s1
            ws2 <- expectWorkspace s2
            length ws2.tools.revisionHistory.revisions `shouldBe` 2
            ws2.tools.revisionHistory.totalRevisions `shouldBe` 2
            ws2.tools.revisionHistory.nextCursor `shouldBe` Nothing
            let htmlPage2 :: Text
                htmlPage2 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s2 (viewClient jaMessages s2)))
            htmlPage2 `shouldNotSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreHistory

            -- 409 Conflict clears restoringRevisionDoc and reports conflict error
            (sConflict, _) <- runActionQueue env [RevisionDiffAct (ConfirmRestoreRevision initialRevisionNumber)] s2
            wsConflict <- expectWorkspace sConflict
            wsConflict.editor.restoringRevisionDoc `shouldBe` Nothing
            sConflict.device.lastError `shouldBe` Just jaMessages.errConflictMessage

            -- In-flight restore arriving after switching to doc2 must NOT reset doc2's editor history
            writeIORef cmdRef []
            let sSwitched :: ClientState
                sSwitched = withWs (\ ws -> ws
                    { editor = ws.editor
                        { activeEditor         = Just (mkCleanActiveEditor doc2)
                        , restoringRevisionDoc = Just doc1.id
                        }
                    }) baseState
                doc1V3 :: Document
                doc1V3 = withDocRevision rev3 doc1
            (sAfterLateRestore, _) <- runUpdateStep env (RevisionDiffAct (RevisionRestored baseState.device.authSessionSeq doc1.id (Right doc1V3))) sSwitched
            wsAfterLateRestore <- expectWorkspace sAfterLateRestore
            wsAfterLateRestore.editor.restoringRevisionDoc `shouldBe` Nothing
            selectedDocId sAfterLateRestore `shouldBe` Just doc2.id
            cmdsAfterLate <- readIORef cmdRef
            let isNonDocLinkSync :: EditorCommand -> Bool
                isNonDocLinkSync CmdSyncDocLinkCandidates{} = False
                isNonDocLinkSync _                          = True
            filter isNonDocLinkSync cmdsAfterLate `shouldBe` []

            -- 401 Unauthorized on revision detail expires session
            (s401, _) <- runActionQueue env [RevisionDiffAct (SelectRevision initialRevisionNumber)] s2
            currentUserId s401 `shouldBe` Nothing
            s401.device.lastError `shouldBe` Just jaMessages.errSessionExpired

            -- Empty diff and malformed diff fallback rendering
            let detailEmptyDiff :: RevisionDetail
                detailEmptyDiff = detail2 { diff = emptyUnifiedDiff }

                detailBadDiff :: RevisionDetail
                detailBadDiff = detail2 { diff = UnifiedDiff "not-a-valid-unified-diff" }

                stEmptyDiff :: ClientState
                stEmptyDiff = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = ws.tools.revisionHistory { revisionDetail = Just detailEmptyDiff, activeTab = RevTabDiff } } }) s1

                stBadDiff :: ClientState
                stBadDiff = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = ws.tools.revisionHistory { revisionDetail = Just detailBadDiff, activeTab = RevTabDiff } } }) s1

                htmlEmptyDiff :: Text
                htmlEmptyDiff = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stEmptyDiff (viewClient jaMessages stEmptyDiff)))

                htmlBadDiff :: Text
                htmlBadDiff = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBadDiff (viewClient jaMessages stBadDiff)))
            htmlEmptyDiff `shouldSatisfy` Txt.isInfixOf jaMessages.historyDiffEmpty
            htmlBadDiff `shouldSatisfy` Txt.isInfixOf "tt-diff-raw"

        it "shows read-only restore hint for trashed documents in revision history view" $ do
            baseState <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-rev-trash" "ゴミ箱文書"
            rev2 <- expectRight (mkRevisionNumber 2)
            revId1 <- expectRight (mkRevisionId "rev-t1")
            hash1  <- expectRight (mkContentHash (Txt.replicate 64 "d"))
            let trashedDoc :: Document
                trashedDoc = withDocRevision rev2 (withDocDeletedAt (Just sampleUtcTime) doc)

                detail1 :: RevisionDetail
                detail1 = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = doc.id
                        , revision         = initialRevisionNumber
                        , parentRevisionId = Nothing
                        , title            = doc.title
                        , format           = FormatMarkdown
                        , contentHash      = hash1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = doc.body
                    , diff = generateUnifiedDiff "" (toText doc.body)
                    }

                st :: ClientState
                st = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor trashedDoc) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen           = True
                        , documentId       = Just doc.id
                        , revisions        = [toRevisionSummary detail1]
                        , totalRevisions   = 1
                        , selectedRevision = Just initialRevisionNumber
                        , revisionDetail   = Just detail1
                        }
                        }
                    }) baseState

                htmlText :: Text
                htmlText =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
            htmlText `shouldSatisfy` Txt.isInfixOf jaMessages.historyTrashedRestoreHint
            htmlText `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionRestoreRevision)


    describe "M7 Phase 2: Revision comparison UI and 3-way conflict merge resolution" $ do
        it "builds and executes GET /api/documents/{id}/revisions/compare and updates RevisionHistoryState" $ do
            doc <- mkSampleDocument "doc-m7-cmp" "比較テスト"
            revId1 <- expectRight (mkRevisionId "rev-m7-1")
            revId2 <- expectRight (mkRevisionId "rev-m7-2")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hashVal sampleUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt

                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc.id rev2 (Just revId1) doc.title FormatMarkdown hashVal sampleLaterUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt

                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse
                    { documentId    = doc.id
                    , fromRevision  = sum1
                    , toRevision    = sum2
                    , bodyDiff      = generateUnifiedDiff "old\n" "new\n"
                    }

                req :: HttpRequest
                req = buildCompareRevisionsRequest (mkApiBaseUrl "/app") doc.id rev1 rev2
                reqCtx0 :: HttpRequest
                reqCtx0 = buildCompareRevisionsRequestWithContext (mkApiBaseUrl "/app") doc.id rev1 rev2 (Just 0)
                reqCtx10 :: HttpRequest
                reqCtx10 = buildCompareRevisionsRequestWithContext (mkApiBaseUrl "/app") doc.id rev1 rev2 (Just 10)
            req.method `shouldBe` MethodGet
            req.url `shouldBe` "/app/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2"
            reqCtx0.url `shouldBe` "/app/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2&context=0"
            reqCtx10.url `shouldBe` "/app/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2&context=10"

            authBase <- mkAuthenticatedState
            (env, _, _) <- mkMockClientEnv $ \ httpReq ->
                if httpReq.method == MethodGet && httpReq.url == "/api/documents/doc-m7-cmp/revisions/compare?from=1&to=2"
                    then pure (Right (mkHttpResponse 200 (encodeStrict cmpResp)))
                    else pure (Left "unexpected request")

            eCmp <- compareDocumentRevisions env.apiClient doc.id rev1 rev2
            eCmp `shouldBe` Right cmpResp

            let histState :: ClientState
                histState = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen           = True
                        , documentId       = Just doc.id
                        , revisions        = [sum2, sum1]
                        , totalRevisions   = 2
                        , selectedRevision = Just rev2
                        }
                        }
                    }) authBase

            -- Switching to RevTabCompare picks default pair (r1 -> r2) and loads comparison automatically
            (sCompared, _) <- runActionQueue env [RevisionDiffAct (SetRevisionDetailTab RevTabCompare)] histState
            wsCompared <- expectWorkspace sCompared
            wsCompared.tools.revisionHistory.activeTab `shouldBe` RevTabCompare
            wsCompared.tools.revisionHistory.compareFromRev `shouldBe` Just rev1
            wsCompared.tools.revisionHistory.compareToRev `shouldBe` Just rev2
            wsCompared.tools.revisionHistory.compareResult `shouldBe` Just cmpResp

        it "runs full 3-way conflict merge flow: loads base+server, blocks unresolved save, resolves conflict, and saves with server base_revision" $ do
            docBase <- mkSampleDocument "doc-m7-merge" "マージ対象"
            uid <- mkSampleUserId "user-alice"
            revId1 <- expectRight (mkRevisionId "rev-merge-1")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "b"))
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                rev3 :: RevisionNumber
                rev3 = nextRevisionNumber rev2

                baseDetail :: RevisionDetail
                baseDetail = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revId1
                        , documentId       = docBase.id
                        , revision         = rev1
                        , parentRevisionId = Nothing
                        , title            = docBase.title
                        , format           = FormatMarkdown
                        , contentHash      = hashVal
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = zeroNonNegativeInt
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "header\noriginal\nfooter\n"
                    , diff = generateUnifiedDiff "" "header\noriginal\nfooter\n"
                    }

                serverDoc :: Document
                serverDoc = Document
                    { summary = DocumentSummary
                        { id        = docBase.id
                        , title     = docBase.title
                        , format    = FormatMarkdown
                        , folder    = Nothing
                        , tags      = emptyTagSet
                        , lifecycle = DocActive False
                        , revision  = rev2
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleLaterUtcTime
                        }
                    , body = DocumentBody "header\nserver-edit\nfooter\n"
                    }

                mergedSavedDoc :: Document
                mergedSavedDoc = withDocRevision rev3
                    (withDocBody (DocumentBody "header\nlocal-edit\nserver-edit\nfooter\n") serverDoc)

                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = docBase.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave docBase.id uid docBase.title (DocumentBody "header\nlocal-edit\nfooter\n") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing False sampleUtcTime Nothing Nothing
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            authBase <- mkAuthenticatedState
            delConflictRef <- newIORef []
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/documents/doc-m7-merge") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict serverDoc)))
                    (MethodGet, "/api/documents/doc-m7-merge/revisions/1") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict baseDetail)))
                    (MethodPut, "/api/documents/doc-m7-merge") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict mergedSavedDoc)))
                    (MethodGet, "/api/tags") ->
                        pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                    (MethodGet, "/api/folders") ->
                        pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                    _ | httpReq.method == MethodGet && Txt.isPrefixOf "/api/documents" httpReq.url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary mergedSavedDoc] 1))))
                    _ -> pure (Left ("unexpected request: " <> httpReq.url))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' delConflictRef (\ xs -> xs <> [did])
                        }
                    }

                conflictState :: ClientState
                conflictState = withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton docBase.id conflict } }) authBase

            -- 1. OpenConflictMerge loads serverDoc + baseDetail and detects 1 conflict block
            (sReady, _) <- runActionQueue env [DraftCenterMergeAct (OpenConflictMerge docBase.id)] conflictState
            case conflictMergeMaybe sReady of
                Just (MergeReady ms) -> do
                    ms.mergeOutcome.hasConflicts `shouldBe` True
                    ms.mergeOutcome.conflictCount `shouldBe` 1
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)

            -- 2. Saving before resolving conflicts returns validation error without PUT
            writeIORef reqRef []
            (sUnresolved, _) <- runUpdateStep env (DraftCenterMergeAct SaveResolvedMerge) sReady
            sUnresolved.device.lastError `shouldBe` Just jaMessages.errMergeUnresolved
            readIORef reqRef >>= (`shouldBe` [])

            -- 3. Selecting ChooseBothOursFirst and saving sends PUT with base_revision = r2 and clears conflict
            (sChosen, _) <- runUpdateStep env (DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex ChooseBothOursFirst)) sReady
            (sMerged, _) <- runActionQueue env [DraftCenterMergeAct SaveResolvedMerge] sChosen
            wsMerged <- expectWorkspace sMerged
            conflictMergeMaybe sMerged `shouldBe` Nothing
            wsMerged.sync.syncConflicts `shouldBe` Map.empty
            fmap (.revision) (selectedDocumentMaybe sMerged) `shouldBe` Just rev3
            statusNoticeMessage sMerged `shouldBe` Just jaMessages.noticeMergeSaved
            readIORef delConflictRef >>= (`shouldBe` [docBase.id])

            putReqs <- filter (\ r -> r.method == MethodPut) <$> readIORef reqRef
            case putReqs of
                [putReq] -> case putReq.body of
                    Just rawBody -> case Aeson.eitherDecodeStrict' rawBody :: Either String UpdateDocumentRequest of
                        Right upd -> do
                            upd.baseRevision `shouldBe` Just rev2
                            upd.body `shouldBe` DocumentBody "header\nlocal-edit\nserver-edit\nfooter\n"
                        Left err -> expectationFailure ("Decode PUT failed: " <> err)
                    Nothing -> expectationFailure "Expected PUT JSON body"
                _ -> expectationFailure "Expected 1 PUT request"

        it "handles compare manual selection, stale/closed/error/401 guards, and renders compare & merge views" $ do
            doc <- mkSampleDocument "doc-m7-edge" "エッジ比較"
            docOther <- mkSampleDocument "doc-m7-other" "別文書"
            uid <- mkSampleUserId "user-alice"
            revId1 <- expectRight (mkRevisionId "rev-edge-1")
            revId2 <- expectRight (mkRevisionId "rev-edge-2")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "c"))
            rev2Title <- expectRight (mkDocumentTitle "エッジ比較 v2")
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hashVal sampleUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt

                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc.id rev2 (Just revId1) rev2Title FormatPlainText hashVal sampleLaterUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt

                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse
                    { documentId    = doc.id
                    , fromRevision  = sum2
                    , toRevision    = sum1
                    , bodyDiff      = generateUnifiedDiff "new\n" "old\n"
                    }

                detail2 :: RevisionDetail
                detail2 = RevisionDetail
                    (RevisionSummary revId2 doc.id rev2 (Just revId1) rev2Title FormatPlainText hashVal sampleLaterUtcTime Nothing Nothing (clampNonNegativeInt 1) (clampNonNegativeInt 1))
                    (DocumentBody "new\n")
                    (generateUnifiedDiff "old\n" "new\n")

            authBase <- mkAuthenticatedState
            let histOpen :: ClientState
                histOpen = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen            = True
                        , documentId        = Just doc.id
                        , revisions         = [sum2, sum1]
                        , totalRevisions    = 2
                        , selectedRevision  = Just rev2
                        , revisionDetail    = Just detail2
                        , compareRequestSeq = mkReqSeq 5
                        }
                        }
                    }) authBase

            -- 1. Pure stale seq / closed panel / docId mismatch / error guards
            wsField (\ ws -> ws.tools.revisionHistory.compareResult) (applyRevisionCompareLoaded jaMessages (mkReqSeq 4) doc.id (Right cmpResp) histOpen)
                `shouldBe` Just Nothing
            wsField (\ ws -> ws.tools.revisionHistory.compareResult) (applyRevisionCompareLoaded jaMessages (mkReqSeq 5) docOther.id (Right cmpResp) histOpen)
                `shouldBe` Just Nothing
            wsField (\ ws -> ws.tools.revisionHistory.compareResult) (applyRevisionCompareLoaded jaMessages (mkReqSeq 5) doc.id (Right cmpResp) (withWs (\ ws -> ws { tools = ws.tools { revisionHistory = resetRevisionHistory ws.tools.revisionHistory } }) histOpen))
                `shouldBe` Just Nothing
            let errCmp :: ClientState
                errCmp = applyRevisionCompareLoaded jaMessages (mkReqSeq 5) doc.id (Left (ClientNetworkError "timeout")) histOpen
            wsErrCmp <- expectWorkspace errCmp
            wsErrCmp.tools.revisionHistory.compareResult `shouldBe` Nothing
            errCmp.device.lastError `shouldSatisfy` isJust

            -- 2. Manual SetCompareFromRevision / SetCompareToRevision / CompareRevisions and 401 expiry
            (envCmp, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodGet && req.url == "/api/documents/doc-m7-edge/revisions/compare?from=2&to=1"
                    then pure (Right (mkHttpResponse 200 (encodeStrict cmpResp)))
                    else pure (Left "unexpected")
            (sPicked, _) <- runActionQueue envCmp [RevisionDiffAct (SetCompareFromRevision rev2), RevisionDiffAct (SetCompareToRevision rev1), RevisionDiffAct CompareRevisions] histOpen
            wsPicked <- expectWorkspace sPicked
            wsPicked.tools.revisionHistory.compareResult `shouldBe` Just cmpResp

            let sCompareView :: ClientState
                sCompareView = withWs (\ ws -> ws { tools = ws.tools { revisionHistory = ws.tools.revisionHistory { activeTab = RevTabCompare } } }) sPicked

                htmlCompare :: Text
                htmlCompare = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCompareView (viewClient jaMessages sCompareView)))
            htmlCompare `shouldSatisfy` Txt.isInfixOf jaMessages.historyCompareTitleChanged
            htmlCompare `shouldSatisfy` Txt.isInfixOf jaMessages.historyCompareFmtChanged

            -- 401 on RevisionsCompared expires session
            (sExpiredCmp, _) <- runUpdateStep envCmp (RevisionDiffAct (RevisionsCompared (mkSessionSeq 1) (mkReqSeq 6) doc.id (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing))))) sPicked
            case sExpiredCmp.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

            -- 3. 3-way merge edge cases: SelectAllMergeChoices, 409 re-conflict, CloseConflictMerge guard, auto-clean merge, and other-doc preservation
            let baseDet :: RevisionDetail
                baseDet = RevisionDetail
                    (RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hashVal sampleUtcTime Nothing Nothing (clampNonNegativeInt 3) zeroNonNegativeInt)
                    (DocumentBody "a\nb\nc\n")
                    (generateUnifiedDiff "" "a\nb\nc\n")

                serverCleanDoc :: Document
                serverCleanDoc = Document
                    (DocumentSummary doc.id doc.title FormatMarkdown Nothing emptyTagSet (DocActive False) rev2 sampleUtcTime sampleLaterUtcTime)
                    (DocumentBody "a\nb\nC-SERVER\n")

                conflictClean :: SyncConflict
                conflictClean = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave doc.id uid doc.title (DocumentBody "A-LOCAL\nb\nc\n") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing False sampleUtcTime Nothing Nothing
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            (envClean, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-m7-edge")             -> pure (Right (mkHttpResponse 200 (encodeStrict serverCleanDoc)))
                    (MethodGet, "/api/documents/doc-m7-edge/revisions/1") -> pure (Right (mkHttpResponse 200 (encodeStrict baseDet)))
                    (MethodPut, "/api/documents/doc-m7-edge")             -> pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"stale\"}"))
                    _                                                     -> pure (Left "unexpected")

            -- Auto-clean merge (0 conflicts) allows immediate save; 409 re-conflict keeps modal open and shows error inside modal
            let initConflict :: ClientState
                initConflict = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor docOther) }
                    , sync   = ws.sync { syncConflicts = Map.singleton doc.id conflictClean }
                    }) authBase
            (sLoading, _) <- runUpdateStep envClean (DraftCenterMergeAct (OpenConflictMerge doc.id)) initConflict
            let htmlLoading :: Text
                htmlLoading = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLoading (viewClient jaMessages sLoading)))
            htmlLoading `shouldSatisfy` Txt.isInfixOf jaMessages.mergeLoadingMessage

            -- Closing while loading invalidates late ConflictMergeLoaded
            (sClosed, _) <- runUpdateStep envClean (DraftCenterMergeAct CloseConflictMerge) sLoading
            conflictMergeMaybe sClosed `shouldBe` Nothing
            (sIgnoredLate, _) <- runUpdateStep envClean (DraftCenterMergeAct (ConflictMergeLoaded (mkSessionSeq 1) (mkReqSeq 1) doc.id (Right serverCleanDoc) (Right baseDet))) sClosed
            conflictMergeMaybe sIgnoredLate `shouldBe` Nothing

            -- Load clean merge -> Save -> 409 re-conflict reloads latest server doc & keeps modal open with notice rendered inside modal (M18 Phase 3)
            (sAutoReady, _) <- runActionQueue envClean [DraftCenterMergeAct (OpenConflictMerge doc.id)] initConflict
            (sAfter409, _) <- runActionQueue envClean [DraftCenterMergeAct SaveResolvedMerge] sAutoReady
            case conflictMergeMaybe sAfter409 of
                Just (MergeReady ms) -> ms.isSavingMerge `shouldBe` False
                other                -> expectationFailure ("Expected MergeReady after 409, got: " <> show other)
            sAfter409.device.lastError `shouldBe` Nothing
            statusNoticeMessage sAfter409 `shouldBe` Just jaMessages.noticeMergeReloaded
            let htmlErrModal :: Text
                htmlErrModal = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAfter409 (viewClient jaMessages sAfter409)))
            htmlErrModal `shouldSatisfy` Txt.isInfixOf "tt-merge-modal"
            htmlErrModal `shouldSatisfy` Txt.isInfixOf jaMessages.noticeMergeReloaded

            -- CloseConflictMerge is blocked while isSavingMerge == True
            let savingModalState :: ClientState
                savingModalState = case conflictMergeMaybe sAfter409 of
                    Just (MergeReady ms) -> withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady ms { isSavingMerge = True })) } }) sAfter409
                    _                    -> sAfter409
            (sStillSaving, _) <- runUpdateStep envClean (DraftCenterMergeAct CloseConflictMerge) savingModalState
            conflictMergeMaybe sStillSaving `shouldSatisfy` isJust

            -- SelectAllMergeChoices populates all conflicts, and ConflictMergeSaved while another doc is open preserves selectedDocument
            let mergedOtherRes :: Document
                mergedOtherRes = withDocBody (DocumentBody "A-LOCAL\nb\nC-SERVER\n") serverCleanDoc
            (sSavedOther, _) <- runUpdateStep envClean (DraftCenterMergeAct (ConflictMergeSaved (mkSessionSeq 1) doc.id (Right mergedOtherRes))) sAutoReady
            wsSavedOther <- expectWorkspace sSavedOther
            selectedDocId sSavedOther `shouldBe` Just docOther.id
            wsSavedOther.sync.syncConflicts `shouldBe` Map.empty

            -- 401 on ConflictMergeLoaded expires session
            (sExpiredMerge, _) <- runUpdateStep envClean (DraftCenterMergeAct (ConflictMergeLoaded (mkSessionSeq 1) (mkReqSeq 1) doc.id (Left (ClientApiError 401 (mkApiError ErrUnauthorized "expired" Nothing))) (Right baseDet))) sLoading
            case sExpiredMerge.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated, got: " <> show other)

        it "supports metadata conflict choices, ChooseCustom editing, 404 merge guard, post-save conflict clearing, and revision restore queue cleanup" $ do
            uid <- mkSampleUserId "user-alice"
            docBase <- mkSampleDocument "doc-p3-merge" "ベースタイトル"
            serverTitle <- expectRight (mkDocumentTitle "サーバタイトル")
            localTitle  <- expectRight (mkDocumentTitle "ローカルタイトル")
            serverFolder <- expectRight (mkFolderPath "server/dir")
            localFolder  <- expectRight (mkFolderPath "local/dir")
            serverTag <- expectRight (mkTag "srv")
            localTag  <- expectRight (mkTag "loc")
            revId1    <- expectRight (mkRevisionId "rev-p3-1")
            hash1     <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let rev1 = initialRevisionNumber
                rev2 = nextRevisionNumber rev1
                rev3 = nextRevisionNumber rev2

                serverDoc :: Document
                serverDoc = Document
                    { summary = DocumentSummary
                        { id        = docBase.id
                        , title     = serverTitle
                        , format    = FormatPlainText
                        , folder    = Just serverFolder
                        , tags      = expectPureTagSet serverTag
                        , lifecycle = DocActive False
                        , revision  = rev2
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleLaterUtcTime
                        }
                    , body = DocumentBody "top\nserver-line\nbottom\n"
                    }

                baseDet :: RevisionDetail
                baseDet = RevisionDetail
                    (RevisionSummary revId1 docBase.id rev1 Nothing docBase.title FormatMarkdown hash1 sampleUtcTime Nothing Nothing (clampNonNegativeInt 3) zeroNonNegativeInt)
                    (DocumentBody "top\nbase-line\nbottom\n")
                    (generateUnifiedDiff "" "top\nbase-line\nbottom\n")

                localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = uid
                    , title         = localTitle
                    , body          = DocumentBody "top\nlocal-line\nbottom\n"
                    , format        = FormatMarkdown
                    , folder        = Just localFolder
                    , tags          = expectPureTagSet localTag
                    , isPinned      = Nothing
                    , baseRevision  = rev1
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                conflict409 :: SyncConflict
                conflict409 = SyncConflict docBase.id uid localPending sampleLaterUtcTime jaMessages.errSyncConflictReason ConflictRevisionMismatch

                conflict404 :: SyncConflict
                conflict404 = SyncConflict docBase.id uid localPending sampleLaterUtcTime jaMessages.errSyncNotFoundReason ConflictServerNotFound

            -- 1. Legacy SyncConflict JSON without kind defaults to ConflictRevisionMismatch; 404 is not mergeable
            isMergeableConflict conflict409 `shouldBe` True
            isMergeableConflict conflict404 `shouldBe` False
            let legacyConflictJson :: Text
                legacyConflictJson =
                    "{\"ok\":true,\"items\":[{\"docId\":\"doc-p3-merge\",\"ownerId\":\"user-alice\","
                        <> "\"localSave\":" <> encodePendingSyncSaveJson localPending
                        <> ",\"detectedAt\":\"2026-11-20T09:35:00Z\",\"reason\":\"conflict\"}]}"
            decodedConflicts <- expectRight (decodeSyncConflictListJson legacyConflictJson)
            map (.kind) decodedConflicts `shouldBe` [ConflictRevisionMismatch]

            -- 2. OpenConflictMerge is blocked for 404 conflict
            authBase <- mkAuthenticatedState
            (envNoop, _, _) <- mkMockClientEnv (\ _ -> pure (Left "should not call"))
            let st404 :: ClientState
                st404 = withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton docBase.id conflict404 } }) authBase
            (sAfterOpen404, acts404) <- runUpdateStep envNoop (DraftCenterMergeAct (OpenConflictMerge docBase.id)) st404
            conflictMergeMaybe sAfterOpen404 `shouldBe` Nothing
            acts404 `shouldBe` []

            -- 3. Metadata selection (title=Theirs, format=Ours, folder=Theirs, tags=Ours) + ChooseCustom body
            let mergedSavedDoc :: Document
                mergedSavedDoc = Document
                    { summary = DocumentSummary
                        { id        = docBase.id
                        , title     = serverTitle
                        , format    = FormatMarkdown
                        , folder    = Just serverFolder
                        , tags      = expectPureTagSet localTag
                        , lifecycle = DocActive False
                        , revision  = rev3
                        , createdAt = sampleUtcTime
                        , updatedAt = sampleLaterUtcTime
                        }
                    , body = DocumentBody "top\ncustom-merged-line\nbottom\n"
                    }
            putBodyRef <- newIORef Nothing
            (envMerge, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-p3-merge")             -> pure (Right (mkHttpResponse 200 (encodeStrict serverDoc)))
                    (MethodGet, "/api/documents/doc-p3-merge/revisions/1") -> pure (Right (mkHttpResponse 200 (encodeStrict baseDet)))
                    (MethodPut, "/api/documents/doc-p3-merge") -> do
                        writeIORef putBodyRef req.body
                        pure (Right (mkHttpResponse 200 (encodeStrict mergedSavedDoc)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                        | url == "/api/tags"                    -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | url == "/api/folders"                 -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise                             -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")
            let st409 :: ClientState
                st409 = withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton docBase.id conflict409 } }) authBase
            (sMergeOpen, _) <- runActionQueue envMerge [DraftCenterMergeAct (OpenConflictMerge docBase.id)] st409
            (sMergeDone, _) <- runActionQueue envMerge
                [ DraftCenterMergeAct (SelectMergeMetadataChoice MetaFieldTitle  MetaChooseTheirs)
                , DraftCenterMergeAct (SelectMergeMetadataChoice MetaFieldFolder MetaChooseTheirs)
                , DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex (ChooseCustom "custom-merged-line\n"))
                , DraftCenterMergeAct SaveResolvedMerge
                ]
                sMergeOpen
            wsMergeDone <- expectWorkspace sMergeDone
            conflictMergeMaybe sMergeDone `shouldBe` Nothing
            wsMergeDone.sync.syncConflicts `shouldBe` Map.empty
            mPutBytes <- readIORef putBodyRef
            case mPutBytes >>= Aeson.decodeStrict' :: Maybe UpdateDocumentRequest of
                Nothing -> expectationFailure "Expected decoded UpdateDocumentRequest"
                Just upd -> do
                    upd.title `shouldBe` serverTitle
                    -- M15 Phase 3: baseDet.format == local.format /= server.format のためサーバ変更 (FormatPlainText) が既定保護される
                    upd.format `shouldBe` FormatPlainText
                    upd.folder `shouldBe` Just serverFolder
                    upd.tags `shouldBe` expectPureTagSet localTag
                    upd.body `shouldBe` DocumentBody "top\ncustom-merged-line\nbottom\n"

            -- 4. DocumentSaved clears syncConflicts automatically (after ApplyConflictLocalCopy -> Save)
            delConflictSaveRef <- newIORef []
            let envSaveClear :: ClientEnv
                envSaveClear = envMerge
                    { offlineStore = noopOfflineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' delConflictSaveRef (did :)
                        }
                    }
                stManualApply :: ClientState
                stManualApply = withEditorDocAndDraft serverDoc (withDraftBody (DocumentBody "手動調整後") (draftFromDocument serverDoc))
                    (withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton docBase.id conflict409 } }) authBase)
            (sSavedManual, _) <- runActionQueue envSaveClear [DocumentsAct SaveCurrentDocument] stManualApply
            wsSavedManual <- expectWorkspace sSavedManual
            wsSavedManual.sync.syncConflicts `shouldBe` Map.empty
            delConfs <- readIORef delConflictSaveRef
            (docBase.id `elem` delConfs) `shouldBe` True

            -- 5. RevisionRestored clears pendingSaves and syncConflicts from memory and IndexedDB
            delPendingRevRef  <- newIORef []
            delConflictRevRef <- newIORef []
            let envRev :: ClientEnv
                envRev = envMerge
                    { offlineStore = noopOfflineStore
                        { deletePendingSave  = \ _ did -> modifyIORef' delPendingRevRef (did :)
                        , deleteSyncConflict = \ _ did -> modifyIORef' delConflictRevRef (did :)
                        }
                    }
                stBeforeRestore :: ClientState
                stBeforeRestore = withWs (\ ws -> ws
                    { editor = ws.editor
                        { restoringRevisionDoc = Just docBase.id
                        , activeEditor         = Just (mkCleanActiveEditor serverDoc)
                        }
                    , sync   = ws.sync
                        { pendingSaves      = Map.singleton docBase.id localPending
                        , syncConflicts     = Map.singleton docBase.id conflict409
                        , syncSkippedDocIds = Set.singleton docBase.id
                        }
                    }) authBase
            (sRestored, _) <- runUpdateStep envRev
                (RevisionDiffAct (RevisionRestored authBase.device.authSessionSeq docBase.id (Right mergedSavedDoc)))
                stBeforeRestore
            wsRestored <- expectWorkspace sRestored
            wsRestored.sync.pendingSaves `shouldBe` Map.empty
            wsRestored.sync.syncConflicts `shouldBe` Map.empty
            wsRestored.sync.syncSkippedDocIds `shouldBe` Set.empty
            readIORef delPendingRevRef `shouldReturn` [docBase.id]
            readIORef delConflictRevRef `shouldReturn` [docBase.id]

            -- 6. ConflictKind JSON round-trip, SyncItemCompleted 404/4xx kind assignment, SelectAllMergeChoices metadata sync, and View rendering checks
            let conflictPerm :: SyncConflict
                conflictPerm = SyncConflict docBase.id uid localPending sampleLaterUtcTime "rejected" ConflictPermanentRejected
            isMergeableConflict conflictPerm `shouldBe` False
            decodeSyncConflictListJson ("{\"ok\":true,\"items\":[" <> encodeSyncConflictJson conflict404 <> "," <> encodeSyncConflictJson conflictPerm <> "]}")
                `shouldBe` Right [conflict404, conflictPerm]

            let syncingForKind :: ClientState
                syncingForKind = withWs (\ ws -> ws
                    { sync = ws.sync
                        { syncingDocId = Just docBase.id
                        , syncingItem  = Just localPending
                        , pendingSaves = Map.singleton docBase.id localPending
                        }
                    }) authBase
            (sKind404, _) <- runUpdateStep envNoop
                (OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq docBase.id (Left (ClientApiError 404 (mkApiError ErrNotFound "gone" Nothing)))))
                syncingForKind
            wsKind404 <- expectWorkspace sKind404
            fmap (.kind) (Map.lookup docBase.id wsKind404.sync.syncConflicts) `shouldBe` Just ConflictServerNotFound

            (sKind413, _) <- runUpdateStep envNoop
                (OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq docBase.id (Left (ClientApiError 413 (mkApiError ErrPayloadTooLarge "too big" Nothing)))))
                syncingForKind
            wsKind413 <- expectWorkspace sKind413
            fmap (.kind) (Map.lookup docBase.id wsKind413.sync.syncConflicts) `shouldBe` Just ConflictPermanentRejected
            (sPermOpen, _) <- runUpdateStep envNoop (DraftCenterMergeAct (OpenConflictMerge docBase.id)) sKind413
            conflictMergeMaybe sPermOpen `shouldBe` Nothing

            -- SelectAllMergeChoices updates all 4 metadata fields
            (sAllTheirs, _) <- runUpdateStep envMerge (DraftCenterMergeAct (SelectAllMergeChoices ChooseTheirs)) sMergeOpen
            case conflictMergeMaybe sAllTheirs of
                Just (MergeReady ms) -> do
                    Map.lookup MetaFieldTitle  ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFormat ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldFolder ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                    Map.lookup MetaFieldTags   ms.metadataChoices `shouldBe` Just MetaChooseTheirs
                other -> expectationFailure ("Expected MergeReady, got: " <> show other)

            -- View rendering: 404 banner hides merge button; merge modal renders metadata diff and ChooseCustom textarea
            let html404 :: Text
                html404 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st404 (viewClient jaMessages st404)))
            html404 `shouldSatisfy` (not . Txt.isInfixOf jaMessages.actionOpenConflictMerge)

            (sCustomSelected, _) <- runUpdateStep envMerge (DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex (ChooseCustom "編集テスト"))) sMergeOpen
            let htmlMerge :: Text
                htmlMerge = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sCustomSelected (viewClient jaMessages sCustomSelected)))
            htmlMerge `shouldSatisfy` Txt.isInfixOf jaMessages.mergeMetadataHeading
            htmlMerge `shouldSatisfy` Txt.isInfixOf "tt-merge-custom-input"

        it "paginates documents via LoadMoreDocuments with deduplication and switches sort order online and offline" $ do
            docA <- mkSampleDocument "doc-pg-a" "Beta"
            docB <- mkSampleDocument "doc-pg-b" "Alpha"
            docC <- mkSampleDocument "doc-pg-c" "Gamma"
            docCur1 <- expectRight (mkListCursor "doc_pg_cur_1")
            let sA = toDocumentSummary docA
                sB = toDocumentSummary docB
                sC = toDocumentSummary docC
            reqUrlsRef <- newIORef []
            (envPg, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' reqUrlsRef (\ xs -> xs <> [req.url])
                case req.url of
                    "/api/documents?cursor=doc_pg_cur_1" ->
                        -- Include duplicate sB to verify deduplication on append
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sB, sC] 3))))
                    "/api/documents?sort=title_asc" ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sB, sA, sC] 3))))
                    _ -> pure (Left ("unexpected: " <> req.url))
            authBase <- mkAuthenticatedState
            let page1State :: ClientState
                page1State = withWs (\ ws -> ws
                    { list = ws.list
                        { documentSummaries   = [sA, sB]
                        , totalDocuments      = 3
                        , documentsNextCursor = Just docCur1
                        }
                    }) authBase
            -- View renders Load More button when documentsNextCursor is Just
            let htmlPage1 :: Text
                htmlPage1 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () page1State (viewClient jaMessages page1State)))
            htmlPage1 `shouldSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreDocuments

            -- LoadMoreDocuments requests cursor=doc_pg_cur_1, appends deduplicated docC, and clears documentsNextCursor
            (sPage2, _) <- runActionQueue envPg [DocumentsAct LoadMoreDocuments] page1State
            wsPage2 <- expectWorkspace sPage2
            map (.id) wsPage2.list.documentSummaries `shouldBe` [docA.id, docB.id, docC.id]
            wsPage2.list.totalDocuments `shouldBe` 3
            wsPage2.list.documentsNextCursor `shouldBe` Nothing
            wsPage2.list.isLoadingMoreDocuments `shouldBe` False
            let htmlPage2 :: Text
                htmlPage2 = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sPage2 (viewClient jaMessages sPage2)))
            htmlPage2 `shouldNotSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreDocuments

            -- SelectSortOrder triggers sorted API fetch
            (sSorted, _) <- runActionQueue envPg [DocumentsAct (SelectSortOrder SortTitleAsc)] sPage2
            wsSorted <- expectWorkspace sSorted
            wsSorted.list.filterState.sortOrder `shouldBe` SortTitleAsc
            map (.id) wsSorted.list.documentSummaries `shouldBe` [docB.id, docA.id, docC.id]
            urls <- readIORef reqUrlsRef
            urls `shouldBe` ["/api/documents?cursor=doc_pg_cur_1", "/api/documents?sort=title_asc"]

            -- Offline SelectSortOrder re-sorts cachedDocuments locally without HTTP
            uid <- mkSampleUserId "user-alice"
            let offlineSt :: ClientState
                offlineSt = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws
                        { cache = ws.cache
                            { cachedDocLru = lruCacheFromList
                            [ (docA.id, CachedDocument uid docA sampleUtcTime)
                            , (docB.id, CachedDocument uid docB sampleUtcTime)
                            , (docC.id, CachedDocument uid docC sampleUtcTime)
                            ]
                            }
                        }) authBase
            (sOffSorted, _) <- runActionQueue envPg [DocumentsAct (SelectSortOrder SortTitleDesc)] offlineSt
            wsOffSorted <- expectWorkspace sOffSorted
            map (.id) wsOffSorted.list.documentSummaries `shouldBe` [docC.id, docA.id, docB.id]

            -- ClearFilters preserves selected sortOrder, and offline applyLocalCachedList invalidates stale in-flight MoreDocumentsLoaded
            let staleSeq :: ReqSeq DocsListTag
                staleSeq = mkReqSeq (wsOffSorted.list.listRequestSeq.unWrap - 1)
            (sIgnoredStale, _) <- runUpdateStep envPg
                (DocumentsAct (MoreDocumentsLoaded sOffSorted.device.authSessionSeq staleSeq (Right (mkDocumentListResponse [sA] 1))))
                sOffSorted
            wsIgnoredStale <- expectWorkspace sIgnoredStale
            map (.id) wsIgnoredStale.list.documentSummaries `shouldBe` [docC.id, docA.id, docB.id]
            (sCleared, _) <- runActionQueue envPg [DocumentsAct ClearFilters] (withWs (\ ws -> ws { list = ws.list { filterState = ws.list.filterState { searchInput = "x" } } }) sOffSorted)
            wsCleared <- expectWorkspace sCleared
            wsCleared.list.filterState.sortOrder `shouldBe` SortTitleDesc
            wsCleared.list.filterState.searchInput `shouldBe` ""


    describe "M53 Phase 2: Diff before Save Modal, Inline Diff UI, Side-by-Side Fallback & Context Switching" $ do
        it "enforces narrow/compact Side-by-Side fallback, flushes pending editor body, renders inline highlights, and supports online/offline direct save" $ do
            baseAuth <- mkAuthenticatedState
            docOrig <- mkSampleDocument "doc-m53-main" "元の題名"
            rev2 <- expectRight (mkRevisionNumber 2)
            let docLong :: Document
                docLong = withDocBody (DocumentBody "導入1\n導入2\n導入3\n導入4\n吾輩は猫である。名前はまだ無い。\n結び1\n結び2\n結び3\n結び4\n") docOrig
                savedDoc :: Document
                savedDoc = withDocRevision rev2 (withDocBody (DocumentBody "導入1\n導入2\n導入3\n導入4\n吾輩は黒猫である。名前はもうある。\n結び1\n結び2\n結び3\n結び4\n") docOrig)

            putUrlsRef <- newIORef ([] :: [Text])
            (envBase, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' putUrlsRef (<> [req.url])
                if req.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m53-main" req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict savedDoc)))
                    else pure (Left ("unexpected request: " <> req.url))

            -- 1. Effective diff display mode respects wide screen and auto-falls back on narrow (<900px) and compact density
            let stWide :: ClientState
                stWide = mapActiveEditor (\ ed -> ed { bodyDirty = True, metaDirty = True }) $
                    withEditorDocAndDraft docLong
                        (withDraftBody (DocumentBody "導入1\n導入2\n導入3\n導入4\n吾輩は黒猫である。名前はもうある。\n結び1\n結び2\n結び3\n結び4\n") (withDraftTitle "改訂題名" (draftFromDocument docLong)))
                        (withDev (\ d -> d
                            { isNarrowViewport = False
                            , displaySettings  = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityAuto }) defaultDisplaySettings
                            })
                            (withWs (\ ws -> ws { transfer = ws.transfer { diffViewMode = DiffModeSideBySide } }) baseAuth))
            canUseSideBySideDiff stWide `shouldBe` True
            effectiveDiffDisplayMode stWide `shouldBe` DiffModeSideBySide
            canUseSideBySideDiff (withDev (\ d -> d { isNarrowViewport = True }) stWide) `shouldBe` False
            effectiveDiffDisplayMode (withDev (\ d -> d { isNarrowViewport = True }) stWide) `shouldBe` DiffModeUnified
            canUseSideBySideDiff (withDev (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityCompact }) defaultDisplaySettings }) stWide) `shouldBe` False
            effectiveDiffDisplayMode (withDev (\ d -> d { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityCompact }) defaultDisplaySettings }) stWide) `shouldBe` DiffModeUnified

            -- 2. Pending CodeMirror body is flushed before computing Diff-before-Save modal
            let renderClientHtml :: ClientState -> Text
                renderClientHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                pendingBody :: Text
                pendingBody = "導入1\n導入2\n導入3\n導入4\n吾輩は黒猫である。名前はもうある。\n結び1\n結び2\n結び3\n結び4\n"
                envWithPending :: ClientEnv
                envWithPending = envBase
                    { consumePendingBody = pure (Just (PendingEditorBody pendingBody (computeTextStats pendingBody) (Just (toText docLong.id)) (Just stWide.device.editorSyncVersion)))
                    }
                stWithPending :: ClientState
                stWithPending = mapActiveEditor
                    (\ ed -> ed
                        { draft                = withDraftTitle "改訂題名" (draftFromDocument docLong)
                        , hasPendingEditorBody = True
                        })
                    stWide
            (stModal, _) <- runActionQueue envWithPending [PaletteAct (ExecutePaletteAppCommand AppCmdOpenDiffBeforeSave)] stWithPending
            wsModal <- expectWorkspace stModal
            isDiffModalOpen stModal `shouldBe` True
            diffBeforeSaveHasChanges wsModal.transfer.diffBeforeSave `shouldBe` True
            wsModal.transfer.diffBeforeSave.saveDiffAddedCount `shouldBe` 1
            wsModal.transfer.diffBeforeSave.saveDiffRemovedCount `shouldBe` 1
            wsModal.transfer.diffBeforeSave.saveDiffTitleChange `shouldBe` Just ("元の題名", "改訂題名")

            -- 3. Side-by-Side HTML renders column headers, line-number gutters, metadata diff, and Japanese inline <mark> highlights
            let sbsHtml :: Text
                sbsHtml = renderClientHtml stModal
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-save-diff-modal"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-view-sbs"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-gutter"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-inline-del"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-inline-add"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "tt-save-diff-meta"
            sbsHtml `shouldSatisfy` Txt.isInfixOf "この内容で保存"

            -- Narrow viewport while Side-by-Side is chosen falls back to Unified HTML and renders fallback status note
            let narrowHtml :: Text
                narrowHtml = renderClientHtml (withDev (\ d -> d { isNarrowViewport = True }) stModal)
            narrowHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-view-unified"
            narrowHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-diff-view-sbs")
            narrowHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-fallback-note"

            -- 4. Context-lines selector dynamically updates Diff-before-Save hunks (0 vs 3 vs Full)
            (stCtx0, _) <- runActionQueue envWithPending [RevisionDiffAct (SetDiffBeforeSaveContext (SaveDiffContextLines 0))] stModal
            (stCtxFull, _) <- runActionQueue envWithPending [RevisionDiffAct (SetDiffBeforeSaveContext SaveDiffContextFull)] stModal
            wsCtx0 <- expectWorkspace stCtx0
            wsCtxFull <- expectWorkspace stCtxFull
            case (wsCtx0.transfer.diffBeforeSave.saveDiffParsed.hunks, wsCtxFull.transfer.diffBeforeSave.saveDiffParsed.hunks) of
                ([h0], [hFull]) -> do
                    length h0.lines `shouldBe` 2
                    length hFull.lines `shouldBe` 10
                other -> expectationFailure ("Expected 1 hunk for ctx 0 and full, got: " <> show other)

            -- 5. Direct online SaveFromDiffBeforeSave closes modal and executes PUT /api/documents/{id}
            (stAfterOnlineSave, _) <- runActionQueue envWithPending [RevisionDiffAct SaveFromDiffBeforeSave] stCtx0
            isDiffModalOpen stAfterOnlineSave `shouldBe` False
            fmap (.revision) (selectedDocumentMaybe stAfterOnlineSave) `shouldBe` Just rev2
            calledUrls <- readIORef putUrlsRef
            calledUrls `shouldSatisfy` any (Txt.isSuffixOf "/api/documents/doc-m53-main")

            -- 6. Direct offline SaveFromDiffBeforeSave works offline and queues PendingSyncSave
            pendingSavedRef <- newIORef (0 :: Int)
            let envOffline :: ClientEnv
                envOffline = envWithPending
                    { offlineStore = noopOfflineStore
                        { putCachedDocument = \ _ -> pure (Right ())
                        , putPendingSave    = \ _ -> modifyIORef' pendingSavedRef (+ 1) >> pure (Right ())
                        }
                    }
                stOffModal :: ClientState
                stOffModal = withDev (\ d -> d { networkStatus = NetworkOffline }) stModal
            let offHtml :: Text
                offHtml = renderClientHtml stOffModal
            offHtml `shouldSatisfy` Txt.isInfixOf "この内容でオフライン保存"
            (stAfterOffSave, _) <- runActionQueue envOffline [RevisionDiffAct SaveFromDiffBeforeSave] stOffModal
            isDiffModalOpen stAfterOffSave `shouldBe` False
            offSaves <- readIORef pendingSavedRef
            offSaves `shouldBe` 1

            -- 7. Invalid draft shows validation error inside modal and blocks direct save
            let stBadDraft :: ClientState
                stBadDraft = mapActiveEditor (\ ed -> ed { draft = withDraftTitle "不正\nタイトル" ed.draft }) stWide
            (stBadModal, _) <- runActionQueue envBase [RevisionDiffAct OpenDiffBeforeSaveModal] stBadDraft
            wsBadModal <- expectWorkspace stBadModal
            isDiffModalOpen stBadModal `shouldBe` True
            wsBadModal.transfer.diffBeforeSave.saveDiffValidation `shouldBe` Just (DocumentValError TitleContainsControlChar)
            (stStillOpen, _) <- runActionQueue envBase [RevisionDiffAct SaveFromDiffBeforeSave] stBadModal
            isDiffModalOpen stStillOpen `shouldBe` True

        it "sends context query on 2-revision compare, renders Revision History gutters/inline diff, and highlights 3-way merge conflicts" $ do
            baseAuth <- mkAuthenticatedState
            doc <- mkSampleDocument "doc-m53-rev" "履歴文書"
            rev1 <- expectRight (mkRevisionNumber 1)
            rev2 <- expectRight (mkRevisionNumber 2)
            revId1 <- expectRight (mkRevisionId "rev-m53-1")
            revId2 <- expectRight (mkRevisionId "rev-m53-2")
            hash1 <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            hash2 <- expectRight (mkContentHash (Txt.replicate 64 "b"))
            let sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc.id rev1 Nothing doc.title FormatMarkdown hash1 sampleUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt
                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc.id rev2 (Just revId1) doc.title FormatMarkdown hash2 sampleLaterUtcTime Nothing Nothing (clampNonNegativeInt 1) (clampNonNegativeInt 1)
                sampleDiff :: UnifiedDiff
                sampleDiff = generateUnifiedDiff "段落A\n吾輩は猫である。\n段落B\n" "段落A\n吾輩は犬である。\n段落B\n"
                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse doc.id sum1 sum2 sampleDiff
                revDet :: RevisionDetail
                revDet = RevisionDetail sum2 (DocumentBody "段落A\n吾輩は犬である。\n段落B\n") sampleDiff

            cmpUrlsRef <- newIORef ([] :: [Text])
            (env, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' cmpUrlsRef (<> [req.url])
                if req.method == MethodGet && Txt.isInfixOf "/revisions/compare?" req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict cmpResp)))
                    else pure (Left ("unexpected request: " <> req.url))

            let stHistory :: ClientState
                stHistory = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen           = True
                        , documentId       = Just doc.id
                        , revisions        = [sum2, sum1]
                        , totalRevisions   = 2
                        , selectedRevision = Just rev2
                        , revisionDetail   = Just revDet
                        , activeTab        = RevTabDiff
                        , compareFromRev   = Just rev1
                        , compareToRev     = Just rev2
                        , compareResult    = Just cmpResp
                        }
                        }
                    }) baseAuth

            -- Single-revision RevTabDiff renders gutters and Japanese inline highlight
            ownerUid <- maybe (fail "missing authenticated user id") pure (currentUserId baseAuth)
            let renderClientHtml2 :: ClientState -> Text
                renderClientHtml2 st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

                revDiffHtml :: Text
                revDiffHtml = renderClientHtml2 stHistory
            revDiffHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-gutter-old"
            revDiffHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-gutter-new"
            revDiffHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-inline-del"
            revDiffHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-inline-add"

            -- Changing compare context lines clamps to [0, 50] and reloads compare API with &context=
            (stCtx0, _) <- runActionQueue env [RevisionDiffAct (SetCompareContextLines 0)] stHistory
            wsCtx0 <- expectWorkspace stCtx0
            wsCtx0.tools.revisionHistory.compareContextLines `shouldBe` 0
            (stCtxClamp, _) <- runActionQueue env [RevisionDiffAct (SetCompareContextLines 999)] stCtx0
            wsCtxClamp <- expectWorkspace stCtxClamp
            wsCtxClamp.tools.revisionHistory.compareContextLines `shouldBe` 50
            (stCtxDef, _) <- runActionQueue env [RevisionDiffAct (SetCompareContextLines 3)] stCtxClamp
            wsCtxDef <- expectWorkspace stCtxDef
            wsCtxDef.tools.revisionHistory.compareContextLines `shouldBe` 3
            cmpUrls <- readIORef cmpUrlsRef
            cmpUrls `shouldBe`
                [ "/api/documents/doc-m53-rev/revisions/compare?from=1&to=2&context=0"
                , "/api/documents/doc-m53-rev/revisions/compare?from=1&to=2&context=50"
                , "/api/documents/doc-m53-rev/revisions/compare?from=1&to=2"
                ]

            -- 3-way merge conflict modal highlights differing Japanese tokens inside ours/theirs panes
            let mergeOutcome :: MergeOutcome
                mergeOutcome = mergeThreeWay "吾輩は猫である。\n" "吾輩は黒猫である。\n" "吾輩は白猫である。\n"
                localSave :: PendingSyncSave
                localSave = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = ownerUid
                    , title         = doc.title
                    , body          = DocumentBody "吾輩は黒猫である。\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = rev1
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                mergeSess :: MergeSession
                mergeSess = MergeSession
                    { docId                 = doc.id
                    , baseRevision          = rev1
                    , baseTitle             = doc.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = withDocRevision rev2 (withDocBody (DocumentBody "吾輩は白猫である。\n") doc)
                    , localSave             = localSave
                    , baseBody              = DocumentBody "吾輩は猫である。\n"
                    , mergeOutcome          = mergeOutcome
                    , choices               = Map.empty
                    , metadataChoices       = Map.empty
                    , isSavingMerge         = False
                    , isSavingAsNew         = False
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    , activeConflictIdx     = Just zeroConflictIndex
                    , mergeViewTab          = MergeTabResolve
                    , compareBaseline       = MergeCompareOursVsTheirs
                    , previewBaseline       = MergePreviewVsServer
                    , previewDiffLineLimit  = defaultDiffLineLimit
                    }
                stMerge :: ClientState
                stMerge = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc) }
                    , ui     = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mergeSess)) }
                    }) baseAuth
                mergeHtml :: Text
                mergeHtml = renderClientHtml2 stMerge
            mergeHtml `shouldSatisfy` Txt.isInfixOf "tt-merge-inline-ours"
            mergeHtml `shouldSatisfy` Txt.isInfixOf "tt-merge-inline-theirs"

        it "covers auto-close invariants, metadata-only/no-change states, expand/mode/context guards, RevTabCompare HTML, merge fallback, and modal mutual exclusion" $ do
            baseAuth <- mkAuthenticatedState
            ownerUid <- maybe (fail "missing authenticated user id") pure (currentUserId baseAuth)
            doc1 <- mkSampleDocument "doc-m53-edge-1" "エッジ検証"
            doc2 <- mkSampleDocument "doc-m53-edge-2" "別文書"
            rev1 <- expectRight (mkRevisionNumber 1)
            rev2 <- expectRight (mkRevisionNumber 2)
            revId1 <- expectRight (mkRevisionId "rev-m53-e1")
            revId2 <- expectRight (mkRevisionId "rev-m53-e2")
            hash1 <- expectRight (mkContentHash (Txt.replicate 64 "c"))
            hash2 <- expectRight (mkContentHash (Txt.replicate 64 "d"))
            let renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

            cmpCallsRef <- newIORef (0 :: Int)
            (env, _, _) <- mkMockClientEnv $ \ req -> do
                when (Txt.isInfixOf "/revisions/compare?" req.url) (modifyIORef' cmpCallsRef (+ 1))
                pure (Left ("unexpected request: " <> req.url))

            -- 1. Metadata-only change shows saveDiffBodyUnchanged, format/folder/tags rows, and enabled direct save
            let metaOnlyDraft :: EditorDraft
                metaOnlyDraft = EditorDraft
                    { titleInput  = toText doc1.title
                    , body        = doc1.body
                    , format      = FormatPlainText
                    , folderInput = "小説/第一章"
                    , tagsInput   = "短編, 推敲"
                    }
                stMetaDirty :: ClientState
                stMetaDirty = mapActiveEditor (\ ed -> ed { metaDirty = True })
                    (withEditorDocAndDraft doc1 metaOnlyDraft baseAuth)
            (stMetaModal, _) <- runActionQueue env [RevisionDiffAct OpenDiffBeforeSaveModal] stMetaDirty
            wsMetaModal <- expectWorkspace stMetaModal
            isDiffModalOpen stMetaModal `shouldBe` True
            diffBeforeSaveHasChanges wsMetaModal.transfer.diffBeforeSave `shouldBe` True
            let metaHtml :: Text
                metaHtml = renderHtml stMetaModal
            metaHtml `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.saveDiffBodyUnchanged
            metaHtml `shouldSatisfy` Txt.isInfixOf "小説/第一章"
            metaHtml `shouldSatisfy` Txt.isInfixOf "推敲, 短編"
            metaHtml `shouldSatisfy` Txt.isInfixOf (formatDocumentFormat jaMessages FormatPlainText)
            metaHtml `shouldSatisfy` Txt.isInfixOf "tt-save-diff-submit-btn"

            -- 2. Clean (no-change) modal shows saveDiffNoChanges and disables submit button
            let stClean :: ClientState
                stClean = withEditorDoc doc1 baseAuth
            (stCleanModal, _) <- runActionQueue env [RevisionDiffAct OpenDiffBeforeSaveModal] stClean
            wsCleanModal <- expectWorkspace stCleanModal
            isDiffModalOpen stCleanModal `shouldBe` True
            diffBeforeSaveHasChanges wsCleanModal.transfer.diffBeforeSave `shouldBe` False
            let cleanHtml :: Text
                cleanHtml = renderHtml stCleanModal
            cleanHtml `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.saveDiffNoChanges

            -- 3. SetDiffBeforeSaveContext normalizes negative context, SetDiffDisplayMode switches mode, and ExpandDiffBeforeSave expands incrementally & to maxBound
            (stExpanded, _) <- runActionQueue env
                [ RevisionDiffAct (SetDiffBeforeSaveContext (SaveDiffContextLines (-5)))
                , RevisionDiffAct (SetDiffDisplayMode DiffModeSideBySide)
                , RevisionDiffAct (ExpandDiffBeforeSave False)
                ]
                stMetaModal
            wsExpanded <- expectWorkspace stExpanded
            wsExpanded.transfer.diffBeforeSave.saveDiffLineLimit `shouldBe` defaultDiffLineLimit * 2
            wsExpanded.transfer.diffViewMode `shouldBe` DiffModeSideBySide
            wsExpanded.transfer.diffBeforeSave.saveDiffContext `shouldBe` SaveDiffContextLines 0
            (stExpandAll, _) <- runActionQueue env [RevisionDiffAct (ExpandDiffBeforeSave True)] stExpanded
            wsExpandAll <- expectWorkspace stExpandAll
            wsExpandAll.transfer.diffBeforeSave.saveDiffLineLimit `shouldBe` maxBound

            -- 4. Modal mutual exclusion via hasBlockingModalOpen
            let stOtherModal :: ClientState
                stOtherModal = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalSettings SettingsTabAbout) } }) stMetaDirty
            (stBlockedOpen, _) <- runActionQueue env [RevisionDiffAct OpenDiffBeforeSaveModal] stOtherModal
            isDiffModalOpen stBlockedOpen `shouldBe` False
            (stBlockedBackup, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal] stMetaModal
            isBackupModalOpen stBlockedBackup `shouldBe` False

            -- 5. Auto-close invariants across doc switch, trash, background sync rev bump, offline rollback, draft restore/discard, logout
            let stAfterDocSwitch :: ClientState
                stAfterDocSwitch = applyDocumentLoaded jaMessages doc2.id (Right doc2) (withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just doc2.id } }) stMetaModal)
            isDiffModalOpen stAfterDocSwitch `shouldBe` False

            let stAfterTrash :: ClientState
                stAfterTrash = applyDocumentSoftDeleted jaMessages doc1.id (Right (withDocDeletedAt (Just sampleLaterUtcTime) doc1)) stMetaModal
            isDiffModalOpen stAfterTrash `shouldBe` False

            (stAfterSyncRev, _) <- runActionQueue env
                [DocumentsAct (SelectedDocumentRefreshed stCleanModal.device.authSessionSeq wsCleanModal.editor.selectedRefreshSeq doc1.id (Right (withDocRevision rev2 doc1)))]
                stCleanModal
            isDiffModalOpen stAfterSyncRev `shouldBe` False

            let stWithRollback :: ClientState
                stWithRollback = withWs (\ ws -> ws
                    { sync = ws.sync
                        { pendingSaveRollbacks = Map.singleton doc1.id (doc1, Nothing)
                        , pendingOfflineWrites = 1
                        }
                    }) stMetaModal
            (stAfterRollback, _) <- runActionQueue env
                [OfflineSyncAct (PendingSavePersisted stMetaModal.device.authSessionSeq doc1.id sampleLaterUtcTime (Left "quota") (Right ()))]
                stWithRollback
            isDiffModalOpen stAfterRollback `shouldBe` False

            let staleSd :: StoredDraft
                staleSd = StoredDraft
                    { docId         = doc1.id
                    , ownerId       = Just ownerUid
                    , titleInput    = "退避タイトル"
                    , body          = DocumentBody "退避本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
            (stAfterStaleApply, _) <- runActionQueue env [OfflineSyncAct ApplyStaleDraft] (withWs (\ ws -> ws { drafts = ws.drafts { staleDraftPrompt = Just staleSd } }) stMetaModal)
            isDiffModalOpen stAfterStaleApply `shouldBe` False

            (stAfterDiscard, _) <- runActionQueue env [OfflineSyncAct DiscardCurrentDraft] stMetaModal
            isDiffModalOpen stAfterDiscard `shouldBe` False

            let stAfterLogout :: ClientState
                stAfterLogout = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stMetaModal
            isDiffModalOpen stAfterLogout `shouldBe` False
            isUnauthenticatedSession stAfterLogout `shouldBe` True
            wsField (.transfer.diffViewMode) stAfterLogout `shouldBe` Nothing

            -- 6. RevTabCompare HTML, same-value context no-op, offline context guard, and stale compareRequestSeq guard
            let sum1 :: RevisionSummary
                sum1 = RevisionSummary revId1 doc1.id rev1 Nothing doc1.title FormatMarkdown hash1 sampleUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt
                sum2 :: RevisionSummary
                sum2 = RevisionSummary revId2 doc1.id rev2 (Just revId1) doc1.title FormatMarkdown hash2 sampleLaterUtcTime Nothing Nothing (clampNonNegativeInt 1) (clampNonNegativeInt 1)
                cmpDiff :: UnifiedDiff
                cmpDiff = generateUnifiedDiff "古い文章\n" "新しい文章\n"
                cmpResp :: RevisionCompareResponse
                cmpResp = RevisionCompareResponse doc1.id sum1 sum2 cmpDiff
                revDet2 :: RevisionDetail
                revDet2 = RevisionDetail sum2 (DocumentBody "新しい文章\n") cmpDiff
                stCmp :: ClientState
                stCmp = withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc1) }
                    , tools  = ws.tools
                        { revisionHistory = emptyRevisionHistoryState
                        { isOpen            = True
                        , documentId        = Just doc1.id
                        , revisions         = [sum2, sum1]
                        , totalRevisions    = 2
                        , selectedRevision  = Just rev2
                        , revisionDetail    = Just revDet2
                        , activeTab         = RevTabCompare
                        , compareFromRev    = Just rev1
                        , compareToRev      = Just rev2
                        , compareRequestSeq = mkReqSeq 5
                        , compareResult     = Just cmpResp
                        }
                        }
                    }) baseAuth
                cmpHtml :: Text
                cmpHtml = renderHtml stCmp
            cmpHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-context-select"
            cmpHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-mode-switch"
            cmpHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-gutter-old"

            -- Same-value context (3 -> 3) triggers 0 API calls; offline context change (3 -> 10) triggers 0 API calls
            (_stSameCtx, _) <- runActionQueue env [RevisionDiffAct (SetCompareContextLines 3)] stCmp
            (stOffCtx, _) <- runActionQueue env [RevisionDiffAct (SetCompareContextLines 10)] (withDev (\ d -> d { networkStatus = NetworkOffline }) stCmp)
            wsOffCtx <- expectWorkspace stOffCtx
            wsOffCtx.tools.revisionHistory.compareContextLines `shouldBe` 10
            cmpCalls <- readIORef cmpCallsRef
            cmpCalls `shouldBe` 0

            -- Stale compareRequestSeq response is ignored
            let staleResp :: RevisionCompareResponse
                staleResp = RevisionCompareResponse doc1.id sum1 sum2 emptyUnifiedDiff
            (stAfterStaleCmp, _) <- runActionQueue env [RevisionDiffAct (RevisionsCompared stCmp.device.authSessionSeq (mkReqSeq 4) doc1.id (Right staleResp))] stCmp
            wsAfterStaleCmp <- expectWorkspace stAfterStaleCmp
            wsAfterStaleCmp.tools.revisionHistory.compareResult `shouldBe` Just cmpResp

            -- 7. 3-way merge conflict rendering: empty side shows mergeEmptyBlockHint and fallback renders no <mark>
            let emptyAndFallbackOutcome :: MergeOutcome
                emptyAndFallbackOutcome = MergeOutcome
                    { regions =
                        [ MergeConflict (ConflictBlock zeroConflictIndex ["元の行\n"] [] ["サーバ追加\n"])
                        , MergeConflict (ConflictBlock (nextConflictIndex zeroConflictIndex) ["元\n"] ["ABCDEFGH\n"] ["12345678\n"])
                        ]
                    }
                fallbackLocal :: PendingSyncSave
                fallbackLocal = PendingSyncSave
                    { docId         = doc1.id
                    , ownerId       = ownerUid
                    , title         = doc1.title
                    , body          = DocumentBody "ABCDEFGH\n"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = rev1
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                fallbackSess :: MergeSession
                fallbackSess = MergeSession
                    { docId                 = doc1.id
                    , baseRevision          = rev1
                    , baseTitle             = doc1.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = withDocRevision rev2 doc1
                    , localSave             = fallbackLocal
                    , baseBody              = DocumentBody "元\n"
                    , mergeOutcome          = emptyAndFallbackOutcome
                    , choices               = Map.empty
                    , metadataChoices       = Map.empty
                    , isSavingMerge         = False
                    , isSavingAsNew         = False
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    , activeConflictIdx     = Just zeroConflictIndex
                    , mergeViewTab          = MergeTabResolve
                    , compareBaseline       = MergeCompareOursVsTheirs
                    , previewBaseline       = MergePreviewVsServer
                    , previewDiffLineLimit  = defaultDiffLineLimit
                    }
                fallbackMergeHtml :: Text
                fallbackMergeHtml = renderHtml (withWs (\ ws -> ws
                    { editor = ws.editor { activeEditor = Just (mkCleanActiveEditor doc1) }
                    , ui     = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady fallbackSess)) }
                    }) baseAuth)
            fallbackMergeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.mergeEmptyBlockHint
            fallbackMergeHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-merge-inline-ours")
            fallbackMergeHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-merge-inline-theirs")


    describe "M68 Phase 1: Revision notes, snapshot labels, history filter/search, draft diff, custom context, fork, copy/export" $ do
        it "builds filtered revision list, single-revision context, and metadata update HTTP requests" $ do
            docId <- expectRight (mkDocumentId "doc-m68-api")
            rev2  <- expectRight (mkRevisionNumber 2)
            csrf  <- mkSampleCsrfToken
            noteV <- expectRight (mkRevisionNote "初稿メモ")
            lblV  <- expectRight (mkSnapshotLabel "v1.0")

            let reqList :: HttpRequest
                reqList = buildListRevisionsRequestWithFilter defaultApiBaseUrl docId True (Just "初稿") Nothing Nothing Nothing
            reqList.url `shouldSatisfy` Txt.isInfixOf "named_only=true"
            reqList.url `shouldSatisfy` Txt.isInfixOf "q="

            revCur <- expectRight (mkListCursor "rev_cur_abc")
            limV   <- expectRight (mkListLimit 25)
            offV   <- expectRight (mkListOffset 50)
            let reqCur :: HttpRequest
                reqCur = buildListRevisionsRequestWithFilter defaultApiBaseUrl docId True (Just "初稿") (Just limV) (Just offV) (Just revCur)
            reqCur.url `shouldSatisfy` Txt.isInfixOf "cursor=rev_cur_abc"
            reqCur.url `shouldNotSatisfy` Txt.isInfixOf "offset="

            let reqDefaultCtx :: HttpRequest
                reqDefaultCtx = buildGetRevisionRequestWithContext defaultApiBaseUrl docId rev2 Nothing
                reqCustomCtx :: HttpRequest
                reqCustomCtx = buildGetRevisionRequestWithContext defaultApiBaseUrl docId rev2 (Just 10)
            reqDefaultCtx.url `shouldBe` "/api/documents/doc-m68-api/revisions/2"
            reqCustomCtx.url `shouldBe` "/api/documents/doc-m68-api/revisions/2?context=10"

            let reqMeta :: HttpRequest
                reqMeta = buildUpdateRevisionMetadataRequest defaultApiBaseUrl csrf docId rev2 UpdateRevisionMetadataRequest
                    { note          = Just noteV
                    , snapshotLabel = Just lblV
                    }
            reqMeta.method `shouldBe` MethodPut
            reqMeta.url `shouldBe` "/api/documents/doc-m68-api/revisions/2/metadata"
            lookup csrfHeaderName reqMeta.headers `shouldBe` Just (toText csrf)

        it "preserves revisionNote and snapshotLabel across Diff-before-Save online/offline save and PendingSyncSave coalescing" $ do
            doc0 <- mkSampleDocument "doc-m68-save" "本文タイトル"
            authBase <- mkAuthenticatedState
            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    (withEditorDocAndDraft doc0 (withDraftBody (DocumentBody "# 見出し\n本文\n加筆行") (draftFromDocument doc0)) authBase)
            (envOnline, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-save" req.url
                    then do
                        let savedDoc :: Document
                            savedDoc = withDocRevision (nextRevisionNumber doc0.revision) (withDocBody (DocumentBody "# 見出し\n本文\n加筆行") doc0)
                        pure (Right (mkHttpResponse 200 (encodeStrict savedDoc)))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))

            -- Open Diff-before-Save -> reject control char in note -> fix note & label -> context switch preserves both -> save forwards them
            (stModal, _) <- runActionQueue envOnline
                [ RevisionDiffAct OpenDiffBeforeSaveModal
                , RevisionDiffAct (SetDiffBeforeSaveNote "bad\nnote")
                ]
                stDirty
            wsModal <- expectWorkspace stModal
            isDiffModalOpen stModal `shouldBe` True
            wsModal.transfer.diffBeforeSave.saveDiffContentChanged `shouldBe` True
            wsModal.transfer.diffBeforeSave.saveDiffValidation `shouldBe` Just (RevisionValError RevisionNoteContainsControlChar)

            (stReady, _) <- runActionQueue envOnline
                [ RevisionDiffAct (SetDiffBeforeSaveNote "章末を加筆")
                , RevisionDiffAct (SetDiffBeforeSaveLabel "第二稿")
                , RevisionDiffAct (SetDiffBeforeSaveContext (SaveDiffContextLines 5))
                ]
                stModal
            wsReady <- expectWorkspace stReady
            wsReady.transfer.diffBeforeSave.saveDiffNoteInput `shouldBe` "章末を加筆"
            wsReady.transfer.diffBeforeSave.saveDiffLabelInput `shouldBe` "第二稿"
            wsReady.transfer.diffBeforeSave.saveDiffValidation `shouldBe` Nothing

            (stSaved, _) <- runActionQueue envOnline [RevisionDiffAct SaveFromDiffBeforeSave] stReady
            isDiffModalOpen stSaved `shouldBe` False
            reqs <- readIORef reqRef
            let putBodies :: [UpdateDocumentRequest]
                putBodies =
                    [ uReq
                    | r <- reqs
                    , r.method == MethodPut
                    , Just rawB <- [r.body]
                    , Just uReq <- [Aeson.decodeStrict' rawB]
                    ]
            case putBodies of
                [uReq] -> do
                    fmap toText uReq.revisionNote `shouldBe` Just "章末を加筆"
                    fmap toText uReq.snapshotLabel `shouldBe` Just "第二稿"
                _ -> expectationFailure ("Expected 1 PUT UpdateDocumentRequest, got: " <> show (length putBodies))

            -- Offline save from Diff-before-Save stores revisionNote & snapshotLabel on PendingSyncSave
            let stOffline :: ClientState
                stOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) stDirty
            (stOffSaved, _) <- runActionQueue envOnline
                [ RevisionDiffAct OpenDiffBeforeSaveModal
                , RevisionDiffAct (SetDiffBeforeSaveNote "オフラインメモ")
                , RevisionDiffAct (SetDiffBeforeSaveLabel "移動中版")
                , RevisionDiffAct SaveFromDiffBeforeSave
                ]
                stOffline
            wsOffSaved <- expectWorkspace stOffSaved
            case Map.lookup doc0.id wsOffSaved.sync.pendingSaves of
                Nothing -> expectationFailure "Expected offline save to enqueue PendingSyncSave"
                Just ps -> do
                    fmap toText ps.revisionNote `shouldBe` Just "オフラインメモ"
                    fmap toText ps.snapshotLabel `shouldBe` Just "移動中版"
                    let syncReq :: UpdateDocumentRequest
                        syncReq = buildSyncUpdateRequest ps
                    fmap toText syncReq.revisionNote `shouldBe` Just "オフラインメモ"
                    fmap toText syncReq.snapshotLabel `shouldBe` Just "移動中版"

                    -- PendingSyncSave coalescing preserves existing note/label when follow-up save omits them, and overrides when provided
                    let followNoMeta :: PendingSyncSave
                        followNoMeta = PendingSyncSave
                            { docId         = ps.docId
                            , ownerId       = ps.ownerId
                            , title         = ps.title
                            , body          = DocumentBody "# 見出し\n本文\n加筆行2"
                            , format        = ps.format
                            , folder        = ps.folder
                            , tags          = ps.tags
                            , isPinned      = ps.isPinned
                            , baseRevision  = ps.baseRevision
                            , baseUpdatedAt = ps.baseUpdatedAt
                            , baseMetadata  = ps.baseMetadata
                            , isLocalCreate = ps.isLocalCreate
                            , queuedAt      = ps.queuedAt
                            , revisionNote  = Nothing
                            , snapshotLabel = Nothing
                            }
                        coalescedKeep :: Map.Map DocumentId PendingSyncSave
                        coalescedKeep = enqueuePendingSave followNoMeta wsOffSaved.sync.pendingSaves
                    fmap (.revisionNote) (Map.lookup doc0.id coalescedKeep) `shouldBe` Just ps.revisionNote
                    fmap (.snapshotLabel) (Map.lookup doc0.id coalescedKeep) `shouldBe` Just ps.snapshotLabel

                    newNoteV <- expectRight (mkRevisionNote "上書きメモ")
                    newLblV  <- expectRight (mkSnapshotLabel "改訂版")
                    let followWithMeta :: PendingSyncSave
                        followWithMeta = PendingSyncSave
                            { docId         = ps.docId
                            , ownerId       = ps.ownerId
                            , title         = ps.title
                            , body          = DocumentBody "# 見出し\n本文\n加筆行3"
                            , format        = ps.format
                            , folder        = ps.folder
                            , tags          = ps.tags
                            , isPinned      = ps.isPinned
                            , baseRevision  = ps.baseRevision
                            , baseUpdatedAt = ps.baseUpdatedAt
                            , baseMetadata  = ps.baseMetadata
                            , isLocalCreate = ps.isLocalCreate
                            , queuedAt      = ps.queuedAt
                            , revisionNote  = Just newNoteV
                            , snapshotLabel = Just newLblV
                            }
                        coalescedOverride :: Map.Map DocumentId PendingSyncSave
                        coalescedOverride = enqueuePendingSave followWithMeta coalescedKeep
                    fmap (.revisionNote) (Map.lookup doc0.id coalescedOverride) `shouldBe` Just (Just newNoteV)
                    fmap (.snapshotLabel) (Map.lookup doc0.id coalescedOverride) `shouldBe` Just (Just newLblV)

            -- Online Diff-before-Save preserves revisionNote & snapshotLabel on network error (queued offline) and 409 Conflict (stashed conflict)
            (envNetFail, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline network"))
            (stNetQueued, _) <- runActionQueue envNetFail
                [ RevisionDiffAct OpenDiffBeforeSaveModal
                , RevisionDiffAct (SetDiffBeforeSaveNote "通信失敗メモ")
                , RevisionDiffAct (SetDiffBeforeSaveLabel "退避版")
                , RevisionDiffAct SaveFromDiffBeforeSave
                ]
                stDirty
            wsNetQueued <- expectWorkspace stNetQueued
            case Map.lookup doc0.id wsNetQueued.sync.pendingSaves of
                Nothing -> expectationFailure "Expected network failure during online Diff-before-Save to queue PendingSyncSave"
                Just psNet -> do
                    fmap toText psNet.revisionNote `shouldBe` Just "通信失敗メモ"
                    fmap toText psNet.snapshotLabel `shouldBe` Just "退避版"

            (envConflict, _, _) <- mkMockClientEnv (\ req ->
                if req.method == MethodPut
                    then pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"stale\"}"))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse))))
            (stConflicted, _) <- runActionQueue envConflict
                [ RevisionDiffAct OpenDiffBeforeSaveModal
                , RevisionDiffAct (SetDiffBeforeSaveNote "競合メモ")
                , RevisionDiffAct (SetDiffBeforeSaveLabel "競合版")
                , RevisionDiffAct SaveFromDiffBeforeSave
                ]
                stDirty
            wsConflicted <- expectWorkspace stConflicted
            case Map.lookup doc0.id wsConflicted.sync.syncConflicts of
                Nothing -> expectationFailure "Expected 409 conflict during online Diff-before-Save to stash SyncConflict"
                Just sc -> do
                    fmap toText sc.localSave.revisionNote `shouldBe` Just "競合メモ"
                    fmap toText sc.localSave.snapshotLabel `shouldBe` Just "競合版"

            -- Metadata-only change sets saveDiffContentChanged = False and ignores note/label validation
            let stMetaOnly :: ClientState
                stMetaOnly = mapActiveEditor (\ ed -> ed { metaDirty = True })
                    (withEditorDocAndDraft doc0 (withDraftFolder "novel/ch1" (draftFromDocument doc0)) authBase)
            (stMetaModal, _) <- runActionQueue envOnline [RevisionDiffAct OpenDiffBeforeSaveModal] stMetaOnly
            wsMetaModal <- expectWorkspace stMetaModal
            wsMetaModal.transfer.diffBeforeSave.saveDiffContentChanged `shouldBe` False
            validateRevisionMetaInputs " メモ " " ラベル " `shouldSatisfy` (not . isLeftEither)

        it "handles revision history filtering, search, custom detail context, draft diff, inline metadata edit, fork, and copy/export" $ do
            docBase <- mkSampleDocument "doc-m68-hist" "物語本編"
            rev2    <- expectRight (mkRevisionNumber 2)
            let doc0 :: Document
                doc0 = withDocRevision rev2 (withDocBody (DocumentBody "line1\nline2-v2\nline3\n") docBase)
            revId1  <- expectRight (mkRevisionId "rev-m68-1")
            revId2  <- expectRight (mkRevisionId "rev-m68-2")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            note1   <- expectRight (mkRevisionNote "初版メモ")
            lbl1    <- expectRight (mkSnapshotLabel "初稿")
            let sum1 :: RevisionSummary
                sum1 = RevisionSummary
                    { id               = revId1
                    , documentId       = doc0.id
                    , revision         = initialRevisionNumber
                    , parentRevisionId = Nothing
                    , title            = doc0.title
                    , format           = FormatMarkdown
                    , contentHash      = hashVal
                    , createdAt        = sampleUtcTime
                    , note             = Just note1
                    , snapshotLabel    = Just lbl1
                    , addedLines       = clampNonNegativeInt 3
                    , removedLines     = zeroNonNegativeInt
                    }
                sum2 :: RevisionSummary
                sum2 = RevisionSummary
                    { id               = revId2
                    , documentId       = doc0.id
                    , revision         = rev2
                    , parentRevisionId = Just revId1
                    , title            = doc0.title
                    , format           = FormatMarkdown
                    , contentHash      = hashVal
                    , createdAt        = sampleLaterUtcTime
                    , note             = Nothing
                    , snapshotLabel    = Nothing
                    , addedLines       = clampNonNegativeInt 1
                    , removedLines     = clampNonNegativeInt 1
                    }
                det1 :: RevisionDetail
                det1 = RevisionDetail
                    { summary = sum1
                    , body    = DocumentBody "line1\nline2-v1\nline3\n"
                    , diff    = generateUnifiedDiff "" "line1\nline2-v1\nline3\n"
                    }
                det2 :: RevisionDetail
                det2 = RevisionDetail
                    { summary = sum2
                    , body    = doc0.body
                    , diff    = generateUnifiedDiff "line1\nline2-v1\nline3\n" "line1\nline2-v2\nline3\n"
                    }
            forkedDoc <- mkSampleDocument "doc-m68-forked" "物語本編 (r1 から複製)"
            (envFull, reqRef, _, _, _, exportsRef) <- mkFullMockClientEnv
                (\ req ->
                    if req.method == MethodGet && Txt.isInfixOf "/revisions/1" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict det1)))
                    else if req.method == MethodGet && Txt.isInfixOf "/revisions/2" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict det2)))
                    else if req.method == MethodGet && Txt.isInfixOf "/revisions" req.url
                        then do
                            let revs = if Txt.isInfixOf "named_only=true" req.url then [sum1] else [sum2, sum1]
                            pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse revs (clampNonNegativeInt (length revs)) Nothing))))
                    else if req.method == MethodPut && Txt.isSuffixOf "/revisions/1/metadata" req.url
                        then do
                            let updatedSum1 :: RevisionSummary
                                updatedSum1 = RevisionSummary
                                    { id               = sum1.id
                                    , documentId       = sum1.documentId
                                    , revision         = sum1.revision
                                    , parentRevisionId = sum1.parentRevisionId
                                    , title            = sum1.title
                                    , format           = sum1.format
                                    , contentHash      = sum1.contentHash
                                    , createdAt        = sum1.createdAt
                                    , note             = Nothing
                                    , snapshotLabel    = Nothing
                                    , addedLines       = sum1.addedLines
                                    , removedLines     = sum1.removedLines
                                    }
                            pure (Right (mkHttpResponse 200 (encodeStrict updatedSum1)))
                    else if req.method == MethodPost && Txt.isSuffixOf "/api/documents" req.url
                        then pure (Right (mkHttpResponse 201 (encodeStrict forkedDoc)))
                    else if req.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-hist" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict (withDocRevision (nextRevisionNumber doc0.revision) (withDocBody (DocumentBody "line1\nline2-draft\nline3\nline4\n") doc0)))))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            authBase <- mkAuthenticatedState
            let stOpen :: ClientState
                stOpen = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    (withEditorDocAndDraft doc0 (withDraftBody (DocumentBody "line1\nline2-draft\nline3\nline4\n") (draftFromDocument doc0)) authBase)

            -- 1. Open history -> Toggle named_only -> Search -> Clear
            (stHist, _) <- runActionQueue envFull [RevisionDiffAct ToggleRevisionHistory] stOpen
            wsHist <- expectWorkspace stHist
            length wsHist.tools.revisionHistory.revisions `shouldBe` 2

            (stNamed, _) <- runActionQueue envFull [RevisionDiffAct ToggleRevisionNamedOnly] stHist
            wsNamed <- expectWorkspace stNamed
            wsNamed.tools.revisionHistory.namedOnly `shouldBe` True
            map (.revision) wsNamed.tools.revisionHistory.revisions `shouldBe` [initialRevisionNumber]

            (stSearched, _) <- runActionQueue envFull
                [ RevisionDiffAct (SetRevisionSearchInput "初稿")
                , RevisionDiffAct SubmitRevisionSearch
                ]
                stNamed
            wsSearched <- expectWorkspace stSearched
            wsSearched.tools.revisionHistory.appliedSearchQuery `shouldBe` "初稿"

            -- 2. Custom context on single revision detail omits ?context= at 3 and sends ?context=10 at 10
            writeIORef reqRef []
            (stCtx10, _) <- runActionQueue envFull [RevisionDiffAct (SetRevisionDetailContextLines 10)] stSearched
            wsCtx10 <- expectWorkspace stCtx10
            wsCtx10.tools.revisionHistory.detailContextLines `shouldBe` 10
            ctxReqs <- readIORef reqRef
            any (\ r -> Txt.isInfixOf "/revisions/1?context=10" r.url) ctxReqs `shouldBe` True

            -- 3. Draft diff tab computes diff directly against unsaved editor draft without extra API call
            let (directParsed, directAdd, directRem) = computeRevisionDraftDiff (SaveDiffContextLines 3) det1.body (activeDraftOrEmpty stCtx10)
            directAdd `shouldBe` 2
            directRem `shouldBe` 1
            null directParsed.hunks `shouldBe` False

            (stDraftTab, _) <- runActionQueue envFull [RevisionDiffAct (SetRevisionDetailTab RevTabDraftDiff)] stCtx10
            wsDraftTab <- expectWorkspace stDraftTab
            wsDraftTab.tools.revisionHistory.activeTab `shouldBe` RevTabDraftDiff
            wsDraftTab.tools.revisionHistory.draftDiffAdded `shouldBe` 2
            wsDraftTab.tools.revisionHistory.draftDiffRemoved `shouldBe` 1

            (stDraftFull, _) <- runActionQueue envFull [RevisionDiffAct (SetRevisionDraftDiffContext SaveDiffContextFull), RevisionDiffAct RefreshRevisionDraftDiff] stDraftTab
            wsDraftFull <- expectWorkspace stDraftFull
            wsDraftFull.tools.revisionHistory.draftDiffContext `shouldBe` SaveDiffContextFull

            -- 4. Copy & Export revision body
            (stCopied, _) <- runActionQueue envFull [RevisionDiffAct CopyRevisionBody, RevisionDiffAct ExportRevisionBody] stDraftFull
            statusNoticeMessage stCopied `shouldSatisfy` isJust
            exportedSpecs <- readIORef exportsRef
            any (\ sp -> Txt.isInfixOf "_r1.md" sp.fileName) exportedSpecs `shouldBe` True

            -- 5. Inline edit revision metadata: clearing label while namedOnly=True drops item from filtered list
            (stMetaCleared, _) <- runActionQueue envFull
                [ RevisionDiffAct (StartEditRevisionMeta initialRevisionNumber)
                , RevisionDiffAct (SetEditRevisionNoteInput "")
                , RevisionDiffAct (SetEditRevisionLabelInput "")
                , RevisionDiffAct SaveRevisionMeta
                ]
                stCopied
            wsMetaCleared <- expectWorkspace stMetaCleared
            wsMetaCleared.tools.revisionHistory.editingMetaRev `shouldBe` Nothing
            wsMetaCleared.tools.revisionHistory.revisions `shouldBe` []
            wsMetaCleared.tools.revisionHistory.totalRevisions `shouldBe` 0
            fmap (.snapshotLabel) wsMetaCleared.tools.revisionHistory.revisionDetail `shouldBe` Just Nothing

            -- 6. Clear filter restores full list; Fork guards unsaved edits via NavForkFromRevision (both Discard and Save flows)
            (stCleared, _) <- runActionQueue envFull [RevisionDiffAct ClearRevisionSearch, RevisionDiffAct (SelectRevision initialRevisionNumber)] stMetaCleared
            wsCleared <- expectWorkspace stCleared
            wsCleared.tools.revisionHistory.namedOnly `shouldBe` False
            wsCleared.tools.revisionHistory.appliedSearchQuery `shouldBe` ""

            forkReq <- expectRight (buildForkDocumentRequest "無題" " (r" " から複製)" " から複製" doc0 det1)
            toText forkReq.title `shouldBe` "物語本編 (r1 から複製)"
            fmap toText forkReq.revisionNote `shouldBe` Just "r1 から複製"

            -- Dirty editor triggers NavForkFromRevision confirmation modal without issuing POST
            writeIORef reqRef []
            (stForkGuarded, _) <- runActionQueue envFull [RevisionDiffAct (ForkFromRevision initialRevisionNumber)] stCleared
            pendingNavigationMaybe stForkGuarded `shouldBe` Just (NavForkFromRevision doc0.id det1)
            guardedReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/api/documents" r.url) guardedReqs `shouldBe` False

            -- ConfirmDiscardNavigation proceeds to fork and opens new document
            (stForkedDiscard, _) <- runActionQueue envFull [DocumentsAct ConfirmDiscardNavigation] stForkGuarded
            wsForkedDiscard <- expectWorkspace stForkedDiscard
            selectedDocId stForkedDiscard `shouldBe` Just forkedDoc.id
            wsForkedDiscard.tools.revisionHistory.isOpen `shouldBe` False
            statusNoticeMessage stForkedDiscard `shouldBe` Just jaMessages.diffUi.noticeRevisionForked

            -- ConfirmSaveAndNavigate saves dirty doc first (PUT), then forks (POST)
            writeIORef reqRef []
            (stForkedSave, _) <- runActionQueue envFull [DocumentsAct ConfirmSaveAndNavigate] stForkGuarded
            selectedDocId stForkedSave `shouldBe` Just forkedDoc.id
            saveForkReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-hist" r.url) saveForkReqs `shouldBe` True
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/api/documents" r.url) saveForkReqs `shouldBe` True

        it "supports M93 Phase 2 past revision pruning modal (dry-run preview, named snapshot warning, custom keep validation, history & settings return flows)" $ do
            docBase <- mkSampleDocument "doc-m93-prune-ui" "大容量履歴文書"
            let docId :: DocumentId
                docId = docBase.id
            r5 <- expectRight (mkRevisionNumber 5)
            r3 <- expectRight (mkRevisionNumber 3)
            k1 <- expectRight (mkPruneKeepLatest 1)
            k3 <- expectRight (mkPruneKeepLatest 3)
            pos1 <- expectRight (mkPositiveInt 1)
            pos3 <- expectRight (mkPositiveInt 3)
            pos5 <- expectRight (mkPositiveInt 5)
            csrf <- expectRight (mkCsrfToken "csrf-token-0123456789abcdef0123456789abcdef")

            -- 1. Verify API request builder
            let sampleReq :: PruneRevisionsRequest
                sampleReq = PruneRevisionsRequest
                    { target       = PruneKeepLatest k1
                    , baseRevision = Just r5
                    , dryRun       = True
                    }
                builtReq :: HttpRequest
                builtReq = buildPruneDocumentRevisionsRequest defaultApiBaseUrl csrf docId sampleReq
            builtReq.method `shouldBe` MethodPost
            builtReq.url `shouldBe` "/api/documents/doc-m93-prune-ui/revisions/prune"
            lookup csrfHeaderName builtReq.headers `shouldBe` Just (toText csrf)

            let doc5 :: Document
                doc5 = withDocRevision r5 docBase
                mkPruneResp :: Int -> PositiveInt -> RevisionNumber -> Int -> Bool -> PruneRevisionsResponse
                mkPruneResp delCnt remCnt oldestR namedCnt isDry = PruneRevisionsResponse
                    { documentId                = docId
                    , deletedCount              = clampNonNegativeInt delCnt
                    , remainingCount            = remCnt
                    , freedBytes                = clampNonNegativeInt64 (fromIntegral delCnt * 2048)
                    , deletedNamedSnapshotCount = clampNonNegativeInt namedCnt
                    , oldestRemainingRevision   = oldestR
                    , currentRevision           = r5
                    , storageBytes              = clampNonNegativeInt64 4096
                    , dryRun                    = isDry
                    }

            reqRef <- newIORef ([] :: [HttpRequest])
            let transport :: HttpRequest -> IO (Either Text HttpResponse)
                transport req = do
                    modifyIORef' reqRef (<> [req])
                    if req.method == MethodPost && Txt.isSuffixOf "/revisions/prune" req.url
                        then case req.body >>= Aeson.decodeStrict' :: Maybe PruneRevisionsRequest of
                            Just pReq ->
                                let resp = case pReq.target of
                                        PruneKeepLatest n | n == k1 ->
                                            mkPruneResp 4 pos1 r5 2 pReq.dryRun
                                        PruneKeepLatest n | n == k3 ->
                                            mkPruneResp 2 pos3 r3 1 pReq.dryRun
                                        PruneKeepLatest _ ->
                                            mkPruneResp 0 pos5 initialRevisionNumber 0 pReq.dryRun
                                        PruneBeforeRevision _ ->
                                            mkPruneResp 2 pos3 r3 1 pReq.dryRun
                                in  pure (Right (mkHttpResponse 200 (encodeStrict resp)))
                            Nothing ->
                                pure (Right (mkHttpResponse 400 "{\"error\":\"validation_error\",\"message\":\"bad\"}"))
                        else if Txt.isInfixOf "/revisions" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [] (clampNonNegativeInt 0) Nothing))))
                        else if Txt.isInfixOf "/api/me/storage-usage/documents" req.url
                            then pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0,\"total_storage_bytes\":0}"))
                        else if Txt.isInfixOf "/api/me/storage-usage" req.url
                            then pure (Right (mkHttpResponse 200 "{\"active_documents\":1,\"trashed_documents\":0,\"active_bytes\":4096,\"trashed_bytes\":0,\"preferences_bytes\":0,\"templates_bytes\":0,\"total_bytes\":4096,\"max_documents_per_user\":5000,\"max_revisions_per_document\":5000,\"max_total_storage_bytes_per_user\":268435456,\"trash_retention_days\":null}"))
                        else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))

            (env, _, _) <- mkMockClientEnv transport
            authSt <- mkAuthenticatedState
            let stBase :: ClientState
                stBase = withWs
                    (\ w -> w
                        { tools = w.tools
                            { revisionHistory = emptyRevisionHistoryState
                                { isOpen     = True
                                , documentId = Just docId
                                }
                            }
                        }
                    )
                    (withEditorDocAndDraft doc5 (draftFromDocument doc5) authSt)

            -- 2. Open modal from History panel -> triggers dry_run preview & renders named snapshot warning
            (stOpened, _) <- runActionQueue env
                [ RevisionDiffAct (OpenPruneRevisionsModal docId "大容量履歴文書" r5 PruneFromHistory (PruneModeKeepLatest 1))
                ]
                stBase
            psOpened <- case pruneRevisionsModalMaybe stOpened of
                Just ps -> pure ps
                Nothing -> expectationFailure "Expected ModalPruneRevisions to be open" >> fail "unreachable"
            fmap (.deletedCount) (asyncReadyMaybe psOpened.preview) `shouldBe` Just (clampNonNegativeInt 4)
            fmap (.deletedNamedSnapshotCount) (asyncReadyMaybe psOpened.preview) `shouldBe` Just (clampNonNegativeInt 2)
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpened (viewClient jaMessages stOpened)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "名前付きスナップショット"
            resolveEscapeModalAction stOpened `shouldBe` Just (RevisionDiffAct ClosePruneRevisionsModal)

            -- 3. Invalid custom keep count sets inputError without firing request; valid custom count=3 updates preview
            writeIORef reqRef []
            (stInvalidKeep, _) <- runActionQueue env
                [ RevisionDiffAct (SetPruneCustomKeepInput "0")
                , RevisionDiffAct ApplyPruneCustomKeep
                ]
                stOpened
            fmap (.inputError) (pruneRevisionsModalMaybe stInvalidKeep) `shouldBe` Just (Just jaMessages.diffUi.pruneCustomKeepInvalid)
            reqsAfterInvalid <- readIORef reqRef
            reqsAfterInvalid `shouldBe` []

            (stKeep3, _) <- runActionQueue env
                [ RevisionDiffAct (SetPruneCustomKeepInput "3")
                , RevisionDiffAct ApplyPruneCustomKeep
                ]
                stInvalidKeep
            psKeep3 <- case pruneRevisionsModalMaybe stKeep3 of
                Just ps -> pure ps
                Nothing -> expectationFailure "Expected ModalPruneRevisions open after custom keep" >> fail "unreachable"
            psKeep3.mode `shouldBe` PruneModeKeepLatest 3
            fmap (.remainingCount) (asyncReadyMaybe psKeep3.preview) `shouldBe` Just pos3

            -- 4. When preview has 0 deletions (keep_latest=20), ConfirmPruneRevisions is a safe no-op
            (stZero, _) <- runActionQueue env [RevisionDiffAct (SelectPruneRevisionsMode (PruneModeKeepLatest 20))] stKeep3
            writeIORef reqRef []
            (stZeroConfirm, _) <- runActionQueue env [RevisionDiffAct ConfirmPruneRevisions] stZero
            reqsZero <- readIORef reqRef
            reqsZero `shouldBe` []
            pruneRevisionsModalMaybe stZeroConfirm `shouldSatisfy` isJust

            -- 5. Confirm prune from History panel -> executes dry_run=false, closes modal, shows notice, reloads history
            writeIORef reqRef []
            (stPruned, _) <- runActionQueue env [RevisionDiffAct ConfirmPruneRevisions] stKeep3
            pruneRevisionsModalMaybe stPruned `shouldBe` Nothing
            statusNoticeMessage stPruned `shouldSatisfy` maybe False (Txt.isInfixOf "過去リビジョン 2 版を削除")
            reqsPruned <- readIORef reqRef
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/revisions/prune" r.url) reqsPruned `shouldBe` True
            any (\ r -> r.method == MethodGet && (Txt.isSuffixOf "/revisions" r.url || Txt.isInfixOf "/revisions?" r.url)) reqsPruned `shouldBe` True

            -- 6. Open from Account Settings -> closing returns to SettingsTabAccount, confirming returns & refreshes storage usage
            let stFromSettings :: ClientState
                stFromSettings = withWs
                    (\ w -> w
                        { ui      = w.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                        , account = w.account
                            { accountSettings = w.account.accountSettings
                                { docStorageUsageOpen = True
                                }
                            }
                        }
                    )
                    stBase
            (stAccOpen, _) <- runActionQueue env
                [ RevisionDiffAct (OpenPruneRevisionsModal docId "大容量履歴文書" r5 PruneFromAccountSettings (PruneModeKeepLatest 1))
                ]
                stFromSettings
            (stAccClosed, _) <- runActionQueue env [RevisionDiffAct ClosePruneRevisionsModal] stAccOpen
            settingsModalTabMaybe stAccClosed `shouldBe` Just SettingsTabAccount

            writeIORef reqRef []
            (stAccPruned, _) <- runActionQueue env [RevisionDiffAct ConfirmPruneRevisions] stAccOpen
            settingsModalTabMaybe stAccPruned `shouldBe` Just SettingsTabAccount
            reqsAcc <- readIORef reqRef
            any (\ r -> r.method == MethodGet && Txt.isSuffixOf "/api/me/storage-usage" r.url) reqsAcc `shouldBe` True
            any (\ r -> r.method == MethodGet && Txt.isInfixOf "/api/me/storage-usage/documents" r.url) reqsAcc `shouldBe` True

            -- 7. Safety guards: stale AsyncLoading/AsyncError previews cannot confirm, outdated ReqSeq is ignored,
            --    isExecuting blocks Escape/Close, execution failure resets isExecuting, and SWR blocks actions
            let staleResp :: PruneRevisionsResponse
                staleResp = mkPruneResp 4 pos1 r5 2 True
                stLoadingWithOld :: ClientState
                stLoadingWithOld = mapPruneRevisionsModal (\ cur -> cur { preview = AsyncLoading (Just staleResp) }) stKeep3
                stErrorWithOld :: ClientState
                stErrorWithOld = mapPruneRevisionsModal (\ cur -> cur { preview = AsyncError "preview failed" (Just staleResp) }) stKeep3
            writeIORef reqRef []
            (stAfterLoadConfirm, _) <- runActionQueue env [RevisionDiffAct ConfirmPruneRevisions] stLoadingWithOld
            (stAfterErrConfirm, _) <- runActionQueue env [RevisionDiffAct ConfirmPruneRevisions] stErrorWithOld
            reqsBlocked <- readIORef reqRef
            reqsBlocked `shouldBe` []
            fmap (.isExecuting) (pruneRevisionsModalMaybe stAfterLoadConfirm) `shouldBe` Just False
            fmap (.isExecuting) (pruneRevisionsModalMaybe stAfterErrConfirm) `shouldBe` Just False
            let errModalHtml :: Text
                errModalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stErrorWithOld (viewClient jaMessages stErrorWithOld)))
                confirmBtnTag :: Text
                confirmBtnTag = Txt.takeWhile (/= '>') (snd (Txt.breakOn "tt-prune-confirm-btn" errModalHtml))
            confirmBtnTag `shouldSatisfy` Txt.isInfixOf "disabled"

            -- Stale ReqSeq preview response is rejected
            (stAfterStaleSeq, _) <- runActionQueue env
                [ RevisionDiffAct (PruneRevisionsPreviewLoaded stKeep3.device.authSessionSeq initialReqSeq docId (Right staleResp))
                ]
                stKeep3
            fmap (.remainingCount) (pruneRevisionsModalMaybe stAfterStaleSeq >>= asyncFreshMaybe . (.preview)) `shouldBe` Just pos3

            -- Executing state blocks Escape and ClosePruneRevisionsModal; failure resets isExecuting and sets executeError
            let stExecuting :: ClientState
                stExecuting = mapPruneRevisionsModal (\ cur -> cur { isExecuting = True }) stKeep3
            resolveEscapeModalAction stExecuting `shouldBe` Nothing
            (stAfterCloseBusy, _) <- runActionQueue env [RevisionDiffAct ClosePruneRevisionsModal] stExecuting
            pruneRevisionsModalMaybe stAfterCloseBusy `shouldSatisfy` isJust
            let conflictErr :: ApiClientError
                conflictErr = ClientApiError 409 (mkApiError ErrConflict "revision conflict" Nothing)
            (stAfterExecFail, _) <- runActionQueue env
                [ RevisionDiffAct (PruneRevisionsCompleted stExecuting.device.authSessionSeq docId (Left conflictErr))
                ]
                stExecuting
            fmap (.isExecuting) (pruneRevisionsModalMaybe stAfterExecFail) `shouldBe` Just False
            fmap (.executeError) (pruneRevisionsModalMaybe stAfterExecFail) `shouldSatisfy` maybe False isJust

            -- SWR pending blocks SelectPruneRevisionsMode and ConfirmPruneRevisions
            let stSwr :: ClientState
                stSwr = case stKeep3.session of
                    SessionWorkspace (ModeOnline sess) ws ->
                        stKeep3 { session = SessionWorkspace (ModeOnlineRevalidating sess docId) ws }
                    _ -> stKeep3
            writeIORef reqRef []
            (stAfterSwr, _) <- runActionQueue env
                [ RevisionDiffAct (SelectPruneRevisionsMode (PruneModeKeepLatest 1))
                , RevisionDiffAct ConfirmPruneRevisions
                ]
                stSwr
            reqsSwr <- readIORef reqRef
            reqsSwr `shouldBe` []
            fmap (.mode) (pruneRevisionsModalMaybe stAfterSwr) `shouldBe` Just (PruneModeKeepLatest 3)

