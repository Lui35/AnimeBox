# Validation — 5 December 2026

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
