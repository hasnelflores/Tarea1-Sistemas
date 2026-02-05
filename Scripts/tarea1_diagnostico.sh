#!/bin/bash
# Script de Diagnostico Linux
echo "--- REPORTE LINUX ---"
date
hostname
ip addr show | grep inet
ping -c 2 192.168.50.20