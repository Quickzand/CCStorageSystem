FROM python:3.12-slim

WORKDIR /app

RUN adduser --disabled-password --gecos "" appuser

COPY server/requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY server/ ./server/
COPY computercraft/ ./computercraft/

RUN mkdir -p /cache/icons && chown -R appuser:appuser /app /cache
USER appuser

EXPOSE 5051

CMD ["gunicorn", "--workers=1", "--threads=2", "--timeout=30", "--access-logfile=-", "--bind=0.0.0.0:5051", "server.app:app"]
