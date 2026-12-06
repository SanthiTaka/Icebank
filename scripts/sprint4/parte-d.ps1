# Sprint 4 - Parte D: os 5 cenários de falha do 2PC (seção 8 do roteiro).
# Para cada cenário: anota a soma dos saldos e as reservas, injeta a queda,
# faz a transferência, espera a recuperação e confere o invariante.
param([int[]]$Cenarios = @(1, 2, 3, 4, 5), [string]$Sufixo = '')
. (Join-Path $PSScriptRoot 'comum.ps1')
$global:SufixoPrint = $Sufixo
Start-Transcript -Path (Join-Path $PSScriptRoot "parte-d$Sufixo.log") -Force | Out-Null

$hi = @{ 'x-token-interno' = $Token }
$script:h = $null

function LoginEm($porta) {
    $r = Invoke-RestMethod -Method Post "http://localhost:$porta/auth/login" -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
    $script:h = @{ Authorization = "Bearer $($r.token)" }
}

function Compose($argumentos) { cmd /c "docker compose $argumentos 2>&1" | Out-Null }

function EsperarLider2 {
    for ($i = 0; $i -lt 90; $i++) {
        try {
            $a = Invoke-RestMethod http://localhost:4001/bully/lider -TimeoutSec 2
            $b = Invoke-RestMethod http://localhost:4002/bully/lider -TimeoutSec 2
            $c = Invoke-RestMethod http://localhost:4000/bully/lider -TimeoutSec 2
            if ($a.liderAtual -eq 2 -and $b.liderAtual -eq 2 -and $c.liderAtual -eq 2) { return }
        } catch { }
        Start-Sleep -Seconds 2
    }
}

function Invariante($rotulo) {
    $soma = 0; $reservas = 0; $preparados = 0
    foreach ($p in 4000, 4001, 4002) {
        foreach ($c in (Invoke-RestMethod "http://localhost:$p/contas" -Headers $script:h)) { $soma += $c.saldo; $reservas += $c.reservado }
        $preparados += @((Invoke-RestMethod "http://localhost:$p/2pc/transacoes" -Headers $hi).participacoes | Where-Object { $_.estado -eq 'PREPARADO' }).Count
    }
    Write-Host ("    [{0}] soma dos saldos: {1}  |  reservas: {2}  |  participações PREPARADO: {3}" -f $rotulo, $soma, $reservas, $preparados) -ForegroundColor Magenta
    return $soma
}

function Contas01 {
    foreach ($x in @(@{p=4000; id=0}, @{p=4001; id=1})) {
        try {
            $c = Invoke-RestMethod "http://localhost:$($x.p)/contas/$($x.id)" -Headers $script:h -TimeoutSec 3
            Write-Host ("    conta {0} ({1}): saldo {2}  |  reservado {3}  |  disponivel {4}" -f $c.id, $c.titular, $c.saldo, $c.reservado, $c.disponivel) -ForegroundColor White
        } catch { Write-Host ("    conta {0}: agência fora do ar" -f $x.id) -ForegroundColor DarkGray }
    }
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
        $texto = $_.ErrorDetails.Message
        if (-not $texto) { $s = $_.Exception.Response.GetResponseStream(); if ($s.CanSeek) { $s.Position = 0 }; $texto = (New-Object System.IO.StreamReader($s)).ReadToEnd() }
        $r = $texto | ConvertFrom-Json
        $extra = if ($r.resultado) { "resultado: $($r.resultado)  motivos: $($r.motivos -join ' ')" } else { $r.erro }
        Write-Host ("    HTTP {0}  {1}" -f $codigo, $extra) -ForegroundColor Red
    }
}

function Logs($desde, $padrao = '2PC_|FALHA INJETADA') {
    Comando "docker compose logs --since $($desde.ToString('HH:mm:ss')) | Select-String '$padrao'"
    docker compose logs --no-color --since $desde.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') 2>$null |
        Select-String $padrao | Where-Object { $_.Line -notmatch '_ENVIADA|_ENVIADO' } |
        ForEach-Object { ($_.Line -replace '\s+\|\s+', ' | ') -replace '(txId=[0-9a-f]{8})[0-9a-f-]{28}', '$1' } |
        ForEach-Object { if ($_.Length -gt 178) { $_.Substring(0, 178) + '...' } else { $_ } } |
        Select-Object -Last 16 | Out-Host
}

function EsperarResolucao($limiteSeg = 60) {
    for ($i = 0; $i -lt $limiteSeg; $i += 3) {
        Start-Sleep -Seconds 3
        try {
            $preparados = 0
            foreach ($p in 4000, 4001, 4002) {
                $preparados += @((Invoke-RestMethod "http://localhost:$p/2pc/transacoes" -Headers $hi -TimeoutSec 2).participacoes | Where-Object { $_.estado -eq 'PREPARADO' }).Count
                $preparados += @((Invoke-RestMethod "http://localhost:$p/2pc/transacoes" -Headers $hi -TimeoutSec 2).coordenacoes | Where-Object { $_.estado -ne 'CONCLUIDA' }).Count
            }
            if ($preparados -eq 0) { return }
        } catch { }
    }
}

function ComFalha($agencia, $ponto) {
    Compose "exec -T agencia-$agencia sh -c `"rm -f /dados/falha-*`""
    Set-Item "Env:FALHA_2PC_$agencia" $ponto
    Compose "up -d"
    EsperarAgencias | Out-Null
    EsperarLider2
    Start-Sleep -Seconds 3
}

function SemFalha($agencia) {
    Remove-Item "Env:FALHA_2PC_$agencia" -ErrorAction SilentlyContinue
    Compose "up -d"
    EsperarAgencias | Out-Null
    EsperarLider2
    Start-Sleep -Seconds 3
}

# preparação: agências no ar, contas 0 e 1 existem, nada pendente
Compose "up -d"
EsperarAgencias | Out-Null
EsperarLider2
LoginEm 4000
foreach ($c in @(@{p=4000; id=0; t='Ana'; s=1000}, @{p=4001; id=1; t='Bruno'; s=500})) {
    try { Invoke-RestMethod "http://localhost:$($c.p)/contas/$($c.id)" -Headers $script:h | Out-Null }
    catch { Invoke-RestMethod -Method Post "http://localhost:$($c.p)/contas" -Headers $script:h -ContentType 'application/json' -Body (@{titular=$c.t; saldo=$c.s} | ConvertTo-Json) | Out-Null }
}

# ======================================================================
if ($Cenarios -contains 1) {
    LoginEm 4000
    Titulo "Parte D - Cenário 1: participante fora do ar na fase 1"
    $antes = Invariante 'antes'
    Comando "docker compose stop agencia-1"; Compose "stop agencia-1"
    $desde = Get-Date
    Transferir 4000 50
    Comando "GET /contas/0  (reserva liberada, saldo igual)"; Contas01
    Comando "docker compose start agencia-1"; Compose "start agencia-1"
    EsperarAgencias | Out-Null; EsperarLider2; EsperarResolucao
    Logs $desde
    $depois = Invariante 'depois'
    Write-Host ("    invariante: {0}" -f $(if ($antes -eq $depois) { 'RESPEITADO (soma igual)' } else { 'VIOLADO' })) -ForegroundColor $(if ($antes -eq $depois) { 'Green' } else { 'Red' })
    Print "falha-participante-fora-do-ar.png"
}

# ======================================================================
if ($Cenarios -contains 2) {
    ComFalha 0 'participante-apos-votar'
    LoginEm 4001
    Titulo "Parte D - Cenário 2: participante cai depois de votar SIM (FALHA_2PC_0=participante-apos-votar)"
    $antes = Invariante 'antes'
    $desde = Get-Date
    Transferir 4001 50
    Write-Host "    (a Agência 0 gravou o voto SIM e caiu; o Docker a reinicia sozinho...)" -ForegroundColor DarkGray
    EsperarAgencias | Out-Null; EsperarResolucao
    Comando "GET /contas/0 e /contas/1  (depois da recuperação)"; Contas01
    Logs $desde
    $depois = Invariante 'depois'
    Write-Host ("    invariante: {0}" -f $(if ($antes -eq $depois) { 'RESPEITADO (soma igual, nenhuma reserva presa)' } else { 'VIOLADO' })) -ForegroundColor $(if ($antes -eq $depois) { 'Green' } else { 'Red' })
    Print "falha-participante.png"
    SemFalha 0
}

# ======================================================================
if ($Cenarios -contains 3) {
    ComFalha 2 'coordenador-antes-de-decidir'
    LoginEm 4001
    Titulo "Parte D - Cenário 3: coordenador cai antes de decidir (FALHA_2PC_2=coordenador-antes-de-decidir)"
    $antes = Invariante 'antes'
    $desde = Get-Date
    Transferir 4001 50
    Start-Sleep -Seconds 2
    Comando "GET /contas/0  (participante em dúvida: valor reservado)"; Contas01
    Write-Host "    (a líder caiu sem decidir; o Docker a reinicia e ela roda recuperar()...)" -ForegroundColor DarkGray
    EsperarAgencias | Out-Null; EsperarLider2; EsperarResolucao
    Comando "GET /contas/0 e /contas/1  (depois da recuperação)"; Contas01
    Logs $desde
    $depois = Invariante 'depois'
    Write-Host ("    invariante: {0}" -f $(if ($antes -eq $depois) { 'RESPEITADO (soma igual, nenhuma reserva presa)' } else { 'VIOLADO' })) -ForegroundColor $(if ($antes -eq $depois) { 'Green' } else { 'Red' })
    Print "falha-coordenador.png"
}

# ======================================================================
if ($Cenarios -contains 4) {
    ComFalha 2 'coordenador-apos-decidir'
    LoginEm 4001
    Titulo "Parte D - Cenário 4: coordenador cai depois de decidir COMMIT (FALHA_2PC_2=coordenador-apos-decidir)"
    $antes = Invariante 'antes'
    Comando "GET /contas/0 e /contas/1  (antes)"; Contas01
    $desde = Get-Date
    Transferir 4001 50
    Write-Host "    (o cliente recebeu erro, mas o COMMIT já estava gravado; a líder reinicia e entrega...)" -ForegroundColor DarkGray
    EsperarAgencias | Out-Null; EsperarLider2; EsperarResolucao
    Comando "GET /contas/0 e /contas/1  (depois: a transferência ACONTECEU)"; Contas01
    Logs $desde
    $depois = Invariante 'depois'
    Write-Host ("    invariante: {0}" -f $(if ($antes -eq $depois) { 'RESPEITADO (soma igual, nenhuma reserva presa)' } else { 'VIOLADO' })) -ForegroundColor $(if ($antes -eq $depois) { 'Green' } else { 'Red' })
    Print "falha-coordenador-apos-decidir.png"
}

# ======================================================================
if ($Cenarios -contains 5) {
    ComFalha 2 'coordenador-antes-de-decidir'
    LoginEm 4001
    Titulo "Parte D - Cenário 5: o bloqueio do 2PC (coordenador cai e NÃO volta)"
    $antes = Invariante 'antes'
    $desde = Get-Date
    Transferir 4001 50
    Comando "docker compose stop agencia-2   (assim que a líder cai, impedimos que ela volte)"
    Compose "stop agencia-2"
    Start-Sleep -Seconds 8
    Comando "GET /contas/0  (reservado > 0: dinheiro preso, em dúvida)"; Contas01
    $c0 = Invoke-RestMethod http://localhost:4000/contas/0 -Headers $script:h
    Comando ("POST /contas/0/saque  valor {0}  (o saldo inteiro, incluindo o reservado)" -f $c0.saldo)
    try { Invoke-RestMethod -Method Post http://localhost:4000/contas/0/saque -Headers $script:h -ContentType 'application/json' -Body (@{valor = $c0.saldo} | ConvertTo-Json) | Out-Null; Write-Host "    HTTP 200" }
    catch { Write-Host ("    HTTP {0}  Saldo insuficiente: o valor reservado não pode ser gasto" -f [int]$_.Exception.Response.StatusCode) -ForegroundColor Red }
    Logs $desde 'BLOQUEADA|VOTO_SIM|FALHA INJETADA|2PC_INICIO'
    Comando "GET /2pc/transacoes  (participantes)"
    foreach ($p in 4000, 4001) {
        (Invoke-RestMethod "http://localhost:$p/2pc/transacoes" -Headers $hi).participacoes | Where-Object { $_.estado -eq 'PREPARADO' } |
            ForEach-Object { Write-Host ("    Agência {0}: txId {1}  {2} conta {3} valor {4}  estado={5}  coordenador={6} (fora do ar)" -f ($p - 4000), $_.txId.Substring(0, 8), $_.operacao.tipo, $_.operacao.idConta, $_.operacao.valor, $_.estado, $_.coordenador) -ForegroundColor Yellow }
    }
    Print "bloqueio.png"

    Titulo "Parte D - Cenário 5: o coordenador volta e o bloqueio termina"
    Comando "docker compose start agencia-2"; Compose "start agencia-2"
    EsperarAgencias | Out-Null; EsperarLider2; EsperarResolucao
    Comando "GET /contas/0 e /contas/1  (reserva liberada)"; Contas01
    Logs $desde 'ABORTO_PRESUMIDO|RESOLVIDA_POR_CONSULTA|ABORT_APLICADO'
    $depois = Invariante 'depois'
    Write-Host ("    invariante: {0}" -f $(if ($antes -eq $depois) { 'RESPEITADO (soma igual, nenhuma reserva presa)' } else { 'VIOLADO' })) -ForegroundColor $(if ($antes -eq $depois) { 'Green' } else { 'Red' })
    Print "bloqueio-resolvido.png"
}

if ($Cenarios -contains 3 -or $Cenarios -contains 4 -or $Cenarios -contains 5) { SemFalha 2 }
Stop-Transcript | Out-Null
Write-Host "Parte D concluída." -ForegroundColor Green
