FROM python:3.13-slim

# Do not write .pyc files and flush logs immediately
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /code

# Install dependencies before copying the code to benefit from the Docker layer cache
COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir -r requirements.txt

# Application code
COPY ./app /code/app

# Unprivileged user
RUN adduser --disabled-password --gecos "" appuser && chown -R appuser /code
USER appuser

EXPOSE 8000

CMD ["uvicorn", "app.mainn:app", "--host", "0.0.0.0", "--port", "8000"]
