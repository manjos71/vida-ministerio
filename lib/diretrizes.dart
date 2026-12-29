import 'dart:convert';
import 'dart:math';

import 'db.dart';

/// Tipos de diretriz que a designação automática sabe aplicar: (id, nome padrão, descrição).
const tiposDiretriz = [
  ('mais_tempo_parte', 'Há mais tempo sem fazer essa parte',
      'Vem primeiro quem está há mais tempo sem fazer o mesmo tipo de parte da vaga '
          '(para ajudante, a última vez como ajudante; para oração, a última oração).'),
  ('mais_tempo_geral', 'Há mais tempo sem nenhuma designação',
      'Vem primeiro quem está há mais tempo sem designação nenhuma, de qualquer tipo.'),
  ('nunca_juntos', 'Dupla que nunca fez parte junta',
      'Para o ajudante: vem primeiro quem nunca fez parte com o estudante; depois, quem fez menos vezes.'),
  ('menos_fez', 'Balanceamento de partes',
      'Nas partes escolhidas, cada um tem prioridade na que fez menos vezes (contando só as que está '
          'apto a fazer): quem fez 3 Iniciando e 1 Cultivando vai primeiro para Cultivando, até as duas '
          'se igualarem. Vale para partes de estudantes e para as de anciãos e servos.'),
  ('familia', 'Família no ministério',
      'No "Faça seu melhor no ministério", o ajudante vem primeiro da família do estudante '
          '(na família, irmão e irmã também podem fazer dupla).'),
  ('ciclo', 'Ciclo de partes',
      'Cada um segue as etapas na ordem e, depois da última, volta para a primeira. '
          'Vem primeiro quem está na vez da etapa da vaga.'),
  ('oracao_exclusiva', 'Oração conta como designação',
      'Regra: quem faz oração não recebe outra parte na mesma semana, e quem tem parte não faz oração. '
          'Desligada, a oração não tira ninguém das partes.'),
  ('presidente_sem_diria', 'Presidente não faz "O que você diria?"',
      'Regra: o presidente da semana não recebe a parte "O que você diria?".'),
  ('grupo_sem_secao', 'Grupo sem partes numa seção',
      'Regra: o grupo escolhido não recebe as partes das seções marcadas (o leitor do estudo bíblico continua).'),
  ('ajudante_na_parte', 'Ajudante só nas partes que faz',
      'Regra: no "Faça seu melhor no ministério", só é ajudante numa parte quem tem a atribuição dessa parte '
          'marcada. Quem está sem "Iniciando conversas" não é ajudante em Iniciando conversas, e assim nas demais. '
          '"Ajudante" também precisa estar marcado.'),
];

/// Diretrizes que são regras: valem sempre que ativas, sem peso; a posição na lista não importa.
const regrasDiretriz = {'oracao_exclusiva', 'presidente_sem_diria', 'grupo_sem_secao', 'ajudante_na_parte'};

/// A regra "Ajudante só nas partes que faz" está ligada.
Future<bool> ajudanteSoNaParte() async =>
    (await carregarDiretrizes()).any((d) => d.ativa && d.tipo == 'ajudante_na_parte');

String descricaoTipoDiretriz(String tipo) => tiposDiretriz.firstWhere((t) => t.$1 == tipo).$3;

/// Etapas que um ciclo pode ter: as partes de estudante e "Ajudante".
List<(String, String)> get etapasCiclo => [
      for (final t in tipos)
        if (t.salaB) (t.id, t.nome),
      ('ajudante', 'Ajudante'),
    ];

/// Partes do "Faça seu melhor no ministério" que a diretriz de balanceamento de partes pode equilibrar.
List<(String, String)> get partesMinisterio => [
      for (final t in tipos)
        if (t.secao == 'ministerio' && t.salaB && t.id != 'ministerio') (t.id, t.nome),
    ];

/// Partes de anciãos e servos que a diretriz de balanceamento de partes pode equilibrar.
List<(String, String)> get partesDesignados => [
      for (final t in tipos)
        if (!t.salaB) (t.id, t.id == 'estudo_congregacao' ? 'Estudo bíblico (dirigente)' : t.nome),
    ];

/// Partes de anciãos e servos que alguém do [grupo] com todas as qualificações pode fazer.
List<String> partesDoGrupo(String grupo) {
  final e = comGrupo({'nome': '', 'ativo': 1}, grupo);
  return [for (final p in partesDesignados) if (tipoDe(p.$1).pode(e)) p.$1];
}

String nomeGrupoDiretriz(String? g) => switch (g) { 'anciao' => 'Anciãos', 'servo' => 'Servos', _ => 'Todos' };

String nomeEtapa(String id) => etapasCiclo.where((e) => e.$1 == id).firstOrNull?.$2 ?? tipoDe(id).nome;

class Diretriz {
  final int? id;
  final String tipo;
  final String nome;
  final bool ativa;

  /// No ciclo: as etapas em ordem (ids de [etapasCiclo]). No balanceamento de partes: as partes equilibradas.
  final List<String> etapas;

  /// Grupo a que o ciclo ou o balanceamento se aplica ('anciao', 'servo'); null = todos.
  final String? grupo;

  const Diretriz(
      {this.id, required this.tipo, required this.nome, this.ativa = true, this.etapas = const [], this.grupo});

  Diretriz copiar({String? nome, bool? ativa, List<String>? etapas, String? Function()? grupo}) => Diretriz(
      id: id,
      tipo: tipo,
      nome: nome ?? this.nome,
      ativa: ativa ?? this.ativa,
      etapas: etapas ?? this.etapas,
      grupo: grupo != null ? grupo() : this.grupo);

  factory Diretriz.doBanco(Map<String, Object?> r) => Diretriz(
        id: r['id'] as int,
        tipo: r['tipo'] as String,
        nome: r['nome'] as String,
        ativa: r['ativa'] == 1,
        etapas: [for (final e in jsonDecode((r['etapas'] as String?) ?? '[]') as List) e as String],
        grupo: r['grupo'] as String?,
      );

  Map<String, Object?> paraBanco() =>
      {'tipo': tipo, 'nome': nome, 'ativa': ativa ? 1 : 0, 'etapas': jsonEncode(etapas), 'grupo': grupo};
}

/// Designação passada de alguém: semana, chave da vaga (ver [chaveVaga]) e com quem fez a dupla.
class Evento {
  final String data;
  final String chave;
  final String? parceiro;
  const Evento(this.data, this.chave, [this.parceiro]);
}

/// Chave que identifica "o mesmo tipo de parte": o tipo da parte para o estudante,
/// 'ajudante' ou 'leitor_estudo' para o ajudante, 'presidente' e 'oracao' para as funções.
String chaveVaga(Tipo t, {bool ajudante = false}) =>
    !ajudante ? t.id : (t.rotuloAjudante == 'Leitor' ? 'leitor_estudo' : 'ajudante');

/// Vaga a preencher: a chave e, se for a vaga do ajudante, quem é o estudante da parte.
class Vaga {
  final String chave;
  final String? estudante;

  /// Família do estudante da parte, na vaga do ajudante.
  final String? familia;

  /// Quem leva a vaga num empate (o presidente, em "O que você diria?").
  final String? preferido;
  const Vaga(this.chave, {this.estudante, this.familia, this.preferido});
}

// ---------- Banco ----------

Future<List<Diretriz>> carregarDiretrizes() async =>
    [for (final r in await Db.db.query('diretrizes', orderBy: 'ordem, id')) Diretriz.doBanco(r)];

Future<void> salvarDiretriz(Diretriz d) async {
  if (d.id != null) {
    await Db.db.update('diretrizes', d.paraBanco(), where: 'id = ?', whereArgs: [d.id]);
    return;
  }
  final ordem = (await Db.db.rawQuery('SELECT COALESCE(MAX(ordem), -1) + 1 AS o FROM diretrizes')).first['o'];
  await Db.db.insert('diretrizes', {...d.paraBanco(), 'ordem': ordem});
}

Future<void> excluirDiretriz(int id) => Db.db.delete('diretrizes', where: 'id = ?', whereArgs: [id]);

/// Grava a prioridade: a primeira da lista é a de maior peso.
Future<void> ordenarDiretrizes(List<int> ids) => Db.db.transaction((t) async {
      for (var i = 0; i < ids.length; i++) {
        await t.update('diretrizes', {'ordem': i}, where: 'id = ?', whereArgs: [ids[i]]);
      }
    });

/// Designações de cada pessoa antes da semana [ate], da mais antiga para a mais recente.
Future<Map<String, List<Evento>>> historicoAte(String ate) async {
  final h = <String, List<Evento>>{};
  void add(String? nome, Evento e) {
    final n = nome?.trim();
    if (n != null && n.isNotEmpty) h.putIfAbsent(n, () => []).add(e);
  }

  for (final r in await Db.db.rawQuery('''
      SELECT s.data, p.tipo, d.estudante, d.ajudante FROM designacoes d
      JOIN partes p ON p.id = d.parte_id JOIN semanas s ON s.id = p.semana_id
      WHERE s.data < ?''', [ate])) {
    final t = tipoDe(r['tipo'] as String);
    final data = r['data'] as String;
    add(r['estudante'] as String?, Evento(data, chaveVaga(t), r['ajudante'] as String?));
    add(r['ajudante'] as String?, Evento(data, chaveVaga(t, ajudante: true), r['estudante'] as String?));
  }
  for (final r in await Db.db.query('semanas', where: 'data < ?', whereArgs: [ate])) {
    final data = r['data'] as String;
    add(r['presidente'] as String?, Evento(data, 'presidente'));
    add(r['oracao_inicial'] as String?, Evento(data, 'oracao'));
    add(r['oracao_final'] as String?, Evento(data, 'oracao'));
  }
  for (final l in h.values) {
    l.sort((a, b) => a.data.compareTo(b.data));
  }
  return h;
}

// ---------- Ordem dos candidatos ----------

/// Distância até a etapa da vaga no ciclo de quem tem o histórico [ev]: 0 = é a vez dele.
/// Fora do ciclo (vaga que não é etapa) todos empatam.
int distanciaNoCiclo(List<String> etapas, String chave, List<Evento> ev) {
  final n = etapas.length;
  final alvos = [for (var i = 0; i < n; i++) if (etapas[i] == chave) i];
  if (alvos.isEmpty) return 0;
  final feitos = [for (final e in ev) if (etapas.contains(e.chave)) e.chave];
  var proxima = 0;
  if (feitos.isNotEmpty) {
    // A mesma etapa pode aparecer mais de uma vez (ex.: Ajudante entre as partes): a anterior desempata.
    final ultima = feitos.last;
    final penultima = feitos.length > 1 ? feitos[feitos.length - 2] : null;
    final posicoes = [for (var i = 0; i < n; i++) if (etapas[i] == ultima) i];
    final pos = posicoes.firstWhere((i) => etapas[(i - 1 + n) % n] == penultima, orElse: () => posicoes.first);
    proxima = (pos + 1) % n;
  }
  return alvos.map((j) => (j - proxima + n) % n).reduce(min);
}

/// Quantas vezes a mais o estudante [e] fez a parte da vaga, em relação à parte (entre as da diretriz
/// e que ele está apto a fazer) que ele menos fez: 0 = é a que ele menos fez.
int vezesAMais(List<String> partes, String chave, Map<String, Object?> e, List<Evento> ev) {
  if (!partes.contains(chave)) return 0;
  int vezes(String id) => ev.where((x) => x.chave == id).length;
  final aptas = [for (final id in partes) if (id == chave || tipoDe(id).pode(e)) vezes(id)];
  return vezes(chave) - aptas.reduce(min);
}

Comparable<Object> _valor(Diretriz d, Vaga v, Map<String, Object?> e, List<Evento> ev) => switch (d.tipo) {
      'mais_tempo_parte' => ev.lastWhere((e) => e.chave == v.chave, orElse: () => const Evento('', '')).data,
      'mais_tempo_geral' => ev.isEmpty ? '' : ev.last.data,
      'nunca_juntos' => v.estudante == null ? 0 : ev.where((e) => e.parceiro == v.estudante).length,
      'ciclo' => distanciaNoCiclo(d.etapas, v.chave, ev),
      // "O que você diria?" é comparada entre as pessoas: vai para quem a fez menos vezes.
      'menos_fez' when v.chave == 'o_que_diria' =>
        d.etapas.contains(v.chave) ? ev.where((x) => x.chave == v.chave).length : 0,
      'menos_fez' => vezesAMais(d.etapas, v.chave, e, ev),
      'familia' => v.chave != 'ajudante' || v.familia == null ? 0 : (familiaDe(e) == v.familia ? 0 : 1),
      _ => 0,
    };

/// Ordena os candidatos (já aptos) para a vaga [v] pelas [diretrizes] ativas, em ordem de prioridade.
/// Em cada diretriz o candidato ganha de 0 (melhor) a 1 (pior), pela posição entre os demais;
/// a primeira diretriz pesa 1, a segunda 1/2, a terceira 1/4... Empate: há mais tempo sem
/// designação nenhuma e, por fim, o nome.
List<Map<String, Object?>> ordenarCandidatos(
  List<Map<String, Object?>> candidatos,
  Vaga v,
  List<Diretriz> diretrizes,
  Map<String, List<Evento>> historico,
) {
  final pontos = {for (final c in candidatos) c['nome'] as String: 0.0};
  List<Evento> ev(String nome) => historico[nome] ?? const [];
  var peso = 1.0;
  for (final d in diretrizes.where((d) => d.ativa && !regrasDiretriz.contains(d.tipo))) {
    // Diretriz de um grupo só compara os do grupo; os demais ficam na média, sem ganhar nem perder.
    final doGrupo = [for (final c in candidatos) if (d.grupo == null || c['grupo'] == d.grupo) c['nome'] as String];
    final valores = {
      for (final c in candidatos)
        if (doGrupo.contains(c['nome'])) c['nome'] as String: _valor(d, v, c, ev(c['nome'] as String)),
    };
    final unicos = valores.values.toSet().toList()..sort();
    if (unicos.length > 1) {
      final ganho = {for (final n in doGrupo) n: peso * unicos.indexOf(valores[n]!) / (unicos.length - 1)};
      final media = ganho.values.reduce((a, b) => a + b) / ganho.length;
      for (final n in pontos.keys) {
        pontos[n] = pontos[n]! + (ganho[n] ?? media);
      }
    }
    peso /= 2;
  }
  String ultima(String n) => ev(n).isEmpty ? '' : ev(n).last.data;
  return [...candidatos]..sort((a, b) {
      final na = a['nome'] as String, nb = b['nome'] as String;
      final c = pontos[na]!.compareTo(pontos[nb]!);
      if (c != 0) return c;
      if (na == v.preferido || nb == v.preferido) return na == v.preferido ? -1 : 1;
      final u = ultima(na).compareTo(ultima(nb));
      return u != 0 ? u : na.compareTo(nb);
    });
}

// ---------- Próxima parte de cada um (aba Listas) ----------

/// Próxima parte indicada para alguém e a diretriz que decidiu (null se nenhuma decidiu).
typedef Proxima = ({String chave, Diretriz? motivo});

/// Partes que [e] pode receber, como chaves de vaga: as do cadastro, e Ajudante (ou Leitor) se marcado.
/// Respeita a regra "Grupo sem partes numa seção". "Outra parte do ministério" fica de fora.
List<String> vagasDe(Map<String, Object?> e, List<Diretriz> diretrizes) {
  bool barrado(Tipo t) => diretrizes.any((d) =>
      d.ativa && d.tipo == 'grupo_sem_secao' && d.grupo == e['grupo'] && d.etapas.contains(t.secao));
  return [
    for (final t in tipos)
      if (t.id != 'ministerio' && t.pode(e) && !barrado(t)) t.id,
    if (e['ajudante'] == 1 && e['grupo'] != null) 'ajudante',
    if (podeLeitor(e)) 'leitor_estudo',
  ];
}

/// A parte que vem a seguir para [e], pelas diretrizes que olham o histórico da própria pessoa
/// (ciclo, balanceamento e "há mais tempo sem fazer essa parte"), na ordem de prioridade.
/// As outras comparam pessoas entre si e não mudam qual parte é a próxima.
Proxima? proximaParte(Map<String, Object?> e, List<Evento> ev, List<Diretriz> diretrizes) {
  final vagas = vagasDe(e, diretrizes);
  if (vagas.isEmpty) return null;
  const pessoais = {'ciclo', 'menos_fez', 'mais_tempo_parte'};
  var restantes = vagas;
  for (final d in diretrizes) {
    if (!d.ativa || !pessoais.contains(d.tipo) || (d.grupo != null && d.grupo != e['grupo'])) continue;
    // Ciclo e balanceamento: as partes que não estão na diretriz ficam depois das que estão.
    Comparable<Object> valor(String v) =>
        d.tipo != 'mais_tempo_parte' && !d.etapas.contains(v) ? 1 << 30 : _valor(d, Vaga(v), e, ev);
    final valores = {for (final v in restantes) v: valor(v)};
    final melhor = valores.values.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
    final empatadas = [for (final v in restantes) if (valores[v]!.compareTo(melhor) == 0) v];
    if (empatadas.length < restantes.length) {
      restantes = empatadas;
      if (restantes.length == 1) return (chave: restantes.single, motivo: d);
    }
  }
  return (chave: restantes.first, motivo: null);
}

/// Nome de uma chave de vaga para mostrar.
String nomeVaga(String chave) => switch (chave) {
      'ajudante' => 'Ajudante',
      'leitor_estudo' => 'Leitor do estudo bíblico',
      'presidente' => 'Presidente',
      'oracao' => 'Oração',
      _ => tipoDe(chave).nome,
    };

// ---------- Recusas ----------

/// Alguém recusou uma designação: fica uma rodada do grupo sem designação nova.
class Recusa {
  final int? id;
  final int? semanaId;
  final String data, nome, tipo, papel;
  const Recusa(this.data, this.nome, this.tipo, this.papel, {this.id, this.semanaId});

  factory Recusa.doBanco(Map<String, Object?> r) => Recusa(
      r['data'] as String, (r['nome'] as String).trim(), r['tipo'] as String, r['papel'] as String,
      id: r['id'] as int?, semanaId: r['semana_id'] as int?);

  /// Ex.: "Iniciando conversas" ou "Ajudante · Iniciando conversas".
  String get descricao {
    final t = tipoDe(tipo);
    return papel == 'ajudante' ? '${t.rotuloAjudante} · ${t.nome}' : t.nome;
  }
}

Future<List<Recusa>> carregarRecusas() async =>
    [for (final r in await Db.db.query('recusas', orderBy: 'data, id')) Recusa.doBanco(r)];

/// A pessoa ([papel] = 'estudante' ou 'ajudante') da designação [d] recusou: grava a recusa e tira o
/// nome da parte (o outro da dupla continua). A vaga fica livre para designar outra pessoa.
Future<void> registrarRecusa(int semanaId, Map<String, Object?> d, String papel) async {
  final nome = (d[papel] as String?)?.trim();
  if (nome == null || nome.isEmpty) return;
  final semana = (await Db.semana(semanaId))!;
  final parte = (await Db.db.query('partes', where: 'id = ?', whereArgs: [d['parte_id']])).first;
  await Db.db.transaction((t) async {
    await t.insert('recusas', {
      'semana_id': semanaId, 'data': semana['data'], 'nome': nome, 'tipo': parte['tipo'], 'papel': papel,
    });
    final outro = papel == 'estudante' ? d['ajudante'] : d['estudante'];
    if (((outro as String?) ?? '').trim().isEmpty) {
      await t.delete('designacoes', where: 'id = ?', whereArgs: [d['id']]);
    } else {
      await t.update('designacoes', {papel: null}, where: 'id = ?', whereArgs: [d['id']]);
    }
  });
}

/// Quem recusou e ainda espera a rodada: a última recusa e quem do grupo ainda não teve parte desde ela.
typedef Aguardando = ({Recusa recusa, List<String> faltam});

/// Depois de recusar, a pessoa fica sem designação nova até todos os outros ativos do grupo dela
/// (que têm alguma parte marcada no cadastro) terem tido uma parte depois da semana da recusa
/// (a rodada começa na semana seguinte; as partes da própria semana não contam).
/// [naSemana]: quem já tem parte na semana que está sendo designada (conta como já teve).
/// Oração e presidência não contam como parte.
/// Última recusa de cada pessoa.
Map<String, Recusa> ultimaRecusa(List<Recusa> recusas) {
  final r = <String, Recusa>{};
  for (final x in recusas) {
    if (r[x.nome] == null || x.data.compareTo(r[x.nome]!.data) >= 0) r[x.nome] = x;
  }
  return r;
}

Map<String, Aguardando> aguardandoRodada(
  List<Map<String, Object?>> estudantes,
  Map<String, List<Evento>> historico,
  List<Recusa> recusas,
  List<Diretriz> diretrizes, {
  Set<String> naSemana = const {},
}) {
  final ultima = ultimaRecusa(recusas);
  final porNome = {for (final e in estudantes) (e['nome'] as String).trim(): e};
  final r = <String, Aguardando>{};
  for (final MapEntry(key: nome, value: recusa) in ultima.entries) {
    final e = porNome[nome];
    final g = e?['grupo'];
    if (e == null || g == null) continue;
    final faltam = [
      for (final o in estudantes)
        if (o['ativo'] == 1 &&
            o['grupo'] == g &&
            (o['nome'] as String).trim() != nome &&
            !naSemana.contains(o['nome']) &&
            vagasDe(o, diretrizes).isNotEmpty &&
            !(historico[(o['nome'] as String).trim()] ?? const <Evento>[])
                .any((ev) => ev.chave != 'oracao' && ev.chave != 'presidente' && ev.data.compareTo(recusa.data) > 0))
          o['nome'] as String,
    ]..sort();
    if (faltam.isNotEmpty) r[nome] = (recusa: recusa, faltam: faltam);
  }
  return r;
}

// ---------- Quem está ficando para trás ----------

/// Pessoa que o grupo está deixando para trás: desde a última designação dela (ou desde sempre, se
/// nunca teve), todos os outros do grupo já foram designados e alguns já repetiram.
class Esquecido {
  final String nome;
  final String grupo;

  /// Semana da última designação dela, ou null se nunca teve.
  final String? ultima;

  /// Quem do grupo já teve duas ou mais designações desde então.
  final List<String> repetiram;
  const Esquecido(this.nome, this.grupo, this.ultima, this.repetiram);
}

/// Confere cada grupo (anciãos, servos, irmãos, irmãs) entre os ativos. A oração não conta como parte.
List<Esquecido> esquecidos(List<Map<String, Object?>> estudantes, Map<String, List<Evento>> historico) {
  final grupos = <String, List<String>>{};
  for (final e in estudantes) {
    final g = e['grupo'] as String?;
    if (e['ativo'] == 1 && g != null) grupos.putIfAbsent(g, () => []).add(e['nome'] as String);
  }
  List<String> partes(String nome) => [for (final ev in historico[nome] ?? const <Evento>[]) if (ev.chave != 'oracao') ev.data];
  final r = <Esquecido>[];
  for (final MapEntry(key: grupo, value: nomes) in grupos.entries) {
    if (nomes.length < 2) continue;
    for (final x in nomes) {
      final datas = partes(x);
      final ultima = datas.isEmpty ? null : datas.reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
      final depois = {
        for (final o in nomes)
          if (o != x) o: partes(o).where((d) => ultima == null || d.compareTo(ultima) > 0).length,
      };
      if (depois.values.every((n) => n >= 1) && depois.values.any((n) => n >= 2)) {
        r.add(Esquecido(x, grupo, ultima, [for (final e in depois.entries) if (e.value >= 2) e.key]..sort()));
      }
    }
  }
  return r..sort((a, b) => a.grupo != b.grupo ? a.grupo.compareTo(b.grupo) : a.nome.compareTo(b.nome));
}

// ---------- Designação automática ----------

/// Foto das designações de uma semana (presidente, orações, estudantes e ajudantes), para desfazer.
class RetratoSemana {
  final int semanaId;
  final Map<String, Object?> funcoes;
  final List<Map<String, Object?>> designacoes;

  /// Recusas registradas na semana: desfazer uma recusa devolve a pessoa e apaga a recusa.
  final List<Map<String, Object?>> recusas;
  const RetratoSemana._(this.semanaId, this.funcoes, this.designacoes, this.recusas);

  static Future<RetratoSemana> tirar(int semanaId) async {
    final semana = (await Db.semana(semanaId))!;
    return RetratoSemana._(
      semanaId,
      {for (final f in funcoesSemana) f.$1: semana[f.$1]},
      [for (final d in await Db.designacoesDaSemana(semanaId)) Map<String, Object?>.from(d)],
      [for (final r in await Db.db.query('recusas', where: 'semana_id = ?', whereArgs: [semanaId])) Map.of(r)],
    );
  }

  /// Volta a semana a como estava na foto. Partes excluídas depois dela não voltam.
  Future<void> restaurar() async {
    final partes = {for (final p in await Db.partes(semanaId)) p['id']};
    final atuais = await Db.designacoesDaSemana(semanaId);
    await Db.db.transaction((t) async {
      for (final d in atuais) {
        await t.delete('designacoes', where: 'id = ?', whereArgs: [d['id']]);
      }
      for (final d in designacoes.where((d) => partes.contains(d['parte_id']))) {
        await t.insert('designacoes', d);
      }
      await t.update('semanas', funcoes, where: 'id = ?', whereArgs: [semanaId]);
      await t.delete('recusas', where: 'semana_id = ?', whereArgs: [semanaId]);
      for (final r in recusas) {
        await t.insert('recusas', r);
      }
    });
  }
}

/// Tira todas as pessoas da semana (presidente, orações, estudantes e ajudantes); as partes ficam.
/// Retorna quantos nomes saíram.
Future<int> limparSemana(int semanaId) async {
  final semana = (await Db.semana(semanaId))!;
  final des = await Db.designacoesDaSemana(semanaId);
  final funcoes = [for (final f in funcoesSemana) f.$1];
  final nomes = [
    for (final c in funcoes) semana[c] as String?,
    for (final d in des) ...[d['estudante'] as String?, d['ajudante'] as String?],
  ].where((n) => (n ?? '').trim().isNotEmpty).length;
  await Db.db.transaction((t) async {
    for (final d in des) {
      await t.delete('designacoes', where: 'id = ?', whereArgs: [d['id']]);
    }
    await t.update('semanas', {for (final c in funcoes) c: null}, where: 'id = ?', whereArgs: [semanaId]);
  });
  return nomes;
}


class ResultadoAutomatico {
  final int preenchidas;

  /// Vagas que ficaram vazias por não haver ninguém apto e livre na semana.
  final List<String> semCandidato;
  const ResultadoAutomatico(this.preenchidas, this.semCandidato);
}

/// Preenche as vagas vazias da semana (presidente, estudantes, ajudantes e orações) seguindo as
/// diretrizes. Só entra quem está apto pelas regras do cadastro. O que já estava designado não muda.
/// Ninguém faz duas partes. As orações são escolhidas por último, de preferência entre quem não
/// tem parte; com a regra "Oração conta como designação", só entre quem não tem.
Future<ResultadoAutomatico> designarSemana(int semanaId) async {
  final semana = (await Db.semana(semanaId))!;
  final data = semana['data'] as String;
  final partes = await Db.partes(semanaId);
  final des = await Db.designacoesDaSemana(semanaId);
  final estudantes = await Db.estudantes();
  final diretrizes = await carregarDiretrizes();
  final historico = await historicoAte(data);
  final porNome = {for (final e in estudantes) e['nome'] as String: e};

  Set<String> nomes(Iterable<String?> l) => l.whereType<String>().where((n) => n.trim().isNotEmpty).toSet();
  // Nas partes: quem já tem parte ou preside. Nas orações: o presidente e quem já ora.
  final naParte = nomes([
    for (final d in des) ...[d['estudante'] as String?, d['ajudante'] as String?],
    semana['presidente'] as String?,
  ]);
  final naFuncao = nomes([for (final f in funcoesSemana) semana[f.$1] as String?]);
  final comParte = nomes([for (final d in des) ...[d['estudante'] as String?, d['ajudante'] as String?]]);
  var presidente = semana['presidente'] as String?;

  bool regra(String tipo) => diretrizes.any((d) => d.ativa && d.tipo == tipo);
  final oracaoExclusiva = regra('oracao_exclusiva');
  bool barrado(Map<String, Object?> e, Tipo t) => diretrizes.any((d) =>
      d.ativa && d.tipo == 'grupo_sem_secao' && d.grupo == e['grupo'] && d.etapas.contains(t.secao));

  var preenchidas = 0;
  final vazias = <String>[];
  // Quem recusou e ainda espera a rodada do grupo não recebe designação nova.
  final aguardando =
      aguardandoRodada(estudantes, historico, await carregarRecusas(), diretrizes, naSemana: comParte).keys.toSet();

  String? escolher(Vaga v, bool Function(Map<String, Object?>) pode, Set<String> ocupados) {
    final aptos = estudantes
        .where((e) => !ocupados.contains(e['nome']) && !aguardando.contains((e['nome'] as String).trim()) && pode(e))
        .toList();
    if (aptos.isEmpty) return null;
    final nome = ordenarCandidatos(aptos, v, diretrizes, historico).first['nome'] as String;
    preenchidas++;
    return nome;
  }

  String? escolherParte(Vaga v, bool Function(Map<String, Object?>) pode) {
    final nome = escolher(v, pode, oracaoExclusiva ? {...naParte, ...naFuncao} : naParte);
    if (nome != null) naParte.add(nome);
    if (nome != null) comParte.add(nome);
    return nome;
  }

  Future<void> funcao(String coluna, String rotulo) async {
    if (((semana[coluna] as String?) ?? '').trim().isNotEmpty) return;
    String? nome;
    if (coluna == 'presidente') {
      nome = escolher(const Vaga('presidente'), podePresidente, {...naParte, ...naFuncao});
      if (nome != null) naParte.add(presidente = nome);
    } else {
      nome = escolher(const Vaga('oracao'), podeOracao, {...naFuncao, ...naParte});
      if (!oracaoExclusiva) nome ??= escolher(const Vaga('oracao'), podeOracao, naFuncao);
    }
    if (nome == null) return vazias.add(rotulo);
    naFuncao.add(nome);
    await Db.salvarFuncaoSemana(semanaId, coluna, nome);
  }

  await funcao('presidente', 'Presidente');
  for (final p in partes) {
    final t = tipoDe(p['tipo'] as String);
    final salas = t.salaB && Db.salaB.value ? ['A', 'B'] : ['A'];
    for (final sala in salas) {
      final d = des.where((x) => x['parte_id'] == p['id'] && x['sala'] == sala).firstOrNull;
      final rotulo = '${p['numero'] != null ? '${p['numero']}. ' : ''}${(p['tema'] as String?) ?? t.nome}'
          '${salas.length > 1 ? ' (sala $sala)' : ''}';
      var estudante = d?['estudante'] as String?;
      var ajudante = d?['ajudante'] as String?;
      bool pode(Map<String, Object?> e) => t.pode(e) && !barrado(e, t);
      if ((estudante ?? '').trim().isEmpty && t.id == 'o_que_diria') {
        // Presidir não impede o presidente de fazer essa parte (a não ser pela regra); outra parte, sim.
        final semPresidente = regra('presidente_sem_diria');
        final livres = {...naParte, if (oracaoExclusiva) ...naFuncao}
          ..removeWhere((n) => !semPresidente && n == presidente && !comParte.contains(n));
        estudante = escolher(Vaga(t.id, preferido: semPresidente ? null : presidente), pode, livres);
        if (estudante != null) naParte.add(estudante);
      }
      if ((estudante ?? '').trim().isEmpty) {
        estudante = escolherParte(Vaga(chaveVaga(t)), pode);
        if (estudante == null) {
          vazias.add(rotulo);
          continue;
        }
      }
      if (t.temAjudante && (ajudante ?? '').trim().isEmpty) {
        final dono = porNome[estudante];
        ajudante = escolherParte(
          Vaga(chaveVaga(t, ajudante: true), estudante: estudante, familia: familiaDe(dono)),
          (e) => podeAjudanteNa(t, dono, e, soNaParte: regra('ajudante_na_parte')),
        );
        if (ajudante == null) vazias.add('$rotulo · ${t.rotuloAjudante.toLowerCase()}');
      }
      if (d == null) {
        await Db.db.insert('designacoes',
            {'parte_id': p['id'], 'sala': sala, 'estudante': estudante, 'ajudante': ajudante});
      } else if (estudante != d['estudante'] || ajudante != d['ajudante']) {
        await Db.db.update('designacoes', {'estudante': estudante, 'ajudante': ajudante},
            where: 'id = ?', whereArgs: [d['id']]);
      }
    }
  }
  for (final f in funcoesSemana.skip(1)) {
    await funcao(f.$1, f.$2);
  }

  return ResultadoAutomatico(preenchidas, vazias);
}
