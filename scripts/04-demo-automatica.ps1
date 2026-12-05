# Corre todo el taller sin intervención y guarda las capturas de pantalla en
# evidencias\capturas. Mientras corre (unos 15-20 minutos) no uses la PC,
# porque cada captura toma la pantalla completa.
#
# Uso: doble clic en ejecutar-demo.cmd (en la carpeta del proyecto)

$ErrorActionPreference = "Continue"
$raiz = Split-Path -Parent $PSScriptRoot
Set-Location $raiz
$ns = "taller-rollouts"
$dirCap = Join-Path $raiz "evidencias\capturas"
New-Item -ItemType Directory -Force -Path $dirCap | Out-Null
$estadoArchivo = Join-Path $raiz "evidencias\estado.txt"
Remove-Item $estadoArchivo -ErrorAction SilentlyContinue
Get-ChildItem $dirCap -Filter *.png -ErrorAction SilentlyContinue | Remove-Item -ErrorAction SilentlyContinue
Start-Transcript -Path (Join-Path $raiz "evidencias\log-ejecucion.txt") -Force | Out-Null
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class Win {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
}
"@
[Win]::SetProcessDPIAware() | Out-Null
$consola = [Win]::GetConsoleWindow()
$procesos = @()

function Estado($texto) {
    "$(Get-Date -Format 'HH:mm:ss') $texto" | Add-Content -Path $estadoArchivo -Encoding UTF8
}
function K {
    & kubectl @args 2>&1 | ForEach-Object { "$_" } | Out-Host
}
function Frente {
    [Win]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    [Win]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [Win]::ShowWindow($consola, 3) | Out-Null
    [Win]::SetForegroundWindow($consola) | Out-Null
    Start-Sleep -Milliseconds 900
}
function Captura($nombre) {
    Start-Sleep -Seconds 1
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $dirCap "$nombre.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Estado "captura $nombre"
}
function Terminal($nombre, $titulo, [scriptblock]$comandos) {
    Frente
    Clear-Host
    Write-Host "### $titulo" -ForegroundColor Cyan
    Write-Host ""
    & $comandos
    Captura $nombre
}
function Navegador($nombre, $url, $espera = 12) {
    if (-not $url) { Estado "sin URL para $nombre"; return }
    Start-Process $url
    Start-Sleep -Seconds $espera
    Captura $nombre
}
function UrlServicio($svc) {
    $f = Join-Path $env:TEMP "url-$svc.txt"
    Remove-Item $f -ErrorAction SilentlyContinue
    $p = Start-Process minikube -ArgumentList "service $svc -n $ns --url" -RedirectStandardOutput $f -WindowStyle Hidden -PassThru
    $script:procesos += $p
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 2
        if (Test-Path $f) {
            $u = Get-Content $f -ErrorAction SilentlyContinue | Where-Object { $_ -match '^http' } | Select-Object -First 1
            if ($u) { Estado "url $svc = $u"; return $u.Trim() }
        }
    }
    Estado "no se obtuvo URL de $svc"
    return $null
}
function Trafico($url, $n = 50) {
    if (-not $url) { return }
    $conteo = @{}
    for ($i = 0; $i -lt $n; $i++) {
        try {
            $r = Invoke-WebRequest -UseBasicParsing -DisableKeepAlive -TimeoutSec 5 -Uri "$url/color"
            $k = ($r.Content -replace '"', '').Trim()
        } catch { $k = "ERROR" }
        $conteo[$k] = 1 + [int]$conteo[$k]
    }
    Write-Host ""
    Write-Host "Tráfico real: $n peticiones a $url/color" -ForegroundColor Yellow
    $conteo.GetEnumerator() | Sort-Object Name | ForEach-Object {
        Write-Host ("  {0,-8} {1,3} respuestas  ({2} %)" -f $_.Name, $_.Value, [math]::Round(100 * $_.Value / $n))
    }
}
function EsperarRollout($ro, $seg = 180) {
    # Espera a que el Rollout quede estable: Healthy, Paused (pods listos) o Degraded
    Start-Sleep -Seconds 3
    for ($t = 0; $t -lt $seg; $t += 3) {
        $fase = & kubectl get rollout $ro -n $ns -o "jsonpath={.status.phase}" 2>$null
        if ($fase -in @("Healthy", "Paused", "Degraded")) { break }
        Start-Sleep -Seconds 3
    }
    Start-Sleep -Seconds 3
}
function EsperarPaso($ro, $indice, $seg = 420) {
    for ($t = 0; $t -lt $seg; $t += 3) {
        $s = & kubectl get rollout $ro -n $ns -o "jsonpath={.status.currentStepIndex}" 2>$null
        if ($s -and [int]$s -ge $indice) { break }
        Start-Sleep -Seconds 3
    }
    EsperarRollout $ro
}

Estado "inicio"

# ---------------------------------------------------------------- preparación
Frente
Write-Host "Preparando Docker, Minikube y Argo Rollouts..." -ForegroundColor Cyan

function Detener($motivo) {
    Estado "ERROR: $motivo"
    Write-Host "`nERROR: $motivo" -ForegroundColor Red
    Stop-Transcript | Out-Null
    Read-Host "Presiona Enter para cerrar"
    exit 1
}

# Herramientas: PATH de la máquina + carpetas conocidas + $HOME\bin
$carpetaBin = Join-Path $HOME "bin"
New-Item -ItemType Directory -Force -Path $carpetaBin | Out-Null
$env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
$extras = @(
    $carpetaBin,
    (Join-Path $env:ProgramFiles "Docker\Docker\resources\bin"),
    (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\resources\bin"),
    (Join-Path $env:ProgramFiles "Kubernetes\Minikube"),
    (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links")
)
foreach ($c in $extras) { if (Test-Path $c) { $env:Path = "$c;$env:Path" } }

if (-not (Get-Command minikube -ErrorAction SilentlyContinue)) {
    Estado "descargando minikube"
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/kubernetes/minikube/releases/latest/download/minikube-windows-amd64.exe" -OutFile (Join-Path $carpetaBin "minikube.exe")
}
if (-not (Get-Command kubectl -ErrorAction SilentlyContinue)) {
    Estado "descargando kubectl"
    $v = (Invoke-WebRequest -UseBasicParsing -Uri "https://dl.k8s.io/release/stable.txt").Content.Trim()
    Invoke-WebRequest -UseBasicParsing -Uri "https://dl.k8s.io/release/$v/bin/windows/amd64/kubectl.exe" -OutFile (Join-Path $carpetaBin "kubectl.exe")
}
$pathUsuario = [Environment]::GetEnvironmentVariable("Path", "User")
if (-not ($pathUsuario -split ";" | Where-Object { $_ -eq $carpetaBin })) {
    [Environment]::SetEnvironmentVariable("Path", "$carpetaBin;$pathUsuario", "User")
}
foreach ($herr in "docker", "minikube", "kubectl") {
    $cmd = Get-Command $herr -ErrorAction SilentlyContinue
    if ($cmd) { Estado "$herr -> $($cmd.Source)" } else { Detener "no se encontró $herr" }
}

& docker info 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Estado "iniciando Docker Desktop"
    $candidatos = @(
        (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\Docker Desktop.exe"),
        (Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe")
    )
    $dd = $candidatos | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($dd) { Start-Process $dd } else { Detener "no se encontró Docker Desktop" }
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 5
        & docker info 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { break }
    }
    if ($LASTEXITCODE -ne 0) { Detener "Docker Desktop no terminó de arrancar (ábrelo a mano y acepta lo que pida)" }
}
Estado "docker listo"
$h = (& minikube status --format "{{.Host}}" 2>$null)
if ($h -ne "Running") {
    Estado "iniciando minikube"
    & minikube start --driver=docker 2>&1 | ForEach-Object { "$_" } | Out-Host
}
$h = (& minikube status --format "{{.Host}}" 2>$null)
if ($h -ne "Running") { Detener "minikube no arrancó" }
& kubectl get nodes 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Detener "kubectl no se conecta a minikube" }
Estado "minikube listo"

& kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f - 2>&1 | Out-Host
K apply --server-side --force-conflicts -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
& kubectl get crd rollouts.argoproj.io 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Detener "no se instalaron los CRD de Argo Rollouts" }
K rollout status deployment/argo-rollouts -n argo-rollouts --timeout=300s
& kubectl rollout status deployment/argo-rollouts -n argo-rollouts --timeout=10s 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Detener "el controlador de Argo Rollouts no quedó listo" }

$plugin = Join-Path $carpetaBin "kubectl-argo-rollouts.exe"
if (-not (Test-Path $plugin)) {
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/argoproj/argo-rollouts/releases/latest/download/kubectl-argo-rollouts-windows-amd64" -OutFile $plugin
}
& kubectl argo rollouts version 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Detener "el plugin kubectl argo rollouts no funciona" }

K delete namespace $ns --ignore-not-found --wait=true
Estado "argo rollouts instalado"

Terminal "01-instalacion" "Argo Rollouts instalado en Minikube" {
    K get nodes
    Write-Host ""
    K get pods -n argo-rollouts
    Write-Host ""
    & kubectl argo rollouts version 2>&1 | Out-Host
}

$dash = Start-Process kubectl -ArgumentList "argo rollouts dashboard" -WindowStyle Hidden -PassThru
$procesos += $dash
Start-Sleep -Seconds 5

# ---------------------------------------------------------------- CANARY
$ro = "app-canary"
K apply -f .\k8s\00-namespace.yaml
K apply -f .\k8s\canary\
& kubectl get rollout $ro -n $ns 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { Detener "no se creó el Rollout $ro" }
EsperarRollout $ro
$urlCanary = UrlServicio $ro
Terminal "02-canary-v1-estable" "Canary - v1 (blue) desplegada y estable" {
    K get "rollout,svc,pods" -n $ns
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "02b-canary-v1-pagina" $urlCanary
Navegador "02c-canary-v1-dashboard" "http://localhost:3100/rollouts/rollout/$ns/$ro" 8

Frente
K argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns
Start-Sleep -Seconds 6
EsperarPaso $ro 1
Terminal "03-canary-v2-20" "Canary - v2 (yellow) al 20 %, en pausa manual" {
    Write-Host "> kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "03b-canary-v2-20-pagina" $urlCanary 15
Navegador "03c-canary-v2-20-dashboard" "http://localhost:3100/rollouts/rollout/$ns/$ro" 8

Frente
K argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 6
EsperarPaso $ro 3
Terminal "04-canary-v2-40" "Canary - promoción manual: v2 al 40 %, pausa de 2 minutos" {
    Write-Host "> kubectl argo rollouts promote $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}

EsperarPaso $ro 5
Terminal "05-canary-v2-60" "Canary - v2 al 60 % (avanzó solo al terminar la pausa)" {
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "05b-canary-v2-60-pagina" $urlCanary 15

EsperarPaso $ro 7
Terminal "06-canary-v2-80" "Canary - v2 al 80 %, en pausa manual" {
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "06b-canary-v2-80-dashboard" "http://localhost:3100/rollouts/rollout/$ns/$ro" 8

Frente
K argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
Terminal "07-canary-v2-100" "Canary - promoción final: v2 al 100 %" {
    Write-Host "> kubectl argo rollouts promote $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "07b-canary-v2-100-pagina" $urlCanary 15

# ---------------------------------------------------------------- ROLLBACK canary
Frente
K argo rollouts set image $ro app=argoproj/rollouts-demo:bad-red -n $ns
Start-Sleep -Seconds 6
EsperarPaso $ro 1 240
Terminal "08-canary-v3-falla" "Simulación de problema - v3 (bad-red) al 20 %" {
    Write-Host "> kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:bad-red -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "08b-canary-v3-falla-pagina" $urlCanary 20

Frente
K argo rollouts abort $ro -n $ns
Start-Sleep -Seconds 20
Terminal "09-canary-abort" "Rollback - abort: el tráfico vuelve a la versión estable v2" {
    Write-Host "> kubectl argo rollouts abort $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Navegador "09b-canary-abort-pagina" $urlCanary 15

Frente
K argo rollouts undo $ro -n $ns
Start-Sleep -Seconds 10
EsperarRollout $ro
Terminal "10-canary-undo" "Rollback - undo: la definición vuelve a la revisión estable" {
    Write-Host "> kubectl argo rollouts undo $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Trafico $urlCanary
}
Estado "canary terminado"

# ---------------------------------------------------------------- BLUE-GREEN
$ro = "app-bluegreen"
K apply -f .\k8s\bluegreen\
EsperarRollout $ro
$urlActivo = UrlServicio "app-bluegreen-activo"
Terminal "12-bluegreen-v1" "Blue-Green - v1 (blue) en el servicio activo" {
    K get "rollout,svc" -n $ns
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Write-Host "`nServicio ACTIVO:"; Trafico $urlActivo 20
}
Navegador "12b-bluegreen-v1-activo" $urlActivo

Frente
K argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
$urlPreview = UrlServicio "app-bluegreen-preview"
Terminal "13-bluegreen-v2-preview" "Blue-Green - v2 (yellow) solo en preview, esperando promoción" {
    Write-Host "> kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Write-Host "`nServicio ACTIVO (usuarios):"; Trafico $urlActivo 20
    Write-Host "`nServicio PREVIEW:"; Trafico $urlPreview 20
}
Navegador "13b-bluegreen-activo-sigue-v1" $urlActivo
Navegador "13c-bluegreen-preview-v2" $urlPreview

Frente
K argo rollouts abort $ro -n $ns
Start-Sleep -Seconds 15
Terminal "14-bluegreen-abort" "Blue-Green - rollback antes de promover (abort)" {
    Write-Host "> kubectl argo rollouts abort $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Write-Host "`nServicio ACTIVO:"; Trafico $urlActivo 20
}
Navegador "14b-bluegreen-activo-v1" $urlActivo

Frente
K argo rollouts retry rollout $ro -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
K argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
Terminal "15-bluegreen-promote" "Blue-Green - promoción manual: v2 pasa al servicio activo" {
    Write-Host "> kubectl argo rollouts retry rollout $ro -n $ns" -ForegroundColor Yellow
    Write-Host "> kubectl argo rollouts promote $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Write-Host "`nServicio ACTIVO:"; Trafico $urlActivo 20
}
Navegador "15b-bluegreen-activo-v2" $urlActivo

Frente
K argo rollouts undo $ro -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
K argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 5
EsperarRollout $ro
Terminal "16-bluegreen-undo" "Blue-Green - rollback después de promover (undo + promote)" {
    Write-Host "> kubectl argo rollouts undo $ro -n $ns" -ForegroundColor Yellow
    Write-Host "> kubectl argo rollouts promote $ro -n $ns" -ForegroundColor Yellow
    Write-Host ""
    K argo rollouts get rollout $ro -n $ns
    Write-Host "`nServicio ACTIVO:"; Trafico $urlActivo 20
}
Navegador "16b-bluegreen-activo-v1" $urlActivo

# ---------------------------------------------------------------- fin
foreach ($p in $procesos) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {} }
Estado "FIN"
Stop-Transcript | Out-Null
Frente
Write-Host "`nListo. Las capturas están en evidencias\capturas" -ForegroundColor Green
Start-Sleep -Seconds 5
