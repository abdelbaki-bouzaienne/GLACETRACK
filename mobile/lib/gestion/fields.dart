import 'package:flutter/material.dart';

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

/// Normalise pour recherche (casse + accents).
String foldSearch(String input) {
  const from = 'àáâäãåāăąçćčđďèéêëēėęěğǵḧìíîïīįĺľñńǹňôöòóõøōőṕŕřßśšşșťțûüùúūǘůűųẃẍÿýžźż';
  const to = 'aaaaaaaaaccdddeeeeeeeegghiiiiiiillnnnnooooooooprrsssssttuuuuuuuuuwxyyzzz';
  final lower = input.toLowerCase().trim();
  final buf = StringBuffer();
  for (final rune in lower.runes) {
    final ch = String.fromCharCode(rune);
    final i = from.indexOf(ch);
    buf.write(i >= 0 ? to[i] : ch);
  }
  return buf.toString();
}

bool labelMatches(String label, String query) {
  final q = foldSearch(query);
  if (q.isEmpty) return true;
  return foldSearch(label).contains(q);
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
      final searchFocus = FocusNode();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (searchFocus.canRequestFocus) searchFocus.requestFocus();
      });
      return StatefulBuilder(
        builder: (ctx, setSheet) {
          final shown = rows.where((r) => labelMatches(label(r), query)).toList();
          void selectIfUnique() {
            if (shown.length == 1) {
              Navigator.pop(ctx, shown.first);
              return;
            }
            final exact = shown.where((r) => foldSearch(label(r)) == foldSearch(query));
            if (exact.length == 1) Navigator.pop(ctx, exact.first);
          }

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
                      focusNode: searchFocus,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Taper pour rechercher…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) {
                        setSheet(() => query = v);
                        final filtered =
                            rows.where((r) => labelMatches(label(r), v)).toList();
                        if (filtered.length == 1 &&
                            foldSearch(label(filtered.first)) == foldSearch(v)) {
                          Navigator.pop(ctx, filtered.first);
                        }
                      },
                      onSubmitted: (_) => selectIfUnique(),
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

/// Combo saisie + filtre : taper pour chercher, Entrée sélectionne si un seul résultat.
class SearchablePickField extends StatefulWidget {
  const SearchablePickField({
    super.key,
    required this.label,
    required this.rows,
    required this.itemLabel,
    required this.onSelected,
    this.valueId,
    this.valueLabel,
    this.enabled = true,
    this.hintText = 'Taper pour rechercher…',
  });

  final String label;
  final String? valueId;
  final String? valueLabel;
  final List<Map<String, dynamic>> rows;
  final String Function(Map<String, dynamic>) itemLabel;
  final ValueChanged<Map<String, dynamic>> onSelected;
  final bool enabled;
  final String hintText;

  @override
  State<SearchablePickField> createState() => _SearchablePickFieldState();
}

class _SearchablePickFieldState extends State<SearchablePickField> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();
  List<Map<String, dynamic>> _options = const [];
  bool _menuOpen = false;
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.valueLabel ?? '');
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant SearchablePickField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus &&
        widget.valueLabel != oldWidget.valueLabel &&
        (widget.valueLabel ?? '') != _controller.text) {
      _controller.text = widget.valueLabel ?? '';
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) {
      _openBrowse();
    } else if (_menuOpen || _typing) {
      setState(() {
        _menuOpen = false;
        _typing = false;
      });
      if (widget.valueLabel != null &&
          _controller.text.trim() != widget.valueLabel) {
        _controller.text = widget.valueLabel!;
      }
    }
  }

  void _openBrowse() {
    if (_menuOpen && !_typing && identical(_options, widget.rows)) {
      // Déjà ouvert avec la liste complète — évite setState en boucle (lent).
      return;
    }
    setState(() {
      _options = widget.rows;
      _menuOpen = true;
      _typing = false;
    });
    // Sélectionne tout le texte (« Tous… » / valeur) pour que la frappe remplace.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_focus.hasFocus || !mounted) return;
      final text = _controller.text;
      if (text.isEmpty) return;
      _controller.selection =
          TextSelection(baseOffset: 0, extentOffset: text.length);
    });
  }

  void _filter(String query) {
    final filtered = widget.rows
        .where((r) => labelMatches(widget.itemLabel(r), query))
        .toList();
    setState(() {
      _options = filtered;
      _menuOpen = true;
      _typing = true;
    });
    _maybeAutoSelect(query, filtered);
  }

  void _maybeAutoSelect(String query, List<Map<String, dynamic>> filtered) {
    if (filtered.length != 1) return;
    final label = widget.itemLabel(filtered.first);
    if (foldSearch(label) != foldSearch(query)) return;
    _apply(filtered.first);
  }

  void _apply(Map<String, dynamic> row) {
    final label = widget.itemLabel(row);
    _controller.text = label;
    setState(() {
      _menuOpen = false;
      _typing = false;
    });
    _focus.unfocus();
    widget.onSelected(row);
  }

  void _submit() {
    final q = _controller.text;
    final filtered =
        widget.rows.where((r) => labelMatches(widget.itemLabel(r), q)).toList();
    if (filtered.length == 1) {
      _apply(filtered.first);
      return;
    }
    final exact = filtered
        .where((r) => foldSearch(widget.itemLabel(r)) == foldSearch(q))
        .toList();
    if (exact.length == 1) _apply(exact.first);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focus,
          enabled: widget.enabled,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hintText,
            border: const OutlineInputBorder(),
            suffixIcon: Icon(
              _menuOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down,
            ),
          ),
          onTap: _openBrowse,
          onChanged: _filter,
          onSubmitted: (_) => _submit(),
        ),
        if (_menuOpen && widget.enabled)
          Material(
            elevation: 3,
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: _options.isEmpty
                  ? ListTile(
                      dense: true,
                      title: Text(_typing ? 'Aucun résultat' : 'Aucun élément'),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: _options.length,
                      itemBuilder: (_, i) {
                        final row = _options[i];
                        final selected =
                            widget.valueId != null &&
                            row['id']?.toString() == widget.valueId;
                        return ListTile(
                          dense: true,
                          selected: selected,
                          title: Text(
                            widget.itemLabel(row),
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _apply(row),
                        );
                      },
                    ),
            ),
          ),
      ],
    );
  }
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
    final current = items.any((e) => e.$1 == value) ? value : items.first.$1;
    return LayoutBuilder(
      builder: (context, constraints) {
        return DropdownMenu<String>(
          key: ValueKey('$label-$current-${items.length}'),
          initialSelection: current,
          label: Text(label),
          width: constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.sizeOf(context).width - 32,
          enableFilter: true,
          enableSearch: true,
          requestFocusOnTap: true,
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            isDense: true,
          ),
          dropdownMenuEntries: [
            for (final item in items)
              DropdownMenuEntry<String>(value: item.$1, label: item.$2),
          ],
          onSelected: (v) {
            if (v != null) onChanged(v);
          },
        );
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
    this.deleteLabel = 'Supprimer',
  });

  final bool busy;
  final String label;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  final String deleteLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (busy) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            'Enregistrement en cours — ne retapez pas.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: busy ? null : onSave,
          child: Text(busy ? 'Enregistrement…' : label),
        ),
        if (onDelete != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: busy ? null : onDelete,
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
              side: BorderSide(color: scheme.error),
            ),
            child: Text(deleteLabel),
          ),
        ],
      ],
    );
  }
}
