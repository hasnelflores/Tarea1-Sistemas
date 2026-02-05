# Script de Diagnostico Windows
Clear-Host
Write-Host "--- REPORTE DE SISTEMA ---"
Get-Date
hostname
ipconfig
Test-Connection 192.168.50.20 -Count 1