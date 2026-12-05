import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../db.dart';
import '../s89.dart';

/// Escolhe um intervalo de semanas e imprime ou compartilha os formulários S-89 preenchidos.
class FormulariosPage extends StatefulWidget {
  const FormulariosPage({super.key});

  @override
  State<FormulariosPage> createState() => _FormulariosPageState();
}

class _FormulariosPageState extends State<FormulariosPage> {
  List<Map<String, Object?>> _semanas = []; // em ordem cronológica
  int? _de;
  int? _ate;
  List<Map<String, Object?>> _itens = [];
  final Set<int> _desmarcados = {};
  bool _gerando = false;
  bool _temModelo = true;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    final s = (await Db.semanas()).reversed.toList();
    final modelo = await modeloS89Salvo();
    if (!mounted) return;
    _temModelo = modelo != null;
    final segunda = DateTime.now().subtract(Duration(days: DateTime.now().weekday - 1));
    final hoje = fmtIso.format(segunda);
    var i = s.indexWhere((x) => (x['data'] as String).compareTo(hoje) >= 0);
    if (i < 0) i = s.isEmpty ? 0 : s.length - 1;
    setState(() {
      _semanas = s;
      if (s.isNotEmpty) {
        _de = i;
        _ate = (i + 3).clamp(0, s.length - 1);
      }
    });
    await _carregarItens();
  }

  Future<void> _carregarItens() async {
    if (_de == null || _ate == null) return;
    final a = _semanas[_de!]['data'] as String;
    final b = _semanas[_ate!]['data'] as String;
    final r = await Db.designacoesFormulario(a.compareTo(b) <= 0 ? a : b, a.compareTo(b) <= 0 ? b : a);
    if (!mounted) return;
    setState(() {
      _itens = r;
      _desmarcados.clear();
    });
  }

  List<Map<String, Object?>> get _selecionados =>
      [for (final d in _itens) if (!_desmarcados.contains(d['id'])) d];

  String _rotulo(Map<String, Object?> s) => (s['titulo'] as String?) ?? dataBr(s['data'] as String);

  Widget _seletor(String rotulo, int? valor, ValueChanged<int?> mudou) => DropdownButtonFormField<int>(
        initialValue: valor,
        isExpanded: true,
        decoration: InputDecoration(labelText: rotulo, border: const OutlineInputBorder()),
        items: [
          for (var i = 0; i < _semanas.length; i++)
            DropdownMenuItem(
              value: i,
              child: Text('${dataBr(_semanas[i]['data'] as String)} · ${_rotulo(_semanas[i])}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: mudou,
      );

  Future<Uint8List> _gerar(List<Map<String, Object?>> dados) async {
    final modelo = await modeloS89Salvo();
    if (modelo == null) throw StateError('Importe o formulário S-89 em Configurações.');
    return preencherS89(modelo, dados, diaReuniao: Db.diaReuniao.value);
  }

  Future<void> _imprimir() async {
    final dados = _selecionados;
    if (dados.isEmpty) return;
    setState(() => _gerando = true);
    try {
      final bytes = await _gerar(dados);
      await Printing.layoutPdf(name: 'S-89', onLayout: (_) async => bytes);
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  Future<void> _compartilhar() async {
    final dados = _selecionados;
    if (dados.isEmpty) return;
    setState(() => _gerando = true);
    try {
      final bytes = await _gerar(dados);
      await Printing.sharePdf(bytes: bytes, filename: 'S-89.pdf');
    } finally {
      if (mounted) setState(() => _gerando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sel = _selecionados;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Formulários S-89')),
      body: !_temModelo
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Importe o formulário S-89 (PDF) em Configurações para poder imprimir.',
                    textAlign: TextAlign.center),
              ),
            )
          : _semanas.isEmpty
          ? const Center(child: Text('Nenhuma semana cadastrada'))
          : Column(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(spacing: 16, children: [
                  Expanded(child: _seletor('De', _de, (v) {
                    setState(() => _de = v);
                    _carregarItens();
                  })),
                  Expanded(child: _seletor('Até', _ate, (v) {
                    setState(() => _ate = v);
                    _carregarItens();
                  })),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: Text('${sel.length} de ${_itens.length} formulário(s) selecionado(s)', style: tt.titleSmall),
                  ),
                  TextButton(
                    onPressed: () => setState(_desmarcados.clear),
                    child: const Text('Marcar todos'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _desmarcados.addAll(_itens.map((d) => d['id'] as int))),
                    child: const Text('Desmarcar todos'),
                  ),
                ]),
              ),
              const Divider(height: 1),
              Expanded(
                child: _itens.isEmpty
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Nenhuma parte de estudante designada neste intervalo.'),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _itens.length,
                        itemBuilder: (_, i) {
                          final d = _itens[i];
                          final id = d['id'] as int;
                          return CheckboxListTile(
                            value: !_desmarcados.contains(id),
                            onChanged: (v) => setState(() => v! ? _desmarcados.remove(id) : _desmarcados.add(id)),
                            title: Text('${d['estudante']}${d['ajudante'] != null ? '  +  ${d['ajudante']}' : ''}'),
                            subtitle: Text('${dataBr(fmtIso.format(DateTime.parse(d['data'] as String).add(Duration(days: Db.diaReuniao.value - 1))))} · '
                                '${d['numero'] != null ? '${d['numero']}. ' : ''}${d['tema'] ?? tipoDe(d['tipo'] as String).nome}'
                                '${Db.salaB.value ? ' · Sala ${d['sala']}' : ''}'),
                          );
                        },
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(spacing: 12, children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: sel.isEmpty || _gerando ? null : _imprimir,
                        icon: const Icon(Icons.print),
                        label: const Text('Imprimir'),
                      ),
                    ),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: sel.isEmpty || _gerando ? null : _compartilhar,
                        icon: const Icon(Icons.share),
                        label: const Text('Compartilhar PDF'),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
