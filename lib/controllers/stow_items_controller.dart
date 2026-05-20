import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:stow_client/stow_client.dart';

import '../stow/roles.dart';

enum StowSortMode { byId, nameAsc, nameDesc }

class ItemState {
  Object? lastValue;
  DateTime? lastReadAt;
  bool subscribed = false;
  bool busy = false;
}

class StowItemsController extends ChangeNotifier {
  final StowClient client;
  final List<ItemDescription> items;
  final Map<int, ItemState> _states = {};
  final Set<String> _selectedCategories = {};

  String _search = '';
  StowSortMode _sort = StowSortMode.byId;
  bool _disposed = false;

  static const Duration _opTimeout = Duration(seconds: 3);
  static const int _multiGetChunk = 10;

  late final ResponseCallback _callback;

  StowItemsController(this.client) : items = client.getAllItems() {
    for (final it in items) {
      _states[it.id] = ItemState();
    }
    _callback = _onMessage;
    client.addResponseCallback(_callback);
    // Seed values for readable items.
    unawaited(_initialFetch());
  }

  // ---------------------------------------------------------------------
  // Public getters
  // ---------------------------------------------------------------------

  String get search => _search;
  StowSortMode get sort => _sort;
  Set<String> get selectedCategories => Set.unmodifiable(_selectedCategories);

  ItemState stateFor(int id) => _states[id] ?? ItemState();

  List<String> allCategories() {
    final cats = <String>{};
    for (final it in items) {
      cats.addAll(it.categories);
    }
    final list = cats.toList()..sort();
    return list;
  }

  List<ItemDescription> filteredItems() {
    final q = _search.trim().toLowerCase();
    final filtered = items.where((it) {
      if (q.isNotEmpty && !it.name.toLowerCase().contains(q)) return false;
      if (_selectedCategories.isNotEmpty) {
        final any = it.categories.any(_selectedCategories.contains);
        if (!any) return false;
      }
      return true;
    }).toList();
    switch (_sort) {
      case StowSortMode.byId:
        filtered.sort((a, b) => a.id.compareTo(b.id));
        break;
      case StowSortMode.nameAsc:
        filtered.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case StowSortMode.nameDesc:
        filtered.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
        break;
    }
    return filtered;
  }

  // ---------------------------------------------------------------------
  // Filter setters
  // ---------------------------------------------------------------------

  void setSearch(String value) {
    _search = value;
    notifyListeners();
  }

  void setSort(StowSortMode mode) {
    _sort = mode;
    notifyListeners();
  }

  void toggleCategory(String cat) {
    if (_selectedCategories.contains(cat)) {
      _selectedCategories.remove(cat);
    } else {
      _selectedCategories.add(cat);
    }
    notifyListeners();
  }

  void clearCategories() {
    _selectedCategories.clear();
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Operations
  // ---------------------------------------------------------------------

  /// Fetch one item. Returns `null` on success, or an error message on failure.
  Future<String?> getOne(String name) async {
    final desc = client.getItemDescription(name);
    final state = _states[desc.id]!;
    state.busy = true;
    notifyListeners();
    try {
      final resp = await client.getSync(name, _opTimeout);
      _applyValue(desc.id, resp.value);
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      state.busy = false;
      notifyListeners();
    }
  }

  Future<String?> setOne(String name, Object? value) async {
    final desc = client.getItemDescription(name);
    final state = _states[desc.id]!;
    state.busy = true;
    notifyListeners();
    try {
      await client.setSync(name, value, _opTimeout);
      // Optimistically reflect the new value.
      _applyValue(desc.id, value);
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      state.busy = false;
      notifyListeners();
    }
  }

  Future<String?> toggleSubscription(String name) async {
    final desc = client.getItemDescription(name);
    final state = _states[desc.id]!;
    final wantSubscribe = !state.subscribed;
    state.busy = true;
    notifyListeners();
    try {
      if (wantSubscribe) {
        await client.subscribeSync(name, _opTimeout);
      } else {
        await client.unsubscribeSync(name, _opTimeout);
      }
      state.subscribed = wantSubscribe;
      return null;
    } catch (e) {
      return e.toString();
    } finally {
      state.busy = false;
      notifyListeners();
    }
  }

  /// Issue chunked multi-get over every readable item.
  Future<String?> getAll() async {
    final readable = items.where((i) => i.canRead(kSessionRole)).toList();
    String? lastError;
    for (var i = 0; i < readable.length; i += _multiGetChunk) {
      final chunk = readable
          .sublist(i, (i + _multiGetChunk).clamp(0, readable.length))
          .map((it) => it.name)
          .toList();
      try {
        final resp = await client.multiGetSync(chunk, _opTimeout);
        for (final entry in resp.items) {
          _applyValue(entry.key, entry.value);
        }
      } catch (e) {
        lastError = e.toString();
      }
    }
    notifyListeners();
    return lastError;
  }

  // ---------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------

  Future<void> _initialFetch() async {
    final readable = items.where((i) => i.canRead(kSessionRole)).toList();
    for (var i = 0; i < readable.length; i += _multiGetChunk) {
      if (_disposed) return;
      final chunk = readable
          .sublist(i, (i + _multiGetChunk).clamp(0, readable.length))
          .map((it) => it.name)
          .toList();
      try {
        final resp = await client.multiGetSync(chunk, _opTimeout);
        for (final entry in resp.items) {
          _applyValue(entry.key, entry.value);
        }
      } catch (_) {
        // Best-effort seed; ignore failures.
      }
    }
    if (!_disposed) notifyListeners();
  }

  void _onMessage(StowMessage msg) {
    if (msg is Update) {
      final desc = client.getItemDescriptionById(msg.itemId);
      if (desc != null) {
        final decoded = decodeValue(desc.type, desc.constraints, msg.value);
        _applyValue(msg.itemId, decoded);
        notifyListeners();
      }
    }
  }

  void _applyValue(int id, Object? value) {
    final state = _states[id];
    if (state == null) return;
    state.lastValue = value;
    state.lastReadAt = DateTime.now();
  }

  @override
  void dispose() {
    _disposed = true;
    client.removeResponseCallback(_callback);
    // Best-effort unsubscribe from any items we subscribed to.
    for (final entry in _states.entries) {
      if (!entry.value.subscribed) continue;
      final desc = client.getItemDescriptionById(entry.key);
      if (desc != null) {
        // Fire-and-forget.
        unawaited(client.unsubscribe(desc.name).catchError((_) {}));
      }
    }
    super.dispose();
  }
}
