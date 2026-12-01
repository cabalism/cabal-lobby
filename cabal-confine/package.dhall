let defs = ../defaults.dhall

in      defs
    //  { name = "cabal-confine"
        , synopsis = "Run a cabal command in a build directory of its own"
        , description =
            ''
            An external command of cabal. With the @cabal-confine@ executable on the
            path, @cabal confine@ runs another cabal command in a build directory of
            its own, so that it doesn't have the commands that use the usual one
            configure and build the project again.
            ''
        , github = "cabalism/cabal-lobby/cabal-confine"
        , dependencies =
          [ "base >=4.20 && <5"
          , "optparse-applicative >=0.18 && <0.20"
          , "process >=1.6 && <1.7"
          ]
        , executables.cabal-confine = { main = "Main.hs", source-dirs = "app" }
        }
