import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/screens/estatisticas.dart';

void main() {
  for (final largura in [1340.0, 600.0]) {
    testWidgets('ranking de oração na tela de Estatísticas ($largura px)', (tester) async {
      tester.view.physicalSize = Size(largura, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> esperar() async {
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await tester.pumpAndSettle();
        }
      }

      await tester.runAsync(() async {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        await initializeDateFormatting('pt_BR');
        await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
        await Db.init();
        final hoje = fmtIso.format(DateTime.now());
        await Db.db.insert('semanas', {'data': hoje, 'presidente': 'Carlos', 'oracao_inicial': 'Paulo', 'oracao_final': 'Paulo'});
        await Db.db.insert('semanas', {'data': '2015-01-05', 'oracao_inicial': 'André'});
        await Db.salvarEstudante(comGrupo({'nome': 'Paulo', 'ativo': 1}, 'servo'));
        await Db.salvarEstudante(comGrupo({'nome': 'Rui', 'ativo': 1}, 'servo'));
        await Db.salvarEstudante(comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma'));
      });
      await tester.pumpWidget(const MaterialApp(home: EstatisticasPage()));
      await esperar();

      expect(find.text('Ranking · Oração'), findsOneWidget);
      expect(find.text('Paulo  (2)', findRichText: true), findsOneWidget);
      expect(find.text('André  (1)', findRichText: true), findsNothing); // fora dos 6 meses
      // Apto para oração e sem nenhuma no período: no fim, com (0) em vermelho. Irmã não ora.
      final rui = tester.widget<Text>(find.text('Rui  (0)'));
      expect(rui.style?.color, Theme.of(tester.element(find.text('Rui  (0)'))).colorScheme.error);
      expect(find.text('Paulo  (0)'), findsNothing);
      expect(find.textContaining('Ana'), findsNothing);

      await tester.tap(find.text('Tudo'));
      await esperar();
      expect(find.text('André  (1)', findRichText: true), findsOneWidget);

      if (largura > 900) {
        await tester.tap(find.text('Presidente'));
        await esperar();
        expect(find.text('Carlos  (1)', findRichText: true), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
