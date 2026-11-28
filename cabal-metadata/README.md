# cabal-metadata

`cabal metadata` prints what a cabal project is made of, as JSON, for other
tools to read.

It stands in for a command that cabal doesn't have, the way `cargo metadata`
is for cargo. A tool that works on a project needs to know which packages
there are, where they are and what is in them. Without a command to ask, it
has to read the plan that cabal writes and parse `.cabal` files itself.

```
cabal metadata [--builddir DIR] [-w GHC] [--project-file FILE] [--cabal-option OPTION]
```

Run it in a project. It has cabal plan a build, which builds nothing, and
prints one JSON document.

| Option | |
|---|---|
| `--builddir DIR` | The build directory to describe, as for cabal. |
| `-w GHC`, `--with-compiler GHC` | The compiler to plan for, as for cabal. |
| `--project-file FILE` | The project file to use, as for cabal. |
| `--cabal-option OPTION` | Another option to plan with. Can be repeated. Where a library is built depends on options such as `-O0`, so give the ones the build will be given. |

## What it prints

See [`test/expected/metadata.json`](../test/expected/metadata.json) for an
example.

| Field | |
|---|---|
| `metadata-version` | The version of this format, `1`. |
| `compiler.id` | The compiler the plan is for, such as `ghc-9.14.1`. |
| `compiler.abi` | What tells apart compilers of the same version that can't share what they build. |
| `packages` | The local packages of the project that have a library. |

For each package:

| Field | |
|---|---|
| `name` | The name of the package. |
| `cabal-file` | Its `.cabal` file. |
| `libraries` | Its main library and its sublibraries. |

For each library:

| Field | |
|---|---|
| `name` | As cabal names it: `package` for a main library and `package:sublibrary` for a sublibrary. |
| `sublibrary` | The name of a sublibrary, or `null` for a main library. |
| `public` | Whether other packages can depend on it. A main library is public. A sublibrary is when its `visibility` is `public`. |
| `source-dir` | The directory of the package. |
| `dist-dir` | The directory the library is built in. |
| `hoogle-file` | Where `cabal haddock --haddock-hoogle` writes its Hoogle listing. |
| `build-info-file` | Where cabal writes how the library is built, when it builds it with `--enable-build-info`. |
| `unit-id` | The id of the unit of the plan that the library is. |
| `dependencies` | The ids of the units it depends on. |
| `dependency-closure` | The ids of the units it depends on, directly and through others. |
| `hs-source-dirs` | The directories its source is in, relative to `source-dir`. |
| `exposed-modules` | Its exposed modules. |
| `other-modules` | Its modules that aren't exposed. |
| `reexported-modules` | Its reexported modules. |

For each reexported module:

| Field | |
|---|---|
| `name` | The name it is reexported as. |
| `original` | The name of the module that is reexported. |
| `package` | The package it is said to be from, or `null` when none is given. |
| `from-library` | The local library it is from, which can be the library that reexports it. `null` when it is from a package outside the project. |

## Limits

- Only libraries are described. Executables, test suites and benchmarks are
  left out for now.
- The modules are read from the `.cabal` file, from every branch of its
  conditionals. So a module that is exposed only with some flag or on some
  platform is listed whatever the flags and platform are.
- It links the `Cabal-syntax` library to read `.cabal` files. A package that
  needs a newer `Cabal-syntax` than this was built with can't be read.

## How it works

Whenever cabal plans a build it writes `plan.json` into the cache of its build
directory. That lists the units of the plan and, for the units of local
packages, where their source is and where they are built. `cabal metadata`
runs `cabal build --dry-run all` to have the plan written, reads it, and adds
the modules of each library from its `.cabal` file.

A command built into cabal could do better. It would know the modules as cabal
has resolved them, with the conditionals applied, and where a reexported
module is from, without reading anything back.
