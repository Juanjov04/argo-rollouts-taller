# Demostración de la estrategia Blue-Green con Argo Rollouts.
# El script avanza paso a paso y se detiene para que tomes cada captura.
#
# Uso (desde la carpeta del proyecto):
#   powershell -ExecutionPolicy Bypass -File .\scripts\02-bluegreen.ps1

$ns = "taller-rollouts"
$ro = "app-bluegreen"

function Paso($titulo) {
    Write-Host "`n==================================================" -ForegroundColor Cyan
    Write-Host " $titulo" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
}
function Estado {
    kubectl argo rollouts get rollout $ro -n $ns
}
function Captura($texto) {
    Write-Host "`n>> $texto" -ForegroundColor Yellow
    Read-Host "   Presiona Enter para continuar"
}

Paso "1. Desplegar v1 (azul) como versión activa"
kubectl apply -f .\k8s\00-namespace.yaml
kubectl apply -f .\k8s\bluegreen\
Start-Sleep -Seconds 15
Estado
Write-Host "`nSe abrirán dos ventanas: servicio ACTIVO y servicio PREVIEW (déjalas abiertas)."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "minikube service app-bluegreen-activo -n $ns"
Start-Process powershell -ArgumentList "-NoExit", "-Command", "minikube service app-bluegreen-preview -n $ns"
Captura "CAPTURA 12: Rollout Healthy en v1 y la página del servicio activo en AZUL."

Paso "2. Publicar v2 (amarillo): queda solo en PREVIEW"
kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns
Start-Sleep -Seconds 20
Estado
Captura "CAPTURA 13: Rollout 'Paused'; el ACTIVO sigue azul y el PREVIEW ya muestra amarillo."

Paso "3. Simular un problema en preview y hacer rollback (abort)"
kubectl argo rollouts abort $ro -n $ns
Start-Sleep -Seconds 15
Estado
Captura "CAPTURA 14: despliegue abortado; los usuarios (servicio activo) nunca dejaron de ver v1 azul."

Paso "4. Reintentar v2 y promoverla a mano"
kubectl argo rollouts retry rollout $ro -n $ns
Start-Sleep -Seconds 20
Estado
Read-Host "   Revisa el PREVIEW (amarillo) y presiona Enter para promover"
kubectl argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 15
Estado
Captura "CAPTURA 15: v2 promovida; el servicio ACTIVO ahora muestra AMARILLO."

Paso "5. Rollback después de promover (undo a v1)"
kubectl argo rollouts undo $ro -n $ns
Start-Sleep -Seconds 15
Estado
Read-Host "   v1 está en PREVIEW. Presiona Enter para promoverla"
kubectl argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 15
Estado
Captura "CAPTURA 16: el servicio ACTIVO volvió a v1 (AZUL)."

Write-Host "`nFin de la demostración Blue-Green." -ForegroundColor Green
