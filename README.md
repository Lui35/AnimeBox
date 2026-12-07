# AnimeBox

A separate native iPhone/iPad anime app built from Anime Cloud’s SwiftUI interface and integrated player. Anime Cloud is a read-only reference; this repository contains its own SwiftUI app, data and release tooling.

[Feature-transfer plan](docs/FEATURE_TRANSFER_PLAN.md) · [Interface baseline](docs/INTERFACE_BASELINE.md) · [Validation and limits](docs/VALIDATION.md)

## Run

Requires Apple Silicon, Xcode 26 and XcodeGen. iOS/iPadOS 17 or later.

```sh
xcodegen generate
open AnimeBox.xcodeproj
```

Select your signing team for a physical device. The bundle identifier is `com.alilui.animebox`; OAuth uses `animebox://anilist-auth`. Preferences, downloads, caches, background sessions and Keychain services are separate from Anime Cloud. No Anime Cloud credentials or user data are migrated.

## Connect playback

Open **Settings → Add-ons → AIOStreams**. In your AIOStreams account, enable TorBox and copy the complete configured install link ending in `manifest.json`. Paste that link into AnimeBox and choose **Verify and save**. The private configuration URL is saved in this app’s Keychain. Do not commit it to this repository.

Discovery and series details use AniList without an account. AniList IDs map explicitly to Kitsu/MAL episode identities through ani.zip; verified MAL IDs from AniList provide a fallback. The app resolves fresh direct HTTPS sources through the configured addon. Choose a release in the player’s **Sources** panel. The player opens that release directly and leaves the source list available if the link fails.

The integrated libmpv player supports fullscreen, seeking, resume, watched tracking, intro/outro timing, direct-file downloads, exports and plan queues. Use **Audio** and **Subtitles** to select tracks. Sidecars loaded during downloads are saved for offline playback.

libmpv opens containers such as MKV and MP4 directly, including releases with H.264 or HEVC video and TrueHD, Opus, AAC or Dolby audio. Online/saved SRT and WebVTT use AnimeBox’s timed text. Embedded subtitles use libass or mpv’s native subtitle renderer. The phone Anime4K renderer, system PiP and AirPlay video output are retired in v0.6.0. Home PC enhancement continues to play through the same libmpv player.

## Tracking, shelf and catch-up

**Settings → AniList sync** accepts your own AniList client ID. Set its developer redirect URL to `animebox://anilist-auth` and authorize. Tokens stay in Keychain. The first sync imports the complete AniList shelf before enabling later uploads. Later syncs upload only changed fields; browsing does not cause blanket writes. Watching, Planning, Completed, Paused, Dropped and Rewatching remain distinct. Favorites sync independently of status. Edit scores on a consistent 100-point scale, progress, notes, rewatch count, custom-list memberships, priority, privacy and start/finish dates. New custom lists are created on AniList before assigning entries. Local shelf removals stay local and are protected from reimport. Exact watched episode sets, resume positions, downloads and plans stay on this device.

**Library** has status/custom-list chips, search, list/grid layouts, AniList sort fields with direction, and format/year/genre/airing/score filters. Use an entry’s **… → Edit entry** for its tracking fields. **Settings** puts Add-ons and Playback at the top, with account, planning and device settings below. **Home → Daily catch-up** compares released episodes against your watching shelf and shows the next airing. Discovery searches AniList with pagination. Details add studios, score, format, duration, story, genres, next airing and related series. Manga remains undecided and has no navigation or implementation.

Watch plans retain validated episode ranges, optional parts, manual completion, resume and playback boundaries. Optional grounded Gemini research requires your own key under **Settings → Watch planner**. No key is bundled.

## PC enhancement

Use the companion in this repository, separately from Anime Cloud’s companion. See [Windows setup](Companion/README.md). AnimeBox defaults to TCP **47993**, the `animebox-pc://` pairing scheme and `%LOCALAPPDATA%\AnimeBox` storage. The phone pins the PC certificate and stores the pairing in its own Keychain.

The companion retains NVIDIA Anime4K A+A HQ at 1080p/1440p/2160p, on-demand sections, seeking, connection tests, bounded preloading, cancellation and enhanced offline saves. Its new track protocol exposes audio selection and converts compatible embedded text subtitles into WebVTT. Choose these under **PC audio / PC subtitles** while using PC enhancement. Switching audio starts a separate cached render session. Alternate releases also have independent cache identities.

PC input supports a public direct HTTPS MP4 or MKV up to 1 GiB with one video track. Text tracks (mov_text, SRT, WebVTT, ASS/SSA converted to plain text) can be extracted; image subtitles are excluded. Exported enhanced video contains the selected audio; extracted text subtitles are stored separately on the phone. PC hardware must be on and paired for streaming/saving, then saved enhanced copies can play offline.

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
MARKETING_VERSION=0.2.0 Scripts/build-unsigned-ipa.sh
python3 Scripts/generate-source.py Build/Unsigned/AnimeBox-unsigned.ipa \
  v0.2.0 Build/Unsigned/source.json --repository Lui35/AnimeBox
```

**Store source:** [Add AnimeBox to your store](https://github.com/Lui35/AnimeBox/releases/latest/download/source.json). Copy this source URL into LiveContainer, AltStore or SideStore’s source list: `https://github.com/Lui35/AnimeBox/releases/latest/download/source.json`. Publishing a `vX.Y.Z` tag triggers the release workflow. An unsigned IPA requires LiveContainer or another compatible signing/install tool.

Playback uses [MPVKit 1.1.0-n9.0.2](https://github.com/mpvkit/MPVKit/releases/tag/1.1.0-n9.0.2). See [source and rebuild details](docs/MPV_PLAYBACK.md). Private test configuration belongs only in ignored `.env`. The release build has no account configuration.

## Browsing and language preferences (v0.2.1)

Episode rows show the episode number, keeping long titles from resizing cards. Home’s Daily catch-up is a compact summary link; open it for the full list. Discover ignores cancelled/stale searches and retries transient read failures.

Settings → Playback defaults to Japanese audio and Arabic subtitles. The native player chooses available matching tracks; PC enhancement supports the same preference and keeps manual choices. Use the updated companion for automatic language selection; older companions can fall back to named track selection. Codec availability still depends on the release.

Settings → Add-ons opens one manager for AIOStreams, official OpenSubtitles v3, SubSense and OpenSubtitles v3+. Each provider can be enabled, disabled or configured; compatible custom subtitle manifests can be added and removed. Private configured links stay in Keychain. Enabled subtitle providers search concurrently and show partial results and individual availability. The included SubSense and v3+ configurations search Arabic, English and Japanese; SubSense’s optional keyed sources need your own configuration. If preferred text subtitles are missing, the player uses an explicit episode mapping to look online. Media URLs and AIO credentials are never sent to subtitle providers. Release hints help matching; availability and timing vary. Downloaded/selected sidecars are cached per release, including enhanced offline copies.

## Player controls and subtitle sync

Open **Subtitles**, **Audio**, **Sources** or **Video** below the episode controls. The menu scrolls beneath the same video and timeline. In fullscreen, tap for one toolbar with play, skip and the timeline. Swipe up from the middle or lower part of the video, or tap the up chevron, for extra controls. Configure the reveal gesture, auto-hide timeout and skip interval under **Settings → Playback**. Switch subtitle files without closing the browser, replay ten seconds, or enable automatic five-second replay when changing a file. The chosen subtitle is remembered for that episode and release. Browse all available online subtitle languages/releases, filter the results, see matching evidence and choose any result. Source names and filenames provide context. Explicit conflicting episode labels are excluded, and verified IMDb episode numbering is preferred where supported. Video controls include speed, fit/fill and Home PC enhancement. Intro/outro and enhanced download settings are in the advanced menu.

**Subtitle sync and appearance** offers text size, alignment, video-relative vertical position and Top/Middle/Bottom presets while watching the active video on both direct and Home PC playback.

When the source omits a video hash, AnimeBox attempts bounded first/last 64 KiB reads for the standard OpenSubtitles checksum. Unsupported byte ranges fall back to episode/release hints. Provider hash matches and exact normalized release names rank before unverified results. Labels describe the evidence, not a timing guarantee.

**Earlier/Later** adjusts delay in quarter-second steps for embedded and online/saved subtitles. For online/saved text, **Sync to dialogue** pauses at the current frame so you can choose the corresponding line. Later, **Correct drift** adds a second point at least a minute further on. Corrections are saved per episode, video release and subtitle and applied during playback. Original cues remain intact. Uniform drift can be corrected, but subtitles with different scene cuts may require another release. Full automatic reference-timeline retiming is not included. See the [Nuvio comparison and implementation plan](docs/PLAYER_SUBTITLE_PLAN.md).

Filler metadata uses the verified MAL identity with Jikan and a source-attributed fallback snapshot for Black Clover, Naruto, Naruto Shippuden, Bleach and One Piece. Pure filler gets a badge; mixed canon/filler stays in the watch order. Unclassified episodes remain unknown. The live guide refreshes in the background so service outages do not delay playback.
