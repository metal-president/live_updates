import 'package:flutter_test/flutter_test.dart';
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

  test('keys are unique', () {
    expect(recipes.map((r) => r.key).toSet(), hasLength(recipes.length));
  });
}
