# The last socktainer job's log, kept until the next socktainer job starts.
tail -n 150 "$HOME/tmp/socktainer.log" 2>&1
