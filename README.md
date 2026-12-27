# proofd

Select text in a macOS app, press a shortcut, and proofd fixes the typos and grammar in
place. It uses a local model, Claude Code, Codex, or OpenCode.

![Selected text corrected in place](docs/demo.gif)

- **Made to fix errors only.** Your tone, language, and Markdown should stay as they are.
- **Checks every reply.** proofd never pastes one that changes a digit or drops a
  paragraph, and it rejects most refusals and rewrites.
- **Runs locally by default.** Your text stays on your Mac unless you choose a cloud
  model.
- **Keeps bold, italics, and links** in apps that share them, like Mail, Notes, and
  Safari.

## Install

You need macOS 13 or later.

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

The [installer](contrib/install.sh) asks which model to use. The default is a local model
in [LM Studio](https://lmstudio.ai), and Qwen3 4B is recommended.
[Set it up](docs/guide.md#set-up-a-local-model) before the first use.

The app isn't notarized. macOS opens it without a Gatekeeper check because `curl`
doesn't quarantine downloads. You can also
[build it from source](docs/guide.md#build-from-source).

## Use

Select text and press <kbd>Control</kbd> <kbd>Shift</kbd> <kbd>,</kbd>, or right-click
and choose **Services › Proofread Selection**. A badge by the cursor shows when it's
done. Apps that were open during the install need a restart first.

Always read the result. A model can miss an error or change the meaning, and proofd
can't catch a small change, like a dropped "not". In most apps, <kbd>Command</kbd>
<kbd>Z</kbd> undoes it.

To change the shortcut, go to **System Settings › Keyboard › Keyboard Shortcuts ›
Services › Text**.

proofd works in the terminal, too:

```sh
echo "helo world" | proofd
```

## Models

| Model                              | Your text goes to          | Time per sentence  |
| ---------------------------------- | -------------------------- | ------------------ |
| Qwen3 4B in LM Studio (default)    | Nowhere, stays on your Mac | 0.5 s              |
| Claude Sonnet, through Claude Code | Anthropic                  | 1 s                |
| Any OpenCode model                 | That model's provider      | 2 s plus the model |
| GPT-6-Luna, through Codex          | OpenAI                     | 3 s                |

Measured on an M1 Pro. The first use takes longer while a local model loads.

You can [switch models](docs/guide.md#change-the-model) at any time, or use
[llama.cpp, another local server](docs/guide.md#another-local-model), or a
[hosted service](docs/guide.md#an-api-key) with an OpenAI-compatible API.

## Privacy

- Your text goes only to the model you choose. proofd never switches to a cloud model
  by itself.
- It has no telemetry, never touches your clipboard, and needs no Accessibility
  permission.
- It keeps no history, only a log of errors.
- The model gets no tools, so selected text can't make it run commands.

## Limitations

- proofd works only in apps that support the macOS Services menu.
- Chrome, Edge, Slack, Teams, and other Chromium-based apps share only plain text, and
  so does Firefox. Links and mixed styles are lost there.
- Long selections can time out with a local model. On an M1 Pro, Qwen3 4B needs about
  22 seconds for 5,000 characters, and proofd stops at 25.
- Codex adds your global `AGENTS.md` to each request, and
  [has no setting to stop it](https://github.com/openai/codex/issues/63339).
- If nothing is selected, some apps, like Firefox, send the whole field.

## Alternatives

- **Harper and LanguageTool** are faster and can run offline, but miss more errors that
  need context, like "She entered to the room". See the benchmarks on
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
