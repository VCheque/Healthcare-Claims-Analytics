#!/usr/bin/env bash
set -euo pipefail
CSV_PATH="${1:-}"; TBL="${2:-}"; SCHEMA="${3:-desyn}"
[[ -f "$CSV_PATH" && -n "$TBL" ]] || { echo "Usage: $0 /path/file.csv table_name [schema]"; exit 1; }

HDR=$(head -1 "$CSV_PATH" | tr -d '\r')
SQL=$(
  awk -F',' -v tbl="$TBL" -v sch="$SCHEMA" '
    BEGIN {
      print "CREATE SCHEMA IF NOT EXISTS " sch ";";
      print "DROP TABLE IF EXISTS " sch "." tbl ";";
      print "CREATE TABLE " sch "." tbl " (";
    }
    {
      for(i=1;i<=NF;i++){
        col=$i
        gsub(/^"|"$/, "", col)                 # remove quotes
        gsub(/[^A-Za-z0-9]+/,"_",col)          # non-alnum -> _
        gsub(/^_+|_+$/,"",col)                 # trim _ at ends
        col=tolower(col)                       # lowercase
        printf "  %s TEXT%s\n", col, (i<NF?",": "")
      }
    }
    END { print ");" }
  ' <<< "$HDR"
)
printf "%s\n" "$SQL" | docker exec -i hc_pg psql -U hc_user -d hc -v "ON_ERROR_STOP=1" -f -
BASE=$(basename "$CSV_PATH")
docker exec -i hc_pg psql -U hc_user -d hc -c "\copy desyn.$TBL FROM '/data/$BASE' CSV HEADER"
echo "Loaded into desyn.$TBL with clean columns."
