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
      final anchor = measurementAnchor(measurements);

      items.add(
        ReminderItem(
          childId: childId,
          childName: child['name']?.toString() ?? 'Anak',
          nextDate: anchor == null ? null : nextMonthlyReminder(anchor),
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

  static DateTime? measurementAnchor(
    Iterable<Map<String, Object?>> measurements,
  ) {
    DateTime? anchor;
    DateTime? lastAddedAt;
    for (final measurement in measurements) {
      final date = DateTime.tryParse(measurement['date']?.toString() ?? '');
      if (date == null) continue;
      final addedAt = DateTime.tryParse(
        measurement['createdAt']?.toString() ?? '',
      );
      // Use creation time to identify the last addition, even if backdated.
      if (anchor == null ||
          (addedAt != null &&
              (lastAddedAt == null || addedAt.isAfter(lastAddedAt))) ||
          (addedAt == null && lastAddedAt == null && date.isAfter(anchor))) {
        anchor = date;
        lastAddedAt = addedAt;
      }
    }
    return anchor;
  }

  static DateTime nextMonthlyReminder(DateTime anchor, {DateTime? now}) {
    final instant = now ?? DateTime.now();
    final malaysiaNow = instant.toUtc().add(const Duration(hours: 8));
    final firstDueMonth = anchor.year * 12 + anchor.month;
    final currentMonth = malaysiaNow.year * 12 + malaysiaNow.month - 1;
    final month = firstDueMonth > currentMonth ? firstDueMonth : currentMonth;
    final candidate = reminderInMonth(anchor, month);
    return candidate.isAfter(instant)
        ? candidate
        : reminderInMonth(anchor, month + 1);
  }

  static DateTime reminderInMonth(DateTime anchor, int monthIndex) {
    final year = monthIndex ~/ 12;
    final month = monthIndex % 12 + 1;
    final lastDay = DateTime.utc(year, month + 1, 0).day;
    final day = anchor.day < lastDay ? anchor.day : lastDay;
    // 09:00 Malaysia is 01:00 UTC.
    return DateTime.utc(year, month, day, 1);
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

          return Localizations.override(
            context: context,
            locale: const Locale('ms'),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final reminder in reminders)
                  _ReminderCard(
                    reminder: reminder,
                    onOpenGrowth: () => widget.onOpenGrowth(reminder.childId),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  final ReminderItem reminder;
  final VoidCallback onOpenGrowth;

  const _ReminderCard({required this.reminder, required this.onOpenGrowth});

  String _formatTime(DateTime date) {
    final hour = date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour < 12 ? 'AM' : 'PM';
    return '${hour == 0 ? 12 : hour}:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final nextDate = reminder.nextDate?.toLocal();
    final hasMeasurement = nextDate != null;
    final localizations = MaterialLocalizations.of(context);
    final reminderText = nextDate == null
        ? 'Belum ada ukuran pertama. Tambah ukuran untuk mula menerima peringatan bulanan.'
        : 'Ukuran bulanan seterusnya: ${localizations.formatShortDate(nextDate)}, '
              '${_formatTime(nextDate)}';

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
              child: Text(reminderText),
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
