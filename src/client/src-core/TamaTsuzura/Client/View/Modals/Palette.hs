{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Client.View.Modals.Palette
    ( viewCommandPaletteModal
    ) where

import           Data.Maybe                      (isJust, isNothing)
import           Data.Text                       (Text)
import qualified Data.Text                       as Txt
import           Miso
    ( Attribute
    , View
    , text
    , textProp
    )
import qualified Miso.Html.Element               as H
import qualified Miso.Html.Event                 as HE
import qualified Miso.Html.Property              as HP
import           Miso.String                     (ms)
import           TamaTsuzura.Client.Action
    ( ClientAction(..)
    , DisplayAction(..)
    , PaletteAction(..)
    , resolvePaletteCommandCandidates
    , resolvePaletteDocCandidates
    , resolvePaletteHeadingCandidates
    )
import           TamaTsuzura.Client.EditorBridge (EditorStats(..))
import           TamaTsuzura.Client.I18n
    ( OrganizeUiMessages(..)
    , PaletteUiMessages(..)
    , UiMessages(..)
    , formatGoToLineConfirm
    , formatGoToLinePrompt
    , formatPaletteMatchesCount
    )
import           TamaTsuzura.Client.Markdown     (OutlineHeading(..))
import           TamaTsuzura.Client.QuickPalette
    ( EffectivePaletteInput(..)
    , PaletteCommandKey(..)
    , PaletteMode(..)
    , QuickCommandCandidate(..)
    , QuickDocCandidate(..)
    , QuickHeadingCandidate(..)
    , clampActiveIndex
    , highlightPaletteText
    , resolveEffectivePaletteInput
    , tokenizePaletteQuery
    )
import           TamaTsuzura.Client.Shortcuts
    ( ShortcutTarget(..)
    , effectiveKeyChords
    , formatKeyChordDisplay
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ClientState(..)
    , DeviceState(..)
    , EditorDraft(..)
    , QuickPaletteState(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WorkspaceState(..)
    , activeEditorStatsOrEmpty
    )
import           TamaTsuzura.Client.View.Common
    ( disabledAttr
    , displayTitle
    , emptySlot
    , formatLocalTimestamp
    , modalShell
    , toTextFromMiso
    , viewPinIcon
    )
import           TamaTsuzura.Common.Document
    ( DocumentFormat(..)
    , DocumentSummary(..)
    , tagSetToList
    )
import           TamaTsuzura.Common.Text         (ToText(..))

-- | クイックスイッチャー・コマンドパレット・見出しジャンプ・行番号ジャンプ統合モーダルを描画する。
viewCommandPaletteModal :: UiMessages -> ClientState -> WorkspaceState -> View () () ClientState ClientAction
viewCommandPaletteModal msgs state ws =
    let pUi :: PaletteUiMessages
        pUi = msgs.paletteUi

        effectiveInput :: EffectivePaletteInput
        effectiveInput = resolveEffectivePaletteInput ws.tools.quickPalette.paletteMode ws.tools.quickPalette.commandPaletteQuery

        isQuickTabActive :: Bool
        isQuickTabActive = case effectiveInput of
            PaletteInputCommands{} -> False
            _                      -> True

        dialogTitle :: Text
        dialogTitle = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherTitle
            PaletteInputCommands{} -> msgs.commandPaletteTitle
            PaletteInputHeadings{} -> pUi.headingModeTitle
            PaletteInputGoToLine{} -> pUi.goToLineModeTitle

        inputPlaceholder :: Text
        inputPlaceholder = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherPlaceholder
            PaletteInputCommands{} -> pUi.commandPaletteSearchPlaceholder
            PaletteInputHeadings{} -> pUi.headingModePlaceholder
            PaletteInputGoToLine{} -> pUi.goToLineModePlaceholder

        listboxAria :: Text
        listboxAria = case effectiveInput of
            PaletteInputDocs{}     -> pUi.listboxQuickSwitcherAria
            PaletteInputCommands{} -> pUi.listboxCommandPaletteAria
            PaletteInputHeadings{} -> pUi.listboxHeadingsAria
            PaletteInputGoToLine{} -> pUi.goToLineModeTitle

        totalDocLines :: Int
        totalDocLines = max 1 (activeEditorStatsOrEmpty state).lineCount

        currentCursorLine :: Int
        currentCursorLine = max 1 (activeEditorStatsOrEmpty state).cursorLine

        lineRangeGuideText :: Text
        lineRangeGuideText = formatGoToLinePrompt msgs totalDocLines currentCursorLine

        emptyMsg :: Text
        emptyMsg = case effectiveInput of
            PaletteInputDocs{}     -> pUi.quickSwitcherEmpty
            PaletteInputCommands{} -> msgs.commandPaletteEmpty
            PaletteInputHeadings{} ->
                if maybe True (\ ed -> ed.draft.format /= FormatMarkdown) ws.editor.activeEditor
                    then pUi.headingModeEmptyNoDoc
                    else pUi.headingModeEmptyNoMatch
            PaletteInputGoToLine{} ->
                if isNothing ws.editor.activeEditor
                    then pUi.goToLinePromptNoDoc
                    else lineRangeGuideText

        docCandidates :: [QuickDocCandidate]
        docCandidates = case effectiveInput of
            PaletteInputDocs{} -> resolvePaletteDocCandidates msgs state
            _                  -> []

        cmdCandidates :: [QuickCommandCandidate ClientAction]
        cmdCandidates = case effectiveInput of
            PaletteInputCommands{} -> resolvePaletteCommandCandidates msgs state
            _                      -> []

        headingCandidates :: [QuickHeadingCandidate]
        headingCandidates = case effectiveInput of
            PaletteInputHeadings hq -> resolvePaletteHeadingCandidates state hq
            _                       -> []

        mGoToLineTarget :: Maybe (Int, Int)
        mGoToLineTarget = case effectiveInput of
            PaletteInputGoToLine _ (Just rawLine)
                | isJust ws.editor.activeEditor ->
                    Just (rawLine, max 1 (min totalDocLines rawLine))
            _ -> Nothing

        highlightTokens :: [Text]
        highlightTokens = case effectiveInput of
            PaletteInputDocs dq     -> tokenizePaletteQuery dq
            PaletteInputCommands cq -> tokenizePaletteQuery cq
            PaletteInputHeadings hq -> tokenizePaletteQuery hq
            PaletteInputGoToLine{}  -> []

        renderHighlighted :: Text -> [View () () ClientState ClientAction]
        renderHighlighted rawTxt =
            map renderSeg (highlightPaletteText highlightTokens rawTxt)
          where
            renderSeg :: (Bool, Text) -> View () () ClientState ClientAction
            renderSeg (True, seg)  = H.mark_ [ HP.class_ "tt-palette-match-mark" ] [ text (ms seg) ]
            renderSeg (False, seg) = text (ms seg)

        totalCount :: Int
        totalCount = case effectiveInput of
            PaletteInputDocs{}     -> length docCandidates
            PaletteInputCommands{} -> length cmdCandidates
            PaletteInputHeadings{} -> length headingCandidates
            PaletteInputGoToLine{} -> maybe 0 (const 1) mGoToLineTarget

        activeIdx :: Int
        activeIdx = clampActiveIndex totalCount ws.tools.quickPalette.paletteActiveIndex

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

                searchableMeta :: Text
                searchableMeta = Txt.intercalate " · " (folderParts <> tagParts)

                timePart :: Text
                timePart = formatLocalTimestamp state.device.tzOffsetMinutes cand.summary.updatedAt

                metaNodes :: [View () () ClientState ClientAction]
                metaNodes
                    | Txt.null searchableMeta = [ text (ms timePart) ]
                    | otherwise               = renderHighlighted searchableMeta <> [ text (ms (" · " <> timePart)) ]

                badges :: [View () () ClientState ClientAction]
                badges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-pinned" ]
                        [ viewPinIcon True
                        , text (ms msgs.organizeUi.badgePinned)
                        ]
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
                        , HE.onClick (PaletteAct (SelectQuickSwitcherDocument cand.summary.id))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            ( H.strong_ [ HP.class_ "tt-palette-item-title" ]
                                (renderHighlighted (displayTitle msgs cand.summary.title))
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] badges
                                  | not (null badges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            metaNodes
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
                        map (formatKeyChordDisplay state.device.shortcutPlatform)
                            (effectiveKeyChords state.device.shortcutPlatform ws.tools.customShortcuts (TargetBuiltin scId))
                    Nothing -> case cand.key of
                        PalKeyExt extId cmdId ->
                            map (formatKeyChordDisplay state.device.shortcutPlatform)
                                (effectiveKeyChords state.device.shortcutPlatform ws.tools.customShortcuts (TargetExtension extId cmdId))
                        PalKeyMacroRunSlot slotId ->
                            map (formatKeyChordDisplay state.device.shortcutPlatform)
                                (effectiveKeyChords state.device.shortcutPlatform ws.tools.customShortcuts (TargetMacroSlot slotId))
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
                                , H.strong_ [ HP.class_ "tt-palette-item-title" ] (renderHighlighted cand.label)
                                ]
                                : [ H.span_ [ HP.class_ "tt-palette-badges" ] rightBadges
                                  | not (null rightBadges)
                                  ]
                            )
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            (renderHighlighted cand.description)
                        ]
                    ]

        renderHeadingOption :: Int -> QuickHeadingCandidate -> View () () ClientState ClientAction
        renderHeadingOption idx cand =
            let isActive :: Bool
                isActive = idx == activeIdx

                btnClass :: Text
                btnClass =
                    if isActive
                        then "tt-command-palette-item tt-command-palette-item-active"
                        else "tt-command-palette-item"

                h :: OutlineHeading
                h = cand.heading

                levelLabel :: Text
                levelLabel = "H" <> Txt.pack (show h.level)

                lineLabel :: Text
                lineLabel = "L" <> Txt.pack (show h.sourceLine)

                headingTitle :: Text
                headingTitle =
                    if Txt.null h.title
                        then lineLabel
                        else h.title

                rightBadges :: [View () () ClientState ClientAction]
                rightBadges =
                    [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-current" ] [ text (ms pUi.badgeCurrentDoc) ]
                    | cand.isActive
                    ]
                        <> [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ] [ text (ms lineLabel) ] ]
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
                        , HE.onClick (DisplayAct (JumpToOutlineHeading h.sourceLine h.anchorId))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            [ H.span_ [ HP.class_ "tt-palette-cmd-title-group" ]
                                [ H.span_ [ HP.class_ "tt-palette-cat-badge tt-palette-heading-level" ] [ text (ms levelLabel) ]
                                , H.strong_ [ HP.class_ "tt-palette-item-title" ] (renderHighlighted headingTitle)
                                ]
                            , H.span_ [ HP.class_ "tt-palette-badges" ] rightBadges
                            ]
                        ]
                    ]

        renderGoToLineOption :: Int -> Int -> View () () ClientState ClientAction
        renderGoToLineOption rawLine clampedLine =
            let mClamped :: Maybe Int
                mClamped = if rawLine > totalDocLines then Just totalDocLines else Nothing

                labelTxt :: Text
                labelTxt = formatGoToLineConfirm msgs clampedLine mClamped
            in  H.li_
                    [ HP.id_ (ms (optionIdFor 0))
                    , HP.class_ "tt-command-palette-option"
                    , HP.role_ "option"
                    , HP.aria_ "selected" "true"
                    ]
                    [ H.button_
                        [ HP.type_ "button"
                        , textProp "tabindex" "-1"
                        , HP.class_ "tt-command-palette-item tt-command-palette-item-active"
                        , HE.onClick (PaletteAct (JumpToLineNumber clampedLine))
                        ]
                        [ H.span_ [ HP.class_ "tt-command-palette-head" ]
                            [ H.strong_ [ HP.class_ "tt-palette-item-title" ] [ text (ms labelTxt) ]
                            , H.span_ [ HP.class_ "tt-palette-badges" ]
                                [ H.span_ [ HP.class_ "tt-palette-badge tt-palette-badge-recent" ]
                                    [ text (ms ("L" <> Txt.pack (show clampedLine))) ]
                                ]
                            ]
                        , H.span_ [ HP.class_ "tt-command-palette-meta" ]
                            [ text (ms lineRangeGuideText) ]
                        ]
                    ]

        allPaletteNodes :: [View () () ClientState ClientAction]
        allPaletteNodes = case effectiveInput of
            PaletteInputDocs{}     -> zipWith renderDocOption [0..] docCandidates
            PaletteInputCommands{} -> zipWith renderCmdOption [0..] cmdCandidates
            PaletteInputHeadings{} -> zipWith renderHeadingOption [0..] headingCandidates
            PaletteInputGoToLine{} -> maybe [] (\ (rawL, clampedL) -> [renderGoToLineOption rawL clampedL]) mGoToLineTarget

        isQuickDocsLoading :: Bool
        isQuickDocsLoading = case effectiveInput of
            PaletteInputDocs{} -> ws.tools.quickPalette.quickSwitcherLoading
            _                  -> False

        statusCountText :: Text
        statusCountText = formatPaletteMatchesCount msgs totalCount
    in  modalShell "" dialogTitle (Just (PaletteAct CloseCommandPalette)) "tt-command-palette"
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
                        , HP.aria_ "selected" (if isQuickTabActive then "true" else "false")
                        , textProp "tabindex" (if isQuickTabActive then "0" else "-1")
                        , HP.class_ (if isQuickTabActive then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                        , HE.onClick (PaletteAct (SetPaletteMode PaletteModeQuickSwitcher))
                        ]
                        [ text (ms pUi.tabQuickSwitcher) ]
                    , H.button_
                        [ HP.type_ "button"
                        , HP.role_ "tab"
                        , HP.aria_ "selected" (if not isQuickTabActive then "true" else "false")
                        , textProp "tabindex" (if not isQuickTabActive then "0" else "-1")
                        , HP.class_ (if not isQuickTabActive then "tt-palette-tab tt-palette-tab-active" else "tt-palette-tab")
                        , HE.onClick (PaletteAct (SetPaletteMode PaletteModeCommands))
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
                  , HP.value_ (ms ws.tools.quickPalette.commandPaletteQuery)
                  , HP.placeholder_ (ms inputPlaceholder)
                  , HE.onInput (PaletteAct . UpdateCommandPaletteQuery . toTextFromMiso)
                  ] <> activeDescAttr
                )
            , H.div_ [ HP.class_ "tt-palette-status-row" ]
                [ H.span_ [ HP.class_ "tt-palette-status-left" ]
                    ( H.span_
                        [ HP.class_ "tt-palette-status-count"
                        , HP.role_ "status"
                        , HP.aria_ "live" "polite"
                        , HP.aria_ "atomic" "true"
                        ]
                        [ text (ms statusCountText) ]
                        : [ H.span_ [ HP.class_ "tt-palette-loading", HP.role_ "status" ]
                                [ text (ms pUi.quickSwitcherLoadingLabel) ]
                          | isQuickDocsLoading
                          ]
                    )
                , H.span_ [ HP.class_ "tt-palette-status-hints" ]
                    [ H.span_ [ HP.class_ "tt-palette-prefix-hint" ]
                        [ text (ms pUi.quickSwitcherPrefixHint) ]
                    , H.span_ [ HP.class_ "tt-palette-kbd-hint" ]
                        [ text (ms pUi.statusKeyboardHint) ]
                    ]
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
                else emptySlot
            , H.div_ [ HP.class_ "tt-modal-actions" ]
                [ H.button_
                    [ HP.type_ "button"
                    , HP.class_ "tt-btn tt-btn-secondary"
                    , textProp "data-modal-close" "true"
                    , HE.onClick (PaletteAct CloseCommandPalette)
                    ]
                    [ text (ms msgs.actionCloseExtensions) ]
                ]
            ]
