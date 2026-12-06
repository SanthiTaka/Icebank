# Sprint 4 - Funcionalidade adicional: GET /saude + healthcheck do Docker.
# Prints: saude-up.png (tudo saudável), saude-bloqueio.png (transação em
# dúvida: DEGRADADO, mas o container continua healthy) e saude-nuvem.png
# (falha ao publicar no SNS aparece no /saude e some quando a nuvem volta).
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'saude.log') -Force | Out-Null

$script:h = $null
function Compose($argumentos) { cmd /c "docker compose $argumentos 2>&1" | Out-Null }
function LoginEm($porta) {
    $r = Invoke-RestMethod -Method Post "http://localhost:$porta/auth/login" -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
    $script:h = @{ Authorization = "Bearer $($r.token)" }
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
function EsperarHealthy($servicos = @('agencia-0', 'agencia-1', 'agencia-2'), $limiteSeg = 180) {
    for ($i = 0; $i -lt $limiteSeg; $i += 3) {
        $todos = $true
        foreach ($s in $servicos) {
            $id = (docker compose ps -q $s 2>$null)
            if (-not $id) { $todos = $false; continue }
            $estado = docker inspect -f '{{.State.Health.Status}}' $id 2>$null
            if ($estado -ne 'healthy') { $todos = $false }
        }
        if ($todos) { return }
        Start-Sleep -Seconds 3
    }
}
function EsperarLocalStack {
    for ($i = 0; $i -lt 90; $i++) {
        try { $s = Invoke-RestMethod http://localhost:4566/_localstack/health -TimeoutSec 2; if ($s.services.lambda) { return } } catch { }
        Start-Sleep -Seconds 2
    }
}
function EstadoContainers {
    Comando "docker compose ps --format 'table {{.Service}}\t{{.Status}}'"
    docker compose ps --format "table {{.Service}}`t{{.Status}}" | ForEach-Object {
        $cor = if ($_ -match 'unhealthy') { 'Red' } elseif ($_ -match 'healthy') { 'Green' } else { 'White' }
        Write-Host "    $_" -ForegroundColor $cor
    }
}
function LerSaude($porta) {
    try { return Invoke-RestMethod "http://localhost:$porta/saude" -TimeoutSec 5 }
    catch {
        if (-not $_.Exception.Response) { return $null }
        $s = $_.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }
        $texto = $_.ErrorDetails.Message; if (-not $texto) { $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
        return $texto | ConvertFrom-Json
    }
}
function Saude($porta, [switch]$Completo) {
    if (-not $Completo) { Comando "Invoke-RestMethod http://localhost:$porta/saude" }
    $r = LerSaude $porta
    if (-not $r) { Write-Host "    sem resposta (agência fora do ar)" -ForegroundColor DarkGray; return }
    if ($Completo) {
        Write-Host ("    " + ($r | ConvertTo-Json -Depth 5 -Compress)) -ForegroundColor White
        return
    }
    $cor = @{ UP = 'Green'; DEGRADADO = 'Yellow'; DOWN = 'Red' }[$r.status]
    $nuvem = if (-not $r.nuvem.ativa) { 'desativada' } elseif ($r.nuvem.ultimaPublicacao) { "última publicação: $($r.nuvem.ultimaPublicacao)" } else { 'ativa, nada publicado ainda' }
    $http = if ($r.status -eq 'DOWN') { 503 } else { 200 }
    Write-Host ("    HTTP {0}  Agência {1}  status: {2}  |  líder: {3}{4}  |  disco: {5} ({6} MB livres)  |  nuvem: {7}" -f `
        $http, $r.agencia, $r.status, $r.eleicao.lider, $(if ($r.eleicao.souLider) { ' (ela mesma)' } else { '' }),
        $(if ($r.disco.ok) { 'ok' } else { 'FALHA' }), $r.disco.livreMB, $nuvem) -ForegroundColor $cor
    Write-Host ("              2PC: participações em dúvida: {0}  |  coordenações pendentes: {1}  |  valor reservado: {2}" -f `
        $r.transacoes2pc.participacoesEmDuvida, $r.transacoes2pc.coordenacoesPendentes, $r.transacoes2pc.valorReservado) -ForegroundColor $cor
    foreach ($a in $r.alertas) { Write-Host "      alerta: $a" -ForegroundColor Yellow }
}
function Transferir($porta, $valor) {
    $corpo = @{ idOrigem = 0; idDestino = 1; valor = $valor } | ConvertTo-Json -Compress
    Comando "Invoke-RestMethod -Method Post http://localhost:$porta/transferencias -Body '$corpo'"
    try {
        $r = Invoke-RestMethod -Method Post "http://localhost:$porta/transferencias" -Headers $script:h -ContentType 'application/json' -Body $corpo -TimeoutSec 30
        Write-Host ("    HTTP 200  resultado: {0}  txId: {1}" -f $r.resultado, $r.txId.Substring(0, 8)) -ForegroundColor Green
    } catch {
        if (-not $_.Exception.Response) { Write-Host "    sem resposta: $($_.Exception.Message)" -ForegroundColor Red; return }
        $codigo = [int]$_.Exception.Response.StatusCode
        $s = $_.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }
        $texto = $_.ErrorDetails.Message; if (-not $texto) { $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
        $r = $texto | ConvertFrom-Json
        $extra = if ($r.resultado) { "resultado: $($r.resultado)  motivos: $($r.motivos -join ' ')" } else { $r.erro }
        Write-Host ("    HTTP {0}  {1}" -f $codigo, $extra) -ForegroundColor Red
    }
}

# ---------- sobe tudo (nova imagem com o /saude e o curl) ----------
Remove-Item Env:FALHA_2PC_2 -ErrorAction SilentlyContinue
Write-Host "Subindo as agências e o LocalStack (docker compose --profile nuvem up --build -d)..." -ForegroundColor Yellow
docker compose --profile nuvem up --build -d
EsperarAgencias | Out-Null
EsperarLocalStack
cmd /c "docker compose exec -T localstack sh /scripts/init.sh >nul 2>nul"
EsperarLider2
LoginEm 4001
foreach ($c in @(@{p=4000; id=0; t='Ana'; s=1000}, @{p=4001; id=1; t='Bruno'; s=500})) {
    try { Invoke-RestMethod "http://localhost:$($c.p)/contas/$($c.id)" -Headers $script:h | Out-Null }
    catch { Invoke-RestMethod -Method Post "http://localhost:$($c.p)/contas" -Headers $script:h -ContentType 'application/json' -Body (@{titular=$c.t; saldo=$c.s} | ConvertTo-Json) | Out-Null }
}
Write-Host "Aguardando o healthcheck do Docker marcar as agências como healthy..." -ForegroundColor Yellow
EsperarHealthy

# ---------- print 1: tudo saudável ----------
Titulo "Funcionalidade adicional: GET /saude e healthcheck do Docker"
Transferir 4001 5
Start-Sleep -Seconds 3
EstadoContainers
Saude 4000
Saude 4001
Comando "Invoke-RestMethod http://localhost:4002/saude | ConvertTo-Json   (resposta completa da líder)"
Saude 4002 -Completo
Print "saude-up.png"

# ---------- print 2: transação em dúvida ----------
Compose "exec -T agencia-2 sh -c `"rm -f /dados/falha-*`""
$env:FALHA_2PC_2 = 'coordenador-antes-de-decidir'
Compose "up -d agencia-2"
EsperarAgencias | Out-Null; EsperarLider2; Start-Sleep -Seconds 3
LoginEm 4001
Titulo "Funcionalidade adicional: /saude durante o bloqueio do 2PC"
Transferir 4001 50
Comando "docker compose stop agencia-2   (a coordenadora caiu antes de decidir e não volta)"
Compose "stop agencia-2"
Start-Sleep -Seconds 10
Saude 4000
Saude 4001
Saude 4002
EstadoContainers
Write-Host "    -> DEGRADADO, mas o healthcheck continua healthy: reiniciar a Agência 0 não resolveria" -ForegroundColor Cyan
Write-Host "       nada (o problema é a coordenadora fora do ar) e ela ainda atende o resto das contas." -ForegroundColor Cyan
Comando "docker compose up -d agencia-2   (a coordenadora volta, sem falha injetada)"
Remove-Item Env:FALHA_2PC_2 -ErrorAction SilentlyContinue
Compose "up -d agencia-2"
EsperarAgencias | Out-Null; EsperarLider2
for ($i = 0; $i -lt 20; $i++) { if ((LerSaude 4000).transacoes2pc.participacoesEmDuvida -eq 0) { break }; Start-Sleep -Seconds 3 }
Saude 4000
Saude 4001
Print "saude-bloqueio.png"

# ---------- print 3: nuvem fora do ar ----------
LoginEm 4001
Titulo "Funcionalidade adicional: /saude mostra quando a nuvem falha"
Comando "docker compose stop localstack"
Compose "stop localstack"
Transferir 4001 5
# a publicação roda em outra thread; espera ela terminar (falhar)
for ($i = 0; $i -lt 30; $i++) { if ((LerSaude 4002).nuvem.ultimaPublicacao -eq 'FALHOU') { break }; Start-Sleep -Seconds 1 }
Saude 4002
Comando "docker compose start localstack   (e recria os recursos com o init.sh)"
Compose "start localstack"
EsperarLocalStack
cmd /c "docker compose exec -T localstack sh /scripts/init.sh >nul 2>nul"
Transferir 4001 5
for ($i = 0; $i -lt 30; $i++) { if ((LerSaude 4002).nuvem.ultimaPublicacao -eq 'OK') { break }; Start-Sleep -Seconds 1 }
Saude 4002
EstadoContainers
Print "saude-nuvem.png"

Stop-Transcript | Out-Null
Write-Host "Funcionalidade adicional concluída." -ForegroundColor Green
