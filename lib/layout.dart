import 'package:flutter/widgets.dart';

/// Layout mestre-detalhe: lado a lado em telas largas, navegação em telas estreitas.
bool telaLarga(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;
