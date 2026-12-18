import 'dart:math' as math;

import 'barcode_screen.dart';
import '../../../ai/data/ai_client.dart';
import '../../../ai/data/ai_providers.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/food_item.dart';
import '../../data/models/meal_entry.dart';
import '../../data/services/calorie_lookup.dart';
import '../../domain/calorie_estimator.dart';
import '../../domain/diet_score.dart';
import '../../domain/modifiers.dart';
import '../../domain/drinks.dart';
import '../../domain/places.dart';
import '../../domain/plate.dart';
import '../../domain/portion.dart';
import '../../domain/food_matcher.dart';
import '../../domain/food_spelling.dart';
import '../../../../shared/utils/name_case.dart';
import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/services/database/repositories/catalog_repository.dart';
import '../../data/providers/meal_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../../shared/widgets/dialogs/delete_confirmation_dialog.dart';
import '../../../../shared/widgets/name_suggestions.dart';
import '../../../../shared/models/spending_entry.dart';
import '../../../../shared/services/database/repositories/spending_repository.dart';
import '../../../spending/data/spending_providers.dart';
import '../../../spending/presentation/add_spending_screen.dart';
import '../../../tidy/presentation/flag_sheet.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../../../shared/widgets/forms/time_wheel.dart';
import '../../../../shared/widgets/ui/ui.dart';
import 'sides_editor.dart';

import 'package:forui/forui.dart';

class AddMealScreen extends ConsumerStatefulWidget {
  final MealEntry? entry; // For editing existing entries
  final DateTime? date; // Day to log a new meal on (defaults to today)

  /// Adds a side to this meal: it takes the meal's day, time and source.
  final MealEntry? sideOf;

  const AddMealScreen({super.key, this.entry, this.date, this.sideOf});

  @override
  ConsumerState<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends ConsumerState<AddMealScreen> {
  late DateTime _date;

  /// A time picked here; until then an entry keeps its own, a new one now.
  TimeOfDay? _pickedTime;

  /// Whether it has a time at all: optional, as most meals aren't timed.
  late bool _hasTime = widget.entry?.timeKnown ?? false;
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _priceController = TextEditingController();
  final TextEditingController _caloriesController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final TextEditingController _brandController = TextEditingController();
  final FocusNode _brandFocus = FocusNode();

  /// Whether the user typed the brand; until then it follows the food.
  bool _brandEdited = false;

  /// What the food comes with, as edited here; null leaves the food's.
  List<String>? _sidesEdit;

  /// This meal's changes to those sides.
  late List<PlateChange> _changes = [...?widget.entry?.changes];

  /// How it was made this time; a new meal starts from the food's last.
  late List<String> _mods = [...?widget.entry?.mods];
  bool _modsEdited = false;

  /// Each food's modifiers the last time it was logged.
  Map<int, List<String>> _lastMods = const {};

  /// Sides any food comes with, offered as swaps.
  List<String> _sideNames = const [];

  /// The sides the food in the name box comes with.
  List<String> get _sides => _sidesEdit ?? _matcher.exact(_nameController.text)?.item.comesWith ?? const [];

  PlateChange? _changeFor(String side) => _changes.where((c) => !c.added && c.side.toLowerCase() == side.toLowerCase()).firstOrNull;

  /// Brands already used, for suggestions.
  List<String> _brands = const [];
  final FocusNode _nameFocus = FocusNode();
  String? _foodSource;

  /// Meal, snack or drink, for a food of its own; a side is its meal's
  /// kind unless it's a drink.
  late String _kind = widget.entry?.kind ?? widget.sideOf?.kind ?? MealKind.meal;

  /// Whether a drink had alcohol.
  late bool _alcohol = widget.entry?.alcohol ?? false;

  /// Whether meal, snack or drink was picked here; until then a new entry
  /// follows its food's last time, or a guess from the name.
  late bool _kindEdited = widget.entry != null;

  /// Each food's kind and alcohol the last time it was logged.
  Map<int, (String, bool)> _lastKind = const {};

  bool get _isSide => widget.sideOf != null || _sideOf != null;

  /// The meal this is a side of, by id; null for its own meal or snack.
  late int? _sideOf = widget.sideOf?.id ?? widget.entry?.sideOf;

  /// Where typed calories came from: 'off' after a lookup, else the user.
  String? _kcalSource;

  /// A looked-up value per serving, so the calories follow the quantity.
  double? _lookedUpPerServing;

  /// Waiting for the AI's estimate.
  bool _estimating = false;

  /// Whether the calories were typed or looked up on this screen; only
  /// then do they become the food's (editing an old meal shouldn't).
  bool _caloriesChanged = false;

  /// How big this meal was: scales the food's calories or the estimate, and
  /// is saved as this meal's calories when not regular.
  Portion _portion = Portion.regular;

  /// Health score categories ticked on this screen; null until touched.
  List<String>? _healthTags;

  /// Whether ticked categories become the food's, for every meal of it, or
  /// only this meal's. A meal tagged on its own opens as a one-off.
  late bool _rememberTags = widget.entry?.healthTags == null;

  /// What the health score uses: ticked here, else this meal's own, else
  /// the food's; null leaves it to the name.
  List<String>? get _currentTags => _healthTags ?? widget.entry?.healthTags ?? _matcher.exact(_nameController.text)?.item.healthTags;

  /// The user's foods, for suggestions; empty until loaded.
  FoodMatcher _matcher = FoodMatcher(const []);

  /// Spelling help: the bundled food words plus the user's own foods.
  FoodSpelling _spelling = FoodSpelling.empty();
  Map<String, int> _yourWords = const {};
  CalorieEstimator _estimator = CalorieEstimator(yourFoods: const [], reference: const []);
  List<FoodChoice> _usual = const [];

  /// Only the place is known, not the dish.
  late bool _placeOnly = widget.entry?.placeOnly ?? false;

  /// What's off about it, to fix later; null when not flagged.
  late String? _flag = widget.entry?.flag;

  /// Flags it, or changes or clears the flag. Saved at once, so it holds
  /// without saving the rest.
  Future<void> _editFlag() async {
    final result = await showFlagSheet(context, current: _flag);
    if (result == null || !mounted) return;
    await _setFlag(result.isEmpty ? null : result);
  }

  Future<void> _setFlag(String? flag) async {
    await ref.read(databaseProvider).setMealFlag(widget.entry!.id!, flag);
    if (!mounted) return;
    setState(() => _flag = flag);
    ref.invalidate(mealEntriesProvider(_date));
  }

  @override
  void initState() {
    super.initState();
    _date = dayOf(widget.entry?.date ?? widget.sideOf?.date ?? widget.date ?? DateTime.now());
    _nameController.text = widget.entry?.name ?? '';
    _quantityController.text = widget.entry?.quantity.toString() ?? '1';
    _priceController.text = widget.entry?.price == null ? '' : _formatPrice(widget.entry!.price!);
    _caloriesController.text = widget.entry?.calories?.toString() ?? '';
    _notesController.text = widget.entry?.notes ?? '';
    _foodSource = widget.entry?.foodSource ?? widget.sideOf?.foodSource;
    _nameController.addListener(
      () => setState(() {
        // A known food brings its brand, unless one was typed.
        if (!_brandEdited) _brandController.text = _matcher.exact(_nameController.text)?.item.brand ?? '';
        _followFoodMods();
        _followFoodKind();
      }),
    );
    _quantityController.addListener(
      () => setState(() {
        if (_lookedUpPerServing case final kcal?) _caloriesController.text = '${(kcal * _quantity).round()}';
      }),
    );
    _loadFoods();
  }

  Future<void> _loadFoods() async {
    final catalog = CatalogRepository(ref.read(databaseProvider));
    final foods = await catalog.foodsWithUses();
    final usual = widget.entry == null ? await catalog.usualFoods(_date) : const <FoodChoice>[];
    final lastMods = <int, List<String>>{};
    final lastKind = <int, (String, bool)>{};
    for (final r in await (await ref.read(databaseProvider).database).query(
      'meal_entries',
      columns: ['food_item_id', 'changes', 'kind', 'alcohol'],
      where: 'food_item_id IS NOT NULL',
      orderBy: 'date, time, id',
    )) {
      lastMods[r['food_item_id'] as int] = Plate.decodeMods(r['changes']);
      lastKind[r['food_item_id'] as int] = (MealKind.of(r['kind']), r['alcohol'] == 1);
    }
    if (mounted) {
      setState(() {
        _matcher = FoodMatcher(foods);
        _sideNames = {for (final f in foods) ...f.item.comesWith}.toList()..sort();
        _lastMods = lastMods;
        _followFoodMods();
        _lastKind = lastKind;
        _followFoodKind();
        _brands = {for (final f in foods) ?f.item.brand}.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        if (!_brandEdited) _brandController.text = _matcher.exact(_nameController.text)?.item.brand ?? '';
        // Your own words count most: a dish you log is spelt your way.
        _yourWords = FoodSpelling.countWords([
          for (final f in foods) ...[f.item.name, ...f.item.aliases],
        ], weight: 20);
        _spelling = FoodSpelling.empty().withWords(_yourWords);
        _estimator = CalorieEstimator(yourFoods: [for (final f in foods) f.item], reference: const []);
        _usual = usual;
      });
    }
    // The common foods table comes after: suggestions needn't wait for it.
    if (!mounted) return;
    ref.read(foodSpellingProvider.future).then((bundled) {
      if (mounted) setState(() => _spelling = bundled.withWords(_yourWords));
    }).ignore();
    final reference = await ref.read(referenceFoodsProvider.future);
    if (mounted && reference.isNotEmpty) {
      setState(() => _estimator = CalorieEstimator(yourFoods: [for (final f in foods) f.item], reference: reference));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _quantityController.dispose();
    _priceController.dispose();
    _caloriesController.dispose();
    _notesController.dispose();
    _brandController.dispose();
    _brandFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Fills the form from a known food: its name and, if none is typed yet,
  /// the price it was last logged at.
  void _choose(FoodItem food) {
    setState(() {
      _nameController.text = food.name;
      _nameController.selection = TextSelection.collapsed(offset: food.name.length);
      if (!_brandEdited) _brandController.text = food.brand ?? '';
      // A side that comes with its meal has no price to fill.
      if (_priceController.text.trim().isEmpty && food.lastPrice != null) {
        _priceController.text = _formatPrice(food.lastPrice!);
      }
    });
  }

  int get _quantity => switch (int.tryParse(_quantityController.text.trim())) {
    final n? when n > 0 => n,
    _ => 1,
  };

  /// The known food's calories for this quantity, when it has them.
  double? get _inheritedCalories => switch (_matcher.exact(_nameController.text)?.item.kcal) {
    final kcal? => kcal * _quantity,
    null => null,
  };

  /// A suggested calories-per-serving for a food that has none yet. Only
  /// for a new entry: editing an old meal never sets its food's calories.
  CalorieEstimate? get _estimate {
    final text = _nameController.text.trim();
    if (widget.entry != null || text.isEmpty || _inheritedCalories != null) return null;
    return _estimator.estimate(text);
  }

  /// Asks Open Food Facts (only when tapped; only the name is sent) and
  /// fills the calories from the match the user picks.
  /// The name with its brand in front, for lookups ("McDonald's McSpicy").
  String get _lookupName {
    final name = _nameController.text.trim();
    final brand = _brandController.text.trim();
    return brand.isEmpty || name.toLowerCase().contains(brand.toLowerCase()) ? name : '$brand $name';
  }

  Future<void> _lookUpCalories() async {
    final name = _lookupName;
    // Asked once; the sheet may rebuild while it waits.
    final results = ref.read(calorieLookupProvider).search(name);
    final picked = await showModalBottomSheet<CalorieMatch>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: FutureBuilder<List<CalorieMatch>>(
          future: results,
          builder: (context, snapshot) {
            final theme = Theme.of(context);
            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                    child: Text('Calories for “$name”', style: theme.textTheme.titleLarge),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      'From USDA FoodData Central (public domain, works offline) and Open Food Facts (ODbL). Estimates, not nutrition advice.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (snapshot.connectionState != ConnectionState.done)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (snapshot.hasError)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('No offline match, and Open Food Facts couldn’t be reached. Check the connection or type the calories.'),
                    )
                  else if (snapshot.data!.isEmpty)
                    const Padding(padding: EdgeInsets.all(20), child: Text('No matches. You can type the calories instead.'))
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final m in snapshot.data!)
                            ListTile(
                              title: Text(m.name),
                              subtitle: Text([?m.brand, ?m.serving, m.source == 'usda' ? 'USDA' : 'Open Food Facts'].join(' · ')),
                              trailing: Text('${m.kcal.round()} kcal\nper ${m.basis}', textAlign: TextAlign.right),
                              onTap: () => Navigator.pop(context, m),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final perServing = picked.basis == 'serving';
    setState(() {
      _caloriesChanged = true;
      if (perServing) {
        _lookedUpPerServing = picked.kcal;
        _caloriesController.text = '${(picked.kcal * _quantity).round()}';
        _kcalSource = picked.source;
      } else {
        // Per 100 g isn't a serving: a starting point for the user to adjust,
        // so it's saved as theirs.
        _lookedUpPerServing = null;
        _caloriesController.text = '${picked.kcal.round()}';
        _kcalSource = null;
      }
    });
    if (!perServing) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That’s per 100 g. Adjust it to what you had.')));
    }
  }

  /// Scans (or types) a packaged food's barcode, looks it up in Open Food
  /// Facts (only the number is sent) and fills the name and calories.
  Future<void> _scanBarcode() async {
    final messenger = ScaffoldMessenger.of(context);
    final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const BarcodeScreen()));
    if (code == null || !mounted) return;
    // A new scan's result replaces the last one's message.
    messenger.hideCurrentSnackBar();
    final CalorieMatch? match;
    try {
      match = await ref.read(calorieLookupProvider).byBarcode(code);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Couldn’t reach Open Food Facts. Check the connection and try again.')));
      return;
    }
    if (!mounted) return;
    if (match == null) {
      messenger.showSnackBar(SnackBar(content: Text('Open Food Facts doesn’t know $code yet. Type the name and calories instead.')));
      return;
    }
    final found = match;
    final perServing = found.basis == 'serving';
    setState(() {
      if (_nameController.text.trim().isEmpty) _nameController.text = found.name;
      if (_brandController.text.trim().isEmpty && found.brand != null) {
        _brandController.text = found.brand!;
        _brandEdited = true;
      }
      _caloriesChanged = true;
      _lookedUpPerServing = perServing ? found.kcal : null;
      _caloriesController.text = '${(perServing ? found.kcal * _quantity : found.kcal).round()}';
      _kcalSource = perServing ? found.source : null;
    });
    messenger.showSnackBar(
      SnackBar(content: Text(perServing ? 'From Open Food Facts: ${found.kcal.round()} kcal a serving.' : 'That’s per 100 g. Adjust it to what you had.')),
    );
  }

  /// Asks the user's AI model for one serving's calories (only when tapped;
  /// only the name is sent). Saved as an estimate, like the built-in ones.
  Future<void> _estimateWithAi(AiClient ai) async {
    final name = _lookupName;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _estimating = true);
    try {
      final estimate = await ai.estimateCalories(name);
      if (!mounted) return;
      if (estimate == null) {
        messenger.showSnackBar(const SnackBar(content: Text('The AI didn’t think that’s a food or drink.')));
        return;
      }
      setState(() {
        _caloriesChanged = true;
        _lookedUpPerServing = estimate.kcal;
        _caloriesController.text = '${(estimate.kcal * _quantity).round()}';
        _kcalSource = 'estimate';
      });
      final from = estimate.source == null ? 'AI estimate' : 'From ${estimate.source}';
      messenger.showSnackBar(SnackBar(content: Text('$from, for ${estimate.serving}. Adjust it if yours was different.')));
    } on AiException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _estimating = false);
    }
  }

  /// How healthy this meal is and why; opens to change what's in it.
  Widget _healthPanel(String name, String health) {
    final selected = (_currentTags ?? DietScore.detect(name)).toSet();
    final food = _matcher.exact(name)?.item.name ?? name.trim();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      title: Text(health),
      subtitle: const Text('What’s in it? Change it if the name doesn’t say'),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in DietScore.categories)
              FilterChip(
                label: Text(c.label),
                selected: selected.contains(c.key),
                onSelected: (on) => setState(() {
                  // From the state now, not when this chip was built.
                  final next = {...(_currentTags ?? DietScore.detect(_nameController.text))};
                  on ? next.add(c.key) : next.remove(c.key);
                  _healthTags = [
                    for (final c in DietScore.categories)
                      if (next.contains(c.key)) c.key,
                  ];
                }),
              ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Remember for $food'),
          subtitle: Text(_rememberTags ? 'Every $food counts this way' : 'Only this meal'),
          value: _rememberTags,
          onChanged: (v) => setState(() => _rememberTags = v),
        ),
      ],
    );
  }

  /// Whether other foods are sides of this one.
  bool get _hasSides {
    final id = widget.entry?.id;
    if (id == null) return false;
    final day = ref.read(mealEntriesProvider(_date)).value ?? const <MealEntry>[];
    return day.any((m) => m.sideOf == id);
  }

  /// Meal or snack, or for a side, which meal it goes with. An existing
  /// food can be made a side of another meal that day (logged apart before
  /// sides existed), unless it has sides of its own.
  /// A new entry is a drink, with or without alcohol, as its food was last
  /// time, or as its name reads; else what it was last time. Until picked.
  void _followFoodKind() {
    if (_kindEdited) return;
    final name = _nameController.text;
    final food = _matcher.exact(name)?.item;
    final last = _lastKind[food?.id];
    // A drink is the food's to say, once decided.
    final drink = food?.isDrink ?? (last != null ? last.$1 == MealKind.drink : Drinks.isDrink(name));
    if (drink) {
      _kind = MealKind.drink;
      _alcohol = food?.isDrink == true ? food!.alcohol : last?.$2 ?? Drinks.isAlcohol(name);
    } else if (_kind == MealKind.drink) {
      _kind = widget.sideOf?.kind ?? (last?.$1 ?? MealKind.meal);
      _alcohol = false;
    } else if (last != null && !_isSide) {
      _kind = last.$1;
    }
  }

  /// A new meal of a known food is made as it was last time, until changed.
  void _followFoodMods() {
    if (widget.entry != null || _modsEdited) return;
    _mods = [...?_lastMods[_matcher.exact(_nameController.text)?.item.id]];
  }

  /// How it was made: the picked modifiers, and a button for the rest.
  Widget _buildMods() {
    if (_nameController.text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final m in _mods)
            InputChip(
              label: Text(Modifier.labelOf(m)),
              onDeleted: () => setState(() {
                _modsEdited = true;
                _mods = [
                  for (final x in _mods)
                    if (x != m) x,
                ];
              }),
            ),
          TextButton.icon(onPressed: _pickMods, icon: const Icon(Icons.tune, size: 18), label: const Text('How it was made')),
        ],
      ),
    );
  }

  Future<void> _pickMods() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _ModsSheet(initial: _mods),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _modsEdited = true;
      _mods = picked;
    });
  }

  /// What the food comes with, each side tappable to swap or leave out.
  Widget _buildPlate() {
    if (_nameController.text.trim().isEmpty) return const SizedBox.shrink();
    final sides = _sides;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sides.isNotEmpty) ...[
            Text('Comes with', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final side in sides)
                  InputChip(
                    label: Text(switch (_changeFor(side)) {
                      null => side,
                      PlateChange(:final swapFor?) => '$swapFor instead of $side',
                      _ => 'No $side',
                    }),
                    selected: _changeFor(side) != null,
                    showCheckmark: false,
                    onPressed: () => _changeSide(side),
                  ),
              ],
            ),
          ],
          TextButton.icon(
            onPressed: _editSides,
            icon: Icon(sides.isEmpty ? Icons.add : Icons.edit_outlined, size: 18),
            label: Text(sides.isEmpty ? 'Comes with sides' : 'Change what it comes with'),
          ),
          // This time only, in the price: counts for calories and health.
          if (_changes.any((c) => c.added)) ...[
            Text('Also on the plate', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in _changes.where((c) => c.added))
                  InputChip(
                    label: Text(c.count > 1 ? '${c.count} × ${c.side}' : c.side),
                    deleteButtonTooltipMessage: 'Take ${c.side} off',
                    onDeleted: () => setState(() => _changes = [..._changes]..remove(c)),
                  ),
              ],
            ),
          ],
          TextButton.icon(onPressed: _addToPlate, icon: const Icon(Icons.add, size: 18), label: const Text('Add to the plate')),
        ],
      ),
    );
  }

  /// Something on the plate this time, in its price ("an extra egg"); one
  /// bought on its own is a line of its own instead.
  Future<void> _addToPlate() async {
    final typed = await _askText(
      title: 'Also on the plate',
      label: 'What else was on it',
      hint: 'e.g. Egg, or 2 Egg',
      helper: 'Counts for calories and health, in this meal’s price. Paid for on its own? Log it with Bought with instead.',
    );
    if (typed == null || typed.trim().isEmpty || !mounted) return;
    // "2 Egg" or "2x Egg" is two eggs.
    final counted = RegExp(r'^(\d{1,2})\s*[x×]?\s+(.+)$', caseSensitive: false).firstMatch(typed.trim());
    final count = math.max(1, int.tryParse(counted?.group(1) ?? '') ?? 1);
    final name = tidyName(counted?.group(2) ?? typed.trim());
    setState(() => _changes = [..._changes, PlateChange.added(name, count: count)]);
  }

  /// As usual, left out, or swapped for another side.
  Future<void> _changeSide(String side) async {
    final current = _changeFor(side);
    const other = '\u0000other';
    final swaps = [
      for (final s in _sideNames)
        if (!_sides.any((x) => x.toLowerCase() == s.toLowerCase())) s,
    ];
    final picked = await showModalBottomSheet<PlateChange?>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(side, style: Theme.of(context).textTheme.titleLarge),
              ),
              ListTile(
                leading: Icon(current == null ? Icons.radio_button_checked : Icons.radio_button_off),
                title: const Text('As usual'),
                onTap: () => Navigator.pop(context, PlateChange(side, swapFor: other)),
              ),
              ListTile(
                leading: Icon(current?.leftOut ?? false ? Icons.radio_button_checked : Icons.radio_button_off),
                title: const Text('Left out'),
                onTap: () => Navigator.pop(context, PlateChange(side)),
              ),
              for (final s in swaps)
                ListTile(
                  leading: Icon(current?.swapFor == s ? Icons.radio_button_checked : Icons.radio_button_off),
                  title: Text('$s instead'),
                  onTap: () => Navigator.pop(context, PlateChange(side, swapFor: s)),
                ),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: const Text('Something else instead…'),
                onTap: () => Navigator.pop(context, PlateChange(side, swapFor: '')),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    var change = picked;
    if (picked.swapFor == '') {
      final typed = await _askText(title: 'Instead of $side', label: 'What came instead', initial: current?.swapFor ?? '');
      if (typed == null || typed.trim().isEmpty || !mounted) return;
      change = PlateChange(side, swapFor: tidyName(typed));
    }
    setState(() {
      _changes = [
        for (final c in _changes)
          if (c.added || c.side.toLowerCase() != side.toLowerCase()) c,
      ];
      if (change.swapFor != other) _changes.add(change);
    });
  }

  /// Sets what this food usually comes with, for every meal of it.
  Future<void> _editSides() async {
    final food = _matcher.exact(_nameController.text)?.item.name ?? tidyName(_nameController.text);
    final typed = await showDialog<List<String>>(
      context: context,
      builder: (_) => SidesEditor(food: food, sides: _sides, known: _sideNames, tidy: tidyName),
    );
    if (typed == null || !mounted) return;
    setState(() {
      _sidesEdit = typed;
      _changes = [
        for (final c in _changes)
          if (c.added || _sidesEdit!.any((s) => s.toLowerCase() == c.side.toLowerCase())) c,
      ];
    });
  }

  Future<String?> _askText({required String title, required String label, String? hint, String? helper, String initial = ''}) => showDialog<String>(
    context: context,
    builder: (_) => _TextDialog(title: title, label: label, hint: hint, helper: helper, initial: initial),
  );

  /// The brand or chain, with ones already used suggested.
  Widget _buildBrand() {
    return RawAutocomplete<String>(
      textEditingController: _brandController,
      focusNode: _brandFocus,
      optionsBuilder: (value) {
        final typed = value.text.trim().toLowerCase();
        if (typed.isEmpty) return const [];
        return _brands.where((b) => b.toLowerCase().contains(typed) && b.toLowerCase() != typed).take(4);
      },
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) => TextField(
        controller: controller,
        focusNode: focusNode,
        decoration: const InputDecoration(labelText: 'Brand or chain (optional)', hintText: 'e.g. McDonald’s, Nando’s'),
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        onChanged: (_) => _brandEdited = true,
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final b in options)
                  ListTile(
                    dense: true,
                    title: Text(b),
                    onTap: () {
                      _brandEdited = true;
                      onSelected(b);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKind() {
    final day = ref.watch(mealEntriesProvider(_date)).value ?? const <MealEntry>[];
    final id = widget.entry?.id;
    final hasSides = id != null && day.any((m) => m.sideOf == id);
    // Closest in time first: a side came with the meal it was eaten with.
    final at = widget.entry?.time ?? DateTime.now();
    final mains = [
      for (final m in day)
        if (m.id != id && !m.isSide) m,
    ]..sort((a, b) => a.time.difference(at).abs().compareTo(b.time.difference(at).abs()));
    final clock = DateFormat.jm();
    final current = [
      for (final m in mains)
        if (m.id == _sideOf) m,
    ].firstOrNull;
    final theme = Theme.of(context);
    // Picking meal or snack makes it its own; a drink can go with a meal.
    void pick(String kind, {bool alone = false}) => setState(() {
      _kind = kind;
      _kindEdited = true;
      if (alone) _sideOf = null;
      if (kind != MealKind.drink) _alcohol = false;
    });
    return UiPanel(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('This was', style: uiText(15, FontWeight.w700, context.theme.colors.foreground)),
            const SizedBox(height: AppTheme.spacePulse2),
            if (widget.sideOf case final main?) ...[
              Text('Bought with ${main.name}', style: theme.textTheme.bodyMedium),
              const SizedBox(height: AppTheme.spacePulse2),
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse2,
                children: [
                  ChoiceChip(label: const Text('Food'), selected: _kind != MealKind.drink, onSelected: (_) => pick(main.kind)),
                  ChoiceChip(label: const Text('A drink'), selected: _kind == MealKind.drink, onSelected: (_) => pick(MealKind.drink)),
                ],
              ),
            ] else
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse2,
                children: [
                  ChoiceChip(
                    label: const Text('A meal'),
                    selected: _sideOf == null && _kind == MealKind.meal,
                    onSelected: (_) => pick(MealKind.meal, alone: true),
                  ),
                  ChoiceChip(
                    label: const Text('A snack'),
                    selected: _sideOf == null && _kind == MealKind.snack,
                    onSelected: (_) => pick(MealKind.snack, alone: true),
                  ),
                  // A drink can still go with a meal, below.
                  ChoiceChip(label: const Text('A drink'), selected: _kind == MealKind.drink, onSelected: (_) => pick(MealKind.drink)),
                ],
              ),
            if (_kind == MealKind.drink) ...[
              const SizedBox(height: AppTheme.spacePulse2),
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse2,
                children: [
                  ChoiceChip(label: const Text('No alcohol'), selected: !_alcohol, onSelected: (_) => setState(() => _alcohol = false)),
                  ChoiceChip(label: const Text('Alcoholic'), selected: _alcohol, onSelected: (_) => setState(() => _alcohol = true)),
                ],
              ),
            ],
            if (_nameController.text.trim().isNotEmpty) ...[
              const SizedBox(height: AppTheme.spacePulse2),
              Text(
                _kind == MealKind.drink
                    ? '${tidyName(_nameController.text)} is a drink wherever it’s logged.'
                    : _sideOf != null
                    ? 'Food, in the same sitting as the meal it was bought with.'
                    : 'Meal or snack is about when and how you ate; with a meal, a drink is still a drink.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (widget.sideOf == null && !hasSides && mains.isNotEmpty) ...[
              const SizedBox(height: AppTheme.spacePulse3),
              Text('Or bought with', style: theme.textTheme.titleSmall),
              Text(
                current == null
                    ? 'Its own price, eaten with something already logged (a drink from the next stall, an add-on): pick it, and they show together. If it came in that meal’s price, add it to that meal’s plate instead.'
                    : 'Bought with ${current.name}. Pick A meal or A snack above to make it its own again.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: AppTheme.spacePulse2),
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse2,
                children: [
                  for (final m in mains)
                    ChoiceChip(
                      label: Text(m.timeKnown ? '${m.name} · ${clock.format(m.time)}' : m.name),
                      selected: _sideOf == m.id,
                      onSelected: (on) => setState(() => _sideOf = on ? m.id : null),
                    ),
                ],
              ),
            ] else if (hasSides) ...[
              const SizedBox(height: AppTheme.spacePulse2),
              Text('Other things were bought with it, so it starts its own sitting.', style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatPrice(double price) => price == price.roundToDouble() ? price.toStringAsFixed(0) : price.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final text = _nameController.text;
    final estimate = _estimate;
    final c = context.theme.colors;
    final ink = DayTone.food.ink(context);
    final small = uiText(13, FontWeight.w400, c.mutedForeground);
    final known = _matcher.exact(text)?.item;
    final health = _placeOnly ? null : DietScore.describe(text, tags: _currentTags);

    // The calories that will count, said out loud rather than as a hint.
    final typedKcal = int.tryParse(_caloriesController.text.trim());
    final kcalLine = switch ((typedKcal, _inheritedCalories, estimate)) {
      (final _?, _, _) => _kcalSource == null ? 'Yours, for this meal' : 'Looked up',
      (null, final kcal?, _) => 'Using ${(kcal * _portion.factor).round()} kcal, ${known!.name}’s usual',
      (null, null, final e?) => 'Using ≈${(e.kcal * _quantity * _portion.factor).round()} kcal, an estimate ${e.basis}',
      _ when _placeOnly => 'About ${Places.typicalKcal.round()} kcal, a typical meal there',
      _ => text.trim().isEmpty ? 'Name it first, or type them' : 'Not known yet: type, look up or scan',
    };

    Widget panel(List<Widget> children) => UiPanel(
      // Its own Material, for the list tiles' ink.
      child: Material(
        type: MaterialType.transparency,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
    Widget heading(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(t, style: uiText(15, FontWeight.w700, c.foreground)),
    );
    const gap = SizedBox(height: 12);

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Text(switch ((widget.entry, _sideOf)) {
          (null, null) => 'Add Food',
          (null, _) => 'Bought With It',
          (_, null) => 'Edit Food',
          _ => 'Edit Food',
        }, style: uiText(18, FontWeight.w700, c.foreground)),
        actions: [
          if (widget.entry != null) ...[
            IconButton(
              icon: Icon(_flag == null ? Icons.outlined_flag : Icons.flag),
              tooltip: _flag == null ? 'Fix this later' : 'Flagged to fix',
              onPressed: _editFlag,
            ),
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _confirmDelete),
          ],
          TextButton(onPressed: _saveMeal, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _when(context),
          const SizedBox(height: 8),
          if (_flag case final flag?) ...[
            Container(
              decoration: BoxDecoration(color: Status.okay.color(context).withValues(alpha: .12), borderRadius: BorderRadius.circular(18)),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: Icon(Icons.flag, color: Status.okay.color(context)),
                  title: Text('To fix: $flag', style: uiText(14, FontWeight.w600, c.foreground)),
                  onTap: _editFlag,
                  trailing: TextButton(onPressed: () => _setFlag(null), child: const Text('Mark fixed')),
                ),
              ),
            ),
            gap,
          ],

          // What it was: the name, its suggestions, and the brand.
          panel([
            Focus(
              onFocusChange: (_) => setState(() {}),
              child: TextField(
                controller: _nameController,
                focusNode: _nameFocus,
                autofocus: widget.entry == null,
                style: uiText(18, FontWeight.w600, c.foreground),
                decoration: const InputDecoration(labelText: 'Meal Name', hintText: 'What did you eat?'),
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
              ),
            ),
            NameSuggestions<FoodItem>(
              text: text,
              focused: _nameFocus.hasFocus,
              matcher: _matcher,
              usual: _usual,
              trailing: (f) => f.lastPrice == null ? null : '\$${_formatPrice(f.lastPrice!)}',
              onChoose: (f) {
                _choose(f);
                _nameFocus.unfocus();
              },
              // Suggested in the style names are saved in.
              spelling: (text, {bool typing = false}) => switch (_spelling.correct(text, typing: typing)) {
                final fixed? => tidyName(fixed),
                null => null,
              },
              onCorrect: (name) => setState(() {
                _nameController.text = name;
                _nameController.selection = TextSelection.collapsed(offset: name.length);
              }),
            ),
            if (_sideOf == null && (_placeOnly || Places.isPlace(text)))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Just the place'),
                subtitle: Text(
                  _placeOnly
                      ? 'Counted as a typical meal there, about ${Places.typicalKcal.round()} kcal unless you give calories, and not scored for health'
                      : 'What did you have? Add it, or turn this on if you don’t remember',
                ),
                value: _placeOnly,
                onChanged: (v) => setState(() => _placeOnly = v),
              ),
            // How healthy, as it's typed; what's in it is changed below.
            if (health?.split(' · ') case [final score, ...final why])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    UiBadge(score, color: DayTone.food.ink(context)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(why.join(' · '), style: small, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
              ),
            if (!_placeOnly) ...[const SizedBox(height: 10), _buildBrand()],
          ]),
          gap,

          // Meal, snack, drink or a side: what a mistaken entry most often needs.
          _buildKind(),
          gap,

          // The numbers: how many, what it cost, and its calories.
          panel([
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 156, child: _quantityStepper(context)),
                const SizedBox(width: 12),
                Expanded(child: _priceField(context, known)),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _caloriesController,
              decoration: InputDecoration(
                labelText: 'Calories (optional)',
                // A known food's calories apply unless one is typed.
                hintText: switch ((_inheritedCalories, estimate)) {
                  (final kcal?, _) => '≈ ${(kcal * _portion.factor).round()} from ${known!.name}',
                  (_, final e?) => '≈ ${(e.kcal * _quantity * _portion.factor).round()} (estimate)',
                  _ => 'Enter calories',
                },
                // A new food gets this estimate unless something is typed.
                helperText: _inheritedCalories == null && estimate != null && _caloriesController.text.isEmpty
                    ? 'An estimate, ${estimate.basis}. Type your own to change it.'
                    : kcalLine,
                helperMaxLines: 2,
                suffixText: 'kcal',
              ),
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {
                _kcalSource = null;
                _lookedUpPerServing = null;
                _caloriesChanged = true;
              }),
            ),
            const SizedBox(height: 10),
            // Bigger or smaller than the usual serving.
            SegmentedButton<Portion>(
              showSelectedIcon: false,
              segments: [for (final p in Portion.values) ButtonSegment(value: p, label: Text(p.label))],
              selected: {_portion},
              onSelectionChanged: (s) => setState(() => _portion = s.first),
            ),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: text.trim().isEmpty ? null : _lookUpCalories,
                  icon: const Icon(Icons.search, size: 18),
                  label: const Text('Look up calories'),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _scanBarcode,
                  icon: const Icon(Icons.qr_code_scanner, size: 18),
                  label: Text(BarcodeScreen.canScan ? 'Scan barcode' : 'Barcode'),
                ),
                // Only when the user has set up their own AI model.
                if (ref.watch(aiClientProvider) case final ai?)
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: text.trim().isEmpty || _estimating ? null : () => _estimateWithAi(ai),
                    icon: _estimating
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: const Text('Estimate with AI'),
                  ),
              ],
            ),
          ]),
          gap,

          // Where it came from (one choice); a side is from where its meal was.
          if (!_isSide) ...[
            panel([
              heading('From'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(key: source, value: label) in FoodSource.labels.entries)
                    ChoiceChip(
                      label: Text(label),
                      selected: _foodSource == source,
                      showCheckmark: false,
                      selectedColor: DayTone.food.tint(context),
                      labelStyle: uiText(14, _foodSource == source ? FontWeight.w700 : FontWeight.w500, _foodSource == source ? ink : c.foreground),
                      onSelected: (on) => setState(() => _foodSource = on ? source : null),
                    ),
                ],
              ),
            ]),
            gap,
          ],

          // What's in it: its sides, how it was made, and its health.
          if (!_placeOnly && text.trim().isNotEmpty) ...[
            panel([heading('What’s in it'), if (_sideOf == null) _buildPlate(), _buildMods(), if (health != null) _healthPanel(text, health)]),
            gap,
          ],

          // Rarely needed, folded away to keep logging quick.
          UiPanel(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('Notes', style: uiText(15, FontWeight.w700, c.foreground)),
                subtitle: Text(
                  _notesController.text.trim().isEmpty ? 'Add a note' : _notesController.text.trim().split('\n').first,
                  style: small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                initiallyExpanded: widget.entry?.notes?.isNotEmpty ?? false,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  TextField(
                    controller: _notesController,
                    decoration: const InputDecoration(labelText: 'Notes (Optional)', hintText: 'Any additional details...'),
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
          ),

          if (widget.entry?.id != null) ...[
            const SizedBox(height: 8),
            Wrap(
              children: [
                // A side for this meal: McWings with the McFillet.
                if (_sideOf == null)
                  TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(sideOf: widget.entry))),
                    icon: const Icon(Icons.add),
                    label: const Text('Add a side to this'),
                  ),
                // Imported history mixes in group events and gifts; this moves
                // one out of food spending.
                TextButton.icon(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  onPressed: _moveToSpending,
                  icon: const Icon(Icons.celebration_outlined),
                  label: const Text('Not a meal: move to events & gifts'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// When it was eaten: the day and time, each tappable. A side is at its
  /// meal's time, so it says so instead.
  Widget _when(BuildContext context) {
    final c = context.theme.colors;
    final day = ref.watch(mealEntriesProvider(_date)).value ?? const <MealEntry>[];
    final main =
        widget.sideOf ??
        [
          for (final m in day)
            if (m.id == _sideOf) m,
        ].firstOrNull;
    final style = uiText(14, FontWeight.w600, c.foreground);
    Widget pill(IconData icon, String label, VoidCallback? onTap) => Semantics(
      button: onTap != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: DayTone.food.ink(context)),
              const SizedBox(width: 6),
              Text(label, style: style),
            ],
          ),
        ),
      ),
    );
    if (main != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: pill(Icons.link, 'With ${main.name}${main.timeKnown ? ' · ${DateFormat.Hm().format(main.time)}' : ''}', null),
      );
    }
    final time = _shownTime;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pill(Icons.calendar_today_outlined, DateFormat('EEE d MMM').format(_date), _pickDay),
        pill(time == null ? Icons.add : Icons.schedule, time == null ? 'Add time' : DateFormat.Hm().format(time), _pickTime),
        if (time != null)
          IconButton(
            tooltip: 'No time',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() {
              _hasTime = false;
              _pickedTime = null;
            }),
          ),
      ],
    );
  }

  /// The time shown: as picked, else the entry's; null when it has none.
  DateTime? get _shownTime {
    if (!_hasTime) return null;
    if (_pickedTime case final t?) return atTimeOfDay(_date, t.hour, t.minute);
    return widget.entry?.time;
  }

  Future<void> _pickDay() async {
    final today = dayOf(DateTime.now());
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: today);
    if (picked == null || !mounted || dayOf(picked) == _date) return;
    setState(() {
      _date = dayOf(picked);
      // A side goes with a meal on its own day.
      if (widget.sideOf == null) _sideOf = null;
    });
  }

  Future<void> _pickTime() async {
    final shown = _shownTime;
    final picked = await showTimeWheel(context, title: 'Eaten at', initial: TimeOfDay.fromDateTime(shown ?? DateTime.now()));
    if (picked != null && mounted) {
      setState(() {
        _pickedTime = picked;
        _hasTime = true;
      });
    }
  }

  /// How many, with − and + either side.
  Widget _quantityStepper(BuildContext context) {
    void step(int by) {
      final next = math.max(1, _quantity + by);
      _quantityController.text = '$next';
    }

    return Row(
      children: [
        IconButton(
          tooltip: 'One fewer',
          visualDensity: VisualDensity.compact,
          onPressed: _quantity > 1 ? () => step(-1) : null,
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: TextField(
            controller: _quantityController,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(labelText: 'Qty', hintText: '1', contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 14)),
            keyboardType: TextInputType.number,
          ),
        ),
        IconButton(tooltip: 'One more', visualDensity: VisualDensity.compact, onPressed: () => step(1), icon: const Icon(Icons.add)),
      ],
    );
  }

  /// The price. Something bought with a meal has its own; one that came
  /// in the meal's price belongs on that meal's plate instead.
  Widget _priceField(BuildContext context, FoodItem? known) {
    final last = known?.lastPrice;
    return TextField(
      controller: _priceController,
      decoration: InputDecoration(
        labelText: 'Price (optional)',
        hintText: 'Enter amount',
        prefixText: '\$ ',
        helperText: last != null && double.tryParse(_priceController.text.trim()) != last
            ? 'Last time \$${last.toStringAsFixed(2)}'
            : _isSide && _priceController.text.trim().isEmpty
            ? 'Came in the meal’s price? Add it to that meal’s plate instead.'
            : null,
        helperMaxLines: 2,
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (_) => setState(() {}),
    );
  }

  /// Turns this meal into an event or gift entry and removes the meal,
  /// after asking: the meal's food link, tags and calories don't carry over.
  Future<void> _moveToSpending() async {
    final meal = widget.entry!;
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move to events & gifts?'),
        content: Text('“${meal.name}” stops counting as food. Its amount moves; its food link, tags and calories don’t.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Move')),
        ],
      ),
    );
    if (ok != true) return;
    final SpendingEntry moved;
    try {
      moved = await SpendingRepository(container.read(databaseProvider)).moveMeal(
        meal.id!,
        SpendingEntry(
          date: meal.date,
          // Imported meals have a placeholder time; don't pass it on as real.
          time: meal.timeKnown ? meal.time : null,
          label: meal.name,
          amount: meal.price ?? 0,
          currency: meal.currency,
          notes: meal.notes,
          rawText: meal.rawText,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Couldn’t move it: $e')));
      return;
    }
    container.invalidate(mealEntriesProvider(dayOf(meal.date)));
    container.invalidate(todayMealEntriesProvider);
    container.invalidate(spendingProvider(dayOf(meal.date)));
    if (!mounted) return;
    // Straight into the new entry, to pick event or gift.
    await navigator.pushReplacement(MaterialPageRoute<void>(builder: (_) => AddSpendingScreen(entry: moved)));
  }

  Future<void> _saveMeal() async {
    // Validate inputs
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a meal name')));
      return;
    }

    // Price is optional (fruit, snacks and free food often have none).
    double? price;
    final priceText = _priceController.text.trim();
    if (priceText.isNotEmpty) {
      price = double.tryParse(priceText);
      if (price == null || price < 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a valid price')));
        return;
      }
    }

    // Keep the original time when editing; new meals use the current clock
    // time on the selected day.
    final now = DateTime.now();
    final day = ref.read(mealEntriesProvider(_date)).value ?? const <MealEntry>[];
    final main =
        widget.sideOf ??
        [
          for (final m in day)
            if (m.id == _sideOf) m,
        ].firstOrNull;
    // A side is at its meal's time; else the original time when editing.
    final kept = widget.entry?.time;
    final time =
        main?.time ??
        switch (_pickedTime) {
          final t? => atTimeOfDay(_date, t.hour, t.minute),
          // Moved to another day: the same clock time there.
          null when kept != null => atTimeOfDay(_date, kept.hour, kept.minute),
          null => atTimeOfDay(_date, now.hour, now.minute),
        };

    final quantityText = _quantityController.text.trim();
    final quantity = quantityText.isEmpty ? 1 : int.tryParse(quantityText) ?? 0;
    if (quantity < 1) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Quantity must be at least 1')));
      return;
    }

    // Parse calories (optional)
    int? calories;
    if (_caloriesController.text.trim().isNotEmpty) {
      calories = int.tryParse(_caloriesController.text.trim());
      if (calories == null || calories < 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter valid calories')));
        return;
      }
    }
    final teach = calories != null && _caloriesChanged;

    try {
      final db = ref.read(databaseProvider);

      // Link to the canonical food (by name or alias), adding a new one if
      // needed, and remember the price for next time.
      // Names are kept in one style, however they were typed.
      final name = tidyName(_nameController.text);
      final known = _matcher.exact(name)?.item;
      final estimate = calories == null && known?.kcal == null ? _estimate : null;
      // A small or large portion: this meal's own calories, the food's kept.
      var mealCalories = calories;
      if (calories == null && _portion != Portion.regular) {
        final base = known?.kcal == null ? (estimate == null ? null : estimate.kcal * quantity) : known!.kcal! * quantity;
        if (base != null) mealCalories = (base * _portion.factor).round();
      }
      // Changes to the usual sides: only ones the food still comes with.
      final sides = _sidesEdit ?? known?.comesWith ?? const <String>[];
      // What was added keeps its calories, worked out now when not known.
      double? kcalOf(String n) => _matcher.exact(n)?.item.kcal ?? _estimator.estimate(n)?.kcal;
      final changes = [
        for (final c in _changes)
          if (c.added)
            c.kcal != null
                ? c
                : PlateChange.added(
                    c.side,
                    count: c.count,
                    kcal: switch (kcalOf(c.side)) {
                      final k? => k * c.count,
                      null => null,
                    },
                  )
          else if (sides.any((s) => s.toLowerCase() == c.side.toLowerCase()))
            c,
      ];
      final mods = [..._mods];
      bool same<T>(List<T> a, List<T>? b) => a.length == (b?.length ?? 0) && a.every((x) => b!.contains(x));
      final changed = !same(changes, widget.entry?.changes) || !same(mods, widget.entry?.mods);
      final madeDifferently = changes.isNotEmpty || mods.isNotEmpty;
      // The plate's calories follow its changes, unless typed for this meal.
      if (madeDifferently || changed) {
        final perServing = known?.kcal ?? estimate?.kcal ?? (known == null ? null : _estimator.estimate(known.name)?.kcal);
        if (perServing != null && (calories == null || (!_caloriesChanged && changed))) {
          final change = Plate.kcalChange(changes, (n) => _matcher.exact(n)?.item.kcal ?? _estimator.estimate(n)?.kcal) + Modifier.kcalChange(mods);
          mealCalories = (math.max(0.0, perServing + change) * quantity * _portion.factor).round();
          if (!madeDifferently && _portion == Portion.regular) mealCalories = null;
        }
      }
      // Typed calories become the food's, per serving, for next time.
      final foodItemId = await CatalogRepository(db).saveFood(
        FoodItem(
          name: known?.name ?? name,
          lastPrice: price,
          // Left alone, the food keeps its brand; cleared, it loses it.
          brand: _brandEdited ? _brandController.text.trim() : null,
          // Else a food without calories starts from the estimate.
          kcal: teach ? calories / quantity : estimate?.kcal,
          kcalSource: teach ? _kcalSource ?? 'user' : (estimate == null ? null : 'estimate'),
        ),
      );

      // Ticked categories: the food's for every meal of it, or this meal's.
      final tags = _healthTags ?? widget.entry?.healthTags;
      if (tags != null && _rememberTags) await CatalogRepository(db).setFoodHealthTags(foodItemId, tags);
      if (_sidesEdit != null) await CatalogRepository(db).setComesWith(foodItemId, _sidesEdit!);
      // A drink is the food's, everywhere it's logged. An undecided food
      // logged as food is left for the move to the new model to decide.
      final drink = _kind == MealKind.drink;
      if (drink ? (known?.isDrink != true || known!.alcohol != _alcohol) : known?.isDrink == true) {
        await CatalogRepository(db).setDrink(foodItemId, drink: drink, alcohol: _alcohol);
      }

      // A changed plate's health: what a left-out side brought goes, a
      // swapped-in side's comes. Categories ticked for this meal win.
      List<String>? plateTags;
      // Modifiers add made lighter or richer.
      final hadChanges = (widget.entry?.changes.isNotEmpty ?? false) || (widget.entry?.mods.isNotEmpty ?? false);
      final plateDecides = _healthTags == null && (madeDifferently || hadChanges);
      if (plateDecides && madeDifferently) {
        final catalog = CatalogRepository(db);
        final food = await catalog.findFood(known?.name ?? name);
        final tagsOf = await catalog.sideTags([
          ...sides,
          for (final c in changes) ?c.swapFor,
          for (final c in changes)
            if (c.added) c.side,
        ]);
        final usual = food?.healthTags?.toSet() ?? Plate.usualTags(known?.name ?? name, sides, tagsOf);
        final plate = changes.isEmpty
            ? usual
            : Plate.changedTags(name: known?.name ?? name, usual: usual, sides: sides, changes: changes, tagsOf: tagsOf).toSet();
        final all = {...plate, ...Modifier.tags(mods)};
        plateTags = [
          for (final c in DietScore.categories)
            if (all.contains(c.key)) c.key,
        ];
      }

      final entry = MealEntry(
        id: widget.entry?.id,
        date: _date,
        time: time,
        name: known?.name ?? name,
        quantity: quantity,
        price: price,
        calories: mealCalories,
        // Legacy free-text tags on older meals are kept as they were.
        tags: widget.entry?.tags ?? const [],
        notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
        foodSource: main == null ? _foodSource : main.foodSource,
        foodItemId: foodItemId,
        currency: widget.entry?.currency ?? 'SGD',
        rawText: widget.entry?.rawText,
        // Untimed meals still keep when they were logged, for their order.
        timeKnown: main?.timeKnown ?? _hasTime,
        healthTags: plateDecides ? plateTags : (_rememberTags ? null : tags),
        kind: main == null || _kind == MealKind.drink ? _kind : main.kind,
        alcohol: _kind == MealKind.drink && _alcohol,
        changes: changes,
        mods: mods,
        sideOf: main?.id,
        flag: _flag,
        placeOnly: _placeOnly && _sideOf == null,
      );

      if (widget.entry == null) {
        await db.createMealEntry(entry);
      } else {
        await db.updateMealEntry(entry);
        // Its sides go with it, to its new day or time.
        final old = widget.entry!;
        if (main == null && (dayOf(old.date) != _date || old.time != time)) {
          for (final side in ref.read(mealEntriesProvider(dayOf(old.date))).value ?? const <MealEntry>[]) {
            if (side.sideOf == old.id) await db.updateMealEntry(side.copyWith(date: _date, time: time, timeKnown: entry.timeKnown));
          }
        }
        ref.invalidate(mealEntriesProvider(dayOf(old.date)));
      }

      // Refresh meal data for the entry's date
      final normalizedDate = DateTime(entry.date.year, entry.date.month, entry.date.day);
      ref.invalidate(mealEntriesProvider(normalizedDate));
      ref.invalidate(mealEntriesProvider(_date));
      ref.invalidate(todayMealEntriesProvider);
      ref.invalidate(foodCaloriesProvider);
      ref.invalidate(foodHealthTagsProvider);

      // True: saved (Tidy up keeps a change made here only then).
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: ${e.toString().split('\n').first}'), duration: const Duration(seconds: 5)));
      }
    }
  }

  Future<void> _confirmDelete() async {
    // Read before awaiting: ref can't be used once the screen is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDeleteConfirmationDialog(
      context: context,
      title: 'Delete Food',
      message: _hasSides ? 'Delete this? What was bought with it stays.' : 'Are you sure you want to delete this entry?',
    );
    if (!confirmed || widget.entry?.id == null) return;

    await container.read(databaseProvider).deleteMealEntry(widget.entry!.id!);
    container.invalidate(mealEntriesProvider(dayOf(widget.entry!.date)));
    container.invalidate(todayMealEntriesProvider);
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context, true);
    messenger.showSnackBar(const SnackBar(content: Text('Deleted'), duration: Duration(seconds: 2)));
  }
}

/// Built-in modifiers to tick, and a box for anything else.
class _ModsSheet extends StatefulWidget {
  const _ModsSheet({required this.initial});

  final List<String> initial;

  @override
  State<_ModsSheet> createState() => _ModsSheetState();
}

class _ModsSheetState extends State<_ModsSheet> {
  late final List<String> _mods = [...widget.initial];
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _addOther() {
    final typed = _other.text.trim();
    if (typed.isEmpty) return;
    setState(() {
      if (!_mods.any((m) => Modifier.labelOf(m).toLowerCase() == typed.toLowerCase())) _mods.add(typed);
      _other.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final custom = [
      for (final m in _mods)
        if (Modifier.of(m) == null) m,
    ];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How it was made', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('Each one moves the calories and health a little.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in Modifier.all)
                  FilterChip(
                    label: Text(m.label),
                    selected: _mods.contains(m.key),
                    onSelected: (on) => setState(() => on ? _mods.add(m.key) : _mods.remove(m.key)),
                  ),
                for (final m in custom) InputChip(label: Text(m), onDeleted: () => setState(() => _mods.remove(m))),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _other,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Something else',
                hintText: 'e.g. Extra chilli',
                suffixIcon: IconButton(icon: const Icon(Icons.add), tooltip: 'Add', onPressed: _addOther),
              ),
              onSubmitted: (_) => _addOther(),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () {
                  _addOther();
                  Navigator.pop(context, _mods);
                },
                child: const Text('Done'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A line of text to type, with Cancel and Done. Its controller is its
/// own, so it lasts as long as the dialog does, closing included.
class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.label, this.hint, this.helper, this.initial = ''});

  final String title;
  final String label;
  final String? hint;
  final String? helper;
  final String initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, helperText: widget.helper, helperMaxLines: 3),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Done')),
    ],
  );
}
