# AnimeBox feature-transfer plan

Reference: `/Users/alilui/Documents/Anime cloud` (read-only). Inspection: 5 December 2026. New repository: this project only; no history, credentials, build products or user data copied.

## Baseline and reuse

Preserve the SwiftUI Home / Discover / Plans / Library / You tabs, CloudTheme, poster components, type sizes, gradients, spacing, detail navigation, fullscreen gestures and custom AVPlayer controls directly from the reference. Keep native iPhone and iPad support. Add new content inside the existing panels and rails.

| Feature | Existing implementation | Transfer |
| --- | --- | --- |
| Native player, fullscreen, PiP, queue, resume | Features/Detail/AnimeDetailView.swift | Reuse; add source selection, embedded audio/subtitle menus and external timed subtitles |
| Phone Anime4K and benchmark | Infrastructure/Anime4KVideoRenderer.swift; ThirdParty/anime4k-metal | Copy package and shaders locally; preserve all twelve presets |
| PC enhancement | Infrastructure/HomePC.swift; Companion | Copy protocol and companion; isolate pairing, port and Windows library; validate compatible direct sources and track limitations |
| Downloads and enhanced copies | Infrastructure/EpisodeDownloads.swift; Features/Library | Reuse queues, retries, HLS, export, episode catalogs; use stable AniList episode keys and fresh source resolution |
| Resume / watched / shelf | Persistence | Reuse local stores under independent app sandbox; primary series IDs are AniList IDs |
| Watch plans | AI/WatchOrderService.swift; Persistence/WatchPlanStore.swift | Preserve routes, optional Gemini research, range validation and episode boundaries; independent Gemini Keychain |
| Discovery, search, schedule, details | Networking/LegacyAPI.swift callers | Replace legacy server entirely with AniList GraphQL; paginated search and schedule |
| Tracking | Networking/AniListService.swift | Reuse download-first OAuth synchronization; bind directly to AniList media IDs and import the whole remote shelf |
| Episode metadata | Legacy detail responses | Verified AniList → Kitsu/MAL mappings and episode titles/artwork from ani.zip; authoritative AniList MAL fallback; stable episode numbers, no title guessing or invented filler flags |
| Playback sources | Legacy encrypted URL resolver | Configured AIOStreams Stremio manifest with TorBox enabled; direct HTTPS sources only; no torrent engine |
| Rich details | Existing story and tags | Add score, format, studios, dates, duration, relations and next-airing data |
| Personal shelf / daily catch-up | Existing Library and Home | Keep shelf categories; add saved-series airing/catch-up panel using watched counts and released episodes |
| Legacy accounts/comments/cloud backup | LegacyAPI + Profile | Remove from product; AniList is the only account/tracking backend |
| Manga | None | Undecided; do not introduce manga navigation or data |

## Order of work and acceptance

1. Independent app shell: AnimeBox project/module, `com.alilui.animebox`, `animebox://anilist-auth`, independent Keychain services, background sessions, caches, PC companion storage and release feed generator. Keep copied views as the visual baseline.
2. Playback vertical slice: AniList series → verified Kitsu mapping → aired episodes → AIOStreams → source chooser → existing player. Add audio/subtitle tracks, VTT/SRT sidecars with seek-aware timing, preserved Anime4K overlay and explicit PC compatibility. Test parsers, mapping, source URLs, resume and switching. Fixtures must be distinguished from real-account playback.
3. Transfer downloads, watched/resume and plans across the new IDs; test offline/relaunch behavior and AniList first-sync safety.
4. Implement live paginated discovery/search, rich details, shelf and daily catch-up in the existing visual language. Verify iPhone and iPad builds and smoke flows.
5. Separate CI and unsigned IPA/source.json release tooling tied to the new repository only. Do not publish until there is a remote repository and release credentials.

## Boundaries and validation

AniList provides metadata/tracking, not media. The user already has AIOStreams with TorBox configured and will add its manifest via app settings. Treat the full configured URL as a secret. Never copy the reference .env or its Keychain. Do not silently map by similar titles. Unknown episode/filler data remains unknown. AVPlayer cannot handle every MKV/ASS/codec combination; surface unsupported media and allow choosing another source. PC enhancement retains the reference direct MP4 size/codec limits. The copied companion now accepts embedded text subtitles and selected audio; generated-media tests cover that extension, while hardware verification remains separate. Physical device Anime4K performance and Windows NVIDIA execution require real hardware; simulator transport tests are separate evidence. Pixel identity requires paired baseline/new screenshots on equivalent iOS/device/data and is not proven by source reuse alone.

## Sources consulted

- https://docs.anilist.co/ — AniList GraphQL/OAuth
- https://github.com/Viren070/AIOStreams — configured Stremio addon and TorBox aggregation
- https://github.com/TheBeastLT/stremio-kitsu-anime — Kitsu Stremio episode identity
- https://api-docs.torbox.app/ — TorBox; integration is through configured AIOStreams rather than duplicate account credentials
