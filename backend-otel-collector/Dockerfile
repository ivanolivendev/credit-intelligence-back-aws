FROM public.ecr.aws/aws-observability/aws-otel-collector:v0.50.0@sha256:7968fb60db6a2390a47ba6a2df029745638486e285c9b2487da1b722d0855a3e
COPY collector.yaml /etc/otel/collector.yaml
CMD ["--config=/etc/otel/collector.yaml"]
