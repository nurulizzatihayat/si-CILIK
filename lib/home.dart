import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'database.dart';
import 'growth.dart'
    show completedAgeMonths, estimateGrowthZScore, formatMeasurementDate;
import 'reminders_page.dart';

class HomeScreen extends StatefulWidget {
  final String ownerId;
  final ValueChanged<int> onNavigate;
  final String? initialChildId;
  final ValueChanged<String>? onChildSelected;
  final bool visible;

  const HomeScreen({
    super.key,
    required this.ownerId,
    required this.onNavigate,
    this.initialChildId,
    this.onChildSelected,
    this.visible = true,
  });

  static const Color headerBlue = Color(0xFF1E88E5);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final DatabaseHelper db = DatabaseHelper.instance;

  List<Map<String, Object?>> children = [];
  Map<String, Object?>? selectedChild;
  Map<String, Object?>? latestMeasurement;

  bool loading = true;
  bool saving = false;
  String? error;
  double? haz;
  int _unreadReminderCount = 0;
  int _loadRequest = 0;

  @override
  void initState() {
    super.initState();
    loadChildren(selectId: widget.initialChildId);
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.ownerId != oldWidget.ownerId ||
        (widget.initialChildId != oldWidget.initialChildId &&
            (loading || selectedChild?['id'] != widget.initialChildId))) {
      loadChildren(selectId: widget.initialChildId);
    } else if (widget.visible && !oldWidget.visible) {
      loadChildren(selectId: widget.initialChildId, silent: true);
    }
  }

  void _selectChild(String id) {
    final onChildSelected = widget.onChildSelected;

    if (onChildSelected != null && widget.initialChildId != id) {
      onChildSelected(id);
    } else {
      loadChildren(selectId: id);
    }
  }

  // silent = refresh without showing the loading spinner.
  Future<void> loadChildren({String? selectId, bool silent = false}) async {
    if (!mounted) return;

    final request = ++_loadRequest;

    if (!silent) {
      setState(() {
        loading = true;
        error = null;
      });
    }

    try {
      final result = await db.getChildren(widget.ownerId);

      result.sort(
        (a, b) => (a['name'] ?? '').toString().toLowerCase().compareTo(
          (b['name'] ?? '').toString().toLowerCase(),
        ),
      );

      Map<String, Object?>? current;

      if (result.isNotEmpty) {
        current = result.firstWhere(
          (c) => c['id'] == selectId,
          orElse: () => result.firstWhere(
            (c) => c['id'] == selectedChild?['id'],
            orElse: () => result.first,
          ),
        );
      }

      List<Map<String, Object?>> measurements = [];

      if (current != null) {
        measurements = await db.getMeasurements(
          widget.ownerId,
          current['id'].toString(),
        );
      }

      measurements.sort((a, b) {
        final dateA =
            DateTime.tryParse((a['date'] ?? '').toString()) ?? DateTime(1900);

        final dateB =
            DateTime.tryParse((b['date'] ?? '').toString()) ?? DateTime(1900);

        return dateB.compareTo(dateA);
      });

      final newest = measurements.isNotEmpty ? measurements.first : null;

      double? calculatedHaz;

      if (current != null && newest != null) {
        final height = (newest['height'] as num?)?.toDouble();

        if (height != null && height > 0) {
          final csv = await rootBundle.loadString(
            'assets/who/growth_curves.csv',
          );

          calculatedHaz = calculateHaz(
            csv,
            current,
            height,
            (newest['date'] ?? '').toString(),
          );
        }
      }

      if (!mounted || request != _loadRequest) return;

      setState(() {
        children = result;
        selectedChild = current;
        latestMeasurement = newest;
        haz = calculatedHaz;
        loading = false;
        error = null;
      });

      final currentId = current?['id'];

      if (widget.initialChildId == null && currentId is String) {
        widget.onChildSelected?.call(currentId);
      }

      unawaited(_refreshUnreadCount());
    } catch (e) {
      debugPrint('Growth load failed: $e');

      if (!mounted || request != _loadRequest) return;

      // A failed background refresh keeps the data already on screen.
      if (silent && !loading && error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal mengemas kini data. Cuba lagi.')),
        );
        return;
      }

      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  /// Pull-to-refresh: reload without replacing the page with a spinner.
  Future<void> refresh() {
    return loadChildren(
      selectId: widget.initialChildId ?? selectedChild?['id']?.toString(),
      silent: true,
    );
  }

  Future<void> _openNotifications() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ReminderPage(
          ownerId: widget.ownerId,
          onOpenGrowth: (childId) {
            Navigator.of(context).pop();
            widget.onChildSelected?.call(childId);
            widget.onNavigate(1);
          },
        ),
      ),
    );
    await _refreshUnreadCount();
  }

  Future<void> _refreshUnreadCount() async {
    try {
      final count = await ReminderService.unreadCount(widget.ownerId);
      if (!mounted) return;
      setState(() => _unreadReminderCount = count);
    } catch (e) {
      debugPrint('Unread reminder count could not be loaded: $e');
    }
  }

  double? calculateHaz(
    String csv,
    Map<String, Object?> child,
    double height,
    String measurementDate,
  ) {
    final birth = DateTime.tryParse((child['birth'] ?? '').toString());
    final measuredAt = DateTime.tryParse(measurementDate);

    if (birth == null || measuredAt == null) return null;

    final months = completedAgeMonths(birth, measuredAt);

    if (months == null || months > 228) return null;

    final tableSex = normalizeSex(child['sex']) == 'boy' ? 'boys' : 'girls';
    final year = months <= 60 ? '2006' : '2007';

    final rows = <List<double>>[];

    for (final line in csv.split(RegExp(r'\r?\n'))) {
      final r = line.trim().split(',');

      if (r.length < 11) continue;
      if (r[0].trim() != 'height') continue;
      if (r[1].trim() != tableSex) continue;
      if (r[2].trim() != year) continue;

      final values = r.sublist(3, 11).map((v) => double.tryParse(v.trim()));

      if (values.any((v) => v == null)) continue;

      rows.add(values.cast<double>().toList());
    }

    if (rows.isEmpty) return null;

    return estimateGrowthZScore(rows, months, height);
  }

  String get ageText {
    if (selectedChild == null) return '';

    final birth = DateTime.tryParse((selectedChild!['birth'] ?? '').toString());

    if (birth == null) return 'Umur tidak diketahui';

    final months = completedAgeMonths(birth, DateTime.now());

    if (months == null) return 'Umur tidak diketahui';

    return '$months bulan';
  }

  /// Display label for the stored sex value ('boy'/'girl', which growth.dart
  /// expects). Older records saved as 'Lelaki'/'Perempuan' still show right.
  static String genderLabel(Object? sex) {
    return switch (normalizeSex(sex)) {
      'boy' => 'Lelaki',
      'girl' => 'Perempuan',
      _ => '',
    };
  }

  /// Maps any stored sex value to 'boy' or 'girl' (null if unknown).
  static String? normalizeSex(Object? sex) {
    return switch (sex?.toString().toLowerCase()) {
      'boy' || 'male' || 'lelaki' => 'boy',
      'girl' || 'female' || 'perempuan' => 'girl',
      _ => null,
    };
  }

  GrowthStatus get growthStatus {
    if (haz == null) return GrowthStatus.normal;
    if (haz! < -3) return GrowthStatus.severeStunting;
    if (haz! < -2) return GrowthStatus.stunting;

    return GrowthStatus.normal;
  }

  Future<void> openChildDialog({Map<String, Object?>? existing}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ChildFormDialog(existing: existing),
    );

    if (result == null || !mounted) return;

    if (existing != null && result['delete'] == true) {
      await deleteChild(existing);
      return;
    }

    setState(() => saving = true);

    try {
      if (existing == null) {
        final newId = await db.addChild(widget.ownerId, {
          'name': result['name'],
          'birth': result['birth'],
          'sex': result['sex'],
        });

        if (mounted) {
          _selectChild(newId);
        }
      } else {
        await db.updateChild(widget.ownerId, existing['id'].toString(), {
          'name': result['name'],
          'birth': result['birth'],
          'sex': result['sex'],
        });

        await loadChildren(selectId: existing['id'].toString());
      }
    } catch (e) {
      debugPrint('Child save failed: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal menyimpan maklumat anak: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  Future<void> deleteChild(Map<String, Object?> child) async {
    final id = child['id'].toString();
    final name = child['name']?.toString() ?? 'anak ini';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Padam $name?'),
        content: const Text(
          'Profil anak, semua rekod ukuran dan rekod nutrisi akan dipadam '
          'secara kekal. Tindakan ini tidak boleh dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Padam'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => saving = true);

    try {
      // Measurements and nutrition records go too (ON DELETE CASCADE).
      await db.deleteChild(widget.ownerId, id);
      if (!mounted) return;

      // Move the shared selection to another child so the other pages
      // don't keep pointing at the deleted one.
      final remaining = children.where((c) => c['id'] != id).toList();
      if (remaining.isNotEmpty) {
        _selectChild(remaining.first['id'].toString());
      } else {
        await loadChildren();
      }

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$name telah dipadam.')));
      }
    } catch (e) {
      debugPrint('Child delete failed: $e');

      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal memadam anak: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = selectedChild;
    final VoidCallback? onAddChild = saving ? null : () => openChildDialog();

    return Scaffold(
      backgroundColor: HomeScreen.headerBlue,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(
              onNotificationsTap: _openNotifications,
              unreadReminderCount: _unreadReminderCount,
            ),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Color(0xFFF5F8FC),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: Colors.red,
                                size: 42,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Gagal memuatkan data tumbesaran.',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              Text(error!, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () => loadChildren(
                                  selectId: selectedChild?['id']?.toString(),
                                ),
                                child: const Text('Cuba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: refresh,
                        child: SingleChildScrollView(
                          // Always scrollable so pull-to-refresh also works
                          // when the content is shorter than the screen.
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Pilih anak',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: onAddChild,
                                    icon: const Icon(Icons.add, size: 16),
                                    label: const Text('Tambah anak'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: HomeScreen.headerBlue,
                                    ),
                                  ),
                                ],
                              ),
                              if (children.isNotEmpty) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: children.map((c) {
                                    final selected =
                                        c['id'] == selectedChild?['id'];

                                    return ChoiceChip(
                                      label: Text(
                                        c['name']?.toString() ?? 'Anak',
                                      ),
                                      selected: selected,
                                      onSelected: (_) =>
                                          _selectChild(c['id'].toString()),
                                    );
                                  }).toList(),
                                ),
                              ] else ...[
                                const Text(
                                  'Belum ada profil anak',
                                  style: TextStyle(color: Colors.black54),
                                ),
                              ],

                              const SizedBox(height: 16),
                              if (child == null)
                                ProfileCard.empty(onAddPressed: onAddChild)
                              else
                                ProfileCard(
                                  name: child['name']?.toString() ?? '',
                                  age: ageText,
                                  gender: genderLabel(child['sex']),
                                  measurement: latestMeasurement,
                                  onEditPressed: () =>
                                      openChildDialog(existing: child),
                                ),
                              const SizedBox(height: 24),
                              const Text(
                                'Status pertumbuhan',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (latestMeasurement == null)
                                const _EmptyGrowthStatusCard()
                              else ...[
                                if (haz != null)
                                  GrowthStatusCard(
                                    title: growthStatus.title,
                                    description: growthStatus.description,
                                    haz: haz!,
                                    color: growthStatus.color,
                                  )
                                else
                                  const Text(
                                    'Status pertumbuhan tidak tersedia. Sila semak tarikh lahir, ukuran dan data pertumbuhan WHO.',
                                    style: TextStyle(color: Colors.black54),
                                  ),
                                const SizedBox(height: 12),
                                const RecommendedActionCard(
                                  message: 'Sediakan makanan berkhasiat dan pantau tumbesaran secara berkala. Dapatkan nasihat profesional kesihatan untuk penilaian lanjut.',
                                ),
                              ],
                              const SizedBox(height: 20),
                              const HomeCarousel(
                                images: [
                                  'assets/carousel/Tip Bantut.png',
                                  'assets/carousel/Tip KZM.png',
                                  'assets/carousel/Keperluan Tidur_.png',
                                  'assets/carousel/Keperluan Aktiviti Fizikal.png',
                                ],
                              ),
                              if (child != null) ...[
                                const SizedBox(height: 20),
                                GridView.count(
                                  crossAxisCount: 2,
                                  childAspectRatio: 1.6,
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12,
                                  children: [
                                    QuickActionButton(
                                      label: 'Progres Pertumbuhan',
                                      icon: Icons.bar_chart,
                                      color: const Color(0xFF1E88E5),
                                      onTap: () => widget.onNavigate(1),
                                    ),
                                    QuickActionButton(
                                      label: 'Pelan Nutrisi',
                                      icon: Icons.restaurant,
                                      color: const Color(0xFF2EA862),
                                      onTap: () => widget.onNavigate(2),
                                    ),
                                    QuickActionButton(
                                      label: 'Resipi Sihat',
                                      icon: Icons.menu_book,
                                      color: const Color(0xFF7E57C2),
                                      onTap: () => widget.onNavigate(3),
                                    ),
                                    QuickActionButton(
                                      label: 'Tetapan',
                                      icon: Icons.settings,
                                      color: const Color(0xFF607D8B),
                                      onTap: () => widget.onNavigate(4),
                                    ),
                                  ],
                                ),
                              ],
                              if (saving)
                                const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final VoidCallback onNotificationsTap;
  final int unreadReminderCount;

  const _Header({
    required this.onNotificationsTap,
    required this.unreadReminderCount,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Row(
        children: [
          const CircleAvatar(
            radius: 24,
            backgroundColor: Colors.white,
            child: Icon(Icons.eco, color: HomeScreen.headerBlue),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'siCILIK',
              style: TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Badge(
            isLabelVisible: unreadReminderCount > 0,
            backgroundColor: Colors.red,
            textColor: Colors.white,
            label: Text(
              unreadReminderCount > 99 ? '99+' : '$unreadReminderCount',
            ),
            child: IconButton(
              tooltip: 'Peringatan ukuran bulanan',
              onPressed: onNotificationsTap,
              icon: const Icon(Icons.notifications_none, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

enum GrowthStatus {
  normal(
    'Tidak bantut',
    'Ketinggian anak tidak berada dalam julat bantut.',
    Color(0xFF2E9E5B),
  ),
  stunting(
    'Bantut',
    'Ketinggian anak di bawah julat rujukan umur.',
    Color(0xFFD32F2F),
  ),
  severeStunting(
    'Bantut teruk',
    'Ketinggian anak jauh di bawah julat rujukan umur.',
    Color(0xFFB71C1C),
  );

  final String title;
  final String description;
  final Color color;

  const GrowthStatus(this.title, this.description, this.color);
}

// Growth status card

class GrowthStatusCard extends StatelessWidget {
  final String title;
  final String description;
  final double haz;
  final Color color;

  const GrowthStatusCard({
    super.key,
    required this.title,
    required this.description,
    required this.haz,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.accessibility_new, size: 44, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text.rich(
                    TextSpan(
                      text: 'Skor HAZ ',
                      children: [
                        TextSpan(
                          text: haz.toStringAsFixed(2),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    style: TextStyle(color: color, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 4),
                Text(description),
              ],
            ),
          ),
          Icon(Icons.info, size: 20, color: color),
        ],
      ),
    );
  }
}

class _EmptyGrowthStatusCard extends StatelessWidget {
  const _EmptyGrowthStatusCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F6FA),
        border: Border.all(color: const Color(0xFFD6E0E9)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.show_chart, size: 20, color: Colors.black54),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Belum ada rekod',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            'Status pertumbuhan akan dipaparkan selepas ukuran pertama direkodkan.',
            style: TextStyle(color: Color(0xFF40586E)),
          ),
        ],
      ),
    );
  }
}

// Measurement tile

class MeasurementTile extends StatelessWidget {
  final String label;
  final String value;
  final String subtitle;
  final Color? badgeColor;

  const MeasurementTile({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F8FC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE3EBF5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.black54,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          if (badgeColor != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: badgeColor!.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                subtitle,
                style: TextStyle(
                  color: badgeColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

// Quick action button

class QuickActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const QuickActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFE3F0FD),
      elevation: 1,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final artworkSize = (constraints.maxHeight * 0.82)
                .clamp(0.0, 90.0)
                .toDouble();
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  right: -artworkSize * 0.14,
                  bottom: -artworkSize * 0.17,
                  child: IgnorePointer(
                    child: Transform.rotate(
                      angle: 0.18,
                      child: Container(
                        width: artworkSize,
                        height: artworkSize,
                        alignment: const Alignment(-0.15, -0.15),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(
                          icon,
                          color: Colors.white,
                          size: artworkSize * 0.53,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      height: 1.15,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// Recommended action card

class RecommendedActionCard extends StatelessWidget {
  final String message;

  const RecommendedActionCard({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1CC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF3DC9A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.medical_services_outlined,
            size: 40,
            color: Color(0xFFE0A100),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tindakan yang disyorkan',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(message, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Profile card

class ProfileCard extends StatelessWidget {
  static const _accentColor = Color(0xFF155A9C);
  static const _accentBackground = Color(0xFFE3F0FD);

  final String? name;
  final String age;
  final String gender;
  final Map<String, Object?>? measurement;
  final VoidCallback? onEditPressed;
  final VoidCallback? onAddPressed;

  const ProfileCard({
    super.key,
    required String this.name,
    required this.age,
    required this.gender,
    this.measurement,
    this.onEditPressed,
  }) : onAddPressed = null;

  const ProfileCard.empty({super.key, required this.onAddPressed})
    : name = null,
      age = '',
      gender = '',
      measurement = null,
      onEditPressed = null;

  @override
  Widget build(BuildContext context) {
    final height = (measurement?['height'] as num?)?.toDouble();
    final weight = (measurement?['weight'] as num?)?.toDouble();
    final date = DateTime.tryParse(measurement?['date']?.toString() ?? '');
    final meters = (height ?? 0) / 100;
    final bmi = meters > 0 && weight != null
        ? weight / (meters * meters)
        : null;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (name case final String childName)
            _buildProfileHeader(childName)
          else
            _buildEmptyProfileHeader(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      const Text(
                        'Ukuran terakhir',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      if (date != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _accentBackground,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.calendar_today_outlined,
                                size: 14,
                                color: _accentColor,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  formatMeasurementDate(date, padDay: false),
                                  style: const TextStyle(
                                    color: _accentColor,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: MeasurementTile(
                          label: 'Tinggi',
                          value: height?.toStringAsFixed(1) ?? '—',
                          subtitle: 'cm',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: MeasurementTile(
                          label: 'Berat',
                          value: weight?.toStringAsFixed(1) ?? '—',
                          subtitle: 'kg',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: MeasurementTile(
                          label: 'BMI',
                          value: bmi?.toStringAsFixed(1) ?? '—',
                          subtitle: 'kg/m²',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyProfileHeader() => Container(
    color: _accentBackground,
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.person_outline, color: _accentColor),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Profil anak',
                style: TextStyle(
                  color: Color(0xFF173957),
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Tambah profil untuk mula memantau pertumbuhan anak.',
          style: TextStyle(color: Color(0xFF40586E)),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: onAddPressed,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Tambah anak'),
          style: FilledButton.styleFrom(
            backgroundColor: HomeScreen.headerBlue,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildProfileHeader(String childName) => Container(
    color: _accentBackground,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 2,
              child: Text(
                childName,
                style: const TextStyle(
                  color: Color(0xFF173957),
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 3,
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEditPressed,
                  icon: const Icon(Icons.edit, size: 16),
                  label: const Text('Kemas Kini Profil'),
                  style: TextButton.styleFrom(
                    foregroundColor: _accentColor,
                    backgroundColor: const Color(0xFFCFE5FA),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          [age, gender].where((text) => text.isNotEmpty).join(' · '),
          style: const TextStyle(color: Color(0xFF40586E)),
        ),
      ],
    ),
  );
}

/// Add/edit child form. It owns its TextEditingController so the controller
/// is only disposed once the dialog has fully closed (disposing it while the
/// close animation runs crashes when the keyboard is still open).
class _ChildFormDialog extends StatefulWidget {
  final Map<String, Object?>? existing;

  const _ChildFormDialog({this.existing});

  @override
  State<_ChildFormDialog> createState() => _ChildFormDialogState();
}

class _ChildFormDialogState extends State<_ChildFormDialog> {
  late final TextEditingController nameController;
  DateTime? birth;
  late String sex;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    nameController = TextEditingController(
      text: existing?['name']?.toString() ?? '',
    );
    birth = existing == null
        ? null
        : DateTime.tryParse(existing['birth']?.toString() ?? '');
    // Stored as 'boy'/'girl' (what growth.dart reads); shown in Malay.
    sex = _HomeScreenState.normalizeSex(existing?['sex']) ?? 'boy';
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;

    return AlertDialog(
      title: Text(isNew ? 'Tambah Anak' : 'Kemas Kini Anak'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Nama anak',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month),
              title: Text(
                birth == null
                    ? 'Pilih tarikh lahir'
                    : '${birth!.day}/${birth!.month}/${birth!.year}',
              ),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: birth ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );

                if (picked != null && mounted) {
                  setState(() => birth = picked);
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: sex,
              decoration: const InputDecoration(
                labelText: 'Jantina',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'boy', child: Text('Lelaki')),
                DropdownMenuItem(value: 'girl', child: Text('Perempuan')),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => sex = value);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        if (!isNew)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, {'delete': true}),
            child: const Text('Padam'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () {
            if (nameController.text.trim().isEmpty || birth == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Sila masukkan nama dan tarikh lahir.'),
                ),
              );
              return;
            }

            Navigator.pop(context, {
              'name': nameController.text.trim(),
              'birth':
                  '${birth!.year}-${birth!.month.toString().padLeft(2, '0')}-${birth!.day.toString().padLeft(2, '0')}',
              'sex': sex,
            });
          },
          child: Text(isNew ? 'Tambah' : 'Simpan'),
        ),
      ],
    );
  }
}

/// Auto-sliding carousel of tall infographic images, shown whole (no cropping).
class HomeCarousel extends StatefulWidget {
  final List<String> images;
  final Duration interval;

  const HomeCarousel({
    super.key,
    required this.images,
    this.interval = const Duration(seconds: 5),
  });

  @override
  State<HomeCarousel> createState() => _HomeCarouselState();
}

class _HomeCarouselState extends State<HomeCarousel> {
  final _controller = PageController();
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  // Restarted after every page change so a manual swipe gets a full interval.
  void _restartTimer() {
    _timer?.cancel();
    if (widget.images.length < 2) return;
    _timer = Timer(widget.interval, () {
      if (!mounted || !_controller.hasClients) return;
      _controller.animateToPage(
        (_page + 1) % widget.images.length,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);

    return Column(
      children: [
        // Images are 2:3 portrait; match that so they fill the slide exactly.
        AspectRatio(
          aspectRatio: 2 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LayoutBuilder(
              builder: (context, constraints) => PageView.builder(
                controller: _controller,
                itemCount: widget.images.length,
                onPageChanged: (i) {
                  setState(() => _page = i);
                  _restartTimer();
                },
                itemBuilder: (context, i) => ColoredBox(
                  color: Colors.white,
                  child: Image.asset(
                    widget.images[i],
                    fit: BoxFit.contain,
                    // Decode at display size; the source files are ~2 MB each.
                    cacheWidth: (constraints.maxWidth * dpr).round(),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < widget.images.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _page ? 20 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _page ? const Color(0xFF1E88E5) : Colors.black26,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
