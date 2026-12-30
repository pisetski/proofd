# proofd

Select text in a macOS app and press <kbd>Command</kbd> <kbd>C</kbd> twice. proofd fixes the
typos and grammar, shows what changed, and <kbd>Command</kbd> <kbd>V</kbd> pastes the result.
It uses a local model, Claude Code, Codex, or OpenCode.

![A message with four grammar mistakes is copied twice, corrected in a card by the pointer, and pasted back with its link and bold text](docs/demo.gif)

<sub>Real speed, with the default model on an M1 Pro.</sub>

- **Private by default.** A local model does the work, so your text stays on your Mac unless
  you choose a cloud model. proofd has no telemetry.
- **Made to fix errors only.** The model is told to keep your tone and wording.
- **Keeps your formatting,** along with links, mentions, and emoji.
- **Checks every reply.** If the model changes a digit or drops a paragraph, proofd rejects the
  reply, and also one that looks like a refusal or a rewrite.

## Install

You need macOS 13 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

The app isn't notarized, so Apple hasn't scanned it. You can read the
[installer](contrib/install.sh) first, or build the app from source with Xcode Command Line
Tools and [Rust](https://rustup.rs) 1.88 or newer:

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Both ask which model to use. If you already use Claude Code, Codex, or OpenCode, choose it and
you're ready.

The default is Qwen3 4B, which runs on your Mac. Before the first use, and again after a
restart, [start it in llama.cpp](docs/guide.md#set-up-a-local-model). It's a 2.5 GB download
and uses about 4 GB of memory.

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

| Model                              | Your text goes to                          | Time per sentence             |
| ---------------------------------- | ------------------------------------------ | ----------------------------- |
| Qwen3 4B in llama.cpp (default)    | Nowhere, stays on your Mac                 | 0.4 s                         |
| Claude Sonnet, through Claude Code | Anthropic                                  | 1 s                           |
| Any OpenCode model                 | OpenCode, or the provider you set up in it | 2 s more than the model takes |
| GPT-6-Luna, through Codex          | OpenAI                                     | 3 s                           |

Approximate times on an M1 Pro. The first use takes longer while a local model loads.

You can [switch](docs/guide.md#change-the-model) at any time. proofd also works with
[LM Studio](docs/guide.md#lm-studio), [other local servers](docs/guide.md#another-local-model),
and [hosted services](docs/guide.md#a-hosted-service) that have an OpenAI-compatible API.

For Claude Code, Codex, and OpenCode, proofd runs the CLI you installed, under your own
account. It never signs in for you, and the provider's terms and usage limits apply.

## Privacy

- Your text goes only to the model you choose. proofd never switches to a cloud model
  by itself.
- It has no telemetry, turns it off in Claude Code and Codex, and needs no Accessibility
  permission.
- It reads your clipboard only after you copy twice, even if that was by accident. It skips
  passwords that a password manager marked as such.
- To [notice a double copy](docs/guide.md#how-it-notices-a-double-copy), it runs in the
  background, checks whether <kbd>Command</kbd> is down, and counts key presses. It doesn't
  read which other keys you press.
- It keeps no history, only a log of errors. An error from the model's provider can quote
  your text.
- It turns off the model's tools, so copied text shouldn't be able to run commands.
- If you use [LM Studio](docs/guide.md#lm-studio), it can save your text in its own logs.

## Supported apps

| App                               | Status        | Notes                                            |
| --------------------------------- | ------------- | ------------------------------------------------ |
| Mail, Notes, Safari, TextEdit     | Works         |                                                  |
| Slack                             | Works         | In its app and in browsers like Chrome           |
| Microsoft Teams                   | Works         | Links [can break](docs/guide.md#microsoft-teams) |
| Slack in Safari or Firefox        | Not supported |                                                  |
| Excel, Google Docs, VS Code, Word | Not tested    |                                                  |

Tested on macOS 13, 15, and 26, not yet on 27. If you've tried another app,
[open an issue](https://github.com/pisetski/proofd/issues) so it can be added here.

## Limitations

- [Some copies](docs/guide.md#what-it-leaves-alone) can't be corrected, like part of a note with
  an image in it. proofd says so and leaves the clipboard alone.
- A text can have up to 4,000 characters. That takes Qwen3 4B about 21 seconds on an M1 Pro,
  and proofd stops at 25, so use less text on a slower Mac.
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
