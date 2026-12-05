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
  late final Future<Map<String, dynamic>?> _userFuture = _loadCurrentUser();

  // ====================================================
  // GET CURRENT LOCAL ACCOUNT
  // ====================================================

  Future<Map<String, dynamic>?> _loadCurrentUser() async {
    final userId = await LocalAuthService.instance.getCurrentUserId();

    if (userId == null || userId.isEmpty) return null;

    return DatabaseHelper.instance.getUserById(userId);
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
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: settingBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: settingChip,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              color: settingCharcoal,
              size: 26,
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
                FutureBuilder<Map<String, dynamic>?>(
                  future: _userFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Text(
                        'Sedang memuatkan...',
                        style: TextStyle(fontSize: 14, color: settingMuted),
                      );
                    }

                    if (snapshot.hasError || snapshot.data == null) {
                      return const Text(
                        'Maklumat akaun tidak tersedia',
                        style: TextStyle(fontSize: 13, color: settingMuted),
                      );
                    }

                    final user = snapshot.data!;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user['name']?.toString() ?? 'Pengguna',
                          style: const TextStyle(
                            fontSize: 17,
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
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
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
