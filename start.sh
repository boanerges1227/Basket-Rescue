#!/bin/sh
# Bring up the review console with both the official inventory and the synthetic order scenarios.
set -eu
cd "$(dirname "$0")"
./demo.sh
./transfer.sh init
./allocation.sh replay
./crunchco.sh
./web.sh
