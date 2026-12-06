import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'authentication.dart';
import 'database.dart';

// LINKS
const String websiteUrl = 'https://sites.google.com/moh.gov.my/melaka1000days';
const String enquiryUrl = 'https://m.me/867385186696354';
const String dietGuideUrl =
    'https://hq.moh.gov.my/nutrition/wp-content/uploads/2026/09/4.-NOTA-POKET-PANDUAN-DIET-MALAYSIA-UNTUK-KANAK-KANAK-DAN-REMAJA-2026.pdf';

// COLOURS
const Color settingCharcoal = Color(0xFF34363B);
const Color settingDark = Color(0xFF24252B);
const Color settingPanel = Color(0xFFF0F1F3);
const Color settingChip = Color(0xFFE5E6E9);
const Color settingMuted = Color(0xFF858891);
const Color settingBorder = Color(0xFFE5E6EA);

// ======================================================
// SETTING PAGE
// ======================================================

class Setting extends StatefulWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final VoidCallback onNavigateToRecipes;

  const Setting({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.onNavigateToRecipes,
  });

  @override
  State<Setting> createState() => _SettingState();
}

class _SettingState extends State<Setting> {
  bool _loggingOut = false;

  // Loaded once, not on every rebuild.
  late Future<Map<String, dynamic>?> _userFuture;

  bool _deletingAccount = false;

  @override
  void initState() {
    super.initState();
    _userFuture = _loadCurrentUser();
  }

  Future<Map<String, dynamic>?> _loadCurrentUser() async {
    final userId = await LocalAuthService.instance.getCurrentUserId();

    if (userId == null || userId.isEmpty) return null;

    return DatabaseHelper.instance.getUserById(userId);
  }

  Future<void> _refreshUser() async {
    setState(() {
      _userFuture = _loadCurrentUser();
    });
  }

  Future<void> _changePassword(Map<String, dynamic> user) async {
    final formKey = GlobalKey<FormState>();

    final currentController = TextEditingController();
    final newController = TextEditingController();
    final confirmController = TextEditingController();

    bool hideCurrent = true;
    bool hideNew = true;
    bool hideConfirm = true;

    try {
      final values = await showDialog<List<String>>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                backgroundColor: Colors.white,
                title: const Text(
                  'Change Password',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                content: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextFormField(
                          controller: currentController,
                          obscureText: hideCurrent,
                          decoration: InputDecoration(
                            labelText: 'Current Password',
                            suffixIcon: IconButton(
                              icon: Icon(
                                hideCurrent
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setDialogState(() {
                                  hideCurrent = !hideCurrent;
                                });
                              },
                            ),
                          ),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Enter your current password'
                              : null,
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: newController,
                          obscureText: hideNew,
                          decoration: InputDecoration(
                            labelText: 'New Password',
                            suffixIcon: IconButton(
                              icon: Icon(
                                hideNew
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setDialogState(() {
                                  hideNew = !hideNew;
                                });
                              },
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.length < 8) {
                              return 'At least 8 characters required';
                            }

                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: confirmController,
                          obscureText: hideConfirm,
                          decoration: InputDecoration(
                            labelText: 'Confirm New Password',
                            suffixIcon: IconButton(
                              icon: Icon(
                                hideConfirm
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                              onPressed: () {
                                setDialogState(() {
                                  hideConfirm = !hideConfirm;
                                });
                              },
                            ),
                          ),
                          validator: (value) {
                            if (value != newController.text) {
                              return 'Passwords do not match';
                            }

                            return null;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (formKey.currentState!.validate()) {
                        Navigator.pop(dialogContext, [
                          currentController.text,
                          newController.text,
                        ]);
                      }
                    },
                    child: const Text('Save Password'),
                  ),
                ],
              );
            },
          );
        },
      );

      if (values == null) return;

      await LocalAuthService.instance.changePassword(
        userId: user['id'].toString(),
        currentPassword: values[0],
        newPassword: values[1],
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Password changed successfully!')),
      );
    } on AuthException {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your current password is incorrect.')),
      );
    } catch (e) {
      debugPrint('Change password error: $e');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to change password. Please try again.'),
        ),
      );
    } finally {
      currentController.dispose();
      newController.dispose();
      confirmController.dispose();
    }
  }

  Future<void> _showProfileDetails(Map<String, dynamic> user) async {
    final profile = Map<String, dynamic>.from(user);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return Container(
              padding: EdgeInsets.fromLTRB(
                24,
                12,
                24,
                MediaQuery.of(sheetContext).viewInsets.bottom + 30,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(
                          color: settingBorder,
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Profile Details',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              color: settingDark,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(sheetContext),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              color: settingChip,
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Icon(
                              Icons.person_rounded,
                              size: 40,
                              color: settingCharcoal,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            profile['name']?.toString() ?? 'User',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                              color: settingDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Account Information',
                            style: TextStyle(color: settingMuted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 28),

                    // NAME
                    _profileInfoTile(
                      icon: Icons.person_outline,
                      title: 'Full Name',
                      value: profile['name']?.toString() ?? '',
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.edit_outlined,
                          color: settingCharcoal,
                          size: 20,
                        ),
                        onPressed: () async {
                          final updatedName = await _editProfile(profile);

                          if (updatedName == null) return;
                          if (!sheetContext.mounted) return;

                          setSheetState(() {
                            profile['name'] = updatedName;
                          });
                          await _refreshUser();
                        },
                      ),
                    ),

                    const SizedBox(height: 14),

                    // EMAIL
                    _profileInfoTile(
                      icon: Icons.email_outlined,
                      title: 'Email Address',
                      value: profile['email']?.toString() ?? '',
                      trailing: const Icon(
                        Icons.lock_outline,
                        color: settingMuted,
                        size: 18,
                      ),
                    ),

                    const SizedBox(height: 14),

                    // PASSWORD
                    _profileInfoTile(
                      icon: Icons.lock_outline,
                      title: 'Password',
                      value: '••••••••',
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: settingMuted,
                        size: 20,
                      ),
                      onTap: () => _changePassword(profile),
                    ),

                    const SizedBox(height: 8),

                    const Padding(
                      padding: EdgeInsets.only(left: 4),
                      child: Text(
                        'Your password is securely stored and cannot be viewed.',
                        style: TextStyle(color: settingMuted, fontSize: 11),
                      ),
                    ),

                    const SizedBox(height: 28),

                    // DELETE ACCOUNT
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _deletingAccount ? null : _deleteAccount,
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                        ),
                        label: const Text(
                          'Delete Account',
                          style: TextStyle(
                            color: Colors.red,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          side: const BorderSide(color: Color(0xFFFFD6D6)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (!mounted) return;

    await _refreshUser();
  }

  Widget _profileInfoTile({
    required IconData icon,
    required String title,
    required String value,
    required Widget trailing,
    VoidCallback? onTap,
  }) {
    return Material(
      color: settingPanel,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(icon, color: settingCharcoal, size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 12, color: settingMuted),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: settingDark,
                      ),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  // UPDATE ACCOUNT INFORMATION
  Future<String?> _editProfile(Map<String, dynamic> user) async {
    final controller = TextEditingController(
      text: user['name']?.toString() ?? '',
    );

    String? newName;

    try {
      newName = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Edit Name'),
            content: TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Full Name',
                hintText: 'Enter your name',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  final value = controller.text.trim();

                  if (value.isNotEmpty) {
                    Navigator.pop(dialogContext, value);
                  }
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      );

      if (newName == null || newName.isEmpty) return null;

      await DatabaseHelper.instance.updateProfile(user['id'].toString(), {
        'name': newName,
      });

      return newName;
    } finally {
      controller.dispose();
    }
  }

  // DELETE ACCOUNT
  Future<void> _deleteAccount() async {
    if (_deletingAccount) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.white,
          title: const Text(
            'Delete Account?',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: const Text(
            'Are you sure you want to permanently delete your account? '
            'All your associated child profiles, growth records, '
            'and favourites will also be deleted. This action cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete Account'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _deletingAccount = true);

    try {
      final userId = await LocalAuthService.instance.getCurrentUserId();

      if (userId == null || userId.isEmpty) {
        throw Exception('No logged-in account found.');
      }

      // Delete only the currently logged-in user's account.
      await DatabaseHelper.instance.deleteProfile(userId);

      // Clear the login session.
      await LocalAuthService.instance.logout();

      if (!mounted) return;

      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (route) => false);
    } catch (error) {
      debugPrint('Delete account error: $error');

      if (!mounted) return;

      setState(() => _deletingAccount = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to delete account. Please try again.'),
        ),
      );
    }
  }

  // ====================================================
  // OPEN LINKS
  // ====================================================

  Future<void> _openLink(String link, String failMessage) async {
    final uri = Uri.tryParse(link);
    var opened = false;

    if (uri != null && uri.hasScheme && !link.contains('YOUR-WEBSITE')) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }

    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failMessage)));
    }
  }

  Future<void> _openWebsite() {
    return _openLink(websiteUrl, 'Laman web belum tersedia.');
  }

  Future<void> _sendEnquiry() {
    return _openLink(enquiryUrl, 'Pautan pertanyaan belum tersedia.');
  }

  Future<void> _openDietGuide() {
    return _openLink(dietGuideUrl, 'Panduan pemakanan belum tersedia.');
  }

  void _openFavoriteRecipes() {
    widget.onNavigateToRecipes();
  }

  // ====================================================
  // LOGOUT
  // ====================================================

  Future<void> _logout() async {
    if (_loggingOut) return;

    setState(() => _loggingOut = true);

    try {
      // Clear only the current login session.
      // Account data remains safely stored in SQLite.
      await LocalAuthService.instance.logout();

      if (!mounted) return;

      // Build a fresh AuthGate, which now shows the login page.
      Navigator.of(context).pushNamedAndRemoveUntil('/auth', (route) => false);
    } catch (error) {
      debugPrint('Ralat log keluar: $error');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak dapat log keluar. Sila cuba sekali lagi.'),
        ),
      );

      setState(() => _loggingOut = false);
    }
  }

  // ====================================================
  // BUILD
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: settingCharcoal,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                  child: Container(
                    color: settingPanel,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                      children: [
                        _buildSectionTitle('AKAUN'),
                        const SizedBox(height: 12),
                        _buildAccountCard(),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 50,
                          child: FilledButton.icon(
                            onPressed: _loggingOut ? null : _logout,
                            icon: _loggingOut
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.logout_rounded),
                            label: Text(
                              _loggingOut
                                  ? 'Sedang log keluar...'
                                  : 'Log Keluar',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: settingCharcoal,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: settingCharcoal
                                  .withValues(alpha: 0.6),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        _buildSectionTitle('TETAPAN LAIN'),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: settingBorder),
                          ),
                          child: Column(
                            children: [
                              _buildContactTile(
                                icon: Icons.favorite_rounded,
                                title: 'Resipi Kegemaran',
                                subtitle:
                                    'Lihat senarai resipi kegemaran anda.',
                                onTap: _openFavoriteRecipes,
                              ),
                              _divider(),
                              _buildContactTile(
                                icon: Icons.language_rounded,
                                title: 'Laman Web Rasmi',
                                subtitle: 'Dapatkan maklumat lanjut melalui laman web rasmi kami.',
                                onTap: _openWebsite,
                              ),
                              _divider(),
                              _buildContactTile(
                                icon: Icons.email_outlined,
                                title: 'Hantarkan Pertanyaan',
                                subtitle: 'Hubungi pihak kami untuk sebarang pertanyaan.',
                                onTap: _sendEnquiry,
                              ),
                              _divider(),
                              _buildContactTile(
                                icon: Icons.book_outlined,
                                title: 'Panduan Pemakanan',
                                subtitle:
                                    'Baca panduan pemakanan untuk anak anda.',
                                onTap: _openDietGuide,
                              ),
                              _divider(),
                              _buildContactTile(
                                icon: Icons.info_outline_rounded,
                                title: 'Tentang Si Cilik',
                                subtitle: 'Membantu ibu bapa memantau tumbesaran anak.',
                                onTap: () {
                                  showAboutDialog(
                                    context: context,
                                    applicationName: 'Si Cilik',
                                    applicationVersion: '1.0.0',
                                    applicationLegalese: 'Mula mengurus tumbesaran anak anda hari ini!',
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        const Center(
                          child: Text(
                            'Mula mengurus tumbesaran anak anda hari ini!',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: settingMuted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _divider() {
    return const Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: settingBorder,
    );
  }

  // ====================================================
  // HEADER
  // ====================================================

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 24,
            backgroundColor: Colors.white,
            child: Icon(
              Icons.settings_rounded,
              color: settingCharcoal,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tetapan',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Urus akaun dan tetapan anda.',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ====================================================
  // SECTION TITLE
  // ====================================================

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.bold,
        color: settingMuted,
        letterSpacing: 1.2,
      ),
    );
  }

  // ====================================================
  // ACCOUNT CARD
  // ====================================================

  Widget _buildAccountCard() {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _userFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError || snapshot.data == null) {
          return const Text(
            'Maklumat akaun tidak tersedia',
            style: TextStyle(color: settingMuted),
          );
        }

        final user = snapshot.data!;

        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _showProfileDetails(user),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: settingBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: settingChip,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(
                      Icons.person_outline_rounded,
                      color: settingCharcoal,
                      size: 27,
                    ),
                  ),

                  const SizedBox(width: 14),

                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Log masuk sebagai',
                          style: TextStyle(color: settingMuted, fontSize: 12),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          user['name']?.toString() ?? 'Pengguna',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: settingDark,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          user['email']?.toString() ?? '',
                          style: const TextStyle(
                            fontSize: 12,
                            color: settingMuted,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Icon(
                    Icons.chevron_right_rounded,
                    color: settingMuted,
                    size: 25,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ====================================================
  // CONTACT / SETTINGS TILE
  // ====================================================

  Widget _buildContactTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Icon(icon, color: settingCharcoal),
        title: Text(
          title,
          style: const TextStyle(
            color: settingDark,
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: settingMuted, fontSize: 12),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: settingMuted),
        onTap: onTap,
      ),
    );
  }
}
