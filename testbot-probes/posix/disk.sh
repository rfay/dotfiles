# Free disk on the system volume and the home directory, and Docker's usage.
df -h / "$HOME"
docker system df 2>&1
