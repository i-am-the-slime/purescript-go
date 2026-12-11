module Test.Main where

import Prelude

import Effect (Effect)
import Test.Go.Archive.ArchiveSpec as ArchiveSpec
import Test.Go.BytesSpec as BytesSpec
import Test.Go.Compress.CompressSpec as CompressSpec
import Test.Go.Encoding.BaseSpec as BaseSpec
import Test.Go.ConfigSpec as ConfigSpec
import Test.Go.Database.SQLSpec as SQLSpec
import Test.Go.Crypto.HashSpec as HashSpec
import Test.Go.Crypto.KeySpec as KeySpec
import Test.Go.Crypto.PasswordSpec as PasswordSpec
import Test.Go.Crypto.PrimitivesSpec as PrimitivesSpec
import Test.Go.JWKSSpec as JWKSSpec
import Test.Go.JWTSpec as JWTSpec
import Test.Go.Net.SecuritySpec as NetSecuritySpec
import Test.Go.OAuthSpec as OAuthSpec
import Test.Go.Encoding.CSVSpec as CSVSpec
import Test.Go.IO.ChannelSpec as ChannelSpec
import Test.Go.IO.QueueSpec as QueueSpec
import Test.Go.IO.SemaphoreSpec as SemaphoreSpec
import Test.Go.IO.ContextAffSpec as ContextAffSpec
import Test.Go.IO.ReaderWriterSpec as ReaderWriterSpec
import Test.Go.IOSpec as IOSpec
import Test.Go.Log.SlogSpec as SlogSpec
import Test.Go.Net.WebSocketSpec as WebSocketSpec
import Test.Go.Net.EventStreamSpec as EventStreamSpec
import Test.Go.Net.HTTPSpec as HTTPSpec
import Test.Go.Options.ApplicativeSpec as OptparseSpec
import Test.Go.OS.ExecSpec as ExecSpec
import Test.Go.OS.ExecLinesSpec as ExecLinesSpec
import Test.Go.OS.FileSpec as FileSpec
import Test.Go.OS.SignalSpec as SignalSpec
import Test.Go.OS.StdioSpec as StdioSpec
import Test.Go.MapSpec as MapSpec
import Test.Go.OSSpec as OSSpec
import Test.Go.Path.FilepathSpec as FilepathSpec
import Test.Go.Strings.BuilderSpec as BuilderSpec
import Test.Go.TimeSpec as TimeSpec
import Test.Spec (Spec)
import Test.Spec.Reporter.Console (consoleReporter)
import Test.Spec.Runner.Go (runSpecAndExitProcess)
import Test.Spec.Runner.GoSpec as RunnerSpec

-- | Runs the specs, unless the specs started this binary as a child to pipe into.
main :: Effect Unit
main = do
  isChild <- StdioSpec.child `orElse` IOSpec.child `orElse` RunnerSpec.child `orElse` SignalSpec.child `orElse` SlogSpec.child `orElse` OptparseSpec.child
  unless isChild (runSpecAndExitProcess [ consoleReporter ] specs)
  where
  orElse first second = first >>= if _ then pure true else second

specs :: Spec Unit
specs = do
  OSSpec.spec
  FileSpec.spec
  ExecSpec.spec
  ExecLinesSpec.spec
  StdioSpec.spec
  BytesSpec.spec
  HashSpec.spec
  PrimitivesSpec.spec
  PasswordSpec.spec
  KeySpec.spec
  JWTSpec.spec
  JWKSSpec.spec
  NetSecuritySpec.spec
  OAuthSpec.spec
  CSVSpec.spec
  FilepathSpec.spec
  TimeSpec.spec
  HTTPSpec.spec
  EventStreamSpec.spec
  WebSocketSpec.spec
  ReaderWriterSpec.spec
  BaseSpec.spec
  CompressSpec.spec
  ArchiveSpec.spec
  IOSpec.spec
  ChannelSpec.spec
  SemaphoreSpec.spec
  QueueSpec.spec
  ContextAffSpec.spec
  MapSpec.spec
  BuilderSpec.spec
  RunnerSpec.spec
  SignalSpec.spec
  SlogSpec.spec
  OptparseSpec.spec
  SQLSpec.spec
  ConfigSpec.spec
