// Capturas de tela para revisar o visual: flutter test test_visual --update-goldens
// As imagens ficam em test_visual/capturas/ (fora dos testes normais).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/diretrizes.dart';
import 'package:vida_ministerio/main.dart';
import 'package:vida_ministerio/novidades.dart';

Future<void> _fontes() async {
  Future<void> f(String familia, List<Future<ByteData>> arquivos) async {
    final l = FontLoader(familia);
    for (final a in arquivos) {
      l.addFont(a);
    }
    await l.load();
  }

  final flutter = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final mat = '$flutter/bin/cache/artifacts/material_fonts';
  ByteData ler(String p) => ByteData.sublistView(File(p).readAsBytesSync());
  await f('Inter', [for (final w in [400, 500, 600, 700]) rootBundle.load('assets/fonts/Inter-$w.ttf')]);
  await f('Roboto', [for (final n in ['Regular', 'Medium', 'Bold']) Future.value(ler('$mat/Roboto-$n.ttf'))]);
  await f('MaterialIcons', [Future.value(ler('$mat/MaterialIcons-Regular.otf'))]);
}

void main() {
  final tema = Platform.environment['TEMA'] ?? 'light';
  testWidgets('capturas ($tema)', (tester) async {
    tester.view.physicalSize = const Size(1333, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await _fontes();
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await initializeDateFormatting('pt_BR');
      await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
      await Db.init();
      await Db.setConfig('versao_vista', versaoApp);
      await Db.setTema(TemaApp.values.byName(tema));
      for (final (nome, grupo) in [
        ('Carlos Mendes', 'anciao'), ('Pedro Alves', 'anciao'), ('André Souza', 'anciao'), ('Marcos Vieira', 'servo'),
        ('Rui Costa', 'servo'), ('João Lima', 'irmao'), ('Lucas Melo', 'irmao'), ('Ana Souza', 'irma'),
        ('Bia Rocha', 'irma'), ('Carla Nunes', 'irma'), ('Silvana Rodrigues', 'irma'), ('Vanessa da Costa', 'irma'),
      ]) {
        await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo)..['experiente'] = 1);
      }
      for (final d in [DateTime(2026, 11, 30), DateTime(2026, 12, 7), DateTime(2026, 12, 14)]) {
        final s = await Db.novaSemana(d);
        if (d.day != 14) await designarSemana(s);
        if (d.day == 7) {
          final ini = (await Db.partes(s)).firstWhere((p) => p['tipo'] == 'iniciando');
          final des = (await Db.designacoesDaSemana(s)).firstWhere((x) => x['parte_id'] == ini['id']);
          await registrarRecusa(s, des, 'ajudante');
        }
      }
    });

    Future<void> assentar() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> foto(String nome) async {
      await assentar();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('capturas/${tema}_$nome.png'));
    }

    await tester.pumpWidget(const App());
    await tester.pump(const Duration(seconds: 2));
    await assentar();
    await foto('1_estudantes');
    await tester.ensureVisible(find.text('Listas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Listas'));
    await foto('1b_listas');
    for (final (i, aba) in [(1, 'Semanas'), (2, 'Estatísticas'), (4, 'Configurações')]) {
      await tester.tap(find.text(aba).last);
      await foto('${i + 1}_${aba.toLowerCase()}');
    }
    await tester.tap(find.text('Semanas').last);
    await assentar();
    await tester.tap(find.textContaining('7').first, warnIfMissed: false);
    await foto('6_semana');
    await tester.tap(find.text('Configurações').last);
    await assentar();
    await tester.tap(find.byIcon(Icons.new_releases_outlined).first, warnIfMissed: false);
    await foto('7_dialogo');
  });
}
