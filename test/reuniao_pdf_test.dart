import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:vida_ministerio/db.dart';
import 'package:vida_ministerio/reuniao_pdf.dart';

LinhaRelatorio l(String esquerda, [String direita = '']) => (esquerda: esquerda, direita: direita);

/// Duas semanas no formato do relatório "Reunião do meio de semana".
final linhas = [
  l('Reunião do meio de semana Congregação Exemplo'),
  l('7 de outubro de 2026 | JEREMIAS 40-41 Presidente', 'Pedro Alves'),
  l('Cântico 33: Deixe Jeová levar seus fardos Oração', 'João Lima'),
  l('Comentários iniciais'),
  l('TESOUROS DA PALAVRA DE DEUS'),
  l('1. Tenha o ponto de vista correto (10 min)', 'Pedro Alves'),
  l('2. Joias espirituais (10 min)', 'Sérgio Dias'),
  l('3. Leitura da Bíblia (4 min)', 'Lucas Melo'),
  l('FAÇA SEU MELHOR NO MINISTÉRIO'),
  l('4. Iniciando conversas (2 min)', 'Ana Souza / Bia Rocha'),
  l('5. Iniciando conversas (2 min)', 'Carla Nunes / Fulana Tal'),
  l('NOSSA VIDA CRISTÃ'),
  l('Cântico 17: “Eu quero!”'),
  l('6. Necessidades locais - Por que seguir normas de segurança é', 'Sérgio Dias'),
  l('importante?'),
  l('(15 min)'),
  l('7. Estudo bíblico de congregação (30 min)', 'Pedro Alves / Lucas Melo'),
  l('Comentários finais'),
  l('Cântico 38: Jeová vai te dar força Oração', 'Jose Lima'),
  l('14 de outubro de 2026 | JEREMIAS 42-44'),
  l('Presidente', 'Sérgio Dias'),
  l('Cântico 103 Oração', 'Lucas Melo'),
  l('TESOUROS DA PALAVRA DE DEUS'),
  l('1. Eles perguntaram o que fazer (10 min)', 'Pedro Alves'),
  l('NOSSA VIDA CRISTÃ'),
  l('2.Boletim Corpo Governante N.6 (15 min)', 'Pedro Alves'),
  l('3. Estudo bíblico de congregação (30 min)', 'Sérgio Dias / Lucas Melo'),
  l('Cântico 129 Oração', 'João Lima'),
];

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('pt_BR');
  });

  test('"Oração" no título do cântico não confunde a coluna dos nomes', () {
    final doc = PdfDocument();
    final g = doc.pages.add().graphics;
    final fonte = PdfStandardFont(PdfFontFamily.helvetica, 9);
    var y = 20.0;
    void linha(String esq, [String? rotulo, String? nome]) {
      g.drawString(esq, fonte, bounds: Rect.fromLTWH(10, y, 330, 14));
      if (rotulo != null) g.drawString(rotulo, fonte, bounds: Rect.fromLTWH(350, y, 50, 14));
      if (nome != null) g.drawString(nome, fonte, bounds: Rect.fromLTWH(410, y, 120, 14));
      y += 16;
    }

    linha('20 de maio de 2026 | ISAÍAS 62-64', 'Presidente', 'Pedro Alves');
    linha('Cântico 44: Oração de um servo aflito', 'Oração', 'João Lima');
    linha('TESOUROS DA PALAVRA DE DEUS');
    linha('1. O Oleiro amoroso e cheio de compaixão (10 min)', null, 'Pedro Alves');
    linha('FAÇA SEU MELHOR NO MINISTÉRIO');
    linha('4. Iniciando conversas (3 min)', null, 'Ana Souza / Bia Rocha');
    linha('Cântico 151: Ele chamará', 'Oração', 'Lucas Melo');
    final bytes = Uint8List.fromList(doc.saveSync());
    doc.dispose();

    final r = lerReuniaoPdf(bytes).single;
    expect(r.presidente, 'Pedro Alves');
    expect(r.oracaoInicial, 'João Lima');
    expect(r.oracaoFinal, 'Lucas Melo');
    expect(r.partes.map((p) => p.titulo), ['O Oleiro amoroso e cheio de compaixão', 'Iniciando conversas']);
    expect(r.partes[1].estudante, 'Ana Souza');
    expect(r.partes[1].ajudante, 'Bia Rocha');
  });

  test('lê semanas, partes, presidente e orações do relatório', () {
    final rs = interpretarReuniao(linhas);
    expect(rs.length, 2);
    final r = rs.first;
    expect((r.data, r.segunda, r.tituloSemana, r.leitura), (DateTime(2026, 10, 7), DateTime(2026, 10, 5), '5-11 de outubro', 'JEREMIAS 40-41'));
    expect((r.presidente, r.oracaoInicial, r.oracaoFinal), ('Pedro Alves', 'João Lima', 'Jose Lima'));
    expect(r.partes.map((p) => '${p.numero}:${p.tipo}:${p.minutos}'),
        ['1:tesouros:10', '2:joias:10', '3:leitura:4', '4:iniciando:2', '5:iniciando:2', '6:necessidades:15', '7:estudo_congregacao:30']);
    expect(r.partes[5].titulo, 'Necessidades locais - Por que seguir normas de segurança é importante?');
    expect((r.partes[3].estudante, r.partes[3].ajudante), ('Ana Souza', 'Bia Rocha'));
    expect((r.partes[6].estudante, r.partes[6].ajudante), ('Pedro Alves', 'Lucas Melo'));
    final r2 = rs.last;
    expect((r2.presidente, r2.oracaoInicial, r2.oracaoFinal), ('Sérgio Dias', 'Lucas Melo', 'João Lima'));
    expect(r2.partes.map((p) => p.tipo), ['tesouros', 'vida_crista', 'estudo_congregacao']);
    expect(r2.partes[1].titulo, 'Boletim Corpo Governante N.6');
    expect(ReuniaoDesignada(DateTime(2026, 10, 28), '', const []).tituloSemana, '26 de outubro–1 de novembro');
  });

  test('confere cadastro e atribuições; quem está cadastrado entra, mesmo sem a atribuição', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    // Pedro: ancião com tudo. Sérgio: servo (não preside nem faz Necessidades locais).
    await Db.salvarEstudante(comGrupo({'nome': 'Pedro Alves'}, 'anciao'));
    await Db.salvarEstudante(comGrupo({'nome': 'Sérgio Dias'}, 'servo'));
    // Lucas: irmão sem a opção Oração. João: irmão com tudo.
    await Db.salvarEstudante({...comGrupo({'nome': 'Lucas Melo'}, 'irmao'), 'oracao': 0});
    await Db.salvarEstudante(comGrupo({'nome': 'Joao Lima'}, 'irmao'));
    // Ana e Bia: irmãs iniciantes (não podem fazer dupla). Carla: irmã experiente.
    await Db.salvarEstudante({...comGrupo({'nome': 'Ana Souza'}, 'irma'), 'experiente': 0});
    await Db.salvarEstudante({...comGrupo({'nome': 'Bia Rocha'}, 'irma'), 'experiente': 0});
    await Db.salvarEstudante(comGrupo({'nome': 'Carla Nunes'}, 'irma'));

    // A semana de 5/10 já existe (apostila) e a parte 2 já tem designação feita no app.
    final semana = await Db.novaSemana(DateTime(2026, 10, 5));
    final joias = (await Db.partes(semana)).firstWhere((p) => p['numero'] == 2);
    await Db.salvarDesignacao({'parte_id': joias['id'], 'sala': 'A', 'estudante': 'Pedro Alves'});

    final c = conferirReunioes(interpretarReuniao(linhas), await Db.estudantes());
    final s1 = c.first;
    String? nome(NomeConferido? n) => n?.nome;
    expect(nome(s1.presidente), 'Pedro Alves');
    expect(nome(s1.oracaoInicial), 'Joao Lima'); // "João" no PDF, "Joao" no cadastro
    expect(s1.oracaoFinal!.motivo, 'não cadastrado'); // "Jose Lima"
    final p = s1.partes;
    expect(nome(p[2].estudante), 'Lucas Melo'); // Leitura da Bíblia
    expect(nome(p[3].estudante), 'Ana Souza');
    expect(p[3].ajudante!.motivo, 'sem a atribuição'); // duas iniciantes: aviso, mas entra
    expect(nome(p[3].ajudante), 'Bia Rocha');
    expect(nome(p[4].estudante), 'Carla Nunes');
    expect(p[4].ajudante!.motivo, 'não cadastrado');
    expect(p[5].estudante!.motivo, 'sem a atribuição'); // servo não faz Necessidades locais
    expect(nome(p[5].estudante), 'Sérgio Dias');
    expect((nome(p[6].estudante), nome(p[6].ajudante)), ('Pedro Alves', 'Lucas Melo'));
    final s2 = c.last;
    expect(s2.presidente!.motivo, 'sem a atribuição'); // servo não preside
    expect(s2.oracaoInicial!.motivo, 'sem a atribuição'); // Lucas sem a opção Oração
    expect((nome(s2.presidente), nome(s2.oracaoInicial)), ('Sérgio Dias', 'Lucas Melo'));

    final res = await importarReunioes(c);
    expect(res.semanasNovas, 1);
    expect(res.mantidos, 1); // Joias da semana 5/10 já designada no app
    final s = (await Db.semana(semana))!;
    expect((s['presidente'], s['oracao_inicial'], s['oracao_final']), ('Pedro Alves', 'Joao Lima', null));
    final texto = await Db.textoSemana(semana);
    expect(texto, contains('Presidente: Pedro Alves'));
    expect(texto, contains('Ana Souza / Bia Rocha')); // o PDF registra o que aconteceu
    expect(texto, contains('Pedro Alves · Leitor: Lucas Melo'));
    final semanas = await Db.semanas();
    final nova = semanas.firstWhere((x) => x['data'] == '2026-10-12');
    expect(nova['titulo'], '12-18 de outubro');
    expect((await Db.semana(nova['id'] as int))!['presidente'], 'Sérgio Dias');
    expect((await Db.partes(nova['id'] as int)).map((p) => p['tipo']), ['tesouros', 'vida_crista', 'estudo_congregacao']);
  });

  test('importar de novo completa o ajudante que ficou em branco; o resto do app fica como está', () async {
    await databaseFactory.setDatabasesPath(Directory.systemTemp.createTempSync().path);
    await Db.init();
    for (final n in ['Ana Souza', 'Bia Rocha', 'Carla Nunes']) {
      await Db.salvarEstudante({...comGrupo({'nome': n}, 'irma'), 'experiente': 0});
    }
    await Db.salvarEstudante(comGrupo({'nome': 'Pedro Alves'}, 'anciao'));
    // Importação antiga: a Ana entrou e a ajudante (Bia) ficou em branco.
    final semana = await Db.novaSemana(DateTime(2026, 10, 5));
    final partes = await Db.partes(semana);
    final ini = partes.firstWhere((p) => p['numero'] == 4);
    await Db.db.update('partes', {'tipo': 'iniciando', 'tema': 'Iniciando conversas'}, where: 'id = ?', whereArgs: [ini['id']]);
    await Db.salvarDesignacao({'parte_id': ini['id'], 'sala': 'A', 'estudante': 'Ana Souza'});
    // Joias feitas no app por outra pessoa: não muda.
    final joias = partes.firstWhere((p) => p['numero'] == 2);
    await Db.salvarDesignacao({'parte_id': joias['id'], 'sala': 'A', 'estudante': 'Pedro Alves'});

    final c = conferirReunioes(interpretarReuniao(linhas), await Db.estudantes());
    await importarReunioes([c.first]);
    final des = {for (final d in await Db.designacoesDaSemana(semana)) d['parte_id']: d};
    expect((des[ini['id']]!['estudante'], des[ini['id']]!['ajudante']), ('Ana Souza', 'Bia Rocha'));
    expect(des[joias['id']]!['estudante'], 'Pedro Alves');
    expect(await Db.ranking('ajudante'), contains(('Bia Rocha', 1)));
  });
}
