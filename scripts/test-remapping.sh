#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$task_root"
mkdir -p .build/integration
swiftc -module-cache-path "$task_root/.build/ModuleCache" Sources/HyperSpace/Models.swift Sources/HyperSpace/CapsLockRemapper.swift Tests/RemapIntegration.swift -o .build/integration/RemapIntegration
.build/integration/RemapIntegration
