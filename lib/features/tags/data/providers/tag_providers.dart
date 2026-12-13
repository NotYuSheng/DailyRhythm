import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/models/activity_entry.dart';
import '../models/tag.dart';

/// All tags provider
final allTagsProvider = FutureProvider<List<Tag>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getAllTags();
});

/// All tag categories provider
final allTagCategoriesProvider = FutureProvider<List<TagCategory>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getAllTagCategories();
});

/// How often each tag is used (activities and moments), by tag id
final tagUseCountsProvider = FutureProvider<Map<int, int>>((ref) async {
  final db = ref.watch(databaseProvider);
  return db.getTagUseCounts();
});

/// When each tag was last on a day or a moment.
final tagLastUsedProvider = FutureProvider<Map<int, DateTime>>((ref) async {
  final db = await ref.watch(databaseProvider).database;
  final rows = await db.rawQuery('''
    SELECT tag_id, MAX(date) AS last FROM (
      SELECT tagId AS tag_id, date FROM activity_entries
      UNION ALL SELECT t.tag_id, j.date FROM journal_entry_tags t JOIN journal_entries j ON j.id = t.entry_id
    ) GROUP BY tag_id
  ''');
  return {
    for (final r in rows)
      if (DateTime.tryParse(r['last'] as String? ?? '') case final d?) r['tag_id'] as int: d,
  };
});

/// Tags by category provider
final tagsByCategoryProvider = FutureProvider.family<List<Tag>, String>((ref, category) async {
  final db = ref.watch(databaseProvider);
  return db.getTagsByCategory(category);
});

/// Activity entries provider for a specific date
final activityEntriesProvider = FutureProvider.family<List<ActivityEntry>, DateTime>((ref, date) async {
  final db = ref.watch(databaseProvider);
  return db.getActivityEntriesByDate(date);
});
