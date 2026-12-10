module Test.Go.Net.SelfSigned (SelfSigned, selfSigned) where

import Effect (Effect)

-- | A self-signed certificate for 127.0.0.1, and its key, both PEM.
type SelfSigned = { certificate :: String, key :: String }

selfSigned :: Effect SelfSigned
selfSigned = selfSignedImpl \certificate key -> { certificate, key }

foreign import selfSignedImpl :: forall r. (String -> String -> r) -> Effect r
