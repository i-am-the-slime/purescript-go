-- | A program that talks in lines while it runs: lines go to its standard input and come back
-- | from its standard output, as with a language server or a JSON-RPC agent.
-- |
-- | `spawn` starts it, `send` writes a line, `receive` blocks its thread until the next line
-- | comes (from `Aff`: `toAff (receive process)`), and `stop` ends it.
module Go.OS.Exec.Lines
  ( LineProcess
  , Line(..)
  , SpawnError(..)
  , spawn
  , send
  , receive
  , stop
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Generic.Rep (class Generic)
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype)
import Data.Show.Generic (genericShow)
import Effect (Effect)
import Go.Error (GoError)
import Go.FilePath (FilePath)
import Go.IO.Internal (IO(..))
import Go.OS (Arg)
import Go.OS.Exec (Program)

-- | A started program whose standard input and output are ours to talk to.
foreign import data LineProcess :: Type

-- | One line of text, without its line break.
newtype Line = Line String

data SpawnError
  = ProgramNotFound Program
  | DirectoryNotFound FilePath
  | StartFailed GoError

-- | Starts the program with the arguments in the directory. Its standard error goes to this
-- | program's own, and it inherits this program's environment.
spawn :: Program -> Array Arg -> FilePath -> Effect (Either SpawnError LineProcess)
spawn program arguments directory =
  spawnImpl Right (Left (ProgramNotFound program)) (Left (DirectoryNotFound directory)) (Left <<< StartFailed) program arguments directory

foreign import spawnImpl
  :: forall result
   . (LineProcess -> result)
  -> result
  -> result
  -> (GoError -> result)
  -> Program
  -> Array Arg
  -> FilePath
  -> Effect result

-- | Writes the line and a line break; `false` once the program no longer reads. Lines sent from
-- | several threads arrive whole, one after the other.
send :: LineProcess -> Line -> Effect Boolean
send = sendImpl

foreign import sendImpl :: LineProcess -> Line -> Effect Boolean

-- | Blocks this thread until the program writes its next line, or `Nothing` once it closed its
-- | standard output, usually by exiting. A last line without a line break still arrives.
receive :: LineProcess -> IO (Maybe Line)
receive process = IO (receiveImpl Nothing Just process)

foreign import receiveImpl :: forall result. result -> (Line -> result) -> LineProcess -> Effect result

-- | Closes the program's standard input and kills it. A waiting `receive` then gets `Nothing`.
stop :: LineProcess -> Effect Unit
stop = stopImpl

foreign import stopImpl :: LineProcess -> Effect Unit

derive instance Newtype Line _
derive newtype instance Eq Line
derive newtype instance Ord Line
derive newtype instance Show Line
derive instance Generic SpawnError _
instance Show SpawnError where
  show = genericShow
