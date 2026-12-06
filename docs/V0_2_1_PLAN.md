# Browsing and playback language fixes

User requested: episode-number-only rows, reliable first search, compact Daily Catch-up, Japanese-first audio, external Arabic subtitles when embedded Arabic is missing, and restored filler badges. Keep manual controls, native playback/Anime4K, PC enhancement, downloads and existing design. Validate only on the iPhone simulator.

- Episode labels use canonical episode identity; row titles remain one line at standard text size. Full source titles stay as metadata.
- Search owns request generations, clears stale errors at query changes and ignores cancellation. Read-only transient failures get bounded retries; search uses AniList relevance sorting.
- Catch-up becomes one summary link on Home with the full list on a separate page.
- Japanese is the default audio preference across native and PC playback; manually chosen tracks remain available. Prefer Arabic text subtitles, with an optional official OpenSubtitles v3 addon fallback. Never send media URLs or AIO credentials to subtitle providers. Match IMDb/season/episode explicitly; release hints improve matching, but availability/timing is provider-dependent.
- Filler flags come from Jikan’s MAL episode guide using verified MAL identity, including pagination and rate limiting. Missing guide entries stay unknown, not canon. Cache successful metadata and keep playback available if the guide fails.

Contracts: https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/requests/defineSubtitlesHandler.md ; https://opensubtitles-v3.strem.io/manifest.json ; https://docs.api.jikan.moe/

Filler fallback: a bundled snapshot keyed by MAL ID covers Black Clover, Naruto, Naruto Shippuden, Bleach and One Piece. Each record includes its source URL and check date. Pure filler is marked; mixed canon/filler stays playable. Jikan was timing out during implementation, so cached/snapshot data is shown immediately and live refresh runs in the background. Guide errors never delay opening a series or starting playback.

Verified subtitle mapping example: Black Clover episode 52 is IMDb tt7441658:1:52 even though other guides divide its seasons differently. The OpenSubtitles service returned two Arabic options for episode 1 during inspection. Actual subtitle availability and release timing remain provider-dependent.
