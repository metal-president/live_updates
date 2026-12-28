# Releasing

Every release of the packages in this repository follows these steps.

1. **Accuracy review.** Check code, comments and documentation (README,
   CHANGELOG, `docs/`, dartdoc) for mistakes and outdated information,
   verified against the official documentation. If a new version of a
   platform or SDK below has been released since the last release, review
   what changed and update code and docs for it (new or deprecated APIs,
   changed behavior, version requirements).
   <!-- repo-specific: platforms -->
   Also check the templates. Platforms and SDKs to follow: iOS / Xcode,
   Android / API level, Flutter / Dart, firebase_messaging and FFIgen /
   JNIgen.
   <!-- /repo-specific -->
2. **Dependency review.** For every dependency, read the changelog of each
   version between the lower bound and the newest version, and the security
   advisories (the package's GitHub repository and the GitHub Advisory
   Database). If a known bug or vulnerability affects the packages, raise
   the lower bound to the fixed version in this release.
3. **README review.** Read the README of each package as a new user would:
   - Is it clear what the package is for, what it can do and when to use it?
   - Can a new user follow the setup (prerequisites, platform settings,
     dependencies, imports) and the first example without missing steps?
   - Is the text easy to read: short sentences, no repeated notes, details
     after the basics?
   - Does each statement about a platform, an SDK or a dependency
     (behavior, limits, required settings) link to its source wherever one
     exists, preferably the official documentation? Do the links still lead
     to the right pages?

   CI compiles the Dart examples of every package README
   (`tool/check_readme_snippets.dart`); this review covers what it cannot.
   <!-- repo-specific: readme-review -->
   <!-- /repo-specific -->
4. **Manual checks.** Checks that CI cannot run:
   <!-- repo-specific: manual-checks -->
   - **Minimum iOS.** CI only runs the newest iOS simulator. Run the example
     app on an iOS 16 simulator (for example iOS 16.4): Start / Update / End
     must work, no buttons are shown and push-to-start reports no token.
     Below iOS 16.2 (when a simulator is available) the app must launch, show
     `supported: false`, and Start / Update / End must not crash.
   <!-- /repo-specific -->
5. **Pull request.** Bump the versions (`pubspec.yaml`, and the podspec and
   the `version` of `android/build.gradle.kts` where a package has them) and
   the changelogs, open a PR and wait for all CI jobs to pass. Fixes go
   into pull requests of their own, before this one.
   <!-- repo-specific: release-pr -->
   Check that the constraint of `live_updates_fcm` on `live_updates`
   (`^0.x.0`) includes the new version: tests in the workspace do not show
   it. Check that each changelog has the version as its heading, that the
   fcm changelog says which live_updates version it needs, and that
   `doc/upgrading.md` has a section for the version with every change that
   needs a change in apps.
   A release PR changes `pubspec.yaml`, so every CI job runs in full. The CI
   jobs are listed in [development.md](development.md#pull-requests-and-ci).
   Also start the Integration tests workflow by hand on the release branch
   (Actions → Integration tests → Run workflow) and wait for it to pass: a
   manual run adds the iOS test on the Xcode 27 image, which pull requests
   and pushes skip.
   <!-- /repo-specific -->
6. **Security review ×3.** On the last commit of the release PR, brought up
   to date with `main`, three independent reviewers, none of whom wrote the
   changes, review the current code of every package to be released, not
   only the changes since the last release:
   - every promise in the Security section of
     [development.md](development.md#security), against the code and the
     tests, and places where protected data is kept that it does not list;
   - untrusted input, entry points that other apps can reach, the supply
     chain, build files and published contents, including malicious or
     unexpected code and secrets;
   - what leaves the package (logs, exceptions, files, backups, requests),
     also when an operation fails, runs at the same time as another or is
     cut off by the end of the app.

   Any open finding stops the release, whatever its severity. Documenting a
   weakness, leaving it for the next version or skipping its test does not
   close it. After any change to the release PR, new reviewers repeat all
   three reviews. When a promise is found broken twice in a row, stop and
   change the design that keeps breaking.

   When they find nothing, set the `security-review` status on that commit
   and squash-merge.
7. **Publish** from a clean, up-to-date `main` whose files are those of the
   reviewed commit (`git diff <reviewed commit> main` shows nothing):
   `dart pub publish --dry-run` (0 warnings), then `dart pub publish`.
   <!-- repo-specific: publish-order -->
   Publish `live_updates` first and `live_updates_fcm` after the new core
   version is visible on pub.dev.
   <!-- /repo-specific -->
8. **Tag** each published package: `<package>-vX.Y.Z`.

## Fixing a vulnerability

A weakness in a published version stays private until its fix is published:
until then, nothing about it goes into a public pull request, commit,
issue, changelog, or name of a branch or test. The private
fork below takes the place of the public pull request of step 5; the other
steps above still apply.

1. Open a draft security advisory with the affected versions, the
   conditions, the impact and a workaround.
2. Prepare the fix and the release (versions, changelogs) in the temporary
   private fork of the advisory.
   [CI does not run there and branch rules are not enforced](https://docs.github.com/en/code-security/tutorials/fix-reported-vulnerabilities/collaborate-in-a-fork),
   so run the checks of [development.md](development.md#checks) and the
   reviews above by hand, and record the results in the advisory.
3. Merge, publish the packages right after, then publish the advisory.
4. Find out which review or test should have caught it, add what was
   missing, and look for the same mistake in the rest of the code.
