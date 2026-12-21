{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | 文書 CRUD・フィルタ・フォルダ階層ツリー・横断検索・一括操作・テンプレートテスト。
module DocumentsOrganizeSpec
    ( spec
    ) where

import           Control.Monad                        (forM_)
import qualified Data.Aeson                           as Aeson
import           Data.ByteString                      (ByteString)
import qualified Data.ByteString.Lazy                 as LazyBS
import           Data.IORef                           (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import qualified Data.Map.Strict                      as Map
import           Data.Maybe                           (fromMaybe, isJust, isNothing)
import qualified Data.Set                             as Set
import           Data.Text                            (Text)
import qualified Data.Text                            as Txt
import qualified Data.Text.Encoding                   as TxtEnc
import           Miso.Html.Render                     (toHtmlWith)
import           TamaTsuzura.Client.Api
    ( ApiClient(..)
    , ApiClientError(..)
    , HttpMethod(..)
    , HttpRequest(..)
    , HttpResponse(..)
    , buildDocumentListQueryString
    , buildBatchMutateDocumentsRequest
    , buildDeleteFolderRequest
    , buildDeleteTagRequest
    , buildDeleteTemplateRequest
    , buildCreateTemplateRequest
    , buildListTemplatesRequest
    , buildUpdateTemplateRequest
    , buildListFoldersRequestWithStatus
    , buildRenameFolderRequest
    , buildRenameTagRequest
    , buildSetDocumentPinnedRequest
    , csrfHeaderName
    , defaultApiBaseUrl
    , mkApiBaseUrl
    , mkHttpResponse
    , setDocumentPinned
    )
import           TamaTsuzura.Client.App
    ( BulkOrganizeAction(..)
    , BulkOrganizeState(..)
    , BulkPanelMode(..)
    , ClientAction(..)
    , ClientEnv(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , FilterState(..)
    , FolderSuggestionItem(..)
    , InspectorTab(..)
    , MergeCompareBaseline(..)
    , MergePreviewBaseline(..)
    , MergeSession(..)
    , MergeViewTab(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , MobilePane(..)
    , PendingNavigation(..)
    , SearchPanelState(..)
    , PendingSearchJump(..)
    , StatusNotice(..)
    , TagSuggestionItem(..)
    , TemplateAction(..)
    , TemplateModalState(..)
    , doesFilterMatchSavedSearch
    , applyAuthSessionChecked
    , applyDocumentCreated
    , applyDocumentLoaded
    , applyDocumentPermanentlyDeleted
    , applyDocumentPinned
    , applyDocumentRestored
    , applyDocumentSaved
    , applyDocumentSoftDeleted
    , applyDocumentsResult
    , applyEditorEvent
    , applyExtensionCommand
    , applyFolderSuggestion
    , applyFoldersResult
    , applyHealthResult
    , applyTagSuggestion
    , applyTagsResult
    , buildEditorSyncPayload
    , buildFolderSuggestionItems
    , buildPaletteCommands
    , buildQuickDocCandidates
    , buildQuickHeadingCandidates
    , buildTagSuggestionItems
    , buildListQueryFromFilter
    , currentAuthSession
    , currentUserProfile
    , ListSearchDebounceTag
    , ReqSeq(..)
    , mkReqSeq
    , nextReqSeq
    , currentUserId
    , defaultFilterState
    , dismissError
    , dismissNotice
    , statusNoticeMessage
    , draftFromDocument
    , emptyAuthFormState
    , emptyEditorDraft
    , emptySearchPanelState
    , filterStateToTagFilter
    , formatTagsInput
    , hasActiveFilters
    , initialClientState
    , initialMergeMetadataChoices
    , isCurrentDocumentDirty
    , isDraftDirty
    , isListFiltersExpanded
    , activeDetailFilterCount
    , shouldGuardUnload
    , defaultDiffLineLimit
    , defaultPreviewRenderLimit
    , mergeDraftAfterSave
    , parseFolderInput
    , parseTagsInput
    , resetWorkspaceForOfflineCached
    , resetWorkspaceForUnauthenticated
    , resolveMergeMetadata
    , selectedFolderPath
    , validateEditorDraft
    , PreviewCacheState(..)
    , BulkTrashState(..)
    , PrefsSyncState(..)
    , SavedSearchState(..)
    , QuickPaletteState(..)
    , setRecentDocIds
    , ExtensionRuntimeState(..)
    , DraftCenterMergeAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.DraftStorage      (StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorEvent(..)
    , EditorSearchParams(..)
    , EditorSearchStatus(..)
    , EditorStats(..)
    , EditorSyncPayload(..)
    , computeTextStats
    , emptyEditorStats
    )
import           TamaTsuzura.Client.ExtensionRegistry (bundledExtensions)
import           TamaTsuzura.Client.FileTransfer      (FilePickResult(..))
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , FolderTreeNode(..)
    , FolderTreeRow(..)
    , buildDuplicateDocumentRequest
    , buildDuplicateTitle
    , buildFolderTree
    , buildFolderTreeWithSelected
    , collectFolderListFromSummaries
    , flattenVisibleFolderTree
    , folderSelectionToFilter
    , selectedFolderPathFromSelection
    , toggleCollapsedFolder
    )
import           TamaTsuzura.Client.I18n
    ( OrganizeUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , formatValidationError
    , jaMessages
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , CachedDocument(..)
    , CachedDocumentSummary(..)
    , DeviceLayoutPrefs(..)
    , defaultDeviceLayoutPrefs
    , LayoutDensity(..)
    , NetworkStatus(..)
    , OfflineBodySearchResult(..)
    , OfflineStore(..)
    , PendingSyncSave(..)
    , TabDeleteKind(..)
    , TabSyncEvent(..)
    , UserExtensionPrefs(..)
    , buildSyncCreateRequest
    , buildSyncUpdateRequest
    , collectCachedTagCountsByStatus
    , decodeCachedTemplatesJson
    , decodeOfflineBodySearchJson
    , decodePendingSyncSaveListJson
    , decodeTabSyncEventJson
    , decodeUserExtensionPrefsJson
    , decodeUserLocalStateJson
    , defaultDisplaySettings
    , defaultUserExtensionPrefs
    , encodeCachedTemplatesJson
    , encodePendingSyncSaveJson
    , encodeTabSyncEventJson
    , encodeUserExtensionPrefsJson
    , encodeUserLocalStateJson
    , enqueuePendingSave
    , filterCachedDocumentsByFilter
    , filterCachedSummariesByFilter
    , isLocalDocumentId
    , mergeBaseMetadata
    , mkLocalDocumentId
    , noopOfflineStore
    , sanitizeRecentDocIds
    , serverPayloadToUserExtensionPrefs
    , sortDocumentSummaries
    , toCachedDocumentSummary
    , userExtensionPrefsToServerPayload
    )
import qualified TamaTsuzura.Client.OfflineSync       as OfflineSync
import qualified TamaTsuzura.Common.Preferences       as Prefs
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock(..)
    , MarkdownPreviewOptions(..)
    , OutlineHeading(..)
    , PreviewSearchResult(..)
    , PreviewSearchSpec(..)
    , defaultMarkdownPreviewOptions
    , evaluatePreviewSearch
    , firstPreviewMatchForLine
    , parseMarkdownLocated
    , renderLocatedMarkdownBlocksWithFullOptions
    )
import           TamaTsuzura.Client.QuickPalette
    ( AppCommandId(..)
    , EffectivePaletteInput(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , highlightPaletteText
    , maxRecentDocuments
    , parseGoToLineNumber
    , rankQuickDocCandidates
    , rankQuickDocCandidatesWithServerMatches
    , rankQuickHeadingCandidates
    , resolveEffectivePaletteInput
    )
import           TamaTsuzura.Client.View              (viewClient)
import           TamaTsuzura.Common.Api
    ( ApiErrorCode(..)
    , mkApiError
    , CreateDocumentRequest(..)
    , DeleteFolderRequest(DeleteFolderRequest)
    , DocumentBatchAction(..)
    , DocumentBatchRequest(..)
    , DocumentBatchResponse(..)
    , DocumentListQuery(..)
    , DocumentListResponse(..)
    , DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderCountEntry(..)
    , FolderDeleteMode(..)
    , FolderFilter(..)
    , FolderListResponse(..)
    , FolderMutationResponse(..)
    , RenameFolderRequest(..)
    , RenameTagRequest(..)
    , TagCountEntry(..)
    , TagFilter(..)
    , TagFilterMode(..)
    , TagListResponse(..)
    , TagMutationResponse(..)
    , UpdateDocumentRequest(..)
    , defaultDocumentListQuery
    , emptyFolderListResponse
    , emptyTagListResponse
    , healthOk
    , mkDocumentListResponse
    , mkListCursor
    , mkSimpleFolderListResponse
    , mkSimpleTagListResponse
    )
import           TamaTsuzura.Common.Auth              (UserId)
import           TamaTsuzura.Common.Diff              (UnifiedDiff(..))
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentBody(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentLifecycle(..)
    , DocumentSummary(..)
    , FolderPath
    , Tag
    , TagSet
    , emptyDocumentTitle
    , emptyTagSet
    , initialRevisionNumber
    , mkDocumentId
    , mkDocumentTitle
    , mkFolderPath
    , mkTag
    , mkTagSet
    , mkTagSetFromTexts
    , nextRevisionNumber
    , toDocumentSummary
    , withDocumentSummary
    )
import           TamaTsuzura.Common.Merge             (ConflictChoice(..), MergeOutcome(..), MergeRegion(..))
import           TamaTsuzura.Common.Quantity
    ( clampNonNegativeInt
    , mkPositiveInt
    , nonNegativeIntValue
    , onePositiveInt
    , positiveIntValue
    , zeroNonNegativeInt
    )
import           TamaTsuzura.Common.Revision
    ( RevisionDetail(..)
    , RevisionSummary(..)
    , mkContentHash
    , mkRevisionId
    )
import           TamaTsuzura.Common.Search            (SearchMatchInfo(..))
import           TamaTsuzura.Common.Template
    ( DocumentTemplate(..)
    , TemplateListResponse(..)
    , UpsertTemplateRequest(..)
    , mkTemplateBody
    , mkTemplateId
    , mkTemplateName
    , mkTemplateTitlePattern
    )
import           TamaTsuzura.Common.Text              (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , QueryValidationError(..)
    , ValidationError(..)
    , maxBatchDocumentIds
    , maxDocumentBodyBytes
    , maxDocumentTitleLength
    , maxTagsPerDocument
    )
import           TamaTsuzura.ExtensionApi             (CommandId(..), ExtensionError(..), ExtensionId(..), validateExtensionRegistry)
import           Test.Hspec
    ( Spec
    , describe
    , expectationFailure
    , it
    , shouldBe
    , shouldContain
    , shouldNotSatisfy
    , shouldReturn
    , shouldSatisfy
    )
import           Test.QuickCheck                      (elements, forAll, listOf, property)
import           TestHelpers
    ( recordingTransport
    , mkOfflineTestFilter
    , setDisplayDevice
    , setWorkspaceTemplates
    , ActiveEditor(..)
    , ConfirmDialog(..)
    , ActiveModal(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , canEditorRedo
    , canEditorUndo
    , conflictMergeMaybe
    , isActiveBodyDirty
    , isCommandPaletteOpen
    , isTemplateModalOpen
    , mapActiveEditor
    , selectedDocId
    , selectedDocumentMaybe
    , setActiveDraft
    , settingsModalTabMaybe
    , withEditorDoc
    , withEditorDocAndDraft
    , encodeStrict
    , filterSelectedTags
    , filterTagFilterMode
    , filterUntaggedOnly
    , isConfirmBulkPermanentDeleteOpen
    , isStatsPopoverOpen
    , lruCacheEmpty
    , lruCacheFromList
    , lruCacheSingleton
    , lruMember
    , mkActiveSaveOp
    , mkTagFilterFromList
    , mkTagsFilter
    , openDocRowMenuMaybe
    , pendingNavigationMaybe
    , sampleUtcTime
    , sampleLaterUtcTime
    , mkSampleDocument
    , expectRight
    , isLeftEither
    , withDocBody
    , withDocDeletedAt
    , expectPureTagSet
    , withDraftTitle
    , withDraftBody
    , withDraftFormat
    , withDraftFolder
    , withDraftTags
    , withFilterStatus
    , mkMockClientEnv
    , mkFullMockClientEnv
    , runUpdateStep
    , runActionQueue
    , mkSampleUserId
    , mkSampleCsrfToken
    , DeviceState(..)
    , WsAccountState(..)
    , WsCacheState(..)
    , WsDraftState(..)
    , WsEditorState(..)
    , WsListState(..)
    , WsOrganizeState(..)
    , WsSyncState(..)
    , WsToolsState(..)
    , WsTransferState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , expectWorkspace
    , isBootingSession
    , isUnauthenticatedSession
    , withDev
    , withWs
    , workspaceMaybe
    , wsField
    , mkAuthenticatedState
    )

-- | 文書 CRUD・フィルタ・フォルダ階層ツリー・横断検索・一括操作・テンプレートテスト。
spec :: Spec
spec = do
    describe "TamaTsuzura.Client.App state transitions and bundled extensions" $ do
        it "initializes empty document state with injected bundled extension metadata" $ do
            let state :: ClientState
                state = initialClientState bundledExtensions
            state.device.connectionStatus `shouldBe` ConnChecking
            isBootingSession state `shouldBe` True
            activeDraftOrEmpty state `shouldBe` emptyEditorDraft
            length state.device.extensionCatalog `shouldBe` 8
            authSt <- mkAuthenticatedState
            wsAuth <- expectWorkspace authSt
            wsAuth.editor.mobilePane `shouldBe` PaneList
            wsAuth.editor.editorViewMode `shouldBe` ModeEdit
            Set.size wsAuth.tools.extRuntime.enabledExtensions `shouldBe` 3
            fmap length (validateExtensionRegistry bundledExtensions) `shouldBe` Right 8

        it "applies a bundled extension command, bumps sync version, and rejects unknown ids" $ do
            doc <- mkSampleDocument "doc-ext" "拡張テスト"
            authBase <- mkAuthenticatedState
            let base :: ClientState
                base = withEditorDocAndDraft doc (withDraftBody (DocumentBody "line1   \nline2\t\n") emptyEditorDraft) authBase
            case applyExtensionCommand bundledExtensions (ExtensionId "trim-trailing-spaces") (CommandId "trim") base of
                Right (updated, _, _) -> do
                    (activeDraftOrEmpty updated).body `shouldBe` DocumentBody "line1\nline2\n"
                    updated.device.editorSyncVersion `shouldBe` base.device.editorSyncVersion + 1
                Left err -> expectationFailure ("Expected Right, got: " <> show err)
            applyExtensionCommand bundledExtensions (ExtensionId "non-existent") (CommandId "trim") base
                `shouldBe` Left (ExtensionCommandNotFound (ExtensionId "non-existent") (CommandId "trim"))

        it "parses folder/tags inputs and validates EditorDraft into UpdateDocumentRequest" $ do
            parseFolderInput "   " `shouldBe` Right Nothing
            expectedFolder <- expectRight (mkFolderPath "work/notes")
            parseFolderInput " /work/notes/ " `shouldBe` Right (Just expectedFolder)
            parseFolderInput "a/../b" `shouldSatisfy` isLeftEither

            parsedTags <- expectRight (parseTagsInput "メモ, アイデア、作業，メモ ")
            formatTagsInput parsedTags `shouldBe` "アイデア, メモ, 作業"

            let validDraft :: EditorDraft
                validDraft = EditorDraft
                    { titleInput  = "  設計書  "
                    , body        = DocumentBody "# タイトル\n本文"
                    , format      = FormatMarkdown
                    , folderInput = "work/notes"
                    , tagsInput   = "設計, メモ"
                    }
            req <- expectRight (validateEditorDraft validDraft)
            toText req.title `shouldBe` "設計書"
            req.folder `shouldBe` Just expectedFolder
            formatTagsInput req.tags `shouldBe` "メモ, 設計"

            let invalidTitleDraft :: EditorDraft
                invalidTitleDraft = withDraftTitle "bad\ntitle" validDraft
            validateEditorDraft invalidTitleDraft `shouldBe` Left (DocumentValError TitleContainsControlChar)

            let oversizedDraft :: EditorDraft
                oversizedDraft = withDraftBody (DocumentBody (Txt.replicate (maxDocumentBodyBytes + 1) "a")) validDraft
            validateEditorDraft oversizedDraft
                `shouldBe` Left (DocumentValError (BodyTooLarge (maxDocumentBodyBytes + 1) maxDocumentBodyBytes))

        it "detects unsaved dirty state accurately for active and trashed documents" $ do
            doc <- mkSampleDocument "doc-dirty" "元のタイトル"
            let cleanDraft :: EditorDraft
                cleanDraft = draftFromDocument doc
            isDraftDirty doc cleanDraft `shouldBe` False
            isDraftDirty doc (withDraftTitle "  元のタイトル  " cleanDraft) `shouldBe` False
            isDraftDirty doc (withDraftBody (DocumentBody "変更後") cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFormat FormatPlainText cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFolder "work/sub" cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftFolder "../invalid" cleanDraft) `shouldBe` True
            isDraftDirty doc (withDraftTags "新規タグ" cleanDraft) `shouldBe` True
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) doc
            isDraftDirty trashedDoc (withDraftBody (DocumentBody "ignored") cleanDraft) `shouldBe` False

        it "builds DocumentListQuery from FilterState and checks active filter presence" $ do
            hasActiveFilters defaultFilterState `shouldBe` False
            tagA <- expectRight (mkTag "メモ")
            folderA <- expectRight (mkFolderPath "work/docs")
            let flt :: FilterState
                flt = FilterState
                    { status            = StatusTrashed
                    , searchInput       = "  検索語  "
                    , tagSelection      = mkTagsFilter [tagA]
                    , selectedFormat    = Nothing
                    , onlyPinned        = False
                    , folderSelection   = FolderSelectPath folderA
                    , includeSubfolders = True
                    , sortOrder         = SortUpdatedDesc
                    }
            hasActiveFilters flt `shouldBe` True
            q <- expectRight (buildListQueryFromFilter flt)
            q.status `shouldBe` StatusTrashed
            q.tagFilter `shouldBe` TagFilterTags (expectPureTagSet tagA) TagModeAnd
            q.folderFilter `shouldBe` FolderFilterPath folderA True
            fmap toText q.search `shouldBe` Just "検索語"
            buildListQueryFromFilter (flt { searchInput = "bad\nquery" })
                `shouldBe` Left (QueryValError SearchQueryContainsControlChar)

        it "transitions document loading with stale-response guard, save, soft-delete, restore, and permanent delete" $ do
            docA <- mkSampleDocument "doc-a" "文書A"
            docB <- mkSampleDocument "doc-b" "文書B"
            authBase <- mkAuthenticatedState
            let s0 :: ClientState
                s0 = withWs (\ ws -> ws { editor = ws.editor { openingDocumentId = Just docB.id } }) authBase
                -- Stale response for docA must be ignored while waiting for docB
                afterStale :: ClientState
                afterStale = applyDocumentLoaded jaMessages docA.id (Right docA) s0

                afterLoadB :: ClientState
                afterLoadB = applyDocumentLoaded jaMessages docB.id (Right docB) afterStale

                edited :: ClientState
                edited =
                    let modified :: ClientState
                        modified = applyEditorEvent (EvtBodyChanged "更新本文" emptyEditorStats Nothing Nothing) afterLoadB
                    in  withWs
                            (\ ws -> ws { editor = ws.editor { activeSave = Just (mkActiveSaveOp docB (activeDraftOrEmpty modified)) } })
                            modified

                savedDocB :: Document
                savedDocB = withDocBody (DocumentBody "更新本文") docB

                afterSave :: ClientState
                afterSave = applyDocumentSaved jaMessages docB.id (Right savedDocB) edited

                trashedDocB :: Document
                trashedDocB = withDocDeletedAt (Just sampleUtcTime) savedDocB

                afterTrash :: ClientState
                afterTrash = applyDocumentSoftDeleted jaMessages docB.id (Right trashedDocB) afterSave

                inTrashView :: ClientState
                inTrashView = withEditorDoc trashedDocB
                    $ withWs
                        (\ ws -> ws
                            { list = ws.list
                                { filterState       = withFilterStatus StatusTrashed defaultFilterState
                                , documentSummaries = [toDocumentSummary trashedDocB]
                                , totalDocuments    = 1
                                }
                            })
                        afterTrash

                afterRestore :: ClientState
                afterRestore = applyDocumentRestored jaMessages docB.id (Right savedDocB) inTrashView

                afterPermDel :: ClientState
                afterPermDel = applyDocumentPermanentlyDeleted jaMessages docB.id (Right ()) inTrashView
            selectedDocumentMaybe afterStale `shouldBe` Nothing
            selectedDocumentMaybe afterLoadB `shouldBe` Just docB
            wsField (.editor.mobilePane) afterLoadB `shouldBe` Just PaneEditor
            isCurrentDocumentDirty edited `shouldBe` True
            isCurrentDocumentDirty afterSave `shouldBe` False
            statusNoticeMessage afterSave `shouldBe` Just jaMessages.noticeSaved
            dismissNotice afterSave `shouldSatisfy` (isNothing . (.device.statusNotice))
            selectedDocumentMaybe afterTrash `shouldBe` Nothing
            wsField (.editor.mobilePane) afterTrash `shouldBe` Just PaneList
            statusNoticeMessage afterTrash `shouldBe` Just jaMessages.noticeMovedToTrash
            wsField (.list.documentSummaries) afterRestore `shouldBe` Just []
            selectedDocumentMaybe afterRestore `shouldBe` Just savedDocB
            statusNoticeMessage afterRestore `shouldBe` Just jaMessages.noticeRestored
            wsField (.list.documentSummaries) afterPermDel `shouldBe` Just []
            selectedDocumentMaybe afterPermDel `shouldBe` Nothing
            statusNoticeMessage afterPermDel `shouldBe` Just jaMessages.noticePermanentlyDeleted

        it "preserves concurrent edits typed during in-flight save and prevents stale/trash list corruption" $ do
            doc <- mkSampleDocument "doc-race" "初期"
            authBase <- mkAuthenticatedState
            let sentDraft :: EditorDraft
                sentDraft = withDraftTitle "  送信タイトル  " (draftFromDocument doc)

                typedDuringSave :: EditorDraft
                typedDuringSave = withDraftBody (DocumentBody "保存中に追記した本文") sentDraft

                inFlightState :: ClientState
                inFlightState = withEditorDocAndDraft doc typedDuringSave
                    $ withWs
                        (\ ws -> ws
                            { list   = ws.list
                                { documentSummaries = [toDocumentSummary doc]
                                , totalDocuments    = 1
                                }
                            , editor = ws.editor { activeSave = Just (mkActiveSaveOp doc sentDraft) }
                            })
                        authBase

            savedTitle <- expectRight (mkDocumentTitle "送信タイトル")
            let serverDoc :: Document
                serverDoc = withDocumentSummary
                    (\ sm -> sm
                        { title     = savedTitle
                        , lifecycle = DocActive doc.isPinned
                        })
                    (withDocBody sentDraft.body doc)

                afterSave :: ClientState
                afterSave = applyDocumentSaved jaMessages doc.id (Right serverDoc) inFlightState

                merged :: EditorDraft
                merged = mergeDraftAfterSave sentDraft (draftFromDocument serverDoc) typedDuringSave

                inTrashTab :: ClientState
                inTrashTab = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState       = withFilterStatus StatusTrashed defaultFilterState
                            , documentSummaries = []
                            }
                        })
                    inFlightState

                afterSaveInTrash :: ClientState
                afterSaveInTrash = applyDocumentSaved jaMessages doc.id (Right serverDoc) inTrashTab
            merged.titleInput `shouldBe` "送信タイトル"
            merged.body `shouldBe` DocumentBody "保存中に追記した本文"
            activeDraftOrEmpty afterSave `shouldBe` merged
            -- Concurrent body edit keeps dirty flag True so user can save again without data loss
            isCurrentDocumentDirty afterSave `shouldBe` True
            -- Saving an active doc while viewing Trash must not inject it into the Trash list
            wsField (.list.documentSummaries) afterSaveInTrash `shouldBe` Just []

        it "ignores stale DocumentsLoaded responses with outdated request sequence numbers" $ do
            docNew <- mkSampleDocument "doc-latest" "最新一覧"
            docOld <- mkSampleDocument "doc-stale" "古い一覧"
            authBase <- mkAuthenticatedState
            let s0 :: ClientState
                s0 = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { listRequestSeq     = mkReqSeq 3
                            , isLoadingDocuments = True
                            }
                        })
                    authBase

                afterStale :: ClientState
                afterStale = applyDocumentsResult jaMessages (mkReqSeq 2) (Right (mkDocumentListResponse [toDocumentSummary docOld] 1)) s0

                afterFresh :: ClientState
                afterFresh = applyDocumentsResult jaMessages (mkReqSeq 3) (Right (mkDocumentListResponse [toDocumentSummary docNew] 1)) afterStale
            wsStale <- expectWorkspace afterStale
            wsStale.list.documentSummaries `shouldBe` []
            wsStale.list.isLoadingDocuments `shouldBe` True
            wsFresh <- expectWorkspace afterFresh
            wsFresh.list.documentSummaries `shouldBe` [toDocumentSummary docNew]
            wsFresh.list.isLoadingDocuments `shouldBe` False

        it "applies CodeMirror editor events and ignores body changes on read-only trashed documents" $ do
            doc <- mkSampleDocument "doc-evt" "編集対象"
            authBase <- mkAuthenticatedState
            let base :: ClientState
                base = withEditorDoc doc authBase
                stats :: EditorStats
                stats = EditorStats 3 12 2 5 0 0 12 0 1

                afterBody :: ClientState
                afterBody = applyEditorEvent (EvtBodyChanged "新しい本文" stats Nothing Nothing) base

                afterSearchOpen :: ClientState
                afterSearchOpen = applyEditorEvent (EvtOpenSearch True Nothing) afterBody

                afterSearchStat :: ClientState
                afterSearchStat = applyEditorEvent (EvtSearchStatus (EditorSearchStatus 4 2 False Nothing)) afterSearchOpen

                afterHist :: ClientState
                afterHist = applyEditorEvent (EvtHistoryState True False) afterSearchStat

                trashed :: ClientState
                trashed = mapActiveEditor (\ ed -> ed { selectedDoc = withDocDeletedAt (Just sampleUtcTime) doc }) base

                trashedAfterBody :: ClientState
                trashedAfterBody = applyEditorEvent (EvtBodyChanged "改ざん" stats Nothing Nothing) trashed
            (activeDraftOrEmpty afterBody).body `shouldBe` DocumentBody "新しい本文"
            activeEditorStatsOrEmpty afterBody `shouldBe` stats
            wsSearchOpen <- expectWorkspace afterSearchOpen
            wsSearchOpen.editor.searchPanel.isOpen `shouldBe` True
            wsSearchOpen.editor.searchPanel.showReplace `shouldBe` True
            wsSearchStat <- expectWorkspace afterSearchStat
            wsSearchStat.editor.searchPanel.matchCount `shouldBe` 4
            wsSearchStat.editor.searchPanel.activeMatch `shouldBe` 2
            canEditorUndo afterHist `shouldBe` True
            canEditorRedo afterHist `shouldBe` False
            (activeDraftOrEmpty trashedAfterBody).body `shouldBe` doc.body
            fmap (.readOnly) (buildEditorSyncPayload jaMessages False trashed) `shouldBe` Just True

        it "updates available tags and folders while keeping existing values on error" $ do
            tagA <- expectRight (mkTag "メモ")
            folderA <- expectRight (mkFolderPath "work")
            s0 <- mkAuthenticatedState
            let s1 :: ClientState
                s1 = applyFoldersResult (Right (mkSimpleFolderListResponse [folderA]))
                    (applyTagsResult (Right (mkSimpleTagListResponse [tagA])) s0)

                s2 :: ClientState
                s2 = applyFoldersResult (Left (ClientNetworkError "offline"))
                    (applyTagsResult (Left (ClientNetworkError "offline")) s1)
            ws1 <- expectWorkspace s1
            ws1.organize.availableTags `shouldBe` [tagA]
            ws1.organize.availableFolders `shouldBe` [folderA]
            ws2 <- expectWorkspace s2
            ws2.organize.availableTags `shouldBe` [tagA]
            ws2.organize.availableFolders `shouldBe` [folderA]

        it "transitions connection status and document list across API results" $ do
            doc <- mkSampleDocument "doc-new" "新しいメモ"
            authBase <- mkAuthenticatedState
            let s0 :: ClientState
                s0 = withDev (\ d -> d { connectionStatus = ConnChecking }) authBase

                s1 :: ClientState
                s1 = applyHealthResult jaMessages (Right healthOk) s0

                listRes :: DocumentListResponse
                listRes = DocumentListResponse
                    { documents     = []
                    , total         = zeroNonNegativeInt
                    , searchMatches = Map.empty
                    , nextCursor    = Nothing
                    }

                s2 :: ClientState
                s2 = applyDocumentsResult jaMessages (mkReqSeq 0) (Right listRes) s1

                s3 :: ClientState
                s3 = applyDocumentCreated jaMessages (Right doc) s2

                sErr :: ClientState
                sErr = applyHealthResult jaMessages (Left (ClientNetworkError "timeout")) s3
            s1.device.connectionStatus `shouldBe` ConnOnline
            wsField (.list.totalDocuments) s2 `shouldBe` Just 0
            ws3 <- expectWorkspace s3
            ws3.list.totalDocuments `shouldBe` 1
            length ws3.list.documentSummaries `shouldBe` 1
            selectedDocumentMaybe s3 `shouldBe` Just doc
            case sErr.device.connectionStatus of
                ConnError msg -> msg `shouldSatisfy` Txt.isInfixOf jaMessages.errNetworkPrefix
                other         -> expectationFailure ("Expected ConnError, got: " <> show other)

        it "preserves health error banner across concurrent list completion and handles failure/dismiss transitions" $ do
            authBase <- mkAuthenticatedState
            let base :: ClientState
                base = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { isLoadingDocuments = True
                            , isCreatingDocument = True
                            }
                        })
                    authBase

                afterHealthErr :: ClientState
                afterHealthErr = applyHealthResult jaMessages (Left (ClientNetworkError "down")) base

                -- Concurrent DocumentsLoaded (Right) arriving after HealthChecked (Left) must not clear lastError
                afterListOk :: ClientState
                afterListOk = applyDocumentsResult jaMessages (mkReqSeq 0) (Right (mkDocumentListResponse [] 0)) afterHealthErr

                afterDismiss :: ClientState
                afterDismiss = dismissError afterListOk

                afterListErr :: ClientState
                afterListErr = applyDocumentsResult jaMessages (mkReqSeq 0) (Left (ClientHttpError 503 "Unavailable")) afterDismiss

                afterCreateErr :: ClientState
                afterCreateErr = applyDocumentCreated jaMessages (Left (ClientApiError 409 (mkApiError ErrConflict "conflict" Nothing))) afterListErr

            wsField (.list.isLoadingDocuments) afterListOk `shouldBe` Just False
            afterListOk.device.lastError `shouldBe` afterHealthErr.device.lastError
            afterDismiss.device.lastError `shouldBe` Nothing
            wsField (.list.isLoadingDocuments) afterListErr `shouldBe` Just False
            afterListErr.device.lastError `shouldSatisfy` (/= Nothing)
            wsField (.list.isCreatingDocument) afterCreateErr `shouldBe` Just False
            afterCreateErr.device.lastError `shouldBe` Just jaMessages.errConflictMessage


    describe "TamaTsuzura.Client.App MVU updateClient orchestration" $ do
        it "guards unsaved changes, resets history on discard, and resets editor on tab switch" $ do
            docA <- mkSampleDocument "doc-mvu-a" "文書A"
            docB <- mkSampleDocument "doc-mvu-b" "文書B"
            authBase <- mkAuthenticatedState
            (env, reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0)))))
            let dirtyState :: ClientState
                dirtyState = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docA (withDraftBody (DocumentBody "未保存編集") (draftFromDocument docA))
                    $ withWs (\ ws -> ws { editor = ws.editor { mobilePane = PaneEditor } }) authBase
            -- Requesting another doc while dirty prompts confirmation without firing HTTP requests
            (sGuard, acts1) <- runUpdateStep env (DocumentsAct (RequestOpenDocument docB.id)) dirtyState
            pendingNavigationMaybe sGuard `shouldBe` Just (NavOpenDocument docB.id)
            acts1 `shouldBe` []
            readIORef reqRef >>= (`shouldBe` [])

            -- Canceling clears pending navigation and preserves draft
            (sCancel, _) <- runUpdateStep env (DocumentsAct CancelPendingNavigation) sGuard
            pendingNavigationMaybe sCancel `shouldBe` Nothing
            (activeDraftOrEmpty sCancel).body `shouldBe` DocumentBody "未保存編集"

            -- Discarding on ReturnToList reverts draft and sends CmdSyncDocument with resetHistory=True
            (sRetGuard, _) <- runUpdateStep env (DocumentsAct ReturnToList) sCancel
            pendingNavigationMaybe sRetGuard `shouldBe` Just NavReturnToList
            (sDiscarded, _) <- runUpdateStep env (DocumentsAct ConfirmDiscardNavigation) sRetGuard
            wsField (.editor.mobilePane) sDiscarded `shouldBe` Just PaneList
            activeDraftOrEmpty sDiscarded `shouldBe` draftFromDocument docA
            cmdsAfterDiscard <- readIORef cmdRef
            case reverse cmdsAfterDiscard of
                (CmdSyncDocument payload : _) -> payload.resetHistory `shouldBe` True
                other -> expectationFailure ("Expected CmdSyncDocument with resetHistory=True, got: " <> show other)

            -- Switching to Trash tab clears selectedDocument and emits CmdResetEditor
            writeIORef cmdRef []
            (sTrashTab, _) <- runUpdateStep env (DocumentsAct (RequestStatusFilter StatusTrashed)) sDiscarded
            selectedDocumentMaybe sTrashTab `shouldBe` Nothing
            wsField (.list.filterState.status) sTrashTab `shouldBe` Just StatusTrashed
            cmdsTrash <- readIORef cmdRef
            cmdsTrash `shouldSatisfy` elem CmdResetEditor

        it "validates before saving, blocks trash during in-flight save, and defers list reload on create from Trash" $ do
            doc <- mkSampleDocument "doc-mvu-save" "保存対象"
            authBase <- mkAuthenticatedState
            (env, reqRef, cmdRef) <- mkMockClientEnv $ \ req ->
                if req.method == MethodPost && req.url == "/api/documents"
                    then pure (Right (mkHttpResponse 201 (encodeStrict doc)))
                    else if req.method == MethodGet && Txt.isPrefixOf "/api/documents" req.url
                        then pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary doc] 1))))
                        else if req.url == "/api/tags"
                            then pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                            else if req.url == "/api/folders"
                                then pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                                else pure (Right (mkHttpResponse 200 (encodeStrict doc)))

            -- Invalid title blocks PUT and records localized validation error
            let badDraftState :: ClientState
                badDraftState = withEditorDocAndDraft doc (withDraftTitle "bad\ntitle" (draftFromDocument doc)) authBase
            (sValErr, actsErr) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) badDraftState
            actsErr `shouldBe` []
            wsField (.editor.activeSave) sValErr `shouldBe` Just Nothing
            sValErr.device.lastError `shouldSatisfy` maybe False (Txt.isInfixOf jaMessages.valTitleControlChar)
            readIORef reqRef >>= (`shouldBe` [])

            -- Valid save records savingDocument and blocks SoftDeleteDocument while in flight
            let goodDirty :: ClientState
                goodDirty = setActiveDraft (withDraftBody (DocumentBody "更新内容") (draftFromDocument doc)) badDraftState
            (sSaving, _) <- runUpdateStep env (DocumentsAct SaveCurrentDocument) goodDirty
            wsSaving <- expectWorkspace sSaving
            wsSaving.editor.activeSave `shouldSatisfy` (/= Nothing)
            writeIORef reqRef []
            (sBlockedTrash, _) <- runUpdateStep env (DocumentsAct (SoftDeleteDocument doc.id)) sSaving
            wsField (.editor.mutatingDocumentId) sBlockedTrash `shouldBe` Just Nothing
            readIORef reqRef >>= (`shouldBe` [])

            -- Creating a document from Trash tab issues POST first and only fetches list after DocumentCreated
            let trashState :: ClientState
                trashState = withWs
                    (\ ws -> ws { list = ws.list { filterState = withFilterStatus StatusTrashed defaultFilterState } })
                    authBase
            writeIORef reqRef []
            (sCreating, createActs) <- runUpdateStep env (DocumentsAct RequestCreateDocument) trashState
            wsCreating <- expectWorkspace sCreating
            wsCreating.list.pendingListReloadAfterCreate `shouldBe` True
            -- Filter stays on StatusTrashed until POST succeeds so failure does not desync tab and list
            wsCreating.list.filterState.status `shouldBe` StatusTrashed
            reqsBeforeCreated <- readIORef reqRef
            map (.method) reqsBeforeCreated `shouldBe` [MethodPost]

            writeIORef reqRef []
            writeIORef cmdRef []
            (sCreated, _) <- case createActs of
                (act : _) -> runUpdateStep env act sCreating
                []        -> expectationFailure "Expected DocumentCreated action" >> pure (sCreating, [])
            wsCreated <- expectWorkspace sCreated
            wsCreated.list.pendingListReloadAfterCreate `shouldBe` False
            wsCreated.list.filterState.status `shouldBe` StatusActive
            reqsAfterCreated <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/documents") reqsAfterCreated `shouldBe` True
            cmdsAfterCreated <- readIORef cmdRef
            cmdsAfterCreated `shouldSatisfy` elem CmdFocus

        it "dispatches search, format normalization, extension sync, and clears openingDocumentId on same-doc select" $ do
            doc <- mkSampleDocument "doc-mvu-ops" "操作テスト"
            otherId <- expectRight (mkDocumentId "doc-other")
            authBase <- mkAuthenticatedState
            (env, _reqRef, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let base :: ClientState
                base = withEditorDocAndDraft doc (withDraftBody (DocumentBody "abc   \n") (draftFromDocument doc))
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { openingDocumentId = Just otherId
                                , editorViewMode    = ModePreview
                                }
                            })
                        authBase
            -- Selecting already-selected doc cancels stale openingDocumentId
            (sSame, _) <- runUpdateStep env (DocumentsAct (RequestOpenDocument doc.id)) base
            wsSame <- expectWorkspace sSame
            wsSame.editor.openingDocumentId `shouldBe` Nothing
            wsSame.editor.mobilePane `shouldBe` PaneEditor

            -- Switching format to PlainText preserves current ModePreview (M67 Phase 1) and syncs editor
            writeIORef cmdRef []
            (sPlain, _) <- runUpdateStep env (DocumentsAct (UpdateDraftFormat FormatPlainText)) sSame
            wsPlain <- expectWorkspace sPlain
            wsPlain.editor.editorViewMode `shouldBe` ModePreview
            wsPlain.editor.previewCache.cachedPreviewFormat `shouldBe` FormatPlainText
            cmdsFmt <- readIORef cmdRef
            length cmdsFmt `shouldBe` 1

            -- Switch back to ModeEdit to verify CodeMirror search panel commands
            (sPlainEdit, _) <- runUpdateStep env (DocumentsAct (SetEditorViewMode ModeEdit)) sPlain
            writeIORef cmdRef []
            (sSearch1, _) <- runUpdateStep env (EditorAct (ToggleSearchPanel False)) sPlainEdit
            (sSearch2, _) <- runUpdateStep env (EditorAct (UpdateSearchQuery "abc")) sSearch1
            (sSearch3, _) <- runUpdateStep env (EditorAct FindNextMatch) sSearch2
            (sSearch4, _) <- runUpdateStep env (EditorAct CloseSearchPanel) sSearch3
            wsField (.editor.searchPanel.isOpen) sSearch4 `shouldBe` Just False
            cmdsSearch <- readIORef cmdRef
            cmdsSearch `shouldSatisfy` elem CmdFindNext
            cmdsSearch `shouldSatisfy` elem CmdClearSearch

            -- Unknown extension emits error; known extension command transforms and syncs
            writeIORef cmdRef []
            (sExtUnknown, _) <- runUpdateStep env (ExtensionAct (RunExtensionCommand (ExtensionId "does-not-exist") (CommandId "trim"))) sSearch4
            sExtUnknown.device.statusNotice `shouldBe` Nothing
            readIORef cmdRef >>= (`shouldBe` [])

            (sExtKnown, _) <- runUpdateStep env (ExtensionAct (RunExtensionCommand (ExtensionId "trim-trailing-spaces") (CommandId "trim"))) sExtUnknown
            (activeDraftOrEmpty sExtKnown).body `shouldBe` DocumentBody "abc\n"
            sExtKnown.device.statusNotice `shouldSatisfy` (/= Nothing)
            cmdsExt <- readIORef cmdRef
            length cmdsExt `shouldBe` 1


    describe "M21 Phase 2 / M80 RF-API-06: Cursor pagination across create/soft-delete, extension cursor/UTF-16, and NavOpenDocument draft notice" $ do
        it "sends opaque cursor on LoadMoreDocuments without drift across create/soft-delete and clears cursor on final page" $ do
            doc1 <- mkSampleDocument "doc-p2-1" "Alpha"
            doc2 <- mkSampleDocument "doc-p2-2" "Bravo"
            docNew <- mkSampleDocument "doc-p2-new" "Charlie"
            cur1 <- expectRight (mkListCursor "cur_p2_1")
            let s1 = toDocumentSummary doc1
                s2 = toDocumentSummary doc2
                page1Resp :: DocumentListResponse
                page1Resp = DocumentListResponse
                    { documents     = [s1]
                    , total         = clampNonNegativeInt 2
                    , searchMatches = Map.empty
                    , nextCursor    = Just cur1
                    }
            reqUrlsRef <- newIORef ([] :: [Text])
            (envPg, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' reqUrlsRef (\ xs -> xs <> [req.url])
                pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [s2] 3))))
            authBase <- mkAuthenticatedState
            let sTitleAsc :: ClientState
                sTitleAsc = withWs
                    (\ ws -> ws { list = ws.list { filterState = defaultFilterState { sortOrder = SortTitleAsc } } })
                    (applyDocumentsResult jaMessages (mkReqSeq 0) (Right page1Resp) authBase)
            wsField (.list.documentsNextCursor) sTitleAsc `shouldBe` Just (Just cur1)

            -- Creating a new document under SortTitleAsc preserves documentsNextCursor without drift
            let sAfterCreate :: ClientState
                sAfterCreate = applyDocumentCreated jaMessages (Right docNew) sTitleAsc
            wsAfterCreate <- expectWorkspace sAfterCreate
            wsAfterCreate.list.documentsNextCursor `shouldBe` Just cur1
            wsAfterCreate.list.totalDocuments `shouldBe` 3
            map (.id) wsAfterCreate.list.documentSummaries `shouldBe` [doc1.id, docNew.id]

            -- Soft-deleting a document also keeps documentsNextCursor intact (no offset drift)
            let sAfterSoftDel :: ClientState
                sAfterSoftDel = applyDocumentSoftDeleted jaMessages docNew.id (Right (withDocDeletedAt (Just sampleUtcTime) docNew)) sAfterCreate
            wsField (.list.documentsNextCursor) sAfterSoftDel `shouldBe` Just (Just cur1)
            wsField (.list.totalDocuments) sAfterSoftDel `shouldBe` Just 2

            -- LoadMoreDocuments requests cursor=cur_p2_1 (no offset=), appends doc2 without skipping, and clears nextCursor on final page
            let htmlHasMore :: Text
                htmlHasMore = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAfterCreate (viewClient jaMessages sAfterCreate)))
            htmlHasMore `shouldSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreDocuments
            (sAfterMore, _) <- runActionQueue envPg [DocumentsAct LoadMoreDocuments] sAfterCreate
            urls <- readIORef reqUrlsRef
            urls `shouldBe` ["/api/documents?sort=title_asc&cursor=cur_p2_1"]
            wsAfterMore <- expectWorkspace sAfterMore
            map (.id) wsAfterMore.list.documentSummaries `shouldBe` [doc1.id, doc2.id, docNew.id]
            wsAfterMore.list.documentsNextCursor `shouldBe` Nothing
            let htmlFinal :: Text
                htmlFinal = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () sAfterMore (viewClient jaMessages sAfterMore)))
            htmlFinal `shouldNotSatisfy` Txt.isInfixOf jaMessages.actionLoadMoreDocuments

            -- Creating a document when final page is already loaded keeps documentsNextCursor = Nothing
            let sAllLoaded :: ClientState
                sAllLoaded = withWs
                    (\ ws -> ws { list = ws.list { filterState = defaultFilterState { sortOrder = SortTitleAsc } } })
                    (applyDocumentsResult jaMessages (mkReqSeq 0) (Right (mkDocumentListResponse [s1] 1)) authBase)
                sAllAfterCreate :: ClientState
                sAllAfterCreate = applyDocumentCreated jaMessages (Right docNew) sAllLoaded
            wsAllAfterCreate <- expectWorkspace sAllAfterCreate
            wsAllAfterCreate.list.documentsNextCursor `shouldBe` Nothing
            wsAllAfterCreate.list.totalDocuments `shouldBe` 2

        it "preserves cursor position on no-op extension command and clamps selection in UTF-16 units for surrogate pairs" $ do
            authBase <- mkAuthenticatedState
            (env0, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            -- Surrogate-pair emoji (🎉 = 2 UTF-16 code units, 1 code point)
            let emojiBody :: Text
                emojiBody = "🎉🎉\nabc"
            computeTextStats emojiBody `shouldBe` EditorStats 2 8 1 1 0 0 6 0 1

            docEmoji <- do
                d <- mkSampleDocument "doc-p2-emoji" "絵文字"
                pure (withDocBody (DocumentBody emojiBody) d)
            let trimExtId :: ExtensionId
                trimExtId = ExtensionId "trim-trailing-spaces"
                sAtCursor :: ClientState
                sAtCursor = mapActiveEditor
                    (\ ed -> ed
                        { editorStats = EditorStats
                            { lineCount          = 2
                            , charCount          = 8
                            , cursorLine         = 2
                            , cursorCol          = 4
                            , selectionStart     = 8
                            , selectionEnd       = 8
                            , codePointCount     = 6
                            , selectedCodePoints = 0
                            , selectionCount     = 1
                            }
                        })
                    $ withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton trimExtId } } })
                    $ applyDocumentCreated jaMessages (Right docEmoji) authBase
            -- No-op TrimTrailingSpaces must keep cursorLine=2, cursorCol=4, selectionEnd=8 and avoid editor sync
            writeIORef cmdRef []
            (sNoop, _) <- runActionQueue env0
                [ExtensionAct (RunExtensionCommand trimExtId (CommandId "trim"))]
                sAtCursor
            sNoop.device.lastError `shouldBe` Nothing
            (activeEditorStatsOrEmpty sNoop).cursorLine `shouldBe` 2
            (activeEditorStatsOrEmpty sNoop).cursorCol `shouldBe` 4
            (activeEditorStatsOrEmpty sNoop).selectionStart `shouldBe` 8
            (activeEditorStatsOrEmpty sNoop).selectionEnd `shouldBe` 8
            sNoop.device.editorSyncVersion `shouldBe` sAtCursor.device.editorSyncVersion
            cmdsNoop <- readIORef cmdRef
            cmdsNoop `shouldBe` []

            -- Changing body with emoji keeps UTF-16 selection offset without truncating to codepoint count (6)
            docEmojiTrail <- do
                d <- mkSampleDocument "doc-p2-emoji-2" "絵文字2"
                pure (withDocBody (DocumentBody "🎉🎉\nabc   ") d)
            let sEmojiTrail :: ClientState
                sEmojiTrail = mapActiveEditor
                    (\ ed -> ed
                        { editorStats = EditorStats
                            { lineCount          = 2
                            , charCount          = 11
                            , cursorLine         = 2
                            , cursorCol          = 4
                            , selectionStart     = 8
                            , selectionEnd       = 8
                            , codePointCount     = 9
                            , selectedCodePoints = 0
                            , selectionCount     = 1
                            }
                        })
                    $ withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton trimExtId } } })
                    $ applyDocumentCreated jaMessages (Right docEmojiTrail) authBase
            (sTrimmed, _) <- runActionQueue env0
                [ExtensionAct (RunExtensionCommand trimExtId (CommandId "trim"))]
                sEmojiTrail
            sTrimmed.device.lastError `shouldBe` Nothing
            (activeDraftOrEmpty sTrimmed).body `shouldBe` DocumentBody "🎉🎉\nabc"
            (activeEditorStatsOrEmpty sTrimmed).charCount `shouldBe` 8
            (activeEditorStatsOrEmpty sTrimmed).selectionStart `shouldBe` 8
            (activeEditorStatsOrEmpty sTrimmed).selectionEnd `shouldBe` 8

            -- No-op command with non-empty selection returns Just nextSelection and dispatches CmdSyncDocument with selection
            let tfExtId :: ExtensionId
                tfExtId = ExtensionId "text-transform"
                sSelNoop :: ClientState
                sSelNoop = mapActiveEditor
                    (\ ed -> ed { editorStats = ed.editorStats { selectionStart = 5, selectionEnd = 8 } })
                    $ withWs (\ ws -> ws { tools = ws.tools { extRuntime = ws.tools.extRuntime { enabledExtensions = Set.singleton tfExtId } } })
                        sAtCursor
            writeIORef cmdRef []
            (sSelAfter, _) <- runActionQueue env0
                [ExtensionAct (RunExtensionCommand tfExtId (CommandId "normalize-fullwidth-alnum"))]
                sSelNoop
            sSelAfter.device.lastError `shouldBe` Nothing
            sSelAfter.device.editorSyncVersion `shouldBe` (sSelNoop.device.editorSyncVersion + 1)
            (activeEditorStatsOrEmpty sSelAfter).selectionStart `shouldBe` 5
            (activeEditorStatsOrEmpty sSelAfter).selectionEnd `shouldBe` 8
            cmdsSelNoop <- readIORef cmdRef
            let hasSelSync :: EditorCommand -> Bool
                hasSelSync (CmdSyncDocument payload) = payload.selection == Just (5, 8)
                hasSelSync _                         = False
            cmdsSelNoop `shouldSatisfy` any hasSelSync

        it "preserves noticeDraftRestored instead of overwriting with noticeOpenedFromCache on NavOpenDocument" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            (env0, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            doc <- mkSampleDocument "doc-p2-nav-1" "キャッシュ文書"
            let stored :: StoredDraft
                stored = StoredDraft
                    { docId         = doc.id
                    , ownerId       = Just uid
                    , titleInput    = toText doc.title
                    , body          = DocumentBody "復元される未保存ドラフト"
                    , format        = doc.format
                    , folderInput   = ""
                    , tagsInput     = ""
                    , baseUpdatedAt = doc.updatedAt
                    , savedAt       = sampleLaterUtcTime
                    }
                cached :: CachedDocument
                cached = CachedDocument uid doc sampleUtcTime
                sOffline :: ClientState
                sOffline = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { drafts = ws.drafts { storedDrafts = Map.singleton doc.id stored }
                            , cache  = ws.cache
                                { isServingOfflineCache = True
                                , cachedDocLru          = lruCacheSingleton doc.id cached
                                , cachedDocSummaries    = Map.singleton doc.id (toCachedDocumentSummary cached)
                                }
                            })
                        authBase
            (sOpened, _) <- runActionQueue env0 [DocumentsAct (RequestOpenDocument doc.id)] sOffline
            statusNoticeMessage sOpened `shouldBe` Just jaMessages.noticeDraftRestored
            (activeDraftOrEmpty sOpened).body `shouldBe` DocumentBody "復元される未保存ドラフト"


    describe "M35 Phase 2: Custom inline metadata suggestion UI for folder and tag inputs" $ do
        it "builds and applies folder suggestion items with exact-match full list, case-insensitive filtering, and toggle-off" $ do
            fWork  <- expectRight (mkFolderPath "work/notes")
            fDiary <- expectRight (mkFolderPath "Diary/2026")
            fIdeas <- expectRight (mkFolderPath "ideas")
            let folders :: [FolderPath]
                folders = [fWork, fDiary, fIdeas]
            -- Empty input shows all folders inactive
            buildFolderSuggestionItems "" folders `shouldBe`
                [ FolderSuggestionItem fWork  False
                , FolderSuggestionItem fDiary False
                , FolderSuggestionItem fIdeas False
                ]
            -- Exact match (including leading/trailing slashes normalization) keeps all folders visible so switching is 1 tap
            buildFolderSuggestionItems " /work/notes/ " folders `shouldBe`
                [ FolderSuggestionItem fWork  True
                , FolderSuggestionItem fDiary False
                , FolderSuggestionItem fIdeas False
                ]
            -- Partial input filters case-insensitively
            buildFolderSuggestionItems "diary" folders `shouldBe`
                [ FolderSuggestionItem fDiary False ]
            -- Non-matching new folder input produces no suggestions
            buildFolderSuggestionItems "brand/new" folders `shouldBe` []
            -- Applying selects inactive folder, switches to another, and toggles off active folder to root
            applyFolderSuggestion "" fWork `shouldBe` "work/notes"
            applyFolderSuggestion "work/notes" fDiary `shouldBe` "Diary/2026"
            applyFolderSuggestion " /work/notes/ " fWork `shouldBe` ""

        it "builds and applies tag suggestion items with multi-tag selection, toggle-off, fullwidth delimiters, and 2nd+ partial completion" $ do
            tWork    <- expectRight (mkTag "work")
            tHaskell <- expectRight (mkTag "Haskell")
            tMemo    <- expectRight (mkTag "メモ")
            let tags :: [Tag]
                tags = [tWork, tHaskell, tMemo]
            -- Empty input lists all tags inactive
            buildTagSuggestionItems "" tags `shouldBe`
                [ TagSuggestionItem tWork    False
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    False
                ]
            -- Exact selected tags (ASCII and fullwidth delimiters) show full list with active highlights
            buildTagSuggestionItems "work、メモ" tags `shouldBe`
                [ TagSuggestionItem tWork    True
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    True
                ]
            buildTagSuggestionItems "work，メモ" tags `shouldBe`
                [ TagSuggestionItem tWork    True
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    True
                ]
            -- Partial trailing fragment filters only unselected matching tags case-insensitively
            buildTagSuggestionItems "work, has" tags `shouldBe`
                [ TagSuggestionItem tHaskell False ]
            buildTagSuggestionItems "work, wo" tags `shouldBe` []
            -- New tag followed by delimiter shows all existing tags again
            buildTagSuggestionItems "新規タグ, " tags `shouldBe`
                [ TagSuggestionItem tWork    False
                , TagSuggestionItem tHaskell False
                , TagSuggestionItem tMemo    False
                ]
            -- Non-matching new trailing tag yields empty suggestions
            buildTagSuggestionItems "work, 全く新規" tags `shouldBe` []
            -- Apply: add, append 2nd+, complete partial fragment, toggle off (including duplicates)
            applyTagSuggestion tags "" tWork `shouldBe` "work"
            applyTagSuggestion tags "work" tMemo `shouldBe` "work, メモ"
            applyTagSuggestion tags "work, has" tHaskell `shouldBe` "work, Haskell"
            applyTagSuggestion tags "新規タグ、メ" tMemo `shouldBe` "新規タグ, メモ"
            applyTagSuggestion tags "新規タグ，メ" tMemo `shouldBe` "新規タグ, メモ"
            applyTagSuggestion tags "work、メモ" tWork `shouldBe` "メモ"
            applyTagSuggestion tags "work, work, メモ" tWork `shouldBe` "メモ"

        it "updates draft metadata and schedules lightweight draft persistence on suggestion actions, while guarding read-only trashed docs" $ do
            doc <- mkSampleDocument "doc-m35-1" "整理テスト"
            fWork <- expectRight (mkFolderPath "work/notes")
            tMemo <- expectRight (mkTag "メモ")
            tIdea <- expectRight (mkTag "アイデア")
            (env, _, _, savedDraftsRef, _, _) <- mkFullMockClientEnv (\ _ -> pure (Left "unused")) (pure (Right [])) (pure FilePickCancelled)
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { availableFolders = [fWork]
                            , availableTags    = [tMemo, tIdea]
                            }
                        , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                        })
                    (applyDocumentCreated jaMessages (Right doc) authBase)
            -- Folder select -> dirty + draft meta persisted
            (s1, _) <- runUpdateStep env (DocumentsAct (SelectDraftFolderSuggestion fWork)) activeSt
            (activeDraftOrEmpty s1).folderInput `shouldBe` "work/notes"
            isCurrentDocumentDirty s1 `shouldBe` True
            saved1 <- readIORef savedDraftsRef
            length saved1 `shouldBe` 1
            -- Folder re-select -> toggled off back to root (clean again)
            (s2, _) <- runUpdateStep env (DocumentsAct (SelectDraftFolderSuggestion fWork)) s1
            (activeDraftOrEmpty s2).folderInput `shouldBe` ""
            isCurrentDocumentDirty s2 `shouldBe` False
            -- Tag toggle add -> 2nd tag add -> toggle off 1st tag
            (s3, _) <- runUpdateStep env (DocumentsAct (ToggleDraftTagSuggestion tMemo)) s2
            (activeDraftOrEmpty s3).tagsInput `shouldBe` "メモ"
            (s4, _) <- runUpdateStep env (DocumentsAct (ToggleDraftTagSuggestion tIdea)) s3
            (activeDraftOrEmpty s4).tagsInput `shouldBe` "メモ, アイデア"
            (s5, _) <- runUpdateStep env (DocumentsAct (ToggleDraftTagSuggestion tMemo)) s4
            (activeDraftOrEmpty s5).tagsInput `shouldBe` "アイデア"
            -- Read-only trashed document ignores both suggestion actions
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
                trashedSt :: ClientState
                trashedSt = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { availableFolders = [fWork]
                            , availableTags    = [tMemo, tIdea]
                            }
                        , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                        })
                    (applyDocumentCreated jaMessages (Right trashedDoc) authBase)
            writeIORef savedDraftsRef []
            (sTr1, _) <- runUpdateStep env (DocumentsAct (SelectDraftFolderSuggestion fWork)) trashedSt
            (sTr2, _) <- runUpdateStep env (DocumentsAct (ToggleDraftTagSuggestion tMemo)) sTr1
            (activeDraftOrEmpty sTr2).folderInput `shouldBe` ""
            (activeDraftOrEmpty sTr2).tagsInput `shouldBe` ""
            readIORef savedDraftsRef `shouldReturn` []
            -- Unselected document also ignores both suggestion actions
            let noDocSt :: ClientState
                noDocSt = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { availableFolders = [fWork]
                            , availableTags    = [tMemo]
                            }
                        , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                        })
                    authBase
            (sNo1, _) <- runUpdateStep env (DocumentsAct (SelectDraftFolderSuggestion fWork)) noDocSt
            (sNo2, _) <- runUpdateStep env (DocumentsAct (ToggleDraftTagSuggestion tMemo)) sNo1
            (activeDraftOrEmpty sNo2).folderInput `shouldBe` ""
            (activeDraftOrEmpty sNo2).tagsInput `shouldBe` ""
            readIORef savedDraftsRef `shouldReturn` []

        it "renders accessible inline suggestion chips without <datalist>, and hides suggestions when read-only or empty" $ do
            doc <- mkSampleDocument "doc-m35-view" "表示テスト"
            fWork <- expectRight (mkFolderPath "work/notes")
            fDiary <- expectRight (mkFolderPath "diary")
            tMemo <- expectRight (mkTag "メモ")
            tIdea <- expectRight (mkTag "アイデア")
            authBase <- mkAuthenticatedState
            let activeSt :: ClientState
                activeSt = setActiveDraft
                    (withDraftTags "メモ" (withDraftFolder "work/notes" (draftFromDocument doc)))
                    $ withWs
                        (\ ws -> ws
                            { organize = ws.organize
                                { availableFolders = [fWork, fDiary]
                                , availableTags    = [tMemo, tIdea]
                                }
                            , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                            })
                        (applyDocumentCreated jaMessages (Right doc) authBase)
                activeHtml :: Text
                activeHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () activeSt (viewClient jaMessages activeSt)))
            activeHtml `shouldSatisfy` (not . Txt.isInfixOf "<datalist")
            activeHtml `shouldSatisfy` (not . Txt.isInfixOf "list=\"tt-")
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-format-select\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-format-select\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-folder-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-folder-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "for=\"tt-meta-tag-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "id=\"tt-meta-tag-input\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "autocomplete=\"off\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-folder-suggestions"
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-suggestions"
            activeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.folderSuggestionsAriaLabel
            activeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.tagSuggestionsAriaLabel
            activeHtml `shouldSatisfy` Txt.isInfixOf "tt-suggestion-chip-active"
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"true\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "aria-pressed=\"false\""
            activeHtml `shouldSatisfy` Txt.isInfixOf "work/notes"
            activeHtml `shouldSatisfy` Txt.isInfixOf "diary"
            activeHtml `shouldSatisfy` Txt.isInfixOf "#メモ"
            activeHtml `shouldSatisfy` Txt.isInfixOf "#アイデア"
            -- Empty available lists omit suggestion groups
            let emptySt :: ClientState
                emptySt = withWs (\ ws -> ws { organize = ws.organize { availableFolders = [], availableTags = [] } }) activeSt
                emptyHtml :: Text
                emptyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () emptySt (viewClient jaMessages emptySt)))
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-folder-suggestions")
            emptyHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-tag-suggestions")
            -- Trashed (read-only) document omits suggestion groups even when candidates exist
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc
                trashedSt :: ClientState
                trashedSt = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { availableFolders = [fWork]
                            , availableTags    = [tMemo]
                            }
                        , ui       = ws.ui { inspectorTab = Just InspectorOrganize }
                        })
                    (applyDocumentCreated jaMessages (Right trashedDoc) authBase)
                trashedHtml :: Text
                trashedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () trashedSt (viewClient jaMessages trashedSt)))
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-folder-suggestions")
            trashedHtml `shouldSatisfy` (not . Txt.isInfixOf "tt-tag-suggestions")


    describe "M39 Phase 1: Document list compact filter collapse state and view rendering" $ do
        it "computes isListFiltersExpanded from layout density, viewport width, and session override" $ do
            stBase <- mkAuthenticatedState
            let stAutoWide :: ClientState
                stAutoWide = withDev
                    (\ d -> d
                        { displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityAuto }) defaultDisplaySettings
                        , isNarrowViewport  = False
                        , isCompactViewport = False
                        })
                    stBase
                stAutoTablet :: ClientState
                stAutoTablet = withDev
                    (\ d -> d
                        { isNarrowViewport  = True
                        , isCompactViewport = False
                        })
                    stAutoWide
                stAutoCompact :: ClientState
                stAutoCompact = withDev
                    (\ d -> d
                        { isNarrowViewport  = True
                        , isCompactViewport = True
                        })
                    stAutoWide
                stCompactNarrow :: ClientState
                stCompactNarrow = withDev
                    (\ d -> d
                        { displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityCompact }) defaultDisplaySettings
                        , isNarrowViewport  = True
                        , isCompactViewport = False
                        })
                    stAutoWide
                stCompactWide :: ClientState
                stCompactWide = withDev
                    (\ d -> d
                        { displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityCompact }) defaultDisplaySettings
                        , isNarrowViewport  = False
                        , isCompactViewport = False
                        })
                    stAutoWide
                stStandardCompact :: ClientState
                stStandardCompact = withDev
                    (\ d -> d
                        { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityStandard }) defaultDisplaySettings
                        })
                    stAutoCompact

            -- M61: default-collapsed uniformly across all viewports & layout densities
            isListFiltersExpanded stAutoWide        `shouldBe` False
            isListFiltersExpanded stAutoTablet      `shouldBe` False
            isListFiltersExpanded stAutoCompact     `shouldBe` False
            isListFiltersExpanded stCompactNarrow   `shouldBe` False
            isListFiltersExpanded stCompactWide     `shouldBe` False
            isListFiltersExpanded stStandardCompact `shouldBe` False

            (env, _, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
                (pure (Right []))
                (pure FilePickCancelled)

            -- ToggleListFilters expands and collapses on both narrow compact and desktop wide viewports
            (stExpanded, _) <- runUpdateStep env (DisplayAct ToggleListFilters) stAutoCompact
            wsField (.organize.listFiltersExpandedOverride) stExpanded `shouldBe` Just (Just True)
            isListFiltersExpanded stExpanded `shouldBe` True

            (stCollapsed, _) <- runUpdateStep env (DisplayAct ToggleListFilters) stExpanded
            wsField (.organize.listFiltersExpandedOverride) stCollapsed `shouldBe` Just (Just False)
            isListFiltersExpanded stCollapsed `shouldBe` False

            (stWideExpanded, _) <- runUpdateStep env (DisplayAct ToggleListFilters) stAutoWide
            wsField (.organize.listFiltersExpandedOverride) stWideExpanded `shouldBe` Just (Just True)
            isListFiltersExpanded stWideExpanded `shouldBe` True

            -- SetLayoutDensity resets session override cleanly back to default collapsed
            (stStandard, _) <- runUpdateStep env (DisplayAct (SetLayoutDensity DensityStandard)) stExpanded
            wsField (.organize.listFiltersExpandedOverride) stStandard `shouldBe` Just Nothing
            isListFiltersExpanded stStandard `shouldBe` False

            -- Workspace resets clear listFiltersExpandedOverride (unauthenticated drops WorkspaceState completely)
            let stUnauth :: ClientState
                stUnauth = resetWorkspaceForUnauthenticated emptyAuthFormState Nothing Nothing stExpanded
            isUnauthenticatedSession stUnauth `shouldBe` True
            workspaceMaybe stUnauth `shouldBe` Nothing
            userProf <- case currentUserProfile stBase of
                Just p  -> pure p
                Nothing -> fail "Expected authenticated user profile"
            let stOffReset :: ClientState
                stOffReset = resetWorkspaceForOfflineCached userProf Nothing stExpanded
            wsField (.organize.listFiltersExpandedOverride) stOffReset `shouldBe` Just Nothing
            authSess <- case currentAuthSession stBase of
                Just s  -> pure s
                Nothing -> fail "Expected authenticated session"
            let stAuthReset :: ClientState
                stAuthReset = applyAuthSessionChecked jaMessages stExpanded.device.authSessionSeq (Right authSess) stExpanded
            wsField (.organize.listFiltersExpandedOverride) stAuthReset `shouldBe` Just Nothing

        it "counts active detail filters (folder, tag, non-default sort) independently of searchInput" $ do
            fp  <- expectRight (mkFolderPath "work/notes")
            tag <- expectRight (mkTag "memo")
            let fltDefault :: FilterState
                fltDefault = defaultFilterState
                fltSearchOnly :: FilterState
                fltSearchOnly = fltDefault { searchInput = "議事録" }
                fltFolderOnly :: FilterState
                fltFolderOnly = fltDefault { folderSelection = FolderSelectPath fp }
                fltTagOnly :: FilterState
                fltTagOnly = fltDefault { tagSelection = mkTagsFilter [tag] }
                fltSortOnly :: FilterState
                fltSortOnly = fltDefault { sortOrder = SortTitleAsc }
                fltAll :: FilterState
                fltAll = fltDefault
                    { folderSelection = FolderSelectPath fp
                    , tagSelection    = mkTagsFilter [tag]
                    , sortOrder       = SortCreatedDesc
                    }

            activeDetailFilterCount fltDefault    `shouldBe` 0
            activeDetailFilterCount fltSearchOnly `shouldBe` 0
            activeDetailFilterCount fltFolderOnly `shouldBe` 1
            activeDetailFilterCount fltTagOnly    `shouldBe` 1
            activeDetailFilterCount fltSortOnly   `shouldBe` 1
            activeDetailFilterCount fltAll        `shouldBe` 3

        it "renders collapsible filter toggle, active count badge, and preserves M34 deep-links in viewClient" $ do
            stBase <- mkAuthenticatedState
            doc    <- mkSampleDocument "doc-m39-1" "一覧コンパクト文書"
            fp     <- expectRight (mkFolderPath "work")
            let stNarrowCompact :: ClientState
                stNarrowCompact = withDev
                    (\ d -> d
                        { displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityAuto }) defaultDisplaySettings
                        , isNarrowViewport  = True
                        , isCompactViewport = True
                        })
                    $ withWs
                        (\ ws -> ws
                            { list = ws.list
                                { documentSummaries = [toDocumentSummary doc]
                                , totalDocuments    = 1
                                }
                            })
                        stBase
                htmlCollapsed :: Text
                htmlCollapsed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stNarrowCompact (viewClient jaMessages stNarrowCompact)))

            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filters tt-filters-collapsed"
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-btn"
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"false\""
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "aria-controls=\"tt-list-filter-details\""
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "id=\"tt-list-filter-details\""
            htmlCollapsed `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-selects")
            htmlCollapsed `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-active-badge")
            htmlCollapsed `shouldSatisfy` Txt.isInfixOf "<a href=\"/documents/doc-m39-1\" class=\"tt-doc-select-btn\" draggable=\"false\" >"

            let stFilteredCollapsed :: ClientState
                stFilteredCollapsed = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { folderSelection = FolderSelectPath fp
                            , sortOrder       = SortTitleAsc
                            }
                            }
                        })
                    stNarrowCompact
                htmlFilteredCollapsed :: Text
                htmlFilteredCollapsed = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stFilteredCollapsed (viewClient jaMessages stFilteredCollapsed)))

            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-active"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">2</span>"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.actionExpandListFiltersAria <> "（2" <> jaMessages.filterActiveCountSuffix <> "）\"")
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf "tt-filter-subrow"
            htmlFilteredCollapsed `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            let stExpanded :: ClientState
                stExpanded = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just True } }) stNarrowCompact
                htmlExpanded :: Text
                htmlExpanded = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpanded (viewClient jaMessages stExpanded)))

            htmlExpanded `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"true\""
            htmlExpanded `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.actionCollapseListFiltersAria <> "\"")
            htmlExpanded `shouldSatisfy` Txt.isInfixOf "tt-filter-selects"

            let stStandard :: ClientState
                stStandard = withDev
                    (\ d -> d
                        { displaySettings = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityStandard }) defaultDisplaySettings
                        })
                    stNarrowCompact
                htmlStandard :: Text
                htmlStandard = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stStandard (viewClient jaMessages stStandard)))

            -- M61: Standard mode also shows collapsible filter toggle and defaults collapsed
            htmlStandard `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-btn"
            htmlStandard `shouldSatisfy` (not . Txt.isInfixOf "tt-filter-selects")


    describe "M51 Phase 2: Pinning, Collapsible Folder Hierarchy Tree, Document Duplication & Offline Sync" $ do
        it "builds folder hierarchy tree with synthetic parents, rolled-up subtree counts, collapse/expand, and QuickCheck count invariants" $ do
            fpA <- expectRight (mkFolderPath "novel/part1/ch1")
            fpB <- expectRight (mkFolderPath "novel/part1/ch2")
            fpC <- expectRight (mkFolderPath "novel")
            fpD <- expectRight (mkFolderPath "work/notes")
            fpParent <- expectRight (mkFolderPath "novel/part1")
            fpWork <- expectRight (mkFolderPath "work")
            fpSelectedMissing <- expectRight (mkFolderPath "archive/2025")

            selectedFolderPathFromSelection FolderSelectAll `shouldBe` Nothing
            selectedFolderPathFromSelection FolderSelectRoot `shouldBe` Nothing
            selectedFolderPathFromSelection (FolderSelectPath fpC) `shouldBe` Just fpC
            folderSelectionToFilter FolderSelectAll True `shouldBe` FolderFilterAll
            folderSelectionToFilter FolderSelectRoot True `shouldBe` FolderFilterRoot
            folderSelectionToFilter (FolderSelectPath fpC) False `shouldBe` FolderFilterPath fpC False

            let resp :: FolderListResponse
                resp = FolderListResponse
                    { folderCounts =
                        [ FolderCountEntry fpC (clampNonNegativeInt 1)
                        , FolderCountEntry fpA (clampNonNegativeInt 2)
                        , FolderCountEntry fpB (clampNonNegativeInt 3)
                        , FolderCountEntry fpD (clampNonNegativeInt 4)
                        ]
                    , rootCount    = clampNonNegativeInt 5
                    , totalCount   = clampNonNegativeInt 15
                    }
                roots :: [FolderTreeNode]
                roots = buildFolderTree resp
            map (.path) roots `shouldBe` [fpC, fpWork]
            case roots of
                [novelNode, workNode] -> do
                    novelNode.directCount `shouldBe` 1
                    novelNode.subtreeCount `shouldBe` 6
                    workNode.directCount `shouldBe` 0
                    workNode.subtreeCount `shouldBe` 4
                other -> expectationFailure ("Expected 2 root folder nodes, got: " <> show (length other))

            -- Flattening expands all by default, and collapsing parent hides all descendants
            let allRows :: [FolderTreeRow]
                allRows = flattenVisibleFolderTree Set.empty roots
            map (.path) allRows `shouldBe` [fpC, fpParent, fpA, fpB, fpWork, fpD]
            map (.depth) allRows `shouldBe` [0, 1, 2, 2, 0, 1]
            let collapsed1 :: Set.Set FolderPath
                collapsed1 = toggleCollapsedFolder fpParent Set.empty
                rowsAfterCollapse :: [FolderTreeRow]
                rowsAfterCollapse = flattenVisibleFolderTree collapsed1 roots
            map (.path) rowsAfterCollapse `shouldBe` [fpC, fpParent, fpWork, fpD]
            toggleCollapsedFolder fpParent collapsed1 `shouldBe` Set.empty

            -- buildFolderTreeWithSelected synthesizes missing selected folder & ancestor with 0 counts
            let withMissing :: [FolderTreeRow]
                withMissing = flattenVisibleFolderTree Set.empty (buildFolderTreeWithSelected (Just fpSelectedMissing) resp)
            any (\ r -> r.path == fpSelectedMissing && r.directCount == 0 && r.subtreeCount == 0) withMissing `shouldBe` True

            -- collectFolderListFromSummaries respects owner isolation & Active/Trashed/All status
            uidAlice <- mkSampleUserId "user-alice"
            uidBob <- mkSampleUserId "user-bob"
            docRoot <- mkSampleDocument "doc-m51-root" "ルート文書"
            docNovel <- mkSampleDocument "doc-m51-novel" "小説文書"
            docTrash <- mkSampleDocument "doc-m51-trash" "ゴミ箱文書"
            docBob <- mkSampleDocument "doc-m51-bob" "他ユーザー文書"
            let docNovelInFolder = withDocumentSummary (\ sm -> sm { folder = Just fpA, lifecycle = DocActive False }) docNovel
                docTrashInFolder = withDocumentSummary (\ sm -> sm { folder = Just fpD, lifecycle = DocTrashed sampleLaterUtcTime }) docTrash
                summaryMap :: Map.Map DocumentId CachedDocumentSummary
                summaryMap = Map.fromList
                    [ (docRoot.id, CachedDocumentSummary uidAlice (toDocumentSummary docRoot) sampleUtcTime)
                    , (docNovelInFolder.id, CachedDocumentSummary uidAlice (toDocumentSummary docNovelInFolder) sampleUtcTime)
                    , (docTrashInFolder.id, CachedDocumentSummary uidAlice (toDocumentSummary docTrashInFolder) sampleUtcTime)
                    , (docBob.id, CachedDocumentSummary uidBob (toDocumentSummary docBob) sampleUtcTime)
                    ]
                activeFolders :: FolderListResponse
                activeFolders = collectFolderListFromSummaries uidAlice StatusActive summaryMap
                trashedFolders :: FolderListResponse
                trashedFolders = collectFolderListFromSummaries uidAlice StatusTrashed summaryMap
                allFoldersRes :: FolderListResponse
                allFoldersRes = collectFolderListFromSummaries uidAlice StatusAll summaryMap
            nonNegativeIntValue activeFolders.rootCount `shouldBe` 1
            nonNegativeIntValue activeFolders.totalCount `shouldBe` 2
            activeFolders.folderCounts `shouldBe` [FolderCountEntry fpA (clampNonNegativeInt 1)]
            nonNegativeIntValue trashedFolders.rootCount `shouldBe` 0
            nonNegativeIntValue trashedFolders.totalCount `shouldBe` 1
            trashedFolders.folderCounts `shouldBe` [FolderCountEntry fpD (clampNonNegativeInt 1)]
            nonNegativeIntValue allFoldersRes.totalCount `shouldBe` 3

        it "preserves folder tree subtree count invariants across arbitrary folder entries (QuickCheck)" $
            property $
                forAll (listOf (elements ["a", "a/b", "a/b/c", "x/y", "x/z", "root1"])) $ \ rawPaths ->
                    let grouped :: Map.Map FolderPath Int
                        grouped = foldr
                            (\ raw acc -> case mkFolderPath raw of
                                Right fp -> Map.insertWith (+) fp 1 acc
                                Left _   -> acc
                            )
                            Map.empty
                            rawPaths
                        entriesList :: [FolderCountEntry]
                        entriesList = [FolderCountEntry fp (clampNonNegativeInt cnt) | (fp, cnt) <- Map.toAscList grouped]
                        rootCnt :: Int
                        rootCnt = 2
                        totalCnt :: Int
                        totalCnt = rootCnt + sum (map (nonNegativeIntValue . (.count)) entriesList)
                        resp :: FolderListResponse
                        resp = FolderListResponse entriesList (clampNonNegativeInt rootCnt) (clampNonNegativeInt totalCnt)
                        roots :: [FolderTreeNode]
                        roots = buildFolderTree resp
                        checkNode :: FolderTreeNode -> Bool
                        checkNode n =
                            n.subtreeCount >= n.directCount
                                && n.subtreeCount == n.directCount + sum (map (.subtreeCount) n.children)
                                && all checkNode n.children
                    in  all checkNode roots && sum (map (.subtreeCount) roots) + rootCnt == totalCnt

        it "builds duplicate document title and CreateDocumentRequest with isPinned = False and QuickCheck length bound" $ do
            let untitled :: Text
                untitled = jaMessages.organizeUi.duplicateUntitledLabel
                suffix :: Text
                suffix = jaMessages.organizeUi.duplicateTitleSuffix
            toText (buildDuplicateTitle untitled suffix emptyDocumentTitle)
                `shouldBe` untitled
            sampleTitle <- expectRight (mkDocumentTitle "第一章")
            toText (buildDuplicateTitle untitled suffix sampleTitle)
                `shouldBe` ("第一章" <> suffix)
            fp <- expectRight (mkFolderPath "novel/ch1")
            tagA <- expectRight (mkTag "草稿")
            docSrc <- mkSampleDocument "doc-dup-src" "元文書"
            let pinnedSrc :: Document
                pinnedSrc = withDocumentSummary
                    (\ sm -> sm
                        { format    = FormatPlainText
                        , folder    = Just fp
                        , tags      = expectPureTagSet tagA
                        , lifecycle = DocActive True
                        })
                    (withDocBody (DocumentBody "# 元本文") docSrc)
            dupReq <- expectRight (buildDuplicateDocumentRequest untitled suffix pinnedSrc)
            toText dupReq.title `shouldBe` ("元文書" <> suffix)
            dupReq.body `shouldBe` DocumentBody "# 元本文"
            dupReq.format `shouldBe` FormatPlainText
            dupReq.folder `shouldBe` Just fp
            dupReq.tags `shouldBe` expectPureTagSet tagA
            dupReq.isPinned `shouldBe` False

        it "bounds buildDuplicateTitle length to maxDocumentTitleLength (QuickCheck)" $
            property $
                forAll (listOf (elements ['a', 'あ', '漢', '1', ' '])) $ \ chars ->
                    let raw :: Text
                        raw = Txt.take maxDocumentTitleLength (Txt.pack chars)
                    in  case mkDocumentTitle raw of
                            Left _ -> True
                            Right validTitle ->
                                let dupTitle = buildDuplicateTitle "無題" " (コピー)" validTitle
                                in  Txt.length (toText dupTitle) <= maxDocumentTitleLength

        it "builds PUT /api/documents/{id}/pin and status-aware GET /api/folders requests, sorts pinned-first across all 6 orders, and handles root/pinned offline sync" $ do
            docId <- expectRight (mkDocumentId "doc-pin-api")
            csrf <- mkSampleCsrfToken
            let pinReq :: HttpRequest
                pinReq = buildSetDocumentPinnedRequest (mkApiBaseUrl "/notes") csrf docId True
            pinReq.method `shouldBe` MethodPut
            pinReq.url `shouldBe` "/notes/api/documents/doc-pin-api/pin"
            pinReq.headers `shouldContain` [(csrfHeaderName, toText csrf)]
            pinReq.body `shouldBe` Just "{\"is_pinned\":true}"

            doc1 <- mkSampleDocument "doc-sort-1" "AAA"
            doc2 <- mkSampleDocument "doc-sort-2" "ZZZ"
            let sUnpinned :: DocumentSummary
                sUnpinned = toDocumentSummary doc1
                sPinned :: DocumentSummary
                sPinned = (toDocumentSummary doc2) { lifecycle = DocActive True }
            pinRef <- newIORef Nothing
            let pinClient :: ApiClient
                pinClient = ApiClient
                    { baseUrl        = defaultApiBaseUrl
                    , transport      = recordingTransport pinRef (Right (mkHttpResponse 200 (encodeStrict sPinned)))
                    , expectedUserId = Nothing
                    , etagCache      = Nothing
                    }
            ePinResp <- setDocumentPinned pinClient csrf doc2.id True
            ePinResp `shouldBe` Right sPinned
            fmap (.url) <$> readIORef pinRef `shouldReturn` Just "/api/documents/doc-sort-2/pin"

            (buildListFoldersRequestWithStatus defaultApiBaseUrl StatusActive).url `shouldBe` "/api/folders"
            (buildListFoldersRequestWithStatus defaultApiBaseUrl StatusTrashed).url `shouldBe` "/api/folders?status=trashed"
            (buildListFoldersRequestWithStatus defaultApiBaseUrl StatusAll).url `shouldBe` "/api/folders?status=all"

            let allOrders :: [DocumentSortOrder]
                allOrders = [SortUpdatedDesc, SortUpdatedAsc, SortCreatedDesc, SortCreatedAsc, SortTitleAsc, SortTitleDesc, SortDeletedDesc, SortDeletedAsc]
            forM_ allOrders $ \ ord ->
                map (.id) (sortDocumentSummaries ord [sUnpinned, sPinned]) `shouldBe` [sPinned.id, sUnpinned.id]

            -- Offline filtering supports FolderFilterRoot (unfoldered only)
            uid <- mkSampleUserId "user-alice"
            fpWork <- expectRight (mkFolderPath "work")
            let docInFolder :: Document
                docInFolder = withDocumentSummary (\ sm -> sm { folder = Just fpWork, lifecycle = DocActive False }) doc2
                cachedDocs :: [CachedDocument]
                cachedDocs = [CachedDocument uid doc1 sampleUtcTime, CachedDocument uid docInFolder sampleUtcTime]
                cachedSums :: [CachedDocumentSummary]
                cachedSums = map toCachedDocumentSummary cachedDocs
            map (.id) (filterCachedDocumentsByFilter uid (mkOfflineTestFilter StatusActive "" Nothing FolderFilterRoot SortUpdatedDesc) cachedDocs)
                `shouldBe` [doc1.id]
            map (.id) (filterCachedSummariesByFilter uid (mkOfflineTestFilter StatusActive "" Nothing FolderFilterRoot SortUpdatedDesc) cachedSums)
                `shouldBe` [doc1.id]

            -- PendingSyncSave & BaseMetadataSnapshot JSON backward compatibility + TabDocPinned roundtrip
            let legacyPendingJson :: Text
                legacyPendingJson =
                    "{\"ok\":true,\"items\":[{\"docId\":\"doc-sort-1\",\"ownerId\":\"user-alice\",\"title\":\"AAA\","
                        <> "\"body\":\"b\",\"format\":\"markdown\",\"folder\":null,\"tags\":[],"
                        <> "\"baseRevision\":1,\"baseUpdatedAt\":null,\"baseMetadata\":{\"folder\":null,\"tags\":[]},"
                        <> "\"isLocalCreate\":false,\"queuedAt\":\"2026-11-20T09:30:00Z\"}]}"
            decodedLegacy <- expectRight (decodePendingSyncSaveListJson legacyPendingJson)
            case decodedLegacy of
                [ps] -> do
                    ps.isPinned `shouldBe` Nothing
                    (ps.baseMetadata >>= (.isPinned)) `shouldBe` Nothing
                other -> expectationFailure ("Expected 1 decoded PendingSyncSave, got: " <> show (length other))

            let pinPending :: PendingSyncSave
                pinPending = PendingSyncSave doc1.id uid doc1.title doc1.body FormatMarkdown Nothing emptyTagSet (Just True) initialRevisionNumber Nothing (Just (BaseMetadataSnapshot Nothing emptyTagSet (Just False))) False sampleUtcTime Nothing Nothing
                editWithoutPin :: PendingSyncSave
                editWithoutPin = PendingSyncSave doc1.id uid doc1.title (DocumentBody "edited") FormatMarkdown Nothing emptyTagSet Nothing initialRevisionNumber Nothing Nothing False sampleLaterUtcTime Nothing Nothing
                mergedMap :: Map.Map DocumentId PendingSyncSave
                mergedMap = enqueuePendingSave editWithoutPin (enqueuePendingSave pinPending Map.empty)
            (Map.lookup doc1.id mergedMap >>= (.isPinned)) `shouldBe` Just True
            (buildSyncUpdateRequest pinPending).isPinned `shouldBe` Just True
            (buildSyncCreateRequest pinPending).isPinned `shouldBe` True
            decodePendingSyncSaveListJson ("{\"ok\":true,\"items\":[" <> encodePendingSyncSaveJson pinPending <> "]}")
                `shouldBe` Right [pinPending]

            let tabPinEv :: TabSyncEvent
                tabPinEv = TabDocPinned uid doc1.id True
            decodeTabSyncEventJson (encodeTabSyncEventJson tabPinEv) `shouldBe` Just tabPinEv

        it "orchestrates online/offline pinning, cross-tab TabDocPinned, online/offline duplication, folder tree filter, 3-way merge MetaFieldPinned, and M51 view HTML" $ do
            authBase <- mkAuthenticatedState
            uid <- mkSampleUserId "user-alice"
            fpWork <- expectRight (mkFolderPath "work/notes")
            docA <- mkSampleDocument "doc-m51-a" "文書A"
            docB <- mkSampleDocument "doc-m51-b" "文書B"
            dupServerDoc <- mkSampleDocument "doc-m51-dup" "文書A (コピー)"
            let docBUpdated :: Document
                docBUpdated = withDocumentSummary (\ sm -> sm { folder = Just fpWork, lifecycle = DocActive False, updatedAt = sampleLaterUtcTime }) docB
                pinnedSummaryA :: DocumentSummary
                pinnedSummaryA = (toDocumentSummary docA) { lifecycle = DocActive True }
            broadcastRef <- newIORef ([] :: [TabSyncEvent])
            (envBase, reqRef, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodPut, "/api/documents/doc-m51-a/pin") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict pinnedSummaryA)))
                    (MethodPost, "/api/documents") ->
                        pure (Right (mkHttpResponse 201 (encodeStrict dupServerDoc)))
                    (MethodGet, "/api/documents/doc-m51-b") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docBUpdated)))
                    (MethodGet, "/api/tags") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url)
                        | "/api/folders" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (FolderListResponse [FolderCountEntry fpWork (clampNonNegativeInt 1)] (clampNonNegativeInt 1) (clampNonNegativeInt 2)))))
                        | "/api/documents" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [toDocumentSummary docA] 1))))
                        | otherwise ->
                            pure (Left ("unexpected GET: " <> url))
                    _ ->
                        pure (Left ("unexpected request: " <> req.url))
            let env :: ClientEnv
                env = envBase
                    { offlineStore = envBase.offlineStore
                        { broadcastTabEvent = \ ev -> modifyIORef' broadcastRef (<> [ev])
                        , getCachedDocument = \ _ did ->
                            if did == docBUpdated.id
                                then pure (Right (Just (CachedDocument uid docBUpdated sampleLaterUtcTime)))
                                else pure (Right Nothing)
                        }
                    }
                stInitial :: ClientState
                stInitial = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft docA (withDraftBody (DocumentBody "編集中ドラフト") (draftFromDocument docA))
                    $ withWs
                        (\ ws -> ws
                            { list     = ws.list
                                { documentSummaries = [toDocumentSummary docBUpdated, toDocumentSummary docA]
                                , totalDocuments    = 2
                                }
                            , organize = ws.organize
                                { folderCountsResponse = FolderListResponse [FolderCountEntry fpWork (clampNonNegativeInt 1)] (clampNonNegativeInt 1) (clampNonNegativeInt 2)
                                , availableFolders     = [fpWork]
                                }
                            , cache    = ws.cache
                                { cachedDocLru       = lruCacheSingleton docA.id (CachedDocument uid docA sampleUtcTime)
                                , cachedDocSummaries = Map.fromList
                                [ (docA.id, toCachedDocumentSummary (CachedDocument uid docA sampleUtcTime))
                                , (docBUpdated.id, toCachedDocumentSummary (CachedDocument uid docBUpdated sampleLaterUtcTime))
                                ]
                                }
                            })
                        authBase

            -- 1. Online TogglePinDocument pins docA, re-sorts to top, preserves dirty draft & revision, broadcasts TabDocPinned
            (stPinned, _) <- runActionQueue env [DocumentsAct (TogglePinDocument docA.id)] stInitial
            fmap (.isPinned) (selectedDocumentMaybe stPinned) `shouldBe` Just True
            fmap (.revision) (selectedDocumentMaybe stPinned) `shouldBe` Just docA.revision
            (activeDraftOrEmpty stPinned).body `shouldBe` DocumentBody "編集中ドラフト"
            isActiveBodyDirty stPinned `shouldBe` True
            wsField (map (.id) . (.list.documentSummaries)) stPinned `shouldBe` Just [docA.id, docBUpdated.id]
            readIORef broadcastRef >>= (`shouldContain` [TabDocPinned uid docA.id True])

            -- 2. Cross-tab TabDocPinned updates pin state without touching dirty draft
            (stUnpinnedTab, _) <- runActionQueue env [OfflineSyncAct (TabEventReceived (TabDocPinned uid docA.id False))] stPinned
            fmap (.isPinned) (selectedDocumentMaybe stUnpinnedTab) `shouldBe` Just False
            (activeDraftOrEmpty stUnpinnedTab).body `shouldBe` DocumentBody "編集中ドラフト"

            -- 3. Offline TogglePinDocument queues isPinned in PendingSyncSave and preserves it across subsequent offline draft save
            let stOfflinePin :: ClientState
                stOfflinePin = withDev (\ d -> d { networkStatus = NetworkOffline }) stUnpinnedTab
            (stOffPinned, _) <- runActionQueue env [DocumentsAct (TogglePinDocument docA.id)] stOfflinePin
            fmap (.isPinned) (selectedDocumentMaybe stOffPinned) `shouldBe` Just True
            wsOffPinned <- expectWorkspace stOffPinned
            (Map.lookup docA.id wsOffPinned.sync.pendingSaves >>= (.isPinned)) `shouldBe` Just True
            (stOffSavedAfterPin, _) <- runActionQueue env [DocumentsAct SaveCurrentDocument] stOffPinned
            wsOffSavedAfterPin <- expectWorkspace stOffSavedAfterPin
            (Map.lookup docA.id wsOffSavedAfterPin.sync.pendingSaves >>= (.isPinned)) `shouldBe` Just True

            -- Offline pin for non-LRU doc loads from IndexedDB via OfflinePinSourceLoaded
            (stOffPinnedB, _) <- runActionQueue env [DocumentsAct (TogglePinDocument docBUpdated.id)] stOfflinePin
            wsOffPinnedB <- expectWorkspace stOffPinnedB
            (Map.lookup docBUpdated.id wsOffPinnedB.sync.pendingSaves >>= (.isPinned)) `shouldBe` Just True

            -- 4. DuplicateDocument guards dirty draft, then creates online duplicate (and offline local-* duplicate)
            (stDupGuarded, _) <- runActionQueue env [DocumentsAct (DuplicateDocument docA.id)] stPinned
            pendingNavigationMaybe stDupGuarded `shouldBe` Just (NavDuplicateDocument docA.id)

            let stCleanA :: ClientState
                stCleanA = mapActiveEditor (\ ed -> ed { draft = draftFromDocument ed.selectedDoc, bodyDirty = False }) stPinned
            writeIORef reqRef []
            (stDupOnline, _) <- runActionQueue env [DocumentsAct (DuplicateDocument docA.id)] stCleanA
            selectedDocId stDupOnline `shouldBe` Just dupServerDoc.id
            statusNoticeMessage stDupOnline `shouldBe` Just jaMessages.organizeUi.noticeDocumentDuplicated

            let stCleanOffline :: ClientState
                stCleanOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) stCleanA
            (stDupOffline, _) <- runActionQueue env [DocumentsAct (DuplicateDocument docBUpdated.id)] stCleanOffline
            case selectedDocumentMaybe stDupOffline of
                Just localDup -> do
                    isLocalDocumentId localDup.id `shouldBe` True
                    localDup.isPinned `shouldBe` False
                    localDup.folder `shouldBe` Just fpWork
                Nothing -> expectationFailure "Expected offline duplicate document"

            -- 5. Folder tree selection (FolderSelectRoot) sends unfoldered=true & counts in activeDetailFilterCount
            writeIORef reqRef []
            (stRootFilter, _) <- runActionQueue env [DocumentsAct (SelectFilterFolder FolderSelectRoot)] stCleanA
            wsRootFilter <- expectWorkspace stRootFilter
            wsRootFilter.list.filterState.folderSelection `shouldBe` FolderSelectRoot
            selectedFolderPath wsRootFilter.list.filterState `shouldBe` Nothing
            activeDetailFilterCount wsRootFilter.list.filterState `shouldBe` 1
            reqsRoot <- readIORef reqRef
            any (\ r -> r.method == MethodGet && Txt.isInfixOf "unfoldered=true" r.url) reqsRoot `shouldBe` True

            -- Switching to StatusTrashed reloads folders with ?status=trashed
            writeIORef reqRef []
            (stTrashedTab, _) <- runActionQueue env [DocumentsAct (RequestStatusFilter StatusTrashed)] stCleanA
            wsField (.list.filterState.status) stTrashedTab `shouldBe` Just StatusTrashed
            reqsTrash <- readIORef reqRef
            any (\ r -> r.method == MethodGet && r.url == "/api/folders?status=trashed") reqsTrash `shouldBe` True

            -- ToggleFolderTreeExpand toggles collapsedFolders
            (stCollapsed, _) <- runActionQueue env [DocumentsAct (ToggleFolderTreeExpand fpWork)] stCleanA
            wsField (Set.member fpWork . (.organize.collapsedFolders)) stCollapsed `shouldBe` Just True

            -- 6. Command Palette commands & Quick Switcher pinned prioritization
            let cmdsActive :: [QuickCommandCandidate ClientAction]
                cmdsActive = buildPaletteCommands jaMessages stCleanA
                cmdsNoDoc :: [QuickCommandCandidate ClientAction]
                cmdsNoDoc = buildPaletteCommands jaMessages (withWs (\ ws -> ws { editor = ws.editor { activeEditor = Nothing } }) stCleanA)
            any (\ c -> c.key == PalKeyApp AppCmdTogglePinDocument && not c.isDisabled) cmdsActive `shouldBe` True
            any (\ c -> c.key == PalKeyApp AppCmdDuplicateDocument && not c.isDisabled) cmdsActive `shouldBe` True
            any (\ c -> c.key == PalKeyApp AppCmdTogglePinDocument && c.isDisabled) cmdsNoDoc `shouldBe` True
            any (\ c -> c.key == PalKeyApp AppCmdDuplicateDocument && c.isDisabled) cmdsNoDoc `shouldBe` True

            -- Quick Switcher pinned tie-breaker: pinned beats newer unpinned, while MRU still beats non-MRU pinned
            docMru <- mkSampleDocument "doc-m51-mru" "文書C"
            let sOldPinned :: DocumentSummary
                sOldPinned = (toDocumentSummary docA) { folder = Nothing, tags = emptyTagSet, lifecycle = DocActive True, updatedAt = sampleUtcTime }
                sNewUnpinned :: DocumentSummary
                sNewUnpinned = (toDocumentSummary docBUpdated) { folder = Nothing, tags = emptyTagSet, lifecycle = DocActive False, updatedAt = sampleLaterUtcTime }
                sMruUnpinned :: DocumentSummary
                sMruUnpinned = (toDocumentSummary docMru) { folder = Nothing, tags = emptyTagSet, lifecycle = DocActive False, updatedAt = sampleUtcTime }
                rankedNoMru :: [QuickDocCandidate]
                rankedNoMru = rankQuickDocCandidates "" jaMessages.untitledDocument [] Nothing Set.empty [sNewUnpinned, sOldPinned]
                rankedWithMru :: [QuickDocCandidate]
                rankedWithMru = rankQuickDocCandidates "" jaMessages.untitledDocument [sMruUnpinned.id] Nothing Set.empty [sNewUnpinned, sOldPinned, sMruUnpinned]
            map (\ c -> c.summary.id) rankedNoMru `shouldBe` [sOldPinned.id, sNewUnpinned.id]
            map (\ c -> c.summary.id) rankedWithMru `shouldBe` [sMruUnpinned.id, sOldPinned.id, sNewUnpinned.id]

            -- FoldersLoaded stale-status guard ignores responses for non-active status tabs
            let wrongStatusResp :: FolderListResponse
                wrongStatusResp = FolderListResponse [] (clampNonNegativeInt 99) (clampNonNegativeInt 99)
            (stAfterStaleFolders, _) <- runActionQueue env [DocumentsAct (FoldersLoaded stCleanA.device.authSessionSeq StatusTrashed (Right wrongStatusResp))] stCleanA
            wsField (.organize.folderCountsResponse) stAfterStaleFolders `shouldBe` wsField (.organize.folderCountsResponse) stCleanA

            -- 7. 3-way merge MetaFieldPinned auto-choice (including missing/legacy baseMetadata), SelectAllMergeChoices, 409 retry, and view rendering
            revId1 <- expectRight (mkRevisionId "rev-m51-merge")
            hash1 <- expectRight (mkContentHash (Txt.replicate 64 "a"))
            let baseDet :: RevisionDetail
                baseDet = RevisionDetail
                    (RevisionSummary revId1 docA.id initialRevisionNumber Nothing docA.title FormatMarkdown hash1 sampleUtcTime Nothing Nothing zeroNonNegativeInt zeroNonNegativeInt)
                    docA.body
                    (UnifiedDiff "")
                localPinPs :: PendingSyncSave
                localPinPs = PendingSyncSave docA.id uid docA.title docA.body FormatMarkdown Nothing emptyTagSet (Just True) initialRevisionNumber Nothing (Just (BaseMetadataSnapshot Nothing emptyTagSet (Just False))) False sampleUtcTime Nothing Nothing
                localPinNoBaseMeta :: PendingSyncSave
                localPinNoBaseMeta = PendingSyncSave docA.id uid docA.title docA.body FormatMarkdown Nothing emptyTagSet (Just True) initialRevisionNumber Nothing Nothing False sampleUtcTime Nothing Nothing
                localPinLegacyBaseMeta :: PendingSyncSave
                localPinLegacyBaseMeta = PendingSyncSave docA.id uid docA.title docA.body FormatMarkdown Nothing emptyTagSet (Just True) initialRevisionNumber Nothing (Just (BaseMetadataSnapshot Nothing emptyTagSet Nothing)) False sampleUtcTime Nothing Nothing
                srvUnpinned :: Document
                srvUnpinned = withDocumentSummary (\ sm -> sm { format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, lifecycle = DocActive False, revision = nextRevisionNumber initialRevisionNumber, updatedAt = sampleLaterUtcTime }) docA
                pinAutoChoices :: Map.Map MetadataField MetadataChoice
                pinAutoChoices = initialMergeMetadataChoices baseDet localPinPs srvUnpinned
            Map.lookup MetaFieldPinned pinAutoChoices `shouldBe` Just MetaChooseOurs
            Map.lookup MetaFieldPinned (initialMergeMetadataChoices baseDet localPinNoBaseMeta srvUnpinned) `shouldBe` Just MetaChooseOurs
            Map.lookup MetaFieldPinned (initialMergeMetadataChoices baseDet localPinLegacyBaseMeta srvUnpinned) `shouldBe` Just MetaChooseOurs
            -- mergeBaseMetadata backfills missing isPinned from newer snapshot while keeping earliest folder/tags
            mergeBaseMetadata
                (Just (BaseMetadataSnapshot (Just fpWork) emptyTagSet Nothing))
                (Just (BaseMetadataSnapshot Nothing emptyTagSet (Just False)))
                `shouldBe` Just (BaseMetadataSnapshot (Just fpWork) emptyTagSet (Just False))
            let mergeSess :: MergeSession
                mergeSess = MergeSession
                    { docId                 = docA.id
                    , baseRevision          = initialRevisionNumber
                    , baseTitle             = docA.title
                    , baseFormat            = FormatMarkdown
                    , serverDocument        = srvUnpinned
                    , localSave             = localPinPs
                    , baseBody              = docA.body
                    , mergeOutcome          = MergeOutcome [MergeClean ["ok\n"]]
                    , choices               = Map.empty
                    , metadataChoices       = pinAutoChoices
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
                (_, _, _, _, resolvedPinOurs) = resolveMergeMetadata mergeSess
                (_, _, _, _, resolvedPinTheirs) = resolveMergeMetadata (mergeSess { metadataChoices = Map.insert MetaFieldPinned MetaChooseTheirs pinAutoChoices })
            resolvedPinOurs `shouldBe` Just True
            resolvedPinTheirs `shouldBe` Just False

            -- SelectAllMergeChoices ChooseTheirs / ChooseOurs updates MetaFieldPinned
            let stWithMerge :: ClientState
                stWithMerge = withWs (\ ws -> ws { ui = ws.ui { activeModal = Just (ModalConflictMerge (MergeReady mergeSess)) } }) stCleanA
            (stAllTheirs, _) <- runActionQueue env [DraftCenterMergeAct (SelectAllMergeChoices ChooseTheirs)] stWithMerge
            case conflictMergeMaybe stAllTheirs of
                Just (MergeReady msT) -> Map.lookup MetaFieldPinned msT.metadataChoices `shouldBe` Just MetaChooseTheirs
                _ -> expectationFailure "Expected MergeReady after SelectAllMergeChoices ChooseTheirs"
            (stAllOurs, _) <- runActionQueue env [DraftCenterMergeAct (SelectAllMergeChoices ChooseOurs)] stAllTheirs
            case conflictMergeMaybe stAllOurs of
                Just (MergeReady msO) -> Map.lookup MetaFieldPinned msO.metadataChoices `shouldBe` Just MetaChooseOurs
                _ -> expectationFailure "Expected MergeReady after SelectAllMergeChoices ChooseOurs"

            -- ConflictMergeSaved 409 retry preserves resolved isPinned on reload
            let srvRev3 :: Document
                srvRev3 = withDocumentSummary (\ sm -> sm { format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, lifecycle = DocActive False, revision = nextRevisionNumber srvUnpinned.revision, updatedAt = sampleLaterUtcTime }) docA
            (envRetry409, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodGet, "/api/documents/doc-m51-a") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict srvRev3)))
                    _ -> pure (Left ("unexpected: " <> req.url))
            let conflict409Err :: ApiClientError
                conflict409Err = ClientApiError 409 (mkApiError ErrConflict "conflict" Nothing)
            (stReloadedMerge, _) <- runActionQueue envRetry409
                [DraftCenterMergeAct (ConflictMergeSaved stWithMerge.device.authSessionSeq docA.id (Left conflict409Err))]
                stWithMerge
            case conflictMergeMaybe stReloadedMerge of
                Just (MergeReady msReload) -> msReload.localSave.isPinned `shouldBe` Just True
                _ -> expectationFailure "Expected MergeReady after 409 conflict merge reload"

            -- 8. View HTML renders folder tree when expanded (no double colon, accurate includeSubfolders=False count), pinned row styling + pin icon button (without redundant badge), sibling row quick actions, toolbar pin/dup, and merge MetaFieldPinned
            let stCleanAExpanded :: ClientState
                stCleanAExpanded = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just True } }) stCleanA
                viewHtml :: Text
                viewHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCleanAExpanded (viewClient jaMessages stCleanAExpanded)))
            viewHtml `shouldSatisfy` Txt.isInfixOf "role=\"tree\""
            viewHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.filterRootUnfoldered
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-item-pinned"
            viewHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-pin-badge"
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-pin-btn-active"
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-btn"
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-actions-active"
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-toolbar-pin-btn"
            viewHtml `shouldSatisfy` Txt.isInfixOf "tt-toolbar-dup-btn"
            viewHtml `shouldNotSatisfy` Txt.isInfixOf ": : "
            let stDirectOnly :: ClientState
                stDirectOnly = withWs (\ ws -> ws { list = ws.list { filterState = ws.list.filterState { includeSubfolders = False } } }) stCleanAExpanded
                directHtml :: Text
                directHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDirectOnly (viewClient jaMessages stDirectOnly)))
            -- Synthetic parent folder "work" has directCount=0, subtreeCount=1; with includeSubfolders=False it displays 0
            directHtml `shouldSatisfy` Txt.isInfixOf "data-folder-path=\"work\""
            directHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-folder-tree-label\">work</span><span class=\"tt-folder-tree-count\">0</span>"
            let mergeHtml :: Text
                mergeHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stWithMerge (viewClient jaMessages stWithMerge)))
            mergeHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.mergeMetaPinnedLabel

            -- 9. Regression tests for review findings (C2, C3, M1, M4, m3):
            -- (m3) buildDuplicateTitle stays within maxDocumentTitleLength even with oversized copySuffix
            let hugeSuffix :: Text
                hugeSuffix = Txt.replicate (maxDocumentTitleLength + 20) "X"
            Txt.length (toText (buildDuplicateTitle "無題" hugeSuffix docA.title)) `shouldSatisfy` (<= maxDocumentTitleLength)

            -- (C3) Online DocumentPinToggled updates IndexedDB cached_docs for non-LRU doc and broadcasts TabPendingUpdated
            diskCachedRef <- newIORef ([] :: [CachedDocument])
            c3BroadcastRef <- newIORef ([] :: [TabSyncEvent])
            let envC3 :: ClientEnv
                envC3 = env
                    { offlineStore = env.offlineStore
                        { getCachedDocument = \ _ did ->
                            if did == docA.id
                                then pure (Right (Just (CachedDocument uid docA sampleUtcTime)))
                                else pure (Right Nothing)
                        , putCachedDocument = \ cd -> modifyIORef' diskCachedRef (<> [cd]) >> pure (Right ())
                        , putPendingSave    = \ _ -> pure (Right ())
                        , broadcastTabEvent = \ ev -> modifyIORef' c3BroadcastRef (<> [ev])
                        }
                    }
                stNonLruWithPending :: ClientState
                stNonLruWithPending = withWs
                    (\ ws -> ws
                        { editor = ws.editor { activeEditor = Nothing }
                        , cache  = ws.cache { cachedDocLru = lruCacheEmpty }
                        , sync   = ws.sync { pendingSaves = Map.singleton docA.id localPinPs }
                        })
                    stCleanA
            (_, _) <- runActionQueue envC3 [DocumentsAct (DocumentPinToggled stNonLruWithPending.device.authSessionSeq docA.id True (Right pinnedSummaryA))] stNonLruWithPending
            diskWritten <- readIORef diskCachedRef
            any (\ cd -> cd.document.id == docA.id && cd.document.isPinned) diskWritten `shouldBe` True
            c3Events <- readIORef c3BroadcastRef
            c3Events `shouldContain` [TabDocPinned uid docA.id True]
            c3Events `shouldContain` [TabPendingUpdated uid]

            -- (M1) Offline TogglePinDocument rolls back pin & sort order on IndexedDB QuotaExceededError
            let envPinFail :: ClientEnv
                envPinFail = env
                    { offlineStore = env.offlineStore
                        { putPendingSave = \ _ -> pure (Left "QuotaExceededError")
                        }
                    }
            (stPinRolledBack, _) <- runActionQueue envPinFail [DocumentsAct (TogglePinDocument docA.id)] stOfflinePin
            fmap (.isPinned) (selectedDocumentMaybe stPinRolledBack) `shouldBe` Just False
            wsPinRolledBack <- expectWorkspace stPinRolledBack
            Map.member docA.id wsPinRolledBack.sync.pendingSaves `shouldBe` False
            map (.id) wsPinRolledBack.list.documentSummaries `shouldBe` [docBUpdated.id, docA.id]
            stPinRolledBack.device.lastError `shouldSatisfy` isJust

            -- (C2) ConfirmSaveAndNavigate with NavDuplicateDocument on dirty local-* promotes ID and duplicates without GET /api/documents/local-*
            localDirtyId <- expectRight (mkLocalDocumentId sampleUtcTime 77)
            let localDirtyDoc :: Document
                localDirtyDoc = Document (DocumentSummary localDirtyId docA.title FormatMarkdown Nothing emptyTagSet (DocActive False) initialRevisionNumber sampleUtcTime sampleUtcTime) (DocumentBody "ローカル初稿")
                promotedServerDoc :: Document
                promotedServerDoc = Document (DocumentSummary docA.id docA.title FormatMarkdown Nothing emptyTagSet (DocActive False) initialRevisionNumber sampleUtcTime sampleLaterUtcTime) (DocumentBody "ローカル保存済み本文")
            postCountRef <- newIORef (0 :: Int)
            (envC2, c2ReqRef, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodPost, "/api/documents") -> do
                        cnt <- readIORef postCountRef
                        writeIORef postCountRef (cnt + 1)
                        pure (Right (mkHttpResponse 201 (encodeStrict (if cnt == 0 then promotedServerDoc else dupServerDoc))))
                    (MethodGet, "/api/tags") ->
                        pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                    (MethodGet, url)
                        | "/api/folders" `Txt.isPrefixOf` url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise ->
                            pure (Left ("unexpected GET: " <> url))
                    _ -> pure (Left ("unexpected: " <> req.url))
            let stLocalDirty :: ClientState
                stLocalDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withEditorDocAndDraft localDirtyDoc (withDraftBody (DocumentBody "ローカル保存済み本文") (draftFromDocument localDirtyDoc))
                    $ withWs
                        (\ ws -> ws
                            { list = ws.list
                                { documentSummaries = [toDocumentSummary localDirtyDoc]
                                , totalDocuments    = 1
                                }
                            })
                        authBase
            (stLocalDupModal, _) <- runActionQueue envC2 [DocumentsAct (DuplicateDocument localDirtyId)] stLocalDirty
            pendingNavigationMaybe stLocalDupModal `shouldBe` Just (NavDuplicateDocument localDirtyId)
            (stAfterSaveAndDup, _) <- runActionQueue envC2 [DocumentsAct ConfirmSaveAndNavigate] stLocalDupModal
            selectedDocId stAfterSaveAndDup `shouldBe` Just dupServerDoc.id
            c2Reqs <- readIORef c2ReqRef
            any (\ r -> Txt.isInfixOf "local-" r.url) c2Reqs `shouldBe` False

            -- (M4) Offline duplication overlays newer pendingSaves edits onto cached document
            let editedPendingB :: PendingSyncSave
                editedPendingB = PendingSyncSave docBUpdated.id uid docBUpdated.title (DocumentBody "未同期の最新本文") docBUpdated.format (Just fpWork) emptyTagSet Nothing docBUpdated.revision (Just docBUpdated.updatedAt) Nothing False sampleLaterUtcTime Nothing Nothing
                stOffOverlay :: ClientState
                stOffOverlay = withWs
                    (\ ws -> ws
                        { cache = ws.cache
                            { cachedDocLru = lruCacheSingleton docBUpdated.id (CachedDocument uid docBUpdated sampleLaterUtcTime)
                            }
                        , sync  = ws.sync { pendingSaves = Map.singleton docBUpdated.id editedPendingB }
                        })
                    stCleanOffline
            (stDupOverlay, _) <- runActionQueue env [DocumentsAct (DuplicateDocument docBUpdated.id)] stOffOverlay
            fmap (.body) (selectedDocumentMaybe stDupOverlay) `shouldBe` Just (DocumentBody "未同期の最新本文")

            -- Pure applyDocumentPinned check
            let purePinned :: ClientState
                purePinned = applyDocumentPinned jaMessages docA.id (Right pinnedSummaryA) stInitial
            fmap (.isPinned) (selectedDocumentMaybe purePinned) `shouldBe` Just True


    describe "M60 sidebar pin icon, deduplicated pin indicator, and document row action menu" $ do
        it "omits redundant pin badge, renders direct pin icon only for pinned rows left of menu icon, and keeps Quick Switcher badge" $ do
            stAuth <- mkAuthenticatedState
            docPinnedBase <- mkSampleDocument "doc-m60-pinned" "ピン留め文書"
            docUnpinned   <- mkSampleDocument "doc-m60-plain"  "通常文書"
            let docPinned :: Document
                docPinned = withDocumentSummary (\ sm -> sm { lifecycle = DocActive True }) docPinnedBase
                stOnlyUnpinned :: ClientState
                stOnlyUnpinned = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary docUnpinned]
                            , totalDocuments    = 1
                            }
                        })
                    stAuth
                unpinnedHtml :: Text
                unpinnedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOnlyUnpinned (viewClient jaMessages stOnlyUnpinned)))
            -- Unpinned row: no pin badge, no direct pin icon button, only "..." menu icon button
            unpinnedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-pin-badge"
            unpinnedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-pin-btn"
            unpinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-item-active-row"
            unpinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-btn"
            unpinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-icon-more"
            unpinnedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-panel"

            let stOnlyPinned :: ClientState
                stOnlyPinned = withEditorDoc docPinned
                    $ withWs
                        (\ ws -> ws
                            { list = ws.list
                                { documentSummaries = [toDocumentSummary docPinned]
                                , totalDocuments    = 1
                                }
                            })
                        stAuth
                pinnedHtml :: Text
                pinnedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOnlyPinned (viewClient jaMessages stOnlyPinned)))
            -- Pinned row: left accent class, NO redundant pin badge, direct pin toggle SVG button placed BEFORE menu trigger
            pinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-item-pinned"
            pinnedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-pin-badge"
            pinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-pin-btn-active"
            pinnedHtml `shouldSatisfy` Txt.isInfixOf "tt-icon-pin-filled"
            let (beforePin, afterPin) = Txt.breakOn "tt-doc-pin-btn-active" pinnedHtml
            Txt.null afterPin `shouldBe` False
            beforePin `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-btn"
            afterPin `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-btn"
            -- Editor toolbar pin button also includes inline SVG pin icon alongside label
            let (_, afterToolbarPin) = Txt.breakOn "tt-toolbar-pin-btn" pinnedHtml
            Txt.take 400 afterToolbarPin `shouldSatisfy` Txt.isInfixOf "tt-icon-pin-filled"

            -- Quick Switcher preserves the pinned badge (with inline SVG pin icon) since it has no row toggle button
            let stQuick :: ClientState
                stQuick = withWs
                    (\ ws -> ws
                        { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                        , tools = ws.tools
                            { quickPalette = ws.tools.quickPalette
                            { paletteMode = PaletteModeQuickSwitcher
                            }
                            }
                        })
                    stOnlyPinned
                quickHtml :: Text
                quickHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stQuick (viewClient jaMessages stQuick)))
            quickHtml `shouldSatisfy` Txt.isInfixOf "tt-palette-badge-pinned"
            quickHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.badgePinned
            let (_, afterQuickBadge) = Txt.breakOn "tt-palette-badge-pinned" quickHtml
            Txt.take 320 afterQuickBadge `shouldSatisfy` Txt.isInfixOf "tt-icon-pin-filled"

        it "toggles row action menu exclusively, opens upward only when >=2 rows sit above, omits aria-pressed on menuitem, and auto-closes cleanly" $ do
            stAuth <- mkAuthenticatedState
            doc1 <- mkSampleDocument "doc-m60-1" "文書1"
            doc2 <- mkSampleDocument "doc-m60-2" "文書2"
            doc3 <- mkSampleDocument "doc-m60-3" "文書3"
            doc4 <- mkSampleDocument "doc-m60-4" "文書4"
            (env, _, _) <- mkMockClientEnv $ \ req ->
                case (req.method, req.url) of
                    (MethodPut, "/api/documents/doc-m60-3/pin") ->
                        let pinned3 :: DocumentSummary
                            pinned3 = (toDocumentSummary doc3) { lifecycle = DocActive True }
                        in  pure (Right (mkHttpResponse 200 (encodeStrict pinned3)))
                    (MethodPost, "/api/documents") ->
                        pure (Right (mkHttpResponse 201 (encodeStrict doc4)))
                    (MethodGet, _) ->
                        pure (Right (mkHttpResponse 200 (encodeStrict doc3)))
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
            let stOne :: ClientState
                stOne = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary doc1]
                            , totalDocuments    = 1
                            }
                        })
                    stAuth
                stTwo :: ClientState
                stTwo = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary doc1, toDocumentSummary doc2]
                            , totalDocuments    = 2
                            }
                        })
                    stAuth
                stThree :: ClientState
                stThree = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary doc1, toDocumentSummary doc2, toDocumentSummary doc3]
                            , totalDocuments    = 3
                            }
                        })
                    stAuth
                stFour :: ClientState
                stFour = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [toDocumentSummary doc1, toDocumentSummary doc2, toDocumentSummary doc3, toDocumentSummary doc4]
                            , totalDocuments    = 4
                            }
                        })
                    stAuth

            -- 1-item list: opens downward (no tt-doc-row-menu-up) and menuitem omits WAI-ARIA-disallowed aria-pressed
            (stOneOpen, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc1.id)] stOne
            openDocRowMenuMaybe stOneOpen `shouldBe` Just doc1.id
            let oneOpenHtml :: Text
                oneOpenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOneOpen (viewClient jaMessages stOneOpen)))
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-item-menu-open"
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-panel tt-doc-row-menu-open"
            oneOpenHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-backdrop"
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-pin-btn"
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-dup-btn"
            oneOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-icon-duplicate"
            let (_, afterMenuPin) = Txt.breakOn "role=\"menuitem\"" oneOpenHtml
            Txt.takeWhile (/= '>') afterMenuPin `shouldNotSatisfy` Txt.isInfixOf "aria-pressed"

            -- Toggling same row closes menu
            (stOneClosed, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc1.id)] stOneOpen
            openDocRowMenuMaybe stOneClosed `shouldBe` Nothing

            -- Upward fallback boundary: 2-item row 2 -> downward; 3-item row 2 -> downward, row 3 -> upward; 4-item row 2 -> downward, row 3 -> upward
            (stTwoSecond, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc2.id)] stTwo
            let twoSecondHtml :: Text
                twoSecondHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTwoSecond (viewClient jaMessages stTwoSecond)))
            twoSecondHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            (stThreeFirst, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc1.id)] stThree
            let firstOpenHtml :: Text
                firstOpenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stThreeFirst (viewClient jaMessages stThreeFirst)))
            firstOpenHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            (stThreeSecond, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc2.id)] stThreeFirst
            let threeSecondHtml :: Text
                threeSecondHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stThreeSecond (viewClient jaMessages stThreeSecond)))
            threeSecondHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            (stThreeLast, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc3.id)] stThreeSecond
            openDocRowMenuMaybe stThreeLast `shouldBe` Just doc3.id
            let lastOpenHtml :: Text
                lastOpenHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stThreeLast (viewClient jaMessages stThreeLast)))
            lastOpenHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            (stFourSecond, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc2.id)] stFour
            let fourSecondHtml :: Text
                fourSecondHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stFourSecond (viewClient jaMessages stFourSecond)))
            fourSecondHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            (stFourThird, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu doc3.id)] stFourSecond
            let fourThirdHtml :: Text
                fourThirdHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stFourThird (viewClient jaMessages stFourThird)))
            fourThirdHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-row-menu-up"

            -- Executing TogglePinDocument and DuplicateDocument (including PendingBodySynced path) closes openDocRowMenuId
            (stAfterPin, _) <- runActionQueue env [DocumentsAct (TogglePinDocument doc3.id)] stThreeLast
            openDocRowMenuMaybe stAfterPin `shouldBe` Nothing

            (stAfterDup, _) <- runActionQueue env [DocumentsAct (DuplicateDocument doc3.id)] stThreeLast
            openDocRowMenuMaybe stAfterDup `shouldBe` Nothing

            let stPendingDup :: ClientState
                stPendingDup = mapActiveEditor (\ ed -> ed { hasPendingEditorBody = True })
                    $ withEditorDoc doc3 stThreeLast
            (stAfterPendingDup, _) <- runActionQueue env [DocumentsAct (DuplicateDocument doc3.id)] stPendingDup
            openDocRowMenuMaybe stAfterPendingDup `shouldBe` Nothing

            -- ToggleStatsPopover closes openDocRowMenuId and successfully opens the stats popover
            let stSelectedWithMenu :: ClientState
                stSelectedWithMenu = withEditorDoc doc3 stThreeLast
            (stAfterStats, _) <- runActionQueue env [EditorAct ToggleStatsPopover] stSelectedWithMenu
            openDocRowMenuMaybe stAfterStats `shouldBe` Nothing
            isStatsPopoverOpen stAfterStats `shouldBe` True

            -- Trash rows never render active row menu and ToggleDocRowMenu on a trashed doc is cleared by invariant
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleLaterUtcTime) doc1
                stTrash :: ClientState
                stTrash = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState       = withFilterStatus StatusTrashed ws.list.filterState
                            , documentSummaries = [toDocumentSummary trashedDoc]
                            , totalDocuments    = 1
                            }
                        })
                    stAuth
                trashHtml :: Text
                trashHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTrash (viewClient jaMessages stTrash)))
            trashHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-item-trashed"
            trashHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-item-active-row"
            trashHtml `shouldNotSatisfy` Txt.isInfixOf "tt-doc-row-menu-btn"
            (stTrashToggle, _) <- runActionQueue env [DisplayAct (ToggleDocRowMenu trashedDoc.id)] stTrash
            openDocRowMenuMaybe stTrashToggle `shouldBe` Nothing

            -- CloseDocRowMenu, CloseOverflowMenus, ToggleHeaderMenu, ToggleDesktopSidebar, CommandPalette, Trash tab, and disappearing target doc all clear openDocRowMenuId
            (stAfterClose, _) <- runActionQueue env [DisplayAct CloseDocRowMenu] stThreeLast
            openDocRowMenuMaybe stAfterClose `shouldBe` Nothing

            (stAfterOverflowClose, _) <- runActionQueue env [DisplayAct CloseOverflowMenus] stThreeLast
            openDocRowMenuMaybe stAfterOverflowClose `shouldBe` Nothing

            (stAfterHeader, _) <- runActionQueue env [DisplayAct ToggleHeaderMenu] stThreeLast
            openDocRowMenuMaybe stAfterHeader `shouldBe` Nothing

            (stAfterSidebarCollapse, _) <- runActionQueue env [DisplayAct ToggleDesktopSidebar] stThreeLast
            openDocRowMenuMaybe stAfterSidebarCollapse `shouldBe` Nothing

            (stAfterPalette, _) <- runActionQueue env [PaletteAct ToggleCommandPalette] stThreeLast
            openDocRowMenuMaybe stAfterPalette `shouldBe` Nothing

            (stAfterTrashTab, _) <- runActionQueue env [DocumentsAct (RequestStatusFilter StatusTrashed)] stThreeLast
            openDocRowMenuMaybe stAfterTrashTab `shouldBe` Nothing

            -- If the target document disappears from documentSummaries, central invariant closes the orphaned menu
            let stTargetGone :: ClientState
                stTargetGone = withWs (\ ws -> ws { list = ws.list { documentSummaries = [toDocumentSummary doc1] } }) stThreeLast
            (stCleaned, _) <- runActionQueue env [DisplayAct DismissError] stTargetGone
            openDocRowMenuMaybe stCleaned `shouldBe` Nothing


    describe "M61 sidebar filter collapse across all viewports, folder-tree unification, and collapsed active filter summary" $ do
        it "collapses detail filters & folder tree by default on desktop wide, unifies folder filtering onto role=tree without folder <select>, and displays collapsed active filter summary chips" $ do
            stAuth <- mkAuthenticatedState
            doc    <- mkSampleDocument "doc-m61-1" "M61 確認文書"
            fp     <- expectRight (mkFolderPath "work/notes")
            tg     <- expectRight (mkTag "重要")
            let stDesktopDefault :: ClientState
                stDesktopDefault = withDev
                    (\ d -> d
                        { displaySettings   = setDisplayDevice (defaultDeviceLayoutPrefs { layoutDensity = DensityAuto }) defaultDisplaySettings
                        , isNarrowViewport  = False
                        , isCompactViewport = False
                        })
                    $ withWs
                        (\ ws -> ws
                            { list     = ws.list
                                { documentSummaries = [toDocumentSummary doc]
                                , totalDocuments    = 1
                                }
                            , organize = ws.organize
                                { availableTags    = [tg]
                                , availableFolders = [fp]
                                }
                            })
                        stAuth
                desktopCollapsedHtml :: Text
                desktopCollapsedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDesktopDefault (viewClient jaMessages stDesktopDefault)))

            -- Desktop wide defaults to collapsed filters with toggle button visible and tree/selects hidden
            desktopCollapsedHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-btn"
            desktopCollapsedHtml `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"false\""
            desktopCollapsedHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-selects"
            desktopCollapsedHtml `shouldNotSatisfy` Txt.isInfixOf "role=\"tree\""

            -- Expanding on desktop renders tag + sort selects ONLY (no duplicate folder <select>) plus folder hierarchy tree
            let stDesktopExpanded :: ClientState
                stDesktopExpanded = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just True } }) stDesktopDefault
                desktopExpandedHtml :: Text
                desktopExpandedHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDesktopExpanded (viewClient jaMessages stDesktopExpanded)))
            desktopExpandedHtml `shouldSatisfy` Txt.isInfixOf "aria-expanded=\"true\""
            desktopExpandedHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-selects"
            desktopExpandedHtml `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.filterTagLabel <> "\"")
            desktopExpandedHtml `shouldSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.filterSortLabel <> "\"")
            desktopExpandedHtml `shouldNotSatisfy` Txt.isInfixOf ("aria-label=\"" <> jaMessages.filterFolderLabel <> "\"")
            desktopExpandedHtml `shouldSatisfy` Txt.isInfixOf "role=\"tree\""

            -- Collapsed state with active folder + tag + non-default sort shows badge=3 and visible summary chips + clear button
            let stCollapsedFiltered :: ClientState
                stCollapsedFiltered = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { folderSelection = FolderSelectPath fp
                            , tagSelection    = mkTagsFilter [tg]
                            , sortOrder       = SortTitleAsc
                            }
                            }
                        })
                    stDesktopDefault
                collapsedFilteredHtml :: Text
                collapsedFilteredHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCollapsedFiltered (viewClient jaMessages stCollapsedFiltered)))
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">3</span>"
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf ("role=\"group\" aria-label=\"" <> jaMessages.filterSummaryAriaLabel <> "\"")
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-summary-folder"
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf ("title=\"" <> jaMessages.filterFolderLabel <> ": work/notes\"")
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf (jaMessages.filterFolderLabel <> ": work/notes")
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-summary-tag"
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "title=\"#重要\""
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf "#重要"
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.filterIncludeSubfolders
            collapsedFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            -- Collapsed state with FolderSelectRoot shows root summary chip without includeSubfolders checkbox
            let stCollapsedRoot :: ClientState
                stCollapsedRoot = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { folderSelection = FolderSelectRoot
                            }
                            }
                        })
                    stDesktopDefault
                collapsedRootHtml :: Text
                collapsedRootHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCollapsedRoot (viewClient jaMessages stCollapsedRoot)))
            collapsedRootHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">1</span>"
            collapsedRootHtml `shouldSatisfy` Txt.isInfixOf (jaMessages.filterFolderLabel <> ": " <> jaMessages.organizeUi.filterRootUnfoldered)
            collapsedRootHtml `shouldNotSatisfy` Txt.isInfixOf jaMessages.filterIncludeSubfolders
            collapsedRootHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            -- Collapsed state with non-default sort only shows badge=1 & active toggle, without subrow/summary chips/clear button
            let stCollapsedSortOnly :: ClientState
                stCollapsedSortOnly = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { sortOrder = SortTitleAsc
                            }
                            }
                        })
                    stDesktopDefault
                collapsedSortOnlyHtml :: Text
                collapsedSortOnlyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCollapsedSortOnly (viewClient jaMessages stCollapsedSortOnly)))
            collapsedSortOnlyHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-toggle-active"
            collapsedSortOnlyHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">1</span>"
            collapsedSortOnlyHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-subrow"
            collapsedSortOnlyHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            collapsedSortOnlyHtml `shouldNotSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            -- Collapsed state with search query only shows subrow & clear button, without summary chips or detail filter badge
            let stCollapsedSearchOnly :: ClientState
                stCollapsedSearchOnly = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { searchInput = "検索語"
                            }
                            }
                        })
                    stDesktopDefault
                collapsedSearchOnlyHtml :: Text
                collapsedSearchOnlyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCollapsedSearchOnly (viewClient jaMessages stCollapsedSearchOnly)))
            collapsedSearchOnlyHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-subrow"
            collapsedSearchOnlyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters
            collapsedSearchOnlyHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            collapsedSearchOnlyHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-active-badge"

            -- Collapsed state with tag only shows badge=1 and tag summary chip without folder chip or includeSubfolders
            let stCollapsedTagOnly :: ClientState
                stCollapsedTagOnly = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { filterState = defaultFilterState
                            { tagSelection = mkTagsFilter [tg]
                            }
                            }
                        })
                    stDesktopDefault
                collapsedTagOnlyHtml :: Text
                collapsedTagOnlyHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stCollapsedTagOnly (viewClient jaMessages stCollapsedTagOnly)))
            collapsedTagOnlyHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">1</span>"
            collapsedTagOnlyHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-summary-tag"
            collapsedTagOnlyHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-folder"
            collapsedTagOnlyHtml `shouldNotSatisfy` Txt.isInfixOf jaMessages.filterIncludeSubfolders
            collapsedTagOnlyHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            -- Expanded state does not duplicate summary chips while keeping includeSubfolders + clear button
            let stExpandedFiltered :: ClientState
                stExpandedFiltered = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just True } }) stCollapsedFiltered
                expandedFilteredHtml :: Text
                expandedFilteredHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stExpandedFiltered (viewClient jaMessages stExpandedFiltered)))
            expandedFilteredHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            expandedFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.filterIncludeSubfolders
            expandedFilteredHtml `shouldSatisfy` Txt.isInfixOf jaMessages.actionClearFilters

            -- Desktop ToggleListFilters roundtrip (collapsed -> expanded -> collapsed) and ClearFilters clears summary chips & badge
            (env, _, _) <- mkMockClientEnv $ \ _ ->
                pure (Right (mkHttpResponse 200 "{\"documents\":[],\"total\":0}"))
            (stToggledOpen, _) <- runActionQueue env [DisplayAct ToggleListFilters] stDesktopDefault
            isListFiltersExpanded stToggledOpen `shouldBe` True
            (stToggledClosed, _) <- runActionQueue env [DisplayAct ToggleListFilters] stToggledOpen
            isListFiltersExpanded stToggledClosed `shouldBe` False

            (stAfterClear, _) <- runActionQueue env [DocumentsAct ClearFilters] stCollapsedFiltered
            let afterClearHtml :: Text
                afterClearHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stAfterClear (viewClient jaMessages stAfterClear)))
            afterClearHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            afterClearHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-subrow"
            afterClearHtml `shouldSatisfy` Txt.isInfixOf "<span class=\"tt-filter-active-badge\">1</span>"

            (stAfterClearDefaultSort, _) <- runActionQueue env [DocumentsAct ClearFilters] stCollapsedTagOnly
            let afterClearDefaultSortHtml :: Text
                afterClearDefaultSortHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stAfterClearDefaultSort (viewClient jaMessages stAfterClearDefaultSort)))
            afterClearDefaultSortHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            afterClearDefaultSortHtml `shouldNotSatisfy` Txt.isInfixOf "tt-filter-active-badge"


    describe "M65 Phase 1: Advanced search syntax, debounced sidebar search, and extended filters" $ do
        it "encodes multi-tag AND/OR, untagged, format, and pinned query parameters while preserving single-tag compat" $ do
            tagA <- expectRight (mkTag "alpha")
            tagB <- expectRight (mkTag "beta")
            tsA  <- expectRight (mkTagSet [tagA])
            tsAB <- expectRight (mkTagSet [tagA, tagB])

            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsA TagModeAnd }
                `shouldBe` "?tag=alpha"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsA TagModeOr }
                `shouldBe` "?tag=alpha"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsAB TagModeAnd }
                `shouldBe` "?tag=alpha&tag=beta"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterTags tsAB TagModeOr }
                `shouldBe` "?tag=alpha&tag=beta&tag_mode=or"
            buildDocumentListQueryString defaultDocumentListQuery { tagFilter = TagFilterUntagged }
                `shouldBe` "?untagged=true"
            buildDocumentListQueryString defaultDocumentListQuery
                { formatFilter = Just FormatPlainText
                , pinnedOnly   = True
                }
                `shouldBe` "?format=plain_text&pinned=true"

        it "debounces UpdateListSearchInput with stale-seq cancellation and cancels pending debounce on SubmitListSearch" $ do
            reqsRef <- newIORef ([] :: [HttpRequest])
            let listJson :: ByteString
                listJson = encodeStrict (mkDocumentListResponse [] 0)
            (env, _, _) <- mkMockClientEnv $ \ req -> do
                modifyIORef' reqsRef (<> [req])
                pure (Right (mkHttpResponse 200 listJson))
            authBase <- mkAuthenticatedState

            -- 1. Non-empty input schedules ListSearchDebounceFired instead of firing HTTP immediately
            (s1, acts1) <- runUpdateStep env (DocumentsAct (UpdateListSearchInput "猫")) authBase
            ws1 <- expectWorkspace s1
            ws1.list.filterState.searchInput `shouldBe` "猫"
            acts1 `shouldBe` [DocumentsAct (ListSearchDebounceFired s1.device.authSessionSeq ws1.list.listSearchDebounceSeq)]
            readIORef reqsRef `shouldReturn` []

            -- 2. Subsequent input bumps seq; stale seq does nothing
            (s2, acts2) <- runUpdateStep env (DocumentsAct (UpdateListSearchInput "猫 -犬")) s1
            ws2 <- expectWorkspace s2
            ws2.list.listSearchDebounceSeq `shouldBe` nextReqSeq ws1.list.listSearchDebounceSeq
            acts2 `shouldBe` [DocumentsAct (ListSearchDebounceFired s2.device.authSessionSeq ws2.list.listSearchDebounceSeq)]
            (sAfterStale, staleActs) <- runUpdateStep env (DocumentsAct (ListSearchDebounceFired s2.device.authSessionSeq ws1.list.listSearchDebounceSeq)) s2
            staleActs `shouldBe` []
            readIORef reqsRef `shouldReturn` []

            -- 3. Matching debounce seq fires list refresh with encoded query
            (_, firedActs) <- runUpdateStep env (DocumentsAct (ListSearchDebounceFired s2.device.authSessionSeq ws2.list.listSearchDebounceSeq)) sAfterStale
            length firedActs `shouldSatisfy` (> 0)
            reqs1 <- readIORef reqsRef
            length reqs1 `shouldBe` 1

            -- 4. SubmitListSearch bumps seq (invalidating any pending debounce) and fires immediately
            writeIORef reqsRef []
            (s3, _) <- runUpdateStep env (DocumentsAct (UpdateListSearchInput "設定")) s2
            ws3 <- expectWorkspace s3
            let pendingSeq :: ReqSeq ListSearchDebounceTag
                pendingSeq = ws3.list.listSearchDebounceSeq
            (sSubmitted, _) <- runUpdateStep env (DocumentsAct SubmitListSearch) s3
            wsField (.list.listSearchDebounceSeq) sSubmitted `shouldBe` Just (nextReqSeq pendingSeq)
            reqs2 <- readIORef reqsRef
            length reqs2 `shouldBe` 1
            (_, cancelledActs) <- runUpdateStep env (DocumentsAct (ListSearchDebounceFired sSubmitted.device.authSessionSeq pendingSeq)) sSubmitted
            cancelledActs `shouldBe` []

            -- 5. Other filter changes (e.g., ToggleFilterPinned) also cancel pending search debounce
            writeIORef reqsRef []
            (s4, _) <- runUpdateStep env (DocumentsAct (UpdateListSearchInput "保留")) sSubmitted
            ws4 <- expectWorkspace s4
            let pendingPinSeq :: ReqSeq ListSearchDebounceTag
                pendingPinSeq = ws4.list.listSearchDebounceSeq
            (sPinned, _) <- runUpdateStep env (DocumentsAct ToggleFilterPinned) s4
            reqs3 <- readIORef reqsRef
            length reqs3 `shouldBe` 1
            (_, pinCancelledActs) <- runUpdateStep env (DocumentsAct (ListSearchDebounceFired sPinned.device.authSessionSeq pendingPinSeq)) sPinned
            pinCancelledActs `shouldBe` []
            readIORef reqsRef >>= (\ rs -> length rs `shouldBe` 1)

        it "handles multi-tag AND/OR, untagged mutual exclusion, format, and pinned filter actions and badge counts" $ do
            let listJson :: ByteString
                listJson = encodeStrict (mkDocumentListResponse [] 0)
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 listJson)))
            authBase <- mkAuthenticatedState
            tA <- expectRight (mkTag "alpha")
            tB <- expectRight (mkTag "beta")

            (s1, _) <- runUpdateStep env (DocumentsAct (SelectFilterTag (Just tA))) authBase
            ws1 <- expectWorkspace s1
            filterSelectedTags ws1.list.filterState `shouldBe` [tA]
            filterUntaggedOnly ws1.list.filterState `shouldBe` False
            activeDetailFilterCount ws1.list.filterState `shouldBe` 1

            (s2, _) <- runUpdateStep env (DocumentsAct (AddFilterTag tB)) s1
            ws2 <- expectWorkspace s2
            filterSelectedTags ws2.list.filterState `shouldBe` [tA, tB]
            activeDetailFilterCount ws2.list.filterState `shouldBe` 1

            (s3, _) <- runUpdateStep env (DocumentsAct (SetFilterTagMode TagModeOr)) s2
            wsField (filterTagFilterMode . (.list.filterState)) s3 `shouldBe` Just TagModeOr

            (s4, _) <- runUpdateStep env (DocumentsAct (SelectFilterFormat (Just FormatPlainText))) s3
            (s5, _) <- runUpdateStep env (DocumentsAct ToggleFilterPinned) s4
            ws5 <- expectWorkspace s5
            ws5.list.filterState.selectedFormat `shouldBe` Just FormatPlainText
            ws5.list.filterState.onlyPinned `shouldBe` True
            activeDetailFilterCount ws5.list.filterState `shouldBe` 3
            hasActiveFilters ws5.list.filterState `shouldBe` True

            -- ToggleFilterUntagged clears selectedTags (still 1 tag filter condition + format + pinned = 3)
            (s6, _) <- runUpdateStep env (DocumentsAct ToggleFilterUntagged) s5
            ws6 <- expectWorkspace s6
            filterUntaggedOnly ws6.list.filterState `shouldBe` True
            filterSelectedTags ws6.list.filterState `shouldBe` []
            activeDetailFilterCount ws6.list.filterState `shouldBe` 3

            -- Adding a tag clears untaggedOnly; removing last tag restores empty selectedTags
            (s7, _) <- runUpdateStep env (DocumentsAct (AddFilterTag tA)) s6
            ws7 <- expectWorkspace s7
            filterUntaggedOnly ws7.list.filterState `shouldBe` False
            filterSelectedTags ws7.list.filterState `shouldBe` [tA]
            (s8, _) <- runUpdateStep env (DocumentsAct (RemoveFilterTag tA)) s7
            wsField (filterSelectedTags . (.list.filterState)) s8 `shouldBe` Just []

            -- Enforces maxTagsPerDocument (50) cap so filterStateToTagFilter never silently collapses to TagFilterAll
            fiftyTags <- mapM (\ i -> expectRight (mkTag ("cap" <> Txt.pack (show (i :: Int))))) [1 .. maxTagsPerDocument]
            tag51 <- expectRight (mkTag "cap51")
            let sAtCap :: ClientState
                sAtCap = withWs (\ ws -> ws { list = ws.list { filterState = defaultFilterState { tagSelection = mkTagsFilter fiftyTags } } }) authBase
            (sAfter51, _) <- runUpdateStep env (DocumentsAct (AddFilterTag tag51)) sAtCap
            wsAfter51 <- expectWorkspace sAfter51
            length (filterSelectedTags wsAfter51.list.filterState) `shouldBe` maxTagsPerDocument
            Set.fromList (filterSelectedTags wsAfter51.list.filterState) `shouldBe` Set.fromList fiftyTags
            case filterStateToTagFilter wsAfter51.list.filterState of
                TagFilterTags _ _ -> pure ()
                other -> expectationFailure ("Expected TagFilterTags at cap, got: " <> show other)

        it "filters offline documents/summaries with multi-term AND, exclusions, multi-tag AND/OR, untagged, format, pinned, and body-only exclusion via OfflineBodySearchFinished" $ do
            uid <- mkSampleUserId "user-m65-off"
            tA <- expectRight (mkTag "alpha")
            tB <- expectRight (mkTag "beta")
            tsAB <- expectRight (mkTagSet [tA, tB])
            d1Base <- mkSampleDocument "off-1" "Alpha 公開"
            d2Base <- mkSampleDocument "off-2" "Alpha 下書き"
            d3Base <- mkSampleDocument "off-3" "Beta 本文除外対象"
            let mkOfflineDoc :: Document -> Text -> DocumentFormat -> TagSet -> Bool -> Document
                mkOfflineDoc base rawBody fmt ts pinned = withDocumentSummary
                    (\ sm -> sm
                        { format    = fmt
                        , tags      = ts
                        , lifecycle = maybe (DocActive pinned) DocTrashed base.deletedAt
                        })
                    (withDocBody (DocumentBody rawBody) base)
                d1 :: Document
                d1 = mkOfflineDoc d1Base "scene one 本文" FormatMarkdown tsAB True
                d2 :: Document
                d2 = mkOfflineDoc d2Base "scene one 没" FormatPlainText (expectPureTagSet tA) False
                d3 :: Document
                d3 = mkOfflineDoc d3Base "Alpha secret-word 本文" FormatPlainText emptyTagSet True
                cachedDocs :: [CachedDocument]
                cachedDocs = map (\ d -> CachedDocument uid d sampleUtcTime) [d1, d2, d3]
                flt :: OfflineSync.OfflineDocumentFilter
                flt = OfflineSync.OfflineDocumentFilter
                    { OfflineSync.status       = StatusActive
                    , OfflineSync.rawSearch    = "alpha -没"
                    , OfflineSync.tagFilter    = TagFilterTags tsAB TagModeAnd
                    , OfflineSync.folderFilter = FolderFilterAll
                    , OfflineSync.formatFilter = Just FormatMarkdown
                    , OfflineSync.pinnedOnly   = True
                    , OfflineSync.sortOrder    = SortUpdatedDesc
                    }
            map (.id) (filterCachedDocumentsByFilter uid flt cachedDocs) `shouldBe` [d1.id]

            let fltUntagged :: OfflineSync.OfflineDocumentFilter
                fltUntagged = OfflineSync.OfflineDocumentFilter
                    { OfflineSync.status       = flt.status
                    , OfflineSync.rawSearch    = ""
                    , OfflineSync.tagFilter    = TagFilterUntagged
                    , OfflineSync.folderFilter = flt.folderFilter
                    , OfflineSync.formatFilter = Just FormatPlainText
                    , OfflineSync.pinnedOnly   = True
                    , OfflineSync.sortOrder    = flt.sortOrder
                    }
                cachedSums :: [CachedDocumentSummary]
                cachedSums = map (\ d -> CachedDocumentSummary uid (toDocumentSummary d) sampleUtcTime) [d1, d2, d3]
            map (.id) (filterCachedSummariesByFilter uid fltUntagged cachedSums) `shouldBe` [d3.id]

            -- OfflineBodySearchFinished with exclusion term drops metadata-only candidate outside 8-doc LRU
            -- when IDB body search reports that its body contains the excluded term.
            authBase <- mkAuthenticatedState
            let aliceUid :: UserId
                aliceUid = fromMaybe uid (currentUserId authBase)
                sOff :: ClientState
                sOff = withDev
                    (\ d -> d
                        { networkStatus    = NetworkOffline
                        , connectionStatus = ConnError "offline"
                        })
                    $ withWs
                        (\ ws -> ws
                            { list  = ws.list
                                { listRequestSeq    = mkReqSeq 5
                                , documentSummaries = [toDocumentSummary d1, toDocumentSummary d3]
                                , totalDocuments    = 2
                                , filterState       = defaultFilterState { searchInput = "-secret-word" }
                                }
                            , cache = ws.cache
                                { isServingOfflineCache = True
                                , cachedDocLru          = lruCacheSingleton d1.id (CachedDocument aliceUid d1 sampleUtcTime)
                                , cachedDocSummaries    = Map.fromList
                                [ (d1.id, CachedDocumentSummary aliceUid (toDocumentSummary d1) sampleUtcTime)
                                , (d3.id, CachedDocumentSummary aliceUid (toDocumentSummary d3) sampleUtcTime)
                                ]
                                }
                            })
                        authBase
            (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
            -- IDB body search only returns [d1.id] (d3 was excluded because its body has "secret-word")
            (sAfterBody, _) <- runUpdateStep env (OfflineSyncAct (OfflineBodySearchFinished sOff.device.authSessionSeq (mkReqSeq 5) (Right (OfflineBodySearchResult [d1.id] Map.empty)))) sOff
            wsField (map (.id) . (.list.documentSummaries)) sAfterBody `shouldBe` Just [d1.id]

            -- Stale IDB body match must NOT resurrect a doc whose fresh in-memory cachedDocuments body is excluded
            let d1StaleExcluded :: Document
                d1StaleExcluded = mkOfflineDoc d1Base "scene one secret-word 最新本文" FormatMarkdown tsAB True
                sOffFreshMem :: ClientState
                sOffFreshMem = withWs
                    (\ ws -> ws
                        { list  = ws.list
                            { documentSummaries = []
                            , totalDocuments    = 0
                            }
                        , cache = ws.cache { cachedDocLru = lruCacheSingleton d1.id (CachedDocument aliceUid d1StaleExcluded sampleUtcTime) }
                        })
                    sOff
            (sAfterStaleIdb, _) <- runUpdateStep env (OfflineSyncAct (OfflineBodySearchFinished sOffFreshMem.device.authSessionSeq (mkReqSeq 5) (Right (OfflineBodySearchResult [d1.id] Map.empty)))) sOffFreshMem
            wsField (map (.id) . (.list.documentSummaries)) sAfterStaleIdb `shouldBe` Just []

        it "renders M65 extended filter controls and collapsed summary chips while keeping .tt-filter-selects at 2 selects" $ do
            stBase <- mkAuthenticatedState
            tA <- expectRight (mkTag "alpha")
            tB <- expectRight (mkTag "beta")
            let stExpanded :: ClientState
                stExpanded = withDev
                    (\ d -> d
                        { isNarrowViewport  = False
                        , isCompactViewport = False
                        })
                    $ withWs
                        (\ ws -> ws
                            { list     = ws.list
                                { filterState = defaultFilterState
                                { tagSelection   = mkTagFilterFromList [tA, tB] TagModeOr
                                , selectedFormat = Just FormatPlainText
                                , onlyPinned     = True
                                }
                                }
                            , organize = ws.organize
                                { listFiltersExpandedOverride = Just True
                                , availableTags               = [tA, tB]
                                }
                            })
                        stBase
                renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))
                expandedHtml :: Text
                expandedHtml = renderHtml stExpanded
            expandedHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-extra-row"
            expandedHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-multitag-row"
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.searchQuerySyntaxHint
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.filterTagModeOr
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.filterPinnedOnly
            expandedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.filterUntaggedOnly

            -- Collapsed state shows summary chips for multi-tag, format, and pinned
            let stCollapsed :: ClientState
                stCollapsed = withWs (\ ws -> ws { organize = ws.organize { listFiltersExpandedOverride = Just False } }) stExpanded
                collapsedHtml :: Text
                collapsedHtml = renderHtml stCollapsed
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "tt-filter-summary-chips"
            collapsedHtml `shouldSatisfy` Txt.isInfixOf "#alpha OR #beta"
            collapsedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.filterPinnedOnly
            collapsedHtml `shouldSatisfy` Txt.isInfixOf jaMessages.formatPlainTextLabel


    describe "M65 Phase 2: Search snippets, result jump, saved searches, and ModePreview search" $ do
        it "renders highlighted search snippets, match count/line badges, and jumps via RequestOpenSearchResult (Edit & Preview)" $ do
            authBase <- mkAuthenticatedState
            docBase <- mkSampleDocument "doc-m65p2-jump" "探索対象ノート"
            mc2 <- expectRight (mkPositiveInt 2)
            hl3 <- expectRight (mkPositiveInt 3)
            let doc :: Document
                doc = withDocBody (DocumentBody "# 見出し\n二行目\n三行目に探索語がある\n四行目の探索語") docBase
                matchInfo :: SearchMatchInfo
                matchInfo = SearchMatchInfo
                    { snippet      = "…三行目に探索語がある…"
                    , matchCount   = mc2
                    , firstHitLine = Just hl3
                    }
                listResp :: DocumentListResponse
                listResp = DocumentListResponse
                    { documents     = [toDocumentSummary doc]
                    , total         = clampNonNegativeInt 1
                    , searchMatches = Map.singleton doc.id matchInfo
                    , nextCursor    = Nothing
                    }
            (env, _, cmdRef) <- mkMockClientEnv $ \ req ->
                if Txt.isSuffixOf (toText doc.id) req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict doc)))
                    else pure (Right (mkHttpResponse 200 (encodeStrict listResp)))

            let stSearching :: ClientState
                stSearching = applyDocumentsResult jaMessages (mkReqSeq 0) (Right listResp)
                    (withWs (\ ws -> ws { list = ws.list { filterState = defaultFilterState { searchInput = "探索語" } } }) authBase)
                listHtml :: Text
                listHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stSearching (viewClient jaMessages stSearching)))
            listHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-search-hit"
            listHtml `shouldSatisfy` Txt.isInfixOf ("2" <> jaMessages.organizeUi.searchHitCountSuffix)
            listHtml `shouldSatisfy` Txt.isInfixOf (jaMessages.organizeUi.searchHitLinePrefix <> "3")
            listHtml `shouldSatisfy` Txt.isInfixOf "<mark class=\"tt-search-hit-mark\">探索語</mark>"

            -- Clicking a search result opens the document, populates searchPanel, sends CmdApplySearch + CmdScrollToLine 3 False
            writeIORef cmdRef []
            (stJumpedEdit, _) <- runActionQueue env [DocumentsAct (RequestOpenSearchResult doc.id)] stSearching
            selectedDocId stJumpedEdit `shouldBe` Just doc.id
            wsJumpedEdit <- expectWorkspace stJumpedEdit
            wsJumpedEdit.organize.savedSearch.pendingSearchJump `shouldBe` Nothing
            wsJumpedEdit.editor.searchPanel.isOpen `shouldBe` True
            wsJumpedEdit.editor.searchPanel.query `shouldBe` "探索語"
            cmdsEdit <- readIORef cmdRef
            cmdsEdit `shouldContain`
                [ CmdApplySearch EditorSearchParams
                    { query         = "探索語"
                    , replacement   = ""
                    , caseSensitive = False
                    , wholeWord     = False
                    , useRegex      = False
                    }
                ]
            cmdsEdit `shouldContain` [CmdScrollToLine 3 False]

            -- Re-clicking search result when the same document is already open in ModePreview jumps in-preview
            writeIORef cmdRef []
            let stSameInPreview :: ClientState
                stSameInPreview = withWs
                    (\ ws -> ws
                        { editor = ws.editor
                            { editorViewMode = ModePreview
                            , searchPanel    = emptySearchPanelState
                            }
                        })
                    stJumpedEdit
            (stJumpedPrev, _) <- runActionQueue env [DocumentsAct (RequestOpenSearchResult doc.id)] stSameInPreview
            wsJumpedPrev <- expectWorkspace stJumpedPrev
            wsJumpedPrev.editor.searchPanel.isOpen `shouldBe` True
            wsJumpedPrev.editor.searchPanel.query `shouldBe` "探索語"
            wsJumpedPrev.editor.searchPanel.matchCount `shouldBe` 2
            wsJumpedPrev.editor.searchPanel.activeMatch `shouldBe` 1
            cmdsPrev <- readIORef cmdRef
            cmdsPrev `shouldContain` [CmdScrollActivePreviewMatch]

        it "decodes OfflineBodySearchResult JSON and preserves in-memory snippet precedence over stale IDB results" $ do
            d1Base <- mkSampleDocument "doc-m65p2-idb1" "キャッシュ文書1"
            d2Base <- mkSampleDocument "doc-m65p2-idb2" "キャッシュ文書2"
            let rawIdbJson :: Text
                rawIdbJson =
                    "{\"ok\":true,\"items\":[\"doc-m65p2-idb1\",\"doc-m65p2-idb2\"],\"snippets\":{\"doc-m65p2-idb1\":{\"snippet\":\"IDB古いスニペット\",\"match_count\":1,\"first_hit_line\":1},\"doc-m65p2-idb2\":{\"snippet\":\"IDB本文一致\",\"match_count\":4,\"first_hit_line\":7}}}"
            case decodeOfflineBodySearchJson rawIdbJson of
                Left err -> expectationFailure ("Expected valid OfflineBodySearchResult JSON, got: " <> Txt.unpack err)
                Right parsedRes -> do
                    parsedRes.docIds `shouldBe` [d1Base.id, d2Base.id]
                    fmap (fmap positiveIntValue . (.firstHitLine)) (Map.lookup d2Base.id parsedRes.matches) `shouldBe` Just (Just 7)
                    fmap (positiveIntValue . (.matchCount)) (Map.lookup d2Base.id parsedRes.matches) `shouldBe` Just 4

                    authBase <- mkAuthenticatedState
                    uid <- mkSampleUserId "user-alice"
                    let aliceUid :: UserId
                        aliceUid = fromMaybe uid (currentUserId authBase)
                        d1Fresh :: Document
                        d1Fresh = withDocBody (DocumentBody "1行目\n2行目に新しい探索語\n3行目にも探索語") d1Base
                        sOff :: ClientState
                        sOff = withDev (\ d -> d { networkStatus = NetworkOffline })
                            $ withWs
                                (\ ws -> ws
                                    { list  = ws.list
                                        { listRequestSeq = mkReqSeq 9
                                        , filterState    = defaultFilterState { searchInput = "探索語" }
                                        }
                                    , cache = ws.cache
                                        { isServingOfflineCache = True
                                        , cachedDocLru          = lruCacheSingleton d1Fresh.id (CachedDocument aliceUid d1Fresh sampleUtcTime)
                                        , cachedDocSummaries    = Map.fromList
                                        [ (d1Fresh.id, CachedDocumentSummary aliceUid (toDocumentSummary d1Fresh) sampleUtcTime)
                                        , (d2Base.id, CachedDocumentSummary aliceUid (toDocumentSummary d2Base) sampleUtcTime)
                                        ]
                                        }
                                    })
                                authBase
                    (env, _, _) <- mkMockClientEnv (\ _ -> pure (Left "offline"))
                    (sAfter, _) <- runUpdateStep env (OfflineSyncAct (OfflineBodySearchFinished sOff.device.authSessionSeq (mkReqSeq 9) (Right parsedRes))) sOff
                    wsAfter <- expectWorkspace sAfter
                    -- d1Fresh uses fresh in-memory match (line 2, count 2), while evicted d2Base uses IDB snippet (line 7, count 4)
                    fmap (fmap positiveIntValue . (.firstHitLine)) (Map.lookup d1Fresh.id wsAfter.organize.savedSearch.listSearchMatches) `shouldBe` Just (Just 2)
                    fmap (positiveIntValue . (.matchCount)) (Map.lookup d1Fresh.id wsAfter.organize.savedSearch.listSearchMatches) `shouldBe` Just 2
                    fmap (fmap positiveIntValue . (.firstHitLine)) (Map.lookup d2Base.id wsAfter.organize.savedSearch.listSearchMatches) `shouldBe` Just (Just 7)
                    fmap (positiveIntValue . (.matchCount)) (Map.lookup d2Base.id wsAfter.organize.savedSearch.listSearchMatches) `shouldBe` Just 4

        it "manages Saved Searches CRUD, enforces 32-item limit, renders chips without inflating empty collapsed sidebar, and roundtrips IDB/M54 prefs" $ do
            authBase <- mkAuthenticatedState
            uidAlice <- mkSampleUserId "user-alice"
            tNovel <- expectRight (mkTag "novel")
            fpArc <- expectRight (mkFolderPath "works/arc1")
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            (baseEnv, reqRef, _, _, _, _) <- mkFullMockClientEnv
                (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0)))))
                (pure (Right []))
                (pure FilePickCancelled)
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = baseEnv.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        }
                    }
                renderHtml :: ClientState -> Text
                renderHtml st =
                    TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () st (viewClient jaMessages st)))

            -- Empty savedSearches renders ZERO .tt-saved-searches-strip in collapsed sidebar (M61 height preservation)
            renderHtml authBase `shouldNotSatisfy` Txt.isInfixOf "tt-saved-searches-strip"

            -- Save current complex filter as a saved search
            let stFiltered :: ClientState
                stFiltered = withWs
                    (\ ws -> ws
                        { list     = ws.list
                            { filterState = defaultFilterState
                            { searchInput       = "第一章 -没"
                            , tagSelection      = mkTagsFilter [tNovel]
                            , folderSelection   = FolderSelectPath fpArc
                            , includeSubfolders = False
                            , selectedFormat    = Just FormatMarkdown
                            , onlyPinned        = True
                            , sortOrder         = SortTitleAsc
                            }
                            }
                        , organize = ws.organize { listFiltersExpandedOverride = Just True }
                        })
                    authBase
            (stEmptyErr, _) <- runActionQueue env
                [ DocumentsAct ToggleSavedSearchForm
                , DocumentsAct (UpdateSavedSearchName "   ")
                , DocumentsAct SaveCurrentSearch
                ]
                stFiltered
            wsField (.organize.savedSearch.savedSearches) stEmptyErr `shouldBe` Just []
            fmap (.message) stEmptyErr.device.statusNotice `shouldBe` Just jaMessages.organizeUi.noticeSavedSearchNameEmpty

            (stSaved, _) <- runActionQueue env
                [ DocumentsAct (UpdateSavedSearchName "執筆中ピン留め")
                , DocumentsAct SaveCurrentSearch
                ]
                stEmptyErr
            wsSaved <- expectWorkspace stSaved
            wsSaved.organize.savedSearch.isFormOpen `shouldBe` False
            wsSaved.organize.savedSearch.savedSearchNameInput `shouldBe` ""
            length wsSaved.organize.savedSearch.savedSearches `shouldBe` 1
            savedEntry <- case wsSaved.organize.savedSearch.savedSearches of
                [ss] -> pure ss
                other -> do
                    expectationFailure ("Expected 1 saved search, got: " <> show other)
                    fail "unreachable"
            savedEntry.name `shouldBe` "執筆中ピン留め"
            fmap toText savedEntry.query `shouldBe` Just "第一章 -没"
            Right tsNovel <- pure (mkTagSet [tNovel])
            savedEntry.tagFilter `shouldBe` TagFilterTags tsNovel TagModeAnd
            savedEntry.folderFilter `shouldBe` FolderFilterPath fpArc False
            savedEntry.format `shouldBe` Just FormatMarkdown
            savedEntry.pinned `shouldBe` True
            savedEntry.sort `shouldBe` Just SortTitleAsc
            renderHtml stSaved `shouldSatisfy` Txt.isInfixOf "tt-saved-searches-strip"
            renderHtml stSaved `shouldSatisfy` Txt.isInfixOf "tt-saved-search-chip-active"

            -- Clear filters, then 1-click ApplySavedSearch restores all conditions and triggers reload
            (stCleared, _) <- runActionQueue env [DocumentsAct ClearFilters] stSaved
            wsCleared <- expectWorkspace stCleared
            wsCleared.list.filterState.searchInput `shouldBe` ""
            wsCleared.list.filterState.onlyPinned `shouldBe` False
            writeIORef reqRef []
            (stApplied, _) <- runActionQueue env [DocumentsAct (ApplySavedSearch savedEntry.id)] stCleared
            wsApplied <- expectWorkspace stApplied
            wsApplied.list.filterState.searchInput `shouldBe` "第一章 -没"
            filterSelectedTags wsApplied.list.filterState `shouldBe` [tNovel]
            wsApplied.list.filterState.folderSelection `shouldBe` FolderSelectPath fpArc
            wsApplied.list.filterState.includeSubfolders `shouldBe` False
            wsApplied.list.filterState.selectedFormat `shouldBe` Just FormatMarkdown
            wsApplied.list.filterState.onlyPinned `shouldBe` True
            wsApplied.list.filterState.sortOrder `shouldBe` SortTitleAsc
            reqs <- readIORef reqRef
            any (\ r -> Txt.isPrefixOf "/api/documents?" r.url && Txt.isInfixOf "pinned=true" r.url) reqs `shouldBe` True

            -- 32-item cap guard
            let fullSavedList :: [Prefs.SavedSearch]
                fullSavedList =
                    [ Prefs.SavedSearch
                        { Prefs.id           = "ss-cap-" <> Txt.pack (show i)
                        , Prefs.name         = savedEntry.name
                        , Prefs.query        = savedEntry.query
                        , Prefs.tagFilter    = savedEntry.tagFilter
                        , Prefs.folderFilter = savedEntry.folderFilter
                        , Prefs.format       = savedEntry.format
                        , Prefs.pinned       = savedEntry.pinned
                        , Prefs.sort         = savedEntry.sort
                        }
                    | i <- [1 .. Prefs.maxSavedSearchesCount]
                    ]
                stAtCap :: ClientState
                stAtCap = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { savedSearch = ws.organize.savedSearch
                            { savedSearches        = fullSavedList
                            , isFormOpen           = True
                            , savedSearchNameInput = "33件目"
                            }
                            }
                        })
                    stSaved
            (stCapRejected, _) <- runActionQueue env [DocumentsAct SaveCurrentSearch] stAtCap
            wsField (length . (.organize.savedSearch.savedSearches)) stCapRejected `shouldBe` Just Prefs.maxSavedSearchesCount
            fmap (.message) stCapRejected.device.statusNotice `shouldBe` Just jaMessages.organizeUi.noticeSavedSearchLimitReached

            -- IndexedDB UserExtensionPrefs JSON and M54 UserPreferencesPayload roundtrip
            let prefsWithSs :: UserExtensionPrefs
                prefsWithSs = defaultUserExtensionPrefs
                    { enabledIds    = defaultUserExtensionPrefs.enabledIds
                    , savedSearches = [savedEntry]
                    }
                wrapped :: Text
                wrapped = "{\"ok\":true,\"prefs\":" <> encodeUserExtensionPrefsJson uidAlice prefsWithSs <> "}"
            decodeUserExtensionPrefsJson wrapped `shouldBe` Right (Just prefsWithSs)
            let srvPayload :: Prefs.UserPreferencesPayload
                srvPayload = userExtensionPrefsToServerPayload prefsWithSs
            srvPayload.savedSearches `shouldBe` [savedEntry]
            (serverPayloadToUserExtensionPrefs 2 srvPayload Map.empty).savedSearches `shouldBe` [savedEntry]

            -- DeleteSavedSearch removes chip and persists
            (stDeleted, _) <- runActionQueue env [DocumentsAct (DeleteSavedSearch savedEntry.id)] stApplied
            wsField (.organize.savedSearch.savedSearches) stDeleted `shouldBe` Just []
            savedLog <- readIORef savedPrefsRef
            length savedLog `shouldSatisfy` (>= 2)

        it "searches inside ModePreview with pure Haskell <mark> highlights, wrap-around stepping, 250-block auto-expansion, and mode continuity" $ do
            authBase <- mkAuthenticatedState
            docBase <- mkSampleDocument "doc-m65p2-prev" "プレビュー検索テスト"
            let fillerBlocks :: [Text]
                fillerBlocks = [ "段落番号" <> Txt.pack (show i) | i <- [1 .. 260 :: Int] ]
                longBody :: Text
                longBody = Txt.intercalate "\n\n"
                    ( [ "# 見出し Alpha"
                      , "最初の alpha と二回目の ALPHA-word"
                      ]
                        <> fillerBlocks
                        <> [ "末尾ブロックの Alpha" ]
                    )
                doc :: Document
                doc = withDocBody (DocumentBody longBody) docBase
                blocks :: [LocatedMarkdownBlock]
                blocks = parseMarkdownLocated longBody
                specCaseInsens :: PreviewSearchSpec
                specCaseInsens = PreviewSearchSpec "alpha" False False 2
                resAll :: PreviewSearchResult
                resAll = evaluatePreviewSearch specCaseInsens blocks
            -- 4 matches: "# 見出し Alpha", "alpha", "ALPHA-word", "末尾ブロックの Alpha"
            resAll.psMatchCount `shouldBe` 4
            resAll.psActiveBlockIdx `shouldBe` Just 1
            firstPreviewMatchForLine specCaseInsens 3 blocks `shouldBe` 2

            -- Whole-word excludes "ALPHA-word"? '-' is non-word so "ALPHA" is whole-word; test embedded word instead!
            let wordBlocks :: [LocatedMarkdownBlock]
                wordBlocks = parseMarkdownLocated "cat scatter cat"
            (evaluatePreviewSearch (PreviewSearchSpec "cat" False True 1) wordBlocks).psMatchCount `shouldBe` 2
            (evaluatePreviewSearch (PreviewSearchSpec "cat" True False 1) (parseMarkdownLocated "Cat cat")).psMatchCount `shouldBe` 1

            -- Rendered HTML wraps matches in <mark class="tt-preview-search-match"> with active class + data attribute
            let renderedPreview :: Text
                renderedPreview = TxtEnc.decodeUtf8Lenient
                    (LazyBS.toStrict (toHtmlWith () () () (renderLocatedMarkdownBlocksWithFullOptions defaultMarkdownPreviewOptions { mpoSearchSpec = Just (PreviewSearchSpec "cat" False True 2) } wordBlocks)))
            renderedPreview `shouldSatisfy` Txt.isInfixOf "class=\"tt-preview-search-match\""
            renderedPreview `shouldSatisfy` Txt.isInfixOf "class=\"tt-preview-search-match tt-preview-search-match-active\""
            renderedPreview `shouldSatisfy` Txt.isInfixOf "data-preview-match-active=\"true\""

            -- MVU flow in ModePreview: open search, query, wrap-around next/prev, auto-expand past 250 blocks, disable regex & hide replace
            (env, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let stPrev0 :: ClientState
                stPrev0 = withEditorDoc doc
                    $ withWs (\ ws -> ws { editor = ws.editor { editorViewMode = ModePreview } }) authBase
            (stOpen, _) <- runActionQueue env [EditorAct (ToggleSearchPanel True), EditorAct (UpdateSearchQuery "alpha")] stPrev0
            wsOpen <- expectWorkspace stOpen
            wsOpen.editor.searchPanel.isOpen `shouldBe` True
            wsOpen.editor.searchPanel.showReplace `shouldBe` False
            wsOpen.editor.searchPanel.matchCount `shouldBe` 4
            wsOpen.editor.searchPanel.activeMatch `shouldBe` 1
            let openHtml :: Text
                openHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOpen (viewClient jaMessages stOpen)))
            openHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.previewSearchRegexDisabled
            openHtml `shouldNotSatisfy` Txt.isInfixOf "tt-replace-input"

            -- Step backwards wraps from 1 -> 4 (in block index 262 > 250) and auto-expands previewRenderLimit!
            writeIORef cmdRef []
            (stWrapped, _) <- runActionQueue env [EditorAct (EditorEventReceived (EvtPreviewFindStep False))] stOpen
            wsWrapped <- expectWorkspace stWrapped
            wsWrapped.editor.searchPanel.activeMatch `shouldBe` 4
            wsWrapped.editor.previewCache.previewRenderLimit `shouldSatisfy` (> defaultPreviewRenderLimit)
            cmdsStep <- readIORef cmdRef
            cmdsStep `shouldContain` [CmdScrollActivePreviewMatch]

            -- Step forwards wraps from 4 -> 1
            (stFwd, _) <- runActionQueue env [EditorAct FindNextMatch] stWrapped
            wsField (.editor.searchPanel.activeMatch) stFwd `shouldBe` Just 1

            -- Switching ModePreview -> ModeEdit re-applies CodeMirror search cleanly
            writeIORef cmdRef []
            (stBackEdit, _) <- runActionQueue env [DocumentsAct (SetEditorViewMode ModeEdit)] stFwd
            wsField (.editor.searchPanel.isOpen) stBackEdit `shouldBe` Just True
            cmdsBack <- readIORef cmdRef
            cmdsBack `shouldContain`
                [ CmdApplySearch EditorSearchParams
                    { query         = "alpha"
                    , replacement   = ""
                    , caseSensitive = False
                    , wholeWord     = False
                    , useRegex      = False
                    }
                ]

        it "handles M65 Phase 2 edge cases: oversized/control SavedSearch sanitization, failed-open pendingSearchJump cleanup, quoted/hyphen fallback jump, format-switch & cross-doc search sync, and background preview refresh" $ do
            authBase <- mkAuthenticatedState
            tA <- expectRight (mkTag "alpha")
            tB <- expectRight (mkTag "beta")

            -- 1. Major #1: Saving >200-char / control-char search query produces server-valid SavedSearch payload
            let dirtyQuery :: Text
                dirtyQuery = "bad\nquery\t" <> Txt.replicate 240 "x"
                stLongSearch :: ClientState
                stLongSearch = withWs
                    (\ ws -> ws
                        { list     = ws.list
                            { filterState = defaultFilterState { searchInput = dirtyQuery, tagSelection = mkTagsFilter [tA, tB] }
                            }
                        , organize = ws.organize
                            { savedSearch = ws.organize.savedSearch
                            { isFormOpen           = True
                            , savedSearchNameInput = "長大クエリ保存"
                            }
                            }
                        })
                    authBase
            (envMock, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0)))))
            (stSavedLong, _) <- runActionQueue envMock [DocumentsAct SaveCurrentSearch] stLongSearch
            wsSavedLong <- expectWorkspace stSavedLong
            wsLongSearch <- expectWorkspace stLongSearch
            length wsSavedLong.organize.savedSearch.savedSearches `shouldBe` 1
            let srvPayloadLong :: Prefs.UserPreferencesPayload
                srvPayloadLong = userExtensionPrefsToServerPayload (defaultUserExtensionPrefs { enabledIds = defaultUserExtensionPrefs.enabledIds, savedSearches = wsSavedLong.organize.savedSearch.savedSearches })
            isLeftEither (Prefs.validateUserPreferencesPayload srvPayloadLong) `shouldBe` False

            -- Minor #3: doesFilterMatchSavedSearch is tag-order independent & UpdateListSearchInput clears stale listSearchMatches
            case wsSavedLong.organize.savedSearch.savedSearches of
                [ssLong] ->
                    doesFilterMatchSavedSearch
                        (wsLongSearch.list.filterState { searchInput = maybe "" toText ssLong.query, tagSelection = mkTagsFilter [tB, tA] })
                        ssLong
                        `shouldBe` True
                other -> expectationFailure ("Expected 1 saved search, got: " <> show other)

            docQBase <- mkSampleDocument "doc-m65p2-edge-q" "エッジケース"
            let docQ :: Document
                docQ = withDocBody (DocumentBody "line1\nline2\n-draft phrase here\nhello world target") docQBase
                stWithStaleMatch :: ClientState
                stWithStaleMatch = withWs
                    (\ ws -> ws { organize = ws.organize { savedSearch = ws.organize.savedSearch { listSearchMatches = Map.singleton docQ.id (SearchMatchInfo "old" onePositiveInt (Just onePositiveInt)) } } })
                    authBase
            (stAfterInput, _) <- runUpdateStep envMock (DocumentsAct (UpdateListSearchInput "new")) stWithStaleMatch
            wsField (.organize.savedSearch.listSearchMatches) stAfterInput `shouldBe` Just Map.empty

            -- 2. Major #2: Failed document load clears pendingSearchJump so later plain open never triggers stale jump
            (envFailDoc, _, failCmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 500 "{\"error\":\"internal_error\",\"message\":\"boom\"}")))
            let stBeforeFail :: ClientState
                stBeforeFail = withWs (\ ws -> ws { list = ws.list { filterState = defaultFilterState { searchInput = "\"hello world\"" } } }) authBase
            (stAfterFail, _) <- runActionQueue envFailDoc [DocumentsAct (RequestOpenSearchResult docQ.id)] stBeforeFail
            wsField (.organize.savedSearch.pendingSearchJump) stAfterFail `shouldBe` Just Nothing

            -- Quoted phrase and literal "-draft" term resolve body line without re-parsing when listSearchMatches lacks firstHitLine
            (envDocQ, _, docQCmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict docQ))))
            (stQuoted, _) <- runActionQueue envDocQ [DocumentsAct (RequestOpenSearchResult docQ.id)] stBeforeFail
            wsField (.editor.searchPanel.query) stQuoted `shouldBe` Just "hello world"
            cmdsQuoted <- readIORef docQCmdRef
            cmdsQuoted `shouldContain` [CmdScrollToLine 4 False]

            writeIORef docQCmdRef []
            let stHyphenSearch :: ClientState
                stHyphenSearch = withWs (\ ws -> ws { list = ws.list { filterState = defaultFilterState { searchInput = "\"-draft\"" } } }) authBase
            (stHyphen, _) <- runActionQueue envDocQ [DocumentsAct (RequestOpenSearchResult docQ.id)] stHyphenSearch
            wsField (.editor.searchPanel.query) stHyphen `shouldBe` Just "-draft"
            cmdsHyphen <- readIORef docQCmdRef
            cmdsHyphen `shouldContain` [CmdScrollToLine 3 False]

            -- Plain RequestOpenDocument after stale pendingSearchJump for the same docId clears it without jumping
            writeIORef failCmdRef []
            let stStaleSameId :: ClientState
                stStaleSameId = withWs
                    (\ ws -> ws { organize = ws.organize { savedSearch = ws.organize.savedSearch { pendingSearchJump = Just (PendingSearchJump docQ.id "stale-term" (Just 2)) } } })
                    authBase
            (stPlainOpen, _) <- runActionQueue envDocQ [DocumentsAct (RequestOpenDocument docQ.id)] stStaleSameId
            wsPlainOpen <- expectWorkspace stPlainOpen
            wsPlainOpen.organize.savedSearch.pendingSearchJump `shouldBe` Nothing
            wsPlainOpen.editor.searchPanel.isOpen `shouldBe` False

            -- 3. Format switch Markdown (ModePreview) -> PlainText keeps ModePreview & re-evaluates preview search (M67 Phase 1)
            writeIORef cmdRef []
            let stPrevSearch :: ClientState
                stPrevSearch = withEditorDoc docQ
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { editorViewMode = ModePreview
                                , searchPanel    = emptySearchPanelState { isOpen = True, query = "target", matchCount = 1, activeMatch = 1 }
                                }
                            })
                        authBase
            (stPlainFmt, _) <- runActionQueue envMock [DocumentsAct (UpdateDraftFormat FormatPlainText)] stPrevSearch
            wsPlainFmt <- expectWorkspace stPlainFmt
            wsPlainFmt.editor.editorViewMode `shouldBe` ModePreview
            wsPlainFmt.editor.previewCache.cachedPreviewFormat `shouldBe` FormatPlainText
            cmdsFmt <- readIORef cmdRef
            cmdsFmt `shouldContain` [CmdScrollActivePreviewMatch]

            -- Opening another doc in ModeEdit while ModePreview had search open re-applies CodeMirror search
            docOther <- mkSampleDocument "doc-m65p2-other" "別文書"
            (envOther, _, otherCmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict docOther))))
            (stOpenedOther, _) <- runActionQueue envOther [DocumentsAct (RequestOpenDocument docOther.id)] stPrevSearch
            wsField (.editor.editorViewMode) stOpenedOther `shouldBe` Just ModeEdit
            cmdsOther <- readIORef otherCmdRef
            cmdsOther `shouldContain`
                [ CmdApplySearch EditorSearchParams
                    { query         = "target"
                    , replacement   = ""
                    , caseSensitive = False
                    , wholeWord     = False
                    , useRegex      = False
                    }
                ]

            -- Background body refresh (SelectedDocumentRefreshed) while in ModePreview re-syncs matchCount
            let docQRefreshed :: Document
                docQRefreshed = withDocBody (DocumentBody "target one\ntarget two\ntarget three") docQ
            wsPrevSearch <- expectWorkspace stPrevSearch
            (stRefreshed, _) <- runActionQueue envMock
                [ DocumentsAct (SelectedDocumentRefreshed stPrevSearch.device.authSessionSeq wsPrevSearch.editor.selectedRefreshSeq docQ.id (Right docQRefreshed)) ]
                stPrevSearch
            wsField (.editor.searchPanel.matchCount) stRefreshed `shouldBe` Just 3


    describe "M65 Phase 3: Quick Switcher full coverage, @ heading jump, : go-to-line, match highlight, and local MRU persistence" $ do
        it "resolves palette prefix modes (>/@/: including fullwidth) and parses go-to-line safely" $ do
            resolveEffectivePaletteInput PaletteModeQuickSwitcher "hello" `shouldBe` PaletteInputDocs "hello"
            resolveEffectivePaletteInput PaletteModeCommands "save" `shouldBe` PaletteInputCommands "save"
            resolveEffectivePaletteInput PaletteModeQuickSwitcher "> 保存" `shouldBe` PaletteInputCommands "保存"
            resolveEffectivePaletteInput PaletteModeQuickSwitcher "＞保存" `shouldBe` PaletteInputCommands "保存"
            resolveEffectivePaletteInput PaletteModeQuickSwitcher "@第二章" `shouldBe` PaletteInputHeadings "第二章"
            resolveEffectivePaletteInput PaletteModeCommands "＠ 序章" `shouldBe` PaletteInputHeadings "序章"
            resolveEffectivePaletteInput PaletteModeQuickSwitcher ":42" `shouldBe` PaletteInputGoToLine "42" (Just 42)
            resolveEffectivePaletteInput PaletteModeQuickSwitcher "：１２８" `shouldBe` PaletteInputGoToLine "１２８" (Just 128)
            resolveEffectivePaletteInput PaletteModeQuickSwitcher ":0" `shouldBe` PaletteInputGoToLine "0" Nothing
            resolveEffectivePaletteInput PaletteModeQuickSwitcher ":abc" `shouldBe` PaletteInputGoToLine "abc" Nothing
            parseGoToLineNumber " 007 " `shouldBe` Just 7
            parseGoToLineNumber "９９９９９９９９９９９９９" `shouldBe` Just 10000000
            parseGoToLineNumber "-3" `shouldBe` Nothing
            parseGoToLineNumber "" `shouldBe` Nothing

        it "highlights matched palette tokens accurately and preserves exact input text (QuickCheck)" $ do
            highlightPaletteText ["物語"] "秋の物語メモ"
                `shouldBe` [(False, "秋の"), (True, "物語"), (False, "メモ")]
            highlightPaletteText ["mru"] "MyRecentUpdate"
                `shouldBe` [(True, "M"), (False, "y"), (True, "R"), (False, "ecent"), (True, "U"), (False, "pdate")]
            highlightPaletteText ["abc"] "XYZ"
                `shouldBe` [(False, "XYZ")]
            highlightPaletteText [] "テスト"
                `shouldBe` [(False, "テスト")]

        it "preserves exact input text and non-empty segments in highlightPaletteText (QuickCheck)" $
            property $ \ (rawTokens :: [String]) (rawText :: String) ->
                let toks :: [Text]
                    toks = map Txt.pack (take 5 rawTokens)
                    txt :: Text
                    txt = Txt.pack rawText
                    segs :: [(Bool, Text)]
                    segs = highlightPaletteText toks txt
                in  Txt.concat (map snd segs) == txt
                        && not (any (Txt.null . snd) segs)

        it "ranks @ heading candidates and preserves server-matched body-only docs in Quick Switcher" $ do
            let headings :: [OutlineHeading]
                headings =
                    [ OutlineHeading 1 "序章 はじまり" "sec-1" 1
                    , OutlineHeading 2 "第二章 旅立ち" "sec-2" 12
                    , OutlineHeading 2 "第三章 帰還" "sec-3" 45
                    ]
                allRanked :: [QuickHeadingCandidate]
                allRanked = rankQuickHeadingCandidates "" (Just 1) headings
            map (\ c -> c.heading.sourceLine) allRanked `shouldBe` [1, 12, 45]
            map (.isActive) allRanked `shouldBe` [False, True, False]
            let filtered :: [QuickHeadingCandidate]
                filtered = rankQuickHeadingCandidates "旅立" (Just 1) headings
            map (\ c -> c.heading.sourceLine) filtered `shouldBe` [12]

            docTitleMatch <- mkSampleDocument "doc-qs-title" "月光プロトコル"
            docBodyOnly   <- mkSampleDocument "doc-qs-body"  "議事録ノート"
            let sTitle :: DocumentSummary
                sTitle = toDocumentSummary docTitleMatch
                sBody :: DocumentSummary
                sBody = toDocumentSummary docBodyOnly
                rankedWithSrv :: [QuickDocCandidate]
                rankedWithSrv = rankQuickDocCandidatesWithServerMatches
                    "月光"
                    jaMessages.untitledDocument
                    []
                    Nothing
                    Set.empty
                    (Set.singleton sBody.id)
                    [sTitle, sBody]
            map (\ c -> c.summary.id) rankedWithSrv `shouldBe` [sTitle.id, sBody.id]
            let rankedWithoutSrv :: [QuickDocCandidate]
                rankedWithoutSrv = rankQuickDocCandidates "月光" jaMessages.untitledDocument [] Nothing Set.empty [sTitle, sBody]
            map (\ c -> c.summary.id) rankedWithoutSrv `shouldBe` [sTitle.id]

        it "fetches full active documents in Quick Switcher beyond sidebar filter, guards stale responses, and highlights matches" $ do
            baseSt <- mkAuthenticatedState
            docSidebar <- mkSampleDocument "doc-side-only" "公開ドラフト"
            docHidden  <- mkSampleDocument "doc-other-folder" "別フォルダの秘伝書"
            let sideSum :: DocumentSummary
                sideSum = toDocumentSummary docSidebar
                hiddenSum :: DocumentSummary
                hiddenSum = toDocumentSummary docHidden
                allListResp :: DocumentListResponse
                allListResp = mkDocumentListResponse [sideSum, hiddenSum] 2
                searchListResp :: DocumentListResponse
                searchListResp = mkDocumentListResponse [hiddenSum] 1
            (envMock, reqRef, _) <- mkMockClientEnv $ \ req ->
                if "q=" `Txt.isInfixOf` req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict searchListResp)))
                    else pure (Right (mkHttpResponse 200 (encodeStrict allListResp)))
            let filteredSt :: ClientState
                filteredSt = withWs
                    (\ ws -> ws
                        { list = ws.list
                            { documentSummaries = [sideSum]
                            , filterState       = ws.list.filterState { searchInput = "公開" }
                            }
                        })
                    baseSt
            -- Opening Quick Switcher fetches GET /api/documents?limit=200 (unfiltered by sidebar!)
            (stOpened, _) <- runActionQueue envMock [PaletteAct OpenQuickSwitcher] filteredSt
            isCommandPaletteOpen stOpened `shouldBe` True
            wsField (.tools.quickPalette.paletteMode) stOpened `shouldBe` Just PaletteModeQuickSwitcher
            reqs1 <- readIORef reqRef
            length reqs1 `shouldBe` 1
            let firstUrl :: Text
                firstUrl = case reqs1 of
                    (r : _) -> r.url
                    []      -> ""
            Txt.isInfixOf "status=trashed" firstUrl `shouldBe` False
            Txt.isInfixOf "limit=200" firstUrl `shouldBe` True
            Txt.isInfixOf "q=" firstUrl `shouldBe` False
            -- Both sidebar doc and off-filter doc are now searchable in Quick Switcher!
            map (\ c -> c.summary.id) (buildQuickDocCandidates jaMessages stOpened)
                `shouldSatisfy` (\ ids -> hiddenSum.id `elem` ids && sideSum.id `elem` ids)

            -- Typing a query triggers debounced server FTS5 query and renders <mark class="tt-palette-match-mark">
            (stTyped, _) <- runActionQueue envMock [PaletteAct (UpdateCommandPaletteQuery "秘伝")] stOpened
            reqs2 <- readIORef reqRef
            any (\ r -> Txt.isInfixOf "q=" r.url) reqs2 `shouldBe` True
            let htmlPalette :: Text
                htmlPalette = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTyped (viewClient jaMessages stTyped)))
            Txt.isInfixOf "tt-palette-match-mark" htmlPalette `shouldBe` True
            Txt.isInfixOf "別フォルダの" htmlPalette `shouldBe` True

            -- Stale QuickSwitcherDocsLoaded response with older reqSeq is ignored
            let staleResp :: DocumentListResponse
                staleResp = mkDocumentListResponse [sideSum] 1
            wsTyped <- expectWorkspace stTyped
            (stAfterStale, _) <- runActionQueue envMock
                [ PaletteAct (QuickSwitcherDocsLoaded stTyped.device.authSessionSeq (mkReqSeq (wsTyped.tools.quickPalette.quickSwitcherReqSeq.unWrap - 1)) "old" (Right staleResp)) ]
                stTyped
            wsField (.tools.quickPalette.quickSwitcherDocs) stAfterStale `shouldBe` Just wsTyped.tools.quickPalette.quickSwitcherDocs

        it "supports @ heading jump, : go-to-line with clamping/preview expansion, and status bar click entry" $ do
            baseSt <- mkAuthenticatedState
            let manyBlocksBody :: Text
                manyBlocksBody =
                    Txt.intercalate "\n\n"
                        ( [ "# 第一章 はじめに"
                          , "導入段落です。"
                          ]
                            <> [ "段落 " <> Txt.pack (show i) | i <- [1 .. 260 :: Int] ]
                            <> [ "## 終章 クライマックス"
                               , "最終行テキスト"
                               ]
                        )
            docLong <- withDocBody (DocumentBody manyBlocksBody) <$> mkSampleDocument "doc-long-jump" "長編テスト"
            (envMock, _, cmdRef) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 "{}")))
            let totalLines :: Int
                totalLines = length (Txt.lines manyBlocksBody)
                stDoc :: ClientState
                stDoc = mapActiveEditor
                    (\ ed -> ed { editorStats = emptyEditorStats { lineCount = totalLines, cursorLine = 1, cursorCol = 1 } })
                    $ withEditorDoc docLong
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor
                                { editorViewMode = ModePreview
                                , previewCache   = ws.editor.previewCache { previewRenderLimit = defaultPreviewRenderLimit }
                                }
                            })
                        baseSt

            -- 1. Status bar renders clickable .tt-status-cursor-btn and clicking opens ':' palette
            let editorHtml :: Text
                editorHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stDoc (viewClient jaMessages stDoc)))
            Txt.isInfixOf "tt-status-cursor-btn" editorHtml `shouldBe` True
            (stGoToOpen, _) <- runActionQueue envMock [PaletteAct OpenGoToLinePalette] stDoc
            isCommandPaletteOpen stGoToOpen `shouldBe` True
            wsField (.tools.quickPalette.commandPaletteQuery) stGoToOpen `shouldBe` Just ":"
            cmdsOpen <- readIORef cmdRef
            (CmdFocusCommandPaletteInput `elem` cmdsOpen) `shouldBe` True

            -- 2. Typing ':99999' clamps to totalLines, expands previewRenderLimit, closes palette, and emits CmdScrollToLine
            writeIORef cmdRef []
            (stGoToTyped, _) <- runActionQueue envMock [PaletteAct (UpdateCommandPaletteQuery ":99999")] stGoToOpen
            let goToHtml :: Text
                goToHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stGoToTyped (viewClient jaMessages stGoToTyped)))
            Txt.isInfixOf (Txt.pack (show totalLines)) goToHtml `shouldBe` True
            (stJumped, _) <- runActionQueue envMock [PaletteAct PaletteConfirmSelection] stGoToTyped
            isCommandPaletteOpen stJumped `shouldBe` False
            (activeEditorStatsOrEmpty stJumped).cursorLine `shouldBe` totalLines
            wsField (.editor.previewCache.previewRenderLimit) stJumped `shouldBe` Just maxBound
            cmdsJump <- readIORef cmdRef
            let isTargetScrollCmd :: EditorCommand -> Bool
                isTargetScrollCmd (CmdScrollToLine ln _) = ln == totalLines
                isTargetScrollCmd _                      = False
            any isTargetScrollCmd cmdsJump `shouldBe` True

            -- 3. Typing '@終章' filters Markdown headings and confirming jumps + closes palette
            writeIORef cmdRef []
            (stHeadOpen, _) <- runActionQueue envMock [PaletteAct OpenQuickSwitcher, PaletteAct (UpdateCommandPaletteQuery "@終章")] stDoc
            let headCands :: [QuickHeadingCandidate]
                headCands = buildQuickHeadingCandidates stHeadOpen "終章"
            length headCands `shouldBe` 1
            let headHtml :: Text
                headHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stHeadOpen (viewClient jaMessages stHeadOpen)))
            Txt.isInfixOf "tt-palette-heading-level" headHtml `shouldBe` True
            Txt.isInfixOf "H2" headHtml `shouldBe` True
            (stHeadJumped, _) <- runActionQueue envMock [PaletteAct PaletteConfirmSelection] stHeadOpen
            isCommandPaletteOpen stHeadJumped `shouldBe` False
            wsField (.editor.previewCache.previewRenderLimit) stHeadJumped `shouldBe` Just maxBound
            cmdsHead <- readIORef cmdRef
            let isAnyScrollLineCmd :: EditorCommand -> Bool
                isAnyScrollLineCmd CmdScrollToLine{} = True
                isAnyScrollLineCmd _                 = False
                isAnyPreviewAnchorCmd :: EditorCommand -> Bool
                isAnyPreviewAnchorCmd CmdScrollPreviewToAnchor{} = True
                isAnyPreviewAnchorCmd _                          = False
            any isAnyScrollLineCmd cmdsHead `shouldBe` True
            any isAnyPreviewAnchorCmd cmdsHead `shouldBe` True

            -- 4. AppCmdGoToLine from Command Palette switches into ':' mode
            (stFromCmd, _) <- runActionQueue envMock [PaletteAct ToggleCommandPalette, PaletteAct (ExecutePaletteAppCommand AppCmdGoToLine)] stDoc
            isCommandPaletteOpen stFromCmd `shouldBe` True
            wsField (.tools.quickPalette.commandPaletteQuery) stFromCmd `shouldBe` Just ":"

        it "persists device-local recentDocIds in dedicated user_local_state store without rewriting user_ext_prefs, marking prefsDirty, or pushing to M54 server prefs" $ do
            baseSt <- mkAuthenticatedState
            uidAlice <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-mru-1" "文書1"
            doc2 <- mkSampleDocument "doc-mru-2" "文書2"
            doc3 <- mkSampleDocument "doc-mru-3" "文書3"
            -- JSON roundtrip via unified FFI envelope & empty/null fallback
            let encodedLocal :: Text
                encodedLocal = encodeUserLocalStateJson uidAlice [doc2.id, doc1.id]
                wrappedMru :: Text
                wrappedMru = "{\"ok\":true,\"data\":" <> encodedLocal <> "}"
            decodeUserLocalStateJson wrappedMru
                `shouldBe` Right [doc2.id, doc1.id]
            decodeUserLocalStateJson "{\"ok\":true,\"data\":null}"
                `shouldBe` Right []
            -- sanitizeRecentDocIds deduplicates and caps at maxRecentDocuments (32)
            manyIds <- traverse (\ i -> expectRight (mkDocumentId ("doc-cap-" <> Txt.pack (show i)))) [1 .. 40 :: Int]
            length (sanitizeRecentDocIds (doc1.id : doc1.id : manyIds)) `shouldBe` maxRecentDocuments

            -- Live MVU persistence: selecting a doc writes ONLY putRecentDocIds (zero putUserExtensionPrefs, prefsDirty=False, zero PUT /preferences)
            savedPrefsRef <- newIORef ([] :: [(UserId, UserExtensionPrefs)])
            savedRecentRef <- newIORef ([] :: [(UserId, [DocumentId])])
            (envBase, reqRef, _) <- mkMockClientEnv $ \ req ->
                if "/api/documents/" `Txt.isInfixOf` req.url
                    then pure (Right (mkHttpResponse 200 (encodeStrict doc2)))
                    else pure (Right (mkHttpResponse 200 "{}"))
            let env :: ClientEnv
                env = envBase
                    { offlineStore = envBase.offlineStore
                        { putUserExtensionPrefs = \ u p -> modifyIORef' savedPrefsRef (<> [(u, p)])
                        , putRecentDocIds       = \ u ids -> modifyIORef' savedRecentRef (<> [(u, ids)])
                        }
                    }
                stReady :: ClientState
                stReady = withWs
                    (\ ws -> ws
                        { tools   = ws.tools { quickPalette = (setRecentDocIds [doc1.id] ws.tools.quickPalette) { localRecentLoaded = True } }
                        , account = ws.account
                            { prefsSync = ws.account.prefsSync
                            { prefsLocalLoaded  = True
                            , prefsLocalLoading = False
                            , prefsDirty        = False
                            }
                            }
                        })
                    baseSt
            (stAfterOpen, _) <- runActionQueue env [DocumentsAct (RequestOpenDocument doc2.id)] stReady
            wsAfterOpen <- expectWorkspace stAfterOpen
            wsAfterOpen.tools.quickPalette.recentDocIds `shouldBe` [doc2.id, doc1.id]
            wsAfterOpen.account.prefsSync.prefsDirty `shouldBe` False
            readIORef savedPrefsRef `shouldReturn` []
            savedRecent <- readIORef savedRecentRef
            take 1 (map snd (reverse savedRecent)) `shouldBe` [[doc2.id, doc1.id]]
            reqs <- readIORef reqRef
            any (\ r -> r.method == MethodPut && "/preferences" `Txt.isInfixOf` r.url) reqs `shouldBe` False

            -- Reload via RecentDocIdsLoaded merges early-boot recentDocIds ahead of stored ones
            writeIORef savedRecentRef []
            let stBoot :: ClientState
                stBoot = withWs
                    (\ ws -> ws
                        { tools   = ws.tools { quickPalette = (setRecentDocIds [doc3.id] ws.tools.quickPalette) { localRecentLoaded = False } }
                        , account = ws.account
                            { prefsSync = ws.account.prefsSync
                            { prefsLocalLoaded  = False
                            , prefsLocalLoading = True
                            }
                            }
                        })
                    baseSt
            (stReloaded, _) <- runActionQueue env
                [ PrefsSyncAct (RecentDocIdsLoaded stBoot.device.authSessionSeq uidAlice (Right [doc2.id, doc1.id])) ]
                stBoot
            wsReloaded <- expectWorkspace stReloaded
            wsReloaded.tools.quickPalette.recentDocIds `shouldBe` [doc3.id, doc2.id, doc1.id]
            wsReloaded.tools.quickPalette.localRecentLoaded `shouldBe` True
            wsReloaded.account.prefsSync.prefsDirty `shouldBe` False
            readIORef savedPrefsRef `shouldReturn` []
            bootSaved <- readIORef savedRecentRef
            map snd bootSaved `shouldBe` [[doc3.id, doc2.id, doc1.id]]

        it "guards Quick Switcher in-flight clear/mode-switch, offline/deleted doc resurrection, and mobile @ heading confirmation" $ do
            baseSt <- mkAuthenticatedState
            uidAlice <- mkSampleUserId "user-alice"
            docA <- mkSampleDocument "doc-qs-race-a" "通常文書A"
            docB <- mkSampleDocument "doc-qs-race-b" "検索対象B"
            let sumA :: DocumentSummary
                sumA = toDocumentSummary docA
                sumB :: DocumentSummary
                sumB = toDocumentSummary docB
            (envMock, _, _) <- mkMockClientEnv (\ _ -> pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sumA, sumB] 2)))))

            -- 1. Clearing query to "" while a filtered search request is in flight invalidates its seq and keeps all docs
            let stInFlight :: ClientState
                stInFlight = withWs
                    (\ ws -> ws
                        { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                        , tools = ws.tools
                            { quickPalette = ws.tools.quickPalette
                            { paletteMode              = PaletteModeQuickSwitcher
                            , commandPaletteQuery      = "検索対象"
                            , quickSwitcherDocs        = [sumA, sumB]
                            , quickSwitcherSearchQuery = ""
                            , quickSwitcherLoading     = True
                            , quickSwitcherReqSeq      = mkReqSeq 5
                            }
                            }
                        })
                    baseSt
            (stCleared, _) <- runActionQueue envMock [PaletteAct (UpdateCommandPaletteQuery "")] stInFlight
            wsCleared <- expectWorkspace stCleared
            wsCleared.tools.quickPalette.quickSwitcherLoading `shouldBe` False
            wsCleared.tools.quickPalette.quickSwitcherReqSeq `shouldSatisfy` (> mkReqSeq 5)
            -- Late filtered response with reqSeq=5 is discarded; full list [sumA, sumB] stays intact
            (stAfterLate, _) <- runActionQueue envMock
                [ PaletteAct (QuickSwitcherDocsLoaded stCleared.device.authSessionSeq (mkReqSeq 5) "検索対象" (Right (mkDocumentListResponse [sumB] 1))) ]
                stCleared
            wsField (map (.id) . (.tools.quickPalette.quickSwitcherDocs)) stAfterLate `shouldBe` Just [sumA.id, sumB.id]

            -- 2. Closing palette clears quickSwitcherDocs; offline hides stale quickSwitcherDocs; TabDocDeleted removes deleted doc
            (stClosed, _) <- runActionQueue envMock [PaletteAct CloseCommandPalette] stAfterLate
            wsClosed <- expectWorkspace stClosed
            wsClosed.tools.quickPalette.quickSwitcherDocs `shouldBe` []
            wsClosed.tools.quickPalette.quickSwitcherSearchQuery `shouldBe` ""
            let stOfflineStale :: ClientState
                stOfflineStale = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { list = ws.list { documentSummaries = [] } }) stAfterLate
            buildQuickDocCandidates jaMessages stOfflineStale `shouldBe` []
            (stAfterTabDel, _) <- runActionQueue envMock
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted uidAlice docB.id (TabSoftDelete (Just sampleUtcTime)))) ]
                stAfterLate
            wsField (map (.id) . (.tools.quickPalette.quickSwitcherDocs)) stAfterTabDel `shouldBe` Just [sumA.id]

            -- 3. Confirming '@' heading via PaletteConfirmSelection from PaneList switches to PaneEditor and closes side panels
            docMd <- withDocBody (DocumentBody "# 第一章\n本文\n## 第二章\n続き") <$> mkSampleDocument "doc-qs-mob-head" "モバイル見出し"
            let stMobHead :: ClientState
                stMobHead = withEditorDoc docMd
                    $ withWs
                        (\ ws -> ws
                            { editor = ws.editor { mobilePane = PaneList }
                            , ui     = ws.ui { activeModal = Just ModalCommandPalette }
                            , tools  = ws.tools
                                { quickPalette = ws.tools.quickPalette
                                { paletteMode         = PaletteModeQuickSwitcher
                                , commandPaletteQuery = "@第二章"
                                , quickSwitcherDocs   = [sumA]
                                , quickSwitcherReqSeq = mkReqSeq 3
                                , quickSwitcherDebSeq = mkReqSeq 4
                                }
                                }
                            })
                        baseSt
            (stMobAfter, _) <- runActionQueue envMock [PaletteAct PaletteConfirmSelection] stMobHead
            isCommandPaletteOpen stMobAfter `shouldBe` False
            wsMobAfter <- expectWorkspace stMobAfter
            wsMobAfter.editor.mobilePane `shouldBe` PaneEditor
            settingsModalTabMaybe stMobAfter `shouldBe` Nothing
            wsMobAfter.tools.quickPalette.quickSwitcherDocs `shouldBe` []
            wsMobAfter.tools.quickPalette.quickSwitcherReqSeq `shouldSatisfy` (> mkReqSeq 3)
            wsMobAfter.tools.quickPalette.quickSwitcherDebSeq `shouldSatisfy` (> mkReqSeq 4)


    describe "M66 Phase 1: Batch operations, folder management, tag counts & management" $ do
        it "builds REST requests for batch mutate, folder rename/delete, and slash-safe tag rename/delete" $ do
            csrf <- mkSampleCsrfToken
            docId1 <- expectRight (mkDocumentId "doc-m66-req-1")
            fpFrom <- expectRight (mkFolderPath "novel/ch1")
            fpTo   <- expectRight (mkFolderPath "novel/part1")
            tagNormal <- expectRight (mkTag "設定")
            tagSlash  <- expectRight (mkTag "C/C++")
            tagMerged <- expectRight (mkTag "プログラミング")

            batchReq <- expectRight $ buildBatchMutateDocumentsRequest defaultApiBaseUrl csrf
                (DocumentBatchRequest [docId1] (BatchSetFolder (Just fpTo)))
            batchReq.method `shouldBe` MethodPost
            batchReq.url `shouldBe` "/api/documents/batch"
            lookup csrfHeaderName batchReq.headers `shouldBe` Just (toText csrf)

            renameFolderReq <- expectRight $ buildRenameFolderRequest defaultApiBaseUrl csrf (RenameFolderRequest fpFrom fpTo)
            renameFolderReq.method `shouldBe` MethodPost
            renameFolderReq.url `shouldBe` "/api/folders/rename"

            let deleteFolderReq :: HttpRequest
                deleteFolderReq = buildDeleteFolderRequest defaultApiBaseUrl csrf (DeleteFolderRequest fpFrom FolderDeleteMoveToRoot)
            deleteFolderReq.method `shouldBe` MethodPost
            deleteFolderReq.url `shouldBe` "/api/folders/delete"

            renameTagReq <- expectRight $ buildRenameTagRequest defaultApiBaseUrl csrf (RenameTagRequest tagSlash tagMerged)
            renameTagReq.method `shouldBe` MethodPost
            renameTagReq.url `shouldBe` "/api/tags/rename"

            let deleteNormalReq :: HttpRequest
                deleteNormalReq = buildDeleteTagRequest defaultApiBaseUrl csrf tagNormal
            deleteNormalReq.method `shouldBe` MethodPost
            deleteNormalReq.url `shouldBe` "/api/tags/delete"
            lookup csrfHeaderName deleteNormalReq.headers `shouldBe` Just (toText csrf)
            (deleteNormalReq.body >>= Aeson.decodeStrict') `shouldBe` Just (Aeson.object ["tag" Aeson..= tagNormal])

            let deleteSlashReq :: HttpRequest
                deleteSlashReq = buildDeleteTagRequest defaultApiBaseUrl csrf tagSlash
            deleteSlashReq.method `shouldBe` MethodPost
            deleteSlashReq.url `shouldBe` "/api/tags/delete"
            (deleteSlashReq.body >>= Aeson.decodeStrict') `shouldBe` Just (Aeson.object ["tag" Aeson..= tagSlash])

            tagDot <- expectRight (mkTag ".")
            tagDotDot <- expectRight (mkTag "..")
            tagBackslash <- expectRight (mkTag "a\\b")
            (buildDeleteTagRequest defaultApiBaseUrl csrf tagDot).url `shouldBe` "/api/tags/delete"
            ((buildDeleteTagRequest defaultApiBaseUrl csrf tagDot).body >>= Aeson.decodeStrict') `shouldBe` Just (Aeson.object ["tag" Aeson..= tagDot])
            (buildDeleteTagRequest defaultApiBaseUrl csrf tagDotDot).url `shouldBe` "/api/tags/delete"
            ((buildDeleteTagRequest defaultApiBaseUrl csrf tagDotDot).body >>= Aeson.decodeStrict') `shouldBe` Just (Aeson.object ["tag" Aeson..= tagDotDot])
            (buildDeleteTagRequest defaultApiBaseUrl csrf tagBackslash).url `shouldBe` "/api/tags/delete"
            ((buildDeleteTagRequest defaultApiBaseUrl csrf tagBackslash).body >>= Aeson.decodeStrict') `shouldBe` Just (Aeson.object ["tag" Aeson..= tagBackslash])

        it "handles multi-select UI, 200-doc cap, batch mutations, trash batch chunking, and offline guard" $ do
            baseSt <- mkAuthenticatedState
            uidAlice <- mkSampleUserId "user-alice"
            doc1 <- mkSampleDocument "doc-m66-b1" "一括対象1"
            doc2 <- mkSampleDocument "doc-m66-b2" "一括対象2"
            fpDest <- expectRight (mkFolderPath "archive/2026")
            tagNew <- expectRight (mkTag "重要")

            let sum1 :: DocumentSummary
                sum1 = toDocumentSummary doc1

                sum2 :: DocumentSummary
                sum2 = toDocumentSummary doc2

                trashSum1 :: DocumentSummary
                trashSum1 = toDocumentSummary (withDocDeletedAt (Just sampleUtcTime) doc1)

            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents/batch") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (DocumentBatchResponse [doc1.id, doc2.id] []))))
                (MethodGet, url)
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sum1, sum2] 2))))
                    | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse [TagCountEntry tagNew (clampNonNegativeInt 2)]))))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleFolderListResponse [fpDest]))))
                _ -> pure (Left "unexpected")

            let stInit :: ClientState
                stInit = withEditorDoc doc1
                    $ withWs
                        (\ ws -> ws
                            { list  = ws.list
                                { documentSummaries = [sum1, sum2]
                                , totalDocuments    = 2
                                }
                            , cache = ws.cache { cachedDocLru = lruCacheSingleton doc1.id (CachedDocument uidAlice doc1 sampleUtcTime) }
                            , tools = ws.tools { quickPalette = setRecentDocIds [doc1.id, doc2.id] ws.tools.quickPalette }
                            })
                        baseSt

            -- 1. Toggle bulk select mode & select all visible
            (stBulk, _) <- runActionQueue env
                [ BulkOrganizeAct BulkToggleSelectMode
                , BulkOrganizeAct BulkSelectAllVisible
                ]
                stInit
            wsBulk <- expectWorkspace stBulk
            wsBulk.organize.bulkOrganize.bulkSelectMode `shouldBe` True
            wsBulk.organize.bulkOrganize.selectedDocIds `shouldBe` Set.fromList [doc1.id, doc2.id]

            let bulkHtml :: Text
                bulkHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stBulk (viewClient jaMessages stBulk)))
            bulkHtml `shouldSatisfy` Txt.isInfixOf "tt-bulk-action-bar"
            bulkHtml `shouldSatisfy` Txt.isInfixOf "tt-doc-select-checkbox"
            bulkHtml `shouldSatisfy` Txt.isInfixOf ("2" <> jaMessages.organizeUi.bulkSelectedCountSuffix)

            -- 2. 200-doc cap enforced on BulkToggleDoc
            extraIds <- mapM (\ i -> expectRight (mkDocumentId ("doc-m66-cap-" <> Txt.pack (show i)))) [1 .. maxBatchDocumentIds]
            overflowId <- expectRight (mkDocumentId "doc-m66-cap-overflow")
            let cappedSet :: Set.Set DocumentId
                cappedSet = Set.fromList extraIds

                stAtCap :: ClientState
                stAtCap = withWs (\ ws -> ws { organize = ws.organize { bulkOrganize = ws.organize.bulkOrganize { selectedDocIds = cappedSet } } }) stBulk
            (stOver, _) <- runActionQueue env [BulkOrganizeAct (BulkToggleDoc overflowId)] stAtCap
            wsField (Set.size . (.organize.bulkOrganize.selectedDocIds)) stOver `shouldBe` Just maxBatchDocumentIds
            statusNoticeMessage stOver `shouldBe` Just jaMessages.organizeUi.bulkSelectLimitNotice

            -- 3. Batch add tags rejects empty input cleanly
            (stEmptyTagErr, _) <- runActionQueue env
                [ BulkOrganizeAct (BulkSetPanel BulkPanelAddTags)
                , BulkOrganizeAct (BulkUpdateTagsInput "  ")
                , BulkOrganizeAct BulkSubmitAddTags
                ]
                stBulk
            stEmptyTagErr.device.lastError `shouldBe` Just (formatValidationError jaMessages (QueryValError EmptyBatchTags))

            -- 4. Batch soft delete hits POST /api/documents/batch, clears selected doc/cache/MRU & selection
            writeIORef reqRef []
            (stAfterSoft, _) <- runActionQueue env [BulkOrganizeAct BulkSubmitSoftDelete] stBulk
            reqsSoft <- readIORef reqRef
            any (\ r -> r.method == MethodPost && r.url == "/api/documents/batch") reqsSoft `shouldBe` True
            selectedDocumentMaybe stAfterSoft `shouldBe` Nothing
            wsAfterSoft <- expectWorkspace stAfterSoft
            lruMember doc1.id wsAfterSoft.cache.cachedDocLru `shouldBe` False
            wsAfterSoft.tools.quickPalette.recentDocIds `shouldBe` []
            Set.null wsAfterSoft.organize.bulkOrganize.selectedDocIds `shouldBe` True

            -- 5. Offline guard blocks batch mutation with clear error
            let stOffline :: ClientState
                stOffline = withDev (\ d -> d { networkStatus = NetworkOffline }) stBulk
            (stOffErr, _) <- runActionQueue env [BulkOrganizeAct BulkSubmitSoftDelete] stOffline
            stOffErr.device.lastError `shouldBe` Just jaMessages.organizeUi.errBulkRequiresOnline

            -- 6. Trash two-step permanent delete modal & confirmation
            let stTrashBulk :: ClientState
                stTrashBulk = withWs
                    (\ ws -> ws
                        { list     = ws.list
                            { filterState       = withFilterStatus StatusTrashed ws.list.filterState
                            , documentSummaries = [trashSum1]
                            , totalDocuments    = 1
                            }
                        , organize = ws.organize
                            { bulkOrganize = ws.organize.bulkOrganize
                            { bulkSelectMode = True
                            , selectedDocIds = Set.singleton doc1.id
                            }
                            }
                        })
                    baseSt
            (stConfirmOpen, _) <- runActionQueue env [BulkOrganizeAct BulkRequestPermanentDelete] stTrashBulk
            isConfirmBulkPermanentDeleteOpen stConfirmOpen `shouldBe` True
            let modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stConfirmOpen (viewClient jaMessages stConfirmOpen)))
            modalHtml `shouldSatisfy` Txt.isInfixOf jaMessages.organizeUi.confirmBulkPermanentDelTitle

            -- 7. Trash bulk operation (BulkTrashTargetsLoaded) dispatches POST /api/documents/batch
            writeIORef reqRef []
            let stTrashOp :: ClientState
                stTrashOp = withWs
                    (\ ws -> ws
                        { transfer = ws.transfer
                            { bulkTrash = ws.transfer.bulkTrash
                            { isBulkTrashMutating = True
                            , bulkTrashSeq        = mkReqSeq 7
                            }
                            }
                        })
                    stTrashBulk
            (stTrashDone, _) <- runActionQueue env
                [ DocumentsAct (BulkTrashTargetsLoaded stTrashOp.device.authSessionSeq (mkReqSeq 7) True (Right [doc1.id, doc2.id])) ]
                stTrashOp
            reqsTrash <- readIORef reqRef
            any (\ r -> r.method == MethodPost && r.url == "/api/documents/batch") reqsTrash `shouldBe` True
            wsField (.transfer.bulkTrash.isBulkTrashMutating) stTrashDone `shouldBe` Just False

        it "supports creating documents in a folder, folder rename/delete with filter remap, and tag counts/management" $ do
            baseSt <- mkAuthenticatedState
            uidAlice <- mkSampleUserId "user-alice"
            fpOld <- expectRight (mkFolderPath "novel/ch1")
            fpSub <- expectRight (mkFolderPath "novel/ch1/scene1")
            fpNew <- expectRight (mkFolderPath "story/part1")
            fpSubExpected <- expectRight (mkFolderPath "story/part1/scene1")
            tagOld <- expectRight (mkTag "C/C++")
            tagNew <- expectRight (mkTag "Rust")
            tagOther <- expectRight (mkTag "メモ")
            tagSetOld <- expectRight (mkTagSet [tagOld])

            docBase <- mkSampleDocument "doc-m66-ft-1" "章メモ"
            let docInFolder :: Document
                docInFolder = withDocumentSummary (\ sm -> sm { folder = Just fpSub, tags = tagSetOld, lifecycle = sm.lifecycle }) docBase
                sumInFolder :: DocumentSummary
                sumInFolder = toDocumentSummary docInFolder

            -- Offline tag counts helper
            let offlineCounts :: Map.Map Tag Int
                offlineCounts = collectCachedTagCountsByStatus uidAlice StatusActive
                    (Map.singleton docInFolder.id (CachedDocumentSummary uidAlice sumInFolder sampleUtcTime))
            Map.lookup tagOld offlineCounts `shouldBe` Just 1

            (env, reqRef, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents") ->
                    pure (Right (mkHttpResponse 201 (encodeStrict docInFolder)))
                (MethodPost, "/api/folders/rename") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (FolderMutationResponse (clampNonNegativeInt 1)))))
                (MethodPost, "/api/folders/delete") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (FolderMutationResponse (clampNonNegativeInt 1)))))
                (MethodPost, "/api/tags/rename") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TagMutationResponse (clampNonNegativeInt 1)))))
                (MethodPost, "/api/tags/delete") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TagMutationResponse (clampNonNegativeInt 1)))))
                (MethodGet, url)
                    | "/api/documents/" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict docInFolder)))
                    | "/api/documents" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [sumInFolder] 1))))
                    | "/api/tags" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (TagListResponse [TagCountEntry tagNew (clampNonNegativeInt 3), TagCountEntry tagOther (clampNonNegativeInt 1)]))))
                    | "/api/folders" `Txt.isPrefixOf` url ->
                        pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleFolderListResponse [fpNew]))))
                _ -> pure (Left ("unexpected: " <> req.url))

            -- 1. Create document in folder (dirty guard sets NavCreateInFolder; clean creates with folder)
            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { metaDirty = True })
                    $ withEditorDocAndDraft docInFolder (withDraftTitle "未保存タイトル" (draftFromDocument docInFolder)) baseSt
            (stGuard, _) <- runActionQueue env [DocumentsAct (RequestCreateDocumentInFolder fpOld)] stDirty
            pendingNavigationMaybe stGuard `shouldBe` Just (NavCreateInFolder fpOld)

            writeIORef reqRef []
            (stCreated, _) <- runActionQueue env [DocumentsAct (RequestCreateDocumentInFolder fpOld)] baseSt
            reqsCreate <- readIORef reqRef
            let createBodies :: [Text]
                createBodies = [ maybe "" TxtEnc.decodeUtf8Lenient r.body | r <- reqsCreate, r.method == MethodPost && r.url == "/api/documents" ]
            any (Txt.isInfixOf "novel/ch1") createBodies `shouldBe` True
            wsField (.list.isCreatingDocument) stCreated `shouldBe` Just False

            -- 2. Folder rename remaps descendant folderSelection & collapsedFolders
            let stFolderBase :: ClientState
                stFolderBase = withWs
                    (\ ws -> ws
                        { list     = ws.list { filterState = ws.list.filterState { folderSelection = FolderSelectPath fpSub } }
                        , organize = ws.organize
                            { collapsedFolders            = Set.singleton fpOld
                            , availableFolders            = [fpOld, fpSub]
                            , folderCountsResponse        = mkSimpleFolderListResponse [fpOld, fpSub]
                            , listFiltersExpandedOverride = Just True
                            }
                        })
                    baseSt
            (stRenamedFolder, _) <- runActionQueue env
                [ BulkOrganizeAct (BulkOpenFolderManage fpOld)
                , BulkOrganizeAct (BulkUpdateFolderRenameInput (toText fpNew))
                , BulkOrganizeAct BulkSubmitRenameFolder
                ]
                stFolderBase
            wsRenamedFolder <- expectWorkspace stRenamedFolder
            wsRenamedFolder.list.filterState.folderSelection `shouldBe` FolderSelectPath fpSubExpected
            Set.member fpNew wsRenamedFolder.organize.collapsedFolders `shouldBe` True
            wsRenamedFolder.organize.bulkOrganize.managingFolder `shouldBe` Nothing

            -- 3. Folder delete (trash_documents) resets folderSelection to FolderSelectAll & clears selected doc inside folder
            let stDelFolderBase :: ClientState
                stDelFolderBase = withEditorDoc docInFolder stFolderBase
            (stDeletedFolder, _) <- runActionQueue env
                [ BulkOrganizeAct (BulkOpenFolderManage fpOld)
                , BulkOrganizeAct BulkRequestDeleteFolderTrash
                , BulkOrganizeAct BulkConfirmDeleteFolderTrash
                ]
                stDelFolderBase
            wsField (.list.filterState.folderSelection) stDeletedFolder `shouldBe` Just FolderSelectAll
            selectedDocumentMaybe stDeletedFolder `shouldBe` Nothing

            -- 4. Tag counts display & tag rename/merge remaps selectedTags deduplicated + slash-tag delete body
            let stTagBase :: ClientState
                stTagBase = applyTagsResult
                    (Right (TagListResponse [TagCountEntry tagOld (clampNonNegativeInt 2), TagCountEntry tagNew (clampNonNegativeInt 3)]))
                    (withWs
                        (\ ws -> ws
                            { list     = ws.list { filterState = ws.list.filterState { tagSelection = mkTagsFilter [tagOld, tagNew] } }
                            , organize = ws.organize { listFiltersExpandedOverride = Just True }
                            })
                        baseSt)
            wsField (Map.lookup tagOld . (.organize.availableTagCounts)) stTagBase `shouldBe` Just (Just 2)
            let tagViewHtml :: Text
                tagViewHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stTagBase (viewClient jaMessages stTagBase)))
            tagViewHtml `shouldSatisfy` Txt.isInfixOf "#C/C++ (2)"
            tagViewHtml `shouldSatisfy` Txt.isInfixOf "tt-tag-manager-toggle-btn"

            (stRenamedTag, _) <- runActionQueue env
                [ BulkOrganizeAct BulkToggleTagManager
                , BulkOrganizeAct (BulkSelectManageTag tagOld)
                , BulkOrganizeAct (BulkUpdateTagRenameInput (toText tagNew))
                , BulkOrganizeAct BulkSubmitRenameTag
                ]
                stTagBase
            wsField (filterSelectedTags . (.list.filterState)) stRenamedTag `shouldBe` Just [tagNew]

            writeIORef reqRef []
            (stDeletedTag, _) <- runActionQueue env
                [ BulkOrganizeAct BulkToggleTagManager
                , BulkOrganizeAct (BulkSelectManageTag tagOld)
                , BulkOrganizeAct BulkRequestDeleteTag
                , BulkOrganizeAct BulkConfirmDeleteTag
                ]
                stTagBase
            wsField (filterSelectedTags . (.list.filterState)) stDeletedTag `shouldBe` Just [tagNew]
            reqsTagDel <- readIORef reqRef
            any (\ r -> r.method == MethodPost && r.url == "/api/tags/delete" && (r.body >>= Aeson.decodeStrict') == Just (Aeson.object ["tag" Aeson..= tagOld])) reqsTagDel `shouldBe` True

            -- 5. Review regressions: unload guard, trashed cache invalidation on folder/tag rename, and bulk selection pruning on TabDocDeleted/Trash cleanup
            shouldGuardUnload (withWs (\ ws -> ws { organize = ws.organize { bulkOrganize = ws.organize.bulkOrganize { isMutating = True } } }) baseSt) `shouldBe` True

            trashedOtherBase <- mkSampleDocument "doc-m66-ft-trashed-other" "別ゴミ箱文書"
            let trashedDoc :: Document
                trashedDoc = withDocDeletedAt (Just sampleUtcTime) docInFolder

                trashedOtherDoc :: Document
                trashedOtherDoc = withDocumentSummary
                    (\ sm -> sm { folder = Just fpSub, tags = tagSetOld, lifecycle = DocTrashed sampleUtcTime })
                    trashedOtherBase

                stTrashedCached :: ClientState
                stTrashedCached = withEditorDoc trashedDoc
                    $ withWs
                        (\ ws -> ws
                            { cache = ws.cache
                                { cachedDocLru       = lruCacheFromList
                                [ (trashedDoc.id, CachedDocument uidAlice trashedDoc sampleUtcTime)
                                , (trashedOtherDoc.id, CachedDocument uidAlice trashedOtherDoc sampleUtcTime)
                                ]
                                , cachedDocSummaries = Map.fromList
                                [ (trashedDoc.id, CachedDocumentSummary uidAlice (toDocumentSummary trashedDoc) sampleUtcTime)
                                , (trashedOtherDoc.id, CachedDocumentSummary uidAlice (toDocumentSummary trashedOtherDoc) sampleUtcTime)
                                ]
                                }
                            })
                        baseSt
            writeIORef reqRef []
            (stAfterTrashFolderRen, _) <- runActionQueue env
                [ DocumentsAct (FolderMutationFinished baseSt.device.authSessionSeq (Just (fpOld, fpNew)) Nothing False (Right (FolderMutationResponse (clampNonNegativeInt 1)))) ]
                stTrashedCached
            wsField (Map.member trashedOtherDoc.id . (.cache.cachedDocSummaries)) stAfterTrashFolderRen `shouldBe` Just False
            reqsTrashRen <- readIORef reqRef
            length [ r | r <- reqsTrashRen, r.method == MethodGet, r.url == "/api/documents/" <> toText trashedDoc.id ] `shouldBe` 1

            writeIORef reqRef []
            (stAfterTrashTagRen, _) <- runActionQueue env
                [ DocumentsAct (TagMutationFinished baseSt.device.authSessionSeq tagOld (Just tagNew) (Right (TagMutationResponse (clampNonNegativeInt 1)))) ]
                stTrashedCached
            wsField (Map.member trashedOtherDoc.id . (.cache.cachedDocSummaries)) stAfterTrashTagRen `shouldBe` Just False
            reqsTrashTag <- readIORef reqRef
            length [ r | r <- reqsTrashTag, r.method == MethodGet, r.url == "/api/documents/" <> toText trashedDoc.id ] `shouldBe` 1

            -- TabDocDeleted prunes bulkOrganize.selectedDocIds and closes confirmBulkPermanentDelete when selection becomes empty
            let stSelectedForPurge :: ClientState
                stSelectedForPurge = withWs
                    (\ ws -> ws
                        { organize = ws.organize
                            { bulkOrganize = ws.organize.bulkOrganize
                            { bulkSelectMode = True
                            , selectedDocIds = Set.singleton docInFolder.id
                            }
                            }
                        , sync     = ws.sync
                            { failedOfflineWriteDocIds = Set.singleton docInFolder.id
                            , syncSkippedDocIds        = Set.singleton docInFolder.id
                            }
                        , ui       = ws.ui { activeConfirm = Just DlgBulkPermanentDelete }
                        })
                    baseSt
            (stAfterTabPrune, _) <- runActionQueue env
                [ OfflineSyncAct (TabEventReceived (TabDocDeleted uidAlice docInFolder.id TabPermanentDelete)) ]
                stSelectedForPurge
            wsField (Set.null . (.organize.bulkOrganize.selectedDocIds)) stAfterTabPrune `shouldBe` Just True
            isConfirmBulkPermanentDeleteOpen stAfterTabPrune `shouldBe` False

            -- Offline hides open folder manage panel cleanly
            let stOfflineFolderPanel :: ClientState
                stOfflineFolderPanel = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs (\ ws -> ws { organize = ws.organize { bulkOrganize = ws.organize.bulkOrganize { managingFolder = Just fpOld } } })
                        stFolderBase
                offlineFolderHtml :: Text
                offlineFolderHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stOfflineFolderPanel (viewClient jaMessages stOfflineFolderPanel)))
            offlineFolderHtml `shouldNotSatisfy` Txt.isInfixOf "tt-folder-manage-panel"

            -- Status tab switch & single-doc mutations are blocked while bulkOrganize.isMutating == True
            let stBulkBusy :: ClientState
                stBulkBusy = withWs
                    (\ ws -> ws { organize = ws.organize { bulkOrganize = ws.organize.bulkOrganize { isMutating = True } } })
                    baseSt
            (stAfterBlockedSwitch, _) <- runActionQueue env [DocumentsAct (RequestStatusFilter StatusTrashed)] stBulkBusy
            wsAfterBlockedSwitch <- expectWorkspace stAfterBlockedSwitch
            wsAfterBlockedSwitch.list.filterState.status `shouldBe` StatusActive
            wsAfterBlockedSwitch.organize.bulkOrganize.isMutating `shouldBe` True

            -- Single-doc delete/restore and uncached folder-trash delete prune bulkOrganize.selectedDocIds
            let stSinglePrune :: ClientState
                stSinglePrune = withWs
                    (\ ws -> ws
                        { list     = ws.list { documentSummaries = [sumInFolder] }
                        , organize = ws.organize
                            { bulkOrganize = ws.organize.bulkOrganize
                            { bulkSelectMode = True
                            , selectedDocIds = Set.singleton docInFolder.id
                            }
                            }
                        , ui       = ws.ui { activeConfirm = Just DlgBulkPermanentDelete }
                        })
                    baseSt
            (stAfterSingleSoft, _) <- runActionQueue env
                [ DocumentsAct (DocumentSoftDeleted baseSt.device.authSessionSeq docInFolder.id (Right (withDocDeletedAt (Just sampleUtcTime) docInFolder))) ]
                stSinglePrune
            wsField (Set.null . (.organize.bulkOrganize.selectedDocIds)) stAfterSingleSoft `shouldBe` Just True
            isConfirmBulkPermanentDeleteOpen stAfterSingleSoft `shouldBe` False

            (stAfterUncachedFolderTrash, _) <- runActionQueue env
                [ DocumentsAct (FolderMutationFinished baseSt.device.authSessionSeq Nothing (Just fpOld) True (Right (FolderMutationResponse (clampNonNegativeInt 1)))) ]
                stSinglePrune
            wsField (Set.null . (.organize.bulkOrganize.selectedDocIds)) stAfterUncachedFolderTrash `shouldBe` Just True
            isConfirmBulkPermanentDeleteOpen stAfterUncachedFolderTrash `shouldBe` False


    describe "M66 Phase 3: Document templates CRUD, offline cache, variable expansion, dirty nav guard, and Command Palette" $ do
        it "builds /api/templates requests and roundtrips cached_templates JSON safely" $ do
            csrf <- mkSampleCsrfToken
            uid <- mkSampleUserId "user-tpl-prefs"
            tid <- expectRight (mkTemplateId "tpl-pref-1")
            tname <- expectRight (mkTemplateName "日報テンプレート")
            ttitle <- expectRight (mkTemplateTitlePattern "{{date}} 日報 - {{title}}")
            tbody <- expectRight (mkTemplateBody "# {{title}}\n日時: {{datetime}}")
            tfolder <- expectRight (mkFolderPath "work/daily")
            ttags <- expectRight (mkTagSetFromTexts ["日報", "work"])
            let upsertReq :: UpsertTemplateRequest
                upsertReq = UpsertTemplateRequest
                    { name          = tname
                    , titleTemplate = ttitle
                    , bodyTemplate  = tbody
                    , format        = FormatMarkdown
                    , folder        = Just tfolder
                    , tags          = ttags
                    }
                sampleTpl :: DocumentTemplate
                sampleTpl = DocumentTemplate
                    { id            = tid
                    , name          = tname
                    , titleTemplate = ttitle
                    , bodyTemplate  = tbody
                    , format        = FormatMarkdown
                    , folder        = Just tfolder
                    , tags          = ttags
                    , createdAt     = sampleUtcTime
                    , updatedAt     = sampleUtcTime
                    }
            (buildListTemplatesRequest defaultApiBaseUrl).url `shouldBe` "/api/templates"
            (buildDeleteTemplateRequest defaultApiBaseUrl csrf tid).url `shouldBe` "/api/templates/tpl-pref-1"
            createHttp <- expectRight (buildCreateTemplateRequest defaultApiBaseUrl csrf upsertReq)
            createHttp.method `shouldBe` MethodPost
            createHttp.url `shouldBe` "/api/templates"
            updateHttp <- expectRight (buildUpdateTemplateRequest defaultApiBaseUrl csrf tid upsertReq)
            updateHttp.method `shouldBe` MethodPut
            updateHttp.url `shouldBe` "/api/templates/tpl-pref-1"

            let encodedPayload :: Text
                encodedPayload = encodeCachedTemplatesJson uid [sampleTpl]
            encodedPayload `shouldSatisfy` Txt.isInfixOf "\"ownerId\":\"user-tpl-prefs\""
            let wrapped :: Text
                wrapped = "{\"ok\":true,\"data\":[" <> TxtEnc.decodeUtf8Lenient (encodeStrict sampleTpl) <> "]}"
            decoded <- expectRight (decodeCachedTemplatesJson wrapped)
            decoded `shouldBe` [sampleTpl]

            -- Malformed cached template item is skipped without corrupting valid ones
            let brokenWrapped :: Text
                brokenWrapped =
                    "{\"ok\":true,\"data\":[{\"bad\":1},"
                        <> TxtEnc.decodeUtf8Lenient (encodeStrict sampleTpl)
                        <> "]}"
            decodedBroken <- expectRight (decodeCachedTemplatesJson brokenWrapped)
            decodedBroken `shouldBe` [sampleTpl]

        it "handles template CRUD, fill-from-current-doc, offline read-only guard, and IndexedDB cache persistence without prefsDirty" $ do
            authBase <- mkAuthenticatedState
            docCur <- mkSampleDocument "doc-cur-tpl" "議事録元"
            curFolder <- expectRight (mkFolderPath "work/meetings")
            curTags <- expectRight (mkTagSetFromTexts ["meeting"])
            let docWithMeta :: Document
                docWithMeta = withDocumentSummary
                    (\ sm -> sm { folder = Just curFolder, tags = curTags, lifecycle = sm.lifecycle })
                    (withDocBody (DocumentBody "# {{title}}\n- 日付: {{date}}") docCur)
                st0 :: ClientState
                st0 = withEditorDoc docWithMeta
                    $ withWs (\ ws -> ws { account = ws.account { prefsSync = ws.account.prefsSync { prefsLocalLoaded = True } } }) authBase
            tid1 <- expectRight (mkTemplateId "tpl-srv-1")
            tname1 <- expectRight (mkTemplateName "議事録雛形")
            tname2 <- expectRight (mkTemplateName "議事録雛形v2")
            ttitle1 <- expectRight (mkTemplateTitlePattern "議事録元")
            tbody1 <- expectRight (mkTemplateBody "# {{title}}\n- 日付: {{date}}")
            let createdTpl :: DocumentTemplate
                createdTpl = DocumentTemplate
                    { id            = tid1
                    , name          = tname1
                    , titleTemplate = ttitle1
                    , bodyTemplate  = tbody1
                    , format        = FormatMarkdown
                    , folder        = Just curFolder
                    , tags          = curTags
                    , createdAt     = sampleUtcTime
                    , updatedAt     = sampleUtcTime
                    }
                updatedTpl :: DocumentTemplate
                updatedTpl = DocumentTemplate
                    { id            = createdTpl.id
                    , name          = tname2
                    , titleTemplate = createdTpl.titleTemplate
                    , bodyTemplate  = createdTpl.bodyTemplate
                    , format        = createdTpl.format
                    , folder        = createdTpl.folder
                    , tags          = createdTpl.tags
                    , createdAt     = createdTpl.createdAt
                    , updatedAt     = sampleLaterUtcTime
                    }
            savedPrefsRef <- newIORef ([] :: [UserExtensionPrefs])
            savedTplsRef <- newIORef ([] :: [[DocumentTemplate]])
            (baseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodGet, "/api/templates") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TemplateListResponse []))))
                (MethodPost, "/api/templates") ->
                    pure (Right (mkHttpResponse 201 (encodeStrict createdTpl)))
                (MethodPut, "/api/templates/tpl-srv-1") ->
                    pure (Right (mkHttpResponse 200 (encodeStrict updatedTpl)))
                (MethodDelete, "/api/templates/tpl-srv-1") ->
                    pure (Right (mkHttpResponse 204 ""))
                _ ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TemplateListResponse []))))
            let env :: ClientEnv
                env = baseEnv
                    { offlineStore = noopOfflineStore
                        { putUserExtensionPrefs = \ _ p -> modifyIORef' savedPrefsRef (<> [p])
                        , putCachedTemplates    = \ _ tpls -> modifyIORef' savedTplsRef (<> [tpls])
                        }
                    }

            -- Open modal -> fill from current doc -> create template
            (stCreated, _) <- runActionQueue env
                [ TemplateAct TemplateOpenModal
                , TemplateAct TemplateFillFromCurrentDoc
                , TemplateAct (TemplateUpdateName "議事録雛形")
                , TemplateAct TemplateSubmitForm
                ]
                st0
            isTemplateModalOpen stCreated `shouldBe` True
            wsCreated <- expectWorkspace stCreated
            map (.id) wsCreated.tools.templates `shouldBe` [tid1]
            wsCreated.account.prefsSync.prefsDirty `shouldBe` False
            readIORef savedPrefsRef `shouldReturn` []
            savedTpls1 <- readIORef savedTplsRef
            case reverse savedTpls1 of
                (latestTpls : _) -> latestTpls `shouldBe` [createdTpl]
                []               -> expectationFailure "Expected putCachedTemplates call for cached_templates"

            -- Edit -> Update -> 2-step Delete
            (stUpdated, _) <- runActionQueue env
                [ TemplateAct (TemplateStartEdit tid1)
                , TemplateAct (TemplateUpdateName "議事録雛形v2")
                , TemplateAct TemplateSubmitForm
                ]
                stCreated
            wsField (map (toText . (.name)) . (.tools.templates)) stUpdated `shouldBe` Just ["議事録雛形v2"]
            (stDeleted, _) <- runActionQueue env
                [ TemplateAct (TemplateRequestDelete tid1)
                , TemplateAct (TemplateConfirmDelete tid1)
                ]
                stUpdated
            wsField (.tools.templates) stDeleted `shouldBe` Just []

            -- Offline blocks template creation with clear error
            let stOff :: ClientState
                stOff = withDev (\ d -> d { networkStatus = NetworkOffline }) stCreated
            (stOffTried, _) <- runActionQueue env
                [ TemplateAct (TemplateUpdateName "オフライン登録")
                , TemplateAct TemplateSubmitForm
                ]
                stOff
            wsField (.tools.templateModal.formError) stOffTried `shouldBe` Just (Just jaMessages.templateUi.errTemplateRequiresOnline)

        it "expands template variables online & offline, guards dirty navigation, and exposes Command Palette entries" $ do
            authBase <- mkAuthenticatedState
            existingDoc <- mkSampleDocument "doc-dirty-tpl" "既存編集中"
            tid1 <- expectRight (mkTemplateId "tpl-daily-1")
            tname1 <- expectRight (mkTemplateName "日報")
            ttitle1 <- expectRight (mkTemplateTitlePattern "{{date}} 日報 - {{title}}")
            tbody1 <- expectRight (mkTemplateBody "# {{title}}\n時刻: {{datetime}}")
            tfolder1 <- expectRight (mkFolderPath "work/daily")
            ttags1 <- expectRight (mkTagSetFromTexts ["日報"])
            let dailyTpl :: DocumentTemplate
                dailyTpl = DocumentTemplate
                    { id            = tid1
                    , name          = tname1
                    , titleTemplate = ttitle1
                    , bodyTemplate  = tbody1
                    , format        = FormatMarkdown
                    , folder        = Just tfolder1
                    , tags          = ttags1
                    , createdAt     = sampleUtcTime
                    , updatedAt     = sampleUtcTime
                    }
                stReady :: ClientState
                stReady = withEditorDoc existingDoc
                    $ withDev (\ d -> d { tzOffsetMinutes = 540 })
                    $ withWs (setWorkspaceTemplates [dailyTpl]) authBase

            -- 1. Command Palette includes both AppCmdOpenTemplateModal and per-template PalKeyTemplateCreate
            let palCmds :: [QuickCommandCandidate ClientAction]
                palCmds = buildPaletteCommands jaMessages stReady
            any (\ c -> c.key == PalKeyApp AppCmdOpenTemplateModal) palCmds `shouldBe` True
            any (\ c -> c.key == PalKeyTemplateCreate tid1) palCmds `shouldBe` True

            -- 2. Online creation from modal expands JST (+09:00) date/datetime/title
            postedCreateRef <- newIORef (Nothing :: Maybe CreateDocumentRequest)
            createdDoc <- mkSampleDocument "doc-from-tpl-1" "2026-11-20 日報 - スプリント計画"
            (baseEnv, _, _) <- mkMockClientEnv $ \ req -> case (req.method, req.url) of
                (MethodPost, "/api/documents") -> do
                    case req.body >>= Aeson.decodeStrict' of
                        Just cr -> writeIORef postedCreateRef (Just cr)
                        Nothing -> pure ()
                    pure (Right (mkHttpResponse 201 (encodeStrict createdDoc)))
                (MethodGet, u) | "/api/tags" `Txt.isPrefixOf` u ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleTagListResponse []))))
                (MethodGet, u) | "/api/folders" `Txt.isPrefixOf` u ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (mkSimpleFolderListResponse []))))
                _ ->
                    pure (Right (mkHttpResponse 200 (encodeStrict (TemplateListResponse [dailyTpl]))))

            (stOnlineCreated, _) <- runActionQueue baseEnv
                [ TemplateAct TemplateOpenModal
                , TemplateAct (TemplateUpdateCreateTitle "スプリント計画")
                , TemplateAct (TemplateRequestCreateDoc tid1)
                ]
                stReady
            isTemplateModalOpen stOnlineCreated `shouldBe` False
            selectedDocId stOnlineCreated `shouldBe` Just createdDoc.id
            mPosted <- readIORef postedCreateRef
            case mPosted of
                Nothing -> expectationFailure "Expected POST /api/documents payload from template"
                Just cr -> do
                    -- sampleLaterUtcTime = 2026-11-20 09:35 UTC -> +540m JST = 2026-11-20 18:35
                    toText cr.title `shouldBe` "2026-11-20 日報 - スプリント計画"
                    toText cr.body `shouldBe` "# スプリント計画\n時刻: 2026-11-20 18:35"
                    cr.folder `shouldBe` Just tfolder1
                    cr.tags `shouldBe` ttags1

            -- 3. Dirty document triggers NavCreateFromTemplate confirmation; ConfirmDiscardNavigation proceeds
            let stDirty :: ClientState
                stDirty = mapActiveEditor (\ ed -> ed { bodyDirty = True })
                    $ withWs
                        (\ ws -> ws
                            { ui    = ws.ui { activeModal = Just ModalTemplate }
                            , tools = ws.tools
                                { templateModal = ws.tools.templateModal
                                { createTitleInput = "保留タイトル"
                                }
                                }
                            })
                        stReady
            (stPrompted, _) <- runActionQueue baseEnv
                [ TemplateAct (TemplateRequestCreateDoc tid1) ]
                stDirty
            pendingNavigationMaybe stPrompted `shouldBe` Just (NavCreateFromTemplate dailyTpl "保留タイトル")
            writeIORef postedCreateRef Nothing
            (stAfterDiscard, _) <- runActionQueue baseEnv [DocumentsAct ConfirmDiscardNavigation] stPrompted
            pendingNavigationMaybe stAfterDiscard `shouldBe` Nothing
            mPostedAfterDiscard <- readIORef postedCreateRef
            fmap (toText . (.title)) mPostedAfterDiscard `shouldBe` Just "2026-11-20 日報 - 保留タイトル"

            -- 4. Offline creation from cached template (e.g. via Command Palette) creates local-* doc with expanded content
            let stOfflinePal :: ClientState
                stOfflinePal = withDev (\ d -> d { networkStatus = NetworkOffline })
                    $ withWs
                        (\ ws -> ws
                            { ui    = ws.ui { activeModal = Just ModalCommandPalette }
                            , tools = ws.tools { templateModal = ws.tools.templateModal { createTitleInput = "古い入力は無視される" } }
                            })
                        stReady
            (stOffCreated, _) <- runActionQueue baseEnv
                [ TemplateAct (TemplateRequestCreateDoc tid1) ]
                stOfflinePal
            isCommandPaletteOpen stOffCreated `shouldBe` False
            wsField (elem (PalKeyTemplateCreate tid1) . (.tools.quickPalette.recentCmdKeys)) stOffCreated `shouldBe` Just True
            case selectedDocumentMaybe stOffCreated of
                Nothing -> expectationFailure "Expected local offline doc created from template"
                Just localDoc -> do
                    isLocalDocumentId localDoc.id `shouldBe` True
                    toText localDoc.title `shouldBe` "2026-11-20 日報 -"
                    toText localDoc.body `shouldBe` "# 2026-11-20 日報 -\n時刻: 2026-11-20 18:35"
                    localDoc.folder `shouldBe` Just tfolder1

            -- 5. View renders header template button and template modal live preview
            let stViewModal :: ClientState
                stViewModal = withWs
                    (\ ws -> ws
                        { ui    = ws.ui { activeModal = Just ModalTemplate }
                        , tools = ws.tools
                            { templateModal = ws.tools.templateModal
                            { previewId        = Just tid1
                            , previewNow       = Just sampleLaterUtcTime
                            , createTitleInput = "プレビュー題"
                            }
                            }
                        })
                    stReady
                modalHtml :: Text
                modalHtml = TxtEnc.decodeUtf8Lenient (LazyBS.toStrict (toHtmlWith () () stViewModal (viewClient jaMessages stViewModal)))
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-header-template-btn"
            modalHtml `shouldSatisfy` Txt.isInfixOf "tt-template-modal"
            modalHtml `shouldSatisfy` Txt.isInfixOf "2026-11-20 日報 - プレビュー題"
            modalHtml `shouldSatisfy` Txt.isInfixOf "時刻: 2026-11-20 18:35"

        it "traverses multi-page next_cursor (without offset=) in collectAllFilteredDocumentIds for ConfirmEmptyTrash and guards against repeating cursors" $ do
            authBase <- mkAuthenticatedState
            dTrash1 <- withDocDeletedAt (Just sampleUtcTime) <$> mkSampleDocument "doc-trash-cur-1" "Trashed 1"
            dTrash2 <- withDocDeletedAt (Just sampleLaterUtcTime) <$> mkSampleDocument "doc-trash-cur-2" "Trashed 2"
            curP2 <- expectRight (mkListCursor "cur_trash_p2")
            reqUrlsRef <- newIORef ([] :: [Text])
            deletedIdsRef <- newIORef ([] :: [DocumentId])
            let page1 :: DocumentListResponse
                page1 = DocumentListResponse
                    { documents     = [toDocumentSummary dTrash1]
                    , total         = clampNonNegativeInt 2
                    , searchMatches = Map.empty
                    , nextCursor    = Just curP2
                    }
                page2 :: DocumentListResponse
                page2 = DocumentListResponse
                    { documents     = [toDocumentSummary dTrash2]
                    , total         = clampNonNegativeInt 2
                    , searchMatches = Map.empty
                    , nextCursor    = Nothing
                    }
                handleBatchDelete :: IORef [DocumentId] -> HttpRequest -> IO (Either Text HttpResponse)
                handleBatchDelete ref req = case req.body >>= Aeson.decodeStrict of
                    Nothing -> pure (Left "Invalid DocumentBatchRequest JSON")
                    Just (batchReq :: DocumentBatchRequest) -> do
                        modifyIORef' ref (\ xs -> xs <> batchReq.documentIds)
                        pure (Right (mkHttpResponse 200 (encodeStrict (DocumentBatchResponse batchReq.documentIds []))))
                apiHandler :: HttpRequest -> IO (Either Text HttpResponse)
                apiHandler req = case req.method of
                    MethodGet
                        | "/api/documents?" `Txt.isPrefixOf` req.url -> do
                            modifyIORef' reqUrlsRef (\ xs -> xs <> [req.url])
                            if "cursor=cur_trash_p2" `Txt.isInfixOf` req.url
                                then pure (Right (mkHttpResponse 200 (encodeStrict page2)))
                                else pure (Right (mkHttpResponse 200 (encodeStrict page1)))
                        | "/api/tags" `Txt.isPrefixOf` req.url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | "/api/folders" `Txt.isPrefixOf` req.url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    MethodPost
                        | req.url == "/api/documents/batch" ->
                            handleBatchDelete deletedIdsRef req
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
            (env, _, _) <- mkMockClientEnv apiHandler
            let stTrash :: ClientState
                stTrash = withWs
                    (\ ws -> ws
                        { list = ws.list { filterState = withFilterStatus StatusTrashed defaultFilterState }
                        , ui   = ws.ui { activeConfirm = Just DlgEmptyTrash }
                        })
                    authBase
            (stAfter, _) <- runActionQueue env [DocumentsAct ConfirmEmptyTrash] stTrash
            wsAfter <- expectWorkspace stAfter
            wsAfter.transfer.bulkTrash.isBulkTrashMutating `shouldBe` False
            urls <- readIORef reqUrlsRef
            let trashListUrls :: [Text]
                trashListUrls = filter ("limit=100" `Txt.isInfixOf`) urls
            trashListUrls `shouldBe`
                [ "/api/documents?status=trashed&limit=100"
                , "/api/documents?status=trashed&limit=100&cursor=cur_trash_p2"
                ]
            any (Txt.isInfixOf "offset=") trashListUrls `shouldBe` False
            readIORef deletedIdsRef `shouldReturn` [dTrash1.id, dTrash2.id]

            -- Defensive anti-loop guard: a faulty server repeating the same cursor/page terminates cleanly
            loopUrlsRef <- newIORef ([] :: [Text])
            loopDeletedRef <- newIORef ([] :: [DocumentId])
            let repeatingHandler :: HttpRequest -> IO (Either Text HttpResponse)
                repeatingHandler req = case req.method of
                    MethodGet
                        | "/api/documents?" `Txt.isPrefixOf` req.url -> do
                            modifyIORef' loopUrlsRef (\ xs -> xs <> [req.url])
                            pure (Right (mkHttpResponse 200 (encodeStrict page1)))
                        | "/api/tags" `Txt.isPrefixOf` req.url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyTagListResponse)))
                        | "/api/folders" `Txt.isPrefixOf` req.url ->
                            pure (Right (mkHttpResponse 200 (encodeStrict emptyFolderListResponse)))
                        | otherwise ->
                            pure (Right (mkHttpResponse 200 (encodeStrict (mkDocumentListResponse [] 0))))
                    MethodPost
                        | req.url == "/api/documents/batch" ->
                            handleBatchDelete loopDeletedRef req
                    _ -> pure (Right (mkHttpResponse 200 "{}"))
            (envLoop, _, _) <- mkMockClientEnv repeatingHandler
            (stLoopDone, _) <- runActionQueue envLoop [DocumentsAct ConfirmEmptyTrash] stTrash
            wsLoopDone <- expectWorkspace stLoopDone
            wsLoopDone.transfer.bulkTrash.isBulkTrashMutating `shouldBe` False
            loopUrls <- filter ("limit=100" `Txt.isInfixOf`) <$> readIORef loopUrlsRef
            loopUrls `shouldBe`
                [ "/api/documents?status=trashed&limit=100"
                , "/api/documents?status=trashed&limit=100&cursor=cur_trash_p2"
                ]
            readIORef loopDeletedRef `shouldReturn` [dTrash1.id]

