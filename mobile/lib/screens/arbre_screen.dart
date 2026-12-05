import 'package:flutter/material.dart';

import '../api/client.dart';
import '../db/local_store.dart';
import '../net/offline.dart';
import '../pilotage/arbre.dart';
import '../pilotage/indicateurs.dart';

class ArbreScreen extends StatefulWidget {
  const ArbreScreen({
    super.key,
    required this.api,
    required this.store,
    this.bannerTitle,
    this.onItineraire,
  });

  final ApiClient api;
  final LocalStore store;
  final String? bannerTitle;
  final void Function(String pdvId)? onItineraire;

  @override
  State<ArbreScreen> createState() => _ArbreScreenState();
}

class _ArbreScreenState extends State<ArbreScreen> {
  late Future<List<Map<String, dynamic>>> _future;
  final _search = TextEditingController();
  String _query = '';
  final Map<String, bool> _open = {};

  Future<List<Map<String, dynamic>>> _load() => remoteOrLocal(
        remote: widget.api.listClientsArbre,
        local: widget.store.listClientsArbreLocal,
      );

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = _load());

  void _resetSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  bool _isOpen(String key, bool fallback) => _open[key] ?? fallback;

  void _toggle(String key, bool fallback) {
    setState(() => _open[key] = !_isOpen(key, fallback));
  }

  void _paint(List<Map<String, dynamic>> clients, bool open) {
    setState(() {
      for (final client in clients) {
        _open['c-${client['id']}'] = open;
        final pdvs = client['points_vente'];
        if (pdvs is! List) continue;
        for (final raw in pdvs) {
          if (raw is Map) _open['p-${raw['id']}'] = open;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    String litresOf(int n) => formatLitres(n);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${snap.error}', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(onPressed: _reload, child: const Text('Réessayer')),
              ],
            ),
          );
        }
        final all = snap.data ?? [];
        final shown = filterArbre(all, _query);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: TextField(
                controller: _search,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText:
                      'Filtrer dans l’arborescence (client, PdV, n° série conservateur)...',
                  isDense: true,
                  border: const OutlineInputBorder(),
                  suffixIcon: _query.trim().isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Réinitialiser',
                          onPressed: _resetSearch,
                          icon: const Icon(Icons.clear),
                        ),
                ),
                onChanged: (value) {
                  setState(() {
                    final wasEmpty = _query.trim().isEmpty;
                    _query = value;
                    if (wasEmpty && value.trim().isNotEmpty) {
                      for (final client in filterArbre(all, value)) {
                        _open['c-${client['id']}'] = true;
                        final pdvs = client['points_vente'];
                        if (pdvs is! List) continue;
                        for (final raw in pdvs) {
                          if (raw is Map) _open['p-${raw['id']}'] = true;
                        }
                      }
                    }
                  });
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _paint(all, true),
                      child: const Text('Tout déplier'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _paint(all, false),
                      child: const Text('Tout réduire'),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.bannerTitle != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF08494C),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'REVENDEUR GROS PRINCIPAL',
                      style: TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 0.6),
                    ),
                    Text(
                      widget.bannerTitle!,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Aucun résultat dans l’arborescence.'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final client = shown[index];
                        final cKey = 'c-${client['id']}';
                        final open = _isOpen(cKey, index == 0 && _query.trim().isEmpty);
                        final pdvs = client['points_vente'];
                        final points = pdvs is List
                            ? [for (final raw in pdvs) if (raw is Map) Map<String, dynamic>.from(raw)]
                            : <Map<String, dynamic>>[];
                        final meta = [client['responsable'], client['telephone']]
                            .where((v) => v != null && '$v'.isNotEmpty)
                            .join(' · ');
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: Column(
                            children: [
                              ListTile(
                                onTap: () => _toggle(cKey, index == 0 && _query.trim().isEmpty),
                                leading: Icon(open ? Icons.expand_more : Icons.chevron_right),
                                title: Text(client['raison_sociale']?.toString() ?? ''),
                                subtitle: Text(
                                  '${client['code'] ?? ''}${meta.isEmpty ? '' : ' · $meta'}\n'
                                  '${asInt(client['nb_pdv'])} PdV · ${asInt(client['nb_frigos'])} conservateurs · ${litresOf(asInt(client['volume_total_litres']))} L',
                                ),
                                isThreeLine: true,
                                trailing: Text(client['actif'] == false ? 'Inactif' : 'Actif'),
                              ),
                              if (open)
                                for (final pdv in points) _pdv(pdv),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _pdv(Map<String, dynamic> pdv) {
    final key = 'p-${pdv['id']}';
    final open = _isOpen(key, false);
    final place = [pdv['adresse'], pdv['ville_nom']].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    final frigos = pdv['frigos'];
    final groups = frigosParEtat(frigos is List ? frigos : const []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        ListTile(
          dense: true,
          onTap: () => _toggle(key, false),
          leading: Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20),
          title: Text(pdv['nom']?.toString() ?? ''),
          subtitle: place.isEmpty ? null : Text(place),
          trailing: widget.onItineraire == null
              ? null
              : TextButton(
                  onPressed: () => widget.onItineraire!(pdv['id']?.toString() ?? ''),
                  child: const Text('Itinéraire'),
                ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (groups.isEmpty) const Text('Aucun conservateur affecté'),
                for (final group in groups) ...[
                  Text(
                    '${group.n} ${etatLabel(group.etat, group.n)} · ${formatLitres(group.litres)} L',
                    style: TextStyle(fontWeight: FontWeight.w700, color: _etatColor(group.etat)),
                  ),
                  for (final frigo in group.items)
                    Text(
                      '${frigo['numero_serie']}${frigo['volume_litres'] == null ? '' : ' · ${asInt(frigo['volume_litres'])} L'}',
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

Color _etatColor(String etat) {
  switch (etat) {
    case 'FONCTIONNEL':
      return const Color(0xFF1F8A3B);
    case 'EN_PANNE':
      return const Color(0xFFD12323);
    case 'EN_MAINTENANCE':
      return const Color(0xFFD97808);
    default:
      return const Color(0xFF5C6770);
  }
}
