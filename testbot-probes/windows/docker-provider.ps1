# Which Docker context and engine the runner is on.
"context: $(docker context show 2>&1)"
docker version --format 'server: {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' 2>&1
docker info --format 'engine: {{.Name}}, {{.OperatingSystem}}, {{.NCPU}} CPUs, {{.MemTotal}} bytes' 2>&1
