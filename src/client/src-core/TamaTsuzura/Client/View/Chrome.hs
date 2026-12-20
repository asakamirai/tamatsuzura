{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Chrome
    ( viewAuthScreen
    , viewDisplaySettingsBar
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
import           TamaTsuzura.Client.App
    ( AccountSettingsState(..)
    , AuthFormMode(..)
    , AuthFormState(..)
    , AuthState(..)
    , ClientAction(..)
    , ClientState(..)
    , ConnectionStatus(..)
    , MultiImportState(..)
    , NoticePersistence(..)
    , StatusNotice(..)
    , TemplateAction(..)
    , TemplateModalState(..)
    , VersionInfoModalState(..)
    , countDraftCenterItems
    , currentAuthSession
    , currentUserProfile
    , isSwrAuthUnconfirmed
    , isSwrPending
    , DraftCenterState(..)
    , QuickPaletteState(..)
    , ExtensionRuntimeState(..)
    , VersionInfoAction(..)
    , AccountSettingsAction(..)
    , DraftCenterMergeAction(..)
    )
import           TamaTsuzura.Client.DraftStorage (StoredDraft(..))
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , DiffUiMessages(..)
    , EditorToolsMessages(..)
    , PaletteUiMessages(..)
    , PrefsSyncUiMessages(..)
    , TemplateUiMessages(..)
    , UiMessages(..)
    , VersionUiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync
    ( ConflictKind(..)
    , DeviceLayoutPrefs(..)
    , DisplaySettings(..)
    , SyncedDisplaySettings(..)
    , EditorContentWidth(..)
    , EditorFontFamily(..)
    , EditorFontSize(..)
    , EditorLineHeight(..)
    , IdleAutoSaveInterval(..)
    , LayoutDensity(..)
    , MobileToolbarPosition(..)
    , NetworkStatus(..)
    , PendingSyncSave(..)
    , PreviewWritingDirection(..)
    , SyncConflict(..)
    , SyncStatus(..)
    , ThemeMode(..)
    , UiLocale(..)
    , computeSyncStatus
    , isMergeableConflict
    )
import           TamaTsuzura.Client.QuickPalette (PaletteMode(..))
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutId(..)
    , formatTitleWithCustomShortcut
    )
import           TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , canSyncPrefsNow
    , disabledAttr
    , displayTitle
    , displayUserLabel
    , isPrefsSyncBusy
    , toTextFromMiso
    , viewAdaptiveLabel
    , viewErrorBanner
    , viewPasswordField
    , viewPrefsSyncBadge
    , viewSyncDisplaySegmented
    )
import           TamaTsuzura.Common.Auth
    ( AuthSessionResponse(..)
    , UserProfile(..)
    )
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
                  , textProp "tabindex" (if isActive then "0" else "-1")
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

-- | ヘッダ直下の表示設定パネル（テーマ・文字サイズ・密度・詳細執筆設定・バージョン情報）を描画する。
viewDisplaySettingsBar ::
       UiMessages
    -> ClientState
    -> View () () ClientState ClientAction
viewDisplaySettingsBar msgs state =
    if isJust state.publicShareView
        then H.div_ [ HP.class_ "tt-display-settings-bar tt-public-display-settings-bar", HP.role_ "region", HP.aria_ "label" (ms msgs.actionDisplaySettings) ]
            [ H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayThemeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayThemeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented tt-display-theme-segmented" ]
                    [ themeBtn ThemeSystem       msgs.displayThemeSystem
                    , themeBtn ThemeLight        msgs.displayThemeLight
                    , themeBtn ThemeDark         msgs.displayThemeDark
                    , themeBtn ThemeSepia        toolsUi.displayThemeSepia
                    , themeBtn ThemeHighContrast toolsUi.displayThemeHighContrast
                    ]
                ]
            , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayFontSizeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayFontSizeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ sizeBtn FontSmall  msgs.displayFontSmall
                    , sizeBtn FontMedium msgs.displayFontMedium
                    , sizeBtn FontLarge  msgs.displayFontLarge
                    , sizeBtn FontXLarge toolsUi.displayFontXLarge
                    ]
                ]
            , H.div_ [ HP.class_ "tt-display-setting-group tt-display-locale-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayLocaleLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayLocaleLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ localeBtn LocaleAuto toolsUi.displayLocaleAuto
                    , localeBtn LocaleJa   toolsUi.displayLocaleJa
                    , localeBtn LocaleEn   toolsUi.displayLocaleEn
                    ]
                ]
            , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayFontFamilyLabel) ]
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
            , H.div_ [ HP.class_ "tt-display-setting-group tt-display-vertical-indent-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayVerticalIndentLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.displayVerticalIndentHint) ]
                    [ text (ms toolsUi.displayVerticalIndentLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ verticalIndentBtn False toolsUi.displayVerticalIndentOff
                    , verticalIndentBtn True  toolsUi.displayVerticalIndentOn
                    ]
                ]
            ]
        else H.div_ [ HP.class_ "tt-display-settings-bar", HP.role_ "region", HP.aria_ "label" (ms msgs.actionDisplaySettings) ]
        ( [ H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayThemeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayThemeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented tt-display-theme-segmented" ]
                    [ themeBtn ThemeSystem       msgs.displayThemeSystem
                    , themeBtn ThemeLight        msgs.displayThemeLight
                    , themeBtn ThemeDark         msgs.displayThemeDark
                    , themeBtn ThemeSepia        toolsUi.displayThemeSepia
                    , themeBtn ThemeHighContrast toolsUi.displayThemeHighContrast
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group", HP.role_ "group", HP.aria_ "label" (ms msgs.displayFontSizeLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms msgs.displayFontSizeLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ sizeBtn FontSmall  msgs.displayFontSmall
                    , sizeBtn FontMedium msgs.displayFontMedium
                    , sizeBtn FontLarge  msgs.displayFontLarge
                    , sizeBtn FontXLarge toolsUi.displayFontXLarge
                    ]
                ]
          , H.div_ [ HP.class_ "tt-display-setting-group tt-display-locale-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayLocaleLabel) ]
                [ H.span_ [ HP.class_ "tt-display-setting-label" ] [ text (ms toolsUi.displayLocaleLabel) ]
                , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                    [ localeBtn LocaleAuto toolsUi.displayLocaleAuto
                    , localeBtn LocaleJa   toolsUi.displayLocaleJa
                    , localeBtn LocaleEn   toolsUi.displayLocaleEn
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
                    , HE.onClick (VersionInfoAct OpenVersionInfoModal)
                    ]
                    [ text (ms msgs.versionUi.actionOpenVersionInfo) ]
                ]
          ]
            <> [ H.div_
                    [ HP.class_ "tt-display-advanced-backdrop"
                    , HE.onClick ToggleDisplayAdvancedSettings
                    ]
                    []
               | advancedOpen
               ]
            <> [ H.div_
                    [ HP.class_ "tt-display-advanced-section"
                    , HP.role_ "group"
                    , HP.aria_ "label" (ms toolsUi.displayAdvancedToggle)
                    ]
                    [ H.div_ [ HP.class_ "tt-display-advanced-sheet-header" ]
                        [ H.span_ [ HP.class_ "tt-sheet-handle", HP.aria_ "hidden" "true" ] []
                        , H.div_ [ HP.class_ "tt-display-advanced-sheet-title-row" ]
                            [ H.span_ [ HP.class_ "tt-display-advanced-sheet-title" ] [ text (ms toolsUi.displayAdvancedToggle) ]
                            , H.button_
                                [ HP.type_ "button"
                                , HP.class_ "tt-btn tt-btn-ghost tt-btn-compact tt-display-advanced-sheet-close"
                                , HP.aria_ "label" (ms toolsUi.actionCloseAdvancedSettingsAria)
                                , textProp "data-sheet-close" "true"
                                , HE.onClick ToggleDisplayAdvancedSettings
                                ]
                                [ text (ms toolsUi.actionCloseAdvancedSettings) ]
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-advanced-body" ]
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
                    , H.div_ [ HP.class_ "tt-display-setting-group tt-display-remember-view-mode-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayRememberViewModeLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.displayRememberViewModeHint) ]
                            [ text (ms toolsUi.displayRememberViewModeLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ rememberViewModeBtn True  toolsUi.displayRememberViewModeOn
                            , rememberViewModeBtn False toolsUi.displayRememberViewModeOff
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group tt-display-gfm-breaks-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayMarkdownGfmBreaksLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.displayMarkdownGfmBreaksHint) ]
                            [ text (ms toolsUi.displayMarkdownGfmBreaksLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ gfmBreaksBtn False toolsUi.displayMarkdownGfmBreaksOff
                            , gfmBreaksBtn True  toolsUi.displayMarkdownGfmBreaksOn
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group tt-display-vertical-indent-group", HP.role_ "group", HP.aria_ "label" (ms toolsUi.displayVerticalIndentLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms toolsUi.displayVerticalIndentHint) ]
                            [ text (ms toolsUi.displayVerticalIndentLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ verticalIndentBtn False toolsUi.displayVerticalIndentOff
                            , verticalIndentBtn True  toolsUi.displayVerticalIndentOn
                            ]
                        ]
                    , H.div_ [ HP.class_ "tt-display-setting-group tt-display-idle-autosave-group", HP.role_ "group", HP.aria_ "label" (ms msgs.diffUi.displayIdleAutoSaveLabel) ]
                        [ H.span_ [ HP.class_ "tt-display-setting-label", HP.title_ (ms msgs.diffUi.displayIdleAutoSaveHint) ]
                            [ text (ms msgs.diffUi.displayIdleAutoSaveLabel) ]
                        , H.div_ [ HP.class_ "tt-segmented tt-display-segmented" ]
                            [ idleAutoSaveBtn IdleAutoSaveOff  msgs.diffUi.displayIdleAutoSaveOff
                            , idleAutoSaveBtn IdleAutoSave30s  msgs.diffUi.displayIdleAutoSave30s
                            , idleAutoSaveBtn IdleAutoSave60s  msgs.diffUi.displayIdleAutoSave60s
                            , idleAutoSaveBtn IdleAutoSave120s msgs.diffUi.displayIdleAutoSave120s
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
                                        , viewSyncDisplaySegmented pUi ds.device.syncDisplaySettings state.isLoggingOut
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
                    ]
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
            active = ds.synced.theme == mode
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
            active = ds.synced.fontSize == sz
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetEditorFontSize sz)
                ]
                [ text (ms labelTxt) ]

    localeBtn :: UiLocale -> Text -> View () () ClientState ClientAction
    localeBtn loc labelTxt =
        let active :: Bool
            active = ds.synced.locale == loc
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetUiLocale loc)
                ]
                [ text (ms labelTxt) ]

    densityBtn :: LayoutDensity -> Text -> View () () ClientState ClientAction
    densityBtn density labelTxt =
        let active :: Bool
            active = ds.device.layoutDensity == density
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
            active = ds.device.mobileToolbarPosition == pos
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
            active = ds.synced.showInvisibles == enabled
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
            active = ds.synced.fontFamily == fam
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
            active = ds.synced.lineHeight == lh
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
            active = ds.synced.contentWidth == widthMode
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
            active = ds.synced.showLineNumbers == enabled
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
            active = ds.synced.lineWrapping == enabled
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
            active = ds.synced.typewriterScroll == enabled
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
            active = ds.synced.scrollSyncEnabled == enabled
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
            active = ds.synced.previewWritingDirection == dir
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetPreviewWritingDirection dir)
                ]
                [ text (ms labelTxt) ]

    rememberViewModeBtn :: Bool -> Text -> View () () ClientState ClientAction
    rememberViewModeBtn enabled labelTxt =
        let active :: Bool
            active = ds.device.rememberDocViewMode == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.title_ (ms toolsUi.displayRememberViewModeHint)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetRememberDocViewMode enabled)
                ]
                [ text (ms labelTxt) ]

    gfmBreaksBtn :: Bool -> Text -> View () () ClientState ClientAction
    gfmBreaksBtn enabled labelTxt =
        let active :: Bool
            active = ds.device.markdownGfmBreaks == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.title_ (ms toolsUi.displayMarkdownGfmBreaksHint)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetMarkdownGfmBreaks enabled)
                ]
                [ text (ms labelTxt) ]

    verticalIndentBtn :: Bool -> Text -> View () () ClientState ClientAction
    verticalIndentBtn enabled labelTxt =
        let active :: Bool
            active = ds.device.verticalParagraphIndent == enabled
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.title_ (ms toolsUi.displayVerticalIndentHint)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetVerticalParagraphIndent enabled)
                ]
                [ text (ms labelTxt) ]

    idleAutoSaveBtn :: IdleAutoSaveInterval -> Text -> View () () ClientState ClientAction
    idleAutoSaveBtn interval labelTxt =
        let active :: Bool
            active = ds.device.idleAutoSaveInterval == interval
            cls :: Text
            cls = if active then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"
        in  H.button_
                [ HP.type_ "button"
                , HP.class_ (ms cls)
                , HP.title_ (ms msgs.diffUi.displayIdleAutoSaveHint)
                , HP.aria_ "pressed" (if active then "true" else "false")
                , HE.onClick (SetIdleAutoSaveInterval interval)
                ]
                [ text (ms labelTxt) ]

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
                                    (viewHeaderMenuItems msgs state)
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

    headerPrimaryActions :: [View () () ClientState ClientAction]
    headerPrimaryActions = case state.authState of
        AuthAuthenticated{} -> [ sidebarToggleButton, createDocButton ]
        AuthOfflineCached{} -> [ sidebarToggleButton, createDocButton ]
        _                   -> []

    sidebarToggleButton :: View () () ClientState ClientAction
    sidebarToggleButton =
        let isExpanded :: Bool
            isExpanded = not state.displaySettings.device.sidebarCollapsed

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

    isCreatingOrImporting :: Bool
    isCreatingOrImporting = state.isCreatingDocument || state.isImportingDocument || isJust state.duplicatingDocId || state.isLoggingOut || isSwrPending state

-- | ヘッダおよび狭幅モバイル文書一覧下部メニューで共有するオーバーフロー項目一覧を描画する (M70 Phase 1)。
viewHeaderMenuItems :: UiMessages -> ClientState -> [View () () ClientState ClientAction]
viewHeaderMenuItems msgs state =
    displaySettingsToggleBtn : headerSecondaryActions
  where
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

    templateModalButton :: View () () ClientState ClientAction
    templateModalButton =
        let btnClass :: Text
            btnClass =
                if state.templateModal.tplModalOpen
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-header-template-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-header-template-btn"
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.aria_ "label" (ms msgs.templateUi.actionOpenTemplateModalAria)
                  , HP.title_ (ms msgs.templateUi.actionOpenTemplateModalAria)
                  , HP.aria_ "expanded" (if state.templateModal.tplModalOpen then "true" else "false")
                  , HE.onClick (TemplateAct TplActOpenModal)
                  ] <> disabledAttr (state.isLoggingOut || isSwrPending state)
                )
                [ text (ms msgs.templateUi.actionOpenTemplateModal) ]

    draftCenterButton :: View () () ClientState ClientAction
    draftCenterButton =
        let itemCount :: Int
            itemCount = countDraftCenterItems state

            btnClass :: Text
            btnClass =
                "tt-btn tt-btn-secondary tt-btn-compact tt-header-draft-center-btn"
                    <> (if state.draftCenter.draftCenterOpen then " tt-btn-active" else "")
                    <> (if itemCount > 0 then " tt-draft-center-has-items" else "")
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnClass)
                  , HP.aria_ "label" (ms msgs.diffUi.actionOpenDraftCenterAria)
                  , HP.title_ (ms msgs.diffUi.actionOpenDraftCenterAria)
                  , HP.aria_ "expanded" (if state.draftCenter.draftCenterOpen then "true" else "false")
                  , HE.onClick (DraftCenterMergeAct OpenDraftCenter)
                  ] <> disabledAttr (state.isLoggingOut || isSwrPending state)
                )
                [ H.span_ [] [ text (ms msgs.diffUi.actionOpenDraftCenter) ]
                , if itemCount > 0
                    then H.span_ [ HP.class_ "tt-draft-center-count-badge" ] [ text (ms (Txt.pack (show itemCount))) ]
                    else H.span_ [ HP.class_ "tt-slot-empty" ] []
                ]

    workspaceHeaderSecondaryButtons :: UserProfile -> Bool -> [View () () ClientState ClientAction]
    workspaceHeaderSecondaryButtons userProf isOfflineAuth =
        [ H.button_
            ( [ HP.type_ "button"
              , HP.class_ "tt-user-pill tt-user-pill-btn"
              , HP.title_ (ms (toText userProf <> " - " <> msgs.accountSettingsTitle))
              , HP.aria_ "expanded" (if state.accountSettings.accountModalOpen then "true" else "false")
              , HE.onClick (AccountSettingsAct ToggleAccountSettings)
              ] <> disabledAttr (state.isLoggingOut || state.versionInfo.isRebuildingCache || isSwrPending state)
            )
            [ text (ms (displayUserLabel userProf)) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if state.quickPalette.commandPaletteOpen && state.quickPalette.paletteMode == PaletteModeQuickSwitcher
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-quick-switcher-trigger-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-quick-switcher-trigger-btn"
                )
            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenQuickSwitcherAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.paletteUi.actionOpenQuickSwitcher ScQuickSwitcher))
            , HP.aria_ "expanded" (if state.quickPalette.commandPaletteOpen && state.quickPalette.paletteMode == PaletteModeQuickSwitcher then "true" else "false")
            , HE.onClick OpenQuickSwitcher
            ]
            [ text (ms msgs.paletteUi.actionOpenQuickSwitcher) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_
                ( if state.quickPalette.commandPaletteOpen && state.quickPalette.paletteMode == PaletteModeCommands
                    then "tt-btn tt-btn-secondary tt-btn-compact tt-header-palette-btn tt-btn-active"
                    else "tt-btn tt-btn-secondary tt-btn-compact tt-header-palette-btn"
                )
            , HP.aria_ "label" (ms msgs.paletteUi.actionOpenCommandPaletteAria)
            , HP.title_ (ms (formatTitleWithCustomShortcut state.shortcutPlatform state.customShortcuts msgs.actionCommandPalette ScCommandPalette))
            , HP.aria_ "expanded" (if state.quickPalette.commandPaletteOpen && state.quickPalette.paletteMode == PaletteModeCommands then "true" else "false")
            , HE.onClick ToggleCommandPalette
            ]
            [ text (ms msgs.actionCommandPalette) ]
        , templateModalButton
        , draftCenterButton
        , H.button_
            [ HP.type_ "button"
            , HP.class_ (if state.extRuntime.extensionsPanelOpen then "tt-btn tt-btn-secondary tt-btn-compact tt-btn-active" else "tt-btn tt-btn-secondary tt-btn-compact")
            , HP.aria_ "expanded" (if state.extRuntime.extensionsPanelOpen then "true" else "false")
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
                <> disabledAttr (state.isLoggingOut || isSwrAuthUnconfirmed state)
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
    isCreatingOrImporting = state.isCreatingDocument || state.isImportingDocument || isJust state.duplicatingDocId || state.isLoggingOut || isSwrPending state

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
                  ] <> disabledAttr (isJust state.savingDocument || isJust state.syncingDocId || isSwrPending state)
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
                              ] <> disabledAttr (isJust state.savingDocument || isJust state.syncingDocId || isSwrPending state)
                            )
                            [ text (ms msgs.actionSyncNow) ]
                        ]

-- | オフラインキャッシュ・競合・孤立ドラフト・エラー等の通知バナー領域を描画する。
viewNotifications :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewNotifications msgs state =
    H.div_ [ HP.class_ "tt-notifications" ]
        ( [ if isJust state.conflictMerge
                then H.div_ [ HP.class_ "tt-slot-empty" ] []
                else viewErrorBanner msgs state.lastError
          , viewMultiImportProgressBanner msgs state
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

viewMultiImportProgressBanner :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewMultiImportProgressBanner msgs state =
    case (state.isImportingDocument, state.multiImport.multiImportProgress) of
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
                            , HE.onClick CancelMultiImport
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
                    , HE.onClick (DraftCenterMergeAct (OpenConflictMerge conflict.docId))
                    ] <> disabledAttr (state.networkStatus == NetworkOffline || isNothing (currentAuthSession state) || isSwrPending state || isJust state.conflictMerge)
                  )
                  [ text (ms msgs.actionOpenConflictMerge) ]
              | isMergeableConflict conflict
              ]
                <> [ H.button_
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-secondary tt-btn-xs"
                          , HE.onClick (RecoverConflictAsNewDocument conflict.docId)
                          ] <> disabledAttr (state.networkStatus == NetworkOffline || isNothing (currentAuthSession state) || isSwrPending state || state.isCreatingDocument || state.isImportingDocument)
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
                        ( [ HP.type_ "button"
                          , HP.class_ "tt-btn tt-btn-ghost tt-btn-xs"
                          , HE.onClick (DismissSyncConflict conflict.docId)
                          ] <> disabledAttr (isSwrPending state)
                        )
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
