-- | Logs that name the trace they were written in, so a log search leads to the trace and back.
-- |
-- | ```purescript
-- | logger' <- withCurrentTrace logger
-- | Slog.info logger' "user created" { id: 42 }
-- | -- … msg="user created" trace_id=4bf92f3577b34da6a3ce929d0e0e4736 span_id=00f067aa0ba902b7 id=42
-- | ```
module Go.OTel.Slog
  ( withTrace
  , withCurrentTrace
  ) where

import Prelude

import Go.IO.Context (Context)
import Go.Log.Slog (Logger)
import Go.OTel.Trace (class MonadTrace, traceContext)

-- | The logger with `trace_id` and `span_id` of the context's span on every record, or the logger
-- | as it is outside any span.
withTrace :: Context -> Logger -> Logger
withTrace = withTraceImpl

withCurrentTrace :: forall m. MonadTrace m => Logger -> m Logger
withCurrentTrace logger = traceContext <#> \context -> withTrace context logger

foreign import withTraceImpl :: Context -> Logger -> Logger
