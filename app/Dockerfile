FROM healthchecks/healthchecks:v5.0.3

USER root

RUN pip install --no-cache-dir \
    opentelemetry-distro \
    opentelemetry-exporter-otlp \
    opentelemetry-instrumentation-django \
    opentelemetry-instrumentation-psycopg

COPY entrypoint.sh /opt/healthchecks/entrypoint.sh
RUN chmod +x /opt/healthchecks/entrypoint.sh && chown hc:hc /opt/healthchecks/entrypoint.sh

USER hc

ENV GUNICORN_WORKERS=1
CMD ["/opt/healthchecks/entrypoint.sh"]