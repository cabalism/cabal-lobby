let defs = ../defaults.dhall

in      defs
    //  { name = "cabal-api-diff"
        , synopsis =
            "Show how the public API of a cabal project's libraries changes"
        , description =
            ''
            An external command of cabal. With the @cabal-api-diff@ executable on the
            path, @cabal api-diff@ shows how the public API of the libraries of the
            project differs between two commits, or between a commit and the working
            tree. It needs @cabal metadata@, from the @cabal-metadata@ package.
            ''
        , github = "cabalism/cabal-lobby/cabal-api-diff"
        , dependencies =
              defs.dependencies
            # [ "containers >=0.7 && <0.9", "pretty >=1.1.3 && <1.2" ]
        , executables.cabal-api-diff = { main = "Main.hs", source-dirs = "app" }
        }
