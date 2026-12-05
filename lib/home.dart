import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'database.dart';
import 'growth.dart' show completedAgeMonths, estimateGrowthZScore;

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
    } catch (e) {
      debugPrint('Growth load failed: $e');

      if (!mounted || request != _loadRequest) return;

      setState(() {
        error = e.toString();
        loading = false;
      });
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

    final sex = (child['sex'] ?? '').toString().toLowerCase();
    final tableSex = sex == 'boy' || sex == 'male' ? 'boys' : 'girls';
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

    final years = months ~/ 12;
    final remainingMonths = months % 12;

    if (years == 0) return '$months bulan';

    return '$months bulan';
  }

  GrowthStatus get growthStatus {
    if (haz == null) return GrowthStatus.normal;
    if (haz! < -3) return GrowthStatus.severeStunting;
    if (haz! < -2) return GrowthStatus.stunting;

    return GrowthStatus.normal;
  }

  Future<void> openChildDialog({Map<String, Object?>? existing}) async {
    final nameController = TextEditingController(
      text: existing?['name']?.toString() ?? '',
    );

    DateTime? birth = existing == null
        ? null
        : DateTime.tryParse(existing['birth']?.toString() ?? '');

    String sex = existing?['sex']?.toString() ?? 'boy';

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'Tambah Anak' : 'Edit Anak'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: "Nama Anak",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_month),
                      title: Text(
                        birth == null
                            ? 'Pilih tanggal lahir'
                            : '${birth!.day}/${birth!.month}/${birth!.year}',
                      ),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: dialogContext,
                          initialDate: birth ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime.now(),
                        );

                        if (picked != null) {
                          setDialogState(() {
                            birth = picked;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: sex,
                      decoration: const InputDecoration(
                        labelText: 'Jenis Kelamin',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'Lelaki', child: Text('Lelaki')),
                        DropdownMenuItem(value: 'Perempuan', child: Text('Perempuan')),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            sex = value;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (nameController.text.trim().isEmpty || birth == null) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Silakan masukkan nama dan tanggal lahir.',
                          ),
                        ),
                      );
                      return;
                    }

                    Navigator.pop(dialogContext, {
                      'name': nameController.text.trim(),
                      'birth':
                          '${birth!.year}-${birth!.month.toString().padLeft(2, '0')}-${birth!.day.toString().padLeft(2, '0')}',
                      'sex': sex,
                    });
                  },
                  child: Text(existing == null ? 'Tambah Anak' : 'Simpan'),
                ),
              ],
            );
          },
        );
      },
    );

    nameController.dispose();

    if (result == null || !mounted) return;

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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Unable to save child: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  Widget addChildCard() {
    return Card(
      elevation: 1,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: saving ? null : () => openChildDialog(),
        child: const Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: Color(0xFFE3F0FD),
                child: Icon(
                  Icons.person_add_alt_1,
                  color: HomeScreen.headerBlue,
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add Child',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Add another child to monitor their growth.',
                      style: TextStyle(color: Colors.black54, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Icon(Icons.add_circle_outline, color: HomeScreen.headerBlue),
            ],
          ),
        ),
      ),
    );
  }

  String _bmiText() {
    final height = (latestMeasurement?['height'] as num?)?.toDouble();
    final weight = (latestMeasurement?['weight'] as num?)?.toDouble();

    if (height == null || weight == null || height <= 0) return '--';

    final meters = height / 100;

    return (weight / (meters * meters)).toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HomeScreen.headerBlue,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _Header(),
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
                                'Tidak dapat memuat data pertumbuhan.',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              Text(error!, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () =>
                                    loadChildren(selectId: selectedChild?['id']?.toString()),
                                child: const Text('Cuba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (children.isNotEmpty) ...[
                              const Text(
                                'Pilih Anak',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: children.map((c) {
                                  final selected =
                                      c['id'] == selectedChild?['id'];

                                  return ChoiceChip(
                                    label: Text(
                                      c['name']?.toString() ?? 'Child',
                                    ),
                                    selected: selected,
                                    onSelected: (_) =>
                                        _selectChild(c['id'].toString()),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 16),
                              ProfileCard(
                                name: selectedChild?['name']?.toString() ?? '',
                                age: ageText,
                                gender: selectedChild?['sex']?.toString() ?? '',
                                onEditPressed: () {
                                  openChildDialog(existing: selectedChild);
                                },
                              ),
                            ] else ...[
                              const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(20),
                                  child: Text(
                                    'Anda belum menambahkan anak.',
                                    style: TextStyle(fontSize: 16),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 16),
                            addChildCard(),

                            if (selectedChild != null) ...[
                              const SizedBox(height: 24),
                              IntrinsicHeight(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: MeasurementTile(
                                        label: 'Tinggi',
                                        value:
                                            latestMeasurement?['height'] == null
                                            ? '--'
                                            : '${(latestMeasurement!['height'] as num).toStringAsFixed(1)} cm',
                                        subtitle: 'Latest',
                                      ),
                                    ),
                                    const VerticalDivider(width: 1),
                                    Expanded(
                                      child: MeasurementTile(
                                        label: 'Berat',
                                        value:
                                            latestMeasurement?['weight'] == null
                                            ? '--'
                                            : '${(latestMeasurement!['weight'] as num).toStringAsFixed(1)} kg',
                                        subtitle: 'Latest',
                                      ),
                                    ),
                                    const VerticalDivider(width: 1),
                                    Expanded(
                                      child: MeasurementTile(
                                        label: 'BMI',
                                        value: _bmiText(),
                                        subtitle: 'Calculated',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              const Text(
                                'Growth Status (Height-for-Age)',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (haz != null)
                                GrowthStatusCard(
                                  title: growthStatus.title,
                                  zScoreText:
                                      'Height-for-Age Z-score (HAZ): ${haz!.toStringAsFixed(1)}',
                                  rangeText: growthStatus.rangeText,
                                  color: growthStatus.color,
                                )
                              else
                                const Text(
                                  'Growth status is unavailable. Check the birth date, measurement and WHO growth data.',
                                  style: TextStyle(color: Colors.black54),
                                ),
                              const SizedBox(height: 12),
                              const RecommendedActionCard(
                                message:
                                    'Provide nutritious meals and monitor growth regularly. Consult a healthcare professional for further assessment.',
                              ),
                              const SizedBox(height: 20),
                              GridView.count(
                                crossAxisCount: 2,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                children: [
                                  QuickActionButton(
                                    label: 'Grafik Pertumbuhan',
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
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'siCILIK',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Aplikasi untuk melihat progres anak anda!',
                  style: TextStyle(color: Colors.white, fontSize: 13),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_none, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

enum GrowthStatus {
  normal(
    'Normal Growth',
    'Within normal range (HAZ ≥ -2 SD)',
    Color(0xFF2E9E5B),
  ),
  stunting(
    'Stunting Detected',
    'Below -2 SD (Stunting range)',
    Color(0xFFD32F2F),
  ),
  severeStunting(
    'Severe Stunting Detected',
    'Below -3 SD (Severe stunting range)',
    Color(0xFFB71C1C),
  );

  final String title;
  final String rangeText;
  final Color color;

  const GrowthStatus(this.title, this.rangeText, this.color);
}

// Growth status card

class GrowthStatusCard extends StatelessWidget {
  final String title;
  final String zScoreText;
  final String rangeText;
  final Color color;

  const GrowthStatusCard({
    super.key,
    required this.title,
    required this.zScoreText,
    required this.rangeText,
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
                Text(
                  zScoreText,
                  style: TextStyle(color: color, fontWeight: FontWeight.w600),
                ),
                Text(rangeText),
              ],
            ),
          ),
          Icon(Icons.info, size: 20, color: color),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.black54, fontSize: 14),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
            style: const TextStyle(color: Colors.black45, fontSize: 13),
          ),
      ],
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
      color: Colors.white,
      elevation: 1,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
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
  final String name;
  final String age;
  final String gender;
  final VoidCallback? onEditPressed;

  const ProfileCard({
    super.key,
    required this.name,
    required this.age,
    required this.gender,
    this.onEditPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const CircleAvatar(
          radius: 36,
          backgroundColor: Color(0xFFD6E6F7),
          child: Icon(Icons.person, size: 40, color: Color(0xFF1E88E5)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(age, style: const TextStyle(color: Colors.black54)),
              Text(gender, style: const TextStyle(color: Colors.black54)),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onEditPressed,
          icon: const Icon(Icons.edit, size: 16),
          label: const Text('Edit Profile'),
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFF1E88E5),
            backgroundColor: const Color(0xFFE3F0FD),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        ),
      ],
    );
  }
}
