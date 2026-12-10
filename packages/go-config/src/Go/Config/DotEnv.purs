-- | `.env` files: `NAME=value` lines that `load` puts into the process environment.
-- |
-- | ```
-- | # a comment
-- | export DATABASE=app.db        # `export ` is optional, and a comment can follow a value
-- | GREETING="moin\nmoin"         # double quotes take \n, \t, \r, \", \\ and \$
-- | PATTERN='${not} expanded'     # single quotes take the text as it is
-- | URL=http://${HOST}:$PORT/     # ${NAME} and $NAME are variables set before
-- | KEY="first line
-- | second line"                  # quotes can span lines
-- | ```
module Go.Config.DotEnv
  ( Variable
  , load
  , loadOverriding
  , parse
  ) where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Foldable (foldl, for_)
import Data.Maybe (Maybe(..), fromMaybe, isJust)
import Data.Newtype (un)
import Data.String.CodeUnits (fromCharArray, toCharArray)
import Data.Traversable (traverse)
import Data.Tuple.Nested (type (/\), (/\))
import Effect (Effect)
import Go.Config (ConfigError(..), syntaxError)
import Go.FilePath (FilePath)
import Go.OS (EnvName(..), EnvValue(..))
import Go.OS as OS

type Variable = { name :: EnvName, value :: EnvValue }

-- | Sets the file's variables that the environment doesn't have yet, so the environment wins.
-- | A variable's `${NAME}` takes the value `NAME` has once the lines before it are loaded.
load :: FilePath -> Effect (Either ConfigError Unit)
load = loadWith \name -> OS.lookupEnv name <#> isJust >>> not

-- | Sets all of the file's variables, so the file wins.
loadOverriding :: FilePath -> Effect (Either ConfigError Unit)
loadOverriding = loadWith \_ -> pure true

-- | The file's variables in order, a `${NAME}` taking the value of a variable before it, or
-- | nothing.
parse :: String -> Either ConfigError (Array Variable)
parse text = entriesOf text <#> \entries -> Array.reverse (foldl resolveEarlier [] entries)
  where
  resolveEarlier earlier { name, pieces } =
    Array.cons { name, value: EnvValue (foldMapPieces (lookupEarlier earlier) pieces) } earlier
  lookupEarlier earlier wanted = Array.find (\{ name } -> name == wanted) earlier <#> _.value

loadWith :: (EnvName -> Effect Boolean) -> FilePath -> Effect (Either ConfigError Unit)
loadWith shouldSet path = OS.readFile path >>= case _ of
  Left error -> pure (Left (FileError error))
  Right text -> traverse setAll (entriesOf text)
  where
  setAll entries = for_ entries \{ name, pieces } -> do
    wanted <- shouldSet name
    when wanted do
      value <- traverse resolveFromEnvironment pieces <#> Array.fold
      void (OS.setenv name (EnvValue value))
  resolveFromEnvironment = case _ of
    Literal text -> pure text
    Reference name -> OS.lookupEnv name <#> maybe "" (un EnvValue)
  maybe fallback f = fromMaybe fallback <<< map f

-- | A value is literal text and references to other variables.
data Piece
  = Literal String
  | Reference EnvName

type Entry = { name :: EnvName, pieces :: Array Piece }

foldMapPieces :: (EnvName -> Maybe EnvValue) -> Array Piece -> String
foldMapPieces lookup = Array.foldMap case _ of
  Literal text -> text
  Reference name -> fromMaybe "" (lookup name <#> un EnvValue)

-- | Where the parser is: the index of a character, and the line it's on.
type Position = { index :: Int, line :: Int, lineStart :: Int }

entriesOf :: String -> Either ConfigError (Array Entry)
entriesOf text = lines { index: 0, line: 1, lineStart: 0 } []
  where
  characters = toCharArray text
  at position = Array.index characters position.index
  advance position = position { index = position.index + 1 }
  newLine position = { index: position.index + 1, line: position.line + 1, lineStart: position.index + 1 }

  failAt :: forall a. Position -> String -> Either ConfigError a
  failAt position message = Left (syntaxError position.line (position.index - position.lineStart + 1) message)

  lines position entries = do
    let start = skipBlanks position
    case at start of
      Nothing -> Right entries
      Just '\n' -> lines (newLine start) entries
      Just '#' -> lines (toLineEnd start) entries
      Just _ -> do
        entry /\ next <- entryAt (skipExport start)
        lines next (Array.snoc entries entry)

  entryAt position = do
    let name = takeWhile isNameCharacter position
    when (Array.null name || startsWithDigit name) (failAt position "expected a variable name")
    let afterName = skipBlanks (position { index = position.index + Array.length name })
    when (at afterName /= Just '=') (failAt afterName ("expected = after " <> fromCharArray name))
    pieces /\ next <- valueAt (skipBlanks (advance afterName))
    Right ({ name: EnvName (fromCharArray name), pieces } /\ next)

  valueAt position = case at position of
    Just '\'' -> singleQuoted (advance position) position [] >>= closingQuoteAt
    Just '"' -> doubleQuoted (advance position) position [] [] >>= closingQuoteAt
    _ -> unquoted position [] []

  closingQuoteAt (pieces /\ position) = do
    let after = skipBlanks position
    case at after of
      Nothing -> Right (pieces /\ after)
      Just '\n' -> Right (pieces /\ newLine after)
      Just '#' -> Right (pieces /\ newLine (toLineEnd after))
      Just _ -> failAt after "unexpected text after the closing quote"

  singleQuoted position opening text = case at position of
    Nothing -> failAt opening "unterminated single-quoted value"
    Just '\'' -> Right ([ Literal (fromCharArray text) ] /\ advance position)
    Just '\n' -> singleQuoted (newLine position) opening (Array.snoc text '\n')
    Just character -> singleQuoted (advance position) opening (Array.snoc text character)

  doubleQuoted position opening pieces text = case at position of
    Nothing -> failAt opening "unterminated double-quoted value"
    Just '"' -> Right (withText pieces text /\ advance position)
    Just '\\' -> case at (advance position) of
      Just escaped -> doubleQuoted (advance (advance position)) opening pieces (Array.snoc text (unescape escaped))
      Nothing -> failAt opening "unterminated double-quoted value"
    Just '$' -> do
      reference /\ next <- referenceAt position
      doubleQuoted next opening (Array.snoc (withText pieces text) reference) []
    Just '\n' -> doubleQuoted (newLine position) opening pieces (Array.snoc text '\n')
    Just character -> doubleQuoted (advance position) opening pieces (Array.snoc text character)

  unquoted position pieces text = case at position of
    Nothing -> Right (withText pieces (trimEnd text) /\ position)
    Just '\n' -> Right (withText pieces (trimEnd text) /\ newLine position)
    Just '#' | Array.null text || isBlank (Array.last text) ->
      Right (withText pieces (trimEnd text) /\ newLine (toLineEnd position))
    Just '$' -> do
      reference /\ next <- referenceAt position
      unquoted next (Array.snoc (withText pieces text) reference) []
    Just character -> unquoted (advance position) pieces (Array.snoc text character)

  -- `${NAME}` or `$NAME`; a `$` before anything else is just a `$`.
  referenceAt position = case at (advance position) of
    Just '{' -> do
      let nameStart = advance (advance position)
      let name = takeWhile isNameCharacter nameStart
      let closing = nameStart { index = nameStart.index + Array.length name }
      when (at closing /= Just '}') (failAt position "expected } after ${ and a variable name")
      Right (Reference (EnvName (fromCharArray name)) /\ advance closing)
    _ -> do
      let name = takeWhile isNameCharacter (advance position)
      if Array.null name then Right (Literal "$" /\ advance position)
      else Right (Reference (EnvName (fromCharArray name)) /\ position { index = position.index + 1 + Array.length name })

  withText pieces text = if Array.null text then pieces else Array.snoc pieces (Literal (fromCharArray text))

  takeWhile predicate position = Array.takeWhile predicate (Array.drop position.index characters)

  skipBlanks position = position { index = position.index + Array.length (takeWhile (isBlank <<< Just) position) }

  skipExport position =
    if takeWhile isNameCharacter position == toCharArray "export" && isBlank (at (position { index = position.index + 6 })) then skipBlanks (position { index = position.index + 6 })
    else position

  toLineEnd position = position { index = position.index + Array.length (takeWhile (_ /= '\n') position) }

  trimEnd text = Array.reverse (Array.dropWhile (isBlank <<< Just) (Array.reverse text))

  startsWithDigit name = case Array.head name of
    Just character -> character >= '0' && character <= '9'
    Nothing -> false

isNameCharacter :: Char -> Boolean
isNameCharacter character =
  (character >= 'a' && character <= 'z')
    || (character >= 'A' && character <= 'Z')
    || (character >= '0' && character <= '9')
    || character == '_'
    || character == '.'

isBlank :: Maybe Char -> Boolean
isBlank = case _ of
  Just ' ' -> true
  Just '\t' -> true
  Just '\r' -> true
  _ -> false

unescape :: Char -> Char
unescape = case _ of
  'n' -> '\n'
  't' -> '\t'
  'r' -> '\r'
  other -> other
