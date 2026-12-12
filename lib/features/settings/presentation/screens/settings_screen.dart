import '../../../whats_new/whats_new_screen.dart';
import '../../../tidy/presentation/tidy_prompt.dart';
import '../../../tidy/presentation/tidy_screen.dart';
import '../../../ai/presentation/ai_settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../exercise/data/providers/effort_scale_provider.dart';
import '../../../exercise/domain/effort.dart';
import '../../../metrics/presentation/widgets/weekly_guide_section.dart';
import '../../../../core/app_version.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/palette.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../shared/services/export/export_service.dart';
import '../../../../shared/providers/common_providers.dart';
import '../../../sleep/data/providers/sleep_providers.dart';
import '../../../meals/data/providers/meal_providers.dart';
import '../../../exercise/data/providers/exercise_providers.dart';
import '../../../tags/data/providers/tag_providers.dart';
import '../../../tags/presentation/screens/tags_screen.dart';
import '../../../health/presentation/health_settings_card.dart';
import '../../../garden/data/garden_providers.dart';
import '../../../garden/data/plant_style_provider.dart';
import '../../../garden/domain/plant_ink.dart';
import '../../../spending/data/spending_providers.dart';
import '../../../metrics/data/providers/metrics_providers.dart';
import '../../../profile/presentation/profile_screen.dart';
import 'backup_settings_screen.dart';
import 'debug_database_screen.dart';

/// Where the app's code is published.
const sourceCodeUrl = 'github.com/NotYuSheng/DailyRhythm';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.spacePulse3),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.label_outline),
              title: const Text('Tags'),
              subtitle: const Text('Activities, symptoms and food sources'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TagsScreen())),
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Your profile'),
              subtitle: const Text('Age, height and weight for typical ranges'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('AI assistant'),
              subtitle: const Text('Optional: your own AI model for estimates'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AiSettingsScreen())),
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.new_releases_outlined),
                  title: const Text('What’s new'),
                  subtitle: const Text('Release notes, and updating older entries'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const WhatsNewScreen())),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('Tidy up entries'),
                  subtitle: const Text('Snacks, sides, brands and slips, for any dates'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TidyScreen())),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.event_repeat_outlined),
                  title: const Text('Monthly tidy-up'),
                  subtitle: const Text('Offer last month’s on Today in a month’s first week'),
                  value: ref.watch(tidyMonthlyProvider),
                  onChanged: (on) => ref.read(tidyMonthlyProvider.notifier).set(on),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          const HealthSettingsCard(),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Backup & Sync'),
                  subtitle: const Text('Google Drive backup'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const BackupSettingsScreen(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('Export Data'),
                  subtitle: const Text('Save all data as a zip of CSV files'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => _handleExportData(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.upload_outlined),
                  title: const Text('Import Data'),
                  subtitle: const Text('Load an export zip or CSV files'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => _handleImportData(context, ref),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(switch (appearance) {
                    Appearance.system => Icons.brightness_auto_outlined,
                    Appearance.light => Icons.light_mode_outlined,
                    Appearance.dark => Icons.dark_mode_outlined,
                    Appearance.time => Icons.schedule_outlined,
                  }),
                  title: const Text('Appearance'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Chips, which wrap on a narrow phone with large text.
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in Appearance.values)
                              ChoiceChip(
                                label: Text(a.label),
                                selected: appearance == a,
                                onSelected: (_) => ref.read(appearanceProvider.notifier).set(a),
                              ),
                          ],
                        ),
                        if (appearance == Appearance.time)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text('Light from 7am, dark from 7pm'),
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Colour'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 8,
                      children: [
                        for (final p in AppPalette.values)
                          _Swatch(
                            palette: p,
                            selected: ref.watch(paletteProvider) == p,
                            onTap: () => ref.read(paletteProvider.notifier).set(p),
                          ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.local_florist_outlined),
                  title: const Text('Plant style'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SegmentedButton<PlantStyle>(
                      showSelectedIcon: false,
                      segments: [for (final s in PlantStyle.values) ButtonSegment(value: s, label: Text(s.label))],
                      selected: {ref.watch(plantStyleProvider)},
                      onSelectionChanged: (s) => ref.read(plantStyleProvider.notifier).set(s.first),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.fitness_center_outlined),
                  title: const Text('Exercise effort'),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final s in EffortScale.values)
                              ChoiceChip(
                                label: Text(s.label),
                                selected: ref.watch(effortScaleProvider) == s,
                                onSelected: (_) => ref.read(effortScaleProvider.notifier).set(s),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${ref.watch(effortScaleProvider).about}. How hard an exercise felt counts too.'),
                        ),
                        const WeeklyTargetsPicker(),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Notifications'),
                  subtitle: const Text('Reminders and alerts'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    // TODO: Implement notifications
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: Column(
              children: [
                // Raw database viewer is for development builds only
                if (kDebugMode) ...[
                  ListTile(
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Debug Database'),
                    subtitle: const Text('View database contents'),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const DebugDatabaseScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1),
                ],
                ListTile(
                  leading: const Icon(Icons.info_outlined),
                  title: const Text('About'),
                  subtitle: Text('Version ${ref.watch(appVersionProvider).value ?? '…'}\nCreated by NotYuSheng'),
                  isThreeLine: true,
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    _showAboutDialog(context, ref.read(appVersionProvider).value ?? '');
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showAboutDialog(BuildContext context, String version) {
    showAboutDialog(
      context: context,
      applicationName: 'DailyRhythm',
      applicationVersion: version,
      applicationLegalese: 'Created by NotYuSheng\n© 2025–2026 DailyRhythm',
      children: [
        const SizedBox(height: AppTheme.spacePulse3),
        Text(
          'A local-first journal that grows a memory garden. Free, with no ads, no accounts and no tracking. '
          'Its code is public, so you can read every line, check what it does with your data, or build it yourself.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppTheme.spacePulse2),
        Row(
          children: [
            const Expanded(child: SelectableText(sourceCodeUrl)),
            IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () {
                Clipboard.setData(const ClipboardData(text: 'https://$sourceCodeUrl'));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copied')));
              },
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _handleExportData(BuildContext context) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Data'),
        content: const Text(
          'This will export all your data as a zip of CSV files. You choose where to save it next. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Export'),
          ),
        ],
      ),
    );

    // If user cancelled, return early
    if (confirmed != true) return;

    // Show loading dialog
    if (context.mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(AppTheme.spacePulse4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: AppTheme.spacePulse3),
                  Text('Exporting your data...'),
                ],
              ),
            ),
          ),
        ),
      );
    }

    try {
      final exportService = ExportService.instance;

      // Export all data - this opens the system save dialog
      final result = await exportService.exportAllData();

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show success message with location
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result == null
                  ? 'Export cancelled'
                  : 'Exported ${result.totalEntries} entries in ${result.fileCount} files',
            ),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show error message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _handleImportData(BuildContext context, WidgetRef ref) async {
    // Rows applied so far and the total; null until the file is read.
    final progress = ValueNotifier<(int, int)?>(null);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(AppTheme.spacePulse4),
            child: SizedBox(
              width: 240,
              child: ValueListenableBuilder(
                valueListenable: progress,
                builder: (context, value, _) {
                  final (done, total) = value ?? (0, 0);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LinearProgressIndicator(value: total == 0 ? null : done / total),
                      const SizedBox(height: AppTheme.spacePulse3),
                      Text(total == 0 ? 'Importing your data...' : 'Importing $done of $total entries'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );

    try {
      final exportService = ExportService.instance;

      // Opens a file picker, then imports in one transaction.
      final result = await exportService.importData(
        onProgress: (done, total) => progress.value = (done, total),
      );

      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Refresh every screen that shows imported data
      if (result != null) {
        for (final provider in [
          sleepEntriesProvider,
          mealEntriesProvider,
          moodEntryProvider,
          exerciseEntriesProvider,
          taskEntriesProvider,
          activityEntriesProvider,
          tagsByCategoryProvider,
          gardenDayProvider,
          gardenMonthProvider,
          gardenYearProvider,
          periodOverviewProvider,
          checkinProvider,
          momentsProvider,
          spendingProvider,
          todaySleepEntriesProvider,
          todayMealEntriesProvider,
          todayMoodEntryProvider,
          allTagsProvider,
          allTagCategoriesProvider,
        ]) {
          ref.invalidate(provider);
        }
        invalidateMetrics(ref);
      }

      final String message;
      if (result == null) {
        message = 'Import cancelled';
      } else if (!result.foundFiles) {
        message = 'No DailyRhythm export files found in that folder';
      } else {
        message = 'Imported ${result.imported} entries'
            '${result.duplicates > 0 ? ', skipped ${result.duplicates} already present' : ''}'
            '${result.invalid > 0 ? ', ${result.invalid} unreadable rows' : ''}';
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      // Close loading dialog
      if (context.mounted) {
        Navigator.pop(context);
      }

      // Show error message
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }
}

/// A colour theme to pick: its accent as a round swatch, ticked when chosen.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette, required this.selected, required this.onTap});

  final AppPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accent = palette.accent(brightness);
    return Semantics(
      button: true,
      selected: selected,
      label: '${palette.label} colour',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 30,
        child: SizedBox(
          width: 60,
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                    width: 2.5,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: selected ? Icon(Icons.check, size: 20, color: palette.onAccent(brightness)) : null,
              ),
              const SizedBox(height: 4),
              Text(palette.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}
