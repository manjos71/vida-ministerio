import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../backup.dart';
import '../db.dart';
import '../atualizacao.dart';
import '../novidades.dart';
import '../jwpub.dart';
import '../lista_txt.dart';
import '../s89.dart';
import 'formularios.dart';
import 'importar_reuniao.dart';
import '../reuniao_pdf.dart';
import '../whatsapp.dart';
import '../visual.dart';

class ConfiguracoesPage extends StatefulWidget {
  const ConfiguracoesPage({super.key});

  @override
  State<ConfiguracoesPage> createState() => _ConfiguracoesPageState();
}

class _ConfiguracoesPageState extends State<ConfiguracoesPage> {
  void _aviso(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _importarApostila() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    try {
      final semanas = await lerJwpub(bytes);
      if (semanas.isEmpty) return _aviso('Nenhuma semana encontrada na apostila.');
      final res = await Db.importarSemanas(semanas);
      Db.semanasAlteradas.value++;
      _aviso([
        '${res.novas} semana(s) nova(s)',
        if (res.atualizadas > 0) '${res.atualizadas} atualizada(s)',
        if (res.mantidas > 0) '${res.mantidas} já com designações (mantidas)',
      ].join(' · '));
    } on JwpubErro catch (e) {
      _aviso(e.msg);
    } catch (e) {
      _aviso('Não foi possível ler o arquivo: $e');
    }
  }

  Future<void> _importarReuniao() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    final List<ReuniaoDesignada> reunioes;
    try {
      reunioes = lerReuniaoPdf(bytes);
    } on JwpubErro catch (e) {
      return _aviso(e.msg);
    } catch (e) {
      return _aviso('Não foi possível ler o arquivo: $e');
    }
    final conferidas = conferirReunioes(reunioes, await Db.estudantes());
    if (!mounted) return;
    final res = await Navigator.of(context).push<ResultadoReuniao>(MaterialPageRoute(
      builder: (_) => ImportarReuniaoPage(reunioes: conferidas),
    ));
    if (res == null) return;
    Db.semanasAlteradas.value++;
    _aviso([
      '${res.preenchidos} designação(ões) preenchida(s)',
      if (res.semanasNovas > 0) '${res.semanasNovas} semana(s) criada(s)',
      if (res.mantidos > 0) '${res.mantidos} já designada(s) no app (mantidas)',
    ].join(' · '));
  }

  Future<void> _importarInstrucoes() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    try {
      final pub = await lerPublicacao(bytes);
      await Db.salvarInstrucoes(pub.titulo, pub.docs);
      _aviso('Instruções importadas: ${pub.docs.length} seção(ões).');
    } on JwpubErro catch (e) {
      _aviso(e.msg);
    } catch (e) {
      _aviso('Não foi possível ler o arquivo: $e');
    }
  }

  Future<void> _importarS89() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final arq = r?.files.single;
    final bytes = arq?.bytes;
    if (arq == null || bytes == null) return;
    try {
      validarModeloS89(bytes);
      await salvarModeloS89(bytes, arq.name);
      if (mounted) setState(() {});
      _aviso('Formulário S-89 importado.');
    } on JwpubErro catch (e) {
      _aviso(e.msg);
    } catch (e) {
      _aviso('Não foi possível ler o arquivo: $e');
    }
  }

  Future<void> _excluirTodos() async {
    final total = (await Db.estudantes()).length;
    if (!mounted) return;
    if (total == 0) return _aviso('Não há estudantes cadastrados.');
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: const Text('Excluir todos os estudantes?'),
        content: Text('Os $total estudantes cadastrados serão apagados. '
            'As semanas e designações já feitas continuam no histórico.\n\nEsta ação não pode ser desfeita.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir todos'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final n = await Db.excluirTodosEstudantes();
    Db.estudantesAlterados.value++;
    _aviso('$n estudantes excluídos.');
  }

  Future<void> _importar({bool listaTxt = false}) async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final arq = r?.files.single;
    final bytes = arq?.bytes;
    if (arq == null || bytes == null) return;
    final List<NomeExtraido> nomes;
    try {
      nomes = listaTxt
          ? extrairNomesDaLista(textoDaLista(bytes))
          : extrairNomes(textoDoArquivo(arq.name, bytes));
    } catch (e) {
      return _aviso('Não foi possível ler o arquivo: $e');
    }
    if (!mounted) return;
    if (nomes.isEmpty) return _aviso('Nenhum nome encontrado nesse arquivo.');
    final cadastrados = await Db.nomesCadastrados();
    if (!mounted) return;
    final n = await Navigator.of(context).push<int>(MaterialPageRoute(
      builder: (_) => ImportarPage(nomes: nomes, cadastrados: cadastrados),
    ));
    if (n != null) {
      Db.estudantesAlterados.value++;
      _aviso('$n estudantes importados.');
    }
  }

  Future<void> _fazerBackup() async {
    final hoje = fmtIso.format(DateTime.now());
    try {
      final bytes = Uint8List.fromList(utf8.encode(await gerarBackup()));
      final caminho = await FilePicker.platform.saveFile(
        dialogTitle: 'Salvar backup',
        fileName: 'vida-ministerio-backup-$hoje.json',
        bytes: bytes,
      );
      if (caminho != null) _aviso('Backup salvo.');
    } catch (e) {
      _aviso('Não foi possível salvar o backup: $e');
    }
  }

  Future<void> _restaurarBackup() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    final Backup b;
    try {
      b = lerBackup(utf8.decode(bytes, allowMalformed: true));
    } on BackupErro catch (e) {
      return _aviso(e.msg);
    }
    if (!mounted) return;
    final ok = await mostrarDialogo<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restaurar backup?'),
        content: Text([
          if (b.criado != null) 'Backup de ${fmtData.format(b.criado!)}.',
          '${b.linhas('estudantes')} estudantes, ${b.linhas('semanas')} semanas, ${b.linhas('designacoes')} designações.',
          '',
          'Todos os dados atuais do app serão substituídos pelos do backup. Se quiser guardar os atuais, faça um backup antes.',
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await restaurarBackup(b);
      _aviso('Backup restaurado.');
    } on BackupErro catch (e) {
      _aviso(e.msg);
    } catch (e) {
      _aviso('Não foi possível restaurar: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações'), actions: [
        IconButton(
          tooltip: 'O que há de novo',
          icon: const Icon(Icons.new_releases_outlined),
          onPressed: () => mostrarNovidades(context),
        ),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            _Secao(titulo: 'Aparência', children: [
              ValueListenableBuilder<TemaApp>(
                valueListenable: Db.tema,
                builder: (_, modo, _) {
                  const nomes = {
                    TemaApp.system: ('Sistema', 'Segue o tema do aparelho', Icons.brightness_auto),
                    TemaApp.light: ('Claro', 'Fundo claro', Icons.light_mode),
                    TemaApp.dark: ('Escuro', 'Fundo escuro', Icons.dark_mode),
                    TemaApp.areia: ('Areia nobre', 'Claro, em tons de areia e bronze', Icons.palette_outlined),
                  };
                  final atual = nomes[modo]!;
                  return ExpansionTile(
                    shape: const Border(),
                    leading: Icon(atual.$3),
                    title: const Text('Tema'),
                    subtitle: Text(atual.$1),
                    children: [
                      RadioGroup<TemaApp>(
                        groupValue: modo,
                        onChanged: (v) => Db.setTema(v!),
                        child: Column(children: [
                          for (final e in nomes.entries)
                            RadioListTile<TemaApp>(
                              value: e.key,
                              secondary: Icon(e.value.$3),
                              title: Text(e.value.$1),
                              subtitle: Text(e.value.$2),
                            ),
                        ]),
                      ),
                    ],
                  );
                },
              ),
            ]),
            _Secao(titulo: 'Congregação', children: [
              ValueListenableBuilder(
                valueListenable: Db.salaB,
                builder: (_, salaB, _) => SwitchListTile(
                  title: const Text('A congregação tem Sala B'),
                  subtitle: Text(salaB
                      ? 'Cada parte tem designação para Sala A e Sala B.'
                      : 'Sala única: não há escolha de sala nas designações.'),
                  value: salaB,
                  onChanged: Db.setSalaB,
                ),
              ),
              ValueListenableBuilder<int>(
                valueListenable: Db.diaReuniao,
                builder: (_, dia, _) => ListTile(
                  title: const Text('Dia da reunião'),
                  subtitle: const Text('Usado na data dos formulários S-89.'),
                  trailing: DropdownButton<int>(
                    value: dia,
                    onChanged: (v) => Db.setDiaReuniao(v!),
                    items: [
                      for (final d in const [
                        (1, 'Segunda-feira'), (2, 'Terça-feira'), (3, 'Quarta-feira'), (4, 'Quinta-feira'),
                        (5, 'Sexta-feira'), (6, 'Sábado'), (7, 'Domingo'),
                      ])
                        DropdownMenuItem(value: d.$1, child: Text(d.$2)),
                    ],
                  ),
                ),
              ),
            ]),
            _Secao(titulo: 'Apostila', children: [
              ListTile(
                leading: const Icon(Icons.menu_book),
                title: const Text('Importar apostila (.jwpub)'),
                subtitle: const Text('Cria as semanas com todas as partes de cada semana da apostila. '
                    'Semanas que já têm designações não são alteradas.'),
                onTap: _importarApostila,
              ),
              ListTile(
                leading: const Icon(Icons.event_available),
                title: const Text('Importar reunião designada (PDF)'),
                subtitle: const Text('Programação da reunião do meio de semana já designada. Preenche presidente, '
                    'orações e partes com quem está no cadastro e tem a atribuição. Você revisa antes.'),
                onTap: _importarReuniao,
              ),
            ]),
            _Secao(titulo: 'Instruções', children: [
              ListTile(
                leading: const Icon(Icons.rule),
                title: const Text('Importar instruções (S-38.jwpub)'),
                subtitle: const Text('Preenche ou atualiza a aba Instruções.'),
                onTap: _importarInstrucoes,
              ),
            ]),
            _Secao(titulo: 'Formulário de designação (S-89)', children: [
              FutureBuilder<String?>(
                future: Db.config('s89_arquivo'),
                builder: (_, snap) => ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Importar formulário S-89'),
                  subtitle: Text(snap.data == null
                      ? 'Nenhum formulário importado (PDF do S-89).'
                      : 'Modelo importado: ${snap.data}'),
                  onTap: _importarS89,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.print_outlined),
                title: const Text('Imprimir ou compartilhar formulários'),
                subtitle: const Text('Escolha o intervalo de semanas e gere os S-89 preenchidos.'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FormulariosPage())),
              ),
            ]),
            _Secao(titulo: 'Estudantes', children: [
              ListTile(
                leading: Icon(Icons.delete_sweep, color: cs.error),
                title: Text('Excluir todos os estudantes', style: TextStyle(color: cs.error)),
                subtitle: const Text('Limpa o cadastro antes de uma nova importação. O histórico é mantido.'),
                onTap: _excluirTodos,
              ),
              ListTile(
                leading: const Icon(Icons.upload_file),
                title: const Text('Importar estudantes do WhatsApp'),
                subtitle: const Text('Página do grupo salva (.html ou .mhtml) ou conversa exportada (.txt ou .zip). '
                    'Você revisa a lista antes de importar.'),
                onTap: _importar,
              ),
              ListTile(
                leading: const Icon(Icons.text_snippet_outlined),
                title: const Text('Importar lista de estudantes (.txt)'),
                subtitle: const Text('Arquivo de texto simples com um nome por linha. '
                    'Você revisa a lista antes de importar.'),
                onTap: () => _importar(listaTxt: true),
              ),
            ]),
            _Secao(titulo: 'Sobre', children: [
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Versão $versaoApp'),
                subtitle: const Text('Toque para ver o que há de novo.'),
                onTap: () => mostrarNovidades(context),
              ),
              ListTile(
                leading: const Icon(Icons.system_update_outlined),
                title: const Text('Verificar atualização'),
                subtitle: const Text('Procura versão nova no GitHub, baixa e instala. '
                    'O app também verifica sozinho ao abrir.'),
                onTap: () => verificarAgora(context),
              ),
            ]),
            _Secao(titulo: 'Backup', children: [
              ListTile(
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Fazer backup'),
                subtitle: const Text('Salva todos os dados (estudantes, famílias, semanas, designações, diretrizes, '
                    'instruções e configurações) num arquivo. Guarde-o fora do tablet, por exemplo no Drive.'),
                onTap: _fazerBackup,
              ),
              ListTile(
                leading: const Icon(Icons.settings_backup_restore),
                title: const Text('Restaurar backup'),
                subtitle: const Text('Substitui todos os dados do app pelos de um arquivo de backup.'),
                onTap: _restaurarBackup,
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class ImportarPage extends StatefulWidget {
  final List<NomeExtraido> nomes;
  final Set<String> cadastrados;

  const ImportarPage({super.key, required this.nomes, required this.cadastrados});

  @override
  State<ImportarPage> createState() => _ImportarPageState();
}

class _Item {
  String nome;
  final bool telefone;
  final bool soPrimeiroNome;
  final bool jaCadastrado;
  bool marcado;
  _Item(this.nome,
      {required this.telefone, required this.soPrimeiroNome, required this.jaCadastrado, required this.marcado});
}

class _ImportarPageState extends State<ImportarPage> {
  late final List<_Item> _itens = [
    for (final n in widget.nomes)
      _Item(
        n.nome,
        telefone: n.telefone,
        soPrimeiroNome: n.soPrimeiroNome,
        jaCadastrado: widget.cadastrados.contains(n.nome.toLowerCase()),
        marcado: !n.telefone && !widget.cadastrados.contains(n.nome.toLowerCase()),
      ),
  ];

  Iterable<_Item> get _marcados => _itens.where((i) => i.marcado && !i.jaCadastrado);

  Future<void> _renomear(_Item i) async {
    final c = TextEditingController(text: i.nome);
    final novo = await mostrarDialogo<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nome do estudante'),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK')),
        ],
      ),
    );
    if (novo != null && novo.trim().isNotEmpty) setState(() => i.nome = novo.trim());
  }

  Future<void> _importar() async {
    final sel = _marcados.toList();
    if (sel.isEmpty) return;
    final n = await Db.importarEstudantes([for (final i in sel) i.nome]);
    if (mounted) Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final qtd = _marcados.length;
    return Scaffold(
      appBar: AppBar(
        title: Text('Importar · ${_itens.length} encontrados'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton.icon(
              onPressed: qtd == 0 ? null : _importar,
              icon: const Icon(Icons.download_done),
              label: Text('Importar $qtd'),
            ),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'Revise a lista: desmarque o que não for estudante e toque no nome para corrigir. '
            'Todos entram como ativos; o grupo (Ancião, Servo, Irmão ou Irmã) e as opções você define depois, '
            'no cadastro. Números de telefone vêm desmarcados.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            ActionChip(
              label: const Text('Marcar todos'),
              onPressed: () => setState(() {
                for (final i in _itens) {
                  i.marcado = true;
                }
              }),
            ),
            ActionChip(
              label: const Text('Desmarcar todos'),
              onPressed: () => setState(() {
                for (final i in _itens) {
                  i.marcado = false;
                }
              }),
            ),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            itemCount: _itens.length,
            itemBuilder: (_, k) {
              final i = _itens[k];
              return ListTile(
                enabled: !i.jaCadastrado,
                leading: Checkbox(
                  value: i.marcado && !i.jaCadastrado,
                  onChanged: i.jaCadastrado ? null : (v) => setState(() => i.marcado = v!),
                ),
                title: Text(i.nome),
                subtitle: i.jaCadastrado
                    ? const Text('Já cadastrado')
                    : i.telefone
                        ? Text('Número de telefone · toque para dar um nome', style: TextStyle(color: cs.outline))
                        : i.soPrimeiroNome && !i.nome.contains(' ')
                            ? Text('Só o primeiro nome · toque para completar', style: TextStyle(color: cs.outline))
                            : null,
                onTap: i.jaCadastrado ? null : () => _renomear(i),
              );
            },
          ),
        ),
      ]),
    );
  }
}

/// Seção das Configurações: título pequeno e os itens num cartão de vidro.
class _Secao extends StatelessWidget {
  final String titulo;
  final List<Widget> children;
  const _Secao({required this.titulo, required this.children});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          child: Text(titulo.toUpperCase(),
              style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: children)),
        ),
      ]),
    );
  }
}
