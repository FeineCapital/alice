<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/banners/readme-dark.png">
  <img alt="Alice. Control your Mac with your voice." src="brand/banners/readme-light.png">
</picture>

# Alice

A voice assistant for your Mac. Say "Alice", then keep talking. She stays with you until you say "turn off".

- **Starts before you finish.** "Open YouTube and play a song" opens YouTube while you are still on the second half.
- **Works in Chrome with nothing to install there:** YouTube, SoundCloud, Gmail, X, Discord, and any other page.
- **Answers in a small bubble:** weather, battery, scores, whatever you ask.
- **Asks before anything goes out.** Every message, post, delete or payment shows you the exact text and who it goes to, and waits for your OK. If you like, **Send without asking** in settings lets chat messages in Discord and iMessage go right away. Emails, posts, deleting and paying always ask. She never types passwords or card numbers.
- **Leaves "I am a human" checks to you.** When a site wants a real person, Alice asks you for that one click, then carries on.
- **Light.** A small native Swift app that sits near zero CPU while it waits. Speech is recognized on your Mac.

## Install

**[Download Alice](https://github.com/FeineCapital/alice/releases/latest/download/Alice.dmg)**

1. Open the download and drag Alice onto Applications.
2. Open Alice. The first time, macOS says it can't check the app, because Alice isn't registered with Apple. Click Done, then go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
3. Follow the welcome screen. You add your own [Claude API key](https://platform.claude.com/settings/keys), then allow the microphone, Accessibility and Chrome.

Alice is free. You pay Anthropic for what you use with your key. You need a Mac with an Apple chip (M1 or newer), macOS 14 or later, and Google Chrome.

One of the steps turns on Chrome's View > Developer > Allow JavaScript from Apple Events. While that is on, any app you allow to control Chrome can read and click on your pages.

When a new version is out, Alice shows **Update** in settings. One click installs it and restarts her. She only accepts versions with the same signature as the one you have.

### Build it yourself

With Xcode installed:

```bash
./make-signing.sh   # once: lets macOS remember the permissions you give Alice
./build.sh          # builds and installs ~/Applications/Alice.app
open ~/Applications/Alice.app
```

A copy you build can also repair itself: say "fix it" after something goes wrong.

## Use

| Say | What happens |
|---|---|
| "Alice, open YouTube and play Hey Jude" | It opens and plays, in the same tab |
| "Play the second one", "pause", "next song" | Works without saying the name again |
| "Open the Lighthouse server and say hey everyone" | Writes the message, then waits for you to say "send" |
| "What's the weather tomorrow?" | Answers in the bubble |
| "Remember that I take the train to work" | Keeps it for next time. See or change it all in settings, under Memory |
| "Turn off" | The microphone shuts off completely. Control+J brings Alice back |

Click the notch, the dot or the app icon for settings.

## What leaves your Mac

Your words, as text, and the page or window Alice needs for a task go to Anthropic's API. What you ask Alice to remember stays in a file on your Mac and goes to Anthropic with your requests. Weather sends a city to Open-Meteo. If you press **Report a bug**, you see exactly what goes to the developer before you send it. Alice asks GitHub a few times a day whether there is a new version. Nothing else is collected. The action log and bug reports stay on your Mac, unless you tell Alice to "fix it", which sends the latest reports and this source code to Anthropic.

## The code

| File | What it does |
|---|---|
| `Sources/Listener.swift`, `Live.swift` | Listening, and spotting commands mid-sentence |
| `Sources/Fast.swift`, `Answers.swift` | Instant commands and quick answers, no AI involved |
| `Sources/Brain.swift`, `Tools.swift` | Claude and the tools it can use |
| `Sources/Pages.swift`, `page/` | Working inside Chrome |
| `Sources/Safety.swift`, `page/page.js` | What always needs your OK |
| `Sources/Fixer.swift` | "Fix it": writes a fix, tests it, asks before installing. Only in copies built from source |
| `Sources/Welcome.swift` | The first-time steps |
| `brand/` | Logos, icons, banners and templates. `./brand/make.sh post "Headline" "A line"` makes a new one |

Tests: `./build.sh test`, then `~/Library/Caches/AliceBuild/alice-test selftest`.

Alice is an independent project. It is not made or endorsed by Anthropic, Apple or Google.
