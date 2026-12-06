-- | A client that reads an event stream frame by frame, as it arrives, to watch a server stream.
module Test.Go.Net.EventStreamClient
  ( EventStreamClient
  , Frame(..)
  , open
  , header
  , nextFrame
  , hangUp
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Go.Error (GoError)
import Go.IO.Internal (IO(..))
import Go.Net.HTTP (HeaderName(..), HeaderValue(..), URL(..))

-- | An open GET of an event stream.
foreign import data EventStreamClient :: Type

-- | The lines of one event or comment, without the blank line that ends it.
newtype Frame = Frame String

derive instance Newtype Frame _
derive newtype instance Eq Frame
derive newtype instance Show Frame

-- | Sends the GET and returns once the headers are there, leaving the body to read.
open :: URL -> IO (Either GoError EventStreamClient)
open url = IO (openImpl Left Right (un URL url))

foreign import openImpl :: forall r. (GoError -> r) -> (EventStreamClient -> r) -> String -> Effect r

-- | The first value of the response header.
header :: HeaderName -> EventStreamClient -> Maybe HeaderValue
header name client = headerImpl Nothing (Just <<< HeaderValue) (un HeaderName name) client

foreign import headerImpl :: forall r. r -> (String -> r) -> String -> EventStreamClient -> r

-- | The next frame, waiting for it, or `Nothing` once the server has ended the stream.
nextFrame :: EventStreamClient -> IO (Maybe Frame)
nextFrame client = IO (nextFrameImpl Nothing (Just <<< Frame) client)

foreign import nextFrameImpl :: forall r. r -> (String -> r) -> EventStreamClient -> Effect r

-- | Closes the connection, as a browser tab that goes away does.
hangUp :: EventStreamClient -> IO Unit
hangUp client = IO (hangUpImpl client)

foreign import hangUpImpl :: EventStreamClient -> Effect Unit
