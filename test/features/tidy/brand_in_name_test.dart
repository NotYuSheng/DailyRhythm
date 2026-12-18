import 'package:daily_rhythm/features/tidy/domain/brand_in_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  String? strip(String name, String brand) => withoutBrand(name, brand, also: brandNames[brand] ?? const []);

  test('the brand comes out of a name at its start or end, with what joined it', () {
    expect(strip("McDonald's McSpicy", "McDonald's"), 'McSpicy');
    expect(strip('Mcdonalds Fillet o Fish', "McDonald's"), 'Fillet O Fish');
    expect(strip('Macs double cheeseburger', "McDonald's"), 'Double Cheeseburger');
    expect(strip('Curry puff from Old Chang Kee', 'Old Chang Kee'), 'Curry Puff');
    expect(strip('Zinger (KFC)', 'KFC'), 'Zinger');
    expect(strip('KFC - Zinger Box', 'KFC'), 'Zinger Box');
    expect(strip('Ya Kun Kaya Toast Set', 'Ya Kun'), 'Kaya Toast Set');
  });

  test('a name that is only the brand, or the brand and its outlet, stays', () {
    expect(strip('KFC', 'KFC'), isNull);
    expect(strip("McDonald's (Jurong)", "McDonald's"), isNull);
    expect(strip('from KFC', 'KFC'), isNull);
  });

  test('a brand in the middle, or not there, is left alone', () {
    expect(strip('Chicken rice', 'KFC'), isNull);
    expect(strip('Spicy KFC style wings', 'KFC'), isNull);
  });
}
