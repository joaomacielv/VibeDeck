<p align="center"><img src="docs/cover.svg" alt="VibeDeck on a phone in landscape: a digital strip on top and glowing keys below" width="860"></p>

<h1 align="center">VibeDeck</h1>

<p align="center"><b>That old Android phone in your drawer is now the control panel for your Mac.</b><br>
Keys that glow, live meters, and a digital strip that changes with the app you are using.</p>

<p align="center">macOS 14+ · Android 8+ · SwiftUI · Kotlin and Compose · no account, no cloud</p>

---

## What it is

VibeDeck is two apps that work together:

- **On the Mac**, a visual editor. Drag actions onto keys, pick the colors, and see the result right away.
- **On Android**, the deck. It shows the keys full screen and tells the Mac when you tap one.

One tap can mute your microphone, open an app, switch an OBS scene, start a timer, or run a whole sequence. The deck answers back: the icon changes when the mic is muted, the timer counts down, and the CPU draws its own graph.

> The interface is in US English by default. The first time you open each app, you can choose to follow your system language instead: Arabic, Simplified and Traditional Chinese, French, German, Hindi, Italian, Japanese, Korean, Brazilian Portuguese, Russian and Spanish are included. Any other language falls back to English.

## How it works

```mermaid
flowchart LR
    subgraph Mac
        E[Visual editor] --> S[VibeDeck server]
        S --> A[Shortcuts, apps, sound, OBS]
        M[CPU, disk, music, app in use] --> S
    end
    subgraph Android
        D[Full-screen deck]
    end
    S -- "keys, lights, meters and updates" --> D
    D -- "which key was tapped" --> S
```

1. The Mac announces itself on the local network, and the phone finds it.
2. The two connect over an encrypted channel and remember the pairing. From then on, they connect automatically.
3. The Mac sends the deck's design and, after that, only what changed.
4. When you tap, the phone sends **only the key's identifier**, or the position if it is a slider. The Mac is the one that knows what the key does.

All the logic lives on the Mac. Edit a key there, and it changes on the phone right away.

## What you can do

**Keys**
- Open apps, websites, files and folders
- Press keyboard shortcuts and type saved text
- Control music, volume, microphone and brightness
- Capture the screen, show all windows, switch between light and dark, lock the Mac
- Use timers, counters, sounds, web requests, macOS Shortcuts and Terminal commands
- Build **sequences** with several steps, and keys that **toggle** between two actions
- Assign different actions to a tap, a double tap and a long press
- Organize everything in folders, pages, and profiles that switch with the app in use

**Live meters:** CPU, GPU, memory, temperature, battery and disk space. All but disk space can draw a live graph.

**Zoom and OBS:** ready-made profiles. The OBS one talks directly to the program to record, stream and switch scenes, and shows what is on.

### The digital strip

Part of the screen can become one continuous strip, with information, buttons and sliders over moving lights, waves, or a video of your own.

- Give it anywhere from 12% to 80% of the screen by dragging the divider in the preview.
- Place it at the top, at the bottom, or on either side.
- Pick from **14 ready-made strips**, by app (Music, Browser, Slack, Discord, Zoom, OBS, Xcode, Shotcut, CapCut, Keynote, 3D and CAD) or by purpose (System, Focus, Sound).
- Open Xcode, and the strip shows run, stop, build and test. Go back to your music, and it shows the track, the artist and the volume. Your buttons stay where they are.
- Swipe the strip to change it by hand.

### Make it yours

Choose from six light palettes (Ember, Tide, Berry, Forest, Mist and Vinyl), an adjustable grid and three key shapes. Use the phone in landscape, in portrait, or let the deck rotate with it.

## Updates over the air

The Android app ships **inside** the Mac app, so you only need the QR code for the first install. After that, updates arrive over the connection you already have, on your local network:

1. The Mac notices that the phone is running an older version.
2. **New VibeDeck version** appears on the deck, and you tap it.
3. The file travels through the same encrypted channel, and the phone checks that it arrived intact.
4. Android installs it over the current app and keeps the pairing. Depending on the Android version, it may ask you to confirm.

Android only accepts an update that carries the **same signature** as the installed app. A file signed by someone else is refused.

> Updates come from your Mac, not from the internet. To get a new version from this repository, pull the code and build it again on the Mac. The phone then updates from there.

## Security

An app that presses keys on your computer has to take security seriously.

- **Local network only.** Connections from outside addresses are refused. There is no cloud server, account or usage tracking.
- **Pairing with a code.** Both devices show the same six digits, and you confirm on **both**. Pairing only works while the connection window is open, and it expires after 30 days without use.
- **Encrypted connection.** ECDH P-256 and AES-256-GCM, with throwaway keys for each session. Recording the traffic and stealing the secret later does not reveal past sessions.
- **Secrets where they belong.** Keychain on the Mac, Android Keystore on the phone.
- **The phone never sends commands**, only touches: which key, slider position, page or strip swipes. While the Mac is locked, only sound and the deck's own controls work.
- **It does not log your keystrokes**, and it does not read your photo library or your saved passwords. It uses the Accessibility permission to *press* shortcuts.

VibeDeck only uses the internet to fetch album art from Spotify, and for the website or web request keys you create.

**Known limits:** the Mac's name is visible on the network, the first APK download is not encrypted, and the protocol has not had an external audit.

## Install

There is no ready-made download yet, so you need to build it. You will need macOS 14+, Xcode with Swift 6.2, JDK 17+, Gradle 9.1+ and Android SDK 36 (`ANDROID_HOME`).

```bash
git clone https://github.com/joaomacielv/VibeDeck.git
cd VibeDeck
./scripts/build.sh
open dist/VibeDeck.app
```

1. On the Mac, click **Connect phone**, then **Install or update the app on your phone**. Scan the QR code with the Android phone.
2. On the phone, tap your Mac's name, compare the code, and confirm on both devices.
3. To use shortcuts, type text, capture or lock the screen, allow VibeDeck in **System Settings → Privacy & Security → Accessibility**.
4. For OBS, turn on the WebSocket server in its **Tools** menu.

The phone and the Mac must be on the same network.

## Working on the code

| Folder | What is inside |
|---|---|
| `mac/` | Editor and server in SwiftUI. Stores the configuration and runs the actions |
| `android/` | The deck in Kotlin and Compose. Draws the keys and sends the taps |
| `scripts/` | Builds both apps and draws the icon |

- **Protocol:** start with `Crypto.swift`, mirrored in `Crypto.kt` and `Link.kt`. The tests use the same vectors on both sides.
- **Translations:** both apps read the same files, `i18n/<language>.json`, with the English text as the key. The tests fail if one is missing. The translations were written with AI and have not been reviewed by native speakers, so corrections are welcome. To add a language, copy any file, name it with the language code (such as `nl.json`) and translate the values; the apps pick it up on the next build.
- **Ready-made strips:** they live in `Strips.swift`.
- **Tests:** `swift test --package-path mac` and `gradle -p android :app:testDebugUnitTest`.
- **New version for the phone:** raise `versionCode` in `android/app/build.gradle.kts`.
- **Configuration:** `~/Library/Application Support/VibeDeck/`.
- **Temperature:** it relies on sensors with no public macOS API. If a future version removes them, the meter shows a dash.

**Your signing key:** create one at `android/signing/vibedeck.keystore` (alias `androiddebugkey`, password `android`). Without it, the build uses your machine's debug key. Keep a private backup and never publish it: without the key, the phone refuses future updates, and anyone who has it can sign a fake version.

---

<p align="center">Zoom, OBS, Slack, Discord, Spotify and all other names belong to their owners.<br>VibeDeck is an independent project and is not affiliated with them.</p>
