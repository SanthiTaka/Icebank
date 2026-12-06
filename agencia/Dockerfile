# Sprint 4 - imagem da agência (Java 17 + Spring Boot).
# Estágio 1: compila o jar com o Maven (as dependências ficam em cache numa
# camada própria, então mudar só o código não baixa tudo de novo).
FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /build
COPY pom.xml .
RUN mvn -q -B dependency:go-offline
COPY src ./src
RUN mvn -q -B package -DskipTests

# Estágio 2: só o JRE e o jar (imagem menor, sem Maven nem código-fonte).
FROM eclipse-temurin:17-jre
# curl: usado pelo healthcheck do compose (GET /saude)
RUN apt-get update && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /build/target/agencia-1.0.0.jar app.jar
# Estado durável e logs ficam em /dados, montado como volume no compose.
ENV DATA_DIR=/dados
VOLUME /dados
CMD ["java", "-jar", "/app/app.jar"]
