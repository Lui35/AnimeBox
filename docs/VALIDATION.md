# Validation — 6 December 2026

## v0.4 add-ons and visible subtitle preview

- Focused dedicated-iPhone run passed 23 tests with one optional live check skipped and no failures. Covers provider failure isolation/progressive delivery, attribution, disabled requests, migration and private configuration separation, verified IMDb preference, real provider field aliases, episode 50 vs 150 conflicts, placement geometry and release-specific remembered selections, plus existing subtitle/browsing checks.
- File hashing is prepared once for the whole provider search, including unsupported-range fallback. A regression confirms one failed range request across multiple providers.
- Both included new provider manifests validated without requiring further configuration. Public Black Clover episode 50 samples downloaded from SubSense and OpenSubtitles v3+ contained Arabic in SRT and VTT respectively. Raw provider responses and signed subtitle links stay in ignored Build/ProviderProbes. This checks provider access and text compatibility, not sync against a particular video release.
- Dedicated iPhone player UI flow passed: switch A/B/A/B without dismissing the inspector, replay, delay, inline paused-dialogue alignment, text size and position, speed/fit/fill and fullscreen entry/return. Actual generated video frames and Arabic overlay are visible in the portrait screenshots. Landscape frame assertions and full-screen capture confirm video beside the inspector, with Arabic captions inside the video. App-window captures were incorrectly cropped during rotation; UI evidence now uses XCUIScreen.main.screenshot().
- Both dedicated-iPhone interface checks passed: Library/editor, consolidated Add-ons with all four installed providers and independent SubSense/v3+ enable toggles, plus equal-height episode cards/filler/catch-up/search regressions.
- Complete final local dedicated-iPhone regression run passed: 132 tests, ten optional fixture skips, zero failures. Includes native MP4/MKV tracks, Arabic overlay, Japanese preference and actual Metal frame processing. Hosted regression stage (131 cases before the final hash-fallback regression) and both player/Add-ons interface stages passed in [run 47631031115](https://github.com/Lui35/AnimeBox/actions/runs/47631031115). The final fallback guard/test was verified by the 132-case local suite; it does not change the hosted-verified UI.
- Unsigned 0.4.0 build 6 preview built and inspected for the independent bundle identity and absence of private configuration/signing material. Final file checksum is recorded in ignored Build/Unsigned/v0.4.0-preview-verification.json. [Browser](images/v0.4-subtitle-browser.png), [placement](images/v0.4-subtitle-placement.png), [landscape](images/v0.4-subtitle-landscape.png) and [Add-ons](images/v0.4-addon-manager.png) screenshots use generated video and synthetic captions.
- v0.3.0 has been published and its public IPA, checksums and store feed verified. The user requested a separate v0.4.0 release after verification; the public release is tracked on GitHub.

## v0.3 player and subtitle work

- Ten focused iPhone checks passed on the committed implementation: standard checksum vectors and overflow, bounded range validation, actual two-range request enrichment, subtitle match ranking, explicit episode mapping, delay sign, uniform drift rejection/acceptance, paused subtitle updates and per-release storage isolation.
- Two iPhone interface checks passed, including Settings → Add-ons with AIOStreams and default OpenSubtitles v3, Library/editor and the browsing/catch-up regressions.
- Hosted regression stage passed on app commit `ffbd9e2`: 122 tests, ten optional skips and zero failures ([run 47613686059](https://github.com/Lui35/AnimeBox/actions/runs/47613686059)). Companion: 25 checks; release feed: two checks, all passed.
- Complete hosted iPhone player UI check passed on `d38d7b7` ([run 47615420529](https://github.com/Lui35/AnimeBox/actions/runs/47615420529)): alternate Arabic subtitle selection, quarter-second delay, paused-frame line alignment, speed, fit/fill, fullscreen entry, landscape subtitle panel and return to the player. Playback is paused during fullscreen assertions so automatic control fading does not race accessibility queries. A separate local portrait run passed on the final panel layout.
- Live Black Clover episode 50: ani.zip/Kitsu verified IMDb `tt7441658:1:50`; configured AIO returned 17 releases. OpenSubtitles returned ten results, one Arabic file named “Black Clover E50.” A request carrying one available source hash returned the same Arabic file, without a demonstrated exact release match. Its generic name differs from sampled video release names. The user’s exact selected source was not supplied, so actual lip-sync against that source remains unverified.
- An independent range probe read only the first/last 64 KiB of a live episode-50 source; its computed OpenSubtitles checksum matched AIO’s supplied checksum. Private manifests, media URLs and raw responses remain in ignored Build/PrivateLiveTests.
- [Player controls](images/player-controls.png), [subtitle sync](images/subtitle-sync.png), [video controls](images/video-controls.png) and [Add-ons](images/addons-settings.png) show generated media and synthetic subtitle data. The Nuvio behavior comparison is in PLAYER_SUBTITLE_PLAN.md; no Nuvio source code was copied.
- Unsigned v0.3.0 preview built and inspected: independent bundle identity, 6,374,957 bytes; SHA-256 `7b92ff6fff22563f6d639e951e5976536844632f9edb45140f2a4bbb84a142ed`. No private configuration is bundled. No release has been published.
- Full automatic reference-timeline synchronization and speech recognition are not implemented. Matching metadata does not prove timing. Two-point correction handles uniform drift; scene cuts can require another subtitle release. Physical phone performance and long-session A/V sync remain unverified. Validation is restricted to iPhone.

## v0.2.1 browsing and playback languages

- iPhone-only CI passed for app commit `ea8b399`: [workflow run](https://github.com/Lui35/AnimeBox/actions/runs/47604600443). XCTest executed 116 tests with ten optional fixtures skipped and zero failures. Includes native MP4/MKV tracks, Arabic captions reaching the shared overlay, Japanese preference, manual subtitle override protection, release-specific caching, search cancellation/stale responses/retries and explicit episode mapping.
- Dedicated iPhone UI checks passed: Library → editor → Settings, then equal-height number-only episode rows, the filler badge, compact catch-up (under 120 points), its full page and first search for `black`. [Episodes](images/v0.2.1-episodes.png), [Home](images/v0.2.1-home.png), [catch-up](images/v0.2.1-catch-up.png) and [search](images/v0.2.1-search.png) screenshots use synthetic shelf/catalog data and placeholder artwork. No tablet or additional simulator checks were run.
- Separately enabled live iPhone test passed against the official OpenSubtitles v3 addon: Black Clover episode 1 resolved to Arabic subtitles, downloaded a file and parsed nonempty cues. This checks provider access and parsing, not synchronization against every release. The provider may lack Arabic for other episodes.
- Companion: 25 Python checks and two release-feed checks passed. The generated English-default/Japanese-alternate/Arabic-caption fixture passed the iPhone PC language integration check. Automatic Japanese selection, Arabic text extraction and language-specific cache identity are covered; physical Windows/NVIDIA execution remains unverified.
- Jikan timed out during inspection. Source-attributed bundled filler snapshots cover Black Clover, Naruto, Naruto Shippuden, Bleach and One Piece immediately; live refresh is asynchronous. Pure filler is marked, mixed canon/filler stays in the story order, and missing entries remain unknown. Pagination/cache/update behavior is tested with intercepted responses.
- This local simulator session stalled the native playback clock even for a plain AVPlayer baseline; local timing tests failed in that environment. The same app tests passed on the fresh hosted iPhone simulator, including actual native Arabic caption output. Physical device performance and long-session A/V sync remain unverified.
- Unsigned device preview built successfully: version 0.2.1, bundle `com.alilui.animebox`, 6,187,658 bytes, SHA-256 `6621b0df9ed21d6dcabfc57c097fc395e4e16d3592aecf2a41fb6684d3e4a619`. Bundled filler metadata is present; private configuration and probe flags are absent. This preview has not been published to the release feed.

## Initial v0.1 verification

- Xcode 26.6 native iPhone/iPad simulator builds succeeded.
- Unsigned Release IPA built successfully for iPhone/iPad (bundle com.alilui.animebox, version 0.1.0).
- Two isolated player UI tests passed: audio/subtitle selection, phone Anime4K, fullscreen entry/exit and PC audio/subtitle extraction. The PC screenshot shows captions over the generated video. A later repeat on a fresh simulator hit an Xcode accessibility Button/PopUpButton mismatch while opening the menu; the rotation-aware fullscreen screenshot remains unverified.
- Actual Metal shader frame processing and actual MP4 embedded subtitle output passed, beyond menu/preset enumeration.
- iPhone 17 / iOS 26.5 simulator: final 93 XCTest tests passed with seven optional external/companion fixtures skipped in that run. Includes 59 transferred UI/player/download/persistence/plan regressions, source/mapping/subtitle contracts, tracking snapshots and actual MP4/Metal tests. An earlier 87-test run with the software companion active passed with only three external/long-media tests skipped.
- Local software companion active during the successful iPhone run: authenticated TLS, certificate rejection, HLS playback, seek across sections, preloading and enhanced offline save tests ran.
- Python companion suite: 22 tests passed, including a generated MP4 with two audio tracks and embedded text subtitles, selection in commands/cache identity and WebVTT extraction.
- GitHub CI passed for the implementation commit: https://github.com/Lui35/AnimeBox/actions/runs/47539058951.
- Preview release and store source published: https://github.com/Lui35/AnimeBox/releases/tag/v0.1.0 and https://github.com/Lui35/AnimeBox/releases/latest/download/source.json.
- Release-feed generator: two tests passed; rejects mismatched bundles/tags and derives URLs from the supplied repository.
- Live public AniList and ani.zip responses verified for AniList 16498: AniList/MAL 16498, Kitsu 7442. No account credentials were used.

## Checks remaining

- Per the user’s instruction, further validation is limited to iPhone. Tablet and other simulator checks have been stopped.
- Physical iPhone/iPad GPU performance, battery, thermal behavior and long-session A/V sync.
- Windows/NVIDIA A+A HQ execution on the user’s physical PC. Native live AIO/TorBox access and selected-source phone decoding are now verified below.
- AniList OAuth authorization using a newly registered AnimeBox client.
- Paired screenshot comparison against Anime Cloud with identical devices/data. Shared theme and player implementation were reused, but pixel identity has not been measured.

## v0.2 verification

- Live private AIO manifest HTTP 200; AniList 16498 episode 1 mapped to Kitsu 7442 and returned 22 direct HTTPS releases, 12 TorBox-labelled. No request headers or sidecar subtitles were supplied; all release filenames were MKV.
- Actual media ranged reads returned HTTP 206. Sampled formats included HEVC/Opus, HEVC/AAC+FLAC and H.264/two AAC tracks/ASS subtitles.
- The production source decoder accepted the live response. A real H.264/AAC TorBox release produced native decoded video in the iPhone 17 / iOS 26.5 simulator; native audio and subtitle options were present. A separate Mac AVPlayer probe decoded a real HEVC/AAC source. One HEVC release failed in the iPhone simulator; this is not a guarantee that every release will play.
- Generated MKV with two audio tracks and ASS: native audio switching, WebVTT output into the shared subtitle overlay, and the video output used by Anime4K passed. Its subtitle timeline initially failed, then passed after matching the zero-based fMP4 timeline.
- A standalone Metal frame-processing test passed. Physical phone Anime4K performance and long-session sync remain unverified.
- Final iPhone run: 102 tests, four optional checks skipped, zero failures with the MKV/AAC/ASS software companion active. Native HLS playback/seeking, certificate pinning, offline enhanced saves and next-episode preload promotion passed. New coverage includes six AniList statuses, old storage values, independent favorites, details persistence, rewatches/progress decreases, sorting/filtering, null date clearing, changed-field-only requests and source ranking.
- Phone UI test passed: Library → entry menu → editor → Settings, with screenshots in docs/images. The screenshots use synthetic local shelf entries and placeholder artwork, not the user’s AniList data.
- Companion: 24 Python checks passed, including actual MKV demuxing/ASS extraction and preserving the format/protocol allowlist. A separate generated MKV/Opus/ASS run passed both iPhone integration checks for enhanced playback/seeking and offline export after Opus-to-AAC conversion. The software fixture does not establish Windows/NVIDIA performance. Background preload still skips audio that requires a full conversion pass; foreground playback/export supports it.
- Release-feed generator: two checks passed. Unsigned v0.2 device build produced successfully; final IPA is 6,030,399 bytes, version 0.2.0, with the correct independent bundle ID and no private configuration.
- Configured URLs stay in ignored .env / Build/PrivateLiveTests. A temporary selected-source file in the dedicated simulator was automatically removed after its test. No configured URL or token is included in source, screenshots, app resources or release files.
- Account-authorized AniList writes have not been run because no AniList OAuth client/session was supplied. Custom-list schema and field contracts were checked against AniList’s public schema/docs; mutations are tested with intercepted requests. Account list creation runs before assigning newly named lists and preserves existing remote names.

## Known format limits

Phone MKV playback repackages compatible H.264/HEVC and AAC/Dolby audio without re-encoding the video. Opus/FLAC-only sources require a different release or Home PC audio conversion. ASS/SRT text becomes WebVTT; image subtitles and ASS fonts/layout remain unsupported. Subtitle overlays do not appear in system PiP/external AirPlay. Custom media headers require an AIO proxy. PC enhancement supports direct HTTPS MP4/MKV up to 1 GiB with one video track. Unknown filler classification is displayed as Episode.

## Inspection map

The local structural graph contains 1,334 nodes and 3,752 relationships. Its Swift parser reported partial extraction for the large detail/player and watch-plan files; those are parser limitations, while Xcode compiled the app. No semantic model/API was used. The graph is ignored by Git and excluded from app resources. The transfer plan is the maintained architecture reference.
