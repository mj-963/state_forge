import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:state_forge/state_forge.dart' hide Store, EffectStore;
// A store written against the pure Dart core, as a Dart-only package would.
import 'package:state_forge_core/state_forge_core.dart' as core;

class CoreCounter extends core.EffectStore<int, String> {
  CoreCounter() : super(0);

  void increment() {
    emit(state + 1);
    effect('incremented');
  }
}

/// A store whose state is a mutable list changed in place.
class CoreLog extends core.Store<List<String>> {
  CoreLog() : super(<String>[]);

  void append(String line) {
    state.add(line);
    notifyListeners();
  }
}

void main() {
  tearDown(() => core.StateForge.diagnostics = null);

  testWidgets('a core store works with StoreProvider, watch, read, select, '
      'ForgeBuilder and ForgeListener', (tester) async {
    final effects = <String>[];
    await tester.pumpWidget(
      StoreProvider<CoreCounter>(
        create: (_) => CoreCounter(),
        child: MaterialApp(
          home: ForgeListener<CoreCounter, String>(
            onEffect: (_, e) => effects.add(e),
            child: Builder(
              builder: (context) {
                final watched = context.watch<CoreCounter>().state;
                final selected = context.select<CoreCounter, int, bool>(
                  (s) => s.isEven,
                );
                return Column(
                  children: [
                    Text('watch $watched'),
                    Text('even $selected'),
                    ForgeBuilder<CoreCounter, int>(
                      builder: (_, s, __) => Text('builder $s'),
                    ),
                    ElevatedButton(
                      onPressed: () => context.read<CoreCounter>().increment(),
                      child: const Text('add'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('add'));
    await tester.pump();
    expect(find.text('watch 1'), findsOneWidget);
    expect(find.text('even false'), findsOneWidget);
    expect(find.text('builder 1'), findsOneWidget);
    expect(effects, ['incremented']);
  });

  testWidgets('watch rebuilds when the state changes in place', (tester) async {
    late CoreLog store;
    await tester.pumpWidget(
      StoreProvider<CoreLog>(
        create: (_) => store = CoreLog(),
        child: MaterialApp(
          home: Builder(
            builder: (context) => Text(
              'lines ${context.watch<CoreLog>().state.length}',
            ),
          ),
        ),
      ),
    );
    expect(find.text('lines 0'), findsOneWidget);
    store.append('a');
    await tester.pump();
    expect(find.text('lines 1'), findsOneWidget);
    store.append('b');
    await tester.pump();
    expect(find.text('lines 2'), findsOneWidget);
  });

  testWidgets('select over an in-place state rebuilds when the selected '
      'value changes', (tester) async {
    late CoreLog store;
    await tester.pumpWidget(
      StoreProvider<CoreLog>(
        create: (_) => store = CoreLog(),
        child: MaterialApp(
          home: ForgeSelector<CoreLog, List<String>, int>(
            select: (s) => s.length,
            builder: (_, n, __) => Text('selected $n'),
          ),
        ),
      ),
    );
    store.append('a');
    await tester.pump();
    expect(find.text('selected 1'), findsOneWidget);
  });

  testWidgets('a provided core store shows up in DevTools', (tester) async {
    core.StateForge.diagnostics = null;
    late CoreCounter store;
    await tester.pumpWidget(
      StoreProvider<CoreCounter>(
        create: (_) => store = CoreCounter(),
        child: const SizedBox(),
      ),
    );
    expect(core.StateForge.diagnostics, same(ForgeDevTools.instance));
    expect(store.isDisposed, isFalse);
  });

  test('a core store adapts to a Listenable', () async {
    final store = CoreCounter();
    var calls = 0;
    final listenable = store.asListenable()..addListener(() => calls++);
    store.increment();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    listenable.dispose();
  });
}
