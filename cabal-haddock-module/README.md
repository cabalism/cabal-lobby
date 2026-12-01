# cabal-haddock-module

`cabal haddock-module` documents one module of a local package with Haddock,
in about a second.

It needs [`cabal metadata`](../cabal-metadata).

```
cabal haddock-module Data.Thing
cabal haddock-module src/Data/Thing.hs
```

The module is given by name or by the path of its source file. It prints
where it wrote the page:

```
/path/to/project/dist-newstyle/haddock-module/Data-Thing.html
```

`cabal haddock` documents a whole library, which has Haddock go through every
module of it. This is for looking at the documentation of the module being
worked on.

| Option | |
|---|---|
| `--library LIBRARY` | The library the module is in, when more than one has a module of that name. A library is named `package`, or `package:sublibrary`. |
| `-o DIR`, `--output DIR` | Where to write the documentation. `haddock-module` in the build directory by default. |
| `--no-build` | Never build the library first. |
| `--watch` | Keep running, and document the module again each time its source file changes. |
| `--with-haddock PATH` | The haddock to run. The one beside the compiler by default. |
| `--haddock-option OPTION` | Another option for haddock. Can be repeated. |
| `--builddir DIR` | The build directory to use, as for cabal. |
| `-w GHC`, `--with-compiler GHC` | The compiler to use, as for cabal. |
| `--project-file FILE` | The project file to use, as for cabal. |
| `--cabal-option OPTION` | Another option to build with. Can be repeated. Give the ones the library is usually built with, so that it isn't built again. |

## Build information

It reads how the library is compiled from the build information that cabal
writes when it builds with `--enable-build-info`, and builds the library that
way first. Turning that on is a change of configuration. So the first run for
a library configures and builds it again, and so does an ordinary
`cabal build` after it. To have both build the same way, turn it on for the
project:

```
build-info: True
```

That can go in `cabal.project`, in `cabal.project.local`, or in a file that
one of them imports. To turn it on for every project, the line for cabal's
own configuration file, `~/.config/cabal/config`, is different:

```
build-info: enable-build-info
```

## Watching

```
cabal haddock-module --watch Data.Thing
```

documents the module, then again each time its source file is saved, until it
is interrupted. It prints where the page is, then a line for each time with
how long it took:

```
/path/to/project/dist-newstyle/haddock-module/Data-Thing.html
Data.Thing: 0.47s
Data.Thing: failed
Data.Thing: 0.46s
```

A failure, which haddock explains above the line, doesn't end it, as a module
is often saved in a state that doesn't compile. The page isn't reloaded in a
browser.

The file is looked at ten times a second. A change to another module of the
library doesn't set it off, but is picked up, with a build, the next time the
module is saved.

## When it builds

The module is documented from its source, against the rest of the library as
it is built. So the library is built first only when something other than the
module has changed since it was last built: another source file of the
library or of a local library it depends on, a `.cabal` file of theirs, or the
project file. It says so when it builds.

It is built, too, when cabal has configured the library, or a local library it
depends on, after the library was last built. `cabal haddock` does that. It
has the packages a library depends on built with their documentation, which
are other units than the ones `cabal build` uses, and configures the local
libraries again to use them. So going between `cabal haddock` and
`cabal haddock-module` builds the local libraries again each time, as going
between `cabal haddock` and `cabal build` does.

To avoid that, give `cabal haddock` a build directory of its own.

```
cabal haddock --builddir=dist-newstyle-haddock
```

`cabal haddock` then configures and builds the local libraries its way
there, and leaves `dist-newstyle` to `cabal build` and
`cabal haddock-module`. The libraries are built twice, once in each
directory, and neither command has the other build them again.
`cabal haddock-module` doesn't link to pages that were written in the other
directory.

[`cabal confine`](../cabal-confine) does this for you.

```
cabal confine haddock
```

Or have `cabal haddock` leave the configuration alone.

```
cabal haddock --disable-documentation
```

It then documents the library without having the packages it depends on built
with their documentation, so it links only to those that already have some.
Only the flag does this. `documentation: False` in a project file doesn't
stop `cabal haddock` turning documentation on.

After a change to the module alone nothing is built. That is the usual case,
of looking at the documentation being written, and a build then would compile
the module and every module that depends on it only for haddock to go through
the module again.

## How long it takes

About half a second for a module of a library that is already built, however
many other modules it depends on. With
`Distribution.PackageDescription.Parsec`, which depends on most of the 136
modules of `Cabal-syntax`, with GHC 9.14.1:

| | |
|---|---|
| Nothing has changed | 0.5 s |
| The module has changed | 0.5 s |
| Another module has changed, so the library is built | as long as the build takes, then 0.5 s |

Of the 0.5 s, haddock itself takes about 0.4 s. For comparison, `cabal build`
after a change to that module takes 5.4 s.

Running haddock on the module with its siblings found from source, as
`cabal haddock` has it do, takes 4.5 s for haddock alone.

## How it works

The module is documented against the library as cabal has built it. The
arguments that build the library are taken from the build information and
changed so that:

- the library's own source isn't looked in,
- the library is depended on like any other package, so the module's siblings
  come from what is built and not from their source,
- nothing is written where the library is built.

Haddock then only has to go through the one module.

The package databases the library is built with are replaced by a small one
that has only the library and what it depends on. The database of cabal's
store has every package cabal has built for the compiler, and the compiler
reads all of it when it starts. Where this was tried the store had 3,548
packages and reading it took two thirds of a second, more than everything
else haddock did. The small database is kept in the build directory and made
again only when a registration it is made from changes.

A module can import a sibling that isn't exposed, which a package doesn't let
others import. When the library has such modules, it is registered in the
small database with all its modules exposed.

Which library a module is in, where its source is and what it depends on is
asked of `cabal metadata`. None of cabal's libraries are linked.

What `cabal metadata` says is kept in the build directory and used again for
as long as it would say the same: while the options are the same and neither
the project files, the `.cabal` files of the local packages nor cabal's plan
have changed. Asking takes a fifth of a second.

For links, each unit the library depends on, directly or through others, is
looked up in the package databases the library is built with. A package
database is a directory with a file for each unit, and that file says where
the unit's documentation is.

## Limits

- A module made by a preprocessor, such as one from an `.hsc` file, can't be
  documented this way. Its source has to be an `.hs` or `.lhs` file in one of
  the library's source directories.
- Only the modules of libraries. Not those of executables, test suites or
  benchmarks.
- Links are made to the documentation of the library itself and of the
  packages it depends on, where there is some. For a local package that is
  once `cabal haddock` has been run for it. For others it is when they were
  installed with their documentation, with `documentation: True`.
- What counts as a change that needs a build is a newer source file, `.cabal`
  file or project file. A change to something else that goes into the
  library, such as a C source or a file a project file imports, isn't seen.
  Run `cabal build` after one.
- What `cabal metadata` says is asked for again when a project file, a
  `.cabal` file of a local package or cabal's plan changes. A package added to
  the project without a change to one of those, by a file that matches a
  pattern in the project file, isn't seen until one of them changes. Nor is
  a change of the compiler that is found on the path. Delete
  `haddock-module-metadata.json` in the build directory to have it ask.
- Options for the compiler that aren't in the `.cabal` file, such as
  `ghc-options` given in the project file or on the command line, aren't in
  cabal's build information, so the module is documented without them.
- Haddock's `--no-compilation`, which reads documentation from what is built
  and so would be faster still, makes GHC 9.14.1 panic. It isn't used.
- Tried with GHC 9.14.1 and its haddock only.

## Other attempts

There are two more in a fork of cabal, neither raised as a pull request:
`cabal haddock <module>` built into cabal, and a `cabal-haddock-module` that
links cabal's libraries. This one came after, to see whether `cabal metadata`
and the build information are enough to do without linking them.
