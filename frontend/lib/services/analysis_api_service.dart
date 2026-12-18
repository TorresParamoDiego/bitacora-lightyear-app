import 'account_cache.dart';

import 'dart:convert';
import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/api_config.dart';
import '../models/activity_item.dart';
import '../models/extracted_item.dart';
import '../models/activity_series.dart';
import 'audio_upload_helper.dart';

class AnalysisApiException implements Exception {
  const AnalysisApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AnalysisLimit extends AnalysisApiException {
  const AnalysisLimit(super.message, this.storage);
  final bool storage;
}

class AnalysisApiService {
  AnalysisApiService({String? baseUrl, http.Client? client})
    : baseUrl = baseUrl ?? ApiConfig.baseUrl,
      _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  String get _cleanBaseUrl => baseUrl.replaceFirst(RegExp(r'/$'), '');

  // Propiedad helper para construir los encabezados con Bearer token
  Map<String, String> get _headers {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<({List<ExtractedItem> items, List<ActivitySeries> series})>
  analyzeTranscription(String text, {String? referenceDate}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty)
      return (items: <ExtractedItem>[], series: <ActivitySeries>[]);

    final uri = Uri.parse('$_cleanBaseUrl/api/analysis');
    final payload = jsonEncode({
      'text': trimmed,
      'group_series': true,
      if (referenceDate != null && referenceDate.isNotEmpty)
        'reference_date': referenceDate,
    });

    try {
      final response = await _client
          .post(uri, headers: _headers, body: payload)
          .timeout(const Duration(seconds: 45));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> &&
            decoded['items'] is List &&
            decoded['series'] is List) {
          final items = (decoded['items'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ExtractedItem.fromJson)
              .toList();
          final series = (decoded['series'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ActivitySeries.fromJson)
              .toList();
          return (items: items, series: series);
        }
        throw const AnalysisApiException(
          'No pudimos leer la revisión del análisis.',
        );
      }

      final errorBody = _parseError(utf8.decode(response.bodyBytes));
      if (response.statusCode == 429 && errorBody != null) {
        throw AnalysisLimit(
          errorBody,
          response.headers['x-lightyear-limit'] == 'storage',
        );
      }
      throw AnalysisApiException(
        errorBody ?? 'Error al analizar (${response.statusCode}).',
      );
    } on AnalysisApiException {
      // Evita prefijos duplicados como "Error en análisis: AnalysisApiException: ...".
      rethrow;
    } on TimeoutException {
      throw const AnalysisApiException(
        'El análisis tardó demasiado. Inténtalo de nuevo.',
      );
    } catch (error) {
      throw AnalysisApiException('Error en análisis: $error');
    }
  }

  Future<({int count, List<ActivityItem> items})> saveConfirmedItems(
    List<ExtractedItem> items, {
    List<ActivitySeries> series = const [],
    String? audioPath,
    int? durationSeconds,
    String? writtenNote,
    String? userId,
    String? recordingId,
    String? transcript, // Agrega este parámetro
    bool simulateError = false,
    Map<int, List<int>> customOffsetsByIndex = const {},
  }) async {
    final cache = AccountCache();
    final path = audioPath;
    final hasAudio = path != null && path.isNotEmpty;
    final text = writtenNote?.trim();
    final hasText = text != null && text.isNotEmpty;
    if (items.isEmpty && series.isEmpty && !hasAudio && !hasText) {
      return (count: 0, items: <ActivityItem>[]);
    }
    final suffix = hasAudio
        ? '/with-audio'
        : hasText
        ? '/with-text'
        : '';
    final uri = Uri.parse('$_cleanBaseUrl/api/items$suffix');

    final payload = jsonEncode({
      'items': items.map((i) => i.toJson()).toList(),
      if (hasText && !hasAudio) 'text': text,
      if (series.isNotEmpty) 'series': series.map((s) => s.toJson()).toList(),
      if (userId != null) 'user_id': userId,
      if (recordingId != null) 'recording_id': recordingId,
      if (transcript != null)
        'transcript': transcript, // Envía la transcripción
      'simulate_error': simulateError,
      if (customOffsetsByIndex.isNotEmpty)
        'custom_offsets_by_index': customOffsetsByIndex.map(
          (index, offsets) => MapEntry(index.toString(), offsets),
        ),
    });

    try {
      late final http.Response response;

      if (hasAudio) {
        final request = http.MultipartRequest('POST', uri)
          ..fields['items'] = payload
          ..files.add(
            await createMultipartFileFromAudio(
              'audio',
              path,
              defaultFileName: 'audio.aac',
            ),
          );

        if (durationSeconds != null && durationSeconds > 0) {
          request.fields['duration_seconds'] = durationSeconds.toString();
        }

        // Adjuntar token al MultipartRequest
        final token = Supabase.instance.client.auth.currentSession?.accessToken;
        if (token != null) {
          request.headers['Authorization'] = 'Bearer $token';
        }

        final streamed = await _client
            .send(request)
            .timeout(const Duration(seconds: 60));
        response = await http.Response.fromStream(streamed);
      } else {
        response = await _client
            .post(uri, headers: _headers, body: payload)
            .timeout(const Duration(seconds: 30));
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['items'] is List) {
          await cache.saved(decoded, newNote: hasText || hasAudio);
          final saved = (decoded['items'] as List)
              .whereType<Map<String, dynamic>>()
              .map(ActivityItem.fromJson)
              .toList();
          return (count: saved.length, items: saved);
        }
        throw const AnalysisApiException('Respuesta de guardado inválida.');
      }

      final errorBody = _parseError(utf8.decode(response.bodyBytes));
      if (response.statusCode == 429 && errorBody != null) {
        throw AnalysisLimit(
          errorBody,
          response.headers['x-lightyear-limit'] == 'storage',
        );
      }
      throw AnalysisApiException(
        errorBody ?? 'Error al guardar elementos (${response.statusCode}).',
      );
    } on AnalysisApiException {
      rethrow;
    } catch (error) {
      throw AnalysisApiException('Error al guardar elementos: $error');
    }
  }

  String? _parseError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return (decoded['detail'] ?? decoded['message'] ?? decoded['mensaje'])
            ?.toString();
      }
    } catch (_) {}
    return null;
  }

  void close() => _client.close();
}
