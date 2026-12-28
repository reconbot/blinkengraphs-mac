# Each CI run earns its minutes

**Status:** accepted

The owner asked for CI to build less. One change compiled the whole app five times: `ci.yml` and `screenshots.yml` on the pull request, both again on `main`, and `release.yml`.

- **Changes to only docs, Markdown or other workflows start no build.** No check is required on `main`, so a skipped workflow can't block a merge. If one becomes required, it has to stop using `paths`.
- **`ci.yml` builds the app on a pull request only**, for Apple silicon. `release.yml` builds `main`, and checks the app is universal.
- **The kit's vectors run when a pin moves** (`vectors.yml`). The kit's own CI runs them on every kit change.
- **Screenshots are opt-in on a pull request.** The `screenshots` label renders them, and each later push until the label comes off. `main` renders every commit that can change a picture, so the pictures can be reviewed before a release.
- **A release carries its nearest rendered ancestor's screenshots.** `main_screenshots.sh` looks back from the tag, and waits for a render still running. [ADR 0010](0010-ci-screenshots.md) says where each picture goes.
- **`docs`, `ci` and `test` commits publish no prerelease**, since the app they build is the one already published.
- **Artifacts last 3 days between release jobs and 7 days elsewhere**, not 90.

The cost: a break only on Intel shows after the merge, as a red `release` run.
