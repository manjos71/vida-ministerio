import 'package:flutter/material.dart';

import '../db.dart';
import '../reuniao_pdf.dart';

/// Revisão da programação designada lida do PDF antes de gravar.
class ImportarReuniaoPage extends StatefulWidget {
  final List<ReuniaoConferida> reunioes;

  const ImportarReuniaoPage({super.key, required this.reunioes});

  @override
  State<ImportarReuniaoPage> createState() => _ImportarReuniaoPageState();
}

class _ImportarReuniaoPageState extends State<ImportarReuniaoPage> {
  late final _marcadas = List.filled(widget.reunioes.length, true);
  bool _gravando = false;

  Iterable<ReuniaoConferida> get _selecionadas =>
      [for (var i = 0; i < widget.reunioes.length; i++) if (_marcadas[i]) widget.reunioes[i]];

  Future<void> _importar() async {
    setState(() => _gravando = true);
    final r = await importarReunioes(_selecionadas.toList());
    if (mounted) Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final nomes = _selecionadas.expand((r) => r.nomes).toList();
    final entram = nomes.where((n) => n.nome != null).length;
    final semCadastro = nomes.where((n) => n.estudante == null).length;
    final semAtribuicao = nomes.where((n) => n.nome != null && !n.permitido).length;

    Widget linha(String rotulo, NomeConferido? n) {
      final ok = n?.nome != null;
      final aviso = ok && !n!.permitido;
      return ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(
          n == null ? Icons.remove : (aviso ? Icons.warning_amber : (ok ? Icons.check_circle : Icons.block)),
          size: 20,
          color: aviso ? cs.tertiary : (ok ? cs.primary : cs.outline),
        ),
        title: Text(rotulo, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: n == null
            ? Text('—', style: TextStyle(color: cs.outline))
            : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(n.pdf,
                    style: ok
                        ? const TextStyle(fontWeight: FontWeight.w600)
                        : TextStyle(color: cs.outline, decoration: TextDecoration.lineThrough)),
                if (!ok) Text(n.motivo, style: tt.labelSmall?.copyWith(color: cs.error)),
                if (aviso) Text('${n.motivo} · entra assim mesmo', style: tt.labelSmall?.copyWith(color: cs.tertiary)),
              ]),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Importar reunião · ${widget.reunioes.length} semana(s)'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton.icon(
              onPressed: _gravando || entram == 0 ? null : _importar,
              icon: const Icon(Icons.download_done),
              label: Text('Preencher $entram'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Text(
              'Entram todos os nomes que estão no cadastro, mesmo sem a atribuição da vaga (⚠), para o '
              'histórico contar o que aconteceu. Quem não está no cadastro fica em branco. Designações já feitas '
              'no app não são alteradas; só um ajudante em branco é completado. Semanas que ainda não existem '
              'são criadas com as partes do PDF.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(avatar: Icon(Icons.check_circle, color: cs.primary, size: 18), label: Text('$entram preenchidos')),
              if (semCadastro > 0) Chip(avatar: const Icon(Icons.person_off_outlined, size: 18), label: Text('$semCadastro não cadastrados')),
              if (semAtribuicao > 0)
                Chip(
                    avatar: Icon(Icons.warning_amber, color: cs.tertiary, size: 18),
                    label: Text('$semAtribuicao sem a atribuição (entram)')),
            ]),
            for (var i = 0; i < widget.reunioes.length; i++)
              Builder(builder: (_) {
                final c = widget.reunioes[i];
                final r = c.reuniao;
                return Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: Column(children: [
                    CheckboxListTile(
                      value: _marcadas[i],
                      onChanged: (v) => setState(() => _marcadas[i] = v!),
                      title: Text(r.tituloSemana, style: tt.titleMedium),
                      subtitle: Text('Reunião em ${fmtData.format(r.data)}${r.leitura.isEmpty ? '' : ' · ${r.leitura}'}'),
                    ),
                    if (_marcadas[i]) ...[
                      const Divider(height: 1),
                      linha('Presidente', c.presidente),
                      linha('Oração inicial', c.oracaoInicial),
                      for (final p in c.partes) ...[
                        linha('${p.parte.numero}. ${p.parte.titulo}', p.estudante),
                        if (p.parte.ajudante != null) linha('     ${tipoDe(p.parte.tipo).rotuloAjudante}', p.ajudante),
                      ],
                      linha('Oração final', c.oracaoFinal),
                    ],
                  ]),
                );
              }),
          ]),
        ),
      ),
    );
  }
}
