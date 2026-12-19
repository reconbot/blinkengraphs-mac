# An administrator turns updates off with a managed preference

**Status:** accepted

Windows lets an administrator turn self-update off by policy ([win ADR 0029](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0029-managed-updates.md)). The Mac equivalent is a managed preference: a configuration profile (MDM or `profiles`) with payload type `io.github.reconbot.blinkengraphs` setting `DisableUpdates` to true. `UserDefaults.objectIsForced(forKey:)` tells a forced value from one the user wrote, so only a profile counts.

While it is set the updater never starts, so the app makes no request to the appcast, shows no update line, and its menu says "Updates are turned off by your organization's policy". It is read at launch.
