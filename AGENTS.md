# zeroframe-mac

- Before you finish, run `swift format lint --strict -r Sources Tests scripts Package.swift` and `swift test`.
  Run them on your Mac. Do not add a GitHub Actions workflow.
- Do not add a delete, a network call, a child process, a dependency, or administrator rights.
  The README promises that zeroframe has none of them.
- Only `SpotlightExclusions.swift` and `Display/DisplaySystem.swift` may use private macOS functions.
- Before you add a `SystemSetting`, make sure that a program of the current macOS contains its key: search the
  dyld cache with `rg -a`. Many lists on the internet contain dead keys. Do not stop or disable services.
- After a change to a `ManualSetting`, open its address and compare the page with the text. The addresses
  are not documented by Apple.
- Read `docs/display.md` before you change `Display/`. A mistake there can leave a Mac without a picture.
  Test with the simulated `Desk`. Change real displays only while the user sits at the Mac and agreed.
- A check that starts by itself must not touch a place that makes macOS ask the user (`guarded` in
  `HomeFolders.swift`, `Library/Containers`, network disks). Even a Spotlight count there causes the
  question. After a change to a check, open the app and make sure that macOS asks nothing.
- An `ArtifactRule` needs a file that proves that a tool can build the folder again. A folder name alone
  is no proof.
- Before you add a catalog item, read the documentation of the owner. If the owner forbids direct
  changes to its cache, add an `OwnerCommand` instead.
- An item is `safe` only if its owner builds or downloads all of it again without help from the user.
- Do not copy code from Mole. Its license is GPL-3.0 and this project uses MIT.
- In tests, pass a temporary home folder and Trash. Never use the real ones.
