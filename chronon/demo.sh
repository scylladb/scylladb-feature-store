#!/usr/bin/env bash
# Runs the Chronon quickstart with ScyllaDB as the online store, end to end.
# Adapted from quickstart/demo.sh in https://github.com/scylladb/scylladb-chronon.
#
# Start the containers first:
#   docker compose up -d --build --wait
#
# Each Chronon step writes its full output to a log file in the chronon container.
set -euo pipefail
cd "$(dirname "$0")"

DS=2023-12-01                 # Last day of the sample data that Chronon uploads.
LOG_DIR=/tmp/quickstart-logs  # In the chronon container.
SERVICE=http://localhost:${FEATURE_SERVICE_PORT:-9000}

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

# chronon NAME COMMAND: runs COMMAND with bash in the chronon container.
chronon() {
  local name=$1 cmd=$2 start=$SECONDS
  printf '    $ %s\n' "$cmd"
  if docker compose exec -T chronon bash -c "mkdir -p $LOG_DIR && { $cmd; } > $LOG_DIR/$name.log 2>&1"; then
    printf '    Done in %s s. Log: %s/%s.log\n' "$((SECONDS - start))" "$LOG_DIR" "$name"
  else
    printf '    Failed. Last lines of %s/%s.log:\n' "$LOG_DIR" "$name"
    docker compose exec -T chronon tail -n 40 "$LOG_DIR/$name.log"
    exit 1
  fi
}

json() { if command -v python3 >/dev/null; then python3 -m json.tool; else cat; fi; }

say "1. Compile the sample GroupBys and Joins to Thrift JSON"
chronon compile 'compile.py --conf=joins/quickstart/training_set.py --yes'

say "2. Backfill training data for the join quickstart/training_set.v2 (offline, Spark)"
chronon backfill "run.py --mode backfill --conf production/joins/quickstart/training_set.v2 --ds $DS"
docker compose exec -T chronon spark-sql -S --hiveconf hive.cli.print.header=true -e "
  SELECT user_id, ts, quickstart_purchases_v1_purchase_price_sum_14d AS purchase_sum_14d,
         quickstart_returns_v1_refund_amt_sum_30d AS refund_sum_30d
  FROM default.quickstart_training_set_v2 WHERE user_id = '5' ORDER BY ts DESC LIMIT 3" 2>/dev/null

step=3
for gb in purchases returns; do
  say "$step. Upload the GroupBy quickstart/$gb.v1 to ScyllaDB"
  echo "    Spark computes the newest feature values into the table default.quickstart_${gb}_v1_upload:"
  chronon "upload-$gb" "run.py --mode upload --conf production/group_bys/quickstart/$gb.v1 --ds $DS"
  echo "    The ScyllaDB loader writes that table to ScyllaDB:"
  chronon "load-$gb" "spark-submit \
      --jars \$CHRONON_DRIVER_JAR \
      --class com.scylladb.chronon.Spark2ScyllaDBLoader \$CHRONON_ONLINE_JAR \
      --table-name default.quickstart_${gb}_v1_upload --end-ds $DS \$CHRONON_ONLINE_ARGS"
  docker compose exec -T chronon grep -o 'Upload .*switched.*' "$LOG_DIR/load-$gb.log" | sed 's/^/    /'
  step=$((step + 1))
done

say "5. Upload the join metadata to ScyllaDB"
chronon metadata-upload "run.py --mode metadata-upload --conf production/joins/quickstart/training_set.v2 --chronon-jar \$CHRONON_EMBEDDED_JAR"

say "6. Fetch the join for users 5 and 7 from the feature service"
printf "    \$ curl -X POST '%s/v1/features/join/quickstart%%2Ftraining_set.v2' -d '[{\"user_id\": \"5\"}, {\"user_id\": \"7\"}]'\n" "$SERVICE"
curl -sS -X POST "$SERVICE/v1/features/join/quickstart%2Ftraining_set.v2" \
  -H 'Content-Type: application/json' -d '[{"user_id": "5"}, {"user_id": "7"}]' | json

say "7. Fetch the GroupBy quickstart/purchases.v1 for user 5"
printf "    \$ curl -X POST '%s/v1/features/groupby/quickstart%%2Fpurchases.v1' -d '[{\"user_id\": \"5\"}]'\n" "$SERVICE"
curl -sS -X POST "$SERVICE/v1/features/groupby/quickstart%2Fpurchases.v1" \
  -H 'Content-Type: application/json' -d '[{"user_id": "5"}]' | json

say "8. Look at the rows in ScyllaDB"
docker compose exec -T scylladb cqlsh -e "
  SELECT dataset, upload_id, serving_info_ts FROM chronon.batch_registry;
  SELECT dataset, upload_id, key_bytes, ts_millis FROM chronon.\"batch\" LIMIT 5;
  SELECT dataset, blobAsText(key_bytes) AS key, ts_millis FROM chronon.metadata;"

say "Done. Stop and remove the containers with: docker compose down -v"
