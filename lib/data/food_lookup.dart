// Looks up a scanned barcode online to fill in the food's name, brand, flavor and size.
// Tries, in order: Open Pet Food Facts, UPCitemdb (a big US product catalog, free for
// light use), then Open Food Facts. Each is tried with the barcode both as scanned
// and in its 12/13-digit form, since US cans are often listed under either.

import 'dart:convert';

import 'package:http/http.dart' as http;

class FoodInfo {
  final String name, brand, flavor, size, source;
  FoodInfo({required this.name, this.brand = '', this.flavor = '', this.size = '', this.source = ''});
}

const _headers = {'User-Agent': 'PetTracker/1.0 (family pet tracker app)', 'Accept': 'application/json'};

// Words that usually start the flavor in a product name.
final _flavorWords = RegExp(
  r'\b(chicken|turkey|beef|salmon|tuna|fish|ocean|seafood|lamb|duck|rabbit|venison|liver|shrimp|crab|whitefish|trout|sardine|mackerel|pork|bison|cod|herring|giblets|poultry|mixed grill|filet mignon|gravy)\b',
  caseSensitive: false,
);

// "5.5 oz", "3 lb", "12 x 3 oz", "24 ct", "1.5kg".
final _sizePattern = RegExp(
  r'(\d+\s*(?:x|pack of|pk)\s*)?\d+(?:\.\d+)?\s*-?\s*(?:fl\.?\s*oz|oz|ounces?|lbs?|pounds?|kg|g|grams?|ct|count|cans?|pouches?)\.?\b',
  caseSensitive: false,
);

// Words in catalog titles that say what it is rather than which one.
final _filler = RegExp(
  r'\b(wet|dry|canned|adult|kitten|senior|cat|dog|food|foods|formula|recipe|can|cans|pouch|pouches|case of|pack|variety)\b',
  caseSensitive: false,
);

/// Splits "Pate Salmon Dinner" into a name and a flavor when the database has none.
(String, String) splitFlavor(String name) {
  for (final sep in [', ', ' - ', ' – ']) {
    final i = name.indexOf(sep);
    if (i > 0) {
      final after = name.substring(i + sep.length).split(RegExp(r' - | – |, ')).first.trim();
      return (name.substring(0, i).trim(), after);
    }
  }
  final m = _flavorWords.allMatches(name).where((m) => m.start > 0).firstOrNull;
  if (m == null) return (name, '');
  return (name.substring(0, m.start).trim(), name.substring(m.start).trim());
}

String _tidy(String s) => s.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'^[\s,.\-–]+|[\s,.\-–(]+$'), '').trim();

/// Turns a catalog title such as "Purina Friskies Pate Wet Cat Food, Salmon Dinner -
/// (24) 5.5 oz. Cans" into its parts.
FoodInfo parseTitle(String title, {String brand = '', String size = '', String source = ''}) {
  var rest = title;
  var b = brand.trim();
  if (b.isNotEmpty) {
    final i = rest.toLowerCase().indexOf(b.toLowerCase());
    if (i >= 0) rest = rest.substring(0, i) + rest.substring(i + b.length);
  }
  rest = rest.replaceAll(RegExp(r'^\s*purina\s+', caseSensitive: false), '');
  var s = size.trim();
  final m = _sizePattern.firstMatch(rest);
  if (m != null) {
    if (s.isEmpty) s = _tidy(m.group(0)!);
    rest = rest.replaceRange(m.start, m.end, ' ');
  }
  rest = rest.replaceAll(RegExp(r'\(\s*\d*\s*\)'), ' ').replaceAll(_filler, ' ');
  rest = rest.replaceAll(RegExp(r'\s+'), ' ').replaceAll(' ,', ',').replaceAll(RegExp(r'(,\s*)+'), ', ');
  var (name, flavor) = splitFlavor(_tidy(rest));
  name = _tidy(name);
  flavor = _tidy(flavor);
  if (name.isEmpty) (name, flavor) = (flavor, '');
  return FoodInfo(name: name.isEmpty ? _tidy(title) : name, brand: b, flavor: flavor, size: s, source: source);
}

/// The barcode as scanned, plus its UPC-A (12) / EAN-13 twin.
List<String> barcodeVariants(String code) {
  final c = code.trim();
  return {
    c,
    if (c.length == 12) '0$c',
    if (c.length == 13 && c.startsWith('0')) c.substring(1),
  }.toList();
}

Future<FoodInfo?> _openFacts(http.Client c, String base, String code) async {
  final res = await c
      .get(Uri.parse('$base/api/v2/product/${Uri.encodeComponent(code)}.json?fields=product_name,brands,quantity,flavors'), headers: _headers)
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) return null;
  final body = jsonDecode(res.body) as Map<String, dynamic>;
  final p = body['product'] as Map<String, dynamic>?;
  if (body['status'] != 1 || p == null) return null;
  final fullName = ((p['product_name'] as String?) ?? '').trim();
  if (fullName.isEmpty) return null;
  final brand = ((p['brands'] as String?) ?? '').split(',').first.trim();
  final info = parseTitle(fullName, brand: brand, size: ((p['quantity'] as String?) ?? ''), source: Uri.parse(base).host);
  final flavor = ((p['flavors'] as String?) ?? '').split(',').first.trim();
  return flavor.isEmpty ? info : FoodInfo(name: info.name, brand: info.brand, flavor: flavor, size: info.size, source: info.source);
}

Future<FoodInfo?> _upcItemDb(http.Client c, String code) async {
  final res = await c
      .get(Uri.parse('https://api.upcitemdb.com/prod/trial/lookup?upc=${Uri.encodeComponent(code)}'), headers: _headers)
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) return null;
  final items = (jsonDecode(res.body) as Map<String, dynamic>)['items'] as List?;
  if (items == null || items.isEmpty) return null;
  final item = items.first as Map<String, dynamic>;
  final title = ((item['title'] as String?) ?? '').trim();
  if (title.isEmpty) return null;
  return parseTitle(title, brand: (item['brand'] as String?) ?? '', size: (item['size'] as String?) ?? '', source: 'upcitemdb.com');
}

/// The food with this barcode, or null if no database knows it or there's no signal.
Future<FoodInfo?> lookUpBarcode(String code, {http.Client? client}) async {
  final c = client ?? http.Client();
  final codes = barcodeVariants(code);
  final sources = <Future<FoodInfo?> Function(String)>[
    (x) => _openFacts(c, 'https://world.openpetfoodfacts.org', x),
    (x) => _upcItemDb(c, x),
    (x) => _openFacts(c, 'https://world.openfoodfacts.org', x),
  ];
  try {
    for (final source in sources) {
      for (final x in codes) {
        try {
          final info = await source(x);
          if (info != null) return info;
        } catch (_) {
          // No signal, a timeout or an odd answer: try the next one.
        }
      }
    }
    return null;
  } finally {
    if (client == null) c.close();
  }
}
