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
import 'visual.dart';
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
    return ValueListenableBuilder<TemaApp>(
      valueListenable: Db.tema,
      builder: (_, t, _) => _app(t == TemaApp.areia ? temaAreia() : temaClaro(), temaEscuro(), t.modo),
    );
  }

  Widget _app(ThemeData claro, ThemeData escuro, ThemeMode modo) {
    return MaterialApp(
      title: 'Vida e Ministério',
      debugShowCheckedModeBanner: false,
      theme: claro,
      darkTheme: escuro,
      themeMode: modo,
      themeAnimationCurve: Curves.easeOutCubic,
      builder: (context, child) => FundoAmbiente(child: child!),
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
      // Barra de abas flutuante, de vidro (desfoque real sobre o fundo).
      bottomNavigationBar: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: PainelVidro(
                child: NavigationBar(
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  selectedIndex: _aba,
                  animationDuration: duracaoMola,
                  onDestinationSelected: (i) => setState(() => _aba = i),
                  destinations: [
                    for (final d in _destinos)
                      NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
