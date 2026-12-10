# Task: pupexa::maintenance_enable (Windows)
# Creates the maintenance file and writes the reason into it.
# Puppet passes the task parameter "reason" as PowerShell parameter $reason.

param(
  [Parameter(Mandatory = $true)]
  [string]$reason
)

$ErrorActionPreference = 'Stop'

New-Item -ItemType Directory -Force -Path 'C:\ProgramData\pupexa' | Out-Null
Set-Content -Path 'C:\ProgramData\pupexa\maintenance' -Value $reason

Write-Output "Maintenance mode is ON. Reason: $reason"
