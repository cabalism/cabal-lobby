#!/usr/bin/env bash
# Run the commands on a small project and compare what they print with what
# is expected, in test/expected.
#
#   test/run.sh            # compare
#   test/run.sh --accept   # write what they print as what is expected
#
# The project is test/fixture: one tree from before a set of changes to its
# public API and one from after. They are committed one after the other to a
# git repository in a temporary directory, as api-diff compares commits.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
accept=false
[ "${1:-}" = --accept ] && accept=true

# The commands are external commands of cabal, so they go on the path.
cd "$root"
commands="cabal-metadata cabal-api-diff cabal-haddock-module cabal-confine"
cabal build -v0 $commands
for command in $commands; do
  PATH="$(dirname "$(cabal list-bin -v0 "$command")"):$PATH"
done

work=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work"' EXIT
project=$work/project
log=$work/log

commit() {
  git -C "$project" add -A
  git -C "$project" -c user.name=test -c user.email=test@example.invalid commit -q -m "$1"
}

# Replace everything but the repository itself with a tree of the fixture.
checkout() {
  find "$project" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
  cp -r "$here/fixture/$1/." "$project"
  echo 'dist-newstyle*' > "$project/.gitignore"
}

git init -q -b main "$project"
checkout before
commit before
git -C "$project" switch -q -c change
checkout after
commit after

# Take out what differs from one run or one machine to the next: where the
# project is, the compiler and platform, the versions of the units that come
# with the compiler, and the commits. Which units base depends on differs
# from one compiler to the next, ghc-bignum and ghc-internal being two that
# come and go, so every unit with a version but base is taken out of the
# lists they are in.
normalise() {
  sed -E \
    -e "s|$project|<project>|g" \
    -e 's|/build/[^/]+/ghc-[^/]+/|/build/<platform>/<compiler>/|g' \
    -e 's|"abi": "[^"]*"|"abi": "<abi>"|' \
    -e 's|"id": "ghc-[^"]*"|"id": "<compiler>"|' \
    -e 's|"([a-z][a-z-]*)-[0-9][0-9.]*(-[0-9a-f]+)?"|"\1-<version>"|' \
    -e 's|^API change from [0-9a-f]+ to [0-9a-f]+|API change from <from> to <to>|' \
    | sed -E -z \
      -e 's/"base-<version>"/"base-<kept>"/g' \
      -e 's/,\n *"[a-z][a-z-]*-<version>"//g' \
      -e 's/"base-<kept>"/"base-<version>"/g'
}

failed=0

# check NAME COMMAND...: run a command in the project and compare what it
# prints with test/expected/NAME.
check() {
  local name=$1 expected=$here/expected/$1 actual=$work/actual
  shift
  if ! (cd "$project" && "$@") 2> "$log" | normalise > "$actual"; then
    echo "FAIL $name: the command failed"
    cat "$log"
    failed=1
  elif $accept; then
    mkdir -p "$here/expected"
    cp "$actual" "$expected"
    echo "ACCEPT $name"
  elif diff -u "$expected" "$actual"; then
    echo "OK $name"
  else
    echo "FAIL $name"
    failed=1
  fi
}

check metadata.json cabal metadata
check api-diff.md cabal api-diff main change
check api-diff-names.md cabal api-diff --detail names main change
check changelog.md cabal api-diff --changelog main change
check api-diff-alpha.md cabal api-diff --package alpha main change

# With no commits given, the comparison is from where the branch forked from
# main to the working tree, which here is the same comparison.
if ! $accept; then
  check api-diff.md cabal api-diff
fi

# haddock-module prints where it wrote the documentation of the module. Alpha
# imports a module that isn't exposed, and Alpha.Extras is in a sublibrary
# and is given by the path of its source.
check haddock-module.txt cabal haddock-module Alpha
check haddock-module-sublibrary.txt cabal haddock-module libs/alpha/extras/Alpha/Extras.hs

# What it wrote documents the module.
if ! $accept; then
  page=$project/dist-newstyle/haddock-module/Alpha.html
  if grep -q greet "$page" && grep -q extra "$page"; then
    echo "OK haddock-module wrote Alpha.html"
  else
    echo "FAIL haddock-module: $page doesn't document Alpha"
    failed=1
  fi
fi

# It builds the library first only when something other than the module has
# changed since the library was last built, and says so when it does.
#
# builds EXPECTED NAME MODULE: document a module and compare whether it built
# the library, yes or no, with what is expected.
builds() {
  local expected=$1 name=$2 actual=no
  (cd "$project" && cabal haddock-module "$3") > /dev/null 2> "$log"
  grep -q 'haddock-module: building' "$log" && actual=yes
  if [ "$actual" = "$expected" ]; then
    echo "OK haddock-module $name"
  else
    echo "FAIL haddock-module $name: built the library: $actual, expected: $expected"
    cat "$log"
    failed=1
  fi
}

if ! $accept; then
  builds no "doesn't build when nothing has changed" Alpha
  touch "$project/libs/alpha/src/Alpha.hs"
  builds no "doesn't build when only the module has changed" Alpha
  touch "$project/libs/alpha/src/Alpha/Private.hs"
  builds yes "builds when another module of the library has changed" Alpha
  builds no "doesn't build again" Alpha
  builds yes "builds a library that hasn't been built this way" Beta
  touch "$project/libs/alpha/src/Alpha.hs"
  builds yes "builds when a library it depends on has changed" Beta
  touch "$project/libs/beta/beta.cabal"
  builds yes "builds when the .cabal file has changed" Beta
  # As when another command, such as cabal haddock, has had cabal configure
  # a library again.
  touch "$project/dist-newstyle/build/"*/*/alpha-0.1/setup-config
  builds yes "builds when a library it depends on has been configured again" Beta
  builds no "doesn't build again after that" Beta
fi

# It links to the documentation of a package the module's library depends
# on, once that package has been documented. Beta uses a type of alpha.
if ! $accept; then
  (cd "$project" && cabal haddock -v0 --enable-build-info alpha:lib:alpha && cabal haddock-module Beta) > /dev/null 2> "$log"
  if grep -q 'alpha/Alpha.html#t:Token' "$project/dist-newstyle/haddock-module/Beta.html"; then
    echo "OK haddock-module links to a dependency"
  else
    echo "FAIL haddock-module: Beta.html doesn't link to Token in alpha"
    cat "$log"
    failed=1
  fi
fi

# It keeps what `cabal metadata` says and asks again only when something that
# goes by has changed. The file it keeps it in is written when it asks.
#
# asks EXPECTED NAME: document a module and compare whether it asked
# `cabal metadata`, yes or no, with what is expected.
asks() {
  local expected=$1 name=$2 actual=no kept=$project/dist-newstyle/haddock-module-metadata.json
  touch "$work/before"
  (cd "$project" && cabal haddock-module Alpha) > /dev/null 2> "$log"
  [ "$kept" -nt "$work/before" ] && actual=yes
  if [ "$actual" = "$expected" ]; then
    echo "OK haddock-module $name"
  else
    echo "FAIL haddock-module $name: asked cabal metadata: $actual, expected: $expected"
    cat "$log"
    failed=1
  fi
}

if ! $accept; then
  # Twice to settle: a build changes cabal's plan, and so it asks once more.
  (cd "$project" && cabal haddock-module Alpha && cabal haddock-module Alpha) > /dev/null 2>&1
  asks no "doesn't ask cabal metadata again when nothing has changed"
  touch "$project/libs/alpha/src/Alpha.hs"
  asks no "doesn't ask again when a source file has changed"
  touch "$project/libs/alpha/alpha.cabal"
  asks yes "asks again when a .cabal file has changed"
  (cd "$project" && cabal haddock-module Alpha) > /dev/null 2>&1
  touch "$project/cabal.project"
  asks yes "asks again when the project file has changed"
fi

# It keeps the small package database it gives haddock, and makes it again
# only when a registration it is made from has changed. Cabal registers a
# local library once, after it first builds it, and again only after it
# configures it again. So its registration changes when its .cabal file does
# and not when it is only built again.
#
# makes EXPECTED NAME: document a module and compare whether it made the
# database, yes or no, with what is expected.
makes() {
  local expected=$1 name=$2 actual=no cache=$project/dist-newstyle/haddock-module-db/alpha/package.db/package.cache
  touch "$work/before"
  (cd "$project" && cabal haddock-module Alpha) > /dev/null 2> "$log"
  [ "$cache" -nt "$work/before" ] && actual=yes
  if [ "$actual" = "$expected" ]; then
    echo "OK haddock-module $name"
  else
    echo "FAIL haddock-module $name: made the package database: $actual, expected: $expected"
    cat "$log"
    failed=1
  fi
}

if ! $accept; then
  (cd "$project" && cabal haddock-module Alpha) > /dev/null 2>&1
  makes no "doesn't make the package database again when nothing has changed"
  touch "$project/libs/alpha/src/Alpha.hs"
  makes no "doesn't make it again when only the module has changed"
  echo 'another :: Int' >> "$project/libs/alpha/src/Alpha/Private.hs"
  echo 'another = 5' >> "$project/libs/alpha/src/Alpha/Private.hs"
  makes no "doesn't make it again when the library has only been built again"
  echo 'module Alpha.New where' > "$project/libs/alpha/src/Alpha/New.hs"
  sed -i 's/^    Alpha.Hidden$/    Alpha.Hidden\n    Alpha.New/' "$project/libs/alpha/alpha.cabal"
  makes yes "makes it again when the library has a module more"
  makes no "doesn't make it again after that"
fi

# With --watch it documents the module again each time its source changes,
# says how long each time took, and carries on after a failure. The module is
# saved unchanged, saved so that it doesn't compile, and put back.
if ! $accept; then
  source=$project/libs/alpha/src/Alpha.hs
  (cd "$project" && cabal haddock-module Alpha) > /dev/null 2>&1
  cp "$source" "$work/Alpha.hs"
  (cd "$project" && timeout 12 cabal haddock-module --watch Alpha) > "$work/watched" 2> "$log" &
  watcher=$!
  sleep 3
  touch "$source"
  sleep 2
  echo 'this is not Haskell' >> "$source"
  sleep 2
  cp "$work/Alpha.hs" "$source"
  sleep 2
  wait $watcher || true
  if normalise < "$work/watched" | sed -E 's/: [0-9]+\.[0-9]+s$/: <time>/' | diff -u "$here/expected/haddock-module-watch.txt" -; then
    echo "OK haddock-module --watch"
  else
    echo "FAIL haddock-module --watch"
    cat "$log"
    failed=1
  fi
fi

# confine has a command build in the directory of its partition. With
# --print it says what it would run. The options of the command, and what
# follows --, are passed on as they are.
confines() {
  cabal confine --print haddock alpha
  cabal confine --print v2-haddock --haddock-hoogle alpha
  cabal confine --print haddock-project --hackage
  cabal confine --print repl alpha -- --builddir elsewhere
  cabal confine --print build all
  cabal confine --print --partition profiled build --enable-profiling all
  cabal confine --print haddock --builddir=elsewhere alpha
  cabal confine --print run tool -- --builddir=elsewhere
}
check confine-print.txt confines

# Confined, cabal haddock documents a library in a build directory of its
# own and doesn't have cabal configure the library again in the usual one.
if ! $accept; then
  (cd "$project" && cabal build -v0 alpha:lib:alpha) > /dev/null 2> "$log"
  touch "$work/before"
  sleep 1
  (cd "$project" && cabal confine haddock -v0 alpha:lib:alpha) > /dev/null 2> "$log"
  page=$(find "$project/dist-newstyle-haddock" -name Alpha.html 2> /dev/null | head -1)
  again=$(find "$project/dist-newstyle/build" -path '*alpha-0.1/setup-config' -newer "$work/before")
  if [ -n "$page" ] && [ -z "$again" ]; then
    echo "OK confine keeps haddock out of the usual build directory"
  else
    echo "FAIL confine: page: ${page:-none}, configured again: ${again:-no}"
    cat "$log"
    failed=1
  fi
fi

exit $failed
