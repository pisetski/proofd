# AGENTS.md

proofd is a Rust CLI (`src/`) inside an Objective-C macOS Services app (`macos/`).

## Checks

- Before you finish, run the checks in [CONTRIBUTING.md](CONTRIBUTING.md#build-and-test).
- `cargo test` also runs the Objective-C tests in `macos/tests/`. To run only those:
  `cargo test --test objc_units`.
- After changing `macos/`, after a macOS update, and before a release, run
  `make install && make test-service`. Warn the user first: it replaces their installed proofd
  and takes the focus for a few seconds, and a click elsewhere can fail it.

## Ask first

- **Never run `make test-apps-setup` or `make test-apps` unless the user explicitly agrees.**
  They test Notes, TextEdit, and Safari in a macOS VM. Setup downloads about 27 GB.
- Suggest `make test-apps` after a change to how copies are read or written, and for a new
  version of macOS.
