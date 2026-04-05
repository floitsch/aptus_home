// Copyright (C) 2026 Toit contributors.

import 'package:flutter/material.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'aptus_client.dart';
import 'login_page.dart';
import 'door_page.dart';

void main() {
  runApp(const AptusApp());
}

class AptusApp extends StatelessWidget {
  const AptusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aptus Door',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blueGrey,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final _client = AptusClient();
  final _quickActions = const QuickActions();
  bool _loading = true;
  bool _loggedIn = false;
  List<Door> _cachedDoors = const [];
  String? _pendingShortcutAction;

  @override
  void initState() {
    super.initState();
    _initQuickActions();
    _tryRestoreSession();
  }

  void _initQuickActions() {
    _quickActions.initialize((shortcutType) {
      // Called when the app is opened via a shortcut (either cold or warm).
      if (!mounted) {
        _pendingShortcutAction = shortcutType;
        return;
      }
      if (_loggedIn) {
        _handleShortcut(shortcutType);
      } else {
        _pendingShortcutAction = shortcutType;
      }
    });
  }

  Future<void> _refreshShortcuts(List<Door> doors) async {
    // Android only shows the first few shortcuts in the long-press menu.
    final items = doors.take(4).map((door) {
      return ShortcutItem(
        type: 'door_${door.type.name}_${door.id}',
        localizedTitle: _shortLabel(door),
        icon: 'ic_launcher',
      );
    }).toList();
    await _quickActions.setShortcutItems(items);
  }

  String _shortLabel(Door door) {
    // Keep shortcut titles short — Android truncates after ~25 chars.
    final raw = door.name.replaceAll('\n', ' ').trim();
    if (raw.length <= 25) return raw;
    return '${raw.substring(0, 22)}...';
  }

  Future<void> _handleShortcut(String shortcutType) async {
    if (!shortcutType.startsWith('door_')) return;
    final rest = shortcutType.substring('door_'.length);
    final underscore = rest.indexOf('_');
    if (underscore < 0) return;
    final typeName = rest.substring(0, underscore);
    final doorId = rest.substring(underscore + 1);

    Door? door;
    for (final d in _cachedDoors) {
      if (d.type.name == typeName && d.id == doorId) {
        door = d;
        break;
      }
    }
    if (door == null) return;

    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text('Unlocking ${door.name}…'),
        duration: const Duration(seconds: 2),
      ),
    );
    try {
      final String result;
      if (door.type == DoorType.doorman) {
        result = await _client.unlockDoormanLock(_client.password);
      } else {
        result = await _client.unlockEntranceDoor(door.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result),
          backgroundColor: Colors.green.shade700,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _tryRestoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final baseUrl = prefs.getString('baseUrl');
    final username = prefs.getString('username');
    final password = prefs.getString('password');
    final cookies = prefs.getStringList('cookies');
    final doorsJson = prefs.getString('doors');

    if (baseUrl == null || username == null || password == null) {
      setState(() => _loading = false);
      return;
    }

    _client.baseUrl = baseUrl;
    _client.setCredentials(username, password);
    if (cookies != null) {
      _client.restoreCookies(cookies);
    }
    if (doorsJson != null) {
      _cachedDoors = Door.listFromJson(doorsJson);
      await _refreshShortcuts(_cachedDoors);
    }

    setState(() {
      _loggedIn = true;
      _loading = false;
    });

    // If the app was launched via a shortcut before we were ready, handle it now.
    final pending = _pendingShortcutAction;
    if (pending != null) {
      _pendingShortcutAction = null;
      // Let the first frame render before showing the snackbar.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _handleShortcut(pending);
      });
    }
  }

  Future<void> _onLogin(String baseUrl, String username, String password) async {
    _client.baseUrl = baseUrl;
    final ok = await _client.login(username, password);
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Login failed')),
        );
      }
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('baseUrl', baseUrl);
    await prefs.setString('username', username);
    await prefs.setString('password', password);
    await prefs.setStringList('cookies', _client.cookiesForCache);

    setState(() => _loggedIn = true);
  }

  void _onLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('password');
    await prefs.remove('cookies');
    await prefs.remove('doors');
    await _quickActions.clearShortcutItems();
    setState(() {
      _loggedIn = false;
      _cachedDoors = const [];
    });
  }

  Future<void> _onDoorsLoaded(List<Door> doors) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('doors', Door.listToJson(doors));
    await prefs.setStringList('cookies', _client.cookiesForCache);
    _cachedDoors = doors;
    await _refreshShortcuts(doors);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loggedIn) {
      return DoorPage(
        client: _client,
        onLogout: _onLogout,
        initialDoors: _cachedDoors,
        onDoorsLoaded: _onDoorsLoaded,
      );
    }
    return LoginPage(onLogin: _onLogin);
  }
}
