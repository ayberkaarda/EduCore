# syntax=docker/dockerfile:1.7
#
# EduCore backend image: multi-stage build from source (no pre-built ./target jar needed).
#
# Build arguments:
#   SKIP_TESTS=false (default)  runs `mvn verify` (unit tests + Testcontainers integration tests).
#                               The integration tests start PostgreSQL containers, so the build needs a
#                               Docker daemon. A RUN step cannot mount the host socket, so CI exposes it
#                               on a loopback TCP port (socat) and builds with host networking
#                               (docs/ops/CI.md, .github/workflows/supply-chain.yml):
#                                 docker buildx build --network host --allow network.host \
#                                   --build-arg TESTCONTAINERS_DOCKER_HOST=tcp://127.0.0.1:<port> -t educore-backend .
#                               This needs a Linux Docker host: Docker Desktop does not route published
#                               container ports to a host-network build.
#   TESTCONTAINERS_DOCKER_HOST  daemon endpoint for the test run (build stage only; not in the final image).
#   SKIP_TESTS=true             runs `mvn package -Dmaven.test.skip=true` (local compose builds; tests already ran in CI).
#   MAVEN_MIRROR_URL            optional mirror of Maven Central (CI passes one because repo.maven.apache.org
#                               rate-limits GitHub runners); empty means Central itself. Checksums are strict.
#
# Base images are pinned by digest; Dependabot (.github/dependabot.yml) proposes digest updates weekly.

FROM maven:3.9-eclipse-temurin-25@sha256:93b8a14ea2f412782e4e842651273b4d903e35cc496284f178fbbe2d67d00976 AS build
ARG SKIP_TESTS=false
ARG TESTCONTAINERS_DOCKER_HOST=""
ARG MAVEN_MIRROR_URL=""
WORKDIR /workspace

# Maven settings of the build stage: a Central mirror only when MAVEN_MIRROR_URL is set.
RUN set -eu; \
    if [ -n "$MAVEN_MIRROR_URL" ]; then \
      printf '<settings><mirrors><mirror><id>central-mirror</id><mirrorOf>central</mirrorOf><url>%s</url></mirror></mirrors></settings>\n' \
        "$MAVEN_MIRROR_URL" > /workspace/maven-settings.xml; \
    else \
      printf '<settings/>\n' > /workspace/maven-settings.xml; \
    fi

COPY pom.xml ./
# Resolve plugins and dependencies in a cached layer that only changes with pom.xml.
RUN --mount=type=cache,target=/root/.m2 \
    mvn -B -ntp -q -s /workspace/maven-settings.xml --strict-checksums dependency:resolve dependency:resolve-plugins

COPY src ./src
RUN --mount=type=cache,target=/root/.m2 \
    set -eu; \
    if [ "$SKIP_TESTS" = "true" ]; then \
      mvn -B -ntp -s /workspace/maven-settings.xml --strict-checksums -Dmaven.test.skip=true package; \
    else \
      if [ -z "$TESTCONTAINERS_DOCKER_HOST" ]; then \
        echo "SKIP_TESTS=false needs a Docker daemon for Testcontainers: pass --network host and --build-arg TESTCONTAINERS_DOCKER_HOST=tcp://127.0.0.1:<port> (docs/ops/CI.md), or --build-arg SKIP_TESTS=true" >&2; \
        exit 1; \
      fi; \
      DOCKER_HOST="$TESTCONTAINERS_DOCKER_HOST" TESTCONTAINERS_HOST_OVERRIDE=localhost \
        mvn -B -ntp -s /workspace/maven-settings.xml --strict-checksums verify; \
    fi; \
    cp target/educore-*.jar /workspace/app.jar

FROM eclipse-temurin:25-jre-alpine@sha256:69c2a26e9894016e274c880fa542956d005b3755f84db765145185e87405bd89
WORKDIR /app

# Fixed non-root uid/gid 10001 so bind-mounted folders (csv_uploads) can be chowned predictably on Linux hosts.
# /var/lib/educore is the mount point of the erasure ledger volume (docker-compose.yml); a new named volume
# inherits its owner, so the backend can append to the ledger; the backup sidecar (uid 70) may read it
# (keyed digests only, no personal data).
# Apply Alpine security fixes published after the pinned base digest (the CI image scan fails on
# fixable HIGH/CRITICAL findings).
RUN apk upgrade --no-cache \
    && addgroup -S -g 10001 educore \
    && adduser -S -D -H -u 10001 -G educore educore \
    && mkdir -p /app/csv_uploads/inbox /app/csv_uploads/processing /app/csv_uploads/done /app/csv_uploads/failed /app/csv_uploads/staging \
    && chown -R educore:educore /app \
    && mkdir -p /var/lib/educore && chown educore:educore /var/lib/educore && chmod 0755 /var/lib/educore

COPY --from=build --chown=educore:educore /workspace/app.jar /app/app.jar

USER 10001:10001

# API port. The Actuator management port 9090 is internal only and deliberately not exposed;
# docker-compose does not publish it either.
EXPOSE 8080

# MaxRAMPercentage keeps heap + metaspace + threads inside the container memory limit (compose: 1 GB).
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-XX:+ExitOnOutOfMemoryError", "-jar", "/app/app.jar"]
