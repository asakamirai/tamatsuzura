{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View
    ( viewClient
    , displayTitle
    , displayUserLabel
    , formatUtcTimestamp
    , formatLocalTimestamp
    , formatIsoTimestampLocal
    , formatSearchMatchCounter
    ) where

import           Data.Either                     (fromRight)
import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (fromMaybe, isJust, isNothing)
import qualified Data.Set                        as Set
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Data.Time.Clock                 (UTCTime)
import           Data.Time.Format                (defaultTimeLocale, formatTime)
import           Data.Time.Format.ISO8601        (iso8601ParseM)
import           Data.Time.LocalTime             (ZonedTime, minutesToTimeZone, utcToZonedTime, zonedTimeToUTC)
import           Miso                            (Attribute, Checked(..), View, boolProp, text, textProp)
import qualified Miso.Html.Element               as H
import qualified Miso.Html.Event                 as HE
import qualified Miso.Html.Property              as HP
import           Miso.String                     (MisoString, fromMisoString, ms)
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , AuthState(..)
    , BackupRestoreReport(..)
    , BackupZipModalState(..)
    , ClientAction(..)
    , ClientState(..)
    , ConflictMergeState(..)
    , ConnectionStatus(..)
    , DiffBeforeSaveContext(..)
    , DiffBeforeSaveState(..)
    , EditorDraft(..)
    , EditorViewMode(..)
    , ExtensionCatalogEntry(..)
    , FilterState(..)
    , FolderSuggestionItem(..)
    , MacroUiState(..)
    , MergeSession(..)
    , MetadataChoice(..)
    , MetadataField(..)
    , MobilePane(..)
    , NoticePersistence(..)
    , PendingNavigation(..)
    , PendingShortcutConflict(..)
    , PrefsSyncStatus(..)
    , RevisionDetailTab(..)
    , RevisionHistoryState(..)
    , SearchPanelState(..)
    , ServerVersionLoadState(..)
    , ShortcutEditorOp(..)
    , ShortcutEditorState(..)
    , StatusNotice(..)
    , TagSuggestionItem(..)
    , VersionComparison(..)
    , VersionInfoModalState(..)
    , activeDetailFilterCount
    , buildFolderSuggestionItems
    , buildPaletteCommands
    , buildQuickDocCandidates
    , buildTagSuggestionItems
    , canUseSideBySideDiff
    , compareClientAndServerVersion
    , currentAuthSession
    , currentDocWritingGoal
    , currentUserProfile
    , defaultRevBodyDisplayLimit
    , diffBeforeSaveHasChanges
    , effectiveDiffDisplayMode
    , hasActiveFilters
    , isAccountSettingsBusy
    , isCurrentDocumentDirty
    , isExtQuickBarExpanded
    , isEditorEditableForMacro
    , isListFiltersExpanded
    , isMobileBottomToolbarActive
    , isNarrowCompactActive
    , selectedFolderPath
    , shouldGuardUnload
    )
import           TamaTsuzura.Client.BackupZip
    ( BackupEntryIssue
    , BackupRestoreConflictPolicy(..)
    , BackupRestorePlan(..)
    , ParsedBackupBundle(..)
    , ZipExportScope(..)
    , planBackupRestore
    )
import           TamaTsuzura.Client.DraftStorage (DraftSyncState(..), StoredDraft(..))
import           TamaTsuzura.Client.EditorBridge
    ( EditorStats(..)
    , HeadingLevel(..)
    , InlineFormatKind(..)
    , ListFormatKind(..)
    , WritingStats(..)
    , computeGoalProgressPercent
    )
import           TamaTsuzura.Client.Ffi
    ( CacheRebuildOutcome(..)
    , ClientBuildInfo(..)
    , ServiceWorkerStatus(..)
    , SwUpdateOutcome(..)
    )
import           TamaTsuzura.Client.FileTransfer
    ( ExportBoutenOption(..)
    , ExportConversionOptions(..)
    , ExportTarget(..)
    )
import           TamaTsuzura.Client.FolderTree
    ( FolderSelection(..)
    , FolderTreeNode
    , FolderTreeRow(..)
    , buildFolderTreeWithSelected
    , flattenVisibleFolderTree
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsMessages(..)
    , MacroUiMessages(..)
    , OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , PrefsSyncUiMessages(..)
    , ShortcutUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    , WritingStatsMessages(..)
    , formatBackupEntryIssue
    , formatDocumentFormat
    , formatExtensionCategory
    , formatValidationError
    , localizeCommandDescription
    , localizeCommandLabel
    , localizeExtensionDescription
    , localizeExtensionName
    , localizeParamLabel
    , localizeParamOptionLabel
    )
import           TamaTsuzura.Client.Macro
    ( MacroSlot(..)
    , MacroSlotId(..)
    , MacroStep
    , MacroStore(..)
    , getActiveMacroSlot
    , quickSlotId
    , summarizeMacroStep
    )
import           TamaTsuzura.Client.Markdown
    ( CodeBlockCopyConfig(..)
    , HtmlBoutenStyle(..)
    , HtmlWritingDirection(..)
    , LocatedMarkdownBlock
    , OutlineHeading(..)
    , activeOutlineHeadingIndex
    , extractOutlineHeadings
    , parseMarkdownLocated
    , renderLocatedMarkdownBlocksWithOptions
    )
import           TamaTsuzura.Client.OfflineSync
    ( BaseMetadataSnapshot(..)
    , ConflictKind(..)
    , DisplaySettings(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , ThemeMode(..)
    , computeSyncStatus
    , isLocalDocumentId
    , isMergeableConflict
    , maxSplitRatioPercent
    , minSplitRatioPercent
    )
import           TamaTsuzura.Client.QuickPalette
    ( PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , clampActiveIndex
    )
import           TamaTsuzura.Client.Routing      (AppRoute(..), formatAppRoute)
import           TamaTsuzura.Client.Shortcuts
    ( CustomShortcutMap
    , ShortcutEntry(..)
    , ShortcutId(..)
    , ShortcutPlatform
    , ShortcutSection(..)
    , ShortcutTarget(..)
    , effectiveKeyChords
    , encodeShortcutTarget
    , formatKeyChordDisplay
    , formatTitleWithCustomShortcut
    , shortcutCatalogWithCustom
    , shortcutLabel
    )
import           TamaTsuzura.Common.Api
    ( DocumentSortOrder(..)
    , DocumentStatusFilter(..)
    , FolderListResponse(..)
    , SystemVersionInfo(..)
    , defaultDocumentSortOrder
    , parseDocumentSortOrder
    )
import           TamaTsuzura.Common.Auth         (AuthSessionResponse(..), UserProfile(..))
import           TamaTsuzura.Common.Diff
    ( DiffHunk(..)
    , DiffLineKind(..)
    , ParsedDiff(..)
    , UnifiedDiff
    , parseUnifiedDiff
    )
import           TamaTsuzura.Common.Document
    ( Document(..)
    , DocumentFormat(..)
    , DocumentId
    , DocumentSummary(..)
    , DocumentTitle
    , FolderPath
    , RevisionNumber
    , Tag
    , TagSet
    , isSummaryTrashed
    , isTrashed
    , mkFolderPath
    , mkRevisionNumber
    , mkTag
    , parseDocumentFormat
    , tagSetToList
    )
import           TamaTsuzura.Common.InlineDiff
    ( ConflictInlineView(..)
    , DiffDisplayMode(..)
    , DiffSideCell(..)
    , InlineSegment(..)
    , InlineSegmentKind(..)
    , SideBySideDisplayRow(..)
    , SideBySideHunkView(..)
    , UnifiedDisplayRow(..)
    , UnifiedHunkView(..)
    , buildSideBySideDiffView
    , buildUnifiedDiffView
    , computeConflictInline
    )
import           TamaTsuzura.Common.Merge
    ( ConflictBlock(..)
    , ConflictChoice(..)
    , MergeOutcome(..)
    , MergeRegion(..)
    , resolveConflictBlock
    )
import           TamaTsuzura.Common.Revision
    ( RevisionCompareResponse(..)
    , RevisionDetail(..)
    , RevisionSummary(..)
    )
import           TamaTsuzura.Common.Text         (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , ExtensionCommandInfo(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionParamOption(..)
    , ExtensionParamSpec(..)
    )
import           Text.Read                       (readMaybe)

-- | モバイルファースト日本語 UI をレンダリングする純粋ビュー関数。
-- 未認証時は中央配置のログイン・新規登録画面を表示し、認証済み時は
-- スマートフォン幅で一覧/エディタ切替、PC 広幅で 2 ペインワークスペースを表示する。
viewClient :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewClient msgs state =
    H.div_ [ HP.class_ (ms appClass) ]
        [ viewHeader msgs state
        , if state.displaySettingsOpen
            then viewDisplaySettingsBar msgs state
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        , viewNotifications msgs state
        , viewMainBody msgs state
        , viewModals msgs state
        , viewNoticeToast msgs state.statusNotice
        , if state.zenModeActive
            then H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-zen-exit-btn"
                , HP.aria_ "label" (ms msgs.editorToolsUi.actionExitZenModeAria)
                , HP.title_ (ms msgs.editorToolsUi.actionExitZenModeAria)
                , textProp "data-zen-exit" "true"
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick ExitZenMode
                ]
                (viewAdaptiveLabel msgs.editorToolsUi.actionExitZenMode msgs.editorToolsUi.actionExitZenModeCompact)
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]
  where
    appClass :: Text
    appClass =
        let baseClass :: Text
            baseClass = case state.authState of
                AuthAuthenticated{} -> case state.mobilePane of
                    PaneList   -> "tt-app tt-pane-list"
                    PaneEditor -> "tt-app tt-pane-editor"
                AuthOfflineCached{} -> case state.mobilePane of
                    PaneList   -> "tt-app tt-pane-list"
                    PaneEditor -> "tt-app tt-pane-editor"
                _ -> "tt-app tt-app-auth"
        in  if state.zenModeActive
                then baseClass <> " tt-app-zen"
                else baseClass

viewMainBody :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewMainBody msgs state = case state.authState of
    AuthChecking ->
        H.main_ [ HP.class_ "tt-auth-shell" ]
            [ H.div_ [ HP.class_ "tt-auth-card tt-auth-checking", HP.role_ "status" ]
                [ H.p_ [] [ text (ms msgs.authCheckingMessage) ] ]
            ]
    AuthUnauthenticated form ->
        viewAuthScreen msgs state.registrationEnabled form
    AuthAuthenticated{} ->
        H.div_ [ HP.class_ "tt-shell" ]
            [ viewListPane msgs state
            , viewEditorPane msgs state
            ]
    AuthOfflineCached{} ->
        H.div_ [ HP.class_ "tt-shell" ]
            [ viewListPane msgs state
            , viewEditorPane msgs state
            ]

viewAuthScreen :: UiMessages -> Bool -> AuthFormState -> View () () ClientState ClientAction
viewAuthScreen msgs allowReg form =
    H.main_ [ HP.class_ "tt-auth-shell" ]
        [ H.section_ [ HP.class_ "tt-auth-card", HP.aria_ "label" (ms headingText) ]
            [ if allowReg
                then H.div_ [ HP.class_ "tt-segmented", HP.role_ "tablist" ]
                    [ modeTab AuthModeLogin    msgs.authTabLogin
                    , modeTab AuthModeRegister msgs.authTabRegister
                    ]
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , H.h2_ [ HP.class_ "tt-auth-heading" ] [ text (ms headingText) ]
            , H.p_ [ HP.class_ "tt-auth-lead" ] [ text (ms leadText) ]
            , viewFormError form.formError
            , H.form_
                [ HP.class_ "tt-auth-form"
                , boolProp "noValidate" True
                , HE.onSubmit SubmitAuthForm
                ]
                ( [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.authUsernameLabel) ]
                        , H.input_
                            ( [ HP.type_ "text"
                              , HP.name_ "username"
                              , HP.class_ "tt-input"
                              , HP.value_ (ms form.usernameInput)
                              , HP.placeholder_ (ms msgs.authUsernamePlaceholder)
                              , textProp "autocomplete" "username"
                              , textProp "autocapitalize" "none"
                              , boolProp "spellcheck" False
                              , HE.onInput (UpdateAuthUsername . toTextFromMiso)
                              ] <> disabledAttr form.isSubmitting
                            )
                        , H.span_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.authUsernameHint) ]
                        ]
                  ]
                    <> displayNameField
                    <> [ viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-auth-password"
                            , fieldName    = "password"
                            , labelText    = msgs.authPasswordLabel
                            , fieldValue   = form.passwordInput
                            , placeholder  = Just msgs.authPasswordPlaceholder
                            , autoComplete = passwordAutoComplete
                            , isVisible    = form.showPassword
                            , isDisabled   = form.isSubmitting
                            , onInputAct   = UpdateAuthPassword
                            , onToggleAct  = ToggleAuthPasswordVisibility
                            }
                       ]
                    <> passwordRegisterFields
                    <> [ H.button_
                            ( [ HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary tt-auth-submit"
                              ] <> disabledAttr form.isSubmitting
                            )
                            [ text (ms submitLabel) ]
                       ]
                )
            ]
        ]
  where
    isRegister :: Bool
    isRegister = allowReg && form.mode == AuthModeRegister

    headingText :: Text
    headingText =
        if isRegister then msgs.authRegisterHeading else msgs.authLoginHeading

    leadText :: Text
    leadText =
        if isRegister then msgs.authRegisterLead else msgs.authLoginLead

    passwordAutoComplete :: MisoString
    passwordAutoComplete =
        if isRegister then "new-password" else "current-password"

    submitLabel :: Text
    submitLabel = case (form.mode, form.isSubmitting) of
        (AuthModeLogin,    False) -> msgs.actionLogin
        (AuthModeLogin,    True)  -> msgs.actionLoggingIn
        (AuthModeRegister, False) -> msgs.actionRegister
        (AuthModeRegister, True)  -> msgs.actionRegistering

    modeTab :: AuthFormMode -> Text -> View () () ClientState ClientAction
    modeTab target labelText =
        let isActive :: Bool
            isActive = form.mode == target

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.role_ "tab"
                  , HP.aria_ "selected" (if isActive then "true" else "false")
                  , HE.onClick (SwitchAuthMode target)
                  ] <> disabledAttr form.isSubmitting
                )
                [ text (ms labelText) ]

    viewFormError :: Maybe Text -> View () () ClientState ClientAction
    viewFormError Nothing = H.div_ [ HP.class_ "tt-slot-empty" ] []
    viewFormError (Just errMsg) =
        H.div_ [ HP.class_ "tt-banner tt-banner-error tt-auth-error", HP.role_ "alert" ]
            [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errMsg) ] ]

    displayNameField :: [View () () ClientState ClientAction]
    displayNameField
        | not isRegister = []
        | otherwise =
            [ H.label_ [ HP.class_ "tt-field" ]
                [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.authDisplayNameLabel) ]
                , H.input_
                    ( [ HP.type_ "text"
                      , HP.name_ "display_name"
                      , HP.class_ "tt-input"
                      , HP.value_ (ms form.displayNameInput)
                      , HP.placeholder_ (ms msgs.authDisplayNamePlaceholder)
                      , textProp "autocomplete" "nickname"
                      , HE.onInput (UpdateAuthDisplayName . toTextFromMiso)
                      ] <> disabledAttr form.isSubmitting
                    )
                ]
            ]

    passwordRegisterFields :: [View () () ClientState ClientAction]
    passwordRegisterFields
        | not isRegister = []
        | otherwise =
            [ H.span_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.authPasswordHint) ]
            , viewPasswordField msgs PasswordFieldConfig
                { fieldId      = "tt-auth-password-confirm"
                , fieldName    = "password_confirm"
                , labelText    = msgs.authPasswordConfirmLabel
                , fieldValue   = form.passwordConfirmInput
                , placeholder  = Just msgs.authPasswordConfirmPh
                , autoComplete = "new-password"
                , isVisible    = form.showPasswordConfirm
                , isDisabled   = form.isSubmitting
                , onInputAct   = UpdateAuthPasswordConfirm
                , onToggleAct  = ToggleAuthPasswordConfirmVisibility
                }
            ]

viewDisplaySettingsBar ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewDisplaySettingsBar msgs state =
    H.div_ [ HP.class_ "tt-display-settings-bar", HP.role_ "region", HP.aria_ "label" (ms msgs.actionDisplaySettings) ]
        ( [ H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayThemeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayThemeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ themeBtn ThemeSystem msgs.displayThemeSystem
                    , themeBtn ThemeLight  msgs.displayThemeLight
                    , themeBtn ThemeDark   msgs.displayThemeDark
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayFontSizeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayFontSizeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ sizeBtn FontSmall  msgs.displayFontSmall
                    , sizeBtn FontMedium msgs.displayFontMedium
                    , sizeBtn FontLarge  msgs.displayFontLarge
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayLayoutDensityLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayLayoutDensityLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ densityBtn DensityAuto     msgs.displayDensityAuto
                    , densityBtn DensityStandard msgs.displayDensityStandard
                    , densityBtn DensityCompact  msgs.displayDensityCompact
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group tt-mobile-only", HP.role_ "group", HP.aria_ "label" (ms msgs.displayMobileToolbarLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayMobileToolbarLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ toolbarPosBtn ToolbarTop         msgs.displayToolbarTop         msgs.displayToolbarTopFull
                    , toolbarPosBtn ToolbarBottomRight msgs.displayToolbarBottomRight msgs.displayToolbarBottomRightFull
                    , toolbarPosBtn ToolbarBottomLeft  msgs.displayToolbarBottomLeft  msgs.displayToolbarBottomLeftFull
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayInvisiblesLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayInvisiblesLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ invisiblesBtn False toolsUi.displayInvisiblesOff
                    , invisiblesBtn True  toolsUi.displayInvisiblesOn
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group tt-display-advanced-toggle-group" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (if advancedOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-display-advanced-toggle-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-display-advanced-toggle-btn")
                    , HP.aria_ "expanded" (if advancedOpen then "true" else "false")
                    , HE.onClick ToggleDisplayAdvancedSettings
                    ]
                    [ text (ms toolsUi.displayAdvancedToggle) ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group tt-display-version-group" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-trigger-btn"
                    , HE.onClick OpenVersionInfoModal
                    ]
                    [ text (ms msgs.versionUi.actionOpenVersionInfo) ]
                ]
          ]
            <> [ H.div_
                    [ HP.class_ "tt-display-advanced-section"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms toolsUi.displayAdvancedToggle)
                    ]
                    ( [ H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayFontFamilyLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayFontFamilyLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ fontFamilyBtn FontFamilyMono  toolsUi.displayFontMono
                            , fontFamilyBtn FontFamilySans  toolsUi.displayFontSans
                            , fontFamilyBtn FontFamilySerif toolsUi.displayFontSerif
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayLineHeightLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayLineHeightLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ lineHeightBtn LineHeightTight   toolsUi.displayLineHeightTight
                            , lineHeightBtn LineHeightNormal  toolsUi.displayLineHeightNormal
                            , lineHeightBtn LineHeightRelaxed toolsUi.displayLineHeightRelaxed
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayContentWidthLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayContentWidthLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ contentWidthBtn ContentWidthFull     toolsUi.displayWidthFull
                            , contentWidthBtn ContentWidthReadable toolsUi.displayWidthReadable
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayLineNumbersLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayLineNumbersLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ lineNumbersBtn True  toolsUi.displayLineNumbersOn
                            , lineNumbersBtn False toolsUi.displayLineNumbersOff
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayLineWrapLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayLineWrapLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ lineWrapBtn True  toolsUi.displayToggleOn
                            , lineWrapBtn False toolsUi.displayToggleOff
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayTypewriterAria) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.displayTypewriterAria) ]
                            [ text (ms toolsUi.displayTypewriterLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ typewriterBtn False toolsUi.displayToggleOff
                            , typewriterBtn True  toolsUi.displayToggleOn
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.actionScrollSyncAria) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.actionScrollSyncAria) ]
                            [ text (ms toolsUi.displayScrollSyncLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ scrollSyncBtn True  toolsUi.displayToggleOn
                            , scrollSyncBtn False toolsUi.displayToggleOff
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayPreviewWritingLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayPreviewWritingLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ previewWritingBtn WritingHorizontal toolsUi.displayWritingHorizontal
                            , previewWritingBtn WritingVertical   toolsUi.displayWritingVertical
                            ]
                        ]
                    ]
                        <> ( if isJust (currentUserProfile state)
                                then
                                    [ H.div_
                                        [ HP.class_ "tt-display-setting-group tt-display-sync-group"
                                        , HP.role_ "group"
                                        , HP.aria_ "label" (ms pUi.syncDisplayToggleLabel)
                                        ]
                                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms pUi.syncDisplayHint) ]
                                            [ text (ms pUi.syncDisplayToggleLabel) ]
                                        , viewSyncDisplaySegmented pUi ds.syncDisplaySettings state.isLoggingOut
                                        ]
                                    , H.div_
                                        [ HP.class_ "tt-display-setting-group tt-display-sync-status-group"
                                        , HP.role_ "group"
                                        , HP.aria_ "label" (ms pUi.syncStatusLabel)
                                        ]
                                        [ viewPrefsSyncBadge msgs state False
                                        , H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-prefs-sync-now-btn"
                                              , HE.onClick TriggerSyncPreferencesNow
                                              ] <> disabledAttr (not (canSyncPrefsNow state))
                                            )
                                            [ text (ms (if isPrefsSyncBusy state then pUi.syncActionSyncing else pUi.syncActionNow)) ]
                                        ]
                                    ]
                                else []
                           )
                    )
               | advancedOpen
               ]
        )
  where
    ds :: DisplaySettings
    ds = state.displaySettings

    advancedOpen :: Bool
    advancedOpen = state.displayAdvancedOpen

    toolsUi :: EditorToolsMessages
    toolsUi = msgs.editorToolsUi

    pUi :: PrefsSyncUiMessages
    pUi = msgs.prefsSyncUi

    themeBtn :: ThemeMode -> Text -> View () () ClientState ClientAction
    themeBtn mode labelTxt =
        let active :: Bool
            active = ds.theme == mode
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetThemeMode mode)
                ]
                [ text (ms labelTxt) ]

    sizeBtn :: EditorFontSize -> Text -> View () () ClientState ClientAction
    sizeBtn sz labelTxt =
        let active :: Bool
            active = ds.fontSize == sz
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetEditorFontSize sz)
                ]
                [ text (ms labelTxt) ]

    densityBtn :: LayoutDensity -> Text -> View () () ClientState ClientAction
    densityBtn density labelTxt =
        let active :: Bool
            active = ds.layoutDensity == density
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetLayoutDensity density)
                ]
                [ text (ms labelTxt) ]

    toolbarPosBtn :: MobileToolbarPosition -> Text -> Text -> View () () ClientState ClientAction
    toolbarPosBtn pos shortTxt fullTxt =
        let active :: Bool
            active = ds.mobileToolbarPosition == pos
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "label" (ms fullTxt)
                , HP.title_ (ms fullTxt)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetMobileToolbarPosition pos)
                ]
                [ text (ms shortTxt) ]

    invisiblesBtn :: Bool -> Text -> View () () ClientState ClientAction
    invisiblesBtn enabled labelTxt =
        let active :: Bool
            active = ds.showInvisibles == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetShowInvisibles enabled)
                ]
                [ text (ms labelTxt) ]

    fontFamilyBtn :: EditorFontFamily -> Text -> View () () ClientState ClientAction
    fontFamilyBtn fam labelTxt =
        let active :: Bool
            active = ds.fontFamily == fam
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetEditorFontFamily fam)
                ]
                [ text (ms labelTxt) ]

    lineHeightBtn :: EditorLineHeight -> Text -> View () () ClientState ClientAction
    lineHeightBtn lh labelTxt =
        let active :: Bool
            active = ds.lineHeight == lh
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetEditorLineHeight lh)
                ]
                [ text (ms labelTxt) ]

    contentWidthBtn :: EditorContentWidth -> Text -> View () () ClientState ClientAction
    contentWidthBtn widthMode labelTxt =
        let active :: Bool
            active = ds.contentWidth == widthMode
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetEditorContentWidth widthMode)
                ]
                [ text (ms labelTxt) ]

    lineNumbersBtn :: Bool -> Text -> View () () ClientState ClientAction
    lineNumbersBtn enabled labelTxt =
        let active :: Bool
            active = ds.showLineNumbers == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetShowLineNumbers enabled)
                ]
                [ text (ms labelTxt) ]

    lineWrapBtn :: Bool -> Text -> View () () ClientState ClientAction
    lineWrapBtn enabled labelTxt =
        let active :: Bool
            active = ds.lineWrapping == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetLineWrapping enabled)
                ]
                [ text (ms labelTxt) ]

    typewriterBtn :: Bool -> Text -> View () () ClientState ClientAction
    typewriterBtn enabled labelTxt =
        let active :: Bool
            active = ds.typewriterScroll == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetTypewriterScroll enabled)
                ]
                [ text (ms labelTxt) ]

    scrollSyncBtn :: Bool -> Text -> View () () ClientState ClientAction
    scrollSyncBtn enabled labelTxt =
        let active :: Bool
            active = ds.scrollSyncEnabled == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetScrollSyncEnabled enabled)
                ]
                [ text (ms labelTxt) ]

    previewWritingBtn :: PreviewWritingDirection -> Text -> View () () ClientState ClientAction
    previewWritingBtn dir labelTxt =
        let active :: Bool
            active = ds.previewWritingDirection == dir
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetPreviewWritingDirection dir)
                ]
                [ text (ms labelTxt) ]

isPrefsSyncBusy :: ClientState -> Bool
isPrefsSyncBusy state =
    state.prefsSyncStatus == PrefsSyncSyncing || state.prefsPushInFlight

canSyncPrefsNow :: ClientState -> Bool
canSyncPrefsNow state =
    isJust (currentAuthSession state)
        && state.networkStatus == NetworkOnline
        && not state.isLoggingOut
        && not (isPrefsSyncBusy state)

viewPrefsSyncBadge ::
       UiMessages
    -> ClientState
    -> Bool
    -> View () () ClientState ClientAction
viewPrefsSyncBadge msgs state showTimestamp =
    let pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi

        stateCls :: Text
        labelTxt :: Text
        mTitle :: Maybe Text
        (stateCls, labelTxt, mTitle) = case state.prefsSyncStatus of
            PrefsSyncIdle ->
                ("is-idle", pUi.syncStatusIdle, Nothing)
            PrefsSyncSyncing ->
                ("is-syncing", pUi.syncStatusSyncing, Nothing)
            PrefsSyncSynced ver mTime ->
                let verPart :: Text
                    verPart = pUi.syncVersionPrefix <> Txt.pack (show ver)

                    detailPart :: Text
                    detailPart = case (showTimestamp, mTime) of
                        (True, Just utc) -> verPart <> " · " <> formatLocalTimestamp state.tzOffsetMinutes utc
                        _                -> verPart
                in  ("is-synced", pUi.syncStatusSynced <> " (" <> detailPart <> ")", Nothing)
            PrefsSyncPending ->
                let txt :: Text
                    txt
                        | state.networkStatus == NetworkOffline || isNothing (currentAuthSession state) =
                            pUi.syncStatusPending <> " (" <> pUi.syncOfflineTag <> ")"
                        | otherwise =
                            pUi.syncStatusPending
                in  ("is-pending", txt, Nothing)
            PrefsSyncError errDetail ->
                ("is-error", pUi.syncStatusError, Just errDetail)
    in  H.span_
            ( [ HP.class_ (ms ("tt-badge tt-prefs-sync-badge " <> stateCls))
              , HP.aria_ "live" "polite"
              ]
                <> maybe [] (\ t -> [HP.title_ (ms t)]) mTitle
            )
            [ text (ms labelTxt) ]

viewSyncDisplaySegmented ::
       PrefsSyncUiMessages
    -> Bool
    -> Bool
    -> View () () ClientState ClientAction
viewSyncDisplaySegmented pUi syncEnabled isDisabled =
    H.div_ [ HP.class_ "tt-segmented tt-display-segmented tt-sync-display-segmented" ]
        [ mkBtn True  "tt-sync-display-on"  pUi.syncDisplayOn
        , mkBtn False "tt-sync-display-off" pUi.syncDisplayOff
        ]
  where
    mkBtn :: Bool -> Text -> Text -> View () () ClientState ClientAction
    mkBtn val extraCls labelTxt =
        let active :: Bool
            active = syncEnabled == val
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active " <> extraCls else "tt-seg-btn " <> extraCls
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms cls)
                  , HP.aria_ "pressed" (if active then "true" else "false")
                  , HE.onClick (SetSyncDisplaySettings val)
                  ] <> disabledAttr isDisabled
                )
                [ text (ms labelTxt) ]

-- | 標準表示用の通常ラベルとコンパクト表示用の短縮／記号ラベルを併置する。
-- CSS メディアクエリおよび @data-layout-density@ だけで即座に切り替えるため両方を描画し、
-- コンパクト記号側へ @aria-hidden=\"true\"@ を付与してボタン本体の @aria-label@ と整合させる。
viewAdaptiveLabel :: Text -> Text -> [View () () ClientState ClientAction]
viewAdaptiveLabel fullTxt compactTxt =
    [ H.span_ [ HP.class_ "tt-label-full" ] [ text (ms fullTxt) ]
    , H.span_ [ HP.class_ "tt-label-compact", HP.aria_ "hidden" "true" ] [ text (ms compactTxt) ]
    ]

viewHeader :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewHeader msgs state =
    H.header_ [ HP.class_ "tt-header" ]
        [ H.div_ [ HP.class_ "tt-brand" ]
            [ H.h1_ [ HP.class_ "tt-title" ] [ text (ms msgs.appTitle) ]
            , H.p_ [ HP.class_ "tt-subtitle" ] [ text (ms msgs.appSubtitle) ]
            ]
        , H.div_ [ HP.class_ "tt-header-actions" ]
            ( [ H.div_ [ HP.class_ "tt-header-status-strip" ]
                    ( viewConnectionBadge msgs state.networkStatus state.connectionStatus
                    : viewSyncStatusIndicator msgs state
                    )
              ]
                <> headerPrimaryActions
                <> [ H.div_ [ HP.class_ "tt-overflow-wrap" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ (ms headerMenuBtnClass)
                                , HP.aria_ "label" (ms msgs.actionHeaderMenu)
                                , HP.title_ (ms msgs.actionHeaderMenu)
                                , HP.aria_ "expanded" (if state.headerMenuOpen then "true" else "false")
                                , HE.onClick ToggleHeaderMenu
                                ]
                                (viewAdaptiveLabel msgs.actionHeaderMenu msgs.actionHeaderMenuCompact)
                          ]
                            <> [ H.div_
                                    [ HP.class_ "tt-overflow-backdrop"
                                    , HE.onClick CloseOverflowMenus
                                    ]
                                    []
                               | state.headerMenuOpen
                               ]
                            <> [ H.div_ [ HP.class_ (ms headerMenuPanelClass) ]
                                    ( [ displaySettingsToggleBtn ]
                                        <> headerSecondaryActions
                                    )
                               ]
                        )
                   ]
            )
        ]
  where
    headerMenuBtnClass :: Text
    headerMenuBtnClass =
        if state.headerMenuOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"

    headerMenuPanelClass :: Text
    headerMenuPanelClass =
        if state.headerMenuOpen
            then "tt-overflow-panel tt-overflow-open"
            else "tt-overflow-panel"

    displaySettingsToggleBtn :: View () () ClientState ClientAction
    displaySettingsToggleBtn =
        let cls :: Text
            cls = if state.displaySettingsOpen
                then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "expanded" (if state.displaySettingsOpen then "true" else "false")
                , HE.onClick ToggleDisplaySettings
                ]
                [ text (ms msgs.actionDisplaySettings) ]

    headerPrimaryActions :: [View () () ClientState ClientAction]
    headerPrimaryActions = case state.authState of
        AuthAuthenticated{} -> [ sidebarToggleButton, createDocButton ]
        AuthOfflineCached{} -> [ sidebarToggleButton, createDocButton ]
        _                   -> []

    sidebarToggleButton :: View () () ClientState ClientAction
    sidebarToggleButton =
        let isExpanded :: Bool
            isExpanded = not state.displaySettings.sidebarCollapsed

            ariaLabelText :: Text
            ariaLabelText =
                if isExpanded
                    then msgs.editorToolsUi.actionCollapseSidebar
                    else msgs.editorToolsUi.actionExpandSidebar

            btnClass :: Text
            btnClass =
                if isExpanded
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-sidebar-toggle-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-sidebar-toggle-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.aria_ "label" (ms ariaLabelText)
                , HP.title_ (ms ariaLabelText)
                , HP.aria_ "expanded" (if isExpanded then "true" else "false")
                , HP.aria_ "controls" "tt-doc-sidebar"
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick ToggleDesktopSidebar
                ]
                [ text (ms msgs.editorToolsUi.actionSidebarShort) ]

    headerSecondaryActions :: [View () () ClientState ClientAction]
    headerSecondaryActions = case state.authState of
        AuthAuthenticated session ->
            workspaceHeaderSecondaryButtons session.user False
        AuthOfflineCached profile ->
            workspaceHeaderSecondaryButtons profile True
        AuthChecking ->
            [ reloadOnlyButton True ]
        AuthUnauthenticated form ->
            [ reloadOnlyButton form.isSubmitting ]

    createDocButton :: View () () ClientState ClientAction
    createDocButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-compact-icon-btn"
              , HP.aria_ "label" (ms createLabel)
              , HP.title_ (ms createLabel)
              , HE.onClick RequestCreateDocument
              ] <> disabledAttr isCreatingOrImporting
            )
            (viewAdaptiveLabel createLabel createCompactLabel)

    workspaceHeaderSecondaryButtons :: UserProfile -> Bool -> [View () () ClientState ClientAction]
    workspaceHeaderSecondaryButtons userProf isOfflineAuth =
        [ if isOfflineMode
            then H.span_
                [ HP.class_ "tt-user-pill"
                , HP.title_ (ms (toText userProf))
                ]
                [ text (ms (displayUserLabel userProf)) ]
            else H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-user-pill tt-user-pill-btn"
                , HP.title_ (ms (toText userProf <> " - " <> msgs.accountSettingsTitle))
                , HP.aria_ "expanded" (if state.accountSettings.accountModalOpen then "true" else "false")
                , HE.onClick ToggleAccountSettings
                ]
                [ text (ms (displayUserLabel userProf)) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if state.commandPaletteOpen && state.paletteMode == PaletteModeQuickSwitcher
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-quick-switcher-trigger-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-quick-switcher-trigger-btn"
                )
            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
            , HP.aria_ "expanded" (if state.commandPaletteOpen && state.paletteMode == PaletteModeQuickSwitcher then "true" else "false")
            , HE.onClick OpenQuickSwitcher
            ]
            [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if state.commandPaletteOpen && state.paletteMode == PaletteModeCommands
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-header-palette-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-header-palette-btn"
                )
            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenCommandPaletteAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
            , HP.aria_ "expanded" (if state.commandPaletteOpen && state.paletteMode == PaletteModeCommands then "true" else "false")
            , HE.onClick ToggleCommandPalette
            ]
            [ text (ms msgs.actionCommandPalette) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ (if state.extensionsPanelOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact")
            , HP.aria_ "expanded" (if state.extensionsPanelOpen then "true" else "false")
            , HE.onClick ToggleExtensionsPanel
            ]
            [ text (ms msgs.actionExtensionsToggle) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ (if state.shortcutsModalOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact")
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionShortcutsHelp ScShortcutsHelp))
            , HP.aria_ "expanded" (if state.shortcutsModalOpen then "true" else "false")
            , HE.onClick ToggleShortcutsModal
            ]
            [ text (ms msgs.actionShortcutsHelp) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick RequestImportDocument
              ] <> disabledAttr isCreatingOrImporting
            )
            [ text (ms importLabel) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick RefreshAll
              ] <> disabledAttr isRefreshing
            )
            [ text (ms msgs.actionReload) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick RequestLogout
              ]
                <> [ HP.title_ (ms msgs.tooltipLogoutOfflineLocal) | isOfflineMode ]
                <> disabledAttr state.isLoggingOut
            )
            [ text (ms logoutLabel) ]
        ]
      where
        isOfflineMode :: Bool
        isOfflineMode = isOfflineAuth || state.networkStatus == NetworkOffline

    reloadOnlyButton :: Bool -> View () () ClientState ClientAction
    reloadOnlyButton isDisabled =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick RefreshAll
              ] <> disabledAttr isDisabled
            )
            [ text (ms msgs.actionReload) ]

    createLabel :: Text
    createLabel =
        if state.isCreatingDocument
            then msgs.actionCreating
            else msgs.actionNewDocument

    createCompactLabel :: Text
    createCompactLabel =
        if state.isCreatingDocument
            then msgs.actionCreatingCompact
            else msgs.actionNewDocumentCompact

    importLabel :: Text
    importLabel =
        if state.isImportingDocument
            then msgs.actionImporting
            else msgs.actionImport

    logoutLabel :: Text
    logoutLabel =
        if state.isLoggingOut
            then msgs.actionLoggingOut
            else msgs.actionLogout

    isCreatingOrImporting :: Bool
    isCreatingOrImporting = state.isCreatingDocument || state.isImportingDocument || isJust state.duplicatingDocId || state.isLoggingOut

    isRefreshing :: Bool
    isRefreshing = state.isLoadingDocuments || state.connectionStatus == ConnChecking || state.isLoggingOut

viewConnectionBadge ::
       UiMessages
    -> NetworkStatus
    -> ConnectionStatus
    -> View () () ClientState ClientAction
viewConnectionBadge msgs netStatus connStatus =
    let (badgeClass, labelText) = case netStatus of
            NetworkOffline -> ("tt-badge tt-badge-offline", msgs.statusOffline)
            NetworkOnline  -> case connStatus of
                ConnChecking -> ("tt-badge tt-badge-checking", msgs.statusChecking)
                ConnOnline   -> ("tt-badge tt-badge-online",   msgs.statusOnline)
                ConnError{}  -> ("tt-badge tt-badge-error",    msgs.statusError)
    in  H.span_
            [ HP.class_ badgeClass
            , HP.role_ "status"
            , HP.aria_ "label" (ms labelText)
            , HP.title_ (ms labelText)
            ]
            [ H.span_ [ HP.class_ "tt-badge-label" ] [ text (ms labelText) ] ]

viewSyncStatusIndicator :: UiMessages -> ClientState -> [View () () ClientState ClientAction]
viewSyncStatusIndicator msgs state = case state.authState of
    AuthAuthenticated{} -> renderStatus
    AuthOfflineCached{} -> renderStatus
    _                   -> []
  where
    renderStatus :: [View () () ClientState ClientAction]
    renderStatus = case computeSyncStatus state.syncingDocId state.pendingSaves state.syncConflicts of
        SyncIdle -> []
        SyncSyncing count ->
            [ H.span_ [ HP.class_ "tt-badge tt-badge-syncing", HP.role_ "status" ]
                [ text (ms (msgs.syncStatusSyncingPrefix <> Txt.pack (show count) <> msgs.documentsCountUnit)) ]
            ]
        SyncPending count ->
            [ H.span_ [ HP.class_ "tt-badge tt-badge-pending", HP.role_ "status" ]
                [ text (ms (msgs.syncStatusPendingPrefix <> Txt.pack (show count) <> msgs.documentsCountUnit)) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                  , HE.onClick TriggerSyncQueue
                  ] <> disabledAttr (isJust state.savingDocument || isJust state.syncingDocId)
                )
                [ text (ms msgs.actionSyncNow) ]
            ]
        SyncConflictDetected count ->
            [ H.span_ [ HP.class_ "tt-badge tt-badge-conflict", HP.role_ "alert" ]
                [ text (ms (msgs.syncStatusConflictPrefix <> Txt.pack (show count) <> msgs.documentsCountUnit)) ]
            ]
                <> if Map.null state.pendingSaves
                    then []
                    else
                        [ H.span_ [ HP.class_ "tt-badge tt-badge-pending", HP.role_ "status" ]
                            [ text (ms (msgs.syncStatusPendingPrefix <> Txt.pack (show (Map.size state.pendingSaves)) <> msgs.documentsCountUnit)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                              , HE.onClick TriggerSyncQueue
                              ] <> disabledAttr (isJust state.savingDocument || isJust state.syncingDocId)
                            )
                            [ text (ms msgs.actionSyncNow) ]
                        ]

viewNotifications :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewNotifications msgs state =
    H.div_ [ HP.class_ "tt-notifications" ]
        ( [ if isJust state.conflictMerge
                then H.div_ [ HP.class_ "tt-slot-empty" ] []
                else viewErrorBanner msgs state.lastError
          , viewOfflineCacheBanner msgs state
          ]
            <> case state.authState of
                AuthAuthenticated{} ->
                    map (viewOrphanedDraftBanner msgs state) (Map.elems state.orphanedDrafts)
                        <> map (viewSyncConflictBanner msgs state) (Map.elems state.syncConflicts)
                AuthOfflineCached{} ->
                    map (viewOrphanedDraftBanner msgs state) (Map.elems state.orphanedDrafts)
                        <> map (viewSyncConflictBanner msgs state) (Map.elems state.syncConflicts)
                _ -> []
        )

viewOfflineCacheBanner :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewOfflineCacheBanner msgs state
    | state.isServingOfflineCache =
        H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
            [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.offlineCacheBanner) ] ]
    | otherwise =
        H.div_ [ HP.class_ "tt-slot-empty" ] []

viewSyncConflictBanner ::
       UiMessages
    -> ClientState
    -> SyncConflict
    -> View () () ClientState ClientAction
viewSyncConflictBanner msgs state conflict =
    H.div_ [ HP.class_ "tt-banner tt-banner-warn tt-conflict-banner", HP.role_ "alert" ]
        [ H.span_ [ HP.class_ "tt-banner-text" ]
            [ text (ms (msgs.conflictBannerPrefix <> displayTitle msgs conflict.localSave.title)) ]
        , H.span_ [ HP.class_ "tt-conflict-meta" ]
            [ text (ms (conflict.reason <> " (base r" <> toText conflict.localSave.baseRevision <> ")")) ]
        , H.div_ [ HP.class_ "tt-banner-actions" ]
            ( [ H.button_
                  ( [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                    , HE.onClick (OpenConflictMerge conflict.docId)
                    ] <> disabledAttr (state.networkStatus == NetworkOffline || isJust state.conflictMerge)
                  )
                  [ text (ms msgs.actionOpenConflictMerge) ]
              | isMergeableConflict conflict
              ]
                <> [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                          , HE.onClick (RecoverConflictAsNewDocument conflict.docId)
                          ] <> disabledAttr (state.networkStatus == NetworkOffline || state.isCreatingDocument || state.isImportingDocument)
                        )
                        [ text (ms msgs.actionRecoverConflictAsNew) ]
                   ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                        , HE.onClick (ApplyConflictLocalCopy conflict.docId)
                        ]
                        [ text (ms msgs.actionApplyConflictLocal) ]
                   | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash
                   ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , HE.onClick (DismissSyncConflict conflict.docId)
                        ]
                        [ text (ms msgs.actionDismissConflict) ]
                   ]
            )
        ]

viewOrphanedDraftBanner ::
       UiMessages
    -> ClientState
    -> StoredDraft
    -> View () () ClientState ClientAction
viewOrphanedDraftBanner msgs state sd =
    let titleLabel :: Text
        titleLabel =
            if Txt.null (Txt.strip sd.titleInput)
                then msgs.untitledDocument
                else sd.titleInput
    in  H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "alert" ]
            [ H.span_ [ HP.class_ "tt-banner-text" ]
                [ text (ms (msgs.draftOrphanedBanner <> " (" <> titleLabel <> ")")) ]
            , H.div_ [ HP.class_ "tt-banner-actions" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                      , HE.onClick (RecoverOrphanedDraft sd.docId)
                      ] <> disabledAttr (state.networkStatus == NetworkOffline || state.isCreatingDocument || state.isImportingDocument || isNothing (currentAuthSession state))
                    )
                    [ text (ms msgs.actionRecoverOrphanDraft) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , HE.onClick (DiscardOrphanedDraft sd.docId)
                    ]
                    [ text (ms msgs.actionDiscardDraft) ]
                ]
            ]

viewErrorBanner :: UiMessages -> Maybe Text -> View () () ClientState ClientAction
viewErrorBanner _ Nothing = H.div_ [ HP.class_ "tt-slot-empty" ] []
viewErrorBanner msgs (Just errText) =
    H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ]
        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errText) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-ghost"
            , HE.onClick DismissError
            ]
            [ text (ms msgs.actionDismissError) ]
        ]

viewNoticeToast :: UiMessages -> Maybe StatusNotice -> View () () ClientState ClientAction
viewNoticeToast msgs mNotice =
    H.div_
        [ HP.class_ "tt-toast-region"
        , HP.aria_ "live" "polite"
        , HP.aria_ "atomic" "true"
        ]
        (case mNotice of
            Nothing     -> []
            Just notice ->
                let isSticky :: Bool
                    isSticky = notice.persistence == NoticeSticky

                    toastClass :: Text
                    toastClass =
                        if isSticky
                            then "tt-toast tt-toast-sticky"
                            else "tt-toast tt-toast-auto"

                    persistenceAttr :: MisoString
                    persistenceAttr =
                        if isSticky then "sticky" else "auto"
                in  [ H.div_
                        [ HP.class_ (ms toastClass)
                        , HP.role_ "status"
                        , textProp "data-toast-persistence" persistenceAttr
                        , textProp "data-toast-seq" (ms (Txt.pack (show notice.noticeSeq)))
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick DismissNotice
                        ]
                        [ H.span_ [ HP.class_ "tt-toast-text" ] [ text (ms notice.message) ]
                        -- Click/Enter/Space on the close button bubbles to the parent .tt-toast
                        -- onClick handler so DismissNotice is dispatched exactly once.
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-toast-close"
                            , HP.aria_ "label" (ms msgs.actionDismissNotice)
                            , HP.title_ (ms msgs.actionDismissNotice)
                            , textProp "data-toast-close" "true"
                            , textProp "data-keep-editor-focus" "true"
                            ]
                            [ text "×" ]
                        ]
                    ]
        )

viewListPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewListPane msgs state =
    H.aside_ [ HP.id_ "tt-doc-sidebar", HP.class_ "tt-sidebar" ]
        [ viewStatusTabs msgs state.filterState.status
        , viewListFilters msgs state
        , H.div_ [ HP.class_ "tt-section-header tt-list-header" ]
            [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms headingText) ]
            , H.div_ [ HP.class_ "tt-list-header-right" ]
                ( [ H.span_ [ HP.class_ "tt-count" ]
                        [ text (ms (Txt.pack (show state.totalDocuments) <> msgs.documentsCountUnit)) ]
                  ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                              , HE.onClick RequestBulkExport
                              ] <> disabledAttr (state.isBulkExporting || state.isLoggingOut)
                            )
                            [ text (ms bulkExportBtnLabel) ]
                       | state.filterState.status /= StatusTrashed
                       ]
                    <> [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-list-backup-zip-btn"
                              , HP.aria_ "label" (ms msgs.backupZipUi.actionOpenBackupZipModalAria)
                              , HP.title_ (ms msgs.backupZipUi.actionOpenBackupZipModalAria)
                              , HE.onClick OpenBackupZipModal
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms msgs.backupZipUi.actionOpenBackupZipModal) ]
                       | state.filterState.status /= StatusTrashed
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-list-quick-switcher-btn"
                            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
                            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
                            , HE.onClick OpenQuickSwitcher
                            ]
                            [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
                       ]
                    <> [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                            , HE.onClick CancelBulkExport
                            ]
                            [ text (ms msgs.actionCancel) ]
                       | state.isBulkExporting
                       ]
                )
            ]
        , if state.filterState.status == StatusTrashed
            && not (null state.documentSummaries)
            && isJust (currentAuthSession state)
            && state.networkStatus == NetworkOnline
            then
                let hasTrashFilter :: Bool
                    hasTrashFilter = hasActiveFilters state.filterState

                    restoreBtnLabel :: Text
                    restoreBtnLabel =
                        if hasTrashFilter
                            then msgs.actionRestoreFilteredTrash
                            else msgs.actionRestoreAllTrash

                    emptyBtnLabel :: Text
                    emptyBtnLabel =
                        if hasTrashFilter
                            then msgs.actionEmptyFilteredTrash
                            else msgs.actionEmptyTrash
                in  H.div_ [ HP.class_ "tt-trash-bulk-bar" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                  , HE.onClick RequestRestoreAllTrash
                                  ] <> disabledAttr state.isBulkTrashMutating
                                )
                                [ text (ms restoreBtnLabel) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs"
                                  , HE.onClick RequestEmptyTrash
                                  ] <> disabledAttr state.isBulkTrashMutating
                                )
                                [ text (ms emptyBtnLabel) ]
                          ]
                            <> ( if state.isBulkTrashMutating
                                    then
                                        [ H.span_ [ HP.class_ "tt-count" ]
                                            [ text (ms (Txt.pack (show doneCnt) <> " / " <> Txt.pack (show totalCnt) <> msgs.documentsCountUnit)) ]
                                        | Just (doneCnt, totalCnt) <- [state.bulkTrashProgress]
                                        , totalCnt > 0
                                        ]
                                            <> [ H.button_
                                                    [ HP.type_ "button"
                                                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                                    , HE.onClick CancelBulkTrash
                                                    ]
                                                    [ text (ms msgs.actionCancelBulkTrash) ]
                                               ]
                                    else []
                               )
                        )
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        , viewDocumentListBody msgs state
        ]
  where
    headingText :: Text
    headingText = case state.filterState.status of
        StatusTrashed -> msgs.tabTrashDocuments
        _             -> msgs.documentsHeading

    bulkExportBtnLabel :: Text
    bulkExportBtnLabel
        | not state.isBulkExporting = msgs.actionBulkExport
        | Just (done, total) <- state.bulkExportProgress, total > 0 =
            msgs.actionBulkExporting <> " (" <> Txt.pack (show done) <> "/" <> Txt.pack (show total) <> ")"
        | otherwise = msgs.actionBulkExporting

viewStatusTabs :: UiMessages -> DocumentStatusFilter -> View () () ClientState ClientAction
viewStatusTabs msgs currentStatus =
    H.div_ [ HP.class_ "tt-segmented", HP.role_ "tablist" ]
        [ tabButton StatusActive  msgs.tabActiveDocuments
        , tabButton StatusTrashed msgs.tabTrashDocuments
        ]
  where
    tabButton :: DocumentStatusFilter -> Text -> View () () ClientState ClientAction
    tabButton target labelText =
        let isActive :: Bool
            isActive = currentStatus == target

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.role_ "tab"
                , HP.aria_ "selected" (if isActive then "true" else "false")
                , HE.onClick (RequestStatusFilter target)
                ]
                [ text (ms labelText) ]

viewListFilters :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewListFilters msgs state =
    H.div_ [ HP.class_ (ms filtersClass) ]
        [ H.form_ [ HP.class_ "tt-search-form", HE.onSubmit SubmitListSearch ]
            ( [ H.input_
                    [ HP.type_ "search"
                    , HP.class_ "tt-input tt-search-input"
                    , HP.value_ (ms flt.searchInput)
                    , HP.placeholder_ (ms msgs.listSearchPlaceholder)
                    , HP.aria_ "label" (ms msgs.listSearchPlaceholder)
                    , HE.onInput (UpdateListSearchInput . toTextFromMiso)
                    ]
              , H.button_
                    [ HP.type_ "submit"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-search-submit-btn"
                    ]
                    [ text (ms msgs.actionSearchRun) ]
              ]
                <> [ viewFilterToggleBtn | narrowCompact ]
            )
        , if filtersExpanded
            then H.div_ [ HP.id_ "tt-list-filter-details", HP.class_ "tt-filter-details" ]
                [ H.div_ [ HP.class_ "tt-filter-selects" ]
                    [ H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms folderSelectValue)
                        , HP.aria_ "label" (ms msgs.filterFolderLabel)
                        , HE.onChange (onFolderFilterChange . toTextFromMiso)
                        ]
                        ( H.option_
                            [ HP.value_ ""
                            , HP.selected_ (flt.folderSelection == FolderSelectAll)
                            ]
                            [ text (ms msgs.filterAllFolders) ]
                        : H.option_
                            [ HP.value_ (ms rootFolderOptionValue)
                            , HP.selected_ (flt.folderSelection == FolderSelectRoot)
                            ]
                            [ text (ms msgs.organizeUi.filterRootUnfoldered) ]
                        : map folderOption folderChoices
                        )
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (maybe "" toText flt.selectedTag))
                        , HP.aria_ "label" (ms msgs.filterTagLabel)
                        , HE.onChange (onTagFilterChange . toTextFromMiso)
                        ]
                        ( H.option_
                            [ HP.value_ ""
                            , HP.selected_ (isNothing flt.selectedTag)
                            ]
                            [ text (ms msgs.filterAllTags) ]
                        : map tagOption tagChoices
                        )
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (toText flt.sortOrder))
                        , HP.aria_ "label" (ms msgs.filterSortLabel)
                        , HE.onChange (onSortOrderChange . toTextFromMiso)
                        ]
                        (map sortOption allSortOrders)
                    ]
                , viewFolderTree
                ]
            else H.div_ [ HP.id_ "tt-list-filter-details", HP.class_ "tt-slot-empty" ] []
        , viewFilterSubRow
        ]
  where
    flt :: FilterState
    flt = state.filterState

    -- 有効な FolderPath は正規化により先頭末尾スラッシュ除去・空セグメント拒否となるため、
    -- "/" はいかなるユーザーフォルダとも衝突しない「未分類 (ルート)」専用センチネル値として安全。
    rootFolderOptionValue :: Text
    rootFolderOptionValue = "/"

    selectedFolderMay :: Maybe FolderPath
    selectedFolderMay = selectedFolderPath flt

    folderSelectValue :: Text
    folderSelectValue = case flt.folderSelection of
        FolderSelectAll     -> ""
        FolderSelectRoot    -> rootFolderOptionValue
        FolderSelectPath fp -> toText fp

    narrowCompact :: Bool
    narrowCompact = isNarrowCompactActive state

    filtersExpanded :: Bool
    filtersExpanded = isListFiltersExpanded state

    detailFilterCount :: Int
    detailFilterCount = activeDetailFilterCount flt

    filtersClass :: Text
    filtersClass =
        if filtersExpanded
            then "tt-filters"
            else "tt-filters tt-filters-collapsed"

    viewFilterToggleBtn :: View () () ClientState ClientAction
    viewFilterToggleBtn =
        let toggleClass :: Text
            toggleClass =
                "tt-btn tt-btn-secondary tt-btn-compact tt-filter-toggle-btn"
                    <> if detailFilterCount > 0 then " tt-filter-toggle-active" else ""

            baseAriaLabel :: Text
            baseAriaLabel =
                if filtersExpanded
                    then msgs.actionCollapseListFiltersAria
                    else msgs.actionExpandListFiltersAria

            ariaLabel :: Text
            ariaLabel
                | detailFilterCount > 0 =
                    baseAriaLabel <> "（" <> Txt.pack (show detailFilterCount) <> msgs.filterActiveCountSuffix <> "）"
                | otherwise = baseAriaLabel

            chevron :: Text
            chevron = if filtersExpanded then "▾" else "▸"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms toggleClass)
                , HP.aria_ "expanded" (if filtersExpanded then "true" else "false")
                , HP.aria_ "controls" "tt-list-filter-details"
                , HP.aria_ "label" (ms ariaLabel)
                , HP.title_ (ms ariaLabel)
                , HE.onClick ToggleListFilters
                ]
                ( [ H.span_ [ HP.class_ "tt-filter-toggle-label" ] [ text (ms msgs.actionToggleListFilters) ] ]
                    <> [ H.span_ [ HP.class_ "tt-filter-active-badge" ]
                            [ text (ms (Txt.pack (show detailFilterCount))) ]
                       | detailFilterCount > 0
                       ]
                    <> [ H.span_ [ HP.class_ "tt-filter-toggle-chevron", HP.aria_ "hidden" "true" ]
                            [ text (ms chevron) ]
                       ]
                )

    viewFolderTree :: View () () ClientState ClientAction
    viewFolderTree =
        let oUi :: OrganizeUiMessages
            oUi = msgs.organizeUi

            treeRoots :: [FolderTreeNode]
            treeRoots = buildFolderTreeWithSelected selectedFolderMay state.folderCountsResponse

            rows :: [FolderTreeRow]
            rows = flattenVisibleFolderTree state.collapsedFolders treeRoots

            renderStaticRow :: FolderSelection -> Bool -> Text -> Int -> View () () ClientState ClientAction
            renderStaticRow sel isAct labelTxt cnt =
                H.li_
                    [ HP.class_ "tt-folder-tree-item"
                    , HP.role_ "treeitem"
                    , HP.aria_ "selected" (if isAct then "true" else "false")
                    , HP.aria_ "level" "1"
                    ]
                    [ H.div_ [ HP.class_ "tt-folder-tree-row tt-folder-tree-depth-0" ]
                        [ H.span_ [ HP.class_ "tt-folder-tree-spacer", HP.aria_ "hidden" "true" ] []
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (if isAct then "tt-folder-tree-btn tt-folder-tree-btn-active" else "tt-folder-tree-btn")
                              , HE.onClick (SelectFilterFolder sel)
                              ]
                                <> [ HP.aria_ "current" "true" | isAct ]
                            )
                            [ H.span_ [ HP.class_ "tt-folder-tree-label" ] [ text (ms labelTxt) ]
                            , H.span_ [ HP.class_ "tt-folder-tree-count" ] [ text (ms (Txt.pack (show cnt))) ]
                            ]
                        ]
                    ]

            renderFolderRow :: FolderTreeRow -> View () () ClientState ClientAction
            renderFolderRow row =
                let isAct :: Bool
                    isAct = flt.folderSelection == FolderSelectPath row.path

                    shownCount :: Int
                    shownCount =
                        if flt.includeSubfolders
                            then row.subtreeCount
                            else row.directCount

                    clampedDepth :: Int
                    clampedDepth = max 0 (min 7 row.depth)

                    rowClass :: Text
                    rowClass = "tt-folder-tree-row tt-folder-tree-depth-" <> Txt.pack (show clampedDepth)

                    tooltipText :: Text
                    tooltipText =
                        toText row.path
                            <> " ("
                            <> oUi.folderTreeDirectSuffix <> ": " <> Txt.pack (show row.directCount)
                            <> " / "
                            <> oUi.folderTreeTotalSuffix <> ": " <> Txt.pack (show row.subtreeCount)
                            <> ")"

                    toggleAria :: Text
                    toggleAria =
                        (if row.isExpanded then oUi.folderTreeCollapseAria else oUi.folderTreeExpandAria)
                            <> toText row.path

                    toggleEl :: View () () ClientState ClientAction
                    toggleEl
                        | row.hasChildren =
                            H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-folder-tree-toggle"
                                , HP.aria_ "expanded" (if row.isExpanded then "true" else "false")
                                , HP.aria_ "label" (ms toggleAria)
                                , HP.title_ (ms toggleAria)
                                , HE.onClick (ToggleFolderTreeExpand row.path)
                                ]
                                [ text (if row.isExpanded then "▾" else "▸") ]
                        | otherwise =
                            H.span_ [ HP.class_ "tt-folder-tree-spacer", HP.aria_ "hidden" "true" ] []
                in  H.li_
                        ( [ HP.class_ "tt-folder-tree-item"
                          , HP.role_ "treeitem"
                          , HP.aria_ "selected" (if isAct then "true" else "false")
                          , HP.aria_ "level" (ms (Txt.pack (show (row.depth + 1))))
                          ]
                            <> [ HP.aria_ "expanded" (if row.isExpanded then "true" else "false") | row.hasChildren ]
                        )
                        [ H.div_
                            [ HP.class_ (ms rowClass)
                            , textProp "data-folder-depth" (ms (Txt.pack (show row.depth)))
                            ]
                            [ toggleEl
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (if isAct then "tt-folder-tree-btn tt-folder-tree-btn-active" else "tt-folder-tree-btn")
                                  , HP.title_ (ms tooltipText)
                                  , textProp "data-folder-path" (ms (toText row.path))
                                  , HE.onClick (SelectFilterFolder (FolderSelectPath row.path))
                                  ]
                                    <> [ HP.aria_ "current" "true" | isAct ]
                                )
                                [ H.span_ [ HP.class_ "tt-folder-tree-label" ] [ text (ms row.segmentName) ]
                                , H.span_ [ HP.class_ "tt-folder-tree-count" ] [ text (ms (Txt.pack (show shownCount))) ]
                                ]
                            ]
                        ]
        in  H.ul_
                [ HP.class_ "tt-folder-tree"
                , HP.role_ "tree"
                , HP.aria_ "label" (ms oUi.folderTreeAriaLabel)
                ]
                ( renderStaticRow FolderSelectAll (flt.folderSelection == FolderSelectAll) oUi.folderTreeAllLabel state.folderCountsResponse.totalCount
                : renderStaticRow FolderSelectRoot (flt.folderSelection == FolderSelectRoot) oUi.filterRootUnfoldered state.folderCountsResponse.rootCount
                : map renderFolderRow rows
                )

    -- 絞り込み中のフォルダ・タグが候補一覧から消えた場合も現在の選択値を失わないよう選択肢へ含める
    folderChoices :: [FolderPath]
    folderChoices = case selectedFolderMay of
        Just fp | fp `notElem` state.availableFolders -> fp : state.availableFolders
        _                                             -> state.availableFolders

    tagChoices :: [Tag]
    tagChoices = case flt.selectedTag of
        Just t | t `notElem` state.availableTags -> t : state.availableTags
        _                                        -> state.availableTags

    folderOption :: FolderPath -> View () () ClientState ClientAction
    folderOption fp =
        let txt :: Text
            txt = toText fp
        in  H.option_
                [ HP.value_ (ms txt)
                , HP.selected_ (flt.folderSelection == FolderSelectPath fp)
                ]
                [ text (ms txt) ]

    tagOption :: Tag -> View () () ClientState ClientAction
    tagOption tag =
        let txt :: Text
            txt = toText tag
        in  H.option_
                [ HP.value_ (ms txt)
                , HP.selected_ (flt.selectedTag == Just tag)
                ]
                [ text (ms ("#" <> txt)) ]

    onFolderFilterChange :: Text -> ClientAction
    onFolderFilterChange raw
        | Txt.null raw                  = SelectFilterFolder FolderSelectAll
        | raw == rootFolderOptionValue  = SelectFilterFolder FolderSelectRoot
        | otherwise                     = SelectFilterFolder (either (const FolderSelectAll) FolderSelectPath (mkFolderPath raw))

    onTagFilterChange :: Text -> ClientAction
    onTagFilterChange raw =
        SelectFilterTag (either (const Nothing) Just (mkTag raw))

    allSortOrders :: [DocumentSortOrder]
    allSortOrders =
        [ SortUpdatedDesc
        , SortUpdatedAsc
        , SortCreatedDesc
        , SortCreatedAsc
        , SortTitleAsc
        , SortTitleDesc
        ]

    sortLabel :: DocumentSortOrder -> Text
    sortLabel SortUpdatedDesc = msgs.sortUpdatedDesc
    sortLabel SortUpdatedAsc  = msgs.sortUpdatedAsc
    sortLabel SortCreatedDesc = msgs.sortCreatedDesc
    sortLabel SortCreatedAsc  = msgs.sortCreatedAsc
    sortLabel SortTitleAsc    = msgs.sortTitleAsc
    sortLabel SortTitleDesc   = msgs.sortTitleDesc

    sortOption :: DocumentSortOrder -> View () () ClientState ClientAction
    sortOption s =
        H.option_
            [ HP.value_ (ms (toText s))
            , HP.selected_ (flt.sortOrder == s)
            ]
            [ text (ms (sortLabel s)) ]

    onSortOrderChange :: Text -> ClientAction
    onSortOrderChange raw =
        SelectSortOrder (fromRight defaultDocumentSortOrder (parseDocumentSortOrder raw))

    viewFilterSubRow :: View () () ClientState ClientAction
    viewFilterSubRow
        | isJust selectedFolderMay || hasActiveFilters flt =
            H.div_ [ HP.class_ "tt-filter-subrow" ]
                [ if isJust selectedFolderMay
                    then H.label_ [ HP.class_ "tt-checkbox-label" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ flt.includeSubfolders
                            , HE.onChecked (\ (Checked b) -> ToggleIncludeSubfolders b)
                            ]
                        , text (ms msgs.filterIncludeSubfolders)
                        ]
                    else H.span_ [] []
                , if hasActiveFilters flt
                    then H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , HE.onClick ClearFilters
                        ]
                        [ text (ms msgs.actionClearFilters) ]
                    else H.span_ [] []
                ]
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

viewDocumentListBody :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewDocumentListBody msgs state
    | state.isLoadingDocuments && null state.documentSummaries =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.loadingDocuments) ]
    | null state.documentSummaries =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms emptyMessage) ]
    | otherwise =
        let loadedCount :: Int
            loadedCount = length state.documentSummaries

            localCount :: Int
            localCount = length (filter (isLocalDocumentId . (.id)) state.documentSummaries)

            serverTotal :: Int
            serverTotal = max 0 (state.totalDocuments - localCount)

            hasMore :: Bool
            hasMore =
                not state.isServingOfflineCache
                    && loadedCount < state.totalDocuments
                    && state.serverListOffset < serverTotal

            loadMoreLabel :: Text
            loadMoreLabel =
                if state.isLoadingMoreDocuments
                    then msgs.actionLoadingMoreDocuments
                    else msgs.actionLoadMoreDocuments
        in  H.div_ [ HP.class_ "tt-doc-list-wrap" ]
                [ H.ul_ [ HP.class_ "tt-doc-list" ]
                    (map (viewDocumentRow msgs state) state.documentSummaries)
                , if hasMore
                    then H.div_ [ HP.class_ "tt-list-pagination" ]
                        [ H.span_ [ HP.class_ "tt-list-page-meta" ]
                            [ text (ms (Txt.pack (show loadedCount) <> " / " <> Txt.pack (show state.totalDocuments) <> msgs.documentsCountUnit)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                              , HE.onClick LoadMoreDocuments
                              ] <> disabledAttr (state.isLoadingMoreDocuments || state.isLoadingDocuments || state.networkStatus == NetworkOffline)
                            )
                            [ text (ms loadMoreLabel) ]
                        ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]
  where
    emptyMessage :: Text
    emptyMessage
        | hasActiveFilters state.filterState         = msgs.emptyFilteredDocuments
        | state.filterState.status == StatusTrashed  = msgs.emptyTrashDocuments
        | otherwise                                  = msgs.emptyDocuments

viewDocumentRow :: UiMessages -> ClientState -> DocumentSummary -> View () () ClientState ClientAction
viewDocumentRow msgs state summary =
    H.li_ [ HP.class_ (ms rowClass) ]
        [ rowTrigger
        , if isSummaryTrashed summary
            then viewTrashQuickActions msgs state summary.id
            else viewActiveRowQuickActions msgs state summary
        ]
  where
    rowTrigger :: View () () ClientState ClientAction
    rowTrigger
        | isLocalDocumentId summary.id =
            -- オフライン未同期の仮 ID (local-*) はオンライン復帰時の正規 ID 昇格で失効するため、
            -- 昇格完了まではボタンを維持し、正規 ID 確定後に自動でディープリンク <a> へ切り替える。
            H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-doc-select-btn"
                  ]
                    <> currentAttrs
                    <> [ HE.onClick (RequestOpenDocument summary.id) ]
                )
                rowContent
        | otherwise =
            -- Miso 1.15 の diffProps は "draggable" in node のため DOM プロパティ代入を行う。
            -- 文字列 "false" は JS truthy 変換で draggable=true になるため必ず boolProp False を渡す。
            H.a_
                ( [ HP.href_ (ms (formatAppRoute state.appBasePath (RouteDocument summary.id)))
                  , HP.class_ "tt-doc-select-btn"
                  , boolProp "draggable" False
                  ]
                    <> currentAttrs
                    <> [ HE.onClick (RequestOpenDocument summary.id) ]
                )
                rowContent

    rowContent :: [View () () ClientState ClientAction]
    rowContent =
        [ H.div_ [ HP.class_ "tt-doc-title" ]
            [ text (ms (displayTitle msgs summary.title)) ]
        , H.div_ [ HP.class_ "tt-doc-meta" ]
            ( pinBadge
                <> [ H.span_ [ HP.class_ "tt-doc-format" ]
                        [ text (ms (formatDocumentFormat msgs summary.format)) ]
                   ]
                <> draftIndicator
                <> syncRowBadges
                <> folderBadge summary.folder
                <> [ H.span_ [ HP.class_ "tt-doc-updated" ]
                        [ text (ms (formatLocalTimestamp state.tzOffsetMinutes summary.updatedAt)) ]
                   ]
            )
        , viewRowTags summary
        ]

    currentAttrs :: [Attribute ClientState ClientAction]
    currentAttrs
        | isSelected = [ HP.aria_ "current" "page" ]
        | otherwise  = []

    isSelected :: Bool
    isSelected = fmap (.id) state.selectedDocument == Just summary.id

    pinBadge :: [View () () ClientState ClientAction]
    pinBadge
        | summary.isPinned =
            [ H.span_ [ HP.class_ "tt-doc-pin-badge" ] [ text (ms msgs.organizeUi.badgePinned) ] ]
        | otherwise = []

    hasStoredDraft :: Bool
    hasStoredDraft = Map.member summary.id state.storedDrafts

    draftIndicator :: [View () () ClientState ClientAction]
    draftIndicator
        | hasStoredDraft =
            [ H.span_ [ HP.class_ "tt-doc-draft-badge" ] [ text (ms msgs.badgeHasDraft) ] ]
        | otherwise = []

    syncRowBadges :: [View () () ClientState ClientAction]
    syncRowBadges =
        [ H.span_ [ HP.class_ "tt-doc-sync-badge" ]
            [ text (ms (if isLocalDocumentId summary.id then msgs.badgeLocalUnsynced else msgs.badgePendingSync)) ]
        | Map.member summary.id state.pendingSaves
        ] <>
        [ H.span_ [ HP.class_ "tt-doc-conflict-badge" ] [ text (ms msgs.badgeSyncConflict) ]
        | Map.member summary.id state.syncConflicts
        ]

    rowClass :: Text
    rowClass =
        "tt-doc-item"
            <> (if isSelected then " tt-doc-item-active" else "")
            <> (if summary.isPinned then " tt-doc-item-pinned" else "")

    folderBadge :: Maybe FolderPath -> [View () () ClientState ClientAction]
    folderBadge Nothing   = []
    folderBadge (Just fp) =
        [ H.span_ [ HP.class_ "tt-doc-folder" ] [ text (ms (toText fp)) ] ]

    viewRowTags :: DocumentSummary -> View () () ClientState ClientAction
    viewRowTags item = case tagSetToList item.tags of
        []   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
        tags -> H.div_ [ HP.class_ "tt-tag-chips" ]
            (map (\ t -> H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms ("#" <> toText t)) ]) tags)

viewActiveRowQuickActions :: UiMessages -> ClientState -> DocumentSummary -> View () () ClientState ClientAction
viewActiveRowQuickActions msgs state summary =
    let oUi :: OrganizeUiMessages
        oUi = msgs.organizeUi

        isPinBusy :: Bool
        isPinBusy =
            Set.member summary.id state.pinningDocIds
                || fmap fst state.savingDocument == Just summary.id
                || state.restoringRevisionDoc == Just summary.id
                || isJust state.mutatingDocumentId
                || state.isBulkTrashMutating
                || state.syncingDocId == Just summary.id

        isDupBusy :: Bool
        isDupBusy =
            state.isCreatingDocument
                || state.isImportingDocument
                || isJust state.duplicatingDocId
                || isJust state.savingDocument
                || isJust state.restoringRevisionDoc
                || isJust state.mutatingDocumentId
                || state.isBulkTrashMutating

        pinClass :: Text
        pinClass =
            if summary.isPinned
                then "tt-btn tt-btn-secondary tt-btn-xs tt-doc-pin-btn tt-doc-pin-btn-active"
                else "tt-btn tt-btn-ghost tt-btn-xs tt-doc-pin-btn"

        pinLabel :: Text
        pinLabel =
            if summary.isPinned
                then oUi.actionUnpinRowShort
                else oUi.actionPinRowShort

        pinAria :: Text
        pinAria =
            if summary.isPinned
                then oUi.actionUnpinDocument
                else oUi.actionPinDocument

        dupLabel :: Text
        dupLabel =
            if state.duplicatingDocId == Just summary.id
                then oUi.actionDuplicating
                else oUi.actionDuplicateDocument
    in  H.div_ [ HP.class_ "tt-doc-row-actions tt-doc-row-actions-active" ]
            [ H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms pinClass)
                  , HP.aria_ "pressed" (if summary.isPinned then "true" else "false")
                  , HP.aria_ "label" (ms pinAria)
                  , HP.title_ (ms pinAria)
                  , HE.onClick (TogglePinDocument summary.id)
                  ] <> disabledAttr isPinBusy
                )
                [ text (ms pinLabel) ]
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-doc-dup-btn"
                  , HP.title_ (ms oUi.actionDuplicateDocument)
                  , HE.onClick (DuplicateDocument summary.id)
                  ] <> disabledAttr isDupBusy
                )
                [ text (ms dupLabel) ]
            ]

viewTrashQuickActions :: UiMessages -> ClientState -> DocumentId -> View () () ClientState ClientAction
viewTrashQuickActions msgs state docId =
    H.div_ [ HP.class_ "tt-doc-row-actions" ]
        [ H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
              , HE.onClick (RestoreDocument docId)
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text (ms msgs.actionRestore) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-danger tt-btn-xs"
              , HE.onClick (RequestPermanentDelete docId)
              ] <> disabledAttr (isBusy || isOfflineAuth)
            )
            [ text (ms msgs.actionPermanentDelete) ]
        ]
  where
    isBusy :: Bool
    isBusy = isJust state.mutatingDocumentId || state.isBulkTrashMutating

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline

viewEditorPane :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewEditorPane msgs state =
    H.main_ [ HP.class_ "tt-editor-pane" ]
        [ case state.selectedDocument of
            Nothing
                | isJust state.openingDocumentId ->
                    H.div_ [ HP.class_ "tt-editor-empty" ]
                        [ H.p_ [] [ text (ms msgs.loadingDocumentBody) ] ]
                | state.extensionsPanelOpen ->
                    viewExtensionsPanel msgs state True
                | otherwise ->
                    H.div_ [ HP.class_ "tt-editor-empty" ]
                        [ H.p_ [] [ text (ms msgs.emptyEditorPrompt) ]
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary"
                                  , HE.onClick RequestCreateDocument
                                  ] <> disabledAttr (state.isCreatingDocument || state.isImportingDocument)
                                )
                                [ text (ms msgs.actionNewDocument) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-empty-quick-switcher-btn"
                                , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
                                , HE.onClick OpenQuickSwitcher
                                ]
                                [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-empty-command-palette-btn"
                                , HP.aria_ "label" (ms msgs.paletteUi.actionOpenCommandPaletteAria)
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
                                , HE.onClick ToggleCommandPalette
                                ]
                                [ text (ms msgs.actionCommandPalette) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary"
                                , HE.onClick ToggleExtensionsPanel
                                ]
                                [ text (ms msgs.actionExtensionsToggle) ]
                            ]
                        ]
            Just doc ->
                viewActiveEditor msgs state doc
        ]

-- | Markdown 入力補助バーおよび開閉トグルを表示できる編集コンテキストか判定する。
canShowMarkdownHelper :: ClientState -> Bool -> Bool
canShowMarkdownHelper state readOnly =
    not readOnly
        && state.draft.format == FormatMarkdown
        && state.editorViewMode /= ModePreview
        && not state.revisionHistory.isHistoryOpen
        && not state.extensionsPanelOpen

-- | 下部固定ドックをソフトキーボード展開時の 1 行アクセサリバーへ集約できる編集コンテキストか判定する。
canUseKeyboardAccessoryBar :: ClientState -> Bool -> Bool
canUseKeyboardAccessoryBar state readOnly =
    isMobileBottomToolbarActive state
        && not readOnly
        && state.editorViewMode /= ModePreview
        && not state.revisionHistory.isHistoryOpen
        && not state.extensionsPanelOpen

viewActiveEditor :: UiMessages -> ClientState -> Document -> View () () ClientState ClientAction
viewActiveEditor msgs state doc
    | bottomMode =
        H.div_ [ HP.class_ (ms bottomShellClass) ]
            [ H.div_ [ HP.class_ "tt-editor-scroll" ]
                [ readOnlyBanner
                , viewDraftRecoveryBanner msgs state doc readOnly
                , viewTitleAndMetadata msgs state readOnly
                , searchPanelSlot
                , historyPanelSlot
                , extensionsPanelSlot
                , viewEditorWorkspace msgs state
                , viewEditorStatusBar msgs state readOnly
                ]
            , H.div_ [ HP.class_ (ms dockClass) ]
                [ mdHelperBarSlot
                , viewEditorToolbar msgs state doc
                ]
            , viewWritingStatsPopover msgs state
            ]
    | otherwise =
        H.div_ [ HP.class_ (ms shellClass) ]
            [ viewEditorToolbar msgs state doc
            , readOnlyBanner
            , viewDraftRecoveryBanner msgs state doc readOnly
            , viewTitleAndMetadata msgs state readOnly
            , searchPanelSlot
            , historyPanelSlot
            , extensionsPanelSlot
            , mdHelperBarSlot
            , viewEditorWorkspace msgs state
            , viewEditorStatusBar msgs state readOnly
            , viewWritingStatsPopover msgs state
            ]
  where
    readOnly :: Bool
    readOnly = isTrashed doc

    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    canShowMd :: Bool
    canShowMd = canShowMarkdownHelper state readOnly

    showMdHelper :: Bool
    showMdHelper = canShowMd && not state.displaySettings.mdHelperCollapsed

    shellClass :: Text
    shellClass
        | state.revisionHistory.isHistoryOpen = "tt-editor-shell tt-history-open"
        | state.extensionsPanelOpen           = "tt-editor-shell tt-extensions-open"
        | otherwise                           = "tt-editor-shell"

    bottomSideClass :: Text
    bottomSideClass = case state.displaySettings.mobileToolbarPosition of
        ToolbarBottomLeft -> "tt-editor-shell-bottom-left"
        _                 -> "tt-editor-shell-bottom-right"

    bottomShellClass :: Text
    bottomShellClass = Txt.unwords $
        [ shellClass
        , "tt-editor-shell-bottom"
        , bottomSideClass
        ]
            <> [ "tt-editor-shell-accessory-ready" | canUseKeyboardAccessoryBar state readOnly ]

    dockClass :: Text
    dockClass = Txt.unwords $
        [ "tt-editor-bottom-dock" ]
            <> [ "tt-editor-bottom-dock-has-md-helper" | showMdHelper ]
            <> [ "tt-editor-bottom-dock-md-collapsed" | canShowMd && state.displaySettings.mdHelperCollapsed ]

    readOnlyBanner :: View () () ClientState ClientAction
    readOnlyBanner
        | readOnly =
            H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                [ H.span_ [] [ text (ms msgs.trashReadOnlyBanner) ] ]
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

    searchPanelSlot :: View () () ClientState ClientAction
    searchPanelSlot
        | state.searchPanel.isOpen && state.editorViewMode /= ModePreview =
            viewSearchPanel msgs state.searchPanel readOnly
        | otherwise = H.div_ [ HP.class_ "tt-slot-empty" ] []

    historyPanelSlot :: View () () ClientState ClientAction
    historyPanelSlot
        | state.revisionHistory.isHistoryOpen = viewRevisionHistoryPanel msgs state doc readOnly
        | otherwise                           = H.div_ [ HP.class_ "tt-slot-empty" ] []

    extensionsPanelSlot :: View () () ClientState ClientAction
    extensionsPanelSlot
        | state.extensionsPanelOpen = viewExtensionsPanel msgs state readOnly
        | otherwise                 = H.div_ [ HP.class_ "tt-slot-empty" ] []

    mdHelperBarSlot :: View () () ClientState ClientAction
    mdHelperBarSlot
        | showMdHelper = viewMarkdownHelperBar msgs state.shortcutPlatform state.customShortcuts
        | otherwise    = H.div_ [ HP.class_ "tt-slot-empty" ] []

viewDraftRecoveryBanner ::
       UiMessages
    -> ClientState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewDraftRecoveryBanner msgs state doc readOnly =
    let isSaving :: Bool
        isSaving = isJust state.savingDocument
    in  case state.staleDraftPrompt of
            Just sd | sd.docId == doc.id ->
                H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ]
                        [ text (ms (if readOnly then msgs.draftTrashedBanner else msgs.draftStaleBanner)) ]
                    , H.div_ [ HP.class_ "tt-banner-actions" ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                  , HE.onClick ApplyStaleDraft
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionApplyDraft) ]
                          | not readOnly
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                      , HE.onClick DiscardCurrentDraft
                                      ] <> disabledAttr isSaving
                                    )
                                    [ text (ms msgs.actionDiscardDraft) ]
                               ]
                        )
                    ]
            _
                | not readOnly && state.restoredDraftDocId == Just doc.id ->
                    H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.draftRestoredBanner) ]
                        , H.div_ [ HP.class_ "tt-banner-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                  , HE.onClick DiscardCurrentDraft
                                  ] <> disabledAttr isSaving
                                )
                                [ text (ms msgs.actionDiscardDraft) ]
                            ]
                        ]
                | otherwise ->
                    H.div_ [ HP.class_ "tt-slot-empty" ] []

viewEditorToolbar :: UiMessages -> ClientState -> Document -> View () () ClientState ClientAction
viewEditorToolbar msgs state doc
    | bottomMode =
        H.div_ [ HP.class_ (ms toolbarClass) ]
            [ H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-nav" ]
                ( [ backToListButton
                  , toolbarOverflowWrap
                  ]
                    <> viewModeButtons
                )
            , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-thumb" ]
                ( mdHelperToggleButton
                    <> [ H.div_ [ HP.class_ "tt-undo-redo-pair" ]
                            [ undoButton
                            , redoButton
                            ]
                       , viewSaveOrTrashPrimaryActions
                       ]
                )
            ]
    | otherwise =
        H.div_ [ HP.class_ (ms toolbarClass) ]
            [ H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-primary" ]
                [ backToListButton
                , viewSaveOrTrashPrimaryActions
                ]
            , H.div_ [ HP.class_ "tt-toolbar-group tt-toolbar-group-secondary" ]
                ( viewModeButtons
                    <> [ undoButton
                       , redoButton
                       ]
                    <> mdHelperToggleButton
                    <> [ toolbarOverflowWrap ]
                )
            ]
  where
    bottomMode :: Bool
    bottomMode = isMobileBottomToolbarActive state

    backToListButton :: View () () ClientState ClientAction
    backToListButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"
            , HP.aria_ "label" (ms msgs.actionBackToList)
            , HP.title_ (ms msgs.actionBackToList)
            , HE.onClick ReturnToList
            ]
            (viewAdaptiveLabel msgs.actionBackToList msgs.actionBackToListCompact)

    undoButton :: View () () ClientState ClientAction
    undoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" (ms msgs.actionUndo)
              , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionUndo ScUndo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick EditorUndoClicked
              ] <> disabledAttr (readOnly || not state.canUndo)
            )
            (viewAdaptiveLabel msgs.actionUndo msgs.actionUndoCompact)

    redoButton :: View () () ClientState ClientAction
    redoButton =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-undo-redo-btn"
              , HP.aria_ "label" (ms msgs.actionRedo)
              , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionRedo ScRedo))
              , textProp "data-keep-editor-focus" "true"
              , HE.onClick EditorRedoClicked
              ] <> disabledAttr (readOnly || not state.canRedo)
            )
            (viewAdaptiveLabel msgs.actionRedo msgs.actionRedoCompact)

    toolbarOverflowWrap :: View () () ClientState ClientAction
    toolbarOverflowWrap =
        H.div_ [ HP.class_ "tt-overflow-wrap" ]
            ( [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms toolbarMenuBtnClass)
                    , HP.aria_ "label" (ms msgs.actionToolbarMore)
                    , HP.title_ (ms msgs.actionToolbarMore)
                    , HP.aria_ "expanded" (if state.toolbarMenuOpen then "true" else "false")
                    , HE.onClick ToggleToolbarMenu
                    ]
                    (viewAdaptiveLabel msgs.actionToolbarMore msgs.actionToolbarMoreCompact)
              ]
                <> [ H.div_
                        [ HP.class_ "tt-overflow-backdrop"
                        , HE.onClick CloseOverflowMenus
                        ]
                        []
                   | state.toolbarMenuOpen
                   ]
                <> [ H.div_ [ HP.class_ (ms toolbarMenuPanelClass) ]
                        ( [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms searchBtnClass)
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionSearchToggle ScFind))
                                  , HE.onClick (ToggleSearchPanel False)
                                  ] <> disabledAttr (state.editorViewMode == ModePreview)
                                )
                                [ text (ms msgs.actionSearchToggle) ]
                          ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms outlineBtnClass)
                                      , HP.aria_ "expanded" (if state.outlinePanelOpen then "true" else "false")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.editorToolsUi.actionToggleOutline ScToggleOutline))
                                      , textProp "data-keep-editor-focus" "true"
                                      , HE.onClick ToggleOutlinePanel
                                      ] <> disabledAttr (state.revisionHistory.isHistoryOpen || state.extensionsPanelOpen)
                                    )
                                    [ text (ms msgs.editorToolsUi.actionToggleOutline) ]
                               | state.draft.format == FormatMarkdown
                               ]
                            <> [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ (ms zenBtnClass)
                                      , HP.aria_ "pressed" (if state.zenModeActive then "true" else "false")
                                      , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.editorToolsUi.actionToggleZenModeTitle ScToggleZenMode))
                                      , textProp "data-keep-editor-focus" "true"
                                      , HE.onClick ToggleZenMode
                                      ] <> disabledAttr (state.revisionHistory.isHistoryOpen || state.extensionsPanelOpen)
                                    )
                                    [ text (ms msgs.editorToolsUi.actionToggleZenMode) ]
                               , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (ms metaBtnClass)
                                    , HE.onClick ToggleMetadataPanel
                                    ]
                                    [ text (ms msgs.actionMetadataToggle) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (if state.diffBeforeSave.diffModalOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-diff-before-save-btn")
                                  , HP.title_ (ms msgs.diffUi.actionOpenDiffBeforeSaveTitle)
                                  , HE.onClick OpenDiffBeforeSaveModal
                                  ] <> disabledAttr (readOnly || isBusy || not isDirty)
                                )
                                [ text (ms msgs.diffUi.actionOpenDiffBeforeSave) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (ms historyBtnClass)
                                  , HE.onClick ToggleRevisionHistory
                                  ] <> disabledAttr (isLocalDocumentId doc.id || isOfflineAuth)
                                )
                                [ text (ms msgs.actionHistoryToggle) ]
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ (ms extBtnClass)
                                , HE.onClick ToggleExtensionsPanel
                                ]
                                [ text (ms msgs.actionExtensionsToggle) ]
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
                                , HE.onClick ToggleCommandPalette
                                ]
                                [ text (ms msgs.actionCommandPalette) ]
                          ]
                            <> ( if state.draft.format == FormatMarkdown
                                     && state.editorViewMode /= ModePreview
                                     && not state.revisionHistory.isHistoryOpen
                                     && not state.extensionsPanelOpen
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-fold-all-btn"
                                             , HP.title_ (ms msgs.editorToolsUi.actionFoldAllTitle)
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick FoldAllEditor
                                             ]
                                             [ text (ms msgs.editorToolsUi.actionFoldAll) ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-unfold-all-btn"
                                             , HP.title_ (ms msgs.editorToolsUi.actionUnfoldAllTitle)
                                             , textProp "data-keep-editor-focus" "true"
                                             , HE.onClick UnfoldAllEditor
                                             ]
                                             [ text (ms msgs.editorToolsUi.actionUnfoldAll) ]
                                         ]
                                     else []
                               )
                            <> ( if not readOnly
                                     && state.draft.format == FormatPlainText
                                     && state.editorViewMode /= ModePreview
                                     && not state.revisionHistory.isHistoryOpen
                                     && not state.extensionsPanelOpen
                                     then
                                         [ H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.mdHelperRuby ScRuby))
                                             , HE.onClick (ApplyRubySnippet "｜" "《" "》")
                                             ]
                                             [ text (ms msgs.mdHelperRuby) ]
                                         , H.button_
                                             [ HP.type_ "button"
                                             , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                             , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.mdHelperBouten ScBouten))
                                             , HE.onClick (ToggleInlineFormat InlineFmtBouten)
                                             ]
                                             [ text (ms msgs.mdHelperBouten) ]
                                         ]
                                     else []
                               )
                            <> [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ (if state.macroUiState.macroRecording then "tt-btn tt-btn-danger-ghost tt-btn-compact" else "tt-btn tt-btn-secondary tt-btn-compact")
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts (if state.macroUiState.macroRecording then msgs.macroUi.actionStopRecord else msgs.macroUi.actionStartRecord) ScMacroToggleRecord))
                                  , HE.onClick ToggleMacroRecording
                                  ] <> disabledAttr (not state.macroUiState.macroRecording && (readOnly || isBusy || state.editorViewMode == ModePreview))
                                )
                                [ text (ms (if state.macroUiState.macroRecording then msgs.macroUi.actionStopRecord else msgs.macroUi.actionStartRecord)) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionPlayOnce ScMacroPlayOnce))
                                  , HE.onClick PlayActiveMacroOnce
                                  ] <> disabledAttr (readOnly || isBusy || state.editorViewMode == ModePreview || maybe True (null . (.steps)) (getActiveMacroSlot state.macroStore))
                                )
                                [ text (ms msgs.macroUi.actionPlayOnce) ]
                          , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                  , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionPlayRepeat ScMacroPlayRepeat))
                                  , HE.onClick (OpenMacroRepeatModal Nothing)
                                  ] <> disabledAttr (readOnly || isBusy || state.editorViewMode == ModePreview)
                                )
                                [ text (ms msgs.macroUi.actionPlayRepeat) ]
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.macroUi.actionOpenManager ScMacroManager))
                                , HE.onClick OpenMacroManagerModal
                                ]
                                [ text (ms msgs.macroUi.actionOpenManager) ]
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                , HE.onClick ExportCurrentDocument
                                ]
                                [ text (ms msgs.actionExport) ]
                          , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                , HE.onClick OpenExportModal
                                ]
                                [ text (ms msgs.actionExportConverted) ]
                          ]
                            <> ( if not readOnly
                                    then
                                        let oUi :: OrganizeUiMessages
                                            oUi = msgs.organizeUi

                                            pinBtnClass :: Text
                                            pinBtnClass =
                                                if doc.isPinned
                                                    then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active tt-toolbar-pin-btn"
                                                    else "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-pin-btn"

                                            pinBtnLabel :: Text
                                            pinBtnLabel =
                                                if doc.isPinned
                                                    then oUi.actionUnpinDocument
                                                    else oUi.actionPinDocument

                                            pinDisabled :: Bool
                                            pinDisabled =
                                                isBusy
                                                    || Set.member doc.id state.pinningDocIds
                                                    || state.isBulkTrashMutating

                                            dupDisabled :: Bool
                                            dupDisabled =
                                                isBusy
                                                    || state.isCreatingDocument
                                                    || state.isImportingDocument
                                                    || isJust state.duplicatingDocId
                                                    || state.isBulkTrashMutating

                                            dupBtnLabel :: Text
                                            dupBtnLabel =
                                                if state.duplicatingDocId == Just doc.id
                                                    then oUi.actionDuplicating
                                                    else oUi.actionDuplicateDocument
                                        in  [ H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ (ms pinBtnClass)
                                                  , HP.aria_ "pressed" (if doc.isPinned then "true" else "false")
                                                  , HE.onClick (TogglePinDocument doc.id)
                                                  ] <> disabledAttr pinDisabled
                                                )
                                                [ text (ms pinBtnLabel) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-dup-btn"
                                                  , HE.onClick (DuplicateDocument doc.id)
                                                  ] <> disabledAttr dupDisabled
                                                )
                                                [ text (ms dupBtnLabel) ]
                                            , H.button_
                                                ( [ HP.type_ "button"
                                                  , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-compact"
                                                  , HE.onClick (if isLocalDocumentId doc.id then RequestPermanentDelete doc.id else SoftDeleteDocument doc.id)
                                                  ] <> disabledAttr (isBusy || (isOfflineAuth && not (isLocalDocumentId doc.id)))
                                                )
                                                [ text (ms (if isLocalDocumentId doc.id then msgs.actionDeleteLocalDoc else msgs.actionMoveToTrash)) ]
                                            ]
                                    else []
                               )
                        )
                   ]
            )

    toolbarClass :: Text
    toolbarClass =
        if readOnly
            then "tt-editor-toolbar tt-editor-toolbar-readonly"
            else "tt-editor-toolbar"

    toolbarMenuBtnClass :: Text
    toolbarMenuBtnClass =
        if state.toolbarMenuOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"

    mdHelperToggleButton :: [View () () ClientState ClientAction]
    mdHelperToggleButton
        | canShowMarkdownHelper state readOnly =
            let isExpanded :: Bool
                isExpanded = not state.displaySettings.mdHelperCollapsed

                ariaLabelText :: Text
                ariaLabelText =
                    if isExpanded then msgs.actionHideMdHelper else msgs.actionShowMdHelper

                btnClass :: Text
                btnClass =
                    if isExpanded
                        then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn tt-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-md-helper-toggle-btn"
            in  [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms btnClass)
                    , HP.aria_ "label" (ms ariaLabelText)
                    , HP.title_ (ms ariaLabelText)
                    , HP.aria_ "expanded" (if isExpanded then "true" else "false")
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick ToggleMdHelperBar
                    ]
                    (viewAdaptiveLabel msgs.actionToggleMdHelper msgs.actionToggleMdHelperCompact)
                ]
        | otherwise = []

    toolbarMenuPanelClass :: Text
    toolbarMenuPanelClass =
        if state.toolbarMenuOpen
            then "tt-overflow-panel tt-overflow-open"
            else "tt-overflow-panel"

    readOnly :: Bool
    readOnly = isTrashed doc

    isDirty :: Bool
    isDirty = isCurrentDocumentDirty state

    isSaving :: Bool
    isSaving = isJust state.savingDocument || state.syncingDocId == Just doc.id

    isBusy :: Bool
    isBusy = isJust state.mutatingDocumentId || state.isBulkTrashMutating || isSaving

    isOfflineAuth :: Bool
    isOfflineAuth = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline

    searchBtnClass :: Text
    searchBtnClass =
        if state.searchPanel.isOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    outlineBtnClass :: Text
    outlineBtnClass =
        if state.outlinePanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-outline-toggle-btn"

    zenBtnClass :: Text
    zenBtnClass =
        if state.zenModeActive
            then "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-zen-toggle-btn"

    metaBtnClass :: Text
    metaBtnClass =
        if state.metadataPanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    historyBtnClass :: Text
    historyBtnClass =
        if state.revisionHistory.isHistoryOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    extBtnClass :: Text
    extBtnClass =
        if state.extensionsPanelOpen
            then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact"

    viewSaveOrTrashPrimaryActions :: View () () ClientState ClientAction
    viewSaveOrTrashPrimaryActions
        | readOnly =
            H.div_ [ HP.class_ "tt-toolbar-inline" ]
                [ H.span_
                    [ HP.class_ "tt-state-pill tt-state-readonly"
                    , HP.role_ "status"
                    , HP.aria_ "label" (ms msgs.stateReadOnlyLabel)
                    , HP.title_ (ms msgs.stateReadOnlyLabel)
                    ]
                    [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text (ms msgs.stateReadOnlyLabel) ] ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" (ms msgs.actionRestore)
                      , HP.title_ (ms msgs.actionRestore)
                      , HE.onClick (RestoreDocument doc.id)
                      ] <> disabledAttr (isBusy || isOfflineAuth)
                    )
                    (viewAdaptiveLabel msgs.actionRestore msgs.actionRestoreCompact)
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-danger tt-btn-compact tt-toolbar-action-btn"
                      , HP.aria_ "label" (ms msgs.actionPermanentDelete)
                      , HP.title_ (ms msgs.actionPermanentDelete)
                      , HE.onClick (RequestPermanentDelete doc.id)
                      ] <> disabledAttr (isBusy || isOfflineAuth)
                    )
                    (viewAdaptiveLabel msgs.actionPermanentDelete msgs.actionPermanentDeleteCompact)
                ]
        | otherwise =
            let saveLabel :: Text
                saveLabel = if isSaving then msgs.actionSaving else msgs.actionSave

                isJustSaved :: Bool
                isJustSaved = not isDirty && case state.statusNotice of
                    Just n  -> n.message == msgs.noticeSaved || n.message == msgs.noticeMergeSaved
                    Nothing -> False

                stateClass :: Text
                stateClass
                    | isDirty     = "tt-state-pill tt-state-unsaved"
                    | isJustSaved = "tt-state-pill tt-state-saved tt-state-saved-recent"
                    | otherwise   = "tt-state-pill tt-state-saved"

                stateLabel :: Text
                stateLabel =
                    if isDirty
                        then msgs.stateUnsavedLabel
                        else msgs.stateSavedLabel
            in  H.div_ [ HP.class_ "tt-toolbar-inline" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-save-btn"
                          , HP.aria_ "label" (ms saveLabel)
                          , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts saveLabel ScSave))
                          , textProp "data-keep-editor-focus" "true"
                          , HE.onClick SaveCurrentDocument
                          ] <> disabledAttr (isSaving || not isDirty)
                        )
                        [ text (ms saveLabel) ]
                    , H.span_
                        [ HP.class_ (ms stateClass)
                        , HP.role_ "status"
                        , HP.aria_ "label" (ms stateLabel)
                        , HP.title_ (ms stateLabel)
                        ]
                        [ H.span_ [ HP.class_ "tt-state-pill-text" ] [ text (ms stateLabel) ] ]
                    ]

    viewModeButtons :: [View () () ClientState ClientAction]
    viewModeButtons = case state.draft.format of
        FormatPlainText -> []
        FormatMarkdown  ->
            [ H.div_ [ HP.class_ "tt-mode-switch", HP.role_ "tablist" ]
                [ modeBtn ModeEdit    msgs.modeEditLabel    Nothing                      ""
                , modeBtn ModeSplit   msgs.modeSplitLabel   Nothing                      " tt-desktop-only"
                , modeBtn ModePreview msgs.modePreviewLabel (Just msgs.modePreviewCompact) ""
                ]
            ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms verticalToggleClass)
                        , HP.aria_ "label" (ms msgs.editorToolsUi.actionVerticalPreviewAria)
                        , HP.title_ (ms msgs.editorToolsUi.actionVerticalPreviewAria)
                        , HP.aria_ "pressed" (if isVerticalPreview then "true" else "false")
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (SetPreviewWritingDirection nextWritingDir)
                        ]
                        (viewAdaptiveLabel msgs.editorToolsUi.actionVerticalPreview msgs.editorToolsUi.actionVerticalPreviewCompact)
                   | state.editorViewMode /= ModeEdit
                   ]
                <> [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms scrollSyncToggleClass)
                          , HP.aria_ "label" (ms scrollSyncLabel)
                          , HP.title_ (ms scrollSyncLabel)
                          , HP.aria_ "pressed" (if syncEffectivelyActive then "true" else "false")
                          , textProp "data-keep-editor-focus" "true"
                          , HE.onClick (SetScrollSyncEnabled (not state.displaySettings.scrollSyncEnabled))
                          ] <> disabledAttr isVerticalPreview
                        )
                        [ text (ms msgs.editorToolsUi.actionScrollSyncShort) ]
                   | state.editorViewMode == ModeSplit
                   ]
      where
        isVerticalPreview :: Bool
        isVerticalPreview =
            state.displaySettings.previewWritingDirection == WritingVertical

        nextWritingDir :: PreviewWritingDirection
        nextWritingDir =
            if isVerticalPreview then WritingHorizontal else WritingVertical

        verticalToggleClass :: Text
        verticalToggleClass =
            if isVerticalPreview
                then "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-action-btn tt-vertical-preview-btn tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-toolbar-action-btn tt-vertical-preview-btn"

        syncEffectivelyActive :: Bool
        syncEffectivelyActive =
            state.displaySettings.scrollSyncEnabled && not isVerticalPreview

        scrollSyncLabel :: Text
        scrollSyncLabel =
            if isVerticalPreview
                then msgs.editorToolsUi.actionScrollSyncPausedVertical
                else msgs.editorToolsUi.actionScrollSyncAria

        scrollSyncToggleClass :: Text
        scrollSyncToggleClass =
            if syncEffectivelyActive
                then "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn tt-btn-active"
                else "tt-btn tt-btn-secondary tt-btn-compact tt-desktop-only tt-scroll-sync-btn"

    modeBtn :: EditorViewMode -> Text -> Maybe Text -> Text -> View () () ClientState ClientAction
    modeBtn mode labelText mCompactLabel extraClass =
        let activeClass :: Text
            activeClass = if state.editorViewMode == mode then " tt-mode-btn-active" else ""

            btnContent :: [View () () ClientState ClientAction]
            btnContent = case mCompactLabel of
                Nothing         -> [ text (ms labelText) ]
                Just compactTxt -> viewAdaptiveLabel labelText compactTxt
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms ("tt-mode-btn" <> activeClass <> extraClass))
                , HP.role_ "tab"
                , HP.aria_ "label" (ms labelText)
                , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts labelText ScTogglePreview))
                , HP.aria_ "selected" (if state.editorViewMode == mode then "true" else "false")
                , HE.onClick (SetEditorViewMode mode)
                ]
                btnContent

viewTitleAndMetadata :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewTitleAndMetadata msgs state readOnly =
    H.div_ [ HP.class_ "tt-doc-header-fields" ]
        [ H.input_
            [ HP.type_ "text"
            , HP.class_ "tt-title-input"
            , HP.value_ (ms state.draft.titleInput)
            , HP.placeholder_ (ms msgs.fieldTitlePlaceholder)
            , HP.aria_ "label" (ms msgs.fieldTitleLabel)
            , HP.readonly_ readOnly
            , HE.onInput (UpdateDraftTitle . toTextFromMiso)
            ]
        , if state.metadataPanelOpen
            then viewMetadataPanel msgs state readOnly
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]

viewMetadataPanel :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewMetadataPanel msgs state readOnly =
    let currentDraft :: EditorDraft
        currentDraft = state.draft

        folderSuggestions :: [FolderSuggestionItem]
        folderSuggestions =
            if readOnly
                then []
                else buildFolderSuggestionItems currentDraft.folderInput state.availableFolders

        tagSuggestions :: [TagSuggestionItem]
        tagSuggestions =
            if readOnly
                then []
                else buildTagSuggestionItems currentDraft.tagsInput state.availableTags
    in  H.div_ [ HP.class_ "tt-metadata-panel" ]
            [ H.div_ [ HP.class_ "tt-field" ]
                [ H.label_
                    [ HP.for_ "tt-meta-format-select"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldFormatLabel) ]
                , H.select_
                    ( [ HP.id_ "tt-meta-format-select"
                      , HP.class_ "tt-select"
                      , HP.value_ (ms (toText currentDraft.format))
                      , HE.onChange (onFormatChange . toTextFromMiso)
                      ] <> disabledAttr readOnly
                    )
                    [ H.option_
                        [ HP.value_ "markdown"
                        , HP.selected_ (currentDraft.format == FormatMarkdown)
                        ]
                        [ text (ms msgs.formatMarkdownLabel) ]
                    , H.option_
                        [ HP.value_ "plain_text"
                        , HP.selected_ (currentDraft.format == FormatPlainText)
                        ]
                        [ text (ms msgs.formatPlainTextLabel) ]
                    ]
                ]
            , H.div_ [ HP.class_ "tt-field" ]
                [ H.label_
                    [ HP.for_ "tt-meta-folder-input"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldFolderLabel) ]
                , H.input_
                    [ HP.id_ "tt-meta-folder-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input"
                    , HP.autocomplete_ "off"
                    , HP.value_ (ms currentDraft.folderInput)
                    , HP.placeholder_ (ms msgs.fieldFolderPlaceholder)
                    , HP.readonly_ readOnly
                    , HE.onInput (UpdateDraftFolder . toTextFromMiso)
                    ]
                , viewSuggestionGroup
                    "tt-suggestion-list tt-folder-suggestions"
                    msgs.folderSuggestionsAriaLabel
                    (map viewFolderChip folderSuggestions)
                ]
            , H.div_ [ HP.class_ "tt-field tt-field-wide" ]
                [ H.label_
                    [ HP.for_ "tt-meta-tag-input"
                    , HP.class_ "tt-field-label"
                    ]
                    [ text (ms msgs.fieldTagsLabel) ]
                , H.input_
                    [ HP.id_ "tt-meta-tag-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input"
                    , HP.autocomplete_ "off"
                    , HP.value_ (ms currentDraft.tagsInput)
                    , HP.placeholder_ (ms msgs.fieldTagsPlaceholder)
                    , HP.readonly_ readOnly
                    , HE.onInput (UpdateDraftTags . toTextFromMiso)
                    ]
                , viewSuggestionGroup
                    "tt-suggestion-list tt-tag-suggestions"
                    msgs.tagSuggestionsAriaLabel
                    (map viewTagChip tagSuggestions)
                ]
            ]
  where
    onFormatChange :: Text -> ClientAction
    onFormatChange raw =
        UpdateDraftFormat (fromRight FormatMarkdown (parseDocumentFormat raw))

    viewSuggestionGroup :: Text -> Text -> [View () () ClientState ClientAction] -> View () () ClientState ClientAction
    viewSuggestionGroup cls ariaLabel items =
        if null items
            then H.div_ [ HP.class_ "tt-slot-empty" ] []
            else H.div_
                [ HP.class_ (ms cls)
                , HP.role_ "group"
                , HP.aria_ "label" (ms ariaLabel)
                ]
                items

    suggestionChipClass :: Bool -> Text
    suggestionChipClass True  = "tt-suggestion-chip tt-suggestion-chip-active"
    suggestionChipClass False = "tt-suggestion-chip"

    viewFolderChip :: FolderSuggestionItem -> View () () ClientState ClientAction
    viewFolderChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (suggestionChipClass item.isActive))
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (SelectDraftFolderSuggestion item.folder)
            ]
            [ text (ms (toText item.folder)) ]

    viewTagChip :: TagSuggestionItem -> View () () ClientState ClientAction
    viewTagChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms (suggestionChipClass item.isActive))
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (ToggleDraftTagSuggestion item.tag)
            ]
            [ text (ms ("#" <> toText item.tag)) ]

viewSearchPanel :: UiMessages -> SearchPanelState -> Bool -> View () () ClientState ClientAction
viewSearchPanel msgs sp readOnly =
    H.div_ [ HP.class_ "tt-search-panel", HP.role_ "search" ]
        [ H.div_ [ HP.class_ "tt-search-row" ]
            [ H.input_
                [ HP.id_ "tt-search-query-input"
                , HP.type_ "text"
                , HP.class_ "tt-input tt-search-field"
                , HP.value_ (ms sp.query)
                , HP.placeholder_ (ms msgs.searchInputPlaceholder)
                , HP.aria_ "label" (ms msgs.searchInputPlaceholder)
                , HE.onInput (UpdateSearchQuery . toTextFromMiso)
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.caseSensitive))
                , HP.aria_ "pressed" (if sp.caseSensitive then "true" else "false")
                , HE.onClick ToggleSearchCaseSensitive
                ]
                [ text (ms msgs.searchCaseSensitiveLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.wholeWord))
                , HP.aria_ "pressed" (if sp.wholeWord then "true" else "false")
                , HE.onClick ToggleSearchWholeWord
                ]
                [ text (ms msgs.searchWholeWordLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ (ms (toggleBtnClass sp.useRegex))
                , HP.aria_ "pressed" (if sp.useRegex then "true" else "false")
                , HE.onClick ToggleSearchRegex
                ]
                [ text (ms msgs.searchRegexLabel) ]
            , H.span_ [ HP.class_ "tt-search-counter" ]
                [ text (ms (formatSearchMatchCounter msgs sp)) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                , HE.onClick FindPrevMatch
                ]
                [ text (ms msgs.searchPrevLabel) ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                , HE.onClick FindNextMatch
                ]
                [ text (ms msgs.searchNextLabel) ]
            , if not readOnly
                then H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms (toggleBtnClass sp.showReplace))
                    , HE.onClick ToggleReplaceRow
                    ]
                    [ text (ms msgs.searchToggleReplaceLabel) ]
                else H.span_ [] []
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick CloseSearchPanel
                ]
                [ text (ms msgs.actionDismissError) ]
            ]
        , if sp.showReplace && not readOnly
            then H.div_ [ HP.class_ "tt-search-row" ]
                [ H.input_
                    [ HP.id_ "tt-replace-input"
                    , HP.type_ "text"
                    , HP.class_ "tt-input tt-search-field"
                    , HP.value_ (ms sp.replacement)
                    , HP.placeholder_ (ms msgs.replaceInputPlaceholder)
                    , HP.aria_ "label" (ms msgs.replaceInputPlaceholder)
                    , HE.onInput (UpdateReplaceText . toTextFromMiso)
                    ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick ReplaceCurrentMatch
                    ]
                    [ text (ms msgs.searchReplaceLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                    , HE.onClick ReplaceAllMatches
                    ]
                    [ text (ms msgs.searchReplaceAllLabel) ]
                ]
            else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]
  where
    toggleBtnClass :: Bool -> Text
    toggleBtnClass True  = "tt-btn tt-btn-secondary tt-btn-xs tt-btn-active"
    toggleBtnClass False = "tt-btn tt-btn-secondary tt-btn-xs"

viewRevisionHistoryPanel ::
       UiMessages
    -> ClientState
    -> Document
    -> Bool
    -> View () () ClientState ClientAction
viewRevisionHistoryPanel msgs state doc readOnly =
    H.section_ [ HP.class_ "tt-history-panel", HP.aria_ "label" (ms msgs.historyHeading) ]
        [ H.div_ [ HP.class_ "tt-history-header" ]
            [ H.div_ [ HP.class_ "tt-section-header" ]
                [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms msgs.historyHeading) ]
                , H.span_ [ HP.class_ "tt-count" ]
                    [ text (ms countLabel) ]
                ]
            , H.div_ [ HP.class_ "tt-history-header-actions" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                      , HE.onClick RefreshRevisionHistory
                      ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                    )
                    [ text (ms msgs.actionRefreshHistory) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , HE.onClick ToggleRevisionHistory
                    ]
                    [ text (ms msgs.actionCloseHistory) ]
                ]
            ]
        , H.div_ [ HP.class_ "tt-history-body" ]
            [ H.div_ [ HP.class_ "tt-history-list-col" ]
                [ viewRevisionList
                ]
            , H.div_ [ HP.class_ "tt-history-detail-col" ]
                [ viewRevisionDetailCol
                ]
            ]
        ]
  where
    rh :: RevisionHistoryState
    rh = state.revisionHistory

    isSaving :: Bool
    isSaving = isJust state.savingDocument

    isRestoring :: Bool
    isRestoring = isJust state.restoringRevisionDoc

    isMutating :: Bool
    isMutating = isJust state.mutatingDocumentId

    loadedCount :: Int
    loadedCount = length rh.revisions

    hasMoreRevisions :: Bool
    hasMoreRevisions = loadedCount < rh.totalRevisions

    countLabel :: Text
    countLabel
        | hasMoreRevisions && loadedCount > 0 =
            Txt.pack (show loadedCount) <> " / " <> Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit
        | otherwise =
            Txt.pack (show rh.totalRevisions) <> msgs.documentsCountUnit

    viewRevisionList :: View () () ClientState ClientAction
    viewRevisionList
        | rh.isLoadingList && null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingList) ]
        | null rh.revisions =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyEmpty) ]
        | otherwise =
            H.div_ []
                ( H.ul_ [ HP.class_ "tt-rev-list" ]
                    (map viewRevisionSummaryRow rh.revisions)
                : [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-auth-submit"
                          , HE.onClick LoadMoreRevisions
                          ] <> disabledAttr (rh.isLoadingList || rh.isLoadingMore || isRestoring)
                        )
                        [ text (ms (if rh.isLoadingMore then msgs.historyLoadingList else msgs.actionLoadMoreHistory)) ]
                  | hasMoreRevisions
                  ]
                )

    viewRevisionSummaryRow :: RevisionSummary -> View () () ClientState ClientAction
    viewRevisionSummaryRow summary =
        let isSelected :: Bool
            isSelected = rh.selectedRevision == Just summary.revision

            isCurrent :: Bool
            isCurrent = summary.revision == doc.revision

            itemClass :: Text
            itemClass =
                if isSelected
                    then "tt-rev-item tt-rev-item-active"
                    else "tt-rev-item"
        in  H.li_ [ HP.class_ (ms itemClass) ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-rev-select-btn"
                    , HE.onClick (SelectRevision summary.revision)
                    ]
                    [ H.div_ [ HP.class_ "tt-rev-row-top" ]
                        ( [ H.span_ [ HP.class_ "tt-rev-num" ]
                                [ text (ms ("r" <> toText summary.revision)) ]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-rev-current-badge" ]
                                    [ text (ms msgs.historyCurrentBadge) ]
                               | isCurrent
                               ]
                            <> [ H.span_ [ HP.class_ "tt-rev-time" ]
                                    [ text (ms (formatLocalTimestamp state.tzOffsetMinutes summary.createdAt)) ]
                               ]
                        )
                    , H.div_ [ HP.class_ "tt-rev-title" ]
                        [ text (ms (displayTitle msgs summary.title)) ]
                    ]
                ]

    viewRevisionDetailCol :: View () () ClientState ClientAction
    viewRevisionDetailCol
        | isRestoring || rh.isLoadingDetail || (rh.isLoadingList && isNothing rh.revisionDetail) =
            H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyLoadingDetail) ]
        | otherwise = case rh.revisionDetail of
            Nothing ->
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historySelectPrompt) ]
            Just detail ->
                let isCurrentRev :: Bool
                    isCurrentRev = detail.revision == doc.revision

                    restoreLabel :: Text
                    restoreLabel =
                        if isRestoring
                            then msgs.actionRestoringRevision
                            else msgs.actionRestoreRevision
                in  H.div_ [ HP.class_ "tt-rev-detail" ]
                        [ H.div_ [ HP.class_ "tt-rev-detail-head" ]
                            [ H.div_ [ HP.class_ "tt-rev-detail-meta" ]
                                [ H.span_ [ HP.class_ "tt-rev-num" ]
                                    [ text (ms ("r" <> toText detail.revision)) ]
                                , H.span_ [ HP.class_ "tt-doc-format" ]
                                    [ text (ms (formatDocumentFormat msgs detail.format)) ]
                                , H.span_ [ HP.class_ "tt-rev-time" ]
                                    [ text (ms (formatLocalTimestamp state.tzOffsetMinutes detail.createdAt)) ]
                                ]
                            , H.div_ [ HP.class_ "tt-rev-detail-title" ]
                                [ text (ms (displayTitle msgs detail.title)) ]
                            , viewRestoreActionBar detail isCurrentRev restoreLabel
                            ]
                        , H.div_ [ HP.class_ "tt-segmented tt-rev-tabs", HP.role_ "tablist" ]
                            [ detailTabButton RevTabBody    msgs.historyTabBody
                            , detailTabButton RevTabDiff    msgs.historyTabDiff
                            , detailTabButton RevTabCompare msgs.historyTabCompare
                            ]
                        , H.div_ [ HP.class_ "tt-rev-content" ]
                            [ case rh.activeTab of
                                RevTabBody ->
                                    viewRevisionBodyPre msgs rh.bodyDisplayLimit (toText detail.body)
                                RevTabDiff ->
                                    viewRichDiff msgs state rh.diffLineLimit ExpandRevisionDiff detail.diff
                                RevTabCompare ->
                                    viewRevisionCompareTab
                            ]
                        ]

    viewRevisionCompareTab :: View () () ClientState ClientAction
    viewRevisionCompareTab =
        H.div_ [ HP.class_ "tt-compare-tab" ]
            [ H.div_ [ HP.class_ "tt-compare-bar" ]
                [ H.label_ [ HP.class_ "tt-compare-select-group" ]
                    [ H.span_ [] [ text (ms msgs.historyCompareFromLabel) ]
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (maybe "" toText rh.compareFromRev))
                        , HP.aria_ "label" (ms msgs.historyCompareFromLabel)
                        , HE.onChange (onCompareRevChange SetCompareFromRevision . toTextFromMiso)
                        ]
                        (map (revOption rh.compareFromRev) rh.revisions)
                    ]
                , H.label_ [ HP.class_ "tt-compare-select-group" ]
                    [ H.span_ [] [ text (ms msgs.historyCompareToLabel) ]
                    , H.select_
                        [ HP.class_ "tt-select"
                        , HP.value_ (ms (maybe "" toText rh.compareToRev))
                        , HP.aria_ "label" (ms msgs.historyCompareToLabel)
                        , HE.onChange (onCompareRevChange SetCompareToRevision . toTextFromMiso)
                        ]
                        (map (revOption rh.compareToRev) rh.revisions)
                    ]
                , H.label_ [ HP.class_ "tt-compare-select-group tt-diff-context-group" ]
                    [ H.span_ [] [ text (ms msgs.diffUi.diffContextLabel) ]
                    , H.select_
                        [ HP.class_ "tt-select tt-diff-context-select"
                        , HP.value_ (ms (Txt.pack (show rh.compareContextLines)))
                        , HP.aria_ "label" (ms msgs.diffUi.diffContextLabel)
                        , HE.onChange (onCompareContextChange . toTextFromMiso)
                        ]
                        (map (contextOption rh.compareContextLines) compareContextChoices)
                    ]
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                      , HE.onClick CompareRevisions
                      ] <> disabledAttr (rh.isLoadingCompare || isNothing rh.compareFromRev || isNothing rh.compareToRev)
                    )
                    [ text (ms msgs.actionRunCompare) ]
                ]
            , viewCompareResultBody
            ]
      where
        revOption :: Maybe RevisionNumber -> RevisionSummary -> View () () ClientState ClientAction
        revOption mSelectedRev summary =
            H.option_
                [ HP.value_ (ms (toText summary.revision))
                , HP.selected_ (mSelectedRev == Just summary.revision)
                ]
                [ text (ms ("r" <> toText summary.revision <> " — " <> displayTitle msgs summary.title)) ]

        onCompareRevChange :: (RevisionNumber -> ClientAction) -> Text -> ClientAction
        onCompareRevChange mkAct rawTxt =
            maybe
                (SetRevisionDetailTab rh.activeTab)
                mkAct
                (readMaybe (Txt.unpack rawTxt) >>= either (const Nothing) Just . mkRevisionNumber)

        compareContextChoices :: [(Int, Text)]
        compareContextChoices =
            [ (0,  msgs.diffUi.diffContextOptZero)
            , (3,  msgs.diffUi.diffContextOptThree)
            , (5,  msgs.diffUi.diffContextOptFive)
            , (10, msgs.diffUi.diffContextOptTen)
            , (20, msgs.diffUi.diffContextOptTwenty)
            ]

        contextOption :: Int -> (Int, Text) -> View () () ClientState ClientAction
        contextOption curCtx (val, labelTxt) =
            H.option_
                [ HP.value_ (ms (Txt.pack (show val)))
                , HP.selected_ (curCtx == val)
                ]
                [ text (ms labelTxt) ]

        onCompareContextChange :: Text -> ClientAction
        onCompareContextChange rawTxt =
            SetCompareContextLines (fromMaybe rh.compareContextLines (readMaybe (Txt.unpack rawTxt)))

        viewCompareResultBody :: View () () ClientState ClientAction
        viewCompareResultBody
            | rh.isLoadingCompare =
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyCompareLoading) ]
            | otherwise = case rh.compareResult of
                Nothing ->
                    H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyComparePrompt) ]
                Just cmp ->
                    H.div_ []
                        [ H.div_ [ HP.class_ "tt-compare-meta" ]
                            ( [ H.span_ [ HP.class_ "tt-rev-num" ]
                                    [ text (ms ("r" <> toText cmp.fromRevision.revision <> " → r" <> toText cmp.toRevision.revision)) ]
                              ]
                                <> [ H.span_ [ HP.class_ "tt-doc-draft-badge" ]
                                        [ text (ms msgs.historyCompareTitleChanged) ]
                                   | cmp.titleChanged
                                   ]
                                <> [ H.span_ [ HP.class_ "tt-doc-sync-badge" ]
                                        [ text (ms msgs.historyCompareFmtChanged) ]
                                   | cmp.formatChanged
                                   ]
                            )
                        , viewRichDiff msgs state rh.diffLineLimit ExpandRevisionDiff cmp.bodyDiff
                        ]

    viewRestoreActionBar ::
           RevisionDetail
        -> Bool
        -> Text
        -> View () () ClientState ClientAction
    viewRestoreActionBar detail isCurrentRev restoreLabel
        | readOnly =
            H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyTrashedRestoreHint) ]
        | isCurrentRev =
            H.p_ [ HP.class_ "tt-rev-hint" ] [ text (ms msgs.historyCurrentVersionHint) ]
        | otherwise =
            H.div_ [ HP.class_ "tt-rev-restore-bar" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-compact"
                      , HE.onClick (RequestRestoreRevision detail.revision)
                      ] <> disabledAttr (isRestoring || isSaving || isMutating || isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline)
                    )
                    [ text (ms restoreLabel) ]
                ]

    detailTabButton :: RevisionDetailTab -> Text -> View () () ClientState ClientAction
    detailTabButton tab labelText =
        let isActive :: Bool
            isActive = rh.activeTab == tab

            btnClass :: Text
            btnClass = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.role_ "tab"
                , HP.aria_ "selected" (if isActive then "true" else "false")
                , HE.onClick (SetRevisionDetailTab tab)
                ]
                [ text (ms labelText) ]

viewRevisionBodyPre :: UiMessages -> Int -> Text -> View () () ClientState ClientAction
viewRevisionBodyPre msgs charLimit rawBody =
    let (visibleBody, remainder) = Txt.splitAt charLimit rawBody
        isTruncated :: Bool
        isTruncated = not (Txt.null remainder)
    in  H.div_ []
            ( H.pre_ [ HP.class_ "tt-rev-body-pre" ] [ text (ms visibleBody) ]
            : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                    [ H.span_ [] [ text (ms msgs.revBodyTruncatedNotice) ]
                    , H.div_ [ HP.class_ "tt-truncate-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (ExpandRevisionBody False)
                            ]
                            [ text (ms msgs.actionShowMoreContent) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                            , HE.onClick (ExpandRevisionBody True)
                            ]
                            [ text (ms msgs.actionShowAllContent) ]
                        ]
                    ]
              | isTruncated
              ]
            )

viewRichDiff ::
       UiMessages
    -> ClientState
    -> Int
    -> (Bool -> ClientAction)
    -> UnifiedDiff
    -> View () () ClientState ClientAction
viewRichDiff msgs state lineLimit onExpand diff
    | Txt.null (toText diff) =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyDiffEmpty) ]
    | otherwise = case parseUnifiedDiff diff of
        Left _ ->
            H.pre_ [ HP.class_ "tt-diff-raw" ] [ text (ms (Txt.take defaultRevBodyDisplayLimit (toText diff))) ]
        Right parsed ->
            viewRichParsedDiff msgs state lineLimit onExpand Nothing parsed

viewRichParsedDiff ::
       UiMessages
    -> ClientState
    -> Int
    -> (Bool -> ClientAction)
    -> Maybe (View () () ClientState ClientAction)
    -> ParsedDiff
    -> View () () ClientState ClientAction
viewRichParsedDiff msgs state lineLimit onExpand mExtraControl parsed
    | null parsed.hunks =
        H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.historyDiffEmpty) ]
    | otherwise =
        let effMode :: DiffDisplayMode
            effMode = effectiveDiffDisplayMode state

            (diffBodyView, isTruncated) = case effMode of
                DiffModeUnified ->
                    let (uHunks, trunc) = buildUnifiedDiffView lineLimit parsed
                    in  ( H.div_ [ HP.class_ "tt-diff-view tt-diff-view-unified" ]
                              (map viewUnifiedHunk uHunks)
                        , trunc
                        )
                DiffModeSideBySide ->
                    let (sHunks, trunc) = buildSideBySideDiffView lineLimit parsed
                    in  ( H.div_ [ HP.class_ "tt-diff-view tt-diff-view-sbs" ]
                              ( H.div_ [ HP.class_ "tt-diff-sbs-header" ]
                                  [ H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsOldHeader) ]
                                  , H.div_ [ HP.class_ "tt-diff-sbs-header-cell" ] [ text (ms msgs.diffUi.diffSbsNewHeader) ]
                                  ]
                              : map viewSideBySideHunk sHunks
                              )
                        , trunc
                        )
        in  H.div_ [ HP.class_ "tt-diff-container" ]
                ( viewDiffControlsBar msgs state mExtraControl
                : diffBodyView
                : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                        [ H.span_ [] [ text (ms msgs.diffTruncatedNotice) ]
                        , H.div_ [ HP.class_ "tt-truncate-actions" ]
                            [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                , HE.onClick (onExpand False)
                                ]
                                [ text (ms msgs.actionShowMoreContent) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                , HE.onClick (onExpand True)
                                ]
                                [ text (ms msgs.actionShowAllContent) ]
                            ]
                        ]
                  | isTruncated
                  ]
                )
  where
    formatRange :: Int -> Int -> Text
    formatRange start count
        | count == 1 = Txt.pack (show start)
        | otherwise  = Txt.pack (show start) <> "," <> Txt.pack (show count)

    hunkHeaderText :: DiffHunk -> Text
    hunkHeaderText hunk =
        "@@ -"
            <> formatRange hunk.oldStart hunk.oldCount
            <> " +"
            <> formatRange hunk.newStart hunk.newCount
            <> " @@"

    renderInlineText :: Text -> Bool -> [InlineSegment] -> Text -> [View () () ClientState ClientAction]
    renderInlineText markClass hasInl segs rawContent
        | not hasInl = [ text (ms rawContent) ]
        | otherwise  = map renderSeg segs
      where
        renderSeg :: InlineSegment -> View () () ClientState ClientAction
        renderSeg seg = case seg.kind of
            InlineEqual   -> text (ms seg.text)
            InlineChanged -> H.mark_ [ HP.class_ (ms markClass) ] [ text (ms seg.text) ]

    viewUnifiedHunk :: UnifiedHunkView -> View () () ClientState ClientAction
    viewUnifiedHunk uh =
        H.div_ [ HP.class_ "tt-diff-hunk" ]
            ( H.div_ [ HP.class_ "tt-diff-hunk-header" ] [ text (ms (hunkHeaderText uh.hunk)) ]
            : concatMap viewUnifiedRow uh.rows
            )

    viewUnifiedRow :: UnifiedDisplayRow -> [View () () ClientState ClientAction]
    viewUnifiedRow row =
        let (lineClass, prefix, markClass) = case row.kind of
                ContextLine -> ("tt-diff-line tt-diff-ctx", " ", "")
                RemovedLine -> ("tt-diff-line tt-diff-del", "-", "tt-diff-inline-del")
                AddedLine   -> ("tt-diff-line tt-diff-add", "+", "tt-diff-inline-add")

            oldGutterTxt :: Text
            oldGutterTxt = maybe "" (Txt.pack . show) row.oldLineNo

            newGutterTxt :: Text
            newGutterTxt = maybe "" (Txt.pack . show) row.newLineNo

            baseRow :: View () () ClientState ClientAction
            baseRow =
                H.div_ [ HP.class_ lineClass ]
                    [ H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-old", HP.aria_ "hidden" "true" ]
                        [ text (ms oldGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-gutter tt-diff-gutter-new", HP.aria_ "hidden" "true" ]
                        [ text (ms newGutterTxt) ]
                    , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text prefix ]
                    , H.span_ [ HP.class_ "tt-diff-text" ]
                        (renderInlineText markClass row.hasInline row.segments row.content)
                    ]
        in  if row.hasNewline
                then [baseRow]
                else
                    [ baseRow
                    , H.div_ [ HP.class_ "tt-diff-line tt-diff-meta" ]
                        [ text (ms msgs.diffNoTrailingNewline) ]
                    ]

    viewSideBySideHunk :: SideBySideHunkView -> View () () ClientState ClientAction
    viewSideBySideHunk sh =
        H.div_ [ HP.class_ "tt-diff-hunk" ]
            ( H.div_ [ HP.class_ "tt-diff-hunk-header" ] [ text (ms (hunkHeaderText sh.hunk)) ]
            : concatMap viewSideBySideRow sh.rows
            )

    viewSideBySideRow :: SideBySideDisplayRow -> [View () () ClientState ClientAction]
    viewSideBySideRow row = case row of
        SbsContextRow oldNo newNo contentTxt hasNl ->
            let mainRow :: View () () ClientState ClientAction
                mainRow =
                    H.div_ [ HP.class_ "tt-diff-sbs-row" ]
                        [ H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-ctx" ]
                            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                                [ text (ms (Txt.pack (show oldNo))) ]
                            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text " " ]
                            , H.span_ [ HP.class_ "tt-diff-text" ] [ text (ms contentTxt) ]
                            ]
                        , H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-ctx" ]
                            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                                [ text (ms (Txt.pack (show newNo))) ]
                            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text " " ]
                            , H.span_ [ HP.class_ "tt-diff-text" ] [ text (ms contentTxt) ]
                            ]
                        ]
            in  if hasNl
                    then [mainRow]
                    else [mainRow, viewSbsMetaRow True True]
        SbsChangeRow mLeft mRight ->
            let mainRow :: View () () ClientState ClientAction
                mainRow =
                    H.div_ [ HP.class_ "tt-diff-sbs-row" ]
                        [ viewSbsCell "tt-diff-del" "-" "tt-diff-inline-del" mLeft
                        , viewSbsCell "tt-diff-add" "+" "tt-diff-inline-add" mRight
                        ]

                leftNoNl :: Bool
                leftNoNl = maybe False (not . (.hasNewline)) mLeft

                rightNoNl :: Bool
                rightNoNl = maybe False (not . (.hasNewline)) mRight
            in  if leftNoNl || rightNoNl
                    then [mainRow, viewSbsMetaRow leftNoNl rightNoNl]
                    else [mainRow]

    viewSbsCell :: Text -> MisoString -> Text -> Maybe DiffSideCell -> View () () ClientState ClientAction
    viewSbsCell _         _      _         Nothing =
        H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-sbs-empty", HP.aria_ "hidden" "true" ] []
    viewSbsCell kindClass prefix markClass (Just cell) =
        H.div_ [ HP.class_ (ms ("tt-diff-sbs-cell " <> kindClass)) ]
            [ H.span_ [ HP.class_ "tt-diff-gutter", HP.aria_ "hidden" "true" ]
                [ text (ms (Txt.pack (show cell.lineNumber))) ]
            , H.span_ [ HP.class_ "tt-diff-prefix" ] [ text prefix ]
            , H.span_ [ HP.class_ "tt-diff-text" ]
                (renderInlineText markClass cell.hasInline cell.segments cell.content)
            ]

    viewSbsMetaRow :: Bool -> Bool -> View () () ClientState ClientAction
    viewSbsMetaRow showLeft showRight =
        H.div_ [ HP.class_ "tt-diff-sbs-row tt-diff-sbs-meta-row" ]
            [ H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-meta" ]
                [ text (if showLeft then ms msgs.diffNoTrailingNewline else "") ]
            , H.div_ [ HP.class_ "tt-diff-sbs-cell tt-diff-meta" ]
                [ text (if showRight then ms msgs.diffNoTrailingNewline else "") ]
            ]

viewDiffControlsBar ::
       UiMessages
    -> ClientState
    -> Maybe (View () () ClientState ClientAction)
    -> View () () ClientState ClientAction
viewDiffControlsBar msgs state mExtraControl =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        sbsAllowed :: Bool
        sbsAllowed = canUseSideBySideDiff state

        effMode :: DiffDisplayMode
        effMode = effectiveDiffDisplayMode state

        isFallbackActive :: Bool
        isFallbackActive = state.diffViewMode == DiffModeSideBySide && not sbsAllowed

        modeBtn :: DiffDisplayMode -> Text -> Bool -> Maybe Text -> View () () ClientState ClientAction
        modeBtn mode labelTxt isDisabled mTitle =
            let isActive :: Bool
                isActive = effMode == mode

                cls :: Text
                cls = if isActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"

                titleAttrs :: [Attribute ClientState ClientAction]
                titleAttrs = maybe [] (\ t -> [ HP.title_ (ms t) ]) mTitle
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms cls)
                      , HP.aria_ "pressed" (if isActive then "true" else "false")
                      , HE.onClick (SetDiffDisplayMode mode)
                      ] <> titleAttrs <> disabledAttr isDisabled
                    )
                    [ text (ms labelTxt) ]
    in  H.div_ [ HP.class_ "tt-diff-controls" ]
            ( [ H.div_ [ HP.class_ "tt-diff-controls-left" ]
                    ( [ H.div_
                            [ HP.class_ "tt-segmented tt-diff-mode-switch"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms dUi.diffModeGroupAria)
                            ]
                            [ modeBtn DiffModeUnified    dUi.diffModeUnifiedLabel    False Nothing
                            , modeBtn DiffModeSideBySide dUi.diffModeSideBySideLabel (not sbsAllowed)
                                (if sbsAllowed then Nothing else Just dUi.diffModeSbsDisabledTitle)
                            ]
                      ]
                        <> [ H.span_ [ HP.class_ "tt-diff-fallback-note", HP.role_ "status" ]
                                [ text (ms dUi.diffModeFallbackNote) ]
                           | isFallbackActive
                           ]
                    )
              ]
                <> maybe [] pure mExtraControl
            )

viewDiffBeforeSaveModal ::
       UiMessages
    -> ClientState
    -> Document
    -> View () () ClientState ClientAction
viewDiffBeforeSaveModal msgs state doc =
    let dUi :: DiffUiMessages
        dUi = msgs.diffUi

        ds :: DiffBeforeSaveState
        ds = state.diffBeforeSave

        hasChanges :: Bool
        hasChanges = diffBeforeSaveHasChanges ds

        hasMetaChanges :: Bool
        hasMetaChanges =
            isJust ds.saveDiffTitleChange
                || isJust ds.saveDiffFmtChange
                || isJust ds.saveDiffFolderChange
                || isJust ds.saveDiffTagsChange

        isOffline :: Bool
        isOffline = isNothing (currentAuthSession state) || state.networkStatus == NetworkOffline

        isBusy :: Bool
        isBusy =
            isJust state.savingDocument
                || isJust state.mutatingDocumentId
                || isJust state.restoringRevisionDoc
                || state.syncingDocId == Just doc.id

        saveBtnLabel :: Text
        saveBtnLabel
            | isOffline = dUi.actionSaveFromDiffOffline
            | otherwise = dUi.actionSaveFromDiff

        leadText :: Text
        leadText
            | isOffline = dUi.saveDiffOfflineLead
            | otherwise = dUi.saveDiffModalLead

        contextValueText :: DiffBeforeSaveContext -> Text
        contextValueText (SaveDiffContextLines n) = Txt.pack (show n)
        contextValueText SaveDiffContextFull      = "full"

        parseContextValue :: Text -> DiffBeforeSaveContext
        parseContextValue "full" = SaveDiffContextFull
        parseContextValue rawTxt =
            maybe ds.saveDiffContext SaveDiffContextLines (readMaybe (Txt.unpack rawTxt))

        contextOptions :: [(Text, Text)]
        contextOptions =
            [ ("0",    dUi.diffContextOptZero)
            , ("3",    dUi.diffContextOptThree)
            , ("5",    dUi.diffContextOptFive)
            , ("10",   dUi.diffContextOptTen)
            , ("20",   dUi.diffContextOptTwenty)
            , ("full", dUi.diffContextOptFull)
            ]

        curCtxVal :: Text
        curCtxVal = contextValueText ds.saveDiffContext

        contextSelector :: View () () ClientState ClientAction
        contextSelector =
            H.label_ [ HP.class_ "tt-diff-context-group" ]
                [ H.span_ [] [ text (ms dUi.diffContextLabel) ]
                , H.select_
                    [ HP.class_ "tt-select tt-diff-context-select"
                    , HP.value_ (ms curCtxVal)
                    , HP.aria_ "label" (ms dUi.diffContextLabel)
                    , HE.onChange (SetDiffBeforeSaveContext . parseContextValue . toTextFromMiso)
                    ]
                    [ H.option_
                        [ HP.value_ (ms val)
                        , HP.selected_ (curCtxVal == val)
                        ]
                        [ text (ms lbl) ]
                    | (val, lbl) <- contextOptions
                    ]
                ]

        formatFolderDisplay :: Maybe FolderPath -> Text
        formatFolderDisplay Nothing   = dUi.saveDiffMetaRootFolder
        formatFolderDisplay (Just fp) = toText fp

        formatRawFolderDisplay :: Text -> Text
        formatRawFolderDisplay txt
            | Txt.null (Txt.strip txt) = dUi.saveDiffMetaRootFolder
            | otherwise                = txt

        formatTagSetDisplay :: TagSet -> Text
        formatTagSetDisplay ts = case tagSetToList ts of
            [] -> dUi.saveDiffMetaNoTags
            xs -> Txt.intercalate ", " (map toText xs)

        formatRawTagsDisplay :: Text -> Text
        formatRawTagsDisplay txt
            | Txt.null (Txt.strip txt) = dUi.saveDiffMetaNoTags
            | otherwise                = txt

        metaChangeRows :: [View () () ClientState ClientAction]
        metaChangeRows =
            [ metaRow dUi.saveDiffMetaTitle (displayTitleRaw oldT) (displayTitleRaw newT)
            | Just (oldT, newT) <- [ds.saveDiffTitleChange]
            ]
                <> [ metaRow dUi.saveDiffMetaFormat (formatDocumentFormat msgs oldF) (formatDocumentFormat msgs newF)
                   | Just (oldF, newF) <- [ds.saveDiffFmtChange]
                   ]
                <> [ metaRow dUi.saveDiffMetaFolder (formatFolderDisplay oldFl) (formatRawFolderDisplay newFl)
                   | Just (oldFl, newFl) <- [ds.saveDiffFolderChange]
                   ]
                <> [ metaRow dUi.saveDiffMetaTags (formatTagSetDisplay oldTg) (formatRawTagsDisplay newTg)
                   | Just (oldTg, newTg) <- [ds.saveDiffTagsChange]
                   ]
          where
            displayTitleRaw :: Text -> Text
            displayTitleRaw t
                | Txt.null (Txt.strip t) = msgs.untitledDocument
                | otherwise              = t

            metaRow :: Text -> Text -> Text -> View () () ClientState ClientAction
            metaRow labelTxt beforeTxt afterTxt =
                H.div_ [ HP.class_ "tt-save-diff-meta-row" ]
                    [ H.span_ [ HP.class_ "tt-save-diff-meta-label" ] [ text (ms labelTxt) ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-before" ] [ text (ms beforeTxt) ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-arrow", HP.aria_ "hidden" "true" ] [ text "→" ]
                    , H.span_ [ HP.class_ "tt-save-diff-meta-after" ] [ text (ms afterTxt) ]
                    ]

        bodyDiffSection :: View () () ClientState ClientAction
        bodyDiffSection
            | not hasChanges =
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.saveDiffNoChanges) ]
            | null ds.saveDiffParsed.hunks =
                H.p_ [ HP.class_ "tt-empty" ] [ text (ms dUi.saveDiffBodyUnchanged) ]
            | otherwise =
                viewRichParsedDiff msgs state ds.saveDiffLineLimit ExpandDiffBeforeSave (Just contextSelector) ds.saveDiffParsed
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dUi.saveDiffModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseDiffBeforeSaveModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-save-diff-modal" ]
                [ H.div_ [ HP.class_ "tt-save-diff-header" ]
                    [ H.div_ [ HP.class_ "tt-save-diff-title-group" ]
                        [ H.h2_ [ HP.class_ "tt-modal-title" ]
                            [ text (ms (dUi.saveDiffModalTitle <> " — " <> displayTitle msgs doc.title)) ]
                        , H.div_ [ HP.class_ "tt-save-diff-stats" ]
                            [ H.span_ [ HP.class_ "tt-rev-num" ]
                                [ text (ms ("r" <> toText doc.revision)) ]
                            , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-add" ]
                                [ text (ms ("+" <> Txt.pack (show ds.saveDiffAddedCount) <> " " <> dUi.diffStatsLinesUnit)) ]
                            , H.span_ [ HP.class_ "tt-diff-stat-pill tt-diff-stat-del" ]
                                [ text (ms ("-" <> Txt.pack (show ds.saveDiffRemovedCount) <> " " <> dUi.diffStatsLinesUnit)) ]
                            ]
                        ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , textProp "data-modal-close" "true"
                        , HE.onClick CloseDiffBeforeSaveModal
                        ]
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body tt-save-diff-lead" ] [ text (ms leadText) ]
                , case ds.saveDiffValidation of
                    Nothing   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                    Just vErr ->
                        H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ]
                            [ text (ms (formatValidationError msgs vErr)) ]
                , H.div_ [ HP.class_ "tt-save-diff-body" ]
                    ( [ H.div_ [ HP.class_ "tt-save-diff-meta" ]
                            ( H.div_ [ HP.class_ "tt-save-diff-meta-heading" ] [ text (ms dUi.saveDiffMetaHeading) ]
                            : metaChangeRows
                            )
                      | hasMetaChanges
                      ]
                        <> [ bodyDiffSection ]
                    )
                , H.div_ [ HP.class_ "tt-modal-actions tt-save-diff-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , HE.onClick CloseDiffBeforeSaveModal
                        ]
                        [ text (ms msgs.actionCancel) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-primary tt-save-diff-submit-btn"
                          , HE.onClick SaveFromDiffBeforeSave
                          ] <> disabledAttr (not hasChanges || isJust ds.saveDiffValidation || isBusy)
                        )
                        [ text (ms saveBtnLabel) ]
                    ]
                ]
            ]

viewExtensionsPanel ::
       UiMessages
    -> ClientState
    -> Bool
    -> View () () ClientState ClientAction
viewExtensionsPanel msgs state readOnly =
    H.section_ [ HP.class_ "tt-ext-panel", HP.aria_ "label" (ms msgs.extensionsPanelHeading) ]
        [ H.div_ [ HP.class_ "tt-history-header" ]
            [ H.div_ [ HP.class_ "tt-section-header" ]
                [ H.h2_ [ HP.class_ "tt-section-heading" ] [ text (ms msgs.extensionsPanelHeading) ]
                , H.span_ [ HP.class_ "tt-count" ]
                    [ text (ms (Txt.pack (show enabledCount) <> " / " <> Txt.pack (show (length state.extensionCatalog)) <> msgs.documentsCountUnit)) ]
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                , HE.onClick ToggleExtensionsPanel
                ]
                [ text (ms msgs.actionCloseExtensions) ]
            ]
        , if isNothing state.selectedDocument
            then H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
                [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsNoDocHint) ] ]
            else if readOnly
                then H.div_ [ HP.class_ "tt-banner tt-banner-warn", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.extensionsTrashedHint) ] ]
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
        , H.div_ [ HP.class_ "tt-ext-panel-body" ]
            [ H.ul_ [ HP.class_ "tt-ext-list" ]
                (map viewExtensionCard state.extensionCatalog)
            ]
        ]
  where
    enabledCount :: Int
    enabledCount = length (filter (\ e -> Set.member e.metadata.extensionId state.enabledExtensions) state.extensionCatalog)

    isBusy :: Bool
    isBusy = isJust state.savingDocument || isJust state.mutatingDocumentId || isJust state.restoringRevisionDoc

    viewExtensionCard :: ExtensionCatalogEntry -> View () () ClientState ClientAction
    viewExtensionCard entry =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId

            isEnabled :: Bool
            isEnabled = Set.member extId state.enabledExtensions

            toggleLabel :: Text
            toggleLabel = if isEnabled then msgs.extensionsEnabledLabel else msgs.extensionsDisabledLabel

            cardClass :: Text
            cardClass = if isEnabled then "tt-ext-card tt-ext-card-enabled" else "tt-ext-card"
        in  H.li_ [ HP.class_ (ms cardClass) ]
                [ H.div_ [ HP.class_ "tt-ext-card-head" ]
                    [ H.div_ [ HP.class_ "tt-ext-card-info" ]
                        [ H.div_ [ HP.class_ "tt-ext-card-title-row" ]
                            [ H.span_ [ HP.class_ "tt-ext-card-name" ]
                                [ text (ms (localizeExtensionName msgs entry.metadata)) ]
                            , H.span_ [ HP.class_ "tt-doc-format" ]
                                [ text (ms (formatExtensionCategory msgs entry.metadata.category)) ]
                            , H.span_ [ HP.class_ "tt-ext-version" ]
                                [ text (ms ("v" <> toText entry.metadata.version)) ]
                            ]
                        , H.p_ [ HP.class_ "tt-ext-card-desc" ]
                            [ text (ms (localizeExtensionDescription msgs entry.metadata)) ]
                        ]
                    , H.label_ [ HP.class_ "tt-checkbox-label tt-ext-toggle" ]
                        [ H.input_
                            [ HP.type_ "checkbox"
                            , HP.checked_ isEnabled
                            , HE.onChecked (\ (Checked _) -> ToggleExtensionEnabled extId)
                            ]
                        , H.span_ [] [ text (ms toggleLabel) ]
                        ]
                    ]
                , if isEnabled
                    then H.div_ [ HP.class_ "tt-ext-commands" ]
                        (map (viewCommandRow extId) entry.commands)
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]

    viewCommandRow :: ExtensionId -> ExtensionCommandInfo -> View () () ClientState ClientAction
    viewCommandRow extId cmd =
        let formatIncompatible :: Bool
            formatIncompatible = cmd.markdownOnly && state.draft.format /= FormatMarkdown

            isDisabled :: Bool
            isDisabled = readOnly || isBusy || formatIncompatible

            cmdParamMap :: Map.Map Text Text
            cmdParamMap = Map.findWithDefault Map.empty (extId, cmd.commandId) state.extensionParams

            renderParamControl :: ExtensionParamSpec -> View () () ClientState ClientAction
            renderParamControl spec =
                let currentVal :: Text
                    currentVal = Map.findWithDefault spec.defaultValue spec.paramKey cmdParamMap
                in  H.label_ [ HP.class_ "tt-ext-param-field" ]
                        [ H.span_ [] [ text (ms (localizeParamLabel msgs extId cmd.commandId spec)) ]
                        , if null spec.options
                            then H.input_
                                [ HP.type_ "text"
                                , HP.class_ "tt-input tt-input-compact"
                                , HP.value_ (ms currentVal)
                                , HE.onInput (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                ]
                            else H.select_
                                [ HP.class_ "tt-select tt-select-compact"
                                , HP.value_ (ms currentVal)
                                , HE.onChange (UpdateExtensionParam extId cmd.commandId spec.paramKey . toTextFromMiso)
                                ]
                                [ H.option_
                                    [ HP.value_ (ms opt.value)
                                    , HP.selected_ (opt.value == currentVal)
                                    ]
                                    [ text (ms (localizeParamOptionLabel msgs extId cmd.commandId spec.paramKey opt)) ]
                                | opt <- spec.options
                                ]
                        ]

            cmdLabel :: Text
            cmdLabel = localizeCommandLabel msgs extId cmd

            cmdDesc :: Text
            cmdDesc = localizeCommandDescription msgs extId cmd
        in  H.div_ [ HP.class_ "tt-ext-cmd-row" ]
                [ H.div_ [ HP.class_ "tt-ext-cmd-meta" ]
                    ( [ H.div_ [ HP.class_ "tt-ext-cmd-title-row" ]
                            ( H.span_ [ HP.class_ "tt-ext-cmd-label" ] [ text (ms cmdLabel) ]
                            : [ H.span_ [ HP.class_ "tt-tag-chip" ] [ text (ms msgs.extensionsMarkdownOnly) ]
                              | cmd.markdownOnly
                              ]
                            )
                      , H.span_ [ HP.class_ "tt-ext-cmd-desc" ] [ text (ms cmdDesc) ]
                      ]
                        <> [ H.div_ [ HP.class_ "tt-ext-params" ] (map renderParamControl cmd.paramSpecs)
                           | not (null cmd.paramSpecs)
                           ]
                    )
                , H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                      , HE.onClick (RunExtensionCommand extId cmd.commandId)
                      ] <> disabledAttr isDisabled
                    )
                    [ text (ms cmdLabel) ]
                ]

viewMarkdownHelperBar :: UiMessages -> ShortcutPlatform -> CustomShortcutMap -> View () () ClientState ClientAction
viewMarkdownHelperBar msgs platform customShortcuts =
    H.div_
        [ HP.class_ "tt-md-helper-bar"
        , HP.role_ "toolbar"
        , HP.aria_ "label" (ms msgs.mdHelperBarAriaLabel)
        ]
        [ helperBtn msgs.mdHelperH1      ScHeading1   (SetHeadingLevel Heading1)
        , helperBtn msgs.mdHelperH2      ScHeading2   (SetHeadingLevel Heading2)
        , helperBtn msgs.mdHelperBold    ScBold       (ToggleInlineFormat InlineFmtBold)
        , helperBtn msgs.mdHelperItalic  ScItalic     (ToggleInlineFormat InlineFmtItalic)
        , helperBtn msgs.mdHelperBullet  ScBulletList (ToggleListFormat ListBullet)
        , helperBtn msgs.mdHelperTask    ScChecklist  (ToggleListFormat ListChecklist)
        , helperBtn msgs.mdHelperCode    ScInlineCode (ToggleInlineFormat InlineFmtCode)
        , helperBtn msgs.mdHelperQuote   ScBlockquote ToggleBlockquote
        , helperBtn msgs.mdHelperLink    ScLink       InsertLinkSnippet
        , helperBtn msgs.mdHelperRuby    ScRuby       (ApplyRubySnippet "｜" "《" "》")
        , helperBtn msgs.mdHelperBouten  ScBouten     (ToggleInlineFormat InlineFmtBouten)
        , helperBtn msgs.mdHelperIndent  ScIndentMore EditorIndentMore
        , helperBtn msgs.mdHelperOutdent ScIndentLess EditorIndentLess
        ]
  where
    helperBtn :: Text -> ShortcutId -> ClientAction -> View () () ClientState ClientAction
    helperBtn labelTxt scId act =
        H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-secondary tt-md-helper-btn"
            , HP.title_ (ms (formatTitleWithCustomShortcut platform customShortcuts labelTxt scId))
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick act
            ]
            [ text (ms labelTxt) ]

-- | CodeMirror 6 ホストと Markdown プレビュー、分割リサイズハンドル、およびライブアウトラインパネルのワークスペース。
-- 編集/プレビュー切替・分割リサイズ・アウトライン開閉時も Custom Element @\<tt-codemirror-editor\>@ の
-- 子インデックス (index 1) を不変に保ち、CodeMirror 6 の Undo 履歴とカーソル位置を保持する。
viewEditorWorkspace :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewEditorWorkspace msgs state =
    H.div_ [ HP.class_ (ms workspaceClass) ]
        [ outlinePanelSlot
        , H.div_ [ HP.class_ "tt-cm-pane" ]
            [ H.nodeHtml "tt-codemirror-editor"
                [ HP.id_ "tt-cm-editor"
                , HP.class_ "tt-cm-host"
                ]
                []
            ]
        , splitResizerSlot
        , H.div_ [ HP.class_ "tt-preview-pane" ]
            [ if shouldRenderPreview
                then viewMarkdownContent
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            ]
        ]
  where
    isOutlineVisible :: Bool
    isOutlineVisible =
        state.outlinePanelOpen
            && state.draft.format == FormatMarkdown
            && not state.revisionHistory.isHistoryOpen
            && not state.extensionsPanelOpen

    outlinePanelSlot :: View () () ClientState ClientAction
    outlinePanelSlot
        | isOutlineVisible = viewOutlinePanel msgs state
        | otherwise        = H.div_ [ HP.class_ "tt-slot-empty" ] []

    splitResizerSlot :: View () () ClientState ClientAction
    splitResizerSlot
        | state.draft.format == FormatMarkdown && state.editorViewMode == ModeSplit =
            let ratioTxt :: Text
                ratioTxt = Txt.pack (show state.displaySettings.splitRatioPercent)
            in  H.div_
                    [ HP.class_ "tt-split-resizer tt-desktop-only"
                    , HP.role_ "separator"
                    , HP.aria_ "orientation" "vertical"
                    , HP.aria_ "label" (ms msgs.editorToolsUi.splitResizerAriaLabel)
                    , HP.aria_ "valuemin" (ms (Txt.pack (show minSplitRatioPercent)))
                    , HP.aria_ "valuemax" (ms (Txt.pack (show maxSplitRatioPercent)))
                    , HP.aria_ "valuenow" (ms ratioTxt)
                    , HP.aria_ "valuetext" (ms (ratioTxt <> "%"))
                    , HP.title_ (ms msgs.editorToolsUi.splitResizerTitle)
                    , textProp "tabindex" "0"
                    , textProp "data-split-resizer" "true"
                    ]
                    [ H.span_ [ HP.class_ "tt-split-resizer-grip", HP.aria_ "hidden" "true" ] [] ]
        | otherwise =
            H.div_ [ HP.class_ "tt-slot-empty" ] []

    workspaceClass :: Text
    workspaceClass =
        let baseClass :: Text
            baseClass = case state.editorViewMode of
                ModeEdit    -> "tt-workspace tt-workspace-edit"
                ModeSplit   -> "tt-workspace tt-workspace-split"
                ModePreview -> "tt-workspace tt-workspace-preview"
        in  if isOutlineVisible
                then baseClass <> " tt-workspace-has-outline"
                else baseClass

    shouldRenderPreview :: Bool
    shouldRenderPreview =
        state.draft.format == FormatMarkdown && state.editorViewMode /= ModeEdit

    viewMarkdownContent :: View () () ClientState ClientAction
    viewMarkdownContent =
        let rawBody :: Text
            rawBody = toText state.draft.body

            blocks :: [LocatedMarkdownBlock]
            blocks = case state.editorViewMode of
                -- 分割モード中はデバウンス更新を尊重し、キャッシュ済み AST をそのまま描画する。
                -- ただし未キャッシュ初期状態 (テスト等で直接 ModeSplit を構築した場合) のみフォールバックする。
                ModeSplit
                    | not state.hasCachedPreview
                        && not (Txt.null rawBody) -> parseMarkdownLocated rawBody
                    | otherwise                   -> state.cachedPreviewBlocks
                _
                    | state.cachedPreviewSource == rawBody -> state.cachedPreviewBlocks
                    | otherwise                            -> parseMarkdownLocated rawBody
        in  if null blocks && Txt.null (Txt.strip rawBody)
                then H.p_ [ HP.class_ "tt-empty" ] [ text (ms msgs.previewEmptyHint) ]
                else
                    let (visibleBlocks, remainingBlocks) = splitAt state.previewRenderLimit blocks
                        isTruncated :: Bool
                        isTruncated = not (null remainingBlocks)
                        codeCopyCfg :: CodeBlockCopyConfig ClientAction
                        codeCopyCfg = CodeBlockCopyConfig
                            { copyLabel     = msgs.actionCopyCode
                            , copyAriaLabel = msgs.actionCopyCodeAria
                            , onCopy        = CopyPreviewCode
                            }
                        isVerticalPreview :: Bool
                        isVerticalPreview =
                            state.displaySettings.previewWritingDirection == WritingVertical
                    in  H.div_ [ HP.class_ "tt-preview-content-wrap" ]
                            ( renderLocatedMarkdownBlocksWithOptions (Just codeCopyCfg) isVerticalPreview visibleBlocks
                            : [ H.div_ [ HP.class_ "tt-truncate-bar" ]
                                    [ H.span_ [] [ text (ms msgs.previewTruncatedNotice) ]
                                    , H.div_ [ HP.class_ "tt-truncate-actions" ]
                                        [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , HE.onClick (ExpandPreviewBlocks False)
                                            ]
                                            [ text (ms msgs.actionShowMoreContent) ]
                                        , H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                            , textProp "data-preview-expand-all" "true"
                                            , HE.onClick (ExpandPreviewBlocks True)
                                            ]
                                            [ text (ms msgs.actionShowAllContent) ]
                                        ]
                                    ]
                              | isTruncated
                              ]
                            )

-- | Markdown 見出しのライブアウトラインサブパネル。
-- 現在カーソル行が属する見出しを強調し、クリック／タップで該当行・プレビューアンカーへジャンプする。
viewOutlinePanel :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewOutlinePanel msgs state =
    H.aside_
        [ HP.class_ "tt-outline-panel"
        , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
        ]
        [ H.div_ [ HP.class_ "tt-outline-header" ]
            [ H.div_ [ HP.class_ "tt-outline-title-wrap" ]
                [ H.h2_ [ HP.class_ "tt-outline-title" ]
                    [ text (ms toolsUi.outlinePanelHeading) ]
                , H.span_ [ HP.class_ "tt-outline-count" ]
                    [ text (ms (Txt.pack (show (length headings)))) ]
                ]
            , H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-outline-close-btn"
                , HP.aria_ "label" (ms toolsUi.actionCloseOutline)
                , HP.title_ (ms toolsUi.actionCloseOutline)
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick CloseOutlinePanel
                ]
                [ text (ms msgs.actionDismissError) ]
            ]
        , if null headings
            then H.p_ [ HP.class_ "tt-outline-empty" ]
                [ text (ms toolsUi.outlineEmptyHint) ]
            else H.nav_
                [ HP.class_ "tt-outline-nav"
                , HP.aria_ "label" (ms toolsUi.outlinePanelAriaLabel)
                ]
                [ H.ul_ [ HP.class_ "tt-outline-list" ]
                    (zipWith (viewOutlineItem activeIdx) [0 :: Int ..] headings)
                ]
        ]
  where
    toolsUi :: EditorToolsMessages
    toolsUi = msgs.editorToolsUi

    rawBody :: Text
    rawBody = toText state.draft.body

    headings :: [OutlineHeading]
    headings
        | state.hasCachedOutline = state.cachedOutlineHeadings
        | otherwise              = extractOutlineHeadings (parseMarkdownLocated rawBody)

    activeIdx :: Maybe Int
    activeIdx = activeOutlineHeadingIndex state.editorStats.cursorLine headings

    viewOutlineItem :: Maybe Int -> Int -> OutlineHeading -> View () () ClientState ClientAction
    viewOutlineItem mActive idx heading =
        let isActive :: Bool
            isActive = mActive == Just idx

            clampedLevel :: Int
            clampedLevel = max 1 (min 6 heading.level)

            displayText :: Text
            displayText =
                if Txt.null (Txt.strip heading.title)
                    then toolsUi.outlineUntitledHeading
                    else heading.title

            lineLabel :: Text
            lineLabel = toolsUi.outlineLinePrefix <> Txt.pack (show heading.sourceLine)

            btnClass :: Text
            btnClass =
                "tt-outline-item tt-outline-level-"
                    <> Txt.pack (show clampedLevel)
                    <> if isActive then " tt-outline-item-active" else ""
        in  H.li_ [ HP.class_ "tt-outline-li" ]
                [ H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnClass)
                      , HP.title_ (ms (displayText <> " (" <> lineLabel <> ")"))
                      , textProp "data-outline-line" (ms (Txt.pack (show heading.sourceLine)))
                      , textProp "data-outline-level" (ms (Txt.pack (show clampedLevel)))
                      , textProp "data-keep-editor-focus" "true"
                      , HE.onClick (JumpToOutlineHeading heading.sourceLine heading.anchorId)
                      ] <> [ HP.aria_ "current" "location" | isActive ]
                    )
                    [ H.span_ [ HP.class_ "tt-outline-item-text" ]
                        [ text (ms displayText) ]
                    , H.span_ [ HP.class_ "tt-outline-item-line" ]
                        [ text (ms lineLabel) ]
                    ]
                ]

viewEditorStatusBar :: UiMessages -> ClientState -> Bool -> View () () ClientState ClientAction
viewEditorStatusBar msgs state readOnly =
    H.footer_ [ HP.class_ (ms statusBarClass) ]
        [ H.div_ [ HP.class_ "tt-status-metrics" ]
            ( macroRecordingIndicator
                <> revisionBadge
                <> [ H.span_ [ HP.class_ "tt-status-metric" ]
                        [ text (ms (showInt stats.lineCount <> msgs.statsLinesUnit)) ]
                   , H.button_
                        [ HP.type_ "button"
                        , HP.class_ (ms statsTriggerClass)
                        , HP.aria_ "label" (ms statsTriggerAria)
                        , HP.aria_ "haspopup" "dialog"
                        , HP.aria_ "controls" "tt-stats-popover"
                        , HP.aria_ "expanded" (if state.statsPopoverOpen then "true" else "false")
                        , HP.title_ (ms statsUi.statsDetailButtonAria)
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick ToggleStatsPopover
                        ]
                        ( [ H.span_ [ HP.class_ "tt-status-metric tt-status-chars" ]
                                [ text (ms charsMetricText) ]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-status-metric tt-status-selection" ]
                                    [ text (ms selectionMetricText) ]
                               | stats.selectedCodePoints > 0
                               ]
                            <> goalStatusPill
                        )
                   , H.span_
                        [ HP.class_ "tt-status-metric tt-status-cursor"
                        , HP.title_ (ms cursorFullText)
                        ]
                        [ H.span_ [ HP.class_ "tt-label-full" ] [ text (ms (msgs.statsCursorPrefix <> " ")) ]
                        , text (ms cursorCoordText)
                        ]
                   ]
                <> draftSyncIndicator
            )
        , viewExtensionQuickActions msgs state readOnly enabledCommands extExpanded
        ]
  where
    stats :: EditorStats
    stats = state.editorStats

    statsUi :: WritingStatsMessages
    statsUi = msgs.writingStatsUi

    showInt :: Int -> Text
    showInt = Txt.pack . show

    statsTriggerClass :: Text
    statsTriggerClass =
        if state.statsPopoverOpen
            then "tt-stats-trigger-btn tt-stats-trigger-open"
            else "tt-stats-trigger-btn"

    charsMetricText :: Text
    charsMetricText = showInt stats.codePointCount <> msgs.statsCharsUnit

    selectionMetricText :: Text
    selectionMetricText = statsUi.statsSelectionPrefix <> " " <> showInt stats.selectedCodePoints

    mGoalPillInfo :: Maybe (Text, Text)
    mGoalPillInfo = case currentDocWritingGoal state of
        Nothing -> Nothing
        Just goalChars ->
            let pct :: Int
                pct = computeGoalProgressPercent state.cachedWritingStats.netBodyChars goalChars
                achieved :: Bool
                achieved = pct >= 100
                pillClass :: Text
                pillClass =
                    if achieved
                        then "tt-status-metric tt-status-goal tt-status-goal-done"
                        else "tt-status-metric tt-status-goal"
                pillText :: Text
                pillText =
                    if achieved
                        then showInt pct <> "% " <> statsUi.statsGoalAchieved
                        else showInt pct <> "%"
            in  Just (pillClass, pillText)

    statsTriggerAria :: Text
    statsTriggerAria =
        let visibleParts :: [Text]
            visibleParts =
                [ charsMetricText ]
                    <> [ selectionMetricText | stats.selectedCodePoints > 0 ]
                    <> [ pillText | Just (_, pillText) <- [mGoalPillInfo] ]
        in  Txt.intercalate " " visibleParts <> "（" <> statsUi.statsDetailButtonAria <> "）"

    goalStatusPill :: [View () () ClientState ClientAction]
    goalStatusPill = case mGoalPillInfo of
        Nothing -> []
        Just (pillClass, pillText) ->
            [ H.span_ [ HP.class_ (ms pillClass) ]
                [ text (ms pillText) ]
            ]

    cursorCoordText :: Text
    cursorCoordText = showInt stats.cursorLine <> ":" <> showInt stats.cursorCol

    cursorFullText :: Text
    cursorFullText = msgs.statsCursorPrefix <> " " <> cursorCoordText

    enabledCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    enabledCommands = visibleExtensionQuickCommands state

    extExpanded :: Bool
    extExpanded = isExtQuickBarExpanded state

    statusBarClass :: Text
    statusBarClass
        | null enabledCommands = "tt-statusbar tt-statusbar-no-ext"
        | extExpanded          = "tt-statusbar tt-statusbar-ext-expanded"
        | otherwise            = "tt-statusbar tt-statusbar-ext-collapsed"

    revisionBadge :: [View () () ClientState ClientAction]
    revisionBadge = case state.selectedDocument of
        Nothing  -> []
        Just doc ->
            [ H.span_ [ HP.class_ "tt-rev-status-badge" ]
                [ text (ms ("r" <> toText doc.revision)) ]
            ]

    macroRecordingIndicator :: [View () () ClientState ClientAction]
    macroRecordingIndicator
        | not state.macroUiState.macroRecording = []
        | otherwise =
            let ui :: MacroUiMessages
                ui = msgs.macroUi
                stepTxt :: Text
                stepTxt = showInt state.macroUiState.macroStepCount <> ui.recStepsSuffix
            in  [ H.span_ [ HP.class_ "tt-macro-rec-indicator", HP.role_ "status" ]
                    [ H.span_ [ HP.class_ "tt-macro-rec-dot", HP.aria_ "hidden" "true" ] []
                    , H.strong_ [ HP.class_ "tt-macro-rec-label" ] [ text (ms ui.recIndicatorLabel) ]
                    , H.span_ [ HP.class_ "tt-macro-rec-count" ] [ text (ms stepTxt) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs tt-macro-rec-stop-btn"
                        , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts ui.actionStopRecord ScMacroToggleRecord))
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick StopMacroRecording
                        ]
                        [ text (ms ui.actionStopRecord) ]
                    ]
                ]

    draftSyncIndicator :: [View () () ClientState ClientAction]
    draftSyncIndicator
        | readOnly = []
        | otherwise = case state.draftSyncState of
            DraftSyncIdle -> []
            DraftSyncPending ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-pending", HP.role_ "status" ]
                    [ text (ms msgs.draftStatePending) ]
                ]
            DraftSyncSaved{} ->
                [ H.span_ [ HP.class_ "tt-draft-status tt-draft-status-saved", HP.role_ "status" ]
                    [ text (ms msgs.draftStateSaved) ]
                ]
            DraftSyncFailed detail ->
                [ H.span_
                    [ HP.class_ "tt-draft-status tt-draft-status-failed"
                    , HP.role_ "alert"
                    , HP.title_ (ms (msgs.errDraftStoragePrefix <> ": " <> detail))
                    ]
                    [ text (ms msgs.draftStateFailed) ]
                ]

viewWritingStatsPopover :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewWritingStatsPopover msgs state
    | not state.statsPopoverOpen = H.div_ [ HP.class_ "tt-slot-empty" ] []
    | otherwise =
        H.div_ [ HP.class_ "tt-stats-popover-layer" ]
            [ H.div_
                [ HP.class_ "tt-stats-backdrop"
                , HE.onClick CloseStatsPopover
                ]
                []
            , H.section_
                [ HP.id_ "tt-stats-popover"
                , HP.class_ "tt-stats-popover"
                , HP.role_ "dialog"
                , HP.aria_ "label" (ms ui.statsPopoverTitle)
                ]
                [ H.div_ [ HP.class_ "tt-stats-popover-head" ]
                    [ H.h3_ [ HP.class_ "tt-stats-popover-title" ]
                        [ text (ms ui.statsPopoverTitle) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-stats-close-btn"
                        , HP.aria_ "label" (ms ui.statsCloseAria)
                        , HP.title_ (ms ui.statsCloseAria)
                        , textProp "data-stats-popover-close" "true"
                        , HE.onClick CloseStatsPopover
                        ]
                        [ text "×" ]
                    ]
                , H.dl_ [ HP.class_ "tt-stats-grid" ]
                    ( [ statRow "tt-stats-row tt-stats-row-selection" ui.statsRowSelection (formatCount stats.selectedCodePoints <> msgs.statsCharsUnit)
                      | stats.selectedCodePoints > 0
                      ]
                        <> [ statRow "tt-stats-row" ui.statsRowTotalChars (formatCount wStats.totalCodePoints <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row" ui.statsRowNoSpaceChars (formatCount wStats.nonWhitespaceChars <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row tt-stats-row-emphasis" ui.statsRowNetBodyChars (formatCount wStats.netBodyChars <> msgs.statsCharsUnit)
                           , statRow "tt-stats-row" ui.statsRowManuscript400 manuscriptLabel
                           , statRow "tt-stats-row" ui.statsRowReadingTime readingTimeLabel
                           ]
                    )
                , H.div_ [ HP.class_ "tt-stats-goal-section" ]
                    ( [ H.div_ [ HP.class_ "tt-stats-goal-head" ]
                            [ H.label_ [ HP.class_ "tt-stats-goal-label", HP.for_ "tt-stats-goal-input" ]
                                [ text (ms ui.statsGoalLabel) ]
                            , H.span_ [ HP.class_ "tt-stats-goal-basis" ]
                                [ text (ms ui.statsGoalBasisNote) ]
                            ]
                      ]
                        <> goalProgressView
                        <> [ H.form_
                                [ HP.class_ "tt-stats-goal-form"
                                , HE.onSubmit ApplyWritingGoal
                                ]
                                ( [ H.input_
                                        ( [ HP.id_ "tt-stats-goal-input"
                                          , HP.type_ "text"
                                          , textProp "inputmode" "numeric"
                                          , HP.class_ "tt-input tt-stats-goal-input"
                                          , HP.placeholder_ (ms ui.statsGoalPlaceholder)
                                          , HP.value_ (ms state.goalInput)
                                          , HE.onInput (UpdateWritingGoalInput . fromMisoString)
                                          ]
                                            <> [ HP.aria_ "invalid" "true"
                                               | isJust state.goalInputError
                                               ]
                                            <> [ HP.aria_ "describedby" "tt-stats-goal-error"
                                               | isJust state.goalInputError
                                               ]
                                        )
                                  , H.button_
                                        [ HP.type_ "submit"
                                        , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                        ]
                                        [ text (ms ui.statsGoalApply) ]
                                  ]
                                    <> [ H.button_
                                            [ HP.type_ "button"
                                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                            , HE.onClick ClearWritingGoal
                                            ]
                                            [ text (ms ui.statsGoalClear) ]
                                       | isJust mGoal
                                       ]
                                )
                           , H.div_ [ HP.class_ "tt-stats-goal-presets" ]
                                (map presetBtn [2000, 5000, 10000])
                           ]
                        <> [ H.p_
                                [ HP.id_ "tt-stats-goal-error"
                                , HP.class_ "tt-field-error tt-stats-goal-error"
                                , HP.role_ "alert"
                                ]
                                [ text (ms errTxt) ]
                           | Just errTxt <- [state.goalInputError]
                           ]
                    )
                ]
            ]
  where
    ui :: WritingStatsMessages
    ui = msgs.writingStatsUi

    stats :: EditorStats
    stats = state.editorStats

    wStats :: WritingStats
    wStats = state.cachedWritingStats

    mGoal :: Maybe Int
    mGoal = currentDocWritingGoal state

    statRow :: Text -> Text -> Text -> View () () ClientState ClientAction
    statRow rowCls labelTxt valueTxt =
        H.div_ [ HP.class_ (ms rowCls) ]
            [ H.dt_ [ HP.class_ "tt-stats-term" ] [ text (ms labelTxt) ]
            , H.dd_ [ HP.class_ "tt-stats-val" ] [ text (ms valueTxt) ]
            ]

    manuscriptLabel :: Text
    manuscriptLabel =
        formatCount wStats.manuscriptPages400
            <> ui.statsManuscriptPageUnit
            <> ui.statsManuscriptLinesPrefix
            <> formatCount wStats.manuscriptLines20
            <> ui.statsManuscriptLinesSuffix

    readingTimeLabel :: Text
    readingTimeLabel
        | wStats.readingTimeMinutes <= 0 = "0" <> ui.statsReadingMinUnit
        | otherwise =
            ui.statsReadingApproxPrefix
                <> formatCount wStats.readingTimeMinutes
                <> ui.statsReadingMinUnit

    goalProgressView :: [View () () ClientState ClientAction]
    goalProgressView = case mGoal of
        Nothing -> []
        Just goalChars ->
            let pct :: Int
                pct = computeGoalProgressPercent wStats.netBodyChars goalChars
                barVal :: Int
                barVal = min 100 (max 0 pct)
                achieved :: Bool
                achieved = pct >= 100
                summaryText :: Text
                summaryText =
                    formatCount wStats.netBodyChars
                        <> " / "
                        <> formatCount goalChars
                        <> msgs.statsCharsUnit
                        <> " ("
                        <> Txt.pack (show pct)
                        <> "%)"
                progressCls :: Text
                progressCls =
                    if achieved
                        then "tt-stats-goal-progress tt-stats-goal-progress-done"
                        else "tt-stats-goal-progress"
            in  [ H.div_ [ HP.class_ "tt-stats-goal-progress-wrap" ]
                    [ H.div_ [ HP.class_ "tt-stats-goal-progress-meta" ]
                        ( [ H.span_ [ HP.class_ "tt-stats-goal-summary" ] [ text (ms summaryText) ] ]
                            <> [ H.span_ [ HP.class_ "tt-stats-goal-achieved" ] [ text (ms ui.statsGoalAchieved) ]
                               | achieved
                               ]
                        )
                    , H.progress_
                        [ HP.class_ (ms progressCls)
                        , HP.value_ (ms (Txt.pack (show barVal)))
                        , HP.max_ "100"
                        , HP.aria_ "label" (ms ui.statsGoalLabel)
                        , HP.aria_ "valuetext" (ms summaryText)
                        ]
                        []
                    ]
                ]

    presetBtn :: Int -> View () () ClientState ClientAction
    presetBtn n =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (if mGoal == Just n then "tt-btn tt-btn-primary tt-btn-xs tt-stats-preset-btn" else "tt-btn tt-btn-secondary tt-btn-xs tt-stats-preset-btn")
            , HP.aria_ "pressed" (if mGoal == Just n then "true" else "false")
            , HE.onClick (SetWritingGoalPreset n)
            ]
            [ text (ms (formatCount n)) ]

    formatCount :: Int -> Text
    formatCount n
        | n < 0     = "-" <> formatNonNeg (abs n)
        | otherwise = formatNonNeg n

    formatNonNeg :: Int -> Text
    formatNonNeg n =
        let digits :: Text
            digits = Txt.pack (show n)
            revGroups :: Text -> [Text]
            revGroups s
                | Txt.length s <= 3 = [s]
                | otherwise         = Txt.take 3 s : revGroups (Txt.drop 3 s)
        in  Txt.reverse (Txt.intercalate "," (revGroups (Txt.reverse digits)))

visibleExtensionQuickCommands :: ClientState -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
visibleExtensionQuickCommands state =
    [ (entry, cmd)
    | entry <- state.extensionCatalog
    , Set.member entry.metadata.extensionId state.enabledExtensions
    , cmd <- take 1 entry.commands
    , not cmd.markdownOnly || state.draft.format == FormatMarkdown
    ]

viewExtensionQuickActions ::
       UiMessages
    -> ClientState
    -> Bool
    -> [(ExtensionCatalogEntry, ExtensionCommandInfo)]
    -> Bool
    -> View () () ClientState ClientAction
viewExtensionQuickActions msgs state readOnly enabledCommands isExpanded =
    case enabledCommands of
        []   -> H.div_ [ HP.class_ "tt-slot-empty" ] []
        cmds ->
            H.div_ [ HP.class_ (ms barClass) ]
                ( toggleButton
                : [ H.div_ [ HP.class_ "tt-ext-bar-actions" ] (map cmdButton cmds)
                  | isExpanded
                  ]
                )
  where
    isBusy :: Bool
    isBusy = isJust state.savingDocument || isJust state.mutatingDocumentId || isJust state.restoringRevisionDoc

    barClass :: Text
    barClass =
        if isExpanded
            then "tt-ext-bar tt-ext-bar-expanded"
            else "tt-ext-bar tt-ext-bar-collapsed"

    toggleAriaLabel :: Text
    toggleAriaLabel =
        if isExpanded then msgs.actionHideExtQuickBar else msgs.actionShowExtQuickBar

    toggleIcon :: Text
    toggleIcon =
        if isExpanded then msgs.extQuickBarToggleOpenIcon else msgs.extQuickBarToggleClosedIcon

    toggleBtnClass :: Text
    toggleBtnClass =
        if isExpanded
            then "tt-btn tt-btn-ghost tt-btn-xs tt-ext-bar-toggle tt-btn-active"
            else "tt-btn tt-btn-ghost tt-btn-xs tt-ext-bar-toggle"

    toggleButton :: View () () ClientState ClientAction
    toggleButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (ms toggleBtnClass)
            , HP.aria_ "label" (ms toggleAriaLabel)
            , HP.title_ (ms toggleAriaLabel)
            , HP.aria_ "expanded" (if isExpanded then "true" else "false")
            , textProp "data-keep-editor-focus" "true"
            , HE.onClick ToggleExtQuickBar
            ]
            ( viewAdaptiveLabel msgs.extensionsHeading msgs.extensionsHeadingCompact
                <> [ H.span_ [ HP.class_ "tt-ext-toggle-icon", HP.aria_ "hidden" "true" ]
                        [ text (ms toggleIcon) ]
                   ]
            )

    cmdButton :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    cmdButton (entry, cmd) =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-ext-cmd-btn"
              , HP.title_ (ms (localizeCommandDescription msgs entry.metadata.extensionId cmd))
              , HE.onClick (RunExtensionCommand entry.metadata.extensionId cmd.commandId)
              ] <> disabledAttr (readOnly || isBusy)
            )
            [ text (ms (localizeCommandLabel msgs entry.metadata.extensionId cmd)) ]

viewModals :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewModals msgs state =
    H.div_ [ HP.class_ "tt-modals" ]
        ( authModals
            <> [ if state.versionInfo.modalOpen
                    then viewVersionInfoModal msgs state
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
               ]
        )
  where
    authModals :: [View () () ClientState ClientAction]
    authModals = case state.authState of
        AuthAuthenticated{} -> workspaceModals
        AuthOfflineCached{} -> workspaceModals
        _                   -> []

    workspaceModals :: [View () () ClientState ClientAction]
    workspaceModals =
        [ case state.pendingNavigation of
                Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just NavLogout ->
                    let hasPendingOrConflicts :: Bool
                        hasPendingOrConflicts =
                            not (Map.null state.pendingSaves)
                                || not (Map.null state.syncConflicts)

                        hasStoredOrOrphanedDrafts :: Bool
                        hasStoredOrOrphanedDrafts =
                            not (Map.null state.storedDrafts)
                                || not (Map.null state.orphanedDrafts)

                        isDirty :: Bool
                        isDirty = isCurrentDocumentDirty state

                        isOfflineLogout :: Bool
                        isOfflineLogout =
                            state.networkStatus == NetworkOffline
                                || case state.authState of
                                    AuthOfflineCached{} -> True
                                    _                   -> False
                    in  if isOfflineLogout
                            then viewConfirmModal
                                msgs.confirmOfflineLogoutTitle
                                (if isDirty || hasPendingOrConflicts || hasStoredOrOrphanedDrafts
                                    then msgs.confirmOfflineLogoutUnsyncedBody
                                    else msgs.confirmOfflineLogoutBody)
                                msgs.actionOfflineLocalLogout
                                msgs.actionCancel
                                ConfirmDiscardNavigation
                                CancelPendingNavigation
                                "tt-btn tt-btn-danger"
                            else if isDirty
                                then viewUnsavedNavModal
                                    msgs.confirmUnsavedTitle
                                    (if hasPendingOrConflicts then msgs.confirmUnsavedLogoutPendingBody else msgs.confirmUnsavedLogoutBody)
                                    msgs.actionSaveAndLogout
                                    msgs.actionDiscardAndLogout
                                    msgs.actionCancel
                                else if hasPendingOrConflicts || hasStoredOrOrphanedDrafts
                                    then viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutPendingOnlyBody
                                        msgs.actionLogoutAnyway
                                        msgs.actionCancel
                                        ConfirmDiscardNavigation
                                        CancelPendingNavigation
                                        "tt-btn tt-btn-danger"
                                    else viewConfirmModal
                                        msgs.confirmLogoutPendingTitle
                                        msgs.confirmLogoutCleanBody
                                        msgs.actionLogout
                                        msgs.actionCancel
                                        ConfirmDiscardNavigation
                                        CancelPendingNavigation
                                        "tt-btn tt-btn-primary"
                Just _ ->
                    viewUnsavedNavModal
                        msgs.confirmUnsavedTitle
                        msgs.confirmUnsavedBody
                        msgs.actionSaveAndContinue
                        msgs.actionDiscardAndContinue
                        msgs.actionCancel
            , case state.confirmSoftDelete of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just docId ->
                    if isLocalDocumentId docId
                        then viewConfirmModal
                            msgs.confirmLocalDeleteTitle
                            msgs.confirmLocalDeleteBody
                            msgs.actionConfirmLocalDelete
                            msgs.actionCancel
                            (ConfirmSoftDeleteDocument docId)
                            CancelSoftDeleteDocument
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmSoftDeleteTitle
                            msgs.confirmSoftDeleteBody
                            msgs.actionConfirmSoftDelete
                            msgs.actionCancel
                            (ConfirmSoftDeleteDocument docId)
                            CancelSoftDeleteDocument
                            "tt-btn tt-btn-danger"
            , case state.confirmPermanentDelete of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just docId ->
                    if isLocalDocumentId docId
                        then viewConfirmModal
                            msgs.confirmLocalDeleteTitle
                            msgs.confirmLocalDeleteBody
                            msgs.actionConfirmLocalDelete
                            msgs.actionCancel
                            (ConfirmPermanentDelete docId)
                            CancelPermanentDelete
                            "tt-btn tt-btn-danger"
                        else viewConfirmModal
                            msgs.confirmPermanentDelTitle
                            msgs.confirmPermanentDelBody
                            msgs.actionConfirmPermanentDel
                            msgs.actionCancel
                            (ConfirmPermanentDelete docId)
                            CancelPermanentDelete
                            "tt-btn tt-btn-danger"
            , if state.confirmEmptyTrash
                then
                    let hasTrashFilter :: Bool
                        hasTrashFilter = hasActiveFilters state.filterState
                    in  viewConfirmModal
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashTitle else msgs.confirmEmptyTrashTitle)
                            (if hasTrashFilter then msgs.confirmEmptyFilteredTrashBody else msgs.confirmEmptyTrashBody)
                            (if hasTrashFilter then msgs.actionConfirmEmptyFilteredTrash else msgs.actionConfirmEmptyTrash)
                            msgs.actionCancel
                            ConfirmEmptyTrash
                            CancelEmptyTrash
                            "tt-btn tt-btn-danger"
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , case state.revisionHistory.confirmRestoreRev of
                Nothing    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just revNo ->
                    viewConfirmModal
                        msgs.confirmRestoreRevTitle
                        msgs.confirmRestoreRevBody
                        msgs.actionConfirmRestoreRev
                        msgs.actionCancel
                        (ConfirmRestoreRevision revNo)
                        CancelRestoreRevision
                        "tt-btn tt-btn-primary"
            , case state.conflictMerge of
                Nothing         -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                Just mergeState -> viewConflictMergeModal msgs state.lastError mergeState
            , case (state.accountSettings.accountModalOpen, currentAuthSession state) of
                (True, Just session) -> viewAccountSettingsModal msgs state session.user state.accountSettings
                _                    -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.commandPaletteOpen && isJust (currentUserProfile state)
                then viewCommandPaletteModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.exportModalOpen && isJust state.selectedDocument
                then viewExportModal msgs state.draft.format state.exportOptions
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.backupZip.backupModalOpen && isJust (currentUserProfile state)
                then viewBackupZipModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , case (state.diffBeforeSave.diffModalOpen, state.selectedDocument) of
                (True, Just doc) -> viewDiffBeforeSaveModal msgs state doc
                _                -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.shortcutsModalOpen
                then viewShortcutsHelpModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.macroUiState.macroRepeatModalOpen && isJust state.selectedDocument
                then viewMacroRepeatModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
            , if state.macroUiState.macroManagerModalOpen
                then viewMacroManagerModal msgs state
                else H.div_ [ HP.class_ "tt-slot-empty" ] []
        ]

viewVersionInfoModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewVersionInfoModal msgs state =
    let vui :: VersionUiMessages
        vui = msgs.versionUi

        vi :: VersionInfoModalState
        vi = state.versionInfo

        clientInfo :: ClientBuildInfo
        clientInfo = vi.clientBuildInfo

        sw :: ServiceWorkerStatus
        sw = vi.swStatus

        tzOffset :: Int
        tzOffset = state.tzOffsetMinutes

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
                VersionNotComparable -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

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
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
                                      , HE.onClick ConfirmRebuildAppCache
                                      ] <> disabledAttr isBusy
                                    )
                                    [ text (ms vui.versionRebuildConfirmAction) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-cancel-btn"
                                    , HE.onClick CancelRebuildAppCache
                                    ]
                                    [ text (ms vui.versionRebuildCancelAction) ]
                                ]
                           ]
                    )
                else H.div_ [ HP.class_ "tt-slot-empty" ] []

        cacheRebuildOutcomeView :: View () () ClientState ClientAction
        cacheRebuildOutcomeView = case vi.cacheRebuildOutcome of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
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
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms vui.versionModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseVersionInfoModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-version-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms vui.versionModalTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body tt-version-lead" ] [ text (ms vui.versionModalLead) ]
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
                              , HE.onClick TriggerSwUpdateCheck
                              ] <> disabledAttr isBusy
                            )
                            [ text (ms (if vi.isCheckingSw then vui.versionActionCheckingSwUpdate else vui.versionActionCheckSwUpdate)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-version-cache-rebuild-btn"
                              , HE.onClick RequestRebuildAppCache
                              ] <> disabledAttr (isBusy || vi.confirmingCacheRebuild)
                            )
                            [ text (ms (if vi.isRebuildingCache then vui.versionActionRebuildingCache else vui.versionActionRebuildCache)) ]
                        ]
                    , cacheRebuildConfirmView
                    , swOutcomeView
                    , cacheRebuildOutcomeView
                    ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-version-refresh-btn"
                          , HE.onClick RefreshVersionInfo
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms vui.versionActionRefresh) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary"
                          , textProp "data-modal-close" "true"
                          , HE.onClick CloseVersionInfoModal
                          ] <> disabledAttr vi.isRebuildingCache
                        )
                        [ text (ms vui.versionActionClose) ]
                    ]
                ]
            ]

viewShortcutsHelpModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewShortcutsHelpModal msgs state =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms msgs.shortcutsModalTitle)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseShortcutsModal ] []
        , H.div_ [ HP.class_ (ms modalCardClass) ]
            ( [ H.div_ [ HP.class_ "tt-shortcuts-header" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.shortcutsModalTitle) ]
                    , H.div_ [ HP.class_ "tt-shortcuts-header-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-reset-all"
                                , HE.onClick (ShortcutEditorAct OpResetAll)
                                ]
                                [ text (ms scUi.shortcutsResetAll) ]
                          | canCustomize && not (Map.null state.customShortcuts)
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ (if isEditMode then "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-edit-toggle" else "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-edit-toggle")
                                    , HE.onClick (ShortcutEditorAct OpToggleEditMode)
                                    ]
                                    [ text (ms (if isEditMode then scUi.shortcutsEditModeDone else scUi.shortcutsEditModeEnter)) ]
                               | canCustomize
                               ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                                    , textProp "data-modal-close" "true"
                                    , HE.onClick CloseShortcutsModal
                                    ]
                                    [ text (ms msgs.shortcutsModalClose) ]
                               ]
                        )
                    ]
              , H.p_ [ HP.class_ "tt-modal-body tt-shortcuts-subtitle" ]
                    [ text (ms msgs.shortcutsModalSubtitle) ]
              ]
                <> [ H.div_
                        [ HP.class_ "tt-prefs-transfer-bar"
                        , HP.role_ "group"
                        , HP.aria_ "label" (ms pUi.transferBarAriaShortcuts)
                        ]
                        [ H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-export-btn"
                              , HE.onClick (ShortcutEditorAct OpExportShortcutsJson)
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms pUi.actionExportShortcutsJson) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-import-btn"
                              , HE.onClick (ShortcutEditorAct OpImportShortcutsJson)
                              ] <> disabledAttr state.isLoggingOut
                            )
                            [ text (ms pUi.actionImportShortcutsJson) ]
                        ]
                   | isJust (currentUserProfile state)
                   ]
                <> maybe [] renderTransferError state.shortcutsTransferError
                <> (if canCustomize then maybe [] renderValidationError state.shortcutEditor.validationError else [])
                <> (if canCustomize then maybe [] renderConflictBanner state.shortcutEditor.pendingConflict else [])
                <> [ H.div_ [ HP.class_ "tt-shortcuts-grid" ]
                        ( map renderSection (shortcutCatalogWithCustom msgs platform state.customShortcuts)
                            <> renderExtensionsSection
                        )
                   , H.p_ [ HP.class_ "tt-shortcuts-footer-note" ]
                        [ text (ms msgs.shortcutsBrowserReservedNote) ]
                   ]
            )
        ]
  where
    scUi :: ShortcutUiMessages
    scUi = msgs.shortcutUi

    pUi :: PrefsSyncUiMessages
    pUi = msgs.prefsSyncUi

    platform :: ShortcutPlatform
    platform = state.shortcutPlatform

    canCustomize :: Bool
    canCustomize = not (state.isNarrowViewport && state.hasCoarsePointer)

    isEditMode :: Bool
    isEditMode = canCustomize && state.shortcutEditor.isEditMode

    modalCardClass :: Text
    modalCardClass =
        if isEditMode
            then "tt-modal-card tt-shortcuts-modal tt-shortcuts-modal-editing"
            else "tt-modal-card tt-shortcuts-modal"

    renderTransferError :: Text -> [View () () ClientState ClientAction]
    renderTransferError errTxt =
        [ H.div_
            [ HP.class_ "tt-prefs-transfer-error"
            , HP.role_ "alert"
            ]
            [ text (ms errTxt) ]
        ]

    renderValidationError :: Text -> [View () () ClientState ClientAction]
    renderValidationError errTxt =
        [ H.div_
            [ HP.class_ "tt-shortcuts-error-box"
            , HP.role_ "alert"
            ]
            [ text (ms errTxt) ]
        ]

    describeTarget :: ShortcutTarget -> Text
    describeTarget (TargetBuiltin scId) = shortcutLabel msgs scId
    describeTarget (TargetExtension extId cmdId) =
        let found :: Maybe (ExtensionCatalogEntry, ExtensionCommandInfo)
            found = case
                [ (entry, cmd)
                | entry <- state.extensionCatalog
                , entry.metadata.extensionId == extId
                , cmd <- entry.commands
                , cmd.commandId == cmdId
                ] of
                (pair : _) -> Just pair
                []         -> Nothing

            baseName :: Text
            baseName = case found of
                Just (entry, cmd) ->
                    localizeCommandLabel msgs extId cmd
                        <> " (" <> localizeExtensionName msgs entry.metadata <> ")"
                Nothing ->
                    toText extId <> "/" <> toText cmdId

            inactiveSuffix :: Text
            inactiveSuffix =
                if Set.member extId state.enabledExtensions
                    then ""
                    else " [" <> scUi.shortcutsBadgeExtInactive <> "]"
        in  baseName <> inactiveSuffix

    renderConflictBanner :: PendingShortcutConflict -> [View () () ClientState ClientAction]
    renderConflictBanner pending =
        let chordLabel :: Text
            chordLabel = formatKeyChordDisplay platform pending.conflictChord

            conflictNames :: Text
            conflictNames = Txt.intercalate " / " (map describeTarget pending.conflictingTargets)
        in  [ H.div_
                [ HP.class_ "tt-shortcuts-conflict-box"
                , HP.role_ "alert"
                ]
                [ H.div_ [ HP.class_ "tt-shortcuts-conflict-msg" ]
                    [ text (ms scUi.shortcutsConflictPrefix)
                    , H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms chordLabel) ]
                    , text (ms (scUi.shortcutsConflictMid <> conflictNames <> scUi.shortcutsConflictSuffix))
                    ]
                , H.div_ [ HP.class_ "tt-shortcuts-conflict-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-shortcuts-conflict-confirm"
                        , HE.onClick (ShortcutEditorAct OpConfirmConflict)
                        ]
                        [ text (ms scUi.shortcutsActionConfirmOverwrite) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-shortcuts-conflict-cancel"
                        , HE.onClick (ShortcutEditorAct OpCancelConflict)
                        ]
                        [ text (ms scUi.shortcutsActionCancelRecord) ]
                    ]
                ]
            ]

    renderSection :: ShortcutSection -> View () () ClientState ClientAction
    renderSection sec =
        H.section_ [ HP.class_ "tt-shortcuts-section" ]
            [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms sec.title) ]
            , H.ul_ [ HP.class_ "tt-shortcuts-list" ]
                (map renderEntry sec.entries)
            ]

    renderEntry :: ShortcutEntry -> View () () ClientState ClientAction
    renderEntry entry =
        let target :: ShortcutTarget
            target = TargetBuiltin entry.shortcutId

            isRecording :: Bool
            isRecording = isEditMode && state.shortcutEditor.recordingTarget == Just target

            rowAttrs :: [Attribute ClientState ClientAction]
            rowAttrs =
                [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
                , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
                ]
                    <> [ textProp "data-shortcut-recording" "true" | isRecording ]

            statusBadges :: [View () () ClientState ClientAction]
            statusBadges =
                [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-disabled" ] [ text (ms scUi.shortcutsBadgeDisabled) ]
                | entry.isDisabled
                ]
                    <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-custom" ] [ text (ms scUi.shortcutsBadgeCustomized) ]
                       | entry.isCustomized && not entry.isDisabled
                       ]

            keysView :: [View () () ClientState ClientAction]
            keysView
                | isRecording =
                    [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                        [ text (ms scUi.shortcutsRecordingPrompt) ]
                    ]
                | entry.isDisabled && null entry.fixedKeys =
                    [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeDisabled) ] ]
                | otherwise =
                    renderEntryKeys entry.fixedKeys entry.customizableKeys

            editActions :: [View () () ClientState ClientAction]
            editActions
                | not isEditMode = []
                | isRecording =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-cancel"
                            , HE.onClick (ShortcutEditorAct OpCancelRecording)
                            ]
                            [ text (ms scUi.shortcutsActionCancelRecord) ]
                        ]
                    ]
                | otherwise =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-change"
                                , HE.onClick (ShortcutEditorAct (OpStartRecording target))
                                ]
                                [ text (ms scUi.shortcutsActionChange) ]
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-disable"
                                    , HE.onClick (ShortcutEditorAct (OpDisableTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionDisable) ]
                               | not entry.isDisabled
                               ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-reset"
                                    , HE.onClick (ShortcutEditorAct (OpResetTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionResetOne) ]
                               | entry.isCustomized
                               ]
                        )
                    ]

            noteViews :: [View () () ClientState ClientAction]
            noteViews =
                (case entry.note of
                    Nothing   -> []
                    Just note -> [ H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms note) ] ]
                )
                    <> [ H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsNoteIndentFixed) ]
                       | isEditMode && not (null entry.fixedKeys)
                       ]
        in  H.li_ rowAttrs
                ( [ H.div_ [ HP.class_ "tt-shortcuts-row-main" ]
                        [ H.span_ [ HP.class_ "tt-shortcuts-label" ]
                            (text (ms entry.label) : statusBadges)
                        , H.span_ [ HP.class_ "tt-shortcuts-keys" ] keysView
                        ]
                  ]
                    <> editActions
                    <> noteViews
                )

    renderEntryKeys :: [Text] -> [Text] -> [View () () ClientState ClientAction]
    renderEntryKeys [] customKs = renderKeys customKs
    renderEntryKeys fixedKs [] =
        renderKeys fixedKs
            <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-fixed" ] [ text (ms scUi.shortcutsBadgeFixed) ] ]
    renderEntryKeys fixedKs customKs =
        renderKeys fixedKs
            <> [ H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ] ]
            <> renderKeys customKs

    renderExtensionsSection :: [View () () ClientState ClientAction]
    renderExtensionsSection =
        let allExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
            allExtCommands =
                [ (entry, cmd)
                | entry <- state.extensionCatalog
                , cmd <- entry.commands
                ]

            visibleExtCommands :: [(ExtensionCatalogEntry, ExtensionCommandInfo)]
            visibleExtCommands
                | isEditMode = allExtCommands
                | otherwise =
                    filter
                        (\ (entry, cmd) ->
                            not (null (effectiveKeyChords platform state.customShortcuts (TargetExtension entry.metadata.extensionId cmd.commandId)))
                        )
                        allExtCommands
        in  [ H.section_ [ HP.class_ "tt-shortcuts-section tt-shortcuts-ext-section" ]
                [ H.h3_ [ HP.class_ "tt-shortcuts-section-title" ] [ text (ms scUi.shortcutsSectionExtensions) ]
                , if null visibleExtCommands
                    then H.p_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms scUi.shortcutsExtensionsEmpty) ]
                    else H.ul_ [ HP.class_ "tt-shortcuts-list" ] (map renderExtensionRow visibleExtCommands)
                ]
            | isEditMode || not (null visibleExtCommands)
            ]

    renderExtensionRow :: (ExtensionCatalogEntry, ExtensionCommandInfo) -> View () () ClientState ClientAction
    renderExtensionRow (entry, cmd) =
        let extId :: ExtensionId
            extId = entry.metadata.extensionId

            cmdId :: CommandId
            cmdId = cmd.commandId

            target :: ShortcutTarget
            target = TargetExtension extId cmdId

            chords :: [Text]
            chords = map (formatKeyChordDisplay platform) (effectiveKeyChords platform state.customShortcuts target)

            hasBinding :: Bool
            hasBinding = not (null chords)

            isEnabled :: Bool
            isEnabled = Set.member extId state.enabledExtensions

            isRecording :: Bool
            isRecording = isEditMode && state.shortcutEditor.recordingTarget == Just target

            rowAttrs :: [Attribute ClientState ClientAction]
            rowAttrs =
                [ HP.class_ (if isRecording then "tt-shortcuts-row tt-shortcuts-row-recording" else "tt-shortcuts-row")
                , textProp "data-shortcut-target" (ms (encodeShortcutTarget target))
                ]
                    <> [ textProp "data-shortcut-recording" "true" | isRecording ]

            lbl :: Text
            lbl = localizeCommandLabel msgs extId cmd

            extName :: Text
            extName = localizeExtensionName msgs entry.metadata

            badges :: [View () () ClientState ClientAction]
            badges =
                [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-custom" ] [ text (ms scUi.shortcutsBadgeCustomized) ]
                | hasBinding
                ]
                    <> [ H.span_ [ HP.class_ "tt-shortcuts-badge tt-shortcuts-badge-disabled" ] [ text (ms scUi.shortcutsBadgeExtInactive) ]
                       | not isEnabled
                       ]

            keysView :: [View () () ClientState ClientAction]
            keysView
                | isRecording =
                    [ H.span_ [ HP.class_ "tt-shortcuts-recording-pill" ]
                        [ text (ms scUi.shortcutsRecordingPrompt) ]
                    ]
                | hasBinding = renderKeys chords
                | otherwise =
                    [ H.span_ [ HP.class_ "tt-shortcuts-empty-key" ] [ text (ms scUi.shortcutsBadgeUnassigned) ] ]

            editActions :: [View () () ClientState ClientAction]
            editActions
                | not isEditMode = []
                | isRecording =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-cancel"
                            , HE.onClick (ShortcutEditorAct OpCancelRecording)
                            ]
                            [ text (ms scUi.shortcutsActionCancelRecord) ]
                        ]
                    ]
                | otherwise =
                    [ H.div_ [ HP.class_ "tt-shortcuts-row-actions" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-change"
                                , HE.onClick (ShortcutEditorAct (OpStartRecording target))
                                ]
                                [ text (ms scUi.shortcutsActionChange) ]
                          ]
                            <> [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs tt-shortcuts-btn-disable"
                                    , HE.onClick (ShortcutEditorAct (OpDisableTarget target))
                                    ]
                                    [ text (ms scUi.shortcutsActionClear) ]
                               | hasBinding
                               ]
                        )
                    ]
        in  H.li_ rowAttrs
                ( [ H.div_ [ HP.class_ "tt-shortcuts-row-main" ]
                        [ H.span_ [ HP.class_ "tt-shortcuts-label" ]
                            (text (ms lbl) : badges)
                        , H.span_ [ HP.class_ "tt-shortcuts-keys" ] keysView
                        ]
                  , H.div_ [ HP.class_ "tt-shortcuts-row-note" ] [ text (ms extName) ]
                  ]
                    <> editActions
                )

    renderKeys :: [Text] -> [View () () ClientState ClientAction]
    renderKeys []       = []
    renderKeys [k]      = [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ] ]
    renderKeys (k : ks) =
        H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ]
            : H.span_ [ HP.class_ "tt-shortcuts-key-sep" ] [ text "/" ]
            : renderKeys ks

viewExportModal ::
       UiMessages
    -> DocumentFormat
    -> ExportConversionOptions
    -> View () () ClientState ClientAction
viewExportModal msgs docFmt opts =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms msgs.exportModalTitle)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseExportModal ] []
        , H.div_ [ HP.class_ "tt-modal-card tt-export-modal" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.exportModalTitle) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.exportModalDesc) ]
            , H.div_ [ HP.class_ "tt-export-form" ]
                ( [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportTargetLabel) ]
                        , H.select_
                            [ HP.class_ "tt-select"
                            , HP.value_ (ms (encodeExportTarget opts.target))
                            , HE.onChange (SetExportTarget . decodeExportTarget . fromMisoString)
                            ]
                            [ targetOpt ExportOriginal      msgs.exportTargetOriginal
                            , targetOpt ExportHtml          msgs.exportTargetHtml
                            , targetOpt ExportNarou         msgs.exportTargetNarou
                            , targetOpt ExportKakuyomu      msgs.exportTargetKakuyomu
                            , targetOpt ExportAozora        msgs.exportTargetAozora
                            , targetOpt ExportPlainNoBouten msgs.exportTargetPlainNoBouten
                            ]
                        ]
                  ]
                    <> [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.editorToolsUi.exportHtmlWritingLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select tt-export-html-writing-select"
                                , HP.value_ (ms (encodeHtmlWriting opts.htmlWritingDirection))
                                , HE.onChange (SetExportHtmlWritingDirection . decodeHtmlWriting . fromMisoString)
                                ]
                                [ htmlWritingOpt HtmlWritingHorizontal msgs.editorToolsUi.exportHtmlWritingHorizontal
                                , htmlWritingOpt HtmlWritingVertical   msgs.editorToolsUi.exportHtmlWritingVertical
                                ]
                            ]
                       | opts.target == ExportHtml
                       ]
                    <> [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportHtmlBoutenLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select"
                                , HP.value_ (ms (encodeHtmlBouten opts.htmlBoutenStyle))
                                , HE.onChange (SetExportHtmlBoutenStyle . decodeHtmlBouten . fromMisoString)
                                ]
                                [ htmlBoutenOpt HtmlBoutenCss      msgs.exportHtmlBoutenCss
                                , htmlBoutenOpt HtmlBoutenRubyDots msgs.exportHtmlBoutenRubyDots
                                , htmlBoutenOpt HtmlBoutenStrip    msgs.exportHtmlBoutenStrip
                                ]
                            ]
                       | opts.target == ExportHtml
                       ]
                    <> [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.exportBoutenLabel) ]
                            , H.select_
                                [ HP.class_ "tt-select"
                                , HP.value_ (ms (encodeBoutenOption opts.boutenOption))
                                , HE.onChange (SetExportBoutenOption . decodeBoutenOption . fromMisoString)
                                ]
                                [ boutenOpt ExportBoutenPreset     msgs.exportBoutenPreset
                                , boutenOpt ExportBoutenKakuyomu   msgs.exportBoutenKakuyomu
                                , boutenOpt ExportBoutenRubyDots   msgs.exportBoutenRubyDots
                                , boutenOpt ExportBoutenAozoraNote msgs.exportBoutenAozoraNote
                                , boutenOpt ExportBoutenStrip      msgs.exportBoutenStrip
                                ]
                            ]
                       | isExternalTextTarget opts.target
                       ]
                    <> [ H.div_ [ HP.class_ "tt-export-checkbox-wrap" ]
                            [ H.label_ [ HP.class_ "tt-checkbox-row" ]
                                [ H.input_
                                    [ HP.type_ "checkbox"
                                    , HP.checked_ opts.stripMarkdown
                                    , HE.onChecked (const ToggleExportStripMarkdown)
                                    ]
                                , H.span_ [] [ text (ms msgs.exportStripMarkdownLabel) ]
                                ]
                            , H.p_ [ HP.class_ "tt-field-hint" ] [ text (ms msgs.exportStripMarkdownHint) ]
                            ]
                       | isExternalTextTarget opts.target && docFmt == FormatMarkdown
                       ]
                )
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick CloseExportModal
                    ]
                    [ text (ms msgs.actionCancel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-export-copy-btn"
                    , HE.onClick CopyConvertedExport
                    ]
                    [ text (ms msgs.actionCopyConvertedExport) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick ExecuteConvertedExport
                    ]
                    [ text (ms msgs.actionExecuteExport) ]
                ]
            ]
        ]
  where
    isExternalTextTarget :: ExportTarget -> Bool
    isExternalTextTarget ExportOriginal = False
    isExternalTextTarget ExportHtml     = False
    isExternalTextTarget _              = True

    targetOpt :: ExportTarget -> Text -> View () () ClientState ClientAction
    targetOpt tgt lbl =
        H.option_
            [ HP.value_ (ms (encodeExportTarget tgt))
            , HP.selected_ (opts.target == tgt)
            ]
            [ text (ms lbl) ]

    htmlBoutenOpt :: HtmlBoutenStyle -> Text -> View () () ClientState ClientAction
    htmlBoutenOpt st lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlBouten st))
            , HP.selected_ (opts.htmlBoutenStyle == st)
            ]
            [ text (ms lbl) ]

    htmlWritingOpt :: HtmlWritingDirection -> Text -> View () () ClientState ClientAction
    htmlWritingOpt dir lbl =
        H.option_
            [ HP.value_ (ms (encodeHtmlWriting dir))
            , HP.selected_ (opts.htmlWritingDirection == dir)
            ]
            [ text (ms lbl) ]

    boutenOpt :: ExportBoutenOption -> Text -> View () () ClientState ClientAction
    boutenOpt bo lbl =
        H.option_
            [ HP.value_ (ms (encodeBoutenOption bo))
            , HP.selected_ (opts.boutenOption == bo)
            ]
            [ text (ms lbl) ]

    encodeExportTarget :: ExportTarget -> Text
    encodeExportTarget ExportOriginal      = "original"
    encodeExportTarget ExportHtml          = "html"
    encodeExportTarget ExportNarou         = "narou"
    encodeExportTarget ExportKakuyomu      = "kakuyomu"
    encodeExportTarget ExportAozora        = "aozora"
    encodeExportTarget ExportPlainNoBouten = "plain_no_bouten"

    decodeExportTarget :: Text -> ExportTarget
    decodeExportTarget "original"        = ExportOriginal
    decodeExportTarget "html"            = ExportHtml
    decodeExportTarget "narou"           = ExportNarou
    decodeExportTarget "kakuyomu"        = ExportKakuyomu
    decodeExportTarget "aozora"          = ExportAozora
    decodeExportTarget "plain_no_bouten" = ExportPlainNoBouten
    decodeExportTarget _                 = ExportHtml

    encodeHtmlBouten :: HtmlBoutenStyle -> Text
    encodeHtmlBouten HtmlBoutenCss      = "css"
    encodeHtmlBouten HtmlBoutenRubyDots = "ruby_dots"
    encodeHtmlBouten HtmlBoutenStrip    = "strip"

    decodeHtmlBouten :: Text -> HtmlBoutenStyle
    decodeHtmlBouten "ruby_dots" = HtmlBoutenRubyDots
    decodeHtmlBouten "strip"     = HtmlBoutenStrip
    decodeHtmlBouten _           = HtmlBoutenCss

    encodeHtmlWriting :: HtmlWritingDirection -> Text
    encodeHtmlWriting HtmlWritingHorizontal = "horizontal"
    encodeHtmlWriting HtmlWritingVertical   = "vertical"

    decodeHtmlWriting :: Text -> HtmlWritingDirection
    decodeHtmlWriting "vertical" = HtmlWritingVertical
    decodeHtmlWriting _          = HtmlWritingHorizontal

    encodeBoutenOption :: ExportBoutenOption -> Text
    encodeBoutenOption ExportBoutenPreset     = "preset"
    encodeBoutenOption ExportBoutenKakuyomu   = "kakuyomu"
    encodeBoutenOption ExportBoutenRubyDots   = "ruby_dots"
    encodeBoutenOption ExportBoutenAozoraNote = "aozora_note"
    encodeBoutenOption ExportBoutenStrip      = "strip"

    decodeBoutenOption :: Text -> ExportBoutenOption
    decodeBoutenOption "kakuyomu"    = ExportBoutenKakuyomu
    decodeBoutenOption "ruby_dots"   = ExportBoutenRubyDots
    decodeBoutenOption "aozora_note" = ExportBoutenAozoraNote
    decodeBoutenOption "strip"       = ExportBoutenStrip
    decodeBoutenOption _             = ExportBoutenPreset

-- | JSON バックアップ復元インポートおよびフォルダ階層 ZIP 一括出力モーダル (M52)。
viewBackupZipModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewBackupZipModal msgs state =
    let bUi :: BackupZipUiMessages
        bUi = msgs.backupZipUi

        bz :: BackupZipModalState
        bz = state.backupZip

        isBusy :: Bool
        isBusy = bz.isZipExporting || bz.isRestoring

        isOfflineCtx :: Bool
        isOfflineCtx = state.networkStatus == NetworkOffline || isNothing (currentAuthSession state)

        scrimAttrs :: [Attribute ClientState ClientAction]
        scrimAttrs =
            HP.class_ "tt-modal-scrim"
                : [ HE.onClick CloseBackupZipModal | not isBusy ]

        zipProgressView :: View () () ClientState ClientAction
        zipProgressView = case bz.zipExportProgress of
            Just (doneCnt, totalCnt) | bz.isZipExporting ->
                renderProgressRow bUi.actionZipExporting doneCnt totalCnt CancelZipExport
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        restoreProgressView :: View () () ClientState ClientAction
        restoreProgressView = case bz.restoreProgress of
            Just (doneCnt, totalCnt) | bz.isRestoring ->
                renderProgressRow bUi.actionRestoring doneCnt totalCnt CancelBackupRestore
            _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

        previewSection :: View () () ClientState ClientAction
        previewSection = case bz.parsedBundle of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just bundle ->
                let existing :: [DocumentSummary]
                    existing = fromMaybe state.documentSummaries bz.existingSummaries

                    plan :: BackupRestorePlan
                    plan = planBackupRestore bz.conflictPolicy existing bundle

                    importCount :: Int
                    importCount = length plan.entriesToImport

                    issueCount :: Int
                    issueCount = length bundle.entryIssues

                    shownIssues :: [BackupEntryIssue]
                    shownIssues = take 5 bundle.entryIssues

                    hiddenIssueCount :: Int
                    hiddenIssueCount = max 0 (issueCount - length shownIssues)

                    canStartRestore :: Bool
                    canStartRestore =
                        not isBusy
                            && not bz.isLoadingExisting
                            && not state.isLoggingOut
                            && importCount > 0

                    startLabel :: Text
                    startLabel =
                        bUi.actionStartRestore <> " (" <> Txt.pack (show importCount) <> msgs.documentsCountUnit <> ")"
                in  H.div_ [ HP.class_ "tt-backup-preview" ]
                        ( [ H.p_ [ HP.class_ "tt-backup-file-name" ]
                                [ text (ms (bUi.restorePreviewFileLabel <> fromMaybe "" bz.selectedFileName)) ]
                          | isJust bz.selectedFileName
                          ]
                            <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreLoadingExisting) ]
                               | bz.isLoadingExisting
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-preview-stats" ]
                                    [ statCard bUi.restorePreviewTotalLabel bundle.totalCount "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewValidLabel (length bundle.validEntries) "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewImportCountLabel importCount "tt-backup-stat-card tt-backup-stat-primary"
                                    , statCard bUi.restorePreviewSkipLabel plan.skippedCount "tt-backup-stat-card"
                                    , statCard bUi.restorePreviewInvalidLabel issueCount (if issueCount > 0 then "tt-backup-stat-card tt-backup-stat-warn" else "tt-backup-stat-card")
                                    ]
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-issues-box" ]
                                    ( [ H.p_ [ HP.class_ "tt-backup-issues-heading" ] [ text (ms bUi.restoreIssuesHeading) ]
                                      , H.ul_ [ HP.class_ "tt-backup-issues-list" ]
                                            (map (\ iss -> H.li_ [] [ text (ms (formatBackupEntryIssue msgs iss)) ]) shownIssues)
                                      ]
                                        <> [ H.p_ [ HP.class_ "tt-backup-issues-more" ]
                                                [ text (ms (bUi.restoreIssuesMorePrefix <> Txt.pack (show hiddenIssueCount) <> bUi.restoreIssuesMoreSuffix)) ]
                                           | hiddenIssueCount > 0
                                           ]
                                    )
                               | issueCount > 0
                               ]
                            <> [ H.fieldset_ [ HP.class_ "tt-backup-radio-group" ]
                                    [ H.legend_ [ HP.class_ "tt-field-label" ] [ text (ms bUi.restorePolicyLabel) ]
                                    , policyRadio BackupConflictCreateAll "create_all" bUi.restorePolicyCreateAll
                                    , policyRadio BackupConflictSkipDuplicate "skip_duplicate" bUi.restorePolicySkipDuplicate
                                    ]
                               ]
                            <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreNoImportableHint) ]
                               | not bz.isLoadingExisting && importCount == 0
                               ]
                            <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary tt-backup-restore-run-btn"
                                          , HE.onClick StartBackupRestore
                                          ] <> disabledAttr (not canStartRestore)
                                        )
                                        [ text (ms startLabel) ]
                                    ]
                               | not bz.isRestoring
                               ]
                            <> [ restoreProgressView ]
                        )

        reportSection :: View () () ClientState ClientAction
        reportSection = case bz.restoreReport of
            Nothing -> H.div_ [ HP.class_ "tt-slot-empty" ] []
            Just report ->
                let bannerClass :: Text
                    bannerClass
                        | report.stoppedByQuota || report.stoppedOffline || report.failedCount > 0 =
                            "tt-backup-report tt-backup-report-warn"
                        | otherwise =
                            "tt-backup-report tt-backup-report-ok"

                    statusMessage :: Maybe Text
                    statusMessage
                        | report.stoppedByQuota = Just bUi.restoreReportQuotaStopped
                        | report.wasCancelled   = Just bUi.restoreReportCancelled
                        | report.stoppedOffline = Just bUi.restoreReportOfflineStopped
                        | otherwise             = Nothing
                in  H.div_ [ HP.class_ (ms bannerClass), HP.role_ "status" ]
                        ( [ H.h4_ [ HP.class_ "tt-backup-report-heading" ] [ text (ms bUi.restoreReportHeading) ]
                          , H.div_ [ HP.class_ "tt-backup-preview-stats" ]
                                [ statCard bUi.restoreReportCreatedLabel report.createdCount "tt-backup-stat-card tt-backup-stat-primary"
                                , statCard bUi.restoreReportSkippedLabel report.skippedCount "tt-backup-stat-card"
                                , statCard bUi.restoreReportFailedLabel report.failedCount (if report.failedCount > 0 then "tt-backup-stat-card tt-backup-stat-warn" else "tt-backup-stat-card")
                                , statCard bUi.restoreReportRemainingLabel report.remainingCount "tt-backup-stat-card"
                                ]
                          ]
                            <> [ H.p_ [ HP.class_ "tt-backup-report-note" ] [ text (ms msgTxt) ]
                               | Just msgTxt <- [statusMessage]
                               ]
                            <> [ H.p_ [ HP.class_ "tt-backup-report-detail" ] [ text (ms errTxt) ]
                               | Just errTxt <- [report.firstError]
                               ]
                        )
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms bUi.modalTitle)
            ]
            [ H.div_ scrimAttrs []
            , H.div_ [ HP.class_ "tt-modal-card tt-backup-zip-modal" ]
                [ H.div_ [ HP.class_ "tt-modal-header-row" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms bUi.modalTitle) ]
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                          , textProp "data-modal-close" "true"
                          , HE.onClick CloseBackupZipModal
                          ] <> disabledAttr isBusy
                        )
                        [ text (ms msgs.actionDismissError) ]
                    ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bUi.modalLead) ]
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-backup-zip-export-section" ]
                    ( [ H.h3_ [ HP.class_ "tt-backup-section-title" ] [ text (ms bUi.zipSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.zipSectionDesc) ]
                      , H.fieldset_ [ HP.class_ "tt-backup-radio-group" ]
                            [ H.legend_ [ HP.class_ "tt-field-label" ] [ text (ms bUi.zipScopeLabel) ]
                            , scopeRadio ZipScopeAllActive "all_active" bUi.zipScopeAllActive
                            , scopeRadio ZipScopeCurrentFilter "current_filter" bUi.zipScopeCurrentFilter
                            ]
                      ]
                        <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.zipScopeTrashHint) ]
                           | bz.zipScope == ZipScopeCurrentFilter && state.filterState.status == StatusTrashed
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-zip-error", HP.role_ "alert" ] [ text (ms errTxt) ]
                           | Just errTxt <- [bz.zipExportError]
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                [ H.button_
                                    ( [ HP.type_ "button"
                                      , HP.class_ "tt-btn tt-btn-primary tt-zip-export-run-btn"
                                      , HE.onClick RequestZipExport
                                      ] <> disabledAttr (isBusy || state.isLoggingOut)
                                    )
                                    [ text (ms bUi.actionStartZipExport) ]
                                ]
                           | not bz.isZipExporting
                           ]
                        <> [ zipProgressView ]
                    )
                , H.section_ [ HP.class_ "tt-backup-zip-section tt-backup-restore-section" ]
                    ( [ H.h3_ [ HP.class_ "tt-backup-section-title" ] [ text (ms bUi.restoreSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-backup-section-desc" ] [ text (ms bUi.restoreSectionDesc) ]
                      ]
                        <> [ H.p_ [ HP.class_ "tt-backup-zip-hint" ] [ text (ms bUi.restoreOfflineHint) ]
                           | isOfflineCtx
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-action-row" ]
                                ( [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-backup-pick-btn"
                                          , HE.onClick RequestPickBackupJsonFile
                                          ] <> disabledAttr (isBusy || state.isLoggingOut)
                                        )
                                        [ text (ms (if isJust bz.parsedBundle then bUi.actionChangeBackupFile else bUi.actionPickBackupFile)) ]
                                  ]
                                    <> [ H.button_
                                            ( [ HP.type_ "button"
                                              , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                              , HE.onClick ClearBackupRestoreFile
                                              ] <> disabledAttr isBusy
                                            )
                                            [ text (ms bUi.actionClearBackupFile) ]
                                       | isJust bz.selectedFileName || isJust bz.parseError || isJust bz.restoreReport
                                       ]
                                )
                           ]
                        <> [ H.div_ [ HP.class_ "tt-backup-zip-error", HP.role_ "alert" ] [ text (ms errTxt) ]
                           | Just errTxt <- [bz.parseError]
                           ]
                        <> [ previewSection
                           , reportSection
                           ]
                    )
                ]
            ]
  where
    scopeRadio :: ZipExportScope -> Text -> Text -> View () () ClientState ClientAction
    scopeRadio scopeVal rawVal lbl =
        H.label_ [ HP.class_ "tt-backup-radio-option" ]
            [ H.input_
                ( [ HP.type_ "radio"
                  , HP.name_ "tt-zip-export-scope"
                  , HP.value_ (ms rawVal)
                  , HP.checked_ (state.backupZip.zipScope == scopeVal)
                  , HE.onChange (const (SetZipExportScope scopeVal))
                  ] <> disabledAttr (state.backupZip.isZipExporting || state.backupZip.isRestoring)
                )
            , H.span_ [] [ text (ms lbl) ]
            ]

    policyRadio :: BackupRestoreConflictPolicy -> Text -> Text -> View () () ClientState ClientAction
    policyRadio polVal rawVal lbl =
        H.label_ [ HP.class_ "tt-backup-radio-option" ]
            [ H.input_
                ( [ HP.type_ "radio"
                  , HP.name_ "tt-backup-restore-policy"
                  , HP.value_ (ms rawVal)
                  , HP.checked_ (state.backupZip.conflictPolicy == polVal)
                  , HE.onChange (const (SetBackupRestoreConflictPolicy polVal))
                  ] <> disabledAttr (state.backupZip.isZipExporting || state.backupZip.isRestoring)
                )
            , H.span_ [] [ text (ms lbl) ]
            ]

    statCard :: Text -> Int -> Text -> View () () ClientState ClientAction
    statCard lbl countVal clsName =
        H.div_ [ HP.class_ (ms clsName) ]
            [ H.span_ [ HP.class_ "tt-backup-stat-label" ] [ text (ms lbl) ]
            , H.strong_ [ HP.class_ "tt-backup-stat-value" ] [ text (ms (Txt.pack (show countVal))) ]
            ]

    renderProgressRow :: Text -> Int -> Int -> ClientAction -> View () () ClientState ClientAction
    renderProgressRow prefixLabel doneCnt totalCnt cancelAct =
        let pct :: Int
            pct = if totalCnt > 0 then min 100 ((doneCnt * 100) `div` totalCnt) else 0

            progressLabel :: Text
            progressLabel
                | totalCnt > 0 =
                    prefixLabel <> " (" <> Txt.pack (show doneCnt) <> " / " <> Txt.pack (show totalCnt) <> msgs.documentsCountUnit <> ")"
                | otherwise = prefixLabel
        in  H.div_ [ HP.class_ "tt-backup-progress-box", HP.role_ "status" ]
                [ H.div_ [ HP.class_ "tt-backup-progress-row" ]
                    [ H.span_ [ HP.class_ "tt-backup-progress-text" ] [ text (ms progressLabel) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                        , HE.onClick cancelAct
                        ]
                        [ text (ms msgs.actionCancel) ]
                    ]
                , H.progress_
                    [ HP.class_ "tt-backup-progress-bar"
                    , HP.value_ (ms (Txt.pack (show pct)))
                    , HP.max_ "100"
                    , HP.aria_ "label" (ms prefixLabel)
                    , HP.aria_ "valuetext" (ms progressLabel)
                    ]
                    []
                ]

viewCommandPaletteModal :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewCommandPaletteModal msgs state =
    let pUi :: PaletteUiMessages
        pUi = msgs.paletteUi

        isQuickMode :: Bool
        isQuickMode = state.paletteMode == PaletteModeQuickSwitcher

        dialogTitle :: Text
        dialogTitle =
            if isQuickMode
                then pUi.quickSwitcherTitle
                else msgs.commandPaletteTitle

        inputPlaceholder :: Text
        inputPlaceholder =
            if isQuickMode
                then pUi.quickSwitcherPlaceholder
                else pUi.commandPaletteSearchPlaceholder

        listboxAria :: Text
        listboxAria =
            if isQuickMode
                then pUi.listboxQuickSwitcherAria
                else pUi.listboxCommandPaletteAria

        emptyMsg :: Text
        emptyMsg =
            if isQuickMode
                then pUi.quickSwitcherEmpty
                else msgs.commandPaletteEmpty

        docCandidates :: [QuickDocCandidate]
        docCandidates =
            if isQuickMode
                then buildQuickDocCandidates msgs state
                else []

        cmdCandidates :: [QuickCommandCandidate ClientAction]
        cmdCandidates =
            if isQuickMode
                then []
                else buildPaletteCommands msgs state

        totalCount :: Int
        totalCount =
            if isQuickMode
                then length docCandidates
                else length cmdCandidates

        activeIdx :: Int
        activeIdx = clampActiveIndex totalCount state.paletteActiveIndex

        optionIdFor :: Int -> Text
        optionIdFor idx = "tt-palette-opt-" <> Txt.pack (show idx)

        activeDescAttr :: [Attribute ClientState ClientAction]
        activeDescAttr =
            [ HP.aria_ "activedescendant" (ms (optionIdFor activeIdx))
            | totalCount > 0
            ]

        renderDocOption :: Int -> QuickDocCandidate -> View () () ClientState ClientAction
        renderDocOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                folderParts :: [Text]
                folderParts = maybe [] (\ fp -> [toText fp]) cand.summary.folder

                tagParts :: [Text]
                tagParts = map (("#" <>) . toText) (tagSetToList cand.summary.tags)

                timePart :: Text
                timePart = formatLocalTimestamp state.tzOffsetMinutes cand.summary.updatedAt

                metaText :: Text
                metaText = Txt.intercalate " · " (folderParts <> tagParts <> [timePart])

                badges :: [View () () ClientState ClientAction]
                badges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-pinned" ] [ text (ms msgs.organizeUi.badgePinned) ]
                    | cand.summary.isPinned
                    ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-current" ] [ text (ms pUi.badgeCurrentDoc) ]
                           | cand.isCurrent
                           ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms pUi.badgeRecentItem) ]
                           | cand.isRecent
                           ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-offline" ] [ text (ms pUi.badgeOfflineCached) ]
                           | cand.isCached
                           ]
            in  H.li_
                    [ HP.id_ (ms (optionIdFor idx))
                    , HP.class_ "tt-command-palette-option"
                    , HP.role_ "option"
                    , HP.aria_ "selected" (if isActive then "true" else "false")
                    ]
                    [ H.button_
                        [ HP.type_ "button"
                        , textProp "tabindex" "-1"
                        , HP.class_ (ms btnClass)
                        , HE.onClick (SelectQuickSwitcherDocument cand.summary.id)
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            ( H.strong_ [ HP.class_ "tt-palette-item-title" ]
                                [ text (ms (displayTitle msgs cand.summary.title)) ]
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] badges
                                  | not (null badges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            [ text (ms metaText) ]
                        ]
                    ]

        renderCmdOption :: Int -> QuickCommandCandidate ClientAction -> View () () ClientState ClientAction
        renderCmdOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                shortcutLabels :: [Text]
                shortcutLabels = case cand.shortcutId of
                    Just scId ->
                        map (formatKeyChordDisplay state.shortcutPlatform)
                            (effectiveKeyChords state.shortcutPlatform state.customShortcuts (TargetBuiltin scId))
                    Nothing -> case cand.key of
                        PalKeyExt extId cmdId ->
                            map (formatKeyChordDisplay state.shortcutPlatform)
                                (effectiveKeyChords state.shortcutPlatform state.customShortcuts (TargetExtension extId cmdId))
                        _ -> []

                rightBadges :: [View () () ClientState ClientAction]
                rightBadges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms pUi.badgeRecentItem) ]
                    | cand.isRecent
                    ]
                        <> [ H.nodeHtml "kbd" [ HP.class_ "tt-kbd" ] [ text (ms k) ]
                           | k <- shortcutLabels
                           ]
            in  H.li_
                    ( [ HP.id_ (ms (optionIdFor idx))
                      , HP.class_ "tt-command-palette-option"
                      , HP.role_ "option"
                      , HP.aria_ "selected" (if isActive then "true" else "false")
                      ]
                        <> [ HP.aria_ "disabled" "true" | cand.isDisabled ]
                    )
                    [ H.button_
                        ( [ HP.type_ "button"
                          , textProp "tabindex" "-1"
                          , HP.class_ (ms btnClass)
                          , HE.onClick cand.action
                          ] <> disabledAttr cand.isDisabled
                        )
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            ( H.span_ [ HP.class_ "tt-palette-cmd-title-group" ]
                                [ H.span_ [ HP.class_ "tt-palette-cat-badge" ] [ text (ms cand.categoryName) ]
                                , H.strong_ [ HP.class_ "tt-palette-item-title" ] [ text (ms cand.label) ]
                                ]
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] rightBadges
                                  | not (null rightBadges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            [ text (ms cand.description) ]
                        ]
                    ]

        allPaletteNodes :: [View () () ClientState ClientAction]
        allPaletteNodes =
            if isQuickMode
                then zipWith renderDocOption [0..] docCandidates
                else zipWith renderCmdOption [0..] cmdCandidates

        statusCountText :: Text
        statusCountText = Txt.pack (show totalCount) <> pUi.statusMatchesSuffix
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms dialogTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseCommandPalette ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-command-palette" ]
                [ H.div_ [ HP.class_ "tt-palette-header" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title tt-palette-title" ] [ text (ms dialogTitle) ]
                    , H.div_
                        [ HP.class_ "tt-palette-tabs"
                        , HP.role_ "tablist"
                        , HP.aria_ "label" (ms dialogTitle)
                        ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.role_ "tab"
                            , HP.aria_ "selected" (if isQuickMode then "true" else "false")
                            , HP.class_ (if isQuickMode then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                            , HE.onClick (SetPaletteMode PaletteModeQuickSwitcher)
                            ]
                            [ text (ms pUi.tabQuickSwitcher) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.role_ "tab"
                            , HP.aria_ "selected" (if not isQuickMode then "true" else "false")
                            , HP.class_ (if not isQuickMode then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                            , HE.onClick (SetPaletteMode PaletteModeCommands)
                            ]
                            [ text (ms pUi.tabCommandPalette) ]
                        ]
                    ]
                , H.input_
                    ( [ HP.id_ "tt-command-palette-input"
                      , HP.type_ "search"
                      , HP.class_ "tt-input"
                      , HP.role_ "combobox"
                      , HP.aria_ "label" (ms inputPlaceholder)
                      , HP.aria_ "expanded" (if totalCount > 0 then "true" else "false")
                      , HP.aria_ "haspopup" "listbox"
                      , HP.aria_ "autocomplete" "list"
                      , HP.aria_ "controls" "tt-command-palette-listbox"
                      , textProp "autocomplete" "off"
                      , textProp "spellcheck" "false"
                      , HP.value_ (ms state.commandPaletteQuery)
                      , HP.placeholder_ (ms inputPlaceholder)
                      , HE.onInput (UpdateCommandPaletteQuery . toTextFromMiso)
                      ] <> activeDescAttr
                    )
                , H.div_ [ HP.class_ "tt-palette-status-row" ]
                    [ H.span_
                        [ HP.class_ "tt-palette-status-count"
                        , HP.role_ "status"
                        , HP.aria_ "live" "polite"
                        , HP.aria_ "atomic" "true"
                        ]
                        [ text (ms statusCountText) ]
                    , H.span_ [ HP.class_ "tt-palette-kbd-hint" ]
                        [ text (ms pUi.statusKeyboardHint) ]
                    ]
                , H.ul_
                    [ HP.id_ "tt-command-palette-listbox"
                    , HP.class_ (if null allPaletteNodes then "tt-command-palette-list tt-command-palette-list-empty" else "tt-command-palette-list")
                    , HP.role_ "listbox"
                    , HP.aria_ "label" (ms listboxAria)
                    ]
                    allPaletteNodes
                , if null allPaletteNodes
                    then H.p_ [ HP.class_ "tt-modal-body tt-palette-empty-msg" ] [ text (ms emptyMsg) ]
                    else H.div_ [ HP.class_ "tt-slot-empty" ] []
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary"
                        , textProp "data-modal-close" "true"
                        , HE.onClick CloseCommandPalette
                        ]
                        [ text (ms msgs.actionCloseExtensions) ]
                    ]
                ]
            ]

macroSlotDisplayName :: MacroUiMessages -> MacroSlot -> Text
macroSlotDisplayName ui slot
    | not (Txt.null (Txt.strip slot.name)) = slot.name
    | slot.slotId == quickSlotId           = ui.quickSlotDefaultName
    | otherwise                            = toText slot.slotId

viewMacroModalError :: Maybe Text -> View () () ClientState ClientAction
viewMacroModalError Nothing    = H.div_ [ HP.class_ "tt-slot-empty" ] []
viewMacroModalError (Just err) =
    H.div_ [ HP.class_ "tt-macro-error", HP.role_ "alert" ] [ text (ms err) ]

viewMacroRepeatModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewMacroRepeatModal msgs state =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        msUi :: MacroUiState
        msUi = state.macroUiState

        slots :: [MacroSlot]
        slots = state.macroStore.slots

        effectiveSlotId :: MacroSlotId
        effectiveSlotId
            | any (\ s -> s.slotId == msUi.macroRepeatSlotId) slots = msUi.macroRepeatSlotId
            | otherwise = case slots of
                (firstSlot : _) -> firstSlot.slotId
                []              -> msUi.macroRepeatSlotId

        hasAnySteps :: Bool
        hasAnySteps = any (\ s -> s.slotId == effectiveSlotId && not (null s.steps)) slots

        renderSlotOption :: MacroSlot -> View () () ClientState ClientAction
        renderSlotOption slot =
            let optLabel :: Text
                optLabel = macroSlotDisplayName ui slot <> " (" <> Txt.pack (show (length slot.steps)) <> ui.recStepsSuffix <> ")"
            in  H.option_
                    [ HP.value_ (ms (toText slot.slotId))
                    , HP.selected_ (slot.slotId == effectiveSlotId)
                    ]
                    [ text (ms optLabel) ]

        slotOptions :: [View () () ClientState ClientAction]
        slotOptions
            | null slots =
                [ H.option_
                    [ HP.value_ (ms (toText quickSlotId))
                    , HP.selected_ True
                    ]
                    [ text (ms (ui.quickSlotDefaultName <> " (0" <> ui.recStepsSuffix <> ")")) ]
                ]
            | otherwise = map renderSlotOption slots
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms ui.repeatModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseMacroRepeatModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-macro-repeat-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms ui.repeatModalTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.repeatModalLead) ]
                , viewMacroModalError msUi.macroRepeatError
                , H.form_
                    [ HP.class_ "tt-macro-repeat-form"
                    , boolProp "noValidate" True
                    , HE.onSubmit ExecuteMacroRepeat
                    ]
                    [ H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms ui.repeatSlotLabel) ]
                        , H.select_
                            [ HP.id_ "tt-macro-repeat-slot-select"
                            , HP.class_ "tt-select"
                            , HP.value_ (ms (toText effectiveSlotId))
                            , HE.onChange (UpdateMacroRepeatSlot . MacroSlotId . toTextFromMiso)
                            ]
                            slotOptions
                        ]
                    , H.label_ [ HP.class_ "tt-field" ]
                        [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms ui.repeatCountLabel) ]
                        , H.input_
                            ( [ HP.id_ "tt-macro-repeat-count-input"
                              , HP.type_ "number"
                              , HP.min_ "1"
                              , HP.max_ "10000"
                              , textProp "inputmode" "numeric"
                              , HP.class_ "tt-input"
                              , HP.value_ (ms msUi.macroRepeatCountInput)
                              , HE.onInput (UpdateMacroRepeatCountInput . toTextFromMiso)
                              ] <> disabledAttr msUi.macroRepeatUntilEnd
                            )
                        ]
                    , H.label_ [ HP.class_ "tt-macro-checkbox-row" ]
                        [ H.input_
                            [ HP.id_ "tt-macro-repeat-until-end"
                            , HP.type_ "checkbox"
                            , HP.checked_ msUi.macroRepeatUntilEnd
                            , HE.onChecked (\ (Checked _) -> ToggleMacroRepeatUntilEnd)
                            ]
                        , H.span_ [] [ text (ms ui.repeatUntilEndLabel) ]
                        ]
                    , if hasAnySteps
                        then H.div_ [ HP.class_ "tt-slot-empty" ] []
                        else H.p_ [ HP.class_ "tt-macro-empty-hint", HP.role_ "status" ]
                            [ text (ms ui.noticeReplayEmpty) ]
                    , H.div_ [ HP.class_ "tt-modal-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary"
                            , textProp "data-modal-close" "true"
                            , HE.onClick CloseMacroRepeatModal
                            ]
                            [ text (ms ui.repeatActionCancel) ]
                        , H.button_
                            ( [ HP.id_ "tt-macro-repeat-run-btn"
                              , HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr (not hasAnySteps)
                            )
                            [ text (ms ui.repeatActionRun) ]
                        ]
                    ]
                ]
            ]

viewMacroManagerModal ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewMacroManagerModal msgs state =
    let ui :: MacroUiMessages
        ui = msgs.macroUi

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi

        msUi :: MacroUiState
        msUi = state.macroUiState

        slots :: [MacroSlot]
        slots = state.macroStore.slots

        canEditEditor :: Bool
        canEditEditor = isEditorEditableForMacro state

        hasActiveSteps :: Bool
        hasActiveSteps = maybe False (not . null . (.steps)) (getActiveMacroSlot state.macroStore)

        renderStepChips :: [MacroStep] -> View () () ClientState ClientAction
        renderStepChips steps =
            let shown :: [MacroStep]
                shown = take 8 steps
                extra :: Int
                extra = max 0 (length steps - length shown)
            in  H.div_
                    [ HP.class_ "tt-macro-step-preview"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms ui.managerPreviewLabel)
                    ]
                    ( [ H.code_ [ HP.class_ "tt-macro-step-chip" ] [ text (ms (summarizeMacroStep stp)) ]
                      | stp <- shown
                      ]
                        <> [ H.span_ [ HP.class_ "tt-macro-step-more" ]
                                [ text (ms ("+" <> Txt.pack (show extra))) ]
                           | extra > 0
                           ]
                    )

        renderSlotCard :: MacroSlot -> View () () ClientState ClientAction
        renderSlotCard slot =
            let isActive :: Bool
                isActive = slot.slotId == state.macroStore.activeSlotId
                isRenaming :: Bool
                isRenaming = msUi.macroRenamingSlotId == Just slot.slotId
                cardClass :: Text
                cardClass =
                    if isActive
                        then "tt-macro-slot-card tt-macro-slot-card-active"
                        else "tt-macro-slot-card"
                stepBadgeTxt :: Text
                stepBadgeTxt = Txt.pack (show (length slot.steps)) <> ui.recStepsSuffix
            in  H.li_ [ HP.class_ (ms cardClass) ]
                    [ H.div_ [ HP.class_ "tt-macro-slot-head" ]
                        [ H.strong_ [ HP.class_ "tt-macro-slot-name" ]
                            [ text (ms (macroSlotDisplayName ui slot)) ]
                        , H.div_ [ HP.class_ "tt-macro-slot-badges" ]
                            ( [ H.span_ [ HP.class_ "tt-badge tt-macro-active-badge" ] [ text (ms ui.managerBadgeActive) ]
                              | isActive
                              ]
                                <> [ H.span_ [ HP.class_ "tt-badge tt-macro-count-badge" ] [ text (ms stepBadgeTxt) ] ]
                            )
                        ]
                    , renderStepChips slot.steps
                    , if isRenaming
                        then H.form_
                            [ HP.class_ "tt-macro-rename-form"
                            , boolProp "noValidate" True
                            , HE.onSubmit ConfirmRenameMacroSlot
                            ]
                            [ H.input_
                                [ HP.type_ "text"
                                , HP.class_ "tt-input tt-input-compact"
                                , HP.aria_ "label" (ms ui.managerActionRename)
                                , HP.value_ (ms msUi.macroRenameInput)
                                , HE.onInput (UpdateMacroRenameInput . toTextFromMiso)
                                ]
                            , H.button_
                                [ HP.type_ "submit"
                                , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                ]
                                [ text (ms ui.managerActionRenameApply) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                , HE.onClick CancelRenameMacroSlot
                                ]
                                [ text (ms ui.managerActionRenameCancel) ]
                            ]
                        else H.div_ [ HP.class_ "tt-macro-slot-actions" ]
                            ( [ H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                    , HE.onClick (SelectMacroSlot slot.slotId)
                                    ]
                                    [ text (ms ui.managerActionSelect) ]
                              | not isActive
                              ]
                                <> [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                                          , HE.onClick (PlayMacroSlotOnce slot.slotId)
                                          ] <> disabledAttr (not canEditEditor || null slot.steps)
                                        )
                                        [ text (ms ui.managerActionPlay) ]
                                   , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (OpenMacroRepeatModal (Just slot.slotId))
                                          ] <> disabledAttr (not canEditEditor || null slot.steps)
                                        )
                                        [ text (ms ui.managerActionRepeat) ]
                                   , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                                        , HE.onClick (StartRenameMacroSlot slot.slotId)
                                        ]
                                        [ text (ms ui.managerActionRename) ]
                                   , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-danger-ghost tt-btn-xs"
                                        , HE.onClick (DeleteMacroSlotAct slot.slotId)
                                        ]
                                        [ text (ms ui.managerActionDelete) ]
                                   ]
                            )
                    ]
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms ui.managerModalTitle)
            ]
            [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseMacroManagerModal ] []
            , H.div_ [ HP.class_ "tt-modal-card tt-macro-manager-modal" ]
                ( [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms ui.managerModalTitle) ]
                  , H.p_ [ HP.class_ "tt-modal-body tt-macro-modal-lead" ] [ text (ms ui.managerModalLead) ]
                  , viewMacroModalError msUi.macroManagerError
                  ]
                    <> [ H.div_
                            [ HP.class_ "tt-prefs-transfer-bar"
                            , HP.role_ "group"
                            , HP.aria_ "label" (ms pUi.transferBarAriaMacros)
                            ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-export-btn"
                                  , HE.onClick ExportMacrosJson
                                  ] <> disabledAttr (null slots || state.isLoggingOut)
                                )
                                [ text (ms pUi.actionExportMacrosJson) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-macro-import-btn"
                                  , HE.onClick RequestImportMacrosJson
                                  ] <> disabledAttr (isJust msUi.macroActiveReplayId || state.isLoggingOut)
                                )
                                [ text (ms pUi.actionImportMacrosJson) ]
                            ]
                       | isJust (currentUserProfile state)
                       ]
                    <> [ H.form_
                            [ HP.class_ "tt-macro-save-form"
                            , boolProp "noValidate" True
                            , HE.onSubmit SaveActiveMacroAsNewSlot
                            ]
                            [ H.input_
                                [ HP.id_ "tt-macro-new-slot-input"
                                , HP.type_ "text"
                                , HP.class_ "tt-input"
                                , HP.value_ (ms msUi.macroNewSlotName)
                                , HP.placeholder_ (ms ui.managerSaveNewPlaceholder)
                                , HP.aria_ "label" (ms ui.managerSaveNewTitle)
                                , HE.onInput (UpdateMacroNewSlotName . toTextFromMiso)
                                ]
                            , H.button_
                                ( [ HP.type_ "submit"
                                  , HP.class_ "tt-btn tt-btn-primary tt-btn-compact"
                                  ] <> disabledAttr (not hasActiveSteps)
                                )
                                [ text (ms ui.managerActionSaveNew) ]
                            ]
                       , if null slots
                            then H.p_ [ HP.class_ "tt-macro-empty-hint" ] [ text (ms ui.managerEmptyNotice) ]
                            else H.ul_ [ HP.class_ "tt-macro-slot-list" ] (map renderSlotCard slots)
                       , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-secondary"
                                , textProp "data-modal-close" "true"
                                , HE.onClick CloseMacroManagerModal
                                ]
                                [ text (ms ui.managerActionClose) ]
                            ]
                       ]
                )
            ]

viewAccountSettingsModal ::
       UiMessages
    -> ClientState
    -> UserProfile
    -> AccountSettingsState
    -> View () () ClientState ClientAction
viewAccountSettingsModal msgs state userProf acc =
    let busy :: Bool
        busy = isAccountSettingsBusy acc

        pUi :: PrefsSyncUiMessages
        pUi = msgs.prefsSyncUi
    in  H.div_ [ HP.class_ "tt-modal-backdrop", HP.role_ "dialog", HP.aria_ "modal" "true", HP.aria_ "label" (ms msgs.accountSettingsTitle) ]
            ( [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick ToggleAccountSettings ] [] | not busy ]
                <> [ H.div_ [ HP.class_ "tt-modal-card tt-account-modal" ]
                [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.accountSettingsTitle) ]
                , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms ("@" <> toText userProf.username)) ]
                , case acc.panelError of
                    Nothing  -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                    Just err -> H.div_ [ HP.class_ "tt-banner tt-banner-error tt-auth-error", HP.role_ "alert" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms err) ] ]
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountProfileSectionTitle) ]
                    , H.form_
                        [ HP.class_ "tt-account-form"
                        , HE.onSubmit SubmitAccountProfile
                        ]
                        [ H.label_ [ HP.class_ "tt-field" ]
                            [ H.span_ [ HP.class_ "tt-field-label" ] [ text (ms msgs.authDisplayNameLabel) ]
                            , H.input_
                                ( [ HP.type_ "text"
                                  , HP.name_ "display_name"
                                  , HP.class_ "tt-input"
                                  , HP.value_ (ms acc.accountDisplayNameInput)
                                  , HP.placeholder_ (ms msgs.authDisplayNamePlaceholder)
                                  , HE.onInput (InputAccountDisplayName . fromMisoString)
                                  ] <> disabledAttr busy
                                )
                            ]
                        , H.button_
                            ( [ HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr busy
                            )
                            [ text (ms (if acc.isSavingProfile then msgs.accountSavingProfile else msgs.accountSaveProfile)) ]
                        ]
                    ]
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountPasswordSectionTitle) ]
                    , H.form_
                        [ HP.class_ "tt-account-form"
                        , HE.onSubmit SubmitChangePassword
                        ]
                        [ viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-account-current-password"
                            , fieldName    = "current_password"
                            , labelText    = msgs.accountCurrentPasswordLabel
                            , fieldValue   = acc.currentPasswordInput
                            , placeholder  = Nothing
                            , autoComplete = "current-password"
                            , isVisible    = acc.showCurrentPassword
                            , isDisabled   = busy
                            , onInputAct   = InputCurrentPassword
                            , onToggleAct  = ToggleCurrentPasswordVisibility
                            }
                        , viewPasswordField msgs PasswordFieldConfig
                            { fieldId      = "tt-account-new-password"
                            , fieldName    = "new_password"
                            , labelText    = msgs.accountNewPasswordLabel
                            , fieldValue   = acc.newPasswordInput
                            , placeholder  = Nothing
                            , autoComplete = "new-password"
                            , isVisible    = acc.showNewPassword
                            , isDisabled   = busy
                            , onInputAct   = InputNewPassword
                            , onToggleAct  = ToggleNewPasswordVisibility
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
                            , isDisabled   = busy
                            , onInputAct   = InputNewPasswordConfirm
                            , onToggleAct  = ToggleNewPasswordConfirmVisibility
                            }
                        , H.button_
                            ( [ HP.type_ "submit"
                              , HP.class_ "tt-btn tt-btn-primary"
                              ] <> disabledAttr busy
                            )
                            [ text (ms (if acc.isChangingPassword then msgs.accountChangingPassword else msgs.accountChangePassword)) ]
                        ]
                    ]
                , H.section_ [ HP.class_ "tt-account-section tt-account-sync-section" ]
                    ( [ H.h3_ [] [ text (ms pUi.syncSectionTitle) ]
                      , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncSectionDesc) ]
                      , H.div_ [ HP.class_ "tt-prefs-sync-status-row" ]
                            [ viewPrefsSyncBadge msgs state True
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-prefs-sync-now-btn"
                                  , HE.onClick TriggerSyncPreferencesNow
                                  ] <> disabledAttr (busy || not (canSyncPrefsNow state))
                                )
                                [ text (ms (if isPrefsSyncBusy state then pUi.syncActionSyncing else pUi.syncActionNow)) ]
                            ]
                      ]
                        <> case state.prefsSyncStatus of
                            PrefsSyncError errDetail ->
                                [ H.div_
                                    [ HP.class_ "tt-prefs-sync-error"
                                    , HP.role_ "alert"
                                    ]
                                    [ text (ms errDetail) ]
                                ]
                            _ -> []
                        <> [ H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncOfflineHint) ]
                           | state.networkStatus == NetworkOffline
                           ]
                        <> [ H.div_
                                [ HP.class_ "tt-prefs-sync-display-row"
                                , HP.role_ "group"
                                , HP.aria_ "label" (ms pUi.syncDisplayAccountLabel)
                                ]
                                [ H.span_ [ HP.class_ "tt-prefs-sync-display-label" ] [ text (ms pUi.syncDisplayAccountLabel) ]
                                , viewSyncDisplaySegmented pUi state.displaySettings.syncDisplaySettings (busy || state.isLoggingOut)
                                ]
                           , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms pUi.syncDisplayHint) ]
                           ]
                        <> [ H.p_ [ HP.class_ "tt-auth-hint tt-prefs-sync-local-note" ] [ text (ms pUi.syncDisplayLocalOnlyNote) ]
                           | not state.displaySettings.syncDisplaySettings
                           ]
                    )
                , H.section_ [ HP.class_ "tt-account-section" ]
                    [ H.h3_ [] [ text (ms msgs.accountSessionsSectionTitle) ]
                    , H.p_ [ HP.class_ "tt-auth-hint" ] [ text (ms msgs.accountSessionsHint) ]
                    , if acc.confirmRevokeAll
                        then H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-danger"
                                  , HE.onClick ConfirmRevokeAllSessions
                                  ] <> disabledAttr busy
                                )
                                [ text (ms (if acc.isRevokingSessions then msgs.accountRevokingSessions else msgs.accountConfirmRevokeAll)) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary"
                                  , HE.onClick CancelRevokeAllSessions
                                  ] <> disabledAttr busy
                                )
                                [ text (ms msgs.actionCancel) ]
                            ]
                        else H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-danger"
                              , HE.onClick RequestRevokeAllSessions
                              ] <> disabledAttr busy
                            )
                            [ text (ms msgs.accountRevokeAllSessions) ]
                    ]
                , H.div_ [ HP.class_ "tt-modal-actions" ]
                    [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary"
                          , textProp "data-modal-close" "true"
                          , HE.onClick ToggleAccountSettings
                          ] <> disabledAttr busy
                        )
                        [ text (ms msgs.actionDismissError) ]
                    ]
                ]
                ]
            )

viewConflictMergeModal ::
       UiMessages
    -> Maybe Text
    -> ConflictMergeState
    -> View () () ClientState ClientAction
viewConflictMergeModal msgs mErr mergeState =
    let isSaving :: Bool
        isSaving = case mergeState of
            MergeReady mSess -> mSess.isSavingMerge
            MergeLoading{}   -> False

        modalCard :: View () () ClientState ClientAction
        modalCard = case mergeState of
            MergeLoading{} ->
                H.div_ [ HP.class_ "tt-modal-card tt-merge-modal" ]
                    [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms msgs.mergeModalTitle) ]
                    , viewErrorBanner msgs mErr
                    , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms msgs.mergeLoadingMessage) ]
                    , H.div_ [ HP.class_ "tt-modal-actions" ]
                        [ H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-secondary"
                            , textProp "data-modal-close" "true"
                            , HE.onClick CloseConflictMerge
                            ]
                            [ text (ms msgs.actionCloseHistory) ]
                        ]
                    ]
            MergeReady mSess ->
                let totalConflicts :: Int
                    totalConflicts = mSess.mergeOutcome.conflictCount

                    resolvedCount :: Int
                    resolvedCount = Map.size mSess.choices

                    unresolvedCount :: Int
                    unresolvedCount = max 0 (totalConflicts - resolvedCount)

                    summaryText :: Text
                    summaryText
                        | totalConflicts == 0 = msgs.mergeAutoCleanHint
                        | otherwise =
                            msgs.mergeUnresolvedPrefix
                                <> Txt.pack (show unresolvedCount)
                                <> " / "
                                <> Txt.pack (show totalConflicts)
                                <> msgs.documentsCountUnit

                    saveLabel :: Text
                    saveLabel =
                        if mSess.isSavingMerge
                            then msgs.actionSavingMerged
                            else msgs.actionSaveMerged
                in  H.div_ [ HP.class_ "tt-modal-card tt-merge-modal" ]
                        [ H.h2_ [ HP.class_ "tt-modal-title" ]
                            [ text (ms (msgs.mergeModalTitle <> " — " <> displayTitle msgs mSess.localSave.title)) ]
                        , viewErrorBanner msgs mErr
                        , H.div_ [ HP.class_ "tt-merge-summary" ]
                            [ H.span_ []
                                [ text (ms ("BASE r" <> toText mSess.baseRevision <> " / SERVER r" <> toText mSess.serverDocument.revision <> " — " <> summaryText)) ]
                            , if totalConflicts > 0
                                then H.div_ [ HP.class_ "tt-merge-bulk-actions" ]
                                    [ H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick JumpToNextUnresolvedConflict
                                          ] <> disabledAttr (mSess.isSavingMerge || unresolvedCount == 0)
                                        )
                                        [ text (ms msgs.mergeActionNextConflict) ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (SelectAllMergeChoices ChooseOurs)
                                          ] <> disabledAttr mSess.isSavingMerge
                                        )
                                        [ text (ms msgs.mergeActionAllOurs) ]
                                    , H.button_
                                        ( [ HP.type_ "button"
                                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                          , HE.onClick (SelectAllMergeChoices ChooseTheirs)
                                          ] <> disabledAttr mSess.isSavingMerge
                                        )
                                        [ text (ms msgs.mergeActionAllTheirs) ]
                                    ]
                                else H.div_ [ HP.class_ "tt-slot-empty" ] []
                            ]
                        , H.div_ [ HP.class_ "tt-merge-regions" ]
                            (viewMergeMetadataSection mSess : zipWith (viewMergeRegion mSess) [0 :: Int ..] mSess.mergeOutcome.regions)
                        , H.div_ [ HP.class_ "tt-modal-actions" ]
                            [ H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-secondary"
                                  , textProp "data-modal-close" "true"
                                  , HE.onClick CloseConflictMerge
                                  ] <> disabledAttr mSess.isSavingMerge
                                )
                                [ text (ms msgs.actionCloseHistory) ]
                            , H.button_
                                ( [ HP.type_ "button"
                                  , HP.class_ "tt-btn tt-btn-primary"
                                  , HE.onClick SaveResolvedMerge
                                  ] <> disabledAttr (mSess.isSavingMerge || unresolvedCount > 0)
                                )
                                [ text (ms saveLabel) ]
                            ]
                        ]
    in  H.div_
            [ HP.class_ "tt-modal-backdrop"
            , HP.role_ "dialog"
            , HP.aria_ "modal" "true"
            , HP.aria_ "label" (ms msgs.mergeModalTitle)
            ]
            ( [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CloseConflictMerge ] [] | not isSaving ]
                <> [ modalCard ]
            )
  where
    viewMergeMetadataSection :: MergeSession -> View () () ClientState ClientAction
    viewMergeMetadataSection mSess =
        let rows :: [View () () ClientState ClientAction]
            rows =
                [ metaRow MetaFieldTitle msgs.mergeMetaTitleLabel
                    (Just (displayTitle msgs mSess.baseTitle))
                    (displayTitle msgs mSess.localSave.title)
                    (displayTitle msgs mSess.serverDocument.title)
                | mSess.localSave.title /= mSess.serverDocument.title
                ]
                <> [ metaRow MetaFieldFormat msgs.mergeMetaFormatLabel
                       (Just (formatDocumentFormat msgs mSess.baseFormat))
                       (formatDocumentFormat msgs mSess.localSave.format)
                       (formatDocumentFormat msgs mSess.serverDocument.format)
                   | mSess.localSave.format /= mSess.serverDocument.format
                   ]
                <> [ metaRow MetaFieldFolder msgs.mergeMetaFolderLabel
                       (fmap (maybe msgs.mergeMetaUnsetHint toText . (.folder)) mSess.localSave.baseMetadata)
                       (maybe msgs.mergeMetaUnsetHint toText mSess.localSave.folder)
                       (maybe msgs.mergeMetaUnsetHint toText mSess.serverDocument.folder)
                   | mSess.localSave.folder /= mSess.serverDocument.folder
                   ]
                <> [ metaRow MetaFieldTags msgs.mergeMetaTagsLabel
                       (fmap (formatTagsLabel . (.tags)) mSess.localSave.baseMetadata)
                       (formatTagsLabel mSess.localSave.tags)
                       (formatTagsLabel mSess.serverDocument.tags)
                   | mSess.localSave.tags /= mSess.serverDocument.tags
                   ]
                <> [ metaRow MetaFieldPinned msgs.organizeUi.mergeMetaPinnedLabel
                       (fmap formatPinnedLabel (mSess.localSave.baseMetadata >>= (.isPinned)))
                       (formatPinnedLabel localPin)
                       (formatPinnedLabel mSess.serverDocument.isPinned)
                   | Just localPin <- [mSess.localSave.isPinned]
                   , localPin /= mSess.serverDocument.isPinned
                   ]
        in  if null rows
                then H.div_ [ HP.class_ "tt-slot-empty" ] []
                else H.div_ [ HP.class_ "tt-merge-metadata" ]
                        ( H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeMetadataHeading) ]
                        : rows
                        )
      where
        formatTagsLabel :: TagSet -> Text
        formatTagsLabel ts = case tagSetToList ts of
            [] -> msgs.mergeMetaUnsetHint
            xs -> Txt.intercalate ", " (map toText xs)

        formatPinnedLabel :: Bool -> Text
        formatPinnedLabel True  = msgs.organizeUi.mergeMetaPinnedTrue
        formatPinnedLabel False = msgs.organizeUi.mergeMetaPinnedFalse

        metaRow :: MetadataField -> Text -> Maybe Text -> Text -> Text -> View () () ClientState ClientAction
        metaRow field labelText mBaseVal oursVal theirsVal =
            let currentChoice :: MetadataChoice
                currentChoice = Map.findWithDefault MetaChooseOurs field mSess.metadataChoices

                metaBtn :: MetadataChoice -> Text -> View () () ClientState ClientAction
                metaBtn ch btnLabel =
                    let btnClass :: Text
                        btnClass =
                            if currentChoice == ch
                                then "tt-btn tt-btn-primary tt-btn-xs"
                                else "tt-btn tt-btn-secondary tt-btn-xs"
                    in  H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ (ms btnClass)
                              , HE.onClick (SelectMergeMetadataChoice field ch)
                              ] <> disabledAttr mSess.isSavingMerge
                            )
                            [ text (ms btnLabel) ]
            in  H.div_ [ HP.class_ "tt-merge-meta-row" ]
                    [ H.div_ [ HP.class_ "tt-merge-meta-name" ] [ text (ms labelText) ]
                    , H.div_ [ HP.class_ "tt-merge-meta-values" ]
                        ( [ H.span_ [ HP.class_ "tt-merge-meta-base" ]
                                [ text (ms (msgs.mergeLabelBase <> ": " <> baseVal)) ]
                          | Just baseVal <- [mBaseVal]
                          ]
                            <> [ H.span_ [ HP.class_ "tt-merge-meta-ours" ]
                                    [ text (ms (msgs.mergeLabelOurs <> ": " <> oursVal)) ]
                               , H.span_ [ HP.class_ "tt-merge-meta-theirs" ]
                                    [ text (ms (msgs.mergeLabelTheirs <> ": " <> theirsVal)) ]
                               ]
                        )
                    , H.div_ [ HP.class_ "tt-merge-choices" ]
                        [ metaBtn MetaChooseOurs   msgs.mergeChoiceOurs
                        , metaBtn MetaChooseTheirs msgs.mergeChoiceTheirs
                        ]
                    ]

    viewMergeRegion :: MergeSession -> Int -> MergeRegion -> View () () ClientState ClientAction
    viewMergeRegion mSess regionIdx (MergeClean ls) =
        let totalLines :: Int
            totalLines = length ls

            contextLines :: Int
            contextLines = 3

            isFoldable :: Bool
            isFoldable = totalLines > (contextLines * 2 + 2)

            isExpanded :: Bool
            isExpanded = Set.member regionIdx mSess.expandedCleanRegions
        in  if not isFoldable
                then H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat ls)) ]
                else if isExpanded
                    then H.div_ [ HP.class_ "tt-merge-clean-wrap" ]
                            [ H.div_ [ HP.class_ "tt-merge-clean-fold-bar" ]
                                [ H.span_ [] [ text (ms (Txt.pack (show totalLines) <> msgs.statsLinesUnit)) ]
                                , H.button_
                                    [ HP.type_ "button"
                                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                    , HE.onClick (ToggleMergeCleanRegion regionIdx)
                                    ]
                                    [ text (ms msgs.mergeActionCollapseClean) ]
                                ]
                            , H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat ls)) ]
                            ]
                    else
                        let headLines :: [Text]
                            headLines = take contextLines ls

                            tailLines :: [Text]
                            tailLines = drop (totalLines - contextLines) ls

                            hiddenCount :: Int
                            hiddenCount = totalLines - (contextLines * 2)
                        in  H.div_ [ HP.class_ "tt-merge-clean-wrap" ]
                                [ H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat headLines)) ]
                                , H.div_ [ HP.class_ "tt-merge-clean-fold-bar" ]
                                    [ H.span_ []
                                        [ text (ms (msgs.mergeCleanFoldedPrefix <> Txt.pack (show hiddenCount) <> msgs.mergeCleanFoldedSuffix)) ]
                                    , H.button_
                                        [ HP.type_ "button"
                                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                                        , HE.onClick (ToggleMergeCleanRegion regionIdx)
                                        ]
                                        [ text (ms msgs.mergeActionExpandClean) ]
                                    ]
                                , H.pre_ [ HP.class_ "tt-merge-clean" ] [ text (ms (Txt.concat tailLines)) ]
                                ]
    viewMergeRegion mSess _regionIdx (MergeConflict cb) =
        let mSelected :: Maybe ConflictChoice
            mSelected = Map.lookup cb.conflictIndex mSess.choices

            cardClass :: Text
            cardClass = case mSelected of
                Just _  -> "tt-merge-conflict-card tt-merge-conflict-card-resolved"
                Nothing -> "tt-merge-conflict-card"

            renderLines :: [Text] -> Text
            renderLines ls =
                let joined :: Text
                    joined = Txt.concat ls
                in  if Txt.null joined then msgs.mergeEmptyBlockHint else joined

            conflictInline :: ConflictInlineView
            conflictInline = computeConflictInline cb.oursLines cb.theirsLines

            renderConflictSide :: Text -> [Text] -> [[InlineSegment]] -> [View () () ClientState ClientAction]
            renderConflictSide markClass rawLines inlineLineSegs =
                let joined :: Text
                    joined = Txt.concat rawLines
                in  if Txt.null joined
                        then [ text (ms msgs.mergeEmptyBlockHint) ]
                        else if conflictInline.isFallback
                            then [ text (ms joined) ]
                            else concatMap (map (renderMergeSeg markClass)) inlineLineSegs

            renderMergeSeg :: Text -> InlineSegment -> View () () ClientState ClientAction
            renderMergeSeg markClass seg = case seg.kind of
                InlineEqual   -> text (ms seg.text)
                InlineChanged -> H.mark_ [ HP.class_ (ms markClass) ] [ text (ms seg.text) ]

            isCustomSelected :: Bool
            isCustomSelected = case mSelected of
                Just ChooseCustom{} -> True
                _                   -> False

            customInitialText :: Text
            customInitialText = case mSelected of
                Just choice -> resolveConflictBlock choice cb
                Nothing     -> Txt.concat cb.oursLines

            choiceBtn :: ConflictChoice -> Text -> View () () ClientState ClientAction
            choiceBtn choice labelText =
                let isSelected :: Bool
                    isSelected = mSelected == Just choice

                    btnClass :: Text
                    btnClass =
                        if isSelected
                            then "tt-btn tt-btn-primary tt-btn-xs"
                            else "tt-btn tt-btn-secondary tt-btn-xs"
                in  H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms btnClass)
                          , HE.onClick (SelectMergeChoice cb.conflictIndex choice)
                          ] <> disabledAttr mSess.isSavingMerge
                        )
                        [ text (ms labelText) ]

            customBtnClass :: Text
            customBtnClass =
                if isCustomSelected
                    then "tt-btn tt-btn-primary tt-btn-xs"
                    else "tt-btn tt-btn-secondary tt-btn-xs"
        in  H.div_
                [ HP.id_ (ms ("tt-merge-conflict-" <> Txt.pack (show cb.conflictIndex)))
                , HP.class_ (ms cardClass)
                ]
                [ H.div_ [ HP.class_ "tt-merge-sides" ]
                    [ H.div_ [ HP.class_ "tt-merge-side tt-merge-side-ours" ]
                        [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelOurs) ]
                        , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                            (renderConflictSide "tt-merge-inline-ours" cb.oursLines conflictInline.oursLines)
                        ]
                    , H.div_ [ HP.class_ "tt-merge-side tt-merge-side-theirs" ]
                        [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelTheirs) ]
                        , H.pre_ [ HP.class_ "tt-merge-side-pre" ]
                            (renderConflictSide "tt-merge-inline-theirs" cb.theirsLines conflictInline.theirsLines)
                        ]
                    ]
                , H.div_ [ HP.class_ "tt-merge-side" ]
                    [ H.div_ [ HP.class_ "tt-merge-side-label" ] [ text (ms msgs.mergeLabelBase) ]
                    , H.pre_ [ HP.class_ "tt-merge-side-pre" ] [ text (ms (renderLines cb.baseLines)) ]
                    ]
                , H.div_ [ HP.class_ "tt-merge-choices" ]
                    [ choiceBtn ChooseOurs            msgs.mergeChoiceOurs
                    , choiceBtn ChooseTheirs          msgs.mergeChoiceTheirs
                    , choiceBtn ChooseBothOursFirst   msgs.mergeChoiceBothOursFirst
                    , choiceBtn ChooseBothTheirsFirst msgs.mergeChoiceBothTheirsFirst
                    , choiceBtn ChooseBase            msgs.mergeChoiceBase
                    , H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ (ms customBtnClass)
                          , HE.onClick (SelectMergeChoice cb.conflictIndex (ChooseCustom customInitialText))
                          ] <> disabledAttr mSess.isSavingMerge
                        )
                        [ text (ms msgs.mergeChoiceCustom) ]
                    ]
                , case mSelected of
                    Just (ChooseCustom customTxt) ->
                        H.textarea_
                            ( [ HP.class_ "tt-merge-custom-input"
                              , HP.rows_ "4"
                              , HP.placeholder_ (ms msgs.mergeCustomPlaceholder)
                              , HP.value_ (ms customTxt)
                              , HE.onInput (SelectMergeChoice cb.conflictIndex . ChooseCustom . toTextFromMiso)
                              ] <> disabledAttr mSess.isSavingMerge
                            )
                    _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []
                ]

viewUnsavedNavModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> Text
    -> View () () ClientState ClientAction
viewUnsavedNavModal titleText bodyText saveLabel discardLabel cancelLabel =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms titleText)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick CancelPendingNavigation ] []
        , H.div_ [ HP.class_ "tt-modal-card" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick CancelPendingNavigation
                    ]
                    [ text (ms cancelLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-danger"
                    , HE.onClick ConfirmDiscardNavigation
                    ]
                    [ text (ms discardLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary"
                    , HE.onClick ConfirmSaveAndNavigate
                    ]
                    [ text (ms saveLabel) ]
                ]
            ]
        ]

viewConfirmModal ::
       Text
    -> Text
    -> Text
    -> Text
    -> ClientAction
    -> ClientAction
    -> Text
    -> View () () ClientState ClientAction
viewConfirmModal titleText bodyText confirmLabel cancelLabel onConfirm onCancel confirmClass =
    H.div_
        [ HP.class_ "tt-modal-backdrop"
        , HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms titleText)
        ]
        [ H.div_ [ HP.class_ "tt-modal-scrim", HE.onClick onCancel ] []
        , H.div_ [ HP.class_ "tt-modal-card" ]
            [ H.h2_ [ HP.class_ "tt-modal-title" ] [ text (ms titleText) ]
            , H.p_ [ HP.class_ "tt-modal-body" ] [ text (ms bodyText) ]
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick onCancel
                    ]
                    [ text (ms cancelLabel) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ (ms confirmClass)
                    , HE.onClick onConfirm
                    ]
                    [ text (ms confirmLabel) ]
                ]
            ]
        ]

data PasswordFieldConfig = PasswordFieldConfig
    { fieldId      :: !MisoString
    , fieldName    :: !MisoString
    , labelText    :: !Text
    , fieldValue   :: !Text
    , placeholder  :: !(Maybe Text)
    , autoComplete :: !MisoString
    , isVisible    :: !Bool
    , isDisabled   :: !Bool
    , onInputAct   :: !(Text -> ClientAction)
    , onToggleAct  :: !ClientAction
    }

-- | 個別の表示/非表示トグルボタン付きパスワード入力欄を描画する。
-- @\<label\>@ 内に @\<button\>@ をネストするとラベル押下時にボタン誤発火が起きるため、
-- @for@ / @id@ による明示紐付けと横並びラッパーを採用している。
viewPasswordField :: UiMessages -> PasswordFieldConfig -> View () () ClientState ClientAction
viewPasswordField msgs cfg =
    H.div_ [ HP.class_ "tt-field" ]
        [ H.label_
            [ HP.for_ cfg.fieldId
            , HP.class_ "tt-field-label"
            ]
            [ text (ms cfg.labelText) ]
        , H.div_ [ HP.class_ "tt-password-input-wrap" ]
            [ H.input_
                ( [ HP.id_ cfg.fieldId
                  , HP.type_ inputType
                  , HP.name_ cfg.fieldName
                  , HP.class_ "tt-input tt-password-input"
                  , HP.value_ (ms cfg.fieldValue)
                  , HP.autocomplete_ cfg.autoComplete
                  , textProp "autocapitalize" "none"
                  -- Miso の diffProps は "spellcheck" / "autocorrect" が DOM プロパティとして存在する場合
                  -- プロパティ代入を行うため、JS truthy 変換による意図しない有効化を防ぐべく boolProp False を渡す。
                  , boolProp "autocorrect" False
                  , boolProp "spellcheck" False
                  , HE.onInput (cfg.onInputAct . toTextFromMiso)
                  ]
                    <> placeholderAttr
                    <> disabledAttr cfg.isDisabled
                )
            , H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms toggleBtnClass)
                  , HP.aria_ "pressed" (if cfg.isVisible then "true" else "false")
                  , HP.aria_ "label" (ms toggleAriaLabel)
                  , HE.onClick cfg.onToggleAct
                  ] <> disabledAttr cfg.isDisabled
                )
                [ text (ms toggleLabel) ]
            ]
        ]
  where
    inputType :: MisoString
    inputType = if cfg.isVisible then "text" else "password"

    placeholderAttr :: [Attribute ClientState ClientAction]
    placeholderAttr = case cfg.placeholder of
        Just ph -> [ HP.placeholder_ (ms ph) ]
        Nothing -> []

    toggleLabel :: Text
    toggleLabel =
        if cfg.isVisible then msgs.actionHidePassword else msgs.actionShowPassword

    toggleAriaLabel :: Text
    toggleAriaLabel =
        cfg.labelText <> if cfg.isVisible then msgs.ariaHidePasswordSuffix else msgs.ariaShowPasswordSuffix

    toggleBtnClass :: Text
    toggleBtnClass =
        if cfg.isVisible
            then "tt-btn tt-btn-secondary tt-password-toggle-btn tt-password-toggle-btn-active"
            else "tt-btn tt-btn-secondary tt-password-toggle-btn"

disabledAttr :: Bool -> [Attribute ClientState ClientAction]
disabledAttr True  = [ HP.disabled_ ]
disabledAttr False = []

toTextFromMiso :: MisoString -> Text
toTextFromMiso = fromMisoString

-- | 空タイトルを UI カタログの「無題」ラベルへ補完して表示文字列を返す。
displayTitle :: UiMessages -> DocumentTitle -> Text
displayTitle msgs docTitle =
    let raw :: Text
        raw = toText docTitle
    in  if Txt.null raw then msgs.untitledDocument else raw

-- | ヘッダ等へ表示する簡潔なユーザーラベルを返す。
-- 表示名が設定されていれば表示名、未設定であれば @\"@username\"@ を返す。
displayUserLabel :: UserProfile -> Text
displayUserLabel profile = case profile.displayName of
    Just name -> toText name
    Nothing   -> "@" <> toText profile.username

-- | UTC タイムスタンプを一覧表示用の簡潔な日時文字列 (@YYYY-MM-DD HH:MM UTC@) へ整形する。
formatUtcTimestamp :: UTCTime -> Text
formatUtcTimestamp = Txt.pack . formatTime defaultTimeLocale "%Y-%m-%d %H:%M UTC"

-- | UTC タイムスタンプを指定タイムゾーンオフセット (分、JST は +540、有効範囲 -840〜+840) のローカル日時 (@YYYY-MM-DD HH:MM@) へ整形する。
formatLocalTimestamp :: Int -> UTCTime -> Text
formatLocalTimestamp offsetMins utc =
    let clamped :: Int
        clamped = max (-840) (min 840 offsetMins)

        tz      = minutesToTimeZone clamped
        zoned   = utcToZonedTime tz utc
    in  Txt.pack (formatTime defaultTimeLocale "%Y-%m-%d %H:%M" zoned)

-- | ISO 8601 日時文字列 (例: @2026-12-04T03:25:00Z@ または @2026-12-04T12:15:56+09:00@) を
-- 指定タイムゾーンオフセット (分) のローカル日時 (@YYYY-MM-DD HH:MM:SS@) へ整形する。
-- 解釈できない文字列は情報を欠落させないようそのまま返却する。
formatIsoTimestampLocal :: Int -> Text -> Text
formatIsoTimestampLocal offsetMins raw =
    let rawStr :: String
        rawStr = Txt.unpack (Txt.strip raw)

        mUtc :: Maybe UTCTime
        mUtc = case iso8601ParseM rawStr :: Maybe ZonedTime of
            Just zt -> Just (zonedTimeToUTC zt)
            Nothing -> iso8601ParseM rawStr :: Maybe UTCTime
    in  case mUtc of
            Nothing  -> raw
            Just utc ->
                let clamped :: Int
                    clamped = max (-840) (min 840 offsetMins)

                    tz      = minutesToTimeZone clamped
                    zoned   = utcToZonedTime tz utc
                in  Txt.pack (formatTime defaultTimeLocale "%Y-%m-%d %H:%M:%S" zoned)

-- | エディタ内検索の一致件数・エラー表示文字列を整形する。
formatSearchMatchCounter :: UiMessages -> SearchPanelState -> Text
formatSearchMatchCounter msgs sp
    | Txt.null sp.query       = ""
    | isJust sp.regexError    = msgs.searchInvalidRegex
    | sp.matchCount == 0      = msgs.searchNoMatches
    | sp.activeMatch > 0      =
        Txt.pack (show sp.activeMatch) <> " / " <> countText <> msgs.documentsCountUnit
    | otherwise               =
        countText <> msgs.documentsCountUnit
  where
    countText :: Text
    countText =
        Txt.pack (show sp.matchCount) <> if sp.matchCapped then "+" else ""
