{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | ドラフト自動退避・オフライン同期・複数端末設定同期・ドラフトセンター・アイドル自動保存テスト。
module OfflineSyncSpec
    ( spec
    ) where

import           Control.Monad                        (forM_)
import qualified Data.Aeson                           as Aeson
import           Data.ByteString                      (ByteString)
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (isJust)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Data.Time.Clock                      (addUTCTime)
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , buildGetUserPreferencesRequest
    , buildListUserCursorPositionsRequest
    , buildUpdateUserPreferencesRequest
    , buildUpsertUserCursorPositionsRequest
    , csrfHeaderName
    , defaultApiBaseUrl
    , mkHttpResponse
    )
import           TamaTsuzura.Client.App
    ( BackupPlanCache(..)
    , BackupPlanSourceKey(..)
    , BackupZipModalState(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , DocTimestampsCache(..)
    , DraftReconcileResult(..)
    , EditorDraft(..)
    , FilterState(..)
    , InspectorTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , PreviewCacheState(..)
    , PrefsSyncStatus(..)
    , SettingsTab(..)
    , ShortcutEditorAction(..)
    , ViewCacheState(..)
    , MacroUiState(..)
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentSaved
    , applyDocumentsResult
    , applyDraftStorageEvent
    , applyDraftsLoaded
    , applyNetworkStatusChanged
    , applyOfflineStoreLoaded
    , buildRecoveryRequestFromStoredDraft
    , buildMergePreviewDiff
    , buildMergeSaveAsNewRequest
    , buildMergedPreviewText
    , collectDraftCenterStoredDrafts
    , countDraftCenterItems
    , currentUserId
    , defaultFilterState
    , setAutoDismissNotice
    , statusNoticeMessage
    , draftFromDocument
    , editorDraftFromStored
    , emptyAuthFormState
    , initialClientState
    , isCurrentDocumentDirty
    , shouldGuardUnload
    , defaultDiffLineLimit
    , maxPrefsConflictRetries
    , reconcileDocumentWithDraft
    , toStoredDraft
    , BulkExportState(..)
    , ActiveBatchJob(..)
    , BulkExportOnlineJob(..)
    , BulkExportOnlineStage(..)
    , BulkStreamTag
    , JsHandle
    , mkJsHandle
    , mkReqSeq
    , mkSessionSeq
    , ReqSeq
    , UserPrefsMutationTag
    , DraftCenterState(..)
    , WritingStatsState(..)
    , PrefsSyncState(..)
    , QuickPaletteState(..)
    , WorkspaceLoadState(..)
    , ExtensionRuntimeState(..)
    , OutlineState(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , BackupZipAction(..)
    , DocumentShareModalState(..)
    , DraftCenterMergeAction(..)
    , ShareAction(..)
    , AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.BackupZip         (ParsedBackupBundle(..), parseBackupBundleJson)
import           TamaTsuzura.Client.DraftStorage
    ( DraftStorageEvent(..)
    , DraftSyncState(..)
    , StoredDraft(..)
    , decodeDraftStorageEventJson
    , decodeStoredDraftListJson
    , encodeStoredDraftJson
    , encodeStoredDraftMetaJson
    , latestStoredDraft
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , PendingEditorBody(..)
    , computeTextStats
    , emptyEditorStats
    , emptyLocalCursorContinuity
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.FileTransfer
    ( ExportSpec(..)
    , FileImportError(..)
    , FilePickResult(..)
    , FileTransferClient(..)
    , ImportedFile(..)
    , encodeBulkExportDocWithRevisionsJson
    , encodeBulkExportFooter
    , encodeBulkExportHeader
    , encodeBulkExportHeaderWithOptions
    )
import           TamaTsuzura.Client.FolderTree        (FolderSelection(..))
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , MacroUiMessages(..)
    , PrefsSyncUiMessages(..)
    , UiMessages(..)
    , jaMessages
    )
import qualified TamaTsuzura.Client.OfflineSync       as OS
import           TamaTsuzura.Client.OfflineSync
    ( CachedAuthProfile(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , DocumentCursorPosition(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , ExtQuickBarMode(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , ThemeMode(..)
    , UserExtensionPrefs(..)
    , applySyncedDisplaySettings
    , buildConflictRecoveryRequest
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , computeSyncStatus
    , decodeIdleAutoSaveInterval
    , encodeIdleAutoSaveInterval
    , idleAutoSaveIntervalMs
    , decodeCachedAuthProfileJson
    , decodeCachedDocumentEnvelope
    , decodeCachedDocumentListJson
    , decodeDisplaySettingsJson
    , decodePendingSyncSaveListJson
    , decodeStoreWriteJson
    , decodeSyncConflictListJson
    , decodeTabSyncEventJson
    , defaultDeviceLayoutPrefs
    , defaultDisplaySettings
    , defaultSyncedDisplayPrefs
    , defaultUserExtensionPrefs
    , encodeCachedAuthProfileJson
    , encodeCachedDocumentJson
    , encodeCachedDocumentMetaJson
    , encodeDisplaySettingsJson
    , encodePendingSyncSaveJson
    , encodePendingSyncSaveMetaJson
    , encodeSyncConflictJson
    , encodeTabSyncEventJson
    , enqueuePendingSave
    , extractSyncedDisplaySettings
    , filterCachedDocumentsByFilter
    , isLocalDocumentId
    , isPermanentSyncError
    , mergeLoadedPendingSaves
    , mergeServerCursorPositions
    , mkLocalDocumentId
    , nextPendingSyncSave
    , nextPendingSyncSaveExcluding
    , noopOfflineStore
    , resetSyncedDisplayToBaseline
    , serverPayloadToUserExtensionPrefs
    , toCachedDocumentSummary
    , toSyncedCursorPosition
    , userExtensionPrefsToServerPayload
    )
import           TamaTsuzura.Client.PrefsTransfer
    ( MacroImportResult(..)
    , PrefsTransferError(..)
    , ShortcutImportResult(..)
    , buildMacrosExportFileName
    , buildMacrosExportSpec
    , buildShortcutsExportFileName
    , buildShortcutsExportSpec
    , formatPrefsTransferError
    , macrosTransferKind
    , maxPrefsTransferFileBytes
    , mergeImportedMacroStore
    , mergeImportedMacroStoreWithCount
    , parseMacrosImportJson
    , parseShortcutsImportJson
    , shortcutsTransferKind
    )
import qualified TamaTsuzura.Common.Preferences       as Prefs
import           TamaTsuzura.Client.Macro
    ( MacroMarkdownAction(..)
    , MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep(..)
    , MacroStore(..)
    , defaultMacroStore
    , findMacroSlot
    , maxMacroSlots
    , quickSlotId
    , upsertRecordedMacro
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , KeyChord(..)
    , KeyToken(..)
    , ShortcutId(..)
    , ShortcutOverride(..)
    , ShortcutPlatform(..)
    , ShortcutTarget(..)
    )
import           TamaTsuzura.Client.View              (viewClient)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , CreateDocumentRequest(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderFilter(..)
    , UpdateDocumentRequest(..)
    , emptyFolderListResponse
    , emptyTagListResponse
    , healthOk
    , mkDocumentListResponse
    , mkListCursor
    )
import           TamaTsuzura.Common.Auth              (AuthSessionResponse(..), UserId, UserProfile(..))
import           TamaTsuzura.Common.Diff              (emptyUnifiedDiff)
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , RevisionNumber
    , emptyDocumentTitle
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
import           TamaTsuzura.Common.Merge             (ConflictChoice(..), MergeOutcome(..), mergeThreeWay)
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , nextConflictIndex
    , zeroConflictIndex
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionListResponse(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.ExtensionApi             (CommandId(..), ExtensionId(..))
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
import           Test.QuickCheck
    ( Gen
    , arbitrary
    , chooseInt
    , elements
    , forAll
    , listOf
    , property
    , resize
    )
import           TestHelpers
    ( encodeStrict
    , mkOfflineTestFilter
    , setDisplayDevice
    , setWsCustomShortcuts
    , ActiveEditor(..)
    , ActiveMenu(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , DeviceState(..)
    , SessionState(..)
    , WorkspaceAuthMode(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsCursorState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , canEditorRedo
    , canEditorUndo
    , conflictMergeMaybe
    , expectWorkspace
    , hasPendingBody
    , isBackupModalOpen
    , isDraftCenterOpen
    , mapActiveEditor
    , modifyWorkspaceMode
    , selectedDocId
    , selectedDocumentMaybe
    , setActiveDraft
    , withDev
    , withEditorDoc
    , withEditorDocAndDraft
    , withWs
    , wsField
    , workspaceModeMaybe
    , confirmPermanentDeleteMaybe
    , confirmSoftDeleteMaybe
    , isMenuOpen
    , LruCache(..)
    , freshWorkspaceState
    , lruCacheFromList
    , lruCacheSingleton
    , lruKeys
    , lruLookup
    , lruMember
    , lruNull
    , lruResize
    , lruSize
    , maxInMemoryCachedDocs
    , maxMobileInMemoryCachedDocs
    , mkActiveSaveOp
    , mkTagsFilter
    , pendingNavigationMaybe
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
    , withFilterStatus
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , mkSampleAuthSession
    , mkAuthenticatedState
    , mkAuthenticatedStateFor
    , mkOfflineStateFor
    , mkUnauthenticatedState
    )

-- | ドラフト自動退避・オフライン同期・複数端末設定同期・ドラフトセンター・アイドル自動保存テスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.DraftStorage pure serialization and selection" $ do
        it "round-trips StoredDraft through JSON list payloads and selects latest draft deterministically" $ do
            doc1 <- mkSampleDocument "doc-d1" "一番目"
            doc2 <- mkSampleDocument "doc-d2" "二番目"
            uid  <- mkSampleUserId "user-alice"
            let sd1 :: StoredDraft
                sd1 = toStoredDraft uid doc1 (withDraftBody (DocumentBody "draft1") (draftFromDocument doc1)) sampleUtcTime

                sd2 :: StoredDraft
                sd2 = toStoredDraft uid doc2 (withDraftBody (DocumentBody "draft2") (draftFromDocument doc2)) sampleLaterUtcTime

                listJson :: Text
                listJson = "{\"ok\":true,\"drafts\":[" <> encodeStoredDraftJson sd1 <> "," <> encodeStoredDraftJson sd2 <> "]}"

                legacyJson :: Text
                legacyJson = "{\"ok\":true,\"drafts\":[{\"docId\":\"doc-d1\",\"titleInput\":\"一番目\",\"body\":\"old\",\"format\":\"markdown\",\"folderInput\":\"\",\"tagsInput\":\"\",\"baseUpdatedAt\":\"2026-11-20T09:30:00Z\",\"savedAt\":\"2026-11-20T09:30:00Z\"}]}"
            decodeStoredDraftListJson listJson `shouldBe` Right [sd1, sd2]
            case decodeStoredDraftListJson legacyJson of
                Right [legacySd] -> legacySd.ownerId `shouldBe` Nothing
                other            -> expectationFailure ("Expected legacy draft with Nothing ownerId, got: " <> show other)
            decodeStoredDraftListJson "{\"ok\":false,\"error\":\"QuotaExceededError\"}"
                `shouldBe` Left "QuotaExceededError"
            decodeStoredDraftListJson "{broken" `shouldSatisfy` isLeftEither
            latestStoredDraft [] `shouldBe` Nothing
            latestStoredDraft [sd1, sd2] `shouldBe` Just sd2
            let sd1SameTime :: StoredDraft
                sd1SameTime = sd1 { savedAt = sampleLaterUtcTime }
            latestStoredDraft [sd1SameTime, sd2] `shouldBe` Just sd2
            latestStoredDraft [sd2, sd1SameTime] `shouldBe` Just sd2

        it "decodes draft storage events including empty or missing docId on failure" $ do
            docId <- expectRight (mkDocumentId "doc-evt-1")
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaved\",\"docId\":\"doc-evt-1\",\"savedAt\":\"2026-11-20T09:30:00Z\"}"
                `shouldBe` Right (DraftEvtSaved docId sampleUtcTime)
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaveFailed\",\"docId\":\"doc-evt-1\",\"error\":\"quota\"}"
                `shouldBe` Right (DraftEvtSaveFailed (Just docId) "quota")
            decodeDraftStorageEventJson
                "{\"type\":\"draftSaveFailed\",\"docId\":\"\",\"error\":\"parse\"}"
                `shouldBe` Right (DraftEvtSaveFailed Nothing "parse")
            decodeDraftStorageEventJson "{\"type\":\"unknown\"}" `shouldSatisfy` isLeftEither


    describe "TamaTsuzura.Client.App Phase 3 draft autosave, recovery, and file transfer MVU" $ do
        it "reconciles server documents against local drafts and builds safe recovery requests" $ do
            doc <- mkSampleDocument "doc-rec" "照合対象"
            uid <- mkSampleUserId "user-alice"
            let cleanSd :: StoredDraft
                cleanSd = toStoredDraft uid doc (draftFromDocument doc) sampleLaterUtcTime

                dirtySd :: StoredDraft
                dirtySd = toStoredDraft uid doc (withDraftBody (DocumentBody "未保存追記") (draftFromDocument doc)) sampleLaterUtcTime

                staleDoc :: Document
                staleDoc = withDocUpdatedAt sampleLaterUtcTime doc

                staleSd :: StoredDraft
                staleSd = StoredDraft dirtySd.docId dirtySd.ownerId dirtySd.titleInput dirtySd.body dirtySd.format dirtySd.folderInput dirtySd.tagsInput sampleUtcTime dirtySd.savedAt

                trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            reconcileDocumentWithDraft doc Nothing `shouldBe` NoLocalDraft
            reconcileDocumentWithDraft doc (Just cleanSd) `shouldBe` RedundantLocalDraft
            reconcileDocumentWithDraft doc (Just dirtySd) `shouldBe` RestoreLocalDraft dirtySd
            reconcileDocumentWithDraft staleDoc (Just staleSd) `shouldBe` PromptStaleLocalDraft staleSd
            reconcileDocumentWithDraft trashedDoc (Just dirtySd) `shouldBe` PromptStaleLocalDraft dirtySd

            let brokenMetaSd :: StoredDraft
                brokenMetaSd = StoredDraft
                    { docId         = dirtySd.docId
                    , ownerId       = Just uid
                    , titleInput    = "bad\ntitle"
                    , body          = dirtySd.body
                    , format        = dirtySd.format
                    , folderInput   = "../bad"
                    , tagsInput     = "bad\ntag"
                    , baseUpdatedAt = dirtySd.baseUpdatedAt
                    , savedAt       = dirtySd.savedAt
                    }
            recReq <- expectRight (buildRecoveryRequestFromStoredDraft brokenMetaSd)
            recReq.body `shouldBe` DocumentBody "未保存追記"
            recReq.title `shouldBe` emptyDocumentTitle
            recReq.folder `shouldBe` Nothing
            recReq.tags `shouldBe` emptyTagSet

        it "autosaves dirty edits to IndexedDB, clears on clean revert/save/discard/trash, and resaves concurrent edits" $ do
            doc <- mkSampleDocument "doc-auto" "自動退避"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let savedDoc :: Document
                savedDoc = withDocUpdatedAt sampleLaterUtcTime (withDocBody (DocumentBody "編集中1") doc)
            (env, _reqRef, _cmdRef, savedDraftsRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict savedDoc))))
                    (pure (Right []))
                    (pure FilePickCancelled)

            let base :: ClientState
                base = withEditorDoc doc authBase

            -- Editing body queues local draft and marks pending
            (sEdited, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyChanged "編集中1" (EditorStats 1 4 1 5 0 0 4 0 1) Nothing Nothing))) base
            wsEdited <- expectWorkspace sEdited
            wsEdited.drafts.draftSyncState `shouldBe` DraftSyncPending
            Map.member doc.id wsEdited.drafts.storedDrafts `shouldBe` True
            saved1 <- readIORef savedDraftsRef
            length saved1 `shouldBe` 1

            -- Receiving storage confirmation transitions to DraftSyncSaved
            let sConfirmed :: ClientState
                sConfirmed = applyDraftStorageEvent (DraftEvtSaved doc.id sampleLaterUtcTime) sEdited
            wsConfirmed <- expectWorkspace sConfirmed
            wsConfirmed.drafts.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime

            -- Reverting body back to server version deletes local draft
            (sReverted, _) <- runUpdateStep env (EditorAct (EditorEventReceived (EvtBodyChanged (toText doc.body) (EditorStats 2 8 1 1 0 0 8 0 1) Nothing Nothing))) sConfirmed
            wsReverted <- expectWorkspace sReverted
            wsReverted.drafts.draftSyncState `shouldBe` DraftSyncIdle
            Map.member doc.id wsReverted.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Explicit save clears draft when clean; concurrent edit during save re-schedules with new baseUpdatedAt
            writeIORef savedDraftsRef []
            writeIORef deletedIdsRef []
            let sentDraft :: EditorDraft
                sentDraft = withDraftBody (DocumentBody "編集中1") (draftFromDocument doc)

                cleanInFlight :: ClientState
                cleanInFlight = setActiveDraft sentDraft $ withWs
                    (\ ws -> ws
                        { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc sentDraft) }
                        , drafts = ws.drafts { storedDrafts = Map.singleton doc.id (toStoredDraft uid doc sentDraft sampleUtcTime) }
                        }
                    )
                    base
            (sSavedClean, _) <- runUpdateStep env (DocumentsAct (DocumentSaved authBase.device.authSessionSeq doc.id (Right savedDoc))) cleanInFlight
            wsSavedClean <- expectWorkspace sSavedClean
            wsSavedClean.drafts.draftSyncState `shouldBe` DraftSyncIdle
            Map.member doc.id wsSavedClean.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef savedDraftsRef []
            writeIORef deletedIdsRef []
            let concurrentInFlight :: ClientState
                concurrentInFlight = setActiveDraft (withDraftBody (DocumentBody "保存中にさらに追記") sentDraft) cleanInFlight
            (sSavedConcurrent, _) <- runUpdateStep env (DocumentsAct (DocumentSaved authBase.device.authSessionSeq doc.id (Right savedDoc))) concurrentInFlight
            wsSavedConcurrent <- expectWorkspace sSavedConcurrent
            wsSavedConcurrent.drafts.draftSyncState `shouldBe` DraftSyncPending
            resaved <- readIORef savedDraftsRef
            case resaved of
                [sd] -> do
                    sd.ownerId `shouldBe` Just uid
                    sd.baseUpdatedAt `shouldBe` savedDoc.updatedAt
                    sd.body `shouldBe` DocumentBody "保存中にさらに追記"
                other -> expectationFailure ("Expected 1 re-saved draft, got: " <> show other)

            -- ConfirmDiscardNavigation, SoftDelete, and PermanentDelete all purge local draft
            writeIORef deletedIdsRef []
            let pendingDiscard :: ClientState
                pendingDiscard = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPendingNav NavReturnToList) } }) sEdited
            (sAfterDiscard, _) <- runUpdateStep env (DocumentsAct ConfirmDiscardNavigation) pendingDiscard
            wsAfterDiscard <- expectWorkspace sAfterDiscard
            Map.member doc.id wsAfterDiscard.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef deletedIdsRef []
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            (sAfterSoftDel, _) <- runUpdateStep env (DocumentsAct (DocumentSoftDeleted authBase.device.authSessionSeq doc.id (Right trashedDoc))) sEdited
            wsAfterSoftDel <- expectWorkspace sAfterSoftDel
            Map.member doc.id wsAfterSoftDel.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            writeIORef deletedIdsRef []
            (sAfterPermDel, _) <- runUpdateStep env (DocumentsAct (DocumentPermanentlyDeleted authBase.device.authSessionSeq doc.id (Right ()))) sEdited
            wsAfterPermDel <- expectWorkspace sAfterPermDel
            Map.member doc.id wsAfterPermDel.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Saving docA after switching to docB preserves docB's draft status and recovery banners
            docB <- mkSampleDocument "doc-other-open" "別文書"
            let sdB :: StoredDraft
                sdB = toStoredDraft uid docB (withDraftBody (DocumentBody "docB未保存") (draftFromDocument docB)) sampleLaterUtcTime

                switchedDuringSave :: ClientState
                switchedDuringSave = withEditorDocAndDraft docB (editorDraftFromStored sdB) $ withWs
                    (\ ws -> ws
                        { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc sentDraft) }
                        , drafts = ws.drafts
                            { storedDrafts       = Map.fromList [(doc.id, toStoredDraft uid doc sentDraft sampleUtcTime), (docB.id, sdB)]
                            , draftSyncState     = DraftSyncSaved sampleLaterUtcTime
                            , restoredDraftDocId = Just docB.id
                            , staleDraftPrompt   = Just sdB
                            }
                        }
                    )
                    authBase
                afterBgSave :: ClientState
                afterBgSave = applyDocumentSaved jaMessages doc.id (Right savedDoc) switchedDuringSave
            wsAfterBgSave <- expectWorkspace afterBgSave
            wsAfterBgSave.drafts.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime
            wsAfterBgSave.drafts.restoredDraftDocId `shouldBe` Just docB.id
            wsAfterBgSave.drafts.staleDraftPrompt `shouldBe` Just sdB
            Map.member doc.id wsAfterBgSave.drafts.storedDrafts `shouldBe` False
            Map.member docB.id wsAfterBgSave.drafts.storedDrafts `shouldBe` True

            -- DraftsLoaded failure and DraftEvtSaveFailed (matching / non-matching / Nothing)
            let sLoadFail :: ClientState
                sLoadFail = applyDraftsLoaded jaMessages (Left "idb-blocked") sEdited

                sOtherFail :: ClientState
                sOtherFail = applyDraftStorageEvent (DraftEvtSaveFailed (Just docB.id) "other-err") sConfirmed

                sMatchFail :: ClientState
                sMatchFail = applyDraftStorageEvent (DraftEvtSaveFailed (Just doc.id) "quota") sConfirmed

                sGlobalFail :: ClientState
                sGlobalFail = applyDraftStorageEvent (DraftEvtSaveFailed Nothing "parse") sConfirmed
            wsLoadFail <- expectWorkspace sLoadFail
            wsOtherFail <- expectWorkspace sOtherFail
            wsMatchFail <- expectWorkspace sMatchFail
            wsGlobalFail <- expectWorkspace sGlobalFail
            wsLoadFail.drafts.draftSyncState `shouldBe` DraftSyncFailed "idb-blocked"
            wsOtherFail.drafts.draftSyncState `shouldBe` DraftSyncSaved sampleLaterUtcTime
            wsMatchFail.drafts.draftSyncState `shouldBe` DraftSyncFailed "quota"
            wsGlobalFail.drafts.draftSyncState `shouldBe` DraftSyncFailed "parse"

        it "auto-opens and restores latest draft on reload, handles late DraftsLoaded, stale conflicts, and 404 orphan recovery" $ do
            doc <- mkSampleDocument "doc-recover" "復元対象"
            orphanId <- expectRight (mkDocumentId "doc-deleted-remote")
            recoveredDoc <- mkSampleDocument "doc-new-recovered" "孤立復元"
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            let storedForDoc :: StoredDraft
                storedForDoc = toStoredDraft uid doc (withDraftBody (DocumentBody "リロード前ドラフト") (draftFromDocument doc)) sampleLaterUtcTime

                orphanSd :: StoredDraft
                orphanSd = StoredDraft
                    { docId         = orphanId
                    , ownerId       = Just uid
                    , titleInput    = "孤立復元"
                    , body          = storedForDoc.body
                    , format        = storedForDoc.format
                    , folderInput   = storedForDoc.folderInput
                    , tagsInput     = storedForDoc.tagsInput
                    , baseUpdatedAt = storedForDoc.baseUpdatedAt
                    , savedAt       = storedForDoc.savedAt
                    }

            (env, _reqRef, cmdRef, _savedRef, deletedIdsRef, _exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodGet && req.url == "/api/documents/doc-recover"
                            then pure (Right (mkHttpResponse 200 (encodeStrict doc)))
                            else if req.method == MethodGet && req.url == "/api/documents/doc-deleted-remote"
                                then pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))
                                else if req.method == MethodPost && req.url == "/api/documents"
                                    then pure (Right (mkHttpResponse 201 (encodeStrict recoveredDoc)))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    )
                    (pure (Right [storedForDoc]))
                    (pure FilePickCancelled)

            -- DraftsLoaded triggers auto-open GET and DocumentLoaded restores draft automatically
            (sAutoOpen, autoActs) <- runUpdateStep env (OfflineSyncAct (DraftsLoaded authBase.device.authSessionSeq (Right [storedForDoc]))) authBase
            wsAutoOpen <- expectWorkspace sAutoOpen
            wsAutoOpen.editor.autoOpeningDraftId `shouldBe` Just doc.id
            (sRestored, _) <- case autoActs of
                (act : _) -> runUpdateStep env act sAutoOpen
                []        -> expectationFailure "Expected DocumentLoaded action" >> pure (sAutoOpen, [])
            wsRestored <- expectWorkspace sRestored
            (activeDraftOrEmpty sRestored).body `shouldBe` DocumentBody "リロード前ドラフト"
            wsRestored.drafts.restoredDraftDocId `shouldBe` Just doc.id
            statusNoticeMessage sRestored `shouldBe` Just jaMessages.noticeDraftRestored

            -- DiscardCurrentDraft is blocked while save is in flight to prevent stale merge resurrection
            writeIORef deletedIdsRef []
            let savingRestored :: ClientState
                savingRestored = withWs (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp doc (activeDraftOrEmpty sRestored)) } }) sRestored
            (sBlockedDiscard, _) <- runUpdateStep env (OfflineSyncAct DiscardCurrentDraft) savingRestored
            activeDraftOrEmpty sBlockedDiscard `shouldBe` activeDraftOrEmpty sRestored
            readIORef deletedIdsRef >>= (`shouldBe` [])

            -- DiscardCurrentDraft reverts to server version, resets history, and deletes from IndexedDB
            writeIORef cmdRef []
            writeIORef deletedIdsRef []
            (sDiscarded, _) <- runUpdateStep env (OfflineSyncAct DiscardCurrentDraft) sRestored
            wsDiscarded <- expectWorkspace sDiscarded
            activeDraftOrEmpty sDiscarded `shouldBe` draftFromDocument doc
            wsDiscarded.drafts.restoredDraftDocId `shouldBe` Nothing
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])
            cmdsDiscard <- readIORef cmdRef
            case reverse cmdsDiscard of
                (CmdSyncDocument payload : _) -> payload.resetHistory `shouldBe` True
                other -> expectationFailure ("Expected resetHistory=True sync, got: " <> show other)

            -- DiscardCurrentDraft on staleDraftPrompt (e.g. trashed read-only doc) clears prompt without overwriting editor
            writeIORef deletedIdsRef []
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc

                trashedWithStale :: ClientState
                trashedWithStale = withEditorDoc trashedDoc $ withWs
                    (\ ws -> ws
                        { drafts = ws.drafts
                            { storedDrafts     = Map.singleton doc.id storedForDoc
                            , staleDraftPrompt = Just storedForDoc
                            }
                        }
                    )
                    authBase
            (sTrashedCleared, _) <- runUpdateStep env (OfflineSyncAct DiscardCurrentDraft) trashedWithStale
            wsTrashedCleared <- expectWorkspace sTrashedCleared
            wsTrashedCleared.drafts.staleDraftPrompt `shouldBe` Nothing
            Map.member doc.id wsTrashedCleared.drafts.storedDrafts `shouldBe` False
            readIORef deletedIdsRef >>= (`shouldBe` [doc.id])

            -- Late DraftsLoaded arriving after user already opened clean doc still restores
            let alreadyOpenClean :: ClientState
                alreadyOpenClean = withEditorDoc doc authBase
                sLateRestored :: ClientState
                sLateRestored = applyDraftsLoaded jaMessages (Right [storedForDoc]) alreadyOpenClean
            wsLateRestored <- expectWorkspace sLateRestored
            (activeDraftOrEmpty sLateRestored).body `shouldBe` DocumentBody "リロード前ドラフト"
            wsLateRestored.drafts.restoredDraftDocId `shouldBe` Just doc.id

            -- Stale conflict (server updated newer than draft baseUpdatedAt) prompts without overwriting, then ApplyStaleDraft applies
            let newerServerDoc :: Document
                newerServerDoc = withDocUpdatedAt sampleLaterUtcTime doc

                staleStored :: StoredDraft
                staleStored = StoredDraft storedForDoc.docId storedForDoc.ownerId storedForDoc.titleInput storedForDoc.body storedForDoc.format storedForDoc.folderInput storedForDoc.tagsInput sampleUtcTime storedForDoc.savedAt

                waitingLoad :: ClientState
                waitingLoad = withWs
                    (\ ws -> ws
                        { editor = ws.editor { openingDocumentId = Just doc.id }
                        , drafts = ws.drafts { storedDrafts = Map.singleton doc.id staleStored }
                        }
                    )
                    authBase
                sStale :: ClientState
                sStale = applyDocumentLoaded jaMessages doc.id (Right newerServerDoc) waitingLoad
            wsStale <- expectWorkspace sStale
            (activeDraftOrEmpty sStale).body `shouldBe` newerServerDoc.body
            wsStale.drafts.staleDraftPrompt `shouldBe` Just staleStored
            (sAppliedStale, _) <- runUpdateStep env (OfflineSyncAct ApplyStaleDraft) sStale
            wsAppliedStale <- expectWorkspace sAppliedStale
            (activeDraftOrEmpty sAppliedStale).body `shouldBe` DocumentBody "リロード前ドラフト"
            wsAppliedStale.drafts.staleDraftPrompt `shouldBe` Nothing

            -- Auto-open 404 surfaces orphanedDrafts; RecoverOrphanedDraft guards dirty doc, recovers, and DiscardOrphanedDraft purges
            writeIORef deletedIdsRef []
            (sOrphanOpen, orphanActs) <- runUpdateStep env (OfflineSyncAct (DraftsLoaded authBase.device.authSessionSeq (Right [orphanSd]))) authBase
            (sOrphaned, _) <- case orphanActs of
                (act : _) -> runUpdateStep env act sOrphanOpen
                []        -> expectationFailure "Expected DocumentLoaded 404 action" >> pure (sOrphanOpen, [])
            wsOrphaned <- expectWorkspace sOrphaned
            wsOrphaned.drafts.orphanedDrafts `shouldBe` Map.singleton orphanId orphanSd
            wsOrphaned.editor.mobilePane `shouldBe` PaneList

            -- Dirty current doc triggers NavRecoverOrphanedDraft guard first
            let dirtyWithOrphan :: ClientState
                dirtyWithOrphan = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc (withDraftBody (DocumentBody "他文書編集") (draftFromDocument doc)) sOrphaned
            (sOrphanGuard, _) <- runUpdateStep env (OfflineSyncAct (RecoverOrphanedDraft orphanId)) dirtyWithOrphan
            pendingNavigationMaybe sOrphanGuard `shouldBe` Just (NavRecoverOrphanedDraft orphanId)

            -- DiscardOrphanedDraft removes orphan banner and IndexedDB key
            writeIORef deletedIdsRef []
            (sOrphanDiscarded, _) <- runUpdateStep env (OfflineSyncAct (DiscardOrphanedDraft orphanId)) sOrphaned
            wsOrphanDiscarded <- expectWorkspace sOrphanDiscarded
            wsOrphanDiscarded.drafts.orphanedDrafts `shouldBe` Map.empty
            statusNoticeMessage sOrphanDiscarded `shouldBe` Just jaMessages.noticeDraftDiscarded
            readIORef deletedIdsRef >>= (`shouldBe` [orphanId])

            writeIORef deletedIdsRef []
            (sRecovering, recActs) <- runUpdateStep env (OfflineSyncAct (RecoverOrphanedDraft orphanId)) sOrphaned
            (sRecovered, _) <- case recActs of
                (act : _) -> runUpdateStep env act sRecovering
                []        -> expectationFailure "Expected OrphanDraftRecovered action" >> pure (sRecovering, [])
            wsRecovered <- expectWorkspace sRecovered
            wsRecovered.drafts.orphanedDrafts `shouldBe` Map.empty
            selectedDocumentMaybe sRecovered `shouldBe` Just recoveredDoc
            readIORef deletedIdsRef >>= (`shouldBe` [orphanId])

        it "exports active drafts and imports Markdown/text files with unsaved guard and filter inheritance" $ do
            doc <- mkSampleDocument "doc-io" "入出力テスト"
            importedDoc <- mkSampleDocument "doc-imported" "取り込みメモ"
            authBase <- mkAuthenticatedState
            folderVal <- expectRight (mkFolderPath "work/import")
            tagVal <- expectRight (mkTag "取込")
            let picked :: FilePickResult
                picked = FilePickSelected ImportedFile
                    { fileName = "取り込みメモ.md"
                    , content  = "\xFEFF# 取り込み\n本文"
                    }
            (env, reqRef, cmdRef, _savedRef, _delRef, exportsRef) <-
                mkFullMockClientEnv
                    (\ req ->
                        if req.method == MethodPost && req.url == "/api/documents"
                            then pure (Right (mkHttpResponse 201 (encodeStrict importedDoc)))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                                    else pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    )
                    (pure (Right []))
                    (pure picked)

            let activeState :: ClientState
                activeState = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc (withDraftBody (DocumentBody "エクスポート本文") (draftFromDocument doc))
                    $ withWs
                        (\ ws -> ws
                            { list = ws.list
                                { filterState = defaultFilterState
                                { folderSelection = FolderSelectPath folderVal
                                , tagSelection    = mkTagsFilter [tagVal]
                                }
                                }
                            }
                        )
                        authBase

            -- Export dispatches ExportSpec with current draft content and shows notice
            (sExp1, expActs) <- runUpdateStep env (ExportModalAct ExportCurrentDocument) activeState
            exports <- readIORef exportsRef
            exports `shouldBe` [ExportSpec "入出力テスト.md" "text/markdown;charset=utf-8" "エクスポート本文"]
            (sExp2, _) <- case expActs of
                (act : _) -> runUpdateStep env act sExp1
                []        -> expectationFailure "Expected ExportFinished action" >> pure (sExp1, [])
            statusNoticeMessage sExp2 `shouldBe` Just (jaMessages.noticeExportedPrefix <> "入出力テスト.md")

            -- RequestImportDocument guards dirty state before launching file picker
            (sImportGuard, _) <- runUpdateStep env (BackupZipAct RequestImportDocument) activeState
            pendingNavigationMaybe sImportGuard `shouldBe` Just NavImportDocument

            -- ConfirmDiscardNavigation defers draft discard until import actually succeeds (M18 Phase 1)
            writeIORef reqRef []
            writeIORef cmdRef []
            (sAfterConfirm, pickActs) <- runUpdateStep env (DocumentsAct ConfirmDiscardNavigation) sImportGuard
            wsAfterConfirm <- expectWorkspace sAfterConfirm
            isCurrentDocumentDirty sAfterConfirm `shouldBe` True
            wsAfterConfirm.ui.pendingImportDiscardDocId `shouldBe` Just doc.id
            (sImporting, createActs) <- case pickActs of
                (act : _) -> runUpdateStep env act sAfterConfirm
                []        -> expectationFailure "Expected ImportFilePicked action" >> pure (sAfterConfirm, [])
            wsImporting <- expectWorkspace sImporting
            wsImporting.list.isImportingDocument `shouldBe` True
            reqs <- readIORef reqRef
            map (.method) reqs `shouldBe` [MethodPost]
            (sImported, _) <- case createActs of
                (act : _) -> runUpdateStep env act sImporting
                []        -> expectationFailure "Expected DocumentImported action" >> pure (sImporting, [])
            wsImported <- expectWorkspace sImported
            wsImported.list.isImportingDocument `shouldBe` False
            wsImported.ui.pendingImportDiscardDocId `shouldBe` Nothing
            selectedDocumentMaybe sImported `shouldBe` Just importedDoc
            statusNoticeMessage sImported `shouldBe` Just (jaMessages.noticeImportedPrefix <> "取り込みメモ.md")
            cmdsAfterImport <- readIORef cmdRef
            cmdsAfterImport `shouldSatisfy` elem CmdFocus

            -- Cancelled picker produces no error; export/import failures set localized errors
            (sCancelPick, _) <- runUpdateStep env (BackupZipAct (ImportFilePicked FilePickCancelled)) sImported
            sCancelPick.device.lastError `shouldBe` Nothing
            (sErrPick, _) <- runUpdateStep env (BackupZipAct (ImportFilePicked (FilePickError (ImportInvalidUtf8 "bad")))) sImported
            sErrPick.device.lastError `shouldBe` Just jaMessages.errImportInvalidUtf8
            (sExpFail, _) <- runUpdateStep env (ExportModalAct (ExportFinished "a.md" (Left "blocked"))) sImported
            sExpFail.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errExportFailedPrefix)
            (sImpFail, _) <- runUpdateStep env (BackupZipAct (DocumentImported authBase.device.authSessionSeq "a.md" (Left (ClientNetworkError "offline")))) sImporting
            wsImpFail <- expectWorkspace sImpFail
            wsImpFail.list.isImportingDocument `shouldBe` False
            sImpFail.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.errNetworkPrefix)

            -- Importing from Trash tab switches back to StatusActive and reloads list only on success
            writeIORef reqRef []
            let trashImportState :: ClientState
                trashImportState = withWs
                    (\ ws -> ws { list = ws.list { filterState = withFilterStatus StatusTrashed defaultFilterState } })
                    authBase
            (sTrashImp1, trashImpActs) <- runUpdateStep env (BackupZipAct (ImportFilePicked picked)) trashImportState
            wsTrashImp1 <- expectWorkspace sTrashImp1
            wsTrashImp1.list.pendingListReloadAfterImport `shouldBe` True
            wsTrashImp1.list.filterState.status `shouldBe` StatusTrashed
            writeIORef reqRef []
            (sTrashImp2, _) <- case trashImpActs of
                (act : _) -> runUpdateStep env act sTrashImp1
                []        -> expectationFailure "Expected DocumentImported from trash" >> pure (sTrashImp1, [])
            wsTrashImp2 <- expectWorkspace sTrashImp2
            wsTrashImp2.list.filterState.status `shouldBe` StatusActive
            trashReqs <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents") trashReqs `shouldBe` True


    describe "TamaTsuzura.Client.OfflineSync pure logic and MVU offline sync orchestration" $ do
        it "round-trips CachedDocument, PendingSyncSave, and SyncConflict JSON and preserves baseRevision on enqueue" $ do
            uid <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-off-1" "オフラインメモ"
            let rev1 :: RevisionNumber
                rev1 = initialRevisionNumber

                rev2 :: RevisionNumber
                rev2 = nextRevisionNumber rev1

                cached :: CachedDocument
                cached = CachedDocument
                    { ownerId  = uid
                    , document = doc
                    , cachedAt = sampleUtcTime
                    }

                pending1 :: PendingSyncSave
                pending1 = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "オフライン編集1"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = rev1
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                pending2 :: PendingSyncSave
                pending2 = PendingSyncSave
                    { docId         = pending1.docId
                    , ownerId       = pending1.ownerId
                    , title         = pending1.title
                    , body          = DocumentBody "オフライン編集2"
                    , format        = pending1.format
                    , folder        = pending1.folder
                    , tags          = pending1.tags
                    , isPinned      = Nothing
                    , baseRevision  = rev2
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = pending1
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

            decodeCachedDocumentListJson ("{\"ok\":true,\"items\":[" <> encodeCachedDocumentJson cached <> "]}")
                `shouldBe` Right [cached]
            decodePendingSyncSaveListJson ("{\"ok\":true,\"items\":[" <> encodePendingSyncSaveJson pending1 <> "]}")
                `shouldBe` Right [pending1]
            decodeSyncConflictListJson ("{\"ok\":true,\"items\":[" <> encodeSyncConflictJson conflict <> "]}")
                `shouldBe` Right [conflict]

            -- Re-enqueuing the same docId updates content while preserving the original baseRevision
            let queued :: Map.Map DocumentId PendingSyncSave
                queued = enqueuePendingSave pending2 (enqueuePendingSave pending1 Map.empty)
            fmap (.body) (Map.lookup doc.id queued) `shouldBe` Just (DocumentBody "オフライン編集2")
            fmap (.baseRevision) (Map.lookup doc.id queued) `shouldBe` Just rev1
            nextPendingSyncSave queued `shouldBe` Map.lookup doc.id queued

            -- buildSyncUpdateRequest attaches base_revision for optimistic concurrency
            let updReq :: UpdateDocumentRequest
                updReq = buildSyncUpdateRequest pending1
            updReq.baseRevision `shouldBe` Just rev1

            -- buildConflictRecoveryRequest appends suffix safely
            recReq <- expectRight (buildConflictRecoveryRequest jaMessages.conflictTitleSuffix conflict)
            toText recReq.title `shouldBe` "オフラインメモ (競合退避)"
            recReq.body `shouldBe` DocumentBody "オフライン編集1"

            -- computeSyncStatus prioritizes conflict > syncing > pending > idle
            computeSyncStatus Nothing Map.empty Map.empty `shouldBe` SyncIdle
            computeSyncStatus Nothing queued Map.empty `shouldBe` SyncPending 1
            computeSyncStatus (Just doc.id) queued Map.empty `shouldBe` SyncSyncing 1
            computeSyncStatus (Just doc.id) queued (Map.singleton doc.id conflict) `shouldBe` SyncConflictDetected 1

        it "filters cached documents by owner, status, folder, tag, and search query" $ do
            aliceId <- mkSampleUserId "user-alice"
            bobId   <- mkSampleUserId "user-bob"
            workFp  <- expectRight (mkFolderPath "work")
            subFp   <- expectRight (mkFolderPath "work/notes")
            tagImp  <- expectRight (mkTag "重要")
            docA    <- mkSampleDocument "doc-cache-a" "仕事メモ"
            docB    <- mkSampleDocument "doc-cache-b" "他ユーザー文書"
            let docAFull :: Document
                docAFull = withDocumentSummary
                    (\ sm -> sm
                        { folder    = Just subFp
                        , tags      = expectPureTagSet tagImp
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "オフライン検索対象キーワード") docA)

                cachedItems :: [CachedDocument]
                cachedItems =
                    [ CachedDocument aliceId docAFull sampleLaterUtcTime
                    , CachedDocument bobId docB sampleUtcTime
                    ]
            map (.id) (filterCachedDocumentsByFilter aliceId (mkOfflineTestFilter StatusActive "検索対象" (Just tagImp) (FolderFilterPath workFp True) SortUpdatedDesc) cachedItems)
                `shouldBe` [docA.id]
            filterCachedDocumentsByFilter aliceId (mkOfflineTestFilter StatusActive "" Nothing (FolderFilterPath workFp False) SortUpdatedDesc) cachedItems
                `shouldBe` []
            map (.id) (filterCachedDocumentsByFilter bobId (mkOfflineTestFilter StatusActive "" Nothing FolderFilterAll SortUpdatedDesc) cachedItems)
                `shouldBe` [docB.id]

        it "queues saves while offline, serves cached docs offline, and auto-syncs on reconnect" $ do
            doc <- mkSampleDocument "doc-sync-ok" "同期テスト"
            let syncedDoc :: Document
                syncedDoc = withDocumentSummary
                    (\ sm -> sm
                        { revision  = nextRevisionNumber doc.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "オフライン追記内容") doc)
            authBase <- mkAuthenticatedState
            putPendingRef  <- newIORef []
            delPendingRef  <- newIORef []
            putCachedRef   <- newIORef []
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-ok"
                    then pure (Right (mkHttpResponse 200 (encodeStrict syncedDoc)))
                    else if req.url == "/api/health"
                        then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                        else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary syncedDoc] 1))))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putPendingSave    = \ ps  -> modifyIORef' putPendingRef (\ xs -> xs <> [ps]) >> pure (Right ())
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingRef (\ xs -> xs <> [did])
                        , putCachedDocument = \ cd  -> modifyIORef' putCachedRef (\ xs -> xs <> [cd]) >> pure (Right ())
                        }
                    }

                offlineState :: ClientState
                offlineState = withEditorDocAndDraft doc (withDraftBody (DocumentBody "オフライン追記内容") (draftFromDocument doc))
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline }) authBase

            -- 1. Save while offline enqueues without making HTTP requests
            (sQueued, actsOffline) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) offlineState
            actsOffline `shouldBe` [OfflineSyncAct (PendingSavePersisted authBase.device.authSessionSeq doc.id sampleLaterUtcTime (Right ()) (Right ()))]
            readIORef reqRef >>= (`shouldBe` [])
            wsQueued <- expectWorkspace sQueued
            Map.member doc.id wsQueued.sync.pendingSaves `shouldBe` True
            fmap (.revision) (selectedDocumentMaybe sQueued) `shouldBe` Just doc.revision
            fmap (.body) (selectedDocumentMaybe sQueued) `shouldBe` Just (DocumentBody "オフライン追記内容")
            statusNoticeMessage sQueued `shouldBe` Just jaMessages.noticeSavedOffline
            readIORef putPendingRef >>= (\ xs -> length xs `shouldBe` 1)
            readIORef putCachedRef >>= (\ xs -> length xs `shouldBe` 1)

            -- 2. Opening a cached document while offline succeeds from local cache without HTTP
            let closedOffline :: ClientState
                closedOffline = withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) sQueued
            (sReopened, actsReopen) <- runUpdateStep env (DocumentsAct (RequestOpenDocument doc.id)) closedOffline
            actsReopen `shouldBe` []
            fmap (.body) (selectedDocumentMaybe sReopened) `shouldBe` Just (DocumentBody "オフライン追記内容")
            statusNoticeMessage sReopened `shouldBe` Just jaMessages.noticeOpenedFromCache

            -- 3. Reconnecting triggers automatic sync with base_revision and clears queue
            (sSynced, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline)] sQueued
            wsSynced <- expectWorkspace sSynced
            sSynced.device.networkStatus `shouldBe` NetworkOnline
            wsSynced.sync.pendingSaves `shouldBe` Map.empty
            wsSynced.sync.syncConflicts `shouldBe` Map.empty
            fmap (.revision) (selectedDocumentMaybe sSynced) `shouldBe` Just (nextRevisionNumber doc.revision)
            readIORef delPendingRef >>= (`shouldBe` [doc.id])
            reqs <- readIORef reqRef
            let putReqs :: [HttpRequest]
                putReqs = filter (\ r -> r.method == MethodPut) reqs
            length putReqs `shouldBe` 1
            case putReqs of
                [putReq] -> case putReq.body of
                    Just rawBody -> case Aeson.eitherDecodeStrict' rawBody :: Either String UpdateDocumentRequest of
                        Right decoded -> decoded.baseRevision `shouldBe` Just doc.revision
                        Left err      -> expectationFailure ("Failed to decode PUT body: " <> err)
                    Nothing -> expectationFailure "Expected JSON body on sync PUT"
                _ -> expectationFailure "Expected exactly one PUT request"

        it "stashes 409 sync conflict safely without overwriting server and allows recovery as new document" $ do
            doc <- mkSampleDocument "doc-sync-conflict" "競合文書"
            recoveredDoc <- mkSampleDocument "doc-sync-recovered" "競合文書 (競合退避)"
            authBase <- mkAuthenticatedState
            putConflictRef <- newIORef []
            delConflictRef <- newIORef []
            (baseEnv, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-conflict"
                    then pure (Right (mkHttpResponse 409 "{\"error\":\"conflict\",\"message\":\"revision mismatch\"}"))
                    else if req.method == MethodPost && req.url == "/api/documents"
                        then pure (Right (mkHttpResponse 201 (encodeStrict recoveredDoc)))
                        else if req.url == "/api/health"
                            then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putSyncConflict    = \ sc  -> modifyIORef' putConflictRef (\ xs -> xs <> [sc]) >> pure (Right ())
                        , deleteSyncConflict = \ _ did -> modifyIORef' delConflictRef (\ xs -> xs <> [did])
                        }
                    }

                offlineState :: ClientState
                offlineState = withEditorDocAndDraft doc (withDraftBody (DocumentBody "ローカル競合本文") (draftFromDocument doc))
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline }) authBase

            -- Queue offline save, then reconnect into a 409 conflict
            (sQueued, _) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) offlineState
            (sConflicted, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline)] sQueued
            wsConflicted <- expectWorkspace sConflicted
            wsConflicted.sync.pendingSaves `shouldBe` Map.empty
            Map.member doc.id wsConflicted.sync.syncConflicts `shouldBe` True
            readIORef putConflictRef >>= (\ xs -> length xs `shouldBe` 1)

            -- Recover conflict as a new document clears the conflict record
            (sRecovered, _) <- runActionQueue env [OfflineSyncAct (RecoverConflictAsNewDocument doc.id)] sConflicted
            wsRecovered <- expectWorkspace sRecovered
            wsRecovered.sync.syncConflicts `shouldBe` Map.empty
            selectedDocId sRecovered `shouldBe` Just recoveredDoc.id
            statusNoticeMessage sRecovered `shouldBe` Just jaMessages.noticeConflictRecovered
            readIORef delConflictRef >>= (`shouldBe` [doc.id])

        it "isolates offline cache, pending saves, and sync conflicts across users" $ do
            aliceId <- mkSampleUserId "user-alice"
            bobId   <- mkSampleUserId "user-bob"
            docA    <- mkSampleDocument "doc-iso-a" "Alice文書"
            docB    <- mkSampleDocument "doc-iso-b" "Bob文書"
            authAlice <- mkAuthenticatedState
            let cachedAll :: [CachedDocument]
                cachedAll =
                    [ CachedDocument aliceId docA sampleUtcTime
                    , CachedDocument bobId docB sampleUtcTime
                    ]

                pendingAll :: [PendingSyncSave]
                pendingAll =
                    [ PendingSyncSave docA.id aliceId docA.title docA.body docA.format Nothing emptyTagSet Nothing initialRevisionNumber Nothing Nothing False sampleUtcTime Nothing Nothing
                    , PendingSyncSave docB.id bobId docB.title docB.body docB.format Nothing emptyTagSet Nothing initialRevisionNumber Nothing Nothing False sampleUtcTime Nothing Nothing
                    ]

                loaded :: ClientState
                loaded = applyOfflineStoreLoaded (Right cachedAll) (Right pendingAll) (Right []) authAlice
            wsLoaded <- expectWorkspace loaded
            lruKeys wsLoaded.cache.cachedDocLru `shouldBe` [docA.id]
            Map.keys wsLoaded.sync.pendingSaves `shouldBe` [docA.id]

            -- NetworkStatusChanged updates state cleanly
            (applyNetworkStatusChanged NetworkOffline loaded).device.networkStatus `shouldBe` NetworkOffline

        it "round-trips CachedAuthProfile JSON, generates local IDs, and preserves isLocalCreate on enqueue" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            let cap :: CachedAuthProfile
                cap = CachedAuthProfile
                    { user             = session.user
                    , cachedAt         = sampleUtcTime
                    , sessionExpiresAt = Just (addUTCTime 3600 sampleUtcTime)
                    }
            decodeCachedAuthProfileJson ("{\"ok\":true,\"profile\":" <> encodeCachedAuthProfileJson cap <> "}")
                `shouldBe` Right (Just cap)
            decodeCachedAuthProfileJson "{\"ok\":true,\"profile\":null}"
                `shouldBe` Right Nothing

            localId <- expectRight (mkLocalDocumentId sampleUtcTime 1)
            isLocalDocumentId localId `shouldBe` True

            doc <- mkSampleDocument "doc-server-normal" "通常文書"
            isLocalDocumentId doc.id `shouldBe` False

            let pCreate :: PendingSyncSave
                pCreate = PendingSyncSave
                    { docId         = localId
                    , ownerId       = session.user.id
                    , title         = doc.title
                    , body          = DocumentBody "初稿"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                pFollowUp :: PendingSyncSave
                pFollowUp = PendingSyncSave
                    { docId         = pCreate.docId
                    , ownerId       = pCreate.ownerId
                    , title         = pCreate.title
                    , body          = DocumentBody "追記後"
                    , format        = pCreate.format
                    , folder        = pCreate.folder
                    , tags          = pCreate.tags
                    , isPinned      = Nothing
                    , baseRevision  = pCreate.baseRevision
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                queued :: Map.Map DocumentId PendingSyncSave
                queued = enqueuePendingSave pFollowUp (enqueuePendingSave pCreate Map.empty)
            fmap (.isLocalCreate) (Map.lookup localId queued) `shouldBe` Just True
            fmap (.body) (Map.lookup localId queued) `shouldBe` Just (DocumentBody "追記後")
            (buildSyncCreateRequest pCreate).body `shouldBe` DocumentBody "初稿"

        it "restores offline auth profile on network error, clears it on 401, and revalidates seamlessly on reconnect" $ do
            session <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            doc <- mkSampleDocument "doc-cached-boot" "キャッシュ済み文書"
            onlineRef <- newIORef False
            authClearedRef <- newIORef False
            let cachedProfile :: CachedAuthProfile
                cachedProfile = CachedAuthProfile session.user sampleUtcTime Nothing

                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument session.user.id doc sampleUtcTime

            (baseEnv, _, _) <- mkMockClientEnv $ \ httpReq -> do
                isOn <- readIORef onlineRef
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/health")
                        | isOn      -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                        | otherwise -> pure (Left "offline")
                    (MethodGet, "/api/me")
                        | isOn      -> pure (Right (mkHttpResponse 200 (encodeStrict session)))
                        | otherwise -> pure (Left "offline")
                    (MethodGet, url)
                        | isOn && "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary doc] 1))))
                        | isOn && url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | isOn && url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise -> pure (Left "offline")
                    _ -> pure (Left "unexpected")

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile       = pure (Right (Just cachedProfile))
                        , deleteCachedAuthProfile     = writeIORef authClearedRef True
                        , listCachedDocuments         = \ _ -> pure (Right [cachedDoc])
                        , listCachedDocumentSummaries = \ _ -> pure (Right [toCachedDocumentSummary cachedDoc])
                        , getCachedDocument           = \ _ did -> pure (Right (if did == cachedDoc.document.id then Just cachedDoc else Nothing))
                        , isBrowserOnline             = readIORef onlineRef
                        }
                    }

            -- 1. Offline boot restores ModeOffline and displays cached documents
            (sBoot, _) <- runActionQueue env [LifecycleAct Initialize] (initialClientState [])
            workspaceModeMaybe sBoot `shouldBe` Just (ModeOffline session.user)
            wsBoot <- expectWorkspace sBoot
            wsBoot.cache.isServingOfflineCache `shouldBe` True
            map (.id) wsBoot.list.documentSummaries `shouldBe` [doc.id]

            -- 2. Reconnecting online revalidates via GET /api/me and upgrades to ModeOnline
            writeIORef onlineRef True
            (sOnline, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline)] sBoot
            workspaceModeMaybe sOnline `shouldBe` Just (ModeOnline session)
            sOnline.device.networkStatus `shouldBe` NetworkOnline
            readIORef authClearedRef `shouldReturn` False

            -- 3. HTTP 401 on boot clears cached auth profile and stays unauthenticated
            (env401Base, _, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/me")     -> pure (Right (mkHttpResponse 401 "{\"error\":\"unauthorized\",\"message\":\"expired\"}"))
                    (MethodGet, "/api/health")  -> pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    _                           -> pure (Left "unexpected")
            let env401 :: ClientEnv
                env401 = env401Base
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile   = pure (Right (Just cachedProfile))
                        , deleteCachedAuthProfile = writeIORef authClearedRef True
                        }
                    }
            (s401, _) <- runActionQueue env401 [LifecycleAct Initialize] (initialClientState [])
            case s401.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated on 401, got: " <> show other)
            readIORef authClearedRef `shouldReturn` True

        it "creates local documents offline, edits them, and reconciles IDs on online sync" $ do
            serverDoc <- mkSampleDocument "doc-server-assigned" "オフライン作成タイトル"
            let serverDocWithBody :: Document
                serverDocWithBody = withDocBody (DocumentBody "オフライン本文") serverDoc

            createCountRef <- newIORef (0 :: Int)
            deletedPendingRef <- newIORef []
            deletedCachedRef <- newIORef []
            (baseEnv, _, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodGet, "/api/health") ->
                        pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    (MethodPost, "/api/documents") -> do
                        modifyIORef' createCountRef (+ 1)
                        pure (Right (mkHttpResponse 201 (encodeStrict serverDocWithBody)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary serverDocWithBody] 1))))
                        | url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")

            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { deletePendingSave    = \ _ did -> modifyIORef' deletedPendingRef (did :)
                        , deleteCachedDocument = \ _ did -> modifyIORef' deletedCachedRef (did :)
                        }
                    }

            authOffline <- withDev (\ dev -> dev { networkStatus = NetworkOffline }) <$> mkAuthenticatedState

            -- Create offline -> generates local- ID and queues create
            (sCreated, _) <- runActionQueue env [DocumentsAct RequestCreateDocument] authOffline
            localId <- case selectedDocumentMaybe sCreated of
                Just d -> do
                    isLocalDocumentId d.id `shouldBe` True
                    pure d.id
                Nothing -> do
                    expectationFailure "Expected locally created document to be selected"
                    expectRight (mkDocumentId "fallback")
            wsCreated <- expectWorkspace sCreated
            lruMember localId wsCreated.cache.cachedDocLru `shouldBe` True
            fmap (.isLocalCreate) (Map.lookup localId wsCreated.sync.pendingSaves) `shouldBe` Just True

            -- Edit and save offline -> updates pending item while preserving isLocalCreate = True
            (sEdited, _) <- runActionQueue env
                [ DocumentsAct (UpdateDraftTitle "オフライン作成タイトル")
                , EditorAct (EditorEventReceived (EvtBodyChanged "オフライン本文" emptyEditorStats Nothing Nothing))
                , DocumentsAct SaveCurrentDocument
                ]
                sCreated
            wsEdited <- expectWorkspace sEdited
            fmap (.isLocalCreate) (Map.lookup localId wsEdited.sync.pendingSaves) `shouldBe` Just True
            fmap (.body) (Map.lookup localId wsEdited.sync.pendingSaves) `shouldBe` Just (DocumentBody "オフライン本文")

            -- Go online -> POST /api/documents once, reconciles localId -> serverDocWithBody.id
            (sSynced, _) <- runActionQueue env [OfflineSyncAct (NetworkStatusChanged NetworkOnline)] sEdited
            readIORef createCountRef `shouldReturn` 1
            selectedDocId sSynced `shouldBe` Just serverDocWithBody.id
            wsSynced <- expectWorkspace sSynced
            Map.null wsSynced.sync.pendingSaves `shouldBe` True
            lruMember localId wsSynced.cache.cachedDocLru `shouldBe` False
            lruMember serverDocWithBody.id wsSynced.cache.cachedDocLru `shouldBe` True
            delPending <- readIORef deletedPendingRef
            delCached <- readIORef deletedCachedRef
            (localId `elem` delPending) `shouldBe` True
            (localId `elem` delCached) `shouldBe` True

            -- Soft-deleting an unsynced local document prompts confirmation and then discards it locally without server calls
            (sLocal2, _) <- runActionQueue env [DocumentsAct RequestCreateDocument] authOffline
            localId2 <- case selectedDocumentMaybe sLocal2 of
                Just d  -> pure d.id
                Nothing -> expectationFailure "Expected second local doc" >> expectRight (mkDocumentId "fallback2")
            (sConfirmLocal, _) <- runActionQueue env [DocumentsAct (SoftDeleteDocument localId2)] sLocal2
            confirmSoftDeleteMaybe sConfirmLocal `shouldBe` Just localId2
            (sDiscarded, _) <- runActionQueue env [DocumentsAct (ConfirmSoftDeleteDocument localId2)] sConfirmLocal
            wsDiscarded <- expectWorkspace sDiscarded
            selectedDocumentMaybe sDiscarded `shouldBe` Nothing
            Map.member localId2 wsDiscarded.sync.pendingSaves `shouldBe` False
            lruMember localId2 wsDiscarded.cache.cachedDocLru `shouldBe` False

        it "decodes legacy PendingSyncSave JSON without isLocalCreate, preserves non-selected local drafts on sync, and handles offline auth edge cases" $ do
            -- 1. Legacy JSON without isLocalCreate defaults to False
            uid <- mkSampleUserId "user-alice"
            doc <- mkSampleDocument "doc-legacy-1" "レガシー"
            let legacyJson :: Text
                legacyJson =
                    "{\"ok\":true,\"items\":[{\"docId\":\"doc-legacy-1\",\"ownerId\":\"user-alice\","
                        <> "\"title\":\"レガシー\",\"body\":\"本文\",\"format\":\"markdown\","
                        <> "\"folder\":null,\"tags\":[],\"baseRevision\":1,"
                        <> "\"queuedAt\":\"2026-11-20T09:30:00Z\"}]}"
            decodedLegacy <- expectRight (decodePendingSyncSaveListJson legacyJson)
            map (.isLocalCreate) decodedLegacy `shouldBe` [False]

            -- 2. Offline boot with stored draft auto-restores draft and ignores late HealthChecked network error
            aliceSession <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            bobSession   <- mkSampleAuthSession "user-bob"   "bob"   (Just "ボブ")
            let cachedAlice :: CachedAuthProfile
                cachedAlice = CachedAuthProfile aliceSession.user sampleUtcTime Nothing

                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument uid doc sampleUtcTime

                storedDraft :: StoredDraft
                storedDraft = StoredDraft
                    { docId         = doc.id
                    , ownerId       = Just uid
                    , titleInput    = "復元タイトル"
                    , body          = DocumentBody "未保存ドラフト本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
            (envOffBase, _, cmdRefOff, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right [storedDraft]))
                (pure FilePickCancelled)
            let envOff :: ClientEnv
                envOff = envOffBase
                    { offlineStore = noopOfflineStore
                        { loadCachedAuthProfile       = pure (Right (Just cachedAlice))
                        , listCachedDocuments         = \ _ -> pure (Right [cachedDoc])
                        , listCachedDocumentSummaries = \ _ -> pure (Right [toCachedDocumentSummary cachedDoc])
                        , getCachedDocument           = \ _ did -> pure (Right (if did == cachedDoc.document.id then Just cachedDoc else Nothing))
                        , isBrowserOnline             = pure False
                        }
                    }
            (sOffBoot, _) <- runActionQueue envOff [LifecycleAct Initialize] (initialClientState [])
            selectedDocId sOffBoot `shouldBe` Just doc.id
            (activeDraftOrEmpty sOffBoot).body `shouldBe` DocumentBody "未保存ドラフト本文"
            sOffBoot.device.lastError `shouldBe` Nothing

            -- Manual RefreshAll failure in ModeOffline reports error to user
            (sManualFail, _) <- runActionQueue envOff [AuthAct RefreshAll] sOffBoot
            sManualFail.device.lastError `shouldSatisfy` isJust

            -- AuthSessionRevalidated with different user resets workspace and emits CmdResetEditor
            (sSwitched, _) <- runUpdateStep envOff (AuthAct (AuthSessionRevalidated sOffBoot.device.authSessionSeq False (Right bobSession))) sOffBoot
            workspaceModeMaybe sSwitched `shouldBe` Just (ModeOnline bobSession)
            wsSwitched <- expectWorkspace sSwitched
            lruNull wsSwitched.cache.cachedDocLru `shouldBe` True
            cmdsOff <- readIORef cmdRefOff
            (CmdResetEditor `elem` cmdsOff) `shouldBe` True

            -- Offline logout prompts confirmation, and confirming erases all local offline data (M33 Phase 1)
            clearedUsersRef <- newIORef ([] :: [UserId])
            let envOffLogout :: ClientEnv
                envOffLogout = envOff
                    { offlineStore = envOff.offlineStore
                        { clearUserOfflineData = \ targetUid -> modifyIORef' clearedUsersRef (<> [targetUid])
                        }
                    }
            (sLogoutPrompt, _) <- runActionQueue envOffLogout [AuthAct RequestLogout] sOffBoot
            pendingNavigationMaybe sLogoutPrompt `shouldBe` Just NavLogout
            case workspaceModeMaybe sLogoutPrompt of
                Just ModeOffline{} -> pure ()
                other              -> expectationFailure ("Expected ModeOffline while awaiting confirmation, got: " <> show other)
            readIORef clearedUsersRef `shouldReturn` []
            (sLoggedOut, _) <- runActionQueue envOffLogout [DocumentsAct ConfirmDiscardNavigation] sLogoutPrompt
            case sLoggedOut.session of
                SessionUnauthenticated{} -> pure ()
                other                    -> expectationFailure ("Expected SessionUnauthenticated after offline local logout confirm, got: " <> show other)
            statusNoticeMessage sLoggedOut `shouldBe` Just jaMessages.noticeOfflineLocalLoggedOut
            readIORef clearedUsersRef `shouldReturn` [aliceSession.user.id]

            -- 3. Non-selected local document with stored draft migrates draft to server ID on SyncItemCompleted
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 9)
            serverDoc <- mkSampleDocument "doc-migrated-server" "同期済みタイトル"
            otherDoc  <- mkSampleDocument "doc-other-selected"  "別文書"
            let localPending :: PendingSyncSave
                localPending = PendingSyncSave
                    { docId         = localId
                    , ownerId       = uid
                    , title         = serverDoc.title
                    , body          = serverDoc.body
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }

                localDraft :: StoredDraft
                localDraft = StoredDraft
                    { docId         = localId
                    , ownerId       = Just uid
                    , titleInput    = "未反映ローカル下書き"
                    , body          = DocumentBody "絶対に消えてはいけない下書き"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
            (envSyncBase, _, _, savedDraftsRef, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0)))))
                (pure (Right []))
                (pure FilePickCancelled)
            authSt <- mkAuthenticatedState
            let preSyncState :: ClientState
                preSyncState = withEditorDoc otherDoc $ withWs
                    (\ ws -> ws
                        { drafts = ws.drafts { storedDrafts = Map.singleton localId localDraft }
                        , sync   = ws.sync
                            { syncingDocId = Just localId
                            , pendingSaves = Map.singleton localId localPending
                            }
                        }
                    )
                    authSt
            (sPostSync, _) <- runUpdateStep envSyncBase (OfflineSyncAct (SyncItemCompleted preSyncState.device.authSessionSeq localId (Right serverDoc))) preSyncState
            wsPostSync <- expectWorkspace sPostSync
            Map.member localId wsPostSync.drafts.storedDrafts `shouldBe` False
            fmap (.body) (Map.lookup serverDoc.id wsPostSync.drafts.storedDrafts) `shouldBe` Just (DocumentBody "絶対に消えてはいけない下書き")
            migratedDrafts <- readIORef savedDraftsRef
            any (\ sd -> sd.docId == serverDoc.id && sd.body == DocumentBody "絶対に消えてはいけない下書き") migratedDrafts `shouldBe` True

            -- 4. Online POST network failure falls back to local offline document creation
            (envPostFail, _, _) <- mkMockClientEnv (\ _ -> pure (Left "network down"))
            authOnline <- mkAuthenticatedState
            (sFallbackCreate, _) <- runActionQueue envPostFail [DocumentsAct RequestCreateDocument] authOnline
            sFallbackCreate.device.networkStatus `shouldBe` NetworkOffline
            case selectedDocumentMaybe sFallbackCreate of
                Just createdDoc -> isLocalDocumentId createdDoc.id `shouldBe` True
                Nothing         -> expectationFailure "Expected local fallback document on POST network error"

            -- 5. Online SaveCurrentDocument on local- document uses POST and reconciles ID
            (envOnlineSave, reqRefSave, _) <- mkMockClientEnv $ \ httpReq ->
                case (httpReq.method, httpReq.url) of
                    (MethodPost, "/api/documents") -> pure (Right (mkHttpResponse 201 (encodeStrict serverDoc)))
                    (MethodGet, "/api/tags")       -> pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, "/api/folders")    -> pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                    _                              -> pure (Left "unexpected")
            let onlineWithLocal :: ClientState
                onlineWithLocal = withDev (\ dev -> dev { networkStatus = NetworkOnline }) sFallbackCreate
            (sDirectSaved, _) <- runActionQueue envOnlineSave [DocumentsAct SaveCurrentDocument] onlineWithLocal
            selectedDocId sDirectSaved `shouldBe` Just serverDoc.id
            reqsSave <- readIORef reqRefSave
            any (\ r -> r.method == MethodPost && r.url == "/api/documents") reqsSave `shouldBe` True

        it "toggles beforeunload guard, reports IndexedDB write failures, and fixes startup cache race / pending overwrite / head-of-line blocking / offline recovery" $ do
            -- 1. decodeStoreWriteJson & isPermanentSyncError pure checks
            decodeStoreWriteJson "pending_saves" "{\"ok\":true}" `shouldBe` Right ()
            decodeStoreWriteJson "pending_saves" "{\"ok\":false,\"error\":\"quota\"}" `shouldBe` Left "quota"
            isPermanentSyncError (ClientApiError 413 (mkApiError ErrPayloadTooLarge "too large" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientApiError 500 (mkApiError ErrInternalServer "boom" Nothing)) `shouldBe` False
            isPermanentSyncError (ClientApiError 409 (mkApiError ErrConflict "conflict" Nothing)) `shouldBe` False

            -- 2. beforeunload guard transitions on dirty edit -> offline save, and surfaces IndexedDB write failure
            uid <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-p2-1" "文書1"
            doc2 <- mkSampleDocument "doc-p2-2" "文書2"
            guardEventsRef <- newIORef []
            (envGuardBase, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let envGuard :: ClientEnv
                envGuard = envGuardBase
                    { offlineStore = noopOfflineStore
                        { setBeforeUnloadGuard = \ b -> modifyIORef' guardEventsRef (\ xs -> xs <> [b])
                        , putPendingSave       = \ _ -> pure (Left "QuotaExceededError")
                        }
                    }
            authBase <- mkAuthenticatedState
            let cleanSt :: ClientState
                cleanSt = withEditorDoc doc1 $ withDev (\ dev -> dev { networkStatus = NetworkOffline }) authBase
            shouldGuardUnload cleanSt `shouldBe` False
            (sDirty, _) <- runActionQueue envGuard [DocumentsAct (UpdateDraftTitle "未保存タイトル")] cleanSt
            shouldGuardUnload sDirty `shouldBe` True
            (sSavedFail, _) <- runActionQueue envGuard [DocumentsAct SaveCurrentDocument] sDirty
            -- M15 Phase 2: QuotaExceededError keeps beforeunload guard active instead of dropping protection
            shouldGuardUnload sSavedFail `shouldBe` True
            sSavedFail.device.lastError `shouldSatisfy` isJust
            readIORef guardEventsRef `shouldReturn` [True]
            let envGuardOk :: ClientEnv
                envGuardOk = envGuard
                    { offlineStore = envGuard.offlineStore
                        { putPendingSave = \ _ -> pure (Right ())
                        }
                    }
            (sSavedOk, _) <- runActionQueue envGuardOk [DocumentsAct SaveCurrentDocument] sSavedFail
            shouldGuardUnload sSavedOk `shouldBe` False
            readIORef guardEventsRef `shouldReturn` [True, False]

            -- 3. Startup cache race: DocumentsLoaded network error arrives BEFORE OfflineStoreLoaded
            let cachedDoc1 :: CachedDocument
                cachedDoc1 = CachedDocument uid doc1 sampleUtcTime
            wsAuthBase <- expectWorkspace authBase
            (sDocsFailed, _) <- runUpdateStep envGuardBase
                (DocumentsAct (DocumentsLoaded authBase.device.authSessionSeq wsAuthBase.list.listRequestSeq (Left (ClientNetworkError "offline"))))
                authBase
            wsDocsFailed <- expectWorkspace sDocsFailed
            wsDocsFailed.cache.isServingOfflineCache `shouldBe` True
            (sAfterCache, _) <- runUpdateStep envGuardBase
                (OfflineSyncAct (OfflineStoreLoaded authBase.device.authSessionSeq (Right [cachedDoc1]) (Right []) (Right [])))
                sDocsFailed
            wsAfterCache <- expectWorkspace sAfterCache
            map (.id) wsAfterCache.list.documentSummaries `shouldBe` [doc1.id]
            sAfterCache.device.lastError `shouldBe` Nothing

            -- 4. mergeLoadedPendingSaves preserves baseRevision and isLocalCreate from IndexedDB
            localId <- expectRight (mkLocalDocumentId sampleUtcTime 42)
            let rev1 = initialRevisionNumber
                rev2 = nextRevisionNumber rev1
                dbPending :: PendingSyncSave
                dbPending = PendingSyncSave localId uid doc1.title (DocumentBody "old") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing True sampleUtcTime Nothing Nothing
                memPending :: PendingSyncSave
                memPending = PendingSyncSave localId uid doc1.title (DocumentBody "new") FormatMarkdown Nothing emptyTagSet Nothing rev2 Nothing Nothing False sampleLaterUtcTime Nothing Nothing
                mergedPending :: Map.Map DocumentId PendingSyncSave
                mergedPending = mergeLoadedPendingSaves (Map.singleton localId memPending) (Map.singleton localId dbPending)
            fmap (.body) (Map.lookup localId mergedPending) `shouldBe` Just (DocumentBody "new")
            fmap (.baseRevision) (Map.lookup localId mergedPending) `shouldBe` Just rev1
            fmap (.isLocalCreate) (Map.lookup localId mergedPending) `shouldBe` Just True

            -- 5. Head-of-line blocking: 500 on doc1 skips to doc2; 413 on doc1 stashes to syncConflicts and continues to doc2
            let p1 :: PendingSyncSave
                p1 = PendingSyncSave doc1.id uid doc1.title (DocumentBody "edit1") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing False sampleUtcTime Nothing Nothing
                p2 :: PendingSyncSave
                p2 = PendingSyncSave doc2.id uid doc2.title (DocumentBody "edit2") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing False sampleLaterUtcTime Nothing Nothing
                doc2Rev2 :: Document
                doc2Rev2 = withDocRevision rev2 (withDocBody (DocumentBody "edit2") doc2)
            failModeRef <- newIORef (500 :: Int)
            (envHol, _, _) <- mkMockClientEnv $ \ req -> do
                mode <- readIORef failModeRef
                case (req.method, req.url) of
                    (MethodGet, "/api/health") ->
                        pure (Right (mkHttpResponse 200 "{\"status\":\"ok\",\"version\":\"0.1.0\"}"))
                    (MethodPut, "/api/documents/doc-p2-1")
                        | mode == 500 -> pure (Right (mkHttpResponse 500 "{\"error\":\"internal_error\",\"message\":\"temp\"}"))
                        | otherwise   -> pure (Right (mkHttpResponse 413 "{\"error\":\"payload_too_large\",\"message\":\"too big\"}"))
                    (MethodPut, "/api/documents/doc-p2-2") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict doc2Rev2)))
                    (MethodGet, url)
                        | "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary doc2Rev2] 1))))
                        | url == "/api/tags" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | url == "/api/folders" ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise -> pure (Left "unexpected")
                    _ -> pure (Left "unexpected")

            -- 5a. 500 temporary error on doc1 still allows doc2 to sync!
            let queuedTwoMap :: Map.Map DocumentId PendingSyncSave
                queuedTwoMap = Map.fromList [(doc1.id, p1), (doc2.id, p2)]
            fmap (.docId) (nextPendingSyncSaveExcluding (Set.singleton doc1.id) queuedTwoMap) `shouldBe` Just doc2.id
            let queuedTwo :: ClientState
                queuedTwo = withDev (\ dev -> dev { networkStatus = NetworkOnline })
                    $ withWs (\ ws -> ws { sync = ws.sync { pendingSaves = queuedTwoMap } }) authBase
            (sAfter500, _) <- runActionQueue envHol [OfflineSyncAct TriggerSyncQueue] queuedTwo
            wsAfter500 <- expectWorkspace sAfter500
            Map.member doc2.id wsAfter500.sync.pendingSaves `shouldBe` False
            Map.member doc1.id wsAfter500.sync.pendingSaves `shouldBe` True
            Set.member doc1.id wsAfter500.sync.syncSkippedDocIds `shouldBe` True

            -- 5b. 413 permanent error stashes doc1 to syncConflicts instead of blocking queue
            writeIORef failModeRef 413
            (sAfter413, _) <- runActionQueue envHol [OfflineSyncAct TriggerSyncQueue] sAfter500
            wsAfter413 <- expectWorkspace sAfter413
            Map.null wsAfter413.sync.pendingSaves `shouldBe` True
            Map.member doc1.id wsAfter413.sync.syncConflicts `shouldBe` True

            -- 6. Recovery from stuck NetworkOffline via manual TriggerSyncQueue (HealthChecked -> NetworkOnline -> sync)
            let stuckOffline :: ClientState
                stuckOffline = withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { sync = ws.sync { pendingSaves = Map.singleton doc2.id p2 } }) authBase
            (sRecovered, _) <- runActionQueue envHol [OfflineSyncAct TriggerSyncQueue] stuckOffline
            wsRecovered <- expectWorkspace sRecovered
            sRecovered.device.networkStatus `shouldBe` NetworkOnline
            Map.null wsRecovered.sync.pendingSaves `shouldBe` True

            -- 7. Boundary checks for isPermanentSyncError and safe IndexedDB delete ordering on putSyncConflict failure
            isPermanentSyncError (ClientApiError 400 (mkApiError ErrValidation "bad" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientApiError 403 (mkApiError ErrForbidden "denied" Nothing)) `shouldBe` True
            isPermanentSyncError (ClientHttpError 408 "timeout") `shouldBe` False
            isPermanentSyncError (ClientHttpError 429 "rate limited") `shouldBe` False

            delPendingOnFailRef <- newIORef []
            (envFailConflictBase, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            let envFailConflict :: ClientEnv
                envFailConflict = envFailConflictBase
                    { offlineStore = noopOfflineStore
                        { putSyncConflict   = \ _ -> pure (Left "QuotaExceededError")
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingOnFailRef (did :)
                        }
                    }
                syncingForConflict :: ClientState
                syncingForConflict = setAutoDismissNotice jaMessages.noticeSavedOffline $ withWs
                    (\ ws -> ws
                        { sync = ws.sync
                            { syncingDocId = Just doc1.id
                            , syncingItem  = Just p1
                            , pendingSaves = Map.singleton doc1.id p1
                            }
                        }
                    )
                    authBase
            (sConflictFail, _) <- runActionQueue envFailConflict
                [OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq doc1.id (Left (ClientApiError 409 (mkApiError ErrConflict "conflict" Nothing))))]
                syncingForConflict
            readIORef delPendingOnFailRef `shouldReturn` []
            sConflictFail.device.lastError `shouldSatisfy` isJust
            sConflictFail.device.statusNotice `shouldBe` Nothing

            -- 8. SyncItemCompleted preserves newer pendingSaves (mSupersededPending) for both same-ID and local-to-server ID reconciliation
            let p1Newer :: PendingSyncSave
                p1Newer = PendingSyncSave doc1.id uid doc1.title (DocumentBody "同期中に追加保存された本文") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing False sampleLaterUtcTime Nothing Nothing
                doc1Rev2 :: Document
                doc1Rev2 = withDocRevision rev2 (withDocBody (DocumentBody "edit1") doc1)
                syncingSuperseded :: ClientState
                syncingSuperseded = withWs
                    (\ ws -> ws
                        { sync = ws.sync
                            { syncingDocId = Just doc1.id
                            , syncingItem  = Just p1
                            , pendingSaves = Map.singleton doc1.id p1Newer
                            }
                        }
                    )
                    authBase
            putPendingSupersededRef <- newIORef []
            delPendingSupersededRef <- newIORef []
            let envSuperseded :: ClientEnv
                envSuperseded = envFailConflictBase
                    { offlineStore = noopOfflineStore
                        { putPendingSave    = \ ps  -> modifyIORef' putPendingSupersededRef (ps :) >> pure (Right ())
                        , deletePendingSave = \ _ did -> modifyIORef' delPendingSupersededRef (did :)
                        }
                    }
            (sSupSameId, _) <- runUpdateStep envSuperseded
                (OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq doc1.id (Right doc1Rev2)))
                syncingSuperseded
            wsSupSameId <- expectWorkspace sSupSameId
            fmap (.body) (Map.lookup doc1.id wsSupSameId.sync.pendingSaves) `shouldBe` Just (DocumentBody "同期中に追加保存された本文")
            fmap (.baseRevision) (Map.lookup doc1.id wsSupSameId.sync.pendingSaves) `shouldBe` Just rev2
            readIORef delPendingSupersededRef `shouldReturn` []

            let pLocalSent :: PendingSyncSave
                pLocalSent = PendingSyncSave localId uid doc1.title (DocumentBody "初稿") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing True sampleUtcTime Nothing Nothing
                pLocalNewer :: PendingSyncSave
                pLocalNewer = PendingSyncSave localId uid doc1.title (DocumentBody "作成同期中の追記") FormatMarkdown Nothing emptyTagSet Nothing rev1 Nothing Nothing True sampleLaterUtcTime Nothing Nothing
                syncingLocalSup :: ClientState
                syncingLocalSup = withWs
                    (\ ws -> ws
                        { sync = ws.sync
                            { syncingDocId = Just localId
                            , syncingItem  = Just pLocalSent
                            , pendingSaves = Map.singleton localId pLocalNewer
                            }
                        }
                    )
                    authBase
            (sSupLocalId, _) <- runUpdateStep envSuperseded
                (OfflineSyncAct (SyncItemCompleted authBase.device.authSessionSeq localId (Right doc1Rev2)))
                syncingLocalSup
            wsSupLocalId <- expectWorkspace sSupLocalId
            Map.member localId wsSupLocalId.sync.pendingSaves `shouldBe` False
            fmap (.body) (Map.lookup doc1Rev2.id wsSupLocalId.sync.pendingSaves) `shouldBe` Just (DocumentBody "作成同期中の追記")
            fmap (.isLocalCreate) (Map.lookup doc1Rev2.id wsSupLocalId.sync.pendingSaves) `shouldBe` Just False
            fmap (.baseRevision) (Map.lookup doc1Rev2.id wsSupLocalId.sync.pendingSaves) `shouldBe` Just rev2
            readIORef delPendingSupersededRef `shouldReturn` [localId]

        it "prevents self-409 on dirty SyncItemCompleted, blocks concurrent save during sync, and recovers NetworkOnline on HealthChecked" $ do
            doc <- mkSampleDocument "doc-sync-edge" "エッジケース"
            let rev2Doc :: Document
                rev2Doc = withDocumentSummary
                    (\ sm -> sm
                        { revision  = nextRevisionNumber doc.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "オフライン保存分") doc)
            authBase <- mkAuthenticatedState
            (env, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && req.url == "/api/documents/doc-sync-edge"
                    then pure (Right (mkHttpResponse 200 (encodeStrict rev2Doc)))
                    else if req.url == "/api/health"
                        then pure (Right (mkHttpResponse 200 "{\"status\":\"ok\"}"))
                        else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                            then pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary rev2Doc] 1))))
                            else if req.url == "/api/tags"
                                then pure (Right (mkHttpResponse 200 "{\"tags\":[]}"))
                                else if req.url == "/api/folders"
                                    then pure (Right (mkHttpResponse 200 "{\"folders\":[]}"))
                                    else pure (Left "unexpected request")

            -- Queue offline save, then keep typing additional edits while syncing
            let offlineState :: ClientState
                offlineState = withEditorDocAndDraft doc (withDraftBody (DocumentBody "オフライン保存分") (draftFromDocument doc))
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline }) authBase
            (sQueued, _) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) offlineState
            let dirtyDuringSync :: ClientState
                dirtyDuringSync = setActiveDraft
                    (withDraftBody (DocumentBody "オフライン保存分 + 同期中の追記") (activeDraftOrEmpty sQueued))
                    $ withDev (\ dev -> dev { networkStatus = NetworkOnline })
                    $ withWs (\ ws -> ws { sync = ws.sync { syncingDocId = Just doc.id } }) sQueued

            -- Concurrent SaveCurrentDocument is blocked while syncingDocId == Just doc.id
            (sBlocked, actsBlocked) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) dirtyDuringSync
            wsBlocked <- expectWorkspace sBlocked
            actsBlocked `shouldBe` []
            wsBlocked.editor.activeSave `shouldBe` Nothing

            -- SyncItemCompleted updates selectedDocument.revision to r2 while keeping the extra draft edit
            (sAfterSync, _) <- runUpdateStep env (OfflineSyncAct (SyncItemCompleted (mkSessionSeq 1) doc.id (Right rev2Doc))) dirtyDuringSync
            fmap (.revision) (selectedDocumentMaybe sAfterSync) `shouldBe` Just (nextRevisionNumber doc.revision)
            (activeDraftOrEmpty sAfterSync).body `shouldBe` DocumentBody "オフライン保存分 + 同期中の追記"

            -- HealthChecked (Right _) recovers NetworkOnline and auto-syncs pending queue
            writeIORef reqRef []
            (sRecoveredNet, _) <- runActionQueue env [AuthAct (HealthChecked (Right healthOk))] sQueued
            wsRecoveredNet <- expectWorkspace sRecoveredNet
            sRecoveredNet.device.networkStatus `shouldBe` NetworkOnline
            wsRecoveredNet.sync.pendingSaves `shouldBe` Map.empty

        it "fetches latest server revision on ApplyConflictLocalCopy, guards unsaved edits, and preserves error on ConnError cache fallback" $ do
            doc <- mkSampleDocument "doc-conf-apply" "競合反映"
            let serverLatest :: Document
                serverLatest = withDocumentSummary
                    (\ sm -> sm
                        { revision  = nextRevisionNumber doc.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "サーバ最新本文") doc)
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            (env, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodGet && req.url == "/api/documents/doc-conf-apply"
                    then pure (Right (mkHttpResponse 200 (encodeStrict serverLatest)))
                    else pure (Left "unexpected request")

            let conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = PendingSyncSave doc.id uid doc.title (DocumentBody "退避ローカル本文") FormatMarkdown Nothing emptyTagSet Nothing doc.revision Nothing Nothing False sampleUtcTime Nothing Nothing
                    , detectedAt = sampleLaterUtcTime
                    , reason     = jaMessages.errSyncConflictReason
                    , kind       = ConflictRevisionMismatch
                    }

                dirtyState :: ClientState
                dirtyState = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc (withDraftBody (DocumentBody "別の未保存編集") (draftFromDocument doc))
                    $ withWs (\ ws -> ws { sync = ws.sync { syncConflicts = Map.singleton doc.id conflict } }) authBase

            -- Unsaved edits trigger pendingNavigation guard before applying conflict copy
            (sGuarded, actsGuarded) <- runUpdateStep env (OfflineSyncAct (ApplyConflictLocalCopy doc.id)) dirtyState
            actsGuarded `shouldBe` []
            pendingNavigationMaybe sGuarded `shouldBe` Just (NavApplyConflictLocal doc.id)

            -- Confirming discard fetches latest server revision r2 and loads local conflict body as dirty draft
            (sApplied, _) <- runActionQueue env [DocumentsAct ConfirmDiscardNavigation] sGuarded
            fmap (.revision) (selectedDocumentMaybe sApplied) `shouldBe` Just (nextRevisionNumber doc.revision)
            (activeDraftOrEmpty sApplied).body `shouldBe` DocumentBody "退避ローカル本文"
            isCurrentDocumentDirty sApplied `shouldBe` True

            -- DismissSyncConflict clears the conflict record
            (sDismissed, _) <- runUpdateStep env (OfflineSyncAct (DismissSyncConflict doc.id)) sApplied
            wsDismissed <- expectWorkspace sDismissed
            wsDismissed.sync.syncConflicts `shouldBe` Map.empty

            -- Cache fallback preserves lastError when connectionStatus is ConnError
            let errState :: ClientState
                errState = withDev
                    (\ dev -> dev
                        { connectionStatus = ConnError "サーバへ接続できませんでした (down)"
                        , lastError        = Just "サーバへ接続できませんでした (down)"
                        }
                    )
                    $ withWs (\ ws -> ws { cache = ws.cache { cachedDocLru = lruCacheSingleton doc.id (CachedDocument uid doc sampleUtcTime) } }) authBase

                fallbackState :: ClientState
                fallbackState = applyDocumentsResult jaMessages (mkReqSeq 0) (Left (ClientNetworkError "down")) errState
            wsFallback <- expectWorkspace fallbackState
            wsFallback.cache.isServingOfflineCache `shouldBe` True
            fallbackState.device.lastError `shouldBe` Just "サーバへ接続できませんでした (down)"


    describe "M21 Phase 1: Local delete clarity, idempotency replay ghost removal, and TabDocDeleted kind distinction" $ do
        it "labels local-* delete button and confirmation modals clearly as permanent local deletion and closes toolbar menu" $ do
            authBase <- mkAuthenticatedState
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            localDoc <- mkSampleDocument "local-m21-del-1" "ローカル文書"
            let sLocal :: ClientState
                sLocal = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgSoftDelete localDoc.id) } })
                    (applyDocumentCreated jaMessages (Right localDoc) authBase)
                htmlSoft :: Text
                htmlSoft = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLocal (viewClient jaMessages sLocal)))
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.actionDeleteLocalDoc
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteTitle
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteBody
            htmlSoft `shouldSatisfy` Txt.isInfixOf jaMessages.actionConfirmLocalDelete
            htmlSoft `shouldNotSatisfy` Txt.isInfixOf jaMessages.confirmSoftDeleteTitle

            let sLocalPerm :: ClientState
                sLocalPerm = withWs (\ ws -> ws { ui = ws.ui { activeConfirm = Just (DlgPermanentDelete localDoc.id) } }) sLocal
                htmlPerm :: Text
                htmlPerm = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sLocalPerm (viewClient jaMessages sLocalPerm)))
            htmlPerm `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteTitle
            htmlPerm `shouldSatisfy` Txt.isInfixOf jaMessages.confirmLocalDeleteBody
            htmlPerm `shouldNotSatisfy` Txt.isInfixOf jaMessages.confirmPermanentDelBody

            -- RequestPermanentDelete closes toolbarMenuOpen and ConfirmPermanentDelete discards with noticeLocalDocDiscarded
            let sMenuOpen :: ClientState
                sMenuOpen = withWs (\ ws -> ws { ui = ws.ui { activeMenu = Just MenuEditorToolbar } })
                    (applyDocumentCreated jaMessages (Right localDoc) authBase)
            (sReqPerm, _) <- runActionQueue env0 [DocumentsAct (RequestPermanentDelete localDoc.id)] sMenuOpen
            isMenuOpen MenuEditorToolbar sReqPerm `shouldBe` False
            confirmPermanentDeleteMaybe sReqPerm `shouldBe` Just localDoc.id
            (sDiscarded, _) <- runActionQueue env0 [DocumentsAct (ConfirmPermanentDelete localDoc.id)] sReqPerm
            selectedDocumentMaybe sDiscarded `shouldBe` Nothing
            statusNoticeMessage sDiscarded `shouldBe` Just jaMessages.noticeLocalDocDiscarded

        it "removes local-* ghost row, deduplicates totalDocuments, preserves pending body flag, and cleans IndexedDB on idempotencyReplayMismatch" $ do
            authBase <- mkAuthenticatedState
            deletedConflictsRef <- newIORef ([] :: [DocumentId])
            deletedPendingRef <- newIORef ([] :: [DocumentId])
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let envRec :: ClientEnv
                envRec = env0
                    { offlineStore = env0.offlineStore
                        { deleteSyncConflict = \ _ did -> modifyIORef' deletedConflictsRef (did :)
                        , deletePendingSave  = \ _ did -> modifyIORef' deletedPendingRef (did :)
                        }
                    }
            localDoc <- mkSampleDocument "local-m21-ghost-1" "ローカル初稿"
            serverDoc <- mkSampleDocument "doc-m21-server-1" "別タブ保存済み"
            let baseDraft :: EditorDraft
                baseDraft = draftFromDocument localDoc
                localDraft :: EditorDraft
                localDraft = EditorDraft baseDraft.titleInput (DocumentBody "最新ローカル本文") baseDraft.format baseDraft.folderInput baseDraft.tagsInput
                -- Both local-* and serverDoc exist in documentSummaries (duplicate ghost state)
                sSaving :: ClientState
                sSaving = mapActiveEditor
                    (\ ed -> ed
                        { draft                = localDraft
                        , hasPendingEditorBody = True
                        })
                    $ withWs
                        (\ ws -> ws
                            { list   = ws.list
                                { documentSummaries = [toDocumentSummary localDoc, toDocumentSummary serverDoc]
                                , totalDocuments    = 2
                                }
                            , editor = ws.editor
                                { activeSave        = Just (mkActiveSaveOp localDoc localDraft)
                                , openingDocumentId = Just localDoc.id
                                }
                            , drafts = ws.drafts { restoredDraftDocId = Just localDoc.id }
                            }
                        )
                        (applyDocumentCreated jaMessages (Right localDoc) authBase)
            (sAfter, _) <- runActionQueue envRec [DocumentsAct (DocumentSaved sSaving.device.authSessionSeq localDoc.id (Right serverDoc))] sSaving
            wsAfter <- expectWorkspace sAfter
            map (.id) wsAfter.list.documentSummaries `shouldBe` [serverDoc.id]
            wsAfter.list.totalDocuments `shouldBe` 1
            selectedDocId sAfter `shouldBe` Just serverDoc.id
            wsAfter.editor.openingDocumentId `shouldBe` Just serverDoc.id
            wsAfter.drafts.restoredDraftDocId `shouldBe` Just serverDoc.id
            hasPendingBody sAfter `shouldBe` True
            (activeDraftOrEmpty sAfter).body `shouldBe` DocumentBody "最新ローカル本文"
            delConflicts <- readIORef deletedConflictsRef
            delPending <- readIORef deletedPendingRef
            (localDoc.id `elem` delConflicts && serverDoc.id `elem` delConflicts) `shouldBe` True
            (localDoc.id `elem` delPending && serverDoc.id `elem` delPending) `shouldBe` True

        it "distinguishes TabSoftDelete from TabPermanentDelete, preserves syncConflicts/offline trash, and syncs read-only editor" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            (env0, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let envRec :: ClientEnv
                envRec = env0
                    { offlineStore = env0.offlineStore
                        { broadcastTabEvent = \ ev -> modifyIORef' broadcastRef (ev :)
                        }
                    }
            doc <- mkSampleDocument "doc-m21-tab-1" "共有文書"

            -- Round-trip JSON for both delete kinds, legacy JSON without deleteKind, and invalid deleteKind rejection
            let softEv :: TabSyncEvent
                softEv = TabDocDeleted uid doc.id (TabSoftDelete (Just sampleLaterUtcTime))
                permEv :: TabSyncEvent
                permEv = TabDocDeleted uid doc.id TabPermanentDelete
            decodeTabSyncEventJson (encodeTabSyncEventJson softEv) `shouldBe` Just softEv
            decodeTabSyncEventJson (encodeTabSyncEventJson permEv) `shouldBe` Just permEv
            let legacyDeletedJson :: Text
                legacyDeletedJson = "{\"type\":\"doc_deleted\",\"ownerId\":\"user-alice\",\"docId\":\"doc-m21-tab-1\"}"
            decodeTabSyncEventJson legacyDeletedJson `shouldBe` Just permEv
            let invalidDeletedJson :: Text
                invalidDeletedJson = "{\"type\":\"doc_deleted\",\"ownerId\":\"user-alice\",\"docId\":\"doc-m21-tab-1\",\"deleteKind\":\"bogus\"}"
            decodeTabSyncEventJson invalidDeletedJson `shouldBe` Nothing

            -- DocumentSoftDeleted broadcasts TabSoftDelete with deletedAt
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
            (_, _) <- runActionQueue envRec [DocumentsAct (DocumentSoftDeleted authBase.device.authSessionSeq doc.id (Right trashedDoc))] authBase
            broadcasts <- readIORef broadcastRef
            broadcasts `shouldSatisfy` elem softEv

            -- TabSoftDelete preserves syncConflicts, marks cached doc/summary trashed, and syncs clean selected doc to read-only
            let conflictSave :: PendingSyncSave
                conflictSave = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = DocumentBody "退避本文"
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Nothing
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                conflict :: SyncConflict
                conflict = SyncConflict
                    { docId      = doc.id
                    , ownerId    = uid
                    , localSave  = conflictSave
                    , detectedAt = sampleUtcTime
                    , reason     = "conflict"
                    , kind       = ConflictRevisionMismatch
                    }
                cachedDoc :: CachedDocument
                cachedDoc = CachedDocument uid doc sampleUtcTime
                sWithConflict :: ClientState
                sWithConflict = withEditorDoc doc
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { list  = ws.list
                                { documentSummaries = [toDocumentSummary doc]
                                , totalDocuments    = 1
                                }
                            , cache = ws.cache
                                { isServingOfflineCache = True
                                , cachedDocLru          = lruCacheSingleton doc.id cachedDoc
                                , cachedDocSummaries    = Map.singleton doc.id (toCachedDocumentSummary cachedDoc)
                                }
                            , sync  = ws.sync { syncConflicts = Map.singleton doc.id conflict }
                            }
                        )
                        authBase
            writeIORef cmdRef []
            (sSoft, _) <- runActionQueue envRec [OfflineSyncAct (TabEventReceived softEv)] sWithConflict
            wsSoft <- expectWorkspace sSoft
            Map.member doc.id wsSoft.sync.syncConflicts `shouldBe` True
            lruMember doc.id wsSoft.cache.cachedDocLru `shouldBe` True
            Map.member doc.id wsSoft.cache.cachedDocSummaries `shouldBe` True
            fmap (\ cd -> cd.document.deletedAt) (lruLookup doc.id wsSoft.cache.cachedDocLru) `shouldBe` Just (Just sampleLaterUtcTime)
            fmap (\ cs -> cs.summary.deletedAt) (Map.lookup doc.id wsSoft.cache.cachedDocSummaries) `shouldBe` Just (Just sampleLaterUtcTime)
            fmap (.deletedAt) (selectedDocumentMaybe sSoft) `shouldBe` Just (Just sampleLaterUtcTime)
            sSoft.device.editorSyncVersion `shouldBe` (sWithConflict.device.editorSyncVersion + 1)
            cmdsAfterSoft <- readIORef cmdRef
            let hasReadOnlySet :: EditorCommand -> Bool
                hasReadOnlySet (CmdSyncDocument payload) = payload.readOnly
                hasReadOnlySet _                         = False
            cmdsAfterSoft `shouldSatisfy` any hasReadOnlySet
            -- Active filter hides trashed summary, while trashed filter displays it from offline cache
            wsSoft.list.documentSummaries `shouldBe` []
            (sTrashView, _) <- runActionQueue envRec [DocumentsAct (RequestStatusFilter StatusTrashed)] sSoft
            wsTrashView <- expectWorkspace sTrashView
            map (.id) wsTrashView.list.documentSummaries `shouldBe` [doc.id]

            -- Dirty selected document is protected from overwriting deletedAt on TabSoftDelete
            let sDirtyOffline :: ClientState
                sDirtyOffline = mapActiveEditor (\ ed -> ed { metaDirty = True }) sWithConflict
            (sSoftDirty, _) <- runActionQueue envRec [OfflineSyncAct (TabEventReceived softEv)] sDirtyOffline
            fmap (.deletedAt) (selectedDocumentMaybe sSoftDirty) `shouldBe` Just Nothing

            -- TabPermanentDelete removes syncConflicts and cached entries
            (sPerm, _) <- runActionQueue envRec [OfflineSyncAct (TabEventReceived permEv)] sSoft
            wsPerm <- expectWorkspace sPerm
            Map.member doc.id wsPerm.sync.syncConflicts `shouldBe` False
            lruMember doc.id wsPerm.cache.cachedDocLru `shouldBe` False
            Map.member doc.id wsPerm.cache.cachedDocSummaries `shouldBe` False


    describe "Cross-device same-document reopen and refresh sync" $ do
        it "refreshes server-updated content when returning to list and reopening the same document online, and on RefreshAll / BrowserPopState" $ do
            session <- mkSampleAuthSession "user-reopen" "reopen" (Just "再取得テスト")
            docV1 <- mkSampleDocument "doc-reopen-1" "初版タイトル"
            v2Title <- expectRight (mkDocumentTitle "PC編集後タイトル")
            let docV2 :: Document
                docV2 = withDocumentSummary
                    (\ sm -> sm
                        { title     = v2Title
                        , revision  = nextRevisionNumber docV1.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "# 更新後\nPCから保存した最新本文") docV1)
            serverDocRef <- newIORef docV1
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-1") -> do
                    cur <- readIORef serverDocRef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/health") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict healthOk)))
                (MethodGet, "/api/documents") -> do
                    cur <- readIORef serverDocRef
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary cur] 1))))
                (MethodGet, "/api/tags") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                (MethodGet, "/api/folders") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))

            -- 1. Open v1 on smartphone, return to list, then update to v2 on PC
            let s0 :: ClientState
                s0 = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary docV1]
                            , totalDocuments    = 1
                            }
                        }
                    )
                    (mkAuthenticatedStateFor session)
            (sOpenedV1, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docV1.id)] s0
            (sList, _) <- runActionQueue env [DocumentsAct ReturnToList] sOpenedV1
            wsList <- expectWorkspace sList
            wsList.editor.mobilePane `shouldBe` PaneList
            selectedDocId sList `shouldBe` Just docV1.id

            writeIORef serverDocRef docV2
            writeIORef reqRef []
            writeIORef cmdRef []

            -- 2. Reopening the same document opens editor immediately and refreshes to v2
            (sStep1, stepActs) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docV1.id)) sList
            wsStep1 <- expectWorkspace sStep1
            wsStep1.editor.mobilePane `shouldBe` PaneEditor
            (sReopened, _) <- runActionQueue env stepActs sStep1
            wsReopened <- expectWorkspace sReopened
            fmap (.body) (selectedDocumentMaybe sReopened) `shouldBe` Just docV2.body
            fmap (.title) (selectedDocumentMaybe sReopened) `shouldBe` Just v2Title
            (activeDraftOrEmpty sReopened).body `shouldBe` docV2.body
            (activeDraftOrEmpty sReopened).titleInput `shouldBe` toText v2Title
            map (.title) wsReopened.list.documentSummaries `shouldBe` [v2Title]
            reqs <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents/doc-reopen-1") reqs `shouldBe` True
            cmds <- readIORef cmdRef
            let isV2ResetSync :: EditorCommand -> Bool
                isV2ResetSync (CmdSyncDocument p) = p.body == toText docV2.body && p.resetHistory
                isV2ResetSync _                   = False
            any isV2ResetSync cmds `shouldBe` True

            -- 3. RefreshAll also refreshes the clean selected document, and BrowserPopState from PaneList does the same
            let docV3 :: Document
                docV3 = withDocRevision (nextRevisionNumber docV2.revision) (withDocBody (DocumentBody "RefreshAll最新本文") docV2)
            writeIORef serverDocRef docV3
            writeIORef reqRef []
            (sAfterRefresh, _) <- runActionQueue env [AuthAct RefreshAll] sReopened
            fmap (.body) (selectedDocumentMaybe sAfterRefresh) `shouldBe` Just docV3.body
            (activeDraftOrEmpty sAfterRefresh).body `shouldBe` docV3.body

            let docV4 :: Document
                docV4 = withDocRevision (nextRevisionNumber docV3.revision) (withDocBody (DocumentBody "PopState最新本文") docV3)
            (sBackToList, _) <- runActionQueue env [DocumentsAct ReturnToList] sAfterRefresh
            writeIORef serverDocRef docV4
            (sAfterPop, _) <- runActionQueue env [LifecycleAct (BrowserPopState "/documents/doc-reopen-1")] sBackToList
            wsAfterPop <- expectWorkspace sAfterPop
            wsAfterPop.editor.mobilePane `shouldBe` PaneEditor
            fmap (.body) (selectedDocumentMaybe sAfterPop) `shouldBe` Just docV4.body

        it "opens locally held document immediately without network calls when offline, offline-cached, or pending sync, and never overwrites dirty edits" $ do
            session <- mkSampleAuthSession "user-reopen-off" "reopenoff" (Just "オフライン再オープン")
            docV1 <- mkSampleDocument "doc-reopen-off-1" "ローカル版"
            let docV2 :: Document
                docV2 = withDocRevision (nextRevisionNumber docV1.revision) (withDocBody (DocumentBody "サーバ側更新") docV1)
            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-off-1") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict docV2)))
                _ ->
                    pure (Left "network unreachable")

            -- 1. Offline reopen opens immediately with zero HTTP requests
            let sOfflineList :: ClientState
                sOfflineList = withEditorDoc docV1
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) (mkAuthenticatedStateFor session)
            writeIORef reqRef []
            (sOfflineOpened, actsOff) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docV1.id)) sOfflineList
            wsOfflineOpened <- expectWorkspace sOfflineOpened
            wsOfflineOpened.editor.mobilePane `shouldBe` PaneEditor
            fmap (.body) (selectedDocumentMaybe sOfflineOpened) `shouldBe` Just docV1.body
            actsOff `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 2. ModeOffline reopen also opens immediately with zero HTTP requests
            let sAuthCachedList :: ClientState
                sAuthCachedList = withDev (\ dev -> dev { networkStatus = NetworkOnline })
                    $ modifyWorkspaceMode (const (ModeOffline session.user)) sOfflineList
            writeIORef reqRef []
            (sCachedOpened, actsCached) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docV1.id)) sAuthCachedList
            wsCachedOpened <- expectWorkspace sCachedOpened
            wsCachedOpened.editor.mobilePane `shouldBe` PaneEditor
            fmap (.body) (selectedDocumentMaybe sCachedOpened) `shouldBe` Just docV1.body
            actsCached `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 3. Document with pending local save is never overwritten by server refresh
            let pendingItem :: PendingSyncSave
                pendingItem = PendingSyncSave
                    { docId         = docV1.id
                    , ownerId       = session.user.id
                    , title         = docV1.title
                    , body          = DocumentBody "未同期ローカル本文"
                    , format        = docV1.format
                    , folder        = docV1.folder
                    , tags          = docV1.tags
                    , isPinned      = Nothing
                    , baseRevision  = docV1.revision
                    , baseUpdatedAt = Just docV1.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                sWithPending :: ClientState
                sWithPending = withEditorDoc (withDocBody (DocumentBody "未同期ローカル本文") docV1)
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor { mobilePane = PaneList }
                            , sync   = ws.sync { pendingSaves = Map.singleton docV1.id pendingItem }
                            }
                        )
                        (mkAuthenticatedStateFor session)
            writeIORef reqRef []
            (sPendingOpened, actsPending) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docV1.id)) sWithPending
            wsPendingOpened <- expectWorkspace sPendingOpened
            wsPendingOpened.editor.mobilePane `shouldBe` PaneEditor
            (activeDraftOrEmpty sPendingOpened).body `shouldBe` DocumentBody "未同期ローカル本文"
            actsPending `shouldBe` []
            readIORef reqRef `shouldReturn` []

            -- 4. If user starts editing while refresh GET is in flight, arriving response must not overwrite dirty draft
            let sOnlineList :: ClientState
                sOnlineList = withEditorDoc docV1
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneList } }) (mkAuthenticatedStateFor session)
            (sInFlight, refreshActs) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docV1.id)) sOnlineList
            (sEditedMidFlight, _) <- runActionQueue env [DocumentsAct (UpdateDraftTitle "入力中タイトル")] sInFlight
            (sAfterLateRefresh, _) <- runActionQueue env refreshActs sEditedMidFlight
            (activeDraftOrEmpty sAfterLateRefresh).titleInput `shouldBe` "入力中タイトル"
            (activeDraftOrEmpty sAfterLateRefresh).body `shouldBe` docV1.body

            -- 5. Transient network error on refresh preserves locally held document without error interruption
            (envNetErr, _, _) <- mkMockClientEnv (\ _ -> pure (Left "transient network failure"))
            (sAfterNetErr, _) <- runActionQueue envNetErr [DocumentsAct (RequestOpenDocument docV1.id)] sOnlineList
            wsAfterNetErr <- expectWorkspace sAfterNetErr
            wsAfterNetErr.editor.mobilePane `shouldBe` PaneEditor
            fmap (.body) (selectedDocumentMaybe sAfterNetErr) `shouldBe` Just docV1.body
            sAfterNetErr.device.lastError `shouldBe` Nothing

            -- 6. Server 404 on clean refresh clears deleted document and returns to list
            (envNotFound, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-off-1") ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "Document not found" Nothing))))
                (MethodGet, "/api/documents") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                _ ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
            (sAfter404, _) <- runActionQueue envNotFound [DocumentsAct (RequestOpenDocument docV1.id)] sOnlineList
            wsAfter404 <- expectWorkspace sAfter404
            selectedDocumentMaybe sAfter404 `shouldBe` Nothing
            wsAfter404.editor.mobilePane `shouldBe` PaneList
            sAfter404.device.lastError `shouldSatisfy` isJust

        it "handles AuthSessionRevalidated refresh, stale refreshSeq races (save/doc-switch), metadata-only preservation, trash removal, and draft reconciliation" $ do
            session <- mkSampleAuthSession "user-reopen-edge" "reopenedge" (Just "境界検証")
            docA <- mkSampleDocument "doc-reopen-edge-a" "文書A"
            docB <- mkSampleDocument "doc-reopen-edge-b" "文書B"
            metaTitle <- expectRight (mkDocumentTitle "メタのみ更新タイトル")
            let docAV2 :: Document
                docAV2 = withDocumentSummary
                    (\ sm -> sm
                        { lifecycle = DocActive docA.isPinned
                        , revision  = nextRevisionNumber docA.revision
                        , updatedAt = sampleLaterUtcTime
                        })
                    (withDocBody (DocumentBody "最新版A本文") docA)

                docAMetaOnly :: Document
                docAMetaOnly = withDocumentSummary
                    (\ sm -> sm
                        { title     = metaTitle
                        , lifecycle = DocActive docA.isPinned
                        , updatedAt = sampleLaterUtcTime
                        })
                    docA

                docATrashed :: Document
                docATrashed = withDocDeletedAt (Just sampleLaterUtcTime) docA
            serverDocARef <- newIORef docAV2
            (env, _, cmdRef) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/documents/doc-reopen-edge-a") -> do
                    cur <- readIORef serverDocARef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/documents/doc-reopen-edge-b") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict docB)))
                (MethodPut, "/api/documents/doc-reopen-edge-a") -> do
                    cur <- readIORef serverDocARef
                    pure (Right (mkHttpResponse 200 (encodeStrict cur)))
                (MethodGet, "/api/documents") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA, toDocumentSummary docB] 2))))
                (MethodGet, "/api/tags") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                (MethodGet, "/api/folders") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                _ ->
                    pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "not found" Nothing))))

            -- 1. ModeOffline -> AuthSessionRevalidated with empty pendingSaves refreshes clean selected document
            let sOfflineCached :: ClientState
                sOfflineCached = setAutoDismissNotice jaMessages.noticeOpenedFromCache
                    $ withEditorDoc docA
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ modifyWorkspaceMode (const (ModeOffline session.user))
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) (mkAuthenticatedStateFor session)
            writeIORef serverDocARef docAV2
            (sRevalidated, _) <- runActionQueue env [AuthAct (AuthSessionRevalidated (mkSessionSeq 1) False (Right session))] sOfflineCached
            fmap (.body) (selectedDocumentMaybe sRevalidated) `shouldBe` Just docAV2.body
            (activeDraftOrEmpty sRevalidated).body `shouldBe` docAV2.body

            -- 2. Stale SelectedDocumentRefreshed arriving after a newer save does NOT roll back to v1
            let sCleanA :: ClientState
                sCleanA = withEditorDoc docA
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) (mkAuthenticatedStateFor session)
            writeIORef serverDocARef docA
            (sAfterFirstReq, staleRefreshActs) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docA.id)) sCleanA
            writeIORef serverDocARef docAV2
            (sSavedV2, _) <- runActionQueue env [DocumentsAct (UpdateDraftTitle "保存テスト"), DocumentsAct SaveCurrentDocument] sAfterFirstReq
            fmap (.body) (selectedDocumentMaybe sSavedV2) `shouldBe` Just docAV2.body
            (sAfterStaleSave, _) <- runActionQueue env staleRefreshActs sSavedV2
            fmap (.body) (selectedDocumentMaybe sAfterStaleSave) `shouldBe` Just docAV2.body
            (activeDraftOrEmpty sAfterStaleSave).body `shouldBe` docAV2.body

            -- 3. Stale SelectedDocumentRefreshed arriving after switching A -> B -> A(v2) does NOT roll back
            writeIORef serverDocARef docA
            (sBeforeSwitch, staleSwitchActs) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docA.id)) sCleanA
            writeIORef serverDocARef docAV2
            (sSwitchedBack, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docB.id), DocumentsAct (RequestOpenDocument docA.id)] sBeforeSwitch
            fmap (.body) (selectedDocumentMaybe sSwitchedBack) `shouldBe` Just docAV2.body
            (sAfterStaleSwitch, _) <- runActionQueue env staleSwitchActs sSwitchedBack
            fmap (.body) (selectedDocumentMaybe sAfterStaleSwitch) `shouldBe` Just docAV2.body

            -- 4. Duplicate refresh ignores earlier refreshSeq
            writeIORef serverDocARef docA
            (sDup1, dupActs1) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docA.id)) sCleanA
            writeIORef serverDocARef docAV2
            (sDup2, dupActs2) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docA.id)) sDup1
            (sAfterDup2, _) <- runActionQueue env dupActs2 sDup2
            (sAfterDup1, _) <- runActionQueue env dupActs1 sAfterDup2
            fmap (.body) (selectedDocumentMaybe sAfterDup1) `shouldBe` Just docAV2.body

            -- 5. Metadata-only refresh preserves canUndo, canRedo, cursor/editorStats, and skips CmdSyncDocument
            let customStats :: EditorStats
                customStats = EditorStats
                    { lineCount          = 2
                    , charCount          = 6
                    , cursorLine         = 2
                    , cursorCol          = 3
                    , selectionStart     = 5
                    , selectionEnd       = 6
                    , codePointCount     = 6
                    , selectedCodePoints = 1
                    , selectionCount     = 1
                    }
                sWithCursor :: ClientState
                sWithCursor = mapActiveEditor
                    (\ ed -> ed
                        { canUndo     = True
                        , canRedo     = True
                        , editorStats = customStats
                        })
                    sCleanA
            writeIORef serverDocARef docAMetaOnly
            writeIORef cmdRef []
            (sMetaRefreshed, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] sWithCursor
            fmap (.title) (selectedDocumentMaybe sMetaRefreshed) `shouldBe` Just metaTitle
            (activeDraftOrEmpty sMetaRefreshed).titleInput `shouldBe` toText metaTitle
            canEditorUndo sMetaRefreshed `shouldBe` True
            canEditorRedo sMetaRefreshed `shouldBe` True
            activeEditorStatsOrEmpty sMetaRefreshed `shouldBe` customStats
            metaCmds <- readIORef cmdRef
            let isNonDocLinkSyncCmd :: EditorCommand -> Bool
                isNonDocLinkSyncCmd CmdSyncDocLinkCandidates{} = False
                isNonDocLinkSyncCmd _                          = True
            filter isNonDocLinkSyncCmd metaCmds `shouldBe` []

            -- 6. Remote soft-delete removes doc from active list, decrements totalDocuments, preserves documentsNextCursor, and syncs readOnly editor
            curKeep <- expectRight (mkListCursor "cur_remote_del_keep")
            let sActiveList :: ClientState
                sActiveList = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries   = [toDocumentSummary docA, toDocumentSummary docB]
                            , totalDocuments      = 2
                            , documentsNextCursor = Just curKeep
                            }
                        }
                    )
                    sCleanA
            writeIORef serverDocARef docATrashed
            writeIORef cmdRef []
            (sTrashedRefreshed, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] sActiveList
            wsTrashedRefreshed <- expectWorkspace sTrashedRefreshed
            map (.id) wsTrashedRefreshed.list.documentSummaries `shouldBe` [docB.id]
            wsTrashedRefreshed.list.totalDocuments `shouldBe` 1
            wsTrashedRefreshed.list.documentsNextCursor `shouldBe` Just curKeep
            fmap (.deletedAt) (selectedDocumentMaybe sTrashedRefreshed) `shouldBe` Just (Just sampleLaterUtcTime)
            cmdsTrash <- readIORef cmdRef
            let isReadOnlySync :: EditorCommand -> Bool
                isReadOnlySync (CmdSyncDocument p) = p.readOnly && not p.resetHistory
                isReadOnlySync _                   = False
            any isReadOnlySync cmdsTrash `shouldBe` True

            -- 7. Unapplied draft on trashed doc: remote restore triggers RestoreLocalDraft, while remote 404 rescues into orphanedDrafts
            let storedDraftA :: StoredDraft
                storedDraftA = StoredDraft
                    { docId         = docA.id
                    , ownerId       = Just session.user.id
                    , titleInput    = toText docA.title
                    , body          = DocumentBody "退避ドラフト本文"
                    , format        = docA.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = docA.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
                sTrashedWithDraft :: ClientState
                sTrashedWithDraft = withWs
                    (\ ws -> ws
                        { drafts = ws.drafts
                            { storedDrafts     = Map.singleton docA.id storedDraftA
                            , staleDraftPrompt = Just storedDraftA
                            }
                        }
                    )
                    sTrashedRefreshed
            writeIORef serverDocARef docA
            (sRestoredDraft, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument docA.id)] sTrashedWithDraft
            wsRestoredDraft <- expectWorkspace sRestoredDraft
            (activeDraftOrEmpty sRestoredDraft).body `shouldBe` DocumentBody "退避ドラフト本文"
            wsRestoredDraft.drafts.restoredDraftDocId `shouldBe` Just docA.id
            wsRestoredDraft.drafts.staleDraftPrompt `shouldBe` Nothing

            (env404WithDraft, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 404 (encodeStrict (mkApiError ErrNotFound "Document not found" Nothing)))))
            (sOrphaned404, _) <- runActionQueue env404WithDraft [DocumentsAct (RequestOpenDocument docA.id)] sTrashedWithDraft
            wsOrphaned404 <- expectWorkspace sOrphaned404
            selectedDocumentMaybe sOrphaned404 `shouldBe` Nothing
            Map.member docA.id wsOrphaned404.drafts.orphanedDrafts `shouldBe` True
            Map.member docA.id wsOrphaned404.drafts.storedDrafts `shouldBe` True


    describe "M54 Phase 2: Multi-device user preferences & cursor sync, device-local separation, and 409 merge" $ do
        it "builds preferences/cursor API requests, preserves local-only writingGoals & device-local fields, and merges cursors LWW" $ do
            csrf <- mkSampleCsrfToken
            uidAlice <- mkSampleUserId "user-alice"
            docSrv <- expectRight (mkDocumentId "doc-srv-m54")
            docLocal <- expectRight (mkDocumentId "local-m54-draft")

            -- 1. API request builders
            let getPrefsReq :: HttpRequest
                getPrefsReq = buildGetUserPreferencesRequest defaultApiBaseUrl
            getPrefsReq.method `shouldBe` MethodGet
            getPrefsReq.url `shouldBe` "/api/me/preferences"

            let putPrefsReq :: HttpRequest
                putPrefsReq = buildUpdateUserPreferencesRequest defaultApiBaseUrl csrf
                    (Prefs.UpdateUserPreferencesRequest (Just 3) Prefs.emptyUserPreferencesPayload)
            putPrefsReq.method `shouldBe` MethodPut
            putPrefsReq.url `shouldBe` "/api/me/preferences"
            lookup csrfHeaderName putPrefsReq.headers `shouldBe` Just (toText csrf)

            let getCursorsReq :: HttpRequest
                getCursorsReq = buildListUserCursorPositionsRequest defaultApiBaseUrl
            getCursorsReq.method `shouldBe` MethodGet
            getCursorsReq.url `shouldBe` "/api/me/cursors"

            let putCursorsReq :: HttpRequest
                putCursorsReq = buildUpsertUserCursorPositionsRequest defaultApiBaseUrl csrf
                    (Prefs.BatchUpsertCursorsRequest [Prefs.SyncedCursorPosition docSrv 42 180 sampleLaterUtcTime])
            putCursorsReq.method `shouldBe` MethodPut
            putCursorsReq.url `shouldBe` "/api/me/cursors"
            lookup csrfHeaderName putCursorsReq.headers `shouldBe` Just (toText csrf)

            -- 2. DisplaySettings 12-synced vs 13-device-local separation
            let customDeviceLocal :: DisplaySettings
                customDeviceLocal = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme      = ThemeLight
                        , fontFamily = FontFamilyMono
                        }
                    , device = defaultDeviceLayoutPrefs
                        { layoutDensity         = DensityCompact
                        , mdHelperCollapsed     = True
                        , extQuickBarMode       = ExtQuickBarCollapsed
                        , mobileToolbarPosition = ToolbarBottomLeft
                        , sidebarCollapsed      = True
                        , splitRatioPercent     = 64
                        , syncDisplaySettings   = False
                        }
                    }
                remoteSynced :: Prefs.SyncedDisplaySettings
                remoteSynced = Prefs.defaultSyncedDisplaySettings
                    { Prefs.theme      = ThemeDark
                    , Prefs.fontFamily = FontFamilySerif
                    }
                applied :: DisplaySettings
                applied = applySyncedDisplaySettings remoteSynced customDeviceLocal
            extractSyncedDisplaySettings applied `shouldBe` remoteSynced
            applied.synced.theme `shouldBe` ThemeDark
            applied.synced.fontFamily `shouldBe` FontFamilySerif
            applied.device.layoutDensity `shouldBe` DensityCompact
            applied.device.mdHelperCollapsed `shouldBe` True
            applied.device.extQuickBarMode `shouldBe` ExtQuickBarCollapsed
            applied.device.mobileToolbarPosition `shouldBe` ToolbarBottomLeft
            applied.device.sidebarCollapsed `shouldBe` True
            applied.device.splitRatioPercent `shouldBe` 64
            applied.device.syncDisplaySettings `shouldBe` False

            let guestBaseline :: DisplaySettings
                guestBaseline = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeLight, fontFamily = FontFamilySans } }
                scrubbed :: DisplaySettings
                scrubbed = resetSyncedDisplayToBaseline guestBaseline applied
            scrubbed.synced.theme `shouldBe` ThemeLight
            scrubbed.synced.fontFamily `shouldBe` FontFamilySans
            scrubbed.device.mobileToolbarPosition `shouldBe` ToolbarBottomLeft
            scrubbed.device.splitRatioPercent `shouldBe` 64
            scrubbed.device.syncDisplaySettings `shouldBe` False

            -- 3. UserExtensionPrefs <-> UserPreferencesPayload keeps local-* writingGoals local-only
            let localPrefs :: UserExtensionPrefs
                localPrefs = UserExtensionPrefs
                    { enabledIds        = Set.singleton (ExtensionId "ruby-tools")
                    , commandParams     = Map.singleton (ExtensionId "markdown-formatter", CommandId "insert-toc") (Map.singleton "max_depth" "3")
                    , customShortcuts   = Map.singleton (TargetBuiltin ScBold) (OverrideChord (KeyChord True False True (KeyLetter 'B')))
                    , keyboardMacros    = upsertRecordedMacro quickSlotId "クイック" [MacroInsertText "abc"] defaultMacroStore
                    , writingGoals      = Map.fromList [(docSrv, 5000), (docLocal, 1200)]
                    , savedSearches     = []
                    , pinnedQuickCommands = Nothing
                    , saveHookCommands    = []
                    , syncedDisplay     = Just remoteSynced
                    , prefsVersion      = 2
                    , prefsDirty        = True
                    , lastSyncedPayload = Nothing
                    }
                serverPayload :: Prefs.UserPreferencesPayload
                serverPayload = userExtensionPrefsToServerPayload localPrefs
            Map.lookup docSrv serverPayload.writingGoals `shouldBe` Just 5000
            Map.member docLocal serverPayload.writingGoals `shouldBe` False
            let restored :: UserExtensionPrefs
                restored = serverPayloadToUserExtensionPrefs 4 serverPayload (Map.singleton docLocal 1200)
            Map.lookup docSrv restored.writingGoals `shouldBe` Just 5000
            Map.lookup docLocal restored.writingGoals `shouldBe` Just 1200
            restored.prefsVersion `shouldBe` 4
            restored.prefsDirty `shouldBe` False
            restored.syncedDisplay `shouldBe` Just remoteSynced

            -- 4. LWW cursor merge
            let localPosNewer :: DocumentCursorPosition
                localPosNewer = DocumentCursorPosition uidAlice docSrv 100 300 sampleLaterUtcTime emptyLocalCursorContinuity
                srvPosOlder :: Prefs.SyncedCursorPosition
                srvPosOlder = Prefs.SyncedCursorPosition docSrv 20 50 sampleUtcTime
                (keptLocal, updatedNone) = mergeServerCursorPositions uidAlice [srvPosOlder] (Map.singleton docSrv localPosNewer)
            fmap (.cursorOffset) (Map.lookup docSrv keptLocal) `shouldBe` Just 100
            updatedNone `shouldBe` []
            let srvPosNewer :: Prefs.SyncedCursorPosition
                srvPosNewer = Prefs.SyncedCursorPosition docSrv 240 600 (addUTCTime 60 sampleLaterUtcTime)
                (adoptedSrv, updatedOne) = mergeServerCursorPositions uidAlice [srvPosNewer] (Map.singleton docSrv localPosNewer)
            fmap (.cursorOffset) (Map.lookup docSrv adoptedSrv) `shouldBe` Just 240
            length updatedOne `shouldBe` 1

        it "reconciles server preferences in both arrival orders, upgrades v0 local prefs, merges offline dirty changes, and retries 409 conflicts" $ do
            uidAlice <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-m54-sync-1" "設定同期テスト"
            authBase <- mkAuthenticatedState
            let remoteDisp :: Prefs.SyncedDisplaySettings
                remoteDisp = Prefs.defaultSyncedDisplaySettings
                    { Prefs.theme      = ThemeDark
                    , Prefs.fontFamily = FontFamilySerif
                    }
                remotePayloadV2 :: Prefs.UserPreferencesPayload
                remotePayloadV2 = Prefs.UserPreferencesPayload
                    { Prefs.display           = Just remoteDisp
                    , Prefs.enabledExtensions = ["ruby-tools", "markdown-formatter"]
                    , Prefs.extensionParams   = Map.empty
                    , Prefs.customShortcuts   = Map.singleton "builtin:bold" (Just "Mod+Shift+B")
                    , Prefs.keyboardMacros    = Just (upsertRecordedMacro quickSlotId "クイック" [MacroInsertText "srv"] defaultMacroStore)
                    , Prefs.writingGoals      = Map.singleton doc1.id 4000
                    , Prefs.savedSearches     = []
                    , Prefs.quickBarCommands  = Nothing
                    , Prefs.saveHookCommands  = []
                    }
                remoteRespV2 :: Prefs.UserPreferencesResponse
                remoteRespV2 = Prefs.UserPreferencesResponse
                    { Prefs.version     = clampNonNegativeInt 2
                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                    , Prefs.preferences = remotePayloadV2
                    }

            -- A. Server response arrives BEFORE IndexedDB UserExtensionPrefsLoaded -> buffered and applied once local load completes
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/me/preferences") ->
                        case req.body >>= Aeson.decodeStrict' of
                            Just (putReq :: Prefs.UpdateUserPreferencesRequest) ->
                                pure $ Right $ mkHttpResponse 200 $ encodeStrict $ Prefs.UserPreferencesResponse
                                    { Prefs.version     = clampNonNegativeInt (maybe 1 (+ 1) putReq.baseVersion)
                                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                                    , Prefs.preferences = putReq.preferences
                                    }
                            Nothing ->
                                pure (Right (mkHttpResponse 400 "{}"))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings   = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        , putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        }
                    }
            (stBuffered, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right remoteRespV2)) ]
                authBase
            wsBuffered <- expectWorkspace stBuffered
            wsBuffered.account.prefsSync.prefsPendingServerResp `shouldBe` Just remoteRespV2
            stBuffered.device.displaySettings.synced.theme `shouldBe` ThemeSystem

            (stReconciled, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsBuffered.account.prefsSync.userPrefsMutationSeq uidAlice (Right Nothing)) ]
                stBuffered
            wsReconciled <- expectWorkspace stReconciled
            wsReconciled.account.prefsSync.prefsPendingServerResp `shouldBe` Nothing
            wsReconciled.account.prefsSync.prefsLocalLoaded `shouldBe` True
            wsReconciled.account.prefsSync.prefsServerLoaded `shouldBe` True
            wsReconciled.account.prefsSync.prefsVersion `shouldBe` 2
            wsReconciled.account.prefsSync.prefsDirty `shouldBe` False
            stReconciled.device.displaySettings.synced.theme `shouldBe` ThemeDark
            stReconciled.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            Map.lookup doc1.id wsReconciled.editor.writingStats.writingGoals `shouldBe` Just 4000
            Map.member (TargetBuiltin ScBold) wsReconciled.tools.customShortcuts `shouldBe` True
            wsReconciled.account.prefsSync.prefsSyncStatus `shouldBe` PrefsSyncSynced 2 (Just sampleLaterUtcTime)

            -- B. Brand-new v0 user with default settings does NOT trigger unnecessary PUT; pre-M54 v0 user with customizations DOES migrate to v1
            writeIORef reqRef []
            wsAuthBase <- expectWorkspace authBase
            let v0Resp :: Prefs.UserPreferencesResponse
                v0Resp = Prefs.UserPreferencesResponse zeroNonNegativeInt Nothing Prefs.emptyUserPreferencesPayload
            (stFreshV0, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsAuthBase.account.prefsSync.userPrefsMutationSeq uidAlice (Right Nothing))
                , PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right v0Resp))
                ]
                authBase
            wsFreshV0 <- expectWorkspace stFreshV0
            wsFreshV0.account.prefsSync.prefsVersion `shouldBe` 0
            wsFreshV0.account.prefsSync.prefsDirty `shouldBe` False
            wsFreshV0.account.prefsSync.prefsSyncStatus `shouldBe` PrefsSyncSynced 0 Nothing
            reqsFresh <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") reqsFresh `shouldBe` False

            let preM54Prefs :: UserExtensionPrefs
                preM54Prefs = defaultUserExtensionPrefs
                    { enabledIds   = Set.singleton (ExtensionId "ruby-tools")
                    , writingGoals = Map.singleton doc1.id 2500
                    }
            (stUpgraded, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsAuthBase.account.prefsSync.userPrefsMutationSeq uidAlice (Right (Just preM54Prefs)))
                , PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right v0Resp))
                ]
                authBase
            wsUpgraded <- expectWorkspace stUpgraded
            wsUpgraded.account.prefsSync.prefsVersion `shouldBe` 1
            wsUpgraded.account.prefsSync.prefsDirty `shouldBe` False
            reqsUpgrade <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") reqsUpgrade `shouldBe` True

            -- C. Offline dirty edit + reconnect 3-way merge preserves both remote and local changes
            writeIORef reqRef []
            let basePayloadV1 :: Prefs.UserPreferencesPayload
                basePayloadV1 = Prefs.UserPreferencesPayload
                    { Prefs.display           = Just Prefs.defaultSyncedDisplaySettings
                    , Prefs.enabledExtensions = ["ruby-tools", "markdown-formatter"]
                    , Prefs.extensionParams   = Map.empty
                    , Prefs.customShortcuts   = Map.empty
                    , Prefs.keyboardMacros    = Just defaultMacroStore
                    , Prefs.writingGoals      = Map.empty
                    , Prefs.savedSearches     = []
                    , Prefs.quickBarCommands  = Nothing
                    , Prefs.saveHookCommands  = []
                    }
                stOfflineBase :: ClientState
                stOfflineBase = withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { tools   = ws.tools
                                { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.fromList [ExtensionId "ruby-tools", ExtensionId "markdown-formatter"] }
                                }
                            , account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoaded       = True
                                , prefsServerLoaded      = True
                                , prefsVersion           = 1
                                , prefsLastSyncedPayload = Just basePayloadV1
                                }
                                }
                            }
                        )
                        authBase
            (stOfflineDirty, _) <- runActionQueue env
                [ DisplayAct (SetEditorFontFamily FontFamilySans) ]
                stOfflineBase
            wsOfflineDirty <- expectWorkspace stOfflineDirty
            wsOfflineDirty.account.prefsSync.prefsDirty `shouldBe` True
            wsOfflineDirty.account.prefsSync.prefsSyncStatus `shouldBe` PrefsSyncPending

            let remoteEditedV2 :: Prefs.UserPreferencesResponse
                remoteEditedV2 = Prefs.UserPreferencesResponse
                    { Prefs.version     = clampNonNegativeInt 2
                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                    , Prefs.preferences = Prefs.UserPreferencesPayload
                        { Prefs.display           = Just (Prefs.defaultSyncedDisplaySettings { Prefs.theme = ThemeDark })
                        , Prefs.enabledExtensions = basePayloadV1.enabledExtensions
                        , Prefs.extensionParams   = basePayloadV1.extensionParams
                        , Prefs.customShortcuts   = Map.singleton "builtin:italic" (Just "Mod+Shift+I")
                        , Prefs.keyboardMacros    = basePayloadV1.keyboardMacros
                        , Prefs.writingGoals      = basePayloadV1.writingGoals
                        , Prefs.savedSearches     = basePayloadV1.savedSearches
                        , Prefs.quickBarCommands  = basePayloadV1.quickBarCommands
                        , Prefs.saveHookCommands  = basePayloadV1.saveHookCommands
                        }
                    }
            (stMerged, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right remoteEditedV2)) ]
                (withDev (\ dev -> dev { networkStatus = NetworkOnline }) stOfflineDirty)
            wsMerged <- expectWorkspace stMerged
            wsMerged.account.prefsSync.prefsVersion `shouldBe` 3
            wsMerged.account.prefsSync.prefsDirty `shouldBe` False
            -- Both local fontFamily=Sans AND remote theme=Dark + shortcut preserved!
            stMerged.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySans
            stMerged.device.displaySettings.synced.theme `shouldBe` ThemeDark
            Map.member (TargetBuiltin ScItalic) wsMerged.tools.customShortcuts `shouldBe` True

            -- D. 409 Conflict auto-pull -> 3-way merge -> retry succeeds, and retry cap stops infinite loop
            conflictCountRef <- newIORef (0 :: Int)
            (conflictEnv, conflictReqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/me/preferences") -> do
                        cnt <- readIORef conflictCountRef
                        writeIORef conflictCountRef (cnt + 1)
                        if cnt == 0
                            then pure $ Right $ mkHttpResponse 409 $ encodeStrict $
                                mkApiError ErrConflict "Version conflict" (Just "base_version")
                            else case req.body >>= Aeson.decodeStrict' of
                                Just (putReq :: Prefs.UpdateUserPreferencesRequest) ->
                                    pure $ Right $ mkHttpResponse 200 $ encodeStrict $ Prefs.UserPreferencesResponse
                                        { Prefs.version     = clampNonNegativeInt (maybe 1 (+ 1) putReq.baseVersion)
                                        , Prefs.updatedAt   = Just sampleLaterUtcTime
                                        , Prefs.preferences = putReq.preferences
                                        }
                                Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict remoteEditedV2)))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let stReadyV1 :: ClientState
                stReadyV1 = withDev (\ dev -> dev { networkStatus = NetworkOnline }) stOfflineBase
            (stAfter409Retry, _) <- runActionQueue conflictEnv
                [ DisplayAct (SetEditorFontFamily FontFamilySerif) ]
                stReadyV1
            wsAfter409Retry <- expectWorkspace stAfter409Retry
            wsAfter409Retry.account.prefsSync.prefsVersion `shouldBe` 3
            wsAfter409Retry.account.prefsSync.prefsDirty `shouldBe` False
            stAfter409Retry.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            stAfter409Retry.device.displaySettings.synced.theme `shouldBe` ThemeDark
            Map.member (TargetBuiltin ScItalic) wsAfter409Retry.tools.customShortcuts `shouldBe` True
            cReqs <- readIORef conflictReqRef
            length (filter (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") cReqs) `shouldBe` 2
            length (filter (\ r -> r.method == MethodGet && r.url == "/api/me/preferences") cReqs) `shouldBe` 1

            -- Persistent 409 hits maxPrefsConflictRetries cap and surfaces PrefsSyncError
            (always409Env, always409ReqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/me/preferences") ->
                        pure $ Right $ mkHttpResponse 409 $ encodeStrict $
                            mkApiError ErrConflict "Persistent conflict" (Just "base_version")
                    (MethodGet, "/api/me/preferences") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict remoteEditedV2)))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            (stCapped409, _) <- runActionQueue always409Env
                [ DisplayAct (SetEditorFontFamily FontFamilySerif) ]
                stReadyV1
            wsCapped409 <- expectWorkspace stCapped409
            wsCapped409.account.prefsSync.prefsDirty `shouldBe` True
            wsCapped409.account.prefsSync.prefsPushInFlight `shouldBe` False
            case wsCapped409.account.prefsSync.prefsSyncStatus of
                PrefsSyncError _ -> pure ()
                other -> expectationFailure ("Expected PrefsSyncError after retry cap, got: " <> show other)
            capReqs <- readIORef always409ReqRef
            length (filter (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") capReqs) `shouldBe` (maxPrefsConflictRetries + 1)

        it "coalesces in-flight preference pushes, isolates device-local settings & sync opt-out, scrubs guest baseline on logout, and syncs cursors cleanly" $ do
            uidAlice <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-m54-cur-1" "カーソル同期文書 1"
            doc2 <- mkSampleDocument "doc-m54-cur-2" "カーソル同期文書 2"
            localDoc <- mkSampleDocument "local-m54-cur-3" "ローカル文書"
            authBase <- mkAuthenticatedState

            savedGuestRef <- newIORef ([] :: [DisplaySettings])
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            putCursorRef <- newIORef ([] :: [DocumentCursorPosition])
            (baseEnv, reqRef, cmdRef, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/me/preferences") ->
                        case req.body >>= Aeson.decodeStrict' of
                            Just (putReq :: Prefs.UpdateUserPreferencesRequest) ->
                                pure $ Right $ mkHttpResponse 200 $ encodeStrict $ Prefs.UserPreferencesResponse
                                    { Prefs.version     = clampNonNegativeInt (maybe 1 (+ 1) putReq.baseVersion)
                                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                                    , Prefs.preferences = putReq.preferences
                                    }
                            Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                    (MethodPut, "/api/me/cursors") ->
                        pure $ Right $ mkHttpResponse 200 $ encodeStrict $ Prefs.BatchUpsertCursorsResponse (clampNonNegativeInt 1) zeroNonNegativeInt
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { saveDisplaySettings      = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        , saveGuestDisplaySettings = \ ds -> modifyIORef' savedGuestRef (<> [ds])
                        , putCursorPosition        = \ p -> modifyIORef' putCursorRef (<> [p])
                        }
                    }

            -- 1. Device-local settings NEVER mark prefsDirty or fire PUT /api/me/preferences
            let stReady :: ClientState
                stReady = withDev
                    (\ dev -> dev { displaySettings = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeDark } } })
                    $ withWs
                        (\ ws -> ws
                            { account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoaded       = True
                                , prefsServerLoaded      = True
                                , prefsVersion           = 1
                                , prefsLastSyncedPayload = Just Prefs.emptyUserPreferencesPayload
                                    { Prefs.display = Just (Prefs.defaultSyncedDisplaySettings { Prefs.theme = ThemeDark })
                                    }
                                }
                                }
                            }
                        )
                        authBase
            (stLocalOnly, _) <- runActionQueue env
                [ DisplayAct (SetMobileToolbarPosition ToolbarBottomRight)
                , DisplayAct (SetLayoutDensity DensityCompact)
                , DisplayAct ToggleDesktopSidebar
                , DisplayAct (SetSplitRatioPercent 65)
                , DisplayAct ToggleMdHelperBar
                , DisplayAct ToggleExtQuickBar
                ]
                stReady
            wsLocalOnly <- expectWorkspace stLocalOnly
            wsLocalOnly.account.prefsSync.prefsDirty `shouldBe` False
            stLocalOnly.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            stLocalOnly.device.displaySettings.device.splitRatioPercent `shouldBe` 65
            reqsLocal <- readIORef reqRef
            any (\ r -> r.url == "/api/me/preferences") reqsLocal `shouldBe` False

            -- 2. In-flight push coalescing: mutation while prefsPushInFlight==True defers until first PUT completes, then flushes
            (stStep1, emitted1) <- runUpdateStep env (DisplayAct (SetShowInvisibles True)) stLocalOnly
            wsStep1 <- expectWorkspace stStep1
            wsStep1.account.prefsSync.prefsPushInFlight `shouldBe` True
            length emitted1 `shouldBe` 1
            (stStep2, emitted2) <- runUpdateStep env (DisplayAct (SetEditorFontSize FontLarge)) stStep1
            -- Second mutation must NOT launch a concurrent PUT while first is in flight
            wsStep2 <- expectWorkspace stStep2
            emitted2 `shouldBe` []
            wsStep2.account.prefsSync.prefsPushInFlight `shouldBe` True
            -- Deliver first PUT response -> immediately triggers coalesced second PUT and settles clean at v3
            (stSettled, _) <- runActionQueue env emitted1 stStep2
            wsSettled <- expectWorkspace stSettled
            wsSettled.account.prefsSync.prefsPushInFlight `shouldBe` False
            wsSettled.account.prefsSync.prefsDirty `shouldBe` False
            wsSettled.account.prefsSync.prefsVersion `shouldBe` 3
            stSettled.device.displaySettings.synced.showInvisibles `shouldBe` True
            stSettled.device.displaySettings.synced.fontSize `shouldBe` FontLarge

            -- 3. syncDisplaySettings == False opt-out keeps local display isolated AND preserves server's display on push
            writeIORef reqRef []
            let stOptOut :: ClientState
                stOptOut = withDev
                    (\ dev -> dev
                        { displaySettings = dev.displaySettings
                            { synced = dev.displaySettings.synced { theme = ThemeLight }
                            , device = dev.displaySettings.device { syncDisplaySettings = False }
                            }
                        }
                    )
                    stSettled
            (stOptOutPulled, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right (Prefs.UserPreferencesResponse (clampNonNegativeInt 4) (Just sampleLaterUtcTime)
                    Prefs.emptyUserPreferencesPayload { Prefs.display = Just (Prefs.defaultSyncedDisplaySettings { Prefs.theme = ThemeDark }) })))
                ]
                stOptOut
            -- Local theme remains Light despite remote Dark
            stOptOutPulled.device.displaySettings.synced.theme `shouldBe` ThemeLight
            -- Editing an extension while opted out preserves server's Dark display in the PUT payload!
            (stOptOutPushed, _) <- runActionQueue env [ExtensionAct (ToggleExtensionEnabled (ExtensionId "text-transform"))] stOptOutPulled
            wsOptOutPushed <- expectWorkspace stOptOutPushed
            wsOptOutPushed.account.prefsSync.prefsVersion `shouldBe` 5
            optOutReqs <- readIORef reqRef
            case [ r | r <- optOutReqs, r.method == MethodPut, r.url == "/api/me/preferences" ] of
                [putReq] ->
                    case putReq.body >>= Aeson.decodeStrict' of
                        Just (decoded :: Prefs.UpdateUserPreferencesRequest) ->
                            fmap (.theme) decoded.preferences.display `shouldBe` Just ThemeDark
                        Nothing -> expectationFailure "Expected valid UpdateUserPreferencesRequest body"
                other -> expectationFailure ("Expected 1 preferences PUT, got " <> show (length other))

            -- 4. Guest display baseline & logout scrubbing (preserves device-local 13 fields, restores 12 synced fields)
            let stGuest :: ClientState
                stGuest = mkUnauthenticatedState
            (stGuestDark, _) <- runActionQueue env [DisplayAct (SetThemeMode ThemeDark)] stGuest
            stGuestDark.device.guestDisplaySettings.synced.theme `shouldBe` ThemeDark
            guestSaves <- readIORef savedGuestRef
            map (\ ds -> ds.synced.theme) guestSaves `shouldBe` [ThemeDark]

            let stUserA :: ClientState
                stUserA = withDev
                    (\ dev -> dev
                        { guestDisplaySettings = stGuestDark.device.guestDisplaySettings
                        , displaySettings      = dev.displaySettings
                            { synced = dev.displaySettings.synced { theme = ThemeLight, fontFamily = FontFamilySerif }
                            }
                        }
                    )
                    stLocalOnly
            (stLoggedOut, _) <- runActionQueue env [AuthAct (LoggedOut (mkSessionSeq 1) (Right ()))] stUserA
            -- Synced fields scrubbed back to guest baseline (Dark / Mono), device-local preserved (BottomRight / 65%)
            stLoggedOut.device.displaySettings.synced.theme `shouldBe` ThemeDark
            stLoggedOut.device.displaySettings.synced.fontFamily `shouldBe` FontFamilyMono
            stLoggedOut.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            stLoggedOut.device.displaySettings.device.splitRatioPercent `shouldBe` 65

            -- 5. Cursor sync batching, local-* exclusion, TabBecameHidden flush, and LWW restore guard
            writeIORef reqRef []
            writeIORef cmdRef []
            let doc1Long :: Document
                doc1Long = withDocBody (DocumentBody "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ") doc1
                stDoc1 :: ClientState
                stDoc1 = applyDocumentCreated jaMessages (Right doc1Long) stReady
            -- Moving cursor marks doc1 dirty & touched
            (stMoved, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText doc1Long.id) 25 120 emptyLocalCursorContinuity False (Just sampleUtcTime))) ]
                stDoc1
            wsMoved <- expectWorkspace stMoved
            Set.member doc1Long.id wsMoved.cursorState.dirtyCursorDocIds `shouldBe` True
            Set.member doc1Long.id wsMoved.cursorState.cursorTouchedInSession `shouldBe` True

            -- TabBecameHidden flushes dirty cursor batch to server and clears dirtyCursorDocIds
            (stHiddenFlushed, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stMoved
            wsHiddenFlushed <- expectWorkspace stHiddenFlushed
            Set.null wsHiddenFlushed.cursorState.dirtyCursorDocIds `shouldBe` True
            curReqs <- readIORef reqRef
            length (filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") curReqs) `shouldBe` 1

            -- local-* document cursor is NOT added to dirtyCursorDocIds until promoted
            let stLocalDoc :: ClientState
                stLocalDoc = applyDocumentCreated jaMessages (Right localDoc) stReady
            (stLocalMoved, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText localDoc.id) 4 0 emptyLocalCursorContinuity False (Just sampleUtcTime))) ]
                stLocalDoc
            wsLocalMoved <- expectWorkspace stLocalMoved
            Set.member localDoc.id wsLocalMoved.cursorState.dirtyCursorDocIds `shouldBe` False

            -- ServerCursorPositionsLoaded restores untouched open doc via CmdSyncDocument, but NEVER jumps a touched doc
            writeIORef cmdRef []
            let doc2Long :: Document
                doc2Long = withDocBody (DocumentBody "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ") doc2
                stDoc2Untouched :: ClientState
                stDoc2Untouched = applyDocumentCreated jaMessages (Right doc2Long) stReady
                srvCursorDoc2 :: Prefs.SyncedCursorPosition
                srvCursorDoc2 = Prefs.SyncedCursorPosition doc2Long.id 30 240 (addUTCTime 120 sampleLaterUtcTime)
            (stDoc2Restored, _) <- runActionQueue env
                [ PrefsSyncAct (ServerCursorPositionsLoaded (mkSessionSeq 1) uidAlice (Right (Prefs.CursorPositionsResponse [srvCursorDoc2]))) ]
                stDoc2Untouched
            wsDoc2Restored <- expectWorkspace stDoc2Restored
            fmap (.cursorOffset) (Map.lookup doc2Long.id wsDoc2Restored.cursorState.cursorPositions) `shouldBe` Just 30
            cmdsRestored <- readIORef cmdRef
            let hasRestoredCursorCmd :: EditorCommand -> Bool
                hasRestoredCursorCmd (CmdSyncDocument p) = p.initialCursorOffset == Just 30 && p.initialScrollTop == Just 240
                hasRestoredCursorCmd _                   = False
            any hasRestoredCursorCmd cmdsRestored `shouldBe` True

            -- Touched doc does NOT receive CmdSyncDocument jump when server returns newer cursor
            writeIORef cmdRef []
            let stDoc2Touched :: ClientState
                stDoc2Touched = withWs (\ ws -> ws { cursorState = ws.cursorState { cursorTouchedInSession = Set.singleton doc2Long.id } }) stDoc2Untouched
            (stDoc2NoJump, _) <- runActionQueue env
                [ PrefsSyncAct (ServerCursorPositionsLoaded (mkSessionSeq 1) uidAlice (Right (Prefs.CursorPositionsResponse [srvCursorDoc2]))) ]
                stDoc2Touched
            wsDoc2NoJump <- expectWorkspace stDoc2NoJump
            fmap (.cursorOffset) (Map.lookup doc2Long.id wsDoc2NoJump.cursorState.cursorPositions) `shouldBe` Just 30
            cmdsNoJump <- readIORef cmdRef
            any hasRestoredCursorCmd cmdsNoJump `shouldBe` False

        it "enforces cross-user boot/401/mismatch scrubbing, pre-load race safety, cursor LWW/batching/retry, multi-tab convergence, and opt-in reconciliation" $ do
            sessionAlice <- mkSampleAuthSession "user-alice" "alice" (Just "アリス")
            sessionBob <- mkSampleAuthSession "user-bob" "bob" (Just "ボブ")
            let uidAlice = sessionAlice.user.id
                uidBob = sessionBob.user.id
            docA <- mkSampleDocument "doc-m54-sec-a" "セキュリティ文書 A"
            localDoc <- mkSampleDocument "local-m54-promo" "ローカル文書"
            promotedDoc <- mkSampleDocument "doc-m54-promoted" "ローカル文書"

            -- 1. Pure helpers: toSyncedCursorPosition clamps upper bounds & mergeServerCursorPositions dedupes duplicate docIds
            let hugePos :: DocumentCursorPosition
                hugePos = DocumentCursorPosition uidAlice docA.id 999999999 999999999 sampleUtcTime emptyLocalCursorContinuity
                clampedSynced :: Prefs.SyncedCursorPosition
                clampedSynced = toSyncedCursorPosition hugePos
            clampedSynced.cursorOffset `shouldBe` Prefs.maxCursorOffsetValue
            clampedSynced.scrollTop `shouldBe` Prefs.maxScrollTopValue

            let dupNewer :: Prefs.SyncedCursorPosition
                dupNewer = Prefs.SyncedCursorPosition docA.id 80 200 sampleLaterUtcTime
                dupOlder :: Prefs.SyncedCursorPosition
                dupOlder = Prefs.SyncedCursorPosition docA.id 10 20 sampleUtcTime
                (mergedDup, updatedDup) = mergeServerCursorPositions uidAlice [dupOlder, dupNewer, dupOlder] Map.empty
            fmap (.cursorOffset) (Map.lookup docA.id mergedDup) `shouldBe` Just 80
            length updatedDup `shouldBe` 1
            map (.cursorOffset) updatedDup `shouldBe` [80]

            -- 2. Boot 401 with cached User A profile scrubs User A's synced display back to guest baseline (preserving device-local)
            cachedProfileRef <- newIORef (Just (CachedAuthProfile sessionAlice.user sampleUtcTime Nothing) :: Maybe CachedAuthProfile)
            savedDsRef <- newIORef ([] :: [DisplaySettings])
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            reloadedPrefsRef <- newIORef (Nothing :: Maybe UserExtensionPrefs)
            flushedCursorsRef <- newIORef ([] :: [DocumentCursorPosition])
            batchCursorsRef <- newIORef ([] :: [[DocumentCursorPosition]])
            failCursorPutRef <- newIORef False
            let defaultServerPrefsV5 :: Prefs.UserPreferencesResponse
                defaultServerPrefsV5 = Prefs.UserPreferencesResponse
                    { Prefs.version     = clampNonNegativeInt 5
                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                    , Prefs.preferences = Prefs.UserPreferencesPayload
                        { Prefs.display           = Just (Prefs.defaultSyncedDisplaySettings
                            { Prefs.theme      = ThemeDark
                            , Prefs.fontFamily = FontFamilySerif
                            })
                        , Prefs.enabledExtensions = []
                        , Prefs.extensionParams   = Map.empty
                        , Prefs.customShortcuts   = Map.empty
                        , Prefs.keyboardMacros    = Just (defaultMacroStore { lastRepeatCount = 7 })
                        , Prefs.writingGoals      = Map.empty
                        , Prefs.savedSearches     = []
                        , Prefs.quickBarCommands  = Nothing
                        , Prefs.saveHookCommands  = []
                        }
                    }
            serverPrefsRespRef <- newIORef defaultServerPrefsV5
            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ req -> case (req.method, req.url) of
                    (MethodPut, "/api/me/preferences") ->
                        case req.body >>= Aeson.decodeStrict' of
                            Just (putReq :: Prefs.UpdateUserPreferencesRequest) ->
                                pure $ Right $ mkHttpResponse 200 $ encodeStrict $ Prefs.UserPreferencesResponse
                                    { Prefs.version     = clampNonNegativeInt (maybe 1 (+ 1) putReq.baseVersion)
                                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                                    , Prefs.preferences = putReq.preferences
                                    }
                            Nothing -> pure (Right (mkHttpResponse 400 "{}"))
                    (MethodGet, "/api/me/preferences") -> do
                        resp <- readIORef serverPrefsRespRef
                        pure (Right (mkHttpResponse 200 (encodeStrict resp)))
                    (MethodGet, "/api/me/cursors") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (Prefs.CursorPositionsResponse []))))
                    (MethodPut, "/api/me/cursors") -> do
                        shouldFail <- readIORef failCursorPutRef
                        if shouldFail
                            then pure (Right (mkHttpResponse 500 "{}"))
                            else pure (Right (mkHttpResponse 200 (encodeStrict (Prefs.BatchUpsertCursorsResponse (clampNonNegativeInt 1) zeroNonNegativeInt))))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
                )
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { getCurrentUtcTime = pure (addUTCTime 600 sampleUtcTime)
                    , offlineStore = baseEnv.offlineStore
                        { loadCachedAuthProfile  = Right <$> readIORef cachedProfileRef
                        , saveDisplaySettings    = \ ds -> modifyIORef' savedDsRef (<> [ds])
                        , putUserExtensionPrefs  = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        , loadUserExtensionPrefs = \ _ -> Right <$> readIORef reloadedPrefsRef
                        , flushCursorPosition    = \ p -> modifyIORef' flushedCursorsRef (<> [p])
                        , putCursorPositions     = \ ps -> modifyIORef' batchCursorsRef (<> [ps])
                        }
                    }
                userADisplay :: DisplaySettings
                userADisplay = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs
                        { theme      = ThemeDark
                        , fontFamily = FontFamilySerif
                        }
                    , device = defaultDeviceLayoutPrefs
                        { mobileToolbarPosition = ToolbarBottomRight
                        , splitRatioPercent     = 70
                        }
                    }
                guestBaselineDs :: DisplaySettings
                guestBaselineDs = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeLight, fontFamily = FontFamilyMono } }
                bootCheckingWithUserA :: ClientState
                bootCheckingWithUserA = withDev
                    (\ dev -> dev
                        { authSessionSeq       = mkSessionSeq 1
                        , displaySettings      = userADisplay
                        , guestDisplaySettings = guestBaselineDs
                        }
                    )
                    (initialClientState bundledExtensions)
            (stBoot401, _) <- runActionQueue env
                [ AuthAct (AuthSessionChecked (mkSessionSeq 1) (Left (ClientApiError 401 (mkApiError ErrUnauthorized "Expired" Nothing)))) ]
                bootCheckingWithUserA
            stBoot401.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stBoot401.device.displaySettings.synced.fontFamily `shouldBe` FontFamilyMono
            stBoot401.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            stBoot401.device.displaySettings.device.splitRatioPercent `shouldBe` 70

            -- 3. Guest with no cached profile retains guest display on 401 AND does NOT auto-upload guest theme to brand-new v0 User B
            writeIORef cachedProfileRef Nothing
            writeIORef reqRef []
            let guestDarkDs :: DisplaySettings
                guestDarkDs = defaultDisplaySettings { synced = defaultSyncedDisplayPrefs { theme = ThemeDark } }
                bootGuest :: ClientState
                bootGuest = withDev
                    (\ dev -> dev
                        { authSessionSeq       = mkSessionSeq 1
                        , displaySettings      = guestDarkDs
                        , guestDisplaySettings = guestDarkDs
                        }
                    )
                    (initialClientState bundledExtensions)
            (stGuest401, _) <- runActionQueue env
                [ AuthAct (AuthSessionChecked (mkSessionSeq 1) (Left (ClientApiError 401 (mkApiError ErrUnauthorized "Unauth" Nothing)))) ]
                bootGuest
            stGuest401.device.displaySettings.synced.theme `shouldBe` ThemeDark
            let stUserBFromGuest :: ClientState
                stUserBFromGuest = withDev
                    (\ dev -> dev
                        { displaySettings      = guestDarkDs
                        , guestDisplaySettings = guestDarkDs
                        }
                    )
                    $ withWs (\ ws -> ws { account = ws.account { prefsSync = ws.account.prefsSync { prefsLocalLoaded = True } } })
                        (mkAuthenticatedStateFor sessionBob)
            (stUserBV0, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidBob (Right (Prefs.UserPreferencesResponse zeroNonNegativeInt Nothing Prefs.emptyUserPreferencesPayload))) ]
                stUserBFromGuest
            wsUserBV0 <- expectWorkspace stUserBV0
            wsUserBV0.account.prefsSync.prefsVersion `shouldBe` 0
            wsUserBV0.account.prefsSync.prefsDirty `shouldBe` False
            reqsGuestV0 <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") reqsGuestV0 `shouldBe` False

            -- 4. Boot AuthSessionChecked with different user (User A cached -> brand-new v0 User B session) scrubs User A display and NEVER uploads User A's display to User B
            writeIORef cachedProfileRef (Just (CachedAuthProfile sessionAlice.user sampleUtcTime Nothing))
            writeIORef serverPrefsRespRef (Prefs.UserPreferencesResponse zeroNonNegativeInt Nothing Prefs.emptyUserPreferencesPayload)
            writeIORef reqRef []
            (stBootSwap, _) <- runActionQueue env
                [ AuthAct (AuthSessionChecked (mkSessionSeq 1) (Right sessionBob)) ]
                bootCheckingWithUserA
            stBootSwap.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stBootSwap.device.displaySettings.synced.fontFamily `shouldBe` FontFamilyMono
            stBootSwap.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight
            swapReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") swapReqs `shouldBe` False
            writeIORef serverPrefsRespRef defaultServerPrefsV5

            -- 5. Mid-session 401, other-tab mismatch, and expired offline auth all scrub synced display to guest baseline
            let stAuthUserA :: ClientState
                stAuthUserA = withDev
                    (\ dev -> dev
                        { displaySettings      = userADisplay
                        , guestDisplaySettings = guestBaselineDs
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            (stMid401, _) <- runActionQueue env
                [ DocumentsAct (DocumentsLoaded (mkSessionSeq 1) (mkReqSeq 0) (Left (ClientApiError 401 (mkApiError ErrUnauthorized "Expired" Nothing)))) ]
                stAuthUserA
            stMid401.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stMid401.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight

            (stMismatch, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabAuthStateChanged (Just uidBob))) ]
                stAuthUserA
            stMismatch.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stMismatch.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight

            let expiredCap :: CachedAuthProfile
                expiredCap = CachedAuthProfile sessionAlice.user sampleUtcTime (Just sampleUtcTime)
            (stExpiredOff, _) <- runActionQueue env
                [ AuthAct (OfflineAuthProfileLoaded (mkSessionSeq 1) sampleLaterUtcTime (Right (Just expiredCap))) ]
                bootCheckingWithUserA
            stExpiredOff.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stExpiredOff.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomRight

            -- 6. Pre-local-load mutation (prefsLocalLoading == True) does NOT wipe IndexedDB; merges on UserExtensionPrefsLoaded
            writeIORef savedPrefsRef []
            let stBootLoading :: ClientState
                stBootLoading = withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoading = True
                                , prefsLocalLoaded  = False
                                }
                                }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
            wsBootLoading <- expectWorkspace stBootLoading
            let preBootMutSeq :: ReqSeq UserPrefsMutationTag
                preBootMutSeq = wsBootLoading.account.prefsSync.userPrefsMutationSeq
            (stMutDuringBoot, _) <- runActionQueue env [DisplayAct (SetThemeMode ThemeDark)] stBootLoading
            wsMutDuringBoot <- expectWorkspace stMutDuringBoot
            wsMutDuringBoot.account.prefsSync.prefsDirty `shouldBe` True
            -- Must NOT have written uninitialized defaults to IndexedDB while prefsLocalLoading == True
            readIORef savedPrefsRef `shouldReturn` []
            let existingIdbPrefs :: UserExtensionPrefs
                existingIdbPrefs = UserExtensionPrefs
                    { enabledIds        = Set.singleton (ExtensionId "ruby-tools")
                    , commandParams     = Map.empty
                    , customShortcuts   = Map.singleton (TargetBuiltin ScBold) (OverrideChord (KeyChord True False True (KeyLetter 'B')))
                    , keyboardMacros    = upsertRecordedMacro quickSlotId "クイック" [MacroInsertText "keep-me"] defaultMacroStore
                    , writingGoals      = Map.fromList [(docA.id, 3500), (localDoc.id, 999)]
                    , savedSearches     = []
                    , pinnedQuickCommands = Nothing
                    , saveHookCommands    = []
                    , syncedDisplay     = Just (Prefs.defaultSyncedDisplaySettings { Prefs.fontFamily = FontFamilySerif })
                    , prefsVersion      = 3
                    , prefsDirty        = False
                    , lastSyncedPayload = Nothing
                    }
            (stAfterBootMerge, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) preBootMutSeq uidAlice (Right (Just existingIdbPrefs))) ]
                stMutDuringBoot
            wsAfterBootMerge <- expectWorkspace stAfterBootMerge
            wsAfterBootMerge.account.prefsSync.prefsLocalLoaded `shouldBe` True
            wsAfterBootMerge.account.prefsSync.prefsLocalLoading `shouldBe` False
            wsAfterBootMerge.account.prefsSync.prefsVersion `shouldBe` 3
            -- User's Dark toggle AND all existing IndexedDB shortcuts/macros/goals/local-goals/fontFamily preserved!
            stAfterBootMerge.device.displaySettings.synced.theme `shouldBe` ThemeDark
            stAfterBootMerge.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            Map.member (TargetBuiltin ScBold) wsAfterBootMerge.tools.customShortcuts `shouldBe` True
            Map.lookup docA.id wsAfterBootMerge.editor.writingStats.writingGoals `shouldBe` Just 3500
            Map.lookup localDoc.id wsAfterBootMerge.editor.writingStats.writingGoals `shouldBe` Just 999
            fmap (.steps) (findMacroSlot quickSlotId wsAfterBootMerge.tools.macroStore) `shouldBe` Just [MacroInsertText "keep-me"]
            savedBoot <- readIORef savedPrefsRef
            length savedBoot `shouldBe` 1

            -- 7. Pre-server-load partial mutation (writing goal OR 1 display field) preserves untouched server v5 fields!
            writeIORef reqRef []
            let stPreSrv :: ClientState
                stPreSrv = applyDocumentCreated jaMessages (Right docA)
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoaded  = False
                                , prefsServerLoaded = False
                                }
                                }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
            wsPreSrv <- expectWorkspace stPreSrv
            (stPreSrvLoaded, _) <- runActionQueue env
                [ PrefsSyncAct (UserExtensionPrefsLoaded (mkSessionSeq 1) wsPreSrv.account.prefsSync.userPrefsMutationSeq uidAlice (Right Nothing))
                , EditorAct (SetWritingGoalPreset 2000)
                , DisplayAct (SetThemeMode ThemeLight)
                ]
                stPreSrv
            let srvV5Resp :: Prefs.UserPreferencesResponse
                srvV5Resp = Prefs.UserPreferencesResponse
                    { Prefs.version     = clampNonNegativeInt 5
                    , Prefs.updatedAt   = Just sampleLaterUtcTime
                    , Prefs.preferences = Prefs.UserPreferencesPayload
                        { Prefs.display           = Just (Prefs.defaultSyncedDisplaySettings
                            { Prefs.theme      = ThemeDark
                            , Prefs.fontFamily = FontFamilySerif
                            })
                        , Prefs.enabledExtensions = []
                        , Prefs.extensionParams   = Map.empty
                        , Prefs.customShortcuts   = Map.empty
                        , Prefs.keyboardMacros    = Just (defaultMacroStore { lastRepeatCount = 7 })
                        , Prefs.writingGoals      = Map.empty
                        , Prefs.savedSearches     = []
                        , Prefs.quickBarCommands  = Nothing
                        , Prefs.saveHookCommands  = []
                        }
                    }
            (stPreSrvMerged, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesLoaded (mkSessionSeq 1) uidAlice (Right srvV5Resp)) ]
                (withDev (\ dev -> dev { networkStatus = NetworkOnline }) stPreSrvLoaded)
            wsPreSrvMerged <- expectWorkspace stPreSrvMerged
            wsPreSrvMerged.account.prefsSync.prefsVersion `shouldBe` 6
            -- Local edits win (theme=Light, goal=2000) while untouched server fields survive (fontFamily=Serif, enabledExtensions=[], lastRepeatCount=7)
            stPreSrvMerged.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stPreSrvMerged.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            wsPreSrvMerged.tools.extRuntime.enabledExtensions `shouldBe` Set.empty
            wsPreSrvMerged.tools.macroStore.lastRepeatCount `shouldBe` 7
            Map.lookup docA.id wsPreSrvMerged.editor.writingStats.writingGoals `shouldBe` Just 2000

            -- 8. Late ClientPreferencesLoaded preserves already-loaded synced display while adopting device-local fields
            let lateLocalDs :: DisplaySettings
                lateLocalDs = defaultDisplaySettings
                    { synced = defaultSyncedDisplayPrefs { theme = ThemeSystem }
                    , device = defaultDeviceLayoutPrefs { mobileToolbarPosition = ToolbarBottomLeft }
                    }
            (stAfterLateCli, _) <- runActionQueue env [LifecycleAct (ClientPreferencesLoaded 540 lateLocalDs)] stPreSrvMerged
            stAfterLateCli.device.displaySettings.synced.theme `shouldBe` ThemeLight
            stAfterLateCli.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            stAfterLateCli.device.displaySettings.device.mobileToolbarPosition `shouldBe` ToolbarBottomLeft

            -- 9. Multi-tab TabUserPrefsUpdated converges PrefsSyncPending -> PrefsSyncSynced and ignores reload during in-flight push
            let tab2Synced :: UserExtensionPrefs
                tab2Synced = defaultUserExtensionPrefs
                    { enabledIds   = Set.singleton (ExtensionId "ruby-tools")
                    , prefsVersion = 4
                    , prefsDirty   = False
                    }
            writeIORef reloadedPrefsRef (Just tab2Synced)
            let stTab2Pending :: ClientState
                stTab2Pending = withWs
                    (\ ws -> ws
                        { account = ws.account
                            { prefsSync = ws.account.prefsSync
                            { prefsLocalLoaded = True
                            , prefsSyncStatus  = PrefsSyncPending
                            }
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            (stTab2Converged, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidAlice))] stTab2Pending
            wsTab2Converged <- expectWorkspace stTab2Converged
            wsTab2Converged.account.prefsSync.prefsVersion `shouldBe` 4
            wsTab2Converged.account.prefsSync.prefsSyncStatus `shouldBe` PrefsSyncSynced 4 Nothing

            -- While prefsPushInFlight == True, TabUserPrefsUpdated must NOT overwrite in-flight state
            let stTab2InFlight :: ClientState
                stTab2InFlight = withWs (\ ws -> ws { account = ws.account { prefsSync = ws.account.prefsSync { prefsPushInFlight = True } } }) stTab2Pending
            (stTab2Protected, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabUserPrefsUpdated uidAlice))] stTab2InFlight
            wsTab2Protected <- expectWorkspace stTab2Protected
            wsTab2Protected.account.prefsSync.prefsVersion `shouldBe` 0
            wsTab2Protected.account.prefsSync.prefsSyncStatus `shouldBe` PrefsSyncPending

            -- 10. Re-enabling SetSyncDisplaySettings True reconciles server display even when prefsDirty or prefsPushInFlight (including coalesced PUT #2)
            writeIORef reqRef []
            let stOptOutDirtyIdle :: ClientState
                stOptOutDirtyIdle = withDev
                    (\ dev -> dev
                        { displaySettings = defaultDisplaySettings
                            { synced = defaultSyncedDisplayPrefs { theme = ThemeLight }
                            , device = defaultDeviceLayoutPrefs { syncDisplaySettings = False }
                            }
                        }
                    )
                    $ withWs
                        (\ ws -> ws
                            { account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoaded       = True
                                , prefsServerLoaded      = True
                                , prefsVersion           = 4
                                , prefsDirty             = True
                                , prefsLastSyncedPayload = Just defaultServerPrefsV5.preferences
                                }
                                }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
            (stOptInDirtyDone, _) <- runActionQueue env [DisplayAct (SetSyncDisplaySettings True)] stOptOutDirtyIdle
            stOptInDirtyDone.device.displaySettings.synced.theme `shouldBe` ThemeDark
            stOptInDirtyDone.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif

            writeIORef reqRef []
            let stOptOutInFlight :: ClientState
                stOptOutInFlight = withDev
                    (\ dev -> dev
                        { displaySettings = defaultDisplaySettings
                            { synced = defaultSyncedDisplayPrefs { theme = ThemeLight }
                            , device = defaultDeviceLayoutPrefs { syncDisplaySettings = False }
                            }
                        }
                    )
                    $ withWs
                        (\ ws -> ws
                            { account = ws.account
                                { prefsSync = ws.account.prefsSync
                                { prefsLocalLoaded       = True
                                , prefsServerLoaded      = True
                                , prefsVersion           = 4
                                , prefsDirty             = True
                                , prefsPushInFlight      = True
                                , prefsLastSyncedPayload = Just defaultServerPrefsV5.preferences
                                }
                                }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
            wsOptOutInFlight <- expectWorkspace stOptOutInFlight
            let sentMutSeq1 :: ReqSeq UserPrefsMutationTag
                sentMutSeq1 = wsOptOutInFlight.account.prefsSync.userPrefsMutationSeq
            -- Simulate concurrent non-display edit + re-enabling display sync while PUT #1 is in flight
            (stOptInCoalesced, _) <- runActionQueue env
                [ ExtensionAct (ToggleExtensionEnabled (ExtensionId "text-transform"))
                , DisplayAct (SetSyncDisplaySettings True)
                ]
                stOptOutInFlight
            wsOptInCoalesced <- expectWorkspace stOptInCoalesced
            wsOptInCoalesced.account.prefsSync.prefsNeedPullAfterPush `shouldBe` True
            -- Deliver PUT #1 completion -> launches coalesced PUT #2 (preserving server Dark display!), then deferred GET pull adopts Dark/Serif!
            (stOptInDone, _) <- runActionQueue env
                [ PrefsSyncAct (ServerUserPreferencesSaved (mkSessionSeq 1) sentMutSeq1 uidAlice
                    (Right (Prefs.UserPreferencesResponse (clampNonNegativeInt 5) (Just sampleLaterUtcTime) defaultServerPrefsV5.preferences)))
                ]
                stOptInCoalesced
            wsOptInDone <- expectWorkspace stOptInDone
            wsOptInDone.account.prefsSync.prefsNeedPullAfterPush `shouldBe` False
            stOptInDone.device.displaySettings.synced.theme `shouldBe` ThemeDark
            stOptInDone.device.displaySettings.synced.fontFamily `shouldBe` FontFamilySerif
            optInPutReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") <$> readIORef reqRef
            length optInPutReqs `shouldBe` 1
            case optInPutReqs of
                [put2] -> case put2.body >>= Aeson.decodeStrict' of
                    Just (decodedPut2 :: Prefs.UpdateUserPreferencesRequest) ->
                        fmap (.theme) decodedPut2.preferences.display `shouldBe` Just ThemeDark
                    Nothing -> expectationFailure "Expected UpdateUserPreferencesRequest body on coalesced PUT #2"
                _ -> expectationFailure "Expected exactly 1 coalesced preferences PUT"

            -- 11. Cursor LWW offline move timestamp fidelity (10:00 move flushed at 10:10 sends 10:00, NOT 10:10!)
            writeIORef reqRef []
            writeIORef flushedCursorsRef []
            let docALong :: Document
                docALong = withDocBody (DocumentBody "0123456789abcdefghijklmnopqrstuvwxyz") docA
                stCurOffline :: ClientState
                stCurOffline = applyDocumentCreated jaMessages (Right docALong)
                    $ withDev (\ dev -> dev { networkStatus = NetworkOffline })
                        (mkAuthenticatedStateFor sessionAlice)
            (stMoved1000, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docALong.id) 15 90 emptyLocalCursorContinuity False (Just sampleUtcTime))) ]
                stCurOffline
            (stReconnFlush, _) <- runActionQueue env [LifecycleAct TabBecameHidden] (withDev (\ dev -> dev { networkStatus = NetworkOnline }) stMoved1000)
            wsReconnFlush <- expectWorkspace stReconnFlush
            Set.null wsReconnFlush.cursorState.dirtyCursorDocIds `shouldBe` True
            -- TabBecameHidden must NOT call flushSelectedCursorPosition (avoids overwriting live JS capture or bumping untouched docs)
            readIORef flushedCursorsRef `shouldReturn` []
            curPutReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") <$> readIORef reqRef
            case curPutReqs of
                [cReq] -> case cReq.body >>= Aeson.decodeStrict' of
                    Just (batch :: Prefs.BatchUpsertCursorsRequest) ->
                        map (.updatedAt) batch.cursors `shouldBe` [sampleUtcTime]
                    Nothing -> expectationFailure "Expected BatchUpsertCursorsRequest JSON"
                other -> expectationFailure ("Expected 1 cursor PUT, got " <> show (length other))

            -- 12. TabBecameHidden skips preference auto-push when prefsSyncStatus is PrefsSyncError
            writeIORef reqRef []
            let stPrefsErr :: ClientState
                stPrefsErr = withWs
                    (\ ws -> ws
                        { account = ws.account
                            { prefsSync = ws.account.prefsSync
                            { prefsLocalLoaded  = True
                            , prefsServerLoaded = True
                            , prefsDirty        = True
                            , prefsSyncStatus   = PrefsSyncError "413 payload too large"
                            }
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            _ <- runActionQueue env [LifecycleAct TabBecameHidden] stPrefsErr
            errReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") errReqs `shouldBe` False

            -- 13. Cursor batch draining (>50 dirty docs), failed PUT retry preservation, concurrent move re-flush, local-* promotion, permanent delete cleanup
            manyIds <- mapM (\ i -> expectRight (mkDocumentId ("doc-m54-batch-" <> Txt.pack (show i)))) ([1 .. 55] :: [Int])
            let manyPositions :: Map.Map DocumentId DocumentCursorPosition
                manyPositions = Map.fromList
                    [ (did, DocumentCursorPosition uidAlice did i (i * 10) (addUTCTime (fromIntegral i) sampleUtcTime) emptyLocalCursorContinuity)
                    | (i, did) <- zip [1 ..] manyIds
                    ]
                stManyDirty :: ClientState
                stManyDirty = withWs
                    (\ ws -> ws
                        { cursorState = ws.cursorState
                            { cursorPositions   = manyPositions
                            , dirtyCursorDocIds = Set.fromList manyIds
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            -- Failed PUT preserves dirtyCursorDocIds for later retry
            writeIORef failCursorPutRef True
            (stFailedBatch, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stManyDirty
            wsFailedBatch <- expectWorkspace stFailedBatch
            Set.size wsFailedBatch.cursorState.dirtyCursorDocIds `shouldBe` 55
            wsFailedBatch.cursorState.cursorPushInFlight `shouldBe` False

            -- Successful PUT drains 55 dirty docs in 2 batches (50 + 5)
            writeIORef failCursorPutRef False
            writeIORef reqRef []
            (stDrainedBatch, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stFailedBatch
            wsDrainedBatch <- expectWorkspace stDrainedBatch
            Set.null wsDrainedBatch.cursorState.dirtyCursorDocIds `shouldBe` True
            batchPutReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") <$> readIORef reqRef
            length batchPutReqs `shouldBe` 2

            -- Concurrent cursor move while PUT is in flight triggers follow-up PUT
            writeIORef reqRef []
            let stCurStart :: ClientState
                stCurStart = applyDocumentCreated jaMessages (Right docALong) (mkAuthenticatedStateFor sessionAlice)
            (stCurM1, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docALong.id) 5 10 emptyLocalCursorContinuity False (Just sampleUtcTime))) ]
                stCurStart
            (stCurInFlight, emittedCur1) <- runUpdateStep env (LifecycleAct TabBecameHidden) stCurM1
            wsCurInFlight <- expectWorkspace stCurInFlight
            wsCurInFlight.cursorState.cursorPushInFlight `shouldBe` True
            (stCurM2, _) <- runActionQueue env
                [ EditorAct (EditorEventReceived (EvtCursorPositionChanged (toText docALong.id) 20 80 emptyLocalCursorContinuity False (Just sampleLaterUtcTime))) ]
                stCurInFlight
            (stCurFinal, _) <- runActionQueue env emittedCur1 stCurM2
            wsCurFinal <- expectWorkspace stCurFinal
            Set.null wsCurFinal.cursorState.dirtyCursorDocIds `shouldBe` True
            reFlushReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") <$> readIORef reqRef
            length reFlushReqs `shouldBe` 2

            -- local-* promotion via DocumentSaved promotes cursor into dirtyCursorDocIds and flushes to server; permanent delete cleans sets
            writeIORef reqRef []
            let stLocSavedBase :: ClientState
                stLocSavedBase = withWs
                    (\ ws -> ws
                        { editor  = ws.editor { activeSave = Just (mkActiveSaveOp localDoc (draftFromDocument localDoc)) }
                        , cursorState = ws.cursorState
                            { cursorPositions        = Map.singleton localDoc.id (DocumentCursorPosition uidAlice localDoc.id 3 40 sampleUtcTime emptyLocalCursorContinuity)
                            , cursorTouchedInSession = Set.singleton localDoc.id
                            }
                        }
                    )
                    (applyDocumentCreated jaMessages (Right localDoc) (mkAuthenticatedStateFor sessionAlice))
            (stLocPromoted, _) <- runActionQueue env [DocumentsAct (DocumentSaved (mkSessionSeq 1) localDoc.id (Right promotedDoc))] stLocSavedBase
            wsLocPromoted <- expectWorkspace stLocPromoted
            Set.member promotedDoc.id wsLocPromoted.cursorState.cursorTouchedInSession `shouldBe` True
            Set.null wsLocPromoted.cursorState.dirtyCursorDocIds `shouldBe` True
            promoReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") <$> readIORef reqRef
            length promoReqs `shouldBe` 1

            let stBeforePermDel :: ClientState
                stBeforePermDel = withWs (\ ws -> ws { cursorState = ws.cursorState { dirtyCursorDocIds = Set.singleton promotedDoc.id } }) stLocPromoted
            (stAfterPermDel, _) <- runActionQueue env [DocumentsAct (DocumentPermanentlyDeleted (mkSessionSeq 1) promotedDoc.id (Right ()))] stBeforePermDel
            wsAfterPermDel <- expectWorkspace stAfterPermDel
            Set.member promotedDoc.id wsAfterPermDel.cursorState.dirtyCursorDocIds `shouldBe` False
            Set.member promotedDoc.id wsAfterPermDel.cursorState.cursorTouchedInSession `shouldBe` False

            -- ServerCursorPositionsLoaded persists updates via single batch putCursorPositions call
            writeIORef batchCursorsRef []
            _ <- runActionQueue env
                [ PrefsSyncAct (ServerCursorPositionsLoaded (mkSessionSeq 1) uidAlice (Right (Prefs.CursorPositionsResponse [dupNewer]))) ]
                (mkAuthenticatedStateFor sessionAlice)
            batchWrites <- readIORef batchCursorsRef
            length batchWrites `shouldBe` 1
            map (map (.cursorOffset)) batchWrites `shouldBe` [[80]]

            -- ServerCursorPositionsLoaded arriving BEFORE CursorPositionsLoaded while cursorPositionsLoading=True
            -- must defer reconciliation so stale server cursor never overwrites newer pagehide-saved IndexedDB cursor,
            -- and once CursorPositionsLoaded completes, the newer local cursor wins and flushes up to server
            writeIORef batchCursorsRef []
            writeIORef reqRef []
            let staleSrvCur :: Prefs.SyncedCursorPosition
                staleSrvCur = Prefs.SyncedCursorPosition docA.id 1736 200 sampleUtcTime
                newerIdbCur :: DocumentCursorPosition
                newerIdbCur = DocumentCursorPosition uidAlice docA.id 2084 400 (addUTCTime 30 sampleUtcTime) emptyLocalCursorContinuity
                stBootCurLoading :: ClientState
                stBootCurLoading = withWs
                    (\ ws -> ws
                        { drafts  = ws.drafts { draftsLoading = True }
                        , cache   = ws.cache { offlineStoreLoading = True }
                        , cursorState = ws.cursorState { cursorPositionsLoading = True }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            (stStashedCur, _) <- runActionQueue env
                [ PrefsSyncAct (ServerCursorPositionsLoaded (mkSessionSeq 1) uidAlice (Right (Prefs.CursorPositionsResponse [staleSrvCur]))) ]
                stBootCurLoading
            wsStashedCur <- expectWorkspace stStashedCur
            wsStashedCur.cursorState.cursorPendingServerResp `shouldBe` Just (Prefs.CursorPositionsResponse [staleSrvCur])
            stashedWrites <- readIORef batchCursorsRef
            stashedWrites `shouldBe` []

            (stReconciledCur, _) <- runActionQueue env
                [ OfflineSyncAct (CursorPositionsLoaded (mkSessionSeq 1) uidAlice (Right [newerIdbCur])) ]
                stStashedCur
            wsReconciledCur <- expectWorkspace stReconciledCur
            wsReconciledCur.cursorState.cursorPositionsLoading `shouldBe` False
            wsReconciledCur.cursorState.cursorPendingServerResp `shouldBe` Nothing
            fmap (.cursorOffset) (Map.lookup docA.id wsReconciledCur.cursorState.cursorPositions) `shouldBe` Just 2084
            afterIdbWrites <- readIORef batchCursorsRef
            afterIdbWrites `shouldBe` []
            pushedNewerCurReqs <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/cursors") <$> readIORef reqRef
            length pushedNewerCurReqs `shouldBe` 1


    describe "M54 Phase 3: Macro/Shortcut JSON transfer, sync status UI, and device display separation UI" $ do
        it "round-trips macro JSON export/import with BOM, rejects invalid payloads, and enforces idempotent merge + 32-slot cap" $ do
            let sampleStore :: MacroStore
                sampleStore = MacroStore
                    { activeSlotId = MacroSlotId "slot-1"
                    , slots =
                        [ MacroSlot
                            { slotId = quickSlotId
                            , name   = "クイック"
                            , steps  = [MacroInsertText "「」", MacroEditorCmd "cursorCharLeft"]
                            }
                        , MacroSlot
                            { slotId = MacroSlotId "slot-1"
                            , name   = "強調と拡張"
                            , steps  =
                                [ MacroMarkdownCmd (MacroInlineFormat "bold")
                                , MacroExtensionCmd (ExtensionId "ruby-tools") (CommandId "normalize-ruby") Nothing
                                ]
                            }
                        ]
                    , lastRepeatCount    = 5
                    , lastRepeatUntilEnd = True
                    }
                macroExportSpec :: ExportSpec
                macroExportSpec = buildMacrosExportSpec sampleUtcTime sampleStore
            buildMacrosExportFileName sampleUtcTime `shouldBe` "tamatsuzura-macros-20261120-093000.json"
            macroExportSpec.fileName `shouldBe` "tamatsuzura-macros-20261120-093000.json"
            macroExportSpec.mimeType `shouldBe` "application/json;charset=utf-8"

            -- Round-trip with leading UTF-8 BOM
            parsed <- expectRight (parseMacrosImportJson ("\xFEFF" <> macroExportSpec.content))
            parsed.importedStore `shouldBe` sampleStore
            parsed.importedSlotCount `shouldBe` 2
            parsed.skippedSlotCount `shouldBe` 0
            parsed.skippedStepCount `shouldBe` 0

            -- Reject oversized (> 256 KiB), malformed JSON, wrong kind, unsupported version, empty slots
            let bigJson :: Text
                bigJson = Txt.replicate (maxPrefsTransferFileBytes + 16) "a"
            case parseMacrosImportJson bigJson of
                Left (PrefsTransferFileTooLarge _ lim) -> lim `shouldBe` maxPrefsTransferFileBytes
                other -> expectationFailure ("Expected PrefsTransferFileTooLarge, got: " <> show other)
            case parseMacrosImportJson "{broken" of
                Left PrefsTransferInvalidJson{} -> pure ()
                other -> expectationFailure ("Expected PrefsTransferInvalidJson, got: " <> show other)
            parseMacrosImportJson "{\"kind\":\"tamatsuzura-shortcuts\",\"version\":1,\"macros\":{\"slots\":[]}}"
                `shouldBe` Left (PrefsTransferUnsupportedKind macrosTransferKind shortcutsTransferKind)
            parseMacrosImportJson "{\"kind\":\"tamatsuzura-macros\",\"version\":2,\"macros\":{\"slots\":[]}}"
                `shouldBe` Left (PrefsTransferUnsupportedVersion 2)
            parseMacrosImportJson "{\"kind\":\"tamatsuzura-macros\",\"version\":1,\"macros\":{\"slots\":[]}}"
                `shouldBe` Left (PrefsTransferEmptyContent macrosTransferKind)
            case parseMacrosImportJson "{\"kind\":\"tamatsuzura-macros\",\"version\":1,\"macros\":{}}" of
                Left PrefsTransferInvalidPayload{} -> pure ()
                other -> expectationFailure ("Expected PrefsTransferInvalidPayload, got: " <> show other)

            -- Partial invalid steps & duplicate/empty slots are safely skipped and accurately counted
            let noisyMacroJson :: Text
                noisyMacroJson =
                    "{\"kind\":\"tamatsuzura-macros\",\"version\":1,\"macros\":{\"activeSlotId\":\"slot-a\",\"slots\":["
                    <> "{\"slotId\":\"slot-a\",\"name\":\"有効\",\"steps\":[{\"type\":\"insertText\",\"text\":\"OK\"},{\"type\":\"editorCmd\",\"command\":\"forbiddenCmd\"}]},"
                    <> "{\"slotId\":\"slot-a\",\"name\":\"重複\",\"steps\":[{\"type\":\"insertText\",\"text\":\"DUP\"}]},"
                    <> "{\"slotId\":\"slot-empty\",\"name\":\"空\",\"steps\":[{\"type\":\"editorCmd\",\"command\":\"unknown\"}]}"
                    <> "]}}"
            noisyRes <- expectRight (parseMacrosImportJson noisyMacroJson)
            noisyRes.importedSlotCount `shouldBe` 1
            noisyRes.skippedSlotCount `shouldBe` 2
            noisyRes.skippedStepCount `shouldBe` 1
            map (.slotId) noisyRes.importedStore.slots `shouldBe` [MacroSlotId "slot-a"]

            -- Control-char slotId / activeSlotId rejected; control chars & NUL stripped from slot name so server validator always accepts
            let ctrlMacroJson :: Text
                ctrlMacroJson =
                    "{\"kind\":\"tamatsuzura-macros\",\"version\":1,\"macros\":{\"slots\":["
                    <> "{\"slotId\":\"slot\\n1\",\"name\":\"不良ID\",\"steps\":[{\"type\":\"insertText\",\"text\":\"x\"}]},"
                    <> "{\"slotId\":\"slot\\u00002\",\"name\":\"NULID\",\"steps\":[{\"type\":\"insertText\",\"text\":\"x\"}]},"
                    <> "{\"slotId\":\"slot-ok\",\"name\":\"正常\\u0000名前\\t1\",\"steps\":[{\"type\":\"insertText\",\"text\":\"ok\"}]}"
                    <> "]}}"
            ctrlRes <- expectRight (parseMacrosImportJson ctrlMacroJson)
            ctrlRes.importedSlotCount `shouldBe` 1
            ctrlRes.skippedSlotCount `shouldBe` 2
            map (.slotId) ctrlRes.importedStore.slots `shouldBe` [MacroSlotId "slot-ok"]
            map (.name) ctrlRes.importedStore.slots `shouldBe` ["正常名前1"]
            let serverCheckPayload :: Prefs.UserPreferencesPayload
                serverCheckPayload = userExtensionPrefsToServerPayload
                    defaultUserExtensionPrefs
                        { enabledIds     = Set.empty
                        , keyboardMacros = ctrlRes.importedStore
                        }
            isLeftEither (Prefs.validateUserPreferencesPayload serverCheckPayload) `shouldBe` False
            case parseMacrosImportJson "{\"kind\":\"tamatsuzura-macros\",\"version\":1,\"macros\":{\"activeSlotId\":\"bad\\nid\",\"slots\":[{\"slotId\":\"s1\",\"name\":\"n\",\"steps\":[{\"type\":\"insertText\",\"text\":\"a\"}]}]}}" of
                Left PrefsTransferInvalidPayload{} -> pure ()
                other -> expectationFailure ("Expected PrefsTransferInvalidPayload for control-char activeSlotId, got: " <> show other)

            -- Merge upserts matching slotId, preserves non-colliding existing slots, prepends quickSlotId, and respects 32-slot cap without deleting existing slots
            let existingStore :: MacroStore
                existingStore = MacroStore
                    { activeSlotId = MacroSlotId "slot-keep"
                    , slots =
                        [ MacroSlot (MacroSlotId "slot-keep") "既存維持" [MacroInsertText "keep"]
                        , MacroSlot (MacroSlotId "slot-1") "旧版" [MacroInsertText "old"]
                        ]
                    , lastRepeatCount    = 1
                    , lastRepeatUntilEnd = False
                    }
                (mergedOnce, dropped0) = mergeImportedMacroStoreWithCount existingStore sampleStore
            dropped0 `shouldBe` 0
            map (.slotId) mergedOnce.slots `shouldBe` [quickSlotId, MacroSlotId "slot-keep", MacroSlotId "slot-1"]
            fmap (.name) (findMacroSlot (MacroSlotId "slot-1") mergedOnce) `shouldBe` Just "強調と拡張"
            mergeImportedMacroStore mergedOnce sampleStore `shouldBe` mergedOnce

            -- 32-slot full store preserves all 32 existing slots and reports droppedByLimit for new slots
            let fullExisting :: MacroStore
                fullExisting = MacroStore
                    { activeSlotId = MacroSlotId "slot-1"
                    , slots =
                        [ MacroSlot (MacroSlotId ("slot-" <> Txt.pack (show i))) ("S" <> Txt.pack (show i)) [MacroInsertText "x"]
                        | i <- [1 :: Int .. maxMacroSlots]
                        ]
                    , lastRepeatCount    = 1
                    , lastRepeatUntilEnd = False
                    }
                extraImport :: MacroStore
                extraImport = MacroStore
                    { activeSlotId = MacroSlotId "slot-new"
                    , slots =
                        [ MacroSlot (MacroSlotId "slot-new-1") "新1" [MacroInsertText "a"]
                        , MacroSlot (MacroSlotId "slot-new-2") "新2" [MacroInsertText "b"]
                        ]
                    , lastRepeatCount    = 2
                    , lastRepeatUntilEnd = False
                    }
                (mergedFull, dropped2) = mergeImportedMacroStoreWithCount fullExisting extraImport
            length mergedFull.slots `shouldBe` maxMacroSlots
            dropped2 `shouldBe` 2
            map (.slotId) mergedFull.slots `shouldBe` map (.slotId) fullExisting.slots

        it "satisfies QuickCheck idempotency and maxMacroSlots bound for mergeImportedMacroStore" $
            let genSlotId :: Gen MacroSlotId
                genSlotId = elements (quickSlotId : [MacroSlotId ("s-" <> Txt.pack (show i)) | i <- [1 :: Int .. 40]])
                genSlot :: Gen MacroSlot
                genSlot = do
                    sid <- genSlotId
                    nm  <- elements ["A", "B", "日本語", ""]
                    stp <- elements [MacroInsertText "t", MacroEditorCmd "cursorLineEnd"]
                    pure (MacroSlot sid nm [stp])
                genStore :: Gen MacroStore
                genStore = do
                    sl  <- resize 36 (listOf genSlot)
                    act <- genSlotId
                    cnt <- chooseInt (1, 10)
                    MacroStore act sl cnt <$> arbitrary
            in  property $ forAll ((,) <$> genStore <*> genStore) $ \ (a, b) ->
                    let m1 = mergeImportedMacroStore a b
                        m2 = mergeImportedMacroStore m1 b
                    in  m1 == m2 && length m1.slots <= maxMacroSlots

        it "round-trips shortcut JSON export/import, sanitizes reserved/unknown/conflicting keys, and rejects all-invalid files" $ do
            let knownExts :: Set.Set (ExtensionId, CommandId)
                knownExts = Set.fromList
                    [ (ExtensionId "ruby-tools", CommandId "normalize-ruby")
                    , (ExtensionId "trim-trailing-spaces", CommandId "trim")
                    ]
                sampleCustom :: CustomShortcutMap
                sampleCustom = Map.fromList
                    [ (TargetBuiltin ScBold, OverrideChord (KeyChord True True False (KeyLetter 'B')))
                    , (TargetBuiltin ScItalic, OverrideDisabled)
                    , (TargetExtension (ExtensionId "ruby-tools") (CommandId "normalize-ruby"), OverrideChord (KeyChord True True False (KeyLetter 'J')))
                    ]
                shortcutExportSpec :: ExportSpec
                shortcutExportSpec = buildShortcutsExportSpec sampleUtcTime sampleCustom
            buildShortcutsExportFileName sampleUtcTime `shouldBe` "tamatsuzura-shortcuts-20261120-093000.json"
            shortcutExportSpec.fileName `shouldBe` "tamatsuzura-shortcuts-20261120-093000.json"

            -- Round-trip with BOM
            res <- expectRight (parseShortcutsImportJson PlatformStandard knownExts ("\xFEFF" <> shortcutExportSpec.content))
            res.importedShortcuts `shouldBe` sampleCustom
            res.rawEntryCount `shouldBe` 3
            res.appliedCount `shouldBe` 3
            res.skippedCount `shouldBe` 0

            -- Explicit empty {} is accepted as default reset
            emptyRes <- expectRight (parseShortcutsImportJson PlatformStandard knownExts "{\"kind\":\"tamatsuzura-shortcuts\",\"version\":1,\"shortcuts\":{}}")
            emptyRes.importedShortcuts `shouldBe` Map.empty
            emptyRes.rawEntryCount `shouldBe` 0
            emptyRes.appliedCount `shouldBe` 0
            emptyRes.skippedCount `shouldBe` 0

            -- Non-empty object where ALL entries are invalid/reserved/unknown is rejected with PrefsTransferEmptyContent
            let allInvalidJson :: Text
                allInvalidJson =
                    "{\"kind\":\"tamatsuzura-shortcuts\",\"version\":1,\"shortcuts\":{"
                    <> "\"builtin:bold\":\"Mod+C\","
                    <> "\"ext:unknown-ext/cmd\":\"Mod+Alt+K\","
                    <> "\"builtin:nonexistent\":\"Mod+Alt+J\""
                    <> "}}"
            parseShortcutsImportJson PlatformStandard knownExts allInvalidJson
                `shouldBe` Left (PrefsTransferEmptyContent shortcutsTransferKind)

            -- Wrong kind (importing macro file into shortcuts) is rejected
            let macroSpec :: ExportSpec
                macroSpec = buildMacrosExportSpec sampleUtcTime defaultMacroStore
            parseShortcutsImportJson PlatformStandard knownExts macroSpec.content
                `shouldBe` Left (PrefsTransferUnsupportedKind shortcutsTransferKind macrosTransferKind)

            -- Mixed valid + OS-reserved + unknown-ext + conflicting chord applies valid ones and counts skipped accurately
            let mixedJson :: Text
                mixedJson =
                    "{\"kind\":\"tamatsuzura-shortcuts\",\"version\":1,\"shortcuts\":{"
                    <> "\"builtin:bold\":\"Mod+Alt+B\","
                    <> "\"builtin:italic\":\"Mod+W\","
                    <> "\"ext:unknown-ext/foo\":\"Mod+Alt+Y\","
                    <> "\"ext:ruby-tools/normalize-ruby\":\"Mod+Alt+B\""
                    <> "}}"
            mixedRes <- expectRight (parseShortcutsImportJson PlatformStandard knownExts mixedJson)
            mixedRes.rawEntryCount `shouldBe` 4
            mixedRes.appliedCount `shouldBe` 1
            mixedRes.skippedCount `shouldBe` 3
            Map.lookup (TargetBuiltin ScBold) mixedRes.importedShortcuts
                `shouldBe` Just (OverrideChord (KeyChord True True False (KeyLetter 'B')))
            Map.lookup (TargetExtension (ExtensionId "ruby-tools") (CommandId "normalize-ruby")) mixedRes.importedShortcuts
                `shouldBe` Nothing

            -- Reject shortcut objects exceeding maxCustomShortcutsCount
            let tooManyEntries :: [Text]
                tooManyEntries =
                    [ "\"ext:dummy/cmd-" <> Txt.pack (show i) <> "\":\"Mod+Alt+A\""
                    | i <- [1 :: Int .. Prefs.maxCustomShortcutsCount + 1]
                    ]
                tooManyJson :: Text
                tooManyJson =
                    "{\"kind\":\"tamatsuzura-shortcuts\",\"version\":1,\"shortcuts\":{"
                    <> Txt.intercalate "," tooManyEntries
                    <> "}}"
            case parseShortcutsImportJson PlatformStandard knownExts tooManyJson of
                Left PrefsTransferInvalidPayload{} -> pure ()
                other -> expectationFailure ("Expected PrefsTransferInvalidPayload for too many shortcuts, got: " <> show other)

            -- Distinct localized error messages for every PrefsTransferError case
            let errMsgs :: [Text]
                errMsgs =
                    [ formatPrefsTransferError jaMessages (PrefsTransferFileTooLarge 300000 maxPrefsTransferFileBytes)
                    , formatPrefsTransferError jaMessages (PrefsTransferInvalidJson "bad")
                    , formatPrefsTransferError jaMessages (PrefsTransferUnsupportedKind macrosTransferKind shortcutsTransferKind)
                    , formatPrefsTransferError jaMessages (PrefsTransferUnsupportedKind shortcutsTransferKind macrosTransferKind)
                    , formatPrefsTransferError jaMessages (PrefsTransferUnsupportedVersion 99)
                    , formatPrefsTransferError jaMessages (PrefsTransferEmptyContent macrosTransferKind)
                    , formatPrefsTransferError jaMessages (PrefsTransferEmptyContent shortcutsTransferKind)
                    , formatPrefsTransferError jaMessages (PrefsTransferInvalidPayload "missing")
                    ]
            any Txt.null errMsgs `shouldBe` False
            length (Set.fromList errMsgs) `shouldBe` length errMsgs

        it "handles MVU macro and shortcut JSON export/import flows, server sync persistence, mobile error persistence, and double-sync guard" $ do
            sessionAlice <- mkSampleAuthSession "user-p3" "alicep3" (Just "アリス")
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            pickResultRef <- newIORef FilePickCancelled
            let prefsPutResp :: Prefs.UserPreferencesResponse
                prefsPutResp = Prefs.UserPreferencesResponse (clampNonNegativeInt 2) (Just sampleLaterUtcTime) Prefs.emptyUserPreferencesPayload

                handler :: HttpRequest -> IO (Either Text HttpResponse)
                handler req
                    | req.method == MethodPut && req.url == "/api/me/preferences" =
                        pure (Right (mkHttpResponse 200 (encodeStrict prefsPutResp)))
                    | req.method == MethodGet && req.url == "/api/me/preferences" =
                        pure (Right (mkHttpResponse 200 (encodeStrict prefsPutResp)))
                    | otherwise =
                        pure (Right (mkHttpResponse 200 "{}"))
            (baseEnv, reqRef, cmdRef, _, _, exportsRef) <- mkFullMockClientEnv handler (pure (Right [])) (readIORef pickResultRef)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ uid prefs ->
                            modifyIORef' savedPrefsRef (\ xs -> xs <> [(uid, prefs)])
                        }
                    , fileTransfer = baseEnv.fileTransfer
                        { pickPrefsJsonFile = readIORef pickResultRef
                        }
                    }

                initMacros :: MacroStore
                initMacros = MacroStore
                    { activeSlotId = MacroSlotId "slot-1"
                    , slots = [MacroSlot (MacroSlotId "slot-1") "既存マクロ" [MacroInsertText "hello"]]
                    , lastRepeatCount    = 2
                    , lastRepeatUntilEnd = False
                    }
                stAuth :: ClientState
                stAuth = withWs
                    (\ ws -> ws
                        { ui      = ws.ui { activeModal = Just ModalMacroManager }
                        , tools   = ws.tools { macroStore = initMacros }
                        , account = ws.account
                            { prefsSync = ws.account.prefsSync
                            { prefsLocalLoaded  = True
                            , prefsServerLoaded = True
                            , prefsVersion      = 1
                            }
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
            wsAuth <- expectWorkspace stAuth

            -- 1) Macro export writes JSON spec and displays notice
            (stAfterMacroExp, _) <- runActionQueue env [MacroAct ExportMacrosJson] stAuth
            wsAfterMacroExp <- expectWorkspace stAfterMacroExp
            wsAfterMacroExp.tools.macroUiState.managerError `shouldBe` Nothing
            statusNoticeMessage stAfterMacroExp `shouldBe` Just jaMessages.prefsSyncUi.noticeMacrosExported
            macroExports <- readIORef exportsRef
            length macroExports `shouldBe` 1

            -- 2) Macro import merges new slot, cancels active recording, persists to IndexedDB, and pushes PUT /api/me/preferences
            let importedMacroStore :: MacroStore
                importedMacroStore = MacroStore
                    { activeSlotId = MacroSlotId "slot-2"
                    , slots = [MacroSlot (MacroSlotId "slot-2") "共有マクロ" [MacroMarkdownCmd (MacroInlineFormat "bold")]]
                    , lastRepeatCount    = 3
                    , lastRepeatUntilEnd = False
                    }
                macroFileJson :: Text
                macroFileJson = (buildMacrosExportSpec sampleLaterUtcTime importedMacroStore).content
            writeIORef pickResultRef (FilePickSelected (ImportedFile "macros.json" macroFileJson))
            writeIORef reqRef []
            writeIORef cmdRef []
            writeIORef savedPrefsRef []
            let stRecording :: ClientState
                stRecording = withWs
                    (\ ws -> ws { tools = ws.tools { macroUiState = ws.tools.macroUiState { recording = True, stepCount = 2 } } })
                    stAfterMacroExp
            wsRecording <- expectWorkspace stRecording
            (stAfterMacroImp, _) <- runActionQueue env [MacroAct RequestImportMacrosJson] stRecording
            wsAfterMacroImp <- expectWorkspace stAfterMacroImp
            wsAfterMacroImp.tools.macroUiState.recording `shouldBe` False
            wsAfterMacroImp.tools.macroUiState.managerError `shouldBe` Nothing
            map (.slotId) wsAfterMacroImp.tools.macroStore.slots `shouldBe` [MacroSlotId "slot-1", MacroSlotId "slot-2"]
            wsAfterMacroImp.account.prefsSync.userPrefsMutationSeq `shouldSatisfy` (> wsRecording.account.prefsSync.userPrefsMutationSeq)
            cmdsAfterMacroImp <- readIORef cmdRef
            (CmdMacroCancelRecording `elem` cmdsAfterMacroImp) `shouldBe` True
            savedAfterMacroImp <- readIORef savedPrefsRef
            length savedAfterMacroImp `shouldSatisfy` (>= 1)
            putsAfterMacroImp <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") <$> readIORef reqRef
            length putsAfterMacroImp `shouldBe` 1

            -- 3) Invalid macro import sets managerError without mutating macroStore;
            --    JS 256 KiB ImportFileTooLarge maps cleanly; 32-slot full store surfaces errSlotLimitReached
            writeIORef pickResultRef (FilePickSelected (ImportedFile "bad.json" "{invalid"))
            (stBadMacro, _) <- runActionQueue env [MacroAct RequestImportMacrosJson] stAfterMacroImp
            wsBadMacro <- expectWorkspace stBadMacro
            wsBadMacro.tools.macroUiState.managerError `shouldBe` Just jaMessages.prefsSyncUi.errTransferInvalidJson
            wsBadMacro.tools.macroStore `shouldBe` wsAfterMacroImp.tools.macroStore

            writeIORef pickResultRef (FilePickError (ImportFileTooLarge 300000 maxPrefsTransferFileBytes))
            (stTooBigMacro, _) <- runActionQueue env [MacroAct RequestImportMacrosJson] stAfterMacroImp
            wsTooBigMacro <- expectWorkspace stTooBigMacro
            wsTooBigMacro.tools.macroUiState.managerError `shouldBe` Just jaMessages.prefsSyncUi.errTransferFileTooLarge

            let stFullMacros :: ClientState
                stFullMacros = withWs
                    (\ ws -> ws
                        { tools = ws.tools
                            { macroStore = MacroStore
                            { activeSlotId = MacroSlotId "slot-1"
                            , slots =
                                [ MacroSlot (MacroSlotId ("full-" <> Txt.pack (show i))) ("F" <> Txt.pack (show i)) [MacroInsertText "x"]
                                | i <- [1 :: Int .. maxMacroSlots]
                                ]
                            , lastRepeatCount    = 1
                            , lastRepeatUntilEnd = False
                            }
                            }
                        }
                    )
                    stAfterMacroImp
            wsFullMacros <- expectWorkspace stFullMacros
            writeIORef pickResultRef (FilePickSelected (ImportedFile "macros.json" macroFileJson))
            (stLimitMacro, _) <- runActionQueue env [MacroAct RequestImportMacrosJson] stFullMacros
            wsLimitMacro <- expectWorkspace stLimitMacro
            wsLimitMacro.tools.macroUiState.managerError `shouldBe` Just jaMessages.macroUi.errSlotLimitReached
            wsLimitMacro.tools.macroStore `shouldBe` wsFullMacros.tools.macroStore

            -- Stale authSessionSeq, closed modal, and active replay ignore MacrosJsonFilePicked
            (stStaleMacro, _) <- runActionQueue env
                [MacroAct (MacrosJsonFilePicked (mkSessionSeq 999) (FilePickSelected (ImportedFile "macros.json" macroFileJson)))]
                stAuth
            wsStaleMacro <- expectWorkspace stStaleMacro
            wsStaleMacro.tools.macroStore `shouldBe` wsAuth.tools.macroStore

            let stClosedMacroModal :: ClientState
                stClosedMacroModal = withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stAuth
            wsClosedMacroModal <- expectWorkspace stClosedMacroModal
            (stClosedMacroRes, _) <- runActionQueue env
                [ MacroAct (MacrosJsonFilePicked (mkSessionSeq 1) (FilePickSelected (ImportedFile "macros.json" macroFileJson)))
                , MacroAct (MacrosJsonExported (mkSessionSeq 1) (Left "disk error"))
                ]
                stClosedMacroModal
            wsClosedMacroRes <- expectWorkspace stClosedMacroRes
            wsClosedMacroRes.tools.macroStore `shouldBe` wsClosedMacroModal.tools.macroStore
            wsClosedMacroRes.tools.macroUiState.managerError `shouldBe` Nothing

            let stReplayingMacro :: ClientState
                stReplayingMacro = withWs (\ ws -> ws { tools = ws.tools { macroUiState = ws.tools.macroUiState { activeReplayId = Just 7 } } }) stAuth
            wsReplayingMacro <- expectWorkspace stReplayingMacro
            (stReplayRes, _) <- runActionQueue env
                [MacroAct (MacrosJsonFilePicked (mkSessionSeq 1) (FilePickSelected (ImportedFile "macros.json" macroFileJson)))]
                stReplayingMacro
            wsReplayRes <- expectWorkspace stReplayRes
            wsReplayRes.tools.macroStore `shouldBe` wsReplayingMacro.tools.macroStore

            -- 4) Shortcut export & import work on mobile touch (isNarrowViewport && hasCoarsePointer),
            --    sync shortcuts to editor + server, and preserve shortcutsTransferError until modal close
            let stMobileShortcuts :: ClientState
                stMobileShortcuts = withDev
                    (\ dev -> dev
                        { isNarrowViewport = True
                        , hasCoarsePointer = True
                        }
                    )
                    $ withWs
                        (\ ws -> ws
                            { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                            , tools = setWsCustomShortcuts
                                (Map.singleton (TargetBuiltin ScBold) (OverrideChord (KeyChord True True False (KeyLetter 'B'))))
                                ws.tools
                            }
                        )
                        stAuth
            wsMobileShortcuts <- expectWorkspace stMobileShortcuts
            writeIORef exportsRef []
            (stAfterScExp, _) <- runActionQueue env [ShortcutEditorAct OpExportShortcutsJson] stMobileShortcuts
            wsAfterScExp <- expectWorkspace stAfterScExp
            wsAfterScExp.tools.shortcutsTransferError `shouldBe` Nothing
            scExports <- readIORef exportsRef
            length scExports `shouldBe` 1
            let exportedScText :: Text
                exportedScText = case scExports of
                    (firstSpec : _) -> firstSpec.content
                    []              -> ""

            -- Import invalid JSON on mobile touch -> shortcutsTransferError is NOT wiped by mobile touch invariant!
            writeIORef pickResultRef (FilePickSelected (ImportedFile "wrong.json" macroFileJson))
            (stMobileScErr, _) <- runActionQueue env [ShortcutEditorAct OpImportShortcutsJson] stAfterScExp
            wsMobileScErr <- expectWorkspace stMobileScErr
            wsMobileScErr.tools.shortcutsTransferError `shouldBe` Just jaMessages.prefsSyncUi.errTransferWrongKindShortcuts

            -- Import valid shortcuts JSON on mobile touch -> replaces customShortcuts, clears error, syncs editor & server
            writeIORef pickResultRef (FilePickSelected (ImportedFile "shortcuts.json" exportedScText))
            writeIORef cmdRef []
            writeIORef reqRef []
            (stMobileScOk, _) <- runActionQueue env [ShortcutEditorAct OpImportShortcutsJson]
                (withWs (\ ws -> ws
                    { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                    , tools = setWsCustomShortcuts Map.empty ws.tools
                    }) stMobileScErr)
            wsMobileScOk <- expectWorkspace stMobileScOk
            wsMobileScOk.tools.shortcutsTransferError `shouldBe` Nothing
            wsMobileScOk.tools.customShortcuts `shouldBe` wsMobileShortcuts.tools.customShortcuts
            scCmds <- readIORef cmdRef
            let isSyncShortcutsCmd :: EditorCommand -> Bool
                isSyncShortcutsCmd CmdSyncShortcuts{} = True
                isSyncShortcutsCmd _                  = False
            any isSyncShortcutsCmd scCmds `shouldBe` True
            scPuts <- filter (\ r -> r.method == MethodPut && r.url == "/api/me/preferences") <$> readIORef reqRef
            length scPuts `shouldBe` 1

            -- Closing shortcuts modal clears shortcutsTransferError; late async error after close never leaks into next open
            (stClosedSc, _) <- runActionQueue env [DisplayAct CloseShortcutsModal] stMobileScErr
            wsClosedSc <- expectWorkspace stClosedSc
            wsClosedSc.tools.shortcutsTransferError `shouldBe` Nothing
            (stLateScErr, _) <- runActionQueue env
                [ ShortcutEditorAct (ShortcutsJsonExported (mkSessionSeq 1) (Left "export failed"))
                , ShortcutEditorAct (ShortcutsJsonFilePicked (mkSessionSeq 1) (FilePickSelected (ImportedFile "shortcuts.json" exportedScText)))
                ]
                stClosedSc
            wsLateScErr <- expectWorkspace stLateScErr
            wsLateScErr.tools.shortcutsTransferError `shouldBe` Nothing
            wsLateScErr.tools.customShortcuts `shouldBe` wsClosedSc.tools.customShortcuts

            -- 5) TriggerSyncPreferencesNow ignores redundant triggers while syncing or push in flight;
            --    SetSyncDisplaySettings is ignored during logout
            writeIORef reqRef []
            let stBusySync :: ClientState
                stBusySync = withWs (\ ws -> ws { account = ws.account { prefsSync = ws.account.prefsSync { prefsSyncStatus = PrefsSyncSyncing } } }) stAuth
            _ <- runActionQueue env [PrefsSyncAct TriggerSyncPreferencesNow] stBusySync
            let stPushBusy :: ClientState
                stPushBusy = withWs (\ ws -> ws { account = ws.account { prefsSync = ws.account.prefsSync { prefsPushInFlight = True } } }) stAuth
            _ <- runActionQueue env [PrefsSyncAct TriggerSyncPreferencesNow] stPushBusy
            busyReqs <- readIORef reqRef
            busyReqs `shouldBe` []

            let stLoggingOut :: ClientState
                stLoggingOut = withWs (\ ws -> ws { ui = ws.ui { isLoggingOut = True } }) stAuth
            (stAfterLogoutToggle, _) <- runActionQueue env [DisplayAct (SetSyncDisplaySettings False)] stLoggingOut
            stAfterLogoutToggle.device.displaySettings.device.syncDisplaySettings `shouldBe` True

        it "renders canonical sync controls in Account tab (without duplicating toggles in Display tab), and JSON transfer controls in Shortcuts/Macros" $ do
            sessionAlice <- mkSampleAuthSession "user-v3" "alicev3" (Just "アリス")
            let renderHtml :: ClientState -> Text
                renderHtml s =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () s (viewClient jaMessages s)))

                -- 1) Unauthenticated Settings -> Display tab hides sync controls & shortcut
                stUnauthDisp :: ClientState
                stUnauthDisp = (initialClientState bundledExtensions)
                    { session = SessionUnauthenticated emptyAuthFormState (Just SettingsTabDisplay) False
                    }
                htmlUnauthDisp :: Text
                htmlUnauthDisp = renderHtml stUnauthDisp
            Txt.isInfixOf "tt-settings-display-tab" htmlUnauthDisp `shouldBe` True
            Txt.isInfixOf "tt-settings-sync-shortcut" htmlUnauthDisp `shouldBe` False
            Txt.isInfixOf "tt-sync-display-on" htmlUnauthDisp `shouldBe` False

            -- 2) Authenticated Settings -> Display tab shows compact sync status badge + Account tab shortcut ONLY (zero duplicated sync toggles!)
            let stAuthDisp :: ClientState
                stAuthDisp = withWs
                    (\ ws -> ws
                        { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabDisplay) }
                        , account = ws.account
                            { prefsSync = ws.account.prefsSync { prefsSyncStatus = PrefsSyncSynced 3 (Just sampleUtcTime) }
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
                htmlAuthDisp :: Text
                htmlAuthDisp = renderHtml stAuthDisp
            Txt.isInfixOf "tt-settings-sync-shortcut" htmlAuthDisp `shouldBe` True
            Txt.isInfixOf "tt-prefs-sync-badge is-synced" htmlAuthDisp `shouldBe` True
            Txt.isInfixOf "v3" htmlAuthDisp `shouldBe` True
            Txt.isInfixOf "tt-sync-display-on" htmlAuthDisp `shouldBe` False
            Txt.isInfixOf "tt-prefs-sync-now-btn" htmlAuthDisp `shouldBe` False

            -- 2b) Settings -> Account tab is the canonical home for sync display toggle & manual sync button, and disables manual sync when offline-cached
            let stAuthAcc :: ClientState
                stAuthAcc = withWs
                    (\ ws -> ws
                        { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                        , account = ws.account
                            { prefsSync = ws.account.prefsSync { prefsSyncStatus = PrefsSyncSynced 3 (Just sampleUtcTime) }
                            }
                        }
                    )
                    (mkAuthenticatedStateFor sessionAlice)
                htmlAuthAcc :: Text
                htmlAuthAcc = renderHtml stAuthAcc
            Txt.isInfixOf "tt-sync-display-on" htmlAuthAcc `shouldBe` True
            Txt.isInfixOf "tt-sync-display-off" htmlAuthAcc `shouldBe` True
            Txt.isInfixOf "tt-prefs-sync-now-btn" htmlAuthAcc `shouldBe` True
            Txt.isInfixOf ("disabled>" <> jaMessages.prefsSyncUi.syncActionNow <> "</button>") htmlAuthAcc `shouldBe` False

            let stOfflineCachedAcc :: ClientState
                stOfflineCachedAcc = withDev (\ dev -> dev { networkStatus = NetworkOnline })
                    $ withWs
                        (\ ws -> ws
                            { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                            , account = ws.account { prefsSync = ws.account.prefsSync { prefsSyncStatus = PrefsSyncPending } }
                            }
                        )
                        (mkOfflineStateFor sessionAlice.user)
                htmlOfflineCachedAcc :: Text
                htmlOfflineCachedAcc = renderHtml stOfflineCachedAcc
            Txt.isInfixOf ("disabled>" <> jaMessages.prefsSyncUi.syncActionNow <> "</button>") htmlOfflineCachedAcc `shouldBe` True
            Txt.isInfixOf ("(" <> jaMessages.prefsSyncUi.syncOfflineTag <> ")") htmlOfflineCachedAcc `shouldBe` True

            -- 3) Account settings tab renders sync section, error detail on PrefsSyncError, and local-only note when syncDisplaySettings = False
            let stAccount :: ClientState
                stAccount = withDev
                    (\ dev -> dev { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { syncDisplaySettings = False }) defaultDisplaySettings })
                    $ withWs
                        (\ ws -> ws
                            { ui      = ws.ui { activeModal = Just (ModalSettings SettingsTabAccount) }
                            , account = ws.account { prefsSync = ws.account.prefsSync { prefsSyncStatus = PrefsSyncError "同期競合エラー詳細" } }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
                htmlAccount :: Text
                htmlAccount = renderHtml stAccount
            Txt.isInfixOf "tt-account-sync-section" htmlAccount `shouldBe` True
            Txt.isInfixOf "tt-prefs-sync-badge is-error" htmlAccount `shouldBe` True
            Txt.isInfixOf "tt-prefs-sync-error" htmlAccount `shouldBe` True
            Txt.isInfixOf "同期競合エラー詳細" htmlAccount `shouldBe` True
            Txt.isInfixOf "tt-prefs-sync-local-note" htmlAccount `shouldBe` True

            -- 4) Macro manager modal renders JSON transfer bar (export disabled when empty, enabled when non-empty)
            let stMacroEmpty :: ClientState
                stMacroEmpty = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just ModalMacroManager } })
                    (mkAuthenticatedStateFor sessionAlice)
                htmlMacroEmpty :: Text
                htmlMacroEmpty = renderHtml stMacroEmpty
            Txt.isInfixOf "tt-prefs-transfer-bar" htmlMacroEmpty `shouldBe` True
            Txt.isInfixOf ("disabled>" <> jaMessages.prefsSyncUi.actionExportMacrosJson <> "</button>") htmlMacroEmpty `shouldBe` True
            Txt.isInfixOf "tt-macro-import-btn" htmlMacroEmpty `shouldBe` True

            let stMacroPopulated :: ClientState
                stMacroPopulated = withWs
                    (\ ws -> ws
                        { tools = ws.tools
                            { macroStore = MacroStore
                            { activeSlotId       = quickSlotId
                            , slots              = [MacroSlot quickSlotId "Q" [MacroInsertText "x"]]
                            , lastRepeatCount    = 1
                            , lastRepeatUntilEnd = False
                            }
                            }
                        }
                    )
                    stMacroEmpty
                htmlMacroPopulated :: Text
                htmlMacroPopulated = renderHtml stMacroPopulated
            Txt.isInfixOf "tt-macro-export-btn" htmlMacroPopulated `shouldBe` True
            Txt.isInfixOf ("disabled>" <> jaMessages.prefsSyncUi.actionExportMacrosJson <> "</button>") htmlMacroPopulated `shouldBe` False

            -- 5) Shortcuts modal renders JSON transfer bar & transfer error on mobile touch while keeping key-edit boxes hidden
            let stMobileScView :: ClientState
                stMobileScView = withDev
                    (\ dev -> dev
                        { isNarrowViewport = True
                        , hasCoarsePointer = True
                        }
                    )
                    $ withWs
                        (\ ws -> ws
                            { ui    = ws.ui { activeModal = Just (ModalSettings SettingsTabShortcuts) }
                            , tools = ws.tools { shortcutsTransferError = Just "種別不一致テスト" }
                            }
                        )
                        (mkAuthenticatedStateFor sessionAlice)
                htmlMobileScView :: Text
                htmlMobileScView = renderHtml stMobileScView
            Txt.isInfixOf "tt-shortcuts-export-btn" htmlMobileScView `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-import-btn" htmlMobileScView `shouldBe` True
            Txt.isInfixOf "tt-prefs-transfer-error" htmlMobileScView `shouldBe` True
            Txt.isInfixOf "種別不一致テスト" htmlMobileScView `shouldBe` True
            Txt.isInfixOf "tt-shortcuts-edit-toggle" htmlMobileScView `shouldBe` False
            Txt.isInfixOf "tt-shortcuts-error-box" htmlMobileScView `shouldBe` False


    describe "M68 Phase 2: Draft Center, Enhanced 3-way Merge, Opt-in Idle Auto-Save & Full JSON Backup Options" $ do
        it "manages Draft Center items across folders (open, discard single, 2-step discard all preserving orphans, sync, modal exclusivity)" $ do
            authBase <- mkAuthenticatedState
            ownerUid <- maybe (fail "missing authenticated user id") pure (currentUserId authBase)
            docA <- mkSampleDocument "doc-dc-a" "フォルダAの文書"
            docB <- mkSampleDocument "doc-dc-b" "フォルダBの文書"
            docOrphanId <- expectRight (mkDocumentId "doc-dc-orphan")
            docPendingId <- expectRight (mkDocumentId "doc-dc-pending")
            pendingTitle <- expectRight (mkDocumentTitle "未同期文書")
            let sdB :: StoredDraft
                sdB = StoredDraft
                    { docId         = docB.id
                    , ownerId       = Just ownerUid
                    , titleInput    = "フォルダBの未保存下書き"
                    , body          = DocumentBody "書きかけB"
                    , format        = FormatMarkdown
                    , folderInput   = "別フォルダ/下層"
                    , tagsInput     = "推敲"
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleLaterUtcTime
                    }
                sdOrphan :: StoredDraft
                sdOrphan = StoredDraft
                    { docId         = docOrphanId
                    , ownerId       = Just ownerUid
                    , titleInput    = "孤立下書き"
                    , body          = DocumentBody "削除済み本文"
                    , format        = FormatMarkdown
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = sampleUtcTime
                    , savedAt       = sampleUtcTime
                    }
                psPending :: PendingSyncSave
                psPending = PendingSyncSave
                    { docId         = docPendingId
                    , ownerId       = ownerUid
                    , title         = pendingTitle
                    , body          = DocumentBody "オフライン保存"
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = Nothing
                    , baseRevision  = initialRevisionNumber
                    , baseUpdatedAt = Just sampleUtcTime
                    , baseMetadata  = Nothing
                    , isLocalCreate = True
                    , queuedAt      = sampleLaterUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                stSeed :: ClientState
                stSeed = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docA (withDraftBody (DocumentBody "現在編集中の未保存本文") (draftFromDocument docA))
                    $ withWs
                        (\ ws -> ws
                            { drafts = ws.drafts
                                { storedDrafts   = Map.fromList [(docB.id, sdB), (docOrphanId, sdOrphan)]
                                , orphanedDrafts = Map.singleton docOrphanId sdOrphan
                                }
                            , sync   = ws.sync { pendingSaves = Map.singleton docPendingId psPending }
                            }
                        )
                        authBase
            map (\ (did, _, _) -> did) (collectDraftCenterStoredDrafts stSeed) `shouldBe` [docB.id, docA.id]
            countDraftCenterItems stSeed `shouldBe` 4

            (env, _, _, _, deletedIdsRef, _) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)

            (stOpen, _) <- runActionQueue env [DraftCenterMergeAct OpenDraftCenter] stSeed
            isDraftCenterOpen stOpen `shouldBe` True
            let dcHtml :: Text
                dcHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpen (viewClient jaMessages stOpen)))
            dcHtml `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.draftCenterTitle
            dcHtml `shouldSatisfy` Txt.isInfixOf "フォルダBの未保存下書き"
            dcHtml `shouldSatisfy` Txt.isInfixOf "未同期文書"
            dcHtml `shouldSatisfy` Txt.isInfixOf "tt-draft-center-count-badge"

            (stBlocked, _) <- runActionQueue env [BackupZipAct OpenBackupZipModal] stOpen
            isBackupModalOpen stBlocked `shouldBe` False

            (stNavGuarded, _) <- runActionQueue env [DraftCenterMergeAct (DraftCenterOpenDocument docB.id)] stOpen
            isDraftCenterOpen stNavGuarded `shouldBe` False
            pendingNavigationMaybe stNavGuarded `shouldBe` Just (NavOpenDocument docB.id)

            (stDiscardB, _) <- runActionQueue env [DraftCenterMergeAct (DraftCenterDiscardDraft docB.id)] stOpen
            wsDiscardB <- expectWorkspace stDiscardB
            Map.member docB.id wsDiscardB.drafts.storedDrafts `shouldBe` False
            Map.member docOrphanId wsDiscardB.drafts.orphanedDrafts `shouldBe` True
            deletedAfterB <- readIORef deletedIdsRef
            deletedAfterB `shouldBe` [docB.id]

            writeIORef deletedIdsRef []
            (stConfirmStep, _) <- runActionQueue env [DraftCenterMergeAct DraftCenterRequestDiscardAllDrafts] stOpen
            wsConfirmStep <- expectWorkspace stConfirmStep
            wsConfirmStep.drafts.draftCenter.confirmDiscardAllDrafts `shouldBe` True
            (stCancelStep, _) <- runActionQueue env [DraftCenterMergeAct DraftCenterCancelDiscardAllDrafts] stConfirmStep
            wsCancelStep <- expectWorkspace stCancelStep
            wsCancelStep.drafts.draftCenter.confirmDiscardAllDrafts `shouldBe` False

            (stDiscardedAll, _) <- runActionQueue env [DraftCenterMergeAct DraftCenterRequestDiscardAllDrafts, DraftCenterMergeAct DraftCenterConfirmDiscardAllDrafts] stOpen
            wsDiscardedAll <- expectWorkspace stDiscardedAll
            wsDiscardedAll.drafts.draftCenter.confirmDiscardAllDrafts `shouldBe` False
            isCurrentDocumentDirty stDiscardedAll `shouldBe` False
            (activeDraftOrEmpty stDiscardedAll).body `shouldBe` docA.body
            collectDraftCenterStoredDrafts stDiscardedAll `shouldBe` []
            Map.member docOrphanId wsDiscardedAll.drafts.orphanedDrafts `shouldBe` True
            deletedAll <- readIORef deletedIdsRef
            Set.fromList deletedAll `shouldBe` Set.fromList [docA.id, docB.id]

        it "enhances 3-way merge with Base comparison, full diff preview, conflict stepping, custom template paste, and save-as-new" $ do
            authBase <- mkAuthenticatedState
            ownerUid <- maybe (fail "missing authenticated user id") pure (currentUserId authBase)
            rev1 <- expectRight (mkRevisionNumber 1)
            rev2 <- expectRight (mkRevisionNumber 2)
            docBase <- mkSampleDocument "doc-m68-merge" "合流テスト"
            let docSrv :: Document
                docSrv = withDocRevision rev2 (withDocBody (DocumentBody "共通1\nサーバ変更A\n共通2\nサーバ変更B\n") docBase)
                localPs :: PendingSyncSave
                localPs = PendingSyncSave
                    { docId         = docBase.id
                    , ownerId       = ownerUid
                    , title         = docBase.title
                    , body          = DocumentBody "共通1\nローカル変更A\n共通2\nローカル変更B\n"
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
                outcome :: MergeOutcome
                outcome = mergeThreeWay
                    "共通1\n元のA\n共通2\n元のB\n"
                    (toText localPs.body)
                    (toText docSrv.body)
                ms0 :: MergeSession
                ms0 = MergeSession
                    { docId                 = docBase.id
                    , baseRevision          = rev1
                    , baseTitle             = docBase.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = docSrv
                    , localSave             = localPs
                    , baseBody              = DocumentBody "共通1\n元のA\n共通2\n元のB\n"
                    , mergeOutcome          = outcome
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
            outcome.conflictCount `shouldBe` 2

            let (previewUnresTxt, unresCnt) = buildMergedPreviewText "ローカル" "サーバ" ms0
            unresCnt `shouldBe` 2
            previewUnresTxt `shouldSatisfy` Txt.isInfixOf "<<<<<<< ローカル"

            savedAsNewDoc <- mkSampleDocument "doc-m68-merge-new" "合流テスト (マージ保存)"
            (env, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPost && Txt.isSuffixOf "/api/documents" req.url
                    then pure (Right (mkHttpResponse 201 (encodeStrict savedAsNewDoc)))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))

            let stMerge0 :: ClientState
                stMerge0 = withWs
                    (\ ws -> ws
                        { sync = ws.sync
                            { syncConflicts = Map.singleton docBase.id (SyncConflict docBase.id ownerUid localPs sampleLaterUtcTime "競合" ConflictRevisionMismatch)
                            }
                        , ui   = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady ms0)) }
                        }
                    )
                    authBase

            (stStep1, _) <- runActionQueue env [DraftCenterMergeAct (JumpToMergeConflictStep 1)] stMerge0
            case conflictMergeMaybe stStep1 of
                Just (MergeReady ms1) -> ms1.activeConflictIdx `shouldBe` Just (nextConflictIndex zeroConflictIndex)
                _                     -> expectationFailure "expected MergeReady"
            (stStepWrap, _) <- runActionQueue env [DraftCenterMergeAct (JumpToMergeConflictStep 1)] stStep1
            case conflictMergeMaybe stStepWrap of
                Just (MergeReady msW) -> msW.activeConflictIdx `shouldBe` Just zeroConflictIndex
                _                     -> expectationFailure "expected MergeReady"

            (stBaseCmp, _) <- runActionQueue env
                [ DraftCenterMergeAct (SetMergeCompareBaseline MergeCompareFromBase)
                , DraftCenterMergeAct (InsertConflictCustomTemplate zeroConflictIndex ChooseBothOursFirst)
                , DraftCenterMergeAct (SelectMergeChoice (nextConflictIndex zeroConflictIndex) ChooseTheirs)
                ]
                stStepWrap
            let baseCmpHtml :: Text
                baseCmpHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBaseCmp (viewClient jaMessages stBaseCmp)))
            baseCmpHtml `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.mergeCompareBaseToOursLabel
            baseCmpHtml `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.mergeCustomInsertBase
            baseCmpHtml `shouldSatisfy` Txt.isInfixOf "data-merge-shortcut=\"next\""

            (stPrevSrv, _) <- runActionQueue env [DraftCenterMergeAct (SetMergeViewTab MergeTabPreview), DraftCenterMergeAct (ExpandMergePreviewDiff True)] stBaseCmp
            case conflictMergeMaybe stPrevSrv of
                Just (MergeReady msP) -> do
                    msP.mergeViewTab `shouldBe` MergeTabPreview
                    msP.previewDiffLineLimit `shouldBe` maxBound
                    let (_, addSrv, _, unresP) = buildMergePreviewDiff "ローカル" "サーバ" msP
                    unresP `shouldBe` 0
                    addSrv `shouldSatisfy` (> 0)
                _ -> expectationFailure "expected MergeReady preview"
            (stPrevBase, _) <- runActionQueue env [DraftCenterMergeAct (SetMergePreviewBaseline MergePreviewVsBase)] stPrevSrv
            let prevHtml :: Text
                prevHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stPrevBase (viewClient jaMessages stPrevBase)))
            prevHtml `shouldSatisfy` Txt.isInfixOf "tt-merge-preview-pane"
            prevHtml `shouldSatisfy` Txt.isInfixOf "tt-diff-view"

            case conflictMergeMaybe stPrevBase of
                Just (MergeReady msFinal) -> do
                    createReq <- expectRight (buildMergeSaveAsNewRequest "無題" jaMessages.diffUi.mergeSaveAsNewTitleSuffix jaMessages.diffUi.mergeSaveAsNewNoteSuffix msFinal)
                    toText createReq.title `shouldBe` "合流テスト (マージ保存)"
                    fmap toText createReq.revisionNote `shouldBe` Just "r2 との 3-way マージ結果を別文書として保存"
                _ -> expectationFailure "expected MergeReady final"

            writeIORef reqRef []
            (stSavedNew, _) <- runActionQueue env [DraftCenterMergeAct SaveMergedAsNewDocument] stPrevBase
            wsSavedNew <- expectWorkspace stSavedNew
            conflictMergeMaybe stSavedNew `shouldBe` Nothing
            Map.member docBase.id wsSavedNew.sync.syncConflicts `shouldBe` False
            selectedDocId stSavedNew `shouldBe` Just savedAsNewDoc.id
            statusNoticeMessage stSavedNew `shouldBe` Just jaMessages.diffUi.noticeMergeSavedAsNew
            postReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/api/documents" r.url) postReqs `shouldBe` True

        it "enforces opt-in IdleAutoSaveInterval defaults, JSON roundtrip, sequence guards, and revision note tagging" $ do
            defaultDisplaySettings.device.idleAutoSaveInterval `shouldBe` IdleAutoSaveOff
            idleAutoSaveIntervalMs IdleAutoSaveOff `shouldBe` Nothing
            idleAutoSaveIntervalMs IdleAutoSave30s `shouldBe` Just 30000
            idleAutoSaveIntervalMs IdleAutoSave60s `shouldBe` Just 60000
            idleAutoSaveIntervalMs IdleAutoSave120s `shouldBe` Just 120000
            decodeIdleAutoSaveInterval (encodeIdleAutoSaveInterval IdleAutoSave60s) `shouldBe` IdleAutoSave60s
            decodeDisplaySettingsJson "{}" `shouldBe` defaultDisplaySettings
            let ds30 :: DisplaySettings
                ds30 = setDisplayDevice (defaultDeviceLayoutPrefs { idleAutoSaveInterval = IdleAutoSave30s }) defaultDisplaySettings
            decodeDisplaySettingsJson (encodeDisplaySettingsJson ds30) `shouldBe` ds30
            (applySyncedDisplaySettings (extractSyncedDisplaySettings defaultDisplaySettings) ds30).device.idleAutoSaveInterval `shouldBe` IdleAutoSave30s

            authBase <- mkAuthenticatedState
            doc0 <- mkSampleDocument "doc-m68-idle" "自動保存テスト"
            let savedDoc :: Document
                savedDoc = withDocRevision (nextRevisionNumber doc0.revision) (withDocBody (DocumentBody "自動保存本文") doc0)
            putBodiesRef <- newIORef ([] :: [ByteString])
            (baseEnv, _, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-idle" req.url
                    then do
                        forM_ req.body (\ b -> modifyIORef' putBodiesRef (<> [b]))
                        pure (Right (mkHttpResponse 200 (encodeStrict savedDoc)))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))

            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft doc0 (withDraftBody (DocumentBody "自動保存本文") (draftFromDocument doc0)) authBase
            wsDirty <- expectWorkspace stDirty

            (stStillDirty, _) <- runActionQueue baseEnv [DisplayAct (IdleAutoSaveTimerFired stDirty.device.authSessionSeq wsDirty.drafts.draftCenter.idleAutoSaveSeq doc0.id)] stDirty
            isCurrentDocumentDirty stStillDirty `shouldBe` True
            readIORef putBodiesRef `shouldReturn` []

            let stEnabledModal :: ClientState
                stEnabledModal = withDev
                    (\ dev -> dev { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { idleAutoSaveInterval = IdleAutoSave30s }) defaultDisplaySettings })
                    $ withWs
                        (\ ws -> ws
                            { drafts = ws.drafts { draftCenter = ws.drafts.draftCenter { idleAutoSaveSeq = mkReqSeq 5 } }
                            , ui     = ws.ui { activeModal = Just ModalDraftCenter }
                            }
                        )
                        stDirty
            (_, _) <- runActionQueue baseEnv
                [ DisplayAct (IdleAutoSaveTimerFired stEnabledModal.device.authSessionSeq (mkReqSeq 4) doc0.id)
                , DisplayAct (IdleAutoSaveTimerFired stEnabledModal.device.authSessionSeq (mkReqSeq 5) doc0.id)
                ]
                stEnabledModal
            readIORef putBodiesRef `shouldReturn` []

            let stEnabledReady :: ClientState
                stEnabledReady = withWs (\ ws -> ws { ui = ws.ui { activeModal = Nothing } }) stEnabledModal
            (stAutoSaved, _) <- runActionQueue baseEnv [DisplayAct (IdleAutoSaveTimerFired stEnabledReady.device.authSessionSeq (mkReqSeq 5) doc0.id)] stEnabledReady
            isCurrentDocumentDirty stAutoSaved `shouldBe` False
            bodies <- readIORef putBodiesRef
            length bodies `shouldBe` 1
            case bodies of
                (rawB : _) -> TxtEnc.decodeUtf8Lenient rawB `shouldSatisfy` Txt.isInfixOf jaMessages.diffUi.idleAutoSaveRevisionNote
                []         -> expectationFailure "expected PUT body"

        it "supports full JSON backup options (include trashed & include revisions) and parses metadata counts backward-compatibly" $ do
            encodeBulkExportHeaderWithOptions sampleUtcTime False False `shouldBe` encodeBulkExportHeader sampleUtcTime
            let hdrFull :: Text
                hdrFull = encodeBulkExportHeaderWithOptions sampleUtcTime True True
            hdrFull `shouldSatisfy` Txt.isInfixOf "\"include_trashed\":true"
            hdrFull `shouldSatisfy` Txt.isInfixOf "\"include_revisions\":true"

            docActive <- mkSampleDocument "doc-bk-active" "通常文書"
            docTrashed0 <- mkSampleDocument "doc-bk-trashed" "ゴミ箱文書"
            let docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleLaterUtcTime) docTrashed0
            revId1 <- expectRight (mkRevisionId "rev-bk-1")
            hashVal <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let revSum1 :: RevisionSummary
                revSum1 = RevisionSummary revId1 docActive.id initialRevisionNumber Nothing docActive.title FormatMarkdown hashVal sampleUtcTime Nothing Nothing (clampNonNegativeInt 2) zeroNonNegativeInt
                revDet1 :: RevisionDetail
                revDet1 = RevisionDetail
                    { summary = revSum1
                    , body    = docActive.body
                    , diff    = emptyUnifiedDiff
                    }

            let fullJson :: Text
                fullJson =
                    hdrFull
                        <> encodeBulkExportDocWithRevisionsJson docActive (Just [revDet1])
                        <> ","
                        <> encodeBulkExportDocWithRevisionsJson docTrashed (Just [])
                        <> encodeBulkExportFooter 2
            parsedFull <- expectRight (parseBackupBundleJson fullJson)
            parsedFull.totalCount `shouldBe` 2
            parsedFull.trashedCount `shouldBe` 1
            parsedFull.totalRevisionCount `shouldBe` 1

            (env, reqRef, _, _, _, exportsRef) <- mkFullMockClientEnv
                (\ req ->
                    if req.method == MethodGet && Txt.isInfixOf "/api/documents?" req.url
                        then do
                            let docs = if Txt.isInfixOf "status=all" req.url
                                    then [toDocumentSummary docActive, toDocumentSummary docTrashed]
                                    else [toDocumentSummary docActive]
                            pure (Right (mkHttpResponse 200 (encodeStrict (DocumentListResponse docs (clampNonNegativeInt (length docs)) Map.empty Nothing))))
                    else if req.method == MethodGet && Txt.isSuffixOf "/api/documents/doc-bk-active" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict docActive)))
                    else if req.method == MethodGet && Txt.isSuffixOf "/api/documents/doc-bk-trashed" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict docTrashed)))
                    else if req.method == MethodGet && Txt.isInfixOf "/doc-bk-active/revisions/1" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict revDet1)))
                    else if req.method == MethodGet && Txt.isInfixOf "/doc-bk-active/revisions" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [revSum1] (clampNonNegativeInt 1) Nothing))))
                    else if req.method == MethodGet && Txt.isInfixOf "/doc-bk-trashed/revisions" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict (RevisionListResponse [] zeroNonNegativeInt Nothing))))
                    else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                )
                (pure (Right []))
                (pure FilePickCancelled)

            authBase <- mkAuthenticatedState
            (stDone, _) <- runActionQueue env
                [ BackupZipAct ToggleBackupIncludeTrashed
                , BackupZipAct ToggleBackupIncludeRevisions
                , BackupZipAct RequestBulkExport
                ]
                authBase
            wsDone <- expectWorkspace stDone
            wsDone.transfer.bulkExport.isBulkExporting `shouldBe` False
            reqs <- readIORef reqRef
            any (\ r -> Txt.isInfixOf "status=all" r.url) reqs `shouldBe` True
            any (\ r -> Txt.isInfixOf "/doc-bk-active/revisions/1" r.url) reqs `shouldBe` True
            specs <- readIORef exportsRef
            case specs of
                [outSpec] -> do
                    parsedOut <- expectRight (parseBackupBundleJson outSpec.content)
                    parsedOut.totalCount `shouldBe` 2
                    parsedOut.trashedCount `shouldBe` 1
                    parsedOut.totalRevisionCount `shouldBe` 1
                _ -> expectationFailure "expected single exported full backup JSON spec"

        it "guards SaveMergedAsNewDocument against unsaved/pending edits, handles busy & HTTP errors, covers Draft Center offline/conflict/orphan actions, PendingBodySynced/offline idle auto-save, and offline/error full backup" $ do
            authBase <- mkAuthenticatedState
            ownerUid <- maybe (fail "missing authenticated user id") pure (currentUserId authBase)
            rev1 <- expectRight (mkRevisionNumber 1)
            rev2 <- expectRight (mkRevisionNumber 2)
            docConflict <- mkSampleDocument "doc-m68-edge-conf" "競合文書"
            docDirtyOther <- mkSampleDocument "doc-m68-edge-other" "編集中別文書"
            savedNewDoc <- mkSampleDocument "doc-m68-edge-new" "競合文書 (マージ保存)"
            let docSrv :: Document
                docSrv = withDocRevision rev2 (withDocBody (DocumentBody "共通\nサーバ行\n") docConflict)
                localPs :: PendingSyncSave
                localPs = PendingSyncSave
                    { docId         = docConflict.id
                    , ownerId       = ownerUid
                    , title         = docConflict.title
                    , body          = DocumentBody "共通\nローカル行\n"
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
                outcome :: MergeOutcome
                outcome = mergeThreeWay "共通\n元行\n" (toText localPs.body) (toText docSrv.body)
                msResolved :: MergeSession
                msResolved = MergeSession
                    { docId                 = docConflict.id
                    , baseRevision          = rev1
                    , baseTitle             = docConflict.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = docSrv
                    , localSave             = localPs
                    , baseBody              = DocumentBody "共通\n元行\n"
                    , mergeOutcome          = outcome
                    , choices               = Map.singleton zeroConflictIndex ChooseOurs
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

            -- 1. SaveMergedAsNewDocument flushes pending CodeMirror body and prompts NavSaveMergedAsNew when another document is dirty
            revIdConf1 <- expectRight (mkRevisionId "rev-m68-edge-conf-1")
            hashConf1 <- expectRight (mkContentHash (Txt.replicate 64 "e"))
            let baseRevDet :: RevisionDetail
                baseRevDet = RevisionDetail
                    { summary = RevisionSummary
                        { id               = revIdConf1
                        , documentId       = docConflict.id
                        , revision         = rev1
                        , parentRevisionId = Nothing
                        , title            = docConflict.title
                        , format           = FormatMarkdown
                        , contentHash      = hashConf1
                        , createdAt        = sampleUtcTime
                        , note             = Nothing
                        , snapshotLabel    = Nothing
                        , addedLines       = clampNonNegativeInt 2
                        , removedLines     = zeroNonNegativeInt
                        }
                    , body = DocumentBody "共通\n元行\n"
                    , diff = emptyUnifiedDiff
                    }
            (baseEnv, reqRef, _) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPost && Txt.isSuffixOf "/api/documents" req.url
                    then pure (Right (mkHttpResponse 201 (encodeStrict savedNewDoc)))
                else if req.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-edge-other" req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict (withDocRevision rev2 (withDocBody (DocumentBody "未保存の本文") docDirtyOther)))))
                else if req.method == MethodGet && Txt.isSuffixOf "/api/documents/doc-m68-edge-conf/revisions/1" req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict baseRevDet)))
                else if req.method == MethodGet && Txt.isSuffixOf "/api/documents/doc-m68-edge-conf" req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict docSrv)))
                else pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))

            let pendingFlushEnv :: ClientEnv
                pendingFlushEnv = baseEnv
                    { consumePendingBody = pure $ Just PendingEditorBody
                        { body        = "未保存の本文"
                        , stats       = computeTextStats "未保存の本文"
                        , docId       = Just (toText docDirtyOther.id)
                        , syncVersion = Just 0
                        }
                    }
                stDirtyOther :: ClientState
                stDirtyOther = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    $ withEditorDoc docDirtyOther
                    $ withWs
                        (\ ws -> ws
                            { sync = ws.sync
                                { syncConflicts = Map.singleton docConflict.id (SyncConflict docConflict.id ownerUid localPs sampleLaterUtcTime "競合" ConflictRevisionMismatch)
                                }
                            , ui   = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady msResolved)) }
                            }
                        )
                        authBase
            (stGuarded, _) <- runActionQueue pendingFlushEnv [DraftCenterMergeAct SaveMergedAsNewDocument] stDirtyOther
            pendingNavigationMaybe stGuarded `shouldBe` Just NavSaveMergedAsNew
            hasPendingBody stGuarded `shouldBe` False
            isCurrentDocumentDirty stGuarded `shouldBe` True
            guardedReqs <- readIORef reqRef
            any (\ r -> r.method == MethodPost) guardedReqs `shouldBe` False
            -- ConfirmSaveAndNavigate saves docDirtyOther first then executes NavSaveMergedAsNew
            (stSavedBoth, _) <- runActionQueue baseEnv [DocumentsAct ConfirmSaveAndNavigate] stGuarded
            selectedDocId stSavedBoth `shouldBe` Just savedNewDoc.id
            conflictMergeMaybe stSavedBoth `shouldBe` Nothing
            reqsBoth <- readIORef reqRef
            any (\ r -> r.method == MethodPut && Txt.isSuffixOf "/api/documents/doc-m68-edge-other" r.url) reqsBoth `shouldBe` True
            any (\ r -> r.method == MethodPost && Txt.isSuffixOf "/api/documents" r.url) reqsBoth `shouldBe` True

            -- ConfirmDiscardNavigation reverts dirty doc and executes NavSaveMergedAsNew
            writeIORef reqRef []
            (stDiscardedNav, _) <- runActionQueue baseEnv [DocumentsAct ConfirmDiscardNavigation] stGuarded
            selectedDocId stDiscardedNav `shouldBe` Just savedNewDoc.id
            conflictMergeMaybe stDiscardedNav `shouldBe` Nothing

            -- Unresolved conflict error, isSavingAsNew busy guard, and HTTP 500 error recovery
            let stUnresolved :: ClientState
                stUnresolved = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady (msResolved { choices = Map.empty }))) } }) authBase
            (stUnresErr, _) <- runActionQueue baseEnv [DraftCenterMergeAct SaveMergedAsNewDocument] stUnresolved
            stUnresErr.device.lastError `shouldBe` Just jaMessages.errMergeUnresolved
            let stBusyNew :: ClientState
                stBusyNew = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady (msResolved { isSavingAsNew = True }))) } }) authBase
            (stStillBusy, _) <- runActionQueue baseEnv [DraftCenterMergeAct CloseConflictMerge, DraftCenterMergeAct (SelectMergeChoice zeroConflictIndex ChooseTheirs)] stBusyNew
            conflictMergeMaybe stStillBusy `shouldBe` conflictMergeMaybe stBusyNew
            (stHttpErr, _) <- runActionQueue baseEnv [DraftCenterMergeAct (MergedSavedAsNew authBase.device.authSessionSeq docConflict.id (Left (ClientHttpError 500 "server error")))] stBusyNew
            case conflictMergeMaybe stHttpErr of
                Just (MergeReady msAfterErr) -> msAfterErr.isSavingAsNew `shouldBe` False
                _                            -> expectationFailure "expected MergeReady with isSavingAsNew=False"
            stHttpErr.device.lastError `shouldSatisfy` isJust

            -- 2. Draft Center remaining actions (OpenMerge, RecoverConflictAsNew, DiscardConflict, DiscardOrphan, offline mode)
            docOrphanId <- expectRight (mkDocumentId "doc-dc-orphan-edge")
            let sdOrphan :: StoredDraft
                sdOrphan = StoredDraft docOrphanId (Just ownerUid) "孤立" (DocumentBody "孤立本文") FormatMarkdown "" "" sampleUtcTime sampleLaterUtcTime
                scConflict :: SyncConflict
                scConflict = SyncConflict docConflict.id ownerUid localPs sampleLaterUtcTime "競合" ConflictRevisionMismatch
                stDc :: ClientState
                stDc = withWs
                    (\ ws -> ws
                        { drafts = ws.drafts { orphanedDrafts = Map.singleton docOrphanId sdOrphan }
                        , sync   = ws.sync { syncConflicts = Map.singleton docConflict.id scConflict }
                        , ui     = ws.ui { activeModal = Just ModalDraftCenter }
                        }
                    )
                    authBase
            (stDcDiscOrph, _) <- runActionQueue baseEnv [DraftCenterMergeAct (DraftCenterDiscardOrphan docOrphanId)] stDc
            wsDcDiscOrph <- expectWorkspace stDcDiscOrph
            Map.null wsDcDiscOrph.drafts.orphanedDrafts `shouldBe` True
            isDraftCenterOpen stDcDiscOrph `shouldBe` True
            (stDcDiscConf, _) <- runActionQueue baseEnv [DraftCenterMergeAct (DraftCenterDiscardConflict docConflict.id)] stDc
            wsDcDiscConf <- expectWorkspace stDcDiscConf
            Map.null wsDcDiscConf.sync.syncConflicts `shouldBe` True
            (stDcMerge, _) <- runActionQueue baseEnv [DraftCenterMergeAct (DraftCenterOpenMerge docConflict.id)] stDc
            isDraftCenterOpen stDcMerge `shouldBe` False
            conflictMergeMaybe stDcMerge `shouldSatisfy` isJust
            let stDcOffline :: ClientState
                stDcOffline = withDev (\ dev -> dev { networkStatus = NetworkOffline }) stDc
                dcOffHtml :: Text
                dcOffHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDcOffline (viewClient jaMessages stDcOffline)))
            dcOffHtml `shouldSatisfy` Txt.isInfixOf "tt-draft-center-modal"

            -- 3. Idle Auto-Save: validation failure stays silent, offline queues pendingSave with revisionNote
            let stInvalidTitle :: ClientState
                stInvalidTitle = mapActiveEditor (\ ed -> ed { metaDirty = True })
                    $ withEditorDocAndDraft docDirtyOther (withDraftTitle (Txt.replicate 300 "長") (draftFromDocument docDirtyOther))
                    $ withDev (\ dev -> dev { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { idleAutoSaveInterval = IdleAutoSave30s }) defaultDisplaySettings })
                    $ withWs (\ ws -> ws { drafts = ws.drafts { draftCenter = ws.drafts.draftCenter { idleAutoSaveSeq = mkReqSeq 7 } } })
                        authBase
            (stStillInvalid, _) <- runActionQueue baseEnv [DisplayAct (IdleAutoSaveTimerFired stInvalidTitle.device.authSessionSeq (mkReqSeq 7) docDirtyOther.id)] stInvalidTitle
            stStillInvalid.device.lastError `shouldBe` Nothing
            isCurrentDocumentDirty stStillInvalid `shouldBe` True

            let stOfflineDirty :: ClientState
                stOfflineDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docDirtyOther (withDraftBody (DocumentBody "オフライン自動保存") (draftFromDocument docDirtyOther))
                    $ withDev
                        (\ dev -> dev
                            { networkStatus   = NetworkOffline
                            , displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { idleAutoSaveInterval = IdleAutoSave30s }) defaultDisplaySettings
                            }
                        )
                    $ withWs (\ ws -> ws { drafts = ws.drafts { draftCenter = ws.drafts.draftCenter { idleAutoSaveSeq = mkReqSeq 8 } } })
                        authBase
            (stOffQueued, _) <- runActionQueue baseEnv [DisplayAct (IdleAutoSaveTimerFired stOfflineDirty.device.authSessionSeq (mkReqSeq 8) docDirtyOther.id)] stOfflineDirty
            wsOffQueued <- expectWorkspace stOffQueued
            case Map.lookup docDirtyOther.id wsOffQueued.sync.pendingSaves of
                Just ps -> fmap toText ps.revisionNote `shouldBe` Just jaMessages.diffUi.idleAutoSaveRevisionNote
                Nothing -> expectationFailure "expected offline idle auto-save to enqueue PendingSyncSave"

            -- 4. Offline full JSON backup forces includeRevisions=False, includes trashed cached docs, and revision fetch error aborts handle
            docTrashed0 <- mkSampleDocument "doc-bk-off-trash" "オフラインゴミ箱文書"
            let docTrashed :: Document
                docTrashed = withDocDeletedAt (Just sampleLaterUtcTime) docTrashed0
            abortedHandlesRef <- newIORef ([] :: [JsHandle BulkStreamTag])
            (envOffBk0, _, _, _, _, exportsOffRef) <- mkFullMockClientEnv
                (\ _ -> pure (Left "offline"))
                (pure (Right []))
                (pure FilePickCancelled)
            let envOffBk :: ClientEnv
                envOffBk = envOffBk0
                    { offlineStore = envOffBk0.offlineStore
                        { listCachedDocumentSummaries = \ _ -> pure (Right [CachedDocumentSummary ownerUid (toDocumentSummary docTrashed) sampleLaterUtcTime])
                        , getCachedDocument = \ _ _ -> pure (Right (Just (CachedDocument ownerUid docTrashed sampleLaterUtcTime)))
                        }
                    , fileTransfer = envOffBk0.fileTransfer
                        { abortBulkExport = \ h -> modifyIORef' abortedHandlesRef (<> [h])
                        }
                    }
                stOffBk :: ClientState
                stOffBk = withDev (\ dev -> dev { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { cache    = ws.cache
                                { cachedDocLru = lruCacheSingleton docTrashed.id (CachedDocument ownerUid docTrashed sampleLaterUtcTime)
                                }
                            , transfer = ws.transfer
                                { backupZip = ws.transfer.backupZip { backupIncludeTrashed = True, backupIncludeRevisions = True }
                                }
                            }
                        )
                        authBase
            (stOffBkDone, _) <- runActionQueue envOffBk [BackupZipAct RequestBulkExport] stOffBk
            wsOffBkDone <- expectWorkspace stOffBkDone
            wsOffBkDone.transfer.bulkExport.isBulkExporting `shouldBe` False
            offSpecs <- readIORef exportsOffRef
            case offSpecs of
                [offSpec] -> do
                    offSpec.content `shouldSatisfy` Txt.isInfixOf "\"include_trashed\":true"
                    offSpec.content `shouldSatisfy` Txt.isInfixOf "\"include_revisions\":false"
                    parsedOff <- expectRight (parseBackupBundleJson offSpec.content)
                    parsedOff.trashedCount `shouldBe` 1
                _ -> expectationFailure "expected offline backup JSON with trashed doc"

            -- Revision list API error aborts active bulkExportHandle
            let stExpMid :: ClientState
                stExpMid = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { bulkExport     = ws.transfer.bulkExport
                            { isBulkExporting  = True
                            , bulkExportSeq    = mkReqSeq 3
                            , bulkExportHandle = Just (mkJsHandle 42)
                            }
                            , activeBatchJob = Just $ JobBulkExportOnline BulkExportOnlineJob
                            { beoJobSeq     = mkReqSeq 3
                            , beoDoneCount  = 0
                            , beoTotalCount = 1
                            , beoStage      = BulkOnlineLoadingRevs (mkJsHandle 42) docConflict [] [] []
                            }
                            }
                        }
                    )
                    authBase
            (stAfterRevErr, _) <- runActionQueue envOffBk
                [BackupZipAct (BulkExportDocRevisionsLoaded authBase.device.authSessionSeq (mkReqSeq 3) (Left (ClientHttpError 500 "server error")))]
                stExpMid
            wsAfterRevErr <- expectWorkspace stAfterRevErr
            wsAfterRevErr.transfer.bulkExport.isBulkExporting `shouldBe` False
            stAfterRevErr.device.lastError `shouldSatisfy` isJust
            readIORef abortedHandlesRef `shouldReturn` [mkJsHandle 42]

        it "does not resurrect deleted recentDocIds on duplicate RecentDocIdsLoaded and unlocks persistence on bootstrap IDB error" $ do
            authBase <- mkAuthenticatedState
            docKeep <- mkSampleDocument "doc-recent-keep" "残存文書"
            docGone <- mkSampleDocument "doc-recent-gone" "削除済み文書"
            uid <- case currentUserId authBase of
                Just u  -> pure u
                Nothing -> fail "expected authenticated user"
            savedRecentRef <- newIORef ([] :: [[DocumentId]])
            (baseEnv, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unused"))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putRecentDocIds = \ _ ids -> modifyIORef' savedRecentRef (<> [ids])
                        }
                    }

            -- 1. Once localRecentLoaded is True, a late/duplicate RecentDocIdsLoaded must not resurrect deleted IDs
            let stLoaded :: ClientState
                stLoaded = withWs
                    (\ ws -> ws
                        { tools = ws.tools
                            { quickPalette = ws.tools.quickPalette
                            { recentDocIds      = [docKeep.id]
                            , localRecentLoaded = True
                            }
                            }
                        }
                    )
                    authBase
            (stAfterDup, _) <- runActionQueue env
                [PrefsSyncAct (RecentDocIdsLoaded authBase.device.authSessionSeq uid (Right [docGone.id, docKeep.id]))]
                stLoaded
            wsAfterDup <- expectWorkspace stAfterDup
            wsAfterDup.tools.quickPalette.recentDocIds `shouldBe` [docKeep.id]
            readIORef savedRecentRef `shouldReturn` []

            -- 2. Bootstrap IDB failure must finalize localRecentLoaded = True via RecentDocIdsLoaded (Left err)
            wsAuthBase <- expectWorkspace authBase
            let stBootFail :: ClientState
                stBootFail = withWs
                    (\ ws -> ws
                        { editor  = ws.editor { openingDocumentId = Just docKeep.id }
                        , tools   = ws.tools
                            { quickPalette = ws.tools.quickPalette
                            { recentDocIds      = [docKeep.id]
                            , localRecentLoaded = False
                            }
                            }
                        , account = ws.account
                            { workspaceLoad = ws.account.workspaceLoad
                            { pendingDocBootstrapId = Just docKeep.id
                            }
                            }
                        }
                    )
                    authBase
            (stAfterBootFail, _) <- runActionQueue env
                [LifecycleAct (DocumentLocalBootstrapLoaded authBase.device.authSessionSeq wsAuthBase.account.prefsSync.userPrefsMutationSeq docKeep.id (Left "idb error"))]
                stBootFail
            wsAfterBootFail <- expectWorkspace stAfterBootFail
            wsAfterBootFail.tools.quickPalette.localRecentLoaded `shouldBe` True
            readIORef savedRecentRef `shouldReturn` [[docKeep.id]]

        it "separates large document bodies from IDB metadata JSON and injects browser side effects through ClientEnv (RF-CLH-09)" $ do
            authBase <- mkAuthenticatedState
            uid <- case currentUserId authBase of
                Just u  -> pure u
                Nothing -> fail "expected authenticated user"
            let multilineBody :: Text
                multilineBody = "行1 \"quote\" \\ backslash\n行2 漢字と絵文字\n\n最終行"
            doc0 <- mkSampleDocument "doc-env-idb" "エンベロープ検証"
            let doc :: Document
                doc = Document doc0.summary (DocumentBody multilineBody)

                cached :: CachedDocument
                cached = CachedDocument uid doc sampleUtcTime

                cachedMetaJson :: Text
                cachedMetaJson = encodeCachedDocumentMetaJson cached
            cachedMetaJson `shouldNotSatisfy` Txt.isInfixOf "\"body\""
            decodeCachedDocumentEnvelope ("OK\n" <> cachedMetaJson <> "\n" <> multilineBody)
                `shouldBe` Right (Just cached)
            decodeCachedDocumentEnvelope "NONE" `shouldBe` Right Nothing
            decodeCachedDocumentEnvelope "ERR\nidb failed" `shouldBe` Left "idb failed"
            decodeCachedDocumentEnvelope ("{\"ok\":true,\"data\":" <> encodeCachedDocumentJson cached <> "}")
                `shouldBe` Right (Just cached)
            decodeCachedDocumentEnvelope "INVALID" `shouldSatisfy` either (const True) (const False)

            let pending :: PendingSyncSave
                pending = PendingSyncSave
                    { docId         = doc.id
                    , ownerId       = uid
                    , title         = doc.title
                    , body          = doc.body
                    , format        = doc.format
                    , folder        = doc.folder
                    , tags          = doc.tags
                    , isPinned      = Just True
                    , baseRevision  = doc.revision
                    , baseUpdatedAt = Just doc.updatedAt
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                pendingMetaJson :: Text
                pendingMetaJson = encodePendingSyncSaveMetaJson pending
            pendingMetaJson `shouldNotSatisfy` Txt.isInfixOf "\"body\""
            pendingMetaJson `shouldSatisfy` Txt.isInfixOf "\"isPinned\":true"

            let draftMetaJson :: Text
                draftMetaJson = encodeStoredDraftMetaJson (toStoredDraft uid doc (draftFromDocument doc) sampleUtcTime)
            draftMetaJson `shouldNotSatisfy` Txt.isInfixOf "\"body\""

            -- ClientEnv DI verification: readLocationOrigin, scrollElementIntoViewById, discardBootPrefetch
            scrolledRef <- newIORef ([] :: [Text])
            discardedRef <- newIORef (0 :: Int)
            (baseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, u) | "/share" `Txt.isSuffixOf` u ->
                    pure (Right (mkHttpResponse 200 "{\"shared\":false}"))
                (MethodPost, "/api/auth/logout") ->
                    pure (Right (mkHttpResponse 204 ""))
                _ -> pure (Left "unexpected")
            let diEnv :: ClientEnv
                diEnv = baseEnv
                    { readLocationOrigin        = pure "https://notes.example.test"
                    , scrollElementIntoViewById = \ elemId -> modifyIORef' scrolledRef (<> [elemId])
                    , discardBootPrefetch       = modifyIORef' discardedRef (+ 1)
                    }
                stWithDoc :: ClientState
                stWithDoc = withEditorDoc doc authBase

            -- 1. Share modal reads origin via ClientEnv.readLocationOrigin
            (stShare, _) <- runActionQueue diEnv [ShareAct ShareOpenModal] stWithDoc
            wsShare <- expectWorkspace stShare
            wsShare.transfer.shareModal.originUrl `shouldBe` "https://notes.example.test"

            -- 2. Merge conflict jump scrolls via ClientEnv.scrollElementIntoViewById
            let mergeOut :: MergeOutcome
                mergeOut = mergeThreeWay "base" "local-edit" "server-edit"
                mergeSt :: MergeSession
                mergeSt = MergeSession
                    { docId                 = doc.id
                    , baseRevision          = doc.revision
                    , baseTitle             = doc.title
                    , baseFormat            = doc.format
                    , serverDocument        = doc
                    , localSave             = pending
                    , baseBody              = DocumentBody "base"
                    , mergeOutcome          = mergeOut
                    , choices               = Map.empty
                    , metadataChoices       = Map.empty
                    , isSavingMerge         = False
                    , isSavingAsNew         = False
                    , expandedCleanRegions  = Set.empty
                    , lastJumpedConflictIdx = Nothing
                    , activeConflictIdx     = Nothing
                    , mergeViewTab          = MergeTabResolve
                    , compareBaseline       = MergeCompareOursVsTheirs
                    , previewBaseline       = MergePreviewVsServer
                    , previewDiffLineLimit  = defaultDiffLineLimit
                    }
                stMerge :: ClientState
                stMerge = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mergeSt)) } }) stWithDoc
            (_stAfterJump, _) <- runActionQueue diEnv
                [DraftCenterMergeAct JumpToNextUnresolvedConflict]
                stMerge
            readIORef scrolledRef `shouldReturn` ["tt-merge-conflict-0"]

            -- 3. Logout discards boot prefetch via ClientEnv.discardBootPrefetch
            (_stAfterLogout, _) <- runActionQueue diEnv [AuthAct RequestLogout] stWithDoc
            discardCount <- readIORef discardedRef
            discardCount `shouldSatisfy` (> 0)

            -- 4. Focused domain port extractors (RF-CLH-06) forward custom OfflineStore overrides accurately
            tabEventRef <- newIORef ([] :: [TabSyncEvent])
            guestSaveRef <- newIORef (0 :: Int)
            let customStore :: OfflineStore
                customStore = noopOfflineStore
                    { isBrowserOnline          = pure False
                    , readBrowserLocale        = pure "en-US"
                    , wasPageDiscarded         = pure True
                    , saveGuestDisplaySettings = \ _ -> modifyIORef' guestSaveRef (+ 1)
                    , acquireSyncLock          = \ _ -> pure False
                    , broadcastTabEvent        = \ ev -> modifyIORef' tabEventRef (<> [ev])
                    }
                browserPort :: OS.BrowserEnvPort
                browserPort = OS.offlineStoreBrowserEnv customStore
                prefsPort :: OS.DisplayPrefsPort
                prefsPort = OS.offlineStoreDisplayPrefs customStore
                tabPort :: OS.TabSyncPort
                tabPort = OS.offlineStoreTabSync customStore
            browserPort.isBrowserOnline `shouldReturn` False
            browserPort.readBrowserLocale `shouldReturn` "en-US"
            browserPort.wasPageDiscarded `shouldReturn` True
            prefsPort.saveGuestDisplaySettings defaultDisplaySettings
            readIORef guestSaveRef `shouldReturn` 1
            tabPort.acquireSyncLock uid `shouldReturn` False
            tabPort.broadcastTabEvent (TabDocPinned uid doc.id True)
            readIORef tabEventRef `shouldReturn` [TabDocPinned uid doc.id True]

        it "applies mobile cachedDocLru cap (2) while protecting active doc and clears inactive previewCache on ModeEdit (M84 Phase 2)" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "usr-m84-p2"
            d1 <- mkSampleDocument "doc-m84-1" "Doc 1"
            d2 <- mkSampleDocument "doc-m84-2" "Doc 2"
            d3 <- mkSampleDocument "doc-m84-3" "Doc 3"
            d4 <- mkSampleDocument "doc-m84-4" "Doc 4"
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            let mkCd :: Document -> CachedDocument
                mkCd d = CachedDocument uid d sampleUtcTime
                stDesktop :: ClientState
                stDesktop = withWs
                    (\ ws -> ws
                        { cache = ws.cache
                            { cachedDocLru = lruCacheFromList
                                [ (d1.id, mkCd d1)
                                , (d2.id, mkCd d2)
                                , (d3.id, mkCd d3)
                                , (d4.id, mkCd d4)
                                ]
                            }
                        }
                    )
                    (withEditorDoc d4 authBase)
            wsField (\ ws -> lruSize ws.cache.cachedDocLru) stDesktop `shouldBe` Just 4
            (stResized, _) <- runActionQueue env [LifecycleAct (ViewportNarrowChanged True)] stDesktop
            wsField (\ ws -> ws.cache.cachedDocLru.capacity) stResized `shouldBe` Just 2
            wsField (\ ws -> lruSize ws.cache.cachedDocLru) stResized `shouldBe` Just 2
            wsField (\ ws -> lruMember d4.id ws.cache.cachedDocLru) stResized `shouldBe` Just True

            -- Returning to desktop restores capacity = maxInMemoryCachedDocs (8)
            (stDesktopAgain, _) <- runActionQueue env
                [ LifecycleAct (ViewportNarrowChanged False)
                , LifecycleAct (ViewportCompactChanged False)
                , LifecycleAct (CoarsePointerChanged False)
                ]
                stResized
            wsField (\ ws -> ws.cache.cachedDocLru.capacity) stDesktopAgain `shouldBe` Just maxInMemoryCachedDocs

            -- ViewportCompactChanged and CoarsePointerChanged each trigger mobile cap (2)
            (stCompact, _) <- runActionQueue env [LifecycleAct (ViewportCompactChanged True)] stDesktop
            wsField (\ ws -> ws.cache.cachedDocLru.capacity) stCompact `shouldBe` Just maxMobileInMemoryCachedDocs
            (stCoarse, _) <- runActionQueue env [LifecycleAct (CoarsePointerChanged True)] stDesktop
            wsField (\ ws -> ws.cache.cachedDocLru.capacity) stCoarse `shouldBe` Just maxMobileInMemoryCachedDocs

            -- freshWorkspaceState respects mobile cachedDocLru cap immediately on boot
            let wsMobileBoot :: WorkspaceState
                wsMobileBoot = freshWorkspaceState
                    stResized.device.extensionCatalog
                    stResized.device.resetCounters
                    False
                    False
                    maxMobileInMemoryCachedDocs
            wsMobileBoot.cache.cachedDocLru.capacity `shouldBe` maxMobileInMemoryCachedDocs

            -- Preview cache populated in ModePreview is cleared when switching back to ModeEdit
            (stPrev, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode OS.ModePreview)] (withEditorDoc d4 authBase)
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stPrev `shouldBe` Just True
            (stEdit, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode OS.ModeEdit)] stPrev
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stEdit `shouldBe` Just False
            wsField (\ ws -> ws.editor.previewCache.cachedPreviewSource) stEdit `shouldBe` Just ("" :: Text)

            -- Non-Markdown doc in ModeEdit clears stale previewCache
            let stStalePlain :: ClientState
                stStalePlain = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { editorViewMode = OS.ModeEdit
                            , previewCache   = ws.editor.previewCache
                                { hasCachedPreview    = True
                                , cachedPreviewSource = "stale-plain"
                                }
                            }
                        }
                    )
                    (withEditorDocAndDraft d4 (withDraftFormat FormatPlainText (draftFromDocument d4)) authBase)
            (stPlainSynced, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode OS.ModeEdit)] stStalePlain
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stPlainSynced `shouldBe` Just False
            wsField (\ ws -> ws.editor.previewCache.cachedPreviewSource) stPlainSynced `shouldBe` Just ("" :: Text)

            -- Closing inspector clears stale outline even when preview is rebuilt (otherwise branch)
            let mdDoc :: Document
                mdDoc = withDocBody (DocumentBody "# Heading\nBody") d4
                stStaleOutline :: ClientState
                stStaleOutline = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { editorViewMode = OS.ModeEdit
                            , outline        = ws.editor.outline
                                { hasCachedOutline    = True
                                , cachedOutlineSource = "# Stale"
                                }
                            }
                        , ui     = ws.ui { inspectorTab = Nothing }
                        }
                    )
                    (withEditorDoc mdDoc authBase)
            (stOutlineCleared, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode OS.ModePreview)] stStaleOutline
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stOutlineCleared `shouldBe` Just True
            wsField (\ ws -> ws.editor.outline.hasCachedOutline) stOutlineCleared `shouldBe` Just False
            wsField (\ ws -> ws.editor.outline.cachedOutlineSource) stOutlineCleared `shouldBe` Just ("" :: Text)

        it "clamps lruResize capacity <= 0 to 1 and keeps all protected entries even when exceeding newCap" $ do
            d1 <- mkSampleDocument "doc-lru-1" "One"
            d2 <- mkSampleDocument "doc-lru-2" "Two"
            d3 <- mkSampleDocument "doc-lru-3" "Three"
            uid <- mkSampleUserId "usr-lru-resize"
            let mkCd :: Document -> CachedDocument
                mkCd d = CachedDocument uid d sampleUtcTime
                baseCache :: LruCache DocumentId CachedDocument
                baseCache = lruCacheFromList [(d1.id, mkCd d1), (d2.id, mkCd d2), (d3.id, mkCd d3)]
                -- Clamp 0 to 1 with no protected keys
                clamped :: LruCache DocumentId CachedDocument
                clamped = lruResize (const False) 0 baseCache
                -- Protected set {d1, d2, d3} larger than cap 1 preserves all 3
                overProtected :: LruCache DocumentId CachedDocument
                overProtected = lruResize (\ k -> k `elem` [d1.id, d2.id, d3.id]) 1 baseCache
            clamped.capacity `shouldBe` 1
            lruSize clamped `shouldBe` 1
            overProtected.capacity `shouldBe` 1
            lruSize overProtected `shouldBe` 3
            lruMember d1.id overProtected `shouldBe` True
            lruMember d2.id overProtected `shouldBe` True
            lruMember d3.id overProtected `shouldBe` True

        it "releases derived caches on TabBecameHidden and PageBecameFrozen while preserving active doc, pendingSaves, activeSave, capacity, goals, restore plan, and draft (M84 Phase 3)" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "usr-m84-p3"
            dActive <- mkSampleDocument "doc-m84-p3-act" "Active"
            dPending <- mkSampleDocument "doc-m84-p3-pend" "Pending"
            dSaveOp <- mkSampleDocument "doc-m84-p3-save" "Saving"
            dCold <- mkSampleDocument "doc-m84-p3-cold" "Cold"
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "unexpected"))
            let mkCd :: Document -> CachedDocument
                mkCd d = CachedDocument uid d sampleUtcTime
                activeDraftDirty :: EditorDraft
                activeDraftDirty = withDraftBody (DocumentBody "# Heading\nDraftBody") (draftFromDocument dActive)
                pendingItem :: PendingSyncSave
                pendingItem = PendingSyncSave
                    { docId         = dPending.id
                    , ownerId       = uid
                    , title         = dPending.title
                    , body          = dPending.body
                    , format        = dPending.format
                    , folder        = dPending.folder
                    , tags          = dPending.tags
                    , isPinned      = Nothing
                    , baseRevision  = dPending.revision
                    , baseUpdatedAt = Nothing
                    , baseMetadata  = Nothing
                    , isLocalCreate = False
                    , queuedAt      = sampleUtcTime
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
                mkPlanCache :: BackupZipModalState -> Bool -> BackupPlanCache
                mkPlanCache bz frozen = BackupPlanCache
                    { bpcPolicy            = bz.conflictPolicy
                    , bpcSourceKey         = BackupSourceBundle Nothing 0 0 0 0 0 []
                    , bpcFileName          = Nothing
                    , bpcExistingFromModal = False
                    , bpcExistingSig       = []
                    , bpcFrozenForRestore  = frozen
                    , bpcStats             = (0, 0, 0, 0, [])
                    }
                stLoaded :: ClientState
                stLoaded = withWs
                    (\ ws -> ws
                        { list    = ws.list { documentSummaries = [toDocumentSummary dActive] }
                        , editor  = ws.editor
                            { editorViewMode = OS.ModePreview
                            , activeSave     = Just (mkActiveSaveOp dSaveOp (draftFromDocument dSaveOp))
                            , previewCache   = ws.editor.previewCache
                                { hasCachedPreview    = True
                                , cachedPreviewSource = "# Cached"
                                }
                            , outline        = ws.editor.outline
                                { hasCachedOutline    = True
                                , cachedOutlineSource = "# Cached"
                                }
                            , writingStats   = ws.editor.writingStats
                                { writingGoals             = Map.singleton dActive.id 500
                                , goalInput                = "500"
                                , cachedWritingStatsSource = "# Cached"
                                }
                            }
                        , cache   = ws.cache
                            { cachedDocLru = lruCacheFromList
                                [ (dCold.id, mkCd dCold)
                                , (dPending.id, mkCd dPending)
                                , (dSaveOp.id, mkCd dSaveOp)
                                , (dActive.id, mkCd dActive)
                                ]
                            }
                        , sync    = ws.sync
                            { pendingSaves = Map.singleton dPending.id pendingItem
                            }
                        , ui      = ws.ui
                            { activeModal  = Just ModalBackupZip
                            , inspectorTab = Just InspectorOutline
                            }
                        , account = ws.account
                            { viewCache = ws.account.viewCache
                                { vcDraftBodySeq  = 7
                                , vcBackupPlan    = Just (mkPlanCache ws.transfer.backupZip False)
                                , vcDocTimestamps = DocTimestampsCache
                                    { dtcTzOffset      = 540
                                    , dtcDeletedPrefix = "DEL:"
                                    , dtcEntries       = Map.singleton dActive.id (sampleUtcTime, Nothing, "2026-01-01 00:00")
                                    }
                                }
                            }
                        }
                    )
                    (withEditorDocAndDraft dActive activeDraftDirty authBase)
            origCap <- case wsField (\ ws -> ws.cache.cachedDocLru.capacity) stLoaded of
                Just c  -> pure c
                Nothing -> fail "expected workspace"
            origPrevSeq <- case wsField (\ ws -> ws.editor.previewCache.previewDebounceSeq) stLoaded of
                Just s  -> pure s
                Nothing -> fail "expected previewDebounceSeq"
            origStatsSeq <- case wsField (\ ws -> ws.editor.writingStats.writingStatsDebounceSeq) stLoaded of
                Just s  -> pure s
                Nothing -> fail "expected writingStatsDebounceSeq"

            -- TabBecameHidden releases derived caches (including viewCache, NOT rebuilt by postHookViewCacheSync)
            (stHidden, _) <- runActionQueue env [LifecycleAct TabBecameHidden] stLoaded
            wsField (\ ws -> ws.cache.cachedDocLru.capacity) stHidden `shouldBe` Just origCap
            wsField (\ ws -> lruMember dCold.id ws.cache.cachedDocLru) stHidden `shouldBe` Just False
            wsField (\ ws -> lruMember dActive.id ws.cache.cachedDocLru) stHidden `shouldBe` Just True
            wsField (\ ws -> lruMember dPending.id ws.cache.cachedDocLru) stHidden `shouldBe` Just True
            wsField (\ ws -> lruMember dSaveOp.id ws.cache.cachedDocLru) stHidden `shouldBe` Just True
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stHidden `shouldBe` Just False
            wsField (\ ws -> ws.editor.previewCache.cachedPreviewSource) stHidden `shouldBe` Just ("" :: Text)
            wsField (\ ws -> ws.editor.previewCache.previewDebounceSeq) stHidden `shouldBe` Just origPrevSeq
            wsField (\ ws -> ws.editor.outline.hasCachedOutline) stHidden `shouldBe` Just False
            wsField (\ ws -> ws.editor.writingStats.cachedWritingStatsSource) stHidden `shouldBe` Just ("" :: Text)
            wsField (\ ws -> ws.editor.writingStats.writingStatsDebounceSeq) stHidden `shouldBe` Just origStatsSeq
            wsField (\ ws -> ws.editor.writingStats.writingGoals) stHidden `shouldBe` Just (Map.singleton dActive.id 500)
            wsField (\ ws -> ws.editor.writingStats.goalInput) stHidden `shouldBe` Just ("500" :: Text)
            wsField (\ ws -> ws.ui.activeModal) stHidden `shouldBe` Just (Just ModalBackupZip)
            wsField (\ ws -> ws.account.viewCache.vcDraftBodySeq) stHidden `shouldBe` Just 7
            wsField (\ ws -> ws.account.viewCache.vcBackupPlan) stHidden `shouldBe` Just Nothing
            wsField (\ ws -> Map.null ws.account.viewCache.vcDocTimestamps.dtcEntries) stHidden `shouldBe` Just True
            wsField (\ ws -> ws.account.viewCache.vcDocTimestamps.dtcTzOffset) stHidden `shouldBe` Just 540
            wsField (\ ws -> ws.account.viewCache.vcDocTimestamps.dtcDeletedPrefix) stHidden `shouldBe` Just ("DEL:" :: Text)
            (activeDraftOrEmpty stHidden).body `shouldBe` DocumentBody "# Heading\nDraftBody"
            selectedDocId stHidden `shouldBe` Just dActive.id

            -- Active ZIP restore preserves frozen vcBackupPlan across hidden/freeze
            let stRestoring :: ClientState
                stRestoring = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer { backupZip = ws.transfer.backupZip { isRestoring = True } }
                        , account  = ws.account
                            { viewCache = ws.account.viewCache
                                { vcBackupPlan = Just (mkPlanCache ws.transfer.backupZip True)
                                }
                            }
                        }
                    )
                    stLoaded
            (stRestoringFrozen, _) <- runActionQueue env [LifecycleAct PageBecameFrozen] stRestoring
            wsField (\ ws -> isJust ws.account.viewCache.vcBackupPlan) stRestoringFrozen `shouldBe` Just True

            -- PageBecameFrozen performs the same immediate derived-cache release when idle
            (stFrozen, _) <- runActionQueue env [LifecycleAct PageBecameFrozen] stLoaded
            wsField (\ ws -> lruMember dCold.id ws.cache.cachedDocLru) stFrozen `shouldBe` Just False
            wsField (\ ws -> lruMember dActive.id ws.cache.cachedDocLru) stFrozen `shouldBe` Just True
            wsField (\ ws -> lruMember dPending.id ws.cache.cachedDocLru) stFrozen `shouldBe` Just True
            wsField (\ ws -> lruMember dSaveOp.id ws.cache.cachedDocLru) stFrozen `shouldBe` Just True
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stFrozen `shouldBe` Just False
            wsField (\ ws -> ws.editor.writingStats.cachedWritingStatsSource) stFrozen `shouldBe` Just ("" :: Text)
            wsField (\ ws -> ws.account.viewCache.vcBackupPlan) stFrozen `shouldBe` Just Nothing
            wsField (\ ws -> Map.null ws.account.viewCache.vcDocTimestamps.dtcEntries) stFrozen `shouldBe` Just True

            -- TabBecameVisible rebuilds previewCache & outline when visible WITHOUT bumping vcDraftBodySeq
            (stVisible, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stFrozen
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stVisible `shouldBe` Just True
            wsField (\ ws -> ws.editor.outline.hasCachedOutline) stVisible `shouldBe` Just True
            wsField (\ ws -> ws.account.viewCache.vcDraftBodySeq) stVisible `shouldBe` Just 7

            -- TabBecameVisible in ModeEdit with inspector closed does NOT parse preview
            let stFrozenEdit :: ClientState
                stFrozenEdit = withWs
                    (\ ws -> ws
                        { editor = ws.editor { editorViewMode = OS.ModeEdit }
                        , ui     = ws.ui { inspectorTab = Nothing }
                        }
                    )
                    stFrozen
            (stVisibleEdit, _) <- runActionQueue env [LifecycleAct TabBecameVisible] stFrozenEdit
            wsField (\ ws -> ws.editor.previewCache.hasCachedPreview) stVisibleEdit `shouldBe` Just False
            wsField (\ ws -> ws.editor.outline.hasCachedOutline) stVisibleEdit `shouldBe` Just False

