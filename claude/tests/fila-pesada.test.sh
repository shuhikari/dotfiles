#!/bin/bash
# Testes da fila-pesada com comandos `sleep` e medições simuladas.
# Não toca na fila real (estado e trava antiga em diretório temporário).
# Uso: bash claude/tests/fila-pesada.test.sh
# shellcheck disable=SC2016  # os `sh -c '...'` expandem no processo filho
# shellcheck disable=SC2086  # números de bilhete e pids do próprio teste
# shellcheck source-path=SCRIPTDIR source=fila-pesada.lib.sh
. "$(dirname "$0")/fila-pesada.lib.sh"
cd "$RAIZ" || exit 1

novo admissao
"$FILA" sleep 0.2 2> "$T/err"; st=$?
ok "admite e sai 0" igual $st 0
ok "avisa a vez obtida" tem "$T/err" "vez obtida"
ok "classe padrão é suite (1,7 GB)" tem "$T/err" "classe suite, custo 1,7 GB"
ok "o bilhete fica concluído" igual "$(est 1)" concluido
ok "trava antiga liberada" test ! -e "$T/trava-antiga"

novo memoria
sim disponivel_mb 2000
ok "suite com 2000 MB fica esperando e diz quanto há e precisa" barrado "disponível 2,0 GB, preciso de 2,7 GB" sleep 0.1
"$FILA" --classe leve sleep 0.1 2> "$T/err2"; st=$?
ok "leve cabe nos mesmos 2000 MB" igual $st 0
sim disponivel_mb 4000
ok "pesada não cabe em 4000 MB (precisa 4,3 GB)" barrado "preciso de 4,3 GB" --classe pesada sleep 0.1
( sleep 1; echo 8000 > "$T/sim/disponivel_mb" ) &
"$FILA" --classe pesada sleep 0.1 2> "$T/err4"; st=$?
ok "espera e entra quando a memória volta" igual $st 0
wait

novo classes
inferida() { "$FILA" "$@" 2>&1 | grep -o 'classe [a-z]*' | head -n 1; }
mkdir -p "$T/bin"
for c in bun eslint tsc; do printf '#!/bin/sh\nexit 0\n' > "$T/bin/$c"; chmod +x "$T/bin/$c"; done
velho=$PATH; PATH="$T/bin:$PATH"
ok "tsc é pesada" igual "$(inferida tsc -p x)" "classe pesada"
ok "bun run build é pesada" igual "$(inferida bun run build)" "classe pesada"
ok "bun run lint é pesada" igual "$(inferida bun run lint)" "classe pesada"
ok "eslint . é pesada" igual "$(inferida eslint .)" "classe pesada"
ok "eslint de um arquivo é suite" igual "$(inferida eslint a.ts)" "classe suite"
ok "bun test é suite" igual "$(inferida bun test)" "classe suite"
PATH=$velho

novo pressao
sim pressao 2
ok "nível 2 não admite suite e cita o motivo" barrado "pressure_level 2" sleep 0.1
ok "nível 2 não admite pesada" barrado "pressure_level 2" --classe pesada sleep 0.1
"$FILA" --classe leve sleep 0.1 2>/dev/null; st=$?
ok "nível 2 admite leve que cabe, sem outro nosso rodando" igual $st 0
sim disponivel_mb 1400
ok "nível 2 não afrouxa a margem para o leve" barrado "aguardando memória\|pressure_level" --classe leve sleep 0.1
sim disponivel_mb 8000; sim ocioso_seg 900; sim pressao 1
enviar sleep 8; outro=$N; ate no_estado $outro rodando
sim pressao 2
ok "nível 2 não admite leve com outro nosso rodando" barrado "pressure_level 2" --classe leve sleep 0.2
cancela $outro
sim pressao 4
ok "nível 4 para tudo, inclusive leve" barrado "pressure_level 4" --classe leve sleep 0.1
sim pressao 2; sim ocioso_seg 0
enviar --classe suite sleep 0.3; na_frente=$N
FILA_ACOMPANHAR_SEG=20 "$FILA" --classe leve sleep 0.1 2>/dev/null; st=$?
ok "no nível 2 a suite na frente não barra o leve" igual $st 0
cancela $na_frente

novo local-um-por-vez
# A só termina depois que B mostrar quem está na frente
"$FILA" sh -c "echo ini-A >> $T/log; i=0; while [ ! -e $T/solta ] && [ \$i -lt 600 ]; do sleep 0.2; i=\$((i+1)); done; echo fim-A >> $T/log" 2>/dev/null & a=$!
ate grep -q ini-A "$T/log"
"$FILA" sh -c "$(marcado B 0.2)" 2> "$T/errB" & b=$!
ate grep -q "em execução: #1" "$T/errB"
: > "$T/solta"
wait $a $b
ok "B só começa depois de A" igual "$(seq_log)" "ini-A fim-A ini-B fim-B"
ok "mensagem diz quem está na frente" tem "$T/errB" "em execução: #1"
"$FILA" sh -c 'sleep 0.3; ps -o nice= -p $$' > "$T/nice" 2>/dev/null
base=$(ps -o nice= -p $$ | tr -d ' '); local_nice=$((base + 19)); [ $local_nice -le 20 ] || local_nice=20
ok "perfil local roda com nice 19" igual "$(tr -d ' ' < "$T/nice")" $local_nice

novo remoto-dois-por-vez
sim ocioso_seg 900
# A só termina depois que C foi barrado; B, depois que C terminou
ate_tem() { echo "i=0; while ! grep -q $1 $T/log && [ \$i -lt 300 ]; do sleep 0.2; i=\$((i+1)); done"; }
"$FILA" --classe leve sh -c "echo ini-A >> $T/log; $(ate_tem solta-A); echo fim-A >> $T/log" 2>/dev/null & a=$!
ate grep -q ini-A "$T/log"
"$FILA" --classe leve sh -c "echo ini-B >> $T/log; $(ate_tem fim-C); echo fim-B >> $T/log" 2>/dev/null & b=$!
ate grep -q ini-B "$T/log"
"$FILA" --classe leve sh -c "$(marcado C 0.2)" 2> "$T/errC" & c=$!
ate grep -q "limite 2" "$T/errC"
echo solta-A >> "$T/log"
wait $a $b $c
sed -i '' '/^solta-A$/d' "$T/log"
ok "A e B juntos, C espera" igual "$(seq_log)" "ini-A ini-B fim-A ini-C fim-C fim-B"
ok "C foi barrado pelo limite 2" tem "$T/errC" "já com 2 em execução (limite 2)"
"$FILA" sh -c 'sleep 0.3; ps -o nice= -p $$' > "$T/nice" 2>/dev/null
ok "perfil remoto não baixa prioridade" igual "$(tr -d ' ' < "$T/nice")" "$base"
: > "$T/log"
FILA_MAX_SIMULTANEOS=1 "$FILA" sh -c "$(marcado A 1)" 2>/dev/null & a=$!
esperar_arquivo "$T/log"
FILA_MAX_SIMULTANEOS=1 "$FILA" sh -c "$(marcado B 0.1)" 2>/dev/null & b=$!
wait $a $b
ok "variável reduz o limite para 1" igual "$(seq_log)" "ini-A fim-A ini-B fim-B"
sim ocioso_seg 0
FILA_MAX_SIMULTANEOS=5 "$FILA" status > "$T/st"
ok "variável não aumenta o limite" tem "$T/st" "perfil: local.*até 1 por vez"

novo reserva-do-outro
sim ocioso_seg 900; sim disponivel_mb 3500
"$FILA" sleep 4 2>/dev/null & a=$!
ate no_estado 1 rodando
ok "desconta o que o outro ainda pode crescer" barrado "reserva dos outros 1,7 GB" sleep 0.1
sim arvore_mb 1741
mkdir -p "$T/outro"; (cd "$T/outro" && "$FILA" sleep 0.1 2>/dev/null); st=$?
ok "com o outro já no pico, o segundo entra" igual $st 0
wait $a

novo ordem-de-chegada
sim disponivel_mb 8000
"$FILA" sh -c "$(marcado A 2)" 2>/dev/null & a=$!
esperar_arquivo "$T/log"
"$FILA" --classe suite sh -c "$(marcado B 0.2)" 2>/dev/null & b=$!
sleep 0.5
"$FILA" --classe leve sh -c "$(marcado C 0.2)" 2>/dev/null & c=$!
sleep 0.5
sim disponivel_mb 1200   # nem B nem C cabem
sleep 3
ok "sem memória para ninguém, B e C esperam" igual "$(seq_log)" "ini-A fim-A"
"$FILA" status > "$T/st"
ok "status lista os dois esperando, B antes de C" igual "$(awk '/^esperando/{e=1;next} /^[^ ]/{e=0} e && /^  #/' "$T/st" | awk '{print $2}' | tr '\n' ' ')" "suite leve "
sim disponivel_mb 8000
wait $a $b $c
ok "roda na ordem A B C" igual "$(seq_log)" "ini-A fim-A ini-B fim-B ini-C fim-C"

novo passa-quem-cabe
sim disponivel_mb 3000   # pesada precisa de 4404 MB; leve, de 1434
"$FILA" --classe pesada sh -c "$(marcado A 0.2)" 2> "$T/errA" & a=$!
sleep 1
"$FILA" --classe leve sh -c "$(marcado B 0.2)" 2>/dev/null; st=$?
ok "o próximo que cabe passa na frente de quem só espera memória" igual "$st $(seq_log)" "0 ini-B fim-B"
sleep 1
"$FILA" status > "$T/st"
ok "status diz que aguarda memória e quantos passaram" tem "$T/st" "aguardando memória; já passaram na frente: 1"
ok "a mensagem de espera diz o mesmo" tem "$T/errA" "fila-pesada: aguardando memória; já passaram na frente: 1"
"$FILA" --classe leve sleep 0.1 2>/dev/null
sleep 1
ok "a contagem acumula" tem "$T/errA" "já passaram na frente: 2"
sim pressao 4
ok "passagem respeita o pressure_level" barrado "pressure_level 4"
sim pressao 1
echo "900001 1 900001 node /r/node_modules/.bin/jest" > "$T/sim/ps"
ok "passagem respeita teste de fora" barrado "por fora da fila"
: > "$T/sim/ps"
sleep 60 & dono=$!
mkdir "$T/trava-antiga"; echo $dono > "$T/trava-antiga/pid"
ok "passagem respeita a trava antiga" barrado "trava da fila antiga"
rm -rf "$T/trava-antiga"; kill $dono; wait $dono 2>/dev/null
: > "$T/log"
"$FILA" --classe leve sh -c "$(marcado C 8)" 2>/dev/null & c=$!
esperar_arquivo "$T/log"
ok "passagem respeita o limite do perfil" barrado "já com 1 em execução (limite 1)"
wait $c
sim disponivel_mb 8000
wait $a; st=$?
ok "o grande roda quando a memória volta" eval "[ $st = 0 ] && grep -q fim-A '$T/log'"

novo remoto-guarda-alterna
sim ocioso_seg 900; sim disponivel_mb 3000; sim antifome_seg 0; sim guarda_seg 12
enviar --classe pesada sleep 0.2; grande=$N
ate test -s "$(bil $grande)/remoto"
marca=$(cat "$(bil $grande)/remoto")
ate_seg() { while [ $(( $(date +%s) - marca )) -lt "$1" ]; do sleep 0.3; done; }
ate_seg 1
ok "1ª janela: ninguém passa" barrado "vez guardada para #$grande"
ok "o grande é avisado de que ninguém mais passa" ate grep -q "ninguém mais passa" "$(bil $grande)/motivo"
ate_seg 13
FILA_ACOMPANHAR_SEG=8 "$FILA" --classe leve sleep 0.1 2>/dev/null; st=$?
ok "janela liberada: quem cabe passa" igual $st 0
ate_seg 25
ok "3ª janela: guarda de novo (alterna)" barrado "vez guardada para #$grande"
sim ocioso_seg 0
"$FILA" --classe leve sleep 0.1 2>/dev/null; st=$?
ok "local: a passagem continua liberada" igual $st 0
sim disponivel_mb 8000
ok "o grande roda quando a memória volta" ate no_estado $grande concluido
ok "prazo de 10 min e janelas de 15 min por padrão" eval "tem '$FILA' '^ANTIFOME_SEG=600$' && tem '$FILA' '^GUARDA_SEG=900$'"

novo avaliacao-na-entrada
sim disponivel_mb 8000
"$FILA" sleep 0.1 2>"$T/err"
ok "diz que cabe agora" tem "$T/err" "avaliação do pedido 1: cabe agora"
ok "cabendo, não faz pergunta" nao_tem "$T/err" "PERGUNTA PARA O OWNER"
sim disponivel_mb 2000; sim testes_mb 1500
enviar sleep 0.2
ok "diz que cabe quando os testes terminarem" tem "$T/enviar" "cabe quando os testes atuais terminarem"
ok "sem pergunta nesse caso" nao_tem "$T/enviar" "PERGUNTA"
cancela $N
sim disponivel_mb 2000; sim testes_mb 0
u=$(id -u)
cat > "$T/sim/apps_ps" <<EOF
10 1 $u /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
11 10 $u /Applications/Google Chrome.app/Contents/Frameworks/Helper --type=renderer
20 1 $u /Applications/Slack.app/Contents/MacOS/Slack
30 1 $u /Applications/Orca.app/Contents/MacOS/Orca
31 30 $u /usr/local/bin/claude -p x
32 31 $u node /x/mcp.js
40 1 0 /System/Library/CoreServices/WindowServer
50 1 $u /Applications/Ghostty.app/Contents/MacOS/ghostty
51 50 $u /usr/local/bin/codex
60 1 $u node /x/servidor.js
EOF
cat > "$T/sim/apps_top" <<EOF
10 300M
11 500M
20 400M
30 900M
31 700M
32 100M+
40 1G
50 600M
51 200M
60 450M
EOF
enviar --finalidade "validar o login com TOKEN=vazou9" sleep 0.3; n=$N
ok "diz que é grande demais e quanto falta" tem "$T/enviar" "grande demais para a memória de hoje, faltam 0,7 GB"
ok "agrupa por aplicativo" tem "$T/enviar" "0,8 GB  Google Chrome$"
ok "Orca e agentes não são sugeríveis" tem "$T/enviar" "Orca e agentes (não sugerível: Orca/agente)"
ok "processo do sistema não é sugerível" tem "$T/enviar" "WindowServer (não sugerível: sistema)"
ok "terminal que abriga agente não é sugerível" tem "$T/enviar" "Ghostty (não sugerível: abriga agentes)"
ok "diz o que sozinho cobre a falta" tem "$T/enviar" "Sozinho cobre a falta: Google Chrome (0,8 GB)$"
ok "avisa sobre comprimida e swap" tem "$T/enviar" "comprimida ou em swap"
ok "pergunta pronta com comando, finalidade e falta" eval "tem '$T/enviar' 'PERGUNTA PARA O OWNER' && tem '$T/enviar' \"Quero rodar 'sleep 0.3'.*para: validar o login com TOKEN=\*\*\*\" && tem '$T/enviar' 'Faltam 0,7 GB de memória. Você pode fechar Google Chrome'"
FILA_ACOMPANHAR_SEG=1 "$FILA" aguardar $n 2>"$T/err"
FILA_ACOMPANHAR_SEG=0 "$FILA" sleep 0.3 2>"$T/err2"
ok "a pergunta não se repete ao consultar nem ao juntar" eval "nao_tem '$T/err' 'PERGUNTA' && nao_tem '$T/err2' 'PERGUNTA'"
"$FILA" status > "$T/st" 2>/dev/null
ok "status mostra a finalidade, sem segredo" eval "tem '$T/st' 'finalidade: validar o login' && nao_tem '$T/st' vazou9"
sim disponivel_mb 8000
ok "sem resposta, roda assim que couber" ate no_estado $n concluido
sim disponivel_mb 1500
cat > "$T/sim/apps_top" <<EOF
10 300M
20 400M
30 900M
EOF
enviar --classe pesada sleep 0.3
ok "diz quando nem somando cobre" tem "$T/enviar" "Nem somando os sugeríveis cobre"
cancela $N

novo alternativa
sim disponivel_mb 2000   # suite não cabe, leve cabe
"$FILA" --alternativa "echo leve-rodou" --alternativa-classe leve sh -c 'echo principal-rodou' > "$T/out" 2>"$T/err"; st=$?
ok "principal não cabe e alternativa cabe: roda a alternativa" igual "$st $(cat "$T/out")" "0 leve-rodou"
ok "o resultado diz que foi a alternativa" tem "$T/err" "rodou a ALTERNATIVA (echo leve-rodou) e não o comando principal"
ok "registro guarda classe e comando da alternativa" eval "tail -n 1 '$T/estado/registro.tsv' | awk -F '\t' '\$3==\"leve\" && \$10==\"echo leve-rodou\"' | grep -q ."
sim disponivel_mb 8000
"$FILA" --alternativa "echo leve-rodou" --alternativa-classe leve sh -c 'echo principal-rodou' > "$T/out" 2>/dev/null
ok "principal cabendo, roda o principal" igual "$(cat "$T/out")" principal-rodou
sim disponivel_mb 1200
ok "nenhum cabe: espera" barrado "aguardando memória" --alternativa "echo x" --alternativa-classe leve sleep 0.1
sim disponivel_mb 2000
"$FILA" sh -c 'echo so-principal' >/dev/null 2>&1 &
ok "sem alternativa informada o comando não é alterado" ate grep -q "aguardando memória" "$T/estado/bilhetes/00000004/detalhe"
cancela 4; wait
"$FILA" --alternativa "echo x" true 2>/dev/null; st=$?
ok "alternativa sem classe é erro de uso" igual $st 64

novo sem-desistencia
sim disponivel_mb 3000
FILA_ACOMPANHAR_SEG=2 "$FILA" --classe pesada sh -c 'echo feito; exit 4' > "$T/out" 2> "$T/err"; st=$?
ok "passado o prazo de acompanhamento sai 75" igual $st 75
ok "diz que o pedido CONTINUA, a posição e como retomar" tem "$T/err" "o pedido 1 CONTINUA na fila (posição 1 de 1, motivo: aguardando memória.*fila-pesada aguardar 1 — não reenvie"
ok "a espera diz quanto falta de memória" tem "$T/err" "faltam 1,4 GB"
FILA_ACOMPANHAR_SEG=1 "$FILA" aguardar 1 2>/dev/null; st=$?
ok "aguardar tem o mesmo contrato e pode repetir" igual $st 75
"$FILA" resultado 1 2>/dev/null; st=$?
ok "resultado de pedido pendente sai 75" igual $st 75
sim disponivel_mb 8000
"$FILA" aguardar 1 > "$T/out" 2>/dev/null; st=$?
ok "aguardar devolve o código e a saída reais" igual "$st $(cat "$T/out")" "4 feito"
"$FILA" resultado 1 > "$T/out" 2>"$T/err"; st=$?
ok "resultado repete saída, código, pico e duração" eval "[ $st = 4 ] && grep -q feito '$T/out' && tem '$T/err' 'duração .*pico .* MB'"
ok "padrão de acompanhamento é 9 minutos" tem "$FILA" 'FILA_ACOMPANHAR_SEG:-540'
"$FILA" aguardar 99 2>/dev/null; st=$?
ok "bilhete inexistente sai 66" igual $st 66

novo chamada-morta
sim disponivel_mb 100
set -m
"$FILA" sh -c 'echo sobrevivi; sleep 1; exit 5' >/dev/null 2>&1 & a=$!
set +m
ate test -s "$(bil 1)/sup"; ate test -f "$(bil 1)/motivo"
s=$(sup 1)
ok "supervisor tem sessão e grupo próprios, sem terminal" eval "[ \$(ps -o pgid= -p $s) = $s ] && ps -o tty= -p $s | grep -q '??' && [ \$(ps -o ppid= -p $s) = 1 ]"
kill -KILL -- -$a; wait $a 2>/dev/null
ok "SIGKILL na chamada não cancela o bilhete" eval "sleep 0.5; [ \$(cat '$(bil 1)/estado') = esperando ] && kill -0 $s"
sim disponivel_mb 8000
ok "e ele conclui depois, sozinho" ate no_estado 1 concluido
"$FILA" resultado 1 > "$T/out" 2>/dev/null; st=$?
ok "com saída e código guardados" igual "$st $(cat "$T/out")" "5 sobrevivi"
: > "$T/err"
set -m
"$FILA" sh -c 'echo cedo' >/dev/null 2>"$T/err" & a=$!
set +m
ate test -s "$(bil 2)/sup"
kill -KILL -- -$a; wait $a 2>/dev/null
ok "SIGKILL ainda na entrada também não perde o pedido" eval "ate no_estado 2 concluido && grep -q cedo '$(bil 2)/saida'"
for s in TERM HUP INT; do
  set -m
  "$FILA" sh -c "sleep 2; echo $s" >/dev/null 2>"$T/err" & a=$!
  set +m
  ate grep -q registrado "$T/err"; n=$(ultimo); ate no_estado "$n" rodando
  kill -$s $a; wait $a; st=$?
  ok "$s na chamada: avisa que continua e o comando termina" eval "[ $st = 130 ] && tem '$T/err' 'CONTINUA' && ate no_estado $n concluido && grep -q $s '$(bil "$n")/saida'"
done

novo cancelar
: > "$T/pids"
enviar sh -c "sleep 30 & echo \$\$ \$! > $T/pids; wait"
esperar_arquivo "$T/pids"; read -r p1 p2 < "$T/pids"
"$FILA" cancelar $N 2>/dev/null; st=$?
ok "cancelar em execução sai 0" igual $st 0
ok "encerra o comando e o neto" eval "sleep 0.3; morto $p1 && morto $p2"
ok "libera a trava antiga" test ! -e "$T/trava-antiga"
"$FILA" resultado $N 2>/dev/null; st=$?
ok "resultado de cancelado sai 125" igual $st 125
sim disponivel_mb 100
enviar sleep 9; s=$(sup $N)
cancela $N
ok "cancela quem ainda espera e o supervisor some" eval "[ \$(cat '$(bil $N)/estado') = cancelado ] && ate morto $s"

novo juntar
repo wt; cd "$T/wt" || exit 1
sim disponivel_mb 100
VAR=primeiro enviar sh -c 'echo $VAR'; um=$N
VAR=segundo enviar sh -c 'echo $VAR'
ok "ambiente diferente cria outro bilhete" test "$N" != "$um"
cancela $N
VAR=primeiro enviar sh -c 'echo $VAR'
ok "mesmo comando e ambiente esperando junta no mesmo bilhete" tem "$T/enviar" "já havia o pedido $um igual"
ok "e não cria outro" test ! -d "$(bil $((N + 1)))"
enviar --classe leve sh -c 'echo $VAR'
ok "classe diferente não junta" test "$N" != "$um"
cancela $N
sim disponivel_mb 8000; ate no_estado $um concluido
enviar sleep 5; dois=$N; ate no_estado $dois rodando
enviar sleep 5
ok "se já está rodando, cria outro" test "$N" != "$dois"
cancela $dois; cancela $N
cd "$RAIZ" || exit 1

novo supervisor-morto
repo wt; repo outro; cd "$T/wt" || exit 1
sim disponivel_mb 100
VAR=antigo123 enviar sh -c 'printenv VAR'
ate test -f "$(bil 1)/motivo"; kill -9 "$(sup 1)"
ok "o ambiente não vai para o disco" eval "! grep -rq antigo123 '$T/estado'"
VAR=antigo123 enviar sh -c 'printenv VAR'
ok "mesmo worktree, comando e ambiente retomam o bilhete" igual "$N" 1
ok "e ele conclui" eval "sim disponivel_mb 8000; ate no_estado 1 concluido && grep -q antigo123 '$(bil 1)/saida'"
sim disponivel_mb 100
enviar sh -c 'echo reaberto'; n=$N
ate test -f "$(bil $n)/motivo"; kill -9 "$(sup $n)"
cd "$T/outro" || exit 1
"$FILA" status > "$T/st" 2> "$T/err"
ok "chamada de outro worktree marca precisa reenviar, com aviso" eval "[ \$(cat '$(bil $n)/estado') = reenviar ] && tem '$T/err' 'ATENÇÃO, pedido $n precisa reenviar'"
"$FILA" aguardar $n 2>/dev/null; st=$?
ok "aguardar de outro worktree sai 69 e não executa" igual $st 69
cd "$T/wt" || exit 1
sim disponivel_mb 8000
"$FILA" aguardar $n > "$T/out" 2>/dev/null; st=$?
ok "aguardar do mesmo worktree retoma" igual "$st $(cat "$T/out")" "0 reaberto"
sim disponivel_mb 100
enviar sh -c 'echo volta'; n=$N
ate test -f "$(bil $n)/motivo"; kill -9 "$(sup $n)"
sim disponivel_mb 8000
"$FILA" aguardar $n > "$T/out" 2>/dev/null; st=$?
ok "esperando com supervisor morto: aguardar retoma direto" igual "$st $(cat "$T/out")" "0 volta"
enviar sh -c "echo x >> $T/execucoes; sleep 8"; n=$N
ate test -s "$T/execucoes"; kill -9 "$(sup $n)"
FILA_ACOMPANHAR_SEG=1 "$FILA" aguardar $n > /dev/null 2>"$T/err"; st=$?
ok "rodando com supervisor morto e processo vivo continua (75)" igual $st 75
"$FILA" aguardar $n > /dev/null 2>&1; st=$?
ok "quando o processo acaba fica interrompido (70)" igual $st 70
ok "não é repetido sozinho" eval "sleep 1; [ \$(wc -l < '$T/execucoes') = 1 ]"
cd "$RAIZ" || exit 1

novo worktree-e-commit
repo wt; cd "$T/wt" || exit 1
sim disponivel_mb 100
enviar sh -c 'echo ok'; antes=$(cat "$(bil 1)/commit")
novo_commit wt; sim disponivel_mb 8000
ate no_estado 1 concluido
"$FILA" resultado 1 >/dev/null 2>"$T/err"
ok "registra os dois commits e avisa que mudou" eval "[ \$(cat '$(bil 1)/commit_exec') != $antes ] && tem '$T/err' 'commit mudou de $antes'"
sim disponivel_mb 100
enviar sh -c "echo nunca > $T/nunca"; n=$N
cd "$RAIZ" || exit 1
rm -rf "$T/wt"; sim disponivel_mb 8000
ok "worktree que sumiu cancela o pedido" ate no_estado $n cancelado
"$FILA" resultado $n 2>"$T/err"; st=$?
ok "com o motivo, sem executar" eval "[ $st = 125 ] && tem '$T/err' 'não existe mais' && [ ! -e '$T/nunca' ]"

# pasta removida entre a checagem do supervisor e a execução: segurar o mutex
# prende o supervisor nesse intervalo, sem depender de sorte
repo wt2; cd "$T/wt2" || exit 1
sim disponivel_mb 100
enviar sh -c "echo nunca > $T/nunca2"; n=$N
cd "$RAIZ" || exit 1
exec 8>>"$T/estado/mutex"; lockf -s -t 60 8
ok "o supervisor passou pela checagem e parou no mutex" eval "ate pgrep -P $(sup $n) -f flock >/dev/null"
rm -rf "$T/wt2"; sim disponivel_mb 8000
exec 8>&-
ate eval "case \$(est $n) in esperando|rodando) false ;; esac"
ok "pasta que some nesse instante também cancela" igual "$(est $n) $(cat "$(bil $n)/codigo")" "cancelado 125"
"$FILA" resultado $n 2>"$T/err"; st=$?
ok "nesse caso, com o motivo e sem executar" eval "[ $st = 125 ] && tem '$T/err' 'não existe mais' && [ ! -e '$T/nunca2' ]"

novo saida-e-limpeza
FILA_SAIDA_MAX_KB=4 "$FILA" sh -c 'i=0; while [ $i -lt 3000 ]; do echo "linha-$i-xxxxxxxxxxxxxxxxxxxx"; i=$((i+1)); done' > "$T/out" 2>"$T/err"
ok "saída guardada respeita o limite" test "$(wc -c < "$(bil 1)/saida")" -le 4300
ok "mantém o fim e avisa o corte" eval "tem '$T/err' 'stdout cortado' && tem '$T/out' 'linha-2999-' && nao_tem '$T/out' 'linha-0-'"
ok "arquivos do bilhete são privados" eval "[ \$(stat -f %Lp '$T/estado') = 700 ] && [ \$(stat -f %Lp '$(bil 1)/saida') = 600 ]"
ok "comando é apagado ao concluir" test ! -e "$(bil 1)/cmd"
sim disponivel_mb 100; enviar sleep 7
ok "comando pendente fica em arquivo 600" igual "$(stat -f %Lp "$(bil 2)/cmd")" 600
enviar true
echo $(( $(date +%s) - 8 * 86400 )) > "$(bil 1)/fim"
"$FILA" status >/dev/null 2>&1
ok "bilhete concluído há mais de 7 dias é limpo" test ! -d "$(bil 1)"
ok "pendente não é limpo" test -d "$(bil 2)"
cancela 2; cancela 3; sim disponivel_mb 8000
ok "o comando recebe o umask de quem pediu" igual "$(umask 022; "$FILA" sh -c umask 2>/dev/null)" 0022

novo aviso-orca
cat > "$T/orca" <<EOF
#!/bin/sh
echo "\$*" >> "$T/orca.log"
exit \${ORCA_FALSO_SAIDA:-0}
EOF
chmod +x "$T/orca"; export FILA_ORCA_CMD="$T/orca"
ORCA_AGENT_SESSION_ID=teste-abc "$FILA" sh -c 'exit 0' 2>/dev/null
ok "com alguém acompanhando não avisa" test ! -e "$T/orca.log"
ORCA_AGENT_SESSION_ID=teste-abc enviar sh -c 'sleep 1; exit 6'; n=$N
ok "sem ninguém acompanhando avisa quem pediu" ate grep -q "orchestration send --from orca_session_id:teste-abc --to orca_session_id:teste-abc --type status.*pedido $n" "$T/orca.log"
ok "registra que enviou" ate grep -qx enviado "$(bil $n)/aviso"
export ORCA_FALSO_SAIDA=1
ORCA_TERMINAL_HANDLE=term_teste enviar sh -c 'sleep 1; exit 6'; n=$N
ok "falha no aviso é anotada" ate grep -qx falhou "$(bil $n)/aviso"
"$FILA" resultado $n 2>/dev/null; st=$?
ok "e não muda o resultado" igual $st 6
unset ORCA_FALSO_SAIDA
: > "$T/orca.log"
enviar sh -c 'sleep 1'; n=$N
ok "sem origem identificável não chama o orca" eval "ate grep -qx 'sem destino' '$(bil "$n")/aviso' && [ ! -s '$T/orca.log' ]"
unset FILA_ORCA_CMD

novo trava-antiga-abandonada
mkdir "$T/trava-antiga"; echo 999999 > "$T/trava-antiga/pid"
"$FILA" sleep 0.1 2>/dev/null; st=$?
ok "recupera a trava antiga de dono morto" igual $st 0

novo fila-antiga
sleep 3 & dono=$!
mkdir "$T/trava-antiga"; echo $dono > "$T/trava-antiga/pid"; echo "bunx jest" > "$T/trava-antiga/cmd"
ok "respeita a trava antiga com dono vivo e diz quem segura" barrado "trava da fila antiga com o pid $dono" sleep 0.1
rm -rf "$T/trava-antiga"; kill $dono; wait $dono 2>/dev/null
"$FILA" sh -c "cat $T/trava-antiga/pid; echo \$PPID" > "$T/out" 2>/dev/null
ok "segura a trava antiga enquanto roda" igual "$(sed -n 1p "$T/out")" "$(sed -n 2p "$T/out")"
ok "e solta no fim" test ! -e "$T/trava-antiga"
sim ocioso_seg 900
preso() { echo "i=0; while [ ! -e $T/$1 ] && [ \$i -lt 300 ]; do sleep 0.2; i=\$((i+1)); done"; }
"$FILA" --classe leve sh -c "$(preso solta-a)" 2>/dev/null & a=$!
ate test -e "$(bil 3)/pgid"
"$FILA" --classe leve sh -c "$(preso solta-b)" 2>/dev/null & b=$!
ate test -e "$(bil 4)/pgid"
: > "$T/solta-a"; wait $a
sb=$(sup 4)
ok "com dois nossos, a trava antiga passa ao que fica" igual "$(cat "$T/trava-antiga/pid" 2>/dev/null)" "$sb"
: > "$T/solta-b"; wait $b
ok "e some quando o último termina" test ! -e "$T/trava-antiga"

novo por-fora
bloqueia() { echo "$1" > "$T/sim/ps"; barrado "por fora da fila"; }
ignora() { echo "$1" > "$T/sim/ps"; FILA_ACOMPANHAR_SEG=30 "$FILA" --classe leve sleep 0.1 >/dev/null 2>&1 || { cancela "$(ultimo)"; return 1; }; }
for l in \
  "node node_modules/.bin/jest --maxWorkers=2" \
  "node /r/node_modules/jest-worker/build/workers/processChild.js" \
  "node /r/mcp-server/node_modules/.bin/jest src" \
  "node (vitest 1)" \
  "bunx jest mcp" \
  "npm run build" \
  "bun test" \
  "node --max-old-space-size=4096 /r/node_modules/.bin/tsc --noEmit" \
  "node /r/node_modules/.bin/eslint ." \
  "node /r/node_modules/.bin/nest build" \
  "npm exec prisma generate"
do ok "bloqueia: $l" bloqueia "900001 1 900001 $l"; done
for l in \
  "node /r/.npm/_npx/x/node_modules/.bin/prisma mcp" \
  "npm exec prisma@7.10.1 mcp" \
  "node /r/node_modules/.bin/eslint --mcp" \
  "node /r/node_modules/@eslint/mcp/src/mcp-cli.js" \
  "npm exec @playwright/mcp@latest" \
  "node /r/node_modules/typescript/lib/tsserver.js" \
  "node /r/node_modules/.bin/tsc --watch" \
  "node /r/eslintServer.js --stdio" \
  "/bin/zsh -c bunx jest" \
  "/bin/bash /x/fila-pesada bunx jest" \
  "/usr/local/bin/claude -p rode jest e tsc" \
  "node -p require.resolve('jest')" \
  "grep -r jest ."
do ok "ignora:   $l" ignora "900001 1 900001 $l"; done

novo codigo-de-saida
"$FILA" sh -c 'exit 7' 2>/dev/null; st=$?
ok "preserva 7" igual $st 7
"$FILA" comando-que-nao-existe 2>/dev/null; st=$?
ok "preserva 127" igual $st 127
ok "o comando roda sem stdin" igual "$(echo oi | "$FILA" cat 2>/dev/null)" ""
"$FILA" --classe enorme true 2>/dev/null; st=$?
ok "classe inválida sai 64" igual $st 64

novo historico
sim arvore_mb 2000
for _ in 1 2 3; do "$FILA" sleep 1 2>"$T/err"; done
ok "até a 3ª execução usa o custo da classe" tem "$T/err" "custo 1,7 GB"
"$FILA" sleep 1 2>"$T/err"
ok "com 3 registros usa pico x 1,2 (2400 MB)" tem "$T/err" "custo 2,3 GB"
ok "registro tem pico, perfil, classe e worktree" eval "awk -F '\t' '\$7==2000 && \$4==\"local\" && \$3==\"suite\" && \$5!=\"\"' '$T/estado/registro.tsv' | grep -q ."
"$FILA" status > "$T/st"
ok "status mostra perfil, memória e picos" eval "tem '$T/st' 'perfil: local' && tem '$T/st' 'disponível: 7,8 GB' && tem '$T/st' '2000 MB'"

novo segredos
# credencial fictícia montada à parte, para não haver segredo literal no arquivo
cred=u:vazou4
API_KEY=vazou0 "$FILA" env DB_PASSWORD=vazou1 true --token vazou2 --api-key=vazou3 \
  "mongodb://$cred@h/db" -H "Authorization: Bearer vazou5" sk-vazou6 > /dev/null 2> "$T/err"
"$FILA" status > "$T/st" 2>&1
cat "$T/err" "$T/st" "$T/estado/registro.tsv" "$T"/estado/bilhetes/*/txt > "$T/tudo"
ok "nenhum segredo nem env no registro, status ou mensagens" nao_tem "$T/tudo" vazou
ok "o comando continua legível" tem "$T/estado/registro.tsv" "env DB_PASSWORD=\*\*\* true --token \*\*\*"

novo aninhado
"$FILA" "$FILA" echo dentro > "$T/out" 2>/dev/null; st=$?
ok "fila dentro da fila não trava" eval "[ $st = 0 ] && grep -q dentro '$T/out'"
printf '#!/bin/sh\necho NAO-DEVIA\n' > "$T/fila-pesada.sh"; chmod +x "$T/fila-pesada.sh"
"$FILA" "$T/fila-pesada.sh" echo limpo > "$T/out" 2>/dev/null
ok "tira o invólucro da fila antiga" igual "$(cat "$T/out")" limpo

novo medicao-real
"$FILA" python3 -c 'import time; x = bytearray(b"x") * (200 * 1024 * 1024); time.sleep(3)' 2>/dev/null
pico=$(awk -F '\t' 'END { print $7 }' "$T/estado/registro.tsv")
ok "pico medido pelo top de um processo de 200 MB: ${pico} MB" eval "[ $pico -ge 190 ] && [ $pico -le 320 ]"

novo forcar
"$FILA" --forcar "" echo a >/dev/null 2>&1; st=$?
ok "motivo vazio sai 64" igual $st 64
"$FILA" --forcar="   " echo a >/dev/null 2>&1; st=$?
ok "motivo só com espaço sai 64 e não cria bilhete" eval "[ $st = 64 ] && [ ! -e '$T/estado/seq' ]"
sim disponivel_mb 1200
"$FILA" --forcar "pode ir" --classe pesada echo foi > "$T/out" 2> "$T/err"; st=$?
ok "força com memória insuficiente" igual "$st $(cat "$T/out")" "0 foi"
ok "uma linha com o risco medido" eval "[ \$(grep -c 'risco: precisa de 3,3 GB, há 1,2 GB' '$T/err') = 1 ]"
ok "sem pergunta ao owner" nao_tem "$T/err" "PERGUNTA PARA O OWNER"
ok "registro guarda o motivo" tem "$T/estado/registro.tsv" "forçado: pode ir"
sim pressao 4
"$FILA" --forcar "pode ir" echo quatro > "$T/out" 2> "$T/err"; st=$?
ok "força com pressão 4" eval "[ $st = 0 ] && grep -qx quatro '$T/out' && grep -q 'pressure_level 4' '$T/err'"
sim pressao 1; sim disponivel_mb 30000
enviar --classe pesada sleep 30; outra=$N; ate no_estado $outra rodando
enviar --forcar "vai junto" --classe pesada sleep 30; f=$N
ok "força com outra pesada rodando" ate no_estado $f rodando
ok "sem encerrar a que já rodava" no_estado $outra rodando
"$FILA" status > "$T/status" 2>/dev/null
ok "status mostra forçado e o motivo" eval "grep -q '#$f FORÇADO' '$T/status' && grep -q 'forçado pelo owner: vai junto' '$T/status'"
kill -9 "$(sup $f)"
"$FILA" status > "$T/status" 2>/dev/null
ok "sem supervisor, o forçado segue contando" eval "grep -q '#$f FORÇADO' '$T/status'"
sim disponivel_mb 6000
ok "a reserva dele vale para os outros" barrado "reserva dos outros 6,6 GB" --classe leve sleep 0.1
"$FILA" forcar $f "de novo" >/dev/null 2>"$T/err"; st=$?
ok "bilhete já rodando: só informa" eval "[ $st = 0 ] && grep -q 'já está rodando: nada a forçar' '$T/err'"
cancela $outra; cancela $f

sim disponivel_mb 1200
FILA_ACOMPANHAR_SEG=1 "$FILA" --classe pesada echo esperava > "$T/out" 2> "$T/err"; st=$?; e=$(ultimo)
ok "na fila: o 75 traz o comando para forçar" eval "[ $st = 75 ] && grep -q 'fila-pesada forcar $e \"<o que o owner disse>\"' '$T/err'"
ok "a pergunta ao owner também" tem "$(bil $e)/pergunta" "fila-pesada forcar $e "
"$FILA" forcar $e "" >/dev/null 2>&1; st=$?
ok "forcar com motivo vazio sai 64 e o pedido segue esperando" eval "[ $st = 64 ] && [ $(est $e) = esperando ]"
"$FILA" forcar $e "roda assim mesmo" > "$T/out" 2> "$T/err"; st=$?
ok "força o bilhete que esperava" igual "$st $(cat "$T/out")" "0 esperava"
ok "sem duplicar o pedido" igual "$(ultimo)" "$e"
ok "avisa o risco antes de rodar" tem "$T/err" "pedido $e FORÇADO — risco: precisa de 3,3 GB, há 1,2 GB"
"$FILA" forcar $e "outra vez" > "$T/out" 2> "$T/err"; st=$?
ok "bilhete já terminado: informa e não roda de novo" eval "[ $st = 0 ] && [ ! -s '$T/out' ] && grep -q 'já está concluido: nada a forçar' '$T/err'"

sim disponivel_mb 8000
sleep 30 & dono=$!
mkdir "$T/trava-antiga"; echo $dono > "$T/trava-antiga/pid"; echo "bunx jest" > "$T/trava-antiga/cmd"
"$FILA" --forcar "pode ir" echo passou > "$T/out" 2> "$T/err"; st=$?
ok "força com a trava antiga ocupada" igual "$st $(cat "$T/out")" "0 passou"
ok "a linha de risco cita a trava" tem "$T/err" "trava da fila antiga com o pid $dono"
ok "e a trava alheia fica intacta" igual "$(cat "$T/trava-antiga/pid" "$T/trava-antiga/cmd" | tr '\n' ' ')" "$dono bunx jest "
rm -rf "$T/trava-antiga"; kill $dono; wait $dono 2>/dev/null

# ferramentas falsas: só o nome e os argumentos contam
falsas() {
  mkdir -p "$T/bin"
  local f
  for f in jest prettier tsc npx bunx nest ng node_modules/.bin/tsc; do
    mkdir -p "$(dirname "$T/bin/$f")"
    printf '#!/bin/sh\nsleep 0.8\nexit $(cat %s/sai 2>/dev/null || echo 0)\n' "$T" > "$T/bin/$f"; chmod +x "$T/bin/$f"
  done
}
# roda e devolve "classe custo" do bilhete
custa() { "$FILA" "$@" >/dev/null 2>&1; local n; n=$(ultimo); echo "$(cat "$(bil "$n")/classe") $(cat "$(bil "$n")/custo")"; }
um() { "$FILA" "$T/bin/jest" --maxWorkers=1 "$@" >/dev/null 2>&1; }

novo classe-por-ferramenta
falsas; repo r1; cd "$T/r1" || exit 1
ok "prettier é leve" igual "$(custa "$T/bin/prettier" --write prisma/schema.prisma)" "leve 410"
ok "prisma generate é leve" igual "$(custa "$T/bin/npx" prisma generate)" "leve 410"
ok "tsc --noEmit por npx é suite" igual "$(custa "$T/bin/npx" tsc -p tsconfig.build.json --noEmit)" "suite 1741"
ok "por bunx também" igual "$(custa "$T/bin/bunx" tsc --noEmit)" "suite 1741"
ok "por node_modules/.bin também" igual "$(custa "$T/bin/node_modules/.bin/tsc" -p x.json --noEmit)" "suite 1741"
ok "e direto" igual "$(custa "$T/bin/tsc" --noEmit)" "suite 1741"
ok "tsc que emite segue pesada" igual "$(custa "$T/bin/tsc" -p tsconfig.build.json)" "pesada 3380"
ok "--noEmit false também" igual "$(custa "$T/bin/tsc" --noEmit false)" "pesada 3380"
ok "nest build segue pesada" igual "$(custa "$T/bin/nest" build)" "pesada 3380"
ok "ng build segue pesada" igual "$(custa "$T/bin/ng" build)" "pesada 3380"
ok "jest com 1 worker segue suite em 1741" igual "$(custa "$T/bin/jest" --maxWorkers=1 a.spec.ts)" "suite 1741"
ok "--classe informada manda" igual "$(custa --classe suite "$T/bin/prettier" --write a.ts)" "suite 1741"
sim disponivel_mb 1400
ok "leve que não cabe continua sem entrar" barrado "aguardando memória" "$T/bin/prettier" --write b.ts
cd "$RAIZ" || exit 1

novo custo-por-ferramenta
falsas; repo r1; repo r2; cd "$T/r1" || exit 1
sim arvore_mb 600
um a.spec.ts; um b.spec.ts
ok "com 2 amostras ainda vale o inicial" igual "$(custa "$T/bin/jest" --maxWorkers=1 c.spec.ts)" "suite 1741"
ok "com 3, outro arquivo usa o pico da ferramenta x 1,2" igual "$(custa "$T/bin/jest" --maxWorkers=1 d.spec.ts)" "suite 720"
ok "outra quantidade de workers não aproveita" igual "$(custa "$T/bin/jest" --maxWorkers=2 d.spec.ts)" "suite 1741"
ok "a suíte inteira não herda o custo de arquivos" igual "$(custa "$T/bin/jest" --maxWorkers=1)" "suite 1741"
ok "padrão solto não aprende por ferramenta" igual "$(custa "$T/bin/jest" --maxWorkers=1 email)" "suite 1741"
ok "nem com outro --config" igual "$(custa "$T/bin/jest" --maxWorkers=1 --config e2e.js d.spec.ts)" "suite 1741"
cd "$T/r2" || exit 1
ok "outro repositório não aproveita" igual "$(custa "$T/bin/jest" --maxWorkers=1 e.spec.ts)" "suite 1741"
echo 1 > "$T/sai"; sim arvore_mb 100
for i in 1 2 3 4; do "$FILA" "$T/bin/jest" >/dev/null 2>&1; done
ok "falha cedo repetida não baixa o custo" igual "$(custa "$T/bin/jest")" "suite 1741"
sim arvore_mb 2000
for i in 1 2 3; do um "f$i.spec.ts"; done
ok "mas falha com pico alto sobe o custo" igual "$(custa "$T/bin/jest" --maxWorkers=1 g.spec.ts)" "suite 2400"
cd "$RAIZ" || exit 1

novo trava
# CPU acumulada, em centésimos de segundo, dos pids separados por vírgula
cpu_cs() { ps -o time= -p "$1" | awk -F '[:.]' '{ s += $1 * 6000 + $2 * 100 + $3 } END { print s + 0 }'; }
# pids das esperas de cada supervisor em $sups (lockf casa o script antigo)
na_trava() {
  local s p; pids=""
  for s in $sups; do p=$(pgrep -P "$s" -f 'flock|lockf') || return 1; pids="$pids${pids:+,}$p"; done
}
sim disponivel_mb 100
sups=""
for i in 1 2 3 4 5 6; do enviar sleep 0.$i; ate test -f "$(bil $N)/motivo"; sups="$sups $(sup $N)"; done
exec 8>>"$T/estado/mutex"; lockf -s -t 60 8 # como um supervisor antigo
ok "seis supervisores param na trava de um lockf antigo" ate na_trava
antes=$(cpu_cs "$pids"); sleep 3; gasto=$(( $(cpu_cs "$pids") - antes ))
ok "esperando, somam CPU perto de zero (${gasto} centésimos em 3 s)" test $gasto -le 30
eval "$(sed -n '/^esperar_trava() {/,/^}/p' "$FILA")"
( exec 9>>"$T/estado/mutex"; esperar_trava 1 ); st=$?
ok "o código novo não passa pelo lockf antigo e sai 75 no prazo" igual $st 75
exec 8>&-
exec 9>>"$T/estado/mutex"
ok "o código novo toma a trava solta" esperar_trava 30
( exec 8>>"$T/estado/mutex"; lockf -s -t 1 8 ); st=$?
exec 9>&-
ok "o lockf antigo não passa pelo código novo" igual $st 75
# os filhos levam 8>&-: herdado, o descritor manteria a trava depois de solta
sim trava_seg 1
exec 8>>"$T/estado/mutex"; lockf -s -t 60 8
"$FILA" status 8>&- > "$T/st" 2> "$T/err" & a=$!
dois_avisos() { [ "$(grep -c 'mutex ocupado há 1s' "$T/err")" -ge 2 ]; }
ok "prazo esgotado avisa e volta a esperar" ate dois_avisos
exec 8>&-
wait $a; st=$?
ok "e entra quando a trava é solta, sem tratar o prazo como erro" eval "[ $st = 0 ] && ! grep -q 'ao travar' '$T/err'"
rm -f "$T/sim/trava_seg"

novo trava-com-erro
mkdir "$T/estado/mutex" # abrir o mutex passa a falhar
"$FILA" status > "$T/st" 2> "$T/err" & a=$!
ate grep -q 'ao travar' "$T/err"; sleep 4
avisos=$(grep -c 'ao travar' "$T/err")
ok "erro ao travar tem pausa crescente, sem laço ($avisos avisos em 4 s)" test "$avisos" -ge 2 -a "$avisos" -le 4
rmdir "$T/estado/mutex"; wait $a; st=$?
ok "e segue quando o erro passa" igual $st 0

novo trava-sinais
sim disponivel_mb 100
enviar sleep 0.1; n=$N; ate test -f "$(bil $n)/motivo"; s=$(sup $n)
exec 8>>"$T/estado/mutex"; lockf -s -t 60 8
for sinal in INT TERM HUP; do
  set -m
  "$FILA" status 8>&- >/dev/null 2>&1 & a=$!
  set +m
  ate pgrep -P $a -f flock >/dev/null
  kill -$sinal -- -$a
  ok "$sinal no grupo encerra a chamada que espera a trava" ate morto $a
  wait $a 2>/dev/null
done
ate pgrep -P $s -f flock >/dev/null
kill -TERM $s
sleep 0.5
ok "TERM só no supervisor que espera fica pendente" kill -0 $s
exec 8>&-
ok "e é atendido ao conseguir a trava, com o pedido na fila" eval "ate morto $s && no_estado $n esperando"

novo passa-quem-nao-e-o-primeiro
sim disponivel_mb 100
enviar --classe pesada sleep 0.1; grande=$N
enviar --classe leve sleep 0.2; pequeno=$N
ate test -f "$(bil $pequeno)/motivo"
sim disponivel_mb 3000
ok "quem passa a caber depois passa na frente" ate no_estado $pequeno concluido
ok "o primeiro segue esperando, com a passagem contada" eval "no_estado $grande esperando && [ \$(cat '$(bil $grande)/passou') = 1 ]"
cancela $grande
sim disponivel_mb 8000
for _ in 1 2 3 4 5; do "$FILA" --classe leve true 2>/dev/null; done
"$FILA" status > "$T/st"
ok "status mostra só os 5 últimos encerrados, em ordem" igual "$(awk '/^últimos bilhetes/{e=1;next} /^[^ ]/{e=0} e {print $3}' "$T/st" | tr '\n' ' ')" "#3 #4 #5 #6 #7 "

novo amostra-defasada
# amostra parada (FILA_AMOSTRA_SEG alto) e recente (touch): só medir na hora vê o
# uso atual
sim ocioso_seg 900; sim arvore_mb 1741
repo um; repo dois
cd "$T/um" || exit 1
FILA_AMOSTRA_SEG=120 enviar --classe suite sleep 90; primeiro=$N
ate tem "$(bil $primeiro)/uso" '^1741$'
cd "$T/dois" || exit 1
avaliado() { [ -f "$(bil "$1")/motivo" ] || [ "$(est "$1")" != esperando ]; }
sim arvore_mb 0; sim disponivel_mb 2000; touch "$(bil $primeiro)/uso"
enviar --classe leve sleep 60; segundo=$N
ate avaliado $segundo
ok "memória solta não conta duas vezes: a amostra velha não admite" eval "no_estado $segundo esperando && tem '$(bil $segundo)/detalhe' 'reserva dos outros 1,7 GB'"
cancela $segundo
# o contrário: a amostra diz que só a alternativa cabe, a medição que cabe o principal
sim arvore_mb 1741; sim disponivel_mb 3500; echo 100 > "$(bil $primeiro)/uso"
enviar --classe suite --alternativa 'echo alternativa' --alternativa-classe leve sh -c 'echo principal'; terceiro=$N
ate no_estado $terceiro concluido
ok "a escolha da alternativa também usa a medição na hora" igual "$(cat "$(bil $terceiro)/saida")" principal
sim disponivel_mb 8000
enviar --classe leve sleep 61; quarto=$N
ate tem "$(bil $quarto)/uso" '^1741$'
sim arvore_mb 0
ok "medição que dá zero renova a amostra" ate tem "$(bil $quarto)/uso" '^0$'
cancela $quarto; cancela $primeiro
cd "$RAIZ" || exit 1

terminar
