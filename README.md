# proofd

Fix typos and grammar in place, in any macOS app with a Services menu.

![Selected text corrected in place](docs/demo.gif)

Select text, then right-click › Services › Proofread Selection, or press a
shortcut you assign. A badge by the cursor shows when it's done, or that
there was nothing to fix. There is no Accessibility permission to grant: proofd
is a macOS service, so it sees only the text you send it.

proofd fixes errors only, and keeps your tone, language, and Markdown. In rich
text it keeps bold, italics, and links: a fixed word takes the style of the word
it replaces. When a selection mixes styles, its text in the system font comes
back as Helvetica Neue, the font macOS names it when passing styled text between
apps.

It runs through the `claude` or `opencode` CLI you already use, or a local
model, so you need no new account or API key.

## Privacy

proofd sends your selection to the provider you choose, and nowhere else.

- It never touches your clipboard: macOS hands a service the selection
  on a separate pasteboard.
- It has no telemetry, and turns off the CLIs' update checks and
  `claude`'s telemetry.
- It saves nothing. Logs record the text's length and any error the
  provider reports, `claude` keeps no session, and proofd deletes the
  session `opencode` keeps.
- The model gets no tools, so selected text can't make it run commands.
- With a local model, your text never leaves your Mac.

Your provider's policy covers what it receives. The code is about 2,300
lines; start with [`src/providers`](src/providers).

## Install

Requires macOS 14 or later, and `claude`, `opencode`, or a local model server.

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

Or build it yourself, with Xcode Command Line Tools and
[Rust](https://rustup.rs) 1.88 or newer:

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Both install `proofd.app` to `~/Applications` and link the `proofd` command into
`~/.local/bin`. The app isn't notarized, so macOS blocks a copy you download
from the releases page in a browser.

Then enable **Proofread Selection** in System Settings › Keyboard › Keyboard
Shortcuts › Services › Text, and assign a shortcut your apps don't already
use, like ⌃⇧,.

Always select text first. With nothing selected, some apps, like Firefox,
send the whole field. Apps without a Services menu, including many Electron
apps, can't use proofd.

Chromium-based apps, like Chrome, Edge, and Microsoft Teams, give a service
only plain text and take only plain text back, so a formatted selection there
comes back without its bold, italics, and links.

## Providers

| Provider        | Your text goes to          | Time per sentence    |
| --------------- | -------------------------- | -------------------- |
| `claude`        | Anthropic                  | 1 s with Sonnet      |
| `opencode`      | The provider of your model | 2 s plus the model   |
| `openai-compat` | The server at `base_url`   | 0.5 s with Qwen3 4B  |

Measured on an M1 Pro after the first run, which also loads the model, with
Qwen3 4B Instruct 2507 in LM Studio. A five-sentence paragraph takes 1.1–1.6 s
with Qwen3 and 1.2–1.4 s with Sonnet. Qwen3 catches most errors but can miss some
in a sentence full of them. Avoid models that reason, like Gemma 4: they take
over 30 seconds on a paragraph, past the Services menu's limit.

proofd uses `claude` with Sonnet by default. Haiku is no faster here, and in tests
it often missed "their" for "they're" at the start of a sentence. If only `opencode` is installed,
it uses DeepSeek V4.1 Flash Free, which is free for a limited time, up to a
usage limit, and whose provider
[keeps no data and doesn't train on it](https://opencode.ai/docs/zen/#privacy).
Once you reach the limit, or the model is retired, proofd shows opencode's
error; set `model` to another one from `opencode models`.

To use a local model, start the server in [LM Studio](https://lmstudio.ai),
then create `~/.config/proofd/config.toml`. proofd sends no API key, so
`openai-compat` is for servers on your Mac:

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
timeout_secs = 25
```

The Services menu gives up after about 30 seconds, so keep `timeout_secs`
below that.

## Configure

Every setting is optional, except that `openai-compat` needs `base_url` and
`model`. See [`config.example.toml`](config.example.toml) for the model,
timeout, and input limit. `proofd --help` shows where proofd looks for its
files.

To change the prompt, copy `prompts/proofread.md` to
`~/.config/proofd/proofread.md` and edit it. The prompt can change what counts
as an error, but not turn proofd into a rewriter: it rejects a reply that
translates the text, cuts much of it, or changes its paragraphs.

## Terminal

```sh
echo "helo world" | proofd
```

## Troubleshooting

The Services menu shows only a short reason, such as "Can't start provider".
The detail is in `~/Library/Logs/proofd-service.log`; from the repository,
`make logs` follows it.

| Reason                 | What to try                                                       |
| ---------------------- | ----------------------------------------------------------------- |
| Can't start provider   | Set `provider_bin` in the config to the full path of the CLI.     |
| Timed out              | Raise `timeout_secs` (the menu allows about 30), or select less.  |
| Provider error         | The log has the provider's own message, such as an expired login. |
| Unexpected reply       | The model's reply wasn't your corrected text. Try again.          |
| Contains an attachment | Select only the text; proofreading would delete the image.        |

## Why a language model?

Rule-based checkers like Harper, LanguageTool, and the macOS spellchecker are
faster and run offline, but they miss errors that need context, like "their"
for "they're" or a verb that doesn't agree with a distant subject. A model
catches those, in any language it knows. It can also miss or invent a fix, so
read the result; in most apps, ⌘Z undoes it.

## Why not an Automator Quick Action?

A Quick Action that pipes the selection to `claude -p` gets you most of the way.
But it returns plain text, so formatting is lost, and it pastes whatever the
model says, even a refusal or "Here is the corrected text:". proofd keeps the
formatting, checks that the reply is a revision of your text before pasting it,
and gives the model no tools.

## Why not Apple's Writing Tools?

Writing Tools needs Apple Intelligence, which runs only on Apple silicon and
in supported languages and regions. proofd runs on any Mac with macOS 14, uses
the model you pick, follows a prompt you can edit, and works in the terminal.

## Uninstall

```sh
make uninstall
```

Or, without the repository:

```sh
pkill proofd-service-host
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
/System/Library/CoreServices/pbs -update
```

This keeps your config in `~/.config/proofd` and the logs in
`~/Library/Logs/proofd-service.log*`.

## License

GPL-3.0-only. See [LICENSE](LICENSE).
