import { S3Client, PutObjectCommand } from '@aws-sdk/client-s3';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient, PutCommand } from '@aws-sdk/lib-dynamodb';

// Sprint 4 - Parte F: função Lambda acionada pela fila SQS "comprovantes".
// Cada mensagem é o resultado de uma transferência (publicado pela agência
// coordenadora no SNS, que entrega na fila). Para cada uma:
//   1. grava o comprovante (JSON) no bucket S3;
//   2. registra um índice no DynamoDB, com chave txId.
// SQS entrega "pelo menos uma vez", então a função precisa ser IDEMPOTENTE.
// (Código de referência do roteiro do Sprint 4.)
const BUCKET = process.env.BUCKET || 'iceibank-comprovantes';
const TABELA = process.env.TABELA || 'comprovantes';
const ENDPOINT = process.env.AWS_ENDPOINT_URL; // definido no LocalStack; ausente na AWS real

const s3 = new S3Client({ forcePathStyle: Boolean(ENDPOINT) });
const dynamo = DynamoDBDocumentClient.from(new DynamoDBClient({}));

function lerEvento(corpo) {
  const externo = JSON.parse(corpo);
  // Sem "raw message delivery", o SNS embrulha o evento em um envelope com o campo Message.
  return externo.Message ? JSON.parse(externo.Message) : externo;
}

export async function handler(event) {
  const falhas = [];
  for (const registro of event.Records) {
    try {
      const ev = lerEvento(registro.body);
      const comprovante = {
        ...ev,
        emitidoEm: new Date().toISOString(),
        mensagem: ev.resultado === 'COMMIT' ? 'Transferencia concluida.' : 'Transferencia nao realizada.',
      };
      await s3.send(
        new PutObjectCommand({
          Bucket: BUCKET,
          Key: `comprovantes/${ev.txId}.json`,
          Body: JSON.stringify(comprovante),
          ContentType: 'application/json',
        })
      );
      try {
        await dynamo.send(
          new PutCommand({
            TableName: TABELA,
            Item: { txId: ev.txId, resultado: ev.resultado, valor: ev.valor, idOrigem: ev.idOrigem, idDestino: ev.idDestino, emitidoEm: comprovante.emitidoEm },
            ConditionExpression: 'attribute_not_exists(txId)', // reentrega da mesma mensagem: ignora
          })
        );
      } catch (erro) {
        if (erro.name !== 'ConditionalCheckFailedException') throw erro;
      }
    } catch (erro) {
      console.error('falha ao processar', registro.messageId, erro);
      falhas.push({ itemIdentifier: registro.messageId }); // só esta mensagem volta para a fila
    }
  }
  return { batchItemFailures: falhas };
}
