# Taller: despliegue progresivo con Argo Rollouts

Despliegue progresivo de una aplicación en Kubernetes (Minikube) con **Argo Rollouts**,
usando las estrategias **Canary** y **Blue-Green**, con promoción manual y rollback.

## Estructura

```
argo-rollouts-taller/
├── k8s/
│   ├── 00-namespace.yaml          # namespace taller-rollouts
│   ├── canary/
│   │   ├── rollout.yaml           # Rollout Canary 20-40-60-80-100 %
│   │   └── service.yaml
│   └── bluegreen/
│       ├── rollout.yaml           # Rollout Blue-Green con promoción manual
│       └── services.yaml          # servicio activo y servicio preview
└── scripts/
    ├── 00-instalar.ps1            # Minikube + Argo Rollouts + plugin
    ├── 01-canary.ps1              # demostración Canary paso a paso
    ├── 02-bluegreen.ps1           # demostración Blue-Green paso a paso
    ├── 03-limpiar.ps1             # borra los recursos del taller
    └── 04-demo-automatica.ps1     # corre todo y guarda las capturas
ejecutar-demo.cmd                  # doble clic: lanza 04-demo-automatica.ps1
evidencias/capturas/               # capturas de pantalla de la ejecución
```

## Cómo se cumple cada condición

| Condición | Dónde |
|---|---|
| Recurso `Rollout` en lugar de `Deployment` | `k8s/canary/rollout.yaml`, `k8s/bluegreen/rollout.yaml` (`kind: Rollout`) |
| Canary con incrementos de 20 % | `setWeight: 20, 40, 60, 80, 100` con 5 réplicas (1 pod = 20 %) |
| Pausas entre etapas | un `pause` después de cada `setWeight` |
| Duración de pausa para validar | `pause: {duration: 2m}` en 40 % y 60 % |
| Imágenes diferenciadas v1 / v2 | v1 `argoproj/rollouts-demo:blue`, v2 `argoproj/rollouts-demo:yellow` |
| Promoción manual | `pause: {}` en 20 % y 80 % (Canary) y `autoPromotionEnabled: false` (Blue-Green), se avanza con `kubectl argo rollouts promote` |
| Rollback | versión con fallas `argoproj/rollouts-demo:bad-red` + `kubectl argo rollouts abort` y `undo` |

La imagen `rollouts-demo` muestra una página con cuadros del color de la versión que responde,
así se ve en pantalla qué porcentaje del tráfico va a cada versión. La variante `bad-red`
devuelve errores a propósito, para simular el problema.

## Requisitos

- Docker Desktop
- Minikube y kubectl
- PowerShell (Windows)

## Ejecución

Desde la carpeta del proyecto, en PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\00-instalar.ps1
```

En **otra ventana**, abre el tablero de Argo Rollouts (sirve para las capturas):

```powershell
kubectl argo rollouts dashboard
# abrir http://localhost:3100
```

Luego corre las demostraciones. Cada script se detiene y dice qué captura tomar:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\01-canary.ps1
powershell -ExecutionPolicy Bypass -File .\scripts\02-bluegreen.ps1
```

Al terminar:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\03-limpiar.ps1
```

### Demostración automática con capturas

Doble clic en `ejecutar-demo.cmd`. Instala lo que falte (Minikube, kubectl, plugin), corre Canary,
Blue-Green y los rollbacks, y guarda una captura de pantalla por paso en `evidencias/capturas`.
En cada paso cuenta 50 peticiones reales al servicio para mostrar qué porcentaje responde cada versión.
Tarda unos 12 minutos y toma la pantalla completa, así que no se debe usar la PC mientras corre.

## Comandos principales (por si se hace a mano)

```powershell
# desplegar
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f k8s/canary/

# ver el estado (con --watch se actualiza solo)
kubectl argo rollouts get rollout app-canary -n taller-rollouts --watch

# publicar una versión nueva
kubectl argo rollouts set image app-canary app=argoproj/rollouts-demo:yellow -n taller-rollouts

# promoción manual (siguiente etapa) o directa al 100 %
kubectl argo rollouts promote app-canary -n taller-rollouts
kubectl argo rollouts promote app-canary -n taller-rollouts --full

# rollback
kubectl argo rollouts abort app-canary -n taller-rollouts      # corta el despliegue y vuelve a la versión estable
kubectl argo rollouts undo  app-canary -n taller-rollouts      # vuelve la definición a la revisión anterior
kubectl argo rollouts undo  app-canary -n taller-rollouts --to-revision=1

# abrir la aplicación
minikube service app-canary -n taller-rollouts
```

## Flujo de la demostración

**Canary**

1. v1 (azul) desplegada y estable.
2. `set image` a v2 (amarillo) → 20 % y pausa manual.
3. `promote` → 40 % → pausa de 2 min → 60 % → pausa de 2 min → 80 % → pausa manual.
4. `promote` → 100 % v2.
5. Se publica v3 con fallas (`bad-red`) → 20 %, se ven errores en la página.
6. `abort` → el tráfico vuelve a v2 al instante. `undo` → la definición regresa a v2.

**Blue-Green**

1. v1 (azul) en el servicio activo.
2. `set image` a v2 (amarillo) → solo el servicio preview la muestra; los usuarios siguen en v1.
3. `abort` → rollback antes de promover, los usuarios nunca vieron v2.
4. `retry` y `promote` → el servicio activo pasa a v2.
5. `undo` y `promote` → rollback a v1 después de promover.
