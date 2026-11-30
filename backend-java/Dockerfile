FROM maven:3.9.9-eclipse-temurin-21 AS build
WORKDIR /workspace
COPY pom.xml ./
COPY src ./src
RUN mvn -B -DskipTests package

FROM public.ecr.aws/aws-observability/adot-autoinstrumentation-java:v2.31.0@sha256:b6751e405b885217cd8a84537ed991064a3e13b01b6a14de19319b13fce0e926 AS adot-agent

FROM eclipse-temurin:21-jre AS e2e
RUN useradd --system --uid 10001 credit
WORKDIR /app
COPY --from=build /workspace/target/credit-core-0.1.0-SNAPSHOT.jar app.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]

FROM e2e AS runtime
COPY --from=adot-agent /javaagent.jar /opt/aws-otel-javaagent.jar
