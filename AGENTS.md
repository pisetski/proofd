# AGENTS.md

proofd is a Rust CLI (`src/`) inside an Objective-C macOS app (`macos/`).

## Checks

- Before you finish, run the checks in [CONTRIBUTING.md](CONTRIBUTING.md#build-and-test).
- `cargo test` also runs the Objective-C tests in `macos/tests/`. To run only those:
  `cargo test --test objc_units`.
- After changing `macos/`, run `make install` and ask the user to copy a text twice in a real
  app. Warn them first: it replaces their installed proofd.

## Ask first

- **Never run `make test-apps-setup` or `make test-apps` unless the user explicitly agrees.**
  They test Notes, TextEdit, and Safari in a macOS VM. Setup downloads about 27 GB.
- Suggest `make test-apps` after a change to how copies are noticed, read, or written, before
  a release, and for a new version of macOS.
