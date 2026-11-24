{-# LANGUAGE CPP #-}

-- | POSIX ファイル・ディレクトリ権限をポータブルに設定・参照する薄いヘルパモジュール。
-- 非 POSIX (Windows) 環境では no-op / 'Nothing' としてコンパイル可能に保つ。
module TamaTsuzura.Server.Storage.FileMode
    ( setOwnerOnlyFileMode
    , setOwnerOnlyDirMode
    , setPosixPermissionBits
    , getPosixPermissionBits
    ) where

#ifndef mingw32_HOST_OS
import           Data.Bits          ((.&.), (.|.))
import qualified System.Posix.Files as PosixFiles
#endif

-- | ファイルのパーミッションを所有者読み書き専用 (@0600@) に設定する。
setOwnerOnlyFileMode :: FilePath -> IO ()
#ifndef mingw32_HOST_OS
setOwnerOnlyFileMode path =
    PosixFiles.setFileMode path (PosixFiles.ownerReadMode .|. PosixFiles.ownerWriteMode)
#else
setOwnerOnlyFileMode _ = pure ()
#endif

-- | ディレクトリのパーミッションを所有者専用 (@0700@) に設定する。
setOwnerOnlyDirMode :: FilePath -> IO ()
#ifndef mingw32_HOST_OS
setOwnerOnlyDirMode path =
    PosixFiles.setFileMode path PosixFiles.ownerModes
#else
setOwnerOnlyDirMode _ = pure ()
#endif

-- | POSIX 環境でファイルのパーミッションビット (@0o777@ マスク) を設定する。Windows では no-op。
setPosixPermissionBits :: FilePath -> Word -> IO ()
#ifndef mingw32_HOST_OS
setPosixPermissionBits path bits =
    PosixFiles.setFileMode path (fromIntegral (bits .&. 0o777))
#else
setPosixPermissionBits _ _ = pure ()
#endif

-- | POSIX 環境でファイルの下位 9 ビット権限 (@0o777@ マスク) を返す。Windows では 'Nothing'。
getPosixPermissionBits :: FilePath -> IO (Maybe Word)
#ifndef mingw32_HOST_OS
getPosixPermissionBits path = do
    st <- PosixFiles.getFileStatus path
    pure (Just (fromIntegral (PosixFiles.fileMode st .&. 0o777)))
#else
getPosixPermissionBits _ = pure Nothing
#endif
