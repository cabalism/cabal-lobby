# cabal-api-diff

`cabal api-diff` shows how the public API of the libraries of a cabal project
differs between two commits, or between a commit and the working tree.

It needs [`cabal metadata`](../cabal-metadata) and git.

```
cabal api-diff            # from where the branch forked from master, to the working tree
cabal api-diff FROM       # from a commit, to the working tree
cabal api-diff FROM TO    # from one commit to another
```

Like `git diff`, it takes up to two commits. A commit can be anything git
knows as one: a hash, a tag or a branch. With none, it compares from where the
current branch forked from `master` or `main`.

| Option | |
|---|---|
| `--package PKG` | A package to compare. Can be repeated. Without it, every local package of the project that has a library is compared. |
| `--detail names\|diff` | How much to show of each change. See below. |
| `--changelog` | Group the changes for a changelog entry. |
| `--write FILE` | Write to a file, not to standard output. |
| `-w GHC`, `--with-compiler GHC` | The compiler to use, as for cabal. |
| `--project-file FILE` | The project file to use, as for cabal. |
| `--cabal-option OPTION` | Another option to build with, such as a constraint. Can be repeated. |
| `--builddir DIR` | Where to build and to keep listings. `dist-newstyle-api-diff` by default. |

## What it shows

Each exported declaration whose type changed, that was removed or that was
added, by module. See [`test/expected`](../test/expected) for examples.

With `--detail diff`, the default, the old and new declarations are in diff
blocks:

````
Alpha

```diff
- count :: Int
+ count :: Integer
- spare :: Int
+ extra :: Bool
```
````

With `--detail names`, the names are listed as markdown and the diff blocks
are folded away below them in a `details` element. Delete that element to keep
only the names.

With `--changelog`, the changes are grouped into those that change type, those
removed and those added, a declaration that can be imported from several
modules is listed once, and the default is `--detail names`. It is meant for
pasting into a changelog entry and editing.

## What counts as public

What can be imported from the local packages of the project:

- the exposed modules of each main library and of each public sublibrary,
  including a module that hides itself from the documentation with
  `OPTIONS_HADDOCK hide`,
- their reexported modules, under the names they are reexported as.

A reexported module is marked with who reexports it. What is in it is known
when it is from a local library. When it is from a package outside the
project, only the reexport itself is listed, so adding, removing or
redirecting it shows up but a change within it doesn't.

## Limits

- The API is that of one compiler, one platform and one set of flags.
- It tells that a declaration changed, not whether the change breaks anything
  for those who use it.
- Deprecations aren't shown.
- Listings that are kept for a commit are kept by compiler and commit only.
  After changing a `--cabal-option` that affects the API, delete the
  `listings` directory in the build directory.

## How it works

The API of a version of the source is taken from the Hoogle listing that
`cabal haddock --haddock-hoogle` writes: a text file with every exported
declaration of every exposed module, with its type. A commit is checked out
into a git worktree under the build directory, so the working tree is left
alone, and its listings are kept so that it is only built once.
