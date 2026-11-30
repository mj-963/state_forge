import 'dart:async';

import 'package:meta/meta.dart';

import 'config.dart';

/// A callback invoked when a [Store] notifies listeners.
typedef StoreListener = void Function();

/// A resource with explicit cleanup semantics.
///
/// Pass a [ForgeDisposable] to [Store.keep] when a store-owned helper registers
/// listeners or timers that should be released with the store.
abstract interface class ForgeDisposable {
  /// Releases the resource.
  void dispose();
}

/// The foundation for all business logic in StateForge.
abstract class Store<S> {
  /// Initializes the store with its initial state.
  Store(this._state) {
    ensureRegistered();
    StateForge.observer?.handleCreate(this);
  }

  S _state;
  bool _disposed = false;
  bool _emitQueued = false;
  bool _isNotifying = false;
  List<StoreListener>? _listeners = <StoreListener>[];
  bool _registered = false;
  StreamController<S>? _stateController;

  /// The current immutable state of the store.
  S get state => _state;

  /// Whether the store has been disposed.
  bool get isDisposed => _disposed;

  final _effectController = StreamController<Object>.broadcast();

  /// Exposes the stream of effects emitted by this store.
  Stream<Object> get effectStream => _effectController.stream;

  final List<Object> _resources = [];

  /// The store's states as a broadcast stream: one event per notification,
  /// carrying the state at that moment (so several [emit]s in one synchronous
  /// turn arrive as one event with the latest state, exactly as listeners see
  /// them). It does not replay: read [state] for the current value. Closed when
  /// the store is disposed.
  ///
  /// Use it where a [Stream] is the natural fit: `StreamBuilder`, a pure Dart
  /// consumer, a server, or another state library's stream adapter.
  ///
  /// Events are delivered asynchronously. For a state changed in place (see
  /// [notifyListeners]) every event carries the same object, so a subscriber
  /// sees its contents as they are when the event arrives.
  Stream<S> get stream {
    if (_disposed) return const Stream.empty();
    return (_stateController ??= StreamController<S>.broadcast()).stream;
  }

  /// Registers this store with [StateForge.diagnostics] if it hasn't been yet.
  ///
  /// Stores register themselves when created; one created before diagnostics
  /// were installed (for example before `StateForge.init()`) registers here on
  /// its next change instead. Called by framework integrations; apps don't
  /// need it.
  void ensureRegistered() {
    if (_registered || _disposed) return;
    final diagnostics = StateForge.diagnostics;
    if (diagnostics == null) return;
    _registered = true;
    diagnostics.registerStore(this);
  }

  /// Registers a callback to run when this store notifies listeners.
  void addListener(StoreListener listener) {
    if (_disposed) return;
    _listeners ??= <StoreListener>[];
    _listeners!.add(listener);
  }

  /// Removes a previously registered listener.
  void removeListener(StoreListener listener) {
    final listeners = _listeners;
    if (listeners == null) return;
    if (_isNotifying) {
      _listeners = List<StoreListener>.of(listeners)..remove(listener);
    } else {
      listeners.remove(listener);
    }
  }

  /// Updates the store's state and notifies listeners.
  @protected
  void emit(S newState) {
    if (_disposed || _state == newState) return;

    final oldState = _state;

    _record('', oldState, newState);
    _state = newState;
    _queueNotify();
  }

  /// Updates the state and notifies listeners immediately.
  @protected
  void emitSync(S newState) {
    if (_disposed || _state == newState) return;

    final oldState = _state;

    _record(' (Sync)', oldState, newState);
    _state = newState;
    _notify();
  }

  /// Emits a one-time side effect.
  @protected
  void effect(Object effect) {
    if (!_disposed) {
      if (StateForge.debugMode) {
        _debugLog('[StateForge] $runtimeType Effect: $effect');
      }
      StateForge.diagnostics?.recordEffect(this, effect);
      StateForge.observer?.handleEffect(this, effect);
      _effectController.add(effect);
    }
  }

  /// Performs an optimistic state update.
  @protected
  Future<T?> optimistic<T>(
    S optimisticState,
    Future<T> action, {
    S? onFailure,
  }) async {
    final previousState = state;
    emit(optimisticState);
    try {
      return await action;
    } catch (e, stack) {
      emit(onFailure ?? previousState);
      StateForge.observer?.handleError(this, e, stack);
      if (StateForge.onError != null) {
        StateForge.onError!(e, stack);
      }
      rethrow;
    }
  }

  /// Registers a resource to be automatically cleaned up.
  T keep<T extends Object>(T resource) {
    _resources.add(resource);
    return resource;
  }

  /// Executes an asynchronous action safely.
  @protected
  Future<T?> guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e, stack) {
      StateForge.observer?.handleError(this, e, stack);
      if (StateForge.onError != null) {
        StateForge.onError!(e, stack);
      }
      rethrow;
    }
  }

  /// Signals that [state] changed **in place**: the same object, mutated.
  ///
  /// [emit] ignores a state equal to the current one, so a store whose state
  /// is a mutable object (a growing document, a list edited in place) calls
  /// this after changing it instead. It is a full state change: the
  /// observer, diagnostics and `forgeTest` record it (with the old and new
  /// state being the same object), every listener and [stream] subscriber is
  /// notified at once, and `context.watch` rebuilds. Selectors rebuild only if
  /// the value they select compares unequal, so select a value that changes
  /// (a length, a revision) rather than the mutated object itself.
  ///
  /// Prefer [emit] with a new immutable state where you can; reach for this
  /// when copying the state on every change would be too costly.
  @protected
  void notifyListeners() {
    if (_disposed) return;
    _record(' (in place)', _state, _state);
    _notify();
  }

  void _record(String how, S oldState, S newState) {
    if (StateForge.debugMode) {
      _debugLog('[StateForge] $runtimeType$how: $oldState -> $newState');
    }
    ensureRegistered();
    StateForge.diagnostics?.recordTransition(this, oldState, newState);
    StateForge.observer?.handleEmit(this, oldState, newState);
  }

  void _queueNotify() {
    if (_emitQueued) return;
    _emitQueued = true;
    scheduleMicrotask(() {
      _emitQueued = false;
      if (!_disposed) _notify();
    });
  }

  /// Calls every listener and pushes the current state to [stream].
  void _notify() {
    final listeners = _listeners;
    if (_disposed) return;
    final controller = _stateController;
    if (controller != null && controller.hasListener) controller.add(_state);
    if (listeners == null || listeners.isEmpty) return;

    final snapshot = List<StoreListener>.of(listeners);
    _isNotifying = true;
    try {
      for (final listener in snapshot) {
        if (_listeners?.contains(listener) ?? false) {
          listener();
        }
      }
    } finally {
      _isNotifying = false;
    }
  }

  /// Releases this store and any resources registered with [keep].
  @mustCallSuper
  void dispose() {
    if (_disposed) return;
    _disposed = true;

    StateForge.diagnostics?.unregisterStore(this);
    StateForge.observer?.handleDispose(this);
    _effectController.close();
    _stateController?.close();

    for (final resource in _resources) {
      _disposeResource(resource);
    }
    _resources.clear();
    _listeners = null;
  }

  void _disposeResource(Object resource) {
    if (resource is ForgeDisposable) {
      resource.dispose();
    } else if (resource is Sink) {
      resource.close();
    } else if (resource is StreamSubscription) {
      unawaited(resource.cancel());
    } else if (resource is Timer) {
      resource.cancel();
    } else {
      _tryDisposeDynamic(resource);
    }
  }

  void _tryDisposeDynamic(Object resource) {
    try {
      final disposable = resource as dynamic;
      disposable.dispose();
    } on NoSuchMethodError {
      // Resource does not expose a dispose method. Ignore it.
    }
  }

  void _debugLog(String message) {
    if (!StateForge.debugMode) return;
    assert(() {
      // ignore: avoid_print
      print(message);
      return true;
    }());
  }
}
