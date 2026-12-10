#!/bin/sh
# Task: pupexa::maintenance_enable (Linux / macOS)
# Creates the maintenance file and writes the reason into it.
# Puppet passes the task parameter "reason" as environment variable PT_reason.

set -e

mkdir -p /etc/pupexa
printf '%s\n' "$PT_reason" > /etc/pupexa/maintenance

echo "Maintenance mode is ON. Reason: $PT_reason"
