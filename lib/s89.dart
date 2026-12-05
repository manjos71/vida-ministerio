/// Formulário S-89 (Designação para a reunião Nossa Vida e Ministério Cristão):
/// preenche os campos do PDF original importado, com quatro formulários por página.
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'db.dart';
import 'jwpub.dart' show JwpubErro;

/// Cada página do S-89 tem 4 formulários (2 x 2), cada um com Nome, Ajudante, Data, Número da parte
/// e três caixas de Local (Salão principal, Sala B, Sala C).
const _formsPorPagina = 4;

/// Posição dos campos no PDF oficial (S-89-T 11/23), em pontos, com origem no canto inferior esquerdo:
/// (esquerda, base, direita, topo). Os campos do PDF são anotações soltas, sem registro de formulário,
/// por isso o texto é escrito sobre o PDF nessas posições.
const _nome = (78.0, 749.0, 257.0, 766.0);
const _ajudante = (99.0, 726.0, 257.0, 743.0);
const _data = (73.0, 703.0, 257.0, 720.0);
const _numero = (144.0, 679.0, 257.0, 696.0);
const _caixas = [(53.0, 626.0, 64.0, 636.0), (53.0, 611.0, 64.0, 622.0), (53.0, 597.0, 64.0, 608.0)];
const _deslocamentoX = [0.0, 298.0, 0.0, 298.0];
const _deslocamentoY = [0.0, 0.0, -421.0, -421.0];

/// O PDF importado fica guardado no banco.
Future<Uint8List?> modeloS89Salvo() async {
  final b64 = await Db.config('s89_pdf');
  return b64 == null ? null : base64Decode(b64);
}

Future<void> salvarModeloS89(Uint8List bytes, String nomeArquivo) async {
  await Db.setConfig('s89_pdf', base64Encode(bytes));
  await Db.setConfig('s89_arquivo', nomeArquivo);
}

/// Confere se o arquivo parece o formulário S-89: uma página A4 com o título do formulário.
void validarModeloS89(Uint8List bytes) {
  PdfDocument? doc;
  try {
    doc = PdfDocument(inputBytes: bytes);
    final tam = doc.pages.count == 1 ? doc.pages[0].size : null;
    final a4 = tam != null && (tam.width - 595).abs() < 3 && (tam.height - 842).abs() < 3;
    // O PDF quebra o texto em pedaços (kerning): compara só letras e números, sem espaços.
    final texto = a4 ? PdfTextExtractor(doc).extractText().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9-]'), '') : '';
    if (!a4 || !(texto.contains('S-89') || texto.contains('NOSSAVIDAEMINIST'))) {
      throw JwpubErro('Este PDF não parece ser o formulário S-89 (uma página A4 com quatro designações).');
    }
  } on JwpubErro {
    rethrow;
  } catch (_) {
    throw JwpubErro('Não consegui abrir este PDF.');
  } finally {
    doc?.dispose();
  }
}

typedef _Rect = (double, double, double, double);

/// Escreve [texto] dentro do campo, alinhado à esquerda e centralizado na vertical.
void _escrever(PdfPage pg, _Rect r, int forma, String texto) {
  if (texto.isEmpty) return;
  final dx = _deslocamentoX[forma], dy = _deslocamentoY[forma];
  final h = pg.size.height;
  pg.graphics.drawString(
    texto,
    PdfStandardFont(PdfFontFamily.helvetica, 10.5),
    brush: PdfBrushes.black,
    bounds: Rect.fromLTRB(r.$1 + dx + 2, h - (r.$4 + dy), r.$3 + dx, h - (r.$2 + dy)),
    format: PdfStringFormat(lineAlignment: PdfVerticalAlignment.middle, wordSpacing: 0),
  );
}

/// Marca a caixa com um X.
void _marcar(PdfPage pg, _Rect r, int forma) {
  final dx = _deslocamentoX[forma], dy = _deslocamentoY[forma];
  final h = pg.size.height;
  pg.graphics.drawString(
    'X',
    PdfStandardFont(PdfFontFamily.helvetica, 10, style: PdfFontStyle.bold),
    brush: PdfBrushes.black,
    // Área maior que a caixa (10 pt), senão a biblioteca não desenha o X.
    bounds: Rect.fromLTRB(r.$1 + dx - 6, h - (r.$4 + dy) - 6, r.$3 + dx + 6, h - (r.$2 + dy) + 6),
    format: PdfStringFormat(alignment: PdfTextAlignment.center, lineAlignment: PdfVerticalAlignment.middle),
  );
}

/// Preenche o modelo com as designações (4 por página) e devolve o PDF pronto.
/// [diaReuniao] é o dia da semana da reunião (1 = segunda ... 7 = domingo), usado na Data.
Future<Uint8List> preencherS89(Uint8List modelo, List<Map<String, Object?>> designacoes, {int diaReuniao = 3}) async {
  if (designacoes.isEmpty) throw JwpubErro('Nenhuma designação para preencher.');
  final saida = PdfDocument();
  saida.pageSettings.margins.all = 0;
  for (var i = 0; i < designacoes.length; i += _formsPorPagina) {
    final doc = PdfDocument(inputBytes: modelo);
    final pg = doc.pages[0];
    final grupo = designacoes.skip(i).take(_formsPorPagina).toList();
    for (var k = 0; k < grupo.length; k++) {
      final d = grupo[k];
      final data = DateTime.parse(d['data'] as String).add(Duration(days: diaReuniao - 1));
      _escrever(pg, _nome, k, d['estudante'] as String);
      _escrever(pg, _ajudante, k, (d['ajudante'] as String?) ?? '');
      _escrever(pg, _data, k, dataBr(fmtIso.format(data)));
      _escrever(pg, _numero, k, '${d['numero'] ?? ''}');
      // Salão principal (Sala A) ou Sala B; a Sala C não é usada.
      _marcar(pg, _caixas[d['sala'] == 'B' ? 1 : 0], k);
    }
    saida.pageSettings.size = pg.size;
    saida.pages.add().graphics.drawPdfTemplate(pg.createTemplate(), Offset.zero);
    doc.dispose();
  }
  final bytes = Uint8List.fromList(await saida.save());
  saida.dispose();
  return bytes;
}
