#!/bin/ash

set -u

DHCP_PKG="dhcp"
DHCP_SVC="dhcpd"
DHCP_CONF="/etc/dhcp/dhcpd.conf"
DHCP_LEASES="/var/lib/dhcp/dhcpd.leases"
STATE_FILE="/etc/dhcp/dhcp_menu_state.env"

# COLORES ANSI
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BLUE='\033[1;34m'
WHITE='\033[1;37m'
GRAY='\033[0;37m'
NC='\033[0m' # Sin Color

pausa() { printf "\n${GRAY}Presiona Enter para continuar...${NC}" >&2; read -r _; }
es_root() { [ "$(id -u)" -eq 0 ]; }
requiere_root() { 
  es_root || { 
    printf "${RED}ERROR: Ejecuta como root. Ej: sudo sh $0${NC}\n" >&2
    exit 1
  }
}
existe_comando() { command -v "$1" >/dev/null 2>&1; }

asegurar_herramientas_ip() {
  if ! existe_comando ip; then
    printf "${YELLOW}Instalando iproute2 (comando ip)...${NC}\n" >&2
    apk add --no-cache iproute2 >&2 || return 1
  fi
  return 0
}

ip_a_vars() {
  ip="$1"; pref="$2"
  IFS='.' read -r a b c d <<EOF
$ip
EOF
  eval "${pref}1=\${a:-}"; eval "${pref}2=\${b:-}"; eval "${pref}3=\${c:-}"; eval "${pref}4=\${d:-}"
}

es_octeto() {
  o="$1"
  echo "$o" | grep -Eq '^[0-9]+$' || return 1
  [ "$o" -ge 0 ] 2>/dev/null && [ "$o" -le 255 ] 2>/dev/null
}

es_ipv4_valida() {
  ip="$1"
  case "$ip" in
    0.0.0.0|255.255.255.255) return 1 ;;
  esac
  echo "$ip" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || return 1
  ip_a_vars "$ip" "o"
  es_octeto "${o1:-}" && es_octeto "${o2:-}" && es_octeto "${o3:-}" && es_octeto "${o4:-}"
}

comparar_ip() {
  ip1="$1"; ip2="$2"
  ip_a_vars "$ip1" "a"
  ip_a_vars "$ip2" "b"
  for k in 1 2 3 4; do
    eval x=\$a$k; eval y=\$b$k
    [ "$x" -lt "$y" ] && { echo -1; return; }
    [ "$x" -gt "$y" ] && { echo 1; return; }
  done
  echo 0
}

sumar_uno_ip() {
  ip="$1"
  ip_a_vars "$ip" "t"
  a=${t1}; b=${t2}; c=${t3}; d=${t4}

  d=$((d+1))
  if [ "$d" -ge 256 ]; then d=0; c=$((c+1)); fi
  if [ "$c" -ge 256 ]; then c=0; b=$((b+1)); fi
  if [ "$b" -ge 256 ]; then b=0; a=$((a+1)); fi
  echo "$a.$b.$c.$d"
}

detectar_prefijo_por_ip() {
  ip="$1"
  ip_a_vars "$ip" "h"
  a=${h1}; b=${h2}
  if [ "$a" -eq 10 ]; then echo 8; return; fi
  if [ "$a" -eq 172 ] && [ "$b" -ge 16 ] && [ "$b" -le 31 ]; then echo 12; return; fi
  if [ "$a" -eq 192 ] && [ "$b" -eq 168 ]; then echo 24; return; fi
  echo 24
}

prefijo_a_mascara() {
  p="$1"
  o1=0; o2=0; o3=0; o4=0
  for idx in 1 2 3 4; do
    if [ "$p" -ge 8 ]; then
      oct=255; p=$((p-8))
    elif [ "$p" -gt 0 ]; then
      oct=$((256 - (1 << (8 - p)))); p=0
    else
      oct=0
    fi
    eval o$idx=$oct
  done
  echo "$o1.$o2.$o3.$o4"
}

direccion_red() {
  ip="$1"; mask="$2"
  ip_a_vars "$ip" "i"
  ip_a_vars "$mask" "m"
  n1=$(( i1 & m1 )); n2=$(( i2 & m2 )); n3=$(( i3 & m3 )); n4=$(( i4 & m4 ))
  echo "$n1.$n2.$n3.$n4"
}

direccion_broadcast() {
  net="$1"; mask="$2"
  ip_a_vars "$net" "n"
  ip_a_vars "$mask" "m"
  inv1=$((255 - m1)); inv2=$((255 - m2)); inv3=$((255 - m3)); inv4=$((255 - m4))
  b1=$(( n1 | inv1 )); b2=$(( n2 | inv2 )); b3=$(( n3 | inv3 )); b4=$(( n4 | inv4 ))
  echo "$b1.$b2.$b3.$b4"
}

misma_subred() {
  ip1="$1"; ip2="$2"; mask="$3"
  n1="$(direccion_red "$ip1" "$mask")"
  n2="$(direccion_red "$ip2" "$mask")"
  [ "$n1" = "$n2" ]
}

leer_requerido() {
  prompt="$1"
  while :; do
    printf "${WHITE}%s: ${NC}" "$prompt" >&2
    read -r v
    [ -n "${v:-}" ] && { echo "$v"; return; }
    printf "${RED}No puede ir vacio.${NC}\n" >&2
  done
}

leer_ipv4_requerida() {
  prompt="$1"
  while :; do
    printf "${WHITE}%s: ${NC}" "$prompt" >&2
    read -r ip
    if es_ipv4_valida "${ip:-}"; then echo "$ip"; return; fi
    printf "${RED}IPv4 invalida (o 0.0.0.0 / 255.255.255.255 no permitido).${NC}\n" >&2
  done
}

leer_ipv4_opcional() {
  prompt="$1 (opcional, Enter para omitir)"
  while :; do
    printf "${WHITE}%s: ${NC}" "$prompt" >&2
    read -r ip
    [ -z "${ip:-}" ] && { echo ""; return; }
    if es_ipv4_valida "$ip"; then echo "$ip"; return; fi
    printf "${RED}IPv4 invalida.${NC}\n" >&2
  done
}

elegir_interfaz() {
  asegurar_herramientas_ip || return 1
  printf "\n${CYAN}Interfaces disponibles:${NC}\n" >&2

  ifaces=$(ip -o link show | awk -F': ' '{print $2}' | sed 's/@.*//' | grep -v '^lo$')

  i=1
  for it in $ifaces; do
    ip4=$(ip -4 -o addr show dev "$it" 2>/dev/null | awk '{print $4}' | head -n1)
    st=$(ip -o link show dev "$it" 2>/dev/null | awk '{print $9}')
    printf "${YELLOW}  %d)${NC} ${WHITE}%s${NC}   ${GRAY}(%s)${NC}   ${GREEN}IPv4:%s${NC}\n" "$i" "$it" "${st:-?}" "${ip4:-none}" >&2
    i=$((i+1))
  done

  while :; do
    printf "\n${WHITE}Elige el numero de la interfaz para la red interna DHCP: ${NC}" >&2
    read -r n
    sel=$(echo "$ifaces" | awk -v n="$n" 'NR==n{print; exit}')
    [ -n "${sel:-}" ] && { echo "$sel"; return; }
    printf "${RED}Opcion invalida.${NC}\n" >&2
  done
}

esta_instalado() { apk info -e "$DHCP_PKG" >/dev/null 2>&1; }

guardar_interfaces() {
  iface="$1"; addr="$2"; mask="$3"
  mkdir -p /etc/network >/dev/null 2>&1 || true
  file="/etc/network/interfaces"
  tmp="/tmp/interfaces.$$"

  if [ -f "$file" ]; then
    awk -v IF="$iface" '
      BEGIN{skip=0}
      $1=="auto" && $2==IF {skip=1; next}
      $1=="iface" && $2==IF {skip=1; next}
      skip==1 { if ($1=="auto" || $1=="iface") {skip=0} }
      skip==0 {print}
    ' "$file" > "$tmp"
  else
    cat > "$tmp" <<EOF
auto lo
iface lo inet loopback

EOF
  fi

  cat >> "$tmp" <<EOF

auto $iface
iface $iface inet static
  address $addr
  netmask $mask
EOF

  mv "$tmp" "$file"
}

opcion_1_verificar() {
  printf "\n${CYAN}[*] Verificando estado del DHCP...${NC}\n"
  if esta_instalado; then 
    printf "${GREEN} [OK] ISC DHCP Server ($DHCP_PKG) esta INSTALADO.${NC}\n"
    if rc-service "$DHCP_SVC" status >/dev/null 2>&1; then
      printf "${GREEN} [OK] Servicio esta ejecutandose.${NC}\n"
    else
      printf "${YELLOW} [!] Servicio NO esta ejecutandose.${NC}\n"
    fi
  else 
    printf "${RED} [!] ISC DHCP Server ($DHCP_PKG) NO esta instalado.${NC}\n"
  fi
  pausa
}

opcion_2_instalar_configurar() {
  printf "\n${CYAN}=====================================${NC}\n"
  printf "${BLUE}   INSTALAR Y CONFIGURAR TODO${NC}\n"
  printf "${CYAN}=====================================${NC}\n\n"
  
  # PASO 1: INSTALAR
  printf "${CYAN}[*] Instalando ISC DHCP Server...${NC}\n"
  if esta_instalado; then
    printf "${YELLOW}Ya esta instalado.${NC}\n"
  else
    apk add --no-cache "$DHCP_PKG" || { printf "${RED}ERROR instalando paquete.${NC}\n"; pausa; return; }
    rc-update add "$DHCP_SVC" default >/dev/null 2>&1 || true
    printf "${GREEN}[OK] DHCP instalado.${NC}\n"
  fi
  
  # PASO 2: CONFIGURAR
  printf "\n${CYAN}[*] Iniciando configuracion...${NC}\n\n"
  
  IFACE="$(elegir_interfaz)" || { printf "${RED}No se pudo seleccionar interfaz.${NC}\n"; pausa; return; }

  SCOPE_NAME="$(leer_requerido "Nombre del ambito")"

  printf "\n${YELLOW}Ejemplo: Si ingresas rango 200.200.200.200 - 200.200.200.222${NC}\n"
  printf "${YELLOW}  - Servidor tomara: 200.200.200.200${NC}\n"
  printf "${YELLOW}  - DHCP repartira: 200.200.200.201 a 200.200.200.222${NC}\n\n"

  START_IP="$(leer_ipv4_requerida "IP Inicial del rango")"
  PREFIX="$(detectar_prefijo_por_ip "$START_IP")"
  MASK="$(prefijo_a_mascara "$PREFIX")"
  NET="$(direccion_red "$START_IP" "$MASK")"
  BCAST="$(direccion_broadcast "$NET" "$MASK")"

  printf "${CYAN}Mascara detectada: $MASK (/$PREFIX)${NC}\n"
  printf "${CYAN}Subred calculada: $NET${NC}\n"

  [ "$START_IP" = "$NET" ] && { printf "${RED}ERROR: La IP inicial no puede ser la direccion de red ($NET).${NC}\n"; pausa; return; }
  [ "$START_IP" = "$BCAST" ] && { printf "${RED}ERROR: La IP inicial no puede ser broadcast ($BCAST).${NC}\n"; pausa; return; }

  END_IP="$(leer_ipv4_requerida "IP Final del rango")"
  if ! misma_subred "$START_IP" "$END_IP" "$MASK"; then
    printf "${RED}ERROR: IP inicial y final NO estan en la misma subred.${NC}\n"
    pausa; return
  fi
  [ "$END_IP" = "$NET" ] && { printf "${RED}ERROR: La IP final no puede ser la direccion de red ($NET).${NC}\n"; pausa; return; }
  [ "$END_IP" = "$BCAST" ] && { printf "${RED}ERROR: La IP final no puede ser broadcast ($BCAST).${NC}\n"; pausa; return; }

  cmp="$(comparar_ip "$START_IP" "$END_IP")"
  [ "$cmp" -lt 0 ] || { printf "${RED}ERROR: El rango final debe ser MAYOR que el inicial.${NC}\n"; pausa; return; }

  # EL SERVIDOR TOMA LA IP INICIAL
  SERVER_IP="$START_IP"
  
  # EL POOL DHCP COMIENZA DESDE LA SIGUIENTE IP
  POOL_START_IP="$(sumar_uno_ip "$START_IP")"

  if ! misma_subred "$START_IP" "$POOL_START_IP" "$MASK"; then
    printf "${RED}ERROR: La IP inicial es demasiado alta. Usa otra IP inicial.${NC}\n"
    pausa; return
  fi
  cmp2="$(comparar_ip "$POOL_START_IP" "$END_IP")"
  [ "$cmp2" -le 0 ] || { printf "${RED}ERROR: END debe ser >= $POOL_START_IP${NC}\n"; pausa; return; }

  GATEWAY="$(leer_ipv4_opcional "Puerta de Enlace (Gateway)")"
  if [ -n "${GATEWAY:-}" ] && ! misma_subred "$START_IP" "$GATEWAY" "$MASK"; then
    printf "${RED}ERROR: El gateway debe estar en la misma subred.${NC}\n"
    pausa; return
  fi

  DNS1="$(leer_ipv4_opcional "DNS Principal")"
  DNS2=""
  if [ -n "${DNS1:-}" ]; then
    DNS2="$(leer_ipv4_opcional "DNS Secundario")"
  fi

  while :; do
    printf "${WHITE}Tiempo de concesion en SEGUNDOS: ${NC}" >&2
    read -r LEASE_SEC
    echo "${LEASE_SEC:-}" | grep -Eq '^[0-9]+$' || { printf "${RED}Debe ser entero.${NC}\n" >&2; continue; }
    [ "$LEASE_SEC" -ge 1 ] || { printf "${RED}Debe ser >= 1.${NC}\n" >&2; continue; }
    break
  done

  asegurar_herramientas_ip || { printf "${RED}No se pudo asegurar iproute2.${NC}\n"; pausa; return; }

  printf "\n${YELLOW}[*] Configurando IP $SERVER_IP/$PREFIX en $IFACE...${NC}\n"
  ip addr flush dev "$IFACE" scope global >/dev/null 2>&1 || true
  ip addr add "$SERVER_IP/$PREFIX" dev "$IFACE" || { printf "${RED}ERROR asignando IP.${NC}\n"; pausa; return; }
  ip link set "$IFACE" up >/dev/null 2>&1 || true
  guardar_interfaces "$IFACE" "$SERVER_IP" "$MASK"

  mkdir -p /etc/dhcp /var/lib/dhcp >/dev/null 2>&1 || true
  touch "$DHCP_LEASES" >/dev/null 2>&1 || true

  [ -f "$DHCP_CONF" ] && cp "$DHCP_CONF" "${DHCP_CONF}.bak.$(date +%Y%m%d%H%M%S)" >/dev/null 2>&1 || true

  printf "${YELLOW}[*] Configurando ambito DHCP...${NC}\n"

  # Crear configuración ISC DHCP
  cat > "$DHCP_CONF" <<EOF
# ISC DHCP Server Configuration - $SCOPE_NAME
authoritative;
ddns-update-style none;

default-lease-time $LEASE_SEC;
max-lease-time $LEASE_SEC;

subnet $NET netmask $MASK {
  range $POOL_START_IP $END_IP;
EOF

  if [ -n "${GATEWAY:-}" ]; then
    printf "${YELLOW}[*] Configurando Gateway: $GATEWAY${NC}\n"
    echo "  option routers $GATEWAY;" >> "$DHCP_CONF"
  fi

  if [ -n "${DNS1:-}" ]; then
    printf "${YELLOW}[*] Configurando DNS: $DNS1${NC}\n"
    if [ -n "${DNS2:-}" ]; then
      echo "  option domain-name-servers $DNS1, $DNS2;" >> "$DHCP_CONF"
    else
      echo "  option domain-name-servers $DNS1;" >> "$DHCP_CONF"
    fi
  fi

  cat >> "$DHCP_CONF" <<EOF
  option subnet-mask $MASK;
  option broadcast-address $BCAST;
}
EOF

  cat > "$STATE_FILE" <<EOF
SCOPE_NAME="$SCOPE_NAME"
IFACE="$IFACE"
SERVER_IP="$SERVER_IP/$PREFIX"
SUBNET="$NET"
NETMASK="$MASK"
POOL="$POOL_START_IP - $END_IP"
GATEWAY="${GATEWAY:-}"
DNS1="${DNS1:-}"
DNS2="${DNS2:-}"
LEASE_SEC="$LEASE_SEC"
EOF

  # Configurar en qué interfaz escucha
  mkdir -p /etc/conf.d >/dev/null 2>&1 || true
  echo "DHCPD_IFACE=\"$IFACE\"" > /etc/conf.d/dhcpd

  printf "${YELLOW}[*] Reiniciando servicio DHCP...${NC}\n"
  rc-update add "$DHCP_SVC" default >/dev/null 2>&1 || true
  rc-service "$DHCP_SVC" restart 2>&1 | grep -v "WARNING" || true

  printf "\n${GREEN}[+++] CONFIGURACION EXITOSA [+++]${NC}\n"
  printf "${WHITE}     IP del Servidor: $SERVER_IP/$PREFIX${NC}\n"
  printf "${WHITE}     Rango DHCP para clientes: $POOL_START_IP - $END_IP${NC}\n"
  
  printf "\n${CYAN}[*] Verificando estado del servicio...${NC}\n"
  sleep 2
  if rc-service "$DHCP_SVC" status >/dev/null 2>&1; then
    printf "${GREEN} [OK] Servicio DHCP ejecutandose correctamente${NC}\n"
  else
    printf "${RED} [ERROR] Servicio DHCP NO esta ejecutandose${NC}\n"
    printf "${YELLOW} [!] Revisa los logs: cat /var/log/messages | tail -20${NC}\n"
  fi
  
  pausa
}

opcion_3_monitoreo() {
  printf "\n${CYAN}--- ESTADO DE CONCESIONES ---${NC}\n"
  
  if ! esta_instalado; then 
    printf "${RED}DHCP no esta instalado.${NC}\n"
    pausa
    return
  fi

  printf "\n${YELLOW}[1] Estado del Servicio ($DHCP_SVC):${NC}\n"
  if rc-service "$DHCP_SVC" status >/dev/null 2>&1; then
    printf "${GREEN}    Estado: Running${NC}\n"
  else
    printf "${RED}    Estado: Stopped${NC}\n"
  fi

  if [ ! -f "$STATE_FILE" ]; then
    printf "\n${YELLOW}No hay configuracion todavia.${NC}\n"
    pausa
    return
  fi

  printf "\n${YELLOW}[2] Configuracion del Ambito:${NC}\n"
  if [ -f "$STATE_FILE" ]; then
    . "$STATE_FILE"
    printf "${WHITE}    Ambito: ${SCOPE_NAME:-}${NC}\n"
    printf "${WHITE}    Interfaz: ${IFACE:-}${NC}\n"
    printf "${WHITE}    IP del Servidor: ${SERVER_IP:-}${NC}\n"
    printf "${WHITE}    Subred: ${SUBNET:-} / ${NETMASK:-}${NC}\n"
    printf "${WHITE}    Rango DHCP: ${POOL:-}${NC}\n"
    printf "${WHITE}    Gateway: ${GATEWAY:-<omitido>}${NC}\n"
    if [ -n "${DNS1:-}" ]; then
      printf "${WHITE}    DNS primario: ${DNS1:-}${NC}\n"
      printf "${WHITE}    DNS secundario: ${DNS2:-<omitido>}${NC}\n"
    else
      printf "${WHITE}    DNS: <omitido>${NC}\n"
    fi
    printf "${WHITE}    Tiempo concesion: ${LEASE_SEC:-} segundos${NC}\n"
  fi

  printf "\n${YELLOW}[3] Concesiones Activas:${NC}\n"
  if [ -f "$DHCP_LEASES" ]; then
    lease_count=$(grep -c "^lease " "$DHCP_LEASES" 2>/dev/null || echo "0")
    if [ "$lease_count" -gt 0 ]; then
      printf "${GREEN}    Total de concesiones: $lease_count${NC}\n\n"
      printf "${CYAN}%-17s %-20s %-15s${NC}\n" "IP Address" "MAC Address" "Estado"
      printf "${GRAY}%-17s %-20s %-15s${NC}\n" "---------" "-----------" "------"
      
      awk '
        /^lease / {ip=$2; active=0}
        /hardware ethernet/ {mac=$3; gsub(";","",mac)}
        /binding state active/ {active=1}
        /^}/ && active==1 {printf "%-17s %-20s %-15s\n", ip, mac, "Active"; ip=""; mac=""; active=0}
      ' "$DHCP_LEASES" | tail -20 | while read line; do
        printf "${WHITE}$line${NC}\n"
      done
    else
      printf "${GRAY}    No hay concesiones activas${NC}\n"
    fi
  else
    printf "${GRAY}    Aun no hay archivo de leases${NC}\n"
  fi
  
  pausa
}

menu() {
  while :; do
    clear 2>/dev/null || true
    printf "${CYAN}=====================================${NC}\n"
    printf "${BLUE}    DHCP DINAMICO PROFESIONAL       ${NC}\n"
    printf "${WHITE}     Alpine Linux (ISC DHCP)        ${NC}\n"
    printf "${CYAN}=====================================${NC}\n"
    printf " ${YELLOW}1.${NC} Verificar Rol\n"
    printf " ${YELLOW}2.${NC} INSTALAR Y CONFIGURAR TODO\n"
    printf " ${YELLOW}3.${NC} Monitoreo\n"
    printf " ${YELLOW}4.${NC} Salir\n"
    printf "${CYAN}=====================================${NC}\n"
    printf "\n${WHITE}Opcion: ${NC}"
    read -r opt
    case "${opt:-}" in
      1) opcion_1_verificar ;;
      2) opcion_2_instalar_configurar ;;
      3) opcion_3_monitoreo ;;
      4) printf "${GREEN}Saliendo...${NC}\n"; exit 0 ;;
      *) printf "${RED}Opcion invalida.${NC}\n"; pausa ;;
    esac
  done
}

requiere_root
menu
