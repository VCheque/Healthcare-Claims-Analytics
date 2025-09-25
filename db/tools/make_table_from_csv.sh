#!/usr/bin/env bash
set -euo pipefail

CSV_PATH="${1:-}"
TABLE_NAME="${2:-}"
SCHEMA_NAME="${3:-desyn}"

if [[ -z "$CSV_PATH" || -z "$TABLE_NAME" ]]; then
  echo "Usage: $0 /path/to/file.csv table_name [schema_name]"
  exit 1
fi
if [[ ! -f "$CSV_PATH" ]]; then
  echo "File not found: $CSV_PATH"
  exit 1
fi

# Read header, sanitize to valid identifiers, build TEXT columns
header=$(head -1 "$CSV_PATH" | tr -d '\r')
cols=$(echo "$header" | awk -F',' '{
  for (i=1; i<=NF; i++) {
    col=$i
    gsub(/[^A-Za-z0-9_]/, "_", col)
    printf "  \"%s\" TEXT", col
    if (i<NF) printf ",\n"; else printf "\n"
  }
}')

read -r -d '' SQL <<EOF
CREATE SCHEMA IF NOT EXISTS $SCHEMA_NAME;
DO \$\$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = '$SCHEMA_NAME' AND table_name = '$TABLE_NAME'
  ) THEN
    EXECUTE format('CREATE TABLE %I.%I (\n$cols\n);', '$SCHEMA_NAME', '$TABLE_NAME');
  END IF;
END\$\$;

TRUNCATE TABLE $SCHEMA_NAME.$TABLE_NAME;
EOF

# Create (if missing) + truncate, then load
echo "$SQL" | docker exec -i hc_pg psql -U hc_user -d hc -v "ON_ERROR_STOP=1" -f -
docker exec -i hc_pg psql -U hc_user -d hc -c "\copy $SCHEMA_NAME.$TABLE_NAME FROM '/data/$(basename "$CSV_PATH")' CSV HEADER"
echo "Loaded: $CSV_PATH  ->  $SCHEMA_NAME.$TABLE_NAME"
