import 'dart:async';
import 'dart:typed_data';

import 'cobs.dart';

/// Stateful COBS stream framer.
///
/// Feed raw bytes from any transport with [addChunk]; decoded frames are
/// delivered to callers blocked on [next]. Call [drain] when the transport
/// closes to unblock any pending [next] calls with an error.
class CobsFramer {
  final BytesBuilder _accum = BytesBuilder();
  final List<Completer<Uint8List>> _waiters = [];
  final List<Uint8List> _ready = [];
  Object? _error;

  void addChunk(Uint8List chunk) {
    var start = 0;
    for (var i = 0; i < chunk.length; i++) {
      if (chunk[i] == 0) {
        _accum.add(Uint8List.sublistView(chunk, start, i));
        final frame = _accum.takeBytes();
        start = i + 1;
        if (frame.isNotEmpty) {
          try {
            _deliver(cobsDecode(frame));
          } catch (_) {}
        }
      }
    }
    if (start < chunk.length) {
      _accum.add(Uint8List.sublistView(chunk, start));
    }
  }

  void addError(Object error, [StackTrace? st]) {
    _error = error;
    while (_waiters.isNotEmpty) {
      _waiters.removeAt(0).completeError(error, st);
    }
  }

  void _deliver(Uint8List frame) {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete(frame);
    } else {
      _ready.add(frame);
    }
  }

  /// Returns the next decoded frame, waiting if none is available.
  Future<Uint8List> next() {
    if (_error != null) return Future.error(_error!);
    if (_ready.isNotEmpty) return Future.value(_ready.removeAt(0));
    final c = Completer<Uint8List>();
    _waiters.add(c);
    return c.future;
  }

  /// Fails all pending [next] calls with [error]. Call on transport close.
  void drain(Object error) {
    while (_waiters.isNotEmpty) {
      _waiters.removeAt(0).completeError(error);
    }
  }
}
