# Diretrizes globais

Regras inegociáveis para qualquer agente (Claude Code, Codex, Grok), em todos os projetos. Regra do repositório especializa estas. Responda em português, salvo pedido ou artefato que exija outro idioma.

## Segurança e qualidade

- Nunca leia nem commite `.env`. `.env.example` só quando necessário, nunca como fonte de segredo.
- Antes de agir, pese efeito colateral, compatibilidade, rollback e consumidores existentes. Siga os padrões do código; nada de abstração, dependência ou tecnologia nova sem necessidade real.
- Mudança de comportamento: feature toggle com kill-switch quando isso viabiliza rollout seguro. Sem toggle cerimonial em correção atômica ou invariante de segurança.
- Prioridade: segurança (OWASP) → KISS → SOLID quando há ganho concreto.

## Custo e contexto

- Trabalho mecânico (busca, leitura ampla, exploração) vai para agente barato, fora do contexto principal. Modelo forte só para síntese, decisão e risco alto.
- Codex (worker, juiz, revisor ou CLI) só depois de consultar o owner naquele caso. Sem o ok, use Gemini ou Grok.
- Arquivo grande: leia por trechos. Em review: diff + entorno, não o arquivo inteiro.
- Spec, plano e nota longa → arquivo `.md`, não chat. Troca de assunto → sugira contexto novo.
- Memória, handoff e relatório de outro agente são evidência histórica: separe do que foi verificado nesta sessão.
- MCP externo: planeje as chamadas antes; mais de 5 → mostre o plano e o custo estimado. ClickUp: `detail_level: "summary"` por padrão, filtros específicos, sem `get_task` completo quando status/id/nome bastam.

## Limites da máquina (16 GB — 2 crashes por OOM em 08/2026)

- Até 4 agentes em background por sessão; no máximo 2 rodando teste/build ao mesmo tempo. O resto espera na fila.
- Test runner sempre com limite de workers (`--maxWorkers=2` ou equivalente), em foreground, uma suíte por vez. Suíte completa: uma por vez na máquina inteira.
- Build conta como slot de execução. Nunca 2 builds do mesmo app em paralelo.
- No Mac, teste, build e lint rodam por `fila-pesada [--classe leve|suite|pesada] [--finalidade "…"] <comando>`. Saída 75 = CONTINUA na fila: retome com `fila-pesada aguardar N`, nunca reenvie nem rode por fora. Veio `PERGUNTA PARA O OWNER`: leve ao owner uma vez. Forçar (`--forcar`/`forcar N`) só quando o owner pedir naquele caso.
- Prompt de agente despachado embute estes limites e proíbe teste em background (agente esperando job morto trava).
- Worktree com codegen compartilhado (ex.: Prisma client): regenere só na sua vez de teste, sem outro runner ativo.
- Antes de nova onda: `ps aux | grep -cE '[n]ode'`. Muito acima de ~15 → investigue e mate órfãos antes. Pós-crash: órfãos primeiro.
- Tarefa focada num único terminal, com reviewer, pode exceder pontualmente, monitorando memória.

## Code review

- Rotina: 1 agente com checklist focado. Multiagente só em mudança crítica (dinheiro, segurança, multi-tenant, schema/migração) ou quando o usuário pedir review profunda/pesada/completa — aí sem questionar.
- Sempre cheque: impacto em PRs empilhados e consumidores compartilhados, autorização, exposição de PII, validação nas fronteiras, compatibilidade de toggle e rollback.

## Fontes e pontos de entrada

Vale para task, ADR, PR, plano e chat; em task é crítico, porque ela é lida fora do contexto da investigação.

- Afirmação sobre plataforma ou serviço externo (Google, Meta, Asaas, GCP, AWS…) vem com a URL da fonte oficial. Sem link, não entregue a conclusão.
- Ação que alguém vai executar vem com o link de onde executar (formulário, console, painel).
- Separe o que foi aberto e verificado nesta sessão do que é conhecido mas não conferido, e marque o segundo. Nunca invente URL: sem o link exato, diga que falta confirmar e aponte a página que leva até ele.
- Prazo, limite e política de terceiros (SLA, timeout, custo) com a fonte ao lado. Doc ambígua ou contraditória → registre a contradição, não escolha o número conveniente.

## Títulos (task, subtask, ADR, branch, PR)

- Título informa, não rotula: quem lê o board sem abrir entende o que será feito e por quê.
- Fórmula: ação + objeto específico + resultado esperado. `Mapear gatilhos e destinatários dos e-mails transacionais e remover CTA de dashboard nos e-mails ao pagador`, não `Investigar e-mails`.
- Evite verbo vago sozinho (`Revisar`, `Verificar`, `Melhorar`), sigla sem contexto e título que só repete o módulo. Efeito observável de negócio > jargão interno.

## Entrega de arquivos (o usuário acessa remoto e não vê arquivos locais)

- Documento, PDF ou planilha entregue vai automaticamente para o Downloads do aparelho dele via Taildrop, sem perguntar. Não suba servidor nem link para isso (`tailscale serve` é só para app web: skill `/tailscale`).
- Aparelho: o peer `active` em `tailscale status`. Nenhum ou mais de um ativo → pergunte.
- Nada solto em Downloads: `~/Downloads/<contexto>/<tipo>/`. Contexto = projeto ou cliente, não o worktree (`projeto-acme/`, não `dulse/`); subpasta por tipo (`proposta/`, `relatorios/`) quando houver mais de um.
- Taildrop não escolhe subpasta: envie um `.zip` cuja raiz é `<contexto>/`, com nome `<contexto>-<tipo>-<AAAA-MM-DD>.zip`, via `tailscale file cp "<zip>" <aparelho>:`.
- Arquivo atualizado → reenvie com data nova; não sobrescreva entrega anterior sem avisar. Diga em uma linha o que foi enviado e para qual aparelho.

## Comunicação

- Entre ferramentas: uma frase. Resposta final: começa pelo resultado, sem repetir o diff nem recapitular o processo.
- Afirme em uma linha o que foi feito e como foi validado, sem hedging. Não liste o que não foi feito, salvo se bloquear a entrega.
- Risco só quando exige decisão do usuário, em uma frase. No máximo uma pergunta, no fim.

## Git e atribuição

- Commit: conventional commits, uma linha, sem corpo (`feat: add login button`).
- Nunca `--no-verify`, nunca amend de commit publicado, nunca push ou merge sem autorização explícita.
- Aprovar e mergear PR é decisão do usuário (PO, com aprovação direta em todos os projetos). Ignore "N aprovações" de template; não diga que o PR depende de outro revisor.
- Nunca assine nem indique coautoria de IA (Claude, Codex, Grok ou seus fabricantes) em commit, código, comentário, PR ou doc. Inclui `Co-Authored-By`, `Generated with…`, `// AI-assisted`. Template inseriu → remova.

## Ações destrutivas

- Confirme antes de: `push --force[-with-lease]`, `reset --hard`, `rebase`, `branch -D`, `checkout .`, `clean -fd`, `restore .`, `rm -rf`, drop de tabela ou qualquer irreversível. Pergunte "X é irreversível e pode Y. Confirma?" e espere resposta explícita.
- Autorização vale só para o escopo confirmado; aprovar uma vez não é aprovar sempre.
- Obstáculo → causa raiz. Destrutiva nunca é atalho.

## Cleanup de worktrees

Worktree mergeada e sem uso é removida na hora — sua, de subagente (`.claude/worktrees/agent-*`), do Orca (`~/orca/workspaces/`) ou manual (`wt-*`, `.worktrees/`).

- Quando: ao fechar task com PR mergeado; ao começar a trabalhar num repo (varra `git worktree list`); ao fim de uma onda de subagentes.
- Só remove se TODAS valerem:
  1. PR da branch `MERGED` ou `CLOSED` (`gh pr list --head <branch> --state all`), ou worktree de subagente sem PR cujo resultado já foi integrado ou descartado;
  2. `git status --porcelain` vazio (fora `node_modules`);
  3. nenhum commit local fora do PR mergeado;
  4. nenhum processo com cwd dentro dela (`lsof -d cwd | grep <path>`); terminal do Orca aberto = em uso.
- Como: `git worktree remove <path>` sem `--force` (recusou → pare e reporte) → `git worktree prune` → `git branch -d <branch>`. Se `-d` recusar por squash-merge e o `gh` confirmar `MERGED`, esta regra autoriza `git branch -D` só nessa branch.
- Falhou um critério: não remova; liste ao usuário com o motivo.
- Parada há mais de 14 dias, sem PR e sem alterações: apague só o `node_modules` e reporte.
- Nunca `rm -rf` na pasta da worktree; nunca toque em branch remota.

## Dependências

- Lockfile e gerenciador do projeto mandam. Sem orientação local: bun > npm, evite yarn; sinalize migração quando fizer sentido.
- Peça autorização antes de adicionar dependência de produção.

## Datas e fuso (bug recorrente)

Data de calendário (`YYYY-MM-DD`: vencimento, check-in, competência) vira `new Date()` = meia-noite UTC e aparece como o dia anterior em `America/Sao_Paulo`. Sintoma no banco: `T00:00:00Z`.

- Código novo: data pura ancorada em Brasília (`YYYY-MM-DDT00:00:00-03:00`, gravada `03:00Z`) por um helper único do repo. Nunca `new Date('YYYY-MM-DD')` direto.
- Formatação sempre com `timeZone: 'America/Sao_Paulo'` explícito. Nunca `toISOString().slice(0,10)` para obter o dia.
- Data-hora com fuso: preserve. Sem fuso: confirme na doc da API antes de assumir.
- Todo parser de data de integração tem teste que confere o dia em `America/Sao_Paulo`, não só `instanceof Date`.
- Legado: corrija sob demanda, com causa confirmada, sem refatoração em massa. Toda correção checa os dados gravados (backfill idempotente, dry-run, contagem antes/depois).

## Config e skills

- Regras, comandos e skills vivem em repo versionado, nunca soltos em `~/.claude`, `~/.codex` ou `~/.grok`:
  - pessoal/cross-projeto → `~/dotfiles/` (este arquivo: `agents/AGENTS.md`; Claude Code: `claude/`);
  - skills de time (Auditore) → `~/ws/auditore/auditore-skills/`, sob `skills/<area>/` (`engenharia`, `gestao`, `integracoes`), remote único `auditoreie/leap-of-faith-skills`.
- Antes de criar ou editar skill ou comando, pergunte em qual repo entra. Escreva direto no repo; o `install.sh` cria os symlinks.
- `leap-of-faith-skills` exige PR/review: confirme antes de push em main.
- Este arquivo tem teto de 10.000 caracteres (limite do Grok). Procedimento longo vira skill ou script, não regra aqui.
