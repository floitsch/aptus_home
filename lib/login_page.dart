// Copyright (C) 2026 Toit contributors.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'webview_login_page.dart';

class LoginPage extends StatefulWidget {
  final Future<void> Function(String baseUrl, String username, String password)
      onLogin;

  const LoginPage({super.key, required this.onLogin});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _baseUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrlController.text =
        prefs.getString('baseUrl') ?? 'https://cerespanorama.aptustotal.se';
    _usernameController.text = prefs.getString('username') ?? '';
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await widget.onLogin(
        _baseUrlController.text.trim(),
        _usernameController.text.trim(),
        _passwordController.text,
      );
      // Ask Android autofill (Google Password Manager) to save the credentials.
      TextInput.finishAutofillContext(shouldSave: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _webLogin() async {
    if (_loading) return;
    final baseUrl = _baseUrlController.text.trim();
    if (baseUrl.isEmpty) return;
    final result = await Navigator.of(context).push<CapturedCredentials>(
      MaterialPageRoute(
        builder: (_) => WebViewLoginPage(baseUrl: baseUrl),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _loading = true);
    try {
      await widget.onLogin(result.baseUrl, result.username, result.password);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: AutofillGroup(
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline,
                    size: 80,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 16),
                Text('Aptus Door',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 32),
                TextField(
                  controller: _baseUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Portal URL',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.link),
                  ),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _usernameController,
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                  autofillHints: const [AutofillHints.username],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _passwordController,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Login'),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _loading ? null : _webLogin,
                    icon: const Icon(Icons.open_in_browser),
                    label: const Text('Login via browser'),
                  ),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}
