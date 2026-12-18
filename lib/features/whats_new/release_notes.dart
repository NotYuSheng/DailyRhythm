/// What a version brought, shown once after updating to it and any time
/// from Settings > What's new. Newest first.
class ReleaseNote {
  const ReleaseNote(this.version, this.items, {this.dataUpdate});

  final String version;
  final List<String> items;

  /// What an AI tidy-up can fill in for entries logged before this
  /// version, or null when there's nothing to.
  final String? dataUpdate;
}

const releaseNotes = [
  ReleaseNote(
    '1.3.0',
    [
      'A new look is starting: the bar at the bottom is Today, Journal, Insights and Me, with a + to log anything. Pick a colour in Me > Look. Settings are grouped into cards there.',
      'Meals, snacks and sides: a side sits under its meal, so a meal’s average cost counts the whole plate.',
      'Foods can say what they come with. Swap a side (corn instead of fries) or leave it out, and the calories and health follow.',
      'How it was made: less sugar, no butter, less rice and more, each moving calories and health a little.',
      'Foods remember their brand or chain, for better calorie lookups.',
      'A learning log on Today: what you learnt, and if you like, so what and now what.',
      'Exercise: sport, how hard it felt, an effort scale to suit you, and a weekly guide with advice.',
      'Log your weight on Today. A Time appearance: light by day, dark by night.',
      'Tidy up: look over any dates for snacks, sides, brands, quantities in names and slips, with an offer each month.',
      'A meal logged as just the restaurant ("Din Tai Fung") can say so: it counts as a typical meal there and isn’t scored for health. Tidy up finds them.',
      'Tidy up: choose what to look for before checking; undo the last tidy; renames show one row a food; and a check is kept, so you can pick up where you left off.',
      'Tidy up goes part by part: the check lists its parts (typos, snacks, sides, quantities, brands…) with counts; open one to tick, apply or review just that part.',
      'Tidy up: How it works shows each step, and Same food, different names now catches typos (Brocolli, Mee hoon kueh), unticked for you to check.',
      'Activities: a card a group in the new look, the tags you pick most stand out, Save at the top right, and a question when something you usually do on this weekday isn’t ticked.',
      'Fun facts no longer count the garden’s plants.',
      'Tidy up: saying yes to a brand works for foods logged before the food list existed, instead of saying the entry had changed.',
      'A new way to log food: each entry is one thing you paid for; what came in its price goes on its plate (Add to the plate); something bought with a meal shows with it; a food is a drink everywhere. Tidy up shows what moving your entries would change, backs up first, and can undo it.',
      'Comes with: add each side on its own, tap one other foods come with, or remove one with its cross; no more commas.',
      'Tidy up: a count at the start of a name (2 eggs, two kaya toast) is offered as how many, unticked; Open the day is on every suggestion, in the review and in each row’s ⋮ menu.',
      'Tidy up: the same food with the same suggestion is answered once, for every entry; a new check finds foods logged as different kinds; several foods in one name can each be a side, its drink, or its own entry; no popup after applying.',
      'Tidy up review: Open the day shows the entry with the rest of its day, and a single suggestion can be reviewed on its own.',
      'Tidy up: Brand in the name takes the brand out of a food’s name and onto the food (McDonald’s McSpicy becomes McSpicy, from McDonald’s); a name that’s only the brand stays.',
      'Tidy up: Change the suggestion opens the food as the suggestion leaves it, to change anything before you save; back out and nothing changes.',
      'Tidy up: two foods in one name are split into a main with its sides and drinks, each tagged; change any tag, or make another part the main.',
      'Tidy up review: go back to earlier suggestions, correct one you said yes to and say yes again; snacks, drinks and meals are one tap each.',
      'Tidy up: each suggestion’s ⋮ menu lets you change it when it’s nearly right, or see its entries and open their day to fix them yourself.',
      'Tags show how often and when each was last used.',
      'Insights: a Health tab for symptoms (their days, the period before, what goes with them) and your watch’s resting heart rate and HRV; Overview shows activities it’s been a while since.',
      'Sleep insights: your usual bedtime and wake window, how much later weekends run, the last 7 nights against your range, what goes with longer or shorter nights (alcohol, a late meal, caffeine from 2pm, evening exercise, a stressful day) and how the day after went.',
      'Mood: What goes with better days compares mood, energy, stress and focus with sleep, exercise, steps, food, alcohol, activities and each other.',
      'Exercise: your longest streak and break, runs with pace getting faster or slower, recovery from your watch after hard sessions, and what goes with exercising.',
      'Food: when you eat, where your meals come from with how healthy and how much, drinks a week, and what goes with healthier days.',
      'Money: what food costs you most, foods costing more, cabs, and what goes with spending more.',
      'Insights: open a top activity, a food, an exercise or a plant kind to see its days, and tap one to go there. Exercise and spending compare as a rate (days a week, a day) with all of last month, so months of different lengths compare fairly.',
      'Insights: Food and Money are separate (calories and health in one, spending, events and cabs in the other), Moments has See all, and Insights shows what you just logged.',
      'Something learnt has a kind: technical, people, know-how, life, creative or language to start with. Add your own, rename, reorder or delete them from Edit.',
      'Tap a mood, energy, stress or focus again to clear it.',
      'Tidy up, redone: each kind of fix in its own panel, every row showing what it is now and what it would become; Review one by one is the main way through, and Apply sits along the bottom.',
      'Insights, redone: sleep, mood, exercise and spending at a glance against the period before; tap one, or pick Overview, Sleep, Mood, Exercise or Money, to see one area at a time. Money shows cabs, what they cost and why you took them.',
      'Moments, learning, events and gifts, and cab rides: the new look, and each can move to another day. Events, gifts and cabs take a time only if you add one.',
      'Add exercise, redone: pick Run, Weights or Sport first; a run\'s time as 29:40 with its pace worked out; − and + for sets and reps; a distance for a ride or swim; change the day, and add a time only if you want.',
      'Add food, tidied: change the day you ate it, add a time only if you want one (its sides move too), see the calories it counts, a − and + for how many, and what\'s in it together in one place.',
      'Sleep, redone: last night from bedtime to waking with how long it was, Now for waking, more of your usual times (weekday or weekend), naps in a tap, and tonight\'s bedtime on its own.',
      'Cab rides: log the app, the fare and why you took one (running late, raining…). Tidy up moves rides logged as meals.',
      'Something off about an entry? Open it and tap the flag to fix it later. Flagged entries wait in Tidy up.',
    ],
    dataUpdate:
        'Entries from before this version are all meals, with sides logged on their own and no brands. Your AI can suggest which were snacks, '
        'split names that were two foods, attach sides to their meals and add brands, for you to look over first. It sends only the foods’ names.',
  ),
];
