# Releasing

Every release of the packages in this repository follows these steps.

1. **Security review ×3.** Three independent reviews of the changes since the
   last release (for example: a full read-through; supply chain, build files
   and published contents; runtime data flow and untrusted input). Look for
   malicious or unexpected code, secrets, and security weaknesses. Fix every
   finding before continuing.
2. **Accuracy review.** Check code, comments and documentation (README,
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
3. **Dependency review.** For every dependency, read the changelog of each
   version between the lower bound and the newest version, and the security
   advisories (the package's GitHub repository and the GitHub Advisory
   Database). If a known bug or vulnerability affects the packages, raise
   the lower bound to the fixed version in this release.
4. **README review.** Read the README of each package as a new user would:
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
5. **Manual checks.** Checks that CI cannot run:
   <!-- repo-specific: manual-checks -->
   - **Minimum iOS.** CI only runs the newest iOS simulator. Run the example
     app on an iOS 16 simulator (for example iOS 16.4): Start / Update / End
     must work, no buttons are shown and push-to-start reports no token.
     Below iOS 16.2 (when a simulator is available) the app must launch, show
     `supported: false`, and Start / Update / End must not crash.
   <!-- /repo-specific -->
6. **Pull request.** Bump the versions (`pubspec.yaml`, and the podspec and
   the `version` of `android/build.gradle.kts` where a package has them) and
   the changelogs, open a PR and wait for all CI jobs to pass, then
   squash-merge.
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
7. **Publish** from a clean, up-to-date `main`: `dart pub publish --dry-run`
   (0 warnings), then `dart pub publish`.
   <!-- repo-specific: publish-order -->
   Publish `live_updates` first and `live_updates_fcm` after the new core
   version is visible on pub.dev.
   <!-- /repo-specific -->
8. **Tag** each published package: `<package>-vX.Y.Z`.
