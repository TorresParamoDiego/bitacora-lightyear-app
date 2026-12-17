import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/activity_item.dart';
import '../models/recording_item.dart';
import 'snapshot_store.dart';

class AccountCache {
  // Solo son contadores de cambios, nunca contienen datos de la cuenta.
  static int _agendaRevision = 0;
  static int _notesRevision = 0;
  static int get agendaRevision => _agendaRevision;
  static int get notesRevision => _notesRevision;

  static final _prefs = SharedPreferencesAsync();
  static final _store = SnapshotStore(
    (key) => _prefs.getString(key),
    (key, value) => _prefs.setString(key, value),
    (key) => _prefs.remove(key),
  );
  final String? _uid = Supabase.instance.client.auth.currentUser?.id;
  bool get active =>
      _uid != null && _uid == Supabase.instance.client.auth.currentUser?.id;
  String get _items => 'lightyear.v1.$_uid.items';
  String get _notes => 'lightyear.v1.$_uid.notes';

  Future<List<T>?> _cached<T>(
    String key,
    T Function(Map<String, dynamic>) parse,
  ) async {
    if (!active) return null;
    final rows = await _store.read(key);
    if (!active) return null;
    try {
      return rows?.map(parse).toList();
    } catch (_) {
      return null;
    }
  }

  Future<List<ActivityItem>?> activities() =>
      _cached(_items, ActivityItem.fromJson);
  Future<List<RecordingItem>?> notes() =>
      _cached(_notes, RecordingItem.fromJson);

  Future<Rows> refresh({
    required bool notes,
    required Future<Rows> Function() fetch,
  }) async {
    if (!active) throw StateError('Sesión cerrada');
    final rows = await _store.refresh(notes ? _notes : _items, fetch);
    if (!active) throw StateError('Sesión cerrada');
    return rows;
  }

  String get _preferences => 'lightyear.v1.$_uid.preferences';

  Future<Map<String, dynamic>?> preferences() async {
    if (!active) return null;
    final rows = await _store.read(_preferences);
    return active && rows != null && rows.length == 1 ? rows.single : null;
  }

  Future<Map<String, dynamic>> refreshPreferences(
    Future<Map<String, dynamic>> Function() fetch,
  ) async {
    if (!active) throw StateError('Sesión cerrada');
    final rows = await _store.refresh(
      _preferences,
      () async => [await fetch()],
    );
    if (!active) throw StateError('Sesión cerrada');
    return rows.single;
  }

  Future<void> updatePreference(String type, List<int> offsets) async {
    if (!active) return;
    _agendaRevision++;
    await _store.change(_preferences, (rows) {
      rows.single[type] = offsets;
    });
  }

  Future<void> clear() async {
    if (_uid == null) return;
    _agendaRevision++;
    _notesRevision++;
    await Future.wait([
      _store.change(_items),
      _store.change(_notes),
      _store.change(_preferences),
    ]);
  }

  Future<void> updateText(String id, String text) async {
    if (!active) return;
    _notesRevision++;
    _agendaRevision++;
    await _store.change(_notes, (rows) {
      for (final row in rows) {
        if (row['id'] == id) row['transcript'] = text;
      }
    });
  }

  Future<void> deleteNote(String id, List deleted, bool pending) async {
    if (!active) return;
    _agendaRevision++;
    _notesRevision++;
    final ids = deleted.toSet();
    await Future.wait([
      _store.change(_notes, (rows) {
        rows.removeWhere((r) => r['id'] == id);
        if (pending) rows.insert(0, {'id': id, 'deletion_pending': true});
      }),
      _store.change(_items, (rows) {
        rows.removeWhere((r) => ids.contains(r['id']));
        for (final row in rows) {
          if (row['recording_id'] == id) row['recording_id'] = null;
        }
      }),
    ]);
  }

  Future<void> saved(
    dynamic response, {
    String? removedId,
    bool newNote = false,
  }) async {
    if (!active) return;
    _agendaRevision++;
    if (newNote) {
      _notesRevision++;
      _store.invalidateRequests(_notes);
    }
    final incoming = response is Map
        ? response['items'] ?? [response['item']]
        : [];
    if (removedId == null &&
        (incoming is! List ||
            incoming.any((r) => r is! Map || r['id'] == null))) {
      await _store.change(_items);
      return;
    }
    await _store.change(_items, (rows) {
      if (removedId != null) {
        rows.removeWhere((row) => row['id'] == removedId);
        return;
      }
      final updates = {
        for (final row in incoming as List)
          row['id']: Map<String, dynamic>.from(row),
      };
      for (final row in rows) {
        final updated = updates.remove(row['id']);
        if (updated != null) row.addAll(updated);
      }
      rows.insertAll(0, updates.values);
    });
  }
}
