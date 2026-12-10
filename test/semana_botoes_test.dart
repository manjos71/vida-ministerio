import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/screens/designacao_form.dart';
import 'package:vida_ministerio/screens/semanas.dart';

void main() {
  test('próximo da lista: mesma ordem da lista, pula quem está na semana e volta ao começo', () {
    final est = [for (final n in ['Ana', 'Bia', 'Clara', 'Dora']) {'nome': n}];
    final ultimas = {
      'Ana': Ultima('2026-11-02', 'iniciando', false),
      'Bia': Ultima('2026-09-07', 'iniciando', false),
      'Dora': Ultima('2026-10-05', 'iniciando', false),
    };
    // Ordem: Clara (nunca), Bia (set), Dora (out), Ana (nov).
    expect(proximoDaLista(est, ultimas, {}, null), 'Clara');
    expect(proximoDaLista(est, ultimas, {}, 'Clara'), 'Bia');
    expect(proximoDaLista(est, ultimas, {}, 'Bia'), 'Dora');
    expect(proximoDaLista(est, ultimas, {}, 'Ana'), 'Clara');
    expect(proximoDaLista(est, ultimas, {'Dora'}, 'Bia'), 'Ana');
    expect(proximoDaLista([est.first], ultimas, {}, 'Ana'), isNull);
  });

  testWidgets('semana: desfazer e salvar ficam no topo, ao lado da designação automática', (tester) async {
    tester.view.physicalSize = const Size(1340, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    late int semana;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await initializeDateFormatting('pt_BR');
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Ana', 'irma'), ('Bia', 'irma')]) {
        await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
      }
      semana = await Db.novaSemana(DateTime(2026, 12, 7));
    });

    Future<void> esperar() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    IconButton botao(IconData icone) =>
        tester.widget<IconButton>(find.ancestor(of: find.byIcon(icone), matching: find.byType(IconButton)));
    Future<int> designacoes() async => (await tester.runAsync(() => Db.designacoesDaSemana(semana)))!.length;
    // A designação automática roda no banco de verdade: espera até ela terminar (máx. ~15 s).
    Future<void> esperarDesignar() async {
      for (var i = 0; i < 50 && (await designacoes() == 0 || botao(Icons.undo).onPressed == null); i++) {
        await esperar();
      }
    }

    await tester.pumpWidget(MaterialApp(home: SemanaDetalhe(semanaId: semana, onAlterado: () async {})));
    await esperar();
    expect(botao(Icons.undo).onPressed, isNull);
    expect(botao(Icons.save_outlined).onPressed, isNull);

    // Designação automática: liga desfazer e salvar; o aviso de baixo não tem mais "Desfazer".
    await tester.tap(find.byIcon(Icons.auto_fix_high));
    await esperarDesignar();
    expect(await designacoes(), greaterThan(0));
    expect(botao(Icons.undo).onPressed, isNotNull);
    expect(botao(Icons.save_outlined).onPressed, isNotNull);
    expect(find.widgetWithText(SnackBarAction, 'Desfazer'), findsNothing);

    // Desfazer volta a semana como estava.
    await tester.tap(find.byIcon(Icons.undo));
    await esperar();
    expect(await designacoes(), 0);
    expect((await tester.runAsync(() => Db.semana(semana)))!['presidente'], isNull);
    expect(botao(Icons.undo).onPressed, isNull);

    // De novo e salvar: o histórico acaba, as designações ficam.
    await tester.tap(find.byIcon(Icons.auto_fix_high));
    await esperarDesignar();
    await tester.tap(find.byIcon(Icons.save_outlined));
    await esperar();
    expect(botao(Icons.undo).onPressed, isNull);
    expect(botao(Icons.save_outlined).onPressed, isNull);
    expect(await designacoes(), greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('formulário: "Próximo da lista" troca o estudante pelo seguinte', (tester) async {
    tester.view.physicalSize = const Size(1340, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Map<String, Object?> parte;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await initializeDateFormatting('pt_BR');
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      for (final n in ['Ana', 'Bia', 'Clara']) {
        await Db.salvarEstudante(comGrupo({'nome': n, 'ativo': 1}, 'irma'));
      }
      final semana = await Db.novaSemana(DateTime(2026, 12, 7));
      parte = (await Db.partes(semana)).firstWhere((p) => p['tipo'] == 'iniciando');
    });
    await tester.pumpWidget(MaterialApp(
      home: DesignacaoForm(semanaData: '2026-12-07', parte: parte, sala: 'A', designacao: null, nomesNaSemana: {'Bia'}),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Próximo da lista').first);
    await tester.pump();
    expect(find.text('Ana'), findsOneWidget);
    await tester.tap(find.byTooltip('Próximo da lista').first);
    await tester.pump();
    expect(find.text('Clara'), findsOneWidget); // Bia já está na semana
    expect(tester.takeException(), isNull);
  });
}
