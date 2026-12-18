ADR 0001: What a food entry is
==============================

:Status: Accepted
:Date: 2026-12-19

Context
-------

Food is tagged in too many overlapping ways, and it isn't clear which to use.
A meal entry today carries:

.. list-table::
   :header-rows: 1

   * - Tag
     - Where it lives
     - What it's used for
   * - ``kind``: meal, snack or drink
     - each entry
     - when it was eaten *and* what it is, in one field
   * - ``sideOf``, and whether a side came with its meal or cost extra
     - an entry pointing at another entry
     - grouping and money
   * - **Comes with**, with swaps and leave-outs (``PlateChange``)
     - the food, changed per meal
     - calories and health
   * - quantity, modifiers, brand, "just the place"
     - each entry
     - calories, health and money

Two of these clash.

**Sides exist twice.** The fries in a McSpicy meal can be logged as a side
entry that "came with" its meal, or as a side the food "comes with". They mean
the same thing but are counted differently. Tidy up leans one way (split the
name into a main and its sides) and the meal screen the other (Comes with).

**``kind`` answers two questions.** A kopi with lunch is a drink, and it is part
of a meal. One field can't say both, so Tidy up keeps suggesting retags, and
"Same food, different kinds" finds conflicts that aren't mistakes.

Rules
-----

Whatever the model is, it has to follow these. They are how each decision
below, and anything added later, is checked.

What tagging is for
~~~~~~~~~~~~~~~~~~~

1. **Every tag serves money, calories and health, or reflection.** A tag that
   serves none of them is noise, and isn't added.

   - *Money*: what was paid, by day, place and food.
   - *Calories and health*: what was eaten.
   - *Reflection*: what was eaten, when, and with what.

Counting
~~~~~~~~

2. **Money is counted once per payment.** A set is never counted twice, and an
   add-on bought on top is never lost.
3. **Calories are counted once per thing eaten,** including the parts of a set.
4. **Unknown stays unknown.** A missing price is not $0, and a missing part is
   not guessed. A partial log still counts, with the usual values filling in.

Structure
~~~~~~~~~

5. **Each question has one answer, in one place.** If two fields can say the
   same thing, they will disagree. That is what's wrong today.
6. **A name is one food.** What came with it, how it was made, and how many
   are fields and chips, never words added to the name.
7. **Ask only what the user knows; work out the rest.** Whether a sitting is
   only drinks, or a meal's total, is worked out, not asked.
8. **Tags follow how people eat,** not how the database is shaped. Mixed
   rice, a set meal, a drink from the next stall and an add-on each fit
   without a workaround.

Logging
~~~~~~~

9. **Logging is reflection.** No same-as-yesterday or usual shortcuts. Hints
   show what's likely, and nothing is joined, added or changed without a tap.
10. **A judgement call is the user's.** Tidy up offers it unticked. Only what a
    rule is sure of is ticked.

Data
~~~~

11. **Nothing logged is lost.** Old data keeps its money and calories when it
    moves to a new shape, and tags no longer used are kept for metrics.
12. **A change can be undone** until it has been checked: old fields stay
    until a later release removes them.

Decision
--------

Four questions, each answered in one place (rule 5).

1. **A line is one thing paid for (or got) at one price.**
   Something gets its own line when it has its own price, or when it's worth
   counting on its own. This is the only rule for "should this be a separate
   entry?". Quantity stays on the line ("2 × Prata").

2. **What's in a line counts for calories and health, never for price.**
   A line's name is one food, never a list ("McSpicy", not "McSpicy meal with
   fries and Coke"). The parts of its plate are foods of their own, each with
   its calories and whether it's a drink, picked as chips rather than written
   into the name. A line's *plate* is one of:

   - **Fixed**: the food comes with the same things each time (a set meal with
     fries and a Coke, a chicken chop with coleslaw). A meal can swap or leave
     out a part. This is today's Comes with.
   - **Picked**: what's in it changes each time (mixed rice: rice, one meat,
     two vegetables). The picks are optional. Without them the food's usual
     calories are used.

3. **Lines eaten together form a sitting, and the sitting is a meal, a snack
   or a drink.**
   It's a property of the sitting, not of the food. A sitting replaces ``sideOf``
   and the idea of a "main". A sitting of only drinks is a drink, without
   being asked; one with food in it is a meal or a snack, as picked.

   Lines join a sitting when the user says so ("Add to this meal"). The last
   sitting from the past 30 minutes is offered as a hint, never joined
   without a tap (see "logging is reflection": hints, not shortcuts).

4. **Whether a food is a drink, and whether it has alcohol, belongs to the
   food.**
   Kopi is a drink in any sitting. Drink and alcohol counts include drinks
   inside a fixed plate, such as a set's Coke.

Scenarios
~~~~~~~~~

These are the test cases for the model.

.. list-table::
   :header-rows: 1
   :widths: 28 28 28 16

   * - Scenario
     - Lines
     - Plate
     - Sitting
   * - Mixed rice, $5.50
     - Mixed rice $5.50
     - picked, optional: rice, sweet and sour pork, cabbage, egg
     - meal
   * - Curry chicken cutlet rice
     - one line; the name is one food, not three
     - optional modifiers ("less rice")
     - meal
   * - …with an extra egg for $0.80
     - the dish, and Egg $0.80
     - none
     - meal
   * - McSpicy as a set, $8.90
     - McSpicy $8.90
     - fixed: fries, Coke; this time corn instead of fries
     - meal
   * - McSpicy on its own, $6.20
     - McSpicy $6.20
     - none: the set's parts left out
     - meal
   * - A set, and McWings bought on top
     - the set, and McWings $4.20
     - none
     - meal
   * - Chicken rice, and kopi from the drinks stall
     - Chicken rice $4, Kopi $1.40 (a drink)
     - none
     - meal
   * - Kopi alone at 3pm
     - Kopi (a drink)
     - none
     - drink
   * - Curry puff at 4pm
     - Curry puff
     - none
     - snack
   * - Only the restaurant is known ("Din Tai Fung")
     - one line, "just the place", typical meal calories
     - none
     - meal
   * - Free food at an event
     - one line, no price, source free
     - none
     - meal or snack

Consequences
~~~~~~~~~~~~

- "Is this a side?" goes away. A thing is either its own line, because it had
  its own price, or part of a line.
- "Is kopi a meal or a drink?" goes away. Kopi is always a drink food: with
  lunch it's in a meal sitting, on its own at 3pm it's a drink sitting.
- The same food bought as a set or on its own is one food. Its last price is
  remembered for each, so the set's price isn't offered for the burger alone.
- Money is summed over lines, so a set is never counted twice, and an add-on
  is never lost.
- Calories are summed over lines, each line with its plate. A set's fries
  count through its fixed plate.
- Tidy up changes:

  - "Several foods in one name" asks one question: were these paid for
    separately? "Curry chicken cutlet rice" stays one food. "Laksa + kopi"
    becomes two lines in one sitting. A name typed as "McSpicy meal with fries
    and Coke" becomes McSpicy, with fries and Coke as chips on its plate.
  - "Same food, different kinds" and the drink-by-name check become "is this
    food a drink?", asked once per food.
  - Snacks or sides logged on their own become "add to this sitting".

Migration
~~~~~~~~~

The phone's database is the source of truth, so the migration runs on the
phone. Its one rule: **every day's money and calories are the same after as
before.** It checks this, and changes nothing if a day differs.

Steps
^^^^^

1. **Preview.** Before anything changes, a screen lists what would happen:
   how many sides become plate parts, how many become lines, which foods would
   be drinks, and every case below that needs a decision. Nothing is written.
2. **Back up.** A backup is saved automatically, as before a restore.
3. **Migrate.** New tables and fields are added beside the old ones, and
   filled in one transaction. The old fields stay, read-only, so it can be run
   again, or undone, until a later release removes them.
4. **Check.** Each day's money and calories are compared before and after.
   If any day differs, the transaction is rolled back and the day is named.
5. **Tidy up asks the rest.** Anything that needs a judgement call is offered
   in Tidy up, unticked, the same as today.

What maps to what
^^^^^^^^^^^^^^^^^

.. list-table::
   :header-rows: 1

   * - Today
     - After
   * - A meal, snack or drink that isn't a side
     - a line in its own sitting, of the same kind (meal, snack or drink)
   * - A side with a price (cost extra)
     - a line in its meal's sitting
   * - A side with no price (came with its meal)
     - part of its meal's plate, as an addition, with its quantity and calories
   * - A side the meal's food already comes with
     - dropped: it's the usual plate, so it was counted twice before (see below)
   * - A side whose meal was deleted
     - a line in a sitting of its own
   * - ``kind`` drink
     - the food is a drink
   * - Swaps and leave-outs
     - unchanged

Issues, and how each is handled
^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^

**"No price" means two things.** A side with no price may have come with its
meal, or may have cost extra with the price never written down (most imported
entries have no prices). Either way it adds no money, so totals don't change.
It becomes a plate addition. If it was really bought on top, Tidy up's "Bought
separately?" moves it to its own line. Nothing is lost in either case.

**Fries counted twice.** A meal whose food comes with fries, and that also has
a Fries side entry, counted the fries' calories twice. The migration drops the
duplicate, so that day's calories go *down*. This is the only allowed change
to totals: the preview lists these days, and the check accepts exactly them.

**Plate additions need a new shape.** ``PlateChange`` can only swap or leave
out. It gains a third form, *added* (a part not usually on the plate, with
its quantity and calories). The migration does **not** change a food's usual
plate. Tidy up suggests it instead: "McSpicy came with fries 18 of 20 times:
make fries part of it?"

**Entries without a food.** Older entries, imported ones especially, may have
no ``food_item_id``. "Is a drink" is stored on the food, so these are first
matched to a food by name (case-insensitive), or a food is created for them,
the way logging does today.

**A food that was sometimes a drink.** If a food's entries were drinks most
of the time, or its name says so, it's a drink. Otherwise it isn't, and Tidy
up lists the ones that were drinks at least once.

**Drinks logged near a meal.** A kopi logged a few minutes after lunch, but
not as a side, stays a drink sitting of its own, so counts don't change. Tidy
up offers "Part of lunch?" for lines within 30 minutes of a meal, so you can
join them. It never joins them by itself.

**Imported days have no times.** Daylio entries have no time of day, so
nothing can be offered as "eaten together". Each becomes its own sitting.
Their meal counts stay what they were.

**Averages per meal change.** The average cost of a meal becomes the average
of a *sitting*, which now includes add-ons and drinks bought at the same
sitting. It goes up, and is closer to what lunch cost. What's new says so.

**Health tags on sides.** A side's own health tags move onto the plate, so
the meal's health score is unchanged.

**Old backups.** A backup made before the migration runs through the same
migration when restored. The CSV export gets a sitting column and keeps the
old columns for one release.

**Tidy up's saved state.** Dismissed suggestions and cached AI answers refer
to the old fields, so they're cleared once.

What the first build does
~~~~~~~~~~~~~~~~~~~~~~~~~

In the first build:

- Logging: **Bought with** puts a line in a meal's sitting, with its own
  price. **Add to the plate** adds what came in the price. Whether a food is
  a drink, and has alcohol, is saved on the food for all its entries.
- The day card shows each sitting together, and counts meals, snacks, and
  drinks (a set's drink included).
- The move: Tidy up offers **A new way to log food**, which shows the plan,
  backs up, moves, checks every day, and can be undone.
- Tidy up: a priceless part of a meal goes on its plate. A part of one name
  goes on the plate unless it's tagged **Bought with it**. "Same food,
  different kinds" is gone.

Not yet:

- Linking entries that have no food. Linking would give them calories they
  didn't have, which the check doesn't allow, so they keep their kind.
- Moving a side's own health tags onto its meal.
- A restored older backup is not moved by itself. Open the move again.
- The CSV export has no sitting column yet. ``side_of`` still says it.
- A "Part of lunch?" suggestion in Tidy up, and picked plates (mixed rice).

Alternatives considered
-----------------------

**Keep side entries, and drop Comes with.** Every part of a set would be its
own line with no price. Calories would work, but a set would need three
entries every time, and swaps would mean editing entries instead of tapping
a chip. Rejected: more logging for the same information.

**Keep Comes with, and drop sittings.** Add-ons bought separately would have
nowhere to go but a separate meal, which inflates meal counts and splits one
lunch's spending in two. Rejected.

**Keep ``kind`` on each entry, and add "is a drink" beside it.** This keeps
"drink" in two places, which is the confusion this ADR is meant to remove.
Rejected.

**Form sittings automatically by time.** Less work, but items that were not
eaten together would be joined without asking, and the journal is meant to be
logged on purpose. Rejected for now; the time-based hint stays.

Open questions
--------------

- Do picked plates need a list of picks to choose from (from past picks), or
  is free text with suggestions enough?
- Does a sitting need its own place, or does each line keep its own (a meal
  from two stalls at one hawker centre)?
- How are shared dishes (zi char, hotpot) logged: a share of the price, or
  the full bill?
