import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vida_ministerio/lista_txt.dart';

void main() {
  test('lê um nome por linha, ignorando numeração, marcadores, vazios e repetidos', () {
    const txt = '﻿# Estudantes\n1. João Silva\n2) Maria  Souza\n\n- Ana Paula\n• Pedro\r\nmaria souza\n   \n3\n';
    final nomes = extrairNomesDaLista(textoDaLista(Uint8List.fromList(utf8.encode(txt)))).map((n) => n.nome);
    expect(nomes, ['Ana Paula', 'João Silva', 'Maria Souza', 'Pedro']);
  });

  test('aceita arquivo ANSI (Latin-1)', () {
    final nomes = extrairNomesDaLista(textoDaLista(Uint8List.fromList(latin1.encode('José Conceição\n'))));
    expect(nomes.single.nome, 'José Conceição');
  });

  test('aceita UTF-16 com BOM', () {
    final s = 'Ângela\nBeto';
    final b = <int>[0xff, 0xfe];
    for (final u in s.codeUnits) {
      b..add(u & 0xff)..add(u >> 8);
    }
    expect(extrairNomesDaLista(textoDaLista(Uint8List.fromList(b))).map((n) => n.nome), ['Ângela', 'Beto']);
  });
}
