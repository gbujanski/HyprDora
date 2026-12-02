---
name: release
description: Prepare a HyprDora release on dev - the version, the changelog's section and the spec's %changelog. Run only when the author asks for a release.
disable-model-invocation: true
---

# Preparing a release

`docs/development.md`, section Releases, is the procedure; this is Claude's part of it.

1. **When.** At most about once a month, not on a Friday, a weekend or late at night; a fix that cannot wait is a patch release. Outside that window, say so and stop.
2. **Where.** On `dev`, up to date with what is to be released; never on `main`. The working tree is clean and `make lint` passes.
3. **Version.** Raise `base_version` in `packaging/hyprdora.spec`: a feature release raises the minor number, fixes alone the patch number.
4. **Changelog.** Unreleased in `CHANGELOG.md` was filled in with each change. Check it against `git log --oneline v<last>..dev` for anything a user would notice that is missing, then:
   - rename it to `## <version> (<date>)`, add one sentence on the release under the heading, and set its link to `compare/v<last>...v<version>`;
   - put a new, empty Unreleased above it, its link `compare/v<version>...main`;
   - add a `%changelog` entry on top of the spec's, in the form of the ones below it, with the release's main changes in a few lines.
5. **Check** with `make lint` and `make rpm`, then hand it over for "commituj" (`release: <version>`).
6. **The author's part:** the pull request, "Rebase and merge", and the GitHub release with the tag `v<version>` once CI passes on `main`, its notes the version's section. Never push, tag or publish.
