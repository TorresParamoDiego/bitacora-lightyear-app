import 'dart:convert';

typedef Rows = List<Map<String, dynamic>>;

// Serialize disk operations only. A network request must never block a local read.
class SnapshotStore {
  SnapshotStore(this.readString, this.writeString, this.remove);
  final Future<String?> Function(String) readString;
  final Future<void> Function(String, String) writeString;
  final Future<void> Function(String) remove;
  Future<void> _tail = Future.value();
  final _versions = <String, int>{};
  final _requests = <String, Future<Rows>>{};

  Future<T?> _disk<T>(Future<T> Function() operation) {
    final result = _tail.then<T?>((_) async {
      try {
        return await operation();
      } catch (_) {
        return null;
      }
    });
    _tail = result.then<void>((_) {});
    return result;
  }

  Future<Rows?> _read(String key) async {
    final raw = await readString(key);
    if (raw == null) return null;
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>().toList();
  }

  Future<Rows?> read(String key) => _disk<Rows?>(() => _read(key));

  Future<Rows> refresh(String key, Future<Rows> Function() fetch) {
    final version = _versions[key] ?? 0;
    final id = '$key:$version';
    return _requests.putIfAbsent(
      id,
      () => Future.sync(fetch)
          .then((rows) async {
            await _disk(() async {
              if (version == (_versions[key] ?? 0)) {
                await writeString(key, jsonEncode(rows));
              }
            });
            if (version != (_versions[key] ?? 0)) {
              throw StateError('Consulta anterior a una modificación');
            }
            return rows;
          })
          .whenComplete(() {
            _requests.remove(id);
          }),
    );
  }

  void invalidateRequests(String key) {
    _versions[key] = (_versions[key] ?? 0) + 1;
  }

  Future<void> change(String key, [void Function(Rows)? edit]) async {
    invalidateRequests(key);
    await _disk(() async {
      if (edit == null) return remove(key);
      try {
        final rows = await _read(key);
        if (rows == null) return;
        edit(rows);
        await writeString(key, jsonEncode(rows));
      } catch (_) {
        await remove(key);
      }
    });
  }
}
