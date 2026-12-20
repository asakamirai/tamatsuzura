{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.Update.Display
    ( handleVersionInfoAction
    , handleClientPreferencesLoaded
    , handleGuestDisplaySettingsLoaded
    , handleSetSyncDisplaySettings
    , handleToggleDisplaySettings
    , handleToggleDisplayAdvancedSettings
    , handleToggleHeaderMenu
    , handleToggleListBottomMenu
    , handleToggleToolbarMenu
    , handleCloseOverflowMenus
    , handleToggleDocRowMenu
    , handleCloseDocRowMenu
    , handleViewportNarrowChanged
    , handleViewportCompactChanged
    , handleCoarsePointerChanged
    , handlePlatformDetected
    , handleBrowserLocaleDetected
    , handleSetThemeMode
    , handleSetUiLocale
    , handleSetEditorFontSize
    , handleSetLayoutDensity
    , handleSetMobileToolbarPosition
    , handleSetShowInvisibles
    , handleSetEditorFontFamily
    , handleSetEditorLineHeight
    , handleSetEditorContentWidth
    , handleSetShowLineNumbers
    , handleSetLineWrapping
    , handleSetTypewriterScroll
    , handleToggleDesktopSidebar
    , handleSetSplitRatioPercent
    , handleResetSplitRatio
    , handleSetScrollSyncEnabled
    , handleSetPreviewWritingDirection
    , handleSetRememberDocViewMode
    , handleSetMarkdownGfmBreaks
    , handleSetVerticalParagraphIndent
    , handleSetReadingSpeedCpm
    , handleSetIdleAutoSaveInterval
    , handleIdleAutoSaveTimerFired
    , handleToggleZenMode
    , handleExitZenMode
    , handleFoldAllEditor
    , handleUnfoldAllEditor
    , handleToggleOutlinePanel
    , handleCloseOutlinePanel
    , handleJumpToOutlineHeading
    , handleToggleMdHelperBar
    , handleToggleExtQuickBar
    , handleToggleListFilters
    , handleApplyMarkdownSnippet
    , handleToggleInlineFormat
    , handleSetHeadingLevel
    , handleToggleListFormat
    , handleToggleBlockquote
    , handleToggleTaskDone
    , handleInsertMarkdownTable
    , handleApplyTableEdit
    , handleRenumberOrderedList
    , handleInsertLinkSnippet
    , handleToggleShortcutsModal
    , handleCloseShortcutsModal
    , handleShortcutEditorAct
    , handleApplyRubySnippet
    , handleEditorIndentMore
    , handleEditorIndentLess
    , handleDismissError
    , handleDismissNotice
    , handleNoticeAutoDismissExpired
    , handlePauseNoticeAutoDismiss
    , handleResumeNoticeAutoDismiss
    , handleOpenVersionInfoModal
    , handleCloseVersionInfoModal
    , handleRefreshVersionInfo
    , handleVersionDiagnosticsLoaded
    , handleServerVersionLoadedResult
    , handleTriggerSwUpdateCheck
    , handleSwUpdateCheckCompleted
    , handleRequestRebuildAppCache
    , handleCancelRebuildAppCache
    , handleConfirmRebuildAppCache
    , handleAppCacheRebuildCompleted
    ) where

import           Control.Monad                   (unless, when)
import           Control.Monad.State.Class       (get)
import           Data.Foldable                   (for_)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Set                        (Set)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso                            (Effect, io, io_, modify)
import           TamaTsuzura.Client.Api
    ( ApiClientError(..)
    , fetchSystemVersion
    )
import           TamaTsuzura.Client.EditorBridge
    ( EditorCommand(..)
    , EditorStats(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , TableEditOp(..)
    , sanitizeReadingSpeedCpm
    )
import qualified TamaTsuzura.Client.Ffi          as Ffi
import           TamaTsuzura.Client.FileTransfer
    ( FileTransferClient(..)
    )
import           TamaTsuzura.Client.I18n
    ( DiffUiMessages(..)
    , ResolvedLocale
    , UiMessages(..)
    , formatApiClientError
    )
import           TamaTsuzura.Client.Macro
    ( findMacroSlot
    )
import           TamaTsuzura.Client.Markdown
    ( LocatedMarkdownBlock(..)
    , MarkdownBlock
    , hasHeadingAnchorInBlocks
    , parseMarkdownLocated
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , ExtQuickBarMode(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , OfflineStore(..)
    , PreviewWritingDirection(..)
    , ThemeMode(..)
    , UiLocale(..)
    , applySyncedDisplaySettings
    , clampSplitRatioPercent
    , defaultSplitRatioPercent
    , extractSyncedDisplaySettings
    , idleAutoSaveIntervalMs
    )
import           TamaTsuzura.Client.PrefsTransfer
    ( buildShortcutsExportSpec
    )
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , KeyChord
    , ShortcutOverride(..)
    , ShortcutPlatform(..)
    , ShortcutTarget(..)
    , applyShortcutOverride
    , defaultKeyChords
    , findConflictingTargets
    , findResetConflicts
    , resetShortcutTarget
    , sanitizeCustomShortcuts
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , DocumentId
    , isTrashed
    )
import           TamaTsuzura.Common.Revision
    ( RevisionNote
    , mkRevisionNote
    )
import           TamaTsuzura.Common.Preferences
    ( UserPreferencesPayload(..)
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    )

import           TamaTsuzura.Common.Api          (SystemVersionInfo(..))
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.State
    ( SystemDiagnosticsClient(..)
    , ClientEnv(..)
    , ServerVersionLoadState(..)
    , VersionInfoModalState(..)
    , AuthState(..)
    , currentUserProfile
    , currentUserId
    , EditorViewMode(..)
    , EditorDraft(..)
    , MobilePane(..)
    , BulkOrganizeState(..)
    , resetRevisionHistory
    , ExtensionCatalogEntry(..)
    , PendingShortcutConflict(..)
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , ClientState(..)
    , PreviewCacheState(..)
    , OutlineState(..)
    , DraftCenterState(..)
    , BulkTrashState(..)
    , PrefsSyncState(..)
    , RoutingState(..)
    , WorkspaceLoadState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( canCustomizeShortcuts
    , isExtQuickBarExpanded
    , isListFiltersExpanded
    , shouldRenderListPane
    , resetQuickSwitcherSearchState
    , dismissError
    , dismissNotice
    , expireNoticeIfMatches
    , setNoticePaused
    , canRunEditableHelper
    , canRunMarkdownHelper
    , canFoldMarkdownEditor
    , canToggleOutlinePanel
    , canToggleZenMode
    , toggleZenModeState
    , hasBlockingModalOpen
    , isCurrentDocumentDirty
    , isSwrPending
    , validateEditorDraft
    , syncWritingStatsCache
    )
import           TamaTsuzura.Client.Update.Core
    ( syncDisplaySettingsToDomAndEditor
    , knownExtensionCommandKeys
    , syncEditorShortcuts
    , withAuthedApi
    , guardAuthResponse
    , closeVersionInfoState
    , triggerSaveCurrentDocumentWithRevisionMeta
    , ensureSidebarWorkspaceLoaded
    )
import           TamaTsuzura.Client.Update.PrefsSync
    ( persistCurrentUserPrefs
    , applySyncedDisplayUpdate
    , applyDeviceLocalDisplayUpdate
    , triggerPreferencesPullOnly
    )

-- | 'ClientPreferencesLoaded' アクションを処理する: 起動時のローカルタイムゾーンオフセットと表示設定の読み込み完了
handleClientPreferencesLoaded :: ClientEnv -> Int -> DisplaySettings -> Effect () () ClientState ClientAction
handleClientPreferencesLoaded env tzOff ds = do
    modify $ \ st ->
        let effectiveDs :: DisplaySettings
            effectiveDs =
                if st.prefsSync.prefsLocalLoaded || st.prefsSync.prefsServerLoaded || st.prefsSync.userPrefsMutationSeq > 0
                    then applySyncedDisplaySettings (extractSyncedDisplaySettings st.displaySettings) ds
                    else ds
        in  syncWritingStatsCache st
                { tzOffsetMinutes = tzOff
                , displaySettings = effectiveDs
                , exportOptions   = effectiveDs.device.lastExportOptions
                , workspaceLoad   = st.workspaceLoad { displaySettingsResolved = True }
                }
    stAfter <- get
    let effDs :: DisplaySettings
        effDs = stAfter.displaySettings
    io_ $ do
        env.sendEditorCmd (CmdSetShowInvisibles effDs.synced.showInvisibles)
        env.sendEditorCmd (CmdSetEditorOptions effDs.synced.showLineNumbers effDs.synced.lineWrapping effDs.synced.typewriterScroll)
    when (isJust stAfter.selectedDocument && shouldRenderListPane stAfter) $
        ensureSidebarWorkspaceLoaded env

-- | 'GuestDisplaySettingsLoaded' アクションを処理する: 起動時の未ログイン用ゲスト基準表示設定の読み込み完了
handleGuestDisplaySettingsLoaded :: DisplaySettings -> Effect () () ClientState ClientAction
handleGuestDisplaySettingsLoaded guestDs =
    modify (\ st -> st { guestDisplaySettings = guestDs })

-- | 'SetSyncDisplaySettings' アクションを処理する: 端末共通表示設定 (12 項目) のマルチ端末サーバ同期 ON/OFF を切り替える (端末固有設定)
handleSetSyncDisplaySettings :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetSyncDisplaySettings env enabled = do
    st <- get
    when (not st.isLoggingOut && isNothing st.publicShareView) $ do
        let nextDs :: DisplaySettings
            nextDs = st.displaySettings { device = st.displaySettings.device { syncDisplaySettings = enabled } }
        modify $ \ s -> s
            { displaySettings                = nextDs
            , prefsSync = s.prefsSync
                { prefsUserDisplayLoadedOrEdited = not enabled && s.prefsSync.prefsUserDisplayLoadedOrEdited
                , prefsPreEditDisplay            = if enabled then Nothing else s.prefsSync.prefsPreEditDisplay
                }
            }
        io_ (env.offlineStore.saveDisplaySettings nextDs)
        when (enabled && isJust (currentUserId st)) $ do
            stAfter <- get
            case stAfter.authState of
                AuthAuthenticated{}
                    | stAfter.networkStatus == NetworkOnline && not stAfter.isLoggingOut ->
                        if stAfter.prefsSync.prefsPushInFlight
                            then modify (\ s -> s { prefsSync = s.prefsSync { prefsNeedPullAfterPush = True } })
                            else triggerPreferencesPullOnly env
                _ ->
                    for_ (stAfter.prefsSync.prefsLastSyncedPayload >>= (.display)) $ \ cachedSd -> do
                        modify $ \ s -> s
                            { displaySettings                = applySyncedDisplaySettings cachedSd s.displaySettings
                            , prefsSync = s.prefsSync { prefsUserDisplayLoadedOrEdited = True }
                            }
                        syncDisplaySettingsToDomAndEditor env

-- | 'ToggleDisplaySettings' アクションを処理する: 表示設定バー (ダークモード・文字サイズ) の開閉
handleToggleDisplaySettings :: Effect () () ClientState ClientAction
handleToggleDisplaySettings =
    modify $ \ st ->
        let nextOpen :: Bool
            nextOpen = not st.displaySettingsOpen
        in  st
                { displaySettingsOpen = nextOpen
                , displayAdvancedOpen = nextOpen && st.displayAdvancedOpen
                , headerMenuOpen      = False
                , listBottomMenuOpen  = False
                , openDocRowMenuId    = Nothing
                }

-- | 'ToggleDisplayAdvancedSettings' アクションを処理する: 表示設定バー内の詳細執筆設定セクションの開閉
handleToggleDisplayAdvancedSettings :: Effect () () ClientState ClientAction
handleToggleDisplayAdvancedSettings =
    modify $ \ st -> st
        { displayAdvancedOpen = not st.displayAdvancedOpen
        }

-- | 'ToggleHeaderMenu' アクションを処理する: モバイルヘッダのオーバーフローメニュー開閉
handleToggleHeaderMenu :: Effect () () ClientState ClientAction
handleToggleHeaderMenu =
    modify $ \ st -> st
        { headerMenuOpen     = not st.headerMenuOpen
        , listBottomMenuOpen = False
        , toolbarMenuOpen    = False
        , openDocRowMenuId   = Nothing
        }

-- | 'ToggleListBottomMenu' アクションを処理する: モバイル文書一覧下部操作バーの上向きメニュー開閉
handleToggleListBottomMenu :: Effect () () ClientState ClientAction
handleToggleListBottomMenu =
    modify $ \ st -> st
        { listBottomMenuOpen = not st.listBottomMenuOpen
        , headerMenuOpen     = False
        , toolbarMenuOpen    = False
        , openDocRowMenuId   = Nothing
        }

-- | 'ToggleToolbarMenu' アクションを処理する: モバイルエディタツールバーの「その他」メニュー開閉
handleToggleToolbarMenu :: Effect () () ClientState ClientAction
handleToggleToolbarMenu =
    modify $ \ st -> st
        { toolbarMenuOpen    = not st.toolbarMenuOpen
        , headerMenuOpen     = False
        , listBottomMenuOpen = False
        , openDocRowMenuId   = Nothing
        }

-- | 'CloseOverflowMenus' アクションを処理する: ヘッダ・一覧下部・ツールバー・サイドバー行メニューを閉じる
handleCloseOverflowMenus :: Effect () () ClientState ClientAction
handleCloseOverflowMenus =
    modify $ \ st -> st
        { headerMenuOpen     = False
        , listBottomMenuOpen = False
        , toolbarMenuOpen    = False
        , openDocRowMenuId   = Nothing
        }

-- | 'ToggleDocRowMenu' アクションを処理する: サイドバー文書行の「…」メニュー開閉を切り替える。
-- 同時に開ける行メニューは 1 件のみとし、ヘッダ／一覧下部／ツールバーメニューとの重なりを防ぐ。
handleToggleDocRowMenu :: DocumentId -> Effect () () ClientState ClientAction
handleToggleDocRowMenu docId =
    modify $ \ st ->
        let nextOpen :: Maybe DocumentId
            nextOpen =
                if st.openDocRowMenuId == Just docId
                    then Nothing
                    else Just docId
        in  st
                { openDocRowMenuId   = nextOpen
                , headerMenuOpen     = False
                , listBottomMenuOpen = False
                , toolbarMenuOpen    = False
                }

-- | 'CloseDocRowMenu' アクションを処理する: サイドバー文書行の「…」メニューを閉じる
handleCloseDocRowMenu :: Effect () () ClientState ClientAction
handleCloseDocRowMenu =
    modify $ \ st -> st
        { openDocRowMenuId = Nothing
        }

-- | 'ViewportNarrowChanged' アクションを処理する: ビューポート幅のモバイル狭幅 (@max-width: 899px@) 変化通知
-- 狭幅縮小時の 'ModeSplit' → 'ModeEdit' フォールバックでは記憶済み 'docViewModes' を上書きせず、
-- 手動切替なしで広幅へ戻った場合に 'ModeSplit' を復元する。
handleViewportNarrowChanged :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleViewportNarrowChanged env isNarrow = do
    modify $ \ st ->
        let (nextMode, nextSplitSuppressed)
                | isNarrow && st.editorViewMode == ModeSplit =
                    (ModeEdit, True)
                | not isNarrow
                    && st.splitFallbackSuppressed
                    && st.editorViewMode == ModeEdit
                    && isJust st.selectedDocument =
                    (ModeSplit, False)
                | not isNarrow =
                    (st.editorViewMode, False)
                | otherwise =
                    (st.editorViewMode, st.splitFallbackSuppressed)
        in  st
                { isNarrowViewport        = isNarrow
                , isCompactViewport       = isNarrow && st.isCompactViewport
                , editorViewMode          = nextMode
                , splitFallbackSuppressed = nextSplitSuppressed
                , headerMenuOpen          = isNarrow && st.headerMenuOpen
                , listBottomMenuOpen      = isNarrow && st.listBottomMenuOpen
                , toolbarMenuOpen         = isNarrow && st.toolbarMenuOpen
                , openDocRowMenuId        = Nothing
                , workspaceLoad           = st.workspaceLoad { viewportNarrowResolved = True }
                }
    stAfter <- get
    when (not isNarrow
            && not stAfter.routing.initialRoutePending
            && isNothing stAfter.routing.pendingDeepLinkDocId
            && (isJust stAfter.selectedDocument || isNothing stAfter.openingDocumentId)
            && shouldRenderListPane stAfter) $
        ensureSidebarWorkspaceLoaded env

-- | 'ViewportCompactChanged' アクションを処理する: ビューポート幅の小型スマートフォン幅 (@max-width: 600px@) 変化通知
handleViewportCompactChanged :: Bool -> Effect () () ClientState ClientAction
handleViewportCompactChanged isCompact =
    modify $ \ st ->
        let (nextMode, nextSplitSuppressed)
                | isCompact && st.editorViewMode == ModeSplit =
                    (ModeEdit, True)
                | otherwise =
                    (st.editorViewMode, st.splitFallbackSuppressed)
        in  st
                { isCompactViewport       = isCompact
                , isNarrowViewport        = st.isNarrowViewport || isCompact
                , editorViewMode          = nextMode
                , splitFallbackSuppressed = nextSplitSuppressed
                }

-- | 'CoarsePointerChanged' アクションを処理する: 主入力装置の粗ポインタ (@pointer: coarse@) 変化通知
handleCoarsePointerChanged :: Bool -> Effect () () ClientState ClientAction
handleCoarsePointerChanged isCoarse =
    modify (\ st -> st { hasCoarsePointer = isCoarse })

-- | 'PlatformDetected' アクションを処理する: 起動時のショートカット表記プラットフォーム判定結果通知
handlePlatformDetected :: ClientEnv -> ShortcutPlatform -> Effect () () ClientState ClientAction
handlePlatformDetected env platform = do
    modify $ \ st ->
        let knownCmdKeys :: Set (ExtensionId, CommandId)
            knownCmdKeys = Set.fromList
                [ (entry.metadata.extensionId, cmd.commandId)
                | entry <- st.extRuntime.extensionCatalog
                , cmd <- entry.commands
                ]
        in  st
                { shortcutPlatform = platform
                , customShortcuts  = sanitizeCustomShortcuts platform knownCmdKeys st.customShortcuts
                , shortcutEditor   = st.shortcutEditor { pendingConflict = Nothing }
                }
    syncEditorShortcuts env

-- | 'BrowserLocaleDetected' アクションを処理する: 起動時のブラウザ言語設定検出結果通知 (M70 Phase 3)
handleBrowserLocaleDetected :: ResolvedLocale -> Effect () () ClientState ClientAction
handleBrowserLocaleDetected detectedLocale =
    modify (\ st -> st { browserLocale = detectedLocale })

-- | 'SetThemeMode' アクションを処理する: 配色テーマの変更
handleSetThemeMode :: ClientEnv -> ThemeMode -> Effect () () ClientState ClientAction
handleSetThemeMode env nextTheme =
    applySyncedDisplayUpdate env (\ ds -> ds { theme = nextTheme }) Nothing

-- | 'SetUiLocale' アクションを処理する: UI 表示言語 (自動 / 日本語 / 英語) の変更 (M70 Phase 3)
handleSetUiLocale :: ClientEnv -> UiLocale -> Effect () () ClientState ClientAction
handleSetUiLocale env nextLocale =
    applySyncedDisplayUpdate env (\ ds -> ds { locale = nextLocale }) Nothing

-- | 'SetEditorFontSize' アクションを処理する: エディタ文字サイズの変更
handleSetEditorFontSize :: ClientEnv -> EditorFontSize -> Effect () () ClientState ClientAction
handleSetEditorFontSize env nextSize =
    applySyncedDisplayUpdate env (\ ds -> ds { fontSize = nextSize }) Nothing

-- | 'SetLayoutDensity' アクションを処理する: UI レイアウト密度 (自動・標準・コンパクト) の変更
handleSetLayoutDensity :: ClientEnv -> LayoutDensity -> Effect () () ClientState ClientAction
handleSetLayoutDensity env nextDensity = do
    modify (\ s -> s { listFiltersExpandedOverride = Nothing })
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { layoutDensity = nextDensity })

-- | 'SetMobileToolbarPosition' アクションを処理する: スマートフォン狭幅向け操作バー配置 (上部・下部右手・下部左手) の変更
handleSetMobileToolbarPosition :: ClientEnv -> MobileToolbarPosition -> Effect () () ClientState ClientAction
handleSetMobileToolbarPosition env nextPos = do
    when (nextPos == ToolbarTop) $
        modify (\ s -> s { listBottomMenuOpen = False })
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { mobileToolbarPosition = nextPos })

-- | 'SetShowInvisibles' アクションを処理する: エディタ内の不可視文字（全角・半角スペース・タブ・行末空白・改行）可視化の切替
handleSetShowInvisibles :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetShowInvisibles env enabled =
    applySyncedDisplayUpdate env
        (\ ds -> ds { showInvisibles = enabled })
        (Just (\ ds -> CmdSetShowInvisibles ds.showInvisibles))

-- | 'SetEditorFontFamily' アクションを処理する: エディタ・プレビュー書体 (等幅 / ゴシック / 明朝) の変更
handleSetEditorFontFamily :: ClientEnv -> EditorFontFamily -> Effect () () ClientState ClientAction
handleSetEditorFontFamily env nextFamily =
    applySyncedDisplayUpdate env (\ ds -> ds { fontFamily = nextFamily }) Nothing

-- | 'SetEditorLineHeight' アクションを処理する: エディタ・プレビュー行間 (狭め / 標準 / 広め) の変更
handleSetEditorLineHeight :: ClientEnv -> EditorLineHeight -> Effect () () ClientState ClientAction
handleSetEditorLineHeight env nextLh =
    applySyncedDisplayUpdate env (\ ds -> ds { lineHeight = nextLh }) Nothing

-- | 'SetEditorContentWidth' アクションを処理する: エディタ・プレビュー本文最大幅 (全幅 / 読書幅) の変更
handleSetEditorContentWidth :: ClientEnv -> EditorContentWidth -> Effect () () ClientState ClientAction
handleSetEditorContentWidth env nextWidth =
    applySyncedDisplayUpdate env (\ ds -> ds { contentWidth = nextWidth }) Nothing

-- | 'SetShowLineNumbers' アクションを処理する: エディタ行番号ガター表示の切替
handleSetShowLineNumbers :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetShowLineNumbers env enabled =
    applySyncedDisplayUpdate env
        (\ ds -> ds { showLineNumbers = enabled })
        (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))

-- | 'SetLineWrapping' アクションを処理する: エディタ長行折り返しの切替
handleSetLineWrapping :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetLineWrapping env enabled =
    applySyncedDisplayUpdate env
        (\ ds -> ds { lineWrapping = enabled })
        (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))

-- | 'SetTypewriterScroll' アクションを処理する: タイプライタースクロール (カーソル行の中央追従) の切替
handleSetTypewriterScroll :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetTypewriterScroll env enabled =
    applySyncedDisplayUpdate env
        (\ ds -> ds { typewriterScroll = enabled })
        (Just (\ ds -> CmdSetEditorOptions ds.showLineNumbers ds.lineWrapping ds.typewriterScroll))

-- | 'ToggleDesktopSidebar' アクションを処理する: デスクトップ広幅 (@>= 900px@) での文書一覧サイドバー折りたたみ／展開の切替
handleToggleDesktopSidebar :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleDesktopSidebar env = do
    modify (\ st -> st { openDocRowMenuId = Nothing })
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { sidebarCollapsed = not ds.sidebarCollapsed })
    stAfter <- get
    when (shouldRenderListPane stAfter) $
        ensureSidebarWorkspaceLoaded env

-- | 'SetSplitRatioPercent' アクションを処理する: 分割ペイン幅比率 (%) の設定 (20〜80 へクランプしてローカル永続化)
handleSetSplitRatioPercent :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetSplitRatioPercent env rawRatio =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { splitRatioPercent = clampSplitRatioPercent rawRatio })

-- | 'ResetSplitRatio' アクションを処理する: 分割ペイン幅比率を既定 50:50 へリセットする
handleResetSplitRatio :: ClientEnv -> Effect () () ClientState ClientAction
handleResetSplitRatio env =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { splitRatioPercent = defaultSplitRatioPercent })

-- | 'SetScrollSyncEnabled' アクションを処理する: 分割表示時のエディタ↔プレビュー双方向スクロール同期の ON/OFF 切替
handleSetScrollSyncEnabled :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetScrollSyncEnabled env enabled =
    applySyncedDisplayUpdate env (\ ds -> ds { scrollSyncEnabled = enabled }) Nothing

-- | 'SetPreviewWritingDirection' アクションを処理する: Markdown プレビューの書字方向 (横書き / 縦書き) の変更
handleSetPreviewWritingDirection ::
       ClientEnv
    -> PreviewWritingDirection
    -> Effect () () ClientState ClientAction
handleSetPreviewWritingDirection env dir =
    applySyncedDisplayUpdate env (\ ds -> ds { previewWritingDirection = dir }) Nothing

-- | 'SetRememberDocViewMode' アクションを処理する: 文書ごとの表示モード記憶 ON/OFF の切替 (端末ローカル専用)
handleSetRememberDocViewMode :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetRememberDocViewMode env enabled =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { rememberDocViewMode = enabled })

-- | 'SetMarkdownGfmBreaks' アクションを処理する: Markdown 段落内単一改行の @\<br\>@ 反映切替 (端末ローカル専用)
handleSetMarkdownGfmBreaks :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetMarkdownGfmBreaks env enabled =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { markdownGfmBreaks = enabled })

-- | 'SetVerticalParagraphIndent' アクションを処理する: 縦書きプレビューの段落 1 字下げ切替 (端末ローカル専用)
handleSetVerticalParagraphIndent :: ClientEnv -> Bool -> Effect () () ClientState ClientAction
handleSetVerticalParagraphIndent env enabled =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { verticalParagraphIndent = enabled })

-- | 'SetReadingSpeedCpm' アクションを処理する: 執筆統計の読了速度設定 (200〜1200 字/分) を更新し端末ローカルへ保存する (M67 Phase 3)
handleSetReadingSpeedCpm :: ClientEnv -> Int -> Effect () () ClientState ClientAction
handleSetReadingSpeedCpm env rawSpeed = do
    let clamped :: Int
        clamped = sanitizeReadingSpeedCpm rawSpeed
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { readingSpeedCpm = clamped })
    modify syncWritingStatsCache

-- | 'SetIdleAutoSaveInterval' アクションを処理する: オプトインのアイドル自動保存間隔を端末ローカルへ保存する (M68 Phase 2)。
-- 間隔を有効化した時点で現在文書に未保存変更があれば、その時点からカウントダウンを開始する。
handleSetIdleAutoSaveInterval :: ClientEnv -> IdleAutoSaveInterval -> Effect () () ClientState ClientAction
handleSetIdleAutoSaveInterval env interval = do
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { idleAutoSaveInterval = interval })
    stAfter <- get
    let nextSeq :: Int
        nextSeq = stAfter.draftCenter.idleAutoSaveSeq + 1
    modify (\ s -> s { draftCenter = s.draftCenter { idleAutoSaveSeq = nextSeq } })
    case (idleAutoSaveIntervalMs interval, stAfter.selectedDocument) of
        (Just delayVal, Just doc)
            | isJust (currentUserProfile stAfter)
                && not stAfter.isLoggingOut
                && not (isTrashed doc)
                && isCurrentDocumentDirty stAfter ->
                io $ do
                    env.delayMs delayVal
                    pure (IdleAutoSaveTimerFired stAfter.authSessionSeq nextSeq doc.id)
        _ -> pure ()

-- | 'IdleAutoSaveTimerFired' アクションを処理する: オプトインのアイドル自動保存タイマー満了時に、
-- 認証世代・タイマー世代・未保存変更・バリデーション・非ビジー状態をすべて確認したうえで自動保存を実行する (M68 Phase 2)。
-- リビジョン履歴で手動保存と識別できるよう既定メモ（例: @アイドル自動保存@）を付与する。
handleIdleAutoSaveTimerFired :: ClientEnv -> Int -> Int -> DocumentId -> Effect () () ClientState ClientAction
handleIdleAutoSaveTimerFired env authSeq idleSeq docId = do
    st <- get
    let isBusy :: Bool
        isBusy =
            isJust st.savingDocument
                || isJust st.mutatingDocumentId
                || isJust st.restoringRevisionDoc
                || isJust st.duplicatingDocId
                || isJust st.syncingDocId
                || st.isImportingDocument
                || st.isCreatingDocument
                || st.bulkTrash.isBulkTrashMutating
                || st.bulkOrganize.isMutating
                || hasBlockingModalOpen st
                || st.shortcutsModalOpen
                || st.exportModalOpen
                || st.quickPalette.commandPaletteOpen
    when (st.authSessionSeq == authSeq
            && st.draftCenter.idleAutoSaveSeq == idleSeq
            && st.displaySettings.device.idleAutoSaveInterval /= IdleAutoSaveOff
            && isJust (currentUserProfile st)
            && not st.isLoggingOut
            && not (isSwrPending st)
            && not isBusy) $
        case st.selectedDocument of
            Just doc
                | doc.id == docId
                    && not (isTrashed doc)
                    && isCurrentDocumentDirty st ->
                    case validateEditorDraft st.draft of
                        Right _ ->
                            let autoNote :: Maybe RevisionNote
                                autoNote = either (const Nothing) Just (mkRevisionNote env.messages.diffUi.idleAutoSaveRevisionNote)
                            in  triggerSaveCurrentDocumentWithRevisionMeta env autoNote Nothing
                        Left _ -> pure ()
            _ -> pure ()

-- | 'ToggleZenMode' アクションを処理する: 集中（Zen）モードの切替
handleToggleZenMode :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleZenMode env = do
    st <- get
    when (canToggleZenMode st) $ do
        modify toggleZenModeState
        stAfter <- get
        when (shouldRenderListPane stAfter) $
            ensureSidebarWorkspaceLoaded env

-- | 'ExitZenMode' アクションを処理する: 集中（Zen）モードの解除
handleExitZenMode :: ClientEnv -> Effect () () ClientState ClientAction
handleExitZenMode env = do
    modify (\ s -> s { zenModeActive = False })
    stAfter <- get
    when (shouldRenderListPane stAfter) $
        ensureSidebarWorkspaceLoaded env

-- | 'FoldAllEditor' アクションを処理する: Markdown 見出しセクションおよびフェンスドコードブロックをすべて折りたたむ
handleFoldAllEditor :: ClientEnv -> Effect () () ClientState ClientAction
handleFoldAllEditor env = do
    st <- get
    when (canFoldMarkdownEditor st) $
        io_ (env.sendEditorCmd CmdFoldAll)

-- | 'UnfoldAllEditor' アクションを処理する: エディタ内の折りたたみをすべて展開する
handleUnfoldAllEditor :: ClientEnv -> Effect () () ClientState ClientAction
handleUnfoldAllEditor env = do
    st <- get
    when (canFoldMarkdownEditor st) $
        io_ (env.sendEditorCmd CmdUnfoldAll)

-- | 'ToggleOutlinePanel' アクションを処理する: ライブアウトラインパネルの開閉を切り替える
handleToggleOutlinePanel :: Effect () () ClientState ClientAction
handleToggleOutlinePanel = do
    st <- get
    when (canToggleOutlinePanel st) $
        let nextOpen :: Bool
            nextOpen = not st.outline.outlinePanelOpen
        in  modify (\ s -> s
                { outline = s.outline
                    { outlinePanelOpen        = nextOpen
                    , hasCachedOutline        = nextOpen && s.outline.hasCachedOutline
                    , cachedOutlineSource     = if nextOpen then s.outline.cachedOutlineSource else ""
                    , cachedOutlineHeadings   = if nextOpen then s.outline.cachedOutlineHeadings else []
                    , cachedOutlineCharCounts = if nextOpen then s.outline.cachedOutlineCharCounts else []
                    }
                , headerMenuOpen          = False
                , listBottomMenuOpen      = False
                , toolbarMenuOpen         = False
                })

-- | 'CloseOutlinePanel' アクションを処理する: ライブアウトラインパネルを閉じる
handleCloseOutlinePanel :: Effect () () ClientState ClientAction
handleCloseOutlinePanel =
    modify (\ s -> s
        { outline = s.outline
            { outlinePanelOpen        = False
            , hasCachedOutline        = False
            , cachedOutlineSource     = ""
            , cachedOutlineHeadings   = []
            , cachedOutlineCharCounts = []
            }
        })

-- | 'JumpToOutlineHeading' アクションを処理する: ライブアウトラインの指定見出し（1 始まりソース行番号, プレビューアンカー ID）へジャンプする
handleJumpToOutlineHeading :: ClientEnv -> Int -> Text -> Effect () () ClientState ClientAction
handleJumpToOutlineHeading env sourceLine anchorId = do
    st <- get
    let canJump :: Bool
        canJump =
            if st.quickPalette.commandPaletteOpen
                then isJust st.selectedDocument && st.draft.format == FormatMarkdown
                else canToggleOutlinePanel st
    when canJump $ do
        let targetLine :: Int
            targetLine = max 1 sourceLine

            shouldFocusEditor :: Bool
            shouldFocusEditor =
                st.editorViewMode /= ModePreview
                    && not st.isNarrowViewport
                    && not st.hasCoarsePointer
                    && maybe False (not . isTrashed) st.selectedDocument

            previewBlocks :: [MarkdownBlock]
            previewBlocks =
                if st.previewCache.hasCachedPreview
                    then map (.block) st.previewCache.cachedPreviewBlocks
                    else map (.block) (parseMarkdownLocated (toText st.draft.body))

            shouldExpandPreview :: Bool
            shouldExpandPreview =
                st.editorViewMode /= ModeEdit
                    && st.previewCache.previewRenderLimit < maxBound
                    && not (Txt.null anchorId)
                    && not (null (drop st.previewCache.previewRenderLimit previewBlocks))
                    && not (hasHeadingAnchorInBlocks anchorId (take st.previewCache.previewRenderLimit previewBlocks))
        modify $ \ s ->
            let base :: ClientState
                base =
                    if s.quickPalette.commandPaletteOpen
                        then (resetQuickSwitcherSearchState s)
                            { quickPalette = (resetQuickSwitcherSearchState s).quickPalette
                                { commandPaletteOpen  = False
                                , commandPaletteQuery = ""
                                , paletteActiveIndex  = 0
                                }
                            , mobilePane          = PaneEditor
                            , revisionHistory     = resetRevisionHistory s.revisionHistory
                            , extRuntime = (resetQuickSwitcherSearchState s).extRuntime { extensionsPanelOpen = False }
                            }
                        else s
            in  base
                    { editorStats        = base.editorStats { cursorLine = targetLine, cursorCol = 1 }
                    , previewCache = base.previewCache { previewRenderLimit = if shouldExpandPreview then maxBound else base.previewCache.previewRenderLimit }
                    }
        io_ $ do
            env.sendEditorCmd (CmdScrollToLine targetLine shouldFocusEditor)
            when (st.editorViewMode /= ModeEdit && not (Txt.null anchorId)) $
                env.sendEditorCmd (CmdScrollPreviewToAnchor anchorId)

-- | 'ToggleMdHelperBar' アクションを処理する: Markdown 入力補助バーの展開・折りたたみ切替
handleToggleMdHelperBar :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleMdHelperBar env =
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { mdHelperCollapsed = not ds.mdHelperCollapsed })

-- | 'ToggleExtQuickBar' アクションを処理する: エディタ下段の拡張クイックバーの展開・折りたたみ切替
handleToggleExtQuickBar :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleExtQuickBar env = do
    st <- get
    let nextMode :: ExtQuickBarMode
        nextMode =
            if isExtQuickBarExpanded st
                then ExtQuickBarCollapsed
                else ExtQuickBarExpanded
    applyDeviceLocalDisplayUpdate env (\ ds -> ds { extQuickBarMode = nextMode })

-- | 'ToggleListFilters' アクションを処理する: 文書一覧サイドバーの詳細フィルタ・フォルダ階層ツリー領域の展開・折りたたみ切替
handleToggleListFilters :: Effect () () ClientState ClientAction
handleToggleListFilters =
    modify (\ s -> s { listFiltersExpandedOverride = Just (not (isListFiltersExpanded s)) })

-- | 'ApplyMarkdownSnippet' アクションを処理する: Markdown 入力補助バーからスニペット挿入を実行 (前置, 後置, 行頭前置か)
handleApplyMarkdownSnippet :: ClientEnv -> Text -> Text -> Bool -> Effect () () ClientState ClientAction
handleApplyMarkdownSnippet env prefix suffix isLinePrefix = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdInsertMarkdownSnippet prefix suffix isLinePrefix))

-- | 'ToggleInlineFormat' アクションを処理する: Markdown インライン装飾 (太字・斜体・取り消し線・コード・傍点) をトグル適用する
handleToggleInlineFormat :: ClientEnv -> InlineFormatKind -> Effect () () ClientState ClientAction
handleToggleInlineFormat env kind = do
    st <- get
    let allowed :: Bool
        allowed = case kind of
            InlineFmtBouten -> canRunEditableHelper st
            _               -> canRunMarkdownHelper st
    when allowed $ do
        modify (\ s -> s { toolbarMenuOpen = False })
        io_ (env.sendEditorCmd (CmdToggleInlineFormat kind))

-- | 'SetHeadingLevel' アクションを処理する: 選択行の見出しレベル (0..6) を設定・切替・解除する
handleSetHeadingLevel :: ClientEnv -> HeadingLevel -> Effect () () ClientState ClientAction
handleSetHeadingLevel env level = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdSetHeadingLevel level))

-- | 'ToggleListFormat' アクションを処理する: 選択行のリスト書式 (箇条書き・番号付き・チェックリスト) を切替・トグル解除する
handleToggleListFormat :: ClientEnv -> ListFormatKind -> Effect () () ClientState ClientAction
handleToggleListFormat env kind = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdToggleListFormat kind))

-- | 'ToggleBlockquote' アクションを処理する: 選択行の引用 (@> @) をトグル適用・解除する
handleToggleBlockquote :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleBlockquote env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdToggleBlockquote)

-- | 'ToggleTaskDone' アクションを処理する: 選択行のタスクリスト完了状態 (@[ ]@ ↔ @[x]@) をトグルする
handleToggleTaskDone :: ClientEnv -> Effect () () ClientState ClientAction
handleToggleTaskDone env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdToggleTaskDone)

-- | 'InsertMarkdownTable' アクションを処理する: カーソル位置へ GFM Markdown テーブル雛形を挿入する
handleInsertMarkdownTable :: ClientEnv -> Effect () () ClientState ClientAction
handleInsertMarkdownTable env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdInsertMarkdownTable)

-- | 'ApplyTableEdit' アクションを処理する: カーソル位置の Markdown テーブルに対して行・列操作を実行する
handleApplyTableEdit :: ClientEnv -> TableEditOp -> Effect () () ClientState ClientAction
handleApplyTableEdit env op = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd (CmdTableEdit op))

-- | 'RenumberOrderedList' アクションを処理する: カーソル位置の番号付きリストを連番へ振り直す
handleRenumberOrderedList :: ClientEnv -> Effect () () ClientState ClientAction
handleRenumberOrderedList env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdRenumberOrderedList)

-- | 'InsertLinkSnippet' アクションを処理する: 選択テキスト (URL 判定付き) へ Markdown リンクをスマート挿入する
handleInsertLinkSnippet :: ClientEnv -> Effect () () ClientState ClientAction
handleInsertLinkSnippet env = do
    st <- get
    when (canRunMarkdownHelper st) $
        io_ (env.sendEditorCmd CmdInsertLink)

-- | 'ToggleShortcutsModal' アクションを処理する: キーボードショートカット一覧ヘルプモーダルの開閉を切り替える
handleToggleShortcutsModal :: Effect () () ClientState ClientAction
handleToggleShortcutsModal = do
    st <- get
    let opening :: Bool
        opening = not st.shortcutsModalOpen
    when (isJust (currentUserProfile st) && (not opening || not (hasBlockingModalOpen st))) $
        modify $ \ s -> s
            { shortcutsModalOpen  = opening
            , quickPalette = s.quickPalette
                { commandPaletteOpen  = not opening && s.quickPalette.commandPaletteOpen
                , commandPaletteQuery = if opening then "" else s.quickPalette.commandPaletteQuery
                }
            , exportModalOpen     = not opening && s.exportModalOpen
            , headerMenuOpen      = False
            , listBottomMenuOpen  = False
            , toolbarMenuOpen     = False
            }

-- | 'CloseShortcutsModal' アクションを処理する: キーボードショートカット一覧ヘルプモーダルを閉じる
handleCloseShortcutsModal :: Effect () () ClientState ClientAction
handleCloseShortcutsModal =
    modify (\ s -> s { shortcutsModalOpen = False })

-- | 'ShortcutEditorAct' アクションを処理する: ショートカット一覧モーダル内のカスタマイズ編集・録音・リセット操作
handleShortcutEditorAct :: ClientEnv -> ShortcutEditorOp -> Effect () () ClientState ClientAction
handleShortcutEditorAct = handleShortcutEditorOp

-- | 'ApplyRubySnippet' アクションを処理する: Markdown 入力補助バーからルビスニペット挿入を実行 (親文字開始記号, 読み開始記号, 読み終了記号)
handleApplyRubySnippet :: ClientEnv -> Text -> Text -> Text -> Effect () () ClientState ClientAction
handleApplyRubySnippet env opener readOpen readClose = do
    st <- get
    when (canRunEditableHelper st) $ do
        modify (\ s -> s { toolbarMenuOpen = False })
        io_ (env.sendEditorCmd (CmdInsertRubySnippet opener readOpen readClose))

-- | 'EditorIndentMore' アクションを処理する: 選択行のインデントを 1 段深くする (Markdown / プレーンテキスト双方対応)
handleEditorIndentMore :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorIndentMore env = do
    st <- get
    when (canRunEditableHelper st) $
        io_ (env.sendEditorCmd CmdIndentMore)

-- | 'EditorIndentLess' アクションを処理する: 選択行のインデントを 1 段浅くする (Markdown / プレーンテキスト双方対応)
handleEditorIndentLess :: ClientEnv -> Effect () () ClientState ClientAction
handleEditorIndentLess env = do
    st <- get
    when (canRunEditableHelper st) $
        io_ (env.sendEditorCmd CmdIndentLess)

-- | 'DismissError' アクションを処理する: 表示中のエラーバナーを閉じる
handleDismissError :: Effect () () ClientState ClientAction
handleDismissError =
    modify dismissError

-- | 'DismissNotice' アクションを処理する: 表示中の通知トーストを手動で閉じる
handleDismissNotice :: Effect () () ClientState ClientAction
handleDismissNotice =
    modify dismissNotice

-- | 'NoticeAutoDismissExpired' アクションを処理する: 自動消去トーストのタイマーが満了した (通知世代番号)
handleNoticeAutoDismissExpired :: Int -> Effect () () ClientState ClientAction
handleNoticeAutoDismissExpired seqNo =
    modify (expireNoticeIfMatches seqNo)

-- | 'PauseNoticeAutoDismiss' アクションを処理する: 自動消去トーストのタイマーを一時停止する (ブラウザ実行時は JS 側で直接一時停止し、本アクションは純粋 MVU 整合・テスト用)
handlePauseNoticeAutoDismiss :: Effect () () ClientState ClientAction
handlePauseNoticeAutoDismiss =
    modify (setNoticePaused True)

-- | 'ResumeNoticeAutoDismiss' アクションを処理する: 自動消去トーストのタイマーを再開する (ブラウザ実行時は JS 側で直接再開し、本アクションは純粋 MVU 整合・テスト用)
handleResumeNoticeAutoDismiss :: Effect () () ClientState ClientAction
handleResumeNoticeAutoDismiss =
    modify (setNoticePaused False)

-- | 'OpenVersionInfoModal' アクションを処理する: ヘッダ「表示」設定パネル末尾から「バージョン情報」モーダルを開き、クライアント・SW・サーバ情報を取得する
handleOpenVersionInfoModal :: ClientEnv -> Effect () () ClientState ClientAction
handleOpenVersionInfoModal env = do
    st <- get
    when (isNothing st.publicShareView && (not (hasBlockingModalOpen st) || st.versionInfo.modalOpen) && not st.versionInfo.isRebuildingCache) $ do
        let nextFetchSeq :: Int
            nextFetchSeq = st.versionInfo.fetchSeq + 1

            initialServerState :: ServerVersionLoadState
            initialServerState = determineServerVersionState st

            shouldFetchServer :: Bool
            shouldFetchServer = initialServerState == ServerVersionLoading
        modify $ \ s -> s
            { shortcutsModalOpen = False
            , quickPalette = s.quickPalette { commandPaletteOpen = False }
            , exportModalOpen    = False
            , versionInfo        = s.versionInfo
                { modalOpen              = True
                , serverState            = initialServerState
                , isCheckingSw           = False
                , swCheckOutcome         = Nothing
                , confirmingCacheRebuild = False
                , isRebuildingCache      = False
                , cacheRebuildOutcome    = Nothing
                , fetchSeq               = nextFetchSeq
                }
            }
        io ((\ r1 r2 -> VersionInfoAct (VersionDiagnosticsLoaded nextFetchSeq r1 r2)) <$> env.diagnostics.readClientBuildInfo <*> env.diagnostics.readServiceWorkerStatus)
        when shouldFetchServer $
            withAuthedApi env (fmap (VersionInfoAct . ServerVersionLoadedResult st.authSessionSeq nextFetchSeq) . fetchSystemVersion)

-- | 'CloseVersionInfoModal' アクションを処理する: 「バージョン情報」モーダルを閉じる
handleCloseVersionInfoModal :: Effect () () ClientState ClientAction
handleCloseVersionInfoModal = do
    st <- get
    unless st.versionInfo.isRebuildingCache $
        modify (\ s -> s { versionInfo = closeVersionInfoState s.versionInfo })

-- | 'RefreshVersionInfo' アクションを処理する: 「バージョン情報」モーダル内でクライアント・SW・サーバ情報を再取得する
handleRefreshVersionInfo :: ClientEnv -> Effect () () ClientState ClientAction
handleRefreshVersionInfo env = do
    st <- get
    when (st.versionInfo.modalOpen && not st.versionInfo.isRebuildingCache) $ do
        let nextFetchSeq :: Int
            nextFetchSeq = st.versionInfo.fetchSeq + 1

            nextServerState :: ServerVersionLoadState
            nextServerState = determineServerVersionState st

            shouldFetchServer :: Bool
            shouldFetchServer = nextServerState == ServerVersionLoading
        modify $ \ s -> s
            { versionInfo = s.versionInfo
                { serverState            = nextServerState
                , isCheckingSw           = False
                , swCheckOutcome         = Nothing
                , confirmingCacheRebuild = False
                , isRebuildingCache      = False
                , cacheRebuildOutcome    = Nothing
                , fetchSeq               = nextFetchSeq
                }
            }
        io ((\ r1 r2 -> VersionInfoAct (VersionDiagnosticsLoaded nextFetchSeq r1 r2)) <$> env.diagnostics.readClientBuildInfo <*> env.diagnostics.readServiceWorkerStatus)
        when shouldFetchServer $
            withAuthedApi env (fmap (VersionInfoAct . ServerVersionLoadedResult st.authSessionSeq nextFetchSeq) . fetchSystemVersion)

-- | 'VersionDiagnosticsLoaded' アクションを処理する: クライアントメタデータおよび Service Worker 稼働状態の取得完了 (取得世代, ビルド情報, SW 状態)
handleVersionDiagnosticsLoaded ::
       Int
    -> Ffi.ClientBuildInfo
    -> Ffi.ServiceWorkerStatus
    -> Effect () () ClientState ClientAction
handleVersionDiagnosticsLoaded fSeq buildInfo swSt =
    modify $ \ s ->
        if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
            then
                let nextSwStatus :: Ffi.ServiceWorkerStatus
                    nextSwStatus =
                        if s.versionInfo.isCheckingSw || isJust s.versionInfo.swCheckOutcome
                            then s.versionInfo.swStatus
                            else swSt
                in  s
                        { versionInfo = s.versionInfo
                            { clientBuildInfo = buildInfo
                            , swStatus        = nextSwStatus
                            }
                        }
            else s

-- | 'ServerVersionLoadedResult' アクションを処理する: @GET /api/system/version@ の結果受信 (認証セッション世代, 取得世代, 結果)
handleServerVersionLoadedResult ::
       ClientEnv
    -> Int
    -> Int
    -> Either ApiClientError SystemVersionInfo
    -> Effect () () ClientState ClientAction
handleServerVersionLoadedResult env authSeq fSeq eRes =
    guardAuthResponse env authSeq eRes $
        modify $ \ s ->
            if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
                then s
                    { versionInfo = s.versionInfo
                        { serverState = case eRes of
                            Right info -> ServerVersionLoaded info
                            Left err   -> ServerVersionError (formatApiClientError env.messages err)
                        }
                    }
                else s

-- | 'TriggerSwUpdateCheck' アクションを処理する: 「バージョン情報」モーダル内から手動で @registration.update()@ を実行する
handleTriggerSwUpdateCheck :: ClientEnv -> Effect () () ClientState ClientAction
handleTriggerSwUpdateCheck env = do
    st <- get
    when (st.versionInfo.modalOpen && not st.versionInfo.isCheckingSw && not st.versionInfo.isRebuildingCache) $ do
        let curFetchSeq :: Int
            curFetchSeq = st.versionInfo.fetchSeq
        modify $ \ s -> s
            { versionInfo = s.versionInfo
                { isCheckingSw   = True
                , swCheckOutcome = Nothing
                }
            }
        io (VersionInfoAct . SwUpdateCheckCompleted curFetchSeq <$> env.diagnostics.checkServiceWorkerUpdate)

-- | 'SwUpdateCheckCompleted' アクションを処理する: 手動 Service Worker 更新確認の完了通知 (取得世代, 判定結果と最新 SW 状態)
handleSwUpdateCheckCompleted :: Int -> Ffi.SwUpdateCheckResult -> Effect () () ClientState ClientAction
handleSwUpdateCheckCompleted fSeq res =
    modify $ \ s ->
        if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
            then s
                { versionInfo = s.versionInfo
                    { isCheckingSw   = False
                    , swStatus       = res.status
                    , swCheckOutcome = Just res.outcome
                    }
                }
            else s

-- | 'RequestRebuildAppCache' アクションを処理する: 「バージョン情報」モーダル内でキャッシュ再構築の確認ステップを開く
handleRequestRebuildAppCache :: Effect () () ClientState ClientAction
handleRequestRebuildAppCache = do
    st <- get
    when (st.versionInfo.modalOpen && not st.versionInfo.isCheckingSw && not st.versionInfo.isRebuildingCache) $
        modify $ \ s -> s
            { versionInfo = s.versionInfo
                { confirmingCacheRebuild = True
                , cacheRebuildOutcome    = Nothing
                }
            }

-- | 'CancelRebuildAppCache' アクションを処理する: キャッシュ再構築の確認ステップをキャンセルする
handleCancelRebuildAppCache :: Effect () () ClientState ClientAction
handleCancelRebuildAppCache =
    modify $ \ s -> s
        { versionInfo = s.versionInfo { confirmingCacheRebuild = False }
        }

-- | 'ConfirmRebuildAppCache' アクションを処理する: キャッシュ再構築を確定し、SW 解除・キャッシュ消去・ページ再読み込みを実行する
handleConfirmRebuildAppCache :: ClientEnv -> Effect () () ClientState ClientAction
handleConfirmRebuildAppCache env = do
    st <- get
    when
        ( st.versionInfo.modalOpen
            && st.versionInfo.confirmingCacheRebuild
            && not st.versionInfo.isCheckingSw
            && not st.versionInfo.isRebuildingCache
        )
        $ if st.networkStatus == NetworkOffline
            then
                modify $ \ s -> s
                    { versionInfo = s.versionInfo
                        { confirmingCacheRebuild = False
                        , cacheRebuildOutcome    = Just Ffi.CacheRebuildOffline
                        }
                    }
            else do
                let curFetchSeq :: Int
                    curFetchSeq = st.versionInfo.fetchSeq
                modify $ \ s -> s
                    { versionInfo = s.versionInfo
                        { confirmingCacheRebuild = False
                        , isRebuildingCache      = True
                        , cacheRebuildOutcome    = Nothing
                        }
                    }
                io (VersionInfoAct . AppCacheRebuildCompleted curFetchSeq <$> env.diagnostics.rebuildAppCache)

-- | 'AppCacheRebuildCompleted' アクションを処理する: キャッシュ再構築処理の完了通知 (取得世代, 実行結果)
handleAppCacheRebuildCompleted :: Int -> Ffi.CacheRebuildResult -> Effect () () ClientState ClientAction
handleAppCacheRebuildCompleted fSeq res =
    modify $ \ s ->
        if s.versionInfo.modalOpen && s.versionInfo.fetchSeq == fSeq
            then s
                { versionInfo = s.versionInfo
                    { isRebuildingCache      = False
                    , confirmingCacheRebuild = False
                    , cacheRebuildOutcome    = Just res.outcome
                    }
                }
            else s

handleShortcutEditorOp :: ClientEnv -> ShortcutEditorOp -> Effect () () ClientState ClientAction
handleShortcutEditorOp env op = do
    st <- get
    let stopRecordingIfNeeded :: Effect () () ClientState ClientAction
        stopRecordingIfNeeded =
            when (isJust st.shortcutEditor.recordingTarget || st.shortcutEditor.reverseLookupActive) $
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))

        commitCustomMap :: CustomShortcutMap -> Effect () () ClientState ClientAction
        commitCustomMap nextCustom =
            unless (isSwrPending st) $ do
                modify $ \ s -> s
                    { customShortcuts        = nextCustom
                    , prefsSync = s.prefsSync { userPrefsMutationSeq   = s.prefsSync.userPrefsMutationSeq + 1 }
                    , shortcutsTransferError = Nothing
                    , shortcutEditor         = s.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , pendingConflict     = Nothing
                        , validationError     = Nothing
                        , confirmingResetAll  = False
                        }
                    }
                stopRecordingIfNeeded
                persistCurrentUserPrefs env
                syncEditorShortcuts env
    case op of
        OpToggleEditMode ->
            when (st.shortcutsModalOpen && not (isSwrPending st)) $ do
                let canEnter :: Bool
                    canEnter = canCustomizeShortcuts st

                    nextEdit :: Bool
                    nextEdit = not st.shortcutEditor.isEditMode && canEnter
                modify $ \ s -> s
                    { shortcutEditor         = s.shortcutEditor
                        { isEditMode          = nextEdit
                        , recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , pendingConflict     = Nothing
                        , validationError     = Nothing
                        , confirmingResetAll  = False
                        }
                    , shortcutsTransferError = Nothing
                    }
                stopRecordingIfNeeded
        OpStartRecording target -> do
            let canEdit :: Bool
                canEdit = st.shortcutsModalOpen && canCustomizeShortcuts st

                knownTarget :: Bool
                knownTarget = case target of
                    TargetBuiltin{}             -> True
                    TargetExtension extId cmdId -> Set.member (extId, cmdId) (knownExtensionCommandKeys st)
                    TargetMacroSlot sid         -> isJust (findMacroSlot sid st.macroStore)
            when (canEdit && knownTarget) $ do
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { isEditMode          = True
                        , recordingTarget     = Just target
                        , reverseLookupActive = False
                        , pendingConflict     = Nothing
                        , validationError     = Nothing
                        , confirmingResetAll  = False
                        }
                    }
                io_ (env.sendEditorCmd (CmdSetShortcutRecording True))
        OpCancelRecording ->
            when (isJust st.shortcutEditor.recordingTarget || st.shortcutEditor.reverseLookupActive) $ do
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , validationError     = Nothing
                        }
                    }
                io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
        OpConfirmConflict -> case st.shortcutEditor.pendingConflict of
            Nothing -> pure ()
            Just pending ->
                if pending.conflictIsReset
                    then commitCustomMap $ resetShortcutTarget
                        st.shortcutPlatform
                        st.customShortcuts
                        (knownExtensionCommandKeys st)
                        pending.conflictTarget
                    else commitCustomMap $ applyShortcutOverride
                        st.shortcutPlatform
                        st.customShortcuts
                        (knownExtensionCommandKeys st)
                        pending.conflictTarget
                        (OverrideChord pending.conflictChord)
        OpCancelConflict ->
            modify $ \ s -> s
                { shortcutEditor = s.shortcutEditor
                    { pendingConflict = Nothing
                    , validationError = Nothing
                    }
                }
        OpDisableTarget target ->
            when st.shortcutsModalOpen $
                commitCustomMap $ applyShortcutOverride
                    st.shortcutPlatform
                    st.customShortcuts
                    (knownExtensionCommandKeys st)
                    target
                    OverrideDisabled
        OpResetTarget target ->
            when st.shortcutsModalOpen $ do
                let knownCmds :: Set (ExtensionId, CommandId)
                    knownCmds = knownExtensionCommandKeys st

                    conflicts :: [ShortcutTarget]
                    conflicts = findResetConflicts st.shortcutPlatform st.customShortcuts knownCmds target
                if null conflicts
                    then commitCustomMap $ resetShortcutTarget
                        st.shortcutPlatform
                        st.customShortcuts
                        knownCmds
                        target
                    else do
                        let mConflictChord :: Maybe KeyChord
                            mConflictChord = case target of
                                TargetExtension{} -> Nothing
                                TargetMacroSlot{} -> Nothing
                                TargetBuiltin scId ->
                                    let defChords :: [KeyChord]
                                        defChords = defaultKeyChords st.shortcutPlatform scId

                                        colliding :: [KeyChord]
                                        colliding =
                                            [ ch
                                            | ch <- defChords
                                            , not (null (findConflictingTargets st.shortcutPlatform st.customShortcuts knownCmds target ch))
                                            ]
                                    in  case colliding <> defChords of
                                            (ch : _) -> Just ch
                                            []       -> Nothing
                        case mConflictChord of
                            Nothing ->
                                commitCustomMap $ resetShortcutTarget
                                    st.shortcutPlatform
                                    st.customShortcuts
                                    knownCmds
                                    target
                            Just chord -> do
                                stopRecordingIfNeeded
                                modify $ \ s -> s
                                    { shortcutEditor = s.shortcutEditor
                                        { recordingTarget     = Nothing
                                        , reverseLookupActive = False
                                        , pendingConflict     = Just PendingShortcutConflict
                                            { conflictTarget     = target
                                            , conflictChord      = chord
                                            , conflictingTargets = conflicts
                                            , conflictIsReset    = True
                                            }
                                        , validationError     = Nothing
                                        , confirmingResetAll  = False
                                        }
                                    }
        OpRequestResetAll ->
            when (st.shortcutsModalOpen && not (Map.null st.customShortcuts)) $ do
                stopRecordingIfNeeded
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , pendingConflict     = Nothing
                        , validationError     = Nothing
                        , confirmingResetAll  = True
                        }
                    }
        OpCancelResetAll ->
            modify $ \ s -> s
                { shortcutEditor = s.shortcutEditor
                    { confirmingResetAll = False
                    }
                }
        OpResetAll ->
            when st.shortcutsModalOpen (commitCustomMap Map.empty)
        OpExportShortcutsJson ->
            when (st.shortcutsModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut) $ do
                let seqNo :: Int
                    seqNo = st.authSessionSeq

                    customSnapshot :: CustomShortcutMap
                    customSnapshot = st.customShortcuts
                modify $ \ s -> s
                    { shortcutsTransferError = Nothing
                    , shortcutEditor         = s.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , confirmingResetAll  = False
                        }
                    }
                stopRecordingIfNeeded
                io $ do
                    now <- env.getCurrentUtcTime
                    ShortcutsJsonExported seqNo <$> env.fileTransfer.exportFile (buildShortcutsExportSpec now customSnapshot)
        OpImportShortcutsJson ->
            when (st.shortcutsModalOpen && isJust (currentUserProfile st) && not st.isLoggingOut) $ do
                let seqNo :: Int
                    seqNo = st.authSessionSeq
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { recordingTarget     = Nothing
                        , reverseLookupActive = False
                        , confirmingResetAll  = False
                        }
                    }
                stopRecordingIfNeeded
                io (ShortcutsJsonFilePicked seqNo <$> env.fileTransfer.pickPrefsJsonFile)
        OpUpdateSearchQuery rawQ ->
            when st.shortcutsModalOpen $
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { searchQuery = Txt.take 128 rawQ
                        }
                    }
        OpToggleModifiedOnly ->
            when st.shortcutsModalOpen $
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { modifiedOnly = not s.shortcutEditor.modifiedOnly
                        }
                    }
        OpToggleReverseLookup ->
            when st.shortcutsModalOpen $
                if st.shortcutEditor.reverseLookupActive
                    then do
                        modify $ \ s -> s
                            { shortcutEditor = s.shortcutEditor
                                { reverseLookupActive = False
                                , validationError     = Nothing
                                }
                            }
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording False))
                    else when (canCustomizeShortcuts st) $ do
                        modify $ \ s -> s
                            { shortcutEditor = s.shortcutEditor
                                { recordingTarget     = Nothing
                                , reverseLookupActive = True
                                , pendingConflict     = Nothing
                                , validationError     = Nothing
                                , confirmingResetAll  = False
                                }
                            }
                        io_ (env.sendEditorCmd (CmdSetShortcutRecording True))
        OpClearReverseLookup ->
            when st.shortcutsModalOpen $ do
                let wasWaiting :: Bool
                    wasWaiting = st.shortcutEditor.reverseLookupActive
                modify $ \ s -> s
                    { shortcutEditor = s.shortcutEditor
                        { reverseLookupActive = False
                        , reverseLookupChord  = Nothing
                        , validationError     = Nothing
                        }
                    }
                when wasWaiting (io_ (env.sendEditorCmd (CmdSetShortcutRecording False)))
        OpEnableTouchKeyboardCustomize ->
            when st.shortcutsModalOpen $
                modify $ \ s -> s
                    { hasExternalKeyboard = True
                    , shortcutEditor      = s.shortcutEditor
                        { isEditMode = True
                        }
                    }

determineServerVersionState :: ClientState -> ServerVersionLoadState
determineServerVersionState st
    | st.networkStatus == NetworkOffline = ServerVersionOffline
    | otherwise = case st.authState of
        AuthAuthenticated{} -> ServerVersionLoading
        AuthOfflineCached{} -> ServerVersionOffline
        _                   -> ServerVersionUnauthenticated

-- | バージョン情報・Service Worker 診断・キャッシュ再構築モーダルのサブアクションを処理する。
handleVersionInfoAction :: ClientEnv -> VersionInfoAction -> Effect () () ClientState ClientAction
handleVersionInfoAction env action = case action of
    OpenVersionInfoModal ->
        handleOpenVersionInfoModal env
    CloseVersionInfoModal ->
        handleCloseVersionInfoModal
    RefreshVersionInfo ->
        handleRefreshVersionInfo env
    VersionDiagnosticsLoaded a1 a2 a3 ->
        handleVersionDiagnosticsLoaded a1 a2 a3
    ServerVersionLoadedResult a1 a2 a3 ->
        handleServerVersionLoadedResult env a1 a2 a3
    TriggerSwUpdateCheck ->
        handleTriggerSwUpdateCheck env
    SwUpdateCheckCompleted a1 a2 ->
        handleSwUpdateCheckCompleted a1 a2
    RequestRebuildAppCache ->
        handleRequestRebuildAppCache
    CancelRebuildAppCache ->
        handleCancelRebuildAppCache
    ConfirmRebuildAppCache ->
        handleConfirmRebuildAppCache env
    AppCacheRebuildCompleted a1 a2 ->
        handleAppCacheRebuildCompleted a1 a2
