# cabal-confine

`cabal confine` runs a cabal command in a build directory of its own.

```
cabal confine haddock lib:thing
```

runs `cabal haddock --builddir=dist-newstyle-haddock lib:thing`.

Some commands configure the packages of a project their own way. The next
command that wants them another way then configures and builds them again,
and so on, back and forth. `cabal haddock` is one. It turns documentation on,
which `cabal build` has off, so going between the two builds the local
packages again each time. Confined to a build directory of its own,
`cabal haddock` leaves the one `cabal build` uses alone.

```
cabal confine [--partition NAME] [--print] COMMAND [ARGUMENTS...]
```

| Option | |
|---|---|
| `--partition NAME` | The partition to confine the command to, which has it build in `dist-newstyle-NAME`. Without it, the command's own partition is used, if it has one. |
| `--print` | Print the command that would be run, and don't run it. |

The options of `cabal confine` go before the command. Everything from the
command on is passed to cabal as it is.

## Partitions

A partition is a build directory that some commands share. These commands
have one of their own.

| Command | Partition | Build directory |
|---|---|---|
| `haddock`, `haddock-project` | `haddock` | `dist-newstyle-haddock` |
| `repl` | `repl` | `dist-newstyle-repl` |

Any other command is run as it is, in `dist-newstyle`, unless it is given a
partition. So `build`, `run`, `test`, `list-bin` and the rest go on sharing
what they build.

```
cabal confine --partition profiled build --enable-profiling all
```

builds in `dist-newstyle-profiled`. To have another command use what is built
there, give it the same partition.

A command that is given `--builddir` itself is run with that, and not with
the build directory of a partition.

## What it costs

The local packages are built once in each partition that is used, and each
takes its own space on disk. A change to the source is compiled in each when
a command next runs there. Packages from outside the project are built once,
in cabal's store, and shared.

## Limits

- Only commands that are run through `cabal confine` are confined. A plain
  `cabal haddock` still builds in `dist-newstyle`.
- An external command is given `--builddir` like any other, so one that is
  given a partition has to take that option.
- What is built in one partition isn't seen from another. A command that
  reads what another wrote, as `cabal haddock-module` reads the documentation
  that `cabal haddock` writes for links, doesn't find it across partitions.
