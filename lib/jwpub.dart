/// Leitura da apostila "Nossa Vida e Ministério Cristão" no formato .jwpub.
///
/// O .jwpub é um zip com outro zip (`contents`) que contém um banco SQLite.
/// O texto de cada semana fica na tabela Document, criptografado com AES-128-CBC
/// (chave derivada do código da publicação) e compactado com zlib.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';
import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'whatsapp.dart' show decodificarHtml;

class JwpubErro implements Exception {
  final String msg;
  JwpubErro(this.msg);
  @override
  String toString() => msg;
}

const _xor = '11cbb5587e32846d4c26790c633da289f66fe5842a3a585ce1bc3a294af5ada7';

Uint8List _hex(String s) =>
    Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

/// Abre o .jwpub, descobre a chave de decifragem e entrega o banco da publicação a [fn].
Future<T> _comPublicacao<T>(
  Uint8List bytes,
  Future<T> Function(Database db, Uint8List chave, Uint8List iv, Map<String, Object?> pub) fn,
) async {
  final Archive externo;
  try {
    externo = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw JwpubErro('O arquivo não é um .jwpub válido.');
  }
  final contents = externo.findFile('contents')?.readBytes();
  if (contents == null) throw JwpubErro('O arquivo não é um .jwpub válido.');
  final interno = ZipDecoder().decodeBytes(contents);
  final arqDb = interno.files.where((f) => f.name.endsWith('.db')).firstOrNull;
  if (arqDb == null) throw JwpubErro('Banco da publicação não encontrado no .jwpub.');

  final tmp = await Directory.systemTemp.createTemp('jwpub');
  final caminho = p.join(tmp.path, 'pub.db');
  await File(caminho).writeAsBytes(arqDb.readBytes()!);
  final db = await databaseFactory.openDatabase(caminho, options: OpenDatabaseOptions(readOnly: true));
  try {
    final pub = (await db.rawQuery('SELECT MepsLanguageIndex AS l, Symbol AS s, Year AS y, IssueTagNumber AS i, '
            'Title AS t, ShortTitle AS st FROM Publication'))
        .first;
    final issue = '${pub['i'] ?? 0}';
    final cartao = '${pub['l']}_${pub['s']}_${pub['y']}${issue != '0' ? '_$issue' : ''}';
    final h = sha256.convert(utf8.encode(cartao)).bytes;
    final x = _hex(_xor);
    final k = Uint8List.fromList([for (var i = 0; i < 32; i++) h[i] ^ x[i]]);
    return await fn(db, k.sublist(0, 16), k.sublist(16), pub);
  } finally {
    await db.close();
    await tmp.delete(recursive: true);
  }
}

/// Lê a apostila "Vida e Ministério" e devolve as semanas com suas partes.
Future<List<SemanaNova>> lerJwpub(Uint8List bytes) => _comPublicacao(bytes, (db, chave, iv, pub) async {
      if (!(pub['s'] as String).startsWith('mwb')) {
        throw JwpubErro('Este .jwpub não é a apostila Vida e Ministério (${pub['s']}).');
      }
      final docs = await db.rawQuery('SELECT d.DocumentId AS id, d.Title AS titulo, d.Content AS conteudo, '
          'MIN(t.FirstDateOffset) AS data FROM Document d JOIN DatedText t ON t.DocumentId = d.DocumentId '
          'GROUP BY d.DocumentId ORDER BY data');
      final semanas = <SemanaNova>[];
      for (final d in docs) {
        final html = _decifrar(d['conteudo'] as Uint8List, chave, iv);
        final partes = extrairPartes(html);
        if (partes.isEmpty) continue;
        final ymd = '${d['data']}';
        semanas.add(SemanaNova(
          DateTime(int.parse(ymd.substring(0, 4)), int.parse(ymd.substring(4, 6)), int.parse(ymd.substring(6, 8))),
          d['titulo'] as String,
          partes,
        ));
      }
      return semanas;
    });

/// Publicação lida de forma genérica (título e todos os documentos, em texto).
class Publicacao {
  final String titulo;
  final List<DocTexto> docs;
  Publicacao(this.titulo, this.docs);
}

/// Lê qualquer .jwpub (por exemplo S-38 ou S-89) como uma lista de documentos de texto.
Future<Publicacao> lerPublicacao(Uint8List bytes) => _comPublicacao(bytes, (db, chave, iv, pub) async {
      final docs = await db.rawQuery(
          'SELECT DocumentId AS id, Title AS titulo, TocTitle AS toc, Content AS conteudo FROM Document ORDER BY DocumentId');
      final resultado = <DocTexto>[];
      for (final d in docs) {
        final conteudo = d['conteudo'];
        if (conteudo is! Uint8List || conteudo.isEmpty) continue;
        final blocos = extrairBlocos(_decifrar(conteudo, chave, iv));
        if (blocos.isEmpty) continue;
        final toc = (d['toc'] as String?)?.trim() ?? '';
        final titulo = toc.isNotEmpty ? toc : ((d['titulo'] as String?)?.trim() ?? '');
        resultado.addAll(_dividirPorTitulos(titulo.isEmpty ? blocos.first.texto : titulo, blocos));
      }
      if (resultado.isEmpty) throw JwpubErro('Nenhum texto encontrado nesta publicação.');
      return Publicacao((pub['t'] as String?) ?? (pub['st'] as String?) ?? (pub['s'] as String), resultado);
    });

/// "COMENTÁRIOS INICIAIS" -> "Comentários iniciais".
String _titulo(String t) =>
    t == t.toUpperCase() && t.length > 1 ? t[0] + t.substring(1).toLowerCase() : t;

/// Publicações com um único documento longo (como o S-38) são divididas em uma seção por título.
/// O índice (entradas terminadas em número de página) é descartado.
List<DocTexto> _dividirPorTitulos(String titulo, List<BlocoTexto> blocos) {
  if (blocos.where((b) => b.tipo == 'h').length < 5) return [DocTexto(titulo, blocos)];
  // O índice traz os títulos com a grafia certa ("Tesouros da Palavra de Deus"); os cabeçalhos vêm em maiúsculas.
  final grafia = <String, String>{};
  for (final b in blocos) {
    final m = RegExp(r'^(.+?)\s\d+(-\d+)?$').firstMatch(b.texto);
    if (m != null) grafia[m[1]!.toLowerCase()] = m[1]!;
  }
  final secoes = <DocTexto>[];
  String? atual;
  var corpo = <BlocoTexto>[];
  void fechar() {
    if (atual == null) return;
    var c = corpo;
    var t = atual;
    if (t.toLowerCase() == 'índice') {
      c = c.where((b) => !RegExp(r'\s\d+(-\d+)?$').hasMatch(b.texto)).toList();
      t = 'Introdução';
    }
    if (c.isNotEmpty) secoes.add(DocTexto(t, [BlocoTexto('h', t), ...c]));
  }

  for (final b in blocos) {
    if (b.tipo == 'h') {
      fechar();
      atual = grafia[b.texto.toLowerCase()] ?? _titulo(b.texto);
      corpo = [];
    } else {
      corpo.add(b);
    }
  }
  fechar();
  return secoes.isEmpty ? [DocTexto(titulo, blocos)] : secoes;
}

/// Converte o HTML de um documento em blocos de texto (títulos, parágrafos e itens de lista).
List<BlocoTexto> extrairBlocos(String html) {
  final blocos = <BlocoTexto>[];
  for (final m in RegExp(r'<(h[1-6]|p|li)\b[^>]*>(.*?)</\1>', dotAll: true).allMatches(html)) {
    final tag = m[1]!;
    final interno = m[2]!;
    if (tag == 'li' && interno.contains(RegExp(r'<(p|li|h[1-6])\b'))) {
      blocos.addAll(extrairBlocos(interno));
      continue;
    }
    final t = _texto(interno);
    if (t.isEmpty) continue;
    blocos.add(BlocoTexto(tag.startsWith('h') ? 'h' : tag, t));
  }
  return blocos;
}

String _decifrar(Uint8List dados, Uint8List chave, Uint8List iv) {
  final aes = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
    ..init(false, PaddedBlockCipherParameters(ParametersWithIV(KeyParameter(chave), iv), null));
  return utf8.decode(zlib.decode(aes.process(dados)), allowMalformed: true);
}

String _texto(String html) => decodificarHtml(html.replaceAll(RegExp(r'<[^>]+>'), ' '))
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'\(\s+'), '(')
    .replaceAllMapped(RegExp(r'\s+([).,;:!?])'), (m) => m[1]!)
    .trim();

/// Extrai as partes numeradas (1. a 8.) do HTML de uma semana.
List<ParteNova> extrairPartes(String html) {
  final partes = <ParteNova>[];
  var secao = 'tesouros';
  final cabecalhos = RegExp(r'<(h2|h3)\b[^>]*>(.*?)</\1>', dotAll: true).allMatches(html).toList();
  for (var i = 0; i < cabecalhos.length; i++) {
    final m = cabecalhos[i];
    final texto = _texto(m[2]!);
    if (m[1] == 'h2') {
      final t = texto.toUpperCase();
      if (t.contains('TESOUROS')) secao = 'tesouros';
      if (t.contains('MINISTÉRIO')) secao = 'ministerio';
      if (t.contains('VIDA CRISTÃ')) secao = 'vida_crista';
      continue;
    }
    final num = RegExp(r'^(\d+)\.\s*(.+)$').firstMatch(texto);
    if (num == null) continue;
    final fim = i + 1 < cabecalhos.length ? cabecalhos[i + 1].start : html.length;
    var descricao = _texto(html.substring(m.end, fim));
    int? minutos;
    final min = RegExp(r'^\((\d+)\s*min\)\s*').firstMatch(descricao);
    if (min != null) {
      minutos = int.parse(min[1]!);
      descricao = descricao.substring(min.end);
    }
    final numero = int.parse(num[1]!);
    final titulo = num[2]!.trim();
    partes.add(ParteNova(numero, tipoDaParte(numero, secao, titulo), titulo, minutos,
        descricao.isEmpty ? null : descricao));
  }
  // O Estudo bíblico de congregação é sempre a última parte, qualquer que seja o número.
  if (partes.isNotEmpty && partes.last.tipo != 'estudo_congregacao' && partes.last.minutos == 30) {
    final u = partes.removeLast();
    partes.add(ParteNova(u.numero, 'estudo_congregacao', u.titulo, u.minutos, u.descricao));
  }
  return partes;
}

String tipoDaParte(int numero, String secao, String titulo) {
  final t = titulo.toLowerCase();
  if (t.contains('o que você diria')) return 'o_que_diria';
  if (secao == 'tesouros') {
    if (t.contains('joias')) return 'joias';
    if (t.contains('leitura da bíblia')) return 'leitura';
    return 'tesouros';
  }
  if (secao == 'ministerio') {
    if (t.startsWith('iniciando conversas')) return 'iniciando';
    if (t.startsWith('cultivando o interesse')) return 'cultivando';
    if (t.startsWith('fazendo discípulos')) return 'discipulos';
    if (t.startsWith('explicando suas crenças')) return 'crencas';
    if (t == 'discurso') return 'discurso';
    return 'ministerio';
  }
  if (t.contains('estudo bíblico de congregação')) return 'estudo_congregacao';
  if (t.contains('necessidades locais')) return 'necessidades';
  return 'vida_crista';
}
