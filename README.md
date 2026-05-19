# Reparador Windows Pro

**Reparador Windows Pro** es una herramienta gratuita en PowerShell para técnicos y usuarios avanzados que permite diagnosticar, reparar y mantener equipos con **Windows 10/11** desde un menú guiado.

Autor: **OsageP**  
Versión: **1.0.0**  
Licencia: **MIT**  
Estado: versión inicial pública para uso, revisión y mejora por la comunidad.

> Esta herramienta no es oficial de Microsoft. Úsala bajo tu responsabilidad. Antes de ejecutar reparaciones avanzadas, crea punto de restauración y backup desde el propio menú.

---

## Qué hace

El script centraliza varias tareas habituales de reparación y mantenimiento de Windows:

- Diagnóstico general del sistema.
- Comprobación profunda de Windows Update, BITS, UsoSvc, DoSvc y servicios relacionados.
- Detección de servicios `_bkp` o `_backup` creados por error.
- Detección de servicios huérfanos cuya ruta de ejecutable ya no existe.
- Creación de punto de restauración.
- Backups de registro y servicios.
- Reparación con DISM y SFC.
- Reparación de Windows Update.
- Reparación de red, DNS, Winsock y TCP/IP.
- Reparación de MSI, WMI, VSS y contadores de rendimiento.
- Reparación de asociaciones básicas de archivos.
- Reparación de iconos y miniaturas.
- Restauración del archivo `hosts`.
- Reparación de cola de impresión.
- Reparación de Microsoft Store / Apps.
- Limpieza de temporales.
- Limpieza de logs, backups y paquetes de soporte antiguos generados por la herramienta.
- Generación de paquete ZIP de soporte técnico.
- Reinicio controlado desde el menú.

---

## Requisitos

- Windows 10 o Windows 11.
- PowerShell 5.1 o superior.
- Ejecutar como **Administrador**.
- Recomendado: tener restauración del sistema activada.

El script incluye:

```powershell
#requires -version 5.1
```

Por eso no se ejecutará en versiones antiguas de PowerShell.

---

## Cómo usarlo

### Opción rápida

1. Descarga el repositorio o el ZIP.
2. Descomprime la carpeta.
3. Clic derecho sobre `Ejecutar-Reparador.bat`.
4. Pulsa **Ejecutar como administrador**.
5. Usa el menú.

### Ejecutarlo directamente desde PowerShell

Abre PowerShell como Administrador y ejecuta:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\Reparador-Windows-Pro.ps1
```

---

## Menú principal

```text
1 - Comprobadores / diagnóstico
2 - Seguridad previa / backups
3 - Reparadores de Windows
4 - Herramientas de red
5 - Limpieza y mantenimiento
6 - Servicios y optimización
7 - Avanzado / permisos / acciones delicadas
8 - Generar paquete para soporte técnico
9 - Reiniciar equipo
0 - Salir
```

---

## 1 - Comprobadores / diagnóstico

### Diagnóstico general del sistema

Genera un informe `.txt` con:

- Versión de Windows.
- Arquitectura.
- Último arranque.
- Espacio libre en disco.
- Reinicio pendiente.
- Servicios críticos.
- Estado de Defender.
- Adaptadores de red.
- Errores críticos recientes del visor de eventos.
- Estado profundo de Windows Update.
- Recomendaciones automáticas.

No modifica el sistema.

### Diagnóstico profundo Windows Update

Comprueba servicios como:

- `wuauserv`
- `BITS`
- `UsoSvc`
- `cryptsvc`
- `WaaSMedicSvc`
- `DoSvc`

Valida:

- Estado.
- Tipo de inicio.
- `ImagePath`.
- `ServiceDll`.
- Existencia real de ejecutables y DLL.

Útil para errores como:

```text
El sistema no puede encontrar el archivo especificado.
ServiceDll vacío.
Windows Update no inicia.
BITS no inicia.
UsoSvc no inicia.
```

### Servicios `_bkp` / `_backup`

Detecta servicios de copia creados accidentalmente como servicios reales, por ejemplo:

```text
wuauserv_bkp
bits_bkp
dosvc_bkp
```

No los borra desde el comprobador; solo informa.

### Servicios huérfanos

Busca servicios cuyo ejecutable configurado ya no existe. Suelen ser restos de programas desinstalados a medias.

Ejemplos habituales:

- actualizadores antiguos,
- utilidades de fabricantes,
- programas de móviles,
- software desinstalado incompletamente.

---

## 2 - Seguridad previa / backups

### Crear punto de restauración

Crea un punto de restauración antes de hacer reparaciones.

Recomendado antes de usar:

- reparaciones avanzadas,
- cambios de servicios,
- reparación de Windows Update,
- limpieza de políticas,
- reset de red.

### Backup de registro y servicios

Exporta claves importantes del registro y guarda estado de servicios en CSV.

Guarda los datos en:

```text
C:\ProgramData\ReparadorWindowsPro\Backups
```

No modifica el sistema.

### Backup solo de servicios

Guarda un CSV con los servicios actuales, su estado y tipo de inicio.

---

## 3 - Reparadores de Windows

### Reparación básica segura recomendada

Ejecuta una reparación general razonablemente segura:

- `DISM /Online /Cleanup-Image /RestoreHealth`
- `sfc /scannow`
- limpieza DNS,
- reset proxy WinHTTP,
- reparación MSI básica,
- reparación WMI,
- reconstrucción de contadores de rendimiento.

Reinicio recomendado.

### Reparar archivos del sistema

Ejecuta:

```cmd
DISM /Online /Cleanup-Image /RestoreHealth
sfc /scannow
```

Sirve para reparar archivos protegidos de Windows.

### Reparar Windows Update

Realiza un reset controlado de Windows Update:

- detiene servicios relacionados,
- renombra `SoftwareDistribution`,
- renombra `catroot2`,
- reactiva servicios,
- ejecuta comprobaciones.

Reinicio recomendado.

### Reparación avanzada servicios Windows Update

Restaura claves críticas de servicios de Windows Update cuando faltan valores como `ServiceDll`.

Puede reparar problemas en:

- Windows Update,
- BITS,
- UsoSvc,
- DoSvc,
- cryptsvc.

Hace backup antes de modificar el registro.

Usar solo si el diagnóstico lo recomienda.

### Reparar MSI / Windows Installer

Repara Windows Installer con:

- `msiexec /unregister`
- `msiexec /regserver`
- registro de `msi.dll`
- corrección de inicio de `msiserver`

### Reparar WMI

Ejecuta reparación/salvage del repositorio WMI.

WMI es usado por firewall, antivirus, inventario, herramientas de gestión y muchas aplicaciones.

### Reparar VSS

Revisa y repara servicios relacionados con instantáneas de volumen.

Útil para:

- puntos de restauración,
- backups,
- imágenes del sistema.

### Reparar cola de impresión

Detiene el servicio Spooler, limpia trabajos atascados y lo vuelve a iniciar.

Advertencia: se eliminan trabajos pendientes de impresión.

### Reparar asociaciones de archivos

Restaura asociaciones básicas como:

- `.exe`
- `.bat`
- `.cmd`
- `.com`
- `.lnk`
- `.reg`
- `.scr`
- carpetas/directorios/unidades

Útil después de infecciones o asociaciones rotas.

### Reparar iconos y miniaturas

Elimina cachés corruptas de iconos y miniaturas para que Windows las reconstruya.

### Restaurar archivo hosts

Hace backup del archivo `hosts` actual y crea uno por defecto.

Advertencia: si el usuario usa `hosts` para bloqueos o redirecciones manuales, deberá restaurarlas desde el backup.

### Firewall + Defender + UAC

Restaura configuraciones básicas de:

- Firewall de Windows,
- Defender,
- UAC.

Puede modificar configuraciones personalizadas.

### Eliminar políticas comunes de infecciones

Elimina políticas típicas usadas por malware para bloquear herramientas del sistema.

No usar en entornos corporativos con políticas reales sin revisar antes.

### Reparar Microsoft Store / Apps

Re-registra Microsoft Store y aplicaciones modernas.

Puede mostrar errores no críticos si alguna app no está instalada.

---

## 4 - Herramientas de red

Incluye herramientas para:

- ver adaptadores e IP,
- ejecutar `ipconfig /all`,
- habilitar DHCP,
- liberar IP,
- renovar IP,
- limpiar caché DNS,
- hacer reseteo rápido de red,
- restablecer Winsock y TCP/IP,
- probar conectividad con gateway, DNS externos y resolución DNS.

Advertencia: no usar opciones de DHCP, release/renew o reset TCP/IP en equipos remotos o con IP fija sin acceso físico.

---

## 5 - Limpieza y mantenimiento

### Limpiar temporales

Limpia:

- `%TEMP%`
- `C:\Windows\Temp`
- temporales del usuario.

### Reparar/vaciar papelera

Repara permisos y vacía la papelera.

Advertencia: se borra el contenido de la papelera.

### Datos del reparador

Permite ver y limpiar datos creados por la propia herramienta:

```text
C:\ProgramData\ReparadorWindowsPro\Logs
C:\ProgramData\ReparadorWindowsPro\Backups
C:\ProgramData\ReparadorWindowsPro\Soporte
```

Opciones:

- ver espacio usado,
- limpiar logs antiguos,
- limpiar backups antiguos,
- limpiar paquetes de soporte antiguos,
- limpieza completa con retención configurable.

---

## 6 - Servicios y optimización

### Ver servicios incluidos en optimización

Muestra servicios candidatos a optimizar y su nivel de riesgo.

### Optimizar servicios Windows 10/11

Cambia algunos servicios a manual o deshabilitado según perfil definido.

Advertencia: puede afectar a:

- búsqueda de Windows,
- escritorio remoto,
- biometría,
- teclado táctil,
- Xbox,
- hotspot,
- smartcard,
- funciones de red.

No aplicar en empresas sin revisar.

### Restaurar servicios desde backup

Permite restaurar servicios desde CSV creado previamente por la herramienta.

### Restaurar servicios críticos habituales

Restaura servicios base como:

- Firewall,
- BFE,
- EventLog,
- Schedule,
- Winmgmt,
- cryptsvc,
- Spooler.

---

## 7 - Avanzado / permisos / acciones delicadas

Opciones de alto impacto:

- reset de permisos de una ruta con `icacls`,
- limpiar servicios `_bkp`,
- deshabilitar servicios huérfanos,
- eliminar políticas de infecciones,
- reparación avanzada de Windows Update.

Usar con cuidado y siempre con backup previo.

---

## 8 - Generar paquete para soporte

Crea un ZIP con:

- diagnóstico,
- logs,
- información de red,
- estado de servicios,
- estado de Windows Update,
- eventos críticos recientes,
- CSV de servicios huérfanos.

Por defecto no incluye backups completos del registro.

Se guarda en:

```text
C:\ProgramData\ReparadorWindowsPro\Soporte
```

---

## 9 - Reiniciar equipo

Permite reiniciar Windows desde el menú.

Además, cuando una función requiere o recomienda reinicio, el script pregunta si quieres reiniciar ahora o hacerlo manualmente más tarde.

---

## Ubicación de archivos generados

```text
C:\ProgramData\ReparadorWindowsPro
├── Logs
├── Backups
└── Soporte
```

---

## Seguridad y buenas prácticas

Antes de reparaciones fuertes:

1. Ejecuta diagnóstico.
2. Crea punto de restauración.
3. Crea backup de registro y servicios.
4. Lee la ayuda que aparece antes de cada función.
5. No ejecutes opciones avanzadas si no entiendes lo que hacen.

Evita usar en remoto:

- reset TCP/IP,
- release/renew,
- activar DHCP,
- optimización de servicios,
- reset de permisos,
- reparación avanzada sin backup.

---

## Licencia

Este proyecto se publica bajo licencia **MIT**.

Puedes:

- usarlo gratis,
- copiarlo,
- modificarlo,
- mejorarlo,
- compartirlo,
- adaptarlo a tu trabajo.

No hay garantía. Úsalo bajo tu responsabilidad.

---

## Contribuir

Se aceptan mejoras, correcciones y propuestas:

- nuevas reparaciones,
- mejores diagnósticos,
- traducciones,
- limpieza de código,
- documentación,
- pruebas en distintas versiones de Windows.

Puedes abrir un issue o enviar un pull request.

---

## Aviso legal

Esta herramienta modifica configuraciones del sistema cuando se ejecutan determinadas opciones. El autor no se hace responsable de daños, pérdida de datos, cambios de configuración, interrupciones de servicio o cualquier otro problema derivado de su uso.

Revisa siempre las opciones antes de ejecutarlas.
