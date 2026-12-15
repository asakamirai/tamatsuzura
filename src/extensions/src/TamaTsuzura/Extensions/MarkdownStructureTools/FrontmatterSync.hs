{-# LANGUAGE BangPatterns          #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | YAML Frontmatter ⇔ 文書メタデータ（タイトル・フォルダ・タグ）双方向同期 (M69 Phase 2)。
module TamaTsuzura.Extensions.MarkdownStructureTools.FrontmatterSync
    ( syncFrontmatterToMetadataBody
    , syncMetadataToFrontmatterBody
    ) where

import           Data.Maybe                             (fromMaybe)
import           Data.Text                              (Text)
import qualified Data.Text                              as Txt
import           TamaTsuzura.Common.Document            (DocumentBody(..))
import           TamaTsuzura.Common.Markdown.Frontmatter
    ( collectYamlBlockSequence
    , isYamlBlankOrComment
    , isYamlIndentedLine
    , parseYamlInlineSequence
    , parseYamlScalar
    , renderYamlDoubleQuoted
    , spanYamlBlockContinuation
    , splitYamlKeyValueLine
    )
import           TamaTsuzura.Common.ToText              (ToText(..))
import           TamaTsuzura.ExtensionApi
    ( ExtensionDocumentMeta(..)
    , ExtensionError(..)
    , ExtensionErrorCode(..)
    , ExtensionMetadataPatch(..)
    , LocalizedText
    , PatchField(..)
    , emptyExtensionMetadataPatch
    , hasMetadataPatchChanges
    , isSetField
    , jaEnText
    )
import           TamaTsuzura.Extensions.Internal        (normalizeLineEndings)

-- | 先頭の YAML Frontmatter (@--- ... ---@) から @title@ / @folder@ / @tags@ を抽出し、
-- 'ExtensionMetadataPatch' と更新後本文（@removeFrontmatter == True@ 時は Frontmatter を除去）を返す。
syncFrontmatterToMetadataBody ::
       Bool
    -> DocumentBody
    -> Either ExtensionError (DocumentBody, Maybe ExtensionMetadataPatch, [LocalizedText])
syncFrontmatterToMetadataBody removeFrontmatter body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        withoutBom :: Text
        withoutBom = fromMaybe normalized (Txt.stripPrefix "\xFEFF" normalized)
    in  case splitFrontmatterRaw withoutBom of
            Nothing ->
                Left
                    (ExtensionExecutionError ExtErrNoTargetFound
                        (jaEnText
                            "先頭に有効な YAML Frontmatter（--- で囲まれたヘッダ）が見つかりません。"
                            "No valid leading YAML Frontmatter (--- header) found."))
            Just (fmLines, restBody) ->
                case parseFrontmatterPatch fmLines of
                    Nothing ->
                        Left
                            (ExtensionExecutionError ExtErrInvalidInput
                                (jaEnText
                                    "先頭のブロックは有効な YAML Frontmatter ではありません。"
                                    "The leading block is not valid YAML Frontmatter."))
                    Just patch ->
                        let fields :: [LocalizedText]
                            fields =
                                [ jaEnText "タイトル" "title" | isSetField patch.patchTitle ]
                                    <> [ jaEnText "フォルダ" "folder" | isSetField patch.patchFolder ]
                                    <> [ jaEnText "タグ" "tags" | isSetField patch.patchTags ]
                            hasAny :: Bool
                            hasAny = hasMetadataPatchChanges patch
                            nextBody :: DocumentBody
                            nextBody
                                | removeFrontmatter && hasAny = DocumentBody restBody
                                | otherwise                   = body
                            mPatch :: Maybe ExtensionMetadataPatch
                            mPatch = if hasAny then Just patch else Nothing
                        in  Right (nextBody, mPatch, fields)

-- | 現在の文書メタデータ（タイトル・フォルダ・タグ）を先頭 YAML Frontmatter へ書き出す。
-- 既存 Frontmatter がある場合は @title@ / @folder@ / @tags@ のみを更新し、その他の独自 YAML キーやコメントを保持する。
syncMetadataToFrontmatterBody ::
       Bool
    -> ExtensionDocumentMeta
    -> DocumentBody
    -> DocumentBody
syncMetadataToFrontmatterBody includeEmpty meta body =
    let normalized :: Text
        normalized = normalizeLineEndings (toText body)

        (bomPrefix, contentNoBom) = case Txt.stripPrefix "\xFEFF" normalized of
            Just rest -> ("\xFEFF", rest)
            Nothing   -> ("", normalized)

        cleanFolder :: Maybe Text
        cleanFolder = case meta.folder of
            Just f
                | not (Txt.null (Txt.strip f)) -> Just (Txt.strip f)
            _ -> Nothing

        cleanTags :: [Text]
        cleanTags = filter (not . Txt.null) (map Txt.strip meta.tags)

        titleEntry :: [Text]
        titleEntry = ["title: " <> renderYamlDoubleQuoted meta.title]

        folderEntry :: Bool -> [Text]
        folderEntry forceEmit = case cleanFolder of
            Just fp -> ["folder: " <> renderYamlDoubleQuoted fp]
            Nothing
                | forceEmit -> ["folder: null"]
                | otherwise -> []

        tagsEntry :: Bool -> [Text]
        tagsEntry forceEmit = case cleanTags of
            []
                | forceEmit -> ["tags: []"]
                | otherwise -> []
            ts -> "tags:" : map (\ t -> "  - " <> renderYamlDoubleQuoted t) ts
    in  case splitFrontmatterRaw contentNoBom >>= (\ (fmLines, restBody) -> fmap (const (fmLines, restBody)) (parseFrontmatterPatch fmLines)) of
            Just (existingFmLines, restBody) ->
                let updatedFm :: [Text]
                    updatedFm = updateExistingFrontmatter
                        existingFmLines
                        titleEntry
                        (folderEntry True)
                        (tagsEntry True)
                        (folderEntry includeEmpty)
                        (tagsEntry includeEmpty)
                    header :: Text
                    header = Txt.intercalate "\n" ("---" : updatedFm <> ["---"]) <> "\n"
                in  DocumentBody $ bomPrefix <>
                        if Txt.null restBody
                            then header
                            else header <> "\n" <> restBody
            Nothing ->
                let newFmLines :: [Text]
                    newFmLines = titleEntry <> folderEntry includeEmpty <> tagsEntry includeEmpty
                    header :: Text
                    header = Txt.intercalate "\n" ("---" : newFmLines <> ["---"]) <> "\n"
                in  DocumentBody $ bomPrefix <>
                        if Txt.null contentNoBom
                            then header
                            else header <> "\n" <> contentNoBom
  where
    updateExistingFrontmatter ::
           [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
        -> [Text]
    updateExistingFrontmatter fmLines tLines fLinesExisting tagsLinesExisting fLinesNew tagsLinesNew =
        let (rewritten, seenT, seenF, seenTags) = go False False False [] fmLines
            appended :: [Text]
            appended =
                (if seenT then [] else tLines)
                    <> (if seenF then [] else fLinesNew)
                    <> (if seenTags then [] else tagsLinesNew)
        in  rewritten <> appended
      where
        go :: Bool -> Bool -> Bool -> [[Text]] -> [Text] -> ([Text], Bool, Bool, Bool)
        go sT sF sTags acc [] = (concat (reverse acc), sT, sF, sTags)
        go sT sF sTags acc (ln : rest)
            | isYamlBlankOrComment ln = go sT sF sTags ([ln] : acc) rest
            | otherwise = case splitYamlKeyValueLine ln of
                Just (kName, _) ->
                    let (contLines, afterCont) = spanYamlBlockContinuation rest
                    in  case Txt.toLower kName of
                            "title" ->
                                if sT
                                    then go True sF sTags acc afterCont
                                    else go True sF sTags (tLines : acc) afterCont
                            "folder" ->
                                if sF
                                    then go sT True sTags acc afterCont
                                    else go sT True sTags (fLinesExisting : acc) afterCont
                            "tags" ->
                                if sTags
                                    then go sT sF True acc afterCont
                                    else go sT sF True (tagsLinesExisting : acc) afterCont
                            _ ->
                                go sT sF sTags ((ln : contLines) : acc) afterCont
                Nothing ->
                    go sT sF sTags ([ln] : acc) rest

splitFrontmatterRaw :: Text -> Maybe ([Text], Text)
splitFrontmatterRaw txt = case Txt.stripPrefix "---\n" txt of
    Nothing        -> Nothing
    Just afterOpen -> findClose [] afterOpen
  where
    findClose :: [Text] -> Text -> Maybe ([Text], Text)
    findClose accRev remaining
        | Txt.null remaining = Nothing
        | otherwise =
            let (rawLine, afterLine) = Txt.breakOn "\n" remaining
                restAfterNl :: Text
                restAfterNl = fromMaybe "" (Txt.stripPrefix "\n" afterLine)
            in  if rawLine == "---"
                    then Just (reverse accRev, stripSingleLeadingNewline restAfterNl)
                    else if Txt.null afterLine
                        then Nothing
                        else findClose (rawLine : accRev) restAfterNl

    stripSingleLeadingNewline :: Text -> Text
    stripSingleLeadingNewline s = fromMaybe s (Txt.stripPrefix "\n" s)

parseFrontmatterPatch :: [Text] -> Maybe ExtensionMetadataPatch
parseFrontmatterPatch = go emptyExtensionMetadataPatch 0
  where
    go :: ExtensionMetadataPatch -> Int -> [Text] -> Maybe ExtensionMetadataPatch
    go acc !keyCount []
        | keyCount > 0 = Just acc
        | otherwise    = Nothing
    go acc !keyCount (ln : rest)
        | isYamlBlankOrComment ln = go acc keyCount rest
        | isYamlIndentedLine ln   = Nothing
        | otherwise = do
            (keyName, rawVal) <- splitYamlKeyValueLine ln
            let normKey :: Text
                normKey = Txt.toLower keyName
                trimmedVal :: Text
                trimmedVal = Txt.strip rawVal
            case normKey of
                "title" ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                        nextTitle :: PatchField Text
                        nextTitle = case parseYamlScalar trimmedVal of
                            Just (Just s) -> SetField s
                            _             -> acc.patchTitle
                    in  go (acc { patchTitle = nextTitle }) (keyCount + 1) afterCont
                "folder" ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                        nextFolder :: PatchField (Maybe Text)
                        nextFolder = case parseYamlScalar trimmedVal of
                            Just Nothing -> SetField Nothing
                            Just (Just s)
                                | Txt.null (Txt.strip s) -> SetField Nothing
                                | otherwise              -> SetField (Just (Txt.strip s))
                            Nothing -> acc.patchFolder
                    in  go (acc { patchFolder = nextFolder }) (keyCount + 1) afterCont
                "tags"
                    | Txt.null trimmedVal ->
                        let (blockItems, afterBlock) = collectYamlBlockSequence rest
                        in  go (acc { patchTags = SetField blockItems }) (keyCount + 1) afterBlock
                    | otherwise ->
                        let (_, afterCont) = spanYamlBlockContinuation rest
                        in  case parseYamlInlineTags trimmedVal of
                                Nothing -> go acc (keyCount + 1) afterCont
                                Just ts -> go (acc { patchTags = SetField ts }) (keyCount + 1) afterCont
                _ ->
                    let (_, afterCont) = spanYamlBlockContinuation rest
                    in  go acc (keyCount + 1) afterCont

parseYamlInlineTags :: Text -> Maybe [Text]
parseYamlInlineTags raw =
    fmap (filter (not . Txt.null) . map Txt.strip) (parseYamlInlineSequence raw)
