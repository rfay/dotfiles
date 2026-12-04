# Free space on each drive, and Docker's usage.
Get-PSDrive -PSProvider FileSystem | Format-Table Name, @{n='UsedGB'; e={[math]::Round($_.Used / 1GB, 1)}}, @{n='FreeGB'; e={[math]::Round($_.Free / 1GB, 1)}}
docker system df 2>&1
