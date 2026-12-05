# AnimeBox v0.2

Approved: distinct grouped Settings, AniList-native Library statuses/sorts/filters plus scores, progress, notes, rewatches and custom lists, and a new creatively directed icon. Manga remains undecided. Preserve existing playback, downloads, resume, plans and independent app identity.

Library: retain existing storage raw values; add Paused, Dropped and Rewatching, independent favorites, editable list metadata and download-first field-aware synchronization. Use current AniList schema verified through public introspection. Support list/grid layouts, search and native list sort fields; filters for format, year, genre and airing state. Keep pending local edits through remote pulls.

Settings: compact identity header, grouped account/connections, playback, planning and storage sections with connection state and clear destination rows. Reuse the current typography, panel colors and safe-area behavior.

Branding: built-in image generation produced an orange animation-frame/play mark on dark ink, replacing the cloud icon. Source: output/imagegen/AnimeBoxIconSource.png. Prompt: a premium square iOS anime icon, orange folded animation-cell/film frame with negative-space play triangle, dark ink background, restrained coral folded edge, no words/cloud/mascot/outer icon border. Keep the app, launch and in-app brand mark consistent.

Live AIO test: manifest HTTP 200; one test episode returned 22 HTTPS sources, 12 TorBox-labelled. All filenames were MKV. One actual TorBox media request returned HTTP 206 with Matroska signature, HEVC 1080p, Japanese/English Opus audio and ASS/PGS subtitles. Access works; native AVPlayer format compatibility is a separate issue. All private URLs remain in ignored Build/PrivateLiveTests; .env remains ignored. The implemented GMPlayerKit/FFmpeg remux layer preserves AVPlayer, Anime4K and controls. Generated MKV audio/subtitle/frame tests passed. Live H.264/AAC phone decoding passed; HEVC/AAC decoded on Mac, but one HEVC phone-simulator test failed. See VALIDATION.md for the precise limits.

Screens: [Library](images/library-phone.png), [Settings](images/settings-phone.png), [entry editor](images/entry-editor-phone.png). Fixtures use sample shelf data and placeholder artwork.

AniList contracts: https://docs.anilist.co/reference/mutation and https://docs.anilist.co/reference/input/medialistoptionsinput.

Validation preference: the user requested iPhone-only simulator checks; tablet checks were stopped. Final iPhone suite passed 102 tests with four optional skips.
