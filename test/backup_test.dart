import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/backup.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/diretrizes.dart';

Future<void> bancoNovo() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
  await Db.init();
}

void main() {
  test('backup e restauração devolvem os dados como estavam', () async {
    await bancoNovo();
    await Db.salvarEstudante(comGrupo({'nome': 'Ana', 'ativo': 1, 'familia': 'Souza'}, 'irma'));
    await Db.salvarEstudante(comGrupo({'nome': 'Carlos', 'ativo': 1}, 'anciao'));
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await Db.salvarFuncaoSemana(semana, 'presidente', 'Carlos');
    await Db.setSalaB(true);
    final texto = await gerarBackup();

    await Db.db.delete('estudantes');
    await Db.salvarFuncaoSemana(semana, 'presidente', null);
    await Db.setSalaB(false);
    await Db.salvarEstudante(comGrupo({'nome': 'Intruso', 'ativo': 1}, 'irmao'));

    final b = lerBackup(texto);
    expect(b.linhas('estudantes'), 2);
    await restaurarBackup(b);
    expect([for (final e in await Db.estudantes()) e['nome']]..sort(), ['Ana', 'Carlos']);
    expect((await Db.estudantes()).firstWhere((e) => e['nome'] == 'Ana')['familia'], 'Souza');
    expect((await Db.semana(semana))!['presidente'], 'Carlos');
    expect(Db.salaB.value, true);

    expect(() => lerBackup('{"x": 1}'), throwsA(isA<BackupErro>()));
    expect(() => lerBackup('não é json'), throwsA(isA<BackupErro>()));
    final futuro = lerBackup(texto.replaceFirst(RegExp(r'"versao":\d+'), '"versao":999'));
    expect(() => restaurarBackup(futuro), throwsA(isA<BackupErro>()));
  });

  test('limpar a semana tira todos os nomes e desfazer devolve', () async {
    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Ana', 'irma'), ('Bia', 'irma')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await designarSemana(semana);
    final antes = await Db.designacoesDaSemana(semana);
    final presidente = (await Db.semana(semana))!['presidente'];
    expect(antes, isNotEmpty);

    final (n, desfazer) = await limparSemana(semana);
    expect(n, greaterThan(0));
    expect(await Db.designacoesDaSemana(semana), isEmpty);
    expect((await Db.semana(semana))!['presidente'], isNull);
    expect(await Db.partes(semana), isNotEmpty);

    await desfazer();
    expect((await Db.designacoesDaSemana(semana)).length, antes.length);
    expect((await Db.semana(semana))!['presidente'], presidente);
  });

  test('ficando para trás: todos do grupo já tiveram parte depois dela e alguém repetiu', () {
    final est = [
      for (final n in ['Marcos', 'Elias', 'Rodolfo', 'Paulo']) comGrupo({'nome': n, 'ativo': 1}, 'irmao'),
      comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma'),
    ];
    const ev = Evento.new;
    final h = {
      'Marcos': [ev('2026-01-05', 'leitura'), ev('2026-03-02', 'leitura')],
      'Elias': [ev('2026-01-12', 'leitura')],
      'Rodolfo': [ev('2026-01-19', 'iniciando')],
      'Paulo': [ev('2025-12-01', 'leitura'), ev('2026-02-02', 'oracao')],
    };
    final r = esquecidos(est, h);
    expect(r.map((e) => e.nome), ['Paulo']);
    expect(r.single.ultima, '2025-12-01');
    expect(r.single.repetiram, ['Marcos']);

    // Ninguém repetiu ainda: é só a vez dele, não há aviso.
    h['Marcos']!.removeLast();
    expect(esquecidos(est, h), isEmpty);
  });
}
