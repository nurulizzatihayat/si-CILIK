import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';

// ======================================================
// ERRORS
// ======================================================

enum AuthError { emailAlreadyExists, invalidCredentials }

class AuthException implements Exception {
  final AuthError error;

  const AuthException(this.error);

  @override
  String toString() => 'AuthException($error)';
}

// ======================================================
// PASSWORD HASHING (runs in a background isolate)
// ======================================================

const int _pbkdf2Iterations = 210000;

class _HashJob {
  final String password;
  final String saltBase64;

  const _HashJob(this.password, this.saltBase64);
}

// Top-level so that compute() can run it in another isolate.
Future<String> _deriveHash(_HashJob job) async {
  final pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _pbkdf2Iterations,
    bits: 256,
  );

  final key = await pbkdf2.deriveKey(
    secretKey: SecretKey(utf8.encode(job.password)),
    nonce: base64Decode(job.saltBase64),
  );

  return base64Encode(await key.extractBytes());
}

// ======================================================
// LOCAL AUTH SERVICE
// ======================================================

class LocalAuthService {
  LocalAuthService._();

  static final LocalAuthService instance = LocalAuthService._();

  final DatabaseHelper _database = DatabaseHelper.instance;
  final Random _random = Random.secure();

  static const String _sessionKey = 'current_user_id';

  // Stored format is "salt:hash" (both base64), same as before.
  Future<String> _hashPassword(String password) async {
    final salt = List<int>.generate(16, (_) => _random.nextInt(256));
    final saltBase64 = base64Encode(salt);

    final hashBase64 = await compute(
      _deriveHash,
      _HashJob(password, saltBase64),
    );

    return '$saltBase64:$hashBase64';
  }

  Future<bool> _verifyPassword(String password, String storedHash) async {
    try {
      final parts = storedHash.split(':');

      if (parts.length != 2) return false;

      final expectedHash = base64Decode(parts[1]);
      final actualHash = base64Decode(
        await compute(_deriveHash, _HashJob(password, parts[0])),
      );

      if (actualHash.length != expectedHash.length) return false;

      var difference = 0;

      for (var i = 0; i < actualHash.length; i++) {
        difference |= actualHash[i] ^ expectedHash[i];
      }

      return difference == 0;
    } catch (_) {
      return false;
    }
  }

  // Register a new local account. Does not log the user in.
  Future<String> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();

    final existingUser = await _database.getUserByEmail(normalizedEmail);

    if (existingUser != null) {
      throw const AuthException(AuthError.emailAlreadyExists);
    }

    final passwordHash = await _hashPassword(password);

    try {
      return await _database.createAccount(
        name: name.trim(),
        email: normalizedEmail,
        passwordHash: passwordHash,
      );
    } on DuplicateEmailException {
      throw const AuthException(AuthError.emailAlreadyExists);
    }
  }

  // Log in and remember the session.
  Future<String> login({
    required String email,
    required String password,
  }) async {
    final user = await _database.getUserByEmail(
      email.trim().toLowerCase(),
      includeHash: true,
    );

    if (user == null) {
      throw const AuthException(AuthError.invalidCredentials);
    }

    final isValid = await _verifyPassword(
      password,
      user['passwordHash']?.toString() ?? '',
    );

    if (!isValid) {
      throw const AuthException(AuthError.invalidCredentials);
    }

    final userId = user['id'].toString();

    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_sessionKey, userId);

    return userId;
  }

  Future<String?> getCurrentUserId() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_sessionKey);
  }
  
  Future<void> changePassword({
  required String userId,
  required String currentPassword,
  required String newPassword,
}) async {
  final profile = await _database.getProfile(userId);

  if (profile == null) {
    throw const AuthException(AuthError.invalidCredentials);
  }

  final user = await _database.getUserByEmail(
    profile['email'].toString(),
    includeHash: true,
  );

  if (user == null) {
    throw const AuthException(AuthError.invalidCredentials);
  }

  final isValid = await _verifyPassword(
    currentPassword,
    user['passwordHash']?.toString() ?? '',
  );

  if (!isValid) {
    throw const AuthException(AuthError.invalidCredentials);
  }

  if (newPassword.length < 8) {
    throw ArgumentError('Password must contain at least 8 characters.');
  }

  final newHash = await _hashPassword(newPassword);

  final db = await _database.database;

  await db.update(
    'users',
    {
      'password_hash': newHash,
      'updated_at': DateTime.now().toIso8601String(),
    },
    where: 'id = ?',
    whereArgs: [userId],
  );
}
  // Log out without deleting the account or its data.
  Future<void> logout() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_sessionKey);
  }
}

// ======================================================
// SHARED UI HELPERS
// ======================================================

const Color _blue = Color(0xFF1A73E8);
const Color _darkText = Color(0xFF202124);
const Color _secondaryText = Color(0xFF5F6368);
const Color _borderColor = Color(0xFFDADCE0);

OutlineInputBorder _border(Color color, [double width = 1]) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color, width: width),
  );
}

InputDecoration _authDecoration({
  required String hint,
  required Color hintColor,
  double? hintSize,
  IconData? icon,
  Widget? suffixIcon,
}) {
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: hintColor, fontSize: hintSize),
    prefixIcon: icon == null
        ? null
        : Icon(icon, color: _secondaryText, size: 21),
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: _border(_borderColor),
    enabledBorder: _border(_borderColor),
    focusedBorder: _border(_blue, 2),
    errorBorder: _border(Colors.red),
    focusedErrorBorder: _border(Colors.red, 2),
  );
}

Widget _appIcon(double size, double iconSize) {
  return Center(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFE8F0FE),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Icon(Icons.spa_outlined, size: iconSize, color: _blue),
    ),
  );
}

Widget _primaryButton({
  required String label,
  required bool busy,
  required VoidCallback onPressed,
}) {
  return SizedBox(
    height: 48,
    child: FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: _blue,
        foregroundColor: Colors.white,
        disabledBackgroundColor: _blue.withValues(alpha: 0.6),
        disabledForegroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      child: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              label,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
    ),
  );
}

// ======================================================
// LOGIN
// ======================================================

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _hidePassword = true;
  bool _busy = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_busy || !_formKey.currentState!.validate()) return;

    setState(() => _busy = true);

    try {
      await LocalAuthService.instance.login(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      if (!mounted) return;

      // Rebuild AuthGate so it reads the new session and shows the app.
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil('/auth', (route) => false);
    } catch (e) {
      if (!mounted) return;

      final message =
          e is AuthException && e.error == AuthError.invalidCredentials
          ? 'Emel atau kata laluan salah. Sila cuba lagi.'
          : 'Log masuk gagal. Sila cuba lagi.';

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));

      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _appIcon(56, 30),
                    const SizedBox(height: 28),
                    const Text(
                      'siCILIK',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.6,
                        color: _darkText,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Selamat kembali. Log masuk untuk teruskan',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: _secondaryText),
                    ),
                    const SizedBox(height: 36),
                    const Text(
                      'Emel',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _darkText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: _authDecoration(
                        hint: 'Sila masukkan emel anda',
                        hintColor: _secondaryText,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Sila masukkan emel anda.';
                        }

                        if (!value.contains('@') || !value.contains('.')) {
                          return 'Sila masukkan alamat emel yang sah.';
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Kata laluan',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _darkText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _hidePassword,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => _login(),
                      decoration: _authDecoration(
                        hint: 'Masukkan kata laluan anda',
                        hintColor: _secondaryText,
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() => _hidePassword = !_hidePassword);
                          },
                          icon: Icon(
                            _hidePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            color: _secondaryText,
                          ),
                          tooltip: _hidePassword
                              ? 'Tunjuk kata laluan'
                              : 'Sembunyikan kata laluan',
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Sila masukkan kata laluan anda.';
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 28),
                    _primaryButton(
                      label: 'Log masuk',
                      busy: _busy,
                      onPressed: _login,
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Tiada akaun? ',
                          style: TextStyle(
                            color: Color(0xFF85858D),
                            fontSize: 13,
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          const RegisterPage(),
                                    ),
                                  );
                                },
                          child: const Text(
                            'Daftar akaun',
                            style: TextStyle(
                              color: Color(0xFF2878D0),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      'Anak Sihat, Anak Hebat.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: _secondaryText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ======================================================
// REGISTER
// ======================================================

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _agreeToTerms = false;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_busy || !_formKey.currentState!.validate()) return;

    if (!_agreeToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sila bersetuju untuk meneruskan.')),
      );
      return;
    }

    setState(() => _busy = true);

    try {
      await LocalAuthService.instance.register(
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Akaun berjaya dibuat! Sila log masuk.')),
      );

      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;

      final message =
          e is AuthException && e.error == AuthError.emailAlreadyExists
          ? 'Emel ini sudah mempunyai akaun.'
          : 'Pendaftaran gagal. Sila cuba lagi.';

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));

      setState(() => _busy = false);
    }
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return _authDecoration(
      hint: hint,
      hintColor: const Color(0xFF80868B),
      hintSize: 14,
      icon: icon,
      suffixIcon: suffixIcon,
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: _darkText,
        ),
      ),
    );
  }

  Widget _visibilityButton(bool hidden, VoidCallback onPressed) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(
        hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: _secondaryText,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: const Text(
          'Create account',
          style: TextStyle(
            color: _darkText,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        iconTheme: const IconThemeData(color: _darkText),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                children: [
                  _appIcon(58, 32),
                  const SizedBox(height: 24),
                  const Text(
                    'siCILIK',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _darkText,
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Daftar akaun untuk mula menggunakan aplikasi.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _secondaryText, fontSize: 14),
                  ),
                  const SizedBox(height: 32),

                  _fieldLabel('Nama anda'),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: _fieldDecoration(
                      hint: 'Apa nama anda?',
                      icon: Icons.person_outline,
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Sila masukkan nama anda.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),

                  _fieldLabel('Emel'),
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: _fieldDecoration(
                      hint: 'anda@gmail.com',
                      icon: Icons.mail_outline,
                    ),
                    validator: (value) {
                      final email = value?.trim() ?? '';

                      if (email.isEmpty ||
                          !email.contains('@') ||
                          !email.contains('.')) {
                        return 'Sila masukkan alamat emel yang sah.';
                      }

                      return null;
                    },
                  ),
                  const SizedBox(height: 20),

                  _fieldLabel('Kata laluan'),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _hidePassword,
                    textInputAction: TextInputAction.next,
                    decoration: _fieldDecoration(
                      hint: 'Sekurang-kurangnya 6 aksara',
                      icon: Icons.lock_outline,
                      suffixIcon: _visibilityButton(_hidePassword, () {
                        setState(() => _hidePassword = !_hidePassword);
                      }),
                    ),
                    validator: (value) {
                      if (value == null || value.length < 6) {
                        return 'Sila gunakan sekurang-kurangnya 6 aksara.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 20),

                  _fieldLabel('Sahkan kata laluan'),
                  TextFormField(
                    controller: _confirmController,
                    obscureText: _hideConfirmPassword,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _register(),
                    decoration: _fieldDecoration(
                      hint: 'Taip semula kata laluan anda',
                      icon: Icons.lock_outline,
                      suffixIcon: _visibilityButton(_hideConfirmPassword, () {
                        setState(
                          () => _hideConfirmPassword = !_hideConfirmPassword,
                        );
                      }),
                    ),
                    validator: (value) {
                      if (value != _passwordController.text) {
                        return 'Kata laluan tidak sepadan.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),

                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: _blue,
                    value: _agreeToTerms,
                    onChanged: (value) {
                      setState(() => _agreeToTerms = value ?? false);
                    },
                    title: const Text(
                      'Saya bersetuju dengan syarat dan dasar privasi aplikasi.',
                      style: TextStyle(fontSize: 13, color: _secondaryText),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _primaryButton(
                    label: 'Buat akaun',
                    busy: _busy,
                    onPressed: _register,
                  ),
                  const SizedBox(height: 20),

                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text(
                      'Sudah mempunyai akaun? Log masuk',
                      style: TextStyle(
                        color: _blue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  const Text(
                    'Mula mengurus tumbesaran anak anda hari ini!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: _secondaryText),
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
