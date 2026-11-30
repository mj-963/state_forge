# Core Concepts 🏗️

[StateForge](../../README.md) is built around one premise: **the Store is the
state layer for a feature.**

Logic, state, and one-time effects live in a single plain Dart object that can
be scoped in the Flutter widget tree.

## 1. The Store (`Store<S>`)
The `Store` is the brain of your feature. It is a plain class with no `BuildContext` dependency that manages a single state object and serves as the only point of entry for modifying that state.

### Basic Implementation
```dart
class CounterStore extends Store<int> {
  CounterStore() : super(0);

  void increment() => emit(state + 1);
}
```

### Key Store Methods:
- **`emit(S newState)`**: The standard way to update state. Updates are coalesced per microtask to prevent redundant UI rebuilds.
- **`emitSync(S newState)`**: Updates state and notifies the UI immediately. Use this for frame-perfect logic (animations, drawing).
- **`guard(Future<T> Function() action)`**: Runs an async function, reports errors to observers and the global `onError` handler, then rethrows so the store can decide whether to emit a failure state.
- **`keep(T resource)`**: Registers a resource (Timer, StreamSubscription, etc.) to be auto-disposed when the store is destroyed.
- **`notifyListeners()`**: Signals that the state changed *in place* (the same object, mutated). See below.
- **`stream`**: The store's states as a `Stream<S>`, for `StreamBuilder`, pure Dart code or other state libraries.

### State that changes in place
`emit` ignores a state equal to the current one, so a store holding a large mutable object (a document being edited, a chat transcript growing token by token) can change it in place and call `notifyListeners()` instead of copying it on every change. Listeners, `stream`, `context.watch`, the observer, DevTools and `forgeTest` all treat it as a change. Selectors compare the value they select, so select something that changes, such as a length:

```dart
class TranscriptStore extends Store<List<String>> {
  TranscriptStore() : super([]);

  void append(String line) {
    state.add(line);   // changed in place: no copy
    notifyListeners(); // recorded and delivered like an emit
  }
}

ForgeSelector<TranscriptStore, List<String>, int>(
  select: (lines) => lines.length, // not the list itself: it is the same object
  builder: (context, count, store) => Text('$count lines'),
)
```

Prefer `emit` with a new immutable state where you can. An alternative that keeps every state immutable is a small state object holding the mutable data plus a revision number, emitted with the revision increased on each change.

### Stores in pure Dart packages
Every widget accepts a store from `package:state_forge_core`, so business logic can live in a Dart-only package (shared with a server, a CLI or several apps) and still be used with `StoreProvider`, `context.watch`, `ForgeBuilder` and the rest:

```dart
// my_logic/lib/cart_store.dart: depends only on state_forge_core
import 'package:state_forge_core/state_forge_core.dart';

class CartStore extends Store<int> {
  CartStore() : super(0);
  void add() => emit(state + 1);
}

// The app
StoreProvider<CartStore>(create: (_) => CartStore(), child: const CartPage())
```

Call `StateForge.init()` early in `main()` so DevTools sees every store from the start.

---

## 2. AsyncState
Most features deal with loading data. Instead of writing your own `Loading`, `Success`, and `Error` classes every time, use the built-in `AsyncState<T>`.

```dart
class UserStore extends Store<AsyncState<User>> {
  UserStore(this.api) : super(const Idle());
  final UserApi api;

  Future<void> load(int id) async {
    emit(const Loading());
    await guard(() async {
      final user = await api.fetchUser(id);
      emit(Success(user));
    });
  }
}
```

### Pattern Matching in the UI
```dart
state.when(
  idle: () => const Text('Ready'),
  loading: () => const CircularProgressIndicator(),
  success: (user) => Text('Hello ${user.name}'),
  failure: (e) => Text('Error: $e'),
)
```

---

## 3. Pattern A vs. Pattern B
StateForge supports two distinct ways to design your state.

### Pattern A: Sealed Variants (Recommended)
Best for features with mutually exclusive states (e.g., Auth, Loading).
```dart
sealed class AuthState {}
class AuthIdle extends AuthState {}
class AuthSuccess extends AuthState { final User user; AuthSuccess(this.user); }
```
**Benefit**: The compiler ensures you handle every case in your `switch` or `.when()`.

### Pattern B: Data Class
Best for complex forms or settings where many fields update independently.
```dart
class ProfileState {
  final String name;
  final bool isEditing;
  const ProfileState({this.name = '', this.isEditing = false});

  // Use named transitions for better readability
  ProfileState withName(String n) => ProfileState(name: n, isEditing: isEditing);
  ProfileState toggleEdit() => ProfileState(name: name, isEditing: !isEditing);
}
```
**Benefit**: Readable state transitions without requiring generated helpers.

Related docs: [UI Integration](widgets.md),
[Advanced Features](advanced-features.md), and
[Migration Guides](../README.md#migration-path).
