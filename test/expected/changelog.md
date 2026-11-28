These exported declarations change type:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`): `count`
* In `Alpha.Extras`: `bonus`
* In `Alpha.Hidden`: `hidden`
* In `Beta`, `Beta.Again` (reexported by `beta` from `Beta`): `beta`

These are removed:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`): `spare`
* In `Beta.Outside` (reexported by `beta` from `Data.List`): `reexport of Data.Maybe`

These are added:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`): `extra`
* In `Beta.Outside` (reexported by `beta` from `Data.List`): `reexport of Data.List`

<details>
<summary>Details</summary>

These exported declarations change type:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`):

  ```diff
  - count :: Int
  + count :: Integer
  ```

* In `Alpha.Extras`:

  ```diff
  - bonus :: Int
  + bonus :: Integer
  ```

* In `Alpha.Hidden`:

  ```diff
  - hidden :: Int
  + hidden :: Word
  ```

* In `Beta`, `Beta.Again` (reexported by `beta` from `Beta`):

  ```diff
  - beta :: Int
  + beta :: Double
  ```

These are removed:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`):

  ```diff
  - spare :: Int
  ```

* In `Beta.Outside` (reexported by `beta` from `Data.List`):

  ```diff
  - reexport of Data.Maybe
  ```

These are added:

* In `Alpha`, `Beta.Alpha` (reexported by `beta` from `alpha:Alpha`):

  ```diff
  + extra :: Bool
  ```

* In `Beta.Outside` (reexported by `beta` from `Data.List`):

  ```diff
  + reexport of Data.List
  ```

</details>
