Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# --- FUNCIONES DE SOPORTE ---
function Afirmar-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object Security.Principal.WindowsPrincipal($id)
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)) {
        throw "Ejecuta PowerShell COMO ADMINISTRADOR."
    }
}

function Probar-IPv4([string]$Ip) {
    if ([string]::IsNullOrWhiteSpace($Ip)) { return $false }
    $addr = $null
    if (-not [System.Net.IPAddress]::TryParse($Ip, [ref]$addr)) { return $false }
    return ($addr.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork)
}

function Leer-IPv4([string]$Prompt) {
    while ($true) {
        $ip = (Read-Host $Prompt).Trim()
        if (Probar-IPv4 $ip) { return $ip }
        Write-Host "IP invalida." -ForegroundColor Red
    }
}

function Leer-IPv4Opcional([string]$Prompt) {
    $ip = (Read-Host "$Prompt (Opcional, ENTER para omitir)").Trim()
    if ([string]::IsNullOrWhiteSpace($ip)) { return $null }
    if (Probar-IPv4 $ip) { return $ip }
    Write-Host "IP invalida, se omitira." -ForegroundColor Yellow
    return $null
}

# --- LÓGICA DE CÁLCULO DE RED ---
function Obtener-DireccionDeRed([string]$Ip) {
    $octetos = $Ip.Split('.')
    return "$($octetos[0]).$($octetos[1]).$($octetos[2]).0"
}

# --- 1. VERIFICAR ROL ---
function Verificar-Rol {
    Write-Host "`n[*] Verificando estado del Rol DHCP..." -ForegroundColor Cyan
    $f = Get-WindowsFeature -Name DHCP -ErrorAction SilentlyContinue
    if ($f.Installed) {
        Write-Host " [OK] El servidor DHCP esta INSTALADO." -ForegroundColor Green
        if ((Get-Service DHCPServer).Status -ne "Running") {
            Start-Service DHCPServer
            Write-Host " [!] Servicio iniciado automaticamente." -ForegroundColor Yellow
        }
    } else {
        Write-Host " [!] El servidor DHCP NO esta instalado." -ForegroundColor Red
    }
}

# --- 2. INSTALAR Y CONFIGURAR ---
function Instalar-Configurar-Maestro {
    try {
        Write-Host "`n[*] Instalando DHCP (Origen WIM)..." -ForegroundColor Cyan
        Install-WindowsFeature -Name DHCP -IncludeManagementTools -Source WIM:D:\sources\install.wim:2 -ErrorAction SilentlyContinue | Out-Null
        
        Import-Module DhcpServer
        
        # Entrada de datos
        $scopeName = (Read-Host "Nombre del ambito").Trim()
        
        Write-Host "`nEjemplo: Si ingresas rango 200.200.200.200 - 200.200.200.222" -ForegroundColor Yellow
        Write-Host "  - Servidor tomara: 200.200.200.200" -ForegroundColor Yellow
        Write-Host "  - DHCP repartira: 200.200.200.201 a 200.200.200.222`n" -ForegroundColor Yellow
        
        $startIp   = Leer-IPv4 "IP Inicial del rango"
        $endIp     = Leer-IPv4 "IP Final del rango"
        $gateway   = Leer-IPv4Opcional "Puerta de Enlace (Gateway)"
        $dns1      = Leer-IPv4Opcional "DNS Principal"
        $dns2      = Leer-IPv4Opcional "DNS Secundario"
        
        $segundos = Read-Host "Tiempo de concesion en SEGUNDOS"
        if ($segundos -notmatch '^\d+$') { $segundos = 3600 }
        $tiempoLease = New-TimeSpan -Seconds ([int]$segundos)

        # EL SERVIDOR TOMA LA IP INICIAL
        $serverIp = $startIp
        $scopeId  = Obtener-DireccionDeRed $startIp
        
        # EL RANGO DHCP EMPIEZA DESDE LA SIGUIENTE IP
        $octetos = $startIp.Split('.')
        $siguienteOcteto = [int]$octetos[3] + 1
        $dhcpStartIp = "$($octetos[0]).$($octetos[1]).$($octetos[2]).$siguienteOcteto"

        Write-Host "[*] Configurando IP $serverIp en Ethernet 2..." -ForegroundColor Yellow
        Get-NetIPAddress -InterfaceAlias "Ethernet 2" -AddressFamily IPv4 | Remove-NetIPAddress -Confirm:$false -ErrorAction SilentlyContinue
        New-NetIPAddress -InterfaceAlias "Ethernet 2" -AddressFamily IPv4 -IPAddress $serverIp -PrefixLength 24 | Out-Null

        # Configuración DHCP
        Write-Host "[*] Configurando ambito DHCP..." -ForegroundColor Yellow
        Get-DhcpServerv4Scope | Remove-DhcpServerv4Scope -Force -ErrorAction SilentlyContinue
        Add-DhcpServerv4Scope -Name $scopeName -StartRange $dhcpStartIp -EndRange $endIp -SubnetMask "255.255.255.0" -LeaseDuration $tiempoLease -State Active | Out-Null
        
        if ($gateway) { 
            Write-Host "[*] Configurando Gateway: $gateway" -ForegroundColor Yellow
            Set-DhcpServerv4OptionValue -ScopeId $scopeId -Router $gateway | Out-Null 
        }
        
        $listaDNS = @()
        if ($dns1) { $listaDNS += $dns1 }
        if ($dns2) { $listaDNS += $dns2 }
        if ($listaDNS.Count -gt 0) { 
            Write-Host "[*] Configurando DNS: $($listaDNS -join ', ')" -ForegroundColor Yellow
            Set-DhcpServerv4OptionValue -ScopeId $scopeId -DnsServer $listaDNS | Out-Null 
        }

        # CONFIGURACION PARA SERVIDOR STANDALONE (SIN DOMINIO)
        Write-Host "[*] Configurando servidor DHCP standalone..." -ForegroundColor Yellow
        
        # Deshabilitar verificacion de autorizacion de AD
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\DHCPServer\Parameters" -Name "DisableRogueDetection" -Value 1 -Type DWord -ErrorAction SilentlyContinue
        
        # Marcar configuracion de seguridad como completa
        Set-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12" -Name "ConfigurationState" -Value 2 -Type DWord -ErrorAction SilentlyContinue
        
        # Configurar enlace de red
        Write-Host "[*] Configurando enlace de red..." -ForegroundColor Yellow
        Set-DhcpServerv4Binding -InterfaceAlias "Ethernet 2" -BindingState $true -ErrorAction SilentlyContinue

        # Deshabilitar firewall
        Write-Host "[*] Deshabilitando firewall..." -ForegroundColor Yellow
        Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False
        
        # Reiniciar servicio
        Write-Host "[*] Reiniciando servicio DHCP..." -ForegroundColor Yellow
        Restart-Service DHCPServer -Force
        Start-Sleep -Seconds 3
        
        Write-Host "`n[+++] CONFIGURACION EXITOSA [+++]" -ForegroundColor Green
        Write-Host "     IP del Servidor: $serverIp" -ForegroundColor White
        Write-Host "     Rango DHCP para clientes: $dhcpStartIp - $endIp" -ForegroundColor White
        Write-Host "`n[*] Verificando estado del servicio..." -ForegroundColor Cyan
        
        $servicio = Get-Service DHCPServer
        if ($servicio.Status -eq "Running") {
            Write-Host " [OK] Servicio DHCP ejecutandose correctamente" -ForegroundColor Green
        } else {
            Write-Host " [ERROR] Servicio DHCP NO esta ejecutandose" -ForegroundColor Red
        }
        
    } catch {
        Write-Host "`n [!] ERROR: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# --- 3. MONITOREO ---
function Ver-Monitoreo {
    Write-Host "`n--- ESTADO DE CONCESIONES ---" -ForegroundColor Cyan
    try {
        $scopes = Get-DhcpServerv4Scope -ErrorAction SilentlyContinue
        if ($scopes) {
            foreach ($s in $scopes) {
                Write-Host "`nAmbito: $($s.Name) [$($s.ScopeId)]" -ForegroundColor White
                Write-Host "Rango: $($s.StartRange) - $($s.EndRange)" -ForegroundColor Yellow
                Write-Host "Estado: $($s.State)" -ForegroundColor Yellow
                
                # Obtener estadísticas del ámbito
                try {
                    $stats = Get-DhcpServerv4ScopeStatistics -ScopeId $s.ScopeId -ErrorAction SilentlyContinue
                    if ($stats) {
                        Write-Host "IPs en Uso: $($stats.InUse) | Disponibles: $($stats.Free) | Total: $($stats.AddressesInUse + $stats.AddressesFree)" -ForegroundColor Cyan
                    }
                } catch {
                    # Si falla, contar manualmente
                    Write-Host "Estadisticas no disponibles" -ForegroundColor Gray
                }
                
                # Mostrar concesiones activas
                Write-Host "`nConcesiones:" -ForegroundColor Yellow
                $leases = Get-DhcpServerv4Lease -ScopeId $s.ScopeId -ErrorAction SilentlyContinue
                if ($leases) {
                    $leases | Select-Object IPAddress, HostName, AddressState, ClientId | Format-Table -AutoSize
                } else {
                    Write-Host "  No hay concesiones activas" -ForegroundColor Gray
                }
            }
        } else { 
            Write-Host "No hay ambitos configurados." -ForegroundColor Yellow 
        }
    } catch { 
        Write-Host "Error al acceder al servidor: $($_.Exception.Message)" -ForegroundColor Red 
    }
}

# --- 4. DIAGNOSTICO ---
function Ver-Diagnostico {
    Write-Host "`n--- DIAGNOSTICO DEL SERVIDOR DHCP ---" -ForegroundColor Cyan
    
    # Estado del servicio
    Write-Host "`n[1] Estado del Servicio:" -ForegroundColor Yellow
    $servicio = Get-Service DHCPServer -ErrorAction SilentlyContinue
    if ($servicio) {
        Write-Host "    Estado: $($servicio.Status)" -ForegroundColor White
        Write-Host "    Tipo de inicio: $($servicio.StartType)" -ForegroundColor White
    } else {
        Write-Host "    Servicio NO instalado" -ForegroundColor Red
    }
    
    # Configuracion de red
    Write-Host "`n[2] Configuracion de Red (Ethernet 2):" -ForegroundColor Yellow
    try {
        $ip = Get-NetIPAddress -InterfaceAlias "Ethernet 2" -AddressFamily IPv4 -ErrorAction SilentlyContinue
        if ($ip) {
            Write-Host "    IP: $($ip.IPAddress)" -ForegroundColor White
            Write-Host "    Mascara: /$($ip.PrefixLength)" -ForegroundColor White
        } else {
            Write-Host "    Sin configuracion IPv4" -ForegroundColor Red
        }
    } catch {
        Write-Host "    Error al obtener configuracion" -ForegroundColor Red
    }
    
    # Ambitos configurados
    Write-Host "`n[3] Ambitos DHCP:" -ForegroundColor Yellow
    try {
        $scopes = Get-DhcpServerv4Scope -ErrorAction SilentlyContinue
        if ($scopes) {
            foreach ($s in $scopes) {
                Write-Host "    Nombre: $($s.Name)" -ForegroundColor White
                Write-Host "    Rango: $($s.StartRange) - $($s.EndRange)" -ForegroundColor White
                Write-Host "    Estado: $($s.State)" -ForegroundColor White
                Write-Host "    ---" -ForegroundColor Gray
            }
        } else {
            Write-Host "    Sin ambitos configurados" -ForegroundColor Yellow
        }
    } catch {
        Write-Host "    Error al obtener ambitos" -ForegroundColor Red
    }
    
    # Enlace de red
    Write-Host "`n[4] Enlaces de Red:" -ForegroundColor Yellow
    try {
        $bindings = Get-DhcpServerv4Binding -ErrorAction SilentlyContinue
        if ($bindings) {
            foreach ($b in $bindings) {
                Write-Host "    Interfaz: $($b.InterfaceAlias)" -ForegroundColor White
                Write-Host "    IP: $($b.IPAddress)" -ForegroundColor White
                Write-Host "    Activo: $($b.BindingState)" -ForegroundColor White
            }
        }
    } catch {
        Write-Host "    Error al obtener enlaces" -ForegroundColor Red
    }
    
    # Firewall
    Write-Host "`n[5] Estado del Firewall:" -ForegroundColor Yellow
    $fw = Get-NetFirewallProfile | Select-Object Name, Enabled
    $fw | Format-Table -AutoSize
}

# --- MENU PRINCIPAL ---
try {
    Afirmar-Admin
    do {
        Clear-Host
        Write-Host "====================================" -ForegroundColor Cyan
        Write-Host "    DHCP DINAMICO PROFESIONAL       " -ForegroundColor White -BackgroundColor DarkBlue
        Write-Host "====================================" -ForegroundColor Cyan
        Write-Host " 1. Verificar Rol"
        Write-Host " 2. INSTALAR Y CONFIGURAR TODO"
        Write-Host " 3. Monitoreo"
        Write-Host " 4. Diagnostico Completo"
        Write-Host " 5. Salir"
        
        $opt = (Read-Host "`nOpcion").Trim()
        switch ($opt) {
            "1" { Verificar-Rol }
            "2" { Instalar-Configurar-Maestro }
            "3" { Ver-Monitoreo }
            "4" { Ver-Diagnostico }
            "5" { exit }
        }
        Write-Host "`nPresione ENTER para continuar..."
        Read-Host | Out-Null
    } while ($true)
} catch { Write-Host "ERROR: $($_.Exception.Message)" }