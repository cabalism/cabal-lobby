-- | Run a cabal command in a build directory of its own.
--
-- This is an external command of cabal. With the @cabal-confine@ executable
-- on the path, @cabal confine@ runs it.
--
-- > cabal confine haddock lib:thing
--
-- Some commands configure the packages of a project their own way, and so
-- have the next command that wants them another way configure and build
-- them again. @cabal haddock@ is one. It turns documentation on, which
-- @cabal build@ has off. Confined to a build directory of its own, such a
-- command leaves the build directory of the others alone.
--
-- Which build directory a command is confined to is its partition. A
-- command that isn't given one and has none of its own is run as it is.
module Main (main) where

import Data.List (isPrefixOf, stripPrefix)
import Data.Maybe (fromMaybe)
import Options.Applicative qualified as O
import System.Environment (getArgs, lookupEnv)
import System.Exit (exitWith)
import System.Process (delegate_ctlc, proc, showCommandForUser, waitForProcess, withCreateProcess)

-------------------------------------------------------------------------------
-- Options
-------------------------------------------------------------------------------

data Options = Options
  { optPartition :: Maybe String
  , optPrint :: Bool
  , optCommand :: String
  , optArguments :: [String]
  -- ^ What follows the command, passed on as it is.
  }

options :: O.Parser Options
options =
  Options
    <$> O.optional
      ( O.strOption $
          O.long "partition"
            <> O.metavar "NAME"
            <> O.help "The partition to confine the command to, which has it build in dist-newstyle-NAME. Without this, the command's own partition is used, if it has one."
      )
    <*> O.switch
      ( O.long "print"
          <> O.help "Print the command that would be run, and don't run it"
      )
    <*> O.strArgument
      ( O.metavar "COMMAND"
          <> O.help "The cabal command to run"
      )
    <*> O.many
      ( O.strArgument $
          O.metavar "ARGUMENTS..."
            <> O.help "Its arguments, passed on as they are"
      )

-------------------------------------------------------------------------------
-- Partitions
-------------------------------------------------------------------------------

-- | The partition a command has of its own, when it has one. Those that do
-- are the commands that configure packages another way than @cabal build@
-- does.
--
-- A command can be given with one of cabal's prefixes, as in @v2-haddock@.
ownPartition :: String -> Maybe String
ownPartition command = lookup (unprefixed command) partitions
  where
    unprefixed c = fromMaybe c . foldr (\prefix found -> maybe found Just $ stripPrefix prefix c) Nothing $ ["v2-", "new-"]

    partitions =
      [ ("haddock", "haddock")
      , ("haddock-project", "haddock")
      , ("repl", "repl")
      ]

-- | The build directory of a partition.
buildDirectory :: String -> FilePath
buildDirectory = ("dist-newstyle-" ++)

-- | Whether the arguments of a command already say which build directory to
-- use. What follows @--@ is for a program the command runs and not for the
-- command.
givesBuildDirectory :: [String] -> Bool
givesBuildDirectory = any isBuildDirectory . takeWhile (/= "--")
  where
    isBuildDirectory argument = argument == "--builddir" || "--builddir=" `isPrefixOf` argument

-- | The arguments for cabal that run a command confined to its partition.
-- The build directory goes straight after the command, ahead of any @--@.
-- It is left out when the command has no partition, or already says which
-- build directory to use.
confined :: Options -> [String]
confined opts = optCommand opts : directory ++ optArguments opts
  where
    partition = maybe (ownPartition $ optCommand opts) Just $ optPartition opts
    directory =
      [ "--builddir=" ++ buildDirectory name
      | Just name <- [partition]
      , not . givesBuildDirectory $ optArguments opts
      ]

-------------------------------------------------------------------------------
-- Main
-------------------------------------------------------------------------------

main :: IO ()
main = do
  -- Older versions of cabal give an external command its own name as its
  -- first argument.
  args <- withoutOwnName <$> getArgs
  opts <- O.handleParseResult $ O.execParserPure O.defaultPrefs (O.info (options O.<**> O.helper) description) args
  cabal <- fromMaybe "cabal" <$> lookupEnv "CABAL_EXTERNAL_CABAL_PATH"
  let arguments = confined opts
  if optPrint opts
    then putStrLn $ showCommandForUser "cabal" arguments
    else -- Interrupting the command interrupts it and not only this program.
    withCreateProcess (proc cabal arguments){delegate_ctlc = True} $ \_ _ _ process ->
      exitWith =<< waitForProcess process
  where
    withoutOwnName ("confine" : rest) = rest
    withoutOwnName args = args

    description =
      O.fullDesc
        -- Options after the command are the command's own and not ours.
        <> O.noIntersperse
        <> O.progDesc "Run a cabal command in a build directory of its own"
        <> O.footer "The commands haddock and haddock-project have the partition haddock, and repl has the partition repl. Any other command is run as it is, unless it is given a partition."
