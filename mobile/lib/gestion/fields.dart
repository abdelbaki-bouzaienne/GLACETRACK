import 'package:flutter/material.dart';

import '../widgets/entity_mark.dart';

const pdvTypes = [
  ('EPICERIE', 'Épicerie'),
  ('SUPERETTE', 'Superette'),
  ('SUPERMARCHE', 'Supermarché'),
  ('GRANDE_SURFACE', 'Grande surface'),
  ('AUTRE', 'Autre'),
];

const frigoEtats = [
  ('FONCTIONNEL', 'Fonctionnel'),
  ('EN_MAINTENANCE', 'En maintenance'),
  ('EN_PANNE', 'En panne'),
  ('HORS_SERVICE', 'Hors service'),
];

const contratTypes = [
  ('EQUIPEMENT', 'Engagement équipements (PdV)'),
  ('REVENDEUR_DETAILLE', 'Contrat détaillant'),
  ('REVENDEUR_GROS', 'Contrat revendeur gros'),
  ('AUTRE', 'Autre'),
];

const contratStatuts = [
  ('BROUILLON', 'Brouillon'),
  ('ACTIF', 'Actif'),
  ('RESILIE', 'Résilié'),
];

const interventionTypes = [
  ('CORRECTIVE', 'Corrective'),
  ('PREVENTIVE', 'Préventive'),
  ('INSTALLATION', 'Installation'),
  ('RETRAIT', 'Retrait'),
];

int versionOf(Map<String, dynamic> row) =>
    (row['version'] as num?)?.toInt() ?? 1;

String todayIso() {
  final n = DateTime.now();
  final m = n.month.toString().padLeft(2, '0');
  final d = n.day.toString().padLeft(2, '0');
  return '${n.year}-$m-$d';
}

String? blankToNull(String value) {
  final t = value.trim();
  return t.isEmpty ? null : t;
}

Future<bool> confirmAction(BuildContext context, String message) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmer')),
      ],
    ),
  );
  return ok == true;
}

Future<Map<String, dynamic>?> pickRow(
  BuildContext context, {
  required String title,
  required List<Map<String, dynamic>> rows,
  required String Function(Map<String, dynamic> row) label,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      var query = '';
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final shown = rows.where((r) {
            if (query.isEmpty) return true;
            return label(r).toLowerCase().contains(query);
          }).toList();
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child:
                        Text(title, style: Theme.of(ctx).textTheme.titleMedium),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Rechercher',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          setSheet(() => query = v.trim().toLowerCase()),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(label(shown[i])),
                        onTap: () => Navigator.pop(ctx, shown[i]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class LabeledDropdown extends StatelessWidget {
  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<(String, String)> items;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: items.any((e) => e.$1 == value) ? value : items.first.$1,
      decoration:
          InputDecoration(labelText: label, border: const OutlineInputBorder()),
      items: [
        for (final item in items)
          DropdownMenuItem(value: item.$1, child: Text(item.$2)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

class SaveBar extends StatelessWidget {
  const SaveBar({
    super.key,
    required this.busy,
    required this.label,
    required this.onSave,
    this.onDelete,
  });

  final bool busy;
  final String label;
  final VoidCallback onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: busy ? null : onSave,
          style: FilledButton.styleFrom(
            backgroundColor: EntityMark.tile,
            foregroundColor: const Color(0xFF142028),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ActionDisc(
                color: label == 'Créer' ? EntityMark.add : EntityMark.edit,
                icon: label == 'Créer' ? Icons.add : Icons.edit,
              ),
              const SizedBox(width: 10),
              Text(busy ? 'Enregistrement…' : label),
            ],
          ),
        ),
        if (onDelete != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: busy ? null : onDelete,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF142028),
              side: const BorderSide(color: Color(0xFFD6E4F2)),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ActionDisc(color: EntityMark.delete, icon: Icons.delete_outline),
                SizedBox(width: 10),
                Text('Désactiver / supprimer'),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
