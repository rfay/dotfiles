# Which Docker provider and context the runner is on. Never runs orb, colima
# or limactl commands that could start or switch a provider.
echo "context: $(docker context show 2>&1)"
docker version --format 'server: {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})' 2>&1
docker info --format 'engine: {{.Name}}, {{.OperatingSystem}}, {{.NCPU}} CPUs, {{.MemTotal}} bytes' 2>&1
