// Copyright (C) 2026 Toit contributors.

import 'dart:convert';
import 'dart:io';

class AptusClient {
  String baseUrl = 'https://cerespanorama.aptustotal.se';
  final _httpClient = HttpClient();
  final _cookies = <Cookie>[];
  String _username = '';
  String _password = '';

  AptusClient() {
    _httpClient.userAgent =
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/146.0.0.0 Mobile Safari/537.36';
    _httpClient.autoUncompress = true;
  }

  String get password => _password;

  String get _portalBase => '$baseUrl/AptusPortal';

  /// Serialize cookies as a simple "name=value" list for caching.
  List<String> get cookiesForCache =>
      _cookies.map((c) => '${c.name}=${c.value}').toList();

  /// Restore cookies from cache (name=value format).
  void restoreCookies(List<String> cached) {
    _cookies.clear();
    for (final entry in cached) {
      final eq = entry.indexOf('=');
      if (eq <= 0) continue;
      _cookies.add(Cookie(entry.substring(0, eq), entry.substring(eq + 1)));
    }
  }

  void setCredentials(String username, String password) {
    _username = username;
    _password = password;
  }

  Future<HttpClientResponse> _followRedirects(
      HttpClientResponse response, Uri originalUri) async {
    var resp = response;
    var uri = originalUri;
    for (var i = 0; i < 10; i++) {
      if (resp.statusCode < 300 || resp.statusCode >= 400) break;
      final location = resp.headers.value('location');
      if (location == null) break;
      _storeCookies(resp);
      await _readBody(resp); // consume body
      uri = uri.resolve(location);
      final request = await _httpClient.getUrl(uri);
      request.followRedirects = false;
      _applyCookies(request);
      resp = await request.close();
    }
    _storeCookies(resp);
    return resp;
  }

  Future<HttpClientResponse> _get(String path,
      {Map<String, String>? headers}) async {
    final uri = Uri.parse('$_portalBase$path');
    final request = await _httpClient.getUrl(uri);
    request.followRedirects = false;
    _applyCookies(request);
    headers?.forEach((k, v) => request.headers.set(k, v));
    final response = await request.close();
    return _followRedirects(response, uri);
  }

  Future<HttpClientResponse> _post(String path,
      {Map<String, String>? formData}) async {
    final uri = Uri.parse('$_portalBase$path');
    final request = await _httpClient.postUrl(uri);
    request.followRedirects = false;
    _applyCookies(request);
    if (formData != null) {
      request.headers.contentType =
          ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      final body = formData.entries
          .map((e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
          .join('&');
      request.write(body);
    }
    final response = await request.close();
    return _followRedirects(response, uri);
  }

  void _applyCookies(HttpClientRequest request) {
    if (_cookies.isNotEmpty) {
      request.headers.set('Cookie',
          _cookies.map((c) => '${c.name}=${c.value}').join('; '));
    }
  }

  void _storeCookies(HttpClientResponse response) {
    final setCookieHeaders = response.headers[HttpHeaders.setCookieHeader];
    if (setCookieHeaders != null) {
      for (final header in setCookieHeaders) {
        try {
          final cookie = Cookie.fromSetCookieValue(header);
          _cookies.removeWhere((c) => c.name == cookie.name);
          _cookies.add(cookie);
        } catch (_) {}
      }
    }
  }

  Future<String> _readBody(HttpClientResponse response) async {
    return await response.transform(utf8.decoder).join();
  }

  /// Logs in to the Aptus portal. Returns true on success.
  Future<bool> login(String username, String password) async {
    try {
      _cookies.clear();
      _username = username;
      _password = password;

      // First GET the login page to get any anti-forgery tokens and session cookies.
      final loginPageResponse = await _get(
          '/Account/Login?ReturnUrl=%2fAptusPortal%2f');
      final loginPageBody = await _readBody(loginPageResponse);

      // Extract the __RequestVerificationToken.
      final tokenMatch = RegExp(
              r'name="__RequestVerificationToken"[^>]*value="([^"]*)"')
          .firstMatch(loginPageBody);

      // Extract the PasswordSalt.
      final saltMatch = RegExp(r'id="PasswordSalt"[^>]*value="([^"]*)"')
          .firstMatch(loginPageBody);
      final saltMatch2 = RegExp(r'name="PasswordSalt"[^>]*value="([^"]*)"')
          .firstMatch(loginPageBody);
      final salt = saltMatch?.group(1) ?? saltMatch2?.group(1) ?? '';

      // Encrypt the password: XOR each char with the salt (as int).
      final saltKey = int.tryParse(salt) ?? 0;
      final pwEnc = String.fromCharCodes(
          password.codeUnits.map((c) => c ^ saltKey));

      final formData = <String, String>{
        'DeviceType': 'PC',
        'DesktopSelected': 'true',
        'UserName': username,
        'Password': password,
        'PwEnc': pwEnc,
        'PasswordSalt': salt,
      };
      if (tokenMatch != null) {
        formData['__RequestVerificationToken'] = tokenMatch.group(1)!;
      }

      // POST the login form.
      final loginResponse = await _post(
          '/Account/Login?ReturnUrl=%2fAptusPortal%2f',
          formData: formData);
      await _readBody(loginResponse);

      // Check if we can access the Lock page.
      final lockResponse = await _get('/Lock');
      final lockBody = await _readBody(lockResponse);

      return lockBody.contains('lockCard') || lockBody.contains('UnlockEntranceDoor');
    } catch (e) {
      return false;
    }
  }

  /// Fetches the lock page HTML and extracts available doors.
  Future<List<Door>> getDoors() async {
    final response = await _get('/Lock');
    final body = await _readBody(response);

    final doors = <Door>[];

    // Parse doorman lock (apartment door).
    if (body.contains('id="doormanLock"')) {
      final nameMatch = RegExp(
              r'id="divCardText"[^>]*>(.*?)<p\s',
              dotAll: true)
          .firstMatch(body);
      final name = _cleanHtml(nameMatch?.group(1) ?? 'Apartment door');
      doors.add(Door(
        id: 'doorman',
        name: name,
        type: DoorType.doorman,
      ));
    }

    // Parse entrance doors.
    final entrancePattern = RegExp(
        r'id="entranceDoor_(\d+)"[^>]*>\s*<div[^>]*>(.*?)</div>',
        dotAll: true);
    for (final match in entrancePattern.allMatches(body)) {
      final id = match.group(1)!;
      final name = _cleanHtml(match.group(2) ?? 'Entrance $id');
      doors.add(Door(
        id: id,
        name: name,
        type: DoorType.entrance,
      ));
    }

    return doors;
  }

  /// Gets the doorman lock status.
  Future<DoorStatus> getDoormanStatus() async {
    await _get('/Lock/SetLockStatusTempData');
    final response = await _get('/LockAsync/DoormanLockStatus');
    final body = await _readBody(response);
    final json = jsonDecode(body) as Map<String, dynamic>;
    return DoorStatus(
      isLocked: json['IsClosedAndLocked'] as bool? ?? true,
      allowedToUnlock: json['AllowedToUnlock'] as bool? ?? false,
      statusText: json['StatusText'] as String? ?? 'Unknown',
      batteryLow: json['BatteryLevelLow'] as bool? ?? false,
    );
  }

  /// Makes an API call that returns JSON, retrying once after re-login
  /// if the session has expired (response is not JSON, e.g. an HTML redirect
  /// to the login page).
  Future<Map<String, dynamic>> _jsonCall(String path) async {
    Future<Map<String, dynamic>?> attempt() async {
      final response = await _get(path,
          headers: {'X-Requested-With': 'XMLHttpRequest'});
      final body = await _readBody(response);
      try {
        return jsonDecode(body) as Map<String, dynamic>;
      } catch (_) {
        return null;
      }
    }

    var result = await attempt();
    if (result != null) return result;

    // Session likely expired: try to re-authenticate and retry.
    if (_username.isNotEmpty && _password.isNotEmpty) {
      final ok = await login(_username, _password);
      if (ok) {
        result = await attempt();
        if (result != null) return result;
      }
    }
    throw Exception('Request failed: $path');
  }

  /// Unlocks an entrance door by its ID.
  Future<String> unlockEntranceDoor(String doorId) async {
    final json = await _jsonCall('/Lock/UnlockEntryDoor/$doorId');
    return json['StatusText'] as String? ?? 'Unknown';
  }

  /// Unlocks the doorman lock (apartment door) with a code.
  Future<String> unlockDoormanLock(String code) async {
    final json = await _jsonCall(
        '/Lock/UnlockDoormanLock?code=${Uri.encodeQueryComponent(code)}');
    return json['StatusText'] as String? ?? 'Unknown';
  }

  /// Locks the doorman lock (apartment door).
  Future<String> lockDoormanLock() async {
    final json = await _jsonCall('/Lock/LockDoormanLock');
    return json['StatusText'] as String? ?? 'Unknown';
  }

  String _cleanHtml(String html) {
    return html
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#248;', 'ø')
        .replaceAll('&#216;', 'Ø')
        .replaceAll('&#198;', 'Æ')
        .replaceAll('&amp;', '&')
        .trim();
  }
}

enum DoorType { doorman, entrance }

class Door {
  final String id;
  final String name;
  final DoorType type;

  Door({required this.id, required this.name, required this.type});

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.name,
      };

  factory Door.fromMap(Map<String, dynamic> m) => Door(
        id: m['id'] as String,
        name: m['name'] as String,
        type: DoorType.values.firstWhere((t) => t.name == m['type'],
            orElse: () => DoorType.entrance),
      );

  static String listToJson(List<Door> doors) =>
      jsonEncode(doors.map((d) => d.toMap()).toList());

  static List<Door> listFromJson(String json) {
    final list = jsonDecode(json) as List;
    return list
        .map((e) => Door.fromMap(e as Map<String, dynamic>))
        .toList();
  }
}

class DoorStatus {
  final bool isLocked;
  final bool allowedToUnlock;
  final String statusText;
  final bool batteryLow;

  DoorStatus({
    required this.isLocked,
    required this.allowedToUnlock,
    required this.statusText,
    required this.batteryLow,
  });
}
