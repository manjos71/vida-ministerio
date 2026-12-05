/// Lê uma lista simples de estudantes em texto (.txt): um nome por linha.
///
/// Aceita numeração ou marcadores no começo da linha ("1.", "2)", "-", "*", "•"),
/// ignora linhas vazias e linhas de comentário iniciadas por "#".
library;

import 'dart:convert';
import 'dart:typed_data';

import 'whatsapp.dart' show NomeExtraido;

final _marcador = RegExp(r'^\s*(?:\d{1,4}\s*[.)\-–:]?\s+|[-*•–·]\s*)');
final _espacos = RegExp(r'\s+');
final _invisiveis = RegExp(r'[\u{200B}-\u{200F}\u{202A}-\u{202E}\u{2066}-\u{2069}\u{FEFF}]', unicode: true);

/// Converte os bytes do arquivo em texto, detectando UTF-8, UTF-16 (com BOM) ou
/// ANSI/Latin-1 (Bloco de Notas antigo do Windows).
String textoDaLista(Uint8List bytes) {
  if (bytes.length >= 2) {
    final le = bytes[0] == 0xff && bytes[1] == 0xfe;
    final be = bytes[0] == 0xfe && bytes[1] == 0xff;
    if (le || be) {
      final unidades = <int>[];
      for (var i = 2; i + 1 < bytes.length; i += 2) {
        unidades.add(le ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1]);
      }
      return String.fromCharCodes(unidades);
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Extrai os nomes, sem repetição (ignora maiúsculas/minúsculas), em ordem alfabética.
List<NomeExtraido> extrairNomesDaLista(String texto) {
  final achados = <String, NomeExtraido>{};
  for (var linha in const LineSplitter().convert(texto)) {
    linha = linha.replaceAll(_invisiveis, '').trim();
    if (linha.isEmpty || linha.startsWith('#')) continue;
    final nome = linha.replaceFirst(_marcador, '').replaceAll(_espacos, ' ').trim();
    if (nome.length < 2 || nome.length > 60) continue;
    if (!RegExp(r'\p{L}', unicode: true).hasMatch(nome)) continue;
    achados.putIfAbsent(nome.toLowerCase(), () => NomeExtraido(nome, provavel: true));
  }
  return achados.values.toList()..sort((a, b) => chaveOrdem(a.nome).compareTo(chaveOrdem(b.nome)));
}

const _comAcento = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
const _semAcento = 'aaaaaeeeeiiiiooooouuuucn';

/// Chave de ordenação sem acentos, para "Ângela" ficar antes de "Beto".
String chaveOrdem(String s) {
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = _comAcento.indexOf(c);
    b.write(i < 0 ? c : _semAcento[i]);
  }
  return b.toString();
}
