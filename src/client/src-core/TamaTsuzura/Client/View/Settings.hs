{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Settings
    ( viewSettingsModal
    ) where

import           Data.Int                           (Int64)
import qualified Data.List.NonEmpty                 as NE
import qualified Data.Map.Strict                    as Map
import           Data.Maybe                         (fromMaybe, isJust, isNothing)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           Miso
    ( Checked(..)
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element                  as H
import qualified Miso.Html.Event                    as HE
import qualified Miso.Html.Property                 as HP
import qualified Miso.Property                      as MP
import           Miso.String                        (fromMisoString, ms)
import           TamaTsuzura.Client.Action
    ( AccountSettingsAction(..)
    , ClientAction(..)
    , DisplayAction(..)
    , ExtensionAction(..)
    , PrefsSyncAction(..)
    , RevisionDiffAction(..)
    , VersionInfoAction(..)
    )
import           TamaTsuzura.Client.State
    ( AccountSettingsState(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , ExtensionCatalogEntry(..)
    , ExtensionRuntimeState(..)
    , PrefsSyncState(..)
    , PrefsSyncStatus(..)
    , PruneRevisionsMode(..)
    , PruneRevisionsSource(..)
    , ServerVersionLoadState(..)
    , SettingsTab(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , WsAccountState(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , asyncErrorMaybe
    , asyncReadyMaybe
    , compareClientAndServerVersion
    , computeQuotaPercent
    , currentAuthSession
    , currentUserProfile
    , hasAsyncLoadedOnce
    , isAccountSettingsBusy
    , isAsyncLoading
    , isPublicShareSession
    , selectedDocumentMaybe
    , withWorkspaceOr
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( availableSettingsTabs
    , effectiveQuickBarCommands
    , isSettingsModalBusy
    , isSwrPending
    , shouldGuardUnload
    )
import           TamaTsuzura.Client.EditorBridge    (sanitizeReadingSpeedCpm)
import           TamaTsuzura.Client.Ffi
    ( BootTimingDiagnostics(..)
    , CacheRebuildOutcome(..)
    , ClientBuildInfo(..)
    , RuntimeDiagnostics(..)
    , ServiceWorkerStatus(..)
    , SwUpdateOutcome(..)
    , formatDiagnosticsBytes
    , formatDiagnosticsMs
    )
import           TamaTsuzura.Client.I18n
    ( AccountStorageUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsUiMessages(..)
    , PrefsSyncUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , WritingStatsUiMessages(..)
    , formatBrowserStorageEstimate
    , formatDocStorageItemBreakdown
    , formatDocStorageSummary
    , formatExtensionCategory
    , formatLocalCacheSummary
    , formatStorageBytes
    , formatStorageBytesBreakdown
    , formatStorageDocsRatio
    , formatStorageRevisionLimit
    , formatTrashRetentionCustomLabel
    , localizeText
    )
import           TamaTsuzura.Client.OfflineSync
    ( DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , LocalCacheUsage(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , PreviewWritingDirection(..)
    , SyncedDisplaySettings(..)
    , ThemeMode(..)
    , UiLocale(..)
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , SegmentedOption(..)
    , canSyncPrefsNow
    , disabledAttr
    , emptySlot
    , formatIsoTimestampLocal
    , formatLocalTimestamp
    , isPrefsSyncBusy
    , modalShell
    , segmentedControl
    , segmentedOption
    , toTextFromMiso
    , viewPasswordField
    , viewPrefsSyncBadge
    , viewSyncDisplaySegmented
    )
import           TamaTsuzura.Client.View.Modals.Tools
                                                    (viewShortcutsTabContent)
import           TamaTsuzura.Common.Api             (DocumentStatusFilter(..), SystemVersionInfo(..))
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , StorageUsageResponse(..)
    , UserProfile(..)
    )
import           TamaTsuzura.Common.Document        (DocumentFormat(..), isTrashed, revisionNumberValue)
import           TamaTsuzura.Common.Preferences     (maxExtensionParamValueLength)
import           TamaTsuzura.Common.Quantity
    ( nonNegativeInt64Value
    , nonNegativeIntValue
    , positiveInt64Value
    , positiveIntValue
    , trashRetentionDaysValue
    )
import           TamaTsuzura.Common.Text            (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    , ExtensionParamType(..)
    , isMarkdownOnlyScope
    , paramDefaultValueText
    , parseBoolParam
    , profilePromptsOnRun
    , profileSupportsSaveHook
    )

-- | 統合タブ付き設定モーダルを描画する (M78 RF-UI-01)。
-- 認証済み時は「表示・執筆」「拡張機能」「ショートカット」「アカウント・同期」「アプリ情報」の 5 タブ、
-- 未認証時は「表示・執筆」「アプリ情報」の 2 タブ、公開共有ルートでは「表示・執筆」専用ビューを提供する。
viewSettingsModal ::
       UiMessages
    -> ClientState
    -> SettingsTab
    -> View () () ClientState ClientAction
viewSettingsModal msgs state requestedTab =
    modalShell
        "tt-settings-modal-backdrop"
        modalHeading
        (if isBusy then Nothing else Just (DisplayAct CloseSettingsModal))
        modalCardExtraClass
        [ H.div_ [ HP.class_ "tt-settings-header" ]
            [ H.h2_ [ HP.class_ "tt-modal-title tt-settings-title" ]
                [ text (ms modalHeading) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-settings-close-btn"
                  , textProp "data-modal-close" "true"
                  , HE.onClick (DisplayAct CloseSettingsModal)
                  ] <> disabledAttr isBusy
                )
                [ text (ms msgs.actionDismissError) ]
            ]
        , if hasTabs
            then H.div_
                [ HP.class_ "tt-settings-tabs"
                , HP.role_ "tablist"
                , HP.aria_ "label" (ms toolsUi.settingsTablistAria)
                ]
                (map renderTabButton tabs)
            else emptySlot
        , H.div_
            ( [ HP.id_ (ms ("tt-settings-panel-" <> tabKey activeTab))
              , HP.class_ (ms ("tt-settings-body tt-settings-body-" <> tabKey activeTab))
              ]
                <> [ HP.role_ "tabpanel" | hasTabs ]
                <> [ HP.aria_ "labelledby" (ms ("tt-settings-tab-" <> tabKey activeTab)) | hasTabs ]
            )
            [ renderTabBody activeTab ]
        ]
  where
    toolsUi :: EditorToolsUiMessages
    toolsUi = msgs.editorToolsUi

    tabs :: [SettingsTab]
    tabs = availableSettingsTabs state

    hasTabs :: Bool
    hasTabs = length tabs > 1

    activeTab :: SettingsTab
    activeTab
        | requestedTab `elem` tabs = requestedTab
        | otherwise                = case tabs of
            (firstTab : _) -> firstTab
            []             -> SettingsTabDisplay

    isBusy :: Bool
    isBusy = isSettingsModalBusy state

    modalHeading :: Text
    modalHeading
        | isPublicShareSession state = msgs.actionDisplaySettings
        | otherwise                  = toolsUi.settingsModalTitle

    modalCardExtraClass :: Text
    modalCardExtraClass =
        "tt-settings-modal tt-settings-modal-" <> tabKey activeTab

    tabKey :: SettingsTab -> Text
    tabKey SettingsTabDisplay    = "display"
    tabKey SettingsTabExtensions = "extensions"
    tabKey SettingsTabShortcuts  = "shortcuts"
    tabKey SettingsTabAccount    = "account"
    tabKey SettingsTabAbout      = "about"

    tabLabel :: SettingsTab -> Text
    tabLabel SettingsTabDisplay    = toolsUi.settingsTabDisplay
    tabLabel SettingsTabExtensions = toolsUi.settingsTabExtensions
    tabLabel SettingsTabShortcuts  = toolsUi.settingsTabShortcuts
    tabLabel SettingsTabAccount    = toolsUi.settingsTabAccount
    tabLabel SettingsTabAbout      = toolsUi.settingsTabAbout

    renderTabButton :: SettingsTab -> View () () ClientState ClientAction
    renderTabButton tab =
        let isActive :: Bool
            isActive = tab == activeTab

            tabDisabled :: Bool
            tabDisabled =
                isBusy
                    || (tab == SettingsTabAccount
                            && (withWorkspaceOr False (.ui.isLoggingOut) state || isSwrPending state || isNothing (currentUserProfile state)))

            btnClass :: Text
            btnClass =
                if isActive
                    then "tt-settings-tab-btn tt-settings-tab-btn-active"
                    else "tt-settings-tab-btn"
        in  H.button_
                ( [ HP.id_ (ms ("tt-settings-tab-" <> tabKey tab))
                  , HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.role_ "tab"
                  , HP.aria_ "selected" (if isActive then "true" else "false")
                  , HP.aria_ "controls" (ms ("tt-settings-panel-" <> tabKey tab))
                  , textProp "tabindex" (if isActive then "0" else "-1")
                  , textProp "data-settings-tab" (ms (tabKey tab))
                  , HE.onClick (DisplayAct (SwitchSettingsTab tab))
                  ] <> disabledAttr tabDisabled
                )
                [ text (ms (tabLabel tab)) ]

    renderTabBody :: SettingsTab -> View () () ClientState ClientAction
    renderTabBody SettingsTabDisplay =
        viewDisplayTabContent msgs state
    renderTabBody SettingsTabExtensions = case workspaceMaybe state of
        Just ws -> viewExtensionsTabContent msgs state ws
        Nothing -> emptySlot
    renderTabBody SettingsTabShortcuts =
        viewShortcutsTabContent msgs state
    renderTabBody SettingsTabAccount = case (currentUserProfile state, workspaceMaybe state) of
        (Just userProf, Just ws) -> viewAccountTabContent msgs state ws userProf ws.account.accountSettings
        _                        -> emptySlot
    renderTabBody SettingsTabAbout =
        viewAboutTabContent msgs state

-- | 「表示・執筆」タブ本体を描画する。
-- 外観・レイアウト / 執筆・エディタ / プレビュー・執筆統計の 3 セクションへ整理し、
-- マルチ端末同期のトグルは「アカウント・同期」タブへ一本化して重複を排除する (RF-UI-01)。
viewDisplayTabContent :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewDisplayTabContent msgs state
    | isPublicShareSession state =
        H.div_ [ HP.class_ "tt-settings-display-tab tt-settings-display-public" ]
            [ H.section_ [ HP.class_ "tt-settings-section" ]
                [ settingGroup msgs.displayThemeLabel "tt-display-setting-group"
                    (segmentedControl "tt-segmented tt-display-segmented tt-display-theme-segmented"
                        [ themeOpt ThemeSystem       msgs.displayThemeSystem
                        , themeOpt ThemeLight        msgs.displayThemeLight
                        , themeOpt ThemeDark         msgs.displayThemeDark
                        , themeOpt ThemeSepia        toolsUi.displayThemeSepia
                        , themeOpt ThemeHighContrast toolsUi.displayThemeHighContrast
                        ]
                    )
                , settingGroup msgs.displayFontSizeLabel "tt-display-setting-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ sizeOpt FontSmall  msgs.displayFontSmall
                        , sizeOpt FontMedium msgs.displayFontMedium
                        , sizeOpt FontLarge  msgs.displayFontLarge
                        , sizeOpt FontXLarge toolsUi.displayFontXLarge
                        ]
                    )
                , settingGroup toolsUi.displayLocaleLabel "tt-display-setting-group tt-display-locale-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ localeOpt LocaleAuto toolsUi.displayLocaleAuto
                        , localeOpt LocaleJa   toolsUi.displayLocaleJa
                        , localeOpt LocaleEn   toolsUi.displayLocaleEn
                        ]
                    )
                , settingGroup toolsUi.displayFontFamilyLabel "tt-display-setting-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ fontFamilyOpt FontFamilyMono  toolsUi.displayFontMono
                        , fontFamilyOpt FontFamilySans  toolsUi.displayFontSans
                        , fontFamilyOpt FontFamilySerif toolsUi.displayFontSerif
                        ]
                    )
                , settingGroup toolsUi.displayLineHeightLabel "tt-display-setting-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ lineHeightOpt LineHeightTight   toolsUi.displayLineHeightTight
                        , lineHeightOpt LineHeightNormal  toolsUi.displayLineHeightNormal
                        , lineHeightOpt LineHeightRelaxed toolsUi.displayLineHeightRelaxed
                        ]
                    )
                , settingGroup toolsUi.displayContentWidthLabel "tt-display-setting-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ contentWidthOpt ContentWidthFull     toolsUi.displayWidthFull
                        , contentWidthOpt ContentWidthReadable toolsUi.displayWidthReadable
                        ]
                    )
                , settingGroupWithHint toolsUi.displayVerticalIndentLabel toolsUi.displayVerticalIndentHint "tt-display-setting-group tt-display-vertical-indent-group"
                    (segmentedControl "tt-segmented tt-display-segmented"
                        [ verticalIndentOpt False toolsUi.displayVerticalIndentOff
                        , verticalIndentOpt True  toolsUi.displayVerticalIndentOn
                        ]
                    )
                ]
            ]
    | otherwise =
        H.div_ [ HP.class_ "tt-settings-display-tab" ]
            ( [ H.section_ [ HP.class_ "tt-settings-section" ]
                    [ H.h3_ [ HP.class_ "tt-settings-section-title" ] [ text (ms toolsUi.settingsSecAppearance) ]
                    , H.div_ [ HP.class_ "tt-settings-group-list" ]
                        [ settingGroup msgs.displayThemeLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented tt-display-theme-segmented"
                                [ themeOpt ThemeSystem       msgs.displayThemeSystem
                                , themeOpt ThemeLight        msgs.displayThemeLight
                                , themeOpt ThemeDark         msgs.displayThemeDark
                                , themeOpt ThemeSepia        toolsUi.displayThemeSepia
                                , themeOpt ThemeHighContrast toolsUi.displayThemeHighContrast
                                ]
                            )
                        , settingGroup toolsUi.displayLocaleLabel "tt-display-setting-group tt-display-locale-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ localeOpt LocaleAuto toolsUi.displayLocaleAuto
                                , localeOpt LocaleJa   toolsUi.displayLocaleJa
                                , localeOpt LocaleEn   toolsUi.displayLocaleEn
                                ]
                            )
                        , settingGroup msgs.displayLayoutDensityLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ densityOpt DensityAuto     msgs.displayDensityAuto
                                , densityOpt DensityStandard msgs.displayDensityStandard
                                , densityOpt DensityCompact  msgs.displayDensityCompact
                                ]
                            )
                        , settingGroup msgs.displayMobileToolbarLabel "tt-display-setting-group tt-mobile-only"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ toolbarPosOpt ToolbarTop         msgs.displayToolbarTop         msgs.displayToolbarTopFull
                                , toolbarPosOpt ToolbarBottomRight msgs.displayToolbarBottomRight msgs.displayToolbarBottomRightFull
                                , toolbarPosOpt ToolbarBottomLeft  msgs.displayToolbarBottomLeft  msgs.displayToolbarBottomLeftFull
                                ]
                            )
                        ]
                    ]
              , H.section_ [ HP.class_ "tt-settings-section" ]
                    [ H.h3_ [ HP.class_ "tt-settings-section-title" ] [ text (ms toolsUi.settingsSecWriting) ]
                    , H.div_ [ HP.class_ "tt-settings-group-list" ]
                        [ settingGroup msgs.displayFontSizeLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ sizeOpt FontSmall  msgs.displayFontSmall
                                , sizeOpt FontMedium msgs.displayFontMedium
                                , sizeOpt FontLarge  msgs.displayFontLarge
                                , sizeOpt FontXLarge toolsUi.displayFontXLarge
                                ]
                            )
                        , settingGroup toolsUi.displayFontFamilyLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ fontFamilyOpt FontFamilyMono  toolsUi.displayFontMono
                                , fontFamilyOpt FontFamilySans  toolsUi.displayFontSans
                                , fontFamilyOpt FontFamilySerif toolsUi.displayFontSerif
                                ]
                            )
                        , settingGroup toolsUi.displayLineHeightLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ lineHeightOpt LineHeightTight   toolsUi.displayLineHeightTight
                                , lineHeightOpt LineHeightNormal  toolsUi.displayLineHeightNormal
                                , lineHeightOpt LineHeightRelaxed toolsUi.displayLineHeightRelaxed
                                ]
                            )
                        , settingGroup toolsUi.displayContentWidthLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ contentWidthOpt ContentWidthFull     toolsUi.displayWidthFull
                                , contentWidthOpt ContentWidthReadable toolsUi.displayWidthReadable
                                ]
                            )
                        , settingGroup toolsUi.displayLineNumbersLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ lineNumbersOpt True  toolsUi.displayLineNumbersOn
                                , lineNumbersOpt False toolsUi.displayLineNumbersOff
                                ]
                            )
                        , settingGroup toolsUi.displayLineWrapLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ lineWrapOpt True  toolsUi.displayToggleOn
                                , lineWrapOpt False toolsUi.displayToggleOff
                                ]
                            )
                        , settingGroupWithAria toolsUi.displayTypewriterLabel toolsUi.displayTypewriterAria "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ typewriterOpt False toolsUi.displayToggleOff
                                , typewriterOpt True  toolsUi.displayToggleOn
                                ]
                            )
                        , settingGroup toolsUi.displayInvisiblesLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ invisiblesOpt False toolsUi.displayInvisiblesOff
                                , invisiblesOpt True  toolsUi.displayInvisiblesOn
                                ]
                            )
                        , settingGroupWithHint msgs.diffUi.displayIdleAutoSaveLabel msgs.diffUi.displayIdleAutoSaveHint "tt-display-setting-group tt-display-idle-autosave-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ idleAutoSaveOpt IdleAutoSaveOff  msgs.diffUi.displayIdleAutoSaveOff
                                , idleAutoSaveOpt IdleAutoSave30s  msgs.diffUi.displayIdleAutoSave30s
                                , idleAutoSaveOpt IdleAutoSave60s  msgs.diffUi.displayIdleAutoSave60s
                                , idleAutoSaveOpt IdleAutoSave120s msgs.diffUi.displayIdleAutoSave120s
                                ]
                            )
                        ]
                    ]
              , H.section_ [ HP.class_ "tt-settings-section" ]
                    [ H.h3_ [ HP.class_ "tt-settings-section-title" ] [ text (ms toolsUi.settingsSecPreview) ]
                    , H.div_ [ HP.class_ "tt-settings-group-list" ]
                        [ settingGroup toolsUi.displayPreviewWritingLabel "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ previewWritingOpt WritingHorizontal toolsUi.displayWritingHorizontal
                                , previewWritingOpt WritingVertical   toolsUi.displayWritingVertical
                                ]
                            )
                        , settingGroupWithHint toolsUi.displayVerticalIndentLabel toolsUi.displayVerticalIndentHint "tt-display-setting-group tt-display-vertical-indent-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ verticalIndentOpt False toolsUi.displayVerticalIndentOff
                                , verticalIndentOpt True  toolsUi.displayVerticalIndentOn
                                ]
                            )
                        , settingGroupWithHint toolsUi.displayScrollSyncLabel toolsUi.actionScrollSyncAria "tt-display-setting-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ scrollSyncOpt True  toolsUi.displayToggleOn
                                , scrollSyncOpt False toolsUi.displayToggleOff
                                ]
                            )
                        , settingGroupWithHint toolsUi.displayMarkdownGfmBreaksLabel toolsUi.displayMarkdownGfmBreaksHint "tt-display-setting-group tt-display-gfm-breaks-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ gfmBreaksOpt False toolsUi.displayMarkdownGfmBreaksOff
                                , gfmBreaksOpt True  toolsUi.displayMarkdownGfmBreaksOn
                                ]
                            )
                        , settingGroupWithHint toolsUi.displayRememberViewModeLabel toolsUi.displayRememberViewModeHint "tt-display-setting-group tt-display-remember-view-mode-group"
                            (segmentedControl "tt-segmented tt-display-segmented"
                                [ rememberViewModeOpt True  toolsUi.displayRememberViewModeOn
                                , rememberViewModeOpt False toolsUi.displayRememberViewModeOff
                                ]
                            )
                        , settingGroup statsUi.statsSpeedLabel "tt-display-setting-group tt-display-reading-speed-group"
                            (segmentedControl "tt-segmented tt-display-segmented tt-stats-speed-presets"
                                (map speedPresetOpt [400, 500, 600, 800])
                            )
                        ]
                    ]
              ]
                <> [ H.div_ [ HP.class_ "tt-settings-sync-shortcut", HP.role_ "note" ]
                        [ H.div_ [ HP.class_ "tt-settings-sync-shortcut-meta" ]
                            [ viewPrefsSyncBadge msgs state False
                            , H.span_ [ HP.class_ "tt-settings-sync-shortcut-hint" ]
                                [ text (ms toolsUi.settingsSyncShortcutHint) ]
                            ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-settings-sync-shortcut-btn"
                              , HE.onClick (DisplayAct (SwitchSettingsTab SettingsTabAccount))
                              ] <> disabledAttr (isSettingsModalBusy state || withWorkspaceOr False (.ui.isLoggingOut) state || isSwrPending state || isNothing (currentUserProfile state))
                            )
                            [ text (ms toolsUi.settingsSyncShortcutAction) ]
                        ]
                   | isJust (currentUserProfile state)
                   ]
            )
  where
    ds :: DisplaySettings
    ds = state.device.displaySettings

    toolsUi :: EditorToolsUiMessages
    toolsUi = msgs.editorToolsUi

    statsUi :: WritingStatsUiMessages
    statsUi = msgs.writingStatsUi

    speedCpm :: Int
    speedCpm = sanitizeReadingSpeedCpm ds.device.readingSpeedCpm

    settingGroup :: Text -> Text -> View () () ClientState ClientAction -> View () () ClientState ClientAction
    settingGroup labelTxt cls control =
        H.div_ [ HP.class_ (ms cls), HP.role_ "group", HP.aria_ "label" (ms labelTxt) ]
            [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms labelTxt) ]
            , control
            ]

    settingGroupWithAria :: Text -> Text -> Text -> View () () ClientState ClientAction -> View () () ClientState ClientAction
    settingGroupWithAria labelTxt ariaTxt cls control =
        H.div_ [ HP.class_ (ms cls), HP.role_ "group", HP.aria_ "label" (ms ariaTxt) ]
            [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms ariaTxt) ] [ text (ms labelTxt) ]
            , control
            ]

    settingGroupWithHint :: Text -> Text -> Text -> View () () ClientState ClientAction -> View () () ClientState ClientAction
    settingGroupWithHint labelTxt hintTxt cls control =
        H.div_ [ HP.class_ (ms cls), HP.role_ "group", HP.aria_ "label" (ms labelTxt) ]
            [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms hintTxt) ] [ text (ms labelTxt) ]
            , control
            ]

    titledOpt :: Text -> Bool -> ClientAction -> Text -> SegmentedOption
    titledOpt hintTxt active act labelTxt =
        (segmentedOption labelTxt active act)
            { segExtraAttrs = [ HP.title_ (ms hintTxt) ]
            }

    themeOpt :: ThemeMode -> Text -> SegmentedOption
    themeOpt mode lbl = segmentedOption lbl (ds.synced.theme == mode) (DisplayAct (SetThemeMode mode))

    sizeOpt :: EditorFontSize -> Text -> SegmentedOption
    sizeOpt sz lbl = segmentedOption lbl (ds.synced.fontSize == sz) (DisplayAct (SetEditorFontSize sz))

    localeOpt :: UiLocale -> Text -> SegmentedOption
    localeOpt loc lbl = segmentedOption lbl (ds.synced.locale == loc) (DisplayAct (SetUiLocale loc))

    densityOpt :: LayoutDensity -> Text -> SegmentedOption
    densityOpt density lbl = segmentedOption lbl (ds.device.layoutDensity == density) (DisplayAct (SetLayoutDensity density))

    toolbarPosOpt :: MobileToolbarPosition -> Text -> Text -> SegmentedOption
    toolbarPosOpt pos shortTxt fullTxt =
        (segmentedOption shortTxt (ds.device.mobileToolbarPosition == pos) (DisplayAct (SetMobileToolbarPosition pos)))
            { segExtraAttrs =
                [ HP.aria_ "label" (ms fullTxt)
                , HP.title_ (ms fullTxt)
                ]
            }

    invisiblesOpt :: Bool -> Text -> SegmentedOption
    invisiblesOpt enabled lbl = segmentedOption lbl (ds.synced.showInvisibles == enabled) (DisplayAct (SetShowInvisibles enabled))

    fontFamilyOpt :: EditorFontFamily -> Text -> SegmentedOption
    fontFamilyOpt fam lbl = segmentedOption lbl (ds.synced.fontFamily == fam) (DisplayAct (SetEditorFontFamily fam))

    lineHeightOpt :: EditorLineHeight -> Text -> SegmentedOption
    lineHeightOpt lh lbl = segmentedOption lbl (ds.synced.lineHeight == lh) (DisplayAct (SetEditorLineHeight lh))

    contentWidthOpt :: EditorContentWidth -> Text -> SegmentedOption
    contentWidthOpt widthMode lbl = segmentedOption lbl (ds.synced.contentWidth == widthMode) (DisplayAct (SetEditorContentWidth widthMode))

    lineNumbersOpt :: Bool -> Text -> SegmentedOption
    lineNumbersOpt enabled lbl = segmentedOption lbl (ds.synced.showLineNumbers == enabled) (DisplayAct (SetShowLineNumbers enabled))

    lineWrapOpt :: Bool -> Text -> SegmentedOption
    lineWrapOpt enabled lbl = segmentedOption lbl (ds.synced.lineWrapping == enabled) (DisplayAct (SetLineWrapping enabled))

    typewriterOpt :: Bool -> Text -> SegmentedOption
    typewriterOpt enabled lbl = segmentedOption lbl (ds.synced.typewriterScroll == enabled) (DisplayAct (SetTypewriterScroll enabled))

    scrollSyncOpt :: Bool -> Text -> SegmentedOption
    scrollSyncOpt enabled lbl = segmentedOption lbl (ds.synced.scrollSyncEnabled == enabled) (DisplayAct (SetScrollSyncEnabled enabled))

    previewWritingOpt :: PreviewWritingDirection -> Text -> SegmentedOption
    previewWritingOpt dir lbl = segmentedOption lbl (ds.synced.previewWritingDirection == dir) (DisplayAct (SetPreviewWritingDirection dir))

    rememberViewModeOpt :: Bool -> Text -> SegmentedOption
    rememberViewModeOpt enabled =
        titledOpt toolsUi.displayRememberViewModeHint (ds.device.rememberDocViewMode == enabled) (DisplayAct (SetRememberDocViewMode enabled))

    gfmBreaksOpt :: Bool -> Text -> SegmentedOption
    gfmBreaksOpt enabled =
        titledOpt toolsUi.displayMarkdownGfmBreaksHint (ds.device.markdownGfmBreaks == enabled) (DisplayAct (SetMarkdownGfmBreaks enabled))

    verticalIndentOpt :: Bool -> Text -> SegmentedOption
    verticalIndentOpt enabled =
        titledOpt toolsUi.displayVerticalIndentHint (ds.device.verticalParagraphIndent == enabled) (DisplayAct (SetVerticalParagraphIndent enabled))

    idleAutoSaveOpt :: IdleAutoSaveInterval -> Text -> SegmentedOption
    idleAutoSaveOpt interval =
        titledOpt msgs.diffUi.displayIdleAutoSaveHint (ds.device.idleAutoSaveInterval == interval) (DisplayAct (SetIdleAutoSaveInterval interval))

    speedPresetOpt :: Int -> SegmentedOption
    speedPresetOpt spd =
        (segmentedOption (Txt.pack (show spd) <> statsUi.statsSpeedUnit) (speedCpm == spd) (DisplayAct (SetReadingSpeedCpm spd)))
            { segExtraClass = "tt-stats-speed-btn"
            , segExtraAttrs = [ textProp "data-reading-speed" (ms (Txt.pack (show spd))) ]
            }

-- | 「拡張機能」タブ本体を描画する (旧フルペイン tt-ext-panel を統合設定モーダルへ集約)。
viewExtensionsTabContent ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> View () () ClientState ClientAction
viewExtensionsTabContent msgs state ws =
    H.div_ [ HP.class_ "tt-ext-panel tt-settings-ext-tab", HP.aria_ "label" (ms msgs.extensionsPanelHeading) ]
        [ H.div_ [ HP.class_ "tt-settings-tab-summary-row" ]
            [ H.h3_ [ HP.class_ "tt-settings-section-title" ] [ text (ms msgs.extensionsPanelHeading) ]
            , H.span_ [ HP.class_ "tt-count" ]
                [ text (ms (Txt.pack (show enabledCount) <> " / " <> Txt.pack (show (length catalog)) <> msgs.documentsCountUnit)) ]
            ]
        , if isNothing ws.editor.activeEditor
            then H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsNoDocHint) ] ]
            else if readOnly
                then H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsTrashedHint) ] ]
                else emptySlot
        , H.div_ [ HP.class_ "tt-ext-panel-body" ]
            [ viewQuickBarConfigSection
            , H.ul_ [ HP.class_ "tt-ext-list" ]
                (map viewExtensionCard catalog)
            ]
        ]
  where
    eUi :: EditorToolsUiMessages
    eUi = msgs.editorToolsUi

    catalog :: [ExtensionCatalogEntry]
    catalog = state.device.extensionCatalog

    readOnly :: Bool
    readOnly = maybe True isTrashed (selectedDocumentMaybe state)

    enabledCount :: Int
    enabledCount = length (filter (\ e -> Set.member e.metadata.extensionId ws.tools.extRuntime.enabledExtensions) catalog)

    isBusy :: Bool
    isBusy = isJust ws.editor.activeSave || isJust ws.editor.mutatingDocumentId || isJust ws.editor.restoringRevisionDoc

    effectiveQb :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    effectiveQb = effectiveQuickBarCommands state

    pinnedSet :: Set.Set (ExtensionId, CommandId)
    pinnedSet = Set.fromList [ (e.metadata.extensionId, c.commandId) | (e, c) <- effectiveQb ]

    isCustomQuickBar :: Bool
    isCustomQuickBar = isJust ws.tools.extRuntime.pinnedQuickCommands

    viewQuickBarConfigSection :: View () () ClientState ClientAction
    viewQuickBarConfigSection =
        H.section_ [ HP.class_ "tt-ext-qb-section", HP.aria_ "label" (ms eUi.extQuickBarConfigTitle) ]
            [ H.div_ [ HP.class_ "tt-ext-qb-head" ]
                [ H.div_ [ HP.class_ "tt-ext-qb-title-group" ]
                    [ H.h4_ [ HP.class_ "tt-ext-qb-title" ] [ text (ms eUi.extQuickBarConfigTitle) ]
                    , H.span_ [ HP.class_ "tt-doc-format tt-ext-qb-mode-badge" ]
                        [ text (ms (if isCustomQuickBar then eUi.extQuickBarCustomBadge else eUi.extQuickBarDefaultBadge)) ]
                    ]
                , if isCustomQuickBar
                    then H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-reset-btn"
                        , HE.onClick (ExtensionAct ResetQuickBarCommands)
                        ]
                        [ text (ms eUi.extQuickBarResetLabel) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]
            , H.p_ [ HP.class_ "tt-ext-qb-hint" ] [ text (ms eUi.extQuickBarConfigHint) ]
            , case effectiveQb of
                [] ->
                    H.p_ [ HP.class_ "tt-ext-qb-empty" ] [ text (ms eUi.extQuickBarEmptyHint) ]
                items ->
                    let totalItems :: Int
                        totalItems = length items
                    in  H.ol_ [ HP.class_ "tt-ext-qb-list" ]
                            (zipWith (viewQuickBarItem totalItems) [0 :: Int ..] items)
            ]

    viewQuickBarItem :: Int -> Int -> (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    viewQuickBarItem totalItems idx (entry, cmd) =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId
            cmdLbl :: Text
            cmdLbl = localizeText msgs cmd.label
            extLbl :: Text
            extLbl = localizeText msgs entry.metadata.name
        in  H.li_ [ HP.class_ "tt-ext-qb-item" ]
                [ H.span_ [ HP.class_ "tt-ext-qb-item-label" ]
                    [ H.span_ [ HP.class_ "tt-ext-qb-item-cmd" ] [ text (ms cmdLbl) ]
                    , H.span_ [ HP.class_ "tt-ext-qb-item-ext" ] [ text (ms (" / " <> extLbl)) ]
                    ]
                , H.div_ [ HP.class_ "tt-ext-qb-item-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-move-up"
                          , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarMoveUpAria))
                          , HP.title_ (ms eUi.extQuickBarMoveUpAria)
                          , HE.onClick (ExtensionAct (MovePinQuickBarCommand extId cmd.commandId (-1)))
                          ] <> disabledAttr (idx <= 0)
                        )
                        [ text "↑" ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-move-down"
                          , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarMoveDownAria))
                          , HP.title_ (ms eUi.extQuickBarMoveDownAria)
                          , HE.onClick (ExtensionAct (MovePinQuickBarCommand extId cmd.commandId 1))
                          ] <> disabledAttr (idx >= totalItems - 1)
                        )
                        [ text "↓" ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-qb-unpin"
                        , HP.aria_ "label" (ms (cmdLbl <> ": " <> eUi.extQuickBarUnpinAria))
                        , HP.title_ (ms eUi.extQuickBarUnpinAria)
                        , HE.onClick (ExtensionAct (TogglePinQuickBarCommand extId cmd.commandId))
                        ]
                        [ text "×" ]
                    ]
                ]

    viewExtensionCard :: ExtensionCatalogEntry -> View () () ClientState ClientAction
    viewExtensionCard entry =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId

            isEnabled :: Bool
            isEnabled = Set.member extId ws.tools.extRuntime.enabledExtensions

            toggleLabel :: Text
            toggleLabel = if isEnabled then msgs.extensionsEnabledLabel else msgs.extensionsDisabledLabel

            cardClass :: Text
            cardClass = if isEnabled then "tt-ext-card tt-ext-card-enabled" else "tt-ext-card"
        in  H.li_ [ HP.class_ (ms cardClass) ]
                [ H.div_ [ HP.class_ "tt-ext-card-head" ]
                    [ H.div_ [ HP.class_ "tt-ext-card-info" ]
                        [ H.div_ [ HP.class_ "tt-ext-card-title-row" ]
                            [ H.span_ [ HP.class_ "tt-ext-card-name" ]
                                [ text (ms (localizeText msgs entry.metadata.name)) ]
                            , H.span_ [ HP.class_ "tt-doc-format" ]
                                [ text (ms (formatExtensionCategory msgs entry.metadata.category)) ]
                            , H.span_ [ HP.class_ "tt-ext-version" ]
                                [ text (ms ("v" <> toText entry.metadata.version)) ]
                            ]
                        , H.p_ [ HP.class_ "tt-ext-card-desc" ]
                            [ text (ms (localizeText msgs entry.metadata.description)) ]
                        ]
                    , H.label_ [ HP.class_ "tt-checkbox-label tt-ext-toggle" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ isEnabled
                            , HE.onChecked (\ (Checked _) -> ExtensionAct (ToggleExtensionEnabled extId))
                            ]
                        , H.span_ [] [ text (ms toggleLabel) ]
                        ]
                    ]
                , if isEnabled
                    then H.div_ [ HP.class_ "tt-ext-commands" ]
                        (map (viewCommandRow extId) entry.commands)
                    else emptySlot
                ]

    viewCommandRow :: ExtensionId -> ExtensionCommandInfo -> View () () ClientState ClientAction
    viewCommandRow extId cmd =
        let isMdOnly :: Bool
            isMdOnly = isMarkdownOnlyScope cmd.formatScope

            formatIncompatible :: Bool
            formatIncompatible = isMdOnly && (activeDraftOrEmpty state).format /= FormatMarkdown

            isDisabled :: Bool
            isDisabled = readOnly || isBusy || formatIncompatible

            cmdParamMap :: Map.Map Text Text
            cmdParamMap = Map.findWithDefault Map.empty (extId, cmd.commandId) ws.tools.extRuntime.extensionParams

            renderParamControl :: ExtensionParamSpec -> View () () ClientState ClientAction
            renderParamControl spec =
                let currentVal :: Text
                    currentVal = Map.findWithDefault (paramDefaultValueText spec.paramType) spec.paramKey cmdParamMap

                    paramLabel :: Text
                    paramLabel = localizeText msgs spec.label
                in  case spec.paramType of
                        ParamBool defVal ->
                            let isChecked :: Bool
                                isChecked = parseBoolParam defVal currentVal
                            in  H.label_ [ HP.class_ "tt-ext-param-field tt-ext-param-bool" ]
                                    [ H.input_
                                        [ HP.type_ "checkbox"
                                        , HP.checked_ isChecked
                                        , HE.onChecked (\ (Checked c) -> ExtensionAct (UpdateExtensionParam extId cmd.commandId spec.paramKey (if c then "true" else "false")))
                                        ]
                                    , H.span_ [] [ text (ms paramLabel) ]
                                    ]
                        ParamInt mMin mMax _ ->
                            H.label_ [ HP.class_ "tt-ext-param-field" ]
                                [ H.span_ [] [ text (ms paramLabel) ]
                                , H.input_
                                    ( [ HP.type_ "number"
                                      , HP.class_ "tt-input tt-input-compact tt-ext-param-num"
                                      , HP.value_ (ms currentVal)
                                      , HE.onChange (ExtensionAct . UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                      ]
                                        <> maybe [] (\ n -> [HP.min_ (ms (Txt.pack (show n)))]) mMin
                                        <> maybe [] (\ n -> [HP.max_ (ms (Txt.pack (show n)))]) mMax
                                    )
                                ]
                        ParamText _ maxLen mPh ->
                            let effectiveMaxLen :: Int
                                effectiveMaxLen = min maxExtensionParamValueLength maxLen
                            in  H.label_ [ HP.class_ "tt-ext-param-field" ]
                                    [ H.span_ [] [ text (ms paramLabel) ]
                                    , H.input_
                                        ( [ HP.type_ "text"
                                          , HP.class_ "tt-input tt-input-compact"
                                          , textProp "maxlength" (ms (Txt.pack (show effectiveMaxLen)))
                                          , HP.value_ (ms currentVal)
                                          , HE.onInput (ExtensionAct . UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                          ]
                                            <> maybe [] (\ ph -> [HP.placeholder_ (ms (localizeText msgs ph))]) mPh
                                        )
                                    ]
                        ParamSelect opts _ ->
                            H.label_ [ HP.class_ "tt-ext-param-field" ]
                                [ H.span_ [] [ text (ms paramLabel) ]
                                , H.select_
                                    [ HP.class_ "tt-select tt-select-compact"
                                    , HP.value_ (ms currentVal)
                                    , HE.onChange (ExtensionAct . UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                    ]
                                    [ H.option_
                                        [ HP.value_ (ms opt.value)
                                        , HP.selected_ (opt.value == currentVal)
                                        ]
                                        [ text (ms (localizeText msgs opt.label)) ]
                                    | opt <- NE.toList opts
                                    ]
                                ]

            cmdLabel :: Text
            cmdLabel = localizeText msgs cmd.label

            cmdDesc :: Text
            cmdDesc = localizeText msgs cmd.description

            isPinnedInBar :: Bool
            isPinnedInBar = Set.member (extId, cmd.commandId) pinnedSet

            isSaveHookActive :: Bool
            isSaveHookActive = (extId, cmd.commandId) `elem` ws.tools.extRuntime.saveHookCommands

            pinBtnClass :: Text
            pinBtnClass =
                if isPinnedInBar
                    then "tt-btn tt-btn-secondary tt-btn-xs tt-ext-cmd-pin-btn tt-ext-cmd-pin-active"
                    else "tt-btn tt-btn-ghost tt-btn-xs tt-ext-cmd-pin-btn"
        in  H.div_ [ HP.class_ "tt-ext-cmd-row" ]
                [ H.div_ [ HP.class_ "tt-ext-cmd-meta" ]
                    ( [ H.div_ [ HP.class_ "tt-ext-cmd-title-row" ]
                            ( H.span_ [ HP.class_ "tt-ext-cmd-label" ] [ text (ms cmdLabel) ]
                            : [ H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms msgs.extensionsMarkdownOnly) ]
                              | isMdOnly
                              ]
                                <> [ H.span_ [ HP.class_ "tt-tag-chip tt-ext-save-hook-badge" ] [ text (ms eUi.extSaveHookActiveBadge) ]
                                   | isSaveHookActive
                                   ]
                            )
                      , H.span_ [ HP.class_ "tt-ext-cmd-desc" ] [ text (ms cmdDesc) ]
                      ]
                        <> [ H.label_ [ HP.class_ "tt-ext-save-hook-toggle" ]
                                [ H.input_
                                    [ HP.type_ "checkbox"
                                    , HP.class_ "tt-ext-save-hook-checkbox"
                                    , HP.checked_ isSaveHookActive
                                    , HE.onChecked (\ (Checked _) -> ExtensionAct (ToggleSaveHookCommand extId cmd.commandId))
                                    ]
                                , H.span_ [] [ text (ms eUi.extSaveHookToggleLabel) ]
                                ]
                           | profileSupportsSaveHook cmd.executionProfile
                           ]
                        <> [ H.div_ [ HP.class_ "tt-ext-params" ] (map renderParamControl cmd.paramSpecs)
                           | not (null cmd.paramSpecs)
                           ]
                    )
                , H.div_ [ HP.class_ "tt-ext-cmd-actions" ]
                    ( [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ (ms pinBtnClass)
                            , HP.aria_ "pressed" (if isPinnedInBar then "true" else "false")
                            , HE.onClick (ExtensionAct (TogglePinQuickBarCommand extId cmd.commandId))
                            ]
                            [ text (ms (if isPinnedInBar then eUi.extQuickBarPinnedLabel else eUi.extQuickBarPinLabel)) ]
                      ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-ext-prompt-run-btn"
                                  , HE.onClick (ExtensionAct (OpenExtensionParamPrompt extId cmd.commandId))
                                  ] <> disabledAttr isDisabled
                                )
                                [ text (ms eUi.extParamPromptOpenLabel) ]
                           | not (null cmd.paramSpecs) && not (profilePromptsOnRun cmd.executionProfile)
                           ]
                        <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                  , HE.onClick (ExtensionAct (RunExtensionCommand extId cmd.commandId))
                                  ] <> disabledAttr isDisabled
                                )
                                [ text (ms cmdLabel) ]
                           ]
                    )
                ]

-- | 「アカウント・同期」タブ本体を描画する（プロフィール・パスワード・ストレージ・ゴミ箱自動削除・マルチ端末同期の正本・セッション・削除）。
viewAccountTabContent ::
       UiMessages
    -> ClientState
    -> WorkspaceState
    -> UserProfile
    -> AccountSettingsState
    -> View () () ClientState ClientAction
viewAccountTabContent msgs state ws userProf acc =
    let busy :: Bool
        busy = isAccountSettingsBusy acc

        isOfflineCtx :: Bool
        isOfflineCtx = state.device.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        onlineDisabled :: Bool
        onlineDisabled = busy || isOfflineCtx

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi

        sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        accountIdentityLine :: Text
        accountIdentityLine =
            "@"
                <> toText userProf.username
                <> " · "
                <> sUi.accountCreatedAtLabel
                <> formatLocalTimestamp state.device.tzOffsetMinutes userProf.createdAt
    in  H.div_ [ HP.class_ "tt-account-modal tt-settings-account-tab" ]
            [ H.p_ [ HP.class_ "tt-modal-body tt-account-identity" ] [ text (ms accountIdentityLine) ]
            , if isOfflineCtx
                then H.div_ [ HP.class_ "tt-banner tt-banner-info tt-account-offline-banner", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms sUi.accountOfflineBanner) ] ]
                else emptySlot
            , case acc.panelError of
                Nothing  -> emptySlot
                Just err -> H.div_ [ HP.class_ "tt-banner tt-banner-error tt-auth-error", HP.role_ "alert" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms err) ] ]
            , H.section_ [ HP.class_ "tt-account-section" ]
                [ H.h3_ [] [ text (ms msgs.accountProfileSectionTitle) ]
                , H.form_
                    [ HP.class_ "tt-account-form"
                    , HE.onSubmit (AccountSettingsAct SubmitAccountProfile)
                    ]
                    [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.authDisplayNameLabel) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.name_ "display_name"
                              , HP.class_ "tt-input"
                              , HP.value_ (ms acc.accountDisplayNameInput)
                              , HP.placeholder_ (ms msgs.authDisplayNamePlaceholder)
                              , HE.onInput (AccountSettingsAct . InputAccountDisplayName . fromMisoString)
                              ] <> disabledAttr onlineDisabled
                            )
                        ]
                    , H.button_
                        ( [ HP.type_ "submit"
                          , HP.class_ "tt-btn tt-btn-primary"
                          ] <> disabledAttr onlineDisabled
                        )
                        [ text (ms (if acc.isSavingProfile then msgs.accountSavingProfile else msgs.accountSaveProfile)) ]
                    ]
                ]
            , H.section_ [ HP.class_ "tt-account-section" ]
                [ H.h3_ [] [ text (ms msgs.accountPasswordSectionTitle) ]
                , H.form_
                    [ HP.class_ "tt-account-form"
                    , HE.onSubmit (AccountSettingsAct SubmitChangePassword)
                    ]
                    [ viewPasswordField msgs PasswordFieldConfig
                        { fieldId      = "tt-account-current-password"
                        , fieldName    = "current_password"
                        , labelText    = msgs.accountCurrentPasswordLabel
                        , fieldValue   = acc.currentPasswordInput
                        , placeholder  = Nothing
                        , autoComplete = "current-password"
                        , isVisible    = acc.showCurrentPassword
                        , isDisabled   = onlineDisabled
                        , onInputAct   = AccountSettingsAct . InputCurrentPassword
                        , onToggleAct  = AccountSettingsAct ToggleCurrentPasswordVisibility
                        }
                    , viewPasswordField msgs PasswordFieldConfig
                        { fieldId      = "tt-account-new-password"
                        , fieldName    = "new_password"
                        , labelText    = msgs.accountNewPasswordLabel
                        , fieldValue   = acc.newPasswordInput
                        , placeholder  = Nothing
                        , autoComplete = "new-password"
                        , isVisible    = acc.showNewPassword
                        , isDisabled   = onlineDisabled
                        , onInputAct   = AccountSettingsAct . InputNewPassword
                        , onToggleAct  = AccountSettingsAct ToggleNewPasswordVisibility
                        }
                    , H.span_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.authPasswordHint) ]
                    , viewPasswordField msgs PasswordFieldConfig
                        { fieldId      = "tt-account-new-password-confirm"
                        , fieldName    = "new_password_confirm"
                        , labelText    = msgs.accountNewPasswordConfirmLabel
                        , fieldValue   = acc.newPasswordConfirmInput
                        , placeholder  = Nothing
                        , autoComplete = "new-password"
                        , isVisible    = acc.showNewPasswordConfirm
                        , isDisabled   = onlineDisabled
                        , onInputAct   = AccountSettingsAct . InputNewPasswordConfirm
                        , onToggleAct  = AccountSettingsAct ToggleNewPasswordConfirmVisibility
                        }
                    , H.button_
                        ( [ HP.type_ "submit"
                          , HP.class_ "tt-btn tt-btn-primary"
                          ] <> disabledAttr onlineDisabled
                        )
                        [ text (ms (if acc.isChangingPassword then msgs.accountChangingPassword else msgs.accountChangePassword)) ]
                    ]
                ]
            , H.section_ [ HP.class_ "tt-account-section tt-account-storage-section" ]
                ( viewAccountStorageSection msgs state acc busy isOfflineCtx )
            , H.section_ [ HP.class_ "tt-account-section tt-account-trash-section" ]
                ( viewAccountTrashRetentionSection msgs ws acc busy isOfflineCtx )
            , H.section_ [ HP.class_ "tt-account-section tt-account-sync-section" ]
                ( [ H.h3_ [] [ text (ms pUi.syncSectionTitle) ]
                  , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncSectionDesc) ]
                  , H.div_ [ HP.class_ "tt-prefs-sync-status-row" ]
                        [ viewPrefsSyncBadge msgs state True
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-prefs-sync-now-btn"
                              , HE.onClick (PrefsSyncAct TriggerSyncPreferencesNow)
                              ] <> disabledAttr (busy || not (canSyncPrefsNow state))
                            )
                            [ text (ms (if isPrefsSyncBusy state then pUi.syncActionSyncing else pUi.syncActionNow)) ]
                        ]
                  ]
                    <> case ws.account.prefsSync.prefsSyncStatus of
                        PrefsSyncError errDetail ->
                            [ H.div_
                                [ HP.class_ "tt-prefs-sync-error"
                                , HP.role_ "alert"
                                ]
                                [ text (ms errDetail) ]
                            ]
                        _ -> []
                    <> [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncOfflineHint) ]
                       | isOfflineCtx
                       ]
                    <> [ H.div_
                            [ HP.class_ "tt-prefs-sync-display-row"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms pUi.syncDisplayAccountLabel)
                            ]
                            [ H.span_ [ HP.class_ "tt-prefs-sync-display-label" ] [ text (ms pUi.syncDisplayAccountLabel) ]
                            , viewSyncDisplaySegmented pUi state.device.displaySettings.device.syncDisplaySettings (busy || ws.ui.isLoggingOut)
                            ]
                       , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncDisplayHint) ]
                       ]
                    <> [ H.p_ [ HP.class_ "tt-auth-hint tt-prefs-sync-local-note" ] [ text (ms pUi.syncDisplayLocalOnlyNote) ]
                       | not state.device.displaySettings.device.syncDisplaySettings
                       ]
                )
            , H.section_ [ HP.class_ "tt-account-section tt-account-sessions-section" ]
                ( viewAccountSessionsSection msgs state acc busy isOfflineCtx )
            , H.section_ [ HP.class_ "tt-account-section tt-account-danger-section" ]
                ( viewAccountDeleteSection msgs acc busy isOfflineCtx )
            ]

viewAccountSessionsSection ::
       UiMessages
    -> ClientState
    -> AccountSettingsState
    -> Bool
    -> Bool
    -> [View () () ClientState ClientAction]
viewAccountSessionsSection msgs state acc busy isOffline =
    let sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        onlineDisabled :: Bool
        onlineDisabled = busy || isOffline

        sessionsList :: [ActiveSessionInfo]
        sessionsList = fromMaybe [] (asyncReadyMaybe acc.activeSessions)

        sessionsLoadedFlag :: Bool
        sessionsLoadedFlag = hasAsyncLoadedOnce acc.activeSessions

        sessionsLoadingFlag :: Bool
        sessionsLoadingFlag = isAsyncLoading acc.activeSessions

        hasOtherSessions :: Bool
        hasOtherSessions = not (all (.isCurrent) sessionsList)

        canRevokeOthers :: Bool
        canRevokeOthers = not onlineDisabled && (not sessionsLoadedFlag || hasOtherSessions)

        renderIpLine :: ActiveSessionInfo -> [View () () ClientState ClientAction]
        renderIpLine info = case (info.createdIp, info.lastSeenIp) of
            (Nothing, Nothing) -> []
            (Just cip, Nothing) ->
                [ H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionIpCreatedLabel <> cip)) ] ]
            (Nothing, Just lip) ->
                [ H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionIpLastSeenLabel <> lip)) ] ]
            (Just cip, Just lip)
                | cip == lip ->
                    [ H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionIpLastSeenLabel <> lip)) ] ]
                | otherwise ->
                    [ H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionIpCreatedLabel <> cip)) ]
                    , H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionIpLastSeenLabel <> lip)) ]
                    ]

        renderSessionItem :: ActiveSessionInfo -> View () () ClientState ClientAction
        renderSessionItem info =
            let isRevokingThis :: Bool
                isRevokingThis = acc.revokingSessionId == Just info.sessionId

                deviceLabel :: Text
                deviceLabel = fromMaybe sUi.sessionUnknownDevice info.userAgentSummary

                itemCls :: Text
                itemCls =
                    if info.isCurrent
                        then "tt-session-item tt-session-item-current"
                        else "tt-session-item"

                tzOff :: Int
                tzOff = state.device.tzOffsetMinutes
            in  H.li_ [ HP.class_ (ms itemCls) ]
                    [ H.div_ [ HP.class_ "tt-session-item-main" ]
                        [ H.div_ [ HP.class_ "tt-session-item-head" ]
                            ( [ H.span_ [ HP.class_ "tt-session-device" ] [ text (ms deviceLabel) ] ]
                                <> [ H.span_ [ HP.class_ "tt-session-current-badge" ] [ text (ms sUi.sessionCurrentBadge) ]
                                   | info.isCurrent
                                   ]
                            )
                        , H.div_ [ HP.class_ "tt-session-meta" ]
                            ( [ H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionCreatedLabel <> formatLocalTimestamp tzOff info.createdAt)) ]
                              , H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionLastAccessLabel <> formatLocalTimestamp tzOff info.lastAccessedAt)) ]
                              , H.span_ [ HP.class_ "tt-session-meta-item" ] [ text (ms (sUi.sessionExpiresLabel <> formatLocalTimestamp tzOff info.expiresAt)) ]
                              ] <> renderIpLine info
                            )
                        ]
                    , if info.isCurrent
                        then H.span_ [ HP.class_ "tt-slot-empty" ] []
                        else H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-session-revoke-btn"
                              , HE.onClick (AccountSettingsAct (RevokeActiveSession info.sessionId))
                              ] <> disabledAttr onlineDisabled
                            )
                            [ text (ms (if isRevokingThis then sUi.sessionRevokingOne else sUi.sessionRevokeOneAction)) ]
                    ]

        sessionsBody :: [View () () ClientState ClientAction]
        sessionsBody
            | isOffline && not sessionsLoadedFlag =
                [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.sessionsOfflineHint) ] ]
            | sessionsLoadingFlag && null sessionsList =
                [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.sessionsLoading) ] ]
            | sessionsLoadedFlag && null sessionsList =
                [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.sessionsEmpty) ] ]
            | null sessionsList =
                []
            | otherwise =
                [ H.ul_ [ HP.class_ "tt-sessions-list" ] (map renderSessionItem sessionsList) ]

        revokeOthersControl :: View () () ClientState ClientAction
        revokeOthersControl =
            if acc.confirmRevokeOthers
                then H.div_ [ HP.class_ "tt-modal-actions tt-sessions-confirm-row" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-session-revoke-others-confirm-btn"
                          , HE.onClick (AccountSettingsAct ConfirmRevokeOtherSessions)
                          ] <> disabledAttr onlineDisabled
                        )
                        [ text (ms (if acc.isRevokingOtherSessions then sUi.sessionRevokingOthers else sUi.sessionRevokeOthersConfirm)) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                          , HE.onClick (AccountSettingsAct CancelRevokeOtherSessions)
                          ] <> disabledAttr busy
                        )
                        [ text (ms msgs.actionCancel) ]
                    ]
                else H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-session-revoke-others-btn"
                      , HE.onClick (AccountSettingsAct RequestRevokeOtherSessions)
                      ] <> disabledAttr (not canRevokeOthers)
                    )
                    [ text (ms (if acc.isRevokingOtherSessions then sUi.sessionRevokingOthers else sUi.sessionRevokeOthersAction)) ]

        revokeAllControl :: View () () ClientState ClientAction
        revokeAllControl =
            if acc.confirmRevokeAll
                then H.div_ [ HP.class_ "tt-modal-actions tt-sessions-confirm-row" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-danger"
                          , HE.onClick (AccountSettingsAct ConfirmRevokeAllSessions)
                          ] <> disabledAttr onlineDisabled
                        )
                        [ text (ms (if acc.isRevokingSessions then msgs.accountRevokingSessions else msgs.accountConfirmRevokeAll)) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary"
                          , HE.onClick (AccountSettingsAct CancelRevokeAllSessions)
                          ] <> disabledAttr busy
                        )
                        [ text (ms msgs.actionCancel) ]
                    ]
                else H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-danger"
                      , HE.onClick (AccountSettingsAct RequestRevokeAllSessions)
                      ] <> disabledAttr onlineDisabled
                    )
                    [ text (ms msgs.accountRevokeAllSessions) ]
    in  [ H.div_ [ HP.class_ "tt-storage-section-head" ]
            [ H.h3_ [] [ text (ms msgs.accountSessionsSectionTitle) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-sessions-refresh-btn"
                  , HE.onClick (AccountSettingsAct RefreshActiveSessions)
                  ] <> disabledAttr (onlineDisabled || sessionsLoadingFlag)
                )
                [ text (ms sUi.sessionsRefreshAction) ]
            ]
        , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.accountSessionsHint) ]
        ]
            <> case asyncErrorMaybe acc.activeSessions of
                Nothing  -> []
                Just err ->
                    [ H.div_ [ HP.class_ "tt-prefs-sync-error", HP.role_ "alert" ] [ text (ms err) ] ]
            <> sessionsBody
            <> [ H.div_ [ HP.class_ "tt-sessions-bulk-actions" ]
                    [ revokeOthersControl
                    , revokeAllControl
                    ]
               ]

viewAccountDeleteSection ::
       UiMessages
    -> AccountSettingsState
    -> Bool
    -> Bool
    -> [View () () ClientState ClientAction]
viewAccountDeleteSection msgs acc busy isOffline =
    let sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        onlineDisabled :: Bool
        onlineDisabled = busy || isOffline
    in  [ H.h3_ [ HP.class_ "tt-account-danger-title" ] [ text (ms sUi.deleteAccountSectionTitle) ]
        , H.p_ [ HP.class_ "tt-auth-hint tt-account-danger-warning" ] [ text (ms sUi.deleteAccountWarning) ]
        ]
            <> case acc.deleteAccountError of
                Nothing  -> []
                Just err ->
                    [ H.div_ [ HP.class_ "tt-prefs-sync-error tt-account-delete-error", HP.role_ "alert" ]
                        [ text (ms err) ]
                    ]
            <> [ H.div_ [ HP.class_ "tt-account-form" ]
                    [ viewPasswordField msgs PasswordFieldConfig
                        { fieldId      = "tt-account-delete-password"
                        , fieldName    = "delete_account_password"
                        , labelText    = sUi.deleteAccountPasswordLabel
                        , fieldValue   = acc.deleteAccountPasswordInput
                        , placeholder  = Nothing
                        , autoComplete = "current-password"
                        , isVisible    = acc.showDeleteAccountPassword
                        , isDisabled   = onlineDisabled
                        , onInputAct   = AccountSettingsAct . InputDeleteAccountPassword
                        , onToggleAct  = AccountSettingsAct ToggleDeleteAccountPasswordVisibility
                        }
                    , if acc.confirmDeleteAccount
                        then H.div_ [ HP.class_ "tt-account-delete-confirm", HP.role_ "alert" ]
                            [ H.p_ [ HP.class_ "tt-account-delete-confirm-prompt" ] [ text (ms sUi.deleteAccountConfirmPrompt) ]
                            , H.div_ [ HP.class_ "tt-modal-actions" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-danger tt-account-delete-confirm-btn"
                                      , HE.onClick (AccountSettingsAct ConfirmDeleteAccount)
                                      ] <> disabledAttr onlineDisabled
                                    )
                                    [ text (ms (if acc.isDeletingAccount then sUi.deleteAccountDeleting else sUi.deleteAccountConfirmAction)) ]
                                , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary"
                                      , HE.onClick (AccountSettingsAct CancelDeleteAccount)
                                      ] <> disabledAttr busy
                                    )
                                    [ text (ms msgs.actionCancel) ]
                                ]
                            ]
                        else H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-danger tt-account-delete-request-btn"
                              , HE.onClick (AccountSettingsAct RequestDeleteAccount)
                              ] <> disabledAttr onlineDisabled
                            )
                            [ text (ms (if acc.isDeletingAccount then sUi.deleteAccountDeleting else sUi.deleteAccountRequestAction)) ]
                    ]
               ]

viewAccountStorageSection ::
       UiMessages
    -> ClientState
    -> AccountSettingsState
    -> Bool
    -> Bool
    -> [View () () ClientState ClientAction]
viewAccountStorageSection msgs state acc busy isOffline =
    let sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        progressClassFor :: Int -> Text
        progressClassFor pct
            | pct >= 95 = "tt-storage-progress tt-storage-progress-danger"
            | pct >= 80 = "tt-storage-progress tt-storage-progress-warn"
            | otherwise = "tt-storage-progress"

        usageBlock :: [View () () ClientState ClientAction]
        usageBlock = case asyncReadyMaybe acc.storageUsage of
            Nothing
                | isAsyncLoading acc.storageUsage ->
                    [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.storageLoading) ] ]
                | isOffline ->
                    [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.storageOfflineHint) ] ]
                | otherwise -> []
            Just usage ->
                let activeDocs :: Int
                    activeDocs = nonNegativeIntValue usage.activeDocuments

                    trashedDocs :: Int
                    trashedDocs = nonNegativeIntValue usage.trashedDocuments

                    maxDocs :: Int
                    maxDocs = positiveIntValue usage.maxDocumentsPerUser

                    totalDocs :: Int
                    totalDocs = activeDocs + trashedDocs

                    docsPct :: Int
                    docsPct = computeQuotaPercent (toInteger totalDocs) (toInteger maxDocs)

                    totalB :: Int64
                    totalB = nonNegativeInt64Value usage.totalBytes

                    maxTotalB :: Int64
                    maxTotalB = positiveInt64Value usage.maxTotalStorageBytesPerUser

                    bytesPct :: Int
                    bytesPct = computeQuotaPercent (toInteger totalB) (toInteger maxTotalB)

                    peakPct :: Int
                    peakPct = max docsPct bytesPct

                    docsRatioText :: Text
                    docsRatioText = formatStorageDocsRatio msgs activeDocs trashedDocs maxDocs

                    bytesRatioText :: Text
                    bytesRatioText =
                        formatStorageBytes totalB
                            <> " / "
                            <> formatStorageBytes maxTotalB
                            <> " ("
                            <> Txt.pack (show bytesPct)
                            <> "%)"

                    quotaAlertBlock :: [View () () ClientState ClientAction]
                    quotaAlertBlock
                        | peakPct >= 95 =
                            [ H.div_ [ HP.class_ "tt-storage-quota-alert tt-storage-quota-danger", HP.role_ "alert" ]
                                [ text (ms sUi.storageQuotaDanger95) ]
                            ]
                        | peakPct >= 80 =
                            [ H.div_ [ HP.class_ "tt-storage-quota-alert tt-storage-quota-warning", HP.role_ "status" ]
                                [ text (ms sUi.storageQuotaWarning80) ]
                            ]
                        | otherwise = []
                in  quotaAlertBlock
                        <> [ H.div_ [ HP.class_ "tt-storage-metric" ]
                                [ H.div_ [ HP.class_ "tt-storage-metric-head" ]
                                    [ H.span_ [ HP.class_ "tt-storage-metric-label" ] [ text (ms sUi.storageDocsLabel) ]
                                    , H.span_ [ HP.class_ "tt-storage-metric-val" ] [ text (ms docsRatioText) ]
                                    ]
                                , H.progress_
                                    [ HP.class_ (ms (progressClassFor docsPct))
                                    , HP.value_ (ms (Txt.pack (show docsPct)))
                                    , HP.max_ "100"
                                    , HP.aria_ "label" (ms sUi.storageDocsLabel)
                                    , HP.aria_ "valuetext" (ms docsRatioText)
                                    ]
                                    []
                                ]
                           , H.div_ [ HP.class_ "tt-storage-metric" ]
                                [ H.div_ [ HP.class_ "tt-storage-metric-head" ]
                                    [ H.span_ [ HP.class_ "tt-storage-metric-label" ] [ text (ms sUi.storageBytesLabel) ]
                                    , H.span_ [ HP.class_ "tt-storage-metric-val" ] [ text (ms bytesRatioText) ]
                                    ]
                                , H.progress_
                                    [ HP.class_ (ms (progressClassFor bytesPct))
                                    , HP.value_ (ms (Txt.pack (show bytesPct)))
                                    , HP.max_ "100"
                                    , HP.aria_ "label" (ms sUi.storageBytesLabel)
                                    , HP.aria_ "valuetext" (ms bytesRatioText)
                                    ]
                                    []
                                , H.p_ [ HP.class_ "tt-auth-hint tt-storage-breakdown" ]
                                    [ text (ms (formatStorageBytesBreakdown msgs (nonNegativeInt64Value usage.activeBytes) (nonNegativeInt64Value usage.trashedBytes) (nonNegativeInt64Value usage.preferencesBytes))) ]
                                ]
                           , H.div_ [ HP.class_ "tt-storage-limit-row" ]
                                [ H.span_ [ HP.class_ "tt-storage-metric-label" ] [ text (ms sUi.storageRevisionsLimitLabel) ]
                                , H.span_ [ HP.class_ "tt-storage-metric-val" ]
                                    [ text (ms (formatStorageRevisionLimit msgs (positiveIntValue usage.maxRevisionsPerDocument))) ]
                                ]
                           ]

        docStorageCard :: View () () ClientState ClientAction
        docStorageCard =
            viewAccountDocumentStorageCard msgs acc busy isOffline (isSwrPending state)

        localCacheCard :: View () () ClientState ClientAction
        localCacheCard =
            H.div_ [ HP.class_ "tt-local-cache-card" ]
                ( [ H.h4_ [ HP.class_ "tt-local-cache-title" ] [ text (ms sUi.localCacheTitle) ] ]
                    <> case asyncReadyMaybe acc.localCacheUsage of
                        Nothing
                            | isAsyncLoading acc.localCacheUsage ->
                                [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.localCacheLoading) ] ]
                            | otherwise -> []
                        Just loc ->
                            [ H.p_ [ HP.class_ "tt-local-cache-summary" ]
                                [ text (ms (formatLocalCacheSummary msgs loc.cachedDocCount loc.cachedBytes loc.draftCount loc.pendingSaveCount loc.conflictCount)) ]
                            ]
                                <> case (loc.browserUsageBytes, loc.browserQuotaBytes) of
                                    (Just uB, Just qB) | qB > 0 ->
                                        [ H.p_ [ HP.class_ "tt-auth-hint" ]
                                            [ text (ms (formatBrowserStorageEstimate msgs uB qB)) ]
                                        ]
                                    _ -> []
                    <> case asyncErrorMaybe acc.localCacheUsage of
                        Nothing  -> []
                        Just err ->
                            [ H.div_ [ HP.class_ "tt-prefs-sync-error", HP.role_ "alert" ] [ text (ms err) ] ]
                    <> [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.localCacheSafeNote) ] ]
                    <> [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.localCacheOfflineHint) ] | isOffline ]
                    <> [ if acc.confirmClearLocalCache
                            then H.div_ [ HP.class_ "tt-modal-actions tt-local-cache-actions" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-local-cache-confirm-btn"
                                      , HE.onClick (AccountSettingsAct ConfirmClearLocalCache)
                                      ] <> disabledAttr (busy || isOffline)
                                    )
                                    [ text (ms (if acc.isClearingLocalCache then sUi.localCacheClearing else sUi.localCacheClearConfirm)) ]
                                , H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                      , HE.onClick (AccountSettingsAct CancelClearLocalCache)
                                      ] <> disabledAttr busy
                                    )
                                    [ text (ms msgs.actionCancel) ]
                                ]
                            else H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-local-cache-clear-btn"
                                  , HE.onClick (AccountSettingsAct RequestClearLocalCache)
                                  ] <> disabledAttr (busy || isOffline || isAsyncLoading acc.localCacheUsage)
                                )
                                [ text (ms (if acc.isClearingLocalCache then sUi.localCacheClearing else sUi.localCacheClearAction)) ]
                       ]
                )
    in  [ H.div_ [ HP.class_ "tt-storage-section-head" ]
            [ H.h3_ [] [ text (ms sUi.storageSectionTitle) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-storage-refresh-btn"
                  , HE.onClick (AccountSettingsAct RefreshStorageUsage)
                  ] <> disabledAttr (busy || isAsyncLoading acc.storageUsage)
                )
                [ text (ms sUi.storageRefreshAction) ]
            ]
        ]
            <> case asyncErrorMaybe acc.storageUsage of
                Nothing  -> []
                Just err ->
                    [ H.div_ [ HP.class_ "tt-prefs-sync-error", HP.role_ "alert" ] [ text (ms err) ] ]
            <> usageBlock
            <> [ docStorageCard
               , localCacheCard
               ]

-- | オンデマンド展開の文書別ストレージ使用量内訳カード (過去リビジョン含む、M92) を描画する。
viewAccountDocumentStorageCard ::
       UiMessages
    -> AccountSettingsState
    -> Bool
    -> Bool
    -> Bool
    -> View () () ClientState ClientAction
viewAccountDocumentStorageCard msgs acc busy isOffline swrPending =
    let sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        isOpen :: Bool
        isOpen = acc.docStorageUsageOpen

        isLoadingFirst :: Bool
        isLoadingFirst = isAsyncLoading acc.docStorageUsage

        filterBtn :: DocumentStatusFilter -> Text -> View () () ClientState ClientAction
        filterBtn targetSt labelTxt =
            let isActive :: Bool
                isActive = acc.docStorageUsageStatus == targetSt

                cls :: Text
                cls = if isActive
                    then "tt-btn tt-btn-primary tt-btn-compact tt-doc-storage-filter-btn tt-doc-storage-filter-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-doc-storage-filter-btn"
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms cls)
                      , HP.aria_ "pressed" (if isActive then "true" else "false")
                      , HE.onClick (AccountSettingsAct (SelectDocumentStorageUsageStatus targetSt))
                      ] <> disabledAttr (busy || isOffline || isLoadingFirst || acc.docStorageUsageLoadingMore)
                    )
                    [ text (ms labelTxt) ]

        renderItem :: Int64 -> DocumentStorageUsageItem -> View () () ClientState ClientAction
        renderItem totalMatchedBytes item =
            let rawTitle :: Text
                rawTitle = toText item.title

                titleLabel :: Text
                titleLabel = if Txt.null rawTitle then msgs.untitledDocument else rawTitle

                totalItemBytes :: Int64
                totalItemBytes = nonNegativeInt64Value item.storageBytes

                currentItemBytes :: Int64
                currentItemBytes = nonNegativeInt64Value item.currentBytes

                historyItemBytes :: Int64
                historyItemBytes = nonNegativeInt64Value item.historyBytes

                revCount :: Int
                revCount = revisionNumberValue item.revision

                sharePct :: Int
                sharePct =
                    if totalMatchedBytes > 0
                        then computeQuotaPercent (toInteger totalItemBytes) (toInteger totalMatchedBytes)
                        else 0

                sizeLabel :: Text
                sizeLabel =
                    formatStorageBytes totalItemBytes
                        <> " ("
                        <> Txt.pack (show sharePct)
                        <> "%)"

                badges :: [View () () ClientState ClientAction]
                badges =
                    [ H.span_ [ HP.class_ "tt-doc-storage-badge tt-doc-storage-badge-trash" ]
                        [ text (ms sUi.docStorageTrashedBadge) ]
                    | isJust item.deletedAt
                    ]
                        <> [ H.span_ [ HP.class_ "tt-doc-storage-folder" ]
                                [ text (ms (toText folderVal)) ]
                           | Just folderVal <- [item.folder]
                           ]
            in  H.li_
                    [ HP.class_ "tt-doc-storage-item"
                    , MP.key_ ("doc-usage:" <> Txt.unpack (toText item.id))
                    ]
                    [ H.div_ [ HP.class_ "tt-doc-storage-item-row" ]
                        ( H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-doc-storage-item-btn"
                              , HE.onClick (AccountSettingsAct (OpenDocumentFromStorageUsage item.id))
                              ] <> disabledAttr busy
                            )
                            [ H.span_ [ HP.class_ "tt-doc-storage-item-head" ]
                                [ H.span_ [ HP.class_ "tt-doc-storage-item-title" ]
                                    ( [ H.span_ [ HP.class_ "tt-doc-storage-title-text" ] [ text (ms titleLabel) ] ]
                                        <> badges
                                    )
                                , H.span_ [ HP.class_ "tt-doc-storage-item-size" ] [ text (ms sizeLabel) ]
                                ]
                            , H.progress_
                                [ HP.class_ "tt-storage-progress tt-doc-storage-bar"
                                , HP.value_ (ms (Txt.pack (show sharePct)))
                                , HP.max_ "100"
                                , HP.aria_ "hidden" "true"
                                ]
                                []
                            , H.span_ [ HP.class_ "tt-doc-storage-item-sub" ]
                                [ text (ms (formatDocStorageItemBreakdown msgs currentItemBytes historyItemBytes revCount)) ]
                            ]
                        : [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-doc-storage-prune-btn"
                                  , HP.aria_ "label" (ms (msgs.diffUi.historyActionPrune <> ": " <> titleLabel))
                                  , HE.onClick
                                      ( RevisionDiffAct
                                          ( OpenPruneRevisionsModal
                                              item.id
                                              titleLabel
                                              item.revision
                                              PruneFromAccountSettings
                                              (PruneModeKeepLatest 1)
                                          )
                                      )
                                  ] <> disabledAttr (busy || isOffline || swrPending)
                                )
                                [ text (ms msgs.diffUi.historyActionPrune) ]
                          | isNothing item.deletedAt && revCount > 1
                          ]
                        )
                    ]

        bodyNodes :: [View () () ClientState ClientAction]
        bodyNodes
            | not isOpen = []
            | isOffline && isNothing (asyncReadyMaybe acc.docStorageUsage) =
                [ H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-offline" ] [ text (ms sUi.docStorageOfflineHint) ] ]
            | otherwise =
                let filterBar :: View () () ClientState ClientAction
                    filterBar =
                        H.div_
                            [ HP.class_ "tt-doc-storage-filters"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms sUi.docStorageFilterAria)
                            ]
                            [ filterBtn StatusAll     sUi.docStorageFilterAll
                            , filterBtn StatusActive  sUi.docStorageFilterActive
                            , filterBtn StatusTrashed sUi.docStorageFilterTrashed
                            ]

                    errorNodes :: [View () () ClientState ClientAction]
                    errorNodes = case asyncErrorMaybe acc.docStorageUsage of
                        Nothing  -> []
                        Just err -> [ H.div_ [ HP.class_ "tt-prefs-sync-error", HP.role_ "alert" ] [ text (ms err) ] ]

                    offlineNote :: [View () () ClientState ClientAction]
                    offlineNote =
                        [ H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-offline" ] [ text (ms sUi.docStorageOfflineHint) ]
                        | isOffline
                        ]

                    listNodes :: [View () () ClientState ClientAction]
                    listNodes = case asyncReadyMaybe acc.docStorageUsage of
                        Nothing
                            | isLoadingFirst ->
                                [ H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-loading" ] [ text (ms sUi.docStorageLoading) ] ]
                            | otherwise -> []
                        Just usageList ->
                            let shownCnt :: Int
                                shownCnt = length usageList.documents

                                totalCnt :: Int
                                totalCnt = nonNegativeIntValue usageList.total

                                totalB :: Int64
                                totalB = nonNegativeInt64Value usageList.totalStorageBytes

                                hasMore :: Bool
                                hasMore = acc.docStorageUsageHasMore
                            in  if null usageList.documents
                                    then [ H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-empty" ] [ text (ms sUi.docStorageEmpty) ] ]
                                    else
                                        [ H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-summary" ]
                                            [ text (ms (formatDocStorageSummary msgs shownCnt totalCnt totalB)) ]
                                        , H.ul_ [ HP.class_ "tt-doc-storage-list" ]
                                            (map (renderItem totalB) usageList.documents)
                                        ]
                                            <> [ H.div_ [ HP.class_ "tt-doc-storage-more-wrap" ]
                                                    [ H.button_
                                                        ( [ HP.type_ "button"
                                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-doc-storage-more-btn"
                                                          , HE.onClick (AccountSettingsAct LoadMoreDocumentStorageUsage)
                                                          ] <> disabledAttr (busy || isOffline || isLoadingFirst || acc.docStorageUsageLoadingMore)
                                                        )
                                                        [ text (ms (if acc.docStorageUsageLoadingMore then sUi.docStorageLoadingMore else sUi.docStorageLoadMore)) ]
                                                    ]
                                               | hasMore
                                               ]
                in  [ filterBar ] <> offlineNote <> errorNodes <> listNodes
    in  H.div_ [ HP.class_ "tt-doc-storage-card" ]
            ( [ H.div_ [ HP.class_ "tt-doc-storage-head" ]
                    [ H.h4_ [ HP.class_ "tt-doc-storage-title" ] [ text (ms sUi.docStorageTitle) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-doc-storage-toggle-btn"
                          , HP.aria_ "expanded" (if isOpen then "true" else "false")
                          , HE.onClick (AccountSettingsAct ToggleDocumentStorageUsage)
                          ] <> disabledAttr busy
                        )
                        [ text (ms (if isOpen then sUi.docStorageHideAction else sUi.docStorageShowAction)) ]
                    ]
              , H.p_ [ HP.class_ "tt-auth-hint tt-doc-storage-hint" ] [ text (ms sUi.docStorageHint) ]
              ]
                <> bodyNodes
            )

viewAccountTrashRetentionSection ::
       UiMessages
    -> WorkspaceState
    -> AccountSettingsState
    -> Bool
    -> Bool
    -> [View () () ClientState ClientAction]
viewAccountTrashRetentionSection msgs ws acc busy isOffline =
    let sUi :: AccountStorageUiMessages
        sUi = msgs.accountStorageUi

        currentSaved :: Maybe Int
        currentSaved = case asyncReadyMaybe acc.storageUsage of
            Just usage -> fmap trashRetentionDaysValue usage.trashRetentionDays
            Nothing    -> ws.account.trashRetentionDays

        presetBtn :: Maybe Int -> Text -> View () () ClientState ClientAction
        presetBtn mDays labelTxt =
            let isActive :: Bool
                isActive = acc.trashRetentionDraft == mDays

                cls :: Text
                cls = if isActive
                    then "tt-btn tt-btn-primary tt-btn-compact tt-trash-ret-btn tt-trash-ret-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-trash-ret-btn"
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms cls)
                      , HP.aria_ "pressed" (if isActive then "true" else "false")
                      , HE.onClick (AccountSettingsAct (SelectTrashRetentionDays mDays))
                      ] <> disabledAttr (busy || isOffline)
                    )
                    [ text (ms labelTxt) ]

        customChip :: [View () () ClientState ClientAction]
        customChip = case acc.trashRetentionDraft of
            Just d | d `notElem` ([7, 30, 90] :: [Int]) ->
                [ H.span_ [ HP.class_ "tt-trash-ret-custom-badge" ]
                    [ text (ms (formatTrashRetentionCustomLabel msgs d)) ]
                ]
            _ -> []
    in  [ H.h3_ [] [ text (ms sUi.trashRetentionSectionTitle) ]
        , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms sUi.trashRetentionDesc) ]
        , H.div_
            [ HP.class_ "tt-trash-ret-presets"
            , HP.role_ "group"
            , HP.aria_ "label" (ms sUi.trashRetentionGroupAria)
            ]
            ( [ presetBtn Nothing   sUi.trashRetentionOff
              , presetBtn (Just 7)  sUi.trashRetention7Days
              , presetBtn (Just 30) sUi.trashRetention30Days
              , presetBtn (Just 90) sUi.trashRetention90Days
              ] <> customChip
            )
        ]
            <> [ H.p_ [ HP.class_ "tt-auth-hint tt-trash-ret-warning" ] [ text (ms sUi.trashRetentionWarning) ]
               | isJust acc.trashRetentionDraft
               ]
            <> [ H.div_ [ HP.class_ "tt-trash-ret-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-trash-ret-save-btn"
                          , HE.onClick (AccountSettingsAct SubmitTrashRetention)
                          ] <> disabledAttr (busy || isOffline || acc.trashRetentionDraft == currentSaved)
                        )
                        [ text (ms (if acc.isSavingTrashRetention then sUi.trashRetentionSaving else sUi.trashRetentionSaveAction)) ]
                    ]
               ]

-- | 「アプリ情報」タブ本体を描画する（クライアント／サーバビルド情報・SW 状態・手動更新確認・キャッシュ再構築）。
viewAboutTabContent ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewAboutTabContent msgs state =
    let vui :: VersionUiMessages
        vui = msgs.versionUi

        vi :: VersionInfoModalState
        vi = state.device.versionInfo

        clientInfo :: ClientBuildInfo
        clientInfo = vi.clientBuildInfo

        sw :: ServiceWorkerStatus
        sw = vi.swStatus

        tzOffset :: Int
        tzOffset = state.device.tzOffsetMinutes

        renderField :: Text -> Maybe Text -> Bool -> View () () ClientState ClientAction
        renderField labelTxt mVal isIsoTime =
            let (displayTxt, titleAttrs) = case mVal of
                    Nothing -> (vui.versionValueUnknown, [])
                    Just raw
                        | isIsoTime ->
                            let formatted :: Text
                                formatted = formatIsoTimestampLocal tzOffset raw
                            in  (formatted, [ HP.title_ (ms raw) ])
                        | otherwise -> (raw, [])
            in  H.div_ [ HP.class_ "tt-version-row" ]
                    [ H.dt_ [ HP.class_ "tt-version-label" ] [ text (ms labelTxt) ]
                    , H.dd_ ([ HP.class_ "tt-version-value" ] <> titleAttrs) [ text (ms displayTxt) ]
                    ]

        comparisonBanner :: View () () ClientState ClientAction
        comparisonBanner = case vi.serverState of
            ServerVersionLoaded srv -> case compareClientAndServerVersion clientInfo srv of
                VersionNotComparable -> emptySlot
                VersionMatch ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-match", HP.role_ "status" ]
                        [ text (ms vui.versionMatchBadge) ]
                VersionMismatchCommit ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchCommitWarn) ]
                VersionMismatchDeploy ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchDeployWarn) ]
                VersionMismatchBoth ->
                    H.div_ [ HP.class_ "tt-version-status-box tt-version-status-mismatch", HP.role_ "alert" ]
                        [ text (ms vui.versionMismatchBothWarn) ]
            _ -> emptySlot

        serverSectionBody :: [View () () ClientState ClientAction]
        serverSectionBody = case vi.serverState of
            ServerVersionIdle ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerLoading) ] ]
            ServerVersionLoading ->
                [ H.p_ [ HP.class_ "tt-version-note", HP.role_ "status" ] [ text (ms vui.versionServerLoading) ] ]
            ServerVersionUnauthenticated ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerUnauthenticated) ] ]
            ServerVersionOffline ->
                [ H.p_ [ HP.class_ "tt-version-note" ] [ text (ms vui.versionServerOffline) ] ]
            ServerVersionError errTxt ->
                [ H.p_ [ HP.class_ "tt-version-note tt-version-error", HP.role_ "alert" ]
                    [ text (ms (vui.versionServerErrorPrefix <> errTxt)) ]
                ]
            ServerVersionLoaded srv ->
                [ H.dl_ [ HP.class_ "tt-version-dl" ]
                    [ renderField vui.versionFieldCommit     srv.commit     False
                    , renderField vui.versionFieldCommitDate srv.commitDate True
                    , renderField vui.versionFieldBuiltAt    srv.builtAt    True
                    , renderField vui.versionFieldDeployedAt srv.deployedAt True
                    ]
                ]

        swStateLabel :: Text
        swStateLabel
            | not sw.supported  = vui.versionSwStateUnsupported
            | not sw.registered = vui.versionSwStateNotRegistered
            | sw.hasController  = vui.versionSwStateActive
            | otherwise         = vui.versionSwStateRegistered

        swPendingLabel :: Text
        swPendingLabel
            | sw.hasWaitingUpdate    = vui.versionSwPendingWaiting
            | sw.hasInstallingUpdate = vui.versionSwPendingInstalling
            | otherwise              = vui.versionSwPendingNone

        swCachesView :: View () () ClientState ClientAction
        swCachesView =
            if null sw.cacheNames
                then H.dd_ [ HP.class_ "tt-version-value" ] [ text (ms vui.versionSwCachesNone) ]
                else H.dd_ [ HP.class_ "tt-version-value" ]
                    [ H.ul_ [ HP.class_ "tt-version-cache-list" ]
                        [ H.li_ [] [ H.code_ [] [ text (ms cname) ] ]
                        | cname <- sw.cacheNames
                        ]
                    ]

        swOutcomeView :: View () () ClientState ClientAction
        swOutcomeView = case vi.swCheckOutcome of
            Nothing -> emptySlot
            Just outcome ->
                let outcomeStyle :: (Text, Text, Text)
                    outcomeStyle = case outcome of
                        SwUpdateUpToDate ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-ok", vui.versionSwCheckUpToDate, "status")
                        SwUpdateAvailable ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-info", vui.versionSwCheckUpdateAvailable, "status")
                        SwUpdateOffline ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckOffline, "status")
                        SwUpdateNotRegistered ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckNotRegistered, "status")
                        SwUpdateUnsupported ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-warn", vui.versionSwCheckUnsupported, "status")
                        SwUpdateFailed detail ->
                            ("tt-version-sw-outcome tt-version-sw-outcome-error", vui.versionSwCheckFailedPrefix <> detail, "alert")
                    (cls, msgTxt, roleAttr) = outcomeStyle
                in  H.p_ [ HP.class_ (ms cls), HP.role_ (ms roleAttr) ] [ text (ms msgTxt) ]

        isBusy :: Bool
        isBusy = vi.isCheckingSw || vi.isRebuildingCache

        cacheRebuildConfirmView :: View () () ClientState ClientAction
        cacheRebuildConfirmView =
            if vi.confirmingCacheRebuild
                then H.div_ [ HP.class_ "tt-version-rebuild-confirm", HP.role_ "alert" ]
                    ( [ H.p_ [ HP.class_ "tt-version-rebuild-prompt" ] [ text (ms vui.versionRebuildConfirmPrompt) ] ]
                        <> [ H.p_ [ HP.class_ "tt-version-rebuild-warn" ] [ text (ms vui.versionRebuildUnsavedWarn) ]
                           | shouldGuardUnload state
                           ]
                        <> [ H.div_ [ HP.class_ "tt-version-rebuild-actions" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-version-cache-rebuild-confirm-btn"
                                      , HE.onClick (VersionInfoAct ConfirmRebuildAppCache)
                                      ] <> disabledAttr isBusy
                                    )
                                    [ text (ms vui.versionRebuildConfirmAction) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-cancel-btn"
                                    , HE.onClick (VersionInfoAct CancelRebuildAppCache)
                                    ]
                                    [ text (ms vui.versionRebuildCancelAction) ]
                                ]
                           ]
                    )
                else emptySlot

        cacheRebuildOutcomeView :: View () () ClientState ClientAction
        cacheRebuildOutcomeView = case vi.cacheRebuildOutcome of
            Nothing -> emptySlot
            Just outcome ->
                let outcomeStyle :: (Text, Text, Text)
                    outcomeStyle = case outcome of
                        CacheRebuildReloaded ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-info", vui.versionRebuildOutcomeReloading, "status")
                        CacheRebuildOffline ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-warn", vui.versionRebuildOutcomeOffline, "status")
                        CacheRebuildFailed detail ->
                            ("tt-version-rebuild-outcome tt-version-sw-outcome-error", vui.versionRebuildOutcomeFailedPrefix <> detail, "alert")
                    (cls, msgTxt, roleAttr) = outcomeStyle
                in  H.p_ [ HP.class_ (ms cls), HP.role_ (ms roleAttr) ] [ text (ms msgTxt) ]

        rtDiag :: RuntimeDiagnostics
        rtDiag = vi.runtimeDiagnostics

        rtBoot :: BootTimingDiagnostics
        rtBoot = rtDiag.bootPhases

        wasmStreamingLabel :: Maybe Text
        wasmStreamingLabel = case rtBoot.wasmDirectResponse of
            Just True  -> Just vui.versionValueDirectStream
            Just False -> Just vui.versionValueFallbackStream
            Nothing    -> Nothing

        jsHeapDisplay :: Maybe Text
        jsHeapDisplay = case (rtDiag.jsHeapUsedBytes, rtDiag.jsHeapTotalBytes) of
            (Just usedB, Just totalB) ->
                Just (formatDiagnosticsBytes usedB <> " / " <> formatDiagnosticsBytes totalB)
            (Just usedB, Nothing) ->
                Just (formatDiagnosticsBytes usedB)
            _ -> Nothing

        discardDisplay :: Text
        discardDisplay =
            (if rtDiag.wasDiscarded then vui.versionValueYes else vui.versionValueNo)
                <> vui.versionDiscardCountPrefix
                <> Txt.pack (show rtDiag.discardCount)
                <> vui.versionDiscardCountSuffix

        pwaModeDisplay :: Text
        pwaModeDisplay =
            if rtDiag.pwaStandalone then vui.versionValueStandalone else vui.versionValueBrowser

        storagePersistedDisplay :: Maybe Text
        storagePersistedDisplay = case rtDiag.storagePersisted of
            Just True  -> Just vui.versionValuePersisted
            Just False -> Just vui.versionValueNotPersisted
            Nothing    -> Nothing

        runtimeDiagCopyOutcomeView :: View () () ClientState ClientAction
        runtimeDiagCopyOutcomeView = case vi.runtimeDiagCopyOutcome of
            Nothing -> emptySlot
            Just (Right ()) ->
                H.p_ [ HP.class_ "tt-version-sw-outcome tt-version-sw-outcome-ok", HP.role_ "status" ]
                    [ text (ms vui.versionDiagCopied) ]
            Just (Left errTxt) ->
                H.p_ [ HP.class_ "tt-version-sw-outcome tt-version-sw-outcome-error", HP.role_ "alert" ]
                    [ text (ms (vui.versionDiagCopyFailedPrefix <> errTxt)) ]
    in  H.div_ [ HP.class_ "tt-version-modal tt-settings-about-tab" ]
            [ H.p_ [ HP.class_ "tt-modal-body tt-version-lead" ] [ text (ms vui.versionModalLead) ]
            , comparisonBanner
            , H.section_ [ HP.class_ "tt-version-section" ]
                [ H.h3_ [] [ text (ms vui.versionSectionClient) ]
                , H.dl_ [ HP.class_ "tt-version-dl" ]
                    [ renderField vui.versionFieldCommit       clientInfo.commit       False
                    , renderField vui.versionFieldCommitDate   clientInfo.commitDate   True
                    , renderField vui.versionFieldBuiltAt      clientInfo.builtAt      True
                    , renderField vui.versionFieldDeployedAt   clientInfo.deployedAt   True
                    , renderField vui.versionFieldCacheVersion clientInfo.cacheVersion False
                    ]
                ]
            , H.section_ [ HP.class_ "tt-version-section" ]
                ( [ H.h3_ [] [ text (ms vui.versionSectionServer) ] ] <> serverSectionBody )
            , H.section_ [ HP.class_ "tt-version-section" ]
                [ H.h3_ [] [ text (ms vui.versionSectionSw) ]
                , H.dl_ [ HP.class_ "tt-version-dl" ]
                    [ renderField vui.versionFieldSwState         (Just swStateLabel)   False
                    , renderField vui.versionFieldSwScope         sw.scope              False
                    , renderField vui.versionFieldSwPendingUpdate (Just swPendingLabel) False
                    , H.div_ [ HP.class_ "tt-version-row" ]
                        [ H.dt_ [ HP.class_ "tt-version-label" ] [ text (ms vui.versionFieldSwCaches) ]
                        , swCachesView
                        ]
                    ]
                , H.div_ [ HP.class_ "tt-version-sw-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-version-sw-check-btn"
                          , HE.onClick (VersionInfoAct TriggerSwUpdateCheck)
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms (if vi.isCheckingSw then vui.versionActionCheckingSwUpdate else vui.versionActionCheckSwUpdate)) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-btn"
                          , HE.onClick (VersionInfoAct RequestRebuildAppCache)
                          ] <> disabledAttr (isBusy || vi.confirmingCacheRebuild)
                        )
                        [ text (ms (if vi.isRebuildingCache then vui.versionActionRebuildingCache else vui.versionActionRebuildCache)) ]
                    ]
                , cacheRebuildConfirmView
                , swOutcomeView
                , cacheRebuildOutcomeView
                ]
            , H.section_ [ HP.class_ "tt-version-section tt-version-runtime-diag" ]
                [ H.details_ [ HP.class_ "tt-version-details" ]
                    [ H.summary_ [ HP.class_ "tt-version-details-summary" ]
                        [ text (ms vui.versionSectionRuntimeDiag) ]
                    , H.dl_ [ HP.class_ "tt-version-dl" ]
                        [ renderField vui.versionFieldWasmStreaming     wasmStreamingLabel                                         False
                        , renderField vui.versionFieldWasmCompile       (fmap formatDiagnosticsMs rtBoot.wasmInstantiateMs)        False
                        , renderField vui.versionFieldEditorBridgeLoad  (fmap formatDiagnosticsMs rtBoot.editorBridgeLoadMs)       False
                        , renderField vui.versionFieldWasiInit          (fmap formatDiagnosticsMs rtBoot.wasiInitMs)               False
                        , renderField vui.versionFieldBootIdbPrefetch   (fmap formatDiagnosticsMs rtBoot.bootIdbPrefetchMs)        False
                        , renderField vui.versionFieldHsStart           (fmap formatDiagnosticsMs rtBoot.hsStartAtMs)              False
                        , renderField vui.versionFieldFirstEditorReady  (fmap formatDiagnosticsMs rtBoot.firstEditorReadyMs)       False
                        , renderField vui.versionFieldFirstPreviewReady (fmap formatDiagnosticsMs rtBoot.firstPreviewReadyMs)      False
                        , renderField vui.versionFieldWasmMemory        (fmap formatDiagnosticsBytes rtDiag.wasmLinearMemoryBytes) False
                        , renderField vui.versionFieldJsHeap            jsHeapDisplay                                              False
                        , renderField vui.versionFieldPageDiscard       (Just discardDisplay)                                      False
                        , renderField vui.versionFieldPwaMode           (Just pwaModeDisplay)                                      False
                        , renderField vui.versionFieldStoragePersist    storagePersistedDisplay                                    False
                        ]
                    , H.div_ [ HP.class_ "tt-version-diag-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-diag-copy-btn"
                            , HE.onClick (VersionInfoAct CopyRuntimeDiagnostics)
                            ]
                            [ text (ms vui.versionActionCopyDiag) ]
                        ]
                    , runtimeDiagCopyOutcomeView
                    ]
                ]
            , H.div_ [ HP.class_ "tt-modal-actions tt-version-footer-actions" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-version-refresh-btn"
                      , HE.onClick (VersionInfoAct RefreshVersionInfo)
                      ] <> disabledAttr isBusy
                    )
                    [ text (ms vui.versionActionRefresh) ]
                ]
            ]
