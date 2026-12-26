# proofd

Fix typos and grammar in place, in any macOS app with a Services menu.

![Selected text corrected in place](docs/demo.gif)

- **Fixes errors only.** Your tone, language, and Markdown stay as they are.
- **Checks every reply.** It never pastes one that changes a digit or drops a
  paragraph, and it blocks most refusals and comments.
- **Needs no new account.** It uses a local model, Claude Code, or opencode.
- **Keeps bold, italics, and links** in apps that share them, like Mail, Notes, and
  Safari.

## Install

You need macOS 14 or later, and a [local model](#use-a-local-model) or the `claude`
or `opencode` CLI.

Run the [installer](contrib/install.sh):

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

It turns on **Proofread Selection** with the shortcut <kbd>Control</kbd>
<kbd>Shift</kbd> <kbd>,</kbd>. Restart apps that were open to use it there. To change
the shortcut, go to **System Settings › Keyboard › Keyboard Shortcuts › Services ›
Text**.

The app isn't notarized. macOS runs it without a Gatekeeper check because `curl`
doesn't quarantine downloads. If you'd rather not trust a prebuilt app,
[build it from source](docs/guide.md#build-from-source).

## Use

Select text and press your shortcut, or right-click and choose **Services ›
Proofread Selection**. A badge by the cursor shows when it's done.

Read the result: a model can miss an error, invent one, or change the meaning, and
proofd can't catch a small change like a dropped "not". In most apps,
<kbd>Command</kbd> <kbd>Z</kbd> undoes the change.

It works in the terminal, too:

```sh
echo "helo world" | proofd
```

## Limitations

- Apps without a Services menu can't use proofd.
- In Firefox and Chromium-based apps, like Chrome, Edge, Slack, and Microsoft Teams,
  proofd gets only plain text, so the result loses links and mixed styles. For
  Chromium, keeping them would take Accessibility permission and your clipboard, and
  proofd uses neither.
- With nothing selected, some apps, like Firefox, send the whole field.

## Models

| Model              | Your text goes to          | Time per sentence  |
| ------------------ | -------------------------- | ------------------ |
| Local model        | Nowhere, stays on your Mac | 0.5 s              |
| Claude (default)   | Anthropic                  | 1 s                |
| Any opencode model | That model's provider      | 2 s plus the model |

Measured on an M1 Pro with Claude Sonnet and Qwen3 4B. The guide explains how to
[choose another model](docs/guide.md#choose-a-model).

### Use a local model

Start the server in [LM Studio](https://lmstudio.ai), then put its address in
`~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
```

proofd sends no API key, so use a server on your Mac, not a hosted API.

Avoid models that reason, like Gemma 4: they can take longer than the 30 seconds
the Services menu allows.

## Privacy

- Your text goes only to the model you choose, under its provider's policy.
- proofd has no telemetry, never touches your clipboard, and needs no
  Accessibility permission.
- It saves nothing but a log of the text's length and any provider errors.
- The model gets no tools, so selected text can't make it run commands.

## Why not something else?

- **Harper and LanguageTool** are faster and can run offline, but miss more errors
  that need context, like "She entered to the room". See
  [the comparison](benchmark/results.md).
- **Apple's Writing Tools** need Apple silicon and a supported language and region.
  proofd runs on any Mac with macOS 14, with a model and prompt you choose.
- **An Automator Quick Action** loses formatting and pastes whatever the model
  says, even a refusal.

## More

The [guide](docs/guide.md) covers models, settings, troubleshooting, and
uninstalling. proofd is licensed under [GPL-3.0-only](LICENSE).
