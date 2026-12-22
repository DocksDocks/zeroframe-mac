# zeroframe-mac

Careful cleanup for macOS. It shows what fills your disk and your Spotlight index, tells you
what comes back after a cleanup, and moves caches to the Trash so that you can undo it.

It is the Mac sibling of [Zeroframe](https://github.com/DocksDocks/zeroframe) for Windows 11.

## Safety

- **It never deletes.** `clean` moves folders to the Trash. `undo` puts the last cleanup back
  until you empty the Trash.
- **It never uses the network** and has no dependencies.
- **It never needs a password.** It refuses to run with `sudo`.
- **It cleans only a fixed list** of folders in your home folder. The list is one readable file:
  [`Catalog.swift`](Sources/ZeroframeKit/Catalog.swift).
- **It skips a folder** that is in use, belongs to another user, is on another disk, or goes
  through a symbolic link.

> [!WARNING]
> Criminals publish fake Mac cleaners and fake "free up disk space" guides that ask you to paste
> a command into the Terminal or to type your password. The command installs
> [malware that steals passwords](https://www.microsoft.com/en-us/security/blog/2026/05/06/clickfix-campaign-uses-fake-macos-utilities-lures-deliver-infostealers/).
> This project has no website, no installer, and no `curl | bash` command. Get it only from
> this repository.

## Build

You need macOS 13 or later and Xcode 16 or later.

```sh
git clone https://github.com/DocksDocks/zeroframe-mac.git
cd zeroframe-mac
swift build -c release
.build/release/zeroframe
```

## Commands

| Command | What it does | Changes files |
| --- | --- | --- |
| `zeroframe scan` | Shows each cache, its size, and what comes back | No |
| `zeroframe clean --dry-run` | Shows what `clean` would move | No |
| `zeroframe clean` | Moves the caches to the Trash after you type `yes` | Yes |
| `zeroframe clean npm chrome` | Cleans only the items that you name | Yes |
| `zeroframe undo` | Puts the last cleanup back | Yes |
| `zeroframe spotlight` | Shows which folders fill the Spotlight index | No |
| `zeroframe startup` | Shows what starts by itself and who signed it | No |

macOS can ask if your terminal may read the Documents and Desktop folders or data of other apps.
If you refuse, zeroframe shows less.

### What `clean` can move

- **Without a name:** caches of npm, Bun, Yarn, pip, CocoaPods, Gradle, Playwright, Homebrew,
  Xcode, Chrome, Spotify, Discord, Slack, and Visual Studio Code.
- **Only when you name it:** AI models, Android emulators, and Docker data. Some of this data
  does not come back, and `scan` tells you which.
- **Never:** uv, pnpm, and simulator data. Their own tools must clean them. `scan` shows the
  command for you to run.

The space becomes free when you empty the Trash.

### Spotlight

Spotlight indexes every file in your projects, including `node_modules`. One Mac had 581,000 of
its 630,000 indexed files in developer folders. `zeroframe spotlight` finds these folders on any Mac.

macOS has no public command that excludes one folder, so you do that step:

1. Run `zeroframe spotlight --open`.
2. Select **Search Privacy** and add the folders marked `exclude`.
3. Run `zeroframe spotlight` again. Their count must become 0.

Do not exclude a folder if you use Spotlight to find files in it.

### Startup items

`startup` marks an item with `CHECK` if a shell starts it, if it has no known developer, or if a part
of the program changed after the developer signed it. A person must decide. Many harmless programs
get this mark, for example programs that you compiled yourself.

## Security

Read [SECURITY.md](SECURITY.md) to report a vulnerability in private.

## License

[MIT](LICENSE)
