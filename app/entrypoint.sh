#!/bin/bash
set -e

./manage.py migrate --noinput
./manage.py sendalerts --skip-checks &
./manage.py sendreports --loop --skip-checks &

exec opentelemetry-instrument gunicorn hc.wsgi:application