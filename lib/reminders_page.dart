import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'database.dart';

class ReminderItem {
  final String childId;
  final String childName;
  final DateTime? nextDate;

  const ReminderItem({
    required this.childId,
    required this.childName,
    required this.nextDate,
  });

  String get readToken {
    final date = nextDate;
    if (date == null) return '$childId|needs_first_measurement';
    return '$childId|${date.year}-${date.month}-${date.day}';
  }
}

class ReminderService {
  static String _readKey(String ownerId) => 'read_reminders_$ownerId';

  static Future<List<ReminderItem>> load(String ownerId) async {
    final db = DatabaseHelper.instance;
    final children = await db.getChildren(ownerId);
    final items = <ReminderItem>[];

    for (final child in children) {
      final childId = child['id']?.toString();
      if (childId == null) continue;

      final measurements = await db.getMeasurements(ownerId, childId);
      DateTime? firstAddedAt;

      for (final measurement in measurements) {
        final createdAt = DateTime.tryParse(
          measurement['createdAt']?.toString() ?? '',
        );
        if (createdAt != null &&
            (firstAddedAt == null || createdAt.isBefore(firstAddedAt))) {
          firstAddedAt = createdAt;
        }
      }

      items.add(
        ReminderItem(
          childId: childId,
          childName: child['name']?.toString() ?? 'Anak',
          nextDate: firstAddedAt == null
              ? null
              : nextMonthlyReminder(firstAddedAt),
        ),
      );
    }

    return items;
  }

  static Future<int> unreadCount(String ownerId) async {
    final items = await load(ownerId);
    final preferences = await SharedPreferences.getInstance();
    final readTokens = preferences.getStringList(_readKey(ownerId)) ?? [];
    return items.where((item) => !readTokens.contains(item.readToken)).length;
  }

  static Future<void> markRead(String ownerId, List<ReminderItem> items) async {
    final preferences = await SharedPreferences.getInstance();
    final readTokens = (preferences.getStringList(_readKey(ownerId)) ?? [])
        .toSet();

    for (final item in items) {
      readTokens.removeWhere((token) => token.startsWith('${item.childId}|'));
      readTokens.add(item.readToken);
    }

    await preferences.setStringList(_readKey(ownerId), readTokens.toList());
  }

  static DateTime nextMonthlyReminder(DateTime firstAddedAt) {
    final now = DateTime.now();
    var monthIndex = now.year * 12 + now.month - 1;

    DateTime dateInMonth(int index) {
      final year = index ~/ 12;
      final month = index % 12 + 1;
      final lastDay = DateTime(year, month + 1, 0).day;
      final day = firstAddedAt.day < lastDay ? firstAddedAt.day : lastDay;
      return DateTime(year, month, day, 9);
    }

    var nextDate = dateInMonth(monthIndex);
    if (!nextDate.isAfter(now)) {
      monthIndex++;
      nextDate = dateInMonth(monthIndex);
    }
    return nextDate;
  }
}

class ReminderPage extends StatefulWidget {
  final String ownerId;
  final ValueChanged<String> onOpenGrowth;

  const ReminderPage({
    super.key,
    required this.ownerId,
    required this.onOpenGrowth,
  });

  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage> {
  late final Future<List<ReminderItem>> _reminders = ReminderService.load(
    widget.ownerId,
  );

  @override
  void initState() {
    super.initState();
    _markLoadedItemsRead();
  }

  Future<void> _markLoadedItemsRead() async {
    try {
      final items = await _reminders;
      await ReminderService.markRead(widget.ownerId, items);
    } catch (e) {
      debugPrint('Could not mark reminders as read: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);

    return Scaffold(
      backgroundColor: const Color(0xFFF5F8FC),
      appBar: AppBar(
        title: const Text('Peringatan'),
        backgroundColor: const Color(0xFF1E88E5),
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<List<ReminderItem>>(
        future: _reminders,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const Center(child: Text('Peringatan tak dapat dimuatkan.'));
          }

          final reminders = snapshot.data ?? [];
          if (reminders.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada anak untuk dipantau. Tambah anak dahulu di halaman Utama.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final reminder in reminders)
                _ReminderCard(
                  reminder: reminder,
                  dateText: reminder.nextDate == null
                      ? null
                      : '${localizations.formatMediumDate(reminder.nextDate!)}, '
                            '${localizations.formatTimeOfDay(const TimeOfDay(hour: 9, minute: 0))}',
                  onOpenGrowth: () => widget.onOpenGrowth(reminder.childId),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  final ReminderItem reminder;
  final String? dateText;
  final VoidCallback onOpenGrowth;

  const _ReminderCard({
    required this.reminder,
    required this.dateText,
    required this.onOpenGrowth,
  });

  @override
  Widget build(BuildContext context) {
    final hasMeasurement = reminder.nextDate != null;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  hasMeasurement
                      ? Icons.notifications_active_outlined
                      : Icons.add_alert_outlined,
                  color: hasMeasurement
                      ? const Color(0xFF1E88E5)
                      : const Color(0xFFEF8C27),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    reminder.childName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 36),
              child: Text(
                hasMeasurement ? 'Ukuran bulanan seterusnya: $dateText' : 'Belum ada ukuran pertama. Tambah ukuran untuk mula menerima peringatan bulanan.',
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onOpenGrowth,
                icon: const Icon(Icons.show_chart_rounded),
                label: Text(
                  hasMeasurement ? 'Lihat progres' : 'Tambah ukuran pertama',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
