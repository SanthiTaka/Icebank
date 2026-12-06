# Sprint 4 - Parte E: o script agencia/transacoes.js depois de uma transferência
# bem-sucedida e durante o bloqueio do 2PC (cenário 8.5).
# Prints: transacoes-js.png e transacoes-js-bloqueio.png.
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'parte-e.log') -Force | Out-Null

# Roda o transacoes.js com o Node instalado ou, se não houver, com o Node de um
# container (imagem node:22-alpine) ligado à rede das agências no compose.
$temNode = [bool](Get-Command node -ErrorAction SilentlyContinue)
$rede = (docker network ls --format '{{.Name}}' | Where-Object { $_ -like '*icebank*default*' } | Select-Object -First 1)
function Transacoes([string]$argumento = '') {
    if ($temNode) {
        node agencia/transacoes.js $argumento | Out-Host
    } else {
        docker run --rm --network $rede -v "${Raiz}:/repo" -w /repo `
            -e "TOKEN_INTERNO=$Token" -e "AGENCIAS_URLS=http://agencia-0:4000,http://agencia-1:4001,http://agencia-2:4002" `
            node:22-alpine node agencia/transacoes.js $argumento 2>&1 | Out-Host
    }
}
$como = if ($temNode) { '' } else { '   [Node via container: docker run node:22-alpine]' }
docker pull -q node:22-alpine *> $null

$hi = @{ 'x-token-interno' = $Token }
function LoginEm($porta) {
    $r = Invoke-RestMethod -Method Post "http://localhost:$porta/auth/login" -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
    $script:h = @{ Authorization = "Bearer $($r.token)" }
}
function Compose($argumentos) { cmd /c "docker compose $argumentos 2>&1" | Out-Null }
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
function EsperarResolucao {
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 3
        try {
            $abertas = 0
            foreach ($p in 4000, 4001, 4002) {
                $t = Invoke-RestMethod "http://localhost:$p/2pc/transacoes" -Headers $hi -TimeoutSec 2
                $abertas += @($t.participacoes | Where-Object { $_.estado -eq 'PREPARADO' }).Count
                $abertas += @($t.coordenacoes | Where-Object { $_.estado -ne 'CONCLUIDA' }).Count
            }
            if ($abertas -eq 0) { return }
        } catch { }
    }
}
function Transferir($valor) {
    $corpo = @{ idOrigem = 0; idDestino = 1; valor = $valor } | ConvertTo-Json -Compress
    Comando "Invoke-RestMethod -Method Post http://localhost:4001/transferencias -Body '$corpo'"
    try {
        $r = Invoke-RestMethod -Method Post http://localhost:4001/transferencias -Headers $script:h -ContentType 'application/json' -Body $corpo -TimeoutSec 30
        Write-Host ("    HTTP 200  resultado: {0}  coordenador: Agência {1}  txId: {2}" -f $r.resultado, $r.coordenador, $r.txId) -ForegroundColor Green
        return $r.txId
    } catch {
        Write-Host ("    HTTP {0}  (coordenador caiu antes de decidir)" -f [int]$_.Exception.Response.StatusCode) -ForegroundColor Red
    }
}

Compose "up -d"
EsperarAgencias | Out-Null
EsperarLider2
LoginEm 4001

# ---------- depois de uma transferência bem-sucedida ----------
Titulo "Parte E: transacoes.js depois de uma transferência bem-sucedida"
$tx = Transferir 30
Comando "node agencia/transacoes.js $($tx.Substring(0, 8))      (só esta transação, nas 3 agências)$como"
Transacoes $tx.Substring(0, 8)
Print "transacoes-js.png"

# ---------- durante o bloqueio ----------
Compose "exec -T agencia-2 sh -c `"rm -f /dados/falha-*`""
$env:FALHA_2PC_2 = 'coordenador-antes-de-decidir'
Compose "up -d"
EsperarAgencias | Out-Null; EsperarLider2; Start-Sleep -Seconds 3
LoginEm 4001
Titulo "Parte E: transacoes.js durante o bloqueio (coordenador caiu antes de decidir e não voltou)"
Transferir 30 | Out-Null
Comando "docker compose stop agencia-2"
Compose "stop agencia-2"
Start-Sleep -Seconds 8
Comando "node agencia/transacoes.js      (as 3 mais recentes e tudo que ainda não terminou)$como"
Transacoes
Print "transacoes-js-bloqueio.png"

# ---------- restaura ----------
Write-Host ""
Write-Host "Subindo a Agência 2 de novo para terminar o bloqueio..." -ForegroundColor Yellow
Compose "start agencia-2"
EsperarAgencias | Out-Null; EsperarLider2; EsperarResolucao
Remove-Item Env:FALHA_2PC_2
Compose "up -d"
EsperarAgencias | Out-Null; EsperarLider2
Transacoes 1
Stop-Transcript | Out-Null
Write-Host "Parte E concluída." -ForegroundColor Green
