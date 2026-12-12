/// Guesses from a name whether something is a drink, and whether it has
/// alcohol: a first guess for a new food, always changeable.
class Drinks {
  Drinks._();

  static final _alcohol = RegExp(
    r'\b(beers?|lagers?|(?<!ginger )ales?|ipa|stout|cider|wines?|prosecco|champagne|sake|soju|makgeolli|whisk(?:e)?y|highball|vodka|gin|rum|tequila|cocktails?|margarita|mojito|sangria|baijiu|shochu|tiger|heineken|guinness|asahi|sapporo|carlsberg|corona)\b',
    caseSensitive: false,
  );

  static final _drink = RegExp(
    r'\b(kopi|teh|tea|coffee|latte|cappuccino|americano|espresso|mocha|macchiato|milo|horlicks|juice|smoothie|soda|coke|cola|sprite|pepsi|100plus|lemonade|water|soy ?milk|bubble tea|boba|milk tea|yakult|kombucha|chocolate drink|frappe|frappuccino|bandung|chin chow|barley|sugarcane|calamansi)\b',
    caseSensitive: false,
  );

  /// Whether [name] reads as an alcoholic drink.
  static bool isAlcohol(String name) => _alcohol.hasMatch(name);

  /// Whether [name] reads as a drink, with or without alcohol.
  static bool isDrink(String name) => isAlcohol(name) || _drink.hasMatch(name);
}
