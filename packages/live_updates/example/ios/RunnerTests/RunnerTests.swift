import ActivityKit
import Foundation
import Testing
import UIKit

@testable import live_updates

/// Content-state decoding: APNs pushes come from a server and may be
/// incomplete or malformed in parts.
struct ContentStateDecodingTests {
  private func decode(_ json: String) throws -> LiveUpdatesAttributes.ContentState {
    try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self, from: Data(json.utf8))
  }

  @Test func optionalKeysMayBeMissing() throws {
    let state = try decode(#"{"title":"Order"}"#)
    #expect(state.title == "Order")
    #expect(state.metrics.isEmpty)
    #expect(state.steps == nil)
    #expect(state.journey == nil)
    #expect(state.actions.isEmpty)
  }

  @Test func aBadMetricIsSkippedNotTheWholeState() throws {
    let state = try decode(
      #"{"title":"T","metrics":[{"type":"integer","value":2},{"label":"x"},"#
        + #"{"label":"Gate","type":"text","value":"B12"}]}"#)
    #expect(state.metrics.count == 2)  // the one without a type is skipped
    #expect(state.metrics[0].number == 2)
    #expect(state.metrics[0].label == "")
    #expect(state.metrics[1].text == "B12")
  }

  @Test func stepsDefaultTheCurrentStage() throws {
    let state = try decode(#"{"title":"T","steps":{"labels":["A","B"]}}"#)
    #expect(state.steps?.labels == ["A", "B"])
    #expect(state.steps?.current == 0)
  }

  @Test func progressFromAPushIsKeptBetweenZeroAndOne() throws {
    #expect(try decode(#"{"title":"T","progress":60}"#).progress == 1)
    #expect(try decode(#"{"title":"T","progress":-1}"#).progress == 0)
    #expect(try decode(#"{"title":"T","progress":0.25}"#).progress == 0.25)
    #expect(try decode(#"{"title":"T"}"#).progress == nil)
  }

  @Test func aMalformedJourneyIsLeftOut() throws {
    let state = try decode(#"{"title":"T","journey":{"from":1}}"#)
    #expect(state.journey == nil)
  }

  @Test func theEndedStateHasNoButtonsOrRunningTimers() throws {
    let state = try decode(
      #"{"title":"Order","progress":0.5,"timerEnd":1893456000,"timerStart":1,"#
        + #""actions":[{"id":"call","title":"Call"}],"#
        + #""metrics":[{"label":"Stops","type":"integer","value":3},"#
        + #"{"label":"ETA","type":"timer","value":1893456000000},"#
        + #"{"label":"Wait","type":"stopwatch","value":1},"#
        + #"{"label":"Left","type":"pausedTimer","value":60000}]}"#)
    #expect(!state.actions.isEmpty)
    let ended = state.liveUpdatesEnded
    #expect(ended.title == "Order")
    #expect(ended.progress == 0.5)
    #expect(ended.actions.isEmpty)
    #expect(ended.timerStart == nil)
    #expect(ended.timerEnd == nil)
    #expect(ended.metrics.map(\.label) == ["Stops", "Left"])
  }

  private func content(_ json: String, staleIn seconds: Double? = nil, now: Date)
    throws -> ActivityContent<LiveUpdatesAttributes.ContentState>
  {
    ActivityContent(
      state: try decode(json), staleDate: seconds.map { now.addingTimeInterval($0) },
      relevanceScore: 0)
  }

  @Test func endKeepsWhatTheSystemShowsWhenNothingChanges() throws {
    let now = Date()
    let shown = try content(#"{"title":"Order","progress":0.5}"#, now: now)
    #expect(LiveUpdatesBridge.endedContent(final: nil, shown: shown, now: now) == nil)
    #expect(LiveUpdatesBridge.endedContent(final: nil, shown: nil, now: now) == nil)
    // A stale date without endedContent (endAt alone, or ios.staleDate) stays.
    let dated = try content(#"{"title":"Order"}"#, staleIn: 600, now: now)
    #expect(LiveUpdatesBridge.endedContent(final: nil, shown: dated, now: now) == nil)
    let final = LiveUpdatesBridge.endedContent(final: dated, shown: shown, now: now)
    #expect(final?.staleDate == dated.staleDate)
  }

  @Test func endStripsButtonsAndTimersFromTheShownContent() throws {
    let now = Date()
    let shown = try content(
      #"{"title":"Order","timerEnd":1893456000,"actions":[{"id":"a","title":"A"}]}"#,
      now: now)
    let ended = try #require(LiveUpdatesBridge.endedContent(final: nil, shown: shown, now: now))
    #expect(ended.state.title == "Order")
    #expect(ended.state.actions.isEmpty)
    #expect(ended.state.timerEnd == nil)
  }

  @Test func endDropsEndedContentNotShownYetButKeepsOneShown() throws {
    let now = Date()
    let json = #"{"title":"Order","endedContent":{"title":"Delivered"}}"#
    let coming = try content(json, staleIn: 600, now: now)
    let ended = try #require(LiveUpdatesBridge.endedContent(final: nil, shown: coming, now: now))
    #expect(ended.state.endedContent == nil)
    #expect(ended.staleDate == nil)
    let past = try content(json, staleIn: -60, now: now)
    #expect(LiveUpdatesBridge.endedContent(final: nil, shown: past, now: now) == nil)
  }

  @Test func extraImagesDecode() throws {
    let state = try decode(#"{"title":"T","extraImages":{"map":"lu_1.png"}}"#)
    #expect(state.extraImages == ["map": "lu_1.png"])
    // Malformed: left out, not the whole state, and one bad entry alone.
    #expect(try decode(#"{"title":"T","extraImages":3}"#).extraImages.isEmpty)
    #expect(
      try decode(#"{"title":"T","extraImages":{"map":"lu_1.png","bad":3}}"#).extraImages
        == ["map": "lu_1.png"])
    #expect(try decode(#"{"title":"T"}"#).extraImages.isEmpty)
  }

  @Test func extraDecodesAndMayBeMissing() throws {
    #expect(try decode(#"{"title":"T","extra":{"gate":"B12"}}"#).extra == ["gate": "B12"])
    // Sent only when it has values (0.5.0).
    #expect(try decode(#"{"title":"T"}"#).extra.isEmpty)
  }

  @Test func endedContentDecodes() throws {
    let state = try decode(#"{"title":"T","endedContent":{"title":"Done","body":"Enjoy"}}"#)
    #expect(state.endedContent == LiveUpdatesEndedContent(title: "Done", body: "Enjoy"))
    #expect(try decode(#"{"title":"T"}"#).endedContent == nil)
  }

  @Test func endedIconAndImageDecode() throws {
    let state = try decode(
      #"{"title":"T","endedContent":{"title":"Done","icon":{"symbol":"checkmark"},"image":"lu_b.png"}}"#)
    #expect(state.endedContent?.icon == LiveUpdatesIcon(symbol: "checkmark"))
    #expect(state.endedContent?.image == "lu_b.png")
    let bad = try decode(#"{"title":"T","endedContent":{"title":"Done","icon":3,"image":[]}}"#)
    #expect(bad.endedContent == LiveUpdatesEndedContent(title: "Done"))
  }

  @Test func aMalformedEndedContentIsLeftOut() throws {
    #expect(try decode(#"{"title":"T","endedContent":{"body":"x"}}"#).endedContent == nil)
    let state = try decode(#"{"title":"T","endedContent":{"title":"Done","body":3}}"#)
    #expect(state.endedContent == LiveUpdatesEndedContent(title: "Done"))
  }

  @Test func theTitleIsRequired() {
    #expect(throws: (any Error).self) { try decode(#"{"body":"no title"}"#) }
  }

  @Test func otherValuesOfTheWrongTypeAreLeftOut() throws {
    let state = try decode(
      #"{"title":"T","body":1,"progress":"half","route":false,"image":2,"#
        + #""timerStart":"now","timerEnd":[],"compactTrailing":3,"#
        + #""compactLeading":{},"minimal":true,"layout":4,"#
        + #""actions":[{"id":"a","title":"OK"},{"id":"b"},5],"#
        + #""extra":{"seat":"12A","gate":7}}"#)
    #expect(state.title == "T")
    #expect(state.body == nil)
    #expect(state.progress == nil)
    #expect(state.route == nil)
    #expect(state.image == nil)
    #expect(state.timerStart == nil)
    #expect(state.timerEnd == nil)
    #expect(state.compactTrailing == nil)
    #expect(state.compactLeading == nil)
    #expect(state.minimal == nil)
    #expect(state.layout == nil)
    // One bad action or extra value does not take the others with it.
    #expect(state.actions.map(\.id) == ["a"])
    #expect(state.extra == ["seat": "12A"])
    // A flag of the wrong type keeps the button, does not open the app and
    // asks for the unlock, as on Android. "true" as text is true.
    let flags = try decode(
      #"{"title":"T","actions":[{"id":"a","title":"A","opensApp":"yes","requiresUnlock":1},"#
        + #"{"id":"b","title":"B","opensApp":"TRUE","requiresUnlock":"false"},"#
        + #"{"id":"c","title":"C","requiresUnlock":null},{"id":"d","title":"D","requiresUnlock":"True"}]}"#)
    #expect(flags.actions.map(\.opensApp) == [false, true, false, false])
    #expect(flags.actions.map(\.requiresUnlock) == [true, true, false, true])
    #expect(flags.actions.map(\.flagsReadable) == [false, false, true, false])
    let notLists = try decode(#"{"title":"T","actions":"none","extra":["x"]}"#)
    #expect(notLists.actions.isEmpty)
    #expect(notLists.extra.isEmpty)
  }

  @Test(arguments: [
    "true", #""true""#, #""TRUE""#, "1", "0", "1.5", #""1""#, #""0""#, #""yes""#, #""no""#,
    "\"\"", #"" false""#, "{}", "[]", "[false]",
    // Only a boolean turns it off: nothing that looks like one does.
    #""false""#, #""False""#, #""fal\u017Fe""#,
  ])
  func aRequiresUnlockThatIsNotABooleanAsksForTheUnlock(_ value: String) throws {
    let state = try decode(
      #"{"title":"T","actions":[{"id":"a","title":"A","requiresUnlock":\#(value)}]}"#)
    #expect(state.actions.map(\.requiresUnlock) == [true])
  }

  @Test(arguments: ["1", "0", #""1""#, #""yes""#, #""false""#, "{}", "[true]"])
  func anOpensAppThatIsNotABooleanAsksForTheUnlockAndDoesNotOpenTheApp(_ value: String) throws {
    for unlock in ["", #","requiresUnlock":false"#] {
      let state = try decode(
        #"{"title":"T","actions":[{"id":"a","title":"A","opensApp":\#(value)\#(unlock)}]}"#)
      #expect(state.actions.map(\.opensApp) == [false])
      #expect(state.actions.map(\.requiresUnlock) == [true])
      #expect(state.actions.map(\.flagsReadable) == [false])
    }
  }

  @Test(arguments: [#""requiresUnlock":true"#, #""opensApp":1"#, #""opensApp":true"#])
  func buttonsWithTheSameIdAllAskForTheUnlockWhenOneDoes(_ flag: String) throws {
    // The app could not tell which of them was pressed.
    let state = try decode(
      #"{"title":"T","actions":[{"id":"a","title":"A"},{"id":"b","title":"B"},"#
        + #"{"id":"a","title":"C",\#(flag)}]}"#)
    // The system asks for it itself before a button opens the app.
    #expect(state.actions.map { $0.requiresUnlock || $0.opensApp } == [true, false, true])
    #expect(state.actions.map(\.requiresUnlock) == [true, false, !state.actions[2].opensApp])
  }

  @Test(arguments: [
    #"{"id":"1","requiresUnlock":true}"#, #"{"id":"1","title":5,"requiresUnlock":"no"}"#,
    #"{"id":"1","opensApp":true}"#,
  ])
  func aButtonThatIsLeftOutStillCountsForTheOthersWithItsId(_ other: String) throws {
    let state = try decode(
      #"{"title":"T","actions":[{"id":"1","title":"A"},{"id":"b","title":"B"},\#(other)]}"#)
    #expect(state.actions.map(\.id) == ["1", "b"])
    #expect(state.actions.map(\.requiresUnlock) == [true, false])
    // Earlier widget files leave it out too, and draw the first without it.
    for current in [true, false] {
      #expect(
        !LiveUpdatesBridge.mayRunWithoutUnlock([state.actions[0]], currentWidgets: current))
      #expect(LiveUpdatesBridge.mayRunWithoutUnlock([state.actions[1]], currentWidgets: current))
    }
  }

  @Test(arguments: ["1", "1.5", "1e3", "true", "12345678901234567890123", "[1]", "{}"])
  func aButtonThatIsLeftOutForAnIdThatIsNotTextCountsForAll(_ id: String) throws {
    let state = try decode(
      #"{"title":"T","actions":[{"id":"1","title":"A"},{"id":"o","title":"O","opensApp":true},"#
        + #"{"id":\#(id),"title":"C","requiresUnlock":true}]}"#)
    #expect(state.actions.map(\.id) == ["1", "o"])
    #expect(state.actions.map(\.requiresUnlock) == [true, false])
    #expect(state.actions.map(\.opensApp) == [false, true])
    for current in [true, false] {
      #expect(
        !LiveUpdatesBridge.mayRunWithoutUnlock([state.actions[0]], currentWidgets: current))
    }
  }

  @Test func aButtonThatIsLeftOutWithoutTheUnlockOrAnIdChangesNothing() throws {
    let state = try decode(
      #"{"title":"T","actions":[{"id":"1","title":"A"},{"id":"1"},{"id":1,"title":"B"},7,"#
        + #"{"title":"C","requiresUnlock":true},{"id":null,"title":"D","opensApp":true}]}"#)
    #expect(state.actions.map(\.requiresUnlock) == [false])
    #expect(LiveUpdatesBridge.mayRunWithoutUnlock(state.actions, currentWidgets: false))
  }

  @Test func aButtonKeepsItsFlagsWhenEncoded() throws {
    // The app encodes what the widget decodes.
    let actions = try decode(
      #"{"title":"T","actions":[{"id":"a","title":"A","opensApp":1},"#
        + #"{"id":"b","title":"B","opensApp":true,"icon":{"native":"pin"}},{"id":"c","title":"C"}]}"#
    ).actions
    let again = try JSONDecoder().decode(
      [LiveUpdatesAction].self, from: try JSONEncoder().encode(actions))
    #expect(again.map(\.id) == ["a", "b", "c"])
    #expect(again.map(\.opensApp) == [false, true, false])
    #expect(again.map(\.requiresUnlock) == [true, false, false])
    #expect(again.map(\.flagsReadable) == [true, true, true])
    #expect(again[1].icon == LiveUpdatesIcon(native: "pin"))
  }

  @Test func aPressWithoutTheUnlockRunsOnlyWhenNoButtonOfItsIdAsksForIt() throws {
    func mayRun(_ buttons: String..., currentWidgets: Bool) throws -> Bool {
      let json = #"{"title":"T","actions":[\#(buttons.joined(separator: ","))]}"#
      return LiveUpdatesBridge.mayRunWithoutUnlock(
        try decode(json).actions, currentWidgets: currentWidgets)
    }
    let plain = #"{"id":"a","title":"A"}"#
    let locked = #"{"id":"a","title":"A","requiresUnlock":true}"#
    let unreadable = #"{"id":"a","title":"A","requiresUnlock":1}"#
    // A press after the unlock comes through the other method. So one of a
    // button that asks for it was drawn by an earlier widget.
    #expect(try mayRun(plain, currentWidgets: true))
    #expect(try !mayRun(locked, currentWidgets: true))
    #expect(try !mayRun(unreadable, currentWidgets: true))
    #expect(try !mayRun(plain, unreadable, currentWidgets: true))
    // Earlier widgets have one method for both, and draw the button without
    // the unlock when they cannot read its flags.
    #expect(try mayRun(plain, currentWidgets: false))
    #expect(try mayRun(locked, currentWidgets: false))
    #expect(try !mayRun(unreadable, currentWidgets: false))
    #expect(try !mayRun(plain, unreadable, currentWidgets: false))
    // Nor does anything tell which of several buttons with the same id was
    // pressed: they draw each with its own flags.
    #expect(try !mayRun(plain, locked, currentWidgets: false))
    #expect(try !mayRun(locked, plain, currentWidgets: false))
    #expect(try !mayRun(locked, locked, currentWidgets: false))
    #expect(try mayRun(plain, plain, currentWidgets: false))
    // Files before 0.7.4 reject the content for one as text. The widget may
    // still show what came before.
    let text = #"{"id":"a","title":"A","requiresUnlock":"true"}"#
    #expect(try !mayRun(text, currentWidgets: false))
    #expect(try !mayRun(text, currentWidgets: true))
    let opening = #"{"id":"a","title":"A","opensApp":true}"#
    for current in [true, false] {
      // A link in all widget files: this press is of an earlier drawing.
      #expect(try !mayRun(opening, currentWidgets: current))
      #expect(try !mayRun(plain, opening, currentWidgets: current))
      #expect(try !mayRun(opening, plain, currentWidgets: current))
    }
  }

  @Test(arguments: ["requiresUnlock", "opensApp"])
  func whatTheAppItselfSendsSharesTheUnlockToo(_ flag: String) throws {
    // The app may still have it as it made it, not as the widget decodes it.
    let json =
      #"{"title":"T","actions":[{"id":"a","title":"A"},{"id":"b","title":"B"},"#
      + #"{"id":"a","title":"C","\#(flag)":true}]}"#
    let sent = try Payload.decode(json).content.state
    let decoded = try decode(json)
    #expect(sent.actions == decoded.actions)
    #expect(sent.actions.prefix(2).map(\.requiresUnlock) == [true, false])
    // Nor does encoding it again change it.
    let again = try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self, from: try JSONEncoder().encode(sent))
    #expect(again.actions == sent.actions)
    let buttons = sent.actions.filter { $0.id == "a" }
    for current in [true, false] {
      #expect(!LiveUpdatesBridge.mayRunWithoutUnlock(buttons, currentWidgets: current))
    }
  }

  @Test(arguments: [
    "", #","requiresUnlock":null"#, #","requiresUnlock":false"#,
    #","opensApp":false,"requiresUnlock":false"#,
  ])
  func onlyAMissingOrClearNoAsksForNoUnlock(_ flag: String) throws {
    let state = try decode(#"{"title":"T","actions":[{"id":"a","title":"A"\#(flag)}]}"#)
    #expect(state.actions.map(\.requiresUnlock) == [false])
  }

  @Test func iconsDecodePerKey() throws {
    let state = try decode(
      #"{"title":"T","icon":{"asset":"assets/a.png"},"iosIcon":{"native":"pin"},"#
        + #""islandIcon":{"symbol":"shippingbox"},"#
        + #""actions":[{"id":"x","title":"X","icon":{"symbol":"xmark"},"androidIcon":{"native":"ic"}}]}"#)
    #expect(state.icon == LiveUpdatesIcon(asset: "assets/a.png"))
    #expect(state.iosIcon == LiveUpdatesIcon(native: "pin"))
    #expect(state.islandIcon == LiveUpdatesIcon(symbol: "shippingbox"))
    #expect(state.actions[0].icon == LiveUpdatesIcon(symbol: "xmark"))
    #expect(state.actions[0].iosIcon == nil)
  }

  @Test func aMalformedIconIsLeftOut() throws {
    let state = try decode(#"{"title":"T","icon":"pin","islandIcon":{"symbol":3}}"#)
    #expect(state.icon == nil)
    #expect(state.islandIcon == nil)
  }

  @Test func publicContentDecodesWithDefaults() throws {
    let state = try decode(#"{"title":"T","publicContent":{"title":"Delivery"}}"#)
    #expect(state.publicContent == LiveUpdatesPublicContent(title: "Delivery"))
    #expect(state.publicContent?.keepProgress == true)
    #expect(state.publicContent?.keepTimer == true)
    let full = try decode(
      #"{"title":"T","publicContent":{"title":"P","body":"B","keepProgress":false,"keepTimer":false}}"#)
    #expect(
      full.publicContent
        == LiveUpdatesPublicContent(title: "P", body: "B", keepProgress: false, keepTimer: false))
  }

  @Test func contentWithoutPublicContentStillDecodes() throws {
    #expect(try decode(#"{"title":"T"}"#).publicContent == nil)
  }

  @Test func aMalformedPublicContentStillHidesTheFullContent() throws {
    let hidden = LiveUpdatesPublicContent(title: "", keepProgress: false, keepTimer: false)
    let state = try decode(#"{"title":"T","publicContent":{"body":"no title"}}"#)
    #expect(state.title == "T")
    #expect(state.publicContent == hidden)
    #expect(try decode(#"{"title":"T","publicContent":"x"}"#).publicContent == hidden)
    #expect(try decode(#"{"title":"T","publicContent":null}"#).publicContent == nil)
  }

  @Test func aMalformedPublicBodyIsLeftOutNotThePublicContent() throws {
    let state = try decode(
      #"{"title":"T","publicContent":{"title":"Delivery","body":123,"keepProgress":null}}"#)
    #expect(state.publicContent == LiveUpdatesPublicContent(title: "Delivery"))
  }

  @Test func keepFlagsThatAreNotBooleansHideProgressAndTimer() throws {
    let state = try decode(
      #"{"title":"T","publicContent":{"title":"P","keepProgress":0,"keepTimer":"false"}}"#)
    #expect(
      state.publicContent
        == LiveUpdatesPublicContent(title: "P", keepProgress: false, keepTimer: false))
  }

  @Test func publicContentRoundTrips() throws {
    let state = LiveUpdatesAttributes.ContentState(
      title: "T", publicContent: LiveUpdatesPublicContent(title: "P", keepTimer: false))
    let data = try JSONEncoder().encode(state)
    #expect(try JSONDecoder().decode(LiveUpdatesAttributes.ContentState.self, from: data) == state)
  }

  @Test func aPausedTimerWinsAndStaysWhenEnded() throws {
    let state = try decode(
      #"{"title":"Run","timerPaused":754.5,"timerStart":1,"timerEnd":1893456000}"#)
    #expect(state.liveUpdatesTimerPaused == 754.5)
    #expect(state.liveUpdatesTimerStart == nil)
    #expect(state.liveUpdatesTimerEnd == nil)
    #expect(state.liveUpdatesHasTimer)
    #expect(state.liveUpdatesProgressInterval == nil)
    #expect(state.liveUpdatesEnded.timerPaused == 754.5)
    // Not a time to show: no timer.
    #expect(try decode(#"{"title":"T","timerPaused":"soon"}"#).liveUpdatesHasTimer == false)
    #expect(try decode(#"{"title":"T","timerPaused":1e12}"#).liveUpdatesHasTimer == false)
    #expect(try decode(#"{"title":"T","timerPaused":-3}"#).liveUpdatesTimerPaused == 0)
  }

  @Test func aCountdownWithAStartFillsTheBarWithoutAProgress() throws {
    let state = try decode(#"{"title":"Parking","timerStart":1000,"timerEnd":4600}"#)
    #expect(
      state.liveUpdatesProgressInterval
        == Date(timeIntervalSince1970: 1000)...Date(timeIntervalSince1970: 4600))
    #expect(state.liveUpdatesHasProgress)
    #expect(state.liveUpdatesPick(nil, fallback: ["progress", "timer"]) == "progress")
    // Its own progress wins; a start after the end or a stopwatch fills nothing.
    let own = try decode(#"{"title":"P","progress":0.5,"timerStart":1000,"timerEnd":4600}"#)
    #expect(own.liveUpdatesProgressInterval == nil)
    #expect(own.liveUpdatesHasProgress)
    #expect(
      try decode(#"{"title":"P","timerStart":4600,"timerEnd":1000}"#)
        .liveUpdatesHasProgress == false)
    #expect(try decode(#"{"title":"P","timerStart":1000}"#).liveUpdatesHasProgress == false)
    // An ended activity has no running timer, so no bar either.
    #expect(state.liveUpdatesEnded.liveUpdatesHasProgress == false)
  }

  @Test func thePublicStateNeedsBothKeepFlagsForTheTimeBar() throws {
    func state(keepProgress: Bool, keepTimer: Bool) throws -> LiveUpdatesAttributes.ContentState {
      try decode(
        #"{"title":"T","timerStart":1000,"timerEnd":4600,"timerPaused":null,"#
          + #""publicContent":{"title":"P","keepProgress":\#(keepProgress),"#
          + #""keepTimer":\#(keepTimer)}}"#
      ).liveUpdatesPublicState
    }
    #expect(try state(keepProgress: true, keepTimer: true).liveUpdatesHasProgress)
    let noProgress = try state(keepProgress: false, keepTimer: true)
    #expect(!noProgress.liveUpdatesHasProgress)
    #expect(noProgress.liveUpdatesTimerEnd != nil)
    let noTimer = try state(keepProgress: true, keepTimer: false)
    #expect(!noTimer.liveUpdatesHasTimer)
    let paused = try decode(
      #"{"title":"T","timerPaused":60,"publicContent":{"title":"P","keepTimer":false}}"#)
    #expect(paused.liveUpdatesPublicState.timerPaused == nil)
    #expect(
      try decode(#"{"title":"T","timerPaused":60,"publicContent":{"title":"P"}}"#)
        .liveUpdatesPublicState.timerPaused == 60)
  }

  @Test func assetIconFileNameMatchesDart() {
    // Same value as IconStore.fileName('assets/parcel.png') in Dart.
    let url = LiveUpdatesImages.iconURL(asset: "assets/parcel.png")
    #expect(url == nil || url?.lastPathComponent == "e036be2e00f1bd26358db437e998432d.png")
    #expect(url == nil || url?.deletingLastPathComponent().lastPathComponent == "icons")
  }
}

/// A press as the bridge queues it (`attempts`: runs that took it).
private func press(
  _ update: String, _ action: String, openApp: Bool = false, at: Date = Date(),
  attempts: Int = 0
) -> String {
  var fields: [String: Any] = [
    "id": UUID().uuidString, "update": update, "action": action,
    "at": Int64(at.timeIntervalSince1970 * 1000), "openApp": openApp,
  ]
  if attempts > 0 { fields["attempts"] = attempts }
  return LiveUpdatesBridge.jsonString(fields)!
}

/// Button press routing between the app's Dart listeners and the background
/// handler. Uses the bridge's real queue, so the tests run one at a time.
/// Engine ids 1001 and 1002 stay clear of the host app's own engine.
@MainActor
@Suite(.serialized)
struct PressRoutingTests {
  init() {
    LiveUpdatesBridge.pendingActions = []
    LiveUpdatesBridge.actionsInFlight = []
    LiveUpdatesBridge.inFlightRecovered = true
    LiveUpdatesBridge.waitingIntents = [:]
    // No background handler: queued presses stay in the queue for checking.
    LiveUpdatesBridge.store(LiveUpdatesBridge.dispatcherName, nil)
    LiveUpdatesBridge.engineDetached(1001)
    LiveUpdatesBridge.engineDetached(1002)
  }

  private var queued: [String] {
    LiveUpdatesBridge.pendingActions
  }

  /// Presses go to Dart only while the app is active (the test host is).
  private var appActive: Bool { UIApplication.shared.applicationState == .active }

  @Test func aPerUpdateListenerTakesOnlyItsPresses() async throws {
    try #require(appActive)
    let a = press("a", "x")
    let b = press("b", "y")
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: ["a"], heldIds: [], engineId: 1001)
    LiveUpdatesBridge.requeueActions([a, b])
    #expect(got == [a])
    #expect(queued == [b])
    // The background handler takes what the app does not.
    let before = LiveUpdatesBridge.takeCount
    #expect(LiveUpdatesBridge.takeQueuedActions() == [b])
    #expect(LiveUpdatesBridge.takeCount == before + 1)
  }

  @Test func wideningTheFilterHandsOverQueuedPresses() async throws {
    try #require(appActive)
    let b = press("b", "y")
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: ["a"], heldIds: [], engineId: 1001)
    LiveUpdatesBridge.requeueActions([b])
    #expect(got.isEmpty)
    // Another engine cannot change this engine's filter.
    LiveUpdatesBridge.setActionFilter(nil, heldIds: [], engineId: 1002)
    #expect(got.isEmpty)
    LiveUpdatesBridge.setActionFilter(nil, heldIds: [], engineId: 1001)
    #expect(got == [b])
  }

  @Test func aBackgroundEngineDoesNotTakeOverPresses() async throws {
    try #require(appActive)
    let x = press("a", "x")
    let y = press("a", "y")
    var app: [String] = []
    var background: [String] = []
    LiveUpdatesBridge.observeActions(
      { app.append($0) }, activityIds: nil, heldIds: [], engineId: 1001)
    // The background handler's engine listens too (such as through the
    // app's shared set-up code): it neither takes the presses nor, when it
    // goes away, the app's listener.
    LiveUpdatesBridge.markBackgroundEngine(1002)
    LiveUpdatesBridge.observeActions(
      { background.append($0) }, activityIds: nil, heldIds: [], engineId: 1002)
    LiveUpdatesBridge.setActionFilter(["none"], heldIds: [], engineId: 1002)
    LiveUpdatesBridge.requeueActions([x])
    LiveUpdatesBridge.engineDetached(1002)
    LiveUpdatesBridge.requeueActions([y])
    #expect(app == [x, y])
    #expect(background.isEmpty)
    #expect(queued.isEmpty)
  }

  @Test func requeuedPressesGoBeforeLaterOnes() async throws {
    let first = press("u", "first", at: Date().addingTimeInterval(-1))
    let second = press("u", "second")
    LiveUpdatesBridge.pendingActions = [second]
    LiveUpdatesBridge.requeueActions([first])
    #expect(queued == [first, second])
  }

  @Test func pressesHandedBackOneAtATimeKeepTheirOrder() async throws {
    let now = Date()
    let first = press("u", "first", at: now.addingTimeInterval(-3))
    let second = press("u", "second", at: now.addingTimeInterval(-2))
    let third = press("u", "third", at: now.addingTimeInterval(-1))
    let later = press("u", "later", at: now)
    LiveUpdatesBridge.pendingActions = [later]
    // A busy listener hands back each press as it comes.
    LiveUpdatesBridge.requeueActions([second])
    LiveUpdatesBridge.requeueActions([third])
    LiveUpdatesBridge.requeueActions([first])
    #expect(queued == [first, second, third, later])
  }

  /// What is logged; other tests may log at the same time.
  private final class Logged: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    var texts: [String] { lock.withLock { items } }
    func add(_ text: String) { lock.withLock { items.append(text) } }
  }

  @Test func eachWayToAPressTellsWhetherTheUnlockCame() async throws {
    guard #available(iOS 26.0, *) else { return }
    try #require(ActivityAuthorizationInfo().areActivitiesEnabled)
    let json = #"""
      {"title":"T","actions":[{"id":"run","title":"A"},
      {"id":"locked","title":"B","requiresUnlock":true},
      {"id":"unreadable","title":"C","requiresUnlock":1},
      {"id":"two","title":"D"},{"id":"two","title":"E","requiresUnlock":true}]}
      """#
    let id = try LiveUpdatesBridge.start(json)
    LiveUpdatesBridge.pendingActions = []
    let logged = Logged()
    let log = LiveUpdatesBridge.log
    defer { LiveUpdatesBridge.log = log }
    LiveUpdatesBridge.log = { logged.add($0) }
    let locked = ["locked", "unreadable", "two"]
    // Earlier widget files have one method for all presses, and they asked for
    // the unlock before one that they can read and that has its id alone. The
    // app writes the flag that it could not read as `true`, so they can.
    for (current, runs) in [(true, 0), (false, 2)] {
      LiveUpdatesBridge.$hasCurrentWidgets.withValue(current) {
        let before = logged.texts.count
        for action in locked { LiveUpdatesBridge.enqueueAction(id, actionId: action) }
        #expect(queued.count == runs)
        let ignored = logged.texts.dropFirst(before).filter { $0.contains("press was ignored") }
        #expect(ignored.count == 3 - runs)
        for text in [id] + locked { #expect(!ignored.contains { $0.contains(text) }) }
        LiveUpdatesBridge.pendingActions = []
        LiveUpdatesBridge.enqueueAction(id, actionId: "run")
        #expect(queued.count == 1)
      }
      if current { LiveUpdatesBridge.pendingActions = [] }
    }
    // Any app can open a URL: only for a button that opens the app.
    for action in ["run"] + locked {
      let url = try #require(
        URL(string: "\(LiveUpdatesBridge.tapScheme)://action?activity=\(id)&action=\(action)"))
      #expect(LiveUpdatesBridge.handleURL(url))
    }
    #expect(queued.count == 1)
    for action in locked { LiveUpdatesBridge.enqueueSecureAction(id, actionId: action) }
    #expect(queued.count == 4)
    LiveUpdatesBridge.pendingActions = []
    for activity in Activity<LiveUpdatesAttributes>.activities where activity.id == id {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  /// Content as a push brings it: the system keeps what the server sent, and
  /// the app and its widget decode it by themselves. It finds the activities of
  /// the app by the name of this type, without the name around it.
  private enum Pushed {
    struct LiveUpdatesAttributes: ActivityAttributes {
      struct ContentState: Codable, Hashable {
        struct Action: Codable, Hashable {
          let id: String
          let title: String
          var requiresUnlock: Int?
          var opensApp: String?
        }
        let title: String
        let actions: [Action]
      }
      let key: String
    }
  }

  @Test func aPushedFlagThatIsNotABooleanNeedsThePressAfterTheUnlock() async throws {
    guard #available(iOS 26.0, *) else { return }
    try #require(ActivityAuthorizationInfo().areActivitiesEnabled)
    let pushed = try Activity.request(
      attributes: Pushed.LiveUpdatesAttributes(key: "pushed-flag"),
      content: ActivityContent(
        state: .init(
          title: "T",
          actions: [
            .init(id: "run", title: "A"), .init(id: "unlock", title: "B", requiresUnlock: 1),
            .init(id: "opens", title: "C", opensApp: "yes"),
          ]), staleDate: nil))
    let id = pushed.id
    var found: Activity<LiveUpdatesAttributes>?
    for _ in 0..<200 where found == nil {
      found = Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }
      if found == nil { try? await Task.sleep(for: .milliseconds(10)) }
    }
    if found == nil { await pushed.end(nil, dismissalPolicy: .immediate) }
    let activity = try #require(found)
    #expect(activity.attributes.key == "pushed-flag")
    #expect(activity.content.state.actions.map(\.requiresUnlock) == [false, true, true])
    #expect(activity.content.state.actions.map(\.opensApp) == [false, false, false])
    // Earlier widget files took both flags as `false`, so they did not ask, or
    // did not show the content.
    for current in [true, false] {
      LiveUpdatesBridge.$hasCurrentWidgets.withValue(current) {
        LiveUpdatesBridge.pendingActions = []
        for action in ["unlock", "opens"] {
          LiveUpdatesBridge.enqueueAction(id, actionId: action)
        }
        #expect(queued.isEmpty)
        LiveUpdatesBridge.enqueueAction(id, actionId: "run")
        #expect(queued.count == 1)
        for action in ["unlock", "opens"] {
          LiveUpdatesBridge.enqueueSecureAction(id, actionId: action)
        }
        #expect(queued.count == 3)
      }
    }
    LiveUpdatesBridge.pendingActions = []
    await activity.end(nil, dismissalPolicy: .immediate)
  }

  @Test func eachOfTwoActivitiesWithOneKeyGoesByItsOwnContent() async throws {
    guard #available(iOS 26.0, *) else { return }
    try #require(ActivityAuthorizationInfo().areActivitiesEnabled)
    // As a push-to-start for a key that is running adds a second one.
    let key = "two-of-one-key"
    let plain = #"{"title":"T","actions":[{"id":"a","title":"A"}]}"#
    let locked = #"{"title":"T","actions":[{"id":"a","title":"A","requiresUnlock":true}]}"#
    let first = try LiveUpdatesBridge.request(try Payload.decode(plain), key: key)
    let second = try LiveUpdatesBridge.request(try Payload.decode(locked), key: key)
    LiveUpdatesBridge.pendingActions = []
    LiveUpdatesBridge.$hasCurrentWidgets.withValue(true) {
      LiveUpdatesBridge.enqueueAction(second.id, actionId: "a")
      #expect(queued.isEmpty)
      LiveUpdatesBridge.enqueueAction(first.id, actionId: "a")
      #expect(queued.count == 1)
    }
    LiveUpdatesBridge.pendingActions = []
    for activity in [first, second] {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }

  /// The screen can show a button for a moment after the content changed.
  @Test func aPressOfAButtonThatIsGoneIsIgnored() async throws {
    guard #available(iOS 26.0, *) else { return }
    try #require(ActivityAuthorizationInfo().areActivitiesEnabled)
    func content(_ buttons: String) throws -> ActivityContent<LiveUpdatesAttributes.ContentState> {
      try Payload.decode(#"{"title":"T","actions":[\#(buttons)]}"#).content
    }
    let plain = #"{"id":"a","title":"A"}"#
    let locked = #"{"id":"a","title":"A","requiresUnlock":true}"#
    let other = #"{"id":"b","title":"B"}"#
    let activity = try LiveUpdatesBridge.request(
      try Payload.decode(#"{"title":"T","actions":[\#(plain)]}"#), key: "gone-button")
    // The content can still be the one before for a moment after an update.
    func update(_ buttons: String) async throws {
      let new = try content(buttons)
      await activity.update(new)
      for _ in 0..<200 where activity.content.state.actions != new.state.actions {
        try await Task.sleep(for: .milliseconds(10))
      }
      try #require(activity.content.state.actions == new.state.actions)
    }
    LiveUpdatesBridge.pendingActions = []
    for current in [true, false] {
      try await LiveUpdatesBridge.$hasCurrentWidgets.withValue(current) {
        for before in [plain, locked] {
          try await update(plain)
          LiveUpdatesBridge.enqueueAction(activity.id, actionId: "a")
          #expect(queued.count == 1)
          LiveUpdatesBridge.pendingActions = []
          try await update(before)
          for last in ["", other] {
            try await update(last)
            LiveUpdatesBridge.enqueueAction(activity.id, actionId: "a")
            LiveUpdatesBridge.enqueueSecureAction(activity.id, actionId: "a")
            #expect(queued.isEmpty)
          }
        }
      }
    }
    LiveUpdatesBridge.pendingActions = []
    await activity.end(nil, dismissalPolicy: .immediate)
  }

  /// The widget changes to the ended content by itself: it is no new content.
  @Test func theEndedContentAtEndAtStopsNoButton() async throws {
    guard #available(iOS 26.0, *) else { return }
    try #require(ActivityAuthorizationInfo().areActivitiesEnabled)
    // `endAt` comes from Dart as the stale date.
    let endAt = Int(Date().timeIntervalSince1970) + 1
    let activity = try LiveUpdatesBridge.request(
      try Payload.decode(
        #"{"title":"T","actions":[{"id":"a","title":"A"},"#
          + #"{"id":"b","title":"B","requiresUnlock":true}],"#
          + #""staleDate":\#(endAt),"endedContent":{"title":"E"}}"#), key: "ended-button")
    try await Task.sleep(for: .seconds(2))
    let staleDate = try #require(activity.content.staleDate)
    try #require(staleDate <= Date())
    try #require(activity.content.state.endedContent?.title == "E")
    for current in [true, false] {
      LiveUpdatesBridge.$hasCurrentWidgets.withValue(current) {
        LiveUpdatesBridge.pendingActions = []
        LiveUpdatesBridge.enqueueAction(activity.id, actionId: "a")
        #expect(queued.count == 1)
        // Earlier widget files send this only after the unlock.
        LiveUpdatesBridge.enqueueAction(activity.id, actionId: "b")
        #expect(queued.count == (current ? 1 : 2))
        LiveUpdatesBridge.pendingActions = []
        LiveUpdatesBridge.enqueueSecureAction(activity.id, actionId: "b")
        #expect(queued.count == 1)
      }
    }
    LiveUpdatesBridge.pendingActions = []
    await activity.end(nil, dismissalPolicy: .immediate)
  }

  @Test func theQueueIsKeptOutOfBackups() throws {
    let x = press("u", "x")
    LiveUpdatesBridge.pendingActions = [x]
    let url = try #require(LiveUpdatesBridge.storeURL(LiveUpdatesBridge.pendingActionsName))
    let folder = url.deletingLastPathComponent()
    let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
    #expect(FileManager.default.fileExists(atPath: url.path))
    #expect(queued == [x])
    LiveUpdatesBridge.pendingActions = []
    #expect(!FileManager.default.fileExists(atPath: url.path))
  }

  @Test func aDetachedEngineNoLongerTakesPresses() async throws {
    try #require(appActive)
    let x = press("a", "x")
    let y = press("a", "y")
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: nil, heldIds: [], engineId: 1001)
    LiveUpdatesBridge.engineDetached(1002)  // another engine: still listening
    LiveUpdatesBridge.requeueActions([x])
    #expect(got == [x])
    LiveUpdatesBridge.engineDetached(1001)
    LiveUpdatesBridge.requeueActions([y])
    #expect(got == [x])
    #expect(queued == [y])
  }

  @Test func unobservingLeavesPressesForTheBackground() async throws {
    try #require(appActive)
    let x = press("a", "x")
    let y = press("a", "y")
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: nil, heldIds: [], engineId: 1001)
    LiveUpdatesBridge.unobserveActions(1002)  // not the owner: ignored
    LiveUpdatesBridge.requeueActions([x])
    LiveUpdatesBridge.unobserveActions(1001)
    LiveUpdatesBridge.requeueActions([y])
    #expect(got == [x])
    #expect(queued == [y])
  }

  @Test func openAppPressesWaitForTheApp() async throws {
    try #require(appActive)
    let open = press("a", "details", openApp: true)
    let cancel = press("a", "cancel")
    LiveUpdatesBridge.requeueActions([open, cancel])
    // The background handler never takes a press that opens the app.
    #expect(LiveUpdatesBridge.takeQueuedActions() == [cancel])
    #expect(queued == [open])
    #expect(!LiveUpdatesBridge.hasQueuedBackgroundActions)
    // However late the app listens, it gets it.
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: nil, heldIds: [], engineId: 1001)
    #expect(got == [open])
    #expect(queued.isEmpty)
  }

  @Test func openAppPressesOfAnUpdateNoLongerShownAreDropped() {
    let openA = press("a", "details", openApp: true)
    let openB = press("b", "details", openApp: true)
    let openC = press("c", "details", openApp: true)
    let cancelA = press("a", "cancel")
    LiveUpdatesBridge.pendingActions = [openA, cancelA, openB, openC]
    LiveUpdatesBridge.dropOpenAppPresses(of: "a")
    #expect(queued == [cancelA, openB, openC])
    // endAll: every update but the ones still running.
    LiveUpdatesBridge.dropOpenAppPresses(keeping: ["c"])
    #expect(queued == [cancelA, openC])
    LiveUpdatesBridge.dropOpenAppPresses(keeping: [])
    #expect(queued == [cancelA])
  }

  @Test func openAppPressesThatWaitAreCounted() {
    let old = press("a", "details", openApp: true, at: Date().addingTimeInterval(-60))
    let new = press("a", "details", openApp: true)
    let cancel = press("a", "cancel", at: Date().addingTimeInterval(-60))
    LiveUpdatesBridge.pendingActions = [old, new, cancel]
    #expect(LiveUpdatesBridge.waitingOpenAppPresses == 1)
    let facts = try? JSONSerialization.jsonObject(
      with: Data(LiveUpdatesBridge.diagnosticsJson().utf8)) as? [String: Any]
    #expect(facts?["waitingOpenAppPresses"] as? Int == 1)
  }

  private func idOf(_ press: String?) -> String? {
    guard let press,
      let fields = try? JSONSerialization.jsonObject(with: Data(press.utf8)) as? [String: Any]
    else { return nil }
    return fields["id"] as? String
  }

  @Test func theBackgroundHandlerTakesOnePressAtATime() throws {
    let first = press("u", "first")
    let second = press("u", "second")
    LiveUpdatesBridge.pendingActions = [first, second]
    let before = LiveUpdatesBridge.takeCount
    let taken = LiveUpdatesBridge.takeQueuedAction()
    #expect(idOf(taken) == idOf(first))
    #expect(LiveUpdatesBridge.takeCount == before + 1)
    // Kept until the handler finished it.
    #expect(LiveUpdatesBridge.actionsInFlight.map { idOf($0) } == [idOf(first)])
    #expect(queued == [second])
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(first)))
    #expect(LiveUpdatesBridge.actionsInFlight.isEmpty)
    let next = LiveUpdatesBridge.takeQueuedAction()
    #expect(idOf(next) == idOf(second))
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(second)))
    #expect(LiveUpdatesBridge.takeQueuedAction() == nil)
    #expect(LiveUpdatesBridge.takeCount == before + 3)
  }

  @Test func pressesARunDidNotFinishAreQueuedAgain() throws {
    let slow = press("u", "slow")
    let next = press("u", "next")
    LiveUpdatesBridge.pendingActions = [slow]
    _ = LiveUpdatesBridge.takeQueuedAction()
    LiveUpdatesBridge.pendingActions = LiveUpdatesBridge.pendingActions + [next]
    // The run timed out before the handler finished: queued again with the
    // same id, so the app can tell it came before, after the presses queued
    // since, so that a handler that keeps running too long does not hold
    // them up.
    LiveUpdatesBridge.requeueActionsInFlight()
    #expect(LiveUpdatesBridge.actionsInFlight.isEmpty)
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(next))
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(next)))
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(slow))
    // At most `maxPressAttempts` runs; then it is dropped.
    for _ in 2..<LiveUpdatesBridge.maxPressAttempts {
      LiveUpdatesBridge.requeueActionsInFlight()
      #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(slow))
    }
    LiveUpdatesBridge.requeueActionsInFlight()
    #expect(LiveUpdatesBridge.takeQueuedAction() == nil)
  }

  @Test func aPressARunDidNotFinishGoesToTheAppListener() async throws {
    try #require(appActive)
    let slow = press("u", "slow")
    LiveUpdatesBridge.pendingActions = [slow]
    _ = LiveUpdatesBridge.takeQueuedAction()
    // The app came to the foreground and listens while the run times out.
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: nil, heldIds: [], engineId: 1001)
    #expect(got.isEmpty)
    LiveUpdatesBridge.requeueActionsInFlight()
    #expect(got.map { idOf($0) } == [idOf(slow)])
    #expect(queued.isEmpty)
  }

  @Test func aPressHandledAfterItsRunStoppedDoesNotComeAgain() throws {
    let late = press("u", "late")
    LiveUpdatesBridge.pendingActions = [late]
    _ = LiveUpdatesBridge.takeQueuedAction()
    LiveUpdatesBridge.requeueActionsInFlight()
    // The handler still finished it.
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(late)))
    #expect(LiveUpdatesBridge.takeQueuedAction() == nil)
  }

  @Test func pressesAnEarlierProcessDidNotFinishAreQueuedAgain() throws {
    let cut = press("u", "cut")
    let later = press("u", "later")
    LiveUpdatesBridge.pendingActions = [later]
    // Left by a process that ended while the handler ran: queued again,
    // after the others.
    LiveUpdatesBridge.actionsInFlight = [cut]
    LiveUpdatesBridge.inFlightRecovered = false
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(later))
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(later)))
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(cut))
    LiveUpdatesBridge.queuedActionHandled(try #require(idOf(cut)))
    #expect(LiveUpdatesBridge.takeQueuedAction() == nil)
  }

  @Test func pressesOfAPausedListenerWaitForItAndNotForTheBackgroundHandler() async throws {
    try #require(appActive)
    let a = press("a", "x")
    var got: [String] = []
    // Paused: it takes nothing and holds every press.
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: [], heldIds: nil, engineId: 1001)
    LiveUpdatesBridge.requeueActions([a])
    #expect(got.isEmpty)
    #expect(queued == [a])
    #expect(!LiveUpdatesBridge.hasQueuedBackgroundActions)
    #expect(LiveUpdatesBridge.takeQueuedAction() == nil)
    // Resumed: it gets the press.
    LiveUpdatesBridge.setActionFilter(nil, heldIds: [], engineId: 1001)
    #expect(got == [a])
    #expect(queued.isEmpty)
  }

  @Test func aPausedPerUpdateListenerHoldsOnlyItsUpdate() async throws {
    try #require(appActive)
    let a = press("a", "x")
    let b = press("b", "y")
    var got: [String] = []
    LiveUpdatesBridge.observeActions(
      { got.append($0) }, activityIds: [], heldIds: ["a"], engineId: 1001)
    LiveUpdatesBridge.requeueActions([a, b])
    #expect(got.isEmpty)
    #expect(LiveUpdatesBridge.takeQueuedActions() == [b])
    #expect(queued == [a])
  }

  @Test func heldPressesGoToTheBackgroundHandlerOnceTheListenerStops() async throws {
    try #require(appActive)
    let a = press("a", "x")
    LiveUpdatesBridge.observeActions({ _ in }, activityIds: [], heldIds: nil, engineId: 1001)
    LiveUpdatesBridge.requeueActions([a])
    #expect(!LiveUpdatesBridge.hasQueuedBackgroundActions)
    LiveUpdatesBridge.unobserveActions(1001)
    #expect(LiveUpdatesBridge.hasQueuedBackgroundActions)
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(a))
  }

  @Test func pressesNoRunTookComeBeforePressesARunDidNotFinish() throws {
    let retry = press("u", "retry", at: Date().addingTimeInterval(-5), attempts: 1)
    let fresh = press("u", "fresh")
    LiveUpdatesBridge.pendingActions = [retry, fresh]
    #expect(LiveUpdatesBridge.hasUntakenBackgroundActions)
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(fresh))
    #expect(!LiveUpdatesBridge.hasUntakenBackgroundActions)
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(retry))
  }

  @Test func aRunThatTimedOutStartsAgainOnlyForPressesNoRunTook() throws {
    let stuck = press("u", "stuck")
    let next = press("u", "next")
    LiveUpdatesBridge.pendingActions = [stuck]
    _ = LiveUpdatesBridge.takeQueuedAction()
    // Pressed while the handler ran the first press; then the run timed out.
    LiveUpdatesBridge.pendingActions = LiveUpdatesBridge.pendingActions + [next]
    LiveUpdatesBridge.requeueActionsInFlight()
    #expect(LiveUpdatesBridge.runsAgain(timedOut: true))
    // With only the stuck press left, it waits for a later run.
    LiveUpdatesBridge.pendingActions = LiveUpdatesBridge.pendingActions.filter {
      idOf($0) != idOf(next)
    }
    #expect(!LiveUpdatesBridge.runsAgain(timedOut: true))
    // After the handler finished, a run starts again for any press left.
    #expect(LiveUpdatesBridge.runsAgain(timedOut: false))
    LiveUpdatesBridge.pendingActions = []
    #expect(!LiveUpdatesBridge.runsAgain(timedOut: false))
  }

  @Test func atMostTheLatestPressesWaitAndNoneOlderThanADay() throws {
    let now = Date()
    let presses = (0..<(LiveUpdatesBridge.maxQueuedPresses + 50)).map {
      press("u", "p\($0)", at: now)
    }
    #expect(
      LiveUpdatesBridge.latestPresses(presses)
        == Array(presses.suffix(LiveUpdatesBridge.maxQueuedPresses)))
    let old = press("u", "old", at: now.addingTimeInterval(-24 * 3600 - 1))
    let day = press("u", "day", at: now.addingTimeInterval(-24 * 3600 + 1))
    // Not readable as a press: kept as it is.
    let other = "u\nx"
    #expect(LiveUpdatesBridge.recentPresses([old, day, other], now: now) == [day, other])
    // Older ones are not read from the queue, also without a new press.
    LiveUpdatesBridge.pendingActions = [old, day]
    #expect(LiveUpdatesBridge.pendingActions == [day])
    LiveUpdatesBridge.pendingActions = []
  }

  @Test func intentsWaitForTheRunThatTakesTheirPress() throws {
    let stuck = press("u", "stuck")
    let other = press("u", "other")
    let next = press("u", "next")
    let stuckId = try #require(idOf(stuck))
    let otherId = try #require(idOf(other))
    let nextId = try #require(idOf(next))
    LiveUpdatesBridge.pendingActions = [stuck, other]
    let stuckTakes = LiveUpdatesBridge.noteWaitingIntent(stuckId)
    #expect(stuckTakes == LiveUpdatesBridge.takeCount + 1)
    // Runs take the presses in order: the second one waits for one more.
    let otherTakes = LiveUpdatesBridge.noteWaitingIntent(otherId)
    #expect(otherTakes == LiveUpdatesBridge.takeCount + 2)
    LiveUpdatesBridge.pendingActions = [stuck]
    LiveUpdatesBridge.waitingIntents.removeValue(forKey: otherId)
    _ = LiveUpdatesBridge.takeQueuedAction()
    // Pressed 20 s ago, while the handler ran the stuck press.
    LiveUpdatesBridge.pendingActions = LiveUpdatesBridge.pendingActions + [next]
    let now = Date()
    let nextTakes = LiveUpdatesBridge.noteWaitingIntent(nextId, now: now.addingTimeInterval(-20))
    #expect(nextTakes == LiveUpdatesBridge.takeCount + 1)
    // The run timed out: the wait of the stuck press's intent ends, the
    // other one waits for the new run...
    LiveUpdatesBridge.requeueActionsInFlight()
    let takes = LiveUpdatesBridge.takesBeforeNextRun()
    #expect(takes >= stuckTakes)
    #expect(takes < nextTakes)
    // ... which ends before that intent runs out of time (25 s after its
    // press), but runs at least the minimum.
    let runTime = LiveUpdatesBridge.runTime(limit: 25, minimum: 2, now: now)
    #expect(abs(runTime - 5) < 0.01)
    #expect(
      LiveUpdatesBridge.runTime(limit: 25, minimum: 2, now: now.addingTimeInterval(4)) == 2)
    // Past its deadline the intent still waits 5 s: the minimum run ends
    // before that...
    #expect(
      LiveUpdatesBridge.runTime(limit: 25, minimum: 2, now: now.addingTimeInterval(7)) == 2)
    // ... but not once it stops waiting within the minimum: it no longer
    // bounds the run.
    #expect(
      LiveUpdatesBridge.runTime(limit: 25, minimum: 2, now: now.addingTimeInterval(9)) == 25)
    // It takes that press first, then the stuck one again.
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(next))
    #expect(LiveUpdatesBridge.takeCount >= nextTakes)
    #expect(idOf(LiveUpdatesBridge.takeQueuedAction()) == idOf(stuck))
    // Without intents waiting, a run takes the full time.
    #expect(LiveUpdatesBridge.runTime(limit: 25, minimum: 2) == 25)
  }

  @Test func intentsOfPressesTheAppHoldsDoNotWait() async throws {
    try #require(appActive)
    let held = press("a", "x")
    let heldId = try #require(idOf(held))
    LiveUpdatesBridge.observeActions({ _ in }, activityIds: [], heldIds: nil, engineId: 1001)
    LiveUpdatesBridge.requeueActions([held])
    #expect(LiveUpdatesBridge.noteWaitingIntent(heldId) == 0)
    #expect(LiveUpdatesBridge.waitingIntents.isEmpty)
  }

  @Test func pressesOfOlderVersionsAreUpgraded() throws {
    let upgraded = LiveUpdatesBridge.upgradedPress("a\nx")
    let fields = try #require(
      try JSONSerialization.jsonObject(with: Data(upgraded.utf8)) as? [String: Any])
    #expect(fields["update"] as? String == "a")
    #expect(fields["action"] as? String == "x")
    #expect(fields["openApp"] as? Bool == false)
    #expect((fields["id"] as? String)?.isEmpty == false)
    #expect(fields["at"] is NSNumber)
    // Current presses stay as they are.
    let current = press("a", "x")
    #expect(LiveUpdatesBridge.upgradedPress(current) == current)
  }
}

/// Starts, taps and tokens that come before Dart listens are kept for the
/// app's engine, not for engines that run the background action handler.
/// Uses the bridge's real state, so the tests run one at a time and restore
/// the host app's handlers.
@MainActor
@Suite(.serialized)
struct KeptEventTests {
  @Test func startsAreKeptForTheAppEngineOnly() {
    let saved = LiveUpdatesBridge.activityHandlers
    LiveUpdatesBridge.activityHandlers = [:]
    defer {
      LiveUpdatesBridge.engineDetached(1001)
      LiveUpdatesBridge.engineDetached(1002)
      LiveUpdatesBridge.activityHandlers.merge(saved) { new, _ in new }
    }
    let id = "kept-start-" + UUID().uuidString
    LiveUpdatesBridge.reportStarted(id)
    LiveUpdatesBridge.reportStarted(id)  // reported once
    var background: [String] = []
    LiveUpdatesBridge.markBackgroundEngine(1002)
    LiveUpdatesBridge.observeActivities({ background.append($0) }, engineId: 1002)
    #expect(background.filter { $0.contains("kept-start-") }.isEmpty)
    var app: [String] = []
    LiveUpdatesBridge.observeActivities({ app.append($0) }, engineId: 1001)
    let ours = { (events: [String]) in events.filter { $0.contains("kept-start-") } }
    #expect(ours(app) == ["started:\(id)"])
    // Then events as they happen, to both.
    let next = "kept-start-" + UUID().uuidString
    LiveUpdatesBridge.reportStarted(next)
    #expect(ours(app) == ["started:\(id)", "started:\(next)"])
    #expect(ours(background) == ["started:\(next)"])
  }

  /// Runs `body` with no tap handlers or pending taps, during the launch
  /// window, and restores the state afterwards.
  private func withFreshLaunch(_ body: () -> Void) {
    let saved = (
      LiveUpdatesBridge.tapHandlers, LiveUpdatesBridge.pendingTaps,
      LiveUpdatesBridge.launchTapJson, LiveUpdatesBridge.launchDecided,
      LiveUpdatesBridge.launchWindowEnd, LiveUpdatesBridge.launchTapWaiters
    )
    LiveUpdatesBridge.tapHandlers = [:]
    LiveUpdatesBridge.pendingTaps = []
    LiveUpdatesBridge.launchTapJson = nil
    LiveUpdatesBridge.launchDecided = false
    LiveUpdatesBridge.launchWindowEnd = .distantFuture
    LiveUpdatesBridge.launchTapWaiters = []
    defer {
      LiveUpdatesBridge.engineDetached(1001)
      LiveUpdatesBridge.tapHandlers.merge(saved.0) { new, _ in new }
      LiveUpdatesBridge.pendingTaps = saved.1
      LiveUpdatesBridge.launchTapJson = saved.2
      LiveUpdatesBridge.launchDecided = saved.3
      LiveUpdatesBridge.launchWindowEnd = saved.4
      LiveUpdatesBridge.launchTapWaiters = saved.5
    }
    body()
  }

  /// What a `launchTap` call answers at once (`nil`: it waits).
  private func readLaunchTap() -> String? {
    var answer: String?
    LiveUpdatesBridge.launchTap({ answer = $0 }, engineId: 1001)
    return answer
  }

  @Test func aTapBeforeTheAppWasActiveIsTheLaunchTap() {
    withFreshLaunch {
      LiveUpdatesBridge.deliverTap("launch")
      LiveUpdatesBridge.deliverTap("second")
      // The same launch tap on every read; later taps wait for a listener.
      #expect(readLaunchTap() == "launch")
      #expect(readLaunchTap() == "launch")
      var taps: [String] = []
      LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
      #expect(taps == ["second"])
      LiveUpdatesBridge.deliverTap("third")
      #expect(taps == ["second", "third"])
    }
  }

  @Test func launchTapWaitsForTheLaunchURL() {
    withFreshLaunch {
      // Dart may run before the scene hands over the launch URL, and may
      // already listen to taps.
      var answer: String?
      LiveUpdatesBridge.launchTap({ answer = $0 }, engineId: 1001)
      var taps: [String] = []
      LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
      #expect(answer == nil)
      LiveUpdatesBridge.deliverTap("launch")
      #expect(answer == "launch")
      #expect(taps.isEmpty)
      #expect(readLaunchTap() == "launch")
    }
  }

  @Test func launchTapIsNoneOnceTheAppIsActive() {
    withFreshLaunch {
      var answer: String?
      LiveUpdatesBridge.launchTap({ answer = $0 }, engineId: 1001)
      #expect(answer == nil)
      // What the app becoming active does.
      LiveUpdatesBridge.decideLaunch()
      #expect(answer == "")
      LiveUpdatesBridge.deliverTap("later")
      #expect(readLaunchTap() == "")
      var taps: [String] = []
      LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
      #expect(taps == ["later"])
    }
  }

  @Test func launchTapForgetsTheCallsOfDetachedEngines() {
    withFreshLaunch {
      var answer: String?
      LiveUpdatesBridge.launchTap({ answer = $0 }, engineId: 1002)
      // The engine went away before the launch was decided.
      LiveUpdatesBridge.engineDetached(1002)
      LiveUpdatesBridge.decideLaunch()
      #expect(answer == nil)
    }
  }

  @Test func aTapAfterTheLaunchWindowGoesToListeners() {
    withFreshLaunch {
      // Launched in the background some time ago; the app listens to taps
      // and never reads the launch tap.
      LiveUpdatesBridge.launchWindowEnd = Date()
      var taps: [String] = []
      LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
      LiveUpdatesBridge.deliverTap("late")
      #expect(taps == ["late"])
      #expect(readLaunchTap() == "")
    }
  }

  @Test func tokensAreReplayedAndNotRepeated() throws {
    let id = "token-" + UUID().uuidString
    var got: [String] = []
    defer {
      LiveUpdatesBridge.forgetToken(of: id)
      LiveUpdatesBridge.engineDetached(1001)
    }
    let token: [String: Any] = ["type": "activity", "value": "ab", "update": id, "key": "k"]
    LiveUpdatesBridge.reportToken(kind: id, token)
    LiveUpdatesBridge.observeTokens({ got.append($0) }, engineId: 1001)
    let json = try #require(LiveUpdatesBridge.jsonString(token))
    #expect(got.filter { $0.contains(id) } == [json])
    LiveUpdatesBridge.reportToken(kind: id, token)  // the same: not repeated
    #expect(got.filter { $0.contains(id) } == [json])
    LiveUpdatesBridge.forgetToken(of: id)
    let gone = try #require(LiveUpdatesBridge.jsonString(["type": "activity", "update": id]))
    #expect(got.filter { $0.contains(id) } == [json, gone])
  }
}

/// URLs opened from other apps are not authenticated.
@MainActor
struct ForgedURLTests {
  init() {
    LiveUpdatesBridge.pendingActions = []
  }

  @Test func otherSchemesAreNotHandled() {
    #expect(!LiveUpdatesBridge.handleURL(URL(string: "https://example.com/tap?route=/x")!))
  }

  @Test func aPressForAnUnknownActivityIsDropped() {
    let url = URL(
      string: LiveUpdatesBridge.tapScheme + "://action?activity=forged&action=cancel")!
    #expect(LiveUpdatesBridge.handleURL(url))
    #expect(LiveUpdatesBridge.pendingActions.isEmpty)
  }

  @Test func everyURLOfThePluginSchemeIsHandled() {
    // Not passed on to the app as a deep link: other apps could inject
    // routes with it.
    var taps: [String] = []
    LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
    for rest in [
      "other?x=1", "x/settings/delete?confirm=1", "tap", "tap/admin",
      "action?activity=x", "action?action=x",
    ] {
      let url = URL(string: LiveUpdatesBridge.tapScheme + "://" + rest)!
      #expect(LiveUpdatesBridge.handleURL(url), "\(rest)")
    }
    #expect(taps.isEmpty)
    #expect(LiveUpdatesBridge.pendingActions.isEmpty)
    LiveUpdatesBridge.engineDetached(1001)
  }

  @Test func aTapNoActivityMatchesIsNotDelivered() {
    var taps: [String] = []
    LiveUpdatesBridge.observeTaps({ taps.append($0) }, engineId: 1001)
    for query in ["route=/evil", "activity=forged"] {
      let url = URL(string: LiveUpdatesBridge.tapScheme + "://tap?" + query)!
      #expect(LiveUpdatesBridge.handleURL(url))
    }
    #expect(taps.isEmpty)
    LiveUpdatesBridge.engineDetached(1001)
  }
}

/// Whether a tap URL without the activity id is taken.
struct RouteTapTests {
  private func widget(marked: Bool = true, layout: Int?, template: Int? = 9)
    -> LiveUpdatesBridge.LiveUpdatesWidgetExtension
  {
    (marked: marked, minimum: "16.2", runs: true, templateVersion: template, layoutVersion: layout)
  }

  @Test func onlyWhileAWidgetMaySendNoId() {
    #expect(!LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 3)]))
    #expect(!LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 4), widget(layout: 3)]))
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 2)]))
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 3), widget(layout: 1)]))
    // Before 0.5.7 no version was recorded.
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: nil)]))
  }

  // `create ios` before 0.8.1 looked for the older URL in the layout file only.
  @Test func theyAreKeptUntilCreateRanAgain() {
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 3, template: 8)]))
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 3, template: nil)]))
    #expect(!LiveUpdatesBridge.mayTapWithRouteOnly([widget(layout: 3, template: 10)]))
  }

  @Test func otherWidgetsDoNotCount() {
    #expect(
      !LiveUpdatesBridge.mayTapWithRouteOnly([
        widget(layout: 3), widget(marked: false, layout: nil),
      ]))
  }

  @Test func theyAreKeptWithoutAMarkedWidget() {
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([]))
    #expect(LiveUpdatesBridge.mayTapWithRouteOnly([widget(marked: false, layout: 3)]))
  }

  // Widget files before 0.8.2 read a flag of a button that is not a boolean
  // as false, and so run its press without the unlock.
  @Test func onlyWidgetsOf082AndLaterAreCurrent() {
    let current = LiveUpdatesBridge.widgetsAreCurrent(_:)
    #expect(current([widget(layout: 3, template: 10)]))
    #expect(current([widget(layout: 3, template: 11), widget(marked: false, layout: nil)]))
    #expect(!current([widget(layout: 3, template: 9)]))
    #expect(!current([widget(layout: 3, template: nil)]))
    #expect(!current([widget(layout: 3, template: 10), widget(layout: 3, template: 9)]))
    #expect(!current([widget(marked: false, layout: 3, template: 10)]))
    #expect(!current([]))
    #expect(current(LiveUpdatesBridge.widgetExtensions))
  }

  @Test func theExampleSendsTheId() {
    #expect(!LiveUpdatesBridge.takesRouteTaps)
  }
}

struct ImageDirectoryTests {
  // Shown as skipped, not passed, in a build without the App Group.
  @Test(.enabled(if: LiveUpdatesBridge.imageDirectory() != nil, "needs the App Group"))
  func itIsKeptOutOfBackups() throws {
    let path = try #require(LiveUpdatesBridge.imageDirectory())
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    #expect(FileManager.default.fileExists(atPath: path))
    let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
    #expect(LiveUpdatesBridge.imageDirectory() == path)
  }
}

/// Scheduling helpers that run without requesting activities.
struct ScheduleTests {
  private func object(_ json: String) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
  }

  @Test func newContentKeepsThePushSettingOfTheSchedule() throws {
    let merged = try LiveUpdatesBridge.keepingPushSetting(
      of: #"{"title":"Old","enablePushUpdates":true}"#,
      in: #"{"title":"New","enablePushUpdates":false}"#)
    let result = try object(merged)
    #expect(result["title"] as? String == "New")
    #expect(result["enablePushUpdates"] as? Bool == true)
  }

  @Test func newContentKeepsTheBroadcastChannelOfTheSchedule() throws {
    let merged = try LiveUpdatesBridge.keepingPushSetting(
      of: #"{"title":"Old","broadcastChannelId":"Q0g="}"#,
      in: #"{"title":"New","broadcastChannelId":"other","enablePushUpdates":true}"#)
    let result = try object(merged)
    #expect(result["title"] as? String == "New")
    #expect(result["broadcastChannelId"] as? String == "Q0g=")
    #expect(result["enablePushUpdates"] == nil)
  }

  @Test func withoutAStoredSettingNewContentHasNone() throws {
    let merged = try LiveUpdatesBridge.keepingPushSetting(
      of: nil, in: #"{"title":"New","enablePushUpdates":true,"broadcastChannelId":"Q0g="}"#)
    #expect(try object(merged)["enablePushUpdates"] == nil)
    #expect(try object(merged)["broadcastChannelId"] == nil)
  }

  @Test func reschedulingKeepsTheImagesOfTheScheduledContent() throws {
    let directory = try #require(LiveUpdatesImages.directory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let name = "lu_test_keep.png"
    let url = directory.appendingPathComponent(name)
    try Data([1]).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSinceNow: -2 * 86_400)], ofItemAtPath: url.path)
    let until = Date(timeIntervalSinceNow: 5 * 86_400)
    LiveUpdatesBridge.keepImages(
      of: #"{"title":"A","endedContent":{"title":"B","image":"\#(name)"}}"#, until: until)
    let modified = try #require(
      FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    #expect(abs(modified.timeIntervalSince(until)) < 1)
  }

  @Test func namesOutsideTheImageFilesAreNotTouched() throws {
    let directory = try #require(LiveUpdatesImages.directory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent(".hidden_test")
    try Data([1]).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let old = Date(timeIntervalSinceNow: -2 * 86_400)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
    LiveUpdatesBridge.keepImages(
      of: #"{"title":"A","image":".hidden_test","endedContent":{"title":"B","image":"../x"}}"#,
      until: Date(timeIntervalSinceNow: 86_400))
    let modified = try #require(
      FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    #expect(abs(modified.timeIntervalSince(old)) < 1)
  }

  @Test func nothingScheduledIsAnEmptyList() throws {
    LiveUpdatesBridge.store(LiveUpdatesBridge.schedulesName, nil)
    let list = try JSONSerialization.jsonObject(
      with: Data(LiveUpdatesBridge.scheduledJson().utf8))
    #expect((list as? [Any])?.isEmpty == true)
  }

  @Test func canScheduleNeedsIOS26() {
    if #unavailable(iOS 26.0) {
      #expect(!LiveUpdatesBridge.canSchedule())
    }
  }

  @Test func aScheduleCannotJoinABroadcastChannel() async {
    // Not confirmed to work for scheduled activities: refused before any
    // request, on every iOS version.
    let key = "lu-test-schedule-channel"
    let error = await withCheckedContinuation { done in
      LiveUpdatesBridge.schedule(
        key, json: #"{"title":"A","broadcastChannelId":"Q0g="}"#,
        at: Date(timeIntervalSinceNow: 3_600).timeIntervalSince1970
      ) { done.resume(returning: $0) }
    }
    await withCheckedContinuation { done in
      LiveUpdatesBridge.cancelScheduled(key) { done.resume() }
    }
    #expect(error?.domain == LiveUpdatesBridge.errorDomain)
    #expect(error?.code == LiveUpdatesBridge.Failure.unsupported.rawValue)
  }

  @Test func rescheduleWithoutAScheduleReportsAnError() async {
    let error = await withCheckedContinuation { done in
      LiveUpdatesBridge.reschedule("no-such-key", json: nil, at: 0) { done.resume(returning: $0) }
    }
    #expect(error?.domain == LiveUpdatesBridge.errorDomain)
    if #available(iOS 26.0, *) {
      #expect(error?.code == LiveUpdatesBridge.Failure.other.rawValue)
    } else {
      #expect(error?.code == LiveUpdatesBridge.Failure.unsupported.rawValue)
    }
  }
}

/// Telling the user's dismissal from the end of an activity.
@Suite(.serialized)
struct DismissalTests {
  @Test func anActivitySeenEndedIsNotDismissedByTheUserWhenItGoes() {
    guard #available(iOS 16.2, *) else { return }
    // Ended by a push or by the system, as the app sees it: its removal
    // later is not the user's dismissal (as on Android).
    let id = "lu-test-ended-\(UUID().uuidString)"
    LiveUpdatesBridge.noteState(.active, of: id)
    #expect(!LiveUpdatesBridge.endedBeforeDismissal(id))
    LiveUpdatesBridge.noteState(.dismissed, of: id)
    #expect(!LiveUpdatesBridge.endedBeforeDismissal(id))
    LiveUpdatesBridge.noteState(.ended, of: id)
    #expect(LiveUpdatesBridge.endedBeforeDismissal(id))
  }

  @Test func endedActivitiesAreKeptAfterTheSystemDropsThem() {
    // The system drops an activity from its list when it is dismissed,
    // before its `dismissed` state reaches the app: another end meanwhile
    // must not forget that it ended.
    let first = "lu-test-ended-\(UUID().uuidString)"
    let second = "lu-test-ended-\(UUID().uuidString)"
    LiveUpdatesBridge.noteEnded(first)
    LiveUpdatesBridge.noteEnded(second)
    #expect(LiveUpdatesBridge.endedBeforeDismissal(first))
    #expect(LiveUpdatesBridge.endedBeforeDismissal(second))
    // Past the limit, the oldest go first.
    for _ in 0..<LiveUpdatesBridge.maxEndedIds {
      LiveUpdatesBridge.noteEnded("lu-test-ended-\(UUID().uuidString)")
    }
    #expect(!LiveUpdatesBridge.endedBeforeDismissal(first))
  }

  @MainActor
  @Test func aKeyTheUserDismissedIsKept() async throws {
    guard #available(iOS 16.2, *) else { return }
    let key = "lu-test-dismissed-\(UUID().uuidString)"
    let id = "lu-test-activity-\(UUID().uuidString)"
    LiveUpdatesBridge.noteDismissed(key: key, id: id)
    #expect(LiveUpdatesBridge.isDismissedKey(key))
    // The system no longer lists the activity: the plugin still reports it.
    #expect(LiveUpdatesBridge.stateForKey(key) == "dismissed")
    #expect(LiveUpdatesBridge.stateForId(id) == "dismissed")
    // Nothing is shown for the key.
    let shown = try await LiveUpdatesBridge.startOrUpdateNow(
      key, payload: Payload.decode(#"{"title":"A"}"#))
    #expect(shown == nil)

    // Ending that update forgets the dismissal, and notes the end first, so
    // a `dismissed` state still on its way does not keep the key again.
    let error = await withCheckedContinuation { done in
      LiveUpdatesBridge.end(id, json: nil, dismissAfter: 0) { done.resume(returning: $0) }
    }
    #expect(error == nil)
    #expect(!LiveUpdatesBridge.isDismissedKey(key))
    #expect(LiveUpdatesBridge.endedBeforeDismissal(id))
    #expect(LiveUpdatesBridge.stateForKey(key) == nil)
    #expect(LiveUpdatesBridge.stateForId(id) == nil)

    // So does a start of the key. (endAll is left out: it would end what
    // other suites running meanwhile rely on.)
    LiveUpdatesBridge.noteDismissed(key: key, id: id)
    LiveUpdatesBridge.forgetDismissed(key: key)
    #expect(!LiveUpdatesBridge.isDismissedKey(key))
  }

  @Test func theOldestDismissalsGoPastTheLimit() {
    LiveUpdatesBridge.forgetDismissed()
    for i in 0...LiveUpdatesBridge.maxDismissed {
      LiveUpdatesBridge.noteDismissed(key: "lu-test-dismissed-\(i)", id: "lu-test-activity-\(i)")
    }
    #expect(!LiveUpdatesBridge.isDismissedKey("lu-test-dismissed-0"))
    #expect(LiveUpdatesBridge.isDismissedKey("lu-test-dismissed-1"))
    let last = LiveUpdatesBridge.maxDismissed
    #expect(LiveUpdatesBridge.isDismissedKey("lu-test-dismissed-\(last)"))
    // Those without a key go first, except the one just noted.
    LiveUpdatesBridge.noteDismissed(key: nil, id: "lu-test-unkeyed-0")
    #expect(!LiveUpdatesBridge.isDismissedKey("lu-test-dismissed-1"))
    #expect(LiveUpdatesBridge.isDismissedId("lu-test-unkeyed-0"))
    LiveUpdatesBridge.noteDismissed(key: nil, id: "lu-test-unkeyed-1")
    #expect(!LiveUpdatesBridge.isDismissedId("lu-test-unkeyed-0"))
    #expect(LiveUpdatesBridge.isDismissedId("lu-test-unkeyed-1"))
    #expect(LiveUpdatesBridge.isDismissedKey("lu-test-dismissed-2"))
    LiveUpdatesBridge.forgetDismissed()
  }

  @Test func anUpdateWithoutAKeyIsReportedDismissed() {
    guard #available(iOS 16.2, *) else { return }
    let id = "lu-test-activity-\(UUID().uuidString)"
    LiveUpdatesBridge.noteDismissed(key: nil, id: id)
    #expect(LiveUpdatesBridge.stateForId(id) == "dismissed")
    LiveUpdatesBridge.forgetDismissed(id: id)
    #expect(LiveUpdatesBridge.stateForId(id) == nil)
  }

  @Test func aKeyDismissedTwiceShowsAgainWhenEitherUpdateEnds() {
    let key = "lu-test-dismissed-\(UUID().uuidString)"
    let first = "lu-test-activity-\(UUID().uuidString)"
    let second = "lu-test-activity-\(UUID().uuidString)"
    LiveUpdatesBridge.noteDismissed(key: key, id: first)
    LiveUpdatesBridge.noteDismissed(key: key, id: second)
    #expect(LiveUpdatesBridge.isDismissedId(first))
    #expect(LiveUpdatesBridge.isDismissedId(second))
    LiveUpdatesBridge.forgetDismissed(id: first)
    #expect(!LiveUpdatesBridge.isDismissedKey(key))
    #expect(!LiveUpdatesBridge.isDismissedId(second))
  }

  @Test func aKeyShownAgainByAnotherActivityIsForgotten() {
    let key = "lu-test-dismissed-\(UUID().uuidString)"
    let other = "lu-test-activity-\(UUID().uuidString)"
    let scheduled = "lu-test-activity-\(UUID().uuidString)"
    // An ended activity with the key was listed when the user dismissed one,
    // and a schedule with the key was ended because of the dismissal.
    LiveUpdatesBridge.noteDismissed(key: key, id: "lu-test-dismissed-one", known: [other])
    LiveUpdatesBridge.coverDismissal(of: key, id: scheduled)
    LiveUpdatesBridge.forgetKeysShownAgain(shown: [
      (key: key, id: "lu-test-dismissed-one"), (key: key, id: other), (key: key, id: scheduled),
    ])
    #expect(LiveUpdatesBridge.isDismissedKey(key))
    // A new one (such as by a push-to-start) shows the key again.
    LiveUpdatesBridge.forgetKeysShownAgain(shown: [(key: key, id: "lu-test-new")])
    #expect(!LiveUpdatesBridge.isDismissedKey(key))
  }

  @Test func theActivitiesADismissalCoversAreKeptOnceUpToTheLimit() {
    let key = "lu-test-dismissed-\(UUID().uuidString)"
    defer { LiveUpdatesBridge.forgetDismissed(key: key) }
    func covered() -> [String] {
      let all = LiveUpdatesBridge.storedValue(LiveUpdatesBridge.dismissedName) as? [[String: Any]]
      return all?.first { $0["key"] as? String == key }?["known"] as? [String] ?? []
    }
    LiveUpdatesBridge.noteDismissed(key: key, id: "lu-test-dismissed-one", known: ["a"])
    // The same activity covered again is kept once, as the newest.
    LiveUpdatesBridge.coverDismissal(of: key, id: "a")
    LiveUpdatesBridge.coverDismissal(of: key, id: "b")
    #expect(covered() == ["a", "b"])
    LiveUpdatesBridge.noteDismissed(key: key, id: "lu-test-dismissed-two", known: ["c", "a"])
    #expect(covered() == ["b", "c", "a"])
    // Past the limit, the oldest go first.
    let more = (0..<LiveUpdatesBridge.maxKnownIds).map { "lu-test-activity-\($0)" }
    for id in more { LiveUpdatesBridge.coverDismissal(of: key, id: id) }
    #expect(covered() == more)
    #expect(LiveUpdatesBridge.isDismissedKey(key))
  }
}

/// Native calls for one update run one after another, in the order they
/// came, also from different engines (the app's and the background
/// handler's).
@Suite(.serialized)
struct CallOrderTests {
  actor Log {
    var items: [String] = []
    func add(_ item: String) { items.append(item) }
  }

  @Test func callsForOneUpdateRunInTheOrderTheyCame() async {
    let log = Log()
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    LiveUpdatesBridge.inOrder("lu-test-order") {
      for await _ in gate { break }
      await log.add("first")
    }
    let second = LiveUpdatesBridge.inOrder("lu-test-order") { await log.add("second") }
    // Another update does not wait.
    await LiveUpdatesBridge.inOrder("lu-test-order-other") { await log.add("other") }.value
    #expect(await log.items == ["other"])
    open.finish()
    await second.value
    #expect(await log.items == ["other", "first", "second"])
  }

  @Test func aCallForEveryUpdateRunsBetweenTheCallsBeforeAndAfterIt() async {
    let log = Log()
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    LiveUpdatesBridge.inOrder("lu-test-all-a") {
      for await _ in gate { break }
      await log.add("a")
    }
    // It knows the calls it waits for (endAll also ends what they show).
    LiveUpdatesBridge.afterAll { keysBefore in
      await log.add(keysBefore.contains("lu-test-all-a") ? "all after a" : "all")
    }
    // Another update waits for it too.
    let after = LiveUpdatesBridge.inOrder("lu-test-all-b") { await log.add("b") }
    open.finish()
    await after.value
    #expect(await log.items == ["a", "all after a", "b"])
  }

  @Test func aCallThatDoesNotFinishHoldsTheNextOnlyForAWhile() async {
    let log = Log()
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let stuck = LiveUpdatesBridge.inOrder("lu-test-stuck") {
      for await _ in gate { break }
    }
    await LiveUpdatesBridge.inOrder("lu-test-stuck", waitingAtMost: 0.2) {
      await log.add("next")
    }.value
    #expect(await log.items == ["next"])
    open.finish()
    await stuck.value
  }
}

struct FailureReasonTests {
  @Test func authorizationErrorsMapToReasons() {
    #expect(LiveUpdatesBridge.reason(of: ActivityAuthorizationError.denied) == .disabled)
    #expect(
      LiveUpdatesBridge.reason(of: ActivityAuthorizationError.globalMaximumExceeded)
        == .limitReached)
    #expect(
      LiveUpdatesBridge.reason(of: ActivityAuthorizationError.targetMaximumExceeded)
        == .limitReached)
    #expect(LiveUpdatesBridge.reason(of: ActivityAuthorizationError.visibility) == .notInForeground)
    #expect(LiveUpdatesBridge.reason(of: ActivityAuthorizationError.unsupported) == .unsupported)
    #expect(LiveUpdatesBridge.reason(of: ActivityAuthorizationError.attributesTooLarge) == .other)
  }

  /// The text of these errors reaches Dart, whose errors reach logs.
  @Test func errorsAboutMalformedContentDoNotQuoteIt() throws {
    for text in [
      "Gate code 4321", #"["Gate code 4321"]"#, #"{"title":"Gate code 4321","#,
      #"{"title":["Gate code 4321"]}"#, #"{"title":"A","endAt":{"Gate code 4321":1}}"#,
    ] {
      do {
        _ = try Payload.decode(text)
      } catch {
        let bridged = LiveUpdatesBridge.bridged(error)
        #expect(!bridged.localizedDescription.contains("4321"))
        #expect(!"\(bridged.userInfo)".contains("4321"))
      }
    }
    #expect(throws: (any Error).self) {
      try Payload.decode("Gate code 4321")
    }
  }

  @Test func bridgedErrorsCarryTheReasonAsTheirCode() {
    let denied = LiveUpdatesBridge.bridged(ActivityAuthorizationError.denied)
    #expect(denied.domain == LiveUpdatesBridge.errorDomain)
    #expect(denied.code == LiveUpdatesBridge.Failure.disabled.rawValue)
    let own = LiveUpdatesBridge.failure(.notInForeground, "x")
    #expect(LiveUpdatesBridge.bridged(own) === own)
    let other = LiveUpdatesBridge.bridged(CocoaError(.fileNoSuchFile))
    #expect(other.code == LiveUpdatesBridge.Failure.other.rawValue)
  }

  /// Dart reads the codes as LiveUpdateFailure.
  @Test func codesMatchDart() {
    #expect(LiveUpdatesBridge.Failure.other.rawValue == 0)
    #expect(LiveUpdatesBridge.Failure.unsupported.rawValue == 4)
    #expect(LiveUpdatesBridge.Failure.ended.rawValue == 5)
  }

  @Test func updatingAnActivityNoLongerListedFailsWithEnded() async {
    let error = await withCheckedContinuation { done in
      LiveUpdatesBridge.update("no-such-activity", json: #"{"title":"A"}"#) {
        done.resume(returning: $0)
      }
    }
    if #available(iOS 16.2, *) {
      #expect(error?.code == LiveUpdatesBridge.Failure.ended.rawValue)
    }
  }

  @Test func endAllTakesWhetherToForgetDismissals() async {
    await withCheckedContinuation { done in
      LiveUpdatesBridge.endAll(false) { done.resume() }
    }
  }
}

/// The retry of `schedule` when the limit on Live Activities is reached.
@MainActor
struct ScheduleLimitTests {
  private let limit = ActivityAuthorizationError.globalMaximumExceeded

  @Test func theEarlierScheduleIsEndedAndTheRequestRetried() async throws {
    var calls: [String] = []
    var attempts = 0
    let result = try await LiveUpdatesBridge.requestReplacingOnLimit(
      {
        attempts += 1
        calls.append("request")
        if attempts == 1 { throw limit }
        return 42
      },
      hasEarlier: true, endEarlier: { calls.append("end") },
      restoreEarlier: { calls.append("restore") })
    #expect(result == 42)
    #expect(calls == ["request", "end", "request"])
  }

  @Test func aFailedRetryRestoresTheEarlierScheduleAndThrows() async {
    var calls: [String] = []
    await #expect(throws: ActivityAuthorizationError.self) {
      _ = try await LiveUpdatesBridge.requestReplacingOnLimit(
        { () throws -> Int in
          calls.append("request")
          throw limit
        },
        hasEarlier: true, endEarlier: { calls.append("end") },
        restoreEarlier: { calls.append("restore") })
    }
    #expect(calls == ["request", "end", "request", "restore"])
  }

  @Test func withoutAnEarlierScheduleOrForOtherErrorsNothingIsEnded() async {
    for (hasEarlier, error) in [
      (false, limit), (true, ActivityAuthorizationError.denied),
    ] {
      var calls: [String] = []
      await #expect(throws: ActivityAuthorizationError.self) {
        _ = try await LiveUpdatesBridge.requestReplacingOnLimit(
          { () throws -> Int in
            calls.append("request")
            throw error
          },
          hasEarlier: hasEarlier, endEarlier: { calls.append("end") },
          restoreEarlier: { calls.append("restore") })
      }
      #expect(calls == ["request"])
    }
  }

  @Test func theLimitAsAPluginErrorAlsoRetries() async throws {
    var attempts = 0
    let result = try await LiveUpdatesBridge.requestReplacingOnLimit(
      {
        attempts += 1
        if attempts == 1 { throw LiveUpdatesBridge.failure(.limitReached, "x") }
        return 1
      },
      hasEarlier: true, endEarlier: {}, restoreEarlier: {})
    #expect(result == 1)
  }
}

/// The layout options (caption, secondary row, small areas, thumbnail, body
/// lines) and what the widget template shows from them.
struct LayoutOptionTests {
  private func decode(_ json: String) throws -> LiveUpdatesAttributes.ContentState {
    try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self, from: Data(json.utf8))
  }

  @Test func theOptionsDecode() throws {
    let state = try decode(
      #"{"title":"T","caption":"Order #1234","secondaryRow":"metrics","#
        + #""expandedTrailing":"progress","lockScreenTrailing":"caption","#
        + #""showThumbnail":false,"bodyMaxLines":3,"expandedLeading":"timer"}"#)
    #expect(state.caption == "Order #1234")
    #expect(state.expandedLeading == "timer")
    #expect(state.secondaryRow == "metrics")
    #expect(state.expandedTrailing == "progress")
    #expect(state.lockScreenTrailing == "caption")
    #expect(state.showThumbnail == false)
    #expect(state.bodyMaxLines == 3)
    // Content from before the options still decodes.
    let old = try decode(#"{"title":"T"}"#)
    #expect(old.caption == nil)
    #expect(old.secondaryRow == nil)
    #expect(old.expandedLeading == nil)
    #expect(old.showThumbnail == nil)
    #expect(old.bodyMaxLines == nil)
  }

  @Test func theAppsContentCarriesTheOptions() throws {
    // What Dart sends to the bridge, which starts or updates the activity.
    let payload = try Payload.decode(
      #"{"title":"T","caption":"C","secondaryRow":"journey","expandedTrailing":"timer","#
        + #""lockScreenTrailing":"body","showThumbnail":false,"bodyMaxLines":5,"#
        + #""expandedLeading":"progress"}"#)
    let state = payload.content.state
    #expect(state.caption == "C")
    #expect(state.expandedLeading == "progress")
    #expect(state.secondaryRow == "journey")
    #expect(state.expandedTrailing == "timer")
    #expect(state.lockScreenTrailing == "body")
    #expect(state.showThumbnail == false)
    #expect(state.bodyMaxLines == 3)
    #expect(try Payload.decode(#"{"title":"T","caption":""}"#).content.state.caption == nil)
    // And ActivityKit stores what the widget decodes.
    let stored = try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self, from: JSONEncoder().encode(state))
    #expect(stored == state)
  }

  @Test func wrongTypesAreLeftOutNotTheWholeState() throws {
    let state = try decode(
      #"{"title":"T","body":"B","caption":3,"secondaryRow":["metrics"],"#
        + #""expandedTrailing":{},"lockScreenTrailing":true,"#
        + #""showThumbnail":"no","bodyMaxLines":"2","expandedLeading":1}"#)
    #expect(state.title == "T")
    #expect(state.body == "B")
    #expect(state.caption == nil)
    #expect(state.secondaryRow == nil)
    #expect(state.expandedTrailing == nil)
    #expect(state.expandedLeading == nil)
    #expect(state.lockScreenTrailing == nil)
    #expect(state.showThumbnail == nil)
    #expect(state.bodyMaxLines == nil)
  }

  @Test func anEmptyCaptionIsNoneAndBodyLinesAreClamped() throws {
    #expect(try decode(#"{"title":"T","caption":""}"#).caption == nil)
    #expect(try decode(#"{"title":"T","bodyMaxLines":0}"#).bodyMaxLines == 1)
    #expect(try decode(#"{"title":"T","bodyMaxLines":9}"#).bodyMaxLines == 3)
    // Built in code: the helpers check again.
    var state = LiveUpdatesAttributes.ContentState(title: "T", caption: "")
    #expect(state.liveUpdatesCaption == nil)
    #expect(state.liveUpdatesText("caption") == nil)
    state.bodyMaxLines = 7
    #expect(state.liveUpdatesBodyLines == 3)
  }

  @Test func theSecondaryRowNeedsItsDataAndTheStandardOrTimerLayout() throws {
    let data =
      #""metrics":[{"label":"Stops","type":"integer","value":2}],"#
      + #""steps":{"labels":["A","B"]},"journey":{"from":"A","to":"B"},"#
      + #""timerEnd":1893456000"#
    for row in ["metrics", "stepper", "journey"] {
      for layout in ["standard", "timer"] {
        let state = try decode(
          #"{"title":"T",\#(data),"layout":"\#(layout)","secondaryRow":"\#(row)"}"#)
        #expect(state.liveUpdatesSecondaryRow == row, "\(row) in \(layout)")
      }
      // The other built-in layouts already show their data.
      for layout in ["metrics", "stepper", "journey", "mine"] {
        let state = try decode(
          #"{"title":"T",\#(data),"layout":"\#(layout)","secondaryRow":"\#(row)"}"#)
        #expect(state.liveUpdatesSecondaryRow == nil, "\(row) in \(layout)")
      }
      // Without its data there is no row.
      #expect(try decode(#"{"title":"T","secondaryRow":"\#(row)"}"#).liveUpdatesSecondaryRow == nil)
    }
    // A layout whose data is missing falls back to the standard one: the row
    // applies.
    let fallback = try decode(
      #"{"title":"T","layout":"timer","secondaryRow":"journey","journey":{"from":"A","to":"B"}}"#)
    #expect(fallback.liveUpdatesLayout == "standard")
    #expect(fallback.liveUpdatesSecondaryRow == "journey")
    #expect(try decode(#"{"title":"T","secondaryRow":"other"}"#).liveUpdatesSecondaryRow == nil)
  }

  @Test func bodyLinesDefaultToTwoAndToOneWithACaptionOrARow() throws {
    #expect(try decode(#"{"title":"T","body":"B"}"#).liveUpdatesBodyLines == 2)
    #expect(try decode(#"{"title":"T","caption":"C"}"#).liveUpdatesBodyLines == 1)
    let row = try decode(
      #"{"title":"T","secondaryRow":"stepper","steps":{"labels":["A","B"]}}"#)
    #expect(row.liveUpdatesBodyLines == 1)
    // A row that does not apply leaves the default.
    #expect(try decode(#"{"title":"T","secondaryRow":"stepper"}"#).liveUpdatesBodyLines == 2)
    #expect(try decode(#"{"title":"T","caption":"C","bodyMaxLines":3}"#).liveUpdatesBodyLines == 3)
  }

  @Test func theLockScreenTrailingSideFallsBackToTheTimer() throws {
    #expect(try decode(#"{"title":"T"}"#).liveUpdatesLockScreenTrailing == nil)
    #expect(try decode(#"{"title":"T","timerEnd":1893456000}"#).liveUpdatesLockScreenTrailing == "timer")
    let caption = try decode(
      #"{"title":"T","caption":"C","timerEnd":1893456000,"lockScreenTrailing":"caption"}"#)
    #expect(caption.liveUpdatesLockScreenTrailing == "caption")
    // Missing data, and title or progress, show the default.
    for choice in ["caption", "title", "progress", "extra:gate"] {
      let state = try decode(
        #"{"title":"T","progress":0.5,"timerEnd":1893456000,"lockScreenTrailing":"\#(choice)"}"#)
      #expect(state.liveUpdatesLockScreenTrailing == "timer", "\(choice)")
    }
    let extra = try decode(
      #"{"title":"T","extra":{"gate":"B12"},"lockScreenTrailing":"extra:gate"}"#)
    #expect(extra.liveUpdatesLockScreenTrailing == "extra:gate")
    // Not the title in the expanded island: the center shows it.
    let expanded = try decode(#"{"title":"T","body":"B","expandedTrailing":"title"}"#)
    #expect(expanded.liveUpdatesExpandedTrailing == nil)
    #expect(try decode(#"{"title":"T","body":"B","expandedTrailing":"body"}"#)
      .liveUpdatesExpandedTrailing == "body")
    #expect(try decode(#"{"title":"T","expandedTrailing":"body"}"#)
      .liveUpdatesExpandedTrailing == nil)
    // The leading side follows the same rules; nil shows the icon.
    #expect(try decode(#"{"title":"T","expandedLeading":"title"}"#)
      .liveUpdatesExpandedLeading == nil)
    #expect(try decode(#"{"title":"T","expandedLeading":"timer"}"#)
      .liveUpdatesExpandedLeading == nil)
    #expect(try decode(#"{"title":"T","timerEnd":1893456000,"expandedLeading":"timer"}"#)
      .liveUpdatesExpandedLeading == "timer")
    #expect(try decode(#"{"title":"T","expandedLeading":"icon"}"#)
      .liveUpdatesExpandedLeading == "icon")
    #expect(try decode(#"{"title":"T"}"#).liveUpdatesExpandedLeading == nil)
    // A caption in a small area.
    let island = try decode(#"{"title":"T","caption":"C"}"#)
    #expect(island.liveUpdatesPick("caption", fallback: ["title"]) == "caption")
    #expect(try decode(#"{"title":"T"}"#).liveUpdatesPick("caption", fallback: ["title"]) == "title")
  }

  @Test func thePublicStateDropsTheCaptionAndRowButKeepsTheOptions() throws {
    let state = try decode(
      #"{"title":"Order","caption":"Order #1234","secondaryRow":"metrics","#
        + #""metrics":[{"label":"Stops","type":"integer","value":2}],"progress":0.5,"#
        + #""expandedTrailing":"caption","lockScreenTrailing":"extra:gate","#
        + #""showThumbnail":false,"bodyMaxLines":3,"expandedLeading":"body","#
        + #""publicContent":{"title":"Delivery","body":"On the way"}}"#)
    let shown = state.liveUpdatesPublicState
    #expect(shown.title == "Delivery")
    #expect(shown.caption == nil)
    #expect(shown.secondaryRow == nil)
    #expect(shown.liveUpdatesSecondaryRow == nil)
    #expect(shown.metrics.isEmpty)
    #expect(shown.showThumbnail == false)
    #expect(shown.bodyMaxLines == 3)
    // Choices carry over as in the compact island, except extra values; the
    // caption choice falls back, as there is no caption.
    #expect(shown.expandedTrailing == "caption")
    #expect(shown.liveUpdatesPick(shown.expandedTrailing, fallback: []) == nil)
    #expect(shown.lockScreenTrailing == nil)
    #expect(shown.expandedLeading == "body")
    #expect(shown.liveUpdatesExpandedLeading == "body")
    // Without publicContent, no choices but the two options.
    var bare = state
    bare.publicContent = nil
    let hidden = bare.liveUpdatesPublicState
    #expect(hidden.expandedTrailing == nil)
    #expect(hidden.expandedLeading == nil)
    #expect(hidden.caption == nil)
    #expect(hidden.showThumbnail == false)
    #expect(hidden.bodyMaxLines == 3)
  }

  @Test func theEndedStateDropsTheCaptionAndRowButKeepsTheOptions() throws {
    let state = try decode(
      #"{"title":"Order","caption":"Order #1234","secondaryRow":"journey","#
        + #""journey":{"from":"A","to":"B"},"expandedTrailing":"body","#
        + #""lockScreenTrailing":"caption","showThumbnail":false,"bodyMaxLines":1,"#
        + #""expandedLeading":"title","#
        + #""endedContent":{"title":"Delivered","body":"At the door"}}"#)
    #expect(state.liveUpdatesShown(isStale: false).caption == "Order #1234")
    let ended = state.liveUpdatesShown(isStale: true)
    #expect(ended.title == "Delivered")
    #expect(ended.caption == nil)
    #expect(ended.secondaryRow == nil)
    #expect(ended.journey == nil)
    #expect(ended.showThumbnail == false)
    #expect(ended.bodyMaxLines == 1)
    #expect(ended.expandedTrailing == "body")
    #expect(ended.expandedLeading == "title")
    #expect(ended.lockScreenTrailing == nil)
    // Nothing is hidden without a publicContent.
    #expect(ended.publicContent == nil)
  }

  @Test func theEndedStateShowsThePublicTitleOnlyWhilePrivateDataIsHidden() throws {
    let state = try decode(
      #"{"title":"Order 1234","progress":0.5,"timerEnd":4600,"compactTrailing":"body","#
        + #""expandedTrailing":"title","actions":[{"id":"a","title":"A"}],"#
        + #""publicContent":{"title":"Delivery","body":"On the way"},"#
        + #""endedContent":{"title":"Left with Anna","body":"Door 5","image":"a.png"}}"#)
    let ended = state.liveUpdatesShown(isStale: true)
    #expect(ended.title == "Left with Anna")
    #expect(ended.publicContent?.title == "Delivery")
    let hidden = ended.liveUpdatesPublicState
    #expect(hidden.title == "Delivery")
    // The public body is about the time before the end.
    #expect(hidden.body == nil)
    #expect(hidden.image == nil)
    #expect(hidden.progress == nil)
    #expect(!hidden.liveUpdatesHasTimer)
    #expect(hidden.actions.isEmpty)
    let text = String(decoding: try JSONEncoder().encode(hidden), as: UTF8.self)
    for part in ["Anna", "Door", "a.png", "1234", "On the way"] { #expect(!text.contains(part)) }
    // One that cannot be read hides everything here too.
    let malformed = try decode(
      #"{"title":"Order 1234","publicContent":5,"endedContent":{"title":"Left with Anna"}}"#)
    #expect(malformed.liveUpdatesShown(isStale: true).publicContent?.title == "")
  }

  // Widget files before 0.8.2 show the ended content on a locked device too.
  @Test func earlierWidgetsGetThePublicTitleInPlaceOfTheEndedContent() throws {
    let both = try Payload.decode(
      #"{"title":"Order 1234","publicContent":{"title":"Delivery","body":"On the way"},"#
        + #""endedContent":{"title":"Left with Anna","body":"Door 5","image":"a.png"}}"#)
    // Nothing to hide, or nothing to show.
    let one = try Payload.decode(#"{"title":"T","endedContent":{"title":"E"}}"#)
    let none = try Payload.decode(#"{"title":"T","publicContent":{"title":"P"}}"#)
    for (payload, title) in [(both, "Delivery"), (one, "E"), (none, nil)] {
      func sent(_ current: Bool) -> LiveUpdatesEndedContent? {
        LiveUpdatesBridge.endedContent(
          payload.endedContent, publicContent: payload.publicContent, currentWidgets: current)
      }
      #expect(sent(true) == payload.endedContent)
      #expect(sent(false)?.title == title)
      #expect(sent(false)?.body == nil)
      #expect(sent(false)?.image == nil)
    }
    // What the app sends goes by its own widget.
    if #available(iOS 16.2, *) {
      LiveUpdatesBridge.$hasCurrentWidgets.withValue(true) {
        #expect(both.content.state.endedContent == both.endedContent)
      }
      LiveUpdatesBridge.$hasCurrentWidgets.withValue(false) {
        #expect(both.content.state.endedContent == LiveUpdatesEndedContent(title: "Delivery"))
      }
    }
  }

  // The content that is shown can come from a push or an earlier version.
  @Test func endSendsThePublicTitleToEarlierWidgetsInPlaceOfTheEndedContentShown() throws {
    guard #available(iOS 16.2, *) else { return }
    let now = Date()
    func ended(_ json: String, current: Bool) throws -> LiveUpdatesEndedContent? {
      try LiveUpdatesBridge.$hasCurrentWidgets.withValue(current) {
        let shown = ActivityContent(
          state: try JSONDecoder().decode(
            LiveUpdatesAttributes.ContentState.self, from: Data(json.utf8)),
          staleDate: now.addingTimeInterval(-60))
        // `nil`: the system keeps what it shows.
        let sent = LiveUpdatesBridge.endedContent(final: nil, shown: shown, now: now)
        return (sent ?? shown).state.endedContent
      }
    }
    let json =
      #"{"title":"Order 1234","publicContent":{"title":"Delivery"},"#
      + #""endedContent":{"title":"Left with Anna","body":"Door 5"}}"#
    #expect(try ended(json, current: true)?.title == "Left with Anna")
    #expect(try ended(json, current: false) == LiveUpdatesEndedContent(title: "Delivery"))
    let open = #"{"title":"Order","endedContent":{"title":"Delivered"}}"#
    #expect(try ended(open, current: false)?.title == "Delivered")
  }

  @Test func theImageShapeDecodesAndCarriesOver() throws {
    let payload = try Payload.decode(#"{"title":"T","imageShape":"circle"}"#)
    #expect(payload.content.state.imageShape == "circle")
    #expect(payload.content.state.liveUpdatesCircleImage)
    let state = try decode(
      #"{"title":"T","imageShape":"circle","publicContent":{"title":"P"},"#
        + #""endedContent":{"title":"E","image":"lu_a.png"}}"#)
    #expect(state.liveUpdatesPublicState.liveUpdatesCircleImage)
    #expect(state.liveUpdatesShown(isStale: true).liveUpdatesCircleImage)
    // Absent, unknown or of the wrong type: the standard shape.
    let plain = try decode(#"{"title":"T"}"#)
    #expect(!plain.liveUpdatesCircleImage)
    let unknown = try decode(#"{"title":"T","imageShape":"star"}"#)
    #expect(!unknown.liveUpdatesCircleImage)
    let wrong = try decode(#"{"title":"T","imageShape":1}"#)
    #expect(wrong.title == "T")
    #expect(wrong.imageShape == nil)
  }

  @Test func theButtonColorsDecodeAndStayEncoded() throws {
    let payload = try Payload.decode(
      #"{"title":"T","buttonBackgroundArgb":4292030255,"buttonForegroundArgb":4294967295}"#)
    #expect(payload.content.state.buttonBackgroundArgb == 0xFFD3_2F2F)
    #expect(payload.content.state.buttonForegroundArgb == 0xFFFF_FFFF)
    // ActivityKit stores the encoded state: the colors survive it.
    let stored = try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self,
      from: JSONEncoder().encode(payload.content.state))
    #expect(stored.buttonBackgroundArgb == 0xFFD3_2F2F)
    #expect(stored.buttonForegroundArgb == 0xFFFF_FFFF)
    // Absent or of the wrong type: the default button style.
    let plain = try decode(#"{"title":"T"}"#)
    #expect(plain.buttonBackgroundArgb == nil)
    #expect(plain.buttonForegroundArgb == nil)
    let wrong = try decode(
      #"{"title":"T","buttonBackgroundArgb":"red","buttonForegroundArgb":1.5}"#)
    #expect(wrong.title == "T")
    #expect(wrong.buttonBackgroundArgb == nil)
    #expect(wrong.buttonForegroundArgb == nil)
  }

  @Test func theButtonBorderDecodesClampedAndStaysEncoded() throws {
    let payload = try Payload.decode(
      #"{"title":"T","buttonBorderArgb":-1,"buttonBorderWidth":2.5}"#)
    #expect(payload.content.state.buttonBorderArgb == 0xFFFF_FFFF)
    #expect(payload.content.state.buttonBorderWidth == 2.5)
    // ActivityKit stores the encoded state: the border survives it.
    let stored = try JSONDecoder().decode(
      LiveUpdatesAttributes.ContentState.self,
      from: JSONEncoder().encode(payload.content.state))
    #expect(stored.buttonBorderArgb == 0xFFFF_FFFF)
    #expect(stored.buttonBorderWidth == 2.5)
    // Widths are clamped to 0.5...4, also when built in code.
    #expect(try decode(#"{"title":"T","buttonBorderWidth":10}"#).buttonBorderWidth == 4)
    #expect(try decode(#"{"title":"T","buttonBorderWidth":0}"#).buttonBorderWidth == 0.5)
    #expect(
      LiveUpdatesAttributes.ContentState(title: "T", buttonBorderWidth: -1).buttonBorderWidth
        == 0.5)
    #expect(
      LiveUpdatesAttributes.ContentState(title: "T", buttonBorderWidth: .infinity)
        .buttonBorderWidth == nil)
    // Absent or of the wrong type: no border, the default width.
    let plain = try decode(#"{"title":"T"}"#)
    #expect(plain.buttonBorderArgb == nil)
    #expect(plain.buttonBorderWidth == nil)
    let wrong = try decode(#"{"title":"T","buttonBorderArgb":"red","buttonBorderWidth":"2"}"#)
    #expect(wrong.title == "T")
    #expect(wrong.buttonBorderArgb == nil)
    #expect(wrong.buttonBorderWidth == nil)
  }

  @Test func colorsSentSignedAreRead() throws {
    // -65536 is 0xFFFF0000 (opaque red) as a signed 32-bit integer.
    let state = try decode(
      #"{"title":"T","tintArgb":-65536,"backgroundArgb":-16777216,"#
        + #""foregroundArgb":-1,"buttonBackgroundArgb":-2147483648,"#
        + #""buttonForegroundArgb":4294901760}"#)
    #expect(state.tintArgb == 0xFFFF_0000)
    #expect(state.backgroundArgb == 0xFF00_0000)
    #expect(state.foregroundArgb == 0xFFFF_FFFF)
    #expect(state.buttonBackgroundArgb == 0x8000_0000)
    #expect(state.buttonForegroundArgb == 0xFFFF_0000)
    // Built in code, the state holds the same values as after decoding.
    let built = LiveUpdatesAttributes.ContentState(title: "T", tintArgb: -65536)
    #expect(built.tintArgb == 0xFFFF_0000)
    let decoded = try decode(#"{"title":"T","tintArgb":-65536}"#)
    #expect(built == decoded)
  }

  @Test func theSharedColorIsTheTintWithoutATint() throws {
    // A push may send only the shared colorArgb (also Android's color).
    #expect(try decode(#"{"title":"T","colorArgb":-65536}"#).tintArgb == 0xFFFF_0000)
    // tintArgb wins, also when it is null (a color for Android only).
    #expect(try decode(#"{"title":"T","tintArgb":255,"colorArgb":-65536}"#).tintArgb == 255)
    #expect(try decode(#"{"title":"T","tintArgb":null,"colorArgb":-65536}"#).tintArgb == nil)
    // A tintArgb of the wrong type is left out, as before.
    #expect(try decode(#"{"title":"T","tintArgb":"red","colorArgb":-65536}"#).tintArgb == nil)
    #expect(try decode(#"{"title":"T","colorArgb":"red"}"#).tintArgb == nil)
    // Encoded again, the state keeps it as tintArgb.
    let state = try decode(#"{"title":"T","colorArgb":-65536}"#)
    let json = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
    #expect(json.contains("\"tintArgb\":4294901760"))
    #expect(!json.contains("colorArgb"))
  }

  @Test func colorsOfTheWrongTypeOrBeyond32BitsAreLeftOut() throws {
    let state = try decode(
      #"{"title":"T","tintArgb":"red","backgroundArgb":1.5,"#
        + #""foregroundArgb":4294967296,"buttonBackgroundArgb":-2147483649}"#)
    #expect(state.title == "T")
    #expect(state.tintArgb == nil)
    #expect(state.backgroundArgb == nil)
    #expect(state.foregroundArgb == nil)
    #expect(state.buttonBackgroundArgb == nil)
  }

  @Test func theIslandTimerTakesTheWidthOfItsDigits() throws {
    let now = Date(timeIntervalSince1970: 10_000)
    func template(_ json: String) throws -> String? {
      try decode(json).liveUpdatesTimerTemplate(now: now)
    }
    // A countdown only gets shorter: the time left now.
    #expect(try template(#"{"title":"T","timerEnd":10599}"#) == "00:00")
    #expect(try template(#"{"title":"T","timerEnd":13599}"#) == "00:00")
    #expect(try template(#"{"title":"T","timerEnd":13600}"#) == "0:00:00")
    #expect(try template(#"{"title":"T","timerEnd":45999}"#) == "0:00:00")
    #expect(try template(#"{"title":"T","timerEnd":46000}"#) == "00:00:00")
    // A stopwatch keeps counting without updates: room for 12 more hours.
    #expect(try template(#"{"title":"T","timerStart":9990}"#) == "00:00:00")
    // At most two hour digits.
    #expect(try template(#"{"title":"T","timerStart":-310400}"#) == "00:00:00")
    #expect(try template(#"{"title":"T","timerEnd":400000}"#) == "00:00:00")
    // A paused timer keeps its time.
    #expect(try template(#"{"title":"T","timerPaused":3599}"#) == "00:00")
    #expect(try template(#"{"title":"T","timerPaused":3600}"#) == "0:00:00")
    #expect(try template(#"{"title":"T","timerPaused":36000}"#) == "00:00:00")
    #expect(try template(#"{"title":"T"}"#) == nil)
  }

  @Test func aStopwatchCountsUpTo12HoursAhead() {
    typealias State = LiveUpdatesAttributes.ContentState
    let now = Date(timeIntervalSince1970: 10_000)
    let start = Date(timeIntervalSince1970: 4_000)
    let range = State.liveUpdatesStopwatchRange(from: start, now: now)
    #expect(range.lowerBound == start)
    #expect(range.upperBound == now.addingTimeInterval(12 * 3600))
    // A start in the future (or far in it) still makes a valid range.
    let later = Date(timeIntervalSince1970: 7e10)
    #expect(State.liveUpdatesStopwatchRange(from: later, now: now).lowerBound == later)
  }

  @Test func aNarrowIslandShowsTheProgressRingInsteadOfTheTimer() throws {
    let both = try decode(#"{"title":"T","progress":0.5,"timerEnd":13600}"#)
    #expect(both.liveUpdatesNarrowTimer(minimal: false) == "progress")
    #expect(both.liveUpdatesNarrowTimer(minimal: true) == "progress")
    // A countdown with a start fills a ring too.
    let parking = try decode(#"{"title":"T","timerStart":1000,"timerEnd":13600}"#)
    #expect(parking.liveUpdatesNarrowTimer(minimal: false) == "progress")
    // Without a progress: nothing on the compact side, the icon when minimal.
    let timer = try decode(#"{"title":"T","timerEnd":13600}"#)
    #expect(timer.liveUpdatesNarrowTimer(minimal: false) == nil)
    #expect(timer.liveUpdatesNarrowTimer(minimal: true) == "icon")
  }
}

/// Facts for `LiveUpdates.diagnose()`, read from the example app (Runner),
/// which `create ios` set up.
struct DiagnosticsTests {
  private func facts() throws -> [String: Any] {
    let json = LiveUpdatesBridge.diagnosticsJson()
    return try #require(
      JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
  }

  @Test func reportsTheExampleSetup() throws {
    let facts = try facts()
    let os = ProcessInfo.processInfo.operatingSystemVersion
    #expect(facts["os"] as? String == "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
    #expect(facts["supportsLiveActivities"] as? Bool == true)
    #expect(facts["tapScheme"] as? Bool == true)
    #expect(facts["activitiesEnabled"] is Bool)
    #expect(facts["appGroup"] as? String != nil)
    #expect(facts["appGroupReachable"] is Bool)
    let widgets = try #require(facts["widgets"] as? [[String: Any]])
    #expect(widgets.count == 1)
    #expect(widgets.first?["marked"] as? Bool == true)
    #expect(widgets.first?["runs"] as? Bool == true)
    #expect(widgets.first?["minimum"] as? String == "16.2")
    // create ios records the version of the files it wrote.
    #expect(widgets.first?["templateVersion"] as? Int == 10)
    // And the version its layout file states.
    #expect(widgets.first?["layoutVersion"] as? Int == 3)
  }

  @Test func theTapSchemeIsFoundInURLTypes() {
    let scheme = LiveUpdatesBridge.tapScheme
    #expect(
      LiveUpdatesBridge.registersTapScheme([
        "CFBundleURLTypes": [["CFBundleURLSchemes": ["other", scheme.uppercased()]]]
      ]))
    #expect(!LiveUpdatesBridge.registersTapScheme([:]))
    #expect(
      !LiveUpdatesBridge.registersTapScheme([
        "CFBundleURLTypes": [["CFBundleURLSchemes": ["other"]]]
      ]))
  }
}
