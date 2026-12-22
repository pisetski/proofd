# proofd

Fix typos and grammar in place, in any macOS app with a Services menu.

![Selected text corrected in place](docs/demo.gif)

proofd uses the `claude` or `opencode` CLI you already have, or a local model, so
you need no new account or API key.

- **Fixes errors only.** Your tone, language, and Markdown stay as they are.
- **Keeps formatting.** Bold, italics, and links survive in
  [most apps](#limitations).
- **Checks every reply.** If the model returns anything but a revision of your
  text, proofd leaves the original in place.
- **Sends your text only to the provider you choose,** or nowhere with a local
  model. No telemetry, clipboard access, or Accessibility permission.

## Install

You need macOS 14 or later, and `claude`, `opencode`, or a
[local model server](#use-a-local-model).

1. Run the [installer](contrib/install.sh):

   ```sh
   curl -fsSL https://raw.githubusercontent.com/pisetski/proofd/main/contrib/install.sh | bash
   ```

2. In System Settings › Keyboard › Keyboard Shortcuts › Services › Text, enable
   **Proofread Selection**.
3. Assign it a shortcut your apps don't already use, like ⌃⇧,.

The installer puts `proofd.app` in `~/Applications` and links the `proofd`
command into `~/.local/bin`. Don't download the app in a browser: it isn't
notarized, so macOS would block it.

### Build from source

With Xcode Command Line Tools and [Rust](https://rustup.rs) 1.88 or newer, run
this instead of step 1:

```sh
git clone https://github.com/pisetski/proofd && cd proofd
make install
```

## Use

Select text, then press your shortcut or right-click › Services › Proofread
Selection. A badge by the cursor shows when it's done, or that there was nothing
to fix.

Read the result, since a model can miss an error or invent one. In most apps, ⌘Z
undoes the change.

proofd also works in the terminal:

```sh
echo "helo world" | proofd
```

### Limitations

- Apps without a Services menu, including many Electron apps, can't use proofd.
- Chromium-based apps, like Chrome, Edge, and Microsoft Teams, exchange only
  plain text with services, so the selection loses its bold, italics, and links.
- With nothing selected, some apps, like Firefox, send the whole field.
- When a selection mixes styles, text in the system font comes back as Helvetica
  Neue.

## Privacy

Your selection goes to the provider you choose, under that provider's policy, and
nowhere else. With a local model, it never leaves your Mac.

- Its log records the text's length and any error the provider reports. `claude`
  keeps no session, and proofd deletes the one `opencode` keeps.
- The model gets no tools, so selected text can't make it run commands.

## Providers

| Provider        | Your text goes to          | Time per sentence   |
| --------------- | -------------------------- | ------------------- |
| `claude`        | Anthropic                  | 1 s with Sonnet     |
| `opencode`      | The provider of your model | 2 s plus the model  |
| `openai-compat` | The server at `base_url`   | 0.5 s with Qwen3 4B |

Measured on an M1 Pro, after the first run.

proofd uses `claude` with Sonnet by default. If only `opencode` is installed, it
uses DeepSeek V4.1 Flash Free, which is free for a limited time, up to a usage
limit, and whose provider
[keeps no data and doesn't train on it](https://opencode.ai/docs/zen/#privacy).
When you reach the limit, set `model` to another one from `opencode models`.

### Use a local model

Start the server in [LM Studio](https://lmstudio.ai), then create
`~/.config/proofd/config.toml`:

```toml
provider = "openai-compat"
base_url = "http://localhost:1234/v1"
model = "qwen/qwen3-4b-2507"
```

Avoid models that reason, like Gemma 4: they can take longer than the 30 seconds
the Services menu allows.

## Configure

To change the provider, model, timeout, or input limit, edit
`~/.config/proofd/config.toml`. [`config.example.toml`](config.example.toml)
describes every setting.

To change what counts as an error, copy
[`prompts/proofread.md`](prompts/proofread.md) to
`~/.config/proofd/proofread.md` and edit it. proofd still rejects a reply that
translates the text, cuts much of it, or changes its paragraphs.

## Troubleshooting

The badge shows a short reason. The details are in
`~/Library/Logs/proofd-service.log`.

| Reason               | What to try                                                   |
| -------------------- | ------------------------------------------------------------- |
| Can't start provider | Set `provider_bin` in the config to the full path of the CLI. |
| Provider error       | Check the log for the cause, such as an expired login.        |
| Timed out            | Select less text, or use a faster model.                      |
| Unexpected reply     | Try again. The model's reply wasn't a revision of your text.  |

## Alternatives

- **Harper, LanguageTool, and the macOS spellchecker** are faster and run
  offline, but miss errors that need context, like "their" for "they're".
- **Apple's Writing Tools** need Apple Intelligence, which runs only on Apple
  silicon and in supported languages and regions. proofd runs on any Mac with
  macOS 14, with a model and prompt you choose.
- **An Automator Quick Action** that calls `claude -p` loses formatting and pastes
  whatever the model says, even a refusal.

## Uninstall

```sh
pkill proofd-service-host
rm -rf ~/Applications/proofd.app ~/.local/bin/proofd ~/Library/Caches/proofd
/System/Library/CoreServices/pbs -update
```

This keeps your config in `~/.config/proofd` and the logs in
`~/Library/Logs/proofd-service.log*`.

## License

[GPL-3.0-only](LICENSE)
