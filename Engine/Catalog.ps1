<#
  ISOMETRIA Tuner - Catalogo de Tweaks
  ------------------------------------
  Cada tweak:
    Id        identificador unico (clave del journal de reversion)
    Name      nombre visible
    Name_EN   nombre visible en Ingles
    Category  agrupacion en la GUI
    Category_EN agrupacion en la GUI (Ingles)
    Risk      Safe | Medium | High | Danger   (color y avisos)
    Hardware  All | NVIDIA | AMDGpu | Intel | AMD | Laptop  (se filtra)
    Why       explicacion honesta de QUE hace y POR QUE
    Why_EN    explicacion honesta en Ingles
    Apply     scriptblock param($id) que aplica el cambio (journaliza solo)
#>

function Get-TaskEnableParams([string[]]$Tasks, [bool]$Enable) {
    $out = @(foreach ($t in $Tasks) {
        $state=Get-ScheduledTaskState $t
        if($state -ne 'Unknown'){ @{ Path = $t; Enable = $Enable } }
    })
    if($out.Count -eq 0){ throw 'No se encontraron tareas programadas compatibles' }
    return ,$out
}

function Get-TaskOriginalParams([string[]]$Tasks) {
    $out = @(foreach ($t in $Tasks) {
        $state=Get-ScheduledTaskState $t
        if($state -ne 'Unknown'){ @{ Path = $t; Enable = ($state -ne 'Disabled') } }
    })
    if($out.Count -eq 0){ throw 'No se pudo capturar el estado original de las tareas programadas' }
    return ,$out
}

function Get-DnsRevertMap {
    $map = @{}
    foreach ($a in (Get-NetAdapter | Where-Object Status -eq 'Up')) {
        $cfg = Get-DnsClientServerAddress -InterfaceAlias $a.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue
        $servers = @($cfg.ServerAddresses | Where-Object { $_ })
        $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($a.InterfaceGuid)"
        $nameServer = Get-RegValue $regPath 'NameServer'
        if ($nameServer) {
            $static = @("$nameServer" -split '[,\s]+' | Where-Object { $_ })
            $map[$a.Name] = @{ Mode = 'static'; Servers = $static }
        } else {
            $map[$a.Name] = @{ Mode = 'dhcp'; Servers = $servers }
        }
    }
    return $map
}

$script:Catalog = @(

    # ====================== ENERGIA ======================
    [pscustomobject]@{
        Id='power-usb-suspend-off'; Name='Desactivar suspension selectiva USB'; Name_EN='Disable USB Selective Suspend'; Category='Rendimiento'; Category_EN='Performance'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Impide que Windows apague puertos USB para ahorrar -> evita micro-cortes del raton/teclado.'
        Why_EN='Prevents Windows from shutting down USB ports to save power -> avoids micro-stutters in mouse/keyboard inputs.'
        Apply={ param($id)
            $orig=Get-PowerSettingIndex '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226'
            # Sin valor explicito en el registro, el estado real es el default de Windows (habilitado).
            $ac=if($null -ne $orig.Ac){ [int]$orig.Ac } else { 1 }
            $dc=if($null -ne $orig.Dc){ [int]$orig.Dc } else { 1 }
            if($null -eq $orig.Ac -or $null -eq $orig.Dc){ throw 'No se pudo leer el estado USB original' }
            $scheme=Get-ActivePowerSchemeGuid
            if(-not $scheme){ throw 'No se pudo leer el plan activo' }
            Invoke-TweakCmd -TweakId $id -Action 'power.usb-suspend' -ApplyParams @{ Scheme=$scheme } -RevertParams @{ Scheme=$scheme; Ac=$ac; Dc=$dc }
        }
    }
    [pscustomobject]@{
        Id='power-hibernate-off'; Name='Desactivar hibernacion (libera disco)'; Name_EN='Disable Hibernation (Frees space)'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Borra hiberfil.sys (libera ~RAM en GB de disco) y quita Fast Startup, que a veces causa estados raros. Contra: pierdes hibernacion e inicio rapido.'
        Why_EN='Deletes hiberfil.sys (frees GBs of space) and disables Fast Startup, which sometimes causes weird OS states. Con: you lose hibernation and fast startup.'
        Apply={ param($id)
            $h=Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'
            if($null -eq $h){ $h=Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabledDefault' }
            # Sin valor explicito, el default de Windows es hibernacion habilitada.
            $hEnabled=if($null -ne $h){ [int]$h } else { 1 }
            $fs=Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
            $fsv=if($null -eq $fs){ -1 } else { [int]$fs }
            Invoke-TweakCmd -TweakId $id -Action 'power.hibernate' -ApplyParams @{} -RevertParams @{ Enabled=$hEnabled; FastStartup=$fsv }
        }
    }

    # ====================== CPU ======================
    [pscustomobject]@{
        Id='cpu-priorityseparation'; Name='Win32PrioritySeparation (favorece foreground)'; Name_EN='Win32PrioritySeparation (Foreground focus)'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$true
        Why='0x26 = quantum corto + variable + boost 2:1 a la ventana activa. Da mas tiempo de CPU al juego en foco. Valor popular para gaming (tu coleccion tenia 0x16/0x25/0x26 en conflicto; este es el estandar competitivo).'
        Why_EN='0x26 = short quantum + variable + 2:1 boost to active window. Gives more CPU time to the focused game. Competitive standard value.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value 0x26 -Type DWord }
    }
    [pscustomobject]@{
        Id='cpu-power-throttling-off'; Name='Desactivar Power Throttling'; Name_EN='Disable Power Throttling'; Category='Rendimiento'; Category_EN='Performance'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Windows ralentiza procesos que cree en segundo plano. Desactivarlo evita que tu juego pierda rendimiento si pierde foco un instante.'
        Why_EN='Windows slows down processes it thinks are in background. Disabling it prevents performance drops if your game loses focus for a second.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value 1 -Type DWord }
    }
    [pscustomobject]@{
        Id='cpu-systemresponsiveness'; Name='MMCSS: SystemResponsiveness = 10'; Name_EN='MMCSS: SystemResponsiveness = 10'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$true
        Why='Establece la reserva MMCSS para tareas de baja prioridad en 10%. Windows interpreta los valores menores que 10 como 20; usar 0 no elimina la reserva. El efecto depende de aplicaciones que usen MMCSS. Requiere reinicio.'
        Why_EN='Sets the MMCSS low-priority resource reservation to 10%. Windows treats values below 10 as 20; zero does not remove the reservation. Effects depend on MMCSS-aware apps. Requires reboot.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'SystemResponsiveness' -Value 10 -Type DWord }
    }
    [pscustomobject]@{
        Id='cpu-svchost-split'; Name='Dividir SvcHost (Mas de 8GB RAM)'; Name_EN='Split SvcHost (More than 8GB RAM)'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza a Windows a ejecutar cada servicio en su propio proceso SvcHost en vez de agruparlos. Mejora estabilidad y permite priorizar servicios individualmente.'
        Why_EN='Forces Windows to run each service in its own SvcHost process instead of grouping them. Improves stability and allows individual prioritization.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name 'SvcHostSplitThresholdInKB' -Value 4194304 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='cpu-games-task'; Name='Prioridad de tarea Games (MMCSS)'; Name_EN='MMCSS Games Task Priority'; Category='Rendimiento'; Category_EN='Performance'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Sube GPU Priority/Priority y categoria de scheduling para apps que se registran como juego. Bajo riesgo, beneficio en titulos que usan MMCSS.'
        Why_EN='Raises GPU Priority and scheduling category for apps registered as games. Low risk, good benefit in MMCSS-aware titles.'
        Apply={ param($id)
            $p='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games'
            Set-RegValue -TweakId $id -Path $p -Name 'GPU Priority' -Value 8 -Type DWord
            Set-RegValue -TweakId $id -Path $p -Name 'Priority' -Value 6 -Type DWord
            Set-RegValue -TweakId $id -Path $p -Name 'Scheduling Category' -Value 'High' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'SFIO Priority' -Value 'High' -Type String
        }
    }
    [pscustomobject]@{
        Id='cpu-unpark'; Name='Desestacionar nucleos (CPU unpark)'; Name_EN='Unpark CPU Cores'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        LegacyRegistry=@{ Path='HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings\54533251-82be-4824-96c1-47b60b740d00\0cc5b647-c1df-4637-891a-dec35c318583'; Name='ValueMax'; Type='DWord' }
        Why='Configura CPMinCores=100% en el plan activo solo conectado a corriente. Desactiva el core parking en ese plan; puede subir consumo y temperatura. El beneficio depende del equipo. Guarda los indices originales para revertir.'
        Why_EN='Sets CPMinCores=100% on AC power in the active plan. Disables core parking for that plan; power draw and temperature may rise. Benefits depend on hardware. Original indexes are captured for undo.'
        Apply={ param($id)
            $scheme=Get-ActivePowerSchemeGuid
            $orig=Get-PowerSettingIndex '54533251-82be-4824-96c1-47b60b740d00' '0cc5b647-c1df-4637-891a-dec35c318583'
            if(-not $scheme -or $null -eq $orig.Ac -or $null -eq $orig.Dc){ throw 'No se pudo capturar el core parking original' }
            Invoke-TweakCmd -TweakId $id -Action 'power.core-parking' -ApplyParams @{Scheme=$scheme} -RevertParams @{Scheme=$scheme;Ac=$orig.Ac;Dc=$orig.Dc}
        }
    }

    # ====================== GPU NVIDIA ======================
    [pscustomobject]@{
        Id='nv-telemetry-off'; Name='Desactivar telemetria NVIDIA'; Name_EN='Disable NVIDIA Telemetry'; Category='Gráficos'; Category_EN='Graphics'; Risk='Safe'; Hardware='NVIDIA'; Default=$true
        Why='Apaga tareas programadas de telemetria del driver. No rompe el driver (esto NO toca GeForce Experience). Privacidad + menos procesos.'
        Why_EN='Turns off scheduled telemetry tasks for the driver. Does not break GeForce Experience. Privacy + less background bloat.'
        Apply={ param($id)
            $tasks=@(
                '\NvTmRep_CrashReport1_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'
                '\NvTmRepOnLogon_{B2FE1952-0186-46C3-BAEC-A80AA35AC5B8}'
            )
            $original=Get-TaskOriginalParams $tasks
            $disabled=@($original | ForEach-Object { @{ Path=$_.Path; Enable=$false } })
            Invoke-TweakCmd -TweakId $id -Action 'schtasks.state' -ApplyParams @{ Tasks=$disabled } -RevertParams @{ Tasks=$original }
        }
    }
    [pscustomobject]@{
        Id='nv-hags'; Name='Hardware-Accelerated GPU Scheduling (HAGS)'; Name_EN='Hardware-Accelerated GPU Scheduling (HAGS)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Medium'; Hardware='NVIDIA'; Default=$false
        Why='HAGS puede reducir latencia y es REQUISITO para algunas funciones, pero en algunos sistemas causa stutter. Pruebalo y compara. (Requiere reinicio.)'
        Why_EN='HAGS can reduce latency and is REQUIRED for frame gen, but causes stutter on some setups. Test and compare. (Requires reboot.)'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Value 2 -Type DWord }
    }
    [pscustomobject]@{
        Id='nv-msi-mode'; Name='[AVANZADO] Forzar MSI Mode en la GPU'; Name_EN='[ADVANCED] Force MSI Mode on GPU'; Category='Gráficos'; Category_EN='Graphics'; Risk='High'; Hardware='NVIDIA'; Default=$false
        Why='Message Signaled Interrupts pueden bajar latencia de interrupcion de la GPU. Avanzado: si la GPU no lo soporta bien puede no arrancar el driver. Reversible via journal.'
        Why_EN='Message Signaled Interrupts lower hardware interrupt latency. Advanced: if GPU does not support it well, driver might crash. Reversible via journal.'
        Apply={ param($id)
            $dev=(Get-PnpDevice -Class Display -Status OK | Where-Object {$_.FriendlyName -match 'NVIDIA'} | Select-Object -First 1)
            if($dev){ $inst=$dev.InstanceId; $p="HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                Set-RegValue -TweakId $id -Path $p -Name 'MSISupported' -Value 1 -Type DWord }
        }
    }
    [pscustomobject]@{
        Id='nv-pstate-laptop-skip'; Informational=$true; Name='[NO USAR en laptop] Lock P-State 0'; Name_EN='[DO NOT USE] Lock P-State 0'; Category='Gráficos'; Category_EN='Graphics'; Risk='Danger'; Hardware='NVIDIA'; Default=$false
        Why='Fijar la GPU a maximo reloj en LAPTOP sube temperatura constante -> thermal throttling de CPU+GPU -> PEOR latencia y FPS. Incluido solo como advertencia.'
        Why_EN='Locking GPU core clocks on laptops will overheat the device -> thermal throttling -> WORSE latency and FPS. Included only as a warning.'
        Apply={ param($id) Write-Log 'P-State lock omitido: contraproducente en laptop.' 'WARN' }
    }

    # ====================== GPU AMD (iGPU) ======================
    [pscustomobject]@{
        Id='amd-mpo-off'; Name='Desactivar Multi-Plane Overlay (MPO)'; Name_EN='Disable Multi-Plane Overlay (MPO)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Medium'; Hardware='AMDGpu'; Default=$false
        Why='MPO causa flickering/stutter/black screens en muchos sistemas. Desactivarlo lo soluciona a costa de un poco mas de consumo de la GPU al componer. Reversible.'
        Why_EN='MPO causes flickering/stutter/black screens on many systems. Disabling it fixes this at the cost of slightly higher GPU load when compositing.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Dwm' -Name 'OverlayTestMode' -Value 5 -Type DWord }
    }
    [pscustomobject]@{
        Id='amd-ulps-off'; Name='Desactivar ULPS (AMD)'; Name_EN='Disable ULPS (AMD)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Medium'; Hardware='AMDGpu'; Default=$false
        Why='Ultra Low Power State baja la iGPU en reposo. Desactivarlo evita micro-tirones al despertar la GPU, pero sube consumo (ojo en bateria).'
        Why_EN='Ultra Low Power State lowers iGPU states at rest. Disabling prevents micro-stutters when waking the GPU, but increases battery drain.'
        Apply={ param($id)
            Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}' -ErrorAction SilentlyContinue | ForEach-Object {
                if(Get-ItemProperty $_.PSPath -Name 'EnableUlps' -ErrorAction SilentlyContinue){
                    Set-RegValue -TweakId $id -Path $_.PSPath -Name 'EnableUlps' -Value 0 -Type DWord }
            }
        }
    }

    # ====================== RED ======================
    [pscustomobject]@{
        Id='net-qos-cs2'; Name='QoS DSCP 46 para CS2'; Name_EN='QoS DSCP 46 for CS2'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Marca el tráfico de cs2.exe con DSCP 46. El router y la red deben respetar la política para que tenga efecto; no garantiza eliminar colas ni reducir el ping.'
        Why_EN='Marks cs2.exe traffic with DSCP 46. The router and network must honor the policy for it to have an effect; it does not guarantee shorter queues or lower ping.'
        Apply={ param($id)
            $p='HKLM:\SOFTWARE\Policies\Microsoft\Windows\QoS\CS2'
            Set-RegValue -TweakId $id -Path $p -Name 'Version' -Value '1.0' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Application Name' -Value 'cs2.exe' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Protocol' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'DSCP Value' -Value '46' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Throttle Rate' -Value '-1' -Type String
        }
    }
    [pscustomobject]@{
        Id='net-qos-valorant'; Name='QoS DSCP 46 para Valorant'; Name_EN='QoS DSCP 46 for Valorant'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Configura marcado DSCP 46 para VALORANT-Win64-Shipping.exe. El efecto depende de que la red respete esa politica; no garantiza reducir ping ni tirones.'
        Why_EN='Configures DSCP 46 marking for VALORANT-Win64-Shipping.exe. Effects depend on the network honoring that policy; lower ping or fewer stutters are not guaranteed.'
        Apply={ param($id)
            $p='HKLM:\SOFTWARE\Policies\Microsoft\Windows\QoS\Valorant'
            Set-RegValue -TweakId $id -Path $p -Name 'Version' -Value '1.0' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Application Name' -Value 'VALORANT-Win64-Shipping.exe' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Protocol' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'DSCP Value' -Value '46' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Throttle Rate' -Value '-1' -Type String
        }
    }
    [pscustomobject]@{
        Id='cpu-interrupt-affinity'; Name='Afinidad de interrupciones (Red RSS)'; Name_EN='Network Interrupt Affinity (RSS)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='High'; Hardware='All'; Default=$false
        Why='Fuerza a la tarjeta de red a procesar sus interrupciones de forma estatica (NUMAStatic), evitando micro-stuttering provocado por el balanceo dinamico (RSS) que salta entre cores del juego. Puede causar perdida de conexion si el driver no es compatible.'
        Why_EN='Forces the network card to process interrupts statically (NUMAStatic), preventing micro-stuttering caused by dynamic balancing (RSS) jumping between game cores. May cause connection loss if driver is incompatible.'
        Apply={ param($id)
            $map=@{}
            foreach($a in (Get-NetAdapter | Where-Object Status -eq 'Up')){
                $prof=(Get-NetAdapterRss -Name $a.Name -ErrorAction SilentlyContinue | Select-Object -First 1).Profile
                if($prof){ $map[$a.Name]="$prof" }
            }
            if($map.Count -eq 0){ throw 'No se pudo leer el perfil RSS de los adaptadores activos' }
            Invoke-TweakCmd -TweakId $id -Action 'net.rss' -ApplyParams @{ Map=$map } -RevertParams @{ Map=$map }
        }
    }
    [pscustomobject]@{
        Id='net-nagle-off'; Name='Desactivar algoritmo de Nagle'; Name_EN='Disable Nagle Algorithm'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$true
        Why='Configura TcpAckFrequency=1 y TCPNoDelay=1 en interfaces con direccion DHCP. El efecto depende de la aplicacion y del protocolo; no se ha medido una reduccion de ping en este equipo.'
        Why_EN='Sets TcpAckFrequency=1 and TCPNoDelay=1 on interfaces with a DHCP address. Effects depend on the application and protocol; a ping reduction has not been measured on this PC.'
        Apply={ param($id)
            $base='HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
            Get-ChildItem $base | ForEach-Object {
                $ip=(Get-ItemProperty $_.PSPath -Name 'DhcpIPAddress' -ErrorAction SilentlyContinue).DhcpIPAddress
                if($ip){ Set-RegValue -TweakId $id -Path $_.PSPath -Name 'TcpAckFrequency' -Value 1 -Type DWord
                         Set-RegValue -TweakId $id -Path $_.PSPath -Name 'TCPNoDelay' -Value 1 -Type DWord }
            }
        }
    }
    [pscustomobject]@{
        Id='net-throttling-off'; Name='NetworkThrottlingIndex = OFF'; Name_EN='NetworkThrottlingIndex = OFF'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$true
        Why='Windows limita paquetes de red por culpa de multimedia (default 10). A 0xffffffff se desactiva el limite. Ayuda en juegos online.'
        Why_EN='Windows limits network packets because of multimedia tasks. 0xffffffff disables the limit. Helps in online games.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex' -Value 0xffffffff -Type DWord }
    }
    [pscustomobject]@{
        Id='net-nic-powersave-off'; Name='NIC: no apagar para ahorrar energia'; Name_EN='NIC: Disable Power Saving'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Evita que Windows suspenda la tarjeta de red -> sin micro-cortes de conexion. Reversible.'
        Why_EN='Prevents Windows from suspending the Network Interface Card -> prevents random disconnects. Reversible.'
        Apply={ param($id)
            $map=@{}
            foreach($a in (Get-NetAdapter -Physical -ErrorAction SilentlyContinue)){
                $pm=Get-NetAdapterPowerManagement -Name $a.Name -ErrorAction SilentlyContinue
                if($pm){
                    $settings=@{}
                    foreach($property in @('SelectiveSuspend','DeviceSleepOnDisconnect')) {
                        $value="$($pm.$property)"
                        if($value -in @('Enabled','Disabled')) { $settings[$property]=$value }
                    }
                    if($settings.Count -gt 0) { $map[$a.Name]=$settings }
                }
            }
            if($map.Count -eq 0){ throw 'No se pudo leer la configuracion de energia de las NIC' }
            Invoke-TweakCmd -TweakId $id -Action 'net.nic-powersave' -ApplyParams @{ Map=$map } -RevertParams @{ Map=$map }
        }
    }

    [pscustomobject]@{
        Id='net-nonbesteffort'; Name='Desactivar Limite QoS (NonBestEffortLimit)'; Name_EN='Disable QoS Bandwidth Limit'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Configura en cero el límite de ancho de banda reservable por políticas QoS. No es una mejora universal de velocidad; su efecto depende de las políticas y del tráfico de la red.'
        Why_EN='Sets the bandwidth reservation policy limit to zero. This is not a universal speed improvement; its effect depends on network policy and traffic.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched' -Name 'NonBestEffortLimit' -Value 0 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='net-tcp-ports'; Name='Optimizar Puertos TCP (MaxUserPort & TcpTimedWaitDelay)'; Name_EN='Optimize TCP Ports'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Reduce el tiempo de espera de puertos cerrados a 30s y aumenta el límite de puertos. Estándar para reducir latencia TCP.'
        Why_EN='Reduces closed port wait times to 30s and increases port limits. Standard for lowering TCP latency.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -Name 'TcpTimedWaitDelay' -Value 30 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters' -Name 'MaxUserPort' -Value 65534 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='net-mtu-1420'; Name='Calibrar MTU a 1420 (Anti-Packet Loss / Fibra)'; Name_EN='Calibrate MTU to 1420 (Anti-Packet Loss / Fiber)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fija MTU IPv4 en 1420 en adaptadores activos. Úsalo solo para investigar un problema de tamaño de paquete: reduce la carga útil y puede ser inadecuado para tu ruta. Guarda el MTU anterior.'
        Why_EN='Sets IPv4 MTU to 1420 on active adapters. Use only to investigate a packet-size issue: it reduces payload size and may be inappropriate for your route. Saves the prior MTU.'
        Apply={ param($id)
            $map=@{}
            foreach($a in (Get-NetAdapter | Where-Object Status -eq 'Up')) {
                $ip=Get-NetIPInterface -InterfaceAlias $a.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
                if($ip){ $map[$a.Name]=[int]$ip.NlMtu }
            }
            if($map.Count -eq 0){ throw 'No hay adaptadores IPv4 activos para calibrar MTU' }
            Invoke-TweakCmd -TweakId $id -Action 'net.mtu' -ApplyParams @{ Map=$map } -RevertParams @{ Map=$map }
        }
    }
    [pscustomobject]@{
        Id='net-ncsi-repair'; Name='Reparar Deteccion de Internet (NCSI / NLA)'; Name_EN='Restore Internet Probing (NCSI / NLA)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Restaura las sondas de conectividad de Windows (EnableActiveProbing=1) y elimina bloqueos GPO de telemetria que provocan el estado "Sin Internet / Identificando..." y rompen Riot Client y Microsoft Store.'
        Why_EN='Restores Windows connectivity probing (EnableActiveProbing=1) and removes GPO blocks that cause the "No Internet / Identifying..." bug in Riot Client and Microsoft Store.'
        Apply={ param($id)
            $p = 'HKLM:\SYSTEM\CurrentControlSet\Services\NlaSvc\Parameters\Internet'
            Set-RegValue -TweakId $id -Path $p -Name 'EnableActiveProbing' -Value 1 -Type DWord
            Set-RegValue -TweakId $id -Path $p -Name 'ActiveWebProbeHost' -Value 'www.msftconnecttest.com' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'ActiveWebProbeContent' -Value 'Microsoft Connect Test' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'ActiveDnsProbeHost' -Value 'dns.msftncsi.com' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'ActiveDnsProbeContent' -Value '131.107.255.255' -Type String
            $gpo = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\NetworkConnectivityStatusIndicator'
            if(Test-Path $gpo){
                Set-RegValue -TweakId $id -Path $gpo -Name 'NoActiveProbe' -Value 0 -Type DWord
            }
        }
    }
    [pscustomobject]@{
        Id='net-ntp-sync'; Name='Sincronizar Hora del Sistema via NTP Global'; Name_EN='Sync System Time via Global NTP'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Configura servidores NTP de alta precision (Google y Cloudflare) y fuerza la sincronizacion del reloj de Windows, previniendo fallos en handshakes TLS 1.3 / certificados SSL.'
        Why_EN='Configures high-precision NTP servers (Google and Cloudflare) and forces Windows clock resync, preventing TLS 1.3 / SSL certificate handshake failures.'
        Apply={ param($id)
            $svc=Get-Service -Name w32time -ErrorAction Stop
            $type=Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'Type'
            $ns=Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' 'NtpServer'
            $had=($null -ne $ns)
            $running=("$($svc.Status)" -eq 'Running')
            Invoke-TweakCmd -TweakId $id -Action 'time.ntp' -ApplyParams @{} -RevertParams @{ StartType="$($svc.StartType)"; Type="$type"; NtpServer="$ns"; HadNtpServer=$had; WasRunning=$running }
        }
    }
    [pscustomobject]@{
        Id='net-root-ca-update'; Name='Actualizar Certificados Raiz de Confianza (Root CA)'; Name_EN='Update Trusted Root Certificates'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Descarga e instala el almacen oficial de certificados raiz actualizados de Microsoft, solucionando errores de certificado SSL no confiable en sistemas optimizados o Ameliorated.'
        Why_EN='Downloads and installs the official updated Microsoft root certificate store, resolving untrusted SSL certificate errors on optimized or Ameliorated Windows.'
        Apply={ param($id)
            Invoke-TweakCmd -TweakId $id -Action 'cert.rootsync' -ApplyParams @{} -RevertParams $null
        }
    }



    # ====================== JUEGOS ======================
    [pscustomobject]@{
        Id='game-valorant-priority'; Name='VALORANT (Prioridad CPU + I/O)'; Name_EN='VALORANT (CPU + I/O Priority)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU (CpuPriorityClass=3) y Disco (IoPriority=3) via IFEO para VALORANT-Win64-Shipping.exe. Mejora estabilidad de frametimes y carga de mapas.'
        Why_EN='Forces High CPU (CpuPriorityClass=3) and Disk I/O (IoPriority=3) priority via IFEO for VALORANT-Win64-Shipping.exe. Improves frametime stability and map loading.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\VALORANT-Win64-Shipping.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\VALORANT-Win64-Shipping.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-dvr-off'; Name='Desactivar Game DVR / Game Bar'; Name_EN='Disable Game DVR / Game Bar'; Category='Rendimiento'; Category_EN='Performance'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Game DVR graba en segundo plano y anade latencia y micro-stutter notable. Desactivarlo es de los ajustes con mejor relacion beneficio/riesgo.'
        Why_EN='Game DVR records in background and adds latency/stutter. Disabling it is one of the best tweaks.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_Enabled' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-mode-on'; Name='Activar Game Mode de Windows'; Name_EN='Enable Windows Game Mode'; Category='Rendimiento'; Category_EN='Performance'; Risk='Safe'; Hardware='All'; Default=$true
        Why='En Windows 10 y 11 el Game Mode prioriza el proceso del juego y reduce interrupciones de tareas secundarias.'
        Why_EN='In Windows 10 & 11, Game Mode prioritizes the game process and reduces background update interruptions.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKCU:\SOFTWARE\Microsoft\GameBar' -Name 'AutoGameModeEnabled' -Value 1 -Type DWord }
    }
    [pscustomobject]@{
        Id='game-fso-global'; Name='Desactivar Fullscreen Optimizations Global'; Name_EN='Disable Fullscreen Optimizations Global'; Category='Gráficos'; Category_EN='Graphics'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Impide que Windows superponga su compositor DWM encima de juegos en pantalla completa, reduciendo el input lag.'
        Why_EN='Prevents Windows from overlaying DWM on top of fullscreen games, reducing input lag and stutters.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehaviorMode' -Value 2 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_HonorUserFSEBehaviorMode' -Value 1 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_FSEBehavior' -Value 2 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\System\GameConfigStore' -Name 'GameDVR_DXGIHonorFSEWindowsCompatible' -Value 1 -Type DWord
        }
    }


    # ====================== INPUT ======================
    [pscustomobject]@{
        Id='input-pointer-precision-off'; Name='Desactivar Mejorar precision del puntero'; Name_EN='Disable Enhance Pointer Precision'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Aceleracion del raton = movimiento no 1:1 = peor aim. Esencial para FPS competitivo (Valorant).'
        Why_EN='Mouse acceleration = non-1:1 movement = bad aim. Essential for competitive FPS games.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseSpeed' -Value '0' -Type String
            Set-RegValue -TweakId $id -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold1' -Value '0' -Type String
            Set-RegValue -TweakId $id -Path 'HKCU:\Control Panel\Mouse' -Name 'MouseThreshold2' -Value '0' -Type String
        }
    }
    [pscustomobject]@{
        Id='input-usb-power-off'; Name='USB: desactivar ahorro de energia (todos)'; Name_EN='USB: Disable power saving'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Evita que los hubs USB se duerman y causen lag de raton/teclado.'
        Why_EN='Prevents USB Hubs from going to sleep causing mouse/keyboard lag.'
        Apply={ param($id)
            Get-CimInstance Win32_USBHub | ForEach-Object {
                $inst=$_.PNPDeviceID
                $p="HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters"
                if(Test-Path $p){ Set-RegValue -TweakId $id -Path $p -Name 'EnhancedPowerManagementEnabled' -Value 0 -Type DWord }
            }
        }
    }
    [pscustomobject]@{
        Id='input-data-queue-16'; Name='[DISCUTIDO] Mouse/Keyboard DataQueueSize=16'; Name_EN='Mouse/Keyboard DataQueueSize=16'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Reduce el buffer de eventos de 100 a 16. Algunos reportan input mas directo; otros, perdida de inputs en raton de alto polling.'
        Why_EN='Reduces input event buffer from 100 to 16. Some report better direct input, others report input loss with high-polling mice.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters' -Name 'MouseDataQueueSize' -Value 16 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters' -Name 'KeyboardDataQueueSize' -Value 16 -Type DWord
        }
    }

    # ====================== PRIVACIDAD ======================
    [pscustomobject]@{
        Id='priv-background-apps-off'; Name='Desactivar apps en segundo plano'; Name_EN='Disable Background Apps'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Las apps UWP en segundo plano consumen CPU/red. Desactivarlas libera recursos para el juego.'
        Why_EN='UWP apps in background consume CPU and network. Disabling them frees up resources.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -Value 1 -Type DWord }
    }
    [pscustomobject]@{
        Id='pack-qol-privacy'; Name='Quality of Life & Privacy Pack'; Name_EN='Quality of Life & Privacy Pack'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='[MACRO] Desactiva efectos visuales de Windows, oculta el Centro de notificaciones (Action Center), reduce telemetria y apaga Sticky Keys. Contra: pierdes la bandeja de notificaciones y animaciones hasta revertir.'
        Why_EN='[MACRO] Turns off Windows visual effects, hides Action Center / Notifications, reduces telemetry, and disables Sticky Keys. Con: removes the notification drawer and animations until reverted.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 2 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter' -Value 1 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\Control Panel\Accessibility\StickyKeys' -Name 'Flags' -Value '506' -Type String
        }
    }

    # ====================== VISUAL ======================
    [pscustomobject]@{
        Id='visual-menu-delay-0'; Name='Quitar retardo de menus (MenuShowDelay=0)'; Name_EN='Remove Menu Delay (MenuShowDelay=0)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Safe'; Hardware='All'; Default=$true
        Why='Sensacion de UI mas instantanea. Puramente cosmetico, cero riesgo.'
        Why_EN='Instant UI response feel. Purely cosmetic, zero risk.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Value '0' -Type String }
    }

    # ====================== EXPERIMENTAL & TOOLS ======================
    [pscustomobject]@{
        Id='exp-bcd-dynamictick-off'; Name='[EXPERIMENTAL] BCD: disabledynamictick'; Name_EN='[EXPERIMENTAL] disabledynamictick'; Category='Experimental'; Category_EN='Experimental'; Risk='Danger'; Hardware='All'; Default=$false
        Why='Cambia el timer del kernel. En hardware moderno suele causar DESYNC o peor latencia, no mejor. Solo para probar.'
        Why_EN='Changes kernel timer. On modern hardware it causes DESYNC or worse latency. Use only to test.'
        Apply={ param($id)
            $orig=Get-BcdValue 'disabledynamictick'
            Invoke-TweakCmd -TweakId $id -Action 'bcd.setvalue' -ApplyParams @{ Name='disabledynamictick'; Value='yes' } -RevertParams @{ Name='disabledynamictick'; Value="$orig" }
        }
    }
    [pscustomobject]@{
        Id='exp-hpet-off'; Name='[EXPERIMENTAL] Desactivar HPET'; Name_EN='[EXPERIMENTAL] Disable HPET'; Category='Experimental'; Category_EN='Experimental'; Risk='Danger'; Hardware='All'; Default=$false
        Why='Quita el temporizador de alta precision via BCD. Puede ayudar o causar inestabilidad segun el equipo. Mide antes/despues con LatencyMon.'
        Why_EN='Removes High Precision Event Timer. Can help or cause system instability depending on hardware.'
        Apply={ param($id)
            $orig=Get-BcdValue 'useplatformclock'
            if($null -eq $orig){ Write-Log 'useplatformclock ya esta ausente; no hay nada que cambiar.' 'INFO'; return }
            Invoke-TweakCmd -TweakId $id -Action 'bcd.setvalue' -ApplyParams @{ Name='useplatformclock'; Value='' } -RevertParams @{ Name='useplatformclock'; Value="$orig" }
        }
    }
    [pscustomobject]@{
        Id='exp-largesystemcache-WARN'; Informational=$true; Name='[NO en 8GB] LargeSystemCache'; Name_EN='[NO on 8GB] LargeSystemCache'; Category='Experimental'; Category_EN='Experimental'; Risk='Danger'; Hardware='All'; Default=$false
        Why='Prioriza cache de sistema sobre apps. En equipos con 8GB de RAM provoca MAS paginacion y stutter. Incluido solo como advertencia; no lo actives.'
        Why_EN='Prioritizes system cache over apps. On 8GB systems this causes heavy pagefiling and stutter. Included only as warning.'
        Apply={ param($id) Write-Log 'LargeSystemCache omitido: perjudicial con 8GB RAM.' 'WARN' }
    }


    [pscustomobject]@{
        Id='tool-dns-gaming'; Name='Aplicar DNS Gaming (Cloudflare + Google)'; Name_EN='Apply Gaming DNS (Cloudflare + Google)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Configura DNS de forma redundante (1.1.1.1 primario, 8.8.8.8 secundario) en todas las interfaces de red activas. Mejora la resolucion y previene superposicion.'
        Why_EN='Configures redundant DNS (1.1.1.1 primary, 8.8.8.8 secondary) on all active network interfaces. Improves resolution and prevents overlap.'
        Apply={ param($id)
            $map=Get-DnsRevertMap
            if($map.Count -eq 0){ throw 'No hay adaptadores activos para configurar DNS' }
            Invoke-TweakCmd -TweakId $id -Action 'dns.set' -ApplyParams @{ Map=$map } -RevertParams @{ Map=$map }
        }
    }
    [pscustomobject]@{
        Id='mem-clear-standby'; Name='Limpiar Standby List (Nativo)'; Name_EN='Clear Standby List (Native)'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Ejecuta codigo C# nativo para vaciar la Standby List, liberando RAM cacheada util en sistemas con 8GB.'
        Why_EN='Executes native C# code to clear the Windows Standby List, freeing cached RAM.'
        Apply={ param($id)
            Clear-StandbyMemory | Out-Null
            $script:TransientTweakChanged = $true
        }
    }
    
    # ====================== PACKS ======================
    [pscustomobject]@{
        Id='pack-bloatware-xbox'; Name='Bloatware & Xbox Pack'; Name_EN='Bloatware & Xbox Pack'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='[MACRO] Desactiva OneDrive, Xbox Game Bar/DVR y 4 servicios de Xbox. Contra: puede romper Xbox Game Pass, guardados en la nube, inicio de sesion Xbox (Minecraft/Forza) y la sincronizacion de OneDrive.'
        Why_EN='[MACRO] Disables OneDrive sync, Xbox Game Bar/DVR, and 4 Xbox services. Con: can break Xbox Game Pass, cloud saves, Xbox sign-in (Minecraft/Forza), and OneDrive backup.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC' -Value 1 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0 -Type DWord
            Set-ServiceStartup -TweakId $id -ServiceName 'XboxGipSvc' -StartType Disabled
            Set-ServiceStartup -TweakId $id -ServiceName 'XblAuthManager' -StartType Disabled
            Set-ServiceStartup -TweakId $id -ServiceName 'XblGameSave' -StartType Disabled
            Set-ServiceStartup -TweakId $id -ServiceName 'XboxNetApiSvc' -StartType Disabled
        }
    }
    [pscustomobject]@{
        Id='pack-privacy-advanced'; Name='Advanced Privacy Pack'; Name_EN='Advanced Privacy Pack'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='[MACRO] Bloquea rastreo extra, sugerencias de inicio, cortana web search y protege cuentas locales.'
        Why_EN='[MACRO] Blocks extra tracking, start menu suggestions, cortana web search and protects local accounts.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowSyncProviderNotifications' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' -Name 'SilentInstalledAppsEnabled' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search' -Name 'BingSearchEnabled' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'DisableLocalUserSecurityQuestions' -Value 1 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='sys-vbs-off'; Name='Desactivar VBS & Hyper-V'; Name_EN='Disable VBS & Hyper-V'; Category='Experimental'; Category_EN='Experimental'; Risk='Danger'; Hardware='All'; Default=$false
        Why='Desactiva Virtualization-based Security y aislamiento de nucleo. Mejora el rendimiento notablemente pero baja la seguridad frente a malware. PELIGROSO.'
        Why_EN='Disables Virtualization-based Security and Core Isolation. Noticeably improves performance but lowers malware security. DANGEROUS.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' -Name 'EnableVirtualizationBasedSecurity' -Value 0 -Type DWord
            $orig=Get-BcdValue 'hypervisorlaunchtype'
            Invoke-TweakCmd -TweakId $id -Action 'bcd.setvalue' -ApplyParams @{ Name='hypervisorlaunchtype'; Value='off' } -RevertParams @{ Name='hypervisorlaunchtype'; Value="$orig" }
        }
    }

    # ====================== NUEVOS TWEAKS MANUALES ======================
    [pscustomobject]@{
        Id='net-ipv6-off'; Name='Preferir IPv4 sobre IPv6'; Name_EN='Prefer IPv4 over IPv6'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Prefiere IPv4 sin apagar IPv6 del todo (0x20, valor documentado por Microsoft). Evita micro-cortes si tu proveedor maneja mal IPv6. Desactivarlo por completo (0xFF) causa retraso de arranque de ~5s.'
        Why_EN='Prefers IPv4 without fully disabling IPv6 (0x20, Microsoft-documented value). Avoids micro-stutters if your ISP handles IPv6 poorly. Fully disabling it (0xFF) causes a ~5s boot delay.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\TCPIP6\Parameters' -Name 'DisabledComponents' -Value 0x20 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='net-autotuning-normal'; Name='TCP Auto-Tuning: nivel normal'; Name_EN='TCP Auto-Tuning: normal level'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Permite que Windows ajuste la ventana de recepción TCP. Puede recuperar capacidad de transferencia si fue restringida por otra herramienta. No cambia la latencia UDP del juego ni garantiza reducir el ping. Guarda el nivel anterior para revertir.'
        Why_EN='Lets Windows adjust the TCP receive window. May recover throughput when another tool restricted it. Does not change game UDP latency or guarantee lower ping. Saves the prior level for restoration.'
        Apply={ param($id)
            $level=Get-TcpAutotuningLevel;if(-not $level){throw 'No se pudo leer el nivel original de TCP Auto-Tuning'}
            Invoke-TweakCmd -TweakId $id -Action 'tcp.autotuning' -ApplyParams @{Level='normal'} -RevertParams @{Level=$level}
        }
    }
    [pscustomobject]@{
        Id='net-autotuning-off'; Name='TCP Autotuning: Desactivado'; Name_EN='TCP Autotuning: Disabled'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Desactiva el ajuste de la ventana de recepción TCP. Reserva esta opción para diagnosticar incompatibilidades concretas: puede reducir la velocidad de transferencia y no demuestra menor latencia en juegos.'
        Why_EN='Disables TCP receive window tuning. Use only to investigate a specific compatibility issue: it may reduce throughput and does not establish lower gaming latency.'
        Apply={ param($id)
            $lvl=Get-TcpAutotuningLevel
            if(-not $lvl){ throw 'No se pudo leer el nivel original de TCP autotuning' }
            Invoke-TweakCmd -TweakId $id -Action 'tcp.autotuning' -ApplyParams @{ Level='disabled' } -RevertParams @{ Level=$lvl }
        }
    }
    [pscustomobject]@{
        Id='sys-memcompression-off'; Name='Desactivar Compresión de Memoria'; Name_EN='Disable Memory Compression'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Evita que la CPU gaste ciclos comprimiendo RAM. Ideal si tienes 16GB o más; si tienes poca RAM puede causar más paginación.'
        Why_EN='Prevents CPU from spending cycles compressing RAM. Ideal if you have 16GB+, on low RAM it might cause more paging.'
        Apply={ param($id)
            $enabled=(Get-MMAgent -ErrorAction Stop).MemoryCompression
            Invoke-TweakCmd -TweakId $id -Action 'mmagent.memcompression' -ApplyParams @{} -RevertParams @{ Enabled=[bool]$enabled }
        }
    }
    [pscustomobject]@{
        Id='game-warzone-priority'; Name='Call of Duty / Warzone (CPU + I/O)'; Name_EN='Call of Duty / Warzone (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para cod.exe (Call of Duty / Warzone).'
        Why_EN='Forces High CPU and Disk priority (IFEO) for cod.exe (Call of Duty / Warzone).'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\cod.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\cod.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-fc24-priority'; Name='EA Sports FC 24 (CPU + I/O)'; Name_EN='EA Sports FC 24 (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para FC24.exe.'
        Why_EN='Forces High CPU and Disk priority (IFEO) for FC24.exe.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FC24.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FC24.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-fivem-priority'; Name='FiveM / GTA V (CPU + I/O)'; Name_EN='FiveM / GTA V (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para los procesos de FiveM.'
        Why_EN='Forces High CPU and Disk priority (IFEO) for FiveM processes.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FiveM_b2699_GTAProcess.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FiveM_b2699_GTAProcess.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-fortnite-priority'; Name='Fortnite (CPU + I/O)'; Name_EN='Fortnite (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para FortniteClient-Win64-Shipping.exe.'
        Why_EN='Forces High CPU and Disk priority (IFEO) for Fortnite.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FortniteClient-Win64-Shipping.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\FortniteClient-Win64-Shipping.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-thefinals-priority'; Name='The Finals (CPU + I/O)'; Name_EN='The Finals (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para Discovery.exe (The Finals).'
        Why_EN='Forces High CPU and Disk priority (IFEO) for Discovery.exe (The Finals).'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\Discovery.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\Discovery.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-cs2-priority'; Name='Counter-Strike 2 (CPU + I/O)'; Name_EN='Counter-Strike 2 (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para cs2.exe.'
        Why_EN='Forces High CPU and Disk priority (IFEO) for cs2.exe.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\cs2.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\cs2.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='game-apex-priority'; Name='Apex Legends (CPU + I/O)'; Name_EN='Apex Legends (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Fuerza prioridad alta de CPU y Disco (IFEO) para r5apex.exe.'
        Why_EN='Forces High CPU and Disk priority (IFEO) for r5apex.exe.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\r5apex.exe\PerfOptions' -Name 'CpuPriorityClass' -Value 3 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\r5apex.exe\PerfOptions' -Name 'IoPriority' -Value 3 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='pack-allgames-priority'; Name='Todos los Juegos Competitivos (CPU + I/O)'; Name_EN='All Competitive Games (CPU + I/O)'; Category='Perfiles'; Category_EN='Profiles'; Risk='Safe'; Hardware='All'; Default=$false
        Why='[MACRO] Aplica prioridad alta de CPU y Disco (IFEO) a Valorant, CS2, Apex, Warzone, FC24, FiveM, Fortnite y The Finals de un solo golpe.'
        Why_EN='[MACRO] Applies High CPU and Disk priority (IFEO) to Valorant, CS2, Apex, Warzone, FC24, FiveM, Fortnite and The Finals at once.'
        Apply={ param($id)
            $exes = @('VALORANT-Win64-Shipping.exe', 'cs2.exe', 'r5apex.exe', 'cod.exe', 'FC24.exe', 'FiveM_b2699_GTAProcess.exe', 'FortniteClient-Win64-Shipping.exe', 'Discovery.exe')
            foreach($exe in $exes) {
                Set-RegValue -TweakId $id -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$exe\PerfOptions" -Name 'CpuPriorityClass' -Value 3 -Type DWord
                Set-RegValue -TweakId $id -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$exe\PerfOptions" -Name 'IoPriority' -Value 3 -Type DWord
            }
        }
    }

    # ====================== SERVICIOS & SISTEMA (v1.1) ======================
    [pscustomobject]@{
        Id='svc-diagtrack-off'; Name='Desactivar servicio de telemetria (DiagTrack)'; Name_EN='Disable Telemetry Service (DiagTrack)'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Detiene y desactiva "Connected User Experiences and Telemetry". Menos CPU, disco y red en segundo plano. No afecta a Windows Update. Reversible.'
        Why_EN='Stops and disables "Connected User Experiences and Telemetry". Less background CPU, disk and network usage. Does not affect Windows Update. Reversible.'
        Apply={ param($id) Set-ServiceStartup -TweakId $id -ServiceName 'DiagTrack' -StartType Disabled }
    }
    [pscustomobject]@{
        Id='svc-sysmain-manual'; Name='SysMain (Superfetch) a Manual'; Name_EN='SysMain (Superfetch) to Manual'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        Why='SysMain precarga apps y compite por RAM y disco. Con 8GB y SSD suele dar mas stutter que beneficio. A Manual deja de precargar; si notas cargas mas lentas, revierte.'
        Why_EN='SysMain preloads apps and competes for RAM and disk. On 8GB + SSD it often causes more stutter than benefit. Manual stops preloading; revert if load times worsen.'
        Apply={ param($id) Set-ServiceStartup -TweakId $id -ServiceName 'SysMain' -StartType Manual }
    }
    [pscustomobject]@{
        Id='svc-wsearch-manual'; Name='Windows Search (indexador) a Manual'; Name_EN='Windows Search (Indexer) to Manual'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='El indexador consume disco y CPU en segundo plano. A Manual sigue arrancando si una app lo pide, pero deja de indexar constantemente. Contra: la busqueda del menu inicio sera mas lenta.'
        Why_EN='The indexer consumes background disk and CPU. On Manual it still starts when an app requests it, but stops constant indexing. Con: Start Menu search becomes slower.'
        Apply={ param($id) Set-ServiceStartup -TweakId $id -ServiceName 'WSearch' -StartType Manual }
    }
    [pscustomobject]@{
        Id='net-ndu-off'; Name='Desactivar driver Ndu (uso de datos)'; Name_EN='Disable Ndu Driver (Data Usage)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='El driver Network Data Usage es causa documentada de latencia DPC y fugas de memoria no paginada. Contra: pierdes las estadisticas de uso de red por app. Requiere reinicio.'
        Why_EN='The Network Data Usage driver is a documented cause of DPC latency and nonpaged pool leaks. Con: you lose per-app network usage stats. Requires reboot.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\Ndu' -Name 'Start' -Value 4 -Type DWord }
    }
    [pscustomobject]@{
        Id='sys-startup-delay-off'; Name='Quitar retardo de apps de inicio'; Name_EN='Remove Startup Apps Delay'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Windows retrasa ~10s el arranque de las apps de inicio tras el logon. A 0 arrancan de inmediato (Discord, launcher, etc. listos antes).'
        Why_EN='Windows delays startup apps by ~10s after logon. At 0 they launch immediately (Discord, launchers, etc. ready sooner).'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Serialize' -Name 'StartupDelayInMSec' -Value 0 -Type DWord }
    }

    # ====================== COMPETITIVO & SISTEMA (v2.1) ======================
    [pscustomobject]@{
        Id='pack-telemetry-tasks'; Name='Desactivar tareas de telemetria programadas'; Name_EN='Disable Scheduled Telemetry Tasks'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='[MACRO] Desactiva Compatibility Appraiser, ProgramDataUpdater, CEIP y DiskDiagnostic: tareas que despiertan en cualquier momento y causan picos de disco/CPU en mitad de partida.'
        Why_EN='[MACRO] Disables Compatibility Appraiser, ProgramDataUpdater, CEIP and DiskDiagnostic: tasks that wake up at any time and cause disk/CPU spikes mid-game.'
        Apply={ param($id)
            $tasks=@(
                '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser'
                '\Microsoft\Windows\Application Experience\ProgramDataUpdater'
                '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator'
                '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip'
                '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'
            )
            $original=Get-TaskOriginalParams $tasks
            $disabled=@($original | ForEach-Object { @{ Path=$_.Path; Enable=$false } })
            Invoke-TweakCmd -TweakId $id -Action 'schtasks.state' -ApplyParams @{ Tasks=$disabled } -RevertParams @{ Tasks=$original }
        }
    }
    [pscustomobject]@{
        Id='net-qos-fortnite'; Name='QoS DSCP para Fortnite'; Name_EN='QoS DSCP for Fortnite'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Marca el trafico de FortniteClient-Win64-Shipping.exe con DSCP 46 (Expedited Forwarding) para que routers compatibles lo prioricen.'
        Why_EN='Marks FortniteClient-Win64-Shipping.exe traffic with DSCP 46 (Expedited Forwarding) so compatible routers prioritize it.'
        Apply={ param($id)
            $p='HKLM:\SOFTWARE\Policies\Microsoft\Windows\QoS\FortniteClient-Win64-Shipping.exe'
            Set-RegValue -TweakId $id -Path $p -Name 'Application Name' -Value 'FortniteClient-Win64-Shipping.exe' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Version' -Value '1.0' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Protocol' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'DSCP Value' -Value '46' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Throttle Rate' -Value '-1' -Type String
        }
    }
    [pscustomobject]@{
        Id='net-qos-thefinals'; Name='QoS DSCP para The Finals'; Name_EN='QoS DSCP for The Finals'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Marca el trafico de Discovery.exe (The Finals) con DSCP 46 para que routers compatibles lo prioricen.'
        Why_EN='Marks Discovery.exe (The Finals) traffic with DSCP 46 so compatible routers prioritize it.'
        Apply={ param($id)
            $p='HKLM:\SOFTWARE\Policies\Microsoft\Windows\QoS\Discovery.exe'
            Set-RegValue -TweakId $id -Path $p -Name 'Application Name' -Value 'Discovery.exe' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Version' -Value '1.0' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Protocol' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote IP Prefix Length' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Local Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Remote Port' -Value '*' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'DSCP Value' -Value '46' -Type String
            Set-RegValue -TweakId $id -Path $p -Name 'Throttle Rate' -Value '-1' -Type String
        }
    }
    [pscustomobject]@{
        Id='sys-ntfs-lastaccess-off'; Name='NTFS: desactivar timestamp de ultimo acceso'; Name_EN='NTFS: Disable Last Access Timestamp'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Desactiva actualizaciones de la hora de ultimo acceso. Puede afectar aplicaciones de backup y archivo. Captura el estado real con fsutil y lo restaura al revertir; no asume el valor de una clave ausente.'
        Why_EN='Disables last-access timestamp updates. May affect backup and archival software. Captures and restores the real fsutil state instead of assuming a missing registry value.'
        Apply={ param($id)
            $value=Get-FsutilLastAccessIndex
            Invoke-TweakCmd -TweakId $id -Action 'fsutil.lastaccess' -ApplyParams @{} -RevertParams @{Value=$value;HadValue=$true;Captured=$true}
        }
    }
    [pscustomobject]@{
        Id='svc-edgeupdate-manual'; Name='Edge Update a Manual'; Name_EN='Edge Update to Manual'; Category='Sistema'; Category_EN='System'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Los servicios edgeupdate/edgeupdatem despiertan en cualquier momento para buscar actualizaciones de Edge. A Manual siguen funcionando cuando abres Edge, pero no de fondo.'
        Why_EN='The edgeupdate/edgeupdatem services wake up at any time to check for Edge updates. On Manual they still work when you open Edge, just not in the background.'
        Apply={ param($id)
            Set-ServiceStartup -TweakId $id -ServiceName 'edgeupdate' -StartType Manual
            Set-ServiceStartup -TweakId $id -ServiceName 'edgeupdatem' -StartType Manual
        }
    }
    [pscustomobject]@{
        Id='power-boost-aggressive'; Name='CPU Boost agresivo (solo enchufado)'; Name_EN='Aggressive CPU Boost (plugged in only)'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Pone el modo boost del procesador en "Aggressive" para el perfil de corriente alterna (AC). Sube frecuencias mas rapido y las mantiene. Contra: mas calor en laptop; en bateria no se toca.'
        Why_EN='Sets the processor boost mode to "Aggressive" for the AC power profile. Ramps clocks faster and holds them. Con: more heat on laptops; battery profile untouched.'
        Apply={ param($id)
            $orig=Get-PowerSettingIndex 'SUB_PROCESSOR' 'PERFBOOSTMODE'
            # Default de Windows cuando no hay valor explicito: boost "Enabled" (1).
            $ac=if($null -ne $orig.Ac){ [int]$orig.Ac } else { 1 }
            $dc=if($null -ne $orig.Dc){ [int]$orig.Dc } else { 1 }
            if($null -eq $orig.Ac -or $null -eq $orig.Dc){ throw 'No se pudo leer el boost original' }
            $scheme=Get-ActivePowerSchemeGuid
            if(-not $scheme){ throw 'No se pudo leer el plan activo' }
            Invoke-TweakCmd -TweakId $id -Action 'power.boostmode' -ApplyParams @{ Scheme=$scheme } -RevertParams @{ Scheme=$scheme; Ac=$ac; Dc=$dc }
        }
    }
    [pscustomobject]@{
        Id='sys-global-timer-res'; Name='Resolucion de timer GLOBAL (estilo Win10)'; Name_EN='GLOBAL Timer Resolution (Win10 style)'; Category='Sistema'; Category_EN='System'; Risk='Medium'; Hardware='All'; Default=$false
        Why='En Win11 la resolucion de timer es por proceso. Esta clave restaura el comportamiento global para que las peticiones de timer de apps compatibles beneficien a todo el sistema. Requiere reinicio.'
        Why_EN='On Win11 timer resolution is per-process. This key restores global behavior so timer requests from compatible apps benefit all processes. Requires reboot.'
        Apply={ param($id) Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel' -Name 'GlobalTimerResolutionRequests' -Value 1 -Type DWord }
    }
    [pscustomobject]@{
        Id='adv-irq-spread'; Name='[AVANZADO] Repartir interrupciones GPU/USB (MSI spread)'; Name_EN='[ADVANCED] Spread GPU/USB Interrupts (MSI spread)'; Category='Experimental'; Category_EN='Experimental'; Risk='High'; Hardware='All'; Default=$false
        Why='Pone DevicePolicy=5 (spread MSI entre todos los nucleos) en la GPU NVIDIA y controladoras USB xHCI: en algunos equipos reduce picos de DPC que afectan al raton. En otros no cambia nada o empeora: mide con LatencyMon. Requiere reinicio. Reversible via journal.'
        Why_EN='Sets DevicePolicy=5 (spread MSI messages across all cores) on the NVIDIA GPU and xHCI USB controllers: on some systems it reduces DPC spikes that affect mouse input. On others it does nothing or worsens: measure with LatencyMon. Requires reboot. Reversible via journal.'
        Apply={ param($id)
            $insts=@()
            $gpu=Get-PnpDevice -Class Display -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'NVIDIA' } | Select-Object -First 1
            if($gpu){ $insts+=$gpu.InstanceId }
            Get-PnpDevice -Class USB -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'xHCI' } | ForEach-Object { $insts+=$_.InstanceId }
            if($insts.Count -eq 0){ Write-Log 'IRQ spread: no se encontraron dispositivos objetivo.' 'WARN'; return }
            foreach($inst in $insts){
                $p="HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters\Interrupt Management\Affinity Policy"
                Set-RegValue -TweakId $id -Path $p -Name 'DevicePolicy' -Value 5 -Type DWord
            }
        }
    }
    [pscustomobject]@{
        Id='net-msi-mode'; Name='Forzar MSI Mode en tarjeta de red'; Name_EN='Force MSI Mode on Network Adapter'; Category='Conectividad'; Category_EN='Connectivity'; Risk='High'; Hardware='All'; Default=$false
        Why='Message Signaled Interrupts (MSI) baja la latencia de procesamiento de paquetes en tu tarjeta de red activa. Solo aplica a tarjetas PCI/PCI-e internas. Reversible via journal.'
        Why_EN='Message Signaled Interrupts (MSI) lowers packet processing latency on your active network adapter. Only applies to internal PCI/PCI-e adapters. Reversible via journal.'
        Apply={ param($id)
            $adapters = Get-NetAdapter | Where-Object Status -eq 'Up'
            foreach($ad in $adapters){
                $dev = Get-PnpDevice -FriendlyName $ad.InterfaceDescription -Status OK -ErrorAction SilentlyContinue | Select-Object -First 1
                if($dev -and $dev.InstanceId -like 'PCI\*'){
                    $inst = $dev.InstanceId
                    $p = "HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                    Set-RegValue -TweakId $id -Path $p -Name 'MSISupported' -Value 1 -Type DWord
                }
            }
        }
    }
    [pscustomobject]@{
        Id='audio-msi-mode'; Name='Forzar MSI Mode en controlador de audio'; Name_EN='Force MSI Mode on Audio Controller'; Category='Sistema'; Category_EN='System'; Risk='High'; Hardware='All'; Default=$false
        Why='Fuerza el modo MSI en la controladora de audio principal (como Realtek o AMD High Definition Audio Controller) para reducir picos DPC y evitar micro-cortes de audio. Reversible via journal.'
        Why_EN='Forces MSI mode on the primary audio controller (like Realtek or AMD High Definition Audio Controller) to reduce DPC spikes and prevent audio micro-stutters. Reversible via journal.'
        Apply={ param($id)
            $devs = Get-PnpDevice -Status OK -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -match 'High Definition Audio|Audio CoProcessor' }
            foreach($dev in $devs){
                if($dev.InstanceId -like 'PCI\*'){
                    $inst = $dev.InstanceId
                    $p = "HKLM:\SYSTEM\CurrentControlSet\Enum\$inst\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
                    Set-RegValue -TweakId $id -Path $p -Name 'MSISupported' -Value 1 -Type DWord
                }
            }
        }
    }
    [pscustomobject]@{
        Id='net-tcp-latency'; Name='Optimizar latencia TCP (NoDelay + ACK Frequency)'; Name_EN='Optimize TCP Latency (NoDelay + ACK Frequency)'; Category='Conectividad'; Category_EN='Connectivity'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Configura TCPNoDelay y TcpAckFrequency en las interfaces. Afecta tráfico TCP y depende de la aplicación; no modifica directamente los paquetes UDP de los juegos ni garantiza reducir lag.'
        Why_EN='Sets TCPNoDelay and TcpAckFrequency on interfaces. Affects TCP traffic and depends on the application; does not directly change game UDP packets or guarantee lower lag.'
        Apply={ param($id)
            $paths = Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
            foreach($p in $paths){
                Set-RegValue -TweakId $id -Path $p -Name 'TcpAckFrequency' -Value 1 -Type DWord
                Set-RegValue -TweakId $id -Path $p -Name 'TCPNoDelay' -Value 1 -Type DWord
            }
        }
    }
    [pscustomobject]@{
        Id='sys-hvci-off'; Name='Desactivar Integridad de memoria (HVCI / Core Isolation)'; Name_EN='Disable Memory Integrity (HVCI / Core Isolation)'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Desactiva HVCI (Hypervisor-Enforced Code Integrity) sin apagar Hyper-V/WSL2. Puede mejorar rendimiento en juegos manteniendo virtualizacion disponible. Contra: reduce la proteccion de integridad de nucleo de Windows frente a drivers maliciosos. Requiere reinicio. Reversible via journal.'
        Why_EN='Disables HVCI (Hypervisor-Enforced Code Integrity) without turning off Hyper-V/WSL2. Can improve gaming overhead while keeping virtualization available. Con: lowers Windows kernel code integrity protection against malicious drivers. Requires reboot. Reversible via journal.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard' -Name 'HypervisorEnforcedCodeIntegrity' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' -Name 'Enabled' -Value 0 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='gfx-windowed-flip-on'; Name='Optimizaciones para juegos en ventana (DXGI Flip Model)'; Name_EN='Optimizations for Windowed Games (DXGI Flip Model)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Safe'; Hardware='All'; Default=$false
        Why='Activa SwapEffectUpgradeEnable=1 en DirectXUserGlobalSettings para usar Flip Model y reducir latencia en juegos en ventana sin bordes en Windows 11.'
        Why_EN='Enables SwapEffectUpgradeEnable=1 in DirectXUserGlobalSettings to use Flip Model and reduce borderless windowed latency on Windows 11.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' -Name 'DirectXUserGlobalSettings' -Value 'SwapEffectUpgradeEnable=1;' -Type String
        }
    }
    [pscustomobject]@{
        Id='nv-silk-unhide'; Name='NVIDIA: habilitar opcion SILK / Smoothness (FTS)'; Name_EN='NVIDIA: Unhide SILK / Smoothness Option (FTS)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Safe'; Hardware='NVIDIA'; Default=$false
        Why='Habilita la clave EnableRID61684 en nvlddmkm\FTS para exponer ajustes avanzados de suavizado/latencia en el driver NVIDIA.'
        Why_EN='Enables EnableRID61684 under nvlddmkm\FTS to expose advanced smoothness/latency settings in the NVIDIA driver.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\FTS' -Name 'EnableRID61684' -Value 1 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='io-data-queue-16'; Name='Perifericos: colas de teclado y raton en 16'; Name_EN='Peripherals: Keyboard & Mouse Data Queue Size 16'; Category='Rendimiento'; Category_EN='Performance'; Risk='Medium'; Hardware='All'; Default=$false
        Why='Reduce MouseDataQueueSize y KeyboardDataQueueSize a 16 (0x10) para acotar el buffer de entrada en ratones de alto polling rate. Requiere reinicio. Reversible via journal.'
        Why_EN='Sets MouseDataQueueSize and KeyboardDataQueueSize to 16 (0x10) to tighten input buffering on high polling-rate mice. Requires reboot. Reversible via journal.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters' -Name 'KeyboardDataQueueSize' -Value 16 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters' -Name 'MouseDataQueueSize' -Value 16 -Type DWord
        }
    }
    [pscustomobject]@{
        Id='amd-safe-tweaks'; Name='AMD: ajustes seguros de driver (sin Chill/Boost/Telemetria)'; Name_EN='AMD: Safe Driver Tweaks (Chill/Boost/Telemetry Off)'; Category='Gráficos'; Category_EN='Graphics'; Risk='Safe'; Hardware='AMDGpu'; Default=$false
        Why='Desactiva telemetria/animaciones de Adrenalin, Radeon Chill y Radeon Boost sin tocar ULPS ni forzar relojes fijos. Reversible via journal.'
        Why_EN='Disables Adrenalin telemetry/animations, Radeon Chill, and Radeon Boost without touching ULPS or forcing fixed clocks. Reversible via journal.'
        Apply={ param($id)
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\AMD\CN' -Name 'AutoUpdate' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\AMD\CN' -Name 'AllowWebContent' -Value 'false' -Type String
            Set-RegValue -TweakId $id -Path 'HKCU:\Software\AMD\CN' -Name 'AnimationEffect' -Value 'false' -Type String
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000' -Name 'KMD_ChillEnabled' -Value 0 -Type DWord
            Set-RegValue -TweakId $id -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}\0000' -Name 'KMD_RadeonBoostEnabled' -Value 0 -Type DWord
        }
    }
)

function Get-Catalog {
    if ($script:Lang -eq 'EN') {
        $script:Catalog | Select-Object Id, Risk, Hardware, Default, Apply, Informational, 
            @{Name='Name';Expression={$_.Name_EN}}, 
            @{Name='Category';Expression={$_.Category_EN}}, 
            @{Name='Why';Expression={$_.Why_EN}}
    } else {
        $script:Catalog
    }
}

