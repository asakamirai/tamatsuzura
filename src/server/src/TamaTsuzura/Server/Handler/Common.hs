{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module TamaTsuzura.Server.Handler.Common
    ( -- * ストレージ実行・ログ
      runStorage
    , logStderrText
      -- * レート制限コンビネータ・定数
    , AuthRateLimitPlan(..)
    , withAuthRateLimit
    , argon2IpBurstSpec
    , argon2UserBurstSpec
    , argon2ShareBurstSpec
    , argon2UserBurstMaxRequests
    , argon2IpBurstMaxRequests
    , argon2BurstWindowSeconds
    , argon2ShareBurstMaxRequests
    , loginUserFailureThreshold
    , pwChangeUserFailureThreshold
    , shareUnlockTokenFailureThreshold
    , rateLimitedServerError
      -- * 認証・エラー・パス引数ヘルパ
    , invalidCredentialsError
    , dummyTimingSalt
    , extractPreviousSessionHash
    , buildSessionClientMeta
    , parseIdOrThrow
    , parseTemplateIdOrThrow
    , parseRevisionOrThrow
    , parseShareTokenOrThrow
    , parseTagParamOrThrow
    ) where

import           Control.Monad                    (unless, when)
import           Control.Monad.IO.Class           (liftIO)
import           Data.ByteString                  (ByteString)
import qualified Data.ByteString.Char8            as BS8
import           Data.Maybe                       (isNothing)
import           Data.Text                        (Text)
import qualified Data.Text.Encoding               as TxtEnc
import           Data.Time.Clock                  (getCurrentTime)
import           Servant                          (Handler)
import qualified Servant
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , validationErrorToApiError
    )
import           TamaTsuzura.Common.Document      (DocumentId, RevisionNumber, Tag, mkTag)
import           TamaTsuzura.Common.Share         (ShareToken)
import           TamaTsuzura.Common.Template      (TemplateId)
import           TamaTsuzura.Common.Text          (ToText(..))
import           TamaTsuzura.Server.Api
    ( RawCookieHeader(..)
    , RawUserAgentHeader(..)
    , apiErrorToServerError
    , parseDocumentIdParam
    , parseRevisionNumberParam
    , parseShareTokenParam
    , parseTemplateIdParam
    )
import           TamaTsuzura.Server.Auth.Cookie
    ( CookieName
    , extractSessionTokenFromCookieValueWith
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( SessionTokenHash
    , hashSessionToken
    , mkSessionToken
    )
import           TamaTsuzura.Server.Logging       (formatErrorLogLine, writeLogLineStderr)
import           TamaTsuzura.Server.Storage.Auth
    ( BackoffLimitKey
    , BurstLimitKey(..)
    , BurstLimitSpec(..)
    , SessionClientMeta
    , mkSessionClientMeta
    , releaseAuthSuccess
    , reserveAuthLimits
    )
import           TamaTsuzura.Server.Storage.Error
    ( StorageError
    , isInternalStorageError
    , storageErrorToApiError
    )
import           TamaTsuzura.Server.Storage.Tx    (StorageHandle, StorageRunner, runStorageWith)

-- | 成功時にもリセットされない Argon2id 実行スロットリング (固定窓) のユーザー別上限。
argon2UserBurstMaxRequests :: Int
argon2UserBurstMaxRequests = 15

-- | 成功時にもリセットされない Argon2id 実行スロットリング (固定窓) の IP バケット別上限。
argon2IpBurstMaxRequests :: Int
argon2IpBurstMaxRequests = 60

-- | Argon2id バースト制限の固定窓長 (秒)。
argon2BurstWindowSeconds :: Int
argon2BurstWindowSeconds = 60

-- | ログイン失敗累積のユーザー単位ロックしきい値。
loginUserFailureThreshold :: Int
loginUserFailureThreshold = 20

-- | パスワード変更／アカウント削除失敗累積のユーザー単位ロックしきい値。
pwChangeUserFailureThreshold :: Int
pwChangeUserFailureThreshold = 10

-- | 公開共有パスコード検証失敗累積のトークン単位ロックしきい値。
shareUnlockTokenFailureThreshold :: Int
shareUnlockTokenFailureThreshold = 15

-- | 公開共有パスコード検証の Argon2id 固定窓バースト上限。
argon2ShareBurstMaxRequests :: Int
argon2ShareBurstMaxRequests = 15

-- | Argon2id 計算を伴う認証・共有パスコードハンドラ共通のレート制限計画。
data AuthRateLimitPlan = AuthRateLimitPlan
    { backoffLimits   :: ![(BackoffLimitKey, Int)]
      -- ^ 失敗累積バックオフ制限 (構造化キー, ロック発動しきい値)
    , burstLimits     :: ![BurstLimitSpec]
      -- ^ 成功時にもリセットされない固定窓 Argon2id バースト制限
    , ipOnlyKey       :: !(Maybe BackoffLimitKey)
      -- ^ 成功時減算レシート対象となる IP 単独バックオフキー
    , releaseKeysOnOk :: ![BackoffLimitKey]
      -- ^ 認証・検証成功時に失敗カウンタをクリアするキー一覧
    }

-- | IP バケット単位の Argon2id バースト制限仕様を生成する。
argon2IpBurstSpec :: Text -> BurstLimitSpec
argon2IpBurstSpec ipBucket = BurstLimitSpec
    { burstKey      = Argon2IpBurst ipBucket
    , maxRequests   = argon2IpBurstMaxRequests
    , windowSeconds = argon2BurstWindowSeconds
    }

-- | ユーザー名単位の Argon2id バースト制限仕様を生成する。
argon2UserBurstSpec :: Text -> BurstLimitSpec
argon2UserBurstSpec unameText = BurstLimitSpec
    { burstKey      = Argon2UserBurst unameText
    , maxRequests   = argon2UserBurstMaxRequests
    , windowSeconds = argon2BurstWindowSeconds
    }

-- | 公開共有トークンハッシュ単位の Argon2id バースト制限仕様を生成する。
argon2ShareBurstSpec :: Text -> BurstLimitSpec
argon2ShareBurstSpec tokHash = BurstLimitSpec
    { burstKey      = Argon2ShareBurst tokHash
    , maxRequests   = argon2ShareBurstMaxRequests
    , windowSeconds = argon2BurstWindowSeconds
    }

-- | Argon2id 計算を伴うハンドラ共通のレート制限予約・成功時解放コンビネータ。
-- アクション実行前に @BEGIN IMMEDIATE@ で失敗バックオフ＋固定窓バーストを原子的に予約・検査し、
-- アクションが正常終了した場合のみ 'releaseKeysOnOk' および 'ipOnlyKey' レシートを解放する。
withAuthRateLimit ::
       StorageRunner
    -> AuthRateLimitPlan
    -> Handler a
    -> Handler a
withAuthRateLimit storageRunner plan action = do
    eReserve <- runStorage storageRunner $ \ h ->
        reserveAuthLimits h plan.backoffLimits plan.burstLimits plan.ipOnlyKey
    mIpReceipt <- case eReserve of
        Left retryAfterSec ->
            Servant.throwError (rateLimitedServerError retryAfterSec)
        Right receipt -> pure receipt
    result <- action
    unless (null plan.releaseKeysOnOk && isNothing mIpReceipt) $
        runStorage storageRunner (\ h -> releaseAuthSuccess h plan.releaseKeysOnOk mIpReceipt)
    pure result

-- | HTTP 429 Too Many Requests と @Retry-After@ ヘッダ付きの 'Servant.ServerError' を構築する。
rateLimitedServerError :: Int -> Servant.ServerError
rateLimitedServerError retrySec =
    let baseErr :: Servant.ServerError
        baseErr = apiErrorToServerError ApiError
            { code    = ErrRateLimited
            , message = "Too many attempts. Please retry later."
            , field   = Nothing
            }
    in  baseErr
            { Servant.errHeaders =
                ("Retry-After", BS8.pack (show retrySec)) : Servant.errHeaders baseErr
            }

-- | 未登録ユーザー／トークン検証のタイミング差抑制に用いるダミーソルト。
dummyTimingSalt :: ByteString
dummyTimingSalt = "tamatsuzura-salt"

-- | 認証失敗時の標準 'ApiError' (ユーザー列挙防止のため統一文言を返す)。
invalidCredentialsError :: ApiError
invalidCredentialsError = ApiError
    { code    = ErrUnauthorized
    , message = "Invalid username or password"
    , field   = Nothing
    }

-- | Cookie ヘッダから既存セッショントークンハッシュを抽出する (セッション固定攻撃対策の旧セッション失効用)。
extractPreviousSessionHash :: CookieName -> Maybe RawCookieHeader -> Maybe SessionTokenHash
extractPreviousSessionHash _ Nothing = Nothing
extractPreviousSessionHash targetCookieName (Just rawHdr) =
    case extractSessionTokenFromCookieValueWith targetCookieName rawHdr.unWrap of
        Nothing -> Nothing
        Just rawTokText -> case mkSessionToken rawTokText of
            Left _       -> Nothing
            Right oldTok -> Just (hashSessionToken oldTok)

-- | User-Agent ヘッダとクライアント IP からセッションクライアントメタデータを構築する。
buildSessionClientMeta :: Maybe RawUserAgentHeader -> Maybe Text -> SessionClientMeta
buildSessionClientMeta mUaHdr =
    mkSessionClientMeta (fmap (TxtEnc.decodeUtf8Lenient . (.unWrap)) mUaHdr)

-- | パスパラメータの文書 ID を検証し、不正時は Servant エラーを送出する。
parseIdOrThrow :: Text -> Handler DocumentId
parseIdOrThrow rawId =
    either (Servant.throwError . apiErrorToServerError) pure (parseDocumentIdParam rawId)

-- | パスパラメータのテンプレート ID を検証し、不正時は Servant エラーを送出する。
parseTemplateIdOrThrow :: Text -> Handler TemplateId
parseTemplateIdOrThrow rawId =
    either (Servant.throwError . apiErrorToServerError) pure (parseTemplateIdParam rawId)

-- | パスパラメータのリビジョン番号を検証し、不正時は Servant エラーを送出する。
parseRevisionOrThrow :: Text -> Handler RevisionNumber
parseRevisionOrThrow rawRev =
    either (Servant.throwError . apiErrorToServerError) pure (parseRevisionNumberParam rawRev)

-- | パスパラメータの共有トークンを検証し、不正時は Servant エラーを送出する。
parseShareTokenOrThrow :: Text -> Handler ShareToken
parseShareTokenOrThrow rawToken =
    either (Servant.throwError . apiErrorToServerError) pure (parseShareTokenParam rawToken)

-- | パス／クエリパラメータのタグ名を検証し、不正時は @field = Just "tag"@ 付きのエラーを送出する。
parseTagParamOrThrow :: Text -> Handler Tag
parseTagParamOrThrow rawTag =
    case mkTag rawTag of
        Right tg -> pure tg
        Left err ->
            let baseErr :: ApiError
                baseErr = validationErrorToApiError err
            in  Servant.throwError (apiErrorToServerError (baseErr { field = Just "tag" }))

-- | ストレージ操作を実行し、内部障害時のみ構造化 JSONL で stderr 記録した上で Servant エラーへ変換する。
runStorage ::
       StorageRunner
    -> (StorageHandle -> IO (Either StorageError a))
    -> Handler a
runStorage storageRunner action = do
    eRes <- liftIO (runStorageWith storageRunner action)
    case eRes of
        Right val -> pure val
        Left err  -> do
            when (isInternalStorageError err) $
                logStderrText (toText err)
            Servant.throwError (apiErrorToServerError (storageErrorToApiError err))

-- | CGI/Warp 共通で内部エラー診断ログを標準エラー出力へ構造化 JSONL で書き出す。
logStderrText :: Text -> Handler ()
logStderrText msg =
    liftIO $ do
        now <- getCurrentTime
        writeLogLineStderr (formatErrorLogLine now "internal_error" Nothing Nothing msg)
