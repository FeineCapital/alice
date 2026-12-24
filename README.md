<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/banners/readme-dark.png">
  <img alt="Alice. Talk to your Mac. It gets done." src="brand/banners/readme-light.png">
</picture>

# Alice

A voice assistant for your Mac. Say "Alice", then keep talking. She stays with you until you say "turn off".

- **Starts before you finish.** "Open YouTube and play a song" opens YouTube while you are still on the second half.
- **Works in Chrome with nothing to install there:** YouTube, SoundCloud, Gmail, X, Discord, and any other page.
- **Answers in a small bubble:** weather, battery, scores, whatever you ask.
- **Asks before anything goes out.** Every message, post, delete or payment shows you the exact text and who it goes to, and waits for your OK. She never types passwords or card numbers.
- **Light.** A small native Swift app that sits near zero CPU while it waits. Speech is recognized on your Mac.

## Install

You need a Mac with Apple silicon, macOS 14 or later, Xcode, Google Chrome, and a [Claude API key](https://platform.claude.com). You pay Anthropic for what you use.

```bash
./make-signing.sh   # once: lets macOS remember the permissions you give Alice
./build.sh          # builds and installs ~/Applications/Alice.app
open ~/Applications/Alice.app
```

Alice asks for your key in a secure field and keeps it in the Keychain. In Chrome, turn on View > Developer > Allow JavaScript from Apple Events. While that is on, any app you allow to control Chrome can read and click on your pages.

## Use

| Say | What happens |
|---|---|
| "Alice, open YouTube and play Hey Jude" | It opens and plays, in the same tab |
| "Play the second one", "pause", "next song" | Works without saying the name again |
| "Open the Lighthouse server and say hey everyone" | Writes the message, then waits for you to say "send" |
| "What's the weather tomorrow?" | Answers in the bubble |
| "Turn off" | The microphone shuts off completely. Control+J brings Alice back |

Click the notch, the dot or the app icon for settings.

## What leaves your Mac

Your words, as text, and the page or window Alice needs for a task go to Anthropic's API. Weather sends a city to Open-Meteo. Nothing else is collected. The action log and bug reports stay on your Mac, unless you tell Alice to "fix it", which sends the latest reports and this source code to Anthropic.

## The code

| File | What it does |
|---|---|
| `Sources/Listener.swift`, `Live.swift` | Listening, and spotting commands mid-sentence |
| `Sources/Fast.swift`, `Answers.swift` | Instant commands and quick answers, no AI involved |
| `Sources/Brain.swift`, `Tools.swift` | Claude and the tools it can use |
| `Sources/Pages.swift`, `page/` | Working inside Chrome |
| `Sources/Safety.swift`, `page/page.js` | What always needs your OK |
| `Sources/Fixer.swift` | "Fix it": writes a fix, tests it, asks before installing |
| `brand/` | Logos, icons, banners and templates. `./brand/make.sh post "Headline" "A line"` makes a new one |

Tests: `./build.sh test`, then `~/Library/Caches/AliceBuild/alice-test selftest`.

Alice is an independent project. It is not made or endorsed by Anthropic, Apple or Google.
