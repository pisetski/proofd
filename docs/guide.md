# proofd guide

To install proofd, see the [README](../README.md#install).

**Start here**

- [Set up a local model](#set-up-a-local-model)
- [Proofread a text](#proofread-a-text)
- [Microsoft Teams](#microsoft-teams)

**Make it yours**

- [Change the model](#change-the-model)
- [Change the settings](#change-the-settings)
- [Change the prompt](#change-the-prompt)

**Look deeper**

- [Troubleshooting](#troubleshooting)
- [How it works](#how-it-works)
- [Update](#update)
- [Uninstall](#uninstall)

## Set up a local model

Skip this if you chose Claude Code, Codex, or OpenCode during the install.

Install [llama.cpp](https://github.com/ggml-org/llama.cpp), here with
[Homebrew](https://brew.sh), and start its server with Qwen3 4B. The first start downloads the
model (2.5 GB).

```sh
brew install llama.cpp
llama-server -hf unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M -c 8192 --port 9931 --cors-origins localhost
```

Keep the server running while you use proofd, and start it again after a restart.
[LM Studio](#lm-studio) can do that for you.

`-c 8192` limits the context to 8,192 tokens, which takes about 1.2 GB of memory on top of
the model. If you raise `max_input_chars`, raise it as well. `--cors-origins localhost`
keeps websites from using the server.

To switch to this model later, put this in `~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:9931/v1"
model = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"
```

You can also use [LM Studio](#lm-studio) or [another local server](#another-local-model).

## Proofread a text

1. **Copy twice.** Select the text, hold <kbd>Command</kbd>, and press <kbd>C</kbd> twice.
2. **Check.** A card shows the corrected text with each change underlined. Hold
   <kbd>Option</kbd> to see your original. For a long text, the card shows only the parts
   around the changes, and says how many changes didn't fit.
3. **Paste.** Press <kbd>Command</kbd> <kbd>V</kbd> to replace the text you selected.

To keep the original, don't paste. The corrected text stays on the clipboard until you copy
something else.

### What it leaves alone

In Slack, Teams, and browsers like Chrome, proofd leaves links, mentions, emoji, images, code, and
quoted messages as they are. In [other apps](../README.md#supported-apps), it corrects quotes too.

It can't correct some copies, and leaves the clipboard alone then:

- from apps like Notes and Mail, a copy with an image, a footnote, or a comment in it
- from Notes, a copy with both a list and a table
- a copy in a format it doesn't know

## Microsoft Teams

If you paste over a selected message that has a link, Teams can stretch the link over the text
before it. This happens without proofd, too. To avoid it, cut the message instead of pasting
over it:

1. Select the message, hold <kbd>Command</kbd>, and press <kbd>C</kbd>, then <kbd>X</kbd>.
2. Check the changes in the card.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to paste the corrected message, or
   <kbd>Command</kbd> <kbd>Z</kbd> to get the original back.

When you paste, Teams also drops mentions of people who aren't in the chat. Add those again.

## Change the model

Put the lines for your model in `~/.config/proofd/config.toml`, in place of the ones there. The
README [compares the models](../README.md#models).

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

Avoid models that reason, like Gemma 4: they can take longer than the 25 seconds
proofd waits by default.

### A hosted service

Any service with an OpenAI-compatible API works:

```toml
provider = "openai-compat"
base_url = "https://api.example.com/v1"
model = "model-name"
api_key = "your-key"
```

The key is stored as plain text, so let only your account read the file:

```sh
chmod 600 ~/.config/proofd/config.toml
```

Use an `https://` address, because `http://` sends the key and your text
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

## Troubleshooting

When something fails, a badge by the pointer shows a short reason, and your clipboard keeps the
text you copied. The details are in `~/Library/Logs/proofd-service.log`.

| Badge                      | What to try                                                                                     |
| -------------------------- | ----------------------------------------------------------------------------------------------- |
| Check proofd config        | Check the log for the setting to fix.                                                           |
| Can't reach provider       | Start the local server, or check `base_url` in the config.                                      |
| Can't start provider       | Set `provider_bin` in the config to the full path of the CLI.                                   |
| Provider error             | Check the log, e.g. for an expired login or wrong `base_url`.                                   |
| Timed out                  | Copy less text, or use a faster model.                                                          |
| Unsupported format         | Paste into a plain-text editor and copy from there. This loses formatting.                      |
| Can't read clipboard       | Allow proofd to read the clipboard in System Settings › Privacy & Security.                     |
| Clipboard changed          | Copy the text again. Something else was copied while proofd ran.                                |
| Text too long              | Copy less text, or raise `max_input_chars` in the config.                                       |
| Contains an image or emoji | Copy the text without it.                                                                       |
| Contains a password        | Nothing. A password manager marked the text, so proofd didn't read it.                          |
| Unexpected reply           | Try again. The reply wasn't a revision of your text, or changed a link, a mention, or an emoji. |
| Reply altered code         | Copy the text around the code or address the model changed.                                     |

**macOS blocks the app.** It isn't notarized, so macOS blocks a copy downloaded in
a browser. Use the installer instead.

**Some text turned into Helvetica Neue.** When the text you copied mixes styles, that's
the name macOS gives the system font as it passes text between apps.

## How it works

proofd is two programs in one app:

- **The host**, in Objective-C, notices a double copy, reads the clipboard, shows the card,
  and restores the formatting.
- **The `proofd` command**, in Rust, takes plain text, asks the model, and checks the
  reply. It's the same command you can run in the terminal.

They run as separate processes, so `proofd` can hang or crash without taking the host
with it. The host stops it after 30 seconds, whatever the timeout in your settings.

### How it notices a double copy

macOS doesn't tell apps when something is copied, so the host starts at login and runs in
the background. While the display is on, it checks 20 times a second:

- how many times the clipboard has changed
- whether <kbd>Command</kbd> is down
- how many keys have been pressed and released, but not which ones

While the card is open, it also checks whether <kbd>Option</kbd> is down. All of this takes about
0.3% of one CPU core on an M1 Pro.

None of this needs Accessibility permission. The host reads what's on the clipboard only after a double
copy, and never reads a password that a password manager marked as one.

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

## Update

Run the [install command](../README.md#install) again. It keeps your settings.

## Uninstall

```sh
launchctl bootout gui/$(id -u)/io.github.pisetski.proofd
pkill proofd-service-host
rm -f ~/Library/LaunchAgents/io.github.pisetski.proofd.plist
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
```

This keeps your config in `~/.config/proofd`, the logs in
`~/Library/Logs/proofd-service.log*`, and llama.cpp with the model it downloaded.
