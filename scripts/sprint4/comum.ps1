# Funções comuns dos scripts de evidência do Sprint 4.
# Os prints são capturas reais da janela do PowerShell, salvas em evidencias\sprint4.

$ErrorActionPreference = 'Continue'
$Raiz = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $Raiz
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Janela {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
[Janela]::SetProcessDPIAware() | Out-Null
$Console = [Janela]::GetConsoleWindow()
[Janela]::ShowWindow($Console, 3) | Out-Null   # maximiza a janela

if (-not (Test-Path (Join-Path $Raiz '.env'))) {
    Set-Content -Path (Join-Path $Raiz '.env') -Value 'TOKEN_INTERNO=troque-este-segredo'
}
$Token = (Get-Content (Join-Path $Raiz '.env') | Where-Object { $_ -match '^TOKEN_INTERNO=' }) -replace '^TOKEN_INTERNO=', ''

function Titulo($texto) {
    Clear-Host
    Write-Host ("=" * 90) -ForegroundColor DarkCyan
    Write-Host "  ICEIBank - Sprint 4 - $texto" -ForegroundColor Cyan
    Write-Host ("=" * 90) -ForegroundColor DarkCyan
    Write-Host "PS> Get-Date" -ForegroundColor Yellow
    Get-Date | Out-Host
}

function Comando($texto) {
    Write-Host ""
    Write-Host "PS> $texto" -ForegroundColor Yellow
}

function Print($nome) {
    # PrintWindow captura o conteúdo da própria janela do PowerShell, mesmo que
    # outra janela esteja por cima dela.
    Start-Sleep -Milliseconds 800
    $r = New-Object Janela+RECT
    [Janela]::GetWindowRect($Console, [ref]$r) | Out-Null
    $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
    $bmp = New-Object System.Drawing.Bitmap $w, $h
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $hdc = $g.GetHdc()
    [Janela]::PrintWindow($Console, $hdc, 2) | Out-Null
    $g.ReleaseHdc($hdc)
    # corta a borda da janela maximizada (fica fora da tela)
    $borda = [Math]::Max(0, -$r.Left)
    $util = New-Object System.Drawing.Rectangle $borda, $borda, ($w - 2 * $borda), ($h - 2 * $borda)
    $final = $bmp.Clone($util, $bmp.PixelFormat)
    if ($global:SufixoPrint) { $nome = $nome -replace '\.png$', "$($global:SufixoPrint).png" }
    $destino = Join-Path $Raiz "evidencias\sprint4\$nome"
    $final.Save($destino, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose(); $final.Dispose()
    Write-Host "[print salvo: evidencias\sprint4\$nome]" -ForegroundColor DarkGray
    Start-Sleep -Seconds 2
}

function EsperarAgencias($portas = @(4000, 4001, 4002), $limiteSeg = 300) {
    $inicio = Get-Date
    foreach ($p in $portas) {
        while ($true) {
            try { Invoke-RestMethod "http://localhost:$p/bully/lider" -TimeoutSec 2 | Out-Null; break }
            catch {
                if (((Get-Date) - $inicio).TotalSeconds -gt $limiteSeg) { Write-Host "Agência na porta $p não respondeu." -ForegroundColor Red; return $false }
                Start-Sleep -Seconds 2
            }
        }
    }
    return $true
}

function Login {
    $r = Invoke-RestMethod -Method Post http://localhost:4000/auth/login -ContentType 'application/json' -Body '{"usuario":"admin","senha":"123456"}'
    return @{ Authorization = "Bearer $($r.token)" }
}
