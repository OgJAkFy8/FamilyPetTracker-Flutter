import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import 'widgets.dart';

class PetEditScreen extends ConsumerStatefulWidget {
  const PetEditScreen({super.key, this.petId});
  final String? petId;
  @override
  ConsumerState<PetEditScreen> createState() => _PetEditScreenState();
}

class _PetEditScreenState extends ConsumerState<PetEditScreen> {
  static const speciesOptions = ['Cat', 'Dog', 'Bird', 'Rabbit', 'Fish', 'Other'];
  final name = TextEditingController();
  final notes = TextEditingController();
  String species = 'Cat';
  String? photoPath;
  bool outdoor = false;
  bool? walks;
  Pet? existing;

  @override
  void initState() {
    super.initState();
    existing = (ref.read(petsProvider).value ?? const <Pet>[]).where((p) => p.id == widget.petId).firstOrNull;
    final p = existing;
    if (p != null) {
      name.text = p.name;
      notes.text = p.notes;
      species = speciesOptions.contains(p.species) ? p.species : 'Other';
      photoPath = p.photoPath;
      outdoor = p.outdoor;
      walks = p.walks;
    }
  }

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = existing;
    final preview = Pet(id: p?.id, name: name.text, species: species, photoPath: photoPath);
    return Scaffold(
      appBar: AppBar(
        title: Text(p == null ? 'New pet' : 'Edit ${p.name}'),
        actions: [
          if (p != null)
            IconButton(
              tooltip: 'Delete pet',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirmDelete(context, '${p.name} and all their history')) return;
                ref.read(storeProvider).deletePet(p);
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(child: PetAvatar(preview, size: 96)),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final path = await takePhoto();
                  if (path != null) setState(() => photoPath = path);
                },
                icon: const Icon(Icons.photo_camera),
                label: const Text('Take photo'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final path = await takePhoto(source: ImageSource.gallery);
                  if (path != null) setState(() => photoPath = path);
                },
                icon: const Icon(Icons.photo_library),
                label: const Text('Choose photo'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Labeled(
            'Kind of animal',
            Wrap(
              spacing: 8,
              children: [
                for (final s in speciesOptions) ChoiceChip(label: Text(s), selected: species == s, onSelected: (_) => setState(() => species = s)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Comes and goes'),
            subtitle: const Text('For outdoor or feral pets: shows Arrived and Left buttons.'),
            value: outdoor,
            onChanged: (v) => setState(() => outdoor = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Goes on walks'),
            subtitle: const Text('Shows a Walk button and walk times, e.g. for dogs.'),
            value: walks ?? species == 'Dog',
            onChanged: (v) => setState(() => walks = v),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: notes,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Notes (vet, allergies...)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: name.text.trim().isEmpty
                ? null
                : () {
                    final base = existing ?? Pet(name: name.text.trim());
                    ref
                        .read(storeProvider)
                        .savePet(
                          base.copyWith(
                            name: name.text.trim(),
                            species: species,
                            notes: notes.text.trim(),
                            photoPath: photoPath,
                            clearPhoto: photoPath == null,
                            outdoor: outdoor,
                            walks: walks ?? species == 'Dog',
                          ),
                        );
                    Navigator.pop(context);
                  },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
