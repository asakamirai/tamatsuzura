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
    , formatStaticAssetPath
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
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DisplayAction(..)
    )
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , MobilePane(..)
    , RoutingState(..)
    , SessionState(..)
    , WsEditorState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    )
import           TamaTsuzura.Client.State.Helpers
    ( shouldRenderListPane
    )
import           TamaTsuzura.Client.I18n
    ( BackupZipUiMessages(..)
    , EditorToolsUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.View.Chrome
    ( viewAuthScreen
    , viewHeader
    , viewNoticeToast
    , viewNotifications
    )
import           TamaTsuzura.Client.View.Common
    ( displayTitle
    , displayUserLabel
    , emptySlot
    , formatIsoTimestampLocal
    , formatLocalTimestamp
    , formatSearchMatchCounter
    , formatStaticAssetPath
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
viewClient msgs state = case state.session of
    SessionPublicShare pv _ _ -> viewPublicSharePage msgs state pv
    _ ->
        H.div_ [ HP.class_ (ms appClass) ]
            [ H.a_
                [ HP.href_ "#tt-main-content"
                , HP.class_ "tt-skip-link"
                ]
                [ text (ms msgs.editorToolsUi.skipToMainContent) ]
            , viewHeader msgs state
            , viewNotifications msgs state
            , viewMainBody msgs state
            , viewModals msgs state
            , viewNoticeToast msgs state.device.statusNotice
            , if isZenMode
                then H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary tt-btn-compact tt-zen-exit-btn"
                    , HP.aria_ "label" (ms msgs.editorToolsUi.actionExitZenModeAria)
                    , HP.title_ (ms msgs.editorToolsUi.actionExitZenModeAria)
                    , textProp "data-zen-exit" "true"
                    , textProp "data-keep-editor-focus" "true"
                    , HE.onClick (DisplayAct ExitZenMode)
                    ]
                    (viewAdaptiveLabel msgs.editorToolsUi.actionExitZenMode msgs.editorToolsUi.actionExitZenModeCompact)
                else emptySlot
            ]
  where
    isZenMode :: Bool
    isZenMode = case state.session of
        SessionWorkspace _ ws -> ws.ui.zenModeActive
        _                     -> False

    appClass :: Text
    appClass =
        let baseClass :: Text
            baseClass = case state.session of
                SessionWorkspace _ ws -> case ws.editor.mobilePane of
                    PaneList   -> "tt-app tt-pane-list"
                    PaneEditor -> "tt-app tt-pane-editor"
                SessionBooting        -> "tt-app tt-app-auth tt-app-booting"
                _                     -> "tt-app tt-app-auth"
        in  if isZenMode
                then baseClass <> " tt-app-zen"
                else baseClass

viewMainBody :: UiMessages -> ClientState -> View () () ClientState ClientAction
viewMainBody msgs state = case state.session of
    SessionBooting ->
        H.main_ [ HP.id_ "tt-main-content", textProp "tabindex" "-1", HP.class_ "tt-auth-shell" ]
            [ H.div_ [ HP.class_ "tt-auth-card tt-auth-checking", HP.role_ "status" ]
                [ H.p_ [] [ text (ms msgs.authCheckingMessage) ] ]
            ]
    SessionUnauthenticated form _ _ ->
        viewAuthScreen msgs state.device.routing.appBasePath state.device.registrationEnabled form
    SessionPublicShare{} ->
        emptySlot
    SessionWorkspace{} ->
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
