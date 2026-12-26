# PoB: Passive Aggressive RC3

Windows x64 portable release candidate. Unofficial community fork.
Upstream baseline 0.28.1 at 60e8e7c4b761f12421c6b883e17cf6fa7a94ab65.

## Upgrading

Extract to a fresh folder and launch PoB - Passive Aggressive.exe. Keep RC2 and
your original XML files until you have checked a saved copy in RC3.

## What changed

- Merged upstream calculations, item and skill data and tree changes while keeping the custom optimiser, sidebar, locks, comparison tools and local assistant bridge.
- Campaign rewards are free tree nodes. Native allocations take precedence. Older 1.0 saves with quest settings, optimiser locks or a saved BannerGloryTotal can recover the old defaults once. Check ambiguous imports against the game. Reimport the character if choices are missing.
- Campaign choices with duplicate names use their bonus text. Free rewards no longer invalidate connected routes in the optimiser.
- Rebuilt the modifier cache with the custom banner Glory parser. Use the Glory tooltip to compare fresh placements and replacements.
- The update checker stages future upstream changes for review. See UPDATE_POLICY.md. The upstream manifest identifies the baseline, not the contents of this modified ZIP.

See START HERE.txt for controls and ASSISTANT_CLIENT.md for the local automation interface.
