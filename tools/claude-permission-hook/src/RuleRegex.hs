module RuleRegex (matchRule) where

import Control.Exception (bracket)
import Control.Monad (forM, when)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Foreign (Ptr, Storable, alloca, allocaBytes, castPtr, nullPtr, peek, peekElemOff, plusPtr)
import Foreign.C.Types (CInt, CUInt)
import System.IO.Error (ioeGetErrorString, tryIOError)
import Text.Regex.Pcre2.Foreign qualified as P
import Prelude

-- Use PCRE2's byte API: the rules match UTF-8 bytes, and the match count
-- distinguishes omitted trailing groups from groups which captured empty text.
matchRule :: Text -> Text -> IO (Either Text (Maybe (Map.Map Text Text)))
matchRule pattern subject = fmap (first (T.pack . ioeGetErrorString)) . tryIOError $
  bracket compile P.pcre2_code_free $ \code ->
    bracket (newMatchData code) P.pcre2_match_data_free $ \matchData ->
      BS.useAsCStringLen bytes $ \(ptr, len) -> do
        count <- P.pcre2_match code (castPtr ptr) (fromIntegral len) 0 0 matchData nullPtr
        if count == P.pcre2_ERROR_NOMATCH
          then pure Nothing
          else do
            checkError count
            Just <$> namedCaptures code matchData (fromIntegral count) bytes
 where
  bytes = TE.encodeUtf8 subject
  compile = BS.useAsCStringLen (TE.encodeUtf8 ("\\A(?:" <> pattern <> ")\\z")) $ \(ptr, len) ->
    alloca $ \err -> alloca $ \offset -> do
      code <- P.pcre2_compile (castPtr ptr) (fromIntegral len) P.pcre2_DOTALL err offset nullPtr
      when (code == nullPtr) (peek err >>= regexError)
      pure code
  newMatchData code = do
    matchData <- P.pcre2_match_data_create_from_pattern code nullPtr
    when (matchData == nullPtr) (fail "could not allocate PCRE2 match data")
    pure matchData

namedCaptures :: Ptr P.Pcre2_code -> Ptr P.Pcre2_match_data -> Int -> BS.ByteString -> IO (Map.Map Text Text)
namedCaptures code matchData matchedCount bytes = do
  count <- patternInfo code P.pcre2_INFO_NAMECOUNT :: IO CUInt
  width <- patternInfo code P.pcre2_INFO_NAMEENTRYSIZE :: IO CUInt
  table <- patternInfo code P.pcre2_INFO_NAMETABLE :: IO P.PCRE2_SPTR
  offsets <- P.pcre2_get_ovector_pointer matchData
  fmap (Map.fromList . catMaybes) . forM [0 .. fromIntegral count - 1] $ \i -> do
    -- PCRE2 name-table entries start with a two-byte big-endian group number.
    let entry = table `plusPtr` (i * fromIntegral width) :: P.PCRE2_SPTR
    hi <- peekElemOff entry 0
    lo <- peekElemOff entry 1
    let group = fromIntegral hi * 256 + fromIntegral lo
    if group >= matchedCount
      then pure Nothing
      else do
        name <- BS.packCString (entry `plusPtr` 2)
        start <- peekElemOff offsets (2 * group)
        end <- peekElemOff offsets (2 * group + 1)
        -- Unset groups before the last participating capture yield empty text.
        let value = if start == end then BS.empty else BS.take (fromIntegral (end - start)) (BS.drop (fromIntegral start) bytes)
        text <- either (fail . show) pure (TE.decodeUtf8' value)
        pure (Just (TE.decodeUtf8 name, text))

patternInfo :: (Storable a) => Ptr P.Pcre2_code -> CUInt -> IO a
patternInfo code field = alloca $ \ptr -> do
  P.pcre2_pattern_info code field ptr >>= checkError
  peek ptr

checkError :: CInt -> IO ()
checkError status = when (status < 0) (regexError status)

regexError :: CInt -> IO a
regexError status = allocaBytes 256 $ \buf -> do
  len <- P.pcre2_get_error_message status buf 256
  if len < 0
    then fail ("PCRE2 error " ++ show status)
    else do
      message <- BS.packCStringLen (castPtr buf, fromIntegral len)
      fail (T.unpack (TE.decodeUtf8 message))
