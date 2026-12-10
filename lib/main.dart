import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'db.dart';
import 'atualizacao.dart';
import 'novidades.dart';
import 'screens/estatisticas.dart';
import 'screens/estudantes.dart';
import 'screens/instrucoes.dart';
import 'screens/configuracoes.dart';
import 'screens/semanas.dart';
import 'screens/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isLinux || Platform.isWindows) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Sem isso o banco iria para .dart_tool na pasta de onde o app foi aberto.
    final env = Platform.environment;
    final base = Platform.isWindows
        ? p.join(env['APPDATA']!, 'Vida e Ministerio')
        : p.join(env['XDG_DATA_HOME'] ?? p.join(env['HOME']!, '.local', 'share'), 'vida-ministerio');
    await Directory(base).create(recursive: true);
    await databaseFactory.setDatabasesPath(base);
  }
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await initializeDateFormatting('pt_BR');
  await Db.init();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData tema(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5B4B8A), brightness: b),
          useMaterial3: true,
        );
    return ValueListenableBuilder<TemaApp>(
      valueListenable: Db.tema,
      builder: (_, t, _) => _app(t == TemaApp.areia ? (_) => temaAreia : tema, t.modo),
    );
  }

  Widget _app(ThemeData Function(Brightness) tema, ThemeMode modo) {
    return MaterialApp(
      title: 'Vida e Ministério',
      debugShowCheckedModeBanner: false,
      theme: tema(Brightness.light),
      darkTheme: tema(Brightness.dark),
      themeMode: modo,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const SplashScreen(),
    );
  }
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _aba = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await novidadesSeVersaoNova(context);
      if (mounted && !Platform.environment.containsKey('FLUTTER_TEST')) await verificarAoAbrir(context);
    });
  }

  static const _destinos = [
    (Icons.people_outline, Icons.people, 'Estudantes'),
    (Icons.calendar_month_outlined, Icons.calendar_month, 'Semanas'),
    (Icons.leaderboard_outlined, Icons.leaderboard, 'Estatísticas'),
    (Icons.rule_outlined, Icons.rule, 'Instruções'),
    (Icons.settings_outlined, Icons.settings, 'Configurações'),
  ];

  @override
  Widget build(BuildContext context) {
    // Ao ligar/desligar a Sala B, as telas são recriadas para refletir a mudança.
    final corpo = ValueListenableBuilder(
      valueListenable: Db.salaB,
      builder: (_, salaB, _) => IndexedStack(index: _aba, children: [
        EstudantesPage(key: ValueKey('est$salaB')),
        SemanasPage(key: ValueKey('sem$salaB')),
        EstatisticasPage(ativa: _aba == 2),
        const InstrucoesPage(),
        const ConfiguracoesPage(),
      ]),
    );
    return Scaffold(
      body: corpo,
      bottomNavigationBar: NavigationBar(
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: _aba,
        onDestinationSelected: (i) => setState(() => _aba = i),
        destinations: [
          for (final d in _destinos)
            NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
        ],
      ),
    );
  }
}

/// "Areia nobre": tema claro em tons quentes de areia, com bronze nos destaques.
final temaAreia = ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF9C7A4B)).copyWith(
    primary: const Color(0xFF7A5A2B),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFF0DDBB),
    onPrimaryContainer: const Color(0xFF2B1E08),
    secondary: const Color(0xFF8A6D45),
    secondaryContainer: const Color(0xFFEADBC2),
    onSecondaryContainer: const Color(0xFF2E2210),
    tertiary: const Color(0xFF5F7046),
    surface: const Color(0xFFF6EFE3),
    onSurface: const Color(0xFF33291C),
    onSurfaceVariant: const Color(0xFF5E5240),
    surfaceContainerLowest: const Color(0xFFFBF7F0),
    surfaceContainerLow: const Color(0xFFF3EADB),
    surfaceContainer: const Color(0xFFEFE4D2),
    surfaceContainerHigh: const Color(0xFFE9DCC7),
    surfaceContainerHighest: const Color(0xFFE3D4BC),
    outline: const Color(0xFF8E8069),
    outlineVariant: const Color(0xFFD6C8B0),
  ),
);
