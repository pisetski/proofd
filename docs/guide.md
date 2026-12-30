# proofd guide

- [Set up a local model](#set-up-a-local-model)
- [Change the model](#change-the-model)
- [Change the settings](#change-the-settings)
- [Change the prompt](#change-the-prompt)
- [Proofread the clipboard](#proofread-the-clipboard)
- [Troubleshooting](#troubleshooting)
- [How it works](#how-it-works)
- [Uninstall](#uninstall)

## Set up a local model

Install [llama.cpp](https://github.com/ggml-org/llama.cpp) and start its server with
Qwen3 4B. The first start downloads the model (2.5 GB).

```sh
brew install llama.cpp
llama-server -hf unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M -c 8192 --port 9931 --cors-origins localhost
```

`-c 8192` limits the context to 8,192 tokens, which takes about 1.2 GB of memory on top of
the model. If you raise `max_input_chars`, raise it as well. `--cors-origins localhost`
keeps websites from using the server.

If you chose another model during the install, put this in `~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:9931/v1"
model = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"
```

You can also use [LM Studio](#lm-studio) or [another local server](#another-local-model).

## Change the model

Edit `~/.config/proofd/config.toml`.

### LM Studio

[LM Studio](https://lmstudio.ai) needs Apple silicon and macOS 14 or later. Install it and
open it once. Then download Qwen3 4B (2.3 GB) and start the server:

```sh
~/.lmstudio/bin/lms get qwen/qwen3-4b-2507
~/.lmstudio/bin/lms server start --port 1234
```

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
```

To keep the server running after a restart, turn on running it at login in LM Studio's
settings. LM Studio can save the full text of each request in `~/.lmstudio/server-logs`.

### Another local model

Any local server with an OpenAI-compatible API works. Set `base_url` to its address and
`model` to the model's name.

Avoid models that reason, like Gemma 4: they can take longer than the 30 seconds the app
allows.

### An API key

If the server needs a key, add it to the same settings:

```toml
api_key = "your-key"
```

The key is stored as plain text, so let only your account read the file:

```sh
chmod 600 ~/.config/proofd/config.toml
```

For a hosted API, use an `https://` address, because `http://` sends the key and your text
unencrypted.

### Claude Code

```toml
provider = "claude"
model = "sonnet"
```

### Codex

```toml
provider = "codex"
model = "gpt-6-luna"
```

proofd asks for low reasoning.

proofd ignores your Codex config and turns off its tools, but Codex still adds your global
`AGENTS.md` to each request and
[has no setting to stop it](https://github.com/openai/codex/issues/63339). If the text
names one of your skills, like `$my-skill`, Codex adds that skill too.

This was tested with Codex 0.171, which gives the model no tools. If another version
offers one and the model uses it, proofd stops Codex and rejects the reply. Codex also
runs in its read-only sandbox.

### OpenCode

```toml
provider = "opencode"
model = "opencode/glm-5.3-flash#low"
```

GLM-5.3 Flash is recommended, and `#low` sets low reasoning. It needs an OpenCode
account with credits: 1,000 one-sentence corrections cost about 6 cents. OpenCode says
its provider [keeps no data and doesn't train on it](https://opencode.ai/docs/zen/#privacy).

For other models, run `opencode models`. OpenCode's own free models don't work, because
they refuse requests that offer no tools.

OpenCode saves a session for each request, and proofd deletes it afterwards.

## Change the settings

[`config.example.toml`](../config.example.toml) describes every setting, including
the timeout and the input limit. Put yours in `~/.config/proofd/config.toml`.

## Change the prompt

Copy [`prompts/proofread.md`](../prompts/proofread.md) to
`~/.config/proofd/proofread.md` and edit it.

The prompt can change what counts as an error, but not turn proofd into a translator or
rewriter: [the reply check](#how-it-checks-a-reply) still applies.

## Proofread the clipboard

proofd shows the changes before you paste. It keeps bold, links, lists, and tables in apps
like Notes, Mail, TextEdit, and Safari, and links, mentions, and emoji in Slack, Teams, and
browsers like Chrome.

1. Select the text, hold <kbd>Command</kbd>, and press <kbd>C</kbd> twice.
2. A card shows the corrected text with each change underlined. If a word was only removed,
   the word next to it is underlined. If there are too many changes for the card, it says how
   many aren't shown. Hold <kbd>Option</kbd> to see your original.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to paste the corrected text over it.

The card follows the pointer, so move it if the card is in the way.

To keep the original, don't paste. The card stays until you press a key, click, or switch
apps. The corrected text stays on the clipboard until you copy something else.

If a badge appears instead of the card, the clipboard still has the text you copied.

You can also copy or cut the text and press <kbd>Control</kbd> <kbd>Shift</kbd>
<kbd>.</kbd>, or choose **Services › Proofread Clipboard** in the app's menu. Apps that were
open during the install need a restart first. To change the shortcut, go to
**System Settings › Keyboard › Keyboard Shortcuts › Services**.

In Teams, hold <kbd>Command</kbd> and press <kbd>C</kbd>, then <kbd>X</kbd>, instead of
<kbd>C</kbd> twice. If you paste over a selected message that has a link, Teams can stretch
the link over the text before it, with or without proofd. Cutting the message first avoids
that. To get the original back, press <kbd>Command</kbd> <kbd>Z</kbd> instead of pasting.

When you paste, Teams also drops mentions of people who aren't in the chat, with or without
proofd. Add those again after you paste.

Slack works in its app and in browsers based on Chromium, not in Safari or Firefox.

In Slack, Teams, and browsers like Chrome, proofd corrects the text and leaves links,
mentions, emoji, images, code, and quoted messages as they are. In apps like Notes and Mail,
it corrects all the text you copied, including quotes. It refuses a copy that has an image
in it, or both a list and a table from Notes. It hasn't been tested in Excel or Word.

If proofd can't edit a copy, it leaves the clipboard alone. It won't read a password that a
password manager marked as one.

## Troubleshooting

When something fails, the badge shows a short reason. The details are in
`~/Library/Logs/proofd-service.log`.

| Badge                | What to try                                                                |
| -------------------- | -------------------------------------------------------------------------- |
| Check proofd config  | Check the log for the setting to fix.                                      |
| Can't reach provider | Start the local server, or check `base_url` in the config.                 |
| Can't start provider | Set `provider_bin` in the config to the full path of the CLI.              |
| Provider error       | Check the log, e.g. for an expired login or wrong `base_url`.              |
| Timed out            | Copy less text, or use a faster model.                                     |
| Unsupported format   | Paste into a plain-text editor and copy from there. This loses formatting. |
| Can't read clipboard | Allow proofd to read the clipboard in System Settings › Privacy & Security. |
| Clipboard changed    | Copy the text again. Something else was copied while proofd ran.           |
| Unexpected reply     | Try again. The model's reply wasn't a revision of your text.               |
| Reply altered code   | Copy the text around the code or address the model changed.                |

**macOS blocks the app.** It isn't notarized, so macOS blocks a copy downloaded in
a browser. Use the installer instead.

**Some text turned into Helvetica Neue.** When the text you copied mixes styles, that's
the name macOS gives the system font as it passes text between apps.

## How it works

proofd is two programs in one app:

- **The host**, in Objective-C, notices a double copy and answers the Services menu. It reads
  the clipboard, shows the badge or the card, and restores the formatting.
- **The `proofd` command**, in Rust, takes plain text, asks the model, and checks the
  reply. It's the same command you can run in the terminal.

They run as separate processes, so `proofd` can hang or crash without taking the host
with it. The host stops it after 30 seconds.

### How it notices a double copy

macOS doesn't tell apps when something is copied, so the host starts at login and runs in
the background. While the display is on, it checks 20 times a second:

- how many times the clipboard has changed
- whether <kbd>Command</kbd> is down
- how many keys have been pressed and released, but not which ones

None of this needs a permission. The host reads what's on the clipboard only after a double
copy, or when you choose **Proofread Clipboard**.

### How it checks a reply

A model can refuse, add a comment, or rewrite the text. proofd accepts a reply only if:

- the digits and the number of paragraphs are the same
- no decimal point became a comma, or the reverse
- it has no more lines than the original, and no line was dropped
- at most 35% of the characters changed, ignoring case
- it's at most 10% shorter than the original
- code in backticks, fenced code blocks, email addresses, and `http://` or `https://`
  addresses are the same

Short texts get more room, because a few fixes can change much of them. Up to 20
characters may change if that's no more than about half of the text, and the reply may
always be up to 8 characters shorter.

The limits come from a few dozen examples, not a large dataset.

The check for code and addresses covers common Markdown, not every case. For example, it
skips blocks fenced with `~~~` that don't name a language.

## Uninstall

```sh
launchctl bootout gui/$(id -u)/io.github.pisetski.proofd
pkill proofd-service-host
rm -f ~/Library/LaunchAgents/io.github.pisetski.proofd.plist
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
/System/Library/CoreServices/pbs -update
```

This keeps your config in `~/.config/proofd` and the logs in
`~/Library/Logs/proofd-service.log*`.
