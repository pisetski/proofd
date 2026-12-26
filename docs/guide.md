# proofd guide

- [Use opencode](#use-opencode)
- [Change the settings](#change-the-settings)
- [Change the prompt](#change-the-prompt)
- [Troubleshooting](#troubleshooting)
- [How it works](#how-it-works)
- [Build from source](#build-from-source)
- [Uninstall](#uninstall)

## Use opencode

Put this in `~/.config/proofd/config.toml`:

```toml
provider = "opencode"
model = "opencode/glm-5.3-flash#low"
```

This is the default opencode model: GLM-5.3 Flash, an open-weight model, with low
reasoning set by `#low`. It needs an OpenCode account with credits, and 1,000
one-sentence corrections cost about 6 cents. OpenCode says its provider
[keeps no data and doesn't train on it](https://opencode.ai/docs/zen/#privacy).

To use a model from another provider you've connected, pick one from `opencode models`.
OpenCode's own free models don't work with proofd: they answer "Free usage limit
reached" when a request offers no tools, and proofd never offers any.

opencode saves a session for each request, and proofd deletes it afterwards.

## Change the settings

[`config.example.toml`](../config.example.toml) describes every setting, including
the timeout and the input limit. Put yours in `~/.config/proofd/config.toml`.

## Change the prompt

Copy [`prompts/proofread.md`](../prompts/proofread.md) to
`~/.config/proofd/proofread.md` and edit it.

The prompt can change what counts as an error, but not turn proofd into a
rewriter: it rejects a reply that translates the text, cuts much of it, or changes
its paragraphs or digits.

## Troubleshooting

When something fails, the badge shows a short reason. The details are in
`~/Library/Logs/proofd-service.log`.

| Badge                | What to try                                                   |
| -------------------- | ------------------------------------------------------------- |
| Check proofd config  | Check the log for the setting to fix.                         |
| Can't reach provider | Start the local server, or check `base_url` in the config.    |
| Can't start provider | Set `provider_bin` in the config to the full path of the CLI. |
| Provider error       | Check the log for the cause, such as an expired login.        |
| Timed out            | Select less text, or use a faster model.                      |
| Unexpected reply     | Try again. The model's reply wasn't a revision of your text.  |

**macOS blocks the app.** It isn't notarized, so macOS blocks a copy downloaded in
a browser. Use the installer instead.

**Some text turned into Helvetica Neue.** When a selection mixes styles, that's
the name macOS gives the system font as it passes text between apps.

## How it works

proofd is two programs in one app:

- **The host**, in Objective-C, is what macOS starts for the Services menu. It reads
  the selection, shows the badge, and puts the formatting back.
- **The `proofd` command**, in Rust, gets plain text, asks the model, and checks the
  reply. It's the same command you can run in the terminal.

macOS delivers a Services request to a running Cocoa app, so the host uses Apple's
own language and frameworks. As a separate process, `proofd` can hang or crash
without taking the host with it: the host stops it just before the 30 seconds macOS
allows are up.

### How it checks a reply

A model can refuse, add a comment, or rewrite the text. proofd compares the reply
with your selection and pastes it only if:

- the digits are the same, and so is the number of paragraphs
- it has no more lines than the selection
- at most 35% of the characters changed, ignoring case
- it's at most 10% shorter than the selection

A few fixes can change much of a short text, so up to 20 characters may change if
that's no more than about half of it. It lets "i has went to teh store" become "I have
gone to the store.", but not "is the sky blue" become "Yes, it is blue." Eight
characters of length may always be lost.

These limits come from a few dozen examples, not a large dataset. The
[benchmark sentences](../benchmark/sentences.txt) suggest there's room on both sides:
the largest correction changes 22% of the characters, while replacing one of those
sentences with "I'm sorry, but I can't help with that request." changes at least 69%.
The check can't catch a small change of meaning, so read the result.

## Build from source

You need Xcode Command Line Tools and [Rust](https://rustup.rs) 1.88 or newer.

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Like the installer, this puts `proofd.app` in `~/Applications` and links the
`proofd` command into `~/.local/bin`.

## Uninstall

```sh
pkill proofd-service-host
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
/System/Library/CoreServices/pbs -update
```

This keeps your config in `~/.config/proofd` and the logs in
`~/Library/Logs/proofd-service.log*`.
