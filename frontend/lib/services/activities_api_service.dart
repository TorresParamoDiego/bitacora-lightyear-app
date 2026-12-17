import 'account_cache.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/api_config.dart';
import '../models/activity_item.dart';
import '../models/notification_preferences.dart';
import '../models/recording_item.dart';
import 'notification_schedule_service.dart';
import 'reminder_notification_service.dart';
import 'reminder_schedule.dart';

class ActivitiesApiService {
  String get _base => ApiConfig.baseUrl.replaceFirst(RegExp(r'/$'), '');

  ReminderNotificationService get _reminders =>
      ReminderNotificationService.instance;

  NotificationScheduleService get _scheduleService =>
      NotificationScheduleService.instance;

  Map<String, String> get _headers {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    return {
      'Content-Type': 'application/json; charset=utf-8',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<RecordingPage> recordingPage({String? cursor}) async {
    final cache = AccountCache();
    if (!cache.active) throw StateError('Sesión cerrada');
    Future<List<Map<String, dynamic>>> fetch() async {
      final uri = Uri.parse('$_base/voice/recordings').replace(
        queryParameters: {
          'limit': '20',
          if (cursor == null) 'include_pending': 'true' else 'cursor': cursor,
        },
      );
      final watch = Stopwatch()..start();
      final response = await http
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200)
        throw Exception('No se pudo consultar el historial');
      final bytes = response.bodyBytes;
      final rows = bytes.length > 65536
          ? await compute(_decodePage, bytes)
          : _decodePage(bytes);
      if (kDebugMode)
        debugPrint(
          'Historial | ${rows.length} filas | ${bytes.length} bytes | ${watch.elapsedMilliseconds} ms',
        );
      return rows;
    }

    final rows = cursor == null
        ? await cache.refresh(notes: true, fetch: fetch)
        : await fetch();
    if (!cache.active) throw StateError('Sesión cerrada');
    return (
      notes: rows.map(RecordingItem.fromJson).toList(),
      next: rows.isEmpty ? null : rows.first['_next'] as String?,
    );
  }

  Future<({int activities, int notices})> previewRecordingDeletion(
    String id,
  ) async {
    final encoded = Uri.encodeComponent(id);
    final response = await http
        .get(
          Uri.parse('$_base/voice/recordings/$encoded/deletion-preview'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('No se pudieron consultar las cantidades.');
    }
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return (
      activities: body['activities'] as int,
      notices: body['notices'] as int,
    );
  }

  Future<bool> deleteRecording(
    String id, {
    ({int activities, int notices})? deleteAll,
  }) async {
    final encoded = Uri.encodeComponent(id);
    final url = Uri.parse('$_base/voice/recordings/$encoded').replace(
      queryParameters: deleteAll == null
          ? null
          : {
              'delete_activities': 'true',
              'expected_activities': deleteAll.activities.toString(),
              'expected_notices': deleteAll.notices.toString(),
            },
    );
    final cache = AccountCache();
    final response = await http
        .delete(url, headers: _headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 409 && deleteAll != null) {
      throw const RecordingDeletionConflict();
    }
    if (response.statusCode != 200 && response.statusCode != 202) {
      throw Exception('No se pudo confirmar el borrado.');
    }
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    await cache.deleteNote(
      id,
      body['deleted_item_ids'] as List,
      body['completed'] != true,
    );
    for (final id in (body['deleted_item_ids'] as List).whereType<String>()) {
      _reminders.cancelReminders(id);
    }
    return body['completed'] == true;
  }

  Future<String> updateRecordingTranscript(
    String recordingId,
    String transcript,
  ) async {
    final id = Uri.encodeComponent(recordingId);
    final cache = AccountCache();
    final response = await http
        .patch(
          Uri.parse('$_base/voice/recordings/$id/transcript'),
          headers: _headers,
          body: jsonEncode({'transcript': transcript}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('No se pudo confirmar la actualización.');
    }
    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    await cache.updateText(recordingId, body['transcript'] as String);
    return body['transcript'] as String;
  }

  Future<String> getRecordingAudioUrl(String recordingId) async {
    final encodedId = Uri.encodeComponent(recordingId);
    final response = await http
        .get(
          Uri.parse('$_base/voice/recordings/$encodedId/audio-url'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 20));
    final data = json.decode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200) {
      throw Exception(_detail(data, 'No fue posible abrir el audio.'));
    }
    final url = data is Map ? data['url'] : null;
    if (url is! String || url.isEmpty) {
      throw Exception('No se recibió un enlace para reproducir el audio.');
    }
    return url;
  }

  Future<List<ActivityItem>> getActivities({String? recordingId}) async {
    String url = '$_base/api/items';
    if (recordingId != null) {
      url += '?recording_id=${Uri.encodeQueryComponent(recordingId)}';
    }

    Future<List<Map<String, dynamic>>> fetch() async {
      final response = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200)
        throw Exception('No se pudieron consultar las actividades');
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      return (data['items'] as List).cast<Map<String, dynamic>>().toList();
    }

    final rows = recordingId == null
        ? await AccountCache().refresh(notes: false, fetch: fetch)
        : await fetch();
    final items = rows.map(ActivityItem.fromJson).toList();

    if (kIsWeb) {
      final defaults = await _scheduleService.loadTypeDefaults();
      final legacyOffsets = await _scheduleService.loadCustomOffsetsByItemIds(
        items
            .where((item) => item.notificationOffsets == null)
            .map((item) => item.id)
            .toList(),
      );
      _reminders.syncReminders(
        items,
        replaceAll: recordingId == null,
        defaults: defaults,
        customOffsetsByItemId: {
          ...legacyOffsets,
          for (final item in items)
            if (item.notificationOffsets != null)
              item.id: item.notificationOffsets!,
        },
      );
    }
    return items;
  }

  /// Crea una actividad y sincroniza sus offsets personalizados o default en BD y Web.
  Future<void> createItem(
    Map<String, dynamic> values, {
    List<int>? customOffsets,
  }) async {
    final singleItem = {
      'type': values['type'],
      'title': values['title'],
      'description': values['description'] ?? values['title'],
      'priority': values['priority'],
      'date': values['date'],
      'time': values['time'],
      'status': values['status'] ?? 'pending',
    };

    final payload = {
      'items': [singleItem],
    };

    final responseBody = await _send('POST', '/api/items', payload);

    String? createdId = values['id']?.toString();
    if ((createdId == null || createdId.isEmpty) && responseBody is Map) {
      final rawItems = responseBody['items'];
      if (rawItems is List && rawItems.isNotEmpty && rawItems.first is Map) {
        createdId = (rawItems.first as Map)['id']?.toString();
      } else if (responseBody['id'] != null) {
        createdId = responseBody['id']?.toString();
      }
    }

    if (createdId != null && createdId.isNotEmpty) {
      final createdItem = ActivityItem(
        id: createdId,
        type: (values['type'] ?? 'task').toString(),
        title: (values['title'] ?? '').toString(),
        description: values['description']?.toString(),
        priority: values['priority']?.toString(),
        itemDate: values['date']?.toString(),
        itemTime: values['time']?.toString(),
        status: (values['status'] ?? 'pending').toString(),
      );
      try {
        final defaults = await _scheduleService.loadTypeDefaults();
        await _scheduleService.syncItemSchedules(
          item: createdItem,
          defaults: defaults,
          customOffsets: customOffsets,
        );
        _reminders.scheduleReminders(
          createdItem,
          defaults: defaults,
          customOffsets: customOffsets,
        );
      } catch (e) {
        debugPrint('⚠️ No se pudo sincronizar programación inicial: $e');
      }
    } else if (customOffsets != null) {
      // Si el backend no devolvió el ID directamente, lo resuelve por coincidencia reciente.
      try {
        final latest = await getActivities();
        final match = latest.firstWhere(
          (it) =>
              it.title == values['title']?.toString() &&
              it.type == values['type']?.toString() &&
              it.itemDate == values['date']?.toString(),
          orElse: () => ActivityItem(
            id: '',
            type: (values['type'] ?? 'task').toString(),
            title: (values['title'] ?? '').toString(),
          ),
        );
        if (match.id.isNotEmpty) {
          final defaults = await _scheduleService.loadTypeDefaults();
          await _scheduleService.syncItemSchedules(
            item: match,
            defaults: defaults,
            customOffsets: customOffsets,
          );
          _reminders.scheduleReminders(
            match,
            defaults: defaults,
            customOffsets: customOffsets,
          );
        }
      } catch (e) {
        debugPrint('⚠️ No se pudo enlazar offsets al ítem recién creado: $e');
      }
    }
  }

  Future<void> updateStatus(ActivityItem item, String status) async {
    final payload = <String, dynamic>{
      'status': status,
      ...ReminderSchedule.notificationFlagsFor(
        itemDate: item.itemDate,
        itemTime: item.itemTime,
        status: status,
      ),
    };

    await _send('PUT', '/api/items/${Uri.encodeComponent(item.id)}', payload);
    final updatedItem = item.copyWith(status: status);

    try {
      final defaults = await _scheduleService.loadTypeDefaults();
      final existingOffsets = await _scheduleService.getOffsetsForItem(item.id);
      await _scheduleService.syncItemSchedules(
        item: updatedItem,
        defaults: defaults,
        customOffsets: existingOffsets,
      );
      if (ReminderSchedule.isClosedStatus(updatedItem.status)) {
        _reminders.cancelReminders(updatedItem.id);
      } else {
        _reminders.scheduleReminders(
          updatedItem,
          defaults: defaults,
          customOffsets: existingOffsets,
        );
      }
    } catch (e) {
      debugPrint('⚠️ Error sincronizando schedules tras cambio de estado: $e');
      _rescheduleOrCancel(updatedItem);
    }
  }

  Future<void> updateItem(
    ActivityItem item,
    Map<String, dynamic> values, {
    List<int>? customOffsets,
  }) async {
    final String? newDate = values['date']?.toString();
    final String? newTime = values['time']?.toString();
    final String newStatus = (values['status'] ?? 'pending').toString();

    final bool dateChanged = item.itemDate != newDate;
    final bool timeChanged = item.itemTime != newTime;
    final bool statusChanged = (item.status ?? 'pending') != newStatus;

    final payload = <String, dynamic>{
      'title': values['title'],
      'description': values['description'],
      'type': values['type'],
      'priority': values['priority'],
      'date': newDate,
      'time': newTime,
      'status': newStatus,
    };
    if (customOffsets != null) {
      payload['notification_offsets'] = customOffsets;
    }

    if (dateChanged || timeChanged || statusChanged) {
      payload.addAll(
        ReminderSchedule.notificationFlagsFor(
          itemDate: newDate,
          itemTime: newTime,
          status: newStatus,
        ),
      );
    }

    await _send('PUT', '/api/items/${Uri.encodeComponent(item.id)}', payload);

    final updatedItem = ActivityItem(
      id: item.id,
      type: (values['type'] ?? item.type).toString(),
      title: (values['title'] ?? item.title).toString(),
      description: values['description']?.toString(),
      priority: values['priority']?.toString(),
      itemDate: newDate,
      itemTime: newTime,
      status: newStatus,
      sourceExcerpt: item.sourceExcerpt,
    );

    try {
      final defaults = await _scheduleService.loadTypeDefaults();
      final effectiveOffsets =
          customOffsets ?? await _scheduleService.getOffsetsForItem(item.id);
      await _scheduleService.syncItemSchedules(
        item: updatedItem,
        defaults: defaults,
        customOffsets: effectiveOffsets,
      );
      if (ReminderSchedule.isClosedStatus(updatedItem.status)) {
        _reminders.cancelReminders(updatedItem.id);
      } else {
        _reminders.scheduleReminders(
          updatedItem,
          defaults: defaults,
          customOffsets: effectiveOffsets,
        );
      }
    } catch (e) {
      debugPrint('⚠️ Error sincronizando schedules al editar ítem: $e');
      _rescheduleOrCancel(updatedItem);
    }
  }

  Future<void> deleteItem(ActivityItem item) async {
    await _send('DELETE', '/api/items/${Uri.encodeComponent(item.id)}');
    await _scheduleService.deleteItemSchedules(item.id);
    _reminders.cancelReminders(item.id);
  }

  void _rescheduleOrCancel(ActivityItem item) {
    if (ReminderSchedule.isClosedStatus(item.status)) {
      _reminders.cancelReminders(item.id);
    } else {
      _reminders.scheduleReminders(item);
    }
  }

  Future<dynamic> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final uri = Uri.parse('$_base$path');
    final cache = AccountCache();
    late http.Response response;
    switch (method) {
      case 'POST':
        response = await http.post(
          uri,
          headers: _headers,
          body: json.encode(body),
        );
        break;
      case 'PATCH':
        response = await http.patch(
          uri,
          headers: _headers,
          body: json.encode(body),
        );
        break;
      case 'PUT':
        response = await http.put(
          uri,
          headers: _headers,
          body: json.encode(body),
        );
        break;
      case 'DELETE':
        response = await http.delete(uri, headers: _headers);
        break;
      default:
        throw Exception('Operación no soportada');
    }

    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = json.decode(utf8.decode(response.bodyBytes));
      } catch (_) {}
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_detail(data, 'No fue posible completar la operación'));
    }
    await cache.saved(
      data,
      removedId: method == 'DELETE'
          ? Uri.decodeComponent(path.split('/').last)
          : null,
    );
    return data;
  }

  String _detail(dynamic data, String fallback) =>
      data is Map && data['detail'] != null
      ? data['detail'].toString()
      : fallback;
}

class RecordingDeletionConflict implements Exception {
  const RecordingDeletionConflict();
}

typedef RecordingPage = ({List<RecordingItem> notes, String? next});

List<Map<String, dynamic>> _decodePage(List<int> bytes) {
  final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final rows = (data['recordings'] as List)
      .cast<Map<String, dynamic>>()
      .toList();
  if (rows.isNotEmpty) rows.first['_next'] = data['next_cursor'];
  return rows;
}
