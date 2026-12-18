ADR 0001: What a food entry is
==============================

:Status: Proposed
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

What the tags are for
~~~~~~~~~~~~~~~~~~~~~

Every tag must serve at least one of these, or it's noise:

- **Money**: what was paid, counted once per payment, by place and by food.
- **Calories and health**: what was eaten, including the parts of a set.
- **Reflection**: what was eaten, and when.

Decision
--------

Four questions, each answered in one place.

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

3. **Lines eaten together form a sitting, and the sitting is a meal or a
   snack.**
   It's a property of the sitting, not of the food. A sitting replaces ``sideOf``
   and the idea of a "main". A drink on its own is a snack sitting.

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
     - snack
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
- "Is kopi a meal or a drink?" goes away. It's a drink, in a lunch sitting.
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

- A side entry that **came with** its meal becomes part of that meal's fixed
  plate, and the side entry goes. If the food didn't come with it yet, the
  meal records it as an addition.
- A side entry that **cost extra** becomes its own line in its meal's sitting.
- Each meal, with its former sides, becomes a sitting. Other entries get a
  sitting each. ``kind`` meal or snack becomes the sitting's kind; ``kind``
  drink becomes a snack sitting, and its food is marked a drink.
- A food is a drink when most of its entries were drinks, or its name says so
  (the same rule as today's drink check). Tidy up asks about the rest.
- The old fields are kept, read-only, until the migration has been checked
  on a backup.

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
