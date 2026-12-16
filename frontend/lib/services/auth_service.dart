import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/app_user.dart';

class AuthException implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  const AuthException(this.message, {this.statusCode, this.code});

  bool get isEmailNotVerified => code == 'EMAIL_NOT_VERIFIED';

  @override
  String toString() => message;
}

class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _attendanceBranchKey = 'attendance_branch_id';
  static const _installMarkerKey = 'secure_storage_install_marker';

  // iOS: token tetap bisa dibaca setelah perangkat di-unlock pertama kali
  // sejak reboot, sehingga sesi tidak hilang saat aplikasi dibuka ulang.
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  final Dio _dio = Dio(
    BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      headers: {'Content-Type': 'application/json'},
    ),
  );

  AppUser? _user;
  String? _accessToken;
  String? _refreshToken;
  int? _attendanceBranchId;
  bool _initialized = false;
  Completer<bool>? _refreshing;

  AppUser? get user => _user;
  String? get accessToken => _accessToken;
  int? get attendanceBranchId => _attendanceBranchId ?? _user?.branchId;
  bool get isLoggedIn => _user != null;
  bool get initialized => _initialized;

  Future<void> restoreSession() async {
    try {
      await _clearStaleSessionOnFreshInstall();
      _accessToken = await _storage.read(key: _accessKey);
      _refreshToken = await _storage.read(key: _refreshKey);
      _attendanceBranchId = int.tryParse(
        await _storage.read(key: _attendanceBranchKey) ?? '',
      );

      if (_refreshToken != null) {
        await refreshTokens();
      }
    } catch (_) {
      await _clear();
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  /// iOS menyimpan Keychain walau aplikasi dihapus, sehingga token bisa
  /// terbawa ke instalasi baru. SharedPreferences ikut terhapus saat
  /// uninstall, jadi penandanya dipakai untuk mendeteksi instalasi baru.
  Future<void> _clearStaleSessionOnFreshInstall() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_installMarkerKey) == true) return;

    await _storage.deleteAll();
    await prefs.setBool(_installMarkerKey, true);
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    // Sinyal seluler yang tidak stabil kadang menggagalkan percobaan pertama;
    // ulangi sekali untuk gangguan koneksi/timeout sebelum menyerah.
    for (var attempt = 0; ; attempt++) {
      try {
        final res = await _dio.post(
          '/auth/login',
          data: {'email': email, 'password': password},
        );

        // Cabang absensi dipilih saat mau absen, bukan saat login.
        await _applySession(res.data as Map<String, dynamic>);
        return;
      } on DioException catch (e) {
        if (attempt == 0 && _isTransient(e)) {
          await Future<void>.delayed(const Duration(milliseconds: 800));
          continue;
        }
        throw _toException(e);
      }
    }
  }

  bool _isTransient(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      default:
        return false;
    }
  }

  Future<void> register({
    required String fullName,
    required String email,
    required String password,
    String? phone,
  }) async {
    try {
      await _dio.post(
        '/auth/register',
        data: {
          'full_name': fullName,
          'email': email,
          'password': password,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
        },
      );
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  Future<void> verifyOtp({
    required String email,
    required String code,
  }) async {
    try {
      final res = await _dio.post(
        '/auth/verify',
        data: {'email': email, 'code': code},
      );

      // Cabang absensi dipilih saat mau absen, bukan saat login.
      await _applySession(res.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  Future<void> resendOtp(String email) async {
    try {
      await _dio.post('/auth/resend', data: {'email': email});
    } on DioException catch (e) {
      throw _toException(e);
    }
  }

  Future<void> setAttendanceBranchId(int branchId) async {
    _attendanceBranchId = branchId;
    await _storage.write(key: _attendanceBranchKey, value: branchId.toString());
    notifyListeners();
  }

  Future<void> logout() async {
    final token = _accessToken;

    if (token != null) {
      try {
        await _dio.post(
          '/auth/logout',
          options: Options(
            headers: {'Authorization': 'Bearer $token'},
            sendTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 5),
          ),
        );
      } catch (_) {}
    }

    await _clear();
  }

  Future<bool> refreshTokens() async {
    final pending = _refreshing;
    if (pending != null) return pending.future;

    final completer = Completer<bool>();
    _refreshing = completer;

    try {
      final refreshToken = _refreshToken;

      if (refreshToken == null) {
        completer.complete(false);
        return false;
      }

      final res = await _dio.post(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
      );

      await _applySession(
        res.data as Map<String, dynamic>,
        attendanceBranchId: _attendanceBranchId,
      );
      completer.complete(true);
      return true;
    } on DioException catch (e) {
      final status = e.response?.statusCode;

      if (status == 401 || status == 403) {
        await _clear();
      }

      completer.complete(false);
      return false;
    } catch (_) {
      completer.complete(false);
      return false;
    } finally {
      _refreshing = null;
    }
  }

  Future<void> _applySession(
    Map<String, dynamic> data, {
    int? attendanceBranchId,
  }) async {
    final access = data['access_token'] as String;
    final refresh = data['refresh_token'] as String;
    final user = AppUser.fromJson(data['user'] as Map<String, dynamic>);

    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);

    // Cabang absensi berlaku untuk Petugas dan Pengawas (keduanya boleh
    // berpindah cabang). Pilihan terakhir disimpan, jatuh ke cabang akun.
    _attendanceBranchId = attendanceBranchId ?? user.branchId;
    if (_attendanceBranchId != null) {
      await _storage.write(
        key: _attendanceBranchKey,
        value: _attendanceBranchId.toString(),
      );
    } else {
      await _storage.delete(key: _attendanceBranchKey);
    }

    _accessToken = access;
    _refreshToken = refresh;
    _user = user;

    notifyListeners();
  }

  Future<void> _clear() async {
    _accessToken = null;
    _refreshToken = null;
    _attendanceBranchId = null;
    _user = null;

    try {
      await _storage.delete(key: _accessKey);
      await _storage.delete(key: _refreshKey);
      await _storage.delete(key: _attendanceBranchKey);
    } catch (_) {}

    notifyListeners();
  }

  AuthException _toException(DioException e) {
    final data = e.response?.data;

    if (data is Map && data['error'] is Map) {
      final error = data['error'] as Map;
      final message = error['message'];

      if (message is String && message.isNotEmpty) {
        return AuthException(
          message,
          statusCode: e.response?.statusCode,
          code: error['code'] as String?,
        );
      }
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const AuthException(
          'Server tidak merespons. Periksa koneksi internet kamu, lalu coba lagi.',
        );
      case DioExceptionType.connectionError:
        return const AuthException(
          'Tidak bisa terhubung ke server. Periksa koneksi internet kamu.',
        );
      case DioExceptionType.badCertificate:
        return const AuthException(
          'Sertifikat server tidak dikenali. Periksa tanggal dan jam di HP kamu.',
        );
      default:
        return AuthException(
          'Terjadi kesalahan. Coba lagi.',
          statusCode: e.response?.statusCode,
        );
    }
  }
}
