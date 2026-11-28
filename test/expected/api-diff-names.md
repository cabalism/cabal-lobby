API change from <from> to <to>

* alpha: 2 modules, 6 exported declarations; 2 changed type, 1 removed, 1 added
* alpha:extras: 1 modules, 1 exported declarations; 1 changed type, 0 removed, 0 added
* beta: 4 modules, 12 exported declarations; 3 changed type, 2 removed, 2 added

* `Alpha`
  * changed: `count`
  * removed: `spare`
  * added: `extra`
* `Alpha.Hidden`
  * changed: `hidden`
* `Alpha.Extras`
  * changed: `bonus`
* `Beta`
  * changed: `beta`
* `Beta.Again` (reexported by `beta` from `Beta`)
  * changed: `beta`
* `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`)
  * changed: `count`
  * removed: `spare`
  * added: `extra`
* `Beta.Outside` (reexported by `beta` from `Data.List`)
  * removed: `reexport of Data.Maybe`
  * added: `reexport of Data.List`

<details>
<summary>Details</summary>

Alpha

```diff
- count :: Int
+ count :: Integer
- spare :: Int
+ extra :: Bool
```

Alpha.Hidden

```diff
- hidden :: Int
+ hidden :: Word
```

Alpha.Extras

```diff
- bonus :: Int
+ bonus :: Integer
```

Beta

```diff
- beta :: Int
+ beta :: Double
```

Beta.Again (reexported by beta from Beta)

```diff
- beta :: Int
+ beta :: Double
```

Beta.Alpha (reexported by beta from alpha:Alpha)

```diff
- count :: Int
+ count :: Integer
- spare :: Int
+ extra :: Bool
```

Beta.Outside (reexported by beta from Data.List)

```diff
- reexport of Data.Maybe
+ reexport of Data.List
```

</details>
