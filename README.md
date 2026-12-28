<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/banners/readme-dark.png">
  <img alt="Alice. Control your Mac with your voice." src="brand/banners/readme-light.png">
</picture>

# Alice

A voice assistant for your Mac. Say "Alice", then keep talking. She stays with you until you say "turn off".

- **Works while you talk.** She starts as soon as she knows enough, and takes in the rest as you say it.
- **Helps you further.** When something is done and there is a useful next step, she says so in one short line. When you don't go into it, she holds back.
- **Works in Chrome with nothing to install there:** YouTube, SoundCloud, Gmail, X, Discord, and any other page.
- **Answers in a small bubble:** weather, battery, scores, whatever you ask.
- **Does the easy things by herself.** Opening things, tabs, folders, volume, sums and timers run on your Mac without Claude, so they are instant and free.
- **Remembers what matters.** Mention that your brother can't eat peanuts and she notes it down, on your Mac. She also learns how you like things done, and does them that way next time. Read or delete her notes in her dashboard.
- **Asks before anything goes out.** Every message, post, delete or payment shows you the exact text and who it goes to, and waits for your OK. Turn on **Bypass permissions** in her dashboard and she does what you tell her right away, with nothing to click. Say "stop" and she stops. Buying something still needs you to say yes. Reposts, likes and bookmarks happen as soon as you ask for them, since each one can be undone. She never types passwords or card numbers.
- **Leaves "I am a human" checks to you.** When a site wants a real person, Alice asks you for that one click, then carries on.
- **Light.** A small native Swift app that sits near zero CPU while it waits. Speech is recognized on your Mac.

## Install

**[Download Alice](https://github.com/FeineCapital/alice/releases/latest/download/Alice.dmg)**

1. Open the download and drag Alice onto Applications.
2. Open Alice. The first time, macOS says it can't check the app, because Alice isn't registered with Apple. Click Done, then go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
3. Follow the welcome screen. You add your own [Claude API key](https://platform.claude.com/settings/keys), then allow the microphone, Accessibility and Chrome.

Alice is free. You pay Anthropic for what you use with your key. You need a Mac with an Apple chip (M1 or newer), macOS 14 or later, and Google Chrome.

One of the steps turns on Chrome's View > Developer > Allow JavaScript from Apple Events. While that is on, any app you allow to control Chrome can read and click on your pages.

When a new version is out, Alice shows **Update** in her dashboard. One click installs it and restarts her. She only accepts versions with the same signature as the one you have.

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
| "Repost this" | Reposts the post in front of you. "Undo the repost" takes it back |
| "When I say calendar, I mean Google Calendar" | Remembers it, and every command follows it from then on |
| "Remember that I take the train to work" | Keeps it for next time. See or change it all in her dashboard |
| "My brother can't eat peanuts" | She notes it down by herself and thinks of it later. "Forget about my brother" takes it out |
| "That's wrong" | Saves what happened as a report on your Mac, so it can be fixed |
| "How many fingers am I holding up?" | Opens Photo Booth, looks, and answers |
| "Turn off" | The microphone shuts off completely. Control+J brings Alice back |

Click Alice in the menu bar and her dashboard opens, with everything on one page. The notch and the app icon open it too. **Thinking** is Faster or Smarter. She starts on Faster, which handles almost everything. Smarter is for hard tasks: it is slower and costs many times more.

## What leaves your Mac

Your words go to Anthropic's API as text when they take some thought or may be worth remembering. When you give Alice a task or ask about something on screen, what is there goes along: the text of the page or window in front, and a picture of the screen if you have allowed Screen Recording. Nothing of the screen is sent along while a password app is in front. Every request also says the date, the app and page in front, the names of up to eight other sites you have open, and your city if you told her. Her notes about you and what you ask her to remember stay in files on your Mac and go to Anthropic with your requests. Passwords, codes and card numbers are never noted. If you ask Alice to look at you, she opens Photo Booth and that one picture goes to Anthropic too. She never uses the camera unless you ask. Weather sends a city to Open-Meteo. When you ask for a song or video, she looks it up on YouTube without your account. If you press **Report a bug**, you see exactly what goes to the developer before you send it. Alice asks GitHub a few times a day whether there is a new version. Nothing else is collected. The [privacy page](https://feinecapital.github.io/alice/privacy.html) has all of it. The action log and bug reports stay on your Mac, unless you tell Alice to "fix it", which sends the latest reports and this source code to Anthropic.

## The code

| File | What it does |
|---|---|
| `Sources/Listener.swift`, `Live.swift` | Listening, and spotting commands mid-sentence |
| `Sources/Fast.swift`, `Quick.swift`, `Answers.swift` | Instant commands and quick answers, no AI involved |
| `Sources/Brain.swift`, `Tools.swift` | Claude and the tools it can use |
| `Sources/Pages.swift`, `page/` | Working inside Chrome |
| `Sources/AX.swift`, `Watch.swift` | Working inside other apps, and seeing the screen |
| `Sources/Notes.swift`, `Memory.swift` | What she remembers |
| `Sources/Safety.swift`, `page/page.js` | What always needs your OK |
| `Sources/Fixer.swift` | "Fix it": writes a fix, tests it, asks before installing. Only in copies built from source |
| `Sources/Welcome.swift` | The first-time steps |
| `docs/` | The [website](https://feinecapital.github.io/alice/) |
| `brand/` | Logos, icons, banners and templates. `./brand/make.sh post "Headline" "A line"` makes a new one |

Tests: `./build.sh test`, then `~/Library/Caches/AliceBuild/alice-test selftest`.

Alice is an independent project. It is not made or endorsed by Anthropic, Apple or Google.
