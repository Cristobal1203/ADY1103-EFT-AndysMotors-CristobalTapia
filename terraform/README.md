# Terraform · Infraestructura EFT Andys Motors

Una sola EC2 `t3.medium` con el entorno del caso (8 contenedores), Prometheus + Grafana +
node_exporter y el CloudWatch Agent, más todos los recursos de observabilidad en AWS.

| Archivo | Crea |
|---|---|
| `security.tf` | SG: 22 y 80 públicos; 3000, 9090 y 8404 solo para `admin_cidr` |
| `compute.tf` + `templates/user_data.sh.tftpl` | EC2 que instala Docker, levanta el caso, clona tu repo EFT y levanta el monitoreo y el agente |
| `observabilidad.tf` | Log Group (30 días), 5 filtros métricos, SNS + correo, 4 alarmas, dashboard unificado |
| `providers.tf` / `locals.tf` | Etiquetas FinOps en todos los recursos (`default_tags`) |

## Despliegue (PowerShell)

```powershell
# 1. Credenciales del Learner Lab: AWS Details -> AWS CLI: Show -> pegar
notepad $HOME\.aws\credentials
aws sts get-caller-identity

# 2. Variables
cd $HOME\Documents\Monitoreo\EFT\terraform
Copy-Item terraform.tfvars.example terraform.tfvars
(Invoke-RestMethod ifconfig.me) + "/32"     # copia este valor en admin_cidr
notepad terraform.tfvars

# 3. Desplegar
terraform init
terraform validate
terraform plan -out eft.plan
terraform apply eft.plan
terraform output
```

Después del `apply`:

1. **Confirma la suscripción** en el correo "AWS Notification - Subscription Confirmation".
2. Espera **8-10 minutos** (build de la imagen y arranque). En EC2 Instance Connect ejecuta el valor de `terraform output verificar_instalacion`.
3. Etiqueta el dashboard: ejecuta el comando de `terraform output etiquetar_dashboard`.
4. Abre `urls.prometheus`: deben aparecer **9 targets UP**. Grafana: carpeta *Andys Motors - EFT*.

## Si cambias la configuración del monitoreo

Haz `git push` desde tu PC y en la EC2:
```bash
cd ~/eft && git pull && cd monitoreo && docker compose restart prometheus grafana
```

## Nueva sesión del lab
Las credenciales cambian (repite el paso 1) y la IP pública también: `terraform refresh; terraform output urls`.
Si cambiaste de red, actualiza `admin_cidr` y ejecuta `terraform apply` (solo modifica la regla del SG).

## Destruir (después de tener todas las evidencias)
```powershell
terraform destroy
```
