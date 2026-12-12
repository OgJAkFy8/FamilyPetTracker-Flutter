import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pettracker/data/food_lookup.dart';
import 'package:pettracker/data/models.dart';

void main() {
  test('barcode lookup fills name, brand, flavor and size', () async {
    final client = MockClient((req) async {
      if (!req.url.host.contains('openpetfoodfacts')) return http.Response('{}', 404);
      expect(req.url.path, '/api/v2/product/017800149389.json');
      return http.Response(
        jsonEncode({
          'status': 1,
          'product': {'product_name': 'Friskies Pate Salmon Dinner', 'brands': 'Friskies,Purina', 'quantity': '5.5 oz'},
        }),
        200,
      );
    });
    final info = await lookUpBarcode('017800149389', client: client);
    expect(info!.brand, 'Friskies');
    expect(info.name, 'Pate');
    expect(info.flavor, 'Salmon Dinner');
    expect(info.size, '5.5 oz');
  });

  test('tries the 13-digit form and the US catalog when the pet database has nothing', () async {
    final asked = <String>[];
    final client = MockClient((req) async {
      asked.add('${req.url.host} ${req.url.query}${req.url.path}');
      if (req.url.host == 'api.upcitemdb.com' && req.url.queryParameters['upc'] == '0050000123456') {
        return http.Response(
          jsonEncode({
            'items': [
              {'title': 'Purina Friskies Pate Wet Cat Food, Salmon Dinner - (24) 5.5 oz. Cans', 'brand': 'Friskies'},
            ],
          }),
          200,
        );
      }
      if (req.url.host == 'api.upcitemdb.com') return http.Response(jsonEncode({'items': []}), 200);
      return http.Response(jsonEncode({'status': 0}), 200);
    });
    final info = await lookUpBarcode('050000123456', client: client);
    expect(info!.brand, 'Friskies');
    expect(info.name, 'Pate');
    expect(info.flavor, 'Salmon Dinner');
    expect(info.size, '5.5 oz');
    expect(info.source, 'upcitemdb.com');
    expect(asked.where((a) => a.contains('openpetfoodfacts')).length, 2); // both forms tried first
  });

  test('gives up quietly with no signal', () async {
    final offline = MockClient((_) async => throw Exception('no signal'));
    expect(await lookUpBarcode('1', client: offline), isNull);
  });

  test('catalog titles', () {
    final a = parseTitle('Fancy Feast Gravy Lovers Chicken Feast in Roasted Chicken Flavor Gravy 3 oz', brand: 'Fancy Feast');
    expect(a.name, 'Gravy Lovers');
    expect(a.size, '3 oz');
    final b = parseTitle("Hill's Science Diet Adult Indoor Dry Cat Food, Chicken Recipe, 15.5 lb. Bag", brand: "Hill's Science Diet");
    expect(b.name, 'Indoor');
    expect(b.flavor, 'Chicken');
    expect(b.size, '15.5 lb');
    expect(barcodeVariants('012345678905'), ['012345678905', '0012345678905']);
  });

  test('flavor split', () {
    expect(splitFlavor('Grain Free - Turkey & Duck'), ('Grain Free', 'Turkey & Duck'));
    expect(splitFlavor('Indoor Formula'), ('Indoor Formula', ''));
    expect(splitFlavor('Chicken Recipe'), ('Chicken Recipe', ''));
  });

  test('food keeps its details', () {
    final f = Food(name: 'Pate', brand: 'Friskies', flavor: 'Salmon', size: '5.5 oz', barcode: '123');
    final back = Food.fromDoc(f.id, f.toMap());
    expect(back.description, 'Pate · Salmon · 5.5 oz');
    // A food saved by the Android app has no flavor or size.
    expect(Food.fromDoc('x', {'name': 'Kibble'}).description, 'Kibble');
  });

  test('walks', () {
    expect(walkSummary(25, (1.2 * metersPerMile).round()), '25 min · 1.2 mi');
    expect(walkSummary(75, 0), '1 h 15 min');
    expect(Pet(name: 'Rex', species: 'Dog').walks, isTrue);
    expect(Pet(name: 'Felix').walks, isFalse);
    expect(Pet.fromDoc('x', {'name': 'Rex', 'species': 'Dog'}).walks, isTrue);
    expect(Pet.fromDoc('x', {'name': 'Rex', 'species': 'Dog', 'walks': false}).walks, isFalse);
    final w = Walk(petId: 'p', minutes: 30, meters: 2000);
    expect(Walk.fromDoc(w.id, w.toMap()).meters, 2000);
  });

  test('meals keep portion and top off; old meals default to a whole, fresh serving', () {
    final m = Meal(petId: 'p', foodType: 'WET', portion: 2);
    expect(Meal.fromDoc(m.id, m.toMap()).portion, 2);
    final t = Meal(petId: 'p', topOff: true);
    expect(Meal.fromDoc(t.id, t.toMap()).topOff, isTrue);
    final old = Meal.fromDoc('x', {'petId': 'p', 'foodType': 'DRY'});
    expect(old.portion, 4);
    expect(old.topOff, isFalse);
    expect(old.withResult(3, true).portion, 4);
  });
}
