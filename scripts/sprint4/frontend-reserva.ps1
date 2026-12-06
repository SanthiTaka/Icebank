# Sprint 4 - o bloqueio do 2PC visto pelo frontend web: a etiqueta de valor
# reservado no cartão da conta e o aborto presumido liberando a reserva.
# Prints: frontend-reserva.png e frontend-reserva-resolvida.png
. (Join-Path $PSScriptRoot 'comum.ps1')
Start-Transcript -Path (Join-Path $PSScriptRoot 'frontend-reserva.log') -Force | Out-Null

function LiderEm($porta) { try { (Invoke-RestMethod "http://localhost:$porta/bully/lider" -TimeoutSec 2).liderAtual } catch { $null } }
function Foto($nome) {
    $altura = [int][Math]::Ceiling((Cdp 'Page.getLayoutMetrics').cssContentSize.height)
    $foto = Cdp 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $true; clip = @{ x = 0; y = 0; width = 1400; height = [Math]::Min($altura, 1000); scale = 1 } }
    [IO.File]::WriteAllBytes((Join-Path $Raiz "evidencias\sprint4\$nome"), [Convert]::FromBase64String($foto.data))
    Write-Host "[print salvo: evidencias\sprint4\$nome]" -ForegroundColor DarkGray
}

Titulo "Bloqueio do 2PC no frontend: valor reservado no cartão"
docker compose up -d 2>&1 | Out-Null
EsperarAgencias | Out-Null
Comando "arma a falha coordenador-antes-de-decidir na Agência 2"
cmd /c "docker compose exec -T agencia-2 sh -c `"rm -f /dados/falha-*`" 2>&1" | Out-Null
$env:FALHA_2PC_2 = 'coordenador-antes-de-decidir'
docker compose up -d agencia-2 2>&1 | Out-Null
EsperarAgencias | Out-Null
for ($i = 0; $i -lt 60; $i++) { if ((LiderEm 4093) -eq 2 -and (LiderEm 4094) -eq 2) { break }; Start-Sleep -Seconds 2 }
$login = Invoke-RestMethod -Method Post http://localhost:4093/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
$h = @{ Authorization = "Bearer $($login.token)" }
$antes = Invoke-RestMethod http://localhost:4093/contas/0 -Headers $h
Write-Host ("    conta 0 antes: saldo {0}  reservado {1}" -f $antes.saldo, $antes.reservado)
Comando "POST /transferencias 0 -> 1, valor 50 (a coordenadora cai antes de decidir)"
try { Invoke-RestMethod -Method Post http://localhost:4093/transferencias -Headers $h -ContentType 'application/json' -Body '{"idOrigem":0,"idDestino":1,"valor":50}' -TimeoutSec 30 | Out-Null; Write-Host "    HTTP 200 (inesperado)" -ForegroundColor Red }
catch { Write-Host ("    HTTP {0}" -f [int]$_.Exception.Response.StatusCode) -ForegroundColor Yellow }
Comando "docker compose stop agencia-2"
docker compose stop agencia-2 2>&1 | Out-Null
Remove-Item Env:FALHA_2PC_2 -ErrorAction SilentlyContinue
Start-Sleep -Seconds 8
$durante = Invoke-RestMethod http://localhost:4093/contas/0 -Headers $h
Write-Host ("    conta 0 durante: saldo {0}  reservado {1}  disponível {2}" -f $durante.saldo, $durante.reservado, $durante.disponivel) -ForegroundColor Yellow

docker rm -f iceibank-frontend 2>&1 | Out-Null
docker run -d --name iceibank-frontend -p 5500:80 -v "$($Raiz)\frontend:/usr/share/nginx/html:ro" nginx:alpine 2>&1 | Out-Null
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
$perfil = Join-Path $env:TEMP 'iceibank-edge-continuidade'
Remove-Item $perfil -Recurse -Force -ErrorAction SilentlyContinue
$proc = Start-Process $edge -PassThru -ArgumentList '--headless=new', '--remote-debugging-port=9333', "--user-data-dir=$perfil", '--window-size=1400,1000', '--no-first-run', 'about:blank'
$pagina = $null
for ($i = 0; $i -lt 30 -and -not $pagina; $i++) {
    Start-Sleep -Milliseconds 500
    try { $pagina = (Invoke-RestMethod http://127.0.0.1:9333/json -TimeoutSec 2) | Where-Object { $_.type -eq 'page' } | Select-Object -First 1 } catch { }
}
$ws = New-Object System.Net.WebSockets.ClientWebSocket
$ws.ConnectAsync([Uri]$pagina.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
$script:cdpId = 0
function Cdp($metodo, $params = @{}) {
    $script:cdpId++
    $msg = @{ id = $script:cdpId; method = $metodo; params = $params } | ConvertTo-Json -Depth 6 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($msg)
    $ws.SendAsync([ArraySegment[byte]]::new($bytes), 'Text', $true, [Threading.CancellationToken]::None).Wait()
    $buffer = New-Object byte[] 1048576
    while ($true) {
        $ms = New-Object IO.MemoryStream
        do {
            $r = $ws.ReceiveAsync([ArraySegment[byte]]::new($buffer), [Threading.CancellationToken]::None).Result
            $ms.Write($buffer, 0, $r.Count)
        } while (-not $r.EndOfMessage)
        $resp = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
        if ($resp.id -eq $script:cdpId) { return $resp.result }
    }
}
function Js($codigo) { Cdp 'Runtime.evaluate' @{ expression = $codigo; awaitPromise = $true } | Out-Null }

Cdp 'Page.navigate' @{ url = 'http://127.0.0.1:5500/' } | Out-Null
Start-Sleep -Seconds 3
Js "document.getElementById('usuario').value='admin'; document.getElementById('senha').value='123456'; document.getElementById('login-form').requestSubmit();"
Start-Sleep -Seconds 3
Js "document.getElementById('consulta-id').value='0'; document.getElementById('consulta-button').click();"
Start-Sleep -Seconds 5
Foto 'frontend-reserva.png'

Comando "docker compose up -d agencia-2   (sem a falha; aborto presumido ao subir)"
docker compose up -d agencia-2 2>&1 | Out-Null
for ($i = 0; $i -lt 60; $i++) {
    try { if ((Invoke-RestMethod http://localhost:4093/contas/0 -Headers $h).reservado -eq 0) { break } } catch { }
    Start-Sleep -Seconds 3
}
$depois = Invoke-RestMethod http://localhost:4093/contas/0 -Headers $h
Write-Host ("    conta 0 depois: saldo {0}  reservado {1}  disponível {2}" -f $depois.saldo, $depois.reservado, $depois.disponivel) -ForegroundColor Green
for ($i = 0; $i -lt 30; $i++) { if ((LiderEm 4093) -eq 2) { break }; Start-Sleep -Seconds 2 }
Start-Sleep -Seconds 4
Js "document.getElementById('consulta-id').value='0'; document.getElementById('consulta-button').click();"
Start-Sleep -Seconds 4
Foto 'frontend-reserva-resolvida.png'

$ws.Dispose()
Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" | Where-Object { $_.CommandLine -match 'iceibank-edge-continuidade' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
docker rm -f iceibank-frontend 2>&1 | Out-Null
Stop-Transcript | Out-Null
Write-Host "Concluído." -ForegroundColor Green
