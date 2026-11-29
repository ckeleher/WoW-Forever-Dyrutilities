# Releasing

Merging to `main` is the release. There is no separate step and no manual
tagging. Players get the result as described in [INSTALL.md](../INSTALL.md).

## In each pull request

If the PR changes anything that ships (the TOC, a file the TOC loads, or
`LICENSE`):

1. Raise `## Version:` in `Dyrutilities.toc`. Use `x.y.Z` for fixes and
   `x.Y.0` for a new feature or a change players will notice.
2. Add a `## x.y.z` section to [CHANGELOG.md](../CHANGELOG.md), written for
   players.

A PR that only touches docs, tests, tools or the probe needs neither, and
publishes nothing.

## What the workflow does

`.github/workflows/release.yml`:

- On a pull request: parses the Lua, runs the tests, runs
  `Tools/release.py check` and builds the zip. A missing version bump or
  changelog section fails the check.
- On a push to `main`: the same, then, if the shipped files differ from the
  newest `vX.Y.Z` tag, creates tag `v<version>` and a GitHub release with
  `Dyrutilities-<version>.zip` attached and the changelog section as its notes.

## What is in the zip

One `Dyrutilities/` folder holding the TOC, the files the TOC loads, and
`LICENSE`. It is an allow list, so new docs or tools never leak in. The other
side of that: **a file the TOC does not list is not shipped.** If the addon ever
needs textures, sounds or fonts, add them to `Tools/release.py` first. XML files
are refused for the same reason.

## Locally

```bash
python Tools/release.py check    # would this tree release, and is it ready?
python Tools/release.py build    # writes dist/Dyrutilities-<version>.zip
```

`check` compares against your local tags, so `git fetch --tags` first.

## When something goes wrong

- **Two open PRs picked the same version.** The second one's run on `main`
  fails at the check and publishes nothing. Open a PR that raises the version.
- **The publish step failed.** Re-run the failed job from the Actions tab.
- **A release is bad.** Fix it and release a higher version. Deleting a release
  does not change what people already downloaded.
