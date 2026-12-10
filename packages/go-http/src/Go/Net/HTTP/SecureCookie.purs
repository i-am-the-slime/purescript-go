-- | Cookies a client can't read or change: the value is sealed with AES-GCM under a server key,
-- | with the cookie's name and the time of sealing, so that a value moved to another cookie, or
-- | older than the maximum age, doesn't open.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Net.HTTP.SecureCookie
  ( sealCookie
  , openCookie
  ) where

import Prelude

import Data.Array as Array
import Data.Either (hush)
import Data.Maybe (Maybe(..))
import Data.String.CodeUnits as CodeUnits
import Data.String.Pattern (Pattern(..))
import Data.Number as Number
import Data.DateTime.Instant (unInstant)
import Data.Time.Duration (Milliseconds(..), Seconds(..))
import Effect (Effect)
import Effect.Now (now)
import Go.Bytes as Bytes
import Go.Crypto.AES (AESKey, AssociatedData(..), Sealed(..), open, seal)
import Go.Encoding.Base64 (Encoding(..), decode, encode)
import Go.Net.HTTP.Cookie (CookieName(..))

-- | The value sealed for the cookie of this name, as cookie-safe text: unpadded base64url.
sealCookie :: AESKey -> CookieName -> String -> Effect String
sealCookie key (CookieName name) value = do
  seconds <- nowSeconds
  Sealed sealed <- seal key (AssociatedData (Bytes.fromString name)) (Bytes.fromString (show seconds <> "|" <> value))
  pure (encode RawURLEncoding sealed)

-- | The value, if it was sealed for this cookie by one of the keys, at most `maxAge` ago. Give the
-- | current key first and retired ones after it, to rotate keys without logging everyone out.
openCookie :: Array AESKey -> CookieName -> Seconds -> String -> Effect (Maybe String)
openCookie keys (CookieName name) (Seconds maxAge) text = do
  seconds <- nowSeconds
  pure do
    sealed <- hush (decode RawURLEncoding text)
    plaintext <- Array.findMap (\key -> hush (open key (AssociatedData (Bytes.fromString name)) (Sealed sealed))) keys
    let content = Bytes.toString plaintext
    separator <- CodeUnits.indexOf (Pattern "|") content
    sealedAt <- Number.fromString (CodeUnits.take separator content)
    if seconds - sealedAt <= maxAge && sealedAt <= seconds + 60.0 then Just (CodeUnits.drop (separator + 1) content) else Nothing

nowSeconds :: Effect Number
nowSeconds = do
  instant <- now
  let Milliseconds milliseconds = unInstant instant
  pure (Number.floor (milliseconds / 1000.0))
