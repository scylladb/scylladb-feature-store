#!/usr/bin/env bash
# Loads the sample CSV files into Hive tables (data.purchases, data.returns, ...), then waits.
set -euo pipefail
rm -f /tmp/chronon-ready
if [ ! -d /opt/spark/data/warehouse/data.db ]; then
  spark-shell --driver-memory 1G -i /srv/chronon/scripts/data-loader.scala
fi
touch /tmp/chronon-ready
echo "Sample data loaded. The chronon container is ready."
exec sleep infinity
