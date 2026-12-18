import '../../../shared/utils/name_case.dart';

/// Chains a name may start or end with, for "Brand in the name": the
/// common places in Singapore that are a brand (not "Cafe" or "Hawker"),
/// by what they're usually called. A few short names stand for one.
const brandNames = {
  "McDonald's": ["McDonald's", 'Macs', 'McD', 'Mcd’s'],
  'KFC': ['KFC'],
  'Burger King': ['Burger King'],
  'Jollibee': ['Jollibee'],
  'Subway': ['Subway'],
  'MOS Burger': ['MOS Burger'],
  'Popeyes': ['Popeyes'],
  'Texas Chicken': ['Texas Chicken'],
  "Long John Silver's": ["Long John Silver's"],
  'Pizza Hut': ['Pizza Hut'],
  "Domino's": ["Domino's"],
  'Shake Shack': ['Shake Shack'],
  'Five Guys': ['Five Guys'],
  'Wingstop': ['Wingstop'],
  '4Fingers': ['4Fingers'],
  'Guzman y Gomez': ['Guzman y Gomez'],
  'Din Tai Fung': ['Din Tai Fung'],
  'Crystal Jade': ['Crystal Jade'],
  'Paradise Dynasty': ['Paradise Dynasty'],
  'Tim Ho Wan': ['Tim Ho Wan'],
  'Haidilao': ['Haidilao'],
  'Putien': ['Putien'],
  'Ya Kun': ['Ya Kun'],
  'Toast Box': ['Toast Box'],
  'Killiney': ['Killiney'],
  'Old Chang Kee': ['Old Chang Kee'],
  'Starbucks': ['Starbucks'],
  'Coffee Bean': ['Coffee Bean'],
  'Luckin': ['Luckin'],
  'Saizeriya': ['Saizeriya'],
  'Sushi Express': ['Sushi Express'],
  'Genki Sushi': ['Genki Sushi'],
  'Sushiro': ['Sushiro'],
  'Sushi Tei': ['Sushi Tei'],
  'Pepper Lunch': ['Pepper Lunch'],
  'Yoshinoya': ['Yoshinoya'],
  'Sukiya': ['Sukiya'],
  'Ajisen': ['Ajisen'],
  'Ippudo': ['Ippudo'],
  'Ichiran': ['Ichiran'],
  "Nando's": ["Nando's"],
  'Fish & Co': ['Fish & Co'],
  "Swensen's": ["Swensen's"],
  'Astons': ['Astons'],
  "Collin's": ["Collin's"],
  'Soup Spoon': ['Soup Spoon'],
  'Monster Curry': ['Monster Curry'],
  'LiHO': ['LiHO'],
  'KOI': ['KOI'],
  'Gong Cha': ['Gong Cha'],
  'Mr Coconut': ['Mr Coconut'],
  'Mixue': ['Mixue'],
};

String _key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Words that join a dish to where it's from, dropped with the brand.
const _joiners = {'from', 'at', 'by', '@', '-', '–', '—', '|', ':', 'x', '&', 'and', 'frm'};

/// [name] without [brand] (or one of [also], other ways of writing it),
/// when it says more than that: "McDonald's McSpicy" → "McSpicy", "Curry
/// puff from Old Chang Kee" → "Curry Puff", "Zinger (KFC)" → "Zinger".
/// Null when the brand isn't at its start or end, or is all of it: a name
/// that's only the brand stays as it is.
String? withoutBrand(String name, String brand, {Iterable<String> also = const []}) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.length < 2) return null;
  String? best;
  for (final b in {brand, ...also}) {
    final want = _key(b);
    if (want.length < 2) continue;
    // The brand's words at the start, or at the end, matched without
    // case, spaces or punctuation ("Mcdonalds", "Old Chang Kee's").
    for (final atStart in [true, false]) {
      for (var n = 1; n < words.length; n++) {
        final span = atStart ? words.sublist(0, n) : words.sublist(words.length - n);
        final got = _key(span.join());
        if (got != want && got != '${want}s') continue;
        var rest = atStart ? words.sublist(n) : words.sublist(0, words.length - n);
        // Drop what joined them: "from", "-", and brackets the brand sat in.
        while (rest.isNotEmpty && (_joiners.contains(rest.first.toLowerCase()) || _key(rest.first).isEmpty)) {
          rest = rest.sublist(1);
        }
        while (rest.isNotEmpty && (_joiners.contains(rest.last.toLowerCase()) || _key(rest.last).isEmpty)) {
          rest = rest.sublist(0, rest.length - 1);
        }
        var text = rest.join(' ').replaceAll(RegExp(r'\s*\(\s*\)?$'), '').trim();
        if (text.endsWith('(')) text = text.substring(0, text.length - 1).trim();
        // Only the brand and its outlet, "McDonald's (Jurong)": a place.
        if (_key(text).isEmpty || RegExp(r'^\(.*\)$').hasMatch(text)) continue;
        final tidy = tidyName(text);
        // The one leaving the most of the dish: "Ya Kun Kaya Toast Set" is
        // Kaya Toast Set from Ya Kun.
        if (best == null || tidy.length > best.length) best = tidy;
      }
    }
  }
  return best;
}
