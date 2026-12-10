import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db.dart';
import '../layout.dart';
import '../lista_txt.dart' show chaveOrdem;
import '../visual.dart';

/// Períodos prontos: (rótulo, meses para trás; null = tudo).
const _periodos = [
  ('3 meses', 3),
  ('6 meses', 6),
  ('12 meses', 12),
  ('Este ano', 0),
  ('Tudo', null),
];

class EstatisticasPage extends StatefulWidget {
  /// A aba está à vista: ao voltar para ela, o ranking é recalculado.
  final bool ativa;

  const EstatisticasPage({super.key, this.ativa = true});

  @override
  State<EstatisticasPage> createState() => _EstatisticasPageState();
}

class _EstatisticasPageState extends State<EstatisticasPage> {
  String _consulta = 'oracao';
  String _periodo = '6 meses';
  DateTimeRange? _personalizado;
  List<(String, int)>? _ranking;

  /// Aptos para a designação que não a fizeram no período.
  List<String> _zerados = [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didUpdateWidget(EstatisticasPage old) {
    super.didUpdateWidget(old);
    if (widget.ativa && !old.ativa) _carregar();
  }

  /// (de, até) do período escolhido; null = sem limite. Semanas já designadas à frente entram.
  (DateTime?, DateTime?) get _intervalo {
    if (_personalizado != null) return (_personalizado!.start, _personalizado!.end);
    final meses = _periodos.firstWhere((p) => p.$1 == _periodo).$2;
    final hoje = DateTime.now();
    return switch (meses) {
      null => (null, null),
      0 => (DateTime(hoje.year), null),
      final m => (DateTime(hoje.year, hoje.month - m, hoje.day), null),
    };
  }

  String get _descricaoPeriodo {
    final (de, ate) = _intervalo;
    if (de == null) return 'Todo o histórico';
    if (ate == null) return 'De ${fmtData.format(de)} em diante';
    return 'De ${fmtData.format(de)} a ${fmtData.format(ate)}';
  }

  Future<void> _carregar() async {
    final (de, ate) = _intervalo;
    // A semana é gravada pela segunda-feira: começa 6 dias antes para pegar a semana em que [de] cai.
    final r = await Db.ranking(
      _consulta,
      de: de == null ? null : fmtIso.format(de.subtract(const Duration(days: 6))),
      ate: ate == null ? null : fmtIso.format(ate),
    );
    final feitos = {for (final x in r) x.$1};
    final zerados = [
      for (final e in await Db.estudantes())
        if (aptoParaConsulta(_consulta, e) && !feitos.contains(e['nome'])) e['nome'] as String,
    ]..sort((a, b) => chaveOrdem(a).compareTo(chaveOrdem(b)));
    if (mounted) {
      setState(() {
        _ranking = r;
        _zerados = zerados;
      });
    }
  }

  void _escolher(String consulta) {
    setState(() => _consulta = consulta);
    _carregar();
  }

  Future<void> _escolherPeriodo(String p) async {
    if (p == 'Personalizado') {
      final hoje = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(hoje.year + 2),
        initialDateRange: _personalizado ?? DateTimeRange(start: DateTime(hoje.year, hoje.month - 6, hoje.day), end: hoje),
        helpText: 'Período do ranking',
      );
      if (r == null) return;
      setState(() {
        _personalizado = r;
        _periodo = p;
      });
    } else {
      setState(() {
        _personalizado = null;
        _periodo = p;
      });
    }
    _carregar();
  }

  String get _rotulo => consultasRanking.firstWhere((c) => c.$1 == _consulta).$2;

  /// Posição de cada linha: empatados ficam na mesma posição (1, 2, 2, 4...).
  List<int> _posicoes(List<(String, int)> r) {
    final p = <int>[];
    for (var i = 0; i < r.length; i++) {
      p.add(i > 0 && r[i].$2 == r[i - 1].$2 ? p[i - 1] : i + 1);
    }
    return p;
  }

  Future<void> _copiar() async {
    final r = _ranking ?? [];
    final pos = _posicoes(r);
    await Clipboard.setData(ClipboardData(text: [
      'Ranking · $_rotulo',
      _descricaoPeriodo,
      '',
      for (var i = 0; i < r.length; i++) '${pos[i]}. ${r[i].$1} (${r[i].$2})',
      for (final n in _zerados) '${r.length + 1}. $n (0)',
    ].join('\n')));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ranking copiado')));
  }

  Widget _filtroPeriodo() => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in [..._periodos.map((p) => p.$1), 'Personalizado'])
          ChoiceChip(
            label: Text(p),
            avatar: p == 'Personalizado' ? const Icon(Icons.date_range, size: 18) : null,
            selected: _periodo == p,
            onSelected: (_) => _escolherPeriodo(p),
          ),
      ]);

  Widget _lista() {
    final r = _ranking;
    if (r == null) return const Center(child: CircularProgressIndicator());
    if (r.isEmpty && _zerados.isEmpty) return const Center(child: Text('Ninguém fez essa designação no período'));
    final cs = Theme.of(context).colorScheme;
    final pos = _posicoes(r);
    final maximo = r.isEmpty ? 1 : r.first.$2;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
      itemCount: r.length + _zerados.length,
      itemBuilder: (_, i) => i >= r.length
          ? ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: cs.errorContainer,
                child: Text('${r.length + 1}', style: TextStyle(fontSize: 13, color: cs.onErrorContainer)),
              ),
              title: Text('${_zerados[i - r.length]}  (0)',
                  style: TextStyle(color: cs.error, fontWeight: FontWeight.w600)),
            )
          : ListTile(
        dense: true,
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: pos[i] <= 3 ? cs.primaryContainer : cs.surfaceContainerHighest,
          child: Text('${pos[i]}', style: const TextStyle(fontSize: 13)),
        ),
        title: Text.rich(TextSpan(children: [
          TextSpan(text: r[i].$1),
          TextSpan(text: '  (${r[i].$2})', style: const TextStyle(fontWeight: FontWeight.bold)),
        ])),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: LinearProgressIndicator(value: r[i].$2 / maximo, minHeight: 4, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final largo = telaLarga(context);
    final total = _ranking?.fold(0, (s, x) => s + x.$2) ?? 0;
    final cabecalho = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (!largo) ...[
          DropdownMenu<String>(
            initialSelection: _consulta,
            label: const Text('Designação'),
            expandedInsets: EdgeInsets.zero,
            onSelected: (c) => c == null ? null : _escolher(c),
            dropdownMenuEntries: [for (final c in consultasRanking) DropdownMenuEntry(value: c.$1, label: c.$2)],
          ),
          const SizedBox(height: 12),
        ],
        _filtroPeriodo(),
        const SizedBox(height: 12),
        Text('Ranking · $_rotulo', style: tt.titleLarge),
        Text(
          '$_descricaoPeriodo · ${_ranking?.length ?? 0} pessoa(s), $total vez(es)'
          '${_zerados.isEmpty ? '' : ' · ${_zerados.length} apta(s) sem nenhuma'}',
          style: tt.bodySmall,
        ),
      ]),
    );
    final ranking = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      cabecalho,
      const Divider(height: 1),
      Expanded(child: _lista()),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Estatísticas'),
        actions: [
          IconButton(
            tooltip: 'Copiar ranking',
            icon: const Icon(Icons.copy),
            onPressed: (_ranking ?? []).isEmpty && _zerados.isEmpty ? null : _copiar,
          ),
        ],
      ),
      body: !largo
          ? ranking
          : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(
                width: 300,
                child: ListView(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('Ranking por designação', style: tt.titleSmall),
                  ),
                  for (final c in consultasRanking)
                    ListTile(
                      dense: true,
                      selected: c.$1 == _consulta,
                      title: Text(c.$2),
                      onTap: () => _escolher(c.$1),
                    ),
                ]),
              ),
              const Divisoria(),
              Expanded(child: ranking),
            ]),
    );
  }
}
