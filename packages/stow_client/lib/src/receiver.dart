import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'messages.dart';
import 'transport.dart';

typedef ResponseCallback = FutureOr<void> Function(StowMessage message);

class Receiver {
  final StowTransport _transport;
  final List<ResponseCallback> _callbacks = [];
  final Queue<StowMessage> _pending = Queue<StowMessage>();

  Future<void>? _loop;
  bool _stopping = false;

  Completer<StowMessage>? _waiter;
  List<Type>? _expectedTypes;

  Receiver(this._transport);

  void start() {
    if (_loop != null) return;
    _stopping = false;
    _loop = _run();
  }

  Future<void> stop() async {
    _stopping = true;
    final loop = _loop;
    _loop = null;
    if (loop != null) {
      try {
        await loop;
      } catch (_) {}
    }
    if (_waiter != null && !_waiter!.isCompleted) {
      _waiter!.completeError(StateError('Receiver stopped'));
    }
    _waiter = null;
    _expectedTypes = null;
    _pending.clear();
  }

  void addCallback(ResponseCallback cb) {
    if (!_callbacks.contains(cb)) _callbacks.add(cb);
  }

  void removeCallback(ResponseCallback cb) {
    _callbacks.remove(cb);
  }

  Future<StowMessage> expectResponse([List<Type>? expectedTypes]) {
    if (_waiter != null && !_waiter!.isCompleted) {
      throw StateError('A response is already being awaited');
    }
    final completer = Completer<StowMessage>();
    while (_pending.isNotEmpty) {
      final msg = _pending.removeFirst();
      if (expectedTypes == null || _matches(msg, expectedTypes)) {
        completer.complete(msg);
        return completer.future;
      }
      _fireCallbacks(msg);
    }
    _expectedTypes = expectedTypes;
    _waiter = completer;
    return completer.future;
  }

  void clearExpected() {
    if (_waiter != null && !_waiter!.isCompleted) {
      _waiter!.completeError(StateError('Waiter cleared'));
    }
    _waiter = null;
    _expectedTypes = null;
    _pending.clear();
  }

  bool _matches(StowMessage msg, List<Type> types) {
    for (final t in types) {
      if (msg.runtimeType == t) return true;
    }
    return false;
  }

  void _fireCallbacks(StowMessage msg) {
    for (final cb in List.of(_callbacks)) {
      try {
        final result = cb(msg);
        if (result is Future) {
          result.catchError((Object e, StackTrace st) {});
        }
      } catch (_) {
        // swallow
      }
    }
  }

  Future<void> _run() async {
    while (!_stopping) {
      Uint8List frame;
      try {
        frame = await _transport.receive();
      } catch (_) {
        return;
      }
      StowMessage msg;
      try {
        msg = decodeMessage(frame);
      } catch (_) {
        continue;
      }
      _dispatch(msg);
    }
  }

  void _dispatch(StowMessage msg) {
    if (msg is! Update) {
      final waiter = _waiter;
      if (waiter != null && !waiter.isCompleted) {
        final types = _expectedTypes;
        if (types == null || _matches(msg, types)) {
          _waiter = null;
          _expectedTypes = null;
          waiter.complete(msg);
        }
      } else {
        _pending.add(msg);
      }
    }
    _fireCallbacks(msg);
  }
}
