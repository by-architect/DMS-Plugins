# Translate

A keybind opens a window with the cursor already in its field. Type, and the
translation appears underneath as you write.

- Text in any language becomes Turkish.
- Turkish becomes English.

The language is detected, and both languages can be changed in the settings.

## Opening it

For Hyprland:

```
bind = SUPER, A, exec, dms ipc call translate toggle
```

`dms ipc call translate open` and `close` work too. Esc or a click outside
closes the window. The last text is still there next time, selected, so typing
replaces it.

## Keys

| Key | Does |
|---|---|
| `Enter` | copy the translation and close; pressed too early, it waits for the translation |
| `Shift+Enter` | a new line |
| `Ctrl+Shift+C` | copy the translation and stay open |
| `Ctrl+W` / `Ctrl+U` | delete the word before the cursor / everything (`Ctrl+Z` puts either back) |
| `Esc` | close |

## Settings

Under **Settings → Plugins → Translate**:

| Setting | |
|---|---|
| Translate to | what everything becomes, Turkish by default |
| When I write in that language, translate to | English by default |
| Translation service | Google, else MyMemory (default), or only one of them |

## The translation services

What you type is sent to the service about half a second after you stop typing.
Keep passwords and other secrets out of the window.

Neither service needs an account. The window shows which one answered.

- **Google** is asked at the address its browser tools use. It is not an
  official, documented service, so Google can refuse requests or change it.
  After a refusal the plugin leaves it alone for 10 minutes.
- **[MyMemory](https://mymemory.translated.net/)** is used when Google does not
  answer. It takes about 500 characters at a time and has a daily limit.

A word or two can be detected as the wrong language. More text settles it.

## Tests

```sh
node tests/translate.test.js          # the language logic, and the window's keys under qmltestrunner
node tests/translate.test.js --live   # also asks the real services
```
