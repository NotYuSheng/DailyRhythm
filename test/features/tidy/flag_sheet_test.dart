import 'package:daily_rhythm/features/tidy/presentation/flag_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a flag reads back as its reasons and note', () {
    expect(formatFlag({'Sides', 'Quantity'}, ' two eggs '), 'Quantity, Sides: two eggs');
    expect(formatFlag({'Brand'}, ''), 'Brand');
    expect(formatFlag({}, 'odd one'), 'odd one');
    String read(String flag) {
      final (reasons, note) = parseFlag(flag);
      return '${reasons.join('|')} / $note';
    }

    expect(read('Quantity, Sides: two eggs'), 'Quantity|Sides / two eggs');
    expect(read('Brand'), 'Brand / ');
    expect(read('odd one: really'), ' / odd one: really');
  });
}
