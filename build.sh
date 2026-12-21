#!/bin/bash
# Build MacSweep and install it into /Applications.
exec "$(dirname "$0")/scripts/build.sh" --install
