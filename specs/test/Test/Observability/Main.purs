module Test.Observability.Main where

import Prelude

import Effect (Effect)
import Test.Go.Net.DiagnosticsSpec as DiagnosticsSpec
import Test.Go.OTelSpec as OTelSpec
import Test.Spec.Reporter.Console (consoleReporter)
import Test.Spec.Runner.Go (runSpecAndExitProcess)

-- | go-otel, go-prometheus and go-diagnostics, in a program of their own: OpenTelemetry's globals
-- | are installed once per program.
main :: Effect Unit
main = runSpecAndExitProcess [ consoleReporter ] do
  OTelSpec.spec
  DiagnosticsSpec.spec
