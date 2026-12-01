# cabal-lobby

Experimental external commands for cabal, waiting to be let in.

Cabal runs an executable named `cabal-<command>` that is on the path when it
is asked for `cabal <command>`. This is a place to try such commands out, with
the hope that some will be taken on by
[haskell/cabal](https://github.com/haskell/cabal). See cabal's
[external commands][external-commands].

| Command | What it does |
|---|---|
| [`cabal metadata`](cabal-metadata) | Prints what a project is made of, as JSON, for other tools to read. |
| [`cabal api-diff`](cabal-api-diff) | Shows how the public API of a project's libraries changes between two commits. |
| [`cabal haddock-module`](cabal-haddock-module) | Documents one module with Haddock, in about a second. |
| [`cabal confine`](cabal-confine) | Runs a cabal command in a build directory of its own. |

`cabal api-diff` and `cabal haddock-module` ask `cabal metadata` about the
project, so they need it installed too.

## Installing

```
cabal install cabal-metadata cabal-api-diff cabal-haddock-module cabal-confine
```

from a checkout of this repository. That puts the executables where cabal
installs them, which has to be on the path.

## Status

These are experiments. Each has been tried on the project in `test/fixture`
with GHC 9.10, 9.12 and 9.14, and on the cabal repository itself with GHC
9.14.1, all on Linux.

With GHC 9.8, `cabal haddock` documents a library that is already built from
its interface files, which have no documentation in them, and the pages come
out empty. So `cabal haddock-module` has nothing there to link to for a local
dependency.

## Testing

```
test/run.sh
```

builds the commands, makes a git repository from `test/fixture` in a temporary
directory, runs the commands in it and compares what they print with
`test/expected`. Run `test/run.sh --accept` to record what they print as what
is expected, and look at the difference before committing it.

CI runs the same script, and checks the formatting, on each pull request and
each push to `main`.

## Formatting

The source is formatted with fourmolu, with the settings haskell/cabal uses:

```
fourmolu -i */app
```

## Package descriptions

Each `.cabal` file is generated from the `package.dhall` beside it with
[hpack-dhall], and both are committed. What the packages have in common is in
`defaults.dhall`. After changing either, generate the `.cabal` files again:

```
for package in cabal-*/; do (cd $package && dhall-hpack-cabal); done
```

and format the `.dhall` files with `dhall format`.

[external-commands]: https://cabal.readthedocs.io/en/latest/external-commands.html
[hpack-dhall]: https://github.com/cabalism/hpack-dhall
