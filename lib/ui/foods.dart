// The household's foods: scan a barcode to add one (details filled in from online
// product databases), import a list from a CSV file, and fix any name, brand, flavor
// or size.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/food_csv.dart';
import '../data/food_lookup.dart';
import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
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
  final barcode = TextEditingController(text: food.barcode ?? '');
  final sizeLower = food.size.toLowerCase();
  var type = (sizeLower.contains('lb') || sizeLower.contains('kg')) ? FoodType.dry : FoodType.wet;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<String>(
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
            TextField(
              controller: barcode,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Barcode (optional)', border: OutlineInputBorder()),
            ),
            Row(children: [
              if (!isNew) TextButton.icon(onPressed: () => Navigator.pop(c, 'delete'), icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
              FilledButton(onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(c, 'save'), child: const Text('Save')),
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
    barcode: barcode.text.trim().isEmpty ? null : barcode.text.trim(),
  );
  for (final t in [name, brand, flavor, size, barcode]) {
    t.dispose();
  }
  if (saved == 'delete' && context.mounted) {
    if (await confirmDelete(context, '${food.description} from the food list (past feedings keep their entries)')) ref.read(storeProvider).deleteFood(food);
    return null;
  }
  if (saved != 'save') return null;
  ref.read(storeProvider).saveFood(result);
  return (result, type);
}

class FoodsScreen extends ConsumerWidget {
  const FoodsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The built-in unspecified foods aren't listed: they can't be edited, deleted or downloaded.
    final foods = ref.list(foodsProvider).where((f) => !isGenericFood(f.id)).toList()
      ..sort((a, b) => '${a.brand} ${a.name}'.toLowerCase().compareTo('${b.brand} ${b.name}'.toLowerCase()));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Foods'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Add, download or upload',
            onSelected: (v) => switch (v) {
              'add' => editFood(context, ref, Food(name: ''), isNew: true),
              'download' => shareFoodsCsv(context, foods),
              _ => importFoodsCsv(context, ref),
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'add', child: ListTile(leading: Icon(Icons.add), title: Text('Add a food by hand'))),
              PopupMenuItem(
                value: 'download',
                enabled: foods.isNotEmpty,
                child: const ListTile(leading: Icon(Icons.download), title: Text('Download list (CSV)')),
              ),
              const PopupMenuItem(value: 'upload', child: ListTile(leading: Icon(Icons.upload_file), title: Text('Upload list (CSV)'))),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => scanAndConfirmFood(context, ref),
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan a food'),
      ),
      body: foods.isEmpty
          ? const Center(child: EmptyState('🥫', 'No foods yet', 'Scan a can or bag to add it, or upload a list from a CSV file (menu at top right).'))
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

/// Seeds the food list from a CSV file (or pasted text): name, brand, flavor, size, barcode.
Future<void> importFoodsCsv(BuildContext context, WidgetRef ref) async {
  final how = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('Upload foods from a CSV', style: Theme.of(c).textTheme.titleLarge),
          const Text(
            'Columns: name, brand, flavor, size, barcode. Put those names in the first row, in any order; only name is needed. '
            "Foods already in the list (same barcode, or same name, brand, flavor and size) are updated, not doubled. "
            'A downloaded list also has an id column. It\'s optional: rows with a barcode match by barcode. Keep it for foods without one, so a new name updates the same food.',
          ),
          Container(
            padding: const EdgeInsets.all(8),
            color: Theme.of(c).colorScheme.surfaceContainerHighest,
            child: const Text(foodCsvExample, style: TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ),
          Text('Tip: in Excel, format the barcode column as Text so leading zeros are kept.', style: Theme.of(c).textTheme.bodySmall),
          FilledButton.icon(onPressed: () => Navigator.pop(c, 'file'), icon: const Icon(Icons.folder_open), label: const Text('Choose a CSV file')),
          OutlinedButton.icon(onPressed: () => Navigator.pop(c, 'paste'), icon: const Icon(Icons.content_paste), label: const Text('Paste the text')),
        ],
      ),
    ),
  );
  if (how == null || !context.mounted) return;
  String? text;
  if (how == 'file') {
    try {
      final file = await FilePicker.pickFile(dialogTitle: 'Choose a CSV file');
      text = await file?.xFile.readAsString();
    } catch (e) {
      if (context.mounted) showMessage(context, "Couldn't read that file. Is it a CSV saved as text?");
      return;
    }
  } else {
    final controller = TextEditingController();
    text = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Paste the CSV'),
        content: TextField(
          controller: controller,
          maxLines: 10,
          minLines: 5,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(hintText: foodCsvExample, border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, controller.text), child: const Text('Next')),
        ],
      ),
    );
    controller.dispose();
  }
  if (text == null || !context.mounted) return;
  final result = foodsFromCsv(text, (ref.read(foodsProvider).value ?? const <Food>[]).where((f) => !isGenericFood(f.id)).toList());
  if (result.all.isEmpty) {
    showMessage(context, 'No foods found. The first column (or one headed "name") needs the food name.');
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Import foods?'),
      content: Text(
        [
          if (result.added.isNotEmpty) 'Add ${plural(result.added.length, 'new food')}',
          if (result.updated.isNotEmpty) 'Update ${plural(result.updated.length, 'food')} already in the list',
          if (result.skipped > 0) 'Skip ${plural(result.skipped, 'row')} with no name or listed twice',
        ].join('\n'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Import')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final store = ref.read(storeProvider);
  for (final f in result.all) {
    store.saveFood(f);
  }
  showMessage(context, 'Imported ${plural(result.all.length, 'food')}.');
}

/// Sends the food list as a CSV file: save it to Files or Drive, or email it, edit it
/// in a spreadsheet, and upload it again. Rows keep their id, so edits update the same
/// foods.
Future<void> shareFoodsCsv(BuildContext context, List<Food> foods) async {
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(utf8.encode(foodsToCsv(foods)), mimeType: 'text/csv', name: 'pet-foods.csv')],
      fileNameOverrides: ['pet-foods.csv'],
      subject: 'Pet Tracker foods',
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}
