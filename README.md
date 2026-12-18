# Earshot

**Your iPhone, listening for you.** Earshot counts pressure cooker whistles, rings an alarm on the last one, and tells you what's happening around you: the doorbell, a baby crying, a dog barking, a car engine outside. Everything is worked out on the phone. Nothing is recorded or sent anywhere unless you turn that on.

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
- **Cooker mode.** Pick a dish (rice, dal, rajma or chole, potatoes, mutton, or your own) and Earshot sets the whistles and an optional low-flame timer:
  - a gentle alert on the first whistle;
  - the count read out loud in English, Hindi or Nepali;
  - a warning if no whistle has come after 15 minutes;
  - a timer that counts down on the lock screen after the last whistle;
  - ringing again if the cooker keeps whistling after you stop the alarm;
  - +1 / −1 buttons on the lock screen;
  - on iOS 26 and later, alarms that ring through silent mode and Focus.
- **Learn my cooker.** Record one or two real whistles and Earshot tunes its detector to your cooker, within safe limits.
- **Teach it your own sounds.** Play your doorbell, washing machine or microwave 3 to 5 times plus a few seconds of room sound. Earshot learns the pattern on the phone (it keeps a fingerprint, not the recording), tests itself, and then listens for it like any other sound.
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
- **Alert rules for each sound:** how long it must last (*"alert after 30 seconds of crying"*), how sensitive to be, the time between alerts, and quiet hours when it only counts.
- **Picks up where it left off.** If iOS closes Earshot mid-session, the counts, timeline and low-flame timer are saved as it runs. Open it again and tap **Carry on**, or **End session** to get the summary up to when it stopped.
- **Tells you if it stops listening.** If the app is closed or stops hearing audio, a notification says so. The lock screen shows when Earshot last checked, and summaries list any gaps (*"Not listening 2:13–2:14 AM, a phone call"*).
- **Widgets and a Control Center button** for the home screen, lock screen and StandBy: the cooker count, how long it's been listening, or the last summary.
- **Trends and tags.** Charts across your last 14 sessions, with tags like *late meal* or *window open*: *"Snoring averaged 42 min on nights tagged alcohol vs 18 min otherwise."*
- **Sound diary export.** Every time a sound was heard across a date range, as CSV or PDF. Handy when a council asks for a log of a neighbour's barking dog.
- **Flash a light** in Apple Home when an alert goes off (while Earshot is open), and **play a calming sound** when the dog keeps barking. Both are off by default.
- **Says how loud it was.** Each sound shows its loudest moment, e.g. *"Loud, about 75 dB"*, and every summary names the loudest moment of the session (*"Loudest: dog barking at 2:13 AM, very loud"*). The phone's mic isn't calibrated, so the dB figure is approximate (see *How it works*).
- **Sound clips, if you want them (off by default).** Earshot can keep about 10 seconds of audio around each new sound, from 4 s before to 6 s after, so you can replay it and hear whether it was crying or a sneeze. Play them from the sound's details or from a summary. At most one clip per sound a minute, at most 200 clips or 100 MB, and they're deleted after 1, 7 or 30 days (7 by default).
- **Alerts to another phone (off by default).** Sends a short text, never audio, when an alarm rings, when a counted sound is heard, or when a safety sound (smoke alarm, glass breaking, siren) is heard. It uses free services and needs no account with Apple: [ntfy](https://ntfy.sh) (install the free app on the other phone and subscribe to your topic), a Telegram bot, or any webhook, such as Home Assistant's. There's a *Send test* button; a failed alert is retried once and then noted in the Activity log.

<p align="center">
  <img src="docs/screenshots/sound-detail.png" width="230" alt="Details for one sound: when it was heard and the recognizer's guesses">
  <img src="docs/screenshots/schedule.png" width="230" alt="Schedule sheet with start and stop times">
  <img src="docs/screenshots/cooker.png" width="230" alt="Cooker mode: dish presets with whistle counts and a low-flame timer">
</p>

## How it works

```
mic (AVAudioEngine tap, 48 kHz)
 ├─ FFT (vDSP, 2048 points) ─┬─ whistle detector ─ whistle check ─ whistle count, alarm
 │                           └─ speaker estimate (bass vs mid)
 └─ SoundAnalysis classifier (3 s windows, a result every 0.75 s)
       ├─ evidence rules ─ timeline, "right now", trackers, suggestions
       └─ whistle check: can stop a whistle that was really a baby or an alarm
```

**Whistle detector** (`WhistleDetector.swift`). A whistle counts only when all of these hold:
- the 1.5–6 kHz band stands well above a noise floor that adapts to the room;
- most of the sound's energy is in that band;
- it lasts at least 0.9 s with short dropouts allowed;
- its pitch stays steady.

The steady-pitch rule is what stops a smoke alarm's warble or a voice from counting. After each whistle there's a cooldown so one whistle can't count twice. The sensitivity and minimum length can be adjusted in the app.

**Whistle check** (`WhistleVeto.swift`). A crying baby, a close smoke alarm or a held harmonica note can pass all of those rules. So each whistle waits for the recognizer's next two results (at most 1.5 s). If it is at least 60% sure of a baby crying, a smoke alarm, or a reed or bowed instrument, the whistle isn't counted, and the activity log says *"Ignored a whistle: smoke alarm"*. It is cautious on purpose: speech, music, singing and "whistling" never stop a whistle, because a real cooker gets those labels or has them going on around it, and any hiss or whistle label keeps it. Kettles can't be told apart from cookers this way, so a kettle still counts.

**Everything else** uses Apple's built-in `SNClassifySoundRequest`. Its raw output is noisy, so Earshot adds rules before listing anything:
- **Two of the last three results:** a sound must be heard in 2 of the last 3 results, about 1.5 seconds. One-off guesses like *"cat"* or *"horse neigh"* never show up. Smoke alarms and glass breaking need only one clear result, so they're never missed.
- **Stricter while music or voices play:** every other sound needs to be at least 80% sure. The recognizer often mistakes music and TV for animals or doors.
- **Uncommon labels need 70%** instead of 60%.
- **Related labels are grouped:** `engine_idling` and `engine` both become *Car engine*, and `dog_bark` and `dog` become *Dog barking*.
- **Known mix-ups are dropped:** while a baby is crying, and for 6 s after, a *cat* isn't listed (the recognizer hears the cry as both). The same goes for a *truck* after microwave beeps.
- **Vehicle labels add up:** an idling car often comes back as a little bus, a little traffic and a little engine. When none passes alone but together they reach 100%, Earshot lists *Car engine* (or *Traffic passing* without an engine label).

**Speaker estimate** (`PlaybackEstimator.swift`). Phone and laptop speakers can't play much bass. Earshot compares the 60–250 Hz band with the 250–4000 Hz band while music or voices are playing, and labels the result *"from a phone or small speaker"* when the bass is missing. It's a rough guess, and the app says so.

**Loudness** (`Loudness.swift`). The pipeline measures the level in dB relative to the mic's full scale (dBFS). With the audio session in measurement mode (no automatic gain), an iPhone reaches full scale at roughly 110 dB SPL, so Earshot adds 110: a quiet bedroom reads about 35 dB and normal talking about 65 dB. The bands are *quiet* under 50 dB, *moderate* under 70, *loud* under 85 and *very loud* from 85. Expect any one phone to be 5 to 10 dB off, which is why the app rounds to 5 dB and says "about".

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

The simulator can't do live listening. To see the screens with sample data, launch a Debug build with `-demo listening`. Other demo modes: `idle`, `quiet`, `suggest`, `alarm`, `waiting`, `summary`, `gaps`, `cooker`, `history`, `interrupted`. Add `-democlips` to save made-up sound clips for the demo sounds.

## Tests

```sh
xcodebuild test -project WhistleCounter.xcodeproj -scheme WhistleCounter \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

There are 325 unit tests:
- **Whistle detector:** fed generated whistles, voices, a smoke alarm with echo, a mixer grinder and a whole three-whistle cooking session.
- **Whistle check:** its timing and rules on their own, and every generated clip and real cooker recording through the detector, the recognizer and the check, which must keep every real whistle.
- **Real recordings:** 45 openly licensed clips in `TestSounds/real/` (cooker whistles, kettles, doorbells, babies, dogs, cats, engines, doors, smoke alarms, microwaves, and background noise like taps, talking and TV) go through the whistle detector and the full recognizer path. The test prints what Earshot would list for each clip. Whistle counts go through the whistle check, as in the app; the table shows the detector's own count too. Today 35 of 45 clips pass every check, and 123 of 135 checks pass. The 12 failing checks are marked as known hard in `TestSounds/real/manifest.json`, with the reason for each. Sources and licences are in `TestSounds/real/ATTRIBUTION.md`.
- **Recognizer:** streamed real audio to check it keeps producing results and recognises a phone ringing.
- **Logic:** the evidence rules, scheduling, summaries and tracker counting.
- **Sound list:** every listed sound uses a name Apple's recognizer knows, and every icon exists.
- **Clips, alerts and loudness:** the rolling buffer's clip window, clip limits and clean-up (on real files in a temporary folder), the AAC file, the ntfy, Telegram and webhook requests (with a fake network), the retry, the loudness bands, and that summaries and settings saved by older versions still load.

`TestSounds/` holds the generated clips. To regenerate them, run `swift Tools/make_test_sounds.swift`.

To test on a real phone through the air, run `python3 Tools/device_test.py <device-id> [--background]`. It plays every clip through the Mac's speakers while Earshot listens on the phone, then copies the phone's event log and scores each clip. Find the device ID with `xcrun devicectl list devices`.

## Limits

- **Tested on recordings, not yet in a real kitchen on the phone.** Generated clips and 45 real recordings (five of them cookers) pass through the same code the phone runs, but Earshot hasn't yet listened to a real cooker on the iPhone. Whistles vary a lot between cookers. Use the settings sheet to tune the sensitivity and minimum whistle length.
- **Kettles count as cooker whistles.** A kettle's whistle is the same steady tone, and the recognizer hears it as music or whistling, like a cooker.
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

Audio is analysed on the phone as it arrives and then thrown away. Nothing is recorded, uploaded or tracked unless you turn on one of the two features below. Otherwise the only things saved are your sound list, your settings and your session summaries, all on the phone.

- **Sound clips** are off by default. When you turn them on, Earshot keeps the last 12 seconds of audio in memory and saves about 10 seconds around each new sound as a small file in the app's own storage. Clips stay on the phone, are left out of iCloud and computer backups, and are deleted after 7 days (or 1 or 30, your choice). *Settings › Sound clips* shows the space they use and has *Delete all clips*. Turning clips off frees the memory straight away.
- **Alerts to another phone** are off by default. When you turn them on, Earshot sends a short text such as *"Earshot heard: smoke alarm, at 2:13 AM"* through the service you choose (ntfy, Telegram or your own webhook). Audio is never sent. A Telegram bot token is kept in the phone's Keychain. Anyone who knows an ntfy topic can read it, so the app suggests a hard-to-guess one.

## License

[MIT](LICENSE)
