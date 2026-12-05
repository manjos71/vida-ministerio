/// Extrai nomes de participantes de uma página do WhatsApp Web salva (.html)
/// ou de uma conversa exportada (.txt).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class NomeExtraido {
  final String nome;

  /// true quando o "nome" é um número de telefone (contato não salvo).
  final bool telefone;

  /// Grau de confiança: veio de remetente de mensagem ou da lista de participantes.
  final bool provavel;

  /// O WhatsApp só mostrou o primeiro nome (contato salvo); convém completar.
  final bool soPrimeiroNome;

  NomeExtraido(this.nome, {this.telefone = false, this.provavel = false, this.soPrimeiroNome = false});
}

const _ignorar = {
  'você', 'voce', 'you', 'menu', 'pesquisar', 'buscar', 'anexar', 'emoji', 'enviar', 'mensagem de voz',
  'voltar', 'fechar', 'dados do grupo', 'dados do contato', 'whatsapp', 'whatsapp web', 'conversas', 'status',
  'canais', 'comunidades', 'configurações', 'perfil', 'nova conversa', 'mais opções', 'mídia', 'figurinhas',
  'gif', 'apagar', 'arquivadas', 'favoritas', 'silenciar', 'sair do grupo', 'denunciar grupo', 'admin',
  'admin do grupo', 'clique para ver os dados do grupo', 'digite uma mensagem', 'online', 'digitando',
  'ler mais', 'responder', 'encaminhar', 'copiar', 'fixar', 'reagir', 'lido', 'entregue', 'enviada',
  'chamada de voz', 'chamada de vídeo', 'ligar', 'novo grupo', 'mensagens não lidas', 'hoje', 'ontem',
};

String decodificarHtml(String s) => s
    .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)))
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

final _telefone = RegExp(r'^\+?[\d\s().-]{8,}$');
final _naoLetra = RegExp(r"[^\p{L}\s'.-]", unicode: true);
final _espacos = RegExp(r'\s+');
final _maiuscula = RegExp(r'^\p{Lu}', unicode: true);

/// Limpa e valida um candidato. Retorna null se não parecer um nome.
NomeExtraido? _avaliar(String bruto, {required bool provavel}) {
  final s = decodificarHtml(bruto)
      .replaceAll(RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]'), '')
      .replaceAll('\u202f', ' ')
      .replaceFirst(RegExp(r'^\s*~\s*'), '')
      .trim();
  if (s.isEmpty) return null;
  if (_telefone.hasMatch(s)) {
    final dig = s.replaceAll(RegExp(r'\D'), '');
    if (dig.length < 8 || dig.length > 15) return null;
    return NomeExtraido(s.replaceAll(_espacos, ' '), telefone: true);
  }
  final nome = s.replaceAll(_naoLetra, ' ').replaceAll(_espacos, ' ').trim();
  if (nome.length < 2 || nome.length > 60) return null;
  if (_ignorar.contains(nome.toLowerCase())) return null;
  final palavras = nome.split(' ');
  if (palavras.length > 7) return null;
  if (!_maiuscula.hasMatch(nome)) return null;
  // Frases (muitas palavras minúsculas) não são nomes.
  final minusculas = palavras.where((p) => p.length > 3 && !_maiuscula.hasMatch(p)).length;
  if (minusculas > 1) return null;
  return NomeExtraido(nome, provavel: provavel);
}

List<NomeExtraido> extrairNomes(String conteudo) {
  final grupo = _extrairGrupoWhatsAppWeb(conteudo);
  if (grupo != null) return grupo;
  final achados = <String, NomeExtraido>{};
  void add(String bruto, {bool provavel = false}) {
    final n = _avaliar(bruto, provavel: provavel);
    if (n == null) return;
    final chave = n.nome.toLowerCase();
    final ja = achados[chave];
    if (ja == null || (!ja.provavel && n.provavel)) achados[chave] = n;
  }

  // Remetentes de mensagens no WhatsApp Web: data-pre-plain-text="[10:30, 17/11/2026] Nome: "
  for (final m in RegExp(r'data-pre-plain-text="\[[^\]]*\]\s*([^"]+?):\s*"').allMatches(conteudo)) {
    add(m[1]!, provavel: true);
  }
  // Conversa exportada (.txt): "17/11/2026 10:30 - Nome: mensagem"
  for (final m in RegExp(r'^\[?\d{1,2}/\d{1,2}/\d{2,4},?\s+\d{1,2}:\d{2}(?::\d{2})?\]?\s*-?\s*([^:\n]{2,60}):',
          multiLine: true)
      .allMatches(conteudo)) {
    add(m[1]!, provavel: true);
  }
  // Atributos title (lista de participantes, cabeçalho do grupo).
  for (final m in RegExp(r'''title="([^"]{2,2000})"''').allMatches(conteudo)) {
    final v = decodificarHtml(m[1]!);
    final partes = v.split(',');
    if (partes.length >= 3) {
      // Cabeçalho do grupo: "Ana, Bruno, Carla, Você"
      for (final p in partes) {
        add(p, provavel: true);
      }
    } else {
      add(v);
    }
  }
  final lista = achados.values.toList()
    ..sort((a, b) {
      if (a.telefone != b.telefone) return a.telefone ? 1 : -1;
      return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
    });
  return lista;
}


/// Página do WhatsApp Web com um grupo aberto: o cabeçalho da conversa traz todos os
/// membros (contatos salvos só com o primeiro nome) e o painel "Dados do grupo" traz
/// alguns nomes completos. Usa só essas duas fontes e ignora o resto da página.
List<NomeExtraido>? _extrairGrupoWhatsAppWeb(String html) {
  String? cabecalho;
  for (final m in RegExp(r'''title="([^"]{2,20000})"''').allMatches(html)) {
    final partes = decodificarHtml(m[1]!).split(',').map((p) => p.trim()).toList();
    if (partes.length >= 3 && partes.contains('Você') && (cabecalho == null || m[1]!.length > cabecalho.length)) {
      cabecalho = m[1]!;
    }
  }
  final completos = <String>[];
  final ini = html.indexOf('aria-label="Lista de membros');
  if (ini >= 0) {
    var fim = html.indexOf('Ver tudo', ini);
    if (fim < 0) fim = (ini + 300000).clamp(0, html.length);
    for (final m in RegExp(r'''title="([^"]{2,200})"''').allMatches(html.substring(ini, fim))) {
      final n = _avaliar(m[1]!, provavel: true);
      if (n != null && !n.telefone && !completos.contains(n.nome)) completos.add(n.nome);
    }
  }
  if (cabecalho == null && completos.isEmpty) return null;
  // Quem mandou mensagem na conversa também é membro (nome completo ou como salvo).
  for (final m in RegExp(r'data-pre-plain-text="\[[^\]]*\]\s*([^"]+?):\s*"').allMatches(html)) {
    final n = _avaliar(m[1]!, provavel: true);
    if (n != null && !n.telefone && n.nome.contains(' ') && !completos.contains(n.nome)) completos.add(n.nome);
  }

  final resultado = <NomeExtraido>[];
  final usados = <String>{};
  final contagem = <String, int>{};
  void adicionar(NomeExtraido n) {
    final chave = n.nome.toLowerCase();
    final k = (contagem[chave] ?? 0) + 1;
    contagem[chave] = k;
    resultado.add(k == 1
        ? n
        : NomeExtraido('${n.nome} ($k)', telefone: n.telefone, provavel: true, soPrimeiroNome: n.soPrimeiroNome));
  }

  for (final bruto in decodificarHtml(cabecalho ?? '').split(',')) {
    final n = _avaliar(bruto, provavel: true);
    if (n == null) continue;
    if (n.telefone) {
      adicionar(n);
      continue;
    }
    final primeiro = n.nome.split(' ').first;
    final umaPalavra = !n.nome.contains(' ');
    final completo = completos
        .where((c) => !usados.contains(c) && (umaPalavra ? c.split(' ').first == primeiro : c.startsWith(n.nome)))
        .firstOrNull;
    if (completo != null) {
      usados.add(completo);
      adicionar(NomeExtraido(completo, provavel: true));
    } else {
      adicionar(NomeExtraido(n.nome, provavel: true, soPrimeiroNome: umaPalavra));
    }
  }
  for (final c in completos.where((c) => !usados.contains(c))) {
    adicionar(NomeExtraido(c, provavel: true));
  }
  resultado.sort((a, b) {
    if (a.telefone != b.telefone) return a.telefone ? 1 : -1;
    return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
  });
  return resultado;
}

/// Converte o arquivo escolhido em texto, conforme o formato:
/// .html/.htm, .mhtml/.mht (página salva pelo Chrome), .txt ou .zip (conversa exportada).
String textoDoArquivo(String nome, Uint8List bytes) {
  final n = nome.toLowerCase();
  if (n.endsWith('.zip') || (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b)) {
    final zip = ZipDecoder().decodeBytes(bytes);
    final txt = zip.files.where((f) => f.isFile && f.name.toLowerCase().endsWith('.txt')).toList();
    final htm = zip.files.where((f) => f.isFile && RegExp(r'\.(html?|mhtml?)$').hasMatch(f.name.toLowerCase()));
    return [
      for (final f in [...txt, ...htm]) textoDoArquivo(f.name, f.readBytes()!),
    ].join('\n');
  }
  final bruto = latin1.decode(bytes, allowInvalid: true);
  if (n.endsWith('.mhtml') || n.endsWith('.mht') || bruto.startsWith('From:') || bruto.contains('Content-Location:')) {
    return _decodificarMhtml(bruto);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// MHTML: as partes HTML vêm em quoted-printable (ex.: =C3=A9, quebras "=\n").
String _decodificarMhtml(String bruto) {
  final semQuebras = bruto.replaceAll(RegExp(r'=\r?\n'), '');
  final bytes = <int>[];
  for (var i = 0; i < semQuebras.length; i++) {
    final c = semQuebras.codeUnitAt(i);
    if (c == 0x3d && i + 2 < semQuebras.length) {
      final h = int.tryParse(semQuebras.substring(i + 1, i + 3), radix: 16);
      if (h != null) {
        bytes.add(h);
        i += 2;
        continue;
      }
    }
    bytes.add(c & 0xff);
  }
  return utf8.decode(bytes, allowMalformed: true);
}
