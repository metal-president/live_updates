import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// A match score: both scores side by side (iOS metrics layout, Android 17
/// `MetricStyle`) and the period in the caption.
///
/// The metrics already show the scores, so there is no body (Android would
/// show it next to them). The Dynamic Island shows the short score from
/// [LiveUpdateContent.extra] instead, which only a custom layout shows on
/// Android.
///
/// [goalBy] makes a sound with this post, for the update that reports a
/// goal; other updates, such as a new period, stay silent. Scores usually
/// come from a server: send this content in a push (see
/// `doc/remote-updates.md`) so that it arrives while the app is not
/// running; frequent pushes on iOS need
/// `NSSupportsLiveActivitiesFrequentUpdates` (see
/// `doc/platform-limits.md`).
LiveUpdateContent matchScoreContent({
  required String home,
  required String away,
  required int homeScore,
  required int awayScore,
  required String period,
  String? goalBy,
}) => LiveUpdateContent(
  title: '$home vs $away',
  caption: period,
  extra: {'score': '$homeScore - $awayScore'},
  icon: const LiveUpdateIcon.symbol('sportscourt.fill'),
  route: '/match',
  metrics: [
    LiveUpdateMetric.integer(home, homeScore),
    LiveUpdateMetric.integer(away, awayScore),
  ],
  alert: goalBy == null
      ? null
      : LiveUpdateAlert(
          title: 'Goal for $goalBy',
          body: '$home $homeScore - $awayScore $away',
        ),
  ios: const IosLiveUpdateOptions(
    layout: IosLiveUpdateLayout.metrics,
    compactLeading: IosIslandContent.icon,
    compactTrailing: IosIslandContent.extra('score'),
  ),
  android: const AndroidLiveUpdateOptions(
    smallIcon: LiveUpdateIcon.native('ic_stat_score'),
  ),
);

/// Simulates a match: Next is a goal or the next period, in turn.
class MatchScoreRecipe extends Recipe {
  static const _periods = ['1st half', 'Half time', '2nd half', 'Full time'];

  /// What each Next does: a goal for a team, or the next period.
  static const _script = ['Home', 'Away', 'period', 'period', 'Home', 'period'];

  var _homeScore = 0;
  var _awayScore = 0;
  var _period = 0;
  var _events = 0;
  String? _goalBy;

  @override
  String get name => 'Match score';

  @override
  String get description =>
      'Two scores and the period (metrics layout). Next: a goal, with a '
      'sound, or the next period';

  @override
  LiveUpdateContent content() => matchScoreContent(
    home: 'Home',
    away: 'Away',
    homeScore: _homeScore,
    awayScore: _awayScore,
    period: _periods[_period],
    goalBy: _goalBy,
  );

  @override
  bool next() {
    if (_events >= _script.length) return false;
    _goalBy = null;
    switch (_script[_events++]) {
      case 'Home':
        _homeScore++;
        _goalBy = 'Home';
      case 'Away':
        _awayScore++;
        _goalBy = 'Away';
      default:
        _period++;
    }
    return true;
  }

  @override
  void reset() {
    _homeScore = 0;
    _awayScore = 0;
    _period = 0;
    _events = 0;
    _goalBy = null;
  }
}
