# Images for the Chronon with ScyllaDB example.
# Adapted from quickstart/Dockerfile in https://github.com/scylladb/scylladb-chronon.
# Build contexts (docker-compose.yml sets them):
#   default  This directory.
#   store    The scylladb-chronon source. The jar stage builds the store from it.
#
# Stages:
#   jar              Builds the store assembly jar with sbt.
#   chronon          Spark 3.5, the chronon-ai Python package, the Chronon driver jar and the sample repo.
#   feature-service  Chronon HTTP feature service (Vert.x) with the store jar.

ARG CHRONON_VERSION=0.0.115

# ---------------------------------------------------------------------------
FROM sbtscala/scala-sbt:eclipse-temurin-17.0.21.1_2_1.13.2_2.12.21 AS jar
WORKDIR /build
# Resolve the dependencies first, so that a source change does not download them again.
COPY --from=store build.sbt ./
COPY --from=store project/build.properties project/plugins.sbt project/Dependencies.scala project/
RUN sbt -batch "++2.12.18 update"
COPY --from=store src/main src/main
RUN sbt -batch "++2.12.18 assembly" \
 && cp target/scala-2.12/scylladb-chronon-assembly-*.jar /scylladb-chronon-assembly.jar

# ---------------------------------------------------------------------------
FROM apache/spark:3.5.3-scala2.12-java17-python3-ubuntu AS chronon
ARG CHRONON_VERSION
USER root

# chronon-ai declares pyspark 3.3.1. compile.py and run.py do not use it, so skip it.
RUN pip3 install --no-cache-dir --no-deps chronon-ai==${CHRONON_VERSION} \
 && pip3 install --no-cache-dir click "thrift<0.14" sqlglot

# Chronon driver jars from Maven Central.
#   spark_uber:     Spark jobs (backfill, upload). Spark comes from the image.
#   spark_embedded: JVM jobs without spark-submit (metadata-upload, fetch). It includes Spark.
RUN mkdir -p /opt/chronon/jars \
 && curl -fsSL -o /opt/chronon/jars/spark_uber.jar \
    https://repo1.maven.org/maven2/ai/chronon/spark_uber_2.12/${CHRONON_VERSION}/spark_uber_2.12-${CHRONON_VERSION}-assembly.jar \
 && curl -fsSL -o /opt/chronon/jars/spark_embedded.jar \
    https://repo1.maven.org/maven2/ai/chronon/spark_embedded_2.12/${CHRONON_VERSION}/spark_embedded_2.12-${CHRONON_VERSION}-assembly.jar

# Sample Chronon repo with data, GroupBys and Joins, from the Chronon release tag.
RUN curl -fsSL https://codeload.github.com/airbnb/chronon/tar.gz/refs/tags/v${CHRONON_VERSION} \
    | tar xz -C /tmp chronon-${CHRONON_VERSION}/api/py/test/sample \
 && mv /tmp/chronon-${CHRONON_VERSION}/api/py/test/sample /srv/chronon \
 && rm -rf /tmp/chronon-${CHRONON_VERSION}

COPY conf/spark-defaults.conf /opt/spark/conf/spark-defaults.conf
COPY scripts/start-chronon.sh /srv/quickstart/start-chronon.sh
COPY --from=jar /scylladb-chronon-assembly.jar /opt/chronon/jars/scylladb-chronon-assembly.jar
RUN mkdir -p /opt/spark/data && chmod +x /srv/quickstart/start-chronon.sh

ENV PATH="/opt/spark/bin:${PATH}" \
    PYTHONPATH="/srv/chronon" \
    USER=root \
    SPARK_SUBMIT_PATH=spark-submit \
    JOB_MODE="local[4]" \
    PARALLELISM=4 \
    EXECUTOR_MEMORY=1G \
    EXECUTOR_CORES=2 \
    DRIVER_MEMORY=1G \
    CHRONON_DRIVER_JAR=/opt/chronon/jars/spark_uber.jar \
    CHRONON_EMBEDDED_JAR=/opt/chronon/jars/spark_embedded.jar \
    CHRONON_ONLINE_JAR=/opt/chronon/jars/scylladb-chronon-assembly.jar \
    CHRONON_ONLINE_CLASS=com.scylladb.chronon.ScyllaDBApi

WORKDIR /srv/chronon
CMD ["/srv/quickstart/start-chronon.sh"]

# ---------------------------------------------------------------------------
FROM eclipse-temurin:17-jre-jammy AS feature-service
ARG CHRONON_VERSION
ADD https://repo1.maven.org/maven2/ai/chronon/service_2.12/${CHRONON_VERSION}/service_2.12-${CHRONON_VERSION}-assembly.jar \
    /opt/chronon/service.jar
COPY --from=jar /scylladb-chronon-assembly.jar /opt/chronon/scylladb-chronon-assembly.jar
COPY conf/feature-service.json /opt/chronon/config.json
EXPOSE 9000
CMD ["java", "-Xmx512m", "-jar", "/opt/chronon/service.jar", \
     "run", "ai.chronon.service.WebServiceVerticle", \
     "-Dserver.port=9000", "-conf", "/opt/chronon/config.json"]
