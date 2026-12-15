{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

-- | REST API 全体で共通利用するエラーコードおよび構造化エラーレスポンス DTO。
module TamaTsuzura.Common.Api.Error
    ( ApiErrorCode(..)
    , parseApiErrorCode
    , ApiError(..)
    , validationErrorToApiError
    ) where

import           Data.Aeson                    (FromJSON(..), ToJSON(..))
import qualified Data.Aeson                    as Aeson
import           Data.Aeson.Types              (Pair)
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

-- | 全エラーレスポンスで共通利用する構造化エラー DTO。
-- JSON 表現のキー名は OpenAPI 仕様に従い @"error"@ としつつ、
-- Haskell 側では 'Prelude.error' との衝突を避けるためフィールド名を @code@ とする。
data ApiError = ApiError
    { code    :: !ApiErrorCode
      -- ^ 機械判読可能なエラー種別コード (JSON キー: @"error"@)
    , message :: !Text
      -- ^ 人間・開発者向けの診断メッセージ
    , field   :: !(Maybe Text)
      -- ^ 検証エラー時に対象となったフィールド名・クエリパラメータ名
    } deriving (Eq)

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
        ] <> fieldPair
      where
        fieldPair :: [Pair]
        fieldPair = case err.field of
            Nothing -> []
            Just f  -> ["field" Aeson..= f]

    toEncoding err = Aeson.pairs
        (  "error"   Aeson..= err.code
        <> "message" Aeson..= err.message
        <> maybe mempty ("field" Aeson..=) err.field
        )

instance FromJSON ApiError where
    parseJSON = Aeson.withObject "ApiError" $ \ obj ->
        ApiError
            <$> obj Aeson..:  "error"
            <*> obj Aeson..:  "message"
            <*> obj Aeson..:? "field"

-- | ドメインの 'ValidationError' をクライアント向け 'ApiError' へ変換する。
-- 本文サイズ超過のみ HTTP 413 相当の 'ErrPayloadTooLarge' へ振り分ける。
-- @field@ には 'validationErrorField' の結果を既定設定するため、単数形クエリパラメータ
-- (@tag@ 等) のエラーでは必要に応じて呼び出し側で @field@ を上書きする。
validationErrorToApiError :: ValidationError -> ApiError
validationErrorToApiError err@(DocumentValError BodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(TemplateValError TemplateBodyTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err@(PreferencesValError PreferencesPayloadTooLarge{}) = ApiError
    { code    = ErrPayloadTooLarge
    , message = toText err
    , field   = Just (validationErrorField err)
    }
validationErrorToApiError err = ApiError
    { code    = ErrValidation
    , message = toText err
    , field   = Just (validationErrorField err)
    }
