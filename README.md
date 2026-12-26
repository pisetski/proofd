# proofd

Fix typos and grammar in place, in any macOS app with a Services menu.

![Selected text corrected in place](docs/demo.gif)

- **Fixes errors only.** Your tone, language, and Markdown stay as they are.
- **Checks every reply.** It never pastes one that changes a digit or drops a
  paragraph, and it blocks most refusals and comments.
- **Can run fully offline.** Use a local model, or Claude Code or opencode if you
  already have them.
- **Keeps bold, italics, and links** in apps that share them, like Mail, Notes, and
  Safari.

## Install

You need macOS 14 or later and one of these:

- **Claude Code**: the default. proofd uses Claude Sonnet through the `claude` CLI.
- **opencode**: used if `claude` isn't installed.
- **A local model**: used once you [set it up](#use-a-local-model).

Run the [installer](contrib/install.sh):

```sh
curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
```

The installer turns on **Proofread Selection** with the shortcut <kbd>Control</kbd>
<kbd>Shift</kbd> <kbd>,</kbd>. Restart any open apps to use it there.

To change the shortcut, go to **System Settings › Keyboard › Keyboard Shortcuts ›
Services › Text**.

The app isn't notarized. macOS runs it without a Gatekeeper check because `curl`
doesn't quarantine downloads. If you'd rather not trust a prebuilt app,
[build it from source](docs/guide.md#build-from-source).

## Use

Select text and press your shortcut, or right-click and choose **Services ›
Proofread Selection**. A badge by the cursor shows when it's done.

Your text goes to [the model you choose](#choose-a-model), Claude Sonnet by default.

Always read the result. A model can miss an error, invent one, or change the meaning.
proofd can't catch a small change, like a dropped "not". In most apps,
<kbd>Command</kbd> <kbd>Z</kbd> undoes the change.

proofd works in the terminal, too:

```sh
echo "helo world" | proofd
```

## Limitations

- Apps without a Services menu can't use proofd.
- Links and mixed styles are lost in Firefox and Chromium-based apps, like Chrome,
  Edge, Slack, and Microsoft Teams. These apps give proofd only plain text.
- If nothing is selected, some apps, like Firefox, send the whole field.

## Choose a model

proofd uses Claude Sonnet by default. If only `opencode` is installed, it uses that
instead.

| Model              | Your text goes to          | Time per sentence  |
| ------------------ | -------------------------- | ------------------ |
| Local model        | Nowhere, stays on your Mac | 0.5 s              |
| Claude (default)   | Anthropic                  | 1 s                |
| Any opencode model | That model's provider      | 2 s plus the model |

Measured on an M1 Pro with Claude Sonnet and Qwen3 4B.

To choose another model, create `~/.config/proofd/config.toml`. For example, this
switches to Claude Opus:

```toml
provider = "claude"
model = "opus"
```

For opencode models, see [Use opencode](docs/guide.md#use-opencode) in the guide.

### Use a local model

Start the server in [LM Studio](https://lmstudio.ai), then put its address in
`~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
```

proofd sends no API key, so use a server on your Mac, not a hosted API.

Avoid models that reason, like Gemma 4. They can take longer than the 30 seconds
the Services menu allows.

## Privacy

- Your text goes only to the model you choose, under its provider's policy.
- proofd has no telemetry, never touches your clipboard, and needs no
  Accessibility permission.
- It saves nothing but a log of the text's length and any provider errors.
- The model gets no tools, so selected text can't make it run commands.

## Why not something else?

- **Harper and LanguageTool** are faster and can run offline. They miss more errors
  that need context, like "She entered to the room". See
  [the comparison](benchmark/results.md).
- **Apple's Writing Tools** need Apple silicon and a supported language and region.
  proofd runs on any Mac with macOS 14 or later, and you choose the model and prompt.
- **An Automator Quick Action** loses formatting and pastes whatever the model
  says, even a refusal.

## More

The [guide](docs/guide.md) covers opencode, settings, the prompt, troubleshooting, and
uninstalling.

proofd is licensed under [GPL-3.0-only](LICENSE).
