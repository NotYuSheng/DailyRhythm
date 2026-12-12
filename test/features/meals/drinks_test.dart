import 'package:daily_rhythm/features/meals/domain/drinks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads drinks and alcohol from names, and leaves food alone', () {
    for (final name in ['Kopi C', 'Teh Peng', 'Bubble Tea', 'Iced Latte', 'Coke Zero', 'Tiger Beer', 'Highball']) {
      expect(Drinks.isDrink(name), isTrue, reason: name);
    }
    for (final name in ['Chicken Rice', 'Milk Bread', 'Watercress Soup', 'Kaya Toast', 'Teochew Porridge']) {
      expect(Drinks.isDrink(name), isFalse, reason: name);
    }
    expect([for (final n in ['Tiger Beer', 'Red Wine', 'Soju', 'Kopi', 'Ginger Ale']) Drinks.isAlcohol(n)], [true, true, true, false, false]);
  });
}
