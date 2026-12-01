{-# LANGUAGE OverloadedStrings #-}

-- | The local packages of a cabal project, as cabal sees them.
--
-- Whenever cabal plans a build it writes @plan.json@ into the cache of its
-- build directory. That file is cabal's interface for other tools. It lists
-- every unit of the plan, and for the units of local packages where their
-- source is and where they are built. Reading it lets a tool leave it to
-- cabal, and so to the project file, to say which packages there are.
--
-- This reads only what is needed to find the libraries of local packages. The
-- @cabal-plan@ package reads all of it.
module ProjectPlan
  ( Plan (..)
  , LocalLibrary (..)
  , libraryName
  , readPlan
  ) where

import Control.Monad (join)
import Data.Aeson (Value, eitherDecodeFileStrict)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Parser, parseEither, withObject, (.:), (.:?))
import Data.List (stripPrefix)
import Data.List qualified as List
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import System.FilePath ((</>))

data Plan = Plan
  { planCompiler :: String
  -- ^ The compiler the plan is for, such as @ghc-9.14.1@.
  , planCompilerAbi :: Maybe String
  -- ^ What tells apart compilers of the same version that can't share what
  -- they build.
  , planLibraries :: Map String LocalLibrary
  -- ^ The libraries of the local packages, by 'libraryName'. That is the
  -- main library of each package that has one, and its sublibraries.
  , planDepends :: Map String [String]
  -- ^ What each unit of the plan depends on, by the id of the unit. That is
  -- every unit, local or not.
  }

data LocalLibrary = LocalLibrary
  { libPackage :: String
  , libSublibrary :: Maybe String
  -- ^ The name of a sublibrary, or nothing for the main library.
  , libSource :: FilePath
  -- ^ The directory of the package.
  , libDist :: FilePath
  -- ^ The directory the library is built in.
  , libUnitId :: String
  -- ^ The id of the unit that the library is, or is part of.
  , libDepends :: [String]
  -- ^ The ids of the units it depends on.
  }

-- | The name of a library as cabal writes it, which is @package@ for a main
-- library and @package:sublibrary@ for a sublibrary.
libraryName :: String -> Maybe String -> String
libraryName package = maybe package ((package ++ ":") ++)

-- | Read the plan from a build directory, after cabal has planned a build
-- there.
readPlan :: FilePath -> IO (Either String Plan)
readPlan builddir = (parseEither plan =<<) <$> eitherDecodeFileStrict file
  where
    file = builddir </> "cache" </> "plan.json"

plan :: Value -> Parser Plan
plan = withObject "plan" $ \o -> do
  compiler <- o .: "compiler-id"
  abi <- o .:? "compiler-abi"
  units <- traverse unit =<< o .: "install-plan"
  pure
    Plan
      { planCompiler = compiler
      , planCompilerAbi = abi
      , planLibraries = Map.fromList [(libraryName (libPackage l) (libSublibrary l), l) | (_, _, ls) <- units, l <- ls]
      , planDepends = Map.fromListWith (++) [(unitId, depends) | (unitId, depends, _) <- units]
      }

-- | The id of a unit of the plan, the ids of the units it depends on, and
-- its libraries if it is of a local package.
--
-- A package is built either one component to a unit, with a @component-name@
-- and what it @depends@ on, or as a whole, with its @components@ in one unit
-- and each with what it depends on. A library component is named @lib@ when
-- it is the main library and @lib:name@ when it is a sublibrary.
unit :: Value -> Parser (String, [String], [LocalLibrary])
unit = withObject "unit" $ \o -> do
  unitId <- o .: "id"
  name <- o .: "pkg-name"
  style <- o .:? "style"
  source <- fmap join . traverse localSource =<< o .:? "pkg-src"
  dist <- o .:? "dist-dir"
  component <- o .:? "component-name"
  depends <- fromMaybe [] <$> o .:? "depends"
  components <- maybe (pure []) (traverse componentDepends . KeyMap.toList) =<< o .:? "components"
  let named = [(c, depends) | Just c <- [component]] ++ components
  pure
    ( unitId
    , List.nub $ depends ++ concatMap snd components
    , case (style, source, dist) of
        (Just ("local" :: String), Just dir, Just built) ->
          [LocalLibrary name sublibrary dir built unitId needs | (c, needs) <- named, Just sublibrary <- [library c]]
        _ -> []
    )
  where
    library "lib" = Just Nothing
    library c = Just <$> stripPrefix "lib:" c

    componentDepends (name, value) =
      (,) (Key.toString name) <$> withObject "component" (fmap (fromMaybe []) . (.:? "depends")) value

-- | The directory of a package whose source is local, and not from a
-- repository or an archive.
localSource :: Value -> Parser (Maybe FilePath)
localSource = withObject "pkg-src" $ \o -> do
  kind <- o .: "type"
  if kind == ("local" :: String) then Just <$> o .: "path" else pure Nothing
