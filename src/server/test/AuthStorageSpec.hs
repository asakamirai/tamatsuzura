{-# LANGUAGE DuplicateRecordFields #-}
{-# LANGUAGE NoFieldSelectors      #-}
{-# LANGUAGE OverloadedRecordDot   #-}
{-# LANGUAGE OverloadedStrings     #-}

module AuthStorageSpec
    ( authStorageSpec
    ) where

import           Control.Concurrent                (forkIO, killThread, newEmptyMVar, putMVar, takeMVar, threadDelay, tryPutMVar)
import           Control.Exception                 (SomeException, bracket, finally, try)
import           Control.Monad                     (forM_, replicateM, void)
import qualified Data.Aeson                        as Aeson
import qualified Data.Aeson.KeyMap                 as KeyMap
import           Data.ByteString                   (ByteString)
import qualified Data.ByteString                   as BS
import qualified Data.ByteString.Lazy              as LazyBS
import           Data.Either                       (isLeft)
import           Data.IORef                        (atomicModifyIORef', newIORef, readIORef)
import           Data.Maybe                        (isJust)
import           Data.Text                         (Text)
import qualified Data.Text                         as Txt
import           Data.Time.Calendar                (fromGregorian)
import           Data.Time.Clock                   (UTCTime(..), addUTCTime, picosecondsToDiffTime)
import qualified Data.UUID                         as UUID
import qualified Data.UUID.V4                      as UUID4
import           Database.SQLite.Simple            (Only(..))
import qualified Database.SQLite.Simple            as SQLite
import qualified Network.HTTP.Types                as Http
import qualified Network.Wai                       as Wai
import qualified Network.Wai.Test                  as WaiTest
import qualified System.Directory.OsPath           as DirOS
import           System.OsPath                     (OsPath)
import qualified System.OsPath                     as OS
import           TamaTsuzura.Server.Middleware.Security (resolveClientIp)
import           TamaTsuzura.Server.Config              (ConfigError(..), defaultAuthSessionConfig, defaultHttpSecurityConfig, parseWarpArgs, warpUsageText)
import           TamaTsuzura.Server.Logging
    ( formatAccessLogLine
    , formatErrorLogLine
    , formatLifecycleLogLine
    , sanitizeLogPath
    , setClientIpInVault
    , structuredAccessLogMiddleware
    )
import           TamaTsuzura.Server.Storage.FileMode (getPosixPermissionBits, setPosixPermissionBits)
import           TamaTsuzura.Common.Api
    ( ApiError(..)
    , ApiErrorCode(..)
    , CreateDocumentRequest(..)
    , DocumentStatusFilter(..)
    , UpdateDocumentRequest(..)
    , defaultCreateDocumentRequest
    , defaultListLimitValue
    , defaultListOffsetValue
    , emptySystemVersionInfo
    , mkListLimit
    , mkListOffset
    )
import           TamaTsuzura.Common.Auth
    ( ActiveSessionInfo(..)
    , DocumentStorageUsageItem(..)
    , DocumentStorageUsageListResponse(..)
    , UserProfile(..)
    , mkCsrfToken
    , mkDisplayName
    , mkPassword
    , mkSessionId
    , mkUserId
    , mkUsername
    )
import           TamaTsuzura.Common.Document
    ( DocumentBody(..)
    , DocumentFormat(..)
    , DocumentTitle
    , emptyTagSet
    , mkDocumentId
    , mkDocumentTitle
    )
import           TamaTsuzura.Common.Quantity
    ( mkPositiveInt
    , mkTrashRetentionDays
    , nonNegativeInt64Value
    , nonNegativeIntValue
    )
import           TamaTsuzura.Common.Share
    ( DocumentShareInfo(..)
    , DocumentShareStatusResponse(..)
    , PublicSharedDocument(..)
    , mkSharePasscode
    , mkShareToken
    , validateNewSharePasscode
    )
import           TamaTsuzura.Common.Revision       (mkPruneKeepLatest)
import           TamaTsuzura.Common.Text           (ToText(..))
import           TamaTsuzura.Server.App                 (ServerAppOptions(..), StorageBackend(..), mkServerApplicationIO)
import           TamaTsuzura.Server.Admin
    ( AdminCommand(..)
    , AdminOptions(..)
    , PasswordInputSource(..)
    , adminUsageText
    , parseAdminArgs
    , runAdminCommand
    , runAdminCommandWithPrefix
    )
import           TamaTsuzura.Server.Auth.Crypto
    ( fastTestPasswordHashParams
    , generateShareToken
    , hashPasswordWithSalt
    , hashSessionToken
    , hashSharePasscode
    , hashShareTokenForRateLimit
    , mkSessionToken
    , verifyPassword
    , verifySharePasscode
    )
import           TamaTsuzura.Server.Storage
    ( AdminPruneRevisionsPolicy(..)
    , AdminPruneRevisionsReport(..)
    , DatabaseInfoReport(..)
    , DatabaseIntegrityReport(..)
    , JournalMode(..)
    , PoolMetrics(..)
    , SqlitePragmas(..)
    , StorageConfig(..)
    , StorageError(..)
    , StorageHandle
    , StorageRecalculateReport(..)
    , StorageTarget(..)
    , WalCheckpointMode(..)
    , WalCheckpointReport(..)
    , checkDatabaseIntegrity
    , closeStoragePool
    , createDocument
    , createDocumentAt
    , defaultBusyTimeoutMs
    , defaultJournalMode
    , defaultStorageConfig
    , getUserStorageUsage
    , listDocumentStorageUsageAt
    , pruneAdminDocumentRevisionsAt
    , recalculateStorageUsage
    , softDeleteDocument
    , softDeleteDocumentAt
    , totalStorageBytes
    , updateDocument
    , updateDocumentAt
    , updateUserTrashRetentionAt
    , defaultUserStorageQuotas
    , getDocument
    , inMemoryStorageConfig
    , inspectDatabaseInfoAt
    , inspectPoolMetrics
    , inspectStoragePragmas
    , mkBusyTimeoutMs
    , mkPoolAcquireTimeoutMs
    , mkPoolSize
    , newStoragePool
    , purgeTrashedDocumentsAt
    , runStorageWith
    , softDeleteDocumentAt
    , updateUserTrashRetentionAt
    , vacuumDatabase
    , walCheckpointDatabase
    , withPooledConnection
    , withPooledRequestStorage
    , withRequestStorage
    , withStorage
    , withStoragePool
    , withStoragePoolWithTimeout
    )
import           TamaTsuzura.Server.Storage.Auth
    ( AuthenticatedSession(..)
    , BackoffLimitKey(..)
    , BurstLimitKey(..)
    , BurstLimitSpec(..)
    , IpRateLimitReceipt(..)
    , SessionClientMeta(..)
    , StoredSession(..)
    , StoredUser(..)
    , changeUserPasswordAndRotateSession
    , checkLoginRateLimit
    , checkLoginRateLimitAt
    , checkRateLimitsAt
    , clearLoginRateLimit
    , createSession
    , createSessionAt
    , createSessionWithLimitAt
    , createUser
    , createUserAt
    , defaultIpv6RateLimitPrefixBits
    , defaultMaxSessionsPerUser
    , defaultSessionTtlSeconds
    , deleteOtherUserSessionsAt
    , deleteSession
    , deleteSessionByHash
    , deleteUserById
    , deleteUserSessionById
    , deleteUserSessions
    , getUserById
    , getUserByUsername
    , listUserActiveSessionsAt
    , listUsers
    , loginRateLimitBackoffSeconds
    , lookupValidSession
    , lookupValidSessionAt
    , maxSessionTtlSeconds
    , minSessionTtlSeconds
    , mkIpv6RateLimitPrefixBits
    , mkMaxSessionsPerUser
    , mkSessionClientMeta
    , mkSessionTtlSeconds
    , normalizeIpAddress
    , normalizeSessionIp
    , parseCanonicalIp
    , purgeExpiredRateLimitsAt
    , purgeExpiredSessions
    , purgeExpiredSessionsAt
    , rateLimitBackoffSecondsWithThreshold
    , rateLimitIpBucket
    , recordLoginFailure
    , recordLoginFailureAt
    , recordRateLimitFailureWithThreshold
    , recordRateLimitFailureWithThresholdAt
    , registerUserWithSessionWithMeta
    , releaseAuthSuccessAt
    , releaseRateLimitSuccessAt
    , reserveAuthLimits
    , reserveAuthLimitsAt
    , reserveRateLimitsAt
    , rotateLoginSessionWithMeta
    , sessionTtlSecondsValue
    , summarizeUserAgent
    , touchSessionAt
    , touchSessionWithIpAt
    , unlockIpRateLimitsWithPrefix
    , updateUserDisplayName
    , updateUserPassword
    )
import           TamaTsuzura.Server.Storage.Schema (currentSchemaVersion)
import           TamaTsuzura.Server.Storage.Tx     (StorageHandle(..))
import           TamaTsuzura.Server.Storage.Share
    ( PublicShareLookup(..)
    , SharePasscodeUpdate(..)
    , deleteDocumentShare
    , getDocumentShareStatusAt
    , lookupPublicShareByTokenAt
    , upsertDocumentShareAt
    )
import           Test.Hspec                        (Spec, describe, expectationFailure, it, shouldBe, shouldReturn, shouldSatisfy)

authStorageSpec :: Spec
authStorageSpec = describe "SQLite user and session persistence" $ do
    it "validates SessionTtlSeconds boundaries" $ do
        fmap sessionTtlSecondsValue (mkSessionTtlSeconds minSessionTtlSeconds) `shouldBe` Right minSessionTtlSeconds
        fmap sessionTtlSecondsValue (mkSessionTtlSeconds maxSessionTtlSeconds) `shouldBe` Right maxSessionTtlSeconds
        sessionTtlSecondsValue defaultSessionTtlSeconds `shouldBe` (7 * 24 * 60 * 60)
        mkSessionTtlSeconds (minSessionTtlSeconds - 1) `shouldSatisfy` isLeft
        mkSessionTtlSeconds (maxSessionTtlSeconds + 1) `shouldSatisfy` isLeft

    it "creates, retrieves, and persists users across reopens with case-insensitive username uniqueness" $
        withTempDbPath "auth-users.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            uid1 <- mustRight (mkUserId "user-1")
            uid2 <- mustRight (mkUserId "user-2")
            unameAlice <- mustRight (mkUsername "Alice_01")
            unameAliceLower <- mustRight (mkUsername "alice_01")
            unameBob <- mustRight (mkUsername "bob")
            dnameAlice <- mustRight (mkDisplayName "アリス")
            pw <- mustRight (mkPassword "password-12345")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "saltsaltsaltsalt" pw)
            let t0 :: UTCTime
                t0 = utcAt 2026 11 20 8 0 0 123456

            createdAlice <- mustRight =<< withStorage cfg (\ h ->
                createUserAt h uid1 t0 unameAlice (Just dnameAlice) pwHash)
            createdAlice.profile `shouldBe` UserProfile
                { id          = uid1
                , username    = unameAliceLower
                , displayName = Just dnameAlice
                , createdAt   = t0
                }
            verifyPassword pw createdAlice.passwordHash `shouldBe` True

            -- 再オープン後に ID・ユーザー名双方で取得できる
            fetchedById <- mustRight =<< withStorage cfg (`getUserById` uid1)
            fetchedById `shouldBe` Just createdAlice
            fetchedByName <- mustRight =<< withStorage cfg (`getUserByUsername` unameAliceLower)
            fetchedByName `shouldBe` Just createdAlice

            -- 未存在ユーザーは Nothing
            missingById <- mustRight =<< withStorage cfg (`getUserById` uid2)
            missingById `shouldBe` Nothing
            missingByName <- mustRight =<< withStorage cfg (`getUserByUsername` unameBob)
            missingByName `shouldBe` Nothing

            -- 重複 ID と重複ユーザー名 (大文字小文字正規化後) はそれぞれ専用エラーで拒否する
            dupIdRes <- withStorage cfg (\ h -> createUserAt h uid1 t0 unameBob Nothing pwHash)
            dupIdRes `shouldBe` Left (UserIdAlreadyExists uid1)
            dupNameRes <- withStorage cfg (\ h -> createUserAt h uid2 t0 unameAliceLower Nothing pwHash)
            dupNameRes `shouldBe` Left (UsernameAlreadyExists unameAliceLower)

            -- display_name = Nothing かつ UUIDv4 自動発行の createUser も正常動作する
            createdBob <- mustRight =<< withStorage cfg (\ h -> createUser h unameBob Nothing pwHash)
            createdBob.profile.username `shouldBe` unameBob
            createdBob.profile.displayName `shouldBe` Nothing

    it "manages SQLite sessions across create, lookup, expiry boundary, touch, logout, user revocation, purge, and user cascade" $
        withTempDbPath "auth-sessions.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            uid <- mustRight (mkUserId "user-sess")
            missingUid <- mustRight (mkUserId "user-missing")
            uname <- mustRight (mkUsername "session_user")
            pw <- mustRight (mkPassword "password-12345")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            let t0 :: UTCTime
                t0 = utcAt 2026 11 20 10 0 0 0
                tMid :: UTCTime
                tMid = utcAt 2026 11 20 10 30 0 0
                tExp :: UTCTime
                tExp = utcAt 2026 11 20 11 0 0 0
                tExtended :: UTCTime
                tExtended = utcAt 2026 11 20 12 0 0 0
                tAfter :: UTCTime
                tAfter = utcAt 2026 11 20 12 0 0 1

            user <- mustRight =<< withStorage cfg (\ h -> createUserAt h uid t0 uname Nothing pwHash)

            -- 未存在ユーザーへのセッション作成は UserNotFound
            csrf1 <- mustRight (mkCsrfToken (Txt.replicate 43 "a"))
            csrf2 <- mustRight (mkCsrfToken (Txt.replicate 43 "b"))
            (rawTok1, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)
            let tokHash1 = hashSessionToken rawTok1

            eMissingUser <- withStorage cfg (\ h -> createSessionAt h tokHash1 missingUid csrf1 t0 tExp)
            eMissingUser `shouldBe` Left (UserNotFound missingUid)

            -- 現在時刻で作成されたセッションが lookupValidSession で取得でき、deleteSession が冪等に動作する
            mAuthLive <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok1)
            mAuthLive `shouldSatisfy` isJust
            () <- mustRight =<< withStorage cfg (`deleteSession` rawTok1)
            () <- mustRight =<< withStorage cfg (`deleteSession` rawTok1)
            mAuthAfterLogout <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok1)
            mAuthAfterLogout `shouldBe` Nothing

            -- 決定的な有効期限境界テスト: expires_at > now は有効、expires_at == now は失効
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h tokHash1 uid csrf1 t0 tExp)
            mValid <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h tokHash1 tMid)
            case mValid of
                Nothing -> expectationFailure "Expected valid session before expiry"
                Just authSess -> do
                    authSess.user `shouldBe` user.profile
                    authSess.session.csrfToken `shouldBe` csrf1
                    authSess.session.expiresAt `shouldBe` tExp

            mAtBoundary <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h tokHash1 tExp)
            mAtBoundary `shouldBe` Nothing

            -- touchSessionAt で mNewExpiresAt = Nothing の場合は expires_at を維持し last_accessed_at のみ更新する
            let tTouchOnly :: UTCTime
                tTouchOnly = utcAt 2026 11 20 10 15 0 0
            touchedOnly <- mustRight =<< withStorage cfg (\ h -> touchSessionAt h tokHash1 tTouchOnly Nothing)
            touchedOnly `shouldBe` True
            mAfterTouchOnly <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h tokHash1 tTouchOnly)
            case mAfterTouchOnly of
                Nothing -> expectationFailure "Expected session to remain valid after touch-only update"
                Just authSess -> do
                    authSess.session.lastAccessedAt `shouldBe` tTouchOnly
                    authSess.session.expiresAt `shouldBe` tExp

            -- touchSessionAt で最終アクセス時刻とスライディング失効時刻を更新できる
            touched <- mustRight =<< withStorage cfg (\ h -> touchSessionAt h tokHash1 tMid (Just tExtended))
            touched `shouldBe` True
            mExtended <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h tokHash1 tExp)
            case mExtended of
                Nothing -> expectationFailure "Expected session to remain valid after sliding expiry extension"
                Just authSess -> do
                    authSess.session.lastAccessedAt `shouldBe` tMid
                    authSess.session.expiresAt `shouldBe` tExtended

            -- 失効済みセッションの touch は False
            touchedExpired <- mustRight =<< withStorage cfg (\ h -> touchSessionAt h tokHash1 tAfter Nothing)
            touchedExpired `shouldBe` False

            -- 失効済みセッション一括削除の厳密境界 (expires_at == now は削除、expires_at > now は残存)
            (rawTok2, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)
            let tokHash2 = hashSessionToken rawTok2
            () <- mustRight =<< withStorage cfg (`deleteSessionByHash` tokHash2)
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h tokHash2 uid csrf2 t0 (addUTCTime 7200 tExtended))
            purgedCount <- mustRight =<< withStorage cfg (`purgeExpiredSessionsAt` tExtended)
            purgedCount `shouldBe` 1
            mSurviving <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h tokHash2 tExtended)
            mSurviving `shouldSatisfy` isJust

            -- ユーザー単位の一括失効 (deleteUserSessions) と purgeExpiredSessions ラッパー
            revokedCount <- mustRight =<< withStorage cfg (`deleteUserSessions` uid)
            revokedCount `shouldBe` 1
            purgedNow <- mustRight =<< withStorage cfg purgeExpiredSessions
            purgedNow `shouldBe` 0

            -- ユーザー削除時の ON DELETE CASCADE でセッションも削除される
            (rawTok3, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)
            -- sqlite-simple の withConnection には OsPath 版がないため検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "PRAGMA foreign_keys = ON"
                SQLite.execute conn "DELETE FROM users WHERE id = ?" (Only (toText uid))
                sessCount <- SQLite.query_ conn "SELECT COUNT(*) FROM sessions" :: IO [Only Int]
                sessCount `shouldBe` [Only 0]
            mAfterCascade <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok3)
            mAfterCascade `shouldBe` Nothing

    it "allows non-blocking WAL session lookups during active write locks (CGI read concurrency)" $
        withTempDbPath "auth-wal-read.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            uname <- mustRight (mkUsername "wal_reader")
            pw <- mustRight (mkPassword "password-12345")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            user <- mustRight =<< withStorage cfg (\ h -> createUser h uname Nothing pwHash)
            (rawToken, _) <- mustRight =<< withStorage cfg (\ h -> createSession h user.profile.id defaultSessionTtlSeconds)

            -- sqlite-simple の withConnection には OsPath 版がないためロック検証時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            lockAcquired <- newEmptyMVar
            releaseSignal <- newEmptyMVar
            lockDone <- newEmptyMVar
            _ <- forkIO $
                SQLite.withConnection dbStr
                    ( \ conn -> do
                        SQLite.execute_ conn "BEGIN IMMEDIATE"
                        putMVar lockAcquired (Right ())
                        takeMVar releaseSignal
                        _ <- try (SQLite.execute_ conn "ROLLBACK") :: IO (Either SQLite.SQLError ())
                        pure ()
                    )
                    `finally` ( do
                        _ <- tryPutMVar lockAcquired (Left ("Lock thread exited early" :: Text))
                        _ <- tryPutMVar lockDone ()
                        pure ()
                    )
            _ <- mustRight =<< takeMVar lockAcquired
            zeroTimeout <- mustRight (mkBusyTimeoutMs 0)
            let noWaitCfg :: StorageConfig
                noWaitCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = zeroTimeout
                    , journalMode   = defaultJournalMode
                    , quotas        = defaultUserStorageQuotas
                    }
            eLookup <- withStorage noWaitCfg (`lookupValidSession` rawToken)
            putMVar releaseSignal ()
            takeMVar lockDone
            case eLookup of
                Right (Just authSess) -> authSess.user `shouldBe` user.profile
                other                 -> expectationFailure ("Expected non-blocking WAL session lookup, got: " <> show other)

    it "returns CorruptedData when stored user or session columns violate domain invariants" $
        withTempDbPath "auth-corrupt.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            uid <- mustRight (mkUserId "user-corrupt")
            uname <- mustRight (mkUsername "corrupt_user")
            pw <- mustRight (mkPassword "password-12345")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            _ <- mustRight =<< withStorage cfg (\ h -> createUserAt h uid (utcAt 2026 11 20 8 0 0 0) uname Nothing pwHash)
            (rawToken, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)

            -- sqlite-simple の withConnection には OsPath 版がないため破損データ注入時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                -- users.username の CHECK 制約により非正規 (大文字混在) 挿入は DB レベルで拒否される
                eCheckViolation <-
                    try
                        ( SQLite.execute
                            conn
                            "UPDATE users SET username = 'Corrupt_User' WHERE id = ?"
                            (Only (toText uid))
                        ) :: IO (Either SQLite.SQLError ())
                eCheckViolation `shouldSatisfy` isLeft

                SQLite.execute conn "UPDATE users SET password_hash = 'not-a-phc-hash' WHERE id = ?" (Only (toText uid))
                SQLite.execute conn "UPDATE sessions SET csrf_token = 'bad' WHERE user_id = ?" (Only (toText uid))
            eUser <- withStorage cfg (`getUserById` uid)
            eUser `shouldSatisfy` isCorruptedData
            eSess <- withStorage cfg (`lookupValidSession` rawToken)
            eSess `shouldSatisfy` isCorruptedData

            -- CHECK 制約を回避して非正規 username が混入した場合でも、Haskell 側デコーダが CorruptedData で検出する
            withTempDbPath "auth-noncanonical-username.sqlite3" $ \ dbPath2 -> do
                let cfg2 :: StorageConfig
                    cfg2 = defaultStorageConfig dbPath2
                _ <- mustRight =<< withStorage cfg2 (\ h -> createUserAt h uid (utcAt 2026 11 20 8 0 0 0) uname Nothing pwHash)
                dbStr2 <- OS.decodeFS dbPath2
                SQLite.withConnection dbStr2 $ \ conn -> do
                    SQLite.execute_ conn "PRAGMA ignore_check_constraints = ON"
                    SQLite.execute conn "UPDATE users SET username = 'Corrupt_User' WHERE id = ?" (Only (toText uid))
                eNonCanon <- withStorage cfg2 (`getUserById` uid)
                eNonCanon `shouldSatisfy` isCorruptedData

    it "rejects legacy schema v1 and v2 databases non-destructively with LegacySchemaVersion" $ do
        withTempDbPath "legacy-v1.sqlite3" $ \ dbPath -> do
            -- sqlite-simple の withConnection には OsPath 版がないためテスト準備時のみ String へ変換する
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 1"
            anyUid <- mustRight (mkUserId "any")
            eRes <- withStorage (defaultStorageConfig dbPath) (`getUserById` anyUid)
            eRes `shouldBe` Left (LegacySchemaVersion 1 currentSchemaVersion)
        withTempDbPath "legacy-v2.sqlite3" $ \ dbPath -> do
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn ->
                SQLite.execute_ conn "PRAGMA user_version = 2"
            anyUid <- mustRight (mkUserId "any")
            eRes <- withStorage (defaultStorageConfig dbPath) (`getUserById` anyUid)
            eRes `shouldBe` Left (LegacySchemaVersion 2 currentSchemaVersion)

    it "rejects invalid session expiry timestamps on createSessionAt and touchSessionAt" $
        withInMemory $ \ storage -> do
            uid <- mustRight (mkUserId "user-ts")
            uname <- mustRight (mkUsername "time_user")
            pw <- mustRight (mkPassword "password-12345")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            let t0 :: UTCTime
                t0 = utcAt 2026 11 20 8 0 0 0
            _ <- mustRight =<< createUserAt storage uid t0 uname Nothing pwHash
            (rawToken, _) <- mustRight =<< createSession storage uid defaultSessionTtlSeconds
            csrf <- mustRight (mkCsrfToken (Txt.replicate 43 "c"))
            eBadCreate <- createSessionAt storage (hashSessionToken rawToken) uid csrf t0 t0
            eBadCreate `shouldSatisfy` isCorruptedData
            eBadTouch <- touchSessionAt storage (hashSessionToken rawToken) t0 (Just t0)
            eBadTouch `shouldSatisfy` isCorruptedData

    it "updates user password with session revocation and deletes user via storage helpers" $
        withTempDbPath "auth-admin-storage.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            uid <- mustRight (mkUserId "user-pw-upd")
            missingUid <- mustRight (mkUserId "user-pw-missing")
            uname <- mustRight (mkUsername "pw_user")
            pw1 <- mustRight (mkPassword "old-password-123")
            pw2 <- mustRight (mkPassword "new-password-456")
            h1 <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw1)
            h2 <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "fedcba0987654321" pw2)
            _ <- mustRight =<< withStorage cfg (\ h -> createUserAt h uid (utcAt 2026 11 20 8 0 0 0) uname Nothing h1)
            (rawTok, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)

            -- Missing user returns UserNotFound
            eMissingUpd <- withStorage cfg (\ h -> updateUserPassword h missingUid h2)
            eMissingUpd `shouldBe` Left (UserNotFound missingUid)
            eMissingDisp <- withStorage cfg (\ h -> updateUserDisplayName h missingUid Nothing)
            eMissingDisp `shouldBe` Left (UserNotFound missingUid)
            eMissingRot <- withStorage cfg (\ h -> changeUserPasswordAndRotateSession h missingUid h2 defaultSessionTtlSeconds)
            eMissingRot `shouldBe` Left (UserNotFound missingUid)
            eMissingDel <- withStorage cfg (`deleteUserById` missingUid)
            eMissingDel `shouldBe` Left (UserNotFound missingUid)

            -- updateUserDisplayName sets and clears display_name
            d1 <- mustRight (mkDisplayName "表示名A")
            profSet <- mustRight =<< withStorage cfg (\ h -> updateUserDisplayName h uid (Just d1))
            profSet.displayName `shouldBe` Just d1
            (rotProf, rotTok, _) <- mustRight =<< withStorage cfg (\ h ->
                changeUserPasswordAndRotateSession h uid h2 defaultSessionTtlSeconds)
            rotProf.displayName `shouldBe` Just d1
            mOldAfterRot <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok)
            mOldAfterRot `shouldBe` Nothing
            mNewAfterRot <- mustRight =<< withStorage cfg (`lookupValidSession` rotTok)
            mNewAfterRot `shouldSatisfy` isJust
            profClr <- mustRight =<< withStorage cfg (\ h -> updateUserDisplayName h uid Nothing)
            profClr.displayName `shouldBe` Nothing

            -- updateUserPassword updates hash and revokes all sessions
            () <- mustRight =<< withStorage cfg (\ h -> updateUserPassword h uid h2)
            mUser <- mustRight =<< withStorage cfg (`getUserById` uid)
            case mUser of
                Nothing -> expectationFailure "Expected user after password update"
                Just u  -> do
                    verifyPassword pw2 u.passwordHash `shouldBe` True
                    verifyPassword pw1 u.passwordHash `shouldBe` False
            mSessAfterReset <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok)
            mSessAfterReset `shouldBe` Nothing

            -- deleteUserById removes user and cascades active sessions + documents
            (rawTok2, _) <- mustRight =<< withStorage cfg (\ h -> createSession h uid defaultSessionTtlSeconds)
            createdDoc <- mustRight =<< withStorage cfg (\ h ->
                createDocument h uid defaultCreateDocumentRequest)
            () <- mustRight =<< withStorage cfg (`deleteUserById` uid)
            mAfterDel <- mustRight =<< withStorage cfg (`getUserById` uid)
            mAfterDel `shouldBe` Nothing
            mSessAfterDel <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok2)
            mSessAfterDel `shouldBe` Nothing
            eDocAfterDel <- withStorage cfg (\ h -> getDocument h uid createdDoc.id)
            eDocAfterDel `shouldBe` Left (DocumentNotFound createdDoc.id)

    it "parses and executes tamatsuzura-admin CLI commands (create-user, reset-password, delete-user, purge-sessions)" $
        withTempDbPath "auth-admin-cli.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            parseAdminArgs ["--db-path", "/tmp/a.db", "create-user", "--username", "alice", "--display-name", "Alice", "--password-stdin"]
                `shouldBe` Right AdminOptions
                    { dbPathOverride = Just "/tmp/a.db"
                    , command        = AdminCreateUser "alice" (Just "Alice") PasswordFromStdin
                    }
            parseAdminArgs ["reset-password", "--username", "alice", "--password-stdin"]
                `shouldBe` Right AdminOptions
                    { dbPathOverride = Nothing
                    , command        = AdminResetPassword "alice" PasswordFromStdin
                    }
            parseAdminArgs ["delete-user", "--username", "alice"]
                `shouldBe` Right AdminOptions
                    { dbPathOverride = Nothing
                    , command        = AdminDeleteUser "alice"
                    }
            parseAdminArgs ["purge-sessions"]
                `shouldBe` Right AdminOptions
                    { dbPathOverride = Nothing
                    , command        = AdminPurgeSessions
                    }
            -- M32 Phase 3: plaintext --password CLI flag (both space and = forms) is explicitly rejected without echoing secrets
            parseAdminArgs ["create-user", "--username", "alice", "--password", "secret123"]
                `shouldBe` Left "--password has been removed for security reasons; use --password-stdin instead"
            parseAdminArgs ["create-user", "--username", "alice", "--password=secret123"]
                `shouldBe` Left "--password has been removed for security reasons; use --password-stdin instead"
            parseAdminArgs ["reset-password", "--username", "alice", "--password", "newpass1234"]
                `shouldBe` Left "--password has been removed for security reasons; use --password-stdin instead"
            parseAdminArgs ["reset-password", "--username", "alice", "--password=newpass1234"]
                `shouldBe` Left "--password has been removed for security reasons; use --password-stdin instead"
            parseAdminArgs [] `shouldSatisfy` isLeft
            parseAdminArgs ["--db-path"] `shouldSatisfy` isLeft
            parseAdminArgs ["--db-path", "   ", "purge-sessions"] `shouldSatisfy` isLeft
            parseAdminArgs ["--db-path", "/a.db", "--db-path", "/b.db", "purge-sessions"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-sessions", "--extra"] `shouldSatisfy` isLeft
            parseAdminArgs ["create-user", "--username", "alice"] `shouldSatisfy` isLeft
            parseAdminArgs ["create-user", "--username", "alice", "--password", "a", "--password-stdin"] `shouldSatisfy` isLeft
            parseAdminArgs ["create-user", "--username", "alice", "--password-stdin", "--password-stdin"] `shouldSatisfy` isLeft
            parseAdminArgs ["create-user", "--username", "alice", "--username", "bob", "--password-stdin"] `shouldSatisfy` isLeft
            parseAdminArgs ["unknown-cmd"] `shouldSatisfy` isLeft

            -- Validation & stdin error paths
            eShortPw <- runAdminCommand cfg fastTestPasswordHashParams (pure "short77\n")
                (AdminCreateUser "valid_u" Nothing PasswordFromStdin)
            eShortPw `shouldSatisfy` isLeft
            eBadUname <- runAdminCommand cfg fastTestPasswordHashParams (pure "valid-pass-123\n")
                (AdminCreateUser "a" Nothing PasswordFromStdin)
            eBadUname `shouldSatisfy` isLeft
            eEmptyStdin <- runAdminCommand cfg fastTestPasswordHashParams (pure "")
                (AdminCreateUser "valid_u" Nothing PasswordFromStdin)
            eEmptyStdin `shouldSatisfy` isLeft
            eMultiLineStdin <- runAdminCommand cfg fastTestPasswordHashParams (pure "line1\nline2\n")
                (AdminCreateUser "valid_u" Nothing PasswordFromStdin)
            eMultiLineStdin `shouldSatisfy` isLeft
            eCtrlDisp <- runAdminCommand cfg fastTestPasswordHashParams (pure "valid-pass-123\n")
                (AdminCreateUser "valid_u" (Just "bad\nname") PasswordFromStdin)
            eCtrlDisp `shouldSatisfy` isLeft
            eResetMissing <- runAdminCommand cfg fastTestPasswordHashParams (pure "valid-pass-123\n")
                (AdminResetPassword "nobody_here" PasswordFromStdin)
            eResetMissing `shouldSatisfy` isLeft
            eDelMissing <- runAdminCommand cfg fastTestPasswordHashParams (pure "")
                (AdminDeleteUser "nobody_here")
            eDelMissing `shouldSatisfy` isLeft

            -- 1. create-user via stdin (strips trailing CRLF) & whitespace-only display-name becomes Nothing
            eCreated <- runAdminCommand cfg fastTestPasswordHashParams (pure "initial-secret-1\r\n")
                (AdminCreateUser "Admin_User" (Just "   ") PasswordFromStdin)
            createdMsg <- mustRight eCreated
            createdMsg `shouldSatisfy` Txt.isInfixOf "@admin_user"

            -- Duplicate username fails
            eDup <- runAdminCommand cfg fastTestPasswordHashParams (pure "another-secret-2\n")
                (AdminCreateUser "admin_user" Nothing PasswordFromStdin)
            eDup `shouldSatisfy` isLeft

            uname <- mustRight (mkUsername "admin_user")
            mStored <- mustRight =<< withStorage cfg (`getUserByUsername` uname)
            stored <- case mStored of
                Nothing -> fail "Expected admin_user to exist"
                Just u  -> pure u
            stored.profile.displayName `shouldBe` Nothing
            pwInit <- mustRight (mkPassword "initial-secret-1")
            verifyPassword pwInit stored.passwordHash `shouldBe` True
            (rawTok, _) <- mustRight =<< withStorage cfg (\ h -> createSession h stored.profile.id defaultSessionTtlSeconds)

            -- 2. reset-password updates hash and revokes active session
            eReset <- runAdminCommand cfg fastTestPasswordHashParams (pure "reset-secret-999\n")
                (AdminResetPassword "admin_user" PasswordFromStdin)
            _ <- mustRight eReset
            mAfterReset <- mustRight =<< withStorage cfg (`getUserByUsername` uname)
            case mAfterReset of
                Nothing -> expectationFailure "Expected admin_user after reset"
                Just u  -> do
                    pwNew <- mustRight (mkPassword "reset-secret-999")
                    verifyPassword pwNew u.passwordHash `shouldBe` True
            mSessRevoked <- mustRight =<< withStorage cfg (`lookupValidSession` rawTok)
            mSessRevoked `shouldBe` Nothing

            -- 3. purge-sessions removes expired session
            expiredTok <- mustRight (mkCsrfToken (Txt.replicate 43 "x"))
            let oldCreated :: UTCTime
                oldCreated = utcAt 2020 1 1 0 0 0 0
                oldExpiry :: UTCTime
                oldExpiry = utcAt 2020 1 2 0 0 0 0
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h (hashSessionToken rawTok) stored.profile.id expiredTok oldCreated oldExpiry)
            ePurge <- runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminPurgeSessions
            purgeMsg <- mustRight ePurge
            purgeMsg `shouldBe` "Purged 1 expired session(s)"

            -- 4. delete-user removes user and cascades active session + document
            (liveTok, _) <- mustRight =<< withStorage cfg (\ h -> createSession h stored.profile.id defaultSessionTtlSeconds)
            adminDoc <- mustRight =<< withStorage cfg (\ h ->
                createDocument h stored.profile.id defaultCreateDocumentRequest)
            eDel <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminDeleteUser "admin_user")
            _ <- mustRight eDel
            mDeleted <- mustRight =<< withStorage cfg (`getUserByUsername` uname)
            mDeleted `shouldBe` Nothing
            mLiveAfterDel <- mustRight =<< withStorage cfg (`lookupValidSession` liveTok)
            mLiveAfterDel `shouldBe` Nothing
            eAdminDocAfterDel <- withStorage cfg (\ h -> getDocument h stored.profile.id adminDoc.id)
            eAdminDocAfterDel `shouldBe` Left (DocumentNotFound adminDoc.id)

            -- 5. backup creates a readable SQLite snapshot and refuses to overwrite an existing file
            withTempDbPath "auth-admin-backup.sqlite3" $ \ backupOsPath -> do
                backupStr <- OS.decodeFS backupOsPath
                parseAdminArgs ["backup", "--output", backupStr]
                    `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminBackup backupStr }
                eBak <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminBackup backupStr)
                _ <- mustRight eBak
                mMode <- getPosixPermissionBits backupStr
                mMode `shouldBe` Just 0o600
                pragmasBak <- mustRight =<< withStorage (defaultStorageConfig backupOsPath) inspectStoragePragmas
                pragmasBak.userVersion `shouldBe` currentSchemaVersion
                SQLite.withConnection backupStr $ \ conn -> do
                    chk <- SQLite.query_ conn "PRAGMA integrity_check" :: IO [Only Text]
                    chk `shouldBe` [Only "ok"]
                eBakDup <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminBackup backupStr)
                eBakDup `shouldSatisfy` isLeft

            -- 6. M17 Phase 1 admin commands: list-users, unlock-user, purge-rate-limits, purge-trash, reset/delete rate-limit cleanup
            parseAdminArgs ["list-users"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminListUsers }
            parseAdminArgs ["unlock-user", "--username", "alice"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminUnlockUser "alice" }
            parseAdminArgs ["unlock-ip", "--ip", "203.0.113.10"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminUnlockIp "203.0.113.10" }
            parseAdminArgs ["unlock-ip", "--ip", "  "] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-rate-limits"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminPurgeRateLimits }
            parseAdminArgs ["purge-trash"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminPurgeTrash 30 }
            parseAdminArgs ["purge-trash", "--older-than-days", "7"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminPurgeTrash 7 }
            parseAdminArgs ["purge-trash", "--older-than-days", "9999"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-trash", "--user-retention"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminPurgeTrashByUserRetention }
            parseAdminArgs ["purge-trash", "--user-retention", "--user-retention"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-trash", "--user-retention", "--older-than-days", "7"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-trash", "--older-than-days", "7", "--user-retention"] `shouldSatisfy` isLeft

            _ <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "m17-secret-pass-1\n")
                (AdminCreateUser "m17_admin_u" (Just "M17 Admin") PasswordFromStdin)
            listed <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminListUsers
            listed `shouldSatisfy` Txt.isInfixOf "@m17_admin_u"

            -- Lock user via 5 failures (simple + composite keys) and verify underscore-safe isolation vs unrelated user
            let lockKey :: BackoffLimitKey
                lockKey = LoginUserOnly "m17_admin_u"
                compositeKey :: BackoffLimitKey
                compositeKey = LoginUserIp "m17_admin_u" "198.51.100.10"
                pwChangeKey :: BackoffLimitKey
                pwChangeKey = PwChangeUserIp "m17_admin_u" "198.51.100.10"
                otherLikeKey :: BackoffLimitKey
                otherLikeKey = LoginUserIp "m17xadmin_u" "198.51.100.10"
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` lockKey)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` compositeKey)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` pwChangeKey)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` otherLikeKey)) ([1 .. 5] :: [Int])
            lockedBefore <- mustRight =<< withStorage cfg (`checkLoginRateLimit` compositeKey)
            lockedBefore `shouldSatisfy` isJust
            unlockMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminUnlockUser "m17_admin_u")
            unlockMsg `shouldSatisfy` Txt.isInfixOf "cleared 3"
            lockedAfter <- mustRight =<< withStorage cfg (`checkLoginRateLimit` compositeKey)
            lockedAfter `shouldBe` Nothing
            otherStillLocked <- mustRight =<< withStorage cfg (`checkLoginRateLimit` otherLikeKey)
            otherStillLocked `shouldSatisfy` isJust

            -- M20 Phase 2: unlock-ip clears exact IP keys (including pwchange and case-insensitive IPv6)
            -- without wildcard/prefix/suffix collisions against other IPs
            let ipTarget :: Text
                ipTarget = "203.0.113.4"
                ipPrefixCollision :: Text
                ipPrefixCollision = "203.0.113.42"
                ipv6Target :: Text
                ipv6Target = "fe80::1"
                ipv6SuffixCollision :: Text
                ipv6SuffixCollision = "2001:db8:fe80::1"
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly ipTarget))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (RegisterIpOnly ipTarget))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "alice" ipTarget))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (PwChangeUserIp "alice" ipTarget))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "alice" ipPrefixCollision))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly ipv6Target))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "alice" ipv6Target))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "alice" ipv6SuffixCollision))

            unlockIpMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminUnlockIp ipTarget)
            unlockIpMsg `shouldSatisfy` Txt.isInfixOf "cleared 4"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly ipTarget)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` RegisterIpOnly ipTarget)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginUserIp "alice" ipTarget)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` PwChangeUserIp "alice" ipTarget)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginUserIp "alice" ipPrefixCollision)) >>= (`shouldSatisfy` isJust)

            unlockIpv6Msg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminUnlockIp "FE80::1")
            unlockIpv6Msg `shouldSatisfy` Txt.isInfixOf "cleared 2"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly ipv6Target)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginUserIp "alice" ipv6Target)) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginUserIp "alice" ipv6SuffixCollision)) >>= (`shouldSatisfy` isJust)

            -- M20 Phase 2: reserveRateLimitsAt enforces pre-Argon2id lockout atomically and releaseRateLimitSuccessAt
            -- does not leave an IP re-locked when a valid login succeeds after an expired IP lockout
            let tRes :: UTCTime
                tRes = utcAt 2026 3 10 14 0 0 0
                tAfterExpiry :: UTCTime
                tAfterExpiry = utcAt 2026 3 10 14 1 0 0
                rUserKey :: BackoffLimitKey
                rUserKey = LoginUserIp "burst_u" "198.51.100.77"
                rIpKey :: BackoffLimitKey
                rIpKey = LoginIpOnly "198.51.100.77"
            r1 <- mustRight =<< withStorage cfg (\ h -> reserveRateLimitsAt h [(rUserKey, 2), (rIpKey, 2)] tRes)
            r1 `shouldBe` Nothing
            r2 <- mustRight =<< withStorage cfg (\ h -> reserveRateLimitsAt h [(rUserKey, 2), (rIpKey, 2)] tRes)
            r2 `shouldBe` Nothing
            r3 <- mustRight =<< withStorage cfg (\ h -> reserveRateLimitsAt h [(rUserKey, 2), (rIpKey, 2)] tRes)
            r3 `shouldSatisfy` isJust
            -- After lock expires, next attempt reserves (count 2 -> 3, sets future locked_until), then valid login releases it
            r4 <- mustRight =<< withStorage cfg (\ h -> reserveRateLimitsAt h [(rUserKey, 2), (rIpKey, 2)] tAfterExpiry)
            r4 `shouldBe` Nothing
            () <- mustRight =<< withStorage cfg (\ h -> releaseRateLimitSuccessAt h rUserKey rIpKey tAfterExpiry)
            rUserAfter <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h rUserKey tAfterExpiry)
            rUserAfter `shouldBe` Nothing
            rIpAfter <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h rIpKey tAfterExpiry)
            rIpAfter `shouldBe` Nothing

            -- reset-password also clears active rate limits
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` lockKey)) ([1 .. 5] :: [Int])
            _ <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "m17-secret-pass-2\n")
                (AdminResetPassword "m17_admin_u" PasswordFromStdin)
            lockedAfterReset <- mustRight =<< withStorage cfg (`checkLoginRateLimit` lockKey)
            lockedAfterReset `shouldBe` Nothing

            -- purge-rate-limits removes only stale (>24h) expired records and preserves recent 1-4 failure counters
            let tStale :: UTCTime
                tStale = utcAt 2026 3 9 12 0 0 0
                tRecent :: UTCTime
                tRecent = utcAt 2026 3 10 11 0 0 0
                tBase :: UTCTime
                tBase = utcAt 2026 3 10 12 30 0 0
            _ <- mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h (LoginUserOnly "stale_u") tStale)
            _ <- mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h (LoginUserOnly "recent_u") tRecent)
            purgedRlCount <- mustRight =<< withStorage cfg (`purgeExpiredRateLimitsAt` tBase)
            purgedRlCount `shouldBe` 1
            -- recent_u still has its failure count (4 more failures trigger lockout on 5th)
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h (LoginUserOnly "recent_u") tBase)) ([1 .. 4] :: [Int])
            recentLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h (LoginUserOnly "recent_u") tBase)
            recentLocked `shouldSatisfy` isJust
            -- checkRateLimitsAt returns the maximum retry-after across multiple keys and supports custom thresholds
            rateLimitBackoffSecondsWithThreshold 20 19 `shouldBe` 0
            rateLimitBackoffSecondsWithThreshold 20 20 `shouldBe` 15
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThresholdAt h 1 (LoginUserOnly "multi_a") tBase)
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThresholdAt h 1 (LoginUserOnly "multi_b") tBase)
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThresholdAt h 1 (LoginUserOnly "multi_b") tBase)
            maxRetry <- mustRight =<< withStorage cfg (\ h -> checkRateLimitsAt h [LoginUserOnly "multi_a", LoginUserOnly "multi_b"] tBase)
            maxRetry `shouldBe` Just 30

            -- purge-trash removes old trashed docs while keeping recent trashed and active docs
            mU17 <- mustRight =<< withStorage cfg (\ h -> getUserByUsername h =<< either (fail . show) pure (mkUsername "m17_admin_u"))
            u17 <- case mU17 of
                Just u  -> pure u
                Nothing -> fail "Expected m17_admin_u"
            activeDoc <- mustRight =<< withStorage cfg (\ h -> createDocument h u17.profile.id defaultCreateDocumentRequest)
            oldDoc <- mustRight =<< withStorage cfg (\ h -> createDocument h u17.profile.id defaultCreateDocumentRequest)
            newDoc <- mustRight =<< withStorage cfg (\ h -> createDocument h u17.profile.id defaultCreateDocumentRequest)
            let tOld :: UTCTime
                tOld = utcAt 2026 1 1 0 0 0 0
                tRecentTrash :: UTCTime
                tRecentTrash = utcAt 2026 2 20 0 0 0 0
                tNow :: UTCTime
                tNow = utcAt 2026 2 25 0 0 0 0
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h u17.profile.id oldDoc.id tOld)
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h u17.profile.id newDoc.id tRecentTrash)
            purgedOld <- mustRight =<< withStorage cfg (\ h -> purgeTrashedDocumentsAt h 30 tNow)
            purgedOld `shouldBe` 1
            purgedAllMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminPurgeTrash 0)
            purgedAllMsg `shouldBe` "Purged 1 trashed document(s) (older-than-days=0)"
            -- Active document must NOT be touched by purge-trash
            _ <- mustRight =<< withStorage cfg (\ h -> getDocument h u17.profile.id activeDoc.id)
            -- M71 Phase 1: purge-trash --user-retention respects per-user trash_retention_days
            oldForRetDoc <- mustRight =<< withStorage cfg (\ h -> createDocument h u17.profile.id defaultCreateDocumentRequest)
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h u17.profile.id oldForRetDoc.id tOld)
            ret7 <- mustRight (mkTrashRetentionDays 7)
            _ <- mustRight =<< withStorage cfg (\ h -> updateUserTrashRetentionAt h u17.profile.id (Just ret7) tOld)
            purgedUserRetMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminPurgeTrashByUserRetention
            purgedUserRetMsg `shouldBe` "Purged 1 trashed document(s) (mode=user-retention)"

            -- delete-user cleans remaining rate-limit records
            mapM_ (\ _ -> mustRight =<< withStorage cfg (`recordLoginFailure` lockKey)) ([1 .. 5] :: [Int])
            _ <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminDeleteUser "m17_admin_u")
            lockedAfterDel <- mustRight =<< withStorage cfg (`checkLoginRateLimit` lockKey)
            lockedAfterDel `shouldBe` Nothing

    it "supports DELETE journal mode and SQLite login rate-limit backoff" $
        withTempDbPath "auth-m13-p3.sqlite3" $ \ dbPath -> do
            let baseCfg :: StorageConfig
                baseCfg = defaultStorageConfig dbPath
            unameV5 <- mustRight (mkUsername "v5_survivor")
            pwV5 <- mustRight (mkPassword "v5-secret-pass-1")
            hV5 <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pwV5)
            createdV5 <- mustRight =<< withStorage baseCfg (\ h -> createUser h unameV5 Nothing hV5)

            -- Reopen in DELETE journal mode: preserves user and operates cleanly on structured rate-limit tables
            let delCfg :: StorageConfig
                delCfg = StorageConfig
                    { target        = StorageFile dbPath
                    , busyTimeoutMs = defaultBusyTimeoutMs
                    , journalMode   = JournalDelete
                    , quotas        = defaultUserStorageQuotas
                    }
            pragmas <- mustRight =<< withStorage delCfg inspectStoragePragmas
            pragmas.journalMode `shouldBe` "delete"
            pragmas.userVersion `shouldBe` currentSchemaVersion
            mSurvivor <- mustRight =<< withStorage delCfg (`getUserById` createdV5.profile.id)
            mSurvivor `shouldBe` Just createdV5

            -- Backoff progression: 1..4 -> 0s, 5 -> 15s, 6 -> 30s, 11+ -> 900s
            loginRateLimitBackoffSeconds 4 `shouldBe` 0
            loginRateLimitBackoffSeconds 5 `shouldBe` 15
            loginRateLimitBackoffSeconds 6 `shouldBe` 30
            loginRateLimitBackoffSeconds 15 `shouldBe` 900

            let t0 :: UTCTime
                t0 = utcAt 2026 11 23 10 0 0 0
                bobKey :: BackoffLimitKey
                bobKey = LoginUserOnly "bob"
            mapM_ (\ _ -> mustRight =<< withStorage delCfg (\ h -> recordLoginFailureAt h bobKey t0)) ([1 .. 4] :: [Int])
            mBeforeLock <- mustRight =<< withStorage delCfg (\ h -> checkLoginRateLimitAt h bobKey t0)
            mBeforeLock `shouldBe` Nothing

            b5 <- mustRight =<< withStorage delCfg (\ h -> recordLoginFailureAt h bobKey t0)
            b5 `shouldBe` 15
            mLocked <- mustRight =<< withStorage delCfg (\ h -> checkLoginRateLimitAt h bobKey (addUTCTime 5 t0))
            mLocked `shouldBe` Just 10
            mAfterExp <- mustRight =<< withStorage delCfg (\ h -> checkLoginRateLimitAt h bobKey (addUTCTime 16 t0))
            mAfterExp `shouldBe` Nothing

            () <- mustRight =<< withStorage delCfg (`clearLoginRateLimit` bobKey)
            mCleared <- mustRight =<< withStorage delCfg (\ h -> checkLoginRateLimitAt h bobKey t0)
            mCleared `shouldBe` Nothing

    it "M22 Phase 1: protects newly created SQLite DBs with 0600 (preserving existing mode), rejects non-existent DBs in non-create admin commands, and normalizes IPv6" $
        withTempDbPath "m22-p1.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath

            -- Non-create-user admin commands (including backup) reject missing DB without silently creating files
            eMissingList <- runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminListUsers
            eMissingList `shouldSatisfy` isLeft
            existsAfterList <- DirOS.doesFileExist dbPath
            existsAfterList `shouldBe` False

            eMissingUnlock <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminUnlockIp "198.51.100.1")
            eMissingUnlock `shouldSatisfy` isLeft
            existsAfterUnlock <- DirOS.doesFileExist dbPath
            existsAfterUnlock `shouldBe` False

            -- backup 出力パスも OsPath から境界で String へデコードして渡す
            backupPath <- (OS.takeDirectory dbPath OS.</>) <$> OS.encodeFS "m22-missing-backup.sqlite3"
            backupPathStr <- OS.decodeFS backupPath
            eMissingBackup <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminBackup backupPathStr)
            eMissingBackup `shouldSatisfy` isLeft
            existsAfterBackup <- DirOS.doesFileExist dbPath
            existsAfterBackup `shouldBe` False
            backupExists <- DirOS.doesFileExist backupPath
            backupExists `shouldBe` False

            -- create-user (withStorage path) initializes the new DB and protects it with 0600 on POSIX
            _ <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "m22-secret-pass!\n")
                (AdminCreateUser "m22_user" (Just "M22") PasswordFromStdin)
            -- getPosixPermissionBits / setPosixPermissionBits は FilePath を取るため境界で String へデコードする
            dbPathStr <- OS.decodeFS dbPath
            mMode <- getPosixPermissionBits dbPathStr
            case mMode of
                Nothing   -> pure ()
                Just bits -> do
                    bits `shouldBe` 0o600
                    -- Existing shared-group DB permissions (e.g. 0660) must be preserved across reopen
                    setPosixPermissionBits dbPathStr 0o660
                    _ <- mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly "198.51.100.99")
                    mAfterWithStorage <- getPosixPermissionBits dbPathStr
                    mAfterWithStorage `shouldBe` Just 0o660
                    _ <- withRequestStorage cfg (\ runner -> mustRight =<< runStorageWith runner (`checkLoginRateLimit` LoginIpOnly "198.51.100.99"))
                    mAfterReqStorage <- getPosixPermissionBits dbPathStr
                    mAfterReqStorage `shouldBe` Just 0o660

            -- withRequestStorage path also protects a newly created DB with 0600 on POSIX
            reqDbPath <- (OS.takeDirectory dbPath OS.</>) <$> OS.encodeFS "m22-req.sqlite3"
            let reqCfg :: StorageConfig
                reqCfg = defaultStorageConfig reqDbPath
            _ <- withRequestStorage reqCfg (\ runner -> mustRight =<< runStorageWith runner (`checkLoginRateLimit` LoginIpOnly "198.51.100.99"))
            reqDbPathStr <- OS.decodeFS reqDbPath
            mReqMode <- getPosixPermissionBits reqDbPathStr
            case mReqMode of
                Nothing   -> pure ()
                Just bits -> bits `shouldBe` 0o600

            -- RFC 5952 IPv6 normalization: expanded, bracketed, uppercase, tie-break, all-zero, single-zero, and invalid forms
            normalizeIpAddress "2001:0DB8:0000:0000:0000:0000:0000:0001" `shouldBe` "2001:db8::1"
            normalizeIpAddress "[FE80:0:0:0::0001]" `shouldBe` "fe80::1"
            normalizeIpAddress "2001:db8:0:0:1:0:0:1" `shouldBe` "2001:db8::1:0:0:1"
            normalizeIpAddress "0:0:0:0:0:0:0:0" `shouldBe` "::"
            normalizeIpAddress "2001:db8::1:1:1:1:1" `shouldBe` "2001:db8:0:1:1:1:1:1"
            normalizeIpAddress "2001:db8:0:1:1:1:1:1" `shouldBe` "2001:db8:0:1:1:1:1:1"
            normalizeIpAddress "::ffff:192.0.2.1" `shouldBe` "192.0.2.1"
            normalizeIpAddress "198.51.100.5" `shouldBe` "198.51.100.5"
            -- Invalid IPv6 forms (IPv4 left of ::, triple colon) must not be rewritten into another valid address
            normalizeIpAddress "192.0.2.1::1" `shouldBe` "192.0.2.1::1"
            normalizeIpAddress ":::" `shouldBe` ":::"

            -- resolveClientIp normalizes X-Forwarded-For IPv6 addresses to the same RFC 5952 canonical form
            let ipv6Req :: Wai.Request
                ipv6Req = Wai.defaultRequest
                    { Wai.requestHeaders = [("X-Forwarded-For", "[2001:0DB8:0000:0000:0000:0000:0000:0001]:44321")] }
            resolveClientIp True ipv6Req `shouldBe` "2001:db8::1"

            -- parseAdminArgs normalizes --ip on unlock-ip, enforces structured option rules (M77 RF-SRV-06), and parseWarpArgs returns ConfigUsageError on unknown flag
            case parseAdminArgs ["unlock-ip", "--ip", "[2001:0DB8:0000:0000:0000:0000:0000:0001]"] of
                Right opts -> opts.command `shouldBe` AdminUnlockIp "2001:db8::1"
                Left err   -> expectationFailure ("Unexpected parseAdminArgs error: " <> Txt.unpack err)
            parseAdminArgs ["create-user", "--username"] `shouldSatisfy` isLeft
            parseAdminArgs ["backup", "--output"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-trash", "--older-than-days", "7", "--user-retention"] `shouldSatisfy` isLeft
            parseAdminArgs ["purge-trash", "--user-retention", "--older-than-days", "7"] `shouldSatisfy` isLeft
            parseWarpArgs ["--unknown"] `shouldBe` Left (ConfigUsageError warpUsageText)

            -- unlock-ip matches normalized IPv6 records regardless of input representation
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly "2001:db8::1"))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "m22_user" "2001:db8::1"))
            unlockMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "")
                (AdminUnlockIp "[2001:0DB8:0000:0000:0000:0000:0000:0001]")
            unlockMsg `shouldSatisfy` Txt.isInfixOf "cleared 2"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly "2001:db8::1")) >>= (`shouldBe` Nothing)

    it "M32 Phase 1: enforces IPv6 /64 bucketing, strict IP validation, Argon2id burst caps, session caps, concurrent lock-reset safety, and admin unlock parity" $
        withTempDbPath "m32-p1.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath

            -- Strict IP parsing rejects malformed IPv6 and leading-zero IPv4, and unmaps ::ffff:a.b.c.d
            parseCanonicalIp ":::::::" `shouldBe` Nothing
            parseCanonicalIp "1::2::3" `shouldBe` Nothing
            parseCanonicalIp "001.2.3.4" `shouldBe` Nothing
            parseCanonicalIp "192.0.2.1::1" `shouldBe` Nothing
            parseCanonicalIp "[192.0.2.1]" `shouldBe` Nothing
            parseCanonicalIp "::ffff:192.0.2.1" `shouldBe` Just "192.0.2.1"
            parseCanonicalIp "::ffff:c000:0201" `shouldBe` Just "192.0.2.1"

            let badIpv6Req :: Wai.Request
                badIpv6Req = Wai.defaultRequest
                    { Wai.requestHeaders = [("X-Forwarded-For", ":::::::")] }
                unclosedBracketReq :: Wai.Request
                unclosedBracketReq = Wai.defaultRequest
                    { Wai.requestHeaders = [("X-Forwarded-For", "[::1")] }
                trailingJunkReq :: Wai.Request
                trailingJunkReq = Wai.defaultRequest
                    { Wai.requestHeaders = [("X-Forwarded-For", "[::1]junk")] }
                badPortReq :: Wai.Request
                badPortReq = Wai.defaultRequest
                    { Wai.requestHeaders = [("X-Forwarded-For", "192.0.2.1:notaport")] }
            resolveClientIp True badIpv6Req `shouldBe` "0.0.0.0"
            resolveClientIp True unclosedBracketReq `shouldBe` "0.0.0.0"
            resolveClientIp True trailingJunkReq `shouldBe` "0.0.0.0"
            resolveClientIp True badPortReq `shouldBe` "0.0.0.0"

            -- IPv6 /64, /56, non-byte-aligned /49, and /128 bucketing
            prefix49 <- mustRight (mkIpv6RateLimitPrefixBits 49)
            prefix56 <- mustRight (mkIpv6RateLimitPrefixBits 56)
            prefix128 <- mustRight (mkIpv6RateLimitPrefixBits 128)
            rateLimitIpBucket defaultIpv6RateLimitPrefixBits "2001:db8:abcd:1234::1"
                `shouldBe` "2001:db8:abcd:1234::/64"
            rateLimitIpBucket defaultIpv6RateLimitPrefixBits "2001:db8:abcd:1234:ffff:eeee:dddd:cccc"
                `shouldBe` "2001:db8:abcd:1234::/64"
            rateLimitIpBucket prefix49 "2001:db8:abcd:ffff::1"
                `shouldBe` "2001:db8:abcd:8000::/49"
            rateLimitIpBucket prefix56 "2001:db8:abcd:1234::1"
                `shouldBe` "2001:db8:abcd:1200::/56"
            rateLimitIpBucket prefix128 "2001:db8:abcd:1234::1"
                `shouldBe` "2001:db8:abcd:1234::1"
            rateLimitIpBucket defaultIpv6RateLimitPrefixBits "::ffff:198.51.100.7"
                `shouldBe` "198.51.100.7"

            -- Concurrent lock-reset race & NAT updated_at preservation
            let tBase :: UTCTime
                tBase = utcAt 2026 5 1 10 0 0 0
                tLater :: UTCTime
                tLater = addUTCTime 30 tBase
                tConcurrent :: UTCTime
                tConcurrent = addUTCTime 31 tBase
                ipKey :: BackoffLimitKey
                ipKey = LoginIpOnly "198.51.100.88"
                uKey :: BackoffLimitKey
                uKey = LoginUserIp "alice" "198.51.100.88"
            -- Seed 2 prior failures at tBase (threshold=2 -> locked until tBase+15s)
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKey, 2)] [] Nothing tBase)
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKey, 2)] [] Nothing tBase)
            -- After lock expires at tLater, Request A reserves (count 2->3, locked until tLater+30s)
            eResA <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(uKey, 5), (ipKey, 2)] [] (Just ipKey) tLater)
            receiptA <- case eResA of
                Right (Just rcpt) -> pure rcpt
                other -> fail ("Expected receipt, got: " <> show other)
            receiptA.previousUpdatedAt `shouldBe` Just tBase
            -- Simulate concurrent failure B extending locked_until further into the future
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThresholdAt h 2 ipKey (addUTCTime 40 tConcurrent))
            -- Request A succeeds and releases: must NOT wipe out B's active lock (curCnt=4 -> 3 >= 2 && curLocked > writtenLockedUntil)
            () <- mustRight =<< withStorage cfg (\ h -> releaseAuthSuccessAt h [uKey] (Just receiptA) tConcurrent)
            mStillLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h ipKey tConcurrent)
            mStillLocked `shouldSatisfy` isJust

            -- When curLocked > writtenLockedUntil BUT nextCnt < threshold, releaseAuthSuccessAt unlocks
            let ipKeyBelow :: BackoffLimitKey
                ipKeyBelow = LoginIpOnly "198.51.100.87"
            eResBelow <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKeyBelow, 2)] [] (Just ipKeyBelow) tBase)
            receiptBelow <- case eResBelow of
                Right (Just rcpt) -> pure rcpt
                other -> fail ("Expected receiptBelow, got: " <> show other)
            -- Concurrent failure pushes count 1->2 and sets locked_until = tBase + 15s (> writtenLockedUntil = tBase)
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThresholdAt h 2 ipKeyBelow (addUTCTime 1 tBase))
            -- Request 1 succeeds: count drops 2->1 (< threshold=2), so tentative lock is lifted
            () <- mustRight =<< withStorage cfg (\ h -> releaseAuthSuccessAt h [] (Just receiptBelow) (addUTCTime 2 tBase))
            mBelowUnlocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h ipKeyBelow (addUTCTime 2 tBase))
            mBelowUnlocked `shouldBe` Nothing

            -- When NO concurrent failure occurs, releaseAuthSuccessAt unlocks tentative lock and restores previousUpdatedAt
            let ipKeyNat :: BackoffLimitKey
                ipKeyNat = LoginIpOnly "198.51.100.89"
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKeyNat, 2)] [] Nothing tBase)
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKeyNat, 2)] [] Nothing tBase)
            eResNat <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(ipKeyNat, 2)] [] (Just ipKeyNat) tLater)
            receiptNat <- case eResNat of
                Right (Just rcpt) -> pure rcpt
                other -> fail ("Expected NAT receipt, got: " <> show other)
            () <- mustRight =<< withStorage cfg (\ h -> releaseAuthSuccessAt h [] (Just receiptNat) tLater)
            mNatLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h ipKeyNat tLater)
            mNatLocked `shouldBe` Nothing
            -- 24h after tBase (not tLater!), stale NAT row is purged cleanly because updated_at was restored to tBase
            purgedNat <- mustRight =<< withStorage cfg (\ h -> purgeExpiredRateLimitsAt h (addUTCTime 86401 tBase))
            purgedNat `shouldSatisfy` (>= 1)

            -- Success-independent Argon2id burst limit is NOT cleared by releaseAuthSuccessAt
            let burstSpec :: BurstLimitSpec
                burstSpec = BurstLimitSpec { burstKey = Argon2UserBurst "burst_bob", maxRequests = 2, windowSeconds = 60 }
            bRes1 <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [] [burstSpec] Nothing tBase)
            bRes1 `shouldSatisfy` either (const False) (const True)
            () <- mustRight =<< withStorage cfg (\ h -> releaseAuthSuccessAt h [LoginUserIp "burst_bob" "198.51.100.1"] Nothing tBase)
            bRes2 <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [] [burstSpec] Nothing (addUTCTime 1 tBase))
            bRes2 `shouldSatisfy` either (const False) (const True)
            bRes3 <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [] [burstSpec] Nothing (addUTCTime 2 tBase))
            bRes3 `shouldSatisfy` isLeft
            -- After 60s window passes, burst window resets
            bRes4 <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [] [burstSpec] Nothing (addUTCTime 61 tBase))
            bRes4 `shouldSatisfy` either (const False) (const True)

            -- Slow distributed failures spaced across separate 60s windows still trigger IP-independent login-user threshold (20)
            let slowUserKey :: BackoffLimitKey
                slowUserKey = LoginUserOnly "slow_dist_victim"
                slowBurst :: BurstLimitSpec
                slowBurst = BurstLimitSpec { burstKey = Argon2UserBurst "slow_dist_victim", maxRequests = 15, windowSeconds = 60 }
            mapM_ (\ i -> do
                let ti :: UTCTime
                    ti = addUTCTime (fromIntegral (i * 10)) tBase
                resSlow <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(slowUserKey, 20)] [slowBurst] Nothing ti)
                resSlow `shouldSatisfy` either (const False) (const True)
                ) ([0 .. 19] :: [Int])
            resSlow21 <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimitsAt h [(slowUserKey, 20)] [slowBurst] Nothing (addUTCTime 195 tBase))
            resSlow21 `shouldSatisfy` isLeft

            -- Per-user active session cap evicts oldest last_accessed_at session
            unameCap <- mustRight (mkUsername "cap_user")
            pwCap <- mustRight (mkPassword "cap-secret-pass-1")
            hashCap <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pwCap)
            storedCap <- mustRight =<< withStorage cfg (\ h -> createUser h unameCap Nothing hashCap)
            cap2 <- mustRight (mkMaxSessionsPerUser 2)
            csrf1 <- mustRight (mkCsrfToken (Txt.replicate 43 "1"))
            csrf2 <- mustRight (mkCsrfToken (Txt.replicate 43 "2"))
            csrf3 <- mustRight (mkCsrfToken (Txt.replicate 43 "3"))
            sTok1 <- mustRight (mkSessionToken (Txt.replicate 43 "a"))
            sTok2 <- mustRight (mkSessionToken (Txt.replicate 43 "b"))
            sTok3 <- mustRight (mkSessionToken (Txt.replicate 43 "c"))
            let tS1 :: UTCTime
                tS1 = utcAt 2026 6 1 10 0 0 0
                tS2 :: UTCTime
                tS2 = addUTCTime 10 tS1
                tS3 :: UTCTime
                tS3 = addUTCTime 20 tS1
                tExp :: UTCTime
                tExp = addUTCTime 3600 tS1
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionWithLimitAt h cap2 (hashSessionToken sTok1) storedCap.profile.id csrf1 tS1 tExp)
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionWithLimitAt h cap2 (hashSessionToken sTok2) storedCap.profile.id csrf2 tS2 tExp)
            -- Touch session 1 at tS2+5 so session 2 becomes the oldest last_accessed_at
            _ <- mustRight =<< withStorage cfg (\ h -> touchSessionAt h (hashSessionToken sTok1) (addUTCTime 5 tS2) Nothing)
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionWithLimitAt h cap2 (hashSessionToken sTok3) storedCap.profile.id csrf3 tS3 tExp)
            mLookup1 <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h (hashSessionToken sTok1) tS3)
            mLookup2 <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h (hashSessionToken sTok2) tS3)
            mLookup3 <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h (hashSessionToken sTok3) tS3)
            mLookup1 `shouldSatisfy` isJust
            mLookup2 `shouldBe` Nothing
            mLookup3 `shouldSatisfy` isJust

            -- Admin unlock-ip clears IPv6 /64 (and /56) bucket keys across BOTH auth_backoff_limits and auth_burst_limits;
            -- unlock-user clears login-user/pwchange-user/argon2-user across both tables
            let v6Bucket56 :: Text
                v6Bucket56 = "2001:db8:abcd:1200::/56"
                v6IpBurst :: BurstLimitSpec
                v6IpBurst = BurstLimitSpec { burstKey = Argon2IpBurst v6Bucket56, maxRequests = 1, windowSeconds = 60 }
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly v6Bucket56))
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimits h [] [v6IpBurst] Nothing)
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserIp "cap_user" v6Bucket56))
            unlock56Msg <- mustRight =<< runAdminCommandWithPrefix cfg fastTestPasswordHashParams prefix56 (pure "")
                (AdminUnlockIp "2001:db8:abcd:1299::42")
            unlock56Msg `shouldSatisfy` Txt.isInfixOf "cleared 3"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly v6Bucket56)) >>= (`shouldBe` Nothing)
            bAfterUnlockIp <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimits h [] [v6IpBurst] Nothing)
            bAfterUnlockIp `shouldSatisfy` either (const False) (const True)

            -- Direct CIDR unlock works end-to-end via parseAdminArgs + runAdminCommand, including ::ffff:a.b.c.d/128
            let v6Bucket64 :: Text
                v6Bucket64 = "2001:db8:1111:2222::/64"
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly v6Bucket64))
            cidrOpts <- mustRight (parseAdminArgs ["unlock-ip", "--ip", "2001:db8:1111:2222::/64"])
            cidrMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") cidrOpts.command
            cidrMsg `shouldSatisfy` Txt.isInfixOf "cleared 1"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginIpOnly v6Bucket64)) >>= (`shouldBe` Nothing)

            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginIpOnly "192.0.2.1"))
            clearedMappedCidr <- mustRight =<< withStorage cfg (\ h -> unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits h "::ffff:192.0.2.1/128")
            clearedMappedCidr `shouldBe` 1

            -- unlock-user clears IP-independent login-user / pwchange-user / argon2-user keys across both tables
            let capUserBurst :: BurstLimitSpec
                capUserBurst = BurstLimitSpec { burstKey = Argon2UserBurst "cap_user", maxRequests = 1, windowSeconds = 60 }
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (LoginUserOnly "cap_user"))
            _ <- mustRight =<< withStorage cfg (\ h -> recordRateLimitFailureWithThreshold h 1 (PwChangeUserOnly "cap_user"))
            _ <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimits h [] [capUserBurst] Nothing)
            unlockCapMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminUnlockUser "cap_user")
            unlockCapMsg `shouldSatisfy` Txt.isInfixOf "cleared 3"
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` LoginUserOnly "cap_user")) >>= (`shouldBe` Nothing)
            (mustRight =<< withStorage cfg (`checkLoginRateLimit` PwChangeUserOnly "cap_user")) >>= (`shouldBe` Nothing)
            bAfterUnlockUser <- mustRight =<< withStorage cfg (\ h -> reserveAuthLimits h [] [capUserBurst] Nothing)
            bAfterUnlockUser `shouldSatisfy` either (const False) (const True)

    it "M64 Phase 3: supports admin recalculate-storage CLI subcommand and repairs drifted storage counters" $
        withTempDbPath "m64-admin-recalc.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            adminUsageText `shouldSatisfy` Txt.isInfixOf "recalculate-storage"
            parseAdminArgs ["recalculate-storage"] `shouldBe`
                Right AdminOptions { dbPathOverride = Nothing, command = AdminRecalculateStorage }
            parseAdminArgs ["--db-path", "custom.sqlite3", "recalculate-storage"] `shouldBe`
                Right AdminOptions { dbPathOverride = Just "custom.sqlite3", command = AdminRecalculateStorage }
            parseAdminArgs ["recalculate-storage", "unexpected"] `shouldSatisfy` isLeft

            uname <- mustRight (mkUsername "recalc_user")
            pw <- mustRight (mkPassword "recalc-secret-pass-1")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            stored <- mustRight =<< withStorage cfg (\ h -> createUser h uname Nothing pwHash)
            _ <- mustRight =<< withStorage cfg (\ h -> createDocument h stored.profile.id defaultCreateDocumentRequest)

            -- Introduce drift in both documents.storage_bytes and user_storage_usage
            dbStr <- OS.decodeFS dbPath
            SQLite.withConnection dbStr $ \ conn -> do
                SQLite.execute_ conn "UPDATE documents SET storage_bytes = 12345"
                SQLite.execute_ conn "UPDATE user_storage_usage SET active_bytes = 777"

            msg1 <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminRecalculateStorage
            msg1 `shouldBe` "Recalculated storage usage for 1 user(s) / 1 document(s) (repaired 1 drifted user(s), 1 drifted document(s))"

            msg2 <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminRecalculateStorage
            msg2 `shouldBe` "Recalculated storage usage for 1 user(s) / 1 document(s) (repaired 0 drifted user(s), 0 drifted document(s))"

    it "M92 Phase 1: supports admin storage-usage CLI subcommand ranking per-document storage including past revisions" $
        withTempDbPath "m92-admin-storage-usage.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            adminUsageText `shouldSatisfy` Txt.isInfixOf "storage-usage"
            parseAdminArgs ["storage-usage"] `shouldBe`
                Right AdminOptions { dbPathOverride = Nothing, command = AdminStorageUsage Nothing StatusAll defaultListLimitValue }
            Right lim10 <- pure (mkListLimit 10)
            parseAdminArgs ["storage-usage", "--username", "alice", "--status", "trashed", "--limit", "10"] `shouldBe`
                Right AdminOptions { dbPathOverride = Nothing, command = AdminStorageUsage (Just "alice") StatusTrashed lim10 }
            parseAdminArgs ["storage-usage", "--limit", "0"] `shouldSatisfy` isLeft
            parseAdminArgs ["storage-usage", "--limit", "18446744073709551626"] `shouldSatisfy` isLeft
            parseAdminArgs ["storage-usage", "--status", "invalid"] `shouldSatisfy` isLeft
            parseAdminArgs ["storage-usage", "--limit", "10", "--limit", "20"] `shouldSatisfy` isLeft

            aliceName <- mustRight (mkUsername "m92_cli_alice")
            bobName   <- mustRight (mkUsername "m92_cli_bob")
            pw <- mustRight (mkPassword "m92-secret-pass-1")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            alice <- mustRight =<< withStorage cfg (\ h -> createUser h aliceName Nothing pwHash)
            bob   <- mustRight =<< withStorage cfg (\ h -> createUser h bobName Nothing pwHash)

            -- Empty DB reports documents_detail=none
            emptyOut <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminStorageUsage Nothing StatusAll defaultListLimitValue)
            emptyOut `shouldBe` "documents=0/0 total_storage_bytes=0 status=all\ndocuments_detail=none"

            -- Alice doc 1: starts large (20 KiB), then edited down to tiny body (10 B) so past revisions dominate!
            tHist <- mustRight (mkDocumentTitle "Heavy History Doc")
            tSmall <- mustRight (mkDocumentTitle "Small Active Doc")
            tTrash <- mustRight (mkDocumentTitle "Trashed Medium Doc")
            let mkReq :: DocumentTitle -> Text -> CreateDocumentRequest
                mkReq ttl bodyTxt = CreateDocumentRequest
                    { title         = ttl
                    , body          = DocumentBody bodyTxt
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = False
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            docHist <- mustRight =<< withStorage cfg (\ h -> createDocument h alice.profile.id (mkReq tHist (Txt.replicate 20000 "a")))
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocument h alice.profile.id docHist.id UpdateDocumentRequest
                { title         = tHist
                , body          = DocumentBody "tiny body"
                , format        = docHist.format
                , folder        = docHist.folder
                , tags          = docHist.tags
                , isPinned      = Just docHist.isPinned
                , baseRevision  = Just docHist.revision
                , baseUpdatedAt = Nothing
                , revisionNote  = Nothing
                , snapshotLabel = Nothing
                })
            _ <- mustRight =<< withStorage cfg (\ h -> createDocument h alice.profile.id (mkReq tSmall "small"))
            docTrash <- mustRight =<< withStorage cfg (\ h -> createDocument h bob.profile.id (mkReq tTrash (Txt.replicate 4000 "b")))
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocument h bob.profile.id docTrash.id)

            -- All users ranking: Heavy History Doc (rev 2, large history_bytes) must rank #1 ahead of Bob's trashed 4 KiB doc
            allOut <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminStorageUsage Nothing StatusAll defaultListLimitValue)
            let outLines :: [Text]
                outLines = Txt.lines allOut
            length outLines `shouldBe` 4
            case outLines of
                (hdr : firstRow : secondRow : thirdRow : _) -> do
                    hdr `shouldSatisfy` Txt.isPrefixOf "documents=3/3 "
                    hdr `shouldSatisfy` Txt.isInfixOf "status=all"
                    firstRow `shouldSatisfy` Txt.isPrefixOf "@m92_cli_alice\t"
                    firstRow `shouldSatisfy` Txt.isInfixOf "revisions=2\t"
                    firstRow `shouldSatisfy` Txt.isInfixOf "title=Heavy History Doc"
                    secondRow `shouldSatisfy` Txt.isPrefixOf "@m92_cli_bob\t"
                    secondRow `shouldSatisfy` Txt.isInfixOf "status=trashed\t"
                    thirdRow `shouldSatisfy` Txt.isInfixOf "title=Small Active Doc"
                _ -> expectationFailure ("Unexpected storage-usage output: " <> Txt.unpack allOut)

            -- Scoped by --username and --status active / trashed
            Right lim1 <- pure (mkListLimit 1)
            aliceTop1 <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminStorageUsage (Just "m92_cli_alice") StatusActive lim1)
            aliceTop1 `shouldSatisfy` Txt.isPrefixOf "documents=1/2 "
            aliceTop1 `shouldSatisfy` Txt.isInfixOf "user=@m92_cli_alice"
            aliceTop1 `shouldSatisfy` Txt.isInfixOf "title=Heavy History Doc"

            trashedOut <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminStorageUsage Nothing StatusTrashed defaultListLimitValue)
            trashedOut `shouldSatisfy` Txt.isPrefixOf "documents=1/1 "
            trashedOut `shouldSatisfy` Txt.isInfixOf "status=trashed"
            trashedOut `shouldSatisfy` Txt.isInfixOf "title=Trashed Medium Doc"

            eMissing <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminStorageUsage (Just "no_such_user") StatusAll defaultListLimitValue)
            eMissing `shouldSatisfy` isLeft

    it "M93 Phase 1: supports admin prune-revisions CLI parsing, dry-run, keep-latest, older-than-days, scoping, vacuum, and exact storage accounting" $
        withTempDbPath "m93-admin-prune-revisions.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
                t0 :: UTCTime
                t0 = utcAt 2026 11 1 10 0 0 0
                t1 :: UTCTime
                t1 = utcAt 2026 11 10 10 0 0 0
                t2 :: UTCTime
                t2 = utcAt 2026 12 20 10 0 0 0
                t3 :: UTCTime
                t3 = utcAt 2026 12 28 10 0 0 0
                tNow :: UTCTime
                tNow = utcAt 2026 12 30 10 0 0 0

            adminUsageText `shouldSatisfy` Txt.isInfixOf "prune-revisions"
            k1 <- mustRight (mkPruneKeepLatest 1)
            k2 <- mustRight (mkPruneKeepLatest 2)
            d30 <- mustRight (mkPositiveInt 30)
            parseAdminArgs ["prune-revisions", "--keep-latest", "2"] `shouldBe`
                Right (AdminOptions Nothing (AdminPruneRevisions (AdminPruneKeepLatest k2) Nothing Nothing StatusAll False False))
            parseAdminArgs ["prune-revisions", "--older-than-days", "30", "--username", "alice", "--document-id", "doc-1", "--status", "active", "--dry-run"] `shouldBe`
                Right (AdminOptions Nothing (AdminPruneRevisions (AdminPruneOlderThanDays d30) (Just "alice") (Just "doc-1") StatusActive True False))
            parseAdminArgs ["prune-revisions", "--keep-latest", "1", "--vacuum"] `shouldBe`
                Right (AdminOptions Nothing (AdminPruneRevisions (AdminPruneKeepLatest k1) Nothing Nothing StatusAll False True))
            parseAdminArgs ["prune-revisions"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--keep-latest", "2", "--older-than-days", "10"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--keep-latest", "0"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--keep-latest", "18446744073709551626"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--older-than-days", "0"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--older-than-days", "3651"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--keep-latest", "1", "--dry-run", "--vacuum"] `shouldSatisfy` isLeft
            parseAdminArgs ["prune-revisions", "--keep-latest", "1", "--status", "invalid"] `shouldSatisfy` isLeft

            unameAlice <- mustRight (mkUsername "m93_cli_alice")
            unameBob <- mustRight (mkUsername "m93_cli_bob")
            pw <- mustRight (mkPassword "m93-cli-pass-1")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            alice <- mustRight =<< withStorage cfg (\ h -> createUser h unameAlice Nothing pwHash)
            bob <- mustRight =<< withStorage cfg (\ h -> createUser h unameBob Nothing pwHash)

            docAlice <- mustRight (mkDocumentId "m93-doc-alice")
            docBob <- mustRight (mkDocumentId "m93-doc-bob")
            ttlA <- mustRight (mkDocumentTitle "Alice Big History")
            ttlB <- mustRight (mkDocumentTitle "Bob Big History")
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h alice.profile.id docAlice t0 CreateDocumentRequest
                { title = ttlA, body = DocumentBody (Txt.replicate 2000 "a" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = False, revisionNote = Nothing, snapshotLabel = Nothing })
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice.profile.id docAlice t1 UpdateDocumentRequest
                { title = ttlA, body = DocumentBody (Txt.replicate 2000 "b" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing })
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice.profile.id docAlice t2 UpdateDocumentRequest
                { title = ttlA, body = DocumentBody (Txt.replicate 2000 "c" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing })
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h alice.profile.id docAlice t3 UpdateDocumentRequest
                { title = ttlA, body = DocumentBody "short latest\n", format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing })

            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h bob.profile.id docBob t0 CreateDocumentRequest
                { title = ttlB, body = DocumentBody (Txt.replicate 1500 "x" <> "\n"), format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = False, revisionNote = Nothing, snapshotLabel = Nothing })
            _ <- mustRight =<< withStorage cfg (\ h -> updateDocumentAt h bob.profile.id docBob t1 UpdateDocumentRequest
                { title = ttlB, body = DocumentBody "bob latest\n", format = FormatMarkdown, folder = Nothing, tags = emptyTagSet, isPinned = Nothing, baseRevision = Nothing, baseUpdatedAt = Nothing, revisionNote = Nothing, snapshotLabel = Nothing })
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h bob.profile.id docBob t2)

            usageBefore <- mustRight =<< withStorage cfg (\ h -> getUserStorageUsage h alice.profile.id)

            -- Deterministic older-than-days dry-run at tNow (30d cutoff = Nov 30): r1 (Nov 1) & r2 (Nov 10) older, r3 & r4 kept
            dryReport <- mustRight =<< withStorage cfg (\ h -> pruneAdminDocumentRevisionsAt h tNow (AdminPruneOlderThanDays d30) (Just alice.profile.id) Nothing StatusActive True)
            dryReport.scannedDocuments `shouldBe` 1
            dryReport.affectedDocuments `shouldBe` 1
            dryReport.deletedRevisions `shouldBe` 2
            dryReport.freedBytes `shouldSatisfy` (> 0)
            dryReport.dryRun `shouldBe` True

            usageAfterDry <- mustRight =<< withStorage cfg (\ h -> getUserStorageUsage h alice.profile.id)
            usageAfterDry `shouldBe` usageBefore

            applyReport <- mustRight =<< withStorage cfg (\ h -> pruneAdminDocumentRevisionsAt h tNow (AdminPruneOlderThanDays d30) (Just alice.profile.id) Nothing StatusActive False)
            applyReport.deletedRevisions `shouldBe` 2
            applyReport.freedBytes `shouldBe` dryReport.freedBytes
            usageAfterOld <- mustRight =<< withStorage cfg (\ h -> getUserStorageUsage h alice.profile.id)
            totalStorageBytes usageAfterOld `shouldBe` totalStorageBytes usageBefore - applyReport.freedBytes

            -- CLI dry-run & keep-latest 1 with --vacuum across all documents (including Bob's trashed doc)
            dryOut <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminPruneRevisions (AdminPruneKeepLatest k1) Nothing Nothing StatusAll True False)
            dryOut `shouldSatisfy` Txt.isInfixOf "prune-revisions (dry-run, keep_latest=1"
            dryOut `shouldSatisfy` Txt.isInfixOf "deleted_revisions=2"

            vacOut <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminPruneRevisions (AdminPruneKeepLatest k1) Nothing Nothing StatusAll False True)
            vacOut `shouldSatisfy` Txt.isInfixOf "prune-revisions (applied, keep_latest=1"
            vacOut `shouldSatisfy` Txt.isInfixOf "vacuum=completed"

            recalc <- mustRight =<< withStorage cfg recalculateStorageUsage
            recalc.driftedUserCount `shouldBe` 0
            recalc.driftedDocumentCount `shouldBe` 0

            eMissingDoc <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminPruneRevisions (AdminPruneKeepLatest k1) Nothing (Just "no-such-doc") StatusAll True False)
            eMissingDoc `shouldSatisfy` isLeft

    it "M92 Phase 1: listDocumentStorageUsageAt verifies UTF-8 bytes, tie-breaking, pagination beyond end, and conditional lazy trash purge" $
        withTempDbPath "m92-storage-usage-edge.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
                t0 :: UTCTime
                t0 = UTCTime (fromGregorian 2026 12 1) (picosecondsToDiffTime 0)
                t1 :: UTCTime
                t1 = addUTCTime 60 t0
                tExpired :: UTCTime
                tExpired = addUTCTime (10 * 86400) t0
            uname <- mustRight (mkUsername "m92_edge_user")
            pw <- mustRight (mkPassword "m92-edge-pass-1")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            user <- mustRight =<< withStorage cfg (\ h -> createUser h uname Nothing pwHash)

            -- Multi-byte UTF-8 title & body (each Japanese char = 3 UTF-8 bytes)
            idA <- mustRight (mkDocumentId "doc-tie-a")
            idB <- mustRight (mkDocumentId "doc-tie-b")
            idC <- mustRight (mkDocumentId "doc-tie-c")
            idTrash <- mustRight (mkDocumentId "doc-expired-trash")
            ttlJp <- mustRight (mkDocumentTitle "日本語") -- 9 UTF-8 bytes
            let mkJpReq :: Text -> CreateDocumentRequest
                mkJpReq bodyTxt = CreateDocumentRequest
                    { title         = ttlJp
                    , body          = DocumentBody bodyTxt
                    , format        = FormatMarkdown
                    , folder        = Nothing
                    , tags          = emptyTagSet
                    , isPinned      = False
                    , revisionNote  = Nothing
                    , snapshotLabel = Nothing
                    }
            -- idA and idB share identical storage_bytes and identical updatedAt t0 -> id ASC tie-break puts idA before idB
            -- idC has identical storage_bytes but newer updatedAt t1 -> updatedAt DESC puts idC first
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h user.profile.id idB t0 (mkJpReq "あいうえ")) -- 12 UTF-8 bytes
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h user.profile.id idA t0 (mkJpReq "あいうえ"))
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h user.profile.id idC t1 (mkJpReq "あいうえ"))
            _ <- mustRight =<< withStorage cfg (\ h -> createDocumentAt h user.profile.id idTrash t0 (mkJpReq "ごみ箱テスト"))
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h user.profile.id idTrash t0)

            -- Configure 7-day trash retention at t0 (not yet expired at t0)
            ret7 <- mustRight (mkTrashRetentionDays 7)
            _ <- mustRight =<< withStorage cfg (\ h -> updateUserTrashRetentionAt h user.profile.id (Just ret7) t0)

            -- StatusActive at tExpired must NOT trigger lazy trash purge; verify tie-breaking & UTF-8 byte lengths
            activeRes <- mustRight =<< withStorage cfg (\ h -> listDocumentStorageUsageAt h user.profile.id StatusActive defaultListLimitValue defaultListOffsetValue tExpired)
            nonNegativeIntValue activeRes.total `shouldBe` 3
            map (.id) activeRes.documents `shouldBe` [idC, idA, idB]
            case activeRes.documents of
                (firstItem : _) -> do
                    -- current_bytes = 9 (title) + 12 (body) = 21 bytes; initial revision adds title (9 bytes) => storage_bytes = 30, history_bytes = 9
                    nonNegativeInt64Value firstItem.currentBytes `shouldBe` 21
                    nonNegativeInt64Value firstItem.historyBytes `shouldBe` 9
                    nonNegativeInt64Value firstItem.storageBytes `shouldBe` 30
                [] -> expectationFailure "Expected active document usage items"

            -- Verify expired trash still exists before StatusAll query (proving StatusActive did not purge it)
            beforePurge <- mustRight =<< withStorage cfg (\ h -> listDocumentStorageUsageAt h user.profile.id StatusTrashed defaultListLimitValue defaultListOffsetValue t0)
            nonNegativeIntValue beforePurge.total `shouldBe` 1

            -- StatusAll at tExpired MUST lazily purge expired trash and return only the 3 active docs
            afterPurge <- mustRight =<< withStorage cfg (\ h -> listDocumentStorageUsageAt h user.profile.id StatusAll defaultListLimitValue defaultListOffsetValue tExpired)
            nonNegativeIntValue afterPurge.total `shouldBe` 3
            map (.id) afterPurge.documents `shouldBe` [idC, idA, idB]

            -- Offset beyond end preserves total & totalStorageBytes
            off10 <- mustRight (mkListOffset 10)
            beyondRes <- mustRight =<< withStorage cfg (\ h -> listDocumentStorageUsageAt h user.profile.id StatusActive defaultListLimitValue off10 tExpired)
            beyondRes.documents `shouldBe` []
            nonNegativeIntValue beyondRes.total `shouldBe` 3
            nonNegativeInt64Value beyondRes.totalStorageBytes `shouldBe` 90

    it "M71 Phase 2: summarizes User-Agent/IP safely and manages per-session / revoke-others lifecycle" $
        withTempDbPath "m71-p2-sessions.sqlite3" $ \ dbPath -> do
            -- 1. Pure User-Agent summarizer & IP normalizer
            summarizeUserAgent Nothing `shouldBe` Nothing
            summarizeUserAgent (Just "  \r\n\t\0  ") `shouldBe` Nothing
            summarizeUserAgent (Just "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1")
                `shouldBe` Just "Safari on iPhone"
            summarizeUserAgent (Just "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) CriOS/120.0 Mobile Safari/604.1")
                `shouldBe` Just "Chrome on iPhone"
            summarizeUserAgent (Just "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/121.0 Safari/537.36 Edg/121.0")
                `shouldBe` Just "Edge on Windows"
            summarizeUserAgent (Just "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:122.0) Gecko/20100101 Firefox/122.0")
                `shouldBe` Just "Firefox on macOS"
            summarizeUserAgent (Just "Mozilla/5.0 (X11; Linux x86_64) Chrome/121.0 Safari/537.36")
                `shouldBe` Just "Chrome on Linux"
            summarizeUserAgent (Just ("CustomClient/2.0\r\n" <> Txt.replicate 100 "x"))
                `shouldSatisfy` maybe False (\ s -> Txt.length s == 64 && not (Txt.isInfixOf "\r" s))
            normalizeSessionIp Nothing `shouldBe` Nothing
            normalizeSessionIp (Just "unknown") `shouldBe` Nothing
            normalizeSessionIp (Just "not-an-ip") `shouldBe` Nothing
            normalizeSessionIp (Just "2001:0db8:0000:0000:0000:0000:0000:0001") `shouldBe` Just "2001:db8::1"
            normalizeSessionIp (Just "203.0.113.42") `shouldBe` Just "203.0.113.42"

            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            p1 <- mustRight =<< withStorage cfg inspectStoragePragmas
            p1.userVersion `shouldBe` currentSchemaVersion

            -- 2. Metadata recording, touchSessionWithIpAt, listUserActiveSessionsAt, deleteUserSessionById, deleteOtherUserSessionsAt
            aliceName <- mustRight (mkUsername "m71_sess_alice")
            bobName   <- mustRight (mkUsername "m71_sess_bob")
            pw <- mustRight (mkPassword "m71-secret-pass-1")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            let metaMac :: SessionClientMeta
                metaMac = mkSessionClientMeta
                    (Just "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Chrome/122.0 Safari/537.36")
                    (Just "203.0.113.10")
                metaLinux :: SessionClientMeta
                metaLinux = mkSessionClientMeta
                    (Just "Mozilla/5.0 (X11; Linux x86_64) Chrome/122.0 Safari/537.36")
                    (Just "198.51.100.20")
            (aliceU, _, sessA1) <- mustRight =<< withStorage cfg (\ h ->
                registerUserWithSessionWithMeta h aliceName Nothing pwHash defaultSessionTtlSeconds defaultMaxSessionsPerUser Nothing metaMac)
            (_, sessA2) <- mustRight =<< withStorage cfg (\ h ->
                rotateLoginSessionWithMeta h aliceU.profile.id defaultSessionTtlSeconds defaultMaxSessionsPerUser Nothing metaLinux)
            (_, _, sessB1) <- mustRight =<< withStorage cfg (\ h ->
                registerUserWithSessionWithMeta h bobName Nothing pwHash defaultSessionTtlSeconds defaultMaxSessionsPerUser Nothing metaMac)

            sessA1.userAgentSummary `shouldBe` Just "Chrome on macOS"
            sessA1.createdIp `shouldBe` Just "203.0.113.10"
            sessA2.userAgentSummary `shouldBe` Just "Chrome on Linux"
            sessA2.createdIp `shouldBe` Just "198.51.100.20"
            sessA1.sessionId `shouldSatisfy` (/= sessA2.sessionId)
            _ <- mustRight (mkSessionId (toText sessA1.sessionId))

            let tTouch :: UTCTime
                tTouch = addUTCTime 60 sessA1.createdAt
            touched <- mustRight =<< withStorage cfg (\ h ->
                touchSessionWithIpAt h sessA1.tokenHash tTouch (Just (addUTCTime 3600 tTouch)) (Just "203.0.113.99"))
            touched `shouldBe` True

            activeA <- mustRight =<< withStorage cfg (\ h ->
                listUserActiveSessionsAt h aliceU.profile.id sessA1.tokenHash tTouch)
            length activeA `shouldBe` 2
            case activeA of
                [firstS, secondS] -> do
                    firstS.sessionId `shouldBe` sessA1.sessionId
                    firstS.isCurrent `shouldBe` True
                    firstS.createdIp `shouldBe` Just "203.0.113.10"
                    firstS.lastSeenIp `shouldBe` Just "203.0.113.99"
                    secondS.sessionId `shouldBe` sessA2.sessionId
                    secondS.isCurrent `shouldBe` False
                    secondS.userAgentSummary `shouldBe` Just "Chrome on Linux"
                other -> expectationFailure ("Expected 2 active sessions, got: " <> show other)

            -- Cannot revoke current session -> CannotRevokeCurrentSession; another user's session -> ActiveSessionNotFound
            eSelfRevoke <- withStorage cfg (\ h -> deleteUserSessionById h aliceU.profile.id sessA1.tokenHash sessA1.sessionId)
            eSelfRevoke `shouldBe` Left (CannotRevokeCurrentSession sessA1.sessionId)
            eCrossRevoke <- withStorage cfg (\ h -> deleteUserSessionById h aliceU.profile.id sessA1.tokenHash sessB1.sessionId)
            eCrossRevoke `shouldBe` Left (ActiveSessionNotFound sessB1.sessionId)

            -- Revoke other session by ID succeeds
            () <- mustRight =<< withStorage cfg (\ h -> deleteUserSessionById h aliceU.profile.id sessA1.tokenHash sessA2.sessionId)
            activeAfterOne <- mustRight =<< withStorage cfg (\ h ->
                listUserActiveSessionsAt h aliceU.profile.id sessA1.tokenHash tTouch)
            map (.sessionId) activeAfterOne `shouldBe` [sessA1.sessionId]

            -- Add two more sessions, then deleteOtherUserSessionsAt revokes both while preserving sessA1
            (_, _) <- mustRight =<< withStorage cfg (\ h ->
                rotateLoginSessionWithMeta h aliceU.profile.id defaultSessionTtlSeconds defaultMaxSessionsPerUser Nothing metaLinux)
            (_, _) <- mustRight =<< withStorage cfg (\ h ->
                rotateLoginSessionWithMeta h aliceU.profile.id defaultSessionTtlSeconds defaultMaxSessionsPerUser Nothing metaLinux)
            revokedOthers <- mustRight =<< withStorage cfg (\ h ->
                deleteOtherUserSessionsAt h aliceU.profile.id sessA1.tokenHash tTouch)
            revokedOthers `shouldBe` 2
            activeAfterOthers <- mustRight =<< withStorage cfg (\ h ->
                listUserActiveSessionsAt h aliceU.profile.id sessA1.tokenHash tTouch)
            map (.sessionId) activeAfterOthers `shouldBe` [sessA1.sessionId]

            -- 3. unlockIpRateLimitsWithPrefix cleans up DeleteAccountUserIp for the target IP without touching other IPs
            let delTargetKey :: BackoffLimitKey
                delTargetKey = DeleteAccountUserIp "m71_sess_alice" "203.0.113.10"
                delOtherIpKey :: BackoffLimitKey
                delOtherIpKey = DeleteAccountUserIp "m71_sess_alice" "198.51.100.20"
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h delTargetKey tTouch)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h delOtherIpKey tTouch)) ([1 .. 5] :: [Int])
            mDelLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h delTargetKey tTouch)
            mDelLocked `shouldSatisfy` isJust
            unlockedCnt <- mustRight =<< withStorage cfg (\ h -> unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits h "203.0.113.10")
            unlockedCnt `shouldBe` 1
            mDelUnlocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h delTargetKey tTouch)
            mDelUnlocked `shouldBe` Nothing
            mOtherStillLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h delOtherIpKey tTouch)
            mOtherStillLocked `shouldSatisfy` isJust

    it "manages read-only document shares, expiry, rotation, trash revocation, and unlock-ip cleanup (M71 Phase 3)" $
        withTempDbPath "m71-p3-share.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            pragmas <- mustRight =<< withStorage cfg inspectStoragePragmas
            pragmas.userVersion `shouldBe` currentSchemaVersion

            aliceName <- mustRight (mkUsername "m71_p3_alice")
            bobName   <- mustRight (mkUsername "m71_p3_bob")
            pw        <- mustRight (mkPassword "share-storage-pass-1")
            pwHash    <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "1234567890abcdef" pw)
            aliceU    <- mustRight =<< withStorage cfg (\ h -> createUser h aliceName Nothing pwHash)
            bobU      <- mustRight =<< withStorage cfg (\ h -> createUser h bobName Nothing pwHash)
            doc       <- mustRight =<< withStorage cfg (\ h -> createDocument h aliceU.profile.id defaultCreateDocumentRequest)

            let t0 :: UTCTime
                t0 = utcAt 2026 12 14 10 0 0 0
                tFuture :: UTCTime
                tFuture = addUTCTime 3600 t0
                tAfterExp :: UTCTime
                tAfterExp = addUTCTime 7200 t0

            -- Initially not shared; Bob gets DocumentNotFound
            st0 <- mustRight =<< withStorage cfg (\ h -> getDocumentShareStatusAt h aliceU.profile.id doc.id t0)
            st0 `shouldBe` ShareNotShared
            eBobGet <- withStorage cfg (\ h -> getDocumentShareStatusAt h bobU.profile.id doc.id t0)
            eBobGet `shouldBe` Left (DocumentNotFound doc.id)

            -- Create active share without passcode
            tok1 <- mustRight =<< generateShareToken
            tok2 <- mustRight =<< generateShareToken
            st1 <- mustRight =<< withStorage cfg (\ h -> upsertDocumentShareAt h aliceU.profile.id doc.id tok1 (Just tFuture) KeepPasscode False t0)
            st1.shared `shouldBe` True
            fmap (.token) st1.share `shouldBe` Just tok1
            fmap (.hasPasscode) st1.share `shouldBe` Just False

            -- Public lookup succeeds before expiry and fails at/after expiry
            mPub1 <- mustRight =<< withStorage cfg (\ h -> lookupPublicShareByTokenAt h tok1 t0)
            fmap (.passcodeHash) mPub1 `shouldBe` Just Nothing
            fmap (toText . (.title) . (.document)) mPub1 `shouldBe` Just (toText doc.title)
            mPubExp <- mustRight =<< withStorage cfg (\ h -> lookupPublicShareByTokenAt h tok1 tAfterExp)
            mPubExp `shouldBe` Nothing
            stExp <- mustRight =<< withStorage cfg (\ h -> getDocumentShareStatusAt h aliceU.profile.id doc.id tAfterExp)
            stExp.shared `shouldBe` False
            fmap (.isExpired) stExp.share `shouldBe` Just True

            -- Set passcode + rotate token -> old token stops working, new token requires passcode
            pc <- mustRight (mkSharePasscode "open-sesame")
            valPc <- mustRight (validateNewSharePasscode pc)
            pcHash <- mustRight =<< hashSharePasscode fastTestPasswordHashParams valPc
            st2 <- mustRight =<< withStorage cfg (\ h -> upsertDocumentShareAt h aliceU.profile.id doc.id tok2 Nothing (SetPasscode pcHash) True t0)
            st2.shared `shouldBe` True
            fmap (.token) st2.share `shouldBe` Just tok2
            fmap (.hasPasscode) st2.share `shouldBe` Just True
            mOld <- mustRight =<< withStorage cfg (\ h -> lookupPublicShareByTokenAt h tok1 t0)
            mOld `shouldBe` Nothing
            mNew <- mustRight =<< withStorage cfg (\ h -> lookupPublicShareByTokenAt h tok2 t0)
            case mNew >>= (.passcodeHash) of
                Nothing -> fail "Expected stored passcodeHash after SetPasscode"
                Just storedPh -> verifySharePasscode pc storedPh `shouldBe` True

            -- Clear passcode preserves token and removes passcodeHash
            st3 <- mustRight =<< withStorage cfg (\ h -> upsertDocumentShareAt h aliceU.profile.id doc.id tok1 Nothing ClearPasscode False t0)
            fmap (.token) st3.share `shouldBe` Just tok2
            fmap (.hasPasscode) st3.share `shouldBe` Just False

            -- Explicit deleteDocumentShare removes active share cleanly and is idempotent
            () <- mustRight =<< withStorage cfg (\ h -> deleteDocumentShare h aliceU.profile.id doc.id)
            stAfterDel <- mustRight =<< withStorage cfg (\ h -> getDocumentShareStatusAt h aliceU.profile.id doc.id t0)
            stAfterDel `shouldBe` ShareNotShared
            () <- mustRight =<< withStorage cfg (\ h -> deleteDocumentShare h aliceU.profile.id doc.id)

            -- Recreate share, then soft deleting document revokes share immediately and rejects upsert with DocumentInTrash
            _ <- mustRight =<< withStorage cfg (\ h -> upsertDocumentShareAt h aliceU.profile.id doc.id tok2 Nothing KeepPasscode False t0)
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h aliceU.profile.id doc.id t0)
            mAfterTrash <- mustRight =<< withStorage cfg (\ h -> lookupPublicShareByTokenAt h tok2 t0)
            mAfterTrash `shouldBe` Nothing
            eTrashShare <- withStorage cfg (\ h -> upsertDocumentShareAt h aliceU.profile.id doc.id tok1 Nothing KeepPasscode False t0)
            eTrashShare `shouldBe` Left (DocumentInTrash doc.id)

            -- unlockIpRateLimitsWithPrefix cleans up ShareUnlockIpOnly and ShareUnlockTokenIp
            let tokHash :: Text
                tokHash = hashShareTokenForRateLimit tok2
                shareIpKey :: BackoffLimitKey
                shareIpKey = ShareUnlockIpOnly "203.0.113.55"
                shareTokIpKey :: BackoffLimitKey
                shareTokIpKey = ShareUnlockTokenIp tokHash "203.0.113.55"
                otherShareKey :: BackoffLimitKey
                otherShareKey = ShareUnlockTokenIp tokHash "198.51.100.77"
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h shareIpKey t0)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h shareTokIpKey t0)) ([1 .. 5] :: [Int])
            mapM_ (\ _ -> mustRight =<< withStorage cfg (\ h -> recordLoginFailureAt h otherShareKey t0)) ([1 .. 5] :: [Int])
            unlockedCnt <- mustRight =<< withStorage cfg (\ h -> unlockIpRateLimitsWithPrefix defaultIpv6RateLimitPrefixBits h "203.0.113.55")
            unlockedCnt `shouldBe` 2
            (mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h shareIpKey t0)) `shouldReturn` Nothing
            (mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h shareTokIpKey t0)) `shouldReturn` Nothing
            mOtherLocked <- mustRight =<< withStorage cfg (\ h -> checkLoginRateLimitAt h otherShareKey t0)
            mOtherLocked `shouldSatisfy` isJust
            -- Dummy unused check for mkShareToken import
            _ <- mustRight (mkShareToken (toText tok2))
            pure ()

    it "supports M72 admin maintenance subcommands (wal-checkpoint, vacuum, integrity-check, db-info, revoke-sessions)" $
        withTempDbPath "m72-admin-ops.sqlite3" $ \ dbPath -> do
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath

            -- CLI argument parsing for new subcommands & validation
            parseAdminArgs ["wal-checkpoint"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminWalCheckpoint WalCheckpointPassive }
            parseAdminArgs ["wal-checkpoint", "--mode", "truncate"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminWalCheckpoint WalCheckpointTruncate }
            parseAdminArgs ["wal-checkpoint", "--mode", "FULL"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminWalCheckpoint WalCheckpointFull }
            parseAdminArgs ["wal-checkpoint", "--mode", "restart"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminWalCheckpoint WalCheckpointRestart }
            parseAdminArgs ["wal-checkpoint", "--mode", "invalid"] `shouldSatisfy` isLeft
            parseAdminArgs ["wal-checkpoint", "--mode", "passive", "--mode", "full"] `shouldSatisfy` isLeft
            parseAdminArgs ["vacuum"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminVacuum }
            parseAdminArgs ["vacuum", "extra"] `shouldSatisfy` isLeft
            parseAdminArgs ["integrity-check"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminIntegrityCheck }
            parseAdminArgs ["db-info"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminDbInfo }
            parseAdminArgs ["revoke-sessions", "--username", "alice"]
                `shouldBe` Right AdminOptions { dbPathOverride = Nothing, command = AdminRevokeSessions "alice" }
            parseAdminArgs ["revoke-sessions"] `shouldSatisfy` isLeft

            -- Seed two users, documents, one active session each, plus one expired session for Alice
            aliceName <- mustRight (mkUsername "alice")
            bobName <- mustRight (mkUsername "bob")
            pw <- mustRight (mkPassword "MaintSecret123!")
            pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "m72-admin-salt-01" pw)
            let tPast :: UTCTime
                tPast = utcAt 2026 1 1 0 0 0 0
                tNow :: UTCTime
                tNow = utcAt 2026 6 1 0 0 0 0
                tFuture :: UTCTime
                tFuture = utcAt 2026 12 31 0 0 0 0
            aliceU <- mustRight =<< withStorage cfg (\ h -> createUser h aliceName Nothing pwHash)
            bobU <- mustRight =<< withStorage cfg (\ h -> createUser h bobName Nothing pwHash)
            doc <- mustRight =<< withStorage cfg (\ h -> createDocument h aliceU.profile.id defaultCreateDocumentRequest)
            _ <- mustRight =<< withStorage cfg (\ h -> softDeleteDocumentAt h aliceU.profile.id doc.id tNow)
            _ <- mustRight =<< withStorage cfg (\ h -> createDocument h bobU.profile.id defaultCreateDocumentRequest)

            tokAliceActive <- mustRight (mkSessionToken "alice-active-token-m72-0000000000000001")
            tokAliceExpired <- mustRight (mkSessionToken "alice-expired-token-m72-000000000000002")
            tokBobActive <- mustRight (mkSessionToken "bob-active-token-m72-000000000000000003")
            csrfA <- mustRight (mkCsrfToken "csrf-alice-m72-0000000000000000000000001")
            csrfB <- mustRight (mkCsrfToken "csrf-bob-m72-000000000000000000000000002")
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h (hashSessionToken tokAliceActive) aliceU.profile.id csrfA tNow tFuture)
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h (hashSessionToken tokAliceExpired) aliceU.profile.id csrfA tPast (addUTCTime 60 tPast))
            _ <- mustRight =<< withStorage cfg (\ h -> createSessionAt h (hashSessionToken tokBobActive) bobU.profile.id csrfB tNow tFuture)

            -- Direct storage diagnostics check
            infoRep <- mustRight =<< withStorage cfg (\ h -> inspectDatabaseInfoAt h cfg.target tNow)
            infoRep.pragmas.journalMode `shouldBe` "wal"
            infoRep.dbFileBytes `shouldSatisfy` maybe False (> 0)
            infoRep.userCount `shouldBe` 2
            infoRep.documentCount `shouldBe` 2
            infoRep.trashedDocumentCount `shouldBe` 1
            infoRep.activeSessionCount `shouldBe` 2
            infoRep.expiredSessionCount `shouldBe` 1
            length infoRep.users `shouldBe` 2

            cpRep <- mustRight =<< withStorage cfg (`walCheckpointDatabase` WalCheckpointTruncate)
            cpRep.mode `shouldBe` WalCheckpointTruncate
            cpRep.busy `shouldBe` 0

            intRep <- mustRight =<< withStorage cfg checkDatabaseIntegrity
            intRep.isOk `shouldBe` True
            intRep.messages `shouldBe` ["ok"]

            () <- mustRight =<< withStorage cfg vacuumDatabase

            -- Run admin CLI commands end-to-end
            cpMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminWalCheckpoint WalCheckpointTruncate)
            cpMsg `shouldSatisfy` Txt.isInfixOf "mode=TRUNCATE"
            vacMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminVacuum
            vacMsg `shouldBe` "Database VACUUM completed"
            intMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminIntegrityCheck
            intMsg `shouldBe` "Database integrity check passed (ok)"
            infoMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") AdminDbInfo
            infoMsg `shouldSatisfy` Txt.isInfixOf "users=2"
            infoMsg `shouldSatisfy` Txt.isInfixOf "templates_bytes="
            infoMsg `shouldSatisfy` Txt.isInfixOf "@alice"
            infoMsg `shouldSatisfy` Txt.isInfixOf "@bob"

            -- revoke-sessions revokes only Alice's sessions and preserves Bob's
            revMsg <- mustRight =<< runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminRevokeSessions "alice")
            revMsg `shouldBe` "Revoked 2 session(s) for @alice"
            eAliceLookup <- withStorage cfg (\ h -> lookupValidSessionAt h (hashSessionToken tokAliceActive) tNow)
            eAliceLookup `shouldBe` Right Nothing
            mBobLookup <- mustRight =<< withStorage cfg (\ h -> lookupValidSessionAt h (hashSessionToken tokBobActive) tNow)
            mBobLookup `shouldSatisfy` isJust
            eMissing <- runAdminCommand cfg fastTestPasswordHashParams (pure "") (AdminRevokeSessions "nobody")
            eMissing `shouldSatisfy` isLeft

    it "pools SQLite connections safely for Warp with lazy checkout, bounded concurrency, exception discard, and clean shutdown" $
        withTempDbPath "m72-pool.sqlite3" $ \ dbPath -> do
            mkPoolSize 0 `shouldSatisfy` isLeft
            mkPoolSize 65 `shouldSatisfy` isLeft
            poolSz <- mustRight (mkPoolSize 2)

            -- 1. File-backed pool: lazy checkout, bounded concurrency (4 workers on size-2 pool), exception discard
            let cfg :: StorageConfig
                cfg = defaultStorageConfig dbPath
            () <- mustRight =<< withStoragePool poolSz cfg (\ pool -> do
                m0 <- inspectPoolMetrics pool
                m0.maxConnections `shouldBe` 2
                m0.idleConnections `shouldBe` 1
                m0.checkedOutConnections `shouldBe` 0
                m0.closed `shouldBe` False

                -- Non-DB request checks out 0 connections
                withPooledRequestStorage pool $ \ _runner -> do
                    mLazy <- inspectPoolMetrics pool
                    mLazy.checkedOutConnections `shouldBe` 0
                    mLazy.idleConnections `shouldBe` 1

                -- Concurrent workers exceeding pool size serialize cleanly without deadlock
                doneVars <- replicateM 4 newEmptyMVar
                peakRef <- newIORef (0 :: Int)
                forM_ doneVars $ \ doneVar ->
                    void $ forkIO $ do
                        eRes <- withPooledConnection pool $ \ h -> do
                            mNow <- inspectPoolMetrics pool
                            atomicModifyIORef' peakRef (\ p -> (max p mNow.checkedOutConnections, ()))
                            threadDelay 20000
                            inspectStoragePragmas h
                        putMVar doneVar eRes
                results <- mapM takeMVar doneVars
                forM_ results $ \ ePrag -> do
                    prag <- mustRight ePrag
                    prag.journalMode `shouldBe` "wal"
                peak <- readIORef peakRef
                peak `shouldSatisfy` (<= 2)
                mAfterConcurrent <- inspectPoolMetrics pool
                mAfterConcurrent.checkedOutConnections `shouldBe` 0
                mAfterConcurrent.idleConnections `shouldSatisfy` (\ n -> n >= 1 && n <= 2)

                -- Uncaught exception inside request discards handle rather than recycling dirty state
                eBoom <- (try $ withPooledRequestStorage pool $ \ runner -> do
                    _ <- mustRight =<< runStorageWith runner inspectStoragePragmas
                    ioError (userError "simulated handler crash"))
                    :: IO (Either SomeException ())
                eBoom `shouldSatisfy` isLeft
                mAfterCrash <- inspectPoolMetrics pool
                mAfterCrash.checkedOutConnections `shouldBe` 0
                -- Pool remains completely usable after discarding crashed connection
                pragAfter <- mustRight =<< withPooledConnection pool inspectStoragePragmas
                pragAfter.foreignKeys `shouldBe` True
                pure (Right ()))

            -- 2. Waiter cancellation (killThread while blocked in AcquireWait) never deadlocks or leaks slots
            poolCancel <- mustRight =<< newStoragePool poolSz cfg
            (`finally` closeStoragePool poolCancel) $ do
                hold1Entered <- newEmptyMVar
                hold2Entered <- newEmptyMVar
                releaseHolders <- newEmptyMVar
                holder1Done <- newEmptyMVar
                holder2Done <- newEmptyMVar
                void $ forkIO $ do
                    _ <- withPooledConnection poolCancel $ \ _ -> do
                        putMVar hold1Entered ()
                        takeMVar releaseHolders
                        pure (Right ())
                    putMVar holder1Done ()
                void $ forkIO $ do
                    _ <- withPooledConnection poolCancel $ \ _ -> do
                        putMVar hold2Entered ()
                        takeMVar releaseHolders
                        pure (Right ())
                    putMVar holder2Done ()
                takeMVar hold1Entered
                takeMVar hold2Entered

                waiterEntered <- newEmptyMVar
                waiterDone <- newEmptyMVar
                waiterTid <- forkIO $
                    (do
                        putMVar waiterEntered ()
                        _ <- withPooledConnection poolCancel inspectStoragePragmas
                        pure ())
                    `finally` putMVar waiterDone ()
                takeMVar waiterEntered
                threadDelay 20000
                killThread waiterTid
                takeMVar waiterDone

                putMVar releaseHolders ()
                putMVar releaseHolders ()
                takeMVar holder1Done
                takeMVar holder2Done

                mAfterCancel <- inspectPoolMetrics poolCancel
                mAfterCancel.checkedOutConnections `shouldBe` 0
                mAfterCancel.idleConnections `shouldBe` 2
                pragCancel <- mustRight =<< withPooledConnection poolCancel inspectStoragePragmas
                pragCancel.foreignKeys `shouldBe` True

            -- 3. closeStoragePool wakes blocked waiters with Left and closes in-flight handles on release
            pool2 <- mustRight =<< newStoragePool poolSz cfg
            inflight1Entered <- newEmptyMVar
            inflight2Entered <- newEmptyMVar
            releaseInflight <- newEmptyMVar
            inflight1Done <- newEmptyMVar
            inflight2Done <- newEmptyMVar
            void $ forkIO $ do
                _ <- withPooledConnection pool2 $ \ _ -> do
                    putMVar inflight1Entered ()
                    takeMVar releaseInflight
                    pure (Right ())
                putMVar inflight1Done ()
            void $ forkIO $ do
                _ <- withPooledConnection pool2 $ \ _ -> do
                    putMVar inflight2Entered ()
                    takeMVar releaseInflight
                    pure (Right ())
                putMVar inflight2Done ()
            takeMVar inflight1Entered
            takeMVar inflight2Entered

            blockedStarted <- newEmptyMVar
            blockedResult <- newEmptyMVar
            void $ forkIO $ do
                putMVar blockedStarted ()
                eBlocked <- withPooledConnection pool2 inspectStoragePragmas
                putMVar blockedResult eBlocked
            takeMVar blockedStarted
            threadDelay 20000

            closeStoragePool pool2
            eWoken <- takeMVar blockedResult
            eWoken `shouldSatisfy` isLeft

            putMVar releaseInflight ()
            putMVar releaseInflight ()
            takeMVar inflight1Done
            takeMVar inflight2Done

            mClosed <- inspectPoolMetrics pool2
            mClosed.closed `shouldBe` True
            mClosed.checkedOutConnections `shouldBe` 0
            mClosed.idleConnections `shouldBe` 0
            eAfterClose <- withPooledConnection pool2 inspectStoragePragmas
            eAfterClose `shouldSatisfy` isLeft

            -- 4. End-to-end pooled Warp WAI application (mkWarpApplicationWithPoolIO) serves API, icons/*, and /shared/<token> cleanly
            staticDirName <- OS.encodeFS "static-root"
            iconsDirName <- OS.encodeFS "icons"
            indexName <- OS.encodeFS "index.html"
            iconName <- OS.encodeFS "icon.svg"
            let staticRoot :: OsPath
                staticRoot = OS.takeDirectory dbPath OS.</> staticDirName
                iconsDir :: OsPath
                iconsDir = staticRoot OS.</> iconsDirName
            DirOS.createDirectoryIfMissing True iconsDir
            indexStr <- OS.decodeFS (staticRoot OS.</> indexName)
            iconStr <- OS.decodeFS (iconsDir OS.</> iconName)
            BS.writeFile indexStr "<!doctype html><html><body>TamaTsuzura</body></html>"
            BS.writeFile iconStr "<svg xmlns=\"http://www.w3.org/2000/svg\"></svg>"

            mustRight =<< withStoragePool poolSz cfg (\ waiPool -> do
                warpApp <- mkServerApplicationIO ServerAppOptions
                    { appStorage          = StoragePooled waiPool
                    , appAuth             = defaultAuthSessionConfig
                    , appHttpSecurity     = defaultHttpSecurityConfig
                    , appVersionInfo      = emptySystemVersionInfo
                    , appStaticDir        = Just staticRoot
                    , appAccessLogEnabled = False
                    , appCgiRemoteAddr    = Nothing
                    }
                resHealth <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/api/health")) warpApp
                WaiTest.simpleStatus resHealth `shouldBe` Http.status200
                lookup "Cross-Origin-Opener-Policy" (WaiTest.simpleHeaders resHealth) `shouldBe` Just "same-origin"
                lookup "Cross-Origin-Resource-Policy" (WaiTest.simpleHeaders resHealth) `shouldBe` Just "same-origin"
                lookup Http.hCacheControl (WaiTest.simpleHeaders resHealth) `shouldBe` Just "no-store"

                resIcon <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/icons/icon.svg")) warpApp
                WaiTest.simpleStatus resIcon `shouldBe` Http.status200
                lookup Http.hCacheControl (WaiTest.simpleHeaders resIcon) `shouldBe` Just "public, max-age=86400"
                lookup "Cross-Origin-Opener-Policy" (WaiTest.simpleHeaders resIcon) `shouldBe` Just "same-origin"
                lookup "Cross-Origin-Resource-Policy" (WaiTest.simpleHeaders resIcon) `shouldBe` Just "same-origin"

                resShared <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/shared/ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-ab")) warpApp
                WaiTest.simpleStatus resShared `shouldBe` Http.status200
                lookup "X-Robots-Tag" (WaiTest.simpleHeaders resShared) `shouldBe` Just "noindex, nofollow"
                lookup "Cross-Origin-Opener-Policy" (WaiTest.simpleHeaders resShared) `shouldBe` Just "same-origin"

                mAfterWai <- inspectPoolMetrics waiPool
                mAfterWai.checkedOutConnections `shouldBe` 0
                pure (Right ()))

            -- 5. In-memory pool caps effective max to 1 and preserves state across requests
            mustRight =<< withStoragePool poolSz inMemoryStorageConfig (\ memPool -> do
                mMem <- inspectPoolMetrics memPool
                mMem.maxConnections `shouldBe` 1
                aliceName <- mustRight (mkUsername "memalice")
                pw <- mustRight (mkPassword "MemSecret123!")
                pwHash <- mustRight (hashPasswordWithSalt fastTestPasswordHashParams "mem-pool-salt-01" pw)
                _ <- mustRight =<< withPooledConnection memPool (\ h -> createUser h aliceName Nothing pwHash)
                users <- mustRight =<< withPooledConnection memPool listUsers
                length users `shouldBe` 1
                pure (Right ()))

            -- 6. M75 RF-DB-02: discards poisoned connections on Left (SqliteOperationError ...) in both
            --    withPooledConnection and withPooledRequestStorage, and returns StoragePoolTimeout / HTTP 503 on timeout
            oneConnSz <- mustRight (mkPoolSize 1)
            shortTimeout <- mustRight (mkPoolAcquireTimeoutMs 50)
            mustRight =<< withStoragePoolWithTimeout oneConnSz shortTimeout cfg (\ poisonPool -> do
                -- Force an uncommitted transaction AND return Left (SqliteOperationError ...) — if reused, next tx would fail
                ePoison1 <- withPooledConnection poisonPool $ \ h -> do
                    SQLite.execute_ h.connection "BEGIN IMMEDIATE"
                    pure (Left (SqliteOperationError "simulated failure with dirty tx") :: Either StorageError ())
                ePoison1 `shouldSatisfy` isLeft
                mAfterPoison <- inspectPoolMetrics poisonPool
                mAfterPoison.idleConnections `shouldBe` 0
                mAfterPoison.checkedOutConnections `shouldBe` 0

                -- Next checkout opens a clean fresh connection without transaction collision
                pragFresh <- mustRight =<< withPooledConnection poisonPool inspectStoragePragmas
                pragFresh.foreignKeys `shouldBe` True

                -- Same discard guarantee inside withPooledRequestStorage (both Left SqliteOperationError and inner-caught exceptions)
                withPooledRequestStorage poisonPool $ \ runner -> do
                    ePoisonReq <- runStorageWith runner $ \ h -> do
                        SQLite.execute_ h.connection "BEGIN IMMEDIATE"
                        pure (Left (SqliteOperationError "simulated request-scoped failure") :: Either StorageError ())
                    ePoisonReq `shouldSatisfy` isLeft
                    pragSecondInReq <- mustRight =<< runStorageWith runner inspectStoragePragmas
                    pragSecondInReq.foreignKeys `shouldBe` True

                    eCaughtEx <- try $ runStorageWith runner $ \ h -> do
                        SQLite.execute_ h.connection "BEGIN IMMEDIATE"
                        fail "simulated inner exception caught by caller" :: IO (Either StorageError ())
                    (eCaughtEx :: Either SomeException (Either StorageError ())) `shouldSatisfy` isLeft
                    pragThirdInReq <- mustRight =<< runStorageWith runner inspectStoragePragmas
                    pragThirdInReq.foreignKeys `shouldBe` True
                mAfterReq <- inspectPoolMetrics poisonPool
                mAfterReq.checkedOutConnections `shouldBe` 0
                mAfterReq.idleConnections `shouldBe` 1

                -- Pool acquire timeout returns Left (StoragePoolTimeout 50) and HTTP 503 service_unavailable
                holderEntered <- newEmptyMVar
                releaseHolder <- newEmptyMVar
                holderDone <- newEmptyMVar
                void $ forkIO $ do
                    _ <- withPooledConnection poisonPool $ \ _ -> do
                        putMVar holderEntered ()
                        takeMVar releaseHolder
                        pure (Right ())
                    putMVar holderDone ()
                takeMVar holderEntered

                eTimedOut <- withPooledConnection poisonPool inspectStoragePragmas
                eTimedOut `shouldBe` Left (StoragePoolTimeout 50)

                poolWarpApp <- mkServerApplicationIO ServerAppOptions
                    { appStorage          = StoragePooled poisonPool
                    , appAuth             = defaultAuthSessionConfig
                    , appHttpSecurity     = defaultHttpSecurityConfig
                    , appVersionInfo      = emptySystemVersionInfo
                    , appStaticDir        = Nothing
                    , appAccessLogEnabled = False
                    , appCgiRemoteAddr    = Nothing
                    }
                res503 <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/api/health")) poolWarpApp
                WaiTest.simpleStatus res503 `shouldBe` Http.status503
                case Aeson.eitherDecode (WaiTest.simpleBody res503) :: Either String ApiError of
                    Right apiErr -> apiErr.code `shouldBe` ErrServiceUnavailable
                    Left err     -> expectationFailure ("Expected ApiError JSON on 503, got: " <> err)

                putMVar releaseHolder ()
                takeMVar holderDone
                mRecovered <- inspectPoolMetrics poisonPool
                mRecovered.checkedOutConnections `shouldBe` 0
                mRecovered.idleConnections `shouldBe` 1

                res200 <- WaiTest.runSession (WaiTest.request (WaiTest.setPath WaiTest.defaultRequest "/api/health")) poolWarpApp
                WaiTest.simpleStatus res200 `shouldBe` Http.status200
                pure (Right ()))

    it "formats structured JSONL access/error/lifecycle logs while redacting share tokens and query strings" $ do
        sanitizeLogPath "/api/health?verbose=1" `shouldBe` "/api/health"
        sanitizeLogPath "/api/public/shared/SECRET_TOKEN_0123456789abcdef0123456789" `shouldBe` "/api/public/shared/<redacted>"
        sanitizeLogPath "/api/public/shared/SECRET_TOKEN_0123456789abcdef0123456789/unlock?foo=bar" `shouldBe` "/api/public/shared/<redacted>/unlock"
        sanitizeLogPath "/shared/SECRET_TOKEN_0123456789abcdef0123456789?pass=1" `shouldBe` "/shared/<redacted>"
        sanitizeLogPath "/api/docs\r\nX-Injected: 1" `shouldBe` "/api/docsX-Injected: 1"

        let ts :: UTCTime
            ts = utcAt 2026 12 14 10 20 30 123456

            accessJson :: ByteString
            accessJson = formatAccessLogLine ts "GET" "/shared/<redacted>" 200 12.345 (Just "127.0.0.1")

            errorJson :: ByteString
            errorJson = formatErrorLogLine ts "http_error" (Just "POST") (Just "/api/documents") "boom\nline2"

            lifeJson :: ByteString
            lifeJson = formatLifecycleLogLine ts "info" "server_start" []

        case Aeson.decode (LazyBS.fromStrict accessJson) of
            Just (Aeson.Object obj) -> do
                KeyMap.lookup "event" obj `shouldBe` Just (Aeson.String "http_access")
                KeyMap.lookup "status" obj `shouldBe` Just (Aeson.Number 200)
                KeyMap.lookup "path" obj `shouldBe` Just (Aeson.String "/shared/<redacted>")
                KeyMap.lookup "client_ip" obj `shouldBe` Just (Aeson.String "127.0.0.1")
            other -> fail ("Expected JSON object for access log, got: " <> show other)

        case Aeson.decode (LazyBS.fromStrict errorJson) of
            Just (Aeson.Object obj) -> do
                KeyMap.lookup "event" obj `shouldBe` Just (Aeson.String "http_error")
                KeyMap.lookup "level" obj `shouldBe` Just (Aeson.String "error")
                KeyMap.lookup "error" obj `shouldBe` Just (Aeson.String "boom line2")
            other -> fail ("Expected JSON object for error log, got: " <> show other)

        case Aeson.decode (LazyBS.fromStrict lifeJson) of
            Just (Aeson.Object obj) ->
                KeyMap.lookup "event" obj `shouldBe` Just (Aeson.String "server_start")
            other -> fail ("Expected JSON object for lifecycle log, got: " <> show other)

        -- structuredAccessLogMiddleware records JSONL line with redacted share token & client IP
        linesRef <- newIORef ([] :: [ByteString])
        let emit :: ByteString -> IO ()
            emit ln = atomicModifyIORef' linesRef (\ acc -> (ln : acc, ()))

            app :: Wai.Application
            app = structuredAccessLogMiddleware emit $ \ _ respond ->
                respond (Wai.responseLBS Http.status204 [] LazyBS.empty)

            req :: Wai.Request
            req = setClientIpInVault "203.0.113.42"
                (WaiTest.setPath WaiTest.defaultRequest "/api/public/shared/TOP_SECRET_SHARE_TOKEN_999999999999/unlock?leak=1")
                    { Wai.requestMethod = Http.methodPost
                    }
        res <- WaiTest.runSession (WaiTest.request req) app
        WaiTest.simpleStatus res `shouldBe` Http.status204
        logged <- readIORef linesRef
        length logged `shouldBe` 1
        case logged of
            [line] -> case Aeson.decode (LazyBS.fromStrict line) of
                Just (Aeson.Object obj) -> do
                    KeyMap.lookup "method" obj `shouldBe` Just (Aeson.String "POST")
                    KeyMap.lookup "path" obj `shouldBe` Just (Aeson.String "/api/public/shared/<redacted>/unlock")
                    KeyMap.lookup "status" obj `shouldBe` Just (Aeson.Number 204)
                    KeyMap.lookup "client_ip" obj `shouldBe` Just (Aeson.String "203.0.113.42")
                other -> fail ("Expected JSON object from middleware, got: " <> show other)
            _ -> fail "Expected exactly one access log line"

withInMemory :: (StorageHandle -> IO ()) -> IO ()
withInMemory testBody = do
    eRes <- withStorage inMemoryStorageConfig (fmap Right . testBody)
    _ <- mustRight eRes
    pure ()

withTempDbPath :: String -> (OsPath -> IO a) -> IO a
withTempDbPath relFileName action = do
    tmpRoot <- DirOS.getTemporaryDirectory
    rawUuid <- UUID4.nextRandom
    -- UUID 文字列および相対テストファイル名から OsPath を生成するため encodeFS を使用する
    dirPart <- OS.encodeFS ("tamatsuzura-auth-storage-test-" <> UUID.toString rawUuid)
    filePart <- OS.encodeFS relFileName
    let testDir :: OsPath
        testDir = tmpRoot OS.</> dirPart

        dbPath :: OsPath
        dbPath = testDir OS.</> filePart
    bracket
        (DirOS.createDirectoryIfMissing True testDir >> pure dbPath)
        (const (DirOS.removePathForcibly testDir))
        action

utcAt :: Integer -> Int -> Int -> Int -> Int -> Int -> Integer -> UTCTime
utcAt year month day hour minute second micros =
    let totalSeconds :: Integer
        totalSeconds = fromIntegral (hour * 3600 + minute * 60 + second)

        totalPicos :: Integer
        totalPicos = (totalSeconds * 1000000 + micros) * 1000000
    in  UTCTime (fromGregorian year month day) (picosecondsToDiffTime totalPicos)

isCorruptedData :: Either StorageError a -> Bool
isCorruptedData (Left CorruptedData{}) = True
isCorruptedData _                      = False

mustRight :: Show e => Either e a -> IO a
mustRight (Right val) = pure val
mustRight (Left err)  = fail ("Expected Right, got Left: " <> show err)
