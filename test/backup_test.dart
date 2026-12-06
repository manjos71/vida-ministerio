import 'dart:convert';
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

  test('backup da versão 2.6.0 (banco v11) restaura na versão nova com as atribuições convertidas', () async {
    await bancoNovo();
    // Monta um backup como a 2.6.0 gravava: sem as colunas e regras da v12, com "Qualificado".
    final atual = jsonDecode(await gerarBackup()) as Map<String, dynamic>;
    final novas = {'discurso_tesouros', 'joias', 'o_que_diria', 'iniciando', 'discipulos', 'vida_crista'};
    Map<String, Object?> estudante(String nome, String grupo, int qualificado, {int presidente = 0}) => {
          for (final e in comGrupo({'nome': nome, 'ativo': 1}, grupo).entries)
            if (!novas.contains(e.key)) e.key: e.value,
          'sexo': grupo == 'irma' ? 'F' : 'M',
          'qualificado': qualificado,
          'presidente': presidente,
        };
    final tabelas = atual['tabelas'] as Map<String, dynamic>;
    tabelas['estudantes'] = [
      estudante('Carlos', 'anciao', 1, presidente: 1),
      estudante('Pedro', 'anciao', 0, presidente: 1),
      estudante('Marcos', 'servo', 0),
      estudante('Ana', 'irma', 0),
    ];
    tabelas['diretrizes'] = [
      for (final d in tabelas['diretrizes'] as List)
        if (!regrasDiretriz.contains((d as Map)['tipo'])) d,
    ];
    final antigo = jsonEncode({...atual, 'versao': 11, 'versao_app': '2.6.0'});

    await restaurarBackup(lerBackup(antigo));
    final e = {for (final x in await Db.estudantes()) x['nome']: x};
    String campos(String n) => [for (final c in novas) '$c=${e[n]![c]}'].join(' ');
    // Qualificado → Discurso em Tesouros; Joias para todo ancião/servo; "O que você diria?" para
    // qualificado ou presidente; Iniciando e Discípulos ligados para todos.
    expect(campos('Carlos'), 'discurso_tesouros=1 joias=1 o_que_diria=1 iniciando=1 discipulos=1 vida_crista=1');
    expect(campos('Pedro'), 'discurso_tesouros=0 joias=1 o_que_diria=1 iniciando=1 discipulos=1 vida_crista=1');
    expect(campos('Marcos'), 'discurso_tesouros=0 joias=1 o_que_diria=0 iniciando=1 discipulos=1 vida_crista=1');
    expect(campos('Ana'), 'discurso_tesouros=0 joias=0 o_que_diria=0 iniciando=1 discipulos=1 vida_crista=0');
    expect(tipoDe('vida_crista').pode(e['Marcos']!), true);
    expect(tipoDe('tesouros').pode(e['Carlos']!), true);
    expect(tipoDe('joias').pode(e['Marcos']!), true);
    expect(tipoDe('iniciando').pode(e['Ana']!), true);
    // As três regras novas entram junto.
    expect((await carregarDiretrizes()).where((d) => regrasDiretriz.contains(d.tipo)).length, 4);

    // E a designação automática funciona com os dados restaurados.
    final semana = await Db.novaSemana(DateTime(2026, 12, 14));
    final r = await designarSemana(semana);
    expect(r.preenchidas, greaterThan(0));
  });

  test('backup da versão 2.7.0 (banco v12) restaura com "Partes em Nossa vida cristã" ligada', () async {
    await bancoNovo();
    await Db.salvarEstudante(comGrupo({'nome': 'Carlos', 'ativo': 1}, 'anciao'));
    await Db.salvarEstudante(comGrupo({'nome': 'Marcos', 'ativo': 1}, 'servo'));
    await Db.salvarEstudante(comGrupo({'nome': 'João', 'ativo': 1}, 'irmao'));
    final atual = jsonDecode(await gerarBackup()) as Map<String, dynamic>;
    final tabelas = atual['tabelas'] as Map<String, dynamic>;
    tabelas['estudantes'] = [
      for (final r in tabelas['estudantes'] as List) {...(r as Map)}..remove('vida_crista'),
    ];
    await restaurarBackup(lerBackup(jsonEncode({...atual, 'versao': 12, 'versao_app': '2.7.0'})));
    final e = {for (final x in await Db.estudantes()) x['nome']: x};
    expect((e['Carlos']!['vida_crista'], e['Marcos']!['vida_crista'], e['João']!['vida_crista']), (1, 1, 0));
    expect(tipoDe('vida_crista').pode(e['Marcos']!), true);
  });

  test('backup da 2.9.0 (banco v13) restaura com a regra "Ajudante só nas partes que faz" ligada', () async {
    await bancoNovo();
    final atual = jsonDecode(await gerarBackup()) as Map<String, dynamic>;
    final tabelas = atual['tabelas'] as Map<String, dynamic>;
    tabelas['diretrizes'] = [
      for (final r in tabelas['diretrizes'] as List) if ((r as Map)['tipo'] != 'ajudante_na_parte') r,
    ];
    await restaurarBackup(lerBackup(jsonEncode({...atual, 'versao': 13, 'versao_app': '2.9.0'})));
    expect(await ajudanteSoNaParte(), true);
    expect((await carregarDiretrizes()).where((d) => d.tipo == 'ajudante_na_parte').length, 1);
  });

  test('limpar a semana tira todos os nomes; a foto da semana desfaz passo a passo', () async {
    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Ana', 'irma'), ('Bia', 'irma')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    final vazia = await RetratoSemana.tirar(semana);
    await designarSemana(semana);
    final antes = await Db.designacoesDaSemana(semana);
    final presidente = (await Db.semana(semana))!['presidente'];
    expect(antes, isNotEmpty);

    final designada = await RetratoSemana.tirar(semana);
    final n = await limparSemana(semana);
    expect(n, greaterThan(0));
    expect(await Db.designacoesDaSemana(semana), isEmpty);
    expect((await Db.semana(semana))!['presidente'], isNull);
    expect(await Db.partes(semana), isNotEmpty);

    // Desfazer o limpar: volta tudo; desfazer de novo: volta à semana vazia.
    await designada.restaurar();
    expect((await Db.designacoesDaSemana(semana)).map((d) => (d['estudante'], d['ajudante'])),
        antes.map((d) => (d['estudante'], d['ajudante'])));
    expect((await Db.semana(semana))!['presidente'], presidente);
    await vazia.restaurar();
    expect(await Db.designacoesDaSemana(semana), isEmpty);
    expect((await Db.semana(semana))!['presidente'], isNull);

    // Parte excluída depois da foto não volta (nem a designação dela).
    await designarSemana(semana);
    final foto = await RetratoSemana.tirar(semana);
    final primeira = (await Db.partes(semana)).first['id'] as int;
    await Db.excluirParte(primeira);
    await foto.restaurar();
    expect((await Db.designacoesDaSemana(semana)).where((d) => d['parte_id'] == primeira), isEmpty);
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
