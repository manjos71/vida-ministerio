import 'package:flutter/material.dart';

import '../db.dart';
import '../diretrizes.dart'
    show Aguardando, Diretriz, Evento, Recusa, aguardandoRodada, ultimaRecusa, carregarDiretrizes, carregarRecusas, chaveVaga, historicoAte, nomeVaga, proximaParte;
import '../layout.dart';
import '../lista_txt.dart';
import '../visual.dart';

Color corGrupo(ColorScheme cs, String? g) => switch (g) {
      'anciao' => cs.secondaryContainer,
      'servo' => Color.lerp(cs.secondaryContainer, cs.surface, 0.55)!,
      'irmao' => cs.primaryContainer,
      'irma' => cs.tertiaryContainer,
      _ => cs.surfaceContainerHighest,
    };

/// Abas da lista: (filtro, rótulo).
const _abas = [
  ('todos', 'Todos'),
  ('sem', 'Sem grupo'),
  ('anciao', 'Anciãos'),
  ('servo', 'Servos'),
  ('irmao', 'Irmãos'),
  ('irma', 'Irmãs'),
  ('familias', 'Famílias'),
  ('listas', 'Listas'),
];

bool _naAba(String aba, Map<String, Object?> e) => switch (aba) {
      'todos' => true,
      'sem' => e['grupo'] == null,
      'familias' => familiaDe(e) != null,
      'listas' => false,
      final g => e['grupo'] == g,
    };

void _aviso(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

class EstudantesPage extends StatefulWidget {
  const EstudantesPage({super.key});

  @override
  State<EstudantesPage> createState() => _EstudantesPageState();
}

class _EstudantesPageState extends State<EstudantesPage> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: _abas.length, vsync: this)..addListener(() => setState(() {}));
  List<Map<String, Object?>> _todos = [];
  String _busca = '';
  final _buscaCtrl = TextEditingController();

  /// Famílias criadas nesta tela que ainda não têm ninguém (só passam a existir no cadastro com o primeiro membro).
  final List<String> _familiasNovas = [];
  bool _soAtivos = false;
  int? _selecionado;
  bool _selecionando = false;
  final Set<int> _marcados = {};

  @override
  void initState() {
    super.initState();
    Db.estudantesAlterados.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    Db.estudantesAlterados.removeListener(_carregar);
    _tabs.dispose();
    _buscaCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final e = await Db.estudantes();
    if (!mounted) return;
    setState(() {
      _todos = e;
      if (_selecionado != null && !e.any((x) => x['id'] == _selecionado)) _selecionado = null;
      _marcados.removeWhere((id) => !e.any((x) => x['id'] == id));
    });
  }

  Future<void> _novo() async {
    final r = await mostrarDialogo<(String, String?)>(context: context, builder: (_) => const _NovoEstudante());
    if (r == null) return;
    try {
      final id = await Db.salvarEstudante(comGrupo({'nome': r.$1, 'ativo': 1}, r.$2));
      await _carregar();
      _abrir(id);
    } catch (_) {
      if (mounted) _aviso(context, 'Já existe um estudante com esse nome.');
    }
  }

  void _abrir(int id) {
    if (telaLarga(context)) {
      setState(() => _selecionado = id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EstudanteDetalhe(estudanteId: id, onAlterado: _carregar, isolado: true),
    ));
  }

  /// Chave do nome de cada estudante na lista: é de onde sai o balão de opções.
  final _chavesNome = <int, GlobalKey>{};

  /// Clique longo: abre um balão saindo do nome, com as opções do estudante (grupo, Ativo(a)
  /// e competências), que salvam na hora.
  Future<void> _abrirOpcoes(Map<String, Object?> e) async {
    final caixa = _chavesNome[e['id']]?.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    if (caixa == null) return;
    final origem = caixa.localToGlobal(Offset(0, caixa.size.height), ancestor: overlay);
    await showMenu<void>(
      context: context,
      position: RelativeRect.fromRect(origem & Size.zero, Offset.zero & overlay.size),
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 360),
      items: [
        _PainelMenu(
          child: _OpcoesEstudante(
            inicial: e,
            onAlterado: () async {
              await _carregar();
              Db.estudantesAlterados.value++;
            },
          ),
        ),
      ],
    );
  }

  void _alternar(int id) => setState(() => _marcados.contains(id) ? _marcados.remove(id) : _marcados.add(id));

  void _sairSelecao() => setState(() {
        _selecionando = false;
        _marcados.clear();
      });

  Future<void> _excluirMarcados() async {
    if (_marcados.isEmpty) return;
    if (!await confirmarExclusaoEstudantes(context, _marcados.length)) return;
    await Db.excluirEstudantes(_marcados.toList());
    _sairSelecao();
    await _carregar();
  }

  /// Famílias do cadastro mais as recém-criadas ainda vazias: (nome, membros).
  List<(String, List<Map<String, Object?>>)> _familias() {
    final grupos = <String, (String, List<Map<String, Object?>>)>{};
    for (final e in _todos) {
      final f = familiaDe(e);
      if (f != null) grupos.putIfAbsent(f.toLowerCase(), () => (f, [])).$2.add(e);
    }
    _familiasNovas.removeWhere((f) => grupos.containsKey(f.toLowerCase()));
    for (final f in _familiasNovas) {
      grupos[f.toLowerCase()] = (f, []);
    }
    return grupos.values.toList()..sort((a, b) => chaveOrdem(a.$1).compareTo(chaveOrdem(b.$1)));
  }

  Future<String?> _nomeFamilia({String inicial = ''}) {
    final c = TextEditingController(text: inicial);
    return mostrarDialogo<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(inicial.isEmpty ? 'Nova família' : 'Renomear família'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nome da família', hintText: 'Ex.: Cardoso'),
          onSubmitted: (_) => Navigator.pop(ctx, c.text.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Salvar')),
        ],
      ),
    );
  }

  bool _familiaExiste(String nome) => _familias().any((f) => f.$1.toLowerCase() == nome.toLowerCase());

  Future<void> _novaFamilia() async {
    final f = await _nomeFamilia();
    if (f == null || f.isEmpty || !mounted) return;
    if (_familiaExiste(f)) return _aviso(context, 'Já existe a família $f.');
    setState(() => _familiasNovas.add(f));
  }

  Future<void> _renomearFamilia(String atual, List<Map<String, Object?>> membros) async {
    final f = await _nomeFamilia(inicial: atual);
    if (f == null || f.isEmpty || f == atual || !mounted) return;
    if (f.toLowerCase() != atual.toLowerCase() && _familiaExiste(f)) return _aviso(context, 'Já existe a família $f.');
    if (membros.isEmpty) {
      setState(() => _familiasNovas[_familiasNovas.indexOf(atual)] = f);
    } else {
      await Db.definirFamilia([for (final e in membros) e['id'] as int], f);
    }
  }

  Future<void> _desfazerFamilia(String nome, List<Map<String, Object?>> membros) async {
    if (membros.isEmpty) return setState(() => _familiasNovas.remove(nome));
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Desfazer a família $nome?'),
        content: Text('${membros.length} estudante(s) voltam para "Sem família". O cadastro deles não muda.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Desfazer')),
        ],
      ),
    );
    if (ok == true) await Db.definirFamilia([for (final e in membros) e['id'] as int], null);
  }

  /// Nome arrastável: segurar e arrastar leva o estudante (pelo id) para outra família.
  Widget _arrastavel(Map<String, Object?> e, Widget child) {
    final cs = Theme.of(context).colorScheme;
    final nome = e['nome'] as String;
    return LongPressDraggable<int>(
      data: e['id'] as int,
      delay: const Duration(milliseconds: 250),
      feedback: Material(
        color: Colors.transparent,
        child: Chip(
          elevation: 6,
          avatar: CircleAvatar(backgroundColor: corGrupo(cs, e['grupo'] as String?), child: Text(nome.characters.first)),
          label: Text(nome),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: child),
      child: child,
    );
  }

  Widget _quadroFamilias(List<Map<String, Object?>> semFamilia) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final familias = _familias();
    final lateral = DragTarget<int>(
      onWillAcceptWithDetails: (d) => !semFamilia.any((e) => e['id'] == d.data),
      onAcceptWithDetails: (d) => Db.definirFamilia([d.data], null),
      builder: (_, candidatos, _) => Container(
        color: candidatos.isEmpty ? null : cs.primaryContainer.withValues(alpha: 0.4),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(children: [
              Expanded(child: Text('Sem família', style: tt.titleSmall)),
              Text('${semFamilia.length}', style: tt.labelMedium),
            ]),
          ),
          Expanded(
            child: semFamilia.isEmpty
                ? Center(child: Text('Todos já têm família', style: tt.bodySmall))
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: semFamilia.length,
                    itemBuilder: (_, i) {
                      final e = semFamilia[i];
                      final nome = e['nome'] as String;
                      final g = e['grupo'] as String?;
                      return _arrastavel(
                        e,
                        ListTile(
                          dense: true,
                          leading: CircleAvatar(
                              radius: 16, backgroundColor: corGrupo(cs, g), child: Text(nome.characters.first.toUpperCase())),
                          title: Text(nome, style: e['ativo'] == 1 ? null : TextStyle(color: cs.outline)),
                          subtitle: Text(g == null ? 'Sem grupo' : descricaoNivel(e)),
                          trailing: Icon(Icons.drag_indicator, color: cs.outline),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );

    Widget cartao((String, List<Map<String, Object?>>) f) {
      final (nome, membros) = f;
      return DragTarget<int>(
        onWillAcceptWithDetails: (d) => !membros.any((e) => e['id'] == d.data),
        onAcceptWithDetails: (d) => Db.definirFamilia([d.data], nome),
        builder: (_, candidatos, _) => Card(
          margin: EdgeInsets.zero,
          shape: candidatos.isEmpty
              ? null
              : RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: cs.primary, width: 2)),
          color: candidatos.isEmpty ? null : cs.primaryContainer.withValues(alpha: 0.5),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.family_restroom, size: 20, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(nome, style: tt.titleMedium, overflow: TextOverflow.ellipsis)),
                PopupMenuButton<String>(
                  onSelected: (o) => o == 'renomear' ? _renomearFamilia(nome, membros) : _desfazerFamilia(nome, membros),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'renomear', child: Text('Renomear')),
                    PopupMenuItem(value: 'desfazer', child: Text('Desfazer família')),
                  ],
                ),
              ]),
              if (membros.isEmpty)
                Container(
                  height: 56,
                  margin: const EdgeInsets.only(right: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border.all(color: cs.outlineVariant),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('Arraste os estudantes para cá', style: tt.bodySmall),
                )
              else
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in membros)
                    _arrastavel(
                      e,
                      InputChip(
                        avatar: CircleAvatar(
                          backgroundColor: corGrupo(cs, e['grupo'] as String?),
                          child: Text((e['nome'] as String).characters.first.toUpperCase()),
                        ),
                        label: Text(e['nome'] as String),
                        tooltip: 'Tirar da família',
                        onDeleted: () => Db.definirFamilia([e['id'] as int], null),
                      ),
                    ),
                ]),
            ]),
          ),
        ),
      );
    }

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: telaLarga(context) ? 300 : 200, child: lateral),
      const Divisoria(),
      Expanded(
        child: familias.isEmpty
            ? const Center(child: Text('Nenhuma família. Toque em "Nova família" para criar.'))
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                child: Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final f in familias) SizedBox(width: 320, child: cartao(f)),
                ]),
              ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final largo = telaLarga(context);
    final aba = _abas[_tabs.index].$1;
    final filtrados = _todos
        .where((e) => !_soAtivos || e['ativo'] == 1)
        .where((e) => (e['nome'] as String).toLowerCase().contains(_busca.toLowerCase()))
        .toList();
    final lista = filtrados.where((e) => _naAba(aba, e)).toList();
    final cs = Theme.of(context).colorScheme;
    final mestre = Scaffold(
      appBar: AppBar(
        leading: _selecionando ? IconButton(icon: const Icon(Icons.close), onPressed: _sairSelecao) : null,
        title: Text(_selecionando ? '${_marcados.length} selecionado(s)' : 'Estudantes'),
        actions: _selecionando
            ? [
                IconButton(
                  tooltip: 'Selecionar todos da aba',
                  icon: const Icon(Icons.select_all),
                  onPressed: () => setState(() => _marcados.addAll(lista.map((e) => e['id'] as int))),
                ),
                IconButton(
                  tooltip: 'Excluir selecionados',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _marcados.isEmpty ? null : _excluirMarcados,
                ),
              ]
            : [
                IconButton(
                  tooltip: 'Selecionar para excluir',
                  icon: const Icon(Icons.checklist),
                  onPressed: () => setState(() => _selecionando = true),
                ),
              ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final a in _abas)
              Tab(
                  text: a.$1 == 'listas'
                      ? a.$2
                      : '${a.$2} (${a.$1 == 'familias' ? _familias().length : filtrados.where((e) => _naAba(a.$1, e)).length})'),
          ],
        ),
      ),
      floatingActionButton: _selecionando || aba == 'listas'
          ? null
          : aba == 'familias'
          ? FloatingActionButton.extended(
              heroTag: 'novaFam',
              onPressed: _novaFamilia,
              icon: const Icon(Icons.group_add),
              label: const Text('Nova família'),
            )
          : FloatingActionButton.extended(
              heroTag: 'novoEst',
              onPressed: _novo,
              icon: const Icon(Icons.person_add),
              label: const Text('Novo'),
            ),
      body: aba == 'listas'
          ? _Listas(estudantes: _todos)
          : Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _buscaCtrl,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar', isDense: true),
                onChanged: (v) => setState(() => _busca = v),
              ),
            ),
            const SizedBox(width: 8),
            FilterChip(label: const Text('Só ativos'), selected: _soAtivos, onSelected: (v) => setState(() => _soAtivos = v)),
          ]),
        ),
        if (aba == 'todos' || aba == 'sem')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Segure o nome para abrir as opções do estudante.', style: Theme.of(context).textTheme.bodySmall),
          ),
        if (aba == 'familias')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Segure o nome e arraste para a família. Da mesma família, irmão e irmã podem fazer a demonstração juntos.',
                style: Theme.of(context).textTheme.bodySmall),
          ),
        Expanded(
          child: aba == 'familias'
              ? _quadroFamilias(filtrados.where((e) => familiaDe(e) == null).toList())
              : lista.isEmpty
              ? const Center(child: Text('Nenhum estudante'))
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: lista.length,
                  itemBuilder: (_, i) {
                    final e = lista[i];
                    final id = e['id'] as int;
                    final nome = e['nome'] as String;
                    final g = e['grupo'] as String?;
                    return ListTile(
                      selected: _selecionando ? _marcados.contains(id) : largo && id == _selecionado,
                      leading: _selecionando
                          ? Checkbox(value: _marcados.contains(id), onChanged: (_) => _alternar(id))
                          : CircleAvatar(
                              backgroundColor: corGrupo(cs, g),
                              child: Text(nome.characters.first.toUpperCase()),
                            ),
                      title: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          nome,
                          key: _chavesNome.putIfAbsent(id, GlobalKey.new),
                          style: e['ativo'] == 1 ? null : TextStyle(color: cs.outline),
                        ),
                      ),
                      subtitle: Text([
                        g == null ? 'Sem grupo' : descricaoNivel(e),
                        if (familiaDe(e) != null) 'família ${familiaDe(e)}',
                        if (e['ativo'] != 1) 'inativo',
                      ].join(' · ')),
                      onTap: () => _selecionando ? _alternar(id) : _abrir(id),
                      onLongPress: _selecionando ? null : () => _abrirOpcoes(e),
                    );
                  },
                ),
        ),
      ]),
    );
    if (!largo || aba == 'familias' || aba == 'listas') return mestre;
    return Row(children: [
      SizedBox(width: 400, child: mestre),
      const Divisoria(),
      Expanded(
        child: _selecionado == null
            ? const Center(child: Text('Selecione um estudante'))
            : EstudanteDetalhe(
                key: ValueKey('$_selecionado-${_todos.firstWhere((e) => e['id'] == _selecionado, orElse: () => {})['grupo']}'),
                estudanteId: _selecionado!,
                onAlterado: _carregar,
              ),
      ),
    ]);
  }
}

/// Item de menu que não fecha ao tocar: abriga o painel de opções dentro do balão.
class _PainelMenu extends PopupMenuEntry<void> {
  final Widget child;

  const _PainelMenu({required this.child});

  @override
  double get height => kMinInteractiveDimension;

  @override
  bool represents(void value) => false;

  @override
  State<_PainelMenu> createState() => _PainelMenuState();
}

class _PainelMenuState extends State<_PainelMenu> {
  @override
  Widget build(BuildContext context) => widget.child;
}

/// Opções do estudante no balão do clique longo.
/// Sem grupo: todos; Irmão, Ancião e Servo trocam entre si; Irmã não muda de grupo.
class _OpcoesEstudante extends StatefulWidget {
  final Map<String, Object?> inicial;
  final Future<void> Function() onAlterado;

  const _OpcoesEstudante({required this.inicial, required this.onAlterado});

  @override
  State<_OpcoesEstudante> createState() => _OpcoesEstudanteState();
}

class _OpcoesEstudanteState extends State<_OpcoesEstudante> {
  late var _e = widget.inicial;

  Future<void> _mudar(Map<String, Object?> novo) async {
    setState(() => _e = novo);
    await Db.salvarEstudante(novo);
    final atual = await Db.estudante(novo['id'] as int);
    if (mounted && atual != null) setState(() => _e = atual);
    await widget.onAlterado();
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    final g = e['grupo'] as String?;
    final destinos = switch (g) {
      null => const ['anciao', 'servo', 'irmao', 'irma'],
      'irma' => const ['irma'],
      _ => const ['anciao', 'servo', 'irmao'],
    };
    final opcoes = opcoesPorGrupo[g] ?? const <(String, String)>[];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        title: Text(e['nome'] as String, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(g == null ? 'Escolha o grupo' : 'Opções do estudante'),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final d in destinos)
            ChoiceChip(
              label: Text(nomeGrupo(d)),
              selected: g == d,
              onSelected: g == d ? null : (_) => _mudar(comGrupo(e, d)),
            ),
          if (g != null)
            ActionChip(
              avatar: const Icon(Icons.undo, size: 18),
              label: const Text('Sem grupo'),
              onPressed: () => _mudar(comGrupo(e, null)),
            ),
        ]),
      ),
      if (g == 'irma')
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text('Irmã não muda para outro grupo.'),
        ),
      const Divider(height: 24),
      if (g == null)
        const ListTile(
          dense: true,
          leading: Icon(Icons.info_outline),
          title: Text('Sem grupo, o estudante não recebe partes.'),
        ),
      if (g != null && !ehAnciaoOuServo(g))
        SwitchListTile(
          dense: true,
          title: const Text('Ativo(a)'),
          value: e['ativo'] == 1,
          onChanged: (v) => _mudar({...e, 'ativo': v ? 1 : 0}),
        ),
      for (final o in opcoes)
        SwitchListTile(
          dense: true,
          title: Text(o.$2),
          value: e[o.$1] == 1,
          onChanged: (v) => _mudar({...e, o.$1: v ? 1 : 0}),
        ),
      ListTile(
        dense: true,
        leading: const Icon(Icons.family_restroom),
        title: const Text('Família'),
        subtitle: Text(familiaDe(e) ?? 'Nenhuma'),
        onTap: () async {
          final f = await escolherFamilia(context, e);
          if (f != null) await _mudar({...e, 'familia': f.isEmpty ? null : f});
        },
      ),
    ]);
  }
}

/// Escolhe a família do estudante: uma já cadastrada ou uma nova.
/// Retorna null se cancelar e '' para "sem família".
Future<String?> escolherFamilia(BuildContext context, Map<String, Object?> e) async {
  final familias = await Db.familias();
  final todos = await Db.estudantes();
  if (!context.mounted) return null;
  final c = TextEditingController(text: familiaDe(e) ?? '');
  return mostrarDialogo<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final tt = Theme.of(ctx).textTheme;
      final atual = c.text.trim();
      final membros = [
        for (final x in todos)
          if (x['id'] != e['id'] && mesmaFamilia({'familia': atual}, x)) x['nome'] as String,
      ];
      String escolhida() {
        final t = c.text.trim();
        return familias.where((f) => f.toLowerCase() == t.toLowerCase()).firstOrNull ?? t;
      }
      return AlertDialog(
        title: Text('Família de ${e['nome']}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Estudantes da mesma família podem fazer a demonstração juntos, mesmo sendo irmão e irmã.',
                  style: tt.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nome da família', hintText: 'Ex.: Cardoso'),
                onChanged: (_) => set(() {}),
                onSubmitted: (_) => Navigator.pop(ctx, escolhida()),
              ),
              if (familias.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Famílias cadastradas', style: tt.labelLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final f in familias)
                    ChoiceChip(
                      label: Text(f),
                      selected: f.toLowerCase() == atual.toLowerCase(),
                      onSelected: (_) => set(() => c.text = f),
                    ),
                ]),
              ],
              if (membros.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Na mesma família: ${membros.join(', ')}', style: tt.bodyMedium),
              ],
            ]),
          ),
        ),
        actions: [
          if (familiaDe(e) != null) TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Sem família')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, escolhida()), child: const Text('Salvar')),
        ],
      );
    }),
  );
}

Future<bool> confirmarExclusaoEstudantes(BuildContext context, int n) async =>
    await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: Text(n == 1 ? 'Excluir estudante?' : 'Excluir $n estudantes?'),
        content: const Text('O histórico de designações é mantido. '
            'Se preferir, apenas desmarque "Ativo(a)" para que não seja mais escolhido.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    ) ==
    true;

Future<String?> _pedirNome(BuildContext context, String inicial) {
  final c = TextEditingController(text: inicial);
  return mostrarDialogo<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Nome do estudante'),
      content: TextField(
        controller: c,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Salvar')),
      ],
    ),
  );
}

/// Novo estudante: nome e, opcionalmente, o grupo.
class _NovoEstudante extends StatefulWidget {
  const _NovoEstudante();

  @override
  State<_NovoEstudante> createState() => _NovoEstudanteState();
}

class _NovoEstudanteState extends State<_NovoEstudante> {
  final _nome = TextEditingController();
  String? _grupo;

  void _ok() {
    final n = _nome.text.trim();
    if (n.isNotEmpty) Navigator.pop(context, (n, _grupo));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Novo estudante'),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _nome,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nome'),
              onSubmitted: (_) => _ok(),
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'anciao', label: Text('Ancião')),
                ButtonSegment(value: 'servo', label: Text('Servo')),
                ButtonSegment(value: 'irmao', label: Text('Irmão')),
                ButtonSegment(value: 'irma', label: Text('Irmã')),
              ],
              selected: {?_grupo},
              onSelectionChanged: (s) => setState(() => _grupo = s.firstOrNull),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _ok, child: const Text('Criar')),
        ],
      );
}

/// Detalhes: Ativo(a) e as opções do grupo, marcadas direto (salvam na hora), e o histórico.
class EstudanteDetalhe extends StatefulWidget {
  final int estudanteId;
  final Future<void> Function() onAlterado;
  final bool isolado;

  const EstudanteDetalhe({super.key, required this.estudanteId, required this.onAlterado, this.isolado = false});

  @override
  State<EstudanteDetalhe> createState() => _EstudanteDetalheState();
}

class _EstudanteDetalheState extends State<EstudanteDetalhe> {
  Map<String, Object?>? _e;
  List<Map<String, Object?>> _hist = [];
  ({int presidente, int oracao}) _funcoes = (presidente: 0, oracao: 0);

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final e = await Db.estudante(widget.estudanteId);
    if (e == null) return;
    final h = await Db.historicoEstudante(e['nome'] as String);
    final f = await Db.contagemFuncoes(e['nome'] as String);
    if (!mounted) return;
    setState(() {
      _e = e;
      _hist = h;
      _funcoes = f;
    });
  }

  Future<void> _definirFamilia() async {
    final f = await escolherFamilia(context, _e!);
    if (f == null) return;
    final e = {..._e!, 'familia': f.isEmpty ? null : f};
    setState(() => _e = e);
    await Db.salvarEstudante(e);
    await widget.onAlterado();
  }

  Future<void> _marcar(String campo, bool v) async {
    final e = {..._e!, campo: v ? 1 : 0};
    setState(() => _e = e);
    await Db.salvarEstudante(e);
    await widget.onAlterado();
  }

  Future<void> _renomear() async {
    final antigo = _e!['nome'] as String;
    final novo = await _pedirNome(context, antigo);
    if (novo == null || novo.isEmpty || novo == antigo) return;
    try {
      await Db.salvarEstudante({..._e!, 'nome': novo}, nomeAntigo: antigo);
      await _carregar();
      await widget.onAlterado();
    } catch (_) {
      if (mounted) _aviso(context, 'Já existe um estudante com esse nome.');
    }
  }

  Future<void> _excluir() async {
    if (!await confirmarExclusaoEstudantes(context, 1)) return;
    await Db.excluirEstudante(widget.estudanteId);
    await widget.onAlterado();
    if (mounted && widget.isolado) Navigator.pop(context);
  }

  /// Uma coluna por parte que o estudante pode fazer (ou já fez), com quantas vezes fez.
  List<Widget> _grafico(Map<String, Object?> e, TextTheme tt) {
    final vezes = <String, int>{'presidente': _funcoes.presidente, 'oracao': _funcoes.oracao};
    for (final h in _hist) {
      final c = chaveVaga(tipoDe(h['tipo'] as String), ajudante: h['como_ajudante'] == 1);
      vezes[c] = (vezes[c] ?? 0) + 1;
    }
    // Aptidão pelo cadastro, mesmo que esteja inativo agora.
    final apto = {...e, 'ativo': 1};
    final colunas = [
      for (final t in tipos)
        if ((t.id != 'ministerio' && t.pode(apto)) || (vezes[t.id] ?? 0) > 0) (t.nome, vezes[t.id] ?? 0),
      if ((apto['ajudante'] == 1 && apto['grupo'] != null) || (vezes['ajudante'] ?? 0) > 0)
        ('Ajudante', vezes['ajudante'] ?? 0),
      if (podeLeitor(apto) || (vezes['leitor_estudo'] ?? 0) > 0) ('Leitor do estudo', vezes['leitor_estudo'] ?? 0),
      if (podePresidente(apto) || _funcoes.presidente > 0) ('Presidente', _funcoes.presidente),
      if (podeOracao(apto) || _funcoes.oracao > 0) ('Oração', _funcoes.oracao),
    ];
    if (colunas.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      Text('Quantas vezes fez cada parte', style: tt.titleMedium),
      const SizedBox(height: 12),
      GraficoPartes(colunas: colunas),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final e = _e;
    if (e == null) return const Center(child: CircularProgressIndicator());
    final tt = Theme.of(context).textTheme;
    final g = e['grupo'] as String?;
    final opcoes = opcoesPorGrupo[g] ?? const <(String, String)>[];
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: widget.isolado,
        title: Text(e['nome'] as String),
        actions: [
          IconButton(tooltip: 'Alterar nome', onPressed: _renomear, icon: const Icon(Icons.edit)),
          IconButton(tooltip: 'Excluir', onPressed: _excluir, icon: const Icon(Icons.delete_outline)),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (g == null)
          Card(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Grupo não definido'),
              subtitle: Text('Na lista, segure o nome para definir Ancião, Servo, Irmão ou Irmã. '
                  'Sem grupo, o estudante não recebe partes.'),
            ),
          ),
        if (!ehAnciaoOuServo(g))
          SwitchListTile(
            title: const Text('Ativo(a)'),
            subtitle: const Text('Só estudantes ativos podem ser escolhidos para as partes'),
            value: e['ativo'] == 1,
            onChanged: (v) => _marcar('ativo', v),
          ),
        for (final o in opcoes)
          SwitchListTile(
            title: Text(o.$2),
            value: e[o.$1] == 1,
            onChanged: (v) => _marcar(o.$1, v),
          ),
        ListTile(
          leading: const Icon(Icons.family_restroom),
          title: const Text('Família'),
          subtitle: Text(familiaDe(e) == null
              ? 'Nenhuma · da mesma família, irmão e irmã podem fazer a demonstração juntos'
              : familiaDe(e)!),
          trailing: const Icon(Icons.chevron_right),
          onTap: _definirFamilia,
        ),
        ..._grafico(e, tt),
        const SizedBox(height: 24),
        Text('Histórico de designações (${_hist.length})', style: tt.titleMedium),
        if (_hist.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nenhuma designação')),
        for (final h in _hist)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text(dataBrCurta(h['data'] as String), style: tt.bodyMedium),
            title: Text('${tipoDe(h['tipo'] as String).nome}${Db.salaB.value ? ' · Sala ${h['sala']}' : ''}'),
            subtitle: Text([
              if (h['como_ajudante'] == 1) 'Ajudante de ${h['estudante']}',
              if (h['como_ajudante'] == 0 && h['ajudante'] != null) 'Ajudante: ${h['ajudante']}',
            ].join('\n')),
          ),
      ]),
    );
  }
}

/// Gráfico de colunas: uma coluna por parte, com o nome e quantas vezes embaixo.
class GraficoPartes extends StatelessWidget {
  final List<(String, int)> colunas;
  const GraficoPartes({super.key, required this.colunas});

  static const _altura = 140.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final maximo = colunas.map((c) => c.$2).fold(0, (a, b) => a > b ? a : b);

    Widget coluna((String, int) c) {
      final (nome, n) = c;
      return Tooltip(
        message: '$nome: $n ${n == 1 ? 'vez' : 'vezes'}',
        triggerMode: TooltipTriggerMode.tap,
        child: Column(children: [
          SizedBox(
            height: _altura,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                width: 28,
                // Zero fica como um traço na base, para a coluna não sumir.
                height: maximo == 0 ? 2 : (n / maximo * _altura).clamp(2.0, _altura),
                decoration: BoxDecoration(
                  color: n == 0 ? cs.outlineVariant : cs.primary,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ),
            ),
          ),
          Container(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 6),
          Text('$n', style: tt.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
          Text(nome, style: tt.labelSmall, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
        ]),
      );
    }

    return LayoutBuilder(builder: (_, caixa) {
      const minima = 76.0;
      if (caixa.maxWidth / colunas.length >= minima) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final c in colunas) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: coluna(c))),
        ]);
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final c in colunas) SizedBox(width: minima, child: coluna(c)),
        ]),
      );
    });
  }
}

/// Aba Listas: os estudantes de um grupo, de quem está há mais tempo sem designação para quem teve
/// a mais recente, com a última designação e a próxima parte indicada pelas diretrizes.
class _Listas extends StatefulWidget {
  final List<Map<String, Object?>> estudantes;
  const _Listas({required this.estudantes});

  @override
  State<_Listas> createState() => _ListasState();
}

class _ListasState extends State<_Listas> {
  static const _grupos = [('irma', 'Irmãs'), ('irmao', 'Irmãos'), ('servo', 'Servos'), ('anciao', 'Anciãos')];
  String _grupo = 'irma';
  Map<String, Ultima> _ultimas = {};
  Map<String, List<Evento>> _historico = {};
  List<Diretriz> _diretrizes = [];
  Map<String, Aguardando> _aguardando = {};
  Map<String, Recusa> _recusas = {};
  bool _carregado = false;

  @override
  void initState() {
    super.initState();
    Db.semanasAlteradas.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    Db.semanasAlteradas.removeListener(_carregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final u = await Db.ultimas();
    final h = await historicoAte('9999-12-31');
    final d = await carregarDiretrizes();
    final r = await carregarRecusas();
    if (!mounted) return;
    setState(() {
      _ultimas = {for (final e in u.entries) e.key.trim(): e.value};
      _historico = h;
      _diretrizes = d;
      _aguardando = aguardandoRodada(widget.estudantes, h, r, d);
      _recusas = ultimaRecusa(r);
      _carregado = true;
    });
  }

  String _descUltima(Ultima u) {
    final t = tipoDe(u.tipo);
    return u.comoAjudante ? '${t.rotuloAjudante} · ${t.nome}' : t.nome;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final hoje = fmtIso.format(DateTime.now());
    final lista =
        [
          for (final e in widget.estudantes)
            if (e['ativo'] == 1 && e['grupo'] == _grupo) e,
        ]..sort((a, b) {
          // Quem recusou e espera a rodada vai para o fim: não é a vez dele.
          final ra = _aguardando.containsKey(a['nome']) ? 1 : 0, rb = _aguardando.containsKey(b['nome']) ? 1 : 0;
          if (ra != rb) return ra - rb;
          final ua = _ultimas[a['nome']]?.data ?? '', ub = _ultimas[b['nome']]?.data ?? '';
          final c = ua.compareTo(ub);
          return c != 0 ? c : (a['nome'] as String).compareTo(b['nome'] as String);
        });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: SegmentedButton<String>(
            segments: [for (final g in _grupos) ButtonSegment(value: g.$1, label: Text(g.$2))],
            selected: {_grupo},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _grupo = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Text(
            'Ativos, de quem está há mais tempo sem designação para quem teve a mais recente; quem recusou e '
          'espera a rodada do grupo fica no fim. '
            'A próxima parte segue as diretrizes (ciclo, balanceamento e "há mais tempo sem fazer essa parte").',
            style: tt.bodySmall,
          ),
        ),
        Expanded(
          child: !_carregado
              ? const Center(child: CircularProgressIndicator())
              : lista.isEmpty
              ? const Center(child: Text('Nenhum estudante ativo neste grupo'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: lista.length,
                  itemBuilder: (_, i) {
                    final e = lista[i];
                    final nome = e['nome'] as String;
                    final u = _ultimas[nome];
                    final prox = proximaParte(e, _historico[nome] ?? const [], _diretrizes);
                    final agendada = u != null && u.data.compareTo(hoje) > 0;
                    final ag = _aguardando[nome];
                    final rec = _recusas[nome];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${i + 1}',
                                style: tt.titleSmall?.copyWith(color: cs.onSurfaceVariant),
                                textAlign: TextAlign.center,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 5,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(nome, style: tt.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  u == null
                                      ? Text('Nunca designado(a)', style: tt.bodySmall?.copyWith(color: cs.error))
                                      : Text(
                                          '${fmtData.format(DateTime.parse(u.data))}${agendada ? ' (agendada)' : ''} · ${_descUltima(u)}',
                                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                        ),
                                  if (ag != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        'Recusou em ${fmtData.format(DateTime.parse(ag.recusa.data))} '
                                        '(${ag.recusa.descricao}) · aguarda a rodada: '
                                        'falta${ag.faltam.length == 1 ? '' : 'm'} ${ag.faltam.length} do grupo',
                                        style: tt.bodySmall?.copyWith(color: cs.error, fontWeight: FontWeight.w500),
                                      ),
                                    ),
                                  if (ag == null && rec != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        'Última recusa: ${fmtData.format(DateTime.parse(rec.data))} (${rec.descricao}) · '
                                        'rodada cumprida',
                                        style: tt.bodySmall?.copyWith(color: cs.outline),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 4,
                              child: prox == null
                                  ? Text(
                                      'Nenhuma parte marcada no cadastro: não entra na designação',
                                      style: tt.bodySmall?.copyWith(color: cs.error, fontWeight: FontWeight.w500),
                                    )
                                  : Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(ag == null ? 'Próxima' : 'Próxima, depois da rodada',
                                            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                                        Text(
                                          nomeVaga(prox.chave),
                                          style: tt.bodyMedium?.copyWith(
                                            color: cs.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        if (prox.motivo != null)
                                          Text(
                                            'pela diretriz "${prox.motivo!.nome}"',
                                            style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                                          ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
