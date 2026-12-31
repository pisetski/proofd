# Contributing

Bug reports, fixes, and improvements are welcome. Issues labeled
[`good first issue`](https://github.com/pisetski/proofd/labels/good%20first%20issue)
are a good place to start.

Before you write a large change or a new feature, open an issue or a
[discussion](https://github.com/pisetski/proofd/discussions) to check that it fits.

## What fits

proofd fixes errors in the text you copy and changes nothing else. Changes that make it
more accurate, faster, or work in more apps fit well. These don't:

- translating, rewriting, or changing the tone
- telemetry
- anything that needs Accessibility permission

## Build and test

[Install](README.md#install) shows how to build from source, and
[How it works](docs/guide.md#how-it-works) explains the parts. Run the same checks as CI
before you open a pull request:

```sh
cargo fmt --check
cargo clippy --all-targets -- -D warnings
clang -fsyntax-only -fobjc-arc -Wall -Werror macos/*.m
cargo test
bash macos/build.sh /tmp/proofd-build
```

The code must also compile with Rust 1.88.

After a change to how proofd runs Claude Code, Codex, or OpenCode, check what the real CLI
sends to its model. A local server stands in for the model, so this needs the CLI but no
login:

```sh
cargo test --test real_clis -- --ignored
```

To see if your tests would notice a bug in the lines you changed, install
[cargo-mutants](https://mutants.rs) and run:

```sh
git diff origin/main > /tmp/proofd.diff
cargo mutants --in-diff /tmp/proofd.diff
```

CI does the same for each pull request.

To try a change in real apps, run `make install`. It replaces your installed copy of
proofd.

To test Notes, TextEdit, and Safari in a macOS VM instead, run `make test-apps-setup` once,
then `make test-apps`. This needs Apple silicon and macOS 14 or later. Setup downloads about
27 GB and keeps 33 GB in `~/.tart`. For another version of macOS, add its
[Tart image](https://github.com/cirruslabs/macos-image-templates) to both commands, like
`MACOS_IMAGE=ghcr.io/cirruslabs/macos-sequoia-base:latest`. Mail, Slack, Teams, and Word need an
account, so check those by hand.

`make test-more-apps` tests Excel, VS Code, and Google Docs the same way. It downloads 1.9 GB
into the VM each time.

## Pull requests

- Keep each one to a single change, and add a test for changed behavior.
- Say which apps and model you tried it with, if it affects them.
- Write the title as a [Conventional Commit](https://www.conventionalcommits.org).

## Security

Don't open a public issue for a vulnerability. Use the
[private report form](https://github.com/pisetski/proofd/security/advisories/new), so it can
be fixed before the details are public.
