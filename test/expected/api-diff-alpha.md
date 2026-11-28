API change from <from> to <to>

* alpha: 2 modules, 4 exported declarations; 2 changed type, 1 removed, 1 added
* alpha:extras: 1 modules, 1 exported declarations; 1 changed type, 0 removed, 0 added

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
