# zeroframe-mac

Careful cleanup for macOS, as an app and as a command. It checks your Mac when it opens,
recommends what to change, and does it when you select the button. You can undo each change.

It is the Mac sibling of [Zeroframe](https://github.com/DocksDocks/zeroframe) for Windows 11.

![The Overview page of Zeroframe with one recommendation](docs/overview.png)

## Safety

- **It never deletes.** `clean` moves folders to the Trash. `undo` puts the last cleanup back
  until you empty the Trash.
- **It never uses the network** and has no dependencies.
- **It never needs a password** or administrator rights.
- **It cleans only a fixed list** of folders in your home folder. The list is one readable file:
  [`Catalog.swift`](Sources/ZeroframeKit/Catalog.swift).
- **It skips a folder** that belongs to another user, is on another disk, or goes through a symbolic
  link. It also skips a folder while a program runs from it, works in it, or has a file open in it.

> [!WARNING]
> Criminals publish fake Mac cleaners and fake "free up disk space" guides that ask you to paste
> a command into the Terminal or to type your password. The command installs
> [malware that steals passwords](https://www.microsoft.com/en-us/security/blog/2026/05/06/clickfix-campaign-uses-fake-macos-utilities-lures-deliver-infostealers/).
> This project has no website, no installer, and no `curl | bash` command. Get it only from
> this repository.

## Install

You build the app on your Mac from the source. You need macOS 14 or later and Xcode 16 or later.

```sh
git clone https://github.com/DocksDocks/zeroframe-mac.git
cd zeroframe-mac
scripts/build-app.sh
open build/Zeroframe.app
```

To keep the app, move `build/Zeroframe.app` to your Applications folder.

## The app

| Page | What it does |
| --- | --- |
| Overview | Shows the recommendations. One button applies each of them, or both at once |
| Cleanup | Shows each cache, its size, and what comes back. **Put Last Cleanup Back** undoes it |
| Spotlight | Excludes folders from the Spotlight index. **Search Again** undoes it |
| Startup | Shows what starts by itself and who signed it. **Mark as Known** hides what you trust |

## Commands

`swift build -c release` also builds the command `.build/release/zeroframe`.

| Command | What it does | Changes |
| --- | --- | --- |
| `zeroframe scan` | Shows each cache, its size, and what comes back | Nothing |
| `zeroframe clean --dry-run` | Shows what `clean` would move | Nothing |
| `zeroframe clean` | Moves the caches to the Trash after you type `yes` | Files |
| `zeroframe clean npm chrome` | Cleans only the items that you name | Files |
| `zeroframe undo` | Puts the last cleanup back | Files |
| `zeroframe spotlight` | Shows which folders fill the Spotlight index | Nothing |
| `zeroframe exclude` | Excludes the developer folders, or the folders that you name, from Spotlight | A setting |
| `zeroframe include ~/projects` | Lets Spotlight search a folder again | A setting |
| `zeroframe startup` | Shows what starts by itself and who signed it | Nothing |

Zeroframe stays out of the places that macOS protects, such as Documents, Photos, and iCloud Drive.
It checks Documents and Desktop for code projects only when you select **Check** (`--personal` in the
command). macOS then asks for your permission.

### What `clean` can move

- **Without a name:** caches that come back by themselves.
  - Packages and builds: npm, Bun, Yarn, pip, CocoaPods, Gradle, Cargo, Go, Swift, Composer, Electron,
    Homebrew, and Xcode.
  - Apps: Chrome, Edge, Brave, Firefox, Arc, Spotify, Discord, Slack, and Visual Studio Code.
- **Only when you name it:** AI models, Playwright and Puppeteer browsers, Android emulators, and Xcode
  archives. Some of this data does not come back, and `scan` tells you which.
- **Never:** data of uv, pnpm, npx, Go modules, Cypress, Docker, and simulators. Their own tools must
  clean it. `scan` shows the command for you to run.

The space becomes free when you empty the Trash.

### Spotlight

Spotlight indexes every file in your projects, including `node_modules`. One Mac had 581,000 of
its 630,000 indexed files in developer folders. Zeroframe finds these folders and recommends to
exclude them. The first count can take 20 seconds.

Files in an excluded folder no longer appear in Spotlight, in Finder search, or in other apps that
use Spotlight. Do not exclude a folder if you search for files in it.

Zeroframe changes the same list as System Settings > Spotlight > Search Privacy. Apple has no public
interface for this list, so Zeroframe calls the two private functions that System Settings uses
(`_MDCopyExclusionList` and `_MDSetExclusion`), as [mdexclude](https://github.com/mattt/mdexclude) does.
If a macOS version does not have them, Zeroframe opens System Settings instead.

### Startup items

`startup` marks an item with `CHECK` if a shell starts it, if it has no known developer, or if a part
of the program changed after the developer signed it. A person must decide. Many harmless programs
get this mark, for example programs that you compiled yourself.

If you know an item, select **Mark as Known** in the app. The mark covers only the version that you
saw. If the item, its program, or a script that it names changes, the item needs a look again. This
also happens after an update of the program. The mark does not cover other files inside an app.

## Security

Read [SECURITY.md](SECURITY.md) to report a vulnerability in private.

## License

[MIT](LICENSE)
