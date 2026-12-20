{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Storage.Error
    ( -- * クォータ超過種別
      QuotaKind(..)
      -- * ストレージエラー型
    , StorageError(..)
    , isInternalStorageError
    , mapValidationToCorrupted
    , storageErrorToApiError
    ) where

import           Control.Exception             (Exception)
import           Data.Bifunctor                (first)
import           Data.Int                      (Int64)
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           Data.Time.Clock               (UTCTime)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , ApiErrorReason(..)
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Auth       (SessionId, UserId, Username)
import           TamaTsuzura.Common.Document   (DocumentId, RevisionNumber)
import           TamaTsuzura.Common.Template   (TemplateId)
import           TamaTsuzura.Common.Text       (ToText(..))
import           TamaTsuzura.Common.Validation (ValidationError)

-- | ユーザー別クォータ上限超過の具体的な種別。
-- エラー応答の理由コード写像や UI ガイダンス分岐で生テキスト解析を避けるために構造化する。
data QuotaKind
    = QuotaDocumentsPerUser !Int
      -- ^ 1 ユーザーあたりの最大文書数上限に達した (上限件数)
    | QuotaRevisionsPerDocument !Int
      -- ^ 1 文書あたりの最大リビジョン数上限に達した (上限件数)
    | QuotaTotalStorageBytes !Int64
      -- ^ 1 ユーザーあたりの総保存バイト数上限を超過した (上限バイト数)
    | QuotaPreferencesBytes !Int !Int
      -- ^ ユーザー同期設定 JSON が上限バイト数を超過した (実サイズ, 上限バイト数)
    | QuotaTemplatesPerUser !Int
      -- ^ 1 ユーザーあたりの最大テンプレート登録数上限に達した (上限件数)
    deriving (Eq)

instance ToText QuotaKind where
    toText (QuotaDocumentsPerUser limit) =
        "Maximum document count reached (" <> Txt.pack (show limit) <> ")"
    toText (QuotaRevisionsPerDocument limit) =
        "Maximum revision count reached for document (" <> Txt.pack (show limit) <> ")"
    toText (QuotaTotalStorageBytes limitBytes) =
        "Maximum user storage quota exceeded (" <> Txt.pack (show limitBytes) <> " bytes)"
    toText (QuotaPreferencesBytes actualBytes maxBytes) =
        "User preferences payload size "
            <> Txt.pack (show actualBytes)
            <> " bytes exceeds maximum "
            <> Txt.pack (show maxBytes)
            <> " bytes"
    toText (QuotaTemplatesPerUser limit) =
        "Maximum template count reached (" <> Txt.pack (show limit) <> ")"

instance Show QuotaKind where
    show = Txt.unpack . toText

-- | SQLite 永続化層で発生しうる失敗理由。
-- 例外を無秩序に送出せず、呼び出し側 (HTTP API 層など) が状態遷移・エラーコードへ
-- 機械的にマッピングできるよう ADT として表現する。
data StorageError
    = DocumentNotFound !DocumentId
      -- ^ 指定された文書が存在しない (HTTP 404 相当)
    | DocumentInTrash !DocumentId
      -- ^ ゴミ箱内の文書に対して編集などの稼働中限定操作を試みた (HTTP 409 相当)
    | DocumentNotTrashed !DocumentId
      -- ^ 稼働中の文書に対して完全削除を試みた (HTTP 409 相当)
    | DocumentIdAlreadyExists !DocumentId
      -- ^ 既に存在する文書 ID での新規作成を試みた (HTTP 409 相当)
    | TemplateNotFound !TemplateId
      -- ^ 指定された文書テンプレートが存在しない、または他ユーザー所有である (HTTP 404 相当)
    | RevisionNotFound !DocumentId !RevisionNumber
      -- ^ 指定された文書のリビジョン番号が存在しない (HTTP 404 相当)
    | RevisionConflict !DocumentId !RevisionNumber !RevisionNumber
      -- ^ 楽観的排他制御の @base_revision@ が現在の最新リビジョンと一致しない (文書 ID, 期待リビジョン, 現在リビジョン、HTTP 409 相当)
    | UpdatedAtConflict !DocumentId !UTCTime !UTCTime
      -- ^ 楽観的排他制御の @base_updated_at@ が現在の最新更新日時と一致しない (文書 ID, 期待日時, 現在日時、HTTP 409 相当)
    | PreferencesVersionConflict !Int !Int
      -- ^ ユーザー設定同期の楽観ロック @base_version@ が現在バージョンと一致しない (期待バージョン, 現在バージョン、HTTP 409 相当)
    | UsernameAlreadyExists !Username
      -- ^ 既に登録済みのユーザー名で新規登録を試みた (HTTP 409 相当)
    | UserIdAlreadyExists !UserId
      -- ^ 既に存在するユーザー ID での新規作成を試みた (HTTP 409 相当)
    | UserNotFound !UserId
      -- ^ 指定されたユーザーが存在しない (HTTP 404 相当)
    | SessionNotFound
      -- ^ 指定されたセッションが存在しない、または期限切れである (HTTP 401 相当)
    | ActiveSessionNotFound !SessionId
      -- ^ 個別失効対象のアクティブセッションが存在しない、または他ユーザー所有である (HTTP 404 相当)
    | CannotRevokeCurrentSession !SessionId
      -- ^ 現在ログイン中のセッション自身を個別失効しようとした (HTTP 409 相当、ログアウトを利用する)
    | SharedDocumentNotFound
      -- ^ 指定された公開共有トークンが存在しない、期限切れ、または対象文書がゴミ箱内である (HTTP 404 相当)
    | StorageValidationError !ValidationError
      -- ^ 永続化境界で検出したドメイン制約違反 (本文サイズ上限超過など)
    | UserQuotaExceeded !QuotaKind
      -- ^ ユーザー別の文書数・リビジョン数・総容量・設定サイズ・テンプレート数クォータを超過した (HTTP 413 相当)
    | RewindMemoryLimitExceeded !DocumentId !Int64
      -- ^ リビジョン巻き戻し時の累積差分読み込み量が安全上限を超過した (HTTP 413 相当)
    | LegacySchemaVersion !Int !Int
      -- ^ 新世代スキーマ (v19 以降) で直接開けない旧世代 DB (v18 以前) を検出した (検出値, 必要バージョン)
    | UnsupportedSchemaVersion !Int !Int
      -- ^ 本バイナリが対応していないスキーマバージョンを検出した (検出値, 対応バージョン)
    | CorruptedData !Text
      -- ^ 永続化データがドメイン不変条件または期待形式を満たしていない
    | SqliteOperationError !Text
      -- ^ SQLite 接続・ロックタイムアウト・I/O 等のインフラ層エラー
    | StoragePoolTimeout !Int
      -- ^ 接続プールの接続取得タイムアウト超過 (待機時間ミリ秒、HTTP 503 相当)
    deriving (Eq)

instance ToText StorageError where
    toText (DocumentNotFound docId) =
        "Document not found: " <> toText docId
    toText (DocumentInTrash docId) =
        "Document is in trash and must be restored before editing: " <> toText docId
    toText (DocumentNotTrashed docId) =
        "Document must be moved to trash before permanent deletion: " <> toText docId
    toText (DocumentIdAlreadyExists docId) =
        "Document ID already exists: " <> toText docId
    toText (TemplateNotFound tplId) =
        "Template not found: " <> toText tplId
    toText (RevisionNotFound docId rev) =
        "Revision " <> toText rev <> " not found for document: " <> toText docId
    toText (RevisionConflict docId expectedRev actualRev) =
        "Revision conflict for document "
            <> toText docId
            <> ": expected base_revision "
            <> toText expectedRev
            <> ", current revision is "
            <> toText actualRev
    toText (UpdatedAtConflict docId expectedAt actualAt) =
        "Update timestamp conflict for document "
            <> toText docId
            <> ": expected base_updated_at "
            <> Txt.pack (show expectedAt)
            <> ", current updated_at is "
            <> Txt.pack (show actualAt)
    toText (PreferencesVersionConflict expectedVer actualVer) =
        "Preferences version conflict: expected base_version "
            <> Txt.pack (show expectedVer)
            <> ", current version is "
            <> Txt.pack (show actualVer)
    toText (UsernameAlreadyExists uname) =
        "Username is already registered: " <> toText uname
    toText (UserIdAlreadyExists uid) =
        "User ID already exists: " <> toText uid
    toText (UserNotFound uid) =
        "User not found: " <> toText uid
    toText SessionNotFound =
        "Session not found or expired"
    toText (ActiveSessionNotFound sid) =
        "Session not found: " <> toText sid
    toText (CannotRevokeCurrentSession _) =
        "Cannot revoke the current session; use logout instead"
    toText SharedDocumentNotFound =
        "Shared document not found or expired"
    toText (StorageValidationError err) =
        toText err
    toText (UserQuotaExceeded (QuotaTemplatesPerUser limit)) =
        toText (QuotaTemplatesPerUser limit)
    toText (UserQuotaExceeded kind) =
        "Storage quota exceeded: " <> toText kind
    toText (RewindMemoryLimitExceeded docId maxBytes) =
        "Revision rewind memory limit exceeded for document "
            <> toText docId
            <> " (limit: "
            <> Txt.pack (show maxBytes)
            <> " bytes)"
    toText (LegacySchemaVersion actual required) =
        "Legacy database schema version "
            <> Txt.pack (show actual)
            <> " is not compatible with new-generation schema v"
            <> Txt.pack (show required)
            <> ". No changes were made to the database file. Export your documents as a JSON/ZIP backup using the previous version, back up and move the old SQLite file, initialize a fresh v"
            <> Txt.pack (show required)
            <> " database, and import the backup (see docs/DEPLOY.md)."
    toText (UnsupportedSchemaVersion actual supported) =
        "Unsupported database schema version: "
            <> Txt.pack (show actual)
            <> " (supported version: "
            <> Txt.pack (show supported)
            <> ")"
    toText (CorruptedData detail) =
        "Corrupted storage data: " <> detail
    toText (SqliteOperationError detail) =
        "SQLite operation failed: " <> detail
    toText (StoragePoolTimeout timeoutMs) =
        "Timed out waiting for a database connection from the pool ("
            <> Txt.pack (show timeoutMs)
            <> "ms)"

instance Show StorageError where
    show = Txt.unpack . toText

instance Exception StorageError

-- | サーバ内部障害・インフラ異常として stderr へ構造化ログ出力すべき 'StorageError' かどうかを判定する。
-- HTTP ハンドラおよび認証ミドルウェアの双方でこの単一判定関数を共有する。
isInternalStorageError :: StorageError -> Bool
isInternalStorageError LegacySchemaVersion{}      = True
isInternalStorageError UnsupportedSchemaVersion{} = True
isInternalStorageError CorruptedData{}            = True
isInternalStorageError SqliteOperationError{}     = True
isInternalStorageError StoragePoolTimeout{}       = True
isInternalStorageError _                          = False

-- | DB から読み出した値のドメイン検証エラーを 'CorruptedData' へ変換する。
mapValidationToCorrupted :: Text -> Either ValidationError a -> Either StorageError a
mapValidationToCorrupted columnName =
    first (\ err -> CorruptedData ("Invalid " <> columnName <> " in database: " <> toText err))

-- | 'StorageError' をクライアント返却用の 'ApiError' へ変換する。
-- インフラ詳細 ('SqliteOperationError' / 'CorruptedData' / 'UnsupportedSchemaVersion') は
-- クライアントへ内部情報を漏洩させないよう汎用メッセージにマスクする。
storageErrorToApiError :: StorageError -> ApiError
storageErrorToApiError err@DocumentNotFound{}           = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@DocumentInTrash{}            = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonDocumentInTrash
    , message = toText err
    , field   = Just "deleted_at"
    }
storageErrorToApiError err@DocumentNotTrashed{}         = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonDocumentNotTrashed
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@DocumentIdAlreadyExists{}    = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonDocumentIdAlreadyExists
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@TemplateNotFound{}           = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RevisionNotFound{}           = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RevisionConflict{}           = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonRevisionConflict
    , message = toText err
    , field   = Just "base_revision"
    }
storageErrorToApiError err@UpdatedAtConflict{}          = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonUpdatedAtConflict
    , message = toText err
    , field   = Just "base_updated_at"
    }
storageErrorToApiError err@PreferencesVersionConflict{} = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonPreferencesVersionConflict
    , message = toText err
    , field   = Just "base_version"
    }
storageErrorToApiError err@UsernameAlreadyExists{}      = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonUsernameAlreadyExists
    , message = toText err
    , field   = Just "username"
    }
storageErrorToApiError err@UserIdAlreadyExists{}        = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonUserIdAlreadyExists
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@UserNotFound{}               = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@SessionNotFound              = ApiError
    { code    = ErrUnauthorized
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@ActiveSessionNotFound{}      = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@CannotRevokeCurrentSession{} = ApiError
    { code    = ErrConflict
    , reason  = Just ReasonCannotRevokeCurrentSession
    , message = toText err
    , field   = Just "session_id"
    }
storageErrorToApiError err@SharedDocumentNotFound       = ApiError
    { code    = ErrNotFound
    , reason  = Nothing
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError (StorageValidationError err)     =
    validationErrorToApiError err
storageErrorToApiError err@(UserQuotaExceeded kind)     = ApiError
    { code    = ErrPayloadTooLarge
    , reason  = Just (quotaKindToApiErrorReason kind)
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError err@RewindMemoryLimitExceeded{}  = ApiError
    { code    = ErrPayloadTooLarge
    , reason  = Just ReasonRewindMemoryLimitExceeded
    , message = toText err
    , field   = Nothing
    }
storageErrorToApiError LegacySchemaVersion{}            = ApiError
    { code    = ErrInternalServer
    , reason  = Nothing
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError UnsupportedSchemaVersion{}       = ApiError
    { code    = ErrInternalServer
    , reason  = Nothing
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError CorruptedData{}                  = ApiError
    { code    = ErrInternalServer
    , reason  = Nothing
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError SqliteOperationError{}           = ApiError
    { code    = ErrInternalServer
    , reason  = Nothing
    , message = "Internal server error"
    , field   = Nothing
    }
storageErrorToApiError StoragePoolTimeout{}             = ApiError
    { code    = ErrServiceUnavailable
    , reason  = Nothing
    , message = "Service temporarily unavailable"
    , field   = Nothing
    }

quotaKindToApiErrorReason :: QuotaKind -> ApiErrorReason
quotaKindToApiErrorReason QuotaDocumentsPerUser{}     = ReasonQuotaDocumentsExceeded
quotaKindToApiErrorReason QuotaRevisionsPerDocument{} = ReasonQuotaRevisionsExceeded
quotaKindToApiErrorReason QuotaTotalStorageBytes{}    = ReasonQuotaStorageExceeded
quotaKindToApiErrorReason QuotaPreferencesBytes{}     = ReasonQuotaPreferencesExceeded
quotaKindToApiErrorReason QuotaTemplatesPerUser{}     = ReasonQuotaTemplatesExceeded
