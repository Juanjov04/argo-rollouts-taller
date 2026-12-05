# Instala lo necesario para el taller en Windows (PowerShell):
#   1. Arranca Minikube
#   2. Instala el controlador de Argo Rollouts en el clúster
#   3. Descarga el plugin "kubectl argo rollouts"
#
# Uso (desde la carpeta del proyecto):
#   powershell -ExecutionPolicy Bypass -File .\scripts\00-instalar.ps1

$ErrorActionPreference = "Stop"

Write-Host "`n== 1. Minikube ==" -ForegroundColor Cyan
$estado = (minikube status --format "{{.Host}}" 2>$null)
if ($estado -ne "Running") {
    minikube start --driver=docker
} else {
    Write-Host "Minikube ya está encendido."
}

Write-Host "`n== 2. Controlador de Argo Rollouts ==" -ForegroundColor Cyan
kubectl create namespace argo-rollouts --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argo-rollouts -f https://github.com/argoproj/argo-rollouts/releases/latest/download/install.yaml
kubectl rollout status deployment/argo-rollouts -n argo-rollouts --timeout=180s

Write-Host "`n== 3. Plugin kubectl-argo-rollouts ==" -ForegroundColor Cyan
$carpetaBin = Join-Path $HOME "bin"
New-Item -ItemType Directory -Force -Path $carpetaBin | Out-Null
$plugin = Join-Path $carpetaBin "kubectl-argo-rollouts.exe"
if (-not (Test-Path $plugin)) {
    Invoke-WebRequest -UseBasicParsing `
        -Uri "https://github.com/argoproj/argo-rollouts/releases/latest/download/kubectl-argo-rollouts-windows-amd64" `
        -OutFile $plugin
}

# Agrega la carpeta al PATH de esta ventana y al PATH del usuario
if (-not ($env:Path -split ";" | Where-Object { $_ -eq $carpetaBin })) {
    $env:Path = "$carpetaBin;$env:Path"
}
$pathUsuario = [Environment]::GetEnvironmentVariable("Path", "User")
if (-not ($pathUsuario -split ";" | Where-Object { $_ -eq $carpetaBin })) {
    [Environment]::SetEnvironmentVariable("Path", "$carpetaBin;$pathUsuario", "User")
}

kubectl argo rollouts version

Write-Host "`nListo. CAPTURA 01: esta ventana con la versión del plugin y el controlador corriendo:" -ForegroundColor Green
kubectl get pods -n argo-rollouts
