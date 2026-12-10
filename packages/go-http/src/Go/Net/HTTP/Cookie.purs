-- | Cookies: read from a request, set on a response. Cookies are `Secure`, `HttpOnly` and
-- | `SameSite=Lax` unless the options say otherwise.
-- |
-- | DRAFT API: the names and types here are still being designed.
module Go.Net.HTTP.Cookie
  ( CookieName(..)
  , SameSite(..)
  , CookieOptions
  , cookie
  , setCookie
  , deleteCookie
  ) where

import Prelude

import Data.Int (round)
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Data.Time.Duration (Seconds(..))
import Effect.Exception.Unsafe (unsafeThrow)
import Go.Net.HTTP (HeaderName(..), HeaderValue(..), Request, Response, withHeader)
import Prim.Row (class Nub, class Union)
import Record as Record

newtype CookieName = CookieName String

derive instance Newtype CookieName _
derive newtype instance Eq CookieName
derive newtype instance Show CookieName

data SameSite = Lax | Strict | None

derive instance Eq SameSite

-- | `maxAge` of `Seconds 0.0` makes a session cookie, which the browser drops when it closes.
type CookieOptions =
  ( path :: String
  , domain :: String
  , maxAge :: Seconds
  , secure :: Boolean
  , httpOnly :: Boolean
  , sameSite :: SameSite
  )

defaultCookieOptions :: { | CookieOptions }
defaultCookieOptions = { path: "/", domain: "", maxAge: Seconds 0.0, secure: true, httpOnly: true, sameSite: Lax }

cookie :: CookieName -> Request -> Maybe String
cookie (CookieName name) request = cookieImpl Nothing Just name request

foreign import cookieImpl :: forall r. r -> (String -> r) -> String -> Request -> r

-- | Adds a `Set-Cookie` header. A name or value that isn't a valid cookie is a bug, so it throws.
setCookie
  :: forall options rest merged
   . Union options rest CookieOptions
  => Union options CookieOptions merged
  => Nub merged CookieOptions
  => CookieName
  -> String
  -> { | options }
  -> Response
  -> Response
setCookie name value given answer = withHeader (HeaderName "Set-Cookie") (HeaderValue (setCookieText name value (Record.merge given defaultCookieOptions))) answer

-- | Tells the browser to drop the cookie. Path and domain must be the ones it was set with.
deleteCookie :: CookieName -> { path :: String, domain :: String } -> Response -> Response
deleteCookie name { path, domain } answer = withHeader (HeaderName "Set-Cookie") (HeaderValue (setCookieText name "" (defaultCookieOptions { path = path, domain = domain, maxAge = Seconds (-1.0) }))) answer

setCookieText :: CookieName -> String -> { | CookieOptions } -> String
setCookieText (CookieName name) value options =
  case setCookieTextImpl name value options.path options.domain maxAge options.secure options.httpOnly sameSite of
    "" -> unsafeThrow ("setCookie: not a valid cookie: " <> show name)
    text -> text
  where
  Seconds seconds = options.maxAge
  maxAge = if seconds < 0.0 then -1 else round seconds
  sameSite = case options.sameSite of
    Lax -> 0
    Strict -> 1
    None -> 2

foreign import setCookieTextImpl :: String -> String -> String -> String -> Int -> Boolean -> Boolean -> Int -> String
