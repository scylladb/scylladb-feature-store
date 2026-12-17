# Chronon with ScyllaDB

[Chronon](https://github.com/airbnb/chronon) is an open-source feature platform from Airbnb. The [ScyllaDB Chronon store](https://github.com/scylladb/scylladb-chronon) (`scylladb-chronon`) is a Chronon `KVStore` for ScyllaDB. Chronon writes features to ScyllaDB and serves them from ScyllaDB.

![Chronon with ScyllaDB as the online store](images/chronon-scylladb-architecture.png)

- **Batch:** Chronon Spark jobs compute the newest feature values into an `_upload` table. `Spark2ScyllaDBLoader` loads the table into ScyllaDB. One row in `batch_registry` switches readers to the new upload.
- **Streaming:** the Chronon Spark streaming job writes events to the `streaming` table.
- **Serving:** the Chronon `Fetcher` and the feature service read features from ScyllaDB.

The store keeps all data in the keyspace `chronon`. The tables are in [docs/data-model.md](https://github.com/scylladb/scylladb-chronon/blob/main/docs/data-model.md) in the store repository.

Status: pre-release. The store is not on Maven Central yet. Build the jar from source.

## Prerequisites

- Docker with Docker Compose v2.
- About 4 GB of free memory.
- Free host ports 9000 and 4040. To use other ports, set `FEATURE_SERVICE_PORT` and `SPARK_UI_PORT`.
- Internet access for the first build. The build downloads about 2 GB of images and jars.

## Run the example

This example runs the [Chronon quickstart](https://chronon.ai/getting_started/Tutorial.html) with ScyllaDB as the online store. It uses Chronon 0.0.115 and the sample data, GroupBys and Joins from the Chronon repository.

```bash
git clone https://github.com/scylladb/scylladb-feature-store.git
cd scylladb-feature-store/chronon
docker compose up -d --build --wait   # Build the images and start ScyllaDB, Chronon and the feature service.
./demo.sh                             # Run the Chronon steps and fetch features.
docker compose down -v                # Stop and remove the containers.
```

The images build the store jar from the `main` branch of the store repository. To build from a local clone, set `SCYLLADB_CHRONON_SRC`:

```bash
SCYLLADB_CHRONON_SRC=/path/to/scylladb-chronon docker compose up -d --build --wait
```

The first build takes some minutes. Then `demo.sh` takes about 2 minutes.

| Service | What it does |
|---|---|
| `scylladb` | The online store. One ScyllaDB node in developer mode. |
| `chronon` | Spark 3.5.3, the Chronon CLI (`compile.py`, `run.py`), the sample repository and the store jar. |
| `feature-service` | The Chronon HTTP feature service with the store jar. It reads features from ScyllaDB on port 9000. |

`demo.sh` does these steps:

1. Compiles the join `quickstart/training_set.v2` and its GroupBys.
2. Backfills the training data with Spark.
3. Uploads the GroupBys `quickstart/purchases.v1` and `quickstart/returns.v1`, then loads them into ScyllaDB with `Spark2ScyllaDBLoader`.
4. Uploads the join metadata to ScyllaDB.
5. Fetches the join and a GroupBy from the feature service.
6. Shows the rows in ScyllaDB with `cqlsh`.

Fetch features yourself:

```bash
curl -X POST 'http://localhost:9000/v1/features/join/quickstart%2Ftraining_set.v2' \
  -H 'Content-Type: application/json' -d '[{"user_id": "5"}, {"user_id": "7"}]'
```

The online values come from ScyllaDB. They are the same as the values of the offline backfill for the same user and day.

To run the steps by hand, see [quickstart/README.md](https://github.com/scylladb/scylladb-chronon/blob/main/quickstart/README.md) in the store repository.

## Use the store in your Chronon setup

1. Build the store jar. You need Java 17 and sbt.

   ```bash
   git clone https://github.com/scylladb/scylladb-chronon.git
   cd scylladb-chronon
   sbt +assembly
   # target/scala-2.12/scylladb-chronon-assembly-0.1.0-SNAPSHOT.jar
   # target/scala-2.13/scylladb-chronon-assembly-0.1.0-SNAPSHOT.jar
   ```

2. Give Chronon the jar and the class:

   | Chronon setting | Value |
   |---|---|
   | `--online-jar`, `CHRONON_ONLINE_JAR`, `online.jar` | Path to the assembly jar |
   | `--online-class`, `CHRONON_ONLINE_CLASS`, `online.class` | `com.scylladb.chronon.ScyllaDBApi` |

3. Give the store the ScyllaDB connection. For `run.py`, put the `-Z` arguments in `CHRONON_ONLINE_ARGS`. For the feature service, put the keys in `online.api.props` without `-Z`.

   ```bash
   -Zscylladb.contact-points=localhost:9042
   -Zscylladb.local-dc=datacenter1
   -Zscylladb.replication=datacenter1:1
   ```

   At start, the store creates the keyspace and the tables if they do not exist.

4. Load each GroupBy upload into ScyllaDB after `run.py --mode upload`:

   ```bash
   spark-submit \
     --jars spark_uber_2.12-0.0.115-assembly.jar \
     --class com.scylladb.chronon.Spark2ScyllaDBLoader \
     scylladb-chronon-assembly-0.1.0-SNAPSHOT.jar \
     --table-name default.quickstart_purchases_v1_upload \
     --end-ds 2023-12-01 \
     -Zscylladb.contact-points=localhost:9042 \
     -Zscylladb.local-dc=datacenter1
   ```

For ScyllaDB Cloud (TLS, username and password), all configuration keys and the limits, see the [store README](https://github.com/scylladb/scylladb-chronon#readme).
