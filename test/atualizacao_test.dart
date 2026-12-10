import 'package:flutter_test/flutter_test.dart';
import 'package:vida_ministerio/atualizacao.dart';

void main() {
  test('compara versões número a número', () {
    expect(compararVersoes('2.10.0', '2.9.0'), greaterThan(0));
    expect(compararVersoes('v2.11.0', '2.11.0'), 0);
    expect(compararVersoes('2.11.0', '2.11.1'), lessThan(0));
    expect(compararVersoes('3.0', '2.99.9'), greaterThan(0));
  });

  test('versão publicada: só quando é mais nova e já tem o arquivo da plataforma', () {
    final j = {
      'tag_name': 'v2.12.0',
      'body': 'Novidades',
      'assets': [
        {'name': 'vida-ministerio-2.12.0.apk', 'browser_download_url': 'https://x/a.apk', 'size': 10},
        {'name': 'vida-ministerio_2.12.0_amd64.deb', 'browser_download_url': 'https://x/a.deb', 'size': 5},
      ],
    };
    expect(lerVersaoPublicada(j, '2.11.0', sistema: 'android')!.url, 'https://x/a.apk');
    expect(lerVersaoPublicada(j, '2.11.0', sistema: 'linux')!.arquivo, 'vida-ministerio_2.12.0_amd64.deb');
    expect(lerVersaoPublicada(j, '2.11.0', sistema: 'windows'), isNull); // o .exe ainda não chegou
    expect(lerVersaoPublicada(j, '2.12.0', sistema: 'android'), isNull);
  });
}
