# AnimeBox

A separate native iPhone/iPad anime app built from Anime Cloud’s SwiftUI interface and integrated player. Anime Cloud is a read-only reference; this repository contains its own source copy, local Anime4K package, data and release tooling.

[Feature-transfer plan](docs/FEATURE_TRANSFER_PLAN.md) · [Interface baseline](docs/INTERFACE_BASELINE.md) · [Validation and limits](docs/VALIDATION.md)

## Run

Requires Xcode 26 with the Metal toolchain and XcodeGen. iOS/iPadOS 17 or later.

```sh
xcodegen generate
open AnimeBox.xcodeproj
```

Select your signing team for a physical device. The bundle identifier is `com.alilui.animebox`; OAuth uses `animebox://anilist-auth`. Preferences, downloads, caches, background sessions and Keychain services are separate from Anime Cloud. No Anime Cloud credentials or user data are migrated.

## Connect playback

Open **You → Playback sources**. In your AIOStreams account, enable TorBox and copy the complete configured install link ending in `manifest.json`. Paste that link into AnimeBox and choose **Verify and save**. The private configuration URL is saved in this app’s Keychain. Do not commit it to this repository.

Discovery and series details use AniList without an account. AniList IDs map explicitly to Kitsu/MAL episode identities through ani.zip; verified MAL IDs from AniList provide a fallback. The app resolves fresh direct HTTPS sources through the configured addon. The player’s **… → Playback source** menu lets you choose another release. No torrent engine or legacy Anime Cloud backend is used.

The integrated player retains fullscreen, seeking, resume, watched tracking, intro/outro timing, PiP, downloads, exports and plan queues. **… → Audio / Subtitles** selects embedded tracks or supported VTT/SRT sidecars. A common subtitle overlay works with the normal and phone Anime4K paths. Sidecars loaded during downloads are saved for offline playback.

AVPlayer requires compatible media: use MP4/HLS and supported audio/video codecs. MKV, image subtitles and arbitrary ASS styling are not supported by the phone player. Sources requiring custom HTTP headers should be proxied in AIOStreams. Subtitle overlays do not appear in system PiP or on an external AirPlay screen.

## Tracking, shelf and catch-up

**You → AniList sync** accepts your own AniList client ID. Set its developer redirect URL to `animebox://anilist-auth` and authorize. Tokens stay in Keychain. The first sync imports the complete AniList shelf before enabling later uploads. Later syncs upload only changed status/progress; browsing does not cause blanket writes. Local shelf removals stay local and are protected from reimport. Watching Now, Watch Later, Watched and episode progress sync; Favorites, exact watched episode sets, resume positions, downloads and plans remain local.

**Library** is your personal shelf, with the same category controls and poster layout. **Home → Daily catch-up** compares released episodes against your watching shelf and shows the next airing. Discovery searches AniList with pagination. Details add studios, score, format, duration, story, genres, next airing and related series. Manga remains undecided and has no navigation or implementation.

Watch plans retain validated episode ranges, optional parts, manual completion, resume and playback boundaries. Optional grounded Gemini research requires your own key under **You → Gemini watch planner**. No key is bundled.

## PC enhancement

Use the companion in this repository, separately from Anime Cloud’s companion. See [Windows setup](Companion/README.md). AnimeBox defaults to TCP **47993**, the `animebox-pc://` pairing scheme and `%LOCALAPPDATA%\AnimeBox` storage. The phone pins the PC certificate and stores the pairing in its own Keychain.

The companion retains NVIDIA Anime4K A+A HQ at 1080p/1440p/2160p, on-demand sections, seeking, connection tests, bounded preloading, cancellation and enhanced offline saves. Its new track protocol exposes audio selection and converts compatible embedded text subtitles into WebVTT. Choose these under **PC audio / PC subtitles** while using PC enhancement. Switching audio starts a separate cached render session. Alternate releases also have independent cache identities.

PC input remains a public direct HTTPS MP4 up to 1 GiB with one video track. Text tracks (mov_text, SRT, WebVTT, ASS/SSA converted to plain text) can be extracted; image subtitles are excluded. Exported enhanced video contains the selected audio; extracted text subtitles are stored separately on the phone. PC hardware must be on and paired for streaming/saving, then saved enhanced copies can play offline.

## Verification

```sh
python3 Scripts/test-generate-source.py
python3 -m venv /tmp/animebox-tests
/tmp/animebox-tests/bin/pip install -r Companion/requirements.txt
/tmp/animebox-tests/bin/python -m unittest discover -s Companion -p 'test_*.py'
xcodebuild test -project AnimeBox.xcodeproj -scheme AnimeBox \
  -destination 'platform=iOS Simulator,id=YOUR_SIMULATOR_ID' \
  -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO
```

Run `Companion/integration_fixture.py` with the same Python environment to enable local software-companion integration tests. `Scripts/test-playback-ui.sh SIMULATOR_ID` builds a disposable app ID and generated-media UI harness; set `PLAYBACK_FIXTURE_PYTHON` to that environment’s Python. Fixture results are not evidence of real-account streaming or NVIDIA performance.

## Independent releases

Repository: [Lui35/AnimeBox](https://github.com/Lui35/AnimeBox). CI builds/tests this app. The release workflow builds an unsigned IPA, checksum, companion archive and an independent LiveContainer/AltStore `source.json` from the actual IPA. It derives all URLs from this repository and rejects another app’s bundle ID.

```sh
MARKETING_VERSION=0.1.0 Scripts/build-unsigned-ipa.sh
python3 Scripts/generate-source.py Build/Unsigned/AnimeBox-unsigned.ipa \
  v0.1.0 Build/Unsigned/source.json --repository Lui35/AnimeBox
```

**Store source:** [Add AnimeBox to your store](https://github.com/Lui35/AnimeBox/releases/latest/download/source.json). Copy this source URL into LiveContainer, AltStore or SideStore’s source list: `https://github.com/Lui35/AnimeBox/releases/latest/download/source.json`. Publishing a `vX.Y.Z` tag triggers the release workflow. An unsigned IPA requires LiveContainer or another compatible signing/install tool.

The vendored Anime4K package retains its [license](ThirdParty/anime4k-metal/LICENSE) and [third-party notices](ThirdParty/anime4k-metal/THIRD-PARTY.md).
