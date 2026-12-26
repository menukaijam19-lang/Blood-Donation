import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'push.dart';

/// Server address. Set at build time:
///   flutter build apk --dart-define=API_URL=https://your-server
const String apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8080',
);

/// Download website (update check + share links) and this build's version. Set by deploy/publish.sh.
const String siteUrl = String.fromEnvironment(
  'SITE_URL',
  defaultValue: 'https://bloodbank-app.bloodbanknepal.workers.dev',
);
const String appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.7.1',
);

/// True if version [a] is newer than [b] ('1.2.0' > '1.1.9').
bool isNewer(String a, String b) {
  List<int> p(String v) =>
      v.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final m = i < x.length ? x[i] : 0, n = i < y.length ? y[i] : 0;
    if (m != n) return m > n;
  }
  return false;
}

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  ApiException(this.message, [this.status = 0, this.code]);
  final String message;
  final int status;
  final String? code;
  @override
  String toString() => message;
}

/// Holds the logged-in user and talks to the Blood Bank API.
class Session extends ChangeNotifier {
  Session._();
  static final Session I = Session._();

  String? _token;
  Json? user;
  Json? meta;
  bool ready = false;
  SharedPreferences? _prefs;

  /// Blood group of my donor profile (null if I am not a donor). Kept fresh by screens that load /api/me.
  String? myGroup;

  bool get loggedIn => _token != null && user != null;
  bool get isAdmin => user?['role'] == 'admin';

  /// 'patient', 'donor' or 'both'. Null until the user chooses (staff see everything).
  String? get mode => user?['mode'] as String?;
  String get viewMode => isAdmin ? 'both' : (mode ?? 'both');
  bool get findsBlood => viewMode != 'donor';
  bool get donates => viewMode != 'patient';

  Future<void> setMode(String m) async {
    final res = await put('/api/me/mode', {'mode': m}) as Json;
    await setUser(res['user'] as Json);
  }

  List<String> get groups =>
      (meta?['groups'] as List?)?.cast<String>() ??
      const ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
  List<String> compatibleFor(String g) =>
      ((meta?['compatible'] as Map?)?[g] as List?)?.cast<String>() ?? [g];
  List<String> canGiveTo(String g) =>
      ((meta?['can_give_to'] as Map?)?[g] as List?)?.cast<String>() ?? [g];

  // ---- Saved copies of screens, so they open instantly and work offline ----
  dynamic cached(String key) {
    final v = _prefs?.getString('cache:$key');
    if (v == null) return null;
    try {
      return jsonDecode(v);
    } catch (_) {
      return null;
    }
  }

  void saveCache(String key, Object? value) {
    try {
      _prefs?.setString('cache:$key', jsonEncode(value));
    } catch (_) {}
  }

  Json? latest;

  /// Newer version on the download website, or null.
  Future<String?> checkUpdate() async {
    try {
      final res = await http
          .get(Uri.parse('$siteUrl/downloads/version.json'))
          .timeout(const Duration(seconds: 10));
      final info = jsonDecode(res.body) as Map;
      latest = info.cast<String, dynamic>();
      final v = info['version']?.toString();
      return v != null && isNewer(v, appVersion) ? v : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    _prefs = p;
    _token = p.getString('token');
    final m = p.getString('cache:meta');
    if (m != null) meta = jsonDecode(m) as Json;
    final u = p.getString('user');
    if (u != null) user = jsonDecode(u) as Json;
    try {
      if (meta == null) {
        meta = await get('/api/meta') as Json;
        saveCache('meta', meta);
      } else {
        get('/api/meta').then((v) {
          meta = v as Json;
          saveCache('meta', v);
        }).ignore();
      }
      if (_token != null) {
        // Open the app straight away with the saved login; refresh it in the background.
        if (user != null) {
          ready = true;
          notifyListeners();
        }
        final me = await get('/api/me') as Json;
        user = me['user'] as Json;
        myGroup = (me['donor'] as Map?)?['blood_group'] as String?;
        saveCache('profile', me);
        await p.setString('user', jsonEncode(user));
      }
    } on ApiException catch (e) {
      if (e.status == 401) await logout(notify: false);
    } catch (_) {
      // Offline: keep cached session; screens show their own errors.
    }
    ready = true;
    notifyListeners();
    if (loggedIn) unawaited(Push.I.register());
  }

  Future<void> _saveAuth(Json res) async {
    _token = res['token'] as String;
    user = res['user'] as Json;
    final p = await SharedPreferences.getInstance();
    await p.setString('token', _token!);
    await p.setString('user', jsonEncode(user));
    meta ??= await get('/api/meta') as Json;
    try {
      final me = await get('/api/me') as Json;
      myGroup = (me['donor'] as Map?)?['blood_group'] as String?;
    } catch (_) {}
    notifyListeners();
    unawaited(Push.I.register());
  }

  /// Logs in with a Google ID token. Returns the sign-up info for a new user
  /// (who must complete their profile), or null when already logged in.
  Future<Json?> googleLogin(String idToken) async {
    final res = await post('/api/auth/google', {'id_token': idToken}) as Json;
    if (res['new_user'] == true) return res;
    await _saveAuth(res);
    return null;
  }

  Future<void> completeGoogle(
    String signupToken,
    String name,
    String phone,
    String address,
  ) async => _saveAuth(
    await post('/api/auth/google/complete', {
      'signup_token': signupToken,
      'full_name': name,
      'phone': phone,
      'address': address,
    }) as Json,
  );

  Future<void> setUser(Json u) async {
    user = u;
    final p = await SharedPreferences.getInstance();
    await p.setString('user', jsonEncode(user));
    notifyListeners();
  }

  Future<void> logout({bool notify = true}) async {
    await Push.I.unregister();
    _token = null;
    user = null;
    final p = await SharedPreferences.getInstance();
    await p.remove('token');
    await p.remove('user');
    myGroup = null;
    // Saved screens belong to this user: remove them.
    for (final k
        in p
            .getKeys()
            .where((k) => k.startsWith('cache:') && k != 'cache:meta')
            .toList()) {
      await p.remove(k);
    }
    if (notify) notifyListeners();
  }

  // ---- HTTP ----
  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) =>
      _send('POST', path, body: body ?? {});
  Future<dynamic> put(String path, Object body) =>
      _send('PUT', path, body: body);
  Future<dynamic> patch(String path, Object body) =>
      _send('PATCH', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    final q = query == null
        ? null
        : (Map.of(query)..removeWhere((k, v) => v.isEmpty));
    final uri = Uri.parse(apiUrl + path)
        .replace(queryParameters: (q == null || q.isEmpty) ? null : q);
    final req = http.Request(method, uri)
      ..headers['Accept'] = 'application/json'
      ..headers['Content-Type'] = 'application/json';
    if (_token != null) req.headers['Authorization'] = 'Bearer $_token';
    if (body != null) req.body = jsonEncode(body);
    late http.Response res;
    try {
      res = await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 20)),
      );
    } on TimeoutException {
      throw ApiException(
        'The server is taking too long. Check your internet and try again.',
      );
    } on SocketException {
      throw ApiException('No internet connection. Connect and try again.');
    } on http.ClientException {
      throw ApiException('Could not reach the server. Try again in a moment.');
    }
    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      data = null;
    }
    if (res.statusCode == 401 &&
        _token != null &&
        !path.startsWith('/api/auth')) {
      await logout();
      throw ApiException('Your session ended. Please log in again.', 401);
    }
    if (res.statusCode >= 400) {
      throw ApiException(
        data is Map && data['error'] != null
            ? data['error'] as String
            : 'Something went wrong (${res.statusCode})',
        res.statusCode,
        data is Map ? data['code'] as String? : null,
      );
    }
    return data;
  }
}
