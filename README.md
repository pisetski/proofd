# proofd

proofd is a macOS app that corrects typos and grammar in the text you select. Press
<kbd>Command</kbd> <kbd>C</kbd> twice, check the changes, and press <kbd>Command</kbd>
<kbd>V</kbd> to paste the corrected text. It uses an AI model that runs on your Mac, or Claude
Code, Codex, or OpenCode.

![A message with four grammar mistakes is copied twice, corrected in a card by the pointer, and pasted back with its link and bold text](docs/demo.gif)

<sub>Real speed, with the default model on an M1 Pro.</sub>

- **Private by default.** The default model runs on your Mac, so your text stays there unless
  you choose a cloud model. proofd has no telemetry.
- **Made to correct errors only.** The model is told to keep your tone and wording.
- **Keeps your formatting,** along with links, mentions, and emoji.
- **Checks every reply.** proofd rejects a reply that changes a digit, drops a paragraph, or
  looks like a refusal or a rewrite.

## Install

You need macOS 13 or later. Run this command in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

The app isn't notarized, so Apple hasn't scanned it. Before you install it, you can read the
[installer](contrib/install.sh) and the list of [installed files](docs/guide.md#installed-files).
You can also build the app from source with Xcode Command Line Tools and
[Rust](https://rustup.rs) 1.88 or newer:

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Either way, the installer asks which model to use. If you already use Claude Code, Codex, or
OpenCode, choose it. It needs no other setup.

The default is Qwen3 4B, which runs on your Mac and needs a
[separate setup](docs/guide.md#set-up-a-local-model). It's a 2.5 GB download, uses about 4 GB of
memory, and has to be started again after a restart.

## Use

1. Select the text, hold <kbd>Command</kbd>, and press <kbd>C</kbd> twice.
2. Check the changes in the card by the pointer.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to paste the corrected text, or don't paste to keep
   the original.

Always check the changes. A model can miss an error or change the meaning, and proofd
can't catch a small change, like a dropped "not".

> [!NOTE]
> In Microsoft Teams, pasting over a message can sometimes break its links. The guide has
> [a workaround](docs/guide.md#microsoft-teams).

proofd works in the terminal, too, if `~/.local/bin` is on your `PATH`:

```sh
echo "helo world" | proofd
```

## Models

| Model                              | Your text goes to                                     | Time per sentence               |
| ---------------------------------- | ----------------------------------------------------- | ------------------------------- |
| Qwen3 4B in llama.cpp (default)    | Nowhere, stays on your Mac                            | 0.3 s                           |
| Claude Sonnet, through Claude Code | Anthropic                                             | 0.8 s                           |
| Any OpenCode model                 | OpenCode and its provider, or the provider you set up | 1.5 s more than the model takes |
| GPT-6-Luna, through Codex          | OpenAI                                                | 3 s                             |

[Median times](benchmark/timing-results.md) on an M1 Pro. The first use takes longer while a local
model loads.

You can [switch](docs/guide.md#change-the-model) at any time. proofd also works with
[LM Studio](docs/guide.md#lm-studio), [other local servers](docs/guide.md#another-local-model),
and [hosted services](docs/guide.md#a-hosted-service) that have an OpenAI-compatible API.

For Claude Code, Codex, and OpenCode, proofd runs the command-line tool you installed, under your
own account. It never signs in for you, and the provider's terms and usage limits apply.

## Privacy

- Your text goes only to the model you choose. proofd never switches to a cloud model
  by itself.
- It has no telemetry, and it turns off telemetry in Claude Code and Codex.
- It doesn't need Accessibility permission.
- It reads your clipboard only after you copy twice, including by accident. It doesn't read text
  that a password manager marked as a password.
- To [detect a double copy](docs/guide.md#how-it-detects-a-double-copy), it runs in the
  background, checks whether <kbd>Command</kbd> is down, and counts key presses. It doesn't
  read which other keys you press.
- It keeps no history, only a log of errors. An error from the model's provider can quote
  your text.
- It turns off the model's tools to keep instructions in copied text from running commands.
- If you use [LM Studio](docs/guide.md#lm-studio), it can save your text in its own logs.

## Supported apps

| App                           | Status        | Notes                                            |
| ----------------------------- | ------------- | ------------------------------------------------ |
| Mail, Notes, Safari, TextEdit | Works         |                                                  |
| Slack                         | Works         | In its app and in browsers like Chrome           |
| Microsoft Teams               | Works         | Links [can break](docs/guide.md#microsoft-teams) |
| Slack in Safari or Firefox    | Not supported |                                                  |
| Excel, Google Docs, VS Code   | Not supported | proofd shows an error and keeps your copy        |
| Word                          | Not tested    |                                                  |

Tested on macOS 13, 15, and 26, not yet on 27. If you've tried another app,
[open an issue](https://github.com/pisetski/proofd/issues) so it can be added here.

## Limitations

- proofd can't correct [some content](docs/guide.md#what-proofd-doesnt-correct), such as part of a
  note that includes an image. It shows an error and doesn't change the clipboard.
- By default, proofd corrects up to 4,000 characters at a time and stops after 25 seconds.
  Qwen3 4B takes [about 24 seconds](benchmark/timing-results.md) for that much text on an M1 Pro,
  so select less text, especially on a slower Mac.
- Only English has been benchmarked. Results in other languages depend on the model.
- DeepL's Mac app uses the same shortcut. If you have both, change it in DeepL's settings.

## Alternatives

- **[Grammarly](https://www.grammarly.com)** checks as you type and runs a model on your Mac
  for part of it, but it needs an internet connection and Accessibility permission.
- **Apple Intelligence** checks grammar as you type, but needs Apple silicon and a supported
  language, and doesn't let you choose the model or prompt.
- **[Refine](https://refine.sh)** also checks grammar with a local model. It isn't open source
  and relies on Accessibility.
- **[Harper](https://writewithharper.com) and [LanguageTool](https://languagetool.org)** don't
  need an LLM, but miss more errors that need context, like "She entered to the room". In a
  [small benchmark](benchmark/texts-results.md), Qwen3 4B fixed 28 of 32 errors, LanguageTool's
  free online version 20, and Harper 13. An LLM wrote the texts, which may favor proofd.
- **A Shortcut or an Automator action** that asks a model is easy to make, but it can lose
  formatting and doesn't check the reply.

## Documentation

See the [guide](docs/guide.md) for settings, troubleshooting, updating, and uninstalling.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[GPL-3.0-only](LICENSE)
