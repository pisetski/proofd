# proofd

Fix typos and grammar in place, in any macOS app with a Services menu.

![Selected text corrected in place](docs/demo.gif)

- **Fixes errors only.** Your tone, language, and Markdown stay as they are.
- **Keeps formatting.** Bold, italics, and links survive in most apps.
- **Checks every reply.** Anything but a revision of your text is never pasted.
- **Needs no new account.** It uses Claude Code, opencode, or a local model.

## Install

You need macOS 14 or later, and the `claude` or `opencode` CLI or a
[local model](docs/guide.md#use-a-local-model).

1. Run the [installer](contrib/install.sh):

   ```sh
   curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
   ```

2. Open **System Settings › Keyboard › Keyboard Shortcuts › Services › Text** and
   turn on **Proofread Selection**.

3. Give it a shortcut your apps don't already use, like
   <kbd>Control</kbd> <kbd>Shift</kbd> <kbd>,</kbd>

You can also [build it from source](docs/guide.md#build-from-source).

## Use

Select text and press your shortcut, or right-click and choose **Services ›
Proofread Selection**. A badge by the cursor shows when it's done.

Read the result: a model can miss an error or invent one. In most apps,
<kbd>Command</kbd> <kbd>Z</kbd> undoes the change.

It works in the terminal, too:

```sh
echo "helo world" | proofd
```

## Limitations

- Apps without a Services menu, including many Electron apps, can't use proofd.
- Chrome, Edge, Microsoft Teams, and other Chromium-based apps lose the
  selection's bold, italics, and links.
- With nothing selected, some apps, like Firefox, send the whole field.

## Models

| Model              | Your text goes to          | Time per sentence  |
| ------------------ | -------------------------- | ------------------ |
| Claude (default)   | Anthropic                  | 1 s                |
| Any opencode model | That model's provider      | 2 s plus the model |
| Local model        | Nowhere, stays on your Mac | 0.5 s              |

Measured on an M1 Pro with Claude Sonnet and Qwen3 4B. The guide explains how to
[choose a model](docs/guide.md#choose-a-model).

## Privacy

- Your text goes only to the model you choose, under its provider's policy.
- proofd has no telemetry, never touches your clipboard, and needs no
  Accessibility permission.
- It saves nothing but a log of the text's length and any provider errors.
- The model gets no tools, so selected text can't make it run commands.

## Why not something else?

- **Harper, LanguageTool, or the macOS spellchecker** are faster and run offline,
  but miss errors that need context, like "their" for "they're".
- **Apple's Writing Tools** need Apple silicon and a supported language and region.
  proofd runs on any Mac with macOS 14, with a model and prompt you choose.
- **An Automator Quick Action** loses formatting and pastes whatever the model
  says, even a refusal.

## More

The [guide](docs/guide.md) covers models, settings, troubleshooting, and
uninstalling. proofd is licensed under [GPL-3.0-only](LICENSE).
