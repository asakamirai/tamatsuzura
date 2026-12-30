{-# LANGUAGE OverloadedStrings #-}

-- | 共通ドメイン制約定数およびドメイン別に構造化されたバリデーションエラー型。
module TamaTsuzura.Common.Validation
    ( -- * ドメイン制約定数
      maxDocumentIdLength
    , maxDocumentTitleLength
    , maxDocumentBodyBytes
    , maxTagLength
    , maxTagsPerDocument
    , maxFolderPathLength
    , maxFolderDepth
    , maxSearchQueryLength
    , minListLimit
    , maxListLimit
    , defaultListLimit
    , maxListCursorLength
    , maxBatchDocumentIds
    , maxBatchFetchDocumentIds
    , maxBatchFetchResponseBytes
    , maxTemplateIdLength
    , maxTemplateNameLength
    , maxTemplateTitleLength
    , maxTemplateBodyBytes
    , maxTemplatesPerUser
    , maxUserIdLength
    , maxSessionIdLength
    , minUsernameLength
    , maxUsernameLength
    , maxDisplayNameLength
    , minPasswordLength
    , maxPasswordBytes
    , minCsrfTokenLength
    , maxCsrfTokenLength
    , maxRevisionIdLength
    , minRevisionNumber
    , maxRevisionNoteLength
    , maxSnapshotLabelLength
    , contentHashHexLength
    , minDiffContextLines
    , maxDiffContextLines
    , minPruneKeepLatest
    , maxPruneKeepLatest
    , minTrashRetentionDays
    , maxTrashRetentionDays
    , minShareTokenLength
    , maxShareTokenLength
    , minSharePasscodeLength
    , maxSharePasscodeBytes
      -- * ドメイン別バリデーションエラー型
    , DocumentValidationError(..)
    , QueryValidationError(..)
    , AuthValidationError(..)
    , RevisionValidationError(..)
    , TemplateValidationError(..)
    , ShareValidationError(..)
    , PreferencesValidationError(..)
    , ValidationError(..)
    , validationErrorField
    ) where

import           Data.Text                 (Text)
import qualified Data.Text                 as Txt
import           TamaTsuzura.Common.ToText (ToText(..))
import           TamaTsuzura.Common.Util   (showInt)

-- | 文書 ID の最大文字数 (UUID 36 文字や将来的なプレフィックス付き ID を収容する上限)。
maxDocumentIdLength :: Int
maxDocumentIdLength = 64

-- | 文書タイトルの最大文字数。
maxDocumentTitleLength :: Int
maxDocumentTitleLength = 255

-- | 文書本文の最大バイト数 (UTF-8 換算で 5 MiB)。
-- 想定規模である「1 文書あたり最大数 MB 程度」を境界値として強制する。
maxDocumentBodyBytes :: Int
maxDocumentBodyBytes = 5 * 1024 * 1024

-- | 単一タグの最大文字数。
maxTagLength :: Int
maxTagLength = 64

-- | 1 文書に付与できるタグの最大数。
maxTagsPerDocument :: Int
maxTagsPerDocument = 50

-- | 正規化済みフォルダパスの最大文字数。
maxFolderPathLength :: Int
maxFolderPathLength = 255

-- | フォルダ階層の最大ネスト深さ (セグメント数)。
maxFolderDepth :: Int
maxFolderDepth = 10

-- | 文書検索クエリ (@q@) の最大文字数。
maxSearchQueryLength :: Int
maxSearchQueryLength = 200

-- | 一覧取得件数上限 (@limit@) の最小値。
minListLimit :: Int
minListLimit = 1

-- | 一覧取得件数上限 (@limit@) の最大値。
maxListLimit :: Int
maxListLimit = 200

-- | 一覧取得件数上限 (@limit@) の既定値。
defaultListLimit :: Int
defaultListLimit = 50

-- | 不透明カーソル (@cursor@ / @next_cursor@) の最大文字数。
-- 255 文字の多バイト UTF-8 タイトルとメタデータを含む Base64URL JSON カーソルを安全に収容する上限。
maxListCursorLength :: Int
maxListCursorLength = 2048

-- | 文書一括操作 API (@POST /api/documents/batch@) で 1 リクエストに指定できる文書 ID の最大件数。
-- 共有ホスティング CGI のタイムアウト・SQLite バインド上限・32-bit Wasm メモリ制約を保護する。
maxBatchDocumentIds :: Int
maxBatchDocumentIds = 200

-- | 文書一括取得 API (@POST /api/documents/batch-fetch@) で 1 リクエストに指定できる文書 ID の最大件数。
maxBatchFetchDocumentIds :: Int
maxBatchFetchDocumentIds = 50

-- | 文書一括取得 API (@POST /api/documents/batch-fetch@) で 1 レスポンスに収める本文累積バイト上限 (8 MiB)。
-- 共有ホスティング CGI および 32-bit Wasm のピークメモリを安全に抑える。
maxBatchFetchResponseBytes :: Int
maxBatchFetchResponseBytes = 8 * 1024 * 1024

-- | 文書テンプレート ID の最大文字数。
maxTemplateIdLength :: Int
maxTemplateIdLength = 64

-- | 文書テンプレート名の最大文字数。
maxTemplateNameLength :: Int
maxTemplateNameLength = 100

-- | 文書テンプレートのタイトル雛形の最大文字数。
maxTemplateTitleLength :: Int
maxTemplateTitleLength = 255

-- | 文書テンプレートの本文雛形の最大 UTF-8 バイト数 (64 KiB)。
-- 100 件上限と組み合わせて CGI / 32-bit Wasm のメモリ使用量を安全に抑える。
maxTemplateBodyBytes :: Int
maxTemplateBodyBytes = 64 * 1024

-- | 1 ユーザーあたりの文書テンプレート登録上限件数。
maxTemplatesPerUser :: Int
maxTemplatesPerUser = 100

-- | ユーザー ID の最大文字数 (UUIDv4 36 文字や将来のプレフィックス付き ID を収容する上限)。
maxUserIdLength :: Int
maxUserIdLength = 64

-- | 公開用セッション ID の最大文字数 (UUIDv4 36 文字や将来のプレフィックス付き ID を収容する上限)。
maxSessionIdLength :: Int
maxSessionIdLength = 64

-- | ユーザー名の最小文字数。
minUsernameLength :: Int
minUsernameLength = 3

-- | ユーザー名の最大文字数。
maxUsernameLength :: Int
maxUsernameLength = 32

-- | 任意の表示名の最大文字数。
maxDisplayNameLength :: Int
maxDisplayNameLength = 64

-- | 新規登録時に要求するパスワードの最小文字数。
minPasswordLength :: Int
minPasswordLength = 8

-- | パスワードの最大 UTF-8 バイト長 (Argon2id 計算による DoS を防ぐための上限)。
maxPasswordBytes :: Int
maxPasswordBytes = 128

-- | CSRF トークンの最小文字数 (256 bit エントロピーの Base64URL 等を保証)。
minCsrfTokenLength :: Int
minCsrfTokenLength = 32

-- | CSRF トークンの最大文字数。
maxCsrfTokenLength :: Int
maxCsrfTokenLength = 128

-- | リビジョン ID の最大文字数 (UUIDv4 36 文字や将来のプレフィックス付き ID を収容する上限)。
maxRevisionIdLength :: Int
maxRevisionIdLength = 64

-- | リビジョン番号の最小値 (1 始まりの単調増加連番)。
minRevisionNumber :: Int
minRevisionNumber = 1

-- | リビジョンメモ (@note@ / @revision_note@) の最大文字数。
maxRevisionNoteLength :: Int
maxRevisionNoteLength = 500

-- | 名前付きスナップショットラベル (@snapshot_label@) の最大文字数。
maxSnapshotLabelLength :: Int
maxSnapshotLabelLength = 80

-- | リビジョン比較 API (@context@ クエリ) の最小コンテキスト行数 (0 で変更行のみ)。
minDiffContextLines :: Int
minDiffContextLines = 0

-- | リビジョン比較 API (@context@ クエリ) の最大コンテキスト行数。
-- モバイル・共有ホスティング CGI での過剰なレスポンス膨張を防ぐ上限。
maxDiffContextLines :: Int
maxDiffContextLines = 50

-- | 過去リビジョン削除 API (@keep_latest@) で残存させる最新リビジョン件数の下限 (1 = 最新版のみ残す)。
minPruneKeepLatest :: Int
minPruneKeepLatest = 1

-- | 過去リビジョン削除 API (@keep_latest@) で残存させる最新リビジョン件数の上限。
maxPruneKeepLatest :: Int
maxPruneKeepLatest = 1000000

-- | コンテンツハッシュ (SHA-256 小文字 16 進表現) の固定文字数。
contentHashHexLength :: Int
contentHashHexLength = 64

-- | ゴミ箱自動期限削除の保持日数の最小値 (1 日)。
minTrashRetentionDays :: Int
minTrashRetentionDays = 1

-- | ゴミ箱自動期限削除の保持日数の最大値 (3650 日 = 約 10 年)。
maxTrashRetentionDays :: Int
maxTrashRetentionDays = 3650

-- | 公開共有トークンの最小文字数 (256 bit エントロピーの Base64URL 等を保証)。
minShareTokenLength :: Int
minShareTokenLength = 32

-- | 公開共有トークンの最大文字数。
maxShareTokenLength :: Int
maxShareTokenLength = 128

-- | 公開共有リンクに任意設定するパスコードの最小文字数。
minSharePasscodeLength :: Int
minSharePasscodeLength = 4

-- | 公開共有リンクパスコードの最大 UTF-8 バイト長 (Argon2id 計算による DoS 防止上限)。
maxSharePasscodeBytes :: Int
maxSharePasscodeBytes = 128

-- | 文書エンティティ (ID・タイトル・本文・フォーマット・タグ・フォルダ) に関する検証失敗理由。
data DocumentValidationError
    = EmptyDocumentId
      -- ^ 文書 ID が空文字列である
    | DocumentIdTooLong !Int !Int
      -- ^ 文書 ID が上限文字数を超えている (実際値, 上限)
    | InvalidDocumentIdChar !Text
      -- ^ 文書 ID に URL セーフな ASCII 英数字・ハイフン・アンダースコア以外の文字が含まれている
    | TitleTooLong !Int !Int
      -- ^ タイトルが上限文字数を超えている (実際値, 上限)
    | TitleContainsControlChar
      -- ^ タイトルに改行・タブ・NUL などの制御文字が含まれている
    | BodyTooLarge !Int !Int
      -- ^ 本文の UTF-8 バイト長が上限を超えている (実際値, 上限)
    | InvalidDocumentFormat !Text
      -- ^ 未知の文書フォーマット識別子が指定された
    | EmptyTag
      -- ^ 前後空白除去後のタグ文字列が空である
    | TagTooLong !Int !Int
      -- ^ タグが上限文字数を超えている (実際値, 上限)
    | TagContainsControlChar !Text
      -- ^ タグに制御文字が含まれている
    | TooManyTags !Int !Int
      -- ^ 1 文書あたりのタグ数上限を超えている (実際値, 上限)
    | EmptyFolderPath
      -- ^ フォルダパスが空またはスラッシュのみである (ルートは 'Nothing' で表現する)
    | FolderPathTooLong !Int !Int
      -- ^ フォルダパスが上限文字数を超えている (実際値, 上限)
    | FolderPathTooDeep !Int !Int
      -- ^ フォルダ階層の深さが上限を超えている (実際値, 上限)
    | InvalidFolderPathSegment !Text
      -- ^ フォルダパスに禁止文字 (制御文字・バックスラッシュ) や不正セグメント (空・"."・".."・前後空白) が含まれている
    deriving (Eq)

instance ToText DocumentValidationError where
    toText EmptyDocumentId =
        "Document ID must not be empty"
    toText (DocumentIdTooLong actual limit) =
        "Document ID length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidDocumentIdChar raw) =
        "Document ID contains invalid characters: " <> raw
    toText (TitleTooLong actual limit) =
        "Document title length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText TitleContainsControlChar =
        "Document title must not contain control characters"
    toText (BodyTooLarge actual limit) =
        "Document body size " <> showInt actual <> " bytes exceeds maximum " <> showInt limit <> " bytes"
    toText (InvalidDocumentFormat raw) =
        "Invalid document format: " <> raw <> " (expected \"markdown\" or \"plain_text\")"
    toText EmptyTag =
        "Tag must not be empty"
    toText (TagTooLong actual limit) =
        "Tag length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (TagContainsControlChar raw) =
        "Tag must not contain control characters: " <> raw
    toText (TooManyTags actual limit) =
        "Tag count " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText EmptyFolderPath =
        "Folder path must not be empty (use null for root)"
    toText (FolderPathTooLong actual limit) =
        "Folder path length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (FolderPathTooDeep actual limit) =
        "Folder depth " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidFolderPathSegment raw) =
        "Invalid folder path: " <> raw

instance Show DocumentValidationError where
    show = Txt.unpack . toText

-- | 文書一覧クエリ・一括整理・フォルダ／タグリネームに関する検証失敗理由。
data QueryValidationError
    = InvalidDocumentStatusFilter !Text
      -- ^ 未知のステータスフィルタ識別子が指定された
    | InvalidDocumentSortOrder !Text
      -- ^ 未知のソート順識別子が指定された
    | InvalidTagFilterMode !Text
      -- ^ 未知の複数タグ結合モード識別子 (@and@ / @or@ 以外) が指定された
    | SearchQueryTooLong !Int !Int
      -- ^ 検索クエリが上限文字数を超えている (実際値, 上限)
    | SearchQueryContainsControlChar
      -- ^ 検索クエリに制御文字が含まれている
    | ListLimitOutOfRange !Int !Int !Int
      -- ^ 一覧取得件数上限が許容範囲外である (実際値, 下限, 上限)
    | NegativeListOffset !Int
      -- ^ 一覧取得オフセットが負数である
    | InvalidListCursor !Text
      -- ^ 一覧取得カーソル (@cursor@) の書式・バージョン・ソート順または対象文書が不正である
    | CursorAndOffsetConflict
      -- ^ 一覧取得で @cursor@ と @offset@ が同時指定された
    | EmptyBatchDocuments
      -- ^ 文書一括操作の対象文書 ID リストが空である
    | TooManyBatchDocuments !Int !Int
      -- ^ 文書一括操作の対象文書 ID 件数が上限を超えている (実際値, 上限)
    | EmptyBatchTags
      -- ^ 文書一括タグ操作の対象タグ集合が空である
    | InvalidBatchAction !Text
      -- ^ 未知の文書一括操作アクション名が指定された
    | MissingBatchField !Text !Text
      -- ^ 指定された一括操作アクションに必要なフィールドが欠落している (フィールド名, アクション名)
    | FolderRenameSamePath !Text
      -- ^ フォルダリネームの変更前と変更後が同一パスである
    | FolderRenameIntoDescendant !Text !Text
      -- ^ フォルダを自身の配下 (子孫パス) へリネームしようとした (変更前, 変更後)
    | InvalidFolderDeleteMode !Text
      -- ^ 未知のフォルダ削除モードが指定された
    | TagRenameSameName !Text
      -- ^ タグリネームの変更前と変更後が同一タグ名である
    | EmptyBootstrapInclude
      -- ^ @GET /api/workspace/bootstrap@ の @include@ クエリが空である
    | InvalidBootstrapInclude !Text
      -- ^ @GET /api/workspace/bootstrap@ の @include@ に未知のセクション名が指定された
    deriving (Eq)

instance ToText QueryValidationError where
    toText (InvalidDocumentStatusFilter raw) =
        "Invalid status filter: " <> raw <> " (expected \"active\", \"trashed\", or \"all\")"
    toText (InvalidDocumentSortOrder raw) =
        "Invalid sort order: " <> raw <> " (expected \"updated_desc\", \"updated_asc\", \"created_desc\", \"created_asc\", \"title_asc\", \"title_desc\", \"deleted_desc\", or \"deleted_asc\")"
    toText (InvalidTagFilterMode raw) =
        "Invalid tag filter mode: " <> raw <> " (expected \"and\" or \"or\")"
    toText (SearchQueryTooLong actual limit) =
        "Search query length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText SearchQueryContainsControlChar =
        "Search query must not contain control characters"
    toText (ListLimitOutOfRange actual low high) =
        "List limit " <> showInt actual <> " is out of range (" <> showInt low <> ".." <> showInt high <> ")"
    toText (NegativeListOffset actual) =
        "List offset must be non-negative, got " <> showInt actual
    toText (InvalidListCursor detail) =
        "Invalid pagination cursor: " <> detail
    toText CursorAndOffsetConflict =
        "Cannot specify both cursor and offset"
    toText EmptyBatchDocuments =
        "Batch document_ids must not be empty"
    toText (TooManyBatchDocuments actual limit) =
        "Batch document_ids count " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText EmptyBatchTags =
        "Batch tags must not be empty"
    toText (InvalidBatchAction raw) =
        "Invalid batch action: " <> raw
    toText (MissingBatchField fld act) =
        "Missing required field \"" <> fld <> "\" for batch action \"" <> act <> "\""
    toText (FolderRenameSamePath path) =
        "Folder rename source and destination are identical: " <> path
    toText (FolderRenameIntoDescendant src dst) =
        "Cannot rename folder \"" <> src <> "\" into its own descendant \"" <> dst <> "\""
    toText (InvalidFolderDeleteMode raw) =
        "Invalid folder delete mode: " <> raw <> " (expected \"move_to_root\" or \"trash_documents\")"
    toText (TagRenameSameName name) =
        "Tag rename source and destination are identical: " <> name
    toText EmptyBootstrapInclude =
        "Bootstrap include parameter must specify at least one section"
    toText (InvalidBootstrapInclude raw) =
        "Invalid bootstrap include section: " <> raw <> " (expected documents, tags, folders, templates, preferences, cursors, or storage_usage)"

instance Show QueryValidationError where
    show = Txt.unpack . toText

-- | 認証・ユーザーアカウント・セッション・ゴミ箱保持設定に関する検証失敗理由。
data AuthValidationError
    = EmptyUserId
      -- ^ ユーザー ID が空文字列である
    | UserIdTooLong !Int !Int
      -- ^ ユーザー ID が上限文字数を超えている (実際値, 上限)
    | InvalidUserIdChar !Text
      -- ^ ユーザー ID に URL セーフな ASCII 英数字・ハイフン・アンダースコア以外の文字が含まれている
    | EmptySessionId
      -- ^ セッション ID が空文字列である
    | SessionIdTooLong !Int !Int
      -- ^ セッション ID が上限文字数を超えている (実際値, 上限)
    | InvalidSessionIdChar !Text
      -- ^ セッション ID に URL セーフな ASCII 英数字・ハイフン・アンダースコア以外の文字が含まれている
    | UsernameTooShort !Int !Int
      -- ^ ユーザー名が下限文字数未満である (実際値, 下限)
    | UsernameTooLong !Int !Int
      -- ^ ユーザー名が上限文字数を超えている (実際値, 上限)
    | InvalidUsernameFormat !Text
      -- ^ ユーザー名が許可書式 (ASCII 英数字で始まり英数字・ハイフン・アンダースコアのみ) に違反している
    | EmptyDisplayName
      -- ^ 前後空白除去後の表示名が空である (未設定は 'Nothing' で表現する)
    | DisplayNameTooLong !Int !Int
      -- ^ 表示名が上限文字数を超えている (実際値, 上限)
    | DisplayNameContainsControlChar
      -- ^ 表示名に制御文字が含まれている
    | EmptyPassword
      -- ^ パスワードが空文字列である
    | PasswordTooShort !Int !Int
      -- ^ パスワードが下限文字数未満である (実際値, 下限)
    | PasswordTooLong !Int !Int
      -- ^ パスワードの UTF-8 バイト長が上限を超えている (実際値, 上限)
    | PasswordContainsNullChar
      -- ^ パスワードに NUL 文字が含まれている
    | InvalidCsrfToken
      -- ^ CSRF トークンの書式または長さが不正である
    | TrashRetentionDaysOutOfRange !Int !Int !Int
      -- ^ ゴミ箱の自動期限削除保持日数が許容範囲外である (実際値, 下限, 上限)
    deriving (Eq)

instance ToText AuthValidationError where
    toText EmptyUserId =
        "User ID must not be empty"
    toText (UserIdTooLong actual limit) =
        "User ID length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidUserIdChar raw) =
        "User ID contains invalid characters: " <> raw
    toText EmptySessionId =
        "Session ID must not be empty"
    toText (SessionIdTooLong actual limit) =
        "Session ID length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidSessionIdChar raw) =
        "Session ID contains invalid characters: " <> raw
    toText (UsernameTooShort actual minLen) =
        "Username length " <> showInt actual <> " is shorter than minimum " <> showInt minLen
    toText (UsernameTooLong actual maxLen) =
        "Username length " <> showInt actual <> " exceeds maximum " <> showInt maxLen
    toText (InvalidUsernameFormat raw) =
        "Invalid username format: " <> raw <> " (must start with ASCII letter/digit and use only ASCII letters, digits, '_', or '-')"
    toText EmptyDisplayName =
        "Display name must not be empty (use null when unset)"
    toText (DisplayNameTooLong actual limit) =
        "Display name length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText DisplayNameContainsControlChar =
        "Display name must not contain control characters"
    toText EmptyPassword =
        "Password must not be empty"
    toText (PasswordTooShort actual minLen) =
        "Password length " <> showInt actual <> " is shorter than minimum " <> showInt minLen
    toText (PasswordTooLong actual maxBytes) =
        "Password byte length " <> showInt actual <> " exceeds maximum " <> showInt maxBytes <> " bytes"
    toText PasswordContainsNullChar =
        "Password must not contain NUL characters"
    toText InvalidCsrfToken =
        "CSRF token is malformed"
    toText (TrashRetentionDaysOutOfRange actual low high) =
        "Trash retention days " <> showInt actual <> " is out of range (" <> showInt low <> ".." <> showInt high <> ")"

instance Show AuthValidationError where
    show = Txt.unpack . toText

-- | リビジョン履歴・スナップショットラベル・ハッシュに関する検証失敗理由。
data RevisionValidationError
    = EmptyRevisionId
      -- ^ リビジョン ID が空文字列である
    | RevisionIdTooLong !Int !Int
      -- ^ リビジョン ID が上限文字数を超えている (実際値, 上限)
    | InvalidRevisionIdChar !Text
      -- ^ リビジョン ID に URL セーフな ASCII 英数字・ハイフン・アンダースコア以外の文字が含まれている
    | InvalidRevisionNumber !Int
      -- ^ リビジョン番号が 1 未満である (実際値)
    | EmptyRevisionNote
      -- ^ 前後空白除去後のリビジョンメモが空である (未設定は 'Nothing' で表現する)
    | RevisionNoteTooLong !Int !Int
      -- ^ リビジョンメモが上限文字数を超えている (実際値, 上限)
    | RevisionNoteContainsControlChar
      -- ^ リビジョンメモに改行・タブ・NUL などの制御文字が含まれている
    | EmptySnapshotLabel
      -- ^ 前後空白除去後の名前付きスナップショットラベルが空である (未設定は 'Nothing' で表現する)
    | SnapshotLabelTooLong !Int !Int
      -- ^ 名前付きスナップショットラベルが上限文字数を超えている (実際値, 上限)
    | SnapshotLabelContainsControlChar
      -- ^ 名前付きスナップショットラベルに改行・タブ・NUL などの制御文字が含まれている
    | InvalidContentHash !Text
      -- ^ コンテンツハッシュが 64 文字の小文字 16 進文字列 (SHA-256) ではない
    | PruneRevisionsMissingTarget
      -- ^ 過去リビジョン削除で @keep_latest@ と @before_revision@ のどちらも指定されていない
    | PruneRevisionsConflictingTarget
      -- ^ 過去リビジョン削除で @keep_latest@ と @before_revision@ が同時指定された
    | InvalidPruneKeepLatest !Int !Int !Int
      -- ^ @keep_latest@ が許容範囲外である (実際値, 下限, 上限)
    deriving (Eq)

instance ToText RevisionValidationError where
    toText EmptyRevisionId =
        "Revision ID must not be empty"
    toText (RevisionIdTooLong actual limit) =
        "Revision ID length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidRevisionIdChar raw) =
        "Revision ID contains invalid characters: " <> raw
    toText (InvalidRevisionNumber actual) =
        "Revision number must be at least " <> showInt minRevisionNumber <> ", got " <> showInt actual
    toText EmptyRevisionNote =
        "Revision note must not be empty (use null when unset)"
    toText (RevisionNoteTooLong actual limit) =
        "Revision note length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText RevisionNoteContainsControlChar =
        "Revision note must not contain control characters"
    toText EmptySnapshotLabel =
        "Snapshot label must not be empty (use null when unset)"
    toText (SnapshotLabelTooLong actual limit) =
        "Snapshot label length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText SnapshotLabelContainsControlChar =
        "Snapshot label must not contain control characters"
    toText (InvalidContentHash raw) =
        "Content hash must be a " <> showInt contentHashHexLength <> "-character lowercase hexadecimal SHA-256 digest: " <> raw
    toText PruneRevisionsMissingTarget =
        "Specify either keep_latest or before_revision"
    toText PruneRevisionsConflictingTarget =
        "Cannot specify both keep_latest and before_revision"
    toText (InvalidPruneKeepLatest actual low high) =
        "keep_latest " <> showInt actual <> " is out of range (" <> showInt low <> ".." <> showInt high <> ")"

instance Show RevisionValidationError where
    show = Txt.unpack . toText

-- | 文書テンプレートに関する検証失敗理由。
data TemplateValidationError
    = EmptyTemplateId
      -- ^ テンプレート ID が空文字列である
    | TemplateIdTooLong !Int !Int
      -- ^ テンプレート ID が上限文字数を超えている (実際値, 上限)
    | InvalidTemplateIdChar !Text
      -- ^ テンプレート ID に URL セーフな ASCII 英数字・ハイフン・アンダースコア以外が含まれている
    | EmptyTemplateName
      -- ^ テンプレート名が空文字列または空白のみである
    | TemplateNameTooLong !Int !Int
      -- ^ テンプレート名が上限文字数を超えている (実際値, 上限)
    | TemplateNameContainsControlChar
      -- ^ テンプレート名に制御文字が含まれている
    | TemplateTitleTooLong !Int !Int
      -- ^ テンプレートのタイトル雛形が上限文字数を超えている (実際値, 上限)
    | TemplateTitleContainsControlChar
      -- ^ テンプレートのタイトル雛形に制御文字が含まれている
    | TemplateBodyTooLarge !Int !Int
      -- ^ テンプレートの本文雛形が上限バイト数を超えている (実際値, 上限)
    deriving (Eq)

instance ToText TemplateValidationError where
    toText EmptyTemplateId =
        "Template ID must not be empty"
    toText (TemplateIdTooLong actual limit) =
        "Template ID length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText (InvalidTemplateIdChar raw) =
        "Template ID contains invalid characters: " <> raw
    toText EmptyTemplateName =
        "Template name must not be empty"
    toText (TemplateNameTooLong actual limit) =
        "Template name length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText TemplateNameContainsControlChar =
        "Template name must not contain control characters"
    toText (TemplateTitleTooLong actual limit) =
        "Template title pattern length " <> showInt actual <> " exceeds maximum " <> showInt limit
    toText TemplateTitleContainsControlChar =
        "Template title pattern must not contain control characters"
    toText (TemplateBodyTooLarge actual limit) =
        "Template body size " <> showInt actual <> " bytes exceeds maximum " <> showInt limit <> " bytes"

instance Show TemplateValidationError where
    show = Txt.unpack . toText

-- | 公開共有リンク・パスコードに関する検証失敗理由。
data ShareValidationError
    = EmptyShareToken
      -- ^ 公開共有トークンが空文字列である
    | ShareTokenTooShort !Int !Int
      -- ^ 公開共有トークンが下限文字数未満である (実際値, 下限)
    | ShareTokenTooLong !Int !Int
      -- ^ 公開共有トークンが上限文字数を超えている (実際値, 上限)
    | InvalidShareTokenChar !Text
      -- ^ 公開共有トークンに URL セーフな ASCII 英数字・ハイフン・アンダースコア以外の文字が含まれている
    | EmptySharePasscode
      -- ^ 公開共有パスコードが空文字列である
    | SharePasscodeTooShort !Int !Int
      -- ^ 公開共有パスコードが下限文字数未満である (実際値, 下限)
    | SharePasscodeTooLong !Int !Int
      -- ^ 公開共有パスコードの UTF-8 バイト長が上限を超えている (実際値, 上限)
    | SharePasscodeContainsNullChar
      -- ^ 公開共有パスコードに NUL 文字が含まれている
    | ShareExpiryInPast
      -- ^ 公開共有リンクの有効期限が現在時刻以前である
    | SharePasscodeClearConflict
      -- ^ @passcode@ と @clear_passcode=true@ が同時指定された
    deriving (Eq)

instance ToText ShareValidationError where
    toText EmptyShareToken =
        "Share token must not be empty"
    toText (ShareTokenTooShort actual minLen) =
        "Share token length " <> showInt actual <> " is shorter than minimum " <> showInt minLen
    toText (ShareTokenTooLong actual maxLen) =
        "Share token length " <> showInt actual <> " exceeds maximum " <> showInt maxLen
    toText (InvalidShareTokenChar raw) =
        "Share token contains invalid characters: " <> raw
    toText EmptySharePasscode =
        "Share passcode must not be empty"
    toText (SharePasscodeTooShort actual minLen) =
        "Share passcode length " <> showInt actual <> " is shorter than minimum " <> showInt minLen
    toText (SharePasscodeTooLong actual maxBytes) =
        "Share passcode byte length " <> showInt actual <> " exceeds maximum " <> showInt maxBytes <> " bytes"
    toText SharePasscodeContainsNullChar =
        "Share passcode must not contain NUL characters"
    toText ShareExpiryInPast =
        "Share expiration timestamp must be in the future"
    toText SharePasscodeClearConflict =
        "Cannot specify both passcode and clear_passcode=true"

instance Show ShareValidationError where
    show = Txt.unpack . toText

-- | ユーザー設定・カーソル同期に関する検証失敗理由。
data PreferencesValidationError
    = PreferencesPayloadTooLarge !Int !Int
      -- ^ 正規化済み設定 JSON がバイト数上限を超えている (実際値, 上限)
    | PreferencesFieldInvalid !Text !Text
      -- ^ フィールド別設定検証エラー (API フィールド名, 詳細理由)
    deriving (Eq)

instance ToText PreferencesValidationError where
    toText (PreferencesPayloadTooLarge actual limit) =
        "Preferences payload size " <> showInt actual <> " bytes exceeds maximum " <> showInt limit <> " bytes"
    toText (PreferencesFieldInvalid _ detail) =
        detail

instance Show PreferencesValidationError where
    show = Txt.unpack . toText

-- | 共通ドメイン型および API 入力パラメータの検証失敗理由。
-- ドメイン別サブ ADT へ構造化することで、見通しとパターン網羅性検査を両立する。
data ValidationError
    = DocumentValError !DocumentValidationError
      -- ^ 文書エンティティ検証エラー
    | QueryValError !QueryValidationError
      -- ^ 一覧クエリ・整理操作検証エラー
    | AuthValError !AuthValidationError
      -- ^ 認証・アカウント・ゴミ箱保持期間検証エラー
    | RevisionValError !RevisionValidationError
      -- ^ リビジョン履歴検証エラー
    | TemplateValError !TemplateValidationError
      -- ^ 文書テンプレート検証エラー
    | ShareValError !ShareValidationError
      -- ^ 公開共有リンク検証エラー
    | PreferencesValError !PreferencesValidationError
      -- ^ ユーザー設定・カーソル同期検証エラー
    deriving (Eq)

instance ToText ValidationError where
    toText (DocumentValError e)    = toText e
    toText (QueryValError e)       = toText e
    toText (AuthValError e)        = toText e
    toText (RevisionValError e)    = toText e
    toText (TemplateValError e)    = toText e
    toText (ShareValError e)       = toText e
    toText (PreferencesValError e) = toText e

instance Show ValidationError where
    show = Txt.unpack . toText

-- | バリデーションエラーに対応する API フィールド名・クエリパラメータ名を返す。
-- タグ系エラーはリクエストボディの複数形フィールド名 @"tags"@ を返すため、
-- 単数形クエリパラメータ (@GET /api/documents?tag=...@) の検証時に利用する場合は
-- 呼び出し側で @field@ を @"tag"@ へ上書きすること。
validationErrorField :: ValidationError -> Text
validationErrorField (DocumentValError e)    = documentErrorField e
validationErrorField (QueryValError e)       = queryErrorField e
validationErrorField (AuthValError e)        = authErrorField e
validationErrorField (RevisionValError e)    = revisionErrorField e
validationErrorField (TemplateValError e)    = templateErrorField e
validationErrorField (ShareValError e)       = shareErrorField e
validationErrorField (PreferencesValError e) = preferencesErrorField e

documentErrorField :: DocumentValidationError -> Text
documentErrorField EmptyDocumentId            = "id"
documentErrorField DocumentIdTooLong{}        = "id"
documentErrorField InvalidDocumentIdChar{}    = "id"
documentErrorField TitleTooLong{}             = "title"
documentErrorField TitleContainsControlChar   = "title"
documentErrorField BodyTooLarge{}             = "body"
documentErrorField InvalidDocumentFormat{}    = "format"
documentErrorField EmptyTag                   = "tags"
documentErrorField TagTooLong{}               = "tags"
documentErrorField TagContainsControlChar{}   = "tags"
documentErrorField TooManyTags{}              = "tags"
documentErrorField EmptyFolderPath            = "folder"
documentErrorField FolderPathTooLong{}        = "folder"
documentErrorField FolderPathTooDeep{}        = "folder"
documentErrorField InvalidFolderPathSegment{} = "folder"

queryErrorField :: QueryValidationError -> Text
queryErrorField InvalidDocumentStatusFilter{} = "status"
queryErrorField InvalidDocumentSortOrder{}    = "sort"
queryErrorField InvalidTagFilterMode{}        = "tag_mode"
queryErrorField SearchQueryTooLong{}          = "q"
queryErrorField SearchQueryContainsControlChar = "q"
queryErrorField ListLimitOutOfRange{}         = "limit"
queryErrorField NegativeListOffset{}          = "offset"
queryErrorField InvalidListCursor{}           = "cursor"
queryErrorField CursorAndOffsetConflict       = "cursor"
queryErrorField EmptyBatchDocuments           = "document_ids"
queryErrorField TooManyBatchDocuments{}       = "document_ids"
queryErrorField EmptyBatchTags                = "tags"
queryErrorField InvalidBatchAction{}          = "action"
queryErrorField (MissingBatchField fld _)     = fld
queryErrorField FolderRenameSamePath{}        = "to_folder"
queryErrorField FolderRenameIntoDescendant{}  = "to_folder"
queryErrorField InvalidFolderDeleteMode{}     = "mode"
queryErrorField TagRenameSameName{}           = "to_tag"
queryErrorField EmptyBootstrapInclude         = "include"
queryErrorField InvalidBootstrapInclude{}     = "include"

authErrorField :: AuthValidationError -> Text
authErrorField EmptyUserId                    = "user_id"
authErrorField UserIdTooLong{}                = "user_id"
authErrorField InvalidUserIdChar{}            = "user_id"
authErrorField EmptySessionId                 = "session_id"
authErrorField SessionIdTooLong{}             = "session_id"
authErrorField InvalidSessionIdChar{}         = "session_id"
authErrorField UsernameTooShort{}             = "username"
authErrorField UsernameTooLong{}              = "username"
authErrorField InvalidUsernameFormat{}        = "username"
authErrorField EmptyDisplayName               = "display_name"
authErrorField DisplayNameTooLong{}           = "display_name"
authErrorField DisplayNameContainsControlChar = "display_name"
authErrorField EmptyPassword                  = "password"
authErrorField PasswordTooShort{}             = "password"
authErrorField PasswordTooLong{}              = "password"
authErrorField PasswordContainsNullChar       = "password"
authErrorField InvalidCsrfToken               = "csrf_token"
authErrorField TrashRetentionDaysOutOfRange{} = "trash_retention_days"

revisionErrorField :: RevisionValidationError -> Text
revisionErrorField EmptyRevisionId                  = "revision_id"
revisionErrorField RevisionIdTooLong{}              = "revision_id"
revisionErrorField InvalidRevisionIdChar{}          = "revision_id"
revisionErrorField InvalidRevisionNumber{}          = "revision"
revisionErrorField EmptyRevisionNote                = "revision_note"
revisionErrorField RevisionNoteTooLong{}            = "revision_note"
revisionErrorField RevisionNoteContainsControlChar  = "revision_note"
revisionErrorField EmptySnapshotLabel               = "snapshot_label"
revisionErrorField SnapshotLabelTooLong{}           = "snapshot_label"
revisionErrorField SnapshotLabelContainsControlChar = "snapshot_label"
revisionErrorField InvalidContentHash{}             = "content_hash"
revisionErrorField PruneRevisionsMissingTarget      = "keep_latest"
revisionErrorField PruneRevisionsConflictingTarget  = "keep_latest"
revisionErrorField InvalidPruneKeepLatest{}         = "keep_latest"

templateErrorField :: TemplateValidationError -> Text
templateErrorField EmptyTemplateId                  = "id"
templateErrorField TemplateIdTooLong{}              = "id"
templateErrorField InvalidTemplateIdChar{}          = "id"
templateErrorField EmptyTemplateName                = "name"
templateErrorField TemplateNameTooLong{}            = "name"
templateErrorField TemplateNameContainsControlChar  = "name"
templateErrorField TemplateTitleTooLong{}           = "title_template"
templateErrorField TemplateTitleContainsControlChar = "title_template"
templateErrorField TemplateBodyTooLarge{}           = "body_template"

shareErrorField :: ShareValidationError -> Text
shareErrorField EmptyShareToken               = "token"
shareErrorField ShareTokenTooShort{}          = "token"
shareErrorField ShareTokenTooLong{}           = "token"
shareErrorField InvalidShareTokenChar{}       = "token"
shareErrorField EmptySharePasscode            = "passcode"
shareErrorField SharePasscodeTooShort{}       = "passcode"
shareErrorField SharePasscodeTooLong{}        = "passcode"
shareErrorField SharePasscodeContainsNullChar = "passcode"
shareErrorField ShareExpiryInPast             = "expires_at"
shareErrorField SharePasscodeClearConflict    = "clear_passcode"

preferencesErrorField :: PreferencesValidationError -> Text
preferencesErrorField PreferencesPayloadTooLarge{}     = "preferences"
preferencesErrorField (PreferencesFieldInvalid fld _)  = fld
