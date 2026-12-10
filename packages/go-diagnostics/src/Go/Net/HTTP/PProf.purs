-- | Go's pprof profiles, for `go tool pprof http://localhost:8080/debug/pprof/heap`.
-- |
-- | ```purescript
-- | handler request
-- |   | String.startsWith "/debug/pprof/" (un Path (HTTP.path request)) = pure PProf.profilesResponse
-- |   | otherwise = app request
-- | ```
-- |
-- | Serve them on an address only you reach, such as a second server on `localhost:6060`: a
-- | profile shows the program's insides and a CPU profile costs while it runs.
module Go.Net.HTTP.PProf
  ( profiles
  , profilesResponse
  ) where

import Go.Net.HTTP (Response, TakeOver, takeOver)

-- | Answers any path under `/debug/pprof/`.
profiles :: TakeOver
profiles = profilesImpl

profilesResponse :: Response
profilesResponse = takeOver profiles

foreign import profilesImpl :: TakeOver
