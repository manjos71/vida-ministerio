/// Backup de todos os dados do app num arquivo JSON, e restauração a partir dele.
library;

import 'dart:convert';

import 'db.dart';
import 'novidades.dart';

class BackupErro implements Exception {
  final String msg;
  BackupErro(this.msg);
}

/// Backup lido e conferido, pronto para restaurar.
class Backup {
  final DateTime? criado;
  final int versao;
  final Map<String, List<Map<String, Object?>>> tabelas;
  const Backup(this.criado, this.versao, this.tabelas);

  int linhas(String tabela) => tabelas[tabela]?.length ?? 0;
}

Future<int> _versao() async => (await Db.db.rawQuery('PRAGMA user_version')).first.values.first as int;

Future<List<String>> _tabelas() async => [
      for (final r in await Db.db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name <> 'android_metadata'"))
        r['name'] as String,
    ];

/// Conteúdo do arquivo de backup: todas as tabelas, com a versão do banco.
Future<String> gerarBackup() async => jsonEncode({
      'app': 'vida_ministerio',
      'versao': await _versao(),
      'versao_app': versaoApp,
      'criado': DateTime.now().toIso8601String(),
      'tabelas': {for (final t in await _tabelas()) t: await Db.db.query(t)},
    });

Backup lerBackup(String texto) {
  final Object? j;
  try {
    j = jsonDecode(texto);
  } catch (_) {
    throw BackupErro('O arquivo não é um backup do app.');
  }
  if (j is! Map || j['app'] != 'vida_ministerio' || j['tabelas'] is! Map) {
    throw BackupErro('O arquivo não é um backup do app.');
  }
  return Backup(
    DateTime.tryParse('${j['criado']}'),
    (j['versao'] as num?)?.toInt() ?? 0,
    {
      for (final e in (j['tabelas'] as Map).entries)
        e.key as String: [for (final r in e.value as List) Map<String, Object?>.from(r as Map)],
    },
  );
}

/// Troca todos os dados pelos do backup. Tabelas que o backup não tem ficam como estão.
Future<void> restaurarBackup(Backup b) async {
  if (b.versao > await _versao()) {
    throw BackupErro('Esse backup é de uma versão mais nova do app. Atualize o app antes de restaurar.');
  }
  final atuais = await _tabelas();
  await Db.db.transaction((t) async {
    for (final tabela in atuais.where(b.tabelas.containsKey)) {
      final colunas = {for (final c in await t.rawQuery('PRAGMA table_info($tabela)')) c['name'] as String};
      await t.delete(tabela);
      for (final r in b.tabelas[tabela]!) {
        await t.insert(tabela, {for (final e in r.entries) if (colunas.contains(e.key)) e.key: e.value});
      }
    }
    // Backup de versão antiga: as conversões de dados das versões seguintes.
    if (b.versao < 12) await Db.dadosV12(t);
    if (b.versao < 13) await Db.dadosV13(t);
    if (b.versao < 14) await Db.dadosV14(t);
  });
  await Db.carregarConfig();
  Db.estudantesAlterados.value++;
  Db.semanasAlteradas.value++;
  Db.instrucoesAlteradas.value++;
}
