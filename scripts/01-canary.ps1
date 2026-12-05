# Demostración de la estrategia Canary con Argo Rollouts.
# El script avanza paso a paso y se detiene para que tomes cada captura.
#
# Uso (desde la carpeta del proyecto):
#   powershell -ExecutionPolicy Bypass -File .\scripts\01-canary.ps1
#
# Recomendado: en otra ventana deja abierto el tablero de Argo Rollouts
#   kubectl argo rollouts dashboard      (luego abre http://localhost:3100)

$ns = "taller-rollouts"
$ro = "app-canary"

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

Paso "1. Desplegar v1 (imagen argoproj/rollouts-demo:blue)"
kubectl apply -f .\k8s\00-namespace.yaml
kubectl apply -f .\k8s\canary\
Start-Sleep -Seconds 15
Estado
Write-Host "`nSe abrirá una ventana con la página de la aplicación (déjala abierta)."
Start-Process powershell -ArgumentList "-NoExit", "-Command", "minikube service $ro -n $ns"
Captura "CAPTURA 02: estado del Rollout (v1 Healthy) y la página con cuadros AZULES."

Paso "2. Publicar v2 (imagen argoproj/rollouts-demo:yellow) -> 20 %"
kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:yellow -n $ns
Start-Sleep -Seconds 20
Estado
Captura "CAPTURA 03: Rollout en 'Paused' con SetWeight 20 (1 pod amarillo y 4 azules) y la página con ~20 % amarillo."

Paso "3. Promoción manual -> 40 % (pausa de 2 minutos)"
kubectl argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 20
Estado
Captura "CAPTURA 04: SetWeight 40 con la pausa de 2 minutos corriendo (aparece 'PauseDuration')."

Paso "4. Esperando a que pasen las pausas de 60 % y llegue a 80 % (unos 4 minutos)"
Write-Host "Puedes mirar el avance en el tablero (http://localhost:3100)."
Start-Sleep -Seconds 130
Estado
Captura "CAPTURA 05: SetWeight 60 (3 pods amarillos)."
Start-Sleep -Seconds 150
Estado
Captura "CAPTURA 06: SetWeight 80 detenido en pausa manual."

Paso "5. Promoción manual final -> 100 %"
kubectl argo rollouts promote $ro -n $ns
Start-Sleep -Seconds 20
Estado
Captura "CAPTURA 07: v2 al 100 %, Rollout Healthy y la página toda AMARILLA."

Paso "6. Simular un problema: publicar v3 con fallas (argoproj/rollouts-demo:bad-red)"
kubectl argo rollouts set image $ro app=argoproj/rollouts-demo:bad-red -n $ns
Start-Sleep -Seconds 20
Estado
Captura "CAPTURA 08: canary al 20 % con la versión mala; en la página aparecen cuadros ROJOS con errores."

Paso "7. Rollback: abortar el despliegue"
kubectl argo rollouts abort $ro -n $ns
Start-Sleep -Seconds 15
Estado
Captura "CAPTURA 09: Rollout 'Degraded' (abortado); todo el tráfico volvió a la versión estable v2 (amarillo)."

Paso "8. Rollback: volver la definición a la revisión anterior (undo)"
kubectl argo rollouts undo $ro -n $ns
Start-Sleep -Seconds 15
Estado
Captura "CAPTURA 10: Rollout Healthy otra vez en v2, la versión mala quedó descartada."

Paso "9. (Opcional) Rollback a v1 con una revisión específica"
$resp = Read-Host "¿Quieres volver también a v1 (azul)? (s/n)"
if ($resp -eq "s") {
    kubectl argo rollouts undo $ro -n $ns --to-revision=1
    Start-Sleep -Seconds 10
    kubectl argo rollouts promote $ro -n $ns --full
    Start-Sleep -Seconds 20
    Estado
    Captura "CAPTURA 11: de vuelta en v1 (azul) al 100 %."
}

Write-Host "`nFin de la demostración Canary." -ForegroundColor Green
