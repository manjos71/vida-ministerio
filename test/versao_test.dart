import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vida_ministerio/novidades.dart';

void main() {
  test('versão do app = pubspec.yaml e a primeira das novidades', () {
    final pubspec = RegExp(r'^version:\s*([\d.]+)\+\d+', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    expect(versaoApp, pubspec);
    expect(novidades.first.$1, versaoApp);
  });
}
