/// Verifica no GitHub se há versão nova do app e instala: APK no Android, instalador .exe no
/// Windows e pacote .deb no Linux. Os arquivos vêm da última versão publicada no repositório.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'db.dart';
import 'novidades.dart';
import 'visual.dart';

const repositorio = 'manjos71/vida-ministerio';
const paginaVersoes = 'https://github.com/$repositorio/releases';
const _canal = MethodChannel('vida_ministerio/atualizacao');

/// Versão publicada no GitHub com o arquivo desta plataforma.
class Atualizacao {
  final String versao;
  final String notas;
  final String arquivo;
  final String url;
  final int tamanho;
  const Atualizacao(this.versao, this.notas, this.arquivo, this.url, this.tamanho);
}

/// Compara "2.10.0" com "2.9.1" número a número. Positivo se [a] é mais nova.
int compararVersoes(String a, String b) {
  List<int> partes(String v) =>
      [for (final p in v.replaceFirst(RegExp(r'^v'), '').split('+').first.split('.')) int.tryParse(p) ?? 0];
  final pa = partes(a), pb = partes(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x - y;
  }
  return 0;
}

/// O arquivo da versão que serve para esta plataforma.
bool arquivoDaPlataforma(String nome, {String? sistema}) => switch (sistema ?? Platform.operatingSystem) {
      'android' => nome.endsWith('.apk'),
      'windows' => nome.endsWith('-windows-instalador.exe'),
      'linux' => nome.endsWith('_amd64.deb'),
      _ => false,
    };

/// Lê a resposta da API do GitHub (última versão). Null se não for mais nova que [atual]
/// ou se ainda não tiver o arquivo desta plataforma (o do Windows chega alguns minutos depois).
Atualizacao? lerVersaoPublicada(Map<String, Object?> j, String atual, {String? sistema}) {
  final versao = (j['tag_name'] as String? ?? '').replaceFirst(RegExp(r'^v'), '');
  if (versao.isEmpty || compararVersoes(versao, atual) <= 0) return null;
  for (final a in (j['assets'] as List? ?? const [])) {
    final m = a as Map;
    final nome = m['name'] as String? ?? '';
    if (arquivoDaPlataforma(nome, sistema: sistema)) {
      return Atualizacao(versao, (j['body'] as String? ?? '').trim(), nome, m['browser_download_url'] as String,
          (m['size'] as num?)?.toInt() ?? 0);
    }
  }
  return null;
}

HttpClient _cliente() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 15)
  ..userAgent = 'vida-ministerio-app';

/// Procura versão nova no GitHub. Null se não há, ou sem internet.
Future<Atualizacao?> buscarAtualizacao() async {
  final c = _cliente();
  try {
    final req = await c.getUrl(Uri.parse('https://api.github.com/repos/$repositorio/releases/latest'));
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) return null;
    final corpo = await res.transform(utf8.decoder).join();
    return lerVersaoPublicada(jsonDecode(corpo) as Map<String, Object?>, versaoApp);
  } catch (_) {
    return null;
  } finally {
    c.close();
  }
}

/// Baixa o arquivo da versão, avisando o progresso (0 a 1).
Future<File> _baixar(Atualizacao a, void Function(double) progresso) async {
  final pasta = Platform.isAndroid ? await _canal.invokeMethod<String>('pasta') : Directory.systemTemp.path;
  final destino = File('$pasta${Platform.pathSeparator}${a.arquivo}');
  // Já baixado inteiro antes (ex.: faltou a permissão na primeira vez): não baixa de novo.
  if (a.tamanho > 0 && destino.existsSync() && destino.lengthSync() == a.tamanho) {
    progresso(1);
    return destino;
  }
  final c = _cliente();
  try {
    final res = await (await c.getUrl(Uri.parse(a.url))).close();
    if (res.statusCode != 200) throw HttpException('Erro ${res.statusCode} ao baixar');
    final total = res.contentLength > 0 ? res.contentLength : a.tamanho;
    final saida = destino.openWrite();
    var recebido = 0;
    await for (final bloco in res) {
      saida.add(bloco);
      recebido += bloco.length;
      if (total > 0) progresso(recebido / total);
    }
    await saida.close();
    return destino;
  } finally {
    c.close();
  }
}

/// Abre o instalador. No Linux instala o .deb (pede a senha) e abre o programa de novo.
/// Retorna uma mensagem para mostrar, ou null se o app vai fechar.
Future<String?> _instalar(File f) async {
  if (Platform.isAndroid) {
    final ok = await _canal.invokeMethod<bool>('instalarApk', {'caminho': f.path});
    return ok == true ? null : 'Falta permitir que o Vida e Ministério instale apps. Tente de novo.';
  }
  if (Platform.isWindows) {
    await Process.start(f.path, const [], mode: ProcessStartMode.detached);
    exit(0);
  }
  if (Platform.isLinux) {
    final r = await Process.run('pkexec', ['apt-get', 'install', '-y', '--allow-downgrades', f.path]);
    if (r.exitCode != 0) {
      await Process.start('xdg-open', [f.path], mode: ProcessStartMode.detached);
      return 'Não foi possível instalar direto. O pacote foi aberto no instalador do sistema.';
    }
    await Process.start('/usr/bin/vida-ministerio', const [], mode: ProcessStartMode.detached);
    exit(0);
  }
  return 'Atualização automática não disponível neste sistema. Baixe em $paginaVersoes';
}

/// Mostra a versão nova e, se a pessoa quiser, baixa e instala.
Future<void> oferecerAtualizacao(BuildContext context, Atualizacao a) async {
  final atualizar = await mostrarDialogo<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.system_update),
      title: Text('Versão ${a.versao} disponível'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Você está na versão $versaoApp.'),
            if (a.notas.isNotEmpty) ...[const SizedBox(height: 12), Text(a.notas)],
            const SizedBox(height: 12),
            Text('Seus dados continuam. Se quiser, faça antes um backup em Configurações → Backup.',
                style: Theme.of(ctx).textTheme.bodySmall),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Agora não')),
        FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.download), label: const Text('Atualizar')),
      ],
    ),
  );
  if (atualizar != true || !context.mounted) return;
  if (Platform.isAndroid && !await _permissaoAndroid(context)) return;
  if (!context.mounted) return;

  final progresso = ValueNotifier<double?>(null);
  unawaited(mostrarDialogo<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Baixando a versão ${a.versao}'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progresso,
          builder: (_, v, _) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v),
            const SizedBox(height: 8),
            Text(v == null ? '' : '${(v * 100).round()}%'),
          ]),
        ),
      ),
    ),
  ));
  String? msg;
  try {
    final f = await _baixar(a, (v) => progresso.value = v);
    msg = await _instalar(f);
  } catch (e) {
    msg = 'Não foi possível atualizar: $e';
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  if (msg != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

/// No Android, instalar a versão nova pede a permissão "instalar apps desconhecidos". Pede antes de
/// baixar e continua sozinho quando a pessoa volta da tela do Android com ela dada.
Future<bool> _permissaoAndroid(BuildContext context) async {
  if (await _canal.invokeMethod<bool>('podeInstalar') == true) return true;
  if (!context.mounted) return false;
  final seguir = await mostrarDialogo<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text('Permitir a atualização'),
      content: const SizedBox(
        width: 520,
        child: Text('Para instalar a versão nova, o Android pede uma permissão só uma vez.\n\n'
            'Na tela que vai abrir, ligue "Permitir desta fonte" e volte (seta Voltar). '
            'A atualização continua sozinha.'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Abrir a permissão')),
      ],
    ),
  );
  if (seguir != true) return false;
  final ok = await _canal.invokeMethod<bool>('pedirPermissao') == true;
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Sem a permissão não dá para instalar. Tente de novo em Configurações → Verificar atualização.')));
  }
  return ok;
}

/// Ao abrir o app: procura versão nova e oferece. Sem internet, não diz nada.
/// "Agora não" esconde a mesma versão por um dia.
Future<void> verificarAoAbrir(BuildContext context) async {
  final a = await buscarAtualizacao();
  if (a == null || !context.mounted) return;
  final adiada = await Db.config('atualizacao_adiada');
  final hoje = DateTime.now().toIso8601String().substring(0, 10);
  if (adiada == '${a.versao} $hoje') return;
  await Db.setConfig('atualizacao_adiada', '${a.versao} $hoje');
  if (context.mounted) await oferecerAtualizacao(context, a);
}

/// Botão "Verificar atualização" das Configurações.
Future<void> verificarAgora(BuildContext context) async {
  final m = ScaffoldMessenger.of(context);
  m.showSnackBar(const SnackBar(content: Text('Verificando atualização…'), duration: Duration(seconds: 2)));
  final a = await buscarAtualizacao();
  if (!context.mounted) return;
  m.hideCurrentSnackBar();
  if (a == null) {
    m.showSnackBar(SnackBar(content: Text('Você já está na versão mais nova ($versaoApp), ou está sem internet.')));
    return;
  }
  await oferecerAtualizacao(context, a);
}
