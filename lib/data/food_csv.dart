// Seeding the food list from a spreadsheet saved as CSV.
//
// Columns: name, brand, flavor, size, barcode, and id in a downloaded list. A header
// row with those names can put them in any order (and other columns are ignored);
// without one, they're read in that order. Only the name is required.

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

const _columns = ['name', 'brand', 'flavor', 'size', 'barcode', 'id'];
const _aliases = {'product': 'name', 'food': 'name', 'variety': 'flavor', 'upc': 'barcode', 'ean': 'barcode', 'code': 'barcode', 'weight': 'size'};

/// Spreadsheets drop a barcode's leading zero (050000428946 becomes 50000428946) or
/// wrap it as ="...": put it back.
String _barcode(String raw) {
  var b = raw.replaceAll(RegExp(r'\s'), '');
  final m = RegExp(r'^="?(.*?)"?$').firstMatch(b);
  if (m != null) b = m.group(1)!;
  if (RegExp(r'^\d{11}$').hasMatch(b)) b = '0$b';
  return b;
}

String _key(String name, String brand, String flavor, String size) => [name, brand, flavor, size].map((s) => s.trim().toLowerCase()).join('|');

/// Foods from a CSV file. A row with the id of a food in the list (from a downloaded
/// list) replaces that food exactly, so it can be renamed or have a field cleared.
/// Otherwise a food already in the list (same barcode, or same name, brand, flavor and
/// size) is updated in place, keeping its history, and blanks don't erase what's there.
FoodImport foodsFromCsv(String text, List<Food> existing) {
  final rows = parseCsv(text);
  if (rows.isEmpty) return FoodImport(const [], const [], 0);
  final header = [for (final h in rows.first) _aliases[h.toLowerCase().trim()] ?? h.toLowerCase().trim()];
  final hasHeader = header.contains('name');
  final at = {for (final c in _columns) c: hasHeader ? header.indexOf(c) : _columns.indexOf(c)};
  final byBarcode = {for (final f in existing) if (f.barcode != null && f.barcode!.isNotEmpty) f.barcode!: f};
  final byKey = {for (final f in existing) _key(f.name, f.brand, f.flavor, f.size): f};
  final byId = {for (final f in existing) f.id: f};
  final added = <Food>[], updated = <Food>[];
  final seen = <String>{};
  var skipped = 0;
  for (final r in rows.skip(hasHeader ? 1 : 0)) {
    String col(String c) => (at[c]! >= 0 && at[c]! < r.length) ? r[at[c]!] : '';
    final name = col('name');
    final brand = col('brand'), flavor = col('flavor'), size = col('size');
    final barcode = _barcode(col('barcode'));
    final key = _key(name, brand, flavor, size);
    final id = col('id');
    if (name.isEmpty || !seen.add(byId.containsKey(id) ? 'i:$id' : (barcode.isNotEmpty ? 'b:$barcode' : key))) {
      skipped++;
      continue;
    }
    if (byId.containsKey(id)) {
      final same = byId[id]!;
      final f = Food(id: id, name: name, brand: brand, flavor: flavor, size: size, barcode: barcode.isEmpty ? null : barcode);
      if (f.name != same.name || f.brand != same.brand || f.flavor != same.flavor || f.size != same.size || f.barcode != same.barcode) updated.add(f);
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

String _cell(String s) => s.contains(RegExp('[",\n\r]')) || s != s.trim() ? '"${s.replaceAll('"', '""')}"' : s;

/// The food list as a CSV file to download, edit in a spreadsheet and import again.
/// The id column ties each row back to its food.
String foodsToCsv(List<Food> foods) {
  final sorted = [...foods]..sort((a, b) => '${a.brand} ${a.name} ${a.flavor}'.toLowerCase().compareTo('${b.brand} ${b.name} ${b.flavor}'.toLowerCase()));
  return [
    _columns.join(','),
    for (final f in sorted) [f.name, f.brand, f.flavor, f.size, f.barcode ?? '', f.id].map(_cell).join(','),
  ].join('\r\n');
}

/// A file to start from, with the columns in order.
const foodCsvExample = '''name,brand,flavor,size,barcode
Pate,Friskies,Salmon,5.5 oz,050000428946
Indoor Dry,Purina Cat Chow,Chicken,3.15 lb,''';
