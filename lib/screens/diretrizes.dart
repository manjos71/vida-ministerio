import 'package:flutter/material.dart';

import '../diretrizes.dart';
import '../db.dart' show nomeSecao, secoes;
import '../visual.dart';

/// Diretrizes da designação automática, em ordem de prioridade. Arrasta-se pelo "≡" para
/// trocar de lugar, como numa playlist.
class DiretrizesPage extends StatefulWidget {
  const DiretrizesPage({super.key});

  @override
  State<DiretrizesPage> createState() => _DiretrizesPageState();
}

class _DiretrizesPageState extends State<DiretrizesPage> {
  List<Diretriz>? _lista;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final l = await carregarDiretrizes();
    if (mounted) setState(() => _lista = l);
  }

  Future<void> _mover(int de, int para) async {
    final l = [..._lista!];
    if (para > de) para--;
    l.insert(para, l.removeAt(de));
    setState(() => _lista = l);
    await ordenarDiretrizes([for (final d in l) d.id!]);
  }

  Future<void> _salvar(Diretriz d) async {
    await salvarDiretriz(d);
    await _carregar();
  }

  Future<void> _nova() async {
    String desc(String tipo) => descricaoTipoDiretriz(tipo);
    final opcoes = <(String, String, Diretriz)>[
      for (final t in tiposDiretriz)
        if (!{'menos_fez', 'ciclo', 'grupo_sem_secao'}.contains(t.$1)) (t.$2, t.$3, Diretriz(tipo: t.$1, nome: t.$2)),
      ('Grupo sem partes numa seção', desc('grupo_sem_secao'),
          const Diretriz(tipo: 'grupo_sem_secao', nome: 'Servos sem partes em Nossa vida cristã', grupo: 'servo',
              etapas: ['vida_crista'])),
      ('Balanceamento de partes — estudantes', 'Equilibra as partes do "Faça seu melhor no ministério".',
          Diretriz(tipo: 'menos_fez', nome: 'Balanceamento de partes', etapas: [for (final p in partesMinisterio) p.$1])),
      ('Balanceamento de partes — anciãos', 'Só entre anciãos: Tesouros, Joias, Vida cristã, Necessidades locais, '
          'Estudo bíblico, "O que você diria?"…',
          Diretriz(tipo: 'menos_fez', nome: 'Balanceamento de partes — anciãos', grupo: 'anciao', etapas: partesDoGrupo('anciao'))),
      ('Balanceamento de partes — servos', 'Só entre servos ministeriais: as partes que eles podem fazer.',
          Diretriz(tipo: 'menos_fez', nome: 'Balanceamento de partes — servos', grupo: 'servo', etapas: partesDoGrupo('servo'))),
      ('Ciclo de partes — estudantes', desc('ciclo'), const Diretriz(tipo: 'ciclo', nome: 'Ciclo de partes')),
      ('Ciclo de partes — anciãos', 'Só entre anciãos. ${desc('ciclo')}',
          const Diretriz(tipo: 'ciclo', nome: 'Ciclo de partes — anciãos', grupo: 'anciao',
              etapas: ['tesouros', 'joias', 'vida_crista', 'estudo_congregacao'])),
      ('Ciclo de partes — servos', 'Só entre servos ministeriais. ${desc('ciclo')}',
          const Diretriz(tipo: 'ciclo', nome: 'Ciclo de partes — servos', grupo: 'servo',
              etapas: ['tesouros', 'joias', 'vida_crista'])),
    ];
    final escolha = await mostrarDialogo<Diretriz>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Nova diretriz'),
        children: [
          for (final o in opcoes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, o.$3),
              child: ListTile(contentPadding: EdgeInsets.zero, title: Text(o.$1), subtitle: Text(o.$2)),
            ),
        ],
      ),
    );
    if (escolha == null || !mounted) return;
    final d = await editarDiretriz(context, escolha);
    if (d != null) await _salvar(d);
  }

  Future<void> _editar(Diretriz d) async {
    final novo = await editarDiretriz(context, d);
    if (novo != null) await _salvar(novo);
  }

  Future<void> _excluir(Diretriz d) async {
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Excluir "${d.nome}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok != true) return;
    await excluirDiretriz(d.id!);
    await _carregar();
  }

  String _descricao(Diretriz d) {
    final quem = d.grupo == null ? '' : '${nomeGrupoDiretriz(d.grupo)}: ';
    return switch (d.tipo) {
      'ciclo' => '$quem${d.etapas.map(nomeEtapa).join(' → ')} → volta ao início',
      'menos_fez' => '${quem}prioridade na parte que menos fez entre: ${d.etapas.map(nomeEtapa).join(', ')}',
      'grupo_sem_secao' => 'Regra: ${nomeGrupoDiretriz(d.grupo).toLowerCase()} não recebem partes em '
          '${d.etapas.map(nomeSecao).join(', ')} (o leitor do estudo bíblico continua).',
      _ => descricaoTipoDiretriz(d.tipo),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = _lista;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'novaDiretriz',
        onPressed: _nova,
        icon: const Icon(Icons.add),
        label: const Text('Nova diretriz'),
      ),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 88),
                  header: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
                    child: Text(
                      'Em Semanas, "Designar automaticamente" preenche as vagas vazias com quem está apto pelo cadastro '
                      'e ainda não está na semana, escolhendo pelas diretrizes ativas. A de cima tem mais prioridade: '
                      'pesa o dobro da seguinte. As regras (⚖) valem sempre que ativas, em qualquer posição. '
                      'Arraste pelo ≡ para mudar a ordem.',
                      style: tt.bodySmall,
                    ),
                  ),
                  itemCount: l.length,
                  onReorder: _mover,
                  itemBuilder: (_, i) {
                    final d = l[i];
                    return Card(
                      key: ValueKey(d.id),
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: ListTile(
                        contentPadding: const EdgeInsets.only(left: 12, right: 4),
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: d.ativa ? cs.primaryContainer : cs.surfaceContainerHighest,
                          child: regrasDiretriz.contains(d.tipo)
                              ? const Icon(Icons.gavel, size: 16)
                              : Text('${l.take(i + 1).where((x) => !regrasDiretriz.contains(x.tipo)).length}',
                                  style: const TextStyle(fontSize: 13)),
                        ),
                        title: Text(d.nome, style: d.ativa ? null : TextStyle(color: cs.outline)),
                        subtitle: Text(_descricao(d), style: d.ativa ? null : TextStyle(color: cs.outline)),
                        onTap: () => _editar(d),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Switch(value: d.ativa, onChanged: (v) => _salvar(d.copiar(ativa: v))),
                          PopupMenuButton<String>(
                            onSelected: (a) => a == 'editar' ? _editar(d) : _excluir(d),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'editar', child: Text('Editar')),
                              PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                            ],
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                              child: Icon(Icons.drag_handle, size: 28),
                            ),
                          ),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}

/// Nome da diretriz e, no ciclo, as etapas. Retorna null se cancelar.
Future<Diretriz?> editarDiretriz(BuildContext context, Diretriz inicial) =>
    mostrarDialogo<Diretriz>(context: context, builder: (_) => _EditorDiretriz(inicial));

class _EditorDiretriz extends StatefulWidget {
  final Diretriz inicial;
  const _EditorDiretriz(this.inicial);

  @override
  State<_EditorDiretriz> createState() => _EditorDiretrizState();
}

class _EditorDiretrizState extends State<_EditorDiretriz> {
  late final _nome = TextEditingController(text: widget.inicial.nome);
  late final List<String> _etapas = [...widget.inicial.etapas];
  late String? _grupo = widget.inicial.grupo;

  bool get _ciclo => widget.inicial.tipo == 'ciclo';

  bool get _menosFez => widget.inicial.tipo == 'menos_fez';

  bool get _semSecao => widget.inicial.tipo == 'grupo_sem_secao';

  bool get _valido =>
      _nome.text.trim().isNotEmpty &&
      (!(_ciclo || _menosFez) || _etapas.length >= 2) &&
      (!_semSecao || (_grupo != null && _etapas.isNotEmpty));

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(widget.inicial.id == null ? 'Nova diretriz' : 'Editar diretriz'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(descricaoTipoDiretriz(widget.inicial.tipo), style: tt.bodySmall),
            const SizedBox(height: 12),
            TextField(
              controller: _nome,
              decoration: const InputDecoration(labelText: 'Nome'),
              onChanged: (_) => setState(() {}),
            ),
            if (_ciclo || _menosFez || _semSecao) ...[
              const SizedBox(height: 16),
              Text(_semSecao ? 'Grupo' : 'Vale para', style: tt.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<String?>(
                segments: [
                  for (final g in _semSecao ? const ['anciao', 'servo'] : const [null, 'anciao', 'servo'])
                    ButtonSegment(value: g, label: Text(nomeGrupoDiretriz(g))),
                ],
                selected: {_grupo},
                emptySelectionAllowed: _semSecao,
                onSelectionChanged: (s) => setState(() => _grupo = s.firstOrNull),
              ),
              if (_grupo != null && !_semSecao)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Só compara os ${nomeGrupoDiretriz(_grupo).toLowerCase()} entre si; '
                      'os demais nem ganham nem perdem com esta diretriz.', style: tt.bodySmall),
                ),
            ],
            if (_semSecao) ...[
              const SizedBox(height: 16),
              Text('Sem partes nas seções', style: tt.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (id, nome) in secoes)
                  FilterChip(
                    label: Text(nome),
                    selected: _etapas.contains(id),
                    onSelected: (v) => setState(() => v ? _etapas.add(id) : _etapas.remove(id)),
                  ),
              ]),
            ],
            if (_menosFez) ...[
              const SizedBox(height: 16),
              Text('Partes que entram no equilíbrio', style: tt.titleSmall),
              for (final (titulo, partes) in [
                ('Partes de estudantes', partesMinisterio),
                ('Partes de anciãos e servos', partesDesignados),
              ]) ...[
                const SizedBox(height: 8),
                Text(titulo, style: tt.labelMedium),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final p in partes)
                    FilterChip(
                      label: Text(p.$2),
                      selected: _etapas.contains(p.$1),
                      onSelected: (v) => setState(() => v ? _etapas.add(p.$1) : _etapas.remove(p.$1)),
                    ),
                ]),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _etapas.length < 2
                      ? 'Escolha pelo menos duas partes.'
                      : 'Dica: não misture os dois grupos. Um ancião também é apto para Iniciando, e uma '
                          'parte que ele nunca faz deixaria todas as outras sempre "na frente".',
                  style: tt.bodySmall,
                ),
              ),
            ],
            if (_ciclo) ...[
              const SizedBox(height: 16),
              Text('Etapas, em ordem', style: tt.titleSmall),
              const SizedBox(height: 8),
              if (_etapas.isEmpty) Text('Toque nas partes abaixo para montar o ciclo.', style: tt.bodySmall),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (var i = 0; i < _etapas.length; i++)
                  InputChip(
                    avatar: CircleAvatar(child: Text('${i + 1}')),
                    label: Text(nomeEtapa(_etapas[i])),
                    onDeleted: () => setState(() => _etapas.removeAt(i)),
                  ),
              ]),
              const SizedBox(height: 16),
              Text('Adicionar etapa no fim', style: tt.titleSmall),
              for (final (titulo, opcoes) in [
                ('Partes de estudantes', etapasCiclo),
                ('Partes de anciãos e servos', partesDesignados),
              ]) ...[
                const SizedBox(height: 8),
                Text(titulo, style: tt.labelMedium),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in opcoes)
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 18),
                      label: Text(e.$2),
                      onPressed: () => setState(() => _etapas.add(e.$1)),
                    ),
                ]),
              ],
              if (_etapas.length == 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('O ciclo precisa de pelo menos duas etapas.', style: tt.bodySmall),
                ),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: !_valido ? null : () => Navigator.pop(context, widget.inicial.copiar(nome: _nome.text.trim(), etapas: _etapas, grupo: () => _grupo)),
          child: const Text('Salvar'),
        ),
      ],
    );
  }
}
