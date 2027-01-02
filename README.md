# Joindow

[Try the browser demo](https://joindow.lab.occuc.com/demo/) · [Website](https://joindow.lab.occuc.com/) · [Contribute](CONTRIBUTING.md) · [Report a security issue](SECURITY.md)

[![Joindow joining three windows on a Mac](docs/trip.jpg)](https://joindow.lab.occuc.com/#watch)

Watch it [plan a trip](docs/trip.mp4), [write a report](docs/demo/report.mp4) or [build a website](docs/fonts/website.mp4).

Joins windows into one, and a few quick things for what's under your pointer. For macOS 14 or later. Open source, MIT.

**Join windows:** hold ⇧ and drag a window beside another. Glass reaches between them. When it connects, let go and they're one large window. A normal drag never joins.

- Move them by any title bar or the glass around them. Pull a gap to resize the windows beside it, or the outer edge to resize them all.
- Point at the top of the group for its controls: minimise, fill the screen, layout, save, separate.
- ⇧ drag a window onto another in the group to swap them, or outside to take it out.
- The group is one item in the Dock when minimised. Click it to bring them all back. Minimising just one window takes that one out.
- Saved groups open again from the menu bar, starting apps that are closed.
- Open groups come back by themselves after Joindow or your Mac restarts, as long as their windows are open again. Turn on Open at login for that. You can turn it off in Settings, under Windows.

**See an app's windows:** hold ⇧ and point at it in the Dock. You see all of them, even minimised ones. Click a window to bring it forward, or close it from its corner. With more than eight, type to find one. The pictures are optional and need Screen Recording.

**Clipboard:** press ⇧ twice anywhere to see what you copied. Type to search, ↑↓ to choose, ↩ to paste. Pin what you use often. Passwords that apps mark as private are never kept. In Settings you choose how much it keeps and for how long, whether pictures and files count, which apps it ignores, and whether choosing an item pastes it.

**Edit a file:** press ⇧ twice with the pointer on it in Finder.

- Photos: convert, shrink, resize, crop, remove background, hide details (where and when it was taken, and faces), copy text, make a PDF
- Videos: trim, compress under a size, make a GIF, change speed, convert, save one moment as a picture, keep just the sound, remove the sound
- PDFs: combine, shrink, pick pages, split, rotate, copy text (scans too), make pictures, add a password

Blurring faces finds most of them, not always all, so look at the copy before you share it.

Every edit saves a new copy next to the original. Undo moves that copy to the Trash. Your files, windows and clipboard never leave your Mac. The clipboard history and your groups are in `~/Library/Application Support/Joindow`, readable only by you.

**Shortcuts:** change any of these in Settings, under Shortcuts. Press keys together, or tap ⇧, ⌃, ⌥ or ⌘ twice. You can also add keys to minimise the group you're in, fill the screen, go to the next layout or separate it, and choose which key to hold for joining and for the Dock.

**Updates:** once a day Joindow asks GitHub whether there's a newer version and tells you once. Click Update and it downloads it, checks that it's genuine, replaces itself and opens again, with your groups. In Settings, under General, you can let it do that by itself when no group is open, check now, or turn it all off.

**First time:** a welcome window shows how joining works, takes you to the one permission it needs, and gives you two small windows to practise with. You can open it again in Settings, under General.

## Privacy and permissions

Updates are the only thing Joindow uses the internet for. It asks GitHub for the newest version number, downloads that version when you want it, and sends nothing about you or your Mac, though GitHub sees your IP address, as with any website.

Accessibility lets Joindow move and resize windows and respond to shortcuts. Screen Recording is optional for window previews. You can try the [browser demo](https://joindow.lab.occuc.com/demo/) without granting either permission.

Clipboard history may contain sensitive text or pictures from apps that don't mark them as private. Review the retention and excluded app settings before using it. Please keep real clipboard contents out of bug reports.

## Download

[Download Joindow 0.3.0 for Apple silicon](https://github.com/thanhphuchuynh/joindow/releases/download/v0.3.0/Joindow.dmg) · [Release notes and checksum](https://github.com/thanhphuchuynh/joindow/releases/tag/v0.3.0)

Requires macOS 14 or later. Open the disk image and drag Joindow to Applications. This build has not been notarized by Apple, so macOS stops it the first time. To open it, go to System Settings, then Privacy & Security, and click Open Anyway. You can also build from source below.

## Build

Use Apple's command line tools (`xcode-select --install`) with Swift 6 or newer.

```sh
git clone https://github.com/thanhphuchuynh/joindow.git
cd joindow
./macos/build.sh
open macos/dist/Joindow.app
```

Then allow Joindow under System Settings → Privacy & Security, in the Accessibility section (newer versions of macOS use another name). It uses this to move windows, see which file is under the pointer and notice the shortcut.

Builds are signed ad hoc by default, so macOS may ask for that permission again after each rebuild. Set `JOINDOW_SIGN_ID` to a signing identity to avoid it. While developing you can use `JOINDOW_DEV=1 ./macos/build.sh` instead, but don't share that build: any app claiming the same bundle id would get the permission too.

If Joindow doesn't recognise a file, `$TMPDIR/Joindow-lookup.txt` shows what Finder reported for the last try, without file names.

## Test

```sh
cd macos && swift run JoindowCheck
```

`open -n macos/dist/Joindow.app --args --fit-test <pid> [pid]` runs the window code on a test app's three windows and writes `$TMPDIR/Joindow-fit-test.txt`. It closes and reopens that app, so don't point it at one you're using.

`--sibling-test <pid> <pid>` checks a group when its apps have other windows too, such as two browser windows of which only one is in the group.

`--update-test 0.1.0` asks GitHub as if this were that version, and prints the answer.

`--install-test` installs the newest version right away, as if you had clicked Update. `--install-over <app>` puts it over another copy of Joindow instead and opens nothing. Built with `-Xswiftc -DUPDATE_TEST`, it gets it from http://localhost:8471 instead, with the public key in `JOINDOW_TEST_KEY`.

`--clip-test` runs only the clipboard's part, without any windows, and writes `$TMPDIR/Joindow-clip-test.txt`.

`--real-test <pid>` does the same with the real mouse and keyboard. It waits until nobody is using the Mac, and stops if you move the mouse.

`--card-test <pid> <folder>` opens every card and saves pictures of them. `--menu-test` does that for the menu bar card and Settings.

`--edit-test <folder>` uses every edit on Photo.heic, Clip.mov and Pages.pdf in that folder, through the same code as the card.

`--perf-test <pid>` measures how much of the processor Joindow uses with no group, a group on screen, in the Dock and under another window of the same app, and how much memory, and writes `$TMPDIR/Joindow-perf.txt`.

Tests use the second screen when there is one.

## Release

`./macos/release.sh` makes the files of a release in `macos/dist/release` and publishes nothing. It needs two secrets that are only on the maintainer's Mac. A certificate gives every version the same signature, so macOS keeps the Accessibility permission. An Ed25519 key signs `Joindow.zip` together with its version number, and Joindow refuses an update without that signature. Publish all four files together: `Joindow.dmg`, `Joindow.zip`, `Joindow.zip.sig` and `SHA256SUMS`.

## Layout

- `macos/Sources/JoindowCore`: layouts, clipboard history and file edits, no UI
- `macos/Sources/Joindow`: the menu bar app
- `macos/Sources/JoindowCheck`: checks for all of that, using generated files
- `docs/`: the website. `docs/demo/` is a small copy of the app that runs in the browser. To see it, run `python3 -m http.server -d docs` and open http://localhost:8000
- `mockup/old/`: earlier designs of the app

## Good to know

- macOS gives each minimised window its own place in the Dock. To have one for a group, Joindow minimises a picture of it while the real windows wait just past the edge of the screen. If Joindow crashes or is forced to quit, a small helper puts them back.
- Windows that can't be resized can't join.
- macOS ties a permission to an app's signature. When a build is signed in another way, the old switch in System Settings still looks on but counts for nothing. Joindow then removes its own old entry once, with `tccutil`, so macOS asks again.
- macOS hides menu bar icons that don't fit, for example behind the notch. If that happens to Joindow's, it moves it beside the system's icons. Opening Joindow again always shows its card.
- After a restart of the Mac, a window is recognised by its title or file, or because it's its app's only one. A group still waits five minutes for windows that aren't open yet. If you moved a window while Joindow was closed, it stays out of its group.

## Planned

Windows and Linux.
