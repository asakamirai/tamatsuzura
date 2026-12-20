{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Chrome
    ( viewAuthScreen
    , viewHeader
    , viewHeaderMenuItems
    , viewNotifications
    , viewNoticeToast
    ) where

import qualified Data.Map.Strict                 as Map
import           Data.Maybe                      (isJust, isNothing)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso
    ( View
    , boolProp
    , text
    , textProp
    )
import qualified Miso.Html.Element               as H
import qualified Miso.Html.Event                 as HE
import qualified Miso.Html.Property              as HP
import           Miso.String                     (MisoString, ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DraftCenterMergeAction(..)
    , TemplateAction(..)
    , AuthAction(..)
    , BackupZipAction(..)
    , DisplayAction(..)
    , DocumentsAction(..)
    , OfflineSyncAction(..)
    , PaletteAction(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveMenu(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , DeviceState(..)
    , MultiImportState(..)
    , NoticePersistence(..)
    , SessionState(..)
    , SettingsTab(..)
    , StatusNotice(..)
    , VersionInfoModalState(..)
    , WorkspaceAuthMode
    , WorkspaceState(..)
    , authModeIsSwrPending
    , authModeIsSwrUnconfirmed
    , authModeSession
    , authModeUserProfile
    , conflictMergeMaybe
    , isCommandPaletteOpen
    , isDraftCenterOpen
    , isMenuOpen
    , isTemplateModalOpen
    , settingsModalTabMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( countDraftCenterItems
    , isSettingsTabOpen
    )
import           TamaTsuzura.Client.DraftStorage (StoredDraft(..))
import           TamaTsuzura.Client.Ids          (ReqSeq(..))
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , SyncedDisplaySettings(..)
    , ThemeMode(..)
    , computeSyncStatus
    , isMergeableConflict
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , formatTitleWithCustomShortcut
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , disabledAttr
    , displayTitle
    , displayUserLabel
    , toTextFromMiso
    , viewAdaptiveLabel
    , viewErrorBanner
    , viewPasswordField
    , viewSettingsIcon
    , viewThemeIcon
    )
import           TamaTsuzura.Common.Auth         (UserProfile)
import           TamaTsuzura.Common.Text         (ToText(..))

-- | 未認証時のログイン／新規アカウント登録画面を描画する。
viewAuthScreen :: UiMessages -> Bool -> AuthFormState -> View () () ClientState ClientAction
viewAuthScreen msgs allowReg form =
    H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-auth-shell" ]
        [ H.section_ [ HP.class_ "tt-auth-card", HP.aria_ "label" (ms headingText) ]
            [ if allowReg
                then H.div_
                    [ HP.class_ "tt-segmented"
                    , HP.role_ "tablist"
                    , HP.aria_ "label" (ms msgs.editorToolsUi.tablistAuthModeAria)
                    ]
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
                , HE.onSubmit (AuthAct SubmitAuthForm)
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
                              , HE.onInput (AuthAct . UpdateAuthUsername . toTextFromMiso)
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
                            , onInputAct   = AuthAct . UpdateAuthPassword
                            , onToggleAct  = AuthAct ToggleAuthPasswordVisibility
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
            , H.div_ [ HP.class_ "tt-auth-footer-links" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-auth-settings-link"
                    , HE.onClick (DisplayAct (OpenSettingsModal SettingsTabDisplay))
                    ]
                    [ text (ms msgs.editorToolsUi.settingsTabDisplay) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-version-trigger-btn"
                    , HE.onClick (DisplayAct (OpenSettingsModal SettingsTabAbout))
                    ]
                    [ text (ms msgs.versionUi.actionOpenVersionInfo) ]
                ]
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
                  , textProp "tabindex" (if isActive then "0" else "-1")
                  , HE.onClick (AuthAct (SwitchAuthMode target))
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
                      , HE.onInput (AuthAct . UpdateAuthDisplayName . toTextFromMiso)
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
                , onInputAct   = AuthAct . UpdateAuthPasswordConfirm
                , onToggleAct  = AuthAct ToggleAuthPasswordConfirmVisibility
                }
            ]

-- | アプリケーション上部ヘッダ（ブランド・接続/同期バッジ・新規作成・メニュー）を描画する。
viewHeader :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewHeader msgs state =
    H.header_ [ HP.class_ "tt-header" ]
        [ H.div_ [ HP.class_ "tt-brand" ]
            [ H.h1_ [ HP.class_ "tt-title" ] [ text (ms msgs.appTitle) ]
            , H.p_ [ HP.class_ "tt-subtitle" ] [ text (ms msgs.appSubtitle) ]
            ]
        , H.div_ [ HP.class_ "tt-header-actions" ]
            ( [ H.div_ [ HP.class_ "tt-header-status-strip" ]
                    ( viewConnectionBadge msgs state.device.networkStatus state.device.connectionStatus
                    : viewSyncStatusIndicator msgs state
                    )
              ]
                <> headerPrimaryActions
                <> [ H.div_ [ HP.class_ "tt-overflow-wrap" ]
                        ( [ H.button_
                                [ HP.type_ "button"
                                , HP.id_ "tt-header-menu-trigger"
                                , HP.class_ (ms headerMenuBtnClass)
                                , HP.aria_ "label" (ms msgs.actionHeaderMenu)
                                , HP.title_ (ms msgs.actionHeaderMenu)
                                , HP.aria_ "expanded" (if isMenuOpen MenuHeader state then "true" else "false")
                                , HE.onClick (DisplayAct ToggleHeaderMenu)
                                ]
                                (viewAdaptiveLabel msgs.actionHeaderMenu msgs.actionHeaderMenuCompact)
                          ]
                            <> [ H.div_
                                    [ HP.class_ "tt-overflow-backdrop"
                                    , HE.onClick (DisplayAct CloseOverflowMenus)
                                    ]
                                    []
                               | isMenuOpen MenuHeader state
                               ]
                            <> [ H.div_ [ HP.class_ (ms headerMenuPanelClass) ]
                                    (viewHeaderMenuItems msgs state)
                               ]
                        )
                   ]
            )
        ]
  where
    headerMenuBtnClass :: Text
    headerMenuBtnClass =
        if isMenuOpen MenuHeader state
            then "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn tt-btn-active"
            else "tt-btn tt-btn-secondary tt-btn-compact tt-mobile-only tt-compact-icon-btn"

    headerMenuPanelClass :: Text
    headerMenuPanelClass =
        if isMenuOpen MenuHeader state
            then "tt-overflow-panel tt-overflow-open"
            else "tt-overflow-panel"

    headerPrimaryActions :: [View () () ClientState ClientAction]
    headerPrimaryActions = case state.session of
        SessionWorkspace authMode ws -> [ sidebarToggleButton, createDocButton authMode ws, themeCycleButton, settingsButton ]
        _                            -> [ themeCycleButton, settingsButton ]

    themeCycleButton :: View () () ClientState ClientAction
    themeCycleButton =
        let themeLabel :: Text
            themeLabel = case state.device.displaySettings.synced.theme of
                ThemeSystem       -> msgs.displayThemeSystem
                ThemeLight        -> msgs.displayThemeLight
                ThemeDark         -> msgs.displayThemeDark
                ThemeSepia        -> msgs.editorToolsUi.displayThemeSepia
                ThemeHighContrast -> msgs.editorToolsUi.displayThemeHighContrast

            ariaLabel :: Text
            ariaLabel = msgs.editorToolsUi.headerThemeCycleAria <> ": " <> themeLabel
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-header-theme-btn"
                , HP.aria_ "label" (ms ariaLabel)
                , HP.title_ (ms ariaLabel)
                , textProp "data-keep-editor-focus" "true"
                , HE.onClick (DisplayAct CycleThemeMode)
                ]
                [ viewThemeIcon
                , H.span_ [ HP.class_ "tt-label-full" ] [ text (ms themeLabel) ]
                ]

    settingsButton :: View () () ClientState ClientAction
    settingsButton =
        let isOpen :: Bool
            isOpen = isJust (settingsModalTabMaybe state)

            btnClass :: Text
            btnClass =
                if isOpen
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-header-settings-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-compact-icon-btn tt-header-settings-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms btnClass)
                , HP.aria_ "label" (ms msgs.editorToolsUi.settingsActionOpen)
                , HP.title_ (ms msgs.editorToolsUi.settingsActionOpen)
                , HP.aria_ "expanded" (if isOpen then "true" else "false")
                , HE.onClick (DisplayAct (OpenSettingsModal SettingsTabDisplay))
                ]
                [ viewSettingsIcon
                , H.span_ [ HP.class_ "tt-label-full" ] [ text (ms msgs.editorToolsUi.settingsActionOpen) ]
                ]

    sidebarToggleButton :: View () () ClientState ClientAction
    sidebarToggleButton =
        let isExpanded :: Bool
            isExpanded = not state.device.displaySettings.device.sidebarCollapsed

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
                , HE.onClick (DisplayAct ToggleDesktopSidebar)
                ]
                [ text (ms msgs.editorToolsUi.actionSidebarShort) ]

    createDocButton :: WorkspaceAuthMode -> WorkspaceState -> View () () ClientState ClientAction
    createDocButton authMode ws =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-primary tt-btn-compact tt-compact-icon-btn"
              , HP.aria_ "label" (ms createLabel)
              , HP.title_ (ms createLabel)
              , HE.onClick (DocumentsAct RequestCreateDocument)
              ] <> disabledAttr isCreatingOrImporting
            )
            (viewAdaptiveLabel createLabel createCompactLabel)
      where
        createLabel :: Text
        createLabel =
            if ws.isCreatingDocument
                then msgs.actionCreating
                else msgs.actionNewDocument

        createCompactLabel :: Text
        createCompactLabel =
            if ws.isCreatingDocument
                then msgs.actionCreatingCompact
                else msgs.actionNewDocumentCompact

        isCreatingOrImporting :: Bool
        isCreatingOrImporting =
            ws.isCreatingDocument
                || ws.isImportingDocument
                || isJust ws.duplicatingDocId
                || ws.isLoggingOut
                || authModeIsSwrPending authMode

-- | ヘッダおよび狭幅モバイル文書一覧下部メニューで共有するオーバーフロー項目一覧を描画する (M70 Phase 1 / M78 RF-UI-02)。
viewHeaderMenuItems :: UiMessages -> ClientState -> [View () () ClientState ClientAction]
viewHeaderMenuItems msgs state =
    case state.session of
        SessionWorkspace authMode ws ->
            workspaceHeaderSecondaryButtons authMode ws
        SessionBooting ->
            [ reloadOnlyButton True ]
        SessionUnauthenticated form _ _ ->
            [ aboutVersionButton
            , reloadOnlyButton form.isSubmitting
            ]
        SessionPublicShare{} ->
            []
  where
    aboutVersionButton :: View () () ClientState ClientAction
    aboutVersionButton =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (if isSettingsTabOpen SettingsTabAbout state then "tt-btn tt-btn-secondary tt-btn-compact tt-version-trigger-btn tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact tt-version-trigger-btn")
            , HP.aria_ "expanded" (if isSettingsTabOpen SettingsTabAbout state then "true" else "false")
            , HE.onClick (DisplayAct (OpenSettingsModal SettingsTabAbout))
            ]
            [ text (ms msgs.versionUi.actionOpenVersionInfo) ]

    workspaceHeaderSecondaryButtons :: WorkspaceAuthMode -> WorkspaceState -> [View () () ClientState ClientAction]
    workspaceHeaderSecondaryButtons authMode ws =
        [ H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if isCommandPaletteOpen state
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-launcher-trigger-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-launcher-trigger-btn"
                )
            , HP.aria_ "label" (ms msgs.editorToolsUi.actionUnifiedLauncherAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.device.shortcutPlatform ws.customShortcuts msgs.editorToolsUi.actionUnifiedLauncher ScQuickSwitcher))
            , HP.aria_ "expanded" (if isCommandPaletteOpen state then "true" else "false")
            , HE.onClick (PaletteAct OpenQuickSwitcher)
            ]
            [ text (ms msgs.editorToolsUi.actionUnifiedLauncher) ]
        , templateModalButton
        , draftCenterButton
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick (AuthAct RefreshAll)
              ] <> disabledAttr isRefreshing
            )
            [ text (ms msgs.actionReload) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ (if isSettingsTabOpen SettingsTabAccount state then "tt-user-pill tt-user-pill-btn tt-btn-active" else "tt-user-pill tt-user-pill-btn")
              , HP.title_ (ms (toText userProf <> " - " <> msgs.accountSettingsTitle))
              , HP.aria_ "expanded" (if isSettingsTabOpen SettingsTabAccount state then "true" else "false")
              , HE.onClick (DisplayAct (OpenSettingsModal SettingsTabAccount))
              ] <> disabledAttr (ws.isLoggingOut || state.device.versionInfo.isRebuildingCache || authModeIsSwrPending authMode)
            )
            [ text (ms (displayUserLabel userProf)) ]
        , H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick (AuthAct RequestLogout)
              ]
                <> [ HP.title_ (ms msgs.tooltipLogoutOfflineLocal) | isOfflineMode ]
                <> disabledAttr (ws.isLoggingOut || authModeIsSwrUnconfirmed authMode)
            )
            [ text (ms logoutLabel) ]
        ]
      where
        userProf :: UserProfile
        userProf = authModeUserProfile authMode

        isOfflineAuth :: Bool
        isOfflineAuth = isNothing (authModeSession authMode)

        isOfflineMode :: Bool
        isOfflineMode = isOfflineAuth || state.device.networkStatus == NetworkOffline

        logoutLabel :: Text
        logoutLabel =
            if ws.isLoggingOut
                then msgs.actionLoggingOut
                else msgs.actionLogout

        isRefreshing :: Bool
        isRefreshing = ws.isLoadingDocuments || state.device.connectionStatus == ConnChecking || ws.isLoggingOut

        templateModalButton :: View () () ClientState ClientAction
        templateModalButton =
            let btnClass :: Text
                btnClass =
                    if isTemplateModalOpen state
                        then "tt-btn tt-btn-secondary tt-btn-compact tt-header-template-btn tt-btn-active"
                        else "tt-btn tt-btn-secondary tt-btn-compact tt-header-template-btn"
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnClass)
                      , HP.aria_ "label" (ms msgs.templateUi.actionOpenTemplateModalAria)
                      , HP.title_ (ms msgs.templateUi.actionOpenTemplateModalAria)
                      , HP.aria_ "expanded" (if isTemplateModalOpen state then "true" else "false")
                      , HE.onClick (TemplateAct TplActOpenModal)
                      ] <> disabledAttr (ws.isLoggingOut || authModeIsSwrPending authMode)
                    )
                    [ text (ms msgs.templateUi.actionOpenTemplateModal) ]

        draftCenterButton :: View () () ClientState ClientAction
        draftCenterButton =
            let itemCount :: Int
                itemCount = countDraftCenterItems state

                btnClass :: Text
                btnClass =
                    "tt-btn tt-btn-secondary tt-btn-compact tt-header-draft-center-btn"
                        <> (if isDraftCenterOpen state then " tt-btn-active" else "")
                        <> (if itemCount > 0 then " tt-draft-center-has-items" else "")
            in  H.button_
                    ( [ HP.type_ "button"
                      , HP.class_ (ms btnClass)
                      , HP.aria_ "label" (ms msgs.diffUi.actionOpenDraftCenterAria)
                      , HP.title_ (ms msgs.diffUi.actionOpenDraftCenterAria)
                      , HP.aria_ "expanded" (if isDraftCenterOpen state then "true" else "false")
                      , HE.onClick (DraftCenterMergeAct OpenDraftCenter)
                      ] <> disabledAttr (ws.isLoggingOut || authModeIsSwrPending authMode)
                    )
                    [ H.span_ [] [ text (ms msgs.diffUi.actionOpenDraftCenter) ]
                    , if itemCount > 0
                        then H.span_ [ HP.class_ "tt-draft-center-count-badge" ] [ text (ms (Txt.pack (show itemCount))) ]
                        else H.span_ [ HP.class_ "tt-slot-empty" ] []
                    ]

    reloadOnlyButton :: Bool -> View () () ClientState ClientAction
    reloadOnlyButton isDisabled =
        H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
              , HE.onClick (AuthAct RefreshAll)
              ] <> disabledAttr isDisabled
            )
            [ text (ms msgs.actionReload) ]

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
viewSyncStatusIndicator msgs state = case state.session of
    SessionWorkspace authMode ws -> renderStatus authMode ws
    _                            -> []
  where
    renderStatus :: WorkspaceAuthMode -> WorkspaceState -> [View () () ClientState ClientAction]
    renderStatus authMode ws = case computeSyncStatus ws.syncingDocId ws.pendingSaves ws.syncConflicts of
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
                  , HE.onClick (OfflineSyncAct TriggerSyncQueue)
                  ] <> disabledAttr (isJust ws.activeSave || isJust ws.syncingDocId || authModeIsSwrPending authMode)
                )
                [ text (ms msgs.actionSyncNow) ]
            ]
        SyncConflictDetected count ->
            [ H.span_ [ HP.class_ "tt-badge tt-badge-conflict", HP.role_ "alert" ]
                [ text (ms (msgs.syncStatusConflictPrefix <> Txt.pack (show count) <> msgs.documentsCountUnit)) ]
            ]
                <> if Map.null ws.pendingSaves
                    then []
                    else
                        [ H.span_ [ HP.class_ "tt-badge tt-badge-pending", HP.role_ "status" ]
                            [ text (ms (msgs.syncStatusPendingPrefix <> Txt.pack (show (Map.size ws.pendingSaves)) <> msgs.documentsCountUnit)) ]
                        , H.button_
                            ( [ HP.type_ "button"
                              , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact"
                              , HE.onClick (OfflineSyncAct TriggerSyncQueue)
                              ] <> disabledAttr (isJust ws.activeSave || isJust ws.syncingDocId || authModeIsSwrPending authMode)
                            )
                            [ text (ms msgs.actionSyncNow) ]
                        ]

-- | オフラインキャッシュ・競合・孤立ドラフト・エラー等の通知バナー領域を描画する。
viewNotifications :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewNotifications msgs state =
    H.div_ [ HP.class_ "tt-notifications" ]
        ( [ if isJust (conflictMergeMaybe state)
                then H.div_ [ HP.class_ "tt-slot-empty" ] []
                else viewErrorBanner msgs state.device.lastError
          , viewMultiImportProgressBanner msgs state
          , viewOfflineCacheBanner msgs state
          ]
            <> case state.session of
                SessionWorkspace authMode ws ->
                    map (viewOrphanedDraftBanner msgs state authMode ws) (Map.elems ws.orphanedDrafts)
                        <> map (viewSyncConflictBanner msgs state authMode ws) (Map.elems ws.syncConflicts)
                _ -> []
        )

viewMultiImportProgressBanner :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewMultiImportProgressBanner msgs state = case state.session of
    SessionWorkspace _ ws -> case (ws.isImportingDocument, ws.multiImport.multiImportProgress) of
        (True, Just (doneCnt, totalCnt)) ->
            let pct :: Int
                pct = if totalCnt > 0 then min 100 ((doneCnt * 100) `div` totalCnt) else 0

                labelTxt :: Text
                labelTxt =
                    msgs.backupZipUi.multiImportProgressPrefix
                        <> " ("
                        <> Txt.pack (show doneCnt)
                        <> " / "
                        <> Txt.pack (show totalCnt)
                        <> msgs.documentsCountUnit
                        <> ")"
            in  H.div_ [ HP.class_ "tt-banner tt-banner-info tt-multi-import-banner", HP.role_ "status" ]
                    [ H.div_ [ HP.class_ "tt-multi-import-header" ]
                        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms labelTxt) ]
                        , H.button_
                            [ HP.type_ "button"
                            , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs tt-multi-import-cancel-btn"
                            , HE.onClick (BackupZipAct CancelMultiImport)
                            ]
                            [ text (ms msgs.actionCancel) ]
                        ]
                    , H.progress_
                        [ HP.class_ "tt-backup-progress-bar"
                        , HP.value_ (ms (Txt.pack (show pct)))
                        , HP.max_ "100"
                        , HP.aria_ "label" (ms msgs.backupZipUi.multiImportProgressPrefix)
                        , HP.aria_ "valuetext" (ms labelTxt)
                        ]
                        []
                    ]
        _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []
    _ -> H.div_ [ HP.class_ "tt-slot-empty" ] []

viewOfflineCacheBanner :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewOfflineCacheBanner msgs state = case state.session of
    SessionWorkspace _ ws | ws.isServingOfflineCache ->
        H.div_ [ HP.class_ "tt-banner tt-banner-info", HP.role_ "status" ]
            [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms msgs.offlineCacheBanner) ] ]
    _ ->
        H.div_ [ HP.class_ "tt-slot-empty" ] []

viewSyncConflictBanner ::
       UiMessages
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> SyncConflict
    -> View () () ClientState ClientAction
viewSyncConflictBanner msgs state authMode ws conflict =
    H.div_ [ HP.class_ "tt-banner tt-banner-warn tt-conflict-banner", HP.role_ "alert" ]
        [ H.span_ [ HP.class_ "tt-banner-text" ]
            [ text (ms (msgs.conflictBannerPrefix <> displayTitle msgs conflict.localSave.title)) ]
        , H.span_ [ HP.class_ "tt-conflict-meta" ]
            [ text (ms (conflict.reason <> " (base r" <> toText conflict.localSave.baseRevision <> ")")) ]
        , H.div_ [ HP.class_ "tt-banner-actions" ]
            ( [ H.button_
                  ( [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-primary tt-btn-xs"
                    , HE.onClick (DraftCenterMergeAct (OpenConflictMerge conflict.docId))
                    ] <> disabledAttr (state.device.networkStatus == NetworkOffline || isNothing (authModeSession authMode) || authModeIsSwrPending authMode || isJust (conflictMergeMaybe state))
                  )
                  [ text (ms msgs.actionOpenConflictMerge) ]
              | isMergeableConflict conflict
              ]
                <> [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                          , HE.onClick (OfflineSyncAct (RecoverConflictAsNewDocument conflict.docId))
                          ] <> disabledAttr (state.device.networkStatus == NetworkOffline || isNothing (authModeSession authMode) || authModeIsSwrPending authMode || ws.isCreatingDocument || ws.isImportingDocument)
                        )
                        [ text (ms msgs.actionRecoverConflictAsNew) ]
                   ]
                <> [ H.button_
                        [ HP.type_ "button"
                        , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                        , HE.onClick (OfflineSyncAct (ApplyConflictLocalCopy conflict.docId))
                        ]
                        [ text (ms msgs.actionApplyConflictLocal) ]
                   | conflict.kind /= ConflictServerNotFound && conflict.kind /= ConflictInTrash
                   ]
                <> [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                          , HE.onClick (OfflineSyncAct (DismissSyncConflict conflict.docId))
                          ] <> disabledAttr (authModeIsSwrPending authMode)
                        )
                        [ text (ms msgs.actionDismissConflict) ]
                   ]
            )
        ]

viewOrphanedDraftBanner ::
       UiMessages
    -> ClientState
    -> WorkspaceAuthMode
    -> WorkspaceState
    -> StoredDraft
    -> View () () ClientState ClientAction
viewOrphanedDraftBanner msgs state authMode ws sd =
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
                      , HE.onClick (OfflineSyncAct (RecoverOrphanedDraft sd.docId))
                      ] <> disabledAttr (state.device.networkStatus == NetworkOffline || ws.isCreatingDocument || ws.isImportingDocument || isNothing (authModeSession authMode))
                    )
                    [ text (ms msgs.actionRecoverOrphanDraft) ]
                , H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                    , HE.onClick (OfflineSyncAct (DiscardOrphanedDraft sd.docId))
                    ]
                    [ text (ms msgs.actionDiscardDraft) ]
                ]
            ]

-- | レイアウトに影響しない正常系フローティングトーストを描画する。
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
                        , textProp "data-toast-seq" (ms (Txt.pack (show notice.noticeSeq.unWrap)))
                        , textProp "data-keep-editor-focus" "true"
                        , HE.onClick (DisplayAct DismissNotice)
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
