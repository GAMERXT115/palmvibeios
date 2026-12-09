import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:country_code_picker/country_code_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:local_auth/local_auth.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloads_screen.dart';
import 'home.dart';

class BiometricService {
  final LocalAuthentication auth = LocalAuthentication();
  final FlutterSecureStorage storage = const FlutterSecureStorage();

  Future<bool> isBiometricAvailable() async =>
      await auth.canCheckBiometrics || await auth.isDeviceSupported();

  Future<IconData> getBiometricIcon() async {
    final list = await auth.getAvailableBiometrics();
    if (list.contains(BiometricType.face)) return Icons.face;
    if (list.contains(BiometricType.fingerprint)) return Icons.fingerprint;
    return Icons.lock_open;
  }

  Future<bool> authenticate() async {
    try {
      return await auth.authenticate(
        localizedReason: 'Authenticate to access Palm Vibe',
        options:
            const AuthenticationOptions(stickyAuth: true, biometricOnly: true),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> saveCredentials(String user, String token,
      {String? email}) async {
    await storage.write(key: 'username', value: user);
    await storage.write(key: 'password', value: token);
    if (email != null && email.isNotEmpty)
      await storage.write(key: 'email', value: email);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('biometric_enabled', true);
  }

  Future<Map<String, String?>> getCredentials() async => {
        'username': await storage.read(key: 'username'),
        'password': await storage.read(key: 'password'),
        'email': await storage.read(key: 'email'),
      };

  Future<void> setManualLogout(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('manual_logout', value);
  }

  Future<bool> shouldAutoAuthenticate() async {
    final prefs = await SharedPreferences.getInstance();
    final c = await getCredentials();
    return (prefs.getBool('biometric_enabled') ?? false) &&
        !(prefs.getBool('manual_logout') ?? false) &&
        (c['username'] ?? '').isNotEmpty &&
        (c['password'] ?? '').isNotEmpty;
  }
}

class _AuthError implements Exception {
  _AuthError(this.message);
  final String message;
  @override
  String toString() => message;
}

class _FbSession {
  const _FbSession({
    required this.idToken,
    required this.email,
    this.firstName = '',
    this.lastName = '',
    this.photoUrl = '',
  });
  final String idToken, email, firstName, lastName, photoUrl;
}

class _Fb {
  static const _host = 'https://identitytoolkit.googleapis.com/v1/accounts';
  static String get _key => Firebase.app().options.apiKey;

  static Future<Map<String, dynamic>> _call(
      String method, Map<String, dynamic> body) async {
    final res = await http
        .post(
          Uri.parse('$_host:$method?key=$_key'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final json = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
    if (res.statusCode != 200) {
      final code =
          (json['error'] is Map ? '${json['error']['message']}' : 'UNKNOWN')
              .split(' ')
              .first;
      throw _AuthError(_friendly(code));
    }
    return json;
  }

  static String _friendly(String code) {
    switch (code) {
      case 'EMAIL_EXISTS':
        return 'That email already has an account. Sign in instead.';
      case 'EMAIL_NOT_FOUND':
      case 'INVALID_PASSWORD':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Wrong email or password.';
      case 'WEAK_PASSWORD':
        return 'Choose a stronger password.';
      case 'INVALID_EMAIL':
        return 'Invalid email address.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Too many attempts. Try again later.';
      default:
        return 'Sign-in failed ($code).';
    }
  }

  static _FbSession _session(Map<String, dynamic> json, String fallbackEmail) {
    var first = '${json['firstName'] ?? ''}'.trim();
    var last = '${json['lastName'] ?? ''}'.trim();
    final full = '${json['fullName'] ?? json['displayName'] ?? ''}'.trim();
    if (first.isEmpty && full.isNotEmpty) {
      final parts = full.split(RegExp(r'\s+'));
      first = parts.first;
      last = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    }
    return _FbSession(
      idToken: '${json['idToken']}',
      email: '${json['email'] ?? fallbackEmail}',
      firstName: first,
      lastName: last,
      photoUrl: '${json['photoUrl'] ?? ''}',
    );
  }

  static Future<_FbSession> signUp(
          String email, String password) async =>
      _session(
          await _call('signUp', {
            'email': email,
            'password': password,
            'returnSecureToken': true
          }),
          email);

  static Future<_FbSession> signIn(
          String email, String password) async =>
      _session(
          await _call('signInWithPassword', {
            'email': email,
            'password': password,
            'returnSecureToken': true
          }),
          email);

  static Future<_FbSession> withGoogle() async {
    final gUser = await GoogleSignIn(
        clientId: Platform.isIOS
            ? '384915080709-i7cfop74ipg56lrpi92o64ne0u7bp6n3.apps.googleusercontent.com'
            : null,
        scopes: ['email', 'profile']).signIn();
    if (gUser == null) throw _AuthError('Google sign-in was cancelled.');
    final gAuth = await gUser.authentication;
    final googleIdToken = gAuth.idToken;
    if (googleIdToken == null || googleIdToken.isEmpty)
      throw _AuthError('Google sign-in failed.');
    // Uses the Firebase REST API (same as email sign-in) to avoid the firebase_auth plugin's PigeonUserDetails cast bug.
    final json = await _call('signInWithIdp', {
      'requestUri': 'http://localhost',
      'postBody':
          'id_token=${Uri.encodeQueryComponent(googleIdToken)}&providerId=google.com',
      'returnSecureToken': true,
      'returnIdpCredential': true,
    });
    if ('${json['idToken'] ?? ''}'.isEmpty)
      throw _AuthError('Google sign-in failed.');
    json['displayName'] = '${json['displayName'] ?? gUser.displayName ?? ''}';
    json['photoUrl'] = '${json['photoUrl'] ?? gUser.photoUrl ?? ''}';
    return _session(json, gUser.email);
  }

  static Future<void> sendPasswordReset(String email) =>
      _call('sendOobCode', {'requestType': 'PASSWORD_RESET', 'email': email});
}

enum _AuthMode { signIn, signUp, profile }

class ServerConfigScreen extends StatefulWidget {
  const ServerConfigScreen({Key? key}) : super(key: key);
  @override
  _ServerConfigScreenState createState() => _ServerConfigScreenState();
}

class _ServerConfigScreenState extends State<ServerConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _usernameController = TextEditingController();
  final _firstController = TextEditingController();
  final _lastController = TextEditingController();
  final _phoneController = TextEditingController();
  final _biometricService = BiometricService();

  _AuthMode _mode = _AuthMode.signIn;
  _FbSession? _pendingSession;
  Uint8List? _avatarBytes;
  bool _avatarError = false;
  int? _age;
  String _iso = _deviceCountry, _dial = '';
  bool _isLoading = false,
      _gotServerResponse = false,
      _serverUnreachable = false;
  String _status = '',
      _serverIP = '',
      _privateIP = '',
      _ngrokUrl = '',
      _serverPort = '8080',
      _currentVersion = '1.0.0';
  String? _infoMessage;
  int _tapCount = 0;
  IconData _biometricIcon = Icons.fingerprint;
  bool _canShowBiometric = false;
  static bool _autoOpenedDownloads = false;

  @override
  void initState() {
    super.initState();
    _loadSavedConfig();
    _loadAppVersion();
    _initBiometrics();
  }

  @override
  void dispose() {
    for (final c in [
      _emailController,
      _passwordController,
      _confirmController,
      _usernameController,
      _firstController,
      _lastController,
      _phoneController
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _initBiometrics() async {
    if (!await _biometricService.isBiometricAvailable()) return;
    final icon = await _biometricService.getBiometricIcon();
    final shouldAuto = await _biometricService.shouldAutoAuthenticate();
    final creds = await _biometricService.getCredentials();
    final hasCreds = (creds['username'] ?? '').isNotEmpty &&
        (creds['password'] ?? '').isNotEmpty;
    if (!mounted) return;
    setState(() {
      _biometricIcon = icon;
      _canShowBiometric = hasCreds;
    });
    if (shouldAuto && hasCreds) _handleBiometricLogin();
  }

  Future<void> _loadSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final creds = await _biometricService.getCredentials();
    if (!mounted) return;
    setState(() {
      _emailController.text =
          creds['email'] ?? prefs.getString('saved_email') ?? '';
      _usernameController.text = prefs.getString('username') ?? '';
    });
  }

  Future<void> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _currentVersion = info.version);
  }

  void _openDownloads() => Navigator.push(
      context, MaterialPageRoute(builder: (_) => const DownloadsScreen()));
  void _setMode(_AuthMode next) => setState(() {
        _mode = next;
        _status = '';
        _infoMessage = null;
        _avatarError = false;
      });

  Future<String?> _resolveServerBaseUrl() async {
    _gotServerResponse = false;
    setState(() => _status = 'Finding Palm Vibe server...');
    try {
      final res = await http
          .get(Uri.parse(
              'https://palmvibe-59ae2-default-rtdb.europe-west1.firebasedatabase.app/serverInfo.json'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200 && res.body != 'null') {
        final d = json.decode(res.body);
        _serverIP = d['ip']?.toString() ?? '';
        _privateIP = d['privateIp']?.toString() ?? _privateIP;
        _ngrokUrl = d['ngrokUrl']?.toString() ?? '';
        _serverPort = d['port']?.toString() ?? '8080';
      }
    } catch (_) {}
    final attempts = [
      if (_privateIP.isNotEmpty)
        {'url': 'http://$_privateIP:$_serverPort', 'type': 'Local Network'},
      if (_serverIP.isNotEmpty)
        {'url': 'http://$_serverIP:$_serverPort', 'type': 'Cloud Server'},
      if (_ngrokUrl.isNotEmpty && _ngrokUrl != 'Unavailable')
        {'url': _ngrokUrl, 'type': 'Remote Tunnel'},
    ];
    for (final a in attempts) {
      try {
        setState(() => _status = 'Connecting to ${a['type']}...');
        final res = await http.get(Uri.parse('${a['url']}/api/test'), headers: {
          'ngrok-skip-browser-warning': 'true'
        }).timeout(const Duration(seconds: 4));
        if (res.statusCode == 200 ||
            res.statusCode == 401 ||
            res.statusCode == 403) {
          _gotServerResponse = true;
          return a['url'];
        }
      } catch (_) {}
    }
    return null;
  }

  Future<Map<String, dynamic>> _postServer(
      String baseUrl, String route, Map<String, dynamic> body) async {
    final res = await http
        .post(Uri.parse('$baseUrl$route'),
            headers: {
              'Content-Type': 'application/json',
              'ngrok-skip-browser-warning': 'true'
            },
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 35));
    final raw = jsonDecode(utf8.decode(res.bodyBytes));
    final decoded =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    if (res.statusCode != 200 || decoded['success'] != true)
      throw _AuthError(
          '${decoded['error'] ?? 'Server error (${res.statusCode}).'}');
    return decoded;
  }

  Future<bool> _verifyBasicAuth(
      String baseUrl, String user, String pass) async {
    try {
      final auth = 'Basic ${base64Encode(utf8.encode('$user:$pass'))}';
      final res = await http.get(Uri.parse('$baseUrl/api/test'), headers: {
        'Authorization': auth,
        'ngrok-skip-browser-warning': 'true'
      }).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200 ||
          res.statusCode == 401 ||
          res.statusCode == 403) _gotServerResponse = true;
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> _enterHomeScreen(
      {required String baseUrl,
      required String username,
      required String sessionToken,
      String? email}) async {
    final uri = Uri.parse(baseUrl);
    final host = uri.host;
    final port = uri.hasPort
        ? '${uri.port}'
        : (uri.scheme == 'https' ? '443' : _serverPort);
    await _biometricService.saveCredentials(username, sessionToken,
        email: email);
    await _biometricService.setManualLogout(false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', username);
    await prefs.setString('password', sessionToken);
    await prefs.setString('server_ip', host);
    if (email != null && email.isNotEmpty)
      await prefs.setString('saved_email', email);
    if (!mounted) return;
    Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) => HomeScreen(
                serverIp: host,
                serverPort: port,
                username: username,
                password: sessionToken)));
  }

  Future<void> _handleBiometricLogin() async {
    if (_isLoading || !await _biometricService.authenticate()) return;
    final creds = await _biometricService.getCredentials();
    final user = creds['username'] ?? '',
        token = creds['password'] ?? '',
        email = creds['email'] ?? '';
    if (user.isEmpty || token.isEmpty) {
      setState(() => _status = 'No saved session found. Sign in once.');
      return;
    }
    setState(() {
      _isLoading = true;
      _status = 'Verifying saved session...';
      _infoMessage = null;
      _serverUnreachable = false;
    });
    final baseUrl = await _resolveServerBaseUrl();
    if (baseUrl == null) {
      _handleUnreachableServer();
      return;
    }
    if (await _verifyBasicAuth(baseUrl, user, token)) {
      await _enterHomeScreen(
          baseUrl: baseUrl, username: user, sessionToken: token, email: email);
    } else if (mounted) {
      setState(() {
        _isLoading = false;
        _status = 'Saved session expired. Sign in with your password.';
      });
    }
  }

  Future<void> _afterFirebase(_FbSession session) async {
    final baseUrl = await _resolveServerBaseUrl();
    if (baseUrl == null) {
      _handleUnreachableServer();
      return;
    }
    setState(() => _status = 'Signing in to Palm Vibe...');
    final reply = await _postServer(
        baseUrl, '/api/auth/firebase', {'idToken': session.idToken});
    if (reply['registered'] == true) {
      await _enterHomeScreen(
          baseUrl: baseUrl,
          username: '${reply['username']}',
          sessionToken: '${reply['sessionToken']}',
          email: session.email);
      return;
    }
    _pendingSession = session;
    if (_firstController.text.trim().isEmpty)
      _firstController.text = session.firstName;
    if (_lastController.text.trim().isEmpty)
      _lastController.text = session.lastName;
    _emailController.text = session.email;
    if (_usernameController.text.trim().isEmpty &&
        session.firstName.isNotEmpty) {
      _usernameController.text =
          session.firstName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '');
    }
    if (_avatarBytes == null && session.photoUrl.isNotEmpty) {
      try {
        final photo = await http
            .get(Uri.parse(
                session.photoUrl.replaceFirst(RegExp(r'=s\d+-c$'), '=s400-c')))
            .timeout(const Duration(seconds: 10));
        if (photo.statusCode == 200 && photo.bodyBytes.isNotEmpty)
          _avatarBytes = photo.bodyBytes;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _mode = _AuthMode.profile;
      _status = '';
      _infoMessage = 'Almost done. Pick a username and complete your profile.';
    });
  }

  Future<void> _registerOnServer() async {
    final session = _pendingSession;
    if (session == null) throw _AuthError('Please sign in again.');
    final baseUrl = await _resolveServerBaseUrl();
    if (baseUrl == null) {
      _handleUnreachableServer();
      return;
    }
    setState(() => _status = 'Creating your profile...');
    final reply = await _postServer(baseUrl, '/api/auth/register', {
      'idToken': session.idToken,
      'username': _usernameController.text.trim(),
      'firstName': _firstController.text.trim(),
      'lastName': _lastController.text.trim(),
      'phone': _composePhone(_dial, _phoneController.text),
      'age': _age,
      'avatar': base64Encode(_avatarBytes!),
    });
    await _enterHomeScreen(
        baseUrl: baseUrl,
        username: '${reply['username']}',
        sessionToken: '${reply['sessionToken']}',
        email: session.email);
  }

  Future<void> _runAuthTask(Future<void> Function() task) async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _status = 'Authenticating...';
      _infoMessage = null;
      _serverUnreachable = false;
    });
    try {
      await task();
    } on _AuthError catch (e) {
      if (mounted)
        setState(() {
          _isLoading = false;
          _status = e.message;
        });
    } on TimeoutException {
      if (mounted)
        setState(() {
          _isLoading = false;
          _status = 'Request timed out.';
        });
    } on SocketException {
      _handleUnreachableServer();
    } catch (e) {
      if (mounted)
        setState(() {
          _isLoading = false;
          _status = 'Sign-in failed: $e';
        });
    }
  }

  void _handleUnreachableServer() {
    final unreachable = !_gotServerResponse;
    if (!mounted) return;
    setState(() {
      _status = 'Could not reach server.';
      _isLoading = false;
      _serverUnreachable = unreachable;
    });
    if (unreachable && !_autoOpenedDownloads) {
      _autoOpenedDownloads = true;
      _openDownloads();
    }
  }

  bool _validateProfileForm() {
    final ok = _formKey.currentState?.validate() ?? false;
    if (_avatarBytes == null) setState(() => _avatarError = true);
    return ok && _avatarBytes != null;
  }

  Future<void> _submitSignIn() async {
    if (_formKey.currentState?.validate() ?? false)
      await _runAuthTask(() async => _afterFirebase(await _Fb.signIn(
          _emailController.text.trim(), _passwordController.text)));
  }

  Future<void> _submitSignUp() async {
    if (!_validateProfileForm()) return;
    await _runAuthTask(() async {
      _pendingSession = await _Fb.signUp(
          _emailController.text.trim(), _passwordController.text);
      try {
        await _registerOnServer();
      } catch (_) {
        if (mounted) setState(() => _mode = _AuthMode.profile);
        rethrow;
      }
    });
  }

  Future<void> _submitFinishProfile() async {
    if (_validateProfileForm()) await _runAuthTask(_registerOnServer);
  }

  Future<void> _submitGoogle() async =>
      _runAuthTask(() async => _afterFirebase(await _Fb.withGoogle()));
  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (!email.contains('@')) {
      setState(() {
        _status = 'Enter your email above first.';
        _infoMessage = null;
      });
      return;
    }
    await _runAuthTask(() async {
      await _Fb.sendPasswordReset(email);
      if (mounted)
        setState(() {
          _isLoading = false;
          _status = '';
          _infoMessage = 'Reset email sent to $email.';
        });
    });
  }

  Future<void> _pickAvatar() async {
    try {
      final res = await FilePicker.platform
          .pickFiles(type: FileType.image, withData: true);
      if (res == null || res.files.isEmpty) return;
      final raw = res.files.first.bytes ??
          (res.files.first.path != null
              ? await File(res.files.first.path!).readAsBytes()
              : null);
      if (raw == null) return;
      final codec = await ui.instantiateImageCodec(raw);
      final img = (await codec.getNextFrame()).image;
      final side =
          img.width < img.height ? img.width.toDouble() : img.height.toDouble();
      final rec = ui.PictureRecorder();
      Canvas(rec).drawImageRect(
          img,
          Rect.fromLTWH(
              (img.width - side) / 2, (img.height - side) / 2, side, side),
          const Rect.fromLTWH(0, 0, 400, 400),
          Paint()..filterQuality = FilterQuality.high);
      final out = await rec.endRecording().toImage(400, 400);
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      out.dispose();
      if (png != null && mounted)
        setState(() {
          _avatarBytes = png.buffer.asUint8List();
          _avatarError = false;
        });
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not load image.');
    }
  }

  void _showLocalIpDialog() {
    final ctl = TextEditingController(
        text: _privateIP.isNotEmpty ? _privateIP : _serverIP);
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text('Manual IP Entry',
            style: TextStyle(color: Colors.white)),
        content: TextField(
            controller: ctl,
            autofocus: true,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
                hintText: '192.168.1.XX',
                hintStyle: TextStyle(color: Colors.grey))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel',
                  style: TextStyle(color: Colors.white54))),
          ElevatedButton(
              onPressed: () {
                setState(() {
                  _privateIP = ctl.text.trim();
                  _infoMessage = 'Local IP set to $_privateIP';
                });
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.purple),
              child: const Text('Save')),
        ],
      ),
    );
  }

  InputDecoration _dec(String label, {Widget? prefix}) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white38, fontSize: 12),
        filled: true,
        fillColor: Colors.white.withOpacity(0.03),
        prefixIcon: prefix,
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Colors.purple, width: 1.5)),
        errorStyle: const TextStyle(color: Colors.redAccent, fontSize: 11),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      );

  Widget _btn(String text, VoidCallback? onTap) => SizedBox(
        height: 50,
        child: ElevatedButton(
          onPressed: _isLoading ? null : onTap,
          style: ElevatedButton.styleFrom(
              backgroundColor: Colors.purple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              elevation: 0),
          child: _isLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : Text(text,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1)),
        ),
      );

  Widget _profileForm({required bool lockEmail, required bool withPass}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
              child: GestureDetector(
            onTap: _isLoading ? null : _pickAvatar,
            child: Container(
              width: 86,
              height: 86,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.05),
                  border: Border.all(
                      color: _avatarError ? Colors.redAccent : Colors.purple,
                      width: 2)),
              child: ClipOval(
                  child: _avatarBytes != null
                      ? Image.memory(_avatarBytes!, fit: BoxFit.cover)
                      : const Icon(Icons.add_a_photo_outlined,
                          color: Colors.white70, size: 26)),
            ),
          )),
          if (_avatarError)
            const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Select a profile picture',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.redAccent, fontSize: 11))),
          const SizedBox(height: 16),
          TextFormField(
              controller: _usernameController,
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: _dec('Username'),
              validator: (v) =>
                  !RegExp(r'^[A-Za-z0-9_]{3,20}$').hasMatch((v ?? '').trim())
                      ? '3-20 letters, numbers, or _'
                      : null),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextFormField(
                    controller: _firstController,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: _dec('First name'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Required' : null)),
            const SizedBox(width: 10),
            Expanded(
                child: TextFormField(
                    controller: _lastController,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    decoration: _dec('Last name'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Required' : null)),
          ]),
          const SizedBox(height: 12),
          TextFormField(
              controller: _emailController,
              enabled: !lockEmail,
              keyboardType: TextInputType.emailAddress,
              style: TextStyle(
                  color: lockEmail ? Colors.white54 : Colors.white,
                  fontSize: 14),
              decoration: _dec('Email'),
              validator: (v) => !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                      .hasMatch((v ?? '').trim())
                  ? 'Invalid email'
                  : null),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: _dec('Phone (optional)',
                prefix: CountryCodePicker(
                    onInit: (c) {
                      _iso = c?.code ?? _iso;
                      _dial = c?.dialCode ?? '';
                    },
                    onChanged: (c) {
                      _iso = c.code ?? _iso;
                      _dial = c.dialCode ?? '';
                    },
                    initialSelection: _iso,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle:
                        const TextStyle(color: Colors.white, fontSize: 13),
                    dialogBackgroundColor: const Color(0xFF1A1A1A))),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
              value: _age,
              dropdownColor: const Color(0xFF1A1A1A),
              style: const TextStyle(color: Colors.white, fontSize: 14),
              decoration: _dec('Age'),
              items: [
                for (var a = 13; a <= 100; a++)
                  DropdownMenuItem(value: a, child: Text('$a'))
              ],
              onChanged: (v) => setState(() => _age = v),
              validator: (v) => v == null ? 'Select age' : null),
          if (withPass) ...[
            const SizedBox(height: 12),
            TextFormField(
                controller: _passwordController,
                obscureText: true,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _dec('Password'),
                validator: (v) =>
                    (v ?? '').length < 8 ? 'Min 8 characters' : null),
            const SizedBox(height: 12),
            TextFormField(
                controller: _confirmController,
                obscureText: true,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: _dec('Confirm password'),
                validator: (v) => v != _passwordController.text
                    ? 'Passwords do not match'
                    : null),
          ],
        ],
      );

  Widget _googleBtn() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: Divider(color: Colors.white.withOpacity(0.12))),
          const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text('OR',
                  style: TextStyle(color: Colors.white38, fontSize: 11))),
          Expanded(child: Divider(color: Colors.white.withOpacity(0.12)))
        ]),
        const SizedBox(height: 14),
        SizedBox(
            height: 48,
            child: OutlinedButton.icon(
                onPressed: _isLoading ? null : _submitGoogle,
                icon: const Icon(Icons.g_mobiledata_rounded,
                    size: 28, color: Colors.white),
                label: const Text('Continue with Google',
                    style: TextStyle(color: Colors.white, fontSize: 13)),
                style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.white.withOpacity(0.18)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8))))),
      ]);

  @override
  Widget build(BuildContext context) {
    final title = _mode == _AuthMode.signIn
        ? 'Sign In'
        : _mode == _AuthMode.signUp
            ? 'Create Account'
            : 'Finish Profile';
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: Stack(children: [
        Positioned.fill(
            child: Opacity(
                opacity: 0.15,
                child: Image.asset('assets/brand.jpg', fit: BoxFit.cover))),
        Center(
            child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  GestureDetector(
                    onTap: () {
                      _tapCount++;
                      if (_tapCount >= 7) {
                        _tapCount = 0;
                        _showLocalIpDialog();
                      }
                    },
                    child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                  color: Colors.purple.withOpacity(0.4),
                                  blurRadius: 25)
                            ]),
                        child: ClipRRect(
                            borderRadius: BorderRadius.circular(48),
                            child: Image.asset('assets/icon/app_icon.png'))),
                  ),
                  const SizedBox(height: 12),
                  const Text('PALM VIBE',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.0,
                          color: Colors.white)),
                  const SizedBox(height: 28),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxWidth: 400),
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                        color: const Color(0xFF121212),
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: Colors.white.withOpacity(0.05))),
                    child: Form(
                        key: _formKey,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(title,
                                  style: const TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white)),
                              const SizedBox(height: 20),
                              if (_mode == _AuthMode.signIn) ...[
                                TextFormField(
                                    controller: _emailController,
                                    keyboardType: TextInputType.emailAddress,
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 14),
                                    decoration: _dec('Email'),
                                    validator: (v) =>
                                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                                .hasMatch((v ?? '').trim())
                                            ? 'Invalid email'
                                            : null),
                                const SizedBox(height: 12),
                                TextFormField(
                                    controller: _passwordController,
                                    obscureText: true,
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 14),
                                    onFieldSubmitted: (_) => _submitSignIn(),
                                    decoration: _dec('Password'),
                                    validator: (v) => (v ?? '').isEmpty
                                        ? 'Enter password'
                                        : null),
                                Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                        onPressed:
                                            _isLoading ? null : _forgotPassword,
                                        child: const Text('Forgot password?',
                                            style: TextStyle(
                                                color: Colors.purpleAccent,
                                                fontSize: 12)))),
                                const SizedBox(height: 8),
                                Row(children: [
                                  Expanded(
                                      child: _btn('SIGN IN', _submitSignIn)),
                                  if (_canShowBiometric) ...[
                                    const SizedBox(width: 12),
                                    SizedBox(
                                        height: 50,
                                        width: 50,
                                        child: IconButton(
                                            onPressed: _isLoading
                                                ? null
                                                : _handleBiometricLogin,
                                            icon: Icon(_biometricIcon,
                                                color: Colors.purple, size: 28),
                                            style: IconButton.styleFrom(
                                                backgroundColor: Colors.white
                                                    .withOpacity(0.03),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8))))),
                                  ],
                                ]),
                                _googleBtn(),
                                const SizedBox(height: 10),
                                TextButton(
                                    onPressed: _isLoading
                                        ? null
                                        : () => _setMode(_AuthMode.signUp),
                                    child: const Text(
                                        'New here? Create an account',
                                        style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 13))),
                              ],
                              if (_mode == _AuthMode.signUp) ...[
                                _profileForm(lockEmail: false, withPass: true),
                                const SizedBox(height: 18),
                                _btn('CREATE ACCOUNT', _submitSignUp),
                                _googleBtn(),
                                const SizedBox(height: 10),
                                TextButton(
                                    onPressed: _isLoading
                                        ? null
                                        : () => _setMode(_AuthMode.signIn),
                                    child: const Text(
                                        'Already have an account? Sign in',
                                        style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 13))),
                              ],
                              if (_mode == _AuthMode.profile) ...[
                                _profileForm(lockEmail: true, withPass: false),
                                const SizedBox(height: 18),
                                _btn('SAVE & CONTINUE', _submitFinishProfile),
                                const SizedBox(height: 10),
                                TextButton(
                                    onPressed: _isLoading
                                        ? null
                                        : () {
                                            _pendingSession = null;
                                            _setMode(_AuthMode.signIn);
                                          },
                                    child: const Text('Use a different account',
                                        style: TextStyle(
                                            color: Colors.white70,
                                            fontSize: 13))),
                              ],
                              if (_infoMessage != null &&
                                  _infoMessage!.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: Text(_infoMessage!,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            color: Colors.purpleAccent,
                                            fontSize: 12))),
                              if (_status.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: Text(_status,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            color: _status.contains('...')
                                                ? Colors.white70
                                                : Colors.redAccent,
                                            fontSize: 12))),
                              if (_serverUnreachable)
                                Padding(
                                    padding: const EdgeInsets.only(top: 14),
                                    child: SizedBox(
                                        height: 46,
                                        child: OutlinedButton.icon(
                                            onPressed: _openDownloads,
                                            icon: const Icon(
                                                Icons
                                                    .download_for_offline_outlined,
                                                size: 20),
                                            label: const Text('DOWNLOADS',
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                            style: OutlinedButton.styleFrom(
                                                foregroundColor: Colors.white,
                                                side: const BorderSide(
                                                    color: Colors.purple),
                                                shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8)))))),
                            ])),
                  ),
                  const SizedBox(height: 20),
                  Text('Palm Vibe v$_currentVersion',
                      style:
                          const TextStyle(color: Colors.white24, fontSize: 10)),
                ]))),
      ]),
    );
  }
}

String get _deviceCountry {
  final c = ui.PlatformDispatcher.instance.locale.countryCode;
  return (c == null || c.isEmpty) ? 'US' : c.toUpperCase();
}

String _nationalDigits(String s) =>
    s.replaceAll(RegExp(r'[^0-9]'), '').replaceFirst(RegExp(r'^0+'), '');
String _composePhone(String dial, String s) {
  final d = _nationalDigits(s);
  return d.isEmpty ? '' : '${dial.isEmpty ? '+' : dial} $d';
}
