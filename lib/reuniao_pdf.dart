/// Lê a programação da reunião do meio de semana já designada, em PDF
/// (relatório "Reunião do meio de semana": semana, partes e nomes à direita).
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'db.dart';
import 'jwpub.dart' show tipoDaParte, JwpubErro;

class ParteDesignada {
  final int numero;
  final String tipo;
  final String titulo;
  final int? minutos;

  /// Nomes como aparecem no PDF ("Estudante / Ajudante").
  final String? estudante;
  final String? ajudante;

  const ParteDesignada(this.numero, this.tipo, this.titulo, this.minutos, this.estudante, this.ajudante);
}

class ReuniaoDesignada {
  /// Data da reunião, como no PDF.
  final DateTime data;

  /// Leitura da semana (ex.: "JEREMIAS 40-41").
  final String leitura;
  final List<ParteDesignada> partes;

  /// Nomes como aparecem no PDF.
  final String? presidente, oracaoInicial, oracaoFinal;

  const ReuniaoDesignada(this.data, this.leitura, this.partes,
      {this.presidente, this.oracaoInicial, this.oracaoFinal});

  /// Segunda-feira da semana: é a data com que as semanas ficam guardadas.
  DateTime get segunda => DateTime(data.year, data.month, data.day - (data.weekday - 1));

  /// Título no mesmo formato da apostila: "5-11 de outubro" ou "28 de setembro–4 de outubro".
  String get tituloSemana {
    final ini = segunda, fim = ini.add(const Duration(days: 6));
    final mes = DateFormat('MMMM', 'pt_BR');
    return ini.month == fim.month
        ? '${ini.day}-${fim.day} de ${mes.format(ini)}'
        : '${ini.day} de ${mes.format(ini)}–${fim.day} de ${mes.format(fim)}';
  }
}

/// Uma linha do relatório: o texto da coluna da esquerda (semana, partes)
/// e o da direita (nomes).
typedef LinhaRelatorio = ({String esquerda, String direita});

const _meses = {
  'janeiro': 1, 'fevereiro': 2, 'março': 3, 'marco': 3, 'abril': 4, 'maio': 5, 'junho': 6,
  'julho': 7, 'agosto': 8, 'setembro': 9, 'outubro': 10, 'novembro': 11, 'dezembro': 12,
};

final _cabecalho = RegExp(r'^(\d{1,2})\s+de\s+(\p{L}+)\s+de\s+(\d{4})\s*(?:\|\s*(.*))?$', unicode: true);
final _parte = RegExp(r'^(\d{1,2})\s*\.\s*(.+)$');
final _minutos = RegExp(r'\(\s*(\d+)\s*min\s*\)');
final _rotulo = RegExp(r'\s*(Presidente|Oração)\s*$');

/// Interpreta as linhas do relatório: semanas, partes, presidente e orações.
List<ReuniaoDesignada> interpretarReuniao(List<LinhaRelatorio> linhas) {
  final reunioes = <ReuniaoDesignada>[];
  DateTime? data;
  var leitura = '';
  var secao = 'tesouros';
  var partes = <ParteDesignada>[];
  String? presidente, oracaoInicial, oracaoFinal;
  // Parte em leitura: o título pode quebrar em mais de uma linha antes do "(N min)".
  ({int numero, String titulo, String nomes})? aberta;

  void fecharParte() {
    final a = aberta;
    aberta = null;
    if (a == null) return;
    final m = _minutos.firstMatch(a.titulo);
    final titulo = a.titulo.replaceAll(_minutos, '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final nomes = a.nomes.split('/').map((n) => n.trim()).where((n) => n.isNotEmpty).toList();
    partes.add(ParteDesignada(
      a.numero,
      tipoDaParte(a.numero, secao, titulo),
      titulo,
      m == null ? null : int.parse(m[1]!),
      nomes.firstOrNull,
      nomes.length > 1 ? nomes[1] : null,
    ));
  }

  void fecharReuniao() {
    fecharParte();
    final d = data;
    if (d != null && partes.isNotEmpty) {
      reunioes.add(ReuniaoDesignada(d, leitura, partes,
          presidente: presidente, oracaoInicial: oracaoInicial, oracaoFinal: oracaoFinal));
    }
    partes = [];
    presidente = oracaoInicial = oracaoFinal = null;
  }

  for (final l in linhas) {
    final rotulo = _rotulo.firstMatch(l.esquerda)?[1];
    final esq = l.esquerda.replaceFirst(_rotulo, '').trim();
    final dir = l.direita.trim();
    final nome = dir.isEmpty ? null : dir;
    final cab = _cabecalho.firstMatch(esq);
    final mes = cab == null ? null : _meses[cab[2]!.toLowerCase()];
    if (cab != null && mes != null) {
      fecharReuniao();
      data = DateTime(int.parse(cab[3]!), mes, int.parse(cab[1]!));
      leitura = (cab[4] ?? '').trim();
      secao = 'tesouros';
      if (rotulo == 'Presidente') presidente = nome;
      continue;
    }
    if (data == null) continue;
    if (rotulo == 'Presidente') {
      presidente = nome;
      continue;
    }
    if (rotulo == 'Oração') {
      // A primeira oração vem antes das partes; a outra, no fim.
      fecharParte();
      if (partes.isEmpty) {
        oracaoInicial = nome;
      } else {
        oracaoFinal = nome;
      }
      continue;
    }
    final maiusculas = esq.toUpperCase();
    if (esq.isNotEmpty && esq == maiusculas && RegExp(r'\p{L}', unicode: true).hasMatch(esq)) {
      fecharParte();
      if (maiusculas.contains('TESOUROS')) secao = 'tesouros';
      if (maiusculas.contains('MINISTÉRIO') || maiusculas.contains('MINISTERIO')) secao = 'ministerio';
      if (maiusculas.contains('VIDA CRIST')) secao = 'vida_crista';
      continue;
    }
    final p = _parte.firstMatch(esq);
    if (p != null) {
      fecharParte();
      aberta = (numero: int.parse(p[1]!), titulo: p[2]!, nomes: dir);
      continue;
    }
    final a = aberta;
    if (a != null && !_minutos.hasMatch(a.titulo) && (esq.isNotEmpty || dir.isNotEmpty)) {
      // Continuação do título (e, às vezes, dos nomes) da parte anterior.
      aberta = (numero: a.numero, titulo: '${a.titulo} $esq', nomes: a.nomes.isEmpty ? dir : '${a.nomes} $dir');
      continue;
    }
    fecharParte();
  }
  fecharReuniao();
  return reunioes;
}

/// Lê o PDF: agrupa as palavras em linhas pela altura e separa as colunas pela
/// posição em que começam os nomes (logo à direita de "Presidente" e "Oração").
List<ReuniaoDesignada> lerReuniaoPdf(Uint8List bytes) {
  final PdfDocument doc;
  try {
    doc = PdfDocument(inputBytes: bytes);
  } catch (_) {
    throw JwpubErro('O arquivo não é um PDF válido.');
  }
  try {
    final palavras = <({int pagina, double x, double y, String texto})>[];
    for (final linha in PdfTextExtractor(doc).extractTextLines()) {
      for (final w in linha.wordCollection) {
        final t = w.text.trim();
        if (t.isEmpty) continue;
        palavras.add((pagina: linha.pageIndex, x: w.bounds.left, y: w.bounds.top, texto: t));
      }
    }
    palavras.sort((a, b) => a.pagina != b.pagina
        ? a.pagina - b.pagina
        : (a.y - b.y).abs() > 3
            ? a.y.compareTo(b.y)
            : a.x.compareTo(b.x));

    // Início da coluna de nomes: onde mais vezes começa a palavra à direita dos rótulos.
    // Pela maioria, porque "Oração" também aparece em títulos (Cântico 44: "Oração de um servo aflito").
    final votos = <int, ({int n, double x})>{};
    for (var i = 0; i + 1 < palavras.length; i++) {
      final w = palavras[i], prox = palavras[i + 1];
      if ((w.texto == 'Presidente' || w.texto == 'Oração') && prox.pagina == w.pagina && (prox.y - w.y).abs() <= 3) {
        final v = votos[(prox.x / 4).round()];
        votos[(prox.x / 4).round()] = (n: (v?.n ?? 0) + 1, x: v == null ? prox.x : min(v.x, prox.x));
      }
    }
    if (votos.isEmpty) throw JwpubErro('Esse PDF não parece uma programação da reunião do meio de semana.');
    final coluna = votos.values.reduce((a, b) => b.n > a.n ? b : a).x;

    final linhas = <LinhaRelatorio>[];
    var esq = <String>[], dir = <String>[];
    ({int pagina, double y})? atual;
    void fechar() {
      if (esq.isNotEmpty || dir.isNotEmpty) linhas.add((esquerda: esq.join(' '), direita: dir.join(' ')));
      esq = [];
      dir = [];
    }

    for (final w in palavras) {
      final a = atual;
      if (a == null || a.pagina != w.pagina || (w.y - a.y).abs() > 3) {
        fechar();
        atual = (pagina: w.pagina, y: w.y);
      }
      (w.x >= coluna - 2 ? dir : esq).add(w.texto);
    }
    fechar();
    final reunioes = interpretarReuniao(linhas);
    if (reunioes.isEmpty) throw JwpubErro('Nenhuma semana designada encontrada nesse PDF.');
    return reunioes;
  } finally {
    doc.dispose();
  }
}

/// Chave para comparar nomes: sem acentos, minúsculas e com espaços simples.
String chaveNome(String nome) {
  const com = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  const sem = 'aaaaaeeeeiiiiooooouuuucn';
  final b = StringBuffer();
  for (final c in nome.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ').split('')) {
    final i = com.indexOf(c);
    b.write(i < 0 ? c : sem[i]);
  }
  return b.toString();
}

/// Nome do PDF conferido com o cadastro e com as atribuições da vaga.
class NomeConferido {
  /// Como está no PDF.
  final String pdf;

  /// Cadastro com o mesmo nome (sem diferenciar acentos e maiúsculas), ou null.
  final Map<String, Object?>? estudante;

  /// O cadastrado tem a atribuição dessa vaga.
  final bool permitido;

  const NomeConferido(this.pdf, this.estudante, this.permitido);

  /// Nome que vai para a designação, ou null se a vaga fica em branco (não cadastrado).
  /// Quem está cadastrado entra mesmo sem a atribuição: o PDF registra o que aconteceu,
  /// e o histórico precisa contar essa parte.
  String? get nome => estudante?['nome'] as String?;

  String get motivo => estudante == null ? 'não cadastrado' : (permitido ? '' : 'sem a atribuição');
}

class ParteConferida {
  final ParteDesignada parte;
  final NomeConferido? estudante, ajudante;
  const ParteConferida(this.parte, this.estudante, this.ajudante);
}

class ReuniaoConferida {
  final ReuniaoDesignada reuniao;
  final NomeConferido? presidente, oracaoInicial, oracaoFinal;
  final List<ParteConferida> partes;
  const ReuniaoConferida(this.reuniao, this.presidente, this.oracaoInicial, this.oracaoFinal, this.partes);

  /// Todos os nomes do PDF desta semana, na ordem do programa.
  Iterable<NomeConferido> get nomes => [
        presidente, oracaoInicial,
        for (final p in partes) ...[p.estudante, p.ajudante],
        oracaoFinal,
      ].whereType<NomeConferido>();
}

/// Confere cada nome do PDF com o cadastro: só preenche quem está cadastrado e tem a
/// atribuição da vaga (as mesmas regras da escolha manual). O ajudante/leitor só entra
/// se o estudante da parte também entrar.
List<ReuniaoConferida> conferirReunioes(List<ReuniaoDesignada> lista, List<Map<String, Object?>> estudantes) {
  final porChave = {for (final e in estudantes) chaveNome(e['nome'] as String): e};
  NomeConferido? conferir(String? pdf, bool Function(Map<String, Object?>) regra) {
    if (pdf == null) return null;
    final e = porChave[chaveNome(pdf)];
    return NomeConferido(pdf, e, e != null && regra(e));
  }

  return [
    for (final r in lista)
      ReuniaoConferida(
        r,
        conferir(r.presidente, podePresidente),
        conferir(r.oracaoInicial, podeOracao),
        conferir(r.oracaoFinal, podeOracao),
        [
          for (final p in r.partes)
            () {
              final t = tipoDe(p.tipo);
              final est = conferir(p.estudante, t.pode);
              final ajud = conferir(p.ajudante, (e) => podeAjudanteNa(t, est?.estudante, e));
              return ParteConferida(p, est, ajud);
            }(),
        ],
      ),
  ];
}

/// Resultado da importação de uma programação designada.
typedef ResultadoReuniao = ({int semanasNovas, int preenchidos, int mantidos});

/// Grava as reuniões: cria as semanas que não existem (com as partes do PDF) e preenche,
/// na Sala A, as vagas conferidas. Designações já feitas no app são mantidas.
Future<ResultadoReuniao> importarReunioes(List<ReuniaoConferida> lista) async {
  var semanasNovas = 0, preenchidos = 0, mantidos = 0;
  await Db.db.transaction((t) async {
    for (final c in lista) {
      final r = c.reuniao;
      final ini = fmtIso.format(r.segunda);
      final fim = fmtIso.format(r.segunda.add(const Duration(days: 6)));
      final ex = await t.query('semanas', where: 'data BETWEEN ? AND ?', whereArgs: [ini, fim], orderBy: 'data');
      final int semanaId;
      final Map<String, Object?> semana;
      if (ex.isEmpty) {
        semanaId = await t.insert('semanas', {'data': ini, 'titulo': r.tituloSemana});
        semana = {};
        semanasNovas++;
      } else {
        semanaId = ex.first['id'] as int;
        semana = ex.first;
      }

      for (final (coluna, conferido) in [
        ('presidente', c.presidente),
        ('oracao_inicial', c.oracaoInicial),
        ('oracao_final', c.oracaoFinal),
      ]) {
        final nome = conferido?.nome;
        if (nome == null) continue;
        if (semana[coluna] != null) {
          mantidos++;
          continue;
        }
        await t.update('semanas', {coluna: nome}, where: 'id = ?', whereArgs: [semanaId]);
        preenchidos++;
      }

      for (final pc in c.partes) {
        final p = pc.parte;
        final achada = await t.query('partes', where: 'semana_id = ? AND numero = ?', whereArgs: [semanaId, p.numero]);
        final int parteId;
        if (achada.isEmpty) {
          parteId = await t.insert('partes', {
            'semana_id': semanaId, 'tipo': p.tipo, 'ordem': p.numero, 'numero': p.numero,
            'tema': p.titulo, 'minutos': p.minutos,
          });
        } else {
          parteId = achada.first['id'] as int;
        }
        final estudante = pc.estudante?.nome;
        if (estudante == null) continue;
        final ajudante = pc.ajudante?.nome;
        final ja = await t.query('designacoes', where: 'parte_id = ? AND sala = ?', whereArgs: [parteId, 'A']);
        if (ja.isNotEmpty) {
          // Mesmo estudante e ajudante em branco no app (importação antiga): completa o ajudante.
          final d = ja.first;
          if (ajudante != null && ((d['ajudante'] as String?) ?? '').trim().isEmpty &&
              chaveNome(d['estudante'] as String? ?? '') == chaveNome(estudante)) {
            await t.update('designacoes', {'ajudante': ajudante}, where: 'id = ?', whereArgs: [d['id']]);
            preenchidos++;
          } else {
            mantidos++;
          }
          continue;
        }
        // A parte da apostila foi trocada na congregação (ex.: Necessidades locais): vale a do PDF.
        if (achada.isNotEmpty && chaveNome(achada.first['tema'] as String? ?? '') != chaveNome(p.titulo)) {
          await t.update('partes', {'tipo': p.tipo, 'tema': p.titulo, 'minutos': p.minutos},
              where: 'id = ?', whereArgs: [parteId]);
        }
        await t.insert('designacoes', {'parte_id': parteId, 'sala': 'A', 'estudante': estudante, 'ajudante': ajudante});
        preenchidos += ajudante == null ? 1 : 2;
      }
    }
  });
  return (semanasNovas: semanasNovas, preenchidos: preenchidos, mantidos: mantidos);
}
