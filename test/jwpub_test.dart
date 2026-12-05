import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/jwpub.dart';

void main() {
  final arq = File('mwb_T_202611.jwpub');
  test('lê a apostila .jwpub', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final semanas = await lerJwpub(await arq.readAsBytes());
    expect(semanas.length, 9);
    for (final s in semanas) {
      expect(s.data.weekday, DateTime.monday);
      expect(s.partes.map((p) => p.numero), [1, 2, 3, 4, 5, 6, 7, 8]);
      // ignore: avoid_print
      print('${s.data.toIso8601String().substring(0, 10)} ${s.titulo}: '
          '${s.partes.map((p) => '${p.numero}.${p.tipo}(${p.minutos})').join(' ')}');
    }
    final s3 = semanas[2];
    expect(s3.partes[2].tipo, 'leitura');
    expect(s3.partes[2].minutos, 4);
    expect(s3.partes[7].tipo, 'estudo_congregacao');
    // ignore: avoid_print
    print('${s3.partes[5].titulo} | ${s3.partes[5].descricao}');
  }, skip: arq.existsSync() ? false : 'arquivo .jwpub de exemplo ausente');

  test('importa a apostila no banco e reimporta sem apagar designações', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('pt_BR');
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final semanas = await lerJwpub(await arq.readAsBytes());
    var r = await Db.importarSemanas(semanas);
    expect(r.novas, 9);
    final s = (await Db.semanas()).firstWhere((x) => x['data'] == '2026-11-16');
    final partes = await Db.partes(s['id'] as int);
    expect(partes[2]['tema'], 'Leitura da Bíblia');
    await Db.salvarDesignacao({'parte_id': partes[2]['id'], 'sala': 'A', 'estudante': 'Fulano'});
    r = await Db.importarSemanas(semanas);
    expect((r.novas, r.atualizadas, r.mantidas), (0, 8, 1));
    expect(await Db.textoSemana(s['id'] as int), contains('*3. Leitura da Bíblia* (4 min)\n  Fulano'));
  }, skip: arq.existsSync() ? false : 'arquivo .jwpub de exemplo ausente');

  test('lê qualquer publicação como texto (base para S-38) e salva as instruções', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('pt_BR');
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final pub = await lerPublicacao(await arq.readAsBytes());
    expect(pub.docs.length, greaterThanOrEqualTo(9));
    expect(pub.docs.any((d) => d.blocos.any((b) => b.tipo == 'h')), true);
    await Db.salvarInstrucoes(pub.titulo, pub.docs);
    final lista = await Db.instrucoes();
    expect(lista.length, pub.docs.length);
    final blocos = await Db.blocosInstrucao(lista.first['id'] as int);
    expect(blocos, isNotEmpty);
    expect(await Db.config('instrucoes_titulo'), pub.titulo);
  }, skip: arq.existsSync() ? false : 'arquivo .jwpub de exemplo ausente');

  test('S-38: divide em seções por título e descarta o índice', () async {
    final s38 = File('S-38_T.jwpub');
    if (!s38.existsSync()) return;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final pub = await lerPublicacao(await s38.readAsBytes());
    final titulos = pub.docs.map((d) => d.titulo).toList();
    expect(titulos, containsAll(['Introdução', 'Comentários iniciais', 'Tesouros da Palavra de Deus', 'Nossa Vida Cristã']));
    expect(titulos, isNot(contains('Índice')));
    expect(titulos.length, greaterThan(10));
    final intro = pub.docs.firstWhere((d) => d.titulo == 'Introdução');
    expect(intro.blocos.any((b) => b.texto.startsWith('1. As instruções')), true);
    expect(intro.blocos.any((b) => b.texto.startsWith('Comentários iniciais 2')), false); // entrada de índice
  });
}
