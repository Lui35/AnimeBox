# Validation — 5 December 2026

## Verified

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

## Still being checked

- iPad runtime regression tests stalled during simulator setup/resource pressure, including first boot of an isolated test device; iPad compilation passed. Runtime coverage remains an explicit follow-up.
- Physical iPhone/iPad GPU performance, battery, thermal behavior and long-session A/V sync.
- Windows/NVIDIA A+A HQ execution and real-episode playback through the user’s AIOStreams/TorBox account.
- AniList OAuth authorization using a newly registered AnimeBox client.
- Paired screenshot comparison against Anime Cloud with identical devices/data. Shared theme and player implementation were reused, but pixel identity has not been measured.

## Known format limits

AVPlayer supports compatible MP4/HLS, not arbitrary MKV/codec combinations. Unsupported releases must be changed in the source picker or proxied/remuxed outside the app. Phone sidecars support UTF-8 VTT/SRT; PC text extraction loses ASS styling. Image subtitles, system-PiP sidecar display and custom-header sources are not implemented. PC enhancement retains the direct MP4/1 GiB input limit. Unknown filler classification is displayed as Episode rather than asserted Canon.

## Inspection map

The local structural graph contains 1,334 nodes and 3,752 relationships. Its Swift parser reported partial extraction for the large detail/player and watch-plan files; those are parser limitations, while Xcode compiled the app. No semantic model/API was used. The graph is ignored by Git and excluded from app resources. The transfer plan is the maintained architecture reference.
