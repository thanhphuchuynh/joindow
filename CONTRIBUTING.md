# Contributing to Joindow

To report a bug, include the macOS version, the Joindow commit or version, and the shortest steps that reproduce it. Use sample files and invented clipboard text. For sensitive reports, see [SECURITY.md](SECURITY.md).

## App changes

Fork the repository and create a branch from `main`. On macOS 14 or later with Swift 6 or newer, run these commands from the repository root:

```sh
(cd macos && swift run JoindowCheck)
./macos/build.sh
```

Add a regression check in `macos/Sources/JoindowCheck` for changes to layout, history or file editing. For UI changes, describe what you tested manually, including your display arrangement for window bugs. See the [test notes](README.md#test) before running interactive checks.

## Website changes

Run `python3 -m http.server 8000 --bind 127.0.0.1 --directory docs` and open [the landing page](http://127.0.0.1:8000/) and [demo](http://127.0.0.1:8000/demo/). No macOS installation is needed.

List new site assets in `docs/kustomization.yaml` so they ship with the site. Keep the three directories below 1 MiB each, the Kubernetes ConfigMap limit. Coordinate new top-level directories with the site maintainer.

## Before opening a pull request

Keep the change focused. Explain the problem, what changed and which checks you ran. For large changes, open an issue first so we can agree on the behaviour.
