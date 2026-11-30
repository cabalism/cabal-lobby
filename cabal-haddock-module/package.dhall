let defs = ../defaults.dhall

in      defs
    //  { name = "cabal-haddock-module"
        , synopsis = "Document one module of a local package with Haddock"
        , description =
            ''
            An external command of cabal. With the @cabal-haddock-module@ executable on
            the path, @cabal haddock-module@ documents one module of a local package
            against the library as cabal has built it, which takes about a second. It
            needs @cabal metadata@, from the @cabal-metadata@ package.
            ''
        , github = "cabalism/cabal-lobby/cabal-haddock-module"
        , executables.cabal-haddock-module
          =
          { main = "Main.hs", source-dirs = "app" }
        }
