# Symbols ship apart from the app

**Status:** accepted

`xcodebuild build` doesn't strip: only an archive or an install does. So a release's `Blinkengraphs` was 9.2 MB for both architectures, about 5 MB of it a symbol table that nothing reads while it runs.

Release builds now set `DEPLOYMENT_POSTPROCESSING`, which strips the app before it is signed, and each release carries the symbols as `blinkengraphs-<version>-mac-symbols.zip`.

- **A crash report then holds addresses, not function names.** To read one, unpack that version's zip and run `atos -o Blinkengraphs.app.dSYM -arch arm64 -l <load address> <address>`.
- **`scripts/check-symbols.sh`** fails the build when the app still has its symbols or the file beside it is another build's.

## Considered options

- **Leave them in.** Every crash report is readable as it is, for 4.4 MB on every Mac.
- **Archive instead of build.** It strips too, but the workflows find the app where `build` leaves it.
