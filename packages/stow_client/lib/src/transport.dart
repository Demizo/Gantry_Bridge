import 'dart:typed_data';

/// Async byte-level transport for the Stow protocol.
///
/// Implementations must delimit messages: [receive] returns exactly one
/// complete CBOR frame per call.
abstract class StowTransport {
  Future<void> send(Uint8List data);
  Future<Uint8List> receive();
  Future<void> close() async {}
}
