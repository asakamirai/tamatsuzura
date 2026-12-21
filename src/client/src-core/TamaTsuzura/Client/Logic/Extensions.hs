{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

-- | 拡張コマンド適用・保存前自動整形フック・診断 Quick Fix・マクロリプレイ協調実行の純粋ロジック。
module TamaTsuzura.Client.Logic.Extensions
    ( ExtensionApplyResult(..)
    , applyExtensionCommand
    , applyExtensionCommandFull
    , runSaveHooksBeforeSave
    , applyDiagnosticQuickFixToBody
    , applyAllDiagnosticQuickFixesToBody
    , runExtensionCommandForMacroReplay
    , formatMacroReplayFinishNotice
    ) where

import           Data.List                          (find, sortOn)
import           Data.Map.Strict                    (Map)
import qualified Data.Map.Strict                    as Map
import           Data.Maybe                         (fromMaybe, isJust)
import qualified Data.Set                           as Set
import           Data.Text                          (Text)
import qualified Data.Text                          as Txt
import           TamaTsuzura.Client.EditorBridge
    ( EditorStats(..)
    , computeTextStats
    , countCodePointsInUtf16Range
    )
import           TamaTsuzura.Client.I18n
    ( MacroUiMessages(..)
    , UiMessages(..)
    , formatExtensionError
    , formatMacroReplayNotice
    )
import           TamaTsuzura.Client.Macro
    ( MacroReplayExtResult(..)
    , MacroReplayFinishedPayload(..)
    , MacroStopReason(..)
    )
import           TamaTsuzura.Client.State
    ( ActiveEditor(..)
    , ClientState
    , DeviceState(..)
    , EditorDraft(..)
    , ExtensionRuntimeState(..)
    , NoticePersistence(..)
    , WsEditorState(..)
    , WsToolsState(..)
    , WorkspaceState(..)
    , activeDraftOrEmpty
    , activeEditorStatsOrEmpty
    , mapActiveEditor
    , modifyDevice
    , workspaceMaybe
    )
import           TamaTsuzura.Client.State.Helpers
    ( resolveStateLocale
    , setDraftBody
    , syncAllDirtyFlags
    , syncBodyDirtyFlag
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    )
import           TamaTsuzura.Common.Markdown.Syntax
    ( splitAtUtf16Advance
    , utf16Length
    )
import           TamaTsuzura.Common.ToText          (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( CommandId
    , DiagnosticQuickFix(..)
    , DiagnosticRange(..)
    , Extension(..)
    , ExtensionCommand(..)
    , ExtensionContext(..)
    , ExtensionDiagnostic(..)
    , ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionId
    , ExtensionMetadata(..)
    , ExtensionMetadataPatch(..)
    , ExtensionResult(..)
    , LocalizedText
    , PatchField(..)
    , TextSelection(..)
    , findExtensionCommand
    , hasMetadataPatchChanges
    , isMarkdownOnlyScope
    , profileProducesDiagnostics
    , profileSupportsSaveHook
    , runExtensionCommand
    )

-- | 拡張コマンド適用結果の詳細ペイロード (M69 Phase 2)。
data ExtensionApplyResult = ExtensionApplyResult
    { nextState           :: !ClientState
      -- ^ 本文・メタデータ・選択範囲・ダーティフラグを更新した次状態
    , summary             :: !(Maybe LocalizedText)
      -- ^ コマンドが返した任意の多言語実行サマリ
    , nextSelection       :: !(Maybe TextSelection)
      -- ^ コマンドが返した任意の適用後選択範囲
    , metaChanged         :: !Bool
      -- ^ 'ExtensionMetadataPatch' によりタイトル・フォルダ・タグのいずれかが更新されたか
    , diagnostics         :: ![ExtensionDiagnostic]
      -- ^ コマンドが返した校正・診断結果一覧
    , producesDiagnostics :: !Bool
      -- ^ 対象コマンドが診断コマンド ('ExtensionCommand.producesDiagnostics') か
    } deriving (Eq)

#ifndef WASM
deriving instance Show ExtensionApplyResult
#endif

-- | 現在のエディタドラフトから拡張へ渡す文書メタデータスナップショットを生成する。
buildExtensionDocumentMeta :: EditorDraft -> ExtensionDocumentMeta
buildExtensionDocumentMeta dr =
    let cleanFolder :: Maybe Text
        cleanFolder =
            let f :: Text
                f = Txt.strip dr.folderInput
            in  if Txt.null f then Nothing else Just f
        rawTags :: [Text]
        rawTags = filter (not . Txt.null) (map Txt.strip (Txt.split (\ c -> c == ',' || c == '、') dr.tagsInput))
    in  ExtensionDocumentMeta
            { title  = dr.titleInput
            , folder = cleanFolder
            , tags   = rawTags
            }

-- | 拡張レジストリ内の該当コマンドを検索し、フォーマット制約を検証した上で現在の本文へ純粋に適用する。
-- 有効化状態 ('enabledExtensions') および選択文書・ゴミ箱・通信中ガードの判定は
-- 'updateClient' の 'RunExtensionCommand' 側で実施する。
-- コマンド不在・フォーマット不一致・コマンド固有失敗は 'Left' で返し、
-- 正常時は更新後 'ClientState'・任意の実行サマリ文言・任意の適用後選択範囲を返す。
applyExtensionCommand ::
       [Extension]
    -> ExtensionId
    -> CommandId
    -> ClientState
    -> Either ExtensionError (ClientState, Maybe LocalizedText, Maybe TextSelection)
applyExtensionCommand exts targetExtId targetCmdId state =
    case applyExtensionCommandFull exts targetExtId targetCmdId Nothing state of
        Left err  -> Left err
        Right res -> Right (res.nextState, res.summary, res.nextSelection)

-- | 拡張コマンド v2 フル適用（メタデータ参照／更新・診断結果・任意パラメータ上書きに対応）。
applyExtensionCommandFull ::
       [Extension]
    -> ExtensionId
    -> CommandId
    -> Maybe (Map Text Text)
    -> ClientState
    -> Either ExtensionError ExtensionApplyResult
applyExtensionCommandFull exts targetExtId targetCmdId mOverrideParams state =
    case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
        Nothing ->
            Left (ExtensionCommandNotFound targetExtId targetCmdId)
        Just ext ->
            let curDraft :: EditorDraft
                curDraft = activeDraftOrEmpty state

                curStats :: EditorStats
                curStats = activeEditorStatsOrEmpty state

                currentSel :: TextSelection
                currentSel = TextSelection
                    { anchor  = curStats.selectionStart
                    , headPos = curStats.selectionEnd
                    }

                cmdParams :: Map Text Text
                cmdParams = fromMaybe
                    (maybe Map.empty (\ ws -> Map.findWithDefault Map.empty (targetExtId, targetCmdId) ws.tools.extRuntime.extensionParams) (workspaceMaybe state))
                    mOverrideParams

                isDiagCmd :: Bool
                isDiagCmd = maybe False (profileProducesDiagnostics . (.executionProfile)) (findExtensionCommand ext targetCmdId)

                ctx :: ExtensionContext
                ctx = ExtensionContext
                    { body      = curDraft.body
                    , format    = curDraft.format
                    , selection = Just currentSel
                    , params    = cmdParams
                    , docMeta   = Just (buildExtensionDocumentMeta curDraft)
                    , locale    = resolveStateLocale state
                    }
            in  case runExtensionCommand ext targetCmdId ctx of
                    Left err -> Left err
                    Right res ->
                        let bodyUnchanged :: Bool
                            bodyUnchanged = res.nextBody == curDraft.body

                            nextBodyText :: Text
                            nextBodyText = toText res.nextBody

                            baseStats :: EditorStats
                            baseStats = computeTextStats nextBodyText

                            -- CodeMirror 6 および拡張 API の選択範囲は UTF-16 コード単位であり、
                            -- computeTextStats が LF 正規化後の UTF-16 長を charCount に算出しているため再利用する。
                            maxUtf16 :: Int
                            maxUtf16 = baseStats.charCount

                            nextStats :: EditorStats
                            nextStats = case res.nextSelection of
                                Just sel ->
                                    let anchorU16 :: Int
                                        anchorU16 = max 0 (min maxUtf16 sel.anchor)
                                        headU16 :: Int
                                        headU16 = max 0 (min maxUtf16 sel.headPos)
                                        template :: EditorStats
                                        template = if bodyUnchanged then curStats else baseStats
                                    in  template
                                            { selectionStart     = anchorU16
                                            , selectionEnd       = headU16
                                            , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                            }
                                Nothing
                                    | bodyUnchanged -> curStats
                                    | otherwise ->
                                        let anchorU16 :: Int
                                            anchorU16 = max 0 (min maxUtf16 curStats.selectionStart)
                                            headU16 :: Int
                                            headU16 = max 0 (min maxUtf16 curStats.selectionEnd)
                                        in  baseStats
                                                { selectionStart     = anchorU16
                                                , selectionEnd       = headU16
                                                , selectedCodePoints = countCodePointsInUtf16Range nextBodyText anchorU16 headU16
                                                }

                            draftWithBody :: EditorDraft
                            draftWithBody = setDraftBody res.nextBody curDraft

                            (draftFinal, metaDidChange) = case res.metaPatch of
                                Just patch | hasMetadataPatchChanges patch ->
                                    let patched :: EditorDraft
                                        patched = EditorDraft
                                            { titleInput  = case patch.patchTitle of
                                                KeepField  -> draftWithBody.titleInput
                                                SetField t -> t
                                            , body        = draftWithBody.body
                                            , format      = draftWithBody.format
                                            , folderInput = case patch.patchFolder of
                                                KeepField         -> draftWithBody.folderInput
                                                SetField Nothing  -> ""
                                                SetField (Just f) -> f
                                            , tagsInput   = case patch.patchTags of
                                                KeepField   -> draftWithBody.tagsInput
                                                SetField ts -> Txt.intercalate ", " (filter (not . Txt.null) (map Txt.strip ts))
                                            }
                                    in  (patched, patched /= draftWithBody)
                                _ -> (draftWithBody, False)

                            shouldSyncEditor :: Bool
                            shouldSyncEditor = not bodyUnchanged || isJust res.nextSelection

                            syncDirty :: ClientState -> ClientState
                            syncDirty = if metaDidChange then syncAllDirtyFlags else syncBodyDirtyFlag

                            nextSt :: ClientState
                            nextSt = syncDirty
                                $ mapActiveEditor (\ ed -> ed { draft = draftFinal, editorStats = nextStats })
                                $ modifyDevice (\ d -> d { editorSyncVersion = if shouldSyncEditor then d.editorSyncVersion + 1 else d.editorSyncVersion }) state
                        in  Right ExtensionApplyResult
                                { nextState           = nextSt
                                , summary             = res.summary
                                , nextSelection       = res.nextSelection
                                , metaChanged         = metaDidChange
                                , diagnostics         = res.diagnostics
                                , producesDiagnostics = isDiagCmd
                                }

-- | ユーザーがオプトイン登録した保存前自動整形 (Format on Save) フックを登録順に安全実行する (M69 Phase 2)。
-- 有効化済みかつ 'supportsSaveHook == True' で文書フォーマットが適合するコマンドのみを全文対象 ('selection = Nothing') で適用し、
-- エラー時は保存自体を阻害せずスキップする。変更が発生したコマンド件数を併せて返す。
runSaveHooksBeforeSave :: [Extension] -> ClientState -> (ClientState, Int)
runSaveHooksBeforeSave exts initState = case workspaceMaybe initState of
    Nothing     -> (initState, 0)
    Just initWs -> foldl' stepHook (initState, 0) initWs.tools.extRuntime.saveHookCommands
  where
    stepHook :: (ClientState, Int) -> (ExtensionId, CommandId) -> (ClientState, Int)
    stepHook (st, !changedCount) (extId, cmdId) = case workspaceMaybe st of
        Nothing -> (st, changedCount)
        Just ws
            | not (Set.member extId ws.tools.extRuntime.enabledExtensions) -> (st, changedCount)
            | otherwise -> case ws.editor.activeEditor of
                Nothing -> (st, changedCount)
                Just ed -> case find (\ ext -> ext.metadata.extensionId == extId) exts of
                    Nothing -> (st, changedCount)
                    Just ext -> case findExtensionCommand ext cmdId of
                        Nothing -> (st, changedCount)
                        Just cmd
                            | not (profileSupportsSaveHook cmd.executionProfile) -> (st, changedCount)
                            | isMarkdownOnlyScope cmd.formatScope && ed.draft.format /= FormatMarkdown -> (st, changedCount)
                            | otherwise ->
                                let ctx :: ExtensionContext
                                    ctx = ExtensionContext
                                        { body      = ed.draft.body
                                        , format    = ed.draft.format
                                        , selection = Nothing
                                        , params    = Map.findWithDefault Map.empty (extId, cmdId) ws.tools.extRuntime.extensionParams
                                        , docMeta   = Just (buildExtensionDocumentMeta ed.draft)
                                        , locale    = resolveStateLocale st
                                        }
                                in  case runExtensionCommand ext cmdId ctx of
                                        Right res | res.nextBody /= ed.draft.body ->
                                            let nextBodyText :: Text
                                                nextBodyText = toText res.nextBody
                                                nextSt :: ClientState
                                                nextSt = syncBodyDirtyFlag
                                                    $ mapActiveEditor
                                                        (\ curEd -> curEd
                                                            { draft       = setDraftBody res.nextBody curEd.draft
                                                            , editorStats = computeTextStats nextBodyText
                                                            }
                                                        )
                                                    $ modifyDevice (\ d -> d { editorSyncVersion = d.editorSyncVersion + 1 }) st
                                            in  (nextSt, changedCount + 1)
                                        _ -> (st, changedCount)

-- | 診断一覧の指定インデックスにある Quick Fix を本文へ適用し、更新後本文と置換後選択範囲を返す (M69 Phase 2)。
applyDiagnosticQuickFixToBody ::
       Int
    -> [ExtensionDiagnostic]
    -> DocumentBody
    -> Maybe (DocumentBody, TextSelection)
applyDiagnosticQuickFixToBody idx diags body
    | idx < 0 = Nothing
    | otherwise = case drop idx diags of
        (diag : _) -> case diag.quickFix of
            Nothing -> Nothing
            Just qf ->
                let normalized :: Text
                    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" (toText body))
                    (nextText, selStart, selEnd) = replaceUtf16Range normalized diag.range.startUtf16 diag.range.endUtf16 qf.replacement
                in  Just (DocumentBody nextText, TextSelection selStart selEnd)
        [] -> Nothing

-- | 診断一覧に含まれる重複しない Quick Fix を昇順 1 パス (@O(N)@) で一括適用する (M69 Phase 2)。
-- 1 件以上適用された場合のみ @(更新後本文, 適用件数)@ を返す。
applyAllDiagnosticQuickFixesToBody ::
       [ExtensionDiagnostic]
    -> DocumentBody
    -> Maybe (DocumentBody, Int)
applyAllDiagnosticQuickFixesToBody diags body =
    let fixable :: [(Int, Int, Text)]
        fixable =
            [ (d.range.startUtf16, d.range.endUtf16, qf.replacement)
            | d <- diags
            , d.range.startUtf16 >= 0
            , d.range.endUtf16 >= d.range.startUtf16
            , Just qf <- [d.quickFix]
            ]

        -- 昇順に整列して重複範囲を除外したのち、単一線形パスで置換する
        nonOverlapping :: [(Int, Int, Text)]
        nonOverlapping = dropOverlaps 0 (sortOn (\ (s, e, _) -> (s, e)) fixable)
    in  if null nonOverlapping
            then Nothing
            else
                let normalized :: Text
                    normalized = Txt.replace "\r" "\n" (Txt.replace "\r\n" "\n" (toText body))
                    finalText :: Text
                    finalText = applyAscending 0 normalized nonOverlapping []
                in  Just (DocumentBody finalText, length nonOverlapping)
  where
    dropOverlaps :: Int -> [(Int, Int, Text)] -> [(Int, Int, Text)]
    dropOverlaps _ [] = []
    dropOverlaps !minNext ((s, e, rep) : rest)
        | s < minNext = dropOverlaps minNext rest
        | otherwise   = (s, e, rep) : dropOverlaps e rest

    applyAscending :: Int -> Text -> [(Int, Int, Text)] -> [Text] -> Text
    applyAscending !_ remaining [] acc =
        Txt.concat (reverse (remaining : acc))
    applyAscending !cursor remaining ((s, e, rep) : rest) acc =
        let (beforeFix, afterStart, beforeU16) = splitAtUtf16Advance (max 0 (s - cursor)) remaining
            afterStartCursor :: Int
            afterStartCursor = cursor + beforeU16
            (_, afterFix, skippedU16) = splitAtUtf16Advance (max 0 (e - afterStartCursor)) afterStart
        in  applyAscending (afterStartCursor + skippedU16) afterFix rest (rep : beforeFix : acc)

-- | UTF-16 オフセット範囲 @[rawStart, rawEnd)@ を置換文字列で置き換え、
-- @(置換後テキスト, 置換開始 UTF-16 位置, 置換終了 UTF-16 位置)@ を返す。
replaceUtf16Range :: Text -> Int -> Int -> Text -> (Text, Int, Int)
replaceUtf16Range txt rawStart rawEnd replacement =
    let startU16 :: Int
        startU16 = max 0 rawStart
        endU16 :: Int
        endU16 = max startU16 rawEnd
        (prefix, afterStart, actualStart) = splitAtUtf16Advance startU16 txt
        (_, suffix, _) = splitAtUtf16Advance (max 0 (endU16 - actualStart)) afterStart
        repU16 :: Int
        repU16 = utf16Length replacement
    in  (prefix <> replacement <> suffix, actualStart, actualStart + repU16)

-- | 協調マクロリプレイ中の 1 拡張ステップを純粋に実行し、JS 側へ返す結果ペイロードを生成する。
-- 有効化状態・コマンド存在・フォーマット制約 (@markdownOnly@)・コマンドパラメータ（記録時スナップショット優先）を検証する。
runExtensionCommandForMacroReplay ::
       UiMessages
    -> [Extension]
    -> Int
    -> ExtensionId
    -> CommandId
    -> Maybe (Map Text Text)
    -> Text
    -> Int
    -> Int
    -> ClientState
    -> MacroReplayExtResult
runExtensionCommandForMacroReplay msgs exts rid targetExtId targetCmdId mStepParams currentBody anc hd state =
    case workspaceMaybe state of
        Nothing ->
            MacroReplayExtResult
                { replayId  = rid
                , ok        = False
                , nextBody  = Nothing
                , selection = Nothing
                , errDetail = Just msgs.errExtensionNotEnabled
                }
        Just ws
            | not (Set.member targetExtId ws.tools.extRuntime.enabledExtensions) ->
                MacroReplayExtResult
                    { replayId  = rid
                    , ok        = False
                    , nextBody  = Nothing
                    , selection = Nothing
                    , errDetail = Just msgs.errExtensionNotEnabled
                    }
            | otherwise -> case find (\ ext -> ext.metadata.extensionId == targetExtId) exts of
                Nothing ->
                    MacroReplayExtResult
                        { replayId  = rid
                        , ok        = False
                        , nextBody  = Nothing
                        , selection = Nothing
                        , errDetail = Just (formatExtensionError msgs (ExtensionCommandNotFound targetExtId targetCmdId))
                        }
                Just ext ->
                    let baseParams :: Map Text Text
                        baseParams = Map.findWithDefault Map.empty (targetExtId, targetCmdId) ws.tools.extRuntime.extensionParams
                        effectiveParams :: Map Text Text
                        effectiveParams = fromMaybe baseParams mStepParams
                        curDraft :: EditorDraft
                        curDraft = activeDraftOrEmpty state
                        ctx :: ExtensionContext
                        ctx = ExtensionContext
                            { body      = DocumentBody currentBody
                            , format    = curDraft.format
                            , selection = Just TextSelection { anchor = max 0 anc, headPos = max 0 hd }
                            , params    = effectiveParams
                            , docMeta   = Just (buildExtensionDocumentMeta curDraft)
                            , locale    = msgs.uiLocale
                            }
                    in  case runExtensionCommand ext targetCmdId ctx of
                            Left err ->
                                MacroReplayExtResult
                                    { replayId  = rid
                                    , ok        = False
                                    , nextBody  = Nothing
                                    , selection = Nothing
                                    , errDetail = Just (formatExtensionError msgs err)
                                    }
                            Right res ->
                                MacroReplayExtResult
                                    { replayId  = rid
                                    , ok        = True
                                    , nextBody  = Just (toText res.nextBody)
                                    , selection = fmap (\ sel -> (sel.anchor, sel.headPos)) res.nextSelection
                                    , errDetail = Nothing
                                    }

-- | マクロ再生完了・安全停止ペイロードからユーザー通知の持続種別と文言を生成する。
-- キャンセル時は 'Nothing' (無通知) を返す。
formatMacroReplayFinishNotice ::
       UiMessages
    -> MacroReplayFinishedPayload
    -> Maybe (NoticePersistence, Text)
formatMacroReplayFinishNotice msgs payload =
    let ui :: MacroUiMessages
        ui = msgs.macroUi
        iters :: Int
        iters = payload.completedIterations
    in  case payload.stopReason of
            MacroStopCompleted ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "completed" iters "")
            MacroStopReachedEnd ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "reached_end" iters "")
            MacroStopStalled ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "stalled" iters "")
            MacroStopSearchWrapped ->
                Just (NoticeAutoDismiss, formatMacroReplayNotice msgs "search_wrapped" iters "")
            MacroStopMaxIterations ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "max_iterations" iters "")
            MacroStopSizeLimit ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "size_limit" iters "")
            MacroStopExtensionError detail ->
                Just (NoticeSticky, formatMacroReplayNotice msgs "extension_error" iters detail)
            MacroStopEmpty ->
                Just (NoticeAutoDismiss, ui.noticeReplayEmpty)
            MacroStopReadOnly ->
                Just (NoticeAutoDismiss, ui.noticeCannotRecordReadOnly)
            MacroStopCancelled ->
                Nothing
