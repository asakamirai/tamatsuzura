{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Common
    ( PasswordFieldConfig(..)
    , SegmentedOption(..)
    , emptySlot
    , modalShell
    , modalShellWithAttrs
    , segmentedOption
    , segmentedControl
    , segmentedControlWithAttrs
    , viewPasswordField
    , viewAdaptiveLabel
    , viewStaticAdaptiveLabel
    , viewPinIcon
    , viewMoreIcon
    , viewDuplicateIcon
    , viewThemeIcon
    , viewSettingsIcon
    , formatStaticAssetPath
    , viewBrandIcon
    , viewErrorBanner
    , viewFolderSuggestionChips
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
import qualified Miso.Svg.Element               as S
import qualified Miso.Svg.Property              as SP
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DisplayAction(..)
    )
import           TamaTsuzura.Client.Api         (AppBasePath)
import           TamaTsuzura.Client.State
    ( ClientState(..)
    , DeviceState(..)
    , FolderSuggestionItem(..)
    , PrefsSyncState(..)
    , PrefsSyncStatus(..)
    , SearchPanelState(..)
    , SecretText(..)
    , WsAccountState(..)
    , WsUiState(..)
    , WorkspaceState(..)
    , currentAuthSession
    , formatLocalTimestamp
    , mkSecretText
    , withWorkspaceOr
    )
import           TamaTsuzura.Client.I18n
    ( PrefsSyncUiMessages(..)
    , UiMessages(..)
    )
import           TamaTsuzura.Client.OfflineSync (NetworkStatus(..))
import           TamaTsuzura.Common.Auth        (UserProfile(..))
import           TamaTsuzura.Common.Document    (DocumentTitle, FolderPath)
import           TamaTsuzura.Common.Text        (ToText(..))

-- | Miso の VDOM 子要素インデックスを安定維持するための空ブロックプレースホルダを描画する。
-- @id@ や @aria-hidden@ を伴う固定ランドマークスロットには使用しない。
emptySlot :: View () () ClientState ClientAction
emptySlot = H.div_ [ HP.class_ "tt-slot-empty" ] []

-- | モーダルダイアログ共通シェル（@.tt-modal-backdrop@ / @.tt-modal-scrim@ / @.tt-modal-card@）を描画する。
-- @extraBackdropCls@ / @extraCardCls@ は空文字なら基本クラスのみ、非空なら空白区切りで付与する。
-- @mScrimCloseAction@ が @Just act@ の場合は背景スクリム押下で @act@ を発火し、@Nothing@ 時はクリックを無効化する。
modalShell ::
       Text
    -> Text
    -> Maybe ClientAction
    -> Text
    -> [View () () ClientState ClientAction]
    -> View () () ClientState ClientAction
modalShell extraBackdropCls ariaLabel mScrimCloseAction extraCardCls =
    modalShellWithAttrs
        extraBackdropCls
        [ HP.role_ "dialog"
        , HP.aria_ "modal" "true"
        , HP.aria_ "label" (ms ariaLabel)
        ]
        mScrimCloseAction
        extraCardCls
        []

-- | バックドロップまたはカードへ追加属性（@aria-labelledby@ / @id@ / @aria-describedby@ 等）を付与できるモーダル共通シェル。
modalShellWithAttrs ::
       Text
    -> [Attribute ClientState ClientAction]
    -> Maybe ClientAction
    -> Text
    -> [Attribute ClientState ClientAction]
    -> [View () () ClientState ClientAction]
    -> View () () ClientState ClientAction
modalShellWithAttrs extraBackdropCls extraBackdropAttrs mScrimCloseAction extraCardCls extraCardAttrs cardChildren =
    H.div_
        (HP.class_ (ms backdropCls) : extraBackdropAttrs)
        [ H.div_ scrimAttrs []
        , H.div_ (HP.class_ (ms cardCls) : extraCardAttrs) cardChildren
        ]
  where
    backdropCls :: Text
    backdropCls = joinClasses "tt-modal-backdrop" extraBackdropCls

    cardCls :: Text
    cardCls = joinClasses "tt-modal-card" extraCardCls

    scrimAttrs :: [Attribute ClientState ClientAction]
    scrimAttrs =
        HP.class_ "tt-modal-scrim"
            : maybe [] (\ act -> [HE.onClick act]) mScrimCloseAction

-- | セグメント切替コントロール ('segmentedControl') の各選択肢設定。
data SegmentedOption = SegmentedOption
    { segLabel      :: !Text
      -- ^ ボタン内に表示するラベル文字列
    , segIsActive   :: !Bool
      -- ^ 現在選択中の状態（@tt-seg-btn-active@ と @aria-pressed="true"@ を付与）
    , segAction     :: !ClientAction
      -- ^ クリック時に発火するアクション
    , segExtraClass :: !Text
      -- ^ @tt-seg-btn@ へ追加するクラス名（空文字なら付与しない）
    , segDisabled   :: !Bool
      -- ^ @disabled@ 属性を付与するか
    , segExtraAttrs :: ![Attribute ClientState ClientAction]
      -- ^ @aria-label@ / @title@ / @data-*@ 等の追加属性（@aria-pressed@ の直前に配置）
    }

-- | 標準的なセグメント選択肢（追加クラスなし・有効・追加属性なし）を構築する。
segmentedOption :: Text -> Bool -> ClientAction -> SegmentedOption
segmentedOption lbl active act = SegmentedOption
    { segLabel      = lbl
    , segIsActive   = active
    , segAction     = act
    , segExtraClass = ""
    , segDisabled   = False
    , segExtraAttrs = []
    }

-- | セグメント切替ボタングループ (@\<div class=\"...\"\>@ + @tt-seg-btn@ 群) を描画する。
segmentedControl ::
       Text
    -> [SegmentedOption]
    -> View () () ClientState ClientAction
segmentedControl containerCls = segmentedControlWithAttrs containerCls []

-- | 追加コンテナ属性（@role=\"group\"@, @aria-label@ 等）付きのセグメント切替ボタングループを描画する。
segmentedControlWithAttrs ::
       Text
    -> [Attribute ClientState ClientAction]
    -> [SegmentedOption]
    -> View () () ClientState ClientAction
segmentedControlWithAttrs containerCls containerAttrs opts =
    H.div_ (HP.class_ (ms containerCls) : containerAttrs) (map renderOption opts)
  where
    renderOption :: SegmentedOption -> View () () ClientState ClientAction
    renderOption opt =
        let baseCls :: Text
            baseCls = if opt.segIsActive then "tt-seg-btn tt-seg-btn-active" else "tt-seg-btn"

            btnCls :: Text
            btnCls = joinClasses baseCls opt.segExtraClass
        in  H.button_
                ( [ HP.type_ "button"
                  , HP.class_ (ms btnCls)
                  ]
                    <> opt.segExtraAttrs
                    <> [ HP.aria_ "pressed" (if opt.segIsActive then "true" else "false")
                       , HE.onClick opt.segAction
                       ]
                    <> disabledAttr opt.segDisabled
                )
                [ text (ms opt.segLabel) ]

joinClasses :: Text -> Text -> Text
joinClasses base extra
    | Txt.null extra = base
    | otherwise      = base <> " " <> extra

-- | ユーザー設定マルチ端末同期が現在実行中かを判定する。
isPrefsSyncBusy :: ClientState -> Bool
isPrefsSyncBusy = withWorkspaceOr False $ \ ws ->
    ws.account.prefsSync.prefsSyncStatus == PrefsSyncSyncing || ws.account.prefsSync.prefsPushInFlight

-- | 認証済みかつオンライン状態で手動設定同期を実行可能か判定する。
canSyncPrefsNow :: ClientState -> Bool
canSyncPrefsNow state =
    isJust (currentAuthSession state)
        && state.device.networkStatus == NetworkOnline
        && withWorkspaceOr False (\ ws -> not ws.ui.isLoggingOut) state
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

        syncStatus :: PrefsSyncStatus
        syncStatus = withWorkspaceOr PrefsSyncIdle (\ ws -> ws.account.prefsSync.prefsSyncStatus) state

        stateCls :: Text
        labelTxt :: Text
        mTitle :: Maybe Text
        (stateCls, labelTxt, mTitle) = case syncStatus of
            PrefsSyncIdle ->
                ("is-idle", pUi.syncStatusIdle, Nothing)
            PrefsSyncSyncing ->
                ("is-syncing", pUi.syncStatusSyncing, Nothing)
            PrefsSyncSynced ver mTime ->
                let verPart :: Text
                    verPart = pUi.syncVersionPrefix <> Txt.pack (show ver)

                    detailPart :: Text
                    detailPart = case (showTimestamp, mTime) of
                        (True, Just utc) -> verPart <> " · " <> formatLocalTimestamp state.device.tzOffsetMinutes utc
                        _                -> verPart
                in  ("is-synced", pUi.syncStatusSynced <> " (" <> detailPart <> ")", Nothing)
            PrefsSyncPending ->
                let txt :: Text
                    txt
                        | state.device.networkStatus == NetworkOffline || isNothing (currentAuthSession state) =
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
    segmentedControl
        "tt-segmented tt-display-segmented tt-sync-display-segmented"
        [ (segmentedOption pUi.syncDisplayOn syncEnabled (DisplayAct (SetSyncDisplaySettings True)))
            { segExtraClass = "tt-sync-display-on"
            , segDisabled   = isDisabled
            }
        , (segmentedOption pUi.syncDisplayOff (not syncEnabled) (DisplayAct (SetSyncDisplaySettings False)))
            { segExtraClass = "tt-sync-display-off"
            , segDisabled   = isDisabled
            }
        ]

-- | 標準表示用の通常ラベルとコンパクト表示用の短縮／記号ラベルを併置する。
-- CSS メディアクエリおよび @data-layout-density@ だけで即座に切り替えるため両方を描画し、
-- コンパクト記号側へ @aria-hidden=\"true\"@ を付与してボタン本体の @aria-label@ と整合させる。
viewAdaptiveLabel :: Text -> Text -> [View () () ClientState ClientAction]
viewAdaptiveLabel fullTxt compactTxt =
    [ H.span_ [ HP.class_ "tt-label-full" ] [ text (ms fullTxt) ]
    , H.span_ [ HP.class_ "tt-label-compact", HP.aria_ "hidden" "true" ] [ text (ms compactTxt) ]
    ]

-- | 事前エンコード済み 'MisoString' を使って通常／コンパクト併置ラベルを描画する。
viewStaticAdaptiveLabel :: MisoString -> MisoString -> [View () () ClientState ClientAction]
viewStaticAdaptiveLabel fullLbl compactLbl =
    [ H.span_ [ HP.class_ "tt-label-full" ] [ text fullLbl ]
    , H.span_ [ HP.class_ "tt-label-compact", HP.aria_ "hidden" "true" ] [ text compactLbl ]
    ]

-- | インライン SVG のピン留め（画鋲）アイコンを描画する。
-- @True@ でピン留め済み（塗りつぶし）、@False@ で未ピン留め（枠線）を表示し、
-- @data:@ URI や絵文字を使わず厳格 CSP およびライト／ダーク／ハイコントラストに準拠させる。
viewPinIcon :: Bool -> View () () ClientState ClientAction
viewPinIcon isFilled =
    H.span_
        [ HP.class_ (if isFilled then "tt-icon tt-icon-pin tt-icon-pin-filled" else "tt-icon tt-icon-pin")
        , HP.aria_ "hidden" "true"
        ]
        [ S.svg_
            [ SP.viewBox_ "0 0 16 16"
            , SP.fill_ "none"
            , textProp "focusable" "false"
            ]
            [ S.path_
                [ SP.d_ "M9.8 2.2L13.8 6.2L12.6 7.4L11.9 6.7L9.5 9.1L10.6 11.4L9.6 12.4L3.6 6.4L4.6 5.4L6.9 6.5L9.3 4.1L8.6 3.4Z"
                , SP.fill_ (if isFilled then "currentColor" else "none")
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ (if isFilled then "1.1" else "1.35")
                , SP.strokeLinejoin_ "round"
                ]
            , S.path_
                [ SP.d_ "M6.6 9.4L2.2 13.8"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.5"
                , SP.strokeLinecap_ "round"
                ]
            ]
        ]

-- | インライン SVG の横 3 点リーダー（…）メニューアイコンを描画する。
viewMoreIcon :: View () () ClientState ClientAction
viewMoreIcon =
    H.span_
        [ HP.class_ "tt-icon tt-icon-more"
        , HP.aria_ "hidden" "true"
        ]
        [ S.svg_
            [ SP.viewBox_ "0 0 16 16"
            , SP.fill_ "currentColor"
            , textProp "focusable" "false"
            ]
            [ S.circle_ [ SP.cx_ "3.2",  SP.cy_ "8", SP.r_ "1.35" ]
            , S.circle_ [ SP.cx_ "8",    SP.cy_ "8", SP.r_ "1.35" ]
            , S.circle_ [ SP.cx_ "12.8", SP.cy_ "8", SP.r_ "1.35" ]
            ]
        ]

-- | インライン SVG の文書複製アイコンを描画する。
viewDuplicateIcon :: View () () ClientState ClientAction
viewDuplicateIcon =
    H.span_
        [ HP.class_ "tt-icon tt-icon-duplicate"
        , HP.aria_ "hidden" "true"
        ]
        [ S.svg_
            [ SP.viewBox_ "0 0 16 16"
            , SP.fill_ "none"
            , textProp "focusable" "false"
            ]
            [ S.path_
                [ SP.d_ "M3.2 10.6V3.6C3.2 2.94 3.74 2.4 4.4 2.4H10.4"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.35"
                , SP.strokeLinecap_ "round"
                , SP.strokeLinejoin_ "round"
                ]
            , S.rect_
                [ SP.x_ "5.4"
                , SP.y_ "4.8"
                , textProp "width" "7.8"
                , textProp "height" "8.8"
                , SP.rx_ "1.2"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.35"
                ]
            ]
        ]

-- | インライン SVG の配色テーマ切替アイコン（太陽／半月コントラスト）を描画する。
viewThemeIcon :: View () () ClientState ClientAction
viewThemeIcon =
    H.span_
        [ HP.class_ "tt-icon tt-icon-theme"
        , HP.aria_ "hidden" "true"
        ]
        [ S.svg_
            [ SP.viewBox_ "0 0 16 16"
            , SP.fill_ "none"
            , textProp "focusable" "false"
            ]
            [ S.circle_
                [ SP.cx_ "8"
                , SP.cy_ "8"
                , SP.r_ "5.75"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.4"
                ]
            , S.path_
                [ SP.d_ "M8 2.25A5.75 5.75 0 0 1 8 13.75Z"
                , SP.fill_ "currentColor"
                ]
            ]
        ]

-- | インライン SVG の設定（歯車）アイコンを描画する。
viewSettingsIcon :: View () () ClientState ClientAction
viewSettingsIcon =
    H.span_
        [ HP.class_ "tt-icon tt-icon-settings"
        , HP.aria_ "hidden" "true"
        ]
        [ S.svg_
            [ SP.viewBox_ "0 0 16 16"
            , SP.fill_ "none"
            , textProp "focusable" "false"
            ]
            [ S.circle_
                [ SP.cx_ "8"
                , SP.cy_ "8"
                , SP.r_ "2.3"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.4"
                ]
            , S.path_
                [ SP.d_ "M8 1.8V3.2M8 12.8V14.2M1.8 8H3.2M12.8 8H14.2M3.6 3.6L4.6 4.6M11.4 11.4L12.4 12.4M12.4 3.6L11.4 4.6M4.6 11.4L3.6 12.4"
                , SP.stroke_ "currentColor"
                , SP.strokeWidth_ "1.4"
                , SP.strokeLinecap_ "round"
                ]
            ]
        ]

-- | 'AppBasePath' を基準とした同一オリジン静的アセットパスを組み立てる。
-- ルート配置 (@""@) では @"/icons/..."@、サブディレクトリ配置 (@"/editor"@) では @"/editor/icons/..."@ を返す。
-- 先頭の連続スラッシュ（@"//..."@）はプロトコル相対のクロスオリジン参照や二重スラッシュを防ぐため単一の @"/"@ に正規化する。
formatStaticAssetPath :: AppBasePath -> Text -> Text
formatStaticAssetPath appBase relPath =
    let normalizedRel :: Text
        normalizedRel = "/" <> Txt.dropWhile (== '/') relPath
    in  toText appBase <> normalizedRel

-- | アプリケーションのブランドアイコン画像を描画する。
-- 直近にテキスト見出し（@TamaTsuzura@ 等）が並ぶ装飾アイコンとして @alt=""@・@aria-hidden="true"@ を付与し、
-- ルート・サブディレクトリ配備の双方で壊れないよう 'AppBasePath' 基準のパスを使用する。
viewBrandIcon :: AppBasePath -> Text -> Int -> Text -> View () () ClientState ClientAction
viewBrandIcon appBase assetRelPath sizePx extraClass =
    let cls :: Text
        cls = joinClasses "tt-brand-icon" extraClass
    in  H.img_
            [ HP.src_ (ms (formatStaticAssetPath appBase assetRelPath))
            , HP.alt_ ""
            , textProp "width" (ms (show sizePx))
            , textProp "height" (ms (show sizePx))
            , HP.class_ (ms cls)
            , HP.aria_ "hidden" "true"
            , textProp "decoding" "async"
            ]

-- | エラーメッセージバナー（閉じるボタン付き）を描画する。
viewErrorBanner :: UiMessages -> Maybe Text -> View () () ClientState ClientAction
viewErrorBanner _ Nothing = emptySlot
viewErrorBanner msgs (Just errText) =
    H.div_ [ HP.class_ "tt-banner tt-banner-error", HP.role_ "alert" ]
        [ H.span_ [ HP.class_ "tt-banner-text" ] [ text (ms errText) ]
        , H.button_
            [ HP.type_ "button"
            , HP.class_ "tt-btn tt-btn-ghost"
            , HE.onClick (DisplayAct DismissError)
            ]
            [ text (ms msgs.actionDismissError) ]
        ]

-- | フォルダ候補チップ一覧を描画する。
-- モバイル・デスクトップ全ブラウザで一貫した候補補完を提供するため、
-- Safari / iOS で挙動差の大きい @\<datalist\>@ ではなくインラインチップを採用している (M78 RF-UI-04)。
viewFolderSuggestionChips ::
       Text
    -> [FolderSuggestionItem]
    -> (FolderPath -> ClientAction)
    -> View () () ClientState ClientAction
viewFolderSuggestionChips ariaLabel items onSelect
    | null items = emptySlot
    | otherwise  =
        H.div_
            [ HP.class_ "tt-suggestion-list tt-folder-suggestions"
            , HP.role_ "group"
            , HP.aria_ "label" (ms ariaLabel)
            ]
            (map renderChip items)
  where
    renderChip :: FolderSuggestionItem -> View () () ClientState ClientAction
    renderChip item =
        H.button_
            [ HP.type_ "button"
            , HP.class_ (if item.isActive then "tt-suggestion-chip tt-suggestion-chip-active" else "tt-suggestion-chip")
            , HP.aria_ "pressed" (if item.isActive then "true" else "false")
            , HE.onClick (onSelect item.folder)
            ]
            [ text (ms (toText item.folder)) ]

-- | パスワード表示/非表示トグル付き入力欄の描画設定。
data PasswordFieldConfig = PasswordFieldConfig
    { fieldId      :: !MisoString
    , fieldName    :: !MisoString
    , labelText    :: !Text
    , fieldValue   :: !SecretText
    , placeholder  :: !(Maybe Text)
    , autoComplete :: !MisoString
    , isVisible    :: !Bool
    , isDisabled   :: !Bool
    , onInputAct   :: !(SecretText -> ClientAction)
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
                  , HP.value_ (ms cfg.fieldValue.unWrap)
                  , HP.autocomplete_ cfg.autoComplete
                  , textProp "autocapitalize" "none"
                  -- Miso の diffProps は "spellcheck" / "autocorrect" が DOM プロパティとして存在する場合
                  -- プロパティ代入を行うため、JS truthy 変換による意図しない有効化を防ぐべく boolProp False を渡す。
                  , boolProp "autocorrect" False
                  , boolProp "spellcheck" False
                  , HE.onInput (cfg.onInputAct . mkSecretText . toTextFromMiso)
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
