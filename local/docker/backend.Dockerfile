# Dia-Smart Spring Boot API image for the local stack.
# Build context: backend/spring-api. Pick a target with BACKEND_BUILD in local/.env.
# BuildKit only builds the stages the chosen target needs, so runtime-prebuilt
# never downloads the Maven image.

# ---- Build the jar inside Docker (used only by runtime-source) --------------
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN mvn -q -B dependency:go-offline
COPY src ./src
RUN mvn -q -B package -Dmaven.test.skip=true \
 && cp target/springapi-*.jar /app.jar

# ---- Shared runtime base --------------------------------------------------------
FROM eclipse-temurin:21-jre-alpine AS runtime-base
WORKDIR /app
# MQTT certificates are mounted at /app/certs by docker-compose.
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]

# ---- Jar built on the laptop: run `mvnw package -DskipTests` first --------------
FROM runtime-base AS runtime-prebuilt
COPY target/springapi-0.0.1-SNAPSHOT.jar /app/app.jar

# ---- Jar built inside Docker ------------------------------------------------------
FROM runtime-base AS runtime-source
COPY --from=build /app.jar /app/app.jar
