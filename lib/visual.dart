/// Sistema visual do app: paletas (Claro, Escuro, Areia nobre), fonte Inter, vidro, cantos
/// contínuos (squircle) e movimento com física de mola.
///
/// Desfoque de verdade (BackdropFilter) só onde compensa: barra de abas e diálogos.
/// Nos cartões das listas o vidro é simulado (translúcido + borda especular + reflexo no topo),
/// para não pesar no tablet.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

// ---------- Tokens ----------

/// Raios concêntricos: o de fora = o de dentro + o espaçamento entre eles.
abstract final class Raio {
  static const pequeno = 10.0;
  static const medio = 14.0;
  static const cartao = 22.0;
  static const dialogo = 30.0;
  static const barra = 28.0;
}

/// Mola calibrada (rígida e bem amortecida): rápida, sem balançar demais.
const molaPadrao = SpringDescription(mass: 0.8, stiffness: 380, damping: 30);

/// Curva tirada da simulação da mola, para usar em animações com duração.
class CurvaMola extends Curve {
  final SpringDescription mola;
  const CurvaMola([this.mola = molaPadrao]);

  @override
  double transformInternal(double t) {
    // A mola assenta em ~0,45 s com esses valores: a animação inteira cobre esse tempo.
    final s = SpringSimulation(mola, 0, 1, 0);
    return s.x(t * 0.45);
  }
}

const curvaMola = CurvaMola();
const duracaoMola = Duration(milliseconds: 450);

OutlinedBorder squircle(double raio, {BorderSide lado = BorderSide.none}) =>
    RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(raio), side: lado);

// ---------- Paletas ----------

/// Cores de vidro e do fundo de cada tema (o ColorScheme cobre o resto).
@immutable
class Vidro extends ThemeExtension<Vidro> {
  /// Preenchimento dos cartões (translúcido).
  final Color cartao;

  /// Preenchimento da barra de abas e dos diálogos (vão sobre o desfoque).
  final Color painel;

  /// Borda especular de 1 px.
  final Color borda;

  /// Reflexo no topo dos painéis.
  final Color reflexo;

  /// Sombra difusa.
  final Color sombra;

  /// Fundo: cor base e as duas manchas de luz ambiente.
  final Color fundo, luz1, luz2;

  const Vidro({
    required this.cartao,
    required this.painel,
    required this.borda,
    required this.reflexo,
    required this.sombra,
    required this.fundo,
    required this.luz1,
    required this.luz2,
  });

  static Vidro of(BuildContext context) => Theme.of(context).extension<Vidro>()!;

  @override
  Vidro copyWith() => this;

  @override
  Vidro lerp(Vidro? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Vidro(
      cartao: l(cartao, other.cartao),
      painel: l(painel, other.painel),
      borda: l(borda, other.borda),
      reflexo: l(reflexo, other.reflexo),
      sombra: l(sombra, other.sombra),
      fundo: l(fundo, other.fundo),
      luz1: l(luz1, other.luz1),
      luz2: l(luz2, other.luz2),
    );
  }
}

const _violeta = Color(0xFF6E56CF);

ColorScheme _claro() => ColorScheme.fromSeed(seedColor: _violeta).copyWith(
      primary: const Color(0xFF5B45C2),
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE9E3FF),
      onPrimaryContainer: const Color(0xFF22125E),
      surface: const Color(0xFFF5F5F7),
      onSurface: const Color(0xFF1C1C1E),
      onSurfaceVariant: const Color(0xFF5C5C66),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF9F9FB),
      surfaceContainer: const Color(0xFFF2F2F5),
      surfaceContainerHigh: const Color(0xFFECECF0),
      surfaceContainerHighest: const Color(0xFFE5E5EA),
      outline: const Color(0xFF8E8E96),
      outlineVariant: const Color(0xFFDCDCE2),
    );

const _vidroClaro = Vidro(
  cartao: Color(0xC7FFFFFF),
  painel: Color(0xB8FFFFFF),
  borda: Color(0x40FFFFFF),
  reflexo: Color(0x66FFFFFF),
  sombra: Color(0x14000000),
  fundo: Color(0xFFF2F2F6),
  luz1: Color(0x336E56CF),
  luz2: Color(0x2638BDF8),
);

ColorScheme _escuro() => ColorScheme.fromSeed(seedColor: _violeta, brightness: Brightness.dark).copyWith(
      primary: const Color(0xFFB4A4F5),
      onPrimary: const Color(0xFF1E1050),
      primaryContainer: const Color(0xFF3B2F72),
      onPrimaryContainer: const Color(0xFFE9E3FF),
      surface: const Color(0xFF0E0E11),
      onSurface: const Color(0xFFF2F2F5),
      onSurfaceVariant: const Color(0xFFA1A1AA),
      surfaceContainerLowest: const Color(0xFF09090B),
      surfaceContainerLow: const Color(0xFF141417),
      surfaceContainer: const Color(0xFF18181B),
      surfaceContainerHigh: const Color(0xFF202024),
      surfaceContainerHighest: const Color(0xFF27272A),
      outline: const Color(0xFF71717A),
      outlineVariant: const Color(0xFF34343A),
    );

const _vidroEscuro = Vidro(
  cartao: Color(0xA618181B),
  painel: Color(0xA618181B),
  borda: Color(0x1AFFFFFF),
  reflexo: Color(0x14FFFFFF),
  sombra: Color(0x66000000),
  fundo: Color(0xFF0B0B0E),
  luz1: Color(0x336E56CF),
  luz2: Color(0x1F0EA5E9),
);

ColorScheme _areia() => ColorScheme.fromSeed(seedColor: const Color(0xFF9C7A4B)).copyWith(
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
    );

const _vidroAreia = Vidro(
  cartao: Color(0xB8FFFBF4),
  painel: Color(0xADFFFAF1),
  borda: Color(0x59FFFFFF),
  reflexo: Color(0x73FFFFFF),
  sombra: Color(0x1A5C4320),
  fundo: Color(0xFFF1E8D8),
  luz1: Color(0x40C9A36A),
  luz2: Color(0x269C7A4B),
);

ThemeData temaClaro() => _tema(_claro(), _vidroClaro);
ThemeData temaEscuro() => _tema(_escuro(), _vidroEscuro);
ThemeData temaAreia() => _tema(_areia(), _vidroAreia);

// ---------- Tema ----------

TextTheme _texto(TextTheme base) {
  TextStyle? t(TextStyle? s, {double? ls, FontWeight? w}) =>
      s?.copyWith(fontFamily: 'Inter', letterSpacing: ls, fontWeight: w);
  return base.copyWith(
    displaySmall: t(base.displaySmall, ls: -0.8, w: FontWeight.w700),
    headlineMedium: t(base.headlineMedium, ls: -0.6, w: FontWeight.w700),
    headlineSmall: t(base.headlineSmall, ls: -0.5, w: FontWeight.w700),
    titleLarge: t(base.titleLarge, ls: -0.4, w: FontWeight.w600),
    titleMedium: t(base.titleMedium, ls: -0.2, w: FontWeight.w600),
    titleSmall: t(base.titleSmall, ls: -0.1, w: FontWeight.w600),
    bodyLarge: t(base.bodyLarge, ls: -0.2),
    bodyMedium: t(base.bodyMedium, ls: -0.1),
    bodySmall: t(base.bodySmall, ls: 0),
    labelLarge: t(base.labelLarge, ls: -0.1, w: FontWeight.w600),
    labelMedium: t(base.labelMedium, ls: 0, w: FontWeight.w500),
    labelSmall: t(base.labelSmall, ls: 0.1, w: FontWeight.w500),
  );
}

ThemeData _tema(ColorScheme cs, Vidro v) {
  final base = ThemeData(useMaterial3: true, colorScheme: cs, fontFamily: 'Inter');
  final texto = _texto(base.textTheme);
  final borda = BorderSide(color: v.borda);
  final suave = cs.onSurface.withValues(alpha: 0.06);
  final botao = WidgetStatePropertyAll(squircle(Raio.medio));
  const preenchimento = WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 14));

  return base.copyWith(
    extensions: [v],
    textTheme: texto,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: v.fundo,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: TransicaoMola(),
      TargetPlatform.linux: TransicaoMola(),
      TargetPlatform.windows: TransicaoMola(),
      TargetPlatform.macOS: TransicaoMola(),
      TargetPlatform.iOS: TransicaoMola(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: texto.titleLarge?.copyWith(color: cs.onSurface, fontSize: 22),
      foregroundColor: cs.onSurface,
    ),
    cardTheme: CardThemeData(
      color: v.cartao,
      surfaceTintColor: Colors.transparent,
      shadowColor: v.sombra,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 5),
      clipBehavior: Clip.antiAlias,
      shape: squircle(Raio.cartao, lado: borda),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: v.painel,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: squircle(Raio.dialogo, lado: borda),
      titleTextStyle: texto.titleLarge?.copyWith(color: cs.onSurface),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: v.painel,
      surfaceTintColor: Colors.transparent,
      shape: squircle(Raio.dialogo, lado: borda),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: cs.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: v.sombra,
      shape: squircle(Raio.medio, lado: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5))),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerLowest),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(squircle(Raio.medio)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: cs.inverseSurface,
      contentTextStyle: texto.bodyMedium?.copyWith(color: cs.onInverseSurface),
      shape: squircle(Raio.medio),
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(shape: botao, padding: preenchimento, elevation: const WidgetStatePropertyAll(0)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ButtonStyle(shape: botao, padding: preenchimento)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        shape: botao,
        padding: preenchimento,
        side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: ButtonStyle(shape: botao)),
    iconButtonTheme: IconButtonThemeData(style: ButtonStyle(shape: WidgetStatePropertyAll(squircle(Raio.pequeno + 2)))),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: botao,
        side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: cs.primary,
      foregroundColor: cs.onPrimary,
      elevation: 2,
      focusElevation: 2,
      hoverElevation: 4,
      highlightElevation: 2,
      shape: squircle(Raio.cartao - 4),
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
      backgroundColor: v.cartao,
      selectedColor: cs.primaryContainer,
      labelStyle: texto.labelLarge?.copyWith(color: cs.onSurface),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: v.cartao,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Raio.medio), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Raio.medio), borderSide: BorderSide(color: cs.outlineVariant)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Raio.medio), borderSide: BorderSide(color: cs.primary, width: 1.5)),
    ),
    listTileTheme: ListTileThemeData(
      shape: squircle(Raio.medio),
      selectedTileColor: cs.primary.withValues(alpha: 0.10),
      selectedColor: cs.primary,
      iconColor: cs.onSurfaceVariant,
      titleTextStyle: texto.bodyLarge?.copyWith(color: cs.onSurface, fontWeight: FontWeight.w500),
      subtitleTextStyle: texto.bodySmall?.copyWith(color: cs.onSurfaceVariant),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      expansionAnimationStyle: const AnimationStyle(curve: curvaMola, duration: duracaoMola),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: ShapeDecoration(color: cs.primary.withValues(alpha: 0.12), shape: const StadiumBorder()),
      labelColor: cs.primary,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: texto.labelLarge,
      unselectedLabelStyle: texto.labelLarge?.copyWith(fontWeight: FontWeight.w500),
      splashBorderRadius: BorderRadius.circular(40),
      labelPadding: const EdgeInsets.symmetric(horizontal: 14),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 62,
      indicatorColor: cs.primary.withValues(alpha: 0.14),
      indicatorShape: const StadiumBorder(),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => texto.labelSmall?.copyWith(
            color: s.contains(WidgetState.selected) ? cs.primary : cs.onSurfaceVariant,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          )),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? cs.primary : cs.onSurfaceVariant)),
    ),
    dividerTheme: DividerThemeData(color: suave, thickness: 1, space: 1),
    tooltipTheme: TooltipThemeData(
      decoration: ShapeDecoration(color: cs.inverseSurface.withValues(alpha: 0.92), shape: squircle(Raio.pequeno)),
      textStyle: texto.labelMedium?.copyWith(color: cs.onInverseSurface),
      waitDuration: const Duration(milliseconds: 400),
    ),
    checkboxTheme: CheckboxThemeData(shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(6))),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: cs.primary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

// ---------- Componentes ----------

/// Fundo do app: cor base com duas manchas suaves de luz (dão o que o vidro mostrar).
class FundoAmbiente extends StatelessWidget {
  final Widget child;
  const FundoAmbiente({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final v = Vidro.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: v.fundo),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
              center: const Alignment(-0.9, -1.1), radius: 1.3, colors: [v.luz1, v.luz1.withValues(alpha: 0)]),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
                center: const Alignment(1.1, 1.0), radius: 1.2, colors: [v.luz2, v.luz2.withValues(alpha: 0)]),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Painel de vidro com desfoque real: borda especular, reflexo no topo e sombra difusa.
class PainelVidro extends StatelessWidget {
  final Widget child;
  final double raio;
  final double desfoque;
  const PainelVidro({super.key, required this.child, this.raio = Raio.barra, this.desfoque = 24});

  @override
  Widget build(BuildContext context) {
    final v = Vidro.of(context);
    final forma = squircle(raio);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: forma,
        shadows: [BoxShadow(color: v.sombra, blurRadius: 24, offset: const Offset(0, 4))],
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(raio),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: desfoque, sigmaY: desfoque),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: squircle(raio, lado: BorderSide(color: v.borda)),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.alphaBlend(v.reflexo.withValues(alpha: v.reflexo.a * 0.35), v.painel), v.painel],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Toque com resposta tátil: o conteúdo encolhe um pouco ao pressionar e volta com mola.
/// Não intercepta o toque (os botões e o InkWell de dentro continuam funcionando).
class Toque extends StatefulWidget {
  final Widget child;
  final double escala;
  const Toque({super.key, required this.child, this.escala = 0.985});

  @override
  State<Toque> createState() => _ToqueState();
}

class _ToqueState extends State<Toque> with SingleTickerProviderStateMixin {
  late final _c = AnimationController.unbounded(vsync: this, value: 1);

  void _ir(double alvo) => _c.animateWith(SpringSimulation(molaPadrao, _c.value, alvo, _c.velocity));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _ir(widget.escala),
        onPointerUp: (_) => _ir(1),
        onPointerCancel: (_) => _ir(1),
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, child) => Transform.scale(scale: _c.value, child: child),
          child: widget.child,
        ),
      );
}

/// Linha divisória entre a lista e o detalhe: some nas pontas.
class Divisoria extends StatelessWidget {
  const Divisoria({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.10);
    return SizedBox(
      width: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [c.withValues(alpha: 0), c, c, c.withValues(alpha: 0)],
            stops: const [0, 0.08, 0.92, 1],
          ),
        ),
      ),
    );
  }
}

/// Transição entre telas: entra deslizando um pouco e aparecendo, com mola.
class TransicaoMola extends PageTransitionsBuilder {
  const TransicaoMola();

  @override
  Duration get transitionDuration => duracaoMola;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final entra = CurvedAnimation(parent: animation, curve: curvaMola, reverseCurve: Curves.easeInCubic);
    final sai = CurvedAnimation(parent: secondaryAnimation, curve: curvaMola);
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.6).animate(sai),
      child: SlideTransition(
        position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(entra),
        child: FadeTransition(opacity: entra, child: FundoAmbiente(child: child)),
      ),
    );
  }
}

/// showDialog com fundo desfocado e entrada com mola (escala + fade). Mesmo uso do showDialog.
Future<T?> mostrarDialogo<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  final rotulo = MaterialLocalizations.of(context).modalBarrierDismissLabel;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: rotulo,
    barrierColor: Colors.transparent,
    useRootNavigator: useRootNavigator,
    transitionDuration: duracaoMola,
    pageBuilder: (ctx, _, _) => SafeArea(child: Builder(builder: builder)),
    transitionBuilder: (ctx, a, _, child) {
      final mola = CurvedAnimation(parent: a, curve: curvaMola, reverseCurve: Curves.easeInCubic);
      return AnimatedBuilder(
        animation: a,
        builder: (_, c) => BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14 * a.value, sigmaY: 14 * a.value),
          child: ColoredBox(color: Colors.black.withValues(alpha: 0.18 * a.value), child: c),
        ),
        child: FadeTransition(
          opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(mola), child: child),
        ),
      );
    },
  );
}
