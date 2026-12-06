import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/whatsapp.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('pt_BR');
  });

  test('banco novo começa vazio; sala B, importar e excluir todos', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    expect(await Db.semanas(), isEmpty);
    expect(await Db.estudantes(), isEmpty);
    expect(Db.salaB.value, false);
    expect(Db.tema.value, ThemeMode.system);
    await Db.setTema(ThemeMode.dark);
    await Db.init();
    expect(Db.tema.value, ThemeMode.dark);

    expect(await Db.importarEstudantes(['Ana Souza', 'João Lima', 'Ana Souza']), 2);
    final joao = (await Db.estudantes()).firstWhere((e) => e['nome'] == 'João Lima');
    // Importados entram ativos e sem grupo nem qualificações; ainda não podem receber partes.
    expect(joao['ativo'], 1);
    expect(joao['grupo'], isNull);
    expect(joao['leitura'], 0);
    expect(tipoDe('iniciando').pode(joao), false);
    await Db.salvarEstudante({...joao, 'grupo': 'irmao', 'leitura': 1});

    final s = await Db.novaSemana(DateTime(2026, 11, 23));
    final parte = (await Db.partes(s)).first;
    await Db.salvarDesignacao({'parte_id': parte['id'], 'sala': 'A', 'estudante': 'João Lima'});
    expect(await Db.textoSemana(s), contains('  João Lima'));
    await Db.setSalaB(true);
    expect(await Db.textoSemana(s), contains('Sala A: João Lima'));
    expect((await Db.ultimas())['João Lima']?.data, '2026-11-23');

    expect(await Db.excluirTodosEstudantes(), 2);
    expect(await Db.estudantes(), isEmpty);
  });

  test('atualiza o banco v2 (instalado no tablet) sem perder dados', () async {
    final dir = Directory.systemTemp.createTempSync().path;
    final v2 = await databaseFactory.openDatabase(p.join(dir, 'vida_ministerio.db'),
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (d, _) async {
            await d.execute('CREATE TABLE estudantes(id INTEGER PRIMARY KEY AUTOINCREMENT, nome TEXT UNIQUE, '
                'sexo TEXT, experiente INTEGER DEFAULT 0, outras INTEGER DEFAULT 0)');
            await d.execute('CREATE TABLE semanas(id INTEGER PRIMARY KEY AUTOINCREMENT, data TEXT NOT NULL)');
            await d.execute('CREATE TABLE partes(id INTEGER PRIMARY KEY AUTOINCREMENT, semana_id INTEGER NOT NULL, '
                'tipo TEXT NOT NULL, ordem INTEGER DEFAULT 0, tema TEXT)');
            await d.execute('CREATE TABLE designacoes(id INTEGER PRIMARY KEY AUTOINCREMENT, parte_id INTEGER, '
                'sala TEXT, estudante TEXT, ajudante TEXT, co INTEGER, co_prox INTEGER)');
            await d.execute('CREATE TABLE config(chave TEXT PRIMARY KEY, valor TEXT)');
            await d.insert('estudantes', {'nome': 'Fulano', 'sexo': 'M', 'outras': 1});
            await d.insert('config', {'chave': 'sala_b', 'valor': '1'});
          },
        ));
    await v2.close();
    await databaseFactory.setDatabasesPath(dir);
    await Db.init();
    final fulano = (await Db.estudantes()).single;
    expect(fulano['nome'], 'Fulano');
    // Migração: o sexo antigo vira grupo e "outras" vira Discurso / Explicando suas crenças.
    expect((fulano['grupo'], fulano['discurso'], fulano['crencas']), ('irmao', 1, 1));
    expect(Db.salaB.value, true);
    final id = await Db.novaSemana(DateTime(2026, 11, 30));
    final partes = await Db.partes(id);
    expect(partes.map((x) => x['numero']), [1, 2, 3, 4, 5, 6, 7, 8]);
  });

  test('inserir entre partes e excluir renumeram; estudo continua por último', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final id = await Db.novaSemana(DateTime(2026, 11, 30));
    Future<List<String>> lista() async =>
        [for (final p in await Db.partes(id)) '${p['numero']}:${p['tipo']}'];

    // Inserir entre a 6 e a 7.
    await Db.inserirParte(id, 7, {'tipo': 'vida_crista', 'tema': 'Necessidades locais', 'minutos': 15});
    expect(await lista(), [
      '1:tesouros', '2:joias', '3:leitura', '4:iniciando', '5:cultivando', '6:discipulos',
      '7:vida_crista', '8:vida_crista', '9:estudo_congregacao',
    ]);
    expect((await Db.partes(id))[6]['tema'], 'Necessidades locais');

    // Botão "Parte": entra antes do estudo, que é sempre o último.
    expect(await Db.posicaoNovaParte(id), 9);

    // Excluir a 5: as seguintes descem um número.
    final p5 = (await Db.partes(id)).firstWhere((p) => p['numero'] == 5);
    await Db.excluirParte(p5['id'] as int);
    final l = await lista();
    expect(l.length, 8);
    expect(l.last, '8:estudo_congregacao');
    expect(l.map((x) => int.parse(x.split(':').first)), [1, 2, 3, 4, 5, 6, 7, 8]);
  });

  Map<String, Object?> est(String grupo, {Map<String, Object?> extra = const {}}) =>
      {'nome': 'X', 'ativo': 1, 'grupo': grupo, ...extra};

  test('regras: quem pode receber cada parte', () {
    final anciao = est('anciao');
    final anciaoQ = est('anciao', extra: {'discurso_tesouros': 1, 'joias': 1});
    final irmao = est('irmao');
    final irmaoLeitura = est('irmao', extra: {'leitura': 1});
    final irma = est('irma');
    final inativo = est('irmao', extra: {'ativo': 0, 'leitura': 1});
    final semGrupo = {'nome': 'Y', 'ativo': 1, 'grupo': null};

    // Parte 1: ancião/servo com Discurso em Tesouros. Parte 2: ancião/servo com Joias espirituais.
    expect(tipoDe('tesouros').pode(anciaoQ), true);
    expect(tipoDe('tesouros').pode(anciao), false);
    expect(tipoDe('tesouros').pode(irmao), false);
    expect(tipoDe('joias').pode(anciaoQ), true);
    expect(tipoDe('joias').pode(anciao), false);
    expect(tipoDe('joias').pode(est('irmao', extra: {'joias': 1})), false);
    // Iniciando e Discípulos: atribuição própria, em todos os grupos.
    expect(tipoDe('iniciando').pode(est('irma', extra: {'iniciando': 1})), true);
    expect(tipoDe('iniciando').pode(est('irma', extra: {'iniciando': 0})), false);
    expect(tipoDe('discipulos').pode(est('servo', extra: {'discipulos': 1})), true);
    expect(tipoDe('discipulos').pode(est('irmao')), false);
    // Presidente: só ancião com a opção. Oração e Leitor: ancião, servo ou irmão com a opção.
    expect(podePresidente(est('anciao', extra: {'presidente': 1})), true);
    expect(podePresidente(est('servo', extra: {'presidente': 1})), false);
    expect(podePresidente(anciao), false);
    for (final g in ['anciao', 'servo', 'irmao']) {
      expect(podeOracao(est(g, extra: {'oracao': 1})), true, reason: g);
      expect(podeLeitor(est(g, extra: {'leitor_estudo': 1})), true, reason: g);
      expect(podeOracao(est(g)), false, reason: g);
      expect(podeLeitor(est(g)), false, reason: g);
    }
    expect(podeOracao(est('irma', extra: {'oracao': 1})), false);
    final estudo = tipoDe('estudo_congregacao');
    final dirigente = est('anciao', extra: {'estudo_congregacao': 1});
    expect(podeAjudanteNa(estudo, dirigente, {...est('irmao', extra: {'leitor_estudo': 1}), 'nome': 'Z'}), true);
    expect(podeAjudanteNa(estudo, dirigente, {...irmao, 'nome': 'Z'}), false);
    expect(podeAjudanteNa(estudo, dirigente, dirigente), false); // o mesmo não é leitor

    // Família: irmão e irmã da mesma família podem fazer a demonstração juntos.
    final inic = tipoDe('iniciando');
    final irmaCardoso = est('irma', extra: {'nome': 'Camila', 'ajudante': 1, 'experiente': 1, 'familia': 'Cardoso'});
    final irmaoCardoso = est('irmao', extra: {'nome': 'Elton', 'ajudante': 1, 'familia': ' cardoso '});
    final irmaoOutro = est('irmao', extra: {'nome': 'Rui', 'ajudante': 1, 'experiente': 1, 'familia': 'Alves'});
    expect(podeAjudanteNa(inic, irmaCardoso, irmaoCardoso), true);
    expect(podeAjudanteNa(inic, irmaCardoso, irmaoOutro), false);
    expect(podeAjudanteNa(inic, irmaCardoso, {...irmaoCardoso, 'familia': null}), false);
    // ...mas continua valendo: nunca dois iniciantes e precisa da opção Ajudante.
    expect(podeAjudanteNa(inic, {...irmaCardoso, 'experiente': 0}, irmaoCardoso), false);
    expect(podeAjudanteNa(inic, irmaCardoso, {...irmaoCardoso, 'ajudante': 0}), false);

    // Servo também faz as partes de designados.
    final servoQ = est('servo', extra: {'discurso_tesouros': 1, 'estudo_congregacao': 1, 'necessidades_locais': 1});
    expect(tipoDe('tesouros').pode(servoQ), true);
    expect(tipoDe('joias').pode(est('servo', extra: {'joias': 1})), true);
    expect(tipoDe('vida_crista').pode(est('servo', extra: {'vida_crista': 1})), true);
    expect(tipoDe('vida_crista').pode(est('servo')), false);
    expect(tipoDe('estudo_congregacao').pode(servoQ), true);
    // Necessidades locais: só ancião com a opção, nunca servo.
    expect(tipoDe('necessidades').pode(est('anciao', extra: {'necessidades_locais': 1})), true);
    expect(tipoDe('necessidades').pode(anciao), false);
    expect(tipoDe('necessidades').pode(servoQ), false);
    expect(tipoDe('necessidades').pode(est('irmao', extra: {'necessidades_locais': 1})), false);
    // Nossa vida cristã: só anciãos/servos; estudo de congregação: com a opção própria.
    expect(tipoDe('vida_crista').pode(est('anciao', extra: {'vida_crista': 1})), true);
    expect(tipoDe('vida_crista').pode(anciao), false);
    expect(tipoDe('vida_crista').pode(est('irmao', extra: {'vida_crista': 1})), false);
    expect(tipoDe('estudo_congregacao').pode(est('anciao', extra: {'estudo_congregacao': 1})), true);
    expect(tipoDe('estudo_congregacao').pode(anciaoQ), false);
    expect(tipoDe('estudo_congregacao').pode(est('irmao', extra: {'estudo_congregacao': 1})), false);
    // Leitura: irmão com a opção.
    expect(tipoDe('leitura').pode(irmaoLeitura), true);
    expect(tipoDe('leitura').pode(irmao), false);
    expect(tipoDe('leitura').pode(irma), false);
    // Opções por tipo.
    expect(tipoDe('cultivando').pode(est('irma', extra: {'revisita': 1})), true);
    expect(tipoDe('cultivando').pode(irma), false);
    expect(tipoDe('crencas').pode(est('anciao', extra: {'crencas': 1})), true);
    expect(tipoDe('discurso').pode(est('irmao', extra: {'discurso': 1})), true);
    expect(tipoDe('discurso').pode(irma), false);
    // Só ativos e com grupo definido são selecionáveis em qualquer parte.
    for (final t in tipos) {
      expect(t.pode(inativo), false, reason: t.id);
      expect(t.pode(semGrupo), false, reason: t.id);
    }
  });

  test('dupla: nunca dois iniciantes juntos; ancião não é iniciante', () {
    final iniciante1 = est('irmao');
    final iniciante2 = est('irma');
    final experiente = est('irma', extra: {'experiente': 1});
    final anciao = est('anciao');
    expect(ehIniciante(iniciante1), true);
    expect(ehIniciante(experiente), false);
    expect(ehIniciante(anciao), false);
    expect(duplaPermitida(iniciante1, iniciante2), false);
    expect(duplaPermitida(iniciante1, experiente), true);
    expect(duplaPermitida(experiente, iniciante2), true);
    expect(duplaPermitida(iniciante1, anciao), true);
    expect(duplaPermitida(iniciante1, null), true);
  });

  test('ao entrar num grupo, todas as opções dele ficam ligadas', () {
    final irmao = comGrupo({'nome': 'X', 'ativo': 0}, 'irmao');
    expect(irmao['ativo'], 1);
    for (final o in opcoesPorGrupo['irmao']!) {
      expect(irmao[o.$1], 1, reason: o.$1);
    }
    expect(irmao['discurso_tesouros'], 0); // opção que o irmão não tem
    expect((irmao['iniciando'], irmao['discipulos']), (1, 1));

    final anciao = comGrupo(irmao, 'anciao');
    for (final o in opcoesPorGrupo['anciao']!) {
      expect(anciao[o.$1], 1, reason: o.$1);
    }
    expect((anciao['leitura'], anciao['experiente']), (0, 0)); // opções que o ancião não tem

    // Entre ancião e servo, as opções em comum ficam como estavam; Necessidades locais é só do ancião.
    final servo = comGrupo({...anciao, 'discurso': 0}, 'servo');
    expect((servo['discurso'], servo['discurso_tesouros'], servo['necessidades_locais']), (0, 1, 0));
    final denovo = comGrupo(servo, 'anciao');
    expect((denovo['discurso'], denovo['necessidades_locais']), (0, 1));

    final sem = comGrupo(anciao, null);
    expect([for (final c in camposQualificacao) sem[c]], everyElement(0));
  });

  test('salvar zera opções que o grupo não tem; excluir vários', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final id = await Db.salvarEstudante({
      'nome': 'Maria', 'ativo': 1, 'grupo': 'irma', 'leitura': 1, 'discurso': 1, 'joias': 1, 'experiente': 1,
    });
    var m = (await Db.estudante(id))!;
    expect((m['sexo'], m['leitura'], m['discurso'], m['joias'], m['experiente']), ('F', 0, 0, 0, 1));
    // Ancião e servo não têm "Ativo(a)": mesmo vindo inativo, ficam ativos.
    await Db.salvarEstudante({...m, 'grupo': 'anciao', 'joias': 1, 'ativo': 0});
    m = (await Db.estudante(id))!;
    expect((m['sexo'], m['joias'], m['experiente'], m['ativo']), ('M', 1, 0, 1));

    await Db.importarEstudantes(['A', 'B', 'C']);
    final todos = await Db.estudantes();
    await Db.excluirEstudantes([for (final e in todos.where((e) => e['nome'] != 'B')) e['id'] as int]);
    expect((await Db.estudantes()).map((e) => e['nome']), ['B']);
  });

  test('extrai nomes do WhatsApp', () {
    const html = '''
      <header><span title="Ana Souza, Bruno Lima, Carla Dias 🌸, +55 11 98765-4321, Você"></span></header>
      <span dir="auto" title="Pesquisar"></span>
      <div class="copyable-text" data-pre-plain-text="[10:30, 17/11/2026] Débora Meireles: "></div>
      <span title="Maria José"></span>
      <span title="vou levar o bolo amanhã cedo"></span>
      <span title="Pedro &amp; Paula"></span>''';
    final n = extrairNomes(html);
    final nomes = n.map((x) => x.nome).toList();
    // Página de grupo: usa só o cabeçalho e os remetentes; títulos soltos (Maria José) são ignorados.
    expect(nomes, containsAll(['Ana Souza', 'Bruno Lima', 'Carla Dias', 'Débora Meireles']));
    expect(nomes, isNot(contains('Maria José')));
    expect(nomes, isNot(contains('Pesquisar')));
    expect(nomes, isNot(contains('Você')));
    expect(nomes.any((x) => x.startsWith('vou')), false);
    expect(n.where((x) => x.telefone).length, 1);
    final semGrupo = extrairNomes('<span title="Maria José"></span><span title="Pesquisar"></span>');
    expect(semGrupo.map((x) => x.nome), ['Maria José']);

    const txt = '17/11/2026 10:30 - Gicélia Zago: Bom dia\n17/11/2026 10:31 - Wesley Zago: Oi';
    expect(extrairNomes(txt).map((x) => x.nome), ['Gicélia Zago', 'Wesley Zago']);
  });

  test('lê mhtml e zip do WhatsApp', () {
    const mhtml = 'From: <Saved by Blink>\r\nContent-Type: text/html\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n'
        '<span title=3D"D=C3=A9bora Meireles, Jo=C3=A3o Lima, Ana Souza, Voc=C3=AA"></span>=\r\n<p>fim</p>';
    final n1 = extrairNomes(textoDoArquivo('grupo.mhtml', Uint8List.fromList(latin1.encode(mhtml))));
    expect(n1.map((x) => x.nome), containsAll(['Débora Meireles', 'João Lima', 'Ana Souza']));

    final txt = utf8.encode('17/11/2026 10:30 - Gicélia Zago: Bom dia\n');
    final zip = ZipEncoder().encode(Archive()..addFile(ArchiveFile('Conversa do WhatsApp.txt', txt.length, txt)));
    final n2 = extrairNomes(textoDoArquivo('conversa.zip', Uint8List.fromList(zip)));
    expect(n2.map((x) => x.nome), ['Gicélia Zago']);
  });

  test('migrações 6 e 7: grupos separados, Necessidades locais, Presidente, Leitor e Oração', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final semana = await Db.novaSemana(DateTime(2026, 12, 7));
    final parte = (await Db.partes(semana)).firstWhere((p) => p['tipo'] == 'vida_crista');
    // Volta o banco para a versão 5, como está no tablet.
    await Db.db.update('partes', {'tema': 'Necessidades locais'}, where: 'id = ?', whereArgs: [parte['id']]);
    for (final c in ['necessidades_locais', 'presidente', 'leitor_estudo', 'oracao', 'familia']) {
      await Db.db.execute('ALTER TABLE estudantes DROP COLUMN $c');
    }
    for (final c in ['presidente', 'oracao_inicial', 'oracao_final']) {
      await Db.db.execute('ALTER TABLE semanas DROP COLUMN $c');
    }
    await Db.db.execute('DROP TABLE diretrizes');
    for (final c in ['discurso_tesouros', 'joias', 'o_que_diria', 'iniciando', 'discipulos', 'vida_crista']) {
      await Db.db.execute('ALTER TABLE estudantes DROP COLUMN $c');
    }
    await Db.db.insert('estudantes', {'nome': 'Rita', 'ativo': 1, 'sexo': 'F', 'grupo': 'irma'});
    await Db.db.insert('estudantes', {'nome': 'Paulo', 'ativo': 1, 'sexo': 'M', 'grupo': 'anciao', 'qualificado': 1});
    await Db.db.insert('estudantes', {'nome': 'Lucas', 'ativo': 1, 'sexo': 'M', 'grupo': 'irmao'});
    await Db.db.execute('PRAGMA user_version = 5');
    await Db.db.close();

    await Db.init();
    final e = {for (final x in await Db.estudantes()) x['nome']: x};
    expect((e['Paulo']!['grupo'], e['Paulo']!['necessidades_locais']), ('anciao', 1));
    expect(e['Lucas']!['necessidades_locais'], 0);
    // Opções novas: ligadas para quem já tinha grupo; Presidente só para o ancião; irmã não tem.
    expect((e['Paulo']!['presidente'], e['Paulo']!['leitor_estudo'], e['Paulo']!['oracao']), (1, 1, 1));
    expect((e['Lucas']!['presidente'], e['Lucas']!['leitor_estudo'], e['Lucas']!['oracao']), (0, 1, 1));
    expect((e['Rita']!['leitor_estudo'], e['Rita']!['oracao']), (0, 0));
    expect((await Db.semana(semana))!['presidente'], isNull);
    expect((await Db.partes(semana)).firstWhere((p) => p['id'] == parte['id'])['tipo'], 'necessidades');
    expect(tipoDe('necessidades').pode(e['Paulo']!), true);
    // v12: "Qualificado" vira Discurso em Tesouros e "O que você diria?"; Joias e Iniciando ficam ligados.
    expect([for (final c in ['discurso_tesouros', 'joias', 'o_que_diria', 'iniciando', 'discipulos']) e['Paulo']![c]],
        [1, 1, 1, 1, 1]);
    expect((e['Rita']!['discurso_tesouros'], e['Rita']!['iniciando']), (0, 1));
    // v13: Partes em Nossa vida cristã ligada para ancião e servo, não para os outros.
    expect((e['Paulo']!['vida_crista'], e['Lucas']!['vida_crista'], e['Rita']!['vida_crista']), (1, 0, 0));
  });

  test('ranking de Estatísticas: conta por designação e período', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    final d = Db.db;
    Future<int> semana(String data, String? pres, String? ini, String? fim) =>
        d.insert('semanas', {'data': data, 'presidente': pres, 'oracao_inicial': ini, 'oracao_final': fim});
    Future<void> parte(int semana, String tipo, String? est, [String? aj]) async {
      final p = await d.insert('partes', {'semana_id': semana, 'tipo': tipo});
      await d.insert('designacoes', {'parte_id': p, 'sala': 'A', 'estudante': est, 'ajudante': aj});
    }

    final s1 = await semana('2026-01-05', 'Carlos', 'Paulo', 'Carlos');
    final s2 = await semana('2026-06-01', 'Carlos', 'Paulo ', 'André');
    final s3 = await semana('2026-10-05', 'André', 'Paulo', '');
    await parte(s1, 'estudo_congregacao', 'Carlos', 'Paulo');
    await parte(s2, 'iniciando', 'Ana', 'Bia');
    await parte(s3, 'primeira_visita', 'Bia', 'Ana'); // tipo antigo conta como Iniciando conversas
    await parte(s3, 'leitura', 'João');

    expect(await Db.ranking('oracao'), [('Paulo', 3), ('André', 1), ('Carlos', 1)]);
    expect(await Db.ranking('presidente'), [('Carlos', 2), ('André', 1)]);
    expect(await Db.ranking('presidente', de: '2026-03-01'), [('André', 1), ('Carlos', 1)]);
    expect(await Db.ranking('oracao', de: '2026-03-01', ate: '2026-06-30'), [('André', 1), ('Paulo', 1)]);
    expect(await Db.ranking('iniciando'), [('Ana', 1), ('Bia', 1)]);
    expect(await Db.ranking('ajudante'), [('Ana', 1), ('Bia', 1)]);
    expect(await Db.ranking('leitor_estudo'), [('Paulo', 1)]);
    expect(await Db.ranking('estudo_congregacao'), [('Carlos', 1)]);
    expect(await Db.ranking('discurso'), isEmpty);
    expect((await Db.ranking('todas')).first, ('Carlos', 4));
    for (final c in consultasRanking) {
      await Db.ranking(c.$1); // toda consulta roda sem erro de SQL
    }
  });
}
