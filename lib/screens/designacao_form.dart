import 'package:flutter/material.dart';

import '../db.dart';
import '../diretrizes.dart'
    show Aguardando, aguardandoRodada, ajudanteSoNaParte, carregarDiretrizes, carregarRecusas, historicoAte;
import 'estudantes.dart' show corGrupo;
import '../visual.dart';

class DesignacaoForm extends StatefulWidget {
  final String semanaData;
  final Map<String, Object?> parte;
  final String sala;
  final Map<String, Object?>? designacao;
  final Set<String> nomesNaSemana;

  const DesignacaoForm({
    super.key,
    required this.semanaData,
    required this.parte,
    required this.sala,
    required this.designacao,
    required this.nomesNaSemana,
  });

  @override
  State<DesignacaoForm> createState() => _DesignacaoFormState();
}

class _DesignacaoFormState extends State<DesignacaoForm> {
  late final Tipo _tipo = tipoDe(widget.parte['tipo'] as String);
  String? _estudante;
  String? _ajudante;
  List<Map<String, Object?>> _estudantes = [];
  Map<String, Ultima> _ultimas = {};
  bool _soNaParte = false;

  /// Quem recusou e ainda espera a rodada do grupo: vai para o fim da lista, e o "Próximo" pula.
  Map<String, Aguardando> _aguardando = {};
  Set<String> get _ocupados => {...widget.nomesNaSemana, ..._aguardando.keys};

  @override
  void initState() {
    super.initState();
    final d = widget.designacao;
    _estudante = d?['estudante'] as String?;
    _ajudante = d?['ajudante'] as String?;
    _carregar();
  }

  Future<void> _carregar() async {
    final e = await Db.estudantes();
    final u = await Db.ultimas(ate: widget.semanaData);
    final so = await ajudanteSoNaParte();
    final ag = aguardandoRodada(e, await historicoAte(widget.semanaData), await carregarRecusas(),
        await carregarDiretrizes(), naSemana: widget.nomesNaSemana);
    if (!mounted) return;
    setState(() {
      _estudantes = e;
      _ultimas = u;
      _soNaParte = so;
      _aguardando = ag;
    });
  }

  Map<String, Object?>? _dados(String? nome) => _estudantes.where((e) => e['nome'] == nome).firstOrNull;

  bool get _usaSala => _tipo.salaB && Db.salaB.value;

  /// Regras do tipo de parte (grupo, Qualificado, opções...). Só ativos são selecionáveis.
  /// Demonstrações em dupla: nunca dois iniciantes juntos.
  bool get _usaDupla => _tipo.temAjudante && _tipo.rotuloAjudante == 'Ajudante';

  bool _duplaOk(Map<String, Object?>? estudante, Map<String, Object?>? ajudante) =>
      !_usaDupla || duplaPermitida(estudante, ajudante);

  void _avisoDupla() => ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('Não designe dois iniciantes juntos: um deles precisa ser experiente.')));

  bool _podeEstudante(Map<String, Object?> e) => _tipo.pode(e) && _duplaOk(e, _dados(_ajudante));

  bool _podeAjudante(Map<String, Object?> e) =>
      e['nome'] != _estudante && podeAjudanteNa(_tipo, _dados(_estudante), e, soNaParte: _soNaParte);

  Future<void> _escolherEstudante() async {
    final nome = await _escolher('Estudante', _podeEstudante);
    if (nome == null) return;
    if (!_duplaOk(_dados(nome), _dados(_ajudante))) return _avisoDupla();
    setState(() {
      _estudante = nome;
      if (_ajudante != null && !_podeAjudante(_dados(_ajudante) ?? {})) _ajudante = null;
    });
  }

  Future<void> _escolherAjudante() async {
    final nome = await _escolher(_tipo.rotuloAjudante, _podeAjudante);
    if (nome == null) return;
    if (!_duplaOk(_dados(_estudante), _dados(nome))) return _avisoDupla();
    setState(() => _ajudante = nome);
  }

  void _semProximo() => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Não há outra pessoa apta e livre na lista.')));

  void _proximoEstudante() {
    final nome = proximoDaLista(_estudantes.where(_podeEstudante), _ultimas, _ocupados, _estudante);
    if (nome == null) return _semProximo();
    setState(() {
      _estudante = nome;
      if (_ajudante != null && !_podeAjudante(_dados(_ajudante) ?? {})) _ajudante = null;
    });
  }

  void _proximoAjudante() {
    final aptos = _estudantes.where((e) => _podeAjudante(e) && _duplaOk(_dados(_estudante), e));
    final nome = proximoDaLista(aptos, _ultimas, _ocupados, _ajudante);
    if (nome == null) return _semProximo();
    setState(() => _ajudante = nome);
  }

  Widget _botaoProximo(VoidCallback onPressed) =>
      IconButton(tooltip: 'Próximo da lista', icon: const Icon(Icons.skip_next), onPressed: onPressed);

  Future<String?> _escolher(String titulo, bool Function(Map<String, Object?>) filtro) {
    return mostrarDialogo<String>(
      context: context,
      builder: (_) => _Seletor(
        titulo: titulo,
        estudantes: _estudantes,
        filtro: filtro,
        ultimas: _ultimas,
        nomesNaSemana: widget.nomesNaSemana,
        aguardando: _aguardando,
      ),
    );
  }

  Future<void> _salvar() async {
    if (!_duplaOk(_dados(_estudante), _dados(_ajudante))) return _avisoDupla();
    await Db.salvarDesignacao({
      'id': widget.designacao?['id'],
      'parte_id': widget.parte['id'],
      'sala': widget.sala,
      'estudante': _estudante,
      'ajudante': _tipo.temAjudante ? _ajudante : null,
    });
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _remover() async {
    await Db.excluirDesignacao(widget.designacao!['id'] as int);
    if (mounted) Navigator.pop(context, true);
  }

  String get _tituloParte {
    final n = widget.parte['numero'];
    return '${n != null ? '$n. ' : ''}${(widget.parte['tema'] as String?) ?? _tipo.nome}';
  }

  String _nivel(String? nome) => descricaoNivel(_dados(nome));

  String _descUltima(String? nome) {
    final u = _ultimas[nome];
    if (u == null) return 'Nunca designado antes desta semana';
    return 'Última: ${dataBr(u.data)} · ${tipoDe(u.tipo).nome}${u.comoAjudante ? ' (ajudante)' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_usaSala ? '$_tituloParte · Sala ${widget.sala}' : _tituloParte),
        actions: [
          if (widget.designacao != null)
            IconButton(tooltip: 'Remover designação', onPressed: _remover, icon: const Icon(Icons.delete_outline)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(onPressed: _estudante == null ? null : _salvar, child: const Text('Salvar')),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('Semana de ${dataBr(widget.semanaData)} · ${_tipo.nome}${widget.parte['minutos'] != null ? ' · ${widget.parte['minutos']} min' : ''}',
                style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person),
                title: Text(_estudante ?? 'Escolher estudante'),
                subtitle: Text(_estudante == null ? 'Toque para escolher' : '${_nivel(_estudante)} · ${_descUltima(_estudante)}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  _botaoProximo(_proximoEstudante),
                  const Icon(Icons.chevron_right),
                ]),
                onTap: _escolherEstudante,
              ),
            ),
            if (_tipo.temAjudante)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.people_alt_outlined),
                  title: Text(_ajudante ?? 'Escolher ${_tipo.rotuloAjudante.toLowerCase()}'),
                  subtitle: Text(_ajudante == null ? 'Opcional' : '${_nivel(_ajudante)} · ${_descUltima(_ajudante)}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_estudante != null) _botaoProximo(_proximoAjudante),
                    _ajudante == null
                        ? const Icon(Icons.chevron_right)
                        : IconButton(
                            tooltip: 'Tirar', icon: const Icon(Icons.clear), onPressed: () => setState(() => _ajudante = null)),
                  ]),
                  onTap: _escolherAjudante,
                ),
              ),
            if (_usaDupla)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text('Regra: nunca dois iniciantes juntos na mesma demonstração.',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Ordem da lista de escolha: quem já está na semana vai pro fim; antes, quem está há mais tempo
/// sem designação; empate pelo nome.
List<Map<String, Object?>> ordemDaLista(
        Iterable<Map<String, Object?>> estudantes, Map<String, Ultima> ultimas, Set<String> nomesNaSemana) =>
    [...estudantes]..sort((a, b) {
        final sa = nomesNaSemana.contains(a['nome']) ? 1 : 0;
        final sb = nomesNaSemana.contains(b['nome']) ? 1 : 0;
        if (sa != sb) return sa - sb;
        final c = (ultimas[a['nome']]?.data ?? '').compareTo(ultimas[b['nome']]?.data ?? '');
        return c != 0 ? c : (a['nome'] as String).compareTo(b['nome'] as String);
      });

/// Quem vem depois de [atual] na ordem da lista, pulando quem já está na semana; do último volta ao
/// primeiro. Null se não houver outro.
String? proximoDaLista(
    Iterable<Map<String, Object?>> aptos, Map<String, Ultima> ultimas, Set<String> nomesNaSemana, String? atual) {
  final livres = [
    for (final e in ordemDaLista(aptos, ultimas, nomesNaSemana))
      if (e['nome'] == atual || !nomesNaSemana.contains(e['nome'])) e['nome'] as String,
  ];
  if (livres.isEmpty) return null;
  final proximo = livres[(livres.indexOf(atual ?? '') + 1) % livres.length];
  return proximo == atual ? null : proximo;
}

/// Escolhe um nome da lista de estudantes (presidente, orações...), com quem está há mais
/// tempo sem essa designação primeiro.
Future<String?> escolherNome(
  BuildContext context, {
  required String titulo,
  required bool Function(Map<String, Object?>) filtro,
  required Map<String, Ultima> ultimas,
  required Set<String> nomesNaSemana,
  required String dica,
}) async {
  final estudantes = await Db.estudantes();
  if (!context.mounted) return null;
  return mostrarDialogo<String>(
    context: context,
    builder: (_) => _Seletor(
      titulo: titulo,
      estudantes: estudantes,
      filtro: filtro,
      ultimas: ultimas,
      nomesNaSemana: nomesNaSemana,
      dica: dica,
    ),
  );
}

class _Seletor extends StatefulWidget {
  final String titulo;
  final String dica;
  final List<Map<String, Object?>> estudantes;
  final bool Function(Map<String, Object?>) filtro;
  final Map<String, Ultima> ultimas;
  final Set<String> nomesNaSemana;
  final Map<String, Aguardando> aguardando;

  const _Seletor({
    required this.titulo,
    required this.estudantes,
    required this.filtro,
    required this.ultimas,
    required this.nomesNaSemana,
    this.aguardando = const {},
    this.dica = 'Ordem: há mais tempo sem parte primeiro (conta como estudante ou ajudante)',
  });

  @override
  State<_Seletor> createState() => _SeletorState();
}

class _SeletorState extends State<_Seletor> {
  String _busca = '';
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lista = ordemDaLista(
      widget.estudantes
          .where((e) => _todos || widget.filtro(e))
          .where((e) => (e['nome'] as String).toLowerCase().contains(_busca.toLowerCase())),
      widget.ultimas,
      {...widget.nomesNaSemana, ...widget.aguardando.keys},
    );
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(children: [
              Expanded(child: Text(widget.titulo, style: Theme.of(context).textTheme.titleLarge)),
              FilterChip(label: const Text('Mostrar todos'), selected: _todos, onSelected: (v) => setState(() => _todos = v)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: false,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar', isDense: true),
              onChanged: (v) => setState(() => _busca = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(widget.dica, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: lista.isEmpty
                ? const Center(child: Text('Ninguém disponível. Use "Mostrar todos".'))
                : ListView.builder(
                    itemCount: lista.length,
                    itemBuilder: (_, i) {
                      final e = lista[i];
                      final nome = e['nome'] as String;
                      final u = widget.ultimas[nome];
                      final naSemana = widget.nomesNaSemana.contains(nome);
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: corGrupo(cs, e['grupo'] as String?),
                          child: Text(nome.characters.first.toUpperCase()),
                        ),
                        title: Text(nome),
                        subtitle: Text([
                          descricaoNivel(e),
                          u == null ? 'Nunca designado' : '${dataBr(u.data)} · ${tipoDe(u.tipo).nome}${u.comoAjudante ? ' (aj.)' : ''}',
                          if (naSemana) 'já designado nesta semana',
                          if (widget.aguardando[nome] case final ag?)
                            'recusou em ${dataBr(ag.recusa.data)}, aguarda a rodada (faltam ${ag.faltam.length})',
                          if (e['ativo'] != 1) 'inativo',
                        ].join(' · ')),
                        trailing: naSemana ? Icon(Icons.warning_amber, color: cs.error) : null,
                        onTap: () => Navigator.pop(context, nome),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
            ),
          ),
        ]),
      ),
    );
  }
}
