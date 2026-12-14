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

import           Data.Text                      (Text)
import           Miso
    ( View
    , text
    , textProp
    )
import qualified Miso.Html.Element              as H
import qualified Miso.Html.Event                as HE
import qualified Miso.Html.Property             as HP
import           Miso.String                    (ms)
import           TamaTsuzura.Client.App
    ( AuthState(..)
    , ClientAction(..)
    , ClientState(..)
    , MobilePane(..)
    , shouldRenderListPane
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , EditorToolsMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.View.Chrome
    ( viewAuthScreen
    , viewDisplaySettingsBar
    , viewHeader
    , viewNoticeToast
    , viewNotifications
    )
import           TamaTsuzura.Client.View.Common
    ( displayTitle
    , displayUserLabel
    , formatIsoTimestampLocal
    , formatLocalTimestamp
    , formatSearchMatchCounter
    , formatUtcTimestamp
    , viewAdaptiveLabel
    )
import           TamaTsuzura.Client.View.Editor      (viewEditorPane)
import           TamaTsuzura.Client.View.List        (viewListPane)
import           TamaTsuzura.Client.View.Modals      (viewModals)
import           TamaTsuzura.Client.View.PublicShare (viewPublicSharePage)

-- | モバイルファースト日本語 UI をレンダリングする純粋ビュー関数。
-- 未認証時は中央配置のログイン・新規登録画面を表示し、認証済み時は
-- スマートフォン幅で一覧/エディタ切替、PC 広幅で 2 ペインワークスペースを表示する。
viewClient :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewClient msgs state = case state.publicShareView of
    Just pv -> viewPublicSharePage msgs state pv
    Nothing ->
        H.div_ [ HP.class_ (ms appClass) ]
            [ H.a_
                [ HP.href_ "#tt-main-content"
                , HP.class_ "tt-skip-link"
                ]
                [ text (ms msgs.editorToolsUi.skipToMainContent) ]
            , viewHeader msgs state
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
        H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-auth-shell" ]
            [ H.div_ [ HP.class_ "tt-auth-card tt-auth-checking", HP.role_ "status" ]
                [ H.p_ [] [ text (ms msgs.authCheckingMessage) ] ]
            ]
    AuthUnauthenticated form ->
        viewAuthScreen msgs state.registrationEnabled form
    AuthAuthenticated{} ->
        H.div_ [ HP.class_ "tt-shell" ]
            [ if shouldRenderListPane state
                then viewListPane msgs state
                else H.div_ [ HP.id_ "tt-doc-sidebar", HP.class_ "tt-slot-empty", HP.aria_ "hidden" "true" ] []
            , viewEditorPane msgs state
            , viewFileDropOverlay msgs
            ]
    AuthOfflineCached{} ->
        H.div_ [ HP.class_ "tt-shell" ]
            [ if shouldRenderListPane state
                then viewListPane msgs state
                else H.div_ [ HP.id_ "tt-doc-sidebar", HP.class_ "tt-slot-empty", HP.aria_ "hidden" "true" ] []
            , viewEditorPane msgs state
            , viewFileDropOverlay msgs
            ]
  where
    viewFileDropOverlay :: UiMessages -> View () () ClientState ClientAction
    viewFileDropOverlay m =
        H.div_
            [ HP.class_ "tt-file-drop-overlay"
            , HP.aria_ "hidden" "true"
            ]
            [ H.div_ [ HP.class_ "tt-file-drop-overlay-card" ]
                [ H.strong_ [ HP.class_ "tt-file-drop-overlay-title" ] [ text (ms m.backupZipUi.dropOverlayTitle) ]
                , H.p_ [ HP.class_ "tt-file-drop-overlay-desc" ] [ text (ms m.backupZipUi.dropOverlayDesc) ]
                ]
            ]
