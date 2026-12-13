{-# LANGUAGE CPP                   #-}
{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}
{-# LANGUAGE StandaloneDeriving    #-}

module TamaTsuzura.Client.CodeHighlight
    ( -- * 構文ハイライト言語・トークン型
      HighlightLanguage(..)
    , CodeTokenKind(..)
    , parseHighlightLanguage
    , codeTokenClassName
    , maxHighlightBytes
      -- * 純粋 O(N) トークナイザ
    , tokenizeCodeBlock
    , tokenizeCodeForLanguage
    ) where

import qualified Data.Char               as Char
import           Data.Maybe              (fromMaybe)
import           Data.Set                (Set)
import qualified Data.Set                as Set
import           Data.Text               (Text)
import qualified Data.Text               as Txt
import qualified Data.Text.Foreign       as TxtForeign

-- | プレビューおよびスタンドアロン HTML のコードブロック構文ハイライト対応言語。
-- CodeMirror 6 側の主要 13 言語ファミリと対応を揃えている。
data HighlightLanguage
    = LangJavaScript
      -- ^ JavaScript / TypeScript / JSX / TSX
    | LangJson
      -- ^ JSON / JSONC
    | LangHtml
      -- ^ HTML / XML / SVG
    | LangCss
      -- ^ CSS / SCSS / LESS
    | LangPython
      -- ^ Python
    | LangHaskell
      -- ^ Haskell
    | LangShell
      -- ^ Shell / Bash / Zsh
    | LangSql
      -- ^ SQL / SQLite / PostgreSQL
    | LangYaml
      -- ^ YAML
    | LangRust
      -- ^ Rust
    | LangGo
      -- ^ Go
    | LangCLike
      -- ^ C / C++ / Java / C#
    | LangDiff
      -- ^ Unified Diff / Patch
    deriving (Eq, Ord, Enum, Bounded)

#ifndef WASM
deriving instance Show HighlightLanguage
#endif

-- | シンタックスハイライトのトークン種別。
-- 既存の @--tt-syn-*@ CSS トークン（ライト／ダーク／印刷対応）へ 1 対 1 で対応付ける。
data CodeTokenKind
    = TokPlain
      -- ^ 通常テキスト・空白・演算子
    | TokKeyword
      -- ^ 言語キーワード・HTML タグ名・YAML キー
    | TokType
      -- ^ 型名・大文字識別子・CSS セレクタ／プロパティ・HTML 属性名
    | TokString
      -- ^ 文字列リテラル・文字リテラル
    | TokNumber
      -- ^ 数値・真偽値・null リテラル
    | TokComment
      -- ^ 行コメント・ブロックコメント
    | TokMeta
      -- ^ プリプロセッサ・デコレータ・アノテーション・Diff ハンクヘッダ
    | TokDiffAdd
      -- ^ Diff 追加行 (@+@)
    | TokDiffDel
      -- ^ Diff 削除行 (@-@)
    deriving (Eq, Ord, Enum, Bounded)

#ifndef WASM
deriving instance Show CodeTokenKind
#endif

-- | 32-bit Wasm およびモバイル端末での応答性を保つため、単一コードブロックの構文ハイライト上限を 128 KiB とする。
maxHighlightBytes :: Int
maxHighlightBytes = 128 * 1024

-- | フェンスドコードブロックの言語ヒント文字列から対応する 'HighlightLanguage' を解決する。
parseHighlightLanguage :: Maybe Text -> Maybe HighlightLanguage
parseHighlightLanguage Nothing = Nothing
parseHighlightLanguage (Just raw) =
    let firstToken :: Text
        firstToken = Txt.takeWhile (not . Char.isSpace) (Txt.strip raw)
    in  case Txt.toLower firstToken of
        "js"         -> Just LangJavaScript
        "javascript" -> Just LangJavaScript
        "jsx"        -> Just LangJavaScript
        "mjs"        -> Just LangJavaScript
        "cjs"        -> Just LangJavaScript
        "ts"         -> Just LangJavaScript
        "typescript" -> Just LangJavaScript
        "tsx"        -> Just LangJavaScript
        "json"       -> Just LangJson
        "jsonc"      -> Just LangJson
        "html"       -> Just LangHtml
        "htm"        -> Just LangHtml
        "xml"        -> Just LangHtml
        "svg"        -> Just LangHtml
        "css"        -> Just LangCss
        "scss"       -> Just LangCss
        "less"       -> Just LangCss
        "py"         -> Just LangPython
        "python"     -> Just LangPython
        "hs"         -> Just LangHaskell
        "haskell"    -> Just LangHaskell
        "lhs"        -> Just LangHaskell
        "sh"         -> Just LangShell
        "bash"       -> Just LangShell
        "zsh"        -> Just LangShell
        "shell"      -> Just LangShell
        "console"    -> Just LangShell
        "sql"        -> Just LangSql
        "sqlite"     -> Just LangSql
        "postgresql" -> Just LangSql
        "postgres"   -> Just LangSql
        "mysql"      -> Just LangSql
        "yaml"       -> Just LangYaml
        "yml"        -> Just LangYaml
        "rs"         -> Just LangRust
        "rust"       -> Just LangRust
        "go"         -> Just LangGo
        "golang"     -> Just LangGo
        "c"          -> Just LangCLike
        "h"          -> Just LangCLike
        "cpp"        -> Just LangCLike
        "c++"        -> Just LangCLike
        "cxx"        -> Just LangCLike
        "cc"         -> Just LangCLike
        "hpp"        -> Just LangCLike
        "java"       -> Just LangCLike
        "cs"         -> Just LangCLike
        "csharp"     -> Just LangCLike
        "diff"       -> Just LangDiff
        "patch"      -> Just LangDiff
        _            -> Nothing

-- | トークン種別に対応するプレビュー／スタンドアロン HTML 共通の CSS クラス名を返す。
-- 'TokPlain' は余計な @<span>@ を生成しないよう 'Nothing' を返す。
codeTokenClassName :: CodeTokenKind -> Maybe Text
codeTokenClassName TokPlain   = Nothing
codeTokenClassName TokKeyword = Just "tt-syn-keyword"
codeTokenClassName TokType    = Just "tt-syn-type"
codeTokenClassName TokString  = Just "tt-syn-string"
codeTokenClassName TokNumber  = Just "tt-syn-literal"
codeTokenClassName TokComment = Just "tt-syn-comment"
codeTokenClassName TokMeta    = Just "tt-syn-meta"
codeTokenClassName TokDiffAdd = Just "tt-syn-diff-add"
codeTokenClassName TokDiffDel = Just "tt-syn-diff-del"

-- | フェンスドコードブロックの言語名ヒントと本文から、連続する同一種別を結合した
-- 無損失トークン列 (@Txt.concat (map snd out) == src@) を純粋 O(N) で生成する。
-- 未対応言語または 'maxHighlightBytes' 超過時は単一 'TokPlain' チャンクへ安全にフォールバックする。
tokenizeCodeBlock :: Maybe Text -> Text -> [(CodeTokenKind, Text)]
tokenizeCodeBlock mLang src
    | Txt.null src = []
    | TxtForeign.lengthWord8 src > maxHighlightBytes = [(TokPlain, src)]
    | otherwise = case parseHighlightLanguage mLang of
        Nothing   -> [(TokPlain, src)]
        Just lang -> tokenizeCodeForLanguage lang src

-- | 確定済みの 'HighlightLanguage' でソースコード全体を無損失トークン化する。
tokenizeCodeForLanguage :: HighlightLanguage -> Text -> [(CodeTokenKind, Text)]
tokenizeCodeForLanguage lang src
    | Txt.null src = []
    | otherwise = mergeTokens $ case lang of
        LangDiff -> tokenizeDiff src
        LangYaml -> tokenizeYaml src
        LangHtml -> tokenizeHtml src
        _        -> tokenizeGeneric (langSpecFor lang) src

-- | 隣接する同一種別のトークンを単一チャンクへ結合して DOM ノード数を最小化する。
mergeTokens :: [(CodeTokenKind, Text)] -> [(CodeTokenKind, Text)]
mergeTokens [] = []
mergeTokens ((k, t) : rest)
    | Txt.null t = mergeTokens rest
    | otherwise  = go k [t] rest
  where
    go :: CodeTokenKind -> [Text] -> [(CodeTokenKind, Text)] -> [(CodeTokenKind, Text)]
    go curKind acc [] = [(curKind, Txt.concat (reverse acc))]
    go curKind acc ((k2, t2) : xs)
        | Txt.null t2   = go curKind acc xs
        | k2 == curKind = go curKind (t2 : acc) xs
        | otherwise     = (curKind, Txt.concat (reverse acc)) : go k2 [t2] xs

-- ---------------------------------------------------------------------------
-- 1. Diff / Patch トークナイザ (行単位)
-- ---------------------------------------------------------------------------

tokenizeDiff :: Text -> [(CodeTokenKind, Text)]
tokenizeDiff = go
  where
    go :: Text -> [(CodeTokenKind, Text)]
    go remTxt
        | Txt.null remTxt = []
        | otherwise =
            let (line, after) = splitLineWithNewline remTxt
                kind :: CodeTokenKind
                kind
                    | Txt.isPrefixOf "@@" line
                        || Txt.isPrefixOf "diff " line
                        || Txt.isPrefixOf "index " line
                        || Txt.isPrefixOf "--- " line
                        || Txt.isPrefixOf "+++ " line = TokMeta
                    | Txt.isPrefixOf "+" line          = TokDiffAdd
                    | Txt.isPrefixOf "-" line          = TokDiffDel
                    | otherwise                        = TokPlain
            in  (kind, line) : go after

-- ---------------------------------------------------------------------------
-- 2. YAML トークナイザ (行単位・キー/値/コメント/リテラル)
-- ---------------------------------------------------------------------------

tokenizeYaml :: Text -> [(CodeTokenKind, Text)]
tokenizeYaml = go
  where
    go :: Text -> [(CodeTokenKind, Text)]
    go remTxt
        | Txt.null remTxt = []
        | otherwise =
            let (line, after) = splitLineWithNewline remTxt
            in  tokenizeYamlLine line <> go after

    tokenizeYamlLine :: Text -> [(CodeTokenKind, Text)]
    tokenizeYamlLine line =
        let (indent, rest) = Txt.span (\ ch -> ch == ' ' || ch == '\t') line
            stripped :: Text
            stripped = Txt.stripEnd rest
        in  if Txt.isPrefixOf "#" rest
                then [(TokPlain, indent), (TokComment, rest)]
                else if stripped == "---" || stripped == "..."
                    then [(TokPlain, indent), (TokMeta, rest)]
                    else
                        let (listPrefix, afterList) =
                                if Txt.isPrefixOf "- " rest
                                    then (Txt.take 2 rest, Txt.drop 2 rest)
                                    else ("", rest)
                        in  [(TokPlain, indent), (TokMeta, listPrefix)] <> tokenizeYamlBody afterList

    tokenizeYamlBody :: Text -> [(CodeTokenKind, Text)]
    tokenizeYamlBody body
        | Txt.isPrefixOf "#" body = [(TokComment, body)]
        | otherwise = case findYamlColon body of
            Just (keyPart, colonAndRest) ->
                let (colonPart, valPart) = Txt.splitAt 1 colonAndRest
                in  (TokKeyword, keyPart) : (TokPlain, colonPart) : tokenizeYamlValue valPart
            Nothing ->
                tokenizeYamlValue body

    findYamlColon :: Text -> Maybe (Text, Text)
    findYamlColon txt =
        let (k, r) = Txt.break (\ ch -> ch == ':' || ch == '#' || ch == '\n' || ch == '"' || ch == '\'') txt
        in  case Txt.uncons r of
                Just (':', afterColon)
                    | not (Txt.null k)
                        && (Txt.null afterColon || Txt.isPrefixOf " " afterColon || Txt.isPrefixOf "\t" afterColon || Txt.isPrefixOf "\n" afterColon || Txt.isPrefixOf "\r" afterColon) ->
                        Just (k, r)
                _ -> Nothing

    tokenizeYamlValue :: Text -> [(CodeTokenKind, Text)]
    tokenizeYamlValue val =
        let (ws, rest) = Txt.span (\ ch -> ch == ' ' || ch == '\t') val
            (core, nl) = splitTrailingNewline rest
            trimmed :: Text
            trimmed = Txt.toLower (Txt.strip core)
        in  (TokPlain, ws) : classifyYamlScalar core trimmed <> [(TokPlain, nl)]

    classifyYamlScalar :: Text -> Text -> [(CodeTokenKind, Text)]
    classifyYamlScalar core trimmed
        | Txt.null core = []
        | Txt.isPrefixOf "#" core = [(TokComment, core)]
        | Txt.isPrefixOf "\"" core || Txt.isPrefixOf "'" core = [(TokString, core)]
        | trimmed `Set.member` yamlBoolNullSet = [(TokNumber, core)]
        | isYamlNumber trimmed = [(TokNumber, core)]
        | otherwise = splitInlineHashComment core

    splitInlineHashComment :: Text -> [(CodeTokenKind, Text)]
    splitInlineHashComment txt =
        case Txt.breakOn " #" txt of
            (before, after)
                | Txt.null after -> [(TokPlain, txt)]
                | otherwise      -> [(TokPlain, before), (TokComment, after)]

    isYamlNumber :: Text -> Bool
    isYamlNumber t =
        let body :: Text
            body = fromMaybe t (Txt.stripPrefix "-" t)
        in  not (Txt.null body)
                && Txt.all (\ ch -> Char.isDigit ch || ch == '.' || ch == '_') body
                && Txt.any Char.isDigit body

yamlBoolNullSet :: Set Text
yamlBoolNullSet = Set.fromList ["true", "false", "null", "~", "yes", "no"]

-- ---------------------------------------------------------------------------
-- 3. HTML / XML / SVG トークナイザ
-- ---------------------------------------------------------------------------

tokenizeHtml :: Text -> [(CodeTokenKind, Text)]
tokenizeHtml = go
  where
    go :: Text -> [(CodeTokenKind, Text)]
    go remTxt
        | Txt.null remTxt = []
        | Txt.isPrefixOf "<!--" remTxt =
            let (commentTok, after) = takeUntilClose "-->" (Txt.drop 4 remTxt)
            in  (TokComment, "<!--" <> commentTok) : go after
        | Txt.isPrefixOf "<!" remTxt =
            let (metaTok, after) = takeUntilChar '>' remTxt
            in  (TokMeta, metaTok) : go after
        | Txt.isPrefixOf "<" remTxt =
            let (tagChunk, after) = scanHtmlTag remTxt
            in  tagChunk <> go after
        | otherwise =
            let (plain, after) = Txt.break (== '<') remTxt
            in  (TokPlain, plain) : go after

    scanHtmlTag :: Text -> ([(CodeTokenKind, Text)], Text)
    scanHtmlTag raw =
        let (openPart, rest1) =
                if Txt.isPrefixOf "</" raw
                    then (Txt.take 2 raw, Txt.drop 2 raw)
                    else (Txt.take 1 raw, Txt.drop 1 raw)
            (tagName, rest2) = Txt.span isHtmlNameChar rest1
        in  if Txt.null tagName
                then ([(TokPlain, openPart)], rest1)
                else
                    let (attrToks, afterTag) = scanHtmlAttrs rest2
                    in  ((TokPlain, openPart) : (TokKeyword, tagName) : attrToks, afterTag)

    scanHtmlAttrs :: Text -> ([(CodeTokenKind, Text)], Text)
    scanHtmlAttrs remTxt
        | Txt.null remTxt = ([], "")
        | Txt.isPrefixOf "/>" remTxt = ([(TokPlain, "/>")], Txt.drop 2 remTxt)
        | Txt.isPrefixOf ">" remTxt = ([(TokPlain, ">")], Txt.drop 1 remTxt)
        | otherwise = case Txt.uncons remTxt of
            Nothing -> ([], "")
            Just (ch, _)
                | Char.isSpace ch ->
                    let (ws, after) = Txt.span Char.isSpace remTxt
                        (more, endRest) = scanHtmlAttrs after
                    in  ((TokPlain, ws) : more, endRest)
                | ch == '"' || ch == '\'' ->
                    let (strTok, after) = takeQuotedString ch False remTxt
                        (more, endRest) = scanHtmlAttrs after
                    in  ((TokString, strTok) : more, endRest)
                | isHtmlNameStart ch ->
                    let (attrName, after) = Txt.span isHtmlNameChar remTxt
                        (more, endRest) = scanHtmlAttrs after
                    in  ((TokType, attrName) : more, endRest)
                | otherwise ->
                    let (one, after) = Txt.splitAt 1 remTxt
                        (more, endRest) = scanHtmlAttrs after
                    in  ((TokPlain, one) : more, endRest)

    isHtmlNameStart :: Char -> Bool
    isHtmlNameStart ch = isAsciiAlpha ch || ch == '_' || ch == ':'

    isHtmlNameChar :: Char -> Bool
    isHtmlNameChar ch = isAsciiAlphaNum ch || ch == '-' || ch == '_' || ch == ':' || ch == '.'

-- ---------------------------------------------------------------------------
-- 4. 汎用 O(N) プログラミング言語トークナイザ
-- ---------------------------------------------------------------------------

data LangSpec = LangSpec
    { lsLineComment      :: !(Maybe Text)
    , lsBlockComment     :: !(Maybe (Text, Text))
    , lsCaseInsensitive  :: !Bool
    , lsBacktickString   :: !Bool
    , lsBacktickEscapes  :: !Bool
    , lsSingleQuoteStr   :: !Bool
    , lsTripleQuoteStr   :: !Bool
    , lsHashMeta         :: !Bool
    , lsAtMeta           :: !Bool
    , lsShellVars        :: !Bool
    , lsCssRules         :: !Bool
    , lsHighlightUpperTy :: !Bool
    , lsKeywords         :: !(Set Text)
    , lsLiterals         :: !(Set Text)
    , lsBuiltinTypes     :: !(Set Text)
    }

langSpecFor :: HighlightLanguage -> LangSpec
langSpecFor LangJavaScript = LangSpec
    { lsLineComment      = Just "//"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = True
    , lsBacktickEscapes  = True
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = True
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = True
    , lsKeywords         = Set.fromList
        [ "async", "await", "break", "case", "catch", "class", "const", "continue"
        , "debugger", "default", "delete", "do", "else", "enum", "export", "extends"
        , "finally", "for", "from", "function", "if", "implements", "import", "in"
        , "instanceof", "interface", "let", "new", "of", "package", "private"
        , "protected", "public", "readonly", "return", "static", "super", "switch"
        , "this", "throw", "try", "type", "typeof", "var", "void", "while", "with", "yield"
        ]
    , lsLiterals         = Set.fromList ["true", "false", "null", "undefined", "NaN", "Infinity"]
    , lsBuiltinTypes     = Set.fromList ["string", "number", "boolean", "bigint", "symbol", "object", "unknown", "never", "any"]
    }
langSpecFor LangJson = LangSpec
    { lsLineComment      = Just "//"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = False
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = False
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = False
    , lsKeywords         = Set.empty
    , lsLiterals         = Set.fromList ["true", "false", "null"]
    , lsBuiltinTypes     = Set.empty
    }
langSpecFor LangCss = LangSpec
    { lsLineComment      = Nothing
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = True
    , lsShellVars        = False
    , lsCssRules         = True
    , lsHighlightUpperTy = False
    , lsKeywords         = Set.fromList ["important", "from", "to", "and", "not", "only", "or"]
    , lsLiterals         = Set.fromList ["none", "auto", "inherit", "initial", "unset", "block", "flex", "grid", "inline", "solid", "transparent"]
    , lsBuiltinTypes     = Set.empty
    }
langSpecFor LangPython = LangSpec
    { lsLineComment      = Just "#"
    , lsBlockComment     = Nothing
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = True
    , lsHashMeta         = False
    , lsAtMeta           = True
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = True
    , lsKeywords         = Set.fromList
        [ "and", "as", "assert", "async", "await", "break", "case", "class", "continue"
        , "def", "del", "elif", "else", "except", "finally", "for", "from", "global"
        , "if", "import", "in", "is", "lambda", "match", "nonlocal", "not", "or"
        , "pass", "raise", "return", "try", "while", "with", "yield"
        ]
    , lsLiterals         = Set.fromList ["True", "False", "None"]
    , lsBuiltinTypes     = Set.fromList ["int", "float", "str", "bool", "bytes", "list", "dict", "set", "tuple", "object", "self"]
    }
langSpecFor LangHaskell = LangSpec
    { lsLineComment      = Just "--"
    , lsBlockComment     = Just ("{-", "-}")
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = False
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = False
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = True
    , lsKeywords         = Set.fromList
        [ "case", "class", "data", "default", "deriving", "do", "else", "forall"
        , "foreign", "hiding", "if", "import", "in", "infix", "infixl", "infixr"
        , "instance", "let", "mdo", "module", "newtype", "of", "proc", "qualified"
        , "rec", "then", "type", "where"
        ]
    , lsLiterals         = Set.fromList ["True", "False", "Nothing", "Just", "Left", "Right"]
    , lsBuiltinTypes     = Set.empty
    }
langSpecFor LangShell = LangSpec
    { lsLineComment      = Just "#"
    , lsBlockComment     = Nothing
    , lsCaseInsensitive  = False
    , lsBacktickString   = True
    , lsBacktickEscapes  = True
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = False
    , lsShellVars        = True
    , lsCssRules         = False
    , lsHighlightUpperTy = False
    , lsKeywords         = Set.fromList
        [ "if", "then", "else", "elif", "fi", "for", "in", "do", "done", "while"
        , "until", "case", "esac", "function", "return", "exit", "export", "local"
        , "readonly", "unset", "set", "shift", "trap", "source", "echo", "printf", "cd"
        ]
    , lsLiterals         = Set.fromList ["true", "false"]
    , lsBuiltinTypes     = Set.empty
    }
langSpecFor LangSql = LangSpec
    { lsLineComment      = Just "--"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = True
    , lsBacktickString   = True
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = False
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = False
    , lsKeywords         = Set.fromList
        [ "select", "from", "where", "insert", "into", "values", "update", "set"
        , "delete", "create", "alter", "drop", "table", "index", "view", "trigger"
        , "join", "left", "right", "inner", "outer", "cross", "on", "as", "and", "or"
        , "not", "in", "is", "like", "glob", "match", "between", "exists", "case"
        , "when", "then", "else", "end", "order", "by", "group", "having", "limit"
        , "offset", "distinct", "union", "all", "begin", "immediate", "commit"
        , "rollback", "transaction", "pragma", "primary", "key", "foreign", "references"
        , "cascade", "default", "unique", "check", "constraint", "asc", "desc", "with"
        ]
    , lsLiterals         = Set.fromList ["null", "true", "false", "current_timestamp"]
    , lsBuiltinTypes     = Set.fromList ["integer", "int", "text", "blob", "real", "numeric", "boolean", "varchar", "timestamp"]
    }
langSpecFor LangRust = LangSpec
    { lsLineComment      = Just "//"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = False
    , lsTripleQuoteStr   = False
    , lsHashMeta         = True
    , lsAtMeta           = False
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = True
    , lsKeywords         = Set.fromList
        [ "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else"
        , "enum", "extern", "fn", "for", "if", "impl", "in", "let", "loop", "match"
        , "mod", "move", "mut", "pub", "ref", "return", "self", "static", "struct"
        , "super", "trait", "type", "unsafe", "use", "where", "while"
        ]
    , lsLiterals         = Set.fromList ["true", "false"]
    , lsBuiltinTypes     = Set.fromList ["i8", "i16", "i32", "i64", "i128", "isize", "u8", "u16", "u32", "u64", "u128", "usize", "f32", "f64", "bool", "char", "str"]
    }
langSpecFor LangGo = LangSpec
    { lsLineComment      = Just "//"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = True
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = False
    , lsAtMeta           = False
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = False
    , lsKeywords         = Set.fromList
        [ "break", "case", "chan", "const", "continue", "default", "defer", "else"
        , "fallthrough", "for", "func", "go", "goto", "if", "import", "interface"
        , "map", "package", "range", "return", "select", "struct", "switch", "type", "var"
        ]
    , lsLiterals         = Set.fromList ["true", "false", "nil", "iota"]
    , lsBuiltinTypes     = Set.fromList ["bool", "byte", "error", "float32", "float64", "int", "int8", "int16", "int32", "int64", "rune", "string", "uint", "uint8", "uint16", "uint32", "uint64", "uintptr", "any"]
    }
langSpecFor LangCLike = LangSpec
    { lsLineComment      = Just "//"
    , lsBlockComment     = Just ("/*", "*/")
    , lsCaseInsensitive  = False
    , lsBacktickString   = False
    , lsBacktickEscapes  = False
    , lsSingleQuoteStr   = True
    , lsTripleQuoteStr   = False
    , lsHashMeta         = True
    , lsAtMeta           = True
    , lsShellVars        = False
    , lsCssRules         = False
    , lsHighlightUpperTy = True
    , lsKeywords         = Set.fromList
        [ "auto", "break", "case", "catch", "class", "const", "constexpr", "continue"
        , "default", "delete", "do", "else", "enum", "explicit", "extern", "final"
        , "finally", "for", "goto", "if", "implements", "import", "inline", "interface"
        , "namespace", "new", "noexcept", "operator", "override", "package", "private"
        , "protected", "public", "return", "sizeof", "static", "struct", "super"
        , "switch", "template", "this", "throw", "throws", "try", "typedef", "typename"
        , "union", "using", "virtual", "volatile", "while"
        ]
    , lsLiterals         = Set.fromList ["true", "false", "null", "nullptr", "NULL"]
    , lsBuiltinTypes     = Set.fromList ["void", "bool", "boolean", "char", "short", "int", "long", "float", "double", "signed", "unsigned", "size_t", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int32_t", "int64_t"]
    }
langSpecFor LangDiff = langSpecFor LangJson
langSpecFor LangYaml = langSpecFor LangJson
langSpecFor LangHtml = langSpecFor LangJson

tokenizeGeneric :: LangSpec -> Text -> [(CodeTokenKind, Text)]
tokenizeGeneric spec = go
  where
    go :: Text -> [(CodeTokenKind, Text)]
    go remTxt
        | Txt.null remTxt = []
        | Just lc <- spec.lsLineComment
        , Txt.isPrefixOf lc remTxt =
            let (commentPart, after) = Txt.break (\ ch -> ch == '\n' || ch == '\r') remTxt
            in  (TokComment, commentPart) : go after
        | Just (bcOpen, bcClose) <- spec.lsBlockComment
        , Txt.isPrefixOf bcOpen remTxt =
            let (body, after) = takeUntilClose bcClose (Txt.drop (Txt.length bcOpen) remTxt)
            in  (TokComment, bcOpen <> body) : go after
        | spec.lsTripleQuoteStr
        , Txt.isPrefixOf "\"\"\"" remTxt =
            let (body, after) = takeUntilClose "\"\"\"" (Txt.drop 3 remTxt)
            in  (TokString, "\"\"\"" <> body) : go after
        | spec.lsTripleQuoteStr
        , Txt.isPrefixOf "'''" remTxt =
            let (body, after) = takeUntilClose "'''" (Txt.drop 3 remTxt)
            in  (TokString, "'''" <> body) : go after
        | Txt.isPrefixOf "\"" remTxt =
            let (strTok, after) = takeQuotedString '"' True remTxt
            in  (TokString, strTok) : go after
        | spec.lsSingleQuoteStr && Txt.isPrefixOf "'" remTxt =
            let (strTok, after) = takeQuotedString '\'' True remTxt
            in  (TokString, strTok) : go after
        | spec.lsBacktickString && Txt.isPrefixOf "`" remTxt =
            let (strTok, after) = takeQuotedString '`' spec.lsBacktickEscapes remTxt
            in  (TokString, strTok) : go after
        | otherwise = case Txt.uncons remTxt of
            Nothing -> []
            Just (ch, rest)
                | spec.lsHashMeta && ch == '#' ->
                    let (metaPart, after) = Txt.span (\ c -> c /= '\n' && c /= '\r') remTxt
                    in  (TokMeta, metaPart) : go after
                | spec.lsAtMeta && ch == '@' ->
                    let (ident, after) = Txt.span isCssOrIdentChar rest
                    in  if Txt.null ident
                            then (TokPlain, "@") : go rest
                            else (TokMeta, "@" <> ident) : go after
                | spec.lsShellVars && ch == '$' ->
                    let (varTok, after) = scanShellVar remTxt
                    in  (TokType, varTok) : go after
                | spec.lsCssRules && ch == '#' ->
                    let (hexPart, after) = Txt.span Char.isHexDigit rest
                    in  if Txt.length hexPart == 3 || Txt.length hexPart == 4 || Txt.length hexPart == 6 || Txt.length hexPart == 8
                            then (TokNumber, "#" <> hexPart) : go after
                            else (TokPlain, "#") : go rest
                | Char.isDigit ch ->
                    let (numTok, after) = scanNumber spec.lsCssRules remTxt
                    in  (TokNumber, numTok) : go after
                | isIdentStart ch ->
                    let (ident, after) =
                            if spec.lsCssRules
                                then Txt.span isCssOrIdentChar remTxt
                                else Txt.span isIdentChar remTxt
                        kind :: CodeTokenKind
                        kind = classifyIdent spec ident after
                    in  (kind, ident) : go after
                | otherwise ->
                    let (plain, after) = Txt.span (isPlainRunChar spec) rest
                    in  (TokPlain, Txt.cons ch plain) : go after

    classifyIdent :: LangSpec -> Text -> Text -> CodeTokenKind
    classifyIdent sp ident after
        | Set.member lookupKey sp.lsKeywords     = TokKeyword
        | Set.member lookupKey sp.lsLiterals     = TokNumber
        | Set.member lookupKey sp.lsBuiltinTypes = TokType
        | sp.lsCssRules && Txt.isPrefixOf ":" (Txt.stripStart after) = TokType
        | sp.lsHighlightUpperTy && startsAsciiUpper ident            = TokType
        | otherwise                                                  = TokPlain
      where
        lookupKey :: Text
        lookupKey = if sp.lsCaseInsensitive then Txt.toLower ident else ident

    startsAsciiUpper :: Text -> Bool
    startsAsciiUpper t = case Txt.uncons t of
        Just (c, _) -> Char.isAsciiUpper c
        Nothing     -> False

    isIdentStart :: Char -> Bool
    isIdentStart c = isAsciiAlpha c || c == '_'

    isIdentChar :: Char -> Bool
    isIdentChar c = isAsciiAlphaNum c || c == '_'

    isCssOrIdentChar :: Char -> Bool
    isCssOrIdentChar c = isAsciiAlphaNum c || c == '_' || c == '-'

    isPlainRunChar :: LangSpec -> Char -> Bool
    isPlainRunChar sp c =
        not (isIdentStart c)
            && not (Char.isDigit c)
            && c /= '"'
            && c /= '\''
            && c /= '`'
            && c /= '/'
            && c /= '-'
            && c /= '{'
            && c /= '#'
            && (not sp.lsAtMeta || c /= '@')
            && (not sp.lsShellVars || c /= '$')

scanNumber :: Bool -> Text -> (Text, Text)
scanNumber allowCssUnits raw =
    let (digits, rest1) = Txt.span isNumChar raw
    in  if allowCssUnits
            then
                let (unitPart, rest2) = Txt.span (\ c -> isAsciiAlpha c || c == '%') rest1
                in  (digits <> unitPart, rest2)
            else (digits, rest1)
  where
    isNumChar :: Char -> Bool
    isNumChar c = isAsciiAlphaNum c || c == '.' || c == '_'

scanShellVar :: Text -> (Text, Text)
scanShellVar raw =
    case Txt.stripPrefix "${" raw of
        Just inner ->
            let (body, after) = takeUntilChar '}' inner
            in  ("${" <> body, after)
        Nothing ->
            let (prefix, rest) = Txt.splitAt 1 raw
                (name, after) = Txt.span (\ c -> isAsciiAlphaNum c || c == '_' || c == '?' || c == '#' || c == '@' || c == '*') rest
            in  (prefix <> name, after)

takeQuotedString :: Char -> Bool -> Text -> (Text, Text)
takeQuotedString quoteCh allowEscape raw =
    case Txt.uncons raw of
        Nothing -> ("", "")
        Just (openCh, rest) ->
            let (inner, after) = go [] rest
            in  (Txt.cons openCh (Txt.concat (reverse inner)), after)
  where
    go :: [Text] -> Text -> ([Text], Text)
    go acc remTxt =
        let (chunk, rest) = Txt.break (\ c -> c == quoteCh || (allowEscape && c == '\\') || (quoteCh /= '`' && (c == '\n' || c == '\r'))) remTxt
            acc1 :: [Text]
            acc1 = if Txt.null chunk then acc else chunk : acc
        in  case Txt.uncons rest of
                Nothing -> (acc1, "")
                Just (c, afterC)
                    | c == quoteCh -> (Txt.singleton quoteCh : acc1, afterC)
                    | c == '\\' && allowEscape ->
                        case Txt.uncons afterC of
                            Nothing        -> ("\\" : acc1, "")
                            Just (esc, r2) -> go (Txt.pack ['\\', esc] : acc1) r2
                    | otherwise -> (acc1, rest)

takeUntilClose :: Text -> Text -> (Text, Text)
takeUntilClose closeDelim raw =
    let (before, after) = Txt.breakOn closeDelim raw
    in  if Txt.null after
            then (before, "")
            else (before <> closeDelim, Txt.drop (Txt.length closeDelim) after)

takeUntilChar :: Char -> Text -> (Text, Text)
takeUntilChar target raw =
    let (before, after) = Txt.break (== target) raw
    in  case Txt.uncons after of
            Nothing          -> (before, "")
            Just (c, restCh) -> (before <> Txt.singleton c, restCh)

isAsciiAlpha :: Char -> Bool
isAsciiAlpha c = Char.isAscii c && Char.isAlpha c

isAsciiAlphaNum :: Char -> Bool
isAsciiAlphaNum c = Char.isAscii c && Char.isAlphaNum c

splitLineWithNewline :: Text -> (Text, Text)
splitLineWithNewline raw =
    let (lineBody, rest) = Txt.break (== '\n') raw
    in  case Txt.uncons rest of
            Just ('\n', after) -> (lineBody <> "\n", after)
            _                  -> (lineBody, rest)

splitTrailingNewline :: Text -> (Text, Text)
splitTrailingNewline raw
    | Txt.isSuffixOf "\r\n" raw = (Txt.dropEnd 2 raw, "\r\n")
    | Txt.isSuffixOf "\n" raw   = (Txt.dropEnd 1 raw, "\n")
    | otherwise                 = (raw, "")
