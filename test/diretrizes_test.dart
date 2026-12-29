import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/diretrizes.dart';
import 'package:vida_ministerio/jwpub.dart' show tipoDaParte;
import 'package:vida_ministerio/screens/diretrizes.dart';

const ciclo = ['iniciando', 'ajudante', 'cultivando', 'ajudante', 'discipulos', 'ajudante'];

List<Evento> passos(List<String> chaves) => [for (var i = 0; i < chaves.length; i++) Evento('2026-0${i + 1}-01', chaves[i])];

Future<void> desligar(String tipo) async {
  for (final d in await carregarDiretrizes()) {
    if (d.tipo == tipo) await salvarDiretriz(d.copiar(ativa: false));
  }
}

Future<void> bancoNovo() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
  await Db.init();
}

void main() {
  test('ciclo: quem fez Iniciando vai para Ajudante; depois de tudo, volta ao início', () {
    expect(distanciaNoCiclo(ciclo, 'iniciando', []), 0);
    expect(distanciaNoCiclo(ciclo, 'ajudante', passos(['iniciando'])), 0);
    expect(distanciaNoCiclo(ciclo, 'cultivando', passos(['iniciando'])), 1);
    expect(distanciaNoCiclo(ciclo, 'cultivando', passos(['iniciando', 'ajudante'])), 0);
    // "Ajudante" aparece três vezes: a etapa anterior diz em qual delas a pessoa está.
    expect(distanciaNoCiclo(ciclo, 'discipulos', passos(['cultivando', 'ajudante'])), 0);
    expect(distanciaNoCiclo(ciclo, 'iniciando', passos(ciclo)), 0);
    expect(distanciaNoCiclo(ciclo, 'leitura', passos(['iniciando'])), 0); // vaga fora do ciclo: empate
  });

  test('próxima parte (aba Listas): segue o ciclo e, fora dele, as outras diretrizes', () async {
    await bancoNovo();
    final d = await carregarDiretrizes(); // as do exemplo: ciclo do ministério ligado
    final ana = comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma');
    expect(proximaParte(ana, passos(['iniciando']), d)!.chave, 'ajudante');
    expect(proximaParte(ana, passos(['iniciando', 'ajudante']), d)!.chave, 'cultivando');
    final p = proximaParte(ana, passos(['cultivando', 'ajudante']), d)!;
    expect((p.chave, p.motivo?.tipo), ('discipulos', 'ciclo'));
    // Sem a atribuição da parte da vez: "há mais tempo sem fazer essa parte" vem antes do ciclo
    // e escolhe entre as que ela nunca fez; o ciclo desempata.
    expect(proximaParte({...ana, 'revisita': 0}, passos(['iniciando', 'ajudante']), d)!.chave, 'discipulos');
    // Ancião: partes de ancião; sem nada marcado, não há próxima.
    final carlos = comGrupo({'nome': 'Carlos', 'ativo': 1}, 'anciao');
    expect(vagasDe(carlos, d), contains('tesouros'));
    final semNada = {for (final e in carlos.entries) e.key: ['ativo', 'grupo', 'nome'].contains(e.key) ? e.value : 0};
    expect(proximaParte(semNada, const [], d), isNull);
  });

  test('recusou: sai da parte, fica uma rodada do grupo sem designação automática; desfazer devolve', () async {
    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Lucas', 'irmao'), ('Rui', 'irmao')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo)..['experiente'] = 1);
    }
    Future<int> semanaSoLeitura(DateTime d) async {
      final s = await Db.novaSemana(d);
      await Db.db.delete('partes', where: "semana_id = ? AND tipo <> 'leitura'", whereArgs: [s]);
      return s;
    }

    Future<String?> leitor(int s) async => (await Db.designacoesDaSemana(s)).firstOrNull?['estudante'] as String?;

    final s1 = await semanaSoLeitura(DateTime(2026, 12, 7));
    await Db.salvarDesignacao({
      'parte_id': (await Db.partes(s1)).single['id'], 'sala': 'A', 'estudante': 'João'});
    final antes = await RetratoSemana.tirar(s1);
    await registrarRecusa(s1, (await Db.designacoesDaSemana(s1)).single, 'estudante');
    expect(await Db.designacoesDaSemana(s1), isEmpty);
    final recusas = await carregarRecusas();
    expect((recusas.single.nome, recusas.single.data, recusas.single.tipo), ('João', '2026-12-07', 'leitura'));

    // Na mesma semana, a automática escolhe outro irmão.
    await designarSemana(s1);
    final outro = await leitor(s1);
    expect(outro, isNot('João'));
    // Semana seguinte: ainda falta um irmão ter parte desde a recusa, então João continua fora.
    final s2 = await semanaSoLeitura(DateTime(2026, 12, 14));
    await designarSemana(s2);
    expect(await leitor(s2), isNot(anyOf('João', outro)));
    // A parte do outro na própria semana da recusa não conta para a rodada: ele ainda falta.
    final s3 = await semanaSoLeitura(DateTime(2026, 12, 21));
    await designarSemana(s3);
    expect(await leitor(s3), outro);
    // Todos do grupo já tiveram parte depois da recusa: João volta (está há mais tempo sem ler).
    final s4 = await semanaSoLeitura(DateTime(2026, 12, 28));
    final ag = aguardandoRodada(await Db.estudantes(), await historicoAte('2026-12-28'), await carregarRecusas(),
        await carregarDiretrizes());
    expect(ag, isEmpty);
    await designarSemana(s4);
    expect(await leitor(s4), 'João');

    // Desfazer a recusa (foto de antes): João volta à parte e a recusa some.
    await antes.restaurar();
    expect(await leitor(s1), 'João');
    expect(await carregarRecusas(), isEmpty);
  });

  test('recusou o ajudante: a parte fica com o estudante; aguardando aparece com quem falta', () async {
    await bancoNovo();
    for (final n in ['Ana', 'Bia', 'Clara']) {
      await Db.salvarEstudante(comGrupo({'nome': n, 'ativo': 1}, 'irma')..['experiente'] = 1);
    }
    final s = await Db.novaSemana(DateTime(2026, 12, 7));
    final ini = (await Db.partes(s)).firstWhere((p) => p['tipo'] == 'iniciando');
    await Db.salvarDesignacao({'parte_id': ini['id'], 'sala': 'A', 'estudante': 'Ana', 'ajudante': 'Bia'});
    await registrarRecusa(s, (await Db.designacoesDaSemana(s)).single, 'ajudante');
    final d = (await Db.designacoesDaSemana(s)).single;
    expect((d['estudante'], d['ajudante']), ('Ana', null));
    final ag = aguardandoRodada(await Db.estudantes(), await historicoAte('9999-12-31'), await carregarRecusas(),
        await carregarDiretrizes());
    expect(ag['Bia']!.faltam, ['Ana', 'Clara']); // a parte de Ana na semana da recusa não conta
  });

  test('prioridade: a diretriz de cima pesa mais', () {
    final candidatos = [
      {'nome': 'Ana'},
      {'nome': 'Bia'},
    ];
    final historico = {
      // Ana fez Iniciando há mais tempo, mas no ciclo a vez dela é de Ajudante.
      'Ana': [const Evento('2026-05-04', 'iniciando')],
      // Bia completou o ciclo: volta para Iniciando.
      'Bia': [
        const Evento('2026-06-01', 'iniciando'),
        const Evento('2026-07-06', 'ajudante'),
        const Evento('2026-08-03', 'cultivando'),
        const Evento('2026-09-07', 'ajudante'),
        const Evento('2026-10-05', 'discipulos'),
        const Evento('2026-11-02', 'ajudante'),
      ],
    };
    const tempo = Diretriz(tipo: 'mais_tempo_parte', nome: 'tempo');
    const ciclo6 = Diretriz(tipo: 'ciclo', nome: 'ciclo', etapas: ciclo);
    String primeiro(List<Diretriz> ds) =>
        ordenarCandidatos(candidatos, const Vaga('iniciando'), ds, historico).first['nome'] as String;

    expect(primeiro([tempo, ciclo6]), 'Ana');
    expect(primeiro([ciclo6, tempo]), 'Bia');
    expect(primeiro([tempo.copiar(ativa: false), ciclo6]), 'Bia');

    // Para o ajudante de Ana: quem nunca fez dupla com ela vem antes.
    final duplas = {
      'Bia': [const Evento('2026-11-02', 'ajudante', 'Ana')],
      'Clara': [const Evento('2026-11-09', 'ajudante', 'Dora')],
    };
    final aj = ordenarCandidatos([{'nome': 'Bia'}, {'nome': 'Clara'}], const Vaga('ajudante', estudante: 'Ana'),
        [const Diretriz(tipo: 'nunca_juntos', nome: 'x')], duplas);
    expect(aj.first['nome'], 'Clara');
  });

  test('parte que menos fez: 3 Iniciando e 1 Cultivando → Cultivando primeiro, até igualar', () {
    const partes = ['iniciando', 'cultivando', 'discipulos', 'crencas'];
    final ana = comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma')..['crencas'] = 0; // não faz Explicando crenças
    final h = passos(['iniciando', 'iniciando', 'iniciando', 'cultivando', 'discipulos', 'discipulos']);
    expect(vezesAMais(partes, 'cultivando', ana, h), 0);
    expect(vezesAMais(partes, 'discipulos', ana, h), 1);
    expect(vezesAMais(partes, 'iniciando', ana, h), 2); // crenças (0 vezes) não conta: ela não é apta
    expect(vezesAMais(partes, 'leitura', ana, h), 0); // vaga fora da diretriz: empate

    // Na vaga de Iniciando, Bia (que só fez Cultivando) passa na frente de Ana.
    final bia = comGrupo({'nome': 'Bia', 'ativo': 1}, 'irma');
    final ordem = ordenarCandidatos([ana, bia], const Vaga('iniciando'),
        [const Diretriz(tipo: 'menos_fez', nome: 'x', etapas: partes)], {'Ana': h, 'Bia': passos(['cultivando'])});
    expect(ordem.first['nome'], 'Bia');
  });

  test('balanceamento de anciãos e servos: só conta as partes que cada um pode fazer', () {
    final partes = [for (final p in partesDesignados) p.$1];
    expect(partes, containsAll(['tesouros', 'joias', 'vida_crista', 'estudo_congregacao', 'o_que_diria']));
    expect(partes, isNot(contains('iniciando')));
    final carlos = comGrupo({'nome': 'Carlos', 'ativo': 1}, 'anciao');
    final marcos = comGrupo({'nome': 'Marcos', 'ativo': 1}, 'servo')
      ..['discurso_tesouros'] = 0
      ..['o_que_diria'] = 0;
    final hc = passos(['tesouros', 'tesouros', 'joias', 'vida_crista', 'estudo_congregacao', 'o_que_diria', 'necessidades']);
    expect(vezesAMais(partes, 'tesouros', carlos, hc), 1);
    expect(vezesAMais(partes, 'joias', carlos, hc), 0);
    // Marcos não é qualificado: Tesouros e "O que você diria?" não contam para ele.
    final hm = passos(['joias', 'vida_crista', 'estudo_congregacao']);
    expect(vezesAMais(partes, 'joias', marcos, hm), 0);
  });

  test('"O que você diria?" no balanceamento: o presidente vai primeiro, a menos que já tenha feito mais', () {
    final bal = Diretriz(tipo: 'menos_fez', nome: 'x', etapas: [for (final p in partesDesignados) p.$1]);
    final cands = [{'nome': 'Carlos'}, {'nome': 'Pedro'}];
    const vaga = Vaga('o_que_diria', preferido: 'Pedro');
    String primeiro(Map<String, List<Evento>> h) => ordenarCandidatos(cands, vaga, [bal], h).first['nome'] as String;

    expect(primeiro({}), 'Pedro'); // empate: o presidente
    expect(primeiro({'Carlos': passos(['o_que_diria'])}), 'Pedro'); // presidente fez menos
    expect(primeiro({'Pedro': passos(['o_que_diria', 'o_que_diria']), 'Carlos': passos(['o_que_diria'])}), 'Carlos');
  });

  test('ciclo e balanceamento só de anciãos: servos ficam na média', () {
    final carlos = comGrupo({'nome': 'Carlos', 'ativo': 1}, 'anciao');
    final pedro = comGrupo({'nome': 'Pedro', 'ativo': 1}, 'anciao');
    final marcos = comGrupo({'nome': 'Marcos', 'ativo': 1}, 'servo');
    const ciclo = Diretriz(tipo: 'ciclo', nome: 'x', grupo: 'anciao', etapas: ['tesouros', 'joias', 'vida_crista']);
    final h = {'Carlos': passos(['tesouros']), 'Pedro': passos(['vida_crista']), 'Marcos': passos(['vida_crista'])};
    List<String> ordem(Vaga v, List<Diretriz> ds) =>
        [for (final c in ordenarCandidatos([carlos, pedro, marcos], v, ds, h)) c['nome'] as String];

    // Joias: é a vez de Carlos; Pedro (vez de Tesouros) fica atrás de Marcos, que está na média.
    expect(ordem(const Vaga('joias'), [ciclo]), ['Carlos', 'Marcos', 'Pedro']);
    expect(partesDoGrupo('servo'), isNot(contains('necessidades')));
    expect(partesDoGrupo('anciao'), contains('necessidades'));
  });

  test('família no ministério: o ajudante vem primeiro da família do estudante', () {
    final cands = [
      {'nome': 'Bia', 'grupo': 'irma', 'familia': 'Souza'},
      {'nome': 'João', 'grupo': 'irmao', 'familia': 'Cardoso'},
    ];
    const fam = Diretriz(tipo: 'familia', nome: 'x');
    String primeiro(Vaga v) => ordenarCandidatos(cands, v, [fam], {}).first['nome'] as String;
    expect(primeiro(const Vaga('ajudante', estudante: 'Ana', familia: 'Cardoso')), 'João');
    expect(primeiro(const Vaga('ajudante', estudante: 'Ana', familia: 'Souza')), 'Bia');
  });

  test('designar a semana automaticamente e desfazer', () async {
    await bancoNovo();
    expect((await carregarDiretrizes()).map((d) => d.tipo),
        ['mais_tempo_parte', 'ciclo', 'nunca_juntos', 'oracao_exclusiva', 'presidente_sem_diria', 'grupo_sem_secao', 'ajudante_na_parte']);
    for (final (nome, grupo) in [
      ('Carlos', 'anciao'), ('Pedro', 'anciao'), ('Marcos', 'servo'), ('Rui', 'servo'),
      ('João', 'irmao'), ('Lucas', 'irmao'), ('Tiago', 'irmao'),
      ('Ana', 'irma'), ('Bia', 'irma'), ('Clara', 'irma'), ('Dora', 'irma'), ('Eva', 'irma'), ('Fê', 'irma'),
    ]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    final antes = await RetratoSemana.tirar(semana);
    final r = await designarSemana(semana);

    final s = (await Db.semana(semana))!;
    final des = await Db.designacoesDaSemana(semana);
    final nomes = [
      s['presidente'],
      for (final d in des) ...[d['estudante'], d['ajudante']],
    ].whereType<String>().toList();
    expect(nomes.toSet().length, nomes.length, reason: 'ninguém com duas partes');
    final oracoes = [s['oracao_inicial'], s['oracao_final']];
    expect(oracoes, everyElement(isNotNull));
    expect(oracoes.toSet().length, 2);
    nomes.addAll(oracoes.cast<String>());
    expect(['Carlos', 'Pedro'], contains(s['presidente']));
    final est = {for (final e in await Db.estudantes()) e['nome']: e};
    final partes = {for (final p in await Db.partes(semana)) p['id']: tipoDe(p['tipo'] as String)};
    for (final d in des) {
      final t = partes[d['parte_id']]!;
      expect(t.pode(est[d['estudante']]!), true, reason: '${d['estudante']} em ${t.nome}');
      if (d['ajudante'] != null) expect(podeAjudanteNa(t, est[d['estudante']], est[d['ajudante']]!), true);
    }
    expect(r.preenchidas, nomes.length);

    await antes.restaurar();
    expect(await Db.designacoesDaSemana(semana), isEmpty);
    expect((await Db.semana(semana))!['presidente'], isNull);
  });

  test('oração não tira o irmão da leitura; se preciso, quem tem parte também ora', () async {
    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await Db.salvarFuncaoSemana(semana, 'oracao_inicial', 'João');
    await desligar('oracao_exclusiva');
    await designarSemana(semana);

    final leitura = (await Db.partes(semana)).firstWhere((p) => p['tipo'] == 'leitura');
    final des = await Db.designacoesDaSemana(semana);
    expect(des.firstWhere((d) => d['parte_id'] == leitura['id'])['estudante'], 'João');
    final s = (await Db.semana(semana))!;
    expect(s['oracao_inicial'], 'João');
    // Sobra só o outro ancião, que já tem parte: faz a oração final mesmo assim (nunca o presidente).
    expect(s['oracao_final'], isNotNull);
    expect(s['oracao_final'], isNot(s['presidente']));
    expect(s['oracao_final'], isNot('João'));
  });

  test('regra "oração conta como designação": quem ora não tem parte, e quem tem parte não ora', () async {
    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Lucas', 'irmao')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await Db.salvarFuncaoSemana(semana, 'oracao_inicial', 'João');
    await designarSemana(semana);

    final s = (await Db.semana(semana))!;
    final comParte = {
      for (final d in await Db.designacoesDaSemana(semana)) ...[d['estudante'], d['ajudante']],
    }..remove(null);
    expect(comParte, isNot(contains('João')));
    expect(comParte, contains('Lucas')); // a leitura fica com o outro irmão
    if (s['oracao_final'] != null) expect(comParte, isNot(contains(s['oracao_final'])));
  });

  test('regra "servos sem partes em Nossa vida cristã"', () async {
    await bancoNovo();
    for (final (nome, grupo) in [
      ('Carlos', 'anciao'), ('Pedro', 'anciao'), ('André', 'anciao'), ('Paulo', 'anciao'),
      ('Marcos', 'servo'), ('Rui', 'servo'),
    ]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await Db.db.delete('partes', where: "semana_id = ? AND tipo IN ('iniciando', 'cultivando', 'discipulos')", whereArgs: [semana]);
    await designarSemana(semana);
    final partes = {for (final p in await Db.partes(semana)) p['id']: tipoDe(p['tipo'] as String)};
    for (final d in await Db.designacoesDaSemana(semana)) {
      if (partes[d['parte_id']]!.secao == 'vida_crista') expect(d['estudante'], isNot(anyOf('Marcos', 'Rui')));
    }
    // O leitor do estudo bíblico continua podendo ser servo.
    final estudo = partes.entries.firstWhere((e) => e.value.id == 'estudo_congregacao').key;
    final leitor = (await Db.designacoesDaSemana(semana)).firstWhere((d) => d['parte_id'] == estudo)['ajudante'];
    expect(['Marcos', 'Rui'], contains(leitor));
  });

  test('regra "ajudante só nas partes que faz": sem a atribuição da parte, não é ajudante nela', () async {
    final iniciando = tipoDe('iniciando'), cultivando = tipoDe('cultivando');
    final ana = comGrupo({'nome': 'Ana', 'ativo': 1}, 'irma')..['experiente'] = 1;
    final bia = comGrupo({'nome': 'Bia', 'ativo': 1}, 'irma')..['iniciando'] = 0;
    expect(podeAjudanteNa(iniciando, ana, bia), true); // regra desligada: só olha "Ajudante"
    expect(podeAjudanteNa(iniciando, ana, bia, soNaParte: true), false);
    expect(podeAjudanteNa(cultivando, ana, bia, soNaParte: true), true);
    // O leitor do estudo bíblico não muda.
    final rui = comGrupo({'nome': 'Rui', 'ativo': 1}, 'servo')..['iniciando'] = 0;
    expect(podeAjudanteNa(tipoDe('estudo_congregacao'), null, rui, soNaParte: true), true);

    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('João', 'irmao'), ('Ana', 'irma'), ('Bia', 'irma'), ('Clara', 'irma')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo)..['experiente'] = 1);
    }
    // Bia e Clara só ajudam: Bia sem Iniciando conversas, Clara sem Cultivando o interesse.
    for (final (nome, campo) in [('Bia', 'iniciando'), ('Clara', 'revisita')]) {
      final e = (await Db.estudantes()).firstWhere((e) => e['nome'] == nome);
      await Db.salvarEstudante({...e, campo: 0});
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    await Db.db.delete('partes', where: "semana_id = ? AND tipo = 'discipulos'", whereArgs: [semana]);
    Future<Map<String, Object?>> ajudantes() async {
      final tipoDaParte = {for (final p in await Db.partes(semana)) p['id']: p['tipo']};
      return {
        for (final d in await Db.designacoesDaSemana(semana))
          if (d['ajudante'] != null) tipoDaParte[d['parte_id']] as String: d['ajudante'],
      };
    }

    await designarSemana(semana);
    var a = await ajudantes();
    expect(a['iniciando'], isNot('Bia'));
    expect(a['cultivando'], isNot('Clara'));

    // Desligada, a atribuição da parte não conta para o ajudante.
    await desligar('ajudante_na_parte');
    var viuBia = false, viuClara = false;
    for (var i = 0; i < 6 && !(viuBia && viuClara); i++) {
      await limparSemana(semana);
      await designarSemana(semana);
      a = await ajudantes();
      viuBia |= a['iniciando'] == 'Bia';
      viuClara |= a['cultivando'] == 'Clara';
    }
    expect(viuBia || viuClara, true);
  });

  test('"O que você diria?": ancião ou servo com a atribuição; presidente só sem a regra', () async {
    expect(tipoDaParte(4, 'ministerio', 'O que você diria?'), 'o_que_diria');
    final t = tipoDe('o_que_diria');
    expect(t.pode(comGrupo({'nome': 'S', 'ativo': 1}, 'servo')), true);
    expect(t.pode(comGrupo({'nome': 'S', 'ativo': 1}, 'servo')..['o_que_diria'] = 0), false);
    expect(t.pode(comGrupo({'nome': 'J', 'ativo': 1}, 'irmao')), false);
    expect(partesMinisterio.map((p) => p.$1), isNot(contains('o_que_diria')));

    await bancoNovo();
    for (final (nome, grupo) in [('Carlos', 'anciao'), ('Pedro', 'anciao'), ('André', 'anciao'), ('Marcos', 'servo')]) {
      await Db.salvarEstudante(comGrupo({'nome': nome, 'ativo': 1}, grupo));
    }
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    final p = (await Db.partes(semana)).firstWhere((p) => p['tipo'] == 'cultivando');
    await Db.db.update('partes', {'tipo': 'o_que_diria', 'tema': 'O que você diria?'}, where: 'id = ?', whereArgs: [p['id']]);
    await Db.db.delete('partes', where: "semana_id = ? AND tipo IN ('iniciando', 'discipulos')", whereArgs: [semana]);
    Future<(Object?, Object?)> designar() async {
      await designarSemana(semana);
      final s = (await Db.semana(semana))!;
      final des = await Db.designacoesDaSemana(semana);
      return (des.firstWhere((d) => d['parte_id'] == p['id'])['estudante'], s['presidente']);
    }

    // Com a regra (ativa desde a instalação): o presidente não faz.
    var (diria, presidente) = await designar();
    expect(diria, isNotNull);
    expect(diria, isNot(presidente));

    // Sem a regra: num empate, vai para o presidente.
    await limparSemana(semana);
    await desligar('presidente_sem_diria');
    (diria, presidente) = await designar();
    expect(diria, presidente);
  });

  testWidgets('diretrizes: arrastar pelo ≡ troca a prioridade', (tester) async {
    tester.view.physicalSize = const Size(1340, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(bancoNovo);
    await tester.pumpWidget(const MaterialApp(home: DiretrizesPage()));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();

    final alca = find.byIcon(Icons.drag_handle);
    expect(alca, findsNWidgets(7));
    final g = await tester.startGesture(tester.getCenter(alca.first));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 22));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));

    final ordem = await tester.runAsync(carregarDiretrizes);
    expect(ordem!.first.tipo, 'ciclo');
    expect(ordem.map((d) => d.tipo), contains('mais_tempo_parte'));
    expect(ordem.first.tipo, isNot('mais_tempo_parte'));
    expect(tester.takeException(), isNull);
  });
}
