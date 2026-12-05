import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/s89.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('gera o S-89 só com partes de estudante, dentro do intervalo, e o PDF', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('pt_BR');
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();

    final s1 = await Db.novaSemana(DateTime(2026, 11, 16));
    final s2 = await Db.novaSemana(DateTime(2026, 11, 23));
    final s3 = await Db.novaSemana(DateTime(2026, 12, 7));
    for (final (sem, nome, ajud) in [(s1, 'Ana', 'Bia'), (s2, 'Carla', null), (s3, 'Dora', null)]) {
      final ps = await Db.partes(sem);
      final ini = ps.firstWhere((p) => p['tipo'] == 'iniciando');
      final joias = ps.firstWhere((p) => p['tipo'] == 'joias');
      await Db.salvarDesignacao({'parte_id': ini['id'], 'sala': 'A', 'estudante': nome, 'ajudante': ajud});
      await Db.salvarDesignacao({'parte_id': joias['id'], 'sala': 'A', 'estudante': 'Ancião $nome'});
    }

    final lista = await Db.designacoesFormulario('2026-11-16', '2026-11-30');
    expect(lista.map((d) => d['estudante']), ['Ana', 'Carla']); // sem Joias e fora do intervalo

    final modelo = File('S-89_s-Mlt_T.pdf');
    if (modelo.existsSync()) {
      final pdf = modelo.readAsBytesSync();
      validarModeloS89(pdf);
      // 5 designações = 2 páginas de 4 formulários.
      final bytes = await preencherS89(pdf, [...lista, ...lista, ...lista].take(5).toList(), diaReuniao: 3);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length, 2);
      await salvarModeloS89(pdf, 'S-89.pdf');
      expect((await modeloS89Salvo())!.length, pdf.length);
    }
    // PDF que não é o S-89 é recusado.
    expect(() => validarModeloS89(utf8.encode('não sou pdf')), throwsA(isA<Object>()));
  });
}
