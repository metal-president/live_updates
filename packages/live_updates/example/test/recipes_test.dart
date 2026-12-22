import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates_example/recipes/recipe.dart';

void main() {
  for (final recipe in recipes) {
    group(recipe.name, () {
      setUp(recipe.reset);

      test('every state passes check()', () {
        // Pressing each button and then Next, until nothing changes.
        for (var i = 0; i < 10; i++) {
          final content = recipe.content();
          expect(content.check(key: recipe.key), isEmpty, reason: '$i');
          // The buttons of this state; pressing one may change the state.
          for (final action in content.actions) {
            if (!recipe.finishesOn(action.id) && recipe.onAction(action.id)) {
              expect(
                recipe.content().check(key: recipe.key),
                isEmpty,
                reason: '$i after ${action.id}',
              );
            }
          }
          recipe.next();
        }
      });

      test('next changes the content until it returns false', () {
        for (var i = 0; i < 10; i++) {
          final before = recipe.content();
          if (!recipe.next()) break;
          expect(recipe.content(), isNot(before), reason: '$i');
        }
      });

      test('reset goes back to the first state', () {
        final first = recipe.content();
        recipe
          ..next()
          ..next()
          ..reset();
        expect(recipe.content().title, first.title);
        expect(recipe.content().actions, first.actions);
      });
    });
  }

  group('paused timers', () {
    for (final name in ['Cooking timer', 'Workout']) {
      test('$name shows the paused time once, in the timer', () {
        final recipe = recipes.firstWhere((r) => r.name == name)..reset();
        expect(recipe.onAction('pause'), isTrue);
        final content = recipe.content();
        // The Dynamic Island and Android's status bar chip show the timer.
        expect(content.timer?.isPaused, isTrue);
        expect(content.ios?.compactTrailing, IosIslandContent.timer);
        // A metric shows it too: the body does not repeat the time.
        expect(content.body, isNot(contains(RegExp(r'\d:\d\d'))));
      });
    }
  });

  test('Match score shows the score once on Android', () {
    final recipe = recipes.firstWhere((r) => r.name == 'Match score')
      ..reset()
      ..next();
    final content = recipe.content();
    // The metrics show both scores; the Dynamic Island shows them from
    // extra, which only a custom layout shows on Android.
    expect(content.body, isNull);
    expect(content.ios?.compactTrailing, const IosIslandContent.extra('score'));
    expect(content.extra['score'], '1 - 0');
  });

  test('keys are unique', () {
    expect(recipes.map((r) => r.key).toSet(), hasLength(recipes.length));
  });
}
