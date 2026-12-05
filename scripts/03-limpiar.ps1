# Borra los recursos del taller (no desinstala Argo Rollouts).
# Uso: powershell -ExecutionPolicy Bypass -File .\scripts\03-limpiar.ps1
kubectl delete namespace taller-rollouts --ignore-not-found
