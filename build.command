#!/bin/bash
# Double-click in Finder to build, install and launch copy++.
cd "$(dirname "$0")"
./build.sh 2>&1 | tee build.log
echo "EXIT: ${PIPESTATUS[0]}" | tee -a build.log
