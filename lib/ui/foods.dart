// The household's foods: scan a barcode to add one (details filled in from online
// product databases), and fix any name, brand, flavor or size.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/food_lookup.dart';
import '../data/models.dart';
import '../state.dart';
import 'widgets.dart';

/// Scans a barcode, looks it up, and lets the person check the details before saving.
/// Returns the saved food and whether it's dry or wet, or null if they gave up.
Future<(Food, FoodType)?> scanAndConfirmFood(BuildContext context, WidgetRef ref) async {
  final code = await scanBarcode(context);
  if (code == null || !context.mounted) return null;
  final foods = ref.read(foodsProvider).value ?? const <Food>[];
  final known = foods.where((f) => barcodeVariants(code).contains(f.barcode)).firstOrNull;
  if (known != null) return editFood(context, ref, known, note: 'You already have this one.');

  final info = await showDialog<FoodInfo?>(
    context: context,
    barrierDismissible: false,
    builder: (c) {
      lookUpBarcode(code).then((i) {
        if (c.mounted) Navigator.pop(c, i);
      });
      return const AlertDialog(content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Text('Looking it up...')]));
    },
  );
  if (!context.mounted) return null;
  final draft = Food(name: info?.name ?? '', brand: info?.brand ?? '', flavor: info?.flavor ?? '', size: info?.size ?? '', barcode: code);
  return editFood(
    context,
    ref,
    draft,
    isNew: true,
    note: info == null ? "This barcode isn't in the online databases. Type the details and it'll be remembered." : 'Found online. Check it and fix anything that\'s off.',
  );
}

/// Shows a food's details to check or change. Saves and returns it, or null.
Future<(Food, FoodType)?> editFood(BuildContext context, WidgetRef ref, Food food, {bool isNew = false, String? note}) async {
  final name = TextEditingController(text: food.name);
  final brand = TextEditingController(text: food.brand);
  final flavor = TextEditingController(text: food.flavor);
  final size = TextEditingController(text: food.size);
  final sizeLower = food.size.toLowerCase();
  var type = (sizeLower.contains('lb') || sizeLower.contains('kg')) ? FoodType.dry : FoodType.wet;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
            Text(isNew ? 'New food' : 'Food', style: Theme.of(c).textTheme.titleLarge),
            if (note != null) Text(note),
            TextField(controller: brand, decoration: const InputDecoration(labelText: 'Brand', border: OutlineInputBorder())),
            TextField(
              controller: name,
              onChanged: (_) => setLocal(() {}),
              decoration: const InputDecoration(labelText: 'Name, e.g. Pate', border: OutlineInputBorder()),
            ),
            Row(children: [
              Expanded(child: TextField(controller: flavor, decoration: const InputDecoration(labelText: 'Flavor', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              SizedBox(width: 120, child: TextField(controller: size, decoration: const InputDecoration(labelText: 'Size', border: OutlineInputBorder()))),
            ]),
            Wrap(spacing: 8, children: [
              for (final t in [FoodType.dry, FoodType.wet, FoodType.treat])
                ChoiceChip(label: Text(t.label), selected: type == t, onSelected: (_) => setLocal(() => type = t)),
            ]),
            if (food.barcode != null) Text('Barcode ${food.barcode}', style: Theme.of(c).textTheme.bodySmall),
            Row(children: [
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Save')),
            ]),
          ]),
        ),
      ),
    ),
  );
  final result = Food(
    id: food.id,
    name: name.text.trim(),
    brand: brand.text.trim(),
    flavor: flavor.text.trim(),
    size: size.text.trim(),
    barcode: food.barcode,
  );
  for (final t in [name, brand, flavor, size]) {
    t.dispose();
  }
  if (saved != true) return null;
  ref.read(storeProvider).saveFood(result);
  return (result, type);
}

class FoodsScreen extends ConsumerWidget {
  const FoodsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foods = ref.list(foodsProvider)..sort((a, b) => '${a.brand} ${a.name}'.toLowerCase().compareTo('${b.brand} ${b.name}'.toLowerCase()));
    return Scaffold(
      appBar: AppBar(title: const Text('Foods')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => scanAndConfirmFood(context, ref),
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan a food'),
      ),
      body: foods.isEmpty
          ? const Center(child: EmptyState('🥫', 'No foods yet', 'Scan a can or bag to add it, with its brand, flavor and size.'))
          : ListView(padding: const EdgeInsets.only(bottom: 88), children: [
              for (final f in foods)
                ListTile(
                  title: Text([f.brand, f.name].where((s) => s.isNotEmpty).join(' ')),
                  subtitle: Text([f.flavor, f.size].where((s) => s.isNotEmpty).join(' · ').ifEmptyThen(f.barcode == null ? 'No barcode' : 'Barcode ${f.barcode}')),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => editFood(context, ref, f),
                ),
            ]),
    );
  }
}

extension on String {
  String ifEmptyThen(String other) => isEmpty ? other : this;
}
