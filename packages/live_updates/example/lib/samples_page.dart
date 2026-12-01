import 'dart:async';

import 'package:live_updates/live_updates.dart';
import 'package:material_ui/material_ui.dart';

import 'recipes/recipe.dart';

/// A sample live update to check on a simulator or emulator.
class Sample {
  const Sample(this.name, this.description, this.content);

  final String name;
  final String description;

  /// Built on every Show, so text edited here appears after a hot reload.
  final LiveUpdateContent Function() content;

  /// Each sample has a key of its own: Show again updates it in place.
  String get key => 'sample-$name';
}

const _icon = LiveUpdateIcon.symbol('shippingbox.fill');
const _androidIcon = AndroidLiveUpdateOptions(
  smallIcon: LiveUpdateIcon.native('ic_stat_parcel'),
);

DateTime _inMinutes(int minutes) =>
    DateTime.now().add(Duration(minutes: minutes));

/// One sample per built-in layout, a caption and a secondary row, a custom
/// layout, content hidden on the Lock Screen and content that switches to its
/// ended version. Edit the
/// texts, hot reload and tap Show to check them on the device.
final samples = <Sample>[
  Sample(
    'standard',
    'Title, body, progress and a countdown',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      progress: .6,
      icon: _icon,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      android: _androidIcon,
    ),
  ),
  Sample(
    'timer',
    'A large countdown (iOS timer layout)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'Arriving soon',
      icon: _icon,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      ios: const IosLiveUpdateOptions(
        layout: IosLiveUpdateLayout.timer,
        compactTrailing: IosIslandContent.timer,
      ),
      android: _androidIcon,
    ),
  ),
  Sample(
    'metrics',
    'Three values (iOS metrics layout, Android 17 MetricStyle)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      icon: _icon,
      metrics: [
        LiveUpdateMetric.timer('Arrives in', _inMinutes(15)),
        const LiveUpdateMetric.decimal('Distance', 2.4, unit: 'km'),
        const LiveUpdateMetric.integer('Stops', 2),
      ],
      ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.metrics),
      android: _androidIcon,
    ),
  ),
  Sample(
    'stepper',
    'Stages (iOS stepper layout, Android 16 progress segments)',
    () => const LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      icon: _icon,
      steps: LiveUpdateSteps([
        'Ordered',
        'Preparing',
        'On the way',
        'Delivered',
      ], current: 2),
      ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
      android: _androidIcon,
    ),
  ),
  Sample(
    'journey',
    'From and to (iOS journey layout)',
    () => const LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      progress: .6,
      icon: _icon,
      journey: LiveUpdateJourney(
        from: 'Shop',
        to: 'Home',
        fromDetail: '18:10',
        toDetail: '18:30',
      ),
      ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.journey),
      android: _androidIcon,
    ),
  ),
  Sample(
    'caption',
    'A third line below the body (Android: the sub text or another line)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      caption: '2 items, paid',
      progress: .6,
      icon: _icon,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      android: _androidIcon,
    ),
  ),
  Sample(
    'secondary row',
    'Standard layout with a caption, the metrics as a second row and two '
        'buttons (iOS secondaryRow, expandedLeading)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      caption: '2 items, paid',
      progress: .6,
      icon: _icon,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      metrics: const [
        LiveUpdateMetric.decimal('Distance', 2.4, unit: 'km'),
        LiveUpdateMetric.integer('Stops', 2),
      ],
      actions: const [
        LiveUpdateAction(
          id: 'call',
          title: 'Call',
          icon: LiveUpdateIcon.symbol('phone'),
          opensApp: true,
        ),
        LiveUpdateAction(id: 'cancel', title: 'Cancel'),
      ],
      ios: const IosLiveUpdateOptions(
        secondaryRow: IosLiveUpdateRow.metrics,
        expandedLeading: IosIslandContent.timer,
        expandedTrailing: IosIslandContent.progress,
      ),
      android: _androidIcon,
    ),
  ),
  Sample(
    'custom',
    'The delivery layout (SwiftUI and res/layout XML)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      progress: .6,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      image: const LiveUpdateImage.asset(
        'assets/parcel.png',
        maxDimension: 128,
      ),
      extra: const {
        'status': 'The courier is nearby',
        'distance': '1.6 km',
        'stops': '1',
        'arrival': '18:30',
      },
      extraImages: const {
        'courier': LiveUpdateImage.asset(
          'assets/courier.png',
          maxDimension: 96,
        ),
      },
      ios: const IosLiveUpdateOptions(
        layout: IosLiveUpdateLayout.custom('delivery'),
      ),
      android: const AndroidLiveUpdateOptions(
        smallIcon: LiveUpdateIcon.native('ic_stat_parcel'),
        mode: AndroidLiveUpdateMode.ongoing,
        customLayout: AndroidCustomLayout(
          'live_update_delivery',
          expanded: 'live_update_delivery_expanded',
        ),
      ),
    ),
  ),
  Sample(
    'hidden',
    'publicContent, shown on a locked device that hides sensitive content',
    () => LiveUpdateContent(
      title: 'Order #1234: 2 items',
      body: 'Leave at the side door',
      progress: .6,
      icon: _icon,
      timer: LiveUpdateTimer.countdown(_inMinutes(15)),
      publicContent: const LiveUpdatePublicContent(
        title: 'Delivery',
        body: 'Unlock for details',
      ),
      android: _androidIcon,
    ),
  ),
  Sample(
    'ended',
    'Switches to endedContent 20 seconds after Show (Android: on time '
        'with exact alarms)',
    () => LiveUpdateContent(
      title: 'Order #1234',
      body: 'Arriving now',
      progress: .9,
      icon: _icon,
      endAt: DateTime.now().add(const Duration(seconds: 20)),
      endedContent: const LiveUpdateEndedContent(
        title: 'Order #1234',
        body: 'Delivered',
        icon: LiveUpdateIcon.symbol('checkmark.circle.fill'),
      ),
      android: _androidIcon,
    ),
  ),
];

/// Shows, updates and ends the [samples] and [recipes] on the device, with
/// the result of [LiveUpdateContent.check] for each, and
/// [LiveUpdates.diagnose] on top.
class SamplesPage extends StatefulWidget {
  const SamplesPage({super.key});

  @override
  State<SamplesPage> createState() => _SamplesPageState();
}

class _SamplesPageState extends State<SamplesPage> {
  String _diagnostics = 'Tap Diagnose to check the setup.';
  String _status = '';

  /// Button presses of the shown recipes, by recipe key.
  final _recipeActions = <String, StreamSubscription<String>>{};

  @override
  void dispose() {
    for (final s in _recipeActions.values) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _diagnose() async {
    final d = await LiveUpdates.diagnose();
    debugPrint('$d');
    if (!mounted) return;
    setState(() => _diagnostics = '$d');
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      setState(() => _status = '$label: ok');
    } on LiveUpdateException catch (e) {
      if (!mounted) return;
      setState(() => _status = '$label: ${e.reason.name}: ${e.message}');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _status = '$label: $e');
    }
  }

  Future<void> _show(Sample s) => _run('show ${s.name}', () async {
    if (!await LiveUpdates.requestPermission()) {
      throw StateError('not allowed or not supported on this device');
    }
    await LiveUpdates.startOrUpdate(s.key, s.content());
  });

  Future<void> _end(Sample s) => _run('end ${s.name}', () async {
    await (await LiveUpdates.find(s.key))?.end(dismissAfter: Duration.zero);
  });

  /// Shows the recipe from its first state, replacing it if it is shown.
  Future<void> _showRecipe(Recipe r) => _run('show ${r.name}', () async {
    if (!await LiveUpdates.requestPermission()) {
      throw StateError('not allowed or not supported on this device');
    }
    r.reset();
    await _postRecipe(r);
  });

  /// Moves the recipe on and posts it, or shows it from its first state when
  /// it is not running (never shown, ended or removed).
  Future<void> _nextRecipe(Recipe r) async {
    if (await LiveUpdates.find(r.key) == null) return _showRecipe(r);
    if (!r.next()) {
      if (mounted) setState(() => _status = '${r.name}: no next state');
      return;
    }
    await _run('${r.name}: next', () => _postRecipe(r));
  }

  /// Posts the recipe's content and listens to its buttons. The update may
  /// be a new one (with a new id) when the previous one had ended.
  Future<void> _postRecipe(Recipe r) async {
    final update = await LiveUpdates.startOrUpdate(r.key, r.content());
    if (!mounted) return;
    unawaited(_recipeActions[r.key]?.cancel());
    _recipeActions[r.key] = update.actions.listen(
      (actionId) => _onRecipeAction(r, actionId),
    );
  }

  void _onRecipeAction(Recipe r, String actionId) {
    if (r.finishesOn(actionId)) {
      // The example page also ends an update on 'cancel'; ending twice is
      // harmless.
      unawaited(_endRecipe(r));
    } else if (r.onAction(actionId)) {
      unawaited(_run('${r.name}: $actionId', () => _postRecipe(r)));
    }
  }

  Future<void> _endRecipe(Recipe r) => _run('end ${r.name}', () async {
    await _recipeActions.remove(r.key)?.cancel();
    await (await LiveUpdates.find(r.key))?.end(dismissAfter: Duration.zero);
    r.reset();
  });

  Future<void> _endAll() => _run('end all', () async {
    final subs = [..._recipeActions.values];
    _recipeActions.clear();
    for (final s in subs) {
      await s.cancel();
    }
    for (final r in recipes) {
      r.reset();
    }
    await LiveUpdates.endAll();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Samples')),
    body: ListView(
      children: [
        ListTile(
          title: const Text('Setup'),
          subtitle: SelectableText(
            _diagnostics,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
          trailing: OutlinedButton(
            onPressed: _diagnose,
            child: const Text('Diagnose'),
          ),
        ),
        if (_status.isNotEmpty) ListTile(dense: true, title: Text(_status)),
        const Divider(),
        for (final s in samples) _SampleTile(s, _show, _end),
        const Divider(),
        const ListTile(
          title: Text('Recipes'),
          subtitle: Text(
            'Use cases built from the layouts above (lib/recipes/). Next '
            'moves each one on as an event of the app would.',
          ),
        ),
        for (final r in recipes)
          _RecipeTile(r, _showRecipe, _nextRecipe, _endRecipe),
        ListTile(
          title: const Text('End all'),
          trailing: OutlinedButton(
            onPressed: _endAll,
            child: const Text('End all'),
          ),
        ),
      ],
    ),
  );
}

class _SampleTile extends StatelessWidget {
  const _SampleTile(this.sample, this.show, this.end);

  final Sample sample;
  final Future<void> Function(Sample) show;
  final Future<void> Function(Sample) end;

  @override
  Widget build(BuildContext context) {
    // Checked on every build, so it follows edits after a hot reload.
    final issues = sample.content().check();
    return ListTile(
      title: Text(sample.name),
      subtitle: Text(
        [sample.description, for (final i in issues) '• $i'].join('\n'),
      ),
      isThreeLine: issues.isNotEmpty,
      trailing: Wrap(
        spacing: 4,
        children: [
          FilledButton(
            onPressed: () => show(sample),
            child: const Text('Show'),
          ),
          OutlinedButton(
            onPressed: () => end(sample),
            child: const Text('End'),
          ),
        ],
      ),
    );
  }
}

class _RecipeTile extends StatelessWidget {
  const _RecipeTile(this.recipe, this.show, this.next, this.end);

  final Recipe recipe;
  final Future<void> Function(Recipe) show;
  final Future<void> Function(Recipe) next;
  final Future<void> Function(Recipe) end;

  @override
  Widget build(BuildContext context) {
    final issues = recipe.content().check(key: recipe.key);
    return ListTile(
      title: Text(recipe.name),
      subtitle: Text(
        [recipe.description, for (final i in issues) '• $i'].join('\n'),
      ),
      isThreeLine: true,
      trailing: Wrap(
        spacing: 4,
        children: [
          FilledButton(
            onPressed: () => show(recipe),
            child: const Text('Show'),
          ),
          OutlinedButton(
            onPressed: () => next(recipe),
            child: const Text('Next'),
          ),
          OutlinedButton(
            onPressed: () => end(recipe),
            child: const Text('End'),
          ),
        ],
      ),
    );
  }
}
