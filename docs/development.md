# Development

## Requirements

- Flutter 3.50 or later. The repository pins the version in `.fvmrc`; with
  [FVM](https://fvm.app) run `fvm install` once and prefix commands with
  `fvm` (`fvm flutter ...`, `fvm dart ...`).
- Xcode for iOS builds, Android Studio (or the Android SDK) and Java 17 for
  Android builds.
<!-- repo-specific: requirements -->
- Java 21 for the Android unit tests (Robolectric), and Ruby with the
  `xcodeproj` gem for the tests of the iOS create script. To use the gem
  versions CI uses (`tool/ruby/Gemfile.lock`), Ruby 3.2 or later with
  Bundler; CI uses Ruby 3.4.
<!-- /repo-specific -->

<!-- repo-specific: layout -->
## Layout

| Path | Contents |
| --- | --- |
| `packages/live_updates` | The plugin: iOS Live Activities and Android Live Update notifications with one Dart API. |
| `packages/live_updates/example` | Example app; CI builds it for Android and iOS and runs its integration tests. |
| `packages/live_updates_fcm` | Optional Firebase Cloud Messaging glue for remote updates. |
| `tool` | Repository scripts. |
| `docs` | Development and release notes, the FCM server guide and remote testing notes. |

The repository is a [Dart pub workspace](https://dart.dev/tools/pub/workspaces):
one `flutter pub get` at the root resolves every package.

```bash
fvm flutter pub get
```

## Inside `live_updates`

| Path | Contents |
| --- | --- |
| `lib/src/platform/` | The platform interface and its iOS and Android implementations. |
| `lib/src/ios/bindings.g.dart`, `lib/src/android/bindings.g.dart` | Generated bindings; do not edit. |
| `lib/src/cli/`, `bin/create.dart` | `dart run live_updates:create`, which generates the iOS widget extension and the Android notification layouts. |
| `ios/live_updates/Sources/` | The Swift code (Swift Package Manager and CocoaPods). |
| `android/src/main/` | The Kotlin plugin class and the Java bridge. |
| `lib/testing.dart`, `lib/src/testing/` | `FakeLiveUpdates`, the public test fake. It extends the platform interface: implement new platform methods there too. |
| `lib/preview.dart`, `lib/src/preview/` | `LiveUpdatePreview`, Flutter-drawn approximations of the built-in iOS layouts and the Android notification. When the Swift views (`LiveUpdatesViews.swift`, `LiveUpdatesAttributes.swift`) or the Android notification builder change what is shown, update them too. |
| `doc/` | Upgrading notes, the testing guide and screenshots. |

## Bindings

After changing the Swift or Java bridge, regenerate the bindings (needs
Xcode and the Android SDK; the Android bindings need a previous build of
the example):

```bash
cd packages/live_updates
fvm dart run tool/ffigen.dart
cd example && fvm flutter build apk --debug && cd ..
fvm dart run tool/jnigen.dart
```

When the Dart code already calls a new Java method, `flutter build apk`
fails until the Android bindings have it; run `tool/jnigen.dart` anyway
(the failed build has already configured Gradle), then build again.
<!-- /repo-specific -->

## Checks

Run these before opening a pull request; CI runs the same ones.

<!-- repo-specific: checks -->
```bash
fvm dart format packages tool
fvm flutter analyze packages tool
fvm dart run tool/check_readme_snippets.dart && fvm flutter analyze build/readme_snippets
```

Tests:

```bash
# Dart tests (the tests of the iOS create script need the xcodeproj gem)
(cd packages/live_updates && fvm flutter test)
# The same tests with the gem versions CI uses (gems go to build/gems)
(export BUNDLE_GEMFILE="$PWD/tool/ruby/Gemfile" BUNDLE_PATH="$PWD/build/gems" &&
  BUNDLE_FROZEN=true bundle install &&
  cd packages/live_updates && bundle exec fvm flutter test)
(cd packages/live_updates_fcm && fvm flutter test)
# JVM tests (Robolectric) and Android lint
(cd packages/live_updates/example && fvm flutter build apk --config-only &&
  cd android && ./gradlew :live_updates:testDebugUnitTest :live_updates:lintDebug)
```

The Swift tests (`RunnerTests`) run from the example's Xcode workspace on an
iOS simulator, and the integration tests run on a simulator or emulator:

```bash
cd packages/live_updates/example && fvm flutter test integration_test -d <device>
```
<!-- /repo-specific -->

<!-- shared: versions -->
## Versions

### Rules

- **Flutter and Dart.** The lowest supported Flutter and Dart versions are
  raised only when a needed feature or fix requires it. `.fvmrc` pins the
  Flutter version used for development and CI, and may move to the latest
  stable release at any time.
- **Flutter beta.** A weekly workflow, which can also be run by hand,
  runs the analysis, the tests, the check of the README code examples and
  the example builds for Android and iOS (with Swift Package Manager and
  with CocoaPods) on the latest Flutter beta, to find breaking changes
  before they reach a stable release. Pull request CI runs on the pinned
  stable version only.
- **Build values follow Flutter.** The values below are the defaults of the
  lowest supported Flutter and of its plugin template. They are reviewed
  together whenever the lowest supported Flutter is raised. There are two
  exceptions: the podspec's `swift_version`, and the JDK of the CI jobs that
  run Robolectric on new Android versions.
- **Android.**
  - `compileSdk` and `minSdk` are Flutter's defaults. Packages do not set
    `targetSdk`; the app does.
  - The Android Gradle Plugin of the packages, the examples and CI, and the
    Kotlin Gradle plugin of the packages that use Kotlin, are the plugin
    template's values. Dependabot does not update them.
  - The examples use the latest Gradle and the latest versions of their
    other plugins.
  - Every `gradle-wrapper.properties` sets `distributionSha256Sum` to the
    checksum Gradle publishes for the distribution, so the wrapper rejects
    any other download. Update it together with `distributionUrl`.
  - Java code compiles for Java 17, and CI uses JDK 17. Only the CI jobs
    that run Robolectric on new Android versions use JDK 21.
  - Every API above `minSdk` sits behind a `Build.VERSION.SDK_INT` check.
    Each package's Android lint checks `NewApi` with `abortOnError = true`,
    and CI runs it.
- **iOS.**
  - The minimum iOS version and the Swift version are Flutter's defaults.
    The podspec's `swift_version` matches the `swift-tools-version` of
    `Package.swift` (not the plugin template's `5.0`).
  - Each package ships a privacy manifest (`PrivacyInfo.xcprivacy`) in its
    sources, declared as a resource in `Package.swift` and bundled by the
    podspec.
  - Packages support both Swift Package Manager and CocoaPods. CI builds
    both, with the current Xcode (`macos-latest`) and with the next Xcode
    (a runner chosen by name).
- **Dependabot.** Packages and examples have separate Gradle entries. The
  package entry ignores the Android Gradle Plugin and the Kotlin Gradle
  plugin; the example entry ignores the Android Gradle Plugin. Every entry
  runs weekly on Thursday and waits 7 days after a release (`cooldown`), so
  that a malicious release is likely to be found and removed first;
  security updates do not wait. The
  GitHub Actions entry also updates the actions in `.github/actions/`.
- **GitHub Actions.** Every action is pinned to a full-length commit SHA,
  which the repository settings require. Flutter is installed by
  `.github/actions/setup-flutter`, the same file in every repository: it
  checks the release archive against the SHA-256 and the SDK against the
  commit in Flutter's release list. An SDK restored from the cache is checked
  against the commit too, and must have no change in the files git tracks
  (not checked on Windows); files git does not track, such as `bin/cache`,
  are not checked. A new SDK is saved to the cache right after these
  checks, before the later steps of the job run. When the checks fail for
  an SDK restored from the cache, the error names the cache key: delete
  that cache (the repository's Actions > Caches, or
  `gh cache delete <key>`) and run the job again.
- **pub dependencies.**
  - Dependencies use caret ranges (`^`). The lower bound is the oldest
    version that has the needed features and no known bug or vulnerability
    that affects the package. When a fix for such a problem is released, the
    next release raises the lower bound.
  - Each release reviews the changelogs and security advisories of the
    dependencies ([releasing.md](releasing.md)).
  - CI runs analyze and the tests with the versions in `pubspec.lock`,
    which Dependabot updates every week, and again after
    `flutter pub downgrade`.
  - Pull request CI runs `flutter pub get --enforce-lockfile`, which fails
    when `pubspec.lock` does not match the pubspecs or a downloaded package
    does not match its content hash. Packages restored from the CI cache
    are not checked again; the pub cache is saved only right after this
    command, and only when it was not restored. Commit `pubspec.lock` with
    every change to a pubspec.
- **Where versions are written.** The policy and the values live in this
  document. The README states only the requirements users need: the lowest
  supported Flutter (for example "Flutter 3.50 or later") and the minimum
  OS versions.

### Current values

| Item | Value |
| --- | --- |
| Flutter (lowest supported) | 3.50.0 |
| Dart (lowest supported) | 3.14.0 |
| Android compileSdk | 36 |
| Android minSdk | 24 |
| Android Gradle Plugin | 9.3.1 |
| Kotlin (packages that use Kotlin) | 2.4.20 |
| Java (compilation and CI) | 17 |
| JDK of CI jobs that run Robolectric on new Android | 21 |
| iOS minimum | 15.0 |
| Swift (Package.swift and podspec) | 5.9 |
<!-- /shared -->

<!-- repo-specific: version-exceptions -->
### Exceptions in this repository

- The Live Activities widget extension (the example's `LiveUpdatesWidget`,
  and the one `dart run live_updates:create ios` adds to an app) needs
  iOS 16.2, the first version with the Live Activities APIs it uses. The
  plugin itself supports iOS 15.0 and reports Live Activities as
  unsupported below 16.2.
- The Android unit tests run on JDK 21, which Robolectric needs for the
  Android 16 and later sandboxes.
<!-- /repo-specific -->

## Security

### Promises

What the packages protect, the places where that data is kept or passes
through, and the test, or the place in the code, that holds each promise.
A promise, in bold, is what every change is reviewed against. Its rows name
the places, failures, overlaps and restarts that are covered; the README of
the package tells the limits. Add a row with every change that adds a place
or a situation. This document is public:
report a weakness that is not fixed yet as `SECURITY.md` says, not here.

<!-- repo-specific: security-promises -->
What the packages protect is the content of a live update (such as an order,
a code or an address), its key, push tokens and the URLs of images. Java
tests are in `packages/live_updates/android/src/test`, Swift tests in
`packages/live_updates/example/ios/RunnerTests`, Dart tests in
`packages/live_updates/test`.

**When the system hides private content on a locked device, it shows the
public content that the app gives instead of the full content.**

| Place and situation | Held by |
| --- | --- |
| Android: private by default, with a public version only when the app gives one, and hidden with `secret` or a value it does not know | `LiveUpdatesBridgeTest.java`: `visibilityIsPrivateWithoutPublicVersionByDefault`, `publicContentBecomesThePublicVersion`, `secretVisibilityHidesTheNotification`, `anUnknownVisibilityHidesTheNotification` |
| Android: the same for remote payloads, also with malformed public content | `LiveUpdatesBridgeTest.java`: `remotePayloadsUseThePublicContentKeys`, `malformedPublicContentShowsNothingOfTheFullContent`, `keepFlagsThatAreNotBooleansHideProgressAndTimer` |
| iOS: malformed public content is read as public content without details | `RunnerTests.swift`: `aMalformedPublicContentStillHidesTheFullContent`, `keepFlagsThatAreNotBooleansHideProgressAndTimer` |
| iOS: the views of the widget template | `widget_template_test.dart`: "the building blocks show publicContent while private data is hidden", and `liveUpdatesShowsPublic` in `Views.swift.tmpl` |
| iOS: from `endAt` on, the title of the public content instead of the ended content | `RunnerTests.swift`: `theEndedStateShowsThePublicTitleOnlyWhilePrivateDataIsHidden`; the same in `preview_test.dart`: "public and ended states" |
| iOS: the same in an app whose widget files are older than this rule: the app sends the title of the public content as the ended content, also when it ends an activity that shows the one of a push. For what a push sends, only the new widget files help | `RunnerTests.swift`: `earlierWidgetsGetThePublicTitleInPlaceOfTheEndedContent`, `endSendsThePublicTitleToEarlierWidgetsInPlaceOfTheEndedContentShown` |
| Android: from `endAt` on, no public version: the system shows only basic information | `LiveUpdatesEndTest.java`: `theEndedContentIsHiddenOnALockedDevice` |

**A button with `requiresUnlock` acts only after the unlock. So does one whose
`requiresUnlock` or `opensApp` has a value that is not a boolean (`null` is no
value).** The system asks for the unlock when the user presses the button on the
screen. What it leaves open is in
`packages/live_updates/doc/platform-limits.md`: on iOS, another device on which
the user is authenticated counts too, and on Android, an app with notification
access can send the press itself. The content applied last to a live update (on
iOS, to each Live Activity) decides which buttons ask. Which content is applied
last is a matter of order and not of this promise: "When a button starts to ask
for the unlock" in `packages/live_updates/doc/usage.md` lists when that can be an
older one.

| Place and situation | Held by |
| --- | --- |
| Android: a button that a version before this rule showed: ignored on a locked device, until the update is posted again | `LiveUpdatesUnlockTest.java`: `aButtonOfAnEarlierVersionDoesNothingOnALockedDevice` |
| Android: the screen can still show the notification from before an update, also after the end of the process or the update: a button without the unlock does nothing once content is applied in which it asks for it, opens the app, or shares its id with one that does, also when that content draws no buttons, is refused, or cannot be stored. It is applied once the call of the app returned without an exception, or once the time of a message is on disk, which comes before it is shown. All content that arrives passes the class `Content` in `LiveUpdatesBridge.java`, which stops such buttons before any of the content is shown; `post()` and `end()` take nothing else | `LiveUpdatesOldButtonTest.java`, with one test for each way that content arrives; `LiveUpdatesUnlockTest.java`: `aButtonOfAnEarlierDrawingDoesNothingOnceItNeedsTheUnlock`, `contentThatDrawsNoButtonsStillStopsThoseOfAnEarlierDrawing`, `aButtonStaysWhenTheNewContentIsNotApplied`, `aPressAfterTheUnlockCountsWhateverTheDeviceSays` |
| Android: a message whose content could not be shown, or before which the process ended, still counts for the order: one sent before it does not bring the button without the unlock back, and the same one is shown when it comes again | `LiveUpdatesOldButtonTest.java`: `anOlderPushAfterOneThatCouldNotBeShown`, `anOlderPushAfterAnEndThatCouldNotBeShown`, `theProcessEndsBeforeAPushIsShown`, `theProcessEndsBeforeAPushedEndIsShown`, `anOlderStartAfterOneThatCouldNotBeShownIsDropped`, `anUpdateThatCameBeforeItsStartWaitsWhileTheStartFails`, `theTimeOfAPushIsOnDiskOnceItReturns`, `theTimeOfAPushCannotBeStored` |
| Android: a button drawn without the unlock that the content applied last does not have: it stays stopped when any content applied since it was drawn asks for the unlock for it, opens the app with it, or has another button with the same id that does. Not part of the promise: when none does, a press of it still counts as it was drawn, as `packages/live_updates/doc/usage.md` tells. The change to `endedContent` at `endAt` is no new content | `LiveUpdatesOldButtonTest.java`: `aButtonThatIsGoneStaysStopped`, `aButtonThatIsGoneWorksWhenNothingAskedForTheUnlockSince`, `aButtonThatIsGoneStillAsksForTheUnlockItWasDrawnWith`, `aMessageThatIsNeverAppliedStopsNoButton`, `theEndedContentAtEndAtStopsNoButton` |
| iOS: a press of a button that the content does not have is ignored. The change to `endedContent` at `endAt` is no new content: a press of a button from before it counts as it was drawn | `RunnerTests.swift`: `aPressOfAButtonThatIsGoneIsIgnored`, `theEndedContentAtEndAtStopsNoButton` |
| Order, not part of the promise: older content that is applied last brings its buttons with it, as "Older content that is applied last" in `packages/live_updates/doc/usage.md` tells. Held here: a call that fails for its image, messages without a time or of the same second, an `update` too long before its `start`, a schedule made before the change, and changes of both the app and the server | `unreadable_image_test.dart`; `LiveUpdatesOldButtonTest.java`: `anOlderPushWithoutATimestampBringsItBack`, `anOlderPushOfTheSameSecondBringsItBack`, `anUpdateThatCameTooLongBeforeItsStartIsForgotten`, `anUpdateIsForgottenWhenManyOthersComeBeforeTheirStart`, `anOlderPushAfterAChangeOfTheAppBringsItBack`, `aScheduleFromBeforeTheChangeBringsItBack` |
| Android 12 and later: the system asks for the unlock | `LiveUpdatesUnlockTest.java`: `fromAndroid12TheSystemAsksForTheUnlock`; `LiveUpdatesBridgeTest.java`: `actionButtonsAreAddedWithUnlockRequirement` |
| Android before 12: the button starts an activity, for which the system asks for the unlock first | `LiveUpdatesUnlockTest.java`: `onlyRequiresUnlockButtonsUseTheActivity` |
| iOS: the button runs an App Intent that needs authentication | `widget_template_test.dart`: "requiresUnlock buttons run the intent that asks for the unlock" |
| Android and iOS: a `requiresUnlock` of the wrong type in a push, such as `1` or `"false"` | `LiveUpdatesUnlockTest.java` and `RunnerTests.swift`: `aRequiresUnlockThatIsNotABooleanAsksForTheUnlock`, `onlyAMissingOrClearNoAsksForNoUnlock` |
| Android: ids that the system and the files cannot tell apart: a button whose id, or that of its update, has half of a surrogate pair alone is left out | `LiveUpdatesBridgeTest.java`: `buttonsWhoseIdIsNotValidTextAreLeftOut` |
| Android and iOS: an `opensApp` of the wrong type | `LiveUpdatesUnlockTest.java`: `anOpensAppThatIsNotABooleanRunsInTheBackgroundAfterTheUnlock`; `RunnerTests.swift`: `anOpensAppThatIsNotABooleanAsksForTheUnlockAndDoesNotOpenTheApp` |
| Android and iOS: buttons with the same id, one of which asks for the unlock or opens the app: all of them come with the unlock (on iOS with widget files of version 10 and later) | `LiveUpdatesUnlockTest.java` and `RunnerTests.swift`: `buttonsWithTheSameIdAllAskForTheUnlockWhenOneDoes`; for what the iOS app itself sends, `whatTheAppItselfSendsSharesTheUnlockToo`; for one that iOS leaves out, such as without a title, `aButtonThatIsLeftOutStillCountsForTheOthersWithItsId`, and for all when its id is not text, `aButtonThatIsLeftOutForAnIdThatIsNotTextCountsForAll` |
| iOS: with widget files of version 10 (0.8.2) and later, the app runs a press that did not come after an unlock only when no button with its id asks for one or opens the app | `RunnerTests.swift`: `aPressWithoutTheUnlockRunsOnlyWhenNoButtonOfItsIdAsksForIt`, `eachWayToAPressTellsWhetherTheUnlockCame`; `widget_template_test.dart`: "requiresUnlock buttons run the intent that asks for the unlock" |
| iOS: of two Live Activities with one key, each goes by its own content | `RunnerTests.swift`: `eachOfTwoActivitiesWithOneKeyGoesByItsOwnContent` |
| iOS: earlier widget files ask for the unlock when `requiresUnlock` is `true` (from 0.0.3 on; those of 0.0.1 and 0.0.2 do not have it, and only running `create ios` again helps), but do not tell the app. A press is ignored when, for the content that is shown now, they may have drawn its button without the unlock: one with a flag that is not a boolean, one that opens the app, or one of several with the same id of which one asks for the unlock or opens the app. Not told apart, so it runs: a press of a button drawn before the content changed, when the button now has a `requiresUnlock` of `true` and an id of its own | `RunnerTests.swift`: `aPressWithoutTheUnlockRunsOnlyWhenNoButtonOfItsIdAsksForIt`, `onlyWidgetsOf082AndLaterAreCurrent`, `aPushedFlagThatIsNotABooleanNeedsThePressAfterTheUnlock` |

**A tap or press that another app makes up, without the token or the id of a
live update that is shown, is ignored.** On iOS, a tap with only the route of
a live update that is shown is still taken while the widget may send one
(see `packages/live_updates/doc/ios-setup.md`).

| Place and situation | Held by |
| --- | --- |
| Android: an intent for the unlock activity, or a press that this activity passes on to the receiver, without the token or with a guessed one | `LiveUpdatesUnlockTest.java`: `intentsWithoutTheTokenAreIgnored`, `aForwardedPressWithoutTheTokenIsIgnored` |
| Android: the same for the app's launch activity | `LiveUpdatesBridgeTest.java`: `tapRoutesNeedTheIntentToken` |
| Android: activities and receivers in the manifest, which also keeps other apps from sending the receiver a press they made up (one with notification access can send the intent of the button itself, see `packages/live_updates/doc/platform-limits.md`) | `android:exported="false"` on each one |
| iOS: a URL of the plugin's scheme | `RunnerTests.swift`: `aPressForAnUnknownActivityIsDropped`, `aTapNoActivityMatchesIsNotDelivered`, `everyURLOfThePluginSchemeIsHandled`, `onlyWhileAWidgetMaySendNoId` |
| iOS: a URL for a button that is shown but does not open the app | `RunnerTests.swift`: `eachWayToAPressTellsWhetherTheUnlockCame` |

**In release builds, `live_updates` logs the type of an error it catches and
not its text. Errors about images leave out the query of a URL.**

| Place and situation | Held by |
| --- | --- |
| Errors caught in Java and Dart | `LiveUpdatesLogTest.java`: `anErrorIsLoggedByTypeOnlyInReleaseBuilds`; `log_error_test.dart` |
| Android: the name of an icon that fails the check, or in release builds of an asset that is not found, is not logged | `LiveUpdatesLogTest.java`: `anIconNameThatFailsTheCheckIsNotLogged`, `aTextInPlaceOfAnAssetIsNotLoggedInReleaseBuilds` |
| The names of assets and extra images in the logs of Dart | `log_error_test.dart` |
| The error for malformed content or a malformed remote payload does not quote it | `LiveUpdatesBridgeTest.java`: `malformedContentIsNotQuotedInTheErrors`, `malformedRemoteContentIsNotQuotedInTheError`, `aMalformedRemotePayloadIsNotQuotedInTheError`; `RunnerTests.swift`: `errorsAboutMalformedContentDoNotQuoteIt` |
| Image downloads that fail or are redirected | `image_download_test.dart`: "leaves the query of a URL out of errors" and "a rejected redirect names the URL of the app and the reason, not the target" |
| `toString` of push tokens, and of the handle of a schedule | `packages/live_updates_fcm/test/tokens_test.dart`: "toString does not reveal the token"; `schedule_test.dart`: "handles compare by key and time and keep the key out of logs" |

**The files with stored content are in places that are left out of
backups.** On Android, the preferences are part of backups: they hold ids and
keys, and content whose file cannot be written until it can be (see "Backups"
in `packages/live_updates/doc/android-setup.md`).

| Place and situation | Held by |
| --- | --- |
| Android: the files are in the no-backup directory, also for content that an earlier version stored in the preferences | `LiveUpdatesStoreTest.java`: `contentIsNotKeptInThePreferences`, `contentOfAnEarlierVersionIsMoved` |
| Android: restored data with the id of another install, or without an id in an app not updated since its install, is dropped | `LiveUpdatesStoreTest.java`: `dataRestoredFromAnotherDeviceIsDropped`, `dataOfAnEarlierVersionOnAFreshInstallIsDropped` |
| iOS: the folder of the stored data is marked to be left out | `RunnerTests.swift`: `theQueueIsKeptOutOfBackups` |

**Images and payloads from outside are checked and limited.**

| Place and situation | Held by |
| --- | --- |
| Images: https only, also after redirects, with a limit of redirects, size and time | `image_store_test.dart`: "rejects non-https network images"; `image_download_test.dart` |
| Images that declare too many pixels | `image_store_test.dart`, `icon_store_test.dart` |
| Android: a remote payload whose content is not a JSON object changes nothing | `LiveUpdatesPushOrderTest.java`: `aMalformedEarlyUpdateIsDropped`, `aRemoteStartWithMalformedContentChangesNothing`, `aRemoteEndWithMalformedContentChangesNothing` |
<!-- /repo-specific -->

### Review

- Every pull request gets a security review by a reviewer who did not write
  the change. A change that touches a promise gets two.
- The review ends with the commit status `security-review` on the reviewed
  commit, which the `main` branch requires. It does not carry over to a new
  commit: review that one again.
- Any open finding, or anything that could not be checked, keeps the pull
  request from being merged. Documenting a weakness, leaving it for the next
  version or skipping its test does not close it.
- A fix comes with a test that fails without it.
- One pull request has one purpose and stays small enough to be read in
  full: split it when it changes more than about 1,000 lines besides tests
  and generated files.

## Pull requests and CI

- Work on a branch, open a pull request and squash-merge it once every CI
  job and the [security review](#review) pass. The squash commit takes the
  pull request's title and the messages of its commits, so write each
  commit message as it should read on main.
- Workflows run with read-only repository permissions (`contents: read`)
  and use no secrets. Pull requests from forks use the `pull_request`
  event, never `pull_request_target`. Workflows of first-time contributors
  wait for approval.
- Actions are pinned to a full commit SHA, with the version in a comment.
  Dependabot updates them.
- Pull requests that change only Markdown files and `docs/` skip the builds
  and tests that the change cannot affect; required checks still report.

<!-- repo-specific: ci -->
CI (`.github/workflows/ci.yaml`) runs these jobs on the stable Flutter in
`.fvmrc`: `analyze-test`, `analyze-test-lowest`, `build-android`,
`android-unit-test`, `build-ios` with Swift Package Manager (which also runs
the Swift unit tests, and builds a new app that uses `live_updates_fcm` with
the versions in `pubspec.lock`) and with CocoaPods, and `build-ios-xcode-27`
(both dependency managers in one job). The integration tests
(`.github/workflows/integration.yaml`) run on an iOS simulator and Android
emulators; the iOS test on the Xcode 27 image runs only in that workflow's
weekly scheduled run and when it is started by hand. A new push to a pull
request cancels the runs of its previous commit. A `changes` job runs first
and decides which platforms a pull request can affect. Changes only under the
`android/` directories of a package or its example (and the Android
integration test script) skip the iOS jobs. Changes only under `ios/`
directories (and asset catalogs) skip the Android jobs. Changes only to `*.md`
files and `docs/` leave only `analyze-test` doing real work. Changes only
under `tool/ruby/` (the gems of the tests of the iOS create script) skip the
Android and iOS jobs. Skipped required checks still report: the `build-ios`
checks run on Linux with every step skipped. The weekly workflow
(`.github/workflows/weekly.yaml`) runs the analysis, the tests and the Android
and iOS (Swift Package Manager and CocoaPods) example builds on the latest
Flutter beta. The tests of the iOS create script use the gems in
`tool/ruby/Gemfile.lock`, and in `analyze-test-lowest` those in
`tool/ruby/lowest/Gemfile.lock`, which has the lowest xcodeproj that the
script installs. CI installs them with Bundler, which checks each one against
its checksum in the lock file, and Dependabot updates them (except that lowest
xcodeproj). A job fails when a gem of the lock file has no checksum; if an
update leaves one out, run `bundle lock --add-checksums` in that directory and
push the lock file to the update's branch.
<!-- /repo-specific -->

## History and commits

- Everything pushed is public and stays in the history, even after it is
  removed from a later commit. Check the diff and the commit message before
  every push.
- Never commit secrets (tokens, keys, passwords) or personal details (email
  addresses, local paths, user or machine names), including in scripts,
  sample output and logs.
- Commits use the GitHub `noreply` email address.
- `main` is changed only through pull requests; its history is never
  rewritten.

Releases follow [releasing.md](releasing.md).
