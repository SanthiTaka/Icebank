# RESPOSTAS.md — ICEIBank (Sprints 1 e 2)

**Disciplina:** Laboratório de Desenvolvimento de Aplicações Móveis e Distribuídas  
**Aluno:** Individual  
**Projeto:** ICEIBank — Sistema Bancário Distribuído

---

# SPRINT 1

## 1. Parte B — Relógio de Lamport (Seção 6.4)

### 1. Por que o relógio de Lamport usa `max(contador_local, timestampRecebido) + 1` ao receber uma mensagem, em vez de simplesmente adotar o timestamp recebido diretamente?

O algoritmo do Relógio Lógico de Lamport estabelece que a causalidade entre eventos deve ser rigorosamente respeitada (*happened-before relation*, $A \to B \implies C(A) < C(B)$). Quando um processo recebe uma mensagem, o evento de recebimento é necessariamente posterior a dois pontos no tempo lógico:
1. A todos os eventos que o próprio processo receptor já realizou localmente (representados por `contador_local`);
2. Ao evento de envio da mensagem realizado pelo processo emissor (representado por `timestampRecebido`).

Se o processo receptor simplesmente adotasse o `timestampRecebido` diretamente:
- Caso seu `contador_local` já fosse maior que o `timestampRecebido`, o relógio "andaria para trás" no processo receptor, quebrando a monotonicidade estrita de seus próprios eventos locais.
- Se adotasse o valor sem o incremento `+ 1`, o evento de recebimento teria o mesmo timestamp do evento de envio, violando a regra causal de que o recebimento ocorre *estritamente depois* do envio ($C(recebimento) > C(envio)$).

Portanto, a fórmula `max(contador_local, timestampRecebido) + 1` garante simultaneamente a monotonicidade local e a preservação da causalidade distribuída.

---

### 2. Se a Agência 0 está no evento de contador 10 e recebe uma mensagem com timestamp 3 (de uma agência mais “atrasada”), qual o novo valor do contador da Agência 0? O que isso implica sobre agências que processam muitos eventos rapidamente versus agências mais lentas?

Aplicando a regra de atualização do algoritmo de Lamport:
$$\text{novo\_contador} = \max(10, 3) + 1 = 10 + 1 = 11$$

O novo valor do contador da Agência 0 será **11**.

**Implicações:**
- **Agências rápidas não regridem:** Uma agência com alto volume de operações (como a Agência 0, com contador 10) não desacelera nem retrocede seu tempo lógico ao interagir com uma agência com pouca atividade (com contador 3).
- **Avanço assimétrico (salto lógico):** Quando o oposto acontece (uma agência lenta com contador 3 recebe mensagem com timestamp 10), ela é "puxada para frente", saltando diretamente para $\max(3, 10) + 1 = 11$. Isso sincroniza logicamente os processos participantes, fazendo com que a agência mais lenta tome conhecimento do avanço temporal global do sistema distribuído.

---

## 2. Parte D — Transferências (Seção 8.3)

### 1. No trecho `agenciaDestino === idAgencia`, por que a transferência local não precisa da lógica de `aoEnviar()` / `aoReceber()` do relógio de Lamport, enquanto a transferência entre agências precisa?

Na **transferência local**, o débito e o crédito ocorrem dentro do mesmo processo (mesma JVM / mesma instância da agência) e compartilham o mesmo espaço de memória. Não há mensagem trafegando pela rede nem troca de contexto entre processos independentes. Dessa forma, as operações são apenas eventos locais sequenciais de um único processo, bastando invocar `eventoLocal()`, que simplesmente incrementa o contador local em $+1$.

Já na **transferência entre agências**, há dois processos distribuídos independentes comunicando-se através da rede via HTTP. Pelo Teorema de Lamport, para estabelecer causalidade entre dois processos desacoplados no tempo e no espaço, é estritamente obrigatório que:
1. O processo emissor registre o envio e anexe seu timestamp lógico à mensagem (`aoEnviar()`);
2. O processo receptor intercepte a mensagem e atualize seu estado causal com base no timestamp recebido (`aoReceber(ts)`).

Sem `aoEnviar()` e `aoReceber()`, a agência de destino não teria como saber em que ponto do tempo lógico a transferência foi originada, rompendo a linha do tempo causal do sistema distribuído.

---

### 2. Reproduza a falha conhecida (tarefa 5) e observe o saldo da conta de origem depois do erro. Ele foi revertido? O que isso significa em termos de consistência do sistema bancário?

Ao simular a queda da agência de destino (por exemplo, desligando a Agência 1 na porta 4094 e disparando uma transferência da conta 0 na Agência 0 para a conta 1), a requisição HTTP falhou com erro de conexão, gerando a resposta `HTTP 502 Bad Gateway` e o registro de log `TRANSFERENCIA_INTERAGENCIA_FALHA`.

**Observação do saldo de origem:**
O saldo da conta de origem **não foi revertido**. O débito havia sido aplicado em memória antes da chamada de rede e permaneceu debitado.

**Significado em termos de consistência:**
Isso evidencia a violação do princípio de **Atomicidade** (das propriedades ACID): a operação foi executada pela metade (o débito ocorreu, mas o crédito não). O dinheiro "desapareceu" temporariamente do sistema bancário, deixando o estado global inconsistente. Em um banco real, essa situação é inaceitável e requer mecanismos de coordenação transacional distribuída.

---

### 3. Pensando à frente para o Sprint 4: cite, em alto nível, duas formas possíveis de corrigir esse problema (não precisa implementar agora, só descrever a ideia).

1. **Protocolo Two-Phase Commit (2PC):**
   - Um coordenador de transação divide a transferência em duas fases:
     - *Fase 1 (Prepare / Vote):* Pergunta a ambas as agências se podem realizar o débito e o crédito (bloqueando/reservando os saldos).
     - *Fase 2 (Commit / Abort):* Se ambas responderem afirmativamente, o coordenador envia a ordem definitiva de `COMMIT`. Se a agência de destino estiver fora do ar ou recusar, envia `ABORT` para todas, garantindo que o débito seja revertido automaticamente.

2. **Padrão Saga (Transações Compensatórias):**
   - A transação distribuída é dividida em uma série de transações locais encadeadas.
   - Caso uma das etapas falhe (como a falha ao contatar a agência de destino), o sistema dispara automaticamente uma **transação compensatória** (no caso, um estorno de crédito na conta de origem) para desfazer os efeitos colaterais da transação inicial, restaurando a consistência eventual do saldo.

---

## 3. Parte E — Linha do Tempo Unificada (Seção 10.3)

### 1. O relógio de Lamport garante que, se A aconteceu antes de B causalmente, `timestamp(A) < timestamp(B)`. Ele não garante a volta. O que isso significa na prática quando você vê dois eventos com timestamps diferentes na linha do tempo, mas sem saber se um realmente influenciou o outro?

Significa que o relógio de Lamport fornece apenas uma **ordenação parcial fraca** dos eventos distribuídos.
- Se sabemos a priori que $A \to B$ (por exemplo, $A$ é o envio de uma transferência e $B$ é o recebimento), temos a certeza de que $\text{timestamp}(A) < \text{timestamp}(B)$.
- Porém, a implicação inversa não é verdadeira ($\text{timestamp}(A) < \text{timestamp}(B) \not\implies A \to B$). Se observamos um evento $A$ na Agência 0 com timestamp 2 e um evento $B$ na Agência 1 com timestamp 5, sem histórico de comunicação entre elas, **não podemos afirmar que $A$ causou $B$**. Eles podem ser eventos totalmente independentes e concorrentes, tendo o timestamp 5 ocorrido apenas porque a Agência 1 executou mais operações locais prévias.

---

### 2. Baseado no que você observou no passo 3 da tarefa: o relógio de Lamport, sozinho, seria suficiente para um sistema que precisa distinguir com certeza “A e B são concorrentes” de “A aconteceu antes de B”? Por que isso motiva o relógio vetorial do Sprint 2?

**Não, o relógio de Lamport não é suficiente.**  
Na linha do tempo unificada, quando dois eventos possuem timestamps iguais ou quando um timestamp é menor que outro sem relação causal direta, o relógio escalar (um único número inteiro) não carrega metadados suficientes para sabermos se um processo conhecia o estado do outro.

Essa deficiência motiva diretamente o **Relógio Vetorial (Sprint 2)**:
- Em vez de um escalar, cada processo mantém um vetor contendo o conhecimento do estado lógico de *todas* as agências do sistema.
- Comparando vetores posição a posição ($V_A \le V_B$), o relógio vetorial garante equivalência lógica nos dois sentidos ($A \to B \iff V_A < V_B$), permitindo afirmar com 100% de precisão matemática quando dois eventos são concorrentes ($V_A \parallel V_B$) ou causalmente relacionados.

---

## 4. Parte F — Autenticação (JWT) (Seções 11.1 e 11.3)

### Decisões de Design Implementadas:
- **Formato das Credenciais:** Usuário e senha trafegados via JSON no corpo da requisição (`POST /auth/login`), validando usuário `admin` e senha `123456`.
- **Tempo de Expiração:** Configurado em `application.properties` para **600.000 ms (10 minutos)**. Esse tempo garante segurança contra replay attacks e vazamento de tokens, sem forçar o usuário a relogar a cada minuto.
- **Chamada entre Agências (`/transferencias/receber`):** Decidiu-se liberar a rota `/transferencias/receber` no `SecurityConfig` para chamadas internas de backend a backend. Em uma arquitetura orientada a serviços distribuídos nesta fase, a autenticação de usuário final (Bearer JWT) destina-se a clientes externos (frontend). A comunicação inter-agências é tratada como canal interno direto entre nós da aplicação.

---

### 1. Qual a diferença entre autenticação e autorização? Sua implementação verifica só uma das duas, ou as duas? Por exemplo: um usuário autenticado consegue sacar de uma conta que não é dele, na sua implementação atual?

- **Autenticação:** É a validação da **identidade** do chamador ("quem é você?").
- **Autorização:** É a validação dos **privilégios e permissões** do usuário sobre um recurso específico ("o que você pode fazer com este recurso?").

**Na implementação atual:**
Verifica-se apenas a **autenticação**. Uma vez que o usuário envia um Bearer JWT válido gerado no `/auth/login`, ele tem acesso autorizado a qualquer rota da API protegida. Portanto, um usuário autenticado consegue realizar saques ou transferências em qualquer conta cadastrada, mesmo que ela pertença a outro titular. Essa separação é esperada para o escopo da Sprint 1, onde o objetivo é estabelecer o filtro de token e a infraestrutura segura.

---

### 2. Por que o servidor não precisa consultar um banco de dados para validar a assinatura de um JWT a cada requisição? O que isso implica sobre escalabilidade, comparado a guardar sessões em memória no servidor?

O JWT é **autocontido** (*stateless*): ele carrega em seu *payload* as informações do usuário (claims) e no cabeçalho o algoritmo de assinatura. O servidor assina o token com uma chave secreta criptográfica (HMAC-SHA). Quando o token retorna no cabeçalho `Authorization: Bearer`, qualquer agência que possua a mesma chave secreta pode verificar a integridade da assinatura matematicamente, sem realizar nenhuma consulta externa.

**Implicações de Escalabilidade:**
- **Zero I/O de sessão:** Elimina o gargalo de consultas a bancos de dados de sessão (Redis/Postgres) a cada requisição HTTP.
- **Escala horizontal trivial:** Como as agências não guardam sessão em memória, qualquer requisição pode cair em qualquer réplica ou agência sem necessidade de *sticky sessions* ou sincronização de memória de sessão.

---

### 3. O que aconteceria com a segurança do sistema se a chave secreta usada para assinar o JWT vazasse?

O sistema seria completamente comprometido:
- Um invasor de posse da chave secreta poderia forjar tokens JWT arbitrários com qualquer privilégio, identidade ou tempo de expiração.
- As instâncias do servidor aceitariam esses tokens como genuínos, permitindo que o atacante executasse qualquer operação bancária protegida.
- A única remediação imediata seria a **rotação da chave secreta**, invalidando instantaneamente todos os tokens ativos no sistema e obrigando todos os usuários legítimos a efetuarem novo login.

---

## 5. Parte G — Frontend (Seção 12.3)

### 1. Como o frontend “lembra” de reenviar o token em cada requisição depois do login? Descreva, em alto nível, o mecanismo que você implementou.

Ao submeter o formulário de login com sucesso, o frontend recebe o token JWT e o persiste no `localStorage` do navegador sob a chave `iceibank_token`.  
Todas as chamadas à API são centralizadas na função utilitária assíncrona `fazerRequisicao(url, opcoes)`. Antes de disparar o `fetch`, essa função lê o token armazenado via `localStorage.getItem(TOKEN_KEY)` e injeta dinamicamente o cabeçalho:
```http
Authorization: Bearer <token>
```
Dessa forma, qualquer operação de consulta, criação de conta, depósito, saque, transferência ou extrato carrega o token de forma transparente.

---

### 2. Se o token expirar enquanto alguém está usando o frontend no meio de uma operação, o que acontece na sua implementação? A interface avisa a pessoa usuária, ou ela só vê um erro genérico?

A função `fazerRequisicao` intercepta especificamente o código de resposta `HTTP 401 Unauthorized`.  
Quando o status 401 é detectado:
1. O token inválido/expirado é removido do armazenamento local (`localStorage.removeItem(TOKEN_KEY)`);
2. A tela do banco é ocultada e a tela de login é exibida novamente;
3. É apresentada de forma clara e visível para o usuário a mensagem:
   > *"Sessão expirada ou token inválido. Faça login novamente."*

O usuário não vê um erro genérico e é conduzido imediatamente para renovar sua sessão.

---

### 3. Esta unidade da disciplina trata de arquitetura MVC. No seu frontend, onde fica o “M” (Model), o “V” (View) e o “C” (Controller)? Eles existem de forma clara na sua implementação, ou o código ficou mais misturado do que o padrão sugere?

- **View (V):** Representada no `index.html` e estilizada via `style.css`. Define o DOM, formulários de entrada, seletores de agência e elementos de exibição de resultados e mensagens.
- **Model (M):** Representado pelas estruturas de dados recebidas da API REST (objetos de Conta, Extrato, Transferência e Mensagens de erro em JSON) e mantidas temporariamente no estado da página.
- **Controller (C):** Concentrado no arquivo `script.js`, que atua como controlador de eventos de interface (*event listeners*), validação de formulários, chamadas de rede e manipulação dinâmica dos elementos da View.

**Análise crítica:**  
Por se tratar de JavaScript puro (Vanilla JS) sem framework MVVM/MVC formal (como Angular ou Vue), a separação entre Controller e View fica parcialmente misturada no `script.js`, pois o mesmo script que orquestra as regras e requisições também manipula o DOM diretamente (`innerHTML`, manipulação de estilos e classes). No entanto, a separação conceitual de responsabilidades está preservada.

---

# SPRINT 2

## 6. Sprint 2 — Parte B: Relógio Vetorial (Seção 6.4)

### 1. Com 3 agências, o vetor tem 3 posições. Se o sistema crescesse para 10 agências, o que aconteceria com o tamanho de cada vetor anexado a cada mensagem? Isso é um problema? Por quê?

O vetor passaria a ter 10 posições, pois cada posição representa o contador lógico de uma agência do sistema.  
Em um sistema pequeno como o ICEIBank (3 a 10 nós), o overhead de tráfego de rede e memória é negligenciável (poucos bytes adicionais por mensagem).  
No entanto, em sistemas distribuídos de larga escala (com centenas ou milhares de nós/processos):
- O tamanho do vetor cresce linearmente com o número de processos ($O(N)$), aumentando o consumo de largura de banda em todas as trocas de mensagens e o consumo de armazenamento nos logs de eventos.
- A complexidade de comparação de vetores também cresce com $O(N)$ por par comparado.  
Por essa razão, em sistemas de escala massiva, costumam-se utilizar relógios vetoriais esparsos, matrizes de causalidade com janelas deslizantes ou abordagens baseadas em relógios físicos sincronizados com limites de erro conhecidos (como o TrueTime do Google Spanner).

---

### 2. Dado V1 = [3, 1, 0] e V2 = [3, 2, 0], qual evento aconteceu primeiro, ou eles são concorrentes?

O evento associado a **V1 aconteceu antes** do evento associado a **V2** ($V_1 \to V_2$).

**Comparação posição por posição:**
- Posição 0: $3 \le 3$
- Posição 1: $1 \le 2$
- Posição 2: $0 \le 0$

Como $V_1[i] \le V_2[i]$ para todo $i$ e $V_1 \ne V_2$ (existe pelo menos uma posição estritamente menor, $1 < 2$), $V_1$ domina causalmente $V_2$. O processo 1 avançou um evento lógico conhecendo previamente o estado representado em $V_1$.

---

### 3. Dado V1 = [3, 1, 0] e V2 = [1, 3, 0], qual evento aconteceu primeiro, ou eles são concorrentes?

Os eventos são **concorrentes** ($V_1 \parallel V_2$).

**Comparação posição por posição:**
- Posição 0: $3 > 1$ (V1 é estritamente maior que V2 na posição da Agência 0)
- Posição 1: $1 < 3$ (V2 é estritamente maior que V1 na posição da Agência 1)
- Posição 2: $0 = 0$

Como nem todos os elementos de $V_1$ são $\le V_2$ e nem todos os de $V_2$ são $\le V_1$, nenhum dos eventos tinha conhecimento causal do outro no momento em que ocorreram. Eles aconteceram de forma totalmente independente e paralela.

---

## 7. Sprint 2 — Parte C: Publish/Subscribe entre Agências (Seção 7.5)

### 1. No passo 4 da tarefa, o que aconteceu quando a Agência 1 voltou? Se a mensagem não foi aplicada, isso ocorreu porque a mensageria falhou ou por outro motivo?

Quando a Agência 1 voltou e reconectou ao RabbitMQ, a mensagem retida na fila durável (`fila-agencia-1`) foi imediatamente entregue pelo broker ao consumidor da agência.  
No entanto, como as contas do ICEIBank nesta etapa ainda vivem **exclusivamente em memória**, ao reiniciar o processo da Agência 1 as contas cadastradas antes da queda foram perdidas. Quando o método `receberCredito` tentou buscar a conta de destino, ela não existia, registrando o log:
```
CREDITO_REMOTO_FALHOU { motivo: "conta nao encontrada", ... }
```
Portanto, a falha **não foi do RabbitMQ**. A mensageria cumpriu perfeitamente seu papel de entrega garantida e assíncrona. O problema foi a ausência de persistência em disco/banco de dados das entidades de conta.

---

### 2. Compare esse comportamento com o Sprint 1. O que melhorou com a mensageria e o que continua sendo um problema em aberto?

- **O que melhorou:**
  No Sprint 1, a chamada REST síncrona falhava imediatamente com erro 502 se a agência destino estivesse fora do ar, e a mensagem simplesmente se perdia no ar. Na Sprint 2, a mensageria assíncrona garante que a mensagem fica gravada no broker em fila durável até que o destinatário esteja online, desacoplando o emissor do receptor no tempo e eliminando falhas de envio por indisponibilidade transitória.
- **O que continua em aberto:**
  "A mensagem não se perde" não equivale a "a transação bancária está consistente e completa". Se a conta não existir mais após o reinício, ou se houver falha de negócio na agência de destino, o dinheiro continua debitado da origem sem ter sido creditado no destino, evidenciando a necessidade de persistência durável e de protocolos de transação distribuída (Sprint 4).

---

### 3. O consumidor RabbitMQ processa créditos sem verificar JWT. Isso é um problema de segurança?

O consumidor AMQP escuta eventos que trafegam internamente dentro da infraestrutura do message broker, e não via requisições HTTP expostas a clientes web.  
Em um ambiente seguro de produção:
- O acesso ao RabbitMQ é restrito por credenciais privadas, certificados TLS e rede interna isolada (VPC). Apenas agências autorizadas possuem credenciais para publicar na exchange `iceibank.eventos`.
- Dessa forma, o broker atua como um canal confiável entre serviços internos, dispensando o overhead de validação de token de sessão de usuário final para cada mensagem trafegada.
- No entanto, caso a conexão com o broker não fosse protegida ou as credenciais vazassem, qualquer pessoa conectada ao RabbitMQ poderia forjar mensagens de crédito remoto. Em sistemas críticos, pode-se incluir uma assinatura digital na mensagem (*payload signing*) para garantir a autenticidade do nó emissor.

---

## 8. Sprint 2 — Parte D: Linha do Tempo Causal (Seção 8.3)

### 1. No Sprint 1, o relógio de Lamport não permitia essa análise. O que exatamente, no relógio vetorial, torna possível essa comparação confiável?

O relógio de Lamport utiliza um único número escalar, o que só permite garantir causalidade em um único sentido: $A \to B \implies C(A) < C(B)$. Quando observamos dois eventos com timestamps diferentes, não há como saber se um causou o outro ou se são concorrentes.  
No relógio vetorial, cada processo mantém uma entrada no vetor para cada agência do sistema. Cada evento carrega o estado causal completo conhecido por aquele processo no momento da sua ocorrência.  
Isso torna a relação bicondicional:
$$A \to B \iff V_A < V_B$$
Ao comparar os vetores posição por posição, se houver inversão de superioridade em posições distintas, temos a certeza matemática de que os eventos são **concorrentes**.

---

### 2. Encontre, no seu próprio teste, um par de eventos que o script classificou como concorrente. Faz sentido?

No teste realizado, o script identificou como concorrentes os eventos de criação de conta na Agência 0 (`CRIAR_CONTA` com vetor `[1, 0, 0]`) e na Agência 1 (`CRIAR_CONTA` com vetor `[0, 1, 0]`).  
**Faz total sentido:**  
As duas contas foram criadas de forma independente em agências distintas, sem que houvesse nenhuma troca de mensagens ou transferências prévias entre elas. Nenhum dos nós sabia da existência do evento do outro nó quando os registrou, comprovando que não existe qualquer relação de causa e efeito entre eles.

---

### 3. O algoritmo de comparação é $O(n^2)$. Isso seria um problema com milhões de eventos? Como torná-lo mais escalável?

Sim, um algoritmo $O(n^2)$ torna-se inviável para milhões de eventos, pois para $10^6$ eventos seriam necessárias aproximadamente $5 \times 10^{11}$ comparações.  
**Estratégias de escalabilidade:**
1. **Janelas de tempo / Particionamento temporal:** Comparar apenas eventos que ocorreram dentro de uma janela temporal física próxima (ex.: últimos 5 minutos), descartando comparações com eventos distantes que já foram consolidados.
2. **Indexação por Grafo Causal (DAG):** Em vez de comparar todos contra todos, modelar as dependências como um grafo acíclico direcionado, onde apenas nós vizinhos ou ramos divergentes são analisados.
3. **Processamento em Stream distribuído:** Processar eventos em tempo real com frameworks como Apache Flink ou Spark Streaming, mantendo o estado causal em memória particionada.

---

## 9. Sprint 2 — Funcionalidade Adicional

### Confirmação de Crédito via Mensageria RabbitMQ
**Exchange:** `iceibank.eventos`  
**Routing Key:** `agencia.<id>.confirmacao`  
**Fila:** `fila-confirmacao-agencia-<id>`

### O que ela faz e justificativa da escolha:
Na arquitetura assíncrona da Sprint 2, a agência de origem publica a ordem de crédito no RabbitMQ e encerra a requisição HTTP com 200, sem saber se o crédito foi realmente aplicado no destino.  
Para fechar o ciclo de observabilidade, foi implementado o mecanismo de **Confirmação de Crédito**:
1. Quando a agência de destino consome a mensagem e aplica o crédito com sucesso na conta, ela avança seu relógio vetorial (`aoEnviar()`) e publica uma mensagem de confirmação na exchange com a routing key `agencia.<agenciaOrigem>.confirmacao`.
2. A agência de origem possui uma fila dedicada de confirmações. Ao consumir esse evento, ela atualiza seu relógio vetorial (`aoReceber()`) e registra no log o evento:
   ```json
   { "tipo": "CONFIRMACAO_CREDITO_RECEBIDA", "detalhes": { "idConta": 1, "valor": 30.0, "agenciaDestino": 1 } }
   ```
3. Se a conta não existir no destino, nenhuma confirmação é enviada e é registrado `CREDITO_REMOTO_FALHOU`.

Essa funcionalidade proporciona visibilidade de ponta a ponta sobre a conclusão efetiva das transferências assíncronas no sistema distribuído.

---

# SPRINT 3

> Algoritmo de Bully, heartbeat, histórico de lideranças, app Flutter e modo offline-first.
> Código: `BullyService.java`, `BullyController.java`, `HistoricoLideranca.java`,
> `CompararVetores.java`, `ContasController#sincronizarOperacaoPendente`, `app_mobile/`.

### Continuidade (Sprints 1 e 2)

A branch `sprint-2` tinha saído de um commit anterior às correções do Sprint 1. No começo do Sprint 3 foram restaurados:

- a validação de partição (`id % 3`) e as mensagens de erro em JSON;
- o extrato (`GET /contas/{id}/extrato`, a funcionalidade adicional do Sprint 1), agora com o carimbo do relógio vetorial;
- criar conta e ver extrato no frontend web.

O saque e o débito das transferências passaram a checar o saldo e debitar sob o mesmo `synchronized`. Antes, duas requisições simultâneas podiam passar juntas pela verificação de saldo.

---

## 10. Sprint 3 — Parte A: Eleição e coordenador (Seção 5.5)

### 1. Por que o Bully sempre elege o processo de maior ID, e não o de menor? O resultado seria diferente (mas ainda correto) se a regra fosse invertida?

A regra "maior ID vence" é só uma convenção de prioridade. O que o algoritmo precisa é de uma **ordem total e conhecida por todos** entre os processos. Cada agência conhece os IDs das outras (0, 1 e 2) e pergunta só às de prioridade maior. Assim, todas as agências ativas chegam à mesma resposta: a de maior prioridade que está viva.

Com a regra invertida (menor ID vence), cada agência mandaria `ELEICAO` para as de ID menor. O resultado mudaria (a Agência 0 seria a líder), mas continuaria correto: todas convergiriam para o mesmo processo. O nome "Bully" (valentão) vem justamente de o mais "forte" sempre tomar a liderança.

### 2. Mais de uma agência declarou `TORNOU_LIDER` durante a subida. Isso é bug ou comportamento esperado?

É comportamento esperado. As agências sobem uma de cada vez, e cada Spring Boot leva alguns segundos para ficar pronto. Quando a Agência 0 sobe e dispara a eleição, a 1 e a 2 ainda não respondem. Pela regra 2, ninguém maior respondeu, então a 0 se declara líder. Depois a 1 sobe, faz a própria eleição, não recebe resposta da 2 (ainda subindo) e também declara `TORNOU_LIDER`. Por último a 2 sobe, vence e anuncia para todas.

Foi tratado um caso em `receberCoordenador`: se chega um anúncio de uma agência com ID **menor** que o meu, eu registro `LIDER_ANUNCIADO_RECUSADO` e inicio uma eleição, porque estou viva e tenho prioridade. Isso garante a convergência mesmo que um anúncio "atrasado" de uma agência menor chegue por último. No `HistoricoLideranca` dá para ver a sequência `TORNOU_LIDER` 0 → 1 → 2 e depois o sistema estável na Agência 2.

### 3. `/bully/eleicao` não tem autenticação. Isso é um problema de segurança real para este projeto?

Neste projeto, rodando em `localhost` para fins didáticos, o risco é baixo. Mas em um sistema real seria um problema, sim. Qualquer processo que alcance a porta pode:

- disparar eleições em sequência e gerar tráfego e logs (negação de serviço);
- mandar um `POST /bully/coordenador` falso com `liderId: 2` enquanto a 2 está fora do ar. As agências menores passariam a acreditar nessa líder até o heartbeat falhar.

No Sprint 4 a líder vai coordenar transações (2PC), e uma líder forjada passaria a ser crítica. As rotas `/bully/**` ficaram com `permitAll()` porque são chamadas agência-a-agência (como o consumidor RabbitMQ do Sprint 2) e porque o app consulta a líder antes do login. Em produção a proteção seria em outra camada: rede interna isolada, mTLS entre as agências ou um token de serviço (diferente do JWT de usuário) nas mensagens de eleição.

---

## 11. Sprint 3 — Parte B: Heartbeat e failover (Seção 6.4)

### 1. E se o intervalo do heartbeat fosse muito curto (100 ms) ou muito longo (60 s)?

- **Muito curto (100 ms):** a queda é detectada quase na hora, mas cada agência não-líder faz 10 requisições por segundo à líder. Isso gera carga constante na rede e na líder, e cresce com o número de agências. Também aumenta a chance de **falso positivo**: uma pausa curta (garbage collection, rede congestionada) já seria tratada como queda e dispararia eleições desnecessárias.
- **Muito longo (60 s):** a rede quase não sofre, mas o sistema pode ficar até um minuto acreditando numa líder morta. No Sprint 4, isso significaria até 60 s sem coordenadora de transações.

O padrão de 3 s com timeout de 1 s é um meio-termo. Os dois valores podem ser ajustados por variável de ambiente (`BULLY_HEARTBEAT_MS`, `BULLY_TIMEOUT_MS`, no `application.properties`) para testar os extremos sem recompilar.

### 2. A agência derrubada que volta pode "tomar" a liderança de volta. Isso é desejável? Que problema prático isso pode causar?

No Bully clássico, isso é a regra: ao voltar, a Agência 2 faz a própria eleição, ninguém maior responde, ela se declara líder e as outras aceitam (`receberCoordenador` aceita qualquer ID maior). Na maioria dos casos isso **não é desejável**: a liderança atual estava funcionando bem e a troca não traz nenhum benefício.

O problema prático é uma troca de liderança no meio de uma operação importante. Por exemplo, no Sprint 4, a líder antiga está no meio de um 2PC quando a nova assume. Isso pode deixar uma transação "órfã", com participantes bloqueados esperando um coordenador que não existe mais. Também pode gerar dois coordenadores ao mesmo tempo durante a transição. Uma agência que cai e volta várias vezes (*flapping*) provocaria trocas em sequência.

Sistemas reais evitam isso com:

- **liderança estável:** quem volta só vira líder se não houver líder viva;
- **mandatos/épocas** (como os *terms* do Raft) para descartar ordens de um líder antigo;
- uma janela de "aquecimento" antes de a agência que voltou poder se candidatar.

### 3. E se a rede estivesse lenta (resposta > 1 s) e não a agência fora do ar?

O `TIMEOUT_MS` não consegue distinguir "morta" de "lenta". Num sistema assíncrono isso é impossível só com timeouts (é o resultado de Fischer, Lynch e Paterson, conhecido como FLP). Se a líder estiver viva mas responder em 1,5 s:

- o heartbeat registra `LIDER_NAO_RESPONDEU`, esquece a líder e inicia eleição, mesmo com ela viva;
- na eleição, a pergunta à agência de ID maior também estoura o timeout, e a agência menor se declara líder. Isso gera **dois líderes ao mesmo tempo** (*split brain*) até as mensagens lentas chegarem.

No nosso código, quando o anúncio da agência menor finalmente chega à maior, ela recusa (`LIDER_ANUNCIADO_RECUSADO`) e convoca nova eleição. Isso corrige a situação, mas causa várias trocas de liderança. Atenuações possíveis: timeout maior que a latência típica, exigir várias falhas seguidas antes de declarar a líder morta, ou usar detectores de falha adaptativos (ex.: *phi accrual*).

---

## 12. Sprint 3 — Parte C: Histórico de lideranças (Seção 7.3)

### 1. Quantas vezes a liderança mudou de mãos na "tempestade" da subida? Isso tem custo real, mesmo sem afetar o resultado final?

Subindo as agências na ordem 0, 1, 2 com alguns segundos de intervalo, o `HistoricoLideranca` mostra **3 declarações `TORNOU_LIDER`** antes de estabilizar (Agência 0 → 1 → 2). Ou seja, a liderança troca de mãos **2 vezes** até chegar à líder definitiva. Se as três subirem quase juntas, aparecem menos declarações, mas mais `ELEICAO_RECEBIDA` cruzadas. O número exato está no resumo impresso no fim do script (print `historico-lideranca.png`).

Isso tem custo, mesmo com o resultado final correto:

- **Rede:** cada eleição gera até *n−1* mensagens `ELEICAO` e cada vitória gera *n−1* anúncios. No pior caso (a de menor ID começa), o Bully troca O(n²) mensagens.
- **Tempo:** cada tentativa a uma agência fora do ar espera o timeout de 1 s.
- **Relógio vetorial:** cada mensagem avança o vetor, o que neste projeto também afeta a sincronização offline (ver Parte E, pergunta 2).
- **Disponibilidade:** durante a tempestade, quem consultar `/bully/lider` pode receber líderes diferentes.

---

## 13. Sprint 3 — Parte D: App Flutter (Seção 8.3)

### 1. Como o app decide com que frequência consultar a líder? Que trade-off foi considerado?

O `LiderancaService` usa um `Timer.periodic` de **3 s** (`Config.intervaloLideranca`), o mesmo intervalo do heartbeat do backend. O backend leva até cerca de 4 s (3 s + 1 s de timeout) para perceber uma queda. Consultar mais rápido que isso só mostraria a líder antiga por mais vezes, gastando bateria e dados. Consultar bem mais devagar (ex.: 30 s) deixaria a tela desatualizada durante a demonstração de failover.

Cada consulta é leve (um GET pequeno, sem autenticação, com timeout de 1,5 s). Em produção, faria sentido pausar o polling com o app em segundo plano, ou trocar polling por *push* (WebSocket/FCM) disparado pela própria líder ao vencer uma eleição.

### 2. Se duas agências respondessem líderes diferentes num momento de transição, como o app se comporta?

O app consulta as 3 agências em paralelo e mostra a líder informada pela "agência preferida" (a última que respondeu). Se ela não responder, usa a próxima. Ele também guarda o que cada agência respondeu. Quando as ativas discordam, o painel mostra o aviso "as agências ainda não concordam sobre a líder (transição em andamento)", e cada chip indica quem aquela agência enxerga como líder.

Não é um problema real para o app, porque a líder ainda é só informativa e a divergência se resolve sozinha: no próximo heartbeat (≤ 4 s) as agências convergem, e na rodada seguinte de polling o aviso some. Seria um problema se o app tomasse alguma decisão com base na líder (o que não acontece).

### 3. Compare a arquitetura do app Flutter com a do frontend web do Sprint 1.

**Reaproveitado (conceitos):**

- a mesma API REST e os mesmos endpoints;
- login JWT com o token guardado e reenviado no `Authorization: Bearer` (no web, `localStorage`; no app, Hive);
- o mesmo tratamento de 401, que volta ao login com aviso;
- mensagens de erro vindas do campo `erro` da API;
- a mesma regra de partição `id % 3`.

**Pensado de forma diferente:**

- **Roteamento automático:** o app escolhe sozinho a agência pela conta, em vez do `<select>` de "agência de entrada" do web.
- **Endereço do servidor:** no emulador, `localhost` é o próprio celular, então foi preciso usar `10.0.2.2` e liberar HTTP sem TLS no `AndroidManifest.xml` (`usesCleartextTraffic`).
- **Rede instável:** a conexão móvel cai e volta, o que levou ao modo offline-first (cache, fila e sincronização), que não existe no web.
- **Estado:** a separação ficou mais clara que no web. `ChangeNotifier`s (`BancoRepositorio`, `LiderancaService`, `Sessao`) fazem o papel de Model/Controller, e os widgets só desenham (View) via `ListenableBuilder`.
- **Ciclo de vida:** o polling e a sincronização rodam em timers independentes da tela.

---

## 14. Sprint 3 — Parte E: Sincronização no backend (Seção 9.6)

### 1. Por que comparar o vetor inteiro e não só verificar se o saldo mudou?

Porque saldo igual não significa estado igual. Exemplo: enquanto o app estava offline, a conta recebeu um depósito de R$ 50 e teve um saque de R$ 50. O saldo final é o mesmo, mas aconteceram duas operações que o app não viu. Uma comparação por saldo diria "nada mudou" e aplicaria a operação pendente às cegas, problema clássico conhecido como **ABA**.

O vetor registra **eventos**, não valores: cada operação incrementa a posição da agência. Por isso, qualquer coisa que tenha acontecido depois da leitura do app aparece como vetor diferente, mesmo que o saldo tenha voltado ao valor antigo. O vetor também detecta mudanças causadas por mensagens de outras agências (créditos via RabbitMQ entram com `aoReceber`, que avança o vetor), e não só por operações locais.

### 2. Qualquer mudança no vetor da agência é tratada como conflito, mesmo em outra conta. Por que essa simplificação existe e o que tornaria a detecção mais precisa?

O relógio vetorial é **por agência, não por conta**: há uma posição por processo, e qualquer evento da agência avança a mesma posição, seja em qualquer conta, seja uma mensagem de eleição do Bully. A agência não guarda "qual era o vetor da conta X", só o vetor global dela. Por isso, um depósito na conta 3 enquanto o app está offline com uma operação da conta 0 gera 409 na conta 0, um **falso conflito**. Foi justamente por isso que as leituras (GET de conta, listagem, `/bully/lider`) deixaram de incrementar o relógio: senão toda consulta de saldo invalidaria as operações pendentes de outros usuários.

Para detectar conflitos por conta, o necessário seria:

- guardar em cada conta o vetor (ou um número de versão) da **última operação que a alterou**, gravado junto com o saldo;
- devolver esse vetor da conta no GET;
- comparar o `vetorConhecido` com o vetor **daquela conta**.

Isso é controle de concorrência otimista por registro, equivalente a um campo `version` ou ETag com `If-Match`.

### 3. Na recusa (409), a agência devolve o estado atual. O app deve descartar, tentar de novo automaticamente ou perguntar à pessoa usuária?

**Perguntar à pessoa usuária.** Num banco, a operação pendente foi uma decisão tomada com base no saldo que ela via naquele momento. Se o estado mudou, só ela sabe se a operação ainda faz sentido. Exemplo: ela ia sacar R$ 100 porque achava que tinha R$ 150, mas agora tem R$ 80.

- Descartar sozinho perderia uma operação legítima.
- Reaplicar sozinho com o vetor novo seria ignorar a detecção de conflito, o que a anularia.

Por isso o app marca a operação como **CONFLITO**, mostra o saldo e o vetor reais devolvidos no 409, e oferece "Aplicar mesmo assim" ou "Descartar" (detalhes na Parte F). A exceção é automática e segura: depois de uma sincronização **bem-sucedida**, as próximas pendentes da mesma agência passam a usar o vetor devolvido. A agência acabou de confirmar que a única mudança foi a operação do próprio app.

---

## 15. Sprint 3 — Parte F: App offline-first (Seção 10.3)

### 1. Qual biblioteca de armazenamento local foi escolhida e por quê?

**Hive** (`hive` + `hive_flutter`), pelos motivos abaixo:

- é chave-valor em Dart puro, rápido e sem configuração de esquema;
- funciona no **Android e no Flutter web** (o `sqflite` não roda no Chrome, onde o app também é testado);
- o volume de dados é pequeno: algumas contas e uma fila de operações.

Para não depender de geração de código (`TypeAdapter` + `build_runner`), cada valor é gravado como **String JSON** numa única box (`token`, `host`, `contas`, `pendentes`, em `ArmazenamentoLocal`).

Alternativas consideradas:

- **sqflite:** SQL relacional, bom para consultas complexas, mas exagerado aqui e sem suporte web;
- **Drift:** SQL com tipagem forte e suporte web, mas exige `build_runner`;
- **shared_preferences:** simples, mas pensado para preferências pequenas, não para uma fila de operações.

### 2. Na tarefa 5, o que aconteceu na tela quando a sincronização foi recusada?

Ao reconectar, o app enviou a operação pendente para `/contas/{id}/sincronizar`, e a agência respondeu 409 porque o saldo tinha sido alterado pelo frontend web no meio-tempo. Na tela:

1. apareceu um **SnackBar vermelho**: "Conflito: … não foi aplicado(a) — a conta mudou enquanto o app estava offline";
2. o item na lista de pendentes ficou vermelho com o status **CONFLITO (409)**, mostrando o **saldo e o vetor reais** da conta devolvidos pela agência;
3. o cartão de saldo passou a mostrar o saldo real (o cache foi atualizado com o `contaAtual` do 409) e deixou de somar a operação em conflito;
4. a fila daquela agência ficou **parada atrás do conflito**, para preservar a ordem das operações;
5. a pessoa escolhe **"Aplicar mesmo assim"** ou **"Descartar"**. Em "Aplicar mesmo assim", o app relê a conta e reenvia com o vetor atual.

Essa abordagem deixa o conflito visível e põe a decisão com quem tem o contexto, sem perder a operação nem aplicá-la às cegas (ver Parte E, pergunta 3).

### 3. Que risco a UI otimista traz para um app bancário e como o design o reduz?

O risco é a pessoa **acreditar num saldo que não existe**: ela vê o depósito "feito" e toma decisões com base nele (sai de casa contando com o dinheiro, faz outro saque) quando, na verdade, a operação ainda pode ser recusada por conflito ou saldo insuficiente.

O design reduz esse risco assim:

- o saldo provisório aparece em **laranja e itálico**, com o texto "Provisório: N operação(ões) pendente(s)" e o **último saldo confirmado pela agência** logo abaixo;
- o indicador no topo mostra "Offline · N pend.";
- cada pendente tem status visível (PENDENTE / CONFLITO / RECUSADA);
- **saques e transferências offline são recusados localmente** se deixariam o saldo provisório negativo, para não empilhar débitos sobre um saldo incerto;
- só uma conta já lida online pode ser operada offline, porque é preciso ter o `vetorAtual`;
- a confirmação de verdade é sempre do backend: nada é dado como concluído sem o 200 do `/sincronizar`, e a fila é persistida (sobrevive a fechar o app e a um 401).

---

## 16. Sprint 3 — Funcionalidade Adicional

### Painel de saúde do cluster: agências ativas e histórico de lideranças

**Backend:** novo endpoint `GET /bully/status` (público, leitura pura, não avança o relógio):

```json
{
  "idAgencia": 1,
  "liderAtual": 2,
  "eleicaoEmAndamento": false,
  "vetorAtual": [4, 9, 7],
  "historicoLideres": [
    { "horario": "2026-11-30T14:02:11Z", "de": null, "para": 2 },
    { "horario": "2026-11-30T14:01:58Z", "de": 2,    "para": null }
  ]
}
```

O `BullyService` registra cada troca de líder vista pela agência (inclusive "sem líder" quando o heartbeat falha) e guarda as últimas 20.

**App:** o painel de liderança consulta as 3 agências em paralelo a cada 3 s e mostra:

- quantas e quais agências estão no ar (chips verde/vermelho), com a líder destacada;
- quem cada agência ativa enxerga como líder, com um **aviso de divergência** durante a janela de transição de um failover;
- o **histórico de lideranças** (ex.: "Agência 2 → sem líder → Agência 1").

**Por que esta funcionalidade:** o painel básico só diz quem é a líder segundo uma agência. Na demonstração do failover, o que ajuda a entender o algoritmo é ver a agência cair, as outras ficarem alguns segundos discordando e depois convergirem. A funcionalidade mostra isso na tela, em tempo real. As perguntas 8.3.2 (divergência) e 7.3.1 (trocas de liderança) ficam observáveis direto no app. Ela também reaproveita a exigência de "tentar outra agência" do polling: como as 3 são consultadas, o app sabe quais estão vivas.

Evidência: `evidencias/sprint3/funcionalidade-adicional.png`.


---

## Declaração de uso de IA (Sprint 3)

Este sprint foi desenvolvido com apoio do Claude (Anthropic), usado para analisar o código dos Sprints 1 e 2, propor e redigir a implementação (backend Java e app Flutter) e revisar as respostas acima. Todo o código foi revisado, executado e testado por mim (prints em `evidencias/sprint3/`), e sei explicar e defender cada trecho entregue.


---

# SPRINT 4

> Transações distribuídas com Two-Phase Commit (2PC), persistência atômica,
> containers (Docker Compose) e nuvem local (LocalStack).
> O roteiro traz o código de referência em Node.js; aqui ele foi adaptado ao
> backend em Java/Spring Boot dos sprints anteriores (seção 11 do roteiro).

### Como o roteiro foi adaptado ao Java

| Roteiro (Node) | ICEIBank (Java) |
| --- | --- |
| `config.js` | `config/AgenciaConfig.java` (agora lê `PORTA_BASE`, `AGENCIAS_HOSTS`, `AGENCIA_URL_<id>`, `DATA_DIR` e `TOKEN_INTERNO`) |
| `services/armazenamento.js` | `services/EstadoDuravel.java` |
| `services/saldo.js` | `services/SaldoUtil.java` |
| `contasController.js` | `services/ContasService.java` + `controller/ContasController.java` |
| `middlewares/autenticacaoInterna.js` | `seguranca/AutenticacaoInternaFilter.java` |
| `services/clienteInterno.js` | `services/ClienteInterno.java` |

Diferenças importantes:

- **Concorrência.** No Node cada requisição roda sem ser interrompida; em Java cada requisição roda numa thread do Tomcat. Toda mudança de estado acontece dentro de `synchronized (estado)`, e `EstadoDuravel.salvar()` é `synchronized` no mesmo objeto.
- **Rotas e portas.** As rotas públicas dos sprints anteriores foram mantidas (`/contas/{id}/deposito`, `/contas/{id}/saque`, corpo `{titular, saldo}` na criação), porque o frontend e o app dependem delas. No compose, cada agência responde em duas portas: 4000/4001/4002 (roteiro) e 4093/4094/4095 (sprints anteriores).
- **JWT.** As rotas públicas continuam exigindo o JWT do Sprint 1. As rotas internas não usam JWT: usam o token compartilhado.
- **RabbitMQ.** Com o 2PC, a mensageria do Sprint 2 deixa de ser usada nas transferências e fica opcional (`MENSAGERIA_ATIVA=true` liga os consumidores).

---

## 17. Sprint 4 — Parte A: Persistência, containers e rotas internas (Seção 5.10)

### 1. Por que gravar num temporário e depois renomear, em vez de sobrescrever o arquivo definitivo?

Porque escrever um arquivo não é uma operação atômica: o sistema operacional grava em blocos, e a agência pode cair no meio. Se a agência sobrescrevesse `estado-agencia-0.json` direto e caísse no meio da escrita, o disco poderia ficar com um arquivo truncado (o JSON pela metade, que nem abre), com uma mistura do conteúdo novo no começo e do antigo no fim, ou até vazio (o arquivo é truncado ao ser aberto para escrita). Em todos os casos, ao reiniciar, a agência perderia todas as contas e promessas, ou nem conseguiria subir.

Em `EstadoDuravel.salvar()` a escrita vai para `estado-agencia-0.json.tmp`. O `FileChannel.force(true)` (o `fsync`) garante que os bytes saíram do cache e estão no disco. Só então o `Files.move(..., ATOMIC_MOVE)` troca o nome. A renomeação é atômica: quem lê o arquivo depois de uma queda encontra **o estado antigo inteiro ou o novo inteiro**, nunca algo no meio. Sem o `fsync`, a renomeação poderia chegar ao disco antes do conteúdo, e depois de uma queda de energia o arquivo novo apareceria vazio.

### 2. Sem o volume, o que acontece com as contas depois de `docker compose down` + `up`? E com um participante no meio de um 2PC?

O disco de um container é efêmero: `docker compose down` remove os containers e, com eles, tudo que estava em `/dados`. Ao subir de novo, cada agência começaria com `[ESTADO] Nenhum estado salvo` e as contas teriam sumido. Com o volume nomeado (`dados-0`), o `/dados` fica fora do container e sobrevive ao `down`/`up` e ao `docker compose restart` (é o que a evidência `persistencia-volume.png` mostra). Só `docker compose down -v` apaga os volumes.

Se um participante perdesse o disco no meio de um 2PC, ele esqueceria **a promessa**: que votou SIM para a transação, qual operação era e quanto dinheiro estava reservado. Isso quebra o protocolo de dois jeitos:

- se a decisão for COMMIT, o coordenador reentrega o `decidir`, e o participante responde "transação desconhecida": o débito ou o crédito nunca acontece, mas o outro lado já aplicou. O dinheiro é criado ou destruído;
- a reserva some junto com o resto. Antes do COMMIT chegar, o mesmo dinheiro pode ser sacado por outra operação, e o voto SIM, que era uma garantia, vira mentira.

O 2PC parte da premissa de que quem vota SIM consegue cumprir a promessa depois de qualquer queda. Sem disco durável, essa premissa não vale.

### 3. O relógio vetorial não é persistido. Isso pode violar a causalidade registrada nos logs?

Pode. Os eventos antigos continuam no `eventos-agencia-N.jsonl` (que está no volume), mas o vetor em memória volta para `[0,0,0]`.

Cenário concreto: antes de cair, a Agência 0 registrou um depósito com vetor `[5,2,1]`. Ela reinicia com `[0,0,0]` e faz outro depósito, registrado como `[1,0,0]`. Pela ordem real, o segundo depósito aconteceu **depois** do primeiro, mas `[1,0,0] < [5,2,1]`: o `MesclarLogs` colocaria o evento novo **antes** do antigo e ainda concluiria que o antigo "causou" o novo ao contrário. Pior: uma mensagem que sai da agência reiniciada com `[1,0,0]` pode chegar a uma agência que já viu `[5,...]`, e o `max` dela simplesmente ignora o contador zerado. A partir daí, vetores de eventos diferentes da mesma agência podem até ficar iguais. O mesmo afeta a sincronização offline-first do Sprint 3: depois do reinício, o vetor que o app guardou não bate mais com o da agência, e toda pendente vira um conflito 409, mesmo que nada tenha mudado de fato.

Correção simples: persistir o vetor junto com o resto do estado. A cada evento, o vetor é gravado no `estado-agencia-N.json`. Se gravar a cada evento custar caro, outra opção é, ao subir, ler o último vetor registrado no próprio log de eventos da agência e continuar a partir dele. Uma terceira variante é guardar um "número de encarnação" que aumenta a cada reinício e entra na comparação.

### 4. Quais são os limites do token interno compartilhado? O que seria mais robusto?

- **Um segredo para todos.** Qualquer agência, ou qualquer pessoa que descubra o token, pode chamar qualquer rota interna de qualquer outra agência e se passar por ela: votar no lugar de outra, mandar `decidir` com COMMIT, anunciar-se líder. Não há como saber **quem** fez a chamada, só que ela conhecia o segredo.
- **Viaja em texto puro.** As agências falam HTTP, sem TLS. Quem estiver na mesma rede e capturar uma requisição lê o cabeçalho `x-token-interno` e passa a ter acesso total. Também é possível repetir (replay) uma requisição capturada.
- **Rotação difícil.** Trocar o token exige reiniciar todas as agências ao mesmo tempo. Se ele vazar, não há como revogar só uma agência.
- **Fica em variáveis de ambiente**, visíveis para quem consegue rodar `docker inspect` na máquina.

O que é mais robusto:

- **TLS mútuo (mTLS).** Cada agência tem um certificado próprio, assinado por uma autoridade interna. A conexão é criptografada e cada lado prova quem é. Assim, dá para autorizar por identidade (só a líder pode mandar `decidir`) e revogar o certificado de uma agência sem mexer nas outras.
- **Rede privada.** As rotas internas ficam numa rede que não é exposta para fora (no compose, só as rotas públicas seriam publicadas). Isso diminui quem consegue sequer tentar.
- **Tokens assinados e com validade curta** (JWT entre serviços, com o id da agência emissora), ou assinatura HMAC de cada requisição com carimbo de tempo, contra replay.
- Guardar o segredo num cofre (Docker secrets, AWS Secrets Manager) em vez de variável de ambiente.

---

## 18. Sprint 4 — Parte B: O participante do 2PC (Seção 6.6)

Código: `services/Participante2PC.java`, `services/FalhasInjetadas.java`, `controller/ProtocoloController.java` (`POST /2pc/preparar` e `POST /2pc/decidir`). Teste manual (seção 6.5): `scripts/sprint4/parte-b.cmd`, prints `2pc-participante-commit.png` e `2pc-participante-abort.png`.

### 1. Por que o participante grava a promessa em disco antes de responder SIM? O que daria errado se gravasse depois?

Porque o voto SIM é uma promessa de que ele vai conseguir aplicar a operação, não importa o que aconteça. Assim que o coordenador recebe o SIM, ele pode decidir COMMIT e mandar a outra agência aplicar a parte dela. Se a promessa ainda não estivesse no disco, uma queda logo depois de responder apagaria tudo:

- o participante voltaria sem saber que votou SIM e sem a reserva. O `decidir` com COMMIT chegaria para uma transação "desconhecida" (`Participante2PC.decidir` responde 409), e o débito nunca seria aplicado, embora o crédito do outro lado já tenha sido. Resultado: dinheiro criado do nada;
- sem a reserva, nesse meio-tempo o mesmo dinheiro poderia ser sacado por outra operação, e a promessa ficaria impossível de cumprir.

Gravando antes (`estado.salvar()` dentro do `synchronized`, antes do `return`), qualquer queda deixa uma das duas situações: ou não há promessa e também não houve resposta (o coordenador conta como NAO por timeout), ou há promessa no disco e o participante, ao voltar, sabe que está em dúvida e pergunta ao coordenador. O ponto de falha `participante-apos-votar` fica exatamente entre gravar e responder, para provar isso no cenário 2 da Parte D.

### 2. O que significa a operação ser idempotente aqui? Por que a rede torna isso obrigatório?

Idempotente quer dizer que repetir a mesma mensagem tem o mesmo efeito que recebê-la uma vez. No participante:

- um segundo `preparar` com o mesmo `txId:tipo` encontra a participação já gravada e devolve o mesmo voto, sem reservar de novo;
- um segundo `decidir` só mexe em participações que ainda estão `PREPARADO`. As que já viraram `COMMITADO` ou `ABORTADO` são ignoradas, então o dinheiro não é debitado duas vezes. O print `2pc-participante-commit.png` mostra dois `preparar` e dois `COMMIT` seguidos, e a conta debitada uma vez só.

É obrigatório porque numa rede não dá para distinguir "a mensagem se perdeu" de "a mensagem chegou e a resposta se perdeu". Quando o coordenador não recebe a confirmação, a única coisa segura a fazer é **reenviar** (é o que a reentrega periódica da Parte C faz, e o participante em dúvida também chama `decidir` de novo depois de consultar o coordenador). Se reenviar duplicasse o efeito, toda falha de rede viraria dinheiro em dobro. Com idempotência, reenviar é sempre seguro.

### 3. Por que o participante, depois de votar SIM, não pode abortar sozinho por timeout?

Porque ele não sabe o que o coordenador decidiu. Se os dois participantes votaram SIM, o coordenador pode já ter gravado COMMIT e entregue a decisão ao outro participante, que aplicou o crédito. Se este participante abortasse por conta própria, liberando a reserva, os dois lados ficariam com decisões diferentes: um aplicou e o outro desfez. O dinheiro seria criado ou destruído, que é exatamente o que o 2PC existe para impedir.

Ao votar SIM, o participante abre mão do direito de decidir. A partir daí a decisão é só do coordenador. Ele também não pode decidir COMMIT sozinho, porque o outro participante pode ter votado NAO. Por isso, o `resolverEmDuvida` só **pergunta** (`GET /2pc/status/{txId}`) e espera. Esse é o bloqueio do 2PC que o cenário 5 da Parte D mostra: segurança garantida em troca de ficar parado.

### 4. Por que o débito reserva o valor na fase 1 em vez de debitar? E sem a reserva?

Porque na fase 1 ainda não se sabe se a transferência vai acontecer. Se o participante debitasse no `preparar` e a decisão fosse ABORT, ele teria que devolver o dinheiro (uma compensação), e durante esse tempo o saldo mostrado estaria errado. A reserva separa as duas coisas: o dinheiro continua no `saldo`, mas sai do `disponivel` (`SaldoUtil.saldoDisponivel = saldo − reservado`). O COMMIT transforma a reserva em débito; o ABORT simplesmente libera a reserva, sem precisar desfazer nada.

Sem a reserva, duas transferências simultâneas da mesma conta poderiam passar juntas. Exemplo: a Ana tem R$ 100 e há duas transferências de R$ 80. As duas chegam ao `preparar`, cada uma confere o saldo (100 ≥ 80) e as duas votam SIM. As duas recebem COMMIT, e a conta fica com −R$ 60: o participante prometeu duas vezes o mesmo dinheiro. Com a reserva, a primeira deixa o disponível em R$ 20, e a segunda recebe voto NAO por saldo insuficiente. Como `preparar` roda dentro de `synchronized (estado)`, a checagem e a reserva acontecem juntas, sem que outra thread entre no meio. O mesmo vale para o saque comum, que também usa o saldo disponível.

---

## 19. Sprint 4 — Parte C: O coordenador, a recuperação e a nova transferência (Seção 7.4)

Código: `services/Coordenador2PC.java` (fases, decisão durável, reentrega, `recuperar()` com aborto presumido, `statusDe`), `services/TransferenciasService.java` (encaminha para a líder), `controller/ProtocoloController.java` (`POST /2pc/coordenar`, `GET /2pc/status/{txId}`). Testes: `scripts/sprint4/parte-c.cmd`, prints `2pc-commit.png`, `2pc-abort.png` e `2pc-abort-conta-inexistente.png`.

Como fica uma transferência agora: o cliente chama `POST /transferencias` em qualquer agência. Se ela não é a líder do Bully, encaminha o pedido para `POST /2pc/coordenar` da líder. A líder grava a coordenação (`PREPARANDO`), pede o voto da agência do débito e da agência do crédito em paralelo, grava a decisão (`DECIDIDA`), entrega a decisão às duas e, quando as duas confirmam, marca `CONCLUIDA`. O cliente recebe 200 (COMMIT), 422 (ABORT, com os motivos) ou 503 (sem líder ou coordenador inacessível). O frontend e o app continuam funcionando sem mudança, porque a resposta traz `mensagem` no COMMIT e `erro` no ABORT, os mesmos campos que eles já liam.

### 1. Por que o coordenador grava a decisão em disco antes de comunicá-la? E se a ordem fosse inversa?

Porque, a partir do momento em que um participante recebe COMMIT e aplica, a decisão não pode mais mudar. O coordenador precisa conseguir repetir **a mesma** decisão para quem ainda não recebeu, mesmo depois de uma queda. Gravada antes, ao reiniciar ele encontra a coordenação em `DECIDIDA`, com a decisão, e a reentrega periódica (`reentregarPendentes`) termina o serviço. É o cenário 4 da Parte D (`coordenador-apos-decidir`).

Se a ordem fosse inversa (comunicar e depois gravar), uma queda entre as duas etapas deixaria um participante com o COMMIT aplicado e o coordenador sem registro da decisão. Ao voltar, a coordenação estaria em `PREPARANDO`, e o `recuperar()` aplicaria o aborto presumido: o outro participante, que perguntasse pelo `GET /2pc/status`, receberia ABORT e liberaria a reserva. Resultado: o crédito aconteceu numa agência e o débito foi desfeito na outra. O dinheiro seria criado, exatamente a inconsistência que o 2PC deveria impedir.

### 2. Por que o aborto presumido é seguro para transações na fase 1, mas presumir COMMIT não seria?

Uma transação que ficou em `PREPARANDO` nunca teve uma decisão gravada. Como a decisão é gravada antes de ser enviada, nenhum participante pode ter recebido COMMIT dela, e portanto ninguém aplicou nada. No máximo, algum participante votou SIM e reservou o valor. Decidir ABORT nesse caso só libera reservas: é seguro em qualquer situação, porque ABORT é sempre uma decisão válida enquanto ninguém aplicou o COMMIT.

Presumir COMMIT não seria seguro porque o coordenador não sabe como cada participante votou. Um deles pode ter votado NAO (por exemplo, por saldo insuficiente) ou nem ter recebido o pedido de voto. Como quem votou NAO não reservou nada, um COMMIT presumido mandaria aplicar um débito que não tem saldo, ou um crédito sem o débito correspondente. A regra do 2PC é que COMMIT exige o SIM de todos; sem essa prova gravada, só ABORT é seguro. Pelo mesmo motivo, `statusDe` responde ABORT para uma transação desconhecida.

### 3. A mesma agência pode ser coordenadora e participante da mesma transação. Isso causa problema? Como o código lida com isso?

Não causa problema, porque os dois papéis guardam estados separados e conversam pela mesma interface. Exemplo: a líder é a Agência 2 e a conta de destino (id 2, 5, 8...) também está nela.

- O coordenador fala com o participante da própria agência por HTTP, pela URL da agência (`http://agencia-2:4002/2pc/preparar`), exatamente como fala com as outras. Não há atalho em memória, então as regras de voto durável, reserva e idempotência valem igual.
- A coordenação fica em `estado.coordenacoes()` e a participação em `estado.participacoes()`, no mesmo arquivo. Um mesmo `salvar()` grava os dois, mas cada papel muda só o que é dele.
- Se as duas contas estão na mesma agência, ela participa duas vezes da mesma transação (débito e crédito). Por isso a chave da participação é `txId:tipo`, e não só `txId`.
- Para não haver deadlock, o coordenador nunca segura o lock do estado enquanto espera uma resposta HTTP (as chamadas de `pedirVoto` e `entregarDecisao` acontecem fora do `synchronized`). Assim, a thread do Tomcat que atende o `preparar` da própria agência consegue entrar no lock. Pelo mesmo motivo, a sincronização offline-first passou a rodar a transferência fora do lock do relógio.

Uma consequência: se essa agência cair, caem juntos o coordenador e um participante. A recuperação continua correta, porque o `recuperar()` roda antes de a agência aceitar requisições, e o participante em dúvida pergunta ao coordenador (que é ela mesma) depois de subir.

### 4. Comparado com o Sprint 2 (debita e publica no RabbitMQ): que garantia o 2PC dá? Que custo introduz?

**Garantia: atomicidade.** No Sprint 2, a agência de origem debitava e só depois publicava o crédito. Se a publicação falhasse (`PUBLICACAO_RABBITMQ_FALHOU`, HTTP 502) ou a agência de destino não tivesse a conta (o consumidor registrava `CREDITO_REMOTO_FALHOU`), o débito ficava aplicado e o dinheiro sumia. Com o 2PC, ou as duas contas mudam, ou nenhuma muda. O print `2pc-abort-conta-inexistente.png` mostra exatamente o caso que perdia dinheiro no Sprint 2: transferência para a conta 99, a Agência 0 vota NAO, a decisão é ABORT e a conta de origem fica com o mesmo saldo e reserva 0. Também acabou o "dinheiro em trânsito": o crédito aparece quando a resposta chega, não algum tempo depois.

**Custos:**

- **Latência.** O RabbitMQ respondia na hora (entrega assíncrona). O 2PC precisa de duas idas e voltas a cada participante, e cada uma grava em disco com `fsync`. Se a requisição chega numa agência que não é a líder, ainda há o encaminhamento. E um participante lento segura a transação até o timeout de 2 s.
- **Disponibilidade.** A transferência só acontece se a líder e as duas agências participantes estiverem no ar ao mesmo tempo. No Sprint 2, com a agência de destino fora do ar, a mensagem esperava na fila e era entregue depois. Agora, a transferência é abortada por timeout. Se a líder cair, as transferências param até o Bully eleger outra.
- **Bloqueio.** Se o coordenador cair depois de os participantes votarem SIM, o dinheiro fica reservado até ele voltar (cenário 5 da Parte D).
- **Fundos travados.** Durante a transação o valor fica reservado e não pode ser usado por outras operações.

---

## 20. Sprint 4 — Parte D: Testes de falha (Seções 8.6 e 8.7)

Os 5 cenários rodam com `scripts/sprint4/parte-d.cmd`. Para cada um, o script anota a soma dos saldos de todas as contas das 3 agências, as reservas e as participações em `PREPARADO`; injeta a queda (variável `FALHA_2PC_<id>` no `docker compose`, apagando antes o marcador `/dados/falha-*`); faz uma transferência de R$ 50 da conta 0 (Agência 0) para a conta 1 (Agência 1); espera a recuperação e confere de novo. A líder (coordenadora) é a Agência 2. Todos foram executados em 06/12/2026, entre 15:54 e 15:57.

**Invariante:** a soma dos saldos ficou em **R$ 1600,00** antes e depois dos 5 cenários, e no fim de cada um havia **0 de reservas** e **0 participações em PREPARADO**.

### Cenário 1 — participante fora do ar na fase 1 (`falha-participante-fora-do-ar.png`)

- **O que fiz:** `docker compose stop agencia-1` e transferi para a conta 1.
- **Esperado:** ABORT por timeout e a reserva do débito liberada.
- **Observado:** `HTTP 422 resultado: ABORT motivos: Agência 1 não respondeu a tempo.` A Agência 0 votou SIM e reservou, mas a decisão ABORT liberou a reserva (conta 0 com reservado 0,0). A Agência 1 estava fora, então a decisão ficou pendente para ela. Depois do `docker compose start agencia-1`, a reentrega entregou o ABORT e a coordenação foi concluída:
  ```
  agencia-0-1 | 2PC_VOTO_SIM {txId=1910f9cb, tipo=DEBITO, idConta=0, valor=50.0}
  agencia-2-1 | 2PC_VOTO_TIMEOUT {txId=1910f9cb, agencia=1}
  agencia-2-1 | 2PC_DECISAO_ABORT {txId=1910f9cb}
  agencia-0-1 | 2PC_ABORT_APLICADO {txId=1910f9cb, operacoes=DEBITO}
  agencia-2-1 | 2PC_CONCLUIDA {decisao=ABORT, txId=1910f9cb}
  ```
- **Invariante:** respeitado.

### Cenário 2 — participante cai depois de votar (`participante-apos-votar`, Agência 0) (`falha-participante.png`)

- **O que fiz:** `FALHA_2PC_0=participante-apos-votar`. A queda foi injetada na Agência 0 (a do débito) porque é ela que reserva dinheiro, então o print mostra a reserva sendo liberada.
- **Esperado:** o coordenador não recebe o voto, conta como NAO e decide ABORT; a Agência 0, ao reiniciar, está em dúvida, pergunta ao coordenador e descobre o ABORT.
- **Observado:** o cliente recebeu `HTTP 422 ABORT motivos: Agência 0 não respondeu a tempo.` O Docker reiniciou a Agência 0 sozinho (`restart: on-failure`):
  ```
  agencia-0-1 | 2PC_VOTO_SIM {txId=d25d83e3, tipo=DEBITO, idConta=0, valor=50.0}
  agencia-0-1 | [FALHA INJETADA] participante-apos-votar: derrubando a agência 0 agora
  agencia-2-1 | 2PC_VOTO_TIMEOUT {txId=d25d83e3, agencia=0}
  agencia-2-1 | 2PC_DECISAO_ABORT {txId=d25d83e3}
  agencia-0-1 | [Vetor [4, 0, 0]] 2PC_RESOLVIDA_POR_CONSULTA {txId=d25d83e3, decisao=ABORT}
  agencia-0-1 | [Vetor [5, 0, 0]] 2PC_ABORT_APLICADO {txId=d25d83e3, operacoes=DEBITO}
  ```
- **Invariante:** respeitado. A conta 0 ficou com o saldo igual e reservado 0.

### Cenário 3 — coordenador cai antes de decidir (`coordenador-antes-de-decidir`, Agência 2) (`falha-coordenador.png`)

- **O que fiz:** `FALHA_2PC_2=coordenador-antes-de-decidir` e transferência pela Agência 1, que encaminhou para a líder.
- **Esperado:** os participantes votam SIM e ficam em dúvida com o dinheiro reservado; a líder reinicia, roda `recuperar()`, registra `2PC_ABORTO_PRESUMIDO`, e os participantes recebem ABORT e liberam as reservas.
- **Observado:** o cliente recebeu `HTTP 503 Coordenador indisponível`. Logo depois, a conta 0 estava com `reservado 50,0 | disponivel 550,0`. Os dois participantes registraram o bloqueio e, quando a Agência 2 voltou, receberam ABORT:
  ```
  agencia-0-1 | 2PC_VOTO_SIM {txId=7fab847c, tipo=DEBITO, idConta=0, valor=50.0}
  agencia-1-1 | 2PC_VOTO_SIM {txId=7fab847c, tipo=CREDITO, idConta=1, valor=50.0}
  agencia-2-1 | [FALHA INJETADA] coordenador-antes-de-decidir: derrubando a agência 2 agora
  agencia-0-1 | 2PC_BLOQUEADA_AGUARDANDO_COORDENADOR {txId=7fab847c, coordenador=2}
  agencia-2-1 | [Vetor [0, 0, 1]] 2PC_ABORTO_PRESUMIDO {txId=7fab847c}
  agencia-0-1 | 2PC_RESOLVIDA_POR_CONSULTA {decisao=ABORT, txId=7fab847c}
  agencia-0-1 | 2PC_ABORT_APLICADO {txId=7fab847c, operacoes=DEBITO}
  agencia-2-1 | 2PC_CONCLUIDA {txId=7fab847c, decisao=ABORT}
  ```
- **Invariante:** respeitado. Saldos iguais e a reserva liberada.

### Cenário 4 — coordenador cai depois de decidir COMMIT (`coordenador-apos-decidir`, Agência 2) (`falha-coordenador-apos-decidir.png`)

- **O que fiz:** `FALHA_2PC_2=coordenador-apos-decidir`.
- **Esperado:** o COMMIT já estava gravado; ao reiniciar, a coordenadora (ou a consulta dos participantes) completa a transferência, mesmo com o cliente tendo recebido erro.
- **Observado:** o cliente recebeu **`HTTP 503 Coordenador indisponível`**, mas a transferência **aconteceu**: Ana foi de R$ 600 para R$ 550 e Bruno de R$ 700 para R$ 750. Os participantes ficaram bloqueados enquanto a líder estava fora e, quando ela voltou, perguntaram e receberam COMMIT:
  ```
  agencia-2-1 | 2PC_DECISAO_COMMIT {txId=65188ca1}
  agencia-2-1 | [FALHA INJETADA] coordenador-apos-decidir: derrubando a agência 2 agora
  agencia-1-1 | 2PC_BLOQUEADA_AGUARDANDO_COORDENADOR {txId=65188ca1, coordenador=2}
  agencia-1-1 | 2PC_RESOLVIDA_POR_CONSULTA {txId=65188ca1, decisao=COMMIT}
  agencia-1-1 | 2PC_COMMIT_APLICADO {txId=65188ca1, operacoes=CREDITO}
  agencia-0-1 | 2PC_RESOLVIDA_POR_CONSULTA {decisao=COMMIT, txId=65188ca1}
  agencia-0-1 | 2PC_COMMIT_APLICADO {txId=65188ca1, operacoes=DEBITO}
  agencia-2-1 | 2PC_CONCLUIDA {txId=65188ca1, decisao=COMMIT}
  ```
- **Invariante:** respeitado. Os R$ 50 saíram de uma conta e chegaram à outra, e a soma continuou R$ 1600.

### Cenário 5 — o bloqueio do 2PC (`bloqueio.png` e `bloqueio-resolvido.png`)

- **O que fiz:** igual ao cenário 3, mas logo depois da queda rodei `docker compose stop agencia-2` para a líder não voltar.
- **Esperado:** os participantes registram `2PC_BLOQUEADA_AGUARDANDO_COORDENADOR`, a conta mostra `reservado > 0` e um saque do valor reservado é recusado com 422.
- **Observado:**
  - a conta 0 ficou com `saldo 550,0 | reservado 50,0 | disponivel 500,0`;
  - `POST /contas/0/saque` com valor 550 respondeu **HTTP 422 Saldo insuficiente**, porque os R$ 50 em dúvida não podem ser gastos;
  - o `/2pc/transacoes` das Agências 0 e 1 mostrou a transação `8ce8ef8d` em `PREPARADO`, com `coordenador=2`, fora do ar;
  - enquanto a Agência 2 esteve parada, o Bully elegeu a Agência 1 como líder, mas a transação continuou bloqueada (ver pergunta 4).

  Com `docker compose start agencia-2`, a líder voltou, rodou `recuperar()` e o bloqueio terminou:
  ```
  agencia-2-1 | [Vetor [0, 0, 1]] 2PC_ABORTO_PRESUMIDO {txId=8ce8ef8d}
  agencia-1-1 | 2PC_RESOLVIDA_POR_CONSULTA {txId=8ce8ef8d, decisao=ABORT}
  agencia-1-1 | 2PC_ABORT_APLICADO {txId=8ce8ef8d, operacoes=CREDITO}
  agencia-0-1 | 2PC_ABORT_APLICADO {txId=8ce8ef8d, operacoes=DEBITO}
  ```
- **Invariante:** respeitado depois que o coordenador voltou. Durante o bloqueio, a soma também não mudou: o dinheiro estava reservado, não perdido.

### O que os testes revelaram além do esperado

- **Relógio vetorial zerado (Pergunta 3 da Parte A, observado de verdade).** Toda agência reiniciada voltou a contar do zero: `[Vetor [4, 0, 0]]` na Agência 0 do cenário 2, e `[Vetor [0, 0, 1]] 2PC_ABORTO_PRESUMIDO` e `[Vetor [0, 0, 5]] 2PC_INICIO` na Agência 2 (recriada pelo `docker compose up` para trocar a variável de falha). Nos logs, os eventos da Agência 2 aparecem com contadores menores que os de eventos anteriores dela mesma, que os participantes já tinham visto (`156` na terceira posição). Isso confirma o problema descrito na resposta 17.3.
- **Quem resolve primeiro.** No cenário 2, a Agência 0 resolveu a dúvida pela **consulta** (`2PC_RESOLVIDA_POR_CONSULTA`) antes da reentrega do coordenador chegar, porque a resolução roda assim que a agência fica pronta. As duas vias levam ao mesmo resultado, e a segunda a chegar não tem efeito, graças à idempotência.

### 1. No cenário 2, o coordenador decidiu ABORT por timeout, mas o participante votou SIM em disco. Por que não há inconsistência? Quem "vence"?

Porque o voto SIM não é uma decisão, é só uma promessa de aceitar a decisão do coordenador, qualquer que seja. Quem decide é sempre o coordenador, e ele gravou ABORT. O participante que votou SIM está apenas preparado: reservou o dinheiro, mas não aplicou nada. Ele pode cumprir tanto um COMMIT quanto um ABORT, e um ABORT só libera a reserva. Quem "vence" é o coordenador.

O participante fica sabendo de duas formas: ao reiniciar, ele encontra a participação em `PREPARADO` no disco, fica em dúvida e pergunta ao coordenador (`GET /2pc/status/{txId}` → ABORT, o que gerou `2PC_RESOLVIDA_POR_CONSULTA` no log), ou recebe o ABORT pela reentrega periódica do coordenador. Seria inconsistente se o coordenador tivesse decidido COMMIT sem ter recebido o SIM, o que o código nunca faz (timeout conta como NAO).

### 2. No cenário 5, o dinheiro fica preso enquanto o coordenador está fora. É falha de segurança (safety) ou de disponibilidade (liveness)?

É uma falha de **liveness** (disponibilidade/progresso), não de safety. Safety é "nada de errado acontece": nenhum dinheiro foi criado ou destruído, os dois participantes continuam coerentes (os dois em `PREPARADO`), a soma dos saldos ficou em R$ 1600 e o saque que tentaria gastar o dinheiro reservado foi recusado. Liveness é "algo de bom acaba acontecendo": a transação não termina enquanto o coordenador estiver fora, e os R$ 50 ficam indisponíveis por tempo indeterminado.

O 2PC escolhe deliberadamente sacrificar a liveness para preservar a safety. Um participante bloqueado poderia "destravar" decidindo sozinho, mas isso arriscaria uma decisão diferente da do coordenador. Quando o coordenador voltou, a transação terminou, o que mostra que o problema era de progresso, não de correção.

### 3. No cenário 4, o cliente recebeu erro, mas a transferência se completou depois. Isso é aceitável para um banco? O que a API poderia oferecer?

Do ponto de vista dos saldos, está correto: a transferência foi decidida, gravada e aplicada nas duas contas, e nenhum dinheiro sumiu. Mas a experiência é ruim e perigosa. Um cliente que recebe "503 Coordenador indisponível" provavelmente tenta de novo e faz a transferência **duas vezes**. Num banco, isso não é aceitável sem algum mecanismo extra, porque a resposta de erro não diz o que realmente aconteceu.

O que a API poderia oferecer:

- **Consulta do resultado por `txId`.** A transferência deveria devolver o `txId` logo no começo (ou aceitar um id gerado pelo cliente), e a API deveria ter uma rota como `GET /transferencias/{txId}` que responde COMMIT, ABORT ou EM_ANDAMENTO. É o papel do comprovante consultável da Parte F, gravado no S3/DynamoDB e lido pela Lambda `consultar-comprovante`.
- **Chave de idempotência.** O cliente manda um cabeçalho `Idempotency-Key`. Se repetir o pedido com a mesma chave, recebe o resultado da primeira tentativa, sem uma segunda transferência.
- **Resposta assíncrona.** Para transações demoradas, devolver `202 Accepted` com o `txId` e deixar o cliente consultar o status (ou receber uma notificação), em vez de um erro.
- A própria mensagem do 503 já avisa: "Nada foi aplicado ou o 2PC resolverá sozinho; consulte o saldo e tente novamente". É um paliativo, porque o cliente não tem como saber qual das duas coisas aconteceu.

### 4. Se a líder cair e o Bully eleger outra, quem resolve as transações em andamento da líder antiga? O código cobre esse caso?

Não cobre: só a líder antiga resolve as transações dela. Cada participação guarda o id do coordenador (`coordenador=2`), e o participante em dúvida sempre pergunta ao **mesmo** coordenador (`AgenciaConfig.urlDe(p.coordenador) + "/2pc/status/..."`). A coordenação, por sua vez, só existe no disco da Agência 2. A nova líder não tem o registro dessas transações e não sabe que elas existem.

Foi o que aconteceu no cenário 5: com a Agência 2 parada, o Bully elegeu a Agência 1, que passou a coordenar as transferências **novas**. A transação `8ce8ef8d` continuou bloqueada nas Agências 0 e 1 até a Agência 2 voltar e rodar `recuperar()`. O próprio roteiro deixa isso fora do escopo: "transações em andamento são resolvidas na recuperação, não por quem assume a liderança".

O que faltaria para a nova líder assumir:

- **Um log de decisões replicado.** O coordenador precisaria gravar a decisão em mais de uma agência antes de entregá-la (por exemplo, na maioria das agências), para que a nova líder pudesse consultá-la. Na prática, isso é um protocolo de consenso (Paxos/Raft) para o log de decisões.
- **Terminação cooperativa.** Os participantes em dúvida poderiam perguntar uns aos outros: se algum já recebeu a decisão, ou se algum votou NAO (o que garante ABORT), todos podem terminar. Mas se todos votaram SIM e ninguém recebeu a decisão, continuam bloqueados. Esse é exatamente o limite do 2PC.
- **3PC.** O Three-Phase Commit acrescenta uma fase de "pré-commit" para que um novo coordenador consiga decidir com segurança, sob a hipótese de que não há partição de rede.

---

## 21. Sprint 4 — Parte E: Observabilidade das transações (Seções 9.2 e 9.3)

Código: `agencia/transacoes.js`, que consulta `GET /2pc/transacoes` (rota interna, com o token) das 3 agências. Ele mostra um resumo por agência (quantas coordenações e participações há em cada estado, e o vetor) e detalha as transações mais recentes mais tudo que ainda não terminou. Uso: `node agencia/transacoes.js` (as 3 mais recentes), `node agencia/transacoes.js 5` ou `node agencia/transacoes.js <prefixo do txId>`. O token vem de `TOKEN_INTERNO` ou do `.env`. O script não depende de pacotes (usa o `fetch` do Node 18+); o `agencia/package.json` só marca o arquivo como módulo ES.

Como o Node não está instalado nesta máquina, o `scripts/sprint4/parte-e.cmd` roda o mesmo script com o Node de um container (`docker run node:22-alpine`), ligado à rede do compose. Por isso as URLs aparecem como `http://agencia-0:4000` no print.

### Tarefa 1 — depois de uma transferência bem-sucedida (`transacoes-js.png`)

Transferência de R$ 30 da conta 0 para a conta 1, pedida à Agência 1 (`txId bb617aa2`):

```
=== Agência 0 ===  [participante] bb617aa2  DEBITO  conta 0 valor 30  estado=COMMITADO  coordenador=2
=== Agência 1 ===  [participante] bb617aa2  CREDITO conta 1 valor 30  estado=COMMITADO  coordenador=2
=== Agência 2 ===  [coordenador]  bb617aa2  estado=CONCLUIDA  decisao=COMMIT Ag0:DEBITO=SIM(ok) Ag1:CREDITO=SIM(ok)
```

- **Quem é o coordenador:** a Agência 2, a líder do Bully, embora o pedido tenha chegado pela Agência 1. Só ela tem a entrada `[coordenador]`; as participações das Agências 0 e 1 guardam `coordenador=2`.
- **Estados que aparecem:** no coordenador, `CONCLUIDA` com `decisao=COMMIT`, os dois votos SIM e as duas confirmações `(ok)`; nos participantes, `COMMITADO`. O resumo também mostra o histórico dos testes anteriores (por exemplo, `14 ABORTADO, 6 COMMITADO` na Agência 0), porque o estado é durável e nada é apagado.

### Tarefa 2 — durante o bloqueio (`transacoes-js-bloqueio.png`)

Mesmo procedimento do cenário 5 (`FALHA_2PC_2=coordenador-antes-de-decidir` e `docker compose stop agencia-2` logo depois da queda):

```
=== Agência 0 ===  resumo: participações [14 ABORTADO, 6 COMMITADO, 1 PREPARADO]
                   [participante] c97df0f6  DEBITO  conta 0 valor 30  estado=PREPARADO  coordenador=2
=== Agência 1 ===  resumo: participações [5 ABORTADO, 4 COMMITADO, 1 PREPARADO]
                   [participante] c97df0f6  CREDITO conta 1 valor 30  estado=PREPARADO  coordenador=2
=== Agência 2 ===  fora do ar
```

- **Nos participantes:** `PREPARADO`. Os dois votaram SIM (a Agência 0 com o valor reservado) e estão em dúvida, esperando o coordenador 2.
- **No coordenador:** não dá para ver, porque ele está fora do ar. Pelo disco dele, a transação estava em `PREPARANDO` (caiu antes de gravar a decisão). Quando a Agência 2 voltou, o mesmo script mostrou a coordenação `c97df0f6` em `CONCLUIDA` com `decisao=ABORT` (aborto presumido) e as duas participações em `ABORTADO`. Os votos aparecem como `-`, porque a queda aconteceu antes de o coordenador gravar os votos recebidos.

### 1. O estado das transações só cresce. Num sistema real isso é um problema? Que política de limpeza você proporia?

É um problema. O arquivo de estado é regravado inteiro a cada mudança (`EstadoDuravel.salvar()`), então cada transação antiga deixa todas as gravações mais lentas, e o arquivo cresce sem limite. Depois dos testes, a Agência 0 já tinha 21 participações e a Agência 2, 13 coordenações; num banco de verdade seriam milhões por dia. O `GET /2pc/transacoes` também fica cada vez maior.

Política proposta:

- **Só apagar o que terminou de verdade.** No coordenador, só coordenações `CONCLUIDA`, ou seja, com todos os participantes tendo confirmado a decisão. Uma coordenação `DECIDIDA` nunca pode sair, porque ainda há quem precise receber a decisão. No participante, só participações `COMMITADO` ou `ABORTADO`. Uma participação `PREPARADO` nunca sai.
- **Esperar um prazo de retenção** (por exemplo, 7 dias depois de concluída) e mover o registro para um arquivo morto (log de auditoria, S3), em vez de simplesmente apagar. Um banco precisa do histórico.
- **Cuidado com o aborto presumido.** Se o coordenador apagar uma transação que terminou em COMMIT e depois um participante perguntar por ela (`GET /2pc/status/{txId}`), a resposta será "desconhecida → ABORT", o que está **errado**. Por isso, o coordenador só pode esquecer uma transação depois de ter certeza de que nenhum participante vai perguntar de novo: a regra de só apagar `CONCLUIDA` garante isso, porque todos já confirmaram. Com aborto presumido, é seguro esquecer rápido as transações abortadas (perguntar por elas dá ABORT de qualquer jeito); as que terminaram em COMMIT precisam esperar todas as confirmações.
- **Participante antes do coordenador.** O participante deve apagar a participação só depois de aplicar a decisão e confirmar. Se perder o registro de um `PREPARADO`, esquece uma promessa.

### 2. Em que situação o relógio vetorial ajuda a entender uma falha do 2PC que o horário de parede não ajudaria?

O horário de parede de cada container vem do relógio da máquina e só diz quando cada agência escreveu a linha, não **o que cada uma já sabia** nesse momento. Os relógios podem estar dessincronizados, e as mensagens se cruzam. O vetor mostra a causalidade.

Situação concreta, vista nos testes (cenário 4 da Parte D): o coordenador gravou `2PC_DECISAO_COMMIT` e caiu; os participantes registraram `2PC_BLOQUEADA_AGUARDANDO_COORDENADOR` e depois `2PC_RESOLVIDA_POR_CONSULTA`. Para provar que o participante **não** sabia da decisão quando ficou bloqueado, basta comparar os vetores: o evento de bloqueio da Agência 1 (`[102, 108, 156]`) tem a posição da Agência 2 menor que a da decisão (`[99, 95, 159]`), então a decisão ainda não tinha chegado até ele. Já o `RESOLVIDA_POR_CONSULTA` vem depois de ele receber a resposta do coordenador. Pelo horário, os dois eventos poderiam estar a milissegundos um do outro, em máquinas com relógios diferentes, e não dariam como saber se houve ou não comunicação entre eles.

Outro uso: separar o que é concorrente do que é causal. Duas decisões em agências diferentes com vetores incomparáveis aconteceram sem conhecimento uma da outra. Os testes também mostraram o limite do vetor: quando uma agência reinicia, ele volta a zero (`[0, 0, 1] 2PC_ABORTO_PRESUMIDO`), e a comparação com eventos anteriores dela deixa de fazer sentido (pergunta 17.3).

## 22. Sprint 4 — Parte F: Nuvem local com LocalStack (Seção 10)

Código e infraestrutura:

- `agencia/.../services/EventosNuvem.java`: depois que o coordenador grava a decisão em disco, publica um evento no tópico SNS `iceibank-transacoes` (`txId`, `resultado`, contas, valor, coordenador, `decididaEm`). Só fica ativo quando `SNS_TOPIC_ARN` está definido; usa o AWS SDK v2 com `endpointOverride` para o LocalStack (`AWS_ENDPOINT_URL`), limite de 2 s por chamada e uma thread separada, para que a nuvem nunca atrase nem derrube a transferência. Registra `NUVEM_EVENTO_PUBLICADO` ou `NUVEM_PUBLICACAO_FALHOU`.
- `serverless/gerar-comprovante/index.mjs` (Node 20, código do roteiro): recebe as mensagens da fila SQS, grava o comprovante em `s3://iceibank-comprovantes/comprovantes/<txId>.json` e na tabela DynamoDB `comprovantes` (com `attribute_not_exists(txId)`), e devolve `batchItemFailures` para as mensagens que falharem.
- `serverless/consultar-comprovante/handler.py` (Python 3.12, a segunda Lambda): atrás do API Gateway em `GET /comprovantes/{txId}`. Lê o item no DynamoDB e o JSON no S3; responde 404 se o comprovante não existe e 400 sem `txId`.
- `localstack/init.sh`: cria tópico, fila, inscrição (entrega crua), bucket, tabela, papel IAM, as duas Lambdas, o event source mapping fila → Lambda e a API REST com o estágio `dev`. Pode ser executado de novo sem erro (cada recurso é verificado antes de ser criado).
- `docker-compose.yml`: serviço `localstack` no perfil `nuvem` (`docker compose --profile nuvem up`). Sem o perfil, as agências sobem como antes e simplesmente não publicam eventos.
- Fluxo: `Coordenador2PC` → SNS → SQS → Lambda `gerar-comprovante` → S3 + DynamoDB; e cliente → API Gateway → Lambda `consultar-comprovante` → DynamoDB + S3.

Roteiro dos testes: `scripts/sprint4/parte-f.cmd` (tudo, inclusive repetir os cenários 2 e 3 da Parte D com a nuvem ligada) ou `parte-f-sem-falhas.cmd` (só a Parte F).

### Tarefa 1 — LocalStack no ar (`localstack-saude.png`)

`GET /_localstack/health` mostra `sns`, `sqs`, `lambda`, `s3`, `dynamodb`, `apigateway` e `iam` em `running`, e o `docker compose ps` mostra as 3 agências e o `localstack (healthy)`. O `init.sh` termina imprimindo o `API_ID` e a URL da API.

### Tarefa 2 — comprovantes no S3 e no DynamoDB (`comprovante-s3-dynamo.png`)

Duas transferências pela Agência 1: R$ 20 da conta 0 para a 1 (`c6a2cb8c`, COMMIT) e R$ 99.999 (`904f484c`, ABORT por saldo insuficiente). A Agência 2 (coordenadora) registrou `NUVEM_EVENTO_PUBLICADO` para as duas, e cerca de 3 s depois os dois arquivos estavam no bucket e os dois itens na tabela:

```
2026-12-06 19:44:06   251 904f484c-bfc0-44de-abc3-51302520b088.json
2026-12-06 19:44:06   245 c6a2cb8c-ae21-4231-99fa-c75a5c256890.json
{"txId":"c6a2cb8c-...","resultado":"COMMIT","idOrigem":0,"idDestino":1,"valor":20,"coordenador":2,
 "decididaEm":"2026-12-06T19:44:03.759Z","emitidoEm":"2026-12-06T19:44:06.254Z","mensagem":"Transferencia concluida."}
```

A transferência abortada também gera comprovante (com `mensagem: "Transferencia nao realizada."`): o cliente tem como provar que o banco recusou, não só que aceitou.

### Tarefa 3 — consulta pela API (`api-comprovante.png`)

`GET http://localhost:4566/restapis/<API_ID>/dev/_user_request_/comprovantes/<txId>` devolveu HTTP 200 com o comprovante de cada uma (COMMIT e ABORT) e HTTP 404 `{"erro": "Comprovante 00000000-nao-existe não encontrado."}` para um id inexistente.

### Tarefa 4 — a nuvem fora do ar (`nuvem-fora-do-ar.png`)

Com `docker compose stop localstack`, uma transferência de R$ 10 (`9cdfc684`) foi concluída normalmente (HTTP 200, COMMIT). Nos logs da Agência 2: `2PC_DECISAO_COMMIT`, `2PC_CONCLUIDA` e só depois `NUVEM_PUBLICACAO_FALHOU {erro=ApiCallTimeoutException}`. Depois de religar o LocalStack, a API respondeu 404 para esse `txId`.

**Por que não há comprovante dessa transferência?** O evento só existe no momento em que o coordenador tenta publicá-lo; se o SNS não responde, a tentativa é registrada no log e descartada. Nada guarda o evento para tentar de novo, e a fila SQS nunca recebeu a mensagem (o SNS estava fora), então a Lambda nunca rodou. A transferência está correta (o 2PC não depende da nuvem), mas o comprovante se perdeu. A solução seria um **outbox** (pergunta 3).

### Regressão — falhas do 2PC com a nuvem ligada (`falha-participante-nuvem.png` e `falha-coordenador-nuvem.png`)

Os cenários 2 e 3 da Parte D, repetidos com o LocalStack ativo, deram o mesmo resultado de antes: ABORT por timeout no cenário 2, ABORT presumido depois do reinício no cenário 3, soma dos saldos 1600 e nenhuma reserva presa. Publicar na nuvem não mudou o protocolo.

### 1. A Lambda `gerar-comprovante` pode receber a mesma mensagem mais de uma vez. Por que isso acontece e como o código lida com isso?

O SQS garante entrega **pelo menos uma vez**, não exatamente uma vez. A mesma mensagem volta à fila se a Lambda falhar ou demorar mais que o visibility timeout, ou se o SQS entregar uma duplicata (raro, mas previsto). Do lado do produtor, uma publicação no SNS que deu timeout mas chegou também pode virar duas mensagens se alguém tentar de novo.

O código é idempotente pelo `txId`, que é a chave natural do comprovante:

- No DynamoDB, o `PutItem` usa `ConditionExpression: attribute_not_exists(txId)`. A segunda gravação falha com `ConditionalCheckFailedException`, que a Lambda trata como "já processado" (sucesso), e não como erro.
- No S3, a chave é `comprovantes/<txId>.json`. Gravar de novo sobrescreve o mesmo objeto: continua havendo um arquivo só, com os mesmos dados da transferência (só o `emitidoEm` muda; o DynamoDB guarda o da primeira vez). Para ficar idêntico, o `emitidoEm` poderia vir do evento (`decididaEm`) em vez do relógio da Lambda.

Resultado: processar a mesma mensagem duas vezes deixa um comprovante só. É a mesma ideia da chave de participação `txId:tipo` do participante 2PC (pergunta 18.2).

### 2. Para que serve o `batchItemFailures`? O que aconteceria sem ele?

A Lambda recebe as mensagens da fila em lotes (até 10 por padrão). Sem `batchItemFailures`, o resultado é tudo ou nada: se uma mensagem do lote der erro e a função lançar exceção, o SQS devolve **o lote inteiro** à fila, e as mensagens que já tinham sido processadas voltam a ser processadas (é por isso que a idempotência da pergunta 1 é obrigatória). Se a função engolir o erro e retornar sucesso, a mensagem que falhou é apagada e se perde.

Com `batchItemFailures` (e `ReportBatchItemFailures` no event source mapping), a Lambda devolve só os `itemIdentifier` das mensagens que falharam. O SQS apaga as que deram certo e devolve só essas à fila. Depois de algumas tentativas, uma mensagem que sempre falha deveria ir para uma DLQ (dead-letter queue), em vez de voltar para sempre; isso ficaria como melhoria.

### 3. Na tarefa 4, o comprovante se perdeu. Como o padrão outbox resolveria isso?

Hoje a decisão vai para o disco e o evento vai para o SNS em dois passos independentes. Se o segundo falhar, o primeiro não é desfeito, e o evento se perde: é exatamente a escrita dupla que o 2PC evita entre as agências, só que agora entre a agência e a nuvem.

Com **outbox**, o evento é gravado **na mesma escrita atômica da decisão**: no `EstadoDuravel`, a coordenação ganharia um campo como `eventoPublicado: false` (ou uma lista `outbox` no mesmo arquivo), salvo junto com `decisao=COMMIT` pelo mesmo `salvar()` (arquivo temporário + `ATOMIC_MOVE`). Uma tarefa periódica, igual à reentrega do 2PC que já roda a cada 3 s, leria os eventos pendentes, tentaria publicar e só marcaria `eventoPublicado: true` depois de o SNS confirmar. Se a agência cair ou o LocalStack estiver fora, o evento continua no disco e sai quando tudo voltar.

Isso gera entrega pelo menos uma vez (a agência pode cair depois de publicar e antes de marcar), e por isso a Lambda já precisa ser idempotente (pergunta 1). Outbox + consumidor idempotente juntos dão o efeito de "exatamente uma vez".

### 4. Containers (as agências) vs. serverless (as Lambdas): quando usar cada um? Por que o 2PC não poderia ser uma Lambda?

As agências são **processos de longa duração com estado**: guardam o estado do 2PC em disco (volume), mantêm o relógio vetorial em memória, participam da eleição Bully, rodam tarefas periódicas (reentrega a cada 3 s, resolução de dúvidas) e precisam ser endereçáveis por URL fixa para que as outras agências as chamem. Uma Lambda não oferece nada disso: não tem disco persistente (só `/tmp` efêmero), não tem processo vivo entre invocações, não recebe chamadas diretas de outras instâncias e pode ter várias cópias rodando em paralelo. Um coordenador 2PC precisa ser um único processo, com estado durável e capaz de se recuperar (`recuperar()` no `@PostConstruct`), o oposto do modelo serverless.

As Lambdas servem bem para o que está **fora do caminho crítico e não tem estado próprio**: reagir a um evento (gerar o comprovante) ou responder a uma consulta simples. Todo o estado delas fica em serviços gerenciados (S3, DynamoDB), elas escalam sozinhas com a fila, custam zero quando não há tráfego e não precisam de servidor. Em resumo: containers para o núcleo com estado e protocolo; serverless para tarefas curtas, sem estado e orientadas a eventos.

### 5. O que muda entre o LocalStack e a AWS de verdade? Que cuidados o teste local não cobre?

O código é o mesmo; no Java, a única diferença é o `endpointOverride` (que viria vazio na AWS), e as credenciais deixariam de ser `test/test`. O que o emulador não reproduz:

- **IAM de verdade.** No LocalStack o papel da Lambda é aceito sem conferir permissões. Na AWS, seria preciso uma política mínima (`s3:PutObject` só no bucket, `dynamodb:PutItem`/`GetItem` só na tabela, `sqs:ReceiveMessage`/`DeleteMessage` só na fila) e a política de acesso do SNS para a fila.
- **Rede e latência.** Aqui tudo roda na mesma máquina, em milissegundos. Na AWS, o timeout de 2 s do SDK e a cold start da Lambda (a primeira execução local também demorou) precisariam ser medidos de novo.
- **Garantias e limites.** Duplicatas do SQS, throttling, cotas de concorrência da Lambda, consistência do DynamoDB e limites do API Gateway quase não aparecem no emulador.
- **Custo, segurança e operação.** A API pública precisaria de autenticação (hoje qualquer um com o `txId` lê o comprovante), HTTPS, logs no CloudWatch e alarmes, e cada requisição custa dinheiro.
- **Infraestrutura como código.** O `init.sh` usa a CLI recurso a recurso; na AWS, o certo seria Terraform/CloudFormation/SAM, com o estado da infraestrutura versionado.

O LocalStack é ótimo para desenvolver e testar a integração (formatos de evento, permissões básicas, o fluxo SNS → SQS → Lambda) sem conta nem custo, mas não substitui um teste numa conta real antes de ir para produção.

## 23. Sprint 4 — Funcionalidade Adicional

### `GET /saude` e healthcheck do Docker

**O problema.** Com as agências em containers, o Docker só sabia se o processo estava vivo. Ele não percebia uma agência que não consegue gravar o estado (e, portanto, não pode votar SIM nem registrar uma decisão), nem havia um jeito rápido de ver, numa agência, se ela tem dinheiro preso numa transação em dúvida ou se o comprovante na nuvem deixou de ser gerado. Para descobrir isso era preciso cruzar `/bully/status`, `/2pc/transacoes` (com o token interno) e os logs.

**Backend:** novo endpoint `GET /saude` (`controller/SaudeController.java`), público como o `/bully/status`, que responde em uma chamada, sem consultar as outras agências:

```json
{"agencia":2,"status":"UP","alertas":[],
 "disco":{"livreMB":972141,"ok":true,"pasta":"/dados"},
 "eleicao":{"lider":2,"souLider":true,"eleicaoEmAndamento":false},
 "transacoes2pc":{"participacoesEmDuvida":0,"coordenacoesPendentes":0,"valorReservado":0.0,"contas":1},
 "nuvem":{"ativa":true,"ultimaPublicacao":"OK","ultimaPublicacaoEm":"2026-12-06T20:00:35Z"},
 "noArHaSegundos":139,"verificadoEm":"2026-12-06T20:00:38Z"}
```

- **disco:** grava e apaga um arquivo de teste em `/dados` (o volume do estado) e confere o espaço livre (mínimo de 10 MB).
- **eleicao:** a líder que a agência conhece e se há eleição em andamento.
- **transacoes2pc:** participações `PREPARADO` (em dúvida), coordenações ainda não `CONCLUIDA` e o total reservado nas contas.
- **nuvem:** se a publicação no SNS está ativa e o resultado da última tentativa (o `EventosNuvem` passou a guardar isso).

Três níveis de status:

| status | HTTP | quando |
| --- | --- | --- |
| `UP` | 200 | tudo certo |
| `DEGRADADO` | 200 | sem líder, transação em dúvida, coordenação pendente ou a última publicação no SNS falhou; cada motivo vira uma linha em `alertas` |
| `DOWN` | 503 | não conseguiu gravar no disco de estado |

**Docker:** o `docker-compose.yml` ganhou um `healthcheck` nas 3 agências (`curl -f http://localhost:<porta>/saude` a cada 10 s, 3 falhas seguidas = `unhealthy`, 60 s de tolerância na subida), e a imagem passou a ter o `curl`. O `docker compose ps` mostra `(healthy)`/`(unhealthy)` ao lado de cada agência.

**Por que DEGRADADO responde 200.** O healthcheck serve para o Docker decidir se o container está quebrado. Uma transação em dúvida, a falta de líder durante uma eleição ou o LocalStack fora do ar não são defeitos desta agência: reiniciá-la não resolveria nada e ainda derrubaria as outras contas que ela atende. Já uma agência que não consegue gravar no disco não pode cumprir o 2PC (a promessa do voto SIM tem de ser durável), então ela fica `unhealthy`.

**Evidências** (`scripts/sprint4/saude.cmd`):

- `saude-up.png`: as 3 agências e o LocalStack `(healthy)`, `GET /saude` em `UP` nas 3 e a resposta completa da líder, com a última publicação no SNS `OK`.
- `saude-bloqueio.png`: o cenário 5 da Parte D. Com a coordenadora fora do ar depois do voto, as Agências 0 e 1 respondem `DEGRADADO` com o alerta "1 participação(ões) em dúvida" (a Agência 0 mostra R$ 50 reservados) e a nova líder (Agência 1) já eleita; mesmo assim continuam `(healthy)`. Quando a Agência 2 volta, o aborto presumido resolve a transação e as duas voltam a `UP`.
- `saude-nuvem.png`: com o LocalStack parado, a transferência conclui, mas a líder passa a `DEGRADADO` com o alerta de que o comprovante não foi gerado (o caso da tarefa 4 da Parte F, agora visível sem ler logs). Com o LocalStack de volta, a próxima publicação dá `OK` e o status volta a `UP`.

**Por que esta funcionalidade:** ela junta os temas do sprint. O disco é o que torna o 2PC possível (Parte A), as transações em dúvida são o bloqueio do 2PC (Parte D) e a nuvem é a Parte F. É também o que um operador olharia primeiro num sistema em containers: o Docker (ou um orquestrador como o Kubernetes) usa o healthcheck para saber quando reiniciar ou tirar uma instância do ar.

## 24. Sprint 4 — Continuidade dos sprints anteriores

O que os Sprints 1 a 3 entregaram continua funcionando com as agências em containers e o 2PC (`scripts/sprint4/continuidade.cmd`):

- **JWT (Sprint 1):** sem token, `GET /contas/0` responde 401; o login emite o token, senha errada dá 401 e um token emitido por uma agência é aceito pelas outras (mesma chave). As rotas `/2pc/**` usam o token interno, separado do JWT dos usuários.
- **Portas e CORS:** o compose publica as portas `4093`–`4095` dos sprints anteriores, então o frontend e o app não mudaram de endereço; o preflight vindo do Live Server (`http://127.0.0.1:5500`) recebe `Access-Control-Allow-Origin`.
- **Contratos do frontend e do app:** a resposta de `POST /transferencias` manteve `mensagem` (COMMIT) e `erro` (ABORT), os campos que as duas telas mostram, e ganhou `txId`, `resultado` e `coordenador`. `GET /bully/status` (painel de liderança, Sprint 3) e `POST /contas/{id}/sincronizar` (fila offline do app: 200 com o vetor atual, 409 com um vetor antigo) respondem como antes. A transferência sincronizada também passa pelo 2PC.
- **Frontend web:** o script serve a pasta `frontend/` na porta 5500 (como o Live Server), abre num Edge sem janela, faz login, consulta a conta 0 e transfere R$ 25 para a conta 1 pela interface. A tela mostra "Transferência concluída pelo 2PC", o coordenador e o `txId`, e o painel de liderança mostra a Agência 2 como líder com as 3 no ar.

Evidências: `continuidade-api.png` e `continuidade-frontend.png`.

---

## Declaração de uso de IA (Sprint 4)

Este sprint foi desenvolvido com apoio do Claude (Anthropic), usado para adaptar ao Java o código de referência em Node.js do roteiro (persistência atômica, participante e coordenador do 2PC, token interno, `transacoes.js`), escrever o Docker Compose, as Lambdas e o `init.sh` do LocalStack, criar os scripts de teste que geram os prints e redigir as respostas acima a partir dos resultados reais dos testes. Todo o código foi revisado, executado e testado por mim (prints em `evidencias/sprint4/`), e sei explicar e defender cada trecho entregue.
