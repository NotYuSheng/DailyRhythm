import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import '../../features/journal/presentation/journal_screen.dart';
import '../../features/today/presentation/today_screen.dart';
import '../../features/health/data/health_sync_service.dart';
import '../../features/health/presentation/health_settings_card.dart';
import '../../shared/services/database/database_provider.dart';
import '../../features/metrics/presentation/screens/metrics_screen.dart';
import '../../features/settings/presentation/screens/settings_screen.dart';
import '../../features/whats_new/whats_new_screen.dart';
import 'app_nav_bar.dart';
import 'log_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    // Picks up new steps, sleep and workouts when sync is on.
    HealthSyncService(ref.read(databaseProvider)).syncIfEnabled().then((_) {
      if (mounted) invalidateHealth(ref);
    });
    // After an update, what it brought, once.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final notes = await WhatsNewScreen.unseen(ref.read(databaseProvider));
      if (notes.isEmpty || !mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => WhatsNewScreen(notes: notes)));
    });
  }

  static const _screens = [
    TodayScreen(),
    JournalScreen(),
    MetricsScreen(),
    SettingsScreen(),
  ];

  static const _tabs = [
    AppTab('Today', FLucideIcons.house),
    AppTab('Journal', FLucideIcons.bookOpen),
    AppTab('Insights', FLucideIcons.chartNoAxesColumn),
    AppTab('Me', FLucideIcons.userRound),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Keeps each tab's state (such as the day being viewed) when switching.
      body: IndexedStack(index: _currentIndex, children: _screens),
      bottomNavigationBar: AppNavBar(
        tabs: _tabs,
        index: _currentIndex,
        onAdd: () async {
          await showLogSheet(context, ref);
          // Logged from Insights: show it there at once.
          if (mounted && _currentIndex == 2) invalidateInsights(ref);
        },
        onTab: (index) {
          // Insights stays alive in the stack; refresh it for anything
          // logged since.
          if (index == 2 && _currentIndex != 2) invalidateInsights(ref);
          setState(() => _currentIndex = index);
        },
      ),
    );
  }
}
