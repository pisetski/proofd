# proofd guide

To install proofd, see the [README](../README.md#install).

- [Set up a local model](#set-up-a-local-model)
- [Proofread text](#proofread-text)
- [Microsoft Teams](#microsoft-teams)
- [Change the model](#change-the-model)
- [Change the settings](#change-the-settings)
- [Change the prompt](#change-the-prompt)
- [Troubleshooting](#troubleshooting)
- [Update](#update)
- [Uninstall](#uninstall)
- [Installed files](#installed-files)
- [How it works](#how-it-works)

## Set up a local model

Skip this if you chose Claude Code, Codex, or OpenCode during the install.

Install [Homebrew](https://brew.sh) if you don't have it. Then run these commands in Terminal to
install [llama.cpp](https://github.com/ggml-org/llama.cpp), which runs the model, and start its
server with Qwen3 4B. The first start downloads the model (2.5 GB).

```sh
brew install llama.cpp
llama-server -hf unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M -c 8192 -np 1 --cache-ram 0 --port 9931 --cors-origins localhost
```

Keep the Terminal window open while you use proofd, because closing it stops the server. After a
restart, run the `llama-server` command again. To have a server start at login, use
[LM Studio](#lm-studio) instead.

To switch to this model later, put this in `~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:9931/v1"
model = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"
```

The `llama-server` options do the following:

- `-c 8192` limits the context to 8,192 tokens, which takes about 1.2 GB of memory on top of the
  model. If you raise `max_input_chars` in the settings, raise it as well.
- `-np 1 --cache-ram 0` keeps only the last text in memory. Without them, the server can use several
  more gigabytes over time.
- `--cors-origins localhost` keeps websites from using the server.

You can also use [another local server](#another-local-model).

## Proofread text

1. Select the text, hold <kbd>Command</kbd>, and press <kbd>C</kbd> twice.
2. Check the changes in the card by the pointer. It shows the corrected text with each change
   underlined. Hold <kbd>Option</kbd> to see the original. For long text, the card shows only
   the parts around the changes, and how many changes didn't fit.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to replace the selected text.

To keep the original, don't paste. The corrected text stays on the clipboard until you copy
something else.

### What proofd doesn't correct

In Slack, Teams, and browsers like Chrome, proofd doesn't change links, mentions, emoji, images,
code, or quoted messages. In [other apps](../README.md#supported-apps), it corrects quotes too.

proofd can't correct the following content. It shows an error and doesn't change the clipboard:

- content from apps like Notes and Mail that includes an image, a footnote, or a comment
- content from Notes that includes both a list and a table
- content in a format that proofd doesn't recognize

## Microsoft Teams

If you paste over a selected message that has a link, Teams can extend the link to the text
before it. This also happens without proofd. To avoid it, cut the message instead of pasting
over it:

1. Select the message, hold <kbd>Command</kbd>, and press <kbd>C</kbd>, then <kbd>X</kbd>.
2. Check the changes in the card.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to paste the corrected message, or
   <kbd>Command</kbd> <kbd>Z</kbd> to get the original back.

When you paste, Teams also drops mentions of people who aren't in the chat. Add those again.

## Change the model

The README [compares the models](../README.md#models). To change yours, open the settings file
from Terminal:

```sh
open -t ~/.config/proofd/config.toml
```

Replace the lines there with the ones for your model, and save the file.

proofd runs in the background, so Claude Code, Codex, and OpenCode don't get variables set in
your shell profile, such as `HTTPS_PROXY`.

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

To start the server automatically after a restart, turn on the option to run it at login in
LM Studio's settings. LM Studio can save the full text of each request in `~/.lmstudio/server-logs`.

### Another local model

Any local server with an OpenAI-compatible API works. Set `base_url` to its address and
`model` to the model's name.

Avoid models that reason, like Gemma 4: they can take longer than the 25 seconds
proofd waits by default.

### A hosted service

proofd works with services that have an OpenAI-compatible API:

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

proofd connects directly and ignores proxy settings. It accepts only certificates from public
authorities, not ones that your company added to the keychain.

### Claude Code

```toml
provider = "claude"
model = "sonnet"
```

proofd ignores your Claude Code settings and MCP servers, and turns off its tools. Claude Code
doesn't save a session for these requests.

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
the timeout and the input limit. Put yours in `~/.config/proofd/config.toml`, which you can
[open from Terminal](#change-the-model). Changes apply the next time you proofread, without a
restart.

## Change the prompt

Copy [`prompts/proofread.md`](../prompts/proofread.md) to
`~/.config/proofd/proofread.md` and edit it.

The prompt can change what counts as an error, but it can't make proofd translate or rewrite
text, because [the reply check](#how-it-checks-a-reply) still applies.

## Troubleshooting

When something fails, a badge by the pointer shows a short reason, and your clipboard keeps the
text you copied. For the details, open the log from Terminal:

```sh
open ~/Library/Logs/proofd-service.log
```

In the messages, the provider is the program or service that runs the model.

| Badge                      | What to try                                                                                                                         |
| -------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| Check proofd config        | Check the log for the setting to fix.                                                                                               |
| Can't reach provider       | [Start the local model](#set-up-a-local-model) again, or check `base_url` in the config.                                            |
| Can't start provider       | Install Claude Code, Codex, or OpenCode, whichever you chose. If it's installed, set `provider_bin` in the config to its full path. |
| Provider error             | Sign in to Claude Code, Codex, or OpenCode again. If that doesn't help, check the log.                                              |
| Timed out                  | Copy less text, or use a faster model.                                                                                              |
| Unsupported format         | Paste into a plain-text editor and copy from there. This loses formatting.                                                          |
| Can't read clipboard       | Allow proofd to read the clipboard in System Settings › Privacy & Security.                                                         |
| Clipboard changed          | Copy the text again. Something else was copied while proofd ran.                                                                    |
| Text too long              | Copy less text, or raise `max_input_chars` in the config.                                                                           |
| Contains an image or emoji | Copy the text without it.                                                                                                           |
| Contains a password        | No action needed. A password manager marked the text as a password, so proofd didn't read it.                                       |
| Unexpected reply           | Try again. The model changed more than it should, such as a digit, a link, or an emoji.                                             |
| Reply altered code         | The model changed code, a link, or an email address. Copy the text before and after it separately.                                  |
| Empty response             | Try again, or use another model.                                                                                                    |
| No text copied             | Select some text and copy it again. The copied text was empty.                                                                      |
| Proofread failed           | Check the log.                                                                                                                      |
| Reinstall proofd           | Run the [install command](../README.md#install) again. Part of the app is missing or can't start.                                   |

**Nothing happens when you copy twice.** Keep <kbd>Command</kbd> down and press <kbd>C</kbd> twice
quickly. If that doesn't help, allow proofd in System Settings › General › Login Items, and run
the installer again.

**macOS blocks the app.** It isn't notarized, so macOS blocks a copy downloaded in
a browser. Use the installer instead.

**Some text changed to Helvetica Neue.** If the copied text mixes styles, macOS uses this name for
the system font when it passes text between apps.

## Update

proofd doesn't check for updates. To see your version, run `~/.local/bin/proofd --version`. To
update, run the [install command](../README.md#install) again. If you built proofd from source,
run `git pull` and `make install` instead. Both keep your settings.

## Uninstall

Run these commands in Terminal:

```sh
launchctl bootout gui/$(id -u)/io.github.pisetski.proofd
pkill proofd-service-host
rm -f ~/Library/LaunchAgents/io.github.pisetski.proofd.plist
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
```

This keeps llama.cpp and its model, your settings, including any API key, and the logs. To
delete the settings and logs too:

```sh
rm -rf ~/.config/proofd
rm -f ~/Library/Logs/proofd-service.log*
```

## Installed files

The installer needs no administrator rights. It downloads the latest release from GitHub, or
builds the app if you run `make install`. The app is signed ad hoc, without an Apple Developer
ID.

| Item                  | Location                                                 |
| --------------------- | -------------------------------------------------------- |
| App                   | `~/Applications/proofd.app`                              |
| Terminal command      | `~/.local/bin/proofd`, a link into the app               |
| Login agent           | `~/Library/LaunchAgents/io.github.pisetski.proofd.plist` |
| Settings, any API key | `~/.config/proofd/config.toml`                           |
| Your prompt, if any   | `~/.config/proofd/proofread.md`                          |
| Error log             | `~/Library/Logs/proofd-service.log`, and one older log   |
| Empty working folder  | `~/Library/Caches/proofd`, where the model's CLI runs    |

## How it works

proofd is two programs in one app:

- **The host**, in Objective-C, detects a double copy, reads the clipboard, shows the card,
  and restores the formatting.
- **The `proofd` command**, in Rust, takes plain text, asks the model, and checks the
  reply. It's the same command you can run in the terminal.

They run as separate processes, so the host keeps running if `proofd` hangs or crashes. The host
stops `proofd` after 30 seconds, even if the timeout in your settings is longer.

### How it detects a double copy

macOS doesn't tell apps when something is copied, so the host starts at login and runs in
the background. While the display is on, it checks 20 times a second:

- how many times the clipboard has changed
- whether <kbd>Command</kbd> is down
- how many keys have been pressed and released, but not which ones

While the card is open, it also checks whether <kbd>Option</kbd> is down. All of this takes about
0.3% of one CPU core on an M1 Pro.

None of this needs Accessibility permission. The host reads what's on the clipboard only after a
double copy, and never reads a password that a password manager marked as one.

### How it checks a reply

A model can refuse, add a comment, or rewrite the text. proofd accepts a reply only if:

- the digits and the number of paragraphs are the same
- no decimal point became a comma, or the reverse
- it has no more lines than the original, and no line was dropped
- at most 35% of the characters changed, ignoring case
- it's at most 10% shorter than the original
- code in backticks, fenced code blocks, email addresses, and `http://` or `https://`
  addresses are the same

The limits are looser for short text, because a few corrections can change much of it. Up to 20
characters may change if that's no more than about half of the text, and the reply may
always be up to 8 characters shorter.

The limits come from a few dozen examples, not a large dataset.

The check for code and addresses covers common Markdown, not every case. For example, it
skips blocks fenced with `~~~` that don't name a language.
