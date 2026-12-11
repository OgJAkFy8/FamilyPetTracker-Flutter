// Looks up a scanned barcode in Open Pet Food Facts (a free, open database of pet
// food), falling back to Open Food Facts for treats sold as people food.

import 'dart:convert';

import 'package:http/http.dart' as http;

class FoodInfo {
  final String name, brand, flavor, size;
  FoodInfo({required this.name, this.brand = '', this.flavor = '', this.size = ''});
}

const _sources = ['https://world.openpetfoodfacts.org', 'https://world.openfoodfacts.org'];

// Words that, after the brand, usually start the flavor in a product name.
final _flavorWords = RegExp(
  r'\b(chicken|turkey|beef|salmon|tuna|fish|ocean|seafood|lamb|duck|rabbit|venison|liver|shrimp|crab|whitefish|trout|sardine|mackerel|pork|bison|cod|herring|giblets|poultry|mixed grill)\b',
  caseSensitive: false,
);

/// Splits "Pate Salmon Dinner" into a name and a flavor when the database has none.
(String, String) splitFlavor(String name) {
  for (final sep in [' - ', ' – ', ', ']) {
    final i = name.indexOf(sep);
    if (i > 0) return (name.substring(0, i).trim(), name.substring(i + sep.length).trim());
  }
  final m = _flavorWords.firstMatch(name);
  if (m == null || m.start == 0) return (name, '');
  return (name.substring(0, m.start).trim(), name.substring(m.start).trim());
}

/// The food with this barcode, or null if no database knows it or there's no signal.
Future<FoodInfo?> lookUpBarcode(String code, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    for (final base in _sources) {
      try {
        final res = await c
            .get(
              Uri.parse('$base/api/v2/product/${Uri.encodeComponent(code)}.json?fields=product_name,brands,quantity,flavors'),
              headers: {'User-Agent': 'PetTracker/1.0 (family pet tracker app)'},
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final p = body['product'] as Map<String, dynamic>?;
        if (body['status'] != 1 || p == null) continue;
        final fullName = ((p['product_name'] as String?) ?? '').trim();
        if (fullName.isEmpty) continue;
        final brand = ((p['brands'] as String?) ?? '').split(',').first.trim();
        var name = fullName;
        if (brand.isNotEmpty && name.toLowerCase().startsWith(brand.toLowerCase())) name = name.substring(brand.length).trim();
        var flavor = ((p['flavors'] as String?) ?? '').split(',').first.trim();
        if (flavor.isEmpty) (name, flavor) = splitFlavor(name);
        return FoodInfo(name: name.isEmpty ? fullName : name, brand: brand, flavor: flavor, size: ((p['quantity'] as String?) ?? '').trim());
      } catch (_) {
        continue;
      }
    }
    return null;
  } finally {
    if (client == null) c.close();
  }
}
