-- What the packages of this repository have in common. The package.dhall of
-- each is this with its own fields added.
{ version = "0.1.0.0"
, author = "Phil de Joux"
, maintainer = "phil.dejoux@blockscope.com"
, copyright = "© 2026 Phil de Joux, © 2026 Block Scope Limited"
, license = "MPL-2.0"
, license-file = "LICENSE"
, category = "Distribution"
, tested-with = "GHC ==9.10.3 || ==9.12.4 || ==9.14.1"
, extra-doc-files = [ "README.md" ]
, spec-version = "0.36.0"
, verbatim.cabal-version = "3.0"
, language = "GHC2021"
, ghc-options = [ "-Wall" ]
, dependencies =
  [ "aeson ^>=2.2"
  , "base >=4.20 && <5"
  , "bytestring >=0.12 && <0.13"
  , "directory >=1.3.8 && <1.4"
  , "filepath >=1.5 && <1.6"
  , "optparse-applicative >=0.18 && <0.20"
  , "process >=1.6 && <1.7"
  ]
}
