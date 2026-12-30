{-# LANGUAGE CPP                #-}
{-# LANGUAGE StandaloneDeriving #-}

-- | クライアントアクションの副作用・キャッシュ更新影響を単一の網羅分類器で決定するモジュール (M79 RF-CLH-05)。
-- 従来 7 箇所に重複していた分類関数を 1 つの 'ActionEffects' レコードへ統合し、
-- 全サブアクションについてワイルドカード (@_ ->@) なしの網羅マッチを維持することで、
-- 新規アクション追加時の分類漏れを @-Werror=incomplete-patterns@ で静的に防止する。
module TamaTsuzura.Client.Action.Classify
    ( -- * 効果分類レコードとプリセット
      ActionEffects(..)
    , noSideEffects
    , docTimestampEffects
    , workspaceMutationEffects
    , workspaceLinkEffects
      -- * コアドメイン別網羅分類器
    , classifyLifecycle
    , classifyAuth
    , classifyDisplay
    , classifyDocuments
    , classifyEditor
    , classifyExtension
    , classifyPalette
    , classifyOfflineSync
    , classifyPrefsSync
      -- * サブアクション別網羅分類器
    , classifyVersionInfo
    , classifyExportModal
    , classifyAccountSettings
    , classifyMacro
    , classifyBackupZip
    , classifyRevisionDiff
    , classifyDraftCenterMerge
    , classifyShare
    , classifyTemplate
    , classifyBulkOrganize
    , classifyShortcutEditor
    ) where

import qualified Data.Text                             as Txt
import           TamaTsuzura.Client.Action.CoreActions
    ( AuthAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , EditorAction(..)
    , ExtensionAction(..)
    , LifecycleAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    , PrefsSyncAction(..)
    )
import           TamaTsuzura.Client.Action.SubActions
    ( AccountSettingsAction(..)
    , BackupZipAction(..)
    , BulkOrganizeAction(..)
    , DraftCenterMergeAction(..)
    , ExportModalAction(..)
    , MacroAction(..)
    , RevisionDiffAction(..)
    , ShareAction(..)
    , ShortcutEditorAction(..)
    , TemplateAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.EditorBridge       (EditorEvent(..))
import           TamaTsuzura.Client.Shortcuts          (ShortcutId(..))
import           TamaTsuzura.Client.State
    ( EditorViewMode(..)
    , RevisionDetailTab(..)
    )

-- | 1 つのアクションが MVU サイクル前後（本文同期回収・プレビュー再構築・執筆統計再算出・
-- オーバーフローメニュー閉鎖・選択文書変更・リンク補完候補更新・一覧日時キャッシュ更新）へ
-- 与え得る影響を 1 箇所へ集約した効果記述レコード (M79 RF-CLH-05)。
data ActionEffects = ActionEffects
    { flushPendingBody     :: !Bool
      -- ^ 実行前に CodeMirror 6 のデバウンス待ち本文を同期回収する必要があるか
    , affectPreview        :: !Bool
      -- ^ Markdown プレビューまたはアウトラインキャッシュに影響し得るか
    , affectWritingStats   :: !Bool
      -- ^ 執筆統計キャッシュまたは表示設定に影響し得るか
    , closeOverflowMenus   :: !Bool
      -- ^ 発火時にヘッダ・ツールバー・行オーバーフローメニューを閉じるべきか
    , mayChangeDocument    :: !Bool
      -- ^ 現在選択中の文書または認証セッション構成を切り替え得るか
    , affectLinkCandidates :: !Bool
      -- ^ @[[文書タイトル]]@ リンク補完候補一覧を変化させ得るか
    , affectDocTimestamps  :: !Bool
      -- ^ 文書一覧行のローカル日時整形キャッシュに影響し得るか
    } deriving (Eq)

#ifndef WASM
deriving instance Show ActionEffects
#endif

-- | いずれの副作用・キャッシュ再構築も発生させない純粋 UI 操作の既定効果。
noSideEffects :: ActionEffects
noSideEffects = ActionEffects
    { flushPendingBody     = False
    , affectPreview        = False
    , affectWritingStats   = False
    , closeOverflowMenus   = False
    , mayChangeDocument    = False
    , affectLinkCandidates = False
    , affectDocTimestamps  = False
    }

-- | 一覧日時キャッシュのみ安全側で更新対象とする既定効果。
docTimestampEffects :: ActionEffects
docTimestampEffects = noSideEffects
    { affectDocTimestamps = True
    }

-- | 選択中文書・プレビュー・執筆統計・一覧日時を変化させ得る標準ワークスペース更新効果。
workspaceMutationEffects :: ActionEffects
workspaceMutationEffects = docTimestampEffects
    { affectPreview      = True
    , affectWritingStats = True
    , mayChangeDocument  = True
    }

-- | ワークスペース更新に加え @[[文書タイトル]]@ 補完候補も変化させ得る効果（401 失効・認証不整合・一覧更新を含む）。
workspaceLinkEffects :: ActionEffects
workspaceLinkEffects = workspaceMutationEffects
    { affectLinkCandidates = True
    }

-- | EditorEvent の MVU 効果分類器 (ワイルドカードなしの網羅パターンマッチ)。
classifyEditorEvent :: EditorEvent -> ActionEffects
classifyEditorEvent evt = case evt of
    EvtBodyDirty{}                  -> noSideEffects
    EvtBodyChanged{}                -> noSideEffects { affectPreview = True, affectWritingStats = True }
    EvtCursorMoved{}                -> noSideEffects
    EvtCursorPositionChanged{}      -> noSideEffects
    EvtOpenSearch{}                 -> docTimestampEffects
    EvtCloseSearch                  -> docTimestampEffects
    EvtPreviewFindStep{}            -> docTimestampEffects { affectWritingStats = True }
    EvtSearchStatus{}               -> noSideEffects
    EvtHistoryState{}               -> noSideEffects
    EvtPaletteKeyNav{}              -> noSideEffects
    EvtSplitRatioChanged{}          -> noSideEffects
    EvtRunExtensionShortcut{}       -> docTimestampEffects { flushPendingBody = True, affectPreview = True, affectWritingStats = True, mayChangeDocument = True }
    EvtShortcutKeyRecorded{}        -> docTimestampEffects { affectWritingStats = True }
    EvtShortcutRecordCancelled      -> docTimestampEffects { affectWritingStats = True }
    EvtShortcutRecordUnsupported{}  -> docTimestampEffects { affectWritingStats = True }
    EvtMacroPlaySlotShortcut{}      -> docTimestampEffects { flushPendingBody = True, affectWritingStats = True }
    EvtHardwareKeyboardDetected     -> docTimestampEffects
    EvtMacroRecordingStateChanged{} -> docTimestampEffects { affectWritingStats = True }
    EvtMacroRecorded{}              -> docTimestampEffects { affectWritingStats = True }
    EvtMacroReplayNeedExtension{}   -> docTimestampEffects { affectWritingStats = True }
    EvtMacroReplayFinished{}        -> docTimestampEffects { affectWritingStats = True }
    EvtBuiltinShortcut scId         -> classifyBuiltinShortcut scId
    EvtEscapePressed{}              -> noSideEffects
    EvtCloseWatcherTriggered        -> noSideEffects
    EvtMergeShortcut{}              -> noSideEffects

classifyBuiltinShortcut :: ShortcutId -> ActionEffects
classifyBuiltinShortcut scId = docTimestampEffects
    { flushPendingBody   = case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScShortcutsHelp     -> False
        ScToggleZenMode     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        _                   -> True
    , affectPreview      = case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScShortcutsHelp     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        ScToggleZenMode     -> False
        _                   -> True
    , affectWritingStats = case scId of
        ScToggleOutline     -> False
        ScToggleZenMode     -> False
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        _                   -> True
    , closeOverflowMenus = case scId of
        ScSave              -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        _                   -> True
    , mayChangeDocument  = case scId of
        ScCommandPalette    -> False
        ScQuickSwitcher     -> False
        ScTogglePreview     -> False
        ScToggleOutline     -> False
        ScToggleZenMode     -> False
        ScShortcutsHelp     -> False
        ScMacroToggleRecord -> False
        ScMacroPlayOnce     -> False
        ScMacroPlayRepeat   -> False
        ScMacroManager      -> False
        _                   -> True
    }

-- | 'LifecycleAction' の効果を網羅分類する。
classifyLifecycle :: LifecycleAction -> ActionEffects
classifyLifecycle act = case act of
    Initialize                                     -> workspaceMutationEffects
    BootDeviceSnapshotLoaded{}                     -> workspaceMutationEffects
    InitialRouteLoaded{}                           -> workspaceMutationEffects { affectPreview = False }
    BrowserPopState{}                              -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    LaunchQueueRouteReceived{}                     -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    ClientPreferencesLoaded{}                      -> workspaceMutationEffects
    GuestDisplaySettingsLoaded{}                   -> docTimestampEffects { affectWritingStats = True }
    ViewportNarrowChanged{}                        -> workspaceMutationEffects { mayChangeDocument = False }
    ViewportCompactChanged{}                       -> workspaceMutationEffects { mayChangeDocument = False }
    CoarsePointerChanged{}                         -> docTimestampEffects { affectWritingStats = True }
    PlatformDetected{}                             -> docTimestampEffects { affectWritingStats = True }
    BrowserLocaleDetected{}                        -> docTimestampEffects { affectWritingStats = True }
    TabBecameVisible                               -> workspaceMutationEffects
    TabBecameHidden                                -> docTimestampEffects
    TabHiddenTimestamped{}                         -> noSideEffects
    VisibilityCheckSkippedOnCooldown{}             -> noSideEffects
    PageBecameFrozen                               -> docTimestampEffects
    SelectedDocumentNotModified{}                  -> noSideEffects
    PersistentStorageIdleTimerFired{}              -> noSideEffects
    PersistentStorageChecked{}                     -> noSideEffects
    PwaStandaloneDetected{}                        -> docTimestampEffects
    PwaRestoreTargetLoaded{}                       -> docTimestampEffects
    BootCachedAuthScrubChecked{}                   -> docTimestampEffects { affectWritingStats = True }
    SwrBootProbeLoaded{}                           -> workspaceLinkEffects
    SwrDocumentRevalidated{}                       -> workspaceLinkEffects { flushPendingBody = True }
    DocumentLocalBootstrapLoaded{}                 -> workspaceLinkEffects
    PostOpenIdleHydrationFired{}                   -> docTimestampEffects
    LogoutProtectedDataChecked{}                   -> docTimestampEffects
    BackgroundProtectedDataChecked{}               -> docTimestampEffects
    WorkspaceBootstrapLoaded{}                     -> workspaceLinkEffects

-- | 'AuthAction' の効果を網羅分類する。
classifyAuth :: AuthAction -> ActionEffects
classifyAuth act = case act of
    RefreshAll                                     -> workspaceMutationEffects { closeOverflowMenus = True }
    HealthChecked{}                                -> workspaceMutationEffects
    AuthSessionChecked{}                           -> workspaceLinkEffects
    OfflineAuthProfileLoaded{}                     -> workspaceLinkEffects
    AuthSessionRevalidated{}                       -> workspaceLinkEffects
    SwitchAuthMode{}                               -> workspaceMutationEffects
    UpdateAuthUsername{}                           -> workspaceMutationEffects
    UpdateAuthDisplayName{}                        -> workspaceMutationEffects
    UpdateAuthPassword{}                           -> workspaceMutationEffects
    UpdateAuthPasswordConfirm{}                    -> workspaceMutationEffects
    ToggleAuthPasswordVisibility                   -> workspaceMutationEffects
    ToggleAuthPasswordConfirmVisibility            -> workspaceMutationEffects
    SubmitAuthForm                                 -> workspaceMutationEffects
    AuthSubmitted{}                                -> workspaceLinkEffects
    RequestLogout                                  -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    LoggedOut{}                                    -> workspaceLinkEffects
    VisibilityAuthChecked{}                        -> workspaceLinkEffects { affectPreview = False }

-- | 'DisplayAction' の効果を網羅分類する。
classifyDisplay :: DisplayAction -> ActionEffects
classifyDisplay act = case act of
    SetSyncDisplaySettings{}                       -> docTimestampEffects { affectWritingStats = True }
    ToggleDisplaySettings                          -> noSideEffects { affectWritingStats = True }
    OpenSettingsModal{}                            -> noSideEffects { affectWritingStats = True }
    SwitchSettingsTab{}                            -> noSideEffects
    CloseSettingsModal                             -> noSideEffects
    CycleThemeMode                                 -> noSideEffects
    ToggleInspector                                -> noSideEffects { flushPendingBody = True, affectPreview = True, affectWritingStats = True, closeOverflowMenus = True }
    OpenInspectorTab{}                             -> noSideEffects { flushPendingBody = True, affectPreview = True, affectWritingStats = True, closeOverflowMenus = True }
    CloseInspector                                 -> noSideEffects
    ToggleHeaderMenu                               -> noSideEffects
    ToggleListBottomMenu                           -> noSideEffects
    ToggleToolbarMenu                              -> noSideEffects
    CloseOverflowMenus                             -> noSideEffects
    ToggleDocRowMenu{}                             -> noSideEffects
    CloseDocRowMenu                                -> noSideEffects
    SetThemeMode{}                                 -> docTimestampEffects { affectWritingStats = True }
    SetUiLocale{}                                  -> docTimestampEffects { affectWritingStats = True }
    SetEditorFontSize{}                            -> docTimestampEffects { affectWritingStats = True }
    SetLayoutDensity{}                             -> docTimestampEffects { affectWritingStats = True }
    SetMobileToolbarPosition{}                     -> docTimestampEffects { affectWritingStats = True }
    SetShowInvisibles{}                            -> docTimestampEffects
    SetEditorFontFamily{}                          -> docTimestampEffects
    SetEditorLineHeight{}                          -> docTimestampEffects
    SetEditorContentWidth{}                        -> docTimestampEffects
    SetShowLineNumbers{}                           -> docTimestampEffects
    SetLineWrapping{}                              -> docTimestampEffects
    SetTypewriterScroll{}                          -> docTimestampEffects
    ToggleDesktopSidebar                           -> docTimestampEffects
    SetSplitRatioPercent{}                         -> docTimestampEffects
    ResetSplitRatio                                -> docTimestampEffects
    SetScrollSyncEnabled{}                         -> docTimestampEffects
    SetPreviewWritingDirection{}                   -> docTimestampEffects
    SetRememberDocViewMode{}                       -> docTimestampEffects
    SetMarkdownGfmBreaks{}                         -> docTimestampEffects
    SetVerticalParagraphIndent{}                   -> docTimestampEffects
    SetReadingSpeedCpm{}                           -> docTimestampEffects { affectWritingStats = True }
    ToggleZenMode                                  -> docTimestampEffects { closeOverflowMenus = True }
    ExitZenMode                                    -> docTimestampEffects
    ToggleOutlinePanel                             -> noSideEffects { flushPendingBody = True, affectPreview = True, closeOverflowMenus = True }
    CloseOutlinePanel                              -> noSideEffects
    JumpToOutlineHeading{}                         -> noSideEffects
    ToggleMdHelperBar                              -> docTimestampEffects { affectWritingStats = True }
    ToggleExtQuickBar                              -> docTimestampEffects { affectWritingStats = True }
    ToggleListFilters                              -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleShortcutsModal                           -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    CloseShortcutsModal                            -> docTimestampEffects { affectWritingStats = True }
    SetIdleAutoSaveInterval{}                      -> docTimestampEffects
    IdleAutoSaveTimerFired{}                       -> workspaceMutationEffects { flushPendingBody = True, mayChangeDocument = False }
    DismissError                                   -> noSideEffects
    DismissNotice                                  -> noSideEffects
    NoticeAutoDismissExpired{}                     -> noSideEffects
    PauseNoticeAutoDismiss                         -> noSideEffects
    ResumeNoticeAutoDismiss                        -> noSideEffects

-- | 'DocumentsAction' の効果を網羅分類する。
classifyDocuments :: DocumentsAction -> ActionEffects
classifyDocuments act = case act of
    DocumentsLoaded{}                              -> workspaceLinkEffects
    LoadMoreDocuments                              -> workspaceMutationEffects
    MoreDocumentsLoaded{}                          -> workspaceLinkEffects
    SelectSortOrder{}                              -> workspaceMutationEffects { closeOverflowMenus = True }
    TagsLoaded{}                                   -> workspaceLinkEffects
    FoldersLoaded{}                                -> workspaceLinkEffects
    RequestStatusFilter{}                          -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    UpdateListSearchInput q                        -> noSideEffects { affectDocTimestamps = Txt.null (Txt.strip q) }
    ListSearchDebounceFired{}                      -> workspaceMutationEffects { mayChangeDocument = False }
    SubmitListSearch                               -> workspaceMutationEffects { closeOverflowMenus = True }
    SelectFilterTag{}                              -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    AddFilterTag{}                                 -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    RemoveFilterTag{}                              -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    SetFilterTagMode{}                             -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    ToggleFilterUntagged                           -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    SelectFilterFormat{}                           -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    ToggleFilterPinned                             -> workspaceMutationEffects { closeOverflowMenus = True, mayChangeDocument = False }
    SelectFilterFolder{}                           -> workspaceMutationEffects { closeOverflowMenus = True }
    ToggleFolderTreeExpand{}                       -> workspaceMutationEffects
    ToggleIncludeSubfolders{}                      -> workspaceMutationEffects
    ClearFilters                                   -> workspaceMutationEffects { closeOverflowMenus = True }
    ToggleSavedSearchForm                          -> docTimestampEffects { affectWritingStats = True }
    UpdateSavedSearchName{}                        -> docTimestampEffects { affectWritingStats = True }
    SaveCurrentSearch                              -> docTimestampEffects { affectWritingStats = True }
    ApplySavedSearch{}                             -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    DeleteSavedSearch{}                            -> docTimestampEffects { affectWritingStats = True }
    TogglePinDocument{}                            -> workspaceMutationEffects { closeOverflowMenus = True }
    DocumentPinToggled{}                           -> workspaceLinkEffects
    OfflinePinSourceLoaded{}                       -> workspaceMutationEffects
    DuplicateDocument{}                            -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    DuplicateSourceLoaded{}                        -> workspaceMutationEffects
    DocumentDuplicated{}                           -> workspaceLinkEffects
    OfflineDuplicateSourceLoaded{}                 -> workspaceMutationEffects
    LocalDocumentDuplicated{}                      -> workspaceLinkEffects
    RequestOpenDocument{}                          -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    RequestOpenSearchResult{}                      -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    DocumentLoaded{}                               -> workspaceLinkEffects
    SelectedDocumentRefreshed{}                    -> workspaceLinkEffects { mayChangeDocument = False }
    RequestCreateDocument                          -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    RequestCreateDocumentInFolder{}                -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    BulkActionFinished{}                           -> workspaceLinkEffects
    FolderMutationFinished{}                       -> workspaceLinkEffects
    TagMutationFinished{}                          -> workspaceLinkEffects
    DocumentCreated{}                              -> workspaceLinkEffects
    LocalDocumentCreated{}                         -> workspaceLinkEffects
    ReturnToList                                   -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    ConfirmDiscardNavigation                       -> workspaceMutationEffects
    ConfirmSaveAndNavigate                         -> workspaceMutationEffects { flushPendingBody = True }
    CancelPendingNavigation                        -> workspaceMutationEffects
    UpdateDraftTitle{}                             -> noSideEffects
    UpdateDraftFormat{}                            -> noSideEffects { flushPendingBody = True, affectPreview = True, affectWritingStats = True }
    UpdateDraftFolder{}                            -> noSideEffects
    SelectDraftFolderSuggestion{}                  -> noSideEffects
    UpdateDraftTags{}                              -> noSideEffects
    ToggleDraftTagSuggestion{}                     -> noSideEffects
    ToggleMetadataPanel                            -> noSideEffects { flushPendingBody = True, affectPreview = True, affectWritingStats = True, closeOverflowMenus = True }
    SetEditorViewMode ModeEdit                     -> workspaceMutationEffects
    SetEditorViewMode ModePreview                  -> workspaceMutationEffects { flushPendingBody = True }
    SetEditorViewMode ModeSplit                    -> workspaceMutationEffects { flushPendingBody = True }
    SaveCurrentDocument                            -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    DocumentSaved{}                                -> workspaceLinkEffects
    SoftDeleteDocument{}                           -> workspaceMutationEffects { closeOverflowMenus = True }
    ConfirmSoftDeleteDocument{}                    -> workspaceMutationEffects
    CancelSoftDeleteDocument                       -> workspaceMutationEffects
    DocumentSoftDeleted{}                          -> workspaceLinkEffects
    RestoreDocument{}                              -> workspaceMutationEffects
    DocumentRestored{}                             -> workspaceLinkEffects
    RequestPermanentDelete{}                       -> workspaceMutationEffects { closeOverflowMenus = True }
    CancelPermanentDelete                          -> workspaceMutationEffects
    ConfirmPermanentDelete{}                       -> workspaceMutationEffects
    DocumentPermanentlyDeleted{}                   -> workspaceLinkEffects
    RequestRestoreAllTrash                         -> workspaceMutationEffects
    CancelBulkTrash                                -> workspaceMutationEffects
    BulkTrashTargetsLoaded{}                       -> workspaceLinkEffects
    BulkTrashStepCompleted{}                       -> workspaceLinkEffects
    BulkRestoreAllTrashFinished{}                  -> workspaceLinkEffects
    RequestEmptyTrash                              -> workspaceMutationEffects
    CancelEmptyTrash                               -> workspaceMutationEffects
    ConfirmEmptyTrash                              -> workspaceMutationEffects
    BulkEmptyTrashFinished{}                       -> workspaceLinkEffects
    OpenInternalDocumentLink{}                     -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    OpenWikiLinkTitle{}                            -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    WikiLinkLookupLoaded{}                         -> workspaceLinkEffects
    RefreshDocumentBacklinks                       -> docTimestampEffects
    BacklinksLoaded{}                              -> workspaceLinkEffects { closeOverflowMenus = True }

-- | 'EditorAction' の効果を網羅分類する。
classifyEditor :: EditorAction -> ActionEffects
classifyEditor act = case act of
    EditorUndoClicked                              -> workspaceMutationEffects { closeOverflowMenus = True }
    EditorRedoClicked                              -> workspaceMutationEffects { closeOverflowMenus = True }
    EditorEventReceived evt                        -> classifyEditorEvent evt
    FlushSplitPreview{}                            -> noSideEffects
    FlushWritingStats{}                            -> noSideEffects
    FoldAllEditor                                  -> docTimestampEffects { closeOverflowMenus = True }
    UnfoldAllEditor                                -> docTimestampEffects { closeOverflowMenus = True }
    ApplyMarkdownSnippet{}                         -> workspaceMutationEffects { closeOverflowMenus = True }
    ToggleInlineFormat{}                           -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    SetHeadingLevel{}                              -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleListFormat{}                             -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleBlockquote                               -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleTaskDone                                 -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    InsertMarkdownTable                            -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ApplyTableEdit{}                               -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    RenumberOrderedList                            -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    InsertLinkSnippet                              -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ApplyRubySnippet{}                             -> workspaceMutationEffects { closeOverflowMenus = True }
    EditorIndentMore                               -> workspaceMutationEffects
    EditorIndentLess                               -> workspaceMutationEffects
    ToggleSearchPanel{}                            -> noSideEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleReplaceRow                               -> noSideEffects { affectWritingStats = True }
    CloseSearchPanel                               -> noSideEffects { affectWritingStats = True }
    UpdateSearchQuery{}                            -> noSideEffects { affectWritingStats = True }
    UpdateReplaceText{}                            -> noSideEffects { affectWritingStats = True }
    ToggleSearchCaseSensitive                      -> noSideEffects { affectWritingStats = True }
    ToggleSearchWholeWord                          -> noSideEffects { affectWritingStats = True }
    ToggleSearchRegex                              -> noSideEffects { affectWritingStats = True }
    FindNextMatch                                  -> noSideEffects { affectWritingStats = True }
    FindPrevMatch                                  -> noSideEffects { affectWritingStats = True }
    ReplaceCurrentMatch                            -> workspaceMutationEffects
    ReplaceAllMatches                              -> workspaceMutationEffects
    PrintCurrentDocument                           -> docTimestampEffects { flushPendingBody = True, closeOverflowMenus = True }
    CopyPreviewCode{}                              -> docTimestampEffects
    PreviewCodeCopied{}                            -> docTimestampEffects
    TogglePreviewTaskCheckbox{}                    -> workspaceMutationEffects { flushPendingBody = True }
    ExpandPreviewBlocks{}                          -> workspaceMutationEffects { affectPreview = False }
    ToggleStatsPopover                             -> noSideEffects { flushPendingBody = True, affectWritingStats = True }
    CloseStatsPopover                              -> noSideEffects
    UpdateWritingGoalInput{}                       -> docTimestampEffects
    ApplyWritingGoal                               -> docTimestampEffects { affectWritingStats = True }
    SetWritingGoalPreset{}                         -> docTimestampEffects { affectWritingStats = True }
    ClearWritingGoal                               -> docTimestampEffects { affectWritingStats = True }

-- | 'ExtensionAction' の効果を網羅分類する。
classifyExtension :: ExtensionAction -> ActionEffects
classifyExtension act = case act of
    ToggleExtensionsPanel                          -> docTimestampEffects { affectWritingStats = True, closeOverflowMenus = True }
    ToggleExtensionEnabled{}                       -> workspaceMutationEffects
    UpdateExtensionParam{}                         -> docTimestampEffects { affectWritingStats = True }
    TogglePinQuickBarCommand{}                     -> docTimestampEffects { affectWritingStats = True }
    MovePinQuickBarCommand{}                       -> docTimestampEffects { affectWritingStats = True }
    ResetQuickBarCommands                          -> docTimestampEffects { affectWritingStats = True }
    ToggleSaveHookCommand{}                        -> docTimestampEffects
    OpenExtensionParamPrompt{}                     -> docTimestampEffects
    UpdateExtensionParamPromptValue{}              -> docTimestampEffects
    ConfirmExtensionParamPrompt                    -> workspaceMutationEffects { flushPendingBody = True, mayChangeDocument = False }
    CancelExtensionParamPrompt                     -> docTimestampEffects
    ToggleLintPanel                                -> docTimestampEffects { flushPendingBody = True, affectPreview = True, closeOverflowMenus = True }
    ClearLintDiagnostics                           -> docTimestampEffects
    JumpToDiagnostic{}                             -> docTimestampEffects { flushPendingBody = True }
    ApplyDiagnosticQuickFix{}                      -> workspaceMutationEffects { flushPendingBody = True, mayChangeDocument = False }
    ApplyAllDiagnosticQuickFixes                   -> workspaceMutationEffects { flushPendingBody = True, mayChangeDocument = False }
    RerunLastLintCommand                           -> docTimestampEffects { flushPendingBody = True }
    RunExtensionCommand{}                          -> workspaceMutationEffects { flushPendingBody = True }

-- | 'PaletteAction' の効果を網羅分類する。
classifyPalette :: PaletteAction -> ActionEffects
classifyPalette act = case act of
    ToggleCommandPalette                           -> noSideEffects { closeOverflowMenus = True }
    OpenQuickSwitcher                              -> noSideEffects { closeOverflowMenus = True }
    OpenGoToLinePalette                            -> noSideEffects { closeOverflowMenus = True }
    SetPaletteMode{}                               -> noSideEffects
    CloseCommandPalette                            -> noSideEffects
    UpdateCommandPaletteQuery{}                    -> noSideEffects
    QuickSwitcherSearchDebounceFired{}             -> docTimestampEffects
    QuickSwitcherDocsLoaded{}                      -> workspaceLinkEffects { closeOverflowMenus = True }
    JumpToLineNumber{}                             -> docTimestampEffects
    PaletteMoveSelection{}                         -> noSideEffects
    PaletteConfirmSelection                        -> workspaceMutationEffects
    SelectQuickSwitcherDocument{}                  -> workspaceMutationEffects
    ExecutePaletteAppCommand{}                     -> workspaceMutationEffects
    ExecutePaletteExtensionCommand{}               -> workspaceMutationEffects
    ExecutePaletteMacroBasic{}                     -> workspaceMutationEffects
    ExecutePaletteMacroSlot{}                      -> workspaceMutationEffects

-- | 'OfflineSyncAction' の効果を網羅分類する。
classifyOfflineSync :: OfflineSyncAction -> ActionEffects
classifyOfflineSync act = case act of
    NetworkStatusChanged{}                         -> workspaceMutationEffects
    OfflineStoreLoaded{}                           -> workspaceLinkEffects
    OfflineSummariesLoaded{}                       -> workspaceLinkEffects
    CursorPositionsLoaded{}                        -> workspaceMutationEffects
    DocViewModesLoaded{}                           -> docTimestampEffects { affectPreview = True }
    CachedDocumentLoaded{}                         -> workspaceLinkEffects
    OfflineWriteChecked{}                          -> workspaceMutationEffects
    PendingSavePersisted{}                         -> workspaceLinkEffects
    CachedDocWriteChecked{}                        -> workspaceMutationEffects
    TriggerSyncQueue                               -> workspaceMutationEffects
    SyncLockAcquired{}                             -> workspaceMutationEffects
    TabEventReceived{}                             -> workspaceMutationEffects
    TabDocReloaded{}                               -> workspaceLinkEffects
    TabPendingReloaded{}                           -> workspaceLinkEffects
    OfflineBodySearchFinished{}                    -> docTimestampEffects { affectWritingStats = True }
    StoredDraftProbed{}                            -> docTimestampEffects { affectWritingStats = True }
    SyncConflictPersisted{}                        -> workspaceMutationEffects { affectPreview = False }
    SyncItemCompleted{}                            -> workspaceLinkEffects
    SyncRetryTimerFired{}                          -> docTimestampEffects
    SyncReconnectProbed{}                          -> docTimestampEffects
    ApplyConflictLocalCopy{}                       -> workspaceMutationEffects { flushPendingBody = True }
    ConflictLocalApplyLoaded{}                     -> workspaceMutationEffects
    RecoverConflictAsNewDocument{}                 -> workspaceMutationEffects { flushPendingBody = True }
    ConflictRecoveredAsNew{}                       -> workspaceLinkEffects
    DismissSyncConflict{}                          -> workspaceMutationEffects
    DraftsLoaded{}                                 -> workspaceMutationEffects
    DraftStorageEventReceived{}                    -> docTimestampEffects { affectWritingStats = True }
    ApplyStaleDraft                                -> workspaceMutationEffects
    DiscardCurrentDraft                            -> workspaceMutationEffects
    RecoverOrphanedDraft{}                         -> workspaceMutationEffects { flushPendingBody = True }
    OrphanDraftRecovered{}                         -> workspaceLinkEffects
    DiscardOrphanedDraft{}                         -> workspaceMutationEffects

-- | 'PrefsSyncAction' の効果を網羅分類する。
classifyPrefsSync :: PrefsSyncAction -> ActionEffects
classifyPrefsSync act = case act of
    UserExtensionPrefsLoaded{}                     -> workspaceMutationEffects
    CachedTemplatesLoaded{}                        -> docTimestampEffects
    RecentDocIdsLoaded{}                           -> docTimestampEffects
    ServerUserPreferencesLoaded{}                  -> workspaceLinkEffects
    ServerUserPreferencesSaved{}                   -> workspaceLinkEffects
    ServerCursorPositionsLoaded{}                  -> workspaceLinkEffects
    ServerCursorPositionsSaved{}                   -> workspaceLinkEffects
    TriggerSyncPreferencesNow                      -> docTimestampEffects { affectWritingStats = True }
    CursorPositionTimestamped{}                    -> docTimestampEffects { affectWritingStats = True }

-- | 'VersionInfoAction' の効果を網羅分類する。
classifyVersionInfo :: VersionInfoAction -> ActionEffects
classifyVersionInfo act = case act of
    OpenVersionInfoModal        -> docTimestampEffects { closeOverflowMenus = True }
    CloseVersionInfoModal       -> docTimestampEffects
    RefreshVersionInfo          -> docTimestampEffects
    VersionDiagnosticsLoaded{}  -> docTimestampEffects
    CopyRuntimeDiagnostics      -> docTimestampEffects
    RuntimeDiagnosticsCopied{}  -> docTimestampEffects
    ServerVersionLoadedResult{} -> workspaceLinkEffects
    TriggerSwUpdateCheck        -> docTimestampEffects
    SwUpdateCheckCompleted{}    -> docTimestampEffects
    RequestRebuildAppCache      -> docTimestampEffects
    CancelRebuildAppCache       -> docTimestampEffects
    ConfirmRebuildAppCache      -> docTimestampEffects { flushPendingBody = True }
    AppCacheRebuildCompleted{}  -> docTimestampEffects

-- | 'ExportModalAction' の効果を網羅分類する。
classifyExportModal :: ExportModalAction -> ActionEffects
classifyExportModal act = case act of
    ExportCurrentDocument           -> noSideEffects { flushPendingBody = True, closeOverflowMenus = True }
    OpenExportModal                 -> noSideEffects { flushPendingBody = True, closeOverflowMenus = True }
    CloseExportModal                -> noSideEffects
    SetExportTarget{}               -> noSideEffects
    SetExportBoutenOption{}         -> noSideEffects
    SetExportHtmlBoutenStyle{}      -> noSideEffects
    SetExportHtmlWritingDirection{} -> noSideEffects
    ToggleExportStripMarkdown       -> noSideEffects
    ExecuteConvertedExport          -> noSideEffects { flushPendingBody = True }
    CopyConvertedExport             -> noSideEffects { flushPendingBody = True }
    ConvertedExportCopied{}         -> noSideEffects
    CopyConvertedRichHtml           -> noSideEffects { flushPendingBody = True }
    ConvertedRichHtmlCopied{}       -> noSideEffects
    ExportFinished{}                -> noSideEffects

-- | 'AccountSettingsAction' の効果を網羅分類する。
classifyAccountSettings :: AccountSettingsAction -> ActionEffects
classifyAccountSettings act = case act of
    ToggleAccountSettings                 -> docTimestampEffects { closeOverflowMenus = True }
    InputAccountDisplayName{}             -> docTimestampEffects
    SubmitAccountProfile                  -> docTimestampEffects
    AccountProfileUpdated{}               -> workspaceLinkEffects
    InputCurrentPassword{}                -> docTimestampEffects
    InputNewPassword{}                    -> docTimestampEffects
    InputNewPasswordConfirm{}             -> docTimestampEffects
    ToggleCurrentPasswordVisibility       -> docTimestampEffects
    ToggleNewPasswordVisibility           -> docTimestampEffects
    ToggleNewPasswordConfirmVisibility    -> docTimestampEffects
    SubmitChangePassword                  -> docTimestampEffects
    PasswordChanged{}                     -> workspaceLinkEffects
    RequestRevokeAllSessions              -> docTimestampEffects
    CancelRevokeAllSessions               -> docTimestampEffects
    ConfirmRevokeAllSessions              -> docTimestampEffects
    AllSessionsRevoked{}                  -> workspaceLinkEffects
    RefreshStorageUsage                   -> docTimestampEffects
    StorageUsageLoaded{}                  -> workspaceLinkEffects
    ToggleDocumentStorageUsage            -> docTimestampEffects
    SelectDocumentStorageUsageStatus{}    -> docTimestampEffects
    LoadMoreDocumentStorageUsage          -> docTimestampEffects
    DocumentStorageUsageLoaded{}          -> workspaceLinkEffects
    OpenDocumentFromStorageUsage{}        -> workspaceMutationEffects { flushPendingBody = True }
    LocalCacheUsageLoaded{}               -> docTimestampEffects
    RequestClearLocalCache                -> docTimestampEffects
    CancelClearLocalCache                 -> docTimestampEffects
    ConfirmClearLocalCache                -> docTimestampEffects
    LocalCacheCleared{}                   -> workspaceLinkEffects
    SelectTrashRetentionDays{}            -> docTimestampEffects
    SubmitTrashRetention                  -> docTimestampEffects
    TrashRetentionSaved{}                 -> workspaceLinkEffects
    RefreshActiveSessions                 -> docTimestampEffects
    ActiveSessionsLoaded{}                -> workspaceLinkEffects
    RevokeActiveSession{}                 -> docTimestampEffects
    ActiveSessionRevoked{}                -> workspaceLinkEffects
    RequestRevokeOtherSessions            -> docTimestampEffects
    CancelRevokeOtherSessions             -> docTimestampEffects
    ConfirmRevokeOtherSessions            -> docTimestampEffects
    OtherSessionsRevoked{}                -> workspaceLinkEffects
    InputDeleteAccountPassword{}          -> docTimestampEffects
    ToggleDeleteAccountPasswordVisibility -> docTimestampEffects
    RequestDeleteAccount                  -> docTimestampEffects
    CancelDeleteAccount                   -> docTimestampEffects
    ConfirmDeleteAccount                  -> docTimestampEffects
    AccountDeleted{}                      -> workspaceLinkEffects

-- | 'MacroAction' の効果を網羅分類する。
classifyMacro :: MacroAction -> ActionEffects
classifyMacro act = case act of
    ToggleMacroRecording          -> noSideEffects { closeOverflowMenus = True }
    StopMacroRecording            -> noSideEffects { closeOverflowMenus = True }
    PlayActiveMacroOnce           -> noSideEffects { closeOverflowMenus = True }
    PlayMacroSlotOnce{}           -> noSideEffects { closeOverflowMenus = True }
    OpenMacroRepeatModal{}        -> noSideEffects { closeOverflowMenus = True }
    CloseMacroRepeatModal         -> noSideEffects
    UpdateMacroRepeatSlot{}       -> noSideEffects
    UpdateMacroRepeatCountInput{} -> noSideEffects
    ToggleMacroRepeatUntilEnd     -> noSideEffects
    ExecuteMacroRepeat            -> noSideEffects
    OpenMacroManagerModal         -> noSideEffects { closeOverflowMenus = True }
    CloseMacroManagerModal        -> noSideEffects
    SelectMacroSlot{}             -> noSideEffects
    UpdateMacroNewSlotName{}      -> noSideEffects
    SaveActiveMacroAsNewSlot      -> noSideEffects
    StartRenameMacroSlot{}        -> noSideEffects
    UpdateMacroRenameInput{}      -> noSideEffects
    ConfirmRenameMacroSlot        -> noSideEffects
    CancelRenameMacroSlot         -> noSideEffects
    DeleteMacroSlot{}             -> noSideEffects
    RequestDeleteMacroSlot{}      -> noSideEffects
    CancelDeleteMacroSlot         -> noSideEffects
    DuplicateMacroSlot{}          -> noSideEffects
    DeleteMacroStep{}             -> noSideEffects
    MoveMacroStep{}               -> noSideEffects
    CancelMacroReplay             -> noSideEffects
    ExportMacrosJson              -> noSideEffects
    MacrosJsonExported{}          -> noSideEffects
    RequestImportMacrosJson       -> noSideEffects
    MacrosJsonFilePicked{}        -> noSideEffects

-- | 'BackupZipAction' の効果を網羅分類する。
classifyBackupZip :: BackupZipAction -> ActionEffects
classifyBackupZip act = case act of
    RequestBulkExport                    -> docTimestampEffects { closeOverflowMenus = True }
    CancelBulkExport                     -> docTimestampEffects
    BulkExportPageLoaded{}               -> workspaceLinkEffects
    BulkExportStreamStarted{}            -> docTimestampEffects
    BulkExportDocLoaded{}                -> workspaceLinkEffects
    BulkExportBatchLoaded{}              -> workspaceLinkEffects
    BulkExportDocAppended{}              -> docTimestampEffects
    OfflineBulkExportLoaded{}            -> docTimestampEffects
    OfflineBulkExportStreamStarted{}     -> docTimestampEffects
    OfflineBulkExportDocLoaded{}         -> docTimestampEffects
    OfflineBulkExportDocAppended{}       -> docTimestampEffects
    BulkExportFinished{}                 -> workspaceLinkEffects
    ToggleBackupIncludeTrashed           -> docTimestampEffects
    ToggleBackupIncludeRevisions         -> docTimestampEffects
    BulkExportDocRevisionsLoaded{}       -> workspaceLinkEffects
    BulkExportDocRevisionDetailLoaded{}  -> workspaceLinkEffects
    OpenBackupZipModal                   -> docTimestampEffects { closeOverflowMenus = True }
    CloseBackupZipModal                  -> docTimestampEffects
    SetZipExportScope{}                  -> docTimestampEffects
    RequestZipExport                     -> docTimestampEffects
    CancelZipExport                      -> docTimestampEffects
    ZipExportPageLoaded{}                -> workspaceLinkEffects
    ZipExportStreamStarted{}             -> docTimestampEffects
    ZipExportDocLoaded{}                 -> workspaceLinkEffects
    ZipExportBatchLoaded{}               -> workspaceLinkEffects
    ZipExportDocAppended{}               -> docTimestampEffects
    OfflineZipExportLoaded{}             -> docTimestampEffects
    OfflineZipExportStreamStarted{}      -> docTimestampEffects
    OfflineZipExportDocLoaded{}          -> docTimestampEffects
    OfflineZipExportDocAppended{}        -> docTimestampEffects
    ZipExportFinished{}                  -> workspaceLinkEffects
    RequestPickBackupJsonFile            -> docTimestampEffects
    BackupJsonFilePicked{}               -> docTimestampEffects
    BackupOrZipFilePicked{}              -> docTimestampEffects
    ClearBackupRestoreFile               -> docTimestampEffects
    SetBackupRestoreConflictPolicy{}     -> docTimestampEffects
    BackupRestoreExistingPageLoaded{}    -> workspaceLinkEffects
    BackupRestoreExistingOfflineLoaded{} -> docTimestampEffects
    StartBackupRestore                   -> docTimestampEffects
    CancelBackupRestore                  -> docTimestampEffects
    ZipRestoreEntryRead{}                -> docTimestampEffects
    RestoreItemCompleted{}               -> workspaceLinkEffects
    RestoreOfflineItemSaved{}            -> docTimestampEffects { affectLinkCandidates = True }
    ToggleImportParseFrontmatter         -> docTimestampEffects
    RequestImportDocument                -> workspaceMutationEffects { flushPendingBody = True, closeOverflowMenus = True }
    ImportFilePicked{}                   -> workspaceMutationEffects
    DocumentImported{}                   -> workspaceLinkEffects
    OfflineImportCreated{}               -> workspaceLinkEffects
    MultiImportFinished{}                -> workspaceLinkEffects
    MultiImportFileRead{}                -> workspaceMutationEffects
    MultiImportItemCompleted{}           -> workspaceLinkEffects
    MultiImportOfflineItemSaved{}        -> workspaceLinkEffects
    CancelMultiImport                    -> workspaceMutationEffects
    FileDropped{}                        -> docTimestampEffects { closeOverflowMenus = True }
    DropImportConfirmed{}                -> docTimestampEffects

-- | 'RevisionDiffAction' の効果を網羅分類する。
classifyRevisionDiff :: RevisionDiffAction -> ActionEffects
classifyRevisionDiff act = case act of
    ToggleRevisionHistory                -> docTimestampEffects { closeOverflowMenus = True }
    RefreshRevisionHistory               -> docTimestampEffects
    LoadMoreRevisions                    -> docTimestampEffects
    RevisionListLoaded{}                 -> workspaceLinkEffects
    SelectRevision{}                     -> docTimestampEffects
    RevisionDetailLoaded{}               -> workspaceLinkEffects
    SetRevisionDetailTab RevTabBody      -> docTimestampEffects
    SetRevisionDetailTab RevTabDiff      -> docTimestampEffects
    SetRevisionDetailTab RevTabCompare   -> docTimestampEffects
    SetRevisionDetailTab RevTabDraftDiff -> docTimestampEffects { flushPendingBody = True }
    SetCompareFromRevision{}             -> docTimestampEffects
    SetCompareToRevision{}               -> docTimestampEffects
    SetCompareContextLines{}             -> docTimestampEffects
    SetDiffDisplayMode{}                 -> docTimestampEffects
    OpenDiffBeforeSaveModal              -> docTimestampEffects { flushPendingBody = True, closeOverflowMenus = True }
    CloseDiffBeforeSaveModal             -> docTimestampEffects
    SetDiffBeforeSaveContext{}           -> docTimestampEffects
    SetDiffBeforeSaveNote{}              -> docTimestampEffects
    SetDiffBeforeSaveLabel{}             -> docTimestampEffects
    ExpandDiffBeforeSave{}               -> docTimestampEffects
    SaveFromDiffBeforeSave               -> workspaceMutationEffects { flushPendingBody = True }
    ToggleRevisionNamedOnly              -> docTimestampEffects
    SetRevisionSearchInput{}             -> docTimestampEffects
    SubmitRevisionSearch                 -> docTimestampEffects
    ClearRevisionSearch                  -> docTimestampEffects
    SetRevisionDetailContextLines{}      -> docTimestampEffects
    SetRevisionDraftDiffContext{}        -> docTimestampEffects { flushPendingBody = True }
    RefreshRevisionDraftDiff             -> docTimestampEffects { flushPendingBody = True }
    StartEditRevisionMeta{}              -> docTimestampEffects
    CancelEditRevisionMeta               -> docTimestampEffects
    SetEditRevisionNoteInput{}           -> docTimestampEffects
    SetEditRevisionLabelInput{}          -> docTimestampEffects
    SaveRevisionMeta                     -> docTimestampEffects
    RevisionMetaSaved{}                  -> workspaceLinkEffects
    ForkFromRevision{}                   -> docTimestampEffects { flushPendingBody = True, closeOverflowMenus = True }
    RevisionForked{}                     -> workspaceLinkEffects
    CopyRevisionBody                     -> docTimestampEffects
    RevisionBodyCopied{}                 -> docTimestampEffects
    ExportRevisionBody                   -> docTimestampEffects
    CompareRevisions                     -> docTimestampEffects
    RevisionsCompared{}                  -> workspaceLinkEffects
    RequestRestoreRevision{}             -> docTimestampEffects
    CancelRestoreRevision                -> docTimestampEffects
    ConfirmRestoreRevision{}             -> docTimestampEffects
    RevisionRestored{}                   -> workspaceLinkEffects
    ExpandRevisionBody{}                 -> docTimestampEffects
    ExpandRevisionDiff{}                 -> docTimestampEffects
    OpenPruneRevisionsModal{}            -> docTimestampEffects { closeOverflowMenus = True }
    ClosePruneRevisionsModal             -> docTimestampEffects
    SelectPruneRevisionsMode{}           -> docTimestampEffects
    SetPruneCustomKeepInput{}            -> docTimestampEffects
    ApplyPruneCustomKeep                 -> docTimestampEffects
    PruneRevisionsPreviewLoaded{}        -> workspaceLinkEffects
    ConfirmPruneRevisions                -> docTimestampEffects
    PruneRevisionsCompleted{}            -> workspaceLinkEffects

-- | 'DraftCenterMergeAction' の効果を網羅分類する。
classifyDraftCenterMerge :: DraftCenterMergeAction -> ActionEffects
classifyDraftCenterMerge act = case act of
    OpenConflictMerge{}                -> docTimestampEffects
    ConflictMergeLoaded{}              -> workspaceLinkEffects
    SelectMergeChoice{}                -> docTimestampEffects
    SelectMergeMetadataChoice{}        -> docTimestampEffects
    SelectAllMergeChoices{}            -> docTimestampEffects
    ToggleMergeCleanRegion{}           -> docTimestampEffects
    JumpToNextUnresolvedConflict       -> docTimestampEffects
    SaveResolvedMerge                  -> workspaceMutationEffects
    ConflictMergeSaved{}               -> workspaceLinkEffects
    ConflictMergeReloaded{}            -> workspaceLinkEffects
    CloseConflictMerge                 -> docTimestampEffects
    OpenDraftCenter                    -> docTimestampEffects { flushPendingBody = True, closeOverflowMenus = True }
    CloseDraftCenter                   -> docTimestampEffects
    DraftCenterOpenDocument{}          -> workspaceMutationEffects { flushPendingBody = True }
    DraftCenterDiscardDraft{}          -> workspaceMutationEffects { flushPendingBody = True }
    DraftCenterRequestDiscardAllDrafts -> docTimestampEffects
    DraftCenterCancelDiscardAllDrafts  -> docTimestampEffects
    DraftCenterConfirmDiscardAllDrafts -> workspaceMutationEffects { flushPendingBody = True }
    DraftCenterSyncNow                 -> docTimestampEffects
    DraftCenterOpenMerge{}             -> docTimestampEffects
    DraftCenterRecoverOrphan{}         -> workspaceMutationEffects { flushPendingBody = True }
    DraftCenterDiscardOrphan{}         -> docTimestampEffects
    DraftCenterRecoverConflictAsNew{}  -> workspaceMutationEffects { flushPendingBody = True }
    DraftCenterDiscardConflict{}       -> docTimestampEffects
    SetMergeViewTab{}                  -> docTimestampEffects
    SetMergeCompareBaseline{}          -> docTimestampEffects
    SetMergePreviewBaseline{}          -> docTimestampEffects
    ExpandMergePreviewDiff{}           -> docTimestampEffects
    FocusMergeConflict{}               -> docTimestampEffects
    JumpToMergeConflictStep{}          -> docTimestampEffects
    InsertConflictCustomTemplate{}     -> docTimestampEffects
    SaveMergedAsNewDocument            -> docTimestampEffects { flushPendingBody = True }
    MergedSavedAsNew{}                 -> workspaceLinkEffects

-- | 'ShareAction' の効果を網羅分類する。
classifyShare :: ShareAction -> ActionEffects
classifyShare act = case act of
    ShareOpenModal                      -> docTimestampEffects { closeOverflowMenus = True }
    ShareCloseModal                     -> docTimestampEffects
    ShareOriginLoaded{}                 -> docTimestampEffects
    ShareStatusLoaded{}                 -> workspaceLinkEffects
    ShareSelectExpiry{}                 -> docTimestampEffects
    ShareInputPasscode{}                -> docTimestampEffects
    ShareTogglePasscodeVisibility       -> docTimestampEffects
    ShareToggleClearPasscode{}          -> docTimestampEffects
    ShareSubmit                         -> docTimestampEffects
    ShareRequestRotate                  -> docTimestampEffects
    ShareCancelRotate                   -> docTimestampEffects
    ShareConfirmRotate                  -> docTimestampEffects
    ShareSaved{}                        -> workspaceLinkEffects
    ShareRequestStop                    -> docTimestampEffects
    ShareCancelStop                     -> docTimestampEffects
    ShareConfirmStop                    -> docTimestampEffects
    ShareDeleted{}                      -> workspaceLinkEffects
    ShareCopyUrl                        -> docTimestampEffects
    ShareUrlCopied{}                    -> docTimestampEffects
    SharePublicLoaded{}                 -> docTimestampEffects
    SharePublicInputPasscode{}          -> docTimestampEffects
    SharePublicTogglePasscodeVisibility -> docTimestampEffects
    SharePublicSubmitUnlock             -> docTimestampEffects
    SharePublicUnlocked{}               -> docTimestampEffects
    SharePublicToggleWritingDirection   -> docTimestampEffects
    SharePublicRetry                    -> docTimestampEffects
    SharePublicExit                     -> workspaceLinkEffects

-- | 'TemplateAction' の効果を網羅分類する。
classifyTemplate :: TemplateAction -> ActionEffects
classifyTemplate act = case act of
    TemplateOpenModal             -> docTimestampEffects { closeOverflowMenus = True }
    TemplateCloseModal            -> docTimestampEffects
    TemplateReload                -> docTimestampEffects
    TemplateUpdateCreateTitle{}   -> docTimestampEffects
    TemplateTogglePreview{}       -> docTimestampEffects
    TemplateRequestCreateDoc{}    -> docTimestampEffects { flushPendingBody = True, closeOverflowMenus = True, mayChangeDocument = True }
    TemplateStartCreate           -> docTimestampEffects
    TemplateStartEdit{}           -> docTimestampEffects
    TemplateFillFromCurrentDoc    -> docTimestampEffects { flushPendingBody = True }
    TemplateUpdateName{}          -> docTimestampEffects
    TemplateUpdateTitlePattern{}  -> docTimestampEffects
    TemplateUpdateBodyPattern{}   -> docTimestampEffects
    TemplateUpdateFormat{}        -> docTimestampEffects
    TemplateUpdateFolder{}        -> docTimestampEffects
    TemplateUpdateTags{}          -> docTimestampEffects
    TemplateSubmitForm            -> docTimestampEffects
    TemplateRequestDelete{}       -> docTimestampEffects
    TemplateCancelDelete          -> docTimestampEffects
    TemplateConfirmDelete{}       -> docTimestampEffects
    TemplatePreviewTimeLoaded{}   -> docTimestampEffects
    TemplatesLoaded{}             -> workspaceLinkEffects
    TemplateSaved{}               -> workspaceLinkEffects
    TemplateDeleted{}             -> workspaceLinkEffects
    TemplateDocReadyToCreate{}    -> workspaceMutationEffects

-- | 'BulkOrganizeAction' の効果を網羅分類する。
classifyBulkOrganize :: BulkOrganizeAction -> ActionEffects
classifyBulkOrganize act = case act of
    BulkToggleSelectMode          -> docTimestampEffects { closeOverflowMenus = True }
    BulkToggleDoc{}               -> docTimestampEffects { closeOverflowMenus = True }
    BulkSelectAllVisible          -> docTimestampEffects { closeOverflowMenus = True }
    BulkClearSelection            -> docTimestampEffects { closeOverflowMenus = True }
    BulkSetPanel{}                -> docTimestampEffects { closeOverflowMenus = True }
    BulkUpdateFolderInput{}       -> docTimestampEffects { closeOverflowMenus = True }
    BulkUpdateTagsInput{}         -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitMoveFolder          -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitMoveToRoot          -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitAddTags             -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitRemoveTags          -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitSetPinned{}         -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitSoftDelete          -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitRestore             -> docTimestampEffects { closeOverflowMenus = True }
    BulkRequestPermanentDelete    -> docTimestampEffects { closeOverflowMenus = True }
    BulkCancelPermanentDelete     -> docTimestampEffects { closeOverflowMenus = True }
    BulkConfirmPermanentDelete    -> docTimestampEffects { closeOverflowMenus = True }
    BulkOpenFolderManage{}        -> docTimestampEffects { closeOverflowMenus = True }
    BulkCloseFolderManage         -> docTimestampEffects { closeOverflowMenus = True }
    BulkUpdateFolderRenameInput{} -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitRenameFolder        -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitDeleteFolderRoot    -> docTimestampEffects { closeOverflowMenus = True }
    BulkRequestDeleteFolderTrash  -> docTimestampEffects { closeOverflowMenus = True }
    BulkConfirmDeleteFolderTrash  -> docTimestampEffects { closeOverflowMenus = True }
    BulkToggleTagManager          -> docTimestampEffects { closeOverflowMenus = True }
    BulkSelectManageTag{}         -> docTimestampEffects { closeOverflowMenus = True }
    BulkCloseManageTag            -> docTimestampEffects { closeOverflowMenus = True }
    BulkUpdateTagRenameInput{}    -> docTimestampEffects { closeOverflowMenus = True }
    BulkSubmitRenameTag           -> docTimestampEffects { closeOverflowMenus = True }
    BulkRequestDeleteTag          -> docTimestampEffects { closeOverflowMenus = True }
    BulkConfirmDeleteTag          -> docTimestampEffects { closeOverflowMenus = True }

-- | 'ShortcutEditorAction' の効果を網羅分類する。
classifyShortcutEditor :: ShortcutEditorAction -> ActionEffects
classifyShortcutEditor act = case act of
    OpToggleEditMode               -> docTimestampEffects { affectWritingStats = True }
    OpStartRecording{}             -> docTimestampEffects { affectWritingStats = True }
    OpCancelRecording              -> docTimestampEffects { affectWritingStats = True }
    OpConfirmConflict              -> docTimestampEffects { affectWritingStats = True }
    OpCancelConflict               -> docTimestampEffects { affectWritingStats = True }
    OpDisableTarget{}              -> docTimestampEffects { affectWritingStats = True }
    OpResetTarget{}                -> docTimestampEffects { affectWritingStats = True }
    OpRequestResetAll              -> docTimestampEffects { affectWritingStats = True }
    OpCancelResetAll               -> docTimestampEffects { affectWritingStats = True }
    OpResetAll                     -> docTimestampEffects { affectWritingStats = True }
    OpExportShortcutsJson          -> docTimestampEffects { affectWritingStats = True }
    OpImportShortcutsJson          -> docTimestampEffects { affectWritingStats = True }
    OpUpdateSearchQuery{}          -> docTimestampEffects { affectWritingStats = True }
    OpToggleModifiedOnly           -> docTimestampEffects { affectWritingStats = True }
    OpToggleReverseLookup          -> docTimestampEffects { affectWritingStats = True }
    OpClearReverseLookup           -> docTimestampEffects { affectWritingStats = True }
    OpEnableTouchKeyboardCustomize -> docTimestampEffects { affectWritingStats = True }
    ShortcutsJsonExported{}        -> docTimestampEffects
    ShortcutsJsonFilePicked{}      -> docTimestampEffects
