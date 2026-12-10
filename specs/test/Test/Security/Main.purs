module Test.Security.Main where

import Prelude

import Effect (Effect)
import Test.Go.Crypto.KeySpec as KeySpec
import Test.Go.Crypto.PasswordSpec as PasswordSpec
import Test.Go.Crypto.PrimitivesSpec as PrimitivesSpec
import Test.Spec.Reporter.Console (consoleReporter)
import Test.Spec.Runner.Go (runSpecAndExitProcess)

main :: Effect Unit
main = runSpecAndExitProcess [ consoleReporter ] do
  PrimitivesSpec.spec
  PasswordSpec.spec
  KeySpec.spec
