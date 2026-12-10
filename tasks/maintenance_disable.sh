#!/bin/sh
# Task: pupexa::maintenance_disable (Linux / macOS)
# Deletes the maintenance file. Does nothing if the file does not exist.

set -e

if [ -e /etc/pupexa/maintenance ]; then
  rm -f /etc/pupexa/maintenance
  echo "Maintenance mode is OFF."
else
  echo "Maintenance mode was already OFF. Nothing to do."
fi
