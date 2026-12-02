#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
bash usb/usb-starter.sh
echo ""
echo "Press Enter to close."
read -r _
