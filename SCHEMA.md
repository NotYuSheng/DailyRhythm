# Database schema

SQLite via sqflite. `DatabaseService.schemaVersion` is the current version; every
upgrade path is covered by `test/database/migration_test.dart`, which also checks an
upgraded database matches a fresh install.

## v13

Additive: no existing table or column is removed, so current screens keep working
while the garden UI is built.

### New tables

| Table | Purpose | Key columns |
|---|---|---|
| `day_checkins` | Quick daily ratings relative to a usual day, plus the garden's "today was mostly…" override | `date` (unique), `energy`, `stress`, `focus` (−2…+2, nullable), `plant_override` |
| `journal_entries` | Moments: free text with an optional mood of their own | `date`, `time` (nullable), `text`, `mood` (1–5, nullable), `source` (`app` / `daylio`) |
| `journal_entry_tags` | Activities/symptoms a moment is about | `entry_id`, `tag_id` |
| `food_items` | Canonical foods for autocomplete and calories | `name` (unique), `aliases` (JSON), `kcal`, `kcal_source`, `last_price` |
| `exercise_items` | Canonical exercises | `name` (unique), `aliases` (JSON), `category` (`strength` / `cardio` / `mobility`) |
| `health_metrics` | One value per day, metric and source (narrow table, so optional and irregular data fits) | `date`, `metric`, `value`, `source` — unique on (date, metric, source) |
| `health_workouts` | Workouts from Garmin / Health Connect / HealthKit | `start`, `type`, `duration_min`, `distance_km`, `kcal`, `avg_hr`, `max_hr`, `source` |
| `daylio_raw` | Original Daylio entries, kept verbatim so any parse can be redone | `date`, `logged_time`, `mood`, `activities`, `note` |

### New columns

| Table | Columns |
|---|---|
| `meal_entries` | `food_source` (takeout, fast_food, homemade, free, restaurant, food_court, delivery), `food_item_id`, `currency` (default SGD), `raw_text`, `time_known` (0 for Daylio meals, which have no time) |
| `exercise_entries` | `exercise_item_id`, `raw_text` |
| `tags` | `kind`: `activity`, `symptom` or `food_source` |
| `activity_entries` | `severity` (1–3, symptoms only, nullable) |

Indexes on `date` for every dated table (import duplicate checks were full scans).

### Metric names in `health_metrics`

`steps`, `resting_hr`, `active_kcal`, `intensity_minutes`, `stress_avg`, `stress_max`,
`body_battery_high`, `body_battery_low`, `body_battery_charged`, `body_battery_drained`,
`respiration_waking`, `sleep_minutes`, `sleep_deep_minutes`, `sleep_light_minutes`,
`sleep_rem_minutes`, `sleep_awake_minutes`, `sleep_score`, `sleep_stress_avg`, `hrv`,
`hrv_baseline_low`, `hrv_baseline_high`, `sleep_hr`, `sleep_respiration`, `spo2`,
`skin_temp_c`, `weight_kg` (logged in the app, source `manual`). Sources: `garmin_export`, `health_connect`, `healthkit`, `manual`; when
several exist for a day the app prefers garmin_export > health_connect/healthkit > manual.

### Not stored

The garden plant for a day is derived (from that day's activity tags, sleep, movement
and moments), not stored, so it always reflects edits. Only the user's override is
stored, in `day_checkins.plant_override`.

## v14

| Table | Purpose | Key columns |
|---|---|---|
| `spending_entries` | Money spent on something that isn't a meal: group events (farewells, KTV, weddings) and gifts. Kept apart so food spending means food | `date`, `time`, `label`, `amount`, `currency`, `category` (`event` / `gift` / `other`), `raw_text` |

An imported meal that was really an event can be moved here from the meal
screen ("Not a meal: move to events & gifts").

## v15

Additive: `health_tags` (TEXT, nullable) on `food_items` and `meal_entries`. The health
score's categories the user chose: comma-separated keys (`fried`, `fast_food`, `sweet`,
`processed`, `rich`, `vegetables`, `steamed_or_soup`, `fish_or_lean_protein`, `fruit`),
`''` for none, `NULL` when not set. A meal's own tags win, then its food's, then the
rules on the name (`meals/domain/diet_score.dart`). Exported as a `Health Tags` column
(`;`-separated, `none` for none).

## v16

Data only: activity tags whose names read as chores (bedsheets, laundry, cleaning,
groceries, dishes, vacuuming, ironing, tidying, mopping, trash, decluttering) move to a
`Chores` group, added to `tag_categories` when any moved
(`shared/services/database/schema_v16.dart`).

## v17

Data only (`shared/services/database/schema_v17.dart`):
- **Deleted:** the activity tags `Woke Up Early`, `Slept Early`, `Intense Exercise` and `Nap`, along with their `activity_entries` and `journal_entry_tags` rows. Bedtimes, exercise effort and the sleep log now cover them. New installs no longer seed `Intense Exercise`.
- **Moved:** activity tags whose names read as appointments or one-offs (haircut, barber, salon, dentist, doctor, clinic, check-up, appointment, cab, taxi) go to an `Appointments` group, added to `tag_categories` when any moved.

## v18

Data only (`shared/services/database/schema_v18.dart`):
- **Tidied names:** food and exercise names, on both the catalog items and the entries, get one style, Title Case (`shared/utils/name_case.dart`). Brand-style capitals (KFC, McChicken) and words with digits stay as typed. Two items whose tidied names match are merged: entries move to the earlier one, and the other's name becomes an alias.
- **Unused items removed:** `food_items` and `exercise_items` that no entry uses are deleted. From now on, editing or deleting an entry removes an item nothing uses any more; on a rename, its name is kept as an alias of the new one.

## v19

Additive: `sort_order` (INTEGER, nullable) on `meal_entries`. The day's meals in the order the user dragged them on Today. Meals without one come after, in the order they were added. Not exported: an import keeps the order meals were added.

## v20

Additive (`shared/services/database/schema_v20.dart`): on `meal_entries`,
- `kind` (TEXT, `meal` or `snack`, default `meal`): food already logged is a meal.
- `side_of` (INTEGER, nullable): the id of the meal this came with as a side (McWings with a McFillet), indexed. A side takes its meal's day, time and kind, and moves with it; deleting a meal deletes its sides. Sides don't have sides.

A meal's cost is its main and sides together; snacks are counted apart. Exported as `Kind` and `Side Of` (the exported id of the meal); import links sides once every meal is in.

## v21

Additive (`shared/services/database/schema_v21.dart`): `rpe` (INTEGER, nullable) on `exercise_entries`, how hard it felt on Borg's CR10 scale (1–10), picked as Easy 3, Moderate 5, Hard 7, Very hard 9, All out 10. It scales the entry's effort points by `rpe / 5` (40%–200%). Exported as `RPE`. The effort scale (Starting out / Standard / Athlete) is a preference, not stored here.

## v22

Additive (`shared/services/database/schema_v22.dart`): `brand` (TEXT, nullable) on `food_items`, the brand or chain a food is from ("McDonald's"), null for a generic dish. Calorie lookups and the AI estimate put it before the name. Exported as `Brand`, the last column of `food_items.csv`; on import a known food takes it only when it has none.

## v23

Additive (`shared/services/database/schema_v23.dart`):

- `food_items.comes_with` (TEXT, JSON list, nullable): the sides a food usually comes with ("Fries", "Coleslaw"). Its calories and price are for that plate as usual, so meals logged before it was set need nothing. Setting it folds the sides' health categories into a food whose health is left to its name. Exported as `Comes With` (`;`-separated).
- `meal_entries.changes` (TEXT, JSON list, nullable): one meal's changes to those sides, `{"side": "Fries", "for": "Corn"}` for a swap and `{"side": "Coleslaw"}` for one left out. The meal's calories and health tags are worked out from them when saved. Exported as `Changes`.

Extras (double coleslaw) stay sides of their own (`side_of`).

The same `changes` list holds how a meal was made, `{"mod": "less_sugar"}`: a built-in modifier key (`features/meals/domain/modifiers.dart`, each with a rough calorie change and "made lighter" or "made richer" for health) or a label the user typed, which changes nothing. No schema change.

## v24

Additive (`shared/services/database/schema_v24.dart`): `learning_entries`, something learnt. `what` (TEXT NOT NULL, one line), optional reflection `so_what` and `now_what`, `topic` (TEXT, free text suggested from ones used), `how` (`work` on the job, `deliberate`, or `conversation` from someone), `minutes` (INTEGER) and `rpe` (1–10, the exercise scale). Indexed by `date`. Exported as `learning_entries.csv`; duplicates are the same day, time and text.

## v25

`shared/services/database/schema_v25.dart`:

- `meal_entries.kind` may now be `drink` as well as `meal` and `snack`. A drink logged with a meal is a side that stays a drink when its meal's kind changes.
- `meal_entries.alcohol` (INTEGER 0/1, default 0): whether a drink had alcohol. Exported as `Alcohol` (last column of `meal_entries.csv`).
- Data fix: a side whose source was `free` (used to mean "came with the meal") takes its meal's source. A side with no price came with its meal; one with a price cost extra.

## v26

Additive (`shared/services/database/schema_v26.dart`): `meal_entries.flag` (TEXT, null when not flagged): what the user marked to fix later, as ticked reasons then a note, `Quantity, Sides: two eggs`. Flagged entries are listed in Tidy up until marked fixed. Exported as `Flag` (last column of `meal_entries.csv`).

## v27

Additive (`shared/services/database/schema_v27.dart`): `meal_entries.place_only` (INTEGER 0/1, default 0): the meal is only the place it was at ("Din Tai Fung"), with no dish. Without calories of its own it counts as a typical meal (`Places.typicalKcal`, 650), and it is left out of the health score. Tidy up suggests it for names that are a known place or a brand of the user's foods. Exported as `Place Only` (last column of `meal_entries.csv`).

## v28

Additive (`shared/services/database/schema_v28.dart`): cab rides are `spending_entries` with `category` `cab`: `label` is the app or company (Grab, Gojek, TADA, Zig, Ryde, Street taxi, or typed), `amount` the fare. New `reasons` (TEXT, comma-separated keys from `SpendingEntry.cabReasons`: late, rain, tired, carrying, others, night, easier) says why a cab was taken. Cabs are left out of events and gifts. Exported as `Reasons` (last column of `spending_entries.csv`, `;`-separated).

## v29

Additive (`shared/services/database/schema_v29.dart`): `exercise_entries.time_known` (INTEGER, default 1). 0 means no time of day was given; `timestamp` then only records when it was logged, for ordering. Exported as `Time Known` (last column of `exercise_entries.csv`).

## v30

Additive (`shared/services/database/schema_v30.dart`): `learning_kinds`, the kinds of learning to pick from: `name` (TEXT, unique ignoring case) and `position` (the user's order). A new table starts with Technical, People, Know-how, Life, Creative and Language; the user adds, renames, reorders and deletes them. `learning_entries.kind` (TEXT) holds a kind by name: renaming a kind renames it on its entries, deleting one clears it. Exported as `Kind` (last column of `learning_entries.csv`); an import adds kinds it hasn't seen to the end of the list.

## Export and import

Every table is exported as a CSV in the export zip. New columns go at the end of a
file so older exports still import; tags and catalog items are matched by name
because IDs differ between devices. Import runs in one transaction with duplicate
keys checked in memory (about 39k rows in 4 s on desktop) and reports progress.
Journal moments count as duplicates only if day, time, text, mood and tags all match,
because Daylio has entries in the same minute that differ only by mood or tags.

## Order of work

1. ✅ **3a** data layer: tables, migration, models, repositories, tests.
2. ✅ **3b** full import: the migration tool writes the new tables; the app's import reads
   them in one transaction with progress; the Daylio data is re-imported.
3. ✅ **3c** garden UI: Today's plant + check-in, month garden, moments.

## v31

Additive (`shared/services/database/schema_v31.dart`): whether a food is a drink belongs to the food (docs/adr/0001-what-a-food-entry-is.rst). `food_items.is_drink` (INTEGER, null until decided: its entries' `kind` still says) and `food_items.alcohol` (INTEGER, 0 or 1). Setting them updates the food's entries: `kind` is `drink` for a drink, else its sitting's kind, and `alcohol` follows. `meal_entries.side_of` now means the sitting a line is in (the id of its first line), and `meal_entries.changes` can hold additions to the plate, `{"add": name, "n": count, "kcal": calories}`, which count for calories, not price.
