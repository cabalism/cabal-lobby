-- | Document one module of a local package with Haddock, in about a second.
--
-- This is an external command of cabal. With the @cabal-haddock-module@
-- executable on the path, @cabal haddock-module@ runs it.
--
-- > cabal haddock-module Data.Thing
-- > cabal haddock-module src/Data/Thing.hs
--
-- @cabal haddock@ documents a whole library, which has Haddock go through
-- every module of it. This documents one module against the library as cabal
-- has built it. The module's siblings come from the built library and not
-- from their source, so Haddock only has to go through the one module,
-- however many others it depends on.
--
-- It links none of cabal's libraries. What the project is made of is asked of
-- @cabal metadata@, an external command, so the @cabal-metadata@ executable
-- has to be on the path. How the library is compiled is read from the build
-- information that cabal writes when it builds with @--enable-build-info@.
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Exception (finally, try)
import Control.Monad (filterM, forM, forM_, unless, when)
import Data.Aeson (Value, eitherDecodeFileStrict, eitherDecodeStrict)
import Data.Aeson.Key qualified as Key
import Data.Aeson.Types (Parser, parseEither, withObject, (.:), (.:?))
import Data.ByteString qualified as BS
import Data.Char (isSpace)
import Data.List (intercalate, isPrefixOf, stripPrefix)
import Data.List qualified as List
import Data.Maybe (catMaybes, fromMaybe, isJust, listToMaybe)
import GHC.Clock (getMonotonicTime)
import Numeric (showFFloat)
import Options.Applicative qualified as O
import System.Directory
  ( canonicalizePath
  , createDirectoryIfMissing
  , doesDirectoryExist
  , doesFileExist
  , findExecutable
  , getModificationTime
  , listDirectory
  , makeAbsolute
  , removeDirectoryRecursive
  , renameFile
  )
import System.Environment (getArgs, lookupEnv)
import System.Exit (ExitCode (..), die)
import System.FilePath
  ( dropExtension
  , equalFilePath
  , makeRelative
  , splitDirectories
  , takeDirectory
  , takeExtension
  , takeFileName
  , (<.>)
  , (</>)
  )
import System.IO (hClose, hFlush, hPutStr, hPutStrLn, stderr, stdout)
import System.Process

-------------------------------------------------------------------------------
-- Options
-------------------------------------------------------------------------------

data Options = Options
  { optTarget :: String
  , optLibrary :: Maybe String
  , optOutput :: Maybe FilePath
  , optNoBuild :: Bool
  , optWatch :: Bool
  , optHaddock :: Maybe FilePath
  , optHaddockOptions :: [String]
  , optBuildDir :: Maybe FilePath
  , optCompiler :: Maybe FilePath
  , optProjectFile :: Maybe FilePath
  , optCabalOptions :: [String]
  }

options :: O.Parser Options
options =
  Options
    <$> O.strArgument
      ( O.metavar "MODULE"
          <> O.help "The module to document, by name or by the path of its source file"
      )
    <*> O.optional
      ( O.strOption $
          O.long "library"
            <> O.metavar "LIBRARY"
            <> O.help "The library the module is in, when more than one has a module of that name. A library is named package, or package:sublibrary."
      )
    <*> O.optional
      ( O.strOption $
          O.long "output"
            <> O.short 'o'
            <> O.metavar "DIR"
            <> O.help "Where to write the documentation (default: haddock-module in the build directory)"
      )
    <*> O.switch
      ( O.long "no-build"
          <> O.help "Never build the library first. Without this it is built when something other than the module has changed since it was last built."
      )
    <*> O.switch
      ( O.long "watch"
          <> O.help "Keep running, and document the module again each time its source file changes"
      )
    <*> O.optional
      ( O.strOption $
          O.long "with-haddock"
            <> O.metavar "PATH"
            <> O.help "The haddock to run (default: the one beside the compiler)"
      )
    <*> ( O.many . O.strOption $
            O.long "haddock-option"
              <> O.metavar "OPTION"
              <> O.help "Another option for haddock, can be repeated"
        )
    <*> O.optional
      ( O.strOption $
          O.long "builddir"
            <> O.metavar "DIR"
            <> O.help "Build directory to use, as for cabal"
      )
    <*> O.optional
      ( O.strOption $
          O.long "with-compiler"
            <> O.short 'w'
            <> O.metavar "GHC"
            <> O.help "Compiler to use, as for cabal"
      )
    <*> O.optional
      ( O.strOption $
          O.long "project-file"
            <> O.metavar "FILE"
            <> O.help "Project file to use, as for cabal"
      )
    <*> ( O.many . O.strOption $
            O.long "cabal-option"
              <> O.metavar "OPTION"
              <> O.help "Another option to build with, can be repeated. Give the ones the library is usually built with, so that it isn't built again."
        )

-------------------------------------------------------------------------------
-- Running cabal
-------------------------------------------------------------------------------

-- | When this program is run as an external command of cabal, the cabal to
-- run is the one that ran it.
cabalExecutable :: IO FilePath
cabalExecutable = fromMaybe "cabal" <$> lookupEnv "CABAL_EXTERNAL_CABAL_PATH"

-- | Run a program with some input. What it prints goes to our stderr, to
-- keep stdout for the result.
run :: FilePath -> [String] -> String -> IO ()
run exe args input = do
  (Just writing, _, _, process) <-
    createProcess (proc exe args){std_in = CreatePipe, std_out = UseHandle stderr}
  hPutStr writing input
  hClose writing
  code <- waitForProcess process
  unless (code == ExitSuccess) . die $ "haddock-module: " ++ unwords (exe : take 2 args) ++ " failed"

-- | Run a program for what it prints, or nothing if it failed.
output :: FilePath -> [String] -> IO (Maybe BS.ByteString)
output exe args = do
  (_, Just out, _, process) <- createProcess (proc exe args){std_out = CreatePipe}
  printed <- BS.hGetContents out
  code <- waitForProcess process
  pure $ if code == ExitSuccess then Just printed else Nothing

-- | The options that say which build is meant.
buildOptions :: Options -> [String]
buildOptions opts =
  ["--builddir=" ++ dir | Just dir <- [optBuildDir opts]]
    ++ ["--with-compiler=" ++ ghc | Just ghc <- [optCompiler opts]]
    ++ ["--project-file=" ++ file | Just file <- [optProjectFile opts]]

-------------------------------------------------------------------------------
-- The project
-------------------------------------------------------------------------------

-- | A library of a local package, as @cabal metadata@ describes it.
data Library = Library
  { libName :: String
  -- ^ As cabal names it, either @package@ or @package:sublibrary@.
  , libPackage :: String
  , libSublibrary :: Maybe String
  , libSourceDir :: FilePath
  , libSourceDirs :: [FilePath]
  -- ^ Relative to the directory of the package.
  , libExposed :: [String]
  , libOther :: [String]
  , libBuildInfo :: FilePath
  , libCabalFile :: FilePath
  , libUnitId :: String
  , libClosure :: [String]
  -- ^ The ids of the units it depends on, directly and through others.
  }

key :: String -> Key.Key
key = Key.fromString

-- | The libraries of the local packages of the project.
--
-- What @cabal metadata@ says is kept, and used again for as long as it would
-- say the same. Asking takes a fifth of a second, a good part of what it
-- takes to document a module. It would say the same while it is asked with
-- the same options and nothing it goes by has changed since it was asked.
-- It goes by the project files, the @.cabal@ files of the local packages,
-- and cabal's plan, which cabal writes again when it plans something else.
metadata :: Options -> IO [Library]
metadata opts = do
  kept <- keptMetadata
  maybe asked pure kept
  where
    arguments = ["metadata"] ++ buildOptions opts ++ map ("--cabal-option=" ++) (optCabalOptions opts)
    builddir = fromMaybe "dist-newstyle" $ optBuildDir opts
    keptFile = builddir </> "haddock-module-metadata.json"
    -- The options it was asked with, to tell if they are the same.
    keptFor = keptFile <.> "options"

    asked = do
      cabal <- cabalExecutable
      printed <- output cabal arguments
      case printed of
        Nothing -> die "haddock-module: cabal metadata failed. Is cabal-metadata on the path?"
        Just json -> do
          found <- either (die . ("haddock-module: can't read the metadata: " ++)) pure $ parseEither libraries =<< eitherDecodeStrict json
          there <- doesDirectoryExist builddir
          when there $ BS.writeFile keptFile json >> writeFile keptFor (show arguments)
          pure found

    keptMetadata = do
      have <- and <$> traverse doesFileExist [keptFile, keptFor]
      if not have
        then pure Nothing
        else do
          sameOptions <- (== show arguments) . decode <$> BS.readFile keptFor
          parsed <- (parseEither libraries =<<) . eitherDecodeStrict <$> BS.readFile keptFile
          case parsed of
            Right found | sameOptions -> do
              since <- getModificationTime keptFile
              inputs <- filterM doesFileExist $ projectFilesOf opts ++ (builddir </> "cache" </> "plan.json") : map libCabalFile found
              changed <- or <$> traverse (fmap (> since) . getModificationTime) inputs
              pure $ if changed then Nothing else Just found
            _ -> pure Nothing

    libraries :: Value -> Parser [Library]
    libraries = withObject "metadata" $ \o -> do
      packages <- o .: key "packages"
      fmap concat . forM (packages :: [Value]) . withObject "package" $ \p -> do
        package <- p .: key "name"
        cabalFile <- p .: key "cabal-file"
        described <- p .: key "libraries"
        forM (described :: [Value]) . withObject "library" $ \l ->
          Library
            <$> l .: key "name"
            <*> pure package
            <*> l .:? key "sublibrary"
            <*> l .: key "source-dir"
            <*> l .: key "hs-source-dirs"
            <*> l .: key "exposed-modules"
            <*> l .: key "other-modules"
            <*> l .: key "build-info-file"
            <*> pure cabalFile
            <*> l .: key "unit-id"
            <*> l .: key "dependency-closure"

-- | The project file and the files beside it that cabal also reads.
projectFilesOf :: Options -> [FilePath]
projectFilesOf opts = [project, project <.> "local", project <.> "freeze"]
  where
    project = fromMaybe "cabal.project" $ optProjectFile opts

-- | The libraries that have a module, with the module's name. The module is
-- given by name or by the path of its source file.
owners :: [Library] -> String -> IO [(Library, String)]
owners libraries target = do
  isFile <- doesFileExist target
  if isFile
    then do
      file <- canonicalizePath target
      fmap catMaybes . forM libraries $ \library -> do
        dirs <- traverse (canonicalizePath . (libSourceDir library </>)) $ libSourceDirs library
        pure . listToMaybe $
          [ (library, modul)
          | dir <- dirs
          , let relative = makeRelative dir file
          , not $ ".." `isPrefixOf` relative
          , relative /= file
          , let modul = intercalate "." . splitDirectories $ dropExtension relative
          , modul `elem` modulesOf library
          ]
    else pure [(library, target) | library <- libraries, target `elem` modulesOf library]
  where
    modulesOf library = libExposed library ++ libOther library

-- | The source file of a module of a library.
sourceFile :: Library -> String -> IO FilePath
sourceFile library modul = do
  found <- traverse (\file -> (,) file <$> doesFileExist file) candidates
  case [file | (file, True) <- found] of
    file : _ -> pure file
    [] -> die $ "haddock-module: can't find the source of " ++ modul ++ ". A module made by a preprocessor can't be documented this way."
  where
    path = foldr1 (</>) $ splitOn '.' modul
    candidates =
      [ libSourceDir library </> dir </> path <.> extension
      | dir <- libSourceDirs library
      , extension <- ["hs", "lhs"]
      ]

splitOn :: Char -> String -> [String]
splitOn separator s = case break (== separator) s of
  (part, _ : rest) -> part : splitOn separator rest
  (part, []) -> [part]

-- | Whether the library has to be built before a module of it is
-- documented.
--
-- The module is documented from its source against the rest of the library
-- as it is built. So a change to the module alone doesn't call for a build,
-- which would compile it and every module that depends on it only for
-- haddock to go through it again. What does is a change to anything else
-- that goes into the library since it was last built. That is the library's
-- other source files, the source files of the local libraries it depends
-- on, the @.cabal@ files of all of those libraries, and the project files.
--
-- A build is also needed when cabal has configured the library, or a local
-- library it depends on, after the library was last built. Another command
-- can do that with nothing changed in the source. For one, @cabal haddock@
-- has the packages a library depends on built with their documentation,
-- which are other units than the ones @cabal build@ uses, and configures the
-- local libraries again to use them. What is registered then no longer goes
-- with the plan that @cabal metadata@ reads.
--
-- When it was last built is the later of two times. One is that of its build
-- information, which cabal writes as it starts to build. The other is that
-- of a file of our own, as cabal doesn't write the build information again
-- when it is asked to build and finds nothing to do, which is what happens
-- when a file is saved without a change to what is in it.
needsBuild :: Options -> [Library] -> Library -> FilePath -> IO Bool
needsBuild opts libraries library source = do
  recorded <- doesFileExist $ libBuildInfo library
  if not recorded
    then pure True
    else do
      checked <- doesFileExist $ buildStamp library
      built <- fmap maximum . traverse getModificationTime $ libBuildInfo library : [buildStamp library | checked]
      sources <- concat <$> traverse sourcesOf (library : dependedOn)
      present <- filterM doesFileExist $ map libCabalFile (library : dependedOn) ++ projectFiles ++ map configured (library : dependedOn)
      let inputs = filter (not . equalFilePath source) sources ++ present
      anyM (fmap (> built) . getModificationTime) inputs
  where
    dependedOn = [l | l <- libraries, libUnitId l `elem` libClosure library]
    projectFiles = projectFilesOf opts
    -- What cabal writes when it configures a library.
    configured l = takeDirectory (libBuildInfo l) </> "setup-config"
    sourcesOf l = concat <$> traverse (sourceFilesUnder . (libSourceDir l </>)) (libSourceDirs l)

    anyM _ [] = pure False
    anyM test (x : xs) = test x >>= \yes -> if yes then pure True else anyM test xs

-- | A file whose time is when cabal was last asked to build the library and
-- did, or found nothing to do.
buildStamp :: Library -> FilePath
buildStamp library = takeDirectory (libBuildInfo library) </> "haddock-module-built"

-- | The files under a directory that are source for the compiler or for a
-- preprocessor. A source directory can be the directory of the package, with
-- much else in it, so build directories are passed over.
sourceFilesUnder :: FilePath -> IO [FilePath]
sourceFilesUnder dir = do
  there <- doesDirectoryExist dir
  if not there
    then pure []
    else do
      entries <- listDirectory dir
      fmap concat . forM entries $ \entry -> do
        let path = dir </> entry
        isDir <- doesDirectoryExist path
        if isDir
          then if "dist-" `isPrefixOf` entry || "." `isPrefixOf` entry then pure [] else sourceFilesUnder path
          else pure [path | takeExtension entry `elem` sourceExtensions]
  where
    sourceExtensions = map ('.' :) ["hs", "lhs", "hs-boot", "lhs-boot", "hsig", "lhsig", "hsc", "chs", "x", "y", "ly", "gc", "cpphs"]

-------------------------------------------------------------------------------
-- How the library is built
-------------------------------------------------------------------------------

-- | What cabal's build information says of a library.
data Built = Built
  { builtCompiler :: FilePath
  , builtUnitId :: String
  , builtArgs :: [String]
  -- ^ The arguments the compiler is given to build it.
  }

readBuilt :: Library -> IO Built
readBuilt library = do
  exists <- doesFileExist file
  unless exists . die $ "haddock-module: no build information at " ++ file ++ ". Build the library with --enable-build-info."
  either (die . (("haddock-module: can't read " ++ file ++ ": ") ++)) pure . (parseEither built =<<) =<< eitherDecodeFileStrict file
  where
    file = libBuildInfo library
    component = maybe "lib" ("lib:" ++) $ libSublibrary library

    built :: Value -> Parser Built
    built = withObject "build information" $ \o -> do
      compiler <- (.: key "path") =<< o .: key "compiler"
      components <- o .: key "components"
      matching <- fmap catMaybes . forM (components :: [Value]) . withObject "component" $ \c -> do
        name <- c .: key "name"
        if name == component
          then Just <$> (Built compiler <$> c .: key "unit-id" <*> c .: key "compiler-args")
          else pure Nothing
      maybe (fail $ "no component " ++ component) pure $ listToMaybe matching

-- | The arguments to document one module of a library against the library
-- as it is built, from the arguments that build the library.
--
-- The library's own source isn't looked in, and the library is depended on
-- like any other package, so its other modules come from what is built.
-- Nothing is written where the library is built. The package databases are
-- replaced by one given.
argumentsForOneModule :: FilePath -> FilePath -> Built -> [String]
argumentsForOneModule scratch db built =
  go (builtArgs built) ++ ["-package-db", db, "-package-id", builtUnitId built]
  where
    go (flag : _ : rest)
      | flag `elem` ["-outputdir", "-odir", "-hidir", "-hiedir", "-stubdir", "-dumpdir"] = flag : scratch : go rest
      | flag `elem` ["-this-unit-id", "-package-db"] = go rest
    go (flag : rest)
      | isSourcePath flag = go rest
      | otherwise = flag : go rest
    go [] = []

    -- Where to look for source is given by -i with a directory, or by -i
    -- alone to forget the directories so far. Other flags begin the same way.
    isSourcePath flag =
      "-i" `isPrefixOf` flag
        && not (any (`isPrefixOf` flag) ["-ignore", "-interactive", "-instantiated"])

-- | The package databases among some compiler arguments.
packageDbs :: [String] -> [FilePath]
packageDbs ("-package-db" : db : rest) = db : packageDbs rest
packageDbs (_ : rest) = packageDbs rest
packageDbs [] = []

-- | A package database with only the library and what it depends on, to use
-- in place of the databases the library is built with.
--
-- The database of cabal's store has every package cabal has ever built for
-- the compiler, thousands of them, and the compiler reads all of it when it
-- starts. That took two thirds of a second here, most of the time haddock
-- took. A database is a directory with a registration for each unit, in a
-- file named for the unit, so a small one is made by copying those of the
-- units wanted. The units that come with the compiler are in its own
-- database, which it reads anyway.
--
-- When a module of the library imports one that isn't exposed, the library
-- is registered with all its modules exposed.
--
-- The database is kept and used again while it would be made the same. That
-- is while it would be made from the same registrations and none of them has
-- changed since the database was made. Cabal registers a local library once,
-- after it first builds it, and again only after it configures it again, so
-- the library's own changes when its @.cabal@ file does and not each time it
-- is built. That registration has no hash of the library's interface, on
-- purpose, as the library changes under it. What is in the library's modules
-- is read from where it is built, which the registration only names. Making
-- the database takes longer the more the library depends on, a fifth of a
-- second for thirty units.
smallDb :: FilePath -> FilePath -> Bool -> Built -> [String] -> IO FilePath
smallDb ghcPkg dir exposeHidden built units = do
  registrations <- fmap concat . forM (builtUnitId built : units) $ \unit ->
    take 1 <$> filterM (doesFileExist . snd) [(from, from </> unit <.> "conf") | from <- packageDbs $ builtArgs built]
  let own = builtUnitId built <.> "conf"
      -- What it is made from, to tell if that is the same.
      from = show (exposeHidden, map snd registrations)
  unless (any ((== own) . takeFileName . snd) registrations) . die $
    "haddock-module: can't find the built library " ++ builtUnitId built ++ ". Has it been built?"

  have <- and <$> traverse doesFileExist [cache, madeFrom]
  current <-
    if not have
      then pure False
      else do
        same <- (== from) . decode <$> BS.readFile madeFrom
        since <- getModificationTime cache
        changed <- or <$> traverse (fmap (> since) . getModificationTime . snd) registrations
        pure $ same && not changed
  unless current $ do
    there <- doesDirectoryExist dir
    when there $ removeDirectoryRecursive dir
    createDirectoryIfMissing True db
    forM_ registrations $ \(origin, file) -> do
      -- A registration can name files relative to where its database is.
      registration <- replace "${pkgroot}" (takeDirectory origin) . decode <$> BS.readFile file
      writeFile (db </> takeFileName file) $
        if takeFileName file == own && exposeHidden then exposeAll registration else registration
    -- The compiler reads a database from the cache that this writes.
    run ghcPkg ["--package-db=" ++ db, "recache"] ""
    writeFile madeFrom from
  pure db
  where
    db = dir </> "package.db"
    cache = db </> "package.cache"
    madeFrom = dir </> "made-from"

-- | The fields of a registration of a package, each as its lines. A field is
-- a name and a colon at the start of a line, with what follows indented.
fieldsOf :: String -> [[String]]
fieldsOf = go . lines
  where
    go [] = []
    go (line : rest) = (line : continued) : go next
      where
        (continued, next) = span (all isSpace . take 1) rest

isField :: String -> [String] -> Bool
isField name = isJust . stripPrefix (name ++ ":") . concat . take 1

-- | The words of a field of a registration.
fieldWords :: String -> [[String]] -> [String]
fieldWords name = words . drop (length name + 1) . unwords . concat . filter (isField name)

-- | Move the hidden modules of a registration of a package to its exposed
-- modules.
exposeAll :: String -> String
exposeAll registration = unlines $ concatMap rewrite fields
  where
    fields = fieldsOf registration
    hidden = fieldWords "hidden-modules" $ map (map (map (\c -> if c == ',' then ' ' else c))) fields
    -- A list has commas throughout or not at all.
    listed field = if any (',' `elem`) field then concatMap ("    , " ++) hidden else "    " ++ unwords hidden
    rewrite field
      | isField "hidden-modules" field = []
      | isField "exposed-modules" field && not (null hidden) = field ++ [listed field]
      | otherwise = field

-- | Arguments for haddock that say where the documentation of some units is,
-- for those that have some, so that it links to them.
--
-- A package database is a directory with a registration for each unit, in a
-- file named for the unit. A registration says where the unit's
-- documentation is and where the file is that tells haddock what is in it.
interfaceArguments :: [FilePath] -> [String] -> IO [String]
interfaceArguments dbs units = fmap concat . forM units $ \unit -> do
  registered <- filterM (doesFileExist . snd) [(db, db </> unit <.> "conf") | db <- dbs]
  case registered of
    [] -> pure []
    (db, file) : _ -> do
      fields <- fieldsOf . replace "${pkgroot}" (takeDirectory db) . decode <$> BS.readFile file
      interfaces <- filterM doesFileExist $ fieldWords "haddock-interfaces" fields
      pure
        [ "--read-interface=" ++ html ++ "," ++ interface
        | html <- take 1 $ fieldWords "haddock-html" fields
        , interface <- take 1 interfaces
        ]

decode :: BS.ByteString -> String
decode = map (toEnum . fromEnum) . BS.unpack

replace :: String -> String -> String -> String
replace old new = go
  where
    go [] = []
    go s@(c : cs) = maybe (c : go cs) ((new ++) . go) $ stripPrefix old s

-------------------------------------------------------------------------------
-- Documenting
-------------------------------------------------------------------------------

-- | A module that has been documented.
data Documented = Documented
  { documentedModule :: String
  , documentedSource :: FilePath
  , documented :: FilePath
  -- ^ The page that was written.
  }

-- | Document the module once.
document :: Options -> IO Documented
document opts = do
  libraries <- metadata opts
  found <- owners libraries $ optTarget opts
  (library, modul) <- case [o | o@(l, _) <- found, maybe True (== libName l) $ optLibrary opts] of
    [one] -> pure one
    [] -> die $ "haddock-module: no library of a local package has the module " ++ optTarget opts
    several -> die $ "haddock-module: more than one library has that module, choose one with --library: " ++ unwords (map (libName . fst) several)
  source <- sourceFile library modul

  cabal <- cabalExecutable
  build <- if optNoBuild opts then pure False else needsBuild opts libraries library source
  when build $ do
    let target = libPackage library ++ ":lib:" ++ fromMaybe (libPackage library) (libSublibrary library)
        stamp = buildStamp library
    hPutStrLn stderr $ "haddock-module: building " ++ libName library
    -- The time is from before the build, so that a change made during it
    -- counts as one since. It is kept only if the build succeeds.
    stampable <- doesDirectoryExist $ takeDirectory stamp
    when stampable $ writeFile (stamp <.> "new") ""
    run cabal (["build", "-v0", "--enable-build-info"] ++ buildOptions opts ++ optCabalOptions opts ++ [target]) ""
    when stampable $ renameFile (stamp <.> "new") stamp
  built <- readBuilt library

  -- The tools that go with the compiler are beside it.
  beside <- takeDirectory <$> canonicalizePath (builtCompiler built)
  haddock <- maybe (tool beside "haddock") pure $ optHaddock opts
  ghcPkg <- tool beside "ghc-pkg"

  builddir <- makeAbsolute . fromMaybe "dist-newstyle" $ optBuildDir opts
  out <- makeAbsolute . fromMaybe (builddir </> "haddock-module") $ optOutput opts
  let scratch = builddir </> "haddock-module-scratch"
  removeIfThere scratch
  createDirectoryIfMissing True scratch
  createDirectoryIfMissing True out
  flip finally (removeIfThere scratch) $ do
    -- Only a library with modules that aren't exposed needs them exposed.
    let kept = builddir </> "haddock-module-db" </> map (\c -> if c == ':' then '@' else c) (libName library)
    db <- smallDb ghcPkg kept (not . null $ libOther library) built $ libClosure library
    -- Link to the documentation of the library itself and of what it
    -- depends on, where there is some.
    globalDb <- maybe [] (pure . List.dropWhileEnd isSpace . decode) <$> output (builtCompiler built) ["--print-global-package-db"]
    links <- interfaceArguments (globalDb ++ packageDbs (builtArgs built)) $ builtUnitId built : libClosure library
    run
      haddock
      ( ["--html", "--odir=" ++ out, "--title=" ++ modul]
          ++ links
          ++ map ("--optghc=" ++) (argumentsForOneModule scratch db built)
          ++ optHaddockOptions opts
          ++ [source]
      )
      ""
  pure
    Documented
      { documentedModule = modul
      , documentedSource = source
      , documented = out </> map (\c -> if c == '.' then '-' else c) modul <.> "html"
      }
  where
    tool beside name = do
      there <- doesFileExist $ beside </> name
      onPath <- findExecutable name
      case (there, onPath) of
        (True, _) -> pure $ beside </> name
        (False, Just path) -> pure path
        _ -> die $ "haddock-module: can't find " ++ name

    removeIfThere dir = do
      there <- doesDirectoryExist dir
      when there $ removeDirectoryRecursive dir

-- | Document the module, and again each time its source file changes, until
-- interrupted.
--
-- The file is looked at ten times a second. That needs nothing more than
-- what is here already, and the wait is small beside the time it takes to
-- document the module.
--
-- A failure doesn't end it, as the module is often saved in a state that
-- doesn't compile.
watch :: Options -> IO ()
watch opts = do
  -- This first time a failure does end it, as there is then nothing to
  -- watch.
  started <- getMonotonicTime
  first <- document opts
  finished <- getMonotonicTime
  putStrLn $ documented first
  report first . Just $ finished - started
  hFlush stdout
  go first =<< changed (documentedSource first)
  where
    go first seen = do
      threadDelay 100000
      now <- changed $ documentedSource first
      if now == seen
        then go first seen
        else do
          started <- getMonotonicTime
          outcome <- try $ document opts
          finished <- getMonotonicTime
          report first $ case outcome of
            Right _ -> Just $ finished - started
            Left (_ :: ExitCode) -> Nothing
          hFlush stdout
          go first now

    -- When the file was last changed, or nothing while it isn't there, as it
    -- isn't for a moment when an editor saves by writing a new file.
    changed file = do
      there <- doesFileExist file
      if there then Just <$> getModificationTime file else pure Nothing

    report first taken =
      putStrLn $ documentedModule first ++ ": " ++ maybe "failed" (\seconds -> showFFloat (Just 2) seconds "s") taken

-------------------------------------------------------------------------------
-- Main
-------------------------------------------------------------------------------

main :: IO ()
main = do
  args <- withoutOwnName <$> getArgs
  opts <- O.handleParseResult $ O.execParserPure O.defaultPrefs (O.info (options O.<**> O.helper) description) args
  if optWatch opts
    then watch opts
    else putStrLn . documented =<< document opts
  where
    withoutOwnName ("haddock-module" : rest) = rest
    withoutOwnName args = args

    description =
      O.fullDesc
        <> O.progDesc "Document one module of a local package with Haddock, against the library as it is built"
        <> O.footer "The library is built with --enable-build-info, which is a change of configuration. To have cabal build do the same, and so not build the library again, set `build-info: True` for the project, in cabal.project, cabal.project.local or a file one of them imports."
