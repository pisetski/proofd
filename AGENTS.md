# AGENTS.md

## Testing

- After changing `macos/`, after a macOS update, and before a release, run
  `make install && make test-service`. CI can't: it needs a logged-in Mac and a working model.
- Warn the user first: it replaces their installed proofd and takes the focus for a few
  seconds, and a click elsewhere can fail it.
