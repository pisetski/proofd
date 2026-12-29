# AGENTS.md

## Testing

- After changing `macos/`, after a macOS update, and before a release, run
  `make install && make test-service`. CI can't: it needs a logged-in Mac and a working model.
- Warn the user first: it replaces their installed proofd and takes the focus for a few
  seconds, and a click elsewhere can fail it.

## Testing in real apps

`make test-apps` proofreads in the real Notes, TextEdit and Safari of a throwaway macOS VM and
prints `ok` or `FAIL` for each case. It takes about 3 minutes.

- **Never set this up or run it on your own.** Do it only after the user has explicitly said yes
  to this. Otherwise suggest it and ask, saying that setup downloads macOS (27 GB) and Tart
  (24 MB), and takes 33 GB of disk in `~/.tart` until the user deletes it.
- Suggest it after a change to how copies are read or written, before a release with such a
  change, and for a new version of macOS.
- It needs Apple silicon, macOS 14 or later, 40 GB of free disk space for the setup, and no more
  than one other macOS VM running.
- Once the user agrees, run `make test-apps-setup` once, then `make test-apps`. A `FAIL` shows
  what was expected, what came out, and the path of a screenshot.
- To test another macOS, pass its image to both commands, as in
  `make test-apps MACOS_IMAGE=ghcr.io/cirruslabs/macos-sequoia-base:latest`. Each one takes
  about as much disk again. A `vanilla` image won't work: it can't run commands from outside.
- To free the space, delete the VM and the image that
  `~/.local/share/tart/tart.app/Contents/MacOS/tart list` shows, with `tart delete`. Ask first.
- The VM never sees the user's clipboard, and the installed proofd stays as it is.
- Mail, Slack and Teams need accounts, so it leaves them out. Ask the user to check those.
