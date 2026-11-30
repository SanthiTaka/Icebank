# 🏦 ICEIBank

Banco distribuído didático, desenvolvido em **Java 17+ / Spring Boot 3.4** (backend) e **Flutter** (app mobile), na disciplina **Laboratório de Desenvolvimento de Aplicações Móveis e Distribuídas** (Engenharia de Software, PUC Minas).

O mesmo código roda três vezes, uma por agência. Cada agência é dona de uma partição das contas (`agencia = idConta % 3`).

| Sprint | Tecnologia            | Conceito de Sistemas Distribuídos                 | Branch     |
| ------ | --------------------- | ------------------------------------------------- | ---------- |
| 1      | API REST / MVC + web  | Relógio de Lamport, JWT                           | `sprint-1` |
| 2      | RabbitMQ (pub/sub)    | Relógio vetorial                                  | `sprint-2` |
| 3      | App Flutter           | Consenso: eleição de líder (Bully) + offline-first | `sprint-3` |
| 4      | Containers            | Transações distribuídas (2PC/Saga)                | -          |

| Agência   | Porta  | Contas                |
| --------- | ------ | --------------------- |
| Agência 0 | `4093` | IDs `0, 3, 6, 9...`   |
| Agência 1 | `4094` | IDs `1, 4, 7, 10...`  |
| Agência 2 | `4095` | IDs `2, 5, 8, 11...`  |

As portas são `4000 + OFFSET`, com OFFSET 93 (`AgenciaConfig.java`).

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

### Pré-requisitos

- JDK 17 ou superior (o projeto usa o Maven Wrapper `mvnw`)
- Uma instância RabbitMQ: CloudAMQP (plano gratuito) ou Docker
- VS Code com Live Server (frontend web)
- Flutter SDK + emulador Android ou Chrome (app mobile)

### Backend: três agências

Em **três terminais** PowerShell, dentro de `agencia/`:

```powershell
$env:RABBITMQ_URL="amqps://usuario:senha@host.cloudamqp.com/vhost"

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
| `POST /transferencias`          | `{ "idOrigem": 0, "idDestino": 1, "valor": 30 }`; entre agências vai via RabbitMQ |
| `POST /contas/{id}/sincronizar` | sincronização offline-first (Sprint 3)                       |

Uma agência recusa (400) operações em contas que não são da sua partição.

---

## 📂 Estrutura

```text
Icebank/
├── agencia/                         backend Spring Boot (1 código, 3 agências)
│   └── src/main/java/com/iceibank/agencia/
│       ├── config/                  AgenciaConfig, Security (JWT), CORS, RabbitMQ
│       ├── controller/              Auth, Contas (+sincronizar), Transferencias, Bully
│       ├── services/                RelogioVetorial, CompararVetores, BullyService,
│       │                            TransferenciasService, Mensageria, consumidores...
│       ├── MesclarLogs.java         linha do tempo causal (Sprint 2)
│       └── HistoricoLideranca.java  histórico de lideranças (Sprint 3)
├── app_mobile/                      app Flutter (Sprint 3)
├── frontend/                        frontend web (HTML/CSS/JS)
├── scripts/teste-sincronizacao.ps1  reproduz o 409 da Parte E
├── evidencias/sprint1 | sprint2 | sprint3
└── RESPOSTAS.md                     respostas das perguntas de todos os sprints
```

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
