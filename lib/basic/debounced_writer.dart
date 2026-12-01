import 'dart:async';

/// One write in flight and one latest pending value, regardless of event rate.
class DebouncedWriter<T> {
  DebouncedWriter(
    this.write, {
    this.delay = const Duration(milliseconds: 350),
    required this.onError,
  });
  final Future<void> Function(T) write;
  final void Function(Object, StackTrace) onError;
  final Duration delay;
  Timer? _timer;
  T? _pending;
  bool _hasPending = false;
  Future<void>? _running;
  bool _closed = false;

  void add(T value) {
    if (_closed) return;
    _pending = value;
    _hasPending = true;
    _timer?.cancel();
    _timer = Timer(delay, () => _flush(respectDelay: true));
  }

  Future<void> flush() => _flush(respectDelay: false);

  Future<void> _flush({required bool respectDelay}) async {
    if (respectDelay && (_timer?.isActive ?? false)) return;
    if (!respectDelay) {
      _timer?.cancel();
      _timer = null;
    }
    final running = _running;
    if (running != null) {
      // A timer can leave the latest value to the writer that already owns
      // the slot. Only an explicit flush needs to wait for completion.
      if (respectDelay) return;
      await running;
      if (_hasPending || _running != null) await _flush(respectDelay: false);
      return;
    }
    if (!_hasPending) return;
    final value = _pending as T;
    _hasPending = false;
    final completion = Completer<void>();
    _running = completion.future;
    try {
      await write(value);
    } catch (e, st) {
      onError(e, st);
    } finally {
      _running = null;
      completion.complete();
    }
    if (_hasPending && !(_timer?.isActive ?? false)) {
      await _flush(respectDelay: respectDelay);
    }
  }

  Future<void> close() async {
    _closed = true;
    await flush();
  }
}
