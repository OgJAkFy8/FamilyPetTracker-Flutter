// Seeding the food list from a spreadsheet saved as CSV.
//
// Columns: name, brand, flavor, size, barcode. A header row with those names can put
// them in any order (and other columns are ignored); without one, they're read in
// that order. Only the name is required.

import 'models.dart';

/// Rows of a CSV file: commas or semicolons, quotes around fields that hold them, and
/// "" for a quote inside quotes. Blank lines are skipped.
List<List<String>> parseCsv(String text) {
  text = text.replaceFirst('\uFEFF', '');
  final firstLine = text.split('\n').first;
  final sep = firstLine.contains(',') || !firstLine.contains(';') ? ',' : ';';
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  void endField() {
    row.add(field.toString().trim());
    field.clear();
  }

  void endRow() {
    endField();
    if (row.any((f) => f.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == sep) {
      endField();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      field.write(c);
    }
  }
  endRow();
  return rows;
}

/// What an import would do.
class FoodImport {
  final List<Food> added, updated;

  /// Rows with no name, or the same food twice.
  final int skipped;
  FoodImport(this.added, this.updated, this.skipped);
  List<Food> get all => [...added, ...updated];
}

const _columns = ['name', 'brand', 'flavor', 'size', 'barcode'];
const _aliases = {'product': 'name', 'food': 'name', 'variety': 'flavor', 'upc': 'barcode', 'ean': 'barcode', 'code': 'barcode', 'weight': 'size'};

String _key(String name, String brand, String flavor, String size) => [name, brand, flavor, size].map((s) => s.trim().toLowerCase()).join('|');

/// Foods from a CSV file. A food already in the list (same barcode, or same name,
/// brand, flavor and size) is updated in place, keeping its history; blanks in the file
/// don't erase what's there.
FoodImport foodsFromCsv(String text, List<Food> existing) {
  final rows = parseCsv(text);
  if (rows.isEmpty) return FoodImport(const [], const [], 0);
  final header = [for (final h in rows.first) _aliases[h.toLowerCase().trim()] ?? h.toLowerCase().trim()];
  final hasHeader = header.contains('name');
  final at = {for (final c in _columns) c: hasHeader ? header.indexOf(c) : _columns.indexOf(c)};
  final byBarcode = {for (final f in existing) if (f.barcode != null && f.barcode!.isNotEmpty) f.barcode!: f};
  final byKey = {for (final f in existing) _key(f.name, f.brand, f.flavor, f.size): f};
  final added = <Food>[], updated = <Food>[];
  final seen = <String>{};
  var skipped = 0;
  for (final r in rows.skip(hasHeader ? 1 : 0)) {
    String col(String c) => (at[c]! >= 0 && at[c]! < r.length) ? r[at[c]!] : '';
    final name = col('name');
    final brand = col('brand'), flavor = col('flavor'), size = col('size');
    final barcode = col('barcode').replaceAll(RegExp(r'\s'), '');
    final key = _key(name, brand, flavor, size);
    if (name.isEmpty || !seen.add(barcode.isNotEmpty ? 'b:$barcode' : key)) {
      skipped++;
      continue;
    }
    final old = (barcode.isNotEmpty ? byBarcode[barcode] : null) ?? byKey[key];
    if (old == null) {
      added.add(Food(name: name, brand: brand, flavor: flavor, size: size, barcode: barcode.isEmpty ? null : barcode));
    } else {
      updated.add(
        Food(
          id: old.id,
          name: name,
          brand: brand.isEmpty ? old.brand : brand,
          flavor: flavor.isEmpty ? old.flavor : flavor,
          size: size.isEmpty ? old.size : size,
          barcode: barcode.isEmpty ? old.barcode : barcode,
        ),
      );
    }
  }
  return FoodImport(added, updated, skipped);
}

/// A file to start from, with the columns in order.
const foodCsvExample = '''name,brand,flavor,size,barcode
Pate,Friskies,Salmon,5.5 oz,050000428946
Indoor Dry,Purina Cat Chow,Chicken,3.15 lb,''';
