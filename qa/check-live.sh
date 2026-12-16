#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
[[ "${1:-}" =~ ^[a-zA-Z0-9_]+$ && "$1" != "before" ]] || { echo "Choose a new run identifier"; exit 2; }
mkdir -p build
for file in qa/live/"$1"-*.png(N); do rm "$file"; done
swiftc -O Sources/{Buster,Campfire,Chooser,Companion,Party,Support,Updates}.swift qa/live/main.swift -o build/LiveTest
build/LiveTest "$1" | tee "qa/live/$1.log"
python3 qa/live/verify.py "$1" --camp --sound | tee -a "qa/live/$1.log"
