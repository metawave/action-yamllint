FROM python:3.15-alpine

COPY requirements.txt /requirements.txt
RUN apk add --no-cache bash && \
    pip install --no-cache-dir -r /requirements.txt

ADD entrypoint.sh /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
