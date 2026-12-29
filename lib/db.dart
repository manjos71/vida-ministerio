import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Tema escolhido: os três do sistema e o "Areia nobre" (claro, em tons de areia).
/// O nome é o que fica gravado (os três primeiros iguais aos do ThemeMode de antes).
enum TemaApp {
  system(ThemeMode.system),
  light(ThemeMode.light),
  dark(ThemeMode.dark),
  areia(ThemeMode.light);

  final ThemeMode modo;
  const TemaApp(this.modo);
}


/// Seções da reunião, na ordem da apostila.
const secoes = [
  ('tesouros', 'Tesouros da Palavra de Deus'),
  ('ministerio', 'Faça seu melhor no ministério'),
  ('vida_crista', 'Nossa vida cristã'),
];

String nomeSecao(String? id) => secoes.where((s) => s.$1 == id).firstOrNull?.$2 ?? '';

/// Grupos de estudantes.
const grupos = [
  ('anciao', 'Ancião'),
  ('servo', 'Servo ministerial'),
  ('irmao', 'Irmão'),
  ('irma', 'Irmã'),
];

String nomeGrupo(String? g) => grupos.where((x) => x.$1 == g).firstOrNull?.$2 ?? 'Sem grupo';

/// Ancião ou servo ministerial: os dois recebem as partes de designados.
bool ehAnciaoOuServo(String? g) => g == 'anciao' || g == 'servo';

/// Sexo conforme o grupo (ancião/servo e irmão são homens); null enquanto o grupo não foi definido.
String? sexoDoGrupo(String? g) => g == null ? null : (g == 'irma' ? 'F' : 'M');

/// Campos de qualificação do cadastro (colunas de `estudantes`).
/// `revisita` guarda "Cultivando o interesse"; `crencas` guarda "Explicando suas crenças".
const camposQualificacao = [
  'discurso_tesouros', 'joias', 'o_que_diria', 'vida_crista', 'presidente', 'estudo_congregacao', 'necessidades_locais', 'leitor_estudo',
  'oracao', 'experiente', 'leitura', 'iniciando', 'revisita', 'discipulos', 'crencas', 'ajudante', 'discurso',
];

/// Opções disponíveis para cada grupo (além de "Ativo(a)", comum a todos).
const opcoesPorGrupo = {
  'anciao': [
    ('discurso_tesouros', 'Discurso em Tesouros'),
    ('joias', 'Joias espirituais'),
    ('o_que_diria', 'O que você diria?'),
    ('vida_crista', 'Partes em Nossa vida cristã'),
    ('presidente', 'Presidente'),
    ('estudo_congregacao', 'Estudo bíblico de congregação'),
    ('necessidades_locais', 'Necessidades locais'),
    ('leitor_estudo', 'Leitor do estudo bíblico'),
    ('oracao', 'Oração'),
    ('iniciando', 'Iniciando conversas'),
    ('revisita', 'Cultivando o interesse'),
    ('discipulos', 'Fazendo discípulos'),
    ('crencas', 'Explicando suas crenças'),
    ('ajudante', 'Ajudante'),
    ('discurso', 'Discurso'),
  ],
  'servo': [
    ('discurso_tesouros', 'Discurso em Tesouros'),
    ('joias', 'Joias espirituais'),
    ('o_que_diria', 'O que você diria?'),
    ('vida_crista', 'Partes em Nossa vida cristã'),
    ('estudo_congregacao', 'Estudo bíblico de congregação'),
    ('leitor_estudo', 'Leitor do estudo bíblico'),
    ('oracao', 'Oração'),
    ('iniciando', 'Iniciando conversas'),
    ('revisita', 'Cultivando o interesse'),
    ('discipulos', 'Fazendo discípulos'),
    ('crencas', 'Explicando suas crenças'),
    ('ajudante', 'Ajudante'),
    ('discurso', 'Discurso'),
  ],
  'irma': [
    ('experiente', 'Experiente'),
    ('iniciando', 'Iniciando conversas'),
    ('revisita', 'Cultivando o interesse'),
    ('discipulos', 'Fazendo discípulos'),
    ('crencas', 'Explicando suas crenças'),
    ('ajudante', 'Ajudante'),
  ],
  'irmao': [
    ('experiente', 'Experiente'),
    ('leitura', 'Leitura da Bíblia'),
    ('leitor_estudo', 'Leitor do estudo bíblico'),
    ('oracao', 'Oração'),
    ('iniciando', 'Iniciando conversas'),
    ('revisita', 'Cultivando o interesse'),
    ('discipulos', 'Fazendo discípulos'),
    ('crencas', 'Explicando suas crenças'),
    ('ajudante', 'Ajudante'),
    ('discurso', 'Discurso'),
  ],
};

/// Regra: quem pode receber cada parte. Só estudantes ativos e com grupo definido são selecionáveis.
typedef Regra = bool Function(Map<String, Object?> e);

bool _ativo(Map<String, Object?> e) => e['ativo'] == 1 && e['grupo'] != null;
bool _designado(Map<String, Object?> e) => _ativo(e) && ehAnciaoOuServo(e['grupo'] as String?);
bool _com(Map<String, Object?> e, String campo) => _ativo(e) && e[campo] == 1;
bool _designadoCom(Map<String, Object?> e, String campo) => _designado(e) && e[campo] == 1;

/// Leitor do estudo bíblico de congregação: ancião, servo ou irmão com a opção.
bool podeLeitor(Map<String, Object?> e) => _com(e, 'leitor_estudo') && e['grupo'] != 'irma';

/// Quem pode ser o ajudante (ou o leitor, no estudo de congregação) da parte do tipo [t],
/// junto com [estudante] (null se ainda não escolhido).
/// Com [soNaParte] (regra "Ajudante só nas partes que faz"), no "Faça seu melhor no ministério"
/// o ajudante também precisa ter a atribuição da parte (sem Iniciando conversas, não ajuda nela).
bool podeAjudanteNa(Tipo t, Map<String, Object?>? estudante, Map<String, Object?> e, {bool soNaParte = false}) {
  if (!t.temAjudante || e['ativo'] != 1 || e['grupo'] == null) return false;
  if (estudante != null && e['nome'] == estudante['nome']) return false;
  if (t.rotuloAjudante == 'Leitor') return podeLeitor(e);
  if (e['ajudante'] != 1) return false;
  if (soNaParte && t.secao == 'ministerio' && !t.pode(e)) return false;
  final sexoEstudante = sexoDoGrupo(estudante?['grupo'] as String?);
  return (sexoEstudante == null || sexoDoGrupo(e['grupo'] as String?) == sexoEstudante || mesmaFamilia(estudante, e)) &&
      duplaPermitida(estudante, e);
}

/// Família do estudante (nome livre, ex.: "Cardoso"), ou null.
String? familiaDe(Map<String, Object?>? e) {
  final f = (e?['familia'] as String?)?.trim();
  return f == null || f.isEmpty ? null : f;
}

/// Os dois estão na mesma família: podem fazer a demonstração juntos mesmo sendo de sexos diferentes.
bool mesmaFamilia(Map<String, Object?>? a, Map<String, Object?>? b) {
  final fa = familiaDe(a), fb = familiaDe(b);
  return fa != null && fb != null && fa.toLowerCase() == fb.toLowerCase();
}

/// Presidente da reunião: só ancião com a opção.
bool podePresidente(Map<String, Object?> e) => _com(e, 'presidente') && e['grupo'] == 'anciao';

/// Oração (inicial ou final): ancião, servo ou irmão com a opção.
bool podeOracao(Map<String, Object?> e) => _com(e, 'oracao') && e['grupo'] != 'irma';

/// Designações da semana que não são partes: coluna em `semanas` e rótulo.
const funcoesSemana = [
  ('presidente', 'Presidente'),
  ('oracao_inicial', 'Oração inicial'),
  ('oracao_final', 'Oração final'),
];

/// Irmão ou irmã que ainda não é "Experiente". Ancião e servo não são iniciantes.
bool ehIniciante(Map<String, Object?>? e) =>
    e != null && (e['grupo'] == 'irmao' || e['grupo'] == 'irma') && e['experiente'] != 1;

/// Dupla permitida na demonstração: nunca dois iniciantes juntos.
bool duplaPermitida(Map<String, Object?>? estudante, Map<String, Object?>? ajudante) =>
    !(ehIniciante(estudante) && ehIniciante(ajudante));

/// Estudante colocado em um grupo: todas as opções do novo grupo entram ligadas
/// (Ativo(a) também); as opções que o grupo não tem ficam desligadas.
/// Entre ancião e servo, as opções em comum continuam como estavam.
Map<String, Object?> comGrupo(Map<String, Object?> e, String? grupo) {
  final novo = {...e, 'grupo': grupo};
  final validos = {for (final o in opcoesPorGrupo[grupo] ?? const <(String, String)>[]) o.$1};
  final anteriores = {for (final o in opcoesPorGrupo[e['grupo']] ?? const <(String, String)>[]) o.$1};
  final mantem = ehAnciaoOuServo(e['grupo'] as String?) && ehAnciaoOuServo(grupo);
  for (final c in camposQualificacao) {
    novo[c] = !validos.contains(c) ? 0 : (mantem && anteriores.contains(c) ? (e[c] == 1 ? 1 : 0) : 1);
  }
  if (grupo != null) novo['ativo'] = 1;
  return novo;
}

/// Descrição curta do estudante para as listas: grupo e, para irmãos e irmãs, experiente/iniciante.
String descricaoNivel(Map<String, Object?>? e) {
  if (e == null) return '';
  final g = e['grupo'] as String?;
  if (g == 'irmao' || g == 'irma') return '${nomeGrupo(g)} · ${e['experiente'] == 1 ? 'experiente' : 'iniciante'}';
  return nomeGrupo(g);
}

/// Tipo de parte do programa.
class Tipo {
  final String id;
  final String nome;
  final String secao;
  final bool temAjudante;
  final String rotuloAjudante;

  /// Parte de estudante (leitura ou demonstração): é a que pode ter Sala B e sai no formulário S-89.
  final bool salaB;
  final Regra pode;

  const Tipo(this.id, this.nome, this.secao,
      {required this.pode, this.temAjudante = false, this.rotuloAjudante = 'Ajudante', this.salaB = false});
}

final tipos = <Tipo>[
  Tipo('tesouros', 'Discurso (Tesouros)', 'tesouros', pode: (e) => _designadoCom(e, 'discurso_tesouros')),
  Tipo('joias', 'Joias espirituais', 'tesouros', pode: (e) => _designadoCom(e, 'joias')),
  Tipo('leitura', 'Leitura da Bíblia', 'tesouros',
      salaB: true, pode: (e) => _ativo(e) && e['grupo'] == 'irmao' && e['leitura'] == 1),
  Tipo('iniciando', 'Iniciando conversas', 'ministerio',
      salaB: true, temAjudante: true, pode: (e) => _com(e, 'iniciando')),
  Tipo('cultivando', 'Cultivando o interesse', 'ministerio',
      salaB: true, temAjudante: true, pode: (e) => _com(e, 'revisita')),
  Tipo('discipulos', 'Fazendo discípulos', 'ministerio',
      salaB: true, temAjudante: true, pode: (e) => _com(e, 'discipulos')),
  Tipo('crencas', 'Explicando suas crenças', 'ministerio',
      salaB: true, temAjudante: true, pode: (e) => _com(e, 'crencas')),
  Tipo('discurso', 'Discurso', 'ministerio', salaB: true, pode: (e) => _com(e, 'discurso')),
  Tipo('ministerio', 'Outra parte do ministério', 'ministerio', salaB: true, pode: _ativo),
  Tipo('o_que_diria', 'O que você diria?', 'ministerio',
      pode: (e) => _designadoCom(e, 'o_que_diria')),
  Tipo('vida_crista', 'Parte da vida cristã', 'vida_crista', pode: (e) => _designadoCom(e, 'vida_crista')),
  Tipo('necessidades', 'Necessidades locais', 'vida_crista',
      pode: (e) => _designadoCom(e, 'necessidades_locais') && e['grupo'] == 'anciao'),
  Tipo('estudo_congregacao', 'Estudo bíblico de congregação', 'vida_crista',
      temAjudante: true, rotuloAjudante: 'Leitor', pode: (e) => _designadoCom(e, 'estudo_congregacao')),
];

/// Presidente e orações, para mostrar a "última designação" no seletor (não são partes).
final _tiposFuncao = {
  'presidente': Tipo('presidente', 'Presidente', 'vida_crista', pode: podePresidente),
  'oracao': Tipo('oracao', 'Oração', 'vida_crista', pode: podeOracao),
};

/// Consultas do ranking de Estatísticas: (id, rótulo). O id de uma parte é o id do [Tipo].
/// Quem está apto, pelo cadastro, para a designação de uma consulta do ranking.
bool aptoParaConsulta(String consulta, Map<String, Object?> e) => switch (consulta) {
      'todas' => _ativo(e),
      'presidente' => podePresidente(e),
      'oracao' => podeOracao(e),
      'leitor_estudo' => podeLeitor(e),
      'ajudante' => _com(e, 'ajudante'),
      _ => tipoDe(consulta).pode(e),
    };

final consultasRanking = <(String, String)>[
  ('todas', 'Todas as designações'),
  ('presidente', 'Presidente'),
  ('oracao', 'Oração'),
  for (final t in tipos) (t.id, t.id == 'estudo_congregacao' ? 'Estudo bíblico (dirigente)' : t.nome),
  ('leitor_estudo', 'Leitor do estudo bíblico'),
  ('ajudante', 'Ajudante'),
];

const _tiposAntigos = {'primeira_visita': 'iniciando', 'revisita': 'cultivando', 'estudo': 'discipulos'};

Tipo tipoDe(String id) {
  final funcao = _tiposFuncao[id];
  if (funcao != null) return funcao;
  final novo = _tiposAntigos[id] ?? id;
  return tipos.firstWhere((t) => t.id == novo, orElse: () => tipos.first);
}

/// Modelo inicial para uma semana criada manualmente (a quantidade de partes pode mudar depois).
const modeloSemana = [
  (1, 'tesouros', 'Discurso', 10),
  (2, 'joias', 'Joias espirituais', 10),
  (3, 'leitura', 'Leitura da Bíblia', 4),
  (4, 'iniciando', 'Iniciando conversas', 3),
  (5, 'cultivando', 'Cultivando o interesse', 4),
  (6, 'discipulos', 'Fazendo discípulos', 5),
  (7, 'vida_crista', 'Nossa vida cristã', 15),
  (8, 'estudo_congregacao', 'Estudo bíblico de congregação', 30),
];

/// Trecho de texto de uma publicação (título, parágrafo ou item de lista).
class BlocoTexto {
  final String tipo; // 'h', 'p' ou 'li'
  final String texto;
  BlocoTexto(this.tipo, this.texto);
}

/// Um capítulo/documento de uma publicação.
class DocTexto {
  final String titulo;
  final List<BlocoTexto> blocos;
  DocTexto(this.titulo, this.blocos);
}

/// Parte lida da apostila ou do modelo.
class ParteNova {
  final int numero;
  final String tipo;
  final String titulo;
  final int? minutos;
  final String? descricao;
  ParteNova(this.numero, this.tipo, this.titulo, this.minutos, [this.descricao]);
}

class SemanaNova {
  final DateTime data;
  final String titulo;
  final List<ParteNova> partes;
  SemanaNova(this.data, this.titulo, this.partes);
}

final fmtData = DateFormat('dd/MM/yyyy', 'pt_BR');
final fmtDataCurta = DateFormat('dd/MM/yy', 'pt_BR');
final fmtIso = DateFormat('yyyy-MM-dd');

String dataBr(String? iso) => iso == null ? '' : fmtData.format(DateTime.parse(iso));
String dataBrCurta(String? iso) => iso == null ? '' : fmtDataCurta.format(DateTime.parse(iso));

/// Última vez que alguém foi designado.
class Ultima {
  final String data;
  final String tipo;
  final bool comoAjudante;
  Ultima(this.data, this.tipo, this.comoAjudante);
}

class Db {
  static late Database db;

  /// Configuração: a congregação tem Sala B?
  static final salaB = ValueNotifier<bool>(false);

  /// Tema do app: system, light ou dark.
  static final tema = ValueNotifier<TemaApp>(TemaApp.system);

  /// Dia da semana da reunião (1 = segunda ... 7 = domingo); usado na data do formulário S-89.
  static final diaReuniao = ValueNotifier<int>(3);

  /// Incrementado quando o cadastro de estudantes muda por fora da tela de estudantes.
  static final estudantesAlterados = ValueNotifier<int>(0);

  /// Incrementado quando semanas são importadas fora da tela de semanas.
  static final semanasAlteradas = ValueNotifier<int>(0);

  /// Incrementado quando as instruções (S-38) são importadas.
  static final instrucoesAlteradas = ValueNotifier<int>(0);

  static Future<void> init() async {
    final dir = await getDatabasesPath();
    db = await openDatabase(
      p.join(dir, 'vida_ministerio.db'),
      version: 15,
      onCreate: (d, _) async {
        await _criarTabelas(d);
        await _migrarV2(d);
        await _migrarV3(d);
        await _migrarV4(d);
        await _migrarV5(d);
        await _migrarV6(d);
        await _migrarV7(d);
        await _migrarV8(d);
        await _migrarV9(d);
        await _migrarV11(d);
        await _migrarV12(d);
        await _migrarV13(d);
        await dadosV14(d);
        await _migrarV15(d);
      },
      onUpgrade: (d, antiga, _) async {
        if (antiga < 2) await _migrarV2(d);
        if (antiga < 3) await _migrarV3(d);
        if (antiga < 4) await _migrarV4(d);
        if (antiga < 5) await _migrarV5(d);
        if (antiga < 6) await _migrarV6(d);
        if (antiga < 7) await _migrarV7(d);
        if (antiga < 8) await _migrarV8(d);
        if (antiga < 9) await _migrarV9(d);
        if (antiga < 10) await _migrarV10(d);
        if (antiga < 11) await _migrarV11(d);
        if (antiga < 12) await _migrarV12(d);
        if (antiga < 13) await _migrarV13(d);
        if (antiga < 14) await dadosV14(d);
        if (antiga < 15) await _migrarV15(d);
      },
    );
    await carregarConfig();
  }

  static Future<void> carregarConfig() async {
    salaB.value = await config('sala_b') == '1';
    tema.value = TemaApp.values.asNameMap()[await config('tema')] ?? TemaApp.system;
    diaReuniao.value = int.tryParse(await config('dia_reuniao') ?? '') ?? 3;
  }

  static Future<void> setDiaReuniao(int dia) async {
    await setConfig('dia_reuniao', '$dia');
    diaReuniao.value = dia;
  }

  static Future<void> setTema(TemaApp m) async {
    await setConfig('tema', m.name);
    tema.value = m;
  }

  static Future<void> _migrarV2(Database d) async {
    await d.execute('ALTER TABLE estudantes ADD COLUMN experiente INTEGER DEFAULT 0');
    await d.execute('CREATE TABLE config(chave TEXT PRIMARY KEY, valor TEXT)');
  }

  static Future<void> _migrarV3(Database d) async {
    await d.execute('ALTER TABLE partes ADD COLUMN numero INTEGER');
    await d.execute('ALTER TABLE partes ADD COLUMN minutos INTEGER');
    await d.execute('ALTER TABLE partes ADD COLUMN descricao TEXT');
    await d.execute('ALTER TABLE semanas ADD COLUMN titulo TEXT');
  }

  static Future<void> _migrarV4(Database d) async {
    await d.execute('ALTER TABLE estudantes ADD COLUMN grupo TEXT');
    await d.execute('ALTER TABLE estudantes ADD COLUMN qualificado INTEGER DEFAULT 0');
    await d.execute('ALTER TABLE estudantes ADD COLUMN crencas INTEGER DEFAULT 0');
    await d.execute('ALTER TABLE estudantes ADD COLUMN discurso INTEGER DEFAULT 0');
    await d.execute("UPDATE estudantes SET grupo = CASE sexo WHEN 'M' THEN 'irmao' WHEN 'F' THEN 'irma' END, "
        "crencas = COALESCE(outras, 0), discurso = CASE WHEN sexo = 'M' THEN COALESCE(outras, 0) ELSE 0 END");
    await d.execute('CREATE TABLE instrucoes(id INTEGER PRIMARY KEY AUTOINCREMENT, ordem INTEGER, '
        'titulo TEXT, conteudo TEXT)');
  }

  /// Opção "Estudo bíblico de congregação" (Ancião/Servo). Quem já dirigia por ser
  /// Qualificado continua podendo dirigir.
  static Future<void> _migrarV5(Database d) async {
    await d.execute('ALTER TABLE estudantes ADD COLUMN estudo_congregacao INTEGER DEFAULT 0');
    await d.execute("UPDATE estudantes SET estudo_congregacao = COALESCE(qualificado, 0) WHERE grupo = 'anciao'");
  }

  /// Ancião e servo ministerial viram grupos separados; só o ancião tem "Necessidades locais".
  /// Quem estava em "Ancião/Servo" fica como Ancião (os servos são reclassificados depois)
  /// e continua podendo fazer Necessidades locais, como antes. As partes "Necessidades
  /// locais" já cadastradas ganham o tipo próprio.
  static Future<void> _migrarV6(Database d) async {
    await d.execute('ALTER TABLE estudantes ADD COLUMN necessidades_locais INTEGER DEFAULT 0');
    await d.execute("UPDATE estudantes SET necessidades_locais = 1 WHERE grupo = 'anciao'");
    await d.execute("UPDATE partes SET tipo = 'necessidades' "
        "WHERE tipo = 'vida_crista' AND lower(tema) LIKE '%necessidades locais%'");
  }

  /// Opções Presidente (ancião), Leitor do estudo bíblico e Oração (ancião, servo e irmão),
  /// ligadas para quem já tem o grupo; e o presidente e as orações de cada semana.
  static Future<void> _migrarV7(Database d) async {
    for (final c in ['presidente', 'leitor_estudo', 'oracao']) {
      await d.execute('ALTER TABLE estudantes ADD COLUMN $c INTEGER DEFAULT 0');
    }
    await d.execute("UPDATE estudantes SET leitor_estudo = 1, oracao = 1 WHERE grupo IN ('anciao', 'servo', 'irmao')");
    await d.execute("UPDATE estudantes SET presidente = 1 WHERE grupo = 'anciao'");
    for (final f in funcoesSemana) {
      await d.execute('ALTER TABLE semanas ADD COLUMN ${f.$1} TEXT');
    }
  }

  /// Família: agrupa estudantes da mesma família (dupla permitida entre sexos diferentes).
  static Future<void> _migrarV8(Database d) =>
      d.execute('ALTER TABLE estudantes ADD COLUMN familia TEXT');

  /// Diretrizes da designação automática, já com as do exemplo combinado (dá para mudar tudo depois).
  /// Recusas: quem recusou uma designação, em que semana e em qual parte.
  static Future<void> _migrarV15(Database d) => d.execute('''CREATE TABLE IF NOT EXISTS recusas(
      id INTEGER PRIMARY KEY AUTOINCREMENT, semana_id INTEGER, data TEXT, nome TEXT, tipo TEXT, papel TEXT)''');

  /// Regra "Ajudante só nas partes que faz" (já ligada). Só dados: também roda ao restaurar backup antigo.
  static Future<void> dadosV14(DatabaseExecutor d) =>
      _semearRegras(d, [('ajudante_na_parte', 'Ajudante só nas partes que faz', null, <String>[])]);

  /// Acrescenta no fim da lista as regras que ainda não existem, ligadas.
  static Future<void> _semearRegras(DatabaseExecutor d, List<(String, String, String?, List<String>)> regras) async {
    final ordem = (await d.rawQuery('SELECT COALESCE(MAX(ordem), -1) + 1 AS o FROM diretrizes')).first['o'] as int;
    for (var i = 0; i < regras.length; i++) {
      final (tipo, nome, grupo, etapas) = regras[i];
      if ((await d.query('diretrizes', where: 'tipo = ?', whereArgs: [tipo])).isNotEmpty) continue;
      await d.insert('diretrizes',
          {'ordem': ordem + i, 'tipo': tipo, 'nome': nome, 'ativa': 1, 'etapas': jsonEncode(etapas), 'grupo': grupo});
    }
  }

  /// Atribuição "Partes em Nossa vida cristã": antes valia para todo ancião e servo.
  static Future<void> _migrarV13(Database d) async {
    await d.execute('ALTER TABLE estudantes ADD COLUMN vida_crista INTEGER DEFAULT 0');
    await dadosV13(d);
  }

  /// Parte da v13 que só mexe em dados: também roda ao restaurar um backup mais antigo.
  static Future<void> dadosV13(DatabaseExecutor d) =>
      d.execute("UPDATE estudantes SET vida_crista = 1 WHERE grupo IN ('anciao', 'servo')");

  /// "Qualificado" vira Discurso em Tesouros, Joias e "O que você diria?"; Iniciando e Discípulos
  /// passam a ser atribuições (todos começam marcados). E as três regras novas de designação.
  static Future<void> _migrarV12(Database d) async {
    for (final c in ['discurso_tesouros', 'joias', 'o_que_diria']) {
      await d.execute('ALTER TABLE estudantes ADD COLUMN $c INTEGER DEFAULT 0');
    }
    for (final c in ['iniciando', 'discipulos']) {
      await d.execute('ALTER TABLE estudantes ADD COLUMN $c INTEGER DEFAULT 1');
    }
    await dadosV12(d);
  }

  /// Parte da v12 que só mexe em dados: também roda ao restaurar um backup mais antigo.
  static Future<void> dadosV12(DatabaseExecutor d) async {
    await d.execute("UPDATE estudantes SET discurso_tesouros = COALESCE(qualificado, 0), joias = 1, "
        "o_que_diria = CASE WHEN COALESCE(qualificado, 0) = 1 OR (grupo = 'anciao' AND presidente = 1) THEN 1 ELSE 0 END "
        "WHERE grupo IN ('anciao', 'servo')");
    await _semearRegras(d, [
      ('oracao_exclusiva', 'Oração conta como designação', null, <String>[]),
      ('presidente_sem_diria', 'Presidente não faz "O que você diria?"', null, <String>[]),
      ('grupo_sem_secao', 'Servos sem partes em Nossa vida cristã', 'servo', ['vida_crista']),
    ]);
  }

  static Future<void> _migrarV11(Database d) => d.execute('ALTER TABLE diretrizes ADD COLUMN grupo TEXT');

  static Future<void> _migrarV10(Database d) async {
    await d.execute("UPDATE partes SET tipo = 'o_que_diria' WHERE lower(tema) LIKE '%o que você diria%'");
  }

  static Future<void> _migrarV9(Database d) async {
    await d.execute('CREATE TABLE diretrizes(id INTEGER PRIMARY KEY AUTOINCREMENT, ordem INTEGER, '
        'tipo TEXT NOT NULL, nome TEXT NOT NULL, ativa INTEGER DEFAULT 1, etapas TEXT)');
    final iniciais = [
      ('mais_tempo_parte', 'Há mais tempo sem fazer essa parte', <String>[]),
      ('ciclo', 'Ciclo do ministério', ['iniciando', 'ajudante', 'cultivando', 'ajudante', 'discipulos', 'ajudante']),
      ('nunca_juntos', 'Dupla que nunca fez parte junta', <String>[]),
    ];
    for (var i = 0; i < iniciais.length; i++) {
      final (tipo, nome, etapas) = iniciais[i];
      await d.insert('diretrizes', {'ordem': i, 'tipo': tipo, 'nome': nome, 'ativa': 1, 'etapas': jsonEncode(etapas)});
    }
  }

  // ---------- Configurações ----------

  static Future<String?> config(String chave) async {
    final r = await db.query('config', where: 'chave = ?', whereArgs: [chave]);
    return r.isEmpty ? null : r.first['valor'] as String?;
  }

  static Future<void> setConfig(String chave, String valor) =>
      db.insert('config', {'chave': chave, 'valor': valor}, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<void> setSalaB(bool v) async {
    await setConfig('sala_b', v ? '1' : '0');
    salaB.value = v;
  }

  static Future<void> _criarTabelas(Database d) async {
    await d.execute('''CREATE TABLE estudantes(
      id INTEGER PRIMARY KEY AUTOINCREMENT, nome TEXT NOT NULL UNIQUE,
      batizado INTEGER DEFAULT 0, ativo INTEGER DEFAULT 1, sexo TEXT DEFAULT 'F',
      ajudante INTEGER DEFAULT 0, leitura INTEGER DEFAULT 0, primeira_visita INTEGER DEFAULT 0,
      revisita INTEGER DEFAULT 0, estudo INTEGER DEFAULT 0, outras INTEGER DEFAULT 0,
      sala_a INTEGER DEFAULT 1, sala_b INTEGER DEFAULT 1, obs TEXT)''');
    await d.execute('''CREATE TABLE caracteristicas(
      id INTEGER PRIMARY KEY, descricao TEXT, leitura INTEGER, demonstracao INTEGER,
      discurso INTEGER, detalhes TEXT)''');
    await d.execute('CREATE TABLE semanas(id INTEGER PRIMARY KEY AUTOINCREMENT, data TEXT NOT NULL)');
    await d.execute('''CREATE TABLE partes(
      id INTEGER PRIMARY KEY AUTOINCREMENT, semana_id INTEGER NOT NULL, tipo TEXT NOT NULL,
      ordem INTEGER DEFAULT 0, tema TEXT)''');
    await d.execute('''CREATE TABLE designacoes(
      id INTEGER PRIMARY KEY AUTOINCREMENT, parte_id INTEGER NOT NULL, sala TEXT NOT NULL,
      estudante TEXT, ajudante TEXT, co INTEGER, co_prox INTEGER)''');
    await d.execute('''CREATE TABLE historico(
      id INTEGER PRIMARY KEY AUTOINCREMENT, estudante TEXT NOT NULL, co INTEGER NOT NULL)''');
    await d.execute('CREATE INDEX idx_partes_semana ON partes(semana_id)');
    await d.execute('CREATE INDEX idx_des_parte ON designacoes(parte_id)');
    await d.execute('CREATE INDEX idx_des_est ON designacoes(estudante)');
  }

  // ---------- Semanas ----------

  static Future<List<Map<String, Object?>>> semanas() => db.rawQuery('''
    SELECT s.id, s.data, s.titulo,
      (SELECT COUNT(*) FROM partes p WHERE p.semana_id = s.id) AS partes,
      (SELECT COUNT(*) FROM designacoes d JOIN partes p ON p.id = d.parte_id
        WHERE p.semana_id = s.id AND d.estudante IS NOT NULL AND d.estudante <> '') AS designados
    FROM semanas s ORDER BY s.data DESC''');

  static Future<Map<String, Object?>?> semana(int id) async {
    final r = await db.query('semanas', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  /// Cria a semana com as partes do modelo.
  static Future<int> novaSemana(DateTime data) => db.transaction((t) async {
        final id = await t.insert('semanas', {'data': fmtIso.format(data)});
        await _inserirPartes(t, id, [for (final m in modeloSemana) ParteNova(m.$1, m.$2, m.$3, m.$4)]);
        return id;
      });

  static Future<void> _inserirPartes(Transaction t, int semanaId, List<ParteNova> partes) async {
    for (final p in partes) {
      await t.insert('partes', {
        'semana_id': semanaId, 'tipo': p.tipo, 'ordem': p.numero, 'numero': p.numero,
        'tema': p.titulo, 'minutos': p.minutos, 'descricao': p.descricao,
      });
    }
  }

  /// Importa semanas da apostila. Semanas que já existem são atualizadas,
  /// a não ser que já tenham designações (essas são mantidas como estão).
  static Future<({int novas, int atualizadas, int mantidas})> importarSemanas(List<SemanaNova> lista) async {
    var novas = 0, atualizadas = 0, mantidas = 0;
    await db.transaction((t) async {
      for (final s in lista) {
        final data = fmtIso.format(s.data);
        final ex = await t.query('semanas', where: 'data = ?', whereArgs: [data]);
        if (ex.isEmpty) {
          final id = await t.insert('semanas', {'data': data, 'titulo': s.titulo});
          await _inserirPartes(t, id, s.partes);
          novas++;
          continue;
        }
        final id = ex.first['id'] as int;
        final des = Sqflite.firstIntValue(await t.rawQuery(
            'SELECT COUNT(*) FROM designacoes WHERE parte_id IN (SELECT id FROM partes WHERE semana_id = ?)', [id]));
        if ((des ?? 0) > 0) {
          mantidas++;
          continue;
        }
        await t.delete('partes', where: 'semana_id = ?', whereArgs: [id]);
        await t.update('semanas', {'titulo': s.titulo}, where: 'id = ?', whereArgs: [id]);
        await _inserirPartes(t, id, s.partes);
        atualizadas++;
      }
    });
    return (novas: novas, atualizadas: atualizadas, mantidas: mantidas);
  }

  static Future<void> alterarDataSemana(int id, DateTime data) =>
      db.update('semanas', {'data': fmtIso.format(data)}, where: 'id = ?', whereArgs: [id]);

  static Future<void> excluirSemana(int id) => db.transaction((t) async {
        await t.rawDelete(
            'DELETE FROM designacoes WHERE parte_id IN (SELECT id FROM partes WHERE semana_id = ?)', [id]);
        await t.delete('partes', where: 'semana_id = ?', whereArgs: [id]);
        await t.delete('semanas', where: 'id = ?', whereArgs: [id]);
      });

  static Future<DateTime> proximaData() async {
    final r = await db.rawQuery('SELECT MAX(data) AS d FROM semanas');
    final ult = r.first['d'] as String?;
    if (ult != null) {
      final prox = DateTime.parse(ult).add(const Duration(days: 7));
      final hoje = DateTime.now();
      if (prox.isAfter(hoje.subtract(const Duration(days: 7)))) return prox;
    }
    final hoje = DateTime.now();
    return DateTime(hoje.year, hoje.month, hoje.day + (8 - hoje.weekday) % 7);
  }

  // ---------- Partes ----------

  static Future<List<Map<String, Object?>>> partes(int semanaId) =>
      db.query('partes', where: 'semana_id = ?', whereArgs: [semanaId], orderBy: 'ordem, id');

  /// Insere uma parte na posição [numero] e renumera as seguintes (+1).
  static Future<void> inserirParte(int semanaId, int numero, Map<String, Object?> dados) =>
      db.transaction((t) async {
        await t.rawUpdate(
            'UPDATE partes SET numero = numero + 1, ordem = numero + 1 WHERE semana_id = ? AND numero >= ?',
            [semanaId, numero]);
        await t.insert('partes', {...dados, 'semana_id': semanaId, 'numero': numero, 'ordem': numero});
      });

  /// Posição para uma nova parte no fim: antes do Estudo bíblico de congregação, que é sempre a última.
  static Future<int> posicaoNovaParte(int semanaId) async {
    final ps = await partes(semanaId);
    if (ps.isEmpty) return 1;
    final ultima = ps.last;
    final n = (ultima['numero'] as int?) ?? ps.length;
    return tipoDe(ultima['tipo'] as String).id == 'estudo_congregacao' ? n : n + 1;
  }

  static Future<void> salvarParte(int id, Map<String, Object?> dados) =>
      db.update('partes', {...dados, if (dados['numero'] != null) 'ordem': dados['numero']},
          where: 'id = ?', whereArgs: [id]);

  /// Exclui a parte e renumera as seguintes (-1).
  static Future<void> excluirParte(int id) => db.transaction((t) async {
        final r = await t.query('partes', where: 'id = ?', whereArgs: [id]);
        await t.delete('designacoes', where: 'parte_id = ?', whereArgs: [id]);
        await t.delete('partes', where: 'id = ?', whereArgs: [id]);
        final numero = r.isEmpty ? null : r.first['numero'] as int?;
        if (numero != null) {
          await t.rawUpdate(
              'UPDATE partes SET numero = numero - 1, ordem = numero - 1 WHERE semana_id = ? AND numero > ?',
              [r.first['semana_id'], numero]);
        }
      });

  // ---------- Designações ----------

  static Future<List<Map<String, Object?>>> designacoesDaSemana(int semanaId) => db.rawQuery('''
    SELECT d.* FROM designacoes d JOIN partes p ON p.id = d.parte_id
    WHERE p.semana_id = ? ORDER BY d.sala, d.id''', [semanaId]);

  static Future<void> salvarDesignacao(Map<String, Object?> d) async {
    final id = d['id'];
    if (id == null) {
      await db.insert('designacoes', d);
    } else {
      await db.update('designacoes', d, where: 'id = ?', whereArgs: [id]);
    }
  }

  static Future<void> excluirDesignacao(int id) => db.delete('designacoes', where: 'id = ?', whereArgs: [id]);

  /// Última designação (como estudante ou ajudante) de cada pessoa, antes de [ate].
  static Future<Map<String, Ultima>> ultimas({String? ate}) async {
    final r = await db.rawQuery('''
      SELECT nome, data, tipo, ajud FROM (
        SELECT d.estudante AS nome, s.data, p.tipo, 0 AS ajud FROM designacoes d
          JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id
        UNION ALL
        SELECT d.ajudante, s.data, p.tipo, 1 FROM designacoes d
          JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id
          WHERE d.ajudante IS NOT NULL
      ) WHERE nome IS NOT NULL AND nome <> '' ${ate != null ? 'AND data < ?' : ''}
      ORDER BY data''', [?ate]);
    final m = <String, Ultima>{};
    for (final x in r) {
      m[x['nome'] as String] = Ultima(x['data'] as String, x['tipo'] as String, x['ajud'] == 1);
    }
    return m;
  }

  /// Presidente e orações da semana.
  static Future<void> salvarFuncaoSemana(int semanaId, String coluna, String? nome) {
    assert(funcoesSemana.any((f) => f.$1 == coluna));
    return db.update('semanas', {coluna: nome}, where: 'id = ?', whereArgs: [semanaId]);
  }

  /// Última vez que cada um foi presidente ('presidente') ou fez oração ('oracao'), antes de [ate].
  static Future<Map<String, Ultima>> ultimasFuncao(String funcao, {String? ate}) async {
    final colunas = funcao == 'presidente' ? ['presidente'] : ['oracao_inicial', 'oracao_final'];
    final r = await db.rawQuery('''
      SELECT nome, MAX(data) AS data FROM (
        ${colunas.map((c) => 'SELECT $c AS nome, data FROM semanas').join(' UNION ALL ')}
      ) WHERE nome IS NOT NULL AND nome <> '' ${ate != null ? 'AND data < ?' : ''}
      GROUP BY nome''', [?ate]);
    return {for (final x in r) x['nome'] as String: Ultima(x['data'] as String, funcao, false)};
  }

  // ---------- Estudantes ----------

  static Future<List<Map<String, Object?>>> estudantes() => db.query('estudantes', orderBy: 'nome COLLATE NOCASE');

  static Future<Map<String, Object?>?> estudante(int id) async {
    final r = await db.query('estudantes', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  static Future<int> salvarEstudante(Map<String, Object?> e, {String? nomeAntigo}) async {
    e = {...e};
    final g = e['grupo'] as String?;
    e['sexo'] = sexoDoGrupo(g);
    // Ancião e servo não têm a opção "Ativo(a)": estão sempre disponíveis para as partes deles.
    if (ehAnciaoOuServo(g)) e['ativo'] = 1;
    final validos = {for (final o in opcoesPorGrupo[g] ?? const <(String, String)>[]) o.$1};
    for (final c in camposQualificacao) {
      if (!validos.contains(c)) e[c] = 0;
    }
    return db.transaction((t) async {
      final id = e['id'] as int?;
      if (id == null) return t.insert('estudantes', e);
      await t.update('estudantes', e, where: 'id = ?', whereArgs: [id]);
      final novo = e['nome'] as String;
      if (nomeAntigo != null && nomeAntigo != novo) {
        await t.update('designacoes', {'estudante': novo}, where: 'estudante = ?', whereArgs: [nomeAntigo]);
        await t.update('designacoes', {'ajudante': novo}, where: 'ajudante = ?', whereArgs: [nomeAntigo]);
        await t.update('historico', {'estudante': novo}, where: 'estudante = ?', whereArgs: [nomeAntigo]);
        for (final f in funcoesSemana) {
          await t.update('semanas', {f.$1: novo}, where: '${f.$1} = ?', whereArgs: [nomeAntigo]);
        }
      }
      return id;
    });
  }

  static Future<void> excluirEstudante(int id) => db.delete('estudantes', where: 'id = ?', whereArgs: [id]);

  /// Apaga todo o cadastro de estudantes. As designações antigas continuam no histórico.
  static Future<int> excluirTodosEstudantes() => db.delete('estudantes');

  /// Famílias já usadas no cadastro, em ordem alfabética.
  static Future<List<String>> familias() async => [
        for (final r in await db.rawQuery("SELECT DISTINCT TRIM(familia) AS f FROM estudantes "
            "WHERE familia IS NOT NULL AND TRIM(familia) <> '' ORDER BY f COLLATE NOCASE"))
          r['f'] as String,
      ];

  // ---------- Estatísticas ----------

  /// Linhas (nome, data da semana) de cada consulta do ranking.
  static String _linhasRanking(String consulta) {
    const des = 'FROM designacoes d JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id';
    switch (consulta) {
      case 'presidente':
        return 'SELECT presidente AS nome, data FROM semanas';
      case 'oracao':
        return 'SELECT oracao_inicial AS nome, data FROM semanas UNION ALL SELECT oracao_final, data FROM semanas';
      case 'ajudante':
        return "SELECT d.ajudante AS nome, s.data $des WHERE p.tipo <> 'estudo_congregacao'";
      case 'leitor_estudo':
        return "SELECT d.ajudante AS nome, s.data $des WHERE p.tipo = 'estudo_congregacao'";
      case 'todas':
        return [
          'SELECT presidente AS nome, data FROM semanas',
          _linhasRanking('oracao'),
          'SELECT d.estudante, s.data $des',
          'SELECT d.ajudante, s.data $des',
        ].join(' UNION ALL ');
    }
    final ids = [consulta, for (final a in _tiposAntigos.entries) if (a.value == consulta) a.key];
    return "SELECT d.estudante AS nome, s.data $des WHERE p.tipo IN (${ids.map((i) => "'$i'").join(',')})";
  }

  /// Quem mais fez a designação [consulta] (ver [consultasRanking]) entre as semanas de [de] a [ate]
  /// (datas ISO; null = sem limite). Mais vezes primeiro; empate em ordem alfabética.
  static Future<List<(String, int)>> ranking(String consulta, {String? de, String? ate}) async {
    assert(consultasRanking.any((c) => c.$1 == consulta));
    final r = await db.rawQuery('''
      SELECT TRIM(nome) AS nome, COUNT(*) AS n FROM (${_linhasRanking(consulta)})
      WHERE nome IS NOT NULL AND TRIM(nome) <> '' ${de != null ? 'AND data >= ?' : ''} ${ate != null ? 'AND data <= ?' : ''}
      GROUP BY TRIM(nome) ORDER BY n DESC, nome COLLATE NOCASE''', [?de, ?ate]);
    return [for (final x in r) (x['nome'] as String, x['n'] as int)];
  }

  /// Põe os estudantes na família (null tira da família).
  static Future<void> definirFamilia(List<int> ids, String? familia) async {
    if (ids.isEmpty) return;
    await db.update('estudantes', {'familia': familia},
        where: 'id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
    estudantesAlterados.value++;
  }

  static Future<Set<String>> nomesCadastrados() async =>
      (await db.query('estudantes', columns: ['nome'])).map((e) => (e['nome'] as String).toLowerCase()).toSet();

  /// Importa novos estudantes só pelo nome: todos entram ativos, sem grupo e sem qualificações
  /// (grupo e opções são definidos depois). Retorna quantos foram inseridos.
  static Future<int> importarEstudantes(List<String> nomes) async {
    var n = 0;
    await db.transaction((t) async {
      for (final nome in nomes) {
        final id = await t.insert('estudantes', {'nome': nome, 'ativo': 1, 'sexo': null, 'grupo': null},
            conflictAlgorithm: ConflictAlgorithm.ignore);
        if (id > 0) n++;
      }
    });
    return n;
  }

  /// Exclui os estudantes escolhidos. As designações antigas continuam no histórico.
  static Future<void> excluirEstudantes(List<int> ids) => db.transaction((t) async {
        for (final id in ids) {
          await t.delete('estudantes', where: 'id = ?', whereArgs: [id]);
        }
      });

  /// Quantas vezes [nome] foi presidente e fez oração.
  static Future<({int presidente, int oracao})> contagemFuncoes(String nome) async {
    final r = (await db.rawQuery('''
      SELECT COALESCE(SUM(presidente = ?1), 0) AS p,
        COALESCE(SUM(oracao_inicial = ?1), 0) + COALESCE(SUM(oracao_final = ?1), 0) AS o
      FROM semanas''', [nome])).first;
    return (presidente: r['p'] as int, oracao: r['o'] as int);
  }

  static Future<List<Map<String, Object?>>> historicoEstudante(String nome) => db.rawQuery('''
    SELECT d.*, s.data, s.id AS semana_id, p.tipo, p.tema,
      CASE WHEN d.estudante = ? THEN 0 ELSE 1 END AS como_ajudante
    FROM designacoes d JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id
    WHERE d.estudante = ? OR d.ajudante = ?
    ORDER BY s.data DESC''', [nome, nome, nome]);

  // ---------- Instruções (S-38) ----------

  /// Substitui as instruções pelas da publicação importada.
  static Future<void> salvarInstrucoes(String titulo, List<DocTexto> docs) async {
    await db.transaction((t) async {
      await t.delete('instrucoes');
      var ordem = 0;
      for (final d in docs) {
        await t.insert('instrucoes', {
          'ordem': ordem++,
          'titulo': d.titulo,
          'conteudo': jsonEncode([for (final b in d.blocos) [b.tipo, b.texto]]),
        });
      }
    });
    await setConfig('instrucoes_titulo', titulo);
    instrucoesAlteradas.value++;
  }

  static Future<List<Map<String, Object?>>> instrucoes() =>
      db.query('instrucoes', columns: ['id', 'titulo'], orderBy: 'ordem');

  static Future<List<BlocoTexto>> blocosInstrucao(int id) async {
    final r = await db.query('instrucoes', columns: ['conteudo'], where: 'id = ?', whereArgs: [id]);
    if (r.isEmpty) return [];
    return [
      for (final b in jsonDecode(r.first['conteudo'] as String) as List) BlocoTexto(b[0] as String, b[1] as String),
    ];
  }

  // ---------- Formulário S-89 ----------

  /// Designações de estudante (leitura e demonstrações) no intervalo de datas, para o S-89.
  static Future<List<Map<String, Object?>>> designacoesFormulario(String inicio, String fim) {
    final ids = tipos.where((t) => t.salaB).map((t) => "'${t.id}'").join(',');
    return db.rawQuery('''
      SELECT d.id, d.sala, d.estudante, d.ajudante, s.data, s.titulo AS semana_titulo,
             p.numero, p.tema, p.tipo, p.descricao
      FROM designacoes d JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id
      WHERE s.data BETWEEN ? AND ? AND d.estudante IS NOT NULL AND d.estudante <> '' AND p.tipo IN ($ids)
      ORDER BY s.data, p.ordem, d.sala''', [inicio, fim]);
  }

  // ---------- Compartilhar ----------

  static Future<String> textoSemana(int semanaId) async {
    final s = await semana(semanaId);
    final ps = await partes(semanaId);
    final ds = await designacoesDaSemana(semanaId);
    final comSalaB = salaB.value;
    final buf = StringBuffer('*Nossa Vida e Ministério Cristão*\nSemana de ${dataBr(s?['data'] as String?)}\n');
    for (final f in funcoesSemana.take(2)) {
      if (s?[f.$1] != null) buf.write('${f.$2}: ${s![f.$1]}\n');
    }
    for (final p in ps) {
      final t = tipoDe(p['tipo'] as String);
      final tema = (p['tema'] as String?)?.trim();
      final num = p['numero'] != null ? '${p['numero']}. ' : '';
      final min = p['minutos'] != null ? ' (${p['minutos']} min)' : '';
      buf.write('\n*$num${tema != null && tema.isNotEmpty ? tema : t.nome}*$min\n');
      final dsp = ds.where((d) => d['parte_id'] == p['id'] && (comSalaB || d['sala'] == 'A')).toList();
      if (dsp.isEmpty) buf.write('  (sem designação)\n');
      for (final d in dsp) {
        buf.write(comSalaB ? '  Sala ${d['sala']}: ' : '  ');
        buf.write(d['estudante'] ?? '—');
        if (d['ajudante'] != null) {
          buf.write(t.rotuloAjudante == 'Ajudante' ? ' / ${d['ajudante']}' : ' · ${t.rotuloAjudante}: ${d['ajudante']}');
        }
        buf.write('\n');
      }
    }
    if (s?['oracao_final'] != null) buf.write('\nOração final: ${s!['oracao_final']}\n');
    return buf.toString();
  }
}
