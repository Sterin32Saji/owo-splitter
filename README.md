<img src="app/assets/icon/app_icon.png" width="88" alt="">

# OWO Splitter

Takes the singer out of a song, on your own computer. Use it by itself, or let it do the heavy work for
[AP-OWO](https://ap-owo.sterin.dev/) on your phone: the phone hands a song over your own Wi-Fi and gets the voice and the music back.

Nothing is uploaded. There is no account, no advertising and no tracking.

| | Works where | What listens |
|---|---|---|
| **Fast** | on the phone, in AP-OWO | a small model |
| **High quality** | this app | Mel-Band RoFormer |
| **Studio** | this app | Mel-Band RoFormer, BS-RoFormer and Demucs v4, compared and blended |

## Install

Get the installer for your system from the [download page](https://sterin32saji.github.io/owo-splitter/):

| | File | Needs |
|---|---|---|
| **Mac** | `.dmg`: open it, drag OWO Splitter into Applications | Apple chip (M1 or newer), macOS 12 or newer |
| **Windows** | `-setup.exe` | Windows 10 or newer, 64 bit |
| **Linux** | `.deb` (`sudo apt install ./OWO-Splitter-….deb`), or the `.tar.gz` | x64; Ubuntu 22.04, Debian 12, Mint 21 or newer |

The app is not signed with a paid certificate yet, so the system warns at the first start:
- **Mac:** open it once, press *Done*, then System Settings → Privacy & Security → *Open Anyway*.
- **Windows:** *More info* → *Run anyway*. If the firewall asks, allow private networks, or your phone cannot connect.

A graphics chip makes it much faster (Metal on a Mac, Vulkan on Windows and Linux). Without one it still works, slowly.
Windows and Linux are new and have had little testing: please [say what does not work](https://github.com/Sterin32Saji/owo-splitter/issues).

## Use it

1. **Fetch the model, once.** Choose *High quality* and press *Fetch* (436 MB; 1.4 GB in all for *Studio*). Afterwards it works offline.
2. **Drop a song** onto the window: MP3, WAV or FLAC, on a Mac also M4A and AIFF, up to half an hour. The work can be paused.
3. **Listen:** the song, the karaoke or the voice alone, or your own mix of both. *L* marks the beginning and the end of a part to repeat.
4. **Save** the karaoke, the voice or your mix as WAV, 24 bit.

Start with *High quality*: it is right for most songs. *Studio* takes about five times as long and was only a little better in our small test.

## Use it with your phone

You need [AP-OWO](https://ap-owo.sterin.dev/) 2.11.0 on Android, 1.6.0 on iPhone, or newer.

1. Phone and computer in the same Wi-Fi, this app open.
2. In AP-OWO: *Karaoke* → a song → *Take the singer out* → *High quality* or *Studio* → *Connect your computer* → *Find my computer*.
3. Type the six digits this app shows. Afterwards the phone is known, until you press *Forget*.
4. The phone may be put away meanwhile; keep this app open. The song is fetched when AP-OWO is opened again.

**Not found?** A guest network or a VPN often keeps devices apart. Windows: allow private networks in the firewall. iPhone: Settings → Privacy &
Security → Local Network → AP-OWO. Or tap *Type the address instead* and type the address this app shows.

The digits are never sent: both sides prove to each other that they know them (SRP-6a), and every message after that is proven (HMAC-SHA256).
The song itself is protected against changes, not hidden from others in the same Wi-Fi. A phone can hand over a song and take its two halves
back, nothing else; its songs are deleted here as soon as it has them, at the latest after 12 hours.

## How Studio works

Each model separates the whole song. The voices are lined up to the sample, then compared at every moment and pitch: a model that stands alone
against the others counts for little there (`engine/src/blend.h`). Where nobody sings, the music is exactly the recording. Voice and music
always add up to the song.

The numbers the app shows say how much the models agree. They do not say how good it sounds: without the original tracks nobody can measure
that. A song that is hard for all of them can still leave traces of the voice.

Measured results, also where Studio is *not* better, are in [docs/QUALITY.md](docs/QUALITY.md).

On a Mac with an M1 Pro a song of four minutes takes about 5 minutes in High quality and about 27 in Studio. The phone may be put away
meanwhile: this app goes on and keeps the result for 12 hours, as long as it stays open.

## Build it yourself

```
tool/build_engine.sh                 # git, cmake, a C++ compiler; Vulkan SDK on Windows and Linux
cd app && flutter build macos --release     # or windows, linux
cd .. && tool/bundle.sh              # dist/
```

Tests: `engine/test/blend_test.cpp`; `flutter test` in `app` with `OWO_SPLIT` and `OWO_STEMS` as in `.github/workflows/build.yml`.

## Thanks and licences

[stems.cpp](https://github.com/betweentwomidnights/stems.cpp) and [ggml](https://github.com/ggml-org/ggml) (MIT),
[miniaudio](https://miniaud.io) (public domain or MIT-0), Inter and Space Grotesk (OFL). Texts in `licences/`.
**The trained models have terms of their own, and two of them are unclear: read [licences/MODELS.md](licences/MODELS.md).**

Use songs you may use. This app does not download from YouTube or streaming services.
