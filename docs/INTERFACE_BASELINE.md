# Initial v0.1 interface baseline verification

This records the initial v0.1 transfer, before the approved v0.2 design changes. The reference was read without modification. The following reused core files were compared after normalizing only the app name/identifier. Matching source preserves their navigation, typography, theme, poster layout, launch behavior, controls, presets and stored plan/resume behavior.

| Component | Source match | SHA-256 of new file |
| --- | --- | --- |
| RootView.swift | Identical after name normalization | `4c813e0e0b52f7c678e63fb5c22e5b5ac5b3f5d16e31c73202aa225484ced77d` |
| Design/CloudTheme.swift | Identical after name normalization | `57e1f8e8a8a11407481057c7a3ef6674119751b0e5e6e85367bd918cf3b4ebbe` |
| Components/PosterView.swift | Identical after name normalization | `573418cf572d0f363c7e0ecbdcf21b3d15403a807862914dc8eb172622664b5f` |
| Components/LibrarySaveMenu.swift | Identical after name normalization | `2548fef8cfab38113faec7e183b9fe35046ac7df8ae39b2e37efb6d70d0fc4bf` |
| Components/LaunchExperienceView.swift | Identical after name normalization | `004eda6277e0cdb4a8e74ed3945e7433be56e924e53640e049a7ee82fdfc53c7` |
| Infrastructure/Anime4KVideoRenderer.swift | Identical after name normalization | `a1f86c88f2ae8e3bc61ada8922aa0b4b73e6ff07a0a35ff8e5442e05bc8ec0d2` |
| Persistence/PlaybackProgressStore.swift | Identical after name normalization | `aced2687adf6543ba4afd157a397771c706bfc67adac787e6d0684068a694539` |
| Persistence/WatchPlanStore.swift | Identical after name normalization | `fd13f804c3cd66482c056aef953ba4474aae66fed65245103c66643699d4bc32` |

App-icon and launch artwork pixels were copied unchanged; filenames were renamed for AnimeBox. The Metal package and shader chain were copied locally with their licenses.

The detail/player view was extended with sources and tracks; Profile replaces legacy accounts with AniList/AIOStreams; Discover adds server search/pagination; Home adds catch-up; Library is the shelf. New sections reuse CloudTheme and existing panel, capsule and poster components. This is source-level fidelity evidence, not a claim of measured pixel parity. Paired screenshots with identical devices and catalog data remain a separate check.

## Approved v0.2 changes

Settings now uses grouped native forms; Library uses AniList statuses, list/grid views, sorting/filtering and an entry editor. Root navigation labels the account tab Settings and uses an orange accent. The generated app/launch/in-app icon replaces the cloud mark. These files intentionally differ from the initial hashes above. The player controls, existing typography, dark palette, downloads and planning flows remain reused. See V0_2_PLAN.md and images/ for the current design.
