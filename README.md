# zeroframe-mac

Careful cleanup for macOS, as an app and as a command. It checks your Mac when it opens,
recommends what to change, and does it when you select the button. You can undo each change.

It also makes [macOS calmer and faster](#system), and it controls your displays from the menu bar with
[Zeroframe Display](#zeroframe-display).

It is the Mac sibling of [Zeroframe](https://github.com/DocksDocks/zeroframe) for Windows 11.

![The Overview page of Zeroframe with three recommendations](docs/overview.png)

## Safety

- **It never deletes.** `clean` moves folders to the Trash. `undo` puts the last cleanup back
  until you empty the Trash.
- **It never uses the network** and has no dependencies.
- **It never needs a password** or administrator rights.
- **It cleans only known folders** in your home folder: the caches in
  [`Catalog.swift`](Sources/ZeroframeKit/Catalog.swift), and build folders of your projects that match a
  rule in [`Projects.swift`](Sources/ZeroframeKit/Projects.swift).
- **It remembers your settings.** Before it changes a setting of macOS, it saves your former value. Off
  brings exactly this value back.
- **It leaves alone what you want to keep.** Right-click a row and select **Always Keep**.
- **It skips a folder** that belongs to another user, is on another disk, or goes through a symbolic
  link. It also skips a folder while a program runs from it, works in it, or has a file open in it.

> [!WARNING]
> Criminals publish fake Mac cleaners and fake "free up disk space" guides that ask you to paste
> a command into the Terminal or to type your password. The command installs
> [malware that steals passwords](https://www.microsoft.com/en-us/security/blog/2026/05/06/clickfix-campaign-uses-fake-macos-utilities-lures-deliver-infostealers/).
> This project has no website, no download, and no `curl | bash` command. Get it only from
> this repository.

## Install

You build the app on your Mac from the source. You need macOS 15 or later and Xcode 16 or later.

```sh
git clone https://github.com/DocksDocks/zeroframe-mac.git
cd zeroframe-mac
scripts/install.sh
```

The script builds the app, puts it into your Applications folder, and opens it. To update, run
`git pull` and then the script again. To only try the app, run `scripts/build-app.sh` and open
`build/Zeroframe.app`.

To remove the app, turn **Zeroframe Display** and the switches of the **System** page off. Then quit the
app and move it to the Trash.

## The app

| Page | What it does |
| --- | --- |
| Overview | Shows the recommendations. One button applies each of them, or both at once |
| Cleanup | Shows each cache, its size, and what comes back. **Put Last Cleanup Back** undoes it |
| Projects | Shows build folders of your projects. Selects all that you did not change for a week, a month, or longer |
| Spotlight | Excludes folders from the Spotlight index. **Search Again** undoes it |
| Startup | Shows what starts by itself and who signed it. **Mark as Known** hides what you trust |
| System | Switches for a faster, calmer, and more private macOS. Shows what the services of macOS cost |
| Display | Turns the built-in display off while you use an external one, and lowers the resolution for games |

## Commands

`swift build -c release` also builds the command `.build/release/zeroframe`.

| Command | What it does | Changes |
| --- | --- | --- |
| `zeroframe scan` | Shows each cache, its size, and what comes back | Nothing |
| `zeroframe clean --dry-run` | Shows what `clean` would move | Nothing |
| `zeroframe clean` | Moves the caches to the Trash after you type `yes` | Files |
| `zeroframe clean npm chrome` | Cleans only the items that you name | Files |
| `zeroframe undo` | Puts the last cleanup back | Files |
| `zeroframe projects --unused 30` | Shows build folders of projects without a change for 30 days | Nothing |
| `zeroframe projects --unused 30 --clean` | Moves these build folders to the Trash after you type `yes` | Files |
| `zeroframe keep ~/projects/app` | Never cleans a folder. `unkeep` ends that | A setting |
| `zeroframe spotlight` | Shows which folders fill the Spotlight index | Nothing |
| `zeroframe exclude` | Excludes the developer folders, or the folders that you name, from Spotlight | A setting |
| `zeroframe include ~/projects` | Lets Spotlight search a folder again | A setting |
| `zeroframe startup` | Shows what starts by itself and who signed it | Nothing |
| `zeroframe system` | Shows the settings of macOS, and what its services cost | Nothing |
| `zeroframe system widgets on` | Changes a setting. `off` brings your former value back | A setting |
| `zeroframe display` | Shows the displays | Nothing |
| `zeroframe display on` | Turns the built-in display on, and keeps it on | A setting |

Zeroframe stays out of the places that macOS protects, such as Documents, Photos, and iCloud Drive.
It checks Documents and Desktop for code projects only when you select **Check** (`--personal` in the
command). macOS then asks for your permission.

### What `clean` can move

- **Without a name:** caches that come back by themselves.
  - Packages and builds: npm, Bun, Yarn, pip, CocoaPods, Gradle, Cargo, Go, Swift, Composer, Electron,
    Homebrew, and Xcode.
  - Apps: Chrome, Edge, Brave, Firefox, Arc, Spotify, Discord, Slack, and Visual Studio Code.
  - Devices: updates that Finder downloaded for an iPhone or iPad.
- **Only when you name it:** AI models, Playwright and Puppeteer browsers, Android emulators, Xcode
  archives, and the videos of moving wallpapers. Some of this data does not come back, and `scan` tells
  you which.
- **Never:** data of uv, pnpm, npx, Go modules, Cypress, Docker, and simulators, installers of macOS, and
  the models of Apple Intelligence. `scan` shows their size, and the command or the way to remove them.
  Simulator systems are often the largest part: on one Mac, they used 34 GB, and nobody needed them.

The space becomes free when you empty the Trash.

### Projects

A project counts as used after a change of a file, a commit, or a build. Zeroframe offers a build
folder only if:

- a file beside it proves that a tool can make it again, for example `Cargo.toml` for `target`, or a
  lock file for `node_modules`
- git tracks no file in it
- no program works in the project

After a cleanup, run the install or build command of the project again when you need it.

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

### System

![The System page of Zeroframe](docs/system.png)

The switches change only settings that belong to your user, so they need no password. All of them are
settings that the programs of macOS 26 know. Some of them are not in System Settings.

The page also shows what the services of macOS really used since the last start, for example Siri,
predictions, or the analysis of your photos. On the Mac of the developer, all of them together used 2 % of
one processor core and 0.6 GB of memory.

**Zeroframe does not stop these services by force.** With System Integrity Protection, macOS turns
them on again at each restart, and starts many of them again within seconds. Other tools use a permanent
administrator service against that, or turn this protection off. We think that this costs more than it
gives. If you want it anyway, read [mac-os-debloat](https://github.com/OleksandrKrupko/mac-os-debloat),
which explains the effects well. [RemoveMacAI](https://github.com/omlahore/RemoveMacAI) can remove the
models of Apple Intelligence. We learned from both projects, but we did not check their code.

### Zeroframe Display

<p align="center">
  <img src="docs/display.png" width="68%" alt="The Display page of Zeroframe with the gaming mode on">
  &nbsp;
  <img src="docs/widget.png" width="26%" alt="The menu bar panel of Zeroframe Display">
</p>

It is off until you turn it on in the **Display** page. Then it shows its controls in the menu bar and
starts at login. It needs a Mac with Apple silicon.

- **Turn off the built-in display** while an external display is connected. The built-in display comes
  back when you unplug the external one, lock the Mac, let it sleep, or quit Zeroframe.
- **Click a display** in the picture and answer **Yes** to turn it on or off. The last display always
  stays on.
- **Choose the resolution and the refresh rate** of each display. The former mode returns after 15
  seconds unless you select **Keep**.
- **Gaming mode** lowers the resolution, so a game draws fewer pixels. For example, 1920 × 1200 has 39 %
  of the pixels of a 14-inch MacBook Pro. You can turn it on while a game runs, or let Zeroframe do it.
  The frame rate rises only in games that use the resolution of the display.

It is made for any monitor on a cable, and also for several at the same time. It reads the resolutions
and refresh rates from the monitor itself. Two limits protect you from a black screen:

- AirPlay, Sidecar, DisplayLink, and virtual displays do not turn the built-in display off.
- On a MacBook with the basic M3 chip, the built-in display always stays on. macOS
  [often cannot turn it on again](https://github.com/waydabber/BetterDisplay/issues/4723) there.

So far, it was tested on one Mac: a MacBook Pro with M4 Pro and one HDMI monitor. If something goes wrong
with your monitor, please open an issue with the output of `zeroframe display`.

> [!IMPORTANT]
> If the screen stays black, connect the external display again. You can also unplug every external
> display and restart the Mac.

macOS has no public function that turns the built-in display off, so Zeroframe calls two private ones
(`SLSConfigureDisplayEnabled` and `SLSGetDisplayList`). [docs/display.md](docs/display.md) explains what
can go wrong and how Zeroframe prevents it. Do not use another app that turns displays on and off at
the same time, such as BetterDisplay. Zeroframe changes nothing while BetterDisplay runs.

## Security

Read [SECURITY.md](SECURITY.md) to report a vulnerability in private.

## License

[MIT](LICENSE)
