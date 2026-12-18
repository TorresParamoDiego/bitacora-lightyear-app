import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/api_config.dart';
import '../models/monthly_usage.dart';

class UsageSessionError implements Exception {}

class UsageApiService {
  final _client = http.Client();
  final _auth = Supabase.instance.client.auth;
  Future<MonthlyUsage> fetch(DateTime? month, String? owner) async {
    final session = _auth.currentSession;
    if (session == null || session.user.id != owner) throw UsageSessionError();
    final base = ApiConfig.baseUrl.replaceFirst(RegExp(r'/$'), '');
    final url = Uri.parse('$base/api/usage').replace(
      queryParameters: month == null ? null : {'month': monthKey(month)},
    );
    final response = await _client
        .get(url, headers: {'Authorization': 'Bearer ${session.accessToken}'})
        .timeout(const Duration(seconds: 35));
    if (_auth.currentUser?.id != owner ||
        response.statusCode == 401 ||
        response.statusCode == 403)
      throw UsageSessionError();
    if (response.statusCode != 200) throw const FormatException();
    return MonthlyUsage.parse(
      jsonDecode(utf8.decode(response.bodyBytes)),
      requested: month,
    );
  }

  void close() => _client.close();
}
