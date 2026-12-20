{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | REST API 全体で共通利用するエラーコード・詳細理由および構造化エラーレスポンス DTO。
module TamaTsuzura.Common.Api.Error
    ( ApiErrorCode(..)
    , parseApiErrorCode
    , ApiErrorReason(..)
    , parseApiErrorReason
    , ApiError(..)
    , mkApiError
    , mkApiErrorWithReason
    , validationErrorToApiError
    , FieldValidationFailure(..)
    , mkFieldValidationFailure
    , withFieldOverride
    , fieldValidationFailureToApiError
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
import qualified Data.Aeson.Types              as AesonTypes
import           Data.Text                     (Text)
import qualified Data.Text                     as Txt
import           TamaTsuzura.Common.ToText     (ToText(..))
import           TamaTsuzura.Common.Validation
    ( DocumentValidationError(..)
    , PreferencesValidationError(..)
    , TemplateValidationError(..)
    , ValidationError(..)
    , validationErrorField
    )

-- | REST API 全体で統一使用する機械判読可能なエラーコード。
data ApiErrorCode
    = ErrValidation
      -- ^ リクエスト形式またはドメイン制約の検証エラー (HTTP 400)
    | ErrUnauthorized
      -- ^ 未認証、セッション期限切れ、または認証情報不一致 (HTTP 401)
    | ErrForbidden
      -- ^ 認可拒否、CSRF 検証失敗、または新規登録無効化などの操作禁止 (HTTP 403)
    | ErrNotFound
      -- ^ 対象リソースまたはエンドポイントが存在しない (HTTP 404)
    | ErrConflict
      -- ^ リソース状態との競合 (ゴミ箱内文書の編集、稼働中文書の完全削除、ユーザー名重複など、HTTP 409)
    | ErrPayloadTooLarge
      -- ^ 本文またはリクエストサイズが上限を超過 (HTTP 413)
    | ErrRateLimited
      -- ^ 短時間の認証試行超過によるレート制限・バックオフ (HTTP 429)
    | ErrMethodNotAllowed
      -- ^ 未許可の HTTP メソッド (HTTP 405)
    | ErrInternalServer
      -- ^ 予期しないサーバ内部エラー (HTTP 500)
    | ErrServiceUnavailable
      -- ^ 接続プール枯渇や一時的過負荷によるサービス利用不可 (HTTP 503)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ApiErrorCode where
    toText ErrValidation         = "validation_error"
    toText ErrUnauthorized       = "unauthorized"
    toText ErrForbidden          = "forbidden"
    toText ErrNotFound           = "not_found"
    toText ErrConflict           = "conflict"
    toText ErrPayloadTooLarge    = "payload_too_large"
    toText ErrRateLimited        = "rate_limited"
    toText ErrMethodNotAllowed   = "method_not_allowed"
    toText ErrInternalServer     = "internal_error"
    toText ErrServiceUnavailable = "service_unavailable"

instance Show ApiErrorCode where
    show = Txt.unpack . toText

instance ToJSON ApiErrorCode where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ApiErrorCode where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (parseApiErrorCode raw)

-- | 文字列表現から 'ApiErrorCode' を復元する。
parseApiErrorCode :: Text -> Either Text ApiErrorCode
parseApiErrorCode "validation_error"    = Right ErrValidation
parseApiErrorCode "unauthorized"        = Right ErrUnauthorized
parseApiErrorCode "forbidden"           = Right ErrForbidden
parseApiErrorCode "not_found"           = Right ErrNotFound
parseApiErrorCode "conflict"            = Right ErrConflict
parseApiErrorCode "payload_too_large"   = Right ErrPayloadTooLarge
parseApiErrorCode "rate_limited"        = Right ErrRateLimited
parseApiErrorCode "method_not_allowed"  = Right ErrMethodNotAllowed
parseApiErrorCode "internal_error"      = Right ErrInternalServer
parseApiErrorCode "service_unavailable" = Right ErrServiceUnavailable
parseApiErrorCode raw                   = Left ("Unknown API error code: " <> raw)

-- | HTTP ステータス連動の 'ApiErrorCode' をさらに細分化する機械判読可能な詳細エラー理由 (M77 RF-API-02)。
-- クライアントは英語 'message' 文字列に依存せず本型で多言語案内・競合復旧・クォータ種別分岐を行える。
data ApiErrorReason
    = -- * 409 Conflict 詳細理由
      ReasonRevisionConflict
      -- ^ 文書更新・復元時の楽観ロック @base_revision@ 不一致
    | ReasonUpdatedAtConflict
      -- ^ 文書更新時の楽観ロック @base_updated_at@ 不一致
    | ReasonDocumentInTrash
      -- ^ ゴミ箱内文書に対する稼働中限定操作の拒否
    | ReasonDocumentNotTrashed
      -- ^ 稼働中文書に対する完全削除の拒否
    | ReasonDocumentIdAlreadyExists
      -- ^ 既存文書 ID との衝突
    | ReasonPreferencesVersionConflict
      -- ^ ユーザー設定同期の楽観ロック @base_version@ 不一致
    | ReasonUsernameAlreadyExists
      -- ^ 既存ユーザー名での新規登録衝突
    | ReasonUserIdAlreadyExists
      -- ^ 既存ユーザー ID との衝突
    | ReasonCannotRevokeCurrentSession
      -- ^ 現在ログイン中のセッション自身の個別失効拒否
      -- * 413 Payload Too Large / クォータ超過詳細理由
    | ReasonPayloadTooLarge
      -- ^ 生リクエストボディ・文書本文・テンプレート本文・設定 JSON のサイズ上限超過
    | ReasonQuotaDocumentsExceeded
      -- ^ 1 ユーザーあたりの最大文書件数クォータ超過
    | ReasonQuotaRevisionsExceeded
      -- ^ 1 文書あたりの最大リビジョン件数クォータ超過
    | ReasonQuotaStorageExceeded
      -- ^ 1 ユーザーあたりの総保存バイト数クォータ超過
    | ReasonQuotaPreferencesExceeded
      -- ^ ユーザー同期設定のバイト上限クォータ超過
    | ReasonQuotaTemplatesExceeded
      -- ^ 1 ユーザーあたりの最大テンプレート件数クォータ超過
    | ReasonRewindMemoryLimitExceeded
      -- ^ リビジョン巻き戻し時の累積差分読み込みメモリ上限超過
      -- * 403 Forbidden 詳細理由
    | ReasonCsrfInvalid
      -- ^ @X-CSRF-Token@ ヘッダ欠落または不一致
    | ReasonOriginMismatch
      -- ^ @Origin@ / @Referer@ / @Sec-Fetch-Site@ 検証による拒否
    | ReasonRegistrationClosed
      -- ^ サーバ設定による新規ユーザー登録の閉鎖
      -- * 406 / 415 コンテンツネゴシエーション詳細理由
    | ReasonNotAcceptable
      -- ^ @Accept@ ヘッダが @application/json@ を受理しない (HTTP 406)
    | ReasonUnsupportedMediaType
      -- ^ @Content-Type@ が @application/json@ ではない (HTTP 415)
    deriving (Eq, Ord, Enum, Bounded)

instance ToText ApiErrorReason where
    toText ReasonRevisionConflict           = "revision_conflict"
    toText ReasonUpdatedAtConflict          = "updated_at_conflict"
    toText ReasonDocumentInTrash            = "document_in_trash"
    toText ReasonDocumentNotTrashed         = "document_not_trashed"
    toText ReasonDocumentIdAlreadyExists    = "document_id_already_exists"
    toText ReasonPreferencesVersionConflict = "preferences_version_conflict"
    toText ReasonUsernameAlreadyExists      = "username_already_exists"
    toText ReasonUserIdAlreadyExists        = "user_id_already_exists"
    toText ReasonCannotRevokeCurrentSession = "cannot_revoke_current_session"
    toText ReasonPayloadTooLarge            = "payload_too_large"
    toText ReasonQuotaDocumentsExceeded     = "quota_documents_exceeded"
    toText ReasonQuotaRevisionsExceeded     = "quota_revisions_exceeded"
    toText ReasonQuotaStorageExceeded       = "quota_storage_exceeded"
    toText ReasonQuotaPreferencesExceeded   = "quota_preferences_exceeded"
    toText ReasonQuotaTemplatesExceeded     = "quota_templates_exceeded"
    toText ReasonRewindMemoryLimitExceeded  = "rewind_memory_limit_exceeded"
    toText ReasonCsrfInvalid                = "csrf_invalid"
    toText ReasonOriginMismatch             = "origin_mismatch"
    toText ReasonRegistrationClosed         = "registration_closed"
    toText ReasonNotAcceptable              = "not_acceptable"
    toText ReasonUnsupportedMediaType       = "unsupported_media_type"

instance Show ApiErrorReason where
    show = Txt.unpack . toText

instance ToJSON ApiErrorReason where
    toJSON = toJSON . toText
    toEncoding = toEncoding . toText

instance FromJSON ApiErrorReason where
    parseJSON v = do
        raw <- parseJSON v
        either (fail . Txt.unpack) pure (parseApiErrorReason raw)

-- | 文字列表現から 'ApiErrorReason' を厳格に復元する。
parseApiErrorReason :: Text -> Either Text ApiErrorReason
parseApiErrorReason "revision_conflict"             = Right ReasonRevisionConflict
parseApiErrorReason "updated_at_conflict"           = Right ReasonUpdatedAtConflict
parseApiErrorReason "document_in_trash"             = Right ReasonDocumentInTrash
parseApiErrorReason "document_not_trashed"          = Right ReasonDocumentNotTrashed
parseApiErrorReason "document_id_already_exists"    = Right ReasonDocumentIdAlreadyExists
parseApiErrorReason "preferences_version_conflict"  = Right ReasonPreferencesVersionConflict
parseApiErrorReason "username_already_exists"       = Right ReasonUsernameAlreadyExists
parseApiErrorReason "user_id_already_exists"        = Right ReasonUserIdAlreadyExists
parseApiErrorReason "cannot_revoke_current_session" = Right ReasonCannotRevokeCurrentSession
parseApiErrorReason "payload_too_large"             = Right ReasonPayloadTooLarge
parseApiErrorReason "quota_documents_exceeded"      = Right ReasonQuotaDocumentsExceeded
parseApiErrorReason "quota_revisions_exceeded"      = Right ReasonQuotaRevisionsExceeded
parseApiErrorReason "quota_storage_exceeded"        = Right ReasonQuotaStorageExceeded
parseApiErrorReason "quota_preferences_exceeded"    = Right ReasonQuotaPreferencesExceeded
parseApiErrorReason "quota_templates_exceeded"      = Right ReasonQuotaTemplatesExceeded
parseApiErrorReason "rewind_memory_limit_exceeded"  = Right ReasonRewindMemoryLimitExceeded
parseApiErrorReason "csrf_invalid"                  = Right ReasonCsrfInvalid
parseApiErrorReason "origin_mismatch"               = Right ReasonOriginMismatch
parseApiErrorReason "registration_closed"           = Right ReasonRegistrationClosed
parseApiErrorReason "not_acceptable"                = Right ReasonNotAcceptable
parseApiErrorReason "unsupported_media_type"        = Right ReasonUnsupportedMediaType
parseApiErrorReason raw                             = Left ("Unknown API error reason: " <> raw)

-- | 全エラーレスポンスで共通利用する構造化エラー DTO。
-- JSON 表現のキー名は OpenAPI 仕様に従い @"error"@ としつつ、
-- Haskell 側では 'Prelude.error' との衝突を避けるためフィールド名を @code@ とする。
data ApiError = ApiError
    { code    :: !ApiErrorCode
      -- ^ 機械判読可能なエラー種別コード (JSON キー: @"error"@)
    , reason  :: !(Maybe ApiErrorReason)
      -- ^ 機械判読可能な詳細エラー理由 (JSON キー: @"reason"@、未指定時は省略)
    , message :: !Text
      -- ^ 人間・開発者向けの診断メッセージ
    , field   :: !(Maybe Text)
      -- ^ 検証エラー時に対象となったフィールド名・クエリパラメータ名
    } deriving (Eq)

-- | 詳細理由なしの標準 'ApiError' を構築するヘルパ。
mkApiError :: ApiErrorCode -> Text -> Maybe Text -> ApiError
mkApiError errCode errMsg errField = ApiError
    { code    = errCode
    , reason  = Nothing
    , message = errMsg
    , field   = errField
    }

-- | 詳細理由付きの 'ApiError' を構築するヘルパ。
mkApiErrorWithReason :: ApiErrorCode -> ApiErrorReason -> Text -> Maybe Text -> ApiError
mkApiErrorWithReason errCode errReason errMsg errField = ApiError
    { code    = errCode
    , reason  = Just errReason
    , message = errMsg
    , field   = errField
    }

instance ToText ApiError where
    toText err = case err.field of
        Nothing -> toText err.code <> ": " <> err.message
        Just f  -> toText err.code <> " (" <> f <> "): " <> err.message

instance Show ApiError where
    show = Txt.unpack . toText

instance ToJSON ApiError where
    toJSON err = Aeson.object $
        [ "error"   Aeson..= err.code
        , "message" Aeson..= err.message
        ] <> reasonPair <> fieldPair
      where
        reasonPair :: [Pair]
        reasonPair = case err.reason of
            Nothing -> []
            Just r  -> ["reason" Aeson..= r]

        fieldPair :: [Pair]
        fieldPair = case err.field of
            Nothing -> []
            Just f  -> ["field" Aeson..= f]

    toEncoding err = Aeson.pairs
        (  "error"   Aeson..= err.code
        <> "message" Aeson..= err.message
        <> maybe mempty ("reason" Aeson..=) err.reason
        <> maybe mempty ("field"  Aeson..=) err.field
        )

-- | 前方互換性のため、将来サーバが追加した未知の @"reason"@ 文字列はデコード全体を失敗させず
-- 'Nothing' として安全にフォールバックする (個別型 'ApiErrorReason' の 'FromJSON' は厳格検証を維持)。
instance FromJSON ApiError where
    parseJSON = Aeson.withObject "ApiError" $ \ obj -> do
        errCode     <- obj Aeson..:  "error"
        mRawReason  <- obj Aeson..:? "reason" :: AesonTypes.Parser (Maybe Text)
        errMsg      <- obj Aeson..:  "message"
        errField    <- obj Aeson..:? "field"
        let parsedReason :: Maybe ApiErrorReason
            parsedReason = case mRawReason of
                Nothing  -> Nothing
                Just raw -> either (const Nothing) Just (parseApiErrorReason raw)
        pure ApiError
            { code    = errCode
            , reason  = parsedReason
            , message = errMsg
            , field   = errField
            }

-- | ドメインの 'ValidationError' をクライアント向け 'ApiError' へ変換する。
-- 本文・テンプレート・設定サイズ超過のみ HTTP 413 相当の 'ErrPayloadTooLarge' + 'ReasonPayloadTooLarge' へ振り分ける。
validationErrorToApiError :: ValidationError -> ApiError
validationErrorToApiError err@(DocumentValError BodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , reason  = Just ReasonPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(TemplateValError TemplateBodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , reason  = Just ReasonPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(PreferencesValError PreferencesPayloadTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , reason  = Just ReasonPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err = ApiError
    { code    = ErrValidation
    , reason  = Nothing
    , message = toText err
    , field   = Just (validationErrorField err)
    }

-- | 2 段階リクエスト検証 ('TamaTsuzura.Common.Api.Raw') で返却する、
-- 呼び出し側 API フィールド名の上書き情報を伴う検証失敗表現。
data FieldValidationFailure = FieldValidationFailure
    { fieldOverride :: !(Maybe Text)
      -- ^ 既定 'validationErrorField' と異なる JSON フィールド名 (例: @current_password@, @from_folder@)
    , validationErr :: !ValidationError
      -- ^ 元の構造化ドメイン検証エラー
    } deriving (Eq, Show)

-- | 既定の 'validationErrorField' をそのまま用いる 'FieldValidationFailure' を構築する。
mkFieldValidationFailure :: ValidationError -> FieldValidationFailure
mkFieldValidationFailure err = FieldValidationFailure
    { fieldOverride = Nothing
    , validationErr = err
    }

-- | 検証失敗時の API フィールド名を明示上書きする補助関数。
withFieldOverride :: Text -> Either ValidationError a -> Either FieldValidationFailure a
withFieldOverride _         (Right val) = Right val
withFieldOverride fieldName (Left err)  = Left FieldValidationFailure
    { fieldOverride = Just fieldName
    , validationErr = err
    }

-- | 'FieldValidationFailure' を正確な @field@ 付きの 'ApiError' へ変換する。
fieldValidationFailureToApiError :: FieldValidationFailure -> ApiError
fieldValidationFailureToApiError failure =
    let baseErr :: ApiError
        baseErr = validationErrorToApiError failure.validationErr
    in  case failure.fieldOverride of
            Nothing -> baseErr
            Just fn -> baseErr { field = Just fn }
