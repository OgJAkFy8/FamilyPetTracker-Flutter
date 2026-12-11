import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pettracker/data/food_lookup.dart';
import 'package:pettracker/data/models.dart';

void main() {
  test('barcode lookup fills name, brand, flavor and size', () async {
    final client = MockClient((req) async {
      expect(req.url.path, '/api/v2/product/017800149389.json');
      return http.Response(
          jsonEncode({
            'status': 1,
            'product': {'product_name': 'Friskies Pate Salmon Dinner', 'brands': 'Friskies,Purina', 'quantity': '5.5 oz'}
          }),
          200);
    });
    final info = await lookUpBarcode('017800149389', client: client);
    expect(info!.brand, 'Friskies');
    expect(info.name, 'Pate');
    expect(info.flavor, 'Salmon Dinner');
    expect(info.size, '5.5 oz');
  });

  test('falls back to the second database, and gives up quietly', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      if (req.url.host.contains('openpetfoodfacts')) return http.Response(jsonEncode({'status': 0}), 200);
      return http.Response(jsonEncode({'status': 1, 'product': {'product_name': 'Dog Biscuits', 'brands': 'Milk-Bone'}}), 200);
    });
    expect((await lookUpBarcode('1', client: client))!.name, 'Dog Biscuits');
    expect(calls, 2);
    final offline = MockClient((_) async => throw Exception('no signal'));
    expect(await lookUpBarcode('1', client: offline), isNull);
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
