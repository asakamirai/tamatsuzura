{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , viewPasswordField
    , viewAdaptiveLabel
    , viewErrorBanner
    , isPrefsSyncBusy
    , canSyncPrefsNow
    , viewPrefsSyncBadge
    , viewSyncDisplaySegmented
    , disabledAttr
    , toTextFromMiso
    , displayTitle
    , displayUserLabel
    , formatUtcTimestamp
    , formatLocalTimestamp
    , formatIsoTimestampLocal
    , formatSearchMatchCounter
    ) where

import           Data.Maybe                     (isJust, isNothing)
import           Data.Text                      (Text)
import qualified Data.Text                      as Txt
import           Data.Time.Clock                (UTCTime)
import           Data.Time.Format               (defaultTimeLocale, formatTime)
import           Data.Time.Format.ISO8601       (iso8601ParseM)
import           Data.Time.LocalTime
    ( ZonedTime
    , minutesToTimeZone
    , utcToZonedTime
    , zonedTimeToUTC
    )
import           Miso
    ( Attribute
    , View
    , boolProp
    , text
    , textProp
    )
import qualified Miso.Html.Element              as H
import qualified Miso.Html.Event                as HE
import qualified Miso.Html.Property             as HP
import           Miso.String
    ( MisoString
    , fromMisoString
    , ms
    )
import           TamaTsuzura.Client.App
    ( ClientAction(..)
    , ClientState(..)
    , PrefsSyncStatus(..)
    , SearchPanelState(..)
    , currentAuthSession
    )
import           TamaTsuzura.Client.I18n
    ( PrefsSyncUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync (NetworkStatus(..))
import           TamaTsuzura.Common.Auth        (UserProfile(..))
import           TamaTsuzura.Common.Document    (DocumentTitle)
import           TamaTsuzura.Common.Text        (ToText(..))

-- | ユーザー設定マルチ端末同期が現在実行中かを判定する。
isPrefsSyncBusy :: ClientState -> Bool
isPrefsSyncBusy state =
    state.prefsSyncStatus == PrefsSyncSyncing || state.prefsPushInFlight

-- | 認証済みかつオンライン状態で手動設定同期を実行可能か判定する。
canSyncPrefsNow :: ClientState -> Bool
canSyncPrefsNow state =
    isJust (currentAuthSession state)
        && state.networkStatus == NetworkOnline
        && not state.isLoggingOut
        && not (isPrefsSyncBusy state)

-- | 設定マルチ端末同期の現在状態バッジおよび手動同期ボタンを描画する。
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

-- | 共通表示設定の「全端末で同期 / この端末のみ」切替セグメントボタンを描画する。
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

-- | エラーメッセージバナー（閉じるボタン付き）を描画する。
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

-- | パスワード表示/非表示トグル付き入力欄の描画設定。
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

-- | 条件が真の場合に @disabled@ 属性リストを返す。
disabledAttr :: Bool -> [Attribute ClientState ClientAction]
disabledAttr True  = [ HP.disabled_ ]
disabledAttr False = []

-- | Miso の 'MisoString' を 'Text' へ変換する。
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
