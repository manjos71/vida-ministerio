/// Versão do app e o que mudou em cada uma ("O que há de novo").
library;

import 'package:flutter/material.dart';

import 'db.dart';
import 'visual.dart';

/// Igual ao `version:` do pubspec.yaml (sem o +build). A versão nova vai no topo de [novidades].
const versaoApp = '3.3.0';

const novidades = <(String versao, String data, List<String> itens)>[
  ('3.3.0', '30/12/2026', [
    'Saiu da semana o aviso de quem está ficando para trás.',
    'Na aba Listas, quem não tem nenhuma parte marcada no cadastro aparece em vermelho: '
        'a designação automática não escolhe essa pessoa até marcar as partes que ela faz.',
    'Atualização no Android corrigida: o app pede a permissão de instalar antes de baixar e, ao voltar '
        'da tela do Android, continua sozinho. Se o arquivo já foi baixado, não baixa de novo.',
  ]),
  ('3.2.0', '29/12/2026', [
    'Botão "Recusou" (pessoa riscada) ao lado de cada designação da semana. A pessoa sai da parte '
        '(o outro da dupla continua) e a vaga fica livre para designar outra.',
    'Quem recusou fica uma rodada sem designação nova: a designação automática só volta a escolher a pessoa '
        'depois que todos do grupo dela tiverem tido uma parte nas semanas seguintes à recusa.',
    'Na aba Listas, quem recusou aparece no fim, em vermelho, com a data da recusa e quantos do grupo ainda '
        'faltam. Depois da rodada, aparece a última recusa.',
    'Ao escolher uma pessoa à mão, quem espera a rodada vai para o fim da lista, com aviso, e o '
        '"Próximo da lista" pula essa pessoa.',
    'O Desfazer da semana também desfaz a recusa.',
  ]),
  ('3.1.0', '29/12/2026', [
    'Nova aba "Listas" em Estudantes, depois de Famílias: escolha Irmãs, Irmãos, Servos ou Anciãos e veja '
        'os ativos de quem está há mais tempo sem designação para quem teve a mais recente.',
    'Cada um mostra a data e qual foi a última designação, e a próxima parte indicada pelas diretrizes '
        '(ciclo, balanceamento e "há mais tempo sem fazer essa parte"), com a diretriz que decidiu.',
  ]),
  ('3.0.0', '10/12/2026', [
    'Visual novo em todo o app, mais limpo e moderno: fonte Inter, cantos arredondados contínuos e '
        'fundo com luz suave.',
    'Barra de abas flutuante de vidro, com desfoque. Cartões translúcidos com borda clara.',
    'Diálogos com o fundo desfocado e entrada suave; telas e toques com animação de mola.',
    'Configurações organizadas em cartões por seção.',
    'Os temas Claro, Escuro e Areia nobre foram refeitos no novo visual.',
  ]),
  ('2.12.0', '10/12/2026', [
    'Atualização automática: ao abrir, o app verifica no GitHub se há versão nova e oferece baixar e instalar '
        '(no tablet, no Windows e no Linux). Também há o botão Configurações → Sobre → Verificar atualização.',
    'No tablet, na primeira vez, o Android pede para permitir que o app instale atualizações.',
    'Novo tema "Areia nobre", em tons de areia e bronze: Configurações → Aparência → Tema. '
        'As outras opções continuam: Sistema, Claro e Escuro.',
  ]),
  ('2.11.0', '06/12/2026', [
    'Importação do PDF da reunião: quem está no cadastro agora entra mesmo sem a atribuição da vaga '
        '(por exemplo, duas iniciantes juntas), com um aviso ⚠. Antes a vaga ficava em branco e a parte '
        'não contava no histórico nem nas estatísticas.',
    'Importar de novo um PDF completa o ajudante que ficou em branco numa importação anterior, '
        'quando o estudante da parte é o mesmo. As outras designações feitas no app não mudam.',
  ]),
  ('2.10.0', '06/12/2026', [
    'Nova regra "Ajudante só nas partes que faz" (já vem ligada): no "Faça seu melhor no ministério", '
        'quem está com Iniciando conversas desmarcado também não é ajudante em Iniciando conversas. '
        'O mesmo vale para Cultivando o interesse, Fazendo discípulos e Explicando suas crenças.',
    'Vale na designação automática, na lista de ajudantes e no botão "Próximo da lista".',
    'A regra fica em Instruções → Diretrizes, com o ícone ⚖, e pode ser desligada.',
    'Backups de versões anteriores restauram com a regra já ligada.',
  ]),
  ('2.9.0', '06/12/2026', [
    'Na semana, os botões Desfazer (seta) e Salvar (disquete) ficam no topo, ao lado da designação automática.',
    'O Desfazer vale para tudo o que muda as designações da semana: designação automática, escolha de uma parte, '
        'presidente, orações e limpar. Ele volta um passo de cada vez.',
    'O disquete confirma as mudanças e encerra o desfazer. Um ponto no disquete avisa que há mudanças não salvas.',
    'O aviso de baixo agora só informa o resultado; não tem mais Desfazer nem Salvar.',
    'Botão "Próximo da lista" (⏭) ao editar uma designação (estudante, ajudante, leitor) e no presidente e nas '
        'orações: troca pela pessoa seguinte, na mesma ordem da lista, pulando quem já está na semana. '
        'A lista completa continua no toque.',
  ]),
  ('2.8.0', '06/12/2026', [
    'Nova atribuição para anciãos e servos: "Partes em Nossa vida cristã". Só quem tem a caixa marcada recebe as '
        'partes dessa seção (Necessidades locais e Estudo bíblico continuam com as atribuições próprias).',
    'Ela começa marcada para todos os anciãos e servos; desmarque quem não deve receber.',
    'Backups das versões 2.6.0 e 2.7.0 restauram com a caixa já marcada para anciãos e servos.',
  ]),
  ('2.7.0', '06/12/2026', [
    'Designação automática: botão Salvar no aviso de baixo. O aviso fica aberto até você escolher Salvar ou Desfazer.',
    'Nova regra "Oração conta como designação": quem faz oração não recebe outra parte na semana (já vem ligada).',
    'Nova regra "Presidente não faz \'O que você diria?\'" (já vem ligada).',
    'Nova regra "Servos sem partes em Nossa vida cristã"; o leitor do estudo bíblico continua podendo ser servo (já vem ligada).',
    'As regras ficam em Instruções → Diretrizes, com o ícone ⚖, e podem ser desligadas.',
    '"Qualificado" virou três atribuições: Discurso em Tesouros, Joias espirituais e "O que você diria?". '
        'Quem era qualificado continua apto para as mesmas partes.',
    'Iniciando conversas e Fazendo discípulos agora são atribuições em todos os grupos (todos começam marcados).',
    'Backups da versão 2.6.0 restauram com essas mudanças já aplicadas.',
  ]),
  ('2.6.0', '05/12/2026', [
    'Versão para computador (Linux e Windows), com os mesmos dados do tablet pelo backup.',
    'Backup e restauração de todos os dados em Configurações → Backup.',
    'Botão para limpar as designações da semana, ao lado da designação automática.',
    'Aviso na semana de quem está ficando para trás: todos do grupo já tiveram parte depois dela e alguém já repetiu.',
    'Estatísticas: no fim do ranking aparecem, em vermelho com (0), os aptos que ainda não fizeram a designação.',
    'Novas diretrizes: ciclo e balanceamento de partes para anciãos e para servos, e família no ministério.',
    '"O que você diria?": parte para o presidente ou outro ancião ou servo qualificado.',
    'Importação do PDF da reunião corrigida quando um cântico tem "Oração" no título.',
    'Este quadro de novidades, com o número da versão.',
  ]),
];

/// Mostra as novidades de todas as versões, a mais nova primeiro.
Future<void> mostrarNovidades(BuildContext context) => mostrarDialogo<void>(
      context: context,
      builder: (ctx) {
        final tt = Theme.of(ctx).textTheme;
        return AlertDialog(
          title: Text('O que há de novo · versão $versaoApp'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (versao, data, itens) in novidades) ...[
                  Text('Versão $versao · $data', style: tt.titleSmall),
                  const SizedBox(height: 6),
                  for (final i in itens)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('•  '),
                        Expanded(child: Text(i)),
                      ]),
                    ),
                  const SizedBox(height: 10),
                ],
              ]),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        );
      },
    );

/// Na primeira abertura de uma versão nova, mostra as novidades uma vez.
Future<void> novidadesSeVersaoNova(BuildContext context) async {
  if (await Db.config('versao_vista') == versaoApp) return;
  await Db.setConfig('versao_vista', versaoApp);
  if (context.mounted) await mostrarNovidades(context);
}
