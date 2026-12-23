# The app finds updates itself and offers them on the Overview with their change log

**Status:** accepted

The owner asked for an available update to show on the Overview, for the change log when it is selected, and for loading indicators that don't shift the layout, on both desktops ([win ADR 0050](https://github.com/reconbot/blinkengraphs-win/blob/main/docs/adr/0050-updates-are-offered-on-the-overview.md)). Until the Sparkle key exists ([ADR 0005](0005-releases-and-self-update.md)) the updater never starts, so no released copy could learn of an update at all.

- **Finding:** the app reads GitHub's release list, as Windows does: at launch, daily, an hour after a failed check, and when Include Prereleases changes. No account, no identifier. `Releases/` picks the newest release with a Mac zip. A policy that turns updates off ([ADR 0006](0006-managed-updates.md)) turns this off too.
- **Installing is still Sparkle's.** The list only says that a release exists; nothing downloaded is trusted because of it. With the updater, the button is Update and Relaunch and opens Sparkle's window. Without it, the button is Download and opens the release's page.
- **Change log:** What's New unfolds every release since the running one on the Overview; Settings always shows it. It keeps the headings and items release-please writes, without commit scopes, links or screenshots.
- **No shift:** Settings has one status line of fixed height for checking, a failure or the last check, and its button is disabled while checking, not hidden.
- **One setting:** Check for Updates Automatically keeps Sparkle's key, `SUEnableAutomaticChecks`, so it governs both and carries over once the updater starts.

## Considered options

- **Wait for the Sparkle key.** Rejected: every copy installed before it stays silent about updates.
- **Sparkle's own scheduled find as the source.** Rejected: it needs the key, and gives a link to the notes of one release, not the changes since the running one.
