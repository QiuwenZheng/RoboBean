<p align="center"><img src="docs/images/icon.png" width="96" alt=""></p>
<h1 align="center">RoboBean</h1>
<p align="center">Tell AI what to do in a chat message, and it operates your Android phone for you.</p>
<p align="center"><a href="README.md">中文</a> ｜ English</p>

RoboBean (机手包豆) is an open-source AI assistant for Android. Use it as a regular chat app, or ask it to "turn on dark mode" or "search Bilibili for a Flutter tutorial" and it reads the screen and taps through the steps for you. No root, no computer, no account and no server: you bring your own model API key.

> This is an early version, built by one person in their spare time. It has only been fully tested on an Honor Magic6 Pro (MagicOS 11, Android 17). Other phones may have problems; please [report them](https://github.com/QiuwenZheng/RoboBean/issues).

## What it can do

| "Turn on dark mode" | "Search Bilibili for a Flutter tutorial and open the first video" |
|:---:|:---:|
| <img src="docs/images/demo-dark-mode.gif" width="270" alt=""Turn on dark mode""> | <img src="docs/images/demo-bilibili.gif" width="270" alt=""Search Bilibili for a Flutter tutorial and open the first video""> |

Recorded at normal speed. Personal content on Bilibili's home and search pages is blurred.

Some examples. Steps and times are averages of 5 runs each on the test phone, using DeepSeek V4.1 Flash. The requests were made in Chinese:

| You say | It does | Avg. steps | Avg. time |
|---|---|---|---|
| Wake me up at 7 tomorrow morning | Sets a system alarm | 3.0 | 8.7 s |
| Turn on dark mode | Opens Settings, flips the switch, checks that it is on | 3.0 | 5.6 s |
| Add "Team meeting" to my calendar at 3 pm tomorrow | Fills in the event and saves it | 3.2 | 5.7 s |
| Text "test" to myself | Fills in the message and sends it | 3.2 | 9.9 s |
| Search Bilibili for "Flutter tutorial" and open the first video | Opens the app, searches, opens the video | 6.4 | 18.2 s |

On average, each task used 11,000 to 34,000 input tokens. Longer tasks and busier screens are slower and fail more often.

- **You see everything**: a floating bar shows the current step and lets you stop at any time. Afterwards you can replay what it saw, thought and tapped, step by step.
- **It finishes what you ask for.** Sending a message, replying or deleting an event takes one sentence, without a prompt at every step. The last step of a payment, a transfer or turning on password-free payment is left for you to tap; see [Privacy and safety](#privacy-and-safety).
- **It is also a chat app**: multiple conversations, streaming replies, Markdown and formulas, images, dark mode, Chinese and English.
- **Updates built in**: check for, download and install new versions inside the app.

## Install

You need a 64-bit (arm64) phone with Android 11 or later.

1. Download the latest `robobean-*.apk` from [GitHub](https://github.com/QiuwenZheng/RoboBean/releases) or, in mainland China, [Gitee](https://gitee.com/theSHU41/roboBean/releases).
2. Open the file and follow the system prompts.

RoboBean is not in any app store, so your phone will warn you:

- The system asks whether your browser or file manager may install apps. Allow it.
- Google Play Protect may suggest scanning the app. You can scan it, or choose "Install without scanning" under "More details".
- Some brands add their own checks. Honor phones sold in China show a safe mode warning and ask for your screen lock or fingerprint.

**You don't need to turn these protections off, and we advise against it.** The first update from inside the app asks for permission once more. On Android 12 and later, updates after that usually install with one tap, though the system may still ask you to confirm. Only download from the two links above, or build the app from source.

## Get started

### 1. Add a model

Go to **Settings > Model providers > Add provider** and fill in three fields. For DeepSeek:

- Name: `DeepSeek`
- Base URL: `https://api.deepseek.com`
- API Key: create one on the [DeepSeek platform](https://platform.deepseek.com/api_keys)

Save, tap **Add from provider** and choose a model. If the model can see images, turn on the **Can see images** switch next to it.

Any OpenAI-compatible service works, as long as the model supports tool calling. Models that can see images do better, because some screens expose no text and can only be understood from a screenshot. Only DeepSeek V4.1 Flash has been tested thoroughly.

### 2. Turn on phone control

Tap **Turn on** at the top of the chat, or go to **Settings > Setup and permissions**, and work down the list:

1. **Accessibility service** (required): tap RoboBean in the list, then turn on the switch. If the switch is greyed out, open app info and allow restricted settings from the top-right menu first.
2. **Allow background activity**: where this is depends on the phone. On Honor phones, set App launch to manual, allow background activity, and lock RoboBean in recent apps. Otherwise the system turns the accessibility service off when it cleans up background apps.
3. **Ignore battery optimization** and **Notifications**: these make the system less likely to pause a running task, and show a stop button in the notification shade.

### 3. Try it

Start a new chat and send "Turn on dark mode". Keep the phone unlocked with the screen on while a task runs.

## Privacy and safety

- **Screen content goes to your model provider.** During a phone task, on-screen text and screenshots are sent to the provider you configured. The screen is not read outside tasks. Choose a provider you trust, and don't open anything during a task that you don't want it to see.
- **We run no server.** There are no accounts, analytics or telemetry. Chats and task records stay on your phone, and API keys are encrypted with the Android Keystore. Besides your model provider, the app only contacts GitHub or Gitee to check for updates.
- **It does what you ask without checking back.** That includes sending messages, posting and deleting. The model can misread or misunderstand, and text on the screen may try to mislead it. Sent messages and deleted items may not be recoverable. Watch it when the task matters; you can stop it at any time.
- **The last step of spending money is yours.** It stops and asks you to tap when it reaches a payment, a transfer, an order submission, or turning on password-free payment or auto-renewal. The same goes for closing an account or deleting something permanently. It relies on the text on screen and the model's judgment, so it can miss some. Take extra care with apps where password-free payment is on.
- **It can read payment and banking apps, but not password managers.** When you ask it to check your bills, their contents are sent to your model provider. Apps with words like "password" or "authenticator" in their names are neither read nor operated.
- **Images in replies are not loaded.** Only the image address is shown, so nobody can trick the model into leaking screen content through an image URL.

## Known limitations

- WeChat hides its screen content, so RoboBean can barely use it. Payment, banking and shopping apps have not been tested yet and may block accessibility services.
- It can't reliably tap areas without text or buttons, such as photo grids and video frames.
- It is slow at turning time pickers.
- Tasks stop when the phone is locked or the screen is off. It will not unlock the phone for you.
- The instructions given to the model are written in Chinese. It replies in your language, but tasks have mostly been tested in Chinese.

## How it works

```mermaid
flowchart LR
    U([You]) -->|one sentence| C[Main chat]
    C -->|phone task| P[Phone agent]
    P -->|screen text and screenshots| M[(Your model)]
    M -->|next step| P
    P -->|tap, type, open apps| A[Android accessibility service]
    A -->|new screen| P
    P -->|payment, sign-in| U
    P -->|result| C
```

The phone agent looks at the screen again after every step. It reads text and buttons through the [accessibility service](https://developer.android.com/guide/topics/ui/accessibility/service) and numbers them, so the model says "tap 12" instead of guessing coordinates, and looks at a screenshot when the text is not enough. Alarms and calendar events use system APIs directly.

The UI and agent logic are written in Flutter; the accessibility service and other system features are written in Kotlin. Design decisions and measurements are in the [design document](docs/design.md) (Chinese).

## Roadmap

Next up: faster, more reliable phone control that can handle several goals in one request. After that come web search and MCP, Skills, and a knowledge base. See the [project plan](docs/plan.md) (Chinese).

## Development

```bash
flutter pub get
flutter run
```

You need Flutter 3.47.9 and NDK 28.2.13676358. See [CONTRIBUTING](CONTRIBUTING.md) for reporting problems and changing code, and [CHANGELOG](CHANGELOG.md) for release notes (both in Chinese).

## Disclaimer

This project is for learning and personal use. AI makes mistakes, and you are responsible for any loss caused by using it to operate your phone. Some apps forbid automation in their terms; check before you use it, and don't use it for fake engagement, bulk messaging or anything else that breaks the rules.

This is a personal open-source project. It is not affiliated with any phone maker or model provider, or with ByteDance's Doubao (豆包).

## License

[Apache-2.0](LICENSE)
