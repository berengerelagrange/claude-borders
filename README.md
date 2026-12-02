# claude-borders

A small macOS companion for people who juggle many conversations in the **Claude desktop app**.

- **Per-conversation border colors**: each Claude window gets its own stable color around it, drawn by [JankyBorders](https://github.com/FelixKratz/JankyBorders). Other apps get a neutral gray border.
- **Window palette**: when Claude is frontmost, a slim palette on the right edge of the screen lists every open Claude window. Click a row to bring that conversation to the front (minimized windows are restored). The palette can be collapsed into a thin tab.
- **Conversation status**: each row shows what the conversation is doing:
  - ⏳ Claude is working (writing, running a tool, sub-agents in progress)
  - ❓ Claude is waiting for your answer (quick-reply buttons or a choice card)
  - 🔵 Claude finished while you were looking at something else (cleared when you open it)

> Unofficial project, not affiliated with or endorsed by Anthropic. It only reads what macOS exposes through its accessibility API and does not modify the Claude app.

## Requirements

- macOS 14 or later
- [Homebrew](https://brew.sh)
- [JankyBorders](https://github.com/FelixKratz/JankyBorders)
- Xcode Command Line Tools (`xcode-select --install`) to compile the Swift source

## Installation

```bash
# 1. JankyBorders
brew tap FelixKratz/formulae
brew install borders          # recent Homebrew versions may ask you to run: brew trust --formula felixkratz/formulae/borders
brew services start borders

# 2. claude-borders
git clone https://github.com/berengerelagrange/claude-borders.git
cd claude-borders
./install.sh
```

Then give it the accessibility permission, which it needs to read window titles and statuses:

1. Open **System Settings > Privacy & Security > Accessibility** (called **Device Control and Data Access** on recent macOS versions).
2. Click **+**, press **Cmd+Shift+G**, paste `~/.local/bin/claude-borders`, click **Open**.
3. Make sure the switch is on.

claude-borders runs as a LaunchAgent and starts automatically at login. Logs are in `~/Library/Logs/claude-borders.log`.

> **Every rebuild needs a new permission.** The binary is ad-hoc signed, so macOS treats each compiled version as a new app. After re-running `install.sh`, remove the old `claude-borders` entry from the list and add it again.

## Configuration

Both files are reloaded automatically, no restart needed.

### Forced colors: `~/.config/borders/claude-colors.conf`

By default every conversation gets a color picked from a 12-color palette based on its title. To force a color, add a line with a keyword found in the window title:

```
Weekly report = 0xff22c55e
Migration = 0xff3b82f6
```

Colors use JankyBorders' `0xAARRGGBB` format.

### Status rules: `~/.config/borders/claude-status.conf`

Created on first launch. The status is detected by looking for patterns in the labels of buttons and other UI elements at the end of each conversation (the text of the messages is ignored):

```
run = Arrêter la réponse
run = en cours d
ask = Ignorer
...
```

The default patterns were verified with the **French** UI of the Claude desktop app. English patterns are included as best guesses. If statuses do not show up with your language, look at the button labels of a busy or waiting conversation and add them here. Issues and pull requests with verified labels are very welcome.

You can also tweak the JankyBorders look (width, style) in `~/.config/borders/bordersrc`. claude-borders only changes `active_color` at runtime.

## How it works

- Every 0.4 s it checks the frontmost app. When it is Claude, it reads the focused window title, picks the matching color and calls `borders active_color=...`, which updates the running JankyBorders instance.
- About every 1.6 s, on a background queue, it scans the accessibility tree of each Claude window (only the last two messages and the surrounding controls) to compute the statuses. It turns on the app's `AXManualAccessibility` attribute so that the web content is exposed.
- The palette is a non-activating floating panel, so clicking it does not steal focus from Claude.

## Limitations

- macOS only lists the windows of the current Space, so conversations on another desktop do not appear in the palette.
- JankyBorders has a single active color, so only the focused window shows its conversation color. Inactive windows have no border.
- Status detection depends on the Claude app's UI labels and may need new patterns after an app update.
- Exposing the app's accessibility tree may make the Claude app slightly heavier with many long conversations open.

## Uninstall

```bash
./uninstall.sh
```

## Credits

- Window borders are drawn by [JankyBorders](https://github.com/FelixKratz/JankyBorders) by Felix Kratz (GPL-3.0). claude-borders does not include any JankyBorders code; it only runs the `borders` command.
- Built with the help of Claude.

## License

[MIT](LICENSE)
