<p align="center">
  <img src="docs/icon.png" width="128" alt="BitMatch icon">
</p>

<h1 align="center">BitMatch</h1>

<p align="center">
  Automatic sample rate switching for your Mac and USB DAC.<br>
  A tiny menu bar app for Apple Music, Spotify, and the rest of your Mac.
</p>

<p align="center">
  <a href="https://github.com/qkdeoddl12/BitMatch/releases/latest"><b>Download</b></a>
  ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <a href="https://github.com/qkdeoddl12/BitMatch/releases/latest"><img src="https://img.shields.io/github/v/release/qkdeoddl12/BitMatch?label=release&color=3ad29f" alt="Latest release"></a>
  <a href="https://github.com/qkdeoddl12/BitMatch/releases"><img src="https://img.shields.io/github/downloads/qkdeoddl12/BitMatch/total?color=3a9eff" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-14.2%2B-lightgrey" alt="macOS 14.2 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-native-lightgrey" alt="Apple silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/qkdeoddl12/BitMatch?color=lightgrey" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="760" alt="BitMatch following Apple Music in dark mode and Spotify in light mode">
</p>

## Why

A 44.1 kHz album and a 96 kHz Hi-Res track need different output rates. BitMatch is an automatic
sample rate switcher for the Mac. It follows playback on the default output, so you can leave
Audio MIDI Setup closed.

If it saves you the trip, a star helps other people find it.

## New in BitMatch 1.0

<p align="center">
  <img src="docs/diagnostics.png" width="345" alt="Status with reported and physical rates and output history">
  <img src="docs/manual.png" width="345" alt="Temporary manual sample rate controls">
</p>

- In **Apps**, expand a player and choose **Follow only this app**. When it pauses, other players wait. Select **Release** to resume normal priority.
- **Status** separates track reports, app reports and presets. Compare system and hardware rates, see other active apps and review the last 20 output changes. History stays in memory until cleared or quit.
- **Protect recording and calls** pauses switching and restoration during active input or audio output from recognized apps such as Logic Pro, Zoom and Teams. This uses Core Audio activity flags. Virtual inputs may also pause switching.
- **Manual** requests an immediate rate, keeping the current depth. Switching must be enabled for the device. Release it to resume automation. Changing the output or profile, disabling switching or activating protection cancels manual mode.
- **Updates** offers a direct update check, automatic checks and automatic installation. Both automatic options start off. Earlier public releases need one manual upgrade to 1.0.

## Output profiles

<p align="center">
  <img src="docs/profile.png" width="380" alt="Output profile with Smart bit depth and 30-second restore">
</p>

Select your output in macOS, open BitMatch in the menu bar, then choose **Profile**.
BitMatch stores the mode, depth, restore delay and app rules locally for that device.
It recognizes a reconnected device by its Core Audio UID. Two devices with the same name can have different rules.

- **Follow apps** uses the table below. This is the starting mode for a USB DAC.
- **Fixed rate** applies a supported rate while a followed app is playing. If the selected rate becomes unavailable, choose another rate.
- **Monitor only** displays playback without writing to the output. Built-in speakers, HDMI, DisplayPort,
  AirPlay, Bluetooth, aggregate and virtual devices start here. **Enable switching globally** must also be on for any profile to switch.

**Smart** prefers a 24-bit output for both 16- and 24-bit tracks, reducing changes between tracks at the same rate.
It preserves a higher reported depth when supported. A 16-bit-only device can still play 16-bit audio.
**Track** requests the reported depth. **Keep** preserves the device's current depth when switching rates.
An explicit bit-depth preference saved in 0.2 is inherited as Track or Keep. Existing app rules serve as defaults until edited on an output.

**Restore after silence** returns to the rate and depth from before BitMatch's first confirmed change.
Choose 10, 30 (default) or 60 seconds, or Off. Activity on the output restarts the countdown.
BitMatch skips the restore if the device changes, another app or the user changes its format,
or switching is disabled. Keep BitMatch open and the output connected during the wait.
An app holding the audio device open may delay restoration even during audible silence.

## What gets matched

| Playback app | Default rule in Follow apps |
| --- | --- |
| **Apple Music** | Track sample rate and the selected depth policy |
| **Spotify** | 44.1 kHz preset |
| **Web browsers** | 48 kHz preset. Choose Auto to use a stream rate when available, for example in Safari |
| **Bugs, Melon, genie, FLO, VIBE, Deezer** | Reported rate with a 44.1 kHz fallback |
| **TIDAL, Qobuz, Amazon Music, QuickTime Player** | Wait for a reported rate |
| **TV** | Reported rate with a 48 kHz fallback |
| **Any other app** | Off until you select Auto or a rate |

Open **Apps** to change a rule for this output. **Auto** uses the sample rate reported
by the media engine if available. Presets select an output rate. The original file’s rate can differ.

## Features

- **Follows the app that's playing.** Start Spotify and the DAC goes to 44.1 kHz. Go back to
  a Hi-Res album in Apple Music and it goes to 96 kHz.
- **Safer transitions.** BitMatch waits for a new track's format, ignores queues from inactive
  browser processes and checks physical output as well as the nominal rate.
- **Honest status.** Source and output formats sit side by side, with a clear Matched or Mismatch badge
  and a plain explanation when something is off.
- **Knows your device.** Presets only offer rates your DAC supports. If a track's rate isn't
  supported, BitMatch picks the nearest clean multiple and tells you.
- **Music beats noise.** A music player outranks a browser tab, and short blips are ignored, so a
  video autoplaying in the background doesn't pull the DAC away from your album.
- **Looks after itself.** It follows you when you change output device, recovers after sleep,
  and restarts its own log reader if it stops.
- **Stays out of the way.** Lives in the menu bar as an icon, the current rate, or both. No Dock
  icon or account. Playback detection works offline.
- **Native.** SwiftUI and Core Audio, light and dark mode, English and Korean.

## Install

1. Download `BitMatch.zip` from the [latest release](https://github.com/qkdeoddl12/BitMatch/releases/latest).
2. Unzip it and move **BitMatch** to your Applications folder.
3. This build is ad hoc signed and has no Apple notarization. Compare the ZIP with the release checksum and verify the source before opening. If macOS blocks it, review **System Settings › Privacy & Security**. Use **Open Anyway** only if you trust the download.

The release build is for Apple silicon Macs.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). The first build downloads a checksum-pinned Sparkle framework. Full Xcode is optional.

```bash
git clone https://github.com/qkdeoddl12/BitMatch.git
cd BitMatch
./build.sh
open BitMatch.app
```

To check the logic that decides which app to follow, without touching any audio device:

```bash
.build/release/BitMatch --selftest
```

## Requirements

- macOS 14.2 or later. Developed and tested on **macOS 27.2**; see [Limitations](#limitations).
- An administrator account. macOS only lets admins read the system log, which is where BitMatch
  learns the format of what is playing.
- For Apple Music, Lossless turned on in **Music › Settings › Audio Quality**.

## How it works

Two questions have to be answered: who is playing, and in what format.

**Who is playing.** Core Audio keeps a list of the processes that have an open output stream.
BitMatch checks it every two seconds. Apple Music and Spotify also broadcast play and pause
themselves, so those are picked up immediately. Safari and every app with an embedded web page
play through the same kind of system helper, so BitMatch looks up which app owns the helper: a
video inside a chat app is not mistaken for a browser.

**In what format.** Apple gives apps no API for the format of the current track, but each time a
track starts the Music app writes a line to the system log that includes it:

```
[Rendition Lossless] [SampleRate 96000] [BitDepth 24]
```

BitMatch follows the log for exactly that line. For every other app there is a second, plainer
one. Whenever an app that uses macOS's media engine starts a stream, the engine logs the codec and
sample rate it is opening:

```
Creating AudioQueue with format:'aac ', framesPerPacket:1024, sampleRate:44100
```

The queue line carries no bit depth. Smart prefers 24-bit output for these streams.
Apps using other audio engines may supply no rate. In that case the app's fallback rule applies.

Either way, BitMatch then asks Core Audio to put the default output device into the matching
physical format. Playback detection stays on your Mac. BitMatch never captures or processes audio samples.

## For true bit-perfect playback

Matching the format is necessary but not sufficient. In Apple Music, also check:

- **Music › Settings › Playback:** Sound Check, Sound Enhancer, and Crossfade off.
- **Music › Window › Equalizer:** off.
- **Volume:** Music's volume slider at 100%. Set the level on your DAC or amp.

## FAQ

**Does BitMatch change how my music sounds?**
BitMatch changes output settings without processing audio samples. The Matched badge checks
the selected output format. It cannot certify bit-perfect playback through mixers, effects or volume controls.

**Does it send anything anywhere?**
There is no analytics service or account. [Sparkle](https://sparkle-project.org/) contacts GitHub for manual checks and for automatic updates if enabled. GitHub can see request information such as your IP address and app version. Playback, logs and profiles stay local. The update feed and ZIP require valid Ed25519 signatures. Apple notarization is separate.

**Why does macOS warn me when I open it?**
The release has no Apple Developer ID signature or notarization. You can build the source locally.

**Does it need special permissions?**
No screen recording, no accessibility, no microphone. It needs an administrator account, because
macOS requires one to read the system log.

**Will I hear it switch?**
Only when the format actually changes, as a brief silence while the DAC re-locks. Two tracks in
the same format play straight through.

**I use an external DAC with its own display. Will the display follow?**
Yes. BitMatch sets the device's physical format, which is what the DAC reports.

**Does it work with my streaming app?**
If it's in the table above, it is set up already. If it isn't, play something and the app appears
in the popover: choose **Auto** to follow the rate it reports, or pick a fixed rate. Apps that
report nothing stay on whatever you picked.

## Validation

The 1.0 release checks include simulated playback, 288 combinations of rates, bit depths and channel counts, and read-only checks of six output endpoints on one Mac. Earlier builds were exercised with an iFi ZEN DAC 3. Live switching on a range of external DACs, recording sessions and calls still needs field testing.

After building, run `.build/release/BitMatch --inspect-outputs` to inspect advertised formats without changing the device. The report omits device names and identifiers.

## Limitations

- Only Apple Music provides both the track sample rate and bit depth. Other apps
  report a sample rate at best, and many only get a preset. A browser also resamples internally
  whatever the device is set to. For those, the right rate avoids a second conversion; it does
  not make playback bit-perfect.
- Tested with Apple Music, Spotify, Safari and a test player built on macOS's media engine. The other players in the table are recognised by their app IDs but have not been tried
  with the real apps. If one misbehaves, please [open an issue](https://github.com/qkdeoddl12/BitMatch/issues).
- Verified with streamed Apple Music tracks. Downloaded tracks and local files in your library
  haven't been tested and may not be detected.
- There's a short dropout when the device changes rate. That's the hardware re-locking, and it
  only happens when the format actually changes.
- Tidal, Qobuz, Roon and Audirvana can take exclusive control of a DAC and switch it themselves.
  That is the better choice when the app offers it. BitMatch stays out of the way: it leaves
  apps it doesn't know alone, and for TIDAL and Qobuz it acts only on a rate the app reports.
- Telling a browser from an app's embedded web page uses a macOS function that isn't part of the
  public SDK. If a future macOS removes it, BitMatch treats all web audio as a browser again.
- Apple Music detection reads an undocumented log line. A future macOS update could change it, and
  earlier macOS versions may word it differently. If BitMatch shows "Waiting for playback" while
  Apple Music is playing, please [open an issue](https://github.com/qkdeoddl12/BitMatch/issues)
  with your macOS version.
- Wireless outputs may restrict format changes. Monitor only is the default.

## Credits

Software updates use [Sparkle](https://sparkle-project.org/) under its [included license](Resources/Sparkle-LICENSE.txt).

Inspired by [LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher), which pioneered
reading the format from the system log. BitMatch is an independent implementation, written from scratch.

BitMatch is not affiliated with Apple, Spotify, or Google. Apple Music, Spotify, and YouTube are
trademarks of their respective owners.

## License

[MIT](LICENSE)
