# Portafolio de Prácticas - Administración de Sistemas

¡Hola! Bienvenido a mi repositorio. Aquí documento el desarrollo, configuración y automatización de servicios de red como parte de mis prácticas para la materia de Sistemas.

---

##  Estructura del Repositorio

Este repositorio está dividido por tareas, cada una contiene sus propios reportes, evidencias y scripts ejecutables:

###  [TAREA 2](./TAREA2) : Tarea 2: Automatización y Gestión del Servidor DHCP
En esta práctica se llevó a cabo la implementación de [escribe 2 o 3 cosas que hiciste en la tarea 2, por ejemplo: un bosque de Active Directory, creación de usuarios, etc.]. 
* **Objetivo:** [Escribe el objetivo, ej. Comprender la administración centralizada de usuarios].
* **Entorno:** Windows Server / Linux [Modifica según lo que usaste].

###  [TAREA 3](./TAREA3) : ⚙️ Automatización de DNS y DHCP (Windows/Linux)
Esta es la práctica más robusta del repositorio. Se desarrollaron scripts en PowerShell y Bash para el despliegue automático de roles críticos de red, eliminando la intervención manual y los errores humanos.
* **Características del Script de DHCP (Windows):** * Inyección automática de IP estática al servidor.
  * Cálculo matemático para validar y crear los *pools* de DHCP.
  * Implementación de idempotencia (valida si el rol ya existe antes de instalar).
* **Características del Script de DNS (Alpine Linux):**
  * Menú interactivo para el administrador.
  * Creación automatizada de Zonas de Búsqueda Directa.
  * Inserción de registros A y CNAME (`ej. reprobados.com` y `www`).

---

## 🛠️ Tecnologías y Herramientas Utilizadas
* **Sistemas Operativos:** Windows Server 2019/2022, Alpine Linux, Windows/Linux (Clientes).
* **Lenguajes de Scripting:** PowerShell (`.ps1`), Bash (`.sh`).
* **Servicios de Red:** DHCP (IPv4), DNS (Zonas directas, resolución de nombres).

---
*Desarrollado por [Hansel Israel Castro Flores / hasnelflores] - 2026*