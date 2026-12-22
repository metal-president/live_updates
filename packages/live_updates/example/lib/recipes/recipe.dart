import 'package:live_updates/live_updates.dart';

import 'cooking_timer.dart';
import 'delivery.dart';
import 'match_score.dart';
import 'parking.dart';
import 'ride.dart';
import 'train_trip.dart';
import 'workout.dart';

/// A common use case built only from [LiveUpdateContent] and the built-in
/// layouts, with a simulated state so that it can be tried on a simulator or
/// emulator.
///
/// Each recipe file has two parts: a function that builds the content from
/// the state of your app (copy it and change the texts), and a [Recipe] that
/// fakes that state. A real app changes the state from its own events (a
/// server push, a timer, a button press) and calls
/// [LiveUpdates.startOrUpdate] or [LiveUpdate.update] with the new content.
abstract class Recipe {
  /// Name shown in the list.
  String get name;

  /// What the recipe shows and what [next] does.
  String get description;

  /// Key of the live update. Show again updates it in place.
  String get key => 'recipe-${name.toLowerCase().replaceAll(' ', '-')}';

  /// The content for the current state.
  LiveUpdateContent content();

  /// Moves the simulated state on, as an event of your app would, and
  /// returns whether it changed (the caller then posts [content] again).
  bool next();

  /// Goes back to the first state, before the live update is shown.
  void reset();

  /// Handles a press of one of the content's buttons and returns whether the
  /// state changed (the caller then posts [content] again).
  ///
  /// Here presses are handled only while the app is in the foreground. A
  /// real app also handles them in the background action handler
  /// ([LiveUpdates.setBackgroundActionHandler]), with the state kept in its
  /// own storage, because that handler runs in a separate isolate.
  bool onAction(String actionId) => false;

  /// Whether a press of [actionId] ends the live update.
  bool finishesOn(String actionId) => actionId == 'cancel';
}

/// All recipes, in the order of the Samples screen.
final List<Recipe> recipes = [
  DeliveryRecipe(),
  RideRecipe(),
  CookingTimerRecipe(),
  ParkingRecipe(),
  WorkoutRecipe(),
  MatchScoreRecipe(),
  TripRecipe(),
];

/// Formats [d] as `m:ss`, such as `4:05`.
String minutesSeconds(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Formats [time] as `HH:mm` in local time.
String hhmm(DateTime time) {
  final t = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}';
}
