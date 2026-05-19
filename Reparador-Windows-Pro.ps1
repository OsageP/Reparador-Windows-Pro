# Exige PowerShell 5.1 o superior. Windows 10/11 normalmente lo incluyen.
#requires -version 5.1
<#
.SYNOPSIS
    Reparador Windows Pro - menu de reparacion para Windows 10/11.
.DESCRIPTION
    Script pensado para tecnicos. Incluye diagnostico, logs, backups, punto de restauracion,
    reparaciones seguras y opciones avanzadas con confirmacion.

    Ejecutar siempre como Administrador.

.NOTES
    Autor: OsageP
    Version: 1.0.0
#>

# Activa comprobaciones estrictas para detectar variables mal escritas o no inicializadas.
Set-StrictMode -Version 2.0

# Permite continuar aunque un comando no crítico falle. Los errores se registran en el log.
$ErrorActionPreference = 'Continue'

# ==============================================================================
# CONFIGURACION GENERAL
# ==============================================================================
$Script:AppName = 'Reparador Windows Pro'
$Script:Version = '1.0.0'
$Script:Root = Join-Path $env:ProgramData 'ReparadorWindowsPro'
$Script:LogDir = Join-Path $Script:Root 'Logs'
$Script:BackupDir = Join-Path $Script:Root 'Backups'
$Script:SupportDir = Join-Path $Script:Root 'Soporte'
$Script:RunStamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$Script:LogFile = Join-Path $Script:LogDir "repair_$Script:RunStamp.log"
$Script:TranscriptStarted = $false

# ==============================================================================
# UTILIDADES BASE
# ==============================================================================
function Initialize-Environment {
    foreach ($dir in @($Script:Root, $Script:LogDir, $Script:BackupDir, $Script:SupportDir)) {
        if (-not (Test-Path $dir)) { New-Item -Path $dir -ItemType Directory -Force | Out-Null }
    }

    # No usamos Start-Transcript porque deja el archivo de log bloqueado.
    # En versiones anteriores esto provocaba errores al ejecutar reg.exe/Tee-Object
    # y además guardaba el menú completo repetido en el log.
    $header = @(
        '============================================================',
        "$($Script:AppName) v$($Script:Version)  -= by OsageP =-",
        "Inicio: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        "Equipo: $env:COMPUTERNAME",
        "Usuario: $env:USERNAME",
        "PowerShell: $($PSVersionTable.PSVersion)",
        '============================================================',
        ''
    )
    Set-Content -Path $Script:LogFile -Value $header -Encoding UTF8 -Force
}

function Stop-RepairTranscript {
    # Compatibilidad interna: ya no se usa Start-Transcript.
}

function Write-Log {
    param([Parameter(Mandatory=$true)][string]$Message)
    try {
        Add-Content -Path $Script:LogFile -Value $Message -Encoding UTF8 -ErrorAction Stop
    } catch {
        Write-Host "  [AVISO] No se pudo escribir en el log: $($_.Exception.Message)" -ForegroundColor Yellow
    }
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-Admin {
    if (-not (Test-IsAdmin)) {
        Write-Host ''
        Write-Host '  [ERROR] Debes ejecutar este script como Administrador.' -ForegroundColor Red
        Write-Host '  Clic derecho sobre Ejecutar-Reparador.bat > Ejecutar como administrador.' -ForegroundColor Yellow
        Write-Host ''
        Pause
        exit 1
    }
}

function Write-Header {
    Clear-Host
    Write-Host ''
    Write-Host '  +=====================================================================+' -ForegroundColor Cyan
    Write-Host "  |                 $($Script:AppName)  v$($Script:Version)                         |" -ForegroundColor Cyan
    Write-Host '  |                          -= by OsageP =-                            |' -ForegroundColor Cyan
    Write-Host '  |              Reparacion y diagnostico Windows 10/11                 |' -ForegroundColor Cyan
    Write-Host '  +=====================================================================+' -ForegroundColor Cyan
    Write-Host ''
}

function Write-Status {
    param(
        [Parameter(Mandatory=$true)][string]$Message,
        [ValidateSet('INFO','OK','WARN','ERROR','SKIP','HEAD')][string]$Type = 'INFO'
    )
    $ts = Get-Date -Format 'HH:mm:ss'
    $line = "[$ts] [$Type] $Message"

    switch ($Type) {
        'OK'    { Write-Host "  [$ts] [OK] $Message" -ForegroundColor Green }
        'WARN'  { Write-Host "  [$ts] [!!] $Message" -ForegroundColor Yellow }
        'ERROR' { Write-Host "  [$ts] [XX] $Message" -ForegroundColor Red }
        'SKIP'  { Write-Host "  [$ts] [--] $Message" -ForegroundColor DarkGray }
        'HEAD'  { Write-Host ''; Write-Host "  >>> $Message" -ForegroundColor Cyan; $line = "`r`n>>> $Message" }
        default { Write-Host "  [$ts] [ii] $Message" -ForegroundColor White }
    }

    Write-Log $line
}

function Pause-Menu {
    Write-Host ''
    Write-Host '  Pulsa cualquier tecla para volver al menu...' -ForegroundColor DarkGray
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
}

function Confirm-Action {
    param(
        [string]$Message = 'Confirmas la operacion?',
        [switch]$Strong
    )
    Write-Host ''
    Write-Host "  [AVISO] $Message" -ForegroundColor Yellow
    if ($Strong) {
        Write-Host "  Escribe REPARAR para continuar: " -ForegroundColor Yellow -NoNewline
        $answer = Read-Host
        return ($answer -eq 'REPARAR')
    }
    Write-Host '  Confirmas? [S/N]: ' -ForegroundColor Yellow -NoNewline
    $answer = Read-Host
    return ($answer -match '^[sSyY]$')
}


function Get-ActionHelp {
    param([Parameter(Mandatory=$true)][string]$Key)

    switch ($Key) {
        'check.diagnostic' { return [PSCustomObject]@{Title='Diagnostico general del sistema'; Risk='Bajo'; Modifies='No modifica el sistema'; Reboot='No requiere reinicio'; Does=@('Genera un informe TXT con version de Windows, disco, reinicios pendientes, servicios criticos, Defender, red y eventos recientes.','Sirve para saber el estado real del equipo antes y despues de reparar.'); Notes=@('Recomendado antes de cualquier reparacion.')} }
        'check.wu.deep' { return [PSCustomObject]@{Title='Diagnostico profundo de Windows Update / BITS / UsoSvc'; Risk='Bajo'; Modifies='Exporta copias de registro de los servicios revisados'; Reboot='No requiere reinicio'; Does=@('Comprueba ImagePath, ServiceDll y existencia real de DLL/EXE de wuauserv, BITS, UsoSvc, cryptsvc, WaaSMedicSvc y DoSvc.','Detecta errores tipo ServiceDll vacio o archivo no encontrado.'); Notes=@('Util antes de reparar Windows Update.')} }
        'check.disk.light' { return [PSCustomObject]@{Title='Comprobacion ligera de disco'; Risk='Bajo'; Modifies='No repara sectores ni fuerza desmontaje'; Reboot='Normalmente no'; Does=@('Ejecuta comprobaciones ligeras como chkdsk /scan y estado basico del disco.','Busca errores evidentes sin lanzar chkdsk /r ni operaciones largas.'); Notes=@('Si hay errores graves, conviene copia de seguridad antes de reparaciones fuertes.')} }
        'check.network' { return [PSCustomObject]@{Title='Diagnostico de conectividad'; Risk='Bajo'; Modifies='No modifica red'; Reboot='No'; Does=@('Prueba puerta de enlace, DNS publicos y resolucion de nombres.','Ayuda a separar fallo de red local, internet o DNS.'); Notes=@('Seguro para equipos de empresa.')} }
        'check.net.adapters' { return [PSCustomObject]@{Title='Consultar adaptadores e IP resumida'; Risk='Bajo'; Modifies='No modifica red'; Reboot='No'; Does=@('Muestra adaptadores de red, estado, velocidad e IP principal.','Permite ver si hay IP fija, adaptadores virtuales, VPN o desconexiones.'); Notes=@('Solo lectura.')} }
        'check.net.full' { return [PSCustomObject]@{Title='Informacion completa de red'; Risk='Bajo'; Modifies='No modifica red'; Reboot='No'; Does=@('Ejecuta ipconfig /all y lo guarda en el log.','Muestra IP, mascara, gateway, DNS, DHCP, NetBIOS y adaptadores virtuales.'); Notes=@('Puede mostrar datos de red internos en el log.')} }
        'check.backup.stubs' { return [PSCustomObject]@{Title='Comprobar servicios _bkp / backup'; Risk='Bajo'; Modifies='No modifica servicios'; Reboot='No'; Does=@('Busca servicios creados por error con sufijo _bkp o _backup.','Estos servicios pueden generar errores 7000 al arrancar Windows.'); Notes=@('Solo comprobacion; la limpieza esta en Avanzado.')} }
        'check.orphans' { return [PSCustomObject]@{Title='Comprobar servicios huerfanos'; Risk='Bajo'; Modifies='No modifica servicios'; Reboot='No'; Does=@('Busca servicios cuyo ejecutable ya no existe.','Sirve para localizar restos de programas desinstalados o rutas rotas.'); Notes=@('Si ya estan Disabled, normalmente no son criticos.')} }

        'safety.restore' { return [PSCustomObject]@{Title='Crear punto de restauracion'; Risk='Bajo'; Modifies='Crea un punto de restauracion del sistema'; Reboot='No'; Does=@('Crea un punto de restauracion antes de hacer cambios.','Permite volver atras si una reparacion provoca efectos no deseados.'); Notes=@('Muy recomendable antes de reparaciones avanzadas.')} }
        'safety.backup.registry' { return [PSCustomObject]@{Title='Backup de registro y servicios'; Risk='Bajo'; Modifies='Crea archivos .reg y CSV de servicios'; Reboot='No'; Does=@('Exporta claves importantes de registro y estado de servicios.','Guarda copias en C:\ProgramData\ReparadorWindowsPro\Backups.'); Notes=@('No cambia configuraciones, solo crea copias.')} }
        'safety.backup.services' { return [PSCustomObject]@{Title='Backup solo de servicios'; Risk='Bajo'; Modifies='Crea CSV de servicios'; Reboot='No'; Does=@('Guarda nombre, estado, modo de inicio y ruta de todos los servicios.','Sirve para comparar o restaurar cambios manualmente.'); Notes=@('No modifica servicios.')} }
        'safety.backup.wu' { return [PSCustomObject]@{Title='Backup claves Windows Update'; Risk='Bajo'; Modifies='Exporta claves .reg'; Reboot='No'; Does=@('Exporta claves de wuauserv, BITS, UsoSvc, cryptsvc, WaaSMedicSvc, DoSvc y WindowsUpdate.','Se usa antes de reparar definiciones de servicios.'); Notes=@('No cambia el sistema.')} }
        'support.package' { return [PSCustomObject]@{Title='Generar paquete para soporte'; Risk='Bajo'; Modifies='Crea un ZIP de diagnostico'; Reboot='No'; Does=@('Genera un ZIP con diagnostico, red, servicios, Windows Update, eventos y logs recientes.','Pensado para enviar o revisar el estado del equipo.'); Notes=@('No incluye por defecto backups completos del registro.')} }

        'repair.basic' { return [PSCustomObject]@{Title='Reparacion basica segura recomendada'; Risk='Medio'; Modifies='Ejecuta reparaciones de sistema y red seguras'; Reboot='Recomendado'; Does=@('Ejecuta DISM RestoreHealth y SFC /scannow.','Limpia DNS/proxy, revisa MSI, WMI, contadores y otros componentes basicos.'); Notes=@('Es la primera reparacion general recomendable tras hacer backup.')} }
        'repair.systemfiles' { return [PSCustomObject]@{Title='Reparar archivos del sistema'; Risk='Bajo/Medio'; Modifies='Puede reparar archivos protegidos de Windows'; Reboot='Recomendado si repara algo'; Does=@('Ejecuta DISM /Online /Cleanup-Image /RestoreHealth.','Ejecuta SFC /scannow para reparar archivos protegidos.'); Notes=@('Puede tardar bastante.')} }
        'repair.wu' { return [PSCustomObject]@{Title='Reparar Windows Update'; Risk='Medio'; Modifies='Reinicia servicios y carpetas de Windows Update'; Reboot='Recomendado'; Does=@('Detiene servicios de actualizacion, renombra SoftwareDistribution/Catroot2 y vuelve a iniciar componentes.','Ayuda cuando las actualizaciones fallan o se quedan bloqueadas.'); Notes=@('No es lo mismo que la reparacion avanzada de ServiceDll.')} }
        'repair.wu.advanced' { return [PSCustomObject]@{Title='Reparacion avanzada servicios Windows Update'; Risk='Alto controlado'; Modifies='Toca claves de registro de servicios Windows Update'; Reboot='Necesario/recomendado'; Does=@('Restaura ImagePath, ServiceDll y ServiceMain de wuauserv, BITS, UsoSvc, cryptsvc y DoSvc.','Pensado para errores como ServiceDll vacio o archivo especificado no encontrado.'); Notes=@('Hace backup antes. Usar solo si el diagnostico lo recomienda.')} }
        'repair.msi' { return [PSCustomObject]@{Title='Reparar MSI / Windows Installer'; Risk='Medio'; Modifies='Reconfigura msiserver y registra componentes MSI'; Reboot='Recomendado si habia fallos'; Does=@('Intenta reparar Windows Installer con msiexec /unregister y /regserver.','Registra msi.dll si existe.'); Notes=@('Util cuando instaladores MSI fallan.')} }
        'repair.wmi' { return [PSCustomObject]@{Title='Reparar WMI'; Risk='Medio'; Modifies='Revisa/salvage del repositorio WMI'; Reboot='Recomendado si repara'; Does=@('Ejecuta comandos de recuperacion del repositorio WMI.','Puede solucionar fallos de servicios y software que consultan WMI.'); Notes=@('WMI es usado por firewall, inventario, antivirus y herramientas de gestion.')} }
        'repair.perfcounters' { return [PSCustomObject]@{Title='Reparar contadores de rendimiento'; Risk='Bajo'; Modifies='Reconstruye contadores de rendimiento'; Reboot='No normalmente'; Does=@('Ejecuta lodctr /R.','Repara contadores que usan monitorizacion, rendimiento y algunas apps.'); Notes=@('Operación normalmente segura.')} }
        'repair.vss' { return [PSCustomObject]@{Title='Reparar VSS / instantaneas'; Risk='Medio'; Modifies='Revisa servicios relacionados con instantaneas'; Reboot='Recomendado'; Does=@('Intenta recuperar Volume Shadow Copy Service.','Ayuda con copias de seguridad, puntos de restauracion e imagenes.'); Notes=@('No sustituye a una copia de seguridad externa.')} }
        'repair.spooler' { return [PSCustomObject]@{Title='Reparar cola de impresion'; Risk='Medio'; Modifies='Borra trabajos pendientes de impresion'; Reboot='No normalmente'; Does=@('Detiene Spooler, limpia trabajos atascados y vuelve a iniciar la cola.','Soluciona impresoras bloqueadas por trabajos corruptos.'); Notes=@('Se pierden trabajos pendientes en cola.')} }
        'repair.assoc' { return [PSCustomObject]@{Title='Reparar asociaciones de archivos'; Risk='Medio/Alto'; Modifies='Toca asociaciones de .exe, .bat, .cmd, .lnk, etc.'; Reboot='Recomendado'; Does=@('Restablece asociaciones basicas mediante comandos estandar y limpieza de UserChoice.','Util tras malware o asociaciones dañadas.'); Notes=@('Puede cambiar asociaciones personalizadas.')} }
        'repair.icons' { return [PSCustomObject]@{Title='Reparar iconos y miniaturas'; Risk='Bajo'; Modifies='Borra caches de iconos/miniaturas'; Reboot='Cerrar sesion o reiniciar recomendado'; Does=@('Elimina caches corruptas para que Windows las reconstruya.','Soluciona iconos blancos o miniaturas rotas.'); Notes=@('Puede requerir reiniciar Explorer o Windows.')} }
        'repair.hosts' { return [PSCustomObject]@{Title='Restaurar archivo hosts'; Risk='Medio'; Modifies='Reemplaza hosts por defecto y hace backup'; Reboot='No'; Does=@('Copia el hosts actual y restaura uno limpio por defecto.','Elimina bloqueos/redirecciones añadidas por malware.'); Notes=@('Si el usuario usa hosts para bloqueos personalizados, se perderan del archivo activo.')} }
        'repair.security' { return [PSCustomObject]@{Title='Firewall + Defender + UAC'; Risk='Medio'; Modifies='Restaura configuraciones de seguridad basicas'; Reboot='Recomendado'; Does=@('Revisa/activa servicios criticos como firewall y Defender.','Restaura valores comunes de UAC.'); Notes=@('Puede cambiar configuraciones personalizadas de seguridad.')} }
        'repair.policies' { return [PSCustomObject]@{Title='Eliminar politicas comunes de infecciones'; Risk='Alto controlado'; Modifies='Elimina claves de politicas usadas por malware'; Reboot='Recomendado'; Does=@('Quita restricciones habituales como bloqueo de herramientas del sistema o politicas maliciosas.','Pensado para equipos limpiados de malware.'); Notes=@('No usar si hay politicas corporativas reales.')} }
        'repair.store' { return [PSCustomObject]@{Title='Reparar Microsoft Store / Apps'; Risk='Medio'; Modifies='Re-registra apps del sistema'; Reboot='Recomendado'; Does=@('Re-registra Microsoft Store y apps modernas.','Puede solucionar Store que no abre o apps UWP dañadas.'); Notes=@('Puede tardar y mostrar errores no criticos en apps no instaladas.')} }

        'net.dhcp' { return [PSCustomObject]@{Title='Habilitar DHCP en un adaptador'; Risk='Alto en redes con IP fija'; Modifies='Cambia configuracion IP del adaptador elegido'; Reboot='No normalmente'; Does=@('Pone el adaptador seleccionado en DHCP.','Puede quitar IP fija, DNS o gateway manuales.'); Notes=@('No usar sin comprobar si el equipo depende de IP fija.')} }
        'net.release' { return [PSCustomObject]@{Title='Liberar IP'; Risk='Medio'; Modifies='Libera concesion DHCP'; Reboot='No'; Does=@('Ejecuta ipconfig /release.','El equipo puede quedarse temporalmente sin IP hasta renovar.'); Notes=@('No usar en remoto salvo que haya acceso alternativo.')} }
        'net.renew' { return [PSCustomObject]@{Title='Renovar IP'; Risk='Bajo/Medio'; Modifies='Renueva concesion DHCP'; Reboot='No'; Does=@('Ejecuta ipconfig /renew.','Solicita nueva IP al servidor DHCP.'); Notes=@('Solo tiene sentido si DHCP esta habilitado.')} }
        'net.flushdns' { return [PSCustomObject]@{Title='Limpiar cache DNS'; Risk='Bajo'; Modifies='Vacía cache DNS local'; Reboot='No'; Does=@('Ejecuta ipconfig /flushdns.','Soluciona resoluciones DNS antiguas o corruptas.'); Notes=@('Seguro en la mayoria de casos.')} }
        'net.quick' { return [PSCustomObject]@{Title='Reseteo rapido de red'; Risk='Alto en IP fija/VPN'; Modifies='DHCP + release + renew + flushdns'; Reboot='No normalmente'; Does=@('Activa DHCP en adaptador elegido, libera/renueva IP y limpia DNS.','Replica una reparacion rapida tipo BAT de renovacion de IP.'); Notes=@('No usar si el equipo usa IP fija, VPN critica o conexion remota.')} }
        'net.deep' { return [PSCustomObject]@{Title='Restablecer Winsock y TCP/IP profundo'; Risk='Medio/Alto'; Modifies='Resetea pila TCP/IP y Winsock'; Reboot='Necesario/recomendado'; Does=@('Ejecuta netsh winsock reset y resets de TCP/IP.','Soluciona pila de red dañada, proxys/capas LSP rotas.'); Notes=@('Puede afectar VPN, adaptadores virtuales y software de red.')} }
        'net.repair' { return [PSCustomObject]@{Title='Reparacion completa de red'; Risk='Medio/Alto'; Modifies='Resetea DNS, Winsock, TCP/IP y componentes de red'; Reboot='Recomendado'; Does=@('Ejecuta la reparacion de red completa del reparador.','Incluye flush DNS y resets netsh.'); Notes=@('Evitar en remoto si no hay acceso fisico.')} }

        'cleanup.temp' { return [PSCustomObject]@{Title='Limpiar temporales'; Risk='Bajo'; Modifies='Borra archivos temporales de usuario y Windows'; Reboot='No'; Does=@('Elimina contenido de Temp del usuario y C:\Windows\Temp.','Libera espacio y elimina restos temporales.'); Notes=@('No borra documentos del usuario.')} }
        'cleanup.recycle' { return [PSCustomObject]@{Title='Vaciar/reparar papelera'; Risk='Alto'; Modifies='Borra contenido de la papelera'; Reboot='No normalmente'; Does=@('Corrige permisos y elimina contenido de papelera.','Puede solucionar papelera corrupta o elementos que no se borran.'); Notes=@('El contenido de la papelera se pierde.')} }

        'services.optimize.list' { return [PSCustomObject]@{Title='Ver servicios incluidos en optimizacion'; Risk='Bajo'; Modifies='No modifica servicios'; Reboot='No'; Does=@('Muestra servicios candidatos a optimizar y su riesgo.','Permite revisar antes de aplicar cambios.'); Notes=@('Recomendado antes de optimizar.')} }
        'services.optimize' { return [PSCustomObject]@{Title='Optimizar servicios Windows 10/11'; Risk='Alto'; Modifies='Cambia inicio de servicios'; Reboot='Recomendado'; Does=@('Deshabilita o pone en manual servicios prescindibles segun perfil definido.','Puede mejorar ruido/recursos en equipos concretos.'); Notes=@('No usar en empresas sin revisar: puede afectar busqueda, RDP, biometria, Xbox, hotspot, smartcard, etc.')} }
        'services.restore.backup' { return [PSCustomObject]@{Title='Restaurar servicios desde backup'; Risk='Medio/Alto'; Modifies='Cambia modos de inicio desde CSV'; Reboot='Recomendado'; Does=@('Permite volver al estado de servicios guardado anteriormente.','Busca backups CSV creados por el reparador.'); Notes=@('Usar el backup correcto del mismo equipo.')} }
        'services.restore.critical' { return [PSCustomObject]@{Title='Restaurar servicios criticos habituales'; Risk='Medio'; Modifies='Activa servicios base necesarios'; Reboot='Recomendado'; Does=@('Restaura servicios esenciales como firewall, BFE, EventLog, Schedule, Winmgmt, etc.','Util tras optimizaciones agresivas o malware.'); Notes=@('Puede reactivar servicios que el usuario habia deshabilitado manualmente.')} }

        'advanced.permissions' { return [PSCustomObject]@{Title='Reset permisos de una ruta con icacls'; Risk='Alto'; Modifies='Cambia permisos NTFS de la ruta elegida'; Reboot='No normalmente'; Does=@('Aplica permisos de administradores/sistema/usuarios a una ruta concreta.','Sirve para carpetas bloqueadas o permisos rotos.'); Notes=@('No usar sobre todo C:\ salvo caso extremo.')} }
        'advanced.cleanbkp' { return [PSCustomObject]@{Title='Limpiar servicios _bkp / backup'; Risk='Alto controlado'; Modifies='Elimina servicios *_bkp o *_backup'; Reboot='Recomendado'; Does=@('Borra servicios de copia creados por error.','Evita errores del visor de eventos por servicios no validos.'); Notes=@('Hace backup de servicios antes.')} }
        'advanced.disable.orphans' { return [PSCustomObject]@{Title='Deshabilitar servicios huerfanos'; Risk='Medio'; Modifies='Deshabilita servicios con ruta inexistente'; Reboot='Recomendado'; Does=@('Deshabilita servicios cuyo ejecutable no existe.','No los borra, solo evita que intenten arrancar.'); Notes=@('Si el programa se reinstala, puede requerir reactivar o reinstalar.')} }

        'cleanup.repairdata.view' { return [PSCustomObject]@{Title='Ver espacio usado por logs, backups y soporte'; Risk='Bajo'; Modifies='No modifica archivos'; Reboot='No'; Does=@('Muestra tamano aproximado y numero de elementos en Logs, Backups y Soporte.','Ayuda a decidir si conviene limpiar datos antiguos del reparador.'); Notes=@('Solo lectura.')} }
        'cleanup.logs.old' { return [PSCustomObject]@{Title='Limpiar logs antiguos del reparador'; Risk='Bajo'; Modifies='Borra logs antiguos segun dias indicados'; Reboot='No'; Does=@('Elimina ficheros .log y diagnosticos antiguos de la carpeta Logs.','Conserva siempre el log actual de la ejecucion.'); Notes=@('Por defecto se sugieren 30 dias.')} }
        'cleanup.backups.old' { return [PSCustomObject]@{Title='Limpiar backups antiguos del reparador'; Risk='Medio'; Modifies='Borra carpetas/archivos antiguos de Backups'; Reboot='No'; Does=@('Elimina backups antiguos generados por el reparador segun dias indicados.','Sirve para liberar espacio cuando ya no se necesitan copias antiguas.'); Notes=@('No borrar backups recientes si acabas de reparar un equipo. Por defecto se sugieren 60 dias.')} }
        'cleanup.support.old' { return [PSCustomObject]@{Title='Limpiar paquetes de soporte antiguos'; Risk='Bajo/Medio'; Modifies='Borra ZIPs y carpetas antiguas de Soporte'; Reboot='No'; Does=@('Elimina paquetes de soporte antiguos creados por la herramienta.','No toca backups de registro ni logs salvo que elijas otras opciones.'); Notes=@('Por defecto se sugieren 30 dias.')} }
        'cleanup.repairdata.all' { return [PSCustomObject]@{Title='Limpieza de datos antiguos del reparador'; Risk='Medio'; Modifies='Borra logs, backups y paquetes de soporte antiguos segun retencion'; Reboot='No'; Does=@('Ejecuta una limpieza ordenada de datos antiguos del reparador.','Pide dias de conservacion para logs, backups y soporte.'); Notes=@('No borra datos recientes por defecto.')} }
        'system.restart' { return [PSCustomObject]@{Title='Reiniciar Windows ahora'; Risk='Medio'; Modifies='Cierra la sesion y reinicia el equipo'; Reboot='Accion de reinicio'; Does=@('Reinicia Windows de forma controlada desde la herramienta.','Util tras reparaciones que requieren reinicio.'); Notes=@('Guarda documentos abiertos antes de continuar.')} }
        default { return [PSCustomObject]@{Title='Accion seleccionada'; Risk='Variable'; Modifies='Depende de la opcion'; Reboot='Segun el caso'; Does=@('Se ejecutara la funcion seleccionada.'); Notes=@('Revisa el resultado en pantalla y en el log.')} }
    }
}

function Show-ActionHelp {
    param([Parameter(Mandatory=$true)][string]$Key)
    $h = Get-ActionHelp -Key $Key
    Write-Header
    Write-Host "  AYUDA: $($h.Title)" -ForegroundColor Cyan
    Write-Host ''
    Write-Host '  Que va a hacer:' -ForegroundColor White
    foreach ($line in @($h.Does)) { Write-Host "   - $line" -ForegroundColor Gray }
    Write-Host ''
    Write-Host "  Riesgo: $($h.Risk)" -ForegroundColor Yellow
    Write-Host "  Cambios: $($h.Modifies)" -ForegroundColor Yellow
    Write-Host "  Reinicio: $($h.Reboot)" -ForegroundColor Yellow
    if ($h.Notes) {
        Write-Host ''
        Write-Host '  Notas:' -ForegroundColor White
        foreach ($line in @($h.Notes)) { Write-Host "   - $line" -ForegroundColor DarkGray }
    }
    Write-Host ''
    Write-Host '  Pulsa ENTER para continuar o escribe N para cancelar: ' -ForegroundColor Cyan -NoNewline
    $answer = Read-Host
    if ($answer -match '^[nN]$') {
        Write-Status "Operacion cancelada desde ayuda: $($h.Title)" 'SKIP'
        return $false
    }
    Write-Log "Ayuda aceptada: $($h.Title)"
    return $true
}

function Test-HelpRequiresReboot {
    param([Parameter(Mandatory=$true)][string]$HelpKey)
    $h = Get-ActionHelp -Key $HelpKey
    $rebootText = [string]$h.Reboot
    if ([string]::IsNullOrWhiteSpace($rebootText)) { return $false }
    if ($rebootText -match '^(Recomendado|Necesario|Necesario/recomendado)') { return $true }
    return $false
}

function Ask-RebootAfterAction {
    param([Parameter(Mandatory=$true)][string]$HelpKey)
    if (-not (Test-HelpRequiresReboot -HelpKey $HelpKey)) { return }
    $h = Get-ActionHelp -Key $HelpKey
    Write-Host ''
    Write-Host "  [REINICIO RECOMENDADO] $($h.Title) indica: $($h.Reboot)" -ForegroundColor Yellow
    Write-Host '  ¿Quieres reiniciar ahora? [S/N]: ' -ForegroundColor Yellow -NoNewline
    $answer = Read-Host
    if ($answer -match '^[sSyY]$') {
        Write-Status "Reinicio solicitado por el usuario tras: $($h.Title)" 'WARN'
        Restart-Computer -Force
    } else {
        Write-Status "Reinicio pospuesto por el usuario tras: $($h.Title)" 'SKIP'
    }
}

function Restart-ComputerFromMenu {
    Write-Header
    Write-Status 'Reinicio de Windows solicitado desde el menu principal' 'HEAD'
    Write-Host '  Guarda documentos abiertos antes de continuar.' -ForegroundColor Yellow
    if (Confirm-Action '¿Reiniciar Windows ahora?' -Strong) {
        Write-Status 'Reiniciando Windows...' 'WARN'
        Restart-Computer -Force
    } else {
        Write-Status 'Reinicio cancelado por el usuario.' 'SKIP'
        Pause-Menu
    }
}

function Invoke-MenuAction {
    param(
        [Parameter(Mandatory=$true)][string]$HelpKey,
        [Parameter(Mandatory=$true)][scriptblock]$Action
    )
    if (Show-ActionHelp -Key $HelpKey) {
        & $Action
        Ask-RebootAfterAction -HelpKey $HelpKey
    }
}

function Get-NewOperationStamp {
    return (Get-Date -Format 'yyyyMMdd_HHmmss_fff')
}

function New-BackupSetFolder {
    param([string]$Prefix = 'backup')
    $stamp = Get-NewOperationStamp
    $folder = Join-Path $Script:BackupDir "$Prefix`_$stamp"
    New-Item -Path $folder -ItemType Directory -Force | Out-Null
    return $folder
}

function Invoke-Native {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$Description = ''
    )
    if ($Description) { Write-Status $Description 'INFO' }
    $cmdLine = "$FilePath $($Arguments -join ' ')"
    Write-Log "`r`n[$(Get-Date -Format s)] CMD> $cmdLine"
    try {
        $output = & $FilePath @Arguments 2>&1
        $exit = $LASTEXITCODE
        if ($null -eq $exit) { $exit = 0 }

        foreach ($item in @($output)) {
            $text = [string]$item
            if ([string]::IsNullOrWhiteSpace($text)) { continue }
            $clean = ($text -replace "`0", '').TrimEnd()
            if ([string]::IsNullOrWhiteSpace($clean)) { continue }
            Write-Host "  $clean" -ForegroundColor DarkGray
            Write-Log $clean
        }

        if ($exit -eq 0) { Write-Status "Comando finalizado: $FilePath" 'OK' }
        else { Write-Status "Comando finalizado con codigo $($exit): $FilePath" 'WARN' }
        return $exit
    } catch {
        Write-Status "Error ejecutando $FilePath : $($_.Exception.Message)" 'ERROR'
        return 9999
    }
}

function Export-RegistryKey {
    param(
        [Parameter(Mandatory=$true)][string]$Key,
        [Parameter(Mandatory=$true)][string]$Name,
        [string]$DestinationDirectory = $Script:BackupDir,
        [string]$Stamp = $(Get-NewOperationStamp)
    )
    if (-not (Test-Path $DestinationDirectory)) { New-Item -Path $DestinationDirectory -ItemType Directory -Force | Out-Null }
    $safeName = ($Name -replace '[^a-zA-Z0-9_.-]', '_')
    $dest = Join-Path $DestinationDirectory "$safeName`_$Stamp.reg"
    Invoke-Native -FilePath 'reg.exe' -Arguments @('export', $Key, $dest, '/y') -Description "Backup registro: $Key" | Out-Null
    return $dest
}

function Get-StartupTypeFromRegistry {
    param([string]$ServiceName)
    try {
        $path = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
        $start = (Get-ItemProperty -Path $path -Name Start -ErrorAction Stop).Start
        switch ($start) {
            0 { 'Boot' }
            1 { 'System' }
            2 { 'Automatic' }
            3 { 'Manual' }
            4 { 'Disabled' }
            default { "Unknown($start)" }
        }
    } catch { 'Unknown' }
}


function Expand-RegistryEnvString {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    try { return [Environment]::ExpandEnvironmentVariables($Value) }
    catch { return $Value }
}

function Get-ExecutableFromCommandLine {
    param([AllowNull()][string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return '' }
    $expanded = Expand-RegistryEnvString $CommandLine
    if ($expanded -match '^\s*"([^"]+\.exe)"') { return $matches[1] }
    if ($expanded -match '^\s*([^\s]+\.exe)') { return $matches[1] }
    return $expanded
}

function Get-ServiceRegistryInfo {
    param([Parameter(Mandatory=$true)][string]$ServiceName)
    $base = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
    $obj = [ordered]@{
        Name = $ServiceName
        RegistryPath = $base
        Exists = $false
        Start = $null
        Type = $null
        ImagePath = ''
        ObjectName = ''
        ServiceDll = ''
        ServiceMain = ''
    }
    if (Test-Path $base) {
        $obj.Exists = $true
        try {
            $p = Get-ItemProperty -Path $base -ErrorAction Stop
            $obj.Start = $p.Start
            $obj.Type = $p.Type
            $obj.ImagePath = [string]$p.ImagePath
            $obj.ObjectName = [string]$p.ObjectName
        } catch {}
        $paramPath = Join-Path $base 'Parameters'
        if (Test-Path $paramPath) {
            try {
                $pp = Get-ItemProperty -Path $paramPath -ErrorAction Stop
                $obj.ServiceDll = [string]$pp.ServiceDll
                $obj.ServiceMain = [string]$pp.ServiceMain
            } catch {}
        }
    }
    return [PSCustomObject]$obj
}

function Get-WindowsUpdateServiceHealth {
    $serviceNames = 'wuauserv','bits','UsoSvc','cryptsvc','WaaSMedicSvc','DoSvc'
    foreach ($name in $serviceNames) {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        $reg = Get-ServiceRegistryInfo -ServiceName $name
        $imageExe = Get-ExecutableFromCommandLine $reg.ImagePath
        $imageExists = $false
        if (-not [string]::IsNullOrWhiteSpace($imageExe)) { $imageExists = Test-Path $imageExe }
        $dllExpanded = Expand-RegistryEnvString $reg.ServiceDll
        $dllExists = $false
        if (-not [string]::IsNullOrWhiteSpace($dllExpanded)) { $dllExists = Test-Path $dllExpanded }

        $issues = New-Object System.Collections.Generic.List[string]
        if (-not $svc) { $issues.Add('Servicio no instalado') | Out-Null }
        if (-not $reg.Exists) { $issues.Add('Clave de registro no encontrada') | Out-Null }
        if ($reg.Exists -and [string]::IsNullOrWhiteSpace($reg.ImagePath)) { $issues.Add('ImagePath vacio') | Out-Null }
        if (-not [string]::IsNullOrWhiteSpace($reg.ImagePath) -and -not $imageExists) { $issues.Add('Ejecutable ImagePath no encontrado') | Out-Null }
        if ($reg.ImagePath -match 'svchost') {
            if ([string]::IsNullOrWhiteSpace($reg.ServiceDll)) { $issues.Add('ServiceDll vacio') | Out-Null }
            elseif (-not $dllExists) { $issues.Add('ServiceDll no encontrado') | Out-Null }
        }

        [PSCustomObject]@{
            Name = $name
            DisplayName = if ($svc) { $svc.DisplayName } else { '' }
            Status = if ($svc) { [string]$svc.Status } else { 'No instalado' }
            StartupType = Get-StartupTypeFromRegistry $name
            ImagePath = $reg.ImagePath
            ExecutablePath = $imageExe
            ExecutableExists = $imageExists
            ServiceDll = $reg.ServiceDll
            ServiceDllPath = $dllExpanded
            ServiceDllExists = $dllExists
            Issues = ($issues -join '; ')
            HasIssue = ($issues.Count -gt 0)
        }
    }
}

function Show-WindowsUpdateServiceHealth {
    Write-Host ''
    Write-Host '  --- Estado profundo de Windows Update / BITS / UsoSvc ---' -ForegroundColor Cyan
    $health = @(Get-WindowsUpdateServiceHealth)
    foreach ($h in $health) {
        $status = if ($h.HasIssue) { 'AVISO' } else { 'OK' }
        $color = if ($h.HasIssue) { 'Yellow' } else { 'Green' }
        Write-Host ("  {0,-13} {1,-10} {2,-10} {3}" -f $h.Name, $h.Status, $h.StartupType, $status) -ForegroundColor $color
        Write-Host "     ImagePath : $($h.ImagePath)" -ForegroundColor DarkGray
        Write-Host "     EXE       : $($h.ExecutablePath) | Existe: $($h.ExecutableExists)" -ForegroundColor DarkGray
        if ($h.ServiceDll) { Write-Host "     ServiceDll: $($h.ServiceDllPath) | Existe: $($h.ServiceDllExists)" -ForegroundColor DarkGray }
        if ($h.HasIssue) { Write-Host "     Problema  : $($h.Issues)" -ForegroundColor Yellow }
    }
    return $health
}

function Backup-WindowsUpdateServiceRegistry {
    Write-Status 'Exportando claves de Windows Update, BITS, UsoSvc y servicios relacionados...' 'INFO'
    $stamp = Get-NewOperationStamp
    $folder = New-BackupSetFolder -Prefix 'windows_update_services'
    $keys = @(
        'HKLM\SYSTEM\CurrentControlSet\Services\wuauserv',
        'HKLM\SYSTEM\CurrentControlSet\Services\BITS',
        'HKLM\SYSTEM\CurrentControlSet\Services\UsoSvc',
        'HKLM\SYSTEM\CurrentControlSet\Services\cryptsvc',
        'HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc',
        'HKLM\SYSTEM\CurrentControlSet\Services\DoSvc',
        'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate'
    )
    foreach ($k in $keys) {
        $name = ($k -replace '[\\:]', '_')
        Export-RegistryKey -Key $k -Name $name -DestinationDirectory $folder -Stamp $stamp | Out-Null
    }
    Write-Status "Backup Windows Update guardado en: $folder" 'OK'
}

function Repair-WindowsUpdateServiceDefinitions {
    param(
        [switch]$SkipConfirm,
        [switch]$NoPause
    )
    Write-Header
    Write-Status 'Reparacion avanzada de definiciones de servicios Windows Update' 'HEAD'
    Write-Host '  Esta opcion corrige ImagePath, ServiceDll y arranque de wuauserv, BITS, UsoSvc, cryptsvc y DoSvc.' -ForegroundColor Yellow
    Write-Host '  Es util cuando los servicios fallan con: El sistema no puede encontrar el archivo especificado.' -ForegroundColor Yellow
    if (-not $SkipConfirm) {
        if (-not (Confirm-Action 'Aplicar reparacion avanzada de servicios de Windows Update?' -Strong)) { if (-not $NoPause) { Pause-Menu }; return }
    }

    Backup-AllServices | Out-Null
    Backup-WindowsUpdateServiceRegistry

    $defs = @(
        @{Name='wuauserv'; Start=3; Startup='demand'; ImagePath='%systemroot%\system32\svchost.exe -k netsvcs -p'; ServiceDll='%systemroot%\system32\wuaueng.dll'; ServiceMain='WUServiceMain'},
        @{Name='BITS';     Start=3; Startup='demand'; ImagePath='%SystemRoot%\System32\svchost.exe -k netsvcs -p'; ServiceDll='%SystemRoot%\System32\qmgr.dll';    ServiceMain='ServiceMain'},
        @{Name='UsoSvc';   Start=3; Startup='demand'; ImagePath='%systemroot%\system32\svchost.exe -k netsvcs -p'; ServiceDll='%systemroot%\system32\usosvc.dll';  ServiceMain='ServiceMain'},
        @{Name='cryptsvc'; Start=2; Startup='auto';   ImagePath='%SystemRoot%\system32\svchost.exe -k NetworkService -p'; ServiceDll='%SystemRoot%\System32\cryptsvc.dll'; ServiceMain='CryptServiceMain'},
        @{Name='DoSvc';    Start=3; Startup='demand'; ImagePath='%SystemRoot%\System32\svchost.exe -k NetworkService -p'; ServiceDll='%SystemRoot%\System32\dosvc.dll';   ServiceMain='ServiceMain'}
    )

    foreach ($d in $defs) {
        $key = "HKLM\SYSTEM\CurrentControlSet\Services\$($d.Name)"
        $paramKey = "$key\Parameters"
        Write-Status "Restaurando definicion basica: $($d.Name)" 'INFO'
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add', $key, '/v', 'ImagePath', '/t', 'REG_EXPAND_SZ', '/d', $d.ImagePath, '/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add', $key, '/v', 'Start', '/t', 'REG_DWORD', '/d', [string]$d.Start, '/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add', $paramKey, '/v', 'ServiceDll', '/t', 'REG_EXPAND_SZ', '/d', $d.ServiceDll, '/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add', $paramKey, '/v', 'ServiceDllUnloadOnStop', '/t', 'REG_DWORD', '/d', '1', '/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add', $paramKey, '/v', 'ServiceMain', '/t', 'REG_SZ', '/d', $d.ServiceMain, '/f') | Out-Null
        Invoke-Native -FilePath 'sc.exe' -Arguments @('config', $d.Name, 'start=', $d.Startup) | Out-Null
    }

    Invoke-Native -FilePath 'DISM.exe' -Arguments @('/Online','/Cleanup-Image','/RestoreHealth') -Description 'DISM RestoreHealth despues de restaurar servicios...' | Out-Null
    Invoke-Native -FilePath 'sfc.exe' -Arguments @('/scannow') -Description 'SFC despues de restaurar servicios...' | Out-Null
    Show-WindowsUpdateServiceHealth | Out-Null
    Write-Status 'Reparacion avanzada aplicada. Reinicia Windows antes de probar Windows Update.' 'OK'
    if (-not $NoPause) { Pause-Menu }
}

function Test-WindowsUpdateServiceDefinitions {
    Write-Header
    Write-Status 'Diagnostico profundo de servicios Windows Update' 'HEAD'
    Backup-WindowsUpdateServiceRegistry
    $health = @(Show-WindowsUpdateServiceHealth)
    if ($health | Where-Object { $_.HasIssue }) {
        Write-Host ''
        Write-Host '  Se han detectado problemas en rutas/ServiceDll de servicios relacionados con Windows Update.' -ForegroundColor Yellow
        Write-Host '  Puedes ejecutar la opcion 23 para restaurar definiciones basicas de wuauserv, BITS, UsoSvc, cryptsvc y DoSvc.' -ForegroundColor Yellow
    } else {
        Write-Status 'No se han detectado problemas de rutas o ServiceDll en estos servicios.' 'OK'
    }
    Pause-Menu
}


function Format-CimDate {
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [datetime]) { return $Value.ToString('yyyy-MM-dd HH:mm:ss') }
    try { return ([Management.ManagementDateTimeConverter]::ToDateTime([string]$Value)).ToString('yyyy-MM-dd HH:mm:ss') }
    catch { return [string]$Value }
}

function Backup-AllServices {
    param(
        [string]$DestinationDirectory = '',
        [string]$Stamp = ''
    )
    if ([string]::IsNullOrWhiteSpace($Stamp)) { $Stamp = Get-NewOperationStamp }
    if ([string]::IsNullOrWhiteSpace($DestinationDirectory)) { $DestinationDirectory = New-BackupSetFolder -Prefix 'services' }
    if (-not (Test-Path $DestinationDirectory)) { New-Item -Path $DestinationDirectory -ItemType Directory -Force | Out-Null }
    $dest = Join-Path $DestinationDirectory "services_$Stamp.csv"
    Write-Status "Guardando estado de servicios en $dest" 'INFO'
    Get-CimInstance Win32_Service | Sort-Object Name | ForEach-Object {
        [PSCustomObject]@{
            Name        = $_.Name
            DisplayName = $_.DisplayName
            State       = $_.State
            StartMode   = $_.StartMode
            StartType   = Get-StartupTypeFromRegistry -ServiceName $_.Name
            PathName    = $_.PathName
        }
    } | Export-Csv -Path $dest -NoTypeInformation -Encoding UTF8
    Write-Status 'Backup de servicios completado.' 'OK'
    return $dest
}

function Set-ServiceStartupSafe {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][ValidateSet('Automatic','Manual','Disabled')][string]$StartupType,
        [switch]$StartAfter
    )
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $svc) {
        Write-Status "Servicio no encontrado: $Name" 'SKIP'
        return
    }
    try {
        Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop
        if ($StartAfter -and $StartupType -ne 'Disabled') {
            Start-Service -Name $Name -ErrorAction SilentlyContinue
        }
        Write-Status "$Name -> $StartupType" 'OK'
    } catch {
        Write-Status "$Name -> ERROR: $($_.Exception.Message)" 'ERROR'
    }
}


function Get-BackupServiceStubs {
    <#
        Detecta servicios con sufijo _bkp que no deben existir como servicios reales.
        En algunas reparaciones manuales o pruebas se copian claves de servicio con nombre *_bkp.
        Si Windows intenta arrancarlos, genera eventos 7000 y ruido en el visor de eventos.
    #>
    try {
        return @(Get-CimInstance Win32_Service -ErrorAction Stop | Where-Object {
            $_.Name -match '_bkp$' -or $_.Name -match '_backup$'
        } | Sort-Object Name)
    } catch {
        Write-Status "No se pudieron consultar servicios _bkp: $($_.Exception.Message)" 'WARN'
        return @()
    }
}

function Show-BackupServiceStubs {
    Write-Header
    Write-Status 'Comprobando servicios _bkp / backup creados como servicios reales' 'HEAD'
    $items = @(Get-BackupServiceStubs)
    if ($items.Count -eq 0) {
        Write-Status 'No se han detectado servicios _bkp.' 'OK'
    } else {
        Write-Host '  Servicios sospechosos encontrados:' -ForegroundColor Yellow
        foreach ($svc in $items) {
            Write-Host ("  - {0,-35} Estado={1,-10} Inicio={2,-10} Ruta={3}" -f $svc.Name, $svc.State, $svc.StartMode, $svc.PathName) -ForegroundColor Yellow
            Write-Log ("Servicio _bkp detectado: {0} Estado={1} Inicio={2} Ruta={3}" -f $svc.Name, $svc.State, $svc.StartMode, $svc.PathName)
        }
        Write-Host ''
        Write-Host '  Recomendacion: si son copias de seguridad creadas como servicios, eliminarlos.' -ForegroundColor Yellow
        Write-Host '  Los backups buenos deben ser .reg/.csv en la carpeta Backups, no servicios activos.' -ForegroundColor Yellow
    }
    Pause-Menu
}


function Get-OrphanServiceCandidates {
    <#
        Detecta servicios cuyo ejecutable real no existe. Se centra en servicios no Microsoft
        para evitar tocar servicios del sistema que usan svchost/ServiceDll.
        La accion recomendada por defecto es deshabilitar, no borrar.
    #>
    $excludedNames = @(
        'wuauserv','bits','UsoSvc','cryptsvc','WaaSMedicSvc','DoSvc','msiserver','WinDefend','MpsSvc','BFE','EventLog','Schedule','Winmgmt','VSS','Spooler'
    )
    try {
        $services = @(Get-CimInstance Win32_Service -ErrorAction Stop)
        foreach ($svc in $services) {
            if ($excludedNames -contains $svc.Name) { continue }
            if ([string]::IsNullOrWhiteSpace($svc.PathName)) { continue }

            $exe = Get-ExecutableFromCommandLine -CommandLine $svc.PathName
            if ([string]::IsNullOrWhiteSpace($exe)) { continue }
            $expanded = Expand-RegistryEnvString $exe

            # Los servicios svchost se revisan en diagnosticos especificos mediante ServiceDll.
            if ($expanded -match '(?i)\\svchost\.exe$') { continue }

            $exists = Test-Path $expanded
            if (-not $exists) {
                [PSCustomObject]@{
                    Name        = $svc.Name
                    DisplayName = $svc.DisplayName
                    State       = $svc.State
                    StartMode   = $svc.StartMode
                    PathName    = $svc.PathName
                    Executable  = $expanded
                    Reason      = 'Ejecutable no encontrado'
                }
            }
        }
    } catch {
        Write-Status "No se pudieron consultar servicios huerfanos: $($_.Exception.Message)" 'WARN'
        return @()
    }
}

function Show-OrphanServiceCandidates {
    Write-Header
    Write-Status 'Comprobando servicios huerfanos / rutas no encontradas' 'HEAD'
    $items = @(Get-OrphanServiceCandidates)
    if ($items.Count -eq 0) {
        Write-Status 'No se han detectado servicios huerfanos con ejecutable inexistente.' 'OK'
    } else {
        Write-Host '  Servicios con ejecutable no encontrado:' -ForegroundColor Yellow
        foreach ($svc in $items) {
            $color = if ($svc.StartMode -eq 'Disabled') { 'DarkGray' } else { 'Yellow' }
            Write-Host ("  - {0,-32} Inicio={1,-10} Estado={2,-10}" -f $svc.Name, $svc.StartMode, $svc.State) -ForegroundColor $color
            Write-Host "    Nombre: $($svc.DisplayName)" -ForegroundColor DarkGray
            Write-Host "    Ruta:   $($svc.Executable)" -ForegroundColor DarkGray
            Write-Log ("Servicio huerfano detectado: {0} Nombre={1} Inicio={2} Estado={3} Ruta={4}" -f $svc.Name, $svc.DisplayName, $svc.StartMode, $svc.State, $svc.Executable)
        }
        Write-Host ''
        if (@($items | Where-Object { $_.StartMode -ne 'Disabled' }).Count -gt 0) {
            Write-Host '  Recomendacion: revisar si pertenecen a programas desinstalados. En caso afirmativo, deshabilitarlos primero.' -ForegroundColor Yellow
        } else {
            Write-Host '  Nota: todos los servicios huerfanos detectados ya estan Disabled. No hay accion critica.' -ForegroundColor Green
        }
    }
    Pause-Menu
}

function Disable-OrphanServiceCandidates {
    Write-Header
    Write-Status 'Deshabilitar servicios huerfanos / rutas no encontradas' 'HEAD'
    $items = @(Get-OrphanServiceCandidates | Where-Object { $_.StartMode -ne 'Disabled' })
    if ($items.Count -eq 0) {
        Write-Status 'No hay servicios huerfanos activos para deshabilitar. Los detectados ya estan Disabled o no existen.' 'OK'
        Pause-Menu
        return
    }

    Write-Host '  Se han detectado estos servicios con ejecutable inexistente:' -ForegroundColor Yellow
    foreach ($svc in $items) {
        Write-Host ("  - {0,-32} Inicio={1,-10} Ruta={2}" -f $svc.Name, $svc.StartMode, $svc.Executable) -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host '  Esta accion NO elimina el servicio: solo lo deja en Disabled para que no intente arrancar.' -ForegroundColor Cyan
    Write-Host '  Es mas seguro que borrarlo. Si luego se necesita, puede restaurarse cambiando el tipo de inicio.' -ForegroundColor Cyan

    if (-not (Confirm-Action 'Deshabilitar estos servicios huerfanos?' -Strong)) { return }

    Backup-AllServices | Out-Null
    $ok = 0
    $fail = 0
    foreach ($svc in $items) {
        $exit = Invoke-Native -FilePath 'sc.exe' -Arguments @('config', $svc.Name, 'start=', 'disabled') -Description "Deshabilitando servicio huerfano: $($svc.Name)"
        if ($exit -eq 0) { $ok++ } else {
            Invoke-Native -FilePath 'reg.exe' -Arguments @('add', "HKLM\SYSTEM\CurrentControlSet\Services\$($svc.Name)", '/v', 'Start', '/t', 'REG_DWORD', '/d', '4', '/f') | Out-Null
            $fail++
        }
    }
    Write-Status "Servicios huerfanos procesados. Deshabilitados con sc.exe: $ok / Revisar manualmente: $fail. Reinicio recomendado." 'OK'
    Pause-Menu
}

function Get-SystemLastBootTimeSafe {
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        if ($os.LastBootUpTime -is [datetime]) { return $os.LastBootUpTime }
        return [Management.ManagementDateTimeConverter]::ToDateTime([string]$os.LastBootUpTime)
    } catch {
        Write-Log "No se pudo leer LastBootUpTime correctamente: $($_.Exception.Message)"
        return (Get-Date).AddHours(-24)
    }
}

function Grant-ServiceRegistryKeyAdminFullControl {
    param([Parameter(Mandatory=$true)][string]$ServiceName)

    $subKey = "SYSTEM\CurrentControlSet\Services\$ServiceName"
    $adminSid = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')

    try {
        $rightsTake = [System.Security.AccessControl.RegistryRights]::TakeOwnership
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
            $subKey,
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            $rightsTake
        )
        if ($key) {
            $acl = $key.GetAccessControl([System.Security.AccessControl.AccessControlSections]::Owner)
            $acl.SetOwner($adminSid)
            $key.SetAccessControl($acl)
            $key.Close()
            Write-Status "Propietario de clave restaurado a Administradores: $ServiceName" 'OK'
        }
    } catch {
        Write-Status "No se pudo tomar propiedad de $($ServiceName): $($_.Exception.Message)" 'WARN'
    }

    try {
        $rightsPerm = [System.Security.AccessControl.RegistryRights]::ChangePermissions -bor [System.Security.AccessControl.RegistryRights]::ReadKey
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
            $subKey,
            [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
            $rightsPerm
        )
        if ($key) {
            $acl = $key.GetAccessControl()
            $rule = New-Object System.Security.AccessControl.RegistryAccessRule(
                $adminSid,
                [System.Security.AccessControl.RegistryRights]::FullControl,
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit',
                [System.Security.AccessControl.PropagationFlags]::None,
                [System.Security.AccessControl.AccessControlType]::Allow
            )
            $acl.SetAccessRule($rule)
            $key.SetAccessControl($acl)
            $key.Close()
            Write-Status "Permisos de Administradores aplicados a: $ServiceName" 'OK'
        }
    } catch {
        Write-Status "No se pudieron cambiar permisos de $($ServiceName): $($_.Exception.Message)" 'WARN'
    }
}

function Remove-ServiceStubWithFallback {
    param([Parameter(Mandatory=$true)][string]$ServiceName)

    Write-Status "Eliminando servicio: $ServiceName" 'INFO'

    Invoke-Native -FilePath 'sc.exe' -Arguments @('stop', $ServiceName) | Out-Null
    $deleteExit = Invoke-Native -FilePath 'sc.exe' -Arguments @('delete', $ServiceName)
    if ($deleteExit -eq 0) { return $true }

    Write-Status "sc.exe no pudo eliminar $ServiceName. Intentando deshabilitar y borrar clave de registro." 'WARN'
    Invoke-Native -FilePath 'reg.exe' -Arguments @('add', "HKLM\SYSTEM\CurrentControlSet\Services\$ServiceName", '/v', 'Start', '/t', 'REG_DWORD', '/d', '4', '/f') | Out-Null

    $regDeleteExit = Invoke-Native -FilePath 'reg.exe' -Arguments @('delete', "HKLM\SYSTEM\CurrentControlSet\Services\$ServiceName", '/f')
    if ($regDeleteExit -eq 0) { return $true }

    Write-Status "reg.exe no pudo eliminar $ServiceName. Intentando tomar propiedad de la clave." 'WARN'
    Grant-ServiceRegistryKeyAdminFullControl -ServiceName $ServiceName
    $regDeleteExit2 = Invoke-Native -FilePath 'reg.exe' -Arguments @('delete', "HKLM\SYSTEM\CurrentControlSet\Services\$ServiceName", '/f')
    if ($regDeleteExit2 -eq 0) { return $true }

    Write-Status "No se pudo eliminar $ServiceName. Se ha intentado dejar deshabilitado. Puede requerir modo seguro o TrustedInstaller." 'ERROR'
    return $false
}

function Remove-BackupServiceStubs {
    Write-Header
    Write-Status 'Eliminar servicios _bkp / backup creados como servicios reales' 'HEAD'
    $items = @(Get-BackupServiceStubs)
    if ($items.Count -eq 0) {
        Write-Status 'No hay servicios _bkp para eliminar.' 'OK'
        Pause-Menu
        return
    }

    Write-Host '  Se han detectado estos servicios sospechosos:' -ForegroundColor Yellow
    foreach ($svc in $items) {
        Write-Host ("  - {0,-35} Estado={1,-10} Inicio={2,-10}" -f $svc.Name, $svc.State, $svc.StartMode) -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host '  Esta accion NO borra archivos ni backups .reg/.csv.' -ForegroundColor Cyan
    Write-Host '  Solo elimina servicios registrados con nombre *_bkp o *_backup.' -ForegroundColor Cyan
    Write-Host '  Si sc.exe devuelve acceso denegado, se intentara deshabilitar y borrar la clave HKLM\SYSTEM\CurrentControlSet\Services.' -ForegroundColor Cyan

    if (-not (Confirm-Action 'Eliminar estos servicios _bkp del registro de servicios?' -Strong)) { return }

    Backup-AllServices | Out-Null
    $ok = 0
    $fail = 0
    foreach ($svc in $items) {
        if (Remove-ServiceStubWithFallback -ServiceName $svc.Name) { $ok++ } else { $fail++ }
    }

    Write-Status "Limpieza de servicios _bkp finalizada. Eliminados: $ok / Pendientes: $fail. Reinicio recomendado." 'OK'
    Pause-Menu
}

# ==============================================================================
# SEGURIDAD PREVIA
# ==============================================================================
function New-SystemRestorePointSafe {
    Write-Header
    Write-Status 'Creando punto de restauracion del sistema...' 'HEAD'
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue
        Checkpoint-Computer -Description "Reparador Windows Pro $Script:RunStamp" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        Write-Status 'Punto de restauracion creado correctamente.' 'OK'
    } catch {
        Write-Status 'No se pudo crear el punto de restauracion. Windows puede limitarlo a 1 cada 24 horas o tener Restaurar Sistema desactivado.' 'WARN'
        Write-Status $_.Exception.Message 'WARN'
    }
    Pause-Menu
}

function Backup-ImportantRegistry {
    Write-Header
    Write-Status 'Creando backup de claves importantes del registro...' 'HEAD'
    $stamp = Get-NewOperationStamp
    $folder = New-BackupSetFolder -Prefix 'manual_registry_services'
    $keys = @(
        @{Key='HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies'; Name='HKLM_Policies'},
        @{Key='HKCU\Software\Microsoft\Windows\CurrentVersion\Policies'; Name='HKCU_Policies'},
        @{Key='HKLM\SYSTEM\CurrentControlSet\Services'; Name='HKLM_Services'},
        @{Key='HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings'; Name='HKCU_InternetSettings'},
        @{Key='HKCR\.exe'; Name='HKCR_dot_exe'},
        @{Key='HKCR\exefile'; Name='HKCR_exefile'},
        @{Key='HKCR\.lnk'; Name='HKCR_dot_lnk'},
        @{Key='HKCR\lnkfile'; Name='HKCR_lnkfile'}
    )
    foreach ($k in $keys) { Export-RegistryKey -Key $k.Key -Name $k.Name -DestinationDirectory $folder -Stamp $stamp | Out-Null }
    Backup-AllServices -DestinationDirectory $folder -Stamp $stamp | Out-Null
    Write-Status "Backups guardados en: $folder" 'OK'
    Pause-Menu
}

# ==============================================================================
# DIAGNOSTICO
# ==============================================================================
function New-SystemDiagnosticReport {
    Write-Header
    Write-Status 'Generando diagnostico del sistema...' 'HEAD'
    $report = Join-Path $Script:LogDir "diagnostico_$Script:RunStamp.txt"
    $lines = New-Object System.Collections.Generic.List[string]

    function Add-Line([string]$Text = '') { $lines.Add($Text) | Out-Null }

    Add-Line "REPARADOR WINDOWS PRO - DIAGNOSTICO"
    Add-Line "Fecha: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    Add-Line "Equipo: $env:COMPUTERNAME"
    Add-Line "Usuario: $env:USERNAME"
    Add-Line "Administrador: $(Test-IsAdmin)"
    Add-Line "PowerShell: $($PSVersionTable.PSVersion)"
    Add-Line ''

    try {
        $os = Get-CimInstance Win32_OperatingSystem
        Add-Line '--- SISTEMA ---'
        Add-Line "Sistema: $($os.Caption)"
        Add-Line "Version: $($os.Version)"
        Add-Line "Build: $($os.BuildNumber)"
        Add-Line "Arquitectura: $($os.OSArchitecture)"
        Add-Line "Instalado: $(Format-CimDate $os.InstallDate)"
        Add-Line "Ultimo arranque: $(Format-CimDate $os.LastBootUpTime)"
        Add-Line ''
    } catch { Add-Line "No se pudo leer Win32_OperatingSystem: $($_.Exception.Message)" }

    try {
        Add-Line '--- DISCOS ---'
        Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
            $freeGB = [math]::Round($_.FreeSpace / 1GB, 2)
            $sizeGB = [math]::Round($_.Size / 1GB, 2)
            $pct = if ($_.Size -gt 0) { [math]::Round(($_.FreeSpace / $_.Size) * 100, 1) } else { 0 }
            Add-Line "$($_.DeviceID) Libre: $freeGB GB / $sizeGB GB ($pct%)"
        }
        Add-Line ''
    } catch {}

    Add-Line '--- REINICIO PENDIENTE ---'
    $pending = $false
    $rebootKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
        'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
    )
    foreach ($rk in $rebootKeys) {
        if ($rk -like '*Session Manager') {
            $p = Get-ItemProperty -Path $rk -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
            if ($p) { Add-Line "Pendiente: $rk\PendingFileRenameOperations"; $pending = $true }
        } elseif (Test-Path $rk) { Add-Line "Pendiente: $rk"; $pending = $true }
    }
    if (-not $pending) { Add-Line 'No detectado.' }
    Add-Line ''

    Add-Line '--- SERVICIOS CRITICOS ---'
    $criticalServices = 'wuauserv','bits','UsoSvc','cryptsvc','msiserver','WinDefend','MpsSvc','BFE','EventLog','Schedule','Winmgmt','VSS','Spooler'
    foreach ($s in $criticalServices) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($svc) { Add-Line ("{0,-12} {1,-10} {2}" -f $svc.Name, $svc.Status, (Get-StartupTypeFromRegistry $svc.Name)) }
        else { Add-Line ("{0,-12} No instalado" -f $s) }
    }
    Add-Line ''

    Add-Line '--- SERVICIOS _BKP / BACKUP SOSPECHOSOS ---'
    try {
        $bkpServices = @(Get-BackupServiceStubs)
        if ($bkpServices.Count -eq 0) {
            Add-Line 'No detectados.'
        } else {
            foreach ($b in $bkpServices) {
                Add-Line ("{0,-30} Estado={1,-10} Inicio={2,-10} Ruta={3}" -f $b.Name, $b.State, $b.StartMode, $b.PathName)
            }
            Add-Line 'Recomendacion: revisar y eliminar desde Avanzado > Limpiar servicios _bkp si son copias creadas por pruebas.'
        }
    } catch { Add-Line "No se pudieron comprobar servicios _bkp: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- SERVICIOS HUERFANOS / RUTAS NO ENCONTRADAS ---'
    try {
        $orphanServices = @(Get-OrphanServiceCandidates)
        if ($orphanServices.Count -eq 0) {
            Add-Line 'No detectados.'
        } else {
            foreach ($o in $orphanServices) {
                Add-Line ("{0,-30} Estado={1,-10} Inicio={2,-10} Ruta={3}" -f $o.Name, $o.State, $o.StartMode, $o.Executable)
            }
            $orphanActive = @($orphanServices | Where-Object { $_.StartMode -ne 'Disabled' })
            if ($orphanActive.Count -gt 0) {
                Add-Line 'Recomendacion: revisar y, si pertenecen a programas desinstalados, deshabilitar desde Avanzado > Deshabilitar servicios huerfanos.'
            } else {
                Add-Line 'Nota: servicios huerfanos encontrados, pero ya estan Disabled. Sin accion critica.'
            }
        }
    } catch { Add-Line "No se pudieron comprobar servicios huerfanos: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- WINDOWS UPDATE / BITS / USOSVC - COMPROBACION PROFUNDA ---'
    try {
        $wuHealth = @(Get-WindowsUpdateServiceHealth)
        foreach ($h in $wuHealth) {
            Add-Line ("{0,-13} Estado={1,-12} Inicio={2,-10} Problemas={3}" -f $h.Name, $h.Status, $h.StartupType, $(if ($h.HasIssue) { $h.Issues } else { 'No detectados' }))
            Add-Line "  ImagePath: $($h.ImagePath)"
            Add-Line "  EXE: $($h.ExecutablePath) | Existe: $($h.ExecutableExists)"
            if ($h.ServiceDll) { Add-Line "  ServiceDll: $($h.ServiceDllPath) | Existe: $($h.ServiceDllExists)" }
        }
    } catch { Add-Line "No se pudo comprobar Windows Update profundo: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- RECOMENDACION AUTOMATICA ---'
    try {
        $wuIssues = @(Get-WindowsUpdateServiceHealth | Where-Object { $_.HasIssue })
        $bkpIssues = @(Get-BackupServiceStubs)
        $orphanIssues = @(Get-OrphanServiceCandidates | Where-Object { $_.StartMode -ne 'Disabled' })
        if ($pending) { Add-Line '- Reiniciar Windows antes de reparaciones fuertes.' }
        if ($wuIssues.Count -gt 0) { Add-Line '- Ejecutar Reparadores de Windows > Reparacion avanzada servicios Windows Update.' }
        if ($bkpIssues.Count -gt 0) { Add-Line '- Ejecutar Avanzado > Limpiar servicios _bkp / backup.' }
        if ($orphanIssues.Count -gt 0) { Add-Line '- Revisar servicios huerfanos/rutas no encontradas. Si son de software desinstalado, deshabilitarlos desde Avanzado.' }
        if (($wuIssues.Count -eq 0) -and ($bkpIssues.Count -eq 0) -and ($orphanIssues.Count -eq 0) -and (-not $pending)) { Add-Line '- No hay recomendaciones criticas automaticas.' }
    } catch { Add-Line "No se pudo generar recomendacion automatica: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- DEFENDER ---'
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        Add-Line "AMServiceEnabled: $($mp.AMServiceEnabled)"
        Add-Line "AntivirusEnabled: $($mp.AntivirusEnabled)"
        Add-Line "RealTimeProtectionEnabled: $($mp.RealTimeProtectionEnabled)"
        Add-Line "AntispywareSignatureLastUpdated: $($mp.AntispywareSignatureLastUpdated)"
    } catch { Add-Line "No se pudo leer Defender: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- RED ---'
    try {
        Get-NetAdapter -ErrorAction Stop | ForEach-Object {
            Add-Line ("{0,-30} {1,-12} {2}" -f $_.Name, $_.Status, $_.LinkSpeed)
        }
    } catch { Add-Line "Get-NetAdapter no disponible: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- ERRORES CRITICOS/ERROR DEL SISTEMA DESDE ULTIMO ARRANQUE ---'
    try {
        $lastBoot = Get-SystemLastBootTimeSafe
        $eventsBoot = Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=$lastBoot} -MaxEvents 30 -ErrorAction Stop
        if ($eventsBoot.Count -eq 0) { Add-Line 'No detectados desde el ultimo arranque.' }
        foreach ($e in $eventsBoot) {
            Add-Line "[$($e.TimeCreated)] ID=$($e.Id) Provider=$($e.ProviderName) $($e.Message -replace "`r|`n", ' ')"
        }
    } catch { Add-Line "No se pudieron leer eventos desde ultimo arranque: $($_.Exception.Message)" }
    Add-Line ''

    Add-Line '--- ERRORES CRITICOS/ERROR DEL SISTEMA, ULTIMAS 72H ---'
    try {
        $events = Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=(Get-Date).AddHours(-72)} -MaxEvents 30 -ErrorAction Stop
        foreach ($e in $events) {
            Add-Line "[$($e.TimeCreated)] ID=$($e.Id) Provider=$($e.ProviderName) $($e.Message -replace "`r|`n", ' ')"
        }
    } catch { Add-Line "No se pudieron leer eventos: $($_.Exception.Message)" }

    $lines | Set-Content -Path $report -Encoding UTF8
    Write-Status "Diagnostico generado: $report" 'OK'
    Invoke-Item $report
    Pause-Menu
}

# ==============================================================================
# REPARACIONES SEGURAS
# ==============================================================================
function Clear-TemporaryFilesSafe {
    Write-Header
    Write-Status 'Limpieza de temporales' 'HEAD'
    if (-not (Confirm-Action 'Se eliminaran archivos temporales de Windows y del usuario actual.')) { return }
    $paths = @(
        $env:TEMP,
        "$env:WINDIR\Temp",
        "$env:LOCALAPPDATA\Temp"
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

    foreach ($p in $paths) {
        Write-Status "Limpiando: $p" 'INFO'
        try {
            Get-ChildItem -Path $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            Write-Status "Temporal limpiado: $p" 'OK'
        } catch { Write-Status "No se pudo limpiar $p : $($_.Exception.Message)" 'WARN' }
    }
    Pause-Menu
}

function Repair-SystemFiles {
    Write-Header
    Write-Status 'Reparacion de archivos del sistema: DISM + SFC' 'HEAD'
    Write-Host '  Esto puede tardar bastante. No cierres la ventana.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Ejecutar DISM RestoreHealth y SFC /scannow?')) { return }
    Invoke-Native -FilePath 'DISM.exe' -Arguments @('/Online','/Cleanup-Image','/StartComponentCleanup') -Description 'Limpiando almacen de componentes WinSxS...'
    Invoke-Native -FilePath 'DISM.exe' -Arguments @('/Online','/Cleanup-Image','/RestoreHealth') -Description 'Reparando almacen de componentes con DISM...'
    Invoke-Native -FilePath 'sfc.exe' -Arguments @('/scannow') -Description 'Ejecutando SFC /scannow...'
    Write-Status 'Finalizado. Si SFC reparo archivos, conviene reiniciar.' 'OK'
    Pause-Menu
}

function Reset-WindowsUpdateSafe {
    Write-Header
    Write-Status 'Reparacion de Windows Update' 'HEAD'
    Write-Host '  Esta reparacion ahora comprueba tambien ImagePath y ServiceDll de wuauserv, BITS y UsoSvc.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Se exportaran claves, se pararan servicios y se renombraran SoftwareDistribution y Catroot2.')) { return }
    Backup-AllServices | Out-Null
    Backup-WindowsUpdateServiceRegistry
    $health = @(Show-WindowsUpdateServiceHealth)
    if ($health | Where-Object { $_.HasIssue }) {
        Write-Host ''
        Write-Host '  Se han detectado problemas en la definicion de uno o mas servicios de Windows Update.' -ForegroundColor Yellow
        if (Confirm-Action 'Restaurar definiciones basicas de servicios Windows Update antes del reset?') {
            Repair-WindowsUpdateServiceDefinitions -SkipConfirm -NoPause
        }
    }

    $services = 'bits','wuauserv','UsoSvc','appidsvc','cryptsvc','msiserver'
    foreach ($s in $services) { Stop-Service -Name $s -Force -ErrorAction SilentlyContinue }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $sd = Join-Path $env:WINDIR 'SoftwareDistribution'
    $cr = Join-Path $env:WINDIR 'System32\catroot2'
    if (Test-Path $sd) {
        try { Rename-Item -Path $sd -NewName "SoftwareDistribution.old_$stamp" -ErrorAction Stop; Write-Status 'SoftwareDistribution renombrada.' 'OK' }
        catch { Write-Status "No se pudo renombrar SoftwareDistribution: $($_.Exception.Message)" 'WARN' }
    }
    if (Test-Path $cr) {
        try { Rename-Item -Path $cr -NewName "catroot2.old_$stamp" -ErrorAction Stop; Write-Status 'catroot2 renombrada.' 'OK' }
        catch { Write-Status "No se pudo renombrar catroot2: $($_.Exception.Message)" 'WARN' }
    }

    foreach ($s in $services) { Start-Service -Name $s -ErrorAction SilentlyContinue }
    Invoke-Native -FilePath 'DISM.exe' -Arguments @('/Online','/Cleanup-Image','/RestoreHealth') -Description 'DISM RestoreHealth tras reset de Windows Update...'
    Invoke-Native -FilePath 'sfc.exe' -Arguments @('/scannow') -Description 'SFC tras reset de Windows Update...'
    Show-WindowsUpdateServiceHealth | Out-Null
    Write-Status 'Windows Update reiniciado. Reinicia el equipo y prueba buscar actualizaciones.' 'OK'
    Pause-Menu
}

function Repair-NetworkStack {
    Write-Header
    Write-Status 'Reparacion de red, DNS, Winsock y TCP/IP' 'HEAD'
    Write-Host '  Aviso: despues puede ser necesario reiniciar. En equipos con VPN o IP fija revisa la configuracion despues.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Ejecutar reset de DNS, Winsock y TCP/IP?')) { return }
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/flushdns') -Description 'Vaciando cache DNS...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/registerdns') -Description 'Registrando DNS...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('winsock','reset') -Description 'Reseteando Winsock...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ip','reset', (Join-Path $Script:LogDir "netsh_ip_reset_$Script:RunStamp.txt")) -Description 'Reseteando TCP/IP...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ipv4','reset') -Description 'Reseteando IPv4...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ipv6','reset') -Description 'Reseteando IPv6...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('winhttp','reset','proxy') -Description 'Reseteando proxy WinHTTP...'
    Write-Status 'Red reparada. Reinicio recomendado.' 'OK'
    Pause-Menu
}

function Repair-ProxySettings {
    Write-Header
    Write-Status 'Reparacion de proxy' 'HEAD'
    if (-not (Confirm-Action 'Se desactivara el proxy de usuario y WinHTTP.')) { return }
    Export-RegistryKey -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -Name 'Proxy_Before' | Out-Null
    $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    try {
        Set-ItemProperty -Path $path -Name ProxyEnable -Type DWord -Value 0 -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $path -Name ProxyServer -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $path -Name AutoConfigURL -ErrorAction SilentlyContinue
        Invoke-Native -FilePath 'netsh.exe' -Arguments @('winhttp','reset','proxy') -Description 'Restaurando proxy WinHTTP...'
        Write-Status 'Proxy desactivado.' 'OK'
    } catch { Write-Status $_.Exception.Message 'ERROR' }
    Pause-Menu
}

function Restore-HostsFileDefault {
    Write-Header
    Write-Status 'Restaurar archivo hosts por defecto' 'HEAD'
    $hosts = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
    if (-not (Test-Path $hosts)) { Write-Status 'No se encontro el archivo hosts.' 'ERROR'; Pause-Menu; return }
    Write-Host "  Se hara copia del hosts actual antes de restaurarlo." -ForegroundColor Yellow
    if (-not (Confirm-Action 'Restaurar hosts por defecto?')) { return }
    try {
        $backup = Join-Path $Script:BackupDir "hosts_$Script:RunStamp.bak"
        Copy-Item -Path $hosts -Destination $backup -Force
        $default = @(
            '# Copyright (c) Microsoft Corp.',
            '# Archivo HOSTS restaurado por Reparador Windows Pro.',
            '#',
            '# 127.0.0.1       localhost',
            '# ::1             localhost'
        )
        $default | Set-Content -Path $hosts -Encoding ASCII -Force
        Write-Status "Hosts restaurado. Backup: $backup" 'OK'
    } catch { Write-Status "No se pudo restaurar hosts: $($_.Exception.Message)" 'ERROR' }
    Pause-Menu
}

function Repair-FileAssociationsBasic {
    Write-Header
    Write-Status 'Reparar asociaciones basicas de archivos' 'HEAD'
    Write-Host '  Incluye .exe, .bat, .cmd, .com, .lnk, .msc, .reg, .scr, .inf, carpeta y unidad.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Aplicar asociaciones basicas de Windows?' -Strong)) { return }
    Export-RegistryKey -Key 'HKCR\.exe' -Name 'Assoc_dot_exe_before' | Out-Null
    Export-RegistryKey -Key 'HKCR\exefile' -Name 'Assoc_exefile_before' | Out-Null
    Export-RegistryKey -Key 'HKCR\.lnk' -Name 'Assoc_dot_lnk_before' | Out-Null
    Export-RegistryKey -Key 'HKCR\lnkfile' -Name 'Assoc_lnkfile_before' | Out-Null

    $commands = @(
        'assoc .exe=exefile',
        'ftype exefile="%1" %*',
        'assoc .bat=batfile',
        'ftype batfile="%1" %*',
        'assoc .cmd=cmdfile',
        'ftype cmdfile="%1" %*',
        'assoc .com=comfile',
        'ftype comfile="%1" %*',
        'assoc .lnk=lnkfile',
        'assoc .msc=MSCFile',
        'assoc .reg=regfile',
        'assoc .scr=scrfile',
        'assoc .inf=inffile'
    )
    foreach ($c in $commands) { Invoke-Native -FilePath 'cmd.exe' -Arguments @('/c', $c) -Description $c | Out-Null }

    $userChoicePaths = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.exe\UserChoice',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.lnk\UserChoice',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.bat\UserChoice',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.cmd\UserChoice',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.reg\UserChoice'
    )
    foreach ($p in $userChoicePaths) {
        if (Test-Path $p) {
            try { Remove-Item -Path $p -Recurse -Force -ErrorAction Stop; Write-Status "Eliminado UserChoice: $p" 'OK' }
            catch { Write-Status "No se pudo eliminar $p : $($_.Exception.Message)" 'WARN' }
        }
    }
    Write-Status 'Asociaciones basicas aplicadas. Reinicio recomendado.' 'OK'
    Pause-Menu
}

function Repair-IconCache {
    Write-Header
    Write-Status 'Reparar cache de iconos y miniaturas' 'HEAD'
    if (-not (Confirm-Action 'Se cerrara y reiniciara Explorer para reconstruir la cache de iconos.')) { return }
    try {
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        $paths = @(
            Join-Path $env:LOCALAPPDATA 'IconCache.db',
            Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer\iconcache*',
            Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer\thumbcache*'
        )
        foreach ($p in $paths) { Remove-Item -Path $p -Force -ErrorAction SilentlyContinue }
        Start-Process explorer.exe
        Write-Status 'Cache eliminada. Windows la reconstruira automaticamente.' 'OK'
    } catch { Write-Status $_.Exception.Message 'ERROR' }
    Pause-Menu
}

function Repair-PrintSpooler {
    Write-Header
    Write-Status 'Reparar cola de impresion' 'HEAD'
    Write-Host '  Se borraran trabajos atascados de impresion.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Limpiar cola de impresion y reiniciar Spooler?')) { return }
    try {
        Stop-Service -Name Spooler -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:WINDIR\System32\spool\PRINTERS\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$env:WINDIR\System32\spool\SERVERS\*" -Recurse -Force -ErrorAction SilentlyContinue
        Set-Service -Name Spooler -StartupType Automatic -ErrorAction SilentlyContinue
        Start-Service -Name Spooler -ErrorAction SilentlyContinue
        Write-Status 'Cola de impresion reparada.' 'OK'
    } catch { Write-Status $_.Exception.Message 'ERROR' }
    Pause-Menu
}

function Repair-WindowsInstallerMSI {
    Write-Header
    Write-Status 'Reparar MSI / Windows Installer' 'HEAD'
    if (-not (Confirm-Action 'Reparar servicio Windows Installer?')) { return }
    Invoke-Native -FilePath 'sc.exe' -Arguments @('config','msiserver','start=','demand') -Description 'Configurando msiserver en manual...'
    Stop-Service -Name msiserver -Force -ErrorAction SilentlyContinue
    Invoke-Native -FilePath 'msiexec.exe' -Arguments @('/unregister') -Description 'MSI unregister...'
    Invoke-Native -FilePath 'msiexec.exe' -Arguments @('/regserver') -Description 'MSI regserver...'
    Invoke-Native -FilePath 'regsvr32.exe' -Arguments @('/s', "$env:WINDIR\System32\msi.dll") -Description 'Registrando msi.dll System32...'
    if (Test-Path "$env:WINDIR\SysWOW64\msi.dll") {
        Invoke-Native -FilePath 'regsvr32.exe' -Arguments @('/s', "$env:WINDIR\SysWOW64\msi.dll") -Description 'Registrando msi.dll SysWOW64...'
    }
    Start-Service -Name msiserver -ErrorAction SilentlyContinue
    Write-Status 'Windows Installer reparado.' 'OK'
    Pause-Menu
}

function Repair-WMIRepository {
    Write-Header
    Write-Status 'Reparar WMI' 'HEAD'
    Write-Host '  Primero verifica el repositorio. Si esta inconsistente, intenta salvagerepository.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Verificar y reparar WMI si procede?')) { return }
    Invoke-Native -FilePath 'winmgmt.exe' -Arguments @('/verifyrepository') -Description 'Verificando repositorio WMI...'
    Invoke-Native -FilePath 'winmgmt.exe' -Arguments @('/salvagerepository') -Description 'Intentando reparar repositorio WMI...'
    Restart-Service -Name winmgmt -Force -ErrorAction SilentlyContinue
    Write-Status 'WMI verificado/reparado. Reinicio recomendado si habia errores.' 'OK'
    Pause-Menu
}

function Repair-PerformanceCounters {
    Write-Header
    Write-Status 'Reparar contadores de rendimiento' 'HEAD'
    if (-not (Confirm-Action 'Reconstruir contadores de rendimiento con lodctr /R?')) { return }
    Invoke-Native -FilePath 'lodctr.exe' -Arguments @('/R') -Description 'Reconstruyendo contadores System32...'
    if (Test-Path "$env:WINDIR\SysWOW64\lodctr.exe") {
        Invoke-Native -FilePath "$env:WINDIR\SysWOW64\lodctr.exe" -Arguments @('/R') -Description 'Reconstruyendo contadores SysWOW64...'
    }
    Invoke-Native -FilePath 'winmgmt.exe' -Arguments @('/resyncperf') -Description 'Resincronizando WMI/performance...'
    Write-Status 'Contadores reconstruidos.' 'OK'
    Pause-Menu
}

function Repair-VSSService {
    Write-Header
    Write-Status 'Reparar Volume Shadow Copy Service' 'HEAD'
    if (-not (Confirm-Action 'Revisar y arrancar VSS?')) { return }
    Set-ServiceStartupSafe -Name 'VSS' -StartupType Manual -StartAfter
    Set-ServiceStartupSafe -Name 'swprv' -StartupType Manual
    Invoke-Native -FilePath 'vssadmin.exe' -Arguments @('list','writers') -Description 'Listando escritores VSS...'
    Write-Status 'VSS revisado.' 'OK'
    Pause-Menu
}

function Repair-FirewallDefenderUAC {
    Write-Header
    Write-Status 'Reparar Firewall, Defender y UAC' 'HEAD'
    Write-Host '  En equipos gestionados por empresa puede haber politicas intencionadas.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Restaurar Firewall, activar servicios base y UAC por defecto?' -Strong)) { return }
    Export-RegistryKey -Key 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name 'UAC_Before' | Out-Null
    Export-RegistryKey -Key 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender' -Name 'DefenderPolicies_Before' | Out-Null

    Set-ServiceStartupSafe -Name 'BFE' -StartupType Automatic -StartAfter
    Set-ServiceStartupSafe -Name 'MpsSvc' -StartupType Automatic -StartAfter
    Set-ServiceStartupSafe -Name 'WinDefend' -StartupType Automatic -StartAfter
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('advfirewall','reset') -Description 'Reseteando firewall...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('advfirewall','set','allprofiles','state','on') -Description 'Activando firewall en todos los perfiles...'

    $uac = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    Set-ItemProperty -Path $uac -Name EnableLUA -Type DWord -Value 1 -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $uac -Name ConsentPromptBehaviorAdmin -Type DWord -Value 5 -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $uac -Name PromptOnSecureDesktop -Type DWord -Value 1 -ErrorAction SilentlyContinue
    Write-Status 'UAC restaurado a valores habituales. Reinicio necesario.' 'OK'

    try {
        Update-MpSignature -ErrorAction SilentlyContinue
        Write-Status 'Se solicito actualizacion de firmas Defender.' 'OK'
    } catch { Write-Status 'No se pudo actualizar Defender o no esta disponible.' 'WARN' }
    Pause-Menu
}

function Remove-PoliciesSetByInfections {
    Write-Header
    Write-Status 'Eliminar politicas comunes dejadas por infecciones' 'HEAD'
    Write-Host '  Esto elimina bloqueos comunes: Administrador de tareas, CMD, Regedit, Panel de control, etc.' -ForegroundColor Yellow
    Write-Host '  No lo uses en equipos de empresa con politicas aplicadas por administrador/dominio.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Eliminar politicas comunes de restriccion?' -Strong)) { return }
    Export-RegistryKey -Key 'HKCU\Software\Microsoft\Windows\CurrentVersion\Policies' -Name 'HKCU_Policies_BeforeClean' | Out-Null
    Export-RegistryKey -Key 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies' -Name 'HKLM_Policies_BeforeClean' | Out-Null

    $targets = @(
        @{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\System'; Names=@('DisableTaskMgr','DisableRegistryTools','DisableCMD')},
        @{Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'; Names=@('DisableTaskMgr','DisableRegistryTools','DisableCMD')},
        @{Path='HKCU:\Software\Policies\Microsoft\Windows\System'; Names=@('DisableCMD')},
        @{Path='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; Names=@('DisableCMD')},
        @{Path='HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Names=@('NoControlPanel','NoFolderOptions','NoRun','NoViewContextMenu','NoDesktop','NoSetFolders','NoFind')},
        @{Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'; Names=@('NoControlPanel','NoFolderOptions','NoRun','NoViewContextMenu','NoDesktop','NoSetFolders','NoFind')}
    )
    foreach ($t in $targets) {
        if (Test-Path $t.Path) {
            foreach ($n in $t.Names) {
                try { Remove-ItemProperty -Path $t.Path -Name $n -ErrorAction SilentlyContinue; Write-Status "Eliminado $($t.Path)\$n" 'OK' } catch {}
            }
        }
    }

    $ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
    $bad = 'taskmgr.exe','regedit.exe','cmd.exe','powershell.exe','explorer.exe','msconfig.exe','control.exe'
    foreach ($b in $bad) {
        $p = Join-Path $ifeo $b
        if (Test-Path $p) {
            $dbg = Get-ItemProperty -Path $p -Name Debugger -ErrorAction SilentlyContinue
            if ($dbg) {
                try { Remove-ItemProperty -Path $p -Name Debugger -Force -ErrorAction Stop; Write-Status "Eliminado Debugger IFEO en $b" 'OK' }
                catch { Write-Status "No se pudo limpiar IFEO $b" 'WARN' }
            }
        }
    }
    Write-Status 'Politicas comunes limpiadas. Cierra sesion o reinicia.' 'OK'
    Pause-Menu
}

function Repair-MicrosoftStoreApps {
    Write-Header
    Write-Status 'Reparar Microsoft Store y apps modernas' 'HEAD'
    Write-Host '  Esto re-registra Microsoft Store y apps integradas. Puede tardar.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Reparar Microsoft Store/apps?' )) { return }
    try {
        Get-AppxPackage -AllUsers Microsoft.WindowsStore | ForEach-Object {
            $manifest = Join-Path $_.InstallLocation 'AppxManifest.xml'
            if (Test-Path $manifest) {
                Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction Continue
                Write-Status 'Microsoft Store re-registrada.' 'OK'
            }
        }
        Get-AppxPackage -AllUsers Microsoft.DesktopAppInstaller | ForEach-Object {
            $manifest = Join-Path $_.InstallLocation 'AppxManifest.xml'
            if (Test-Path $manifest) { Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction Continue }
        }
        Invoke-Native -FilePath 'wsreset.exe' -Arguments @('-i') -Description 'Ejecutando wsreset -i...'
    } catch { Write-Status $_.Exception.Message 'ERROR' }
    Pause-Menu
}

function Clear-RecycleBinAdvanced {
    Write-Header
    Write-Status 'Vaciar y reparar papelera' 'HEAD'
    Write-Host '  Esta opcion borra TODO el contenido de la papelera.' -ForegroundColor Red
    if (-not (Confirm-Action 'Vaciar completamente la papelera?' -Strong)) { return }
    try {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Get-PSDrive -PSProvider FileSystem | ForEach-Object {
            $rb = Join-Path $_.Root '$Recycle.Bin'
            if (Test-Path $rb) { Remove-Item -Path "$rb\*" -Recurse -Force -ErrorAction SilentlyContinue }
        }
        Write-Status 'Papelera vaciada.' 'OK'
    } catch { Write-Status $_.Exception.Message 'WARN' }
    Pause-Menu
}

function Test-AndRepairDiskLight {
    Write-Header
    Write-Status 'Comprobacion ligera de disco' 'HEAD'
    if (-not (Confirm-Action 'Ejecutar chkdsk /scan en la unidad del sistema?')) { return }
    $drive = $env:SystemDrive
    Invoke-Native -FilePath 'chkdsk.exe' -Arguments @($drive, '/scan') -Description "Comprobando $drive con chkdsk /scan..."
    try {
        Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus -ErrorAction Stop | ForEach-Object {
            if ($_.PredictFailure) { Write-Status 'SMART avisa de posible fallo de disco.' 'ERROR' }
            else { Write-Status 'SMART no indica fallo inminente en una unidad.' 'OK' }
        }
    } catch { Write-Status 'No se pudo leer SMART desde WMI.' 'WARN' }
    Pause-Menu
}

# ==============================================================================
# SERVICIOS WINDOWS 11 - MODULO OPTIMIZACION OPCIONAL
# Basado en el script Optimizar-Servicios-W11.ps1 aportado por el usuario.
# ==============================================================================
$Script:OptimizeServicesW11 = @(
    [PSCustomObject]@{Name='DiagTrack';Display='Connected User Experiences and Telemetry';Category='Telemetria';Risk='MEDIO'},
    [PSCustomObject]@{Name='dmwappushservice';Display='WAP Push Message Routing Service';Category='Telemetria';Risk='MEDIO'},
    [PSCustomObject]@{Name='WerSvc';Display='Windows Error Reporting Service';Category='Telemetria';Risk='BAJO'},
    [PSCustomObject]@{Name='PcaSvc';Display='Program Compatibility Assistant Service';Category='Telemetria';Risk='MEDIO'},
    [PSCustomObject]@{Name='WSearch';Display='Windows Search';Category='Rendimiento';Risk='ALTO'},
    [PSCustomObject]@{Name='SysMain';Display='SysMain';Category='Rendimiento';Risk='MEDIO'},
    [PSCustomObject]@{Name='DoSvc';Display='Delivery Optimization';Category='Ancho de banda';Risk='MEDIO'},
    [PSCustomObject]@{Name='TermService';Display='Remote Desktop Services';Category='Acceso remoto';Risk='ALTO'},
    [PSCustomObject]@{Name='RemoteRegistry';Display='Remote Registry';Category='Acceso remoto';Risk='BAJO'},
    [PSCustomObject]@{Name='SessionEnv';Display='Remote Desktop Configuration';Category='Acceso remoto';Risk='MEDIO'},
    [PSCustomObject]@{Name='UmRdpService';Display='Remote Desktop UserMode Port Redirector';Category='Acceso remoto';Risk='MEDIO'},
    [PSCustomObject]@{Name='RemoteAccess';Display='Routing and Remote Access';Category='Acceso remoto';Risk='MEDIO'},
    [PSCustomObject]@{Name='Fax';Display='Fax';Category='Hardware opcional';Risk='BAJO'},
    [PSCustomObject]@{Name='SCardSvr';Display='Smart Card';Category='Hardware opcional';Risk='MEDIO'},
    [PSCustomObject]@{Name='ScDeviceEnum';Display='Smart Card Device Enumeration';Category='Hardware opcional';Risk='MEDIO'},
    [PSCustomObject]@{Name='SCPolicySvc';Display='Smart Card Removal Policy';Category='Hardware opcional';Risk='MEDIO'},
    [PSCustomObject]@{Name='WbioSrvc';Display='Windows Biometric Service';Category='Hardware opcional';Risk='ALTO'},
    [PSCustomObject]@{Name='icssvc';Display='Windows Mobile Hotspot Service';Category='Red/movil';Risk='MEDIO'},
    [PSCustomObject]@{Name='PhoneSvc';Display='Phone Service';Category='Red/movil';Risk='BAJO'},
    [PSCustomObject]@{Name='RmSvc';Display='Radio Management Service';Category='Red/movil';Risk='MEDIO'},
    [PSCustomObject]@{Name='NetTcpPortSharing';Display='Net.Tcp Port Sharing Service';Category='Red/movil';Risk='BAJO'},
    [PSCustomObject]@{Name='SharedAccess';Display='Internet Connection Sharing';Category='Red/movil';Risk='MEDIO'},
    [PSCustomObject]@{Name='XblAuthManager';Display='Xbox Live Auth Manager';Category='Xbox';Risk='BAJO'},
    [PSCustomObject]@{Name='XblGameSave';Display='Xbox Live Game Save';Category='Xbox';Risk='BAJO'},
    [PSCustomObject]@{Name='XboxNetApiSvc';Display='Xbox Live Networking Service';Category='Xbox';Risk='BAJO'},
    [PSCustomObject]@{Name='XboxGipSvc';Display='Xbox Accessory Management Service';Category='Xbox';Risk='MEDIO'},
    [PSCustomObject]@{Name='WpcMonSvc';Display='Parental Controls';Category='Prescindibles';Risk='BAJO'},
    [PSCustomObject]@{Name='AJRouter';Display='AllJoyn Router Service';Category='Prescindibles';Risk='BAJO'},
    [PSCustomObject]@{Name='MapsBroker';Display='Downloaded Maps Manager';Category='Prescindibles';Risk='BAJO'},
    [PSCustomObject]@{Name='RetailDemo';Display='Retail Demo Service';Category='Prescindibles';Risk='BAJO'},
    [PSCustomObject]@{Name='AppVClient';Display='Microsoft App-V Client';Category='Prescindibles';Risk='BAJO'},
    [PSCustomObject]@{Name='lfsvc';Display='Geolocation Service';Category='Prescindibles';Risk='MEDIO'},
    [PSCustomObject]@{Name='TabletInputService';Display='Touch Keyboard and Handwriting Panel';Category='Prescindibles';Risk='ALTO'}
)

function Show-OptimizeServicesList {
    Write-Header
    Write-Status 'Servicios incluidos en optimizacion Windows 10/11' 'HEAD'
    $i = 1
    foreach ($s in $Script:OptimizeServicesW11) {
        $svc = Get-Service -Name $s.Name -ErrorAction SilentlyContinue
        $status = if ($svc) { "$($svc.Status) / $(Get-StartupTypeFromRegistry $s.Name)" } else { 'No instalado' }
        $color = switch ($s.Risk) { 'ALTO' {'Red'} 'MEDIO' {'Yellow'} default {'Gray'} }
        Write-Host ("  {0,2}. {1,-42} {2,-18} Riesgo: " -f $i, $s.Name, $status) -NoNewline
        Write-Host $s.Risk -ForegroundColor $color
        Write-Host "      $($s.Display) [$($s.Category)]" -ForegroundColor DarkGray
        $i++
    }
    Write-Host ''
    Write-Host '  Riesgo ALTO significa que puede afectar funciones visibles: busqueda, RDP, biometria, teclado tactil, mandos, etc.' -ForegroundColor Yellow
    Pause-Menu
}

function Optimize-WindowsServicesOptional {
    Write-Header
    Write-Status 'Optimizar servicios Windows 10/11' 'HEAD'
    Write-Host '  Esta opcion NO es una reparacion; es optimizacion.' -ForegroundColor Yellow
    Write-Host '  No recomendada en equipos de empresa, portatiles tactiles, equipos con RDP, smartcard, biometria, impresoras especiales, VPN o software corporativo.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Deshabilitar la lista de servicios opcionales?' -Strong)) { return }
    Backup-AllServices | Out-Null
    foreach ($s in $Script:OptimizeServicesW11) {
        $svc = Get-Service -Name $s.Name -ErrorAction SilentlyContinue
        if (-not $svc) { Write-Status "$($s.Name) no instalado" 'SKIP'; continue }
        try {
            if ($svc.Status -eq 'Running') { Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue }
            Set-Service -Name $s.Name -StartupType Disabled -ErrorAction Stop
            Write-Status "$($s.Name) deshabilitado" 'OK'
        } catch { Write-Status "$($s.Name): $($_.Exception.Message)" 'ERROR' }
    }
    Write-Status 'Optimizacion aplicada. Reinicio recomendado.' 'OK'
    Pause-Menu
}

function Restore-ServicesFromBackup {
    Write-Header
    Write-Status 'Restaurar servicios desde backup CSV' 'HEAD'
    $files = Get-ChildItem -Path $Script:BackupDir -Filter 'services_*.csv' -Recurse -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
    if (-not $files) { Write-Status 'No hay backups de servicios.' 'ERROR'; Pause-Menu; return }
    Write-Host '  Backups disponibles:' -ForegroundColor Cyan
    for ($i=0; $i -lt [Math]::Min($files.Count,10); $i++) {
        Write-Host "  [$($i+1)] $($files[$i].FullName)"
    }
    Write-Host '  Selecciona numero: ' -NoNewline -ForegroundColor Yellow
    $sel = Read-Host
    if (-not ($sel -as [int]) -or [int]$sel -lt 1 -or [int]$sel -gt [Math]::Min($files.Count,10)) { Write-Status 'Seleccion no valida.' 'ERROR'; Pause-Menu; return }
    $file = $files[[int]$sel-1].FullName
    if (-not (Confirm-Action "Restaurar StartupType desde $file?" -Strong)) { return }
    $rows = Import-Csv $file
    foreach ($r in $rows) {
        $target = switch ($r.StartType) {
            'Automatic' { 'Automatic' }
            'Manual' { 'Manual' }
            'Disabled' { 'Disabled' }
            default { $null }
        }
        if ($target) { Set-ServiceStartupSafe -Name $r.Name -StartupType $target }
    }
    Write-Status 'Restauracion de servicios finalizada. Reinicio recomendado.' 'OK'
    Pause-Menu
}

function Restore-CriticalServicesDefault {
    Write-Header
    Write-Status 'Restaurar servicios criticos de Windows' 'HEAD'
    if (-not (Confirm-Action 'Restaurar arranque de servicios criticos comunes?' )) { return }
    Backup-AllServices | Out-Null
    $defaults = @(
        @{Name='EventLog';Type='Automatic';Start=$true},
        @{Name='Schedule';Type='Automatic';Start=$true},
        @{Name='RpcSs';Type='Automatic';Start=$true},
        @{Name='DcomLaunch';Type='Automatic';Start=$true},
        @{Name='PlugPlay';Type='Manual';Start=$false},
        @{Name='Winmgmt';Type='Automatic';Start=$true},
        @{Name='BFE';Type='Automatic';Start=$true},
        @{Name='MpsSvc';Type='Automatic';Start=$true},
        @{Name='WinDefend';Type='Automatic';Start=$true},
        @{Name='wuauserv';Type='Manual';Start=$false},
        @{Name='bits';Type='Manual';Start=$false},
        @{Name='cryptsvc';Type='Automatic';Start=$true},
        @{Name='msiserver';Type='Manual';Start=$false},
        @{Name='VSS';Type='Manual';Start=$false},
        @{Name='swprv';Type='Manual';Start=$false},
        @{Name='Spooler';Type='Automatic';Start=$true},
        @{Name='LanmanWorkstation';Type='Automatic';Start=$true},
        @{Name='LanmanServer';Type='Automatic';Start=$true},
        @{Name='Dhcp';Type='Automatic';Start=$true},
        @{Name='Dnscache';Type='Automatic';Start=$true},
        @{Name='NlaSvc';Type='Automatic';Start=$true}
    )
    foreach ($d in $defaults) {
        if ($d.Start) { Set-ServiceStartupSafe -Name $d.Name -StartupType $d.Type -StartAfter }
        else { Set-ServiceStartupSafe -Name $d.Name -StartupType $d.Type }
    }
    Write-Status 'Servicios criticos restaurados a valores habituales.' 'OK'
    Pause-Menu
}

# ==============================================================================
# PERMISOS AVANZADOS
# ==============================================================================
function Reset-FilePermissionsSelectedPath {
    Write-Header
    Write-Status 'Reset avanzado de permisos de archivos' 'HEAD'
    Write-Host '  No se recomienda ejecutarlo sobre C:\ completo salvo caso extremo.' -ForegroundColor Red
    Write-Host '  Usa una ruta concreta: C:\Windows\Temp, C:\ProgramData\MiApp, etc.' -ForegroundColor Yellow
    Write-Host '  Ruta a reparar: ' -NoNewline -ForegroundColor Yellow
    $path = Read-Host
    if (-not $path -or -not (Test-Path $path)) { Write-Status 'Ruta no valida.' 'ERROR'; Pause-Menu; return }
    if (-not (Confirm-Action "Ejecutar icacls /reset /T /C sobre $path ?" -Strong)) { return }
    Invoke-Native -FilePath 'icacls.exe' -Arguments @($path, '/reset', '/T', '/C', '/L') -Description "Reseteando ACL en $path..."
    Pause-Menu
}

# ==============================================================================
# REPARACIONES AGRUPADAS
# ==============================================================================
function Invoke-BasicSafeRepair {
    Write-Header
    Write-Status 'Reparacion basica segura' 'HEAD'
    Write-Host '  Incluye: punto restauracion, backup, temporales, DISM/SFC, red basica, proxy, spooler, MSI, WMI, contadores.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Ejecutar reparacion basica segura?' -Strong)) { return }
    try { Checkpoint-Computer -Description "Reparador Windows Pro Basica $Script:RunStamp" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction SilentlyContinue } catch {}
    Backup-AllServices | Out-Null
    Clear-TemporaryFilesCore
    Invoke-Native -FilePath 'DISM.exe' -Arguments @('/Online','/Cleanup-Image','/RestoreHealth') -Description 'DISM RestoreHealth...'
    Invoke-Native -FilePath 'sfc.exe' -Arguments @('/scannow') -Description 'SFC /scannow...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/flushdns') -Description 'Flush DNS...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('winhttp','reset','proxy') -Description 'Reset proxy WinHTTP...'
    Repair-PrintSpoolerCore
    Repair-MSICore
    Invoke-Native -FilePath 'winmgmt.exe' -Arguments @('/salvagerepository') -Description 'WMI salvage repository...'
    Invoke-Native -FilePath 'lodctr.exe' -Arguments @('/R') -Description 'Lodctr /R...'
    Write-Status 'Reparacion basica finalizada. Reinicio recomendado.' 'OK'
    Pause-Menu
}

function Clear-TemporaryFilesCore {
    $paths = @($env:TEMP,"$env:WINDIR\Temp","$env:LOCALAPPDATA\Temp") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
    foreach ($p in $paths) { Get-ChildItem -Path $p -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
}

function Repair-PrintSpoolerCore {
    Stop-Service -Name Spooler -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "$env:WINDIR\System32\spool\PRINTERS\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "$env:WINDIR\System32\spool\SERVERS\*" -Recurse -Force -ErrorAction SilentlyContinue
    Set-Service -Name Spooler -StartupType Automatic -ErrorAction SilentlyContinue
    Start-Service -Name Spooler -ErrorAction SilentlyContinue
}

function Repair-MSICore {
    Write-Status 'Reparacion MSI / Windows Installer' 'INFO'
    $msiBackupFolder = New-BackupSetFolder -Prefix 'msiserver_registry'
    $msiStamp = Get-NewOperationStamp
    Export-RegistryKey -Key 'HKLM\SYSTEM\CurrentControlSet\Services\msiserver' -Name 'HKLM_SYSTEM_CurrentControlSet_Services_msiserver' -DestinationDirectory $msiBackupFolder -Stamp $msiStamp | Out-Null

    $exitSc = Invoke-Native -FilePath 'sc.exe' -Arguments @('config','msiserver','start=','demand') -Description 'Config msiserver manual...' 
    if ($exitSc -eq 5) {
        Write-Status 'sc.exe devolvio acceso denegado. Intentando correccion por registro...' 'WARN'
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add','HKLM\SYSTEM\CurrentControlSet\Services\msiserver','/v','Start','/t','REG_DWORD','/d','3','/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add','HKLM\SYSTEM\CurrentControlSet\Services\msiserver','/v','Type','/t','REG_DWORD','/d','16','/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add','HKLM\SYSTEM\CurrentControlSet\Services\msiserver','/v','ErrorControl','/t','REG_DWORD','/d','1','/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add','HKLM\SYSTEM\CurrentControlSet\Services\msiserver','/v','ImagePath','/t','REG_EXPAND_SZ','/d','%SystemRoot%\System32\msiexec.exe /V','/f') | Out-Null
        Invoke-Native -FilePath 'reg.exe' -Arguments @('add','HKLM\SYSTEM\CurrentControlSet\Services\msiserver','/v','ObjectName','/t','REG_SZ','/d','LocalSystem','/f') | Out-Null
    }

    Stop-Service -Name msiserver -Force -ErrorAction SilentlyContinue

    $system32MsiExec = Join-Path $env:WINDIR 'System32\msiexec.exe'
    $syswow64MsiExec = Join-Path $env:WINDIR 'SysWOW64\msiexec.exe'
    $system32MsiDll = Join-Path $env:WINDIR 'System32\msi.dll'
    $syswow64MsiDll = Join-Path $env:WINDIR 'SysWOW64\msi.dll'

    if (Test-Path $system32MsiExec) {
        Invoke-Native -FilePath $system32MsiExec -Arguments @('/unregister') -Description 'MSI unregister System32...' | Out-Null
        Invoke-Native -FilePath $system32MsiExec -Arguments @('/regserver') -Description 'MSI regserver System32...' | Out-Null
    }
    if (Test-Path $system32MsiDll) {
        Invoke-Native -FilePath 'regsvr32.exe' -Arguments @('/s', $system32MsiDll) -Description 'Registrando msi.dll System32...' | Out-Null
    }
    if (Test-Path $syswow64MsiExec) {
        Invoke-Native -FilePath $syswow64MsiExec -Arguments @('/unregister') -Description 'MSI unregister SysWOW64...' | Out-Null
        Invoke-Native -FilePath $syswow64MsiExec -Arguments @('/regserver') -Description 'MSI regserver SysWOW64...' | Out-Null
    }
    if (Test-Path $syswow64MsiDll) {
        Invoke-Native -FilePath 'regsvr32.exe' -Arguments @('/s', $syswow64MsiDll) -Description 'Registrando msi.dll SysWOW64...' | Out-Null
    }

    Start-Service -Name msiserver -ErrorAction SilentlyContinue
}

# ==============================================================================
# HERRAMIENTAS DE RED
# ==============================================================================
function Get-DefaultGatewayIPv4 {
    try {
        $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
            Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' } |
            Sort-Object RouteMetric, InterfaceMetric |
            Select-Object -First 1
        if ($route) { return [string]$route.NextHop }
    } catch {}

    try {
        $cfg = Get-NetIPConfiguration -ErrorAction Stop |
            Where-Object { $_.IPv4DefaultGateway -and $_.IPv4DefaultGateway.NextHop } |
            Select-Object -First 1
        if ($cfg) { return [string]$cfg.IPv4DefaultGateway.NextHop }
    } catch {}
    return ''
}

function Show-NetworkAdaptersSummary {
    Write-Header
    Write-Status 'Consultar adaptadores de red' 'HEAD'
    try {
        Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
            $mac = if ($_.MacAddress) { $_.MacAddress } else { '-' }
            Write-Host ("  {0,-30} {1,-13} {2,-12} MAC: {3}" -f $_.Name, $_.Status, $_.LinkSpeed, $mac) -ForegroundColor White
        }
        Write-Host ''
        Write-Host '  Configuracion IP resumida:' -ForegroundColor Cyan
        Get-NetIPConfiguration -ErrorAction Stop | Sort-Object InterfaceAlias | ForEach-Object {
            $ipv4 = ($_.IPv4Address | Select-Object -ExpandProperty IPAddress -ErrorAction SilentlyContinue) -join ', '
            $gw = if ($_.IPv4DefaultGateway) { ($_.IPv4DefaultGateway | Select-Object -ExpandProperty NextHop -ErrorAction SilentlyContinue) -join ', ' } else { '' }
            $dns = ($_.DNSServer.ServerAddresses -join ', ')
            Write-Host "  $($_.InterfaceAlias)" -ForegroundColor Yellow
            Write-Host "     IPv4: $ipv4" -ForegroundColor DarkGray
            Write-Host "     Gateway: $gw" -ForegroundColor DarkGray
            Write-Host "     DNS: $dns" -ForegroundColor DarkGray
        }
    } catch {
        Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','show','interface') -Description 'Listado de interfaces con netsh...'
    }
    Pause-Menu
}

function Show-NetworkFullConfig {
    Write-Header
    Write-Status 'Informacion completa de red: ipconfig /all' 'HEAD'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/all')
    Pause-Menu
}

function Read-NetworkAdapterName {
    param([string]$Prompt = 'Nombre exacto del adaptador')
    Write-Host ''
    Write-Host '  Adaptadores disponibles:' -ForegroundColor Cyan
    try {
        Get-NetAdapter -ErrorAction Stop | Sort-Object Name | ForEach-Object {
            Write-Host ("  - {0}  [{1}, {2}]" -f $_.Name, $_.Status, $_.LinkSpeed) -ForegroundColor White
        }
    } catch {
        Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','show','interface') | Out-Null
    }
    Write-Host ''
    Write-Host "  $($Prompt): " -NoNewline -ForegroundColor Yellow
    return (Read-Host).Trim()
}

function Enable-DHCPForAdapter {
    Write-Header
    Write-Status 'Habilitar DHCP en un adaptador' 'HEAD'
    $name = Read-NetworkAdapterName -Prompt 'Escribe el nombre exacto del adaptador, por ejemplo Ethernet o Wi-Fi'
    if ([string]::IsNullOrWhiteSpace($name)) { Write-Status 'No se ha indicado adaptador.' 'ERROR'; Pause-Menu; return }
    if (-not (Confirm-Action "Habilitar DHCP de IP y DNS en '$name'?")) { return }
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','ip','set','address',"name=$name",'source=dhcp') -Description "Habilitando DHCP de IP en $name..."
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','ip','set','dns',"name=$name",'source=dhcp') -Description "Habilitando DHCP de DNS en $name..."
    Write-Status 'DHCP aplicado. Puede tardar unos segundos en obtener IP.' 'OK'
    Pause-Menu
}

function Release-IPInteractive {
    Write-Header
    Write-Status 'Liberar IP' 'HEAD'
    $name = Read-NetworkAdapterName -Prompt 'Nombre del adaptador o deja vacio para todos'
    if ([string]::IsNullOrWhiteSpace($name)) {
        if (-not (Confirm-Action 'Liberar IP en todos los adaptadores?')) { return }
        Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/release') -Description 'Liberando IP en todos los adaptadores...'
    } else {
        if (-not (Confirm-Action "Liberar IP en '$name'?")) { return }
        Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/release', $name) -Description "Liberando IP en $name..."
    }
    Pause-Menu
}

function Renew-IPInteractive {
    Write-Header
    Write-Status 'Renovar IP' 'HEAD'
    $name = Read-NetworkAdapterName -Prompt 'Nombre del adaptador o deja vacio para todos'
    if ([string]::IsNullOrWhiteSpace($name)) {
        if (-not (Confirm-Action 'Renovar IP en todos los adaptadores?')) { return }
        Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/renew') -Description 'Renovando IP en todos los adaptadores...'
    } else {
        if (-not (Confirm-Action "Renovar IP en '$name'?")) { return }
        Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/renew', $name) -Description "Renovando IP en $name..."
    }
    Pause-Menu
}

function Flush-DNSCacheTool {
    Write-Header
    Write-Status 'Limpiar cache DNS' 'HEAD'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/flushdns') -Description 'Vaciando cache DNS...'
    Pause-Menu
}

function Reset-NetworkAdapterDHCPRenewDNS {
    Write-Header
    Write-Status 'Reseteo rapido de red: DHCP + release + renew + DNS' 'HEAD'
    Write-Host '  Esta herramienta viene de la idea del BAT RenobarIP, integrada ahora en PowerShell.' -ForegroundColor DarkGray
    Write-Host '  Ojo: si el equipo usa IP fija, esta opcion la cambiara a DHCP.' -ForegroundColor Yellow
    $name = Read-NetworkAdapterName -Prompt 'Nombre exacto del adaptador principal'
    if ([string]::IsNullOrWhiteSpace($name)) { Write-Status 'No se ha indicado adaptador.' 'ERROR'; Pause-Menu; return }
    if (-not (Confirm-Action "Aplicar DHCP + release + renew + flushdns sobre '$name'?" -Strong)) { return }

    Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','ip','set','address',"name=$name",'source=dhcp') -Description '1/5 Habilitando DHCP para IP...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('interface','ip','set','dns',"name=$name",'source=dhcp') -Description '2/5 Habilitando DHCP para DNS...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/release', $name) -Description '3/5 Liberando IP...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/renew', $name) -Description '4/5 Renovando IP...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/flushdns') -Description '5/5 Limpiando cache DNS...'
    Write-Status 'Reseteo rapido de red completado.' 'OK'
    Pause-Menu
}

function Reset-WinsockTcpIpDeepTool {
    Write-Header
    Write-Status 'Restablecer Winsock y TCP/IP' 'HEAD'
    Write-Host '  Reparacion profunda de red. Requiere reiniciar para aplicar completamente.' -ForegroundColor Yellow
    Write-Host '  En equipos con VPN, IP fija, software de filtrado o adaptadores virtuales puede requerir reconfiguracion.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Ejecutar reset de Winsock, IPv4, IPv6, DNS y WinHTTP?' -Strong)) { return }
    $resetLog = Join-Path $Script:LogDir "netsh_ip_reset_$($Script:RunStamp).txt"
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('winsock','reset') -Description 'Restableciendo Winsock...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ip','reset', $resetLog) -Description 'Restableciendo TCP/IP...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ipv4','reset') -Description 'Restableciendo IPv4...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('int','ipv6','reset') -Description 'Restableciendo IPv6...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/flushdns') -Description 'Limpiando DNS...'
    Invoke-Native -FilePath 'netsh.exe' -Arguments @('winhttp','reset','proxy') -Description 'Reseteando proxy WinHTTP...'
    Write-Status "Proceso completado. Log TCP/IP: $resetLog" 'OK'
    Write-Status 'Reinicio recomendado.' 'WARN'
    Pause-Menu
}

function Test-NetworkConnectivityTool {
    Write-Header
    Write-Status 'Diagnostico de conectividad' 'HEAD'
    $targets = New-Object System.Collections.Generic.List[object]
    $gw = Get-DefaultGatewayIPv4
    if ($gw) { $targets.Add([PSCustomObject]@{Name='Gateway local';Target=$gw;DnsTest=$false}) | Out-Null }
    else { Write-Status 'No se ha detectado gateway IPv4 por defecto.' 'WARN' }
    $targets.Add([PSCustomObject]@{Name='DNS Google';Target='8.8.8.8';DnsTest=$false}) | Out-Null
    $targets.Add([PSCustomObject]@{Name='DNS Cloudflare';Target='1.1.1.1';DnsTest=$false}) | Out-Null
    $targets.Add([PSCustomObject]@{Name='Resolucion DNS google.com';Target='google.com';DnsTest=$true}) | Out-Null

    $ok = 0; $fail = 0
    foreach ($t in $targets) {
        Write-Status "Probando $($t.Name): $($t.Target)" 'INFO'
        try {
            $result = Test-Connection -ComputerName $t.Target -Count 2 -Quiet -ErrorAction Stop
            if ($result) { $ok++; Write-Status "$($t.Target) responde" 'OK' }
            else { $fail++; Write-Status "$($t.Target) no responde" 'WARN' }
        } catch {
            $fail++; Write-Status "$($t.Target) fallo: $($_.Exception.Message)" 'WARN'
        }
    }

    Write-Host ''
    if ($fail -eq 0) { Write-Status "Resultado: $ok OK / $fail fallos. Conexion correcta." 'OK' }
    elseif ($fail -lt 3) { Write-Status "Resultado: $ok OK / $fail fallos. Conexion parcial; revisar DNS/gateway." 'WARN' }
    else { Write-Status "Resultado: $ok OK / $fail fallos. Posible problema serio de red." 'ERROR' }
    Pause-Menu
}

function Show-RoutingTableTool {
    Write-Header
    Write-Status 'Ver rutas, DNS y configuracion IP' 'HEAD'
    Invoke-Native -FilePath 'route.exe' -Arguments @('print') -Description 'Tabla de rutas...'
    Invoke-Native -FilePath 'ipconfig.exe' -Arguments @('/displaydns') -Description 'Cache DNS actual...'
    Pause-Menu
}



# ==============================================================================
# LIMPIEZA DE DATOS DEL REPARADOR
# ==============================================================================
function Get-FolderSizeBytes {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path $Path)) { return 0 }
    try {
        $sum = 0
        Get-ChildItem -Path $Path -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
            if (-not $_.PSIsContainer) { $sum += [int64]$_.Length }
        }
        return $sum
    } catch { return 0 }
}

function Format-BytesReadable {
    param([Int64]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N2} KB' -f ($Bytes / 1KB)) }
    return "$Bytes B"
}

function Show-RepairDataUsage {
    Write-Header
    Write-Status 'Uso de carpetas del reparador' 'HEAD'
    $items = @(
        @{Name='Logs'; Path=$Script:LogDir},
        @{Name='Backups'; Path=$Script:BackupDir},
        @{Name='Soporte'; Path=$Script:SupportDir}
    )
    foreach ($item in $items) {
        $path = $item.Path
        $count = 0
        if (Test-Path $path) { $count = @(Get-ChildItem -Path $path -Force -ErrorAction SilentlyContinue).Count }
        $size = Format-BytesReadable -Bytes (Get-FolderSizeBytes -Path $path)
        Write-Host ("  {0,-10} {1,10}  Elementos: {2,-5} Ruta: {3}" -f $item.Name, $size, $count, $path) -ForegroundColor Gray
        Write-Log ("Uso {0}: {1}; Elementos={2}; Ruta={3}" -f $item.Name, $size, $count, $path)
    }
    Pause-Menu
}

function Read-RetentionDays {
    param(
        [Parameter(Mandatory=$true)][string]$Label,
        [int]$DefaultDays = 30,
        [int]$MinimumDays = 0
    )
    Write-Host ''
    Write-Host "  Dias a conservar para $($Label) [$DefaultDays]: " -ForegroundColor Cyan -NoNewline
    $raw = Read-Host
    if ([string]::IsNullOrWhiteSpace($raw)) { return $DefaultDays }
    $value = 0
    if (-not [int]::TryParse($raw, [ref]$value)) {
        Write-Status "Valor no valido. Se usara $DefaultDays dias." 'WARN'
        return $DefaultDays
    }
    if ($value -lt $MinimumDays) {
        Write-Status "Valor demasiado bajo. Se usara $MinimumDays dias." 'WARN'
        return $MinimumDays
    }
    return $value
}

function Remove-OldRepairItems {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][int]$DaysToKeep,
        [string]$Label = 'elementos',
        [string[]]$IncludeExtensions = @(),
        [switch]$DirectoriesOnly,
        [switch]$FilesOnly
    )
    if (-not (Test-Path $Path)) {
        Write-Status "No existe la ruta: $Path" 'SKIP'
        return
    }
    $cutoff = (Get-Date).AddDays(-1 * $DaysToKeep)
    $items = @(Get-ChildItem -Path $Path -Force -ErrorAction SilentlyContinue | Where-Object {
        $_.LastWriteTime -lt $cutoff
    })
    if ($DirectoriesOnly) { $items = @($items | Where-Object { $_.PSIsContainer }) }
    if ($FilesOnly) { $items = @($items | Where-Object { -not $_.PSIsContainer }) }
    if ($IncludeExtensions.Count -gt 0) {
        $items = @($items | Where-Object { $_.PSIsContainer -or ($IncludeExtensions -contains $_.Extension.ToLowerInvariant()) })
    }
    $items = @($items | Where-Object { $_.FullName -ne $Script:LogFile })

    if ($items.Count -eq 0) {
        Write-Status "No hay $Label antiguos para limpiar." 'OK'
        return
    }

    $bytes = 0
    foreach ($item in $items) {
        if ($item.PSIsContainer) { $bytes += Get-FolderSizeBytes -Path $item.FullName }
        else { $bytes += [int64]$item.Length }
    }
    Write-Host ''
    Write-Host "  Se eliminaran $($items.Count) $Label con mas de $DaysToKeep dias. Espacio aproximado: $(Format-BytesReadable -Bytes $bytes)" -ForegroundColor Yellow
    foreach ($item in $items | Select-Object -First 15) {
        Write-Host "   - $($item.Name)" -ForegroundColor DarkGray
    }
    if ($items.Count -gt 15) { Write-Host "   ... y $($items.Count - 15) mas" -ForegroundColor DarkGray }

    if (-not (Confirm-Action "Eliminar $Label antiguos?" -Strong)) {
        Write-Status "Limpieza de $Label cancelada." 'SKIP'
        return
    }

    $deleted = 0
    $failed = 0
    foreach ($item in $items) {
        try {
            Remove-Item -Path $item.FullName -Recurse -Force -ErrorAction Stop
            $deleted++
        } catch {
            Write-Status "No se pudo borrar $($item.FullName): $($_.Exception.Message)" 'WARN'
            $failed++
        }
    }
    Write-Status "Limpieza de $Label finalizada. Eliminados: $deleted / Fallos: $failed" 'OK'
}

function Clear-OldRepairLogs {
    Write-Header
    Write-Status 'Limpiar logs antiguos del reparador' 'HEAD'
    $days = Read-RetentionDays -Label 'logs y diagnosticos' -DefaultDays 30 -MinimumDays 1
    Remove-OldRepairItems -Path $Script:LogDir -DaysToKeep $days -Label 'logs/diagnosticos' -IncludeExtensions @('.log','.txt') -FilesOnly
    Pause-Menu
}

function Clear-OldRepairBackups {
    Write-Header
    Write-Status 'Limpiar backups antiguos del reparador' 'HEAD'
    Write-Host '  Esta accion borra carpetas/archivos antiguos de Backups. Conserva los recientes por defecto.' -ForegroundColor Yellow
    $days = Read-RetentionDays -Label 'backups' -DefaultDays 60 -MinimumDays 1
    Remove-OldRepairItems -Path $Script:BackupDir -DaysToKeep $days -Label 'backups'
    Pause-Menu
}

function Clear-OldSupportPackages {
    Write-Header
    Write-Status 'Limpiar paquetes de soporte antiguos' 'HEAD'
    $days = Read-RetentionDays -Label 'paquetes de soporte' -DefaultDays 30 -MinimumDays 1
    Remove-OldRepairItems -Path $Script:SupportDir -DaysToKeep $days -Label 'paquetes de soporte'
    Pause-Menu
}

function Clear-OldRepairDataAll {
    Write-Header
    Write-Status 'Limpieza completa de datos antiguos del reparador' 'HEAD'
    Write-Host '  Limpia datos antiguos generados por esta herramienta, no documentos del usuario.' -ForegroundColor Yellow
    Write-Host '  Podras elegir cuantos dias conservar para cada bloque.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Continuar con la limpieza de datos antiguos del reparador?')) { return }
    $logDays = Read-RetentionDays -Label 'logs y diagnosticos' -DefaultDays 30 -MinimumDays 1
    $backupDays = Read-RetentionDays -Label 'backups' -DefaultDays 60 -MinimumDays 1
    $supportDays = Read-RetentionDays -Label 'paquetes de soporte' -DefaultDays 30 -MinimumDays 1
    Remove-OldRepairItems -Path $Script:LogDir -DaysToKeep $logDays -Label 'logs/diagnosticos' -IncludeExtensions @('.log','.txt') -FilesOnly
    Remove-OldRepairItems -Path $Script:BackupDir -DaysToKeep $backupDays -Label 'backups'
    Remove-OldRepairItems -Path $Script:SupportDir -DaysToKeep $supportDays -Label 'paquetes de soporte'
    Write-Status 'Limpieza completa de datos antiguos finalizada.' 'OK'
    Pause-Menu
}

# ==============================================================================
# PAQUETE DE SOPORTE
# ==============================================================================
function Save-CommandOutputToFile {
    param(
        [Parameter(Mandatory=$true)][string]$FilePath,
        [Parameter(Mandatory=$true)][string]$Command,
        [string[]]$Arguments = @()
    )
    try {
        $header = @(
            "CMD> $Command $($Arguments -join ' ')",
            "Fecha: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
            '------------------------------------------------------------',
            ''
        )
        Set-Content -Path $FilePath -Value $header -Encoding UTF8 -Force
        $output = & $Command @Arguments 2>&1
        foreach ($item in @($output)) {
            $text = ([string]$item -replace "`0", '').TrimEnd()
            if (-not [string]::IsNullOrWhiteSpace($text)) {
                Add-Content -Path $FilePath -Value $text -Encoding UTF8
            }
        }
    } catch {
        Set-Content -Path $FilePath -Value "ERROR ejecutando $Command : $($_.Exception.Message)" -Encoding UTF8 -Force
    }
}

function New-SupportPackage {
    Write-Header
    Write-Status 'Generando paquete para soporte tecnico' 'HEAD'
    Write-Host '  Se recogera informacion tecnica basica: diagnostico, red, servicios, eventos y logs recientes.' -ForegroundColor Yellow
    Write-Host '  No incluye por defecto backups completos del registro para evitar meter datos innecesarios.' -ForegroundColor Yellow
    if (-not (Confirm-Action 'Generar paquete ZIP para soporte?')) { return }

    $stamp = Get-NewOperationStamp
    $supportRoot = $Script:SupportDir
    if (-not (Test-Path $supportRoot)) { New-Item -Path $supportRoot -ItemType Directory -Force | Out-Null }

    $safeComputer = ($env:COMPUTERNAME -replace '[^a-zA-Z0-9_.-]', '_')
    $workDir = Join-Path $supportRoot "soporte_$safeComputer`_$stamp"
    New-Item -Path $workDir -ItemType Directory -Force | Out-Null
    Write-Status "Carpeta temporal de soporte: $workDir" 'INFO'

    try {
        $summary = @(
            'REPARADOR WINDOWS PRO - PAQUETE DE SOPORTE',
            "Fecha: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
            "Equipo: $env:COMPUTERNAME",
            "Usuario: $env:USERNAME",
            "PowerShell: $($PSVersionTable.PSVersion)",
            "Script: $($Script:AppName) v$($Script:Version)",
            "Log actual: $($Script:LogFile)",
            ''
        )
        Set-Content -Path (Join-Path $workDir '00_resumen.txt') -Value $summary -Encoding UTF8 -Force

        # Diagnostico resumido reutilizando las mismas comprobaciones clave, sin abrir ventanas.
        $diag = New-Object System.Collections.Generic.List[string]
        function Add-SupportLine([string]$Text = '') { $diag.Add($Text) | Out-Null }
        Add-SupportLine 'REPARADOR WINDOWS PRO - DIAGNOSTICO SOPORTE'
        Add-SupportLine "Fecha: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
        Add-SupportLine "Equipo: $env:COMPUTERNAME"
        Add-SupportLine "Administrador: $(Test-IsAdmin)"
        Add-SupportLine ''
        try {
            $os = Get-CimInstance Win32_OperatingSystem
            Add-SupportLine '--- SISTEMA ---'
            Add-SupportLine "Sistema: $($os.Caption)"
            Add-SupportLine "Version: $($os.Version)"
            Add-SupportLine "Build: $($os.BuildNumber)"
            Add-SupportLine "Arquitectura: $($os.OSArchitecture)"
            Add-SupportLine "Ultimo arranque: $(Format-CimDate $os.LastBootUpTime)"
            Add-SupportLine ''
        } catch { Add-SupportLine "No se pudo leer sistema: $($_.Exception.Message)" }

        Add-SupportLine '--- WINDOWS UPDATE / BITS / USOSVC ---'
        try {
            foreach ($h in @(Get-WindowsUpdateServiceHealth)) {
                Add-SupportLine ("{0,-13} Estado={1,-12} Inicio={2,-10} Problemas={3}" -f $h.Name, $h.Status, $h.StartupType, $(if ($h.HasIssue) { $h.Issues } else { 'No detectados' }))
                Add-SupportLine "  ImagePath: $($h.ImagePath)"
                Add-SupportLine "  EXE: $($h.ExecutablePath) | Existe: $($h.ExecutableExists)"
                if ($h.ServiceDll) { Add-SupportLine "  ServiceDll: $($h.ServiceDllPath) | Existe: $($h.ServiceDllExists)" }
            }
        } catch { Add-SupportLine "No se pudo leer Windows Update: $($_.Exception.Message)" }
        Add-SupportLine ''

        Add-SupportLine '--- REINICIO PENDIENTE ---'
        $pending = $false
        foreach ($rk in @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired',
            'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
        )) {
            if ($rk -like '*Session Manager') {
                $p = Get-ItemProperty -Path $rk -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
                if ($p) { Add-SupportLine "Pendiente: $rk\PendingFileRenameOperations"; $pending = $true }
            } elseif (Test-Path $rk) { Add-SupportLine "Pendiente: $rk"; $pending = $true }
        }
        if (-not $pending) { Add-SupportLine 'No detectado.' }

        $diag | Set-Content -Path (Join-Path $workDir '01_diagnostico_soporte.txt') -Encoding UTF8 -Force

        Save-CommandOutputToFile -FilePath (Join-Path $workDir '02_systeminfo.txt') -Command 'systeminfo.exe'
        Save-CommandOutputToFile -FilePath (Join-Path $workDir '03_ipconfig_all.txt') -Command 'ipconfig.exe' -Arguments @('/all')
        Save-CommandOutputToFile -FilePath (Join-Path $workDir '04_route_print.txt') -Command 'route.exe' -Arguments @('print')
        Save-CommandOutputToFile -FilePath (Join-Path $workDir '05_netsh_winhttp_proxy.txt') -Command 'netsh.exe' -Arguments @('winhttp','show','proxy')
        Save-CommandOutputToFile -FilePath (Join-Path $workDir '06_sc_query_wuauserv_bits_usosvc.txt') -Command 'cmd.exe' -Arguments @('/c','sc query wuauserv & sc query bits & sc query UsoSvc & sc query DoSvc & sc query cryptsvc')

        try { Get-CimInstance Win32_Service | Sort-Object Name | Export-Csv -Path (Join-Path $workDir '07_servicios.csv') -NoTypeInformation -Encoding UTF8 } catch {}
        try { Get-WindowsUpdateServiceHealth | Export-Csv -Path (Join-Path $workDir '08_windows_update_health.csv') -NoTypeInformation -Encoding UTF8 } catch {}
        try { Get-OrphanServiceCandidates | Export-Csv -Path (Join-Path $workDir '09_servicios_huerfanos.csv') -NoTypeInformation -Encoding UTF8 } catch {}
        try { Get-NetAdapter | Export-Csv -Path (Join-Path $workDir '10_adaptadores_red.csv') -NoTypeInformation -Encoding UTF8 } catch {}
        try { Get-NetIPConfiguration | Format-List * | Out-File -FilePath (Join-Path $workDir '11_configuracion_ip.txt') -Encoding UTF8 } catch {}
        try {
            $lastBootSupport = Get-SystemLastBootTimeSafe
            Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=$lastBootSupport} -MaxEvents 80 -ErrorAction Stop |
                Select-Object TimeCreated, Id, ProviderName, LevelDisplayName, Message |
                Export-Csv -Path (Join-Path $workDir '12_eventos_sistema_desde_ultimo_arranque.csv') -NoTypeInformation -Encoding UTF8
        } catch {}
        try {
            Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2; StartTime=(Get-Date).AddHours(-72)} -MaxEvents 80 -ErrorAction Stop |
                Select-Object TimeCreated, Id, ProviderName, LevelDisplayName, Message |
                Export-Csv -Path (Join-Path $workDir '13_eventos_sistema_ultimas_72h.csv') -NoTypeInformation -Encoding UTF8
        } catch {}

        $logsDest = Join-Path $workDir 'logs_recientes'
        New-Item -Path $logsDest -ItemType Directory -Force | Out-Null
        Get-ChildItem -Path $Script:LogDir -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 10 |
            ForEach-Object { Copy-Item -Path $_.FullName -Destination $logsDest -Force -ErrorAction SilentlyContinue }

        $zipPath = Join-Path $supportRoot "soporte_$safeComputer`_$stamp.zip"
        if (Test-Path $zipPath) { Remove-Item $zipPath -Force -ErrorAction SilentlyContinue }
        Compress-Archive -Path (Join-Path $workDir '*') -DestinationPath $zipPath -Force
        Write-Status "Paquete de soporte generado: $zipPath" 'OK'
        Invoke-Item $supportRoot
    } catch {
        Write-Status "Error generando paquete de soporte: $($_.Exception.Message)" 'ERROR'
    }
    Pause-Menu
}

# ==============================================================================
# MENUS
# ==============================================================================
function Read-MenuChoice {
    param([string]$Prompt = 'Selecciona opcion')
    Write-Host ''
    Write-Host "  $($Prompt): " -NoNewline -ForegroundColor White
    return (Read-Host).Trim()
}

function Show-MainMenu {
    Write-Header
    Write-Host '  1  - Comprobadores / diagnostico' -ForegroundColor Cyan
    Write-Host '  2  - Seguridad previa / backups' -ForegroundColor Cyan
    Write-Host '  3  - Reparadores de Windows' -ForegroundColor Green
    Write-Host '  4  - Herramientas de red' -ForegroundColor Green
    Write-Host '  5  - Limpieza y mantenimiento' -ForegroundColor Yellow
    Write-Host '  6  - Servicios y optimizacion' -ForegroundColor Magenta
    Write-Host '  7  - Avanzado / permisos / acciones delicadas' -ForegroundColor Red
    Write-Host '  8  - Generar paquete para soporte' -ForegroundColor Cyan
    Write-Host '  9  - Reiniciar equipo' -ForegroundColor Yellow
    Write-Host ''
    Write-Host '  0  - Salir' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host "  Logs: $Script:LogDir" -ForegroundColor DarkGray
    Write-Host "  Backups: $Script:BackupDir" -ForegroundColor DarkGray
    Write-Host '  Nota: cada opcion muestra ayuda antes de ejecutarse.' -ForegroundColor DarkGray
    return (Read-MenuChoice)
}

function Show-CheckersMenu {
    do {
        Write-Header
        Write-Host '  COMPROBADORES / DIAGNOSTICO' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  1 - Diagnostico general del sistema' -ForegroundColor Cyan
        Write-Host '  2 - Diagnostico profundo Windows Update / BITS / UsoSvc' -ForegroundColor Cyan
        Write-Host '  3 - Comprobacion ligera de disco: chkdsk /scan + SMART' -ForegroundColor Cyan
        Write-Host '  4 - Diagnostico de conectividad de red' -ForegroundColor Cyan
        Write-Host '  5 - Consultar adaptadores e IP resumida' -ForegroundColor Cyan
        Write-Host '  6 - Informacion completa de red: ipconfig /all' -ForegroundColor Cyan
        Write-Host '  7 - Comprobar servicios _bkp / backup sospechosos' -ForegroundColor Yellow
        Write-Host '  8 - Comprobar servicios huerfanos / rutas no encontradas' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1' { Invoke-MenuAction -HelpKey 'check.diagnostic' -Action { New-SystemDiagnosticReport } }
            '2' { Invoke-MenuAction -HelpKey 'check.wu.deep' -Action { Test-WindowsUpdateServiceDefinitions } }
            '3' { Invoke-MenuAction -HelpKey 'check.disk.light' -Action { Test-AndRepairDiskLight } }
            '4' { Invoke-MenuAction -HelpKey 'check.network' -Action { Test-NetworkConnectivityTool } }
            '5' { Invoke-MenuAction -HelpKey 'check.net.adapters' -Action { Show-NetworkAdaptersSummary } }
            '6' { Invoke-MenuAction -HelpKey 'check.net.full' -Action { Show-NetworkFullConfig } }
            '7' { Invoke-MenuAction -HelpKey 'check.backup.stubs' -Action { Show-BackupServiceStubs } }
            '8' { Invoke-MenuAction -HelpKey 'check.orphans' -Action { Show-OrphanServiceCandidates } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-SafetyMenu {
    do {
        Write-Header
        Write-Host '  SEGURIDAD PREVIA / BACKUPS' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  1 - Crear punto de restauracion' -ForegroundColor Cyan
        Write-Host '  2 - Backup de registro y servicios' -ForegroundColor Cyan
        Write-Host '  3 - Backup solo de servicios' -ForegroundColor Cyan
        Write-Host '  4 - Backup claves Windows Update / BITS / UsoSvc' -ForegroundColor Cyan
        Write-Host '  5 - Generar paquete para soporte' -ForegroundColor Cyan
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1' { Invoke-MenuAction -HelpKey 'safety.restore' -Action { New-SystemRestorePointSafe } }
            '2' { Invoke-MenuAction -HelpKey 'safety.backup.registry' -Action { Backup-ImportantRegistry } }
            '3' { Invoke-MenuAction -HelpKey 'safety.backup.services' -Action { Write-Header; Backup-AllServices | Out-Null; Pause-Menu } }
            '4' { Invoke-MenuAction -HelpKey 'safety.backup.wu' -Action { Write-Header; Backup-WindowsUpdateServiceRegistry; Pause-Menu } }
            '5' { Invoke-MenuAction -HelpKey 'support.package' -Action { New-SupportPackage } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-RepairersMenu {
    do {
        Write-Header
        Write-Host '  REPARADORES DE WINDOWS' -ForegroundColor Green
        Write-Host ''
        Write-Host '  1  - Reparacion basica segura recomendada' -ForegroundColor Green
        Write-Host '  2  - Reparar archivos del sistema: DISM + SFC' -ForegroundColor Green
        Write-Host '  3  - Reparar Windows Update' -ForegroundColor Green
        Write-Host '  4  - Reparacion avanzada servicios Windows Update' -ForegroundColor Yellow
        Write-Host '  5  - Reparar MSI / Windows Installer' -ForegroundColor Green
        Write-Host '  6  - Reparar WMI' -ForegroundColor Green
        Write-Host '  7  - Reparar contadores de rendimiento' -ForegroundColor Green
        Write-Host '  8  - Reparar VSS / instantaneas' -ForegroundColor Green
        Write-Host '  9  - Reparar impresora / cola de impresion' -ForegroundColor Green
        Write-Host '  10 - Reparar asociaciones de archivos' -ForegroundColor Yellow
        Write-Host '  11 - Reparar iconos y miniaturas' -ForegroundColor Yellow
        Write-Host '  12 - Restaurar archivo hosts' -ForegroundColor Yellow
        Write-Host '  13 - Firewall + Defender + UAC' -ForegroundColor Yellow
        Write-Host '  14 - Eliminar politicas comunes de infecciones' -ForegroundColor Yellow
        Write-Host '  15 - Reparar Microsoft Store / Apps' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1'  { Invoke-MenuAction -HelpKey 'repair.basic' -Action { Invoke-BasicSafeRepair } }
            '2'  { Invoke-MenuAction -HelpKey 'repair.systemfiles' -Action { Repair-SystemFiles } }
            '3'  { Invoke-MenuAction -HelpKey 'repair.wu' -Action { Reset-WindowsUpdateSafe } }
            '4'  { Invoke-MenuAction -HelpKey 'repair.wu.advanced' -Action { Repair-WindowsUpdateServiceDefinitions } }
            '5'  { Invoke-MenuAction -HelpKey 'repair.msi' -Action { Repair-WindowsInstallerMSI } }
            '6'  { Invoke-MenuAction -HelpKey 'repair.wmi' -Action { Repair-WMIRepository } }
            '7'  { Invoke-MenuAction -HelpKey 'repair.perfcounters' -Action { Repair-PerformanceCounters } }
            '8'  { Invoke-MenuAction -HelpKey 'repair.vss' -Action { Repair-VSSService } }
            '9'  { Invoke-MenuAction -HelpKey 'repair.spooler' -Action { Repair-PrintSpooler } }
            '10' { Invoke-MenuAction -HelpKey 'repair.assoc' -Action { Repair-FileAssociationsBasic } }
            '11' { Invoke-MenuAction -HelpKey 'repair.icons' -Action { Repair-IconCache } }
            '12' { Invoke-MenuAction -HelpKey 'repair.hosts' -Action { Restore-HostsFileDefault } }
            '13' { Invoke-MenuAction -HelpKey 'repair.security' -Action { Repair-FirewallDefenderUAC } }
            '14' { Invoke-MenuAction -HelpKey 'repair.policies' -Action { Remove-PoliciesSetByInfections } }
            '15' { Invoke-MenuAction -HelpKey 'repair.store' -Action { Repair-MicrosoftStoreApps } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-NetworkToolsMenu {
    do {
        Write-Header
        Write-Host '  HERRAMIENTAS DE RED' -ForegroundColor Green
        Write-Host ''
        Write-Host '  1 - Consultar adaptadores e IP resumida' -ForegroundColor Cyan
        Write-Host '  2 - Informacion completa: ipconfig /all' -ForegroundColor Cyan
        Write-Host '  3 - Habilitar DHCP en un adaptador' -ForegroundColor Green
        Write-Host '  4 - Liberar IP' -ForegroundColor Green
        Write-Host '  5 - Renovar IP' -ForegroundColor Green
        Write-Host '  6 - Limpiar cache DNS' -ForegroundColor Green
        Write-Host '  7 - Reseteo rapido: DHCP + release + renew + DNS' -ForegroundColor Yellow
        Write-Host '  8 - Restablecer Winsock y TCP/IP profundo' -ForegroundColor Yellow
        Write-Host '  9 - Diagnostico de conectividad: gateway, 8.8.8.8, 1.1.1.1, DNS' -ForegroundColor Cyan
        Write-Host '  10 - Reparacion completa de red del reparador' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1'  { Invoke-MenuAction -HelpKey 'check.net.adapters' -Action { Show-NetworkAdaptersSummary } }
            '2'  { Invoke-MenuAction -HelpKey 'check.net.full' -Action { Show-NetworkFullConfig } }
            '3'  { Invoke-MenuAction -HelpKey 'net.dhcp' -Action { Enable-DHCPForAdapter } }
            '4'  { Invoke-MenuAction -HelpKey 'net.release' -Action { Release-IPInteractive } }
            '5'  { Invoke-MenuAction -HelpKey 'net.renew' -Action { Renew-IPInteractive } }
            '6'  { Invoke-MenuAction -HelpKey 'net.flushdns' -Action { Flush-DNSCacheTool } }
            '7'  { Invoke-MenuAction -HelpKey 'net.quick' -Action { Reset-NetworkAdapterDHCPRenewDNS } }
            '8'  { Invoke-MenuAction -HelpKey 'net.deep' -Action { Reset-WinsockTcpIpDeepTool } }
            '9'  { Invoke-MenuAction -HelpKey 'check.network' -Action { Test-NetworkConnectivityTool } }
            '10' { Invoke-MenuAction -HelpKey 'net.repair' -Action { Repair-NetworkStack } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-CleanupMenu {
    do {
        Write-Header
        Write-Host '  LIMPIEZA Y MANTENIMIENTO' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  1 - Limpiar temporales' -ForegroundColor Yellow
        Write-Host '  2 - Reparar/vaciar papelera' -ForegroundColor Red
        Write-Host '  3 - Reparar iconos y miniaturas' -ForegroundColor Yellow
        Write-Host '  4 - Restaurar archivo hosts' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  DATOS DEL REPARADOR' -ForegroundColor Cyan
        Write-Host '  5 - Ver espacio usado por logs, backups y soporte' -ForegroundColor Cyan
        Write-Host '  6 - Limpiar logs/diagnosticos antiguos' -ForegroundColor Yellow
        Write-Host '  7 - Limpiar backups antiguos' -ForegroundColor Yellow
        Write-Host '  8 - Limpiar paquetes de soporte antiguos' -ForegroundColor Yellow
        Write-Host '  9 - Limpieza completa de datos antiguos del reparador' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1' { Invoke-MenuAction -HelpKey 'cleanup.temp' -Action { Clear-TemporaryFilesSafe } }
            '2' { Invoke-MenuAction -HelpKey 'cleanup.recycle' -Action { Clear-RecycleBinAdvanced } }
            '3' { Invoke-MenuAction -HelpKey 'repair.icons' -Action { Repair-IconCache } }
            '4' { Invoke-MenuAction -HelpKey 'repair.hosts' -Action { Restore-HostsFileDefault } }
            '5' { Invoke-MenuAction -HelpKey 'cleanup.repairdata.view' -Action { Show-RepairDataUsage } }
            '6' { Invoke-MenuAction -HelpKey 'cleanup.logs.old' -Action { Clear-OldRepairLogs } }
            '7' { Invoke-MenuAction -HelpKey 'cleanup.backups.old' -Action { Clear-OldRepairBackups } }
            '8' { Invoke-MenuAction -HelpKey 'cleanup.support.old' -Action { Clear-OldSupportPackages } }
            '9' { Invoke-MenuAction -HelpKey 'cleanup.repairdata.all' -Action { Clear-OldRepairDataAll } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-ServicesMenu {
    do {
        Write-Header
        Write-Host '  SERVICIOS Y OPTIMIZACION' -ForegroundColor Magenta
        Write-Host ''
        Write-Host '  1 - Ver servicios incluidos en optimizacion Windows 10/11' -ForegroundColor Magenta
        Write-Host '  2 - Optimizar servicios Windows 10/11' -ForegroundColor Magenta
        Write-Host '  3 - Restaurar servicios desde backup' -ForegroundColor Magenta
        Write-Host '  4 - Restaurar servicios criticos habituales' -ForegroundColor Magenta
        Write-Host '  5 - Backup solo de servicios' -ForegroundColor Cyan
        Write-Host '  6 - Comprobar servicios _bkp / backup sospechosos' -ForegroundColor Yellow
        Write-Host '  7 - Comprobar servicios huerfanos / rutas no encontradas' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1' { Invoke-MenuAction -HelpKey 'services.optimize.list' -Action { Show-OptimizeServicesList } }
            '2' { Invoke-MenuAction -HelpKey 'services.optimize' -Action { Optimize-WindowsServicesOptional } }
            '3' { Invoke-MenuAction -HelpKey 'services.restore.backup' -Action { Restore-ServicesFromBackup } }
            '4' { Invoke-MenuAction -HelpKey 'services.restore.critical' -Action { Restore-CriticalServicesDefault } }
            '5' { Invoke-MenuAction -HelpKey 'safety.backup.services' -Action { Write-Header; Backup-AllServices | Out-Null; Pause-Menu } }
            '6' { Invoke-MenuAction -HelpKey 'check.backup.stubs' -Action { Show-BackupServiceStubs } }
            '7' { Invoke-MenuAction -HelpKey 'check.orphans' -Action { Show-OrphanServiceCandidates } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

function Show-AdvancedMenu {
    do {
        Write-Header
        Write-Host '  AVANZADO / PERMISOS / ACCIONES DELICADAS' -ForegroundColor Red
        Write-Host ''
        Write-Host '  1 - Reset permisos de una ruta con icacls' -ForegroundColor Red
        Write-Host '  2 - Vaciar/reparar papelera' -ForegroundColor Red
        Write-Host '  3 - Eliminar politicas comunes de infecciones' -ForegroundColor Red
        Write-Host '  4 - Reparacion avanzada servicios Windows Update' -ForegroundColor Yellow
        Write-Host '  5 - Limpiar servicios _bkp / backup sospechosos' -ForegroundColor Red
        Write-Host '  6 - Deshabilitar servicios huerfanos / rutas no encontradas' -ForegroundColor Red
        Write-Host ''
        Write-Host '  0 - Volver' -ForegroundColor DarkGray
        $op = Read-MenuChoice
        switch ($op) {
            '1' { Invoke-MenuAction -HelpKey 'advanced.permissions' -Action { Reset-FilePermissionsSelectedPath } }
            '2' { Invoke-MenuAction -HelpKey 'cleanup.recycle' -Action { Clear-RecycleBinAdvanced } }
            '3' { Invoke-MenuAction -HelpKey 'repair.policies' -Action { Remove-PoliciesSetByInfections } }
            '4' { Invoke-MenuAction -HelpKey 'repair.wu.advanced' -Action { Repair-WindowsUpdateServiceDefinitions } }
            '5' { Invoke-MenuAction -HelpKey 'advanced.cleanbkp' -Action { Remove-BackupServiceStubs } }
            '6' { Invoke-MenuAction -HelpKey 'advanced.disable.orphans' -Action { Disable-OrphanServiceCandidates } }
            '0' { }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($op -ne '0')
}

# ==============================================================================
# ARRANQUE
# ==============================================================================
Assert-Admin
Initialize-Environment
$Host.UI.RawUI.WindowTitle = "$Script:AppName v$Script:Version"

try {
    do {
        $option = Show-MainMenu
        switch ($option) {
            '1' { Show-CheckersMenu }
            '2' { Show-SafetyMenu }
            '3' { Show-RepairersMenu }
            '4' { Show-NetworkToolsMenu }
            '5' { Show-CleanupMenu }
            '6' { Show-ServicesMenu }
            '7' { Show-AdvancedMenu }
            '8' { Invoke-MenuAction -HelpKey 'support.package' -Action { New-SupportPackage } }
            '9' { Invoke-MenuAction -HelpKey 'system.restart' -Action { Restart-ComputerFromMenu } }
            '0' { Write-Header; Write-Host '  Saliendo...' -ForegroundColor Cyan }
            default { Write-Status 'Opcion no valida.' 'ERROR'; Start-Sleep -Seconds 1 }
        }
    } while ($option -ne '0')
}
finally {
    Stop-RepairTranscript
}
