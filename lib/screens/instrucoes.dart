import 'package:flutter/material.dart';

import '../db.dart';
import '../layout.dart';
import 'diretrizes.dart';
import '../visual.dart';

/// Aba Instruções: as instruções da reunião (S-38) e as diretrizes da designação automática.
class InstrucoesPage extends StatelessWidget {
  const InstrucoesPage({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Instruções'),
            bottom: const TabBar(tabs: [
              Tab(icon: Icon(Icons.menu_book_outlined), text: 'Instruções da reunião'),
              Tab(icon: Icon(Icons.low_priority), text: 'Diretrizes para designação'),
            ]),
          ),
          body: const TabBarView(
            physics: NeverScrollableScrollPhysics(),
            children: [_InstrucoesS38(), DiretrizesPage()],
          ),
        ),
      );
}

/// Instruções importadas do S-38 em Configurações.
class _InstrucoesS38 extends StatefulWidget {
  const _InstrucoesS38();

  @override
  State<_InstrucoesS38> createState() => _InstrucoesS38State();
}

class _InstrucoesS38State extends State<_InstrucoesS38> {
  List<Map<String, Object?>> _docs = [];
  String? _titulo;
  int? _selecionado;

  @override
  void initState() {
    super.initState();
    Db.instrucoesAlteradas.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    Db.instrucoesAlteradas.removeListener(_carregar);
    super.dispose();
  }

  Future<void> _carregar() async {
    final d = await Db.instrucoes();
    final t = await Db.config('instrucoes_titulo');
    if (!mounted) return;
    setState(() {
      _docs = d;
      _titulo = t;
      if (_selecionado != null && !d.any((x) => x['id'] == _selecionado)) _selecionado = null;
      _selecionado ??= d.isEmpty ? null : d.first['id'] as int;
    });
  }

  void _abrir(int id, String titulo) {
    if (telaLarga(context)) {
      setState(() => _selecionado = id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(titulo)), body: ConteudoInstrucao(id: id)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final largo = telaLarga(context);
    final tt = Theme.of(context).textTheme;
    final lista = Scaffold(
      body: _docs.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.rule, size: 48),
                  const SizedBox(height: 12),
                  const Text('Nenhuma instrução importada'),
                  const SizedBox(height: 8),
                  Text('Importe o S-38.jwpub em Configurações', style: tt.bodySmall),
                ]),
              ),
            )
          : ListView(children: [
              if (_titulo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(_titulo!, style: tt.labelLarge),
                ),
              for (final d in _docs)
                ListTile(
                  selected: largo && d['id'] == _selecionado,
                  title: Text(d['titulo'] as String),
                  onTap: () => _abrir(d['id'] as int, d['titulo'] as String),
                ),
            ]),
    );
    if (!largo) return lista;
    return Row(children: [
      SizedBox(width: 360, child: lista),
      const Divisoria(),
      Expanded(
        child: _selecionado == null
            ? const Center(child: Text('Selecione uma seção'))
            : ConteudoInstrucao(key: ValueKey('$_selecionado-${Db.instrucoesAlteradas.value}'), id: _selecionado!),
      ),
    ]);
  }
}

class ConteudoInstrucao extends StatefulWidget {
  final int id;
  const ConteudoInstrucao({super.key, required this.id});

  @override
  State<ConteudoInstrucao> createState() => _ConteudoInstrucaoState();
}

class _ConteudoInstrucaoState extends State<ConteudoInstrucao> {
  List<BlocoTexto>? _blocos;

  @override
  void initState() {
    super.initState();
    Db.blocosInstrucao(widget.id).then((b) {
      if (mounted) setState(() => _blocos = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final blocos = _blocos;
    if (blocos == null) return const Center(child: CircularProgressIndicator());
    final tt = Theme.of(context).textTheme;
    return SelectionArea(
      child: ListView(padding: const EdgeInsets.all(24), children: [
        for (final b in blocos)
          switch (b.tipo) {
            'h' => Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Text(b.texto, style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              ),
            'li' => Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(b.texto, style: tt.bodyLarge)),
                ]),
              ),
            _ => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(b.texto, style: tt.bodyLarge),
              ),
          },
      ]),
    );
  }
}
