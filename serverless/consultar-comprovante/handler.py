"""Sprint 4 - Parte F: Lambda "consultar-comprovante", exposta pelo API Gateway.

GET /comprovantes/{txId}
  200 -> {"txId", "indice": registro do DynamoDB, "comprovante": JSON do S3}
  404 -> o txId não tem comprovante (transferência desconhecida, ou o evento
         nunca chegou à nuvem)
  400 -> sem txId na rota

Lê primeiro o índice no DynamoDB (consulta por chave, barata) e depois o
comprovante completo no S3. O boto3 já vem no runtime Python da Lambda, então
o .zip só leva este arquivo. No LocalStack, o endpoint vem da variável
AWS_ENDPOINT_URL, que ele mesmo injeta no ambiente da função.
"""
import json
import os
from decimal import Decimal

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

TABELA = os.environ.get("TABELA", "comprovantes")
BUCKET = os.environ.get("BUCKET", "iceibank-comprovantes")
ENDPOINT = os.environ.get("AWS_ENDPOINT_URL")

dynamo = boto3.resource("dynamodb", endpoint_url=ENDPOINT)
s3 = boto3.client(
    "s3",
    endpoint_url=ENDPOINT,
    config=Config(s3={"addressing_style": "path"} if ENDPOINT else {}),
)


def _json(valor):
    # o DynamoDB devolve números como Decimal, que o json não sabe serializar
    if isinstance(valor, Decimal):
        return int(valor) if valor == valor.to_integral_value() else float(valor)
    raise TypeError(f"tipo não serializável: {type(valor)}")


def _resposta(status, corpo):
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json", "Access-Control-Allow-Origin": "*"},
        "body": json.dumps(corpo, default=_json, ensure_ascii=False),
    }


def handler(event, context):
    tx_id = (event.get("pathParameters") or {}).get("txId")
    if not tx_id:
        return _resposta(400, {"erro": "Informe o txId: GET /comprovantes/{txId}."})

    try:
        item = dynamo.Table(TABELA).get_item(Key={"txId": tx_id}).get("Item")
    except ClientError as erro:
        return _resposta(502, {"erro": "Falha ao consultar o DynamoDB.", "detalhe": str(erro)})

    if not item:
        return _resposta(404, {"erro": f"Comprovante {tx_id} não encontrado."})

    comprovante = None
    try:
        objeto = s3.get_object(Bucket=BUCKET, Key=f"comprovantes/{tx_id}.json")
        comprovante = json.loads(objeto["Body"].read())
    except ClientError:
        pass  # o índice existe; o comprovante completo é um complemento

    return _resposta(200, {"txId": tx_id, "indice": item, "comprovante": comprovante})
