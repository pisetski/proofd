# proofd

Select text in a macOS app and press <kbd>Command</kbd> <kbd>C</kbd> twice. proofd fixes the
typos and grammar, shows what changed, and <kbd>Command</kbd> <kbd>V</kbd> pastes the result.
It uses a local model, Claude Code, Codex, or OpenCode.

![Text copied twice, checked in a card that shows the changes, and pasted back corrected](docs/demo.gif)

- **Made to fix errors only.** Your tone, language, and Markdown should stay as they are.
- **Checks every reply.** proofd rejects one that changes a digit or drops a paragraph, and
  most refusals and rewrites.
- **Runs locally by default.** Your text stays on your Mac unless you choose a cloud
  model.
- **Keeps links, mentions, and emoji** in Slack and Teams, and bold, italics, and links in
  apps like Mail, Notes, and Safari.

## Install

You need macOS 13 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

The downloaded app isn't notarized. You can also build it from source with Xcode Command
Line Tools and [Rust](https://rustup.rs) 1.88 or newer:

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

Both run the [installer](contrib/install.sh), which asks which model to use. The default
is Qwen3 4B, a local model that runs in [llama.cpp](https://github.com/ggml-org/llama.cpp).
[Set it up](docs/guide.md#set-up-a-local-model) before the first use.

## Use

1. Select the text, hold <kbd>Command</kbd>, and press <kbd>C</kbd> twice. In Teams, press
   <kbd>C</kbd>, then <kbd>X</kbd>.
2. Check the changes in the card by the pointer.
3. Press <kbd>Command</kbd> <kbd>V</kbd> to paste the corrected text.

To keep the original, don't paste. The [guide](docs/guide.md#proofread-the-clipboard) has
the details, and a shortcut for text you already copied.

Always check the changes. A model can miss an error or change the meaning, and proofd
can't catch a small change, like a dropped "not".

proofd works in the terminal, too:

```sh
echo "helo world" | proofd
```

## Models

| Model                              | Your text goes to          | Time per sentence  |
| ---------------------------------- | -------------------------- | ------------------ |
| Qwen3 4B in llama.cpp (default)    | Nowhere, stays on your Mac | 0.4 s              |
| Claude Sonnet, through Claude Code | Anthropic                  | 1 s                |
| Any OpenCode model                 | That model's provider      | 2 s plus the model |
| GPT-6-Luna, through Codex          | OpenAI                     | 3 s                |

Measured on an M1 Pro. The first use takes longer while a local model loads.

You can [switch models](docs/guide.md#change-the-model) at any time. proofd also works with
[LM Studio](docs/guide.md#lm-studio), [other local servers](docs/guide.md#another-local-model),
and [hosted services](docs/guide.md#an-api-key) that have an OpenAI-compatible API.

For Claude Code, Codex, and OpenCode, proofd runs the CLI you installed, under your own
account. It never signs in for you, and the provider's terms and usage limits apply.

## Privacy

- Your text goes only to the model you choose. proofd never switches to a cloud model
  by itself.
- It has no telemetry and needs no Accessibility permission.
- It reads your clipboard only after you copy twice or choose **Services › Proofread
  Clipboard**. To [notice a double copy](docs/guide.md#how-it-notices-a-double-copy), it runs
  in the background and counts key presses, but it can't see which keys they are.
- It keeps no history, only a log of errors. An error from the model's provider can quote
  your text.
- LM Studio, if you use it, can save your text in its own logs.
- The model gets no tools, so copied text can't make it run commands.

## Limitations

- proofd can't edit some copies, like part of a note with an image in it. It leaves the
  clipboard alone then. It hasn't been tested in Excel or Word.
- A text can have up to 4,000 characters. Qwen3 4B needs about 21 seconds for that on an
  M1 Pro, and proofd stops at 25. On a slower Mac, use less text. With a faster model, you
  can [raise the limit](docs/guide.md#change-the-settings).
- Codex adds your global `AGENTS.md` to each request, and
  [has no setting to stop it](https://github.com/openai/codex/issues/63339).

## Alternatives

- **[Harper](https://writewithharper.com) and [LanguageTool](https://languagetool.org)** are
  faster and can run offline, but miss more errors that need context, like "She entered to
  the room". See the benchmarks on
  [longer texts](benchmark/texts-results.md) and [single sentences](benchmark/results.md).
- **Apple's Writing Tools** need Apple silicon and a supported language and region, and
  don't let you choose the model or prompt.
- **An Automator Quick Action** loses formatting and pastes whatever the model says,
  even a refusal.

## Documentation

See the [guide](docs/guide.md) for settings, troubleshooting, and uninstalling.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[GPL-3.0-only](LICENSE)
