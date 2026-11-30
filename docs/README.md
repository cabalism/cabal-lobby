## cabal-lobby docs

The site is made with [Quarto](https://quarto.org). From the root of the
repository:

### Watching

```
quarto preview docs
```

### Building

```
quarto render docs
```

writes the site to `docs/_site`.

Examples of what the commands print are included from `test/expected`, so
they are what the tests compare against.
