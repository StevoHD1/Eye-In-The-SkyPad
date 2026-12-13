# Eye in the SkyPad

An iPad app that:

1. **Shows a multiview full screen.** It receives an SRT feed (MPEG-TS, H.264/HEVC + AAC), generated upstream, and fills the screen with it.
2. **Sends a return feed.** It captures the iPad's front camera (or any other built-in or USB camera) and publishes it over SRT to a receiving device.

Built with SwiftUI and [HaishinKit](https://github.com/HaishinKit/HaishinKit.swift) 2.3.3 (`SRTHaishinKit`, which bundles libsrt).

## Building

Requirements: Xcode 26 or newer, iPadOS 17+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen            # generates EyeInTheSkyPad.xcodeproj from project.yml
open EyeInTheSkyPad.xcodeproj
```

Set your signing team on the `EyeInTheSkyPad` target, choose a real iPad (the camera doesn't work in the Simulator), and run.

## Using it

- **Tap** anywhere to show the controls: the status of both feeds, link stats, the self-view toggle and **Settings**.
- In Settings, change values and tap **Apply**. Nothing reconnects until you tap Apply.
- **Self-view:** drag it to any corner, double-tap it to change its size. It gets a red border and an **ON AIR** tag while the return feed is live.
- The screen never sleeps while the app is open.

## Settings

| Area | Options |
| --- | --- |
| SRT (each feed) | Mode (caller / listener / rendezvous), host, port, latency, connect timeout, passphrase + key length (AES-128/192/256), stream ID, auto-reconnect |
| Multiview | Enable, playback buffer (0–1000 ms), play audio, scaling (fit / fill / stretch) |
| Return encoder | H.264 or HEVC, bitrate, keyframe interval, low-latency rate control, microphone on/off, AAC bitrate |
| Camera | Camera choice (front by default; back and USB cameras also listed), resolution (540p–4K), frame rate (24–60), stabilization, Center Stage, zoom, exposure compensation, mirror return feed, mirror self-view |

In **listener** mode the settings screen shows the iPad's IP addresses, so you can enter one on the far end.

### Example setups

- **Multiview from an encoder or gateway in listener mode:** set Multiview to *Caller*, enter the gateway's IP and port.
- **Return feed into a decoder or gateway listening on 9001:** set Return Feed to *Caller*, enter the decoder's IP, port 9001.
- **Servers that route by stream ID** (SRT Live Server, MediaMTX, Haivision Hub and similar): fill in the stream ID, e.g. `#!::r=live/multiview,m=request` for the multiview and `#!::r=live/ipad,m=publish` for the return feed.

## Notes

- If multiview audio plays on the speaker while the mic is on, the return feed will pick it up. Use headphones, or leave multiview audio off (the default).
- Center Stage only works on the iPad's front camera, and it can cap the frame rate at 30 fps.
- If the camera can't run the chosen frame rate at the chosen resolution, a warning appears under the status pills.

## Project layout

```
project.yml                     XcodeGen spec (HaishinKit is added as a Swift package)
EyeInTheSkyPad/
  App/EyeInTheSkyPadApp.swift   App entry; applies settings to both feeds
  Models/Settings.swift         Codable settings, saved to UserDefaults
  Services/MultiviewReceiver    SRT playback → full-screen MTHKView, reconnect loop, stats
  Services/ReturnFeedSender     Camera/mic capture (MediaMixer) → SRT publish, reconnect loop, stats
  Services/FeedStatus           Feed state, link stats, SRT option helpers
  Views/                        Full-screen view and HUD, self-view overlay, settings
```
