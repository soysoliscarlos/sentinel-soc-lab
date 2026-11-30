[English](README.md) | **Español**

# Azure SOC L2 Cyber Range: Threat Detection & Incident Response con IaC
### Laboratorio Efímero de Ciberseguridad Cloud con Terraform, Ansible y Microsoft Sentinel

[![Licencia: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Terraform CI](https://github.com/soysoliscarlos/sentinel-soc-lab/actions/workflows/terraform-ci.yml/badge.svg)](.github/workflows/terraform-ci.yml)

> **Repositorio oficial de GitHub:** [https://github.com/soysoliscarlos/sentinel-soc-lab](https://github.com/soysoliscarlos/sentinel-soc-lab)

> **Presentación:** este repositorio incluye las diapositivas de la ponencia en PDF: [Bootcamp Analista SOC Nivel 2 2026 - Comunidad DOJO.pdf](slides/Bootcamp%20Analista%20SOC%20Nivel%202%202026%20-%20Comunidad%20DOJO.pdf).

Guía operativa propuesta: [cobertura de Sentinel y pruebas controladas](docs/Sentinel-Coverage-and-Testing.es.md), con fuentes pendientes, consultas KQL y ejemplos de incidentes. No añade infraestructura ni ejecuta pruebas sobre Azure.

## Alcance confirmado

Código de infraestructura para un laboratorio en `eastus2`. El despliegue base fue iniciado por el usuario; Application Gateway/WAF se ha retirado del código por solicitud del usuario. Este cambio no ejecuta eliminaciones en Azure ni simulaciones. La validación local no demuestra disponibilidad regional, permisos, cuotas ni llegada real de logs.

| Componente | Configuración inicial | Telemetría al workspace de Sentinel |
| --- | --- | --- |
| Ubuntu 22.04 LTS | D2s_v6, clave SSH, IP pública Standard estática | AMA + DCR: `Syslog` de autenticación, daemon, kernel y sistema; `Heartbeat`. Con Ansible: Apache `local6` y PostgreSQL `local5`, preparado sin aplicar |
| Windows Server 2022 | D2s_v6, RDP, IP pública Standard estática | AMA + DCR: `SecurityEvent`, errores/advertencias de System y Application en `Event`; `Heartbeat`. Auditoría de logon/procesos y argumentos de 4688 preparada. Con Ansible: IIS `W3CIISLog` y auditoría/canales AD DS, sin aplicar |
| App Service Linux | Plan B1, endpoint HTTPS, sin aplicación desplegada | HTTP, consola, auditoría de publicación, restricciones IP y plataforma en tablas `AppService*` |
| AKS | Free, 2 nodos D4s_v6, Azure CNI Overlay, Entra ID y Azure RBAC | Container Insights: `ContainerLogV2`, `KubeEvents`, `KubePodInventory`; diagnósticos: `AKSAuditAdmin` y `AKSControlPlane`. Se añade `guard` al código, aún sin aplicar |
| Log Analytics | PerGB2018, 30 días, umbral de 1 GB/día, autenticación local deshabilitada | Workspace único para todos los orígenes |
| Microsoft Sentinel | Onboarding dedicado sobre el workspace | Datos consultables; no incluye reglas analíticas ni playbooks |
| Key Vault Standard | Private Endpoint y DNS privado; endpoint público restringido a `admin_source_cidr`, con RBAC | Auditoría `AuditEvent` hacia `AZKVAuditLogs` |
| Azure Activity | Diagnóstico de la suscripción, ocho categorías | `AzureActivity`, incluye recursos ajenos al laboratorio dentro de la misma suscripción |

**Cambio confirmado durante el diseño:** se sustituyó el perfil inicial de un nodo D2 por dos nodos D4s_v5 (luego D4s_v6) para respetar los requisitos vigentes del pool de sistema AKS: mínimo dos nodos y SKU de al menos 4 vCPU/4 GB, sin serie B. Free solo se refiere al nivel de administración del clúster, no a los nodos ni al resto de recursos.

**Ajuste tras el primer apply (2026-10-22):** en la suscripción destino, eastus2 devuelve `NotAvailableForSubscription` para las series B y Dv5 (las VM fallaron con `SkuNotAvailable` y AKS rechazó D4s_v5). Las VM pasan a `Standard_D2s_v6` y AKS a `Standard_D4s_v6`, que sí están disponibles salvo en la zona 2 (el código no fija zonas). La familia Dsv6 tiene cuota de 350 vCPU y el límite regional es de 65 vCPU; el stack usa 12 (+4 durante actualizaciones de AKS). Comprobar antes de cambiar tamaños con `az vm list-skus --location eastus2 --size <SKU> --all -o table` y `az vm list-usage --location eastus2 -o table`.

Terraform administra infraestructura, identidades, roles, agentes AMA y recolección. Cloud-init garantiza `rsyslog` en Ubuntu. Una extensión Custom Script configura auditoría de logon/procesos Windows mediante [Configure-WindowsAudit.ps1](scripts/Configure-WindowsAudit.ps1), pendiente de aplicar. [Ansible invocado desde Terraform](Ansible/README.es.md) instala IIS y un bosque AD `lab.example.test` en Windows, y Apache/PostgreSQL en Ubuntu. `enable_ansible` conserva `false` como valor por defecto, pero **está activado en las entradas del laboratorio; no se ejecutó contra Azure en este cambio**. Su preparación SSH se integra en la misma extensión Windows, preservando la auditoría.

Tras instalar y verificar los servicios, Ansible configura sus logs y Terraform amplía las DCR existentes hacia el mismo workspace: IIS W3C, auditoría/canales AD DS, archivos Apache por rsyslog y PostgreSQL por Syslog. **SQL completo autorizado mediante `log_statement='all'`: puede registrar secretos y datos personales y aumentar mucho la ingesta.** No se deshabilitan la cuota ni la retención existentes; revisar [rutas, límites y consultas de verificación](Ansible/README.es.md#telemetría-y-referencias). Quedan fuera Sysmon, las políticas de auditoría no declaradas, aplicaciones, workloads Kubernetes y simulaciones. Defender for Servers, las reglas de detección y las hunting queries son opt-in y se describen en la sección «Contenido de Sentinel».

No se crean conectores heredados de Azure Activity ni agentes MMA/OMS en las VM. El bloque Terraform `oms_agent` es el nombre conservado por AzureRM para el complemento de monitoreo AKS con autenticación por identidad administrada; se configura además su DCR y asociación explícita. El onboarding no instala soluciones de Content Hub ni configura conectores de Entra/Microsoft 365.

### Creación opcional de componentes

Los cuatro interruptores booleanos de [terraform.tfvars](terraform.tfvars) conservan `true` por defecto:

```hcl
create_app_service = true
create_linux_vm    = true
create_windows_vm  = true
create_aks         = true
```

Cada `false` excluye el componente y sus dependencias exclusivas: plan de App Service; IP, NIC, NSG, credenciales, extensiones y DCR de cada VM; subred, identidad, roles y Container Insights de AKS. La subred de VM se conserva mientras haya al menos una VM habilitada. Los outputs del componente desactivado son `null` (Terraform no los muestra).

Por decisión confirmada, `enable_ansible = true` **requiere ambas VM habilitadas**; la validación rechaza cualquier otra combinación. Para omitir una VM, establecer también `enable_ansible = false`. Los servicios compartidos (grupo, VNet, Key Vault con Private Endpoint/DNS, Log Analytics, Sentinel y Azure Activity) permanecen y pueden generar cargos.

**Un `false` no pausa un recurso existente: Terraform propondrá eliminarlo en el siguiente plan/apply.** Revisar costos, permisos, pérdida de datos y el plan antes de aplicar. Las instancias condicionales `[0]` evitan reemplazos innecesarios si el componente sigue habilitado.

### Generación de logs al final del despliegue

[log_generation.tf](log_generation.tf) define `terraform_data.log_generation`, que ejecuta [Invoke-SocLabLogGeneration.ps1](scripts/Invoke-SocLabLogGeneration.ps1) con `local-exec` como **último paso del apply**. Depende de:

- Ansible y las extensiones AMA, incluida la auditoría Windows.
- Las tres asociaciones DCR (Linux, Windows y AKS).
- Los diagnostic settings de App Service, AKS, Key Vault y Activity Log.
- El onboarding de Sentinel y los roles de AKS y Key Vault.

Que los recursos existan no garantiza que ya envíen datos. Por eso el script espera primero el `Heartbeat` de las VM presentes y el `KubePodInventory` de AKS si existe y está seleccionado, hasta `log_generation_wait_minutes` (30). Después espera `log_generation_initial_delay_seconds` (300) para los diagnostic settings recién creados. Si una fuente no responde a tiempo, falla sin generar actividad. Los grupos sin recurso se informan como `Skipped`; `WebServers` requiere ambas VM y `Arm` usa la VM Linux. P07 lista los metadatos de secretos y solo lee `linux-ssh-public-key` si existe; sin Linux genera únicamente SecretList y SecretGet fallido sobre un nombre inexistente, sin leer contraseñas.

Cada ejecución produce actividad variada y benigna: en Windows varios 4625 con usuarios inexistentes (P02), varios procesos 4688 (P03) y el ciclo de vida de cuentas/grupos de dominio desechables (P15: 4720/4722/4724/4725/4726/4727/4728/4729/4730/4732/4733/4738 y 4776), creados y eliminados dentro del mismo paso; en Linux `logger` en varias facilidades (P04) y SSH/`su` fallidos con usuarios inexistentes (P04B). P15 requiere que la VM Windows sea controlador de dominio (módulo `ActiveDirectory`).

| Variable | Valor por defecto | Uso |
| --- | --- | --- |
| `enable_log_generation` | `false` (activada en `terraform.tfvars`) | Opt-in de la simulación |
| `log_generation_tests` | `["All"]` | `Windows`, `Linux`, `WebServers`, `AppService`, `KeyVault`, `Arm`, `Aks` |
| `log_generation_verify` | `true` | Consulta cada marcador; la ingesta pendiente se informa y no falla el apply |
| `log_generation_trigger` | `"initial"` | Cambiarlo repite las pruebas en el siguiente apply |

Requisitos del equipo que ejecuta Terraform:
- Azure CLI con sesión iniciada en la suscripción.
- Windows PowerShell.
- La IP de `admin_source_cidr`, que necesitan HTTP, Key Vault y la API de AKS.

Se ejecuta solo al crearse el recurso, o cuando cambian el disparador, las pruebas, el script o una asociación/diagnóstico. Con un error de generación, el apply falla y Terraform repite el recurso en el siguiente apply. La prueba P09 cambia una etiqueta fuera de Terraform y la restaura en el mismo paso, por lo que no deja deriva.

## Contenido de Sentinel

Además del onboarding, el repositorio puede desplegar contenido de Sentinel que **muestra los eventos que genera el script** ([sentinel.tf](sentinel.tf), [sentinel_playbooks.tf](sentinel_playbooks.tf), [sentinel_notebooks.tf](sentinel_notebooks.tf)). Todo es **opt-in** y está desactivado por defecto; `terraform.tfvars` lo activa para el taller.

| Interruptor | Defecto | Qué crea | Requisitos |
| --- | --- | --- | --- |
| `enable_sentinel_analytics` | `false` (activado en `terraform.tfvars`) | 13 reglas analíticas programadas `LAB-Pxx`, un workbook, 2 hunting queries (HUNT-01/HUNT-02, en `sentinel_hunting.tf`) y una regla de automatización | Onboarding de Sentinel |
| `enable_sentinel_playbooks` | `false` (activado en `terraform.tfvars`) | 2 playbooks (Logic Apps) y sus asignaciones de rol | Requiere `enable_sentinel_analytics`; RP `Microsoft.Logic` y `Microsoft.Web` |
| `enable_sentinel_notebooks` | `false` (activado en `terraform.tfvars`) | Workspace de Azure ML (storage, Key Vault, App Insights) y una compute instance | RP `Microsoft.MachineLearningServices` |

Como el proveedor usa `resource_provider_registrations = "none"`, antes de un apply con playbooks o notebooks hay que registrar manualmente los RP:

```powershell
az provider register --namespace Microsoft.Logic
az provider register --namespace Microsoft.Web
az provider register --namespace Microsoft.MachineLearningServices
```

### Reglas analíticas y workbook

Cada regla consulta el marcador de una prueba y crea un incidente `LAB-Pxx`. Los nombres de regla, workbook y regla de automatización son GUID (`random_uuid`), como exige la API. Están configuradas con frecuencia `PT5M` (evaluación cada 5 minutos) y severidades `High` / `Medium` para que los incidentes tengan un *Priority Score* $\ge 15$ y aparezcan de forma directa en el portal unificado de Microsoft Defender XDR (**Casos / Incidentes**) sin ser excluidos por el filtro predeterminado `Priority score: 15 - 100`.

| Regla | Severidad | Prueba y marcador que detecta |
| --- | --- | --- |
| `LAB-P02 - Windows Authentication Failures (Brute Force)` | High | 4625 con cuentas inexistentes `soc-l2-p02-*` ($\ge 2$ intentos) |
| `LAB-P15 - Anomalous AD Account and Group Management` | High | Altas/cambios/bajas de cuentas y grupos desechables `SOCp15/SOCg15` |
| `LAB-P03 - Suspicious Process Execution on Windows` | Medium | 4688 con la línea de comandos `SOC-L2-P03` |
| `LAB-P04B - Linux SSH and su Brute Force` | High | SSH y `su` con usuarios inexistentes `socp04*` |
| `LAB-P05 - Web Scanning and Reconnaissance on App Service` | Medium | Rutas/métodos sospechosos con User-Agent `SOC-L2-Lab` |
| `LAB-P07 - Unauthorized or Denied Access in Key Vault` | Medium | Lectura fallida del secreto inexistente `soc-l2-p07` |
| `LAB-P08 - Kubernetes Administrative Modifications` | Medium | Creación de objetos en el namespace `soc-l2-p08` (auditoría admin de AKS) |
| `LAB-P09 - Suspicious ARM Tag Modification` | Medium | Modificación no autorizada de etiqueta `SOCPrueba` en `AzureActivity` |
| `LAB-P10 - Warning Event in AKS Pods` | Medium | Eventos Warning de Kubernetes en `KubeEvents` por pods de prueba |
| `LAB-P11 - Anomalous HTTP Request on Apache Server` | Medium | Solicitudes HTTP marcadas hacia Apache en `Syslog local6` |
| `LAB-P12 - Suspicious HTTP Request on IIS Server` | Medium | Sondeo o acceso web marcado en `W3CIISLog` |
| `LAB-P13 - PostgreSQL Database Authentication Failure` | Medium | Intentos fallidos de conexión con usuario inválido en `Syslog local5` |
| `LAB-P14 - Suspicious Event in Windows Application Log` | Medium | Evento de advertencia generado por `SOC-L2-Lab` en `Event` |

El workbook `SOC L2 Lab - Generated Security Events` ([files/soc-workbook.json](files/soc-workbook.json)) agrupa paneles por prueba con un parámetro de rango de tiempo. Se abre en **Sentinel > Workbooks > Mis workbooks** o **Azure Monitor > Workbooks**.

### Playbooks y automatización

Se despliegan como plantillas ARM ([files/playbook-enrich-comment.json](files/playbook-enrich-comment.json) y [files/playbook-tag-triage.json](files/playbook-tag-triage.json)) porque la conexión con identidad administrada no es expresable con `azurerm_api_connection`:

- **enrich** agrega un comentario de enriquecimiento al incidente.
- **triage** marca el incidente como `Active` y añade las etiquetas `SOC-L2-Lab` y `Workshop`.

La regla de automatización `LAB - Tag and Enrich Workshop Incidents` filtra por título que contiene `LAB-`, añade la etiqueta `SOC-L2-Lab` (orden 1) y ejecuta los dos playbooks (orden 2 y 3). Asignaciones de rol creadas:

- Cada playbook (su identidad administrada): **Microsoft Sentinel Responder** sobre el grupo.
- El service principal de Sentinel (`Azure Security Insights`): **Microsoft Sentinel Automation Contributor** sobre el grupo, necesario para que la regla invoque los playbooks.

> **Pendiente de verificar en el portal:** las rutas del conector (`/Incidents/Comment`, `PUT /Incidents`) y la forma de `tagsToAdd` siguen la convención de playbooks exportados, pero no están verificadas contra este tenant. Tras el primer apply conviene abrir cada Logic App, autorizar la conexión `azuresentinel` y validar que las acciones se ejecutan, ajustando el JSON si el portal lo requiere.

### Notebooks (Azure Machine Learning)

[sentinel_notebooks.tf](sentinel_notebooks.tf) crea un workspace de Azure ML con su storage, Key Vault y Application Insights, más una compute instance (`Standard_DS2_v2` por defecto, variable `sentinel_notebook_compute_size`). La identidad administrada de la compute instance recibe **Log Analytics Reader** sobre `soc-l2-law` para que los notebooks consulten con `DefaultAzureCredential`.

Los tres notebooks ([SOC-L2-Events.ipynb](notebooks/SOC-L2-Events.ipynb), [SOC-L2-Hunting.ipynb](notebooks/SOC-L2-Hunting.ipynb) y [SOC-L2-Log-Analysis.ipynb](notebooks/SOC-L2-Log-Analysis.ipynb)) se suben automáticamente al file share del workspace mediante `terraform_data.upload_notebooks` (que usa `az storage file upload`, por lo que requiere Azure CLI autenticado). Si la subida falla, pueden cargarse a mano en **Azure ML Studio > Notebooks**.

### Defender for Servers y hunting queries

- [defender.tf](defender.tf): con `enable_defender_for_servers` activa Defender for Servers (subplan P1/P2 según variable) y la integración WDATP (`azurerm_security_center_setting`). Defender for Cloud, no Terraform, aprovisiona `MDE.Windows` / `MDE.Linux` con su configuración de onboarding. **El alcance es toda la suscripción y genera costo**; revisar antes de aplicar.
- [sentinel_hunting.tf](sentinel_hunting.tf): 2 saved searches (HUNT-01 y HUNT-02) para caza manual, condicionadas a `enable_sentinel_analytics`.

#### Recuperación de extensiones MDE con configuración vacía

Las extensiones explícitas anteriores usaban `settings` vacíos y no incluían `protected_settings` de onboarding. Esto es compatible con los errores de expresión nula en Windows y `NoneType` en Linux, pero los logs de las extensiones dentro de las VM son necesarios para confirmar el fallo exacto. Reintentar la misma configuración vacía o aumentar los timeouts no aporta los datos de onboarding.

Los bloques `removed` de [defender.tf](defender.tf) retiran de la administración de Terraform ambos recursos anteriores, incluidas sus instancias `[0]`, **sin eliminar las extensiones en Azure**. Revisa `terraform plan`: las instancias existentes deben aparecer como no administradas, no como destruidas. Aplicar ese plan revisado registra el traspaso; no repara una extensión ya fallida. Revisa también las demás acciones: los recursos habilitados de Ansible o generación de logs pueden ejecutarse durante un apply completo.

Tras el traspaso, comprueba **Defender for Cloud > Environment settings > suscripción > Defender plans > Endpoint protection**. Si una extensión sigue fallida, revisa primero su estado detallado y sus logs. Confirmada la configuración de onboarding vacía, elimina únicamente esa extensión fallida desde **VM > Extensions** y permite que Defender for Cloud la vuelva a aprovisionar. No elimines extensiones sanas ni desinstales o retires del onboarding el sensor. Estas acciones de recuperación son manuales y este código no las ejecuta.

Requisitos: permisos para administrar la configuración de suscripción `Microsoft.Security` (por ejemplo Security Admin), permiso para eliminar una extensión VM fallida si es necesario, VM encendida con Azure VM Agent operativo, SO compatible, Python 3 en Linux y salida a los endpoints de Defender. Las suscripciones antiguas pueden requerir habilitar adicionalmente la integración Linux. El aprovisionamiento es asíncrono: un `apply` correcto no demuestra protección del endpoint. Verifica `Provisioning succeeded`, servicio `Sense` / estado de onboarding en Windows o `mdatp health` en Linux y un dispositivo incorporado que reporte en el inventario de Defender (el descubrimiento por sí solo no basta). No se necesita un recurso adicional de autoaprovisionamiento MMA/OMS.

Consulta la [guía de integración y diagnóstico de Microsoft](https://learn.microsoft.com/en-us/azure/defender-for-cloud/enable-defender-for-endpoint). Esta corrección solo se valida localmente; la recuperación en Azure queda pendiente de verificar.

> **Costo:** la compute instance **factura por hora mientras está encendida** y no tiene apagado automático en el provider. Detenerla manualmente en el portal o programar un apagado cuando no se use. Las cuotas de la familia de VM deben validarse antes de cambiar el tamaño.

## Verificación real de conexiones e ingesta

Revisión de solo lectura del 2026-10-22 por la noche, con registros hasta aproximadamente **2026-10-23 02:14 UTC**. Se verificaron el grupo `soc-l2-rg`, el grupo administrado `MC_soc-l2-rg_soc-l2-aks_eastus2` y el workspace `soc-l2-law`; Sentinel tiene onboarding `default`. No se aplicaron cambios ni se generaron eventos de prueba.

- Ambas extensiones AMA están en `Succeeded`, con DCR/asociación correcta y destino en el mismo workspace. Se comprobó el recurso de origen de los eventos, no solo el nombre de la tabla.
- AKS está `Running`/`Succeeded`, con Container Insights habilitado, autenticación administrada y DCR/asociación correcta. Reciben Heartbeat los dos nodos.
- Diagnósticos de App Service, Key Vault y AKS apuntan al workspace con destino `Dedicated`. Activity Log de suscripción envía las ocho categorías esperadas.
- El workspace conserva 30 días, cuota de 1 GB/día y estado de ingesta `RespectQuota` durante la revisión. Esto no garantiza que no alcance la cuota más adelante.

| Origen | Evidencia real en las últimas 24 h | Conclusión y límite |
| --- | --- | --- |
| Ubuntu `soc-l2-linux` | `Heartbeat` y `Syslog` con su `_ResourceId` | Conexión e ingesta comprobadas; no equivale a auditd de procesos/archivos |
| Windows `soc-l2-windows` / `soc-win` | `Heartbeat`, 253 `SecurityEvent` y 2 `Event` | Conexión e ingesta comprobadas. Los 221 eventos 4688 consultados no incluyen `CommandLine`; se prepara corrección |
| App Service `soc-l2-web` | 56 HTTP, 99 consola, 32 restricciones IP y 270 plataforma | Cuatro rutas comprobadas; auditoría de publicación está configurada, pero sin eventos: no se acredita su entrega extremo a extremo |
| AKS `soc-l2-aks` | 12 421 `AKSAuditAdmin`, 394 control plane, 27 `KubeEvents`, 336 `KubePodInventory`, Heartbeat de dos nodos | Ingesta comprobada de esas fuentes. `ContainerLogV2` sin eventos; inventario reciente solo de `kube-system`, cuyos stdout/stderr se excluyen por defecto salvo configuración adicional |
| Key Vault `soc-l2-kv01` | 7 `AZKVAuditLogs` | Auditoría con ID de vault correcto; no se leyeron secretos para esta revisión |
| Recursos de soporte y grupo administrado AKS | `AzureActivity` con operaciones de ambos grupos | Cobertura de cambios ARM para VNet, NSG, NIC, IP, discos, DNS privado, Private Endpoint, identidades, plan y recursos administrados; no es cobertura de tráfico o de contenido |

Los conteos son una instantánea de una consulta, no umbrales de salud ni garantía de cobertura futura. No se ejecutó una publicación ni se desplegó un workload para forzar eventos. Se necesita una prueba autorizada con una aplicación/contenedor no sistémico para validar las rutas silenciosas.

**Cambios preparados, no aplicados:**

1. Se incorpora la categoría AKS `guard` a los diagnósticos, para no omitir esa señal de autenticación. No activa el conector de Entra ID del tenant ni incluye lecturas `get/list` de Kubernetes.
2. La extensión `ConfigureWindowsAudit` habilita Logon y Process Creation por GUID independientes del idioma, prioriza subcategorías avanzadas y activa `ProcessCreationIncludeCmdLine_Enabled`. El script falla explícitamente si `auditpol` o el registro fallan. No habilita Sysmon, Script Block Logging ni todas las políticas de cuentas.
3. [Pruebas Terraform](tests/lab.tftest.hcl) verifican destinos, asociaciones, categorías completas, streams/fuentes, esquemas dedicados y la extensión, con proveedores simulados, además de `terraform fmt -check` y `terraform validate`. Los scripts Windows se comprueban con comandos simulados; no acredita ingesta de los servicios recién configurados.

La extensión ejecuta la configuración dentro de la VM como SYSTEM al aplicar Terraform; no necesita Ansible ni un servicio nuevo. **Los argumentos de procesos quedarán en texto plano en los logs**, por lo que no deben contener secretos. Revisar acceso al workspace y posibles GPO que sobrescriban la política. Eliminar la extensión no revierte las políticas; cualquier reversión debe ser explícita. La nueva categoría puede incrementar ingesta y costo aunque no se habilite ningún plan de pago adicional.

Para verificar posteriormente la corrección Windows, sin generar nuevos eventos:

```kusto
SecurityEvent
| where TimeGenerated > ago(30m)
| where Computer startswith "soc-win" and EventID == 4688
| summarize Procesos=count(), ConArgumentos=countif(isnotempty(CommandLine))
```

Acotar la ventana al periodo posterior a aplicar la extensión. Cero eventos no prueba el resultado; si hay procesos nuevos pero ninguno tiene argumentos, investigar la política y el XML local antes de dar la corrección por validada.

**Fuera de esta cobertura:** no hay flujos de red/paquetes, Entra ID del tenant, Defender (salvo opt-in), Sysmon ni auditoría completa de lecturas AKS. Las métricas de los recursos no se exportan indiscriminadamente a Log Analytics. Ningún diagnóstico por recurso puede sustituir estas fuentes. Se encontró una política residual `soc-l2-waf` en Azure, pero no un Application Gateway: no demuestra protección ni telemetría WAF y no se modifica en esta revisión.

## Red y acceso

- VNet `10.20.0.0/16`, subred de VM `10.20.1.0/24` y subred AKS `10.20.2.0/24`. Pods `10.244.0.0/16`, servicios `10.30.0.0/16`.
- Cada NIC de VM tiene su propio NSG: por defecto solo SSH o RDP desde `admin_source_cidr`; se deniega todo otro ingreso, también lateral desde la VNet. Con `enable_ansible = true` se permite además SSH Windows y HTTP de ambas VM desde ese mismo CIDR, y Windows recibe la IP privada fija `10.20.1.10`. No se exponen PostgreSQL ni puertos AD. El firewall del SO sigue aplicando.
- `admin_source_cidr` es obligatorio, IPv4 público, entre /24 y /32; se recomienda la IP de salida real del administrador en /32. `10.10.0.0/16` se descartó porque no identifica el origen público de una conexión a Internet.
- La API de AKS usa ese mismo CIDR, con cuentas locales deshabilitadas. El nodo no tiene IP pública individual; AKS usa Standard Load Balancer para salida.
- App Service tiene acceso público directo por HTTPS, sin Application Gateway, WAF, Private Endpoint ni integración VNet. SCM/Kudu no hereda restricciones de una subred del Gateway.
- AMA y AKS acceden a los endpoints públicos de Azure Monitor. No bloquear salida a Entra ID, Azure Monitor, ARM, repositorios e infraestructura AKS; no hay Firewall, NAT Gateway ni Bastion adicionales.
- El workspace permite ingesta/consulta de red pública autenticada; no permite consultas anónimas. No hay AMPLS/Private Link.
- Key Vault tiene un Private Endpoint en `10.20.3.0/24` y la zona `privatelink.vaultcore.azure.net` vinculada a la VNet. Desde ella se usa el nombre normal del vault, resuelto a su IP privada. El endpoint público permanece habilitado solo para `admin_source_cidr`, con `default_action = "Deny"` y sin bypass de servicios Azure. Esta excepción no restringe el tráfico que entra por Private Endpoint: sigue siendo obligatorio autorizarlo mediante RBAC.

## Requisitos completos para construir y configurar el laboratorio

Para desplegar y operar con éxito este laboratorio SOC L2 de punta a punta, se deben cumplir los siguientes requisitos en Azure (Tenant, Suscripción, Roles, Proveedores y Cuotas), en el entorno local del operador (Herramientas, CLI, Kubernetes, Ansible en WSL) y en la configuración de seguridad.

### 1. Requisitos de Tenant y Cuenta de Microsoft Entra ID
- **Identidad de acceso:** Una cuenta de usuario o Entra ID Service Principal (SPN) con credenciales activas para iniciar sesión vía Azure CLI (`az login`).
- **Object ID:** Terraform captura automáticamente el `object_id` de la identidad autenticada (`data.azurerm_client_config.current.object_id`) para asignarle permisos administrativos en Azure Kubernetes Service (AKS) y Azure Key Vault.
- **Permisos en el Tenant:**
  - Para desplegar la infraestructura base, monitoreo, Sentinel, Azure ML y playbooks **no se requiere ser Global Administrator** del Tenant; basta con tener los roles adecuados en la suscripción de Azure.
  - *Nota opcional:* Solo si en el futuro se desea otorgar consentimiento de administrador para consultas directas a Microsoft Graph API o habilitar conectores de nivel de inquilino (Entra ID audit logs a Sentinel), se requeriría el rol *Global Administrator* o *Security Administrator* de Entra ID.

### 2. Requisitos de Suscripción de Azure
- **Tipo de Suscripción:** Se recomienda enfáticamente utilizar una suscripción de Azure **dedicada y exclusiva para el laboratorio** (Pay-As-You-Go, Microsoft Azure Sponsorship, Visual Studio Enterprise o suscripción de pruebas MVP/Partner).
- **Aislamiento de alcance:** Varios recursos del laboratorio tienen impacto a nivel de suscripción:
  - `AzureActivity`: El diagnóstico de auditoría recolecta operaciones de todos los grupos de recursos de la suscripción hacia el workspace `soc-l2-law`.
  - `Microsoft Defender for Servers`: Con `enable_defender_for_servers = true`, la activación del Plan 1 o Plan 2 aplica sobre **todas las máquinas virtuales** existentes en la suscripción.
  - Purga de Key Vault: La purga definitiva de vaults eliminados (`Microsoft.KeyVault/locations/deletedVaults/purge/action`) durante `terraform destroy` exige permisos con alcance de suscripción.

### 3. Roles y Permisos RBAC de Azure Requeridos
La identidad que ejecuta Terraform (`az login`) debe poseer los siguientes roles asignados sobre la suscripción:
- **Rol principal:** `Contributor` (Colaborador) sobre la suscripción (o sobre el Resource Group si este se precrea, aunque el diagnóstico de suscripción exige alcance de suscripción).
- **Rol de administración de acceso:** `User Access Administrator` o `Role Based Access Control Administrator` sobre la suscripción o grupo de recursos. Este rol es **indispensable** porque Terraform realiza asignaciones de rol RBAC automáticas:
  - A la identidad de la Compute Instance de Azure ML: `Log Analytics Reader` sobre el workspace.
  - A las identidades administradas de las Logic Apps (Playbooks): `Microsoft Sentinel Responder`.
  - Al Service Principal nativo de Sentinel (`Azure Security Insights`): `Microsoft Sentinel Automation Contributor`.
  - A la propia identidad del ejecutor: `Azure Kubernetes Service RBAC Cluster Admin` y `Key Vault Secrets Officer`.
- *Alternativa directa:* El rol **`Owner`** (Propietario) sobre la suscripción reúne ambos permisos (Contributor + User Access Administrator).
- **Permiso para destrucción y purga:** Para ejecutar `terraform destroy` y purgar el Key Vault, la identidad necesita `Microsoft.KeyVault/locations/deletedVaults/purge/action` a nivel de suscripción (incluido en `Contributor` o `Key Vault Contributor`).

### 4. Proveedores de Recursos de Azure (Resource Providers)
Dado que [providers.tf](providers.tf) tiene configurado `resource_provider_registrations = "none"` para evitar bloqueos por falta de permisos de registro en tiempo de ejecución, **todos los proveedores requeridos deben estar previamente registrados** en la suscripción.

| Resource Provider | Propósito en el Laboratorio | Archivo Terraform |
| --- | --- | --- |
| `Microsoft.Compute` | Máquinas virtuales Windows y Linux, extensiones AMA y Custom Script | `compute.tf` |
| `Microsoft.Network` | VNet, Subredes, NSGs, IPs públicas, DNS Privado, Private Endpoint, Load Balancer | `network.tf` |
| `Microsoft.OperationalInsights` | Workspace central de Log Analytics (`soc-l2-law`) | `monitoring.tf` |
| `Microsoft.OperationsManagement` | Soluciones de monitoreo y Container Insights | `main.tf` |
| `Microsoft.SecurityInsights` | Microsoft Sentinel, Onboarding, Reglas analíticas y Reglas de automatización | `main.tf`, `sentinel.tf` |
| `Microsoft.Insights` | Azure Monitor Agent (AMA), Data Collection Rules (DCR), Application Insights | `monitoring.tf`, `sentinel_notebooks.tf` |
| `Microsoft.Web` | Azure App Service Linux y conexiones API de Logic Apps (Playbooks) | `app_service.tf`, `sentinel_playbooks.tf` |
| `Microsoft.ContainerService` | Clúster de Kubernetes (AKS) | `aks.tf` |
| `Microsoft.ManagedIdentity` | Identidades administradas asignadas por usuario (AKS) | `aks.tf` |
| `Microsoft.KeyVault` | Almacén de claves, certificados y secretos con Private Endpoint | `key_vault.tf`, `sentinel_notebooks.tf` |
| `Microsoft.Security` | Microsoft Defender for Cloud, Defender for Servers y WDATP | `defender.tf` |
| `Microsoft.Logic` | Motor de ejecución de Logic Apps para respuesta automatizada (SOAR) | `sentinel_playbooks.tf` |
| `Microsoft.MachineLearningServices` | Workspace de Azure ML y Compute Instance para Jupyter Notebooks | `sentinel_notebooks.tf` |

**Script de validación y registro en PowerShell:**
```powershell
$providers = @(
  "Microsoft.Compute", "Microsoft.Network", "Microsoft.OperationalInsights",
  "Microsoft.OperationsManagement", "Microsoft.SecurityInsights", "Microsoft.Insights",
  "Microsoft.Web", "Microsoft.ContainerService", "Microsoft.ManagedIdentity",
  "Microsoft.KeyVault", "Microsoft.Security", "Microsoft.Logic", "Microsoft.MachineLearningServices"
)
foreach ($p in $providers) {
  $state = (az provider show --namespace $p --query "registrationState" -o tsv 2>$null)
  if ($state -ne "Registered") {
    Write-Host "Registrando proveedor: $p..." -ForegroundColor Yellow
    az provider register --namespace $p --wait
  } else {
    Write-Host "Proveedor ya registrado: $p" -ForegroundColor Green
  }
}
```

### 5. Cuotas de Cómputo y Límites de Capacidad Regional
Verificar que la región objetivo (por defecto `eastus2`) disponga de cuota y capacidad suficiente antes del despliegue:
- **Familia `Standard_Dsv6`:**
  - 2 x VM `Standard_D2s_v6` = 4 vCPUs.
  - 2 x Nodos AKS `Standard_D4s_v6` = 8 vCPUs (más 4 vCPUs de margen temporal durante actualizaciones/surge = hasta 12 vCPUs).
  - *Total familia Dsv6:* Mínimo **12 a 16 vCPUs** disponibles.
- **Familia `Standard_DSv2` (para Azure ML):**
  - 1 x Compute Instance `Standard_DS2_v2` = 2 vCPUs.
- **Direcciones IP Públicas Standard:** Mínimo **2 a 3 IPs públicas** (Ubuntu, Windows y Load Balancer de salida de AKS).
- **Validación previa:**
```powershell
az vm list-usage --location eastus2 -o table
az vm list-skus --location eastus2 --size Standard_D2s_v6 --all -o table
az vm list-skus --location eastus2 --size Standard_D4s_v6 --all -o table
az aks get-versions --location eastus2 -o table
```

### 6. Requisitos del Entorno Local (Estación de Trabajo)
El equipo desde el cual se clona y ejecuta el proyecto requiere:
- **Sistema Operativo:** Windows 10/11 (con PowerShell 5.1 o PowerShell 7+) o Linux (Ubuntu 22.04+ / Debian / Fedora, si no se usa el lanzador WSL de Ansible).
- **Herramientas de Infraestructura:**
  - **Terraform:** versión `>= 1.11.0` y `< 2.0.0` (los mocks de pruebas durante el plan requieren v1.11 o posterior).
  - **Azure CLI (`az`):** versión `>= 2.60.0`. Sesión iniciada con `az login` y suscripción seleccionada con `az account set --subscription "<subscription-id>"`.
  - **Git:** Para clonar y versionar el repositorio.
- **Herramientas de Kubernetes:**
  - **`kubectl`:** Para interactuar con el clúster AKS.
  - **`kubelogin`:** Imprescindible para autenticarse contra el API Server de AKS con Azure RBAC y Entra ID (`kubelogin convert-kubeconfig -l azurecli`).
- **Conectividad de Red del Administrador:**
  - Obtener la IP pública real de salida (IPv4) del operador y configurarla en `terraform.tfvars`:
    ```hcl
    admin_source_cidr = "203.0.113.45/32" # Reemplazar con tu IP pública /32
    ```
  - *Regla:* El firewall de Key Vault, los NSG de las VM y la API de AKS solo permiten conexiones provenientes de este CIDR.

### 7. Requisitos para Ansible (`enable_ansible = true`)
Si se activa la configuración automatizada de servicios (Active Directory, IIS, Apache y PostgreSQL) mediante [ansible.tf](ansible.tf) y [Ansible/](Ansible/README.es.md):
- **Ejecución desde Windows (Vía WSL 2):**
  - Requiere **WSL 2** con una distribución llamada exactamente `Ubuntu`.
  - El lanzador [Invoke-Ansible.ps1](Ansible/Invoke-Ansible.ps1) invoca `wsl -d Ubuntu` para ejecutar el script Python [run.py](Ansible/run.py) y el playbook [site.yml](Ansible/site.yml).
  - En la distribución WSL Ubuntu se requiere:
    - **Python 3.12 o superior** con módulo `venv`: `sudo apt-get install -y python3-venv openssh-client`
    - Entorno virtual en `~/.venvs/soc-ansible`:
      ```bash
      python3 -m venv ~/.venvs/soc-ansible
      ~/.venvs/soc-ansible/bin/python -m pip install -r Ansible/requirements.txt
      ~/.venvs/soc-ansible/bin/ansible-galaxy collection install -r Ansible/requirements.yml
      ```
    - Colecciones requeridas (declaradas en [Ansible/requirements.yml](Ansible/requirements.yml)): `ansible.windows`, `community.windows`, `microsoft.ad`.
- **Condición de Terraform:**
  - `enable_ansible = true` **exige obligatoriamente** `create_linux_vm = true` y `create_windows_vm = true`.
- **Conectividad SSH:** WSL debe tener salida a internet por TCP/22 hacia las IPs públicas de ambas VMs.

### 8. Requisitos para Azure Machine Learning y Notebooks (`enable_sentinel_notebooks = true`)
- **Infraestructura:** Creación del workspace de Azure ML, Key Vault dedicado, App Insights y Storage Account (`<prefijo>mlsa`).
- **Compute Instance:** Creación de `<prefijo>-ci` (tamaño `Standard_DS2_v2`).
- **Librerías Python en el kernel de Azure ML:**
  - Los cuadernos ([SOC-L2-Events.ipynb](notebooks/SOC-L2-Events.ipynb), [SOC-L2-Hunting.ipynb](notebooks/SOC-L2-Hunting.ipynb) y [SOC-L2-Log-Analysis.ipynb](notebooks/SOC-L2-Log-Analysis.ipynb)) utilizan:
    `azure-identity`, `azure-monitor-query`, `pandas`, `matplotlib`.
  - La primera celda de cada cuaderno incluye `%pip install -q azure-identity azure-monitor-query pandas matplotlib` para autoinstalarse en el kernel de Python de Azure ML.
- **Credenciales Zero-Trust:** La autenticación se realiza mediante `DefaultAzureCredential()` utilizando la identidad administrada asignada por el sistema de la Compute Instance, que posee el rol `Log Analytics Reader` sobre `soc-l2-law`.

### 9. Requisitos para Playbooks y SOAR (`enable_sentinel_playbooks = true`)
- **Proveedores de Recursos:** `Microsoft.Logic` y `Microsoft.Web` registrados.
- **Conexiones de API:** Tras el primer `terraform apply`, se debe ingresar al portal de Azure a cada Logic App creada (`<prefijo>-pb-enrich` y `<prefijo>-pb-triage`) para validar y autorizar la conexión del conector `azuresentinel`.

### 10. Requisitos de Seguridad y Protección del Estado de Terraform
- **Datos Sensibles en `terraform.tfstate`:**
  - Terraform genera localmente la clave privada SSH (`linux_ssh_private_key`), la contraseña de Windows (`windows_admin_password`) y la contraseña DSRM (`dsrm`).
  - Todas estas credenciales se almacenan **en texto plano dentro del archivo de estado**. La directiva `sensitive` de Terraform solo oculta los valores en la consola, **no los cifra en el disco**.
- **Reglas Críticas de Almacenamiento:**
  - **NUNCA** guardar el estado en carpetas sincronizadas con servicios en la nube como OneDrive, Dropbox o Google Drive.
  - **NUNCA** hacer commit de archivos `.tfstate`, `.tfstate.backup`, `.tfplan` ni `terraform.tfvars` en repositorios Git públicos (verificar [.gitignore](.gitignore)).
  - **Backend Remoto Recomendado:** Para entornos de equipo o producción, configurar un backend en Azure Blob Storage con cifrado en reposo, acceso exclusivo por RBAC, TLS 1.2+ y lease locking para proteger el estado concurrente.

## Costos y límites del laboratorio

**Presupuesto no confirmado. No hay una cotización validada para esta suscripción.** Antes de aprobar el despliegue, calcular horas de ejecución y tarifas regionales de:

- Dos VM D2s_v6, licencia Windows y discos administrados Standard.
- Dos nodos AKS D4s_v6, discos de nodos, Load Balancer, IP de salida y posible nodo temporal durante operaciones.
- Dos IP públicas de VM y tráfico de red.
- App Service B1 (se factura el plan aunque no haya aplicación).
- Key Vault Standard, operaciones, Private Endpoint (horas y datos) y zona/consultas de DNS privado.
- Ingesta y retención Log Analytics/Microsoft Sentinel. Azure Activity puede tener condiciones de ingesta gratuita; verificarlas en el modelo de precios de la suscripción.

El umbral diario de 1 GB **no es un límite de facturación garantizado**: puede superarse y no aplica igual a todos los tipos de datos. Al alcanzarse puede perderse telemetría y cobertura de detección. Los logs de autenticación y de AKS pueden producir mucho volumen. Se recoge `kube-audit-admin`, no `kube-audit` completo, para reducir ruido; las lecturas de API no quedan cubiertas por esa auditoría filtrada.

Crear un presupuesto/alertas de Cost Management antes de desplegar es una recomendación, no un recurso incluido. No asumir que detener las VM elimina costos: discos, IP, App Service y otros recursos pueden seguir facturando. Revisar también el grupo administrado `MC_` de AKS.

## Uso local y despliegue manual

Ejecutar desde este directorio (`Terraform/`). Los pasos de despliegue siguientes son instrucciones para una ejecución futura autorizada; no se ejecutaron al crear el código.

### Validación sin Azure

```powershell
terraform init -backend=false -input=false
terraform fmt -check -recursive
terraform validate
terraform test
```

Las pruebas usan proveedores mock y `command = plan`: no requieren login ni crean recursos. Validan el perfil, acceso, asociaciones de agentes/DCR, destino único de telemetría, generación/cableado de claves, red/RBAC de Key Vault y acceso HTTPS directo a App Service, además del rechazo de entradas peligrosas. No validan las API de Azure ni la ingesta real.

### Preparar entradas

Editar [terraform.tfvars](terraform.tfvars), que contiene explícitamente todos los SKU y tamaños: VM Linux/Windows, imágenes y discos de sistema, nivel/nodos/SO/balanceador de AKS, App Service, Key Vault, Log Analytics e IP públicas. Se mantienen los valores actuales; las variables conservan sus valores predeterminados para otros archivos de entradas. Los SKU de imágenes deben pertenecer al publisher/offer configurado en [compute.tf](compute.tf); cambiarlos puede reemplazar las VM. Ubuntu en AKS, balanceador Standard, IP públicas Standard y workspace PerGB2018 están restringidos mediante validación al perfil soportado. Otros cambios de SKU requieren comprobar compatibilidad, cuota, disponibilidad y costos, y revisar el plan antes de aplicar.

Verificar la suscripción, la identidad autenticada y que `admin_source_cidr` identifique la salida pública real del ejecutor (por ejemplo, una IP con `/32`). Ya no existen las variables `aks_admin_object_id` ni `linux_ssh_public_key`: quitarlas de cualquier `.tfvars` anterior; los roles se asignan al ejecutor y la clave se genera durante el despliegue autorizado.

Si ya existe una VM con una clave propia, revisar el cambio de clave en el plan y conservar el acceso anterior hasta completar la transición. La generación TLS permanece estable mientras se conserve el estado; reemplazar el recurso TLS rota la clave y requiere revisar cómo AzureRM aplicará el cambio a la VM.

No colocar secretos en este directorio sincronizado con OneDrive. **Antes de plan/apply configurar un backend remoto aprobado con cifrado, RBAC, bloqueo y acceso restringido**, o ejecutar desde una ubicación local no sincronizada y protegida. Por defecto Terraform usaría estado local: este repositorio no crea ni presupone un backend. Conservar `.terraform.lock.hcl`; excluir estados, planes y archivos `.tfvars` de cualquier repositorio.

### Autenticar, planificar y revisar

Una vez preparado el backend elegido y confirmados presupuesto/permisos:

```powershell
az login
az account set --subscription "<subscription-id>"
terraform init
terraform validate
if ($LASTEXITCODE -ne 0) { throw "terraform validate failed" }
terraform plan -out=lab.tfplan
if ($LASTEXITCODE -ne 0) { throw "terraform plan failed" }
```

Revisar el plan y aprobar explícitamente el costo y las modificaciones. El plan guardado contiene datos sensibles; protegerlo y eliminarlo tras su uso. Solo entonces ejecutar manualmente:

```powershell
terraform apply .\lab.tfplan
terraform output
```

No usar `-auto-approve`. Para AKS, instalar `kubectl` y `kubelogin`, autenticarse como la identidad autorizada y obtener credenciales de usuario:

```powershell
az aks get-credentials --resource-group "<prefijo>-rg" --name "<prefijo>-aks"
kubelogin convert-kubeconfig -l azurecli
kubectl get nodes
```

No se exportan kubeconfig, contraseñas ni claves del workspace como outputs. La privada SSH sí tiene un output explícito sensible: `linux_ssh_private_key`. Para usar SSH, exportarla con `terraform output -raw linux_ssh_private_key` exclusivamente a un archivo protegido fuera de OneDrive, sin mostrarla en chats, logs ni repositorios; limitar sus permisos al usuario administrador. No es posible recuperarla desde Key Vault porque allí se almacena solo la pública. Las pruebas mock no generan un par real.

## Operación de Key Vault

- La contraseña Windows ya no es una entrada: retirar `windows_admin_password` de `.tfvars` anteriores y dejar de usar `TF_VAR_windows_admin_password`. Se genera al aplicar y se mantiene estable mientras no se reemplace `random_password.windows_admin`. No se utiliza `timestamp()` ni una rotación automática en cada apply.
- Para RDP, consultar `windows-admin-password` en Key Vault con una identidad autorizada desde la red permitida, preferentemente mediante el portal sin copiarla a logs o archivos. Terraform exporta únicamente `windows_admin_password_secret_id`, no el valor de la contraseña.
- Si la VM ya existe, el primer plan de esta migración cambiará su contraseña; revisar y autorizar el cambio. No rotar el secreto por separado: para una rotación futura, planificar el reemplazo de `random_password.windows_admin` y revisar que la VM y el secreto se actualicen juntos. Guardar un secreto no modifica por sí solo la contraseña del sistema operativo. Si apply falla parcialmente, verificar qué pasos se completaron y reconciliar VM y vault antes de usar RDP.
- El ejecutor de Terraform recibe `Key Vault Secrets Officer` únicamente sobre este vault, para crear y mantener los secretos. Es la misma identidad que recibe administración RBAC de AKS, sin introducir un Object ID manual. El CIDR autoriza red, **no identidad**. Otros usuarios necesitan roles de datos explícitos; no se concede acceso de secretos a las VM automáticamente.
- Ejecutar plan/apply/refresh/destroy desde `admin_source_cidr` o desde una red con acceso al Private Endpoint y resolución DNS privada. Agentes CI con otra IP serán bloqueados. El acceso al plano ARM no garantiza acceso al plano de datos de secretos.
- El RBAC recién creado puede tardar en propagarse. Si Azure responde 403, revisar el error: `ForbiddenByFirewall` requiere corregir red/DNS/origen; una denegación RBAC requiere revisar identidad/rol y su propagación. Reintentar tras confirmar la causa, sin abrir el firewall ni introducir esperas ciegas.
- Consultar solo la pública después del despliegue con `az keyvault secret show --vault-name "<prefijo>-kv01" --name linux-ssh-public-key --query value -o tsv` (o usar el output `key_vault_name`). Dentro de la VNet, `Resolve-DnsName "<prefijo>-kv01.vault.azure.net"` debe resolver a la IP del output `key_vault_private_ip`. No se crea una VPN para el administrador.
- El nombre `${name_prefix}-${key_vault_name_suffix}` (por defecto `kv01`) debe ser globalmente único y cumplir las restricciones de Azure Key Vault (incluida la ausencia de guiones consecutivos); ajustar el prefijo o el sufijo si existe conflicto.
- Soft delete de 7 días está activo, pero purge protection está **deshabilitado** a propósito: `terraform destroy` purga los secretos y el vault, que dejan de ser recuperables y liberan el nombre de inmediato. Purge protection no puede desactivarse después de habilitarlo (el provider falla con *once Purge Protection has been Enabled it's not possible to disable it*).
- **Migración desde despliegues anteriores:** la primera versión creó `<prefijo>-kv` con purge protection. Ese vault nunca podrá purgarse. El cambio a `<prefijo>-kv01` hace que el siguiente `apply` lo **reemplace**: crea un vault nuevo sin protección, vuelve a escribir los secretos, el Private Endpoint, el rol y el diagnóstico, y borra el antiguo. El provider omite la purga del vault protegido y de sus secretos; Azure los elimina al cumplirse los 7 días. Revisar ese reemplazo en el plan antes de aplicarlo. Desde entonces, destroy elimina el vault por completo.
- Auditoría hacia el mismo workspace de Sentinel: consultar `AZKVAuditLogs | where TimeGenerated > ago(30m)`. Verificar generación e ingesta real después del despliegue.

## Verificación operativa después de un despliegue autorizado

> Generación automática de actividad: [Invoke-SocLabLogGeneration.ps1](scripts/Invoke-SocLabLogGeneration.ps1) ejecuta las pruebas P02–P15 de la [guía de cobertura](docs/Sentinel-Coverage-and-Testing.es.md). Terraform la lanza al final del apply con `enable_log_generation` ([detalle](#generación-de-logs-al-final-del-despliegue)), o puede ejecutarse a mano. Usa `-WhatIf` para revisar el alcance sin generar actividad.

1. Comprobar ambas extensiones AMA con estado satisfactorio y la asociación de cada DCR. En Ubuntu comprobar `cloud-init status --wait` y `systemctl status rsyslog`.
2. Hacer un acceso administrativo normal autorizado a cada VM. Algunos eventos Windows, por ejemplo 4688, requieren habilitar previamente la política de auditoría correspondiente; incluirlos en un XPath no habilita esa auditoría ni instala Sysmon.
3. Acceder al endpoint HTTPS de App Service. Sin aplicación propia no se esperan logs de negocio y puede no haber logs de consola. No interpretar el endpoint aprovisionado como aplicación desplegada.
4. Comprobar nodos y pods de monitoreo AKS. No hay workloads de usuario: `ContainerLogV2` dependerá de contenedores que emitan stdout/stderr y de la configuración del agente. Inventario/eventos se recogen con intervalo de 5 minutos; no es un límite de gasto ni una tasa universal de logs.
5. Abrir los Logs del workspace de Sentinel y, después del tiempo de ingesta, ejecutar cada consulta de forma independiente:

```kusto
Heartbeat
| where TimeGenerated > ago(30m)
| summarize Ultimo=max(TimeGenerated) by Computer, OSType
```

```kusto
Syslog
| where TimeGenerated > ago(30m)
| summarize Eventos=count(), Ultimo=max(TimeGenerated) by Computer, Facility
```

```kusto
SecurityEvent
| where TimeGenerated > ago(30m)
| summarize Eventos=count() by Computer, EventID
```

```kusto
Event
| where TimeGenerated > ago(30m)
| summarize Eventos=count() by Computer, EventLog
```

```kusto
AppServiceHTTPLogs
| where TimeGenerated > ago(30m)
| summarize Solicitudes=count() by _ResourceId
```

```kusto
KubePodInventory
| where TimeGenerated > ago(30m)
| summarize Ultimo=max(TimeGenerated) by ClusterName, Namespace
```

```kusto
ContainerLogV2
| where TimeGenerated > ago(30m)
| summarize Registros=count() by PodNamespace, PodName
```

```kusto
AKSAuditAdmin
| where TimeGenerated > ago(30m)
| summarize Operaciones=count() by _ResourceId
```

```kusto
AKSControlPlane
| where TimeGenerated > ago(30m)
| summarize Registros=count() by Category
```

```kusto
AzureActivity
| where TimeGenerated > ago(1h)
| summarize Operaciones=count() by CategoryValue, ResourceGroup
```

Una tabla puede no existir hasta recibir el primer registro; una consulta vacía o con error de tabla inexistente **no confirma** que la integración funcione. Revisar generación de eventos, salida de red, identidad, DCR/asociación, diagnósticos, cuota diaria y latencia. La habilitación base de Sentinel no crea detecciones salvo que se habilite `enable_sentinel_analytics` o reglas adicionales.

### Retirada de Application Gateway y WAF

Por decisión del usuario, el stack ya no incluye Application Gateway, política WAF, su subred dedicada, NSG, IP pública ni diagnóstico. App Service vuelve al acceso público directo por HTTPS, sin protección WAF; SCM/Kudu deja de heredar la restricción a la subred retirada. Se conservan TLS mínimo 1.2 y autenticación básica de publicación deshabilitada.

Si estos recursos ya se desplegaron y siguen en el estado, generar y revisar un plan nuevo: Terraform propondrá eliminarlos y actualizar las restricciones de App Service. No usar `terraform destroy`, porque eliminaría todo el laboratorio, ni quitar recursos del estado manualmente. El retiro en Azure solo ocurre al aplicar el plan autorizado y puede interrumpir conexiones existentes. Usar el output `app_service_url` como endpoint. No reutilizar planes guardados anteriores.

### Container Insights: identidad vacía del complemento

Con `msi_auth_for_monitoring_enabled = true`, Azure puede devolver `oms_agent_identity = []`. No se debe indexar esa lista ni asignar el rol `Monitoring Metrics Publisher` al complemento: la [autenticación administrada de Container Insights](https://learn.microsoft.com/azure/azure-monitor/containers/container-insights-authentication) ya no requiere ese rol. El agente conserva el workspace configurado y la DCR/asociación explícita; la asociación depende del clúster por su `target_resource_id`.

Si un apply anterior falló con `Invalid index` en `aks_monitor`, generar un plan nuevo y revisarlo antes de aplicar; no reutilizar un plan guardado anterior. No es necesario recrear el clúster ni deshabilitar el monitoreo por este error. Verificar después la ingesta con las consultas anteriores.

## Retirada

Solo tras autorización y conservación de cualquier evidencia necesaria:

```powershell
terraform plan -destroy -out=destroy.tfplan
terraform apply .\destroy.tfplan
```

La planificación de destrucción también necesita las variables obligatorias; la contraseña ya no se introduce manualmente.

La destrucción es **permanente** por configuración del bloque `features` en [providers.tf](providers.tf):

| Recurso | Comportamiento en destroy |
|---|---|
| Secretos de Key Vault | Se borran y se purgan (`purge_soft_deleted_secrets_on_destroy`). |
| Key Vault | Se borra y se purga (`purge_soft_delete_on_destroy`); requiere `purge_protection_enabled = false`. |
| Workspace de Log Analytics y Sentinel | Borrado permanente sin la retención de recuperación de 14 días (`permanently_delete_on_destroy`); los datos se pierden. |
| Discos de SO de las VM | Se eliminan con la VM (`delete_os_disk_on_deletion`). |
| AKS (incluido el grupo `MC_`), App Service, red, IPs, DNS privada, DCR, diagnósticos, roles y clave SSH | Se eliminan; no tienen soft delete. |

`recover_soft_deleted_*` está deshabilitado: si existe un vault o secreto borrado con el mismo nombre, `apply` falla en lugar de recuperarlo. Si se ejecuta destroy **antes** de aplicar la migración a `kv01`, el vault antiguo `<prefijo>-kv`, que tiene purge protection, quedará 7 días en soft delete sin poder purgarse. Requisitos para purgar:

- La identidad que ejecuta Terraform necesita `Microsoft.KeyVault/locations/deletedVaults/purge/action` a nivel de **suscripción** (p. ej. Contributor/Key Vault Contributor); un rol limitado al grupo de recursos no basta. La purga de secretos la cubre `Key Vault Secrets Officer`, que Terraform retira después de los secretos.
- Ejecutar destroy desde `admin_source_cidr` o la red privada, porque los secretos se purgan por el plano de datos.
- El bloque `resource_group` en `providers.tf` configura `prevent_deletion_if_contains_resources = false` para que artefactos creados en el portal dentro del grupo del laboratorio no bloqueen el desmontaje; revisar el contenido del grupo antes de destruir. El diagnóstico de suscripción creado por este stack se elimina; no se deben modificar diagnósticos de terceros. Proteger y borrar de forma controlada los planes usados.

## Referencias verificadas para el diseño

- [AzureRM 5.10: AKS](https://registry.terraform.io/providers/hashicorp/azurerm/5.10.0/docs/resources/kubernetes_cluster).
- [AzureRM 5.10: DCR](https://registry.terraform.io/providers/hashicorp/azurerm/5.10.0/docs/resources/monitor_data_collection_rule).
- [AzureRM: onboarding de Sentinel](https://registry.terraform.io/providers/hashicorp/azurerm/5.10.0/docs/resources/sentinel_log_analytics_workspace_onboarding).
- [Requisitos de pools de sistema AKS](https://learn.microsoft.com/azure/aks/use-system-pools).
- [Habilitar monitoreo de AKS](https://learn.microsoft.com/azure/azure-monitor/containers/kubernetes-monitoring-enable).
- [Ejemplo oficial Terraform de Container Insights con MSI y DCR](https://github.com/microsoft/Docker-Provider/blob/ci_prod/scripts/onboarding/aks/onboarding-msi-terraform/main.tf).
- [Límite diario de Log Analytics](https://learn.microsoft.com/azure/azure-monitor/logs/daily-cap).
- [Calculadora de precios Azure](https://azure.microsoft.com/pricing/calculator/).
- [AzureRM: SSH public key](https://registry.terraform.io/providers/hashicorp/azurerm/5.10.0/docs/resources/ssh_public_key).
- [TLS: generación de clave privada y persistencia en estado](https://registry.terraform.io/providers/hashicorp/tls/4.4.2/docs/resources/private_key).
- [Random: contraseña generada y persistencia en estado](https://registry.terraform.io/providers/hashicorp/random/3.9.1/docs/resources/password).
- [Azure Key Vault: Private Link](https://learn.microsoft.com/azure/key-vault/general/private-link-service).
- [Categorías admitidas en diagnósticos AKS, incluida guard](https://learn.microsoft.com/azure/azure-monitor/reference/supported-logs/microsoft-containerservice-managedclusters-logs).
- [Auditoría de procesos y exposición de argumentos 4688](https://learn.microsoft.com/windows-server/identity/ad-ds/manage/component-updates/command-line-process-auditing).
- [auditpol: selección de subcategorías por GUID y permisos](https://learn.microsoft.com/windows-server/administration/windows-commands/auditpol-set).

## Licencia y Comunidad

Este proyecto está distribuido bajo la licencia **GNU General Public License v3.0 (GPLv3)**. Consulta el archivo [LICENSE](LICENSE) para conocer todos los derechos y términos.

- [Guía de Contribución](CONTRIBUTING.es.md)
- [Código de Conducta](CODE_OF_CONDUCT.es.md)
- [Política de Seguridad y Reporte de Vulnerabilidades](SECURITY.es.md)
- [Canales de Soporte y Ayuda](SUPPORT.es.md)
- [Registro de Cambios](CHANGELOG.es.md)
