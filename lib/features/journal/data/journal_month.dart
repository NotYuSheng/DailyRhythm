import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/services/database/database_provider.dart';
import '../../../shared/services/database/repositories/journal_repository.dart';
import '../../garden/data/garden_repository.dart';
import '../../garden/domain/garden_day.dart';
import 'models/journal_entry.dart';

/// A day in the journal: what was logged, and its moments.
class JournalDay {
  const JournalDay(this.log, this.moments);

  final DayLog log;
  final List<JournalEntry> moments;

  DateTime get date => log.date;
}

/// Every day of [month], first to last.
final journalMonthProvider = FutureProvider.family<List<JournalDay>, DateTime>((ref, month) async {
  final db = ref.watch(databaseProvider);
  final start = DateTime(month.year, month.month), end = DateTime(month.year, month.month + 1, 0);
  final logs = await GardenRepository(db).logsInRange(start, end);
  final moments = await JournalRepository(db).inRange(start, end);
  return [
    for (final l in logs)
      JournalDay(l, [for (final m in moments) if (m.date.year == l.date.year && m.date.month == l.date.month && m.date.day == l.date.day) m]),
  ];
});
