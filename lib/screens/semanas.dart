import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../db.dart';
import '../diretrizes.dart';
import '../layout.dart';
import 'designacao_form.dart';
import 'formularios.dart';
import '../visual.dart';

class SemanasPage extends StatefulWidget {
  const SemanasPage({super.key});

  @override
  State<SemanasPage> createState() => _SemanasPageState();
}

class _SemanasPageState extends State<SemanasPage> {
  List<Map<String, Object?>> _semanas = [];
  int? _selecionada;

  @override
  void initState() {
    super.initState();
    Db.semanasAlteradas.addListener(_recarregarImportacao);
    _carregar();
  }

  @override
  void dispose() {
    Db.semanasAlteradas.removeListener(_recarregarImportacao);
    super.dispose();
  }

  void _recarregarImportacao() {
    _selecionada = null;
    _carregar();
  }

  Future<void> _carregar() async {
    final s = await Db.semanas();
    if (!mounted) return;
    setState(() {
      _semanas = s;
      if (_selecionada != null && !s.any((x) => x['id'] == _selecionada)) _selecionada = null;
      // Seleciona a semana atual (ou a próxima), se houver.
      final hoje = fmtIso.format(DateTime.now().subtract(Duration(days: DateTime.now().weekday - 1)));
      _selecionada ??= s.isEmpty
          ? null
          : (s.lastWhere((x) => (x['data'] as String).compareTo(hoje) >= 0, orElse: () => s.first)['id'] as int);
    });
  }

  /// Acordeão Ano → Mês → semanas. O mês é o da data de início da semana
  /// (28 dez–3 jan fica em dezembro).
  Widget _listaAgrupada(bool largo) {
    final cs = Theme.of(context).colorScheme;
    final sel = _semanas.where((x) => x['id'] == _selecionada).firstOrNull;
    final dSel = sel == null ? null : DateTime.parse(sel['data'] as String);
    final grupos = <int, Map<int, List<Map<String, Object?>>>>{};
    for (final s in _semanas.reversed) {
      final d = DateTime.parse(s['data'] as String);
      grupos.putIfAbsent(d.year, () => {}).putIfAbsent(d.month, () => []).add(s);
    }
    String nomeMes(int m) {
      final n = DateFormat('MMMM', 'pt_BR').format(DateTime(2000, m));
      return n[0].toUpperCase() + n.substring(1);
    }

    return ListView(children: [
      for (final ano in grupos.keys)
        ExpansionTile(
          key: PageStorageKey('ano$ano'),
          initiallyExpanded: dSel?.year == ano,
          title: Text('$ano', style: const TextStyle(fontWeight: FontWeight.bold)),
          shape: const Border(),
          children: [
            for (final mes in grupos[ano]!.keys)
              ExpansionTile(
                key: PageStorageKey('mes$ano-$mes'),
                initiallyExpanded: dSel?.year == ano && dSel?.month == mes,
                tilePadding: const EdgeInsets.only(left: 32, right: 16),
                shape: const Border(),
                title: Text(nomeMes(mes)),
                subtitle: Text('${grupos[ano]![mes]!.length} semana(s)'),
                children: [
                  for (final s in grupos[ano]![mes]!)
                    ListTile(
                      contentPadding: const EdgeInsets.only(left: 48, right: 16),
                      selected: largo && s['id'] == _selecionada,
                      selectedTileColor: cs.secondaryContainer.withValues(alpha: 0.4),
                      leading: CircleAvatar(child: Text('${DateTime.parse(s['data'] as String).day}')),
                      title: Text((s['titulo'] as String?) ?? dataBr(s['data'] as String)),
                      subtitle: Text('${s['partes']} partes · ${s['designados']} designados'),
                      onTap: () => _abrir(s['id'] as int),
                    ),
                ],
              ),
          ],
        ),
    ]);
  }

  void _abrir(int id) {
    if (telaLarga(context)) {
      setState(() => _selecionada = id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(body: SemanaDetalhe(semanaId: id, onAlterado: _carregar, isolado: true)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final largo = telaLarga(context);
    final lista = Scaffold(
      appBar: AppBar(title: const Text('Semanas'), actions: [
        IconButton(
          tooltip: 'Imprimir ou compartilhar formulários S-89',
          icon: const Icon(Icons.print_outlined),
          onPressed: () =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FormulariosPage())),
        ),
      ]),
      body: _semanas.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Nenhuma semana cadastrada'),
                const SizedBox(height: 8),
                Text('Importe a apostila em Configurações', style: Theme.of(context).textTheme.bodySmall),
              ]),
            )
          : _listaAgrupada(largo),
    );
    if (!largo) return lista;
    return Row(children: [
      SizedBox(width: 340, child: lista),
      const Divisoria(),
      Expanded(
        child: _selecionada == null
            ? const Center(child: Text('Selecione uma semana'))
            : SemanaDetalhe(key: ValueKey('$_selecionada-${Db.semanasAlteradas.value}'), semanaId: _selecionada!, onAlterado: _carregar),
      ),
    ]);
  }
}

class SemanaDetalhe extends StatefulWidget {
  final int semanaId;
  final Future<void> Function() onAlterado;
  final bool isolado;

  const SemanaDetalhe({super.key, required this.semanaId, required this.onAlterado, this.isolado = false});

  @override
  State<SemanaDetalhe> createState() => _SemanaDetalheState();
}

class _SemanaDetalheState extends State<SemanaDetalhe> {
  Map<String, Object?>? _semana;
  List<Map<String, Object?>> _partes = [];
  List<Map<String, Object?>> _des = [];
  List<Esquecido> _esquecidos = [];

  /// Foto da semana antes de cada mudança ainda não salva: o desfazer volta um passo por vez.
  final _passos = <RetratoSemana>[];

  Future<void> _guardarPasso() async => _passos.add(await RetratoSemana.tirar(widget.semanaId));

  Future<void> _desfazer() async {
    await _passos.removeLast().restaurar();
    await _alterado();
  }

  void _salvar() {
    setState(_passos.clear);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Designações salvas.'), duration: Duration(seconds: 2)));
  }

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final s = await Db.semana(widget.semanaId);
    final p = await Db.partes(widget.semanaId);
    final d = await Db.designacoesDaSemana(widget.semanaId);
    final esq = esquecidos(await Db.estudantes(), await historicoAte('9999-12-31'));
    if (!mounted) return;
    setState(() {
      _semana = s;
      _partes = p;
      _des = d;
      _esquecidos = esq;
    });
  }

  Future<void> _alterado() async {
    await _carregar();
    await widget.onAlterado();
  }

  Future<void> _designar(Map<String, Object?> parte, String sala, Map<String, Object?>? atual) async {
    await _guardarPasso();
    if (!mounted) return;
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => DesignacaoForm(
        semanaData: _semana!['data'] as String,
        parte: parte,
        sala: sala,
        designacao: atual,
        nomesNaSemana: {
          for (final d in _des)
            if (d['id'] != atual?['id']) ...[d['estudante'] as String?, d['ajudante'] as String?]
        }.whereType<String>().toSet(),
      ),
    ));
    if (ok == true) {
      await _alterado();
    } else {
      setState(() => _passos.removeLast());
    }
  }

  /// Preenche as vagas vazias seguindo as diretrizes (Instruções → Diretrizes para designação).
  Future<void> _designarAutomaticamente() async {
    await _guardarPasso();
    final r = await designarSemana(widget.semanaId);
    if (r.preenchidas == 0) _passos.removeLast();
    await _alterado();
    if (!mounted) return;
    final msg = [
      r.preenchidas == 0 ? 'Nenhuma vaga preenchida' : '${r.preenchidas} designação(ões) feitas pelas diretrizes',
      if (r.semCandidato.isNotEmpty) 'ninguém apto e livre para: ${r.semCandidato.join('; ')}',
    ].join(' · ');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
  }

  /// Alguém da designação [d] recusou: escolhe quem (se for dupla), grava a recusa e tira o nome.
  Future<void> _recusar(Map<String, Object?> d, Tipo t) async {
    final est = d['estudante'] as String?, ajud = d['ajudante'] as String?;
    final papel = await mostrarDialogo<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.person_off_outlined),
        title: const Text('Recusou a designação?'),
        content: const Text('A pessoa sai desta parte e fica uma rodada sem designação nova: a designação '
            'automática só volta a escolhê-la depois que todos do grupo dela tiverem tido uma parte. '
            'A vaga fica livre para designar outra pessoa.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          if ((est ?? '').trim().isNotEmpty)
            FilledButton.tonal(onPressed: () => Navigator.pop(ctx, 'estudante'), child: Text('$est recusou')),
          if ((ajud ?? '').trim().isNotEmpty)
            FilledButton.tonal(onPressed: () => Navigator.pop(ctx, 'ajudante'), child: Text('$ajud recusou')),
        ],
      ),
    );
    if (papel == null) return;
    await _guardarPasso();
    await registrarRecusa(widget.semanaId, d, papel);
    await _alterado();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Recusa registrada: ${d[papel]} fica uma rodada sem designação nova. '
            'Designe outra pessoa para a vaga.'),
        duration: const Duration(seconds: 5),
      ));
  }

  Future<void> _limpar() async {
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Limpar designações da semana?'),
        content: const Text('Tira o presidente, as orações, os estudantes e os ajudantes desta semana. '
            'As partes continuam.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Limpar')),
        ],
      ),
    );
    if (ok != true) return;
    await _guardarPasso();
    final n = await limparSemana(widget.semanaId);
    if (n == 0) _passos.removeLast();
    await _alterado();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(n == 0 ? 'A semana já estava sem designações.' : '$n nome(s) tirados da semana.'),
        duration: const Duration(seconds: 4),
      ));
  }

  Widget _avisoEsquecidos(ColorScheme cs) {
    final n = _esquecidos.length;
    String plural(String g) => switch (g) {
          'anciao' => 'anciãos',
          'servo' => 'servos',
          'irmao' => 'irmãos',
          'irma' => 'irmãs',
          _ => 'do grupo',
        };
    return Card(
      margin: const EdgeInsets.only(top: 12),
      color: cs.tertiaryContainer,
      child: ExpansionTile(
        leading: Icon(Icons.warning_amber_rounded, color: cs.onTertiaryContainer),
        iconColor: cs.onTertiaryContainer,
        collapsedIconColor: cs.onTertiaryContainer,
        title: Text(n == 1 ? '1 pessoa ficando para trás' : '$n pessoas ficando para trás',
            style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.w600)),
        subtitle: Text('Todos do grupo dela já foram designados depois dela, e alguns já repetiram.',
            style: TextStyle(color: cs.onTertiaryContainer)),
        children: [
          for (final e in _esquecidos)
            ListTile(
              dense: true,
              textColor: cs.onTertiaryContainer,
              title: Text('${e.nome} · ${nomeGrupo(e.grupo)}'),
              subtitle: Text([
                e.ultima == null ? 'Nunca designado(a).' : 'Última parte na semana de ${dataBr(e.ultima)}.',
                'Desde então todos os ${plural(e.grupo)} tiveram parte; '
                    '${e.repetiram.join(', ')} já ${e.repetiram.length == 1 ? 'teve' : 'tiveram'} duas ou mais.',
              ].join(' ')),
            ),
        ],
      ),
    );
  }

  /// Troca o presidente ou a oração pelo próximo da lista de escolha.
  Future<void> _proximaFuncao(String coluna) async {
    final presidente = coluna == 'presidente';
    final ultimas = await Db.ultimasFuncao(presidente ? 'presidente' : 'oracao', ate: _semana!['data'] as String);
    final estudantes = await Db.estudantes();
    final naSemana = {
      for (final f in funcoesSemana)
        if (f.$1 != coluna) _semana![f.$1] as String?,
    }.whereType<String>().toSet();
    final nome = proximoDaLista(estudantes.where(presidente ? podePresidente : podeOracao), ultimas, naSemana,
        _semana![coluna] as String?);
    if (!mounted) return;
    if (nome == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Não há outra pessoa apta e livre na lista.')));
      return;
    }
    await _guardarPasso();
    await Db.salvarFuncaoSemana(widget.semanaId, coluna, nome);
    await _alterado();
  }

  /// Presidente e orações: ficam na própria semana, não são partes.
  Future<void> _designarFuncao(String coluna, String rotulo) async {
    final presidente = coluna == 'presidente';
    final ultimas = await Db.ultimasFuncao(presidente ? 'presidente' : 'oracao', ate: _semana!['data'] as String);
    if (!mounted) return;
    final nome = await escolherNome(
      context,
      titulo: rotulo,
      filtro: presidente ? podePresidente : podeOracao,
      ultimas: ultimas,
      nomesNaSemana: {
        for (final f in funcoesSemana)
          if (f.$1 != coluna) _semana![f.$1] as String?,
      }.whereType<String>().toSet(),
      dica: presidente ? 'Ordem: há mais tempo sem presidir primeiro' : 'Ordem: há mais tempo sem fazer oração primeiro',
    );
    if (nome == null) return;
    await _guardarPasso();
    await Db.salvarFuncaoSemana(widget.semanaId, coluna, nome);
    await _alterado();
  }

  Widget _cartaoFuncoes(List<(String, String)> funcoes, ColorScheme cs) => Card(
        margin: const EdgeInsets.only(top: 12, bottom: 4),
        child: Column(children: [
          for (final f in funcoes)
            Builder(builder: (_) {
              final nome = _semana![f.$1] as String?;
              return ListTile(
                dense: true,
                leading: Icon(f.$1 == 'presidente' ? Icons.record_voice_over_outlined : Icons.front_hand_outlined),
                title: Text(f.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(
                  nome ?? 'Designar',
                  style: nome == null ? TextStyle(color: cs.outline, fontStyle: FontStyle.italic) : null,
                ),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: 'Próximo da lista',
                    icon: const Icon(Icons.skip_next, size: 20),
                    onPressed: () => _proximaFuncao(f.$1),
                  ),
                  nome == null
                      ? const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.person_add_alt, size: 20))
                      : IconButton(
                          tooltip: 'Remover',
                          icon: const Icon(Icons.clear, size: 20),
                          onPressed: () async {
                            await _guardarPasso();
                            await Db.salvarFuncaoSemana(widget.semanaId, f.$1, null);
                            await _alterado();
                          },
                        ),
                ]),
                onTap: () => _designarFuncao(f.$1, f.$2),
              );
            }),
        ]),
      );

  /// Tipo sugerido para uma parte inserida na posição [pos]: o da seção onde ela cai.
  String _tipoSugerido(int pos) {
    Map<String, Object?>? emNumero(int n) => _partes.where((p) => p['numero'] == n).firstOrNull;
    final ant = emNumero(pos - 1), prox = emNumero(pos);
    final tAnt = ant == null ? null : tipoDe(ant['tipo'] as String);
    final tProx = prox == null ? null : tipoDe(prox['tipo'] as String);
    if (tAnt != null && !{'estudo_congregacao', 'necessidades'}.contains(tAnt.id) && (tProx == null || tProx.secao == tAnt.secao)) return tAnt.id;
    return switch (tProx?.secao ?? tAnt?.secao) {
      'tesouros' => 'tesouros',
      'ministerio' => 'iniciando',
      _ => 'vida_crista',
    };
  }

  Future<void> _inserirParte(int posicao) => _editarParte(posicao: posicao);

  Future<void> _editarParte({Map<String, Object?>? parte, int? posicao}) async {
    final inserindo = parte == null;
    final pos = posicao ?? 1;
    var tipo = inserindo ? _tipoSugerido(pos) : tipoDe(parte['tipo'] as String).id;
    final numero = TextEditingController(text: '${inserindo ? pos : parte['numero'] ?? ''}');
    final titulo = TextEditingController(text: parte?['tema'] as String?);
    final minutos = TextEditingController(text: parte?['minutos']?.toString() ?? '');
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(inserindo ? 'Inserir parte nº $pos' : 'Editar parte'),
          content: SizedBox(
            width: 480,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: numero,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Nº'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: tipo,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Tipo'),
                    items: [for (final t in tipos) DropdownMenuItem(value: t.id, child: Text(t.nome))],
                    onChanged: (v) => set(() => tipo = v!),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: minutos,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Min'),
                  ),
                ),
              ]),
              TextField(
                controller: titulo,
                autofocus: inserindo,
                decoration: const InputDecoration(labelText: 'Tema'),
                textCapitalization: TextCapitalization.sentences,
              ),
              if (inserindo && _partes.any((p) => ((p['numero'] as int?) ?? 0) >= pos))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('As partes a partir da nº $pos serão renumeradas (+1).',
                      style: Theme.of(ctx).textTheme.bodySmall),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salvar')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final dados = <String, Object?>{
      'tipo': tipo,
      'numero': int.tryParse(numero.text.trim()),
      'tema': titulo.text.trim().isEmpty ? tipoDe(tipo).nome : titulo.text.trim(),
      'minutos': int.tryParse(minutos.text.trim()),
    };
    if (inserindo) {
      await Db.inserirParte(widget.semanaId, (dados['numero'] as int?) ?? pos, dados);
    } else {
      await Db.salvarParte(parte['id'] as int, dados);
    }
    await _alterado();
  }

  Future<void> _verDescricao(Map<String, Object?> p) => mostrarDialogo(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${p['numero'] ?? ''}. ${p['tema'] ?? ''}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: SelectableText([
                if (p['minutos'] != null) '(${p['minutos']} min)',
                (p['descricao'] as String?) ?? 'Sem descrição.',
              ].join(' ')),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar'))],
        ),
      );

  Future<bool> _confirmar(String msg) async =>
      await mostrarDialogo<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(msg),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
          ],
        ),
      ) ==
      true;

  Future<void> _menu(String acao) async {
    switch (acao) {
      case 'data':
        final d = await showDatePicker(
          context: context,
          initialDate: DateTime.parse(_semana!['data'] as String),
          firstDate: DateTime(2010),
          lastDate: DateTime(2100),
        );
        if (d != null) {
          await Db.alterarDataSemana(widget.semanaId, d);
          await _alterado();
        }
      case 'excluir':
        if (await _confirmar('Excluir esta semana e todas as suas designações?')) {
          await Db.excluirSemana(widget.semanaId);
          await widget.onAlterado();
          if (mounted && widget.isolado) Navigator.pop(context);
        }
    }
  }

  /// Cores das seções, como na apostila.
  Color _corSecao(String secao) => switch (secao) {
        'tesouros' => const Color(0xFF5A6E7F),
        'ministerio' => const Color(0xFFB8860B),
        _ => const Color(0xFF8B2E3C),
      };

  @override
  Widget build(BuildContext context) {
    if (_semana == null) return const Center(child: CircularProgressIndicator());
    final cs = Theme.of(context).colorScheme;
    final titulo = _semana!['titulo'] as String?;
    final itens = <Widget>[];
    String? secaoAtual;
    for (final p in _partes) {
      final secao = tipoDe(p['tipo'] as String).secao;
      if (secao != secaoAtual) {
        secaoAtual = secao;
        itens.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
          child: Row(children: [
            Container(width: 4, height: 20, color: _corSecao(secao)),
            const SizedBox(width: 8),
            Text(nomeSecao(secao).toUpperCase(),
                style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5, color: _corSecao(secao))),
          ]),
        ));
      }
      itens.add(_cartaoParte(p, cs));
    }
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.isolado,
        title: Text(titulo ?? 'Semana de ${dataBr(_semana!['data'] as String)}'),
        actions: [
          IconButton(
            tooltip: 'Designar automaticamente (diretrizes)',
            icon: const Icon(Icons.auto_fix_high),
            onPressed: _partes.isEmpty ? null : _designarAutomaticamente,
          ),
          IconButton(
            tooltip: _passos.isEmpty ? 'Desfazer' : 'Desfazer (${_passos.length})',
            icon: const Icon(Icons.undo),
            onPressed: _passos.isEmpty ? null : _desfazer,
          ),
          IconButton(
            tooltip: 'Salvar designações',
            icon: Badge(isLabelVisible: _passos.isNotEmpty, smallSize: 8, child: const Icon(Icons.save_outlined)),
            onPressed: _passos.isEmpty ? null : _salvar,
          ),
          IconButton(
            tooltip: 'Limpar designações da semana',
            icon: const Icon(Icons.person_remove_outlined),
            onPressed: _limpar,
          ),
          IconButton(
            tooltip: 'Compartilhar programa',
            icon: const Icon(Icons.share),
            onPressed: () async => Share.share(await Db.textoSemana(widget.semanaId)),
          ),
          PopupMenuButton<String>(
            onSelected: _menu,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'data', child: Text('Alterar data')),
              PopupMenuItem(value: 'excluir', child: Text('Excluir semana')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          if (_partes.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: TextButton.icon(
                  onPressed: () => _inserirParte(1),
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('Adicionar parte'),
                ),
              ),
            ),
          if (_esquecidos.isNotEmpty) _avisoEsquecidos(cs),
          _cartaoFuncoes(funcoesSemana.take(2).toList(), cs),
          ...itens,
          if (_partes.isNotEmpty) _cartaoFuncoes([funcoesSemana.last], cs),
        ],
      ),
    );
  }

  Widget _cartaoParte(Map<String, Object?> p, ColorScheme cs) {
    final t = tipoDe(p['tipo'] as String);
    final titulo = (p['tema'] as String?) ?? t.nome;
    final num = p['numero'] != null ? '${p['numero']}. ' : '';
    final min = p['minutos'] != null ? ' (${p['minutos']} min)' : '';
    final desc = p['descricao'] as String?;
    final dsp = _des.where((d) => d['parte_id'] == p['id']).toList();
    // Sala B só existe para as partes de estudante (Leitura e ministério).
    final temSalaB = t.salaB && Db.salaB.value;
    return Toque(child: Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            title: Text('$num$titulo$min', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: desc == null ? null : Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: desc == null ? null : () => _verDescricao(p),
            trailing: PopupMenuButton<String>(
              onSelected: (a) async {
                if (a == 'ver') await _verDescricao(p);
                final n = (p['numero'] as int?) ?? 1;
                if (a == 'acima') await _inserirParte(n);
                if (a == 'abaixo') await _inserirParte(n + 1);
                if (a == 'editar') await _editarParte(parte: p);
                if (a == 'excluir' && await _confirmar('Excluir a parte "$titulo"? As seguintes serão renumeradas.')) {
                  await Db.excluirParte(p['id'] as int);
                  await _alterado();
                }
              },
              itemBuilder: (_) => [
                if (desc != null) const PopupMenuItem(value: 'ver', child: Text('Ver descrição')),
                const PopupMenuItem(value: 'acima', child: Text('Inserir parte acima')),
                const PopupMenuItem(value: 'abaixo', child: Text('Inserir parte abaixo')),
                const PopupMenuItem(value: 'editar', child: Text('Editar parte')),
                const PopupMenuItem(value: 'excluir', child: Text('Excluir parte')),
              ],
            ),
          ),
          for (final sala in ['A', 'B'])
            if (sala == 'A' || temSalaB || dsp.any((d) => d['sala'] == 'B'))
              _linhaSala(p, t, sala, dsp.where((d) => d['sala'] == sala).firstOrNull, cs, temSalaB),
        ]),
      ),
    ));
  }

  Widget _linhaSala(Map<String, Object?> p, Tipo t, String sala, Map<String, Object?>? d, ColorScheme cs, bool comSala) {
    return ListTile(
      dense: true,
      leading: comSala
          ? CircleAvatar(
              radius: 16,
              backgroundColor: sala == 'A' ? cs.primaryContainer : cs.tertiaryContainer,
              child: Text(sala, style: const TextStyle(fontWeight: FontWeight.bold)),
            )
          : const Icon(Icons.person_outline),
      title: Text(
        d?['estudante'] as String? ?? (comSala ? 'Designar sala $sala' : 'Designar'),
        style: d?['estudante'] == null ? TextStyle(color: cs.outline, fontStyle: FontStyle.italic) : null,
      ),
      subtitle: d?['ajudante'] == null ? null : Text('${t.rotuloAjudante}: ${d!['ajudante']}'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (d != null)
          IconButton(
            tooltip: 'Recusou',
            icon: const Icon(Icons.person_off_outlined, size: 20),
            onPressed: () => _recusar(d, t),
          ),
        Icon(d == null ? Icons.person_add_alt : Icons.edit_outlined, size: 20),
      ]),
      onTap: () => _designar(p, sala, d),
    );
  }
}
