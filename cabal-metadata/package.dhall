let defs = ../defaults.dhall

in      defs
    //  { name = "cabal-metadata"
        , synopsis = "Print what a cabal project is made of, as JSON"
        , description =
            ''
            An external command of cabal. With the @cabal-metadata@ executable on the
            path, @cabal metadata@ prints the local packages of the project and their
            libraries as JSON, for other tools to read.
            ''
        , github = "cabalism/cabal-lobby/cabal-metadata"
        , dependencies =
              defs.dependencies
            # [ "Cabal-syntax >=3.14 && <3.19", "containers >=0.7 && <0.9" ]
        , executables.cabal-metadata = { main = "Main.hs", source-dirs = "app" }
        }
