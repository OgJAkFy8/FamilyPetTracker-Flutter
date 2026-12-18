import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/food_csv.dart';
import 'package:pettracker/data/models.dart';

void main() {
  test('CSV rows: quotes, commas inside quotes, blank lines, Windows line ends', () {
    final rows = parseCsv('name,brand\r\n"Pate, Classic","Friskies ""Best"""\r\n\r\nKibble,\r\n');
    expect(rows, [
      ['name', 'brand'],
      ['Pate, Classic', 'Friskies "Best"'],
      ['Kibble', ''],
    ]);
    expect(parseCsv('name;brand\nPate;Friskies').last, ['Pate', 'Friskies']);
  });

  test('foods from CSV: header in any order, updates instead of doubling, skips bad rows', () {
    final have = [Food(id: 'old', name: 'Pate', brand: 'Friskies', flavor: 'Salmon', barcode: '050000428946')];
    final r = foodsFromCsv(
      'Brand,Name,Flavor,UPC,Notes\n'
      'Friskies,Pate,Salmon,050000428946,keep\n'
      'Purina,Cat Chow,Chicken,,\n'
      ',,,,\n'
      'Purina,Cat Chow,Chicken,,again\n',
      have,
    );
    expect(r.updated.single.id, 'old');
    expect(r.added.single.name, 'Cat Chow');
    expect(r.added.single.barcode, isNull);
    expect(r.skipped, 1);

    // No header: name, brand, flavor, size, barcode in that order.
    final plain = foodsFromCsv('Pate,Friskies,Turkey,5.5 oz,123', const []);
    expect(plain.added.single.size, '5.5 oz');
    expect(plain.added.single.barcode, '123');
    expect(foodsFromCsv(foodCsvExample, const []).added.length, 2);
  });
}
