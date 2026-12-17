import 'account_cache.dart';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_session.dart';
import 'reminder_notification_service.dart';

class AuthService {
  final SupabaseClient _supabase = Supabase.instance.client;

  // Firebase Messaging sólo está inicializado en Android; en Web se omite
  // para no bloquear el arranque de la app.
  bool get _pushEnabled => ReminderNotificationService.instance.isPushEnabled;

  User? get currentUser => _supabase.auth.currentUser;
  Session? get currentSession => _supabase.auth.currentSession;
  Stream<AuthState> get authStateChanges => _supabase.auth.onAuthStateChange;

  // Todas las instancias de AuthService comparten el registro de esta instalación.
  static Future<void> _pushQueue = Future.value();
  static (String, String)? _registered;
  static bool _signingOut = false;

  Future<void> registerFcmToken() {
    final uid = currentUser?.id;
    if (uid == null || !_pushEnabled || _signingOut) return Future.value();

    return _pushQueue = _pushQueue.then((_) async {
      if (_signingOut || currentUser?.id != uid) return;
      try {
        // Leer al ejecutar evita que un refresco anterior sustituya al más reciente.
        final token = await FirebaseMessaging.instance.getToken();
        if (token == null ||
            token.isEmpty ||
            _signingOut ||
            currentUser?.id != uid)
          return;
        if (_registered == (uid, token)) {
          if (kDebugMode) debugPrint('FCM | registro ya confirmado');
          return;
        }
        await _supabase.rpc(
          'register_fcm_token',
          params: {
            'p_fcm_token': token,
            'p_device_type': defaultTargetPlatform.name.toLowerCase(),
          },
        );
        _registered = (uid, token);
        debugPrint('FCM | registro confirmado');
      } catch (_) {
        _registered = null;
        debugPrint('FCM | registro pendiente de confirmar');
      }
    });
  }

  Future<void> removeFcmToken() {
    final uid = currentUser?.id;
    if (!_pushEnabled || uid == null) return Future.value();
    return _pushQueue = _pushQueue.then((_) async {
      final previous = _registered;
      _registered = null;
      if (currentUser?.id != uid) return;
      try {
        final tokens = <String>{
          if (previous != null && previous.$1 == uid) previous.$2,
        };
        try {
          final current = await FirebaseMessaging.instance.getToken();
          if (current != null && current.isNotEmpty) tokens.add(current);
        } catch (_) {
          if (tokens.isEmpty) rethrow;
        }
        for (final token in tokens) {
          if (currentUser?.id != uid) return;
          await _supabase
              .from('user_fcm_tokens')
              .delete()
              .eq('fcm_token', token);
        }
      } catch (_) {
        debugPrint('FCM | no se pudo confirmar la desvinculación');
      }
    });
  }

  // Inicio de Sesión
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _supabase.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    if (response.session != null) {
      await registerFcmToken();
    }
    return response;
  }

  // Registro con inicio automático
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final response = await _supabase.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'full_name': fullName.trim()},
    );

    // Como confirm_email está desactivado, Supabase inicia sesión inmediatamente
    if (response.session != null) {
      await registerFcmToken();
    }
    return response;
  }

  // Cierre de Sesión Manual
  Future<void> signOut() async {
    _signingOut = true;
    try {
      // 1. Borrar el token FCM del dispositivo actual para no recibir notificaciones ajenas
      await removeFcmToken();

      // 2. Cancelar recordatorios locales pendientes del usuario
      ReminderNotificationService.instance.cancelAll();

      // 3. Cerrar sesión en Supabase
      final cache = AccountCache();
      await _supabase.auth.signOut();
      await cache.clear();

      // 4. Limpiar la sesión local
      AuthSession.clear();
    } catch (e) {
      throw Exception('Error al cerrar sesión: $e');
    } finally {
      _signingOut = false;
    }
  }
}
