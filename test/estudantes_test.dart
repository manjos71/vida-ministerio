import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/screens/estudantes.dart';

void main() {
  testWidgets('clique longo abre o balão de opções e liga o Estudo bíblico de congregação', (tester) async {
    tester.view.physicalSize = const Size(1340, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      await Db.salvarEstudante(comGrupo({'nome': 'Carlos Lima', 'ativo': 1}, 'anciao'));
    });
    await tester.pumpWidget(const MaterialApp(home: EstudantesPage()));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pump();

    await tester.longPress(find.text('Carlos Lima'));
    await tester.pumpAndSettle();

    final balao = find.text('Estudo bíblico de congregação');
    expect(balao, findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    // O balão sai do nome: começa logo abaixo dele.
    final nome = tester.getRect(find.text('Carlos Lima').first);
    final menu = tester.getRect(find.byType(SwitchListTile).first);
    expect(menu.top, greaterThan(nome.top));

    // Novo ancião vem com a opção ligada; desligar salva no banco.
    final chave = find.widgetWithText(SwitchListTile, 'Estudo bíblico de congregação');
    expect(tester.widget<SwitchListTile>(chave).value, true);
    await tester.tap(chave);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(chave).value, false);
    final salvo = await tester.runAsync(() async => (await Db.estudantes()).single);
    expect(salvo!['estudo_congregacao'], 0);
    expect(tipoDe('estudo_congregacao').pode(salvo), false);
    expect(tester.takeException(), isNull);

    // Família pelo balão: digita uma nova e salva.
    final familia = find.widgetWithText(ListTile, 'Família');
    await tester.scrollUntilVisible(familia, 100, scrollable: find.byType(Scrollable).last);
    await tester.tap(familia);
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(find.text('Família de Carlos Lima'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Lima');
    await tester.tap(find.text('Salvar'));
    for (var i = 0; i < 3; i++) {
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    }
    expect(find.text('Lima'), findsWidgets); // aparece no balão
    final comFamilia = await tester.runAsync(() async => (await Db.estudantes()).single);
    expect(comFamilia!['familia'], 'Lima');
    expect(await tester.runAsync(Db.familias), ['Lima']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aba Famílias: cria a família e arrasta o estudante para dentro', (tester) async {
    tester.view.physicalSize = const Size(1340, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> esperar() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
        await tester.pumpAndSettle();
      }
    }

    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      await Db.excluirTodosEstudantes();
      await Db.salvarEstudante(comGrupo({'nome': 'Ana Souza', 'ativo': 1}, 'irma'));
      await Db.salvarEstudante(comGrupo({'nome': 'Paulo Souza', 'ativo': 1}, 'irmao'));
    });
    await tester.pumpWidget(const MaterialApp(home: EstudantesPage()));
    await esperar();

    await tester.ensureVisible(find.textContaining('Famílias'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Famílias'));
    await esperar();
    expect(find.text('Sem família'), findsOneWidget);

    await tester.tap(find.text('Nova família'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Souza');
    await tester.tap(find.text('Salvar'));
    await esperar();
    expect(find.text('Arraste os estudantes para cá'), findsOneWidget);

    for (final nome in ['Ana Souza', 'Paulo Souza']) {
      final g = await tester.startGesture(tester.getCenter(find.text(nome)));
      await tester.pump(const Duration(milliseconds: 400));
      await g.moveTo(tester.getCenter(find.text('Souza')));
      await tester.pump();
      await g.moveTo(tester.getCenter(find.text('Souza')) + const Offset(0, 20));
      await tester.pump();
      await g.up();
      await esperar();
    }

    final todos = await tester.runAsync(Db.estudantes);
    expect(todos!.map((e) => e['familia']), everyElement('Souza'));
    expect(mesmaFamilia(todos[0], todos[1]), true);
    expect(find.text('Todos já têm família'), findsOneWidget);
    expect(find.byType(InputChip), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ficha da irmã: gráfico com quantas vezes fez cada parte', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late int id;
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      await initializeDateFormatting('pt_BR');
      id = await Db.salvarEstudante(comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma'));
      await Db.salvarEstudante(comGrupo({'nome': 'Bia', 'ativo': 1}, 'irma'));
      for (final (data, tipo, est, aj) in [
        ('2026-09-07', 'iniciando', 'Ana', 'Bia'),
        ('2026-10-05', 'iniciando', 'Ana', 'Bia'),
        ('2026-10-12', 'primeira_visita', 'Ana', null), // tipo antigo = Iniciando conversas
        ('2026-11-02', 'cultivando', 'Ana', 'Bia'),
        ('2026-11-16', 'discipulos', 'Bia', 'Ana'),
      ]) {
        final s = await Db.db.insert('semanas', {'data': data});
        final p = await Db.db.insert('partes', {'semana_id': s, 'tipo': tipo});
        await Db.db.insert('designacoes', {'parte_id': p, 'sala': 'A', 'estudante': est, 'ajudante': aj});
      }
    });
    await tester.pumpWidget(MaterialApp(home: EstudanteDetalhe(estudanteId: id, onAlterado: () async {})));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();

    final grafico = find.byType(GraficoPartes);
    await tester.scrollUntilVisible(grafico, 200, scrollable: find.byType(Scrollable).first);
    final colunas = {for (final c in tester.widget<GraficoPartes>(grafico).colunas) c.$1: c.$2};
    expect(colunas, {
      'Iniciando conversas': 3,
      'Cultivando o interesse': 1,
      'Fazendo discípulos': 0,
      'Explicando suas crenças': 0,
      'Ajudante': 1,
    });
    expect(find.descendant(of: grafico, matching: find.text('3')), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('GOLDEN')) {
      await expectLater(grafico, matchesGoldenFile('/tmp/claude-1000/s/935415410574/scratchpad/grafico.png'));
    }
  });
}
