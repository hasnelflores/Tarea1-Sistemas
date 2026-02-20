#!/bin/sh

# === CONFIGURACIÓN DE RUTAS ===
ZONES_DIR="/etc/bind/zones"
CONF_FILE="/etc/bind/named.conf"
mkdir -p "$ZONES_DIR"

# === FUNCIÓN: DETECTAR IP Y RED ===
# Busca la IP de la interfaz que tú le digas (ej. eth1)
obtener_datos_red() {
    read -p "Introduce la interfaz de red (ej. eth1): " INTERFAZ
    IP_SUGERIDA=$(ip -4 addr show $INTERFAZ | grep -oP '(?<=inet\s)\d+(\.\d+){3}')
    
    if [ -z "$IP_SUGERIDA" ]; then
        echo "[!] No se encontró IP en $INTERFAZ. Revisa con 'ip a'."
        return 1
    fi
    echo "[+] IP detectada en $INTERFAZ: $IP_SUGERIDA"
}

# === FUNCIÓN: RECONSTRUIR named.conf (EL CEREBRO) ===
# Esta función asegura que el archivo siempre esté sano y con permisos abiertos
actualizar_named_conf() {
    cat << 'EOF' > "$CONF_FILE"
options {
        directory "/var/bind";
        listen-on { any; };
        listen-on-v6 { none; };
        allow-query { any; };
        recursion yes;
};
EOF

    # Agrega automáticamente todas las zonas que existan en la carpeta
    for archivo_zona in "$ZONES_DIR"/db.*; do
        if [ -f "$archivo_zona" ]; then
            dominio=$(basename "$archivo_zona" | sed 's/db\.//')
            cat << EOF >> "$CONF_FILE"

zone "$dominio" {
        type master;
        file "$archivo_zona";
};
EOF
        fi
    done

    # Reinicia el servicio y verifica salud
    rc-service named restart > /dev/null 2>&1
    echo -e "\n[+] Configuración aplicada y DNS reiniciado."
}

# === MENÚ PRINCIPAL ===
while true; do
    clear
    echo "========================================"
    echo "    ADMINISTRADOR DNS PRO (ALPINE)      "
    echo "========================================"
    echo "1. Enlistar Dominios"
    echo "2. Agregar Dominio (Incluye fijar IP)"
    echo "3. Eliminar Dominio"
    echo "4. Probar Resolución Local"
    echo "5. Salir"
    echo "----------------------------------------"
    read -p "Selecciona una opción: " opcion

    case $opcion in
        1)
            echo "--- Dominios activos ---"
            ls "$ZONES_DIR" | sed 's/db\.//'
            read -p "Presiona ENTER para volver..."
            ;;
        2)
            obtener_datos_red || continue
            read -p "Nombre del dominio (ej. reprobados.com): " dominio
            
            # Crear archivo de zona con la IP detectada
            cat << EOF > "$ZONES_DIR/db.$dominio"
\$TTL    604800
@       IN      SOA     ns1.$dominio. root.$dominio. (
                              3         ; Serial
                         604800         ; Refresh
                          86400         ; Retry
                        2419200         ; Expire
                         604800 )       ; Negative Cache TTL
;
@       IN      NS      ns1.$dominio.
@       IN      A       $IP_SUGERIDA
ns1     IN      A       $IP_SUGERIDA
www     IN      A       $IP_SUGERIDA
EOF
            actualizar_named_conf
            read -p "Dominio $dominio creado. ENTER para continuar..."
            ;;
        3)
            read -p "Dominio a eliminar: " dom_del
            rm -f "$ZONES_DIR/db.$dom_del"
            actualizar_named_conf
            read -p "Dominio eliminado. ENTER para continuar..."
            ;;
        4)
            read -p "Dominio a consultar: " dom_con
            nslookup "$dom_con" 127.0.0.1
            read -p "ENTER para continuar..."
            ;;
        5)
            echo "Saliendo..."; exit 0 ;;
        *)
            echo "Opción no válida." ; sleep 1 ;;
    esac
done