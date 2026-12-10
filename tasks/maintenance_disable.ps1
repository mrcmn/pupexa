# Task: pupexa::maintenance_disable (Windows)
# Deletes the maintenance file. Does nothing if the file does not exist.

$ErrorActionPreference = 'Stop'

$file = 'C:\ProgramData\pupexa\maintenance'

if (Test-Path -Path $file) {
  Remove-Item -Path $file -Force
  Write-Output 'Maintenance mode is OFF.'
} else {
  Write-Output 'Maintenance mode was already OFF. Nothing to do.'
}
