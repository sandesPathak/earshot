# Earshot

**Your iPhone, listening for you.** Earshot counts pressure cooker whistles, rings an alarm on the last one, and tells you what's happening around you: the doorbell, a baby crying, a dog barking, a car engine outside. Everything is worked out on the phone. Nothing is recorded or sent anywhere.

<p align="center">
  <img src="docs/screenshots/home.png" width="230" alt="Home screen: what Earshot hears right now, with every guess and how sure it is">
  <img src="docs/screenshots/alarm.png" width="230" alt="Full-screen alarm after the third cooker whistle">
  <img src="docs/screenshots/summary.png" width="230" alt="Summary of a night: snoring, a dog barking, coughing, with times">
</p>

<p align="center">
  <img src="docs/screenshots/dynamic-island.png" width="460" alt="Dynamic Island showing Music 88%">
</p>

## Why

In a lot of kitchens dinner is timed by ear: *"turn it off after three whistles"*. That means staying within earshot of the stove and keeping count while you do something else. Earshot keeps the count for you, keeps listening when the phone is locked, and rings when it's time.

Then it grew. If the phone is already listening, it can tell you about the doorbell you didn't hear, or how often the dog barked while you were out.

## What it does

- **Counts cooker whistles** with its own detector, built for that sound. It rings a full-screen alarm at the number you choose (3 by default).
- **Recognises about 300 everyday sounds** with Apple's on-device sound recognizer. Pick any of them to count, each in its own way:
  - ring an alarm at a number,
  - send a notification every time,
  - or just keep a count.
- **Shows what's happening around you:**
  - *Right now:* the current sound and how sure it is, e.g. *"Car engine: engine idling, 84% sure"*.
  - *Around you:* a timeline where repeats are merged (*"Dog barking, 3 times"*) and long sounds show how long they lasted (*"Music, for 6 min"*).
- **Shows its working.** *Everything it hears* lists every live guess with a percentage. Tap any sound in the timeline to see:
  - when it was first and last heard, and each time in between,
  - how long it lasted,
  - the exact guesses behind it.
  If a sound is wrong, hide it with one tap.
- **Suggests sounds to count.** *"Microwave heard nearby. Count it?"*
- **Listens on a schedule, like an alarm.** For example 10 PM to 6 AM, with a summary at the end of every session. Summaries are saved under *Past sessions* and can be shared.
- **Keeps going with the phone locked.** The lock screen and Dynamic Island show the main sound, the other sounds in the room, recent sounds with their times, and your counts. A ringing alarm has a **Stop alarm** button right on the lock screen.
- **Guesses whether a sound came from a speaker.** For music and voices, it estimates whether they're live or coming from a phone or small speaker.
- **Siri:** *"Start Earshot"*, *"Check Earshot"*, *"Stop Earshot"*.

<p align="center">
  <img src="docs/screenshots/sound-detail.png" width="230" alt="Details for one sound: when it was heard and the recognizer's guesses">
  <img src="docs/screenshots/schedule.png" width="230" alt="Schedule sheet with start and stop times">
</p>

## How it works

```
mic (AVAudioEngine tap, 48 kHz)
 ├─ FFT (vDSP, 2048 points) ─┬─ whistle detector ──────── whistle count, alarm
 │                           └─ speaker estimate (bass vs mid)
 └─ SoundAnalysis classifier (3 s windows, a result every 0.75 s)
       └─ evidence rules ─ timeline, "right now", trackers, suggestions
```

**Whistle detector** (`WhistleDetector.swift`). A whistle counts only when all of these hold:
- the 1.5–6 kHz band stands well above a noise floor that adapts to the room;
- most of the sound's energy is in that band;
- it lasts at least 0.9 s with short dropouts allowed;
- its pitch stays steady.

The steady-pitch rule is what stops a smoke alarm's warble or a voice from counting. After each whistle there's a cooldown so one whistle can't count twice. The sensitivity and minimum length can be adjusted in the app.

**Everything else** uses Apple's built-in `SNClassifySoundRequest`. Its raw output is noisy, so Earshot adds rules before listing anything:
- **Two of the last three results:** a sound must be heard in 2 of the last 3 results, about 1.5 seconds. One-off guesses like *"cat"* or *"horse neigh"* never show up. Smoke alarms and glass breaking need only one clear result, so they're never missed.
- **Stricter while music or voices play:** every other sound needs to be at least 80% sure. The recognizer often mistakes music and TV for animals or doors.
- **Uncommon labels need 70%** instead of 60%.
- **Related labels are grouped:** `engine_idling` and `engine` both become *Car engine*, and `dog_bark` and `dog` become *Dog barking*.

**Speaker estimate** (`PlaybackEstimator.swift`). Phone and laptop speakers can't play much bass. Earshot compares the 60–250 Hz band with the 250–4000 Hz band while music or voices are playing, and labels the result *"from a phone or small speaker"* when the bass is missing. It's a rough guess, and the app says so.

**Background listening.** The app uses the `audio` background mode, and the Live Activity is updated at most every 2 seconds. If the recognizer fails, it's rebuilt straight away, and after repeated failures it backs off for 5 seconds; it never gives up for good. iOS doesn't let a background app switch the microphone on later, so a scheduled session turns the mic on straight away and pauses all analysis until the start time.

## Build and run

You need a Mac with Xcode 16 or later, an iPhone with iOS 18 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). A free Apple account is enough to run it on your own phone.

```sh
git clone https://github.com/sandesPathak/earshot.git
cd earshot
```

1. In `project.yml`, set `DEVELOPMENT_TEAM` to your own team ID. Then change the bundle IDs `com.san.whistlecounter` and `com.san.whistlecounter.liveactivity` to something of your own, such as `com.yourname.earshot`.
2. Run `xcodegen generate`, then open `WhistleCounter.xcodeproj`.
3. Choose your iPhone and press Run. The first time, trust the developer on the phone in **Settings › General › VPN & Device Management**.

The Xcode project and folders are still called `WhistleCounter`, its name before it could hear more than whistles.

The simulator can't do live listening. To see the screens with sample data, launch a Debug build with `-demo listening`. Other demo modes: `idle`, `quiet`, `suggest`, `alarm`, `waiting`, `summary`.

## Tests

```sh
xcodebuild test -project WhistleCounter.xcodeproj -scheme WhistleCounter \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

There are 55 unit tests:
- **Whistle detector:** fed generated whistles, voices, a smoke alarm with echo, a mixer grinder and a whole three-whistle cooking session.
- **Real recordings:** 45 openly licensed clips in `TestSounds/real/` (cooker whistles, kettles, doorbells, babies, dogs, cats, engines, doors, smoke alarms, microwaves, and background noise like taps, talking and TV) go through the whistle detector and the full recognizer path. The test prints what Earshot would list for each clip. Today 29 of 45 clips pass every check, and 117 of 135 checks pass. The 18 failing checks are marked as known hard in `TestSounds/real/manifest.json`, with the reason for each. Sources and licences are in `TestSounds/real/ATTRIBUTION.md`.
- **Recognizer:** streamed real audio to check it keeps producing results and recognises a phone ringing.
- **Logic:** the evidence rules, scheduling, summaries and tracker counting.
- **Sound list:** every listed sound uses a name Apple's recognizer knows, and every icon exists.

`TestSounds/` holds the generated clips. To regenerate them, run `swift Tools/make_test_sounds.swift`.

To test on a real phone through the air, run `python3 Tools/device_test.py <device-id> [--background]`. It plays every clip through the Mac's speakers while Earshot listens on the phone, then copies the phone's event log and scores each clip. Find the device ID with `xcrun devicectl list devices`.

## Limits

- **Tested with generated sounds, not a real kitchen yet.** Whistles vary a lot between cookers. Use the settings sheet to tune the sensitivity and minimum whistle length.
- **The recognizer still makes mistakes.** It's Apple's general model, not one trained on your home. The rules above remove most stray guesses, and *Wrong, stop showing this sound* handles the rest.
- **Leaving the app:** it can miss a few seconds while the app moves to the background, because the recognizer briefly fails and restarts.
- **Lock-screen card:** iOS keeps it up for 8 hours at most. Listening carries on after it goes.
- **Overnight battery use hasn't been measured.** Plug the phone in for long sessions.

## Ideas

- Recognise songs and film soundtracks with ShazamKit.
- Train a model on your own kitchen's whistles.
- A watch app that taps your wrist on the last whistle.
- A widget that shows the last summary.

Issues and pull requests are welcome.

## Privacy

Audio is analysed on the phone as it arrives and then thrown away. Nothing is recorded, uploaded or tracked. The only things saved are your sound list, your settings and your session summaries, all on the phone.

## License

[MIT](LICENSE)
