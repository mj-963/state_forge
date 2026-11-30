import 'dart:async';

import 'package:state_forge_core/state_forge_core.dart';
import 'package:test/test.dart';

class CounterStore extends Store<int> {
  CounterStore([super.initial = 0]);

  void increment() => emit(state + 1);

  void incrementSync() => emitSync(state + 1);
}

/// A store whose state is a mutable list changed in place.
class LogStore extends Store<List<String>> {
  LogStore() : super(<String>[]);

  void append(String line) {
    state.add(line);
    notifyListeners();
  }
}

class _Diagnostics implements StateForgeDiagnostics {
  final registered = <Store>[];
  final transitions = <(Object?, Object?)>[];

  @override
  void init() {}

  @override
  void registerStore(Store store) => registered.add(store);

  @override
  void unregisterStore(Store store) {}

  @override
  void recordTransition(Store store, Object? oldState, Object? newState) =>
      transitions.add((oldState, newState));

  @override
  void recordEffect(Store store, Object effect) {}
}

void main() {
  tearDown(() {
    StateForge.observer = null;
    StateForge.diagnostics = null;
  });

  group('stream', () {
    test('batched emits arrive as one event with the latest state', () async {
      final store = CounterStore();
      final seen = <int>[];
      store.stream.listen(seen.add);
      store
        ..increment()
        ..increment()
        ..increment();
      expect(seen, isEmpty, reason: 'emit notifies in a microtask');
      await Future<void>.delayed(Duration.zero);
      expect(seen, [3]);
    });

    test('emitSync arrives at once', () {
      final store = CounterStore();
      final seen = <int>[];
      store.stream.listen(seen.add, onDone: () {});
      store.incrementSync();
      // Broadcast stream events are delivered asynchronously; flush them.
      return Future<void>.delayed(Duration.zero, () => expect(seen, [1]));
    });

    test('does not replay; closes on dispose', () async {
      final store = CounterStore(5);
      final done = Completer<void>();
      final seen = <int>[];
      store.stream.listen(seen.add, onDone: done.complete);
      store.dispose();
      await done.future.timeout(const Duration(seconds: 1));
      expect(seen, isEmpty);
      expect(store.stream, emitsDone);
    });
  });

  group('notifyListeners (state changed in place)', () {
    test('notifies listeners and the stream with the mutated state', () async {
      final store = LogStore();
      var calls = 0;
      store.addListener(() => calls++);
      final seen = <List<String>>[];
      store.stream.listen(seen.add);
      store.append('a');
      store.append('b');
      expect(calls, 2, reason: 'in-place changes notify immediately');
      await Future<void>.delayed(Duration.zero);
      // One event per change, each carrying the (same, mutated) state object.
      expect(seen, hasLength(2));
      expect(seen.every((s) => identical(s, store.state)), isTrue);
    });

    test('the observer and diagnostics record it as a change', () {
      final diagnostics = _Diagnostics();
      StateForge.diagnostics = diagnostics;
      final emits = <(Object?, Object?)>[];
      StateForge.observer =
          ForgeObserver(onEmit: (_, o, n) => emits.add((o, n)));
      final store = LogStore()..append('x');
      expect(emits, hasLength(1));
      expect(identical(emits.single.$1, store.state), isTrue);
      expect(identical(emits.single.$2, store.state), isTrue);
      expect(diagnostics.transitions, hasLength(1));
    });

    test('does nothing after dispose', () {
      final store = LogStore()..dispose();
      expect(() => store.append('late'), returnsNormally);
    });
  });

  group('diagnostics registration', () {
    test('a store created before diagnostics registers on its next change', () {
      final store = CounterStore();
      final diagnostics = _Diagnostics();
      StateForge.diagnostics = diagnostics;
      expect(diagnostics.registered, isEmpty);
      store.incrementSync();
      store.incrementSync();
      expect(diagnostics.registered, [store], reason: 'registered once');
    });

    test('a store created after diagnostics registers at once, only once', () {
      final diagnostics = _Diagnostics();
      StateForge.diagnostics = diagnostics;
      final store = CounterStore()..incrementSync();
      store.ensureRegistered();
      expect(diagnostics.registered, [store]);
    });
  });
}
