FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

# Match MT5 container uid/gid (trader = 1000) so FILE_COMMON bridge files share clean permissions
RUN groupadd -g 1000 trader && \
    useradd -m -u 1000 -g 1000 -s /bin/bash trader && \
    mkdir -p /app /data && \
    chown -R trader:trader /app /data

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY --chown=trader:trader app ./app
COPY --chown=trader:trader static ./static

USER trader

EXPOSE 8085

HEALTHCHECK --interval=30s --timeout=5s --retries=3 --start-period=10s \
    CMD python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8085/health', timeout=3)" || exit 1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8085", "--proxy-headers", "--forwarded-allow-ips", "*"]
