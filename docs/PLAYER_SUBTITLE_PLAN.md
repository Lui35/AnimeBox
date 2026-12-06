# Subtitle sync and player controls

The v0.2.1 addon lookup verifies episode identity and forwards provided release hints, but does not compute a missing video hash or rank returned release metadata. The first Arabic result can belong to another cut. Cached subtitles retain their release key but have no saved timing correction.

Reference: NuvioMobile commit `c03674b0086a8aae22c81dd3c495860d53846cf4`, inspected 6 December 2026. Its `SubtitleRepository.kt` enriches requests with computed hashes; `SubtitleStylePanel.kt` exposes delay and line capture; `AutomaticSubtitleSync.kt` aligns against embedded/alternative reference timelines with confidence checks. At this commit `VideoHashComputation.ios.kt` returns null. This is a comparison of behavior; no Nuvio code is copied.

Implementation:

1. Compute the standard OpenSubtitles file hash from bounded first/last 64 KiB reads when a source lacks one. Reject ignored ranges, inconsistent totals and compressed ranges. Never send a playback URL or credential to subtitle providers. Failure falls back to metadata lookup and is labelled unverified.
2. Preserve provider labels, release names and explicit hash-match metadata. Rank verified hash/filename matches ahead of unverified alternatives, without claiming metadata matching proves timing.
3. Add a dedicated dark playback panel with direct audio, subtitle and source controls in both player presentations. Show the active release and subtitle match evidence, preserving manual choices and all existing Anime4K/PC functions.
4. For external/cached text, provide earlier/later correction, reset, paused-frame line alignment and optional two-point drift correction. Save corrections per episode, release and subtitle; apply them to the shared overlay so ordinary, Anime4K and PC playback agree. Never rewrite the original subtitle cues.
5. Test hash/range validation, release ranking, positive/negative delay, seek/paused updates, two-point drift and cache isolation. Run iPhone-only regression/UI checks. Do not publish automatically.

Additional user direction: improve the overall player, beyond Arabic subtitles. Add direct Audio/Subtitles/Sources/Video dock buttons, release context, speed, fit/fill and accessible subtitle appearance controls. Retain the existing advanced menu as a secondary route. Manual subtitle browsing requests all languages and presents individually selectable, filterable provider results. Settings groups AIOStreams and default-enabled OpenSubtitles v3 under Add-ons. Investigate the reported Black Clover episode 50; the exact video release was not supplied.

Limits: a filename/hash hint is useful only when the provider uses it. A subtitle for a different edit may require selecting another release; a constant delay cannot repair removed scenes. Two-point correction handles uniform drift, not discontinuous edits. Full automatic reference-timeline retiming, speech recognition and a replacement decoding engine are outside this change. Retain AVPlayer as the decoding/time base and the existing custom SwiftUI/Metal surfaces.

Sources:
- https://github.com/NuvioMedia/NuvioMobile/blob/c03674b0086a8aae22c81dd3c495860d53846cf4/composeApp/src/commonMain/kotlin/com/nuvio/app/features/player/SubtitleRepository.kt
- https://github.com/NuvioMedia/NuvioMobile/blob/c03674b0086a8aae22c81dd3c495860d53846cf4/composeApp/src/commonMain/kotlin/com/nuvio/app/features/player/SubtitleStylePanel.kt
- https://github.com/NuvioMedia/NuvioMobile/blob/c03674b0086a8aae22c81dd3c495860d53846cf4/composeApp/src/commonMain/kotlin/com/nuvio/app/features/autosync/AutomaticSubtitleSync.kt
- https://github.com/NuvioMedia/NuvioMobile/blob/c03674b0086a8aae22c81dd3c495860d53846cf4/composeApp/src/iosMain/kotlin/com/nuvio/app/features/player/VideoHashComputation.ios.kt
