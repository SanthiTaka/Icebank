param([switch]$SemFalhas)
# Sprint 4 - Parte F: nuvem local com LocalStack (SNS -> SQS -> Lambda -> S3 +
# DynamoDB, e a Lambda consultar-comprovante atrás do API Gateway).
# Prints: localstack-saude.png, comprovante-s3-dynamo.png, api-comprovante.png
# e nuvem-fora-do-ar.png. No fim, repete os cenários 2 e 3 da Parte D com a
# nuvem ligada (prints com o sufixo -nuvem).
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'parte-f.log') -Force | Out-Null

# ---------- pré-requisitos: token do LocalStack e ARN do tópico no .env ----------
$arquivoEnv = Join-Path $Raiz '.env'

# Normaliza o .env (sem mostrar nenhum valor): uma variável por linha, sem
# linhas grudadas, UTF-8 sem BOM (o docker compose não lê UTF-16) e com
# TOKEN_INTERNO presente.
$texto = (Get-Content $arquivoEnv -ErrorAction SilentlyContinue) -join "`n"
$texto = $texto -replace '(?<=\S)(TOKEN_INTERNO=|LOCALSTACK_AUTH_TOKEN=|SNS_TOPIC_ARN=)', "`n`$1"
$vars = [ordered]@{}
foreach ($linha in ($texto -split "`n")) {
    $linha = $linha.Trim()
    if ($linha -match '^([A-Z0-9_]+)=(.*)$') { $vars[$Matches[1]] = $Matches[2].Trim() }
}
if (-not $vars.Contains('TOKEN_INTERNO') -or -not $vars['TOKEN_INTERNO']) { $vars['TOKEN_INTERNO'] = 'troque-este-segredo' }
if (-not $vars.Contains('SNS_TOPIC_ARN')) { $vars['SNS_TOPIC_ARN'] = 'arn:aws:sns:us-east-1:000000000000:iceibank-transferencias-concluidas' }
$saidaEnv = foreach ($k in $vars.Keys) { "$k=$($vars[$k])" }
[System.IO.File]::WriteAllLines($arquivoEnv, [string[]]$saidaEnv, (New-Object System.Text.UTF8Encoding $false))
Write-Host ("Variáveis no .env: {0}" -f (($vars.Keys) -join ', ')) -ForegroundColor DarkGray
$Token = $vars['TOKEN_INTERNO']
$linhaToken = Get-Content $arquivoEnv | Where-Object { $_ -match '^LOCALSTACK_AUTH_TOKEN=(.+)$' } | Select-Object -First 1
if (-not $linhaToken -or $linhaToken -match 'cole-aqui') {
    Write-Host ""
    Write-Host "Falta o token do LocalStack no arquivo .env." -ForegroundColor Red
    Write-Host "Crie a conta em https://app.localstack.cloud, copie o Auth Token e acrescente ao .env a linha:" -ForegroundColor Yellow
    Write-Host "    LOCALSTACK_AUTH_TOKEN=seu-token" -ForegroundColor Yellow
    Stop-Transcript | Out-Null
    return
}

# ---------- empacota as duas funções ----------
$build = Join-Path $Raiz 'serverless\build'
New-Item -ItemType Directory -Force -Path $build | Out-Null
Compress-Archive -Path (Join-Path $Raiz 'serverless\gerar-comprovante\index.mjs') -DestinationPath (Join-Path $build 'gerar-comprovante.zip') -Force
Compress-Archive -Path (Join-Path $Raiz 'serverless\consultar-comprovante\handler.py') -DestinationPath (Join-Path $build 'consultar-comprovante.zip') -Force

function Compose($argumentos) { cmd /c "docker compose $argumentos 2>&1" | Out-Null }
# 2>nul: o awslocal imprime um aviso de "deprecated" no stderr a cada chamada
function AwsLocal($argumentos) { cmd /c "docker compose exec -T localstack awslocal $argumentos 2>nul" }
function EsperarLocalStack {
    for ($i = 0; $i -lt 90; $i++) {
        try { $s = Invoke-RestMethod http://localhost:4566/_localstack/health -TimeoutSec 2; if ($s.services.lambda) { return $s } } catch { }
        Start-Sleep -Seconds 2
    }
}
function EsperarLider2 {
    for ($i = 0; $i -lt 90; $i++) {
        try {
            if ((Invoke-RestMethod http://localhost:4000/bully/lider -TimeoutSec 2).liderAtual -eq 2 -and
                (Invoke-RestMethod http://localhost:4001/bully/lider -TimeoutSec 2).liderAtual -eq 2 -and
                (Invoke-RestMethod http://localhost:4002/bully/lider -TimeoutSec 2).liderAtual -eq 2) { return }
        } catch { }
        Start-Sleep -Seconds 2
    }
}
function Iniciar {
    $saida = cmd /c "docker compose exec -T localstack sh /scripts/init.sh 2>nul"
    $linha = $saida | Select-String '^API_ID=(.+)$' | Select-Object -First 1
    if ($linha) { $script:ApiId = $linha.Matches[0].Groups[1].Value.Trim() }
    return $saida
}
function Transferir($valor) {
    $corpo = @{ idOrigem = 0; idDestino = 1; valor = $valor } | ConvertTo-Json -Compress
    Comando "Invoke-RestMethod -Method Post http://localhost:4001/transferencias -Body '$corpo'"
    try {
        $r = Invoke-RestMethod -Method Post http://localhost:4001/transferencias -Headers $script:h -ContentType 'application/json' -Body $corpo -TimeoutSec 30
        Write-Host ("    HTTP 200  resultado: {0}  txId: {1}" -f $r.resultado, $r.txId) -ForegroundColor Green
    } catch {
        $s = $_.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }
        $texto = $_.ErrorDetails.Message; if (-not $texto) { $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
        $r = $texto | ConvertFrom-Json
        Write-Host ("    HTTP {0}  resultado: {1}  txId: {2}  motivos: {3}" -f [int]$_.Exception.Response.StatusCode, $r.resultado, $r.txId, ($r.motivos -join ' ')) -ForegroundColor Red
    }
    return $r.txId
}
function EsperarComprovante($txId, $limiteSeg = 180) {
    for ($i = 0; $i -lt $limiteSeg; $i += 3) {
        $ids = AwsLocal "dynamodb scan --table-name comprovantes --query Items[].txId.S --output text"
        if (($ids -join ' ') -match [regex]::Escape($txId)) { return $true }
        Start-Sleep -Seconds 3
    }
    return $false
}
function Api($txId) {
    $url = "http://localhost:4566/restapis/$($script:ApiId)/dev/_user_request_/comprovantes/$txId"
    Comando "Invoke-RestMethod $url"
    try {
        $r = Invoke-RestMethod $url -TimeoutSec 60
        Write-Host ("    HTTP 200  resultado: {0}  valor: {1}  conta {2} -> conta {3}  coordenador: Agência {4}" -f $r.comprovante.resultado, $r.comprovante.valor, $r.comprovante.idOrigem, $r.comprovante.idDestino, $r.comprovante.coordenador) -ForegroundColor Green
        Write-Host ("              mensagem: '{0}'  decidida: {1}  emitido: {2}" -f $r.comprovante.mensagem, $r.comprovante.decididaEm, $r.comprovante.emitidoEm) -ForegroundColor Green
    } catch {
        $codigo = [int]$_.Exception.Response.StatusCode
        $s = $_.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }
        $texto = $_.ErrorDetails.Message; if (-not $texto) { $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
        Write-Host ("    HTTP {0}  {1}" -f $codigo, $texto) -ForegroundColor Red
    }
}

# ---------- sobe agências + LocalStack ----------
Write-Host "Subindo as agências e o LocalStack (docker compose --profile nuvem up --build -d)..." -ForegroundColor Yellow
docker compose --profile nuvem up --build -d
EsperarAgencias | Out-Null
$saude = EsperarLocalStack
EsperarLider2
$saidaInit = Iniciar

# ---------- print 1: localstack-saude ----------
Titulo "Parte F: LocalStack no ar com os serviços usados"
Comando "docker compose --profile nuvem ps --format 'table {{.Service}}\t{{.Status}}'"
docker compose --profile nuvem ps --format "table {{.Service}}`t{{.Status}}" | Out-Host
Comando "Invoke-RestMethod http://localhost:4566/_localstack/health"
$saude = Invoke-RestMethod http://localhost:4566/_localstack/health
Write-Host ("    edition: {0}   version: {1}" -f $saude.edition, $saude.version) -ForegroundColor White
foreach ($servico in 'sns', 'sqs', 'lambda', 's3', 'dynamodb', 'apigateway', 'iam') {
    Write-Host ("    {0,-11} {1}" -f $servico, $saude.services.$servico) -ForegroundColor $(if ($saude.services.$servico -match 'available|running') { 'Green' } else { 'Red' })
}
Comando "docker compose exec localstack sh /scripts/init.sh"
$saidaInit | Where-Object { $_ -match '^(Criando|Ligando|Expondo|API_ID|URL|Pronto|  \()' } | ForEach-Object { "    $_" } | Out-Host
Print "localstack-saude.png"

# ---------- transferências: COMMIT e ABORT ----------
$r = Invoke-RestMethod -Method Post http://localhost:4001/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
$script:h = @{ Authorization = "Bearer $($r.token)" }
Titulo "Parte F: comprovantes gerados pela Lambda no S3 e no DynamoDB"
$txCommit = Transferir 20
$txAbort = Transferir 99999
Write-Host "    (aguardando a Lambda gerar-comprovante: a primeira execução prepara o ambiente e demora...)" -ForegroundColor DarkGray
$ok1 = EsperarComprovante $txCommit
$ok2 = EsperarComprovante $txAbort
Comando "docker compose logs agencia-2 | Select-String 'NUVEM_'"
docker compose logs --no-color agencia-2 2>$null | Select-String 'NUVEM_' | Select-Object -Last 2 | ForEach-Object { $_.Line -replace '\s+\|\s+', ' | ' } | Out-Host
Comando "awslocal s3 ls s3://iceibank-comprovantes/comprovantes/"
AwsLocal "s3 ls s3://iceibank-comprovantes/comprovantes/" | Select-String "$txCommit|$txAbort" | ForEach-Object { "    $($_.Line)" } | Out-Host
Comando "awslocal s3 cp s3://iceibank-comprovantes/comprovantes/$txCommit.json -"
# corta qualquer aviso do awslocal antes do JSON
function SoJson($texto) { $i = $texto.IndexOf('{'); if ($i -ge 0) { $texto.Substring($i) } else { '{}' } }
"    " + (SoJson ((AwsLocal "s3 cp s3://iceibank-comprovantes/comprovantes/$txCommit.json -") -join '')) | Out-Host
Comando "awslocal dynamodb scan --table-name comprovantes"
$scan = SoJson ((AwsLocal "dynamodb scan --table-name comprovantes --output json") -join '') | ConvertFrom-Json
$scan.Items | Where-Object { $_.txId.S -in @($txCommit, $txAbort) } | ForEach-Object {
    "    txId={0}  resultado={1}  valor={2}  conta {3} -> {4}  emitidoEm={5}" -f $_.txId.S, $_.resultado.S, $_.valor.N, $_.idOrigem.N, $_.idDestino.N, $_.emitidoEm.S
} | Out-Host
Write-Host ("    (itens na tabela: {0}; acima, os dois desta execução)" -f $scan.Count) -ForegroundColor DarkGray
Print "comprovante-s3-dynamo.png"

# ---------- print 3: api-comprovante ----------
Titulo "Parte F: consulta do comprovante pela API (Lambda consultar-comprovante + API Gateway)"
Api $txCommit
Api $txAbort
Api "00000000-nao-existe"
Print "api-comprovante.png"

# ---------- print 4: nuvem fora do ar ----------
Titulo "Parte F: a nuvem NÃO está no caminho crítico (LocalStack parado)"
Comando "docker compose stop localstack"
Compose "stop localstack"
$r = Invoke-RestMethod -Method Post http://localhost:4001/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
$script:h = @{ Authorization = "Bearer $($r.token)" }
$txFora = Transferir 10
Start-Sleep -Seconds 4
Comando "docker compose logs agencia-2 | Select-String '$($txFora.Substring(0,8))'"
docker compose logs --no-color agencia-2 2>$null | Select-String $txFora | Where-Object { $_.Line -match 'DECISAO_COMMIT|CONCLUIDA|NUVEM_' } |
    ForEach-Object { ($_.Line -replace '\s+\|\s+', ' | ') -replace '(txId=[0-9a-f]{8})[0-9a-f-]{28}', '$1' } | Out-Host
Comando "docker compose start localstack   (e recria os recursos: o LocalStack não guarda estado)"
Compose "start localstack"
EsperarLocalStack | Out-Null
Iniciar | Out-Null
Start-Sleep -Seconds 5
Api $txFora
Write-Host "    -> a transferência concluiu, mas o comprovante dela nunca será gerado: o evento" -ForegroundColor Yellow
Write-Host "       não foi publicado (LocalStack fora) e nada o republica depois." -ForegroundColor Yellow
Print "nuvem-fora-do-ar.png"

Stop-Transcript | Out-Null
if ($SemFalhas) { Write-Host "Parte F concluída (sem repetir os cenários de falha)." -ForegroundColor Green; return }

# ---------- regressão: cenários 2 e 3 da Parte D com a nuvem ligada ----------
& (Join-Path $PSScriptRoot 'parte-d.ps1') -Cenarios 2, 3 -Sufixo '-nuvem'
Write-Host "Parte F concluída." -ForegroundColor Green
