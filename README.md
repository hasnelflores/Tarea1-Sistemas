# Tarea 1: Redes con Máquinas Virtuales

Este es el reporte de la práctica 1 de Administración de Sistemas. El objetivo principal fue conectar tres computadoras virtuales entre sí para simular una red pequeña.

##  ¿Qué herramientas usé?
* **VirtualBox:** Para crear las máquinas virtuales.
* **Sistemas Operativos:**
    * **Linux:** Una versión ligera (NixOS) para el servidor.
    * **Windows Server:** Para administrar la red.
    * **Windows 10:** Como equipo cliente para hacer las pruebas.

##  Cómo configuré la red
Para que todo funcionara bien, le puse dos adaptadores de red a cada máquina:
1.  **Uno para Internet (NAT):** Así puedo descargar cosas si hace falta.
2.  **Uno para la Red Interna:** Para que las máquinas se "vean" entre ellas sin salir a internet.

**Las Direcciones IP que asigné:**
* **Linux (Servidor):** `192.168.50.10`
* **Windows Server:** `192.168.50.20`
* **Windows 10 (Cliente):** `192.168.50.40`

> **Dato:** Tuve que configurar el Firewall en Windows para que me dejara hacer Ping, porque por defecto lo bloqueaba.

##  Los Scripts
Hice dos pequeños programas (scripts) para verificar que todo estuviera bien. Lo que hacen es mostrar en pantalla:
* El nombre de la computadora.
* La dirección IP que tiene puesta.
* Cuánto espacio libre queda en el disco.

Están subidos aquí como `tarea1_linux.sh` (para el de Linux) y `tarea1_windows.ps1` (para los de Windows).

---
**Alumno:** Hansel
**Materia:** Administración de Sistemas
