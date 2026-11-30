# ICEIBank - app Flutter (Sprint 3)

App mobile do ICEIBank: login JWT, saldo, depósito, saque, transferência
(local e entre agências) e painel com a agência líder atual (Bully),
atualizado sozinho a cada 3 segundos.

## Primeira execução

Este repositório guarda só o código Dart (`lib/`, `test/`, `pubspec.yaml`) e
o `AndroidManifest.xml` com permissão de internet e HTTP liberado. As pastas
de plataforma são geradas pelo próprio Flutter (o `flutter create` não
sobrescreve arquivos que já existem):

```powershell
cd app_mobile
flutter create --org com.iceibank --project-name app_mobile --platforms android,web .
flutter pub get
flutter run            # escolha o emulador Android ou o Chrome
```

Endereço das agências na tela de login:

| Onde o app roda        | Endereço                  |
| ---------------------- | ------------------------- |
| Emulador Android       | `10.0.2.2`                |
| Chrome (Flutter web)   | `localhost`               |
| Celular físico (Wi-Fi) | IP do PC, ex. `192.168.0.10` |

As portas são as do projeto: 4093, 4094 e 4095 (`4000 + OFFSET 93`).

## Modo offline-first

- **Cache local (Hive):** cada conta consultada fica salva com saldo e
  `vetorAtual`; sem conexão a tela de saldo mostra o último dado conhecido.
- **Fila de pendentes:** depósito, saque ou transferência feitos sem conexão
  com a agência não falham: entram na fila com o vetor conhecido.
- **UI otimista:** o saldo provisório (laranja, itálico) já reflete as
  pendentes, com o saldo confirmado pela agência logo abaixo.
- **Sincronização automática:** ao reconectar (`connectivity_plus`) e a cada
  5 s enquanto houver pendentes, o app envia a fila para
  `POST /contas/{id}/sincronizar`.
- **Conflito (409):** a operação fica marcada como CONFLITO, o app mostra o
  saldo real da conta e a pessoa escolhe "Aplicar mesmo assim" ou "Descartar".

Para testar: consulte a conta online, ative o modo avião no emulador, faça um
depósito (aparece como PENDENTE), desative o modo avião e espere alguns
segundos.
