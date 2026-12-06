#!/bin/sh
# Sprint 4 - Parte F: cria, dentro do LocalStack, os recursos "AWS" do ICEIBank.
# Rode UMA vez a cada vez que o LocalStack subir (ele não guarda estado entre
# reinícios):  docker compose exec localstack sh /scripts/init.sh
#
# Recursos: tópico SNS -> fila SQS -> Lambda gerar-comprovante -> S3 + DynamoDB,
# e a Lambda consultar-comprovante exposta pelo API Gateway em
#   GET /comprovantes/{txId}
CONTA=000000000000
REGIAO=us-east-1
FILA_ARN=arn:aws:sqs:$REGIAO:$CONTA:comprovantes
TOPICO_ARN=arn:aws:sns:$REGIAO:$CONTA:iceibank-transferencias-concluidas
PAPEL_ARN=arn:aws:iam::$CONTA:role/lambda-role

echo "Criando tópico SNS, fila SQS e a inscrição entre eles..."
awslocal sns create-topic --name iceibank-transferencias-concluidas > /dev/null
awslocal sqs create-queue --queue-name comprovantes > /dev/null
awslocal sns subscribe \
  --topic-arn $TOPICO_ARN \
  --protocol sqs \
  --notification-endpoint $FILA_ARN \
  --attributes RawMessageDelivery=true > /dev/null

echo "Criando bucket S3 e tabela DynamoDB..."
awslocal s3 mb s3://iceibank-comprovantes 2>/dev/null || echo "  (bucket já existe)"
awslocal dynamodb create-table \
  --table-name comprovantes \
  --attribute-definitions AttributeName=txId,AttributeType=S \
  --key-schema AttributeName=txId,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST > /dev/null 2>&1 || echo "  (tabela já existe)"

echo "Criando o papel (IAM) e as funções Lambda..."
awslocal iam create-role \
  --role-name lambda-role \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"lambda.amazonaws.com"},"Action":"sts:AssumeRole"}]}' \
  > /dev/null 2>&1 || echo "  (papel já existe)"
awslocal lambda create-function \
  --function-name gerar-comprovante \
  --runtime nodejs20.x \
  --handler index.handler \
  --role $PAPEL_ARN \
  --zip-file fileb:///serverless/gerar-comprovante.zip \
  --environment "Variables={BUCKET=iceibank-comprovantes,TABELA=comprovantes}" \
  > /dev/null 2>&1 || echo "  (gerar-comprovante já existe)"
awslocal lambda create-function \
  --function-name consultar-comprovante \
  --runtime python3.12 \
  --handler handler.handler \
  --role $PAPEL_ARN \
  --zip-file fileb:///serverless/consultar-comprovante.zip \
  --environment "Variables={BUCKET=iceibank-comprovantes,TABELA=comprovantes}" \
  > /dev/null 2>&1 || echo "  (consultar-comprovante já existe)"
awslocal lambda wait function-active-v2 --function-name gerar-comprovante
awslocal lambda wait function-active-v2 --function-name consultar-comprovante

echo "Ligando a fila à função gerar-comprovante (event source mapping)..."
if [ -z "$(awslocal lambda list-event-source-mappings --function-name gerar-comprovante --query 'EventSourceMappings[0].UUID' --output text | grep -v None)" ]; then
  awslocal lambda create-event-source-mapping \
    --function-name gerar-comprovante \
    --event-source-arn $FILA_ARN \
    --batch-size 5 \
    --function-response-types ReportBatchItemFailures > /dev/null
fi

echo "Expondo consultar-comprovante no API Gateway: GET /comprovantes/{txId}..."
API=$(awslocal apigateway get-rest-apis --query "items[?name=='iceibank-comprovantes'].id | [0]" --output text)
if [ "$API" = "None" ] || [ -z "$API" ]; then
  API=$(awslocal apigateway create-rest-api --name iceibank-comprovantes --query id --output text)
  RAIZ=$(awslocal apigateway get-resources --rest-api-id "$API" --query "items[?path=='/'].id | [0]" --output text)
  R1=$(awslocal apigateway create-resource --rest-api-id "$API" --parent-id "$RAIZ" --path-part comprovantes --query id --output text)
  R2=$(awslocal apigateway create-resource --rest-api-id "$API" --parent-id "$R1" --path-part '{txId}' --query id --output text)
  awslocal apigateway put-method --rest-api-id "$API" --resource-id "$R2" --http-method GET \
    --authorization-type NONE --request-parameters method.request.path.txId=true > /dev/null
  awslocal apigateway put-integration --rest-api-id "$API" --resource-id "$R2" --http-method GET \
    --type AWS_PROXY --integration-http-method POST \
    --uri "arn:aws:apigateway:$REGIAO:lambda:path/2015-03-31/functions/arn:aws:lambda:$REGIAO:$CONTA:function:consultar-comprovante/invocations" > /dev/null
  awslocal lambda add-permission --function-name consultar-comprovante --statement-id apigateway \
    --action lambda:InvokeFunction --principal apigateway.amazonaws.com \
    --source-arn "arn:aws:execute-api:$REGIAO:$CONTA:$API/*/GET/comprovantes/*" > /dev/null
  awslocal apigateway create-deployment --rest-api-id "$API" --stage-name dev > /dev/null
fi

echo "API_ID=$API"
echo "URL: http://localhost:4566/restapis/$API/dev/_user_request_/comprovantes/{txId}"
echo "Pronto."
