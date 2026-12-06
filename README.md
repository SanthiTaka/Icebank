# 🏦 ICEIBank

Banco distribuído didático, desenvolvido em **Java 17+ / Spring Boot 3.4** (backend) e **Flutter** (app mobile), na disciplina **Laboratório de Desenvolvimento de Aplicações Móveis e Distribuídas** (Engenharia de Software, PUC Minas).

O mesmo código roda três vezes, uma por agência. Cada agência é dona de uma partição das contas (`agencia = idConta % 3`).

| Sprint | Tecnologia            | Conceito de Sistemas Distribuídos                 | Branch     |
| ------ | --------------------- | ------------------------------------------------- | ---------- |
| 1      | API REST / MVC + web  | Relógio de Lamport, JWT                           | `sprint-1` |
| 2      | RabbitMQ (pub/sub)    | Relógio vetorial                                  | `sprint-2` |
| 3      | App Flutter           | Consenso: eleição de líder (Bully) + offline-first | `sprint-3` |
| 4      | Docker + LocalStack   | Transações distribuídas (2PC), persistência atômica | `sprint-4` |

| Agência   | Porta  | Contas                |
| --------- | ------ | --------------------- |
| Agência 0 | `4093` | IDs `0, 3, 6, 9...`   |
| Agência 1 | `4094` | IDs `1, 4, 7, 10...`  |
| Agência 2 | `4095` | IDs `2, 5, 8, 11...`  |

As portas são `4000 + OFFSET`, com OFFSET 93 (`AgenciaConfig.java`). No Docker (Sprint 4), cada agência também responde em `4000`, `4001` e `4002` (a porta interna do container); as portas `4093`–`4095` continuam publicadas para o frontend e o app.

---

## 🐳 Arquitetura (Sprint 4)

```text
   Frontend web / App Flutter            transacoes.js (observabilidade)
            │ REST + JWT (4093-4095)          │ x-token-interno
            ▼                                 ▼
  ┌──────────────────── docker compose ─────────────────────────────┐
  │  agencia-0 :4000       agencia-1 :4001       agencia-2 :4002     │
  │  volume dados-0        volume dados-1        volume dados-2      │
  │  estado-agencia-0.json (gravação atômica: temp + fsync + rename) │
  │        ▲  2PC: /2pc/preparar, /2pc/decidir, /2pc/status  ▲       │
  │        └─────── coordenador = líder do Bully ────────────┘       │
  │                         │ decisão gravada → evento               │
  │  localstack :4566 (perfil "nuvem")                               │
  │    SNS → SQS → Lambda gerar-comprovante → S3 + DynamoDB          │
  │    API Gateway GET /comprovantes/{txId} → Lambda consultar       │
  └──────────────────────────────────────────────────────────────────┘
```

- **2PC:** toda transferência é coordenada pela líder do Bully. Uma agência que não é a líder repassa o pedido para `POST /2pc/coordenar` da líder (503 se não há líder). Fase 1: cada participante reserva o valor (`saldo − reservado = disponível`), grava o voto em disco e responde SIM/NÃO (timeout de 2 s conta como NÃO). Fase 2: o coordenador grava a decisão **antes** de enviá-la e reentrega a cada 3 s até todos confirmarem.
- **Recuperação:** ao subir, o coordenador aplica aborto presumido às transações sem decisão e retoma a reentrega das decididas. Um participante em dúvida pergunta `GET /2pc/status/{txId}` ao coordenador.
- **Idempotência:** cada participação tem a chave `txId:tipo`; repetir `preparar` ou `decidir` não aplica nada duas vezes.
- **Rotas internas** (`/2pc/**`, chamadas entre agências) exigem o cabeçalho `x-token-interno` (valor do `.env`). As rotas bancárias continuam com JWT.
- **RabbitMQ** ficou opcional (`MENSAGERIA_ATIVA=false` por padrão): o crédito entre agências agora faz parte do 2PC.

---

## 🏗️ Arquitetura (Sprint 3)

```text
   Frontend web (Live Server)        App Flutter (Android / Chrome)
            │                          │  cache Hive + fila offline
            └────────────┬─────────────┘
                         │ REST + JWT        GET /bully/status (a cada 3 s)
        ┌────────────────┼────────────────┐
        ▼                ▼                ▼
  ┌───────────┐    ┌───────────┐    ┌───────────┐
  │ Agência 0 │◄──►│ Agência 1 │◄──►│ Agência 2 │   Bully: eleição, coordenador
  │   :4093   │    │   :4094   │    │   :4095   │   e heartbeat via HTTP
  └─────┬─────┘    └─────┬─────┘    └─────┬─────┘
        └────────────────┼────────────────┘
                RabbitMQ (CloudAMQP) - exchange topic iceibank.eventos
                créditos entre agências + confirmações (Sprint 2)
```

---

## 🚀 Como executar

### Sprint 4: tudo com Docker (recomendado)

Pré-requisito: Docker Desktop (no Windows, com WSL 2).

```powershell
copy .env.example .env          # defina TOKEN_INTERNO (e LOCALSTACK_AUTH_TOKEN para a nuvem)
docker compose up --build -d    # 3 agências
docker compose ps               # aguarde "(healthy)" nas três
```

Com a nuvem local (Parte F):

```powershell
docker compose --profile nuvem up --build -d
docker compose exec localstack sh /scripts/init.sh   # cria tópico, fila, Lambdas, bucket, tabela e API
```

O `.env` não é versionado. Os testes de cada parte, com prints automáticos em `evidencias/sprint4/`, estão em `scripts/sprint4/` (`parte-a.cmd` … `parte-f.cmd`, `saude.cmd`, `continuidade.cmd`).

Estado das transações 2PC (Parte E): `node agencia/transacoes.js` (ou `node agencia/transacoes.js <txId>`).

### Pré-requisitos (sem Docker, como nos Sprints 1-3)

- JDK 17 ou superior (o projeto usa o Maven Wrapper `mvnw`)
- RabbitMQ só se `MENSAGERIA_ATIVA=true` (desde o Sprint 4 é opcional)
- VS Code com Live Server (frontend web)
- Flutter SDK + emulador Android ou Chrome (app mobile)

### Backend: três agências

Em **três terminais** PowerShell, dentro de `agencia/`:

```powershell
$env:TOKEN_INTERNO="troque-este-segredo"   # o mesmo nas três

# Terminal 1
$env:AGENCIA_ID=0; .\mvnw.cmd spring-boot:run
# Terminal 2
$env:AGENCIA_ID=1; .\mvnw.cmd spring-boot:run
# Terminal 3
$env:AGENCIA_ID=2; .\mvnw.cmd spring-boot:run
```

Variáveis opcionais do Bully: `BULLY_HEARTBEAT_MS` (padrão 3000) e `BULLY_TIMEOUT_MS` (padrão 1000).

### Frontend web

Abra a pasta `frontend/` com o Live Server (`http://127.0.0.1:5500`). Login: `admin` / `123456`.

### App Flutter

```powershell
cd app_mobile
flutter create --org com.iceibank --project-name app_mobile --platforms android,web .
flutter pub get
flutter run
```

O `flutter create` só gera as pastas de plataforma que faltam e não sobrescreve o código. Na tela de login, use `10.0.2.2` no emulador Android, `localhost` no Chrome e o IP do PC num celular físico. Mais detalhes em [`app_mobile/README.md`](app_mobile/README.md).

---

## 🗳️ Eleição de líder: algoritmo de Bully (Sprint 3)

| Rota                      | Uso                                                              |
| ------------------------- | ---------------------------------------------------------------- |
| `POST /bully/eleicao`     | `{ "origemId": 0, "vetorEnvio": [..] }`: responde 200 ("OK") e inicia a própria eleição |
| `POST /bully/coordenador` | `{ "liderId": 2, "vetorEnvio": [..] }`: anúncio da nova líder   |
| `GET /bully/lider`        | `{ "idAgencia": 1, "liderAtual": 2 }`                            |
| `GET /bully/status`       | líder, vetor atual e histórico de trocas (funcionalidade adicional) |

- Ao subir, cada agência dispara uma eleição. A de maior ID ativa vence.
- Um anúncio de uma agência **menor** que a receptora é recusado (`LIDER_ANUNCIADO_RECUSADO`) e dispara nova eleição, o que garante a convergência.
- **Heartbeat:** a cada 3 s cada agência consulta a líder. Sem resposta em 1 s, registra `LIDER_NAO_RESPONDEU` e convoca uma eleição (failover automático).
- Todos os eventos de eleição entram no log `.jsonl` com o relógio vetorial.

Histórico de lideranças, a partir dos logs:

```powershell
cd agencia
.\mvnw.cmd -q compile exec:java "-Dexec.mainClass=com.iceibank.agencia.HistoricoLideranca"
```

Também dá para rodar o `main` pelo botão "Run" do VS Code. O `MesclarLogs` do Sprint 2 roda do mesmo jeito.

---

## 📴 Offline-first (Sprint 3)

- `GET /contas/{id}` (e as respostas de depósito, saque e criação) devolve `vetorAtual`, o vetor da agência naquele momento. Leituras não avançam o relógio.
- `POST /contas/{id}/sincronizar` com `{ "tipo": "DEPOSITO" | "SAQUE" | "TRANSFERENCIA", "valor": 50, "vetorConhecido": [..], "idDestino": 4 }`:
  - `vetorConhecido == vetorAtual`: aplica a operação (200);
  - caso contrário: **409** com `vetorAtual` e `contaAtual`, sem aplicar nada.
- O app guarda saldo e vetor em cache (Hive), enfileira as operações feitas sem conexão e mostra o saldo provisório (UI otimista). Ao reconectar, sincroniza sozinho e mostra os conflitos para a pessoa decidir.

Teste do conflito (tarefa 9.5): `.\scripts\teste-sincronizacao.ps1`.

---

## 💳 API bancária (todas exigem `Authorization: Bearer <token>`)

| Método e rota                   | Descrição                                                    |
| ------------------------------- | ------------------------------------------------------------ |
| `POST /auth/login`              | `{ "usuario": "admin", "senha": "123456" }` devolve o token (público) |
| `POST /contas`                  | `{ "titular": "Ana", "saldo": 100 }` (id gerado na partição da agência) |
| `GET /contas` / `GET /contas/{id}` | lista / consulta (com `vetorAtual`)                       |
| `PUT /contas/{id}` / `DELETE /contas/{id}` | atualiza / exclui                                 |
| `POST /contas/{id}/deposito`    | `{ "valor": 25 }`                                            |
| `POST /contas/{id}/saque`       | `{ "valor": 10 }`                                            |
| `GET /contas/{id}/extrato`      | histórico de transações com carimbo vetorial (extra do Sprint 1) |
| `POST /transferencias`          | `{ "idOrigem": 0, "idDestino": 1, "valor": 30 }`; executada com 2PC (200 COMMIT / 422 ABORT / 503 sem líder) |
| `POST /contas/{id}/sincronizar` | sincronização offline-first (Sprint 3)                       |

Uma agência recusa (400) operações em contas que não são da sua partição.

Rotas públicas do Sprint 4: `GET /saude` (estado da agência para o healthcheck do Docker: disco, líder, transações em dúvida e nuvem; `UP`/`DEGRADADO` = 200, `DOWN` = 503).

Rotas internas do 2PC (exigem `x-token-interno`): `POST /2pc/coordenar`, `POST /2pc/preparar`, `POST /2pc/decidir`, `GET /2pc/status/{txId}`, `GET /2pc/transacoes`.

---

## 📂 Estrutura

```text
Icebank/
├── docker-compose.yml               3 agências + LocalStack (perfil nuvem)  (Sprint 4)
├── .env.example                     TOKEN_INTERNO, LOCALSTACK_AUTH_TOKEN, SNS_TOPIC_ARN
├── agencia/                         backend Spring Boot (1 código, 3 agências)
│   ├── Dockerfile                   build em 2 estágios (Maven → JRE 17)
│   ├── transacoes.js                estado das transações 2PC (Sprint 4, Parte E)
│   └── src/main/java/com/iceibank/agencia/
│       ├── config/                  AgenciaConfig, Security (JWT), CORS, RabbitMQ
│       ├── controller/              Auth, Contas (+sincronizar), Transferencias, Bully
│       ├── services/                RelogioVetorial, CompararVetores, BullyService,
│       │                            TransferenciasService, Mensageria, consumidores,
│       │                            EstadoDuravel, Coordenador2PC, Participante2PC,
│       │                            ClienteInterno, FalhasInjetadas, EventosNuvem (Sprint 4)
│       ├── seguranca/               AutenticacaoInternaFilter (x-token-interno)
│       ├── MesclarLogs.java         linha do tempo causal (Sprint 2)
│       └── HistoricoLideranca.java  histórico de lideranças (Sprint 3)
├── app_mobile/                      app Flutter (Sprint 3)
├── frontend/                        frontend web (HTML/CSS/JS)
├── serverless/                      Lambdas gerar-comprovante (Node) e consultar-comprovante (Python)
├── localstack/init.sh               cria SNS, SQS, Lambdas, S3, DynamoDB e API Gateway
├── scripts/teste-sincronizacao.ps1  reproduz o 409 da Parte E (Sprint 3)
├── scripts/sprint4/                 testes do Sprint 4 com prints automáticos
├── evidencias/sprint1 | sprint2 | sprint3 | sprint4
└── RESPOSTAS.md                     respostas das perguntas de todos os sprints
```

---

## 🧪 Evidências do Sprint 4 (`evidencias/sprint4/`)

| Parte | Prints |
| --- | --- |
| A: persistência, containers, token interno | `compose-up`, `persistencia-volume`, `token-interno-401` |
| B: participante | `2pc-participante-commit`, `2pc-participante-abort` |
| C: coordenador | `2pc-commit`, `2pc-abort`, `2pc-abort-conta-inexistente` |
| D: falhas | `falha-participante-fora-do-ar`, `falha-participante`, `falha-coordenador`, `falha-coordenador-apos-decidir`, `bloqueio`, `bloqueio-resolvido` |
| E: observabilidade | `transacoes-js`, `transacoes-js-bloqueio` |
| F: nuvem local | `localstack-saude`, `comprovante-s3-dynamo`, `api-comprovante`, `nuvem-fora-do-ar`, `falha-participante-nuvem`, `falha-coordenador-nuvem` |
| Funcionalidade adicional | `saude-up`, `saude-bloqueio`, `saude-nuvem` |
| Continuidade (JWT, frontend, app) | `continuidade-api`, `continuidade-frontend`, `frontend-reserva`, `frontend-reserva-resolvida` |

---

## 🧪 Evidências do Sprint 3 (`evidencias/sprint3/`)

- `eleicao-inicial.png`: 3 agências convergindo (`/bully/lider` nas 3)
- `failover.png`: líder derrubada e nova eleição automática
- `historico-lideranca.png`: saída do `HistoricoLideranca`
- `app-lider-atual.png` e `app-failover.png`: painel de liderança no app
- `conflito-sincronizacao.png`: 409 no `/sincronizar`
- `app-offline.png` e `app-sincronizacao.png`: operação pendente e sincronização automática
- `funcionalidade-adicional.png`: painel de agências ativas e histórico

---

Projeto acadêmico, PUC Minas. O uso de IA está declarado em `RESPOSTAS.md`.
