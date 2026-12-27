FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && groupadd -g 1000 finance && useradd -u 1000 -g finance -M finance && mkdir /data && chown finance:finance /data
COPY app.py .
COPY static ./static
USER 1000:1000
EXPOSE 8788
CMD ["uvicorn","app:app","--host","0.0.0.0","--port","8788","--no-access-log"]
